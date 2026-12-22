#pragma language glsl3

varying vec2 v_uvoff;
varying vec2 v_imgdim;
varying vec2 v_quaddim;
varying float v_shade;
varying vec2 v_maskuv;
varying vec3 v_meta; // x = tileType (0=LAND, 1=WATER, 2=CLIFF, 3=SLOPE, 4=FOAM, 5=TRANSITION), y = faceSkew, z = slopeFlag
varying vec2 v_worldPos;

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

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    v_uvoff = UVOffset;
    v_imgdim = ImageDim;
    v_quaddim = QuadDim;
    v_shade = ImageShade;
    v_maskuv = MaskUVOffset;
    v_meta = TileMeta;

    vec2 qdim = QuadDim;
    if (abs(qdim.x) < 0.0001) {
        qdim.x = ImageDim.x;
    }
    if (abs(qdim.y) < 0.0001) {
        qdim.y = ImageDim.y;
    }

    vec2 localUnit = vertex_position.xy;
    vertex_position.xy = localUnit * qdim;

    // 2:1 isometric diagonal shear for left (-1) and right (+1) cliff/slope faces
    if (TileMeta.y < -0.5) {
        vertex_position.y += localUnit.x * 8.0;
    } else if (TileMeta.y > 0.5) {
        vertex_position.y += (1.0 - localUnit.x) * 8.0;
    }

    vertex_position.xy += InstancePosition.xy;
    v_worldPos = vertex_position.xy;
    vertex_position.z = 1.0 - InstancePosition.z;
    return transform_projection * vertex_position;
}
#endif

#ifdef PIXEL
float bayer4x4(vec2 p)
{
    int x = int(mod(floor(p.x), 4.0));
    int y = int(mod(floor(p.y), 4.0));
    int idx = y * 4 + x;
    if (idx == 0) return 0.0 / 16.0;
    if (idx == 1) return 8.0 / 16.0;
    if (idx == 2) return 2.0 / 16.0;
    if (idx == 3) return 10.0 / 16.0;
    if (idx == 4) return 12.0 / 16.0;
    if (idx == 5) return 4.0 / 16.0;
    if (idx == 6) return 14.0 / 16.0;
    if (idx == 7) return 6.0 / 16.0;
    if (idx == 8) return 3.0 / 16.0;
    if (idx == 9) return 11.0 / 16.0;
    if (idx == 10) return 1.0 / 16.0;
    if (idx == 11) return 9.0 / 16.0;
    if (idx == 12) return 15.0 / 16.0;
    if (idx == 13) return 7.0 / 16.0;
    if (idx == 14) return 13.0 / 16.0;
    return 5.0 / 16.0;
}

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    float tileType = v_meta.x;
    float slopeFlag = v_meta.z;
    vec2 localPx;

    bool isWater = (tileType > 0.5 && tileType < 1.5);
    bool isCliff = (tileType > 1.5 && tileType < 2.5);
    bool isFoam = (tileType > 3.5 && tileType < 4.5);
    bool isFlatLand = (slopeFlag < 0.5) && (!isWater) && (!isFoam) && (!isCliff);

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

    // Keep exact diamond cutout silhouette for water even with shimmer offset
    if (isWater) {
        ivec2 origCoord = ivec2(clamp(floor(v_uvoff + texture_coords * v_imgdim), v_uvoff, maxUv));
        texcolor.a = texelFetch(tex, origCoord, 0).a;
    }

    if (v_maskuv.x >= 0.0) {
        vec2 maskMax = v_maskuv + vec2(31.0, 15.0);
        ivec2 maskCoord = ivec2(clamp(floor(v_maskuv + texture_coords * vec2(32.0, 16.0)), v_maskuv, maskMax));
        vec4 maskSample = texelFetch(tex, maskCoord, 0);
        texcolor.a *= maskSample.a;
    }

    if (isFoam) {
        // Pulsing shoreline foam
        float pulse = 0.72 + 0.28 * sin(u_time * 2.6 + v_worldPos.x * 0.11 + v_worldPos.y * 0.07);
        texcolor.a *= pulse;
        if (texcolor.a < 0.22) {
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

    // Drought parched ochre shift on grassy land tiles
    if (u_droughtAmount > 0.001 && !isWater && !isFoam && !isCliff) {
        float greenness = clamp((rgb.g - max(rgb.r, rgb.b)) * 3.2, 0.0, 1.0);
        vec3 parched = vec3(0.76, 0.64, 0.38);
        rgb = mix(rgb, parched, u_droughtAmount * greenness * 0.75);
    }

    // Biome palette saturation & tint + seasonal tint
    float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
    rgb = mix(vec3(luma), rgb, u_saturation);
    rgb *= u_biomeTint * u_seasonTint;

    // Winter pixel-dithered snow cap on flat tops (slopeFlag == 0), keeping steep cliff faces dark rock
    if (u_snowAmount > 0.001 && isFlatLand) {
        float threshold = bayer4x4(v_worldPos);
        float snowNoise = 0.08 * sin(v_worldPos.x * 0.17 + v_worldPos.y * 0.13);
        if ((u_snowAmount + snowNoise) > threshold) {
            vec3 snowCol = vec3(0.90, 0.94, 0.98);
            rgb = mix(rgb, snowCol, 0.82);
        }
    }

    // Cool blue-violet ambient shadow tinting instead of neutral gray multiplication
    float shade = clamp(v_shade, 0.25, 1.15);
    float shadowMix = clamp(1.0 - shade, 0.0, 1.0);
    vec3 shadowCol = mix(vec3(1.0), u_shadowTint, shadowMix);
    vec3 lit = rgb * shadowCol * shade;

    return vec4(lit, texcolor.a) * color;
}
#endif
