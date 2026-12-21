"""Root-only obsi integration probe. Creates/removes two synthetic XMPP accounts."""
import asyncio
import json
import logging
from pathlib import Path
import secrets
import subprocess
import time
import xml.etree.ElementTree as ET
import base64

import httpx
from slixmpp import ClientXMPP

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gateway import COMMANDS, DISCO, ENCRYPT, FORMS, PRIORITY, PROVIDER, PUSH, PUSH_JID


def invalid_token_rejections_observed(log):
    # A generic HTTP 400 also covers TopicDisallowed and cannot pass this probe.
    return all("rejected a " + kind + " notification (HTTP 400, reason BadDeviceToken)" in log
               for kind in ("alert", "voip"))


async def connect(jid, password):
    client = ClientXMPP(jid, password)
    client.enable_starttls = False
    client.enable_plaintext = False
    ready = asyncio.Event()
    client.add_event_handler("session_start", lambda _: ready.set(), disposable=True)
    client.connect(host="xmpp.de", port=5223)
    await asyncio.wait_for(ready.wait(), timeout=20)
    return client


async def request(client, destination, element, kind="set"):
    iq = client.Iq()
    iq["type"], iq["to"] = kind, destination
    iq.append(element)
    return await iq.send(timeout=15)


async def run():
    prefix = "push-probe-" + secrets.token_hex(4)
    names = [prefix + "-r", prefix + "-s"]
    password = secrets.token_urlsafe(36)
    clients, created = [], []
    receiver = None
    jid = names[0] + "@xmpp.de"
    log = Path("/var/log/xmpp-push/gateway.log")
    offset = log.stat().st_size
    try:
        for name in names:
            result = subprocess.run(["prosodyctl", "register", name, "xmpp.de", password], capture_output=True)
            if result.returncode:
                raise RuntimeError("Could not create temporary probe account")
            created.append(name)
        receiver = await connect(jid, password)
        clients.append(receiver)
        result = await request(receiver, jid, ET.Element(f"{{{DISCO}}}query"), "get")
        features = [f.get("var") for f in result.xml.findall(f"{{{DISCO}}}query/{{{DISCO}}}feature")]
        required = {ENCRYPT, "tigase:push:encrypt:aes-128-gcm", PRIORITY,
                    "tigase:push:filter:groupchat:0", "tigase:push:filter:muted:0", "tigase:push:jingle:0"}
        if not required.issubset(features):
            raise RuntimeError("Account discovery lacks required push features")
        command = ET.Element(f"{{{COMMANDS}}}command", {"node": "register-device", "action": "execute"})
        form = ET.SubElement(command, f"{{{FORMS}}}x", {"type": "submit"})
        for name, value in (("provider", PROVIDER), ("device-token", "00" * 32), ("device-second-token", "00" * 32)):
            ET.SubElement(ET.SubElement(form, f"{{{FORMS}}}field", {"var": name, "type": "text-single"}), f"{{{FORMS}}}value").text = value
        result = await request(receiver, PUSH_JID, command)
        node = result.xml.find(f"{{{COMMANDS}}}command/{{{FORMS}}}x/{{{FORMS}}}field[@var='node']/{{{FORMS}}}value").text
        enable = ET.Element(f"{{{PUSH}}}enable", {"jid": PUSH_JID, "node": node})
        ET.SubElement(enable, f"{{{ENCRYPT}}}encrypt", {"alg": "aes-128-gcm"}).text = base64.b64encode(secrets.token_bytes(16)).decode()
        ET.SubElement(enable, f"{{{PRIORITY}}}priority")
        ET.SubElement(enable, "{tigase:push:jingle:0}jingle")
        await request(receiver, jid, enable)
        receiver.send_presence()
        await asyncio.sleep(0.5)
        await receiver.disconnect()
        sender = await connect(names[1] + "@xmpp.de", password)
        clients.append(sender)
        sender.send_presence()
        sender.send_message(mto=jid, mtype="chat", mbody="Synthetic private gateway probe")
        await asyncio.sleep(3)
        message = sender.Message()
        message["to"], message["type"] = jid, "chat"
        propose = ET.SubElement(message.xml, "{urn:xmpp:jingle-message:0}propose", {"id": secrets.token_hex(12)})
        ET.SubElement(propose, "{urn:xmpp:jingle:apps:rtp:1}description", {"media": "audio"})
        message.send()
        for _ in range(20):
            await asyncio.sleep(1)
            with log.open() as stream:
                stream.seek(offset)
                recent = stream.read()
            if invalid_token_rejections_observed(recent):
                print("Live integration passed: account discovery, device registration, encrypted message and VoIP forwarding to APNs")
                print("Apple reported BadDeviceToken for both deliberately invalid tokens; no real recipient was notified")
                print("Topic authorization and CallKit delivery still require a real-device test")
                break
        else:
            raise RuntimeError("Did not observe BadDeviceToken for both relay paths; check APNs reasons and gateway version")
    finally:
        for client in clients:
            await client.disconnect()
        async with httpx.AsyncClient(trust_env=False) as http:
            response = await http.post("https://push.xmpp.de/unregister-device/" + PUSH_JID,
                json={"account": jid, "provider": PROVIDER, "device-token": "00" * 32})
            if response.status_code != 200:
                print("Probe push registration cleanup needs attention")
        for name in created:
            result = subprocess.run(["prosodyctl", "deluser", name + "@xmpp.de"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if result.returncode:
                raise RuntimeError("Temporary probe account cleanup failed")
        print("Temporary probe accounts removed")


if __name__ == "__main__":
    logging.basicConfig(level=logging.CRITICAL)
    asyncio.run(run())
