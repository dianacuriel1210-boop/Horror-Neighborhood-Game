extends Button

@onready var luz: SpotLight3D = get_tree().current_scene.find_child("SpotLight3D", true, false)

func _ready():
	pressed.connect(_on_pressed)

func _on_pressed():
	if luz != null:
		luz.visible = true
		print("¡Linterna encendida!")
	else:
		print("No se encontró SpotLight3D")
