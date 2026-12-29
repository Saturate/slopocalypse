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

Limits the tests use, in kg per square metre. They belong in `data/materials.json` once the game reads them:

| Material | Down | Hanging | Sideways |
| --- | --- | --- | --- |
| concrete | 400,000 | 20,000 | 7,000 |
| brick, mortar | 160,000 | 500 | 1,250 |
| plaster | 160,000 | 500 | 1,600 |
| roof_tile (rafters counted in) | 160,000 | 5,000 | 9,000 |
| wood | 40,000 | 10,000 | 1,400 |
| painted_wood | 20,000 | 2,000 | 525 |
| sheet_metal | 60,000 | 20,000 | 750 |
| default | 60,000 | 4,000 | 4,000 |
| furniture | 4,000 | 1,000 | 1,500 |
| security_glass | 1,000 | 500 | 120 |
| other glass, bulb | 1,000 | 500 | 100 |

Sideways, divided by the density, is how far a material reaches out over nothing: wood 4 m, sheet metal and furniture 3 m, concrete 2.9 m, painted wood 1.5 m, glass 0.8 m, brick and plaster 0.7 m. That gap is why a front wall comes down and the floors behind it stay. Brick and plaster are set between two failures: much weaker, and one lost window pier drops the wall above it; much stronger, and a front with no ground floor hangs on. Brick from 1,150 to 1,300 with plaster from 1,500 to 1,700 passes both.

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
- Tears follow the coarse cells, so edges are straight in steps of 0.6 m until something roughens them.
- Things of equal limits share nodes. A plaster-lined front wall and a plaster ceiling do, which lets the wall hang on more than its edge. Concrete under the floor avoids it.
- A building of bare brick, which the generator never makes, still loses the strip of wall over one missing pier.
- Buildings must be made so that they stand, and today's are not. Stairwell floors of brick on plaster fall untouched. The flats' floors, a voxel of wood on one of plaster, stand at 98 % of the strength with other floors mended, so they creak from the start. A loft filled with solid brick falls. Concrete stairwell floors, concrete for the voxel under the flats' wood, and a hollow loft with the cross walls carried up bring it to 61 %, or 77 % with no partitions.
- Plaster ceilings a voxel thick hang by plaster's own limit, which holds for voxels up to 0.16 m at the 80 % share.
