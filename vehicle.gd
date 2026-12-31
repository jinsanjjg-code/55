extends RigidBody3D
# Procedurally-built steampunk vehicles. All vehicles use the world's rigid-body physics.

const Poly = preload("res://poly.gd")

var kind := "motorcycle"
var world_root: Node
var seat_anchor: Node3D
var rotor: Node3D
var tail_rotor: Node3D
var paddle_wheel: Node3D
var wheel_visuals: Array[Node3D] = []
var steam: CPUParticles3D
var driver_active := false
var drive_input := Vector2.ZERO
var vertical_input := 0.0
var brake_input := 0.0
var visual_time := 0.0
var vehicle_name := "스팀펑크 오토바이"

func configure(vehicle_kind: String, root: Node) -> void:
	kind = vehicle_kind
	world_root = root
	_build_physics()
	_build_visuals()
	add_to_group("world_dynamic")
	add_to_group("world_vehicles")
	set_meta("wind_factor", 0.045)
	match kind:
		"helicopter":
			vehicle_name = "스팀펑크 헬리콥터"
			set_meta("buoyancy_points", [Vector3(-0.55, -0.3, -0.8), Vector3(0.55, -0.3, -0.8), Vector3(-0.55, -0.3, 0.8), Vector3(0.55, -0.3, 0.8)])
			mass = 520.0
			center_of_mass = Vector3(0, -0.12, 0.0)
			linear_damp = 0.65
			angular_damp = 2.2
		"boat":
			vehicle_name = "스팀펑크 보트"
			set_meta("buoyancy_points", [Vector3(-0.85, -0.35, -1.45), Vector3(0.85, -0.35, -1.45), Vector3(-0.85, -0.35, 1.35), Vector3(0.85, -0.35, 1.35)])
			mass = 680.0
			center_of_mass = Vector3(0, -0.28, 0.08)
			linear_damp = 0.8
			angular_damp = 1.8
		_:
			kind = "motorcycle"
			vehicle_name = "스팀펑크 오토바이"
			set_meta("buoyancy_points", [Vector3(0, -0.2, 0)])
			mass = 190.0
			center_of_mass = Vector3(0, -0.24, 0.08)
			linear_damp = 0.12
			angular_damp = 1.8
	can_sleep = false
	continuous_cd = true

func _build_physics() -> void:
	var material = PhysicsMaterial.new()
	material.friction = 1.1 if kind == "motorcycle" else 0.85
	material.rough = true
	material.bounce = 0.0
	physics_material_override = material
	match kind:
		"helicopter":
			_box_collision(Vector3(1.8, 0.9, 3.3), Vector3(0, 0, 0))
		"boat":
			_box_collision(Vector3(2.5, 0.72, 4.2), Vector3(0, -0.18, 0))
		_:
			_box_collision(Vector3(0.62, 0.48, 1.45), Vector3(0, -0.04, 0))
			_sphere_collision(0.39, Vector3(0, -0.28, -1.05))
			_sphere_collision(0.39, Vector3(0, -0.28, 1.02))

func _box_collision(size: Vector3, at: Vector3) -> void:
	var shape = BoxShape3D.new()
	shape.size = size
	var c = CollisionShape3D.new()
	c.shape = shape
	c.position = at
	add_child(c)

func _sphere_collision(radius: float, at: Vector3) -> void:
	var shape = SphereShape3D.new()
	shape.radius = radius
	var c = CollisionShape3D.new()
	c.shape = shape
	c.position = at
	add_child(c)

func _build_visuals() -> void:
	seat_anchor = Node3D.new()
	seat_anchor.name = "RiderSeat"
	add_child(seat_anchor)
	match kind:
		"helicopter":
			_build_helicopter()
		"boat":
			_build_boat()
		_:
			_build_motorcycle()

func _mesh_box(st: SurfaceTool, p: Vector3, size: Vector3, col: Color) -> void:
	Poly.box(st, p, size, col)

func _build_helicopter() -> void:
	var brass = Color("b88942")
	var dark = Color("40332a")
	var steel = Color("59636a")
	var glass = Color("79bdc8")
	var st = Poly.begin()
	Poly.box(st, Vector3(0, 0, 0.05), Vector3(1.55, 0.92, 2.2), brass)
	Poly.ball(st, Vector3(0, 0.05, -0.88), 0.72, glass)
	Poly.box(st, Vector3(0, -0.36, 0.0), Vector3(1.9, 0.22, 1.5), dark)
	Poly.box(st, Vector3(0, 0.52, 0.05), Vector3(0.12, 0.14, 2.6), steel)
	Poly.box(st, Vector3(0, 0.02, 1.78), Vector3(0.34, 0.34, 2.7), brass)
	Poly.box(st, Vector3(0, 0.02, 3.15), Vector3(0.95, 0.12, 0.45), steel)
	for side in [-1.0, 1.0]:
		Poly.box(st, Vector3(side * 0.82, -0.42, 0.1), Vector3(0.12, 0.12, 1.6), dark)
		Poly.box(st, Vector3(side * 0.82, -0.55, -0.1), Vector3(0.12, 0.12, 0.42), brass)
		Poly.box(st, Vector3(side * 0.79, 0.04, 0.38), Vector3(0.08, 0.42, 0.55), glass)
	Poly.box(st, Vector3(0, -0.63, 0.95), Vector3(0.65, 0.08, 0.55), dark)
	Poly.node(st, self)

	rotor = Node3D.new()
	rotor.position.y = 0.78
	add_child(rotor)
	var blades = Poly.begin()
	Poly.box(blades, Vector3(0, 0, 0), Vector3(0.16, 0.07, 7.2), steel)
	Poly.box(blades, Vector3(0, 0.02, 0), Vector3(7.2, 0.06, 0.16), brass)
	Poly.box(blades, Vector3(0, 0.08, 0), Vector3(0.42, 0.18, 0.42), dark)
	Poly.node(blades, rotor)

	tail_rotor = Node3D.new()
	tail_rotor.position = Vector3(0, 0.05, 3.5)
	add_child(tail_rotor)
	var tail = Poly.begin()
	Poly.box(tail, Vector3(0, 0, 0), Vector3(0.08, 1.2, 0.12), brass)
	Poly.box(tail, Vector3(0, 0, 0), Vector3(0.08, 0.12, 1.2), steel)
	Poly.node(tail, tail_rotor)
	seat_anchor.position = Vector3(0, -0.12, 0.18)
	_make_steam(Vector3(0.62, 0.38, 0.55))

func _build_motorcycle() -> void:
	var brass = Color("b88942")
	var dark = Color("342c27")
	var steel = Color("68747a")
	var leather = Color("65452f")
	var st = Poly.begin()
	Poly.box(st, Vector3(0, -0.02, 0), Vector3(0.18, 0.22, 1.65), brass)
	Poly.box(st, Vector3(0, -0.05, 0.05), Vector3(0.72, 0.58, 0.72), steel)
	Poly.ball(st, Vector3(0, 0.36, -0.12), 0.48, brass)
	Poly.box(st, Vector3(0, 0.48, 0.48), Vector3(0.52, 0.16, 0.72), leather)
	Poly.box(st, Vector3(0, 0.08, 0.66), Vector3(0.14, 0.65, 0.12), steel)
	Poly.box(st, Vector3(0, 0.57, -1.03), Vector3(0.12, 0.12, 0.76), steel)
	Poly.box(st, Vector3(0, 0.72, -1.05), Vector3(1.05, 0.08, 0.12), brass)
	Poly.box(st, Vector3(-0.52, 0.68, -1.05), Vector3(0.12, 0.18, 0.12), dark)
	Poly.box(st, Vector3(0.52, 0.68, -1.05), Vector3(0.12, 0.18, 0.12), dark)
	for side in [-1.0, 1.0]:
		Poly.box(st, Vector3(side * 0.4, -0.28, -0.05), Vector3(0.14, 0.12, 0.72), steel)
		Poly.box(st, Vector3(side * 0.42, 0.05, 0.58), Vector3(0.10, 0.12, 0.9), brass)
	Poly.box(st, Vector3(0.0, -0.23, 0.88), Vector3(0.12, 0.12, 0.55), dark)
	Poly.box(st, Vector3(0.0, -0.23, 1.18), Vector3(0.24, 0.18, 0.15), brass)
	Poly.node(st, self)
	_add_wheel(Vector3(0, -0.28, -1.05), 0.39)
	_add_wheel(Vector3(0, -0.28, 1.02), 0.39)
	seat_anchor.position = Vector3(0, 0.18, 0.24)
	_make_steam(Vector3(0.35, 0.25, 0.65))

func _add_wheel(at: Vector3, radius: float) -> void:
	var pivot = Node3D.new()
	pivot.position = at
	add_child(pivot)
	var st = Poly.begin()
	Poly.frustum(st, Vector3(0, -0.09, 0), radius, radius, 0.18, 16, Color("252b30"))
	Poly.frustum(st, Vector3(0, -0.095, 0), radius * 0.38, radius * 0.38, 0.19, 12, Color("b88942"))
	var wheel_mesh = Poly.node(st, pivot)
	wheel_mesh.rotation.z = PI / 2.0
	wheel_visuals.append(pivot)

func _build_boat() -> void:
	var brass = Color("bd914b")
	var hull = Color("49372b")
	var wood = Color("704c32")
	var glass = Color("83bdc5")
	var st = Poly.begin()
	Poly.box(st, Vector3(0, -0.22, 0), Vector3(2.2, 0.38, 3.7), hull)
	Poly.box(st, Vector3(0, -0.02, 0.15), Vector3(2.55, 0.18, 3.1), wood)
	for side in [-1.0, 1.0]:
		Poly.box(st, Vector3(side * 1.05, 0.22, 0.12), Vector3(0.16, 0.55, 3.3), brass)
		Poly.box(st, Vector3(side * 0.72, 0.2, -1.1), Vector3(0.48, 0.45, 0.52), glass)
	Poly.box(st, Vector3(0, 0.38, -0.65), Vector3(1.4, 0.16, 1.05), brass)
	Poly.box(st, Vector3(0, 0.62, -0.72), Vector3(0.34, 0.55, 0.34), darken(brass, 0.35))
	Poly.frustum(st, Vector3(0, 0.78, -0.72), 0.18, 0.18, 0.8, 10, Color("40352d"))
	Poly.box(st, Vector3(0, 1.22, -0.72), Vector3(0.4, 0.10, 0.4), Color("555c61"))
	Poly.box(st, Vector3(0, 0.12, 1.48), Vector3(1.25, 0.48, 0.38), brass)
	Poly.box(st, Vector3(0, 0.58, 1.55), Vector3(1.0, 0.10, 0.15), wood)
	Poly.node(st, self)
	paddle_wheel = Node3D.new()
	paddle_wheel.position = Vector3(0, -0.17, 1.75)
	add_child(paddle_wheel)
	var paddle = Poly.begin()
	Poly.frustum(paddle, Vector3(0, -0.12, 0), 0.55, 0.55, 0.24, 12, darken(brass, 0.25))
	for i in 8:
		var angle = TAU * float(i) / 8.0
		Poly.box(paddle, Vector3(cos(angle) * 0.62, 0, sin(angle) * 0.62), Vector3(0.18, 0.12, 0.42), wood)
	var paddle_mesh = Poly.node(paddle, paddle_wheel)
	paddle_mesh.rotation.z = PI / 2.0
	seat_anchor.position = Vector3(0, 0.14, -0.1)
	_make_steam(Vector3(0.2, 1.05, -0.72))

func darken(col: Color, amount: float) -> Color:
	return col.darkened(amount)

func _make_steam(at: Vector3) -> void:
	steam = CPUParticles3D.new()
	steam.position = at
	steam.amount = 14
	steam.lifetime = 0.9
	steam.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	steam.emission_sphere_radius = 0.08
	steam.direction = Vector3(0.0, 1.0, 0.0)
	steam.spread = 18.0
	steam.initial_velocity_min = 0.25
	steam.initial_velocity_max = 0.7
	steam.gravity = Vector3(0, 0.18, 0)
	steam.scale_amount_min = 0.05
	steam.scale_amount_max = 0.16
	steam.emitting = true
	var puff = SphereMesh.new()
	puff.radius = 0.09
	puff.height = 0.18
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.78, 0.82, 0.84, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff.material = mat
	steam.mesh = puff
	add_child(steam)

func set_driver_input(movement: Vector2, vertical: float = 0.0, brake: float = 0.0) -> void:
	driver_active = true
	drive_input = movement.limit_length(1.0)
	vertical_input = clampf(vertical, -1.0, 1.0)
	brake_input = clampf(brake, 0.0, 1.0)

func clear_driver() -> void:
	driver_active = false
	drive_input = Vector2.ZERO
	vertical_input = 0.0
	brake_input = 0.0

func reset_motion() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sleeping = false

func get_speed_kmh() -> float:
	var velocity = linear_velocity
	if kind == "helicopter":
		return velocity.length() * 3.6
	return Vector2(velocity.x, velocity.z).length() * 3.6

func _physics_process(delta: float) -> void:
	visual_time += delta
	if rotor != null:
		rotor.rotation.y = fposmod(rotor.rotation.y + delta * (34.0 if driver_active else 10.0), TAU)
	if tail_rotor != null:
		tail_rotor.rotation.z += delta * 42.0
	if paddle_wheel != null:
		paddle_wheel.rotation.x += delta * (linear_velocity.length() * 1.5 + (8.0 if driver_active else 1.5))
	if not wheel_visuals.is_empty():
		var spin = linear_velocity.dot(-global_basis.z) * delta / 0.39
		for wheel in wheel_visuals:
			wheel.rotation.x -= spin
	if not driver_active:
		return
	match kind:
		"helicopter":
			_drive_helicopter()
		"boat":
			_drive_boat()
		_:
			_drive_motorcycle()

func _drive_helicopter() -> void:
	# Rotor thrust counteracts gravity; pilot input changes lift and forward thrust.
	var vertical_speed = linear_velocity.y
	var lift_accel = 9.8 - vertical_speed * 2.2 + vertical_input * 17.0
	apply_central_force(Vector3.UP * mass * clampf(lift_accel, 0.0, 27.0))
	apply_central_force(-global_basis.z * drive_input.y * mass * 7.0)
	apply_central_force(global_basis.x * drive_input.x * mass * 3.5)
	apply_torque(Vector3.UP * drive_input.x * mass * 2.4)
	apply_torque(global_basis.x * -drive_input.y * mass * 1.8)
	var level_axis = global_basis.y.cross(Vector3.UP)
	apply_torque(level_axis * mass * 4.0)
	apply_torque(-angular_velocity * mass * 0.35)

func _drive_motorcycle() -> void:
	var forward = -global_basis.z
	var right = global_basis.x
	var speed = Vector2(linear_velocity.x, linear_velocity.z).length()
	apply_central_force(forward * drive_input.y * mass * 8.5)
	apply_torque(Vector3.UP * drive_input.x * mass * (1.0 + minf(speed, 12.0) * 0.22))
	var lateral_speed = linear_velocity.dot(right)
	apply_central_force(-right * lateral_speed * mass * 2.8)
	var level_axis = global_basis.y.cross(Vector3.UP)
	apply_torque(level_axis * mass * 7.0)
	apply_torque(-angular_velocity * mass * 0.45)
	if brake_input > 0.0:
		apply_central_force(-linear_velocity * mass * brake_input * 2.8)

func _drive_boat() -> void:
	var level = -INF
	if world_root != null and world_root.has_method("water_surface_at"):
		level = world_root.water_surface_at(global_position)
	if level <= -1.0e20:
		# Boats do not propel themselves across dry land.
		return
	var forward = -global_basis.z
	var right = global_basis.x
	apply_central_force(forward * drive_input.y * mass * 5.5)
	apply_torque(Vector3.UP * drive_input.x * mass * 1.8)
	var lateral_speed = linear_velocity.dot(right)
	apply_central_force(-right * lateral_speed * mass * 1.4)
	var level_axis = global_basis.y.cross(Vector3.UP)
	apply_torque(level_axis * mass * 2.2)
	apply_torque(-angular_velocity * mass * 0.3)
	if brake_input > 0.0:
		apply_central_force(-linear_velocity * mass * brake_input * 1.7)
