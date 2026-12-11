extends Node3D
class_name Fault
## Bir arıza noktası: yangın, gövde sızıntısı ya da yanmış sigorta paneli.
## active/value host'ta hesaplanır, herkes sadece görüntüyü günceller.

enum Kind { FIRE, LEAK, PANEL, WIRES, COOL }

var index := 0
var kind: Kind = Kind.FIRE
var room := ""
var role := ""            # panel için: "gen" | "lights" | "comms"
var normal := Vector3.ZERO
var active := false
var value := 0.0          # yangın: şiddet 0..1, sızıntı: onarım ilerlemesi 0..1
var valves: Array = []          # COOL: [[yerel konum, normal], [yerel konum, normal]]
var valve_areas: Array[Area3D] = []
var valve_fx: Array[CPUParticles3D] = []
var valve_mats: Array[StandardMaterial3D] = []
var spread_to := -1       # yangın %100 kalırsa bu arızayı da başlatır
var hot_t := 0.0          # (host) yangının %100'de kaldığı süre

var area: Area3D
var fx: CPUParticles3D
var smoke: CPUParticles3D
var light: OmniLight3D
var mark: MeshInstance3D
var screen_mat: StandardMaterial3D
var snd: AudioStreamPlayer3D
var valve_snd: Array[AudioStreamPlayer3D] = []
var _occ_t := 0.0
var _t := 0.0

static var _dot: GradientTexture2D


static func particle_mat(additive: bool) -> StandardMaterial3D:
	if _dot == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_dot = GradientTexture2D.new()
		_dot.gradient = g
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(1.0, 0.5)
		_dot.width = 64
		_dot.height = 64
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _dot
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	return m


func title() -> String:
	match kind:
		Kind.FIRE:
			return "Yangın - %s" % room
		Kind.LEAK:
			return "Gövde sızıntısı - %s" % room
		Kind.WIRES:
			return "Kısa devre - %s" % room
		Kind.COOL:
			return "Reaktör aşırı ısındı - %s" % room
	return "%s yandı - %s" % [short_title(), room]


func short_title() -> String:
	match role:
		"gen":
			return "Oksijen jeneratörü sigortası"
		"lights":
			return "Aydınlatma sigortası"
		"comms":
			return "İletişim sigortası"
	return "Panel"


func _ready() -> void:
	area = Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 0
	area.monitoring = false
	area.set_meta("interact", self)
	var cs := CollisionShape3D.new()
	add_child(area)
	area.add_child(cs)
	match kind:
		Kind.FIRE:
			_build_fire()
			var s := SphereShape3D.new()
			s.radius = 1.0
			cs.shape = s
			cs.position.y = 0.8
		Kind.LEAK:
			_build_leak()
			var s := SphereShape3D.new()
			s.radius = 0.5
			cs.shape = s
			cs.position.z = 0.2
		Kind.PANEL:
			_build_panel()
			var b := BoxShape3D.new()
			b.size = Vector3(0.9, 1.1, 0.5)
			cs.shape = b
			cs.position.z = 0.2
			area.collision_layer = 2
		Kind.WIRES:
			_build_wires()
			var wb := BoxShape3D.new()
			wb.size = Vector3(0.9, 0.9, 0.5)
			cs.shape = wb
			cs.position.z = 0.2
		Kind.COOL:
			_build_cool()
			var cb := SphereShape3D.new()
			cb.radius = 0.05
			cs.shape = cb
	var loops := {Kind.FIRE: "fire", Kind.LEAK: "leak", Kind.PANEL: "spark", Kind.WIRES: "spark", Kind.COOL: "leak"}
	if kind != Kind.COOL:  # soğutma görevinin sesi vanalardan gelir
		snd = Sfx.loop3d(self, loops[kind])
		snd.position = Vector3(0, 0.8, 0) if kind == Kind.FIRE else Vector3(0, 0, 0.2)


## Arıza başladığında herkesin ekranında: ses + parçacık patlaması.
func on_start() -> void:
	match kind:
		Kind.FIRE:
			Sfx.play3d("ignite", global_position + Vector3(0, 0.8, 0))
			burst(Color(1.0, 0.55, 0.1), 40, 4.0)
		Kind.LEAK:
			Sfx.play3d("breach", global_position)
			burst(Color(0.9, 0.9, 0.85), 50, 6.0)
		Kind.PANEL, Kind.WIRES:
			Sfx.play3d("bad", global_position, 0.0)
			burst(Color(1.0, 0.8, 0.3), 45, 5.0)
		Kind.COOL:
			Sfx.play3d("surge", global_position + Vector3(0, 1.0, 0))
			burst(Color(1.0, 0.35, 0.2), 50, 4.0)


func on_fixed() -> void:
	Sfx.play3d("fixed", global_position + Vector3(0, 0.6, 0), 0.0)
	burst(Color(0.3, 1.0, 0.55), 36, 3.0)


func burst(col: Color, amount: int, speed: float) -> void:
	var p := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.09, 0.09)
	q.material = particle_mat(true)
	p.mesh = q
	p.amount = amount
	p.lifetime = 0.9
	p.one_shot = true
	p.explosiveness = 0.95
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.2
	p.direction = normal if normal != Vector3.ZERO else Vector3.UP
	p.spread = 70.0
	p.gravity = Vector3(0, -7.0, 0)
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	var g := Gradient.new()
	g.set_color(0, Color(col.r, col.g, col.b, 1.0))
	g.set_color(1, Color(col.r, col.g, col.b, 0.0))
	p.color_ramp = g
	get_tree().current_scene.add_child(p)
	p.global_position = global_position + Vector3(0, 0.7 if kind == Kind.FIRE else 0.0, 0)
	p.emitting = true
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)


func _particles(amount: int, life: float, additive: bool, quad: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(quad, quad)
	q.material = particle_mat(additive)
	p.mesh = q
	p.amount = amount
	p.lifetime = life
	p.emitting = false
	add_child(p)
	return p


func _build_fire() -> void:
	fx = _particles(110, 0.85, true, 0.85)
	fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fx.emission_sphere_radius = 0.5
	fx.direction = Vector3.UP
	fx.spread = 10.0
	fx.gravity = Vector3(0, 3.0, 0)
	fx.initial_velocity_min = 0.6
	fx.initial_velocity_max = 1.6
	fx.scale_amount_min = 0.7
	fx.scale_amount_max = 1.4
	var c := Curve.new()
	c.add_point(Vector2(0, 1))
	c.add_point(Vector2(1, 0.2))
	fx.scale_amount_curve = c
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.9, 0.45, 1.0))
	g.set_color(1, Color(0.8, 0.1, 0.0, 0.0))
	g.add_point(0.4, Color(1.0, 0.45, 0.05, 0.9))
	fx.color_ramp = g
	fx.position.y = 0.3

	smoke = _particles(30, 2.6, false, 1.2)
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = 0.5
	smoke.direction = Vector3.UP
	smoke.spread = 25.0
	smoke.gravity = Vector3(0, 0.8, 0)
	smoke.initial_velocity_min = 0.3
	smoke.initial_velocity_max = 0.8
	smoke.scale_amount_min = 0.8
	smoke.scale_amount_max = 1.6
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.4))
	sc.add_point(Vector2(1, 1))
	smoke.scale_amount_curve = sc
	var sg := Gradient.new()
	sg.set_color(0, Color(0.15, 0.15, 0.15, 0.6))
	sg.set_color(1, Color(0.1, 0.1, 0.1, 0.0))
	smoke.color_ramp = sg
	smoke.position.y = 1.0

	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.5, 0.15)
	light.omni_range = 7.0
	light.position.y = 1.0
	light.visible = false
	add_child(light)

	mark = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.9
	cm.bottom_radius = 0.9
	cm.height = 0.01
	mark.mesh = cm
	var mm := StandardMaterial3D.new()
	mm.albedo_color = Color(0.02, 0.02, 0.02, 0.7)
	mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mark.material_override = mm
	mark.position.y = 0.012
	mark.visible = false
	add_child(mark)


func _build_leak() -> void:
	fx = _particles(50, 0.7, false, 0.35)
	fx.direction = Vector3(0, 0, 1)
	fx.spread = 10.0
	fx.initial_velocity_min = 3.0
	fx.initial_velocity_max = 5.0
	fx.damping_min = 3.0
	fx.damping_max = 4.0
	fx.scale_amount_min = 1.5
	fx.scale_amount_max = 2.5
	var c := Curve.new()
	c.add_point(Vector2(0, 0.2))
	c.add_point(Vector2(1, 1))
	fx.scale_amount_curve = c
	var g := Gradient.new()
	g.set_color(0, Color(0.95, 0.97, 1.0, 0.55))
	g.set_color(1, Color(0.9, 0.95, 1.0, 0.0))
	fx.color_ramp = g
	fx.position.z = 0.05

	mark = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.13
	cm.bottom_radius = 0.18
	cm.height = 0.03
	mark.mesh = cm
	var mm := StandardMaterial3D.new()
	mm.albedo_color = Color(0.02, 0.02, 0.02)
	mark.material_override = mm
	mark.rotation.x = PI / 2.0
	mark.visible = false
	add_child(mark)


func _build_panel() -> void:
	var housing := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(0.7, 0.9, 0.12)
	housing.mesh = hb
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.2, 0.22, 0.25)
	hm.metallic = 0.7
	hm.roughness = 0.35
	housing.material_override = hm
	housing.position.z = 0.06
	add_child(housing)

	screen_mat = StandardMaterial3D.new()
	screen_mat.albedo_color = Color(0, 0, 0)
	screen_mat.emission_enabled = true
	screen_mat.emission = Color(0.2, 1.0, 0.5)
	screen_mat.emission_energy_multiplier = 2.0
	var screen := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(0.5, 0.3, 0.01)
	screen.mesh = sb
	screen.material_override = screen_mat
	screen.position = Vector3(0, 0.2, 0.125)
	add_child(screen)

	var slot := MeshInstance3D.new()
	var slb := BoxMesh.new()
	slb.size = Vector3(0.16, 0.24, 0.02)
	slot.mesh = slb
	var slm := StandardMaterial3D.new()
	slm.albedo_color = Color(0.02, 0.02, 0.02)
	slot.material_override = slm
	slot.position = Vector3(0, -0.2, 0.125)
	add_child(slot)

	var lbl := Label3D.new()
	lbl.text = short_title().to_upper()
	lbl.font_size = 22
	lbl.pixel_size = 0.0035
	lbl.outline_size = 4
	lbl.position = Vector3(0, 0.39, 0.13)
	lbl.modulate = Color(1.0, 0.85, 0.3)
	add_child(lbl)

	fx = _particles(16, 0.5, true, 0.07)
	fx.explosiveness = 0.7
	fx.direction = Vector3(0, 0, 1)
	fx.spread = 60.0
	fx.gravity = Vector3(0, -9.0, 0)
	fx.initial_velocity_min = 1.5
	fx.initial_velocity_max = 3.5
	fx.color = Color(1.0, 0.8, 0.3)
	fx.position = Vector3(0, -0.2, 0.15)


func _build_wires() -> void:
	var housing := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(0.8, 0.7, 0.12)
	housing.mesh = hb
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.16, 0.17, 0.2)
	hm.metallic = 0.7
	hm.roughness = 0.4
	housing.material_override = hm
	housing.position.z = 0.06
	add_child(housing)
	for i in 4:
		var w := MeshInstance3D.new()
		var wb := BoxMesh.new()
		wb.size = Vector3(0.05, 0.5, 0.03)
		w.mesh = wb
		var wm := StandardMaterial3D.new()
		wm.albedo_color = WirePuzzle.COLS[i]
		wm.emission_enabled = true
		wm.emission = WirePuzzle.COLS[i]
		wm.emission_energy_multiplier = 0.8
		w.material_override = wm
		w.position = Vector3(-0.27 + i * 0.18, -0.03, 0.135)
		add_child(w)
	screen_mat = StandardMaterial3D.new()
	screen_mat.albedo_color = Color(0, 0, 0)
	screen_mat.emission_enabled = true
	screen_mat.emission = Color(0.2, 1.0, 0.5)
	var lamp := MeshInstance3D.new()
	var lb := BoxMesh.new()
	lb.size = Vector3(0.12, 0.06, 0.02)
	lamp.mesh = lb
	lamp.material_override = screen_mat
	lamp.position = Vector3(0.28, 0.28, 0.13)
	add_child(lamp)
	var lbl := Label3D.new()
	lbl.text = "KABLO KUTUSU"
	lbl.font_size = 22
	lbl.pixel_size = 0.0035
	lbl.outline_size = 4
	lbl.position = Vector3(-0.08, 0.28, 0.13)
	lbl.modulate = Color(0.5, 0.85, 1.0)
	add_child(lbl)
	fx = _particles(16, 0.5, true, 0.07)
	fx.explosiveness = 0.7
	fx.direction = Vector3(0, 0, 1)
	fx.spread = 60.0
	fx.gravity = Vector3(0, -9.0, 0)
	fx.initial_velocity_min = 1.5
	fx.initial_velocity_max = 3.5
	fx.color = Color(0.6, 0.85, 1.0)
	fx.position = Vector3(0, -0.1, 0.15)


## İki vanalı soğutma görevi: iki vana aynı anda tutulursa 3 kat hızlı soğur.
func _build_cool() -> void:
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.7, 0.72, 0.75)
	metal.metallic = 0.9
	metal.roughness = 0.3
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(0.14, 0.15, 0.17)
	trim.metallic = 0.7
	for i in valves.size():
		var v: Array = valves[i]
		var n := Node3D.new()
		n.position = v[0]
		n.basis = Basis.looking_at(-(v[1] as Vector3))
		add_child(n)
		var plate := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(0.6, 0.6, 0.06)
		plate.mesh = pb
		plate.material_override = trim
		plate.position.z = 0.03
		n.add_child(plate)
		var wheel := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.16
		tm.outer_radius = 0.22
		wheel.mesh = tm
		wheel.material_override = metal
		wheel.rotation.x = PI / 2.0
		wheel.position.z = 0.2
		n.add_child(wheel)
		for a in [0.0, PI / 2.0]:
			var sp := MeshInstance3D.new()
			var sb := BoxMesh.new()
			sb.size = Vector3(0.4, 0.03, 0.03)
			sp.mesh = sb
			sp.material_override = metal
			sp.rotation.z = a
			sp.position.z = 0.2
			n.add_child(sp)
		var lm := StandardMaterial3D.new()
		lm.albedo_color = Color(0, 0, 0)
		lm.emission_enabled = true
		lm.emission = Color(0.2, 1.0, 0.5)
		var lamp := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.05
		sm.height = 0.1
		lamp.mesh = sm
		lamp.material_override = lm
		lamp.position = Vector3(0, 0.38, 0.08)
		n.add_child(lamp)
		valve_mats.append(lm)
		var lbl := Label3D.new()
		lbl.text = "SOĞUTMA %d" % (i + 1)
		lbl.font_size = 22
		lbl.pixel_size = 0.0035
		lbl.outline_size = 4
		lbl.position = Vector3(0, -0.42, 0.08)
		lbl.modulate = Color(1.0, 0.6, 0.5)
		n.add_child(lbl)
		var st := _particles(24, 0.9, false, 0.45)
		remove_child(st)
		n.add_child(st)
		st.position = Vector3(0, 0.0, 0.3)
		st.direction = Vector3(0, 0.5, 1)
		st.spread = 25.0
		st.initial_velocity_min = 1.2
		st.initial_velocity_max = 2.4
		st.scale_amount_min = 1.0
		st.scale_amount_max = 2.0
		var sg := Gradient.new()
		sg.set_color(0, Color(1, 1, 1, 0.5))
		sg.set_color(1, Color(1, 1, 1, 0.0))
		st.color_ramp = sg
		valve_fx.append(st)
		var vs := Sfx.loop3d(n, "steam")
		vs.position = Vector3(0, 0.0, 0.3)
		valve_snd.append(vs)
		var a3 := Area3D.new()
		a3.collision_layer = 0
		a3.collision_mask = 0
		a3.monitoring = false
		a3.set_meta("interact", self)
		a3.set_meta("valve", i)
		var acs := CollisionShape3D.new()
		var ash := SphereShape3D.new()
		ash.radius = 0.55
		acs.shape = ash
		a3.add_child(acs)
		a3.position.z = 0.25
		n.add_child(a3)
		valve_areas.append(a3)


func _process(delta: float) -> void:
	_t += delta
	_occ_t -= delta
	var tick := _occ_t <= 0.0
	if tick:
		_occ_t = 0.2
	if snd != null:
		if active != snd.playing:
			if active:
				snd.play(randf() * 1.5)
			else:
				snd.stop()
		if tick:
			Sfx.update_occlusion(snd)
		# yangın büyüdükçe daha gürültülü; duvar arkasındaysa kısık ve boğuk
		Sfx.apply_level(snd, -6.0 + 7.0 * value if kind == Kind.FIRE else 0.0)
	match kind:
		Kind.FIRE:
			fx.emitting = active
			smoke.emitting = active
			light.visible = active
			mark.visible = active
			area.collision_layer = 2 if active else 0
			if active:
				var s := 0.6 + value * 0.9
				fx.scale = Vector3.ONE * s
				smoke.scale = Vector3.ONE * s
				light.light_energy = (2.0 + 0.6 * sin(_t * 17.0) + 0.4 * sin(_t * 7.3)) * s
		Kind.LEAK:
			fx.emitting = active
			mark.visible = active
			area.collision_layer = 2 if active else 0
		Kind.PANEL, Kind.WIRES:
			fx.emitting = active
			if kind == Kind.WIRES:
				area.collision_layer = 2 if active else 0
			if active:
				screen_mat.emission = Color(1.0, 0.1, 0.05)
				screen_mat.emission_energy_multiplier = 1.0 + 2.0 * (0.5 + 0.5 * sin(_t * 8.0))
			else:
				screen_mat.emission = Color(0.2, 1.0, 0.5)
				screen_mat.emission_energy_multiplier = 2.0
		Kind.COOL:
			for i in valve_areas.size():
				valve_areas[i].collision_layer = 2 if active else 0
				valve_fx[i].emitting = active
				if active != valve_snd[i].playing:
					if active:
						valve_snd[i].play(randf())
					else:
						valve_snd[i].stop()
				if tick:
					Sfx.update_occlusion(valve_snd[i])
				Sfx.apply_level(valve_snd[i], 0.0)
				var m := valve_mats[i]
				if active:
					m.emission = Color(1.0, 0.25, 0.1).lerp(Color(1.0, 0.8, 0.2), value)
					m.emission_energy_multiplier = 1.5 + 2.5 * (0.5 + 0.5 * sin(_t * 10.0))
				else:
					m.emission = Color(0.2, 1.0, 0.5)
					m.emission_energy_multiplier = 2.0
