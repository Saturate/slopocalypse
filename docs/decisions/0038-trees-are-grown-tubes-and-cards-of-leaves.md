# 0038. Trees are grown as tubes and cards of leaves

Status: accepted
Date: 2026-12-29
Issue or PR: #706, #709

## Context

Trees were voxel models: a crown was a few lumpy balls of 15 cm cubes, 45 cm from 70 m on. Every tree of a chunk switched between the two at once, and the whole chunk appeared at 260 m, which was the most visible pop-in outdoors. Buildings stay blocks (0034) because they break into blocks. A tree breaks in one place, across its trunk.

## Decision

- `TreeShape` grows a tree from a kind in `trees.json`: a tapering trunk with roots, branches as smooth tubes, and clumps of leaves as cards round a dark heart. It is plain numbers, so it runs on worker threads, and the same seed grows the same tree on every machine.
- The pictures on the cards are drawn by code (`LeafSheets`) when the first tree is needed. There are no image files.
- Each card is lit as a part of a round crown, not as a flat card.
- Every branch remembers the height at which it leaves the trunk. A cut draws the same tree twice, below the cut and above it, both with the same slanted, splintered break. Bites from bullets push the bark in.
- Near trees, far trees and no trees change over in the shader, a few pixels at a time and by each tree's own distance from the camera. Many trees share one MultiMesh, and Godot's own ranges fade the whole of it at once.
- One generator, `VoxTree`, replaces the leaf tree and the pine. The city's streets, the hand-made blocks and the asset library show it.

## Consequences

- The server grows trees too: trunk width, height and crown come from the shape and decide what stops a bullet and what hides a person. `trees.json` must be the same on both.
- A discard in the shader makes the GPU give up some of its early depth test, and cards overlap. Crowns cost more to fill than cubes did; the PR has the numbers.
- Near and far trees share a cell, and a cell keeps both while any tree in it may need either. The vertices of the hidden one are folded into a point, so they cost their transform and no pixels. Smaller cells would save that and cost draw calls.
- Saves know a felled tree by its number in its chunk. Whatever changes which spots are taken renumbers them, so a tree too wide for where it stands (by the wires) becomes a slimmer kind and keeps its spot.
- A tree in a hand-made block stops people with its trunk only. Its leaves used to be solid.
