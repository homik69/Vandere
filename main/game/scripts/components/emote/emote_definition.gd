@tool
class_name EmoteDefinition
extends Resource
## One emote. Add a new emote by making one of these, listing it on the player's
## EmoteManager node and giving it an animation in the "Emotes" library — the
## AnimationTree transitions are wired up from this list automatically.

## Also the input name on the AnimationTree's UpperEmote / FullEmote transition node.
@export var id: StringName
@export var display_name := ""
## Animation to play, e.g. &"Emotes/wave".
@export var animation: StringName
## Full-body emotes own the legs too and are cancelled by moving or jumping.
## Upper-body ones only drive the arms/chest/head and can be played while walking.
@export var full_body := false
## Seconds before the emote ends by itself. 0 = until toggled off.
@export var duration := 0.0
## Optional hotkey.
@export var key: Key = KEY_NONE
## Not shown in the emote menu (seat poses, the partner's side of a paired emote).
@export var hidden := false
## She smiles while this plays (see FaceController).
@export var smile := false

@export_group("Paired")
## Set to make this a paired emote: it asks the nearest player in front, and when
## they accept, they play this emote (by id) facing you.
@export var partner_emote: StringName
## Distance between the two players (metres, origin to origin).
@export var partner_distance := 0.6


func get_display_name() -> String:
	return display_name if not display_name.is_empty() else String(id).capitalize()
