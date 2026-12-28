allow_defined = true
max_line_length = 200
ignore = {"212/self"}
globals = {
    "love",
    "prof",
    "objectAtlas",
    "newAutotable",
    "_G",
    math = { fields = { "round" } },
}

-- Enforce strict global definitions (disallow accidental bare globals) on modern & hardened paths
local strict_paths = {
    "main.lua",
    "conf.lua",
    "config_file.lua",
    "misc.lua",
    "objects/Economy/",
    "objects/Mixins/",
    "objects/Combat/",
    "objects/Controllers/",
    "terrain/",
    "shaders/",
    "states/ui/settings/",
    "states/ui/ledger/",
    "src/",
    "spec/ecs_kernel_parity_spec.lua",
    "spec/phase0_tactical_fixes_spec.lua",
    "spec/ws1_single_source_economy_spec.lua",
    "spec/ws2_terrain_atmosphere_spec.lua",
    "spec/ws3_ui_input_router_spec.lua",
    "spec/ws4_lifecycle_persistence_spec.lua",
    "spec/ws5_core_loop_pathing_spec.lua",
    "spec/ws6_combat_missions_audio_spec.lua",
    "spec/polish_pass_1_spec.lua",
    "spec/polish_pass_2_spec.lua",
    "spec/polish_pass_3_spec.lua",
    "spec/polish_pass_4_spec.lua",
    "spec/polish_pass_5_spec.lua",
    "spec/polish_pass_6_spec.lua",
    "spec/polish_pass_7_spec.lua",
    "spec/polish_pass_8_spec.lua",
    "spec/polish_pass_9_spec.lua",
    "spec/polish_pass_10_spec.lua",
}

files = {}
for _, path in ipairs(strict_paths) do
    files[path] = { allow_defined = false }
end