extends Control

# ==========================================================
# MOBILE CONTROLS - GODOT 4.x
# Android:
#   - Toca y arrastra en la esquina inferior izquierda: caminar.
#   - El lado derecho queda libre para girar la camara.
# PC:
#   - El joystick se oculta; se conservan teclado y mouse.
# ==========================================================

@export_range(0.05, 0.20, 0.01) var radio_porcentaje: float = 0.12
@export_range(0.0, 0.40, 0.01) var zona_muerta: float = 0.15
@export_range(0.25, 0.60, 0.01) var ancho_zona_izquierda: float = 0.45
@export_range(0.50, 0.95, 0.01) var inicio_zona_inferior: float = 0.40
@export var mostrar_en_pc_para_pruebas: bool = false

const ACCION_IZQUIERDA: StringName = &"ui_left"
const ACCION_DERECHA: StringName = &"ui_right"
const ACCION_ARRIBA: StringName = &"ui_up"
const ACCION_ABAJO: StringName = &"ui_down"

var es_android: bool = false
var centro: Vector2 = Vector2.ZERO
var posicion_bolita: Vector2 = Vector2.ZERO
var radio: float = 70.0
var radio_bolita: float = 26.0

var dedo_joystick: int = -1
var joystick_activo: bool = false
var direccion: Vector2 = Vector2.ZERO


func _ready() -> void:
	# El nodo debe cubrir toda la pantalla y estar dentro de un CanvasLayer.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100

	es_android = OS.get_name() == "Android"
	visible = es_android or mostrar_en_pc_para_pruebas

	if not visible:
		return

	_configurar_posicion()
	get_viewport().size_changed.connect(_configurar_posicion)


func _configurar_posicion() -> void:
	var pantalla := get_viewport_rect().size
	if pantalla.x <= 0.0 or pantalla.y <= 0.0:
		return

	radio = clampf(minf(pantalla.x, pantalla.y) * radio_porcentaje, 55.0, 95.0)
	radio_bolita = radio * 0.36

	# Centro del joystick, en la parte inferior izquierda.
	centro = Vector2(pantalla.x * 0.16, pantalla.y * 0.79)
	posicion_bolita = centro
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible:
		return

	if event is InputEventScreenTouch:
		var p := _convertir_a_local(event.position)

		if event.pressed:
			if dedo_joystick == -1 and _esta_en_zona_joystick(p):
				dedo_joystick = event.index
				joystick_activo = true
				_actualizar_joystick(p)
				get_viewport().set_input_as_handled()
		elif event.index == dedo_joystick:
			_liberar_joystick()
			get_viewport().set_input_as_handled()

	elif event is InputEventScreenDrag:
		if event.index == dedo_joystick:
			_actualizar_joystick(_convertir_a_local(event.position))
			get_viewport().set_input_as_handled()


func _convertir_a_local(posicion_pantalla: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * posicion_pantalla


func _esta_en_zona_joystick(p: Vector2) -> bool:
	var pantalla := get_viewport_rect().size
	return (
		p.x <= pantalla.x * ancho_zona_izquierda
		and p.y >= pantalla.y * inicio_zona_inferior
	)


func _actualizar_joystick(p: Vector2) -> void:
	var desplazamiento := p - centro
	posicion_bolita = centro + desplazamiento.limit_length(radio)

	var valor := (desplazamiento / radio).limit_length(1.0)
	var fuerza := valor.length()

	if fuerza <= zona_muerta:
		direccion = Vector2.ZERO
	else:
		var fuerza_normalizada := (fuerza - zona_muerta) / (1.0 - zona_muerta)
		direccion = valor.normalized() * clampf(fuerza_normalizada, 0.0, 1.0)

	_actualizar_acciones()
	queue_redraw()


func _actualizar_acciones() -> void:
	# En Godot, ui_up equivale a avanzar si el Player usa Input.get_vector.
	_actualizar_eje(direccion.x, ACCION_IZQUIERDA, ACCION_DERECHA)
	_actualizar_eje(direccion.y, ACCION_ARRIBA, ACCION_ABAJO)


func _actualizar_eje(valor: float, negativa: StringName, positiva: StringName) -> void:
	if valor < -0.001:
		Input.action_release(positiva)
		Input.action_press(negativa, absf(valor))
	elif valor > 0.001:
		Input.action_release(negativa)
		Input.action_press(positiva, absf(valor))
	else:
		Input.action_release(negativa)
		Input.action_release(positiva)


func _liberar_joystick() -> void:
	dedo_joystick = -1
	joystick_activo = false
	direccion = Vector2.ZERO
	posicion_bolita = centro
	_actualizar_acciones()
	queue_redraw()


func _draw() -> void:
	if not visible:
		return

	# Base circular.
	draw_circle(centro, radio, Color(0.08, 0.11, 0.17, 0.62))
	draw_arc(
		centro, radio, 0.0, TAU, 64,
		Color(0.90, 0.94, 1.0, 0.95), 3.0, true
	)

	# Bolita movil.
	var color_bolita := Color(0.84, 0.89, 0.98, 0.97)
	if joystick_activo:
		color_bolita = Color(0.30, 0.68, 1.0, 1.0)

	draw_circle(posicion_bolita, radio_bolita, color_bolita)
	draw_arc(
		posicion_bolita, radio_bolita, 0.0, TAU, 48,
		Color.WHITE, 2.0, true
	)


func _exit_tree() -> void:
	Input.action_release(ACCION_IZQUIERDA)
	Input.action_release(ACCION_DERECHA)
	Input.action_release(ACCION_ARRIBA)
	Input.action_release(ACCION_ABAJO)
