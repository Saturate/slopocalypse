// A base's squad on its way to the city (#343): only counted along while nobody is near, there in
// person once a player is, getting on along the road, and only counted again when she has left.
import { type Game, parseVec3, playtest, sleep, type Vec3 } from "../../../tools/lib/play.ts";

const field = (o: unknown, key: string): unknown => (typeof o === "object" && o !== null ? Reflect.get(o, key) : undefined);

type Squad = { faction: string; leg: string; at: Vec3; along: number; length: number; strength: number; men: string[] };

const squadsOf = async (server: Game): Promise<Squad[]> => {
	const list = await server.call("bases:squads");
	if (!Array.isArray(list)) return [];
	return list.flatMap((squad: unknown) => {
		const at = parseVec3(field(squad, "at"));
		const men = field(squad, "men");
		if (at === undefined || !Array.isArray(men)) return [];
		return [{ faction: String(field(squad, "faction")), leg: String(field(squad, "leg")), at, along: Number(field(squad, "along")), length: Number(field(squad, "length")), strength: Number(field(squad, "strength")), men: men.filter((m): m is string => typeof m === "string") }];
	});
};

export default playtest({ title: "Squads on the road", needs: ["bases", "sites", "enemies", "factions", "city"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day" });
	const ana = s.client("Ana");
	await ana.worldReady();
	const body = (await s.player("Ana")).path;
	await s.server.node(`${body}/Health`).set("invulnerable", true);
	const camp = parseVec3(await s.server.node(body).get("global_position"));
	if (camp === undefined) throw new Error("Ana is nowhere");
	const far = (squad: Squad): number => Math.hypot(squad.at[0] - camp[0], squad.at[2] - camp[2]);
	await t.expect.poll(async () => new Set((await squadsOf(s.server)).map((q) => q.faction)).size, { what: "factions with a squad out", timeout: 30_000 }).toBe(3);
	const all = await squadsOf(s.server);
	t.note(all.map((q) => `${q.faction} ${q.leg} ${Math.round(q.along)} of ${Math.round(q.length)} m, ${q.strength} strong`).join("; "));
	const first = all.filter((q) => q.leg === "out" && q.men.length === 0 && q.length - q.along > 200 && far(q) > 520).sort((a, b) => a.length - a.along - (b.length - b.along))[0];
	if (first === undefined) throw new Error("no squad far from camp on its way out");
	const mine = async (): Promise<Squad> => {
		const now = (await squadsOf(s.server)).filter((q) => q.faction === first.faction && Math.abs(q.length - first.length) < 0.5);
		const it = now[0];
		if (it === undefined) throw new Error("the squad is gone");
		return it;
	};

	await t.step("nobody near: it gets on without soldiers in the world", async () => {
		await sleep(8000);
		const now = await mine();
		t.expect(now.men.length, "soldiers in the world").toBe(0);
		t.expect(now.along - first.along > 10, "it got more than 10 m further").toBe(true);
	});

	await t.step("someone comes by: they are there and walk on", async () => {
		const there = await mine();
		await s.teleport("Ana", [there.at[0] + 14, there.at[1] + 1.5, there.at[2] + 14]);
		await t.expect.poll(async () => (await mine()).men.length, { what: "soldiers in the world", timeout: 15_000 }).toBe(there.strength);
		await ana.worldReady();
		const met = await mine();
		const lead = met.men[0];
		if (lead === undefined) throw new Error("nobody leads");
		const at = parseVec3(await s.server.node(lead).get("global_position"));
		if (at !== undefined) await s.lookAt("Ana", [at[0], at[1] + 1.2, at[2]]);
		await sleep(700);
		await ana.screenshot("met", { expect: "A handful of armed soldiers of one side in the open beside a road or track." });
	});

	await t.step("left alone they are counted along again", async () => {
		await s.teleport("Ana", camp);
		await t.expect.poll(async () => (await mine()).men.length, { what: "soldiers in the world", timeout: 60_000 }).toBe(0);
		const before = await mine();
		await sleep(8000);
		t.expect((await mine()).along - before.along > 10, "it got more than 10 m further").toBe(true);
	});
});
