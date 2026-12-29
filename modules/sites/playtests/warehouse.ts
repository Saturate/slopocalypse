// A BLÅGUL warehouse in a live session (#643): Ana walks in from the car park and searches a
// blue crate. Notes the frame time in the car park, inside, and in the camp to compare.
import { distance, type Game, nodePath, parseVec3, playtest, sleep, type Vec3 } from "../../../tools/lib/play.ts";

const field = (o: unknown, key: string): unknown => (typeof o === "object" && o !== null ? Reflect.get(o, key) : undefined);
const BLAAGUL = ["koettbollar", "lingonsylt", "snabbmiddag", "korv", "dajmtarta", "vatten", "insexnyckel", "spare_screw"];
const SAMPLES = 5;

const frameTime = async (game: Game): Promise<string> => {
	const frames: number[] = [];
	const draws: number[] = [];
	for (let i = 0; i < SAMPLES; i++) {
		await sleep(1100);
		const sample = await game.perf();
		frames.push(Number(field(sample, "frame_ms_mean")));
		draws.push(Number(field(sample, "draw_calls")));
	}
	const middle = (list: number[]): number => list.sort((a, b) => a - b)[Math.floor(list.length / 2)] ?? Number.NaN;
	return `${middle(frames).toFixed(2)} ms a frame, ${middle(draws)} draw calls`;
};

export default playtest({ title: "Into a BLÅGUL warehouse", needs: ["sites", "food", "inventory"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day", args: ["--flags=enemies:off"] });
	const ana = s.client("Ana");
	await ana.worldReady();
	if (!t.headless) t.note(`in the camp: ${await frameTime(ana)}`);

	const pieces = await s.server.find("Warehouse*", "", 200);
	let hall: { at: Vec3; yaw: number } | undefined;
	for (const piece of pieces) {
		const node = s.server.node(piece.path);
		if ((await node.get("generator")) !== "VoxWarehouse") continue;
		const at = parseVec3(await node.get("global_position"));
		const turned = parseVec3(await node.get("global_rotation"));
		if (at !== undefined && turned !== undefined) hall = { at, yaw: turned[1] };
		break;
	}
	if (hall === undefined) throw new Error("no warehouse on this map");
	const { at, yaw } = hall;
	const spot = (x: number, y: number, z: number): Vec3 => [at[0] + x * Math.cos(yaw) + z * Math.sin(yaw), at[1] + y, at[2] - x * Math.sin(yaw) + z * Math.cos(yaw)];

	const crates: { path: string; at: Vec3 }[] = [];
	for (const found of await s.server.find("Crate*", "StaticBody3D", 200)) {
		const node = s.server.node(found.path);
		const there = parseVec3(await node.get("global_position"));
		if (there !== undefined && distance(there, at) < 45) crates.push({ path: found.path, at: there });
	}

	await t.step("blue crates stand in and round it, full of BLÅGUL", async () => {
		t.expect(crates.length, "crates at the warehouse").toBe(7);
		for (const crate of crates) {
			const held = await s.server.call("inventory:crate_contents", nodePath(crate.path));
			t.expect(Array.isArray(held) && held.length > 2 && held.every((item) => BLAAGUL.includes(String(item))), `${crate.path.split("/").pop()} holds only BLÅGUL`).toBe(true);
		}
	});

	await t.step("she walks in from the car park", async () => {
		await s.teleport("Ana", spot(0, 0.6, -31));
		await ana.worldReady();
		await s.lookAt("Ana", spot(0, 4, -15));
		if (!t.headless) {
			t.note(`in the car park: ${await frameTime(ana)}`);
			await ana.screenshot("car-park", { expect: "A big blue box of a store with a yellow band and a sign in large blue letters, a yellow canopy over a wide open entrance, seen across a car park with painted bays." });
		}
		await s.walkTo("Ana", spot(0, 0.5, -12));
		const here = await s.position("Ana");
		t.expect(here[1] - at[1], "metres above the ground: on the hall's floor").toBeGreaterThan(0.4);
		await s.lookAt("Ana", spot(0, 2, 10));
		if (t.headless) return;
		t.note(`inside: ${await frameTime(ana)}`);
		await ana.screenshot("inside", { expect: "Inside a large hall: rows of tall steel shelving, blue and orange, with cardboard boxes on them, columns, and a wall with roller shutters at the far end, one of them open." });
	});

	await t.step("she searches the crate by the entrance", async () => {
		const door = spot(0, 0.5, -12);
		const crate = [...crates].sort((a, b) => distance(a.at, door) - distance(b.at, door)).find((c) => distance(c.at, door) > 10);
		if (crate === undefined) throw new Error("no crate in the lobby");
		await s.walkTo("Ana", crate.at, { within: 1.6 });
		await s.lookAt("Ana", [crate.at[0], crate.at[1] + 0.4, crate.at[2]]);
		if (!t.headless) await ana.screenshot("crate", { expect: "A blue crate with yellow bands and lid on a pale floor in front of the viewer, with a name over it." });
		await s.action("Ana", "interact");
		await sleep(900);
		if (!t.headless) await ana.screenshot("search", { expect: "An inventory screen with the crate's contents on one side: food packs and small hardware with their names." });
	});

	await t.step("at night the store is lit", async () => {
		if (t.headless) return;
		await s.action("Ana", "interact");
		await s.setTime("night");
		await s.teleport("Ana", spot(-12, 0.6, -33));
		await s.lookAt("Ana", spot(2, 3, -15));
		await sleep(1500);
		await ana.screenshot("night", { expect: "The store at night: a dark building whose wide entrance is lit from inside, racks showing through it." });
	});
});
