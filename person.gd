extends Node3D
# Smooth, anatomically proportioned humanoid fallback. Replaceable by rigged GLB assets later.
# Adult visual height: 1.82 m (~7.5 heads), with articulated limbs for walking and vehicles.

const HUMAN_HEIGHT := 1.82
const MODELO_ZE_PATH := "res://assets/characters/modele_ze.glb"
const SPHERE_RADIAL_SEGMENTS := 32
const SPHERE_RINGS := 20
const LIMB_RADIAL_SEGMENTS := 20

var limbs: Array[Node3D] = []
var lower_limbs: Array[Node3D] = []
var phase := 0.0
var riding := false
var ride_kind := ""
var _sphere_mesh: SphereMesh

func _material(color: Color, roughness := 0.82, metallic := 0.0) -> StandardMaterial3D:
	var result = StandardMaterial3D.new()
	result.albedo_color = color
	result.roughness = roughness
	result.metallic = metallic
	return result

func _ellipsoid(parent: Node3D, position: Vector3, dimensions: Vector3, surface: Material) -> MeshInstance3D:
	var instance = MeshInstance3D.new()
	instance.mesh = _sphere_mesh
	instance.position = position
	instance.scale = dimensions
	instance.material_override = surface
	parent.add_child(instance)
	return instance

func _box(parent: Node3D, position: Vector3, dimensions: Vector3, surface: Material) -> MeshInstance3D:
	var geometry = BoxMesh.new()
	geometry.size = dimensions
	var instance = MeshInstance3D.new()
	instance.mesh = geometry
	instance.position = position
	instance.material_override = surface
	parent.add_child(instance)
	return instance

func _capsule_segment(parent: Node3D, length: float, radius: float, surface: Material) -> void:
	var geometry = CapsuleMesh.new()
	geometry.radius = radius
	geometry.height = length + radius * 2.0
	geometry.radial_segments = LIMB_RADIAL_SEGMENTS
	geometry.rings = 8
	var instance = MeshInstance3D.new()
	instance.mesh = geometry
	instance.position.y = -length * 0.5
	instance.material_override = surface
	parent.add_child(instance)

func _make_leg(side: float, pants: Material, boot: Material) -> void:
	var hip = Node3D.new()
	hip.position = Vector3(side * 0.115, 0.91, 0.0)
	add_child(hip)
	_ellipsoid(hip, Vector3.ZERO, Vector3(0.20, 0.19, 0.19), pants)
	_capsule_segment(hip, 0.40, 0.095, pants)

	var knee = Node3D.new()
	knee.position.y = -0.40
	hip.add_child(knee)
	_ellipsoid(knee, Vector3.ZERO, Vector3(0.16, 0.15, 0.15), pants)
	_capsule_segment(knee, 0.37, 0.075, pants)
	_ellipsoid(knee, Vector3(0.0, -0.37, -0.055), Vector3(0.14, 0.135, 0.25), boot)
	limbs.append(hip)
	lower_limbs.append(knee)

func _make_arm(side: float, shirt: Material, skin: Material) -> void:
	var shoulder = Node3D.new()
	shoulder.position = Vector3(side * 0.225, 1.43, 0.0)
	shoulder.rotation.z = -side * 0.045
	add_child(shoulder)
	_ellipsoid(shoulder, Vector3.ZERO, Vector3(0.15, 0.16, 0.16), shirt)
	_capsule_segment(shoulder, 0.29, 0.063, shirt)

	var elbow = Node3D.new()
	elbow.position.y = -0.29
	elbow.rotation.z = side * 0.045
	shoulder.add_child(elbow)
	_ellipsoid(elbow, Vector3.ZERO, Vector3(0.115, 0.12, 0.12), shirt)
	_capsule_segment(elbow, 0.255, 0.052, shirt)
	_ellipsoid(elbow, Vector3(0.0, -0.275, -0.005), Vector3(0.09, 0.105, 0.075), skin)
	limbs.append(shoulder)
	lower_limbs.append(elbow)

func _apply_imported_palette(node: Node, shirt: Color, pants: Color, hair: Color) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var mesh_instance := node as MeshInstance3D
		for surface_index in mesh_instance.mesh.get_surface_count():
			var active_material = mesh_instance.get_active_material(surface_index)
			if not active_material is StandardMaterial3D:
				continue
			var material_name = str(active_material.resource_name).to_upper()
			var replacement_color: Color = active_material.albedo_color
			if material_name.contains("CAMISA"):
				replacement_color = shirt
			elif material_name.contains("CALCA"):
				replacement_color = pants
			elif material_name.contains("CABELO"):
				replacement_color = hair
			else:
				continue
			var material_copy := active_material.duplicate() as StandardMaterial3D
			material_copy.albedo_color = replacement_color
			mesh_instance.set_surface_override_material(surface_index, material_copy)
	for child in node.get_children():
		_apply_imported_palette(child, shirt, pants, hair)

func _try_imported_human(shirt: Color, pants: Color, hair: Color) -> bool:
	if not ResourceLoader.exists(MODELO_ZE_PATH):
		return false
	var packed := load(MODELO_ZE_PATH) as PackedScene
	if packed == null:
		push_warning("3D Valley MODELO_ZE could not be loaded; using procedural humanoid.")
		return false
	var imported := packed.instantiate() as Node3D
	if imported == null:
		push_warning("3D Valley MODELO_ZE has no Node3D root; using procedural humanoid.")
		return false
	imported.name = "3DValley_MODELO_ZE"
	# Source mesh measured 1.7336 m; normalize to the game's 1.82 m human scale.
	imported.scale = Vector3.ONE * (HUMAN_HEIGHT / 1.7336)
	add_child(imported)
	_apply_imported_palette(imported, shirt, pants, hair)
	set_meta("human_height", HUMAN_HEIGHT)
	set_meta("body_proportion", "approximately 7.5 heads")
	set_meta("visual_style", "3D Valley imported adult female")
	set_meta("external_asset", "MODELO_ZE")
	return true

func setup(shirt: Color, pants: Color, hair: Color, hero := false, asset_kind := "") -> void:
	limbs.clear()
	lower_limbs.clear()
	_sphere_mesh = SphereMesh.new()
	_sphere_mesh.radius = 0.5
	_sphere_mesh.height = 1.0
	_sphere_mesh.radial_segments = SPHERE_RADIAL_SEGMENTS
	_sphere_mesh.rings = SPHERE_RINGS
	if asset_kind == "modele_ze" and _try_imported_human(shirt, pants, hair):
		return

	var skin_color = Color("e6b18d")
	var skin = _material(skin_color, 0.68)
	var shirt_mat = _material(shirt, 0.86)
	var pants_mat = _material(pants, 0.9)
	var hair_mat = _material(hair, 0.92)
	var boot_mat = _material(Color("3b2b24"), 0.72)
	var leather = _material(Color("68452f"), 0.74)
	var metal = _material(Color("c89b43"), 0.32, 0.7)
	var eye_white = _material(Color("f4eee4"), 0.48)
	var iris = _material(Color("59412e"), 0.4)
	var lip = _material(Color("8e514b"), 0.75)

	# Pelvis, waist and chest are separate ellipsoids to create a natural torso taper.
	_ellipsoid(self, Vector3(0.0, 0.91, 0.0), Vector3(0.34, 0.19, 0.21), pants_mat)
	_ellipsoid(self, Vector3(0.0, 1.075, 0.0), Vector3(0.34, 0.29, 0.20), shirt_mat)
	_ellipsoid(self, Vector3(0.0, 1.325, 0.0), Vector3(0.445, 0.405, 0.235), shirt_mat)
	_ellipsoid(self, Vector3(0.0, 1.535, 0.0), Vector3(0.105, 0.13, 0.105), skin)

	# Shirt collar, belt and small fasteners provide scale cues and surface detail.
	_ellipsoid(self, Vector3(0.0, 1.515, -0.015), Vector3(0.17, 0.075, 0.16), _material(shirt.lightened(0.22), 0.82))
	_box(self, Vector3(0.0, 1.015, -0.005), Vector3(0.345, 0.055, 0.218), leather)
	_box(self, Vector3(0.0, 1.015, -0.119), Vector3(0.075, 0.07, 0.018), metal)
	for button_y in [1.20, 1.29, 1.38]:
		_ellipsoid(self, Vector3(0.0, button_y, -0.229), Vector3(0.018, 0.018, 0.012), metal)

	# A real human head-to-body ratio: skull height about one seventh of total height.
	_ellipsoid(self, Vector3(0.0, 1.68, 0.0), Vector3(0.18, 0.24, 0.17), skin)
	_ellipsoid(self, Vector3(0.0, 1.785, 0.012), Vector3(0.185, 0.085, 0.18), hair_mat)
	_ellipsoid(self, Vector3(-0.077, 1.69, 0.008), Vector3(0.035, 0.067, 0.038), hair_mat)
	_ellipsoid(self, Vector3(0.077, 1.69, 0.008), Vector3(0.035, 0.067, 0.038), hair_mat)
	_ellipsoid(self, Vector3(0.0, 1.755, -0.095), Vector3(0.12, 0.045, 0.065), hair_mat)

	# Ears, eye whites, irises, brows, nose and mouth face the character's -Z forward axis.
	for side in [-1.0, 1.0]:
		_ellipsoid(self, Vector3(side * 0.088, 1.68, 0.0), Vector3(0.038, 0.066, 0.042), skin)
		_ellipsoid(self, Vector3(side * 0.047, 1.697, -0.079), Vector3(0.034, 0.026, 0.018), eye_white)
		_ellipsoid(self, Vector3(side * 0.047, 1.697, -0.095), Vector3(0.014, 0.018, 0.009), iris)
		_ellipsoid(self, Vector3(side * 0.047, 1.724, -0.084), Vector3(0.038, 0.009, 0.012), hair_mat)
	_ellipsoid(self, Vector3(0.0, 1.657, -0.092), Vector3(0.025, 0.04, 0.032), skin)
	_ellipsoid(self, Vector3(0.0, 1.612, -0.091), Vector3(0.038, 0.009, 0.009), lip)

	# Articulated thighs/shins and upper/lower arms keep the previous walk/vehicle API.
	_make_leg(-1.0, pants_mat, boot_mat)
	_make_leg(1.0, pants_mat, boot_mat)
	_make_arm(-1.0, shirt_mat, skin)
	_make_arm(1.0, shirt_mat, skin)

	if hero:
		var cape = _material(Color("8f252c"), 0.9)
		_box(self, Vector3(0.0, 1.16, 0.145), Vector3(0.34, 0.48, 0.045), cape)
		_ellipsoid(self, Vector3(0.0, 1.34, -0.242), Vector3(0.055, 0.055, 0.018), metal)
		_ellipsoid(self, Vector3(0.0, 1.34, -0.258), Vector3(0.024, 0.024, 0.012), _material(Color("b62e35"), 0.5))

	set_meta("human_height", HUMAN_HEIGHT)
	set_meta("body_proportion", "approximately 7.5 heads")
	set_meta("visual_style", "smooth high-detail humanoid")

func set_riding(enabled: bool, vehicle_kind: String = "") -> void:
	riding = enabled
	ride_kind = vehicle_kind
	phase = 0.0
	if not riding:
		rotation.x = 0.0
		for joint in lower_limbs:
			joint.rotation.x = 0.0
			joint.rotation.z = 0.0

func animate(delta: float, moving: bool) -> void:
	if limbs.size() < 4 or lower_limbs.size() < 4:
		return
	phase += delta * (9.0 if moving else 1.8)
	if riding:
		var leg_pose = 0.82
		var arm_pose = -0.45
		match ride_kind:
			"motorcycle":
				leg_pose = 0.72
				arm_pose = -1.05
			"helicopter":
				leg_pose = 0.84
				arm_pose = -0.9
			"boat":
				leg_pose = 0.98
				arm_pose = -0.32
		for i in 2:
			limbs[i].rotation.x = lerpf(limbs[i].rotation.x, leg_pose, 0.18)
			lower_limbs[i].rotation.x = lerpf(lower_limbs[i].rotation.x, -1.0, 0.18)
		for i in 2:
			var index = i + 2
			limbs[index].rotation.x = lerpf(limbs[index].rotation.x, arm_pose, 0.18)
			lower_limbs[index].rotation.x = lerpf(lower_limbs[index].rotation.x, -0.18, 0.18)
		rotation.x = lerpf(rotation.x, -0.06 if ride_kind != "boat" else 0.0, 0.12)
		return

	var swing = sin(phase) * 0.58 if moving else 0.0
	limbs[0].rotation.x = lerpf(limbs[0].rotation.x, swing, 0.28)
	limbs[1].rotation.x = lerpf(limbs[1].rotation.x, -swing, 0.28)
	limbs[2].rotation.x = lerpf(limbs[2].rotation.x, -swing * 0.72, 0.28)
	limbs[3].rotation.x = lerpf(limbs[3].rotation.x, swing * 0.72, 0.28)
	var left_knee = maxf(0.0, sin(phase)) * 0.62 if moving else 0.0
	var right_knee = maxf(0.0, -sin(phase)) * 0.62 if moving else 0.0
	lower_limbs[0].rotation.x = lerpf(lower_limbs[0].rotation.x, -left_knee, 0.25)
	lower_limbs[1].rotation.x = lerpf(lower_limbs[1].rotation.x, -right_knee, 0.25)
	lower_limbs[2].rotation.x = lerpf(lower_limbs[2].rotation.x, -0.08, 0.2)
	lower_limbs[3].rotation.x = lerpf(lower_limbs[3].rotation.x, -0.08, 0.2)
	rotation.x = lerpf(rotation.x, 0.0, 0.2)
