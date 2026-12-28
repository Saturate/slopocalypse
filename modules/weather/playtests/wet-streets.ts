// Weather (#631): players joining rain are in it; the server clears the sky, brings heavy rain
// and wet ground, and every client follows, with reflections only where that player wants them.
import { playtest } from "../../../tools/lib/play.ts";

const REFLECTIONS = "wet_reflections";

export default playtest({ title: "Weather: Ana and Bo see the server's rain and wet ground", needs: ["weather", "daytime"] }, async (t) => {
	const s = await t.session({ clients: ["Ana", "Bo"], time: 18, args: ["--flags=enemies:off", "--start=city", "--weather=light_rain", "--wetness=0.6"] });
	const ana = s.client("Ana");
	const bo = s.client("Bo");
	// What clients draw, from the settled state each hears from the server.
	const weather = async (game: typeof ana): Promise<{ kind: string; rain: number; wetness: number }> => {
		const v = await game.call("weather:report");
		if (typeof v !== "object" || v === null) throw new Error(`weather:report said ${JSON.stringify(v)}`);
		return { kind: String(Reflect.get(v, "kind")), rain: Number(Reflect.get(v, "rain")), wetness: Number(Reflect.get(v, "wetness")) };
	};
	const both = async (what: string, test: (w: { kind: string; rain: number; wetness: number }) => boolean): Promise<void> => {
		for (const game of [ana, bo]) await t.expect.poll(() => weather(game), { what: `the weather in ${game.name}'s game` }).toSatisfy(test, what);
	};

	await t.step("players joining rain are in it", () => both("to be light rain on wet ground", (w) => w.kind === "light_rain" && w.rain > 0.3 && w.wetness > 0.5));

	await t.step("the server clears the sky and dries the ground", async () => {
		await s.server.call("weather:server_set_weather", "dry");
		await s.server.call("weather:server_set_wetness", 0);
		await both("to be dry", (w) => w.kind === "dry" && w.rain === 0 && w.wetness === 0);
	});
	await new Promise((done) => setTimeout(done, 1500));
	await ana.screenshot("dry", { expect: "A city street in low evening sun under a clear sky. The ground is dry: matt, with no puddles or mirror images. No rain." });

	await t.step("heavy rain for everyone", async () => {
		await s.server.call("weather:server_set_weather", "heavy_rain");
		await s.server.call("weather:server_set_wetness", 1);
		await both("to be heavy rain on soaked ground", (w) => w.kind === "heavy_rain" && w.rain === 1 && w.wetness > 0.95);
	});
	await bo.setting(REFLECTIONS, false);
	// Time for the roof map to fill and the light to follow.
	await new Promise((done) => setTimeout(done, 4000));
	await ana.screenshot("rain", { expect: "The same street in heavy rain under a grey sky: slanting drops, small splashes on the ground, darker road and pavement with stepped-edged puddles that mirror buildings or trees." });
	await bo.screenshot("rain-no-reflections", { expect: "A street in heavy rain with puddles that show the sky's colour but no mirror images of buildings." });
});
