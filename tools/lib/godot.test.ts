import { test } from "node:test";
import assert from "node:assert/strict";
import { assetFor, cornerTile, executableIn, GODOT_BUNDLE_ID, GODOT_VERSION, parseScreen, quietWindow } from "./godot.ts";

test("pinned version is 4.7.2-stable", () => {
	assert.equal(GODOT_VERSION, "4.7.2-stable");
});

test("picks the official asset for each supported platform", () => {
	assert.equal(assetFor("win32", "x64"), "Godot_v4.7.2-stable_win64.exe.zip");
	assert.equal(assetFor("win32", "arm64"), "Godot_v4.7.2-stable_windows_arm64.exe.zip");
	assert.equal(assetFor("linux", "x64"), "Godot_v4.7.2-stable_linux.x86_64.zip");
	assert.equal(assetFor("linux", "arm64"), "Godot_v4.7.2-stable_linux.arm64.zip");
	assert.equal(assetFor("darwin", "x64"), "Godot_v4.7.2-stable_macos.universal.zip");
	assert.equal(assetFor("darwin", "arm64"), "Godot_v4.7.2-stable_macos.universal.zip");
});

test("rejects platforms without an official build", () => {
	assert.throws(() => assetFor("freebsd", "x64"), /no official Godot build/);
	assert.throws(() => assetFor("linux", "ia32"), /no official Godot build/);
});

test("console executable on Windows so headless output reaches the terminal", () => {
	assert.equal(
		executableIn("tools/godot", "win32", "x64"),
		"tools/godot/Godot_v4.7.2-stable_win64_console.exe",
	);
	assert.equal(
		executableIn("tools/godot", "linux", "arm64"),
		"tools/godot/Godot_v4.7.2-stable_linux.arm64",
	);
	assert.equal(
		executableIn("tools/godot", "darwin", "arm64"),
		"tools/godot/Godot.app/Contents/MacOS/Godot",
	);
});

test("a tool's window on macOS keeps drawing on top in the corner without taking focus", () => {
	const w = quietWindow("darwin", { __CFBundleIdentifier: "com.example.terminal", HOME: "/h" });
	assert.deepEqual(w.args, ["--audio-driver", "Dummy", "--always-on-top", "--position", "99999,99999"]);
	assert.equal(w.env.__CFBundleIdentifier, GODOT_BUNDLE_ID);
	assert.equal(w.env.HOME, "/h");
});

test("other systems keep the window as it is, without sound", () => {
	const env = { HOME: "/h" };
	assert.deepEqual(quietWindow("win32", env), { args: ["--audio-driver", "Dummy"], env });
	assert.deepEqual(quietWindow("linux", env), { args: ["--audio-driver", "Dummy"], env });
});

test("SLOP_SOUND=1 keeps the sound", () => {
	assert.deepEqual(quietWindow("linux", { SLOP_SOUND: "1" }).args, []);
	assert.deepEqual(quietWindow("darwin", { SLOP_SOUND: "1" }).args, ["--always-on-top", "--position", "99999,99999"]);
});

test("the screen size is read from the display report", () => {
	assert.deepEqual(parseScreen("Displays:\n  Color LCD:\n    Resolution: 3456 x 2234 Retina\n"), { width: 3456, height: 2234 });
	assert.equal(parseScreen("no display here"), undefined);
});

test("tiled windows fill from the bottom-right corner, two to a row", () => {
	const screen = { width: 3456, height: 2234 };
	const win = { width: 960, height: 540 };
	assert.equal(cornerTile(0, win, 20, screen), "1496,1674");
	assert.equal(cornerTile(1, win, 20, screen), "2476,1674");
	assert.equal(cornerTile(2, win, 20, screen), "1496,1114");
	assert.equal(cornerTile(0, win, 20, { width: 800, height: 400 }), "0,0");
});
