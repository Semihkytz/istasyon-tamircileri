extends Node3D
class_name Item
## Taşınabilir eşya: sigorta veya yangın tüpü. Kimin elinde olduğu (holder) host'ta tutulur.

var index := 0
var kind := "fuse"  # "fuse" | "ext" | "o2"
var display_name := "Sigorta"
var holder := 0      # 0 = yerde, -1 = yok (yenisi bekleniyor), aksi halde tutan oyuncunun peer id'si
var world_pos := Vector3.ZERO
var home := Vector3.ZERO
var main: StationGame
var area: Area3D
var _held_offset := Transform3D()
var _last_holder := 0


func setup(k: String, pos: Vector3, idx: int, game: StationGame) -> void:
	kind = k
	index = idx
	main = game
	home = pos
	world_pos = pos
	position = pos
	display_name = {"fuse": "Sigorta", "ext": "Yangın Tüpü", "o2": "Oksijen Tüpü"}[k]


func _ready() -> void:
	if kind == "fuse":
		_build_fuse()
		_held_offset = Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(0, -0.05, 0))
	elif kind == "o2":
		_build_o2()
		_held_offset = Transform3D(Basis(Vector3.RIGHT, -0.25).scaled(Vector3.ONE * 0.75), Vector3(-0.3, -0.3, 0.05))
	else:
		_build_ext()
		_held_offset = Transform3D(Basis(Vector3.RIGHT, -1.35).scaled(Vector3.ONE * 0.7), Vector3(0.05, -0.12, 0.08))
	area = Area3D.new()
	area.collision_layer = 2
	area.collision_mask = 0
	area.monitoring = false
	var cs := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = 0.45 if kind == "o2" else 0.3
	cs.shape = s
	cs.position.y = 0.4 if kind == "o2" else 0.2
	area.add_child(cs)
	add_child(area)
	area.set_meta("interact", self)


func _part(mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _cyl_mesh(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 16
	return c


func _build_fuse() -> void:
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 0.85, 0.2)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.75, 0.15)
	glow.emission_energy_multiplier = 2.5
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.7, 0.72, 0.75)
	metal.metallic = 1.0
	metal.roughness = 0.25
	_part(_cyl_mesh(0.05, 0.2), glow, Vector3(0, 0.12, 0))
	_part(_cyl_mesh(0.065, 0.04), metal, Vector3(0, 0.02, 0))
	_part(_cyl_mesh(0.065, 0.04), metal, Vector3(0, 0.22, 0))
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.8, 0.3)
	l.omni_range = 0.9
	l.light_energy = 0.8
	l.position.y = 0.12
	add_child(l)


func _build_ext() -> void:
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.85, 0.08, 0.06)
	red.metallic = 0.3
	red.roughness = 0.3
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.05, 0.05, 0.05)
	black.roughness = 0.6
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.92, 0.92, 0.9)
	_part(_cyl_mesh(0.1, 0.45), red, Vector3(0, 0.225, 0))
	_part(_cyl_mesh(0.102, 0.08), white, Vector3(0, 0.3, 0))
	_part(_cyl_mesh(0.04, 0.08), black, Vector3(0, 0.49, 0))
	var handle := BoxMesh.new()
	handle.size = Vector3(0.04, 0.03, 0.16)
	_part(handle, black, Vector3(0, 0.54, 0.03))
	var nozzle := BoxMesh.new()
	nozzle.size = Vector3(0.035, 0.035, 0.14)
	_part(nozzle, black, Vector3(0, 0.5, -0.09))


func _build_o2() -> void:
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.85, 0.88, 0.9)
	white.metallic = 0.6
	white.roughness = 0.3
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.2, 0.9, 1.0)
	glow.emission_enabled = true
	glow.emission = Color(0.2, 0.9, 1.0)
	glow.emission_energy_multiplier = 2.5
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.1, 0.1, 0.12)
	dark.metallic = 0.8
	_part(_cyl_mesh(0.2, 0.8), white, Vector3(0, 0.4, 0))
	_part(_cyl_mesh(0.205, 0.06), glow, Vector3(0, 0.55, 0))
	_part(_cyl_mesh(0.205, 0.06), glow, Vector3(0, 0.25, 0))
	_part(_cyl_mesh(0.07, 0.12), dark, Vector3(0, 0.86, 0))
	var l := OmniLight3D.new()
	l.light_color = Color(0.3, 0.9, 1.0)
	l.omni_range = 1.4
	l.light_energy = 0.9
	l.position.y = 0.5
	add_child(l)


func _process(_delta: float) -> void:
	if holder != _last_holder:
		if holder > 0:
			Sfx.play3d("pickup", global_position)
		elif holder == 0 and _last_holder > 0:
			Sfx.play3d("drop", world_pos, 0.0, 0.8 if kind == "o2" else 1.1)
		_last_holder = holder
	visible = holder != -1
	if holder == -1:
		area.collision_layer = 0
		return
	var p: CrewPlayer = null
	if holder != 0 and main.players.has(holder):
		p = main.players[holder]
	if p != null and is_instance_valid(p):
		global_transform = p.hand.global_transform * _held_offset
		area.collision_layer = 0
	else:
		global_transform = Transform3D(Basis(), world_pos)
		area.collision_layer = 2
