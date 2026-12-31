extends Node3D
# Shared Kasumi-inspired anime humanoid for the player and every human NPC.
# Build-10 baseline: preserve the existing CharacterBody3D and vehicle-facing APIs.
# Keeps the four-pivot animation contract used by walking and vehicle controllers.

const Poly = preload("res://poly.gd")
const HUMAN_HEIGHT := 1.82

var limbs: Array[Node3D] = []
var phase := 0.0
var riding := false
var ride_kind := ""
var character_variant := 0
var is_hero := false

func _add_limb(pivot_position: Vector3, upper_length: float, lower_length: float, width: float, upper_color: Color, lower_color: Color, skin: Color, boot_color: Color, is_arm := false) -> void:
	var st := Poly.begin()
	var upper_depth := width * (0.92 if is_arm else 1.0)
	Poly.box(st, Vector3(0, -upper_length * 0.5, 0), Vector3(width, upper_length, upper_depth), upper_color)
	Poly.box(st, Vector3(0, -upper_length - lower_length * 0.5, -0.008), Vector3(width * 0.86, lower_length, upper_depth * 0.9), lower_color)
	if is_arm:
		Poly.box(st, Vector3(0, -upper_length - lower_length - 0.045, -0.018), Vector3(0.115, 0.12, 0.105), skin)
		Poly.box(st, Vector3(0, -upper_length - lower_length - 0.105, -0.02), Vector3(0.075, 0.055, 0.08), skin)
	else:
		Poly.box(st, Vector3(0, -upper_length - lower_length - 0.065, -0.075), Vector3(0.19, 0.13, 0.30), boot_color)
		Poly.box(st, Vector3(0, -upper_length - 0.025, -0.006), Vector3(width * 1.08, 0.055, upper_depth * 1.08), boot_color)
	var pivot := Poly.node(st, self, pivot_position)
	limbs.append(pivot)

func _build_face(st: SurfaceTool, skin: Color, hair: Color, eye_color: Color) -> void:
	# Head faces -Z. Large eyes, highlights and graphic brows remain readable at game distance.
	Poly.frustum(st, Vector3(0, 1.405, 0.005), 0.075, 0.07, 0.14, 7, skin)
	Poly.ball(st, Vector3(0, 1.625, -0.005), 0.205, skin)
	for side in [-1.0, 1.0]:
		Poly.box(st, Vector3(side * 0.078, 1.64, -0.184), Vector3(0.076, 0.068, 0.026), Color("fff2e9"))
		Poly.box(st, Vector3(side * 0.078, 1.642, -0.202), Vector3(0.042, 0.055, 0.014), eye_color)
		Poly.box(st, Vector3(side * 0.078, 1.642, -0.212), Vector3(0.020, 0.045, 0.009), Color("252b40"))
		Poly.box(st, Vector3(side * 0.064, 1.671, -0.204), Vector3(0.020, 0.020, 0.009), Color.WHITE)
		Poly.box(st, Vector3(side * 0.078, 1.687, -0.189), Vector3(0.085, 0.014, 0.018), hair.darkened(0.12))
		Poly.box(st, Vector3(side * 0.218, 1.615, -0.005), Vector3(0.052, 0.085, 0.055), skin)
	Poly.box(st, Vector3(0, 1.605, -0.207), Vector3(0.032, 0.045, 0.028), skin.lightened(0.06))
	Poly.box(st, Vector3(0, 1.555, -0.202), Vector3(0.050, 0.012, 0.012), Color("a94e58"))

func _build_hair(st: SurfaceTool, hair: Color, variant: int, hero: bool) -> void:
	var back_hair := hair.darkened(0.12)
	Poly.ball(st, Vector3(0, 1.785, 0.035), 0.205, hair)
	Poly.frustum(st, Vector3(0, 1.69, 0.025), 0.215, 0.17, 0.17, 8, back_hair)
	# Rear hair volume; length varies by resident while keeping the same visual language.
	var rear_length := 0.54 if hero or variant == 3 else (0.42 if variant == 2 or variant == 4 else 0.25)
	Poly.frustum(st, Vector3(0, 1.32, 0.15), 0.12, 0.16, rear_length, 7, back_hair)
	for side in [-1.0, 1.0]:
		var side_length := 0.46 if hero or variant == 2 or variant == 3 else 0.29
		Poly.frustum(st, Vector3(side * 0.15, 1.34, 0.025), 0.075, 0.045, side_length, 6, hair)
		Poly.box(st, Vector3(side * 0.17, 1.54, -0.01), Vector3(0.07, 0.30, 0.11), hair)
	# Layered fringe locks make the hairstyle distinct in silhouette.
	Poly.box(st, Vector3(-0.105, 1.755, -0.15), Vector3(0.105, 0.13, 0.095), hair)
	Poly.box(st, Vector3(0.005, 1.775, -0.17), Vector3(0.105, 0.105, 0.08), hair.lightened(0.05))
	Poly.box(st, Vector3(0.105, 1.745, -0.145), Vector3(0.09, 0.13, 0.095), hair)
	if hero:
		Poly.box(st, Vector3(-0.205, 1.69, -0.075), Vector3(0.065, 0.12, 0.07), hair.lightened(0.2))
		Poly.box(st, Vector3(0.18, 1.70, -0.06), Vector3(0.055, 0.10, 0.065), hair.lightened(0.18))
	elif variant == 4:
		Poly.box(st, Vector3(-0.19, 1.70, -0.06), Vector3(0.09, 0.075, 0.06), Color("e58ca9"))
		Poly.box(st, Vector3(0.19, 1.70, -0.06), Vector3(0.09, 0.075, 0.06), Color("e58ca9"))

func _build_outfit(st: SurfaceTool, shirt: Color, pants: Color, skin: Color, hero: bool, variant: int) -> void:
	var trim := Color("e4b84f")
	var light_cloth := Color("f3eadd")
	var dark_trim := shirt.darkened(0.35)
	# Waist, fitted torso and shoulder line.
	Poly.frustum(st, Vector3(0, 0.78, 0), 0.245, 0.225, 0.28, 8, pants)
	Poly.frustum(st, Vector3(0, 1.00, 0), 0.225, 0.285, 0.40, 8, shirt)
	Poly.box(st, Vector3(0, 1.34, 0.005), Vector3(0.48, 0.14, 0.30), shirt)
	Poly.frustum(st, Vector3(0, 1.395, -0.005), 0.075, 0.06, 0.11, 6, skin)
	# Collar, front panel, belt and small buttons.
	Poly.box(st, Vector3(-0.075, 1.365, -0.15), Vector3(0.13, 0.10, 0.045), light_cloth)
	Poly.box(st, Vector3(0.075, 1.365, -0.15), Vector3(0.13, 0.10, 0.045), light_cloth)
	Poly.box(st, Vector3(0, 1.19, -0.172), Vector3(0.16, 0.31, 0.035), light_cloth)
	Poly.box(st, Vector3(0, 0.965, -0.19), Vector3(0.43, 0.065, 0.045), dark_trim)
	Poly.box(st, Vector3(0, 0.965, -0.217), Vector3(0.085, 0.075, 0.024), trim)
	for y in [1.12, 1.22, 1.31]:
		Poly.box(st, Vector3(0, y, -0.198), Vector3(0.025, 0.035, 0.018), trim)
	# Cape / coat tails and role-specific front details.
	if hero:
		Poly.box(st, Vector3(0, 1.09, 0.19), Vector3(0.39, 0.54, 0.055), Color("9f3546"))
		Poly.box(st, Vector3(-0.145, 0.77, -0.09), Vector3(0.13, 0.26, 0.23), light_cloth)
		Poly.box(st, Vector3(0.145, 0.77, -0.09), Vector3(0.13, 0.26, 0.23), light_cloth)
		Poly.box(st, Vector3(0, 1.43, -0.18), Vector3(0.11, 0.055, 0.025), trim)
	elif variant == 1:
		# Blacksmith's leather apron and hammer badge.
		Poly.box(st, Vector3(0, 1.05, -0.205), Vector3(0.29, 0.40, 0.035), Color("78513a"))
		Poly.box(st, Vector3(0, 1.18, -0.23), Vector3(0.13, 0.035, 0.018), trim)
		Poly.box(st, Vector3(0, 1.10, -0.24), Vector3(0.035, 0.12, 0.018), trim)
	elif variant == 2:
		# Farmer's green overshirt and straw hat.
		Poly.box(st, Vector3(0, 1.02, -0.205), Vector3(0.29, 0.16, 0.028), Color("b28b4e"))
	elif variant == 3:
		# Merchant scarf and bright brooch.
		Poly.box(st, Vector3(0, 1.38, -0.17), Vector3(0.34, 0.09, 0.045), Color("d7b05b"))
		Poly.box(st, Vector3(0, 1.34, -0.205), Vector3(0.075, 0.075, 0.025), Color("79c7c1"))
	elif variant == 4:
		# Child-sized silhouette gets a bright neck bow.
		Poly.box(st, Vector3(0, 1.39, -0.19), Vector3(0.16, 0.07, 0.03), Color("e58ca9"))
	else:
		# Guard's shoulder plates and insignia.
		for side in [-1.0, 1.0]:
			Poly.box(st, Vector3(side * 0.24, 1.37, 0.015), Vector3(0.12, 0.17, 0.19), Color("a6b1c3"))
		Poly.box(st, Vector3(0, 1.26, -0.205), Vector3(0.12, 0.13, 0.025), Color("bd4549"))

func _build_character(shirt: Color, pants: Color, hair: Color, hero: bool, variant: int) -> void:
	var skin := Color("f0bd9b")
	var eye := Color("5f79a8")
	var boots := Color("44374a")
	var actual_shirt := Color("2863aa") if hero else shirt
	var actual_pants := Color("37394f") if hero else pants
	var actual_hair := Color("c86d39") if hero else hair
	var st := Poly.begin()
	_build_outfit(st, actual_shirt, actual_pants, skin, hero, variant)
	_build_face(st, skin, actual_hair, eye)
	_build_hair(st, actual_hair, variant, hero)
	Poly.node(st, self)
	# Four large, readable pivots: hips, hips, shoulders, shoulders.
	_add_limb(Vector3(-0.135, 0.81, 0), 0.34, 0.34, 0.17, actual_pants.lightened(0.08), actual_pants, skin, boots)
	_add_limb(Vector3(0.135, 0.81, 0), 0.34, 0.34, 0.17, actual_pants.lightened(0.08), actual_pants, skin, boots)
	_add_limb(Vector3(-0.275, 1.34, 0), 0.29, 0.25, 0.145, actual_shirt, actual_shirt.darkened(0.08), skin, boots, true)
	_add_limb(Vector3(0.275, 1.34, 0), 0.29, 0.25, 0.145, actual_shirt, actual_shirt.darkened(0.08), skin, boots, true)
	# Extra shoulder silhouettes and individual role markers.
	var detail := Poly.begin()
	if hero:
		Poly.box(detail, Vector3(-0.27, 1.40, 0.035), Vector3(0.11, 0.18, 0.18), Color("bd4149"))
		Poly.box(detail, Vector3(0.27, 1.40, 0.035), Vector3(0.11, 0.18, 0.18), Color("bd4149"))
		Poly.box(detail, Vector3(0, 1.45, -0.18), Vector3(0.10, 0.055, 0.025), Color("e4b84f"))
	elif variant == 2:
		Poly.frustum(detail, Vector3(0, 1.78, 0.015), 0.27, 0.22, 0.10, 8, Color("c9a45c"))
		Poly.ball(detail, Vector3(0, 1.93, 0.02), 0.09, Color("c9a45c"))
	elif variant == 5:
		Poly.frustum(detail, Vector3(0, 1.77, 0.01), 0.22, 0.17, 0.14, 8, Color("788ba4"))
		Poly.box(detail, Vector3(0, 1.72, -0.16), Vector3(0.35, 0.05, 0.08), Color("a6b1c3"))
	Poly.node(detail, self)
	set_meta("character_style", "Kasumi-inspired stylized anime humanoid")
	set_meta("character_variant", variant)
	set_meta("is_player_hero", hero)
	set_meta("human_height", HUMAN_HEIGHT)
	set_meta("body_proportion", "large expressive eyes, compact stylized face, layered hair and tailored outfit")
	set_meta("appearance_palette", "copper, sapphire, ivory, gold with role-specific colors")

func setup(shirt: Color, pants: Color, hair: Color, hero := false, variant := 0) -> void:
	limbs.clear()
	character_variant = variant
	is_hero = hero
	_build_character(shirt, pants, hair, hero, variant)

func set_riding(enabled: bool, vehicle_kind: String = "") -> void:
	riding = enabled
	ride_kind = vehicle_kind
	phase = 0.0
	if not riding:
		rotation.x = 0.0
		for joint in limbs:
			joint.rotation = Vector3.ZERO

func animate(delta: float, moving: bool) -> void:
	phase += delta * (9.0 if moving else 2.5)
	if limbs.size() != 4:
		return
	if riding:
		var leg_pose := 0.88
		var arm_pose := -0.45
		match ride_kind:
			"motorcycle":
				leg_pose = 0.72
				arm_pose = -1.10
			"helicopter":
				leg_pose = 0.86
				arm_pose = -0.92
			"boat":
				leg_pose = 1.02
				arm_pose = -0.34
		for i in 2:
			limbs[i].rotation.x = lerpf(limbs[i].rotation.x, leg_pose, 0.18)
			limbs[i].rotation.z = lerpf(limbs[i].rotation.z, 0.14 if i == 0 else -0.14, 0.18)
		for i in 2:
			var index := i + 2
			limbs[index].rotation.x = lerpf(limbs[index].rotation.x, arm_pose, 0.18)
			limbs[index].rotation.z = lerpf(limbs[index].rotation.z, 0.0, 0.18)
		rotation.x = lerpf(rotation.x, -0.055 if ride_kind != "boat" else 0.0, 0.12)
		return
	var swing := sin(phase) * 0.62 if moving else 0.0
	limbs[0].rotation.x = lerpf(limbs[0].rotation.x, swing, 0.28)
	limbs[1].rotation.x = lerpf(limbs[1].rotation.x, -swing, 0.28)
	limbs[2].rotation.x = lerpf(limbs[2].rotation.x, -swing * 0.68, 0.28)
	limbs[3].rotation.x = lerpf(limbs[3].rotation.x, swing * 0.68, 0.28)
	limbs[0].rotation.z = lerpf(limbs[0].rotation.z, 0.0, 0.22)
	limbs[1].rotation.z = lerpf(limbs[1].rotation.z, 0.0, 0.22)
	limbs[2].rotation.z = lerpf(limbs[2].rotation.z, 0.0, 0.22)
	limbs[3].rotation.z = lerpf(limbs[3].rotation.z, 0.0, 0.22)
	rotation.x = lerpf(rotation.x, 0.0, 0.2)
