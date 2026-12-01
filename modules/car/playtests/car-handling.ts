// Car handling from the 0.14 tester round: S brakes while rolling forward and reverses once
// stopped (#598), and a car left by its driver puts the handbrake on, stops and stays put,
// then sleeps (#599). Drives the real car on the server through its intent.
import { float, parseVec3, playtest, sleep, type Game, type Vec3 } from "../../../tools/lib/play.ts";

// The car's nose is +Z (VehicleBody3D drives along +Z): speed along it, m/s. The nose comes
// from `rotation` (Euler YXZ), which the debug API sends as plain numbers.
async function forwardSpeed(server: Game, car: string): Promise<number> {
	const v = parseVec3(await server.node(car).get("linear_velocity"));
	const r = parseVec3(await server.node(car).get("rotation"));
	if (v === undefined || r === undefined) throw new Error(`cannot read ${car}'s motion`);
	const nose: Vec3 = [Math.cos(r[0]) * Math.sin(r[1]), -Math.sin(r[0]), Math.cos(r[0]) * Math.cos(r[1])];
	return v[0] * nose[0] + v[1] * nose[1] + v[2] * nose[2];
}

async function speed(server: Game, car: string): Promise<number> {
	const v = parseVec3(await server.node(car).get("linear_velocity"));
	if (v === undefined) throw new Error(`cannot read ${car}'s velocity`);
	return Math.hypot(v[0], v[1], v[2]);
}

async function position(server: Game, car: string): Promise<Vec3> {
	const at = parseVec3(await server.node(car).get("global_position"));
	if (at === undefined) throw new Error(`cannot read where ${car} is`);
	return at;
}

export default playtest({ title: "Car: S brakes then reverses; a car left at speed stops, holds and sleeps", needs: ["car"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day", args: ["--flags=enemies:off"] });
	const ana = s.client("Ana");
	await ana.worldReady();
	const car = await s.enterCar("Ana");
	const intent = s.server.node(`${car}/Intent`);
	const drive = async (throttle: number): Promise<void> => {
		await intent.set("throttle", float(throttle));
	};

	await t.step("S at speed brakes, then reverses once stopped", async () => {
		await drive(1);
		const top = await t.expect.poll(() => forwardSpeed(s.server, car), { what: "forward speed", timeout: 12_000 }).toBeGreaterThan(10);
		t.note(`driving at ${top.toFixed(1)} m/s`);
		await drive(-1);
		await sleep(300);
		t.expect(Number(await s.server.node(car).get("engine_force")), "engine force while S is held at speed").toBe(0);
		t.expect(Number(await s.server.node(car).get("brake")), "brake while S is held at speed").toBeGreaterThan(0);
		const started = Date.now();
		await t.expect.poll(() => forwardSpeed(s.server, car), { what: "forward speed", timeout: 8_000 }).toBeLessThan(1);
		t.note(`stopped from ${top.toFixed(1)} m/s in ${((Date.now() - started) / 1000 + 0.3).toFixed(1)} s holding S`);
		await t.expect.poll(() => forwardSpeed(s.server, car), { what: "forward speed", timeout: 6_000 }).toBeLessThan(-1);
		await drive(0);
	});

	await t.step("getting out at speed: the car stops, stays put and sleeps", async () => {
		await drive(1);
		const top = await t.expect.poll(() => forwardSpeed(s.server, car), { what: "forward speed", timeout: 12_000 }).toBeGreaterThan(10);
		await drive(0);
		await intent.set("exit", true);
		const left = Date.now();
		await t.expect.poll(() => s.server.call("car:occupied_seats"), { what: "the car's seats", timeout: 5_000 }).toSatisfy((v) => Array.isArray(v) && v.length === 0, "to be empty");
		await t.expect.poll(() => speed(s.server, car), { what: "the empty car's speed", timeout: 5_000 }).toBeLessThan(0.5);
		t.note(`left at ${top.toFixed(1)} m/s; stopped ${((Date.now() - left) / 1000).toFixed(1)} s later`);
		const parked = await position(s.server, car);
		await sleep(12_000);
		const after = await position(s.server, car);
		const moved = Math.hypot(after[0] - parked[0], after[1] - parked[1], after[2] - parked[2]);
		t.expect(moved, "metres the parked car moved in 12 s").toBeLessThan(0.2);
		t.expect(await s.server.node(car).get("sleeping"), "the parked car asleep").toBe(true);
		await s.lookAt("Ana", after);
		await ana.screenshot("parked", { expect: "A small box car standing still on the ground near the player, nobody in it." });
	});
});
