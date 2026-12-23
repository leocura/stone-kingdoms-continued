#pragma language glsl3

varying vec2 uvoff;
varying vec2 imgdim;
varying float pallete;
varying vec2 localUv;
varying float v_skipShadow;
varying vec2 v_footWorldGrid;

uniform vec3 u_shadowTint;
uniform float u_shadowAlpha;
uniform vec2 u_sunSkew; // Projects down-left (opposite upper-right TerrainBake.SUN_SCREEN_DIR)

// Phase 6: Dynamic plateau shadow lightmap bound for foot-position tinting
uniform Image u_shadowLightmap;
uniform int u_useShadowLightmap;
uniform vec2 u_mapSize;
uniform vec2 u_chunkOrigin;
uniform vec2 u_isoOrigin;
uniform vec2 u_tileSize; // (32.0, 16.0)
uniform float u_shadowDepthBias;

#ifdef VERTEX
attribute vec3 InstancePosition;
attribute vec2 UVOffset;
attribute vec2 ImageDim;
attribute float ImageShade;
attribute vec2 Scale;
attribute float Pallete;

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    uvoff = UVOffset;
    imgdim = ImageDim;
    pallete = Pallete;
    localUv = vertex_position.xy;

    vec2 imgscale = Scale;
    if (abs(imgscale.x) < 0.0001) imgscale.x = 1.0;
    if (abs(imgscale.y) < 0.0001) imgscale.y = 1.0;

    vec2 absScale = abs(imgscale);
    vec2 scaled = vertex_position.xy * ImageDim * absScale;
    float fullH = ImageDim.y * absScale.y;

    // Pass C9.1 Fix #4: Skip flat floor decals (<= 22 px tall: Iron, Stone, roads, farm plots)
    if (fullH <= 22.0) {
        v_skipShadow = 1.0;
        v_footWorldGrid = vec2(0.0);
        return vec4(2.0, 2.0, 2.0, 1.0);
    }
    v_skipShadow = 0.0;

    // Foot position in local isometric grid space for dynamic lightmap sampling
    vec2 footLocal = InstancePosition.xy + vec2(ImageDim.x * absScale.x * 0.5, fullH) + u_chunkOrigin - u_isoOrigin;
    vec2 halfTile = max(vec2(1.0), u_tileSize * 0.5);
    float u = footLocal.x / halfTile.x;
    float v = footLocal.y / halfTile.y;
    v_footWorldGrid = vec2((u + v) * 0.5, (v - u) * 0.5);

    // Height above sprite foot (clamped so tall keeps cast grounded, believable shadows)
    float heightAboveFoot = min(fullH - scaled.y, 96.0);

    // Project shadow down-left (+Y is down on screen, -X is left) away from upper-right sun
    vec2 shadowPos;
    shadowPos.x = scaled.x - heightAboveFoot * u_sunSkew.x;
    shadowPos.y = fullH + heightAboveFoot * u_sunSkew.y - (fullH - scaled.y) * 0.18;

    vertex_position.xy = shadowPos + InstancePosition.xy;
    // Convert ascending InstancePosition.z to unified lequal depth key z_iso (0=front, 1=back)
    vertex_position.z = clamp(1.0 - max(0.0, InstancePosition.z) + u_shadowDepthBias, 0.0, 1.0);
    return transform_projection * vertex_position;
}
#endif

#ifdef PIXEL
vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    if (v_skipShadow > 0.5) {
        discard;
    }
    vec2 maxUv = max(uvoff, uvoff + imgdim - vec2(1.0));
    ivec2 textr = ivec2(clamp(floor(uvoff + imgdim * texture_coords), uvoff, maxUv));
    vec4 texcolor = texelFetch(tex, textr, 0);
    if (texcolor.a < 0.5) {
        discard;
    }
    if (pallete > 0.0 && texcolor.r < (8.0 / 255.0) && texcolor.g < (8.0 / 255.0)) {
        discard;
    }
    // Soft contact AO intensification near sprite base + gentle fade toward shadow tip
    float footBoost = mix(0.58, 1.25, smoothstep(0.15, 0.98, localUv.y));
    float alpha = clamp(u_shadowAlpha * footBoost, 0.0, 0.38);

    // Sample plateau shadow lightmap at sprite foot position so cast shadows
    // attenuate cleanly inside terrain shadows (prevents double-darkening)
    vec3 tint = u_shadowTint * 0.34;
    if (u_useShadowLightmap != 0) {
        vec2 lmUv = clamp((v_footWorldGrid + vec2(0.5)) / max(vec2(1.0), u_mapSize), vec2(0.0), vec2(1.0));
        float footLight = Texel(u_shadowLightmap, lmUv).r;
        alpha *= mix(0.32, 1.0, smoothstep(0.42, 0.95, footLight));
        tint *= mix(0.82, 1.0, footLight);
    }

    return vec4(tint, alpha) * color;
}
#endif
