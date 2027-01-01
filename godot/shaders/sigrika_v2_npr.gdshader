shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

uniform bool use_packed_normal = true;
uniform sampler2D normal_roughness_metallic : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool flip_normal_y = true;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.75;
uniform float roughness_scale : hint_range(0.1, 1.5) = 0.90;
uniform float metallic_scale : hint_range(0.0, 1.5) = 0.85;
uniform float base_roughness : hint_range(0.1, 1.0) = 0.78;

uniform bool use_hair_mask = false;
uniform sampler2D hair_mask_texture : filter_linear_mipmap, repeat_enable;
uniform float hair_spec_strength : hint_range(0.0, 1.5) = 0.35;

uniform bool use_alpha_scissor = false;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.15;

uniform float toon_threshold : hint_range(-0.5, 0.5) = 0.05;
uniform float toon_softness : hint_range(0.01, 0.5) = 0.12;
uniform vec4 shadow_color : source_color = vec4(0.76, 0.72, 0.82, 1.0);
uniform float shadow_strength : hint_range(0.0, 1.0) = 0.42;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.18;
uniform float rim_power : hint_range(1.0, 8.0) = 3.5;

varying float v_hair_mask;

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	if (use_alpha_scissor && tex.a < alpha_scissor_threshold) {
		discard;
	}
	ALBEDO = tex.rgb * albedo_tint.rgb;
	SPECULAR = 0.25;

	if (use_packed_normal) {
		vec4 nrm = texture(normal_roughness_metallic, UV);
		vec2 nxy = nrm.rg * 2.0 - 1.0;
		if (flip_normal_y) {
			nxy.y = -nxy.y;
		}
		float nz = sqrt(max(1.0 - dot(nxy, nxy), 0.001));
		NORMAL_MAP = vec3(nxy * 0.5 + 0.5, nz * 0.5 + 0.5);
		NORMAL_MAP_DEPTH = normal_strength;
		METALLIC = clamp(nrm.b * metallic_scale, 0.0, 0.85);
		ROUGHNESS = clamp(nrm.a * roughness_scale, 0.22, 0.96);
	} else {
		METALLIC = 0.0;
		ROUGHNESS = base_roughness;
	}

	v_hair_mask = use_hair_mask ? texture(hair_mask_texture, UV).g : 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float ramp = smoothstep(toon_threshold - toon_softness, toon_threshold + toon_softness, ndl) * ATTENUATION;
	vec3 shade = mix(shadow_color.rgb * shadow_strength, vec3(1.0), ramp);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * shade * (1.0 / PI);

	vec3 half_vec = normalize(LIGHT + VIEW);
	float ndh = max(dot(NORMAL, half_vec), 0.0);
	float spec = use_hair_mask
		? pow(ndh, 24.0) * v_hair_mask * hair_spec_strength * ramp
		: pow(ndh, mix(12.0, 48.0, 1.0 - ROUGHNESS)) * (0.08 + METALLIC * 0.45) * ramp;

	float fresnel = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), rim_power);
	vec3 rim = LIGHT_COLOR * fresnel * rim_strength * ramp;
	SPECULAR_LIGHT += LIGHT_COLOR * spec + rim * (1.0 / PI);
}
