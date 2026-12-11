extends Node3D
class_name Station
## İstasyonun geometrisi, ışıkları, arızaları ve eşyaları (hepsi koddan üretilir).
##
## Yerleşim (metre):  koridor x 0..42, z -2.5..2.5
##   Kuzey: Kontrol Odası (x0-14) | Oksijen Jeneratörü (14-28) | Mürettebat (28-42)
##   Güney: Depo (x0-14)          | Makine Dairesi (14-28)     | Rıhtım (28-42)

const H := 3.2
const T := 0.3
const DOOR_H := 2.4

const STAR_SHADER := """
shader_type sky;
float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 cell = floor(d * 260.0);
	float h = hash(cell);
	float star = step(0.9972, h) * (0.4 + 0.6 * hash(cell + 3.1));
	float band = exp(-pow(d.y * 3.0 + d.x * 1.2, 2.0));
	vec3 neb = vec3(0.012, 0.012, 0.03) + vec3(0.06, 0.025, 0.09) * band;
	COLOR = neb + vec3(star) * 2.5;
}
"""

var faults: Array[Fault] = []
var items: Array[Item] = []
var spawn_points: Array[Vector3] = []
var main_lights: Array[Light3D] = []
var alarm_lights: Array[OmniLight3D] = []
var mats := {}
var _holo: Node3D

# harita bilgisi (mini harita ve oyun mantığı kullanır)
var map_id := 0
var map_title := "İstasyon Alfa"
var bounds := Rect2(0, -14, 42, 28)        # x, z, genişlik, derinlik
var rooms: Array = []                       # [ad, Rect2(x, z, w, d)]
var halls: Array = []                       # [ad, Rect2]
var map_doors: Array = []                   # [cx, cz, x_boyunca_mı, genişlik]
var spawn_yaw := PI / 2.0                  # doğan oyuncuların bakış yönü
var gen_pos := Vector3(21, 1.4, 8.5)       # jeneratörün konumu (ses için)
var intake_pos := Vector3(21, 0, 7.3)
var window_view := Vector3(7, 1.5, 12.5)


func build(game: StationGame) -> void:
	_materials()
	_environment()
	_shell()
	_signs()
	_decor()
	_lighting()
	_make_faults()
	_make_items(game)
	_spawns()
	_map_info()


func _spawns() -> void:
	for i in 4:
		spawn_points.append(Vector3(33.5 + float(i % 2) * 2.5, 0.05, -6.5 - float(i / 2) * 2.5))


func _map_info() -> void:
	rooms = [["KONTROL ODASI", Rect2(0, 2.5, 14, 11.5)], ["JENERATÖR", Rect2(14, 2.5, 14, 11.5)],
		["MÜRETTEBAT", Rect2(28, 2.5, 14, 11.5)], ["DEPO", Rect2(0, -14, 14, 11.5)],
		["MAKİNE DAİRESİ", Rect2(14, -14, 14, 11.5)], ["RIHTIM", Rect2(28, -14, 14, 11.5)]]
	halls = [["KORİDOR", Rect2(0, -2.5, 42, 5)]]
	for x in [7.0, 21.0, 35.0]:
		for z in [2.5, -2.5]:
			map_doors.append([x, z, true, 2.4])


# ------------------------------------------------------------------ malzemeler

func _panel_tex(base: Color, line: Color, size := 128) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for y in size:
		for x in size:
			var n := rng.randf_range(-0.025, 0.025)
			img.set_pixel(x, y, Color(base.r + n, base.g + n, base.b + n))
	for i in size:
		for w in 2:
			img.set_pixel(i, w, line)
			img.set_pixel(w, i, line)
		img.set_pixel(i, size - 1, base.lightened(0.15))
		img.set_pixel(size - 1, i, base.lightened(0.15))
	for c in [Vector2i(8, 8), Vector2i(size - 10, 8), Vector2i(8, size - 10), Vector2i(size - 10, size - 10)]:
		for dy in 3:
			for dx in 3:
				img.set_pixel(c.x + dx, c.y + dy, line.lightened(0.2))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _hazard_tex() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var on := ((x + y) / 16) % 2 == 0
			img.set_pixel(x, y, Color(0.95, 0.75, 0.1) if on else Color(0.08, 0.08, 0.08))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _tex_mat(tex: Texture2D, scale: float, metallic: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.metallic = metallic
	m.roughness = rough
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _plain(c: Color, metallic: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metallic
	m.roughness = rough
	return m


func _emis(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


func _materials() -> void:
	mats["wall"] = _tex_mat(_panel_tex(Color(0.6, 0.64, 0.68), Color(0.38, 0.41, 0.45)), 0.5, 0.35, 0.55)
	mats["wall_dark"] = _tex_mat(_panel_tex(Color(0.28, 0.31, 0.35), Color(0.16, 0.18, 0.21)), 0.7, 0.5, 0.5)
	mats["floor"] = _tex_mat(_panel_tex(Color(0.2, 0.22, 0.25), Color(0.1, 0.11, 0.13)), 1.0, 0.6, 0.4)
	mats["floor2"] = _tex_mat(_panel_tex(Color(0.3, 0.31, 0.33), Color(0.15, 0.16, 0.18)), 1.0, 0.6, 0.35)
	mats["ceiling"] = _tex_mat(_panel_tex(Color(0.36, 0.38, 0.42), Color(0.24, 0.26, 0.29)), 0.5, 0.3, 0.7)
	mats["crate"] = _tex_mat(_panel_tex(Color(0.72, 0.46, 0.18), Color(0.42, 0.26, 0.09)), 1.4, 0.1, 0.7)
	mats["hazard"] = _tex_mat(_hazard_tex(), 1.0, 0.2, 0.6)
	mats["trim"] = _plain(Color(0.14, 0.15, 0.17), 0.7, 0.35)
	mats["metal"] = _plain(Color(0.55, 0.57, 0.6), 0.9, 0.28)
	mats["copper"] = _plain(Color(0.72, 0.45, 0.25), 0.9, 0.35)
	mats["cloth"] = _plain(Color(0.2, 0.3, 0.5), 0.0, 0.9)
	mats["lamp"] = _emis(Color(0.85, 0.92, 1.0), 3.0)
	mats["alarm"] = _emis(Color(1.0, 0.1, 0.05), 0.2)
	mats["screen"] = _emis(Color(0.2, 0.7, 1.0), 1.8)
	mats["green"] = _emis(Color(0.2, 1.0, 0.5), 2.0)
	mats["orange"] = _emis(Color(1.0, 0.5, 0.1), 2.5)
	mats["gen"] = _emis(Color(0.2, 0.9, 1.0), 3.0)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.6, 0.8, 1.0, 0.07)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.metallic = 0.9
	glass.roughness = 0.05
	mats["glass"] = glass


func _environment() -> void:
	var sky_mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = STAR_SHADER
	sky_mat.shader = sh
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.36, 0.48)
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.2
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.012
	env.volumetric_fog_albedo = Color(0.8, 0.85, 1.0)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# pencereden görünen gezegen
	var planet := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 70.0
	sm.height = 140.0
	planet.mesh = sm
	var noise := FastNoiseLite.new()
	noise.frequency = 0.012
	noise.fractal_octaves = 5
	var nt := NoiseTexture2D.new()
	nt.noise = noise
	nt.seamless = true
	nt.width = 512
	nt.height = 256
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.04, 0.12, 0.3))
	ramp.set_color(1, Color(0.95, 0.97, 1.0))
	ramp.add_point(0.5, Color(0.08, 0.28, 0.52))
	ramp.add_point(0.6, Color(0.18, 0.42, 0.22))
	ramp.add_point(0.72, Color(0.55, 0.48, 0.33))
	ramp.add_point(0.8, Color(0.85, 0.88, 0.92))
	nt.color_ramp = ramp
	var pm := StandardMaterial3D.new()
	pm.albedo_texture = nt
	pm.roughness = 1.0
	planet.material_override = pm
	planet.position = Vector3(-10, -45, 170)
	planet.layers = 2
	add_child(planet)
	# sadece gezegeni aydınlatan güneş (istasyon içini etkilemez)
	var sun := DirectionalLight3D.new()
	sun.light_cull_mask = 2
	sun.light_energy = 1.6
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, Vector3(1.0, -0.35, 0.45))
	var atmo := MeshInstance3D.new()
	var am := SphereMesh.new()
	am.radius = 74.0
	am.height = 148.0
	atmo.mesh = am
	var amat := StandardMaterial3D.new()
	amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	amat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	amat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	amat.albedo_color = Color(0.3, 0.7, 1.0, 0.25)
	atmo.material_override = amat
	atmo.position = planet.position
	add_child(atmo)


# ------------------------------------------------------------------ geometri

func _box(pos: Vector3, size: Vector3, mat: Material, collide := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		sb.add_child(cs)
		mi.add_child(sb)
	return mi


func _cyl(pos: Vector3, r: float, h: float, mat: Material, collide := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = r
		shape.height = h
		cs.shape = shape
		sb.add_child(cs)
		mi.add_child(sb)
	return mi


func _seg(cx: float, cz: float, length: float, along_x: bool) -> void:
	if length <= 0.01:
		return
	var size := Vector3(length, H, T) if along_x else Vector3(T, H, length)
	_box(Vector3(cx, H / 2.0, cz), size, mats["wall"])
	var kick := Vector3(length, 0.16, T + 0.04) if along_x else Vector3(T + 0.04, 0.16, length)
	_box(Vector3(cx, 0.08, cz), kick, mats["trim"], false)


## z sabit, x boyunca duvar. gaps: [[merkez_x, genişlik], ...]
func _wall_x(z: float, x0: float, x1: float, gaps: Array) -> void:
	var cur := x0
	for g in gaps:
		var c: float = g[0]
		var w: float = g[1]
		_seg((cur + c - w / 2.0) / 2.0, z, c - w / 2.0 - cur, true)
		_box(Vector3(c, (DOOR_H + H) / 2.0, z), Vector3(w, H - DOOR_H, T), mats["wall"])
		for s in [-1.0, 1.0]:
			_box(Vector3(c + s * (w / 2.0 + 0.06), DOOR_H / 2.0, z), Vector3(0.12, DOOR_H, T + 0.1), mats["trim"])
		_box(Vector3(c, DOOR_H + 0.06, z), Vector3(w + 0.24, 0.12, T + 0.1), mats["trim"])
		for s in [-1.0, 1.0]:
			_box(Vector3(c, DOOR_H + 0.22, z + s * (T / 2.0 + 0.02)), Vector3(0.5, 0.05, 0.03), mats["green"], false)
		cur = c + w / 2.0
	_seg((cur + x1) / 2.0, z, x1 - cur, true)


func _wall_z(x: float, z0: float, z1: float) -> void:
	_seg(x, (z0 + z1) / 2.0, z1 - z0, false)


## x sabit, z boyunca duvar, kapı boşluklarıyla. gaps: [[merkez_z, genişlik], ...]
func _wall_zd(x: float, z0: float, z1: float, gaps: Array) -> void:
	var cur := z0
	for g in gaps:
		var c: float = g[0]
		var w: float = g[1]
		_seg(x, (cur + c - w / 2.0) / 2.0, c - w / 2.0 - cur, false)
		_box(Vector3(x, (DOOR_H + H) / 2.0, c), Vector3(T, H - DOOR_H, w), mats["wall"])
		for s in [-1.0, 1.0]:
			_box(Vector3(x, DOOR_H / 2.0, c + s * (w / 2.0 + 0.06)), Vector3(T + 0.1, DOOR_H, 0.12), mats["trim"])
		_box(Vector3(x, DOOR_H + 0.06, c), Vector3(T + 0.1, 0.12, w + 0.24), mats["trim"])
		for s in [-1.0, 1.0]:
			_box(Vector3(x + s * (T / 2.0 + 0.02), DOOR_H + 0.22, c), Vector3(0.03, 0.05, 0.5), mats["green"], false)
		cur = c + w / 2.0
	_seg(x, (cur + z1) / 2.0, z1 - cur, false)


func _shell() -> void:
	_box(Vector3(21, -0.1, 0), Vector3(42.6, 0.2, 28.6), mats["floor"])
	_box(Vector3(21, H + 0.1, 0), Vector3(42.6, 0.2, 28.6), mats["ceiling"])
	_box(Vector3(21, 0.004, 0), Vector3(42, 0.008, 4.7), mats["floor2"], false)
	for z in [-2.05, 2.05]:
		_box(Vector3(21, 0.012, z), Vector3(41.4, 0.01, 0.05), mats["lamp"], false)

	# dış duvarlar (kontrol odasında büyük pencere)
	_wall_x(14.0, 0.0, 42.0, [[7.0, 10.0]])
	_box(Vector3(7, 0.5, 14), Vector3(10, 1.0, T), mats["wall"])
	_box(Vector3(7, 1.7, 14), Vector3(10, 1.4, 0.06), mats["glass"])
	_wall_x(-14.0, 0.0, 42.0, [])
	_wall_z(0.0, -14.0, 14.0)
	_wall_z(42.0, -14.0, 14.0)
	# koridor duvarları
	var doors := [[7.0, 2.4], [21.0, 2.4], [35.0, 2.4]]
	_wall_x(2.5, 0.0, 42.0, doors)
	_wall_x(-2.5, 0.0, 42.0, doors)
	# oda ara duvarları
	for x in [14.0, 28.0]:
		_wall_z(x, 2.5, 14.0)
		_wall_z(x, -14.0, -2.5)


func _label(text: String, pos: Vector3, rot_y: float, size := 64, col := Color(0.55, 0.9, 1.0)) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.rotation.y = rot_y
	l.font_size = size
	l.pixel_size = 0.004
	l.outline_size = 8
	l.modulate = col
	add_child(l)
	return l


func _signs() -> void:
	_label("KONTROL ODASI", Vector3(7, 2.85, 2.33), PI)
	_label("OKSİJEN JENERATÖRÜ", Vector3(21, 2.85, 2.33), PI)
	_label("MÜRETTEBAT", Vector3(35, 2.85, 2.33), PI)
	_label("DEPO", Vector3(7, 2.85, -2.33), 0.0)
	_label("MAKİNE DAİRESİ", Vector3(21, 2.85, -2.33), 0.0)
	_label("RIHTIM", Vector3(35, 2.85, -2.33), 0.0)


func _decor() -> void:
	# --- Kontrol odası: konsollar + hologram masası
	for x in [3.0, 7.0, 11.0]:
		_box(Vector3(x, 0.45, 12.9), Vector3(2.6, 0.9, 1.2), mats["trim"])
		_box(Vector3(x, 0.91, 12.75), Vector3(2.3, 0.02, 0.7), mats["screen"], false)
	_cyl(Vector3(7, 0.45, 7.5), 1.0, 0.9, mats["trim"])
	_cyl(Vector3(7, 0.91, 7.5), 0.9, 0.02, mats["screen"], false)
	_holo = MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.42
	hs.height = 0.84
	hs.radial_segments = 16
	hs.rings = 8
	_holo.mesh = hs
	var hm := StandardMaterial3D.new()
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	hm.albedo_color = Color(0.2, 0.8, 1.0, 0.35)
	_holo.material_override = hm
	_holo.position = Vector3(7, 1.55, 7.5)
	add_child(_holo)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.55
	tm.outer_radius = 0.6
	ring.mesh = tm
	ring.material_override = mats["screen"]
	ring.rotation.x = 0.4
	_holo.add_child(ring)

	# --- Oksijen jeneratörü
	_cyl(Vector3(21, 1.4, 8.5), 1.2, 2.8, mats["metal"])
	for y in [0.6, 1.4, 2.2]:
		var r := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = 1.2
		t.outer_radius = 1.34
		r.mesh = t
		r.material_override = mats["gen"]
		r.position = Vector3(21, y, 8.5)
		add_child(r)
	for x in [19.0, 23.0]:
		_cyl(Vector3(x, 1.6, 12.8), 0.14, 3.2, mats["copper"])
	_label("O2", Vector3(21, 1.4, 7.28), PI, 120, Color(0.6, 1.0, 1.0))

	# --- Mürettebat: ranzalar, masa, dolaplar
	for x in [30.5, 33.2]:
		for y in [0.45, 1.55]:
			_box(Vector3(x, y, 13.3), Vector3(2.3, 0.2, 1.0), mats["wall_dark"])
			_box(Vector3(x, y + 0.16, 13.3), Vector3(2.1, 0.12, 0.9), mats["cloth"], false)
		_box(Vector3(x - 1.12, 1.0, 13.3), Vector3(0.08, 2.0, 1.0), mats["trim"])
	_box(Vector3(34, 0.75, 7), Vector3(2.4, 0.08, 1.2), mats["metal"])
	_box(Vector3(34, 0.37, 7), Vector3(0.2, 0.74, 0.2), mats["trim"])
	for z in [4.0, 5.0, 6.0]:
		_box(Vector3(41.5, 1.0, z), Vector3(0.6, 2.0, 0.95), mats["wall_dark"])

	# --- Depo: sigorta masası, kasalar, raf
	_box(Vector3(4, 0.5, -12.9), Vector3(4.0, 1.0, 0.9), mats["trim"])
	_label("SİGORTALAR", Vector3(4, 1.8, -13.83), 0.0, 56, Color(1.0, 0.85, 0.3))
	var crates := [[Vector3(10, 0.5, -12.4), 1.0], [Vector3(11.3, 0.45, -12.6), 0.9], [Vector3(10.4, 1.45, -12.4), 0.9],
		[Vector3(12.6, 0.55, -10.6), 1.1], [Vector3(2.0, 0.4, -4.2), 0.8]]
	for c in crates:
		var s: float = c[1]
		_box(c[0], Vector3(s, s, s), mats["crate"])
	_box(Vector3(0.6, 1.2, -6.5), Vector3(0.8, 2.4, 3.0), mats["wall_dark"])

	# --- Makine dairesi
	_box(Vector3(21, 1.0, -10), Vector3(4, 2, 3), mats["wall_dark"])
	for x in [19.6, 21.0, 22.4]:
		_box(Vector3(x, 1.3, -8.49), Vector3(0.9, 0.08, 0.02), mats["orange"], false)
	for z in [-12.5, -10.5]:
		_cyl(Vector3(16.8, 1.1, z), 0.4, 2.2, mats["metal"])

	# --- Rıhtım: hava kilidi kapısı
	_box(Vector3(41.8, 1.3, -8.25), Vector3(0.12, 2.6, 3.2), mats["hazard"])
	_box(Vector3(41.72, 1.3, -8.25), Vector3(0.06, 2.2, 2.6), mats["metal"])
	_label("KURTARMA GEMİSİ RIHTIMI", Vector3(41.65, 2.85, -8.25), -PI / 2.0, 56, Color(1.0, 0.85, 0.3))
	for e in [[Vector3(35, 0.01, -5.5), Vector3(6, 0.01, 0.15)], [Vector3(35, 0.01, -11), Vector3(6, 0.01, 0.15)],
			[Vector3(32, 0.01, -8.25), Vector3(0.15, 0.01, 5.5)], [Vector3(38, 0.01, -8.25), Vector3(0.15, 0.01, 5.5)]]:
		_box(e[0], e[1], mats["hazard"], false)

	# --- Jeneratöre oksijen tüpü girişi
	_intake(Vector3(21, 0, 7.32), PI)
	# --- Rıhtım: oksijen tüpü ikmal noktası
	for x in [33.6, 36.4]:
		_cyl(Vector3(x, 0.02, -12.6), 0.45, 0.04, mats["screen"], false)
	_label("OKSİJEN İKMALİ", Vector3(35, 1.9, -13.83), 0.0, 56, Color(0.4, 1.0, 1.0))

	# --- Koridor tavanı: borular ve kablo kanalı
	for z in [-1.95, 1.95]:
		var p := _cyl(Vector3(21, 2.95, z), 0.07, 42.0, mats["copper"], false)
		p.rotation.z = PI / 2.0
	_box(Vector3(21, 3.07, 0), Vector3(42, 0.06, 0.6), mats["trim"], false)


## Oksijen tüpü girişi: pos duvarın/jeneratörün yüzeyi, rot_y bakış yönü (yerel +Z öne).
func _intake(pos: Vector3, rot_y: float) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = rot_y
	add_child(root)
	var trim := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.7, 0.55, 0.1)
	trim.mesh = tb
	trim.material_override = mats["trim"]
	trim.position.y = 0.75
	root.add_child(trim)
	var scr := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(0.5, 0.35, 0.02)
	scr.mesh = sb
	scr.material_override = mats["green"]
	scr.position = Vector3(0, 0.75, 0.06)
	root.add_child(scr)
	var l := Label3D.new()
	l.text = "TÜP GİRİŞİ"
	l.font_size = 40
	l.pixel_size = 0.004
	l.outline_size = 8
	l.modulate = Color(0.5, 1.0, 0.7)
	l.position = Vector3(0, 0.35, 0.07)
	root.add_child(l)
	var area := Area3D.new()
	area.collision_layer = 2
	area.collision_mask = 0
	area.monitoring = false
	area.set_meta("interact", "intake")
	var cs := CollisionShape3D.new()
	var ib := BoxShape3D.new()
	ib.size = Vector3(1.6, 1.4, 0.5)
	cs.shape = ib
	area.add_child(cs)
	area.position = Vector3(0, 0.9, 0.22)
	root.add_child(area)
	intake_pos = pos


func _lighting() -> void:
	var lights := [
		[Vector3(7, 2.9, 8.25), Color(0.75, 0.88, 1.0), 11.0],
		[Vector3(16.8, 2.9, 8.25), Color(0.7, 0.95, 1.0), 9.0],
		[Vector3(25.2, 2.9, 8.25), Color(0.7, 0.95, 1.0), 9.0],
		[Vector3(35, 2.9, 8.25), Color(1.0, 0.88, 0.72), 11.0],
		[Vector3(7, 2.9, -8.25), Color(1.0, 0.92, 0.8), 11.0],
		[Vector3(16.8, 2.9, -6.5), Color(1.0, 0.78, 0.58), 9.0],
		[Vector3(25.2, 2.9, -6.5), Color(1.0, 0.78, 0.58), 9.0],
		[Vector3(35, 2.9, -8.25), Color(0.85, 0.9, 1.0), 11.0],
		[Vector3(7, 2.9, 0), Color(0.85, 0.9, 1.0), 9.0],
		[Vector3(21, 2.9, 0), Color(0.85, 0.9, 1.0), 9.0],
		[Vector3(35, 2.9, 0), Color(0.85, 0.9, 1.0), 9.0],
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
	for x in [3.0, 14.0, 25.0, 39.0]:
		var a := OmniLight3D.new()
		a.position = Vector3(x, 2.95, 0)
		a.light_color = Color(1.0, 0.12, 0.05)
		a.omni_range = 9.0
		a.light_energy = 0.0
		add_child(a)
		alarm_lights.append(a)
		for s in [-1.0, 1.0]:
			_box(Vector3(x, 2.75, s * 2.33), Vector3(0.35, 0.15, 0.05), mats["alarm"], false)


func _make_faults() -> void:
	var defs := [
		[Fault.Kind.FIRE, "Kontrol Odası", Vector3(3.5, 0, 9.5), Vector3.ZERO, ""],
		[Fault.Kind.FIRE, "Makine Dairesi", Vector3(25.0, 0, -11.0), Vector3.ZERO, ""],
		[Fault.Kind.FIRE, "Mürettebat", Vector3(38.0, 0, 10.0), Vector3.ZERO, ""],
		[Fault.Kind.FIRE, "Koridor", Vector3(14.0, 0, -1.0), Vector3.ZERO, ""],
		[Fault.Kind.LEAK, "Koridor", Vector3(30.0, 1.5, 2.33), Vector3(0, 0, -1), ""],
		[Fault.Kind.LEAK, "Depo", Vector3(0.17, 1.3, -9.5), Vector3(1, 0, 0), ""],
		[Fault.Kind.LEAK, "Jeneratör Odası", Vector3(25.5, 1.7, 13.83), Vector3(0, 0, -1), ""],
		[Fault.Kind.PANEL, "Jeneratör Odası", Vector3(17.0, 1.4, 13.83), Vector3(0, 0, -1), "gen"],
		[Fault.Kind.PANEL, "Makine Dairesi", Vector3(21.0, 1.4, -13.83), Vector3(0, 0, 1), "lights"],
		[Fault.Kind.PANEL, "Kontrol Odası", Vector3(0.17, 1.4, 5.5), Vector3(1, 0, 0), "comms"],
		[Fault.Kind.WIRES, "Makine Dairesi", Vector3(14.17, 1.4, -6.0), Vector3(1, 0, 0), ""],
		[Fault.Kind.WIRES, "Mürettebat", Vector3(38.0, 1.4, 2.67), Vector3(0, 0, 1), ""],
		[Fault.Kind.COOL, "Jeneratör Odası", Vector3(21, 0, 11.0), Vector3.ZERO, "",
			[[Vector3(-6.83, 1.2, -1.0), Vector3(1, 0, 0)], [Vector3(6.83, 1.2, -1.0), Vector3(-1, 0, 0)]]],
	]
	_build_faults(defs)


func _build_faults(defs: Array) -> void:
	for i in defs.size():
		var d: Array = defs[i]
		var f := Fault.new()
		f.index = i
		f.kind = d[0]
		f.room = d[1]
		f.normal = d[3]
		f.role = d[4]
		if d.size() > 5:
			f.valves = d[5]
		f.name = "Fault_%d" % i
		f.position = d[2]
		if f.normal != Vector3.ZERO:
			f.basis = Basis.looking_at(-f.normal)
		add_child(f)
		faults.append(f)
	# yangın %100'de kalırsa yayılır: Kontrol->iletişim, Makine->ışıklar, Mürettebat->koridor, Koridor->jeneratör
	faults[0].spread_to = 9
	faults[1].spread_to = 8
	faults[2].spread_to = 3
	faults[3].spread_to = 7


func _make_items(game: StationGame) -> void:
	var defs := [
		["fuse", Vector3(2.9, 1.0, -12.9)],
		["fuse", Vector3(4.0, 1.0, -12.9)],
		["fuse", Vector3(5.1, 1.0, -12.9)],
		["ext", Vector3(10.5, 0.0, -2.0)],
		["ext", Vector3(16.0, 0.0, -4.0)],
		["ext", Vector3(29.5, 0.0, 4.0)],
		["o2", Vector3(33.6, 0.0, -12.6)],
		["o2", Vector3(36.4, 0.0, -12.6)],
	]
	_build_items(defs, game)


func _build_items(defs: Array, game: StationGame) -> void:
	for i in defs.size():
		var it := Item.new()
		it.setup(defs[i][0], defs[i][1], i, game)
		it.name = "Item_%d" % i
		add_child(it)
		items.append(it)


# ------------------------------------------------------------------ her kare

func update_env(t: float, any_fault: bool, lights_ok: bool, gen_ok: bool) -> void:
	for l in main_lights:
		l.light_energy = float(l.get_meta("base")) if lights_ok else 0.0
	(mats["lamp"] as StandardMaterial3D).emission_energy_multiplier = 3.0 if lights_ok else 0.03
	var pulse := (0.5 + 0.5 * sin(t * 5.0)) if any_fault else 0.0
	for a in alarm_lights:
		a.light_energy = pulse * (2.5 if not lights_ok else 1.6)
	(mats["alarm"] as StandardMaterial3D).emission_energy_multiplier = 0.15 + pulse * 5.0
	var g := mats["gen"] as StandardMaterial3D
	if gen_ok:
		g.emission = Color(0.2, 0.9, 1.0)
		g.emission_energy_multiplier = 3.0 + sin(t * 2.0) * 0.6
	else:
		g.emission = Color(1.0, 0.15, 0.05)
		g.emission_energy_multiplier = 0.5 + (2.5 if fmod(t, 0.6) < 0.3 else 0.0)
	if _holo:
		_holo.rotation.y = t * 0.6
