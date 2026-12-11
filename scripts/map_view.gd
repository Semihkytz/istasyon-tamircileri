extends Control
class_name StationMap
## Kuşbakışı istasyon haritası. Köşede küçük harita, [Tab] / [M] basılıyken büyük harita.
## Odalar, oyuncular, arızalar (iletişim çalışıyorsa) ve yerdeki eşyalar görünür.

const PAD := 10.0

var game: StationGame
var big := false
var s := 7.0  # piksel / metre
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func layout(view: Vector2) -> void:
	var b := Rect2(0, 0, 42, 28)
	if game != null and game.station != null:
		b = game.station.bounds
	if big:
		s = minf((view.x - 160.0) / b.size.x, (view.y - 170.0) / b.size.y)
		size = b.size * s + Vector2.ONE * PAD * 2.0
		position = (view - size) / 2.0 + Vector2(0, 20)
	else:
		s = 270.0 / b.size.x
		size = b.size * s + Vector2.ONE * PAD * 2.0
		position = view - size - Vector2(16, 16)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func w2m(p: Vector3) -> Vector2:
	var b := game.station.bounds
	return Vector2(PAD + (p.x - b.position.x) * s, PAD + (b.position.y + b.size.y - p.z) * s)


func _rect(r: Rect2) -> Rect2:
	var a := w2m(Vector3(r.position.x, 0, r.position.y + r.size.y))
	return Rect2(a, r.size * s)


func _text(txt: String, center: Vector2, fsize: int, col: Color) -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var pos := center + Vector2(-w / 2.0, fsize * 0.35)
	draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 4, Color(0, 0, 0, 0.9))
	draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


func _draw() -> void:
	if game == null or game.station == null:
		return
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.05, 0.09, 0.82 if big else 0.6)
	bg.border_color = Color(0.3, 0.75, 0.9, 0.7)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(8)
	draw_style_box(bg, Rect2(Vector2.ZERO, size))

	var room_col := Color(0.09, 0.17, 0.24)
	var line := Color(0.35, 0.7, 0.85)
	var st := game.station
	for r in st.rooms:
		var rr := _rect(r[1])
		draw_rect(rr, room_col)
		draw_rect(rr, line, false, 1.5)
	for h in st.halls:
		draw_rect(_rect(h[1]), Color(0.12, 0.2, 0.27))
		draw_rect(_rect(h[1]), line, false, 1.5)
	# kapılar: [merkez x, merkez z, x boyunca mı, genişlik]
	for d in st.map_doors:
		var half: float = float(d[3]) / 2.0 - 0.1
		var a := w2m(Vector3(d[0] - (half if d[2] else 0.0), 0, d[1] - (0.0 if d[2] else half)))
		var b := w2m(Vector3(d[0] + (half if d[2] else 0.0), 0, d[1] + (0.0 if d[2] else half)))
		draw_line(a, b, Color(0.12, 0.2, 0.27), 4.0)
	if big:
		for r in st.rooms:
			var rr := _rect(r[1])
			_text(r[0], rr.position + Vector2(rr.size.x / 2.0, 16), 15, Color(0.6, 0.85, 1.0, 0.9))
		for h in st.halls:
			var hr := _rect(h[1])
			_text(h[0], hr.position + hr.size / 2.0, 13, Color(0.6, 0.85, 1.0, 0.6))

	# jeneratör tüp girişi
	var intake := w2m(st.intake_pos)
	draw_rect(Rect2(intake - Vector2(4, 4), Vector2(8, 8)), Color(0.3, 1.0, 0.6), false, 2.0)

	# yerdeki eşyalar
	var dot_r := 3.0 if not big else 5.0
	for it in game.station.items:
		if it.holder != 0:
			continue
		var c := Color(1.0, 0.8, 0.2)
		if it.kind == "ext":
			c = Color(1.0, 0.25, 0.2)
		elif it.kind == "o2":
			c = Color(0.3, 1.0, 1.0)
		var p := w2m(it.world_pos)
		draw_circle(p, dot_r, c)
		draw_circle(p, dot_r, Color(0, 0, 0, 0.8), false, 1.0)

	# arızalar
	var comms_ok := not game.panel_broken("comms")
	var blink := 0.55 + 0.45 * sin(_t * 9.0)
	for f in game.station.faults:
		if not f.active:
			continue
		var p := w2m(f.global_position)
		if not comms_ok and f.role != "comms":
			continue
		var c := Color(1.0, 0.45, 0.1)
		var tag := "YANGIN"
		match f.kind:
			Fault.Kind.LEAK:
				c = Color(0.75, 0.9, 1.0)
				tag = "SIZINTI"
			Fault.Kind.PANEL:
				c = Color(1.0, 0.85, 0.2)
				tag = "SİGORTA"
			Fault.Kind.WIRES:
				c = Color(0.5, 0.8, 1.0)
				tag = "KISA DEVRE"
			Fault.Kind.COOL:
				c = Color(1.0, 0.4, 0.55)
				tag = "SOĞUTMA"
		var rad := (7.0 if not big else 13.0) * (1.0 + 0.25 * blink)
		draw_circle(p, rad, Color(1.0, 0.1, 0.05, 0.35 * blink))
		draw_circle(p, rad * 0.55, c)
		draw_circle(p, rad * 0.55, Color(0.2, 0, 0), false, 1.5)
		if big:
			_text(tag, p + Vector2(0, rad + 10), 13, c)
	if not comms_ok:
		_text("İLETİŞİM KAPALI - arızalar görünmüyor", Vector2(size.x / 2.0, size.y - 14),
			16 if big else 12, Color(1.0, 0.4, 0.3, blink))

	# oyuncular
	for pl in game.players.values():
		var p := w2m(pl.global_position)
		var fwd := Vector2(-sin(pl.rotation.y), cos(pl.rotation.y))  # -Z ileri, haritada z yukarı
		var pr := 5.0 if not big else 8.0
		if pl.is_local:
			var tip := p + fwd * pr * 2.2
			var side := Vector2(-fwd.y, fwd.x) * pr * 0.9
			draw_colored_polygon(PackedVector2Array([tip, p + side, p - side]), Color(1, 1, 1, 0.85))
		draw_circle(p, pr, pl.color)
		draw_circle(p, pr, Color(1, 1, 1, 0.9) if pl.is_local else Color(0, 0, 0, 0.8), false, 1.5)
		if big:
			_text(pl.display_name, p + Vector2(0, -pr - 10), 13, pl.color.lightened(0.3))

	if big:
		_text("Turuncu: yangın · Beyaz: sızıntı · Sarı: sigorta · Mavi: kısa devre · Pembe: soğutma   |   Noktalar: sigorta, tüp, oksijen",
			Vector2(size.x / 2.0, -16), 15, Color(0.8, 0.85, 0.9))
	else:
		_text("[Tab] harita", Vector2(size.x - 50, size.y - 10), 11, Color(0.7, 0.8, 0.9, 0.8))
