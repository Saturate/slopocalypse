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

The skeleton, the heights and the space armour is hollowed for are unchanged.

A vertex colour's alpha marks cloth. A faction's uniform is a copy of the mesh with only the cloth
dyed, one per faction and shared, so faces and hands keep their colour.

Each mesh carries detail steps the engine picks by size on screen. Every look is made while the
world loads, one a frame.

## Alternatives
- Imported character models: more detail for less work, but another style, licences to track, and
  the maintainer prefers generated assets.
- A shader that tints by the mask instead of copied meshes: one mesh fewer per faction, but the
  code that edits a body's material (first person, stencil marks) expects a standard material.
- Smoothing the old boxes with rounder tubes: joints would still open and faces stay boxes.

## Consequences
- A limb is cut through the middle of a joint, by the bone that carries most of each point.
- Armour and helmets are still blocks (voxels), worn over a smooth body.
- A new garment is rings, strips and pads, not boxes. Anything thicker than 6.6 cm on the upper arm
  comes through the armband.
