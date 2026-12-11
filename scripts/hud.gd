extends CanvasLayer
class_name Hud
## Ekran arayüzü: oksijen, kurtarma sayacı, arıza listesi, etkileşim ipucu, mesajlar.

const VIG_SHADER := """
shader_type canvas_item;
uniform float strength = 0.0;
void fragment() {
	float d = length(UV - vec2(0.5)) * 1.45;
	COLOR = vec4(0.75, 0.0, 0.02, smoothstep(0.35, 1.0, d) * strength);
}
"""

var o2_bar: ProgressBar
var o2_label: Label
var timer_label: Label
var faults_label: Label
var prompt_label: Label
var held_label: Label
var center_label: Label
var notice_label: Label
var banner_label: Label
var minimap: StationMap
var bigmap: StationMap
var sc_ctrl: Control
var _sc_p: CrewPlayer
var _fill: StyleBoxFlat
var _vig: ShaderMaterial
var _notice_t := 0.0
var _banner_t := 0.0
var force_map := false
var _flash: ColorRect
var _flash_a := 0.0  # sadece test ekran görüntüsü için


static func make_label(text: String, size: int, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", maxi(4, size / 5))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _placed(size: int, pos: Vector2, box: Vector2, align: HorizontalAlignment) -> Label:
	var l := make_label("", size)
	l.position = pos
	l.size = box
	l.horizontal_alignment = align
	add_child(l)
	return l


func _ready() -> void:
	var vig := ColorRect.new()
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vig = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = VIG_SHADER
	_vig.shader = sh
	vig.material = _vig
	add_child(vig)

	o2_label = _placed(16, Vector2(24, 14), Vector2(300, 22), HORIZONTAL_ALIGNMENT_LEFT)
	o2_bar = ProgressBar.new()
	o2_bar.position = Vector2(24, 40)
	o2_bar.size = Vector2(300, 20)
	o2_bar.show_percentage = false
	o2_bar.max_value = 100.0
	o2_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	bg.border_color = Color(1, 1, 1, 0.3)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(4)
	_fill = StyleBoxFlat.new()
	_fill.bg_color = Color(0.3, 0.85, 1.0)
	_fill.set_corner_radius_all(4)
	o2_bar.add_theme_stylebox_override("background", bg)
	o2_bar.add_theme_stylebox_override("fill", _fill)
	add_child(o2_bar)

	timer_label = _placed(24, Vector2(0, 14), Vector2(1280, 34), HORIZONTAL_ALIGNMENT_CENTER)
	faults_label = _placed(16, Vector2(830, 14), Vector2(426, 320), HORIZONTAL_ALIGNMENT_RIGHT)
	notice_label = _placed(24, Vector2(0, 190), Vector2(1280, 36), HORIZONTAL_ALIGNMENT_CENTER)
	prompt_label = _placed(20, Vector2(0, 396), Vector2(1280, 30), HORIZONTAL_ALIGNMENT_CENTER)
	held_label = _placed(18, Vector2(24, 670), Vector2(900, 30), HORIZONTAL_ALIGNMENT_LEFT)
	center_label = _placed(30, Vector2(0, 160), Vector2(1280, 320), HORIZONTAL_ALIGNMENT_CENTER)
	center_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	banner_label = _placed(34, Vector2(0, 236), Vector2(1280, 50), HORIZONTAL_ALIGNMENT_CENTER)

	sc_ctrl = Control.new()
	sc_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sc_ctrl.position = Vector2(440, 440)
	sc_ctrl.size = Vector2(400, 60)
	sc_ctrl.draw.connect(_draw_skill)
	add_child(sc_ctrl)

	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	add_child(_flash)

	minimap = StationMap.new()
	add_child(minimap)
	bigmap = StationMap.new()
	bigmap.big = true
	bigmap.visible = false
	add_child(bigmap)

	var dot := ColorRect.new()
	dot.color = Color(1, 1, 1, 0.85)
	dot.position = Vector2(638, 358)
	dot.size = Vector2(4, 4)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dot)


func notice(text: String, col: Color) -> void:
	notice_label.text = text
	notice_label.add_theme_color_override("font_color", col)
	_notice_t = 3.5


func flash(col: Color, strength: float) -> void:
	_flash.color = Color(col.r, col.g, col.b, 0.0)
	_flash_a = maxf(_flash_a, strength)


func banner(text: String, col: Color) -> void:
	banner_label.text = text
	banner_label.add_theme_color_override("font_color", col)
	_banner_t = 4.5


func _process(delta: float) -> void:
	_notice_t = maxf(0.0, _notice_t - delta)
	notice_label.modulate.a = clampf(_notice_t, 0.0, 1.0)
	_banner_t = maxf(0.0, _banner_t - delta)
	_flash_a = maxf(0.0, _flash_a - delta * 1.2)
	_flash.color.a = _flash_a
	banner_label.modulate.a = clampf(_banner_t, 0.0, 1.0) * (0.75 + 0.25 * sin(_banner_t * 14.0))
	var view := get_viewport().get_visible_rect().size
	minimap.layout(view)
	bigmap.layout(view)
	sc_ctrl.position = Vector2(view.x / 2.0 - 200.0, view.y / 2.0 + 70.0)


func _draw_skill() -> void:
	var p := _sc_p
	if p == null or not (p.sc_active or p.sc_result_t > 0.0):
		return
	var w := sc_ctrl.size.x
	var bar := Rect2(0, 22, w, 18)
	sc_ctrl.draw_rect(bar, Color(0, 0, 0, 0.6))
	sc_ctrl.draw_rect(Rect2(p.sc_zone * w, 22, CrewPlayer.SC_W * w, 18), Color(0.25, 1.0, 0.45, 0.9))
	sc_ctrl.draw_rect(bar, Color(1, 1, 1, 0.6), false, 2.0)
	var font := ThemeDB.fallback_font
	var txt := "Kaynak ayarı:  yeşil alanda  [Sol Tık]"
	var col := Color(1, 1, 1)
	if not p.sc_active:
		txt = "TAM İSABET!  +20%" if p.sc_result > 0 else "KIVILCIM!  Kaynak bozuldu  -15%"
		col = Color(0.4, 1.0, 0.5) if p.sc_result > 0 else Color(1.0, 0.4, 0.3)
	else:
		var x := clampf(p.sc_pos, 0.0, 1.0) * w
		sc_ctrl.draw_rect(Rect2(x - 2, 16, 4, 30), Color(1.0, 0.9, 0.3))
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	sc_ctrl.draw_string_outline(font, Vector2((w - tw) / 2.0, 12), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 5, Color(0, 0, 0, 0.9))
	sc_ctrl.draw_string(font, Vector2((w - tw) / 2.0, 12), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, col)


func refresh(g: StationGame, p: CrewPlayer, t: float) -> void:
	o2_bar.value = g.o2
	o2_label.text = "OKSİJEN  %d%%" % int(round(g.o2))
	_fill.bg_color = Color(1.0, 0.25, 0.2) if g.o2 < 30.0 else Color(0.3, 0.85, 1.0)

	# arıza listesi
	var comms_ok := not g.panel_broken("comms")
	var lines := PackedStringArray()
	for f in g.station.faults:
		if not f.active:
			continue
		if comms_ok or f.role == "comms":
			var extra := ""
			if f.kind == Fault.Kind.FIRE:
				extra = "  (%d%%)" % int(f.value * 100.0)
				if f.value >= 0.999:
					extra += "  YAYILIYOR!"
			elif f.kind == Fault.Kind.COOL:
				extra = "  (soğutma %d%%)" % int(f.value * 100.0)
			elif f.kind == Fault.Kind.LEAK and f.value > 0.0:
				extra = "  (onarım %d%%)" % int(f.value * 100.0)
			lines.append("! " + f.title() + extra)
		else:
			lines.append("! ???  (konum bilinmiyor)")
	var ft := ""
	if lines.size() > 0:
		ft = "ARIZALAR\n" + "\n".join(lines)
	if not comms_ok:
		ft += "\n\nİLETİŞİM KAPALI\nKontrol Odası paneline sigorta tak!"
	faults_label.text = ft

	# sayaç ve orta mesaj
	var server := g.multiplayer.is_server()
	match g.phase:
		StationGame.Phase.PLAYING:
			var s := int(ceil(g.time_left))
			timer_label.text = "Kurtarma gemisine  %d:%02d" % [s / 60, s % 60]
			center_label.text = ""
		StationGame.Phase.LOBBY:
			timer_label.text = "HAZIRLIK"
			var names := PackedStringArray()
			for pl in g.players.values():
				names.append(pl.display_name)
			var txt := "Ekip: %s\n\n" % ", ".join(names)
			txt = "Harita: %s\n" % StationGame.MAP_TITLES[g.map_id] + txt
			if server:
				txt += "Harita seç:  [1] %s    [2] %s\n" % [StationGame.MAP_TITLES[0], StationGame.MAP_TITLES[1]]
				txt += "Herkes geldiyse  [Enter]  ile vardiyayı başlat"
				if Net.is_online():
					txt += "\n" + Net.join_hint()
			else:
				txt += "Host'un vardiyayı başlatması bekleniyor..."
				if Time.get_ticks_msec() - g.state_msec > 2500:
					txt += "\n\nUYARI: Host'tan oyun verisi gelmiyor. Bağlantı sorunu var."
			center_label.text = txt
		StationGame.Phase.WON:
			timer_label.text = "KURTARMA GEMİSİ YANAŞTI"
			var stars := 3 if g.o2 >= 60.0 else (2 if g.o2 >= 30.0 else 1)
			center_label.text = "KURTARILDINIZ!\n%s\n%d arıza onarıldı  ·  kalan oksijen %d%%\n\n%s" % [
				"★".repeat(stars) + "☆".repeat(3 - stars), g.fixed_count, int(round(g.o2)),
				"[Enter]  yeni vardiya" if server else "Host yeni vardiya başlatabilir"]
		StationGame.Phase.LOST:
			var s2 := int(ceil(g.time_left))
			timer_label.text = ""
			center_label.text = "OKSİJEN BİTTİ\nKurtarma gemisine %d:%02d kalmıştı\n\n%s" % [s2 / 60, s2 % 60,
				"[Enter]  tekrar dene" if server else "Host tekrar başlatabilir"]

	# ipucu ve el
	prompt_label.text = p.prompt if p != null else ""
	var ht := ""
	if p != null:
		var h := g.held_item_of(p.peer_id)
		if h != null:
			ht = "Elinde: %s    [Q] bırak" % h.display_name
	if g.panel_broken("lights"):
		ht += ("    " if ht != "" else "") + "Işıklar gitti!  [F] fener"
	held_label.text = ht

	var playing := g.phase == StationGame.Phase.PLAYING or g.phase == StationGame.Phase.LOBBY
	var want_big := playing and (force_map or (Input.is_action_pressed("map") and g.input_enabled()))
	bigmap.visible = want_big
	if want_big:
		faults_label.text = ""
	minimap.visible = playing and not want_big
	minimap.game = g
	bigmap.game = g
	_sc_p = p if g.phase == StationGame.Phase.PLAYING else null
	sc_ctrl.queue_redraw()
	if g.phase != StationGame.Phase.PLAYING:
		faults_label.text = ""
		prompt_label.text = ""
		notice_label.text = ""
		_banner_t = 0.0

	var strength := 0.0
	if g.phase == StationGame.Phase.PLAYING:
		strength = clampf((35.0 - g.o2) / 35.0, 0.0, 1.0) * (0.55 + 0.45 * sin(t * 6.0))
	elif g.phase == StationGame.Phase.LOST:
		strength = 0.7
	_vig.set_shader_parameter("strength", strength)
