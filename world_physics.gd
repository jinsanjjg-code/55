extends Node
# Shared environment forces for every dynamic rigid body in the streamed world.
# RigidBody3D gravity/collision are handled by Godot; this layer adds water, wind and drag.

var world_root: Node

func setup(root: Node) -> void:
	world_root = root

func _physics_process(_delta: float) -> void:
	if world_root == null:
		return
	for body in get_tree().get_nodes_in_group("world_dynamic"):
		if not is_instance_valid(body) or not body is RigidBody3D:
			continue
		if body.freeze:
			continue
		_apply_environment(body)

func _apply_environment(body: RigidBody3D) -> void:
	var points: Array = body.get_meta("buoyancy_points", [Vector3.ZERO])
	if points.is_empty():
		points = [Vector3.ZERO]
	var total_buoyancy := 0.0
	var wet_points := 0
	var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	for local_point in points:
		var world_point: Vector3 = body.global_position + body.global_basis * Vector3(local_point)
		var water_level := -INF
		if world_root.has_method("water_surface_at"):
			water_level = world_root.water_surface_at(world_point)
		if water_level <= -1.0e20:
			continue
		var depth = water_level - world_point.y
		if depth < -0.18:
			continue
		var submersion = clampf((depth + 0.18) / 0.62, 0.0, 2.4)
		total_buoyancy += body.mass * gravity * submersion / float(points.size())
		wet_points += 1
	if wet_points > 0:
		body.apply_central_force(Vector3.UP * total_buoyancy)
		# Water slows horizontal drift and damps roll/pitch without teleporting the body.
		var horizontal = Vector3(body.linear_velocity.x, 0.0, body.linear_velocity.z)
		body.apply_central_force(-horizontal * body.mass * 0.72)
		body.apply_central_force(Vector3(0.0, -body.linear_velocity.y * body.mass * 0.24, 0.0))
		body.apply_torque(-body.angular_velocity * body.mass * 0.22)
		if body.sleeping and body.global_position.y < water_level_for(body):
			body.sleeping = false

	var wind_strength := 0.0
	if world_root.has_method("get_world_wind_strength"):
		wind_strength = world_root.get_world_wind_strength()
	if wind_strength > 0.0:
		var wind_factor := float(body.get_meta("wind_factor", 0.015))
		var wind = Vector3(1.0, 0.05, 0.28).normalized()
		body.apply_central_force(wind * body.mass * wind_strength * wind_factor)

func water_level_for(body: RigidBody3D) -> float:
	if world_root != null and world_root.has_method("water_surface_at"):
		return world_root.water_surface_at(body.global_position)
	return -INF
