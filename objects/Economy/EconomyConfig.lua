local EconomyConfig = {}

local flags = {
    enableExtendedChains = false,
    enableDriedGrain = false,
}

local changeHooks = {}

local function notifyChangeHooks()
    for _, fn in ipairs(changeHooks) do
        fn()
    end
end

---Registers a callback invoked whenever an economy feature flag changes.
---@param fn function
function EconomyConfig.registerChangeHook(fn)
    if type(fn) ~= "function" then
        return
    end
    for _, existing in ipairs(changeHooks) do
        if existing == fn then
            return
        end
    end
    changeHooks[#changeHooks + 1] = fn
end

---@return boolean
function EconomyConfig.isExtendedChainsEnabled()
    return flags.enableExtendedChains == true
end

---@param flag boolean
---@return boolean
function EconomyConfig.setExtendedChainsEnabled(flag)
    flags.enableExtendedChains = flag == true
    notifyChangeHooks()
    return flags.enableExtendedChains
end

---@return boolean
function EconomyConfig.isDriedGrainEnabled()
    return flags.enableDriedGrain == true
end

---@param flag boolean
---@return boolean
function EconomyConfig.setDriedGrainEnabled(flag)
    flags.enableDriedGrain = flag == true
    notifyChangeHooks()
    return flags.enableDriedGrain
end

function EconomyConfig.reset()
    flags.enableExtendedChains = false
    flags.enableDriedGrain = false
    notifyChangeHooks()
end

return EconomyConfig
