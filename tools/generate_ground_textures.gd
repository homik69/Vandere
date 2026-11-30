extends SceneTree
## Generates the tileable ground textures for Terrain3D, packed the way it wants them:
##   *_albedo_height.png : RGB albedo, A height
##   *_normal_rough.png  : RGB normal (OpenGL), A roughness
## The grass ground is tuned to the colour of the Terrain3DParticles grass blades
## (addons/terrain_3d/extras/particle_example/grass.gdshader) so the blades fade into it.
##
## Run:  Godot --headless --path . -s res://tools/generate_ground_textures.gd
## then let the editor (or `Godot --headless --import`) import them.

const OUT := "res://main/resources/world/ground/"
const SIZE := 1024

var hgt := PackedFloat32Array()
var col := PackedColorArray()
var rough := PackedFloat32Array()


func _init():
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_grass()
	_save("grass", 6.0)
	_dirt()
	_save("dirt", 8.0)
	_rock()
	_save("rock", 10.0)
	quit()


func _reset():
	hgt.resize(SIZE * SIZE)
	col.resize(SIZE * SIZE)
	rough.resize(SIZE * SIZE)


## Seamless noise as floats 0..1.
func _noise(type: FastNoiseLite.NoiseType, period_px: float, seed_value: int, octaves := 4, cellular_return := FastNoiseLite.RETURN_DISTANCE) -> PackedFloat32Array:
	var n := FastNoiseLite.new()
	n.noise_type = type
	n.seed = seed_value
	n.frequency = 1.0 / period_px
	n.fractal_octaves = octaves
	n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	n.cellular_return_type = cellular_return
	n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	var img := n.get_seamless_image(SIZE, SIZE, false, false, 0.1, true)
	img.convert(Image.FORMAT_L8)
	var data := img.get_data()
	var out := PackedFloat32Array()
	out.resize(data.size())
	for i in data.size():
		out[i] = data[i] / 255.0
	return out


func _srgb(r: float, g: float, b: float) -> Color:
	return Color(r, g, b)


# --- Materials ------------------------------------------------------------------------

func _grass():
	_reset()
	var patches := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 260.0, 11, 4)
	var clumps := _noise(FastNoiseLite.TYPE_CELLULAR, 22.0, 12, 1)
	var fine := _noise(FastNoiseLite.TYPE_SIMPLEX, 3.0, 13, 2)
	var soil := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 120.0, 14, 3)
	# Brighter than the blades' raw albedo: the blades get backlight and wind
	# highlights, the ground doesn't, and from afar the ground has to read as the same field.
	var dark := _srgb(0.33, 0.38, 0.14)    # shaded ground under the blades
	var mid := _srgb(0.45, 0.48, 0.2)      # ~ the grass blades' base colour
	var light := _srgb(0.58, 0.6, 0.28)    # sunlit tips
	var dirt := _srgb(0.36, 0.29, 0.19)
	for i in SIZE * SIZE:
		var p := patches[i]
		var c := dark.lerp(mid, smoothstep(0.2, 0.55, p)).lerp(light, smoothstep(0.55, 0.9, p))
		var clump := 1.0 - clumps[i] # bright in the middle of a clump
		c = c.darkened(0.25 * (1.0 - clump)).lerp(light, 0.12 * fine[i])
		var s := smoothstep(0.68, 0.8, soil[i] + 0.15 * (fine[i] - 0.5))
		c = c.lerp(dirt.lerp(dirt.darkened(0.2), fine[i]), s * 0.85)
		col[i] = c
		hgt[i] = clampf(0.45 * clump + 0.35 * fine[i] + 0.2 * p - 0.25 * s, 0.0, 1.0)
		rough[i] = 0.92 - 0.08 * fine[i]


func _dirt():
	_reset()
	var base := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 180.0, 21, 5)
	var pebble := _noise(FastNoiseLite.TYPE_CELLULAR, 26.0, 22, 1)
	var pebble_id := _noise(FastNoiseLite.TYPE_CELLULAR, 26.0, 22, 1, FastNoiseLite.RETURN_CELL_VALUE)
	var grain := _noise(FastNoiseLite.TYPE_SIMPLEX, 2.5, 23, 2)
	var dirt_a := _srgb(0.45, 0.35, 0.25)
	var dirt_b := _srgb(0.33, 0.25, 0.17)
	var stone := _srgb(0.58, 0.55, 0.5)
	for i in SIZE * SIZE:
		var c := dirt_b.lerp(dirt_a, base[i]).lerp(dirt_b.darkened(0.2), 0.3 * grain[i])
		# Only some cells become pebbles; the rest stay soil.
		var is_pebble := pebble_id[i] > 0.66
		var d := pebble[i]
		var radius := lerpf(0.12, 0.42, fposmod(pebble_id[i] * 7.31, 1.0)) # varied pebble sizes
		var stone_mask := (1.0 - smoothstep(radius * 0.6, radius, d)) if is_pebble else 0.0
		var stone_col := stone.darkened(0.25 * pebble_id[i] + 0.15 * grain[i])
		col[i] = c.lerp(stone_col, stone_mask)
		hgt[i] = clampf(0.35 * base[i] + 0.15 * grain[i] + 0.55 * stone_mask * (1.0 - d), 0.0, 1.0)
		rough[i] = lerpf(0.88, 0.6, stone_mask)


func _rock():
	_reset()
	var layers := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 140.0, 31, 6)
	var cracks := _noise(FastNoiseLite.TYPE_CELLULAR, 110.0, 32, 1, FastNoiseLite.RETURN_DISTANCE2_SUB)
	var grain := _noise(FastNoiseLite.TYPE_SIMPLEX, 4.0, 33, 3)
	var moss := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 220.0, 34, 3)
	var rock_a := _srgb(0.52, 0.5, 0.47)
	var rock_b := _srgb(0.36, 0.35, 0.34)
	var moss_col := _srgb(0.3, 0.36, 0.15)
	for i in SIZE * SIZE:
		var crack := 1.0 - smoothstep(0.0, 0.08, cracks[i]) # 1 inside a crack
		var c := rock_b.lerp(rock_a, layers[i]).lerp(rock_b, 0.35 * grain[i])
		c = c.darkened(0.55 * crack)
		var m := smoothstep(0.58, 0.75, moss[i] + 0.2 * crack)
		col[i] = c.lerp(moss_col.darkened(0.3 * grain[i]), m * 0.8)
		hgt[i] = clampf(0.6 * layers[i] + 0.25 * grain[i] - 0.5 * crack + 0.2, 0.0, 1.0)
		rough[i] = lerpf(0.78, 0.92, m) - 0.08 * grain[i]


# --- Packing ---------------------------------------------------------------------------

func _save(name: String, normal_strength: float):
	var albedo := PackedByteArray()
	albedo.resize(SIZE * SIZE * 4)
	var normal := PackedByteArray()
	normal.resize(SIZE * SIZE * 4)
	for y in SIZE:
		for x in SIZE:
			var i := y * SIZE + x
			var c := col[i]
			albedo[i * 4] = int(clampf(c.r, 0.0, 1.0) * 255.0)
			albedo[i * 4 + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
			albedo[i * 4 + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)
			albedo[i * 4 + 3] = int(hgt[i] * 255.0)
			# Wrapping central differences keep the normal map tileable.
			var dx := hgt[y * SIZE + (x + 1) % SIZE] - hgt[y * SIZE + (x - 1 + SIZE) % SIZE]
			var dy := hgt[((y + 1) % SIZE) * SIZE + x] - hgt[((y - 1 + SIZE) % SIZE) * SIZE + x]
			var n := Vector3(-dx * normal_strength, dy * normal_strength, 1.0).normalized()
			normal[i * 4] = int((n.x * 0.5 + 0.5) * 255.0)
			normal[i * 4 + 1] = int((n.y * 0.5 + 0.5) * 255.0)
			normal[i * 4 + 2] = int((n.z * 0.5 + 0.5) * 255.0)
			normal[i * 4 + 3] = int(clampf(rough[i], 0.0, 1.0) * 255.0)
	for pair in [[albedo, "_albedo_height"], [normal, "_normal_rough"]]:
		var img := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, pair[0])
		var path: String = OUT + name + pair[1] + ".png"
		img.save_png(path)
		_write_import(path)
		print("Saved ", path)


## Import settings Terrain3D expects: VRAM compressed with mipmaps, no normal-map
## or roughness processing (the channels are packed by hand).
func _write_import(path: String):
	var import_path := ProjectSettings.globalize_path(path + ".import")
	if FileAccess.file_exists(import_path):
		return
	var f := FileAccess.open(import_path, FileAccess.WRITE)
	f.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[params]\n\ncompress/mode=2\ncompress/high_quality=true\ncompress/normal_map=2\nmipmaps/generate=true\nroughness/mode=1\ndetect_3d/compress_to=0\nprocess/fix_alpha_border=false\n")
