shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform float palette_levels : hint_range(3.0, 8.0, 1.0) = 5.0;
uniform float dither_amount : hint_range(0.0, 0.5) = 0.22;

void fragment() {
	vec3 source = texture(screen_texture, SCREEN_UV).rgb;
	float px = mod(floor(FRAGCOORD.x), 2.0);
	float py = mod(floor(FRAGCOORD.y), 2.0);
	float threshold = 0.0;
	if (px < 1.0) {
		threshold = py < 1.0 ? 0.0 : 0.5;
	} else {
		threshold = py < 1.0 ? 0.75 : 0.25;
	}
	vec3 stepped = floor(clamp(source * palette_levels + (threshold - 0.5) * dither_amount, vec3(0.0), vec3(palette_levels)) + 0.5) / palette_levels;
	COLOR = vec4(stepped, 1.0);
}
