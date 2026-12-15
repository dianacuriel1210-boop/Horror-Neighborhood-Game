// Horror Neighborhood - night sky (Godot port of HorrorNeighborhood/URP/NightSky).
// Cold gradient, real full moon texture with halo, star field in the cloud gaps, drifting fbm clouds.
// The moon is LIGHT0 (the Moon DirectionalLight3D); hn_moon_cover 0 clear .. 1 hidden (HNMoonClouds previewCover).
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.015, 0.02, 0.032);
uniform vec3 horizon_color : source_color = vec3(0.07, 0.085, 0.11);
uniform vec3 moon_color : source_color = vec3(0.9, 0.9, 0.88);
uniform sampler2D moon_tex : source_color, filter_linear;
uniform float moon_size = 3.0;
uniform float star_density = 0.5;
uniform float star_brightness = 1.6;
uniform float halo_strength = 0.6;
uniform vec3 cloud_color : source_color = vec3(0.035, 0.04, 0.05);
uniform vec3 cloud_lit_color : source_color = vec3(0.32, 0.36, 0.44);
uniform float cloud_scale = 0.9;
uniform float cloud_coverage = 0.55;
uniform float cloud_speed = 0.012;
uniform float horizon_fog = 0.85;
uniform vec3 fog_color : source_color = vec3(0.045, 0.05, 0.06);
uniform float hn_moon_cover = 0.35;   // set by HN_World
uniform vec4 hn_flash = vec4(0.0, 1.0, 0.0, 0.0);   // set by HN_World   // xyz toward the bolt, w flash level
// Unity's reflection probes captured the street with its moonlit fog; the reflection cubemap gets that haze here
uniform float probe_haze = 6.0;
uniform float sky_gain = 0.6;    // measured vs the Unity night shots

float hash(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int k = 0; k < 6; k++) { v += a * vnoise(p); p = p * 2.02 + vec2(5.3, 1.7); a *= 0.5; }
	return v;
}
float hash3(vec3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
vec3 star_layer(vec3 d, float scale, float density, float size) {
	vec3 p = d * scale, c = floor(p);
	float h = hash3(c);
	if (h > density) return vec3(0.0);
	vec3 jit = vec3(hash3(c + 17.1), hash3(c + 41.7), hash3(c + 73.3)) * 0.7 + 0.15;
	float dist = length(p - (c + jit));
	float core = clamp(1.0 - dist / size, 0.0, 1.0); core *= core;
	float b = pow(hash3(c + 5.5), 6.0) * 3.0 + 0.15;
	float tw = 0.75 + 0.25 * sin(TIME * (1.5 + 3.0 * hash3(c + 9.1)) + h * 60.0);
	float t = hash3(c + 2.2);
	vec3 tint = t < 0.15 ? vec3(1.0, 0.82, 0.62) : (t > 0.85 ? vec3(0.75, 0.85, 1.0) : vec3(1.0, 0.97, 0.92));
	return tint * core * b * tw;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = clamp(d.y, 0.0, 1.0);
	vec3 col_sky = mix(horizon_color, zenith_color, pow(h, 0.45));
	vec3 md = LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION + vec3(0.0, 1e-4, 0.0)) : normalize(vec3(0.3, 0.5, 0.8));
	float ang = degrees(acos(clamp(dot(d, md), 0.0, 1.0)));
	vec3 mr = normalize(cross(vec3(0, 1, 0), md)); vec3 mu = cross(md, mr);
	float rad = tan(radians(moon_size * 0.5));
	vec3 dp = d / max(dot(d, md), 1e-4);
	vec2 muv = vec2(dot(dp, mr), dot(dp, mu)) / rad * 0.5 + 0.5;
	vec4 mt = (dot(d, md) > 0.0 && all(greaterThan(muv, vec2(0.0))) && all(lessThan(muv, vec2(1.0)))) ? texture(moon_tex, vec2(muv.x, 1.0 - muv.y)) : vec4(0.0);
	float disc = mt.a;
	vec3 moon = moon_color * mt.rgb * disc * 6.0;
	float halo = exp(-ang * 0.35) * halo_strength * 0.35 + exp(-ang * 0.08) * halo_strength * 0.05;
	vec2 cuv = d.xz / (d.y + 0.12) * cloud_scale;
	float t = TIME * cloud_speed;
	float n = fbm(cuv + vec2(t, t * 0.35));
	n = n * 0.75 + fbm(cuv * 2.3 - vec2(t * 1.7, 0.0)) * 0.25;
	float cover_here = cloud_coverage + hn_moon_cover * 0.55 * exp(-ang * ang / 900.0);
	float dens = smoothstep(1.0 - cover_here - 0.18, 1.0 - cover_here + 0.22, n);
	dens *= smoothstep(-0.02, 0.12, d.y);
	float rim = exp(-ang * 0.09) * (1.0 - hn_moon_cover * 0.6);
	vec3 cloud = mix(cloud_color, cloud_lit_color, clamp(rim * (0.4 + (1.0 - dens) * 1.2), 0.0, 1.0));
	// lightning: the cloud base lights up, most toward the bolt, thick cloud more than the gaps (blue-violet)
	float to_bolt = clamp(dot(d, normalize(hn_flash.xyz + vec3(0.0, 1e-4, 0.0))) * 0.5 + 0.5, 0.0, 1.0);
	cloud += vec3(0.30, 0.34, 0.85) * hn_flash.w * (0.2 + 0.8 * to_bolt * to_bolt) * (0.35 + dens);
	col_sky += vec3(0.08, 0.09, 0.30) * hn_flash.w * to_bolt;
	vec3 stars = star_layer(d, 260.0, 0.08 * star_density, 0.3) + star_layer(d, 110.0, 0.06 * star_density, 0.18) * 2.0;
	stars *= star_brightness * 0.45 * smoothstep(0.08, 0.35, d.y) * (1.0 - clamp(halo * 3.0, 0.0, 1.0)) * (1.0 - disc);
	// the moon disc and halo stay out of the reflection cubemap: on wet ground the moon is the shader's own mirror lobe
	float in_view = AT_CUBEMAP_PASS ? 0.0 : 1.0;
	vec3 col = col_sky + stars * in_view + (moon_color * halo * (1.0 - hn_moon_cover * 0.85) + moon * (1.0 - hn_moon_cover)) * in_view;
	col = mix(col, cloud, dens * 0.96);
	col = mix(col, fog_color, horizon_fog * (1.0 - smoothstep(0.0, 0.22, d.y)));
	if (AT_CUBEMAP_PASS) { col += fog_color * probe_haze * (1.0 - smoothstep(-0.2, 0.6, d.y)); }
	COLOR = col * (AT_CUBEMAP_PASS ? 1.0 : sky_gain);
}
