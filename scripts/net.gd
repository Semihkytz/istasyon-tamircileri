extends Node
## Ağ bağlantısı ve kontrol tuşları (autoload: Net).
## Şimdilik ENet (IP ile bağlantı). Steam'e geçerken sadece bu dosyadaki
## peer oluşturma kısmı SteamMultiplayerPeer ile değiştirilecek.

const PORT := 7777
const MAX_PLAYERS := 4

## Steam bilgisi: GodotSteam + SteamMultiplayerPeer eklentileri kuruluysa devreye girer,
## değilse her şey ENet (IP) ile eskisi gibi çalışır. Kurulum: STEAM-KURULUM.md
signal steam_join_requested(lobby_id: int)
signal steam_host_ready
signal steam_failed(message: String)
signal steam_event(text: String)

const LOBBY_FRIENDS_ONLY := 1

var last_message := ""
var player_name := "Tamirci"
var steam: Object = null
var steam_ok := false
var steam_status := "Steam eklentisi kurulu değil (internetten oynamak için port yönlendirme gerekir)"
var steam_lobby_id := 0
var steam_log: Array[String] = []
var pending_lobby_id := 0       # oyun açılmadan gelen davet (komut satırı) ya da menüden önce gelen davet
var _join_wait := -1.0


func _ready() -> void:
	Sfx.setup_audio()
	_setup_inputs()
	_steam_boot()


func _process(delta: float) -> void:
	if steam_ok:
		steam.call("run_callbacks")
	if _join_wait > 0.0:
		_join_wait -= delta
		var p := multiplayer.multiplayer_peer
		if p != null and p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_join_wait = -1.0
		elif _join_wait <= 0.0:
			_join_wait = -1.0
			leave()
			steam_failed.emit("Host'a bağlanılamadı (zaman aşımı). Host oyunu açık mı? İkiniz de aynı sürümü mü çalıştırıyorsunuz?")


## Tanı kaydı: ekranda (menü durum satırı) ve user://steam_log.txt içinde görünür.
func slog(text: String) -> void:
	print("[STEAM] ", text)
	steam_log.append(text)
	if steam_log.size() > 30:
		steam_log.pop_front()
	var path := "user://steam_log.txt"
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f != null:
		f.seek_end()
		f.store_line("%s  %s" % [Time.get_time_string_from_system(), text])
	steam_event.emit(text)


func _steam_boot() -> void:
	if not (Engine.has_singleton("Steam") and ClassDB.class_exists("SteamMultiplayerPeer")):
		return
	steam = Engine.get_singleton("Steam")
	var r = steam.call("steamInitEx")
	var ok := r is Dictionary and int(r.get("status", 1)) == 0
	if not ok:
		steam = null
		steam_status = "Steam başlatılamadı (Steam istemcisi açık mı?)"
		return
	steam_ok = true
	steam.call("initRelayNetworkAccess")  # Steam'in doğrudan/relay bağlantısı için gerekli
	player_name = str(steam.call("getPersonaName"))
	steam_status = "Steam bağlı: %s" % player_name
	# arkadaş davetini kabul edince / "Oyuna katıl" deyince
	steam.connect("join_requested", Callable(self, "_on_steam_join_requested"))
	# Steam üzerinden oyun açılırken verilen +connect_lobby <id>
	var args := OS.get_cmdline_args()
	var i := args.find("+connect_lobby")
	if i >= 0 and i + 1 < args.size():
		pending_lobby_id = int(args[i + 1])
		slog("Davetle açıldı, lobi %d" % pending_lobby_id)


func _on_steam_join_requested(lobby_id: int, _friend_id: int) -> void:
	slog("Davet alındı, lobi %d" % lobby_id)
	pending_lobby_id = lobby_id
	steam_join_requested.emit(lobby_id)


## Oyun içi davet için Steam arkadaş listesi: [{id, name, online, in_game}], çevrimiçi olanlar önce.
func steam_friends() -> Array:
	var out: Array = []
	if not steam_ok:
		return out
	var n := int(steam.call("getFriendCount", 4))  # 4 = yakın arkadaşlar
	for i in n:
		var fid: int = int(steam.call("getFriendByIndex", i, 4))
		var state := int(steam.call("getFriendPersonaState", fid))
		if state == 0:
			continue  # çevrimdışı
		var game = steam.call("getFriendGamePlayed", fid)
		var gid := 0
		if game is Dictionary:
			gid = int(game.get("id", 0))
		out.append({"id": fid, "name": str(steam.call("getFriendPersonaName", fid)), "in_game": gid == int(steam.call("getAppID"))})
	out.sort_custom(func(a, b) -> bool: return (a.in_game and not b.in_game) or (a.in_game == b.in_game and a.name.naturalnocasecmp_to(b.name) < 0))
	return out


func steam_invite(friend_id: int) -> bool:
	if not steam_ok or steam_lobby_id == 0:
		return false
	var ok := bool(steam.call("inviteUserToLobby", steam_lobby_id, friend_id))
	slog("Davet gönderildi: %s (%s)" % [str(steam.call("getFriendPersonaName", friend_id)), "tamam" if ok else "başarısız"])
	return ok


## Host: önce Steam lobisi açılır, hazır olunca SteamMultiplayerPeer sunucu olur.
func start_steam_host() -> Error:
	if not steam_ok:
		return ERR_UNAVAILABLE
	steam.connect("lobby_created", Callable(self, "_on_steam_lobby_created"), CONNECT_ONE_SHOT)
	slog("Lobi kuruluyor...")
	steam.call("createLobby", LOBBY_FRIENDS_ONLY, MAX_PLAYERS)
	return OK


func _on_steam_lobby_created(result: int, lobby_id: int) -> void:
	if result != 1:  # k_EResultOK
		steam_failed.emit("Steam lobisi kurulamadı (hata %d)." % result)
		return
	var peer = ClassDB.instantiate("SteamMultiplayerPeer")
	var err: int = peer.call("host_with_lobby", lobby_id)
	if err != OK:
		steam_failed.emit("Steam ağ bağlantısı başlatılamadı (hata %d)." % err)
		return
	multiplayer.multiplayer_peer = peer
	steam_lobby_id = lobby_id
	steam.call("setLobbyJoinable", lobby_id, true)
	slog("Lobi hazır: %d" % lobby_id)
	steam_host_ready.emit()


## İstemci: önce lobiye girilir, sonra SteamMultiplayerPeer host'a bağlanır.
func start_steam_join(lobby_id: int) -> Error:
	if not steam_ok:
		return ERR_UNAVAILABLE
	pending_lobby_id = 0
	slog("Lobiye giriliyor: %d" % lobby_id)
	steam.connect("lobby_joined", Callable(self, "_on_steam_lobby_joined"), CONNECT_ONE_SHOT)
	steam.call("joinLobby", lobby_id)
	return OK


func _on_steam_lobby_joined(lobby: int, _permissions: int, _locked: bool, response: int) -> void:
	slog("Lobi yanıtı: kod %d" % response)
	if response != 1:  # k_EChatRoomEnterResponseSuccess
		steam_failed.emit("Steam lobisine girilemedi (kod %d). Lobi dolu ya da kapanmış olabilir." % response)
		return
	var peer = ClassDB.instantiate("SteamMultiplayerPeer")
	var err: int = peer.call("connect_to_lobby", lobby)
	if err != OK:
		steam_failed.emit("Host'a bağlanılamadı (hata %d)." % err)
		return
	multiplayer.multiplayer_peer = peer
	steam_lobby_id = lobby
	_join_wait = 20.0
	slog("Lobiye girildi, host'a bağlanılıyor...")


## Lobi ekranında gösterilecek "arkadaşlar nasıl katılır" yazısı.
func join_hint() -> String:
	if steam_lobby_id != 0:
		return "Steam: [Shift+Tab] ile arkadaş listesini aç ve davet et. Lobi kodu: %d" % steam_lobby_id
	return "Arkadaşların bu IP ile katılabilir:  %s" % "  /  ".join(local_ips())


func _key(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)


func _mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var e := InputEventMouseButton.new()
	e.button_index = button
	InputMap.action_add_event(action, e)


func _setup_inputs() -> void:
	_key("move_forward", [KEY_W, KEY_UP])
	_key("move_back", [KEY_S, KEY_DOWN])
	_key("move_left", [KEY_A, KEY_LEFT])
	_key("move_right", [KEY_D, KEY_RIGHT])
	_key("jump", [KEY_SPACE])
	_key("sprint", [KEY_SHIFT])
	_key("interact", [KEY_E])
	_key("drop", [KEY_Q])
	_key("flashlight", [KEY_F])
	_key("map", [KEY_TAB, KEY_M])
	_key("map_1", [KEY_1, KEY_KP_1])
	_key("map_2", [KEY_2, KEY_KP_2])
	_key("start", [KEY_ENTER, KEY_KP_ENTER])
	_mouse("use", MOUSE_BUTTON_LEFT)


func start_solo() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func start_host() -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PLAYERS)
	if err == OK:
		multiplayer.multiplayer_peer = peer
	return err


func start_join(ip: String) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, PORT)
	if err == OK:
		multiplayer.multiplayer_peer = peer
	return err


func leave() -> void:
	steam_lobby_id = 0
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func is_online() -> bool:
	var p := multiplayer.multiplayer_peer
	return p != null and not (p is OfflineMultiplayerPeer)


func local_ips() -> PackedStringArray:
	var out := PackedStringArray()
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254"):
			out.append(a)
	return out
