//! Which part of a voxel building falls when its supports are gone.
//!
//! The model is worked out on coarse cells (4 x 4 x 4 voxels). Inside each, every connected bit
//! of one strength is a *node* with a mass; where two nodes touch, the contact carries so much
//! weight by its area, with separate limits for pushing down, hanging and sideways. All weight
//! is sent through those contacts to the ground as a maximum flow. What can't be delivered
//! marks what comes off: the smallest part whose every contact with the rest is loaded to its
//! limit.
//!
//! That part is the same whichever maximum flow is found, so a solve can start from the last
//! one's flow after a cut and still give, bit for bit, what a solve from scratch gives.
//! Integers only: the server decides, and tests and replays must agree on every machine.

use std::collections::VecDeque;

use crate::{EMPTY, Grid};

/// Coarse cell side in voxels, at most: a cell's voxels are the bits of one `u64`.
pub const MAX_CELL: usize = 4;

/// Limits above these are cut down to them, so no sum in here can overflow.
const MAX_DENSITY: u32 = 100_000;
const MAX_LIMIT: u32 = 1_000_000_000;
const MAX_PERCENT: u32 = 10_000;

/// What a material weighs and carries. The limits are kilograms per square metre of contact.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Material {
    /// Kilograms per cubic metre of voxels.
    pub density: u32,
    /// Weight standing on it.
    pub compress: u32,
    /// Weight hanging from it.
    pub hang: u32,
    /// Weight it hands on sideways: how far it reaches out over nothing.
    pub shear: u32,
}

#[derive(Debug, Clone)]
pub struct Rules {
    /// Coarse cell side in voxels, 1 to `MAX_CELL`.
    pub cell: usize,
    /// By a voxel's material index; an index past the end counts as the first.
    pub materials: Vec<Material>,
    /// Most passes over the building one solve makes, at least 1. A count and not a time, so
    /// every machine stops at the same place.
    pub passes: u32,
}

/// Up to 4 x 4 x 4 voxels of a piece: bit `(y * 4 + z) * 4 + x` is the voxel that far from `at`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Block {
    pub at: [u32; 3],
    pub mask: u64,
}

/// Voxels that come off together.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Piece {
    pub blocks: Vec<Block>,
    pub voxels: usize,
    pub grams: u64,
    /// Centre of mass in millimetres from the grid's low corner.
    pub centre_mm: [u64; 3],
    /// Bounds in voxels, `hi` exclusive.
    pub lo: [u32; 3],
    pub hi: [u32; 3],
}

impl Piece {
    /// Every voxel of the piece, block by block.
    pub fn cells(&self) -> impl Iterator<Item = [u32; 3]> + '_ {
        self.blocks.iter().flat_map(|b| {
            bits(b.mask).map(|i| {
                let p = local(i);
                [b.at[0] + p[0], b.at[1] + p[1], b.at[2] + p[2]]
            })
        })
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Outcome {
    /// What comes off, heaviest first.
    pub falls: Vec<Piece>,
    /// What still stands but would come off at the warning share of the strength, heaviest
    /// first: where to creak and drop dust.
    pub strained: Vec<Piece>,
    /// The solve ran out of passes: nothing is known to fall, and nothing is said to. The next
    /// solve goes on from here.
    pub unfinished: bool,
}

/// One connected bit of one strength inside a coarse cell.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Node {
    cell: u32,
    class: u8,
    mask: u64,
    /// Densities summed over the voxels: kilograms, times the voxels in a cubic metre.
    mass: u32,
    /// The same, times each voxel's place in the cell.
    moment: [u32; 3],
}

/// A building's weights and contacts. Owns all it needs, so it can be solved on another thread.
#[derive(Debug, Clone)]
pub struct Structure {
    side: usize,
    /// Voxels and coarse cells per axis.
    size: [usize; 3],
    cells: [usize; 3],
    voxel_um: u64,
    /// Materials of equal limits share a class, so a wall of brick under plaster is one node.
    classes: Vec<Material>,
    class_of: Vec<u8>,
    density: Vec<u32>,
    /// By cell, `first[c]..first[c + 1]` being cell `c`'s.
    nodes: Vec<Node>,
    first: Vec<u32>,
    /// The last solve's flow at the warning share, and where its nodes are in `nodes` now.
    flow: Flow,
    moved: Vec<u32>,
    /// The last solve's flow at full strength, if it ran out of passes on that one. Without it
    /// every later solve would start that sum over and stop at the same place.
    cut_short: Option<Flow>,
    most_passes: u32,
    passes: u32,
}

const GONE: u32 = u32::MAX;

const X0: u64 = 0x1111_1111_1111_1111;
const Z0: u64 = 0x000F_000F_000F_000F;
const Y0: u64 = 0xFFFF;
const FIRST_LAYER: [u64; 3] = [X0, Y0, Z0];
/// How far apart two voxels next to each other along x, y and z are in a mask.
const STRIDE: [usize; 3] = [1, 16, 4];

fn bits(mut mask: u64) -> impl Iterator<Item = u32> {
    std::iter::from_fn(move || {
        (mask != 0).then(|| {
            let i = mask.trailing_zeros();
            mask &= mask - 1;
            i
        })
    })
}

fn local(bit: u32) -> [u32; 3] {
    [bit & 3, bit >> 4, (bit >> 2) & 3]
}

/// The voxels one step up along `axis` from those in `mask`, still inside the cell.
fn step_up(mask: u64, axis: usize) -> u64 {
    (mask & !(FIRST_LAYER[axis] << (3 * STRIDE[axis]))) << STRIDE[axis]
}

fn step_down(mask: u64, axis: usize) -> u64 {
    (mask & !FIRST_LAYER[axis]) >> STRIDE[axis]
}

/// The part of `mask` connected face to face with its lowest voxel.
fn connected(mask: u64) -> u64 {
    let mut found = mask & mask.wrapping_neg();
    loop {
        let mut grown = found;
        for axis in 0..3 {
            // From `found`, not `grown`: two steps at once would join voxels across an edge.
            grown |= step_up(found, axis) | step_down(found, axis);
        }
        grown &= mask;
        if grown == found {
            return found;
        }
        found = grown;
    }
}

/// A voxel's side, kept between a millimetre and ten metres so no sum in here can overflow.
fn micrometres(voxel: f32) -> u64 {
    let um = (f64::from(voxel) * 1e6).round().clamp(1e3, 1e7) as u64;
    // A side that is not a number gets through the clamp and comes out as 0.
    um.max(1_000)
}

fn index(v: usize) -> u32 {
    u32::try_from(v).expect("a grid has fewer than 2^32 cells")
}

impl Structure {
    pub fn build(grid: &Grid, rules: &Rules) -> Structure {
        let side = rules.cell.clamp(1, MAX_CELL);
        let mut classes: Vec<Material> = Vec::new();
        let mut class_of = Vec::with_capacity(256);
        let mut density = Vec::with_capacity(256);
        let nothing = Material {
            density: 1,
            compress: 0,
            hang: 0,
            shear: 0,
        };
        for i in 0..256 {
            let given = rules.materials.get(i).or(rules.materials.first());
            let given = given.copied().unwrap_or(nothing);
            // Weightless voxels would never be missed by the flow and could float.
            density.push(given.density.clamp(1, MAX_DENSITY));
            let limits = Material {
                density: 0,
                compress: given.compress.min(MAX_LIMIT),
                hang: given.hang.min(MAX_LIMIT),
                shear: given.shear.min(MAX_LIMIT),
            };
            let class = classes.iter().position(|c| *c == limits);
            let class = class.unwrap_or_else(|| {
                classes.push(limits);
                classes.len() - 1
            });
            class_of.push(u8::try_from(class).expect("at most 256 classes"));
        }
        let size = [grid.nx, grid.ny, grid.nz];
        let mut s = Structure {
            side,
            size,
            cells: size.map(|n| n.div_ceil(side)),
            voxel_um: micrometres(grid.voxel),
            classes,
            class_of,
            density,
            nodes: Vec::new(),
            first: Vec::new(),
            flow: Flow::default(),
            moved: Vec::new(),
            cut_short: None,
            most_passes: rules.passes.max(1),
            passes: 0,
        };
        s.read_all(grid);
        s
    }

    fn read_all(&mut self, grid: &Grid) {
        self.size = [grid.nx, grid.ny, grid.nz];
        self.cells = self.size.map(|n| n.div_ceil(self.side));
        self.voxel_um = micrometres(grid.voxel);
        self.flow = Flow::default();
        self.cut_short = None;
        self.moved.clear();
        self.nodes.clear();
        self.first.clear();
        self.first.reserve(self.cell_count() + 1);
        for c in 0..self.cell_count() {
            self.first.push(index(self.nodes.len()));
            read_cell(
                &mut self.nodes,
                grid,
                &self.density,
                &self.class_of,
                self.side,
                self.cells,
                c,
            );
        }
        self.first.push(index(self.nodes.len()));
    }

    /// Reads the voxels `lo..hi` (`hi` exclusive, clipped) again after they changed. A grid of
    /// another size or voxel is read whole.
    pub fn update(&mut self, grid: &Grid, lo: [usize; 3], hi: [usize; 3]) {
        if self.size != [grid.nx, grid.ny, grid.nz] || self.voxel_um != micrometres(grid.voxel) {
            return self.read_all(grid);
        }
        let hi: [usize; 3] = std::array::from_fn(|a| hi[a].min(self.size[a]));
        if (0..3).any(|a| lo[a] >= hi[a]) {
            return;
        }
        let from = lo.map(|v| v / self.side);
        let to = hi.map(|v| v.div_ceil(self.side));
        let [nx, _, nz] = self.cells;
        let old = std::mem::take(&mut self.nodes);
        let old_first = std::mem::take(&mut self.first);
        let mut nodes: Vec<Node> = Vec::with_capacity(old.len());
        let mut first: Vec<u32> = Vec::with_capacity(old_first.len());
        let mut to_new = vec![GONE; old.len()];
        let mut done = 0;
        let mut keep =
            |cells: std::ops::Range<usize>, nodes: &mut Vec<Node>, first: &mut Vec<u32>| {
                let (a, b) = (
                    old_first[cells.start] as usize,
                    old_first[cells.end] as usize,
                );
                let base = nodes.len();
                first.extend(
                    old_first[cells]
                        .iter()
                        .map(|&f| index(f as usize - a + base)),
                );
                nodes.extend_from_slice(&old[a..b]);
                for (i, m) in to_new[a..b].iter_mut().enumerate() {
                    *m = index(base + i);
                }
            };
        for y in from[1]..to[1] {
            for z in from[2]..to[2] {
                let row = (y * nz + z) * nx;
                keep(done..row + from[0], &mut nodes, &mut first);
                for c in row + from[0]..row + to[0] {
                    first.push(index(nodes.len()));
                    read_cell(
                        &mut nodes,
                        grid,
                        &self.density,
                        &self.class_of,
                        self.side,
                        self.cells,
                        c,
                    );
                }
                done = row + to[0];
            }
        }
        keep(done..old_first.len() - 1, &mut nodes, &mut first);
        first.push(index(nodes.len()));
        for y in from[1]..to[1] {
            for z in from[2]..to[2] {
                let row = (y * nz + z) * nx;
                for c in row + from[0]..row + to[0] {
                    for i in old_first[c]..old_first[c + 1] {
                        let same = (first[c]..first[c + 1])
                            .find(|&j| nodes[j as usize] == old[i as usize]);
                        to_new[i as usize] = same.unwrap_or(GONE);
                    }
                }
            }
        }
        for m in &mut self.moved {
            if *m != GONE {
                *m = to_new[*m as usize];
            }
        }
        self.nodes = nodes;
        self.first = first;
    }

    /// What comes off with every limit at `strength` percent, and what would at `warn` percent
    /// of that. How many passes it takes depends on the solves before it, the answer does not.
    pub fn solve(&mut self, strength: u32, warn: u32) -> Outcome {
        let strength = u64::from(strength.min(MAX_PERCENT));
        let warn = u64::from(warn.min(100));
        // The weaker sum first: it is nearly always all delivered, and then the full one is too.
        let mut flow = Flow::new(self, strength * warn);
        flow.carry(&self.flow, &self.moved);
        let mut left = self.most_passes;
        let weak = flow.run(&mut left);
        let mut out = Outcome {
            unfinished: weak.is_none(),
            ..Outcome::default()
        };
        let cut_short = self.cut_short.take();
        if let Some(weak) = weak.filter(|w| w.contains(&true)) {
            let mut full = Flow::new(self, strength * 100);
            match &cut_short {
                Some(old) => full.carry(old, &self.moved),
                None => {
                    let same: Vec<u32> = (0..index(self.nodes.len())).collect();
                    full.carry(&flow, &same);
                }
            }
            if let Some(falls) = full.run(&mut left) {
                let strained: Vec<bool> = (0..weak.len()).map(|i| weak[i] && !falls[i]).collect();
                out.falls = self.pieces(&full, &falls);
                out.strained = self.pieces(&full, &strained);
            } else {
                out.unfinished = true;
                self.cut_short = Some(full);
            }
        }
        self.passes = self.most_passes - left;
        self.moved = (0..index(self.nodes.len())).collect();
        self.flow = flow;
        out
    }

    /// Passes the last solve made, for logs and for choosing `Rules::passes`.
    pub fn passes(&self) -> u32 {
        self.passes
    }

    fn cell_count(&self) -> usize {
        self.cells[0] * self.cells[1] * self.cells[2]
    }

    /// The chosen nodes in connected pieces, heaviest first.
    fn pieces(&self, flow: &Flow, chosen: &[bool]) -> Vec<Piece> {
        let mut left = chosen.to_vec();
        let mut out = Vec::new();
        for i in 0..left.len() {
            if !left[i] {
                continue;
            }
            left[i] = false;
            let mut members = vec![index(i)];
            let mut at = 0;
            while at < members.len() {
                for h in flow.links(members[at] as usize) {
                    let n = flow.to[h];
                    if std::mem::take(&mut left[n as usize]) {
                        members.push(n);
                    }
                }
                at += 1;
            }
            members.sort_unstable();
            out.push(self.piece(&members));
        }
        // Stable, so equal weights stay in cell order.
        out.sort_by_key(|p| std::cmp::Reverse(p.grams));
        out
    }

    fn piece(&self, members: &[u32]) -> Piece {
        let mut blocks: Vec<Block> = Vec::new();
        let mut mass = 0u64;
        let mut moment = [0u64; 3];
        let (mut lo, mut hi) = ([u32::MAX; 3], [0u32; 3]);
        for &m in members {
            let node = &self.nodes[m as usize];
            let at = self.corner(node.cell as usize);
            match blocks.last_mut() {
                Some(b) if b.at == at => b.mask |= node.mask,
                _ => blocks.push(Block {
                    at,
                    mask: node.mask,
                }),
            }
            mass += u64::from(node.mass);
            for a in 0..3 {
                moment[a] += u64::from(node.mass) * u64::from(at[a]) + u64::from(node.moment[a]);
                for layer in 0..4 {
                    if node.mask & (FIRST_LAYER[a] << (layer * STRIDE[a])) != 0 {
                        let v = at[a] + index(layer);
                        lo[a] = lo[a].min(v);
                        hi[a] = hi[a].max(v + 1);
                    }
                }
            }
        }
        let um = u128::from(self.voxel_um);
        let narrow = |v: u128| u64::try_from(v).unwrap_or(u64::MAX);
        let mass = u128::from(mass);
        Piece {
            voxels: blocks.iter().map(|b| b.mask.count_ones() as usize).sum(),
            blocks,
            grams: narrow(mass * um * um * um / 1_000_000_000_000_000),
            // Half a voxel on: a voxel's weight sits in its middle.
            centre_mm: moment.map(|m| narrow((2 * u128::from(m) + mass) * um / (2000 * mass))),
            lo,
            hi,
        }
    }

    /// The lowest voxel of coarse cell `c`.
    fn corner(&self, c: usize) -> [u32; 3] {
        let [nx, _, nz] = self.cells;
        [c % nx, c / nx / nz, c / nx % nz].map(|v| index(v * self.side))
    }
}

/// Adds coarse cell `c`'s nodes to `nodes`.
fn read_cell(
    nodes: &mut Vec<Node>,
    grid: &Grid,
    density: &[u32],
    class_of: &[u8],
    side: usize,
    cells: [usize; 3],
    c: usize,
) {
    let [nx, _, nz] = cells;
    let (x0, y0, z0) = (c % nx * side, c / nx / nz * side, c / nx % nz * side);
    let x1 = (x0 + side).min(grid.nx);
    let mut weights = [0u32; 64];
    // Mostly one or two strengths a cell, so a short list beats a table.
    let mut masks: Vec<(u8, u64)> = Vec::new();
    for y in y0..(y0 + side).min(grid.ny) {
        for z in z0..(z0 + side).min(grid.nz) {
            let row = grid.index(x0, y, z);
            let colours = &grid.cells[row..row + x1 - x0];
            for (x, &colour) in colours.iter().enumerate() {
                if colour == EMPTY {
                    continue;
                }
                let material = usize::from(grid.materials[row + x]);
                let bit = ((y - y0) * 4 + z - z0) * 4 + x;
                weights[bit] = density[material];
                let class = class_of[material];
                match masks.iter_mut().find(|m| m.0 == class) {
                    Some(m) => m.1 |= 1 << bit,
                    None => masks.push((class, 1 << bit)),
                }
            }
        }
    }
    for (class, mut rest) in masks {
        while rest != 0 {
            let mask = connected(rest);
            rest &= !mask;
            let mut node = Node {
                cell: index(c),
                class,
                mask,
                mass: 0,
                moment: [0; 3],
            };
            for bit in bits(mask) {
                let w = weights[bit as usize];
                node.mass += w;
                for (m, p) in node.moment.iter_mut().zip(local(bit)) {
                    *m += w * p;
                }
            }
            nodes.push(node);
        }
    }
}

/// Weight on its way to the ground through the contacts between nodes.
#[derive(Debug, Clone, Default)]
struct Flow {
    /// By node, `start[n]..start[n + 1]` being its links; each contact is a link both ways.
    start: Vec<u32>,
    to: Vec<u32>,
    back: Vec<u32>,
    limit: Vec<i64>,
    /// What a link can still take: its limit less the flow, plus what flows back.
    room: Vec<i64>,
    ground_limit: Vec<i64>,
    ground_room: Vec<i64>,
    /// Weight at each node that has not been handed on.
    waiting: Vec<i64>,
}

/// Which way a contact lets weight go.
const DOWN: usize = 0;
const UP: usize = 1;
const ACROSS: usize = 2;

impl Flow {
    /// The contacts of `s` with nothing flowing yet, at `share` ten-thousandths of the limits.
    fn new(s: &Structure, share: u64) -> Flow {
        let n = s.classes.len();
        let per_face = |limit: u32| {
            let units = u128::from(limit) * 1_000_000 * u128::from(share);
            i64::try_from(units / (u128::from(s.voxel_um) * 10_000)).unwrap_or(i64::MAX / 4096)
        };
        // Weight going from one class to another, for one voxel face of contact.
        let mut carry = vec![[0i64; 3]; n * n];
        for (i, a) in s.classes.iter().enumerate() {
            for (j, b) in s.classes.iter().enumerate() {
                carry[i * n + j] = [
                    per_face(a.compress.min(b.compress)),
                    per_face(a.hang.min(b.hang)),
                    // What reaches out breaks by its own strength; what it rests in is pressed
                    // on, so a slab on a brick wall holds by the slab.
                    per_face(a.shear.min(b.compress)),
                ];
            }
        }
        let mut pairs: Vec<(u32, u32, i64, i64)> = Vec::with_capacity(s.nodes.len() * 4);
        let [nx, ny, nz] = s.cells;
        let far = s.side - 1;
        let mut join = |a: u32, b: u32, counts: [u32; 3], swapped: u32| {
            // `counts`: faces across, faces where b is on top of a; `swapped`: a on top of b.
            let (na, nb) = (&s.nodes[a as usize], &s.nodes[b as usize]);
            let (i, j) = (usize::from(na.class), usize::from(nb.class));
            let (ab, ba) = (&carry[i * n + j], &carry[j * n + i]);
            let across = i64::from(counts[0] + counts[2]);
            let (up, down) = (i64::from(counts[1]), i64::from(swapped));
            pairs.push((
                a,
                b,
                across * ab[ACROSS] + up * ab[UP] + down * ab[DOWN],
                across * ba[ACROSS] + up * ba[DOWN] + down * ba[UP],
            ));
        };
        for (i, node) in s.nodes.iter().enumerate() {
            let c = node.cell as usize;
            let a = index(i);
            for b in a + 1..s.first[c + 1] {
                let other = s.nodes[b as usize].mask;
                let up: [u32; 3] =
                    std::array::from_fn(|ax| (step_up(node.mask, ax) & other).count_ones());
                let down: [u32; 3] =
                    std::array::from_fn(|ax| (step_down(node.mask, ax) & other).count_ones());
                if up != [0; 3] || down != [0; 3] {
                    join(a, b, [up[0] + down[0], up[1], up[2] + down[2]], down[1]);
                }
            }
            let place = [c % nx, c / nx / nz, c / nx % nz];
            for (axis, next) in [(0, 1), (2, nx), (1, nx * nz)] {
                if place[axis] + 1 >= [nx, ny, nz][axis] {
                    continue;
                }
                let face = (node.mask >> (far * STRIDE[axis])) & FIRST_LAYER[axis];
                if face == 0 {
                    continue;
                }
                for b in s.first[c + next]..s.first[c + next + 1] {
                    let touching = (face & s.nodes[b as usize].mask).count_ones();
                    if touching > 0 {
                        let mut counts = [0; 3];
                        counts[axis] = touching;
                        join(a, b, counts, 0);
                    }
                }
            }
        }
        let mut start = vec![0u32; s.nodes.len() + 1];
        for p in &pairs {
            start[p.0 as usize + 1] += 1;
            start[p.1 as usize + 1] += 1;
        }
        for i in 0..s.nodes.len() {
            start[i + 1] += start[i];
        }
        let mut next = start.clone();
        let mut to = vec![0; pairs.len() * 2];
        let mut back = vec![0; pairs.len() * 2];
        let mut limit = vec![0; pairs.len() * 2];
        for (a, b, ab, ba) in pairs {
            let (i, j) = (next[a as usize], next[b as usize]);
            next[a as usize] += 1;
            next[b as usize] += 1;
            (to[i as usize], back[i as usize], limit[i as usize]) = (b, j, ab);
            (to[j as usize], back[j as usize], limit[j as usize]) = (a, i, ba);
        }
        let ground_limit: Vec<i64> = s
            .nodes
            .iter()
            .map(|node| {
                let low = (node.cell as usize) < nx * nz;
                let faces = if low {
                    (node.mask & Y0).count_ones()
                } else {
                    0
                };
                i64::from(faces) * carry[usize::from(node.class) * (n + 1)][DOWN]
            })
            .collect();
        Flow {
            start,
            to,
            back,
            room: limit.clone(),
            limit,
            ground_room: ground_limit.clone(),
            ground_limit,
            waiting: s.nodes.iter().map(|n| i64::from(n.mass)).collect(),
        }
    }

    fn links(&self, node: usize) -> std::ops::Range<usize> {
        self.start[node] as usize..self.start[node + 1] as usize
    }

    /// Takes over what flowed in `old`, whose node `i` is node `moved[i]` here, as far as the
    /// limits here allow.
    fn carry(&mut self, old: &Flow, moved: &[u32]) {
        for (i, &n) in moved.iter().enumerate() {
            if n == GONE {
                continue;
            }
            let n = n as usize;
            let grounded = (old.ground_limit[i] - old.ground_room[i]).min(self.ground_limit[n]);
            self.ground_room[n] -= grounded;
            self.waiting[n] -= grounded;
            for h in old.links(i) {
                let flowed = old.limit[h] - old.room[h];
                let m = moved[old.to[h] as usize];
                if flowed <= 0 || m == GONE {
                    continue;
                }
                if let Some(k) = self.links(n).find(|&k| self.to[k] == m) {
                    self.push(n, k, flowed.min(self.limit[k]));
                }
            }
        }
        self.settle();
    }

    fn push(&mut self, from: usize, link: usize, amount: i64) {
        self.room[link] -= amount;
        self.room[self.back[link] as usize] += amount;
        self.waiting[from] -= amount;
        self.waiting[self.to[link] as usize] += amount;
    }

    /// Nodes that hand on more than they still get take it back from whoever they gave it to.
    fn settle(&mut self) {
        let mut short: Vec<u32> = (0..index(self.waiting.len()))
            .filter(|&n| self.waiting[n as usize] < 0)
            .collect();
        // Flow round a ring could take very many small steps to unwind; starting over is
        // dearer than any normal cut but ends at the same answer.
        let mut steps = 4 * self.to.len();
        while let Some(n) = short.pop() {
            let n = n as usize;
            let grounded = self.ground_limit[n] - self.ground_room[n];
            let take = grounded.min(-self.waiting[n]).max(0);
            self.ground_room[n] += take;
            self.waiting[n] += take;
            for k in self.links(n) {
                if self.waiting[n] >= 0 {
                    break;
                }
                let take = (self.limit[k] - self.room[k]).min(-self.waiting[n]);
                if take > 0 {
                    self.push(n, k, -take);
                    if self.waiting[self.to[k] as usize] < 0 {
                        short.push(self.to[k]);
                    }
                }
            }
            if steps == 0 {
                return self.restart();
            }
            steps -= 1;
        }
    }

    fn restart(&mut self) {
        for n in 0..self.waiting.len() {
            for k in self.links(n) {
                self.waiting[n] += self.limit[k] - self.room[k];
            }
            self.waiting[n] += self.ground_limit[n] - self.ground_room[n];
        }
        self.room.copy_from_slice(&self.limit);
        self.ground_room.copy_from_slice(&self.ground_limit);
    }

    /// Sends all weight that can get there to the ground. Returns the nodes that come off, or
    /// nothing when it takes more than `passes`, which it counts down.
    fn run(&mut self, passes: &mut u32) -> Option<Vec<bool>> {
        let n = self.waiting.len();
        // Links to the ground through contacts with room.
        let mut far = vec![GONE; n];
        let mut order: Vec<u32> = Vec::with_capacity(n);
        while self.measure(&mut far, &mut order) {
            if *passes == 0 {
                return None;
            }
            *passes -= 1;
            // Farthest first, so what a node gets is handed on in the same pass.
            for &i in order.iter().rev() {
                self.hand_on(i as usize, &far);
            }
        }
        // Whoever weight left over could still lean on is loaded to the limit elsewhere too,
        // or it would have got through: it all comes off together.
        let mut falls: Vec<bool> = self.waiting.iter().map(|&w| w > 0).collect();
        let mut open: VecDeque<usize> = (0..n).filter(|&i| falls[i]).collect();
        while let Some(i) = open.pop_front() {
            for k in self.links(i) {
                let m = self.to[k] as usize;
                if self.room[k] > 0 && !falls[m] {
                    falls[m] = true;
                    open.push_back(m);
                }
            }
        }
        Some(falls)
    }

    /// Works out `far` for every node up to the last one with weight waiting, nearest first in
    /// `order`. False when none of the waiting weight can reach the ground.
    fn measure(&self, far: &mut [u32], order: &mut Vec<u32>) -> bool {
        let mut waiting = self.waiting.iter().filter(|&&w| w > 0).count();
        if waiting == 0 {
            return false;
        }
        far.fill(GONE);
        order.clear();
        for (i, &room) in self.ground_room.iter().enumerate() {
            if room > 0 {
                far[i] = 0;
                order.push(index(i));
            }
        }
        let all = waiting;
        let mut at = 0;
        while at < order.len() && waiting > 0 {
            let i = order[at] as usize;
            at += 1;
            waiting -= usize::from(self.waiting[i] > 0);
            for k in self.links(i) {
                let m = self.to[k] as usize;
                if far[m] == GONE && self.room[self.back[k] as usize] > 0 {
                    far[m] = far[i] + 1;
                    order.push(self.to[k]);
                }
            }
        }
        waiting < all
    }

    /// Sends what waits at `i` one link nearer the ground, as far as there is room.
    fn hand_on(&mut self, i: usize, far: &[u32]) {
        if self.waiting[i] <= 0 {
            return;
        }
        let take = self.waiting[i].min(self.ground_room[i]);
        self.ground_room[i] -= take;
        self.waiting[i] -= take;
        for k in self.links(i) {
            if self.waiting[i] == 0 {
                break;
            }
            if self.room[k] > 0 && far[self.to[k] as usize] < far[i] {
                self.push(i, k, self.waiting[i].min(self.room[k]));
            }
        }
    }
}

#[cfg(test)]
mod tests;
