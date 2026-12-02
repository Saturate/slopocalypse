class_name HudLayout
extends RefCounted
## Where the readouts in the bottom corners sit, in pixels at the 1600x900 base (the
## canvas_items stretch scales them with the window). Health, the key rows and the ammo come
## from different modules; placing them all from here keeps them from overlapping (#620).

## From the window's edges to the bottom readouts.
const MARGIN := Vector2(36, 40)
const HEALTH_BAR_HEIGHT := 6.0
## The health number's box stands on the bar, sunk into it a little so the digits touch it.
const HEALTH_NUMBER_HEIGHT := 52.0
const HEALTH_NUMBER_SINK := 4.0
## Up from the bottom of the window to the top of the health number's box.
const HEALTH_TOP := MARGIN.y + HEALTH_BAR_HEIGHT - HEALTH_NUMBER_SINK + HEALTH_NUMBER_HEIGHT
## Key rows (a key cap and what it does, like the medkit count) over the health number.
const ROW_LEFT := 32.0
const ROW_GAP := 4.0
const ROW_PITCH := 36.0
## How much darker a fully faded readout's digits get than their colour.
const FADED_DARKEN := 0.6


## Puts a key row in the bottom-left stack: 0 just over the health number, 1 over that, and
## so on. It grows upwards, so a row whose text changes keeps its place.
static func place_key_row(row: Control, index: int) -> void:
	row.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	row.offset_left = ROW_LEFT
	row.offset_bottom = -(HEALTH_TOP + ROW_GAP + ROW_PITCH * index)
	row.offset_top = row.offset_bottom


## A readout fading back when there is nothing new to show (`shown` 1, lower as it fades): the
## digits turn a darker, still solid shade while the theme's dark outline and shadow stay, so
## they read as light digits with a dark edge on bright ground (#621). A see-through fill
## would mix with its own outline into a muddy grey.
static func fade(label: Label, colour: Color, shown: float) -> void:
	label.modulate.a = 1.0
	label.add_theme_color_override(&"font_color", colour.darkened((1.0 - clampf(shown, 0.0, 1.0)) * FADED_DARKEN))
