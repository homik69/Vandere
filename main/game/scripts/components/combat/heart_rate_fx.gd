class_name HeartRateFX
extends Control
## Screen effects for the heart-rate mechanic, on the local player's HUD:
## a red vignette that pulses with each beat once the heart rate climbs, a heartbeat
## sound (generated, no audio file needed) and a red flash when you get hit.

## Heart rate where the effects start, and where they are at full strength.
@export var calm_bpm := 95.0
@export var panic_bpm := 165.0
@export var max_vignette := 0.55
@export var heartbeat_volume_db := -4.0

var _vignette: ColorRect
var _mat: ShaderMaterial
var _audio: AudioStreamPlayer
var _phase := 0.0
var _flash := 0.0

const SHADER := """
shader_type canvas_item;
uniform float intensity = 0.0;
uniform vec4 tint : source_color = vec4(0.7, 0.0, 0.08, 1.0);
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float d = length(uv * vec2(1.0, 0.85));
	COLOR = vec4(tint.rgb, smoothstep(0.45, 1.35, d) * intensity);
}
"""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = shader
	_vignette.material = _mat
	add_child(_vignette)
	_audio = AudioStreamPlayer.new()
	_audio.stream = _make_heartbeat()
	_audio.volume_db = heartbeat_volume_db
	add_child(_audio)


## Call every frame with the current heart rate (bpm).
func update(bpm: float, delta: float) -> void:
	var stress := clampf((bpm - calm_bpm) / (panic_bpm - calm_bpm), 0.0, 1.0)
	var prev := _phase
	_phase = fmod(_phase + bpm / 60.0 * delta, 1.0)
	if _phase < prev and stress > 0.0:
		_audio.volume_db = heartbeat_volume_db + linear_to_db(lerpf(0.25, 1.0, stress))
		_audio.play()
	# Two quick pulses per beat (lub-dub), like the sound.
	var pulse := exp(-_phase * 14.0) + 0.6 * exp(-maxf(_phase - 0.18, 0.0) * 14.0) * float(_phase > 0.18)
	_flash = move_toward(_flash, 0.0, delta * 2.5)
	_mat.set_shader_parameter("intensity", clampf(stress * max_vignette * (0.75 + 0.35 * pulse) + _flash, 0.0, 1.0))


## Red flash when hit (0..1).
func flash(amount := 0.6) -> void:
	_flash = maxf(_flash, amount)


## A low "lub-dub" thump, 16-bit mono.
func _make_heartbeat() -> AudioStreamWAV:
	var rate := 22050
	var length := 0.5
	var n := int(rate * length)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var v := _thump(t, 1.0) + _thump(t - 0.17, 0.7)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


func _thump(t: float, amp: float) -> float:
	if t < 0.0:
		return 0.0
	var f := 48.0 + 30.0 * exp(-t * 30.0) # pitch drops as it decays
	return amp * sin(TAU * f * t) * exp(-t * 16.0) * (1.0 - exp(-t * 400.0))
