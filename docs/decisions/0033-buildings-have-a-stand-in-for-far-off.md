# 0033. Buildings have a stand-in for far off, and another for their shadow

Status: accepted
Date: 2026-12-29
Issue or PR: #365

## Context

A building is drawn from its voxels, rooms, stairs and furniture included, and the speckle in its walls keeps neighbouring faces from merging. The city came to 20 million triangles, drawn again for each shadow pass, and took most of the graphics card's time from anywhere it was in view.

## Decision

`VoxelChunkedMesh` has the mesher threads make two more meshes of a model that is not `editable`, before its own sections when it is drawn gradually:

- Past `sections.far_distance` (voxkit.json) only the faces open to the air outside are drawn, with neighbours of about one colour merged into one face. Its glass is opaque, and set back a little so a lit window shows in front of it. People are left out of it (their stencil mark): someone at a window can see out and shoot, so they must be seen.
- At any distance its shadow comes from a mesh of exactly the same walls and rooms without their colours, so light still falls through the windows. It is the only one that casts: lamps draw the shadow of all that is near them, whatever its distance from the camera.

The stand-in's walls decide for the whole building when to change (`visibility_parent`). Sections measuring their own distance would change one by one and leave holes.

Streets do the same with less: past `street_detail_distance` (city.json) only the surface from above, in lengths of about 10 m.

## Consequences

- Buildings that get shot at (`editable`) are drawn whole at any distance: a stand-in would have to be made again for every hole.
- A model takes a little longer to load fully, and its stand-in stays in graphics memory beside it. The city's come to 0.8 million triangles.
- A generator needs nothing extra for this; anything drawn through `VoxelChunkedMesh` gets it.
- A house going up asks for its stand-in before its sections are drawn (#709), so a town far off is there at once and its rooms follow while you play. While a loading screen is up only houses within one and a half far distances are drawn whole, and the screen waits for the rooms of no others, only for their stand-ins. Models without a stand-in (`editable`) are drawn whole however far off they are.
