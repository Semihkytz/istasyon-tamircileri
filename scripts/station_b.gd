extends Station
class_name StationB
## 2. harita: Araştırma Üssü. Ortada Merkez Salonu, dört yanda birer oda.
##
##                 Kontrol Odası (z 7..19)
##   Rıhtım (x -21..-7)  [ Merkez Salonu ]  Jeneratör (x 7..21)
##                 Depo (z -19..-7)
##
## Arıza ve eşya sıralaması 1. haritayla aynı (0-3 yangın, 4-6 sızıntı, 7-9 panel,
## 10-11 kısa devre, 12 soğutma; eşya 0-2 sigorta, 3-5 tüp, 6-7 oksijen), böylece
## oyun mantığı iki haritada da aynen çalışır.


func _init() -> void:
	map_id = 1
	map_title = "Araştırma Üssü"
	spawn_yaw = -PI / 2.0
	gen_pos = Vector3(14, 1.4, 0)
	window_view = Vector3(0, 1.5, 17.0)


func _spawns() -> void:
	for i in 4:
		spawn_points.append(Vector3(-15.5 + float(i % 2) * 2.5, 0.05, -1.5 + float(i / 2) * 3.0))


func _map_info() -> void:
	bounds = Rect2(-21, -19, 42, 38)
	rooms = [["KONTROL ODASI", Rect2(-7, 7, 14, 12)], ["JENERATÖR", Rect2(7, -7, 14, 14)],
		["DEPO", Rect2(-7, -19, 14, 12)], ["RIHTIM", Rect2(-21, -7, 14, 14)]]
	halls = [["MERKEZ SALONU", Rect2(-7, -7, 14, 14)]]
	map_doors = [[0.0, 7.0, true, 3.0], [0.0, -7.0, true, 3.0], [7.0, 0.0, false, 3.0], [-7.0, 0.0, false, 3.0]]


func _shell() -> void:
	_box(Vector3(0, -0.1, 0), Vector3(42.6, 0.2, 38.6), mats["floor"])
	_box(Vector3(0, H + 0.1, 0), Vector3(42.6, 0.2, 38.6), mats["ceiling"])
	_box(Vector3(0, 0.004, 0), Vector3(14, 0.008, 14), mats["floor2"], false)
	for k in [-1.0, 1.0]:
		_box(Vector3(0, 0.012, k * 5.2), Vector3(11.0, 0.01, 0.05), mats["lamp"], false)
		_box(Vector3(k * 5.2, 0.012, 0), Vector3(0.05, 0.01, 11.0), mats["lamp"], false)

	# merkez salonu duvarları (dört kapı)
	_wall_x(7.0, -7.0, 7.0, [[0.0, 3.0]])
	_wall_x(-7.0, -7.0, 7.0, [[0.0, 3.0]])
	_wall_zd(7.0, -7.0, 7.0, [[0.0, 3.0]])
	_wall_zd(-7.0, -7.0, 7.0, [[0.0, 3.0]])
	# kontrol odası (kuzey) - büyük pencere
	_wall_z(-7.0, 7.0, 19.0)
	_wall_z(7.0, 7.0, 19.0)
	_wall_x(19.0, -7.0, 7.0, [[0.0, 8.0]])
	_box(Vector3(0, 0.5, 19.0), Vector3(8, 1.0, T), mats["wall"])
	_box(Vector3(0, 1.7, 19.0), Vector3(8, 1.4, 0.06), mats["glass"])
	# jeneratör (doğu)
	_wall_x(7.0, 7.0, 21.0, [])
	_wall_x(-7.0, 7.0, 21.0, [])
	_wall_z(21.0, -7.0, 7.0)
	# depo (güney)
	_wall_z(-7.0, -19.0, -7.0)
	_wall_z(7.0, -19.0, -7.0)
	_wall_x(-19.0, -7.0, 7.0, [])
	# rıhtım (batı)
	_wall_x(7.0, -21.0, -7.0, [])
	_wall_x(-7.0, -21.0, -7.0, [])
	_wall_z(-21.0, -7.0, 7.0)


func _signs() -> void:
	_label("KONTROL ODASI", Vector3(0, 2.85, 6.83), PI)
	_label("DEPO", Vector3(0, 2.85, -6.83), 0.0)
	_label("JENERATÖR", Vector3(6.83, 2.85, 0), -PI / 2.0)
	_label("RIHTIM", Vector3(-6.83, 2.85, 0), PI / 2.0)


func _decor() -> void:
	# --- Merkez salonu: hologram masası + dört sütun
	_cyl(Vector3(0, 0.45, 0), 1.5, 0.9, mats["trim"])
	_cyl(Vector3(0, 0.91, 0), 1.4, 0.02, mats["screen"], false)
	_holo = MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.5
	hs.height = 1.0
	hs.radial_segments = 16
	hs.rings = 8
	_holo.mesh = hs
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	hm.albedo_color = Color(0.3, 1.0, 0.7, 0.35)
	_holo.material_override = hm
	_holo.position = Vector3(0, 1.7, 0)
	add_child(_holo)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.65
	tm.outer_radius = 0.7
	ring.mesh = tm
	ring.material_override = mats["green"]
	ring.rotation.x = 0.4
	_holo.add_child(ring)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_cyl(Vector3(sx * 4.6, H / 2.0, sz * 4.6), 0.35, H, mats["metal"])
			_cyl(Vector3(sx * 4.6, 0.12, sz * 4.6), 0.45, 0.24, mats["trim"], false)
			_cyl(Vector3(sx * 4.6, H - 0.12, sz * 4.6), 0.45, 0.24, mats["trim"], false)

	# --- Kontrol odası: konsollar + harita masası
	for sx in [-1.0, 1.0]:
		_box(Vector3(sx * 5.4, 0.45, 17.9), Vector3(2.4, 0.9, 1.2), mats["trim"])
		_box(Vector3(sx * 5.4, 0.91, 17.75), Vector3(2.1, 0.02, 0.7), mats["screen"], false)
	_cyl(Vector3(0, 0.45, 12.0), 1.1, 0.9, mats["trim"])
	_cyl(Vector3(0, 0.91, 12.0), 1.0, 0.02, mats["screen"], false)
	for sz in [9.0, 15.0]:
		_box(Vector3(6.4, 1.0, sz), Vector3(0.6, 2.0, 1.2), mats["wall_dark"])

	# --- Jeneratör: oksijen jeneratörü, borular, oksijen tüpü girişi
	_cyl(Vector3(14, 1.4, 0), 1.2, 2.8, mats["metal"])
	for y in [0.6, 1.4, 2.2]:
		var r := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = 1.2
		t.outer_radius = 1.34
		r.mesh = t
		r.material_override = mats["gen"]
		r.position = Vector3(14, y, 0)
		add_child(r)
	for z in [-5.5, 5.5]:
		_cyl(Vector3(19.5, 1.6, z), 0.14, 3.2, mats["copper"])
	_label("O2", Vector3(12.77, 2.55, 0), -PI / 2.0, 120, Color(0.6, 1.0, 1.0))
	_intake(Vector3(12.8, 0, 0), -PI / 2.0)

	# --- Depo: sigorta masası, kasalar, dolap
	_box(Vector3(0, 0.5, -18.5), Vector3(4.0, 1.0, 0.9), mats["trim"])
	_label("SİGORTALAR", Vector3(0, 1.8, -18.83), 0.0, 56, Color(1.0, 0.85, 0.3))
	var crates := [[Vector3(-3.8, 0.5, -12.2), 1.0], [Vector3(-2.6, 0.45, -13.5), 0.9], [Vector3(-3.6, 1.45, -12.3), 0.9],
		[Vector3(5.3, 0.55, -16.2), 1.1], [Vector3(-5.5, 0.4, -8.5), 0.8]]
	for c in crates:
		var s: float = c[1]
		_box(c[0], Vector3(s, s, s), mats["crate"])
	_box(Vector3(6.4, 1.2, -9.5), Vector3(0.8, 2.4, 3.0), mats["wall_dark"])

	# --- Rıhtım: hava kilidi kapısı, oksijen ikmal noktaları
	_box(Vector3(-20.8, 1.3, 0), Vector3(0.12, 2.6, 3.2), mats["hazard"])
	_box(Vector3(-20.72, 1.3, 0), Vector3(0.06, 2.2, 2.6), mats["metal"])
	_label("KURTARMA GEMİSİ RIHTIMI", Vector3(-20.65, 2.85, 0), PI / 2.0, 56, Color(1.0, 0.85, 0.3))
	for e in [[Vector3(-14, 0.01, -2.8), Vector3(0.15, 0.01, 5.6)], [Vector3(-17.5, 0.01, 0), Vector3(0.15, 0.01, 5.6)],
			[Vector3(-15.75, 0.01, -2.8), Vector3(3.5, 0.01, 0.15)], [Vector3(-15.75, 0.01, 2.8), Vector3(3.5, 0.01, 0.15)]]:
		_box(e[0], e[1], mats["hazard"], false)
	for z in [-5.5]:
		for x in [-18.8, -17.2]:
			_cyl(Vector3(x, 0.02, z), 0.45, 0.04, mats["screen"], false)
	_label("OKSİJEN İKMALİ", Vector3(-18.0, 1.9, -6.83), 0.0, 56, Color(0.4, 1.0, 1.0))

	# --- Tavan: borular
	for z in [-3.0, 3.0]:
		var p := _cyl(Vector3(0, 2.95, z), 0.07, 14.0, mats["copper"], false)
		p.rotation.z = PI / 2.0


func _lighting() -> void:
	var lights := [
		[Vector3(0, 2.9, 0), Color(0.8, 0.95, 1.0), 13.0],
		[Vector3(-3.5, 2.9, 13.0), Color(0.75, 0.88, 1.0), 9.0],
		[Vector3(3.5, 2.9, 13.0), Color(0.75, 0.88, 1.0), 9.0],
		[Vector3(11.0, 2.9, -4.5), Color(0.7, 0.95, 1.0), 9.0],
		[Vector3(11.0, 2.9, 4.5), Color(0.7, 0.95, 1.0), 9.0],
		[Vector3(-3.5, 2.9, -13.0), Color(1.0, 0.9, 0.75), 9.0],
		[Vector3(3.5, 2.9, -13.0), Color(1.0, 0.9, 0.75), 9.0],
		[Vector3(-17.0, 2.9, -3.5), Color(0.85, 0.9, 1.0), 9.0],
		[Vector3(-17.0, 2.9, 3.5), Color(0.85, 0.9, 1.0), 9.0],
	]
	for d in lights:
		var l := OmniLight3D.new()
		l.position = d[0]
		l.light_color = d[1]
		l.omni_range = d[2]
		l.light_energy = 1.4
		l.shadow_enabled = true
		l.set_meta("base", 1.4)
		add_child(l)
		main_lights.append(l)
		var pos: Vector3 = d[0]
		_box(pos + Vector3(0, 0.27, 0), Vector3(1.8, 0.04, 0.5), mats["lamp"], false)
	for p in [Vector3(0, 2.95, 0), Vector3(0, 2.95, 12.0), Vector3(14.0, 2.95, 0), Vector3(0, 2.95, -12.0), Vector3(-14.0, 2.95, 0)]:
		var a := OmniLight3D.new()
		a.position = p
		a.light_color = Color(1.0, 0.12, 0.05)
		a.omni_range = 9.0
		a.light_energy = 0.0
		add_child(a)
		alarm_lights.append(a)
		_box(p + Vector3(1.4, 0.12, 0), Vector3(0.4, 0.12, 0.4), mats["alarm"], false)


func _make_faults() -> void:
	var defs := [
		[Fault.Kind.FIRE, "Kontrol Odası", Vector3(-4.0, 0, 14.0), Vector3.ZERO, ""],
		[Fault.Kind.FIRE, "Depo", Vector3(3.0, 0, -12.5), Vector3.ZERO, ""],
		[Fault.Kind.FIRE, "Rıhtım", Vector3(-14.0, 0, 3.5), Vector3.ZERO, ""],
		[Fault.Kind.FIRE, "Merkez Salonu", Vector3(4.0, 0, 3.5), Vector3.ZERO, ""],
		[Fault.Kind.LEAK, "Merkez Salonu", Vector3(4.5, 1.5, -6.83), Vector3(0, 0, 1), ""],
		[Fault.Kind.LEAK, "Depo", Vector3(3.5, 1.5, -18.83), Vector3(0, 0, 1), ""],
		[Fault.Kind.LEAK, "Jeneratör Odası", Vector3(20.83, 1.6, 3.0), Vector3(-1, 0, 0), ""],
		[Fault.Kind.PANEL, "Jeneratör Odası", Vector3(20.83, 1.4, -3.0), Vector3(-1, 0, 0), "gen"],
		[Fault.Kind.PANEL, "Depo", Vector3(-6.83, 1.4, -12.0), Vector3(1, 0, 0), "lights"],
		[Fault.Kind.PANEL, "Kontrol Odası", Vector3(6.83, 1.4, 12.0), Vector3(-1, 0, 0), "comms"],
		[Fault.Kind.WIRES, "Rıhtım", Vector3(-20.83, 1.4, -5.0), Vector3(1, 0, 0), ""],
		[Fault.Kind.WIRES, "Kontrol Odası", Vector3(-6.83, 1.4, 12.0), Vector3(1, 0, 0), ""],
		[Fault.Kind.COOL, "Merkez Salonu", Vector3(0, 0, 0), Vector3.ZERO, "",
			[[Vector3(-6.83, 1.2, 5.0), Vector3(1, 0, 0)], [Vector3(6.83, 1.2, -5.0), Vector3(-1, 0, 0)]]],
	]
	_build_faults(defs)


func _make_items(game: StationGame) -> void:
	var defs := [
		["fuse", Vector3(-1.1, 1.0, -18.5)],
		["fuse", Vector3(0.0, 1.0, -18.5)],
		["fuse", Vector3(1.1, 1.0, -18.5)],
		["ext", Vector3(5.5, 0.0, 5.5)],
		["ext", Vector3(-10.0, 0.0, 5.5)],
		["ext", Vector3(10.0, 0.0, 5.5)],
		["o2", Vector3(-18.8, 0.0, -5.5)],
		["o2", Vector3(-17.2, 0.0, -5.5)],
	]
	_build_items(defs, game)
