// Storms (#631): the server turns the weather to storm and strikes; both players see the same
// strike, and one can ask for softer flashes.
import { playtest } from "../../../tools/lib/play.ts";

export default playtest({ title: "Storm: Ana and Bo see the same lightning", needs: ["weather", "daytime"] }, async (t) => {
	const s = await t.session({ clients: ["Ana", "Bo"], time: 21, args: ["--flags=enemies:off", "--start=city", "--weather=storm", "--wetness=1"] });
	const games = [s.client("Ana"), s.client("Bo")];
	const report = async (game: (typeof games)[number]): Promise<{ storm: number; strikes: number; struck: string }> => {
		const v = await game.call("weather:report");
		if (typeof v !== "object" || v === null) throw new Error(`weather:report said ${JSON.stringify(v)}`);
		return { storm: Number(Reflect.get(v, "storm")), strikes: Number(Reflect.get(v, "strikes")), struck: JSON.stringify(Reflect.get(v, "struck")) };
	};

	await t.step("both are in the storm", async () => {
		for (const game of games) await t.expect.poll(() => report(game), { what: `the weather in ${game.name}'s game` }).toSatisfy((r) => r.storm === 1, "to be a full storm");
	});
	await s.client("Bo").setting("soft_lightning", true);

	await t.step("one strike, the same place for both", async () => {
		const before = await Promise.all(games.map(report));
		// Refused within three seconds of the storm's own lightning.
		if ((await s.server.call("weather:server_strike", 400, true)) !== true) {
			await new Promise((done) => setTimeout(done, 3200));
			await s.server.call("weather:server_strike", 400, true);
		}
		for (const [i, game] of games.entries()) {
			await t.expect.poll(() => report(game), { what: `lightning in ${game.name}'s game` }).toSatisfy((r) => r.strikes > (before[i]?.strikes ?? 0), "to have struck again");
		}
		const [ana, bo] = await Promise.all(games.map(report));
		if (ana?.struck !== bo?.struck) throw new Error(`Ana saw it at ${ana?.struck}, Bo at ${bo?.struck}`);
	});
	await new Promise((done) => setTimeout(done, 1500));
	await s.client("Ana").screenshot("storm", { expect: "A city street at night in a storm: heavy rain driven at a slant, dark broken cloud, wet road mirroring lamps and windows. Still light enough to walk by." });
});
