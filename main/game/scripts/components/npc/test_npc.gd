class_name TestNPC
extends Node
## A stand-in second player for trying emotes and hits on your own.
##
## `TestNPC.spawn(parent, pos)` makes a copy of the player scene with no owner
## (PlayerController.is_npc) and puts this brain on it. She:
##   - turns to face you when you're close,
##   - copies your emotes (wave, bow, dance...),
##   - accepts your hug / high-five / head pat after a moment,
##   - now and then asks you for one herself (press F to accept),
##   - can be shot: flinches, dies and comes back where she was placed.
## She lives only on this computer (each peer has its own), so nothing is synced.

## How close you have to be for her to notice you (metres).
@export var notice_range := 7.0
## Seconds before she copies your emote / accepts your request.
@export var react_delay := 0.5
@export var accept_delay := 0.7
## Seconds between her own requests (random in this range) while you stand near her.
@export var ask_interval := Vector2(14.0, 24.0)
@export var turn_speed := 6.0

var npc: PlayerController
## Where she stands (and respawns).
var home := Vector3.ZERO

var _watched_play_id := -1
var _pending: Array = [] # [time, Callable]
var _ask_timer := 0.0
var _rng := RandomNumberGenerator.new()


static func spawn(parent: Node, pos: Vector3, npc_name := "Test NPC") -> PlayerController:
	var scene: PackedScene = load("res://main/game/scenes/player/player.tscn")
	var body := scene.instantiate() as PlayerController
	body.is_npc = true
	body.npc_name = npc_name
	body.name = npc_name.validate_node_name().replace(" ", "")
	# No syncing: every computer has its own copy.
	var sync := body.get_node_or_null("MultiplayerSynchronizer")
	if sync:
		body.remove_child(sync)
		sync.free()
	var brain := TestNPC.new()
	brain.name = "NPCBrain"
	brain.npc = body
	brain.home = pos
	body.npc_brain = brain
	body.add_child(brain)
	parent.add_child(body)
	body.global_position = pos

	var tag := Label3D.new()
	tag.text = npc_name
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0, 2.05, 0)
	tag.font_size = 40
	tag.pixel_size = 0.004
	tag.outline_size = 10
	tag.no_depth_test = true
	body.add_child(tag)
	return body


func _ready():
	_rng.randomize()
	_ask_timer = _rng.randf_range(ask_interval.x, ask_interval.y)


func _physics_process(delta: float):
	if not npc or not npc.visible:
		return
	_snap_to_ground()

	var now := Time.get_ticks_msec() / 1000.0
	for item in _pending.duplicate():
		if now >= item[0]:
			_pending.erase(item)
			item[1].call()

	var you := _local_player()
	if not you:
		return
	var to_you := you.global_position - npc.global_position
	to_you.y = 0.0
	var dist := to_you.length()
	var emote := npc.emote_manager.current_definition()

	# Face you while idle (a paired emote has already lined her up).
	if dist < notice_range and dist > 0.1 and (not emote or not emote.full_body):
		var yaw := atan2(to_you.x, to_you.z) + PI
		npc.last_target_rotation = yaw
		npc.visual_model.rotation.y = lerp_angle(npc.visual_model.rotation.y, yaw, 1.0 - exp(-turn_speed * delta))

	# Copy your emotes.
	if you.emote_play_id != _watched_play_id:
		_watched_play_id = you.emote_play_id
		var def := you.emote_manager.current_definition()
		if def and not def.hidden and def.partner_emote.is_empty() and dist < notice_range:
			var id := def.id
			_later(react_delay, func(): npc.emote_manager.play(id))

	# Ask you for a paired emote now and then.
	if dist < PlayerController.PAIR_RANGE and not emote and you._pair_incoming.is_empty() and not you.is_seated():
		_ask_timer -= delta
		if _ask_timer <= 0.0:
			_ask_timer = _rng.randf_range(ask_interval.x, ask_interval.y)
			_ask(you)


## Called by PlayerController.request_pair when you ask her.
func on_pair_request(asker: PlayerController, idx: int):
	_later(accept_delay, func():
		if is_instance_valid(asker) and asker.visible and npc.visible \
				and asker.global_position.distance_to(npc.global_position) < PlayerController.PAIR_RANGE + 1.0:
			npc.accept_pair_from(asker, idx))


func _ask(you: PlayerController):
	var choices: Array[int] = []
	for i in npc.emote_manager.emotes.size():
		var def: EmoteDefinition = npc.emote_manager.emotes[i]
		if not def.hidden and not def.partner_emote.is_empty():
			choices.append(i)
	if not choices.is_empty():
		you.receive_pair_request(npc, choices[_rng.randi() % choices.size()])


func _later(seconds: float, fn: Callable):
	_pending.append([Time.get_ticks_msec() / 1000.0 + seconds, fn])


func _local_player() -> PlayerController:
	for p in get_tree().get_nodes_in_group(&"players"):
		if not p.is_npc and p.is_multiplayer_authority():
			return p
	return null


## Keeps her feet on whatever is under her (she has no physics of her own).
func _snap_to_ground():
	var from := npc.global_position + Vector3.UP * 1.5
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 8.0, npc.collision_mask, [npc.get_rid()])
	var hit := npc.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		npc.global_position.y = hit.position.y
