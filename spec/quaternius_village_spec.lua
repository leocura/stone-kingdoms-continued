local b = require("busted")
local assert = require("luassert")
local bitser = require("libraries.bitser")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local State = require("objects.State")
local House = require("objects.Structures.House")
local Flat = require("objects.Structures.Flat")
local Residence = require("objects.Structures.Residence")
local BigResidence = require("objects.Structures.BigResidence")
local SaxonHall = require("objects.Structures.SaxonHall")
local Inn = require("objects.Structures.Inn")
local Apothecary = require("objects.Structures.Apothecary")
local Market = require("objects.Structures.Market")
local Granary = require("objects.Structures.Granary")
local Chapel = require("objects.Structures.Chapel")
local Church = require("objects.Structures.Church")
local Cathedral = require("objects.Structures.Cathedral")
local Well = require("objects.Structures.Well")
local Campfire = require("objects.Structures.Campfire")
local Maypole = require("objects.Structures.Maypole")
local Shrine = require("objects.Structures.Shrine")
local buildings = require("objects.buildings")
local quaterniusRegistry = require("objects.quaternius_quads")
local envQuads = require("objects.Environment.env_quads")

local function assertCenterStripAligned(obj, aliasClass, nTiles)
    local tiles = nTiles - 1
    assert.are.equal("quaternius", obj.vertAtlas)
    assert.are.equal("quaternius", _G.getQuadAtlasTag(obj.tile))
    local refTopY = (obj.gx + obj.gy) * 8 + obj.offsetY
    for tile = 1, tiles do
        local left = _G.objectFromClassAtGlobal(obj.gx, obj.gy + (tiles - tile + 1), aliasClass)
        assert.is_truthy(left, "missing left strip " .. tile .. " for " .. obj.class.name)
        assert.are.equal("quaternius", left.vertAtlas)
        assert.are.equal(refTopY, (left.gx + left.gy) * 8 + left.offsetY,
            "left strip topY mismatch on " .. obj.class.name .. " #" .. tile)

        local right = _G.objectFromClassAtGlobal(obj.gx + tile, obj.gy, aliasClass)
        assert.is_truthy(right, "missing right strip " .. tile .. " for " .. obj.class.name)
        assert.are.equal("quaternius", right.vertAtlas)
        assert.are.equal(16, right.offsetX,
            "right strip offsetX must be 16 on " .. obj.class.name .. " #" .. tile)
        assert.are.equal(refTopY, (right.gx + right.gy) * 8 + right.offsetY,
            "right strip topY mismatch on " .. obj.class.name .. " #" .. tile)
    end
end

describe("Phase 5: Housing, Civic, Religion, Tavern, Market & Amenity buildings", function()
    local origState, origQuatAtlas, origCampfire, origCampfireFloatPop, origBuildStart

    before_each(function()
        origState = _G.state
        origQuatAtlas = _G.quaterniusAtlas
        origCampfire = _G.campfire
        origCampfireFloatPop = _G.campfireFloatPop
        origBuildStart = _G.BuildController and _G.BuildController.start
        _G.quaterniusAtlas = { tag = "quaternius_village_test" }
        _G.state = State:new()
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.campfire = { peasants = 0, maxPeasants = 0 }
    end)

    after_each(function()
        if _G.state and _G.state.destroy then
            _G.state:destroy()
        end
        _G.state = origState
        _G.quaterniusAtlas = origQuatAtlas
        _G.campfire = origCampfire
        _G.campfireFloatPop = origCampfireFloatPop
        if _G.BuildController then
            _G.BuildController.start = origBuildStart
        end
    end)

    it("registers all 26 Phase 5 quads inside atlas bounds with team masks and UI icons", function()
        local expected = {
            "house_1", "house_2", "flat", "residence", "big_residence", "saxon_hall",
            "inn", "inn_interior", "apothecary", "apothecary_interior",
            "market", "market_interior", "granary", "granary_interior",
            "chapel", "chapel_interior", "church", "cathedral",
            "well", "campfire", "campfire_lit", "maypole",
            "shrine_1", "shrine_2", "banner_1", "banner_2",
        }
        assert.is_true(quaterniusRegistry.width <= 4096 and quaterniusRegistry.height <= 4096)
        for _, key in ipairs(expected) do
            local q = quaterniusRegistry.quads[key]
            assert.is_truthy(q, "missing quad: " .. key)
            local meta = quaterniusRegistry.meta[q]
            assert.are.equal("quaternius", meta.atlas)
            assert.is_true(meta.x >= 0 and meta.y >= 0)
            assert.is_true(meta.x + meta.width <= quaterniusRegistry.width, "x overflow: " .. key)
            assert.is_true(meta.y + meta.height <= quaterniusRegistry.height, "y overflow: " .. key)
        end

        for _, key in ipairs({ "banner_1", "banner_2", "maypole", "market", "saxon_hall", "inn", "church", "cathedral" }) do
            local meta = quaterniusRegistry.meta[quaterniusRegistry.quads[key]]
            assert.is_true(meta.hasTeamPixels, "expected team-color pixels on " .. key)
        end

        local icons = {
            "assets/ui/hovel_ab.png", "assets/ui/flat_ab.png",
            "assets/ui/residence_ab.png", "assets/ui/bigresidence_ab.png",
            "assets/ui/inn_ab.png", "assets/ui/apothecary_ab.png",
            "assets/ui/market_ab.png", "assets/ui/granary_ab.png",
            "assets/ui/chapel_ab.png", "assets/ui/church_ab.png",
            "assets/ui/cathedral_ab.png", "assets/ui/maypole_ab.png",
            "assets/ui/decor/shrine_ab.png", "assets/ui/decor/well_ab.png",
            "assets/ui/small_garden_ab.png", "assets/ui/medium_garden_ab.png",
            "assets/ui/large_garden_ab.png",
        }
        for _, path in ipairs(icons) do
            assert.is_not_nil(love.filesystem.getInfo(path), "missing icon: " .. path)
        end
    end)

    it("wires residential buildings and SaxonHall with seamless strip alignment and variant persistence", function()
        local h1 = House:new(10, 10, 1)
        local h2 = House:new(16, 10, 2)
        assert.are.equal(1, h1.variant)
        assert.are.equal(2, h2.variant)
        assertCenterStripAligned(h1, "HouseAlias", 4)
        assertCenterStripAligned(h2, "HouseAlias", 4)

        local fl = Flat:new(22, 10)
        assertCenterStripAligned(fl, "FlatAlias", 4)
        local res = Residence:new(28, 10)
        assertCenterStripAligned(res, "ResidenceAlias", 4)
        local br = BigResidence:new(34, 10)
        assertCenterStripAligned(br, "BigResidenceAlias", 4)

        -- SaxonHall anchors center at (gx + 6, gy + 6)
        local hall = SaxonHall:new(10, 20)
        local center = _G.objectFromClassAtGlobal(16, 26, "SaxonHallAlias")
        assert.is_truthy(center)
        assert.are.equal("quaternius", center.vertAtlas)
        local refTopY = (center.gx + center.gy) * 8 + center.offsetY
        for tile = 1, 6 do
            local left = _G.objectFromClassAtGlobal(10 + tile - 1, 26, "SaxonHallAlias")
            assert.is_truthy(left)
            assert.are.equal("quaternius", left.vertAtlas)
            assert.are.equal(refTopY, (left.gx + left.gy) * 8 + left.offsetY)

            local right = _G.objectFromClassAtGlobal(16, 20 + (6 - tile), "SaxonHallAlias")
            assert.is_truthy(right)
            assert.are.equal("quaternius", right.vertAtlas)
            assert.are.equal(16, right.offsetX)
            assert.are.equal(refTopY, (right.gx + right.gy) * 8 + right.offsetY)
        end
        assert.is_false(_G.objectFromClassAtGlobal(12, 27, "SaxonHallDoor"))

        -- BuildController preview offsets match registry exactly
        local _, px, py = envQuads.getBuildingOffsets("house_1", 4)
        assert.are.equal(quaterniusRegistry.quads["house_1"], buildings["House"].quad)
        assert.are.equal(px, buildings["House"].offsetX)
        assert.are.equal(py, buildings["House"].offsetY)
        local _, spx, spy = envQuads.getBuildingOffsets("saxon_hall", 7)
        assert.are.equal(quaterniusRegistry.quads["saxon_hall"], buildings["SaxonHall"].quad)
        assert.are.equal(spx, buildings["SaxonHall"].offsetX)
        assert.are.equal(spy, buildings["SaxonHall"].offsetY)

        -- Round-trip House variant 2 across bitser serialize/deserialize
        _G.BuildController.start = true
        local payload = bitser.dumps(_G.state:serialize())
        _G.state:destroy()
        _G.state = State:new()
        _G.state.newGame = true
        _G.channel.mapUpdate:push("final")
        _G.channel2.mapUpdate:push("final")
        _G.state:deserialize(bitser.loads(payload))
        local restoredH2 = _G.objectFromClassAtGlobal(16, 10, House)
        assert.is_truthy(restoredH2)
        assert.are.equal(2, restoredH2.variant)
        assert.are.equal("quaternius", restoredH2.vertAtlas)
        assert.is_truthy(hall)
    end)

    it("wires Inn, Apothecary, Market, and Granary with cutaway hover swaps", function()
        local inn = Inn:new(10, 10)
        assertCenterStripAligned(inn, "InnAlias", 5)
        inn:exitHover(true)
        assert.is_false(inn.tileIsInterior)
        assert.are.equal("quaternius", inn.vertAtlas)
        inn:enterHover(true)
        assert.is_true(inn.tileIsInterior)
        assert.are.equal("quaternius", inn.vertAtlas)

        -- InnAnimation keeps gameplay flag without overwriting legacy tile
        inn.partyObj:activate()
        assert.is_true(inn.partyObj.animated)
        inn.partyObj:animate()
        local tileQuads = require("objects.object_quads")
        assert.are.equal(tileQuads["empty"], inn.partyObj.tile)

        local ap = Apothecary:new(18, 10)
        assertCenterStripAligned(ap, "ApothecaryAlias", 6)
        ap:exitHover(true)
        assert.is_false(ap.hover)
        ap:enterHover(true)
        assert.is_true(ap.hover)

        local mk = Market:new(26, 10)
        assertCenterStripAligned(mk, "MarketAlias", 5)
        local mkExtTile = mk.tile
        mk:enterHover()
        assert.is_true(mk.hover)
        assert.are_not.equal(mkExtTile, mk.tile)
        mk:exitHover()
        assert.is_false(mk.hover)
        assert.are.equal(mkExtTile, mk.tile)

        local gr = Granary:new(34, 10)
        assertCenterStripAligned(gr, "GranaryAlias", 4)
        assert.are.equal(9, #gr.foodpile)
        gr:exitHover(true)
        assert.are.equal("quaternius", gr.vertAtlas)
        gr:enterHover(true)
        assert.are.equal("quaternius", gr.vertAtlas)
    end)

    it("wires Chapel (ext/int), Church, and Cathedral onto Quaternius atlas", function()
        local cp = Chapel:new(10, 10)
        assertCenterStripAligned(cp, "ChapelAlias", 6)
        local cpExt = cp.tile
        cp:enterHover()
        assert.are_not.equal(cpExt, cp.tile)
        cp:exitHover()
        assert.are.equal(cpExt, cp.tile)

        local ch = Church:new(20, 10)
        assertCenterStripAligned(ch, "ChurchAlias", 9)

        local ct = Cathedral:new(10, 24)
        assertCenterStripAligned(ct, "CathedralAlias", 13)
    end)

    it("wires Well, Campfire (unlit/lit), Maypole, and Shrine variants with exact prop preview offsets", function()
        local well = Well:new(10, 10)
        assert.are.equal("quaternius", well.vertAtlas)
        assert.are.equal(quaterniusRegistry.quads["well"], well.tile)
        assert.are.equal(0, well.offsetX)
        assert.are.equal(8, well.offsetY)
        local wpx, wpy = envQuads.getPropOffsets("well", 2)
        assert.are.equal(quaterniusRegistry.quads["well"], buildings["Well"].quad)
        assert.are.equal(wpx, buildings["Well"].offsetX)
        assert.are.equal(wpy, buildings["Well"].offsetY)

        local s1 = Shrine:new(14, 10, 1)
        local s2 = Shrine:new(18, 10, 2)
        assert.are.equal(quaterniusRegistry.quads["shrine_1"], s1.tile)
        assert.are.equal(quaterniusRegistry.quads["shrine_2"], s2.tile)
        assert.are.equal(8, s1.offsetY)
        assert.are.equal(8, s2.offsetY)

        local mp = Maypole:new(24, 10)
        assert.is_truthy(mp.pillar)
        assert.are.equal("quaternius", mp.pillar.vertAtlas)
        assert.are.equal(quaterniusRegistry.quads["maypole"], mp.pillar.tile)
        assert.are.equal(64, mp.pillar.offsetX)
        assert.are.equal(-16, mp.pillar.offsetY)
        assert.is_false(mp.pillar.animated)

        local cf = Campfire:new(36, 20)
        assert.are.equal(quaterniusRegistry.quads["campfire"], cf.animatedAlias.tile)
        assert.are.equal("quaternius", cf.animatedAlias.vertAtlas)
        local fakePeasant = { state = "Waiting" }
        local fx, fy = cf:getNextFreeSpot(fakePeasant)
        assert.is_number(fx)
        assert.is_number(fy)
        assert.are.equal(quaterniusRegistry.quads["campfire_lit"], cf.animatedAlias.tile)
        local released = cf:getFreePeasant()
        assert.are.equal(fakePeasant, released)
        assert.are.equal(quaterniusRegistry.quads["campfire"], cf.animatedAlias.tile)
    end)
end)
