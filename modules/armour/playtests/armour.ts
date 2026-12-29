// Armour in a live session (#565): Ana shoots a soldier in the heaviest vest and the visor
// helmet. The vest stops rounds to the chest and wears down, the legs are open, and both games
// draw the armour, on the living and on the body that falls. Ana puts on heavy armour herself
// and walks slower in her own game too. Ana is invulnerable so the soldier can shoot back.
import { float, list, nodePath, parseVec3, playtest, sleep, vec3, type Game } from "../../../tools/lib/play.ts";

const RANGE = 8;
// GeometryInstance3D.SHADOW_CASTING_SETTING_ON.
const DRAWN_WITH_SHADOW = 1;

const field = (o: unknown, key: string): unknown => (typeof o === "object" && o !== null ? Reflect.get(o, key) : undefined);
const worn = async (g: Game, body: string): Promise<string[]> => (await g.find(`${body}/*Worn_*`, "MeshInstance3D", 5)).map((f) => f.path.split("/").at(-1) ?? "").filter((name) => name.startsWith("Worn_")).sort();

export default playtest({ title: "Armour: a vest stops rounds, wears down, shows on everyone", needs: ["armour", "weapons", "enemies", "inventory"] }, async (t) => {
	const s = await t.session({ clients: ["Ana", "Bo"], time: "day" });
	const ana = s.client("Ana");
	const bo = s.client("Bo");
	await ana.worldReady();
	const me = await s.player("Ana");
	await s.server.node(`${me.path}/Health`).set("invulnerable", true);
	await s.server.node(`${(await s.player("Bo")).path}/Health`).set("invulnerable", true);
	const home = await s.position("Ana");
	// Bo watches from the side, out of the line of fire.
	await s.teleport("Bo", await s.onGround(home[0] + 4, home[2] - 2));
	const spawned = await s.server.call("enemies:server_spawn_guard", vec3(await s.onGround(home[0], home[2] - RANGE)), float(0), list([]));
	if (typeof spawned !== "string") throw new Error(`no guard spawned: ${String(spawned)}`);
	const guard = spawned;
	const health = async (): Promise<number> => Number(await s.server.node(`${guard}/Health`).get("health"));
	const left = async (): Promise<number> => Number(field(await s.server.call("armour:server_condition", nodePath(guard), "armour"), "left"));
	const head = async (): Promise<readonly [number, number, number]> => {
		const at = parseVec3(await s.server.call("player:head_centre", nodePath(guard)));
		if (at === undefined) throw new Error("the guard has no head");
		return at;
	};

	await t.step("a soldier puts on heavy armour; both games draw it", async () => {
		for (const item of ["armour_6", "helmet_heavy"]) {
			t.expect(await s.server.call("armour:server_dress", nodePath(guard), item), `the soldier put on ${item}`).toBe(true);
		}
		if (t.headless) return;
		for (const g of [ana, bo]) await t.expect.poll(() => worn(g, guard), { what: `${g.name}'s game: armour drawn on the soldier` }).toEqual(["Worn_armour", "Worn_helmet"]);
		await s.lookAt("Ana", await head());
		await ana.screenshot("armoured-soldier", { expect: "A soldier a few metres ahead wearing bulky grey armour over the chest and a black helmet with a clear visor before the face." });
	});

	await t.step("rounds to the chest wear the vest and do little", async () => {
		const full = await health();
		const fresh = await left();
		const h = await head();
		const fired = await s.fire("Ana", [h[0], h[1] - 0.45, h[2]], { shots: 2 });
		await sleep(500);
		const lost = full - (await health());
		const wear = fresh - (await left());
		t.note(`${fired} rounds: ${lost} health and ${wear} durability lost`);
		t.expect(wear, "durability the vest lost").toBeGreaterThan(0);
		t.expect(await health(), "the soldier's health after rounds to the vest").toBeGreaterThan(full * 0.5);
	});

	await t.step("Ana in heavy armour is slower in her own game and the server's", async () => {
		t.expect(await s.server.call("armour:server_dress", nodePath(me.path), "armour_6"), "Ana put on the vest").toBe(true);
		for (const g of [s.server, ana]) await t.expect.poll(async () => Number(await g.node(me.path).get("worn_speed_multiplier")), { what: `${g.name}: Ana's pace in armour` }).toBeCloseTo(0.82, 0.001);
	});

	if (!t.headless) {
		await t.step("the soldier falls in its armour", async () => {
			// To the head, past the helmet's worth of it: its health is the sum of its body parts,
			// so it can't be set to a sliver and finished with one round.
			for (let tries = 0; tries < 8 && (await health()) > 0; tries++) {
				await s.fire("Ana", await head(), { shots: 5 });
				await sleep(400);
			}
			t.expect(await health(), "the soldier's health after at most forty rounds at the head").toBe(0);
			const corpse = await t.expect.poll(async () => (await bo.find("*Corpse*", "Node3D", 1))[0]?.path ?? "", { what: "Bo's game: the soldier's body", timeout: 10_000 }).toSatisfy((v) => v !== "", "to be there");
			t.expect(await worn(bo, corpse), "Bo's game: armour on the body").toEqual(["Worn_armour", "Worn_helmet"]);
			await t.expect.poll(() => bo.node(corpse).get("_settled"), { what: "Bo's game: the body at rest", timeout: 10_000 }).toBe(true);
			const at = parseVec3(await ana.node(corpse).get("global_position"));
			if (at !== undefined) await s.lookAt("Ana", at);
			await s.teleport("Ana", await s.onGround(home[0], home[2] - RANGE + 3));
			if (at !== undefined) await s.lookAt("Ana", at);
			await ana.screenshot("fallen-soldier", { expect: "The soldier lies on the ground ahead, still in the bulky grey armour and the helmet." });
		});

		await t.step("Ana falls in her armour in her own game", async () => {
			const before = new Set((await ana.find("*Corpse*", "Node3D", 10)).map((f) => f.path));
			await s.server.node(`${me.path}/Health`).set("invulnerable", false);
			await s.kill("Ana");
			const mine = await t.expect.poll(async () => (await ana.find("*Corpse*", "Node3D", 10)).find((f) => !before.has(f.path) && !f.path.includes("Skeleton"))?.path ?? "", { what: "Ana's game: her own body", timeout: 10_000 }).toSatisfy((v) => v !== "", "to be there");
			const vest = (await ana.find(`${mine}/*Worn_armour*`, "MeshInstance3D", 5))[0]?.path ?? "";
			// Her living body has only the vest's shadow.
			t.expect(await ana.node(vest).get("cast_shadow"), "Ana's game: how the vest on her own body is drawn").toBe(DRAWN_WITH_SHADOW);
		});
	}
});
