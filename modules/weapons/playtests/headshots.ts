// Headshots in a live session (#596, PR #605): a shot at the head the server places (the
// player module's `head_centre`, which follows the pose) kills a guard outright; a chest shot
// wounds. Ana is invulnerable so the guards can shoot back freely. Moving targets are left to
// the unit tests: `fire` takes about a second from reading where the head is to pulling the
// trigger, and a walking or alerted guard has moved a metre or two by then. The chest guard
// stands close because the first shot alerts it, and a guard that turns or crouches at range
// takes the round somewhere else.
import { float, list, nodePath, parseVec3, playtest, sleep, vec3, type Game, type Session, type Vec3 } from "../../../tools/lib/play.ts";

const RANGE = 15;

async function spawnGuard(s: Session, at: Vec3, yaw: number): Promise<string> {
	const path = await s.server.call("enemies:server_spawn_guard", vec3(at), float(yaw), list([]));
	if (typeof path !== "string" || !path.startsWith("/")) throw new Error(`no guard spawned: ${String(path)}`);
	return path;
}

async function health(server: Game, body: string): Promise<number> {
	return Number(await server.node(`${body}/Health`).get("health"));
}

async function head(server: Game, body: string): Promise<Vec3> {
	const at = parseVec3(await server.call("player:head_centre", nodePath(body)));
	if (at === undefined) throw new Error(`no head for ${body}`);
	return at;
}

export default playtest({ title: "Headshots: a head shot kills a standing guard, chest shots wound", needs: ["weapons", "enemies"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day" });
	const ana = s.client("Ana");
	await ana.worldReady();
	const me = await s.player("Ana");
	await s.server.node(`${me.path}/Health`).set("invulnerable", true);
	const home = await s.position("Ana");
	const spot = async (dx: number, dz: number): Promise<Vec3> => s.onGround(home[0] + dx, home[2] + dz);

	await t.step("a standing guard dies from one shot at the head", async () => {
		const guard = await spawnGuard(s, await spot(0, -RANGE), 0);
		await sleep(1_500);
		// A guard that heard the shots before may turn or crouch while Ana aims, so each try
		// reads where the head is now; a hit anywhere else only wounds, which the next try sees.
		for (let tries = 0; tries < 3 && (await health(s.server, guard)) > 0; tries++) {
			await s.fire("Ana", await head(s.server, guard));
			await sleep(500);
		}
		t.expect(await health(s.server, guard), "the guard's health after at most three single head shots").toBe(0);
	});

	await t.step("a guard shot three times in the chest lives, wounded", async () => {
		const guard = await spawnGuard(s, await spot(2, -6), 0);
		await sleep(1_500);
		const full = await health(s.server, guard);
		const h = await head(s.server, guard);
		await s.fire("Ana", [h[0], h[1] - 0.55, h[2]], { shots: 3 });
		await sleep(1_000);
		const left = await health(s.server, guard);
		t.expect(left, "the guard's health after three chest shots").toBeGreaterThan(0);
		t.expect(left, "the guard's health after three chest shots").toBeLessThan(full);
	});
});
