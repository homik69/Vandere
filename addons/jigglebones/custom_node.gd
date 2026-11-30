@tool
extends EditorPlugin

func _enter_tree():
	add_custom_type("Jigglebone", "SkeletonModifier3D", preload("jigglebone.gd"), preload("icon.svg"))
	add_custom_type("JiggleCollider", "Node3D", preload("jiggle_collider.gd"), preload("icon.svg"))

func _exit_tree():
	remove_custom_type("Jigglebone")
	remove_custom_type("JiggleCollider")
