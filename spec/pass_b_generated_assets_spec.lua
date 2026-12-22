local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local RenderUtils = require("objects.Controllers.RenderUtils")
local DefenseController = require("objects.Controllers.DefenseController")
local DestructionController = require("objects.Controllers.DestructionController")
local StoneGateBig = require("objects.Structures.StoneGateBig")
local State = require("objects.State")

local function readFile(path)
    local f = assert(io.open(path, "r"), "Could not open " .. path)
    local content = f:read("*a")
    f:close()
    return content
end

describe("Pass B generated assets & draw-order fixes", function()
    describe("RenderUtils nearest filtering", function()
        it("sets nearest filter on newly loaded images", function()
            local prevLove = _G.love
            local filterArgs = nil
            local fakeImg = {
                setFilter = function(_, minF, magF)
                    filterArgs = { minF, magF }
                end,
            }
            _G.love = {
                graphics = {
                    newImage = function()
                        return fakeImg
                    end,
                },
            }
            RenderUtils.clearImageCache()
            local loaded = RenderUtils.loadImageSafe("assets/tiles/generated/moat_trench_tile.png")
            RenderUtils.clearImageCache()
            _G.love = prevLove
            assert.are.equal(fakeImg, loaded)
            assert.is_not_nil(filterArgs)
            assert.are.equal("nearest", filterArgs[1])
            assert.are.equal("nearest", filterArgs[2])
        end)
    end)

    describe("native 16-frame fire and DefenseController draw split", function()
        it("registers 16-frame anim_boiled_oil_fire in DestructionController", function()
            local fireLoop = DestructionController.static.DAMAGE_QUAD_FAMILIES.fire_loop
            assert.is_table(fireLoop)
            assert.are.equal(16, #fireLoop)
        end)

        it("exposes drawGround and drawVfx on DefenseController and orders them around objects.draw", function()
            assert.is_function(DefenseController.drawGround)
            assert.is_function(DefenseController.drawVfx)
            local gameSrc = readFile("states/game.lua")
            local groundPos = gameSrc:find("_G%.DefenseController:drawGround%(%)", 1)
            local objectsPos = gameSrc:find("objects%.draw%(%)", 1)
            local vfxPos = gameSrc:find("_G%.DefenseController:drawVfx%(%)", 1)
            assert.is_not_nil(groundPos)
            assert.is_not_nil(objectsPos)
            assert.is_not_nil(vfxPos)
            assert.is_true(groundPos < objectsPos)
            assert.is_true(objectsPos < vfxPos)
        end)
    end)

    describe("StoneGateBig depth-sorted doorOverlay", function()
        it("creates a depth-sorted doorOverlay alias and toggles quad on close/open", function()
            local prevState = _G.state
            _G.state = State:new()
            local ok, err = pcall(function()
                local gate = StoneGateBig:new(20, 20, "east")
                assert.is_not_nil(gate.doorOverlay)
                assert.is_true(gate.doorOverlay.isDoorOverlay)
                assert.is_true(gate.isOpen)
                gate:toggleGate()
                assert.is_false(gate.isOpen)
                assert.are.equal(gate:getClosedOverlayQuad(), gate.doorOverlay.tile)
                gate:destroy()
                assert.is_nil(gate.doorOverlay)
            end)
            _G.state:destroy()
            _G.state = prevState
            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("slice_generated_sprites.py pipeline spec", function()
        it("exports moat and pitch tiles at native 32px width with defringing and binarization", function()
            local src = readFile("scripts/slice_generated_sprites.py")
            assert.is_truthy(src:find("def defringe_rgba", 1))
            assert.is_truthy(src:find("def binarize_alpha", 1))
            assert.is_truthy(src:find('moat_trench_tile%.png", %("width", 32%)', 1))
            assert.is_truthy(src:find('pitch_ditch_tile%.png", %("width", 32%)', 1))
        end)
    end)
end)
