// Pigeons give people away (#694): Ana walks up to a flock on the ground, it goes up, and Bo,
// who stands across the square, sees the same flock leave and land in the same place.
import { type Game, parseVec3, playtest, sleep, type Vec3 } from "../../../tools/lib/play.ts";

interface Flock {
	flock: number;
	to: Vec3;
	birds: number;
	inAir: boolean;
}

const flocksOf = async (game: Game): Promise<Flock[]> => {
	const raw = await game.call("street_life:flocks_known");
	if (!Array.isArray(raw)) return [];
	const out: Flock[] = [];
	for (const one of raw) {
		if (typeof one !== "object" || one === null) continue;
		const to = parseVec3(Reflect.get(one, "to"));
		if (to === undefined) continue;
		out.push({ flock: Number(Reflect.get(one, "flock")), to, birds: Number(Reflect.get(one, "birds")), inAir: Reflect.get(one, "in_air") === true });
	}
	return out.sort((a, b) => a.flock - b.flock);
};

const places = (flocks: readonly Flock[]): string => flocks.map((f) => `${f.flock}:${f.to.map((v) => v.toFixed(1)).join(",")}x${f.birds}`).join(" ");

export default playtest({ title: "Pigeons fly up for everyone when someone comes near", needs: ["city", "street_life"] }, async (t) => {
	const s = await t.session({ clients: ["Ana", "Bo"], time: "day", args: ["--start=city", "--flags=enemies:off"] });
	const ana = s.client("Ana");
	const bo = s.client("Bo");
	await ana.worldReady();
	await bo.worldReady();

	await t.step("both screens have the server's flocks", async () => {
		await t.expect.poll(async () => (await flocksOf(s.server)).length, { what: "flocks on the server", timeout: 90_000 }).toBeGreaterThan(3);
		for (const [who, game] of [["Ana", ana], ["Bo", bo]] as const) {
			await t.expect.poll(async () => places(await flocksOf(game)) === places(await flocksOf(s.server)), { what: `${who}'s flocks sit where the server's do`, timeout: 60_000 }).toBe(true);
		}
	});

	await t.step("a flock Ana walks up to leaves on both screens", async () => {
		const sitting = (await flocksOf(s.server)).filter((f) => !f.inAir);
		const target = sitting.reduce((low, f) => (f.to[1] < low.to[1] ? f : low));
		const [x, y, z] = target.to;
		await s.teleport("Bo", [x + 14, y + 0.3, z]);
		await s.lookAt("Bo", [x, y + 0.5, z]);
		await sleep(1500);
		await bo.screenshot("sitting", { expect: "Pigeons on the paving some 14 metres ahead." });
		await s.teleport("Ana", [x, y + 0.3, z + 3]);
		await t.expect.poll(async () => (await flocksOf(s.server)).find((f) => f.flock === target.flock)?.inAir, { what: "the flock in the air on the server", timeout: 5_000 }).toBe(true);
		await sleep(600);
		await bo.screenshot("going-up", { expect: "Pigeons flying up, and a player where they sat." });
		for (const game of [ana, bo]) {
			t.expect((await flocksOf(game)).find((f) => f.flock === target.flock)?.inAir, "the same flock in the air on this screen").toBe(true);
		}
	});

	await t.step("and lands in the same place on both", async () => {
		await sleep(10_000);
		t.expect(places(await flocksOf(ana)), "Ana's flocks").toBe(places(await flocksOf(s.server)));
		t.expect(places(await flocksOf(bo)), "Bo's flocks").toBe(places(await flocksOf(s.server)));
	});
});
