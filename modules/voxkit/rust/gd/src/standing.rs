//! A model's weights and what they rest on (`voxkit_core::support`), worked out on a thread.

use godot::prelude::*;
use std::collections::BTreeSet;
use std::sync::RwLock;
use std::thread::{self, JoinHandle};
use voxkit_core::support::{MAX_CELL, Material, Outcome, Piece, Rules, Structure};
use voxkit_core::{Grid, falls};

use crate::encode_all;

/// Rounds after which a sum is given up on and nothing falls: four times what the worst
/// building needed (docs/decisions/0036).
const MOST_PASSES: u32 = 400;

static RULES: RwLock<Option<Rules>> = RwLock::new(None);

/// Four numbers a material: density, then what stands on it, hangs from it and leans on it.
pub fn set_materials(values: &[i32]) {
    let positive = |v: i32| u32::try_from(v).unwrap_or(0);
    let materials: Vec<Material> = values
        .chunks_exact(4)
        .map(|m| Material {
            density: positive(m[0]),
            compress: positive(m[1]),
            hang: positive(m[2]),
            shear: positive(m[3]),
        })
        .collect();
    if let Ok(mut rules) = RULES.write() {
        *rules = (!materials.is_empty()).then_some(Rules {
            cell: MAX_CELL,
            materials,
            passes: MOST_PASSES,
        });
    }
}

#[derive(Default)]
pub struct Standing {
    state: State,
}

#[derive(Default)]
enum State {
    #[default]
    Unread,
    Here(Box<Structure>),
    Away(JoinHandle<(Box<Structure>, Outcome)>),
}

impl Standing {
    pub fn start(&mut self, grid: &mut Grid, strength: i64, warn: i64) -> bool {
        let Some(rules) = RULES.read().ok().and_then(|r| r.clone()) else {
            return false;
        };
        let touched = grid.take_touched();
        let mut structure = match std::mem::take(&mut self.state) {
            State::Away(job) => {
                // Not read yet: the next start has to.
                if let Some((lo, hi)) = touched {
                    grid.touch(lo, hi);
                }
                self.state = State::Away(job);
                return false;
            }
            State::Here(mut s) => {
                if let Some((lo, hi)) = touched {
                    s.update(grid, lo, hi);
                }
                s
            }
            State::Unread => Box::new(Structure::build(grid, &rules)),
        };
        let percent = |v: i64| u32::try_from(v.clamp(0, 10_000)).unwrap_or(100);
        let (strength, warn) = (percent(strength), percent(warn));
        self.state = State::Away(thread::spawn(move || {
            let found = structure.solve(strength, warn);
            (structure, found)
        }));
        true
    }

    pub fn ready(&self) -> bool {
        matches!(&self.state, State::Away(job) if job.is_finished())
    }

    pub fn take(&mut self) -> Option<Outcome> {
        if !self.ready() {
            return None;
        }
        let State::Away(job) = std::mem::take(&mut self.state) else {
            return None;
        };
        match job.join() {
            Ok((structure, found)) => {
                self.state = State::Here(structure);
                Some(found)
            }
            Err(_) => {
                godot_error!("voxkit: working out what falls failed");
                Some(Outcome::default())
            }
        }
    }
}

impl Drop for Standing {
    /// The thread runs this library's code, so it must have ended before Godot unloads it.
    fn drop(&mut self) {
        if let State::Away(job) = std::mem::take(&mut self.state) {
            let _ = job.join();
        }
    }
}

/// Where each coarse cell of `piece` is seen from above, its middle, once.
fn footprint(grid: &Grid, piece: &Piece) -> PackedVector2Array {
    let half = MAX_CELL as f32 / 2.0;
    let low = grid.corner();
    let cells: BTreeSet<[u32; 2]> = piece.blocks.iter().map(|b| [b.at[0], b.at[2]]).collect();
    let middle = |v: u32, a: usize| low[a] + (v as f32 + half) * grid.voxel;
    cells
        .iter()
        .map(|c| Vector2::new(middle(c[0], 0), middle(c[1], 2)))
        .collect()
}

/// Where `piece` is, in the model's space.
fn bounds(grid: &Grid, piece: &Piece) -> Aabb {
    let low = grid.corner();
    let at = |p: [u32; 3]| {
        let [x, y, z] = [0, 1, 2].map(|a| low[a] + p[a] as f32 * grid.voxel);
        Vector3::new(x, y, z)
    };
    let lo = at(piece.lo);
    Aabb::new(lo, at(piece.hi) - lo)
}

pub fn boxes(grid: &Grid, found: &[Piece]) -> Array<Aabb> {
    found.iter().map(|p| bounds(grid, p)).collect()
}

/// Stronger than this across, it bends and does not crumble: steel and rafters.
const CRUMBLES: u32 = 100_000;

fn crumbles(material: u8) -> bool {
    let shear = |r: &Rules| r.materials.get(usize::from(material)).map(|m| m.shear);
    let rules = RULES.read().ok();
    rules
        .and_then(|r| r.as_ref().and_then(shear))
        .is_none_or(|s| s < CRUMBLES)
}

pub fn pieces(grid: &Grid, found: &[Piece]) -> Array<VarDictionary> {
    let mut torn = found.to_vec();
    falls::tear(grid, &mut torn, crumbles);
    let found = &torn[..];
    let low = grid.corner();
    let at = |p: [f32; 3]| Vector3::new(low[0] + p[0], low[1] + p[1], low[2] + p[2]);
    found
        .iter()
        .zip(falls::drops(grid, found))
        .map(|(p, drop)| {
            let mut out = VarDictionary::new();
            out.set("edits", &encode_all(&falls::cut(grid, p)));
            out.set("box", bounds(grid, p));
            out.set("centre", at(p.centre_mm.map(|v| v as f32 / 1000.0)));
            out.set("kilos", (p.grams / 1000) as f32);
            out.set("drop", drop as f32 * grid.voxel);
            out.set("footprint", &footprint(grid, p));
            out
        })
        .collect()
}
