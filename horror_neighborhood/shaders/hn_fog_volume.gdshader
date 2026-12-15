// Horror Neighborhood - night fog (Godot port of HorrorNeighborhood/URP/FogVolume + Unity's exp2 scene fog).
// Full-screen quad (VERTEX -> clip space), reads the HDR scene and depth before tonemapping, like the URP pass.
// - Unity RenderSettings fog: exp2, density 0.022, on surfaces only (the sky blends its own horizon);
// - height fog: dense near the ground, thinning upward, closed-form optical depth, slow drifting noise;
// - lamp light scattered by the fog: closed-form in-scatter per lamp, soft cone under each spot, round head glow.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled;

#define MAX_LIGHTS 24
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 hn_fog = vec4(0.045, 3.0, 0.007, 140.0);          // x ground density, y height scale (m), z haze, w max distance
uniform vec4 hn_fog_color = vec4(0.034, 0.04, 0.05, 0.0);      // linear rgb fogColor (HDR), a ground height
uniform vec2 moon_light = vec2(0.65, 1.0);                     // fog colour x this, moon hidden .. clear
uniform vec3 flash_fog = vec3(0.06, 0.075, 0.16);             // added at the peak of a lightning flash
uniform float hn_moon_cover = 0.35;   // set by HN_World
uniform vec4 hn_flash = vec4(0.0, 1.0, 0.0, 0.0);   // set by HN_World
uniform vec4 hn_fog_noise = vec4(0.07, 0.6, 0.35, 0.15);       // x scale, y strength, zw drift (m/s)
uniform vec4 hn_fog_scatter = vec4(0.09, 0.6, 0.0, 0.9);       // x strength, y core radius, z count, w head radius
uniform vec4 light_pos[MAX_LIGHTS];                            // xyz, w range
uniform vec4 light_col[MAX_LIGHTS];                            // rgb linear colour x intensity, w head visible (0..1)
uniform vec4 light_dir[MAX_LIGHTS];                            // xyz spot axis, w cos(outer half angle) (-1 = point)
uniform vec3 scene_fog_color = vec3(0.0035, 0.004, 0.0048);    // Unity RenderSettings.fogColor, linear
uniform float scene_fog_density = 0.022;
// Unity white balance -7 + colour filter + shadow tint happen in linear HDR before tonemapping: same place here
uniform vec3 grade_gain = vec3(1.0);

float hash3(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float vnoise(vec3 x) {
	vec3 i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
	           mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fog_noise(vec3 p) {
	vec3 q = p * hn_fog_noise.x + vec3(hn_fog_noise.z, 0.0, hn_fog_noise.w) * TIME * hn_fog_noise.x;
	return vnoise(q) * 0.65 + vnoise(q * 2.3 + 7.1) * 0.35;
}
float ground_density(float y) { return hn_fog.x * exp(-max(y - hn_fog_color.a, 0.0) / hn_fog.y); }

void vertex() {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	POSITION = vec4(VERTEX.xy * 2.0, 0.0, 1.0);   // QuadMesh 1x1 -> full screen (OpenGL: z = 1 sits on the far plane and gets clipped)
#else
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);   // QuadMesh 1x1 -> full screen (reversed Z: 1 = near)
#endif
}

void fragment() {
	vec3 fogc = hn_fog_color.rgb * mix(moon_light.y, moon_light.x, hn_moon_cover) + flash_fog * hn_flash.w;
	vec3 scene = texture(screen_tex, SCREEN_UV).rgb;
	float raw = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw * 2.0 - 1.0, 1.0);   // OpenGL: depth 0..1, far = 1
	bool sky = raw >= 0.999999;
#else
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw, 1.0);               // Vulkan: reversed Z, far = 0
	bool sky = raw <= 1e-6;
#endif
	vp.xyz /= vp.w;
	vec3 wp = (INV_VIEW_MATRIX * vec4(vp.xyz, 1.0)).xyz;
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 d = wp - cam; float L = length(d); vec3 dir = d / max(L, 1e-4);
	// Unity's per-material exp2 fog (surfaces only)
	if (!sky) {
		float e = scene_fog_density * L;
		scene = mix(scene, scene_fog_color, 1.0 - exp(-e * e));
	}
	L = sky ? hn_fog.w : min(L, hn_fog.w);
	float H = hn_fog.y, y0 = cam.y - hn_fog_color.a, dy = dir.y;
	float layer = abs(dy) > 1e-4 ? exp(-max(y0, 0.0) / H) * H / dy * (1.0 - exp(-L * dy / H)) : exp(-max(y0, 0.0) / H) * L;
	if (y0 < 0.0) layer = L;
	float n = (fog_noise(cam + dir * L * 0.12) + fog_noise(cam + dir * L * 0.35) + fog_noise(cam + dir * L * 0.75)) / 3.0;
	float md = mix(1.0, 0.35 + 1.3 * n, hn_fog_noise.y);
	float tau = (hn_fog.x * layer + hn_fog.z * L) * md;
	float T = exp(-tau);
	vec3 scatter = vec3(0.0);
	int count = int(hn_fog_scatter.z);
	for (int i = 0; i < MAX_LIGHTS; i++) {
		if (i >= count) break;
		vec3 lp = light_pos[i].xyz; float R = light_pos[i].w;
		vec3 col = light_col[i].rgb;
		float t0 = dot(lp - cam, dir);
		vec3 cp = cam + dir * t0;
		float h2 = dot(lp - cp, lp - cp) + hn_fog_scatter.y * hn_fog_scatter.y;
		float a = sqrt(h2);
		float I = (atan((L - t0) / a) - atan((-t0) / a)) / a;
		vec3 q = cam + dir * clamp(t0, 0.0, L);
		float window = clamp(1.0 - length(lp - q) / R, 0.0, 1.0); window *= window;
		vec3 v = normalize(q - lp);
		float c = light_dir[i].w;
		float spot = c > -0.99 ? smoothstep(c - 0.05, c + 0.4, dot(v, light_dir[i].xyz)) : 1.0;
		float head = clamp(1.0 - length(lp - q) / max(hn_fog_scatter.w, 0.1), 0.0, 1.0);
		spot = max(spot, head * head * 0.6 * light_col[i].w);
		spot *= clamp(1.0 - (t0 - L) / 2.0, 0.0, 1.0);
		float dens = (ground_density(q.y) + hn_fog.z) * md;
		float att = exp(-tau * clamp(t0 / max(L, 1e-3), 0.0, 1.0));
		float cs = dot(normalize(q - lp), -dir);
		float phase = 0.91 / pow(1.09 - 0.6 * cs, 1.5) * 0.85;
		scatter += col * (I * window * spot * dens * att * phase);
	}
	ALBEDO = (scene * T + fogc * (1.0 - T) + scatter * hn_fog_scatter.x) * grade_gain;
}
