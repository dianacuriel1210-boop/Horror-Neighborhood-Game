// Horror Neighborhood - wet surface (Godot port of HorrorNeighborhood/URP/WetSurface, HNWetSurfaceInput.hlsl).
// Anti-tiling, world macro variation, moss in cavities, soaked darkening + gloss, puddles in low areas,
// rain rings on wet ground, and the moon mirrored in the wet ground (as emission, like the Unity version).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D base_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bump_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mask_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;  // R metal, G AO, B height, A smoothness
uniform vec4 base_color : source_color = vec4(1.0);
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform float bump_scale = 1.0;
uniform float smoothness = 0.5;
uniform float occlusion_strength = 1.0;
uniform float anti_tile = 0.0;
uniform float macro_scale = 0.05;
uniform float macro_strength = 0.15;
uniform float wetness_mul = 1.0;
uniform float puddle_amount = 1.0;
uniform float puddle_scale = 0.2;
uniform float ripple_scale = 3.0;
uniform vec4 moss_color : source_color = vec4(0.1, 0.12, 0.06, 1.0);
uniform float moss_amount = 0.0;
// weather (HNWeather / HNMoonClouds in Unity)
uniform float hn_wetness = 1.0;   // set by HN_World
uniform float hn_rain = 0.75;   // set by HN_World
uniform float hn_moon_cover = 0.35;   // set by HN_World
uniform vec3 hn_moon_dir = vec3(0.3, 0.5, 0.8);   // set by HN_World   // towards the moon
// Unity's reflection probes saw the street inside its moonlit fog: wet ground reflects that haze (linear colour)
uniform vec3 probe_sheen = vec3(0.016, 0.021, 0.032);

varying vec3 wpos;
varying vec3 wnorm;

float hash12(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), u.x), mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) { float v = 0.0, a = 0.5; for (int i = 0; i < 4; i++) { v += a * vnoise(p); p = p * 2.03 + 17.1; a *= 0.5; } return v; }
vec3 ripples(vec2 p, float t) {
	vec2 o = vec2(0.0); float crest = 0.0;
	for (int k = 0; k < 3; k++) {
		vec2 q = p + vec2(float(k) * 0.37, float(k) * 0.71);
		vec2 cell = floor(q);
		float h = hash12(cell + float(k) * 19.0);
		vec2 c = 0.2 + 0.6 * vec2(h, hash12(cell + 7.3 + float(k)));
		float age = fract(t * (0.8 + 0.4 * h) + h);
		vec2 d = fract(q) - c;
		float r = length(d) + 1e-4;
		float front = age * 0.45;
		float ring = sin((r - front) * 55.0) * clamp(1.0 - abs(r - front) * 10.0, 0.0, 1.0) * (1.0 - age);
		o += (d / r) * ring;
		crest += clamp(ring, 0.0, 1.0) * (1.0 - age);
	}
	return vec3(o * 0.2, clamp(crest, 0.0, 1.0));
}
vec3 unpack_n(vec4 t) { vec2 xy = (t.xy * 2.0 - 1.0) * bump_scale; return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0))); }

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = UV * uv_scale + uv_offset;
	vec4 alb = texture(base_map, uv);
	vec3 nts = unpack_n(texture(bump_map, uv));
	vec4 mask = texture(mask_map, uv);
	if (anti_tile > 0.001) {
		float ang = 0.83; float sn = sin(ang), cs = cos(ang);
		vec2 uv2 = vec2(cs * uv.x - sn * uv.y, sn * uv.x + cs * uv.y) * 0.87 + vec2(0.37, 0.61);
		vec4 alb2 = texture(base_map, uv2);
		vec3 n2 = unpack_n(texture(bump_map, uv2));
		n2.xy = vec2(cs * n2.x + sn * n2.y, -sn * n2.x + cs * n2.y);
		vec4 m2 = texture(mask_map, uv2);
		float tt = smoothstep(0.42, 0.58, fbm(uv * 0.21)) * anti_tile;
		alb = mix(alb, alb2, tt); nts = normalize(mix(nts, n2, tt)); mask = mix(mask, m2, tt);
	}
	vec3 albedo = alb.rgb * base_color.rgb;
	float macro = fbm(wpos.xz * macro_scale + 3.1);
	albedo *= mix(1.0 - macro_strength, 1.0 + macro_strength, macro);
	float height = mask.b;
	float ao = mix(1.0, mask.g, occlusion_strength);
	float smooth_v = mask.a * smoothness;
	float moss_n = fbm(wpos.xz * 0.35 + 11.0);
	float moss = clamp((1.0 - height) * 2.2 - 1.0 + moss_n * 0.8, 0.0, 1.0) * moss_amount;
	albedo = mix(albedo, moss_color.rgb, moss);
	float wet = clamp(hn_wetness * wetness_mul, 0.0, 1.0);
	float up = clamp((wnorm.y - 0.85) * 8.0, 0.0, 1.0);
	float pn = fbm(wpos.xz * puddle_scale + 41.0);
	float puddle = clamp((pn * 0.9 + (1.0 - height) * 0.45 - 1.62 + puddle_amount * wet) * 6.0, 0.0, 1.0) * up;
	albedo *= mix(1.0, 0.5, wet * (1.0 - moss * 0.5));
	smooth_v = mix(smooth_v, max(smooth_v, 0.8), wet * 0.9);
	albedo *= mix(1.0, 0.55, puddle);
	smooth_v = mix(smooth_v, 0.95, puddle);
	nts = normalize(mix(nts, vec3(0, 0, 1), puddle * 0.85));
	ao *= mix(1.0, 0.4, wet);
	float crest_hi = 0.0;
	float rain = clamp(hn_rain, 0.0, 1.0);
	if (rain > 0.01) {
		vec3 rip = ripples(wpos.xz * ripple_scale, TIME);
		float rip_w = clamp(puddle + wet * 0.8, 0.0, 1.0) * rain * up;
		nts.xy += rip.xy * 1.5 * rip_w;
		crest_hi = rip.z * rip_w;
		nts = normalize(nts);
	}
	vec3 moon_refl = vec3(0.0);
	float moon_vis = 1.0 - clamp(hn_moon_cover, 0.0, 1.0);
	if (moon_vis > 0.01 && wet > 0.01) {
		vec3 V = normalize(CAMERA_POSITION_WORLD - wpos);
		vec3 N = normalize(wnorm + vec3(nts.x, 0.0, nts.y) * 1.6 * up);
		vec3 R = reflect(-V, N);
		float c = dot(R, normalize(hn_moon_dir + vec3(0.0, 1e-4, 0.0)));
		float lobe = exp((c - 1.0) * 1400.0) + 0.05 * exp((c - 1.0) * 90.0);
		float fres = 0.04 + 0.96 * pow(1.0 - clamp(dot(N, V), 0.0, 1.0), 5.0);
		moon_refl = vec3(0.9, 0.9, 0.88) * lobe * fres * 4.0 * moon_vis * moon_vis * clamp(wet * 0.6 + puddle, 0.0, 1.0) * up;
	}
	ALBEDO = albedo + crest_hi * 0.07;
	METALLIC = mask.r;
	ROUGHNESS = 1.0 - smooth_v;
	NORMAL_MAP = nts * 0.5 + 0.5;
	AO = ao;
	AO_LIGHT_AFFECT = 0.0;
	vec3 Vv = normalize(CAMERA_POSITION_WORLD - wpos);
	float graze = 1.0 - clamp(dot(normalize(wnorm), Vv), 0.0, 1.0);
	vec3 sheen = probe_sheen * (0.35 + 0.65 * graze * graze) * clamp(wet * 0.7 + puddle, 0.0, 1.0) * up;
	EMISSION = moon_refl + sheen;
}
