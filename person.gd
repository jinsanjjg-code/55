extends Node3D
# Stylized heroine and villagers. Four pivot nodes retain the existing walk/vehicle animation API.

const Poly = preload("res://poly.gd")

var limbs: Array[Node3D] = []
var phase := 0.0
var riding := false
var ride_kind := ""

func _add_limb(pivot_position: Vector3, upper_size: Vector3, lower_size: Vector3, upper_color: Color, lower_color: Color, foot_color: Color, arm := false) -> void:
	var pivot := Node3D.new()
	pivot.position = pivot_position
	add_child(pivot)
	var st := Poly.begin()
	Poly.box(st, Vector3(0, -upper_size.y * 0.5, 0), upper_size, upper_color)
	Poly.box(st, Vector3(0, -upper_size.y - lower_size.y * 0.5, 0), lower_size, lower_color)
	if arm:
		Poly.box(st, Vector3(0, -upper_size.y - lower_size.y - 0.035, -0.01), Vector3(0.13, 0.12, 0.13), foot_color)
	else:
		Poly.box(st, Vector3(0, -upper_size.y - lower_size.y - 0.045, -0.07), Vector3(0.17, 0.13, 0.29), foot_color)
	Poly.node(st, pivot)
	limbs.append(pivot)

func _build_kasumi_hero(shirt: Color, pants: Color, hair: Color) -> void:
	var skin := Color("f2bd9b")
	var blue := Color("245aa5")
	var blue_light := Color("4b8acb")
	var white := Color("f6efe1")
	var gold := Color("e2b64f")
	var red := Color("a93f46")
	var hair_light := Color("df8545")
	var st := Poly.begin()

	# Blue fitted jacket, white front panel and a short, flared adventurer skirt.
	Poly.frustum(st, Vector3(0, 0.78, 0), 0.32, 0.23, 0.30, 8, blue)
	Poly.frustum(st, Vector3(0, 1.02, 0), 0.235, 0.275, 0.42, 8, shirt)
	Poly.box(st, Vector3(0, 1.22, -0.178), Vector3(0.19, 0.35, 0.035), white)
	Poly.box(st, Vector3(0, 1.00, -0.205), Vector3(0.43, 0.075, 0.045), gold)
	Poly.box(st, Vector3(0, 1.015, -0.232), Vector3(0.10, 0.085, 0.025), red)
	Poly.box(st, Vector3(-0.07, 1.43, -0.135), Vector3(0.13, 0.11, 0.06), white)
	Poly.box(st, Vector3(0.07, 1.43, -0.135), Vector3(0.13, 0.11, 0.06), white)
	Poly.box(st, Vector3(0, 1.36, -0.19), Vector3(0.12, 0.10, 0.05), red)
	Poly.box(st, Vector3(0, 1.19, -0.215), Vector3(0.055, 0.055, 0.025), gold)
	Poly.box(st, Vector3(-0.205, 1.27, -0.02), Vector3(0.055, 0.30, 0.055), blue_light)
	Poly.box(st, Vector3(0.205, 1.27, -0.02), Vector3(0.055, 0.30, 0.055), blue_light)
	Poly.box(st, Vector3(0, 0.83, -0.17), Vector3(0.30, 0.035, 0.035), gold)

	# Neck and expressive anime-style face. The character faces -Z.
	Poly.frustum(st, Vector3(0, 1.43, 0), 0.085, 0.075, 0.12, 6, skin)
	Poly.ball(st, Vector3(0, 1.64, -0.015), 0.225, skin)
	for side in [-1.0, 1.0]:
		Poly.box(st, Vector3(side * 0.085, 1.655, -0.213), Vector3(0.070, 0.060, 0.024), white)
		Poly.box(st, Vector3(side * 0.085, 1.655, -0.231), Vector3(0.032, 0.048, 0.012), Color("315a93"))
		Poly.box(st, Vector3(side * 0.085, 1.657, -0.240), Vector3(0.014, 0.026, 0.008), Color("202b43"))
		Poly.box(st, Vector3(side * 0.075, 1.690, -0.220), Vector3(0.070, 0.012, 0.012), hair)
		Poly.ball(st, Vector3(side * 0.095, 1.675, -0.248), 0.010, Color.WHITE)
	Poly.ball(st, Vector3(0, 1.615, -0.232), 0.018, skin)
	Poly.box(st, Vector3(0, 1.575, -0.230), Vector3(0.045, 0.010, 0.010), Color("a9565a"))

	# Copper hair cap, long side locks and a thick back ponytail.
	Poly.ball(st, Vector3(0, 1.775, 0.015), 0.205, hair)
	Poly.frustum(st, Vector3(0, 1.72, 0.01), 0.225, 0.17, 0.14, 8, hair)
	Poly.frustum(st, Vector3(-0.17, 1.30, 0.015), 0.075, 0.045, 0.48, 6, hair)
	Poly.frustum(st, Vector3(0.17, 1.30, 0.015), 0.075, 0.045, 0.48, 6, hair)
	Poly.box(st, Vector3(-0.205, 1.46, 0.04), Vector3(0.075, 0.48, 0.13), hair)
	Poly.box(st, Vector3(0.205, 1.46, 0.04), Vector3(0.075, 0.48, 0.13), hair)
	Poly.frustum(st, Vector3(0, 1.06, 0.15), 0.105, 0.17, 0.70, 7, hair)
	Poly.box(st, Vector3(-0.09, 1.755, -0.185), Vector3(0.105, 0.13, 0.07), hair_light)
	Poly.box(st, Vector3(0.025, 1.775, -0.195), Vector3(0.105, 0.10, 0.065), hair)
	Poly.box(st, Vector3(0.13, 1.745, -0.17), Vector3(0.075, 0.12, 0.06), hair_light)
	Poly.box(st, Vector3(0.18, 1.70, -0.16), Vector3(0.065, 0.055, 0.035), red)

	# Shoulder mantle and a small gold crest make the silhouette readable at low resolution.
	Poly.box(st, Vector3(0, 1.47, 0.11), Vector3(0.46, 0.13, 0.08), blue)
	Poly.box(st, Vector3(0, 1.45, -0.16), Vector3(0.10, 0.05, 0.025), gold)
	Poly.box(st, Vector3(-0.24, 1.40, 0.13), Vector3(0.10, 0.20, 0.08), red)
	Poly.box(st, Vector3(0.24, 1.40, 0.13), Vector3(0.10, 0.20, 0.08), red)
	Poly.node(st, self)

	# Legs, sleeves and hands are independent pivots for walking and riding.
	_add_limb(Vector3(-0.14, 0.79, 0), Vector3(0.17, 0.34, 0.17), Vector3(0.15, 0.34, 0.15), white, blue, Color("342e3c"))
	_add_limb(Vector3(0.14, 0.79, 0), Vector3(0.17, 0.34, 0.17), Vector3(0.15, 0.34, 0.15), white, blue, Color("342e3c"))
	_add_limb(Vector3(-0.28, 1.36, 0), Vector3(0.16, 0.31, 0.16), Vector3(0.13, 0.25, 0.13), shirt, skin, skin, true)
	_add_limb(Vector3(0.28, 1.36, 0), Vector3(0.16, 0.31, 0.16), Vector3(0.13, 0.25, 0.13), shirt, skin, skin, true)

	set_meta("character_style", "Kasumi-inspired copper-haired blue-and-white heroine")
	set_meta("hair_color", hair.to_html())
	set_meta("outfit_palette", "sapphire, ivory, gold and crimson")
	set_meta("human_height", 1.82)

func _build_villager(shirt: Color, pants: Color, hair: Color) -> void:
	var skin := Color("e8b48c")
	var st := Poly.begin()
	Poly.frustum(st, Vector3(0, 0.82, 0), 0.25, 0.20, 0.57, 7, shirt)
	Poly.box(st, Vector3(0, 0.83, -0.13), Vector3(0.23, 0.08, 0.035), pants)
	Poly.ball(st, Vector3(0, 1.62, -0.01), 0.22, skin)
	Poly.frustum(st, Vector3(0, 1.68, 0.02), 0.22, 0.15, 0.16, 7, hair)
	for side in [-1.0, 1.0]:
		Poly.box(st, Vector3(side * 0.08, 1.63, -0.205), Vector3(0.035, 0.035, 0.02), Color("292b33"))
	Poly.node(st, self)
	_add_limb(Vector3(-0.13, 0.80, 0), Vector3(0.16, 0.36, 0.16), Vector3(0.14, 0.34, 0.14), pants, pants.darkened(0.08), Color("49352b"))
	_add_limb(Vector3(0.13, 0.80, 0), Vector3(0.16, 0.36, 0.16), Vector3(0.14, 0.34, 0.14), pants, pants.darkened(0.08), Color("49352b"))
	_add_limb(Vector3(-0.28, 1.34, 0), Vector3(0.15, 0.30, 0.15), Vector3(0.12, 0.24, 0.12), shirt, skin, skin, true)
	_add_limb(Vector3(0.28, 1.34, 0), Vector3(0.15, 0.30, 0.15), Vector3(0.12, 0.24, 0.12), shirt, skin, skin, true)
	set_meta("character_style", "low-poly villager")
	set_meta("human_height", 1.82)

func setup(shirt: Color, pants: Color, hair: Color, hero := false) -> void:
	limbs.clear()
	if hero:
		_build_kasumi_hero(shirt, pants, hair)
	else:
		_build_villager(shirt, pants, hair)

func set_riding(enabled: bool, vehicle_kind: String = "") -> void:
	riding = enabled
	ride_kind = vehicle_kind
	phase = 0.0
	if not riding:
		rotation.x = 0.0
		for joint in limbs:
			joint.rotation = Vector3.ZERO

func animate(delta: float, moving: bool) -> void:
	phase += delta * (9.0 if moving else 3.0)
	if limbs.size() != 4:
		return
	if riding:
		var leg_pose := 0.9
		var arm_pose := -0.45
		match ride_kind:
			"motorcycle":
				leg_pose = 0.72
				arm_pose = -1.12
			"helicopter":
				leg_pose = 0.88
				arm_pose = -0.92
			"boat":
				leg_pose = 1.08
				arm_pose = -0.35
		for i in 2:
			limbs[i].rotation.x = lerpf(limbs[i].rotation.x, leg_pose, 0.18)
			limbs[i].rotation.z = lerpf(limbs[i].rotation.z, 0.16 if i == 0 else -0.16, 0.18)
		for i in 2:
			var index := i + 2
			limbs[index].rotation.x = lerpf(limbs[index].rotation.x, arm_pose, 0.18)
		rotation.x = lerpf(rotation.x, -0.06 if ride_kind != "boat" else 0.0, 0.12)
		return

	var swing := sin(phase) * 0.62 if moving else 0.0
	for i in 4:
		var direction := 1.0 if i == 0 or i == 3 else -1.0
		limbs[i].rotation.x = lerpf(limbs[i].rotation.x, swing * direction, 0.30)
		limbs[i].rotation.z = lerpf(limbs[i].rotation.z, 0.0, 0.20)
	rotation.x = lerpf(rotation.x, 0.0, 0.20)
