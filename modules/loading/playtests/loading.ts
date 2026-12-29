// The loading screen (#614): a real join ends with it gone, the game in the player's hands
// and every stage gone through.
import { playtest } from "../../../tools/lib/play.ts";

const SCREEN = "/root/Boot/Modules/loading/LoadingScreen";

export default playtest({ title: "Loading screen: gone once you stand in the world", needs: ["loading"], screen: true }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day", args: ["--flags=enemies:off", "--loading-screen"] });
	const ana = s.client("Ana");
	await t.step("the screen goes and the world shows", async () => {
		await t.expect
			.poll(async () => ana.node(SCREEN).get("layer").then(() => "up", () => "gone"), { what: "the loading screen", timeout: 90_000 })
			.toBe("gone");
		// Building shows as a stage of its own only when it takes longer than the ground did.
		const stages = String(await ana.call("loading:went_through"));
		t.expect(await ana.call("loading:went_through"), "the stages it went through").toEqual(["connect", "map", "world", "ground", ...(stages.includes("build") ? ["build"] : [])]);
		await ana.screenshot("in-the-world", { expect: "First person in the game world in daylight, with the health and ammo readouts. No menu, card, panel or loading bar over it." });
	});
});
