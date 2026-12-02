// Guns fire the rounds carried (#563): a new player's rifle starts empty, R swaps in the kit's
// full 45-round spare, shots drain it, and a reload with only the empty 30 left shows the
// "no magazine" hint and changes nothing. Screenshots show the HUD readout for the blind review.
import { playtest, sleep, type Session } from "../../../tools/lib/play.ts";

async function loaded(s: Session, name: string): Promise<number> {
	const me = await s.player(name);
	return Number(await s.client(name).node(`${me.path}/Head/Camera/Weapon_primary`).get("_synced_ammo"));
}

export default playtest({ title: "Ammo: an empty rifle, a reload from the carried spare, and no magazine left", needs: ["weapons", "inventory"] }, async (t) => {
	const s = await t.session({ clients: ["Ana"], time: "day" });
	const ana = s.client("Ana");
	await ana.worldReady();
	const home = await s.position("Ana");
	const ahead: readonly [number, number, number] = [home[0], home[1] - 1.5, home[2] - 12];

	await t.step("the rifle starts empty", async () => {
		await t.expect.poll(() => loaded(s, "Ana"), { what: "Ana's rifle", timeout: 10_000 }).toBe(0);
		await ana.screenshot("empty", { expect: "The ammo readout bottom right shows 00 / 30 with the rifle's calibre 5.56x45 and the rounds carried (+45) above it." });
	});

	await t.step("R loads the full spare from the gear", async () => {
		await s.action("Ana", "reload");
		await t.expect.poll(() => loaded(s, "Ana"), { what: "Ana's rifle after a reload", timeout: 10_000 }).toBe(45);
		await ana.screenshot("loaded", { expect: "The ammo readout shows 45 / 45, and the carried count above it is +0: the only full magazine is now in the gun." });
	});

	await t.step("shots drain it and a reload with only an empty magazine left does nothing", async () => {
		const fired = await s.fire("Ana", ahead, { shots: 3 });
		const left = await loaded(s, "Ana");
		t.expect(left, "rounds left after firing").toBe(45 - fired);
		await s.action("Ana", "reload");
		await sleep(300);
		await ana.screenshot("no-magazine", { expect: "The line above the ammo count reads NO MAGAZINE; the count still shows what is left in the gun (about 42), not a full magazine." });
		await sleep(3_000);
		t.expect(await loaded(s, "Ana"), "rounds after a reload with nothing to load").toBe(left);
	});
});
