local ini = require("libraries.inifile")

local function shallowCopy(t, seen)
    if type(t) ~= 'table' then return t end
    if seen and seen[t] then return seen[t] end
    local s = seen or {}
    local res = setmetatable({}, getmetatable(t))
    s[t] = res
    for k, v in pairs(t) do res[shallowCopy(k, s)] = shallowCopy(v, s) end
    return res
end

local defaultConfig = {
    general = {
        attachConsole = true,
        skipSplashScreen = false,
        autosaveInterval = -1,
        autosaveCrashBackup = true,
        enableSentry = false,
    },
    video = {
        resolutionWidth = 0,
        resolutionHeight = 0,
        vsync = true,
        fullscreen = true,
        borderless = false,
        resizable = true,
        display = 1,
        fullscreenType = "desktop",
        useNewTerrainRenderer = true,
    },
    sound = {
        master = 100,
        effects = 100,
        speech = 100,
        music = 100
    },
    camera = {
        holdRightButtonToPan = true,
        moveMouseToEdgesToPan = true,
        panCameraWithWASD = true,
        panCameraWithArrowKeys = true
    },
    interface = {
        language = "ENG",
        uiScale = 1.0,
        showTooltips = true,
    },
    hotkeys = {},
}

local config = {}

function config:save()
    -- Only get the relevent sections from config
    local config_save = {}
    for k, v in pairs(self) do
        if type(v) == "table" then
            config_save[k] = v
        end
    end

    ini.save("config.ini", config_save)
end

function config:new()
    -- Set app identity so config gets put in the right directory (%appdata%\LOVE\StoneKingdoms\config.ini)
    love.filesystem.setIdentity("StoneKingdoms")

    local isTestMode = false
    if type(_G.arg) == "table" then
        for i = 1, #_G.arg do
            if _G.arg[i] == "--test" then
                isTestMode = true
                break
            end
        end
    end

    -- Load config file or create it if it does not exist
    local needsSave = false
    if love.filesystem.getInfo("config.ini") == nil then
        if not isTestMode then
            print("config.ini not found! creating it...")
            ini.save("config.ini", defaultConfig)
        end
    end
    local configFile = shallowCopy(defaultConfig)
    local okParse, configFileValues = pcall(ini.parse, "config.ini")
    if okParse and type(configFileValues) == "table" then
        for groupKey, group in pairs(configFileValues) do
            if type(group) == "table" then
                if type(configFile[groupKey]) ~= "table" then
                    configFile[groupKey] = {}
                end
                for k, v in pairs(group) do
                    if type(v) ~= "function" then
                        configFile[groupKey][k] = v
                    end
                end
            end
        end
    end

    -- Transfer configFile sections into config
    for k, v in pairs(configFile) do
        config[k] = v
    end

    local function validateBoolean(sectionName, key)
        if type(config[sectionName][key]) ~= "boolean" then
            print(string.format(
                "Config Parameter %s.%s is invalid type or does not exist. Using default value.", sectionName, key
            ))
            config[sectionName][key] = defaultConfig[sectionName][key]
            needsSave = true
        end
    end

    local function validateIntegerMin(sectionName, key, minVal)
        local val = config[sectionName][key]
        if type(val) ~= "number" or val ~= val or val == math.huge or val == -math.huge then
            print(string.format(
                "Config Parameter %s.%s is invalid type or does not exist. Using default value.", sectionName, key
            ))
            config[sectionName][key] = defaultConfig[sectionName][key]
            needsSave = true
        elseif val < minVal then
            print(string.format(
                "Config Parameter %s.%s is out of range (must be >= %d). Using default value.", sectionName, key, minVal
            ))
            config[sectionName][key] = defaultConfig[sectionName][key]
            needsSave = true
        else
            config[sectionName][key] = math.floor(val)
        end
    end

    -- Validate video parameters
    validateIntegerMin("video", "resolutionWidth", 0)
    validateIntegerMin("video", "resolutionHeight", 0)
    validateIntegerMin("video", "display", 1)
    validateBoolean("video", "vsync")
    validateBoolean("video", "fullscreen")
    validateBoolean("video", "borderless")
    validateBoolean("video", "resizable")
    validateBoolean("video", "useNewTerrainRenderer")

    if type(config.video.fullscreenType) ~= "string" or
        (config.video.fullscreenType ~= "desktop" and config.video.fullscreenType ~= "exclusive") then
        print("Config Parameter video.fullscreenType is invalid type or does not exist. Using default value.")
        config.video.fullscreenType = defaultConfig.video.fullscreenType
        needsSave = true
    end

    local function validateVolume(key)
        local val = config.sound[key]
        if type(val) ~= "number" or val ~= val or val == math.huge or val == -math.huge then
            print(string.format(
                "Config Parameter sound.%s is invalid type or does not exist. Using default value.", key
            ))
            config.sound[key] = defaultConfig.sound[key]
            needsSave = true
        elseif val > 100 or val < 0 then
            print(string.format(
                "Config Parameter sound.%s is out of range (must be between 0 and 100). Using default value.", key
            ))
            config.sound[key] = defaultConfig.sound[key]
            needsSave = true
        end
    end

    validateVolume("master")
    validateVolume("effects")
    validateVolume("music")
    validateVolume("speech")

    -- Validate camera & interface parameters
    validateBoolean("camera", "holdRightButtonToPan")
    validateBoolean("camera", "moveMouseToEdgesToPan")
    validateBoolean("camera", "panCameraWithWASD")
    validateBoolean("camera", "panCameraWithArrowKeys")
    validateBoolean("interface", "showTooltips")
    if type(config.interface.language) ~= "string" or config.interface.language == "" then
        config.interface.language = defaultConfig.interface.language
    end
    local uiScale = tonumber(config.interface.uiScale)
    if not uiScale or uiScale ~= uiScale or uiScale < 0.75 or uiScale > 2.0 then
        config.interface.uiScale = defaultConfig.interface.uiScale
    else
        config.interface.uiScale = uiScale
    end
    if type(config.hotkeys) ~= "table" then
        config.hotkeys = {}
        needsSave = true
    end

    if needsSave and not isTestMode then
        local dataConfig = {}
        for k, v in pairs(config) do
            if type(v) ~= "function" and type(v) ~= "nil" and type(v) ~= "userdata" then
                dataConfig[k] = v
            end
        end

        ini.save("config.ini", dataConfig)
    end

    return config
end

return config:new()
