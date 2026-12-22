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
// For diamond tiles (non-cliff): (hTop, hRight, hBottom, hLeft) in pixels
// For cliff faces (faceSkew != 0): (hTopLeft, hTopRight, hBotLeft, hBotRight) in pixels
// For corner bevels (faceSkew == 0, isCliff): (hTop, hTop, hBot, hBot) in pixels
attribute vec4 CornerHeights;
// Smooth per-corner vertex lighting (sTop, sRight, sBottom, sLeft); falls back to ImageShade if <= 0
attribute vec4 CornerShades;
// Smooth per-corner normalized 3D slope magnitude (slTop, slRight, slBottom, slLeft) in [0, 1]
attribute vec4 CornerSlopes;
// Pass C9: (gx, gy, crestOrResourceMask, talusMask)
attribute vec4 TileGridPos;
// Pass C9: contour-smoothed horizontal normal XY at left/right cliff corners or top/bottom diamond corners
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
        // Diamond vertex displacement: corners are at (0.5,0)=Top, (1,0.5)=Right, (0.5,1)=Bottom, (0,0.5)=Left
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
        // Sheer cliff / beveled crest lip / talus toe skirt conforming to upper & lower corner heights
        float hTop = mix(CornerHeights.x, CornerHeights.y, localUnit.x);
        float hBot = mix(CornerHeights.z, CornerHeights.w, localUnit.x);
        float hCur = mix(hTop, hBot, localUnit.y);
        v_elevation = hCur;
        v_slope = (tileType > 2.5 && TileMeta.z < 0.8) ? 0.18 : 1.0;
        // Interpolate contour-smoothed horizontal normal across cliff width
        v_smoothNormalXY = mix(CliffNormalXY.xy, CliffNormalXY.zw, localUnit.x);
        // Interpolate per-corner cliff shading when provided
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
        // Vertical outer corner ridge strip
        v_elevation = mix(CornerHeights.x, CornerHeights.z, localUnit.y);
        v_slope = 1.0;
        v_smoothNormalXY = mix(CliffNormalXY.xy, CliffNormalXY.zw, localUnit.x);
        v_gridPos = TileGridPos.xy + vec2(1.0, 1.0);
        vertex_position.xy = localUnit * qdim;
    }

    vertex_position.xy += InstancePosition.xy;
    v_worldPos = vertex_position.xy;
    vertex_position.z = 1.0 - InstancePosition.z;
    return transform_projection * vertex_position;
}
#endif

#ifdef PIXEL
const vec3 SUN_DIR = normalize(vec3(0.78, -0.62, 0.65));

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

// Phase 4: Core height-masked painterly blend helper (depth in [0.10, 0.14])
float heightLerp(float weight, float hA, float hB, float depth)
{
    return clamp((weight - (1.0 - weight) + (hB - hA)) / depth + 0.5, 0.0, 1.0);
}

// Sample a 256x256 seamless material from terrain_v2_atlas.png (albedo RGB + micro-height A)
// with bilinear filtering wrapped cleanly inside its 256x256 cell.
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

// Sample a 256x256 detail cell from terrain_v2_detail_atlas.png (RG=Nxy, B=sparkle/rough, A=cavity/height)
vec4 sampleDetailCell(vec2 cellOriginPx, vec2 worldUvPx)
{
    if (u_hasDetail < 0.5) {
        return vec4(0.5, 0.5, 0.1, 0.75);
    }
    return sampleMaterialCell(u_detailAtlas, cellOriginPx, worldUvPx);
}

// Sample a non-wrapping cutout resource cluster (ore_iron_cluster / stone_boulder_cluster)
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

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    float tileType = v_meta.x;
    float steepness = v_meta.z;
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

    // Watertight diamond coverage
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

    // Sample Phase 2 baked spatial texture (R=horizonShadow, G=curvatureAO, B=shoreSDF, A=macroSlope)
    vec4 bakeSample = vec4(1.0, 0.5, 1.0, v_slope);
    if (u_hasBake > 0.5 && u_mapSize.x > 0.5 && u_mapSize.y > 0.5) {
        vec2 bakeUv = clamp((v_gridPos + vec2(0.5)) / u_mapSize, vec2(0.0), vec2(1.0));
        bakeSample = Texel(u_bakeTex, bakeUv);
    }
    float horizonShadow = bakeSample.r;
    float curvatureAO = bakeSample.g;
    float shoreSDF = bakeSample.b;
    float macroSlope = bakeSample.a;

    // World-space UV coordinates matched to sprite texel density (~1.15x world pixels)
    vec2 planarUv = v_worldPos * 1.15;
    vec2 cliffUv = vec2(v_worldPos.x * 0.72 + v_worldPos.y * 0.54, v_elevation * 1.55);

    // Sample packed Pass C9 material sheets (albedo RGB + micro-height A) & detail normals
    vec4 turfMat = sampleMaterialCell(tex, vec2(0.0, 512.0), planarUv);
    vec4 turfDet = sampleDetailCell(vec2(0.0, 256.0), planarUv);

    vec4 screeMat = sampleMaterialCell(tex, vec2(512.0, 256.0), planarUv * 1.1);
    vec4 screeDet = sampleDetailCell(vec2(512.0, 0.0), planarUv * 1.1);

    vec4 rockMat = sampleMaterialCell(tex, vec2(256.0, 256.0), cliffUv);
    vec4 rockDet = sampleDetailCell(vec2(256.0, 0.0), cliffUv);

    vec4 snowMat = sampleMaterialCell(tex, vec2(0.0, 256.0), planarUv * 0.95);
    vec4 snowDet = sampleDetailCell(vec2(0.0, 0.0), planarUv * 0.95);

    vec3 rgb = texcolor.rgb;
    float surfHeight = turfMat.a;
    vec2 detailNxy = (turfDet.rg - 0.5) * 2.0;
    float detailSparkle = turfDet.b;
    float detailCavity = turfDet.a;

    float rockWeight = 0.0;
    float screeWeight = 0.0;
    float snowWeight = 0.0;

    // Phase 4: Height-Lerp material splatting & detail grain
    if (isLand) {
        // Blend legacy biome swatch hue with high-detail painterly turf grain so biome identity is preserved
        vec3 baseTurf = mix(texcolor.rgb, texcolor.rgb * (turfMat.rgb / max(vec3(0.18), vec3(0.36, 0.45, 0.25))), 0.42);
        rgb = mix(baseTurf, turfMat.rgb, 0.24);
        surfHeight = turfMat.a;

        // Combine local vertex slope, baked smoothed macro slope, and Phase 3 cliff-toe talus mask
        float effSlope = max(v_slope, macroSlope * 0.82) + (fbmNoise(v_worldPos * 0.045) - 0.5) * 0.12;
        float screeTarget = clamp(smoothstep(0.18, 0.42, effSlope) + v_talusMask * 0.85, 0.0, 1.0);
        if (isSlopeStrip && v_crestMask > 0.3) {
            screeTarget *= 0.25; // Keep beveled grass/snow crest lips clean
        }
        screeWeight = heightLerp(screeTarget, surfHeight, screeMat.a, 0.12);
        rgb = mix(rgb, screeMat.rgb, screeWeight);
        surfHeight = mix(surfHeight, screeMat.a, screeWeight);
        detailNxy = mix(detailNxy, (screeDet.rg - 0.5) * 2.0, screeWeight);
        detailSparkle = mix(detailSparkle, screeDet.b, screeWeight);
        detailCavity = mix(detailCavity, screeDet.a, screeWeight);

        // Steep alpine rock band via heightLerp (zero soft airbrushed gradients)
        float rockTarget = (isSlopeStrip && v_crestMask > 0.3)
            ? 0.0
            : smoothstep(0.32, 0.62, effSlope);
        rockWeight = heightLerp(rockTarget, surfHeight, rockMat.a, 0.11);
        rgb = mix(rgb, rockMat.rgb, rockWeight);
        surfHeight = mix(surfHeight, rockMat.a, rockWeight);
        detailNxy = mix(detailNxy, (rockDet.rg - 0.5) * 2.0, rockWeight);
        detailSparkle = mix(detailSparkle, rockDet.b, rockWeight);
        detailCavity = mix(detailCavity, rockDet.a, rockWeight);

        // Unclipping resource deposits (iron = 1, stone = 2 encoded in TileGridPos.z on land tiles)
        if (!isSlopeStrip && v_crestMask > 0.5) {
            vec2 resOrigin = (v_crestMask < 1.5) ? vec2(256.0, 512.0) : vec2(512.0, 512.0);
            vec2 resDetOrigin = (v_crestMask < 1.5) ? vec2(256.0, 256.0) : vec2(512.0, 256.0);
            vec2 resUv = fract(v_worldPos * 0.0135 + vec2(fbmNoise(v_worldPos * 0.03) - 0.5) * 0.18);
            vec4 resCol = sampleCutoutCell(tex, resOrigin, resUv);
            vec4 resDet = sampleCutoutCell(u_detailAtlas, resDetOrigin, resUv);
            float resHeight = resDet.a;
            float noiseOffset = (fbmNoise(v_worldPos * 0.09) - 0.5) * 0.28;
            float resMask = heightLerp(clamp(resCol.a + noiseOffset, 0.0, 1.0), surfHeight, resHeight, 0.10);
            rgb = mix(rgb, resCol.rgb, resMask);
            surfHeight = mix(surfHeight, resHeight, resMask);
            detailNxy = mix(detailNxy, (resDet.rg - 0.5) * 2.0, resMask);
            detailSparkle = mix(detailSparkle, resDet.b, resMask);
        }
    } else if (isCliff) {
        // Unified stratified slate rock on sheer cliff walls
        rockWeight = 1.0;
        float atlasLuma = dot(texcolor.rgb, vec3(0.299, 0.587, 0.114));
        rgb = mix(rockMat.rgb, texcolor.rgb, smoothstep(0.52, 0.78, atlasLuma) * 0.25);
        surfHeight = rockMat.a;
        detailNxy = (rockDet.rg - 0.5) * 2.0;
        detailSparkle = rockDet.b;
        detailCavity = rockDet.a;

        // Phase 3: Beveled crest lip cornice overhang at top of cliff + talus toe skirt at bottom
        if (v_crestMask > 0.01 && v_cliffV < 0.26) {
            float lipFactor = (1.0 - smoothstep(0.04, 0.24, v_cliffV)) * v_crestMask;
            float lipBlend = heightLerp(lipFactor, surfHeight, turfMat.a, 0.12);
            rgb = mix(rgb, turfMat.rgb, lipBlend);
            surfHeight = mix(surfHeight, turfMat.a, lipBlend);
            rockWeight *= (1.0 - lipBlend);
        }
        if (v_talusMask > 0.01 && v_cliffV > 0.68) {
            float toeFactor = smoothstep(0.68, 1.0, v_cliffV) * v_talusMask;
            float toeBlend = heightLerp(toeFactor, surfHeight, screeMat.a, 0.12);
            rgb = mix(rgb, screeMat.rgb, toeBlend);
            screeWeight = max(screeWeight, toeBlend);
        }

        // Vertical cliff cavity AO
        float topAO = mix(0.86, 1.0, smoothstep(0.0, 0.14, v_cliffV));
        float botAO = mix(1.0, 0.72, smoothstep(0.70, 1.0, v_cliffV));
        detailCavity *= topAO * botAO;
    }

    // Drought parched ochre shift on grassy land tiles (skip bare rock)
    if (u_droughtAmount > 0.001 && isLand && rockWeight < 0.85) {
        float greenness = clamp((rgb.g - max(rgb.r, rgb.b)) * 3.2, 0.0, 1.0);
        vec3 parched = vec3(0.76, 0.64, 0.38);
        rgb = mix(rgb, parched, u_droughtAmount * greenness * 0.72 * (1.0 - rockWeight));
    }

    // Biome palette saturation & tint + seasonal tint
    float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
    rgb = mix(vec3(luma), rgb, u_saturation);
    rgb *= u_biomeTint * u_seasonTint;

    // Phase 4: Height-lerp winter snow settling physically in crevices, flat ground & crest cornices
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

    // Phase 5: Distance-Field Basin & Shoreline Pass (ShoreSDF < 0.55 or water tile)
    bool inBasin = isWater || (shoreSDF < 0.55 && !isCliff);
    if (inBasin && !isFoam) {
        float shoreNoise = (fbmNoise(v_worldPos * 0.075) - 0.5) * 0.055;
        float effSDF = shoreSDF + shoreNoise;

        vec2 iceDrift = (u_snowAmount < 0.5) ? vec2(u_time * 4.5, u_time * 2.2) : vec2(0.0);
        vec4 iceMat = sampleMaterialCell(tex, vec2(768.0, 256.0), planarUv * 0.9 + iceDrift);
        vec4 iceDet = sampleDetailCell(vec2(768.0, 0.0), planarUv * 0.9 + iceDrift);

        // Depth absorption: translucent icy teal-slate near shore -> deep charcoal-navy in deep basin
        float depthT = clamp((0.50 - effSDF) / 0.45, 0.0, 1.0);
        vec3 shallowTint = mix(vec3(0.26, 0.45, 0.53), vec3(0.32, 0.50, 0.58), u_snowAmount);
        vec3 deepTint = vec3(0.08, 0.15, 0.22);
        vec3 basinBase = mix(shallowTint, deepTint, smoothstep(0.0, 1.0, depthT));
        vec3 basinSurface = mix(basinBase, basinBase * (iceMat.rgb * 1.85), 0.58);

        // Directional specular glint aligned to sunDir
        vec3 iceN = normalize(vec3((iceDet.rg - 0.5) * 1.4, 1.0));
        vec3 halfVec = normalize(SUN_DIR + vec3(0.0, 0.0, 1.0));
        float spec = pow(max(dot(iceN, halfVec), 0.0), 22.0) * (0.28 + iceDet.b * 0.35);
        basinSurface += vec3(0.85, 0.93, 1.0) * spec * horizonShadow;

        if (isWater) {
            rgb = basinSurface;
            detailNxy = (iceDet.rg - 0.5) * 1.6;
        } else {
            // Smooth shoreline transition into basin
            float waterFill = 1.0 - smoothstep(0.46, 0.52, effSDF);
            rgb = mix(rgb, basinSurface, waterFill * 0.85);
        }

        // Frosty snow-crust / slush shoreline rim band (effSDF in [0.46, 0.54])
        float rimBand = 1.0 - smoothstep(0.0, 0.045, abs(effSDF - 0.50));
        vec3 rimCol = mix(vec3(0.58, 0.54, 0.45), vec3(0.86, 0.92, 0.96), u_snowAmount);
        rgb = mix(rgb, rimCol, rimBand * (0.35 + 0.40 * u_snowAmount));
    }

    // Construct smoothed world-space normal perturbed by tangent-space detail normal
    vec3 baseN = isCliff
        ? normalize(vec3(v_smoothNormalXY * 0.92, 0.42))
        : normalize(vec3(v_smoothNormalXY * 0.65, 1.0));
    vec3 finalN = normalize(baseN + vec3(detailNxy * 0.34, 0.0));

    // Phase 0 Debug inspection modes (u_debugMode 1..5)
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

    // Phase 5: Dual-Temperature Sun & Ambient Bounce Lighting
    float ndotl = clamp(dot(finalN, SUN_DIR) * 0.5 + 0.5, 0.0, 1.0);
    float directLight = clamp(ndotl * horizonShadow * clamp(v_shade, 0.35, 1.18), 0.0, 1.25);

    // Curvature AO darkens cliff toes/gullies and lifts convex ridges
    float aoFactor = mix(0.68, 1.06, smoothstep(0.18, 0.68, curvatureAO)) * mix(0.84, 1.08, detailCavity);
    float ridgeRim = smoothstep(0.58, 0.86, curvatureAO) * 0.11 * horizonShadow;

    // Warm ivory direct key light vs cool slate-blue ambient shadow bounce
    vec3 sunKeyTint = mix(vec3(1.06, 1.01, 0.92), vec3(1.04, 1.00, 0.93), u_snowAmount);
    vec3 coolBounceTint = mix(u_shadowTint, vec3(0.58, 0.66, 0.80), u_snowAmount * 0.75);

    vec3 lighting = mix(coolBounceTint * 0.72 * aoFactor, sunKeyTint * (0.98 + 0.12 * detailSparkle), smoothstep(0.18, 0.92, directLight));
    lighting += vec3(1.02, 1.00, 0.96) * ridgeRim;

    // Phase 6: Macro world-space cloud / albedo variation (+-8% value)
    if (u_hasCloud > 0.5) {
        vec2 cloudUv = fract(v_worldPos * 0.00055 + vec2(u_time * 0.0055, u_time * 0.0022));
        float cloudVal = Texel(u_cloudTex, cloudUv).r;
        lighting *= mix(0.92, 1.08, cloudVal);
    }

    vec3 lit = rgb * lighting;
    return vec4(lit, texcolor.a) * color;
}
#endif
