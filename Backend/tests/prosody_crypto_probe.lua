-- Offline probe, run with obsi's Prosody/Lua libraries. Uses only synthetic data.
package.path = "/usr/lib/prosody/?.lua;/usr/lib/prosody/prosody/?.lua;/usr/share/lua/5.4/prosody/?.lua;" .. package.path;
package.cpath = "/usr/lib/x86_64-linux-gnu/lua/5.4/prosody/?.so;" .. package.cpath;
local crypto = require "util.crypto";
local base64 = require "util.encodings".base64;
local json = require "util.json";
local st = require "util.stanza";
module = { hook = function() end, log = function() end };
dofile("/var/lib/prosody/custom_plugins/mod_cloud_notify_encrypted.lua");
local key = string.rep("k", 16);
local event = {
    push_info = { encryption = { algorithm = "aes-128-gcm", key_base64 = base64.encode(key) } };
    push_summary = { ["message-count"] = "1" };
    original_stanza = st.message({ from = "sender@xmpp.de/test", to = "receiver@xmpp.de" }, "Synthetic test");
    notification_payload = st.stanza("notification", { xmlns = "urn:xmpp:push:0" });
};
handle_push(event);
local encrypted = event.notification_payload:get_child("encrypted", "tigase:push:encrypt:0");
assert(encrypted);
local ciphertext, iv = base64.decode(encrypted:get_text()), base64.decode(encrypted.attr.iv);
local plaintext = assert(crypto.aes_128_gcm_decrypt(key, iv, ciphertext));
assert(json.decode(plaintext).message == "Synthetic test");
local bad = ciphertext:sub(1, -2) .. string.char((ciphertext:byte(-1) + 1) % 256);
assert(not crypto.aes_128_gcm_decrypt(key, iv, bad));
print("Prosody AES-GCM: real tag, round-trip and tampering checks passed");
