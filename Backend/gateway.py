"""Private Siskin-compatible XEP-0357/APNs gateway. No message decryption keys live here."""

import argparse
import asyncio
import base64
import json
import logging
import os
from pathlib import Path
import re
import secrets
import signal
import sqlite3
import time
import xml.etree.ElementTree as ET

from aiohttp import web
import httpx
import jwt
from slixmpp import ComponentXMPP, JID
from slixmpp.xmlstream.handler import CoroutineCallback
from slixmpp.xmlstream.matcher import MatchXPath

LOG = logging.getLogger("xmpp-push")
COMPONENT = "jabber:component:accept"
COMMANDS = "http://jabber.org/protocol/commands"
FORMS = "jabber:x:data"
DISCO = "http://jabber.org/protocol/disco#info"
ITEMS = "http://jabber.org/protocol/disco#items"
PUBSUB = "http://jabber.org/protocol/pubsub"
PUSH = "urn:xmpp:push:0"
ENCRYPT = "tigase:push:encrypt:0"
PRIORITY = "tigase:push:priority:0"
PROVIDER = "tigase:messenger:apns:1"
# Historical instance for the separate, previously published app. New Blabber
# deployments must use the BLABBER_* pair and config.blabber.example.json.
PUSH_JID = "push.xmpp.de"
ACCOUNT_DOMAIN = "xmpp.de"
TOPIC = "de.xmpp.siskin"
BLABBER_PUSH_JID = "push-blabber.xmpp.de"
BLABBER_TOPIC = "de.xmpp.blabber"
DEPLOYMENTS = {PUSH_JID: TOPIC, BLABBER_PUSH_JID: BLABBER_TOPIC}
FEATURES = [PUSH, COMMANDS, DISCO, ITEMS, ENCRYPT, "tigase:push:encrypt:aes-128-gcm"]


def deployment(config):
    jid = config.get("component_jid", PUSH_JID)
    if DEPLOYMENTS.get(jid) != config.get("topic"):
        raise ValueError("Push component and app topic must match a supported deployment")
    return jid, config["topic"]


class Rejected(Exception):
    def __init__(self, condition="bad-request", error_type="modify"):
        self.condition, self.error_type = condition, error_type


def account_jid(value):
    try:
        jid = JID(value)
    except (ValueError, TypeError):
        raise Rejected("not-authorized", "auth") from None
    if not jid.user or jid.domain != ACCOUNT_DOMAIN or len(jid.bare) > 1024:
        raise Rejected("not-authorized", "auth")
    return jid.bare


def device_token(value):
    if not isinstance(value, str) or not re.fullmatch(r"(?:[a-fA-F0-9]{2}){16,256}", value):
        raise Rejected()
    return value.lower()


def fields(form):
    if form is None or form.get("type") != "submit":
        raise Rejected()
    result = {}
    for field in form.findall(f"{{{FORMS}}}field"):
        name = field.get("var")
        values = field.findall(f"{{{FORMS}}}value")
        if not name or name in result or len(values) != 1:
            raise Rejected()
        result[name] = values[0].text or ""
    return result


class Store:
    def __init__(self, path):
        self.db = sqlite3.connect(path)
        self.db.row_factory = sqlite3.Row
        self.db.execute("PRAGMA foreign_keys=ON")
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.executescript("""
            CREATE TABLE IF NOT EXISTS devices (
                node TEXT PRIMARY KEY, account TEXT NOT NULL, token TEXT NOT NULL,
                voip_token TEXT, registered REAL NOT NULL, UNIQUE(account, token));
            CREATE TABLE IF NOT EXISTS outbox (
                node TEXT NOT NULL REFERENCES devices(node) ON DELETE CASCADE,
                kind TEXT NOT NULL, payload TEXT NOT NULL, priority INTEGER NOT NULL,
                expires REAL NOT NULL, due REAL NOT NULL, attempts INTEGER NOT NULL DEFAULT 0,
                revision TEXT NOT NULL, PRIMARY KEY(node, kind));
        """)

    def register(self, account, token, voip_token):
        existing = self.db.execute("SELECT node FROM devices WHERE account=? AND token=?", (account, token)).fetchone()
        if existing:
            node = existing["node"]
        else:
            count = self.db.execute("SELECT COUNT(*) FROM devices WHERE account=?", (account,)).fetchone()[0]
            if count >= 32:
                raise Rejected("resource-constraint", "wait")
            node = secrets.token_urlsafe(36)
        with self.db:
            self.db.execute("""INSERT INTO devices VALUES(?,?,?,?,?) ON CONFLICT(account,token)
                DO UPDATE SET voip_token=excluded.voip_token, registered=excluded.registered""",
                (node, account, token, voip_token, time.time()))
        return node

    def unregister(self, account, token):
        with self.db:
            self.db.execute("DELETE FROM devices WHERE account=? AND token=?", (account, token))

    def get(self, node):
        return self.db.execute("SELECT * FROM devices WHERE node=?", (node,)).fetchone()

    def enqueue(self, node, kind, payload, important, now):
        count = self.db.execute("SELECT COUNT(*) FROM outbox").fetchone()[0]
        if count >= 10000:
            raise Rejected("resource-constraint", "wait")
        with self.db:
            # A low-priority update must never replace a pending visible notification.
            self.db.execute("""INSERT INTO outbox VALUES(?,?,?,?,?,?,0,?) ON CONFLICT(node,kind)
                DO UPDATE SET payload=excluded.payload, priority=excluded.priority,
                expires=excluded.expires, due=MIN(outbox.due,excluded.due), attempts=0,
                revision=excluded.revision WHERE excluded.priority >= outbox.priority""",
                (node, kind, json.dumps(payload, separators=(",", ":")), int(important),
                 now + (30 if kind == "voip" else 3600), now, secrets.token_hex(16)))

    def next_job(self, now):
        with self.db:
            self.db.execute("DELETE FROM outbox WHERE expires <= ?", (now,))
        return self.db.execute("""SELECT outbox.*,devices.token,devices.voip_token,devices.registered
            FROM outbox JOIN devices USING(node) WHERE due<=? ORDER BY kind DESC,due LIMIT 1""", (now,)).fetchone()

    def delivered(self, job):
        with self.db:
            self.db.execute("DELETE FROM outbox WHERE node=? AND kind=? AND revision=?",
                            (job["node"], job["kind"], job["revision"]))

    def retry(self, job, now, delay=None):
        delay = delay if delay is not None else min(60, 2 ** min(job["attempts"] + 1, 6))
        with self.db:
            self.db.execute("""UPDATE outbox SET due=?,attempts=attempts+1
                WHERE node=? AND kind=? AND revision=?""",
                (now + max(1, delay), job["node"], job["kind"], job["revision"]))


def notification_payload(notification, device):
    encrypted = notification.find(f"{{{ENCRYPT}}}encrypted")
    if encrypted is None:
        # Refuse to forward plaintext content to APNs.
        raise Rejected("not-acceptable")
    try:
        iv = base64.b64decode(encrypted.get("iv", ""), validate=True)
        data = base64.b64decode(encrypted.text or "", validate=True)
    except (ValueError, TypeError):
        raise Rejected() from None
    if len(iv) != 12 or not 17 <= len(data) <= 3000:
        raise Rejected()
    kind = "voip" if encrypted.get("type") == "voip" else "alert"
    if kind == "voip" and not device["voip_token"]:
        raise Rejected("not-acceptable")
    important = kind == "voip" or notification.findtext(f"{{{PRIORITY}}}priority") == "high"
    aps = {"content-available": 1}
    if kind == "alert" and important:
        aps.update({"alert": {"title": "XMPP.de", "body": "Neue Nachricht"},
                    "sound": "default", "mutable-content": 1, "category": "MESSAGE"})
    payload = {"aps": aps, "account": device["account"], "encrypted": encrypted.text, "iv": encrypted.get("iv")}
    if len(json.dumps(payload, separators=(",", ":")).encode()) > (5120 if kind == "voip" else 4096):
        raise Rejected("not-acceptable")
    return kind, payload, important


class Protocol:
    def __init__(self, store, jid=PUSH_JID):
        if jid not in DEPLOYMENTS:
            raise ValueError("Unknown push component")
        self.store = store
        self.jid = jid

    def handle(self, request):
        if request.get("type") not in ("get", "set"):
            return None
        response = ET.Element(f"{{{COMPONENT}}}iq", {"type": "result", "id": request.get("id", ""),
            "from": self.jid, "to": request.get("from", "")})
        try:
            sender = JID(request.get("from", ""))
            if sender.domain != ACCOUNT_DOMAIN or request.get("to", "").split("/")[0] != self.jid:
                raise Rejected("forbidden", "auth")
            if len(ET.tostring(request)) > 16000:
                raise Rejected("resource-constraint", "wait")
            if request.get("type") == "get" and request.find(f"{{{DISCO}}}query") is not None:
                query = ET.SubElement(response, f"{{{DISCO}}}query")
                ET.SubElement(query, f"{{{DISCO}}}identity", {"category": "pubsub", "type": "push", "name": "XMPP.de Push"})
                for feature in FEATURES:
                    ET.SubElement(query, f"{{{DISCO}}}feature", {"var": feature})
            elif request.get("type") == "get" and request.find(f"{{{ITEMS}}}query") is not None:
                ET.SubElement(response, f"{{{ITEMS}}}query")
            elif request.get("type") == "set" and request.find(f"{{{COMMANDS}}}command") is not None:
                self.command(request.find(f"{{{COMMANDS}}}command"), response, account_jid(str(sender)))
            elif request.get("type") == "set" and request.find(f"{{{PUBSUB}}}pubsub") is not None:
                # Prosody sends pushes with the account server's domain as the sender.
                if str(sender) != ACCOUNT_DOMAIN:
                    raise Rejected("forbidden", "auth")
                publish = request.find(f"{{{PUBSUB}}}pubsub/{{{PUBSUB}}}publish")
                device = self.store.get(publish.get("node", "")) if publish is not None else None
                if not device:
                    raise Rejected("item-not-found", "cancel")
                notification = publish.find(f"{{{PUBSUB}}}item/{{{PUSH}}}notification")
                if notification is None:
                    raise Rejected()
                kind, payload, important = notification_payload(notification, device)
                self.store.enqueue(device["node"], kind, payload, important, time.time())
            else:
                raise Rejected("feature-not-implemented", "cancel")
        except (Rejected, ValueError, TypeError) as error:
            error = error if isinstance(error, Rejected) else Rejected()
            response.set("type", "error")
            for child in list(response):
                response.remove(child)
            element = ET.SubElement(response, "error", {"type": error.error_type})
            ET.SubElement(element, "{urn:ietf:params:xml:ns:xmpp-stanzas}" + error.condition)
        return response

    def command(self, command, response, account):
        name = command.get("node")
        if name not in ("register-device", "unregister-device") or command.get("action", "execute") != "execute":
            raise Rejected("item-not-found", "cancel")
        values = fields(command.find(f"{{{FORMS}}}x"))
        if values.get("provider") != PROVIDER:
            raise Rejected("not-acceptable")
        token = device_token(values.get("device-token"))
        result = ET.SubElement(response, f"{{{COMMANDS}}}command", {
            "node": name, "status": "completed", "sessionid": secrets.token_hex(16)})
        if name == "unregister-device":
            self.store.unregister(account, token)
            return
        second = device_token(values["device-second-token"]) if values.get("device-second-token") else None
        node = self.store.register(account, token, second)
        form = ET.SubElement(result, f"{{{FORMS}}}x", {"type": "result"})
        for field_name, field_type, field_values in (
            ("node", "text-single", [node]), ("features", "list-multi", [ENCRYPT]),
            ("max-payload-size", "text-single", ["2500"])):
            field = ET.SubElement(form, f"{{{FORMS}}}field", {"var": field_name, "type": field_type})
            for value in field_values:
                ET.SubElement(field, f"{{{FORMS}}}value").text = value


class APNs:
    def __init__(self, config, client=None):
        _, self.topic = deployment(config)
        self.key = Path(config["key_file"]).read_text()
        self.key_id, self.team_id = config["key_id"], config["team_id"]
        if not all(re.fullmatch(r"[A-Z0-9]{10}", value) for value in (self.key_id, self.team_id)):
            raise ValueError("Invalid Apple key/team identifiers")
        if config.get("environment") not in ("production", "sandbox"):
            raise ValueError("Invalid app topic or APNs environment")
        host = "api.push.apple.com" if config["environment"] == "production" else "api.sandbox.push.apple.com"
        self.url = "https://" + host + "/3/device/"
        self.client = client or httpx.AsyncClient(http2=True, trust_env=False, follow_redirects=False,
            timeout=httpx.Timeout(10, connect=5), limits=httpx.Limits(max_connections=4))
        self.token, self.signed_at = "", 0

    def authorization(self):
        now = int(time.time())
        if now - self.signed_at >= 2700:
            self.token = jwt.encode({"iss": self.team_id, "iat": now}, self.key, algorithm="ES256",
                                    headers={"kid": self.key_id})
            self.signed_at = now
        return "bearer " + self.token

    async def send(self, job):
        voip = job["kind"] == "voip"
        token = job["voip_token"] if voip else job["token"]
        push_type = "voip" if voip else ("alert" if job["priority"] else "background")
        return await self.client.post(self.url + device_token(token), content=job["payload"].encode(), headers={
            "authorization": self.authorization(), "apns-topic": self.topic + (".voip" if voip else ""),
            "apns-push-type": push_type, "apns-priority": "10" if job["priority"] else "5",
            "apns-expiration": str(int(job["expires"])), "content-type": "application/json"})


APNS_REASONS = frozenset("""BadCollapseId BadDeviceToken BadExpirationDate BadMessageId
BadPriority BadTopic DeviceTokenNotForTopic DuplicateHeaders IdleTimeout InvalidPushType
MissingDeviceToken MissingTopic PayloadEmpty TopicDisallowed BadCertificate
BadCertificateEnvironment ExpiredProviderToken Forbidden InvalidProviderToken MissingProviderToken
UnrelatedKeyIdInToken BadEnvironmentKeyIdInToken BadPath MethodNotAllowed ExpiredToken
Unregistered PayloadTooLarge TooManyProviderTokenUpdates TooManyRequests InternalServerError
ServiceUnavailable Shutdown""".split())


def apns_reason(response):
    """Expose only documented error identifiers, never response bodies or tokens."""
    try:
        body = response.json()
        reason = body.get("reason") if isinstance(body, dict) else None
        return reason if isinstance(reason, str) and reason in APNS_REASONS else "UnknownReason"
    except (ValueError, UnicodeError):
        return "UnknownReason"


async def deliver(store, apns, stopping):
    while not stopping.is_set():
        job = store.next_job(time.time())
        if not job:
            try:
                await asyncio.wait_for(stopping.wait(), timeout=0.5)
            except TimeoutError:
                pass
            continue
        try:
            response = await apns.send(job)
            status = response.status_code
            if status == 200:
                if job["kind"] == "voip":
                    LOG.info("APNs accepted a voip notification (HTTP 200)")
                store.delivered(job)
            elif status in (400, 410):
                # Do not log account IDs, device tokens, notification content or provider tokens.
                LOG.warning("APNs rejected a %s notification (HTTP %s, reason %s)", job["kind"], status, apns_reason(response))
                store.delivered(job)
            else:
                LOG.warning("APNs unavailable or credentials rejected (HTTP %s, reason %s); queued for retry", status, apns_reason(response))
                store.retry(job, time.time(), delay=60 if status == 403 else None)
        except httpx.HTTPError:
            LOG.warning("APNs connection failed; queued for retry")
            store.retry(job, time.time())


class Component(ComponentXMPP):
    def __init__(self, config, protocol):
        jid, _ = deployment(config)
        if protocol.jid != jid:
            raise ValueError("Protocol and component identity differ")
        super().__init__(jid, config["component_secret"], "127.0.0.1", config.get("component_port", 5347))
        self.protocol, self.ready, self.stopping = protocol, False, False
        self.register_handler(CoroutineCallback("private-push-iq", MatchXPath(f"{{{COMPONENT}}}iq"), self.handle_iq))
        self.add_event_handler("session_start", self.started)
        self.add_event_handler("disconnected", self.disconnected_event)

    def started(self, _):
        self.ready = True
        LOG.info("Connected to the local XMPP server")

    def disconnected_event(self, _):
        self.ready = False
        if not self.stopping:
            LOG.warning("Local XMPP connection lost; reconnecting")
            self.reconnect(wait=5)

    async def handle_iq(self, iq):
        response = self.protocol.handle(iq.xml)
        if response is not None:
            self.send_raw(ET.tostring(response, encoding="unicode"))


def http_app(store, component):
    app = web.Application(client_max_size=4096)
    requests = []

    async def health(_):
        return web.json_response({"status": "ok" if component.ready else "connecting"},
                                 status=200 if component.ready else 503)

    async def unregister(request):
        now = time.monotonic()
        requests[:] = [stamp for stamp in requests if now - stamp < 60]
        if len(requests) >= 300:
            return web.json_response({"result": "error"}, status=429)
        requests.append(now)
        try:
            data = await request.json()
            if not isinstance(data, dict) or data.get("provider") != PROVIDER:
                raise Rejected()
            account = account_jid(data.get("account"))
            if data["account"] != account:
                raise Rejected()
            token = device_token(data.get("device-token"))
            store.unregister(account, token)
        except (Rejected, ValueError, TypeError, KeyError):
            return web.json_response({"result": "error"}, status=400)
        return web.json_response({"result": "success"})

    app.router.add_get("/healthz", health)
    for prefix in ("", "/rest/push"):
        app.router.add_post(prefix + "/unregister-device/" + component.protocol.jid, unregister)
    return app


async def run(config):
    os.umask(0o077)
    jid, _ = deployment(config)
    store = Store(config["database"])
    apns = APNs(config)
    component = Component(config, Protocol(store, jid=jid))
    stopping = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGTERM, signal.SIGINT):
        loop.add_signal_handler(sig, stopping.set)
    runner = web.AppRunner(http_app(store, component), access_log=None)
    await runner.setup()
    await web.TCPSite(runner, "127.0.0.1", config.get("http_port", 8765)).start()
    component.connect()
    worker = asyncio.create_task(deliver(store, apns, stopping))
    await stopping.wait()
    component.stopping = True
    await component.disconnect()
    await worker
    await runner.cleanup()
    await apns.client.aclose()
    store.db.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", required=True)
    args = parser.parse_args()
    logging.basicConfig(level=logging.WARNING, format="%(asctime)s %(name)s %(levelname)s %(message)s")
    LOG.setLevel(logging.INFO)
    # Library debug output may contain protocol XML or HTTP authorization headers.
    logging.getLogger("slixmpp").setLevel(logging.CRITICAL)
    asyncio.run(run(json.loads(Path(args.config).read_text())))
