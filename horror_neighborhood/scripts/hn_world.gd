
# Horror Neighborhood - world controller (Godot port of HNWind, HNWeather, HNMoonClouds, HNLightning, HNAmbience).
# Settings come from res://horror_neighborhood/data/hn_world.json (written by build_godot.py from the Unity scene).
# Drives the global shader uniforms hn_wind, hn_rain, hn_wetness, hn_moon_cover, hn_moon_dir, hn_flash.
extends Node3D

# ---- Horror Neighborhood Lite settings (edit them on the HN_World node) ----
## -1: the rain comes and goes on its own. 0..1: fixed rain strength.
@export_range(-1.0, 1.0, 0.05) var rain_strength := -1.0
## Fog multiplier (1 = the pack's look, 0 = no fog).
@export_range(0.0, 3.0, 0.05) var fog_density := 1.0:
	set(v):
		fog_density = v
		_apply_fog()
@export var lightning_enabled := true
## Seconds between lightning strokes (random in this range).
@export var lightning_interval := Vector2(8.0, 20.0)
## 0: the weather is different every run. Any other number: the same wind, rain, clouds and lightning every run.
@export var random_seed := 0
## false: the street lamp and the window light burn steady.
@export var lamp_flicker := true:
	set(v):
		lamp_flicker = v
		_apply_flicker()


const DATA := "res://horror_neighborhood/data/hn_world.json"

static var wind_strength := 0.5
static var wind_direction := Vector3(0.6, 0, -0.8)
static var rain_intensity := 0.7
static var wetness := 1.0
static var flash := 0.0

var cfg := {}
var moon: DirectionalLight3D
var env: Environment
var fog_mat: ShaderMaterial
var rain: GPUParticles3D
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _seed := 0.0
var _test := false


func _ready() -> void:
	_rng.randomize()
	_seed = _rng.randf() * 100.0
	_test = OS.get_cmdline_user_args().has("--hn_test")

	var f := FileAccess.open(DATA, FileAccess.READ)
	if f == null:
		push_error("No se pudo abrir el archivo: " + DATA)
		return

	cfg = JSON.parse_string(f.get_as_text())

	if not cfg is Dictionary:
		push_error("El archivo hn_world.json no contiene una configuración válida.")
		return

	_lite_ready()

	moon = get_node_or_null(cfg["moon"]) as DirectionalLight3D

	var we := get_node_or_null("../WorldEnvironment") as WorldEnvironment
	if we:
		env = we.environment
		_amb_base = env.ambient_light_energy

	var fog := get_node_or_null("../Fog") as MeshInstance3D
	if fog:
		fog_mat = fog.mesh.surface_get_material(0) as ShaderMaterial

	rain = get_node_or_null("../Rain") as GPUParticles3D

	_wind_ready()
	_weather_ready()
	_moon_ready()
	_lightning_ready()
	_ambience_ready()
	_lite_after_ready()


func _process(dt: float) -> void:
	_t += dt
	_wind_update(dt)
	_weather_update(dt)
	_moon_update(dt)
	_lightning_update(dt)
	_ambience_update(dt)


func rr(v: Array) -> float:
	return _rng.randf_range(float(v[0]), float(v[1]))


func perlin(x: float, y: float) -> float:
	# smooth 2D value noise in 0..1, stands in for Mathf.PerlinNoise
	var i := Vector2(floor(x), floor(y))
	var fr := Vector2(x - i.x, y - i.y)
	var u := fr * fr * (Vector2(3, 3) - 2.0 * fr)
	var a := _h(i)
	var b := _h(i + Vector2(1, 0))
	var c := _h(i + Vector2(0, 1))
	var d := _h(i + Vector2(1, 1))
	return lerpf(lerpf(a, b, u.x), lerpf(c, d, u.x), u.y)


func _h(p: Vector2) -> float:
	return fposmod(sin(p.dot(Vector2(127.1, 311.7))) * 43758.5453, 1.0)


# ------------------------------------------------------------------
# wind (HNWind)

var _next_gust := 0.0
var _gust := 0.0
var _gust_target := 0.0
var _attack := 1.0
var _decay := 2.0
var _gust_t := 0.0
var _rising := false


func _wind_ready() -> void:
	var w: Dictionary = cfg["wind"]
	_next_gust = _t + rr(w["gustInterval"])


func _wind_update(dt: float) -> void:
	var w: Dictionary = cfg["wind"]

	if _t >= _next_gust:
		_gust_target = rr(w["gustPeak"])
		_attack = rr(w["gustAttack"])
		_decay = rr(w["gustDecay"])
		_rising = true
		_gust_t = 0.0
		_next_gust = _t + _attack + _decay + rr(w["gustInterval"])

	_gust_t += dt

	if _rising:
		_gust = lerpf(0.0, _gust_target, smoothstep(0.0, 1.0, _gust_t / _attack))
		if _gust_t >= _attack:
			_rising = false
			_gust_t = 0.0
	else:
		_gust = lerpf(_gust, 0.0, 1.0 - exp(-dt * 3.0 / maxf(0.1, _decay)))

	var slow := perlin(_seed, _t * 0.05)
	var flutter := (perlin(_seed + 7.0, _t * 1.3) - 0.5) * 0.15

	wind_strength = maxf(
		0.0,
		lerpf(w["baseStrength"][0], w["baseStrength"][1], slow) + _gust + flutter
	)

	var dir_deg: float = w["baseDirection"] + (perlin(_seed + 3.0, _t * 0.03) - 0.5) * 2.0 * w["directionWander"]
	var r := deg_to_rad(dir_deg)

	wind_direction = Vector3(sin(r), 0, -cos(r))
	_set_param("hn_wind", Vector4(wind_direction.x, 0, wind_direction.z, wind_strength))


# ------------------------------------------------------------------
# weather (HNWeather)

enum RainPhase { PAUSE, LIGHT, HEAVY }

var _phase := RainPhase.LIGHT
var _rain_target := 0.3
var _phase_end := 0.0
var _transition := 6.0


func _weather_ready() -> void:
	rain_intensity = cfg["weather"]["previewIntensity"]
	_next_rain_phase(true)


func _next_rain_phase(first := false) -> void:
	var r := _rng.randf()

	match _phase:
		RainPhase.PAUSE:
			_phase = RainPhase.LIGHT if r < 0.65 else RainPhase.HEAVY
		RainPhase.LIGHT:
			_phase = RainPhase.HEAVY if r < 0.45 else (RainPhase.PAUSE if r < 0.7 else RainPhase.LIGHT)
		_:
			_phase = RainPhase.LIGHT if r < 0.7 else RainPhase.PAUSE

	if first:
		_phase = RainPhase.LIGHT

	match _phase:
		RainPhase.PAUSE:
			_rain_target = _rng.randf_range(0.0, 0.06)
			_phase_end = _t + _rng.randf_range(7, 22)
		RainPhase.LIGHT:
			_rain_target = _rng.randf_range(0.22, 0.45)
			_phase_end = _t + _rng.randf_range(18, 55)
		_:
			_rain_target = _rng.randf_range(0.75, 1.0)
			_phase_end = _t + _rng.randf_range(12, 40)

	_transition = _rng.randf_range(3, 11)


func _weather_update(dt: float) -> void:
	if _t >= _phase_end:
		_next_rain_phase()

	var swell := (perlin(_t * 0.11, 3.7) - 0.5) * 0.18
	var goal := clampf(_rain_target + (swell if _rain_target > 0.1 else 0.0), 0.0, 1.0)

	if _test:
		goal = 0.75
	elif rain_strength >= 0.0:
		goal = rain_strength

	rain_intensity = move_toward(rain_intensity, goal, dt / _transition)

	var wet_goal := 1.0 if rain_intensity > 0.05 else 0.7
	wetness = move_toward(wetness, wet_goal, dt * (0.08 if wet_goal > wetness else 0.004))

	_set_param("hn_rain", rain_intensity)
	_set_param("hn_wetness", wetness)

	var cam := get_viewport().get_camera_3d()

	if rain:
		rain.amount_ratio = clampf(rain_intensity, 0.0, 1.0)

		if cam:
			rain.global_position = cam.global_position + Vector3.UP * 9.0 + wind_direction * 2.0

		var pm := rain.process_material as ParticleProcessMaterial

		if pm:
			var w := wind_strength * 3.5
			pm.direction = Vector3(wind_direction.x * w, -11.0, wind_direction.z * w).normalized()


# ------------------------------------------------------------------
# moon behind clouds (HNMoonClouds)

var cover := 0.35
var _c_from := 0.35
var _c_to := 0.35
var _c_t0 := 0.0
var _c_travel := 0.01
var _c_hold := 0.0
var _amb_base := 1.0


func _moon_ready() -> void:
	cover = cfg["moonClouds"]["previewCover"]
	_c_from = cover
	_c_to = cover


func _moon_update(_dt: float) -> void:
	var m: Dictionary = cfg["moonClouds"]

	if _t >= _c_hold and _t >= _c_t0 + _c_travel:
		_c_from = cover
		var r := _rng.randf()
		_c_to = _rng.randf_range(m["coverRange"][0], 0.25) if r < 0.2 else (_rng.randf_range(0.35, 0.8) if r < 0.75 else _rng.randf_range(0.85, m["coverRange"][1]))
		_c_travel = rr(m["travelTime"])
		_c_t0 = _t
		_c_hold = _t + _c_travel + rr(m["holdTime"])

	var k := smoothstep(0.0, 1.0, clampf((_t - _c_t0) / maxf(0.01, _c_travel), 0.0, 1.0))
	var wisp := (perlin(_t * 0.6, 1.3) - 0.5) * 0.12

	cover = clampf(lerpf(_c_from, _c_to, k) + wisp, 0.0, 1.0)

	if _test:
		cover = m["previewCover"]

	var vis := 1.0 - cover

	if moon:
		moon.light_energy = lerpf(m["moonIntensity"][0], m["moonIntensity"][1], vis * vis * (3.0 - 2.0 * vis))
		moon.shadow_opacity = lerpf(0.35, 0.95, vis)
		_set_param("hn_moon_dir", moon.global_basis.z)

	_set_param("hn_moon_cover", cover)

	if env:
		env.ambient_light_energy = _amb_base * (1.0 - m["ambientSwing"] + m["ambientSwing"] * vis)


# ------------------------------------------------------------------
# lightning (HNLightning)

var _l_next := 0.0
var _l_start := -1.0
var _far := 0.0
var _strokes: Array[float] = []
var _bolt_dir := Vector3.UP

var _moon_color := Color.WHITE
var _saved := false

var _fill: DirectionalLight3D
var _bolt: MeshInstance3D
var _bolt_mat: ShaderMaterial

var _thunder: AudioStreamPlayer
var _thunder_at := -1.0
var _thunder_d := 1000.0


func _lightning_ready() -> void:
	var L: Dictionary = cfg["lightning"]

	_l_next = _t + _rng.randf_range(8.0, 20.0)

	if _test:
		_l_next = 3.0

	_fill = DirectionalLight3D.new()
	_fill.shadow_enabled = false
	_fill.visible = false
	_fill.light_cull_mask = 4294967293
	add_child(_fill)

	_thunder = AudioStreamPlayer.new()
	_thunder.bus = "Master"
	add_child(_thunder)

	_bolt = MeshInstance3D.new()
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt.visible = false

	_bolt_mat = ShaderMaterial.new()
	_bolt_mat.shader = load("res://horror_neighborhood/shaders/hn_lightning_bolt.gdshader")
	_bolt_mat.set_shader_parameter("base_color", Color(L["boltColor"][0], L["boltColor"][1], L["boltColor"][2], 1))

	add_child(_bolt)


func _viewer() -> Vector3:
	var c := get_viewport().get_camera_3d()
	return c.global_position if c else global_position


func _fire() -> void:
	var L: Dictionary = cfg["lightning"]

	var n := _rng.randi_range(2, 4)
	_strokes.clear()

	var t := 0.0

	for i in n:
		_strokes.append(t)
		t += _rng.randf_range(0.04, 0.09)

	_l_start = _t
	_far = 1.0 if _rng.randf() < L["farChance"] and not _test else 0.0

	var d: float = _rng.randf_range(L["distance"][1] * 0.7, L["distance"][1]) if _far > 0.0 else _rng.randf_range(L["distance"][0], L["distance"][1] * 0.6)

	var v := _viewer()
	var cam := get_viewport().get_camera_3d()
	var az: float

	if cam and (_rng.randf() < 0.5 or _test):
		var fw := -cam.global_basis.z
		az = atan2(fw.x, fw.z) + deg_to_rad(_rng.randf_range(-25.0 if _test else -40.0, 25.0 if _test else 40.0))
	else:
		az = _rng.randf() * TAU

	var flat := Vector3(sin(az), 0, cos(az))
	var ground := Vector3(v.x, 0, v.z) + flat * minf(d, 1400.0)

	_build_bolt(ground, v, 5 if _far > 0.0 else 7)

	if L["thunder"].size() > 0:
		_thunder_at = _t + d / 343.0
		_thunder_d = d

	_l_next = _t + rr(L["interval"])


func _play_thunder() -> void:
	var L: Dictionary = cfg["lightning"]
	var clips: Array = L["thunder"]

	_thunder.stream = load(clips[_rng.randi() % clips.size()])

	var near := inverse_lerp(L["distance"][1], L["distance"][0], _thunder_d)

	_thunder.pitch_scale = lerpf(0.85, 1.05, near)
	_thunder.volume_db = linear_to_db(lerpf(L["thunderVolume"][0], L["thunderVolume"][1], near) * cfg["ambience"]["master"] * 2.0)
	_thunder.play()


func _build_bolt(ground: Vector3, viewer: Vector3, depth: int) -> void:
	var L: Dictionary = cfg["lightning"]

	var top := ground + Vector3(_rng.randf_range(-60, 60), L["boltHeight"], _rng.randf_range(-60, 60))
	_bolt_dir = (top.lerp(ground, 0.5) - viewer).normalized()

	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()

	var dist := viewer.distance_to(ground)
	var w := clampf(dist * 0.0032, 1.0, 5.0)

	_channel(top, ground, depth + 1, 0.3, w, 1.0, viewer, verts, cols, idx, 3)

	var k := minf(1.0, 380.0 / maxf(1.0, dist))

	for i in verts.size():
		verts[i] = viewer + (verts[i] - viewer) * k

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(0, _bolt_mat)
	_bolt.mesh = mesh


func _channel(a: Vector3, b: Vector3, depth: int, jag: float, w: float, bright: float, viewer: Vector3, V: PackedVector3Array, C: PackedColorArray, T: PackedInt32Array, forks: int) -> void:
	var pts: Array[Vector3] = [a, b]

	for dd in depth:
		var np: Array[Vector3] = []

		for i in pts.size() - 1:
			var p := pts[i]
			var q := pts[i + 1]
			var ln := p.distance_to(q)

			np.append(p)

			var side := (q - p).normalized().cross((viewer - p).normalized()).normalized()
			np.append((p + q) * 0.5 + (side * _rng.randf_range(-1, 1) + Vector3.UP * _rng.randf_range(-0.25, 0.25)) * ln * jag)

		np.append(pts[pts.size() - 1])
		pts = np

	_ribbon(pts, w * 5.0, bright * 0.12, viewer, V, C, T)
	_ribbon(pts, w, bright, viewer, V, C, T)

	var nf := forks + _rng.randi_range(1, 3) if forks > 0 else 0

	for f in nf:
		# Corregido: realizar la división con decimales antes de convertir a entero.
		var limite: int = maxi(2, int(float(pts.size()) * 2.0 / 3.0))
		var i: int = _rng.randi_range(1, limite - 1)

		var s := pts[i]
		var ln2 := a.distance_to(b) * _rng.randf_range(0.12, 0.35)
		var dir := (b - a).normalized() + Vector3(_rng.randf_range(-1.4, 1.4), _rng.randf_range(0.1, 0.5), _rng.randf_range(-1.4, 1.4))

		_channel(s, s + dir.normalized() * ln2, maxi(4, depth - 2), 0.32, w * 0.4, bright * 0.5, viewer, V, C, T, forks - 1 if forks > 1 else 0)


func _ribbon(pts: Array[Vector3], w: float, bright: float, viewer: Vector3, V: PackedVector3Array, C: PackedColorArray, T: PackedInt32Array) -> void:
	var b0 := V.size()

	for i in pts.size():
		var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var side := t.cross((viewer - pts[i]).normalized()).normalized() * (w * 0.5)
		var fade := lerpf(1.0, 0.6, float(i) / float(pts.size() - 1))
		var c := Color(1, 1, 1, bright * fade)

		V.append(pts[i] - side)
		V.append(pts[i] + side)
		C.append(c)
		C.append(c)

		if i > 0:
			var k := b0 + i * 2
			T.append_array(PackedInt32Array([k - 2, k - 1, k, k - 1, k + 1, k]))


func _level(t: float) -> float:
	var v := 0.0

	for i in _strokes.size():
		var dt := t - _strokes[i]

		if dt < 0.0:
			continue

		v = maxf(v, (1.0 - 0.12 * i) * exp(-dt / 0.035))

	var last := _strokes[_strokes.size() - 1] if _strokes.size() > 0 else 0.0
	var glow := 0.18 * exp(-(t - last) / 0.25) if t >= last else 0.0

	return clampf(maxf(v, glow), 0.0, 1.0)


func _lightning_update(_dt: float) -> void:
	if lightning_enabled and _t >= _l_next:
		_fire()

	if _thunder_at > 0.0 and _t >= _thunder_at:
		_thunder_at = -1.0
		_play_thunder()

	var t := _t - _l_start if _l_start >= 0.0 else 99.0
	_apply_flash(_level(t) if t < 1.5 else 0.0)


func _apply_flash(lv: float) -> void:
	var L: Dictionary = cfg["lightning"]
	var street := lv * (1.0 - 0.85 * _far)

	flash = lv

	_set_param("hn_flash", Vector4(_bolt_dir.x, _bolt_dir.y, _bolt_dir.z, lv * (0.55 if _far > 0.0 else 1.0)))

	_bolt.visible = lv > 0.01
	_bolt_mat.set_shader_parameter("level", clampf(lv * 1.6, 0.0, 1.0))

	if not moon:
		return

	var fc := Color(L["flashColor"][0], L["flashColor"][1], L["flashColor"][2])

	if street > 0.002:
		if not _saved:
			_moon_color = moon.light_color
			_saved = true

		moon.light_color = fc
		moon.light_energy += L["flashIntensity"] * 0.5 * street

		var flat := Vector3(_bolt_dir.x, 0, _bolt_dir.z)

		if flat.length_squared() < 1e-4:
			flat = Vector3.FORWARD

		var toward := flat.normalized() * 0.8 + Vector3.UP * 0.6

		_fill.look_at_from_position(
			Vector3.ZERO,
			-toward,
			Vector3.UP if absf(toward.normalized().y) < 0.99 else Vector3.FORWARD
		)

		_fill.light_color = fc
		_fill.light_energy = L["fillIntensity"] * street
		_fill.visible = true
		moon.shadow_opacity = 1.0

		if env:
			env.ambient_light_energy *= 1.0 + L["ambientBoost"] * street
	else:
		_fill.visible = false

		if _saved:
			moon.light_color = _moon_color
			_saved = false


# ------------------------------------------------------------------
# ambience (HNAmbience)

var _beds: Array = []
var _events: Array = []
var _pool: Array[AudioStreamPlayer3D] = []

var _duck := 1.0
var _next_silence := 0.0
var _silence_end := 0.0
var _silent := false


func _ambience_ready() -> void:
	var A: Dictionary = cfg["ambience"]

	for b in A["beds"]:
		var p := get_node_or_null(b["player"])

		if p == null:
			continue

		var bed := {
			"node": p,
			"kind": int(b["kind"]),
			"volume": float(b["volume"]),
			"swing": float(b["swing"]),
			"seed": _rng.randf() * 100.0
		}

		p.pitch_scale = _rng.randf_range(0.94, 1.05)
		p.volume_db = -80.0
		p.finished.connect(func() -> void: p.play())
		p.play(_rng.randf_range(0.0, 0.95) * p.stream.get_length())

		_beds.append(bed)

	for e in A["events"]:
		var ev: Dictionary = e.duplicate()
		ev["next"] = _t + _rng.randf_range(float(e["interval"][0]) * 0.3, float(e["interval"][1]))

		if _test:
			ev["next"] = 5.0 + _events.size() * 3.0

		_events.append(ev)

	for i in int(A["voices"]):
		var s := AudioStreamPlayer3D.new()
		s.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		s.unit_size = 4.0
		s.max_distance = 140.0
		s.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(s)
		_pool.append(s)

	_next_silence = _t + rr(A["silenceInterval"])


func _ambience_update(dt: float) -> void:
	var A: Dictionary = cfg["ambience"]

	if not _silent and _t >= _next_silence and not _test:
		_silent = true
		_silence_end = _t + rr(A["silenceLength"])

	if _silent and _t >= _silence_end:
		_silent = false
		_next_silence = _t + rr(A["silenceInterval"])

		var breakers := _events.filter(func(e: Dictionary) -> bool: return e["breaksSilence"] and e["clips"].size() > 0)

		if breakers.size() > 0:
			_fire_event(breakers[_rng.randi() % breakers.size()])

		_duck = 0.8

	_duck = move_toward(_duck, A["silenceDepth"] if _silent else 1.0, dt * (0.35 if _silent else 0.6))

	var wind := clampf(wind_strength / 1.4, 0.0, 1.0)

	for b in _beds:
		var drive: float = lerpf(0.05, 1.0, rain_intensity) if b["kind"] == 0 else (lerpf(0.25, 1.0, wind) if b["kind"] == 1 else 1.0)
		var sw: float = 1.0 - b["swing"] + b["swing"] * perlin(b["seed"], _t * 0.045) * 2.0
		var vol := clampf(b["volume"] * drive * sw * _duck * A["master"], 0.0, 1.0)

		(b["node"] as Node).set("volume_db", linear_to_db(maxf(vol, 1e-4)))

	if _silent:
		return

	for e in _events:
		if _t < e["next"] or e["clips"].size() == 0:
			continue

		_fire_event(e)
		e["next"] = _t + rr(e["interval"])


func _fire_event(e: Dictionary) -> void:
	var s: AudioStreamPlayer3D = null

	for p in _pool:
		if not p.playing:
			s = p
			break

	if s == null:
		return

	var lp := _viewer()
	var ang := _rng.randf() * TAU
	var d := rr(e["distance"])

	s.global_position = lp + Vector3(cos(ang) * d, _rng.randf_range(0, 3), sin(ang) * d)

	var clips: Array = e["clips"]
	s.stream = load(clips[_rng.randi() % clips.size()])
	s.pitch_scale = rr(e["pitch"])
	s.volume_db = linear_to_db(clampf(rr(e["volume"]) * cfg["ambience"]["master"], 0.0001, 1.0))
	s.play()

	print("HN_EVENT ", e["name"], " at ", snappedf(_t, 0.1))


# ------------------------------------------------------------------
# Lite: settings and shader parameters

const LITE_PARAMS: Array[StringName] = [
	&"hn_wind",
	&"hn_rain",
	&"hn_wetness",
	&"hn_moon_cover",
	&"hn_moon_dir",
	&"hn_flash"
]

var _params := {}
var _param_mats: Array[ShaderMaterial] = []
var _param_seen := {}
var _fog_base := Vector4.ZERO


func _lite_ready() -> void:
	if random_seed != 0:
		_rng.seed = random_seed
		_seed = _rng.randf() * 100.0

	cfg["lightning"]["interval"] = [lightning_interval.x, lightning_interval.y]

	if DisplayServer.get_name() == "headless":
		# no audio output when headless (dummy driver): it never frees started sounds, so start none
		cfg["ambience"]["beds"] = []
		cfg["lightning"]["thunder"] = []


func _lite_after_ready() -> void:
	if rain_strength >= 0.0:
		rain_intensity = rain_strength

	if fog_mat:
		_fog_base = fog_mat.get_shader_parameter("hn_fog")

	_apply_fog()
	_apply_flicker()

	var root := get_tree().current_scene if get_tree().current_scene else get_parent()
	_collect(root)

	if env and env.sky and env.sky.sky_material is ShaderMaterial:
		_add_mat(env.sky.sky_material as ShaderMaterial)

	get_tree().node_added.connect(_collect)


func _set_param(param: StringName, value: Variant) -> void:
	_params[param] = value

	for m in _param_mats:
		m.set_shader_parameter(param, value)


func _collect(n: Node) -> void:
	for c in [n] + n.find_children("*", "GeometryInstance3D", true, false):
		var g := c as GeometryInstance3D

		if g == null:
			continue

		if g.material_override is ShaderMaterial:
			_add_mat(g.material_override as ShaderMaterial)

		if g is MeshInstance3D:
			var mi := g as MeshInstance3D

			if mi.mesh == null:
				continue

			for s in mi.mesh.get_surface_count():
				if mi.get_active_material(s) is ShaderMaterial:
					_add_mat(mi.get_active_material(s) as ShaderMaterial)


func _add_mat(m: ShaderMaterial) -> void:
	if m.shader == null or _param_seen.has(m.get_instance_id()):
		return

	_param_seen[m.get_instance_id()] = true

	var names := m.shader.get_shader_uniform_list().map(func(u: Dictionary) -> StringName: return StringName(u["name"]))

	for p in LITE_PARAMS:
		if p in names:
			_param_mats.append(m)

			for k in _params:
				m.set_shader_parameter(k, _params[k])

			return


func _apply_fog() -> void:
	if fog_mat and _fog_base != Vector4.ZERO:
		fog_mat.set_shader_parameter(
			"hn_fog",
			Vector4(
				_fog_base.x * fog_density,
				_fog_base.y,
				_fog_base.z * fog_density,
				_fog_base.w
			)
		)

	if env and env.fog_enabled:
		env.fog_density = 0.03 * fog_density


func _apply_flicker() -> void:
	if not is_inside_tree():
		return

	for n in get_parent().find_children("*", "Node3D", false, false):
		if "flicker" in n and "emission_color" in n:
			n.set("flicker", lamp_flicker)


func _exit_tree() -> void:
	# stop every sound under the street when it leaves the tree (closing the game too): stopped playbacks are freed
	# by the audio server, playing ones would still hold their streams at exit
	for p in get_parent().find_children("*", "", true, false):
		if p is AudioStreamPlayer or p is AudioStreamPlayer3D:
			p.stop()
