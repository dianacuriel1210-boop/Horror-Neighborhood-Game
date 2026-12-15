
extends Area3D

@export var door_leaf: Node3D
@export var open_angle: float = 100.0
@export var open_speed: float = 0.8

var player_inside: CharacterBody3D = null
var has_opened := false
var is_animating := false
var closed_rotation: Vector3

func _ready() -> void:
	monitoring = true
	monitorable = true

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	if door_leaf:
		closed_rotation = door_leaf.rotation

	print("DoorArea listo.")

func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		player_inside = body as CharacterBody3D
		print("Jugador cerca de la puerta. Presiona F.")

func _on_body_exited(body: Node3D) -> void:
	if body == player_inside:
		player_inside = null
		print("Te alejaste de la puerta.")

func _process(_delta: float) -> void:
	if player_inside == null:
		return

	if has_opened or is_animating:
		return

	if Input.is_action_just_pressed("abrir_puerta"):
		if player_inside.get("has_key") == true:
			abrir_puerta()
		else:
			print("Necesitas una llave.")

func abrir_puerta() -> void:
	if door_leaf == null:
		push_error("No has asignado N0007_Leaf en Door Leaf.")
		return

	is_animating = true

	var tween = create_tween()
	tween.tween_property(
		door_leaf,
		"rotation:y",
		closed_rotation.y + deg_to_rad(open_angle),
		open_speed
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

	await tween.finished

	has_opened = true
	is_animating = false

	print("¡Puerta abierta!")
