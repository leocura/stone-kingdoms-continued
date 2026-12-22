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

uniform float u_time;
uniform vec3 u_biomeTint;
uniform float u_saturation;
uniform vec3 u_seasonTint;
uniform float u_snowAmount;
uniform float u_droughtAmount;
uniform vec3 u_shadowTint;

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
        // Works identically for both Top-Bottom (DIAMOND_VERTS) and Left-Right (DIAMOND_VERTS_ALT) split strips.
        float hDisp = 0.0;
        float cShade = ImageShade;
        float cSlope = TileMeta.z;
        if (localUnit.y < 0.25) {
            hDisp = CornerHeights.x; // Top
            if (CornerShades.x > 0.001) cShade = CornerShades.x;
            cSlope = CornerSlopes.x;
        } else if (localUnit.x > 0.75) {
            hDisp = CornerHeights.y; // Right
            if (CornerShades.y > 0.001) cShade = CornerShades.y;
            cSlope = CornerSlopes.y;
        } else if (localUnit.y > 0.75) {
            hDisp = CornerHeights.z; // Bottom
            if (CornerShades.z > 0.001) cShade = CornerShades.z;
            cSlope = CornerSlopes.z;
        } else {
            hDisp = CornerHeights.w; // Left
            if (CornerShades.w > 0.001) cShade = CornerShades.w;
            cSlope = CornerSlopes.w;
        }
        v_shade = cShade;
        v_elevation = hDisp;
        v_slope = cSlope;
        vertex_position.xy = localUnit * qdim;
        vertex_position.y -= hDisp;
    } else if (abs(TileMeta.y) > 0.5) {
        // Sheer cliff/lip/base face conforming seamlessly to upper & lower corner heights
        float hTop = mix(CornerHeights.x, CornerHeights.y, localUnit.x);
        float hBot = mix(CornerHeights.z, CornerHeights.w, localUnit.x);
        float hCur = mix(hTop, hBot, localUnit.y);
        v_elevation = hCur;
        v_slope = (tileType > 2.5 && TileMeta.z < 0.8) ? 0.15 : 1.0;
        vertex_position.x = localUnit.x * qdim.x;
        // Isometric diagonal edge slope: left face slopes down-right (+x*8), right face slopes up-right (+(1-x)*8)
        float diagY = (TileMeta.y < -0.5) ? (localUnit.x * 8.0) : ((1.0 - localUnit.x) * 8.0);
        vertex_position.y = diagY - hCur;
        // Override v_quaddim.y with actual vertical span for seamless vertical strata tiling
        v_quaddim.y = max(1.0, abs(hTop - hBot));
    } else {
        // Vertical outer corner ridge strip
        v_elevation = mix(CornerHeights.x, CornerHeights.z, localUnit.y);
        v_slope = 1.0;
        vertex_position.xy = localUnit * qdim;
    }

    vertex_position.xy += InstancePosition.xy;
    v_worldPos = vertex_position.xy;
    vertex_position.z = 1.0 - InstancePosition.z;
    return transform_projection * vertex_position;
}
#endif

#ifdef PIXEL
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

// Lightweight 2D Voronoi rock-facet heightfield (returns vec3(f1, edgeDist = f2 - f1, cellId))
vec3 voronoiRock(vec2 p)
{
    vec2 n = floor(p);
    vec2 f = fract(p);
    float f1 = 8.0;
    float f2 = 8.0;
    float cid = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = vec2(
                hash21(n + g),
                hash21(n + g + vec2(37.2, 17.9))
            );
            vec2 r = g + o * 0.85 - f;
            float d = dot(r, r);
            if (d < f1) {
                f2 = f1;
                f1 = d;
                cid = o.x;
            } else if (d < f2) {
                f2 = d;
            }
        }
    }
    float s1 = sqrt(f1);
    float s2 = sqrt(f2);
    return vec3(s1, s2 - s1, cid);
}

// Ridged multifractal rock crag height for directional normal perturbation
float rockHeight(vec2 p)
{
    float n1 = 1.0 - abs(valueNoise(p * vec2(0.085, 0.145)) * 2.0 - 1.0);
    float n2 = 1.0 - abs(valueNoise(p * vec2(0.19, 0.31) + vec2(13.7, 29.3)) * 2.0 - 1.0);
    float strata = sin(p.y * 0.38 + (valueNoise(p * 0.05) - 0.5) * 3.2) * 0.5 + 0.5;
    return n1 * 0.48 + n2 * 0.27 + strata * 0.25;
}

// Unified world-space geological rock synthesis (shared by R3 steep slopes and R2 sheer cliffs).
// Uses combined horizontal projection (worldX + worldY) x elevation so N-S and E-W slopes never stretch.
vec3 sampleGeologicalRock(vec2 worldPos, float elevation, out float strataShelf, out float cragShade)
{
    // Isometric-balanced horizontal axis avoids vertical ribbon stretching on N-S faces
    float horiz = worldPos.x * 0.52 + worldPos.y * 0.38;
    vec2 rockCoord = vec2(horiz, elevation * 1.12);

    // Domain warp breaks up geometric regularity into natural fractured strata
    float warpX = (fbmNoise(rockCoord * 0.032 + vec2(4.2, 9.1)) - 0.5) * 16.0;
    float warpY = (fbmNoise(rockCoord * 0.028 + vec2(19.7, 3.4)) - 0.5) * 12.0;
    vec2 warped = rockCoord + vec2(warpX, warpY);

    // Directional finite-difference crag normal from ridged rock heightfield (sun from upper-right)
    float hC = rockHeight(warped);
    float hR = rockHeight(warped + vec2(2.4, 0.0));
    float hU = rockHeight(warped + vec2(0.0, 2.2));
    float dX = (hC - hR) * 2.6;
    float dY = (hC - hU) * 2.4;

    // Subtle domain-warped Voronoi rock planes (no cartoon black cobblestone outlines!)
    vec3 vor = voronoiRock(warped * vec2(0.045, 0.095));
    float planeTilt = (vor.z - 0.5) * 0.28;
    // Broken intermittent vertical/diagonal rock crevices (gated by noise so cracks break naturally)
    float crackMask = smoothstep(0.42, 0.72, fbmNoise(warped * 0.075));
    float fissure = mix(1.0, smoothstep(0.015, 0.11, vor.y), crackMask * 0.58);

    // Horizontal sedimentary strata shelves & recessed grooves
    float strataWave = sin(warped.y * 0.44 + (vor.z - 0.5) * 1.4);
    strataShelf = smoothstep(0.30, 0.85, strataWave);
    float strataGroove = smoothstep(-0.85, -0.30, strataWave);

    // Painterly micro-chisel pixel grain matching the 32x16 atlas aesthetic
    float pixelGrain = valueNoise(floor(rockCoord * 0.85)) - 0.5;
    float macro = fbmNoise(rockCoord * 0.018) - 0.5;

    // Combine directional crag normal + strata shelf + Voronoi plane tilt
    cragShade = clamp(0.96 + dX * 0.45 + dY * 0.35 + planeTilt + strataShelf * 0.14 - (1.0 - strataGroove) * 0.12, 0.58, 1.32);

    // Warm slate/limestone palette matching build_terrain_atlas.py cliff strata
    vec3 rockDark = vec3(0.25, 0.23, 0.20);
    vec3 rockMid = vec3(0.41, 0.37, 0.32);
    vec3 rockLight = vec3(0.57, 0.52, 0.45);

    float tone = clamp(0.38 + hC * 0.34 + strataShelf * 0.16 + pixelGrain * 0.18, 0.0, 1.0);
    vec3 rockCol = mix(rockDark, rockMid, smoothstep(0.0, 0.55, tone));
    rockCol = mix(rockCol, rockLight, smoothstep(0.45, 1.0, tone));

    vec3 mineralTint = vec3(1.0 + macro * 0.09, 1.0 + macro * 0.04, 1.0 - macro * 0.07);
    rockCol *= mineralTint * cragShade * fissure;
    return rockCol;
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
        // Vertically tileable cliff strata strip
        localPx = vec2(texture_coords.x * v_imgdim.x, mod(texture_coords.y * v_quaddim.y, v_imgdim.y));
    } else if (isWater) {
        // Animated water: dual-frequency sinusoidal UV shimmer
        vec2 basePx = texture_coords * v_imgdim;
        float w1 = sin(v_worldPos.x * 0.14 + v_worldPos.y * 0.09 + u_time * 2.2);
        float w2 = cos(v_worldPos.x * 0.08 - v_worldPos.y * 0.19 - u_time * 1.5);
        vec2 shimmer = vec2((w1 + w2) * 0.85, (w1 - w2) * 0.45);
        localPx = basePx + shimmer;
    } else {
        localPx = texture_coords * v_imgdim;
    }

    vec2 maxUv = max(v_uvoff, v_uvoff + v_imgdim - vec2(1.0));
    ivec2 textr = ivec2(clamp(floor(v_uvoff + localPx), v_uvoff, maxUv));
    vec4 texcolor = texelFetch(tex, textr, 0);

    // Watertight diamond coverage: DIAMOND_VERTS already defines the exact diamond geometry,
    // so nudge any 1-px rasterization edge sample inward to prevent pinholes on sloped hills.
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
            // World-space organic breakup so adjacent biome borders never look stamped
            float edgeNoise = fbmNoise(v_worldPos * 0.12) - 0.5;
            mAlpha = clamp(mAlpha + edgeNoise * 0.34, 0.0, 1.0);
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

    vec3 rgb = texcolor.rgb;
    float strataShelf = 0.0;
    float cragShade = 1.0;
    float rockMask = 0.0;

    // Subtle animated specular glints on water
    if (isWater) {
        float g1 = sin(v_worldPos.x * 0.27 + u_time * 2.8) * cos(v_worldPos.y * 0.31 - u_time * 1.9);
        float glint = smoothstep(0.84, 0.99, g1) * 0.18;
        rgb += vec3(glint * 0.75, glint * 0.92, glint);
    }

    // Macro-scale world-space painterly landscape variation + Pass C8b geological rock & scree
    if (isLand) {
        float macro = fbmNoise(v_worldPos * 0.011) - 0.5;
        float midDetail = fbmNoise(v_worldPos * 0.032) - 0.5;
        float valShift = 1.0 + macro * 0.14 + midDetail * 0.06;
        vec3 warmShift = vec3(1.0 + macro * 0.05, 1.0 + macro * 0.02, 1.0 - macro * 0.06);
        rgb *= valShift * warmShift;

        // Pass C8b: Slope-driven grass -> scree -> elevation-projected geological rock (R3 steep slopes)
        if (!isSlopeStrip && v_slope > 0.10) {
            float slopePerturb = (fbmNoise(v_worldPos * 0.045) - 0.5) * 0.16;
            float effSlope = v_slope + slopePerturb;

            // Intermediate scree/talus dirt apron (#5a4e40..#706251) between grass and bare rock
            float screeIn = smoothstep(0.18, 0.34, effSlope);
            if (screeIn > 0.001) {
                float screeGrit = valueNoise(floor(v_worldPos * 0.75)) * 0.55 + fbmNoise(v_worldPos * 0.16) * 0.45;
                vec3 screeCol = mix(vec3(0.353, 0.306, 0.251), vec3(0.439, 0.384, 0.318), screeGrit);
                rgb = mix(rgb, screeCol, screeIn * 0.85);
            }

            // Steep alpine rock band (> 0.28..0.58) sampled in world-space x elevation (zero UV stretch!)
            rockMask = smoothstep(0.28, 0.58, effSlope);
            if (rockMask > 0.001) {
                vec3 geoRock = sampleGeologicalRock(v_worldPos, v_elevation, strataShelf, cragShade);
                rgb = mix(rgb, geoRock, rockMask);
            }
        }
    } else if (isCliff) {
        // Unified world-space geological rock & crag normal shading on sheer cliff walls (R2)
        vec3 geoRock = sampleGeologicalRock(v_worldPos, v_elevation, strataShelf, cragShade);
        float atlasLuma = dot(rgb, vec3(0.299, 0.587, 0.114));
        vec3 cliffMod = mix(rgb * clamp(cragShade, 0.72, 1.18), geoRock, 0.46);
        // Retain bright metallic/iron accents if present in atlas swatch
        rgb = mix(cliffMod, rgb * clamp(cragShade, 0.78, 1.14), smoothstep(0.48, 0.72, atlasLuma) * 0.35);

        // Vertical ambient occlusion: lip overhang shadow at top + grounded base shadow at bottom
        float topAO = mix(0.84, 1.0, smoothstep(0.0, 0.14, v_cliffV));
        float botAO = mix(1.0, 0.72, smoothstep(0.68, 1.0, v_cliffV));
        rgb *= topAO * botAO;
    }

    // Drought parched ochre shift on grassy land tiles (skip bare rock)
    if (u_droughtAmount > 0.001 && isLand && rockMask < 0.85) {
        float greenness = clamp((rgb.g - max(rgb.r, rgb.b)) * 3.2, 0.0, 1.0);
        vec3 parched = vec3(0.76, 0.64, 0.38);
        rgb = mix(rgb, parched, u_droughtAmount * greenness * 0.75 * (1.0 - rockMask));
    }

    // Biome palette saturation & tint + seasonal tint
    float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
    rgb = mix(vec3(luma), rgb, u_saturation);
    rgb *= u_biomeTint * u_seasonTint;

    // Organic painterly winter snowdrifts on flat & rolling hills (plus grass cliff lips);
    // steep rocky slopes shed snow naturally while horizontal strata shelves catch thin snow ledges.
    if (u_snowAmount > 0.001 && isLand && steepness < 0.95) {
        float drift = fbmNoise(v_worldPos * 0.028);
        float grain = fbmNoise(v_worldPos * 0.14);
        float slopePenalty = smoothstep(0.20, 0.56, v_slope) * 0.82;
        float shelfCatch = strataShelf * smoothstep(0.24, 0.52, v_slope) * 0.26;
        float shadeSlope = clamp(abs(v_shade - 1.0) * 1.4, 0.0, 0.35);
        float snowSignal = u_snowAmount * 1.15 + (drift - 0.5) * 0.42 - slopePenalty - shadeSlope * 0.25 + shelfCatch;
        float snowMask = smoothstep(0.18, 0.78, snowSignal);
        vec3 snowCol = mix(vec3(0.84, 0.89, 0.94), vec3(0.95, 0.97, 0.99), grain);
        rgb = mix(rgb, snowCol, snowMask * 0.88);
    }

    // Cool blue-violet ambient shadow tinting + smooth Gouraud directional hill lighting
    float shade = clamp(v_shade, 0.32, 1.18);
    float shadowMix = clamp(1.0 - shade, 0.0, 1.0);
    vec3 shadowCol = mix(vec3(1.0), u_shadowTint, shadowMix);
    vec3 lit = rgb * shadowCol * shade;

    return vec4(lit, texcolor.a) * color;
}
#endif
