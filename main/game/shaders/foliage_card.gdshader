shader_type spatial;
// Leaf / blossom cards on the environment props (blender/environment_models.py).
// Alpha-scissored texture, tinted by the vertex colour (baked AO) and the
// Terrain3D instance colour, with wind sway that grows with height.
render_mode cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx, depth_draw_opaque;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool use_texture = true;
uniform vec4 tint : source_color = vec4(1.0);
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.45;
// Mipmaps average alpha away, so far canopies thin out; this pushes it back up.
uniform float mip_alpha_boost : hint_range(0.0, 1.0) = 0.3;
uniform float roughness : hint_range(0.0, 1.0) = 0.8;
uniform vec3 backlight : source_color = vec3(0.35, 0.3, 0.22);

group_uniforms wind;
uniform vec2 wind_direction = vec2(1.0, 0.35);
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.1;
uniform float flutter = 0.035;
// Height (model units) at which the sway reaches full strength.
uniform float sway_height = 6.0;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = clamp(VERTEX.y / sway_height, 0.0, 1.5);
	float w = h * h;
	float t = TIME * wind_speed;
	float phase = origin.x * 0.07 + origin.z * 0.05;
	float sway = sin(t + phase) * 0.65 + sin(t * 2.3 + phase * 1.7) * 0.25;
	float leaf = sin(t * 5.5 + dot(world, vec3(1.7, 2.3, 1.1)));
	vec3 dir = normalize(vec3(wind_direction.x, 0.0, wind_direction.y));
	vec3 offset = dir * sway * wind_strength * w + vec3(0.0, 1.0, 0.0) * leaf * flutter * w;
	// World offset -> model space (basis is rotation * uniform scale).
	float s2 = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 1e-4);
	VERTEX += (vec4(offset, 0.0) * MODEL_MATRIX).xyz / s2;
}

void fragment() {
	vec4 tex = use_texture ? texture(albedo_texture, UV) : vec4(1.0);
	vec2 size = vec2(textureSize(albedo_texture, 0));
	vec2 dx = dFdx(UV * size);
	vec2 dy = dFdy(UV * size);
	float mip = max(0.0, 0.5 * log2(max(dot(dx, dx), dot(dy, dy))));
	ALBEDO = tex.rgb * COLOR.rgb * tint.rgb;
	ALPHA = clamp(tex.a * (1.0 + mip * mip_alpha_boost), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = alpha_cutoff;
	// Keep the baked "canopy" normal on both sides of the card.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = roughness;
	SPECULAR = 0.25;
	BACKLIGHT = backlight;
}
