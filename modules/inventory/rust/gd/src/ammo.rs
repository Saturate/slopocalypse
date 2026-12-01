//! `ContentRules`: the item-contents rules (inventory_core::ammo) for GDScript, as static
//! functions over plain values.

use godot::prelude::*;
use inventory_core::ammo;

#[derive(GodotClass)]
#[class(init, base = RefCounted)]
pub struct ContentRules {
    base: Base<RefCounted>,
}

#[godot_api]
impl ContentRules {
    /// `[left of from, onto now]` after moving what fits of a stack of `from` onto `onto`,
    /// each at most `max`.
    #[func]
    fn merge(from: i64, onto: i64, max: i64) -> PackedInt64Array {
        let (left, now) = ammo::merge(count(from), count(onto), count(max));
        PackedInt64Array::from(&[i64::from(left), i64::from(now)])
    }

    /// `rounds` with `round` on top, or unchanged when it is already at `capacity`.
    #[func]
    fn load_one(rounds: PackedStringArray, capacity: i64, round: GString) -> PackedStringArray {
        let mut list = strings(&rounds);
        ammo::load_one(
            &mut list,
            usize::try_from(capacity).unwrap_or(0),
            &round.to_string(),
        );
        packed(&list)
    }

    /// The top round (the last loaded), or "" for an empty magazine.
    #[func]
    fn top_round(rounds: PackedStringArray) -> GString {
        let mut list = strings(&rounds);
        GString::from(ammo::unload_one(&mut list).unwrap_or_default().as_str())
    }

    /// The index of the fullest of `loads` (rounds per magazine), or -1 when none has any.
    #[func]
    fn fullest(loads: PackedInt64Array) -> i64 {
        let list: Vec<usize> = loads
            .as_slice()
            .iter()
            .map(|&n| usize::try_from(n).unwrap_or(0))
            .collect();
        ammo::fullest(&list).map_or(-1, |i| i64::try_from(i).unwrap_or(-1))
    }
}

fn count(n: i64) -> u32 {
    u32::try_from(n.max(0)).unwrap_or(u32::MAX)
}

fn strings(a: &PackedStringArray) -> Vec<String> {
    a.as_slice().iter().map(|s| s.to_string()).collect()
}

fn packed(list: &[String]) -> PackedStringArray {
    list.iter().map(|s| GString::from(s.as_str())).collect()
}
