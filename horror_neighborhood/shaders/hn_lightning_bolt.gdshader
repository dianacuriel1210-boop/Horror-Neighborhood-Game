// Horror Neighborhood - lightning bolt (Godot port of HorrorNeighborhood/URP/LightningBolt): additive ribbons,
// vertex alpha = brightness along the channel, soft edge across the ribbon, level = flash level.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 base_color : source_color = vec4(0.75, 0.82, 1.0, 1.0);
uniform float level = 0.0;
uniform float intensity = 6.0;

void fragment() {
	ALBEDO = base_color.rgb * COLOR.a * level * intensity;
}
