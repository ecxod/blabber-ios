-- Deployment guard for the old and new private Blabber push components.
module:depends("cloud_notify_extensions");

local st = require "util.stanza";
local xmlns_push = "urn:xmpp:push:0";
local xmlns_encrypt = "tigase:push:encrypt:0";
local private_components = { ["push.xmpp.de"] = true; ["push-blabber.xmpp.de"] = true; };

module:hook("cloud_notify/registration", function(event)
    if not private_components[event.push_info.jid] then return; end
    local enable = event.stanza:get_child("enable", xmlns_push);
    if not enable or not enable:get_child("encrypt", xmlns_encrypt) then
        event.origin.send(st.error_reply(event.stanza, "modify", "not-acceptable",
            "Encrypted notifications are required for private Blabber push"));
        return false;
    end
end, 100);

module:hook("cloud_notify/push", function(event)
    if private_components[event.push_info.jid] and not event.original_stanza then
        event.reason = "Empty ping suppressed for private encrypted push";
        return true;
    end
end, 100);
