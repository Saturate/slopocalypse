// A mission's buildings stay up on a client when the mission's status changes after they were
// shot at. They used to be torn down and rebuilt at the next kill, a stutter for everyone.
import { float, parseVec3, playtest, sleep } from "../../../tools/lib/play.ts";

const BUILDING = "/root/Boot/Modules/missions/Building0";
// Only the server reads `max_edits`, so on a client it can mark the node: a rebuilt one has
// the configured value again.
const MARK = 4321;

export default playtest({ title: "A mission's shot-up buildings outlive a status change", needs: ["missions", "weapons"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day" });
	const ana = s.client("Ana");
	await ana.worldReady();
	await s.server.node(`${(await s.player("Ana")).path}/Health`).set("invulnerable", true);

	await t.step("a mission with buildings is on", async () => {
		t.expect(await s.server.call("missions:server_choose", 1, 0), "the mission is chosen").toBe(true);
		t.expect(await s.server.call("missions:server_ride_out"), "Ana rides out").toBe(true);
		await t.expect.poll(() => ana.node(BUILDING).exists(), { what: "the client has the building" }).toBe(true);
	});

	await t.step("rounds take voxels out of the building", async () => {
		const at = parseVec3(await s.server.node(BUILDING).get("global_position"));
		if (at === undefined) throw new Error("the building has no position");
		await s.teleport("Ana", await s.onGround(at[0] + 9, at[2]));
		await sleep(1_000);
		const edits = async (): Promise<number> => Number(await s.server.node(BUILDING).get("_edit_count"));
		for (let tries = 0; tries < 6 && (await edits()) === 0; tries++) {
			await s.fire("Ana", [at[0], at[1] + 1.2, at[2]], { shots: 3 });
			await sleep(500);
		}
		t.expect(await edits(), "voxel edits on the server").toBeGreaterThan(0);
	});

	await t.step("the client keeps the same building", async () => {
		await ana.node(BUILDING).set("max_edits", float(MARK));
		await s.server.call("missions:type_changed");
		await sleep(1_000);
		t.expect(await ana.node(BUILDING).get("max_edits"), "the mark on the client's building").toBe(MARK);
	});
});
