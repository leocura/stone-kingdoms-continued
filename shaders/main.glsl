#pragma language glsl3
varying vec2 uvoff;
varying vec2 imgdim;
varying float imgshd;
varying float pallete;
varying vec2 v_worldPos;
varying vec2 v_footWorldGrid;
extern VolumeImage colortables;

// Phase 6 Pass C9 sprite grounding & global macro cloud uniforms
uniform float u_snowAmount;
uniform vec3 u_groundFootTint;
uniform float u_time;
uniform Image u_cloudTex;
uniform float u_hasCloud;
uniform vec2 u_chunkOrigin;

// Phase 6 Dual-Grid dynamic plateau shadow lightmap & unified z_iso depth uniforms
uniform Image u_shadowLightmap;
uniform int u_useShadowLightmap;
uniform vec2 u_mapSize;
uniform vec2 u_isoOrigin;
uniform vec2 u_tileSize;
uniform float u_billboardDepthBias;
uniform int u_alphaMode;

#ifdef VERTEX
attribute vec3 InstancePosition;
attribute vec2 UVOffset;
attribute vec2 ImageDim;
attribute float ImageShade;
attribute vec2 Scale;
attribute float Pallete;
varying vec2 imgscale;

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    uvoff = UVOffset;
    imgdim = ImageDim;
    imgshd = ImageShade;
    pallete = Pallete;
    imgscale = Scale;
    if (abs(imgscale.x) < 0.0001) {
        imgscale.x = 1.0;
    }
    if (abs(imgscale.y) < 0.0001) {
        imgscale.y = 1.0;
    }
    vertex_position.xy *= ImageDim;
    vertex_position.xy *= imgscale;
    vertex_position.xy += InstancePosition.xy;
    // Pass C9.1 Fix #1: Global world-space coordinates synced with terrain.glsl
    v_worldPos = vertex_position.xy + u_chunkOrigin;
    // Foot position in logic grid coordinates for dynamic plateau shadow lightmap tinting
    vec2 footLocal = InstancePosition.xy + vec2(ImageDim.x * abs(imgscale.x) * 0.5, ImageDim.y * abs(imgscale.y)) + u_chunkOrigin - u_isoOrigin;
    vec2 halfTile = max(vec2(1.0), u_tileSize * 0.5);
    float fu = footLocal.x / halfTile.x;
    float fv = footLocal.y / halfTile.y;
    v_footWorldGrid = vec2((fu + fv) * 0.5, (fv - fu) * 0.5);
    // Unified normalized isometric depth key z_iso for lequal depth buffering (small negative billboard bias)
    vertex_position.z = clamp(1.0 - InstancePosition.z - u_billboardDepthBias, 0.0, 1.0);
    return transform_projection * vertex_position;
}
#endif

#ifdef PIXEL

ivec2 redGreenToPosition(float redValue, float greenValue) {
    int redIndex = int(floor(redValue * 255.0));
    int x = (redIndex / 8) * 10;

    int greenIndex = int(floor(greenValue * 255.0));
    int y = (greenIndex / 8) * 10;

    return ivec2(x, y);
}

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    color.xyz *= imgshd;
    vec2 maxUv = max(uvoff, uvoff + imgdim - vec2(1.0));
    ivec2 textr = ivec2(clamp(floor(uvoff + imgdim * texture_coords), uvoff, maxUv));
    vec4 texcolor = texelFetch(tex, textr, 0);
    if (u_alphaMode == 1) {
        if (texcolor.a <= 0.0 || texcolor.a >= 1.0) {
            discard;
        }
        return texcolor * color;
    }
    if (texcolor.a < 1.0) {
        discard;
    }
    vec4 baseCol;
    if (pallete > 0.0) {
        vec2 ct = redGreenToPosition(texcolor.x, texcolor.y);
        if (ct.x == 0 && ct.y == 0) {
            return vec4(0.0, 0.0, 0.0, 0.0);
        }
        baseCol = texelFetch(colortables, ivec3(int(ct.x), int(ct.y), int(floor(pallete - 1.0))), 0) * color;
    } else {
        baseCol = texcolor * color;
    }

    // Subtle 2-4 px vertical foot tint on vertical sprites (> 22px tall) so trunks/tufts sit in snow/ground
    if (imgdim.y > 22.0) {
        float pxFromBottom = (1.0 - texture_coords.y) * max(1.0, imgdim.y);
        float footBlend = (1.0 - smoothstep(0.5, 4.0, pxFromBottom)) * (0.14 + 0.28 * clamp(u_snowAmount, 0.0, 1.0));
        vec3 footTint = (dot(u_groundFootTint, u_groundFootTint) > 0.01)
            ? u_groundFootTint
            : mix(vec3(0.42, 0.48, 0.34), vec3(0.86, 0.90, 0.95), clamp(u_snowAmount, 0.0, 1.0));
        baseCol.rgb = mix(baseCol.rgb, footTint * imgshd, footBlend);
    }

    // Phase 6: Dynamic foot-position tinting from 1-pass heightmap shadow raymarch lightmap
    if (u_useShadowLightmap != 0) {
        vec2 lmUv = clamp((v_footWorldGrid + vec2(0.5)) / max(vec2(1.0), u_mapSize), vec2(0.0), vec2(1.0));
        float footLight = Texel(u_shadowLightmap, lmUv).r;
        baseCol.rgb *= mix(vec3(0.84, 0.90, 1.02), vec3(1.0), footLight) * mix(0.62, 1.0, footLight);
    }

    // Global world-space macro cloud variation (+-8% value) synced with terrain.glsl
    if (u_hasCloud > 0.5) {
        vec2 cloudUv = fract(v_worldPos * 0.00055 + vec2(u_time * 0.0055, u_time * 0.0022));
        float cloudVal = Texel(u_cloudTex, cloudUv).r;
        baseCol.rgb *= mix(0.92, 1.08, cloudVal);
    }

    return baseCol;
}
#endif
