extends CharacterBody3D
# Low-poly gameplay adaptation of the collected MapleDB Snail record.
# HP and EXP are sourced from samples.json. Contact damage is game tuning.
signal defeated(exp_reward: int, monster_id: int)

const Poly = preload("res://poly.gd")
var world_root: Node3D
var player_target: CharacterBody3D
var monster_id := 100100
var monster_name := "달팽이"
var monster_level := 1
var max_hp := 8
var hp := 8
var exp_reward := 3
var wander_origin := Vector3.ZERO
var wander_target := Vector3.ZERO
var wander_timer := 0.0
var walk_phase := 0.0
var info_tag: Label3D

func configure(root: Node3D, player: CharacterBody3D, record: Dictionary, spawn_position: Vector3) -> void:
	world_root = root
	player_target = player
	monster_id = int(record.get("id", 100100))
	monster_name = str(record.get("name", "달팽이")).split(" ")[0]
	monster_level = int(record.get("level", 1))
	max_hp = int(record.get("hp", 8))
	hp = max_hp
	exp_reward = int(record.get("exp", 3))
	position = spawn_position
	wander_origin = spawn_position
	wander_target = spawn_position
	floor_snap_length = 0.45
	floor_max_angle = deg_to_rad(55.0)
	floor_stop_on_slope = false
	safe_margin = 0.04

	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.43
	capsule.height = 0.72
	collision.shape = capsule
	collision.position.y = 0.34
	add_child(collision)
	_build_visual()
	add_to_group("mapledb_monsters")
	set_meta("mapledb_id", monster_id)
	set_meta("mapledb_hp", max_hp)
	set_meta("mapledb_exp", exp_reward)

func _build_visual() -> void:
	var st := Poly.begin()
	var body_green := Color("9fbf56")
	var light_green := Color("c4d77b")
	var shell_brown := Color("8d5b38")
	var shell_light := Color("c18b55")
	Poly.ball(st, Vector3(0, 0.22, -0.05), 0.42, body_green)
	Poly.box(st, Vector3(0, 0.19, -0.30), Vector3(0.58, 0.18, 0.42), light_green)
	Poly.ball(st, Vector3(0, 0.54, 0.10), 0.36, shell_brown)
	Poly.ball(st, Vector3(0, 0.63, 0.12), 0.25, shell_light)
	Poly.ball(st, Vector3(0, 0.65, 0.14), 0.13, shell_brown)
	for side in [-1.0, 1.0]:
		Poly.box(st, Vector3(side * 0.16, 0.56, -0.28), Vector3(0.055, 0.27, 0.055), body_green)
		Poly.ball(st, Vector3(side * 0.16, 0.70, -0.28), 0.075, light_green)
		Poly.ball(st, Vector3(side * 0.16, 0.71, -0.345), 0.035, Color("242a2c"))
	Poly.node(st, self)
	info_tag = Label3D.new()
	info_tag.text = "%s Lv.%d  HP %d/%d" % [monster_name, monster_level, hp, max_hp]
	info_tag.position.y = 1.05
	info_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	info_tag.font_size = 24
	info_tag.outline_size = 8
	info_tag.modulate = Color("fff1c6")
	add_child(info_tag)

func receive_damage(amount: int) -> void:
	if hp <= 0:
		return
	hp = maxi(0, hp - maxi(0, amount))
	if info_tag != null:
		info_tag.text = "%s Lv.%d  HP %d/%d" % [monster_name, monster_level, hp, max_hp]
	if hp <= 0:
		defeated.emit(exp_reward, monster_id)
		queue_free()

func _physics_process(delta: float) -> void:
	if not is_instance_valid(player_target):
		return
	var to_player := player_target.global_position - global_position
	to_player.y = 0.0
	var desired := Vector3.ZERO
	if to_player.length() < 6.0 and to_player.length() > 1.25:
		desired = to_player.normalized() * 0.48
	else:
		wander_timer -= delta
		var to_wander := wander_target - global_position
		to_wander.y = 0.0
		if wander_timer <= 0.0 or to_wander.length() < 0.45:
			wander_timer = randf_range(2.0, 4.5)
			var angle := randf() * TAU
			var radius := randf_range(1.0, 4.0)
			wander_target = wander_origin + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
		if to_wander.length() > 0.25:
			desired = to_wander.normalized() * 0.34
	velocity.x = move_toward(velocity.x, desired.x, 1.5 * delta)
	velocity.z = move_toward(velocity.z, desired.z, 1.5 * delta)
	if desired.length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-desired.x, -desired.z), 0.12)
		walk_phase += delta * 5.0
		rotation.z = sin(walk_phase) * 0.035
	else:
		rotation.z = lerpf(rotation.z, 0.0, 0.1)
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * delta
	move_and_slide()
