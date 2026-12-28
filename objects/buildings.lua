local tileQuads = require("objects.object_quads")
local envQuads = require("objects.Environment.env_quads")

local function gardenSpritesOrLegacy(keys, nTiles, legacySprites)
    local quads = envQuads.getQuadList(keys)
    if not quads then
        return legacySprites
    end
    local out = {}
    for i = 1, #keys do
        local _, px, py = envQuads.getBuildingOffsets(keys[i], nTiles)
        out[i] = {
            quad = quads[i],
            offsetX = px,
            offsetY = py,
        }
    end
    return out
end

local function buildingPreviewOrLegacy(key, nTiles, legacyQuad, legacyX, legacyY)
    local q = envQuads.getQuad(key)
    if not q then
        return legacyQuad, legacyX, legacyY
    end
    local _, px, py = envQuads.getBuildingOffsets(key, nTiles)
    return q, px, py
end

local function propPreviewOrLegacy(key, nTiles, legacyQuad, legacyX, legacyY)
    local q = envQuads.getQuad(key)
    if not q then
        return legacyQuad, legacyX, legacyY
    end
    local px, py = envQuads.getPropOffsets(key, nTiles)
    return q, px, py
end

local function pv(key, nTiles, legacyQuad, legacyX, legacyY, isProp)
    local q, px, py
    if isProp then
        q, px, py = propPreviewOrLegacy(key, nTiles, legacyQuad, legacyX, legacyY)
    else
        q, px, py = buildingPreviewOrLegacy(key, nTiles, legacyQuad, legacyX, legacyY)
    end
    return { quad = q, offsetX = px, offsetY = py }
end

local preview = {
    saxon = pv("saxon_hall", 7, tileQuads["small_wooden_castle (1)"], 6 * 15 + 6, 93),
    granary = pv("granary", 4, tileQuads["granary (1)"], 3 * 15 + 3, 62 + 16),
    chapel = pv("chapel", 6, tileQuads["church_small"], 70 + 10, 95 - 10),
    church = pv("church", 9, tileQuads["church_medium"], 128, 148),
    cathedral = pv("cathedral", 13, tileQuads["church_large"], 190, 194),
    apothecary = pv("apothecary", 6, tileQuads["apothecary"], 78, 88),
    house = pv("house_1", 4, tileQuads["housing (1)"], 48, 135 - 32 - 64),
    flat = pv("flat", 4, tileQuads["housing (2)"], 48, 52),
    residence = pv("residence", 4, tileQuads["housing (5)"], 48, 52),
    bigResidence = pv("big_residence", 4, tileQuads["house_big (1)"], 48, 80),
    market = pv("market", 5, tileQuads["market"], 69 - 5, 194 - 105 + 6),
    inn = pv("inn", 5, tileQuads["inn"], 64, 90),
    maypole = pv("maypole", 3, tileQuads["anim_maypole_full (1)"], 32, 50, true),
    shrine = pv("shrine_1", 2, tileQuads["shrines (1)"], 0, 28, true),
    well = pv("well", 2, tileQuads["well"], 16, 44, true),
    stockpile = pv("stockpile", 5, tileQuads["stockpile"], 64, 12),
    quarry = pv("quarry", 6, tileQuads["stone_quarry"], 64 + 16, 7 * 16 + 6),
    mine = pv("mine", 4, tileQuads["iron_mine"], 48, 64 - 16 - 4),
    orchard = pv("orchard", 3, tileQuads["farm (3)"], 32, 48 + 6),
    armoury = pv("armoury", 4, tileQuads["armory (2)"], 48, 84),
    wheatFarm = pv("wheat_farm", 3, tileQuads["farm (1)"], 32, 40 + 6 + 8),
    hopsFarm = pv("hops_farm", 3, tileQuads["farm (2)"], 32, 64 + 6 + 8),
    dairyFarm = pv("dairy_farm", 3, tileQuads["farm (4)"], 32, 48 + 6),
    woodcutter = pv("woodcutter_hut", 3, tileQuads["woodcutter_hut"], 32, 32),
    hunter = pv("hunter_hut", 3, tileQuads["hunter_hut"], 32, 32 + 5),
    windmill = pv("windmill_1", 3, tileQuads["windmill_whole"], 32, 243 - 48),
    bakery = pv("bakery", 4, tileQuads["bakery_workshop (18)"], 48, 131 - 64),
    barracks = pv("barracks", 5, tileQuads["barracks (1)"], 64, 69),
    stoneBarracks = pv("stone_barracks", 5, tileQuads["barracks (2)"], 64, 80),
    engineers = pv("engineers_guild", 5, tileQuads["siege_building (1)"], 64, 59),
    tunnelers = pv("tunnelers_guild", 5, tileQuads["siege_building (2)"], 64, 59),
    armorer = pv("armorer", 4, tileQuads["armourer_workshop (18)"], 48, 52),
    tanner = pv("tanner", 4, tileQuads["tanner_workshop (9)"], 48, 52),
    fletcher = pv("fletcher", 4, tileQuads["fletcher_workshop (18)"], 49 - 1, 53 - 5),
    poleturner = pv("poleturner", 4, tileQuads["poleturner_workshop (18)"], 48, 44),
    blacksmith = pv("blacksmith", 4, tileQuads["blacksmith_workshop (9)"], 48, 64),
    brewery = pv("brewery", 4, tileQuads["beer_workshop (18)"], 48, 131 - 64),
    stable = pv("stable", 6, tileQuads["stable"], 79, 58),
    oxTether = pv("ox_tether", 2, tileQuads["stone_oax_base (1)"], 16, 26),
    pitchRig = pv("pitch_rig", 4, tileQuads["pitch"], 49, 11),
}

local WoodenWall = require("objects.Structures.WoodenWall")
local WalkableWoodenWall = require("objects.Structures.WalkableWoodenWall")
local WoodenStairs = require("objects.Structures.WoodenStairs")
local StoneWall = require("objects.Structures.StoneWall")
local StoneStairs = require("objects.Structures.StoneStairs")
local WoodenTower = require("objects.Structures.WoodenTower")
local WoodenPerimeterTower = require("objects.Structures.WoodenPerimeterTower")
local WoodenDefenseTower = require("objects.Structures.WoodenDefenseTower")
local SaxonHall = require("objects.Structures.SaxonHall")
local Stockpile = require("objects.Structures.Stockpile")
local Granary = require("objects.Structures.Granary")
local Quarry = require("objects.Structures.Quarry")
local Mine = require("objects.Structures.Mine")
local WoodcutterHut = require("objects.Structures.WoodcutterHut")
local HunterHut = require("objects.Structures.HunterHut")
local Campfire = require("objects.Structures.Campfire")
local Orchard = require("objects.Structures.Orchard")
local Chapel = require("objects.Structures.Chapel")
local Church = require("objects.Structures.Church")
local Apothecary = require("objects.Structures.Apothecary")
local Cathedral = require("objects.Structures.Cathedral")
local WheatFarm = require("objects.Structures.WheatFarm")
local DairyFarm = require("objects.Structures.DairyFarm")
local HopsFarm = require("objects.Structures.HopsFarm")
local Windmill = require("objects.Structures.Windmill")
local Bakery = require("objects.Structures.Bakery")
local House = require("objects.Structures.House")
local Flat = require("objects.Structures.Flat")
local Residence = require("objects.Structures.Residence")
local BigResidence = require("objects.Structures.BigResidence")
local Market = require("objects.Structures.Market")
local OxTether = require("objects.Structures.OxTether")
local WoodenGateEast = require("objects.Structures.WoodenGateEast")
local WoodenGateSouth = require("objects.Structures.WoodenGateSouth")
local WoodenGateEastBig = require("objects.Structures.WoodenGateEastBig")
local WoodenGateSouthBig = require("objects.Structures.WoodenGateSouthBig")
local Inn = require("objects.Structures.Inn")
local Barracks = require("objects.Structures.Barracks")
local StoneBarracks = require("objects.Structures.StoneBarracks")
local ArcheryTarget = require("objects.Structures.ArcheryTarget")
local MeleeTarget = require("objects.Structures.MeleeTarget")
local WoodPole = require("objects.Structures.WoodPole")
local Armorer = require("objects.Structures.Armorer")
local TannerWorkshop = require("objects.Structures.TannerWorkshop")
local Brewery = require("objects.Structures.Brewery")
local Armoury = require("objects.Structures.Armoury")
local FletcherWorkshop = require("objects.Structures.Fletcher")
local PoleturnerWorkshop = require("objects.Structures.Poleturner")
local BlacksmithWorkshop = require("objects.Structures.Blacksmith")
local WoodenKeep = require("objects.Structures.WoodenKeep")
local Keep = require("objects.Structures.Keep")
local Fortress = require("objects.Structures.Fortress")
local Maypole = require("objects.Structures.Maypole")
local SmallPond = require("objects.Structures.SmallPond")
local LargePond = require("objects.Structures.LargePond")
local SmallGarden = require("objects.Structures.SmallGarden")
local MediumGarden = require("objects.Structures.MediumGarden")
local LargeGarden = require("objects.Structures.LargeGarden")
local Gallows = require("objects.Structures.Gallows")
local Gibbet = require("objects.Structures.Gibbet")
local Dungeon = require("objects.Structures.Dungeon")
local Rack = require("objects.Structures.Rack")
local Stake = require("objects.Structures.Stake")
local Stocks = require("objects.Structures.Stocks")
local DuckingStool = require("objects.Structures.DuckingStool")
local ChoppingBlock = require("objects.Structures.ChoppingBlock")
local StretchingRack = require("objects.Structures.StretchingRack")
local HeadOnStick = require("objects.Structures.HeadOnStick")
local Graveyard = require("objects.Structures.Graveyard")
local StatueNordic = require("objects.Structures.StatueNordic")
local Statue = require("objects.Structures.Statue")
local Shrine = require("objects.Structures.Shrine")
local Well = require("objects.Structures.Well")
local EngineersGuild = require("objects.Structures.EngineersGuild")
local TunnelersGuild = require("objects.Structures.TunnelersGuild")
local PerimeterTower = require("objects.Structures.PerimeterTower")
local DefenseTower = require("objects.Structures.DefenseTower")
local SquareTower = require("objects.Structures.SquareTower")
local RoundTower = require("objects.Structures.RoundTower")
local StoneGateEast = require("objects.Structures.StoneGateEast")
local StoneGateSouth = require("objects.Structures.StoneGateSouth")
local StoneGateEastBig = require("objects.Structures.StoneGateEastBig")
local StoneGateSouthBig = require("objects.Structures.StoneGateSouthBig")
local PitchRig = require("objects.Structures.PitchRig")
local Moat = require("objects.Structures.Moat")
local DrawbridgeEast = require("objects.Structures.DrawbridgeEast")
local DrawbridgeSouth = require("objects.Structures.DrawbridgeSouth")
local PitchDitch = require("objects.Structures.PitchDitch")
local BoilingOilPot = require("objects.Structures.BoilingOilPot")
local KillingPits = require("objects.Structures.KillingPits")
local Stable = require("objects.Structures.Stable")

local Lord = require("objects.Units.Lord")
require("objects.Units.Knight")

local warningTooltip = require("states.ui.warning_tooltip")
local SID = require("objects.Controllers.LanguageController").lines

local objectFromTypeAt = _G.objectFromTypeAt
local chunkWidth = _G.chunkWidth

local buildings = {
    [SaxonHall.name] = {
        quad = preview.saxon.quad,
        offsetY = preview.saxon.offsetY,
        offsetX = preview.saxon.offsetX,
        w = 7,
        h = 15,
        cost = {
            ["wood"] = 50
        },
        build = function(self, gx, gy)
            SaxonHall:new(gx, gy)
            Campfire:new(gx + 2, gy + 10)
            Lord:new(gx + 2, gy + 8)
        end,
        specialRequirements = function(self, gx, gy)
            if gx - math.ceil(self.w / 2) < 0 or gx + math.floor(self.w + self.w / 2) >= _G.chunkWidth * _G.chunksWide - 2 then
                warningTooltip:ShowTooltip(SID.tips.warning.keepCloseToEdgeOfMap)
                return false
            end
            if gy - math.ceil(self.w / 2) < 0 or gy + math.ceil(self.w + self.w / 2) >= _G.chunkHeight * _G.chunksHigh - 1 then
                warningTooltip:ShowTooltip(SID.tips.warning.keepCloseToEdgeOfMap)
                return false
            end
            return true
        end
    },
    [WoodenKeep.name] = {
        cost = {
            ["wood"] = 50
        },
    },
    [Keep.name] = {
        cost = {
            ["wood"] = 50,
            ["stone"] = 100
        },
    },
    [Fortress.name] = {
        cost = {
            ["stone"] = 200
        },
    },
    [Stockpile.name] = {
        quad = preview.stockpile.quad,
        offsetX = preview.stockpile.offsetX,
        offsetY = preview.stockpile.offsetY,
        w = 5,
        h = 5,
        cost = {
            ["stone"] = 5
        },
        build = function(self, gx, gy)
            Stockpile:new(gx, gy)
        end,
        specialRequirements = function(self, gx, gy)
            if not next(_G.stockpile.list) then
                return true
            end
            local i, o, cxx, cyy
            for w = gx - 1, self.w + gx do
                for h = gy - 1, self.h + gy do
                    i = (w) % (_G.chunkWidth)
                    o = (h) % (_G.chunkHeight)
                    cxx = math.floor(w / _G.chunkWidth)
                    cyy = math.floor(h / _G.chunkHeight)
                    if objectFromTypeAt(cxx, cyy, i, o, "Stockpile") or
                        objectFromTypeAt(cxx, cyy, i, o, "StockpileAlias") then
                        return true
                    end
                end
            end
            warningTooltip:ShowTooltip(SID.tips.warning.adjacentStockpile)
        end,
        onFailedSpecialRequirement = function()
            _G.playSpeech("adjacent_stockpile")
        end
    },
    [Granary.name] = {
        quad = preview.granary.quad,
        offsetX = preview.granary.offsetX,
        offsetY = preview.granary.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            Granary:new(gx, gy)
        end,
        specialRequirements = function(self, gx, gy)
            if not next(_G.foodpile.list) then
                return true
            end
            local i, o, cxx, cyy
            for w = gx - 1, self.w + gx do
                for h = gy - 1, self.h + gy do
                    i = (w) % (_G.chunkWidth)
                    o = (h) % (_G.chunkHeight)
                    cxx = math.floor(w / _G.chunkWidth)
                    cyy = math.floor(h / _G.chunkHeight)
                    if objectFromTypeAt(cxx, cyy, i, o, "Granary") or objectFromTypeAt(cxx, cyy, i, o, "GranaryAlias") then
                        return true
                    end
                end
            end
            warningTooltip:ShowTooltip(SID.tips.warning.adjacentGranary)
        end,
        onFailedSpecialRequirement = function()
            _G.playSpeech("adjacent_granary")
        end
    },
    [Quarry.name] = {
        quad = preview.quarry.quad,
        offsetX = preview.quarry.offsetX,
        offsetY = preview.quarry.offsetY,
        w = 6,
        h = 6,
        skipObstacleCheck = true,
        cost = {
            ["wood"] = 20
        },
        build = function(self, gx, gy)
            local stoneObjects = {}
            for xx = 0, 4 do
                for yy = 0, 4 do
                    if _G.objectFromClassAtGlobal(gx + xx, gy + yy, "Stone") then
                        local xyTable = { x = xx, y = yy }
                        table.insert(stoneObjects, xyTable)
                    end
                end
            end
            Quarry:new(gx, gy, stoneObjects)
        end,
        specialRequirements = function(self, gx, gy)
            local totalTiles = 0
            local tilesWithStone = 0
            for w = gx, self.w + gx do
                for h = gy, self.h + gy do
                    totalTiles = totalTiles + 1
                    if _G.objectFromClassAtGlobal(w, h, "Stone") then
                        tilesWithStone = tilesWithStone + 1
                    end
                end
            end
            -- if 80% of the tiles are stone, allow construction
            if tilesWithStone / totalTiles >= 0.8 then
                return true
            end
            warningTooltip:ShowTooltip(SID.tips.warning.onTopOfStone)
        end
    },
    [Mine.name] = {
        quad = preview.mine.quad,
        offsetX = preview.mine.offsetX,
        offsetY = preview.mine.offsetY,
        w = 4,
        h = 4,
        skipObstacleCheck = true,
        cost = {
            ["wood"] = 20
        },
        build = function(self, gx, gy)
            local ironObjects = {}
            for xx = 0, 3 do
                for yy = 0, 3 do
                    if _G.objectFromClassAtGlobal(gx + xx, gy + yy, "Iron") then
                        local xyTable = { x = xx, y = yy }
                        table.insert(ironObjects, xyTable)
                    end
                end
            end
            Mine:new(gx, gy, ironObjects)
        end,
        specialRequirements = function(self, gx, gy)
            for w = gx, self.w + gx do
                for h = gy, self.h + gy do
                    if _G.objectFromClassAtGlobal(w, h, "Iron") then
                        return true
                    end
                end
            end
            warningTooltip:ShowTooltip(SID.tips.warning.onTopOfIron)
        end,
        onFailedSpecialRequirement = function()
            _G.playSpeech("iron_mine_needs_iron_ore")
        end
    },
    [Chapel.name] = {
        quad = preview.chapel.quad,
        offsetX = preview.chapel.offsetX,
        offsetY = preview.chapel.offsetY,
        w = 6,
        h = 6,
        cost = {
            ["stone"] = 10,
            ["gold"] = 100,
        },
        build = function(self, gx, gy)
            Chapel:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Church.name] = {
        quad = preview.church.quad,
        offsetX = preview.church.offsetX,
        offsetY = preview.church.offsetY,
        w = 9,
        h = 9,
        cost = {
            ["stone"] = 30,
            ["gold"] = 100,
        },
        build = function(self, gx, gy)
            Church:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Cathedral.name] = {
        quad = preview.cathedral.quad,
        offsetX = preview.cathedral.offsetX,
        offsetY = preview.cathedral.offsetY,
        w = 13,
        h = 13,
        cost = {
            ["stone"] = 50,
            ["gold"] = 100,
        },
        build = function(self, gx, gy)
            Cathedral:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Apothecary.name] = {
        quad = preview.apothecary.quad,
        offsetX = preview.apothecary.offsetX,
        offsetY = preview.apothecary.offsetY,
        w = 6,
        h = 6,
        cost = {
            ["wood"] = 5
        },
        build = function(self, gx, gy)
            Apothecary:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Orchard.name] = {
        quad = preview.orchard.quad,
        offsetX = preview.orchard.offsetX,
        offsetY = preview.orchard.offsetY,
        w = 12,
        h = 12,
        cost = {
            ["wood"] = 5
        },
        build = function(self, gx, gy)
            Orchard:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [WoodenWall.name] = {
        quad = tileQuads["tile_buildings_wood_wall (1)"],
        offsetX = 0,
        offsetY = 112,
        w = 1,
        h = 1,
        cost = {
            ["wood"] = 1
        },
        build = function(self, gx, gy)
            WoodenWall:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [WalkableWoodenWall.name] = {
        quad = tileQuads["wood_wall_walkable"],
        offsetX = 0,
        offsetY = 112 - 44,
        w = 1,
        h = 1,
        cost = {
            ["wood"] = 1
        },
        build = function(self, gx, gy)
            WalkableWoodenWall:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [WoodenStairs.name] = {
        quad = tileQuads["tile_land3_wood_stairs (1)"],
        offsetX = 0,
        offsetY = 16,
        w = 1,
        h = 1,
        cost = {
            ["wood"] = 2
        },
        build = function(self, gx, gy)
            WoodenStairs:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [StoneWall.name] = {
        quad = tileQuads["tile_buildings_stone_wall_full (1)"],
        offsetX = 0,
        offsetY = 81,
        w = 1,
        h = 1,
        cost = {
            ["stone"] = 2
        },
        build = function(self, gx, gy)
            StoneWall:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [StoneStairs.name] = {
        quad = tileQuads["tile_land3_stair_stone (1)"],
        offsetX = 0,
        offsetY = 12,
        w = 1,
        h = 1,
        cost = {
            ["stone"] = 1
        },
        build = function(self, gx, gy)
            StoneStairs:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Crenellation"] = {
        quad = tileQuads["tile_buildings_stone_wall_crenelated_empty (1)"],
        offsetX = 0,
        offsetY = 101,
        w = 1,
        h = 1,
        cost = {
            ["stone"] = 1
        },
        build = function(self, gx, gy)
            local wall = _G.objectFromClassAtGlobal(gx, gy, "StoneWall")
            if wall then
                wall:setCrenelated(true)
            end
        end,
        specialRequirements = function(self, gx, gy)
            local wc = package.loaded["objects.Controllers.WallController"]
            if wc and wc.clicked then
                return true
            end
            local wall = _G.objectFromClassAtGlobal(gx, gy, "StoneWall")
            return wall ~= nil and not wall.crenelated
        end,
        allowedObstacleClasses = { "StoneWall" }
    },
    [WoodenTower.name] = {
        quad = tileQuads["wood_tower"],
        offsetX = 16,
        offsetY = 112 - 64 + 32 - 16 + 3,
        w = 2,
        h = 2,
        cost = {
            ["wood"] = 5
        },
        build = function(self, gx, gy)
            WoodenTower:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [WoodenPerimeterTower.name] = {
        quad = tileQuads["medium_wooden_tower"],
        offsetX = 48,
        offsetY = 174,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            WoodenPerimeterTower:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [WoodenDefenseTower.name] = {
        quad = tileQuads["large_wooden_tower"],
        offsetX = 64,
        offsetY = 193,
        w = 5,
        h = 5,
        cost = {
            ["wood"] = 15
        },
        build = function(self, gx, gy)
            WoodenDefenseTower:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [PerimeterTower.name] = {
        quad = tileQuads["small_tower (1)"],
        offsetX = 48,
        offsetY = 174,
        w = 4,
        h = 4,
        cost = {
            ["stone"] = 10
        },
        build = function(self, gx, gy)
            PerimeterTower:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [DefenseTower.name] = {
        quad = tileQuads["medium_tower (1)"],
        offsetX = 64,
        offsetY = 193,
        w = 5,
        h = 5,
        cost = {
            ["stone"] = 15
        },
        build = function(self, gx, gy)
            DefenseTower:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [SquareTower.name] = {
        quad = tileQuads["large_tower (1)"],
        offsetX = 80,
        offsetY = 213,
        w = 6,
        h = 6,
        cost = {
            ["stone"] = 35
        },
        build = function(self, gx, gy)
            SquareTower:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [RoundTower.name] = {
        quad = tileQuads["round_tower (1)"],
        offsetX = 80,
        offsetY = 209,
        w = 6,
        h = 6,
        cost = {
            ["stone"] = 40
        },
        build = function(self, gx, gy)
            RoundTower:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Armoury.name] = {
        quad = preview.armoury.quad,
        offsetX = preview.armoury.offsetX,
        offsetY = preview.armoury.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            Armoury:new(gx, gy)
        end,
        specialRequirements = function(self, gx, gy)
            if _G.BuildingManager:count("Armoury") == 0 then
                return true
            end
            local i, o, cxx, cyy
            for w = gx - 1, self.w + gx do
                for h = gy - 1, self.h + gy do
                    i = (w) % (_G.chunkWidth)
                    o = (h) % (_G.chunkHeight)
                    cxx = math.floor(w / _G.chunkWidth)
                    cyy = math.floor(h / _G.chunkHeight)
                    if objectFromTypeAt(cxx, cyy, i, o, "Armoury") or
                        objectFromTypeAt(cxx, cyy, i, o, "ArmouryAlias") then
                        return true
                    end
                end
            end
            warningTooltip:ShowTooltip(SID.tips.warning.adjacentArmoury)
        end,
        onFailedSpecialRequirement = function()
            _G.playSpeech("adjacent_armory")
        end
    },
    [WoodenGateEast.name] = {
        quad = tileQuads["wooden_gate (1)"],
        offsetX = 16 * 3 - 16,
        offsetY = 140 - 48 + 7,
        w = 3,
        h = 3,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            for x = 0, 2 do
                for y = 0, 2 do
                    _G.DestructionController:destroyAtLocation(gx + x, gy + y)
                end
            end
            WoodenGateEast:new(gx, gy, "east")
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "WoodenWall", "WalkableWoodenWall", "WoodenStairs" }
    },
    [WoodenGateSouth.name] = {
        quad = tileQuads["wooden_gate (2)"],
        offsetX = 16 * 3 - 16,
        offsetY = 140 - 48,
        w = 3,
        h = 3,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            for x = 0, 2 do
                for y = 0, 2 do
                    _G.DestructionController:destroyAtLocation(gx + x, gy + y)
                end
            end
            WoodenGateSouth:new(gx, gy, "south")
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "WoodenWall", "WalkableWoodenWall", "WoodenStairs" }
    },
    [WoodenGateEastBig.name] = {
        quad = tileQuads["large_wooden_gate_east"],
        offsetX = 64,
        offsetY = 150,
        w = 5,
        h = 5,
        cost = {
            ["wood"] = 20
        },
        build = function(self, gx, gy)
            for x = 0, self.w - 1 do
                for y = 0, self.h - 1 do
                    _G.DestructionController:destroyAtLocation(gx + x, gy + y)
                end
            end
            WoodenGateEastBig:new(gx, gy, "east")
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "WoodenWall", "WalkableWoodenWall", "WoodenStairs" }
    },
    [WoodenGateSouthBig.name] = {
        quad = tileQuads["large_wooden_gate_south"],
        offsetX = 64,
        offsetY = 148,
        w = 5,
        h = 5,
        cost = {
            ["wood"] = 20
        },
        build = function(self, gx, gy)
            for x = 0, self.w - 1 do
                for y = 0, self.h - 1 do
                    _G.DestructionController:destroyAtLocation(gx + x, gy + y)
                end
            end
            WoodenGateSouthBig:new(gx, gy, "south")
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "WoodenWall", "WalkableWoodenWall", "WoodenStairs" }
    },
    [StoneGateEast.name] = {
        quad = tileQuads["small_stone_gate (1)"],
        offsetX = 66,
        offsetY = 153,
        w = 5,
        h = 5,
        cost = {
            ["stone"] = 10
        },
        build = function(self, gx, gy)
            for x = 0, self.w - 1 do
                for y = 0, self.h - 1 do
                    _G.DestructionController:destroyAtLocation(gx + x, gy + y)
                end
            end
            StoneGateEast:new(gx, gy, "east")
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "StoneWall", "StoneStairs" }
    },
    [StoneGateSouth.name] = {
        quad = tileQuads["small_stone_gate (2)"],
        offsetX = 66,
        offsetY = 153,
        w = 5,
        h = 5,
        cost = {
            ["stone"] = 10
        },
        build = function(self, gx, gy)
            for x = 0, self.w - 1 do
                for y = 0, self.h - 1 do
                    _G.DestructionController:destroyAtLocation(gx + x, gy + y)
                end
            end
            StoneGateSouth:new(gx, gy, "south")
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "StoneWall", "StoneStairs" }
    },
    [StoneGateEastBig.name] = {
        quad = tileQuads["large_stone_gate (1)"],
        offsetX = 96,
        offsetY = 163,
        w = 7,
        h = 7,
        cost = {
            ["stone"] = 30
        },
        build = function(self, gx, gy)
            for x = 0, self.w - 1 do
                for y = 0, self.h - 1 do
                    _G.DestructionController:destroyAtLocation(gx + x, gy + y)
                end
            end
            StoneGateEastBig:new(gx, gy, "east")
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "StoneWall", "StoneStairs" }
    },
    [StoneGateSouthBig.name] = {
        quad = tileQuads["large_stone_gate (2)"],
        offsetX = 96,
        offsetY = 163,
        w = 7,
        h = 7,
        cost = {
            ["stone"] = 30
        },
        build = function(self, gx, gy)
            for x = 0, self.w - 1 do
                for y = 0, self.h - 1 do
                    _G.DestructionController:destroyAtLocation(gx + x, gy + y)
                end
            end
            StoneGateSouthBig:new(gx, gy, "south")
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "StoneWall", "StoneStairs" }
    },
    [WheatFarm.name] = {
        quad = preview.wheatFarm.quad,
        offsetX = preview.wheatFarm.offsetX,
        offsetY = preview.wheatFarm.offsetY,
        w = 12,
        h = 12,
        cost = {
            ["wood"] = 15
        },
        build = function(self, gx, gy)
            WheatFarm:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [HopsFarm.name] = {
        quad = preview.hopsFarm.quad,
        offsetX = preview.hopsFarm.offsetX,
        offsetY = preview.hopsFarm.offsetY,
        w = 12,
        h = 12,
        cost = {
            ["wood"] = 15
        },
        build = function(self, gx, gy)
            HopsFarm:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [DairyFarm.name] = {
        quad = preview.dairyFarm.quad,
        offsetX = preview.dairyFarm.offsetX,
        offsetY = preview.dairyFarm.offsetY,
        w = 10,
        h = 10,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            DairyFarm:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [WoodcutterHut.name] = {
        quad = preview.woodcutter.quad,
        offsetX = preview.woodcutter.offsetX,
        offsetY = preview.woodcutter.offsetY,
        w = 3,
        h = 3,
        cost = {
            ["wood"] = 3
        },
        build = function(self, gx, gy)
            WoodcutterHut:new(gx, gy)
        end,
        -- add requirement for w h
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [HunterHut.name] = {
        quad = preview.hunter.quad,
        offsetX = preview.hunter.offsetX,
        offsetY = preview.hunter.offsetY,
        w = 3,
        h = 3,
        cost = {
            ["wood"] = 3
        },
        build = function(self, gx, gy)
            HunterHut:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Windmill.name] = {
        quad = preview.windmill.quad,
        offsetX = preview.windmill.offsetX,
        offsetY = preview.windmill.offsetY,
        w = 3,
        h = 3,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            Windmill:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Bakery.name] = {
        quad = preview.bakery.quad,
        offsetX = preview.bakery.offsetX,
        offsetY = preview.bakery.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            Bakery:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [House.name] = {
        quad = preview.house.quad,
        offsetX = preview.house.offsetX,
        offsetY = preview.house.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 5
        },
        build = function(self, gx, gy)
            House:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Flat.name] = {
        quad = preview.flat.quad,
        offsetX = preview.flat.offsetX,
        offsetY = preview.flat.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            Flat:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Residence.name] = {
        quad = preview.residence.quad,
        offsetX = preview.residence.offsetX,
        offsetY = preview.residence.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 15
        },
        build = function(self, gx, gy)
            Residence:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [BigResidence.name] = {
        quad = preview.bigResidence.quad,
        offsetX = preview.bigResidence.offsetX,
        offsetY = preview.bigResidence.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 20
        },
        build = function(self, gx, gy)
            BigResidence:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Market.name] = {
        quad = preview.market.quad,
        offsetX = preview.market.offsetX,
        offsetY = preview.market.offsetY,
        w = 5,
        h = 5,
        cost = {
            ["wood"] = 15
        },
        build = function(self, gx, gy)
            Market:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Inn.name] = {
        quad = preview.inn.quad,
        offsetX = preview.inn.offsetX,
        offsetY = preview.inn.offsetY,
        w = 5,
        h = 5,
        cost = {
            ["wood"] = 15,
            ["gold"] = 100
        },
        build = function(self, gx, gy)
            Inn:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Barracks.name] = {
        quad = preview.barracks.quad,
        offsetX = preview.barracks.offsetX,
        offsetY = preview.barracks.offsetY,
        w = 10,
        h = 10,
        cost = {
            ["wood"] = 15
        },
        build = function(self, gx, gy)
            local barracks = Barracks:new(gx, gy)
            local archery = ArcheryTarget:new(gx + 7, gy + 7)
            local melee = MeleeTarget:new(gx + 2, gy + 7)
            local pole = WoodPole:new(gx + 7, gy + 2)
            archery.parent = barracks
            melee.parent = barracks
            pole.parent = barracks
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [StoneBarracks.name] = {
        quad = preview.stoneBarracks.quad,
        offsetX = preview.stoneBarracks.offsetX,
        offsetY = preview.stoneBarracks.offsetY,
        w = 10,
        h = 10,
        cost = {
            ["stone"] = 15
        },
        build = function(self, gx, gy)
            local stonebarracks = StoneBarracks:new(gx, gy)
            local archery = ArcheryTarget:new(gx + 7, gy + 7)
            local melee = MeleeTarget:new(gx + 2, gy + 7)
            local pole = WoodPole:new(gx + 7, gy + 2)
            archery.parent = stonebarracks
            melee.parent = stonebarracks
            pole.parent = stonebarracks
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [EngineersGuild.name] = {
        quad = preview.engineers.quad,
        offsetX = preview.engineers.offsetX,
        offsetY = preview.engineers.offsetY,
        w = 5,
        h = 10,
        cost = {
            ["wood"] = 10,
            ["gold"] = 100
        },
        build = function(self, gx, gy)
            EngineersGuild:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [TunnelersGuild.name] = {
        quad = preview.tunnelers.quad,
        offsetX = preview.tunnelers.offsetX,
        offsetY = preview.tunnelers.offsetY,
        w = 5,
        h = 10,
        cost = {
            ["wood"] = 10,
            ["gold"] = 100
        },
        build = function(self, gx, gy)
            TunnelersGuild:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Armorer.name] = {
        quad = preview.armorer.quad,
        offsetX = preview.armorer.offsetX,
        offsetY = preview.armorer.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 20,
            ["gold"] = 100
        },
        build = function(self, gx, gy)
            Armorer:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            if _G.BuildingManager:count("Armoury") >= 1 then
                return true
            else
                warningTooltip:ShowTooltip(SID.tips.warning.needArmoury)
            end
        end
    },
    [TannerWorkshop.name] = {
        quad = preview.tanner.quad,
        offsetX = preview.tanner.offsetX,
        offsetY = preview.tanner.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10,
            ["gold"] = 100
        },
        build = function(self, gx, gy)
            TannerWorkshop:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            if _G.BuildingManager:count("Armoury") >= 1 then
                return true
            else
                warningTooltip:ShowTooltip(SID.tips.warning.needArmoury)
            end
        end
    },
    [FletcherWorkshop.name] = {
        quad = preview.fletcher.quad,
        offsetX = preview.fletcher.offsetX,
        offsetY = preview.fletcher.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10,
            ["gold"] = 100
        },
        build = function(self, gx, gy)
            FletcherWorkshop:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            if _G.BuildingManager:count("Armoury") >= 1 then
                return true
            else
                warningTooltip:ShowTooltip(SID.tips.warning.needArmoury)
            end
        end
    },
    [PoleturnerWorkshop.name] = {
        quad = preview.poleturner.quad,
        offsetX = preview.poleturner.offsetX,
        offsetY = preview.poleturner.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10,
            ["gold"] = 100
        },
        build = function(self, gx, gy)
            PoleturnerWorkshop:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            if _G.BuildingManager:count("Armoury") >= 1 then
                return true
            else
                warningTooltip:ShowTooltip(SID.tips.warning.needArmoury)
            end
        end
    },
    [BlacksmithWorkshop.name] = {
        quad = preview.blacksmith.quad,
        offsetX = preview.blacksmith.offsetX,
        offsetY = preview.blacksmith.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 20,
            ["gold"] = 200
        },
        build = function(self, gx, gy)
            BlacksmithWorkshop:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            if _G.BuildingManager:count("Armoury") >= 1 then
                return true
            else
                warningTooltip:ShowTooltip(SID.tips.warning.needArmoury)
            end
        end
    },
    [Brewery.name] = {
        quad = preview.brewery.quad,
        offsetX = preview.brewery.offsetX,
        offsetY = preview.brewery.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            Brewery:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Stable.name] = {
        quad = preview.stable.quad,
        offsetX = preview.stable.offsetX,
        offsetY = preview.stable.offsetY,
        w = 6,
        h = 6,
        cost = {
            ["wood"] = 20
        },
        build = function(self, gx, gy)
            Stable:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [OxTether.name] = {
        quad = preview.oxTether.quad,
        offsetX = preview.oxTether.offsetX,
        offsetY = preview.oxTether.offsetY,
        w = 2,
        h = 2,
        cost = {
            ["wood"] = 5
        },
        build = function(self, gx, gy)
            OxTether:new(gx, gy)
        end,
        specialRequirements = function(self, gx, gy)
            for x = gx - 25, gx + 25 do
                for y = gy - 25, gy + 25 do
                    if _G.objectFromClassAtGlobal(x, y, "Quarry") then
                        return true
                    end
                end
            end
            warningTooltip:ShowTooltip(SID.tips.warning.closeToQuarry)
            return false
        end
    },
    ["Maypole"] = {
        quad = preview.maypole.quad,
        w = 3,
        h = 3,
        offsetX = preview.maypole.offsetX,
        offsetY = preview.maypole.offsetY,
        cost = {
            ["wood"] = 2,
            ["gold"] = 30
        },
        build = function(self, gx, gy)
            Maypole:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["SmallPond"] = {
        sprites = {
            {
                quad = tileQuads["tile_buildings_ponds (1)"],
                offsetX = 62,
                offsetY = 9
            },
            {
                quad = tileQuads["tile_buildings_ponds (2)"],
                offsetX = 62,
                offsetY = 9
            }
        },
        w = 5,
        h = 5,
        cost = {
            ["gold"] = 30
        },
        build = function(self, gx, gy, currentSprite)
            SmallPond:new(gx, gy, currentSprite)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["LargePond"] = {
        sprites = {
            {
                quad = tileQuads["tile_buildings_ponds (3)"],
                offsetX = 78,
                offsetY = 0
            },
            {
                quad = tileQuads["tile_buildings_ponds (4)"],
                offsetX = 78,
                offsetY = 0
            }
        },
        w = 6,
        h = 6,
        cost = {
            ["gold"] = 30
        },
        build = function(self, gx, gy, currentSprite)
            LargePond:new(gx, gy, currentSprite)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["SmallGarden"] = {
        sprites = gardenSpritesOrLegacy({
            "env_small_garden_1", "env_small_garden_2", "env_small_garden_3",
            "env_small_garden_4", "env_small_garden_5", "env_small_garden_6",
        }, 2, {
            {
                quad = tileQuads["tile_buildings_gardens (1)"],
                offsetX = 16,
                offsetY = 20
            },
            {
                quad = tileQuads["tile_buildings_gardens (2)"],
                offsetX = 16,
                offsetY = 4
            },
            {
                quad = tileQuads["tile_buildings_gardens (3)"],
                offsetX = 16,
                offsetY = 2
            },
            {
                quad = tileQuads["tile_buildings_gardens (4)"],
                offsetX = 16,
                offsetY = 2
            },
            {
                quad = tileQuads["tile_buildings_gardens (5)"],
                offsetX = 16,
                offsetY = 2
            },
            {
                quad = tileQuads["tile_buildings_gardens (6)"],
                offsetX = 16,
                offsetY = 2
            }
        }),
        w = 2,
        h = 2,
        cost = {
            ["gold"] = 30
        },
        build = function(self, gx, gy, currentSprite)
            SmallGarden:new(gx, gy, currentSprite)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["MediumGarden"] = {
        sprites = gardenSpritesOrLegacy({
            "env_medium_garden_1", "env_medium_garden_2", "env_medium_garden_3",
        }, 3, {
            {
                quad = tileQuads["tile_buildings_gardens (7)"],
                offsetX = 32,
                offsetY = 20
            },
            {
                quad = tileQuads["tile_buildings_gardens (8)"],
                offsetX = 32,
                offsetY = 12
            },
            {
                quad = tileQuads["tile_buildings_gardens (9)"],
                offsetX = 32,
                offsetY = 4
            }
        }),
        w = 3,
        h = 3,
        cost = {
            ["gold"] = 30
        },
        build = function(self, gx, gy, currentSprite)
            MediumGarden:new(gx, gy, currentSprite)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [PitchRig.name] = {
        quad = preview.pitchRig.quad,
        offsetX = preview.pitchRig.offsetX,
        offsetY = preview.pitchRig.offsetY,
        w = 4,
        h = 4,
        cost = {
            ["wood"] = 10,
        },
        build = function(self, gx, gy)
            PitchRig:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["LargeGarden"] = {
        sprites = gardenSpritesOrLegacy({
            "env_large_garden_1", "env_large_garden_2", "env_large_garden_3",
        }, 4, {
            {
                quad = tileQuads["tile_buildings_gardens (10)"],
                offsetX = 48,
                offsetY = 18
            },
            {
                quad = tileQuads["tile_buildings_gardens (11)"],
                offsetX = 48,
                offsetY = 4
            },
            {
                quad = tileQuads["tile_buildings_gardens (12)"],
                offsetX = 48,
                offsetY = 8
            }
        }),
        w = 4,
        h = 4,
        cost = {
            ["gold"] = 30
        },
        build = function(self, gx, gy, currentSprite)
            LargeGarden:new(gx, gy, currentSprite)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Gallows"] = {
        quad = tileQuads["anim_gallows (1)"],
        w = 2,
        h = 2,
        offsetX = 0,
        offsetY = 44,
        cost = {
            ["wood"] = 5,
            ["gold"] = 50
        },
        build = function(self, gx, gy)
            Gallows:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Gibbet"] = {
        quad = tileQuads["anim_gibbet (1)"],
        w = 2,
        h = 2,
        offsetX = 0,
        offsetY = 44,
        cost = {
            ["wood"] = 5,
            ["gold"] = 50
        },
        build = function(self, gx, gy)
            Gibbet:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Dungeon"] = {
        quad = tileQuads["anim_dungeon (1)"],
        w = 2,
        h = 2,
        offsetX = 8,
        offsetY = 44,
        cost = {
            ["stone"] = 10,
            ["gold"] = 100
        },
        build = function(self, gx, gy)
            Dungeon:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Rack"] = {
        quad = tileQuads["anim_rack (1)"],
        w = 2,
        h = 2,
        offsetX = 6,
        offsetY = 24,
        cost = {
            ["wood"] = 8,
            ["gold"] = 60
        },
        build = function(self, gx, gy)
            Rack:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Stake"] = {
        quad = tileQuads["anim_stake (1)"],
        w = 1,
        h = 1,
        offsetX = 12,
        offsetY = 56,
        cost = {
            ["wood"] = 4,
            ["gold"] = 30
        },
        build = function(self, gx, gy)
            Stake:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Stocks"] = {
        quad = tileQuads["anim_stocks (1)"],
        w = 1,
        h = 1,
        offsetX = 6,
        offsetY = 6,
        cost = {
            ["wood"] = 3,
            ["gold"] = 25
        },
        build = function(self, gx, gy)
            Stocks:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["DuckingStool"] = {
        quad = tileQuads["anim_ducking_stool (1)"],
        w = 2,
        h = 2,
        offsetX = 16,
        offsetY = 48,
        cost = {
            ["wood"] = 6,
            ["gold"] = 50
        },
        build = function(self, gx, gy)
            DuckingStool:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["ChoppingBlock"] = {
        quad = tileQuads["chopping_block_anim (1)"],
        w = 1,
        h = 1,
        offsetX = 14,
        offsetY = 44,
        cost = {
            ["wood"] = 4,
            ["gold"] = 40
        },
        build = function(self, gx, gy)
            ChoppingBlock:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["StretchingRack"] = {
        quad = tileQuads["stretching_rack"],
        w = 2,
        h = 2,
        offsetX = 16,
        offsetY = 36,
        cost = {
            ["wood"] = 6,
            ["gold"] = 55
        },
        build = function(self, gx, gy)
            StretchingRack:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["HeadOnStick"] = {
        quad = tileQuads["head_on_stick (1)"],
        w = 1,
        h = 1,
        offsetX = -8,
        offsetY = 20,
        cost = {
            ["gold"] = 15
        },
        build = function(self, gx, gy)
            HeadOnStick:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Graveyard"] = {
        quad = tileQuads["graveyard (1)"],
        w = 2,
        h = 2,
        offsetX = 0,
        offsetY = 32,
        cost = {
            ["stone"] = 4,
            ["gold"] = 40
        },
        build = function(self, gx, gy)
            Graveyard:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["StatueNordic"] = {
        quad = tileQuads["statue_nordic (1)"],
        w = 2,
        h = 2,
        offsetX = 0,
        offsetY = 44,
        cost = {
            ["stone"] = 6,
            ["gold"] = 50
        },
        build = function(self, gx, gy)
            StatueNordic:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Statue"] = {
        quad = tileQuads["statues (1)"],
        w = 2,
        h = 2,
        offsetX = 0,
        offsetY = 44,
        cost = {
            ["stone"] = 5,
            ["gold"] = 45
        },
        build = function(self, gx, gy)
            Statue:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Shrine"] = {
        quad = preview.shrine.quad,
        w = 2,
        h = 2,
        offsetX = preview.shrine.offsetX,
        offsetY = preview.shrine.offsetY,
        cost = {
            ["stone"] = 4,
            ["gold"] = 35
        },
        build = function(self, gx, gy)
            Shrine:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    ["Well"] = {
        quad = preview.well.quad,
        w = 2,
        h = 2,
        offsetX = preview.well.offsetX,
        offsetY = preview.well.offsetY,
        cost = {
            ["stone"] = 5,
            ["gold"] = 30
        },
        build = function(self, gx, gy)
            Well:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [Moat.name] = {
        quad = tileQuads["drawbridge_moats (1)"],
        w = 1,
        h = 1,
        offsetX = 0,
        offsetY = 0,
        cost = {
            ["gold"] = 5
        },
        build = function(self, gx, gy)
            Moat:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [DrawbridgeEast.name] = {
        quad = tileQuads["drawbridge_east (1)"],
        w = 3,
        h = 3,
        offsetX = 16,
        offsetY = 48,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            local underlyingMoatCoords = {}
            for x = 0, 2 do
                for y = 0, 2 do
                    local tx, ty = gx + x, gy + y
                    local existingMoat = _G.objectFromClassAtGlobal(tx, ty, "Moat")
                    if existingMoat then
                        underlyingMoatCoords[#underlyingMoatCoords + 1] = { tx, ty }
                        _G.DestructionController:destroyAtLocation(tx, ty, true, false, true)
                    end
                end
            end
            DrawbridgeEast:new(gx, gy, underlyingMoatCoords)
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "Moat" }
    },
    [DrawbridgeSouth.name] = {
        quad = tileQuads["drawbridge_south (1)"],
        w = 3,
        h = 3,
        offsetX = 16,
        offsetY = 48,
        cost = {
            ["wood"] = 10
        },
        build = function(self, gx, gy)
            local underlyingMoatCoords = {}
            for x = 0, 2 do
                for y = 0, 2 do
                    local tx, ty = gx + x, gy + y
                    local existingMoat = _G.objectFromClassAtGlobal(tx, ty, "Moat")
                    if existingMoat then
                        underlyingMoatCoords[#underlyingMoatCoords + 1] = { tx, ty }
                        _G.DestructionController:destroyAtLocation(tx, ty, true, false, true)
                    end
                end
            end
            DrawbridgeSouth:new(gx, gy, underlyingMoatCoords)
        end,
        specialRequirements = function(self, _, _)
            return true
        end,
        allowedObstacleClasses = { "Moat" }
    },
    [PitchDitch.name] = {
        quad = tileQuads["pitch_grass_1x1_low (1)"],
        w = 1,
        h = 1,
        offsetX = 0,
        offsetY = 0,
        cost = {
            ["tar"] = 1
        },
        build = function(self, gx, gy)
            PitchDitch:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    },
    [BoilingOilPot.name] = {
        quad = tileQuads["anim_boiled_oil_pot (1)"],
        w = 1,
        h = 1,
        offsetX = 12,
        offsetY = 36,
        isWallAttachment = true,
        cost = {
            ["tar"] = 2,
            ["gold"] = 50
        },
        build = function(self, gx, gy)
            BoilingOilPot:new(gx, gy)
        end,
        specialRequirements = function(self, gx, gy)
            local map = _G.state and _G.state.map
            if not map then
                return false
            end
            local wh = map.getWalkingHeight and (map:getWalkingHeight(gx, gy) or 0) or 0
            local oh = map.getOverpassHeight and (map:getOverpassHeight(gx, gy) or 0) or 0
            if math.max(wh, oh) < 36 then
                return false
            end
            if _G.objectFromClassAtGlobal and _G.objectFromClassAtGlobal(gx, gy, "BoilingOilPot") then
                return false
            end
            return true
        end,
        allowedObstacleClasses = {
            "StoneWall", "WalkableWoodenWall",
            "DefenseTower", "DefenseTowerAlias",
            "PerimeterTower", "PerimeterTowerAlias",
            "SquareTower", "SquareTowerAlias",
            "RoundTower", "RoundTowerAlias",
            "WoodenTower", "WoodenTowerAlias",
            "WoodenPerimeterTower", "WoodenPerimeterTowerAlias",
            "WoodenDefenseTower", "WoodenDefenseTowerAlias",
            "StoneGate", "StoneGateEast", "StoneGateSouth", "StoneGateAlias",
            "StoneGateBig", "StoneGateBigEast", "StoneGateBigSouth", "StoneGateEastBig", "StoneGateSouthBig", "StoneGateBigAlias",
            "WoodenGate", "WoodenGateEast", "WoodenGateSouth", "WoodenGateAlias",
            "WoodenGateBig", "WoodenGateEastBig", "WoodenGateSouthBig", "WoodenGateBigAlias",
        }
    },
    [KillingPits.name] = {
        quad = tileQuads["anim_killing_pits (16)"],
        w = 1,
        h = 1,
        offsetX = 0,
        offsetY = 4,
        cost = {
            ["wood"] = 6
        },
        build = function(self, gx, gy)
            KillingPits:new(gx, gy)
        end,
        specialRequirements = function(self, _, _)
            return true
        end
    }
}

return buildings
