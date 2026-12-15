# Horror Neighborhood - failing lights (Godot port of HNLightFlicker).
# Window: long steady spells, sags, short outages, stutters. Streetlight: on / strobe / dark / relight pops / brownout,
# hard cut down, near-instant up. Slow: light behind an open door, breathing and slow sags.
# Drives the light(s), the emissive surfaces, the lamp's glow in the fog (fog_index), the hum and the clicks.
extends Node3D

enum Style { WINDOW, STREETLIGHT, SLOW }
@export var style: Style = Style.WINDOW
@export var target: NodePath
@export var extra: Array[NodePath] = []
@export var emissive: Array[NodePath] = []
@export var emission_color := Color(1, 0.62, 0.32)
@export var emission_intensity := 2.5
@export var fog_index := -1
@export var buzz: NodePath
@export var click_source: NodePath
@export var clicks: Array[String] = []
@export var flicker := true   # Lite: false = steady light (HN_World.lamp_flicker switches every lamp)

var _light: Light3D
var _base := 1.0
var _extra: Array[Light3D] = []; var _extra_base: Array[float] = []
var _mats: Array[StandardMaterial3D] = []
var _smats: Array[ShaderMaterial] = []
var _buzz: AudioStreamPlayer3D; var _click: AudioStreamPlayer3D
var _rng := RandomNumberGenerator.new()
var _t := 0.0; var _level := 1.0; var _goal := 1.0; var _next := 0.0; var _stutter_until := 0.0; var _seed := 0.0
enum Phase { ON, STROBE, DARK, RELIGHT, BROWNOUT }
var _phase := Phase.ON; var _phase_end := 0.0; var _toggle_at := 0.0; var _lit := true; var _pops := 0
var _slow_goal := 1.0; var _slow_next := 0.0
var _was_on := true; var _next_click := 0.0
var _fog_mat: ShaderMaterial
var _fog_base := Color(0, 0, 0, 0)

func _ready() -> void:
	_rng.randomize()
	_seed = _rng.randf() * 50.0
	_light = get_node_or_null(target) as Light3D
	if _light:
		_base = _light.light_energy
	for p in extra:
		var l := get_node_or_null(p) as Light3D
		if l:
			_extra.append(l); _extra_base.append(l.light_energy)
	for p in emissive:
		var mi := get_node_or_null(p) as MeshInstance3D
		if mi == null:
			continue
		for s in mi.mesh.get_surface_count():
			var am := mi.get_active_material(s)
			var m := am as StandardMaterial3D
			if m and m.emission_enabled:
				var u := m.duplicate() as StandardMaterial3D   # per lamp, like Unity's MaterialPropertyBlock
				mi.set_surface_override_material(s, u)
				_mats.append(u)
			elif am is ShaderMaterial and (am as ShaderMaterial).get_shader_parameter("lamp_level") != null:
				var su := am.duplicate() as ShaderMaterial    # interior room lamp: emission_color x lamp_level
				mi.set_surface_override_material(s, su)
				_smats.append(su)
	_buzz = get_node_or_null(buzz) as AudioStreamPlayer3D
	_click = get_node_or_null(click_source) as AudioStreamPlayer3D
	if DisplayServer.get_name() == "headless":   # Lite: no audio output headless (dummy driver never frees sounds)
		_buzz = null; _click = null
	if _buzz and _buzz.stream:
		_buzz.finished.connect(func() -> void: _buzz.play())
		_buzz.play(_rng.randf() * _buzz.stream.get_length())
	var fog := get_node_or_null("/root").find_child("Fog", true, false) as MeshInstance3D
	if fog and fog_index >= 0:
		_fog_mat = fog.mesh.surface_get_material(0) as ShaderMaterial
		var arr: PackedVector4Array = _fog_mat.get_shader_parameter("light_col")
		var v := arr[fog_index]
		_fog_base = Color(v.x, v.y, v.z, v.w)
	if style == Style.STREETLIGHT:
		_start_phase(Phase.ON if _rng.randf() < 0.5 else Phase.STROBE)
	else:
		_schedule()

func _schedule() -> void:
	var r := _rng.randf()
	if r < 0.55:
		_goal = _rng.randf_range(0.85, 1.0); _next = _t + _rng.randf_range(3, 14)
	elif r < 0.85:
		_goal = _rng.randf_range(0.35, 0.7); _next = _t + _rng.randf_range(0.08, 0.6)
	else:
		_goal = 0.0; _next = _t + _rng.randf_range(0.4, 5)
	if _rng.randf() < 0.25:
		_stutter_until = _t + _rng.randf_range(0.3, 1.4)

func _window_level(dt: float) -> float:
	if _t >= _next:
		_schedule()
	var goal := _goal
	if _t < _stutter_until:
		goal *= _rng.randf_range(0.0, 0.4) if _rng.randf() < 0.5 else 1.0
	var speed := 30.0 if goal < _level else 14.0
	_level = lerpf(_level, goal, 1.0 - exp(-dt * speed))
	return _level

func _slow_level(dt: float) -> float:
	if _t >= _slow_next:
		var r := _rng.randf()
		if r < 0.7:
			_slow_goal = _rng.randf_range(0.85, 1.0); _slow_next = _t + _rng.randf_range(4, 12)
		elif r < 0.93:
			_slow_goal = _rng.randf_range(0.35, 0.6); _slow_next = _t + _rng.randf_range(1.5, 4)
		else:
			_slow_goal = 0.05; _slow_next = _t + _rng.randf_range(1.5, 3.5)
	_level = lerpf(_level, _slow_goal, 1.0 - exp(-dt * 1.2))
	return _level * (0.9 + 0.1 * _noise(_seed + 7.0, _t * 0.6))

func _start_phase(p: Phase) -> void:
	_phase = p
	match p:
		Phase.ON: _phase_end = _t + _rng.randf_range(0.8, 4.5); _lit = true
		Phase.STROBE: _phase_end = _t + _rng.randf_range(0.35, 1.8); _toggle_at = _t
		Phase.DARK: _phase_end = _t + (_rng.randf_range(3.5, 7) if _rng.randf() < 0.2 else _rng.randf_range(0.4, 2.5)); _lit = false
		Phase.RELIGHT: _pops = _rng.randi_range(2, 4); _toggle_at = _t; _lit = false; _phase_end = INF
		Phase.BROWNOUT: _phase_end = _t + _rng.randf_range(0.6, 2.2)

func _next_phase() -> void:
	var r := _rng.randf()
	match _phase:
		Phase.ON: _start_phase(Phase.STROBE if r < 0.5 else (Phase.DARK if r < 0.8 else Phase.BROWNOUT))
		Phase.STROBE: _start_phase(Phase.ON if r < 0.55 else Phase.DARK)
		Phase.DARK: _start_phase(Phase.RELIGHT)
		Phase.RELIGHT: _start_phase(Phase.ON if r < 0.8 else Phase.STROBE)
		Phase.BROWNOUT: _start_phase(Phase.ON if r < 0.6 else Phase.STROBE)

func _street_level(dt: float) -> float:
	if _t >= _phase_end:
		_next_phase()
	var goal := 1.0
	match _phase:
		Phase.STROBE:
			if _t >= _toggle_at:
				_lit = not _lit
				_toggle_at = _t + (_rng.randf_range(0.03, 0.14) if _lit else _rng.randf_range(0.02, 0.18))
			goal = _rng.randf_range(0.75, 1.0) if _lit else _rng.randf_range(0.0, 0.06)
		Phase.RELIGHT:
			if _t >= _toggle_at:
				_lit = not _lit
				if _lit:
					_pops -= 1
					if _pops <= 0:
						_next_phase(); _level = 1.0; return _level
				_toggle_at = _t + (_rng.randf_range(0.04, 0.12) if _lit else _rng.randf_range(0.15, 0.7))
			goal = _rng.randf_range(0.6, 1.0) if _lit else 0.0
		Phase.DARK: goal = 0.0
		Phase.BROWNOUT: goal = 0.25 + _noise(_seed + 3.0, _t * 7.0) * 0.3
	var speed := 80.0 if goal < _level else 45.0
	_level = lerpf(_level, goal, 1.0 - exp(-dt * speed))
	return _level

func _noise(x: float, y: float) -> float:
	return 0.5 + 0.5 * sin(x * 1.7 + y * 2.3) * cos(y * 1.31 - x * 0.7)

func _process(dt: float) -> void:
	_t += dt
	var lv := 1.0 if not flicker else _street_level(dt) if style == Style.STREETLIGHT else (_slow_level(dt) if style == Style.SLOW else _window_level(dt))
	var hum := 1.0 + (_noise(_seed, _t * 9.0) - 0.5) * 0.06
	var v := lv * hum
	if _light:
		_light.light_energy = _base * v; _light.visible = v > 0.01
	for i in _extra.size():
		_extra[i].light_energy = _extra_base[i] * v; _extra[i].visible = v > 0.01
	for sm in _smats:
		sm.set_shader_parameter("lamp_level", v)
	for m in _mats:
		m.emission = emission_color
		m.emission_energy_multiplier = emission_intensity * v
	if _fog_mat:
		var arr: PackedVector4Array = _fog_mat.get_shader_parameter("light_col")
		arr[fog_index] = Vector4(_fog_base.r * v, _fog_base.g * v, _fog_base.b * v, _fog_base.a)
		_fog_mat.set_shader_parameter("light_col", arr)
	var burst := (_phase == Phase.STROBE or _phase == Phase.RELIGHT) if style == Style.STREETLIGHT else _t < _stutter_until
	if _buzz:
		_buzz.volume_db = linear_to_db(maxf(0.11 * v * (1.3 if burst else 1.0), 1e-4))
	var on := lv > 0.35
	if on != _was_on and _click and clicks.size() > 0 and _t >= _next_click:
		_click.stream = load(clicks[_rng.randi() % clicks.size()])
		_click.pitch_scale = _rng.randf_range(0.85, 1.15)
		_click.volume_db = linear_to_db(_rng.randf_range(0.06, 0.1) if on else _rng.randf_range(0.045, 0.07))
		_click.play()
		_next_click = _t + 0.25
	_was_on = on
