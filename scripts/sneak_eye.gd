extends Control
## Skyrim-style sneak eye above the crosshair, shown while crouching.
## Shut = hidden. It opens as robots grow suspicious and is wide and red once they're after you.

const COLORS := [Color(0.92, 0.92, 0.92, 0.85), Color(1.0, 0.82, 0.2), Color(1.0, 0.6, 0.2), Color(1.0, 0.25, 0.2)]
const WORDS := ["HIDDEN", "SUSPICIOUS", "DETECTED", "ALERT"]
const CENTER := Vector2(0, -46)
const HALF_WIDTH := 26.0
const HEIGHT := 13.0 # half-height when fully open

var _level := 0 # same scale as the HUD: 0 calm, 1 searching, 2 seen, 3 chasing
var _meter := 0.0
var _open := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_threat(level: int, meter: float) -> void:
	_level = level
	_meter = meter


func _process(delta: float) -> void:
	if not visible:
		return
	var target: float = [0.0, 0.45, 0.45 + 0.45 * _meter, 1.0][_level]
	_open = move_toward(_open, target, delta * 3.0)
	queue_redraw()


func _draw() -> void:
	var color: Color = COLORS[_level]
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	for i in 21:
		var u := i / 10.0 - 1.0
		var bow := 1.0 - u * u
		var x := CENTER.x + u * HALF_WIDTH
		# shut, both lids share one downward curve; opening pulls them apart
		upper.append(Vector2(x, CENTER.y + bow * lerpf(5.0, -HEIGHT, _open)))
		lower.append(Vector2(x, CENTER.y + bow * lerpf(5.0, HEIGHT, _open)))
	for lid in [upper, lower]:
		draw_polyline(lid, color, 2.5, true)
	if _open > 0.2:
		draw_circle(CENTER, minf(HEIGHT * _open * 0.55, 7.0), color)
	var font := get_theme_default_font()
	var at := CENTER + Vector2(-60, -HEIGHT - 9)
	draw_string_outline(font, at, WORDS[_level], HORIZONTAL_ALIGNMENT_CENTER, 120, 13, 4, Color(0, 0, 0, 0.7))
	draw_string(font, at, WORDS[_level], HORIZONTAL_ALIGNMENT_CENTER, 120, 13, color)
