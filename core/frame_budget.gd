class_name FrameBudget
extends RefCounted
## One allowance of time a frame for everything that puts the world up piece by piece (city
## blocks, map sites, shared meshes). Each on its own schedule took a fair share, and all of
## them in one frame froze a joining game for over a second.
##
## Whoever asks first in a frame always gets to build one piece, however long that takes, so
## nothing waits forever; after that it is open until the time is spent.

const MS := 12

static var _frame := -1
static var _until := 0
## A headless process draws nothing, so its pieces are cheap and wanted at once.
static var limited := DisplayServer.get_name() != "headless"


## Whether there is time left this frame for one more piece.
static func open() -> bool:
	if not limited:
		return true
	var frame := Engine.get_process_frames()
	if frame != _frame:
		_frame = frame
		_until = Time.get_ticks_msec() + MS
		return true
	return Time.get_ticks_msec() < _until
