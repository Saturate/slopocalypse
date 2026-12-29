// The bottom corners of the HUD (#620, #621): the key rows (medkit and charges, glowstick)
// stack over the health number instead of covering it, and the readouts that fade back when
// nothing is happening (full health, a full gun left alone) stay readable over bright ground,
// against the sky and at night. The window is 960x540, the smallest size the game supports;
// the stretch scales the same layout to larger windows.
import { parseVec3, playtest, sleep, type Session } from "../../../tools/lib/play.ts";

// PlayerHud and ShotFeedback QUIET_SECONDS (4) plus the fade settling.
const FADE_MS = 6_500;

async function loaded(s: Session, name: string): Promise<number> {
	const me = await s.player(name);
	return Number(await s.client(name).node(`${me.path}/Head/Camera/Weapon_primary`).get("_synced_ammo"));
}

export default playtest({ title: "HUD corners: key rows over the health number, faded readouts still readable", needs: ["inventory", "weapons", "glowsticks", "daytime"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day", args: ["--flags=enemies:off"] });
	const ana = s.client("Ana");
	await ana.worldReady();
	const yaw = parseVec3(await s.server.node((await s.player("Ana")).path).get("rotation"))?.[1] ?? 0;

	await t.step("carry a medkit, charges and a glowstick, with a loaded rifle", async () => {
		// Pressed again until it takes: a press while the rifle is still being drawn does nothing.
		await t.expect
			.poll(
				async () => {
					const rounds = await loaded(s, "Ana");
					if (rounds <= 0) await s.action("Ana", "reload");
					return rounds;
				},
				{ what: "Ana's rifle after a reload", timeout: 30_000, interval: 1_500 },
			)
			.toBeGreaterThan(0);
		await s.give("Ana", "glowstick");
		t.expect(await s.count("Ana", "medkit"), "medkits carried").toBeGreaterThan(0);
		t.expect(await s.count("Ana", "breach_charge"), "charges carried").toBeGreaterThan(0);
	});

	await t.step("fresh: everything at full strength", async () => {
		await s.look("Ana", yaw, -0.45);
		await sleep(500);
		await ana.screenshot("fresh-ground", {
			expect: "Bottom left: a health number (100) standing on a thin bar, and above it, clearly separate and not touching it, a row of key hints (key caps with First aid x1, Charge x2, Set off) and above that a glowstick hint. Nothing in the bottom-left overlaps. Bottom right: the ammo count (like 45 / 45) with a calibre line above it. All of it bright over brown dirt.",
		});
	});

	await t.step("faded over bright dirt in daylight", async () => {
		await sleep(FADE_MS);
		await ana.screenshot("faded-ground", {
			expect: "Same layout as before over brown dirt in daylight, but the health number and the ammo readout are dimmer than the key hints. Both are still easy to read: each digit has a dark edge that separates it from the ground. Nothing in the bottom-left overlaps.",
		});
	});

	await t.step("faded against the sky", async () => {
		await s.look("Ana", yaw, 0.9);
		await sleep(800);
		await ana.screenshot("faded-sky", {
			expect: "Looking up at a bright daytime sky. The dimmed health number bottom left and the dimmed ammo count bottom right are still readable against the pale sky, with a dark edge on each digit.",
		});
	});

	await t.step("faded at night", async () => {
		await s.setTime("night");
		await s.look("Ana", yaw, -0.3);
		await sleep(FADE_MS);
		await ana.screenshot("faded-night", {
			expect: "A dark night scene. The dimmed health number and ammo count are readable but plainly less bright than the key hints; nothing in the bottom-left overlaps.",
		});
	});
});
