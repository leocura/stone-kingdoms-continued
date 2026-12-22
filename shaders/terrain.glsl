#pragma language glsl3

varying vec2 v_uvoff;
varying vec2 v_imgdim;
varying vec2 v_quaddim;
varying float v_shade;
varying vec2 v_maskuv;
varying vec3 v_meta; // x = tileType (0=LAND, 1=WATER, 2=CLIFF, 3=SLOPE, 4=FOAM, 5=TRANSITION), y = faceSkew, z = steepness
varying vec2 v_worldPos;
varying float v_cliffV;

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
attribute vec4 CornerHeights;
// Smooth per-corner vertex lighting (sTop, sRight, sBottom, sLeft); falls back to ImageShade if <= 0
attribute vec4 CornerShades;

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    v_uvoff = UVOffset;
    v_imgdim = ImageDim;
    v_quaddim = QuadDim;
    v_shade = ImageShade;
    v_maskuv = MaskUVOffset;
    v_meta = TileMeta;
    v_cliffV = vertex_position.y;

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
        if (localUnit.y < 0.25) {
            hDisp = CornerHeights.x; // Top
            if (CornerShades.x > 0.001) cShade = CornerShades.x;
        } else if (localUnit.x > 0.75) {
            hDisp = CornerHeights.y; // Right
            if (CornerShades.y > 0.001) cShade = CornerShades.y;
        } else if (localUnit.y > 0.75) {
            hDisp = CornerHeights.z; // Bottom
            if (CornerShades.z > 0.001) cShade = CornerShades.z;
        } else {
            hDisp = CornerHeights.w; // Left
            if (CornerShades.w > 0.001) cShade = CornerShades.w;
        }
        v_shade = cShade;
        vertex_position.xy = localUnit * qdim;
        vertex_position.y -= hDisp;
    } else if (abs(TileMeta.y) > 0.5) {
        // Cliff/lip/base face conforming seamlessly to upper & lower corner heights
        float hTop = mix(CornerHeights.x, CornerHeights.y, localUnit.x);
        float hBot = mix(CornerHeights.z, CornerHeights.w, localUnit.x);
        float hCur = mix(hTop, hBot, localUnit.y);
        vertex_position.x = localUnit.x * qdim.x;
        // Isometric diagonal edge slope: left face slopes down-right (+x*8), right face slopes up-right (+(1-x)*8)
        float diagY = (TileMeta.y < -0.5) ? (localUnit.x * 8.0) : ((1.0 - localUnit.x) * 8.0);
        vertex_position.y = diagY - hCur;
        // Override v_quaddim.y with actual vertical span for seamless vertical strata tiling
        v_quaddim.y = max(1.0, abs(hTop - hBot));
    } else {
        // Vertical outer corner ridge strip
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

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    float tileType = v_meta.x;
    float steepness = v_meta.z;
    vec2 localPx;

    bool isWater = (tileType > 0.5 && tileType < 1.5);
    bool isCliff = (tileType > 1.5 && tileType < 2.5);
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

    // Subtle animated specular glints on water
    if (isWater) {
        float g1 = sin(v_worldPos.x * 0.27 + u_time * 2.8) * cos(v_worldPos.y * 0.31 - u_time * 1.9);
        float glint = smoothstep(0.84, 0.99, g1) * 0.18;
        rgb += vec3(glint * 0.75, glint * 0.92, glint);
    }

    // Macro-scale world-space painterly landscape variation (breaks up 32x16 tile repetition)
    if (isLand) {
        float macro = fbmNoise(v_worldPos * 0.011) - 0.5;
        float midDetail = fbmNoise(v_worldPos * 0.032) - 0.5;
        float valShift = 1.0 + macro * 0.14 + midDetail * 0.06;
        // Subtle warm-olive vs cool-meadow hue drift across broad terrain patches
        vec3 warmShift = vec3(1.0 + macro * 0.05, 1.0 + macro * 0.02, 1.0 - macro * 0.06);
        rgb *= valShift * warmShift;
    } else if (isCliff) {
        // World-space rock weathering & sedimentary strata breakup (eliminates 32px vertical wallpaper tiling)
        float strataBreak = fbmNoise(v_worldPos * vec2(0.022, 0.048)) - 0.5;
        float rockGrit = fbmNoise(v_worldPos * 0.13) - 0.5;
        float weather = 1.0 + strataBreak * 0.24 + rockGrit * 0.12;
        vec3 rockWarmth = vec3(1.0 + strataBreak * 0.06, 1.0 + strataBreak * 0.02, 1.0 - strataBreak * 0.05);
        // Vertical ambient occlusion: subtle lip overhang shadow at top + grounded base shadow at bottom
        float topAO = mix(0.84, 1.0, smoothstep(0.0, 0.14, v_cliffV));
        float botAO = mix(1.0, 0.72, smoothstep(0.68, 1.0, v_cliffV));
        rgb *= weather * rockWarmth * topAO * botAO;
    }

    // Drought parched ochre shift on grassy land tiles
    if (u_droughtAmount > 0.001 && isLand) {
        float greenness = clamp((rgb.g - max(rgb.r, rgb.b)) * 3.2, 0.0, 1.0);
        vec3 parched = vec3(0.76, 0.64, 0.38);
        rgb = mix(rgb, parched, u_droughtAmount * greenness * 0.75);
    }

    // Biome palette saturation & tint + seasonal tint
    float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
    rgb = mix(vec3(luma), rgb, u_saturation);
    rgb *= u_biomeTint * u_seasonTint;

    // Organic painterly winter snowdrifts (zero polka-dot grid!) on flat & rolling hills;
    // steep rock cliffs (isCliff / steepness >= 0.95) stay bare dark rock.
    if (u_snowAmount > 0.001 && isLand && steepness < 0.95) {
        float drift = fbmNoise(v_worldPos * 0.028);
        float grain = fbmNoise(v_worldPos * 0.14);
        // Use smoothly interpolated hill shading (Gouraud v_shade) to thin snow organically on steep slopes
        // without per-tile diamond seams; gentle 1-2 unit mounds stay seamlessly snow-covered.
        float smoothSlope = clamp(abs(v_shade - 1.0) * 2.2, 0.0, 0.65);
        float snowMask = smoothstep(0.18, 0.78, u_snowAmount * 1.15 + (drift - 0.5) * 0.42 - smoothSlope * 0.40);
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
