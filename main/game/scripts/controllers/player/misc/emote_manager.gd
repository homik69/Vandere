extends Node
class_name EmoteManager
## Plays emotes through the player's AnimationTree.
##
## Node layout in the tree (see player.tscn):
##   UpperEmote (Transition) -> UpperBodyLayer (Blend2, filtered to arms/chest/head)
##   FullEmote  (Transition) -> FullBodyLayer  (Blend2, whole skeleton, on top)
## Each EmoteDefinition gets an input named after its id on one of the two
## transition nodes, so emotes cross-fade into each other inside the tree and this
## script only picks the input and fades the layer weights.
##
## Only the owner decides what plays; the choice reaches other peers through the
## player's synced `emote_index` / `emote_play_id`, and every peer fades the
## layers itself.

@export var emotes: Array[EmoteDefinition] = []
@export var animation_tree: AnimationTree
## Head look-at is turned down while emoting so it doesn't fight the animation.
@export var look_at: LookAtModifier3D
@export var fade_speed := 7.0
@export_range(0.0, 1.0) var look_at_suppression := 0.85
## Cross-fade between two emotes on the same layer.
@export var xfade_time := 0.25

const UPPER_TRANSITION := &"UpperEmote"
const FULL_TRANSITION := &"FullEmote"
const UPPER_LAYER := &"parameters/UpperBodyLayer/blend_amount"
const FULL_LAYER := &"parameters/FullBodyLayer/blend_amount"

var player: PlayerController

var _upper_weight := 0.0
var _full_weight := 0.0
var _applied_play_id := -1
var _elapsed := 0.0


func _ready():
	player = get_parent() as PlayerController
	_wire_tree()


## Adds a transition input + animation node for every emote that doesn't have one
## yet, so new emotes only need an EmoteDefinition and an animation.
func _wire_tree():
	var root := animation_tree.tree_root as AnimationNodeBlendTree if animation_tree else null
	if not root:
		push_warning("EmoteManager: AnimationTree needs a BlendTree root.")
		return
	for transition_name in [UPPER_TRANSITION, FULL_TRANSITION]:
		var transition := root.get_node(transition_name) as AnimationNodeTransition
		if transition:
			transition.xfade_time = xfade_time
			# Without this, asking for the emote that played last (e.g. bowing twice)
			# is ignored and the finished animation just stays on its last frame.
			transition.allow_transition_to_self = true

	for def in emotes:
		var transition_name := FULL_TRANSITION if def.full_body else UPPER_TRANSITION
		var transition := root.get_node(transition_name) as AnimationNodeTransition
		if not transition:
			continue
		if _find_input(transition, def.id) != -1:
			continue
		var anim_node_name := StringName("Emote_" + def.id)
		if not root.has_node(anim_node_name):
			var anim_node := AnimationNodeAnimation.new()
			anim_node.animation = def.animation
			root.add_node(anim_node_name, anim_node)
		transition.add_input(def.id)
		var idx := transition.get_input_count() - 1
		transition.set_input_reset(idx, true)
		root.connect_node(transition_name, idx, anim_node_name)


func _find_input(transition: AnimationNodeTransition, input_name: StringName) -> int:
	for i in transition.get_input_count():
		if transition.get_input_name(i) == input_name:
			return i
	return -1


# --- Queries ---------------------------------------------------------------------

## Emotes for the menu (hidden ones - seat poses, the partner's side of paired
## emotes - are left out).
func get_emote_names() -> Array[StringName]:
	var names: Array[StringName] = []
	for def in emotes:
		if not def.hidden:
			names.append(def.id)
	return names


func get_definition(id: StringName) -> EmoteDefinition:
	for def in emotes:
		if def.id == id:
			return def
	return null


func current_definition() -> EmoteDefinition:
	var idx := player.emote_index if player else -1
	return emotes[idx] if idx >= 0 and idx < emotes.size() else null


func is_playing() -> bool:
	return current_definition() != null


# --- Control (owner only) ------------------------------------------------------------

func _unhandled_input(event):
	if not player or not player.is_multiplayer_authority():
		return
	if event is InputEventKey and event.pressed and not event.is_echo():
		for def in emotes:
			if def.key != KEY_NONE and event.keycode == def.key:
				trigger_emote(def.id)
				get_viewport().set_input_as_handled()
				return


## Starts an emote, or stops it if it's already playing. Paired emotes ask the
## player in front of you first (see PlayerController.request_pair).
func trigger_emote(id: StringName):
	if not player.is_multiplayer_authority() or Input.is_action_pressed("aim"):
		return
	var def := get_definition(id)
	if not def or def.hidden:
		return
	if not def.partner_emote.is_empty():
		player.request_pair(def)
		return
	var idx := emotes.find(def)
	if idx == player.emote_index:
		force_reset_smooth()
		return
	play(id)


## Plays an emote (restarting it if it's already on), without the toggle or the
## pairing step. Used by seats and paired emotes.
func play(id: StringName):
	if not _drives():
		return
	var idx := emotes.find(get_definition(id))
	if idx == -1:
		return
	player.emote_index = idx
	player.emote_play_id += 1
	_elapsed = 0.0


## Fades the current emote out.
func force_reset_smooth():
	player.emote_index = -1


## Drops the current emote instantly (e.g. when aiming).
func force_reset():
	force_reset_smooth()
	_upper_weight = 0.0
	_full_weight = 0.0


func _physics_process(delta: float):
	if not player or not _drives():
		return
	var def := current_definition()
	if not def:
		return
	_elapsed += delta
	if def.duration > 0.0 and _elapsed >= def.duration:
		force_reset_smooth()
	elif def.full_body and _wants_to_move():
		force_reset_smooth()


## True on the computer that decides this character's emotes (its owner, or any
## computer for an NPC).
func _drives() -> bool:
	return player.is_multiplayer_authority() or player.is_npc


func _wants_to_move() -> bool:
	if player.is_npc:
		return false
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back") != Vector2.ZERO \
		or Input.is_action_just_pressed("jump") or (not player.is_on_floor() and not player.is_seated())


# --- Apply (every peer) ----------------------------------------------------------------

func _process(delta: float):
	if not player or not animation_tree:
		return
	var def := current_definition()

	if def and player.emote_play_id != _applied_play_id:
		_applied_play_id = player.emote_play_id
		var transition := FULL_TRANSITION if def.full_body else UPPER_TRANSITION
		animation_tree.set("parameters/%s/transition_request" % transition, String(def.id))

	var step := fade_speed * delta
	_upper_weight = move_toward(_upper_weight, 1.0 if def and not def.full_body else 0.0, step)
	_full_weight = move_toward(_full_weight, 1.0 if def and def.full_body else 0.0, step)
	animation_tree.set(UPPER_LAYER, _ease(_upper_weight))
	animation_tree.set(FULL_LAYER, _ease(_full_weight))

	if look_at:
		# The head only follows the camera while aiming (the aim blend fades it in
		# and out, and is synced to every peer).
		var aim := clampf(animation_tree.get("parameters/AimFilter/blend_amount"), 0.0, 1.0)
		look_at.influence = aim * (1.0 - maxf(_upper_weight, _full_weight) * look_at_suppression)


func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)
