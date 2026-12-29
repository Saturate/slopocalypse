class_name FrameBudget
extends RefCounted
## One allowance of time a frame for everything that puts the world up piece by piece (city
## blocks, map sites, shared meshes). Each on its own schedule took a fair share, and all of
## them in one frame froze a joining game for over a second.
##
## They take turns: whoever has been refused longest goes first in the next frame, and the
## first always gets to build one piece, however long that takes. Without turns the city,
## which asks first every frame, kept the house next to you waiting until all of it stood.

const MS := 12

## A headless process draws nothing, so its pieces are cheap and wanted at once.
static var limited := DisplayServer.get_name() != "headless"

static var _frame := -1
static var _until := 0
static var _started := false
## Whose turn it is this frame; empty when nobody was refused.
static var _first := &""
## Everyone refused since they last built, longest wait first.
static var _waiting: Array[StringName] = []


## Whether `who` may build one more piece this frame.
static func open(who: StringName) -> bool:
	if not limited:
		return true
	var frame := Engine.get_process_frames()
	if frame != _frame:
		_next_frame(frame)
	if not _started and (_first == &"" or _first == who):
		_started = true
		_until = Time.get_ticks_msec() + MS
	elif not _started or Time.get_ticks_msec() >= _until:
		if not _waiting.has(who):
			_waiting.append(who)
		return false
	_waiting.erase(who)
	return true


static func _next_frame(frame: int) -> void:
	# Had its turn and never asked: it has nothing left to build.
	if not _started and _first != &"":
		_waiting.erase(_first)
	_frame = frame
	_started = false
	_first = _waiting[0] if not _waiting.is_empty() else &""
