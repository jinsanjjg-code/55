extends Node3D

const RIVER_SHADER = preload("res://shaders/river_water.gdshader")

enum Weather {
    CLEAR,
    CLOUDY,
    RAIN,
    STORM,
    SNOW,
    FOG
}

const WEATHER_LABELS := [
    "맑음 · Clear",
    "흐림 · Cloudy",
    "비 · Rain",
    "폭풍 · Storm",
    "눈 · Snow",
    "안개 · Fog"
]

const RIVER_CENTER_X := 24.0

var _world: WorldEnvironment
var _environment: Environment
var _sky_material: ProceduralSkyMaterial
var _sun: DirectionalLight3D
var _rain: GPUParticles3D
var _snow: GPUParticles3D
var _river_spray: GPUParticles3D
var _mist: GPUParticles3D
var _cloud_groups: Array[Node3D] = []
var _weather_option: OptionButton
var _weather_status: Label
var _current_weather: int = Weather.CLEAR
var _lightning: OmniLight3D
var _lightning_wait := 8.0
var _lightning_flash := 0.0
var _cloud_clock := 0.0


func _ready() -> void:
    _world = get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
    _sun = get_parent().get_node_or_null("PolygonSun") as DirectionalLight3D
    if _world:
        _environment = _world.environment
        if _environment and _environment.sky:
            _sky_material = _environment.sky.sky_material as ProceduralSkyMaterial
    _build_river()
    _build_bridge()
    _build_clouds()
    _build_particles()
    _build_lightning()
    _build_weather_ui()
    apply_weather(Weather.CLEAR)


func _process(delta: float) -> void:
    _cloud_clock += delta
    for i in range(_cloud_groups.size()):
        var cloud := _cloud_groups[i]
        cloud.position.x += delta * (0.28 + float(i % 3) * 0.12)
        if cloud.position.x > 58.0:
            cloud.position.x = -58.0

    var player := get_parent().get_node_or_null("Player") as Node3D
    if player:
        if _rain:
            _rain.global_position = player.global_position + Vector3(0, 13.0, 0)
        if _snow:
            _snow.global_position = player.global_position + Vector3(0, 11.0, 0)
        if _mist:
            _mist.global_position = player.global_position + Vector3(0, 1.1, 0)

    if _current_weather == Weather.STORM and _lightning:
        _lightning_wait -= delta
        if _lightning_flash > 0.0:
            _lightning_flash -= delta
            if _lightning_flash <= 0.0:
                _lightning.visible = false
        elif _lightning_wait <= 0.0:
            _lightning.visible = true
            _lightning_flash = 0.13
            _lightning_wait = randf_range(5.0, 12.0)


func apply_weather(weather_index: int) -> void:
    _current_weather = clampi(weather_index, Weather.CLEAR, Weather.FOG)
    if _weather_option and _weather_option.selected != _current_weather:
        _weather_option.select(_current_weather)

    var sky_top := Color(0.20, 0.43, 0.76)
    var sky_horizon := Color(0.72, 0.84, 0.95)
    var ground_horizon := Color(0.55, 0.62, 0.48)
    var ambient := Color(0.72, 0.78, 0.88)
    var ambient_energy := 0.68
    var sun_color := Color(1.0, 0.91, 0.76)
    var sun_energy := 1.25
    var fog_color := Color(0.55, 0.64, 0.72)
    var fog_density := 0.0
    var cloud_color := Color(0.94, 0.96, 1.0)
    var cloud_visibility := 0.20

    match _current_weather:
        Weather.CLEAR:
            pass
        Weather.CLOUDY:
            sky_top = Color(0.28, 0.36, 0.48)
            sky_horizon = Color(0.65, 0.69, 0.72)
            ground_horizon = Color(0.43, 0.49, 0.42)
            ambient = Color(0.65, 0.69, 0.75)
            ambient_energy = 0.58
            sun_color = Color(0.82, 0.86, 0.91)
            sun_energy = 0.72
            cloud_color = Color(0.57, 0.62, 0.69)
            cloud_visibility = 0.88
        Weather.RAIN:
            sky_top = Color(0.13, 0.20, 0.31)
            sky_horizon = Color(0.38, 0.45, 0.53)
            ground_horizon = Color(0.34, 0.40, 0.36)
            ambient = Color(0.48, 0.56, 0.67)
            ambient_energy = 0.42
            sun_color = Color(0.70, 0.77, 0.88)
            sun_energy = 0.45
            fog_color = Color(0.43, 0.51, 0.60)
            fog_density = 0.006
            cloud_color = Color(0.42, 0.48, 0.56)
            cloud_visibility = 1.0
        Weather.STORM:
            sky_top = Color(0.045, 0.065, 0.11)
            sky_horizon = Color(0.20, 0.24, 0.31)
            ground_horizon = Color(0.23, 0.28, 0.27)
            ambient = Color(0.32, 0.39, 0.51)
            ambient_energy = 0.32
            sun_color = Color(0.58, 0.66, 0.82)
            sun_energy = 0.22
            fog_color = Color(0.28, 0.34, 0.45)
            fog_density = 0.014
            cloud_color = Color(0.25, 0.29, 0.38)
            cloud_visibility = 1.0
        Weather.SNOW:
            sky_top = Color(0.43, 0.56, 0.73)
            sky_horizon = Color(0.79, 0.86, 0.93)
            ground_horizon = Color(0.67, 0.72, 0.72)
            ambient = Color(0.78, 0.84, 0.92)
            ambient_energy = 0.72
            sun_color = Color(0.88, 0.92, 1.0)
            sun_energy = 0.82
            fog_color = Color(0.75, 0.82, 0.90)
            fog_density = 0.003
            cloud_color = Color(0.78, 0.84, 0.91)
            cloud_visibility = 0.78
        Weather.FOG:
            sky_top = Color(0.54, 0.61, 0.67)
            sky_horizon = Color(0.73, 0.77, 0.78)
            ground_horizon = Color(0.56, 0.61, 0.57)
            ambient = Color(0.70, 0.74, 0.76)
            ambient_energy = 0.62
            sun_color = Color(0.78, 0.81, 0.83)
            sun_energy = 0.52
            fog_color = Color(0.72, 0.77, 0.78)
            fog_density = 0.036
            cloud_color = Color(0.78, 0.82, 0.83)
            cloud_visibility = 0.35

    if _sky_material:
        _sky_material.sky_top_color = sky_top
        _sky_material.sky_horizon_color = sky_horizon
        _sky_material.ground_horizon_color = ground_horizon
        _sky_material.ground_bottom_color = ground_horizon.darkened(0.35)
        _sky_material.sky_energy_multiplier = 1.0 if _current_weather == Weather.CLEAR else 0.85

    if _environment:
        _environment.ambient_light_color = ambient
        _environment.ambient_light_energy = ambient_energy
        _environment.fog_enabled = fog_density > 0.0
        _environment.fog_light_color = fog_color
        _environment.fog_density = fog_density
        _environment.fog_sky_affect = 0.65 if _current_weather == Weather.FOG else 0.25

    if _sun:
        _sun.light_color = sun_color
        _sun.light_energy = sun_energy

    for cloud in _cloud_groups:
        cloud.visible = cloud_visibility > 0.05
        for mesh in cloud.get_children():
            if mesh is MeshInstance3D and mesh.material_override is StandardMaterial3D:
                (mesh.material_override as StandardMaterial3D).albedo_color = cloud_color

    if _rain:
        _rain.emitting = _current_weather == Weather.RAIN or _current_weather == Weather.STORM
        if _rain.emitting:
            _rain.restart()
    if _snow:
        _snow.emitting = _current_weather == Weather.SNOW
        if _snow.emitting:
            _snow.restart()
    if _mist:
        _mist.emitting = _current_weather == Weather.FOG
        if _mist.emitting:
            _mist.restart()
    if _river_spray:
        _river_spray.emitting = _current_weather == Weather.RAIN or _current_weather == Weather.STORM

    if _lightning:
        _lightning.visible = false
    _lightning_wait = randf_range(5.0, 11.0)
    _lightning_flash = 0.0

    if _weather_status:
        _weather_status.text = "현재 기상: " + WEATHER_LABELS[_current_weather]


func _on_weather_selected(index: int) -> void:
    apply_weather(index)


func _build_weather_ui() -> void:
    var layer := CanvasLayer.new()
    layer.name = "WeatherControls"
    layer.layer = 5
    add_child(layer)

    var panel := PanelContainer.new()
    panel.name = "WeatherPanel"
    panel.anchor_left = 1.0
    panel.anchor_right = 1.0
    panel.anchor_top = 0.0
    panel.anchor_bottom = 0.0
    panel.offset_left = -270.0
    panel.offset_right = -18.0
    panel.offset_top = 18.0
    panel.offset_bottom = 125.0
    layer.add_child(panel)

    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 5)
    panel.add_child(column)

    var heading := Label.new()
    heading.text = "기상 선택  /  WEATHER"
    heading.add_theme_font_size_override("font_size", 15)
    column.add_child(heading)

    _weather_option = OptionButton.new()
    _weather_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for label in WEATHER_LABELS:
        _weather_option.add_item(label)
    _weather_option.item_selected.connect(_on_weather_selected)
    column.add_child(_weather_option)

    _weather_status = Label.new()
    _weather_status.text = "현재 기상: 맑음 · Clear"
    _weather_status.add_theme_font_size_override("font_size", 12)
    column.add_child(_weather_status)


func _build_clouds() -> void:
    var cloud_specs := [
        [Vector3(-38, 18, -38), 0.75],
        [Vector3(-15, 21, -30), 0.90],
        [Vector3(10, 19, -42), 0.72],
        [Vector3(38, 22, -25), 1.0],
        [Vector3(-44, 20, 12), 0.82],
        [Vector3(-8, 23, 36), 0.94],
        [Vector3(25, 19, 31), 0.78],
        [Vector3(48, 21, 5), 0.88]
    ]
    for spec in cloud_specs:
        var cloud := Node3D.new()
        cloud.name = "LowPolygonCloud"
        cloud.position = spec[0]
        cloud.scale = Vector3.ONE * float(spec[1])
        add_child(cloud)
        _cloud_lobe(cloud, Vector3(-1.2, 0, 0), Vector3(2.8, 1.5, 1.8))
        _cloud_lobe(cloud, Vector3(0.4, 0.55, 0.15), Vector3(3.2, 2.0, 2.0))
        _cloud_lobe(cloud, Vector3(2.1, 0.05, -0.1), Vector3(2.5, 1.35, 1.7))
        _cloud_groups.append(cloud)


func _cloud_lobe(parent: Node3D, offset: Vector3, dimensions: Vector3) -> void:
    var mesh := MeshInstance3D.new()
    mesh.name = "CloudPolygon"
    var sphere := SphereMesh.new()
    sphere.radial_segments = 7
    sphere.rings = 4
    mesh.mesh = sphere
    mesh.position = offset
    mesh.scale = dimensions
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.94, 0.96, 1.0)
    material.roughness = 1.0
    mesh.material_override = material
    parent.add_child(mesh)


func _build_particles() -> void:
    _rain = _make_weather_particles(
        "RainParticles",
        1450,
        2.6,
        Vector3(18, 5, 18),
        Vector3(-0.20, -1.0, 0.0),
        19.0,
        26.0,
        Vector3(0, -9.8, 0),
        Color(0.64, 0.78, 0.96, 0.78),
        _rain_mesh(),
        true
    )

    _snow = _make_weather_particles(
        "SnowParticles",
        560,
        7.5,
        Vector3(18, 5, 18),
        Vector3(-0.10, -1.0, 0.0),
        1.2,
        2.3,
        Vector3(0, -1.0, 0),
        Color(0.96, 0.98, 1.0, 0.96),
        _snow_mesh(),
        false
    )
    var snow_process := _snow.process_material as ParticleProcessMaterial
    snow_process.turbulence_enabled = true
    snow_process.turbulence_noise_scale = 1.7
    snow_process.turbulence_influence_min = 0.15
    snow_process.turbulence_influence_max = 0.45
    snow_process.turbulence_noise_speed = Vector3(0.08, 0.0, 0.04)

    _mist = _make_weather_particles(
        "GroundMistParticles",
        42,
        10.0,
        Vector3(18, 1.4, 18),
        Vector3(1, 0.0, 0.15),
        0.10,
        0.28,
        Vector3(0, 0.03, 0),
        Color(0.78, 0.84, 0.86, 0.16),
        _mist_mesh(),
        false
    )
    _mist.visibility_aabb = AABB(Vector3(-22, -5, -22), Vector3(44, 14, 44))

    _river_spray = _make_weather_particles(
        "RiverSprayParticles",
        115,
        1.2,
        Vector3(2.2, 0.15, 42),
        Vector3(0, 1.0, 0),
        0.55,
        1.4,
        Vector3(0, -3.5, 0),
        Color(0.76, 0.90, 1.0, 0.65),
        _snow_mesh(),
        false
    )
    _river_spray.position = Vector3(RIVER_CENTER_X, 0.30, 0)
    _river_spray.visibility_aabb = AABB(Vector3(-5, -2, -48), Vector3(10, 5, 96))
    _river_spray.emitting = false


func _make_weather_particles(
    particle_name: String,
    count: int,
    particle_lifetime: float,
    box_extents: Vector3,
    particle_direction: Vector3,
    velocity_min: float,
    velocity_max: float,
    particle_gravity: Vector3,
    particle_color: Color,
    draw_mesh: Mesh,
    align_to_velocity: bool
) -> GPUParticles3D:
    var particles := GPUParticles3D.new()
    particles.name = particle_name
    particles.amount = count
    particles.lifetime = particle_lifetime
    particles.emitting = false
    particles.local_coords = true
    particles.visibility_aabb = AABB(Vector3(-22, -20, -22), Vector3(44, 42, 44))

    var process := ParticleProcessMaterial.new()
    process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
    process.emission_box_extents = box_extents
    process.direction = particle_direction
    process.spread = 7.0
    process.initial_velocity_min = velocity_min
    process.initial_velocity_max = velocity_max
    process.gravity = particle_gravity
    process.color = particle_color
    process.scale_min = 0.75
    process.scale_max = 1.25
    process.lifetime_randomness = 0.22
    if align_to_velocity:
        process.particle_flag_align_y = true

    particles.process_material = process
    particles.draw_passes = 1
    particles.draw_pass_1 = draw_mesh
    add_child(particles)
    return particles


func _rain_mesh() -> QuadMesh:
    var mesh := QuadMesh.new()
    mesh.size = Vector2(0.035, 0.72)
    var material := StandardMaterial3D.new()
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    material.albedo_color = Color(0.72, 0.84, 1.0, 0.80)
    material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
    mesh.material = material
    return mesh


func _snow_mesh() -> SphereMesh:
    var mesh := SphereMesh.new()
    mesh.radius = 0.095
    mesh.height = 0.19
    mesh.radial_segments = 6
    mesh.rings = 3
    var material := StandardMaterial3D.new()
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.albedo_color = Color(0.94, 0.98, 1.0)
    mesh.material = material
    return mesh


func _mist_mesh() -> SphereMesh:
    var mesh := SphereMesh.new()
    mesh.radius = 0.5
    mesh.height = 1.0
    mesh.radial_segments = 7
    mesh.rings = 4
    var material := StandardMaterial3D.new()
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    material.albedo_color = Color(0.82, 0.88, 0.90, 0.13)
    mesh.material = material
    return mesh


func _build_lightning() -> void:
    _lightning = OmniLight3D.new()
    _lightning.name = "StormLightningFlash"
    _lightning.position = Vector3(0, 28, -12)
    _lightning.light_color = Color(0.72, 0.82, 1.0)
    _lightning.light_energy = 7.0
    _lightning.omni_range = 88.0
    _lightning.visible = false
    add_child(_lightning)


func _build_river() -> void:
    var river_bed := _build_river_bed()
    add_child(river_bed)

    var water := MeshInstance3D.new()
    water.name = "AnimatedRiverWater"
    water.mesh = _build_water_mesh()
    var water_material := ShaderMaterial.new()
    water_material.shader = RIVER_SHADER
    water.material_override = water_material
    water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(water)

    var left_bank := _build_bank_mesh(-1.0)
    left_bank.name = "LeftRiverBank"
    add_child(left_bank)
    var right_bank := _build_bank_mesh(1.0)
    right_bank.name = "RightRiverBank"
    add_child(right_bank)

    for i in range(36):
        var z := -43.0 + float(i) * 2.45
        var center_x := _river_center(z)
        _add_bank_reed(Vector3(center_x - 5.0, 0.0, z), i)
        _add_bank_reed(Vector3(center_x + 5.0, 0.0, z + 0.8), i + 17)


func _river_center(z: float) -> float:
    return RIVER_CENTER_X + sin(z * 0.105) * 2.25 + sin(z * 0.037) * 1.35


func _build_river_bed() -> MeshInstance3D:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var sections := 50
    for i in range(sections):
        var z0 := -50.0 + float(i) * 2.0
        var z1 := z0 + 2.0
        var c0 := _river_center(z0)
        var c1 := _river_center(z1)
        var l0 := Vector3(c0 - 4.9, 0.018, z0)
        var r0 := Vector3(c0 + 4.9, 0.018, z0)
        var l1 := Vector3(c1 - 4.9, 0.018, z1)
        var r1 := Vector3(c1 + 4.9, 0.018, z1)
        _add_tri(tool, l0, l1, r0)
        _add_tri(tool, r0, l1, r1)
    tool.generate_normals()
    var mesh := MeshInstance3D.new()
    mesh.name = "DarkRiverBed"
    mesh.mesh = tool.commit()
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.24, 0.31, 0.29)
    material.roughness = 1.0
    mesh.material_override = material
    return mesh


func _build_water_mesh() -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var sections := 50
    for i in range(sections):
        var z0 := -50.0 + float(i) * 2.0
        var z1 := z0 + 2.0
        var c0 := _river_center(z0)
        var c1 := _river_center(z1)
        var l0 := Vector3(c0 - 2.55, 0.20, z0)
        var r0 := Vector3(c0 + 2.55, 0.20, z0)
        var l1 := Vector3(c1 - 2.55, 0.20, z1)
        var r1 := Vector3(c1 + 2.55, 0.20, z1)

        tool.set_uv(Vector2(0.0, float(i) * 0.12))
        tool.add_vertex(l0)
        tool.set_uv(Vector2(0.0, float(i + 1) * 0.12))
        tool.add_vertex(l1)
        tool.set_uv(Vector2(1.0, float(i) * 0.12))
        tool.add_vertex(r0)

        tool.set_uv(Vector2(1.0, float(i) * 0.12))
        tool.add_vertex(r0)
        tool.set_uv(Vector2(0.0, float(i + 1) * 0.12))
        tool.add_vertex(l1)
        tool.set_uv(Vector2(1.0, float(i + 1) * 0.12))
        tool.add_vertex(r1)

    tool.generate_normals()
    return tool.commit()


func _build_bank_mesh(side: float) -> MeshInstance3D:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var sections := 50
    for i in range(sections):
        var z0 := -50.0 + float(i) * 2.0
        var z1 := z0 + 2.0
        var c0 := _river_center(z0)
        var c1 := _river_center(z1)
        var inner0 := Vector3(c0 + side * 2.55, 0.045, z0)
        var outer0 := Vector3(c0 + side * 5.0, 0.035, z0)
        var inner1 := Vector3(c1 + side * 2.55, 0.045, z1)
        var outer1 := Vector3(c1 + side * 5.0, 0.035, z1)
        _add_tri(tool, inner0, inner1, outer0)
        _add_tri(tool, outer0, inner1, outer1)
    tool.generate_normals()

    var bank := MeshInstance3D.new()
    bank.mesh = tool.commit()
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.48, 0.43, 0.32)
    material.roughness = 1.0
    bank.material_override = material
    return bank


func _add_tri(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
    tool.add_vertex(a)
    tool.add_vertex(b)
    tool.add_vertex(c)


func _add_bank_reed(position: Vector3, variant: int) -> void:
    var reed := MeshInstance3D.new()
    reed.name = "PolygonRiverReed"
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var height := 0.45 + float(variant % 4) * 0.12
    var lean := 0.18 + float(variant % 3) * 0.08
    var base := Vector3.ZERO
    var tip := Vector3(lean, height, 0)
    var left := Vector3(-0.09, height * 0.35, 0)
    var right := Vector3(0.09, height * 0.35, 0)
    _add_tri(tool, base, left, tip)
    _add_tri(tool, right, base, tip)
    tool.generate_normals()
    reed.mesh = tool.commit()
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.32, 0.48 + float(variant % 3) * 0.06, 0.24)
    material.roughness = 1.0
    reed.material_override = material
    reed.position = position
    add_child(reed)


func _build_bridge() -> void:
    var bridge := Node3D.new()
    bridge.name = "WoodenRiverBridge"
    bridge.position = Vector3(RIVER_CENTER_X, 0.0, 0.0)
    add_child(bridge)

    for i in range(11):
        var plank := MeshInstance3D.new()
        plank.name = "BridgeDeckPlank"
        var box := BoxMesh.new()
        box.size = Vector3(0.88, 0.20, 4.6)
        plank.mesh = box
        plank.position = Vector3(-4.55 + float(i) * 0.91, 0.28, 0)
        var material := StandardMaterial3D.new()
        material.albedo_color = Color(0.42 + float(i % 3) * 0.035, 0.27, 0.15)
        material.roughness = 0.96
        plank.material_override = material
        bridge.add_child(plank)

    for side_index in range(2):
        var side: float = -1.0 if side_index == 0 else 1.0
        for post_index in range(3):
            var x: float = -4.5 + float(post_index) * 4.5
            var post := MeshInstance3D.new()
            post.name = "BridgeRailPost"
            var post_mesh := BoxMesh.new()
            post_mesh.size = Vector3(0.22, 1.0, 0.22)
            post.mesh = post_mesh
            post.position = Vector3(x, 0.78, side * 2.12)
            post.material_override = _material(Color(0.29, 0.18, 0.11))
            bridge.add_child(post)

        var rail := MeshInstance3D.new()
        rail.name = "BridgeHandRail"
        var rail_mesh := BoxMesh.new()
        rail_mesh.size = Vector3(9.4, 0.18, 0.18)
        rail.mesh = rail_mesh
        rail.position = Vector3(0, 1.18, side * 2.12)
        rail.material_override = _material(Color(0.36, 0.22, 0.12))
        bridge.add_child(rail)

    var collision_body := StaticBody3D.new()
    collision_body.name = "BridgeCollision"
    collision_body.position = Vector3(0, 0.28, 0)
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(10.0, 0.20, 4.6)
    collision.shape = shape
    collision_body.add_child(collision)
    bridge.add_child(collision_body)


func _material(tint: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = tint
    material.roughness = 0.95
    return material
