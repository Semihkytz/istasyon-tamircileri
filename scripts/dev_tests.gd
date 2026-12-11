extends Node
class_name DevTests
## Geliştirici testleri (oyuncu görmez):
##   -- --selftest          tek oyunculu mantık testi
##   -- --nettest --autohost / --autojoin=IP   iki süreçli ağ testi
##   -- --shots=KLASÖR      ekran görüntüleri

var game: StationGame
var f := 0
var results := {}
var _pos0 := Vector3.ZERO
var _start := -1
var _host_saw := false
var _req_sent := false
var _v := 0.0
var _wp: WirePuzzle = null


func _physics_process(delta: float) -> void:
	f += 1
	if game.args.has("selftest"):
		_selftest(delta)
	elif game.args.has("shots"):
		_shots()
	elif game.args.has("steamhost"):
		_steam_host()
	elif game.args.has("nettest"):
		if game.multiplayer.is_server():
			_net_host()
		else:
			_net_client()


func _selftest(delta: float) -> void:
	var g := game
	var p := g.local_player
	var st := g.station
	match f:
		3:
			results["spawn"] = p != null
			results["map_loaded"] = g.map_id == int(g.args.get("map", "0")) and g.station.faults.size() == 13
			var ok := true
			for n in Sfx.all_names():
				var w := Sfx.stream(n)
				if w == null or w.data.size() < 400:
					ok = false
			results["sounds_built"] = ok
			results["audio_buses"] = AudioServer.get_bus_index("Efekt") != -1 \
				and AudioServer.get_bus_index("Ortam") != -1 and AudioServer.get_bus_index("Arayuz") != -1
			var t0 := Time.get_ticks_msec()
			Sfx._streams.clear()
			Sfx.preload_all()
			print("SELFTEST ses sentezi: ", Time.get_ticks_msec() - t0, " ms")
		10:
			if g.map_id == 0:
				var wo := g.get_world_3d()
				results["sound_blocked_by_wall"] = Sfx.is_occluded(wo, Vector3(7, 1.6, 0), Vector3(0, 1.5, 8))
				results["sound_clear_in_room"] = not Sfx.is_occluded(wo, Vector3(3, 1.6, 8), Vector3(10, 1.5, 11))
		5:
			g.start_shift()
			g.next_fault = 99999.0
			results["events_scheduled"] = g.events.size() == 4
			g.events.clear()
			_pos0 = p.global_position
			Input.action_press("move_forward")
		45:
			Input.action_release("move_forward")
			results["move"] = p.global_position.distance_to(_pos0) > 1.0
			g.req_pickup.rpc_id(1, 3)
		48:
			results["pickup"] = g.held_item_of(1) == st.items[3]
			st.faults[0].active = true
			st.faults[0].value = 1.0
		270:
			results["extinguish"] = not st.faults[0].active
			st.faults[4].active = true
			g.o2 = 80.0
		330:
			results["leak_drains_o2"] = g.o2 < 80.0
			g.req_drop.rpc_id(1, Vector3(35, 0, -5))
		332:
			results["drop"] = g.held_item_of(1) == null
		340:
			_v = st.faults[4].value
			g.req_weld_check.rpc_id(1, 4, true)
		342:
			results["weld_check_good"] = st.faults[4].value > _v + 0.15
			_v = st.faults[4].value
			g.req_weld_check.rpc_id(1, 4, false)
		344:
			results["weld_check_bad"] = st.faults[4].value < _v - 0.1
			g.req_weld_check.rpc_id(1, 4, true)
			g.req_weld_check.rpc_id(1, 4, true)
		600:
			results["leak_repair"] = not st.faults[4].active
			st.faults[7].active = true
			g.req_pickup.rpc_id(1, 0)
		603:
			g.req_insert.rpc_id(1, 7)
		606:
			results["fuse_fix"] = not st.faults[7].active and st.items[0].holder == 0
			g.o2 = 50.0
			g.req_pickup.rpc_id(1, 6)
		609:
			g.req_deposit.rpc_id(1)
		612:
			results["o2_canister"] = g.o2 >= 69.0 and st.items[6].holder == -1 and g.can_cd.has(6)
			g.can_cd[6] = 0.05
			st.faults[1].active = true
			st.faults[1].value = 1.0
			st.faults[1].hot_t = StationGame.SPREAD_TIME - 0.1
		640:
			results["canister_respawn"] = st.items[6].holder == 0
			results["fire_spreads"] = st.faults[8].active
			g.elapsed = 100.0
			g.events = [[100.5, "meteor", true]]
		645:
			st.faults[10].active = true
			_wp = WirePuzzle.new()
			g.add_child(_wp)
		647:
			var wrong := -1
			for j in 4:
				if _wp.right[j] != _wp.left[0]:
					wrong = j
					break
			results["wire_wrong_rejected"] = not _wp.try_connect(0, wrong)
			for i in 4:
				for j in 4:
					if _wp.right[j] == _wp.left[i]:
						_wp.try_connect(i, j)
			results["wire_puzzle_done"] = _wp.is_done()
			g.req_solve.rpc_id(1, 10)
		649:
			results["wire_fixed"] = not st.faults[10].active
			_wp.queue_free()
			st.faults[12].active = true
			st.faults[12].value = 0.0
		661:
			var cv: float = st.faults[12].value
			results["cool_one_valve_slow"] = cv > 0.005 and cv < 0.2
			st.faults[12].value = 0.9
		690:
			results["cool_both_valves"] = not st.faults[12].active
		700:
			var leaks := 0
			for fl in st.faults:
				if fl.kind == Fault.Kind.LEAK and fl.active:
					leaks += 1
			results["meteor_event"] = leaks >= 2
			for fl in st.faults:
				fl.active = true
				fl.value = 0.5 if fl.kind == Fault.Kind.FIRE else 0.0
			g.o2 = 3.0
		800:
			results["o2_lose"] = g.phase == StationGame.Phase.LOST
			_finish("SELFTEST")
	if f > 48 and f < 270 and st.faults[0].active:
		g.req_spray.rpc_id(1, 0, StationGame.SPRAY_RATE * delta)
	if f > 332 and f < 600 and st.faults[4].active:
		g.req_repair.rpc_id(1, 4, delta)
	if f > 649 and f < 661 and st.faults[12].active:
		g.req_valve.rpc_id(1, 12, 0, delta)
	if f >= 662 and f < 690 and st.faults[12].active:
		g.req_valve.rpc_id(1, 12, 0, delta)
		g.req_valve.rpc_id(1, 12, 1, delta)


func _steam_host() -> void:
	var g := game
	if f == 400:
		var peer := g.multiplayer.multiplayer_peer
		results["steam_loaded"] = Net.steam_ok
		results["lobby_created"] = Net.steam_lobby_id != 0
		results["peer_is_steam"] = peer != null and peer.get_class() == "SteamMultiplayerPeer"
		results["host_id_is_1"] = g.multiplayer.get_unique_id() == 1 and g.multiplayer.is_server()
		results["entered_lobby"] = g.phase == StationGame.Phase.LOBBY and g.players.size() == 1
		var fr := Net.steam_friends()
		print("STEAMTEST arkadaslar: ", fr)
		g._refresh_invite()
		results["invite_ui"] = g._invite_box.get_child_count() >= 2
		print("STEAMTEST lobi id: ", Net.steam_lobby_id, "  status: ", Net.steam_status)
		_finish("STEAMTEST")


func _finish(tag: String) -> void:
	var ok := true
	for k in results:
		print(tag, " ", k, " = ", results[k])
		if not results[k]:
			ok = false
	print(tag, " ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)


func _net_host() -> void:
	var g := game
	if f == 5:
		g.load_map(1)
	if g.players.size() >= 2 and _start < 0:
		_start = f
	if _start > 0 and f == _start + 60:
		g.start_shift()
		g.next_fault = 99999.0
		g.station.faults[0].active = true
		g.station.faults[0].value = 0.5
	for it in g.station.items:
		if it.holder > 1:
			_host_saw = true
	if f == 900:
		results["client_joined"] = _start > 0
		results["client_picked_item"] = _host_saw
		_finish("NETTEST HOST")


func _net_client() -> void:
	var g := game
	if f > 700:
		results["timeout"] = false
		print("NETTEST CLIENT phase=", g.phase, " players=", g.players.size())
		_finish("NETTEST CLIENT")
		return
	if g.local_player == null:
		return
	var me := g.multiplayer.get_unique_id()
	if not _req_sent and g.phase == StationGame.Phase.PLAYING and g.station.faults[0].active and g.players.size() >= 2:
		g.req_pickup.rpc_id(1, 3)
		_req_sent = true
	if _req_sent and g.station.items[3].holder == me:
		results["map_synced"] = g.map_id == 1 and g.station.map_id == 1 and g.station.faults.size() == 13
		results["sees_host_player"] = g.players.has(1)
		results["sees_fire"] = g.station.faults[0].active
		results["holds_item"] = true
		_finish("NETTEST CLIENT")


const VIEWS := [
	["01_koridor", Vector3(1.5, 0.05, 0.6), -1.5708, -0.05, []],
	["02_kontrol_yangin", Vector3(10.0, 0.05, 4.0), 2.33, -0.12, []],
	["03_jenerator", Vector3(21.0, 0.05, 3.3), 3.1416, 0.0, []],
	["04_isiklar_gitti", Vector3(20.0, 0.05, 0.3), -1.5708, 0.0, [8]],
	["04b_kablo_kutusu", Vector3(17.0, 0.05, -6.0), 1.5708, 0.0, []],
	["04c_soğutma_vanasi", Vector3(19.0, 0.05, 9.6), 1.5708, 0.05, []],
]

const VIEWS2 := [
	["m2_01_merkez", Vector3(-9.0, 0.05, 0.0), -1.5708, -0.05, []],
	["m2_02_kontrol_yangin", Vector3(3.0, 0.05, 9.5), 2.14, -0.1, []],
	["m2_03_jenerator", Vector3(8.5, 0.05, 0.0), -1.5708, 0.0, []],
	["m2_04_soğutma_vanasi", Vector3(0.5, 0.05, -0.5), 2.2, 0.1, []],
	["m2_05_kablo_kutusu", Vector3(-17.0, 0.05, -5.0), 1.5708, 0.0, []],
	["m2_06_depo", Vector3(0.0, 0.05, -9.0), 3.1416 + 3.1416, -0.05, []],
]


func _views() -> Array:
	return VIEWS if game.map_id == 0 else VIEWS2


func _shots() -> void:
	var g := game
	if f == 20:
		_shot("00_menu")
	if f == 40:
		g._on_solo()
	if f == 45:
		g.start_shift()
		g.next_fault = 99999.0
		for i in [0, 4, 7, 10, 12]:
			g.station.faults[i].active = true
			g.station.faults[i].value = 0.8
		g.station.items[3].holder = 1
		g.o2 = 62.0
	for i in _views().size():
		var base := 60 + i * 50
		var v: Array = _views()[i]
		if f == base:
			for fi in v[4]:
				g.station.faults[fi].active = true
			g.local_player.flashlight_on = not (v[4] as Array).is_empty()
			g.local_player.set_view(v[1], v[2], v[3])
		if f == base + 40:
			_shot(v[0])
	var after := 60 + _views().size() * 50
	if f == after:
		g.local_player.flashlight_on = false
		g.station.faults[8].active = false
		g.station.faults[2].active = true
		g.station.faults[2].value = 1.0
		g.local_player.set_view(Vector3(30.0, 0.05, -0.4) if g.map_id == 0 else Vector3(-12.0, 0.05, -0.4), PI, 0.12)
	if f == after + 3:
		g.station.faults[4].active = true
	if f == after + 30:
		g.local_player.sc_active = true
		g.local_player.sc_pos = 0.3
		g.local_player.sc_zone = 0.55
		g.local_player.set_physics_process(false)
		g.announce("METEOR YAĞMURU YAKLAŞIYOR!  Sızıntılara hazır olun", Color(1.0, 0.35, 0.25), 0.0)
	if f == after + 34:
		g.local_player.welding = true
		g.local_player._update_fx()
		g.station.faults[4].on_start()
		g.announce("ÇARPMA!  Gövdede birden fazla delik açıldı", Color(1.0, 0.3, 0.2), 1.0, "impact")
	if f == after + 40:
		_shot("05_kaynak_minimap")
	if f == after + 45:
		g.hud.force_map = true
	if f == after + 60:
		_shot("06_harita")
	if f == after + 70:
		g.hud.force_map = false
		g.phase = StationGame.Phase.WON
		g.o2 = 72.0
	if f == after + 80:
		_shot("07_kazandin")
	if f == after + 85:
		g.phase = StationGame.Phase.PLAYING
		g.open_wires(10)
	if f == after + 90:
		g.puzzle.try_connect(0, g.puzzle.right.find(g.puzzle.left[0]))
		g.puzzle.sel = 1
	if f == after + 100:
		_shot("08_kablo_bulmacasi")
	if f == after + 110:
		get_tree().quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var dir := str(game.args["shots"])
	var img := game.get_viewport().get_texture().get_image()
	img.save_png(dir.path_join(name + ".png"))
	print("SHOT ", name)
