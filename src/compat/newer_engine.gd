## PortCompat - compatibility fixes for running Machine Party (made with Godot 4.5.2) on our Godot 4.6.3 engine.
## Original code, GPL-3.0-or-later. Fix 1 is adapted from Buckdroid Roulette's src/compat/newer_engine.gd.
## Contains no game code or assets; gameplay is not touched.
##
## 1. Skinned meshes lose their skeleton (characters in T-pose). Up to Godot 4.5, MeshInstance3D.skeleton defaulted to
##    NodePath(".."), so the game's scenes never store it for meshes that sit directly under their Skeleton3D. Godot
##    4.6 defaults to an empty path, reads the missing value as "no skeleton", and draws those meshes unanimated in
##    their bind pose. The animation itself still runs (bone poses identical on 4.5.2 and 4.6.3). Fix: an empty
##    skeleton path on a mesh whose parent is a Skeleton3D is set back to "..", the 4.5 meaning. Applied as the mesh
##    enters the tree, before it is first drawn.
##    Found: user report from a PC test run (players T-posing in Manufacture Gun); confirmed by comparing 4.5.2 and
##    4.6.3 screenshots and the rig state (src_dev/test_driver.gd --dump-rig).
extends Node

var fixed_skeletons := 0


func _enter_tree() -> void:
	if Engine.get_version_info().hex < 0x040600:
		return  # the game's own engine (4.5) already has the old default
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	var mi := node as MeshInstance3D
	if mi and mi.skeleton.is_empty() and mi.get_parent() is Skeleton3D:
		mi.skeleton = NodePath("..")
		fixed_skeletons += 1
