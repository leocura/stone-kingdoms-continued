#pragma language glsl3

varying vec2 uvoff;
varying vec2 imgdim;
varying float pallete;
varying vec2 localUv;

uniform vec3 u_shadowTint;
uniform float u_shadowAlpha;
uniform vec2 u_sunSkew; // Aligned to TerrainBake.SUN_DIR (shadow projects opposite to sun)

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
    // Height above sprite foot (y = fullH is the ground contact line)
    float heightAboveFoot = fullH - scaled.y;

    // Project shadow onto isometric ground plane skewed away from TerrainBake.SUN_DIR
    vec2 shadowPos;
    shadowPos.x = scaled.x - heightAboveFoot * u_sunSkew.x;
    shadowPos.y = fullH - heightAboveFoot * u_sunSkew.y;

    vertex_position.xy = shadowPos + InstancePosition.xy;
    // Slight negative Z bias so cast shadow sits just behind the sprite itself
    vertex_position.z = 1.0 - max(0.0, InstancePosition.z - 0.00002);
    return transform_projection * vertex_position;
}
#endif

#ifdef PIXEL
vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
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
    float footBoost = mix(0.62, 1.25, smoothstep(0.15, 0.98, localUv.y));
    float alpha = clamp(u_shadowAlpha * footBoost, 0.0, 0.42);
    return vec4(u_shadowTint * 0.32, alpha) * color;
}
#endif
