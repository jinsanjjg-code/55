extends Node3D
# Village, player, inventory and vehicle interaction. Terrain and world forces live in child systems.

const Poly = preload("res://poly.gd")
const Person = preload("res://person.gd")
const VehicleScript = preload("res://vehicle.gd")
const MapleDBBrowser = preload("res://mapledb_browser.gd")
const MapleDBSnail = preload("res://mapledb_snail.gd")
const WORLD_LIMIT := 1900.0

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
var mapledb_browser: CanvasLayer
var mapledb_data: Dictionary = {}
var mapledb_current_map_id := 100000000
var mapledb_snails: Array = []
var player_hp_max := 100
var player_hp := 100
var player_exp := 0
var player_meso := 100
var red_potion_count := 0
var snail_contact_timer := 0.0
var player_stats_label: Label
var player_hp_bar: ProgressBar
var potion_panel: PanelContainer
var potion_info_label: Label
var potion_status_label: Label
var potion_buy_button: Button
var potion_use_button: Button
var active_vehicle
var vehicle_instances: Dictionary = {}

# Virtual environment hooks. World/large-world scripts override these defaults.
func river_x(_z: float) -> float:
	return 27.0

func water_surface_at(_p: Vector3) -> float:
	return -INF

func height(x: float, z: float) -> float:
	var t = smoothstep(22.0, 36.0, Vector2(x, z).length())
	return t * (noise.get_noise_2d(x, z) * 7.0 + 2.0)

func _ready() -> void:
	_load_mapledb_samples()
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
	_spawn_mapledb_npc()
	_spawn_mapledb_snails()
	_ui()
	_refresh_player_hud()

func _load_mapledb_samples() -> void:
	var file := FileAccess.open("res://data/mapledb/samples.json", FileAccess.READ)
	if file == null:
		push_warning("MapleDB samples are not available; base game content will remain active.")
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		mapledb_data = parsed
		var maps: Array = mapledb_data.get("map", [])
		if not maps.is_empty():
			mapledb_current_map_id = int(maps[0].get("id", 100000000))

func get_mapledb_record(category: String, entity_id: int) -> Dictionary:
	var records: Array = mapledb_data.get(category, [])
	for record in records:
		if record is Dictionary and int(record.get("id", 0)) == entity_id:
			return record
	return {}

func get_mapledb_region_info() -> Dictionary:
	var maps: Array = mapledb_data.get("map", [])
	if not maps.is_empty() and maps[0] is Dictionary:
		return maps[0]
	return {}

func _spawn_mapledb_npc() -> void:
	var records: Array = mapledb_data.get("npc", [])
	if records.is_empty():
		return
	var record: Dictionary = records[0]
	var full_name := str(record.get("name", "카산드라"))
	var display_name := full_name.split(" ")[0]
	var maps: Array = record.get("maps", [])
	var region_list := ", ".join(PackedStringArray(maps))
	var body := CharacterBody3D.new()
	body.position = Vector3(10.0, height(10.0, 0.0) + 0.04, 0.0)
	body.floor_snap_length = 0.4
	body.floor_max_angle = deg_to_rad(52.0)
	body.floor_stop_on_slope = false
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.7
	collision.shape = capsule
	collision.position.y = capsule.height * 0.5
	body.add_child(collision)
	add_child(body)
	var model := Person.new()
	body.add_child(model)
	model.setup(Color("647eb1"), Color("3e4059"), Color("bd7547"), false, 3)
	var tag := Label3D.new()
	tag.text = display_name
	tag.font = _font()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position.y = 2.35
	tag.outline_size = 10
	model.add_child(tag)
	var line := "MapleDB NPC #%d · 활동 지역: %s" % [int(record.get("id", 9010010)), region_list]
	npcs.append({
		"node": body,
		"model": model,
		"name": display_name,
		"line": line,
		"home": body.position,
		"target": body.position,
		"wait": 2.0,
		"mapledb_id": int(record.get("id", 9010010)),
		"kind": "mapledb_npc"
	})

func _spawn_mapledb_snails() -> void:
	var records: Array = mapledb_data.get("mob", [])
	if records.is_empty():
		return
	var record: Dictionary = records[0]
	# The collected record lists Henesys East Forest as a spawn map.
	_spawn_mapledb_snail(record, 43.0, 7.0)
	_spawn_mapledb_snail(record, 49.0, 13.0)
	_spawn_mapledb_snail(record, 46.0, -5.0)

func _spawn_mapledb_snail(record: Dictionary, x: float, z: float) -> void:
	var snail := MapleDBSnail.new()
	var spawn_position := Vector3(x, height(x, z) + 0.08, z)
	snail.configure(self, player, record, spawn_position)
	snail.defeated.connect(_on_mapledb_snail_defeated)
	add_child(snail)
	mapledb_snails.append(snail)

func _on_mapledb_snail_defeated(exp_reward: int, monster_id: int) -> void:
	player_exp += exp_reward
	talk.text = "달팽이 #%d 처치 · EXP +%d" % [monster_id, exp_reward]
	talk_time = 2.5
	_refresh_player_hud()

func _attack_nearest_mapledb_snail() -> void:
	var closest = null
	var closest_distance := 3.2
	for snail in mapledb_snails:
		if not is_instance_valid(snail):
			continue
		var distance := player.global_position.distance_to(snail.global_position)
		if distance < closest_distance:
			closest = snail
			closest_distance = distance
	if closest == null:
		hint.text = "공격 범위 안에 달팽이가 없습니다."
		return
	closest.receive_damage(4)
	if is_instance_valid(closest):
		talk.text = "달팽이에게 피해 4 · 남은 HP %d" % int(closest.get("hp"))
		talk_time = 1.2

func _damage_player(amount: int) -> void:
	player_hp = maxi(0, player_hp - maxi(0, amount))
	if player_hp == 0:
		player_hp = player_hp_max
		player.global_position = Vector3(0, height(0, 9) + 0.08, 9)
		player.velocity = Vector3.ZERO
		talk.text = "기절했습니다. 헤네시스에서 회복했습니다."
		talk_time = 3.0
	_refresh_player_hud()

func _purchase_red_potion() -> void:
	var potion := get_mapledb_record("item", 2000000)
	if potion.is_empty():
		potion_status_label.text = "빨간 포션 데이터가 없습니다."
		return
	var price := int(potion.get("shop_price_meso", 25))
	if player_meso < price:
		potion_status_label.text = "메소가 부족합니다."
		return
	player_meso -= price
	red_potion_count += 1
	potion_status_label.text = "빨간 포션을 구매했습니다."
	_refresh_potion_panel()
	_refresh_player_hud()

func _use_red_potion() -> void:
	var potion := get_mapledb_record("item", 2000000)
	if red_potion_count <= 0:
		potion_status_label.text = "사용할 빨간 포션이 없습니다."
		return
	if player_hp >= player_hp_max:
		potion_status_label.text = "HP가 이미 가득 찼습니다."
		return
	var heal := int(potion.get("hp_recovery_amount", 50))
	player_hp = mini(player_hp_max, player_hp + heal)
	red_potion_count -= 1
	potion_status_label.text = "빨간 포션 사용 · HP +%d" % heal
	_refresh_potion_panel()
	_refresh_player_hud()

func _refresh_player_hud() -> void:
	if player_stats_label != null:
		player_stats_label.text = "HP %d/%d  ·  EXP %d  ·  메소 %d  ·  빨간 포션 x%d" % [player_hp, player_hp_max, player_exp, player_meso, red_potion_count]
	if player_hp_bar != null:
		player_hp_bar.max_value = player_hp_max
		player_hp_bar.value = player_hp
		player_hp_bar.modulate = Color("6cc76e") if player_hp > 35 else Color("d85a55")
	_refresh_potion_panel()

func _refresh_potion_panel() -> void:
	if potion_panel == null:
		return
	var potion := get_mapledb_record("item", 2000000)
	var price := int(potion.get("shop_price_meso", 25))
	var heal := int(potion.get("hp_recovery_amount", 50))
	potion_info_label.text = "%s (#%d)\n%s\n가격 %d 메소 · 회복량 HP +%d\n보유 수량: %d" % [
		str(potion.get("name", "빨간 포션")),
		int(potion.get("id", 2000000)),
		str(potion.get("description", "")),
		price, heal, red_potion_count
	]
	potion_buy_button.disabled = player_meso < price
	potion_use_button.disabled = red_potion_count <= 0 or player_hp >= player_hp_max

func _toggle_potion_panel() -> void:
	if potion_panel == null:
		return
	potion_panel.visible = not potion_panel.visible
	_refresh_potion_panel()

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
	cap.radius = 0.4
	cap.height = 1.8
	player_collider.shape = cap
	player_collider.position.y = 0.9
	player.add_child(player_collider)
	hero = Person.new()
	player.add_child(hero)
	hero.setup(Color("2863aa"), Color("37394f"), Color("c86d39"), true, 0)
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
		capsule.radius = 0.32 if i != 4 else 0.24
		capsule.height = 1.7 if i != 4 else 1.2
		collision.shape = capsule
		collision.position.y = capsule.height * 0.5
		body.add_child(collision)
		add_child(body)
		var model = Person.new()
		body.add_child(model)
		model.setup(Color.from_hsv(i / 6.0, 0.55, 0.75), Color.from_hsv(0.08, 0.4, 0.35), Color.from_hsv(0.07, 0.6, 0.15 + i * 0.1), false, i)
		if i == 4:
			model.scale = Vector3.ONE * 0.7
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

func _ui() -> void:
	var layer = CanvasLayer.new()
	add_child(layer)
	var font = _font()
	var help = Label.new()
	help.text = "WASD 이동 · Shift 달리기 · Space 점프 · K 공격 · Q 포션 사용 · P 소비품 · I 탈것 · J 도감"
	help.position = Vector2(16, 12)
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

	mapledb_browser = MapleDBBrowser.new()
	add_child(mapledb_browser)

	player_stats_label = Label.new()
	player_stats_label.position = Vector2(16, 42)
	player_stats_label.add_theme_font_override("font", font)
	player_stats_label.add_theme_font_size_override("font_size", 16)
	player_stats_label.add_theme_constant_override("outline_size", 5)
	player_stats_label.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(player_stats_label)

	player_hp_bar = ProgressBar.new()
	player_hp_bar.position = Vector2(16, 68)
	player_hp_bar.custom_minimum_size = Vector2(240, 16)
	player_hp_bar.show_percentage = false
	layer.add_child(player_hp_bar)

	potion_panel = PanelContainer.new()
	potion_panel.name = "MapleDBItemInventory"
	potion_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	potion_panel.offset_left = -230
	potion_panel.offset_right = 230
	potion_panel.offset_top = -155
	potion_panel.offset_bottom = 155
	potion_panel.visible = false
	layer.add_child(potion_panel)

	var potion_box := VBoxContainer.new()
	potion_box.add_theme_constant_override("separation", 10)
	potion_panel.add_child(potion_box)

	var potion_title := Label.new()
	potion_title.text = "소비 아이템"
	potion_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	potion_title.add_theme_font_override("font", font)
	potion_title.add_theme_font_size_override("font_size", 24)
	potion_box.add_child(potion_title)

	potion_info_label = Label.new()
	potion_info_label.add_theme_font_override("font", font)
	potion_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	potion_box.add_child(potion_info_label)

	potion_status_label = Label.new()
	potion_status_label.add_theme_font_override("font", font)
	potion_box.add_child(potion_status_label)

	potion_buy_button = Button.new()
	potion_buy_button.text = "빨간 포션 구매"
	potion_buy_button.add_theme_font_override("font", font)
	potion_buy_button.pressed.connect(_purchase_red_potion)
	potion_box.add_child(potion_buy_button)

	potion_use_button = Button.new()
	potion_use_button.text = "빨간 포션 사용 (Q)"
	potion_use_button.add_theme_font_override("font", font)
	potion_use_button.pressed.connect(_use_red_potion)
	potion_box.add_child(potion_use_button)

	var potion_close := Button.new()
	potion_close.text = "닫기 (P)"
	potion_close.add_theme_font_override("font", font)
	potion_close.pressed.connect(_toggle_potion_panel)
	potion_box.add_child(potion_close)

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

func _unhandled_input(ev: InputEvent) -> void:
	if potion_panel != null and potion_panel.visible:
		if ev is InputEventKey and ev.pressed and not ev.echo:
			if ev.physical_keycode == KEY_P or ev.physical_keycode == KEY_ESCAPE:
				_toggle_potion_panel()
		get_viewport().set_input_as_handled()
		return
	if mapledb_browser != null and mapledb_browser.is_open():
		if ev is InputEventKey and ev.pressed and not ev.echo and ev.physical_keycode == KEY_J:
			mapledb_browser.toggle()
		get_viewport().set_input_as_handled()
		return
	if ev is InputEventMouseMotion and not inventory_panel.visible and ev.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
		pivot.rotation.y -= ev.relative.x * 0.006
		arm.rotation.x = clampf(arm.rotation.x - ev.relative.y * 0.004, -1.2, 0.1)
	elif ev is InputEventMouseButton and ev.pressed and not inventory_panel.visible:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP:
			arm.spring_length = maxf(3.0, arm.spring_length - 0.7)
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			arm.spring_length = minf(14.0, arm.spring_length + 0.7)
	elif ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.physical_keycode == KEY_K:
			if active_vehicle == null:
				_attack_nearest_mapledb_snail()
			get_viewport().set_input_as_handled()
		elif ev.physical_keycode == KEY_Q:
			_use_red_potion()
			get_viewport().set_input_as_handled()
		elif ev.physical_keycode == KEY_P:
			_toggle_potion_panel()
			get_viewport().set_input_as_handled()
		elif ev.physical_keycode == KEY_I:
			_toggle_inventory()
			get_viewport().set_input_as_handled()
		elif ev.physical_keycode == KEY_J:
			mapledb_browser.toggle()
			get_viewport().set_input_as_handled()
		elif ev.physical_keycode == KEY_E:
			if active_vehicle != null:
				_dismount_vehicle()
			else:
				var nearby = _near_vehicle()
				if nearby != null:
					_mount_vehicle(nearby)
				else:
					var n = _near()
					if n != null:
						talk.text = n.name + ": " + n.line
						talk_time = 4.0
			get_viewport().set_input_as_handled()

func _near():
	for n in npcs:
		if n.node.global_position.distance_to(player.global_position) < 2.6:
			return n
	return null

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
		if inventory_panel.visible or (mapledb_browser != null and mapledb_browser.is_open()) or potion_panel.visible:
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
		if inventory_panel.visible or (mapledb_browser != null and mapledb_browser.is_open()) or potion_panel.visible:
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
		if near_vehicle != null:
			hint.text = "[E] 탑승: " + near_vehicle.vehicle_name
		else:
			hint.text = "[E] 대화: " + near.name if near != null else ""
	talk_time -= delta
	if talk_time <= 0.0:
		talk.text = ""
	for n in npcs:
		var body: CharacterBody3D = n.node
		var model: Node3D = n.model
		var to: Vector3 = n.target - body.global_position
		var stop = active_vehicle == null and body.global_position.distance_to(player.global_position) < 2.6
		var moving = to.length() > 0.2 and not stop and active_vehicle == null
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
			else:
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

	snail_contact_timer = maxf(0.0, snail_contact_timer - delta)
	if active_vehicle == null and snail_contact_timer <= 0.0:
		for snail in mapledb_snails:
			if is_instance_valid(snail) and player.global_position.distance_to(snail.global_position) < 1.25:
				_damage_player(4)
				snail_contact_timer = 1.2
				talk.text = "달팽이와 부딪혔습니다. HP -4"
				talk_time = 1.0
				break
	_refresh_player_hud()
