extends SceneTree
const Browser = preload("res://mapledb_browser.gd")

func _initialize() -> void:
	call_deferred("_run")

func _fail(message: String) -> void:
	push_error("MAPLEDB_BROWSER_FAILED: " + message)
	quit(1)

func _run() -> void:
	var browser = Browser.new()
	root.add_child(browser)
	await process_frame

	var expected := ["npc", "mob", "item", "map"]
	if browser.get_category_keys() != expected:
		_fail("catalogue categories are incomplete")
		return
	if not browser.get_list_url("npc", 0, 500).contains("startAt=0&count=500"):
		_fail("NPC list pagination URL is incorrect")
		return
	if not browser.get_list_url("mob", 500, 500).contains("startPosition=500&count=500"):
		_fail("monster pagination URL is incorrect")
		return
	if not browser.get_detail_url("item", 2000000).ends_with("/item/2000000"):
		_fail("item detail URL is incorrect")
		return
	if not browser.get_image_url("map", 100000000).contains("/map/100000000/render/0"):
		_fail("map render URL is incorrect")
		return
	if browser.classify_npc({"IsComponentNPC": true}) != "조립형 인간 캐릭터 (장비·신체 파츠 구성)":
		_fail("NPC appearance classification failed")
		return
	if browser.classify_npc({"Framebooks": {"stand": [], "move": []}}) != "이동 애니메이션 보유형 캐릭터":
		_fail("NPC animation classification failed")
		return
	print("MAPLEDB_BROWSER_PASS: NPC, monster, item, map catalog endpoints; pagination; details; image URLs; NPC appearance classification")
	browser.queue_free()
	await process_frame
	quit(0)
