extends CanvasLayer
class_name WirePuzzle
## Kısa devre bulmacası: soldaki kabloları aynı renkteki sağ uçlarla eşleştir.
## Önce soldan bir kabloya, sonra sağdan aynı renkte olana tıkla. Esc: vazgeç.

signal solved
signal closed

const COLS := [Color("ff4d4d"), Color("4da6ff"), Color("ffd23f"), Color("5dff7a")]
const N := 4
const SPACING := 78.0
const OFFSET_X := 230.0

var left: Array[int] = []
var right: Array[int] = []
var connected := {}      # sol slot -> sağ slot
var sel := -1
var _flash := 0.0
var _done_t := -1.0
var _canvas: Control


func _ready() -> void:
	layer = 8
	var order := [0, 1, 2, 3]
	order.shuffle()
	for c in order:
		left.append(c)
	order.shuffle()
	for c in order:
		right.append(c)
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_draw_ui)
	_canvas.gui_input.connect(_on_gui_input)
	add_child(_canvas)


func is_done() -> bool:
	return connected.size() >= N


## Testlerde ve fare tıklamasında ortak: sol slot li'yi sağ slot rj'ye bağla.
func try_connect(li: int, rj: int) -> bool:
	if li < 0 or rj < 0 or connected.has(li) or connected.values().has(rj):
		return false
	if left[li] == right[rj]:
		connected[li] = rj
		Sfx.play2d("good")
		sel = -1
		if is_done():
			_done_t = 0.45
		return true
	Sfx.play2d("bad")
	_flash = 0.35
	sel = -1
	return false


func _slot(i: int, is_left: bool) -> Vector2:
	var c := _canvas.size / 2.0
	return Vector2(c.x + (-OFFSET_X if is_left else OFFSET_X), c.y - SPACING * 1.5 + SPACING * i + 20.0)


func _hit(pos: Vector2, is_left: bool) -> int:
	for i in N:
		if _slot(i, is_left).distance_to(pos) < 30.0:
			return i
	return -1


func _on_gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and _done_t < 0.0:
		var l := _hit(e.position, true)
		if l >= 0 and not connected.has(l):
			sel = l
			Sfx.play2d("click")
			return
		var r := _hit(e.position, false)
		if r >= 0 and sel >= 0:
			try_connect(sel, r)


func _input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


func _process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta)
	if _done_t >= 0.0:
		_done_t -= delta
		if _done_t < 0.0:
			Sfx.play2d("fixed")
			solved.emit()
			set_process(false)
	_canvas.queue_redraw()


func _draw_ui() -> void:
	var c := _canvas.size / 2.0
	_canvas.draw_rect(Rect2(Vector2.ZERO, _canvas.size), Color(0.0, 0.02, 0.05, 0.6))
	var box := Rect2(c + Vector2(-340, -230), Vector2(680, 460))
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.06, 0.09, 0.13, 0.96)
	bg.border_color = Color(1.0, 0.45, 0.2) if _flash > 0.0 else Color(0.3, 0.75, 0.9)
	bg.set_border_width_all(3)
	bg.set_corner_radius_all(10)
	_canvas.draw_style_box(bg, box)
	var font := ThemeDB.fallback_font
	_text(font, "KISA DEVRE  -  KABLOLARI EŞLEŞTİR", c + Vector2(0, -190), 26, Color(1.0, 0.85, 0.3))
	_text(font, "Soldan bir kablo seç, sonra sağdaki aynı renkli ucu bul.   [Esc] vazgeç", c + Vector2(0, 205), 16, Color(0.75, 0.8, 0.85))

	for li in connected:
		_wire(_slot(li, true), _slot(connected[li], false), COLS[left[li]])
	if sel >= 0:
		_wire(_slot(sel, true), _canvas.get_local_mouse_position(), COLS[left[sel]].lightened(0.2))
	for i in N:
		_terminal(_slot(i, true), COLS[left[i]], connected.has(i), sel == i)
		_terminal(_slot(i, false), COLS[right[i]], connected.values().has(i), false)
	if _done_t >= 0.0:
		_text(font, "ONARILDI!", c + Vector2(0, 150), 34, Color(0.4, 1.0, 0.5))


func _text(font: Font, txt: String, center: Vector2, fsize: int, col: Color) -> void:
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var pos := center + Vector2(-w / 2.0, fsize * 0.35)
	_canvas.draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 5, Color(0, 0, 0, 0.9))
	_canvas.draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


func _wire(a: Vector2, b: Vector2, col: Color) -> void:
	_canvas.draw_line(a, b, Color(0, 0, 0, 0.7), 11.0, true)
	_canvas.draw_line(a, b, col, 7.0, true)


func _terminal(p: Vector2, col: Color, used: bool, picked: bool) -> void:
	_canvas.draw_circle(p, 27.0, Color(0.02, 0.03, 0.05))
	_canvas.draw_circle(p, 21.0, col if not used else col.darkened(0.15))
	if picked:
		_canvas.draw_arc(p, 31.0, 0.0, TAU, 28, Color(1, 1, 1), 3.0)
	if used:
		_canvas.draw_circle(p, 8.0, Color(1, 1, 1, 0.8))
