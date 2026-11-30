extends Node
## Regenerates the player's movement, combat and emote animation libraries.
## Tweak the poses in player_anim_builder.gd, then run:
##   Godot --headless --path . res://tools/generate_player_animations.tscn

const PLAYER_SCENE := "res://main/game/scenes/player/player.tscn"
const SKELETON_PATH := "Visuals/ayano/Ayano/Ayano_arm/Skeleton3D"
const OUT_DIR := "res://main/resources/animations/"


func _ready():
	var player := (load(PLAYER_SCENE) as PackedScene).instantiate()
	var builder := PlayerAnimBuilder.new(player.get_node(SKELETON_PATH), SKELETON_PATH)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_save(builder.build_movement_library(), OUT_DIR + "player_movement.res")
	_save(builder.build_combat_library(), OUT_DIR + "player_combat.res")
	_save(builder.build_emote_library(), OUT_DIR + "player_emotes.res")

	player.free()
	get_tree().quit()


func _save(lib: AnimationLibrary, path: String):
	var err := ResourceSaver.save(lib, path)
	print("Saved %s (%s)" % [path, error_string(err)])
