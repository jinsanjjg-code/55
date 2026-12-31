extends SceneTree
# Verify every humanoid created by the build-10 game uses the shared Kasumi-inspired model.

func _initialize() -> void:
	call_deferred("_run")

func _fail(message: String) -> void:
	push_error("HUMANOID APPEARANCE FAILED: " + message)
	quit(1)

func _count_meshes(node: Node) -> int:
	var count := 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		count += _count_meshes(child)
	return count

func _run() -> void:
	var scene := load("res://main.tscn") as PackedScene
	if scene == null:
		_fail("main scene could not be loaded")
		return
	var world := scene.instantiate()
	root.add_child(world)
	await process_frame
	var hero: Node3D = world.get("hero")
	if hero == null:
		_fail("player hero was not created")
		return
	if str(hero.get_meta("character_style", "")) != "Kasumi-inspired stylized anime humanoid":
		_fail("player did not receive the new shared character style")
		return
	if not bool(hero.get_meta("is_player_hero", false)):
		_fail("player hero flag is missing")
		return
	if (hero.get("limbs") as Array).size() != 4 or _count_meshes(hero) < 5:
		_fail("player model mesh or animation pivots are incomplete")
		return
	var residents: Array = world.get("npcs")
	if residents.size() != 6:
		_fail("expected six starting human NPCs, got %d" % residents.size())
		return
	for index in residents.size():
		var resident: Dictionary = residents[index]
		var model: Node3D = resident.get("model")
		if model == null:
			_fail("resident %d has no visual model" % index)
			return
		if str(model.get_meta("character_style", "")) != "Kasumi-inspired stylized anime humanoid":
			_fail("resident %d was not converted to the shared model" % index)
			return
		if int(model.get_meta("character_variant", -1)) != index:
			_fail("resident %d has no role-specific appearance variant" % index)
			return
		if (model.get("limbs") as Array).size() != 4 or _count_meshes(model) < 5:
			_fail("resident %d is missing meshes or animation pivots" % index)
			return
	print("HUMANOID_APPEARANCE_PASS: player plus all six starting NPCs use the shared Kasumi-inspired style with role variants and four animation pivots")
	world.queue_free()
	await process_frame
	quit(0)
