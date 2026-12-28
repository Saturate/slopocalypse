class_name HealthComponent
extends Node
## Health for anything that can be damaged: players, dummies, enemies, cars. Only the
## server changes it; clients learn about it through replicated events.

signal damaged(amount: float, source: Node)
signal died(source: Node)

@export var max_health: float = 100.0

var health: float = 0.0
## Server: takes no damage (admin god mode).
var invulnerable := false
## Set by a module that knows more about this body than one number (HealthModel); `health`
## then follows it, still out of `max_health`.
var model: HealthModel


func _ready() -> void:
	health = max_health


func is_dead() -> bool:
	return health <= 0.0


## Server only. Returns the damage actually dealt (clamped at zero health).
## `part` is where it landed (BodyZones), empty for the whole body; `kind` what did it. Both
## matter only to a model.
func server_apply_damage(amount: float, source: Node = null, part := &"", kind := &"other") -> float:
	if is_dead() or amount <= 0.0 or invulnerable:
		return 0.0
	if model != null:
		return _server_hurt(model.damage(amount, part, kind), source)
	var dealt := minf(amount, health)
	health -= dealt
	return _server_hurt(dealt, source)


## Server only: an explosion at `at` that does `peak` there and a quarter of it at `radius`.
## Returns the damage dealt.
func server_apply_blast(peak: float, at: Vector3, radius: float, source: Node = null) -> float:
	if is_dead() or invulnerable:
		return 0.0
	if model != null:
		return _server_hurt(model.blast(peak, at, radius), source)
	var body := get_parent() as Node3D
	var distance := body.global_position.distance_to(at) if body != null else 0.0
	return server_apply_damage(blast_at(peak, distance, radius), source)


## What an explosion of `peak` and `radius` does `distance` metres away.
static func blast_at(peak: float, distance: float, radius: float) -> float:
	return peak * lerpf(1.0, 0.25, clampf(distance / maxf(radius, 0.01), 0.0, 1.0))


## Server only: the model lost health by itself (bleeding), put down to `source`.
func server_drained(source: Node = null) -> void:
	if is_dead():
		return
	health = max_health * model.share()
	if is_dead():
		died.emit(source)


func _server_hurt(dealt: float, source: Node) -> float:
	if model != null:
		health = max_health * model.share()
	if dealt <= 0.0:
		return 0.0
	damaged.emit(dealt, source)
	if is_dead():
		died.emit(source)
	return dealt


func server_reset() -> void:
	health = max_health
	if model != null:
		model.restore(1.0)


## Server only: sets health outright (a saved player coming back), with no damage or death
## signals. Clamped to (0, max]: nobody is restored dead.
func server_set(amount: float) -> void:
	health = clampf(amount, minf(1.0, max_health), max_health)
	if model != null:
		model.restore(health / max_health)


## Server only. Returns the health actually restored (never past max, never the dead).
func server_heal(amount: float) -> float:
	if is_dead() or amount <= 0.0:
		return 0.0
	if model != null:
		var share := model.heal(amount / max_health)
		health = max_health * model.share()
		return share * max_health
	var healed := minf(amount, max_health - health)
	health += healed
	return healed


## Finds the HealthComponent on a hit collider or its ancestors; hit shapes are often
## children of the entity that owns the health.
static func find_on(node: Node) -> HealthComponent:
	var current := node
	while current != null:
		for child in current.get_children():
			if child is HealthComponent:
				return child
		current = current.get_parent()
	return null
