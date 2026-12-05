-- Run on obsi with the real Prosody IP parser and the local country database.
-- Does not register accounts, emit events on the live server or send messages.
local module_path = assert(arg[1], "Path to mod_registration_geoip.lua required");
local database_path = arg[2] or "/var/lib/GeoIP/GeoLite2-Country.mmdb";
local handler, timer;
module = {
    get_option_string = function(_, _, _) return database_path; end;
    log = function() end;
    add_timer = function(_, _, callback) timer = callback; end;
    hook = function(_, name, callback, priority)
        assert(name == "user-registered" and priority > 0);
        handler = callback;
    end;
};
assert(loadfile(module_path))();
local function lookup(address, expected)
    local event = { username = "synthetic-test", host = "xmpp.de", session = { ip = address } };
    handler(event);
    if expected then assert(event.country == expected, address .. " country mismatch"); end
    return event;
end
assert(lookup("23.191.200.12", "United States").countrysuffix == " from United States");
assert(lookup("8.8.8.8", "United States").countrycode == "US");
for _, address in ipairs({"127.0.0.1", "10.1.2.3", "192.168.1.6", "::1", "fd00::1", "not-an-ip", "192.0.2.1", "2001:db8::1"}) do
    assert(lookup(address).countrysuffix == "", "Unknown/private IP must not acquire a country");
end
assert(lookup("::ffff:23.191.200.12").country == "United States");
local ipv6 = lookup("2001:4860:4860::8888");
assert(ipv6.country ~= nil, "Public IPv6 lookup failed");
local direct = {ip = "23.191.200.12"}; handler(direct); assert(direct.countrycode == "US");
local administrative = {}; handler(administrative); assert(administrative.countrysuffix == "");
assert(timer() == 3600);
-- Missing database must keep ordinary registration notifications usable.
database_path = "/nonexistent/registration-geoip-test.mmdb";
assert(loadfile(module_path))();
assert(lookup("23.191.200.12").countrysuffix == "");
print("Registration GeoIP passed: IPv4/IPv6/mapped IPv6, private/unknown IPs, missing sessions/database and hourly reload; no notifications sent");
