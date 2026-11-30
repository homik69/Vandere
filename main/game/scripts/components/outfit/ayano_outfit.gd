@tool
class_name AyanoOutfit
extends Node
## Gives every player a random outfit: uniform colours, hair and eye colour,
## legwear, shoes and head accessories (modelled in blender/ayano_accessories.py).
##
## The outfit comes from a seed that every peer can work out on its own
## (the room code + the player's peer id, see Global.outfit_seed_for), so nothing
## has to be sent over the network and late joiners see the same outfits.
## Set `fixed_seed` to lock a look, or press "Reroll" in the inspector to preview.

@export var mesh: MeshInstance3D
@export var skeleton: Skeleton3D
@export var head_bone := "head neck upper"
## -1 = random per player. Anything else always gives the same outfit.
@export var fixed_seed := -1
@export_tool_button("Reroll preview") var reroll_action := _reroll_preview

@export_group("Textures")
@export var uniform_texture: Texture2D = preload("res://main/resources/models/ayano/ayane_f02_blazer_010_h.png")
@export var uniform_template: Texture2D = preload("res://main/resources/models/ayano/CustomBlazerEXAMPLE.png")
@export var head_texture: Texture2D = preload("res://main/resources/models/ayano/ayane_f02_face_00_h_(1).png")

@export_group("Palettes")
@export var uniforms: Array[UniformPalette] = []
@export var hair_colors: PackedColorArray = [
	Color(0.09, 0.09, 0.09), Color(0.09, 0.09, 0.09), Color(0.22, 0.13, 0.09), Color(0.42, 0.21, 0.12),
	Color(0.86, 0.7, 0.42), Color(0.95, 0.55, 0.7), Color(0.14, 0.17, 0.38), Color(0.78, 0.78, 0.84),
	Color(0.55, 0.1, 0.12), Color(0.6, 0.5, 0.82),
]
@export var eye_colors: PackedColorArray = [
	Color(0.14, 0.56, 0.71), Color(0.8, 0.1, 0.15), Color(0.9, 0.65, 0.15), Color(0.2, 0.65, 0.3),
	Color(0.55, 0.25, 0.8), Color(0.45, 0.28, 0.15), Color(0.95, 0.4, 0.65), Color(0.45, 0.5, 0.6),
]
@export var tights_colors: PackedColorArray = [
	Color(0.16, 0.16, 0.16), Color(0.16, 0.16, 0.16), Color(0.14, 0.15, 0.28), Color(0.3, 0.2, 0.16), Color(0.9, 0.9, 0.9),
]
@export var socks_colors: PackedColorArray = [
	Color(0.17, 0.17, 0.17), Color(0.95, 0.95, 0.95), Color(0.15, 0.17, 0.32),
]
@export var shoe_colors: PackedColorArray = [
	Color(0.17, 0.12, 0.11), Color(0.1, 0.1, 0.1), Color(0.35, 0.2, 0.12),
]
@export var accessory_colors: PackedColorArray = [
	Color(0.75, 0.1, 0.15), Color(0.15, 0.18, 0.4), Color(0.1, 0.1, 0.1), Color(0.95, 0.6, 0.75),
	Color(0.95, 0.95, 0.95), Color(0.55, 0.3, 0.75), Color(0.2, 0.5, 0.3),
]
@export_range(0.0, 1.0) var bare_legs_chance := 0.45

@export_group("Accessories")
## Chance per slot; one accessory at most per slot.
@export_range(0.0, 1.0) var headwear_chance := 0.35
@export var headwear: Array[PackedScene] = [
	preload("res://main/resources/models/ayano/accessories/cat_ears.glb"),
	preload("res://main/resources/models/ayano/accessories/beret.glb"),
]
@export_range(0.0, 1.0) var glasses_chance := 0.3
@export var glasses: Array[PackedScene] = [
	preload("res://main/resources/models/ayano/accessories/glasses.glb"),
]
@export_range(0.0, 1.0) var hair_accessory_chance := 0.45
@export var hair_accessories: Array[PackedScene] = [
	preload("res://main/resources/models/ayano/accessories/hair_bow.glb"),
	preload("res://main/resources/models/ayano/accessories/flower_clip.glb"),
]

const SHADER := preload("res://main/game/shaders/ayano_outfit.gdshader")
const ACCESSORY_ROOT := "OutfitAccessories"

## Everything that was picked, for debugging / UI.
var description := {}


func _ready():
	if Engine.is_editor_hint():
		return
	var seed_value := fixed_seed
	if seed_value < 0:
		seed_value = Global.outfit_seed_for(owner.name if owner else get_parent().name)
	apply(seed_value)


func _reroll_preview():
	apply(randi())


## Builds the outfit for `seed_value`. Same seed -> same outfit on every peer.
func apply(seed_value: int):
	if not mesh:
		push_warning("AyanoOutfit: no mesh set.")
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	description = {"seed": seed_value}

	var pal := _pick_palette(rng)
	var hair := _pick(rng, hair_colors, Color(0.09, 0.09, 0.09))
	var eyes := _pick(rng, eye_colors, Color(0.14, 0.56, 0.71))
	var bare := rng.randf() < bare_legs_chance
	var legs := _pick(rng, socks_colors if bare else tights_colors, Color(0.16, 0.16, 0.16))
	var shoes := _pick(rng, shoe_colors, Color(0.17, 0.12, 0.11))
	description.merge({"uniform": pal.name, "hair": hair, "eyes": eyes, "bare_legs": bare})

	var body := _material(0)
	body.set_shader_parameter("albedo_texture", uniform_texture)
	body.set_shader_parameter("template_texture", uniform_template)
	body.set_shader_parameter("blazer_color", pal.blazer)
	body.set_shader_parameter("accent_color", pal.accent)
	body.set_shader_parameter("skirt_color", pal.skirt)
	body.set_shader_parameter("ribbon_color", pal.ribbon)
	body.set_shader_parameter("shirt_color", pal.shirt)
	body.set_shader_parameter("bare_legs", bare)
	body.set_shader_parameter("tights_color", legs)
	body.set_shader_parameter("socks_color", legs)
	body.set_shader_parameter("shoes_color", shoes)

	var head := _material(1)
	head.set_shader_parameter("albedo_texture", head_texture)
	head.set_shader_parameter("hair_color", hair)
	head.set_shader_parameter("eye_color", eyes)

	var hair_mat := _material(2)
	hair_mat.set_shader_parameter("hair_color", hair)

	# Surfaces: 0 Blazer, 1 Hands, 2 Head, 3 Hair (looked up by name in case the order changes).
	for i in mesh.mesh.get_surface_count():
		match mesh.mesh.surface_get_name(i):
			"Head":
				mesh.set_surface_override_material(i, head)
			"Hair":
				mesh.set_surface_override_material(i, hair_mat)
			_:
				mesh.set_surface_override_material(i, body)

	_apply_accessories(rng, pal, hair)


func _material(part: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("part", part)
	return m


func _pick_palette(rng: RandomNumberGenerator) -> UniformPalette:
	if uniforms.is_empty():
		return UniformPalette.new()
	var total := 0.0
	for p in uniforms:
		total += p.weight
	var r := rng.randf() * total
	for p in uniforms:
		r -= p.weight
		if r <= 0.0:
			return p
	return uniforms.back()


func _pick(rng: RandomNumberGenerator, colors: PackedColorArray, fallback: Color) -> Color:
	return colors[rng.randi() % colors.size()] if not colors.is_empty() else fallback


# --- Accessories -----------------------------------------------------------------------

func _apply_accessories(rng: RandomNumberGenerator, pal: UniformPalette, hair: Color):
	var holder := _accessory_holder()
	if not holder:
		return
	for c in holder.get_children():
		holder.remove_child(c)
		c.queue_free()

	var picks: Array[PackedScene] = []
	# Always roll every slot so the colour rolls below stay in sync with the seed.
	var head_roll := rng.randf()
	var head_idx := rng.randi()
	var glasses_roll := rng.randf()
	var glasses_idx := rng.randi()
	var hair_roll := rng.randf()
	var hair_idx := rng.randi()
	if head_roll < headwear_chance and not headwear.is_empty():
		picks.append(headwear[head_idx % headwear.size()])
	if glasses_roll < glasses_chance and not glasses.is_empty():
		picks.append(glasses[glasses_idx % glasses.size()])
	if hair_roll < hair_accessory_chance and not hair_accessories.is_empty():
		picks.append(hair_accessories[hair_idx % hair_accessories.size()])

	var accent := _pick(rng, accessory_colors, pal.ribbon)
	var colors := {
		"Frame": _pick(rng, PackedColorArray([Color(0.08, 0.08, 0.09), Color(0.5, 0.1, 0.12), Color(0.75, 0.6, 0.3)]), Color.BLACK),
		"Band": hair.darkened(0.2) if rng.randf() < 0.5 else accent.darkened(0.3),
		"EarInner": Color(0.95, 0.62, 0.72),
		"Ribbon": pal.ribbon if rng.randf() < 0.5 else accent,
		"Felt": accent if accent.get_luminance() < 0.7 else pal.blazer, # a white beret reads as a plate
		"Petal": _pick(rng, PackedColorArray([Color(1.0, 0.75, 0.85), Color(1, 1, 1), Color(0.75, 0.8, 1.0), Color(1.0, 0.9, 0.5)]), Color.WHITE),
		"FlowerHeart": Color(1.0, 0.85, 0.25),
	}

	var names: Array[String] = []
	for scene in picks:
		var inst := scene.instantiate()
		holder.add_child(inst)
		names.append(inst.name)
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			_style_accessory(mi as MeshInstance3D, colors)
	description["accessories"] = names


## Toon materials for the accessory surfaces, coloured by their Blender material name.
func _style_accessory(mi: MeshInstance3D, colors: Dictionary):
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i)
		var key := src.resource_name if src else ""
		var m := StandardMaterial3D.new()
		m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		m.specular_mode = BaseMaterial3D.SPECULAR_TOON
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.5
		m.albedo_color = colors.get(key, src.albedo_color if src is BaseMaterial3D else Color.WHITE)
		if key == "Lens":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color = Color(0.85, 0.93, 1.0, 0.18)
			m.roughness = 0.05
			m.metallic_specular = 1.0
		mi.set_surface_override_material(i, m)


## A node that follows the head bone. Accessories are modelled in skeleton space,
## so it cancels the bone's rest transform.
func _accessory_holder() -> Node3D:
	if not skeleton:
		return null
	var attach := skeleton.get_node_or_null(ACCESSORY_ROOT) as BoneAttachment3D
	if not attach:
		attach = BoneAttachment3D.new()
		attach.name = ACCESSORY_ROOT
		skeleton.add_child(attach)
		attach.bone_name = head_bone
	var offset := attach.get_node_or_null("SkeletonSpace") as Node3D
	if not offset:
		offset = Node3D.new()
		offset.name = "SkeletonSpace"
		attach.add_child(offset)
	var idx := skeleton.find_bone(head_bone)
	if idx != -1:
		offset.transform = skeleton.get_bone_global_rest(idx).affine_inverse()
	return offset
