// The city house a rival squad holds (#343), with real soldiers: how many of them are left
// after Ana has stood in the street outside for a while, where the city's own guards see them
// too, and whether the house is given up once the last of them is dead.
import { float, type Game, nodePath, parseVec3, playtest, sleep, type Vec3 } from "../../../tools/lib/play.ts";

const field = (o: unknown, key: string): unknown => (typeof o === "object" && o !== null ? Reflect.get(o, key) : undefined);
const WATCH_MS = 30_000;
// Four at windows, one at the door, one on the stairs; a lookout on top when the roof is a saddle.
const MEN = 6;

const menOf = async (server: Game): Promise<string[]> => {
	const men = field(await server.call("city:held_house"), "men");
	return Array.isArray(men) ? men.filter((m): m is string => typeof m === "string") : [];
};

export default playtest({ title: "A house in the city held by a rival squad", needs: ["city", "enemies", "factions", "inventory"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day", args: ["--start=city"] });
	const ana = s.client("Ana");
	await ana.worldReady();
	await s.server.node(`${(await s.player("Ana")).path}/Health`).set("invulnerable", true);
	await t.expect.poll(async () => (await menOf(s.server)).length, { what: "men in the held house", timeout: 60_000 }).toSatisfy((n) => n === MEN || n === MEN + 1, "to be all of them");
	const held = await s.server.call("city:held_house");
	const at = parseVec3(field(held, "at"));
	const yaw = Number(field(held, "yaw"));
	const depth = Number(field(held, "depth"));
	const flags = field(held, "flags");
	const flag = Array.isArray(flags) ? parseVec3(flags[0]) : undefined;
	if (at === undefined || flag === undefined) throw new Error("the held house has no place or flags");
	const spot = (x: number, y: number, z: number): Vec3 => [at[0] + x * Math.cos(yaw) + z * Math.sin(yaw), at[1] + y, at[2] - x * Math.sin(yaw) + z * Math.cos(yaw)];
	t.note(`${String(field(held, "faction"))} hold house ${String(field(held, "house"))}`);

	await t.step("their flags hang on its front", async () => {
		await s.teleport("Ana", spot(flag[0] - 4, 0.4, -depth / 2 - 9));
		await ana.worldReady();
		await s.lookAt("Ana", spot(flag[0] + 1, 4.5, -depth / 2));
		await t.expect.poll(async () => (await ana.find("HouseFlags", "", 5)).length, { what: "flags on Ana's screen, once her city stands", timeout: 60_000 }).toBe(1);
		await ana.screenshot("flags", { expect: "An apartment house across a street that armed people hold: two long flags on its front, its ground-floor windows boarded up, sandbags by its door." });
	});

	await t.step("they still hold it after half a minute in sight of the guards", async () => {
		const seen: number[] = [];
		const from = Date.now();
		while (Date.now() - from < WATCH_MS) {
			seen.push((await menOf(s.server)).length);
			await sleep(3000);
		}
		t.note(`men left, every three seconds: ${seen.join(" ")}`);
		await ana.screenshot("later", { expect: "The same house with its flags, the street in front of it." });
		t.expect(seen.at(-1) ?? 0, "men left").toBeGreaterThan(MEN / 2);
	});

	await t.step("with the last of them dead the flags come down", async () => {
		for (const man of await menOf(s.server)) await s.server.call("player:server_damage", nodePath(man), float(1000));
		await t.expect.poll(async () => (await menOf(s.server)).length, { what: "men left in the house", timeout: 10_000 }).toBe(0);
		await sleep(1500);
		const left = await ana.find("HouseFlags", "", 5);
		t.expect(left.length, "flags on Ana's screen").toBe(0);
		await ana.screenshot("cleared", { expect: "The same house without any flags." });
	});
});
