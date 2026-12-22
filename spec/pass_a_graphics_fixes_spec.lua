local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local State = require("objects.State")

local function readFile(path)
    local f = assert(io.open(path, "r"), "Could not open " .. path)
    local content = f:read("*a")
    f:close()
    return content
end

describe("Pass A graphics & terrain fixes", function()
    describe("shaders/main.glsl UV sampling", function()
        it("uses clamped floor() instead of ceil() in texelFetch", function()
            local src = readFile("shaders/main.glsl")
            assert.is_nil(src:find("ceil%(uvoff", 1))
            assert.is_truthy(src:find("clamp%(floor%(uvoff %+ imgdim %* texture_coords%)", 1))
        end)
    end)

    describe("blur shaders and postshader lifecycle", function()
        it("samples horizontally in blurh.glsl and vertically in blurv.glsl", function()
            local blurh = readFile("shaders/blurh.glsl")
            local blurv = readFile("shaders/blurv.glsl")
            assert.is_truthy(blurh:find("pSize%.x", 1))
            assert.is_nil(blurh:find("pSize%.y", 1))
            assert.is_truthy(blurv:find("pSize%.y", 1))
            assert.is_nil(blurv:find("pSize%.x", 1))
        end)

        it("recreates all three postshader canvases in refreshScreenSize", function()
            local src = readFile("shaders/postshader.lua")
            local fnBody = src:match("love%.postshader%.refreshScreenSize%s*=%s*function%(%)(.-)end%s*$")
            assert.is_not_nil(fnBody)
            assert.is_truthy(fnBody:find("LOVE_POSTSHADER_BUFFER_RENDER%s*=%s*love%.graphics%.newCanvas", 1))
            assert.is_truthy(fnBody:find("LOVE_POSTSHADER_BUFFER_BACK_SWITCH%s*=%s*love%.graphics%.newCanvas", 1))
            assert.is_truthy(fnBody:find("LOVE_POSTSHADER_BUFFER_BACK%s*=%s*love%.graphics%.newCanvas", 1))
        end)

        it("calls love.postshader.refreshScreenSize from main.lua love.resize", function()
            local src = readFile("main.lua")
            local resizeBody = src:match("function%s+love%.resize%([^)]*%)(.-)\nend")
            assert.is_not_nil(resizeBody)
            assert.is_truthy(resizeBody:find("love%.postshader%.refreshScreenSize%(%)", 1))
        end)

        it("draws postshader before UI overlays and snaps center translate in states/game.lua", function()
            local src = readFile("states/game.lua")
            local snapPat = "love%.graphics%.translate%(math%.floor%(love%.graphics%.getWidth%(%) %* 0%.5%)"
            assert.is_truthy(src:find(snapPat, 1))
            local postDrawPos = src:find("love%.postshader%.draw%(%)", 1)
            local loveframesPos = src:find("loveframes%.draw%(%)", 1)
            local actionBarPos = src:find("ActionBar:draw%(%)", 1)
            local ledgerPos = src:find("LedgerOverlay%.draw%(%)", 1)
            assert.is_not_nil(postDrawPos)
            assert.is_not_nil(loveframesPos)
            assert.is_not_nil(actionBarPos)
            assert.is_not_nil(ledgerPos)
            assert.is_true(postDrawPos < loveframesPos)
            assert.is_true(postDrawPos < actionBarPos)
            assert.is_true(postDrawPos < ledgerPos)
        end)
    end)

    describe("pixel-snapped chunk draw translation", function()
        it("floors chunk drawX and drawY in objects/objects.lua", function()
            local src = readFile("objects/objects.lua")
            assert.is_truthy(src:find("local drawX = math%.floor%(", 1))
            assert.is_truthy(src:find("local drawY = math%.floor%(", 1))
        end)
    end)

    describe("misc.lua zoom step progression", function()
        it("orders scale thresholds from highest to lowest without shadowing", function()
            local src = readFile("misc.lua")
            local scaleBody = src:match("local function scale%(y%)(.-)\nend")
            assert.is_not_nil(scaleBody)
            local p3 = scaleBody:find("if _G%.state%.scaleX >= 3 then", 1)
            local p2 = scaleBody:find("elseif _G%.state%.scaleX >= 2 then", 1)
            local p1 = scaleBody:find("elseif _G%.state%.scaleX >= 1 then", 1)
            assert.is_not_nil(p3)
            assert.is_not_nil(p2)
            assert.is_not_nil(p1)
            assert.is_true(p3 < p2 and p2 < p1)
        end)
    end)

    describe("terrain/terrain.lua fixes", function()
        it("returns 3 (not 1) from checkMaxSizeBiome when shadow blocks only (i+3, o+3)", function()
            local prevState = _G.state
            _G.state = State:new()
            local ok, err = pcall(function()
                local t = _G.state.Terrain
                local biome = _G.terrainBiome.abundantGrass
                _G.state.map.terrain[0] = _G.state.map.terrain[0] or {}
                _G.state.map.terrain[0][0] = _G.state.map.terrain[0][0] or {}
                for dx = 0, 3 do
                    _G.state.map.terrain[0][0][dx] = _G.state.map.terrain[0][0][dx] or {}
                    for dy = 0, 3 do
                        _G.state.map.terrain[0][0][dx][dy] = biome
                        _G.state.map.heightmap[0][0][dx][dy] = 0
                        _G.state.map.shadowmap[0][0][dx][dy] = 0
                    end
                end
                _G.state.map.shadowmap[0][0][3][3] = 0.2
                assert.are.equal(3, t:checkMaxSizeBiome(biome, 0, 0, 0, 0))
            end)
            _G.state:destroy()
            _G.state = prevState
            assert.is_true(ok, tostring(err))
        end)

        it("uses chunk bounds check, global RNG seed, adaptive iron offset, and ignoreStructureOffset", function()
            local src = readFile("terrain/terrain.lua")
            assert.is_nil(src:find("_G%.isGlobalCoordInsideMap%(cx, cy%)", 1))
            assert.is_truthy(src:find("love%.math%.newRandomGenerator%(gx %+ gy %* 4096%)", 1))
            assert.is_truthy(src:find("local ironYOff = %(qh >= 30%) and 0 or 8", 1))
            local offsetPat = "local structureOffset = ignoreStructureOffset and 0 or getStructureOffset%(gx, gy%)"
            assert.is_truthy(src:find(offsetPat, 1))
        end)
    end)
end)
