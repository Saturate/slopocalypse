class_name OneShotGate
extends RefCounted
## Holds back one-shot keys that were already down when a screen closed. A screen closes on
## a key press in `_input`, but player input polls `Input.is_action_just_pressed` on the next
## physics tick, which still reports that press: F closed the loot screen and opened it again.

var _blocks := 0
## Per action, the block it was last checked after.
var _seen: Dictionary[StringName, int] = {}
## Actions to ignore until their key comes up.
var _held: Dictionary[StringName, bool] = {}


## A screen (or a free mouse) has the keys this tick.
func blocked() -> void:
	_blocks += 1


## Whether `action`, whose key is `down` this tick, may fire if it was just pressed. A key
## that is up still may: a tap shorter than a tick is down and up again before it runs.
## A press in the first tick after a screen closes counts as held too; that is one tick.
func allows(action: StringName, down: bool) -> bool:
	if _seen.get(action, 0) != _blocks:
		_seen[action] = _blocks
		if down:
			_held[action] = true
	if not down:
		_held.erase(action)
		return true
	return not _held.has(action)
