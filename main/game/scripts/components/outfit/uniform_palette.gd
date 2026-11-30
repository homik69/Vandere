@tool
class_name UniformPalette
extends Resource
## One school-uniform colour scheme for AyanoOutfit. Each player picks one at random.

@export var name := ""
@export var blazer := Color(0.65, 0.555, 0.43)
## Blazer piping and skirt stripes.
@export var accent := Color(0.75, 0.14, 0.16)
@export var skirt := Color(0.83, 0.76, 0.63)
@export var ribbon := Color(0.47, 0.14, 0.15)
@export var shirt := Color.WHITE
## Relative chance of being picked.
@export var weight := 1.0
