class_name LocalClient
extends RefCounted
## Connects a test to a server on this machine. On macOS, polling a new connection within
## about 0.1 ms of starting it fails it for good (seen with Godot 4.7.2), and a frame can be
## that short, so this leaves it alone first and starts over if it failed.

const ATTEMPTS := 3
const FIRST_POLL_MSEC := 2
const GIVE_UP_MSEC := 500


## A connected peer, or null when it could not connect. The server needs no frames for it: the
## system takes the connection in for a listening socket. macOS can also report a refused
## connection as connected until the first write.
static func connect_to(address: String, port: int) -> StreamPeerTCP:
	for attempt in ATTEMPTS:
		var peer := StreamPeerTCP.new()
		if peer.connect_to_host(address, port) != OK:
			continue
		var started := Time.get_ticks_msec()
		while peer.get_status() == StreamPeerTCP.STATUS_CONNECTING and Time.get_ticks_msec() - started < GIVE_UP_MSEC:
			OS.delay_msec(FIRST_POLL_MSEC)
			peer.poll()
		if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			return peer
	return null
