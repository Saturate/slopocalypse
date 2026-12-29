// Hunger and thirst in a live session (#568): Ana runs low, sees it, eats half a loaf and runs
// dry; Bo opens a tin that turns the stomach of everyone near.
import { float, nodePath, playtest, sleep } from "../../../tools/lib/play.ts";

const field = (o: unknown, key: string): unknown => (typeof o === "object" && o !== null ? Reflect.get(o, key) : undefined);

export default playtest({ title: "Hungry: running low, eating, running dry, and a tin nobody forgets", needs: ["food", "body", "inventory"] }, async (t) => {
	const s = await t.session({ clients: ["Ana", "Bo"], time: "day" });
	const ana = s.client("Ana");
	const bo = s.client("Bo");
	await ana.worldReady();
	const me = await s.player("Ana");
	const mate = await s.player("Bo");
	const home = await s.position("Ana");
	const need = async (path: string, what: string): Promise<number> => Number(field(await s.server.call("food:server_stomach", nodePath(path)), what));
	const set = (path: string, what: string, to: number): Promise<unknown> => s.server.call("food:server_set_need", nodePath(path), what, float(to));
	await s.teleport("Bo", await s.onGround(home[0] + 3, home[2]));

	await t.step("running low shows on her screen", async () => {
		await set(me.path, "energy", 18);
		await set(me.path, "hydration", 12);
		await t.expect.poll(async () => Number(field(await ana.call("food:needs_of_me"), "energy")), { what: "Ana's game knows her energy" }).toBe(18);
		if (t.headless) return;
		await sleep(500);
		await ana.screenshot("running-low", { expect: "A first-person view. Beside the health number at the bottom left are two small dark signs: one orange, about food, and one blue, about water." });
	});

	await t.step("a third of a loaf brings her back up", async () => {
		await s.give("Ana", "rugbroed");
		t.expect(await s.server.call("food:server_eat", me.peerId, "rugbroed"), "Ana starts eating").toBe(true);
		if (!t.headless) {
			await sleep(2500);
			await ana.screenshot("eating", { expect: "Above the middle of the screen a dark plate names what is being eaten, over a bar that is partly filled." });
		}
		await t.expect.poll(() => need(me.path, "energy"), { what: "Ana's energy after eating", timeout: 9000 }).toBeGreaterThan(70);
		t.expect(await s.count("Ana", "rugbroed"), "the loaf is not finished").toBe(1);
	});

	await t.step("without water she can't sprint and it starts to hurt", async () => {
		await set(me.path, "hydration", 0);
		const before = await s.health("Ana");
		await sleep(600);
		await s.intent("Ana", { move: [0, 1], sprint: true });
		await sleep(1500);
		const from = await s.position("Ana");
		await sleep(1000);
		const to = await s.position("Ana");
		await s.intent("Ana", { move: [0, 0], sprint: false });
		const pace = Math.hypot(to[0] - from[0], to[2] - from[2]);
		t.note(`holding sprint while dry: ${pace.toFixed(1)} m in a second`);
		t.expect(pace, "metres in a second with sprint held").toBeLessThan(5.2);
		await t.expect.poll(() => s.health("Ana"), { what: "Ana's health while dry", timeout: 14_000 }).toBeLessThan(before);
		await s.give("Ana", "akva");
		t.expect(await s.server.call("food:server_eat", me.peerId, "akva"), "Ana starts drinking").toBe(true);
		await t.expect.poll(() => need(me.path, "hydration"), { what: "Ana's water after a bottle", timeout: 8000 }).toBeGreaterThan(50);
	});

	await t.step("Bo opens the tin and everyone near knows", async () => {
		const at = await s.position("Ana");
		await s.teleport("Bo", await s.onGround(at[0], at[2] - 4));
		await set(mate.path, "energy", 40);
		await s.give("Bo", "surstroemming");
		t.expect(await s.server.call("food:server_eat", mate.peerId, "surstroemming"), "Bo starts on the tin").toBe(true);
		await t.expect.poll(() => need(me.path, "wobble"), { what: "seconds of Ana's unsteady aim", timeout: 8000 }).toBeGreaterThan(0);
		await t.expect.poll(() => s.count("Bo", "surstroemming"), { what: "tins Bo has left", timeout: 9000 }).toBe(0);
		if (t.headless) return;
		const there = await s.position("Bo");
		await s.lookAt("Ana", [there[0], there[1] + 1.4, there[2]]);
		await sleep(700);
		await ana.screenshot("the-tin", { expect: "Another player a few metres away with a small dark round sign over their head showing green wavy lines, like a bad smell." });
		await bo.screenshot("the-eater", { expect: "A first-person view with nothing odd: no sign over the viewer." });
	});
});
