//! Rounds in the air for GDScript: steps them all, casts the rays, and only reports the ones
//! that touched something, so a hundred misses cost the script nothing.

use godot::classes::{PhysicsDirectSpaceState3D, PhysicsRayQueryParameters3D};
use godot::prelude::*;
use std::collections::BTreeMap;
use weapons_core::ballistics::{self, Past, Round, Stance, V3};

fn v3(v: Vector3) -> V3 {
    [f64::from(v.x), f64::from(v.y), f64::from(v.z)]
}

fn vector(v: V3) -> Vector3 {
    Vector3::new(v[0] as f32, v[1] as f32, v[2] as f32)
}

/// GDScript: `setup(...)`, `record(...)` everyone each tick, `launch(...)` a round, then
/// `step(...)`. An event is `{id, kind, from, to, seconds, share}` and:
/// - `touch`: `hit` (as `intersect_ray` answers, or empty) with its `share` of the way, and
///   `bodies`, whoever is near: `{body, shift, entry}` (`entry` -1 when the round misses the
///   capsule). The round flies on unless `end` or `carry_on` is called.
/// - `near`: it passed `body` at `point`, `distance` from their middle.
/// - `gone`: out of range; it is already forgotten.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct Ballistics {
    gravity: f64,
    max_metres: f64,
    max_seconds: f64,
    radius: f64,
    head_reach: f64,
    miss_reach: f64,
    now: f64,
    past: Past,
    rounds: BTreeMap<i64, Round>,
    base: Base<RefCounted>,
}

#[godot_api]
impl Ballistics {
    /// `radius`: how thick people are. `head_reach`: how near a path is worth checking for a
    /// head outside the capsule. `miss_reach`: how near counts as a near miss.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn setup(
        &mut self,
        gravity: f64,
        max_metres: f64,
        max_seconds: f64,
        radius: f64,
        head_reach: f64,
        miss_reach: f64,
        keep_seconds: f64,
    ) {
        self.gravity = gravity;
        self.max_metres = max_metres;
        self.max_seconds = max_seconds;
        self.radius = radius;
        self.head_reach = head_reach;
        self.miss_reach = miss_reach;
        self.past = Past::new(keep_seconds);
    }

    /// Where everyone who can be hit stands at `now` (seconds).
    #[func]
    fn record(
        &mut self,
        now: f64,
        ids: PackedInt64Array,
        feet: PackedVector3Array,
        heights: PackedFloat32Array,
    ) {
        self.now = now;
        let people: Vec<(i64, Stance)> = ids
            .as_slice()
            .iter()
            .zip(feet.as_slice())
            .zip(heights.as_slice())
            .map(|((id, feet), height)| {
                let stance = Stance {
                    feet: v3(*feet),
                    height: f64::from(*height),
                };
                (*id, stance)
            })
            .collect();
        self.past.record(now, &people);
    }

    #[func]
    fn launch(
        &mut self,
        id: i64,
        shooter: i64,
        from: Vector3,
        velocity: Vector3,
        drag: f64,
        lag: f64,
    ) {
        let round = Round {
            shooter,
            pos: v3(from),
            vel: v3(velocity),
            drag,
            lag,
            age: 0.0,
            flown: 0.0,
            passed: Vec::new(),
        };
        self.rounds.insert(id, round);
    }

    #[func]
    fn end(&mut self, id: i64) {
        self.rounds.remove(&id);
    }

    /// The round comes out of what it hit at `from` and keeps its speed.
    #[func]
    fn carry_on(&mut self, id: i64, from: Vector3) {
        if let Some(round) = self.rounds.get_mut(&id) {
            round.pos = v3(from);
        }
    }

    #[func]
    fn count(&self) -> i64 {
        self.rounds.len() as i64
    }

    /// The round's velocity now, or zero when it is gone.
    #[func]
    fn velocity_of(&self, id: i64) -> Vector3 {
        self.rounds
            .get(&id)
            .map_or(Vector3::ZERO, |round| vector(round.vel))
    }

    /// Moves every round `dt` on. `query` is reused: its mask and exclusions are the caller's.
    #[func]
    fn step(
        &mut self,
        dt: f64,
        space: Gd<PhysicsDirectSpaceState3D>,
        query: Gd<PhysicsRayQueryParameters3D>,
    ) -> Array<VarDictionary> {
        let mut out = Array::new();
        let ids: Vec<i64> = self.rounds.keys().copied().collect();
        for id in ids {
            self.fly(id, dt, &space, &query, &mut out);
        }
        out
    }

    /// The same for one round: its first stretch, or what is `left` of a tick after a wall.
    #[func]
    fn step_one(
        &mut self,
        id: i64,
        dt: f64,
        space: Gd<PhysicsDirectSpaceState3D>,
        query: Gd<PhysicsRayQueryParameters3D>,
    ) -> Array<VarDictionary> {
        let mut out = Array::new();
        self.fly(id, dt, &space, &query, &mut out);
        out
    }

    /// `[position, velocity]` after `dt`, for drawing a round where the server has it.
    #[func]
    fn advance(
        from: Vector3,
        velocity: Vector3,
        drag: f64,
        gravity: f64,
        dt: f64,
    ) -> PackedVector3Array {
        let (pos, vel) = ballistics::advance(v3(from), v3(velocity), drag, gravity, dt);
        PackedVector3Array::from([vector(pos), vector(vel)])
    }

    #[func]
    fn elevation(speed: f64, drag: f64, gravity: f64, zero: f64) -> f64 {
        ballistics::elevation(speed, drag, gravity, zero)
    }

    #[func]
    fn time_to(speed: f64, drag: f64, gravity: f64, distance: f64) -> f64 {
        ballistics::time_to(speed, drag, gravity, distance)
    }
}

impl Ballistics {
    fn fly(
        &mut self,
        id: i64,
        dt: f64,
        space: &Gd<PhysicsDirectSpaceState3D>,
        query: &Gd<PhysicsRayQueryParameters3D>,
        out: &mut Array<VarDictionary>,
    ) {
        let Some(round) = self.rounds.get_mut(&id) else {
            return;
        };
        let from = round.pos;
        let (to, vel) = ballistics::advance(from, round.vel, round.drag, self.gravity, dt);
        (round.pos, round.vel) = (to, vel);
        round.age += dt;
        round.flown += ballistics::length([to[0] - from[0], to[1] - from[1], to[2] - from[2]]);
        let spent = round.age > self.max_seconds || round.flown > self.max_metres;

        let (mut space, mut query) = (space.clone(), query.clone());
        query.set_from(vector(from));
        query.set_to(vector(to));
        let hit = space.intersect_ray(&query);
        let struck = hit
            .get("position")
            .and_then(|at| at.try_to::<Vector3>().ok())
            .map(|at| {
                let whole = vector(to).distance_to(vector(from)).max(1e-6);
                f64::from(at.distance_to(vector(from)) / whole)
            });
        let reach = self.head_reach.max(self.miss_reach);
        // Only as far as it got: a round into the wall in front of someone came that close.
        let share = struck.unwrap_or(1.0);
        let end = ballistics::lerp(from, to, share);
        let met = ballistics::near(&self.past, round, self.radius, from, end, self.now, reach);
        for miss in &met {
            // Still coming closer: it is told once it is as close as it gets.
            let closing = miss.at >= 1.0 && struck.is_none() && !spent;
            if miss.distance <= self.miss_reach && !closing && !round.passed.contains(&miss.id) {
                round.passed.push(miss.id);
                let mut event = event_of(id, "near", from, to);
                event.set("body", miss.id);
                event.set("point", vector(ballistics::lerp(from, end, miss.at)));
                event.set("distance", miss.distance);
                out.push(&event);
            }
        }
        let bodies: Array<VarDictionary> = met
            .iter()
            .filter(|n| n.entry.is_some() || n.distance <= self.head_reach)
            .map(|n| {
                let mut body = VarDictionary::new();
                body.set("body", n.id);
                body.set("shift", vector(n.shift));
                body.set("entry", n.entry.map_or(-1.0, |entry| entry * share));
                body
            })
            .collect();
        if struck.is_some() || !bodies.is_empty() {
            let mut event = event_of(id, "touch", from, to);
            event.set("hit", &hit);
            event.set("share", share);
            event.set("bodies", &bodies);
            event.set("seconds", dt);
            event.set("spent", spent);
            out.push(&event);
        } else if spent {
            out.push(&event_of(id, "gone", from, to));
            self.rounds.remove(&id);
        }
    }
}

fn event_of(id: i64, kind: &str, from: V3, to: V3) -> VarDictionary {
    let mut event = VarDictionary::new();
    event.set("id", id);
    event.set("kind", kind);
    event.set("from", vector(from));
    event.set("to", vector(to));
    event
}
