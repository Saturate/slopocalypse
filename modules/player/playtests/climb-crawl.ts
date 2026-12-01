// Climbing never drops you under the map (#601, PR #606). A tester climbing in the world was
// sometimes put under the ground with a big lag spike. This crawls the city: at spots around
// the start it faces each of four ways, runs forward and jumps into whatever is there
// (walls, crates, cars, kerbs, steps), and checks every half second that Ana is never below
// the ground. The run's perf log holds the worst frame, for the lag spike.
import { playtest, sleep, type Vec3 } from "../../../tools/lib/play.ts";

const SPOTS = 6;
const SPACING = 14;
const WAYS = 4;
const RUN_MS = 2_400;
// The body's feet may dip this far below the terrain height on a slope or a step down.
const UNDER_M = 0.6;

export default playtest({ title: "Climbing crawl in the city: never under the ground", needs: ["player", "city"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], start: "city", time: "day", args: ["--flags=enemies:off"] });
	const ana = s.client("Ana");
	await ana.worldReady();
	const home = await s.position("Ana");
	let tries = 0;
	let climbed = 0;
	let worstUnder = Number.NEGATIVE_INFINITY;
	for (let i = 0; i < SPOTS; i++) {
		const angle = (i / SPOTS) * Math.PI * 2;
		const spot = await s.onGround(home[0] + Math.cos(angle) * SPACING * (1 + (i % 2)), home[2] + Math.sin(angle) * SPACING * (1 + (i % 2)));
		for (let w = 0; w < WAYS; w++) {
			tries++;
			await s.teleport("Ana", spot);
			await s.look("Ana", (w / WAYS) * Math.PI * 2);
			await s.intent("Ana", { move: [0, 1], sprint: true });
			const started = Date.now();
			let highest = spot[1];
			while (Date.now() - started < RUN_MS) {
				await s.action("Ana", "jump");
				await sleep(500);
				const at: Vec3 = await s.position("Ana");
				const ground = await s.ground(at[0], at[2]);
				const under = ground - at[1];
				worstUnder = Math.max(worstUnder, under);
				highest = Math.max(highest, at[1]);
				if (under > UNDER_M) {
					await s.intent("Ana", { move: [0, 0], sprint: false });
					await ana.screenshot(`under-${i}-${w}`, { expect: "Where the player ended up after a climb: under the ground, the world seen from below." });
					t.expect(under, `metres under the ground at ${at.map((n) => n.toFixed(1)).join(", ")} (spot ${i}, way ${w})`).toBeLessThan(UNDER_M);
				}
			}
			await s.intent("Ana", { move: [0, 0], sprint: false });
			if (highest - spot[1] > 1.0) climbed++;
		}
	}
	// How many got up onto something depends on what stands near the start, so it is reported,
	// not checked: the check is that none ended under the ground.
	t.note(`${tries} runs, ${climbed} ended at least 1 m up something; deepest below the terrain height: ${worstUnder.toFixed(2)} m`);
});
