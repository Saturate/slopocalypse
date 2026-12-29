class_name FrameBudget
extends RefCounted
## One allowance of time a frame for everything that puts the world up piece by piece (city
## blocks, map sites, shared meshes). Each on its own schedule took a fair share, and all of
## them in one frame froze a joining game for over a second.
##
## They take turns: whoever has been refused longest goes first in the next frame, and the
## first always gets to build one piece, however long that takes. Without turns the city,
## which asks first every frame, kept the house next to you waiting until all of it stood.
##
## Since everyone asks here, this also knows whether anything is still going up
## (`quiet_frames`): the loading screen waits for that, whatever modules there are.

const MS := 12
const MOST_PIECES := 1000

## A headless process draws nothing, so its pieces are cheap and wanted at once.
static var limited := DisplayServer.get_name() != "headless"

static var _allowance := MS
static var _rushing := false

static var _frame := -1
## The last frame something was still to be built.
static var _busy_frame := -1
static var _until := 0
static var _started := false
## Whose turn it is this frame; empty when nobody was refused.
static var _first := &""
## Everyone refused since they last built, longest wait first.
static var _waiting: Array[StringName] = []


## Whether `who` may build one more piece this frame.
static func open(who: StringName) -> bool:
	expect()
	if not limited:
		return true
	var frame := Engine.get_process_frames()
	if frame != _frame:
		_next_frame(frame)
	if not _started and (_first == &"" or _first == who):
		_started = true
		_until = Time.get_ticks_msec() + _allowance
	elif not _started or Time.get_ticks_msec() >= _until:
		if not _waiting.has(who):
			_waiting.append(who)
		return false
	_waiting.erase(who)
	return true


## A loading screen hides the frames now: they may take `ms`, until `stop_rushing`.
static func rush(ms: int) -> void:
	_rushing = true
	_allowance = maxi(ms, MS)


static func stop_rushing() -> void:
	_rushing = false
	_allowance = MS


static func is_rushing() -> bool:
	return _rushing


## How many pieces to put up this frame for one who puts up `usual` a frame while playing: as
## many as there is time for while the game loads.
static func pieces(usual: int) -> int:
	return MOST_PIECES if is_rushing() else maxi(usual, 1)


## Something is on its way that isn't asking to be built yet: a thread is still making it.
## Said every frame until it is there.
static func expect() -> void:
	_busy_frame = Engine.get_process_frames()


## Frames since anything was still to be built.
static func quiet_frames() -> int:
	return Engine.get_process_frames() - _busy_frame


static func _next_frame(frame: int) -> void:
	# Had its turn and never asked: it has nothing left to build.
	if not _started and _first != &"":
		_waiting.erase(_first)
	_frame = frame
	_started = false
	_first = _waiting[0] if not _waiting.is_empty() else &""
