// Rounds that fly (#566) in a live session: a guard a long way off is hit after the round's
// flight, not at once, with the sights on them (the gun's zero covers the drop). A second player
// watches from the side, so both windows draw the flight. Ana is invulnerable: guards shoot back.
import { float, list, nodePath, parseVec3, playtest, sleep, vec3, type Game, type Session, type Vec3 } from "../../../tools/lib/play.ts";

const FAR = 70;

async function spawnGuard(s: Session, at: Vec3): Promise<string> {
	const path = await s.server.call("enemies:server_spawn_guard", vec3(at), float(0), list([]));
	if (typeof path !== "string" || !path.startsWith("/")) throw new Error(`no guard spawned: ${String(path)}`);
	return path;
}

export default playtest({ title: "Ballistics: a guard 70 m off is hit by rounds that fly there", needs: ["weapons", "enemies"] }, async (t) => {
	const s = await t.session({ clients: ["Ana", "Bo"], time: "day", args: ["--world=flat"] });
	const ana = s.client("Ana");
	await ana.worldReady();
	for (const name of ["Ana", "Bo"]) await s.server.node(`${(await s.player(name)).path}/Health`).set("invulnerable", true);
	const home = await s.position("Ana");
	await s.teleport("Bo", await s.onGround(home[0] + 6, home[2] + 3));

	await t.step("a guard 70 m off is wounded by aimed rounds", async () => {
		const guard = await spawnGuard(s, await s.onGround(home[0], home[2] - FAR));
		await sleep(1_500);
		const health = async (): Promise<number> => Number(await s.server.node(`${guard}/Health`).get("health"));
		const full = await health();
		await s.lookAt("Bo", [home[0], home[1] + 1, home[2] - FAR / 2]);
		for (let tries = 0; tries < 6 && (await health()) >= full; tries++) {
			const head = parseVec3(await s.server.call("player:head_centre", nodePath(guard)));
			if (head === undefined) throw new Error("the guard has no head");
			await s.fire("Ana", [head[0], head[1] - 0.4, head[2]], { shots: 2 });
			await sleep(400);
		}
		t.expect(await health(), "the guard's health after at most twelve aimed rounds").toBeLessThan(full);
	});

	// Soldiers fight each other elsewhere on the map, so there are always rounds in the air: only
	// these ones have to be gone. A round flies four seconds at most; a client that was never
	// told of its end drops it after five, so this looks in between.
	await t.step("every round in the air now has ended", async () => {
		const flying = async (game: Game): Promise<unknown[]> => {
			const ids = await game.call("weapons:rounds_in_flight");
			return Array.isArray(ids) ? ids : [];
		};
		const games = [s.server, ana, s.client("Bo")];
		const before = await Promise.all(games.map(flying));
		await sleep(4_600);
		for (const [i, game] of games.entries()) {
			const now = await flying(game);
			t.expect((before[i] ?? []).filter((id) => now.includes(id)).length, `of those rounds still in the air for ${game.name}`).toBe(0);
		}
	});
});
