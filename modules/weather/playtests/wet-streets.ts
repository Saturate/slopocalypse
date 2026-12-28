// Wet ground (#631): the server wets the world and every client's ground follows, with
// reflections only where that player wants them; it all goes when the ground dries.
import { playtest } from "../../../tools/lib/play.ts";

const WEATHER = "/root/Boot/Modules/weather";
const REFLECTIONS = "wet_reflections";

export default playtest({ title: "Wet ground: Ana and Bo see the server's wetness", needs: ["weather", "daytime"] }, async (t) => {
	const s = await t.session({ clients: ["Ana", "Bo"], time: 18, args: ["--flags=enemies:off", "--start=city", "--wetness=0.5"] });
	const ana = s.client("Ana");
	const bo = s.client("Bo");
	const wetness = (game: typeof ana) => async () => Number(await game.node(WEATHER).get("wetness"));

	await t.step("players joining a wet world hear how wet it is", async () => {
		await t.expect.poll(wetness(ana), { what: "wetness in Ana's game" }).toBe(0.5);
		await t.expect.poll(wetness(bo), { what: "wetness in Bo's game" }).toBe(0.5);
	});
	await s.server.call("weather:server_set_wetness", 0);
	await t.expect.poll(wetness(ana), { what: "wetness in Ana's game" }).toBe(0);
	await ana.screenshot("dry", { expect: "A city street in low evening sun. The ground is dry: matt, with no puddles or mirror images." });

	await t.step("the server soaks the ground", async () => {
		await s.server.call("weather:server_set_wetness", 1);
		await t.expect.poll(wetness(ana), { what: "wetness in Ana's game" }).toBe(1);
		await t.expect.poll(wetness(bo), { what: "wetness in Bo's game" }).toBe(1);
	});
	await bo.setting(REFLECTIONS, false);
	// Time for the roof map to fill.
	await new Promise((done) => setTimeout(done, 4000));
	await ana.screenshot("wet", { expect: "The same street, wet: darker road and pavement with stepped-edged puddles that mirror the sky, buildings or trees. Ground under a roof is dry." });
	await bo.screenshot("wet-no-reflections", { expect: "A wet street with puddles that show the sky's colour but no mirror images of buildings." });

	await t.step("it dries for everyone", async () => {
		await s.server.call("weather:server_set_wetness", 0);
		await t.expect.poll(wetness(ana), { what: "wetness in Ana's game" }).toBe(0);
		await t.expect.poll(wetness(bo), { what: "wetness in Bo's game" }).toBe(0);
	});
});
