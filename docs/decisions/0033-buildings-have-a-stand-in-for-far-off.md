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

Nothing may be seen to change over (#709). A shader that fades by distance measures from `MAIN_CAM_INV_VIEW_MATRIX`: in a shadow pass everything else, `StandardMaterial3D`'s own distance fade included, measures from the shadow's camera. `modules/world/capture/pops.gd` walks a road or a street in 10 cm steps and names the frames in which a part of the picture changes far more than in those round it.

- Streets and country roads change bit by bit: both steps are there for 14 m, and each spot of the ground shows one or the other by its own distance (`WetGround.cross_over`).
- A house changes in one frame, and its walls are alike enough for nobody to see it. Its windows were not: clear panes added the whole of the haze and shone white, the stand-in's were dull. The panes of a house with a stand-in now turn solid with the house's distance, the one the change itself is measured by, and are the stand-in's before that takes over. Other glass (lamps, mission buildings) stays clear.
- Whoever is behind a pane is left out of it near and far, since a pane that turns solid would hide them.

## Consequences

- Buildings that get shot at (`editable`) are drawn whole at any distance: a stand-in would have to be made again for every hole.
- A model takes a little longer to load fully, and its stand-in stays in graphics memory beside it. The city's come to 0.8 million triangles.
- A generator needs nothing extra for this; anything drawn through `VoxelChunkedMesh` gets it.
- A house going up asks for its stand-in before its sections are drawn (#709), so a town far off is there at once and its rooms follow while you play. While a loading screen is up only houses within one and a half far distances are drawn whole, and the screen waits for the rooms of no others, only for their stand-ins. Models without a stand-in (`editable`) are drawn whole however far off they are.
