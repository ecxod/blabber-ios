"""Root-only private-room/avatar contract probe; all accounts/rooms are disposable."""
import asyncio
import base64
import logging
import secrets
import subprocess
import xml.etree.ElementTree as ET

from live_probe import connect, request

FORMS = "jabber:x:data"
OWNER = "http://jabber.org/protocol/muc#owner"
ADMIN = "http://jabber.org/protocol/muc#admin"
USER = "http://jabber.org/protocol/muc#user"
DISCO = "http://jabber.org/protocol/disco#info"
VCARD = "vcard-temp"
# A synthetic transparent one-pixel PNG, never a user's photo.
IMAGE = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg=="


async def run():
    prefix = "group-create-probe-" + secrets.token_hex(4)
    names = [prefix + "-owner", prefix + "-member"]
    password = secrets.token_urlsafe(36)
    clients, accounts, rooms = [], [], []
    owner = None
    try:
        for name in names:
            result = subprocess.run(["prosodyctl", "register", name, "xmpp.de", password], capture_output=True)
            if result.returncode:
                raise RuntimeError("Could not create temporary group test account")
            accounts.append(name)
            client = await connect(name + "@xmpp.de", password)
            clients.append(client)
            client.register_plugin("xep_0045")
            client.send_presence()
        owner, member = clients

        # Encryption itself is a client choice. Both choices require the same
        # server-side private membership/JID settings used by the app's form.
        for mode in ["encrypted", "unencrypted"]:
            room = prefix + "-" + mode + "@muc.xmpp.de"
            await owner.plugin["xep_0045"].join_muc_wait(room, "Owner", maxstanzas=0, timeout=15)
            rooms.append(room)
            query = ET.Element(f"{{{OWNER}}}query")
            form = ET.SubElement(query, f"{{{FORMS}}}x", {"type": "submit"})
            for name, value in [("FORM_TYPE", OWNER.replace("#owner", "#roomconfig")),
                                ("muc#roomconfig_roomname", "Synthetic private group"),
                                ("muc#roomconfig_membersonly", "1"),
                                ("muc#roomconfig_publicroom", "0"),
                                ("muc#roomconfig_whois", "anyone")]:
                ET.SubElement(ET.SubElement(form, f"{{{FORMS}}}field", {"var": name}), f"{{{FORMS}}}value").text = value
            await request(owner, room, query)
            info = await request(owner, room, ET.Element(f"{{{DISCO}}}query"), "get")
            features = {e.get("var") for e in info.xml.findall(f"{{{DISCO}}}query/{{{DISCO}}}feature")}
            assert {"muc_membersonly", "muc_nonanonymous", "muc_hidden"} <= features
            rejected = asyncio.get_running_loop().create_future()
            def rejection(presence):
                if presence['from'].bare == room and not rejected.done():
                    rejected.set_result(presence['error']['condition'])
            member.add_event_handler('presence_error', rejection)
            try:
                attempt = member.Presence()
                attempt['to'] = room + '/Outside'
                attempt.append(ET.Element('{http://jabber.org/protocol/muc}x'))
                attempt.send()
                condition = await asyncio.wait_for(rejected, timeout=15)
                assert condition in {'registration-required', 'forbidden', 'not-authorized'}, condition
            finally:
                member.del_event_handler('presence_error', rejection)
            affiliation = ET.Element(f"{{{ADMIN}}}query")
            ET.SubElement(affiliation, f"{{{ADMIN}}}item", {"jid": names[1] + "@xmpp.de", "affiliation": "member"})
            await request(owner, room, affiliation)
            own, _, occupants, _ = await member.plugin["xep_0045"].join_muc_wait(room, "Member", maxstanzas=0, timeout=15)
            real_jids = {item.get('jid', '').split('/', 1)[0] for presence in [own, *occupants]
                         for item in presence.xml.findall(f'{{{USER}}}x/{{{USER}}}item')}
            assert names[0] + "@xmpp.de" in real_jids, "Invited members need real JIDs for OMEMO"
            card = ET.Element(f"{{{VCARD}}}vCard")
            photo = ET.SubElement(card, f"{{{VCARD}}}PHOTO")
            ET.SubElement(photo, f"{{{VCARD}}}TYPE").text = "image/png"
            ET.SubElement(photo, f"{{{VCARD}}}BINVAL").text = IMAGE
            await request(owner, room, card)
            received = await request(member, room, ET.Element(f"{{{VCARD}}}vCard"), "get")
            image = received.xml.find(f"{{{VCARD}}}vCard/{{{VCARD}}}PHOTO/{{{VCARD}}}BINVAL")
            assert image is not None and base64.b64decode(image.text) == base64.b64decode(IMAGE)
            print("Private group contract passed:", mode, "privacy, outsider rejection, member JIDs and group-image round trip", flush=True)
    finally:
        cleanup_failed = False
        if owner is not None:
            for room in rooms:
                try:
                    destroy = ET.Element(f"{{{OWNER}}}query")
                    ET.SubElement(destroy, f"{{{OWNER}}}destroy")
                    await request(owner, room, destroy)
                except Exception:
                    cleanup_failed = True
        for client in clients:
            try:
                await asyncio.wait_for(client.disconnect(), timeout=10)
            except Exception:
                cleanup_failed = True
        for name in accounts:
            result = subprocess.run(["prosodyctl", "deluser", name + "@xmpp.de"], capture_output=True)
            if result.returncode:
                cleanup_failed = True
        if cleanup_failed:
            raise RuntimeError("Private group probe cleanup needs attention")
        print("Temporary group rooms and accounts removed", flush=True)



if __name__ == "__main__":
    logging.basicConfig(level=logging.CRITICAL)
    asyncio.run(run())
