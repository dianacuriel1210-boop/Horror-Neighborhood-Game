extends Node3D

@export var distancia_recogida: float = 2.5

var jugador: CharacterBody3D = null
var linterna: Node3D = null
var camara: Camera3D = null
var luz: Light3D = null

var recogida: bool = false
var encendida: bool = false


func _ready() -> void:
	var escena = get_tree().current_scene

	if escena == null:
		push_error("No se encontró la escena principal.")
		return

	jugador = escena.get_node_or_null("Player") as CharacterBody3D

	if jugador == null:
		push_error("No se encontró Player.")
		return

	linterna = get_node_or_null("survival-flashlight") as Node3D

	if linterna == null:
		push_error("No se encontró survival-flashlight.")
		return

	camara = jugador.get_node_or_null("Camera3D") as Camera3D

	if camara == null:
		push_error("No se encontró Camera3D.")
		return

	# Buscar automáticamente una luz dentro de la linterna
	luz = buscar_luz(linterna)

	if luz != null:
		luz.visible = false

	print("Linterna preparada.")


func buscar_luz(nodo: Node) -> Light3D:
	for hijo in nodo.get_children():
		if hijo is Light3D:
			return hijo

		var resultado = buscar_luz(hijo)
		if resultado != null:
			return resultado

	return null


func _process(_delta: float) -> void:
	if not recogida:
		if is_instance_valid(jugador):
			var distancia = jugador.global_position.distance_to(
				global_position
			)

			if distancia <= distancia_recogida:
				if Input.is_action_just_pressed("interactuar"):
					recoger_linterna()

	else:
		if Input.is_action_just_pressed("encender"):
			cambiar_luz()


func recoger_linterna() -> void:
	if recogida or not is_instance_valid(camara):
		return

	recogida = true

	linterna.reparent(camara, false)
	linterna.position = Vector3(0.35, -0.30, -0.55)
	linterna.rotation_degrees = Vector3.ZERO
	linterna.visible = true

	if luz != null:
		luz.visible = false

	print("¡HAS RECOGIDO LA LINTERNA!")

	queue_free()


func cambiar_luz() -> void:
	if not recogida:
		return

	if luz == null:
		push_error("No se encontró ninguna luz dentro de la linterna.")
		return

	encendida = not encendida
	luz.visible = encendida

	print("Linterna: ", "ENCENDIDA" if encendida else "APAGADA")
