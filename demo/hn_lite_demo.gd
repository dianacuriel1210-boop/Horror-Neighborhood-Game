# Horror Neighborhood Lite - demo scene: switches on the Compatibility-renderer look when needed (web export),
# shows the controls hint for a few seconds and the small credit label in the corner.
extends Node3D

@export var show_credit_label := true
@export var credit_text := "Horror Neighborhood Lite – Full street: devilmoonw.itch.io"
@export var show_controls_hint := true
@export var hint_seconds := 10.0
@export var street_path: NodePath = ^"Street"

@onready var _credit: Label = $HUD/Credit
@onready var _hint: Label = $HUD/Hint

func _ready() -> void:
	get_tree().auto_accept_quit = false   # closing the window: stop the sounds first (see _notification)
	# The Forward+ night look uses a full-screen fog pass that cannot run on the Compatibility renderer (web, mobile).
	# hn_compat_look.gd rebuilds the same look there from Godot's own fog, graded lights and lamp glow cones.
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		var look: Node = load("res://horror_neighborhood/scripts/hn_compat_look.gd").new()
		look.name = "CompatLook"
		look.set("demo_path", NodePath("../" + String(street_path)))
		var world := get_node_or_null(String(street_path) + "/HN_World")
		if world:
			look.set("fog_density", 0.03 * float(world.get("fog_density")))   # HN_World's fog multiplier
		add_child(look)
	_credit.text = credit_text
	_credit.visible = show_credit_label
	_hint.visible = show_controls_hint
	if show_controls_hint and hint_seconds > 0.0:
		var tw := create_tween()
		tw.tween_interval(hint_seconds)
		tw.tween_property(_hint, "modulate:a", 0.0, 2.0)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_quit_clean()

# Stop every sound, give the audio thread a moment to free them, then quit (a sound still playing at exit
# makes Godot print "ObjectDB instances leaked" / "resources still in use").
func _quit_clean() -> void:
	for p in find_children("*", "", true, false):
		if p is AudioStreamPlayer or p is AudioStreamPlayer3D:
			(p as Node).call("stop")
	await get_tree().create_timer(0.2).timeout
	get_tree().quit()
