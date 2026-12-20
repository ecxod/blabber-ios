import asyncio
import base64
import json
from pathlib import Path
import tempfile
import time
import unittest
import xml.etree.ElementTree as ET

from aiohttp.test_utils import TestClient, TestServer
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
import httpx
import jwt

from gateway import (APNs, COMPONENT, COMMANDS, DISCO, ENCRYPT, FORMS, PRIORITY, PROVIDER,
                     PUBSUB, PUSH, PUSH_JID, TOPIC, BLABBER_PUSH_JID, BLABBER_TOPIC, Protocol, Store, deployment, http_app, apns_reason, deliver)


def command(action="register-device", account="alice@xmpp.de/phone", token="ab" * 32, **extras):
    request = ET.Element(f"{{{COMPONENT}}}iq", {"id": "test", "type": "set", "from": account, "to": PUSH_JID})
    cmd = ET.SubElement(request, f"{{{COMMANDS}}}command", {"node": action, "action": "execute"})
    form = ET.SubElement(cmd, f"{{{FORMS}}}x", {"type": "submit"})
    for name, value in {"provider": PROVIDER, "device-token": token, **extras}.items():
        ET.SubElement(ET.SubElement(form, f"{{{FORMS}}}field", {"var": name}), f"{{{FORMS}}}value").text = value
    return request


def register(protocol, **extras):
    result = protocol.handle(command(**extras))
    assert result.get("type") == "result", ET.tostring(result)
    return result.find(f".//{{{FORMS}}}field[@var='node']/{{{FORMS}}}value").text


def push(node, sender="xmpp.de", kind=None, high=True):
    request = ET.Element(f"{{{COMPONENT}}}iq", {"id": "push", "type": "set", "from": sender, "to": PUSH_JID})
    pub = ET.SubElement(ET.SubElement(request, f"{{{PUBSUB}}}pubsub"), f"{{{PUBSUB}}}publish", {"node": node})
    notification = ET.SubElement(ET.SubElement(pub, f"{{{PUBSUB}}}item"), f"{{{PUSH}}}notification")
    enc = ET.SubElement(notification, f"{{{ENCRYPT}}}encrypted", {"iv": base64.b64encode(b"v" * 12).decode()})
    if kind:
        enc.set("type", kind)
    enc.text = base64.b64encode(b"ciphertext and auth tag, no plaintext").decode()
    if high:
        ET.SubElement(notification, f"{{{PRIORITY}}}priority").text = "high"
    return request


class ProtocolTests(unittest.TestCase):
    def setUp(self):
        self.store = Store(":memory:")
        self.protocol = Protocol(self.store)

    def tearDown(self):
        self.store.db.close()

    def test_registration_is_idempotent_and_account_owned(self):
        node = register(self.protocol)
        self.assertEqual(register(self.protocol), node)
        self.assertNotEqual(register(self.protocol, account="bob@xmpp.de"), node)
        self.protocol.handle(command("unregister-device", account="bob@xmpp.de"))
        self.assertIsNotNone(self.store.get(node))
        self.protocol.handle(command("unregister-device"))
        self.assertIsNone(self.store.get(node))

    def test_new_app_uses_an_isolated_component_and_store(self):
        new_store = Store(":memory:")
        self.addCleanup(new_store.db.close)
        protocol = Protocol(new_store, jid=BLABBER_PUSH_JID)
        request = command()
        self.assertEqual(protocol.handle(request).get("type"), "error")
        request.set("to", BLABBER_PUSH_JID)
        result = protocol.handle(request)
        self.assertEqual(result.get("type"), "result")
        self.assertEqual(result.get("from"), BLABBER_PUSH_JID)
        node = result.find(f".//{{{FORMS}}}field[@var='node']/{{{FORMS}}}value").text
        self.assertIsNone(self.store.get(node))
        notification = push(node)
        notification.set("to", BLABBER_PUSH_JID)
        self.assertEqual(protocol.handle(notification).get("type"), "result")
        self.assertIsNotNone(new_store.next_job(time.time() + 1))
        self.assertIsNone(self.store.next_job(time.time() + 1))

    def test_component_and_topic_must_belong_to_same_app(self):
        self.assertEqual(deployment({"topic": TOPIC}), (PUSH_JID, TOPIC))
        self.assertEqual(deployment({"component_jid": BLABBER_PUSH_JID, "topic": BLABBER_TOPIC}), (BLABBER_PUSH_JID, BLABBER_TOPIC))
        for config in ({"topic": BLABBER_TOPIC}, {"component_jid": BLABBER_PUSH_JID, "topic": TOPIC}, {"component_jid": "evil.test", "topic": TOPIC}):
            with self.assertRaises(ValueError):
                deployment(config)

    def test_reject_foreign_accounts_bad_provider_and_malformed_tokens(self):
        for request in [command(account="alice@evil.test"), command(account="xmpp.de"),
                        command(provider="other"), command(token="not-hex"), command(token="ab")]:
            self.assertEqual(self.protocol.handle(request).get("type"), "error")

    def test_registration_limit(self):
        for n in range(32):
            register(self.protocol, token=f"{n:064x}")
        self.assertEqual(self.protocol.handle(command(token="ff" * 32)).get("type"), "error")

    def test_disco_contains_namespaced_identity_and_features(self):
        request = ET.Element(f"{{{COMPONENT}}}iq", {"type": "get", "from": "alice@xmpp.de", "to": PUSH_JID})
        ET.SubElement(request, f"{{{DISCO}}}query")
        result = self.protocol.handle(request)
        self.assertEqual(result.find(f"{{{DISCO}}}query/{{{DISCO}}}identity").get("type"), "push")
        self.assertIn(ENCRYPT, [x.get("var") for x in result.findall(f"{{{DISCO}}}query/{{{DISCO}}}feature")])

    def test_only_server_can_publish_and_only_ciphertext_is_queued(self):
        node = register(self.protocol)
        self.assertEqual(self.protocol.handle(push(node, "alice@xmpp.de")).get("type"), "error")
        self.assertEqual(self.protocol.handle(push(node, "evil.test")).get("type"), "error")
        self.assertEqual(self.protocol.handle(push(node)).get("type"), "result")
        job = self.store.next_job(time.time() + 1)
        payload = json.loads(job["payload"])
        self.assertEqual(payload["account"], "alice@xmpp.de")
        self.assertIn("encrypted", payload)
        self.assertNotIn("sender", payload)
        self.assertNotIn("body", payload)
        self.assertEqual(payload["aps"]["alert"]["body"], "Neue Nachricht")

    def test_plaintext_and_malformed_ciphertext_never_reach_apns(self):
        node = register(self.protocol)
        for mode in ("plaintext", "invalid-iv", "invalid-data"):
            request = push(node)
            notification = request.find(f".//{{{PUSH}}}notification")
            encrypted = notification.find(f"{{{ENCRYPT}}}encrypted")
            if mode == "plaintext":
                notification.remove(encrypted)
            elif mode == "invalid-iv":
                encrypted.set("iv", "AAA=")
            else:
                encrypted.text = "not base64"
            self.assertEqual(self.protocol.handle(request).get("type"), "error")
        self.assertIsNone(self.store.next_job(time.time() + 1))

    def test_voip_uses_separate_token_and_queue(self):
        node = register(self.protocol)
        self.assertEqual(self.protocol.handle(push(node, kind="voip")).get("type"), "error")
        register(self.protocol, **{"device-second-token": "cd" * 32})
        self.assertEqual(self.protocol.handle(push(node, kind="voip")).get("type"), "result")
        job = self.store.next_job(time.time() + 1)
        self.assertEqual(job["kind"], "voip")
        self.assertEqual(job["voip_token"], "cd" * 32)

    def test_queue_coalesces_without_losing_concurrent_newer_notifications(self):
        node = register(self.protocol)
        self.protocol.handle(push(node))
        first = self.store.next_job(time.time() + 1)
        self.protocol.handle(push(node, high=False))
        self.assertEqual(self.store.next_job(time.time() + 1)["revision"], first["revision"])
        self.protocol.handle(push(node))
        self.store.delivered(first)
        newer = self.store.next_job(time.time() + 1)
        self.assertIsNotNone(newer)
        self.assertNotEqual(newer["revision"], first["revision"])
        self.store.retry(newer, time.time())
        self.assertIsNone(self.store.next_job(time.time()))
        self.assertIsNotNone(self.store.next_job(time.time() + 65))

    def test_pending_notification_survives_restart(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory, "state.sqlite3")
            first = Store(path)
            node = register(Protocol(first))
            Protocol(first).handle(push(node))
            first.db.close()
            second = Store(path)
            self.assertIsNotNone(second.next_job(time.time() + 1))
            second.db.close()


class NetworkBoundaryTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.store = Store(":memory:")

    async def asyncTearDown(self):
        self.store.db.close()

    async def test_apns_request_authentication_topic_and_no_redirects(self):
        with tempfile.TemporaryDirectory() as directory:
            key = ec.generate_private_key(ec.SECP256R1())
            path = Path(directory, "key.p8")
            path.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                               serialization.NoEncryption()))
            requests = []

            def receive(request):
                requests.append(request)
                return httpx.Response(200)

            async with httpx.AsyncClient(transport=httpx.MockTransport(receive), follow_redirects=False) as client:
                apns = APNs({"key_file": str(path), "key_id": "ABCDEFGHIJ", "team_id": "1234567890",
                             "topic": TOPIC, "environment": "production"}, client=client)
                node = register(Protocol(self.store), **{"device-second-token": "cd" * 32})
                Protocol(self.store).handle(push(node, kind="voip"))
                await apns.send(self.store.next_job(time.time() + 1))
                request = requests[0]
                self.assertEqual(request.url.host, "api.push.apple.com")
                self.assertEqual(request.headers["apns-topic"], TOPIC + ".voip")
                self.assertEqual(request.headers["apns-push-type"], "voip")
                claims = jwt.decode(request.headers["authorization"].split()[1], key.public_key(), algorithms=["ES256"])
                self.assertEqual(claims["iss"], "1234567890")
                self.assertEqual(jwt.get_unverified_header(apns.token)["kid"], "ABCDEFGHIJ")
                self.assertNotIn("sender", json.loads(request.content))

    async def test_http_unregister_validates_account_and_token(self):
        node = register(Protocol(self.store))
        component = type("State", (), {"ready": True, "protocol": Protocol(self.store)})()
        async with TestClient(TestServer(http_app(self.store, component))) as client:
            url = "/unregister-device/" + PUSH_JID
            data = {"account": "alice@xmpp.de", "provider": PROVIDER, "device-token": "ab" * 32}
            bad = await client.post(url, json={**data, "account": "alice@evil.test"})
            self.assertEqual(bad.status, 400)
            self.assertIsNotNone(self.store.get(node))
            result = await client.post(url, json=data)
            self.assertEqual(await result.json(), {"result": "success"})
            self.assertIsNone(self.store.get(node))

    async def test_new_app_uses_new_apns_topics_and_unregister_endpoint(self):
        new_store = Store(":memory:")
        self.addCleanup(new_store.db.close)
        protocol = Protocol(new_store, jid=BLABBER_PUSH_JID)
        registration = command(**{"device-second-token": "cd" * 32})
        registration.set("to", BLABBER_PUSH_JID)
        result = protocol.handle(registration)
        node = result.find(f".//{{{FORMS}}}field[@var='node']/{{{FORMS}}}value").text
        with tempfile.TemporaryDirectory() as directory:
            key = ec.generate_private_key(ec.SECP256R1())
            path = Path(directory, "key.p8")
            path.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
            requests = []
            def receive(request):
                requests.append(request)
                return httpx.Response(200)
            async with httpx.AsyncClient(transport=httpx.MockTransport(receive), follow_redirects=False) as client:
                apns = APNs({"key_file": str(path), "key_id": "ABCDEFGHIJ", "team_id": "1234567890", "component_jid": BLABBER_PUSH_JID, "topic": BLABBER_TOPIC, "environment": "production"}, client=client)
                for kind, suffix in [(None, ""), ("voip", ".voip")]:
                    message = push(node, kind=kind)
                    message.set("to", BLABBER_PUSH_JID)
                    self.assertEqual(protocol.handle(message).get("type"), "result")
                    job = new_store.next_job(time.time() + 1)
                    await apns.send(job)
                    self.assertEqual(requests[-1].headers["apns-topic"], BLABBER_TOPIC + suffix)
                    new_store.delivered(job)
        component = type("State", (), {"ready": True, "protocol": protocol})()
        async with TestClient(TestServer(http_app(new_store, component))) as client:
            data = {"account": "alice@xmpp.de", "provider": PROVIDER, "device-token": "ab" * 32}
            self.assertEqual((await client.post("/unregister-device/" + PUSH_JID, json=data)).status, 404)
            self.assertIsNotNone(new_store.get(node))
            self.assertEqual((await client.post("/unregister-device/" + BLABBER_PUSH_JID, json=data)).status, 200)
            self.assertIsNone(new_store.get(node))


class DeliveryDiagnosticsTests(unittest.IsolatedAsyncioTestCase):
    def test_only_documented_reason_identifiers_are_exposed(self):
        self.assertEqual(apns_reason(httpx.Response(400, json={"reason": "BadDeviceToken", "token": "private"})), "BadDeviceToken")
        for body in [{"reason": "private-device-token"}, {"reason": ["BadDeviceToken"]}, [], None]:
            self.assertEqual(apns_reason(httpx.Response(400, json=body)), "UnknownReason")
        self.assertEqual(apns_reason(httpx.Response(400, content=b"not-json-private")), "UnknownReason")

    async def test_delivery_loop_logs_reason_and_acceptance_without_payload(self):
        for status in (200, 400, 403):
            stopping = asyncio.Event()
            class Queue:
                def next_job(self, now):
                    return {"kind": "voip", "payload": "private-payload", "voip_token": "private-token"}
                def delivered(self, job): stopping.set()
                def retry(self, job, now, delay=None): stopping.set()
            class Transport:
                async def send(self, job):
                    return httpx.Response(status, json={"reason": "BadDeviceToken", "token": "private-token"})
            with self.assertLogs("xmpp-push", level="INFO") as logs:
                await deliver(Queue(), Transport(), stopping)
            text = " ".join(logs.output)
            self.assertIn("HTTP " + str(status), text)
            self.assertNotIn("private", text)
            if status != 200: self.assertIn("BadDeviceToken", text)


if __name__ == "__main__":
    unittest.main()
