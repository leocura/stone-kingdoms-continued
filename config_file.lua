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
    }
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

    -- Load config file or create it if it does not exist
    if love.filesystem.getInfo("config.ini") == nil then
        print("config.ini not found! creating it...")
        ini.save("config.ini", defaultConfig)
    end
    local configFile = shallowCopy(defaultConfig)
    local configFileValues = ini.parse("config.ini")
    for groupKey, group in pairs(configFileValues) do
        if not configFile[groupKey] then
            configFile[groupKey] = group
        end
        for k, v in pairs(group) do
            if type(v) ~= "function" then
                configFile[groupKey][k] = v
            end
        end
    end

    -- Transfer configFile sections into config
    for k, v in pairs(configFile) do
        config[k] = v
    end

    -- Check the config parameters
    if type(config.video.fullscreenType) ~= "string" or
        (config.video.fullscreenType ~= "desktop" and config.video.fullscreenType ~= "exclusive") then
        print("Config Parameter video.fullscreenType is invalid type or does not exist. Using default value.")
        config.video.fullscreenType = defaultConfig.video.fullscreenType
    end

    local function validateVolume(key)
        local val = config.sound[key]
        if type(val) ~= "number" or val ~= val then
            print(string.format(
                "Config Parameter sound.%s is invalid type or does not exist. Using default value.", key
            ))
            config.sound[key] = defaultConfig.sound[key]
        elseif val > 100 or val < 0 then
            print(string.format(
                "Config Parameter sound.%s is out of range (must be between 0 and 100). Using default value.", key
            ))
            config.sound[key] = defaultConfig.sound[key]
        end
    end

    validateVolume("master")
    validateVolume("effects")
    validateVolume("music")
    validateVolume("speech")

    if type(config.video.useNewTerrainRenderer) ~= "boolean" then
        config.video.useNewTerrainRenderer = defaultConfig.video.useNewTerrainRenderer
    end

    local dataConfig = {}
    for k, v in pairs(config) do
        if type(v) ~= "function" and type(v) ~= "nil" and type(v) ~= "userdata" then
            dataConfig[k] = v
        end
    end

    ini.save("config.ini", dataConfig)

    return config
end

return config:new()
