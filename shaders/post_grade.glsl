#pragma language glsl3

uniform Image u_lutTex;
uniform float u_hasLut;
uniform float u_lutStrength;
uniform vec3 u_hazeColor;
uniform float u_hazeStrength;
uniform float u_exposure;

vec3 acesFilmic(vec3 x)
{
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// Sample a 256x16 (16x16x16) horizontal 3D strip LUT with linear blue-slice interpolation
vec3 sampleStripLUT(Image lutTex, vec3 col)
{
    const float size = 16.0;
    vec3 c = clamp(col, 0.0, 1.0);
    float blueScaled = c.b * (size - 1.0);
    float slice0 = floor(blueScaled);
    float slice1 = min(size - 1.0, slice0 + 1.0);
    float frac = blueScaled - slice0;

    float u0 = (slice0 * size + c.r * (size - 1.0) + 0.5) / (size * size);
    float u1 = (slice1 * size + c.r * (size - 1.0) + 0.5) / (size * size);
    float v = (c.g * (size - 1.0) + 0.5) / size;

    vec3 s0 = Texel(lutTex, vec2(u0, v)).rgb;
    vec3 s1 = Texel(lutTex, vec2(u1, v)).rgb;
    return mix(s0, s1, frac);
}

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
    vec4 src = Texel(tex, texture_coords);
    vec3 rgb = src.rgb;

    // Gentle ACES-like filmic tone-mapping curve preserving luminous snow detail without clipping to #FFFFFF
    float expScale = (u_exposure > 0.01) ? u_exposure : 1.04;
    vec3 filmed = acesFilmic(rgb * expScale);
    // Blend 65% filmic + 35% linear to keep classic painterly midtone fidelity while taming bright highlights
    rgb = mix(rgb, filmed, 0.65);

    // Seasonal 16x16x16 3D strip LUT lookup
    if (u_hasLut > 0.5 && u_lutStrength > 0.001) {
        vec3 graded = sampleStripLUT(u_lutTex, rgb);
        rgb = mix(rgb, graded, clamp(u_lutStrength, 0.0, 1.0));
    }

    // Subtle far-top atmospheric haze (2-4%) for isometric depth separation
    float topGrad = smoothstep(0.45, 0.0, texture_coords.y);
    float hazeAmt = clamp(u_hazeStrength, 0.0, 0.08) * topGrad;
    rgb = mix(rgb, u_hazeColor, hazeAmt);

    return vec4(rgb, src.a) * color;
}
