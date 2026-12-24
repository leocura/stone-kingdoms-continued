local busted = require("busted")
local describe, it, assert, before_each, after_each =
    busted.describe, busted.it, busted.assert, busted.before_each, busted.after_each

local bitser = require("libraries.bitser")
local TerrainConfig = require("terrain.TerrainConfig")
local TerrainTestFixtures = require("terrain.TerrainTestFixtures")
local sdfManifest = require("assets.tiles.sdf_atlas_manifest")
local Events = require("objects.Enums.Events")
local Factions = require("objects.Enums.Factions")
local State = require("objects.State")
local Swordsman = require("objects.Units.Swordsman")

local function readFile(path)
    if love and love.filesystem and love.filesystem.read then
        local content = love.filesystem.read(path)
        if content then
            return content
        end
    end
    local f = assert(io.open(path, "rb"))
    local content = f:read("*a")
    f:close()
    return content
end

local function makeSdfReader()
    local raw = readFile(sdfManifest.rawPath)
    return function(mask, u, v)
        local col = mask % 4
        local row = math.floor(mask / 4)
        local ix = math.min(123, math.max(0, math.floor(u * 124)))
        local iy = math.min(123, math.max(0, math.floor(v * 124)))
        local ax = col * 128 + 2 + ix
        local ay = row * 128 + 2 + iy
        local off = (ay * 512 + ax) * 4 + 1
        local b1, b2, b3, b4 = raw:byte(off, off + 3)
        return (b1 + b2 * 256) / 65535.0, (b3 + b4 * 256) / 65535.0
    end
end

describe("Polish Pass 4 — Four Issues Regression Suite", function()
    describe("1. Dual-grid corner warp fixture & top-2 biome pruning parity", function()
        it("avoids reversed smoothstep(1.0, 0.82, d) in dual_grid_terrain.glsl", function()
            local src = readFile("shaders/dual_grid_terrain.glsl")
            assert.is_nil(src:find("smoothstep(1.0, 0.82, d)", 1, true))
            assert.is_truthy(src:find("1.0 - smoothstep(0.82, 1.0, d)", 1, true))
        end)

        it("prunes to at most 2 non-zero biome weights across 3-way and 4-way junctions", function()
            local readSdf = makeSdfReader()
            for _, pat in ipairs(TerrainTestFixtures.JUNCTION_PATTERNS) do
                for iy = 0, 4 do
                    for ix = 0, 4 do
                        local fx = 0.08 + ix * 0.21
                        local fy = 0.08 + iy * 0.21
                        local _, weights = TerrainTestFixtures.evaluateBlend(pat, fx, fy, readSdf, {
                            warp = 0.4,
                            aa = 0.01,
                        })
                        local nonZero = 0
                        local sum = 0
                        for _, w in pairs(weights) do
                            if w > 1e-6 then
                                nonZero = nonZero + 1
                            end
                            sum = sum + w
                        end
                        assert.is_true(
                            nonZero <= 2,
                            string.format("%s at (%.2f, %.2f) had %d active biomes", pat.name, fx, fy, nonZero)
                        )
                        assert.is_true(math.abs(sum - 1.0) < 1e-5)
                    end
                end
            end
        end)

        it("locks corners cleanly with zero ghosting under high warp across all junctions", function()
            local readSdf = makeSdfReader()
            local corners = {
                { 0.04, 0.04, "tl" },
                { 0.96, 0.04, "tr" },
                { 0.04, 0.96, "bl" },
                { 0.96, 0.96, "br" },
            }
            for _, pat in ipairs(TerrainTestFixtures.JUNCTION_PATTERNS) do
                for _, aa in ipairs({ 0.005, 0.025, 0.06, 0.12 }) do
                    for _, c in ipairs(corners) do
                        local expected = pat[c[3]]
                        local dom, weights = TerrainTestFixtures.evaluateBlend(pat, c[1], c[2], readSdf, {
                            warp = 0.8,
                            aa = aa,
                        })
                        assert.are.equal(expected, dom)
                        assert.is_true((weights[expected] or 0) > 0.99)
                    end
                end
            end
        end)

        it("handles uniform 1-biome cells cleanly without SDF lookups", function()
            local calls = 0
            local pat = {
                tl = TerrainConfig.BIOME_ID.grass,
                tr = TerrainConfig.BIOME_ID.grass,
                bl = TerrainConfig.BIOME_ID.grass,
                br = TerrainConfig.BIOME_ID.grass,
            }
            local dom, weights, h = TerrainTestFixtures.evaluateBlend(pat, 0.5, 0.5, function()
                calls = calls + 1
                return 0.5, 0.5
            end, { heightsById = { [TerrainConfig.BIOME_ID.grass] = 0.72 } })
            assert.are.equal(0, calls)
            assert.are.equal(TerrainConfig.BIOME_ID.grass, dom)
            assert.are.equal(1.0, weights[TerrainConfig.BIOME_ID.grass])
            assert.are.equal(0.72, h)
        end)
    end)

    describe("2. postshader.lua HiDPI scaling, resource cleanup, table reuse & manifest removal", function()
        it("does not reference deprecated assets.tiles.terrain_v2_manifest", function()
            local src = readFile("shaders/postshader.lua")
            assert.is_nil(src:find("terrain_v2_manifest", 1, true))
        end)

        it("uses canvas pixel dimensions, reuses setBuffer target table, and releases all GPU resources", function()
            local prevLoaded = package.loaded["shaders.postshader"]
            local prevPostshader = love.postshader
            local origNewCanvas = love.graphics.newCanvas
            local origNewShader = love.graphics.newShader
            local origNewImage = love.graphics.newImage
            local origSetCanvas = love.graphics.setCanvas
            local origGetCanvas = love.graphics.getCanvas
            local origClear = love.graphics.clear
            local origGetBg = love.graphics.getBackgroundColor
            local origSetBg = love.graphics.setBackgroundColor
            local origSetBlend = love.graphics.setBlendMode
            local origSetShader = love.graphics.setShader
            local origSetColor = love.graphics.setColor
            local origDraw = love.graphics.draw
            local origGetWidth = love.graphics.getWidth
            local origGetHeight = love.graphics.getHeight

            local releasedCanvases = 0
            local releasedShaders = 0
            local releasedImages = 0
            local sentScreen = {}
            local renderTargetTables = {}
            local currentCanvas = nil

            local ok, err = pcall(function()
                love.graphics.newCanvas = function()
                    return {
                        getPixelDimensions = function() return 3840, 2160 end,
                        getDimensions = function() return 1920, 1080 end,
                        release = function() releasedCanvases = releasedCanvases + 1 end,
                    }
                end
                love.graphics.newShader = function(path)
                    return {
                        _path = path,
                        hasUniform = function() return true end,
                        send = function(_, name, val)
                            if name == "screen" then
                                sentScreen[#sentScreen + 1] = { val[1], val[2] }
                            end
                        end,
                        release = function() releasedShaders = releasedShaders + 1 end,
                    }
                end
                love.graphics.newImage = function(path)
                    return {
                        _path = path,
                        setFilter = function() end,
                        setWrap = function() end,
                        release = function() releasedImages = releasedImages + 1 end,
                    }
                end
                love.graphics.setCanvas = function(target)
                    if type(target) == "table" and target.depth == true then
                        renderTargetTables[#renderTargetTables + 1] = target
                        currentCanvas = target[1]
                    else
                        currentCanvas = target
                    end
                end
                love.graphics.getCanvas = function() return currentCanvas end
                love.graphics.clear = function() end
                love.graphics.getBackgroundColor = function() return 0, 0, 0, 1 end
                love.graphics.setBackgroundColor = function() end
                love.graphics.setBlendMode = function() end
                love.graphics.setShader = function() end
                love.graphics.setColor = function() end
                love.graphics.draw = function() end
                love.graphics.getWidth = function() return 1920 end
                love.graphics.getHeight = function() return 1080 end

                package.loaded["shaders.postshader"] = nil
                require("shaders.postshader")

                love.postshader.setBuffer("render", 1.0)
                love.postshader.setBuffer("render", 1.0)
                assert.are.equal(2, #renderTargetTables)
                assert.are.equal(renderTargetTables[1], renderTargetTables[2])

                love.postshader.addTiltshift(4)
                assert.is_true(#sentScreen >= 2)
                assert.are.equal(3840, sentScreen[1][1])
                assert.are.equal(2160, sentScreen[1][2])

                love.postshader.applyPostGrade("Winter", 0.5)
                assert.is_true(love.postshader.isInitialized())

                love.postshader.release()
                assert.is_false(love.postshader.isInitialized())
                assert.are.equal(3, releasedCanvases)
                assert.are.equal(4, releasedShaders)
                assert.are.equal(4, releasedImages)
                assert.is_nil(_G.LOVE_POSTSHADER_BLURV)
                assert.is_nil(_G.LOVE_POSTSHADER_BLURH)
                assert.is_nil(_G.LOVE_POSTSHADER_TILT_SHIFT)
            end)

            love.graphics.newCanvas = origNewCanvas
            love.graphics.newShader = origNewShader
            love.graphics.newImage = origNewImage
            love.graphics.setCanvas = origSetCanvas
            love.graphics.getCanvas = origGetCanvas
            love.graphics.clear = origClear
            love.graphics.getBackgroundColor = origGetBg
            love.graphics.setBackgroundColor = origSetBg
            love.graphics.setBlendMode = origSetBlend
            love.graphics.setShader = origSetShader
            love.graphics.setColor = origSetColor
            love.graphics.draw = origDraw
            love.graphics.getWidth = origGetWidth
            love.graphics.getHeight = origGetHeight
            package.loaded["shaders.postshader"] = prevLoaded
            love.postshader = prevPostshader

            assert.is_true(ok, tostring(err))
        end)
    end)

    describe("3. BuildController buildGx/buildGy, OnGoldChanged & deserialize reset", function()
        local bc
        local origState, origBus, origStockpile, origBuildingManager
        local origRemoveObj, origSubObj, origClassObj, origBuildings

        before_each(function()
            bc = _G.BuildController
            origState = _G.state
            origBus = _G.bus
            origStockpile = _G.stockpile
            origBuildingManager = _G.BuildingManager
            origRemoveObj = _G.removeObjectFromClassAtGlobal
            origSubObj = _G.objectFromSubclassAtGlobal
            origClassObj = _G.objectFromClassAtGlobal
            origBuildings = require("objects.buildings")
        end)

        after_each(function()
            _G.state = origState
            _G.bus = origBus
            _G.stockpile = origStockpile
            _G.BuildingManager = origBuildingManager
            _G.removeObjectFromClassAtGlobal = origRemoveObj
            _G.objectFromSubclassAtGlobal = origSubObj
            _G.objectFromClassAtGlobal = origClassObj
            origBuildings.__TestPolish4Building = nil
            if bc then
                bc:initialize()
            end
        end)

        it("resets transient fields in deserialize", function()
            bc.onBuildCallback = function() end
            bc.lastBuilding = "House"
            bc.firstTerrainHeight = 14
            bc._lastPlacementWasFree = true

            bc:deserialize({ active = false, building = "", start = false })
            assert.is_nil(bc.onBuildCallback)
            assert.is_nil(bc.lastBuilding)
            assert.is_nil(bc.firstTerrainHeight)
            assert.is_false(bc._lastPlacementWasFree)
        end)

        it("allows mousepressed to place free starter buildings (self.start = true) with zero resources", function()
            local savedPaused = _G.paused
            local savedSfx = _G.playInterfaceSfx
            local origBuild = bc.build
            local origRemoveNodes = bc.removeResourceNodes
            local builtArgs = nil

            _G.paused = false
            _G.playInterfaceSfx = function() end
            _G.state = {
                gold = 0,
                resources = { wood = 0, stone = 0 },
                Terrain = { terrainSetHeight = function() end },
            }
            bc.start = true
            bc.active = true
            bc.canBuild = true
            bc.building = "SaxonHall"
            bc.gx, bc.gy = 10, 12
            bc.width, bc.height = 1, 1
            bc.firstTerrainHeight = 0
            bc.freeBuildings = false
            bc.build = function(_, gx, gy)
                builtArgs = { gx = gx, gy = gy }
                return true
            end
            bc.removeResourceNodes = function() end

            local ok, res = pcall(function()
                return bc:mousepressed(100, 100)
            end)

            _G.paused = savedPaused
            _G.playInterfaceSfx = savedSfx
            bc.build = origBuild
            bc.removeResourceNodes = origRemoveNodes

            assert.is_true(ok, tostring(res))
            assert.is_true(res)
            assert.is_truthy(builtArgs)
            assert.are.equal(10, builtArgs.gx)
            assert.are.equal(12, builtArgs.gy)
        end)

        it("emits Events.OnGoldChanged in purchaseBuilding when spending gold", function()
            local emitted = {}
            _G.bus = {
                emit = function(ev, beforeGold, afterGold)
                    emitted[#emitted + 1] = { ev = ev, beforeGold = beforeGold, afterGold = afterGold }
                end,
            }
            _G.state = { gold = 250, resources = { wood = 50 } }
            _G.stockpile = { take = function() end }
            _G.BuildingManager = { count = function() return 1 end }
            origBuildings.__TestPolish4Building = {
                w = 1,
                h = 1,
                cost = { gold = 75, wood = 10 },
                build = function() end,
            }

            bc.freeBuildings = false
            local okPurchase = bc:purchaseBuilding("__TestPolish4Building")
            assert.is_true(okPurchase)
            assert.are.equal(175, _G.state.gold)
            assert.are.equal(1, #emitted)
            assert.are.equal(Events.OnGoldChanged, emitted[1].ev)
            assert.are.equal(250, emitted[1].beforeGold)
            assert.are.equal(175, emitted[1].afterGold)
        end)

        it("uses self.gx/self.gy (buildGx/buildGy) when build() is called with nil coordinates", function()
            local builtAt = nil
            local clearedAt = {}
            local queriedAt = nil
            local addedObj = nil
            local callbackFired = false

            _G.state = { gold = 500, resources = { wood = 100 } }
            _G.stockpile = { take = function() end }
            _G.BuildingManager = {
                count = function() return 1 end,
                add = function(_, obj) addedObj = obj end,
            }
            _G.removeObjectFromClassAtGlobal = function(x, y)
                clearedAt[#clearedAt + 1] = { x, y }
            end
            _G.objectFromSubclassAtGlobal = function() return nil end
            local fakeObj = { name = "FakeBuilt" }
            _G.objectFromClassAtGlobal = function(x, y)
                queriedAt = { x, y }
                return fakeObj
            end

            origBuildings.__TestPolish4Building = {
                w = 2,
                h = 2,
                cost = { wood = 5 },
                build = function(_, x, y)
                    builtAt = { x, y }
                end,
            }

            bc:initialize()
            bc.active = true
            bc.canBuild = true
            bc.start = false
            bc.gx = 14
            bc.gy = 22
            bc.building = "__TestPolish4Building"
            bc.onBuildCallback = function() callbackFired = true end

            local res = bc:build(nil, nil)
            assert.is_true(res)
            assert.are.same({ 14, 22 }, builtAt)
            assert.are.same({ 14, 22 }, queriedAt)
            assert.are.equal(fakeObj, addedObj)
            assert.is_true(callbackFired)
            assert.is_nil(bc.onBuildCallback)
            assert.are.equal(4, #clearedAt)
            assert.are.same({ 15, 23 }, clearedAt[4])
        end)
    end)

    describe("4. Soldier recruit fallback & transient patrol/attack-move/timer persistence", function()
        local savedRecruitLocation

        before_each(function()
            savedRecruitLocation = _G.selectedRecruitLocation
            if not _G.state or not _G.state.map then
                _G.state = State:new()
                if _G.channel and _G.channel.mapUpdate then
                    _G.channel.mapUpdate:push("final")
                end
                if _G.channel2 and _G.channel2.mapUpdate then
                    _G.channel2.mapUpdate:push("final")
                end
            end
            _G.selectedRecruitLocation = nil
        end)

        after_each(function()
            _G.selectedRecruitLocation = savedRecruitLocation
        end)

        it("falls back to Idle instead of throwing error() when recruit location is unknown or full", function()
            _G.selectedRecruitLocation = {
                class = { name = "UnknownStructure" },
                getNextFreeSpot = function() return 20, 20, 1 end,
            }
            local uUnknown = Swordsman:new(10, 10, Factions.PLAYER)
            assert.are.equal("Idle", uUnknown.state)
            assert.are.equal("none", uUnknown.pathState)

            local reclaimed = false
            _G.selectedRecruitLocation = {
                class = { name = "Barracks" },
                reclaimStaleSpots = function() reclaimed = true end,
                getNextFreeSpot = function() return nil, nil, nil end,
            }
            local uFull = Swordsman:new(10, 10, Factions.PLAYER)
            assert.is_true(reclaimed)
            assert.are.equal("Idle", uFull.state)
            assert.are.equal("none", uFull.pathState)
        end)

        it("falls back to Idle in Go to barracks / Go to guild when recruit location is missing or full", function()
            local u1 = Swordsman:new(10, 10, Factions.PLAYER)
            u1.state = "Go to barracks"
            _G.selectedRecruitLocation = nil
            u1:update(0.016)
            assert.are.equal("Idle", u1.state)
            assert.are.equal("none", u1.pathState)

            local u2 = Swordsman:new(10, 10, Factions.PLAYER)
            u2.state = "Go to guild"
            _G.selectedRecruitLocation = {
                class = { name = "EngineersGuild" },
                getNextFreeSpot = function() return nil, nil, nil end,
            }
            u2:update(0.016)
            assert.are.equal("Idle", u2.state)
            assert.are.equal("none", u2.pathState)
        end)

        it("persists and restores patrol, attack-move, returning-home orders and combat timers", function()
            -- Patrolling soldier
            local patroller = Swordsman:new(10, 10, Factions.PLAYER)
            patroller.state = "Patrolling"
            patroller.patrolOrigin = { gx = 10, gy = 10 }
            patroller.patrolDestination = { gx = 18, gy = 14 }
            patroller.patrolReturning = true
            patroller.attackTimer = 0.75
            patroller.scanTimer = 0.3
            patroller.chaseRepathTimer = 0.45

            local pData = bitser.loads(bitser.dumps(patroller:serialize()))
            local pRestored = Swordsman:allocate()
            pRestored:load(pData)
            assert.are.equal("Patrolling", pRestored.state)
            assert.are.same({ gx = 10, gy = 10 }, pRestored.patrolOrigin)
            assert.are.same({ gx = 18, gy = 14 }, pRestored.patrolDestination)
            assert.is_true(pRestored.patrolReturning)
            assert.are.equal(0.75, pRestored.attackTimer)
            assert.are.equal(0.3, pRestored.scanTimer)
            assert.are.equal(0.45, pRestored.chaseRepathTimer)

            -- Attack-moving soldier
            local attacker = Swordsman:new(10, 10, Factions.PLAYER)
            attacker.state = "Attack moving"
            attacker.attackMoveDestination = { gx = 24, gy = 20 }
            local aData = bitser.loads(bitser.dumps(attacker:serialize()))
            local aRestored = Swordsman:allocate()
            aRestored:load(aData)
            assert.are.equal("Attack moving", aRestored.state)
            assert.are.same({ gx = 24, gy = 20 }, aRestored.attackMoveDestination)

            -- Returning-home soldier away from home
            local returner = Swordsman:new(15, 16, Factions.PLAYER)
            returner.homeGX = 10
            returner.homeGY = 10
            returner.state = "Returning home"
            local rData = bitser.loads(bitser.dumps(returner:serialize()))
            local rRestored = Swordsman:allocate()
            rRestored:load(rData)
            assert.are.equal("Returning home", rRestored.state)
            assert.are.equal(10, rRestored.homeGX)
            assert.are.equal(10, rRestored.homeGY)
        end)
    end)
end)
