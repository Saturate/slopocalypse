class_name MapBuildProgress
extends RefCounted
## How far a map build on a worker thread is, for the loading screen. The worker only counts
## up; the main thread only reads.

## The steps MapRender.build reports: zones, settlements, roads, remoteness, sites,
## earthworks, power lines and the height range.
const STEPS := 8

var _done := 0


func step() -> void:
	_done += 1


func share() -> float:
	return minf(float(_done) / STEPS, 1.0)
