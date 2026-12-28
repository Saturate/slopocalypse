# 0025. People mark the stencil for see-through things

Status: accepted
Date: 2026-12-28
Issue or PR: #627

## Context
Lit windows are see-through panes at the wall's outer face, drawn over whatever is in the
room. They hid the people in it, who could still see out: one-way glass for guards and
players.

## Decision
Materials on a person's body write `StencilMarks.PERSON` (1) to the stencil buffer
(`core/stencil_marks.gd`). A see-through shader that must not hide people reads it with
`stencil_mode read, compare_not_equal, 1;`. Copies of a marked material keep the mark, so
tinted soldiers, corpses and severed limbs have it too. A new kind of mark gets its own
constant in `StencilMarks`.

## Alternatives
- Telling people from the room by depth behind the pane: tried. Seen along the street, side
  walls counted as people and the window went dark, and anyone deeper in was still hidden.
- Never lighting windows with a guard behind them: players and patrols move, guards die, and
  dark windows would give guards away.

## Consequences
- Only see-through materials can read the stencil in Godot 4.7. Opaque ones that write it
  stay in the opaque pass.
- Anything new worn on a body (armour, helmets) needs the mark, or the glow covers it.
- Held guns and the caps on severed limbs are not marked, so a lit window's glow covers them.
