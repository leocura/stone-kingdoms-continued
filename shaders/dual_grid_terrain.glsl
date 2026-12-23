#pragma language glsl3

// Dual-Grid + RG16 SDF Mask Atlas + Height-Based Multi-Biome Blending
// + Stochastic Hex-Tiling Anti-Repetition + 2.5D SDF Terracing & Ramps
// + SDF Depth-Based Water, Unified z_iso Depth & Shadow Lightmap (Phases 3-6)
//
// - O(1) Dual-Grid fragment lookup: c = floor(p - 0.5), f = fract(p - 0.5)
// - Bit order (frozen contract): TL = 1, TR = 2, BL = 4, BR = 8
// - RG16 atlas: Channel R = organic curved SDF, Channel G = crisp 45/90 beveled SDF
// - 2-octave world-space domain warping (organic ~0.14, architectural ~0.02)
// - Priority-ordered cumulative multi-biome blending with height-modulated smoothstep
//   weights, fwidth-based AA, and top-2 biome pruning (skip weights < 0.01)
// - Hex-tiling with deterministic vertex hashing, isotropic rotation LUT,
//   continuous pre-offset derivatives via textureGrad, height-weighted barycentric
//   blending, and subtle macro-color overlay (+/-6% across ~18 tiles)
// - 2.5D SDF contour terracing: H(x,y) = H_base + sum_k smoothstep(0.5-w, 0.5+w, d_k)*dH_k
//   with synchronized w = mix(u_wCliff, u_wRamp, rAvg), screen-Y displacement via isometric
//   column march, stratified procedural cliffs (|grad H| > u_tauWalk), overhang lip,
//   base AO, and smooth SDF slopes shaded by N dot L_sun.

varying vec2 v_worldGrid;
varying vec2 v_chunkElevBounds;

uniform Image u_controlMap;       // RGBA16, nearest (R=biome/255, G=elev, B=slopeR, A=flags/255)
uniform Image u_sdfAtlas;         // RG16 512x512 (4x4 slots, 128x128 each, 2px gutter)
uniform ArrayImage u_terrainArray;// 256x256x8 RGBA8 mipmapped (RGB=albedo, A=height proxy)
uniform vec2 u_mapSize;           // (mapW, mapH) in logic tiles
uniform int u_useArrayTex;        // 1 = sample ArrayImage, 0 = debug biome colors
uniform int u_debugView;          // 0=terrain, 1=SDF R, 2=SDF G, 3=grid, 4=height, 5=hex, 6=macro, 7=normal, 8=passability
uniform float u_warpAmpOrganic;   // default 0.14
uniform float u_warpAmpArch;      // default 0.02
uniform float u_blendSoftness;    // default 0.08
uniform float u_heightContrast;   // default 0.45
uniform float u_uvScale;          // default 0.25 (1 texture repeat per 4 logic tiles)
uniform int u_enableHexTiling;    // 1 = stochastic hex-tiling, 0 = standard tiling
uniform float u_hexScale;         // default 1.15 (hex lattice frequency in UV space)
uniform float u_macroStrength;    // default 0.06 (+/-6% macro variation)
uniform float u_macroPeriodTiles; // default 18.0 (15-20 logic tiles)
uniform float u_allowRotation[8]; // 1.0 = isotropic rotation ok, 0.0 = directional (cobble/courtyard)

// Phase 5 synchronized elevation, slope-band, and cliff shading uniforms
uniform int u_enableTerracing;    // 1 = 2.5D raymarched terracing & cliffs, 0 = flat
uniform float u_minElevation;     // grid minimum elevation in SDF tier units
uniform float u_maxElevation;     // grid maximum elevation in SDF tier units
uniform float u_elevNormMin;      // default -32.0
uniform float u_elevNormMax;      // default 96.0
uniform float u_wCliff;           // default 0.06 (TerrainConfig.W_CLIFF)
uniform float u_wRamp;            // default 0.50 (TerrainConfig.W_RAMP)
uniform float u_tauFlat;          // default 0.12 (TerrainConfig.TAU_FLAT)
uniform float u_tauWalk;          // default 0.65 (TerrainConfig.TAU_WALK)
uniform float u_cliffLipHeight;   // default 0.22 (TerrainConfig.CLIFF_LIP_HEIGHT)
uniform float u_cliffAoHeight;    // default 0.38 (TerrainConfig.CLIFF_AO_HEIGHT)
uniform vec3 u_sunDir;            // normalized directional sun vector

// Phase 6: SDF depth-based water, unified lequal depth key & shadow lightmap
uniform int u_enableWater;         // 1 = flat SDF water plane at u_waterHeight
uniform float u_waterHeight;       // H_water in SDF tier units (default -0.25)
uniform float u_time;              // elapsed seconds for animated SDF foam contours
uniform vec3 u_waterShallowColor;  // turquoise shoreline color
uniform vec3 u_waterDeepColor;     // deep trough color
uniform vec3 u_waterFoamColor;     // animated shoreline foam contour color
uniform float u_waterFoamWidth;    // depth range over which SDF foam contours form
uniform float u_waterAbsorption;   // Beer-Lambert optical absorption coefficient
uniform int u_enableDepthWrite;    // 1 = write unified z_iso to gl_FragDepth (lequal)
uniform float u_isoDepthElevWeight;// default 0.25
uniform Image u_shadowLightmap;    // 1-pass heightmap shadow raymarch output (r/rgb = light factor)
uniform int u_useShadowLightmap;   // 1 = multiply lit terrain by sampled plateau shadows

// WS-2: Seasonal & biome atmosphere uniforms
uniform vec3 u_biomeTint;
uniform float u_saturation;
uniform vec3 u_seasonTint;
uniform float u_snowAmount;
uniform float u_droughtAmount;
uniform vec3 u_shadowTint;

#ifdef VERTEX
attribute vec2 VertexElevBounds;
vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    v_worldGrid = VertexTexCoord.xy;
    v_chunkElevBounds = VertexElevBounds;
    return transform_projection * vertex_position;
}
#endif

#ifdef PIXEL
const float ATLAS_SIZE = 512.0;
const float SLOT_SIZE = 128.0;
const float GUTTER = 2.0;
const float INNER_SIZE = 124.0;
const float SDF_GRAD_EPS = 1.0 / INNER_SIZE;
const float TAU = 6.28318530718;

float decodeElevation(float normG)
{
    return mix(u_elevNormMin, u_elevNormMax, clamp(normG, 0.0, 1.0));
}

float computeSlopeBandWidth(float rAvg)
{
    return mix(u_wCliff, u_wRamp, clamp(rAvg, 0.0, 1.0));
}

float smoothstepDeriv(float edge0, float edge1, float x)
{
    float denom = edge1 - edge0;
    if (denom <= 1e-6) return 0.0;
    float t = (x - edge0) / denom;
    if (t <= 0.0 || t >= 1.0) return 0.0;
    return (6.0 * t * (1.0 - t)) / denom;
}

// Skew matrix mapping UV space to simplex triangular/hex lattice coordinates
const mat2 HEX_TO_SKEW = mat2(1.0, 0.0, -0.577350269, 1.154700538);

float hash21(vec2 p)
{
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vec2 hash22(ivec2 vi)
{
    vec2 p = vec2(float(vi.x), float(vi.y));
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i + vec2(0.0, 0.0));
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// 2-octave world-space domain warp noise mapped to [-1, +1]
float fbm2(vec2 p)
{
    float n = vnoise(p) * 0.65;
    n += vnoise(p * 2.13 + vec2(17.3, 9.2)) * 0.35;
    return n * 2.0 - 1.0;
}

vec4 fetchControl(ivec2 coord)
{
    ivec2 maxCoord = ivec2(max(vec2(0.0), u_mapSize - vec2(1.0)));
    ivec2 c = clamp(coord, ivec2(0), maxCoord);
    return texelFetch(u_controlMap, c, 0);
}

vec2 sampleSdfAtlas(int mask, vec2 f)
{
    int col = mask & 3;
    int row = mask >> 2;
    vec2 slotOrigin = vec2(float(col) * SLOT_SIZE, float(row) * SLOT_SIZE);
    vec2 uvPx = slotOrigin + vec2(GUTTER) + clamp(f, vec2(0.0), vec2(1.0)) * INNER_SIZE;
    return Texel(u_sdfAtlas, uvPx / ATLAS_SIZE).rg;
}

int insertSortedTier(float target, bool archFlag, inout float tiers[4], inout bool archs[4], int count)
{
    for (int i = 0; i < 4; ++i) {
        if (i >= count) break;
        if (abs(tiers[i] - target) < 1e-6) {
            archs[i] = archs[i] || archFlag;
            return count;
        }
        if (target < tiers[i]) {
            for (int j = 3; j > i; --j) {
                tiers[j] = tiers[j - 1];
                archs[j] = archs[j - 1];
            }
            tiers[i] = target;
            archs[i] = archFlag;
            return count + 1;
        }
    }
    if (count < 4) {
        tiers[count] = target;
        archs[count] = archFlag;
        return count + 1;
    }
    return count;
}

// Lightweight SDF contour height evaluator used during 2.5D raymarch steps.
float evalHeightOnly(vec2 p)
{
    if (p.x < -0.5 || p.y < -0.5 || p.x > u_mapSize.x + 0.5 || p.y > u_mapSize.y + 0.5) {
        return u_minElevation - 1.0;
    }
    vec2 cF = floor(p - vec2(0.5));
    vec2 f = fract(p - vec2(0.5));
    ivec2 c = ivec2(cF);

    vec4 tTL = fetchControl(c + ivec2(0, 0));
    vec4 tTR = fetchControl(c + ivec2(1, 0));
    vec4 tBL = fetchControl(c + ivec2(0, 1));
    vec4 tBR = fetchControl(c + ivec2(1, 1));

    float hTL = decodeElevation(tTL.g);
    float hTR = decodeElevation(tTR.g);
    float hBL = decodeElevation(tBL.g);
    float hBR = decodeElevation(tBR.g);

    if (hTL == hTR && hTL == hBL && hTL == hBR) {
        return hTL;
    }

    float rAvg = 0.25 * (tTL.b + tTR.b + tBL.b + tBR.b);
    float bandW = computeSlopeBandWidth(rAvg);
    float e0 = 0.5 - bandW;
    float e1 = 0.5 + bandW;
    float lin = clamp((rAvg - 0.5) * 2.0, 0.0, 1.0);

    bool aTL = tTL.a > 0.001;
    bool aTR = tTR.a > 0.001;
    bool aBL = tBL.a > 0.001;
    bool aBR = tBR.a > 0.001;

    float tiers[4] = float[4](0.0, 0.0, 0.0, 0.0);
    bool archs[4] = bool[4](false, false, false, false);
    int nTiers = 0;
    nTiers = insertSortedTier(hTL, aTL, tiers, archs, nTiers);
    nTiers = insertSortedTier(hTR, aTR, tiers, archs, nTiers);
    nTiers = insertSortedTier(hBL, aBL, tiers, archs, nTiers);
    nTiers = insertSortedTier(hBR, aBR, tiers, archs, nTiers);

    float heightVal = tiers[0];
    for (int k = 1; k < 4; ++k) {
        if (k >= nTiers) break;
        float tierH = tiers[k];
        float dH = tierH - tiers[k - 1];
        int mask = 0;
        bool useArch = false;
        if (hTL >= tierH - 1e-6) { mask |= 1; useArch = useArch || aTL; }
        if (hTR >= tierH - 1e-6) { mask |= 2; useArch = useArch || aTR; }
        if (hBL >= tierH - 1e-6) { mask |= 4; useArch = useArch || aBL; }
        if (hBR >= tierH - 1e-6) { mask |= 8; useArch = useArch || aBR; }
        vec2 sdfRG = sampleSdfAtlas(mask, f);
        float dVal = useArch ? sdfRG.g : sdfRG.r;
        float s = mix(smoothstep(e0, e1, dVal), dVal, lin);
        heightVal += s * dH;
    }
    return heightVal;
}

// Exact GPU mirror of CPU TerrainGrid:sample_height_and_grad(wx, wy).
// Computes continuous H(x,y) and gradient dH from 16-bit RG16 SDF central differences.
void evalHeightAndGrad(vec2 p, out float outH, out vec2 outGrad, out float outBandW)
{
    vec2 cF = floor(p - vec2(0.5));
    vec2 f = fract(p - vec2(0.5));
    ivec2 c = ivec2(cF);

    vec4 tTL = fetchControl(c + ivec2(0, 0));
    vec4 tTR = fetchControl(c + ivec2(1, 0));
    vec4 tBL = fetchControl(c + ivec2(0, 1));
    vec4 tBR = fetchControl(c + ivec2(1, 1));

    float hTL = decodeElevation(tTL.g);
    float hTR = decodeElevation(tTR.g);
    float hBL = decodeElevation(tBL.g);
    float hBR = decodeElevation(tBR.g);

    if (hTL == hTR && hTL == hBL && hTL == hBR) {
        float rMax = max(max(tTL.b, tTR.b), max(tBL.b, tBR.b));
        outH = hTL;
        outGrad = vec2(0.0);
        outBandW = computeSlopeBandWidth(rMax);
        return;
    }

    float rAvg = 0.25 * (tTL.b + tTR.b + tBL.b + tBR.b);
    float bandW = computeSlopeBandWidth(rAvg);
    float e0 = 0.5 - bandW;
    float e1 = 0.5 + bandW;
    float lin = clamp((rAvg - 0.5) * 2.0, 0.0, 1.0);

    bool aTL = tTL.a > 0.001;
    bool aTR = tTR.a > 0.001;
    bool aBL = tBL.a > 0.001;
    bool aBR = tBR.a > 0.001;

    float tiers[4] = float[4](0.0, 0.0, 0.0, 0.0);
    bool archs[4] = bool[4](false, false, false, false);
    int nTiers = 0;
    nTiers = insertSortedTier(hTL, aTL, tiers, archs, nTiers);
    nTiers = insertSortedTier(hTR, aTR, tiers, archs, nTiers);
    nTiers = insertSortedTier(hBL, aBL, tiers, archs, nTiers);
    nTiers = insertSortedTier(hBR, aBR, tiers, archs, nTiers);

    float fxLo = max(0.0, f.x - SDF_GRAD_EPS);
    float fxHi = min(1.0, f.x + SDF_GRAD_EPS);
    float fyLo = max(0.0, f.y - SDF_GRAD_EPS);
    float fyHi = min(1.0, f.y + SDF_GRAD_EPS);
    float invDx = 1.0 / max(1e-5, fxHi - fxLo);
    float invDy = 1.0 / max(1e-5, fyHi - fyLo);

    float heightVal = tiers[0];
    vec2 gradH = vec2(0.0);
    for (int k = 1; k < 4; ++k) {
        if (k >= nTiers) break;
        float tierH = tiers[k];
        float dH = tierH - tiers[k - 1];
        int mask = 0;
        bool useArch = false;
        if (hTL >= tierH - 1e-6) { mask |= 1; useArch = useArch || aTL; }
        if (hTR >= tierH - 1e-6) { mask |= 2; useArch = useArch || aTR; }
        if (hBL >= tierH - 1e-6) { mask |= 4; useArch = useArch || aBL; }
        if (hBR >= tierH - 1e-6) { mask |= 8; useArch = useArch || aBR; }

        vec2 sdfC = sampleSdfAtlas(mask, f);
        vec2 sdfX0 = sampleSdfAtlas(mask, vec2(fxLo, f.y));
        vec2 sdfX1 = sampleSdfAtlas(mask, vec2(fxHi, f.y));
        vec2 sdfY0 = sampleSdfAtlas(mask, vec2(f.x, fyLo));
        vec2 sdfY1 = sampleSdfAtlas(mask, vec2(f.x, fyHi));

        float dVal = useArch ? sdfC.g : sdfC.r;
        float ddx = ((useArch ? sdfX1.g : sdfX1.r) - (useArch ? sdfX0.g : sdfX0.r)) * invDx;
        float ddy = ((useArch ? sdfY1.g : sdfY1.r) - (useArch ? sdfY0.g : sdfY0.r)) * invDy;

        float s = mix(smoothstep(e0, e1, dVal), dVal, lin);
        float ds = mix(smoothstepDeriv(e0, e1, dVal), 1.0, lin);
        heightVal += s * dH;
        gradH += vec2(ddx, ddy) * (ds * dH);
    }

    outH = heightVal;
    outGrad = gradH;
    outBandW = bandW;
}

// Unified normalized isometric depth key z_iso for love.graphics.setDepthMode("lequal", true).
// Exact GPU mirror of TerrainConfig.computeIsoDepthKey (0 = near/front, 1 = far/back).
float computeIsoDepth(vec2 p, float elevH)
{
    float span = max(1.0, u_mapSize.x + u_mapSize.y);
    float raw = clamp((p.x + p.y + elevH * u_isoDepthElevWeight) / span, 0.0, 1.0);
    return clamp(1.0 - raw, 0.0, 1.0);
}

// Isometric vertical column raymarch along p(h) = p0 + vec2(h, h):
// preserves screen_x = (x-y)*16 and screen_y = (x+y)*8 - h*16 identically.
void raymarchTerrace(vec2 p0, out vec2 hitP, out float hitH, out vec2 hitGrad, out float hitBandW, out bool hitWater, out float waterDepth)
{
    hitWater = false;
    waterDepth = 0.0;

    // Intersect global elevation range with conservative per-chunk ray-footprint bounds (PRF-02)
    float localMinH = max(u_minElevation, v_chunkElevBounds.x);
    float localMaxH = min(u_maxElevation, v_chunkElevBounds.y);
    if (localMaxH < localMinH) {
        localMinH = u_minElevation;
        localMaxH = u_maxElevation;
    }
    float span = localMaxH - localMinH;
    bool waterPossible = (u_enableWater != 0) && (localMinH < u_waterHeight);

    // Fast path: flat chunks (span <= 0.001) skip all 24 raymarch steps + 5 binary-search iterations
    if (u_enableTerracing == 0 || span <= 0.001) {
        hitH = localMinH;
        hitP = (u_enableTerracing == 0) ? p0 : (p0 + vec2(hitH, hitH));
        evalHeightAndGrad(hitP, hitH, hitGrad, hitBandW);
        if (waterPossible && hitH < u_waterHeight) {
            hitWater = true;
            vec2 waterP = (u_enableTerracing == 0) ? hitP : (p0 + vec2(u_waterHeight, u_waterHeight));
            float bedH = (u_enableTerracing == 0) ? hitH : evalHeightOnly(waterP);
            waterDepth = max(0.0, u_waterHeight - bedH);
            hitP = waterP;
            hitH = u_waterHeight;
            hitGrad = vec2(0.0);
        }
        return;
    }

    float hTop = localMaxH + 0.05;
    float hBot = localMinH - 0.05;
    if (u_enableWater != 0) {
        hBot = max(hBot, u_waterHeight);
    }
    float stepH = max(0.16, span / 20.0);

    float prevH = hTop;
    float loH = hBot;
    float hiH = hTop;
    bool found = false;

    for (int i = 0; i < 24; ++i) {
        float curH = hTop - float(i) * stepH;
        if (curH < hBot) curH = hBot;
        vec2 testP = p0 + vec2(curH, curH);
        float fieldH = evalHeightOnly(testP);
        if (fieldH >= curH) {
            loH = curH;
            hiH = prevH;
            found = true;
            break;
        }
        prevH = curH;
        if (curH <= hBot) break;
    }

    if (!found) {
        if (waterPossible) {
            hitWater = true;
            hitH = u_waterHeight;
            hitP = p0 + vec2(u_waterHeight, u_waterHeight);
            float bedH = evalHeightOnly(hitP);
            waterDepth = max(0.0, u_waterHeight - bedH);
            hitGrad = vec2(0.0);
            hitBandW = u_wCliff;
            return;
        }
        hitH = localMinH;
        hitP = p0 + vec2(hitH, hitH);
        evalHeightAndGrad(hitP, hitH, hitGrad, hitBandW);
        return;
    }

    // 5 binary search refinements -> < 0.005 tier precision (~0.08 px); skip when already bracketed tightly
    if (hiH - loH > 1e-4) {
        for (int i = 0; i < 5; ++i) {
            float midH = 0.5 * (loH + hiH);
            float fieldH = evalHeightOnly(p0 + vec2(midH, midH));
            if (fieldH >= midH) {
                loH = midH;
            } else {
                hiH = midH;
            }
        }
    }

    hitH = 0.5 * (loH + hiH);
    hitP = p0 + vec2(hitH, hitH);
    if (waterPossible && hitH <= u_waterHeight + 0.001) {
        hitWater = true;
        vec2 waterP = p0 + vec2(u_waterHeight, u_waterHeight);
        float bedH = evalHeightOnly(waterP);
        waterDepth = max(0.0, u_waterHeight - bedH);
        hitP = waterP;
        hitH = u_waterHeight;
        hitGrad = vec2(0.0);
        hitBandW = u_wCliff;
        return;
    }
    float dummyH;
    evalHeightAndGrad(hitP, dummyH, hitGrad, hitBandW);
}

// Flat-plane SDF depth-based water shader at H_water:
// uses depth = H_water - H(x,y) for shallow turquoise shorelines, deep troughs,
// animated SDF foam contours, and subtle directional sunlight specular glints.
vec3 shadeDepthWater(vec2 waterP, float depth, vec3 sunDir)
{
    float absFactor = 1.0 - exp(-depth * max(0.1, u_waterAbsorption));
    vec3 waterCol = mix(u_waterShallowColor, u_waterDeepColor, absFactor);

    // Subtle animated capillary wave normal perturbation (organic multi-directional ripples)
    float wWarp = fbm2(waterP * 0.85 + vec2(u_time * 0.14, -u_time * 0.10));
    float w1 = sin(waterP.x * 2.3 + waterP.y * 1.4 + wWarp * 2.4 + u_time * 1.5);
    float w2 = cos(waterP.x * 1.7 - waterP.y * 2.6 - wWarp * 2.1 - u_time * 1.2);
    vec3 waterN = normalize(vec3((w1 * 0.032 + wWarp * 0.028), (w2 * 0.032 - wWarp * 0.028), 1.0));
    vec3 viewDir = normalize(vec3(0.0, 0.35, 0.94));
    vec3 halfVec = normalize(sunDir + viewDir);
    float spec = pow(max(0.0, dot(waterN, halfVec)), 36.0);
    waterCol += vec3(0.85, 0.95, 1.0) * spec * 0.22;

    // Animated SDF foam contours hugging the shoreline
    float foamW = max(0.02, u_waterFoamWidth);
    float shoreMask = 1.0 - smoothstep(0.0, foamW * 2.4, depth);
    float wavePhase = depth * (14.0 / foamW) - u_time * 2.4 + wWarp * 1.8;
    float ring = smoothstep(0.45, 0.90, sin(wavePhase));
    float contactFoam = 1.0 - smoothstep(0.0, foamW * 0.42, depth);
    float foam = clamp(max(contactFoam * 0.90, ring * shoreMask * 0.72), 0.0, 1.0);
    return mix(waterCol, u_waterFoamColor, foam);
}

// Procedural vertically mapped stratified cliff shading (zero UV stretching),
// automatic top-biome overhang lip, and base ambient occlusion shadow.
vec3 shadeStratifiedCliff(vec2 hitP, float hitH, vec2 gradH, vec3 topBiomeCol, vec3 sunDir)
{
    float gradMag = length(gradH);
    vec2 upDir = (gradMag > 1e-5) ? (gradH / gradMag) : vec2(0.0, 1.0);
    float hLip = evalHeightOnly(hitP + upDir * 0.24);
    float hFoot = evalHeightOnly(hitP - upDir * 0.24);

    // Pure screen-X horizontal and elevation vertical coordinates prevent UV stretching
    float uCliff = (hitP.x - hitP.y) * 0.35;
    float vCliff = hitH * 0.85;

    float strataWave = fbm2(vec2(uCliff * 0.85, vCliff * 4.5));
    float bandFine = 0.5 + 0.5 * sin((vCliff * 16.0 + strataWave * 1.8) * 3.14159265);
    float bandCoarse = 0.5 + 0.5 * sin((vCliff * 5.2 + strataWave * 0.9) * 3.14159265);
    float crack = smoothstep(0.02, 0.14, abs(fbm2(vec2(uCliff * 7.2 + strataWave * 0.15, vCliff * 1.35))));

    vec3 rockDark = vec3(0.34, 0.30, 0.26);
    vec3 rockMid = vec3(0.56, 0.50, 0.43);
    vec3 rockWarm = vec3(0.68, 0.60, 0.49);
    vec3 rockCol = mix(rockDark, rockMid, bandCoarse);
    rockCol = mix(rockCol, rockWarm, bandFine * 0.48);
    rockCol *= mix(0.68, 1.0, crack);

    vec3 N = normalize(vec3(-gradH.x, -gradH.y, 1.0));
    float ndl = max(0.0, dot(N, normalize(sunDir)));
    // Sunlit daylight hemisphere fill keeps south-east cliff faces rich and legible
    float hemi = 0.5 + 0.5 * dot(N, normalize(vec3(0.35, 0.55, 0.75)));
    float cliffLight = 0.58 + 0.22 * hemi + 0.42 * ndl;
    vec3 shadedRock = rockCol * cliffLight;

    // Subtle overhang lip shadow right beneath the top grass/dirt cap
    float distFromLip = max(0.0, hLip - hitH);
    float lipShadow = mix(0.72, 1.0, smoothstep(0.03, max(0.05, u_cliffLipHeight * 1.45), distFromLip));
    shadedRock *= lipShadow;

    // Base ambient occlusion grounding the cliff foot
    float distFromFoot = max(0.0, hitH - hFoot);
    float baseAo = mix(0.48, 1.0, smoothstep(0.0, max(0.05, u_cliffAoHeight), distFromFoot));
    shadedRock *= baseAo;

    // Automatic top-biome overhang lip right along the plateau crest
    float lipMask = 1.0 - smoothstep(0.05, max(0.06, u_cliffLipHeight), distFromLip);
    return mix(shadedRock, topBiomeCol * (0.82 + 0.24 * ndl), lipMask * 0.92);
}

vec3 debugBiomeColor(int biomeId)
{
    if (biomeId <= 0) return vec3(0.10, 0.10, 0.12); // void
    if (biomeId == 1) return vec3(0.14, 0.36, 0.62); // water
    if (biomeId == 2) return vec3(0.32, 0.25, 0.18); // mud
    if (biomeId == 3) return vec3(0.76, 0.68, 0.45); // sand
    if (biomeId == 4) return vec3(0.46, 0.34, 0.22); // dirt
    if (biomeId == 5) return vec3(0.28, 0.50, 0.22); // grass
    if (biomeId == 6) return vec3(0.54, 0.54, 0.56); // cobble (architectural)
    return vec3(0.68, 0.65, 0.58);                   // courtyard (architectural)
}

void computeHexTriangle(vec2 worldUv, out ivec2 v1, out ivec2 v2, out ivec2 v3, out vec3 bary)
{
    vec2 skewed = HEX_TO_SKEW * (worldUv * max(0.01, u_hexScale));
    ivec2 baseId = ivec2(floor(skewed));
    vec2 temp = fract(skewed);

    if (temp.x + temp.y < 1.0) {
        v1 = baseId;
        v2 = baseId + ivec2(1, 0);
        v3 = baseId + ivec2(0, 1);
        bary = vec3(1.0 - temp.x - temp.y, temp.x, temp.y);
    } else {
        v1 = baseId + ivec2(1, 1);
        v2 = baseId + ivec2(1, 0);
        v3 = baseId + ivec2(0, 1);
        bary = vec3(temp.x + temp.y - 1.0, 1.0 - temp.y, 1.0 - temp.x);
    }
}

vec4 sampleHexTap(int layer, vec2 worldUv, ivec2 vi, float allowRotation, vec2 uvDx, vec2 uvDy)
{
    vec2 rnd = hash22(vi);
    if (allowRotation > 0.5) {
        float angle = rnd.x * TAU;
        float ca = cos(angle);
        float sa = sin(angle);
        mat2 rot = mat2(ca, sa, -sa, ca);
        vec2 tapUv = rot * worldUv + rnd;
        vec2 tapDx = rot * uvDx;
        vec2 tapDy = rot * uvDy;
        return textureGrad(u_terrainArray, vec3(tapUv, float(layer)), tapDx, tapDy);
    }
    // Directional materials (cobble/courtyard): translation-only jitter keeps masonry aligned
    vec2 tapUv = worldUv + rnd;
    return textureGrad(u_terrainArray, vec3(tapUv, float(layer)), uvDx, uvDy);
}

// Stochastic / Hex-Tiling material sampler with continuous pre-offset textureGrad
// derivatives and height-weighted barycentric blending.
vec4 sample_hex_material(int layer_id, vec2 world_uv, float allow_rotation, vec2 uvDx, vec2 uvDy)
{
    int layer = clamp(layer_id, 0, 7);
    if (u_useArrayTex == 0) {
        return vec4(debugBiomeColor(layer), 0.5);
    }
    if (u_enableHexTiling == 0) {
        return textureGrad(u_terrainArray, vec3(world_uv, float(layer)), uvDx, uvDy);
    }

    ivec2 v1, v2, v3;
    vec3 wb;
    computeHexTriangle(world_uv, v1, v2, v3, wb);

    vec4 s1 = sampleHexTap(layer, world_uv, v1, allow_rotation, uvDx, uvDy);
    vec4 s2 = sampleHexTap(layer, world_uv, v2, allow_rotation, uvDx, uvDy);
    vec4 s3 = sampleHexTap(layer, world_uv, v3, allow_rotation, uvDx, uvDy);

    // Height-weighted barycentric blend (zero seam drift at vertices because wb^4 -> delta)
    float hMax = max(max(s1.a, s2.a), s3.a);
    const float HEX_DEPTH = 0.28;
    vec3 hBoost = max(vec3(0.0), vec3(s1.a, s2.a, s3.a) + wb * 1.25 - vec3(hMax - HEX_DEPTH));
    vec3 wb4 = pow(max(wb, vec3(0.0)), vec3(4.0));
    vec3 wh = wb4 * (hBoost + vec3(0.02));
    float wSum = max(wh.x + wh.y + wh.z, 1e-5);
    wh /= wSum;

    return s1 * wh.x + s2 * wh.y + s3 * wh.z;
}

vec3 applyMacroOverlay(vec3 col, vec2 p)
{
    if (u_macroStrength <= 0.0001) {
        return col;
    }
    float macroNoise = fbm2(p / max(1.0, u_macroPeriodTiles) + vec2(11.3, 27.7));
    float shift = clamp(macroNoise * u_macroStrength, -u_macroStrength, u_macroStrength);
    vec3 macroTint = vec3(1.0) + shift * vec3(1.05, 1.0, 0.85);
    return col * macroTint;
}

vec3 applyAtmosphereTint(vec3 col)
{
    vec3 bTint = (dot(u_biomeTint, u_biomeTint) > 0.001) ? u_biomeTint : vec3(1.0);
    vec3 sTint = (dot(u_seasonTint, u_seasonTint) > 0.001) ? u_seasonTint : vec3(1.0);
    vec3 tinted = col * bTint * sTint;
    float sat = (u_saturation > 0.001) ? clamp(u_saturation, 0.2, 1.5) : 1.0;
    float luma = dot(tinted, vec3(0.299, 0.587, 0.114));
    return mix(vec3(luma), tinted, sat);
}

vec3 applyShadowLightmap(vec3 col, vec2 p)
{
    if (u_useShadowLightmap != 0) {
        vec2 lmUv = clamp((p + vec2(0.5)) / max(vec2(1.0), u_mapSize), vec2(0.0), vec2(1.0));
        float lm = Texel(u_shadowLightmap, lmUv).r;
        vec3 shTint = (dot(u_shadowTint, u_shadowTint) > 0.001) ? u_shadowTint : vec3(0.58, 0.66, 0.80);
        return col * mix(shTint, vec3(1.0), lm);
    }
    return col;
}

int insertSortedUnique(int target, bool archFlag, inout int ids[4], inout bool archs[4], int count)
{
    for (int i = 0; i < 4; ++i) {
        if (i >= count) break;
        if (ids[i] == target) {
            archs[i] = archs[i] || archFlag;
            return count;
        }
        if (target < ids[i]) {
            for (int j = 3; j > i; --j) {
                ids[j] = ids[j - 1];
                archs[j] = archs[j - 1];
            }
            ids[i] = target;
            archs[i] = archFlag;
            return count + 1;
        }
    }
    if (count < 4) {
        ids[count] = target;
        archs[count] = archFlag;
        return count + 1;
    }
    return count;
}

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    vec2 p = v_worldGrid;
    vec2 baseUv = p * u_uvScale;
    // Pre-parallax reference derivatives in uniform control flow (used to clamp cliff silhouette spikes)
    vec2 baseUvDx = dFdx(baseUv);
    vec2 baseUvDy = dFdy(baseUv);
    float baseFwidthP = length(fwidth(p)) * 0.5;

    vec2 hitP;
    float surfH;
    vec2 surfGrad;
    float surfBandW;
    bool hitWater;
    float waterDepth;
    raymarchTerrace(p, hitP, surfH, surfGrad, surfBandW, hitWater, waterDepth);
    p = hitP;

    // Post-parallax screen-space derivatives (still in uniform control flow) with silhouette spike clamp (PRF-02)
    vec2 hitUv = p * u_uvScale;
    vec2 postUvDx = dFdx(hitUv);
    vec2 postUvDy = dFdy(hitUv);
    const float MAX_DERIV_SCALE = 2.5;
    float maxDxLen = max(length(baseUvDx), 1e-6) * MAX_DERIV_SCALE;
    float maxDyLen = max(length(baseUvDy), 1e-6) * MAX_DERIV_SCALE;
    float postDxLen = length(postUvDx);
    float postDyLen = length(postUvDy);
    vec2 uvDx = (postDxLen > maxDxLen) ? (postUvDx * (maxDxLen / postDxLen)) : postUvDx;
    vec2 uvDy = (postDyLen > maxDyLen) ? (postUvDy * (maxDyLen / postDyLen)) : postUvDy;
    float fwidthP = min(length(fwidth(p)) * 0.5, baseFwidthP * MAX_DERIV_SCALE);

    if (u_enableDepthWrite != 0) {
        gl_FragDepth = computeIsoDepth(p, surfH);
    }

    float gradMag = length(surfGrad);
    vec3 surfN = normalize(vec3(-surfGrad.x, -surfGrad.y, 1.0));
    vec3 sunL = normalize(u_sunDir);

    if (u_debugView == 7) {
        return vec4(surfN * 0.5 + 0.5, 1.0);
    } else if (u_debugView == 8) {
        if (hitWater) {
            return vec4(0.16, 0.45, 0.86, 1.0); // BIT_WATER
        } else if (gradMag > u_tauWalk) {
            return vec4(0.92, 0.18, 0.18, 1.0); // BIT_CLIFF_WALL
        } else if (gradMag > u_tauFlat) {
            return vec4(0.95, 0.85, 0.18, 1.0); // BIT_WALKABLE_SLOPE
        }
        return vec4(0.18, 0.82, 0.32, 1.0);     // BIT_FLAT_GROUND
    }

    // Phase 6: Fast-path flat-plane SDF depth-based water shading with shared atmosphere & shadow tinting
    if (hitWater && u_debugView == 0) {
        vec3 waterColor = shadeDepthWater(p, waterDepth, sunL);
        waterColor = applyAtmosphereTint(waterColor);
        waterColor = applyShadowLightmap(waterColor, p);
        return vec4(waterColor, 1.0) * color;
    }

    vec2 cF = floor(p - vec2(0.5));
    vec2 f = fract(p - vec2(0.5));
    ivec2 c = ivec2(cF);

    vec4 tTL = fetchControl(c + ivec2(0, 0));
    vec4 tTR = fetchControl(c + ivec2(1, 0));
    vec4 tBL = fetchControl(c + ivec2(0, 1));
    vec4 tBR = fetchControl(c + ivec2(1, 1));

    int idTL = int(floor(tTL.r * 255.0 + 0.5));
    int idTR = int(floor(tTR.r * 255.0 + 0.5));
    int idBL = int(floor(tBL.r * 255.0 + 0.5));
    int idBR = int(floor(tBR.r * 255.0 + 0.5));

    bool archTL = tTL.a > 0.001;
    bool archTR = tTR.a > 0.001;
    bool archBL = tBL.a > 0.001;
    bool archBR = tBR.a > 0.001;

    vec2 worldUv = p * u_uvScale;

    if (u_debugView == 5) {
        ivec2 v1, v2, v3;
        vec3 wb;
        computeHexTriangle(worldUv, v1, v2, v3, wb);
        return vec4(wb, 1.0);
    } else if (u_debugView == 6) {
        float m = fbm2(p / max(1.0, u_macroPeriodTiles) + vec2(11.3, 27.7));
        return vec4(vec3(0.5 + m * 0.5), 1.0);
    }

    vec3 accumColor;
    float accumHeight;
    vec2 lastSdfRG = vec2(1.0);

    // Fast path: uniform 2x2 cell skips SDF lookup and multi-biome blending entirely
    if (idTL == idTR && idTL == idBL && idTL == idBR) {
        int soloId = clamp(idTL, 0, 7);
        vec4 solo = sample_hex_material(soloId, worldUv, u_allowRotation[soloId], uvDx, uvDy);
        accumColor = applyMacroOverlay(solo.rgb, p);
        accumHeight = solo.a;
    } else {
        // Collect sorted unique biome IDs in ascending priority order
        int ids[4] = int[4](0, 0, 0, 0);
        bool archs[4] = bool[4](false, false, false, false);
        int nUnique = 0;
        nUnique = insertSortedUnique(idTL, archTL, ids, archs, nUnique);
        nUnique = insertSortedUnique(idTR, archTR, ids, archs, nUnique);
        nUnique = insertSortedUnique(idBL, archBL, ids, archs, nUnique);
        nUnique = insertSortedUnique(idBR, archBR, ids, archs, nUnique);

        // 2-octave world-space domain warp (C0-continuous across Dual-Grid cell boundaries)
        float warp = fbm2(p * 1.35 + vec2(3.1, 7.4));
        float s = max(0.005, u_blendSoftness);
        float contrast = u_heightContrast;

        // Pre-pass: estimate geometric SDF coverage per unique biome so we can prune
        // any biome with weight < 0.01 and restrict expensive hex taps to top-2 contributors.
        float effW[4] = float[4](1.0, 0.0, 0.0, 0.0);
        float dWarpedArr[4] = float[4](1.0, 0.0, 0.0, 0.0);
        float aaArr[4] = float[4](0.01, 0.01, 0.01, 0.01);

        for (int k = 1; k < 4; ++k) {
            if (k >= nUnique) break;
            int curId = ids[k];
            int mask = 0;
            if (idTL >= curId) mask |= 1;
            if (idTR >= curId) mask |= 2;
            if (idBL >= curId) mask |= 4;
            if (idBR >= curId) mask |= 8;

            vec2 sdfRG = sampleSdfAtlas(mask, f);
            lastSdfRG = sdfRG;
            bool useArch = archs[k];
            float d = useArch ? sdfRG.g : sdfRG.r;
            float amp = useArch ? u_warpAmpArch : u_warpAmpOrganic;
            float edgeEnv = smoothstep(0.0, 0.18, d) * (1.0 - smoothstep(0.82, 1.0, d));
            float dWarped = d + warp * amp * edgeEnv;
            float aa = max(fwidthP * (useArch ? 1.41421356 : 1.0), 0.005);

            dWarpedArr[k] = dWarped;
            aaArr[k] = aa;

            // Conservative geometric weight (with headroom for height contrast)
            float wGeom = smoothstep(-s - aa - contrast * 0.5, s + aa + contrast * 0.5, (dWarped - 0.5) * 2.0);
            for (int j = 0; j < 4; ++j) {
                if (j >= k) break;
                effW[j] *= (1.0 - wGeom);
            }
            effW[k] = wGeom;
        }

        // Select top-2 biomes by geometric weight (skip any biome with effW < 0.01)
        int topA = 0;
        int topB = -1;
        float bestA = -1.0;
        float bestB = -1.0;
        for (int k = 0; k < 4; ++k) {
            if (k >= nUnique) break;
            if (effW[k] < 0.01) continue;
            if (effW[k] > bestA) {
                if (bestA >= 0.0) {
                    bestB = bestA;
                    topB = topA;
                }
                bestA = effW[k];
                topA = k;
            } else if (effW[k] > bestB) {
                bestB = effW[k];
                topB = k;
            }
        }

        // Order the surviving pair ascending by priority index so height-blend direction stays exact
        int lowIdx = topA;
        int highIdx = topB;
        if (highIdx >= 0 && highIdx < lowIdx) {
            lowIdx = topB;
            highIdx = topA;
        }

        int lowBiome = clamp(ids[lowIdx], 0, 7);
        vec4 lowMat = sample_hex_material(lowBiome, worldUv, u_allowRotation[lowBiome], uvDx, uvDy);
        accumColor = lowMat.rgb;
        accumHeight = lowMat.a;

        if (highIdx >= 0) {
            int highBiome = clamp(ids[highIdx], 0, 7);
            vec4 highMat = sample_hex_material(highBiome, worldUv, u_allowRotation[highBiome], uvDx, uvDy);
            float dWarped = dWarpedArr[highIdx];
            float aa = aaArr[highIdx];
            float field = (dWarped - 0.5) * 2.0 + (highMat.a - accumHeight) * contrast;
            float w = smoothstep(-s - aa, s + aa, field);
            accumColor = mix(accumColor, highMat.rgb, w);
            accumHeight = mix(accumHeight, highMat.a, w);
        }

        accumColor = applyMacroOverlay(accumColor, p);
    }

    if (u_debugView == 1) {
        return vec4(vec3(lastSdfRG.r), 1.0);
    } else if (u_debugView == 2) {
        return vec4(vec3(lastSdfRG.g), 1.0);
    } else if (u_debugView == 3) {
        vec2 gEdge = min(fract(p), 1.0 - fract(p));
        float gridLine = 1.0 - smoothstep(0.0, 0.04, min(gEdge.x, gEdge.y));
        return vec4(mix(accumColor, vec3(1.0, 0.9, 0.2), gridLine * 0.65), 1.0);
    } else if (u_debugView == 4) {
        float normH = (u_enableTerracing != 0 && u_maxElevation > u_minElevation)
            ? clamp((surfH - u_minElevation) / max(0.001, u_maxElevation - u_minElevation), 0.0, 1.0)
            : accumHeight;
        return vec4(vec3(normH), 1.0);
    }

    // Phase 5 shading dispatch by gradient magnitude |grad H|
    vec3 finalColor = accumColor;
    if (u_enableTerracing != 0 && (u_maxElevation - u_minElevation) > 0.001) {
        if (gradMag > u_tauWalk) {
            // Sheer cliff wall: vertically mapped stratified rock + overhang lip + base AO
            finalColor = shadeStratifiedCliff(p, surfH, surfGrad, accumColor, sunL);
        } else if (gradMag > u_tauFlat) {
            // Smooth walkable SDF slope: continuous blended biome shaded by N dot L_sun
            float flatRef = max(0.1, sunL.z);
            float ndl = max(0.0, dot(surfN, sunL));
            float slopeShade = clamp(mix(0.62, 1.18, clamp(ndl / (flatRef * 1.45), 0.0, 1.0)), 0.58, 1.22);
            finalColor = accumColor * slopeShade;
        }
    }

    // WS-2: Seasonal & biome atmosphere tinting (Stronghold Classic matte palette)
    finalColor = applyAtmosphereTint(finalColor);
    float luma = dot(finalColor, vec3(0.299, 0.587, 0.114));
    float drought = clamp(u_droughtAmount, 0.0, 1.0);
    if (drought > 0.001) {
        vec3 dryCol = mix(vec3(luma), finalColor, 0.72) * vec3(1.06, 0.96, 0.78);
        finalColor = mix(finalColor, dryCol, drought * 0.55);
    }
    float snowAmt = clamp(u_snowAmount, 0.0, 1.0);
    if (snowAmt > 0.001) {
        float flatMask = 1.0 - smoothstep(u_tauFlat, u_tauWalk, gradMag);
        float snowMask = snowAmt * flatMask * 0.68;
        finalColor = mix(finalColor, vec3(0.88, 0.91, 0.95), snowMask);
    }

    // Phase 6: Multiply lit terrain by 1-pass heightmap plateau shadow lightmap tinted by u_shadowTint
    finalColor = applyShadowLightmap(finalColor, p);

    return vec4(finalColor, 1.0) * color;
}
#endif
