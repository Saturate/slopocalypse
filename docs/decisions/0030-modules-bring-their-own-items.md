# 0030. Modules bring their own items

Status: accepted
Date: 2026-12-29
Issue or PR: #568

## Context
Food adds 35 items, their loot weights and their trader stock. Until now every item lived in
the inventory's `items.json`, every price in `trader.json`, and a module that wanted an item
edited both. Deleting such a module leaves its items behind: things nobody can use, still
found in crates and sold at the stall. That breaks architecture rule 2 and 0020 (a module owns
everything that names it).

## Decision
- A module may hand the inventory its items while modules load:
  `add_items({items, kinds, categories, loot})` on the `inventory_api` node, in the same shape
  as `items.json`. It must declare `inventory` in `depends_on`, so the inventory is up first.
- `loot` holds tables rolled beside the inventory's own (`crates`, `npc_loot`, `reward_loot`),
  each with its own number of rolls. They are not merged into the existing table: 33 foods in
  the crate table would have made every gun part rarer.
- The trader publishes `trader.stocking` with `{stock, tabs}` once, the first time its goods
  are asked for, and modules append to both. The last tab stays last, since it also holds
  whatever no tab names.
- `trader.appraise` (from #565) gained `refused`: a reason the trader will not take the item.
- Item voxel models still live in `voxkit`, and `item_model` still knows each generator.

## Alternatives
- Keep adding to `items.json` and `trader.json`: simple, one file to tune, but the items stay
  when the module goes.
- Move every existing item to its module now: right in the end, but a large change with no
  effect players see. Existing items stay where they are until their module is reworked.
- One merged loot table with scaled weights: every new item would need the others retuned.

## Consequences
The food flag off means no food in crates, pockets or the stall. A save made with food in a bag
loses it when loaded without the module, as for any unknown item. Item ids must be unique
across modules; a module's item never overwrites an existing one. Revisit when a second module
wants to bring items with models of its own: `item_model` should then ask by event too.
