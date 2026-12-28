local b = require("busted")
local assert = require("luassert")

local describe, it, before_each, after_each = b.describe, b.it, b.before_each, b.after_each

local bitser = require("libraries.bitser")
local Events = require("objects.Enums.Events")
local LanguageController = require("objects.Controllers.LanguageController")
local MissionController = require("objects.Controllers.MissionController")
local AILordProfiles = require("objects.Controllers.AILordProfiles")
local states = require("states.ui.states")
local campaignWindow

local ECONOMIC_PATH = MissionController.class.ECONOMIC_CAMPAIGN_PATH
local MILITARY_PATH = MissionController.class.MILITARY_CAMPAIGN_PATH

local function removeCampaignFiles()
    if love and love.filesystem and love.filesystem.remove then
        love.filesystem.remove(ECONOMIC_PATH)
        love.filesystem.remove(MILITARY_PATH)
    end
end

local function rectsOverlap(a, bRect)
    return a.x < (bRect.x + bRect.width)
        and (a.x + a.width) > bRect.x
        and a.y < (bRect.y + bRect.height)
        and (a.y + a.height) > bRect.y
end

describe("Phase 5: Unified Campaign Picker (Economic | Military Tabs & Rival Lord Dossier UI)", function()
    before_each(function()
        removeCampaignFiles()
        LanguageController:initialize()
        MissionController:initialize()
        campaignWindow = require("states.ui.economic.window")
        campaignWindow.refreshUnlocks()
        campaignWindow.setTrack("economic")
    end)

    after_each(function()
        removeCampaignFiles()
        MissionController:initialize()
        if campaignWindow then
            campaignWindow.refreshUnlocks()
            campaignWindow.setTrack("economic")
        end
    end)

    describe("Localization, enum ID, and frame geometry", function()
        it("preserves STATE_ECONOMIC_MISSION_PICKER = 16 and loads ui.campaign strings", function()
            assert.are.equal(16, states.STATE_ECONOMIC_MISSION_PICKER)
            local campaign = LanguageController.lines
                and LanguageController.lines.ui
                and LanguageController.lines.ui.campaign
            assert.is_table(campaign)
            assert.are.equal("Economic Missions", campaign.economicMissions)
            assert.are.equal("Economic", campaign.economicTab)
            assert.are.equal("Military", campaign.militaryTab)
            assert.are.equal("Adversary:", campaign.adversaryLabel)
            assert.are.equal("The Four Rival Lords (Coalition Siege)", campaign.coalitionTitle)
            assert.are.equal("%d Waves", campaign.wavesFormat)
            assert.are.equal("No Time Limit", campaign.noTimeLimit)
            assert.are.equal("Time Limit: %d Years", campaign.timeLimitYears)
            assert.are.equal("Repel all %d enemy waves and protect your Lord", campaign.surviveWavesGoal)
        end)

        it("places frTabEconomic, frTabMilitary, and frDossier inside frWindow without overlap", function()
            local frames = campaignWindow.frames
            local scale = campaignWindow.scale
            assert.is_table(frames)
            assert.is_table(frames.frTabEconomic)
            assert.is_table(frames.frTabMilitary)
            assert.is_table(frames.frDossier)
            assert.are.equal(frames.frListItem_2, campaignWindow.frListItem_2)

            assert.is_false(rectsOverlap(frames.frTabEconomic, frames.frTabMilitary))
            assert.is_false(rectsOverlap(frames.frTabEconomic, frames.frList))
            assert.is_false(rectsOverlap(frames.frTabMilitary, frames.frList))
            assert.is_false(rectsOverlap(frames.frDossier, frames.frDescription))
            assert.is_false(rectsOverlap(frames.frDossier, frames.frStart))

            assert.is_true(frames.frTabEconomic.x >= frames.frWindow.x)
            assert.is_true(frames.frTabMilitary.x + frames.frTabMilitary.width <= frames.frWindow.x + frames.frWindow.width)
            assert.is_true(frames.frDossier.y >= frames.frDescription.y + frames.frDescription.height + 24 * scale - 0.1)
            assert.is_true(frames.frDossier.y + frames.frDossier.height <= frames.frStart.y - 20 * scale + 0.1)
        end)
    end)

    describe("Economic | Military tab switching and list visibility", function()
        it("toggles list visibility, map vs dossier visibility, tab highlights, and buttonStart target", function()
            assert.are.equal("economic", campaignWindow.activeTrack)
            assert.is_true(campaignWindow.tabEconomicButton.checked)
            assert.is_false(campaignWindow.tabMilitaryButton.checked)
            assert.are.equal("mission1", campaignWindow.buttonStart.missionNumber)
            assert.is_true(campaignWindow.buttonStart:GetVisible())

            for i = 1, 5 do
                assert.is_true(campaignWindow.economicItems[i].background:GetVisible())
                assert.is_true(campaignWindow.economicItems[i].nameText:GetVisible())
                assert.is_false(campaignWindow.militaryItems[i].background:GetVisible())
                assert.is_false(campaignWindow.militaryItems[i].nameText:GetVisible())
            end
            if campaignWindow.campaignMapElement then
                assert.is_true(campaignWindow.campaignMapElement:GetVisible())
            end
            assert.is_false(campaignWindow.dossier.panel:GetVisible())
            assert.is_false(campaignWindow.dossier.singlePortrait:GetVisible())

            -- Click Military tab
            campaignWindow.tabMilitaryButton:OnClick()

            assert.are.equal("military", campaignWindow.activeTrack)
            assert.is_false(campaignWindow.tabEconomicButton.checked)
            assert.is_true(campaignWindow.tabMilitaryButton.checked)
            assert.are.equal("military1", campaignWindow.buttonStart.missionNumber)
            assert.are.equal("map_Fernhaven", campaignWindow.buttonStart.mapId)
            assert.are.equal(8, campaignWindow.buttonStart.chunksWide)
            assert.are.equal(8, campaignWindow.buttonStart.chunksHigh)
            assert.is_true(campaignWindow.buttonStart:GetVisible())

            for i = 1, 5 do
                assert.is_false(campaignWindow.economicItems[i].background:GetVisible())
                assert.is_false(campaignWindow.economicItems[i].nameText:GetVisible())
                assert.is_true(campaignWindow.militaryItems[i].background:GetVisible())
                assert.is_true(campaignWindow.militaryItems[i].nameText:GetVisible())
            end
            if campaignWindow.campaignMapElement then
                assert.is_false(campaignWindow.campaignMapElement:GetVisible())
            end
            assert.is_true(campaignWindow.dossier.panel:GetVisible())
            assert.is_true(campaignWindow.dossier.singlePortrait:GetVisible())

            -- Click Economic tab back
            campaignWindow.tabEconomicButton:OnClick()
            assert.are.equal("economic", campaignWindow.activeTrack)
            assert.are.equal("mission1", campaignWindow.buttonStart.missionNumber)
            if campaignWindow.campaignMapElement then
                assert.is_true(campaignWindow.campaignMapElement:GetVisible())
            end
            assert.is_false(campaignWindow.dossier.panel:GetVisible())
        end)
    end)

    describe("Track-isolated unlock persistence & centralized OnMissionCompleted", function()
        it("isolates MilitaryCampaignData.bin unlocks from CampaignData.bin and selects highest unlocked", function()
            bitser.dumpLoveFile(MILITARY_PATH, {
                currentMission = "military2",
                missionsCompleted = { true, true, true, false, false },
            }, true)

            campaignWindow.refreshUnlocks()
            assert.is_true(campaignWindow.militaryItems[1].unlocked)
            assert.is_true(campaignWindow.militaryItems[2].unlocked)
            assert.is_true(campaignWindow.militaryItems[3].unlocked)
            assert.is_false(campaignWindow.militaryItems[4].unlocked)
            assert.is_false(campaignWindow.militaryItems[5].unlocked)

            -- Economic items remain unaffected
            assert.is_true(campaignWindow.economicItems[1].unlocked)
            for i = 2, 5 do
                assert.is_false(campaignWindow.economicItems[i].unlocked)
            end

            -- Locked item click is ignored
            campaignWindow.setTrack("military")
            assert.are.equal("military3", campaignWindow.buttonStart.missionNumber)
            campaignWindow.militaryItems[4].background:OnClick()
            assert.are.equal("military3", campaignWindow.buttonStart.missionNumber)

            -- CampaignData.bin unlocks only Economic track
            bitser.dumpLoveFile(ECONOMIC_PATH, {
                currentMission = "mission1",
                missionsCompleted = { true, true, false, false, false },
            }, true)
            campaignWindow.refreshUnlocks()
            assert.is_true(campaignWindow.economicItems[2].unlocked)
            assert.is_false(campaignWindow.economicItems[3].unlocked)

            campaignWindow.setTrack("economic")
            assert.are.equal("mission2", campaignWindow.buttonStart.missionNumber)
        end)

        it("unlocks strictly idx + 1 in the matching track on Events.OnMissionCompleted without auto-clicking", function()
            campaignWindow.setTrack("military")
            assert.are.equal("military1", campaignWindow.buttonStart.missionNumber)
            assert.is_false(campaignWindow.militaryItems[2].unlocked)
            assert.is_false(campaignWindow.economicItems[2].unlocked)

            -- Completing military1 unlocks militaryItems[2] only, and does NOT auto-select military2
            _G.bus.emit(Events.OnMissionCompleted, "military1")
            assert.is_true(campaignWindow.militaryItems[2].unlocked)
            assert.is_false(campaignWindow.economicItems[2].unlocked)
            assert.are.equal("military1", campaignWindow.buttonStart.missionNumber)

            -- Clicking unlocked military2 selects it
            campaignWindow.militaryItems[2].background:OnClick()
            assert.are.equal("military2", campaignWindow.buttonStart.missionNumber)

            -- Completing mission1 unlocks economicItems[2] only
            _G.bus.emit(Events.OnMissionCompleted, "mission1")
            assert.is_true(campaignWindow.economicItems[2].unlocked)
            assert.is_false(campaignWindow.militaryItems[3].unlocked)

            -- Edge inputs must not error or unlock unexpected slots
            _G.bus.emit(Events.OnMissionCompleted, nil)
            _G.bus.emit(Events.OnMissionCompleted, "mission_raid_test")
            _G.bus.emit(Events.OnMissionCompleted, "mission5")
            _G.bus.emit(Events.OnMissionCompleted, "military5")
            assert.is_false(campaignWindow.militaryItems[3].unlocked)
            assert.is_false(campaignWindow.economicItems[3].unlocked)
        end)
    end)

    describe("Rival Lord Dossier metadata & portrait rendering across military1..military5", function()
        it("renders accurate portraits, heraldry, wave counts, and objectives for all 5 military missions", function()
            bitser.dumpLoveFile(MILITARY_PATH, {
                currentMission = "military5",
                missionsCompleted = { true, true, true, true, true },
            }, true)
            campaignWindow.refreshUnlocks()
            campaignWindow.setTrack("military")

            local expected = {
                {
                    idx = 1,
                    id = "military1",
                    lordId = "baron_rickard",
                    adversary = "Baron Rickard — The Iron Wolf",
                    assault = "3 Waves • No Time Limit",
                    coalition = false,
                    goalNeedles = { "Repel all 3 enemy waves and protect your Lord" },
                },
                {
                    idx = 2,
                    id = "military2",
                    lordId = "lady_seraphina",
                    adversary = "Lady Seraphina — The Viper",
                    assault = "4 Waves • No Time Limit",
                    coalition = false,
                    goalNeedles = { "Repel all 4 enemy waves and protect your Lord" },
                },
                {
                    idx = 3,
                    id = "military3",
                    lordId = "duke_aldric",
                    adversary = "Duke Aldric — The Boar",
                    assault = "4 Waves • Time Limit: 8 Years",
                    coalition = false,
                    goalNeedles = {
                        "Repel all 4 enemy waves and protect your Lord",
                        "Upgrade to Stone Keep (Tier 3)",
                        "Stockpile Bread: 40",
                    },
                },
                {
                    idx = 4,
                    id = "military4",
                    lordId = "lord_malcor",
                    adversary = "Lord Malcor — The Crow",
                    assault = "5 Waves • Time Limit: 10 Years",
                    coalition = false,
                    goalNeedles = {
                        "Repel all 5 enemy waves and protect your Lord",
                        "Build EngineersGuild",
                        "Treasury Gold: 1500",
                    },
                },
                {
                    idx = 5,
                    id = "military5",
                    lordId = "lord_malcor",
                    adversary = "The Four Rival Lords (Coalition Siege)",
                    assault = "6 Waves • Time Limit: 12 Years",
                    coalition = true,
                    goalNeedles = {
                        "Repel all 6 enemy waves and protect your Lord",
                        "Upgrade to Fortress (Tier 4)",
                    },
                },
            }

            for _, spec in ipairs(expected) do
                local item = campaignWindow.militaryItems[spec.idx]
                item.background:OnClick()
                assert.are.equal(spec.id, campaignWindow.buttonStart.missionNumber)

                local dossier = campaignWindow.dossier
                assert.is_true(dossier.panel:GetVisible())
                assert.is_true(dossier.adversaryText:GetVisible())
                assert.is_true(dossier.assaultText:GetVisible())
                assert.is_true(dossier.objectivesText:GetVisible())

                assert.are.equal(spec.adversary, dossier.current.adversary)
                assert.are.equal(spec.assault, dossier.current.assaultStrength)
                assert.are.equal(spec.coalition, dossier.current.isCoalition)
                assert.is_truthy(dossier.adversaryText:GetText():find(spec.adversary, 1, true))
                assert.is_truthy(dossier.assaultText:GetText():find(spec.assault, 1, true))

                for _, needle in ipairs(spec.goalNeedles) do
                    assert.is_truthy(dossier.current.objectives:find(needle, 1, true),
                        "Missing objective '" .. needle .. "' in " .. spec.id)
                end

                if spec.coalition then
                    assert.is_false(dossier.singlePortrait:GetVisible())
                    local expectedLords = {
                        "baron_rickard", "lady_seraphina", "duke_aldric", "lord_malcor",
                    }
                    assert.are.equal(4, dossier.current.portraitCount)
                    for pIdx = 1, 4 do
                        local prof = AILordProfiles.getProfile(expectedLords[pIdx])
                        assert.is_true(dossier.gridPortraits[pIdx]:GetVisible())
                        assert.are.equal(prof.portrait, dossier.gridPortraits[pIdx].portraitPath)
                    end
                else
                    local prof = AILordProfiles.getProfile(spec.lordId)
                    assert.is_true(dossier.singlePortrait:GetVisible())
                    assert.are.equal(prof.portrait, dossier.singlePortrait.portraitPath)
                    for pIdx = 1, 4 do
                        assert.is_false(dossier.gridPortraits[pIdx]:GetVisible())
                    end
                end

                -- Ensure panel Draw hook runs safely even under headless mocks
                assert.has_no.errors(function()
                    dossier.panel:Draw()
                end)
            end
        end)
    end)
end)
