# Horror Neighborhood - things the wind moves (Godot port of HNWindSway, HNSwing, HNWindDebris).
# Put on a pivot Node3D; its children are the meshes that move.
extends Node3D

enum Kind { SWAY, SWING, DEBRIS }
@export var kind: Kind = Kind.SWAY
@export var local_axis := Vector3.RIGHT
# sway
@export var gain := 18.0
@export var stiffness := 9.0
@export var damping := 1.6
@export var max_angle := 35.0
# swing
@export var length := 2.0
@export var push_interval := Vector2(5, 18)
@export var push_strength := Vector2(0.6, 1.6)
# debris
@export var gust_threshold := 0.75
@export var speed := 2.2
@export var leash := 14.0

const World := preload("res://horror_neighborhood/scripts/hn_world.gd")
var _rest: Basis; var _angle := 0.0; var _vel := 0.0; var _seed := 0.0; var _next := 0.0; var _t := 0.0
var _home: Vector3; var _dvel := Vector3.ZERO; var _spin := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	_rest = transform.basis
	_seed = _rng.randf() * 40.0
	_home = global_position
	if kind == Kind.SWING:
		_next = _rng.randf_range(1, 4); _angle = _rng.randf_range(-8, 8)

func _n(x: float, y: float) -> float:
	return 0.5 + 0.5 * sin(x * 1.7 + y * 2.3) * cos(y * 1.31 - x * 0.7)

func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	_t += delta
	match kind:
		Kind.SWAY:
			var axis_ws := (get_parent_node_3d().global_basis if get_parent_node_3d() else Basis()) * local_axis
			var facing := axis_ws.cross(Vector3.UP).normalized().dot(World.wind_direction)
			var push := World.wind_strength * facing * gain * (0.6 + _n(_seed, _t * 1.7))
			var acc := push - stiffness * _angle - damping * _vel
			_vel += acc * dt
			_angle = clampf(_angle + _vel * dt, -max_angle, max_angle)
			transform.basis = _rest * Basis(local_axis.normalized(), deg_to_rad(_angle))
		Kind.SWING:
			if _t >= _next:
				_vel += _rng.randf_range(push_strength.x, push_strength.y) * 40.0 * signf(_rng.randf() - 0.5)
				_next = _t + _rng.randf_range(push_interval.x, push_interval.y)
			var g := 9.81 / length
			var acc2 := -g * sin(deg_to_rad(_angle)) * rad_to_deg(1.0) - 0.12 * _vel + World.wind_strength * 4.0 * sin(_t * 0.7)
			_vel += acc2 * dt; _angle += _vel * dt
			transform.basis = _rest * Basis(local_axis.normalized(), deg_to_rad(_angle))
		Kind.DEBRIS:
			var w := World.wind_strength
			var drive := maxf(0.0, w - gust_threshold * (0.7 + _n(_seed, _t * 0.4) * 0.6))
			var target := World.wind_direction * drive * speed
			_dvel = _dvel.lerp(target, 1.0 - exp(-dt * (2.5 if drive > 0.0 else 4.0)))
			var p := global_position + _dvel * dt
			var lift := absf(sin(_t * 6.0 + _seed)) * 0.25 * drive if drive > 0.2 else 0.0
			p.y = _home.y + lift
			global_position = p
			_spin = lerpf(_spin, drive * 360.0, dt * 2.0)
			rotate(Vector3.UP, deg_to_rad(_spin * dt))
			if (p - _home).length_squared() > leash * leash:
				global_position = _home; _dvel = Vector3.ZERO
