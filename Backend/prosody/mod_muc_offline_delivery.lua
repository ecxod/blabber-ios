-- Based on Prosody Community Modules revision 4abb33a15897, module version 7 (MIT).
-- Local compatibility: update existing nick registrations, protect private rooms,
-- preserve explicit opt-outs and do not forward to banned members or the sender.
module:depends("muc");
local jid_util = require "util.jid";
local resourceprep = require "util.encodings".stringprep.resourceprep;
local st = require "util.stanza";

local default_enable = module:get_option_boolean("muc_offline_delivery_default", false);

module:add_item("muc-registration-field", {
	name = "offline_delivery";
	var = "{http://tigase.org/protocol/muc}offline";
	type = "boolean";
	label = "Receive messages while not connected to the room";
	value = default_enable;
});

module:hook("muc-registration-submitted", function (event)
	local deliver_offline = event.submitted_data.offline_delivery;
	event.affiliation_data.offline_delivery = deliver_offline;
end);

module:hook("muc-add-history", function (event)
	module:log("debug", "Broadcasting message to offline occupants...");
	local sent = 0;
	local room = event.room;
	for jid, affiliation, data in room:each_affiliation() do --luacheck: ignore 213/affiliation
		local reserved_nickname = data and data.reserved_nickname;
		local user_setting;
		if data then user_setting = data.offline_delivery; end;
		if affiliation ~= "outcast" and reserved_nickname and (user_setting == true or (user_setting == nil and default_enable)) then
			local is_absent = not room:get_occupant_by_nick(room.jid.."/"..reserved_nickname);
			local sender = room:get_occupant_by_nick(event.stanza.attr.from);
			if sender and sender.bare_jid == jid then is_absent = false; end;
			if is_absent then
				module:log("debug", "Forwarding message to an offline registered member");
				local msg = st.clone(event.stanza);
				msg.attr.to = jid;
				module:send(msg);
				sent = sent + 1;
			end
		end
	end
	if sent > 0 then
		module:log("debug", "Sent message to %d offline occupants", sent);
	end
end);

-- Prosody 13 only updates registration data when the reserved nickname changes.
-- Handle the explicit offline-delivery form here so the existing Push switch can
-- toggle both ways without changing nick or relaxing core registration policy.
local function form_field(form, name)
    local value;
    for field in form:childtags("field") do
        if field.attr.var == name then
            if value ~= nil then return nil; end;
            value = field:get_child_text("value");
        end;
    end;
    return value;
end;

local function handle_registration_set(event)
    local stanza, origin = event.stanza, event.origin;
    local query = stanza:get_child("query", "jabber:iq:register");
    local form = query and query:get_child("x", "jabber:x:data");
    if not form then return; end;
    local value = form_field(form, "{http://tigase.org/protocol/muc}offline");
    if value == nil then return; end;
    local room = module:depends("muc").get_room_from_jid(jid_util.bare(stanza.attr.to));
    if not room then return; end;
    local function reject(condition)
        origin.send(st.error_reply(stanza, "cancel", condition));
        return true;
    end;
    if form.attr.type ~= "submit" or form_field(form, "FORM_TYPE") ~= "http://jabber.org/protocol/muc#register" then
        return reject("bad-request");
    end;
    local enabled;
    if value == "1" or value == "true" then enabled = true;
    elseif value == "0" or value == "false" then enabled = false;
    else return reject("bad-request"); end;
    local user_jid = jid_util.bare(stanza.attr.from);
    local affiliation = room:get_affiliation(user_jid);
    if affiliation == "outcast" then return reject("forbidden"); end;
    -- Public local rooms permit nick registration; private rooms still require
    -- existing membership. Foreign unaffiliated accounts follow the core policy.
    if not affiliation and (room:get_members_only() or jid_util.host(user_jid) ~= "xmpp.de") then
        return reject("registration-required");
    end;
    local nick = resourceprep(form_field(form, "muc#register_roomnick") or "", true);
    if not nick or nick == "" then return reject("bad-request"); end;
    local occupant = room:get_occupant_by_nick(room.jid.."/"..nick);
    if occupant and occupant.bare_jid ~= user_jid then return reject("conflict"); end;
    for other_jid, _, data in room:each_affiliation() do
        if other_jid ~= user_jid and data and data.reserved_nickname == nick then return reject("conflict"); end;
    end;
    local data = {};
    for key, old in pairs(room:get_affiliation_data(user_jid) or {}) do data[key] = old; end;
    data.reserved_nickname, data.offline_delivery = nick, enabled;
    local ok, err_type, err_condition = room:set_affiliation(true, user_jid, affiliation or "member", nil, data);
    if not ok then
        origin.send(st.error_reply(stanza, err_type, err_condition));
    else
        origin.send(st.reply(stanza));
    end;
    return true;
end;

-- Return the stored preference even for an already reserved nickname. This
-- avoids depending on a reload of the MUC core's optional registration form.
local function handle_registration_get(event)
    local stanza, origin = event.stanza, event.origin;
    local room = module:depends("muc").get_room_from_jid(jid_util.bare(stanza.attr.to));
    if not room then return; end;
    local user_jid = jid_util.bare(stanza.attr.from);
    if room:get_affiliation(user_jid) == "outcast" then return; end;
    local data = room:get_affiliation_data(user_jid);
    if not data or not data.reserved_nickname then return; end;
    local enabled = data.offline_delivery;
    if enabled == nil then enabled = default_enable; end;
    local reply = st.reply(stanza):query("jabber:iq:register")
        :tag("registered"):up():tag("username"):text(data.reserved_nickname):up()
        :tag("x", { xmlns = "jabber:x:data"; type = "result" });
    local function field(name, value, kind)
        reply:tag("field", { var = name; type = kind }):tag("value"):text(value):up():up();
    end;
    field("FORM_TYPE", "http://jabber.org/protocol/muc#register", "hidden");
    field("muc#register_roomnick", data.reserved_nickname, "text-single");
    field("{http://tigase.org/protocol/muc}offline", enabled and "1" or "0", "boolean");
    origin.send(reply:reset());
    return true;
end;

-- MUC registers one generic IQ event for both get and set in Prosody 13.
module:hook("iq/bare/jabber:iq:register:query", function(event)
    if event.stanza.attr.type == "set" then return handle_registration_set(event); end;
    if event.stanza.attr.type == "get" then return handle_registration_get(event); end;
end, 100);
