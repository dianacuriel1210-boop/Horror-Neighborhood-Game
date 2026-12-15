# Horror Neighborhood - web demo only (Compatibility renderer). Not part of the pack.
# The pack's night look comes from a full-screen fog pass that reads the HDR scene and the depth buffer. In the browser
# renderer the screen copy is 8-bit linear (the night values, 0.3-3 % brightness, round to black) and the depth copy is
# not on the scale the pass expects, so the pass cannot run there. This script rebuilds the same look without it:
# - Godot's own fog (distance + height), computed per pixel inside each material, in the fog colour of the pack;
# - the pack's colour grade (grade_gain, saturation) moved onto the light sources, ambient, sky and emissive surfaces
#   (the grade is a per-channel scale of the linear scene, so scaling every light by it gives the same image);
# - the lamp light scattered in the fog as soft additive cones and head glows that follow each lamp's flicker.
extends Node

@export var demo_path: NodePath
var fog_density := 0.03
var fog_height := 1.2
var fog_height_density := 0.0   # Godot height fog depends on the surface height only (fogs the road at your feet): off
var fog_sky_affect := 0.65      # the pack fog has a haze term that covers ~2/3 of the upper sky too
var fog_energy := 1.0
var glow_head := 1.5
var glow_cone := 8.0
var exposure := 1.414
var sky_mul := 1.0
var ambient_mul := 1.0
var light_mul := 2.0     # lamps / window lights
var glow_white := 0.55   # lamp glows: HDR lamp colour washes toward white through the tonemapper
var pos_shadows := 0.0   # 0: no positional shadows, 2: street lamps only (cost in the browser)

var _demo: Node
var _fog_mat: ShaderMaterial
var _glows: Array = []   # [head material, cone material, index, base level]
var _grade := Vector3(1, 1, 1)
var _sat := 1.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():   # tuning: k=v
		if a.contains("=") and a.get_slice("=", 0) in self:
			set(a.get_slice("=", 0), float(a.get_slice("=", 1)))
	_demo = get_node(demo_path)
	var fog := _demo.get_node("Fog") as MeshInstance3D
	_fog_mat = fog.mesh.surface_get_material(0) as ShaderMaterial
	fog.visible = false
	var gg: Variant = _fog_mat.get_shader_parameter("grade_gain")
	_grade = gg if gg != null else Vector3.ONE
	var env := (_demo.get_node("WorldEnvironment") as WorldEnvironment).environment
	_sat = env.adjustment_saturation if env.adjustment_enabled else 1.0
	_environment(env)
	_grade_scene(_demo)
	_lamp_glows()

func _lin(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)

func _graded(v: Vector3) -> Vector3:
	v = v * _grade
	var lum := v.dot(Vector3(0.2126, 0.7152, 0.0722))
	return Vector3(lum, lum, lum).lerp(v, _sat)

func _col(v: Vector3, a := 1.0) -> Color:
	return Color(v.x, v.y, v.z, a).linear_to_srgb()

func _environment(env: Environment) -> void:
	env.glow_enabled = false          # glow switches this renderer to an 8-bit linear buffer: the night goes black
	env.adjustment_enabled = false    # saturation is applied on the lights below
	env.tonemap_exposure = exposure
	env.ambient_light_color = _col(_graded(_lin(env.ambient_light_color)))
	env.ambient_light_energy *= ambient_mul
	var hf: Vector4 = _fog_mat.get_shader_parameter("hn_fog")
	var hc: Vector4 = _fog_mat.get_shader_parameter("hn_fog_color")
	var ml: Vector2 = _fog_mat.get_shader_parameter("moon_light")
	var fc := _graded(Vector3(hc.x, hc.y, hc.z) * lerpf(ml.y, ml.x, 0.35)) * fog_energy
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = _col(fc)
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.0
	env.fog_density = fog_density
	env.fog_sky_affect = fog_sky_affect
	env.fog_height = hc.w + fog_height
	env.fog_height_density = fog_height_density
	env.fog_aerial_perspective = 0.0
	env.volumetric_fog_enabled = false
	# sky: the same grade, applied at the end of the sky shader
	var sky_mat := env.sky.sky_material as ShaderMaterial
	if sky_mat:
		var sh := Shader.new()
		sh.code = sky_mat.shader.code.replace("uniform float sky_gain", "uniform vec3 web_tint = vec3(1.0);\nuniform float sky_gain") \
			.replace("COLOR = col * (AT_CUBEMAP_PASS ? 1.0 : sky_gain);", "COLOR = col * (AT_CUBEMAP_PASS ? 1.0 : sky_gain) * web_tint;")
		sky_mat.shader = sh
		sky_mat.set_shader_parameter("web_tint", _grade * sky_mul)
		# horizon band of the sky = the fog colour, so far houses melt into the sky like in the pack
		var sg: float = sky_mat.get_shader_parameter("sky_gain") if sky_mat.get_shader_parameter("sky_gain") != null else 0.6
		var t := _grade * sky_mul * sg
		sky_mat.set_shader_parameter("fog_color", _col(Vector3(fc.x / t.x, fc.y / t.y, fc.z / t.z)))
		sky_mat.set_shader_parameter("horizon_fog", 1.0)

func _grade_scene(root: Node) -> void:
	var done := {}
	for n in root.find_children("*", "", true, false):
		if n is Light3D:
			var l := n as Light3D
			l.light_color = _col(_graded(_lin(l.light_color)))
			if not (l is DirectionalLight3D):
				var street := l is SpotLight3D and (l as SpotLight3D).spot_range > 15.0
				if pos_shadows < 0.5 or (pos_shadows > 1.5 and not street):
					l.shadow_enabled = false
		if n is Light3D and not (n is DirectionalLight3D):
			(n as Light3D).light_energy *= light_mul
		if n.get_script() and "emission_color" in n:   # hn_light_flicker: writes emission = emission_color every frame
			n.set("emission_color", _col(_graded(_lin(n.get("emission_color")))))
			n.set("_base", float(n.get("_base")) * light_mul)    # it sets light_energy = _base x level every frame
			var eb: Variant = n.get("_extra_base")
			if eb is Array:
				for k in eb.size():
					eb[k] = float(eb[k]) * light_mul
		if n is GeometryInstance3D and n.material_override:
			_grade_mat(n.material_override, done)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			for s in mi.get_surface_override_material_count():
				var m := mi.get_active_material(s)
				if m:
					_grade_mat(m, done)
		elif n is GPUParticles3D:
			var dp := (n as GPUParticles3D).draw_pass_1
			if dp and dp.surface_get_material(0):
				_grade_mat(dp.surface_get_material(0), done)

func _grade_mat(m: Material, done: Dictionary) -> void:
	if done.has(m.get_instance_id()):
		return
	done[m.get_instance_id()] = true
	if m is StandardMaterial3D:
		var sm := m as StandardMaterial3D
		if sm.emission_enabled:
			sm.emission = _col(_graded(_lin(sm.emission)))
		if sm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
			var a := sm.albedo_color.a
			sm.albedo_color = _col(_graded(_lin(sm.albedo_color)), a)
	elif m is ShaderMaterial:
		var shm := m as ShaderMaterial
		for p in ["emission_color", "night_fill", "ambient_color", "moon_color"]:   # hn_interior_room
			var v: Variant = shm.get_shader_parameter(p)
			if v is Vector3:
				shm.set_shader_parameter(p, _graded(v))

# ------------------------------------------------------------------ lamp light in the fog
func _lamp_glows() -> void:
	var pos: PackedVector4Array = _fog_mat.get_shader_parameter("light_pos")
	var col: PackedVector4Array = _fog_mat.get_shader_parameter("light_col")
	var dir: PackedVector4Array = _fog_mat.get_shader_parameter("light_dir")
	var count := int((_fog_mat.get_shader_parameter("hn_fog_scatter") as Vector4).z)
	var cone_sh := Shader.new()
	cone_sh.code = CONE_SHADER
	var head_sh := Shader.new()
	head_sh.code = HEAD_SHADER
	for i in count:
		var p := pos[i]; var c := col[i]; var d := dir[i]
		var base := Vector3(c.x, c.y, c.z)
		if base.length() < 1e-3:
			continue
		var lc := _graded(base / maxf(base.x, maxf(base.y, base.z))).lerp(Vector3.ONE, glow_white)
		# head glow: camera-facing soft disc around the lamp head
		var head := MeshInstance3D.new()
		var q := QuadMesh.new(); q.size = Vector2(2.6, 2.6)
		var hm := ShaderMaterial.new(); hm.shader = head_sh
		q.material = hm; head.mesh = q
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		head.position = Vector3(p.x, p.y - 0.15, p.z)
		_demo.add_child(head)
		# cone: soft beam under the spot, fading toward the ground and toward its silhouette
		var cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		var hgt := p.y - 0.1
		var ca := clampf(d.w, 0.2, 0.99)
		var rb := minf(hgt * tan(acos(ca)) * 0.55, 4.5)
		cm.top_radius = 0.18; cm.bottom_radius = rb; cm.height = hgt; cm.radial_segments = 24; cm.rings = 1
		cm.cap_top = false; cm.cap_bottom = false
		var cmat := ShaderMaterial.new(); cmat.shader = cone_sh
		cmat.set_shader_parameter("h", hgt)
		cm.material = cmat; cone.mesh = cm
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone.position = Vector3(p.x, p.y - 0.1 - hgt * 0.5, p.z)
		_demo.add_child(cone)
		_glows.append([hm, cmat, i, base.x, lc])

const HEAD_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 tint = vec3(1.0, 0.6, 0.3);
uniform float level = 1.0;
void vertex() {   // camera-facing quad
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float g = exp(-r * r * 9.0) * 0.8 + exp(-r * 3.5) * 0.2;
	ALBEDO = tint * level * g * clamp(1.0 - r, 0.0, 1.0);
}
"""

const CONE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 tint = vec3(1.0, 0.6, 0.3);
uniform float level = 1.0;
uniform float h = 6.0;
varying float yfrac;
void vertex() { yfrac = clamp(VERTEX.y / h + 0.5, 0.0, 1.0); }
void fragment() {
	float edge = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float soft = edge * edge;
	float fall = yfrac * yfrac * (0.35 + 0.65 * yfrac);
	ALBEDO = tint * level * soft * fall;
}
"""

func _process(_dt: float) -> void:
	if _glows.is_empty():
		return
	var col: PackedVector4Array = _fog_mat.get_shader_parameter("light_col")
	for g in _glows:
		var lv := clampf(col[g[2]].x / maxf(g[3], 1e-3), 0.0, 1.5)
		var lc: Vector3 = g[4]
		(g[0] as ShaderMaterial).set_shader_parameter("tint", lc)
		(g[0] as ShaderMaterial).set_shader_parameter("level", 0.5 * lv * glow_head)
		(g[1] as ShaderMaterial).set_shader_parameter("tint", lc)
		(g[1] as ShaderMaterial).set_shader_parameter("level", 0.05 * lv * glow_cone)
