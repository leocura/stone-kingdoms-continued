-- Pure YAML localization loader with zero _G writes or require-time I/O side effects.

local yaml = require("libraries.yaml.yaml")

local Locale = {}
Locale.__index = Locale

Locale.DEFAULT_LANG = "ENG"
Locale.DEFAULT_FOLDER = "locale"

Locale.SUPPORTED_UI_LOCALES = {
    "DEU", "ENG", "FRA", "ITA", "POL", "POR", "RUS", "UKR", "HUN",
}

Locale.DISPLAY_NAMES = {
    DEU = "Deutsch",
    ENG = "English",
    FRA = "Français",
    ITA = "Italiano",
    POL = "Polski",
    POR = "Português",
    RUS = "Русский",
    UKR = "Українська",
    HUN = "Magyar",
}

Locale.ALLOWED_LOCALES = {
    AFR = true, ARA = true, BRA = true, BUL = true, CAT = true, CES = true,
    CHN = true, CZE = true, DAN = true, DEU = true, ELL = true, ENG = true,
    ESP = true, EST = true, FIN = true, FRA = true, HEB = true, HUN = true,
    ITA = true, JPN = true, KOR = true, LAV = true, LIT = true, MKD = true,
    NLD = true, NOR = true, POL = true, POR = true, RON = true, RUS = true,
    SPA = true, SRP = true, SWE = true, TUR = true, UKR = true, VIE = true,
    ZHO = true,
}

local function deepCopy(val)
    if type(val) ~= "table" then
        return val
    end
    local copy = {}
    for k, v in pairs(val) do
        copy[k] = deepCopy(v)
    end
    return copy
end

local function tableMerge(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) == "table" then
                tableMerge(dst[k], v)
            else
                dst[k] = deepCopy(v)
            end
        else
            dst[k] = v
        end
    end
    return dst
end

local function readFile(path)
    if love and love.filesystem and love.filesystem.read then
        local content, err = love.filesystem.read("string", path)
        if content then
            return content
        end
        return nil, err
    end
    local f, err = io.open(path, "rb")
    if not f then
        return nil, err
    end
    local content = f:read("*a")
    f:close()
    return content
end

local function fileExists(path)
    if love and love.filesystem and love.filesystem.getInfo then
        local info = love.filesystem.getInfo(path)
        return info ~= nil and info.type == "file"
    end
    local f = io.open(path, "rb")
    if f then
        f:close()
        return true
    end
    return false
end

function Locale.isValidLangCode(langCode)
    if type(langCode) ~= "string" or not langCode:match("^[A-Za-z]+$") then
        return false
    end
    return Locale.ALLOWED_LOCALES[string.upper(langCode)] == true
end

---@param opts? table Optional { folder = "locale", lang = "ENG" }
---@return table
function Locale.new(opts)
    local options = opts or {}
    local folder = options.folder or Locale.DEFAULT_FOLDER
    if type(folder) ~= "string" or folder == "" or folder:find("..", 1, true) or folder:sub(1, 1) == "/" then
        error("Locale.new: invalid locale folder path", 2)
    end
    local self = setmetatable({
        folder = folder,
        currentLanguage = Locale.DEFAULT_LANG,
        base = nil,
        cache = {},
        lines = {},
    }, Locale)
    self:loadBase()
    self:loadLanguage(options.lang or Locale.DEFAULT_LANG)
    return self
end

function Locale:loadBase()
    local content, err = readFile(self.folder .. "/source/strings.yaml")
    if not content then
        error(string.format("Locale: failed to load base strings.yaml: %s", tostring(err)), 2)
    end
    local parsed = yaml.eval(content)
    self.base = deepCopy(parsed)
    self.cache.ENG = deepCopy(parsed)
    self.lines = deepCopy(parsed)
    return self.base
end

function Locale:ensureLocaleLoaded(langCode)
    if type(langCode) ~= "string" or langCode == "" then
        return nil
    end
    if not Locale.isValidLangCode(langCode) then
        return nil
    end
    local canonical = string.upper(langCode)
    if self.cache[canonical] then
        return self.cache[canonical]
    end
    local path = self.folder .. "/" .. string.lower(canonical) .. ".yaml"
    if not fileExists(path) then
        return nil
    end
    local content = readFile(path)
    if not content then
        return nil
    end
    local ok, parsed = pcall(yaml.eval, content)
    if not ok or type(parsed) ~= "table" then
        return nil
    end
    self.cache[canonical] = parsed
    return parsed
end

function Locale:loadLanguage(langCode)
    local canonical = (type(langCode) == "string" and Locale.isValidLangCode(langCode))
        and string.upper(langCode)
        or nil
    local langData = canonical and self:ensureLocaleLoaded(canonical) or nil
    if not langData then
        self.currentLanguage = Locale.DEFAULT_LANG
        self.lines = tableMerge(deepCopy(self.base or {}), self.cache.ENG or {})
        return false
    end
    self.currentLanguage = canonical
    self.lines = tableMerge(deepCopy(self.base or {}), langData)
    return true
end

---Dotted lookup into loaded localization tree (e.g. "mission1.name").
---@param dottedKey string
---@param fallback? string
---@return any
function Locale:get(dottedKey, fallback)
    if type(dottedKey) ~= "string" or dottedKey == "" then
        return fallback
    end
    local node = self.lines
    for segment in dottedKey:gmatch("[^%.]+") do
        if type(node) ~= "table" then
            return fallback
        end
        node = node[segment]
    end
    if node == nil then
        return fallback
    end
    return node
end

function Locale:format(dottedKey, fallback, ...)
    local tmpl = self:get(dottedKey, fallback)
    if type(tmpl) ~= "string" then
        return fallback or dottedKey
    end
    return string.format(tmpl, ...)
end

return Locale
