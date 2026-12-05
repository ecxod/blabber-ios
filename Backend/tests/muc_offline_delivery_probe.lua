-- Run with Lua 5.4; no server or network access. Exercise the actual module hooks.
local source = arg[1] or "Backend/prosody/mod_muc_offline_delivery.lua";
local function node(name, attrs, text, children)
    local value = { name = name; attr = attrs or {}; text = text; children = children or {} };
    function value:get_child(wanted, xmlns)
        for _, child in ipairs(self.children) do
            if child.name == wanted and (not xmlns or child.attr.xmlns == xmlns) then return child; end;
        end;
    end;
    function value:get_child_text(wanted)
        local child = self:get_child(wanted); return child and child.text;
    end;
    function value:childtags(wanted)
        local i = 0;
        return function()
            repeat i = i + 1; until not self.children[i] or self.children[i].name == wanted;
            return self.children[i];
        end;
    end;
    return value;
end;
local function bare(value) return value:match("^[^/]+") end;
package.preload["util.jid"] = function() return { bare = bare; host = function(v) return bare(v):match("@(.+)$") end; split = function(v) return v:match("^([^@]+)@([^/]+)") end } end;
package.preload["util.encodings"] = function() return { stringprep = { resourceprep = function(v) return v ~= "" and v or nil end } } end;
package.preload["util.stanza"] = function() return {
    reply = function() return { success = true } end;
    error_reply = function(_, _, condition) return { error = condition } end;
    clone = function(s) local attrs = {}; for k,v in pairs(s.attr) do attrs[k] = v end; return { attr = attrs } end;
} end;

local room = { jid = "probe@muc.xmpp.de"; members = {}; occupants = {}; private = false };
function room:each_affiliation()
    local previous;
    return function()
        local name, member = next(self.members, previous); previous = name;
        if name then return name, member.role, member.data end;
    end;
end;
function room:get_occupant_by_nick(nick) return self.occupants[nick] end;
function room:get_affiliation(who) return self.members[who] and self.members[who].role end;
function room:get_affiliation_data(who) return self.members[who] and self.members[who].data end;
function room:get_members_only() return self.private end;
function room:set_affiliation(actor, who, role, _, data)
    assert(actor == true); self.members[who] = { role = role; data = data }; return true;
end;
local hooks, sent, reply = {}, {}, nil;
module = {};
function module:depends(name) assert(name == "muc"); return { get_room_from_jid = function(v) if v == room.jid then return room end end } end;
function module:get_option_boolean() return true end;
function module:add_item(_, field) assert(field.var == "{http://tigase.org/protocol/muc}offline") end;
function module:hook(name, handler) hooks[name] = handler end;
function module:send(stanza) table.insert(sent, stanza) end;
function module:log() end;
dofile(source);
local sender, receiver = "sender@xmpp.de", "receiver@xmpp.de";
local function request(enabled, nick, from)
    local fields = {};
    for key, value in pairs({ FORM_TYPE = "http://jabber.org/protocol/muc#register";
        ["muc#register_roomnick"] = nick or "Receiver";
        ["{http://tigase.org/protocol/muc}offline"] = enabled }) do
        table.insert(fields, node("field", { var = key }, nil, { node("value", {}, value) }));
    end;
    local stanza = node("iq", { type = "set"; from = (from or receiver).."/phone"; to = room.jid }, nil, {
        node("query", { xmlns = "jabber:iq:register" }, nil, {
            node("x", { xmlns = "jabber:x:data"; type = "submit" }, nil, fields)
        })
    });
    reply = nil;
    assert(hooks["iq/bare/jabber:iq:register:query"]({ stanza = stanza; origin = { send = function(v) reply = v end } }));
    return reply;
end;
room.members[receiver] = { role = "member"; data = { reserved_nickname = "Receiver"; untouched = 42 } };
assert(request("1").success and room.members[receiver].data.offline_delivery == true);
assert(request("0").success and room.members[receiver].data.offline_delivery == false);
assert(room.members[receiver].data.untouched == 42); -- same nick, existing state preserved
assert(request("invalid").error == "bad-request");
room.private = true; room.members[receiver] = nil;
assert(request("1").error == "registration-required" and room.members[receiver] == nil);
room.private = false;
assert(request("1", "Foreign", "someone@elsewhere.test").error == "registration-required");
assert(request("1").success and room.members[receiver].role == "member");
room.members["other@xmpp.de"] = { role = "member"; data = { reserved_nickname = "Reserved"; offline_delivery = false } };
assert(request("1", "Reserved").error == "conflict");
room.members[receiver].role = "outcast";
assert(request("1").error == "forbidden");
room.members[receiver].role = "member";

local stanza = node("message", { type = "groupchat"; from = room.jid.."/Sender"; to = room.jid });
room.occupants[stanza.attr.from] = { bare_jid = sender };
local function deliver() sent = {}; hooks["muc-add-history"]({ room = room; stanza = stanza }); return #sent end;
assert(deliver() == 1 and sent[1].attr.to == receiver and stanza.attr.to == room.jid);
room.members[receiver].data.offline_delivery = false;
assert(deliver() == 0); -- explicit opt-out must win even when defaults are enabled
room.members[receiver].data.offline_delivery = true;
room.occupants[room.jid.."/Receiver"] = { bare_jid = receiver };
assert(deliver() == 0); -- no duplicate while present
room.occupants[room.jid.."/Receiver"] = nil;
room.members[receiver].role = "outcast";
assert(deliver() == 0); -- banned members receive nothing
room.members[receiver].role = "member";
room.occupants[stanza.attr.from].bare_jid = receiver;
assert(deliver() == 0); -- another nick of our own account must not cause self-push
print("MUC push module checks passed: toggles, opt-out, affiliation/privacy, nick conflicts, offline delivery and self-echo");

package.preload["core.rostermanager"] = function() return { is_contact_subscribed = function() return false end } end;
module.host = "xmpp.de";
dofile(arg[2] or "Backend/prosody/mod_cloud_notify_filters.lua");
local info = { filter_unknown = true; groupchat_rules = { [room.jid] = { when = "always"; nick = "Receiver" } } };
stanza.attr.to = receiver;
local event = { push_info = info; original_stanza = stanza };
assert(handle_push(event) == nil); -- a configured room is known even without a roster entry
info.groupchat_rules[room.jid].when = "never"; assert(handle_push(event) == true);
info.groupchat_rules[room.jid].when = "mentioned"; assert(handle_push(event) == true);
stanza.children = { node("reference", { xmlns = "urn:xmpp:reference:0"; type = "mention"; uri = "xmpp:"..receiver }) };
assert(handle_push(event) == nil);
info.muted_jids = { [room.jid] = true }; assert(handle_push(event) == true); info.muted_jids = nil;
info.groupchat_rules[room.jid].when = "mentioned";
stanza.children = { node("body", {}, "hello @Receiver!") }; assert(handle_push(event) == nil);
stanza.children = { node("body", {}, "hello @ReceiverLong") }; assert(handle_push(event) == true);
stanza.children = { node("body", {}, "mail@Receiver") }; assert(handle_push(event) == true);
info.groupchat_rules[room.jid].nick = "Receiver Name";
stanza.children = { node("reference", { xmlns = "urn:xmpp:reference:0"; type = "mention"; uri = "xmpp:"..room.jid.."/Receiver%20Name" }) };
assert(handle_push(event) == nil);
info.groupchat_rules = {}; assert(handle_push(event) == true); -- unrecognized room stays filtered
stanza.attr.type = "chat"; assert(handle_push(event) == true); -- unknown direct sender still filtered
print("Push filter checks passed: known rooms, mute, mentions and unknown-sender protection");

local self_message = node("message", { type = "chat"; from = receiver.."/phone"; to = receiver.."/tablet" });
assert(handle_push({ push_info = {}; original_stanza = self_message }) == true);
self_message.attr.to = receiver;
assert(handle_push({ push_info = {}; original_stanza = self_message }) == true);
self_message.attr.from = sender.."/phone";
assert(handle_push({ push_info = {}; original_stanza = self_message }) == nil);
print("Notes push checks passed: self messages suppressed across resources; ordinary direct messages unaffected");
