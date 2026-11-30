shader_type spatial;
// Recolourable toon material for Ayano. Matches the imported StandardMaterial3D
// (toon diffuse + specular, double sided) and tints regions of the uniform atlas.
//
// part 0 = body / hands (uniform atlas), 1 = head (face atlas), 2 = hair (flat colour)
// Regions are rectangles in the uniform atlas (UV, y down). Tinted regions take
// their shading from the greyscale template that ships with the model
// (CustomBlazerEXAMPLE.png, stored upside down) and the colour from the uniform.
render_mode cull_disabled, diffuse_toon, specular_toon;

uniform int part = 0;
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D template_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform float roughness_value = 0.4265795;

group_uniforms Uniform;
uniform vec4 blazer_color : source_color = vec4(0.65, 0.555, 0.43, 1.0);
uniform vec4 accent_color : source_color = vec4(0.75, 0.14, 0.16, 1.0); // piping + skirt stripes
uniform vec4 skirt_color : source_color = vec4(0.83, 0.76, 0.63, 1.0);
uniform vec4 ribbon_color : source_color = vec4(0.47, 0.14, 0.15, 1.0);
uniform vec4 shoes_color : source_color = vec4(0.17, 0.12, 0.11, 1.0);
uniform vec4 shirt_color : source_color = vec4(1.0);
/// 0 = tights, 1 = bare legs with knee socks
uniform bool bare_legs = false;
uniform vec4 tights_color : source_color = vec4(0.16, 0.16, 0.16, 1.0);
uniform vec4 socks_color : source_color = vec4(0.17, 0.17, 0.17, 1.0);

group_uniforms Head;
uniform vec4 hair_color : source_color = vec4(0.09, 0.09, 0.09, 1.0);
uniform vec4 eye_color : source_color = vec4(0.14, 0.56, 0.71, 1.0);

// Mean linear luminance of each region in the template (or original atlas for
// the tights / head), so a tint colour lands on the region's average.
const float REF_BLAZER = 0.366;
const float REF_SKIRT = 0.742;
const float REF_RIBBON = 0.095;
const float REF_SHOES = 0.016;
const float REF_TIGHTS = 0.021;
const float REF_SOCKS = 0.024;
const float REF_SHIRT = 0.78;
const float REF_HAIR_TEX = 0.03;
const float REF_EYE = 0.235;

float lum(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
bool in_rect(vec2 uv, vec4 r) { return uv.x >= r.x && uv.y >= r.y && uv.x < r.z && uv.y < r.w; }
float sat(vec3 c) { float mx = max(c.r, max(c.g, c.b)); return mx > 0.0001 ? (mx - min(c.r, min(c.g, c.b))) / mx : 0.0; }
vec3 tint(float l, float ref, vec4 col) { return col.rgb * min(l / ref, 2.2); }

void fragment() {
	vec2 uv = fract(UV); // the model's UVs run from -1 to 0 (textures repeat)
	vec3 base = texture(albedo_texture, uv).rgb;
	vec3 col = base;

	if (part == 2) {
		col = hair_color.rgb;
	} else if (part == 1) {
		// Hair strands painted on the head atlas.
		if (uv.y < 0.385 && !(uv.x < 0.28 && uv.y < 0.045)) {
			col = tint(lum(base), REF_HAIR_TEX, hair_color);
		}
		// Iris: recolour only the saturated pixels, keep highlights and outline.
		if (in_rect(uv, vec4(0.79, 0.69, 1.0, 1.0))) {
			float m = smoothstep(0.25, 0.5, sat(base));
			col = mix(col, tint(lum(base), REF_EYE, eye_color), m);
		}
	} else {
		vec3 tpl = texture(template_texture, vec2(uv.x, 1.0 - uv.y)).rgb;
		float tl = lum(tpl);
		float accent = smoothstep(0.78, 0.92, sat(base)) * step(0.1, base.r - base.g);

		if (in_rect(uv, vec4(0.0, 0.0, 0.285, 0.28))) {
			col = tint(tl, REF_SHOES, shoes_color);
		} else if (in_rect(uv, vec4(0.0, 0.282, 0.5, 0.765))) {
			if (bare_legs) {
				// Template has bare legs with dark knee socks (rows above ~0.43).
				col = tpl;
				float sock = (uv.y < 0.432) ? 1.0 : 0.0;
				col = mix(col, tint(tl, REF_SOCKS, socks_color), sock);
			} else {
				col = tint(lum(base), REF_TIGHTS, tights_color);
			}
		} else if (in_rect(uv, vec4(0.0, 0.765, 0.515, 1.0))) {
			col = mix(tint(tl, REF_SKIRT, skirt_color), tint(lum(base), 0.12, accent_color), accent);
		} else if (in_rect(uv, vec4(0.5, 0.0, 1.0, 0.105))) {
			col = tint(tl, REF_RIBBON, ribbon_color);
		} else if (in_rect(uv, vec4(0.88, 0.1, 1.0, 0.38)) || in_rect(uv, vec4(0.965, 0.58, 1.0, 0.77))
				|| in_rect(uv, vec4(0.5, 0.1, 0.91, 0.158)) || in_rect(uv, vec4(0.845, 0.41, 0.935, 0.475))) {
			col = tint(tl, REF_SHIRT, shirt_color);
		} else if (in_rect(uv, vec4(0.5, 0.158, 1.0, 1.0))) {
			col = mix(tint(tl, REF_BLAZER, blazer_color), tint(lum(base), 0.12, accent_color), accent);
		}
	}

	ALBEDO = col;
	ROUGHNESS = roughness_value;
}
