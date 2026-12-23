-- vim: st=4 sts=4 sw=4 et:
--- Network backend using [LuaSocket](http://w3.impa.br/~diego/software/luasocket/home.html).
-- This module should be used when the LuaSocket library is available. Note
-- that the HTTPS support depends on the [LuaSec](https://github.com/brunoos/luasec)
-- library (or bundled lua-https). This library is not required for plain HTTP.
--
-- @module raven.senders.luasocket
-- @copyright 2014-2017 CloudFlare, Inc.
-- @license BSD 3-clause (see LICENSE file)

local util = require 'libraries.raven.util'

-- try to load luassl / lua-https (not mandatory, so do not hard fail if missing)
local https
local osName = love and love.system and love.system.getOS and love.system.getOS() or "Unknown"
if osName == "Windows" or osName == "Linux" then
    local ok, val = pcall(require, "https")
    if ok then
        print("https module loaded successfully")
        https = val
    else
        print("failed to load https module, will not error report")
    end
else
    print("os is not windows/linux, not sending sentry requests")
end

local pairs = pairs
local setmetatable = setmetatable
local parse_dsn = util.parse_dsn
local generate_auth_header = util.generate_auth_header
local _VERSION = util._VERSION
local _M = {}

local DEFAULT_LINUX_CA_BUNDLES = {
    "/etc/ssl/certs/ca-certificates.crt",
    "/etc/pki/tls/certs/ca-bundle.crt",
    "/etc/ssl/ca-bundle.pem",
    "/etc/ssl/cert.pem",
}

local function detectSystemCaFile()
    if osName ~= "Linux" then
        return nil
    end
    for _, path in ipairs(DEFAULT_LINUX_CA_BUNDLES) do
        local f = io.open(path, "r")
        if f then
            f:close()
            return path
        end
    end
    return nil
end

_M.detectSystemCaFile = detectSystemCaFile

local mt = {}
mt.__index = mt

function mt:send(json_str)
    local opts = {
        method = "POST",
        headers = {
            ['Content-Type'] = 'application/json',
            ['User-Agent'] = "raven-lua-socket/" .. _VERSION,
            ['X-Sentry-Auth'] = generate_auth_header(self),
            ["Content-Length"] = tostring(#json_str),
        },
        data = json_str,
        verify_ssl = self.verify_ssl,
        verify = self.verify_ssl and "peer" or "none",
    }

    if self.cafile then
        opts.cafile = self.cafile
    end

    -- set master opts (if any), preserving explicit verify_ssl unless overridden
    if self.opts then
        for h, v in pairs(self.opts) do
            opts[h] = v
        end
    end

    local code, body = self.factory(self.server, opts)
    if code ~= 200 then
        print("sentry request responded with", code)
        print(body)
        return false
    else
        print("sentry request successful")
    end

    return true
end

--- Configuration table for the luasocket/https sender.
-- @field dsn DSN string
-- @field verify_ssl Whether or not the SSL certificate is checked (boolean,
--  defaults to true)
-- @field cafile Path to a CA bundle (auto-detected on Linux when omitted)
-- @field factory Optional custom request function (for testing/injection)
-- @table sender_conf

--- Create a new sender object for the given DSN
-- @param conf Configuration table, see @{sender_conf}
-- @return A sender object
function _M.new(conf)
    if type(conf) ~= "table" then
        return nil, "configuration table required"
    end
    local obj, err = parse_dsn(conf.dsn)
    if not obj then
        return nil, err
    end

    local factory = conf.factory or (https and https.request)
    if not factory then
        return nil, "os not supported"
    end
    obj.factory = factory
    if conf.verify_ssl == nil then
        obj.verify_ssl = true
    else
        obj.verify_ssl = conf.verify_ssl == true
    end
    if obj.verify_ssl then
        obj.cafile = conf.cafile or detectSystemCaFile()
    else
        obj.cafile = conf.cafile
    end
    obj.opts = conf.opts

    return setmetatable(obj, mt)
end

return _M
