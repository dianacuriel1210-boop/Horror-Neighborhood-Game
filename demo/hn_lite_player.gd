
extends CharacterBody3D

# ==========================================
# CONFIGURACIÓN DEL JUGADOR
# ==========================================

@export var walk_speed: float = 2.6
@export var sprint_speed: float = 5.0
@export var acceleration: float = 10.0
@export var gravity: float = 9.8
@export var mouse_sensitivity: float = 0.0022
@export var eye_height: float = 1.62
@export var head_bob: bool = true
@export var max_step: float = 0.4
@export var capture_on_start: bool = false

# ==========================================
# RUTAS
# ==========================================

@export var pickup_path: NodePath = NodePath("../FlashlightPickup")
@export var key_pickup_path: NodePath = NodePath("../KeyPickup")

@export var door_distance: float = 2.5
@export var restart_delay: float = 2.0

@onready var camera: Camera3D = $Camera3D

# ==========================================
# LINTERNA
# ==========================================

var flashlight: SpotLight3D = null
var flashlight_model: Node3D = null
var flashlight_holder: Node3D = null
var flashlight_orientation: Node3D = null
var pickup: Node3D = null

var has_flashlight: bool = false
var flashlight_on: bool = false

# ==========================================
# LLAVE
# ==========================================

var key_pickup: Node3D = null
var key_model: Node3D = null
var key_holder: Node3D = null
var has_key: bool = false

# ==========================================
# BOTONES CELULAR
# ==========================================

var boton_recoger: BaseButton = null
var boton_encender: BaseButton = null

# ==========================================
# REINICIO
# ==========================================

var reiniciando: bool = false
var punto_llegada: Node3D = null

# ==========================================
# CÁMARA
# ==========================================

var _yaw: float = 0.0
var _pitch: float = 0.0
var _bob: float = 0.0

# ==========================================
# CONTROLES ANDROID
# ==========================================

@export var sensibilidad_tactil: float = 0.004
@export_range(0.1, 0.9) var zona_mirada: float = 0.45

var es_android: bool = false
var dedo_mirando: int = -1

# ==========================================
# INICIAR JUGADOR
# ==========================================

func _ready() -> void:
	es_android = OS.has_feature("android")

	_yaw = rotation.y
	_pitch = camera.rotation.x

	camera.position.y = eye_height

	# BUSCAR AUTOMÁTICAMENTE EL PUNTO DE LLEGADA
	var escena := get_tree().current_scene
	punto_llegada = escena.find_child("PuntoLlegada", true, false) as Node3D

	if punto_llegada != null:
		print("PUNTO DE LLEGADA ENCONTRADO")
	else:
		push_warning("No se encontró el nodo PuntoLlegada. Revisa su nombre.")

	configurar_linterna()
	configurar_soporte_linterna()
	configurar_luz()

	configurar_soporte_llave()
	configurar_llave()

	conectar_botones_celular()

	if capture_on_start:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	print("JUGADOR PREPARADO")
	print("Movimiento: WASD / Flechas en PC")
	print("Movimiento Android: Joystick táctil")
	print("E: Recoger objetos")
	print("G: Encender/apagar linterna")


# ==========================================
# CÁMARA TÁCTIL ANDROID
# ==========================================

func _input(event: InputEvent) -> void:
	if not es_android or reiniciando:
		return

	var ancho: float = get_viewport().get_visible_rect().size.x
	var limite_mirada: float = ancho * zona_mirada

	if event is InputEventScreenTouch:
		if event.pressed:
			if event.position.x >= limite_mirada and dedo_mirando == -1:
				dedo_mirando = event.index
		else:
			if event.index == dedo_mirando:
				dedo_mirando = -1

	elif event is InputEventScreenDrag:
		if event.index == dedo_mirando:
			_yaw -= event.relative.x * sensibilidad_tactil
			_pitch -= event.relative.y * sensibilidad_tactil

			_pitch = clampf(
				_pitch,
				deg_to_rad(-85.0),
				deg_to_rad(85.0)
			)


# ==========================================
# CONECTAR BOTONES DEL CELULAR
# ==========================================

func conectar_botones_celular() -> void:
	var escena := get_tree().current_scene

	if escena == null:
		push_warning("No se encontró la escena actual.")
		return

	var nodo_recoger: Node = escena.find_child("BotonInteractuar", true, false)

	if nodo_recoger != null and not (nodo_recoger is BaseButton):
		nodo_recoger = _buscar_primer_boton(nodo_recoger)

	if nodo_recoger is BaseButton:
		boton_recoger = nodo_recoger as BaseButton

		if not boton_recoger.pressed.is_connected(_on_boton_interactuar_pressed):
			boton_recoger.pressed.connect(_on_boton_interactuar_pressed)

		print("BOTÓN INTERACTUAR CONECTADO")
	else:
		push_warning("No se encontró el botón BotonInteractuar.")

	var nodo_encender: Node = escena.find_child("BotonLinterna", true, false)

	if nodo_encender == null:
		nodo_encender = escena.find_child("LINTERNA", true, false)

	if nodo_encender != null and not (nodo_encender is BaseButton):
		nodo_encender = _buscar_primer_boton(nodo_encender)

	if nodo_encender is BaseButton:
		boton_encender = nodo_encender as BaseButton

		if not boton_encender.pressed.is_connected(_on_boton_linterna_pressed):
			boton_encender.pressed.connect(_on_boton_linterna_pressed)

		print("BOTÓN LINTERNA CONECTADO")
	else:
		push_warning("No se encontró un botón dentro de LINTERNA.")


# ==========================================
# BUSCAR BOTONES DENTRO DE CONTENEDORES
# ==========================================

func _buscar_primer_boton(nodo: Node) -> BaseButton:
	for hijo in nodo.get_children():
		if hijo is BaseButton:
			return hijo as BaseButton

		var encontrado := _buscar_primer_boton(hijo)

		if encontrado != null:
			return encontrado

	return null


# ==========================================
# ACCIONES DE LOS BOTONES
# ==========================================

func _on_boton_interactuar_pressed() -> void:
	recoger_linterna()
	recoger_llave()


func _on_boton_linterna_pressed() -> void:
	toggle_flashlight()


# ==========================================
# CONFIGURAR LINTERNA
# ==========================================

func configurar_linterna() -> void:
	pickup = get_node_or_null(pickup_path) as Node3D

	if pickup == null:
		push_warning("No se encontró FlashlightPickup.")
		return

	flashlight_model = pickup.get_node_or_null("survival-flashlight") as Node3D

	if flashlight_model == null:
		push_warning("No se encontró survival-flashlight.")


func configurar_soporte_linterna() -> void:
	flashlight_holder = Node3D.new()
	flashlight_holder.name = "Flashlight"

	camera.add_child(flashlight_holder)
	flashlight_holder.position = Vector3(0.25, -0.05, -0.55)

	flashlight_orientation = Node3D.new()
	flashlight_orientation.name = "FlashlightOrientation"

	flashlight_holder.add_child(flashlight_orientation)


func configurar_luz() -> void:
	flashlight = SpotLight3D.new()
	flashlight.name = "SpotLight3D"

	flashlight_orientation.add_child(flashlight)

	flashlight.position = Vector3.ZERO
	flashlight.rotation_degrees = Vector3.ZERO
	flashlight.visible = false
	flashlight.light_energy = 7.0
	flashlight.spot_range = 25.0
	flashlight.spot_angle = 45.0


# ==========================================
# SOPORTE DE LLAVE
# ==========================================

func configurar_soporte_llave() -> void:
	key_holder = Node3D.new()
	key_holder.name = "KeyHolder"

	camera.add_child(key_holder)

	key_holder.position = Vector3(-0.35, -0.30, -0.55)
	key_holder.rotation_degrees = Vector3(0.0, 0.0, -15.0)


# ==========================================
# BUSCAR LLAVE
# ==========================================

func configurar_llave() -> void:
	key_pickup = get_node_or_null(key_pickup_path) as Node3D

	if key_pickup == null:
		push_warning("No se encontró KeyPickup.")
		return

	key_model = key_pickup.get_node_or_null("KeyModel") as Node3D

	if key_model == null:
		for child in key_pickup.get_children():
			if child is Node3D and not (child is Area3D):
				key_model = child as Node3D
				break

	if key_model == null:
		push_warning("No se encontró el modelo 3D de la llave.")
		return

	key_model.visible = true
	print("LLAVE ENCONTRADA")


# ==========================================
# CONTROLES DE PC
# ==========================================

func _unhandled_input(e: InputEvent) -> void:
	if reiniciando:
		return

	if e is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_yaw -= e.relative.x * mouse_sensitivity

			_pitch = clampf(
				_pitch - e.relative.y * mouse_sensitivity,
				deg_to_rad(-85.0),
				deg_to_rad(85.0)
			)

	elif e is InputEventMouseButton:
		if e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	elif e is InputEventKey and e.pressed and not e.echo:
		if e.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

		elif e.physical_keycode == KEY_G:
			toggle_flashlight()

	if InputMap.has_action("interactuar"):
		if Input.is_action_just_pressed("interactuar"):
			recoger_linterna()
			recoger_llave()

	if e is InputEventKey and e.pressed and not e.echo:
		if e.physical_keycode == KEY_E:
			recoger_linterna()
			recoger_llave()


# ==========================================
# RECOGER LINTERNA
# ==========================================

func recoger_linterna() -> void:
	if has_flashlight:
		return

	if not is_instance_valid(pickup):
		return

	if not is_instance_valid(flashlight_model):
		return

	var distancia := global_position.distance_to(pickup.global_position)

	if distancia > 2.5:
		print("ACÉRCATE A LA LINTERNA")
		return

	flashlight_model.reparent(flashlight_orientation, false)
	flashlight_model.position = Vector3.ZERO
	flashlight_model.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	flashlight_model.visible = true

	pickup.queue_free()
	pickup = null
	flashlight_model = null

	has_flashlight = true
	print("¡LINTERNA RECOGIDA!")


# ==========================================
# ENCENDER Y APAGAR LINTERNA
# ==========================================

func toggle_flashlight() -> void:
	if not has_flashlight:
		print("PRIMERO RECOGE LA LINTERNA")
		return

	flashlight_on = not flashlight_on
	flashlight.visible = flashlight_on

	if flashlight_on:
		print("LINTERNA ENCENDIDA")
	else:
		print("LINTERNA APAGADA")


# ==========================================
# RECOGER LLAVE
# ==========================================

func recoger_llave() -> void:
	if has_key:
		return

	if not is_instance_valid(key_pickup):
		return

	if not is_instance_valid(key_model):
		return

	var distancia := global_position.distance_to(key_pickup.global_position)

	if distancia > 2.5:
		print("ACÉRCATE A LA LLAVE")
		return

	key_model.reparent(key_holder, false)
	key_model.position = Vector3.ZERO
	key_model.rotation_degrees = Vector3.ZERO
	key_model.visible = true

	key_pickup.queue_free()
	key_pickup = null
	key_model = null

	has_key = true

	print("¡LLAVE RECOGIDA!")
	print("NUEVO OBJETIVO: LLEGA A LA CASA")


# ==========================================
# LLEGADA A LA CASA Y REINICIO
# ==========================================

func revisar_llegada_casa() -> void:
	if not has_key or reiniciando:
		return

	if not is_instance_valid(punto_llegada):
		return

	var jugador := Vector2(
		global_position.x,
		global_position.z
	)

	var puerta := Vector2(
		punto_llegada.global_position.x,
		punto_llegada.global_position.z
	)

	var distancia := jugador.distance_to(puerta)

	if distancia <= door_distance:
		reiniciando = true

		print("¡LLEGASTE A LA CASA!")
		print("REINICIANDO JUEGO...")

		velocity = Vector3.ZERO
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

		await get_tree().create_timer(restart_delay).timeout

		if is_inside_tree():
			get_tree().reload_current_scene()


# ==========================================
# MOVIMIENTO PRINCIPAL PC Y ANDROID
# ==========================================

func _physics_process(dt: float) -> void:
	if reiniciando:
		return

	rotation = Vector3(0.0, _yaw, 0.0)
	camera.rotation = Vector3(_pitch, 0.0, 0.0)

	var inp := Vector2.ZERO

	if es_android:
		inp = Input.get_vector(
			"ui_left",
			"ui_right",
			"ui_up",
			"ui_down",
			0.15
		)
	else:
		inp = Input.get_vector(
			"ui_left",
			"ui_right",
			"ui_up",
			"ui_down"
		)

		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
			inp.y = -1.0

		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
			inp.y = 1.0

		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			inp.x = -1.0

		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			inp.x = 1.0

	inp = inp.limit_length(1.0)

	var speed := walk_speed

	if not es_android and Input.is_physical_key_pressed(KEY_SHIFT):
		speed = sprint_speed

	var direccion := Vector3.ZERO

	direccion += global_transform.basis.x * inp.x
	direccion += global_transform.basis.z * inp.y

	direccion.y = 0.0

	if direccion.length() > 0.001:
		direccion = direccion.normalized()

	var want := direccion * speed

	var v := velocity
	var k := 1.0 - exp(-acceleration * dt)

	v.x = lerpf(v.x, want.x, k)
	v.z = lerpf(v.z, want.z, k)

	if is_on_floor():
		v.y = -0.5
	else:
		v.y -= gravity * dt

	velocity = v

	var before := global_position

	move_and_slide()
	_step_up(want, before, dt)

	var hs := Vector2(velocity.x, velocity.z).length()

	if head_bob and is_on_floor() and hs > 0.3:
		_bob += dt * hs * 2.6

	var bob := 0.0

	if head_bob:
		bob = sin(_bob * 2.0) * 0.025 * clampf(
			hs / walk_speed, 0.0, 1.5
		)

	camera.position.y = lerpf(
		camera.position.y,
		eye_height + bob,
		1.0 - exp(-12.0 * dt)
	)

	revisar_llegada_casa()


# ==========================================
# SUBIR ESCALONES
# ==========================================

func _step_up(want: Vector3, before: Vector3, dt: float) -> void:
	var wh := Vector3(want.x, 0.0, want.z)

	if wh.length() < 0.1 or not is_on_floor():
		return

	var moved := Vector3(
		global_position.x - before.x,
		0.0,
		global_position.z - before.z
	).length()

	if moved > wh.length() * dt * 0.5:
		return

	var dirn := wh.normalized()
	var ahead := global_position + dirn * 0.42

	var q := PhysicsRayQueryParameters3D.create(
		ahead + Vector3.UP * (max_step + 0.05),
		ahead + Vector3.DOWN * 0.05
	)

	q.exclude = [get_rid()]

	var hit := get_world_3d().direct_space_state.intersect_ray(q)

	if hit.is_empty():
		return

	var rise: float = hit.position.y - global_position.y

	if rise < 0.02 or rise > max_step or hit.normal.y < 0.7:
		return

	var up := Vector3(0.0, rise + 0.02, 0.0)

	if test_move(global_transform, up):
		return

	if test_move(global_transform.translated(up), dirn * 0.12):
		return

	global_position += up + dirn * 0.12
