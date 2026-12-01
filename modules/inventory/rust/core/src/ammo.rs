//! Rules over item contents (docs/decisions/0023): stacks of rounds merge up to their size,
//! a magazine takes rounds one at a time up to its capacity and gives them back last in
//! first out, and a reload picks the fullest magazine. Pure: counts and lists in, counts
//! and lists out; the inventory module keeps uids and timing.

/// Moves as much of a stack of `from` as fits onto one of `onto`, each at most `max`.
/// Returns (what is left of `from`, what `onto` holds now).
pub fn merge(from: u32, onto: u32, max: u32) -> (u32, u32) {
    let room = max.saturating_sub(onto);
    let moved = from.min(room);
    (from - moved, onto + moved)
}

/// Puts one `round` on top of a magazine's `rounds` if it has room under `capacity`.
pub fn load_one(rounds: &mut Vec<String>, capacity: usize, round: &str) -> bool {
    if rounds.len() >= capacity {
        return false;
    }
    rounds.push(round.to_string());
    true
}

/// Takes the top round off a magazine (the last loaded), if it has any.
pub fn unload_one(rounds: &mut Vec<String>) -> Option<String> {
    rounds.pop()
}

/// The index of the magazine with the most rounds among `loads` (rounds each), the first of
/// equals, or None when none has any.
pub fn fullest(loads: &[usize]) -> Option<usize> {
    let mut best: Option<(usize, usize)> = None;
    for (i, &n) in loads.iter().enumerate() {
        if n > 0 && best.is_none_or(|(_, b)| n > b) {
            best = Some((i, n));
        }
    }
    best.map(|(i, _)| i)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_stack_merges_up_to_its_size_and_keeps_the_rest() {
        assert_eq!(merge(30, 50, 60), (20, 60));
        assert_eq!(merge(5, 10, 60), (0, 15));
        assert_eq!(merge(5, 60, 60), (5, 60));
        assert_eq!(merge(5, 70, 60), (5, 70), "an overfull stack takes nothing");
    }

    #[test]
    fn a_magazine_loads_to_capacity_then_refuses() {
        let mut rounds = vec![];
        assert!(load_one(&mut rounds, 2, "ammo_556"));
        assert!(load_one(&mut rounds, 2, "ammo_556_ap"));
        assert!(!load_one(&mut rounds, 2, "ammo_556"));
        assert_eq!(rounds, vec!["ammo_556", "ammo_556_ap"]);
    }

    #[test]
    fn the_last_round_loaded_comes_out_first() {
        let mut rounds = vec!["a".to_string(), "b".to_string()];
        assert_eq!(unload_one(&mut rounds).as_deref(), Some("b"));
        assert_eq!(unload_one(&mut rounds).as_deref(), Some("a"));
        assert_eq!(unload_one(&mut rounds), None);
    }

    #[test]
    fn a_reload_picks_the_fullest_magazine_first_of_equals() {
        assert_eq!(fullest(&[3, 30, 12, 30]), Some(1));
        assert_eq!(fullest(&[0, 0]), None);
        assert_eq!(fullest(&[]), None);
    }
}
