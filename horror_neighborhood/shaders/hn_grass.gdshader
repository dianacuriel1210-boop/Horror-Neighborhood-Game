// Horror Neighborhood - overgrown grass, weeds and crack tufts (Godot port of HorrorNeighborhood/URP/Grass).
// Every blade is geometry; COLOR = linear albedo + height along the blade (a). UV = root xz (world),
// UV2 = (random, blade height m), CUSTOM0 = (wind amount, fade distance scale).
// Wind bends the upper blade with travelling gusts + flutter, far blades thin out with distance.
shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_lambert_wrap, specular_schlick_ggx;

uniform float translucency = 0.22;
uniform float gloss = 0.35;
uniform float root_ao = 0.75;
uniform vec2 wind_dir = vec2(0.57, -0.82);   // Unity (0.57, 0.82) xz, z flipped
uniform float wind_speed = 1.9;
uniform float wind_scale = 11.0;
uniform float wind_flutter = 0.45;
uniform float fade_start = 30.0;
uniform float fade_end = 75.0;
uniform vec4 hn_wind = vec4(0.6, 0.0, -0.8, 0.5);   // set by HN_World                 // xyz direction, w strength (HNWind)

varying float h01;

float ghash(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float gnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(ghash(i), ghash(i + vec2(1, 0)), u.x), mix(ghash(i + vec2(0, 1)), ghash(i + vec2(1)), u.x), u.y);
}

void vertex() {
	vec3 p = VERTEX;   // world space (world_vertex_coords)
	h01 = COLOR.a;
	float rnd = UV2.x, height = UV2.y, wind_amt = CUSTOM0.x;
	vec3 root = vec3(UV.x, p.y - h01 * height, UV.y);
	float t = TIME;
	vec2 wdir = normalize(wind_dir + 1e-4);
	float amp = wind_amt * (1.0 + clamp(hn_wind.w * 0.75, 0.0, 1.0) * 1.5);
	float gust = gnoise(UV / wind_scale - wdir * t * wind_speed * 0.25) * 0.8 + 0.2;
	float flutter = sin(t * (6.0 + rnd * 4.0) + rnd * 30.0) * wind_flutter * 0.25;
	float bend = (gust + flutter) * amp * h01 * h01 * height;
	p.xz += wdir * bend;
	p.y -= bend * bend * 0.35 / max(height, 0.05);
	float cam_dist = distance(root, CAMERA_POSITION_WORLD);
	float fs = fade_start * CUSTOM0.y, fe = fade_end * CUSTOM0.y;
	float keep = clamp((fe - cam_dist) / max(fe - fs, 0.01), 0.0, 1.0);
	float fade = step(rnd, keep * keep + 0.05) * step(cam_dist, fe);
	if (fade < 0.5) p = root;
	VERTEX = p;
	NORMAL = normalize(NORMAL + vec3(0.0, 0.6, 0.0));
}

void fragment() {
	float ao = mix(1.0 - root_ao, 1.0, clamp(h01 * 1.6, 0.0, 1.0));
	ALBEDO = COLOR.rgb;
	AO = ao;
	AO_LIGHT_AFFECT = 0.6;
	ROUGHNESS = mix(0.95, 0.55, gloss * h01);
	SPECULAR = 0.5 * gloss * h01;
	BACKLIGHT = vec3(translucency * h01);
	NORMAL = normalize(mix(FRONT_FACING ? NORMAL : -NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, 0.4));
}
