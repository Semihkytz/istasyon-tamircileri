extends Node3D
class_name StationGame
## İstasyon Tamircileri - ana oyun: menü, ağ, oyun durumu.
## Host yetkilidir: oksijen, süre, arızalar ve eşyalar host'ta hesaplanır ve
## saniyede 20 kez herkese gönderilir. Oyuncular sadece "şunu yapmak istiyorum" der.

enum Phase { MENU, LOBBY, PLAYING, WON, LOST }

const SHIFT_TIME := 300.0
const LEAK_TIME := 6.0
const SPRAY_RATE := 0.35
const O2_CAN := 20.0
const CAN_COOLDOWN := 30.0
const SPREAD_TIME := 6.0
const VALVE_WINDOW := 18          # fizik karesi: vana bu kadar süre "basılı" sayılır
const MAP_TITLES := ["İstasyon Alfa", "Araştırma Üssü"]
const BUILD := "0.6-steam"       # iki oyuncunun sürümü aynı olmalı; ağ kuralları değişince artır
const P_COLORS := [Color("ff8a3d"), Color("3dd6d0"), Color("ffd23f"), Color("b47cff")]

var phase: int = Phase.MENU
var o2 := 100.0
var time_left := SHIFT_TIME
var elapsed := 0.0
var next_fault := 8.0
var fixed_count := 0
var map_id := 0
var state_msec := 0      # (istemci) host'tan son oyun verisi ne zaman geldi
var valve_t := {}        # (host) soğutma arızası index -> [vana0 kare, vana1 kare]
var puzzle: WirePuzzle = null
var events: Array = []   # (host) [zaman, tür, uyarıldı_mı]
var can_cd := {}         # (host) item index -> kalan bekleme

var station: Station
var players := {}        # peer_id -> CrewPlayer
var names := {}          # (host) peer_id -> isim
var local_player: CrewPlayer = null
var players_root: Node3D
var hud: Hud
var menu_cam: Camera3D
var args := {}

var _menu_layer: CanvasLayer
var _pause_layer: CanvasLayer
var _invite_box: VBoxContainer
var _status: Label
var _name_edit: LineEdit
var _ip_edit: LineEdit
var _bcast := 0.0
var _t := 0.0
var _prev_active: Array[bool] = []
var _last_phase := -1
var _hum: AudioStreamPlayer
var _breath: AudioStreamPlayer
var _alarm3d: Array[AudioStreamPlayer3D] = []
var _muffle := 0.0
var _duck := 0.0
var _amb_t := 18.0
var _occ_t := 0.0
var _heart: AudioStreamPlayer
var _gen: AudioStreamPlayer3D


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "1"

	load_map(int(args.get("map", "0")))
	players_root = Node3D.new()
	players_root.name = "Players"
	add_child(players_root)

	menu_cam = Camera3D.new()
	menu_cam.fov = 70.0
	add_child(menu_cam)
	menu_cam.position = Vector3(1.2, 1.7, 0.6)
	menu_cam.look_at(Vector3(20.0, 1.5, 0.0))
	menu_cam.current = true

	Sfx.preload_all()
	_hum = Sfx.loop2d(self, "hum")
	_hum.play()
	_heart = Sfx.loop2d(self, "heart")
	_breath = Sfx.loop2d(self, "breath")

	hud = Hud.new()
	add_child(hud)
	hud.visible = false
	_build_menu()
	_build_pause()

	Net.steam_join_requested.connect(_on_steam_join)
	Net.steam_event.connect(func(t: String) -> void:
		if phase == Phase.MENU and _status != null:
			_status.text = "\n".join(Net.steam_log.slice(-4)))
	if Net.pending_lobby_id != 0:
		_on_steam_join.call_deferred(Net.pending_lobby_id)
	Net.steam_host_ready.connect(_on_steam_host_ready)
	Net.steam_failed.connect(_on_steam_failed)
	multiplayer.peer_connected.connect(func(id: int) -> void:
		if Net.steam_lobby_id != 0:
			Net.slog("Ağ: oyuncu bağlandı (%d)" % id))
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_lost)

	if is_test():
		var dt := DevTests.new()
		dt.game = self
		add_child(dt)
	if args.has("autohost"):
		_on_host()
	elif args.has("autojoin"):
		_ip_edit.text = str(args["autojoin"])
		_on_join()
	elif args.has("selftest"):
		_on_solo()
	elif args.has("steamhost"):
		_on_steam_host()


## Haritayı kurar (ya da değiştirir). Dünya her oyuncuda yerel kurulur; host seçimi set_map ile duyurur.
func load_map(id: int) -> void:
	if station != null and station.map_id == id:
		return
	if station != null:
		remove_child(station)
		station.queue_free()
	station = StationB.new() if id == 1 else Station.new()
	station.name = "Station"
	add_child(station)
	move_child(station, 0)
	station.build(self)
	map_id = id
	_prev_active.clear()
	for f in station.faults:
		_prev_active.append(false)
	_gen = Sfx.loop3d(station, "gen")
	_gen.position = station.gen_pos
	_gen.play()
	# alarm sesi tek hoparlörden değil, odalardaki alarm lambalarından gelir
	_alarm3d.clear()
	for a in station.alarm_lights:
		var ap := Sfx.loop3d(a, "alarm")
		ap.unit_size = 6.0
		ap.max_distance = 45.0
		_alarm3d.append(ap)
	var idx := 0
	for p in players.values():
		p.set_view(station.spawn_points[idx % station.spawn_points.size()], station.spawn_yaw, 0.0)
		idx += 1


@rpc("authority", "call_local", "reliable")
func set_map(id: int) -> void:
	load_map(id)


func is_test() -> bool:
	return args.has("selftest") or args.has("shots") or args.has("nettest") or args.has("steamhost")


# ------------------------------------------------------------------ menü

func _button(text: String, cb := Callable()) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 42)
	b.add_theme_font_size_override("font_size", 20)
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.08, 0.13, 0.18, 0.92)
	n.border_color = Color(0.3, 0.75, 0.9)
	n.set_border_width_all(2)
	n.set_corner_radius_all(6)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(0.14, 0.3, 0.4, 0.95)
	var p := n.duplicate() as StyleBoxFlat
	p.bg_color = Color(0.25, 0.6, 0.75)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("focus", h)
	b.pressed.connect(func() -> void: Sfx.play2d("click"))
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


func _centered_box(layer: CanvasLayer, shade_alpha: float) -> VBoxContainer:
	var shade := ColorRect.new()
	shade.color = Color(0.01, 0.02, 0.05, shade_alpha)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(shade)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(cc)
	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(460, 0)
	vb.add_theme_constant_override("separation", 7)
	cc.add_child(vb)
	return vb


func _build_menu() -> void:
	_menu_layer = CanvasLayer.new()
	add_child(_menu_layer)
	var vb := _centered_box(_menu_layer, 0.45)
	var title := Hud.make_label("İSTASYON TAMİRCİLERİ", 40, Color(0.55, 0.9, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var sub := Hud.make_label("Kurtarma gemisi gelene kadar istasyonu birlikte ayakta tutun.", 17, Color(0.85, 0.9, 0.95))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(sub)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	vb.add_child(spacer)

	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "İsmin"
	_name_edit.text = Net.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(0, 42)
	vb.add_child(_name_edit)
	vb.add_child(_button("Tek Başına Oyna", _on_solo))
	vb.add_child(_button("Sunucu Kur (Host, IP ile)", _on_host))
	var steam_btn := _button("Steam ile Oyna (arkadaş davet et)", _on_steam_host)
	steam_btn.disabled = not Net.steam_ok
	vb.add_child(steam_btn)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	_ip_edit = LineEdit.new()
	_ip_edit.text = "127.0.0.1"
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip_edit.custom_minimum_size = Vector2(0, 48)
	hb.add_child(_ip_edit)
	var jb := _button("Katıl", _on_join)
	jb.custom_minimum_size = Vector2(130, 48)
	hb.add_child(jb)
	vb.add_child(hb)
	vb.add_child(_button("Çıkış", func() -> void: get_tree().quit()))
	var steam_lbl := Hud.make_label(Net.steam_status, 13, Color(0.55, 0.85, 0.6) if Net.steam_ok else Color(0.7, 0.7, 0.75))
	steam_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	steam_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(steam_lbl)
	_status = Hud.make_label(Net.last_message, 16, Color(1.0, 0.6, 0.5))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_status)
	_volume_rows(vb, true)
	var ver := Hud.make_label("Sürüm " + BUILD, 12, Color(0.5, 0.55, 0.6))
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(ver)
	var help := Hud.make_label("WASD hareket  ·  Fare bak  ·  Shift koş  ·  Boşluk zıpla\nE etkileşim  ·  Sol tık kullan  ·  Q bırak  ·  F fener  ·  Tab harita  ·  Esc menü", 14, Color(0.7, 0.75, 0.8))
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(help)


func _build_pause() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.layer = 5
	add_child(_pause_layer)
	var vb := _centered_box(_pause_layer, 0.6)
	var t := Hud.make_label("DURAKLATILDI", 44, Color(0.55, 0.9, 1.0))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var s := Hud.make_label("(Oyun arkada devam ediyor)", 16, Color(0.8, 0.8, 0.8))
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(s)
	vb.add_child(_button("Devam Et", _resume))
	_invite_box = VBoxContainer.new()
	_invite_box.add_theme_constant_override("separation", 5)
	vb.add_child(_invite_box)
	_volume_rows(vb)
	vb.add_child(_button("Ana Menüye Dön", func() -> void:
		Net.last_message = ""
		_back_to_menu()))
	_pause_layer.visible = false


## Duraklatma menüsünde Steam arkadaş listesi + lobi kodu (Steam'in kendi üst katmanı Godot'ta açılmayabilir).
func _refresh_invite() -> void:
	for c in _invite_box.get_children():
		c.queue_free()
	if Net.steam_lobby_id == 0 or not Net.steam_ok:
		return
	var head := Hud.make_label("ARKADAŞ DAVET ET", 18, Color(1.0, 0.85, 0.3))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_invite_box.add_child(head)
	var friends := Net.steam_friends()
	if friends.is_empty():
		var none := Hud.make_label("Çevrimiçi Steam arkadaşı yok.", 14, Color(0.75, 0.75, 0.8))
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_invite_box.add_child(none)
	var shown := 0
	for fr in friends:
		if shown >= 6:
			break
		shown += 1
		var fid: int = fr.id
		var label: String = "Davet et: %s%s" % [fr.name, "  (oyunda)" if fr.in_game else ""]
		var b := _button(label, Callable())
		b.custom_minimum_size = Vector2(0, 34)
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(func() -> void:
			var ok := Net.steam_invite(fid)
			b.text = ("Davet gönderildi: " if ok else "Gönderilemedi: ") + fr.name
			b.disabled = ok)
		_invite_box.add_child(b)
	var code := _button("Lobi kodunu kopyala (%d)" % Net.steam_lobby_id, Callable())
	code.custom_minimum_size = Vector2(0, 34)
	code.add_theme_font_size_override("font_size", 14)
	code.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(str(Net.steam_lobby_id))
		code.text = "Kod kopyalandı - arkadaşın menüde yapıştırıp Katıl desin")
	_invite_box.add_child(code)


func _resume() -> void:
	_pause_layer.visible = false
	_capture()


func _capture() -> void:
	if not is_test():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func input_enabled() -> bool:
	if args.has("selftest"):
		return true
	return phase != Phase.MENU and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not _pause_layer.visible


func _unhandled_input(event: InputEvent) -> void:
	if phase == Phase.MENU:
		return
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_refresh_invite()
		_pause_layer.visible = true
	elif event.is_action_pressed("start") and multiplayer.is_server() and phase != Phase.PLAYING:
		start_shift()
	elif multiplayer.is_server() and phase != Phase.PLAYING and puzzle == null \
			and (event.is_action_pressed("map_1") or event.is_action_pressed("map_2")):
		set_map.rpc(0 if event.is_action_pressed("map_1") else 1)
	elif event is InputEventMouseButton and event.pressed and not _pause_layer.visible \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_capture()


func _player_name() -> String:
	var n := _name_edit.text.strip_edges()
	return n if n != "" else "Tamirci"


func _on_solo() -> void:
	Net.player_name = _player_name()
	Net.start_solo()
	_enter_game()
	_host_add(1, Net.player_name)


func _on_host() -> void:
	Net.player_name = _player_name()
	var err := Net.start_host()
	if err != OK:
		_status.text = "Sunucu kurulamadı (port %d kullanımda olabilir)." % Net.PORT
		return
	_enter_game()
	_host_add(1, Net.player_name)


func _on_steam_host() -> void:
	Net.player_name = _player_name()
	if Net.start_steam_host() != OK:
		_status.text = "Steam lobisi kurulamadı."
		return
	_status.text = "Steam lobisi kuruluyor..."


func _on_steam_host_ready() -> void:
	if phase != Phase.MENU:
		return
	_enter_game()
	_host_add(1, Net.player_name)
	announce("Arkadaş çağırmak için Esc'ye bas", Color(0.5, 0.9, 1.0), 0.0)


func _on_steam_failed(message: String) -> void:
	_status.text = message


## Steam daveti / "Oyuna katıl" ya da kutuya yazılan uzun lobi kodu.
func _on_steam_join(lobby_id: int) -> void:
	if phase != Phase.MENU:
		Net.slog("Davet yok sayıldı: oyun zaten lobide/oyunda.")
		return
	Net.player_name = _player_name()
	if Net.start_steam_join(lobby_id) != OK:
		_status.text = "Steam lobisine bağlanılamadı."
		return
	_status.text = "Steam lobisine bağlanılıyor..."


func _on_join() -> void:
	var txt := _ip_edit.text.strip_edges()
	if Net.steam_ok and txt.is_valid_int() and txt.length() >= 9:
		_on_steam_join(int(txt))
		return
	Net.player_name = _player_name()
	var err := Net.start_join(txt)
	if err != OK:
		_status.text = "Bağlantı başlatılamadı."
		return
	_status.text = "Bağlanılıyor..."


func _on_connected() -> void:
	if Net.steam_lobby_id != 0:
		Net.slog("Host'a bağlandı.")
	_enter_game()
	hello.rpc_id(1, Net.player_name, BUILD)


func _on_connection_failed() -> void:
	_status.text = "Steam bağlantısı kurulamadı." if Net.steam_lobby_id != 0 else "Bağlanılamadı. IP doğru mu, host açık mı?"
	Net.leave()


func _on_server_lost() -> void:
	Net.last_message = "Host ile bağlantı koptu."
	_back_to_menu()


func _back_to_menu() -> void:
	Net.leave()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene()


func _enter_game() -> void:
	_menu_layer.visible = false
	hud.visible = true
	phase = Phase.LOBBY
	_capture()


# ------------------------------------------------------------------ ekip (roster)

func _host_add(id: int, pname: String) -> void:
	names[id] = pname
	_push_roster()


func _push_roster() -> void:
	var list := []
	for id in names:
		list.append([id, names[id]])
	set_roster.rpc(list)


@rpc("any_peer", "reliable")
func hello(pname: String, build: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if Net.steam_lobby_id != 0:
		Net.slog("Ağ: %s katıldı (sürüm %s)" % [pname, build])
	if build != BUILD:
		reject_version.rpc_id(id, BUILD)
		return
	_host_add(id, pname.substr(0, 16))
	set_map.rpc_id(id, map_id)


## Sürümler uyuşmuyorsa istemci sessizce bozuk kalmasın, nedenini görsün.
@rpc("authority", "reliable")
func reject_version(host_build: String) -> void:
	Net.last_message = "Sürüm uyuşmuyor: host %s, sen %s. Proje klasörünü yeniden kopyala." % [host_build, BUILD]
	_back_to_menu()


@rpc("authority", "reliable", "call_local")
func set_roster(list: Array) -> void:
	var keep := {}
	var idx := 0
	for e in list:
		var id: int = e[0]
		keep[id] = true
		if not players.has(id):
			_spawn_player(id, str(e[1]), idx)
		idx += 1
	for id in players.keys():
		if not keep.has(id):
			players[id].queue_free()
			players.erase(id)


func _spawn_player(id: int, pname: String, idx: int) -> void:
	var p := CrewPlayer.new()
	p.name = "P_%d" % id
	p.peer_id = id
	p.display_name = pname
	p.color = P_COLORS[idx % P_COLORS.size()]
	p.main = self
	p.is_local = id == multiplayer.get_unique_id()
	p.position = station.spawn_points[idx % station.spawn_points.size()]
	p.rotation.y = station.spawn_yaw
	players_root.add_child(p)
	players[id] = p
	if p.is_local:
		local_player = p
		menu_cam.current = false


func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	names.erase(id)
	for it in station.items:
		if it.holder == id:
			it.holder = 0
			it.world_pos = Vector3(it.global_position.x, 0.0, it.global_position.z)
	_push_roster()


@rpc("any_peer", "unreliable_ordered")
func player_state(pos: Vector3, yaw: float, p: float, spraying: bool, light: bool, welding: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		var pl: CrewPlayer = players[id]
		if not pl.is_local:
			pl.apply_net(pos, yaw, p, spraying, light, welding)


# ------------------------------------------------------------------ yardımcılar

func held_item_of(id: int) -> Item:
	for it in station.items:
		if it.holder == id:
			return it
	return null


func panel_broken(role: String) -> bool:
	for f in station.faults:
		if f.kind == Fault.Kind.PANEL and f.role == role and f.active:
			return true
	return false


func _sender() -> int:
	var s := multiplayer.get_remote_sender_id()
	return s if s != 0 else multiplayer.get_unique_id()


func _resolve(f: Fault) -> void:
	f.active = false
	f.value = 0.0
	fixed_count += 1


# ------------------------------------------------------------------ oyuncu istekleri (host işler)

@rpc("any_peer", "call_local", "reliable")
func req_pickup(idx: int) -> void:
	if not multiplayer.is_server() or idx < 0 or idx >= station.items.size():
		return
	var id := _sender()
	var it := station.items[idx]
	if it.holder == 0 and held_item_of(id) == null and players.has(id):
		it.holder = id


@rpc("any_peer", "call_local", "reliable")
func req_drop(pos: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var it := held_item_of(_sender())
	if it != null:
		it.holder = 0
		it.world_pos = pos


@rpc("any_peer", "call_local", "reliable")
func req_insert(fidx: int) -> void:
	if not multiplayer.is_server() or fidx < 0 or fidx >= station.faults.size():
		return
	var it := held_item_of(_sender())
	var f := station.faults[fidx]
	if it != null and it.kind == "fuse" and f.kind == Fault.Kind.PANEL and f.active:
		_resolve(f)
		it.holder = 0
		it.world_pos = it.home  # sigorta depoya "geri döner" (yenisi gelir)


@rpc("any_peer", "call_local", "unreliable")
func req_spray(fidx: int, amount: float) -> void:
	if not multiplayer.is_server() or fidx < 0 or fidx >= station.faults.size():
		return
	var it := held_item_of(_sender())
	var f := station.faults[fidx]
	if it != null and it.kind == "ext" and f.kind == Fault.Kind.FIRE and f.active:
		f.value -= clampf(amount, 0.0, 0.05)
		if f.value <= 0.0:
			_resolve(f)


@rpc("any_peer", "call_local", "unreliable")
func req_repair(fidx: int, amount: float) -> void:
	if not multiplayer.is_server() or fidx < 0 or fidx >= station.faults.size():
		return
	var f := station.faults[fidx]
	if f.kind == Fault.Kind.LEAK and f.active:
		f.value += clampf(amount, 0.0, 0.05) / LEAK_TIME
		if f.value >= 1.0:
			_resolve(f)


@rpc("any_peer", "call_local", "unreliable")
func req_valve(fidx: int, which: int, _amount: float) -> void:
	if not multiplayer.is_server() or fidx < 0 or fidx >= station.faults.size() or which < 0 or which > 1:
		return
	var f := station.faults[fidx]
	if f.kind != Fault.Kind.COOL or not f.active:
		return
	var vt: Array = valve_t.get(fidx, [-1000, -1000])
	vt[which] = Engine.get_physics_frames()
	valve_t[fidx] = vt


@rpc("any_peer", "call_local", "reliable")
func req_solve(fidx: int) -> void:
	if not multiplayer.is_server() or fidx < 0 or fidx >= station.faults.size():
		return
	var f := station.faults[fidx]
	if f.kind == Fault.Kind.WIRES and f.active:
		_resolve(f)


## Kablo bulmacasını yerel oyuncuda açar (bulmaca yerel, sonuç host'a bildirilir).
func open_wires(fidx: int) -> void:
	if puzzle != null:
		return
	puzzle = WirePuzzle.new()
	add_child(puzzle)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	puzzle.solved.connect(func() -> void:
		req_solve.rpc_id(1, fidx)
		_close_puzzle())
	puzzle.closed.connect(_close_puzzle)


func _close_puzzle() -> void:
	if puzzle != null:
		puzzle.queue_free()
		puzzle = null
	_capture()


@rpc("any_peer", "call_local", "reliable")
func req_weld_check(fidx: int, ok: bool) -> void:
	if not multiplayer.is_server() or fidx < 0 or fidx >= station.faults.size():
		return
	var f := station.faults[fidx]
	if f.kind == Fault.Kind.LEAK and f.active:
		f.value = maxf(0.0, f.value + (0.2 if ok else -0.15))
		if f.value >= 1.0:
			_resolve(f)


@rpc("any_peer", "call_local", "reliable")
func req_deposit() -> void:
	if not multiplayer.is_server():
		return
	var id := _sender()
	var it := held_item_of(id)
	if it == null or it.kind != "o2":
		return
	o2 = minf(100.0, o2 + O2_CAN)
	it.holder = -1
	it.world_pos = it.home
	can_cd[it.index] = CAN_COOLDOWN
	var who: String = names.get(id, "Biri")
	announce.rpc("%s jeneratöre oksijen tüpü bağladı  +%d%%" % [who, int(O2_CAN)], Color(0.4, 1.0, 1.0), 0.0, "deposit")


## Host'tan herkese büyük duyuru (olaylar, yangının yayılması, ikmal).
@rpc("authority", "call_local", "reliable")
func announce(text: String, col: Color, shake: float, snd := "") -> void:
	hud.banner(text, col)
	if snd != "":
		Sfx.play2d(snd)
		if snd == "warn" and text.begins_with("METEOR"):
			Sfx.play2d("rumble")
	if shake >= 1.0:
		_duck = 1.6  # çarpma anında ortam sesleri kısılır
		hud.flash(Color(1.0, 0.92, 0.85), 0.55)
	elif shake > 0.0:
		hud.flash(col, 0.25)
	if shake > 0.0 and local_player != null:
		local_player.shake(shake)


# ------------------------------------------------------------------ simülasyon (host)

func start_shift() -> void:
	phase = Phase.PLAYING
	o2 = 100.0
	time_left = SHIFT_TIME
	elapsed = 0.0
	next_fault = 8.0
	fixed_count = 0
	can_cd.clear()
	valve_t.clear()
	events = [[80.0, "meteor", false], [160.0, "surge", false], [230.0, "meteor", false], [275.0, "meteor", false]]
	for f in station.faults:
		f.active = false
		f.value = 0.0
		f.hot_t = 0.0
	for it in station.items:
		it.holder = 0
		it.world_pos = it.home


func _simulate(delta: float) -> void:
	elapsed += delta
	time_left = maxf(0.0, time_left - delta)
	var rate := -0.45 + (1.0 if not panel_broken("gen") else 0.0)
	for f in station.faults:
		if not f.active:
			continue
		match f.kind:
			Fault.Kind.FIRE:
				f.value = minf(1.0, f.value + 0.035 * delta)
				rate -= 0.6 * f.value
				f.hot_t = f.hot_t + delta if f.value >= 0.999 else 0.0
				if f.hot_t >= SPREAD_TIME and f.spread_to >= 0:
					f.hot_t = 0.0
					var g := station.faults[f.spread_to]
					if not g.active:
						g.active = true
						g.value = 0.4 if g.kind == Fault.Kind.FIRE else 0.0
						announce.rpc("YANGIN YAYILDI!  %s  →  %s" % [f.room, g.short_title() if g.kind == Fault.Kind.PANEL else g.room],
							Color(1.0, 0.5, 0.15), 0.4, "ignite")
			Fault.Kind.LEAK:
				rate -= 1.5
			Fault.Kind.WIRES:
				rate -= 0.5
			Fault.Kind.COOL:
				rate -= 1.0
				var vt: Array = valve_t.get(f.index, [-1000, -1000])
				var now := Engine.get_physics_frames()
				var held := int(now - int(vt[0]) < VALVE_WINDOW) + int(now - int(vt[1]) < VALVE_WINDOW)
				f.value += [0.0, 0.09, 0.3][held] * delta
				if f.value >= 1.0:
					_resolve(f)
					valve_t.erase(f.index)
	o2 = clampf(o2 + rate * delta, 0.0, 100.0)

	next_fault -= delta
	if next_fault <= 0.0:
		_spawn_fault()
		var k := clampf(elapsed / SHIFT_TIME, 0.0, 1.0)
		var interval := lerpf(16.0, 7.0, k) / (1.0 + 0.3 * float(players.size() - 1))
		next_fault = interval * randf_range(0.8, 1.2)

	for e in events:
		if not e[2] and elapsed >= e[0] - 6.0:
			e[2] = true
			if e[1] == "meteor":
				announce.rpc("METEOR YAĞMURU YAKLAŞIYOR!  Sızıntılara hazır olun", Color(1.0, 0.35, 0.25), 0.0, "warn")
			else:
				announce.rpc("GÜÇ DALGALANMASI ALGILANDI!  Sigortalar tehlikede", Color(1.0, 0.8, 0.2), 0.0, "warn")
		if e[2] and e[0] >= 0.0 and elapsed >= e[0]:
			_run_event(e[1])
			e[0] = -1.0

	for idx in can_cd.keys():
		can_cd[idx] -= delta
		if can_cd[idx] <= 0.0:
			can_cd.erase(idx)
			station.items[idx].holder = 0
			station.items[idx].world_pos = station.items[idx].home

	if o2 <= 0.0:
		phase = Phase.LOST
	elif time_left <= 0.0:
		phase = Phase.WON


func _run_event(kind: String) -> void:
	var want := Fault.Kind.LEAK if kind == "meteor" else Fault.Kind.PANEL
	var free: Array[Fault] = []
	for f in station.faults:
		if f.kind == want and not f.active:
			free.append(f)
	free.shuffle()
	var n := 2 if elapsed < 200.0 else 3
	for i in mini(n, free.size()):
		free[i].active = true
		free[i].value = 0.0
	if kind == "meteor":
		announce.rpc("ÇARPMA!  Gövdede birden fazla delik açıldı", Color(1.0, 0.3, 0.2), 1.0, "impact")
	else:
		announce.rpc("GÜÇ DALGALANMASI!  Sigortalar yandı", Color(1.0, 0.8, 0.2), 0.7, "surge")


func _spawn_fault() -> void:
	var free: Array[Fault] = []
	for f in station.faults:
		if not f.active:
			free.append(f)
	if free.is_empty():
		return
	var f: Fault = free.pick_random()
	f.active = true
	f.value = 0.3 if f.kind == Fault.Kind.FIRE else 0.0


func _pack() -> Array:
	var fs := PackedFloat32Array()
	for f in station.faults:
		fs.append(1.0 if f.active else 0.0)
		fs.append(f.value)
	var holders := PackedInt32Array()
	var poss := PackedVector3Array()
	for it in station.items:
		holders.append(it.holder)
		poss.append(it.world_pos)
	return [phase, o2, time_left, fixed_count, fs, holders, poss]


@rpc("authority", "unreliable_ordered")
func world_state(data: Array) -> void:
	if multiplayer.is_server():
		return
	state_msec = Time.get_ticks_msec()
	phase = data[0]
	o2 = data[1]
	time_left = data[2]
	fixed_count = data[3]
	var fs: PackedFloat32Array = data[4]
	for i in station.faults.size():
		station.faults[i].active = fs[i * 2] > 0.5
		station.faults[i].value = fs[i * 2 + 1]
	var holders: PackedInt32Array = data[5]
	var poss: PackedVector3Array = data[6]
	for i in station.items.size():
		station.items[i].holder = holders[i]
		station.items[i].world_pos = poss[i]


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	if phase == Phase.PLAYING:
		_simulate(delta)
	if multiplayer.get_peers().size() > 0:
		_bcast -= delta
		if _bcast <= 0.0:
			_bcast = 0.05
			world_state.rpc(_pack())


func _volume_rows(parent: Control, compact := false) -> void:
	var rows := [["genel", "Ses"]] if compact else [["genel", "Genel"], ["efekt", "Efekt"], ["ortam", "Ortam"]]
	for r in rows:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 12)
		var l := Hud.make_label(r[1], 18)
		l.custom_minimum_size = Vector2(70, 0)
		hb.add_child(l)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = Sfx.get_volume(r[0])
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var key: String = r[0]
		sl.value_changed.connect(func(v: float) -> void: Sfx.set_volume(key, v))
		sl.drag_ended.connect(func(_changed: bool) -> void:
			Sfx.save_settings()
			Sfx.play2d({"genel": "click", "efekt": "pickup", "ortam": "creak"}[key]))  # kulaktan deneme
		hb.add_child(sl)
		parent.add_child(hb)


## Rastgele uzak gıcırtı / boru vuruşu: boş istasyon "canlı" hissettirir.
func _ambient_event() -> void:
	if local_player == null:
		return
	var ang := randf() * TAU
	var d := randf_range(7.0, 16.0)
	var pos := local_player.global_position + Vector3(cos(ang) * d, 1.5, sin(ang) * d)
	Sfx.play3d("creak" if randf() < 0.6 else "knock", pos, 0.0, randf_range(0.85, 1.15))


func _update_audio(any_fault: bool, delta: float) -> void:
	var playing := phase == Phase.PLAYING
	# alarm: arıza varken odalardaki lambalardan, hafif kaymalı çalar
	var want_alarm := playing and any_fault
	for a in _alarm3d:
		if want_alarm != a.playing:
			if want_alarm:
				a.play(randf())
			else:
				a.stop()
	# oksijen azalınca kalp atışı ve nefes
	var low := playing and o2 < 30.0
	for p in [_heart, _breath]:
		if low != p.playing:
			if low:
				p.play()
			else:
				p.stop()
	if low:
		var k := clampf((30.0 - o2) / 30.0, 0.0, 1.0)
		_heart.volume_db = lerpf(-8.0, 3.0, k)
		_heart.pitch_scale = lerpf(1.0, 1.5, k)
		_breath.volume_db = lerpf(-8.0, 2.0, k)
		_breath.pitch_scale = lerpf(0.9, 1.3, k)
	# kulak tıkanması: oksijen azaldıkça yüksek sesler kesilir; kaybedince tamamen boğuk
	var want_muffle := 0.0
	if playing:
		want_muffle = clampf((22.0 - o2) / 22.0, 0.0, 1.0)
	elif phase == Phase.LOST:
		want_muffle = 0.85
	_muffle = move_toward(_muffle, want_muffle, delta * 0.7)
	Sfx.set_muffle(_muffle)
	# büyük olaylarda ortam sesi geçici kısılır
	_duck = maxf(0.0, _duck - delta)
	Sfx.set_duck(-12.0 * clampf(_duck / 0.8, 0.0, 1.0))
	# jeneratör: sigortası yanınca düşük ve kısık, duvar ardında boğuk
	var gen_ok := not panel_broken("gen")
	_gen.pitch_scale = 1.0 if gen_ok else 0.55 + 0.1 * sin(_t * 9.0)
	_occ_t -= delta
	if _occ_t <= 0.0:
		_occ_t = 0.2
		Sfx.update_occlusion(_gen)
	Sfx.apply_level(_gen, 0.0 if gen_ok else -6.0)
	_hum.volume_db = 0.0 if not panel_broken("lights") else -5.0
	# rastgele uzak gıcırtılar
	if playing:
		_amb_t -= delta
		if _amb_t <= 0.0:
			_amb_t = randf_range(14.0, 32.0)
			_ambient_event()


func _process(delta: float) -> void:
	_t += delta
	var quiet := phase != _last_phase
	if quiet and _last_phase == Phase.PLAYING:
		if phase == Phase.WON:
			Sfx.play2d("win")
		elif phase == Phase.LOST:
			Sfx.play2d("lose")
	_last_phase = phase
	var any := false
	var comms_ok := not panel_broken("comms")
	for i in station.faults.size():
		var f := station.faults[i]
		if f.active:
			any = true
		if f.active != _prev_active[i]:
			_prev_active[i] = f.active
			if quiet or phase != Phase.PLAYING:
				continue
			if f.active:
				var msg := f.title() if (comms_ok or f.role == "comms") else "Bilinmeyen arıza!"
				hud.notice("UYARI:  " + msg, Color(1.0, 0.4, 0.35))
				f.on_start()
			else:
				hud.notice("Onarıldı:  " + f.title(), Color(0.45, 1.0, 0.6))
				f.on_fixed()
	station.update_env(_t, any and phase == Phase.PLAYING, not panel_broken("lights"), not panel_broken("gen"))
	_update_audio(any, delta)
	if phase == Phase.MENU:
		menu_cam.position.z = 0.6 + sin(_t * 0.2) * 0.8
	else:
		hud.refresh(self, local_player, _t)
