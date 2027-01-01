shader_type spatial;
render_mode cull_back;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D face_sdf_texture : filter_linear_mipmap, repeat_disable;
uniform vec4 albedo_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

uniform vec3 head_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 head_right = vec3(-1.0, 0.0, 0.0);
uniform bool flip_sdf_x = false;

uniform float sdf_softness : hint_range(0.01, 0.3) = 0.06;
uniform vec4 shadow_color : source_color = vec4(0.90, 0.78, 0.76, 1.0);
uniform float shadow_strength : hint_range(0.0, 1.0) = 0.50;
uniform float shadow_receive_strength : hint_range(0.0, 1.0) = 0.30;
uniform float skin_roughness : hint_range(0.5, 1.0) = 0.90;

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	ALBEDO = tex.rgb * albedo_tint.rgb;
	ROUGHNESS = skin_roughness;
	METALLIC = 0.0;
	SPECULAR = 0.12;
}

void light() {
	vec3 light_world = normalize((INV_VIEW_MATRIX * vec4(LIGHT, 0.0)).xyz);
	vec3 fwd = normalize(vec3(head_forward.x, 0.0, head_forward.z));
	vec3 right = normalize(vec3(head_right.x, 0.0, head_right.z));

	float f_dot = dot(light_world, fwd);
	float r_dot = dot(light_world, right);
	float h_len = length(vec2(r_dot, f_dot));
	float f_norm = (h_len > 0.001) ? (f_dot / h_len) : 1.0;

	bool mirror = flip_sdf_x ? (r_dot > 0.0) : (r_dot < 0.0);
	vec2 sdf_uv = vec2(mirror ? (1.0 - UV.x) : UV.x, UV.y);
	float sdf = texture(face_sdf_texture, sdf_uv).r;

	float threshold = 1.0 - clamp(f_norm * 0.5 + 0.5, 0.0, 1.0);
	float sdf_lit = smoothstep(threshold - sdf_softness, threshold + sdf_softness, sdf);
	float ext_shadow = mix(1.0, ATTENUATION, shadow_receive_strength);
	float lit = sdf_lit * ext_shadow;

	vec3 shade = mix(shadow_color.rgb * shadow_strength, vec3(1.0), lit);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * shade * (1.0 / PI);
}
