extends CharacterBody3D
class_name CrewPlayer
## Birinci şahıs tamirci. Yerel oyuncu kendini kontrol eder ve konumunu yayınlar;
## uzak oyuncular ağdan gelen konuma yumuşakça kayar. Tüm oyun kararları host'ta.

const WALK_SPEED := 4.2
const SPRINT_SPEED := 6.8
const ACCEL := 12.0
const AIR_ACCEL := 3.0
const JUMP_VELOCITY := 4.6
const GRAVITY := 14.0
const MOUSE_SENS := 0.0022
const REACH := 2.6
const SPRAY_REACH := 4.5
const SC_W := 0.16       # beceri kontrolü: yeşil alan genişliği (0..1)
const SC_SPEED := 1.1    # ibre hızı (bar / saniye)

var main: StationGame
var peer_id := 1
var display_name := "Tamirci"
var color := Color.ORANGE
var is_local := false

var pitch := 0.0
var spraying := false
var welding := false
var flashlight_on := false
var prompt := ""
var target = null  # Item | Fault | null
var target_dist := 999.0
var target_valve := 0

# kaynak beceri kontrolü (sadece yerel)
var sc_active := false
var sc_pos := 0.0
var sc_zone := 0.5
var sc_next := 0.8
var sc_result := 0
var sc_result_t := 0.0
var _shake := 0.0

var head: Node3D
var camera: Camera3D
var hand: Node3D
var spray_fx: CPUParticles3D
var flashlight: SpotLight3D
var _body_parts: Array[Node3D] = []
var _bob := 0.0
var _send_t := 0.0
var _net_pos := Vector3.ZERO
var _net_yaw := 0.0
var weld_fx: CPUParticles3D
var _spray_snd: AudioStreamPlayer3D
var _weld_snd: AudioStreamPlayer3D
var _weld_light: OmniLight3D
var _step_d := 0.0
var _air_t := 0.0
var _prev_pos := Vector3.ZERO


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1 | 4
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	add_child(cs)

	# görünüş (sadece diğer oyuncular görür)
	var suit := StandardMaterial3D.new()
	suit.albedo_color = color
	suit.roughness = 0.55
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.35
	cm.height = 1.75
	body.mesh = cm
	body.material_override = suit
	body.position.y = 0.875
	add_child(body)
	_body_parts.append(body)

	var visor_mat := StandardMaterial3D.new()
	visor_mat.albedo_color = Color(0.05, 0.08, 0.12)
	visor_mat.metallic = 0.8
	visor_mat.roughness = 0.1
	visor_mat.emission_enabled = true
	visor_mat.emission = Color(0.2, 0.7, 1.0)
	visor_mat.emission_energy_multiplier = 0.5
	var visor := MeshInstance3D.new()
	var vm := BoxMesh.new()
	vm.size = Vector3(0.48, 0.2, 0.12)
	visor.mesh = vm
	visor.material_override = visor_mat
	visor.position = Vector3(0, 1.5, -0.3)
	add_child(visor)
	_body_parts.append(visor)

	var pack := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.5, 0.65, 0.25)
	pack.mesh = pm
	var pack_mat := StandardMaterial3D.new()
	pack_mat.albedo_color = color.darkened(0.55)
	pack.material_override = pack_mat
	pack.position = Vector3(0, 1.1, 0.36)
	add_child(pack)
	_body_parts.append(pack)

	var tag := Label3D.new()
	tag.text = display_name
	tag.position.y = 2.15
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 40
	tag.pixel_size = 0.005
	tag.outline_size = 10
	tag.modulate = color.lightened(0.3)
	add_child(tag)
	_body_parts.append(tag)

	head = Node3D.new()
	head.position.y = 1.55
	add_child(head)
	camera = Camera3D.new()
	camera.fov = 78.0
	camera.near = 0.05
	head.add_child(camera)
	hand = Node3D.new()
	hand.position = Vector3(0.34, -0.34, -0.6)
	head.add_child(hand)

	spray_fx = CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.25, 0.25)
	q.material = Fault.particle_mat(false)
	spray_fx.mesh = q
	spray_fx.amount = 70
	spray_fx.lifetime = 0.6
	spray_fx.emitting = false
	spray_fx.direction = Vector3(0, 0, -1)
	spray_fx.spread = 7.0
	spray_fx.initial_velocity_min = 6.0
	spray_fx.initial_velocity_max = 8.0
	spray_fx.damping_min = 4.0
	spray_fx.damping_max = 6.0
	spray_fx.gravity = Vector3(0, -1.0, 0)
	spray_fx.scale_amount_min = 1.6
	spray_fx.scale_amount_max = 2.6
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.15))
	sc.add_point(Vector2(1, 1))
	spray_fx.scale_amount_curve = sc
	var sg := Gradient.new()
	sg.set_color(0, Color(1, 1, 1, 0.8))
	sg.set_color(1, Color(0.9, 0.95, 1.0, 0.0))
	spray_fx.color_ramp = sg
	spray_fx.position = Vector3(0, 0.0, -0.45)
	hand.add_child(spray_fx)

	weld_fx = CPUParticles3D.new()
	var wq := QuadMesh.new()
	wq.size = Vector2(0.04, 0.04)
	wq.material = Fault.particle_mat(true)
	weld_fx.mesh = wq
	weld_fx.amount = 60
	weld_fx.lifetime = 0.45
	weld_fx.emitting = false
	weld_fx.direction = Vector3(0, 0.3, 1)
	weld_fx.spread = 75.0
	weld_fx.gravity = Vector3(0, -9.0, 0)
	weld_fx.initial_velocity_min = 1.5
	weld_fx.initial_velocity_max = 4.0
	var wg := Gradient.new()
	wg.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
	wg.set_color(1, Color(1.0, 0.4, 0.05, 0.0))
	weld_fx.color_ramp = wg
	weld_fx.position = Vector3(-0.15, 0.05, -0.75)
	hand.add_child(weld_fx)
	_weld_light = OmniLight3D.new()
	_weld_light.light_color = Color(0.6, 0.8, 1.0)
	_weld_light.omni_range = 4.0
	_weld_light.visible = false
	_weld_light.position = weld_fx.position
	hand.add_child(_weld_light)
	_spray_snd = Sfx.loop3d(hand, "spray")
	_weld_snd = Sfx.loop3d(hand, "weld")

	flashlight = SpotLight3D.new()
	flashlight.light_energy = 5.0
	flashlight.spot_range = 22.0
	flashlight.spot_angle = 28.0
	flashlight.shadow_enabled = true
	flashlight.light_color = Color(1.0, 0.95, 0.85)
	flashlight.visible = false
	flashlight.position = Vector3(-0.25, 0.05, 0)
	head.add_child(flashlight)

	_net_pos = position
	_net_yaw = rotation.y
	_prev_pos = position
	if is_local:
		camera.current = true
		for n in _body_parts:
			n.visible = false


func apply_net(pos: Vector3, yaw: float, p: float, spr: bool, light: bool, weld: bool) -> void:
	_net_pos = pos
	_net_yaw = yaw
	pitch = p
	spraying = spr
	flashlight_on = light
	welding = weld


## Sesler ve efektler: püskürtme, kaynak, ayak sesi (yerel ve uzak oyuncu için ortak).
func _update_fx() -> void:
	spray_fx.emitting = spraying
	weld_fx.emitting = welding
	_weld_light.visible = welding
	if welding:
		_weld_light.light_energy = randf_range(0.8, 2.2)
	if spraying != _spray_snd.playing:
		if spraying:
			_spray_snd.play()
		else:
			_spray_snd.stop()
	if welding != _weld_snd.playing:
		if welding:
			_weld_snd.play()
		else:
			_weld_snd.stop()
	var d := Vector2(position.x - _prev_pos.x, position.z - _prev_pos.z).length()
	var grounded := absf(position.y - _prev_pos.y) < 0.05 and position.y < 0.3
	_prev_pos = position
	if d > 1.0:  # ışınlanma (yeniden doğma vb.)
		return
	if grounded:
		_step_d += d
	if _step_d > 1.9:
		_step_d = 0.0
		var pitch_r := randf_range(0.85, 1.15)
		if is_local:
			Sfx.play2d("step", 0.0, pitch_r)
		else:
			Sfx.play3d("step", global_position, 0.0, pitch_r)


func set_view(pos: Vector3, yaw: float, p: float) -> void:
	global_position = pos
	rotation.y = yaw
	pitch = p
	velocity = Vector3.ZERO
	head.rotation.x = pitch


func _unhandled_input(event: InputEvent) -> void:
	if not is_local:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENS)
		pitch = clampf(pitch - event.relative.y * MOUSE_SENS, -1.45, 1.45)


func _physics_process(delta: float) -> void:
	if not is_local:
		var k := minf(1.0, delta * 14.0)
		position = position.lerp(_net_pos, k)
		rotation.y = lerp_angle(rotation.y, _net_yaw, k)
		head.rotation.x = pitch
		flashlight.visible = flashlight_on
		_update_fx()
		return

	var can_move := main.input_enabled()
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	var iv := Vector2.ZERO
	if can_move:
		iv = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := transform.basis * Vector3(iv.x, 0.0, iv.y)
	dir.y = 0.0
	dir = dir.normalized() * minf(1.0, iv.length())
	var heavy := main.held_item_of(peer_id)
	var carrying_o2 := heavy != null and heavy.kind == "o2"
	var sprinting := can_move and Input.is_action_pressed("sprint") and iv.length() > 0.1 and not carrying_o2
	var speed := SPRINT_SPEED if sprinting else WALK_SPEED
	if carrying_o2:
		speed *= 0.7
	var t := minf(1.0, (ACCEL if is_on_floor() else AIR_ACCEL) * delta)
	velocity.x = lerpf(velocity.x, dir.x * speed, t)
	velocity.z = lerpf(velocity.z, dir.z * speed, t)
	if can_move and is_on_floor() and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_VELOCITY
	move_and_slide()
	if is_on_floor():
		if _air_t > 0.3:  # zıpladıktan sonra yere iniş
			Sfx.play2d("step", 4.0, 0.72)
		_air_t = 0.0
	else:
		_air_t += delta

	# kafa sallanması + koşarken FOV
	var hs := Vector2(velocity.x, velocity.z).length()
	_bob += delta * hs * 1.9
	var amt := clampf(hs / SPRINT_SPEED, 0.0, 1.0) if is_on_floor() else 0.0
	camera.position = Vector3(cos(_bob) * 0.03 * amt, sin(_bob * 2.0) * 0.05 * amt, 0.0)
	_shake = maxf(0.0, _shake - delta * 1.6)
	if _shake > 0.0:
		camera.position += Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * 0.06 * _shake
	camera.fov = lerpf(camera.fov, 86.0 if sprinting else 78.0, minf(1.0, delta * 6.0))
	head.rotation.x = pitch

	if can_move and Input.is_action_just_pressed("flashlight"):
		flashlight_on = not flashlight_on
		Sfx.play2d("click")
	flashlight.visible = flashlight_on

	_update_target()
	_actions(delta, can_move)
	_update_fx()

	_send_t -= delta
	if _send_t <= 0.0:
		_send_t = 1.0 / 30.0
		if multiplayer.get_peers().size() > 0:
			main.player_state.rpc(position, rotation.y, pitch, spraying, flashlight_on, welding)


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func _skill(delta: float, fidx: int) -> void:
	if not sc_active:
		sc_next -= delta
		if sc_next <= 0.0:
			sc_active = true
			sc_pos = 0.0
			sc_zone = randf_range(0.35, 0.8)
		return
	sc_pos += SC_SPEED * delta
	if Input.is_action_just_pressed("use"):
		_skill_end(fidx, sc_pos >= sc_zone and sc_pos <= sc_zone + SC_W)
	elif sc_pos >= 1.0:
		_skill_end(fidx, false)


func _skill_end(fidx: int, ok: bool) -> void:
	sc_active = false
	sc_next = randf_range(0.5, 1.2)
	sc_result = 1 if ok else -1
	sc_result_t = 0.8
	Sfx.play2d("good" if ok else "bad")
	if not ok:
		shake(0.6)
	main.req_weld_check.rpc_id(1, fidx, ok)


func _update_target() -> void:
	target = null
	target_valve = 0
	target_dist = 999.0
	var from := camera.global_position
	var to := from - camera.global_transform.basis.z * SPRAY_REACH
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 2, [get_rid()])
	q.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var col = hit["collider"]
	if col != null and col.has_meta("interact"):
		target = col.get_meta("interact")
		target_valve = int(col.get_meta("valve", 0))
		target_dist = from.distance_to(hit["position"])


func _actions(delta: float, can_move: bool) -> void:
	var held := main.held_item_of(peer_id)
	spraying = false
	prompt = ""
	sc_result_t = maxf(0.0, sc_result_t - delta)
	welding = false

	if held != null and held.kind == "ext" and can_move and Input.is_action_pressed("use"):
		spraying = true
		if target is Fault and target.kind == Fault.Kind.FIRE and target.active:
			main.req_spray.rpc_id(1, target.index, StationGame.SPRAY_RATE * delta)

	var press := can_move and Input.is_action_just_pressed("interact")
	var hold := can_move and Input.is_action_pressed("interact")

	if target is Item and target_dist <= REACH:
		var it := target as Item
		if held != null:
			prompt = "Elin dolu  -  [Q] bırak"
		else:
			prompt = "[E]  Al: %s" % it.display_name
			if press:
				main.req_pickup.rpc_id(1, it.index)
	elif target is Fault and target.active:
		var f := target as Fault
		match f.kind:
			Fault.Kind.FIRE:
				if held != null and held.kind == "ext":
					prompt = "[Sol Tık basılı]  Söndür  -  %d%%" % int(f.value * 100.0)
				else:
					prompt = "YANGIN!  Yangın tüpü gerekli"
			Fault.Kind.LEAK:
				if target_dist <= REACH:
					prompt = "[E basılı tut]  Sızıntıyı kaynakla  -  %d%%" % int(f.value * 100.0)
					if hold:
						welding = true
						main.req_repair.rpc_id(1, f.index, delta)
						_skill(delta, f.index)
			Fault.Kind.WIRES:
				if target_dist <= REACH:
					prompt = "[E]  Kısa devre  -  kabloları onar"
					if press:
						main.open_wires(f.index)
			Fault.Kind.COOL:
				if target_dist <= REACH:
					prompt = "[E basılı tut]  Soğutma vanası  -  %d%%   (iki vana birlikte: 3 kat hızlı)" % int(f.value * 100.0)
					if hold:
						main.req_valve.rpc_id(1, f.index, target_valve, delta)
			Fault.Kind.PANEL:
				if target_dist <= REACH:
					if held != null and held.kind == "fuse":
						prompt = "[E]  Sigortayı tak"
						if press:
							main.req_insert.rpc_id(1, f.index)
					else:
						prompt = "Sigorta yanmış  -  Depodan yeni sigorta getir"
	elif target is Fault and target.kind == Fault.Kind.PANEL and target_dist <= REACH:
		prompt = "%s: normal" % (target as Fault).short_title()
	elif target is String and target == "intake" and target_dist <= REACH:
		if held != null and held.kind == "o2":
			prompt = "[E]  Tüpü jeneratöre bağla  (+%d%% oksijen)" % int(StationGame.O2_CAN)
			if press:
				main.req_deposit.rpc_id(1)
		else:
			prompt = "Oksijen tüpü girişi  -  Rıhtım'dan tüp getir"

	if not welding:
		sc_active = false
		sc_next = minf(sc_next, 0.8)

	if held != null and can_move and Input.is_action_just_pressed("drop"):
		var fwd := -transform.basis.z
		main.req_drop.rpc_id(1, Vector3(global_position.x + fwd.x * 0.6, 0.0, global_position.z + fwd.z * 0.6))
