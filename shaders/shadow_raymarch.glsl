#pragma language glsl3

// Phase 6: 1-Pass Heightmap Shadow Raymarch (16-24 steps, < 0.2 ms target).
// Renders a world-space shadow lightmap (1.0 = full sun, u_shadowMinLight = deep plateau shadow)
// consumed by both shaders/dual_grid_terrain.glsl and legacy sprite shaders for foot-position tinting.

uniform Image u_controlMap;      // RGBA16, nearest (G = normalized elevation)
uniform vec2 u_mapSize;          // (mapW, mapH) in logic tiles
uniform vec2 u_lightmapSize;     // (canvasW, canvasH) in pixels
uniform float u_elevNormMin;     // TerrainConfig.ELEVATION_NORM_MIN
uniform float u_elevNormMax;     // TerrainConfig.ELEVATION_NORM_MAX
uniform vec3 u_sunDir;           // Normalized directional vector pointing TOWARD the sun
uniform int u_shadowSteps;       // 16..24 (default 20)
uniform float u_shadowMaxDist;   // Max march distance in logic tiles (default 14.0)
uniform float u_shadowSoftness;  // Soft penumbra scale (default 0.28)
uniform float u_shadowMinLight;  // Ambient floor in deep plateau shadow (default 0.42)

#ifdef PIXEL
float decodeElev(float normG)
{
    return mix(u_elevNormMin, u_elevNormMax, clamp(normG, 0.0, 1.0));
}

float sampleHeightBilinear(vec2 p)
{
    vec2 clamped = clamp(p, vec2(0.0), max(vec2(0.0), u_mapSize - vec2(1.0)));
    vec2 f = fract(clamped);
    ivec2 c0 = ivec2(floor(clamped));
    ivec2 maxC = ivec2(max(vec2(0.0), u_mapSize - vec2(1.0)));
    ivec2 c1 = min(c0 + ivec2(1, 1), maxC);

    float h00 = decodeElev(texelFetch(u_controlMap, ivec2(c0.x, c0.y), 0).g);
    float h10 = decodeElev(texelFetch(u_controlMap, ivec2(c1.x, c0.y), 0).g);
    float h01 = decodeElev(texelFetch(u_controlMap, ivec2(c0.x, c1.y), 0).g);
    float h11 = decodeElev(texelFetch(u_controlMap, ivec2(c1.x, c1.y), 0).g);

    return mix(mix(h00, h10, f.x), mix(h01, h11, f.x), f.y);
}

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    vec2 lmUv = screen_coords / max(vec2(1.0), u_lightmapSize);
    vec2 worldP = lmUv * u_mapSize - vec2(0.5);
    float startH = sampleHeightBilinear(worldP);

    vec3 sunN = normalize(u_sunDir);
    vec2 horizDir = sunN.xy;
    float horizLen = length(horizDir);
    if (horizLen < 1e-4 || sunN.z <= 0.01) {
        return vec4(1.0, 1.0, 1.0, 1.0);
    }

    vec2 stepDir = horizDir / horizLen;
    float slopePerTile = sunN.z / horizLen;

    int steps = clamp(u_shadowSteps, 16, 24);
    float stepDist = max(0.2, u_shadowMaxDist / float(steps));
    float softScale = max(0.02, u_shadowSoftness);
    float shadow = 1.0;

    for (int i = 1; i <= 24; ++i) {
        if (i > steps) break;
        float dist = float(i) * stepDist;
        vec2 sampleP = worldP + stepDir * dist;
        if (sampleP.x < 0.0 || sampleP.y < 0.0 || sampleP.x > u_mapSize.x || sampleP.y > u_mapSize.y) {
            break;
        }
        float rayH = startH + dist * slopePerTile;
        float occH = sampleHeightBilinear(sampleP);
        float diff = occH - rayH;
        if (diff > 0.02) {
            // Soft penumbra driven by occlusion depth relative to march distance
            float penumbra = clamp(1.0 - diff / (softScale * max(1.0, dist * 0.45)), 0.0, 1.0);
            shadow = min(shadow, penumbra);
            if (shadow <= 0.001) {
                shadow = 0.0;
                break;
            }
        }
    }

    float light = mix(clamp(u_shadowMinLight, 0.0, 1.0), 1.0, shadow);
    return vec4(light, light, light, 1.0);
}
#endif
