# 0037. People are smooth skins swept along bones

Status: accepted
Date: 2026-12-29
Issue or PR: #705

## Context
Soldiers, players and the people of the city were built from bevelled boxes and seven-sided
tubes, each part fixed to one bone. Beside curved cars (0035) and drawn walls (0034) they were the
roughest things on screen, and they are what a player looks at most. The skeleton, clips, hit
zones, armour, limbs and ragdolls all depend on the body's size and bones.

## Decision
`BodyShape` sweeps cross-sections along the bones into one indexed mesh with soft normals. A point
near a joint is shared by the two bones that meet there. `BodyParts` draws what every person has
with it: a head with a seeded face, hair, hands with fingers, legs, sleeves, shoes, and strips and
bands laid on whatever the trunk wears. The soldier's builder and `CivilianClothes` both use it.

The skeleton gains one joint a leg, the ankle (`Foot_L`, `Foot_R`), so a foot stays flat under a bent
knee. The other bones, the heights and the space armour is hollowed for are unchanged.

A vertex colour's alpha marks cloth. A faction's uniform is a copy of the mesh with only the cloth
dyed, one per faction and shared, so faces and hands keep their colour.

Each mesh carries detail steps the engine picks by size on screen. A look takes 20 to 30 ms
to draw, so all of them are drawn on worker threads while the world loads (`BodyMeshJob`), and the
limbs that can come off them are cut there too; the main thread only hands meshes to the GPU.

## Alternatives
- Imported character models: more detail for less work, but another style, licences to track, and
  the maintainer prefers generated assets.
- A shader that tints by the mask instead of copied meshes: one mesh fewer per faction, but the
  code that edits a body's material (first person, stencil marks) expects a standard material.
- Smoothing the old boxes with rounder tubes: joints would still open and faces stay boxes.
- Baking every look in a builder: no work at load, but megabytes of scenes in the repo, and a
  player's own colours in `enemies.json` would do nothing.

## Consequences
- A limb is cut through the middle of a joint, by the bone that carries most of each point.
- Vests and helmets are drawn the same way and carried by the same bones (`ArmourShape`, #710):
  padding laid over the clothes and shells over the head.
- Drawing code must not touch nodes or anything another look is drawn with: it runs beside others.
- A new garment is rings, strips and pads, not boxes. Anything thicker than 6.6 cm on the upper arm
  comes through the armband.
