//! How a round flies and whom it meets: speed, drag and drop, the angle that zeroes a gun,
//! and where people were a moment ago, so a shot is judged by what its shooter saw.
//! Units are metres, seconds and metres per second; y is up.

use std::collections::{BTreeMap, BTreeSet, VecDeque};

pub type V3 = [f64; 3];

fn add(a: V3, b: V3) -> V3 {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}
fn sub(a: V3, b: V3) -> V3 {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
fn scale(a: V3, s: f64) -> V3 {
    [a[0] * s, a[1] * s, a[2] * s]
}
fn dot(a: V3, b: V3) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
pub fn length(a: V3) -> f64 {
    dot(a, a).sqrt()
}
pub fn lerp(a: V3, b: V3, t: f64) -> V3 {
    add(a, scale(sub(b, a), t))
}

/// A round `dt` later. `drag` is the share of its speed it loses per metre flown. The
/// midpoint step keeps the flight the same whether a client or the server works it out.
pub fn advance(pos: V3, vel: V3, drag: f64, gravity: f64, dt: f64) -> (V3, V3) {
    let pull = |v: V3| add(scale(v, -drag * length(v)), [0.0, -gravity, 0.0]);
    let mid = add(vel, scale(pull(vel), dt / 2.0));
    (add(pos, scale(mid, dt)), add(vel, scale(pull(mid), dt)))
}

const SIM_STEP: f64 = 1.0 / 240.0;
const LONGEST_SECONDS: f64 = 10.0;

/// Height and time of a round fired `angle` over level when it is `distance` away, or `None`
/// when it never gets there.
fn arrival(speed: f64, drag: f64, gravity: f64, angle: f64, distance: f64) -> Option<(f64, f64)> {
    let (mut pos, mut vel) = ([0.0; 3], [angle.cos() * speed, angle.sin() * speed, 0.0]);
    let mut time = 0.0;
    while time < LONGEST_SECONDS {
        let (next, slower) = advance(pos, vel, drag, gravity, SIM_STEP);
        if next[0] >= distance {
            let share = (distance - pos[0]) / (next[0] - pos[0]).max(1e-9);
            return Some((lerp(pos, next, share)[1], time + SIM_STEP * share));
        }
        (pos, vel) = (next, slower);
        time += SIM_STEP;
    }
    None
}

/// How far over the line of sight to fire, in radians, so the round crosses it at `zero`.
pub fn elevation(speed: f64, drag: f64, gravity: f64, zero: f64) -> f64 {
    if speed <= 0.0 || zero <= 0.0 {
        return 0.0;
    }
    let mut angle = 0.0;
    for _ in 0..8 {
        match arrival(speed, drag, gravity, angle, zero) {
            Some((height, _)) => angle -= height / zero,
            None => return 0.0,
        }
    }
    angle
}

/// Seconds a round takes to go `distance`.
pub fn time_to(speed: f64, drag: f64, gravity: f64, distance: f64) -> f64 {
    if speed <= 0.0 || distance <= 0.0 {
        return 0.0;
    }
    arrival(speed, drag, gravity, 0.0, distance).map_or(LONGEST_SECONDS, |(_, time)| time)
}

/// Someone standing: an upright capsule from their feet.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Stance {
    pub feet: V3,
    pub height: f64,
}

/// Closest the segments `a`-`b` and `c`-`d` come to each other, and how far along the first
/// that is (0 to 1).
fn closest(a: V3, b: V3, c: V3, d: V3) -> (f64, f64) {
    let (u, v, w) = (sub(b, a), sub(d, c), sub(a, c));
    let (uu, uv, vv, uw, vw) = (dot(u, u), dot(u, v), dot(v, v), dot(u, w), dot(v, w));
    let det = uu * vv - uv * uv;
    let mut s = if det > 1e-9 {
        ((uv * vw - vv * uw) / det).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let t = if vv > 1e-9 {
        ((uv * s + vw) / vv).clamp(0.0, 1.0)
    } else {
        0.0
    };
    if uu > 1e-9 {
        s = ((uv * t - uw) / uu).clamp(0.0, 1.0);
    }
    (length(sub(lerp(a, b, s), lerp(c, d, t))), s)
}

impl Stance {
    fn axis(&self, radius: f64) -> (V3, V3) {
        let top = (self.height - radius).max(radius);
        (
            add(self.feet, [0.0, radius, 0.0]),
            add(self.feet, [0.0, top, 0.0]),
        )
    }

    /// How near the middle of the body the path comes, and how far along it (0 to 1).
    pub fn passed(&self, radius: f64, from: V3, to: V3) -> (f64, f64) {
        let (low, high) = self.axis(radius);
        closest(from, to, low, high)
    }

    /// Where the path first enters the body, as a share of the way.
    pub fn entry(&self, radius: f64, from: V3, to: V3) -> Option<f64> {
        let (near, at) = self.passed(radius, from, to);
        if near > radius {
            return None;
        }
        // Outside at the start and inside at the closest point: the surface is in between.
        let inside = |share: f64| {
            let point = lerp(from, to, share);
            self.passed(radius, point, point).0 <= radius
        };
        if inside(0.0) {
            return Some(0.0);
        }
        let (mut out, mut into) = (0.0, at);
        for _ in 0..40 {
            let mid = (out + into) / 2.0;
            if inside(mid) {
                into = mid;
            } else {
                out = mid;
            }
        }
        Some(into)
    }
}

/// Where people were over the last moments.
#[derive(Debug, Default)]
pub struct Past {
    keep: f64,
    seen: BTreeMap<i64, VecDeque<(f64, Stance)>>,
}

impl Past {
    pub fn new(keep: f64) -> Self {
        Self {
            keep,
            seen: BTreeMap::new(),
        }
    }

    /// Everyone there is at `now`; whoever is missing is forgotten.
    pub fn record(&mut self, now: f64, people: &[(i64, Stance)]) {
        let there: BTreeSet<i64> = people.iter().map(|(id, _)| *id).collect();
        self.seen.retain(|id, _| there.contains(id));
        for &(id, stance) in people {
            let past = self.seen.entry(id).or_default();
            if past.back().is_some_and(|(at, _)| *at >= now) {
                past.pop_back();
            }
            past.push_back((now, stance));
            // One older than needed stays, to blend from.
            while past.len() > 2 && past[1].0 < now - self.keep {
                past.pop_front();
            }
        }
    }

    pub fn now(&self, id: i64) -> Option<Stance> {
        self.seen.get(&id)?.back().map(|(_, stance)| *stance)
    }

    /// Where `id` was at `time`: between the two records around it, the oldest one for
    /// anything before it.
    pub fn at(&self, id: i64, time: f64) -> Option<Stance> {
        Self::then(self.seen.get(&id)?, time)
    }

    fn then(past: &VecDeque<(f64, Stance)>, time: f64) -> Option<Stance> {
        let after = past.iter().position(|(at, _)| *at >= time);
        match after {
            None => past.back().map(|(_, stance)| *stance),
            Some(0) => past.front().map(|(_, stance)| *stance),
            Some(i) => {
                let ((t0, a), (t1, b)) = (past[i - 1], past[i]);
                let share = (time - t0) / (t1 - t0).max(1e-9);
                Some(Stance {
                    feet: lerp(a.feet, b.feet, share),
                    height: a.height + (b.height - a.height) * share,
                })
            }
        }
    }

    pub fn ids(&self) -> impl Iterator<Item = i64> + '_ {
        self.seen.keys().copied()
    }
}

/// One round in the air.
#[derive(Debug, Clone)]
pub struct Round {
    pub shooter: i64,
    pub pos: V3,
    pub vel: V3,
    pub drag: f64,
    /// How far behind the server its shooter saw everyone, seconds.
    pub lag: f64,
    pub age: f64,
    pub flown: f64,
    /// Whom it has already passed close to.
    pub passed: Vec<i64>,
}

/// Someone near a round's path.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Near {
    pub id: i64,
    /// From where they were for the shooter to where they are now.
    pub shift: V3,
    /// How near the middle of the body it came, and where along the path.
    pub distance: f64,
    pub at: f64,
    /// Where it enters the body, if it does.
    pub entry: Option<f64>,
}

/// Further than anyone gets while a shot looks back in time, metres.
const MOVED: f64 = 8.0;

/// Everyone within `reach` of the path `from`-`to` as the shooter saw them, first met first.
pub fn near(
    past: &Past,
    round: &Round,
    radius: f64,
    from: V3,
    to: V3,
    now: f64,
    reach: f64,
) -> Vec<Near> {
    let wide = reach + MOVED;
    let least = [from[0].min(to[0]) - wide, from[2].min(to[2]) - wide];
    let most = [from[0].max(to[0]) + wide, from[2].max(to[2]) + wide];
    let mut out: Vec<Near> = past
        .seen
        .iter()
        .filter_map(|(&id, seen)| {
            let here = seen.back()?.1;
            // Most people are nowhere near most rounds: settled without looking back in time.
            if here.feet[0] < least[0]
                || here.feet[0] > most[0]
                || here.feet[2] < least[1]
                || here.feet[2] > most[1]
                || id == round.shooter
            {
                return None;
            }
            let then = Past::then(seen, now - round.lag)?;
            let (distance, at) = then.passed(radius, from, to);
            (distance <= reach).then(|| Near {
                id,
                shift: sub(here.feet, then.feet),
                distance,
                at,
                entry: then.entry(radius, from, to),
            })
        })
        .collect();
    out.sort_by(|a, b| {
        let first = |n: &Near| n.entry.unwrap_or(n.at);
        first(a).total_cmp(&first(b))
    });
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const G: f64 = 9.81;
    const TICK: f64 = 1.0 / 60.0;

    fn man(x: f64) -> Stance {
        Stance {
            feet: [x, 0.0, 0.0],
            height: 1.8,
        }
    }

    fn shot(lag: f64) -> Round {
        Round {
            shooter: 1,
            pos: [0.0; 3],
            vel: [0.0; 3],
            drag: 0.0,
            lag,
            age: 0.0,
            flown: 0.0,
            passed: Vec::new(),
        }
    }

    #[test]
    fn without_drag_drop_and_time_are_the_textbook_ones() {
        let time = time_to(900.0, 0.0, G, 300.0);
        assert!((time - 300.0 / 900.0).abs() < 1e-4, "{time}");
        let (height, _) = arrival(900.0, 0.0, G, 0.0, 300.0).unwrap();
        assert!((height + 0.5 * G * time * time).abs() < 1e-3, "{height}");
    }

    #[test]
    fn drag_slows_a_round_by_its_share_per_metre() {
        let (mut pos, mut vel) = ([0.0; 3], [800.0, 0.0, 0.0]);
        while pos[0] < 500.0 {
            (pos, vel) = advance(pos, vel, 0.001, 0.0, TICK);
        }
        let expected = 800.0 * (-0.001 * pos[0]).exp();
        assert!((vel[0] - expected).abs() < 1.0, "{} {expected}", vel[0]);
    }

    #[test]
    fn a_zeroed_gun_hits_level_at_its_zero_and_low_past_it() {
        let angle = elevation(800.0, 0.001, G, 200.0);
        assert!(arrival(800.0, 0.001, G, angle, 200.0).unwrap().0.abs() < 1e-3);
        assert!(arrival(800.0, 0.001, G, angle, 100.0).unwrap().0 > 0.05);
        assert!(arrival(800.0, 0.001, G, angle, 300.0).unwrap().0 < -0.1);
    }

    #[test]
    fn no_step_is_long_enough_to_jump_over_a_man() {
        for offset in 0..200 {
            let start = -8.0 - f64::from(offset) * 0.1;
            let (mut pos, mut vel) = ([start, 1.0, 0.0], [1200.0, 0.0, 0.0]);
            let mut struck = false;
            for _ in 0..5 {
                let (next, slower) = advance(pos, vel, 0.0, G, TICK);
                struck |= man(0.0).entry(0.35, pos, next).is_some();
                (pos, vel) = (next, slower);
            }
            assert!(struck, "from {start}");
        }
    }

    #[test]
    fn a_path_enters_a_body_at_its_skin() {
        let share = man(5.0)
            .entry(0.35, [0.0, 1.0, 0.0], [10.0, 1.0, 0.0])
            .unwrap();
        assert!((share - 0.465).abs() < 1e-6, "{share}");
        assert!(
            man(5.0)
                .entry(0.35, [0.0, 1.0, 0.4], [10.0, 1.0, 0.4])
                .is_none()
        );
        assert!(
            man(5.0)
                .entry(0.35, [0.0, 1.9, 0.0], [10.0, 1.9, 0.0])
                .is_none()
        );
        assert_eq!(
            man(0.0).entry(0.35, [0.0, 1.0, 0.0], [9.0, 1.0, 0.0]),
            Some(0.0)
        );
    }

    #[test]
    fn a_shot_meets_a_runner_where_the_shooter_saw_them() {
        let mut past = Past::new(0.3);
        for tick in 0..=30 {
            let now = f64::from(tick) * TICK;
            past.record(now, &[(1, man(-50.0)), (2, man(now * 6.0))]);
        }
        let now = 30.0 * TICK;
        let seen = now - 0.1;
        let line = |x: f64| ([x, 1.0, -5.0], [x, 1.0, 5.0]);
        let (from, to) = line(seen * 6.0);
        let met = near(&past, &shot(0.1), 0.35, from, to, now, 2.0);
        assert_eq!(met.len(), 1);
        assert!(met[0].distance < 1e-6 && met[0].entry.is_some());
        assert!((met[0].shift[0] - 0.6).abs() < 1e-6);
        assert!(
            near(&past, &shot(0.0), 0.35, from, to, now, 2.0)[0]
                .entry
                .is_none()
        );
    }

    #[test]
    fn the_past_goes_back_no_further_than_kept_and_forgets_who_left() {
        let mut past = Past::new(0.2);
        for tick in 0..=60 {
            past.record(f64::from(tick) * TICK, &[(7, man(f64::from(tick)))]);
        }
        let oldest = past.at(7, 0.0).unwrap().feet[0];
        assert!((46.0..=48.0).contains(&oldest), "{oldest}");
        past.record(2.0, &[]);
        assert!(past.now(7).is_none());
    }

    #[test]
    fn whoever_is_met_first_comes_first_and_never_the_shooter() {
        let mut past = Past::new(0.2);
        past.record(0.0, &[(1, man(0.5)), (3, man(9.0)), (2, man(4.0))]);
        let met = near(
            &past,
            &shot(0.0),
            0.35,
            [0.0, 1.0, 0.0],
            [15.0, 1.0, 0.0],
            0.0,
            2.0,
        );
        assert_eq!(met.iter().map(|n| n.id).collect::<Vec<_>>(), [2, 3]);
    }
}
