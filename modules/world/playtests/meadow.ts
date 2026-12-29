// Tall grass bends round a player and lies flat behind a real car (#329). Finds a meadow near
// the camp by the grass the client draws, walks through it and drives through it.
import { float, parseVec3, playtest, sleep, vec3, type Vec3 } from "../../../tools/lib/play.ts";

const field = (o: unknown, key: string): number => (typeof o === "object" && o !== null ? Number(Reflect.get(o, key)) : Number.NaN);
const TALL = 0.45;
const SPOTS = [[0, 0], [0, 8], [0, 16], [0, -8], [4, 4], [-4, 4]] as const;

export default playtest({ title: "A meadow bends round people and cars", needs: ["car"], screen: true }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day", args: ["--flags=enemies:off"] });
	const ana = s.client("Ana");
	await ana.worldReady();
	const home = await s.position("Ana");
	const height = async (x: number, z: number): Promise<number> => field(await ana.call("world:grass_at", float(x), float(z)), "height");
	const pressed = async (at: Vec3): Promise<number> => field(await ana.call("world:grass_at", float(at[0]), float(at[2])), "pressed");

	const findMeadow = async (): Promise<Vec3> => {
		for (let ring = 5; ring < 30; ring++) {
			for (let k = 0; k < 12; k++) {
				const x = home[0] + Math.cos((k / 12) * 2 * Math.PI) * ring * 12;
				const z = home[2] + Math.sin((k / 12) * 2 * Math.PI) * ring * 12;
				if ((await height(x, z)) < TALL || Number(await ana.call("world:road_gap", float(x), float(z))) < 30) continue;
				const rest = await Promise.all(SPOTS.map(([dx, dz]) => height(x + dx, z + dz)));
				const levels = await Promise.all(SPOTS.map(([dx, dz]) => s.ground(x + dx, z + dz)));
				if (Math.min(...rest) >= TALL && Math.max(...levels) - Math.min(...levels) < 1.5) return s.onGround(x, z);
			}
		}
		throw new Error("no tall meadow near the camp");
	};
	const at = await findMeadow();

	await t.step("walking through it bends it", async () => {
		await s.teleport("Ana", at);
		await ana.worldReady();
		const to = await s.onGround(at[0], at[2] + 6);
		await s.walkTo("Ana", to);
		const here = await s.position("Ana");
		if (!t.headless) await t.expect.poll(() => pressed([here[0] + 0.25, here[1], here[2]]), { what: "how flat the grass at her feet lies" }).toBeGreaterThan(0.2);
		await s.lookAt("Ana", [at[0], at[1] + 0.3, at[2]]);
		await ana.screenshot("walked", { expect: "First person in a meadow of tall grass by day, a faint parted path through it leading away from the viewer." });
	});

	await t.step("a car leaves a flattened lane", async () => {
		const [found] = await s.server.find("Car*", "VehicleBody3D", 10);
		if (found === undefined) throw new Error("no car in the world");
		const start = await s.onGround(at[0], at[2] - 8);
		const body = s.server.node(found.path);
		await body.set("global_position", vec3([start[0], start[1] + 0.8, start[2]]));
		await body.set("global_rotation", vec3([0, 0, 0]));
		await sleep(1500);
		const car = await s.enterCar("Ana");
		const intent = s.server.node(`${car}/Intent`);
		await intent.set("throttle", float(0.6));
		const place = async (): Promise<Vec3> => {
			const now = parseVec3(await s.server.node(car).get("global_position"));
			if (now === undefined) throw new Error("cannot read where the car is");
			return now;
		};
		await t.expect.poll(async () => (await place())[2] - at[2], { what: "metres the car drove past the middle", timeout: 12_000 }).toBeGreaterThan(8);
		await intent.set("throttle", float(-1));
		await sleep(1200);
		await intent.set("throttle", float(0));
		await intent.set("exit", true);
		await sleep(1500);
		const middle: Vec3 = [at[0], at[1], at[2] - 3];
		if (!t.headless) {
			const across = await Promise.all([-1.25, -1, -0.75, -0.5, 0.5, 0.75, 1, 1.25].map((dx) => pressed([middle[0] + dx, middle[1], middle[2]])));
			t.note(`pressed across the lane: ${across.map((v) => v.toFixed(2)).join(" ")}`);
			t.expect(Math.max(...across), "how flat the grass under a wheel lies").toBeGreaterThan(0.8);
		}
		await s.teleport("Ana", await s.onGround(at[0] + 2, at[2] - 11));
		await ana.worldReady();
		await s.lookAt("Ana", [at[0], at[1] + 0.2, at[2] - 2]);
		await ana.screenshot("driven", { expect: "Tall grass by day with a lane pressed flat through it where a car drove, the car standing at its far end." });
		t.note(`grass bending: ${JSON.stringify(await ana.perf()).match(/"world\/grass_bend":[^}\]]*[}\]]?/)?.[0] ?? "not in this sample"}`);
	});
});
