class_name JiggleRig
extends Node
## Sets up Ayano's jiggle physics (addons/jigglebones) when the character spawns:
## colliders on the legs, head and upper back, and a Jigglebone on every bone of
## the skirt (12 chains), hair and chest. Tune the groups below in the inspector.
## Must be a child of the Skeleton3D.

@export var enabled := true

@export_group("Skirt")
@export var skirt_stiffness := 180.0
@export var skirt_damping := 0.25
## Air drag: how far the skirt trails back when moving (tip offset is about
## drag * speed / stiffness metres).
@export var skirt_drag := 1.6
## Most a skirt bone may swing away from its animated direction (stops it flipping
## inside out on sharp turns).
@export var skirt_max_angle := 35.0
## The same for the lower two bones of each chain (on top of the bone above).
@export var skirt_lower_max_angle := 15.0
## 0..1: how strongly neighbouring panels swing together (stops gaps and one side
## flying up on its own).
@export var skirt_panel_link := 0.35
## How much starting, stopping and turning swing the skirt.
@export var skirt_inertia := 0.6
@export var skirt_gravity := 0.0
@export var skirt_thickness := 0.03

@export_group("Ponytail")
@export var ponytail_stiffness := 45.0
@export var ponytail_damping := 0.1
@export var ponytail_drag := 0.9
@export var ponytail_gravity := 2.5
@export var hair_max_angle := 70.0

@export_group("Side hair and bangs")
@export var side_hair_stiffness := 70.0
@export var side_hair_damping := 0.12
@export var side_hair_drag := 0.8
@export var bangs_stiffness := 160.0

@export_group("Chest")
## Jelly: a stiff spring (quick wobble, well above the walking rhythm so steps don't
## pump it up) with low damping (it keeps wobbling for a moment after each bounce).
@export var chest_stiffness := 420.0
@export var chest_damping := 0.045
## 0..1: how much of the animated motion is copied directly (lower = more lag and
## bounce from the walk cycle).
@export var chest_follow := 0.25
@export var chest_inertia := 1.4
@export var chest_max_angle := 28.0

@export_group("Colliders")
## Radii in metres.
@export var thigh_radius := 0.072
@export var shin_radius := 0.055
@export var hips_radius := 0.075
@export var head_radius := 0.092
@export var back_radius := 0.1


func _ready() -> void:
	# The skeleton is still adding its children right now.
	_build.call_deferred()


func _build() -> void:
	var skel := get_parent() as Skeleton3D
	if not enabled or not skel:
		return
	_add_colliders(skel)
	# Chains root to tip, so each bone starts from its parent's jiggled pose.
	var skirt_roots: Array[String] = []
	for i in skel.get_bone_count():
		var n := skel.get_bone_name(i)
		if n.begins_with("skirt ") and n.ends_with(" 1"):
			skirt_roots.append(n.trim_suffix(" 1"))
	# Order the chains around the waist so each panel knows its neighbours.
	var hips := skel.get_bone_global_rest(skel.find_bone("root hips")).origin
	skirt_roots.sort_custom(func(a: String, b: String) -> bool:
		var pa := skel.get_bone_global_rest(skel.find_bone(a + " 1")).origin - hips
		var pb := skel.get_bone_global_rest(skel.find_bone(b + " 1")).origin - hips
		return atan2(pa.x, pa.z) < atan2(pb.x, pb.z))
	var count := skirt_roots.size()
	for ci in count:
		var chain := skirt_roots[ci]
		for lv in ["1", "2", "3"]:
			# The lower bones bend less on top of their parent, so the chain can't fold.
			var upper: bool = lv == "1"
			var j := _jiggle(skel, "%s %s" % [chain, lv], skirt_stiffness, skirt_damping,
					skirt_drag * (1.0 if upper else 0.5), skirt_gravity, skirt_thickness)
			if not j:
				continue
			j.max_angle = skirt_max_angle if upper else skirt_lower_max_angle
			j.inertia = skirt_inertia
			j.neighbor_stiffness = skirt_panel_link
			for side in [-1, 1]:
				var other := skirt_roots[(ci + side + count) % count]
				j.neighbors.append(NodePath("../" + _jiggle_name("%s %s" % [other, lv])))
	for lv in ["1", "2", "3", "4"]:
		var j := _jiggle(skel, "head hair back " + lv, ponytail_stiffness, ponytail_damping, ponytail_drag, ponytail_gravity, 0.02)
		if j:
			j.max_angle = hair_max_angle
	for side in ["left", "right"]:
		for lv in ["1", "2", "3"]:
			var j := _jiggle(skel, "head hair %s %s" % [side, lv], side_hair_stiffness, side_hair_damping, side_hair_drag, 1.5, 0.012)
			if j:
				j.max_angle = hair_max_angle
	_jiggle(skel, "head front", bangs_stiffness, 0.2, 0.5, 0.5, 0.01)
	for b in ["boob left ", "boob right"]:
		var j := _jiggle(skel, b, chest_stiffness, chest_damping, 0.0, 0.0, 0.0)
		if j:
			j.max_angle = chest_max_angle
			j.follow = chest_follow
			j.inertia = chest_inertia
			j.colliders = [NodePath("__none__")] # no collisions


func _jiggle_name(bone: String) -> String:
	return "Jiggle_" + bone.strip_edges().replace(" ", "_")


func _jiggle(skel: Skeleton3D, bone: String, stiffness: float, damping: float, drag: float, gravity: float, thickness: float) -> Jigglebone:
	if skel.find_bone(bone) == -1:
		push_warning("JiggleRig: no bone '%s'" % bone)
		return null
	var j := Jigglebone.new()
	j.name = _jiggle_name(bone)
	j.bone_name = bone
	j.stiffness = stiffness
	j.damping = damping
	j.drag = drag
	j.use_gravity = gravity > 0.0
	j.gravity = Vector3.DOWN * gravity
	j.collision_radius = thickness
	skel.add_child(j)
	return j


func _add_colliders(skel: Skeleton3D) -> void:
	for side in ["left", "right"]:
		# Thigh: from a little below the hip joint (so the waist isn't pushed) to the knee.
		_collider(skel, "Thigh_" + side, "leg %s thigh" % side, "leg %s knee" % side, thigh_radius, Vector3(0, 0.07, 0))
		_collider(skel, "Shin_" + side, "leg %s knee" % side, "leg %s ankle" % side, shin_radius)
	# Across the hips between the thighs, so the middle panels can't drop into the
	# gap between the legs.
	_collider(skel, "Hips", "leg left thigh", "leg right thigh", hips_radius, Vector3(0, 0.07, 0), Vector3(0, 0.07, 0))
	_collider(skel, "Head", "head neck upper", "", head_radius, Vector3(0, 0.095, 0), Vector3(0, 0.095, 0))
	_collider(skel, "Back", "spine upper", "", back_radius, Vector3(0, 0.015, 0), Vector3(0, 0.25, 0))


func _collider(skel: Skeleton3D, n: String, bone: String, end_bone: String, radius: float, start := Vector3.ZERO, end := Vector3.ZERO) -> void:
	var c := JiggleCollider.new()
	c.name = "Collider_" + n
	c.bone_name = bone
	c.end_bone = end_bone
	c.radius = radius
	c.start_offset = start
	c.end_offset = end
	skel.add_child(c)
