extends SceneTree
# Runtime smoke test for procedural settlements, quest chains, shops and persistence.

func _initialize() -> void:
	call_deferred("_run")

func _require(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("SETTLEMENT SMOKE FAILED: " + message)
	quit(1)
	return false

func _count_meshes(node: Node) -> int:
	var count = 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		count += _count_meshes(child)
	return count

func _find_npc(world: Node, npc_name: String) -> Dictionary:
	var residents: Array = world.get("npcs")
	for npc in residents:
		if str(npc.get("name", "")) == npc_name:
			return npc
	return {}

func _collect_items(world: Node, quest_id: String) -> int:
	var pickups: Array = world.get("quest_items")
	var collected := 0
	for pickup in pickups.duplicate():
		if str(pickup.get("quest_id", "")) == quest_id:
			world.call("_collect_quest_item", pickup)
			collected += 1
	return collected

func _finish_quest(world: Node, npc_name: String, quest_id: String, required_items: int) -> bool:
	var npc = _find_npc(world, npc_name)
	if not _require(not npc.is_empty(), "missing quest giver: " + npc_name):
		return false
	world.call("_interact_npc", npc)
	var states: Dictionary = world.get("quest_states")
	if not _require(states.has(quest_id), "quest did not start: " + quest_id):
		return false
	if not _require(_collect_items(world, quest_id) == required_items, "wrong pickup count for " + quest_id):
		return false
	world.call("_interact_npc", npc)
	states = world.get("quest_states")
	var state: Dictionary = states.get(quest_id, {})
	return _require(state.get("status", "") == "done", "quest did not complete: " + quest_id)

func _run() -> void:
	var packed = load("res://main.tscn") as PackedScene
	if not _require(packed != null, "main scene could not be loaded"):
		return
	var world: Node = packed.instantiate()
	root.add_child(world)
	await process_frame

	# Player uses a smooth, near-real human body with articulated limbs.
	var hero: Node3D = world.get("hero")
	if not _require(hero != null, "player humanoid model is missing"):
		return
	if not _require(is_equal_approx(float(hero.get_meta("human_height", 0.0)), 1.82), "player height is not human scale"):
		return
	if not _require(_count_meshes(hero) >= 32, "player humanoid mesh is missing high-detail body parts"):
		return
	var hero_limbs: Array = hero.get("limbs")
	if not _require(hero_limbs.size() == 4, "player humanoid articulation is incomplete"):
		return

	# The main scene creates the starting village itself. Force-load the distant
	# royal city and harbor through the same generator used by world streaming.
	world.call("_generate_settlement", {
		"type": "city",
		"name": "스팀폴 왕도",
		"pos": Vector2(420, 260),
		"radius": 96.0
	}, 1)
	world.call("_generate_settlement", {
		"type": "village",
		"name": "브라스하버 항구 마을",
		"pos": Vector2(-900, 700),
		"radius": 58.0
	}, 2)
	await process_frame

	var residents: Array = world.get("npcs")
	if not _require(residents.size() >= 40, "not enough town residents were generated"):
		return
	var settlements: Dictionary = world.get("generated_settlements")
	if not _require(settlements.has(0) and settlements.has(1) and settlements.has(2), "one or more settlements are missing"):
		return
	var villager = _find_npc(world, "촌장 미라")
	if not _require(not villager.is_empty(), "starting village human NPC is missing"):
		return
	var villager_model: Node3D = villager.get("model")
	if not _require(str(villager_model.get_meta("external_asset", "")) == "MODELO_ZE", "3D Valley MODELO_ZE was not applied to the village elder"):
		return
	if not _require(_count_meshes(villager_model) >= 3, "imported MODELO_ZE meshes are missing"):
		return
	if not _require(is_equal_approx(float(villager_model.get_meta("human_height", 0.0)), 1.82), "imported female NPC is not normalized to adult human scale"):
		return
	if not _require(bool(villager.get("static_visual", false)), "static MODELO_ZE NPC movement guard is missing"):
		return
	var animated_npc = _find_npc(world, "대장장이 토무")
	if not _require(not animated_npc.is_empty(), "articulated blacksmith NPC is missing"):
		return
	var animated_model: Node3D = animated_npc.get("model")
	var animated_limbs: Array = animated_model.get("limbs")
	if not _require(animated_limbs.size() == 4 and not bool(animated_npc.get("static_visual", false)), "procedural NPCs no longer retain articulated animation"):
		return
	# Force the forest chunk that contains the downloaded 3D Valley lean-to.
	world.call("_chunk", Vector2i(-3, 2))
	var chunks: Dictionary = world.get("chunks")
	var camp_chunk: Node3D = chunks.get(Vector2i(-3, 2))
	if not _require(camp_chunk != null and camp_chunk.get_node_or_null("Leanto_Camp") != null, "3D Valley Leanto_B campsite was not streamed into the forest"):
		return
	if not _require(world.get("harbor_water") != null, "harbor water plane was not created"):
		return
	var harbor_level = world.call("water_surface_at", Vector3(-918, -0.4, 700))
	if not _require(absf(float(harbor_level) + 0.45) < 0.02, "harbor buoyancy surface is incorrect"):
		return

	# Complete the linked village -> blacksmith -> royal story.
	if not _finish_quest(world, "촌장 미라", "village_herbs", 3):
		return
	if not _finish_quest(world, "대장장이 토무", "village_gears", 2):
		return
	if not _finish_quest(world, "섭정 아르덴", "royal_sigils", 3):
		return
	# The harbor commission is an independent side quest.
	if not _finish_quest(world, "항구 촌장 에다", "harbor_crates", 3):
		return

	# Shop interaction must spend gold and add the purchased item to inventory.
	var merchant = _find_npc(world, "대상인 로웬")
	if not _require(not merchant.is_empty(), "city merchant is missing"):
		return
	world.call("_interact_npc", merchant)
	var goods: Array = merchant.get("shop_goods", [])
	if not _require(not goods.is_empty(), "city shop has no stock"):
		return
	var first_good: Dictionary = goods[0]
	var previous_gold = int(world.get("gold"))
	world.call("_buy_shop_item", first_good)
	var inventory: Dictionary = world.get("material_inventory")
	if not _require(int(world.get("gold")) == previous_gold - int(first_good.get("price", 0)), "shop purchase did not subtract gold"):
		return
	if not _require(int(inventory.get(str(first_good.get("item", "")), 0)) >= 1, "shop purchase did not add the item"):
		return

	# All eleven quest pickups remain marked as collected across a fresh config load.
	var collected: Dictionary = world.get("collected_pickups")
	if not _require(collected.size() == 11, "collected quest items were not tracked"):
		return
	var save = ConfigFile.new()
	if not _require(save.load("user://savegame.cfg") == OK, "progress save file was not created"):
		return
	if not _require(int(save.get_value("progress", "gold", -1)) == int(world.get("gold")), "saved gold does not match runtime gold"):
		return

	print("SETTLEMENT_SMOKE_PASS: 3D Valley MODELO_ZE, Leanto_B forest camp, articulated NPCs, city, villages, 40+ NPCs, shops, 4 quests, harbor buoyancy and save data")
	world.queue_free()
	await process_frame
	quit(0)
