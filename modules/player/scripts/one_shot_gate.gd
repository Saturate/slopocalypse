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


## Whether `action`, whose key is `down` this tick, may fire.
func allows(action: StringName, down: bool) -> bool:
	if _seen.get(action, 0) != _blocks:
		_seen[action] = _blocks
		if down:
			_held[action] = true
	if not down:
		_held.erase(action)
		return false
	return not _held.has(action)
