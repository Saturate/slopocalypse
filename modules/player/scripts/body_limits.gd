class_name BodyLimits
extends RefCounted
## What someone's injuries and stomach leave them able to do, each field set by one module and
## read by their movement and their guns. The server and the owner's own copy both hold it, so
## the owner's predicted steps match the server's.

## Share of the usual pace left.
var speed := 1.0
var can_sprint := true
## No standing: flat on the ground, no jumping, climbing or sliding.
var crawling := false
## How much wider than usual shots spread.
var spread := 1.0
## How many times longer reloading and loading magazines take.
var handling := 1.0
## Limbs that are off (BodyZones names), for the drawn body.
var missing: Array[StringName] = []
## Only a sidearm can be held.
var one_handed := false
## Out of food or water: no sprinting.
var exhausted := false
## Share of the usual pace on top of `speed`, for what they ate or smelled.
var pace := 1.0
## How much wider shots spread for the same reasons, on top of `spread`.
var unsteady := 1.0
## Doubled over from a smell: a soldier holds fire.
var retching := false
