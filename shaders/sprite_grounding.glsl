#pragma language glsl3

varying vec2 uvoff;
varying vec2 imgdim;
varying float pallete;
varying vec2 localUv;
varying float v_skipShadow;

uniform vec3 u_shadowTint;
uniform float u_shadowAlpha;
uniform vec2 u_sunSkew; // Projects down-left (opposite upper-right TerrainBake.SUN_SCREEN_DIR)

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

    vec2 scaled = vertex_position.xy * ImageDim * imgscale;
    float fullH = ImageDim.y * imgscale.y;

    // Pass C9.1 Fix #4: Skip flat floor decals (<= 22 px tall: Iron, Stone, roads, farm plots)
    if (fullH <= 22.0) {
        v_skipShadow = 1.0;
        return vec4(2.0, 2.0, 2.0, 1.0);
    }
    v_skipShadow = 0.0;

    // Height above sprite foot (clamped so tall keeps cast grounded, believable shadows)
    float heightAboveFoot = min(fullH - scaled.y, 96.0);

    // Project shadow down-left (+Y is down on screen, -X is left) away from upper-right sun
    vec2 shadowPos;
    shadowPos.x = scaled.x - heightAboveFoot * u_sunSkew.x;
    shadowPos.y = fullH + heightAboveFoot * u_sunSkew.y - (fullH - scaled.y) * 0.18;

    vertex_position.xy = shadowPos + InstancePosition.xy;
    vertex_position.z = 1.0 - max(0.0, InstancePosition.z - 0.00002);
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
    if (pallete > 0.0 && texcolor.r < 0.01 && texcolor.g < 0.01) {
        discard;
    }
    // Soft contact AO intensification near sprite base + gentle fade toward shadow tip
    float footBoost = mix(0.58, 1.25, smoothstep(0.15, 0.98, localUv.y));
    float alpha = clamp(u_shadowAlpha * footBoost, 0.0, 0.38);
    return vec4(u_shadowTint * 0.34, alpha) * color;
}
#endif
