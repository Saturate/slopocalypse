# 0036. Support is weight flowing to the ground

Status: accepted
Date: 2026-12-29
Issue or PR: #161

## Context

City buildings take holes but nothing falls: a floor with no wall under it stays up. A block has about half a million voxels, too many to work out one by one after every blast. The server decides what falls, clients replay it, and tests run on three systems, so the same holes must give the same fall everywhere.

## Decision

`voxkit_core::support` works it out on coarse cells of 4 x 4 x 4 voxels, in integers only.

- **Nodes.** Inside a coarse cell, voxels that touch and carry the same limits are one node. A wall either side of a gap is two nodes, and so are a wall and the floor that meets it, if their limits differ.
- **Contacts.** Where two nodes touch, each voxel face carries so many kilograms per square metre. Down and hanging go by the weaker side. Sideways goes by the shear of what reaches out and the compression of what it rests in, so a concrete floor in a brick wall holds by the concrete, while a brick front hung on a floor's edge holds only by the brick.
- **Flow.** Every node's weight goes through the contacts to the ground (voxels at y = 0) as a maximum flow. What falls is every node that leftover weight can still reach through contacts with room. What is left then stands: nothing that stays leans on what fell, so one solve is enough.
- **The same answer every time.** That set is the same for every maximum flow. So a solve starts from the last one's flow, and still gives exactly what a building worked out from scratch gives. Tests compare the two after random cuts, and one pins a hash. Another works a thousand tiny grids out separately, voxel by voxel, trying every set of nodes: the one that falls weighs most over what its contacts carry, and is the smallest that does.
- **The warning.** The sum at 80 % of the strength runs first. If all weight arrives, so it does at 100 %, and that is the whole solve. If not, the full sum goes on from there, and what only fails at 80 % is `strained`: where to creak.
- **An end to it.** One solve makes at most `Rules::passes` passes over the building, a count and not a time. Past that it says `unfinished` and nothing falls; the next solve goes on from there. Weight whose ways out lie farther and farther off costs a pass for each distance: 500 weak rungs between two rails take 499. Buildings needed 83 at most, 95 with a solid loft, so 400 is a safe limit.

The limits, in kg per square metre, are `bears` (down), `hangs` and `reaches` (sideways) in `modules/voxkit/data/materials.json`. The Rust tests use a copy of their own.

Sideways, divided by the density, is how far a material reaches out over nothing: wood 4 m, sheet metal and furniture 3 m, concrete 2.9 m, painted wood 1.5 m, glass 0.8 m. Brick and plaster reach 2 m: much less, and one lost window pier drops the wall above it. Lath and plaster, what ceilings and inner walls are made of, reaches 6 m, since a ceiling is one voxel thick here and has its joists inside it. Roof tiles reach 1 m, from rafter to rafter. Rafters carry 400 m, which stands for a beam as deep as it needs to be: what counts is that nearly nothing hangs from them, so a roof rests on the wall under its eaves and goes when that goes.

Office towers (`VoxOffice`) stand on `reinforced_concrete`: columns that bear twenty storeys, and beams that reach 20 m by the rule. A beam's cross-section is made to hold half a bay at each end and not a whole one, so a row of columns gone takes its bay down on every floor and leaves the next. Their outside walls are `cladding`, which bears its own few storeys at most: walls of `concrete` would hold a tower up after its columns went.

## Alternatives

- **Is it still connected to the ground?** Cheap, but a building stands on its last pillar.
- **Passing weight down over and over until it settles.** Where it stops depends on the order and the number of rounds, so an update would not match a build from scratch.
- **Beams with bending, or springs.** Closer to real life, with floating point or many more rounds, and more to tune.
- **Relabelling blocked nodes between searches of the building.** Tried: weight that can't get out goes in circles, and the worst solves took longer.
- **Trimming thin leftovers after a fall.** Not needed: over 160 blasts in four kinds of building no fall left a chain of coarse cells that wasn't there before.

## Consequences

- On an Apple M5 Pro, busy with other work, for 460,000 voxels: the first build and solve take 4 to 8 ms. Updating and solving after one hole takes 0.8 to 2.6 ms in the middle case; the worst of 200 was 11.3 ms, in plastered brick. Sixty holes along one front are worse, up to 20 ms for a hole, and a whole side gone takes up to 18 ms. A loft of solid brick took 40 ms. `support_times` prints these.
- There is no tipping: a tower on a thin foot at its edge stands while the foot isn't crushed. What falls can tip as a body.
- A cut that thins a wall inside one coarse cell, without going through, isn't noticed.
- The sums are cut into coarse cells, so where a part comes off is straight in steps of 0.6 m. `falls::tear` hides it: each part of 400 voxels or more takes up to three voxels of what it broke off from along, in lumps, on the server before the cut is sent. Steel and rafters stay whole. What that leaves loose drops as crumbs in the next sum, and crumbs tear nothing, so it ends.
- Buildings must be made so that they stand. City houses have cast landings, ceilings of lath, hollow lofts with the walls carried up from below, and chimneys on the stairwell's slab rafters under the tiles and steel beams over a gateway for that reason; `test_house_stands` and `test_city_stands` check every kind and the whole city. Furniture built into a model (only in the asset library) still drops its wall cupboards.

## In the game

The server asks a house after every blast, on a thread (`VoxelModel.support_start`, `CityCollapse`). What falls is sent as voxel edits, like the holes, so clients and late joiners get the same house without working anything out. It groans for `warning_seconds` first. Nothing is solid on its way down: whoever is where it lands is hurt once, by weight and height, and the chunks, dust and loose pieces are each client's own. What lands does not load or break what it lands on. In the street it leaves a heap (`voxkit_core::heap`): the server piles the fallen volume up, lets it slide until it holds, and sends one byte for each 0.3 m cell, so it is solid in the same place for everyone. A house has one heap, which grows with every fall. It stays out of the houses beside it. People and cars it would bury are put on top by the server, and loot, bodies, crates and charges, which never move, by each machine for itself. Blasts do not dig in it.
