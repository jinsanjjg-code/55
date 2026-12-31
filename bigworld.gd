extends "res://game.gd"
# 초대형 월드: 청크 스트리밍, 바다/산맥/강/연못/숲/꽃밭/초원, 동굴, 물리

const CHUNK := 64
const WorldPhysicsScript = preload("res://world_physics.gd")
const VIEW := 4
const SEA_Y := -0.6
# 도시/마을/던전 기반: 여기에 항목을 추가하면 땅이 평탄해지고 표지석이 생긴다
const SITES = [
	{"type": "village", "name": "시작 마을", "pos": Vector2(0, 0), "radius": 0.0},
	{"type": "city", "name": "스팀폴 왕도", "pos": Vector2(420, 260), "radius": 96.0},
	{"type": "village", "name": "브라스하버 항구 마을", "pos": Vector2(-900, 700), "radius": 58.0},
	{"type": "cave", "name": "속삭임 동굴", "pos": Vector2(-90, -110), "radius": 14.0},
	{"type": "dungeon", "name": "잊힌 던전", "pos": Vector2(230, -380), "radius": 20.0}]

var hills := _noise(11, 0.008)
var ridge := _noise(23, 0.004)
var mask := _noise(37, 0.0016)
var flow := _noise(41, 0.0025)
var pond := _noise(53, 0.012)
var biome := _noise(67, 0.006)
var chunks := {}
var under: Node3D
var back := Vector3.ZERO
var sea: MeshInstance3D
var place: Label
var site_index := 0
var physics_manager: Node
var generated_settlements: Dictionary = {}
var harbor_water: MeshInstance3D

func _noise(s: int, f: float) -> FastNoiseLite:
	var n = FastNoiseLite.new()
	n.seed = s
	n.frequency = f
	return n

func height(x: float, z: float) -> float:
	var base = super.height(x, z)
	var r = Vector2(x, z).length()
	if r < 42.0:
		return base
	var h = 2.0 + hills.get_noise_2d(x, z) * 8.0
	var m = smoothstep(0.05, 0.4, mask.get_noise_2d(x, z))
	h += pow(1.0 - absf(ridge.get_noise_2d(x, z)), 3.0) * 75.0 * m
	h = lerpf(h, -2.5, smoothstep(0.5, 0.68, pond.get_noise_2d(x, z)) * (1.0 - m))
	h = lerpf(-2.0, h, smoothstep(0.015, 0.07, absf(flow.get_noise_2d(x, z))))
	h = lerpf(h, -14.0, smoothstep(1300.0, 1650.0, r))
	for s in SITES:
		if s.radius > 0.0:
			h = lerpf(2.0, h, smoothstep(s.radius, s.radius * 1.8, Vector2(x, z).distance_to(s.pos)))
	h = lerpf(base, h, smoothstep(42.0, 110.0, r))
	# A shallow natural harbor basin is carved into the coastal settlement terrain.
	var harbor_distance = Vector2(x, z).distance_to(Vector2(-918.0, 700.0))
	h = lerpf(h, -1.55, 1.0 - smoothstep(12.0, 19.0, harbor_distance))
	return lerpf(-1.6, h, smoothstep(2.0, 5.0 + maxf(h, 0.0), absf(x - river_x(z))))

func _terrain() -> void:
	pass

func _river() -> void:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 1650:
		for j in 4:
			for o in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var u = (j + o.x) / 4.0
				var z = -1650.0 + (i + o.y) * 2.0
				st.set_uv(Vector2(u, z))
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(river_x(z) + (u - 0.5) * 8.0, WATER_Y, z))
	water_mat = ShaderMaterial.new()
	water_mat.shader = load("res://water.gdshader")
	var m = MeshInstance3D.new()
	m.mesh = st.commit()
	m.material_override = water_mat
	add_child(m)

func _ready() -> void:
	super._ready()
	physics_manager = WorldPhysicsScript.new()
	physics_manager.setup(self)
	add_child(physics_manager)
	var plane = PlaneMesh.new()
	plane.size = Vector2(1200, 1200)
	plane.subdivide_width = 150
	plane.subdivide_depth = 150
	sea = MeshInstance3D.new()
	sea.mesh = plane
	sea.material_override = water_mat
	sea.position.y = SEA_Y
	add_child(sea)
	for s in SITES:
		_marker(s)
	for x in range(-1, 2):
		for z in range(-1, 2):
			_chunk(Vector2i(x, z))
	_stream_settlements()
	var layer = CanvasLayer.new()
	add_child(layer)
	place = Label.new()
	place.add_theme_font_override("font", _font())
	place.add_theme_constant_override("outline_size", 6)
	place.add_theme_color_override("font_outline_color", Color.BLACK)
	place.position = Vector2(340, 44)
	layer.add_child(place)
	if DisplayServer.get_name() == "headless":
		_cave(1)
		under.queue_free()
		under = null

func _marker(s: Dictionary) -> void:
	if s.pos == Vector2.ZERO and s.type != "village":
		return
	if s.type == "village" or s.type == "city":
		var sign_offset = -43.0 if s.pos == Vector2.ZERO else 43.0
		if s.type == "city":
			sign_offset = 77.0
		var sign_pos = s.pos + Vector2(0, sign_offset)
		var p = Vector3(sign_pos.x, height(sign_pos.x, sign_pos.y), sign_pos.y)
		var sign_mesh = Poly.begin()
		Poly.box(sign_mesh, Vector3(-2.0, 1.7, 0), Vector3(0.22, 3.4, 0.22), Color("59402b"))
		Poly.box(sign_mesh, Vector3(2.0, 1.7, 0), Vector3(0.22, 3.4, 0.22), Color("59402b"))
		Poly.box(sign_mesh, Vector3(0, 2.65, 0), Vector3(4.7, 1.05, 0.28), Color("91683e"))
		Poly.box(sign_mesh, Vector3(0, 2.68, 0.18), Vector3(4.1, 0.1, 0.04), Color("d4ad67"))
		Poly.node(sign_mesh, self, p)
		var sign_label = Label3D.new()
		sign_label.text = s.name
		sign_label.font = _font()
		sign_label.font_size = 54
		sign_label.position = p + Vector3(0, 2.45, 0.35)
		sign_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sign_label.outline_size = 8
		add_child(sign_label)
		return
	var p = Vector3(s.pos.x, height(s.pos.x, s.pos.y), s.pos.y)
	var st = Poly.begin()
	var rock = Color("77736c")
	for x in [-2.2, 2.2]:
		Poly.box(st, Vector3(x, 1.8, 0), Vector3(1.2, 3.6, 1.6), rock)
	Poly.box(st, Vector3(0, 4.1, 0), Vector3(6.0, 1.2, 1.8), rock.darkened(0.15))
	Poly.box(st, Vector3(0, 1.75, -0.3), Vector3(3.2, 3.5, 0.2), Color("101018"))
	Poly.node(st, self, p)
	var tag = Label3D.new()
	tag.text = s.name
	tag.font = _font()
	tag.font_size = 96
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = p + Vector3(0, 6, 0)
	add_child(tag)

func _ground_color(c: Vector3, steep: float) -> Color:
	if Vector2(c.x, c.z).length() < 6.0 or (absf(c.x) < 1.6 and c.z > 0.0 and c.z < 40.0):
		return Color("b7a27c")
	if c.y < 0.0 and absf(c.x) > 6.0:
		return Color("cdbb86")
	if c.y > 40.0:
		return Color("eef2f5")
	if steep < 0.75 or c.y > 24.0:
		return Color("85817a")
	var b = biome.get_noise_2d(c.x, c.z)
	if b > 0.15:
		return Color("3f7d3a")
	if b < -0.25:
		return Color("86b552")
	return Color("6aa84f")

func _chunk(key: Vector2i) -> void:
	if chunks.has(key):
		return
	var root = Node3D.new()
	add_child(root)
	chunks[key] = root
	var o = Vector2(key) * CHUNK - Vector2(32, 32)
	var lod_distance = maxi(absi(key.x), absi(key.y))
	# High detail near the player, then progressively cheaper terrain LODs.
	var step = 1 if lod_distance <= 1 else (2 if lod_distance <= 2 else 4)
	var n = CHUNK / step
	var v = []
	for ix in n + 1:
		for iz in n + 1:
			var x = o.x + ix * step
			var z = o.y + iz * step
			v.append(Vector3(x, height(x, z), z))
	# Shared grid normals smooth the ground while retaining deterministic biome colors.
	var normals: Array[Vector3] = []
	for vertex in v:
		var normal = Vector3(
			height(vertex.x - 0.5, vertex.z) - height(vertex.x + 0.5, vertex.z),
			1.0,
			height(vertex.x, vertex.z - 0.5) - height(vertex.x, vertex.z + 0.5)
		).normalized()
		normals.append(normal)
	var st = Poly.begin()
	for ix in n:
		for iz in n:
			var a = ix * (n + 1) + iz
			var b = (ix + 1) * (n + 1) + iz
			var c = (ix + 1) * (n + 1) + iz + 1
			var d = ix * (n + 1) + iz + 1
			for indices in [[a, b, c], [a, c, d]]:
				var mid: Vector3 = (v[indices[0]] + v[indices[1]] + v[indices[2]]) / 3.0
				var average_normal = (normals[indices[0]] + normals[indices[1]] + normals[indices[2]]) / 3.0
				var col = _ground_color(mid, absf(average_normal.y)).darkened(fposmod(mid.x * 0.37 + mid.z * 0.73, 1.0) * 0.1)
				for vertex_index in indices:
					st.set_color(col)
					st.set_normal(normals[vertex_index])
					st.add_vertex(v[vertex_index])
	var ground = Poly.node(st, root)
	var body = StaticBody3D.new()
	var ground_material = PhysicsMaterial.new()
	ground_material.friction = 1.0
	ground_material.rough = true
	ground_material.bounce = 0.0
	body.physics_material_override = ground_material
	root.add_child(body)
	_shape(body, ground.mesh.create_trimesh_shape(), Vector3.ZERO)
	_decorate(root, body, key, o)

func _shape(body: Node, shape: Shape3D, pos: Vector3) -> void:
	var c = CollisionShape3D.new()
	c.shape = shape
	c.position = pos
	body.add_child(c)

func _decorate(root: Node3D, body: StaticBody3D, key: Vector2i, o: Vector2) -> void:
	var r = RandomNumberGenerator.new()
	r.seed = hash(key)
	var st = Poly.begin()
	Poly.box(st, Vector3(0, -500, 0), Vector3.ONE * 0.1, Color.BLACK)
	var trunk = CylinderShape3D.new()
	trunk.radius = 0.4
	trunk.height = 3.0
	for i in 90:
		var p = Vector3(o.x + r.randf() * CHUNK, 0, o.y + r.randf() * CHUNK)
		if Vector2(p.x, p.z).length() < 45.0 or absf(p.x - river_x(p.z)) < 6.0:
			continue
		if SITES.any(func(s): return Vector2(p.x, p.z).distance_to(s.pos) < s.radius):
			continue
		p.y = height(p.x, p.z)
		if p.y < 0.2 or p.y > 38.0:
			continue
		var b = biome.get_noise_2d(p.x, p.z)
		if p.y > 20.0:
			if i % 6 == 0:
				Poly.ball(st, p, r.randf_range(0.6, 2.0), Color("77746e"))
		elif b > 0.15 or i % 18 == 0:
			var k = r.randf_range(0.8, 1.6)
			Poly.frustum(st, p, 0.3 * k, 0.2 * k, 1.5 * k, 12, Color("6e4a2b"))
			for j in 2:
				Poly.frustum(st, p + Vector3(0, (1.2 + j) * k, 0), (1.6 - j * 0.5) * k, 0.0, 1.8 * k, 12, Color("2f7a3d").lightened(j * 0.08))
			_shape(body, trunk, p + Vector3(0, 1.5, 0))
		else:
			for j in (6 if b < -0.25 else 1):
				var q = p + Vector3(r.randf_range(-2, 2), 0, r.randf_range(-2, 2))
				q.y = height(q.x, q.z)
				Poly.frustum(st, q, 0.08, 0.0, 0.45, 8, Color("4f9140"))
				if b < -0.25:
					Poly.box(st, q + Vector3(0, 0.45, 0), Vector3.ONE * 0.16, Color.from_hsv(r.randf(), 0.65, 1.0))
	Poly.node(st, root)
	# A real 3D Valley shelter is streamed with this one forest chunk only.
	if key == Vector2i(-3, 2):
		var camp_path = "res://assets/environment/leanto_camp.glb"
		if ResourceLoader.exists(camp_path):
			var camp_scene := load(camp_path) as PackedScene
			if camp_scene != null:
				var camp := camp_scene.instantiate() as Node3D
				if camp != null:
					camp.name = "Leanto_Camp"
					var camp_x = o.x + CHUNK * 0.5
					var camp_z = o.y + CHUNK * 0.5
					var camp_ground = height(camp_x, camp_z)
					camp.position = Vector3(camp_x, camp_ground, camp_z) - root.position
					camp.scale = Vector3.ONE * 0.72
					root.add_child(camp)
					var camp_label := Label3D.new()
					camp_label.name = "CampLabel"
					camp_label.text = "숲속 야영지"
					camp_label.font = _font()
					camp_label.font_size = 46
					camp_label.position = camp.position + Vector3(0, 4.7, 0)
					camp_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
					camp_label.outline_size = 8
					root.add_child(camp_label)
	# 밀고 굴릴 수 있는 물리 물체: 상자와 바위
	for i in 3:
		var p = Vector3(o.x + r.randf() * CHUNK, 0, o.y + r.randf() * CHUNK)
		if i == 0 and key == Vector2i.ZERO:
			p = Vector3(4, 0, 9)
		elif Vector2(p.x, p.z).length() < 24.0:
			continue
		p.y = maxf(height(p.x, p.z), SEA_Y) + 1.0
		var rb = RigidBody3D.new()
		rb.mass = 8.0
		rb.position = p
		rb.sleeping = true
		rb.add_to_group("float")
		rb.add_to_group("world_dynamic")
		rb.set_meta("buoyancy_points", [Vector3.ZERO])
		rb.set_meta("wind_factor", 0.025)
		var object_material = PhysicsMaterial.new()
		object_material.friction = 0.9
		object_material.bounce = 0.05
		rb.physics_material_override = object_material
		root.add_child(rb)
		var m = Poly.begin()
		if i == 2:
			Poly.ball(m, Vector3.ZERO, 0.8, Color("6f6c66"))
			var s = SphereShape3D.new()
			s.radius = 0.75
			_shape(rb, s, Vector3.ZERO)
		else:
			Poly.box(m, Vector3.ZERO, Vector3.ONE, Color("a57b45"))
			_shape(rb, BoxShape3D.new(), Vector3.ZERO)
		Poly.node(m, rb)


# --- Settlements: generated once when the player approaches a town site. ---

func _stream_settlements() -> void:
	if under != null:
		return
	var player_xz = Vector2(player.global_position.x, player.global_position.z)
	for index in SITES.size():
		var site: Dictionary = SITES[index]
		var kind = str(site.get("type", ""))
		if kind != "village" and kind != "city":
			continue
		if generated_settlements.has(index):
			continue
		if player_xz.distance_to(site.pos) <= 215.0:
			_generate_settlement(site, index)

func _generate_settlement(site: Dictionary, site_index_value: int) -> void:
	var kind = str(site.type)
	var root = Node3D.new()
	root.name = "Settlement_" + str(site.name).replace(" ", "_")
	root.position = Vector3(site.pos.x, 0.0, site.pos.y)
	add_child(root)
	generated_settlements[site_index_value] = root
	match kind:
		"city":
			_build_royal_city(root, site.pos)
		_:
			if site_index_value == 2:
				_build_harbor_village(root, site.pos)
			else:
				_build_start_village(root, site.pos)

func _settlement_static_box(root: Node3D, local_pos: Vector2, ground_y: float, size: Vector3, color: Color, yaw := 0.0) -> void:
	var st = Poly.begin()
	Poly.box(st, Vector3(0, size.y * 0.5, 0), size, color)
	var mesh = Poly.node(st, root, Vector3(local_pos.x, ground_y, local_pos.y))
	mesh.rotation.y = yaw
	var body = StaticBody3D.new()
	var physics = PhysicsMaterial.new()
	physics.friction = 0.95
	physics.rough = true
	body.physics_material_override = physics
	body.position = Vector3(local_pos.x, ground_y, local_pos.y)
	body.rotation.y = yaw
	root.add_child(body)
	var shape = BoxShape3D.new()
	shape.size = size
	_shape(body, shape, Vector3(0, size.y * 0.5, 0))

func _settlement_building(root: Node3D, local_pos: Vector2, footprint: Vector2, wall_color: Color, roof_color: Color, style := "house", sign_text := "") -> void:
	var world_x = root.position.x + local_pos.x
	var world_z = root.position.z + local_pos.y
	var gy = height(world_x, world_z)
	var w = footprint.x
	var d = footprint.y
	var wood = Color("59402b")
	var trim = Color("c49a56")
	var st = Poly.begin()
	Poly.box(st, Vector3(0, 0.12, 0), Vector3(w + 0.55, 0.24, d + 0.55), Color("77716a"))
	Poly.box(st, Vector3(0, 1.35, 0), Vector3(w, 2.5, d), wall_color)
	# Two pitched roof planes and triangular gables.
	var lf = Vector3(-w * 0.56, 2.6, d * 0.56)
	var rf = Vector3(w * 0.56, 2.6, d * 0.56)
	var lb = Vector3(-w * 0.56, 2.6, -d * 0.56)
	var rb = Vector3(w * 0.56, 2.6, -d * 0.56)
	var peak_f = Vector3(0, 3.8, d * 0.56)
	var peak_b = Vector3(0, 3.8, -d * 0.56)
	Poly.quad(st, lf, peak_f, peak_b, lb, roof_color, Vector3(0, 2.0, 0))
	Poly.quad(st, peak_f, rf, rb, peak_b, roof_color.darkened(0.08), Vector3(0, 2.0, 0))
	Poly.tri(st, lf, peak_f, lb, wall_color.darkened(0.08), Vector3(0, 2.0, 0))
	Poly.tri(st, peak_f, rf, rb, wall_color.darkened(0.08), Vector3(0, 2.0, 0))
	# Front door, windows, shutters and decorative timber frame.
	Poly.box(st, Vector3(0, 0.88, d * 0.5 + 0.025), Vector3(0.92, 1.72, 0.08), wood)
	Poly.box(st, Vector3(0.27, 0.92, d * 0.5 + 0.08), Vector3(0.08, 0.1, 0.06), trim)
	for side in [-1.0, 1.0]:
		Poly.box(st, Vector3(side * w * 0.31, 1.65, d * 0.5 + 0.04), Vector3(0.82, 0.8, 0.08), Color("7fb8c7"))
		Poly.box(st, Vector3(side * w * 0.31, 1.65, d * 0.5 + 0.09), Vector3(0.09, 0.9, 0.07), wood)
		Poly.box(st, Vector3(side * w * 0.31, 1.65, d * 0.5 + 0.09), Vector3(0.9, 0.09, 0.07), wood)
		Poly.box(st, Vector3(side * w * 0.5, 1.35, d * 0.5 + 0.02), Vector3(0.12, 2.5, 0.12), trim)
	if style == "shop" or style == "inn" or style == "workshop":
		Poly.box(st, Vector3(0, 2.45, d * 0.5 + 0.55), Vector3(w * 0.88, 0.32, 1.0), Color("a94332"))
		Poly.box(st, Vector3(0, 2.82, d * 0.5 + 0.55), Vector3(w * 0.88, 0.08, 1.0), trim)
		Poly.box(st, Vector3(0, 2.95, d * 0.5 + 0.1), Vector3(w * 0.72, 0.42, 0.1), wood)
	elif style == "mansion":
		Poly.box(st, Vector3(0, 2.65, 0), Vector3(w + 0.7, 0.22, d + 0.7), trim)
		Poly.box(st, Vector3(0, 3.25, 0), Vector3(w * 0.78, 0.18, d * 0.78), roof_color.darkened(0.12))
	elif style == "castle":
		Poly.box(st, Vector3(0, 2.78, 0), Vector3(w + 1.0, 0.35, d + 1.0), trim)
	if style != "house":
		for x in range(-2, 3):
			Poly.box(st, Vector3(float(x) * w * 0.18, 2.95, d * 0.52), Vector3(0.32, 0.22, 0.3), trim)
	Poly.node(st, root, Vector3(local_pos.x, gy, local_pos.y))
	var body = StaticBody3D.new()
	var physics = PhysicsMaterial.new()
	physics.friction = 0.9
	body.physics_material_override = physics
	body.position = Vector3(local_pos.x, gy, local_pos.y)
	root.add_child(body)
	var collision = BoxShape3D.new()
	collision.size = Vector3(w, 2.7, d)
	_shape(body, collision, Vector3(0, 1.35, 0))
	if sign_text != "":
		var tag = Label3D.new()
		tag.text = sign_text
		tag.font = _font()
		tag.font_size = 42
		tag.position = Vector3(local_pos.x, gy + 3.4, local_pos.y + d * 0.5 + 0.8)
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.outline_size = 8
		root.add_child(tag)

func _settlement_stall(root: Node3D, local_pos: Vector2, label: String, canopy: Color) -> void:
	var gy = height(root.position.x + local_pos.x, root.position.z + local_pos.y)
	var st = Poly.begin()
	Poly.box(st, Vector3(0, 0.78, 0), Vector3(4.2, 0.18, 2.6), Color("805834"))
	for x in [-1.8, 1.8]:
		for z in [-1.0, 1.0]:
			Poly.box(st, Vector3(x, 1.45, z), Vector3(0.14, 1.45, 0.14), Color("59402b"))
	Poly.box(st, Vector3(0, 2.25, 0), Vector3(4.6, 0.18, 3.0), canopy)
	Poly.box(st, Vector3(0, 0.98, 0.15), Vector3(2.7, 0.34, 0.9), Color("b18a52"))
	Poly.node(st, root, Vector3(local_pos.x, gy, local_pos.y))
	var body = StaticBody3D.new()
	body.position = Vector3(local_pos.x, gy, local_pos.y)
	root.add_child(body)
	var shape = BoxShape3D.new()
	shape.size = Vector3(4.2, 0.8, 2.6)
	_shape(body, shape, Vector3(0, 0.4, 0))
	var tag = Label3D.new()
	tag.text = label
	tag.font = _font()
	tag.font_size = 34
	tag.position = Vector3(local_pos.x, gy + 2.65, local_pos.y + 1.7)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.outline_size = 7
	root.add_child(tag)

func _settlement_tower(root: Node3D, local_pos: Vector2, radius: float, height_value: float, stone: Color, roof: Color) -> void:
	var gy = height(root.position.x + local_pos.x, root.position.z + local_pos.y)
	var st = Poly.begin()
	Poly.frustum(st, Vector3(0, 0, 0), radius, radius * 0.92, height_value, 10, stone)
	Poly.frustum(st, Vector3(0, height_value, 0), radius * 1.12, 0.0, height_value * 0.28, 10, roof)
	Poly.box(st, Vector3(0, height_value * 0.55, 0), Vector3(radius * 2.25, 0.22, radius * 2.25), stone.lightened(0.1))
	Poly.node(st, root, Vector3(local_pos.x, gy, local_pos.y))
	var body = StaticBody3D.new()
	body.position = Vector3(local_pos.x, gy, local_pos.y)
	root.add_child(body)
	var shape = CylinderShape3D.new()
	shape.radius = radius * 0.95
	shape.height = height_value
	_shape(body, shape, Vector3(0, height_value * 0.5, 0))

func _settlement_npc(root: Node3D, site_pos: Vector2, local_pos: Vector2, npc_name: String, line: String, shirt: Color, extras: Dictionary = {}) -> void:
	var world_x = site_pos.x + local_pos.x
	var world_z = site_pos.y + local_pos.y
	var body = CharacterBody3D.new()
	body.position = Vector3(local_pos.x, height(world_x, world_z) + 0.05, local_pos.y)
	body.floor_snap_length = 0.55
	body.floor_max_angle = deg_to_rad(52.0)
	body.floor_stop_on_slope = false
	body.safe_margin = 0.025
	var collision = CollisionShape3D.new()
	var capsule = CapsuleShape3D.new()
	capsule.radius = 0.29
	capsule.height = 1.82
	collision.shape = capsule
	collision.position.y = 0.91
	body.add_child(collision)
	root.add_child(body)
	var model = Person.new()
	body.add_child(model)
	var imported_female_npcs = [
		"촌장 미라",
		"여관 주인 하나",
		"잡화상 은비",
		"약초꾼 지나",
		"여관 주인 마레",
		"귀족 영애 엘리",
		"항구 촌장 에다"
	]
	var wants_imported_model = npc_name in imported_female_npcs
	model.setup(shirt, Color("403b36"), Color("6e4a2b"), false, "modele_ze" if wants_imported_model else "")
	var uses_static_import = str(model.get_meta("external_asset", "")) == "MODELO_ZE"
	var tag = Label3D.new()
	tag.text = npc_name
	tag.font = _font()
	tag.font_size = 44
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position.y = 2.12
	tag.outline_size = 9
	model.add_child(tag)
	var record = {
		"node": body,
		"model": model,
		"name": npc_name,
		"line": line,
		"home": body.global_position,
		"target": body.global_position,
		"wait": rng.randf_range(2.0, 7.0),
		"static_visual": uses_static_import,
		"visual_asset": str(model.get_meta("external_asset", "procedural"))
	}
	for key in extras.keys():
		record[key] = extras[key]
	npcs.append(record)

func _settlement_quest_item(root: Node3D, local_pos: Vector2, quest_id: String, item_name: String, color: Color, shape_kind := "herb") -> void:
	var pickup_id = "%s:%s:%.1f:%.1f" % [root.name, quest_id, local_pos.x, local_pos.y]
	if collected_pickups.has(pickup_id):
		return
	var world_x = root.position.x + local_pos.x
	var world_z = root.position.z + local_pos.y
	var gy = height(world_x, world_z)
	var pickup = Node3D.new()
	pickup.name = "QuestPickup_" + quest_id + "_" + str(quest_items.size())
	pickup.position = Vector3(local_pos.x, gy + 0.12, local_pos.y)
	root.add_child(pickup)
	var st = Poly.begin()
	if shape_kind == "gear":
		Poly.frustum(st, Vector3(0, 0.12, 0), 0.38, 0.38, 0.16, 12, Color("b88942"))
		Poly.box(st, Vector3(0, 0.22, 0), Vector3(0.13, 0.08, 0.13), Color("504b45"))
		for i in 4:
			var a = TAU * float(i) / 4.0
			Poly.box(st, Vector3(cos(a) * 0.4, 0.19, sin(a) * 0.4), Vector3(0.13, 0.1, 0.13), Color("d6ad5b"))
	elif shape_kind == "crate":
		Poly.box(st, Vector3(0, 0.28, 0), Vector3(0.62, 0.55, 0.62), Color("986b3f"))
		Poly.box(st, Vector3(0, 0.28, 0.32), Vector3(0.08, 0.58, 0.04), Color("d5b16e"))
	else:
		Poly.frustum(st, Vector3(0, 0.12, 0), 0.22, 0.0, 0.85, 5, color.darkened(0.15))
		Poly.ball(st, Vector3(0.18, 0.42, 0), 0.24, color)
		Poly.ball(st, Vector3(-0.16, 0.62, 0.04), 0.22, color.lightened(0.15))
	Poly.node(st, pickup)
	var label = Label3D.new()
	label.text = item_name
	label.font = _font()
	label.font_size = 34
	label.position.y = 1.25
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.outline_size = 8
	pickup.add_child(label)
	quest_items.append({"node": pickup, "quest_id": quest_id, "item_name": item_name, "pickup_id": pickup_id})

func _build_start_village(root: Node3D, site_pos: Vector2) -> void:
	var plaster = Color("e7d8b8")
	var red_roof = Color("a94935")
	_settlement_building(root, Vector2(-25, -24), Vector2(9, 7), Color("d6bd91"), Color("783d2d"), "inn", "여관")
	_settlement_building(root, Vector2(-27, 1), Vector2(9, 8), Color("a99a82"), Color("41464a"), "workshop", "대장간")
	_settlement_building(root, Vector2(25, -23), Vector2(8, 7), Color("e8cf9e"), Color("47718a"), "shop", "잡화점")
	_settlement_building(root, Vector2(27, 2), Vector2(8, 7), Color("d3c3a4"), Color("7d593a"), "shop", "목공소")
	for p in [Vector2(-22, 25), Vector2(0, 31), Vector2(23, 25)]:
		_settlement_building(root, p, Vector2(7, 6), plaster, red_roof)
	_settlement_static_box(root, Vector2(0, -14), height(site_pos.x, site_pos.y - 14.0) + 0.04, Vector3(13, 0.08, 1.1), Color("9b805b"))
	for i in 6:
		var a = TAU * float(i) / 6.0
		var p = Vector2(cos(a) * 34.0, sin(a) * 34.0)
		_settlement_static_box(root, p, height(site_pos.x + p.x, site_pos.y + p.y), Vector3(0.9, 1.1, 0.9), Color("7d603e"))
	_settlement_npc(root, site_pos, Vector2(-7, -8), "촌장 미라", "이 마을의 오래된 증기 우물은 왕도의 심장과 이어져 있단다.", Color("8764a2"), {
		"quest_id": "village_herbs", "quest_title": "약초 바구니", "quest_item": "산들약초", "quest_required": 3, "quest_reward": 30,
		"quest_description": "마을 북쪽 들판에 자라는 산들약초 3묶음을 모아 오세요.",
		"quest_offer": "여관의 약초 차를 만들 산들약초가 필요하네. 마을 바깥 풀밭에서 세 묶음만 찾아 주겠나?",
		"quest_progress": "산들약초를 더 찾아오게.", "quest_complete": "향긋한 약초로군! 왕도 스팀폴로 가는 길도 알려 주겠네. 약속한 보상일세.",
		"quest_after": "왕도의 오래된 엔진이 다시 깨어나면 이 땅의 운명도 바뀔 걸세."
	})
	_settlement_npc(root, site_pos, Vector2(-29, 7), "대장장이 토무", "왕도 성벽을 세운 강철은 이 대장간에서 단련했지.", Color("a65b42"), {
		"quest_id": "village_gears", "quest_title": "대장간의 톱니", "quest_item": "정밀 톱니", "quest_required": 2, "quest_reward": 45,
		"quest_requires": ["village_herbs"], "quest_locked": "촌장 미라의 약초 의뢰를 먼저 끝내 주게.",
		"quest_description": "대장간 뒤뜰의 정밀 톱니 두 개를 회수해 주세요.",
		"quest_offer": "옛 증기기관을 고칠 정밀 톱니가 사라졌어. 대장간 주변에 떨어진 두 개를 찾아 주게.",
		"quest_progress": "톱니를 두 개 다 모았나? 아직 부족하네.", "quest_complete": "완벽한 톱니야! 이제 왕도의 엔진을 고칠 수 있겠군. 보상을 받게.",
		"shop_goods": [
			{"name": "강철 부품", "item": "강철 부품", "price": 12, "description": "공방에서 쓰는 단단한 철 부품"},
			{"name": "정비 도구", "item": "정비 도구", "price": 20, "description": "탈것과 기계 수리에 쓰는 공구"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(-18, -29), "여관 주인 하나", "따뜻한 스튜와 침대가 준비되어 있어요.", Color("bd7b4d"), {
		"shop_goods": [
			{"name": "따뜻한 빵", "item": "빵", "price": 5, "description": "간단한 식사"},
			{"name": "약초 차", "item": "약초 차", "price": 8, "description": "향긋한 마을 차"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(27, -18), "잡화상 은비", "여행에 필요한 물건은 모두 여기 있어요.", Color("4d9a82"), {
		"shop_goods": [
			{"name": "모험가 지도", "item": "지도", "price": 18, "description": "먼 길을 기록한 지도"},
			{"name": "밧줄", "item": "밧줄", "price": 9, "description": "튼튼한 삼줄 밧줄"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(29, 7), "목수 고무", "왕도의 새 성문은 나무와 철을 함께 써야 튼튼해지지.", Color("b78b43"), {
		"shop_goods": [
			{"name": "목재 묶음", "item": "목재", "price": 10, "description": "건축용 목재"},
			{"name": "가구 장식", "item": "장식품", "price": 14, "description": "집을 꾸미는 황동 장식"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(5, 34), "농부 보리", "해가 뜨면 밭으로, 해가 지면 여관으로 가지요.", Color("6f9c4c"))
	_settlement_npc(root, site_pos, Vector2(16, 29), "아이 콩이", "왕도에는 진짜 증기 용이 있다는 소문이 있어!", Color("d78d55"))
	_settlement_npc(root, site_pos, Vector2(-35, -4), "마을 경비 돌", "숲길에서 빛나는 부품을 보았다는 여행자가 있었네.", Color("5c718a"))
	_settlement_npc(root, site_pos, Vector2(4, -35), "약초꾼 지나", "약초는 새벽 이슬을 머금었을 때 가장 향이 좋아요.", Color("5f9b69"))
	_settlement_npc(root, site_pos, Vector2(8, 23), "이야기꾼 노을", "옛 왕은 하늘을 나는 증기선을 만들었다고 전해져요.", Color("9b6c9e"), {
		"story_lines": [
			"옛 왕은 바람을 모으는 거대한 황동 날개를 만들었어요.",
			"왕도의 시계탑이 멈춘 날부터 숲의 안개가 짙어졌지요.",
			"촌장 미라는 오래된 왕실 문장을 알고 있을 거예요."
		]
	})
	for p in [Vector2(-2, -39), Vector2(7, -38), Vector2(14, -34)]:
		_settlement_quest_item(root, p, "village_herbs", "산들약초", Color("6fbd6b"), "herb")
	for p in [Vector2(-35, 2), Vector2(-34, 9)]:
		_settlement_quest_item(root, p, "village_gears", "정밀 톱니", Color("c89b4e"), "gear")

func _build_royal_city(root: Node3D, site_pos: Vector2) -> void:
	var stone = Color("777b7c")
	var light_stone = Color("b6aa91")
	var roof = Color("3e5265")
	var brass = Color("bf914e")
	# Four curtain walls, gate opening, and corner watchtowers.
	_settlement_static_box(root, Vector2(0, -69), height(site_pos.x, site_pos.y - 69.0), Vector3(140, 7, 3.2), stone)
	_settlement_static_box(root, Vector2(-48, 69), height(site_pos.x - 48.0, site_pos.y + 69.0), Vector3(44, 7, 3.2), stone)
	_settlement_static_box(root, Vector2(48, 69), height(site_pos.x + 48.0, site_pos.y + 69.0), Vector3(44, 7, 3.2), stone)
	_settlement_static_box(root, Vector2(-69, 0), height(site_pos.x - 69.0, site_pos.y), Vector3(3.2, 7, 138), stone)
	_settlement_static_box(root, Vector2(69, 0), height(site_pos.x + 69.0, site_pos.y), Vector3(3.2, 7, 138), stone)
	for p in [Vector2(-69, -69), Vector2(69, -69), Vector2(-69, 69), Vector2(69, 69)]:
		_settlement_tower(root, p, 4.3, 11.0, light_stone, Color("8a4540"))
	# The royal keep, inner towers and brass clockwork crown.
	_settlement_building(root, Vector2(0, -2), Vector2(30, 23), light_stone, roof, "castle", "왕궁 · 스팀폴")
	for p in [Vector2(-16, -14), Vector2(16, -14), Vector2(-16, 10), Vector2(16, 10)]:
		_settlement_tower(root, p, 3.1, 13.0, stone, Color("9a5344"))
	_settlement_static_box(root, Vector2(0, 20), height(site_pos.x, site_pos.y + 20.0), Vector3(17, 0.22, 1.2), brass)
	# Main streets and paved civic square.
	_settlement_static_box(root, Vector2(0, 48), height(site_pos.x, site_pos.y + 48.0) + 0.03, Vector3(13, 0.12, 34), Color("9a9385"))
	_settlement_static_box(root, Vector2(0, -47), height(site_pos.x, site_pos.y - 47.0) + 0.03, Vector3(12, 0.12, 35), Color("9a9385"))
	_settlement_static_box(root, Vector2(36, 0), height(site_pos.x + 36.0, site_pos.y) + 0.04, Vector3(39, 0.12, 9), Color("9a9385"))
	_settlement_static_box(root, Vector2(-36, 0), height(site_pos.x - 36.0, site_pos.y) + 0.04, Vector3(39, 0.12, 9), Color("9a9385"))
	# Guild hall, town houses, noble manors and artisan shops.
	_settlement_building(root, Vector2(-48, -32), Vector2(15, 11), Color("d6c8aa"), Color("3b4d65"), "mansion", "북부 귀족 저택")
	_settlement_building(root, Vector2(49, -30), Vector2(15, 12), Color("c9b99b"), Color("5a3d38"), "mansion", "상단 저택")
	_settlement_building(root, Vector2(-49, 34), Vector2(14, 11), Color("cfc5ad"), Color("47576a"), "mansion", "학자 저택")
	_settlement_building(root, Vector2(-42, 5), Vector2(10, 9), Color("d0b995"), Color("744c37"), "shop", "기계 공방")
	_settlement_building(root, Vector2(42, 5), Vector2(10, 9), Color("d9c9a8"), Color("5e7181"), "shop", "연금 상점")
	_settlement_building(root, Vector2(-28, 48), Vector2(10, 8), Color("d9c6a4"), Color("8a4b3c"), "shop", "왕실 서점")
	_settlement_building(root, Vector2(-27, -22), Vector2(12, 10), Color("c5baa1"), Color("394d61"), "mansion", "모험가 길드")
	_settlement_building(root, Vector2(29, 48), Vector2(10, 8), Color("cdbd9d"), Color("3f5f6c"), "inn", "왕관 여관")
	for p in [
		Vector2(-50, -5), Vector2(-30, -48), Vector2(-10, -53), Vector2(12, -53),
		Vector2(50, -6), Vector2(49, 20), Vector2(-50, 19), Vector2(-43, 51), Vector2(47, 51)
	]:
		_settlement_building(root, p, Vector2(8.5, 7.5), Color("d9cbb0"), Color("854c3e"))
	# A crowded market with permanent stalls around the fountain square.
	for i in 10:
		var x = 22.0 + float(i % 5) * 8.0
		var z = 19.0 + float(i / 5) * 9.0
		var canopy = [Color("9f493e"), Color("416a7c"), Color("b18a4d"), Color("59764c")][i % 4]
		_settlement_stall(root, Vector2(x, z), ["빵","직물","향신료","기계 부품","과일"][i % 5], canopy)
	_settlement_static_box(root, Vector2(0, 34), height(site_pos.x, site_pos.y + 34.0) + 0.04, Vector3(8, 0.12, 8), Color("b5a68b"))
	_settlement_tower(root, Vector2(0, 34), 1.5, 3.5, Color("b8a988"), Color("4e7d87"))
	# The royal story is gated by the village elder and blacksmith's two local commissions.
	_settlement_npc(root, site_pos, Vector2(1, -29), "섭정 아르덴", "왕실 증기 심장이 멈추면 북부의 안개가 왕도까지 내려온다.", Color("71588e"), {
		"quest_id": "royal_sigils", "quest_title": "왕실 증기 인장", "quest_item": "왕실 인장", "quest_required": 3, "quest_reward": 120,
		"quest_requires": ["village_herbs", "village_gears"], "quest_locked": "먼저 시작 마을의 촌장과 대장장이를 도와 신뢰를 얻으시오.",
		"quest_description": "왕도 외곽의 오래된 장치에서 왕실 인장 3개를 찾아오세요.",
		"quest_offer": "마을의 두 의뢰를 완수했군. 왕궁의 심장을 되살리려면 옛 왕실 인장 세 개가 필요하오. 시장과 성벽 근처의 고대 장치에서 찾아 주시오.",
		"quest_progress": "왕실 인장을 모두 확보해야 왕궁의 심장을 열 수 있소.", "quest_complete": "세 인장이 모두 모였소! 왕실 엔진의 봉인을 풀겠소. 왕국을 구한 공로를 잊지 않겠소.",
		"quest_after": "왕실 엔진이 다시 숨 쉬고 있소. 이제 브라스하버와 북부 변경에도 평화가 찾아올 것이오."
	})
	_settlement_npc(root, site_pos, Vector2(-42, 12), "수석 기술자 벨", "증기관의 맥박은 톱니의 간격에 달려 있지.", Color("bc7542"), {
		"shop_goods": [
			{"name":"황동 기어", "item":"황동 기어", "price":24, "description":"정밀 기계용 황동 기어"},
			{"name":"증기 밸브", "item":"증기 밸브", "price":28, "description":"압력을 조절하는 밸브"},
			{"name":"정비 도구", "item":"정비 도구", "price":20, "description":"기계 수리용 도구"}
		],
		"story_lines": [
			"왕실 엔진에는 세 개의 인장과 하나의 살아 있는 불꽃이 필요합니다.",
			"헬리콥터의 로터도 왕실 증기기관의 원리를 응용한 것이지요."
		]
	})
	_settlement_npc(root, site_pos, Vector2(-50, -18), "대상인 로웬", "먼 곳의 향신료와 북부의 모피를 모두 취급한다네.", Color("4a8b83"), {
		"shop_goods": [
			{"name":"향신료 상자", "item":"향신료", "price":16, "description":"시장 요리사의 인기 상품"},
			{"name":"비단 두루마리", "item":"비단", "price":32, "description":"귀족들이 찾는 고급 직물"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(48, -17), "왕실 근위대장 세라", "왕궁 북쪽 탑에 밤마다 푸른 불빛이 보인다.", Color("596e91"), {
		"story_lines": [
			"성문은 해 질 무렵 닫히지만, 왕실 문장이 있으면 통과할 수 있습니다.",
			"항구에서 온 소문에 따르면 바다 안개가 예전보다 짙어졌다고 합니다."
		]
	})
	_settlement_npc(root, site_pos, Vector2(-47, 30), "역사학자 오렐", "도시의 지하에는 왕실이 숨긴 오래된 수로가 있네.", Color("8b724e"), {
		"story_lines": [
			"스팀폴은 세 개의 마을을 잇는 증기 철도의 종착지였지.",
			"옛 왕은 인장을 각기 다른 장치에 숨겼다네. 하나는 시장, 하나는 북문, 마지막은 시계탑에 있지.",
			"잊힌 던전의 벽화는 왕실 엔진의 설계도와 닮았어."
		]
	})
	_settlement_npc(root, site_pos, Vector2(20, 58), "여관 주인 마레", "왕궁 구경을 마쳤다면 따뜻한 식사부터 하세요.", Color("bd8055"), {
		"shop_goods": [
			{"name":"왕도식 고기 파이", "item":"고기 파이", "price":12, "description":"든든한 왕도 요리"},
			{"name":"따뜻한 커피", "item":"커피", "price":7, "description":"기운을 북돋는 음료"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(15, 16), "시장 상인 피오", "시장에는 동쪽 대륙의 진귀한 과일도 들어온답니다.", Color("bb9850"), {
		"shop_goods": [
			{"name":"황금 사과", "item":"황금 사과", "price":14, "description":"시장의 특산 과일"},
			{"name":"유리병", "item":"유리병", "price":6, "description":"연금술 재료를 담는 병"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(58, 27), "시장 대장장이 카일", "여행자가 쓰던 오래된 부품도 고쳐 드립니다.", Color("9b5d48"), {
		"shop_goods": [
			{"name":"쇠못 주머니", "item":"쇠못", "price":8, "description":"건축에 쓰는 쇠못"},
			{"name":"소형 스프링", "item":"스프링", "price":15, "description":"기계 장치의 핵심 부품"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(-27, -15), "길드장 라울", "길드는 왕도와 외곽 마을을 잇는 의뢰를 맡고 있네.", Color("687e91"), {
		"story_lines": [
			"왕궁 의뢰는 마을에서 신뢰를 쌓은 모험가에게만 맡긴다네.",
			"잊힌 던전에서 오래된 왕실 문장을 찾았다는 보고가 들어왔어."
		]
	})
	_settlement_npc(root, site_pos, Vector2(-26, 58), "왕실 서기관 리안", "도서관에는 첫 증기기관의 기록이 보관되어 있습니다.", Color("657aa2"))
	_settlement_npc(root, site_pos, Vector2(49, 50), "시계공 누리", "매시 정각, 성의 시계탑이 도시 전체에 종을 울리지요.", Color("ad7847"))
	_settlement_npc(root, site_pos, Vector2(-56, 8), "시장 경비병", "광장에서는 무거운 짐을 끌고 다니지 않도록 조심하세요.", Color("526a86"))
	_settlement_npc(root, site_pos, Vector2(58, 8), "성문 경비병", "성문을 지나면 왕궁 정문이 나옵니다.", Color("526a86"))
	_settlement_npc(root, site_pos, Vector2(-25, -52), "귀족 영애 엘리", "저택 정원에서 열리는 음악회에 초대받았어요.", Color("a56b9b"))
	_settlement_npc(root, site_pos, Vector2(17, -53), "마차 수리공", "왕도에서는 증기 마차가 하루 종일 오갑니다.", Color("8c7653"))
	_settlement_npc(root, site_pos, Vector2(-5, 52), "광장 연주자", "왕실 엔진이 깨어나면 축제의 곡을 연주하겠어요.", Color("bb9a51"))
	for p in [Vector2(-34, -35), Vector2(34, -35), Vector2(1, 58)]:
		_settlement_quest_item(root, p, "royal_sigils", "왕실 인장", Color("5bb8d4"), "gear")

func _build_harbor_village(root: Node3D, site_pos: Vector2) -> void:
	var wood = Color("805638")
	var cream = Color("d7c6a0")
	var water_mesh = PlaneMesh.new()
	water_mesh.size = Vector2(30, 30)
	water_mesh.subdivide_width = 24
	water_mesh.subdivide_depth = 24
	harbor_water = MeshInstance3D.new()
	harbor_water.mesh = water_mesh
	harbor_water.material_override = water_mat
	harbor_water.position = Vector3(-18, WATER_Y, 0)
	root.add_child(harbor_water)
	# Pier, mooring posts and a steam-powered lifting crane.
	for i in 12:
		var z = 14.0 + float(i) * 1.65
		_settlement_static_box(root, Vector2(-18, z), WATER_Y + 0.08, Vector3(3.0, 0.3, 1.55), wood)
	for p in [Vector2(-19.5, 15), Vector2(-16.5, 15), Vector2(-19.5, 34), Vector2(-16.5, 34)]:
		_settlement_static_box(root, p, WATER_Y + 0.05, Vector3(0.38, 1.8, 0.38), Color("59402b"))
	_settlement_tower(root, Vector2(-26, 15), 0.55, 5.5, Color("705239"), Color("b38a4b"))
	_settlement_building(root, Vector2(13, -23), Vector2(10, 8), cream, Color("416779"), "inn", "파도 여관")
	_settlement_building(root, Vector2(31, -7), Vector2(10, 8), Color("c2a77d"), Color("6d4935"), "workshop", "조선소")
	_settlement_building(root, Vector2(32, 19), Vector2(9, 8), Color("ded0ad"), Color("a14d3f"), "shop", "생선 시장")
	for p in [Vector2(20, 29), Vector2(39, 34), Vector2(42, -25), Vector2(5, 34), Vector2(42, 3)]:
		_settlement_building(root, p, Vector2(7.5, 6.5), cream, Color("7e4b37"))
	for i in 4:
		_settlement_stall(root, Vector2(6.0 + float(i) * 6.0, 43.0), ["생선","그물","소금","조개"][i], Color("4f7182") if i % 2 == 0 else Color("b17e48"))
	_settlement_npc(root, site_pos, Vector2(31, -14), "조선공 브람", "이 항구의 배는 강철 못과 참나무로 만들지.", Color("a66b43"), {
		"shop_goods": [
			{"name":"선박용 목재", "item":"선박용 목재", "price":18, "description":"배를 수리하는 단단한 목재"},
			{"name":"돛천", "item":"돛천", "price":13, "description":"바람을 받는 두꺼운 천"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(44, 20), "생선 상인 모라", "오늘 잡은 생선은 새벽 시장에서 가장 싱싱해요.", Color("568d9d"), {
		"shop_goods": [
			{"name":"말린 생선", "item":"말린 생선", "price":7, "description":"오래 보관할 수 있는 식량"},
			{"name":"소금 자루", "item":"소금", "price":8, "description":"음식과 보존에 쓰는 소금"}
		]
	})
	_settlement_npc(root, site_pos, Vector2(-10, 37), "항구 촌장 에다", "왕도에서 증기 심장을 되살린다는 소식을 들었소.", Color("8b6b9e"), {
		"quest_id":"harbor_crates", "quest_title":"부두의 보급 상자", "quest_item":"항구 보급 상자", "quest_required":3, "quest_reward":65,
		"quest_description":"부두 근처에 흩어진 보급 상자 3개를 찾아 촌장에게 가져오세요.",
		"quest_offer":"폭풍에 보급 상자가 세 개나 흩어졌소. 부두를 살펴보고 상자를 찾아 주겠소?",
		"quest_progress":"보급 상자를 모두 회수해야 항구의 창고를 다시 채울 수 있소.",
		"quest_complete":"덕분에 부두가 다시 활기를 찾았소. 이 보상을 받으시오."
	})
	_settlement_npc(root, site_pos, Vector2(8, -25), "여관 선장 출신 리브", "바다 건너 북쪽 섬에는 오래된 증기 등대가 있지요.", Color("7d8794"), {
		"story_lines": [
			"등대는 왕실 엔진이 멈춘 뒤로 빛을 잃었어요.",
			"헬리콥터가 있다면 바다 건너 절벽도 살펴볼 수 있을 거예요."
		]
	})
	_settlement_npc(root, site_pos, Vector2(-14, 28), "어부 단", "물결이 어지러울 때는 큰 배를 띄우지 않는 게 좋소.", Color("4d8090"))
	_settlement_npc(root, site_pos, Vector2(22, 35), "그물 짜는 소이", "그물을 수선하는 동안 바다 이야기를 들려드릴게요.", Color("b46f53"))
	_settlement_npc(root, site_pos, Vector2(43, 8), "항구 경비병", "부두 끝은 미끄러우니 천천히 걸으시오.", Color("526d87"))
	_settlement_npc(root, site_pos, Vector2(4, 18), "등대지기 아렌", "안개 속에서도 왕실의 푸른 불빛이 보였다고 합니다.", Color("c2a35b"), {
		"story_lines": [
			"왕실 인장이 모이면 등대의 렌즈도 다시 밝힐 수 있을지 몰라요.",
			"스팀폴의 오래된 시계탑은 바다의 조류와 같은 박자로 움직였어요."
		]
	})
	for p in [Vector2(-22, 25), Vector2(-14, 33), Vector2(-25, 37)]:
		_settlement_quest_item(root, p, "harbor_crates", "항구 보급 상자", Color("bd995d"), "crate")

# 지하: 시드마다 다른 미로형 동굴 (던전 기반)
func _cave(cave_seed: int) -> void:
	under = Node3D.new()
	under.position.y = -200.0
	add_child(under)
	var r = RandomNumberGenerator.new()
	r.seed = cave_seed * 977
	var open := {}
	var c = Vector2i.ZERO
	while open.size() < 180:
		open[c] = true
		c += [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN][r.randi() % 4]
		c = c.clamp(Vector2i(-12, -12), Vector2i(12, 12))
	var st = Poly.begin()
	var body = StaticBody3D.new()
	under.add_child(body)
	var slab = BoxShape3D.new()
	slab.size = Vector3(4, 1, 4)
	var wall = BoxShape3D.new()
	wall.size = Vector3(4, 6, 4)
	var walls := {}
	for k in open:
		var p = Vector3(k.x * 4, 0, k.y * 4)
		Poly.box(st, p + Vector3(0, -0.5, 0), Vector3(4, 1, 4), Color("4a4038").darkened(r.randf() * 0.2))
		Poly.box(st, p + Vector3(0, 6.5, 0), Vector3(4, 1, 4), Color("2e2925"))
		_shape(body, slab, p + Vector3(0, -0.5, 0))
		Poly.frustum(st, p + Vector3(r.randf_range(-1, 1), 6, r.randf_range(-1, 1)), 0.4, 0.0, -r.randf_range(0.5, 1.8), 5, Color("5a514a"))
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if not open.has(k + d):
				walls[k + d] = true
		if r.randf() < 0.08:
			var col = Color.from_hsv(r.randf_range(0.45, 0.8), 0.6, 1.0)
			Poly.frustum(st, p + Vector3(1.4, 0, 1.4), 0.3, 0.0, 1.2, 5, col)
			var lamp = OmniLight3D.new()
			lamp.light_color = col
			lamp.omni_range = 11.0
			lamp.position = p + Vector3(1, 2, 1)
			under.add_child(lamp)
	for k in walls:
		var p = Vector3(k.x * 4, 3, k.y * 4)
		Poly.box(st, p, Vector3(4, 6, 4), Color("5b5048").darkened(r.randf() * 0.25))
		_shape(body, wall, p)
	Poly.frustum(st, Vector3(0, 0.02, 0), 1.2, 1.2, 0.05, 10, Color("70d0ff"))
	Poly.node(st, under)
	var torch = OmniLight3D.new()
	torch.position = Vector3(0, 3, 0)
	torch.omni_range = 14.0
	under.add_child(torch)

func _travel(p: Vector3) -> void:
	player.position = p
	player.velocity = Vector3.ZERO
	for x in range(-1, 2):
		for z in range(-1, 2):
			_chunk(_key_of(p) + Vector2i(x, z))

func _key_of(p: Vector3) -> Vector2i:
	return Vector2i(floori((p.x + 32.0) / CHUNK), floori((p.z + 32.0) / CHUNK))

func _unhandled_input(ev: InputEvent) -> void:
	super._unhandled_input(ev)
	if active_vehicle != null:
		return
	if not (ev is InputEventKey and ev.pressed and not ev.echo):
		return
	if ev.physical_keycode == KEY_T and under == null:
		site_index = (site_index + 1) % SITES.size()
		var destination: Dictionary = SITES[site_index]
		var q: Vector2 = destination.pos + Vector2(0, 8)
		if destination.type == "city":
			q = destination.pos + Vector2(0, 78) # Enter through the royal city's south gate.
		elif site_index == 2:
			q = destination.pos + Vector2(16, 40) # Land beside the harbor market.
		_travel(Vector3(q.x, height(q.x, q.y) + 2.0, q.y))
	elif ev.physical_keycode == KEY_F:
		if under != null:
			if Vector2(player.position.x, player.position.z).length() < 4.0:
				under.queue_free()
				under = null
				_travel(back)
			return
		for i in SITES.size():
			var s = SITES[i]
			if (s.type == "cave" or s.type == "dungeon") and Vector2(player.position.x, player.position.z).distance_to(s.pos) < 6.0:
				back = player.position
				_cave(i)
				player.position = Vector3(0, -199, 0)
				player.velocity = Vector3.ZERO


func water_surface_at(p: Vector3) -> float:
	# Cave/dungeon space is isolated from surface water.
	if under != null and p.y < -150.0:
		return -INF
	if Vector2(p.x, p.z).distance_to(Vector2(-918.0, 700.0)) < 15.0:
		return WATER_Y
	# The river surface follows the same centerline used by the visible river mesh.
	if absf(p.z) < 1650.0 and absf(p.x - river_x(p.z)) <= 4.0:
		return WATER_Y
	# The ocean plane streams around the player; only low terrain cells are submerged.
	if sea != null and absf(p.x - sea.position.x) <= 600.0 and absf(p.z - sea.position.z) <= 600.0 and height(p.x, p.z) < SEA_Y - 0.18:
		return SEA_Y
	return -INF

func get_world_wind_strength() -> float:
	match current:
		3:
			return 9.0
		2:
			return 3.2
		4:
			return 1.5
		_:
			return 0.25

func _physics_process(delta: float) -> void:
	var before = player.position
	super._physics_process(delta)
	# CharacterBody movement uses its collision delta; a mounted player tracks the rigid vehicle.
	if active_vehicle == null:
		player.position = before + player.get_position_delta()
	else:
		player.global_position = active_vehicle.global_position
	var p = player.position
	for i in player.get_slide_collision_count():
		var hit = player.get_slide_collision(i)
		if hit.get_collider() is RigidBody3D:
			hit.get_collider().apply_central_impulse(-hit.get_normal() * 2.5)
	if under != null:
		sea.visible = false
		if harbor_water != null:
			harbor_water.visible = false
		sun.visible = false
		rain.visible = false
		snow.visible = false
		env.ambient_light_energy = 0.12
		env.fog_density = 0.02
		env.fog_light_color = Color("0a0a10")
		place.text = "지하 · 푸른 원에서 F: 나가기"
		return
	sea.visible = true
	if harbor_water != null:
		harbor_water.visible = true
	sun.visible = true
	rain.visible = true
	snow.visible = true
	env.fog_density = maxf(env.fog_density, 0.006)
	sea.position = Vector3(snappedf(p.x, 8.0), SEA_Y, snappedf(p.z, 8.0))
	# 수영
	if p.y < -1.1:
		player.velocity.y = clampf(player.velocity.y + 40.0 * delta, -3.0, 2.5)
	if p.y < WATER_Y:
		splash.position = Vector3(p.x, WATER_Y, p.z)
		splash.emitting = Vector2(player.velocity.x, player.velocity.z).length() > 0.5
	_stream_settlements()
	var here = _key_of(p)
	var best = null
	for x in range(-VIEW, VIEW + 1):
		for z in range(-VIEW, VIEW + 1):
			var k = here + Vector2i(x, z)
			if not chunks.has(k) and (best == null or Vector2(k - here).length() < Vector2(best - here).length()):
				best = k
	if best != null:
		_chunk(best)
	for k in chunks.keys():
		if maxi(absi(k.x - here.x), absi(k.y - here.y)) > VIEW + 1:
			chunks[k].queue_free()
			chunks.erase(k)
	place.text = "좌표 %d, %d · T: 지역 이동 · F: 동굴/던전 입장" % [p.x, p.z]
