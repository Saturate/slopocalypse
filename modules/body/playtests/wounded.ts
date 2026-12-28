// Wounds in a live session (#567): Ana loses a leg and crawls in every game, Bo stops the
// bleeding and puts the leg back, and a real burst into a soldier's legs hurts the legs.
import { float, list, nodePath, parseVec3, playtest, sleep, vec3, type Game } from "../../../tools/lib/play.ts";

const RANGE = 6;

const field = (o: unknown, ...keys: string[]): unknown => keys.reduce<unknown>((at, key) => (typeof at === "object" && at !== null ? Reflect.get(at, key) : undefined), o);

export default playtest({ title: "Wounded: a leg lost, crawling, a teammate's help, the leg put back", needs: ["body", "weapons", "enemies", "inventory"] }, async (t) => {
	const s = await t.session({ clients: ["Ana", "Bo"], time: "day" });
	const ana = s.client("Ana");
	const bo = s.client("Bo");
	await ana.worldReady();
	const me = await s.player("Ana");
	const mate = await s.player("Bo");
	const home = await s.position("Ana");
	const beside = await s.onGround(home[0] + 1.6, home[2]);
	const part = async (name: string, what: string): Promise<unknown> => field(await s.server.call("body:server_body", nodePath(me.path)), "parts", name, what);
	const treat = async (item: string): Promise<unknown> => s.server.call("body:server_treat", mate.peerId, me.peerId, item, "");
	const legs = async (g: Game): Promise<string[]> => {
		const out: string[] = [];
		for (const f of await g.find("Loot*", "Node3D", 200)) {
			if (/\/Loot\d+$/.test(f.path) && (await g.node(f.path).get("item")) === "limb_leg") out.push(f.path);
		}
		return out;
	};
	await s.teleport("Bo", beside);

	await t.step("hits on a destroyed leg take it off: it drops, she crawls, and every game knows", async () => {
		let hits = 0;
		while ((await part("left_leg", "gone")) !== true && hits < 40) {
			for (const [name, health] of [["head", 35], ["chest", 85], ["stomach", 70], ["left_leg", 0]] as const) {
				await s.server.call("body:server_set_part", nodePath(me.path), name, "health", float(health));
			}
			await s.server.call("body:server_hurt", nodePath(me.path), "left_leg", float(80), "round");
			hits += 1;
		}
		t.note(`${hits} heavy hits until the leg came off`);
		t.expect(await part("left_leg", "gone"), "Ana's leg is off").toBe(true);
		for (const g of [ana, bo]) await t.expect.poll(async () => field(await g.call("body:body_of", me.peerId), "parts", "left_leg", "gone"), { what: `${g.name}'s game knows Ana's leg is gone` }).toBe(true);
		await t.expect.poll(async () => (await legs(bo)).length, { what: "Bo's game: the leg on the ground" }).toBeGreaterThan(0);
		t.expect(await part("left_leg", "pain"), "Ana's pain, seconds").toBeGreaterThan(0);
		if (t.headless) return;
		await s.server.call("body:server_set_part", nodePath(me.path), "chest", "health", float(80));
		const at = await s.position("Ana");
		await s.teleport("Bo", await s.onGround(home[0] + 3, home[2] - 2));
		await s.lookAt("Bo", [at[0], at[1] + 0.3, at[2]]);
		await sleep(800);
		await bo.screenshot("crawling", { expect: "A person lying face down on the ground a few metres away, propped to crawl, with one leg ending in a stump. A small sign with red drops floats just over them." });
		await ana.screenshot("wounded-view", { expect: "The view from low over the ground. Beside the health bar at the bottom left are small signs: red drops for bleeding, a face in pain and a leg cut in two. The screen's edges are darker than the middle." });
		await s.teleport("Bo", beside);
		await s.lookAt("Bo", [at[0], at[1] + 0.3, at[2]]);
		await sleep(600);
		await bo.screenshot("treat-prompt", { expect: "Close beside the crawling person. Under the crosshair a key cap with the words Treat Ana." });
		const leg = (await legs(bo))[0];
		const lies = leg === undefined ? undefined : parseVec3(await bo.node(leg).get("global_position"));
		if (lies === undefined) throw new Error("no leg in Bo's game");
		await s.teleport("Bo", await s.onGround(lies[0] + 0.7, lies[2] + 0.7));
		await s.lookAt("Bo", lies);
		await sleep(600);
		await bo.screenshot("dropped-leg", { expect: "Looking down at a severed lower leg with a boot lying on the ground, red at the cut, with a prompt to pick it up." });
		await s.teleport("Bo", beside);
	});

	await t.step("Bo ties the leg off and the bleeding stops costing health", async () => {
		await s.give("Bo", "tourniquet");
		const had = await s.count("Bo", "tourniquet");
		await t.expect.poll(() => treat("tourniquet"), { what: "Bo starts on Ana" }).toBe(true);
		await t.expect.poll(() => part("left_leg", "tourniquet"), { what: "Ana's leg tied off", timeout: 6000 }).toBe(true);
		t.expect(await s.count("Bo", "tourniquet"), "Bo's tourniquets after").toBe(had - 1);
		const before = await s.health("Ana");
		await sleep(2500);
		t.expect(await s.health("Ana"), "Ana's health 2.5 s later").toBeCloseTo(before, 0.5);
	});

	await t.step("walking off stops a treatment", async () => {
		await s.give("Bo", "bandage");
		const had = await s.count("Bo", "bandage");
		t.expect(await treat("bandage"), "Bo starts bandaging").toBe(true);
		await s.intent("Bo", { move: [0, 1] });
		await sleep(700);
		await s.intent("Bo", { move: [0, 0] });
		await sleep(2500);
		t.expect(await s.count("Bo", "bandage"), "Bo's bandages").toBe(had);
		t.expect(await part("left_leg", "tourniquet"), "the leg is still only tied off").toBe(true);
	});

	await t.step("Bo picks the leg up and puts it back", async () => {
		for (const path of await legs(s.server)) {
			const at = parseVec3(await s.server.node(path).get("global_position"));
			if (at === undefined) continue;
			await s.teleport("Bo", await s.onGround(at[0] + 0.9, at[2]));
			await s.lookAt("Bo", at);
			await sleep(400);
			await s.action("Bo", "interact");
		}
		await t.expect.poll(() => s.count("Bo", "limb_leg"), { what: "Bo carries the leg" }).toBeGreaterThan(0);
		await s.teleport("Bo", beside);
		await s.give("Bo", "surgery_kit");
		await t.expect.poll(() => treat("surgery_kit"), { what: "Bo starts the surgery" }).toBe(true);
		if (!t.headless) {
			await sleep(3000);
			await bo.screenshot("surgery", { expect: "Above the middle of the screen a dark plate says the surgery kit is being used on Ana's left leg and to keep still, over a bar that is partly filled." });
		}
		await t.expect.poll(() => part("left_leg", "gone"), { what: "Ana's leg is back", timeout: 16_000 }).toBe(false);
		t.expect(await s.count("Bo", "limb_leg"), "legs Bo still carries").toBe(0);
	});

	await t.step("a soldier shot in the legs is hurt in the legs", async () => {
		const spawned = await s.server.call("enemies:server_spawn_guard", vec3(await s.onGround(beside[0], beside[2] - RANGE)), float(0), list([]));
		if (typeof spawned !== "string") throw new Error(`no guard spawned: ${String(spawned)}`);
		for (const who of [me, mate]) await s.server.node(`${who.path}/Health`).set("invulnerable", true);
		await sleep(500);
		const head = parseVec3(await s.server.call("player:head_centre", nodePath(spawned)));
		if (head === undefined) throw new Error("the guard has no head");
		await s.fire("Bo", [head[0], head[1] - 1.25, head[2]], { shots: 2 });
		await sleep(400);
		const body = await s.server.call("body:server_body", nodePath(spawned));
		const legs = Number(field(body, "parts", "left_leg", "health")) + Number(field(body, "parts", "right_leg", "health"));
		t.note(`legs ${legs} of 130, chest ${String(field(body, "parts", "chest", "health"))}`);
		t.expect(legs, "health left in the soldier's legs").toBeLessThan(130);
		t.expect(field(body, "parts", "head", "health"), "the soldier's head").toBe(35);
	});
});
