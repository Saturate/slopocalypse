# 0023. Items carry their contents as data

Status: accepted
Date: 2026-12-01
Issue or PR: #563

## Context
Ammo becomes something you carry and spend (#562): rounds stack, and a magazine holds rounds
in order. Until now an item was an id and a place on a grid (`Placed` in the inventory's Rust
core). A few items had extra data in the inventory module (`_item_data`, keyed by the item's
uid: a gun's `{build}`), but only player gear saved it, the owner's client never received it,
and ground loot and crate contents were saved as bare ids. A count or a magazine's rounds
would have been lost on every save and invisible on every tile.

## Decision
- An item is its placement plus an optional data dictionary keyed by its uid, as guns already
  were. Two fields join `build`: `count` for items that stack (`stack` in `items.json` is the
  most a stack holds; no `count` means one) and `rounds` for magazines (round item ids in
  load order, the last one fires first).
- The data goes wherever the item goes: between grids and containers, onto the ground and
  back, into the save (player gear, ground loot and crate contents alike), and to the owner's
  client in every inventory and open-container snapshot (`data`: uid to data), so tiles can
  show counts and loads.
- Rules over counts and contents (merging and splitting stacks, loading and unloading a
  magazine round by round, picking the fullest magazine for a reload) are pure rules over
  data, so they live in the inventory's Rust core and are tested there, per the language
  split. The module keeps uids, RPCs and the data store.
- The bolt rifle keeps its detachable 5-round magazine (`mag_bolt_5` in `parts.json`) rather
  than loading loose rounds as #563 first said; only the Python loads loose rounds.

## Alternatives
- A magazine as a tiny container grid of round items: every round would be an item with a
  uid and a place, a lot of state and replication for what is a list.
- Counts and contents as fields on Rust's `Placed`: placement rules would carry gameplay
  data they never use, and every other item would pay for the fields.
- Stacks as separate entities outside the grid: two models for one thing on a tile.

## Consequences
- The save format changes (schema 8: ground loot and crate items gain `data`); the maintainer
  approved a fresh world save for the ammo work.
- Snapshots to clients grow by the data of the items in them; small for counts and lists of
  round ids, and only sent on change. Ground loot is public: its data rides in the loot's
  spawn to every client, late joiners included.
- Data that goes away with its item is dropped from the store (`_forget`): a body or crate
  removed, a player's gear replaced or gone. Uids are never reused, so a missed entry costs
  memory, never wrong data.
- Inventory moves are still logged and published as events, not journaled; the journal comes
  with #11.
