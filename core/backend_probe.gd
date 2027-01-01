extends RefCounted
## Config is not execution proof. Query the actual active PhysicsServer instance.
static func inspect() -> Dictionary:
	var server := PhysicsServer3D.get_class()
	var extension_class := ClassDB.class_exists("RapierPhysicsServer3D")
	var configured := str(ProjectSettings.get_setting("physics/3d/physics_engine", "DEFAULT"))
	return {"configured": configured, "active_server_class": server,
		"extension_class_registered": extension_class,
		"verified_rapier": server.to_lower().contains("rapier"),
		"godot": Engine.get_version_info().get("string", "unknown")}
