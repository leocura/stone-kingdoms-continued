local envQuads = {}

local cachedRegistry = false

function envQuads.getRegistry()
    if cachedRegistry == false then
        local ok, reg = pcall(require, "objects.quaternius_quads")
        if ok and type(reg) == "table" and type(reg.quads) == "table" then
            cachedRegistry = reg
        else
            cachedRegistry = nil
        end
    end
    return cachedRegistry
end

function envQuads.getQuad(key)
    local reg = envQuads.getRegistry()
    return reg and reg.quads[key] or nil
end

function envQuads.getQuadList(keys)
    local list = {}
    for i = 1, #keys do
        local q = envQuads.getQuad(keys[i])
        if not q then
            return nil
        end
        list[i] = q
    end
    return list
end

function envQuads.getMeta(quad)
    return quad and _G.quadMeta and _G.quadMeta[quad] or nil
end

function envQuads.getTreeSpecies(species, variantKeys, deadKey)
    local stump = envQuads.getQuad("tree_" .. species .. "_stump")
    local dead = envQuads.getQuad(deadKey)
    local variants = envQuads.getQuadList(variantKeys)
    local fallingKeys = {}
    for i = 1, 7 do
        fallingKeys[i] = "tree_" .. species .. "_fall_" .. i
    end
    local chopKeys = {}
    for i = 1, 3 do
        chopKeys[i] = "tree_" .. species .. "_chop_" .. i
    end
    local falling = envQuads.getQuadList(fallingKeys)
    local chop = envQuads.getQuadList(chopKeys)
    if not (stump and dead and variants and falling and chop) then
        return nil
    end
    return {
        stump = stump,
        dead = dead,
        variants = variants,
        falling = falling,
        chop = chop,
    }
end

--- Compute exact screen offsets for an N x N Quaternius building sliced via indexBuildingQuads(key, true, 2).
--- Returns centerOffY, leftOffY(tile), rightOffY(tile), previewOffX, previewOffY.
function envQuads.getBuildingOffsets(key, nTiles)
    local quad = envQuads.getQuad(key)
    local meta = envQuads.getMeta(quad)
    if not (quad and meta and meta.structureOffset) then
        return nil
    end
    local structOffY = meta.structureOffset[2] or 0
    local centerOffY = structOffY - 16 * (nTiles - 1)
    local previewOffX = 16 * (nTiles - 1)
    local previewOffY = -structOffY
    return centerOffY, previewOffX, previewOffY
end

function envQuads.getLeftStripOffsetY(centerOffY, nTiles, tileIndex)
    return centerOffY + 8 * (nTiles - tileIndex)
end

function envQuads.getRightStripOffsetY(centerOffY, tileIndex)
    return centerOffY + 8 * tileIndex
end

--- Compute structure offsetY (for center-at-gx,gy buildings) plus BuildController preview offsets.
function envQuads.getStructureOffsetY(key, nTiles)
    local _, previewOffX, previewOffY = envQuads.getBuildingOffsets(key, nTiles)
    if not previewOffY then
        return nil
    end
    return -previewOffY, previewOffX, previewOffY
end

--- Compute BuildController preview offsetX, offsetY for an N x N prop-mode sprite.
function envQuads.getPropOffsets(key, nTiles)
    local quad = envQuads.getQuad(key)
    local meta = envQuads.getMeta(quad)
    if not (quad and meta and meta.quadOffset) then
        return nil
    end
    local qox = meta.quadOffset[1] or 0
    local qoy = meta.quadOffset[2] or 0
    return -qox, -qoy - 8 * (nTiles - 1)
end

--- Advance an animated sub-entity's timer/callbacks without rendering legacy 2D sprites.
--- Preserves PopularityController productivity scaling when active.
function envQuads.advanceProductionTimer(obj, dt, isProduction)
    if not obj.animation or not obj.animated then
        return
    end
    local step = dt or _G.dt or 0
    if isProduction and _G.PopularityController and _G.PopularityController.getProductivityMultiplier then
        step = step * _G.PopularityController:getProductivityMultiplier()
    end
    obj.animation:update(step)
end

return envQuads
