extends SceneTree
# Smoke test for the pixel-rendered project and the replacement player character.

func _initialize() -> void:
	call_deferred("_run")

func _fail(message: String) -> void:
	push_error("PIXEL STYLE SMOKE FAILED: " + message)
	quit(1)

func _count_meshes(node: Node) -> int:
	var count := 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		count += _count_meshes(child)
	return count

func _run() -> void:
	var width := int(ProjectSettings.get_setting("display/window/size/viewport_width", 0))
	var height := int(ProjectSettings.get_setting("display/window/size/viewport_height", 0))
	if width != 320 or height != 180:
		_fail("project internal viewport is not 320x180")
		return
	if str(ProjectSettings.get_setting("display/window/stretch/mode", "")) != "viewport":
		_fail("viewport stretch mode is not enabled")
		return
	var packed := load("res://main.tscn") as PackedScene
	if packed == null:
		_fail("main scene could not be loaded")
		return
	var world := packed.instantiate()
	root.add_child(world)
	await process_frame
	var hero: Node3D = world.get("hero")
	if hero == null:
		_fail("player character was not created")
		return
	if str(hero.get_meta("character_style", "")) != "Kasumi-inspired copper-haired blue-and-white heroine":
		_fail("replacement heroine appearance was not applied")
		return
	var limbs: Array = hero.get("limbs")
	if limbs.size() != 4:
		_fail("player lost its four animation pivots")
		return
	if _count_meshes(hero) < 5:
		_fail("hero body meshes are incomplete")
		return
	if world.get_node_or_null("PixelPostProcess/Palette") == null:
		_fail("pixel palette overlay is missing")
		return
	print("PIXEL_STYLE_PASS: 320x180 integer-scaled viewport, palette dithering, heroine meshes and four animation pivots")
	world.queue_free()
	await process_frame
	quit(0)
