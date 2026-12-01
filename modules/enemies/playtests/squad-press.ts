// Soldiers press the fight when they have the edge (#600, PR #607): a squad of four against
// one player standing in the open at 35 m should not all hide; at least one closes in. Ana is
// invulnerable and holds still, so what they do is their own choice. Prints how close each
// soldier got, for the feel notes.
import { parseVec3, playtest, sleep, vec3, type Game, type Vec3 } from "../../../tools/lib/play.ts";

const START = 35;
const WATCH_MS = 25_000;
// Closer than this means the squad came to her rather than holding where it landed.
const PRESSED_WITHIN = 22;

async function where(server: Game, body: string): Promise<Vec3 | undefined> {
	return parseVec3(await server.node(body).get("global_position").catch(() => undefined));
}

export default playtest({ title: "Soldiers: a squad of four against one player in the open presses in", needs: ["enemies"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day" });
	const ana = s.client("Ana");
	await ana.worldReady();
	const me = await s.player("Ana");
	await s.server.node(`${me.path}/Health`).set("invulnerable", true);
	const home = await s.position("Ana");
	const centre = await s.onGround(home[0], home[2] - START);
	const raw = await s.server.call("enemies:server_spawn_squad", 4, vec3(centre));
	const squad = Array.isArray(raw) ? raw.filter((p): p is string => typeof p === "string") : [];
	t.expect(squad.length, "soldiers spawned").toBe(4);

	const closest = new Map<string, number>(squad.map((p) => [p, Number.POSITIVE_INFINITY]));
	const started = Date.now();
	while (Date.now() - started < WATCH_MS) {
		for (const body of squad) {
			const at = await where(s.server, body);
			if (at === undefined) continue;
			const d = Math.hypot(at[0] - home[0], at[2] - home[2]);
			closest.set(body, Math.min(closest.get(body) ?? d, d));
		}
		await sleep(500);
	}
	const best = Math.min(...closest.values());
	t.note(`closest each soldier came: ${[...closest.values()].map((d) => d.toFixed(1)).join(", ")} m`);
	t.expect(best, "metres the closest soldier came to Ana").toBeLessThan(PRESSED_WITHIN);

	const nearest = [...closest.entries()].sort((a, b) => a[1] - b[1])[0]?.[0];
	if (nearest !== undefined) {
		const at = await where(s.server, nearest);
		if (at !== undefined) await s.lookAt("Ana", [at[0], at[1] + 1.2, at[2]]);
		await ana.screenshot("squad", { expect: "Soldiers with coloured armbands in the near distance, at least one coming towards the camera rather than all crouched behind cover." });
	}
});
