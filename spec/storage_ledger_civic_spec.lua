-- Phase 5 spec: StoragePad FFI inventory, DerivedLedger, ConstructionSystem cost/refund wiring,
-- spatial pile projection, CivicSystem (seasons, weather shocks, agronomy, spoilage, rations,
-- taxes, ale, religion, fear/good, popularity, immigration), TradeAndLevySystem (Market, Fiefs,
-- rollback safety, Feudal Levies), ActionBar economy panels, LedgerOverlay, and SKV2 parity.

local b = require("busted")
local describe, it, assert = b.describe, b.it, b.assert

local World = require("src.ecs.world")
local TerrainChunkView = require("src.terrain.TerrainChunkView")
local Config = require("src.terrain.TerrainConfig")
local Spatial = require("src.sim.spatial")
local NavSurface = require("src.sim.nav_surface")
local Construction = require("src.sim.construction")
local Storage = require("src.sim.storage")
local Ledger = require("src.sim.ledger")
local Civic = require("src.sim.civic")
local TradeLevies = require("src.sim.trade_levies")
local WorldSpriteRenderer = require("src.render.world_renderer")
local Quads = require("src.assets.quads")
local Variants = require("src.data.variants")
local Save = require("src.core.save")
local App = require("src.app")
local Widgets = require("src.ui.widgets")
local Theme = require("src.ui.theme")
local ActionBar = require("src.ui.action_bar")
local EconomyPanels = require("src.ui.panels.economy_panels")
local LedgerOverlay = require("src.ui.overlays.ledger_overlay")

local function makeEcoWorld(chunksW, chunksH)
    local world = World.new({ chunksW = chunksW or 2, chunksH = chunksH or 2, maxEntities = 4096 })
    local terrainView = TerrainChunkView.new(world, { defaultBiome = Config.BIOME_ID.grass })
    local spatial = Spatial.new(world)
    spatial:rebuildAll()
    local navSurface = NavSurface.new(world, terrainView)
    navSurface:rebuildAll(spatial)
    local storage = Storage.new(world)
    local ledger = Ledger.new(world, storage, { faction = 1 })
    local civic = Civic.new(world, storage, ledger, {
        faction = 1,
        spatial = spatial,
        terrainView = terrainView,
        biome = "river_valley",
        seed = 4242,
    })
    local tradeLevies = TradeLevies.new(world, storage, civic, {
        faction = 1,
        requireMarket = true,
        autoLevies = false,
    })
    civic.onMonthAdvance = function(fac)
        tradeLevies:onMonthAdvance(fac)
    end
    local construction = Construction.new(world, terrainView, spatial, navSurface, {
        faction = 1,
        economy = storage:makeConstructionEconomy(1, civic:makeTreasury(1)),
    })
    return world, terrainView, spatial, navSurface, construction, storage, ledger, civic, tradeLevies
end

describe("Phase 5 StoragePad, DerivedLedger & pile visuals", function()
    it("stores all goods/foods/preserved variants/weapons in fixed FFI slots and handles localized pad destruction", function()
        local world, _, _, _, construction, storage, ledger = makeEcoWorld(2, 2)
        local spEid = construction:place("Stockpile", 10, 10, { ignoreCost = true })
        local g1Eid = construction:place("Granary", 20, 10, { ignoreCost = true })
        local g2Eid = construction:place("Granary", 24, 10, { ignoreCost = true }) -- adjacent to g1
        local arEid = construction:place("Armoury", 30, 10, { ignoreCost = true })
        assert.is_true(spEid ~= 0 and g1Eid ~= 0 and g2Eid ~= 0 and arEid ~= 0)

        -- Stockpile goods incl. iron, pitch, hops, ale, flour, wheat, wood, stone
        assert.are.equal(10, (storage:depositVariant(1, "pine_timber", 10)))
        assert.are.equal(8, (storage:depositVariant(1, "ashlar_stone", 8)))
        assert.are.equal(12, (storage:depositVariant(1, "iron_ore", 12)))
        assert.are.equal(6, (storage:depositVariant(1, "pitch", 6)))
        assert.are.equal(5, (storage:depositVariant(1, "hops", 5)))
        assert.are.equal(9, (storage:depositVariant(1, "rye", 9)))
        assert.are.equal(4, (storage:depositVariant(1, "fine_flour", 4)))
        assert.are.equal(3, (storage:depositVariant(1, "strong_ale", 3)))

        -- Deposit white_bread specifically on g1 and venison + hardtack specifically on g2
        assert.are.equal(14, (storage:depositVariant(1, "white_bread", 14, { preferredPadEid = g1Eid })))
        assert.are.equal(7, (storage:depositVariant(1, "venison", 7, { preferredPadEid = g2Eid })))
        assert.are.equal(5, (storage:depositVariant(1, "hardtack", 5, { preferredPadEid = g2Eid })))

        -- All 8 weapons in Armoury
        for i = 1, #Variants.WEAPONS do
            local wSlug = Variants.WEAPONS[i]
            assert.are.equal(2, (storage:depositVariant(1, wSlug, 2)))
        end

        assert.are.equal(57, ledger:getResourceTotal())
        assert.are.equal(26, ledger:getFoodTotal())
        assert.are.equal(16, ledger:getWeaponTotal())
        assert.are.equal(14, ledger:getVariantQty("white_bread"))
        assert.are.equal(7, ledger:getVariantQty("venison"))
        assert.are.equal(5, ledger:getVariantQty("hardtack"))
        assert.are.equal(2, ledger:getPadCount("granary"))

        -- Verify spatial pile projection returns valid legacy quad names for pad visuals
        local spPiles = Storage.getVisualPilesForPad(world, spEid)
        assert.are.equal(8, #spPiles)
        assert.are.equal("wood_stockpile (10)", spPiles[1].quadName)

        -- Render chunk headlessly with WorldSpriteRenderer and confirm extra pile instances emitted
        local quads = Quads.load()
        local renderer = WorldSpriteRenderer.new({ quads = quads, headless = true, chunksW = 2, chunksH = 2 })
        local lCount = renderer:rebuildChunk(0, 0, world, TerrainChunkView.new(world), nil)
        assert.is_true(lCount >= 8)

        -- Destroy ONLY Granary g1 directly: exact white_bread vanishes; g2 goods remain with zero drift!
        world:destroy(g1Eid)
        assert.are.equal(0, ledger:getVariantQty("white_bread"))
        assert.are.equal(7, ledger:getVariantQty("venison"))
        assert.are.equal(5, ledger:getVariantQty("hardtack"))
        assert.are.equal(12, ledger:getFoodTotal())
        assert.are.equal(1, ledger:getPadCount("granary"))
        assert.are.equal(32, ledger:getPhysicalCapacity("bread"))
    end)

    it("enforces LOWEST_VALUE / HIGHEST_SPOILAGE / HIGHEST_MORALE / NEAREST_PAD policies and Construction costs/refunds", function()
        local world, _, _, _, construction, storage, ledger = makeEcoWorld(2, 2)
        local spNear = construction:place("Stockpile", 10, 10, { ignoreCost = true })
        local spFar = construction:place("Stockpile", 15, 10, { ignoreCost = true }) -- adjacent
        assert.is_true(spNear ~= 0 and spFar ~= 0)

        -- Put oak_timber (val 9) and pine_timber (val 4)
        storage:depositVariant(1, "oak_timber", 5, { preferredPadEid = spNear })
        storage:depositVariant(1, "pine_timber", 5, { preferredPadEid = spNear })

        -- Placing House (cost 5 wood) MUST withdraw LOWEST_VALUE pine_timber first, preserving oak_timber
        local hEid, hErr = construction:place("House", 28, 28)
        assert.is_true(hEid ~= 0, tostring(hErr))
        assert.are.equal(0, ledger:getVariantQty("pine_timber"))
        assert.are.equal(5, ledger:getVariantQty("oak_timber"))

        -- Placing another House fails when only oak_timber remains? No, oak is 5 wood!
        local h2Eid = construction:place("House", 34, 28)
        assert.is_true(h2Eid ~= 0)
        assert.are.equal(0, ledger:getVariantQty("oak_timber"))

        -- Third House fails cleanly with insufficient resources
        local h3Eid, h3Err = construction:place("House", 40, 28)
        assert.are.equal(0, h3Eid)
        assert.matches("Insufficient", h3Err)

        -- Demolishing House at (28, 28) refunds 5 pine_timber to NEAREST pad (spFar at x=15 is closer to x=28 than spNear at x=10)
        local okDem = construction:demolishAt(28, 28)
        assert.is_true(okDem)
        assert.are.equal(5, storage:getPadVariantQty(spFar, "pine_timber"))
        assert.are.equal(0, storage:getPadVariantQty(spNear, "pine_timber"))

        -- Test HIGHEST_SPOILAGE and HIGHEST_MORALE policies
        local grEid = construction:place("Granary", 10, 20, { ignoreCost = true })
        assert.is_true(grEid ~= 0)
        storage:depositVariant(1, "hardtack", 4)    -- spoil 0.004
        storage:depositVariant(1, "white_bread", 4) -- spoil 0.07
        storage:depositVariant(1, "rye_bread", 4)   -- spoil 0.04
        local got, bd = storage:withdrawCategory(1, "bread", 5, Storage.POLICY.HIGHEST_SPOILAGE)
        assert.are.equal(5, got)
        assert.are.equal("white_bread", bd[1].def.slug)
        assert.are.equal(4, bd[1].qty)
        assert.are.equal("rye_bread", bd[2].def.slug)
        assert.are.equal(1, bd[2].qty)

        storage:depositVariant(1, "small_ale", 3)   -- morale 0.5
        storage:depositVariant(1, "strong_ale", 3)  -- morale 1.5
        local aleGot, aleBd = storage:withdrawCategory(1, "ale", 2, Storage.POLICY.HIGHEST_MORALE)
        assert.are.equal(2, aleGot)
        assert.are.equal("strong_ale", aleBd[1].def.slug)
        assert.is_true(world:alive(grEid))
    end)
end)

describe("Phase 5 CivicSystem, TradeAndLevySystem & SKV2 parity", function()
    it("applies seasonal spoilage with basis-point precision and weather shock modifiers", function()
        local _, _, _, _, construction, storage, ledger, civic = makeEcoWorld(2, 2)
        construction:place("Granary", 10, 10, { ignoreCost = true })
        storage:depositVariant(1, "white_bread", 10) -- spoilage 0.07
        storage:depositVariant(1, "hardtack", 10)    -- spoilage 0.004

        -- Summer (1.5x) + summer_drought (+0.35) => 1.85x multiplier:
        --   white_bread (0.07 * 1.85 = 0.1295): 10 * 1295 = 12950 bp -> loses 1, keeps 2950 bp
        --   hardtack    (0.004 * 1.85 = 0.0074): 10 * 74 = 740 bp -> loses 0 (preservation works!)
        civic:setDate(1, 7, 1001)
        civic:setWeatherShock(1, "summer_drought")
        local lostSummer = civic:processSpoilageTick(1)
        assert.are.equal(1, lostSummer)
        assert.are.equal(9, ledger:getVariantQty("white_bread"))
        assert.are.equal(10, ledger:getVariantQty("hardtack"))

        -- Winter (0.35x, no shock) spoils far less than Summer
        civic:setDate(1, 1, 1002)
        civic:setWeatherShock(1, "none")
        storage:depositVariant(1, "venison", 10) -- 0.07 * 0.35 = 0.0245 -> 10*245 = 2450 bp (< 10000 on tick 1)
        local lostW1 = civic:processSpoilageTick(1)
        assert.are.equal(0, lostW1)
        -- Accumulates across ticks until >= 10000 bp (tick 5 hits 12250 -> loses 1)
        for _ = 1, 3 do civic:processSpoilageTick(1) end
        assert.are.equal(10, ledger:getVariantQty("venison"))
        civic:processSpoilageTick(1)
        assert.are.equal(9, ledger:getVariantQty("venison"))
        local _, flowOut = ledger:getFlow("venison")
        assert.are.equal(1, flowOut)

        -- Agronomy multiplier reflects biome, season, weather shock, rotation
        local goodMult = Civic.computeYieldMultiplier("river_valley", "Autumn", "bumper_harvest", { category = "grain", rotated = true })
        local badMult = Civic.computeYieldMultiplier("grasslands", "Summer", "summer_drought", { category = "grain", repeatCount = 2 })
        assert.is_true(goodMult > badMult * 1.8)
    end)

    it("computes ration, tax, ale, religion, fear/good, diversity, popularity, productivity, and immigration math", function()
        local _, _, _, _, construction, storage, _, civic = makeEcoWorld(2, 2)
        construction:place("WoodenKeep", 10, 10, { ignoreCost = true }) -- housing +8
        construction:place("Campfire", 18, 12, { ignoreCost = true, allowUnbuildable = true })
        construction:place("Stockpile", 20, 10, { ignoreCost = true })
        construction:place("Granary", 26, 10, { ignoreCost = true })
        construction:place("Inn", 32, 10, { ignoreCost = true })
        construction:place("Chapel", 38, 10, { ignoreCost = true })
        construction:place("SmallGarden", 44, 10, { ignoreCost = true }) -- fear +1

        -- 4 diverse food types (+5 diversity bonus) + ale
        storage:depositVariant(1, "orchard_apples", 4)
        storage:depositVariant(1, "white_bread", 10)
        storage:depositVariant(1, "farm_cheese", 4)
        storage:depositVariant(1, "venison", 4)
        storage:depositVariant(1, "small_ale", 2)

        for i = 1, 5 do civic:spawnPeasant(1, 18 + (i % 2), 12) end

        -- Low taxes (-2), Extra rations (+4), 4 foods (+5), 1 Inn ale (+4), 1 Chapel covering 5 (+1), SmallGarden (+1)
        civic:setTaxLevel(1, "LowTaxes")
        civic:setRationLevel(1, "all", "ExtraRations")
        local startGold = civic:getGold(1)
        local taxDelta, taxOk = civic:processTaxTick(1)
        assert.is_true(taxOk)
        assert.are.equal(3, taxDelta) -- round(5 * 0.6) = 3
        assert.are.equal(startGold + 3, civic:getGold(1))

        local consumed, cbd = civic:processRationTick(1)
        assert.are.equal(8, consumed) -- round(5 * 1.5) = 8
        assert.are.equal("white_bread", cbd[1].def.slug) -- highest spoilage eaten first!

        local suppliedInns = civic:processAleTick(1)
        assert.are.equal(1, suppliedInns)
        civic:recomputeFactors(1)

        local br = civic:getPopularityBreakdown(1)
        assert.are.equal(-2, br.tax)
        assert.are.equal(4, br.rations)
        assert.are.equal(5, br.diversity)
        assert.are.equal(4, br.ale)
        assert.are.equal(1, br.religion)
        assert.are.equal(1, br.fearGood)
        assert.are.equal(0, br.overcrowding)
        assert.are.equal(63, br.target) -- 50 - 2 + 4 + 5 + 4 + 1 + 1

        -- Campfire immigration spawns peasant when pop >= 55 and under housing cap (8)
        civic:setPopularityImmediate(1, 60)
        local delta1 = civic:processImmigrationTick(1)
        assert.are.equal(1, delta1)
        assert.are.equal(6, civic:getPopulationBreakdown(1).total)

        -- Emigration removes idle peasant when pop < 50
        civic:setPopularityImmediate(1, 40)
        local delta2 = civic:processImmigrationTick(1)
        assert.are.equal(-1, delta2)
        assert.are.equal(5, civic:getPopulationBreakdown(1).total)
    end)

    it("rolls back full-pad fief buys safely and handles Market trade and Crown Feudal Levies", function()
        local _, _, _, _, construction, storage, ledger, civic, tradeLevies = makeEcoWorld(2, 2)
        construction:place("Granary", 10, 10, { ignoreCost = true })
        construction:place("Stockpile", 20, 10, { ignoreCost = true })
        construction:place("Market", 30, 10, { ignoreCost = true })

        -- Fill Granary bread capacity (32) completely so fief buy for white_bread MUST roll back
        storage:depositVariant(1, "rye_bread", 32)
        assert.are.equal(0, storage:getFreeCapacity(1, "white_bread"))

        tradeLevies:ensureFiefs(1)
        local goldBefore = civic:getGold(1)
        local fiefBefore = tradeLevies:getFiefSnapshots(1)[2] -- Abadia Dourada sells white_bread
        local wbStockBefore = 0
        for i = 1, #fiefBefore.stock do
            if fiefBefore.stock[i].slug == "white_bread" then wbStockBefore = fiefBefore.stock[i].qty end
        end
        assert.is_true(wbStockBefore >= 5)

        local okBuy, errBuy = tradeLevies:buyFromFief(1, 2, "white_bread", 5)
        assert.is_false(okBuy)
        assert.matches("full", string.lower(errBuy))
        assert.are.equal(goldBefore, civic:getGold(1))
        assert.are.equal(32, ledger:getPhysicalQty("bread"))

        local fiefAfter = tradeLevies:getFiefSnapshots(1)[2]
        local wbStockAfter = 0
        for i = 1, #fiefAfter.stock do
            if fiefAfter.stock[i].slug == "white_bread" then wbStockAfter = fiefAfter.stock[i].qty end
        end
        assert.are.equal(wbStockBefore, wbStockAfter)

        -- Sell 10 rye_bread at Market, then successfully buy 5 white_bread from fief
        local okSell, earned = tradeLevies:sellToMarket(1, "rye_bread", 10)
        assert.is_true(okSell)
        assert.are.equal(40, earned)
        local okBuy2, cost2 = tradeLevies:buyFromFief(1, 2, "white_bread", 5)
        assert.is_true(okBuy2)
        assert.is_true(cost2 > 0)
        assert.are.equal(5, ledger:getVariantQty("white_bread"))

        -- Feudal Levies: reject when short, fulfill all-or-nothing when ready, penalize on deadline expiry
        local levyEid = tradeLevies:issueLevy(1, {
            kind = 1, issuedTick = 0, deadlineTick = 100, rewardGold = 200, penaltyFavor = 12,
            requirements = { { variant = "rye_bread", qty = 10 }, { variant = "pine_timber", qty = 8 } },
        })
        local okShort = tradeLevies:fulfillLevy(1, levyEid)
        assert.is_false(okShort)
        assert.are.equal(22, ledger:getVariantQty("rye_bread")) -- untouched

        storage:depositVariant(1, "pine_timber", 10)
        local goldPreLevy = civic:getGold(1)
        local okFull = tradeLevies:fulfillLevy(1, levyEid)
        assert.is_true(okFull)
        assert.are.equal(goldPreLevy + 200, civic:getGold(1))
        assert.are.equal(12, ledger:getVariantQty("rye_bread"))
        assert.are.equal(2, ledger:getVariantQty("pine_timber"))

        local expLevyEid = tradeLevies:issueLevy(1, {
            kind = 2, issuedTick = 0, deadlineTick = 50, rewardGold = 100, penaltyFavor = 15,
            requirements = { { variant = "fieldstone", qty = 20 } },
        })
        local favorBefore = civic:getState(1).royal_favor
        tradeLevies:step(1 / 30, 50, 1)
        assert.are.equal(favorBefore - 15, civic:getState(1).royal_favor)
        local levies = tradeLevies:getLevies(1)
        assert.are.equal(TradeLevies.LEVY_STATUS.FAILED, levies[2].status)
        assert.is_true(expLevyEid ~= 0)
    end)

    it("preserves exact StoragePad, spoilage_bp, KingdomState, FiefState, and LevyState parity across SKV2 save/load", function()
        local w1, _, _, _, c1, st1, l1, cv1, tl1 = makeEcoWorld(2, 2)
        c1:place("Granary", 10, 10, { ignoreCost = true })
        c1:place("Stockpile", 20, 10, { ignoreCost = true })
        st1:depositVariant(1, "venison", 10)
        st1:depositVariant(1, "iron_ore", 7)
        cv1:setDate(1, 1, 1005)
        cv1:setTaxLevel(1, "HighTaxes")
        cv1:setRationLevel(1, "garrison", "LargeRations")
        cv1:setWeatherShock(1, "harsh_winter")
        cv1:processSpoilageTick(1) -- accumulates fractional spoil_bp without losing a unit yet
        tl1:ensureFiefs(1)
        tl1:issueLevy(1, {
            kind = 2, issuedTick = 10, deadlineTick = 600, rewardGold = 175, penaltyFavor = 8,
            requirements = { { variant = "iron_ore", qty = 5 } },
        })
        l1:sync()

        local blob = Save.encode(w1, { tick = 42, seed = 4242 })
        local decoded, err = Save.decode(blob)
        assert.is_nil(err)

        local w2, tv2, sp2, ns2, _, st2, l2, cv2, tl2 = makeEcoWorld(2, 2)
        local ok = Save.applyToWorld(decoded, w2, {
            terrainView = tv2, spatial = sp2, navSurface = ns2,
            storage = st2, ledger = l2, civic = cv2,
        })
        assert.is_true(ok)

        assert.are.equal(10, l2:getVariantQty("venison"))
        assert.are.equal(7, l2:getVariantQty("iron_ore"))
        assert.are.equal(1, cv2:getCalendar(1).month)
        assert.are.equal(1005, cv2:getCalendar(1).year)
        assert.are.equal("harsh_winter", cv2:getCalendar(1).weatherShock)
        assert.are.equal("HighTaxes", cv2:getTaxLevel(1))
        assert.are.equal("LargeRations", cv2:getRationLevel(1, "garrison"))
        assert.are.equal(1, #tl2:getLevies(1))
        assert.are.equal(3, #tl2:getFiefSnapshots(1))

        -- Verify fractional spoil_bp survived byte-for-byte
        local grPads1 = st1:getPadEntityIds(1, "granary")
        local grPads2 = st2:getPadEntityIds(1, "granary")
        assert.are.equal(
            w1.pools.StoragePad:get(grPads1[1]).spoil_bp[0],
            w2.pools.StoragePad:get(grPads2[1]).spoil_bp[0]
        )
        assert.is_true(w2.pools.StoragePad:get(grPads2[1]).spoil_bp[0] > 0)
    end)

    it("registers all 8 economy ActionBar panels and LedgerOverlay cleanly without _G leaks", function()
        local before = {}
        for k in pairs(_G) do before[k] = true end

        local _, _, _, _, _, storage, ledger, civic, tradeLevies = makeEcoWorld(2, 2)
        local bar = ActionBar.new({})
        EconomyPanels.registerAll(bar, {
            ledger = ledger, storage = storage, civic = civic, tradeLevies = tradeLevies, faction = 1,
        })
        local widgets = Widgets.new(Theme.new({ headless = true }), { headless = true })
        local modes = { "stockpile", "granary", "armoury", "keep", "market", "house", "inn", "religion" }
        for i = 1, #modes do
            assert.is_true(bar:hasPanel(modes[i]))
            assert.is_true(bar:setMode(modes[i]))
            widgets:beginFrame(0, 0)
            bar:draw(widgets, 1280, 720)
            widgets:endFrame()
        end

        local overlay = LedgerOverlay.new({
            ledger = ledger, civic = civic, tradeLevies = tradeLevies, faction = 1,
        })
        local tabs = { "goods", "civic", "fiefs", "levies" }
        for i = 1, #tabs do
            overlay.activeTab = tabs[i]
            widgets:beginFrame(0, 0)
            overlay:draw(widgets, 1280, 720)
            widgets:endFrame()
        end

        local app = App.new({ chunksW = 2, chunksH = 2, preset = "grasslands", seed = 77, headless = true, startInGame = false })
        app:load()
        app:startFreebuild({ preset = "grasslands", seed = 77, chunks = 2, biome = "grasslands" })
        app:keypressed("l", "l", false)
        assert.is_true(app.inputStack:has("ledger_overlay"))
        app:keypressed("escape", "escape", false)
        assert.is_false(app.inputStack:has("ledger_overlay"))
        app:quit()

        for k in pairs(_G) do
            assert.is_true(before[k], "Phase 5 leaked global: " .. tostring(k))
        end
    end)

    it("selects subsequent feudal levies via LedgerOverlay scroll list onSelect", function()
        local _, _, _, _, _, _, ledger, civic, tradeLevies = makeEcoWorld(2, 2)
        local lv1 = tradeLevies:issueLevy(1, {
            kind = 1, issuedTick = 0, deadlineTick = 900, rewardGold = 100, penaltyFavor = 5,
            requirements = { { variant = "rye_bread", qty = 5 } },
        })
        local lv2 = tradeLevies:issueLevy(1, {
            kind = 1, issuedTick = 0, deadlineTick = 900, rewardGold = 150, penaltyFavor = 5,
            requirements = { { variant = "pine_timber", qty = 5 } },
        })
        assert.is_true(lv1 ~= 0 and lv2 ~= 0)

        local overlay = LedgerOverlay.new({
            ledger = ledger, civic = civic, tradeLevies = tradeLevies, faction = 1,
        })
        overlay.activeTab = "levies"
        local widgets = Widgets.new(Theme.new({ headless = true }), { headless = true })
        widgets:beginFrame(0, 0)
        overlay:draw(widgets, 1280, 720)
        widgets:endFrame()

        local row2 = nil
        for i = 1, #widgets.hitboxes do
            if widgets.hitboxes[i].id == "lv:list:row:" .. tostring(lv2) then
                row2 = widgets.hitboxes[i]
                break
            end
        end
        assert.is_not_nil(row2)
        local cx, cy = row2.rect.x + 10, row2.rect.y + 10
        widgets:handleMousePressed(cx, cy, 1)
        widgets:handleMouseReleased(cx, cy, 1)
        assert.are.equal(lv2, overlay.selectedLevyEid)
    end)
end)
