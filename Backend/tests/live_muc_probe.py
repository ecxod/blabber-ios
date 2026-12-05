"""Root-only obsi probe using two disposable accounts, a room and an invalid APNs token."""
import asyncio
import base64
import json
import logging
from pathlib import Path
import secrets
import sqlite3
import subprocess
import xml.etree.ElementTree as ET

import httpx
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from live_probe import connect, request
from gateway import COMMANDS, ENCRYPT, FORMS, PRIORITY, PROVIDER, PUSH, PUSH_JID

REGISTER = "jabber:iq:register"
MUC_REGISTER = "http://jabber.org/protocol/muc#register"
OFFLINE = "{http://tigase.org/protocol/muc}offline"
GROUP_FILTER = "tigase:push:filter:groupchat:0"


def form_field(form, name, value):
    field = ET.SubElement(form, f"{{{FORMS}}}field", {"var": name})
    ET.SubElement(field, f"{{{FORMS}}}value").text = value


async def preference(client, room, enabled):
    query = ET.Element(f"{{{REGISTER}}}query")
    form = ET.SubElement(query, f"{{{FORMS}}}x", {"type": "submit"})
    for name, value in [("FORM_TYPE", MUC_REGISTER), ("muc#register_roomnick", "Receiver"),
                        (OFFLINE, "1" if enabled else "0")]:
        form_field(form, name, value)
    await request(client, room, query)
    result = await request(client, room, ET.Element(f"{{{REGISTER}}}query"), "get")
    value = result.xml.find(f"{{{REGISTER}}}query/{{{FORMS}}}x/{{{FORMS}}}field[@var='{OFFLINE}']/{{{FORMS}}}value")
    assert value is not None and value.text == ("1" if enabled else "0"), "Stored group push preference differs"


async def run():
    prefix = "muc-push-probe-" + secrets.token_hex(4)
    names = [prefix + "-s", prefix + "-r"]
    password, token = secrets.token_urlsafe(36), secrets.token_hex(32)
    receiver_jid, room = names[1] + "@xmpp.de", prefix + "@muc.xmpp.de"
    clients, created = [], []
    sender = None
    node = None
    database = sqlite3.connect("file:/var/lib/xmpp-push/state.sqlite3?mode=ro", uri=True)
    try:
        for name in names:
            result = subprocess.run(["prosodyctl", "register", name, "xmpp.de", password], capture_output=True)
            if result.returncode:
                raise RuntimeError("Could not create disposable probe account")
            created.append(name)
        sender = await connect(names[0] + "@xmpp.de", password)
        clients.append(sender)
        sender.register_plugin("xep_0045")
        sender.send_presence()
        await sender.plugin["xep_0045"].join_muc_wait(room, "Sender", maxstanzas=0, timeout=15)
        configure = ET.Element("{http://jabber.org/protocol/muc#owner}query")
        ET.SubElement(configure, f"{{{FORMS}}}x", {"type": "submit"})
        await request(sender, room, configure)

        receiver = await connect(receiver_jid, password)
        clients.append(receiver)
        receiver.register_plugin("xep_0045")
        receiver.send_presence()
        await receiver.plugin["xep_0045"].join_muc_wait(room, "Receiver", maxstanzas=0, timeout=15)
        for enabled in [True, False, True]:
            await preference(receiver, room, enabled)
        print("MUC registration and same-nickname on/off/status checks passed", flush=True)

        command = ET.Element(f"{{{COMMANDS}}}command", {"node": "register-device", "action": "execute"})
        form = ET.SubElement(command, f"{{{FORMS}}}x", {"type": "submit"})
        for name, value in [("provider", PROVIDER), ("device-token", token)]:
            form_field(form, name, value)
        result = await request(receiver, PUSH_JID, command)
        node = result.xml.find(f"{{{COMMANDS}}}command/{{{FORMS}}}x/{{{FORMS}}}field[@var='node']/{{{FORMS}}}value").text
        key = secrets.token_bytes(16)
        enable = ET.Element(f"{{{PUSH}}}enable", {"jid": PUSH_JID, "node": node})
        ET.SubElement(enable, f"{{{ENCRYPT}}}encrypt", {"alg": "aes-128-gcm"}).text = base64.b64encode(key).decode()
        ET.SubElement(enable, f"{{{PRIORITY}}}priority")
        ET.SubElement(enable, "{tigase:push:filter:ignore-unknown:0}ignore-unknown")
        group = ET.SubElement(enable, f"{{{GROUP_FILTER}}}groupchat")
        ET.SubElement(group, f"{{{GROUP_FILTER}}}room", {"jid": room, "allow": "mentioned", "nick": "Receiver"})
        await request(receiver, receiver_jid, enable)
        receiver.plugin["xep_0045"].leave_muc(room, "Receiver")
        await asyncio.sleep(0.5)
        await receiver.disconnect()
        await asyncio.sleep(0.5)
        sender.send_message(mto=room, mtype="groupchat", mbody="Ordinary synthetic group message")
        for _ in range(150):
            row = database.execute("SELECT 1 FROM outbox WHERE node=?", (node,)).fetchone()
            assert row is None, "Ordinary group text must not notify in mentions-only mode"
            await asyncio.sleep(0.01)
        print("Mentions-only filter suppressed ordinary group text", flush=True)
        message = sender.Message()
        message["to"], message["type"], message["body"] = room, "groupchat", "Synthetic @Receiver group mention"
        ET.SubElement(message.xml, "{urn:xmpp:reference:0}reference",
            {"type": "mention", "uri": "xmpp:" + room + "/Receiver"})
        message.send()
        payload = None
        for _ in range(1500):
            row = database.execute("SELECT payload FROM outbox WHERE node=? AND kind='alert'", (node,)).fetchone()
            if row:
                payload = json.loads(row[0])
                break
            await asyncio.sleep(0.01)
        assert payload is not None, "No group notification reached our private push outbox"
        cleartext = AESGCM(key).decrypt(base64.b64decode(payload["iv"]), base64.b64decode(payload["encrypted"]), None)
        notification = json.loads(cleartext)
        assert notification["type"] == "groupchat" and notification["sender"] == room
        assert notification["nickname"] == "Sender" and payload["account"] == receiver_jid
        assert payload["aps"].get("mutable-content") == 1, "Notification would not invoke the decrypting extension"
        print("Live MUC -> offline account -> push.xmpp.de passed; group sender, nickname and AES-GCM authentication verified", flush=True)
        print("Only a deliberately invalid APNs device token was used; no real recipient was notified", flush=True)
    finally:
        database.close()
        if sender is not None:
            try:
                query = ET.Element("{http://jabber.org/protocol/muc#owner}query")
                ET.SubElement(query, "{http://jabber.org/protocol/muc#owner}destroy")
                await request(sender, room, query)
            except Exception:
                print("Disposable room cleanup needs attention", flush=True)
        for client in clients:
            await client.disconnect()
        async with httpx.AsyncClient(trust_env=False) as http:
            response = await http.post("https://push.xmpp.de/unregister-device/" + PUSH_JID,
                json={"account": receiver_jid, "provider": PROVIDER, "device-token": token})
            assert response.status_code == 200, "Disposable push registration cleanup failed"
        for name in created:
            result = subprocess.run(["prosodyctl", "deluser", name + "@xmpp.de"], capture_output=True)
            assert result.returncode == 0, "Disposable account cleanup failed"
        print("Disposable room, push registration and accounts cleaned up", flush=True)


if __name__ == "__main__":
    logging.basicConfig(level=logging.CRITICAL)
    asyncio.run(run())
