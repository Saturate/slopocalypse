# Licences

Every third-party asset, generated asset and vendored code in this repo, with its source and licence. Add a row when adding the file.

| Path | What | Source | Licence | Added |
| --- | --- | --- | --- | --- |
| (not committed) `tools/godot/` | Godot Engine 4.7.2 binary, fetched by `tools/get-godot.ts` | https://github.com/godotengine/godot/releases/tag/4.7.2-stable | MIT | 2026-11-06 |
| `addons/gdUnit4/` | gdUnit4 6.2.3 test framework (dev only, excluded from exports) | https://github.com/godot-gdunit-labs/gdUnit4/releases/tag/v6.2.3 | MIT | 2026-11-06 |
| (not committed) `tools/changesetter/` | changesetter 0.5.2 release binary (dev tool: versions and changelog), fetched by `tools/get-changesetter.ts` (SHA256 pinned) | https://github.com/Saturate/changesetter/releases/tag/changesetter%40v0.5.2 | MIT (LICENSE file) | 2026-11-09 |
| (not committed) `addons/zylann.voxel/` | Voxel Tools 1.7 GDExtension, fetched by `tools/get-addons.ts` (SHA256 pinned) | https://github.com/Zylann/godot_voxel/releases/tag/v1.7x | MIT | 2026-11-06 |
| (not committed, Cargo) `modules/persistence/rust/core` | rusqlite 0.40.2 with bundled SQLite 3 (compiled into the server's persistence library) | https://crates.io/crates/rusqlite, https://sqlite.org | MIT (rusqlite), public domain (SQLite) | 2026-11-08 |
| `core/ui/fonts/BlackOpsOne-Regular.ttf` | Black Ops One, the UI heading font (licence text in `core/ui/fonts/OFL-BlackOpsOne.txt`) | https://github.com/google/fonts/tree/main/ofl/blackopsone | SIL OFL 1.1 | 2026-11-17 |
| `core/ui/fonts/BarlowCondensed-SemiBold.ttf`, `BarlowCondensed-Bold.ttf` | Barlow Condensed, the UI body and number font (licence text in `core/ui/fonts/OFL-BarlowCondensed.txt`) | https://github.com/google/fonts/tree/main/ofl/barlowcondensed | SIL OFL 1.1 | 2026-11-17 |
| `modules/world/textures/Grass004/` | Grass texture set (Color, NormalGL, Roughness 1K) | https://ambientcg.com/view?id=Grass004 | CC0 | 2026-11-06 |
| `modules/world/textures/Ground037/` | Dirt texture set (1K) | https://ambientcg.com/view?id=Ground037 | CC0 | 2026-11-06 |
| `modules/world/textures/Rock030/` | Rock texture set (1K) | https://ambientcg.com/view?id=Rock030 | CC0 | 2026-11-06 |
| `modules/world/textures/Concrete034/` | Concrete texture set (1K) | https://ambientcg.com/view?id=Concrete034 | CC0 | 2026-11-06 |
| `modules/world/textures/Planks037A/` | Wood planks texture set (1K) | https://ambientcg.com/view?id=Planks037A | CC0 | 2026-11-06 |
| `modules/world/textures/Bark014/` | Bark texture set (Color, NormalGL 1K) | https://ambientcg.com/view?id=Bark014 | CC0 | 2026-11-06 |
| `modules/loading/pictures/*.png` | The loading screen's six pictures, rendered in the game (#612) | `modules/loading/capture/pictures.gd` | AGPL-3.0-or-later | 2026-12-29 |

## Recorded sounds

Recordings live in `modules/audio/sounds/` (see its README) and each file gets a row in the table above, like any other asset:

- **Path:** the file, e.g. `modules/audio/sounds/rifle_1.ogg`. Takes cut from one source recording can share a row (`rifle_1.ogg`, `rifle_2.ogg`).
- **What:** what it is and who made it: "Rifle shot, close (by <author>)". The credits screen shows this column, so the author's name reaches players.
- **Source:** the link to the original page (freesound.org sound page, not a download link).
- **Licence:** CC0 or CC BY (with its version, e.g. CC BY 4.0). Nothing else without asking the maintainer first, including packs under their own licence, CC BY-NC and CC BY-ND, and "free for any use" without a named licence.
- **Added:** the date.

Note in the What column if the file was edited (cut, trimmed, normalised); CC BY asks for changes to be indicated.

## Tools (not shipped)

- **ffmpeg 9.0.2**, the "essentials" Windows build from gyan.dev (https://github.com/GyanD/codexffmpeg), GPL-3.0. Fetched by `tools/get-ffmpeg.ts` into the git-ignored `tools/ffmpeg/` to encode trailers; never bundled with the game.
