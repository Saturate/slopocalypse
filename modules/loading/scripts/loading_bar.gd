class_name LoadingBar
extends Control
## An amber bar: filled to `progress` (0 to 1), or a stripe moving across it while `progress`
## is below 0 (nobody can say how far it is).

const STRIPE_SHARE := 0.22

var progress := -1.0
var stripe_seconds := 1.6
var _time := 0.0


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UiPalette.STEEL_SUNK)
	if progress >= 0.0:
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * minf(progress, 1.0), size.y)), UiPalette.ACCENT)
		return
	var from := fmod(_time / stripe_seconds, 1.0) * (1.0 + STRIPE_SHARE) - STRIPE_SHARE
	var left := maxf(from, 0.0)
	draw_rect(Rect2(size.x * left, 0.0, size.x * (minf(from + STRIPE_SHARE, 1.0) - left), size.y), UiPalette.ACCENT)
