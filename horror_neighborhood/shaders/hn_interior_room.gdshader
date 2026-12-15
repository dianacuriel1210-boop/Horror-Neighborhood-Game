// Horror Neighborhood - fake room behind a window (port of HNInteriorRoom, interior mapping at real scale).
// The quad sits behind the glass; per pixel the view ray is traced into a box room (metres, window module space:
// x right, y up from the sill, z into the wall). Walls, floor, ceiling, a door and one piece of furniture are drawn
// procedurally and vary per window (seed = module position). Light: ambient + night fill falling off from the window,
// moonlight through the window opening (window-shaped patch with the sash cross), and an optional table lamp
// (emission_color x lamp_level; hn_light_flicker.gd drives lamp_level). Unshaded: the room lights itself.
// Quad UVs are module metres (u = -x, v = y, Godot's OBJ import stores v as 1 - y) and the quad faces outward.
shader_type spatial;
render_mode unshaded, cull_back;

uniform vec3 hn_moon_dir = vec3(0.3, 0.5, 0.8);   // set by HN_World
uniform float hn_moon_cover = 0.35;   // set by HN_World
uniform vec4 hn_flash = vec4(0.0, 1.0, 0.0, 0.0);   // set by HN_World

uniform float z_quad = 0.4;
uniform float win_w = 1.1;
uniform float win_h = 1.45;
uniform float wall_t = 0.22;
uniform float sill = 0.9;
uniform float room_h = 2.7;
uniform float muntin_y = 0.52;
uniform float lamp = 0.0;
uniform vec3 emission_color = vec3(0.0);
uniform float lamp_level = 1.0;
uniform float ambient = 1.0;
uniform vec3 ambient_color = vec3(0.05, 0.06, 0.08);   // scene ambient (Unity SampleSH)
uniform vec3 night_fill = vec3(0.15, 0.18, 0.24);
uniform vec3 moon_color = vec3(0.75, 0.82, 1.0);
uniform vec2 moon_intensity = vec2(0.02, 0.15);       // HNMoonClouds: fully covered .. clear
uniform float exposure = 1.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float H21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float H11(float n) { return H21(vec2(n, n * 1.618 + 3.1)); }
float VN(vec2 p) {
	vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(H21(i), H21(i + vec2(1, 0)), f.x), mix(H21(i + vec2(0, 1)), H21(i + 1.0), f.x), f.y);
}
float FBM(vec2 p) { float s = 0.0, a = 0.5; for (int i = 0; i < 4; i++) { s += a * VN(p); p = p * 2.03 + 7.1; a *= 0.5; } return s; }
float Rect(vec2 p, vec2 mn, vec2 mx, float soft) {
	vec2 a = smoothstep(mn - soft, mn + soft, p) * (1.0 - smoothstep(mx - soft, mx + soft, p));
	return a.x * a.y;
}

bool BoxHit(vec3 o, vec3 d, vec3 bmin, vec3 bmax, out float tn, out vec3 n) {
	vec3 inv = 1.0 / d;
	vec3 t0 = (bmin - o) * inv, t1 = (bmax - o) * inv;
	vec3 ts = min(t0, t1), tb = max(t0, t1);
	tn = max(max(ts.x, ts.y), ts.z);
	float tf = min(min(tb.x, tb.y), tb.z);
	n = (tn == ts.x) ? vec3(-sign(d.x), 0, 0) : ((tn == ts.y) ? vec3(0, -sign(d.y), 0) : vec3(0, 0, -sign(d.z)));
	return tf > tn && tn > 0.0;
}

bool CylHit(vec3 o, vec3 d, vec3 c, float rad, float y0, float y1, out float t, out vec3 n) {
	vec2 oc = o.xz - c.xz;
	float a = dot(d.xz, d.xz), b = dot(oc, d.xz), cc = dot(oc, oc) - rad * rad;
	float disc = b * b - a * cc;
	t = 0.0; n = vec3(0, 0, -1);
	if (disc < 0.0) return false;
	t = (-b - sqrt(disc)) / a;
	float y = o.y + d.y * t;
	n = vec3(oc.x + d.x * t, 0.0, oc.y + d.z * t) / rad;
	return t > 0.0 && y > y0 && y < y1;
}

// room description: xL, xR, yB, yT, zF, zB
struct Room {
	float xL; float xR; float yB; float yT; float zF; float zB;
	vec3 wall; vec3 wall2; float pattern; float floorWood; vec3 carpet;
	float furn; float fx; float doorWall; float doorPos; float seed;
};

Room MakeRoom(float seed) {
	Room r;
	r.seed = seed;
	float W = 3.0 + 1.3 * H11(seed + 1.0);
	r.xL = -(0.6 + H11(seed + 2.0) * (W - 2.3)); r.xR = r.xL + W;
	r.yB = -sill; r.yT = room_h - sill;
	r.zF = wall_t; r.zB = r.zF + 3.0 + 1.2 * H11(seed + 3.0);
	float pi = floor(H11(seed + 4.0) * 5.0);
	vec3 pal = pi < 1.0 ? vec3(0.53, 0.58, 0.47) : pi < 2.0 ? vec3(0.62, 0.49, 0.46) : pi < 3.0 ? vec3(0.64, 0.56, 0.37)
	         : pi < 4.0 ? vec3(0.47, 0.54, 0.58) : vec3(0.68, 0.64, 0.53);
	r.wall = pal; r.wall2 = pal * vec3(0.8, 0.79, 0.77);
	r.pattern = floor(H11(seed + 5.0) * 3.0);
	r.floorWood = H11(seed + 6.0) < 0.65 ? 1.0 : 0.0;
	float ci = H11(seed + 7.0);
	r.carpet = ci < 0.33 ? vec3(0.36, 0.3, 0.2) : ci < 0.66 ? vec3(0.3, 0.32, 0.22) : vec3(0.38, 0.27, 0.26);
	float f = H11(seed + 8.0);
	r.furn = f < 0.25 ? 0.0 : f < 0.6 ? 1.0 : f < 0.8 ? 2.0 : 3.0;
	if (lamp > 0.5) r.furn = 1.0;
	r.fx = mix(r.xL + 0.9, r.xR - 0.9, H11(seed + 9.0));
	if (lamp > 0.5) r.fx = -0.4;
	r.doorWall = floor(H11(seed + 10.0) * 3.0);
	if (r.doorWall < 1.0 && r.furn >= 1.0) r.doorWall = 1.0 + floor(H11(seed + 11.0) * 2.0);
	float len = r.doorWall < 1.0 ? (r.xR - r.xL) : (r.zB - r.zF);
	r.doorPos = mix(0.7, len - 0.7, H11(seed + 12.0));
	return r;
}

float ChestH() { return lamp > 0.5 ? 1.18 : 0.86; }
void Furniture(Room r, out vec3 mn, out vec3 mx) {
	if (r.furn == 1.0)      { mn = vec3(r.fx - 0.55, r.yB, r.zB - 0.48); mx = vec3(r.fx + 0.55, r.yB + ChestH(), r.zB - 0.02); }
	else if (r.furn == 2.0) { mn = vec3(r.xL + 0.05, r.yB, r.zB - 2.0);  mx = vec3(r.xL + 1.42, r.yB + 0.2, r.zB - 0.08); }
	else                    { mn = vec3(r.fx - 0.7, r.yB, r.zB - 0.26);  mx = vec3(r.fx + 0.7, r.yB + 1.9, r.zB - 0.04); }
}
float LampY0(Room r) { return r.yB + ChestH() + 0.2; }
vec3 LampPos(Room r) { return vec3(r.fx + 0.01, r.yB + ChestH() + 0.32, r.zB - 0.25); }

vec3 Wallpaper(Room r, vec2 w, float wallId) {
	float s = r.seed * 13.7 + wallId * 3.1;
	vec3 c = r.wall;
	if (r.pattern < 1.0) {
		float f = fract(w.x / 0.17);
		c = f < 0.5 ? r.wall : r.wall2;
		c *= 1.0 - 0.18 * (1.0 - smoothstep(0.0, 0.03, abs(f - 0.75)));
	} else if (r.pattern < 2.0) {
		float row = floor(w.y / 0.12);
		vec2 g = fract(vec2(w.x / 0.12 + 0.5 * mod(row, 2.0), w.y / 0.12)) - 0.5;
		float dotm = 1.0 - smoothstep(0.12, 0.2, length(g * vec2(1, 0.8)));
		float leaf = 1.0 - smoothstep(0.03, 0.07, abs(g.x + g.y * 0.6) + abs(length(g) - 0.32) * 0.5);
		c = mix(r.wall, r.wall2 * 0.8, clamp(dotm + leaf * 0.5, 0.0, 1.0));
	}
	c = mix(c, vec3(0.58, 0.54, 0.45), 0.22);
	c *= 0.84 + 0.26 * FBM(w * 1.4 + s);
	float gx = mix(0.6, 2.4, H11(s + 1.0)), gw = mix(0.35, 0.6, H11(s + 2.0)), gh = mix(0.3, 0.5, H11(s + 3.0));
	float pic = H11(s + 4.0) < 0.6 ? Rect(w, vec2(gx - gw * 0.5, 1.45 - gh * 0.5), vec2(gx + gw * 0.5, 1.45 + gh * 0.5), 0.01) : 0.0;
	c = mix(c, r.wall * 1.06, pic * 0.75);
	float wy = r.yT - r.yB;
	float st = FBM(vec2(w.x * 0.7, w.y * 0.25) + s * 2.0) + (w.y - (wy - 1.3)) * 0.45;
	float sm = smoothstep(0.62, 0.8, st);
	c *= mix(vec3(1.0), vec3(0.68, 0.58, 0.42), sm * 0.85);
	c *= 1.0 - 0.3 * clamp(sm * (1.0 - sm) * 4.0, 0.0, 1.0) * step(0.02, sm);
	float pn = FBM(vec2(w.x * 2.4, w.y * 0.9) + s * 5.0);
	float pm = smoothstep(0.66, 0.68, pn);
	float edge = smoothstep(0.62, 0.66, pn) - pm;
	c = mix(c, vec3(0.6, 0.58, 0.53) * (0.85 + 0.2 * VN(w * 9.0)), pm);
	c *= 1.0 - edge * 0.45;
	c *= mix(0.62, 1.0, clamp(w.y / 0.7, 0.0, 1.0));
	if (w.y < 0.13) c = vec3(0.24, 0.17, 0.11) * (0.8 + 0.3 * VN(w * vec2(3, 40))) * (w.y > 0.115 ? 0.7 : 1.0);
	return c;
}

vec3 Door(Room r, vec2 w, vec3 c) {
	float dx = r.doorPos;
	float inner = Rect(w, vec2(dx - 0.42, 0.0), vec2(dx + 0.42, 2.03), 0.004);
	float casing = Rect(w, vec2(dx - 0.5, 0.0), vec2(dx + 0.5, 2.11), 0.004) - inner;
	c = mix(c, vec3(0.6, 0.58, 0.52) * (0.8 + 0.25 * VN(w * 6.0)), casing);
	vec3 hall = vec3(0.025, 0.022, 0.02) * (1.0 + 2.0 * clamp(1.0 - w.y / 0.5, 0.0, 1.0));
	float leaf = Rect(w, vec2(dx - 0.42, 0.0), vec2(dx - 0.33, 2.0), 0.003);
	hall = mix(hall, vec3(0.3, 0.26, 0.2), leaf);
	c = mix(c, hall, inner);
	float sw = Rect(w, vec2(dx + 0.6, 1.17), vec2(dx + 0.67, 1.28), 0.002);
	c = mix(c, vec3(0.7, 0.67, 0.6), sw);
	return c;
}

vec3 FloorCol(Room r, vec2 p) {
	vec3 c;
	if (r.floorWood > 0.5) {
		float bi = floor(p.x / 0.075);
		float seg = floor((p.y + H11(bi) * 3.0) / 1.35);
		float tone = 0.78 + 0.32 * H21(vec2(bi, seg));
		c = vec3(0.4, 0.28, 0.18) * tone * (0.85 + 0.25 * VN(vec2(p.x * 30.0, p.y * 2.0)));
		float gap = min(fract(p.x / 0.075), 1.0 - fract(p.x / 0.075));
		c *= gap < 0.05 ? 0.45 : 1.0;
		float endj = fract((p.y + H11(bi) * 3.0) / 1.35);
		c *= endj < 0.004 ? 0.5 : 1.0;
		c = mix(c, vec3(0.3, 0.27, 0.23), 0.35 * smoothstep(0.35, 0.75, FBM(p * 0.9 + r.seed)));
	} else {
		c = r.carpet * (0.8 + 0.3 * VN(p * 40.0)) * (0.8 + 0.3 * FBM(p * 1.2 + r.seed));
		c *= mix(1.0, 0.6, smoothstep(0.6, 0.75, FBM(p * 0.7 + r.seed * 3.0)));
	}
	c *= 1.0 - 0.35 * smoothstep(0.6, 0.8, FBM(p * 2.5 + r.seed * 9.0));
	vec2 cell = floor(p / 0.35); vec2 fp = fract(p / 0.35) - 0.5;
	float hp = H21(cell + r.seed);
	float a = hp * 6.28; vec2 q = vec2(cos(a) * fp.x - sin(a) * fp.y, sin(a) * fp.x + cos(a) * fp.y);
	float paper = hp > 0.9 ? Rect(q, vec2(-0.18, -0.13), vec2(0.18, 0.13), 0.01) : 0.0;
	c = mix(c, vec3(0.62, 0.6, 0.54), paper);
	return c;
}

vec3 CeilingCol(Room r, vec2 p) {
	vec3 c = vec3(0.66, 0.64, 0.6) * (0.86 + 0.18 * FBM(p * 1.5 + r.seed));
	float sm = smoothstep(0.58, 0.72, FBM(p * 0.6 + r.seed * 4.0));
	c *= mix(vec3(1.0), vec3(0.7, 0.6, 0.45), sm);
	c *= 1.0 - 0.25 * clamp(sm * (1.0 - sm) * 4.0, 0.0, 1.0) * step(0.02, sm);
	float crack = 1.0 - smoothstep(0.0, 0.012, abs(FBM(p * 2.2 + 3.3) - 0.5));
	c *= 1.0 - crack * 0.5;
	vec2 cc = vec2((r.xL + r.xR) * 0.5, (r.zF + r.zB) * 0.5);
	float d = length(p - cc);
	c = d < 0.17 ? vec3(0.72, 0.68, 0.56) * (d > 0.15 ? 0.6 : 1.0) : c;
	return c;
}

vec3 FurnCol(Room r, vec3 P, vec3 n, vec3 mn, vec3 mx) {
	vec3 c;
	if (r.furn == 1.0) {
		c = vec3(0.28, 0.19, 0.12) * (0.8 + 0.3 * VN(vec2((P.x + P.z) * 2.0, P.y * 40.0)));
		if (n.z < -0.5) {
			float hy = (P.y - mn.y) / (mx.y - mn.y);
			float lines = 1.0 - smoothstep(0.0, 0.012, min(abs(hy - 0.36), min(abs(hy - 0.63), abs(hy - 0.12))));
			c *= 1.0 - lines * 0.6;
			float row = hy < 0.36 ? 0.24 : hy < 0.63 ? 0.5 : 0.78;
			float kx = abs(P.x - r.fx);
			float knob = 1.0 - smoothstep(0.012, 0.02, length(vec2(abs(kx - 0.27), (hy - row) * (mx.y - mn.y))));
			c = mix(c, vec3(0.55, 0.45, 0.25), knob);
			if (hy > 0.12 && hy < 0.36 && kx > 0.5) c *= 0.4;
		}
		if (n.y > 0.5) c = mix(c, vec3(0.4, 0.36, 0.3), 0.5);
	} else {
		float u = r.furn == 2.0 ? P.z : P.x;
		float stripe = fract(u / 0.06) < 0.18 ? 1.0 : 0.0;
		c = mix(vec3(0.66, 0.62, 0.53), vec3(0.42, 0.46, 0.5), stripe * 0.6);
		vec2 sp = r.furn == 2.0 ? P.xz : P.xy;
		c *= mix(vec3(1.0), vec3(0.62, 0.5, 0.32), smoothstep(0.5, 0.7, FBM(sp * 1.6 + r.seed * 2.0)));
		c *= 0.85 + 0.2 * FBM(sp * 6.0);
	}
	return c;
}

float Aperture(vec2 q, float soft) {
	float h = win_h, w = win_w;
	float a = Rect(q, vec2(-w * 0.5 + 0.03, 0.03), vec2(w * 0.5 - 0.03, h - 0.03), soft);
	a *= 1.0 - Rect(q, vec2(-0.03, 0.0), vec2(0.03, h), soft);
	a *= 1.0 - Rect(q, vec2(-w * 0.5, h * muntin_y - 0.03), vec2(w * 0.5, h * muntin_y + 0.03), soft);
	return a;
}

void fragment() {
	vec3 N = normalize(wnrm);                       // outward
	vec3 U = vec3(0.0, 1.0, 0.0);
	vec3 R = -normalize(cross(N, U));               // module +x (the z flip turns Unity's cross product around)
	vec3 IN = -N;
	vec3 o = vec3(-UV.x, 1.0 - UV.y, z_quad);
	vec3 originWS = wpos - R * o.x - U * o.y - IN * o.z;
	vec3 ou = vec3(originWS.x, originWS.y, -originWS.z);   // Unity world position: same seed as the Unity pack
	float seed = H21(floor(ou.xz * 4.0) + floor(ou.y * 4.0) * 0.37) * 97.0;

	vec3 vWS = normalize(wpos - CAMERA_POSITION_WORLD);
	vec3 d = vec3(dot(vWS, R), dot(vWS, U), dot(vWS, IN));
	d = sign(d) * max(abs(d), vec3(1e-4));
	d.z = max(d.z, 1e-3);

	Room r = MakeRoom(seed);
	vec3 tx = (vec3(d.x > 0.0 ? r.xR : r.xL, d.y > 0.0 ? r.yT : r.yB, r.zB) - o) / d;
	float t = min(min(tx.x, tx.y), tx.z);
	vec3 n; int face;
	if (t == tx.z) { n = vec3(0, 0, -1); face = 0; }
	else if (t == tx.x) { n = d.x > 0.0 ? vec3(-1, 0, 0) : vec3(1, 0, 0); face = d.x > 0.0 ? 2 : 1; }
	else { n = d.y > 0.0 ? vec3(0, -1, 0) : vec3(0, 1, 0); face = d.y > 0.0 ? 4 : 3; }

	vec3 fmn = vec3(0.0), fmx = vec3(0.0);
	if (r.furn > 0.0) {
		Furniture(r, fmn, fmx);
		float tf; vec3 nf;
		if (BoxHit(o, d, fmn, fmx, tf, nf) && tf < t) { t = tf; n = nf; face = 5; }
	}
	float ly0 = LampY0(r);
	if (lamp > 0.5) {
		float tl; vec3 nl;
		if (CylHit(o, d, LampPos(r), 0.15, ly0, ly0 + 0.28, tl, nl) && tl < t) { t = tl; n = nl; face = 6; }
	}
	vec3 P = o + d * t;

	vec3 alb;
	if (face == 0) { vec2 w = vec2(P.x - r.xL, P.y - r.yB); alb = Wallpaper(r, w, 0.0); if (r.doorWall < 1.0) alb = Door(r, w, alb); }
	else if (face == 1) { vec2 w = vec2(r.zB - P.z, P.y - r.yB); alb = Wallpaper(r, w, 1.0); if (r.doorWall == 1.0) alb = Door(r, vec2(P.z - r.zF, w.y), alb); }
	else if (face == 2) { vec2 w = vec2(P.z - r.zF, P.y - r.yB); alb = Wallpaper(r, w, 2.0); if (r.doorWall == 2.0) alb = Door(r, w, alb); }
	else if (face == 3) alb = FloorCol(r, P.xz);
	else if (face == 4) alb = CeilingCol(r, P.xz);
	else if (face == 5) alb = FurnCol(r, P, n, fmn, fmx);
	else alb = vec3(0.85, 0.72, 0.5);

	float dxw = min(P.x - r.xL, r.xR - P.x), dyw = min(P.y - r.yB, r.yT - P.y), dzw = r.zB - P.z;
	float ao = 1.0;
	if (face <= 2) ao = (0.5 + 0.5 * smoothstep(0.0, 0.45, dyw)) * (0.5 + 0.5 * smoothstep(0.0, 0.45, face == 0 ? dxw : dzw));
	else if (face <= 4) ao = (0.5 + 0.5 * smoothstep(0.0, 0.45, dxw)) * (0.5 + 0.5 * smoothstep(0.0, 0.45, dzw));
	if (r.furn > 0.0 && face != 5 && face != 6) {
		vec3 c = clamp(P, fmn, fmx);
		ao *= mix(0.45, 1.0, smoothstep(0.0, 0.35, length(P - c)));
	}

	vec3 nWS = normalize(R * n.x + U * n.y + IN * n.z);
	float depthIn = P.z - r.zF;
	float fromWin = 0.12 + 0.88 * exp(-depthIn * 0.55);
	vec3 light = (ambient_color * ambient + night_fill) * fromWin * ao;

	// moonlight (and the lightning flash) through the opening
	vec3 L = normalize(hn_moon_dir);
	vec3 Lr = vec3(dot(L, R), dot(L, U), dot(L, IN));
	if (Lr.z < -0.02) {
		float s = (r.zF - P.z) / Lr.z;
		vec2 q = (P + Lr * s).xy;
		float ap = Aperture(q, 0.004 + s * 0.012);
		float mi = mix(moon_intensity.y, moon_intensity.x, hn_moon_cover) + hn_flash.x * 0.6;
		light += moon_color * mi * max(dot(nWS, L), 0.0) * ap;
	}

	vec3 emit = vec3(0.0);
	if (lamp > 0.5) {
		vec3 lampC = emission_color * lamp_level;
		vec3 lp = LampPos(r);
		vec3 dl = lp - P; float dd = dot(dl, dl);
		float ndl = face == 6 ? 1.0 : max(dot(n, normalize(dl)), 0.0);
		vec3 dn = normalize(-dl);
		float cone = 0.35 + 0.65 * abs(dn.y);
		light += lampC * 0.55 * ndl * cone / (0.25 + dd) * mix(ao, 1.0, 0.5);
		if (face == 6) {
			float hy = clamp((P.y - ly0) / 0.28, 0.0, 1.0);
			float rim = max(smoothstep(0.75, 1.0, 1.0 - hy), smoothstep(0.85, 1.0, hy) * 0.6);
			float seam = 1.0 - 0.15 * (1.0 - smoothstep(0.0, 0.05, abs(fract(atan(n.z, n.x) * 0.95) - 0.5)));
			emit = lampC * (0.32 + 0.45 * rim) * seam * (0.85 + 0.15 * VN(vec2(P.x * 40.0, P.y * 60.0)));
		}
	}

	vec3 col = alb * max(light, vec3(0.0)) * exposure + emit;
	float cosV = clamp(dot(-vWS, N), 0.0, 1.0);
	float F = 0.04 + 0.96 * pow(1.0 - cosV, 5.0);
	col *= 1.0 - F;
	ALBEDO = col;
}
