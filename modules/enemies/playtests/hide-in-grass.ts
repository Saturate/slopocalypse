// A player crouched in tall grass goes unseen where a standing one is spotted (#329): the same
// meadow and the same soldier at a post, looking the same way.
// One soldier roams the rest of the world (--crowd=1), so nobody else picks a fight with this one.
import { float, playtest, sleep, vec3, type Game, type Vec3 } from "../../../tools/lib/play.ts";

const field = (o: unknown, key: string): number => (typeof o === "object" && o !== null ? Number(Reflect.get(o, key)) : Number.NaN);
const TALL = 0.72;
const APART = 28;
const FIGHT = 1;
const WATCH_MS = 8_000;

export default playtest({ title: "Crouching in tall grass hides you from a soldier", needs: ["enemies"], screen: true }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day", args: ["--crowd=1"] });
	const ana = s.client("Ana");
	await ana.worldReady();
	const me = await s.player("Ana");
	await s.server.node(`${me.path}/Health`).set("invulnerable", true);
	const home = await s.position("Ana");
	const cover = async (game: Game, x: number, z: number): Promise<number> => field(await game.call("world:grass_at", float(x), float(z)), "cover");

	const findSpot = async (): Promise<Vec3> => {
		for (let ring = 8; ring < 40; ring++) {
			for (let k = 0; k < 16; k++) {
				const x = home[0] + Math.cos((k / 16) * 2 * Math.PI) * ring * 12;
				const z = home[2] + Math.sin((k / 16) * 2 * Math.PI) * ring * 12;
				if ((await cover(ana, x, z)) < TALL || Number(await ana.call("world:road_gap", float(x), float(z))) < 30) continue;
				const levels = await Promise.all([0, 7, 14, 21, APART].map((d) => s.ground(x, z + d)));
				if (Math.max(...levels) - Math.min(...levels) < 1) return s.onGround(x, z);
			}
		}
		throw new Error("no tall, level meadow near the camp");
	};
	const at = await findSpot();
	const drawn = await cover(ana, at[0], at[2]);
	t.expect(Math.abs((await cover(s.server, at[0], at[2])) - drawn), "metres the server's grass differs from the client's").toBeLessThan(0.01);
	t.note(`grass to hide in at the spot: ${drawn.toFixed(2)} m`);
	await s.teleport("Ana", at);
	await ana.worldReady();
	const eyes = await s.onGround(at[0], at[2] + APART);
	await s.intent("Ana", { crouch: true });
	await sleep(1000);
	// Facing -Z, straight at her.
	const guard = await s.server.call("enemies:server_spawn_guard", vec3(eyes), float(0));
	if (typeof guard !== "string") throw new Error("no guard was spawned");
	const state = async (): Promise<number> => Number(await s.server.node(`${guard}/Brain`).get("state"));

	await t.step("crouched, the soldier looks straight past her", async () => {
		await s.lookAt("Ana", [eyes[0], eyes[1] + 1.2, eyes[2]]);
		const until = Date.now() + WATCH_MS;
		const seen = new Set<string>();
		let spotted = 0;
		while (Date.now() < until) {
			if ((await state()) === FIGHT) {
				spotted += 1;
				seen.add(JSON.stringify(await s.server.node(`${guard}/Brain`).get("target")));
			}
			await sleep(250);
		}
		t.note(`fought: ${[...seen].join(", ") || "nobody"}; Ana is ${me.path}`);
		const body = s.server.node(me.path);
		t.note(`on the server: grass ${JSON.stringify(await body.get("metadata/grass_over"))}, at ${JSON.stringify(await body.get("global_position"))}, head ${JSON.stringify(await s.server.node(`${me.path}/Head`).get("position"))}, soldier ${JSON.stringify(await s.server.node(guard).get("global_position"))}`);
		t.expect(spotted, "times the soldier was found fighting her").toBe(0);
		await ana.screenshot("crouched", { expect: "Low first-person view through and just over tall grass by day, a soldier standing in the distance who is not shooting." });
	});

	await t.step("standing up, she is spotted", async () => {
		await s.intent("Ana", { crouch: false });
		await t.expect.poll(state, { what: "the soldier's state (1 is fighting)", timeout: WATCH_MS }).toBe(FIGHT);
	});
});
