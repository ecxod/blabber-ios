"""Root-only live self-chat probe; removes its single synthetic account."""
import asyncio
import logging
import secrets
import subprocess

from live_probe import connect


async def run():
    name = "self-chat-probe-" + secrets.token_hex(4)
    jid = name + "@xmpp.de"
    password = secrets.token_urlsafe(36)
    client = None
    created = False
    try:
        result = subprocess.run(["prosodyctl", "register", name, "xmpp.de", password], capture_output=True)
        if result.returncode:
            raise RuntimeError("Could not create temporary self-chat account")
        created = True
        client = await connect(jid, password)
        received = asyncio.Queue()
        client.add_event_handler("message", lambda message: received.put_nowait(message))
        client.send_presence()
        body = "Synthetic self-chat round trip " + secrets.token_hex(12)
        client.send_message(mto=jid, mtype="chat", mbody=body)
        async with asyncio.timeout(15):
            while True:
                message = await received.get()
                if message["body"] == body:
                    if message["from"].bare != jid or message["to"].bare != jid:
                        raise RuntimeError("Self-chat address mismatch")
                    break
        print("Live self-chat passed: TLS login and own-JID message round trip")
    finally:
        if client is not None:
            await client.disconnect()
        if created:
            result = subprocess.run(["prosodyctl", "deluser", jid], capture_output=True)
            if result.returncode:
                raise RuntimeError("Temporary self-chat account cleanup failed")
            print("Temporary self-chat account removed")


if __name__ == "__main__":
    logging.basicConfig(level=logging.CRITICAL)
    asyncio.run(run())
