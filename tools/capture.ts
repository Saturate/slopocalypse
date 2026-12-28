// Renders a capture setup to a PNG so Claude (or a reviewer) can look at the game.
//   node tools/capture.ts --setup res://modules/player/capture/walk.gd --out screenshots/walk.png [--frames 90] [--sheet 6] [--driver vulkan] [--tile 0] [-- <game options>]
// Opens a real window: rendering is needed, headless Godot draws nothing. `--driver` picks
// another rendering driver (on macOS the Metal one gives up on frames over a second). `--tile`
// gives captures run at the same time a place each, so none covers another.
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { dirname, isAbsolute, join, resolve } from "node:path";
import { argv, env, exit, platform } from "node:process";
import { GODOT_NOISE } from "./lib/gate.ts";
import { cornerTile, localGodot, quietWindow, screenPixels } from "./lib/godot.ts";
import { scanLog } from "./lib/log-scan.ts";
import { run } from "./lib/proc.ts";

const root = resolve(import.meta.dirname, "..");

function arg(name: string, fallback?: string): string {
	const i = argv.indexOf(`--${name}`);
	const value = i >= 0 ? argv[i + 1] : fallback;
	if (value === undefined) {
		console.error(`missing --${name}`);
		exit(1);
	}
	return value;
}

const setup = arg("setup");
const outArg = arg("out");
const out = isAbsolute(outArg) ? outArg : join(root, outArg);
mkdirSync(dirname(out), { recursive: true });
// Keep Godot's importer away from captured PNGs.
const shots = join(root, "screenshots");
if (!existsSync(join(shots, ".gdignore"))) {
	mkdirSync(shots, { recursive: true });
	writeFileSync(join(shots, ".gdignore"), "");
}

const driverAt = argv.indexOf("--driver");
const driver = driverAt >= 0 ? argv[driverAt + 1] : undefined;
const quiet = quietWindow(platform, env);
const WINDOW = { width: 1280, height: 720 };
const TILE_GAP = 20;
const TIMEOUT_MS = 240_000;
const screen = argv.includes("--tile") ? screenPixels(platform) : undefined;
const tile = argv.includes("--tile") ? Number(arg("tile")) : 0;
if (!Number.isInteger(tile) || tile < 0) {
	console.error("--tile needs a whole number from 0");
	exit(1);
}
const place = screen === undefined ? [] : ["--position", cornerTile(tile, WINDOW, TILE_GAP, screen)];
const r = await run(
	localGodot(root),
	[
		...quiet.args,
		...place,
		...(driver !== undefined ? ["--rendering-driver", driver] : []),
		"--path", root,
		"--resolution", `${WINDOW.width}x${WINDOW.height}`,
		"--fixed-fps", "30",
		"-s", "res://tools/gd/capture.gd",
		"--",
		"--setup", setup,
		"--out", out,
		"--frames", arg("frames", "60"),
		"--sheet", arg("sheet", "1"),
		// Anything after a bare `--` goes to the game (a capture's own options: --map=, --seed=).
		...(argv.includes("--") ? argv.slice(argv.indexOf("--") + 1) : []),
	],
	{ cwd: root, timeoutMs: TIMEOUT_MS, env: quiet.env },
);
const problems = scanLog(r.output, GODOT_NOISE);
if (r.code !== 0 || problems.length > 0 || !existsSync(out)) {
	console.error(`capture failed (exit ${r.code})`);
	for (const p of problems.slice(0, 20)) console.error("  " + p);
	if (problems.length > 20) console.error(`  ... and ${problems.length - 20} more`);
	exit(1);
}
console.log(out);
