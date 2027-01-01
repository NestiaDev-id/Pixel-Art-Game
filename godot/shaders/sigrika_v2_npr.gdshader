shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx, ambient_light_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float saturation : hint_range(0.5, 2.0) = 1.18;
uniform float contrast : hint_range(0.5, 2.0) = 1.08;
uniform float albedo_gamma : hint_range(0.5, 2.0) = 1.08;

uniform bool use_packed_normal = true;
uniform sampler2D normal_roughness_metallic : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool flip_normal_y = true;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.65;
uniform float roughness_scale : hint_range(0.1, 1.5) = 0.92;
uniform float metallic_scale : hint_range(0.0, 1.5) = 0.65;
uniform float base_roughness : hint_range(0.1, 1.0) = 0.78;

uniform bool use_hair_mask = false;
uniform sampler2D hair_mask_texture : filter_linear_mipmap, repeat_enable;
uniform float hair_gloss_strength : hint_range(0.0, 2.0) = 0.65;
uniform vec4 hair_gloss_color : source_color = vec4(1.0, 0.88, 0.72, 1.0);

uniform bool use_alpha_scissor = false;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.15;

uniform float toon_threshold : hint_range(-0.5, 0.5) = 0.05;
uniform float toon_softness : hint_range(0.01, 0.5) = 0.10;
uniform vec4 shadow_tint : source_color = vec4(0.76, 0.68, 0.84, 1.0);
uniform float shadow_strength : hint_range(0.0, 1.0) = 0.52;
uniform float shadow_receive_strength : hint_range(0.0, 1.0) = 0.50;
uniform float ambient_strength : hint_range(0.0, 1.0) = 0.28;
uniform float direct_light_scale : hint_range(0.2, 1.5) = 0.78;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.20;
uniform float rim_power : hint_range(1.0, 8.0) = 3.2;
uniform vec4 rim_color : source_color = vec4(1.0, 0.94, 0.85, 1.0);

varying float v_hair_mask;

vec3 grade_anime_color(vec3 col, float sat, float cont, float gam) {
	col = pow(max(col, vec3(0.0001)), vec3(gam));
	col = max((col - vec3(0.20)) * cont + vec3(0.20), vec3(0.0));
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(vec3(luma), col, sat);
	return clamp(col, vec3(0.0), vec3(1.15));
}

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	if (use_alpha_scissor && tex.a < alpha_scissor_threshold) {
		discard;
	}
	vec3 graded = grade_anime_color(tex.rgb * albedo_tint.rgb, saturation, contrast, albedo_gamma);
	ALBEDO = graded;
	EMISSION = graded * mix(shadow_tint.rgb, vec3(1.0), 0.32) * ambient_strength;
	SPECULAR = 0.18;

	if (use_packed_normal) {
		vec4 nrm = texture(normal_roughness_metallic, UV);
		vec2 nxy = nrm.rg * 2.0 - 1.0;
		if (flip_normal_y) {
			nxy.y = -nxy.y;
		}
		float nz = sqrt(max(1.0 - dot(nxy, nxy), 0.001));
		NORMAL_MAP = vec3(nxy * 0.5 + 0.5, nz * 0.5 + 0.5);
		NORMAL_MAP_DEPTH = normal_strength;
		METALLIC = clamp(nrm.b * metallic_scale, 0.0, 0.75);
		ROUGHNESS = clamp(nrm.a * roughness_scale, 0.24, 0.96);
	} else {
		METALLIC = 0.0;
		ROUGHNESS = base_roughness;
	}

	v_hair_mask = use_hair_mask ? texture(hair_mask_texture, UV).g : 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float ndl_ramp = smoothstep(toon_threshold - toon_softness, toon_threshold + toon_softness, ndl);
	float ext_shadow = mix(1.0, ATTENUATION, shadow_receive_strength);
	float lit = ndl_ramp * ext_shadow;

	vec3 shade = mix(shadow_tint.rgb * shadow_strength, vec3(1.0), lit);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * shade * direct_light_scale * (1.0 / PI);

	vec3 half_vec = normalize(LIGHT + VIEW);
	float ndh = max(dot(NORMAL, half_vec), 0.0);
	if (use_hair_mask) {
		float hair_band = smoothstep(0.24, 0.68, pow(ndh, 16.0)) * v_hair_mask * hair_gloss_strength * mix(0.45, 1.0, lit);
		SPECULAR_LIGHT += LIGHT_COLOR * hair_gloss_color.rgb * hair_band * (1.0 / PI);
	} else {
		float spec_pow = mix(12.0, 64.0, 1.0 - ROUGHNESS);
		float spec = pow(ndh, spec_pow) * (0.06 + (1.0 - ROUGHNESS) * 0.16 + METALLIC * 0.45) * mix(0.35, 1.0, lit);
		SPECULAR_LIGHT += LIGHT_COLOR * spec * (1.0 / PI);
	}

	if (rim_strength > 0.001) {
		float fresnel = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), rim_power);
		SPECULAR_LIGHT += LIGHT_COLOR * rim_color.rgb * fresnel * rim_strength * mix(0.30, 1.0, lit) * (1.0 / PI);
	}
}
