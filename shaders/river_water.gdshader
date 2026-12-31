shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform vec4 deep_water : source_color = vec4(0.035, 0.20, 0.27, 1.0);
uniform vec4 shallow_water : source_color = vec4(0.12, 0.43, 0.50, 1.0);
uniform float wave_height = 0.045;
uniform float flow_speed = 0.85;

void vertex() {
    float flow_a = sin(UV.y * 8.0 + TIME * flow_speed + UV.x * 4.0);
    float flow_b = cos(UV.y * 13.0 - TIME * flow_speed * 0.72 + UV.x * 7.0);
    VERTEX.y += flow_a * wave_height + flow_b * wave_height * 0.34;
}

void fragment() {
    float ripples = 0.5 + 0.5 * sin(UV.y * 42.0 + TIME * 2.1 + sin(UV.x * 18.0 + TIME));
    float bands = 0.5 + 0.5 * cos(UV.y * 15.0 - TIME * 1.35 + UV.x * 8.0);
    vec3 water_color = mix(deep_water.rgb, shallow_water.rgb, 0.32 + ripples * 0.30 + bands * 0.10);
    ALBEDO = water_color;
    METALLIC = 0.08;
    ROUGHNESS = 0.19;
    SPECULAR = 0.85;
    EMISSION = water_color * (0.035 + ripples * 0.025);
}
