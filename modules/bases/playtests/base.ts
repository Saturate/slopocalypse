// A faction's main base (#343) with its real soldiers: all of them at their posts, still there
// after a while with a player looking on from outside, and coming back once they were killed
// and the player has left.
import { float, type Game, nodePath, parseVec3, playtest, sleep, type Vec3 } from "../../../tools/lib/play.ts";

const field = (o: unknown, key: string): unknown => (typeof o === "object" && o !== null ? Reflect.get(o, key) : undefined);
const MEN = 10;

type Base = { faction: string; at: Vec3; yaw: number; alive: number; men: string[] };

const basesOf = async (server: Game): Promise<Base[]> => {
	const list = await server.call("bases:bases");
	if (!Array.isArray(list)) return [];
	return list.flatMap((base: unknown) => {
		const at = parseVec3(field(base, "at"));
		const men = field(base, "men");
		if (at === undefined || !Array.isArray(men)) return [];
		return [{ faction: String(field(base, "faction")), at, yaw: Number(field(base, "yaw")), alive: Number(field(base, "alive")), men: men.filter((m): m is string => typeof m === "string") }];
	});
};

export default playtest({ title: "A faction's main base", needs: ["bases", "sites", "enemies", "factions"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day" });
	const ana = s.client("Ana");
	await ana.worldReady();
	await s.server.node(`${(await s.player("Ana")).path}/Health`).set("invulnerable", true);
	const camp = parseVec3(await s.server.node((await s.player("Ana")).path).get("global_position"));
	if (camp === undefined) throw new Error("Ana is nowhere");
	await t.expect.poll(async () => (await basesOf(s.server)).map((b) => b.alive).join(" "), { what: "soldiers in each base", timeout: 30_000 }).toBe([MEN, MEN, MEN].join(" "));
	const all = await basesOf(s.server);
	t.expect(new Set(all.map((b) => b.faction)).size, "factions with a base").toBe(3);
	const base = all[0];
	if (base === undefined) throw new Error("no base on this map");
	const spot = (x: number, y: number, z: number): Vec3 => [base.at[0] + x * Math.cos(base.yaw) + z * Math.sin(base.yaw), base.at[1] + y, base.at[2] - x * Math.sin(base.yaw) + z * Math.cos(base.yaw)];
	const mine = async (): Promise<Base> => (await basesOf(s.server)).find((b) => b.faction === base.faction) ?? base;
	t.note(`${all.map((b) => `${b.faction} at ${b.at.map(Math.round).join(", ")}`).join("; ")}`);

	await t.step("from the track it reads as a guarded base", async () => {
		await s.teleport("Ana", spot(3, 0.6, -40));
		await ana.worldReady();
		await s.lookAt("Ana", spot(0, 2.5, -10));
		await t.expect.poll(async () => await ana.call("sites:pending"), { what: "Ana: buildings still going up", timeout: 60_000 }).toBe(0);
		await sleep(1500);
		await ana.screenshot("gate", { expect: "The gate of a walled yard held by armed soldiers: a watchtower, sandbags at the gate, huts behind it and a flag on a pole." });
	});

	await t.step("they hold their posts with someone outside", async () => {
		await sleep(15_000);
		t.expect((await mine()).alive, "soldiers left").toBe(MEN);
		await ana.screenshot("later", { expect: "The same gate, its soldiers still standing." });
	});

	await t.step("a cleared base stays empty while she is there", async () => {
		for (const man of (await mine()).men) await s.server.call("player:server_damage", nodePath(man), float(1000));
		await t.expect.poll(async () => (await mine()).alive, { what: "soldiers left", timeout: 10_000 }).toBe(0);
		await s.teleport("Ana", spot(2, 0.6, -13));
		await s.lookAt("Ana", spot(-8, 1.6, 12));
		await sleep(3000);
		await ana.screenshot("yard", { expect: "Inside the yard: wooden huts, crates, sandbags and a flag, fallen soldiers but nobody standing." });
	});

	await t.step("with her gone it fills up again", async () => {
		await s.teleport("Ana", camp);
		await t.expect.poll(async () => (await mine()).alive, { what: "soldiers back", timeout: 70_000 }).toBe(1);
	});
});
