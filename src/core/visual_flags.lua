-- Shared uint8_t bitflags for SK_Visual.flags (decouples simulation/mapgen from renderer).

local VisualFlags = {
    QUATERNIUS  = 0x01, -- quad_id indexes Quads.quaterniusRegistry (else legacyRegistry)
    HIDDEN      = 0x02, -- skip rendering
    SWAY        = 0x04, -- flora wind sway hint (renderer-side only)
    DECAL       = 0x08, -- flat ground decal (skip cast shadow pass)
    FLIP_X      = 0x10, -- mirror sprite horizontally
    INTERIOR    = 0x20, -- cutaway/interior quad swap hint for structures
    MULTI_STRIP = 0x40, -- emit renderer-side 16px isometric strips for NxN Footprint
}

return VisualFlags
