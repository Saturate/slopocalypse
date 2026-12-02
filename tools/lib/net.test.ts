import { test } from "node:test";
import assert from "node:assert/strict";
import { createSocket } from "node:dgram";
import { ammoProblem, freeUdpPort, type NetReport, parseReport, parseSoloServer, SMOKE_PORTS, smokePort } from "./net.ts";

test("reads the solo server line, Windows path and CRLF included", () => {
	const out = "[INFO] net: solo server pid=1234 port=7800 log=C:/Users/me/AppData/Roaming/Godot/app_userdata/Slopocalypse/logs/solo-server.log\r\n[INFO] boot: loaded";
	assert.deepEqual(parseSoloServer(out), { pid: 1234, port: 7800, log: "C:/Users/me/AppData/Roaming/Godot/app_userdata/Slopocalypse/logs/solo-server.log" });
});

test("no solo server line means undefined", () => {
	assert.equal(parseSoloServer("[INFO] net: solo session\n"), undefined);
});

test("reads a net report", () => {
	const rep = parseReport("NET-REPORT mode=SOLO peer=55 peers=1 players=1 local_players=1 moved=12.5 shots=4 driven=7.0 ammo=17 magazine=45 parked=1 drivers=1");
	assert.deepEqual(rep, { mode: "SOLO", peer: 55, peers: 1, players: 1, localPlayers: 1, moved: 12.5, shots: 4, driven: 7, ammo: 17, magazine: 45, parked: 1, drivers: 1 });
});

// A client that never hears the server keeps its own full copy of the magazine; the bot
// reloads only an empty gun, so a synced count is below full, whatever the magazine holds.
test("the ammo check wants a count below the gun's own full magazine", () => {
	const base = "NET-REPORT mode=CLIENT peer=2 peers=1 players=2 local_players=1 moved=5.0 shots=4 driven=7.0";
	const rep = (ammo: number, magazine: number): NetReport => {
		const r = parseReport(`${base} ammo=${ammo} magazine=${magazine} parked=0 drivers=0`);
		assert.ok(r !== undefined);
		return r;
	};
	assert.equal(ammoProblem(rep(31, 45)), undefined);
	assert.equal(ammoProblem(rep(0, 30)), undefined);
	assert.match(ammoProblem(rep(45, 45)) ?? "", /ammo=45 of 45/);
	assert.match(ammoProblem(rep(30, 30)) ?? "", /did not follow/);
	assert.match(ammoProblem(rep(-1, 0)) ?? "", /no gun/);
});

test("a taken UDP port is skipped for the next free one", async () => {
	const socket = createSocket("udp4");
	await new Promise<void>((resolve) => socket.bind(0, "0.0.0.0", resolve));
	const taken = socket.address().port;
	try {
		const port = await freeUdpPort(taken);
		assert.notEqual(port, taken);
		assert.ok(port > taken);
	} finally {
		socket.close();
	}
});

test("smoke ports start in their own range, clear of the game's", () => {
	const last = SMOKE_PORTS.first + SMOKE_PORTS.count - 1;
	assert.equal(smokePort(() => 0), SMOKE_PORTS.first);
	assert.equal(smokePort(() => 0.999999), last);
	// freeUdpPort searches 50 up from the start: clear of 7777 to 7849 and of Linux's ephemeral ports.
	assert.ok(SMOKE_PORTS.first > 7849 && last + 50 < 32768);
});
