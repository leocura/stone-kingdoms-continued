local ffi = require("ffi")

local nodeFfi = {
    ACCESS_ALL = 0,
    ACCESS_AUTO_GATE_PLAYER = 1,
    ACCESS_CLIMB_BRIDGE = 2,
}

local hasNodeType = pcall(ffi.typeof, "struct node")
if not hasNodeType then
    ffi.cdef [[
        void *calloc(size_t nitems, size_t size);
        void free(void *ptr);
        typedef struct node node;

        struct node {
            short _x,_y,_h,_g,_f;
            unsigned char walkable;
            unsigned short walkingHeight;
            unsigned char accessFlags;
            unsigned char layer;
            bool _opened, _closed, init;
            node* _parent;
        };
    ]]
end

return nodeFfi
