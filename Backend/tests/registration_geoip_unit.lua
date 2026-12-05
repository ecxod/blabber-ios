local handler, timer;
local available = true;
local lookups = 0;
local parsed = {
    ["23.191.200.12"] = {proto = "IPv4", normal = "23.191.200.12"};
    ["192.168.1.6"] = {proto = "IPv4", normal = "192.168.1.6", private = true};
    ["2001:4860::1"] = {proto = "IPv6", packed = string.pack(">I2I2I2I2I2I2I2I2", 0x2001, 0x4860, 0, 0, 0, 0, 0, 1)};
    ["192.0.2.1"] = {proto = "IPv4", normal = "192.0.2.1"};
};
package.preload["prosody.util.ip"] = function() return {new_ip = function(address) return parsed[address]; end}; end;
package.preload["mmdb"] = function()
    return {read = function()
        if not available then return nil, "missing database"; end
        return {
            search_ipv4 = function(_, address)
                lookups = lookups + 1;
                if address == "23.191.200.12" then
                    return {country = {iso_code = "US", names = {en = "United States"}}, city = {names = {en = "Must not be used"}}};
                end
            end;
            search_ipv6 = function(_, address)
                lookups = lookups + 1;
                assert(address == "2001:4860:0:0:0:0:0:1");
                return {country = {iso_code = "DE", names = {en = "Germany"}}};
            end;
        };
    end};
end;
module = {
    get_option_string = function(_, _, default) return default; end;
    log = function() end;
    add_timer = function(_, _, callback) timer = callback; end;
    hook = function(_, event, callback, priority)
        assert(event == "user-registered" and priority == 100);
        handler = callback;
    end;
};
dofile("Backend/prosody/mod_registration_geoip.lua");
local event = {session = {ip = "23.191.200.12"}}; handler(event);
assert(event.countrysuffix == " from United States" and event.countrycode == "US");
local ipv6 = {ip = "2001:4860::1"}; handler(ipv6); assert(ipv6.countrysuffix == " from Germany");
local private = {ip = "192.168.1.6"}; local before = lookups; handler(private);
assert(private.countrysuffix == "" and lookups == before);
for _, event in ipairs({{}, {session = {}}, {ip = "invalid"}, {ip = "192.0.2.1"}}) do
    handler(event); assert(event.countrysuffix == "");
end
-- A failed refresh retains the already loaded snapshot.
available = false; assert(timer() == 3600);
local retained = {ip = "23.191.200.12"}; handler(retained); assert(retained.countrycode == "US");
-- Starting without a database still leaves registrations/notifications usable.
dofile("Backend/prosody/mod_registration_geoip.lua");
local missing = {ip = "23.191.200.12"}; handler(missing); assert(missing.countrysuffix == "");
print("Registration GeoIP unit checks passed: country-only enrichment, priority, IPv4/IPv6, private/unknown IPs and database failures");
