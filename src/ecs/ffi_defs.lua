-- Canonical LuaJIT FFI C-struct definitions and capacity budget for the pure ECS engine.
-- Idempotent across repeated require() calls and performs zero _G mutations.

local ffi = require("ffi")
local bit = require("bit")

local band = bit.band
local bor = bit.bor
local lshift = bit.lshift
local rshift = bit.rshift

local FfiDefs = {}

-- Generational Entity ID layout (uint32_t):
--   bits  0..16 (17 bits): slot index (0 .. 131,071)
--   bits 17..31 (15 bits): generation (1 .. 32,767; 0 reserved for NULL_EID = 0)
FfiDefs.MAX_ENTITIES = 131072
FfiDefs.SLOT_MASK = 0x1FFFF
FfiDefs.GEN_SHIFT = 17
FfiDefs.GEN_MASK = 0x7FFF
FfiDefs.NULL_EID = 0

-- gen_flags[slot] layout (uint32_t):
--   bits  0..14: generation (1 .. 32,767)
--   bit      15: ALIVE flag
--   bits 16..31: archetype / reserved flags
FfiDefs.ALIVE_FLAG = 0x8000

-- World & Chunk continuum constants (max 1024 x 1024 tiles = 32 x 32 chunks of 32 x 32 tiles)
FfiDefs.CHUNK_SIZE = 32
FfiDefs.CHUNK_SHIFT = 5
FfiDefs.CHUNK_MASK = 31
FfiDefs.CHUNK_TILES = 1024
FfiDefs.MAX_CHUNKS_SIDE = 32
FfiDefs.MAX_CHUNKS = 1024
FfiDefs.MAX_WORLD_SIDE = 1024
FfiDefs.MAX_WORLD_TILES = 1048576

-- Fixed-point tile coordinate scale (1/1024 tile precision)
FfiDefs.FX_ONE = 1024
FfiDefs.FX_SHIFT = 10

-- Economy & StoragePad fixed slot budget
FfiDefs.STORAGE_PAD_MAX_SLOTS = 64
FfiDefs.FIEF_MAX_STOCK_SLOTS = 16
FfiDefs.LEVY_MAX_REQ_SLOTS = 4

-- Storage withdrawal selection policies
FfiDefs.STORAGE_POLICY_HIGHEST_SPOILAGE = 1
FfiDefs.STORAGE_POLICY_LOWEST_VALUE = 2
FfiDefs.STORAGE_POLICY_HIGHEST_MORALE = 3
FfiDefs.STORAGE_POLICY_NEAREST_PAD = 4

-- NavSurface access_flags bitmask
FfiDefs.ACCESS_WALKABLE = 0x01
FfiDefs.ACCESS_CLIMB_BRIDGE = 0x02
FfiDefs.ACCESS_AUTO_GATE_PLAYER = 0x04
FfiDefs.ACCESS_AUTO_GATE_ENEMY = 0x08
FfiDefs.ACCESS_OVERPASS = 0x10
FfiDefs.ACCESS_MOAT = 0x20
FfiDefs.ACCESS_WATER = 0x40
FfiDefs.ACCESS_BLOCKED_TEMP = 0x80

-- Workshop & Job authoritative bitflags
FfiDefs.WORKSHOP_FLAG_FALLOW = 0x01
FfiDefs.WORKSHOP_FLAG_WORKING = 0x02
FfiDefs.WORKSHOP_FLAG_HAS_DEPOSIT = 0x04
FfiDefs.WORKSHOP_FLAG_INPUT_RESERVED = 0x08
FfiDefs.WORKSHOP_FLAG_OX_REQUESTED = 0x10

FfiDefs.JOB_FLAG_ILL = 0x01
FfiDefs.JOB_FLAG_CARRY_INPUT = 0x02
FfiDefs.JOB_FLAG_CARRY_OUTPUT = 0x04
FfiDefs.JOB_FLAG_PRESERVE = 0x08
FfiDefs.JOB_FLAG_DEPOSIT_BOUND = 0x10
FfiDefs.JOB_FLAG_HAS_LADDER = 0x20

-- Fortification, WallAttachment, Combat & Projectile authoritative bitflags
FfiDefs.FORT_FLAG_CLIMB_BRIDGE = 0x01
FfiDefs.FORT_FLAG_NON_BLOCKING = 0x02
FfiDefs.FORT_FLAG_CAPTURED = 0x04
FfiDefs.FORT_FLAG_CONTESTED = 0x08
FfiDefs.FORT_FLAG_IGNITED = 0x10
FfiDefs.FORT_FLAG_SPRUNG = 0x20
FfiDefs.FORT_FLAG_BURNED = 0x40

FfiDefs.ATTACH_FLAG_PUSHING = 0x01
FfiDefs.ATTACH_FLAG_CREWED = 0x02

FfiDefs.COMBAT_FLAG_RANGED = 0x01
FfiDefs.COMBAT_FLAG_SIEGE = 0x02
FfiDefs.COMBAT_FLAG_CREWED = 0x04
FfiDefs.COMBAT_FLAG_HOLD_POSITION = 0x08
FfiDefs.COMBAT_FLAG_ATTACK_MOVE = 0x10
FfiDefs.COMBAT_FLAG_SHIELD_COVER = 0x20
FfiDefs.COMBAT_FLAG_FIRE_ARROWS = 0x40
FfiDefs.COMBAT_FLAG_DOCKED = 0x80

FfiDefs.PROJ_FLAG_FIRE = 0x01
FfiDefs.PROJ_FLAG_HIGH_ARC = 0x02

-- SK_Fortification.inner_dir encoding (courtyard-facing flank end; 0 = unset default "min")
FfiDefs.INNER_DIR_EAST_MIN = 2  -- passage along X, courtyard at lx == 0
FfiDefs.INNER_DIR_EAST_MAX = 6  -- passage along X, courtyard at lx == w - 1
FfiDefs.INNER_DIR_SOUTH_MIN = 4 -- passage along Y, courtyard at ly == 0
FfiDefs.INNER_DIR_SOUTH_MAX = 8 -- passage along Y, courtyard at ly == h - 1

-- Canonical default pool capacities
FfiDefs.CAPACITIES = {
    TerrainChunk = 1024,
    Position = 131072,
    Footprint = 32768,
    Visual = 131072,
    Health = 65536,
    Flora = 65536,
    Deposit = 32768,
    Motion = 16384,
    StoragePad = 1024,
    Workshop = 2048,
    Job = 16384,
    Combat = 16384,
    Fortification = 16384,
    WallAttachment = 4096,
    Projectile = 4096,
    Structure = 32768,
    Unit = 16384,
    KingdomState = 16,
    FiefState = 16,
    LevyState = 32,
    PathPoolWaypoints = 262144,
}

-- Canonical C-struct declarations (idempotent check via ffi.typeof without touching _G)
local alreadyDefined = pcall(ffi.typeof, "SK_Position")
if not alreadyDefined then
    ffi.cdef[[
        typedef struct {
            uint16_t cx;
            uint16_t cy;
            uint16_t dirty_flags;
            uint16_t pad;
            int16_t elev[1024];
            uint8_t biome[1024];
            uint8_t slope[1024];
            uint8_t moisture[1024];
            uint8_t flags[1024];
        } SK_TerrainChunk;

        typedef struct {
            int32_t fx;
            int32_t fy;
            uint16_t gx;
            uint16_t gy;
            int16_t elev_px;
            uint8_t layer;
            uint8_t dir;
            uint32_t next_in_tile;
        } SK_Position;

        typedef struct {
            uint8_t w;
            uint8_t h;
            uint8_t kind;
            uint8_t material;
        } SK_Footprint;

        typedef struct {
            uint16_t quad_id;
            uint16_t anim_id;
            uint16_t frame;
            uint16_t timer_ticks;
            uint8_t palette;
            uint8_t flags;
        } SK_Visual;

        typedef struct {
            int32_t hp;
            int32_t max_hp;
            uint16_t armor;
            uint8_t faction;
            uint8_t damage_state;
        } SK_Health;

        typedef struct {
            uint16_t amount;
            uint8_t species;
            uint8_t stage;
            uint32_t reserved_by;
        } SK_Flora;

        typedef struct {
            uint16_t amount;
            uint8_t kind;
            uint8_t stage;
            uint32_t reserved_by;
        } SK_Deposit;

        typedef struct {
            int32_t prev_fx;
            int32_t prev_fy;
            uint32_t path_handle;
            uint16_t path_len;
            uint16_t path_idx;
            uint16_t speed_fx;
            uint8_t state;
            uint8_t flags;
            uint16_t goal_gx;
            uint16_t goal_gy;
        } SK_Motion;

        typedef struct {
            uint16_t gx;
            uint16_t gy;
            uint8_t layer;
            uint8_t pad;
        } SK_Waypoint;

        typedef struct {
            uint16_t variant_id;
            uint16_t qty;
        } SK_StorageSlot;

        typedef struct {
            SK_StorageSlot slots[64];
            uint16_t spoil_bp[64];
            uint8_t pad_kind;
            uint8_t slot_cap;
            uint16_t flags;
        } SK_StoragePad;

        typedef struct {
            int32_t gold;
            int32_t popularity_fp;
            int32_t tax_gold_earned;
            int32_t trade_gold_earned;
            int32_t total_gold_spent;
            uint32_t year;
            uint32_t day_ticks;
            uint32_t tax_ticks;
            uint32_t ration_ticks;
            uint32_t immigration_ticks;
            uint32_t ale_ticks;
            uint32_t spoilage_ticks;
            uint32_t pop_ticks;
            uint32_t levy_ticks;
            uint32_t rng_state;
            uint32_t spoilage_lost_total;
            uint32_t trade_volume_total;
            uint16_t faction;
            uint16_t housing_cap;
            uint16_t productivity_pct;
            uint16_t levy_counter;
            int16_t royal_favor;
            uint8_t month;
            uint8_t season_id;
            uint8_t biome_id;
            uint8_t weather_shock_id;
            uint8_t tax_level_id;
            uint8_t ration_commoners_id;
            uint8_t ration_garrison_id;
            uint8_t ration_elite_id;
            int8_t fear_factor;
            int8_t tax_mood;
            int8_t ration_mood;
            int8_t ale_mood;
            int8_t religion_mood;
            int8_t overcrowding_mood;
            uint8_t diversity_bonus;
            uint8_t blessed_pct;
            uint8_t ale_coverage_pct;
            uint8_t food_variety_count;
            uint8_t flags;
            uint8_t pad;
        } SK_KingdomState;

        typedef struct {
            uint16_t fief_idx;
            uint16_t faction;
            int32_t price_mod_bp;
            int32_t reputation;
            uint16_t stock_variant_id[16];
            uint16_t stock_qty[16];
            uint32_t cooldown_ticks;
            uint8_t flags;
            uint8_t pad[3];
        } SK_FiefState;

        typedef struct {
            uint32_t id;
            uint32_t deadline_tick;
            uint32_t issued_tick;
            uint16_t faction;
            uint16_t reward_gold;
            uint16_t penalty_favor;
            uint16_t req_variant_id[4];
            uint16_t req_qty[4];
            uint16_t req_delivered[4];
            uint8_t req_count;
            uint8_t status;
            uint8_t levy_kind;
            uint8_t pad;
        } SK_LevyState;

        typedef struct {
            uint16_t prefab_id;
            uint16_t recipe_id;
            uint32_t timer_ticks;
            uint32_t duration_ticks;
            uint32_t worker_eid;
            uint16_t staged_qty;
            uint16_t reserved_variant_id;
            uint16_t reserved_qty;
            uint8_t active_mode;
            uint8_t sleeping;
            uint8_t stage;
            uint8_t worker_cap;
            uint8_t fertility_pct;
            uint8_t repeat_count;
            uint8_t last_family_id;
            uint8_t flags;
            uint16_t pad;
        } SK_Workshop;

        typedef struct {
            uint8_t role;
            uint8_t stage;
            uint8_t carry_qty;
            uint8_t flags;
            uint16_t carry_variant_id;
            uint16_t ill_ticks;
            uint32_t workplace_eid;
            uint32_t target_eid;
            uint32_t timer_ticks;
        } SK_Job;

        typedef struct {
            uint16_t melee_dmg;
            uint16_t ranged_dmg;
            uint16_t range_fx;
            uint16_t aggro_fx;
            uint16_t cooldown_ticks;
            uint16_t timer_ticks;
            uint16_t unreachable_ticks;
            uint8_t stance;
            uint8_t unit_type_id;
            uint8_t flags;
            uint8_t pad;
            uint32_t target_eid;
            uint32_t unreachable_eid;
        } SK_Combat;

        typedef struct {
            uint16_t prefab_id;
            uint16_t walk_height;
            uint16_t entry_height;
            uint16_t overpass_height;
            uint8_t gate_mode;
            uint8_t gate_open;
            uint8_t inner_dir;
            uint8_t owner_faction;
            uint16_t capture_ticks;
            uint16_t cooldown_ticks;
            uint16_t charges;
            uint16_t flags;
            uint32_t linked_eid;
        } SK_Fortification;

        typedef struct {
            uint32_t host_eid;
            uint16_t kind;
            uint16_t charges;
            uint16_t timer_ticks;
            uint16_t push_ticks;
            uint8_t active;
            uint8_t flags;
            uint16_t host_gx;
            uint16_t host_gy;
        } SK_WallAttachment;

        typedef struct {
            int32_t fx;
            int32_t fy;
            int32_t fz;
            int32_t vfx;
            int32_t vfy;
            int32_t vfz;
            uint16_t dmg;
            uint16_t aoe_fx;
            uint16_t kind;
            uint16_t age_ticks;
            uint8_t faction;
            uint8_t layer;
            uint8_t flags;
            uint8_t pad;
            uint32_t owner_eid;
            uint32_t target_eid;
        } SK_Projectile;

        typedef struct {
            uint16_t prefab_id;
            uint8_t faction;
            uint8_t flags;
            uint32_t last_blessed_tick;
            uint32_t parent_eid;
            uint8_t variant_id;
            uint8_t sleeping;
            uint8_t tier;
            uint8_t pad;
        } SK_Structure;

        typedef struct {
            uint16_t unit_type_id;
            uint8_t faction;
            uint8_t palette;
            uint8_t flags;
            uint8_t mood;
            uint8_t mount_flags;
            uint8_t pad;
        } SK_Unit;

        typedef struct {
            uint8_t walkable0;
            uint8_t access_flags;
            uint16_t height0;
            uint16_t overpass_height1;
        } SK_NavCell;
    ]]
end

-- Canonical pool schema registry (ordered deterministically for binary save/load).
FfiDefs.POOL_SCHEMAS = {
    { name = "TerrainChunk", ctype = "SK_TerrainChunk", capacity = FfiDefs.CAPACITIES.TerrainChunk },
    { name = "Position", ctype = "SK_Position", capacity = FfiDefs.CAPACITIES.Position },
    { name = "Footprint", ctype = "SK_Footprint", capacity = FfiDefs.CAPACITIES.Footprint },
    { name = "Visual", ctype = "SK_Visual", capacity = FfiDefs.CAPACITIES.Visual },
    { name = "Health", ctype = "SK_Health", capacity = FfiDefs.CAPACITIES.Health },
    { name = "Flora", ctype = "SK_Flora", capacity = FfiDefs.CAPACITIES.Flora },
    { name = "Deposit", ctype = "SK_Deposit", capacity = FfiDefs.CAPACITIES.Deposit },
    { name = "Motion", ctype = "SK_Motion", capacity = FfiDefs.CAPACITIES.Motion },
    { name = "StoragePad", ctype = "SK_StoragePad", capacity = FfiDefs.CAPACITIES.StoragePad },
    { name = "Workshop", ctype = "SK_Workshop", capacity = FfiDefs.CAPACITIES.Workshop },
    { name = "Job", ctype = "SK_Job", capacity = FfiDefs.CAPACITIES.Job },
    { name = "Combat", ctype = "SK_Combat", capacity = FfiDefs.CAPACITIES.Combat },
    { name = "Fortification", ctype = "SK_Fortification", capacity = FfiDefs.CAPACITIES.Fortification },
    { name = "WallAttachment", ctype = "SK_WallAttachment", capacity = FfiDefs.CAPACITIES.WallAttachment },
    { name = "Projectile", ctype = "SK_Projectile", capacity = FfiDefs.CAPACITIES.Projectile },
    { name = "Structure", ctype = "SK_Structure", capacity = FfiDefs.CAPACITIES.Structure },
    { name = "Unit", ctype = "SK_Unit", capacity = FfiDefs.CAPACITIES.Unit },
    { name = "KingdomState", ctype = "SK_KingdomState", capacity = FfiDefs.CAPACITIES.KingdomState },
    { name = "FiefState", ctype = "SK_FiefState", capacity = FfiDefs.CAPACITIES.FiefState },
    { name = "LevyState", ctype = "SK_LevyState", capacity = FfiDefs.CAPACITIES.LevyState },
}

function FfiDefs.eidSlot(eid)
    return band(eid, FfiDefs.SLOT_MASK)
end

function FfiDefs.eidGen(eid)
    return band(rshift(eid, FfiDefs.GEN_SHIFT), FfiDefs.GEN_MASK)
end

function FfiDefs.packEid(slot, gen)
    return bor(band(slot, FfiDefs.SLOT_MASK), lshift(band(gen, FfiDefs.GEN_MASK), FfiDefs.GEN_SHIFT))
end

function FfiDefs.sizeof(ctype)
    return ffi.sizeof(ctype)
end

return FfiDefs
