extern vec2 screen;
extern float steps;

const int MAX_BLUR_STEPS = 32;

vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 pixel_coords) {
	vec2 safeScreen = max(screen, vec2(1.0, 1.0));
	vec2 pSize = vec2(1.0 / safeScreen.x, 1.0 / safeScreen.y);
	float clampedSteps = clamp(floor(steps + 0.5), 0.0, float(MAX_BLUR_STEPS));
	vec4 col = Texel(texture, texture_coords);
	for (int i = 1; i <= MAX_BLUR_STEPS; i++) {
		float fi = float(i);
		if (fi > clampedSteps) {
			break;
		}
		col = col + Texel(texture, vec2(texture_coords.x - pSize.x * fi, texture_coords.y));
		col = col + Texel(texture, vec2(texture_coords.x + pSize.x * fi, texture_coords.y));
	}
	col = col / (clampedSteps * 2.0 + 1.0);
	return vec4(col.r, col.g, col.b, 1.0);
}