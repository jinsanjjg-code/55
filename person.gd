extends Node3D
# Articulated low-poly character with walking and vehicle-specific seated poses.

const Poly = preload("res://poly.gd")

var limbs: Array[Node3D] = []
var phase := 0.0
var riding := false
var ride_kind := ""

func setup(shirt: Color, pants: Color, hair: Color, hero := false) -> void:
	var skin = Color("e8b48c")
	var st = Poly.begin()
	Poly.frustum(st, Vector3(0, 0.75, 0), 0.27, 0.34, 0.65, 6, shirt)
	Poly.ball(st, Vector3(0, 1.66, 0), 0.26, skin)
	Poly.frustum(st, Vector3(0, 1.78, 0.02), 0.29, 0.08, 0.2, 8, hair)
	for x in [-0.09, 0.09]:
		Poly.box(st, Vector3(x, 1.69, -0.245), Vector3(0.05, 0.06, 0.03), Color("222222"))
	if hero:
		Poly.box(st, Vector3(0, 1.08, 0.33), Vector3(0.52, 0.72, 0.06), Color("b02a30"))
		Poly.box(st, Vector3(0, 1.15, 0.41), Vector3(0.1, 0.95, 0.05), Color("cfd6dd"))
		Poly.box(st, Vector3(0, 1.65, 0.41), Vector3(0.3, 0.06, 0.08), Color("c9a227"))
	Poly.node(st, self)
	# Two legs and two arms; each limb pivots at its upper end.
	for d in [[-0.15, 0.78, 0.22, pants], [0.15, 0.78, 0.22, pants], [-0.4, 1.35, 0.16, shirt], [0.4, 1.35, 0.16, shirt]]:
		var l = Poly.begin()
		Poly.box(l, Vector3(0, -0.34, 0), Vector3(d[2], 0.68, d[2]), d[3])
		Poly.box(l, Vector3(0, -0.72, -0.03), Vector3(d[2], 0.12, d[2] + 0.06), Color("4a3020") if d[1] < 1.0 else skin)
		limbs.append(Poly.node(l, self, Vector3(d[0], d[1], 0)))

func set_riding(enabled: bool, vehicle_kind: String = "") -> void:
	riding = enabled
	ride_kind = vehicle_kind
	phase = 0.0
	if not riding:
		rotation.x = 0.0

func animate(delta: float, moving: bool) -> void:
	phase += delta * (9.0 if moving else 3.0)
	if riding:
		# Legs fold around the seat; arms reach for handlebars or the flight controls.
		var leg_pose = 0.9
		var arm_pose = -0.45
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
		limbs[0].rotation.x = lerpf(limbs[0].rotation.x, leg_pose, 0.18)
		limbs[1].rotation.x = lerpf(limbs[1].rotation.x, leg_pose, 0.18)
		limbs[2].rotation.x = lerpf(limbs[2].rotation.x, arm_pose + sin(phase) * 0.025, 0.18)
		limbs[3].rotation.x = lerpf(limbs[3].rotation.x, arm_pose + sin(phase + 0.4) * 0.025, 0.18)
		limbs[0].rotation.z = lerpf(limbs[0].rotation.z, 0.16, 0.18)
		limbs[1].rotation.z = lerpf(limbs[1].rotation.z, -0.16, 0.18)
		rotation.x = lerpf(rotation.x, -0.06 if ride_kind != "boat" else 0.0, 0.12)
		return
	var swing = sin(phase) * 0.6 if moving else 0.0
	for i in 4:
		var direction = 1.0 if i == 0 or i == 3 else -1.0
		limbs[i].rotation.x = lerpf(limbs[i].rotation.x, swing * direction, 0.3)
		limbs[i].rotation.z = lerpf(limbs[i].rotation.z, 0.0, 0.2)
	rotation.x = lerpf(rotation.x, 0.0, 0.2)
