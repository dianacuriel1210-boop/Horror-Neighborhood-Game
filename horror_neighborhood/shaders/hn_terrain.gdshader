// Horror Neighborhood - yard ground (port of the URP Terrain/Lit set-up of HN_Demo's G_Terrain).
// 4 terrain layers blended by one splat map (R, G, B, A = layer 0..3), Unity terrain-layer tiling, diffuse remap tint,
// mask map (G = AO, A = smoothness remapped like Unity's maskMapRemapMin/Max).
shader_type spatial;

uniform sampler2D splat0 : hint_default_black, filter_linear, repeat_disable;
uniform vec2 terrain_size = vec2(220.0, 260.0);
uniform sampler2D albedo0 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D albedo1 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D albedo2 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D albedo3 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal0 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal1 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal2 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal3 : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mask0 : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D mask1 : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D mask2 : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D mask3 : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 tile_size = vec4(4.5, 3.5, 3.0, 2.5);   // metres per texture repeat, layer 0..3
uniform vec3 tint0 : source_color = vec3(0.6, 0.6, 0.58);
uniform vec3 tint1 : source_color = vec3(0.6, 0.6, 0.58);
uniform vec3 tint2 : source_color = vec3(0.6, 0.6, 0.58);
uniform vec3 tint3 : source_color = vec3(0.6, 0.6, 0.58);
uniform vec2 smooth_remap = vec2(0.3, 0.75);

void fragment() {
	vec4 sp = texture(splat0, UV);
	sp /= max(sp.r + sp.g + sp.b + sp.a, 1e-4);
	vec2 m = UV * terrain_size;
	vec2 u0 = m / tile_size.x, u1 = m / tile_size.y, u2 = m / tile_size.z, u3 = m / tile_size.w;
	vec3 alb = texture(albedo0, u0).rgb * tint0 * sp.r + texture(albedo1, u1).rgb * tint1 * sp.g
	         + texture(albedo2, u2).rgb * tint2 * sp.b + texture(albedo3, u3).rgb * tint3 * sp.a;
	vec3 nm = texture(normal0, u0).rgb * sp.r + texture(normal1, u1).rgb * sp.g + texture(normal2, u2).rgb * sp.b + texture(normal3, u3).rgb * sp.a;
	vec4 mk = texture(mask0, u0) * sp.r + texture(mask1, u1) * sp.g + texture(mask2, u2) * sp.b + texture(mask3, u3) * sp.a;
	ALBEDO = alb;
	NORMAL_MAP = nm;
	AO = mk.g;
	AO_LIGHT_AFFECT = 0.5;
	ROUGHNESS = 1.0 - mix(smooth_remap.x, smooth_remap.y, mk.a);
	METALLIC = 0.0;
}
