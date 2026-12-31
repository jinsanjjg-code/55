extends SceneTree
# Integration checks using only the MapleDB sample records already committed to the repo.

func _initialize() -> void:
	call_deferred("_run")

func _fail(message: String) -> void:
	push_error("MAPLEDB_GAMEPLAY_FAILED: " + message)
	quit(1)

func _run() -> void:
	var scene := load("res://main.tscn") as PackedScene
	if scene == null:
		_fail("main scene could not be loaded")
		return
	var world := scene.instantiate()
	root.add_child(world)
	await process_frame
	await process_frame

	var records: Dictionary = world.get("mapledb_data")
	if records.is_empty():
		_fail("sample data JSON was not loaded")
		return
	for key in ["npc", "mob", "item", "map"]:
		var group: Array = records.get(key, [])
		if group.size() != 1:
			_fail("expected one collected sample record in " + key)
			return

	var npc_found := false
	for npc in world.get("npcs"):
		if int(npc.get("mapledb_id", 0)) == 9010010:
			npc_found = true
			break
	if not npc_found:
		_fail("Cassandra NPC was not spawned")
		return

	var snails: Array = world.get("mapledb_snails")
	if snails.size() != 3:
		_fail("expected three Snail spawns, got %d" % snails.size())
		return
	var snail = snails[0]
	if int(snail.get("monster_id")) != 100100 or int(snail.get("max_hp")) != 8 or int(snail.get("exp_reward")) != 3:
		_fail("Snail stats do not match the collected record")
		return

	if int(world.get("mapledb_current_map_id")) != 100000000:
		_fail("Henesys map ID is not active in the starting region")
		return
	var item: Dictionary = world.get_mapledb_record("item", 2000000)
	if int(item.get("shop_price_meso", 0)) != 25 or int(item.get("hp_recovery_amount", 0)) != 50:
		_fail("Red Potion data was not normalized")

	world.set("player_meso", 100)
	world.set("player_hp", 40)
	world.call("_purchase_red_potion")
	if int(world.get("player_meso")) != 75 or int(world.get("red_potion_count")) != 1:
		_fail("Red Potion purchase does not use the collected 25 meso price")
	world.call("_use_red_potion")
	if int(world.get("player_hp")) != 90 or int(world.get("red_potion_count")) != 0:
		_fail("Red Potion does not restore the collected 50 HP")

	var player: CharacterBody3D = world.get("player")
	player.global_position = snail.global_position + Vector3(0.0, 0.0, 2.0)
	world.call("_attack_nearest_mapledb_snail")
	if int(snail.get("hp")) != 4:
		_fail("player attack did not damage the Snail")
	world.call("_attack_nearest_mapledb_snail")
	if int(world.get("player_exp")) != 3:
		_fail("defeating a Snail did not award the collected 3 EXP")

	print("MAPLEDB_GAMEPLAY_PASS: Cassandra NPC, Henesys map identity, Snail HP/EXP/combat, Red Potion purchase/recovery")
	world.queue_free()
	await process_frame
	quit(0)
