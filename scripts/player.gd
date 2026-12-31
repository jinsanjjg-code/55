extends CharacterBody3D

const WALK_SPEED := 5.2
const RUN_SPEED := 8.2
const JUMP_VELOCITY := 5.2
const MOUSE_SENSITIVITY := 0.0027

var _camera_pivot: Node3D
var _camera_pitch := -0.24
var _camera_yaw := 0.0
var _talk_cooldown := 0.0
var _footstep_timer := 0.0
var _walk_phase := 0.0
var _character_model: Node3D
var _left_leg_pivot: Node3D
var _right_leg_pivot: Node3D
var _left_arm_pivot: Node3D
var _right_arm_pivot: Node3D

const BODY_TURN_SPEED := 12.0


func _ready() -> void:
    name = "Player"
    collision_layer = 1
    collision_mask = 1
    _create_collision()
    _create_character_model()
    _create_camera()
    _configure_input()


func _create_collision() -> void:
    var collision := CollisionShape3D.new()
    collision.name = "CapsuleCollision"
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.38
    capsule.height = 1.8
    collision.shape = capsule
    collision.position.y = 0.9
    add_child(collision)


func _make_material(tint: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = tint
    material.roughness = 0.9
    return material


func _add_box(parent: Node3D, item_name: String, pos: Vector3, dimensions: Vector3, tint: Color) -> MeshInstance3D:
    var item := MeshInstance3D.new()
    item.name = item_name
    var shape := BoxMesh.new()
    shape.size = dimensions
    item.mesh = shape
    item.position = pos
    item.material_override = _make_material(tint)
    parent.add_child(item)
    return item


func _add_sphere(parent: Node3D, item_name: String, pos: Vector3, dimensions: Vector3, tint: Color) -> MeshInstance3D:
    var item := MeshInstance3D.new()
    item.name = item_name
    var shape := SphereMesh.new()
    shape.radius = 0.5
    shape.height = 1.0
    shape.radial_segments = 7
    shape.rings = 4
    item.mesh = shape
    item.position = pos
    item.scale = dimensions
    item.material_override = _make_material(tint)
    parent.add_child(item)
    return item


func _create_character_model() -> void:
    _character_model = Node3D.new()
    _character_model.name = "PolygonHero"
    # The face and eyes are built toward local +Z; begin by facing the world -Z direction.
    _character_model.rotation.y = PI
    add_child(_character_model)

    _add_box(_character_model, "Jacket", Vector3(0, 1.18, 0), Vector3(0.76, 0.95, 0.44), Color(0.20, 0.36, 0.62))
    _add_box(_character_model, "Leather belt", Vector3(0, 0.88, 0), Vector3(0.79, 0.12, 0.47), Color(0.24, 0.15, 0.09))

    # Pivot the legs at the hips so they swing naturally while walking or running.
    _left_leg_pivot = Node3D.new()
    _left_leg_pivot.position = Vector3(-0.20, 0.83, 0)
    _character_model.add_child(_left_leg_pivot)
    _add_box(_left_leg_pivot, "Left trouser leg", Vector3(0, -0.39, 0), Vector3(0.27, 0.78, 0.31), Color(0.25, 0.26, 0.31))
    _add_box(_left_leg_pivot, "Left boot", Vector3(0, -0.70, 0.08), Vector3(0.32, 0.22, 0.43), Color(0.20, 0.13, 0.08))

    _right_leg_pivot = Node3D.new()
    _right_leg_pivot.position = Vector3(0.20, 0.83, 0)
    _character_model.add_child(_right_leg_pivot)
    _add_box(_right_leg_pivot, "Right trouser leg", Vector3(0, -0.39, 0), Vector3(0.27, 0.78, 0.31), Color(0.25, 0.26, 0.31))
    _add_box(_right_leg_pivot, "Right boot", Vector3(0, -0.70, 0.08), Vector3(0.32, 0.22, 0.43), Color(0.20, 0.13, 0.08))

    # Swing the arms opposite to the legs to give the hero a readable walk cycle.
    _left_arm_pivot = Node3D.new()
    _left_arm_pivot.position = Vector3(-0.51, 1.57, 0)
    _character_model.add_child(_left_arm_pivot)
    var left_arm := _add_box(_left_arm_pivot, "Left sleeve", Vector3(0, -0.37, 0), Vector3(0.24, 0.79, 0.29), Color(0.20, 0.36, 0.62))
    left_arm.rotation.z = -0.1

    _right_arm_pivot = Node3D.new()
    _right_arm_pivot.position = Vector3(0.51, 1.57, 0)
    _character_model.add_child(_right_arm_pivot)
    var right_arm := _add_box(_right_arm_pivot, "Right sleeve", Vector3(0, -0.37, 0), Vector3(0.24, 0.79, 0.29), Color(0.20, 0.36, 0.62))
    right_arm.rotation.z = 0.1

    _add_sphere(_character_model, "Face", Vector3(0, 1.94, 0), Vector3(0.54, 0.63, 0.48), Color(0.86, 0.66, 0.50))
    _add_sphere(_character_model, "Hair", Vector3(0, 2.15, -0.04), Vector3(0.57, 0.34, 0.53), Color(0.22, 0.14, 0.09))
    _add_sphere(_character_model, "Left eye", Vector3(-0.12, 1.99, 0.23), Vector3(0.055, 0.065, 0.04), Color(0.06, 0.05, 0.04))
    _add_sphere(_character_model, "Right eye", Vector3(0.12, 1.99, 0.23), Vector3(0.055, 0.065, 0.04), Color(0.06, 0.05, 0.04))


func _set_walk_pose(swing: float) -> void:
    if _left_leg_pivot:
        _left_leg_pivot.rotation.x = swing
    if _right_leg_pivot:
        _right_leg_pivot.rotation.x = -swing
    if _left_arm_pivot:
        _left_arm_pivot.rotation.x = -swing * 0.55
    if _right_arm_pivot:
        _right_arm_pivot.rotation.x = swing * 0.55


func _relax_walk_pose(delta: float) -> void:
    var blend := minf(1.0, delta * 6.0)
    if _left_leg_pivot:
        _left_leg_pivot.rotation.x = lerpf(_left_leg_pivot.rotation.x, 0.0, blend)
    if _right_leg_pivot:
        _right_leg_pivot.rotation.x = lerpf(_right_leg_pivot.rotation.x, 0.0, blend)
    if _left_arm_pivot:
        _left_arm_pivot.rotation.x = lerpf(_left_arm_pivot.rotation.x, 0.0, blend)
    if _right_arm_pivot:
        _right_arm_pivot.rotation.x = lerpf(_right_arm_pivot.rotation.x, 0.0, blend)

func _create_camera() -> void:
    _camera_pivot = Node3D.new()
    _camera_pivot.name = "CameraPivot"
    _camera_pivot.position = Vector3(0, 1.58, 0)
    _camera_pivot.rotation.x = _camera_pitch
    add_child(_camera_pivot)
    var arm := SpringArm3D.new()
    arm.name = "CameraSpringArm"
    arm.spring_length = 5.8
    arm.margin = 0.2
    _camera_pivot.add_child(arm)
    var camera := Camera3D.new()
    camera.name = "ThirdPersonCamera"
    camera.current = true
    camera.fov = 70.0
    arm.add_child(camera)


func _add_key(action_name: StringName, keycode: Key) -> void:
    if not InputMap.has_action(action_name):
        InputMap.add_action(action_name)
    var key_event := InputEventKey.new()
    key_event.physical_keycode = keycode
    InputMap.action_add_event(action_name, key_event)


func _configure_input() -> void:
    _add_key(&"move_forward", KEY_W)
    _add_key(&"move_forward", KEY_UP)
    _add_key(&"move_back", KEY_S)
    _add_key(&"move_back", KEY_DOWN)
    _add_key(&"move_left", KEY_A)
    _add_key(&"move_left", KEY_LEFT)
    _add_key(&"move_right", KEY_D)
    _add_key(&"move_right", KEY_RIGHT)
    _add_key(&"interact", KEY_E)
    _add_key(&"jump", KEY_SPACE)
    _add_key(&"run", KEY_SHIFT)


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        # Mouse look rotates the camera rig, not the hero body. The body turns toward movement.
        _camera_yaw -= event.relative.x * MOUSE_SENSITIVITY
        _camera_pivot.rotation.y = _camera_yaw
        _camera_pitch = clampf(_camera_pitch - event.relative.y * MOUSE_SENSITIVITY, -1.0, 0.25)
        _camera_pivot.rotation.x = _camera_pitch
    elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
    elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
    _talk_cooldown = maxf(0.0, _talk_cooldown - delta)
    var input_vector := Input.get_vector("move_left", "move_right", "move_forward", "move_back")

    # Movement remains camera-relative, while the hero model turns independently.
    var camera_yaw_basis := Basis(Vector3.UP, _camera_yaw)
    var forward := -camera_yaw_basis.z
    var right := camera_yaw_basis.x
    var direction := (right * input_vector.x + forward * -input_vector.y).normalized()

    var is_running := Input.is_action_pressed("run")
    var speed := RUN_SPEED if is_running else WALK_SPEED
    if direction.length() > 0.01:
        velocity.x = direction.x * speed
        velocity.z = direction.z * speed
    else:
        velocity.x = move_toward(velocity.x, 0.0, WALK_SPEED * 7.0 * delta)
        velocity.z = move_toward(velocity.z, 0.0, WALK_SPEED * 7.0 * delta)

    if not is_on_floor():
        velocity.y -= float(ProjectSettings.get_setting("physics/3d/default_gravity")) * delta
    elif Input.is_action_just_pressed("jump"):
        velocity.y = JUMP_VELOCITY
        _play_sound("jump")

    move_and_slide()
    _update_facing_and_walk_cycle(delta, direction, input_vector.length() > 0.1, is_running)

    if is_on_floor() and input_vector.length() > 0.1:
        _footstep_timer -= delta
        if _footstep_timer <= 0.0:
            _play_sound("footstep")
            _footstep_timer = 0.38 if is_running else 0.56
    else:
        _footstep_timer = minf(_footstep_timer, 0.12)

    if Input.is_action_just_pressed("interact") and _talk_cooldown <= 0.0:
        _try_talk()


func _update_facing_and_walk_cycle(delta: float, input_direction: Vector3, has_input: bool, is_running: bool) -> void:
    var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
    var face_direction := horizontal_velocity
    if face_direction.length_squared() < 0.04:
        face_direction = input_direction

    var is_moving := horizontal_velocity.length() > 0.18 or has_input
    if is_moving and face_direction.length_squared() > 0.001:
        # The model's face points along local +Z, so this yaw faces the actual travel vector.
        var target_yaw := atan2(face_direction.x, face_direction.z)
        _character_model.rotation.y = lerp_angle(
            _character_model.rotation.y,
            target_yaw,
            minf(1.0, BODY_TURN_SPEED * delta)
        )

        _walk_phase = fposmod(_walk_phase + delta * (13.0 if is_running else 9.5), TAU)
        var swing_amount := 0.78 if is_running else 0.52
        _set_walk_pose(sin(_walk_phase) * swing_amount)
    else:
        _relax_walk_pose(delta)

func _try_talk() -> void:
    var nearest: Node3D
    var nearest_distance := 999.0
    for villager in get_tree().get_nodes_in_group("villagers"):
        if not villager is Node3D:
            continue
        var distance := global_position.distance_to(villager.global_position)
        if distance < nearest_distance:
            nearest_distance = distance
            nearest = villager
    var scene := get_tree().current_scene
    if nearest and nearest_distance <= 4.2:
        if scene and scene.has_method("show_dialog"):
            scene.show_dialog(str(nearest.get_meta("talk_name", "Villager")), str(nearest.get_meta("talk_text", "Hello, traveler.")))
            _talk_cooldown = 0.7
    elif nearest:
        if scene and scene.has_method("show_dialog"):
            scene.show_dialog("Pinebrook", "Move closer to a villager to speak.")
            _talk_cooldown = 1.0



func _play_sound(effect_name: String) -> void:
    var scene := get_tree().current_scene
    if scene and scene.has_method("play_sfx"):
        scene.call("play_sfx", effect_name)
