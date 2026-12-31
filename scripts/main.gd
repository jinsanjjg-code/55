extends Node3D

const PLAYER_SCRIPT = preload("res://scripts/player.gd")
const WORLD_EFFECTS_SCRIPT = preload("res://scripts/world_effects.gd")
const AUDIO_MANAGER_SCRIPT = preload("res://scripts/audio_manager.gd")

var _dialog_label: Label
var _dialog_timer := 0.0
var _audio_manager: Node
var _quit_dialog: ConfirmationDialog


func _ready() -> void:
    _build_audio_manager()
    _build_environment()
    _build_ground()
    _build_roads()
    _build_village()
    _build_trees_and_gardens()
    _build_furniture()
    _build_villagers()
    _build_player()
    _build_hud()
    _build_world_effects()
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
    _update_villager_facing(delta)
    if _dialog_timer > 0.0:
        _dialog_timer -= delta
        if _dialog_timer <= 0.0 and _dialog_label:
            _dialog_label.text = "WASD: move    Mouse: look    Shift: run    Space: jump    E: talk    Esc: weather cursor"


func _build_world_effects() -> void:
    var effects := Node3D.new()
    effects.name = "WorldEffects"
    effects.set_script(WORLD_EFFECTS_SCRIPT)
    add_child(effects)


func _update_villager_facing(delta: float) -> void:
    var player_node: Node3D = get_node_or_null("Player") as Node3D
    if player_node == null:
        return

    for villager_value in get_tree().get_nodes_in_group("villagers"):
        var villager_node: Node3D = villager_value as Node3D
        if villager_node == null:
            continue

        var to_player: Vector3 = player_node.global_position - villager_node.global_position
        to_player.y = 0.0
        if to_player.length_squared() > 0.01 and to_player.length_squared() <= 144.0:
            # Villager faces are modelled toward +Z; smoothly turn toward nearby player.
            var target_yaw: float = atan2(to_player.x, to_player.z)
            villager_node.rotation.y = lerp_angle(villager_node.rotation.y, target_yaw, minf(1.0, delta * 2.6))


func _build_audio_manager() -> void:
    _audio_manager = AUDIO_MANAGER_SCRIPT.new()
    _audio_manager.name = "AudioManager"
    add_child(_audio_manager)


func play_sfx(effect_name: String) -> void:
    if _audio_manager:
        _audio_manager.call("play_effect", effect_name)


func show_dialog(speaker: String, message: String) -> void:
    if _dialog_label:
        _dialog_label.text = speaker + ": " + message
        _dialog_timer = 8.0
        if _audio_manager:
            _audio_manager.call("play_effect", "talk")


func _material(tint: Color, roughness: float = 0.92) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = tint
    material.roughness = roughness
    return material


func _box(parent: Node3D, item_name: String, pos: Vector3, dimensions: Vector3, tint: Color) -> MeshInstance3D:
    var item := MeshInstance3D.new()
    item.name = item_name
    var shape := BoxMesh.new()
    shape.size = dimensions
    item.mesh = shape
    item.material_override = _material(tint)
    item.position = pos
    parent.add_child(item)
    return item


func _sphere(parent: Node3D, item_name: String, pos: Vector3, dimensions: Vector3, tint: Color) -> MeshInstance3D:
    var item := MeshInstance3D.new()
    item.name = item_name
    var shape := SphereMesh.new()
    shape.radius = 0.5
    shape.height = 1.0
    shape.radial_segments = 7
    shape.rings = 4
    item.mesh = shape
    item.scale = dimensions
    item.position = pos
    item.material_override = _material(tint)
    parent.add_child(item)
    return item


func _cylinder(parent: Node3D, item_name: String, pos: Vector3, height: float, bottom_radius: float, top_radius: float, tint: Color, facets: int = 7) -> MeshInstance3D:
    var item := MeshInstance3D.new()
    item.name = item_name
    var shape := CylinderMesh.new()
    shape.height = height
    shape.bottom_radius = bottom_radius
    shape.top_radius = top_radius
    shape.radial_segments = facets
    item.mesh = shape
    item.position = pos
    item.material_override = _material(tint)
    parent.add_child(item)
    return item


func _plane(parent: Node3D, item_name: String, center: Vector3, dimensions: Vector2, tint: Color, subdivisions: int = 16) -> MeshInstance3D:
    var item := MeshInstance3D.new()
    item.name = item_name
    var shape := PlaneMesh.new()
    shape.size = dimensions
    shape.subdivide_width = subdivisions
    shape.subdivide_depth = subdivisions
    item.mesh = shape
    item.position = center
    item.material_override = _material(tint)
    parent.add_child(item)
    return item


func _triangle_surface(parent: Node3D, item_name: String, triangles: Array, tint: Color) -> MeshInstance3D:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    for triangle in triangles:
        tool.add_vertex(triangle[0])
        tool.add_vertex(triangle[1])
        tool.add_vertex(triangle[2])
    tool.generate_normals()
    var item := MeshInstance3D.new()
    item.name = item_name
    item.mesh = tool.commit()
    item.material_override = _material(tint)
    parent.add_child(item)
    return item


func _build_environment() -> void:
    var world := WorldEnvironment.new()
    var environment := Environment.new()
    environment.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_material := ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color(0.20, 0.40, 0.68)
    sky_material.sky_horizon_color = Color(0.70, 0.82, 0.92)
    sky_material.ground_bottom_color = Color(0.20, 0.25, 0.18)
    sky_material.ground_horizon_color = Color(0.55, 0.62, 0.48)
    sky.sky_material = sky_material
    environment.sky = sky
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_color = Color(0.72, 0.78, 0.88)
    environment.ambient_light_energy = 0.65
    environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    world.environment = environment
    add_child(world)

    var sun := DirectionalLight3D.new()
    sun.name = "PolygonSun"
    sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
    sun.light_color = Color(1.0, 0.91, 0.76)
    sun.light_energy = 1.25
    sun.shadow_enabled = true
    add_child(sun)


func _build_ground() -> void:
    _plane(self, "Triangulated meadow", Vector3(0, -0.035, 0), Vector2(100, 100), Color(0.28, 0.48, 0.25), 28)

    var floor_body := StaticBody3D.new()
    floor_body.name = "GroundCollision"
    var floor_shape := CollisionShape3D.new()
    var box_shape := BoxShape3D.new()
    box_shape.size = Vector3(100, 0.3, 100)
    floor_shape.shape = box_shape
    floor_shape.position.y = -0.15
    floor_body.add_child(floor_shape)
    add_child(floor_body)

    var hills := [
        [Vector3(-34, 1.1, -25), Vector3(14, 2.2, 11), Color(0.34, 0.50, 0.29)],
        [Vector3(34, 1.4, -20), Vector3(13, 2.8, 12), Color(0.38, 0.52, 0.30)],
        [Vector3(-34, 0.8, 25), Vector3(16, 1.8, 13), Color(0.31, 0.46, 0.26)],
        [Vector3(34, 1.2, 28), Vector3(15, 2.4, 12), Color(0.36, 0.49, 0.27)]
    ]
    for hill in hills:
        _sphere(self, "Low polygon hill", hill[0], hill[1], hill[2])


func _build_roads() -> void:
    _plane(self, "North south village road", Vector3(0, 0.012, 0), Vector2(6.2, 72), Color(0.58, 0.48, 0.34), 12)
    _plane(self, "East west village road", Vector3(0, 0.018, 1), Vector2(42, 5.6), Color(0.62, 0.51, 0.37), 12)
    _plane(self, "Village green", Vector3(0, 0.024, 0), Vector2(13, 10), Color(0.48, 0.59, 0.34), 8)

    var stone_color := Color(0.70, 0.65, 0.52)
    for i in range(-14, 15):
        for side_index in range(2):
            var side: float = -1.0 if side_index == 0 else 1.0
            var x: float = side * (1.0 + float((i * 7) % 3) * 0.22)
            _box(self, "Road flagstone", Vector3(x, 0.055, float(i) * 2.25), Vector3(0.72, 0.07, 0.82), stone_color)
    for i in range(-8, 9):
        _box(self, "Square paving stone", Vector3(float(i) * 2.25, 0.065, -2.2), Vector3(0.86, 0.07, 0.64), Color(0.72, 0.66, 0.54))


func _add_building_collision(center: Vector3, dimensions: Vector3) -> void:
    var body := StaticBody3D.new()
    body.name = "BuildingCollision"
    body.position = center + Vector3(0, dimensions.y * 0.5, 0)
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = dimensions
    collision.shape = shape
    body.add_child(collision)
    add_child(body)


func _build_house(house_name: String, center: Vector3, wall_color: Color, roof_color: Color, trim_color: Color) -> void:
    var house := Node3D.new()
    house.name = house_name
    house.position = center
    add_child(house)

    _box(house, "Plaster walls", Vector3(0, 1.62, 0), Vector3(6.0, 3.24, 5.4), wall_color)
    _box(house, "Foundation stones", Vector3(0, 0.22, 0), Vector3(6.25, 0.42, 5.62), Color(0.39, 0.38, 0.34))
    _box(house, "Front door", Vector3(0, 1.08, 2.755), Vector3(1.1, 2.12, 0.12), Color(0.28, 0.16, 0.10))
    _sphere(house, "Door handle", Vector3(0.36, 1.12, 2.84), Vector3(0.09, 0.09, 0.06), Color(0.88, 0.68, 0.25))

    for window_index in range(2):
        var x: float = -1.85 if window_index == 0 else 1.85
        _box(house, "Window frame", Vector3(x, 1.98, 2.76), Vector3(1.18, 1.15, 0.13), trim_color)
        _box(house, "Window glass", Vector3(x, 1.98, 2.84), Vector3(0.92, 0.89, 0.06), Color(0.30, 0.58, 0.68))
        _box(house, "Window crossbar", Vector3(x, 1.98, 2.89), Vector3(0.07, 0.92, 0.04), trim_color)
        _box(house, "Window sill", Vector3(x, 1.37, 2.88), Vector3(1.28, 0.12, 0.25), trim_color)

    var left_back := Vector3(-3.2, 3.18, -2.9)
    var left_front := Vector3(-3.2, 3.18, 2.9)
    var right_back := Vector3(3.2, 3.18, -2.9)
    var right_front := Vector3(3.2, 3.18, 2.9)
    var ridge_back := Vector3(0, 4.9, -2.9)
    var ridge_front := Vector3(0, 4.9, 2.9)
    var roof_triangles := [
        [left_back, left_front, ridge_front],
        [left_back, ridge_front, ridge_back],
        [ridge_back, ridge_front, right_front],
        [ridge_back, right_front, right_back],
        [left_front, right_front, ridge_front],
        [right_back, left_back, ridge_back]
    ]
    _triangle_surface(house, "Polygon gabled roof", roof_triangles, roof_color)
    _box(house, "Chimney", Vector3(1.85, 4.18, -1.3), Vector3(0.62, 1.65, 0.62), Color(0.50, 0.25, 0.19))
    _add_building_collision(center, Vector3(6.0, 3.24, 5.4))


func _build_market_stall(center: Vector3) -> void:
    var stall := Node3D.new()
    stall.name = "MarketStall"
    stall.position = center
    add_child(stall)
    for x_index in range(2):
        var x: float = -1.5 if x_index == 0 else 1.5
        for z_index in range(2):
            var z: float = -1.1 if z_index == 0 else 1.1
            _box(stall, "Timber post", Vector3(x, 1.4, z), Vector3(0.16, 2.8, 0.16), Color(0.32, 0.20, 0.12))
    _box(stall, "Market counter", Vector3(0, 0.9, 0), Vector3(3.35, 0.25, 1.2), Color(0.47, 0.29, 0.16))
    _box(stall, "Canvas awning", Vector3(0, 2.8, 0), Vector3(3.7, 0.18, 2.9), Color(0.76, 0.39, 0.28))
    var produce_colors := [Color(0.82, 0.30, 0.18), Color(0.86, 0.68, 0.20), Color(0.36, 0.68, 0.28)]
    for i in range(3):
        _sphere(stall, "Market produce", Vector3(float(i - 1) * 0.9, 1.12, 0.0), Vector3(0.36, 0.34, 0.36), produce_colors[i])


func _build_village() -> void:
    _build_house("Baker cottage", Vector3(-12, 0, -10), Color(0.78, 0.65, 0.48), Color(0.47, 0.20, 0.16), Color(0.85, 0.78, 0.62))
    _build_house("Riverside home", Vector3(12, 0, -13), Color(0.74, 0.72, 0.58), Color(0.25, 0.36, 0.45), Color(0.84, 0.78, 0.63))
    _build_house("Herbalist house", Vector3(-13, 0, 11), Color(0.77, 0.72, 0.56), Color(0.38, 0.42, 0.24), Color(0.88, 0.79, 0.62))
    _build_house("Woodcutter home", Vector3(13, 0, 12), Color(0.67, 0.52, 0.37), Color(0.36, 0.20, 0.14), Color(0.82, 0.69, 0.48))
    _build_house("Village hall", Vector3(0, 0, -25), Color(0.82, 0.76, 0.63), Color(0.34, 0.27, 0.20), Color(0.92, 0.83, 0.67))
    _build_market_stall(Vector3(7.0, 0, 2.4))

    _box(self, "Village sign post", Vector3(-5.2, 1.2, 3.6), Vector3(0.18, 2.4, 0.18), Color(0.31, 0.20, 0.12))
    _box(self, "Village sign board", Vector3(-5.2, 2.0, 3.6), Vector3(2.3, 0.8, 0.16), Color(0.48, 0.30, 0.16))
    _box(self, "Sign trim", Vector3(-5.2, 2.0, 3.71), Vector3(2.12, 0.63, 0.05), Color(0.76, 0.62, 0.38))


func _add_tree(center: Vector3, canopy_color: Color, scale_factor: float = 1.0) -> void:
    var tree := Node3D.new()
    tree.name = "LowPolyTree"
    tree.position = center
    tree.scale = Vector3.ONE * scale_factor
    add_child(tree)
    _cylinder(tree, "Faceted trunk", Vector3(0, 1.0, 0), 2.0, 0.34, 0.22, Color(0.34, 0.21, 0.12), 6)
    _sphere(tree, "Lower polygon canopy", Vector3(0, 2.2, 0), Vector3(2.25, 2.0, 2.1), canopy_color)
    _sphere(tree, "Upper polygon canopy", Vector3(0.12, 3.05, 0.02), Vector3(1.55, 1.7, 1.5), canopy_color.lightened(0.08))


func _add_lamppost(center: Vector3) -> void:
    var lamp := Node3D.new()
    lamp.name = "VillageLamppost"
    lamp.position = center
    add_child(lamp)
    _cylinder(lamp, "Iron post", Vector3(0, 1.65, 0), 3.3, 0.09, 0.07, Color(0.20, 0.21, 0.20), 6)
    _box(lamp, "Lantern housing", Vector3(0, 3.35, 0), Vector3(0.55, 0.65, 0.55), Color(0.30, 0.24, 0.16))
    _sphere(lamp, "Lantern glass", Vector3(0, 3.35, 0.0), Vector3(0.34, 0.40, 0.34), Color(1.0, 0.78, 0.40))


func _build_trees_and_gardens() -> void:
    var greens := [Color(0.20, 0.43, 0.22), Color(0.28, 0.51, 0.25), Color(0.38, 0.55, 0.24), Color(0.18, 0.38, 0.29)]
    var positions := [
        Vector3(-23, 0, -20), Vector3(-25, 0, -7), Vector3(-22, 0, 17),
        Vector3(-21, 0, 28), Vector3(38, 0, -23), Vector3(39, 0, -5),
        Vector3(38, 0, 20), Vector3(40, 0, 30), Vector3(-4, 0, -34),
        Vector3(8, 0, -34), Vector3(-31, 0, 2), Vector3(39, 0, 8)
    ]
    for i in range(positions.size()):
        _add_tree(positions[i], greens[i % greens.size()], 0.85 + float(i % 4) * 0.12)

    _add_lamppost(Vector3(-4.6, 0, -4.0))
    _add_lamppost(Vector3(5.0, 0, -4.0))
    _add_lamppost(Vector3(0, 0, 6.0))

    for i in range(18):
        var angle := float(i) * 2.399
        var radius := 18.0 + float(i % 4) * 1.4
        var rock_pos := Vector3(cos(angle) * radius, 0.28, sin(angle) * radius)
        _sphere(self, "Faceted meadow rock", rock_pos, Vector3(0.65, 0.45, 0.55), Color(0.43, 0.46, 0.40))


func _build_furniture() -> void:
    for bench_index in range(2):
        var x: float = -5.0 if bench_index == 0 else 5.0
        var bench := Node3D.new()
        bench.position = Vector3(x, 0, 5.6)
        add_child(bench)
        _box(bench, "Bench seat", Vector3(0, 0.62, 0), Vector3(2.1, 0.18, 0.58), Color(0.42, 0.27, 0.15))
        _box(bench, "Bench back", Vector3(0, 1.1, -0.24), Vector3(2.1, 0.85, 0.15), Color(0.48, 0.31, 0.17))
        for leg_index in range(2):
            var side: float = -0.75 if leg_index == 0 else 0.75
            _box(bench, "Bench leg", Vector3(side, 0.3, 0), Vector3(0.16, 0.62, 0.45), Color(0.29, 0.19, 0.12))

    # A static stone well: the project has no fluid or particle simulation.
    _cylinder(self, "Eight sided stone well", Vector3(-2.8, 0.52, 1.8), 1.0, 0.95, 0.95, Color(0.48, 0.48, 0.43), 8)
    _cylinder(self, "Well inset", Vector3(-2.8, 1.03, 1.8), 0.08, 0.66, 0.66, Color(0.20, 0.24, 0.25), 8)
    _box(self, "Well support left", Vector3(-3.65, 1.85, 1.8), Vector3(0.16, 1.7, 0.16), Color(0.34, 0.22, 0.13))
    _box(self, "Well support right", Vector3(-1.95, 1.85, 1.8), Vector3(0.16, 1.7, 0.16), Color(0.34, 0.22, 0.13))
    _box(self, "Well cross beam", Vector3(-2.8, 2.65, 1.8), Vector3(2.1, 0.16, 0.16), Color(0.34, 0.22, 0.13))


func _make_person(parent: Node3D, skin: Color, tunic: Color, trousers: Color, hair: Color, scale_factor: float = 1.0) -> void:
    var model := Node3D.new()
    model.name = "PolygonPerson"
    model.scale = Vector3.ONE * scale_factor
    parent.add_child(model)
    _box(model, "Tunic", Vector3(0, 1.18, 0), Vector3(0.72, 0.92, 0.42), tunic)
    _box(model, "Belt", Vector3(0, 0.88, 0), Vector3(0.76, 0.12, 0.45), Color(0.25, 0.16, 0.09))
    _box(model, "Left leg", Vector3(-0.19, 0.43, 0), Vector3(0.26, 0.78, 0.3), trousers)
    _box(model, "Right leg", Vector3(0.19, 0.43, 0), Vector3(0.26, 0.78, 0.3), trousers)
    _box(model, "Left boot", Vector3(-0.19, 0.12, 0.08), Vector3(0.31, 0.22, 0.42), Color(0.23, 0.15, 0.10))
    _box(model, "Right boot", Vector3(0.19, 0.12, 0.08), Vector3(0.31, 0.22, 0.42), Color(0.23, 0.15, 0.10))
    var left_arm := _box(model, "Left sleeve", Vector3(-0.49, 1.18, 0), Vector3(0.24, 0.78, 0.29), tunic)
    left_arm.rotation.z = -0.12
    var right_arm := _box(model, "Right sleeve", Vector3(0.49, 1.18, 0), Vector3(0.24, 0.78, 0.29), tunic)
    right_arm.rotation.z = 0.12
    _sphere(model, "Head", Vector3(0, 1.93, 0), Vector3(0.53, 0.62, 0.48), skin)
    _sphere(model, "Hair", Vector3(0, 2.13, -0.035), Vector3(0.56, 0.34, 0.52), hair)
    _sphere(model, "Left eye", Vector3(-0.12, 1.98, 0.226), Vector3(0.055, 0.065, 0.04), Color(0.08, 0.07, 0.06))
    _sphere(model, "Right eye", Vector3(0.12, 1.98, 0.226), Vector3(0.055, 0.065, 0.04), Color(0.08, 0.07, 0.06))


func _add_villager(person_name: String, dialogue: String, pos: Vector3, tunic: Color, hair: Color, skin: Color = Color(0.84, 0.64, 0.48)) -> void:
    var villager := Node3D.new()
    villager.name = person_name.replace(" ", "")
    villager.position = pos
    var spawn_look := Vector3(0.0, 0.0, 13.0) - pos
    spawn_look.y = 0.0
    if spawn_look.length_squared() > 0.001:
        # Start each villager facing the player spawn, giving the village varied orientations.
        villager.rotation.y = atan2(spawn_look.x, spawn_look.z)
    villager.add_to_group("villagers")
    villager.set_meta("talk_name", person_name)
    villager.set_meta("talk_text", dialogue)
    add_child(villager)
    _make_person(villager, skin, tunic, Color(0.25, 0.27, 0.31), hair, 0.92)


func _build_villagers() -> void:
    _add_villager("Mara the Innkeeper", "Welcome to Pinebrook! The village square is the heart of our home.", Vector3(-2.2, 0, -6.0), Color(0.62, 0.26, 0.22), Color(0.28, 0.14, 0.08))
    _add_villager("Bram the Guard", "The roads are quiet today. Stay on the marked paths, traveler.", Vector3(3.2, 0, 4.2), Color(0.25, 0.38, 0.58), Color(0.38, 0.25, 0.15))
    _add_villager("Elin the Herbalist", "I gather herbs beyond the old trees. The green hills are full of secrets.", Vector3(-8.2, 0, 8.6), Color(0.38, 0.55, 0.31), Color(0.72, 0.55, 0.24))
    _add_villager("Tovin the Merchant", "Take a look at the market stall. We trade fairly in Pinebrook.", Vector3(8.2, 0, 1.6), Color(0.65, 0.43, 0.20), Color(0.23, 0.15, 0.10), Color(0.63, 0.43, 0.30))


func _build_player() -> void:
    var player := CharacterBody3D.new()
    player.name = "Player"
    player.set_script(PLAYER_SCRIPT)
    player.position = Vector3(0, 0.05, 13.0)
    add_child(player)


func _build_hud() -> void:
    var layer := CanvasLayer.new()
    layer.name = "HUD"
    add_child(layer)

    var root := Control.new()
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layer.add_child(root)

    var title := Label.new()
    title.text = "PINEBROOK  |  THE FIRST DAY"
    title.position = Vector2(24, 20)
    title.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
    title.add_theme_font_size_override("font_size", 22)
    root.add_child(title)

    var subtitle := Label.new()
    subtitle.text = "A quiet polygon village at the edge of the green hills"
    subtitle.position = Vector2(26, 52)
    subtitle.add_theme_color_override("font_color", Color(0.91, 0.94, 0.87))
    subtitle.add_theme_font_size_override("font_size", 14)
    root.add_child(subtitle)

    var panel := PanelContainer.new()
    panel.anchor_left = 0.5
    panel.anchor_right = 0.5
    panel.anchor_top = 1.0
    panel.anchor_bottom = 1.0
    panel.offset_left = -390
    panel.offset_right = 390
    panel.offset_top = -92
    panel.offset_bottom = -24
    root.add_child(panel)

    _dialog_label = Label.new()
    _dialog_label.text = "WASD / arrows: move    Mouse: look    Shift: run    Space: jump    E: talk"
    _dialog_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _dialog_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    _dialog_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _dialog_label.add_theme_color_override("font_color", Color(0.96, 0.94, 0.86))
    _dialog_label.add_theme_font_size_override("font_size", 15)
    panel.add_child(_dialog_label)

    var crosshair := Label.new()
    crosshair.text = "+"
    crosshair.anchor_left = 0.5
    crosshair.anchor_right = 0.5
    crosshair.anchor_top = 0.5
    crosshair.anchor_bottom = 0.5
    crosshair.offset_left = -7
    crosshair.offset_right = 7
    crosshair.offset_top = -15
    crosshair.offset_bottom = 15
    crosshair.add_theme_color_override("font_color", Color(1, 1, 1, 0.72))
    crosshair.add_theme_font_size_override("font_size", 22)
    root.add_child(crosshair)
    _build_audio_controls(root)
    _build_quit_button(root)



func _build_audio_controls(root: Control) -> void:
    var panel := PanelContainer.new()
    panel.name = "AudioOptions"
    panel.position = Vector2(22.0, 86.0)
    panel.custom_minimum_size = Vector2(270.0, 0.0)
    root.add_child(panel)

    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 3)
    panel.add_child(column)

    var heading := Label.new()
    heading.text = "오디오 설정  /  AUDIO"
    heading.add_theme_font_size_override("font_size", 14)
    column.add_child(heading)

    var master_value := 0.80
    var bgm_value := 0.55
    var sfx_value := 0.80
    if _audio_manager:
        master_value = float(_audio_manager.get("master_volume"))
        bgm_value = float(_audio_manager.get("bgm_volume"))
        sfx_value = float(_audio_manager.get("sfx_volume"))

    _add_volume_row(column, "전체", master_value, Callable(self, "_on_master_volume_changed"))
    _add_volume_row(column, "BGM", bgm_value, Callable(self, "_on_bgm_volume_changed"))
    _add_volume_row(column, "효과음", sfx_value, Callable(self, "_on_sfx_volume_changed"))


func _add_volume_row(parent: VBoxContainer, caption: String, initial_value: float, callback: Callable) -> void:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 6)
    parent.add_child(row)

    var label := Label.new()
    label.text = caption
    label.custom_minimum_size = Vector2(47.0, 0.0)
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    row.add_child(label)

    var slider := HSlider.new()
    slider.min_value = 0.0
    slider.max_value = 100.0
    slider.step = 1.0
    slider.value = clampf(initial_value * 100.0, 0.0, 100.0)
    slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    slider.custom_minimum_size = Vector2(130.0, 18.0)
    row.add_child(slider)

    var percent := Label.new()
    percent.text = "%d%%" % int(round(slider.value))
    percent.custom_minimum_size = Vector2(36.0, 0.0)
    percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    percent.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    row.add_child(percent)

    slider.value_changed.connect(func(value: float) -> void:
        percent.text = "%d%%" % int(round(value))
        callback.call(value / 100.0)
    )


func _on_master_volume_changed(value: float) -> void:
    if _audio_manager:
        _audio_manager.call("set_master_volume", value)


func _on_bgm_volume_changed(value: float) -> void:
    if _audio_manager:
        _audio_manager.call("set_bgm_volume", value)


func _on_sfx_volume_changed(value: float) -> void:
    if _audio_manager:
        _audio_manager.call("set_sfx_volume", value)


func _build_quit_button(root: Control) -> void:
    _quit_dialog = ConfirmationDialog.new()
    _quit_dialog.title = "게임 종료"
    _quit_dialog.dialog_text = "Pinebrook을 종료하시겠습니까?"
    _quit_dialog.confirmed.connect(_quit_game)
    root.add_child(_quit_dialog)

    var button := Button.new()
    button.name = "QuitButton"
    button.text = "게임 종료"
    button.anchor_left = 1.0
    button.anchor_right = 1.0
    button.anchor_top = 0.0
    button.anchor_bottom = 0.0
    button.offset_left = -116.0
    button.offset_right = -18.0
    button.offset_top = 138.0
    button.offset_bottom = 178.0
    button.pressed.connect(_on_quit_button_pressed)
    root.add_child(button)


func _on_quit_button_pressed() -> void:
    if _quit_dialog:
        _quit_dialog.popup_centered()


func _quit_game() -> void:
    get_tree().quit()
