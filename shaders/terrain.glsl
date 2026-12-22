#pragma language glsl3

varying vec2 v_uvoff;
varying vec2 v_imgdim;
varying vec2 v_quaddim;
varying float v_shade;
varying vec2 v_maskuv;
varying vec3 v_meta; // x = tileType (0=LAND, 1=WATER, 2=CLIFF, 3=SLOPE, 4=FOAM, 5=TRANSITION), y = faceSkew, z = steepness
varying vec2 v_worldPos;
varying float v_cliffV;
varying float v_elevation;
varying float v_slope;
varying vec2 v_gridPos;
varying float v_crestMask;
varying float v_talusMask;
varying vec2 v_smoothNormalXY;

uniform float u_time;
uniform vec3 u_biomeTint;
uniform float u_saturation;
uniform vec3 u_seasonTint;
uniform float u_snowAmount;
uniform float u_droughtAmount;
uniform vec3 u_shadowTint;

// Pass C9 uniforms (3 extra texture samplers <= 4 budget)
uniform Image u_detailAtlas;
uniform Image u_bakeTex;
uniform Image u_cloudTex;
uniform vec2 u_mapSize;
uniform int u_debugMode; // 0=final, 1=normals, 2=horizonShadow, 3=curvatureAO, 4=shoreSDF, 5=materialWeights
uniform float u_hasBake;
uniform float u_hasDetail;
uniform float u_hasCloud;

#ifdef VERTEX
attribute vec3 InstancePosition;
attribute vec2 UVOffset;
attribute vec2 ImageDim;
attribute vec2 QuadDim;
attribute float ImageShade;
attribute vec2 MaskUVOffset;
attribute vec3 TileMeta;
attribute vec4 CornerHeights;
attribute vec4 CornerShades;
attribute vec4 CornerSlopes;
// Pass C9: (gx, gy, crestOrResourceEncoded, talusMask)
// For land tiles: crestOrResourceEncoded = 0 (none), (0..1] (iron weight), (1..2] (stone weight = val - 1)
attribute vec4 TileGridPos;
// Pass C9: contour-smoothed horizontal normal XY at corners
attribute vec4 CliffNormalXY;

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    v_uvoff = UVOffset;
    v_imgdim = ImageDim;
    v_quaddim = QuadDim;
    v_shade = ImageShade;
    v_maskuv = MaskUVOffset;
    v_meta = TileMeta;
    v_cliffV = vertex_position.y;
    v_elevation = 0.0;
    v_slope = TileMeta.z;
    v_crestMask = TileGridPos.z;
    v_talusMask = TileGridPos.w;
    v_smoothNormalXY = vec2(0.0, 0.0);

    vec2 qdim = QuadDim;
    if (abs(qdim.x) < 0.0001) {
        qdim.x = ImageDim.x;
    }
    if (abs(qdim.y) < 0.0001) {
        qdim.y = ImageDim.y;
    }

    vec2 localUnit = vertex_position.xy;
    float tileType = TileMeta.x;
    bool isCliffFace = (tileType > 1.5 && tileType < 3.5);

    if (!isCliffFace) {
        float hDisp = 0.0;
        float cShade = ImageShade;
        float cSlope = TileMeta.z;
        vec2 gridOff = vec2(0.5, 0.5);
        if (localUnit.y < 0.25) {
            hDisp = CornerHeights.x; // Top (gx, gy)
            if (CornerShades.x > 0.001) cShade = CornerShades.x;
            cSlope = CornerSlopes.x;
            gridOff = vec2(0.0, 0.0);
            v_smoothNormalXY = CliffNormalXY.xy;
        } else if (localUnit.x > 0.75) {
            hDisp = CornerHeights.y; // Right (gx+1, gy)
            if (CornerShades.y > 0.001) cShade = CornerShades.y;
            cSlope = CornerSlopes.y;
            gridOff = vec2(1.0, 0.0);
            v_smoothNormalXY = mix(CliffNormalXY.xy, CliffNormalXY.zw, 0.5);
        } else if (localUnit.y > 0.75) {
            hDisp = CornerHeights.z; // Bottom (gx+1, gy+1)
            if (CornerShades.z > 0.001) cShade = CornerShades.z;
            cSlope = CornerSlopes.z;
            gridOff = vec2(1.0, 1.0);
            v_smoothNormalXY = CliffNormalXY.zw;
        } else {
            hDisp = CornerHeights.w; // Left (gx, gy+1)
            if (CornerShades.w > 0.001) cShade = CornerShades.w;
            cSlope = CornerSlopes.w;
            gridOff = vec2(0.0, 1.0);
            v_smoothNormalXY = mix(CliffNormalXY.xy, CliffNormalXY.zw, 0.5);
        }
        v_gridPos = TileGridPos.xy + gridOff;
        v_shade = cShade;
        v_elevation = hDisp;
        v_slope = cSlope;
        vertex_position.xy = localUnit * qdim;
        vertex_position.y -= hDisp;
    } else if (abs(TileMeta.y) > 0.5) {
        float hTop = mix(CornerHeights.x, CornerHeights.y, localUnit.x);
        float hBot = mix(CornerHeights.z, CornerHeights.w, localUnit.x);
        float hCur = mix(hTop, hBot, localUnit.y);
        v_elevation = hCur;
        v_slope = (tileType > 2.5 && TileMeta.z < 0.8) ? 0.18 : 1.0;
        v_smoothNormalXY = mix(CliffNormalXY.xy, CliffNormalXY.zw, localUnit.x);
        float topS = (CornerShades.x > 0.001 && CornerShades.y > 0.001)
            ? mix(CornerShades.x, CornerShades.y, localUnit.x)
            : ImageShade;
        float botS = (CornerShades.z > 0.001 && CornerShades.w > 0.001)
            ? mix(CornerShades.z, CornerShades.w, localUnit.x)
            : topS;
        v_shade = mix(topS, botS, localUnit.y);
        vec2 edgeGrid = (TileMeta.y < -0.5)
            ? mix(vec2(0.0, 1.0), vec2(1.0, 1.0), localUnit.x)
            : mix(vec2(1.0, 1.0), vec2(1.0, 0.0), localUnit.x);
        v_gridPos = TileGridPos.xy + edgeGrid;
        vertex_position.x = localUnit.x * qdim.x;
        float diagY = (TileMeta.y < -0.5) ? (localUnit.x * 8.0) : ((1.0 - localUnit.x) * 8.0);
        vertex_position.y = diagY - hCur;
        v_quaddim.y = max(1.0, abs(hTop - hBot));
    } else {
        v_elevation = mix(CornerHeights.x, CornerHeights.z, localUnit.y);
        v_slope = 1.0;
        v_smoothNormalXY = mix(CliffNormalXY.xy, CliffNormalXY.zw, localUnit.x);
        v_gridPos = TileGridPos.xy + vec2(1.0, 1.0);
        vertex_position.xy = localUnit * qdim;
    }

    vertex_position.xy += InstancePosition.xy;
    // Pass C9.1 Fix #1: True global isometric world coordinates derived from v_gridPos (zero chunk seams!)
    v_worldPos = vec2((v_gridPos.x - v_gridPos.y) * 16.0, (v_gridPos.x + v_gridPos.y) * 8.0);
    vertex_position.z = 1.0 - InstancePosition.z;
    return transform_projection * vertex_position;
}
#endif

#ifdef PIXEL
// Pass C9.1 Fix #3: Canonical upper-right isometric screen-space sun matching TerrainBake.SUN_SCREEN_DIR
const vec3 SUN_DIR = normalize(vec3(0.964, -0.264, 0.65));

float hash21(vec2 p)
{
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float valueNoise(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbmNoise(vec2 p)
{
    float v = 0.0;
    v += 0.55 * valueNoise(p);
    v += 0.30 * valueNoise(p * 2.13 + vec2(17.1, 31.7));
    v += 0.15 * valueNoise(p * 4.37 + vec2(59.3, 11.9));
    return v;
}

float heightLerp(float weight, float hA, float hB, float depth)
{
    return clamp((weight - (1.0 - weight) + (hB - hA)) / depth + 0.5, 0.0, 1.0);
}

vec4 sampleMaterialCell(Image atlasTex, vec2 cellOriginPx, vec2 worldUvPx)
{
    vec2 wrapped = mod(worldUvPx, 256.0);
    vec2 f = fract(wrapped);
    vec2 p0 = floor(wrapped);
    vec2 p1 = mod(p0 + 1.0, 256.0);
    ivec2 c00 = ivec2(cellOriginPx + vec2(p0.x, p0.y));
    ivec2 c10 = ivec2(cellOriginPx + vec2(p1.x, p0.y));
    ivec2 c01 = ivec2(cellOriginPx + vec2(p0.x, p1.y));
    ivec2 c11 = ivec2(cellOriginPx + vec2(p1.x, p1.y));
    vec4 s00 = texelFetch(atlasTex, c00, 0);
    vec4 s10 = texelFetch(atlasTex, c10, 0);
    vec4 s01 = texelFetch(atlasTex, c01, 0);
    vec4 s11 = texelFetch(atlasTex, c11, 0);
    return mix(mix(s00, s10, f.x), mix(s01, s11, f.x), f.y);
}

vec4 samplePixelCell(Image atlasTex, vec2 cellOriginPx, vec2 worldUvPx)
{
    vec2 p0 = floor(mod(worldUvPx, 256.0));
    return texelFetch(atlasTex, ivec2(cellOriginPx + p0), 0);
}

vec4 sampleDetailCell(vec2 cellOriginPx, vec2 worldUvPx)
{
    if (u_hasDetail < 0.5) {
        return vec4(0.5, 0.5, 0.1, 0.75);
    }
    return sampleMaterialCell(u_detailAtlas, cellOriginPx, worldUvPx);
}

vec4 samplePixelDetailCell(vec2 cellOriginPx, vec2 worldUvPx)
{
    if (u_hasDetail < 0.5) {
        return vec4(0.5, 0.5, 0.0, 0.75);
    }
    vec2 wrapped = mod(worldUvPx, 256.0);
    vec2 f = smoothstep(vec2(0.25), vec2(0.75), fract(wrapped));
    vec2 p0 = floor(wrapped);
    vec2 p1 = mod(p0 + 1.0, 256.0);
    vec4 s00 = texelFetch(u_detailAtlas, ivec2(cellOriginPx + vec2(p0.x, p0.y)), 0);
    vec4 s10 = texelFetch(u_detailAtlas, ivec2(cellOriginPx + vec2(p1.x, p0.y)), 0);
    vec4 s01 = texelFetch(u_detailAtlas, ivec2(cellOriginPx + vec2(p0.x, p1.y)), 0);
    vec4 s11 = texelFetch(u_detailAtlas, ivec2(cellOriginPx + vec2(p1.x, p1.y)), 0);
    return mix(mix(s00, s10, f.x), mix(s01, s11, f.x), f.y);
}

vec4 sampleCutoutCell(Image atlasTex, vec2 cellOriginPx, vec2 normUv)
{
    vec2 clamped = clamp(normUv, vec2(0.0), vec2(0.996)) * 255.0;
    vec2 f = fract(clamped);
    vec2 p0 = floor(clamped);
    vec2 p1 = min(p0 + 1.0, vec2(255.0));
    vec4 s00 = texelFetch(atlasTex, ivec2(cellOriginPx + vec2(p0.x, p0.y)), 0);
    vec4 s10 = texelFetch(atlasTex, ivec2(cellOriginPx + vec2(p1.x, p0.y)), 0);
    vec4 s01 = texelFetch(atlasTex, ivec2(cellOriginPx + vec2(p0.x, p1.y)), 0);
    vec4 s11 = texelFetch(atlasTex, ivec2(cellOriginPx + vec2(p1.x, p1.y)), 0);
    return mix(mix(s00, s10, f.x), mix(s01, s11, f.x), f.y);
}

vec4 sampleCutoutDetailCell(vec2 cellOriginPx, vec2 normUv)
{
    if (u_hasDetail < 0.5) {
        return vec4(0.5, 0.5, 0.15, 0.65);
    }
    return sampleCutoutCell(u_detailAtlas, cellOriginPx, normUv);
}

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    float tileType = v_meta.x;
    vec2 localPx;

    bool isWater = (tileType > 0.5 && tileType < 1.5);
    bool isCliff = (tileType > 1.5 && tileType < 2.5);
    bool isSlopeStrip = (tileType > 2.5 && tileType < 3.5);
    bool isFoam = (tileType > 3.5 && tileType < 4.5);
    bool isTransition = (tileType > 4.5);
    bool isLand = (!isWater) && (!isFoam) && (!isCliff);

    if (isCliff) {
        localPx = vec2(texture_coords.x * v_imgdim.x, mod(texture_coords.y * v_quaddim.y, v_imgdim.y));
    } else if (isWater) {
        vec2 basePx = texture_coords * v_imgdim;
        float w1 = sin(v_worldPos.x * 0.14 + v_worldPos.y * 0.09 + u_time * 2.2);
        float w2 = cos(v_worldPos.x * 0.08 - v_worldPos.y * 0.19 - u_time * 1.5);
        vec2 shimmer = vec2((w1 + w2) * 0.85, (w1 - w2) * 0.45) * (1.0 - u_snowAmount * 0.75);
        localPx = basePx + shimmer;
    } else {
        localPx = texture_coords * v_imgdim;
    }

    vec2 maxUv = max(v_uvoff, v_uvoff + v_imgdim - vec2(1.0));
    ivec2 textr = ivec2(clamp(floor(v_uvoff + localPx), v_uvoff, maxUv));
    vec4 texcolor = texelFetch(tex, textr, 0);

    if ((tileType < 0.5 || isWater || isTransition) && texcolor.a < 0.5) {
        vec2 nudged = mix(localPx, v_imgdim * 0.5, 0.15);
        ivec2 safeCoord = ivec2(clamp(floor(v_uvoff + nudged), v_uvoff, maxUv));
        texcolor = texelFetch(tex, safeCoord, 0);
        texcolor.a = 1.0;
    }

    if (v_maskuv.x >= 0.0) {
        vec2 maskMax = v_maskuv + vec2(31.0, 15.0);
        ivec2 maskCoord = ivec2(clamp(floor(v_maskuv + texture_coords * vec2(32.0, 16.0)), v_maskuv, maskMax));
        vec4 maskSample = texelFetch(tex, maskCoord, 0);
        float mAlpha = maskSample.a;
        if (isTransition && mAlpha > 0.001 && mAlpha < 0.999) {
            float edgeNoise = fbmNoise(v_worldPos * 0.12) - 0.5;
            mAlpha = clamp(mAlpha + edgeNoise * 0.36, 0.0, 1.0);
        }
        texcolor.a *= mAlpha;
    }

    if (isFoam) {
        float pulse = 0.72 + 0.28 * sin(u_time * 2.6 + v_worldPos.x * 0.11 + v_worldPos.y * 0.07);
        texcolor.a *= pulse;
        if (texcolor.a < 0.05) {
            discard;
        }
    } else if (isTransition) {
        if (texcolor.a < 0.02) {
            discard;
        }
    } else if (texcolor.a < 0.5) {
        discard;
    }

    // Sample baked spatial map (R=horizonShadow, G=curvatureAO, B=shoreSDF, A=macroSlope)
    vec4 bakeSample = vec4(1.0, 0.5, 1.0, v_slope);
    if (u_hasBake > 0.5 && u_mapSize.x > 0.5 && u_mapSize.y > 0.5) {
        vec2 bakeUv = clamp((v_gridPos + vec2(0.5)) / u_mapSize, vec2(0.0), vec2(1.0));
        bakeSample = Texel(u_bakeTex, bakeUv);
    }
    float horizonShadow = bakeSample.r;
    float curvatureAO = bakeSample.g;
    float shoreSDF = bakeSample.b;
    float macroSlope = bakeSample.a;

    // Global world-space UVs matched to Stronghold Classic 1:1 sprite pixel density
    vec2 planarUv = v_worldPos * 1.05;
    vec2 slopeRockUv = planarUv * 1.10 + vec2(0.0, -v_elevation * 0.45);
    float cliffAlong = (abs(v_meta.y) > 0.5)
        ? ((v_meta.y < -0.5) ? (v_gridPos.x * 20.0) : (v_gridPos.y * 20.0))
        : (v_worldPos.x * 1.05);
    vec2 cliffUv = vec2(cliffAlong, -v_elevation * 2.0);
    vec2 rockSampleUv = isCliff ? cliffUv : slopeRockUv;

    vec4 turfMat = samplePixelCell(tex, vec2(0.0, 512.0), planarUv);
    vec4 turfDet = samplePixelDetailCell(vec2(0.0, 256.0), planarUv);

    vec4 screeMat = samplePixelCell(tex, vec2(512.0, 256.0), planarUv * 1.05);
    vec4 screeDet = samplePixelDetailCell(vec2(512.0, 0.0), planarUv * 1.05);

    vec4 rockMat = samplePixelCell(tex, vec2(256.0, 256.0), rockSampleUv);
    vec4 rockDet = samplePixelDetailCell(vec2(256.0, 0.0), rockSampleUv);

    vec4 snowMat = samplePixelCell(tex, vec2(0.0, 256.0), planarUv * 0.95);
    vec4 snowDet = samplePixelDetailCell(vec2(0.0, 0.0), planarUv * 0.95);

    vec3 rgb = texcolor.rgb;
    float surfHeight = turfMat.a;
    vec2 detailNxy = (turfDet.rg - 0.5) * 2.0;
    float detailSparkle = turfDet.b;
    float detailCavity = turfDet.a;

    float rockWeight = 0.0;
    float screeWeight = 0.0;
    float snowWeight = 0.0;

    if (isLand) {
        vec3 baseTurf = mix(texcolor.rgb, texcolor.rgb * (turfMat.rgb / max(vec3(0.18), vec3(0.36, 0.45, 0.25))), 0.42);
        rgb = mix(baseTurf, turfMat.rgb, 0.24);
        surfHeight = turfMat.a;

        float effSlope = max(v_slope, macroSlope * 0.82) + (fbmNoise(v_worldPos * 0.045) - 0.5) * 0.12;
        float screeTarget = clamp(smoothstep(0.18, 0.42, effSlope) + v_talusMask * 0.85, 0.0, 1.0);
        if (isSlopeStrip && v_crestMask > 0.3) {
            screeTarget *= 0.25;
        }
        screeWeight = heightLerp(screeTarget, surfHeight, screeMat.a, 0.12);
        rgb = mix(rgb, screeMat.rgb, screeWeight);
        surfHeight = mix(surfHeight, screeMat.a, screeWeight);
        detailNxy = mix(detailNxy, (screeDet.rg - 0.5) * 2.0, screeWeight);
        detailSparkle = mix(detailSparkle, screeDet.b, screeWeight);
        detailCavity = mix(detailCavity, screeDet.a, screeWeight);

        float rockTarget = (isSlopeStrip && v_crestMask > 0.3)
            ? 0.0
            : smoothstep(0.32, 0.62, effSlope);
        rockWeight = heightLerp(rockTarget, surfHeight, rockMat.a, 0.11);
        rgb = mix(rgb, rockMat.rgb, rockWeight);
        surfHeight = mix(surfHeight, rockMat.a, rockWeight);
        detailNxy = mix(detailNxy, (rockDet.rg - 0.5) * 2.0, rockWeight);
        detailSparkle = mix(detailSparkle, rockDet.b, rockWeight);
        detailCavity = mix(detailCavity, rockDet.a, rockWeight);

        // Pass C9.1 Fix #2/#8/#9: Smooth organic resource deposit unclipping (Iron in (0..1], Stone in (1..2])
        if (!isSlopeStrip && v_crestMask > 0.01) {
            bool isStone = (v_crestMask > 1.001);
            float resWeight = isStone ? clamp(v_crestMask - 1.0, 0.0, 1.0) : clamp(v_crestMask, 0.0, 1.0);
            vec2 resOrigin = isStone ? vec2(512.0, 512.0) : vec2(256.0, 512.0);
            vec2 resDetOrigin = isStone ? vec2(512.0, 256.0) : vec2(256.0, 256.0);
            // Non-repeating domain-warped UV centered around local deposit cluster (avoids square lattice tiling)
            vec2 warp = vec2(fbmNoise(v_worldPos * 0.025) - 0.5, fbmNoise(v_worldPos * 0.025 + vec2(11.3, 7.1)) - 0.5) * 0.32;
            vec2 resUv = clamp(fract(v_worldPos * 0.011 + warp) * 0.86 + vec2(0.07), vec2(0.0), vec2(1.0));
            vec4 resCol = sampleCutoutCell(tex, resOrigin, resUv);
            vec4 resDet = sampleCutoutDetailCell(resDetOrigin, resUv);
            float resHeight = resDet.a;
            float edgeNoise = (fbmNoise(v_worldPos * 0.085) - 0.5) * 0.34;
            float blendedSignal = clamp(resWeight * (0.45 + 0.75 * resCol.a) + edgeNoise, 0.0, 1.0);
            float resMask = heightLerp(blendedSignal, surfHeight, resHeight, 0.10);
            rgb = mix(rgb, resCol.rgb, resMask);
            surfHeight = mix(surfHeight, resHeight, resMask);
            detailNxy = mix(detailNxy, (resDet.rg - 0.5) * 2.0, resMask);
            detailSparkle = mix(detailSparkle, resDet.b, resMask);
        }
    } else if (isCliff) {
        rockWeight = 1.0;
        rgb = rockMat.rgb;
        surfHeight = rockMat.a;
        detailNxy = (rockDet.rg - 0.5) * 2.0;
        detailSparkle = 0.0;
        detailCavity = rockDet.a;

        if (v_crestMask > 0.01 && v_cliffV < 0.22) {
            float lipFactor = (1.0 - smoothstep(0.03, 0.20, v_cliffV)) * v_crestMask;
            float winterLip = smoothstep(0.15, 0.55, u_snowAmount);
            vec3 lipCol = mix(mix(turfMat.rgb, screeMat.rgb, 0.35), snowMat.rgb, winterLip);
            float lipH = mix(turfMat.a, snowMat.a, winterLip);
            float lipBlend = heightLerp(lipFactor, surfHeight, lipH, 0.10);
            rgb = mix(rgb, lipCol, lipBlend);
            surfHeight = mix(surfHeight, lipH, lipBlend);
            rockWeight *= (1.0 - lipBlend);
        }
        if (v_talusMask > 0.01 && v_cliffV > 0.70) {
            float toeFactor = smoothstep(0.70, 1.0, v_cliffV) * v_talusMask;
            float toeBlend = heightLerp(toeFactor, surfHeight, screeMat.a, 0.10);
            rgb = mix(rgb, screeMat.rgb, toeBlend);
            screeWeight = max(screeWeight, toeBlend);
        }

        float topAO = mix(0.86, 1.0, smoothstep(0.0, 0.12, v_cliffV));
        float botAO = mix(1.0, 0.74, smoothstep(0.68, 1.0, v_cliffV));
        detailCavity *= topAO * botAO;
    }

    if (u_droughtAmount > 0.001 && isLand && rockWeight < 0.85) {
        float greenness = clamp((rgb.g - max(rgb.r, rgb.b)) * 3.2, 0.0, 1.0);
        vec3 parched = vec3(0.76, 0.64, 0.38);
        rgb = mix(rgb, parched, u_droughtAmount * greenness * 0.72 * (1.0 - rockWeight));
    }

    float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
    rgb = mix(vec3(luma), rgb, u_saturation);
    rgb *= u_biomeTint * u_seasonTint;

    if (u_snowAmount > 0.001 && !isWater && !isFoam) {
        float drift = fbmNoise(v_worldPos * 0.026);
        float slopePenalty = smoothstep(0.22, 0.62, max(v_slope, macroSlope * 0.75)) * 0.88;
        float crestBoost = (isCliff || isSlopeStrip) ? (v_crestMask * (1.0 - smoothstep(0.0, 0.28, v_cliffV)) * 0.65) : 0.0;
        float cliffPenalty = isCliff ? (0.85 - crestBoost) : 0.0;
        float snowSignal = u_snowAmount * 1.12 + (drift - 0.5) * 0.32 - slopePenalty - cliffPenalty;
        float snowTarget = clamp(snowSignal, 0.0, 1.0);
        snowWeight = heightLerp(snowTarget, surfHeight, snowMat.a, 0.12);
        rgb = mix(rgb, snowMat.rgb, snowWeight * 0.94);
        detailNxy = mix(detailNxy, (snowDet.rg - 0.5) * 2.0, snowWeight);
        detailSparkle = mix(detailSparkle, snowDet.b, snowWeight);
    }

    bool inBasin = isWater || (shoreSDF < 0.55 && !isCliff);
    if (inBasin && !isFoam) {
        float shoreNoise = (fbmNoise(v_worldPos * 0.075) - 0.5) * 0.055;
        float effSDF = shoreSDF + shoreNoise;

        vec2 iceDrift = (u_snowAmount < 0.5) ? vec2(u_time * 4.5, u_time * 2.2) : vec2(0.0);
        vec4 iceMat = sampleMaterialCell(tex, vec2(768.0, 256.0), planarUv * 0.9 + iceDrift);
        vec4 iceDet = sampleDetailCell(vec2(768.0, 0.0), planarUv * 0.9 + iceDrift);

        float depthT = clamp((0.50 - effSDF) / 0.45, 0.0, 1.0);
        vec3 shallowTint = mix(vec3(0.26, 0.45, 0.53), vec3(0.32, 0.50, 0.58), u_snowAmount);
        vec3 deepTint = vec3(0.08, 0.15, 0.22);
        vec3 basinBase = mix(shallowTint, deepTint, smoothstep(0.0, 1.0, depthT));
        vec3 basinSurface = mix(basinBase, basinBase * (iceMat.rgb * 1.85), 0.58);

        vec3 iceN = normalize(vec3((iceDet.rg - 0.5) * 1.4, 1.0));
        vec3 halfVec = normalize(SUN_DIR + vec3(0.0, 0.0, 1.0));
        float glint = pow(max(dot(iceN, halfVec), 0.0), 22.0) * (0.28 + iceDet.b * 0.35);
        basinSurface += vec3(0.85, 0.93, 1.0) * glint * horizonShadow;

        if (isWater) {
            rgb = basinSurface;
            detailNxy = (iceDet.rg - 0.5) * 1.6;
        } else {
            float waterFill = 1.0 - smoothstep(0.46, 0.52, effSDF);
            rgb = mix(rgb, basinSurface, waterFill * 0.85);
        }

        float rimBand = 1.0 - smoothstep(0.0, 0.045, abs(effSDF - 0.50));
        vec3 rimCol = mix(vec3(0.58, 0.54, 0.45), vec3(0.86, 0.92, 0.96), u_snowAmount);
        rgb = mix(rgb, rimCol, rimBand * (0.35 + 0.40 * u_snowAmount));
    }

    vec3 baseN = isCliff
        ? normalize(vec3(v_smoothNormalXY * 0.85, 0.52))
        : normalize(vec3(v_smoothNormalXY * 0.52, 1.0));
    float detailWeight = isCliff ? 0.22 : 0.16;
    vec3 finalN = normalize(baseN + vec3(detailNxy * detailWeight, 0.0));

    if (u_debugMode == 1) {
        return vec4(finalN * 0.5 + 0.5, texcolor.a);
    } else if (u_debugMode == 2) {
        return vec4(vec3(horizonShadow), texcolor.a);
    } else if (u_debugMode == 3) {
        return vec4(vec3(curvatureAO), texcolor.a);
    } else if (u_debugMode == 4) {
        return vec4(vec3(shoreSDF), texcolor.a);
    } else if (u_debugMode == 5) {
        return vec4(rockWeight, screeWeight, snowWeight, texcolor.a);
    }

    // Pass C9.1 Fix #6: Avoid double-darkening by combining building shadow & horizon shadow via min()
    float ndotl = clamp(dot(finalN, SUN_DIR) * 0.5 + 0.5, 0.0, 1.0);
    float shadowMask = min(horizonShadow, clamp(v_shade, 0.45, 1.0));
    float directLight = clamp(ndotl * shadowMask, 0.0, 1.15);

    float aoFactor = mix(0.76, 1.03, smoothstep(0.18, 0.72, curvatureAO)) * mix(0.84, 1.03, detailCavity);
    float ridgeRim = smoothstep(0.62, 0.88, curvatureAO) * 0.025 * shadowMask;

    vec3 sunKeyTint = mix(vec3(1.03, 1.00, 0.94), vec3(1.02, 1.00, 0.95), u_snowAmount);
    vec3 coolBounceTint = mix(u_shadowTint, vec3(0.60, 0.67, 0.79), u_snowAmount * 0.72);

    vec3 lighting = mix(coolBounceTint * 0.80 * aoFactor, sunKeyTint * 0.99, smoothstep(0.10, 0.92, directLight));
    lighting += vec3(1.00, 0.98, 0.94) * ridgeRim;

    if (u_hasCloud > 0.5) {
        vec2 cloudUv = fract(v_worldPos * 0.00055 + vec2(u_time * 0.0055, u_time * 0.0022));
        float cloudVal = Texel(u_cloudTex, cloudUv).r;
        lighting *= mix(0.92, 1.08, cloudVal);
    }

    vec3 lit = rgb * lighting;
    return vec4(lit, texcolor.a) * color;
}
#endif
