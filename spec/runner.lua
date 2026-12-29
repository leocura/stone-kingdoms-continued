-- Headless Busted test runner invoked by `love . --test`.

local Runner = {}

local SPEC_MODULES = {
    "spec.ecs_kernel_spec",
    "spec.dual_grid_ecs_spec",
    "spec.mapgen_spatial_render_spec",
    "spec.save_v2_spec",
    "spec.nav_jps_kinematics_spec",
    "spec.ui_stack_and_construction_spec",
    "spec.storage_ledger_civic_spec",
}

function Runner.run()
    -- Strip LÖVE's "." and "--test" flags before busted's CLI parser inspects _G.arg.
    if type(_G.arg) == "table" then
        for i = #_G.arg, 1, -1 do
            local v = _G.arg[i]
            if v == "." or v == "--test" or v == "--debug" then
                table.remove(_G.arg, i)
            end
        end
    end

    require("busted.runner")({ standalone = false })

    for i = 1, #SPEC_MODULES do
        require(SPEC_MODULES[i])
    end

    return true
end

return Runner
