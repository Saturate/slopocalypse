class_name BodyLimits
extends RefCounted
## What someone's injuries leave them able to do, set by whichever module keeps their body and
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
