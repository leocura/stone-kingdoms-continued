local b = require("busted")
local assert = require("luassert")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each
local unpackFn = _G.unpack or table.unpack

local State = require("objects.State")
local Object = require("objects.Object")
local Structure = require("objects.Structure")
local Tree = require("objects.Environment.Tree")
local CompactArray = require("libraries.compact_array")
local anim = require("libraries.anim8")
local tileQuads = require("objects.object_quads")
local quaterniusRegistry = require("objects.quaternius_quads")
local buildings = require("objects.buildings")
local objects = require("objects.objects")

local function makeTrackingMesh()
    local verts = {}
    local cleared = {}
    local mesh = {
        verts = verts,
        cleared = cleared,
        _texture = nil,
    }
    function mesh:getVertex(idx)
        local v = verts[idx]
        if not v then
            return nil
        end
        return unpackFn(v)
    end
    function mesh:setVertex(idx, ...)
        local args = { ... }
        if #args == 0 then
            verts[idx] = nil
            cleared[idx] = true
        else
            verts[idx] = args
            cleared[idx] = nil
        end
    end
    function mesh:setTexture(tex)
        self._texture = tex
    end
    function mesh:getTexture()
        return self._texture
    end
    function mesh:attachAttribute()
    end
    return mesh
end

local function makeZeroGrid2D()
    return setmetatable({}, {
        __index = function()
            return setmetatable({}, { __index = function() return 0 end })
        end,
    })
end

local function makeZeroGrid()
    return setmetatable({}, {
        __index = function()
            return setmetatable({}, {
                __index = function()
                    return setmetatable({}, {
                        __index = function()
                            return setmetatable({}, { __index = function() return 0 end })
                        end,
                    })
                end,
            })
        end,
    })
end

describe("Phase 3: Quaternius secondary atlas bridge", function()
    local origState, origQuaterniusAtlas, origObjectAtlas

    before_each(function()
        origState = _G.state
        origQuaterniusAtlas = _G.quaterniusAtlas
        origObjectAtlas = _G.objectAtlas
    end)

    after_each(function()
        _G.state = origState
        _G.quaterniusAtlas = origQuaterniusAtlas
        _G.objectAtlas = origObjectAtlas
    end)

    describe("quaternius_quads registry", function()
        it("registers calibration quads with exact atlas dimensions, tags, metadata, and offsets", function()
            assert.are.equal("quaternius", quaterniusRegistry.atlasTag)
            assert.are.equal("assets/tiles/quaternius_atlas.png", quaterniusRegistry.atlasPath)
            assert.is_not_nil(love.filesystem.getInfo(quaterniusRegistry.atlasPath))
            assert.is_not_nil(love.filesystem.getInfo("assets/tiles/stronghold_assets_packed_v12-hd.png"))
            assert.is_true(quaterniusRegistry.width > 0 and quaterniusRegistry.height > 0)

            local expectedKeys = {
                "house_cottage_4x4",
                "house_cottage_4x4_interior",
                "pine_1",
                "rockpath_square_wide",
            }
            for _, key in ipairs(expectedKeys) do
                local q = quaterniusRegistry.quads[key]
                assert.is_not_nil(q, "Missing quad: " .. key)
                local tw, th = q:getTextureDimensions()
                assert.are.equal(quaterniusRegistry.width, tw)
                assert.are.equal(quaterniusRegistry.height, th)
                assert.are.equal("quaternius", _G.getQuadAtlasTag(q))
                assert.are.equal(1, _G.quadMeta[q].scale)
                assert.are.equal("quaternius", _G.quadMeta[q].atlas)
            end

            assert.are.same({ -14.86, -67.68 }, _G.quadOffset[quaterniusRegistry.quads["pine_1"]])
            assert.are.same({ 1, -2 }, _G.quadOffset[quaterniusRegistry.quads["rockpath_square_wide"]])
            assert.is_nil(_G.quadOffset[quaterniusRegistry.quads["house_cottage_4x4"]])
            assert.are.same({ 0, -59 }, _G.quadMeta[quaterniusRegistry.quads["house_cottage_4x4"]].structureOffset)
            assert.are.same({ 16, 16, 16, 32, 16, 16, 14 },
                _G.quadMeta[quaterniusRegistry.quads["house_cottage_4x4"]].stripWidths)
        end)

        it("resolves secondary atlas image and falls back cleanly to legacy _G.objectAtlas", function()
            local fakeLegacy = { tag = "legacy_img" }
            local fakeQuat = { tag = "quat_img" }
            _G.objectAtlas = fakeLegacy
            _G.quaterniusAtlas = fakeQuat

            local qQuad = quaterniusRegistry.quads["pine_1"]
            local lQuad = tileQuads["housing (1)"]
            assert.are.equal(fakeQuat, _G.getAtlasImageForQuad(qQuad))
            assert.are.equal(fakeLegacy, _G.getAtlasImageForQuad(lQuad))

            _G.quaterniusAtlas = nil
            assert.are.equal(fakeLegacy, _G.getAtlasImageForQuad(qQuad))
            assert.are.equal("legacy", _G.getQuadAtlasTag(nil))
            assert.are.equal("legacy", _G.getQuadAtlasTag(lQuad))
        end)
    end)

    describe("_G.indexBuildingQuads dynamic slicing", function()
        it("reads texture dimensions dynamically and preserves quaternius atlas tags across strips", function()
            local tiles, strips = _G.indexBuildingQuads("house_cottage_4x4", true, 2)
            assert.are.equal(3, tiles)
            assert.are.equal(7, #strips)

            local expectedWidths = { 16, 16, 16, 32, 16, 16, 14 }
            local baseX, baseY, baseW, baseH = quaterniusRegistry.quads["house_cottage_4x4"]:getViewport()
            local sumW = 0
            local cursorX = baseX
            for idx, strip in ipairs(strips) do
                local sx, sy, sw, sh = strip:getViewport()
                local tw, th = strip:getTextureDimensions()
                assert.are.equal(cursorX, sx)
                assert.are.equal(baseY, sy)
                assert.are.equal(expectedWidths[idx], sw)
                assert.are.equal(baseH, sh)
                assert.are.equal(quaterniusRegistry.width, tw)
                assert.are.equal(quaterniusRegistry.height, th)
                assert.are.equal("quaternius", _G.getQuadAtlasTag(strip))
                assert.is_true(_G.quadMeta[strip].isStrip)
                assert.are.equal("house_cottage_4x4", _G.quadMeta[strip].parentKey)
                assert.are.equal(idx, _G.quadMeta[strip].stripIndex)
                sumW = sumW + sw
                cursorX = cursorX + sw
            end
            assert.are.equal(baseW, sumW)
        end)

        it("clamps 1x1 trimmed buildings to viewport width and preserves legacy tags on legacy quads", function()
            local tiles1x1, strips1x1 = _G.indexBuildingQuads("rockpath_square_wide", true, 2)
            assert.are.equal(0, tiles1x1)
            assert.are.equal(1, #strips1x1)
            local _, _, sw, _ = strips1x1[1]:getViewport()
            local tw, th = strips1x1[1]:getTextureDimensions()
            assert.are.equal(30, sw)
            assert.are.equal(quaterniusRegistry.width, tw)
            assert.are.equal(quaterniusRegistry.height, th)
            assert.are.equal("quaternius", _G.getQuadAtlasTag(strips1x1[1]))

            local _, legacyStrips = _G.indexBuildingQuads("housing (1)", true)
            assert.is_true(#legacyStrips >= 1)
            local ltw, lth = legacyStrips[1]:getTextureDimensions()
            assert.are.equal(_G.imageW, ltw)
            assert.are.equal(_G.imageH, lth)
            assert.are.equal("legacy", _G.getQuadAtlasTag(legacyStrips[1]))
            assert.is_nil(_G.quadMeta[legacyStrips[1]])
        end)
    end)

    describe("per-chunk instanced mesh routing and lifecycle", function()
        it("allocates parallel quaterniusBatch, quaterniusMesh, and quaterniusVertexKeeper in State", function()
            local fakeQuat = { tag = "quat_atlas" }
            _G.quaterniusAtlas = fakeQuat
            _G.state = State:new()

            for cx = 0, _G.chunksWide - 1 do
                for cy = 0, _G.chunksHigh - 1 do
                    assert.is_not_nil(_G.state.quaterniusBatch[cx][cy])
                    assert.is_not_nil(_G.state.quaterniusMesh[cx][cy])
                    assert.is_not_nil(_G.state.quaterniusVertexKeeper[cx][cy])
                    assert.are.equal("quaterniusMesh", _G.state.quaterniusVertexKeeper[cx][cy].meshKey)
                    assert.are.equal(fakeQuat, _G.state.quaterniusBatch[cx][cy]:getTexture())
                end
            end

            local refreshedAtlas = { tag = "quat_atlas_rebound" }
            _G.state:bindQuaterniusAtlas(refreshedAtlas)
            assert.are.equal(refreshedAtlas, _G.state.quaterniusBatch[0][0]:getTexture())

            _G.state:destroy()
        end)

        it("isolates legacy and quaternius vertices across render, updateVertex, onVertChange, renderAlias, and destroy", function()
            local legMesh00 = makeTrackingMesh()
            local qMesh00 = makeTrackingMesh()
            local qMesh10 = makeTrackingMesh()
            local qKeeper00 = CompactArray:new(0, 0, "quaterniusMesh")
            local qKeeper10 = CompactArray:new(1, 0, "quaterniusMesh")
            local lKeeper00 = CompactArray:new(0, 0, "objectMesh")
            local zeroGrid = makeZeroGrid()
            local tileKeeperCalls = 0
            local cliffKeeperCalls = 0

            _G.state = {
                objectMesh = { [0] = { [0] = legMesh00 }, [1] = { [0] = makeTrackingMesh() } },
                quaterniusMesh = { [0] = { [0] = qMesh00 }, [1] = { [0] = qMesh10 } },
                vertexKeeper = { [0] = { [0] = lKeeper00 }, [1] = { [0] = CompactArray:new(1, 0, "objectMesh") } },
                quaterniusVertexKeeper = { [0] = { [0] = qKeeper00 }, [1] = { [0] = qKeeper10 } },
                tileKeeper = { [0] = { [0] = { free = function() tileKeeperCalls = tileKeeperCalls + 1 end } } },
                cliffKeeper = { [0] = { [0] = { free = function() cliffKeeperCalls = cliffKeeperCalls + 1 end } } },
                chunkObjects = { [0] = { [0] = {} }, [1] = { [0] = {} } },
                object = _G.newAutotable(4),
                map = { heightmap = zeroGrid, shadowmap = zeroGrid, walkingHeightmap = makeZeroGrid2D() },
            }

            local qQuad = quaterniusRegistry.quads["pine_1"]
            local lQuad = tileQuads["housing (1)"]

            local qObj = Object:new(10, 10, "QProp")
            qObj.tile = qQuad
            qObj:render()
            assert.are.equal("quaternius", qObj.vertAtlas)
            assert.are.equal(qMesh00, qObj.instancemesh)
            assert.is_not_nil(qMesh00.verts[qObj.vertId])
            assert.is_nil(legMesh00.verts[qObj.vertId])

            -- Verify quadOffset from quaternius_quads is applied even in _G.testMode
            assert.are.equal(qObj.x + (-14.86), qMesh00.verts[qObj.vertId][1])
            assert.are.equal(qObj.y + (-67.68), qMesh00.verts[qObj.vertId][2])

            -- Swap qObj to a legacy quad -> must free quaternius slot without touching tileKeeper/cliffKeeper
            local oldQVert = qObj.vertId
            qObj.tile = lQuad
            qObj:updateVertex()
            assert.are.equal(0, tileKeeperCalls)
            assert.are.equal(0, cliffKeeperCalls)
            assert.are.equal("legacy", qObj.vertAtlas)
            assert.are.equal(legMesh00, qObj.instancemesh)
            assert.is_nil(qMesh00.verts[oldQVert])
            assert.is_true(qMesh00.cleared[oldQVert])
            assert.is_not_nil(legMesh00.verts[qObj.vertId])

            -- Swap back to quaternius (frees legacy slot once) and test onVertChange relocation inside quaterniusMesh
            local oldLVert = qObj.vertId
            qObj.tile = qQuad
            qObj:updateVertex()
            assert.are.equal(1, tileKeeperCalls)
            assert.are.equal(1, cliffKeeperCalls)
            assert.are.equal("quaternius", qObj.vertAtlas)
            assert.is_nil(legMesh00.verts[oldLVert])
            local beforeReloc = qObj.vertId
            qObj:onVertChange(beforeReloc, 15)
            assert.is_nil(qMesh00.verts[beforeReloc])
            assert.is_not_nil(qMesh00.verts[15])
            assert.is_nil(legMesh00.verts[15])

            -- Destroy frees only quaternius slot and does not call tileKeeper/cliffKeeper
            qObj:destroy()
            assert.are.equal(1, tileKeeperCalls)
            assert.are.equal(1, cliffKeeperCalls)
            assert.is_nil(qMesh00.verts[15])
            assert.is_nil(qObj.vertId)
            assert.is_nil(qObj.vertAtlas)

            -- Chunk-boundary alias routes into quaterniusMesh[0][0]
            local aliasObj = Object:new(64, 10, "QAlias")
            aliasObj.tile = qQuad
            aliasObj:renderAlias()
            assert.are.equal(0, aliasObj.vertCx)
            assert.are.equal(0, aliasObj.vertCy)
            assert.are.equal("quaternius", aliasObj.vertAtlas)
            assert.are.equal(qMesh00, aliasObj.instancemesh)
            assert.is_not_nil(qMesh00.verts[aliasObj.vertId])
            assert.is_nil(qMesh10.verts[aliasObj.vertId])
        end)

        it("routes Structure:animate and Tree:render/animate across atlases cleanly", function()
            local legMesh00 = makeTrackingMesh()
            local qMesh00 = makeTrackingMesh()
            local zeroGrid = makeZeroGrid()

            _G.state = {
                objectMesh = { [0] = { [0] = legMesh00 } },
                quaterniusMesh = { [0] = { [0] = qMesh00 } },
                vertexKeeper = { [0] = { [0] = CompactArray:new(0, 0, "objectMesh") } },
                quaterniusVertexKeeper = { [0] = { [0] = CompactArray:new(0, 0, "quaterniusMesh") } },
                tileKeeper = { [0] = { [0] = { free = function() end } } },
                cliffKeeper = { [0] = { [0] = { free = function() end } } },
                chunkObjects = { [0] = { [0] = {} } },
                object = _G.newAutotable(4),
                map = { heightmap = zeroGrid, shadowmap = zeroGrid, walkingHeightmap = makeZeroGrid2D(), buildingheightmap = zeroGrid },
                scaleX = 1.0,
            }

            local qQuad = quaterniusRegistry.quads["house_cottage_4x4"]
            local lQuad = tileQuads["housing (1)"]

            local s = Structure:new(5, 5, "AnimTest")
            s.animated = true
            s.animation = anim.newAnimation({ qQuad }, 0.1)
            s:animate(0.016, true)
            assert.are.equal("quaternius", s.vertAtlas)
            assert.are.equal(qMesh00, s.instancemesh)
            assert.is_not_nil(qMesh00.verts[s.vertId])

            local oldQVert = s.vertId
            s.animation = anim.newAnimation({ lQuad }, 0.1)
            s:animate(0.016, true)
            assert.are.equal("legacy", s.vertAtlas)
            assert.are.equal(legMesh00, s.instancemesh)
            assert.is_nil(qMesh00.verts[oldQVert])
            assert.is_not_nil(legMesh00.verts[s.vertId])

            local pineQuad = quaterniusRegistry.quads["pine_1"]
            local tree = setmetatable({
                cx = 0, cy = 0, i = 6, o = 6, gx = 6, gy = 6,
                x = 100, y = 200, offsetX = 0, offsetY = 0, baseOffsetX = 0,
                offsetTimer = 0, updateTimer = 0,
                shadowValue = 1, pallete = 0,
                tile = pineQuad,
                animation = anim.newAnimation({ pineQuad }, 0.1),
            }, { __index = Tree })
            tree:animate(0.016, true)
            assert.are.equal("quaternius", tree.vertAtlas)
            assert.are.equal(qMesh00, tree.instancemesh)
            assert.are.equal(100 - 14.86, qMesh00.verts[tree.vertId][1])
            assert.are.equal(200 - 67.68, qMesh00.verts[tree.vertId][2])

            -- Simulate chopping Quaternius tree down to a legacy stump tile
            local oldTreeVert = tree.vertId
            tree.tile = lQuad
            tree:render()
            assert.are.equal("legacy", tree.vertAtlas)
            assert.are.equal(legMesh00, tree.instancemesh)
            assert.is_nil(qMesh00.verts[oldTreeVert])
            assert.is_not_nil(legMesh00.verts[tree.vertId])
        end)

        it("safely skips rendering quaternius quads when quaterniusMesh is unavailable", function()
            local legMesh00 = makeTrackingMesh()
            local zeroGrid = makeZeroGrid()
            _G.state = {
                objectMesh = { [0] = { [0] = legMesh00 } },
                vertexKeeper = { [0] = { [0] = CompactArray:new(0, 0, "objectMesh") } },
                chunkObjects = { [0] = { [0] = {} } },
                map = { heightmap = zeroGrid, shadowmap = zeroGrid },
            }
            local qObj = Object:new(2, 2, "MissingQMesh")
            qObj.tile = quaterniusRegistry.quads["rockpath_square_wide"]
            qObj:render()
            assert.is_nil(qObj.vertId)
            assert.is_nil(qObj.instancemesh)
            assert.is_nil(legMesh00.verts[1])
        end)

        it("skips empty quaternius chunks and draws populated ones alongside objectBatch in objects.draw()", function()
            local fakeLegacy = { tag = "legacy_img" }
            local fakeQuat = { tag = "quat_img", setFilter = function() end, setWrap = function() end }
            _G.objectAtlas = fakeLegacy
            _G.quaterniusAtlas = fakeQuat
            _G.state = State:new()
            _G.state.topLeftChunkX, _G.state.topLeftChunkY = 0, 0
            _G.state.bottomRightChunkX, _G.state.bottomRightChunkY = 0, 0
            _G.state.scaleX = 1
            _G.state.viewXview, _G.state.viewYview = 0, 0

            local drawn = {}
            local origDrawInstanced = love.graphics.drawInstanced
            local origSetDepthMode = love.graphics.setDepthMode
            local origSetShader = love.graphics.setShader
            local origSetColor = love.graphics.setColor
            love.graphics.drawInstanced = function(batch, count)
                drawn[#drawn + 1] = { batch = batch, count = count }
            end
            love.graphics.setDepthMode = function() end
            love.graphics.setShader = function() end
            love.graphics.setColor = function() end

            local ok, err = pcall(function()
                objects.draw()
                local qDraws = 0
                local leg00Draws = 0
                for _, d in ipairs(drawn) do
                    if d.batch == _G.state.quaterniusBatch[0][0] then qDraws = qDraws + 1 end
                    if d.batch == _G.state.objectBatch[0][0] then leg00Draws = leg00Draws + 1 end
                end
                assert.are.equal(1, leg00Draws)
                assert.are.equal(0, qDraws)

                drawn = {}
                local qObj = Object:new(4, 4, "QDraw")
                qObj.tile = quaterniusRegistry.quads["rockpath_square_wide"]
                qObj:render()
                objects.draw()
                qDraws = 0
                leg00Draws = 0
                local qCount = nil
                for _, d in ipairs(drawn) do
                    if d.batch == _G.state.quaterniusBatch[0][0] then
                        qDraws = qDraws + 1
                        qCount = d.count
                    end
                    if d.batch == _G.state.objectBatch[0][0] then leg00Draws = leg00Draws + 1 end
                end
                assert.are.equal(1, leg00Draws)
                assert.are.equal(1, qDraws)
                assert.are.equal(1, qCount)
            end)

            love.graphics.drawInstanced = origDrawInstanced
            love.graphics.setDepthMode = origSetDepthMode
            love.graphics.setShader = origSetShader
            love.graphics.setColor = origSetColor
            _G.state:destroy()
            if not ok then error(err) end
        end)
    end)

    describe("BuildController placement preview atlas lookup", function()
        it("draws quaternius preview quads with _G.quaterniusAtlas and falls back to legacy atlas", function()
            local fakeLegacy = { tag = "legacy_atlas" }
            local fakeQuat = { tag = "quat_atlas" }
            local drawnArgs = {}
            local origDraw = love.graphics.draw
            local origSetColor = love.graphics.setColor
            local origBuilding = buildings["__QuatBridgeTest"]
            local bc = love.filesystem.load("objects/Controllers/BuildController.lua")(nil, fakeLegacy)

            love.graphics.setColor = function() end
            love.graphics.draw = function(arg1, arg2)
                drawnArgs[#drawnArgs + 1] = { arg1, arg2 }
            end

            _G.quaterniusAtlas = fakeQuat
            _G.state = State:new()
            _G.state.scaleX = 1

            local qQuad = quaterniusRegistry.quads["house_cottage_4x4"]
            local lQuad = tileQuads["housing (1)"]
            buildings["__QuatBridgeTest"] = { quad = qQuad, offsetX = 0, offsetY = -59, w = 4, h = 4 }
            bc.active = true
            bc.canBuild = true
            bc.building = "__QuatBridgeTest"
            bc.FX, bc.FY, bc.elevationOffsetY = 0, 0, 0
            bc.isMultispriteBuilding = false

            local ok, err = pcall(function()
                bc:draw()
                assert.are.equal(fakeQuat, drawnArgs[2][1])
                assert.are.equal(qQuad, drawnArgs[2][2])

                -- Fallback when _G.quaterniusAtlas is nil
                drawnArgs = {}
                _G.quaterniusAtlas = nil
                bc:draw()
                assert.are.equal(fakeLegacy, drawnArgs[2][1])
                assert.are.equal(qQuad, drawnArgs[2][2])

                -- Legacy building always uses legacy atlas even when _G.quaterniusAtlas is loaded
                drawnArgs = {}
                _G.quaterniusAtlas = fakeQuat
                buildings["__QuatBridgeTest"].quad = lQuad
                bc:draw()
                assert.are.equal(fakeLegacy, drawnArgs[2][1])
                assert.are.equal(lQuad, drawnArgs[2][2])
            end)

            love.graphics.draw = origDraw
            love.graphics.setColor = origSetColor
            buildings["__QuatBridgeTest"] = origBuilding
            _G.state:destroy()
            if not ok then error(err) end
        end)
    end)

    describe("save/load serialization parity", function()
        it("serializes and deserializes mixed legacy and quaternius structures without leaking transient GPU state", function()
            local QuatTestStruct = _G.class("QuatBridgeTestStructure", Structure)
            QuatTestStruct.static.WIDTH = 1
            QuatTestStruct.static.LENGTH = 1
            QuatTestStruct.static.HEIGHT = 5
            QuatTestStruct.static.DESTRUCTIBLE = true
            function QuatTestStruct:initialize(gx, gy)
                Structure.initialize(self, gx, gy, "QuatBridgeTestStructure")
                self.tile = quaterniusRegistry.quads["rockpath_square_wide"]
                self:render()
            end
            function QuatTestStruct:serialize()
                local data = {}
                local sData = Structure.serialize(self)
                for k, v in pairs(sData) do
                    if type(v) ~= "function" and type(v) ~= "userdata" then
                        data[k] = v
                    end
                end
                return data
            end
            function QuatTestStruct.static:deserialize(data)
                local obj = self:allocate()
                Object.deserialize(obj, data)
                Structure.load(obj, data)
                obj.tile = quaterniusRegistry.quads["rockpath_square_wide"]
                obj:render()
                return obj
            end

            _G.quaterniusAtlas = { tag = "quat_ser" }
            _G.state = State:new()
            _G.channel.mapUpdate:push("final")
            _G.channel2.mapUpdate:push("final")
            _G.BuildController.start = true

            local WoodenTower = require("objects.Structures.WoodenTower")
            local legacyBuilding = WoodenTower:new(12, 12)
            local quatObj = QuatTestStruct:new(20, 20)
            assert.are.equal("legacy", legacyBuilding.vertAtlas)
            assert.are.equal("quaternius", quatObj.vertAtlas)
            assert.is_not_nil(_G.state.quaterniusMesh[0][0])

            local ser = quatObj:serialize()
            assert.is_nil(ser.vertAtlas)
            assert.is_nil(ser.instancemesh)
            assert.is_nil(ser.vertId)

            local payload = bitser.dumps(_G.state:serialize())
            _G.state:destroy()

            _G.state = State:new()
            _G.state.newGame = true
            _G.channel.mapUpdate:push("final")
            _G.channel2.mapUpdate:push("final")
            _G.state:deserialize(bitser.loads(payload))

            local restoredLegacy = _G.objectFromClassAtGlobal(12, 12, WoodenTower)
            local restoredQuat = _G.objectFromClassAtGlobal(20, 20, QuatTestStruct)
            assert.is_truthy(restoredLegacy)
            assert.is_truthy(restoredQuat)
            assert.are.equal("legacy", restoredLegacy.vertAtlas)
            assert.are.equal("quaternius", restoredQuat.vertAtlas)
            assert.are.equal(_G.state.objectMesh[0][0], restoredLegacy.instancemesh)
            assert.are.equal(_G.state.quaterniusMesh[0][0], restoredQuat.instancemesh)

            _G.state:destroy()
            _G.classes["QuatBridgeTestStructure"] = nil
        end)
    end)
end)
