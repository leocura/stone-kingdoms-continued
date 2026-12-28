require 'objects.objects'
require 'busted.runner' ()
local b = require 'busted'

local describe, it, setup, teardown = b.describe, b.it, b.setup, b.teardown
local State = require("objects.State")
local object = _G.state.object
local addObjectAt = _G.addObjectAt
local obj = {
    data = 2,
    destroy = function()
    end
}
require("spec.eventbus_spec")
require("spec.woodcutter_spec")
require("spec.orchard_spec")
require("spec.house_upgrade_spec")
require("spec.buildings_serialization_spec")
require("spec.storage_controllers_spec")
require("spec.market_trade_spec")
require("spec.combat_spec")
require("spec.fortifications_spec")
require("spec.raids_and_destruction_spec")
require("spec.economy_and_popularity_spec")
require("spec.animation_integrity_spec")
require("spec.siege_spec")
require("spec.defenses_spec")
require("spec.factions_and_diplomacy_spec")
require("spec.audio_spec")
require("spec.phase7_debt_spec")
require("spec.variant_ledger_spec")
require("spec.vertical_slice_economy_spec")
require("spec.seasons_spoilage_spec")
require("spec.stratified_rations_spec")
require("spec.fief_trade_levies_spec")
require("spec.biomes_agronomy_chains_spec")
require("spec.stage7_hardening_spec")
require("spec.phase8_content_spec")
require("spec.economy_wiring_agronomy_spec")
require("spec.economy_wiring_levies_spec")
require("spec.economy_wiring_trade_spec")
require("spec.pass1_security_and_correctness_spec")
require("spec.pass2_state_economy_and_performance_spec")
require("spec.pass3_hardening_spec")
require("spec.pass_a_graphics_fixes_spec")
require("spec.pass_b_generated_assets_spec")
require("spec.pass_c1_terrain_renderer_spec")
require("spec.pass_c2_transitions_water_spec")
require("spec.pass_c3_season_biome_atmosphere_spec")
require("spec.pass_c9_terrain_revamp_spec")
require("spec.dual_grid_phase1_spec")
require("spec.dual_grid_phase2_spec")
require("spec.dual_grid_phase3_spec")
require("spec.dual_grid_phase4_spec")
require("spec.dual_grid_phase5_spec")
require("spec.dual_grid_phase6_spec")
require("spec.entity_mixins_spec")
require("spec.save_manager_spec")
require("spec.path_controller_spec")
require("spec.unit_lifecycle_spec")
require("spec.keybind_manager_spec")
require("spec.terrain_bake_spec")
require("spec.game_context_spec")
require("spec.cor09_edge_cases_spec")
require("spec.cor08_controllers_spec")
require("spec.arc04_schema_deserialize_spec")
require("spec.prf01_combat_spatial_spec")
require("spec.bitser_security_spec")
require("spec.terrain_pipeline_spec")
require("spec.prf02_prf03_arc05_spec")
require("spec.arc03_prf05_sec03_sec07_spec")
require("spec.cor05_cor10_prf04_sec05_spec")
require("spec.remaining_issues_spec")
require("spec.phase0_tactical_fixes_spec")
require("spec.ws6_combat_missions_audio_spec")
require("spec.polish_pass_1_spec")
require("spec.polish_pass_2_spec")
require("spec.polish_pass_3_spec")
require("spec.polish_pass_4_spec")
require("spec.polish_pass_5_spec")
require("spec.polish_pass_6_spec")
require("spec.polish_pass_7_spec")
require("spec.polish_pass_8_spec")
require("spec.polish_pass_9_spec")
require("spec.polish_pass_10_spec")
require("spec.ws1_single_source_economy_spec")
require("spec.ws2_terrain_atmosphere_spec")
require("spec.ws4_lifecycle_persistence_spec")
require("spec.ws5_core_loop_pathing_spec")
require("spec.ws3_ui_input_router_spec")
require("spec.quaternius_atlas_bridge_spec")
require("spec.quaternius_environment_spec")
require("spec.quaternius_village_spec")
require("spec.quaternius_economy_spec")
require("spec.military_wave_telegraph_spec")
require("spec.military_mission_telemetry_spec")
require("spec.siege_hud_overlay_spec")
require("spec.military_campaign_missions_spec")
require("spec.campaign_tabs_ui_spec")
require("spec.freebuild_raiders_spec")
require("spec.battle_summary_flow_spec")
require("spec.economy_phase1_gating_gatherers_spec")
require("spec.economy_phase2_sync_localization_spec")
require("spec.economy_phase3_market_ledger_ui_spec")
require("spec.economy_phase4_building_panels_spec")
require("spec.economy_phase5_granary_tiers_e2e_spec")
require("spec.fortifications_phase1_pathing_spec")
require("spec.fortifications_phase2_combat_oil_spec")
require("spec.fortifications_phase3_gatehouse_spec")
require("spec.fortifications_phase4_wall_scaling_spec")
require("spec.fortifications_phase5_digger_spec")
require("spec.fortifications_phase6_siege_e2e_spec")
require("spec.code_review_top10_spec")
require("spec.ecs_kernel_parity_spec")
-- =======================================================================--
describe("addObjectAt", function()
    setup(function()
        _G.state = State:new()
        object = _G.state.object
    end)
    teardown(function()
        _G.state:destroy()
    end)
    it("creates a table at the index, if it doesn't exist already", function()
        object[1][1][1][1] = nil
        addObjectAt(1, 1, 1, 1, obj)
        assert.is_true(type(object[1][1][1][1]) == "table")
        assert.is_true(object[1][1][1][1][1] == obj)
    end)
    it("returns the added object", function()
        object[1][1][1][1] = nil
        assert.is_true(obj == addObjectAt(1, 1, 1, 1, obj))
    end)
end)
-- =======================================================================--
describe("removeObjectAt", function()
    setup(function()
        _G.state = State:new()
        object = _G.state.object
    end)
    teardown(function()
        _G.state:destroy()
    end)
    describe("removes the object at the index if object_to_remove is not specified", function()
        it("leaves an empty table at the index if there are no more objects", function()
            object[1][1][1][1] = nil
            addObjectAt(1, 1, 1, 1, obj)
            assert.is_true(object[1][1][1][1][1] == obj)
            _G.removeObjectAt(1, 1, 1, 1, obj)
            assert.is_true(object[1][1][1][1][1] == nil)
        end)
    end)
    describe(
        "removes every object at the index if object_to_remove is specified and calls destroy() method for each of them",
        function()
            it("leaves an empty table at the index", function()
                object[1][1][1][1] = nil
                addObjectAt(1, 1, 1, 1, obj)
                addObjectAt(1, 1, 1, 1, {
                    data2 = 3,
                    destroy = function()
                    end
                })
                _G.removeObjectAt(1, 1, 1, 1)
                assert.is_true(object[1][1][1][1][1] == nil)
            end)
        end)
end)
-- =======================================================================--
describe("isObjectAt", function()
    setup(function()
        _G.state = State:new()
        object = _G.state.object
    end)
    teardown(function()
        _G.state:destroy()
    end)
    it("returns the compared object if it is in this object index", function()
        object[1][1][1][1] = nil
        local obj1 = {
            data = 2
        }
        local obj2 = {
            data = 3
        }
        addObjectAt(1, 1, 1, 1, obj1)
        addObjectAt(1, 1, 1, 1, obj2)
        assert.is_true(obj1 == _G.isObjectAt(1, 1, 1, 1, obj1))
    end)
    it("returns false if the object is not in this object index", function()
        object[1][1][1][1] = nil
        local obj1 = {
            data = 2
        }
        local obj2 = {
            data = 3
        }
        local obj3 = {
            data = 4
        }
        addObjectAt(1, 1, 1, 1, obj1)
        addObjectAt(1, 1, 1, 1, obj2)
        assert.is_true(_G.isObjectAt(1, 1, 1, 1, obj3) == false)
    end)
end)
-- =======================================================================--
describe("objectFromTypeAt", function()
    setup(function()
        _G.state = State:new()
        object = _G.state.object
    end)
    teardown(function()
        _G.state:destroy()
    end)
    it("returns an object of the same type if it's in the object index", function()
        object[1][1][1][1] = nil
        local obj1 = {
            data = 2,
            class = {
                name = "worker"
            }
        }
        local obj2 = {
            data = 2,
            class = {
                name = "soldier"
            }
        }
        addObjectAt(1, 1, 1, 1, obj2)
        addObjectAt(1, 1, 1, 1, obj1)
        assert.is_true(obj1 == _G.objectFromTypeAt(1, 1, 1, 1, "worker"))
    end)
    it("returns false if an object from the type is not in this object index", function()
        object[1][1][1][1] = nil
        local obj1 = {
            data = 2,
            class = {
                name = "worker"
            }
        }
        local obj2 = {
            data = 2,
            class = {
                name = "soldier"
            }
        }
        addObjectAt(1, 1, 1, 1, obj2)
        addObjectAt(1, 1, 1, 1, obj1)
        assert.is_true(_G.objectFromTypeAt(1, 1, 1, 1, "animal") == false)
    end)
end)
-- =======================================================================--
describe("objectAt", function()
    setup(function()
        _G.state = State:new()
        object = _G.state.object
    end)
    teardown(function()
        _G.state:destroy()
    end)
    it("returns true if there are objects in this object index", function()
        object[1][1][1][1] = nil
        local obj1 = {
            data = 2,
            class = {
                name = "worker"
            }
        }
        local obj2 = {
            data = 2,
            class = {
                name = "soldier"
            }
        }
        addObjectAt(1, 1, 1, 1, obj2)
        addObjectAt(1, 1, 1, 1, obj1)
        assert.is_true(_G.objectAt(1, 1, 1, 1) == true)
    end)
    it("returns false if there are NO objects in this object index", function()
        object[1][1][1][1] = nil
        assert.is_true(_G.objectAt(1, 1, 1, 1) == false)
        object[1][1][1][1] = {}
        assert.is_true(_G.objectAt(1, 1, 1, 1) == false)
    end)
end)
-- =======================================================================--
