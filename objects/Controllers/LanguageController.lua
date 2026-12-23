local LANG = require("objects.Enums.Languages")
local LanguageController = _G.class("LanguageController")

local yaml = require("libraries.yaml.yaml")

local function readAll(file)
    local content, size = love.filesystem.read("string", file)
    if not content then error(size) end
    return content
end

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

local function loadBaseTranslations()
    local content = readAll("locale/source/strings.yaml")
    local parsed = yaml.eval(content)
    return {
        base = deepCopy(parsed),
        ENG = deepCopy(parsed),
    }
end

local function tableMerge(t1, t2)
    for k, v in pairs(t2) do
        if type(v) == "table" then
            if type(t1[k]) == "table" then
                tableMerge(t1[k], v)
            else
                t1[k] = deepCopy(v)
            end
        else
            t1[k] = v
        end
    end
    return t1
end

function LanguageController:ensureLocaleLoaded(langCode)
    if type(langCode) ~= "string" or langCode == "" then
        return nil
    end
    if self.allTranslations[langCode] then
        return self.allTranslations[langCode]
    end
    local folder = self.localeFolder or "locale"
    local filePath = folder .. "/" .. string.lower(langCode) .. ".yaml"
    local info = love.filesystem.getInfo(filePath)
    if info and info.type == "file" then
        local content = readAll(filePath)
        self.allTranslations[langCode] = yaml.eval(content)
        return self.allTranslations[langCode]
    end
    return nil
end

function LanguageController:initialize()
    self.localeFolder = "locale"
    self.translations = { LANG.DEU, LANG.ENG, LANG.FRA, LANG.ITA, LANG.POL, LANG.POR, LANG.RUS, LANG.UKR, LANG.HUN }
    self.translationNames = {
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
    self.allTranslations = loadBaseTranslations()
    self.currentLanguage = _G.currentLang or "ENG"
    local active = self:ensureLocaleLoaded(self.currentLanguage)
    if not active then
        print("falling back to ENG translation, did not find for", self.currentLanguage)
        self.lines = deepCopy(self.allTranslations["ENG"])
    else
        self.lines = tableMerge(deepCopy(self.allTranslations["base"]), active)
    end
end

function LanguageController:loadLanguage()
    local langFile = self:ensureLocaleLoaded(self.currentLanguage)
    if not langFile then
        print("falling back to ENG translation, did not find for", self.currentLanguage)
        local fallback = self:ensureLocaleLoaded("ENG") or self.allTranslations["ENG"] or {}
        self.lines = tableMerge(deepCopy(self.allTranslations["base"]), fallback)
        return false
    end

    self.lines = tableMerge(deepCopy(self.allTranslations["base"]), langFile)
    return true
end

return LanguageController
