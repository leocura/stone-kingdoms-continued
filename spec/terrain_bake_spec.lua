local b = require("busted")
local assert = require("luassert")
local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local TerrainBake = require("terrain.TerrainBake")

local function makeSyntheticMap(width, height, heightFn, waterFn)
    return {
        width = width,
        height = height,
        getHeightAt = function(_, x, y)
            return heightFn and heightFn(x, y) or 0
        end,
        isWaterAt = function(_, x, y)
            return waterFn and waterFn(x, y) or false
        end,
    }
end

describe("TerrainBake critical-path coverage (TST-03)", function()
    local bake

    before_each(function()
        bake = TerrainBake:new()
    end)

    after_each(function()
        if bake then
            bake:clear()
        end
    end)

    it("returns neutral defaults before any bake and rejects nil or invalid dimensions", function()
        local w, h = bake:getDimensions()
        assert.are.equal(0, w)
        assert.are.equal(0, h)
        assert.is_nil(bake:getTexture())

        local r, g, bv, a = bake:getPixel(5, 5)
        assert.are.equal(1.0, r)
        assert.are.equal(0.5, g)
        assert.are.equal(1.0, bv)
        assert.are.equal(0.0, a)

        assert.is_false(bake:bakeFull(nil, 16, 16))
        assert.is_false(bake:bakeFull(makeSyntheticMap(16, 16), 0, 16))
        assert.is_false(bake:bakeFull(makeSyntheticMap(16, 16), 16, -4))
    end)

    it("bakes flat dry terrain with full sun, neutral curvature, inland SDF, and zero slope", function()
        local map = makeSyntheticMap(24, 24)
        assert.is_true(bake:bakeFull(map, 24, 24))

        local w, h = bake:getDimensions()
        assert.are.equal(24, w)
        assert.are.equal(24, h)
        assert.is_true(bake.lastBakeMs >= 0)

        local r, g, bv, a = bake:getPixel(12, 12)
        assert.is_true(math.abs(r - 1.0) < 1e-4)
        assert.is_true(math.abs(g - 0.5) < 1e-4)
        assert.is_true(math.abs(bv - 1.0) < 1e-4)
        assert.is_true(math.abs(a - 0.0) < 1e-4)
    end)

    it("casts directional horizon shadows, curvature AO, and macro slope around an elevated plateau", function()
        local map = makeSyntheticMap(32, 32, function(x, y)
            if x >= 12 and x <= 20 and y >= 8 and y <= 14 then
                return 40
            end
            return 0
        end)
        assert.is_true(bake:bakeFull(map, 32, 32))

        -- Down-sun of the plateau (sun is +0.28, -0.96, so shadow falls toward -x, +y)
        local rShadow = bake:getPixel(15, 16)
        local rLit = bake:getPixel(16, 4)
        assert.is_true(rShadow < 0.9)
        assert.is_true(rLit > rShadow)

        -- Edge of plateau has positive macro slope and non-neutral curvature
        local _, gCrest, _, aEdge = bake:getPixel(12, 11)
        assert.is_true(aEdge > 0.05)
        assert.is_true(math.abs(gCrest - 0.5) > 0.01)
    end)

    it("computes monotonic shore SDF across water basin and inland tiles", function()
        local map = makeSyntheticMap(32, 32, nil, function(x, _)
            return x < 12
        end)
        assert.is_true(bake:bakeFull(map, 32, 32))

        local _, _, bDeepWater = bake:getPixel(2, 16)
        local _, _, bNearShoreWater = bake:getPixel(11, 16)
        local _, _, bNearShoreLand = bake:getPixel(12, 16)
        local _, _, bFarInland = bake:getPixel(28, 16)

        assert.is_true(bDeepWater < bNearShoreWater)
        assert.is_true(bNearShoreWater < 0.5)
        assert.is_true(bNearShoreLand >= 0.5)
        assert.is_true(bNearShoreLand < bFarInland)
        assert.is_true(math.abs(bFarInland - 1.0) < 1e-3)
    end)

    it("matches a fresh bakeFull when updateRegion rebakes a localized height edit", function()
        local raised = false
        local map = makeSyntheticMap(48, 48, function(x, y)
            if raised and x >= 22 and x <= 26 and y >= 22 and y <= 26 then
                return 32
            end
            return 0
        end)

        assert.is_true(bake:bakeFull(map, 48, 48))
        raised = true
        assert.is_true(bake:updateRegion(map, 22, 22, 26, 26))

        local reference = TerrainBake:new()
        assert.is_true(reference:bakeFull(map, 48, 48))

        for y = 18, 30 do
            for x = 18, 30 do
                local r1, g1, b1, a1 = bake:getPixel(x, y)
                local r2, g2, b2, a2 = reference:getPixel(x, y)
                assert.is_true(math.abs(r1 - r2) < 1e-4)
                assert.is_true(math.abs(g1 - g2) < 1e-4)
                assert.is_true(math.abs(b1 - b2) < 1e-4)
                assert.is_true(math.abs(a1 - a2) < 1e-4)
            end
        end
        reference:clear()
    end)

    it("recomputes shore SDF on water edits and clamps out-of-bounds updateRegion coordinates", function()
        local hasPond = false
        local map = makeSyntheticMap(32, 32, nil, function(x, y)
            return hasPond and x >= 14 and x <= 18 and y >= 14 and y <= 18
        end)

        assert.is_true(bake:bakeFull(map, 32, 32))
        local _, _, bBefore = bake:getPixel(16, 16)
        assert.is_true(math.abs(bBefore - 1.0) < 1e-4)

        hasPond = true
        assert.is_true(bake:updateRegion(map, -50, -50, 100, 100))
        local _, _, bAfter = bake:getPixel(16, 16)
        assert.is_true(bAfter < 0.5)

        bake:clear()
        local w, h = bake:getDimensions()
        assert.are.equal(0, w)
        assert.are.equal(0, h)
        assert.is_nil(bake:getTexture())
    end)
end)
