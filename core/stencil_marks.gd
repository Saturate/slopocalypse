class_name StencilMarks
extends RefCounted
## What opaque things write to the stencil buffer as they are drawn, so see-through ones drawn
## later can tell what is behind them. A shader reads a mark with
## `stencil_mode read, compare_not_equal, <mark>;` (only see-through materials can read).

## A person's body: a lit window's glow leaves these pixels alone.
const PERSON := 1


static func mark(material: BaseMaterial3D, value: int) -> void:
	material.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
	material.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
	material.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_ALWAYS
	material.stencil_reference = value
