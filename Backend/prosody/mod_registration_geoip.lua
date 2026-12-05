-- Add local GeoIP country metadata before mod_watchregistrations formats its
-- existing notification. No HTTP lookups, subprocesses or recipient changes.
local ip = require "prosody.util.ip";
local mmdb = require "mmdb";
local database_path = module:get_option_string("registration_geoip_database", "/var/lib/GeoIP/GeoLite2-Country.mmdb");
local database;

local function reload_database()
    local ok, value = pcall(mmdb.read, database_path);
    if ok and value then
        database = value;
    else
        -- Keep a working snapshot if the database is temporarily being updated.
        module:log("warn", "Could not reload the local registration GeoIP database; country lookup may be unavailable");
    end
    return 3600;
end
reload_database();
module:add_timer(3600, reload_database);

local function country_for(address)
    if type(address) ~= "string" or #address > 64 or not database then return nil; end
    local parsed = ip.new_ip(address);
    if not parsed or parsed.private then return nil; end
    local ok, result;
    if parsed.proto == "IPv4" then
        ok, result = pcall(database.search_ipv4, database, parsed.normal);
    else
        -- The reader accepts hexadecimal IPv6 notation. Convert IPv4-mapped
        -- IPv6 addresses too, without relying on its textual dotted-tail parser.
        local words = {};
        for offset = 1, 16, 2 do
            words[#words + 1] = string.format("%x", string.unpack(">I2", parsed.packed, offset));
        end
        ok, result = pcall(database.search_ipv6, database, table.concat(words, ":"));
    end
    local country = ok and type(result) == "table" and result.country;
    local name = country and country.names and country.names.en;
    if type(name) ~= "string" or #name == 0 or #name > 128 or name:find("[%c]") then return nil; end
    return name, country.iso_code;
end

module:hook("user-registered", function (event)
    -- Always set the placeholder, including for administrative registrations,
    -- missing/invalid/private IPs and database failures.
    event.countrysuffix = "";
    local address = event.ip or event.session and event.session.ip;
    local ok, name, code = pcall(country_for, address);
    if ok and name then
        event.country = name;
        event.countrycode = code;
        event.countrysuffix = " from " .. name;
    end
end, 100);
