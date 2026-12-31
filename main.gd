extends Node3D
# Village, player, inventory and vehicle interaction. Terrain and world forces live in child systems.

const Poly = preload("res://poly.gd")
const Person = preload("res://person.gd")
const VehicleScript = preload("res://vehicle.gd")
const WORLD_LIMIT := 1900.0
const SAVE_PATH := "user://savegame.cfg"

var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var player: CharacterBody3D
var player_collider: CollisionShape3D
var hero: Node3D
var pivot: Node3D
var arm: SpringArm3D
var camera: Camera3D
var npcs := []
var hint: Label
var talk: Label
var talk_time := 0.0
var inventory_panel: PanelContainer
var quest_log_panel: PanelContainer
var quest_log_text: Label
var shop_panel: PanelContainer
var shop_stock_box: VBoxContainer
var shop_title_label: Label
var shop_gold_label: Label
var currency_label: Label
var active_vehicle
var vehicle_instances: Dictionary = {}
var quest_items: Array[Dictionary] = []
var quest_states: Dictionary = {}
var material_inventory: Dictionary = {}
var collected_pickups: Dictionary = {}
var gold := 85

# Virtual environment hooks. World/large-world scripts override these defaults.
func river_x(_z: float) -> float:
	return 27.0

func water_surface_at(_p: Vector3) -> float:
	return -INF

func height(x: float, z: float) -> float:
	var t = smoothstep(22.0, 36.0, Vector2(x, z).length())
	return t * (noise.get_noise_2d(x, z) * 7.0 + 2.0)

func _ready() -> void:
	rng.seed = 7
	noise.seed = 3
	noise.frequency = 0.045
	_sky()
	_terrain()
	for i in 6:
		var a = TAU * i / 6.0 + 0.3
		_house(Vector3(cos(a) * 15.0, 0, sin(a) * 15.0), i)
	_well()
	_nature()
	_player()
	_villagers()
	_load_progress()
	_ui()

func _sky() -> void:
	pass

func _terrain() -> void:
	pass

func _nature() -> void:
	pass

func _solid(shape: Shape3D, pos: Vector3, yaw := 0.0) -> void:
	var body = StaticBody3D.new()
	var mat = PhysicsMaterial.new()
	mat.friction = 0.95
	mat.rough = true
	body.physics_material_override = mat
	var c = CollisionShape3D.new()
	c.shape = shape
	body.add_child(c)
	body.position = pos
	body.rotation.y = yaw
	add_child(body)

func _house(pos: Vector3, i: int) -> void:
	var walls = [Color("f1e0c0"), Color("e8c9a8"), Color("dcdcd0")][i % 3]
	var roof = [Color("a8432f"), Color("3f6f8f"), Color("6b4a2f")][i % 3]
	var wood = Color("5a3b22")
	var st = Poly.begin()
	Poly.box(st, Vector3(0, 0.15, 0), Vector3(5.4, 0.3, 4.4), Color("8a8a86"))
	Poly.box(st, Vector3(0, 1.6, 0), Vector3(5, 2.8, 4), walls)
	var a = Vector3(-2.9, 3, 2.4)
	var b = Vector3(2.9, 3, 2.4)
	var c = Vector3(2.9, 3, -2.4)
	var d = Vector3(-2.9, 3, -2.4)
	var e = Vector3(-2.9, 4.8, 0)
	var f = Vector3(2.9, 4.8, 0)
	var mid = Vector3(0, 3.5, 0)
	Poly.quad(st, a, b, f, e, roof, mid)
	Poly.quad(st, c, d, e, f, roof, mid)
	Poly.quad(st, a, b, c, d, wood, mid)
	Poly.tri(st, a, e, d, walls, mid)
	Poly.tri(st, b, f, c, walls, mid)
	Poly.box(st, Vector3(0, 1.3, 2.03), Vector3(1.1, 2.0, 0.1), wood)
	Poly.box(st, Vector3(0.3, 1.3, 2.11), Vector3(0.1, 0.1, 0.06), Color("e0b83a"))
	for x in [-1.6, 1.6]:
		Poly.box(st, Vector3(x, 1.8, 2.03), Vector3(1.0, 1.0, 0.08), Color("9ad3f0"))
		Poly.box(st, Vector3(x, 1.8, 2.09), Vector3(0.08, 1.0, 0.04), wood)
		Poly.box(st, Vector3(x, 1.8, 2.09), Vector3(1.0, 0.08, 0.04), wood)
	Poly.box(st, Vector3(1.6, 4.4, -0.8), Vector3(0.6, 1.6, 0.6), Color("7d5a50"))
	var yaw = atan2(-pos.x, -pos.z)
	Poly.node(st, self, pos).rotation.y = yaw
	var s = BoxShape3D.new()
	s.size = Vector3(5.2, 4, 4.2)
	_solid(s, pos + Vector3(0, 2, 0), yaw)

func _well() -> void:
	var st = Poly.begin()
	for i in 10:
		var a = TAU * i / 10.0
		Poly.box(st, Vector3(cos(a) * 1.1, 0.4, sin(a) * 1.1), Vector3(0.6, 0.8, 0.6), Color("9a9a94").darkened((i % 2) * 0.12))
	for x in [-1.2, 1.2]:
		Poly.box(st, Vector3(x, 1.4, 0), Vector3(0.18, 2.2, 0.18), Color("5a3b22"))
	Poly.frustum(st, Vector3(0, 2.4, 0), 1.8, 0.0, 1.0, 4, Color("a8432f"))
	Poly.node(st, self)
	var s = CylinderShape3D.new()
	s.radius = 1.4
	s.height = 2.0
	_solid(s, Vector3(0, 1, 0))

func _player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0, height(0, 9) + 0.06, 9)
	player.floor_max_angle = deg_to_rad(52.0)
	player.floor_snap_length = 0.8
	player.floor_stop_on_slope = false
	player.safe_margin = 0.03
	player.slide_on_ceiling = true
	add_child(player)
	player_collider = CollisionShape3D.new()
	var cap = CapsuleShape3D.new()
	cap.radius = 0.29
	cap.height = 1.82
	player_collider.shape = cap
	player_collider.position.y = 0.9
	player.add_child(player_collider)
	hero = Person.new()
	player.add_child(hero)
	hero.setup(Color("2f5fa8"), Color("3a3a48"), Color("6b3a1e"), true)
	pivot = Node3D.new()
	pivot.position.y = 1.6
	player.add_child(pivot)
	arm = SpringArm3D.new()
	arm.spring_length = 7.0
	arm.rotation.x = -0.35
	arm.add_excluded_object(player.get_rid())
	pivot.add_child(arm)
	camera = Camera3D.new()
	arm.add_child(camera)
	camera.make_current()

func _villagers() -> void:
	var data = [
		["촌장 바우", "어서 오게, 젊은이. 우리 마을에 온 걸 환영하네."],
		["대장장이 무쇠", "그 검, 날이 좀 무뎌 보이는군. 나중에 들르게."],
		["농부 보리", "올해는 밀 농사가 잘됐어요!"],
		["상인 은비", "곧 가게를 열 테니 기대하세요."],
		["아이 콩이", "우물가에서 술래잡기할래?"],
		["경비병 철수", "울타리 밖 숲은 조심하게."]]
	for i in data.size():
		var body = CharacterBody3D.new()
		var a = TAU * i / 6.0
		body.position = Vector3(cos(a) * 7.0, height(cos(a) * 7.0, sin(a) * 7.0) + 0.04, sin(a) * 7.0)
		body.floor_snap_length = 0.4
		body.floor_max_angle = deg_to_rad(52.0)
		body.floor_stop_on_slope = false
		var collision = CollisionShape3D.new()
		var capsule = CapsuleShape3D.new()
		capsule.radius = 0.29 if i != 4 else 0.23
		capsule.height = 1.82 if i != 4 else 1.42
		collision.shape = capsule
		collision.position.y = capsule.height * 0.5
		body.add_child(collision)
		add_child(body)
		var model = Person.new()
		body.add_child(model)
		model.setup(Color.from_hsv(i / 6.0, 0.55, 0.75), Color.from_hsv(0.08, 0.4, 0.35), Color.from_hsv(0.07, 0.6, 0.15 + i * 0.1))
		if i == 4:
			model.scale = Vector3.ONE * 0.78
		var tag = Label3D.new()
		tag.text = data[i][0]
		tag.font = _font()
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.position.y = 2.35
		tag.outline_size = 10
		model.add_child(tag)
		npcs.append({"node": body, "model": model, "name": data[i][0], "line": data[i][1], "home": body.position, "target": body.position, "wait": rng.randf() * 3.0})

func _font() -> Font:
	var f = SystemFont.new()
	f.font_names = PackedStringArray(["Malgun Gothic", "sans-serif"])
	return f

func _load_progress() -> void:
	var file = ConfigFile.new()
	if file.load(SAVE_PATH) != OK:
		return
	gold = int(file.get_value("progress", "gold", gold))
	quest_states = file.get_value("progress", "quests", {})
	material_inventory = file.get_value("progress", "inventory", {})
	collected_pickups = file.get_value("progress", "pickups", {})

func _save_progress() -> void:
	var file = ConfigFile.new()
	file.set_value("progress", "gold", gold)
	file.set_value("progress", "quests", quest_states)
	file.set_value("progress", "inventory", material_inventory)
	file.set_value("progress", "pickups", collected_pickups)
	var result = file.save(SAVE_PATH)
	if result != OK:
		push_warning("Could not save adventure progress: %s" % error_string(result))


func _ui() -> void:
	var layer = CanvasLayer.new()
	add_child(layer)
	var font = _font()
	var help = Label.new()
	help.text = "WASD 이동 · Shift 달리기 · Space 점프 · I 탈것 · J 퀘스트 · E 상호작용/탑승 · 마우스 시점"
	help.position = Vector2(16, 12)
	currency_label = Label.new()
	currency_label.position = Vector2(16, 38)
	currency_label.add_theme_font_override("font", font)
	currency_label.add_theme_font_size_override("font_size", 18)
	currency_label.add_theme_constant_override("outline_size", 5)
	currency_label.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(currency_label)
	hint = Label.new()
	talk = Label.new()
	for l in [help, hint, talk]:
		l.add_theme_font_override("font", font)
		l.add_theme_font_size_override("font_size", 18)
		l.add_theme_constant_override("outline_size", 6)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		layer.add_child(l)
	for l in [hint, talk]:
		l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.offset_top = -130
	talk.offset_top = -80

	inventory_panel = PanelContainer.new()
	inventory_panel.name = "VehicleInventory"
	inventory_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	inventory_panel.offset_left = -250
	inventory_panel.offset_right = 250
	inventory_panel.offset_top = -205
	inventory_panel.offset_bottom = 205
	inventory_panel.visible = false
	layer.add_child(inventory_panel)
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	inventory_panel.add_child(box)
	var title = Label.new()
	title.text = "증기기관 탈것 보관함"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", font)
	title.add_theme_font_size_override("font_size", 24)
	box.add_child(title)
	var desc = Label.new()
	desc.text = "보유한 탈것을 꺼내 즉시 탑승합니다."
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.add_theme_font_override("font", font)
	box.add_child(desc)
	_add_vehicle_inventory_button(box, font, "스팀펑크 헬리콥터", "수직 비행 · Space 상승 · Ctrl 하강 · A/D 선회", "helicopter")
	_add_vehicle_inventory_button(box, font, "스팀펑크 오토바이", "지상 주행 · W/S 가속/후진 · A/D 조향 · Space 제동", "motorcycle")
	_add_vehicle_inventory_button(box, font, "스팀펑크 보트", "강과 바다에서 부력 항해 · W/S 추진 · A/D 조향", "boat")
	var close = Button.new()
	close.text = "닫기 (I)"
	close.focus_mode = Control.FOCUS_NONE
	close.add_theme_font_override("font", font)
	close.pressed.connect(_toggle_inventory)
	box.add_child(close)

	quest_log_panel = PanelContainer.new()
	quest_log_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	quest_log_panel.offset_left = -270
	quest_log_panel.offset_right = 270
	quest_log_panel.offset_top = -185
	quest_log_panel.offset_bottom = 185
	quest_log_panel.visible = false
	layer.add_child(quest_log_panel)
	var quest_box = VBoxContainer.new()
	quest_box.add_theme_constant_override("separation", 10)
	quest_log_panel.add_child(quest_box)
	var quest_title = Label.new()
	quest_title.text = "모험 일지 · 의뢰와 소지품"
	quest_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quest_title.add_theme_font_override("font", font)
	quest_title.add_theme_font_size_override("font_size", 23)
	quest_box.add_child(quest_title)
	quest_log_text = Label.new()
	quest_log_text.custom_minimum_size = Vector2(500, 255)
	quest_log_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_log_text.add_theme_font_override("font", font)
	quest_log_text.add_theme_font_size_override("font_size", 17)
	quest_box.add_child(quest_log_text)
	var quest_close = Button.new()
	quest_close.text = "닫기 (J)"
	quest_close.focus_mode = Control.FOCUS_NONE
	quest_close.add_theme_font_override("font", font)
	quest_close.pressed.connect(_toggle_quest_log)
	quest_box.add_child(quest_close)

	shop_panel = PanelContainer.new()
	shop_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	shop_panel.offset_left = -260
	shop_panel.offset_right = 260
	shop_panel.offset_top = -205
	shop_panel.offset_bottom = 205
	shop_panel.visible = false
	layer.add_child(shop_panel)
	var shop_box = VBoxContainer.new()
	shop_box.add_theme_constant_override("separation", 9)
	shop_panel.add_child(shop_box)
	shop_title_label = Label.new()
	shop_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shop_title_label.add_theme_font_override("font", font)
	shop_title_label.add_theme_font_size_override("font_size", 23)
	shop_box.add_child(shop_title_label)
	shop_gold_label = Label.new()
	shop_gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shop_gold_label.add_theme_font_override("font", font)
	shop_box.add_child(shop_gold_label)
	shop_stock_box = VBoxContainer.new()
	shop_box.add_child(shop_stock_box)
	var shop_close = Button.new()
	shop_close.text = "상점 나가기 (E)"
	shop_close.focus_mode = Control.FOCUS_NONE
	shop_close.add_theme_font_override("font", font)
	shop_close.pressed.connect(_close_shop)
	shop_box.add_child(shop_close)
	_refresh_quest_log()

func _add_vehicle_inventory_button(parent: VBoxContainer, font: Font, title: String, details: String, kind: String) -> void:
	var button = Button.new()
	button.text = title + "\n" + details
	button.custom_minimum_size = Vector2(450, 66)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", font)
	button.pressed.connect(_summon_vehicle.bind(kind))
	parent.add_child(button)

func _toggle_inventory() -> void:
	if active_vehicle != null:
		hint.text = "탑승 중에는 인벤토리를 열 수 없습니다. E로 하차하세요."
		return
	inventory_panel.visible = not inventory_panel.visible
	if inventory_panel.visible:
		quest_log_panel.visible = false
		shop_panel.visible = false

func _unhandled_input(ev: InputEvent) -> void:
	var modal_open = inventory_panel.visible or quest_log_panel.visible or shop_panel.visible
	if ev is InputEventMouseMotion and not modal_open and ev.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
		pivot.rotation.y -= ev.relative.x * 0.006
		arm.rotation.x = clampf(arm.rotation.x - ev.relative.y * 0.004, -1.2, 0.1)
	elif ev is InputEventMouseButton and ev.pressed and not modal_open:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP:
			arm.spring_length = maxf(3.0, arm.spring_length - 0.7)
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			arm.spring_length = minf(14.0, arm.spring_length + 0.7)
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.physical_keycode == KEY_I:
			_toggle_inventory()
			get_viewport().set_input_as_handled()
		elif ev.physical_keycode == KEY_J:
			_toggle_quest_log()
			get_viewport().set_input_as_handled()
		elif ev.physical_keycode == KEY_E:
			if inventory_panel.visible or quest_log_panel.visible:
				get_viewport().set_input_as_handled()
				return
			if shop_panel.visible:
				_close_shop()
			elif active_vehicle != null:
				_dismount_vehicle()
			else:
				var item = _near_quest_item()
				if not item.is_empty():
					_collect_quest_item(item)
				else:
					var nearby = _near_vehicle()
					if nearby != null:
						_mount_vehicle(nearby)
					else:
						var n = _near()
						if n != null:
							_interact_npc(n)
			get_viewport().set_input_as_handled()

func _near():
	for n in npcs:
		if n.node.global_position.distance_to(player.global_position) < 2.6:
			return n
	return null

func _toggle_quest_log() -> void:
	quest_log_panel.visible = not quest_log_panel.visible
	if quest_log_panel.visible:
		inventory_panel.visible = false
		shop_panel.visible = false
		_refresh_quest_log()

func _near_quest_item() -> Dictionary:
	for entry in quest_items:
		var node = entry.get("node")
		if not is_instance_valid(node):
			continue
		var qid = str(entry.get("quest_id", ""))
		if not quest_states.has(qid):
			continue
		var state: Dictionary = quest_states[qid]
		if state.get("status", "") != "active":
			continue
		if node.global_position.distance_to(player.global_position) < 2.8:
			return entry
	return {}

func _collect_quest_item(entry: Dictionary) -> void:
	var qid = str(entry.get("quest_id", ""))
	if not quest_states.has(qid):
		return
	var state: Dictionary = quest_states[qid]
	if state.get("status", "") != "active":
		return
	var item_name = str(entry.get("item_name", "수집품"))
	state["count"] = int(state.get("count", 0)) + 1
	quest_states[qid] = state
	material_inventory[item_name] = int(material_inventory.get(item_name, 0)) + 1
	var node = entry.get("node")
	if is_instance_valid(node):
		node.queue_free()
	quest_items.erase(entry)
	collected_pickups[str(entry.get("pickup_id", ""))] = true
	_save_progress()
	talk.text = "%s 획득 · %d/%d" % [item_name, state["count"], state["required"]]
	talk_time = 3.0
	_refresh_quest_log()

func _interact_npc(npc: Dictionary) -> void:
	var qid = str(npc.get("quest_id", ""))
	if qid != "":
		if not quest_states.has(qid):
			for prerequisite in npc.get("quest_requires", []):
				var prerequisite_state: Dictionary = quest_states.get(str(prerequisite), {})
				if prerequisite_state.get("status", "") != "done":
					talk.text = npc.get("quest_locked", "먼저 다른 지역의 의뢰를 해결해 주세요.")
					talk_time = 5.0
					return
			quest_states[qid] = {
				"status": "active",
				"count": 0,
				"required": int(npc.get("quest_required", 1)),
				"item_name": str(npc.get("quest_item", "수집품")),
				"title": str(npc.get("quest_title", "새 의뢰")),
				"reward": int(npc.get("quest_reward", 20)),
				"description": str(npc.get("quest_description", "필요한 물건을 모아 돌아오세요."))
			}
			talk.text = str(npc.get("quest_offer", npc.get("quest_description", "의뢰를 맡았습니다.")))
			talk_time = 6.0
			_save_progress()
			_refresh_quest_log()
			return
		var state: Dictionary = quest_states[qid]
		if state.get("status", "") == "active":
			if int(state.get("count", 0)) >= int(state.get("required", 1)):
				state["status"] = "done"
				quest_states[qid] = state
				gold += int(state.get("reward", 0))
				talk.text = str(npc.get("quest_complete", "의뢰를 훌륭히 완수했군! 보상을 받게."))
			else:
				talk.text = "%s (%d/%d)" % [npc.get("quest_progress", "아직 수집품이 더 필요합니다."), state.get("count", 0), state.get("required", 1)]
			talk_time = 6.0
			_save_progress()
			_refresh_quest_log()
			return
		if state.get("status", "") == "done" and npc.has("shop_goods"):
			_open_shop(npc)
			return
		talk.text = str(npc.get("quest_after", npc.get("line", "고맙네.")))
		talk_time = 5.0
		return
	if npc.has("shop_goods"):
		_open_shop(npc)
		return
	var lines: Array = npc.get("story_lines", [])
	if not lines.is_empty():
		var index = int(npc.get("story_index", 0)) % lines.size()
		talk.text = str(lines[index])
		npc["story_index"] = index + 1
	else:
		talk.text = str(npc.get("line", "반갑습니다."))
	talk_time = 5.0

func _open_shop(npc: Dictionary) -> void:
	shop_panel.visible = true
	inventory_panel.visible = false
	quest_log_panel.visible = false
	shop_title_label.text = str(npc.get("name", "상점")) + "의 상점"
	shop_gold_label.text = "보유 골드: %d G" % gold
	for child in shop_stock_box.get_children():
		child.queue_free()
	for good in npc.get("shop_goods", []):
		var button = Button.new()
		button.text = "%s  ·  %d G\n%s" % [good.get("name", good.get("item", "상품")), int(good.get("price", 0)), good.get("description", "구매합니다.")]
		button.custom_minimum_size = Vector2(455, 62)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_buy_shop_item.bind(good))
		shop_stock_box.add_child(button)
	_refresh_quest_log()

func _buy_shop_item(good: Dictionary) -> void:
	var price = int(good.get("price", 0))
	if gold < price:
		talk.text = "골드가 부족합니다."
		talk_time = 3.0
		return
	gold -= price
	var item_name = str(good.get("item", good.get("name", "상품")))
	material_inventory[item_name] = int(material_inventory.get(item_name, 0)) + 1
	_save_progress()
	shop_gold_label.text = "보유 골드: %d G" % gold
	talk.text = "%s 구매 완료" % str(good.get("name", item_name))
	talk_time = 3.0
	_refresh_quest_log()

func _close_shop() -> void:
	shop_panel.visible = false

func _refresh_quest_log() -> void:
	if quest_log_text == null:
		return
	var lines: Array[String] = ["골드: %d G" % gold, "", "[진행 중인 의뢰]"]
	var active_count := 0
	for qid in quest_states.keys():
		var state: Dictionary = quest_states[qid]
		if state.get("status", "") == "active":
			active_count += 1
			lines.append("· %s — %s (%d/%d)" % [state.get("title", qid), state.get("description", ""), state.get("count", 0), state.get("required", 1)])
	if active_count == 0:
		lines.append("아직 진행 중인 의뢰가 없습니다. 마을과 도시의 주민에게 말을 걸어 보세요.")
	lines.append("")
	lines.append("[완료한 의뢰]")
	var done_count := 0
	for qid in quest_states.keys():
		var state: Dictionary = quest_states[qid]
		if state.get("status", "") == "done":
			done_count += 1
			lines.append("✓ " + str(state.get("title", qid)))
	if done_count == 0:
		lines.append("완료한 의뢰가 없습니다.")
	lines.append("")
	lines.append("[소지품]")
	if material_inventory.is_empty():
		lines.append("수집한 재료가 없습니다.")
	else:
		for item_name in material_inventory.keys():
			lines.append("· %s x%d" % [item_name, material_inventory[item_name]])
	quest_log_text.text = "\n".join(lines)
	if currency_label != null:
		currency_label.text = "골드 %d G · J 모험 일지" % gold

func _near_vehicle():
	for value in vehicle_instances.values():
		if is_instance_valid(value) and value.global_position.distance_to(player.global_position) < 4.5:
			return value
	return null

func _summon_vehicle(kind: String) -> void:
	if active_vehicle != null:
		return
	var vehicle
	if vehicle_instances.has(kind) and is_instance_valid(vehicle_instances[kind]):
		vehicle = vehicle_instances[kind]
	else:
		vehicle = VehicleScript.new()
		vehicle.configure(kind, self)
		add_child(vehicle)
		vehicle_instances[kind] = vehicle
	var spawn := player.global_position
	match kind:
		"helicopter":
			vehicle.global_position = Vector3(spawn.x + 1.5, height(spawn.x, spawn.z) + 3.0, spawn.z - 2.5)
			vehicle.global_rotation = Vector3.ZERO
		"boat":
			var z = clampf(spawn.z, -1600.0, 1600.0)
			var boat_x = river_x(z) if has_method("river_x") else spawn.x
			var water = water_surface_at(Vector3(boat_x, -1.0, z)) if has_method("water_surface_at") else -0.45
			vehicle.global_position = Vector3(boat_x, water + 0.18, z)
			vehicle.global_rotation = Vector3.ZERO
		_:
			var bike_x = spawn.x + 2.0
			vehicle.global_position = Vector3(bike_x, height(bike_x, spawn.z) + 0.78, spawn.z)
			vehicle.global_rotation = Vector3(0, pivot.rotation.y, 0)
	vehicle.reset_motion()
	_mount_vehicle(vehicle)
	inventory_panel.visible = false

func _mount_vehicle(vehicle) -> void:
	if active_vehicle != null or not is_instance_valid(vehicle):
		return
	active_vehicle = vehicle
	player_collider.disabled = true
	player.collision_layer = 0
	player.collision_mask = 0
	player.velocity = Vector3.ZERO
	hero.reparent(vehicle.seat_anchor)
	hero.position = Vector3.ZERO
	hero.rotation = Vector3.ZERO
	hero.set_riding(true, vehicle.kind)
	pivot.top_level = true
	pivot.global_position = vehicle.global_position + Vector3.UP * 1.45
	arm.add_excluded_object(vehicle.get_rid())
	vehicle.set_driver_input(Vector2.ZERO, 0.0, 0.0)
	hint.text = "탑승: " + vehicle.vehicle_name + " · E 하차"

func _dismount_vehicle() -> void:
	if active_vehicle == null:
		return
	var vehicle = active_vehicle
	vehicle.clear_driver()
	var exit_pos = vehicle.global_position + vehicle.global_basis.x * 1.8
	if vehicle.kind == "boat":
		var z = vehicle.global_position.z
		var shore_x = river_x(z) + 7.5 if has_method("river_x") else exit_pos.x
		exit_pos = Vector3(shore_x, height(shore_x, z) + 0.08, z)
	elif vehicle.kind == "helicopter":
		exit_pos.y = height(exit_pos.x, exit_pos.z) + 0.08
	else:
		exit_pos.y = height(exit_pos.x, exit_pos.z) + 0.08
	hero.reparent(player)
	hero.position = Vector3.ZERO
	hero.rotation = Vector3.ZERO
	hero.set_riding(false, "")
	player.global_position = exit_pos
	player.velocity = Vector3.ZERO
	player_collider.disabled = false
	player.collision_layer = 1
	player.collision_mask = 1
	active_vehicle = null
	pivot.top_level = false
	pivot.position = Vector3(0, 1.6, 0)
	hint.text = "탈것에서 내렸습니다. I로 인벤토리를 열 수 있습니다."

func _key(k: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(k) else 0.0

func _physics_process(delta: float) -> void:
	var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	if active_vehicle != null and is_instance_valid(active_vehicle):
		var move = Vector2(_key(KEY_D) - _key(KEY_A), _key(KEY_W) - _key(KEY_S))
		var vertical = _key(KEY_SPACE) - _key(KEY_CTRL)
		var brake = 1.0 if _key(KEY_SPACE) > 0.0 or _key(KEY_CTRL) > 0.0 else 0.0
		if inventory_panel.visible or quest_log_panel.visible or shop_panel.visible:
			move = Vector2.ZERO
			vertical = 0.0
			brake = 1.0
		if active_vehicle.kind == "helicopter":
			brake = 0.0
		else:
			vertical = 0.0
		active_vehicle.set_driver_input(move, vertical, brake)
		player.global_position = active_vehicle.global_position
		player.velocity = active_vehicle.linear_velocity
		pivot.global_position = active_vehicle.global_position + Vector3.UP * 1.45
		hero.animate(delta, move.length() > 0.05)
		hint.text = "%s · 속도 %.0f km/h · E 하차" % [active_vehicle.vehicle_name, active_vehicle.get_speed_kmh()]
	else:
		var dir = Vector3(_key(KEY_D) - _key(KEY_A), 0, _key(KEY_S) - _key(KEY_W)).normalized().rotated(Vector3.UP, pivot.rotation.y)
		var speed = 14.0 if _key(KEY_SHIFT) > 0.0 else 5.0
		if inventory_panel.visible or quest_log_panel.visible or shop_panel.visible:
			dir = Vector3.ZERO
		var acceleration = 24.0 if player.is_on_floor() else 6.0
		player.velocity.x = move_toward(player.velocity.x, dir.x * speed, acceleration * delta)
		player.velocity.z = move_toward(player.velocity.z, dir.z * speed, acceleration * delta)
		var in_water = player.position.y < -0.4 and player.position.y > -20.0
		if _key(KEY_SPACE) > 0.0 and (player.is_on_floor() or in_water):
			player.velocity.y = 6.5
		elif not player.is_on_floor():
			player.velocity.y -= gravity * delta
		elif player.velocity.y < 0.0:
			player.velocity.y = 0.0
		player.move_and_slide()
		player.position.x = clampf(player.position.x, -WORLD_LIMIT, WORLD_LIMIT)
		player.position.z = clampf(player.position.z, -WORLD_LIMIT, WORLD_LIMIT)
		if dir.length() > 0.1:
			hero.rotation.y = lerp_angle(hero.rotation.y, atan2(-dir.x, -dir.z), 0.2)
		hero.animate(delta, dir.length() > 0.1)
		var near = _near()
		var near_vehicle = _near_vehicle()
		var near_item = _near_quest_item()
		if not near_item.is_empty():
			hint.text = "[E] 수집: " + str(near_item.get("item_name", "퀘스트 아이템"))
		elif near_vehicle != null:
			hint.text = "[E] 탑승: " + near_vehicle.vehicle_name
		elif near != null:
			hint.text = "[E] 대화/상호작용: " + near.name
		else:
			hint.text = ""
	talk_time -= delta
	if talk_time <= 0.0:
		talk.text = ""
	for n in npcs:
		var body: CharacterBody3D = n.node
		var model: Node3D = n.model
		var to: Vector3 = n.target - body.global_position
		var stop = active_vehicle == null and body.global_position.distance_to(player.global_position) < 2.6
		# The imported MODELO_ZE source is an unrigged A-pose; keep it still while
		# retaining the same CharacterBody collision and all E-key interactions.
		var static_visual = bool(n.get("static_visual", false))
		var moving = not static_visual and to.length() > 0.2 and not stop and active_vehicle == null
		if moving:
			var travel = to.normalized()
			body.velocity.x = travel.x * 1.3
			body.velocity.z = travel.z * 1.3
			body.rotation.y = lerp_angle(body.rotation.y, atan2(-travel.x, -travel.z), 0.15)
		else:
			body.velocity.x = move_toward(body.velocity.x, 0.0, 8.0 * delta)
			body.velocity.z = move_toward(body.velocity.z, 0.0, 8.0 * delta)
			if stop:
				var facing: Vector3 = player.global_position - body.global_position
				body.rotation.y = lerp_angle(body.rotation.y, atan2(-facing.x, -facing.z), 0.15)
			elif not static_visual:
				n.wait -= delta
				if n.wait <= 0.0:
					n.wait = rng.randf_range(2.0, 6.0)
					n.target = n.home + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
		if not body.is_on_floor():
			body.velocity.y -= gravity * delta
		elif body.velocity.y < 0.0:
			body.velocity.y = 0.0
		body.move_and_slide()
		model.animate(delta, moving)
