//! What falls (`support`), as edits every machine can apply: the server works a fall out, the
//! rest only replay it.

use std::collections::{BTreeMap, BTreeSet};

use crate::edits::{Edit, dice, lumps};
use crate::support::{Block, MAX_CELL, Piece};
use crate::{EMPTY, Grid};

const SIDE: u32 = MAX_CELL as u32;
/// How many voxels a break reaches into what stays, at most.
const TORN: u64 = 3;
const TORN_SEED: u8 = 41;
/// The noise (0 to 255) under which a break reaches in no voxels, and how much more for each.
const SHALLOW: i64 = 90;
const STEP: i64 = 30;
/// Pieces smaller than this, in voxels, come off clean: crumbs would nibble on for ever.
const TEARS_FROM: usize = 400;

fn cell16(p: [u32; 3]) -> [i16; 3] {
    p.map(|v| i16::try_from(v).unwrap_or(i16::MAX))
}

/// Lets each of `pieces` tear some of what it breaks off from along, so walls and floors end
/// raggedly and not where the sums were cut into cells. `tears` says which materials break like
/// that. What a piece weighs and where its middle is stay as they were.
pub fn tear(grid: &Grid, pieces: &mut [Piece], tears: impl Fn(u8) -> bool) {
    let index = |p: [i64; 3]| grid.index(p[0] as usize, p[1] as usize, p[2] as usize);
    let mut gone = vec![false; grid.cells.len()];
    for p in pieces.iter().flat_map(Piece::cells) {
        gone[index(p.map(i64::from))] = true;
    }
    for piece in pieces.iter_mut().filter(|p| p.voxels >= TEARS_FROM) {
        let mut edge: Vec<[i64; 3]> = piece.cells().map(|p| p.map(i64::from)).collect();
        let mut more: BTreeMap<[u32; 3], u64> = BTreeMap::new();
        for depth in 1..=TORN {
            let mut next = Vec::new();
            for p in edge {
                for (axis, way) in [(0, -1), (0, 1), (1, -1), (1, 1), (2, -1), (2, 1)] {
                    let mut q = p;
                    q[axis] += way;
                    if grid.get(q[0], q[1], q[2]) == EMPTY || gone[index(q)] {
                        continue;
                    }
                    let [x, y, z] = q.map(|v| v as usize);
                    if reach(q) < depth || !tears(grid.material(x, y, z)) {
                        continue;
                    }
                    gone[index(q)] = true;
                    next.push(q);
                    let q = q.map(|v| v as u32);
                    let [i, j, k] = q.map(|v| v % SIDE);
                    *more.entry(q.map(|v| v / SIDE * SIDE)).or_default() |=
                        1 << ((j * SIDE + k) * SIDE + i);
                    for (a, v) in q.into_iter().enumerate() {
                        piece.lo[a] = piece.lo[a].min(v);
                        piece.hi[a] = piece.hi[a].max(v + 1);
                    }
                    piece.voxels += 1;
                }
            }
            edge = next;
        }
        for b in &mut piece.blocks {
            b.mask |= more.remove(&b.at).unwrap_or(0);
        }
        piece
            .blocks
            .extend(more.into_iter().map(|(at, mask)| Block { at, mask }));
    }
}

/// How far into what stays a break may come at `p`: the same all over a lump, nearly.
fn reach(p: [i64; 3]) -> u64 {
    let deep = (lumps(p.map(|v| v as usize), TORN_SEED) - SHALLOW).max(0) / STEP;
    let rough = dice(p, TORN_SEED) & 1;
    (deep + rough) as u64
}

/// Edits that take `piece` out of `grid` and nothing else. Coarse cells it holds everything of
/// go together in boxes, so a fallen front is some hundred bytes and not tens of thousands.
/// `piece` comes from a structure of `MAX_CELL` sided cells.
pub fn cut(grid: &Grid, piece: &Piece) -> Vec<Edit> {
    let mut whole: BTreeSet<[u32; 3]> = BTreeSet::new();
    let mut out = Vec::new();
    for b in &piece.blocks {
        if standing(grid, b.at) & !b.mask == 0 {
            let [x, y, z] = b.at;
            whole.insert([y / SIDE, z / SIDE, x / SIDE]);
        } else {
            out.push(Edit::CutBlock {
                at: cell16(b.at),
                mask: b.mask,
            });
        }
    }
    while let Some([y, z, x]) = whole.first().copied() {
        let reach = |held: &dyn Fn(u32) -> bool| (1..).find(|&n| !held(n)).unwrap_or(1);
        let nx = reach(&|n| whole.contains(&[y, z, x + n]));
        let nz = reach(&|n| (0..nx).all(|i| whole.contains(&[y, z + n, x + i])));
        let ny =
            reach(&|n| (0..nz).all(|k| (0..nx).all(|i| whole.contains(&[y + n, z + k, x + i]))));
        for j in 0..ny {
            for k in 0..nz {
                for i in 0..nx {
                    whole.remove(&[y + j, z + k, x + i]);
                }
            }
        }
        out.push(Edit::CutBox {
            lo: cell16([x, y, z].map(|v| v * SIDE)),
            hi: cell16([x + nx, y + ny, z + nz].map(|v| v * SIDE)),
        });
    }
    out
}

/// How many voxels each of `pieces` drops before half of what is under it is in the way, all of
/// them gone together. Half, since a torn edge catches on something almost at once and the rest
/// breaks past it.
pub fn drops(grid: &Grid, pieces: &[Piece]) -> Vec<u32> {
    let index = |[x, y, z]: [u32; 3]| grid.index(x as usize, y as usize, z as usize);
    let mut falling = vec![false; grid.cells.len()];
    for p in pieces.iter().flat_map(|p| p.cells()) {
        falling[index(p)] = true;
    }
    pieces
        .iter()
        .map(|piece| {
            let mut lowest = vec![u32::MAX; grid.nx * grid.nz];
            for [x, y, z] in piece.cells() {
                let low = &mut lowest[z as usize * grid.nx + x as usize];
                *low = (*low).min(y);
            }
            let mut clear: Vec<u32> = lowest
                .iter()
                .enumerate()
                .filter(|&(_, &low)| low != u32::MAX)
                .map(|(i, &low)| {
                    let (x, z) = ((i % grid.nx) as u32, (i / grid.nx) as u32);
                    let stops = |y: &u32| {
                        let i = index([x, *y, z]);
                        !falling[i] && grid.cells[i] != EMPTY
                    };
                    low - (0..low).rev().find(stops).map_or(0, |y| y + 1)
                })
                .collect();
            clear.sort_unstable();
            clear.get(clear.len() / 2).copied().unwrap_or(0)
        })
        .collect()
}

/// What `edits` from `cut` are about to take out of `grid`, as a grid of its own, and where its
/// origin sits in this one's space. None when they take nothing.
pub fn lift(grid: &Grid, edits: &[Edit]) -> Option<(Grid, [f32; 3])> {
    let mut gone = vec![false; grid.cells.len()];
    let (mut lo, mut hi) = ([i64::MAX; 3], [i64::MIN; 3]);
    let mut take = |p: [i64; 3]| {
        if grid.get(p[0], p[1], p[2]) == EMPTY {
            return;
        }
        gone[grid.index(p[0] as usize, p[1] as usize, p[2] as usize)] = true;
        for a in 0..3 {
            lo[a] = lo[a].min(p[a]);
            hi[a] = hi[a].max(p[a]);
        }
    };
    for e in edits {
        match *e {
            Edit::CutBox { lo, hi } => {
                let size = [grid.nx, grid.ny, grid.nz];
                let [xs, ys, zs] = [0, 1, 2]
                    .map(|a| i64::from(lo[a]).max(0)..i64::from(hi[a]).min(size[a] as i64));
                for y in ys {
                    for z in zs.clone() {
                        for x in xs.clone() {
                            take([x, y, z]);
                        }
                    }
                }
            }
            Edit::CutBlock { at, mask } => {
                for bit in (0..64).filter(|b| mask >> b & 1 == 1) {
                    take(place(at.map(i64::from), bit));
                }
            }
            _ => {}
        }
    }
    if lo[0] > hi[0] {
        return None;
    }
    let corner = grid.corner();
    let metres = |p: [i64; 3], more: i64| -> [f32; 3] {
        [0, 1, 2].map(|a| corner[a] + (p[a] + more) as f32 * grid.voxel)
    };
    let (mut out, at) = grid.copy_box(metres(lo, 0), metres(hi, 1));
    let [x0, y0, z0] = lo.map(|v| v as usize);
    for y in 0..out.ny {
        for z in 0..out.nz {
            for x in 0..out.nx {
                if !gone[grid.index(x + x0, y + y0, z + z0)] {
                    let i = out.index(x, y, z);
                    out.cells[i] = EMPTY;
                }
            }
        }
    }
    Some((out, at))
}

/// The filled voxels of the coarse cell at `at`, as a `Block` has them.
fn standing(grid: &Grid, at: [u32; 3]) -> u64 {
    let mut mask = 0;
    for bit in 0..64 {
        let [x, y, z] = place(at.map(i64::from), bit);
        if grid.get(x, y, z) != EMPTY {
            mask |= 1 << bit;
        }
    }
    mask
}

/// Where bit `bit` of a block at `at` is.
fn place(at: [i64; 3], bit: u32) -> [i64; 3] {
    let bit = i64::from(bit);
    [
        at[0] + (bit & 3),
        at[1] + (bit >> 4),
        at[2] + ((bit >> 2) & 3),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::support::{Material, Rules, Structure};
    use crate::{Op, Paint};

    fn rules() -> Rules {
        let m = |shear| Material {
            density: 2000,
            compress: 400_000,
            hang: 500,
            shear,
        };
        Rules {
            cell: MAX_CELL,
            materials: vec![m(1_000), m(60_000)],
            passes: 400,
        }
    }

    /// A weak wall between two strong piers, on a foot that is then cut away.
    fn wall() -> Grid {
        let mut g = Grid::new([6.0, 4.0, 1.0], 0.1);
        let fill = || Op::Fill(Paint::solid(0x80_80_80));
        g.fill_box([-2.7, 0.0, -0.15], [2.7, 3.7, 0.15], fill());
        g.brush = 1;
        g.fill_box([-3.0, 0.0, -0.35], [-2.7, 3.7, 0.35], fill());
        g.fill_box([2.7, 0.0, -0.35], [3.0, 3.7, 0.35], fill());
        g
    }

    #[test]
    fn a_fall_replayed_from_its_bytes_takes_out_the_piece_and_nothing_else() {
        let mut g = wall();
        g.fill_box([-2.7, 0.0, -0.5], [2.7, 0.5, 0.5], Op::Carve);
        let out = Structure::build(&g, &rules()).solve(100, 80);
        assert!(!out.falls.is_empty());
        let (before, mut bytes) = (g.filled(), Vec::new());
        for piece in &out.falls {
            for e in cut(&g, piece) {
                e.encode(&mut bytes);
            }
        }
        let gone: Vec<[u32; 3]> = out.falls.iter().flat_map(|p| p.cells()).collect();
        assert!(gone.len() > 3000, "{}", gone.len());
        assert!(bytes.len() < gone.len() / 4, "{} bytes", bytes.len());
        g.apply_edits(&Edit::decode_all(&bytes).expect("they read back"));
        assert_eq!(g.filled(), before - gone.len());
        for p in gone {
            assert_eq!(g.get(p[0].into(), p[1].into(), p[2].into()), EMPTY);
        }
    }

    #[test]
    fn a_break_is_ragged_the_same_for_everyone_and_leaves_what_does_not_tear() {
        let mut g = wall();
        g.fill_box([-2.7, 0.0, -0.5], [2.7, 0.5, 0.5], Op::Carve);
        let clean = Structure::build(&g, &rules()).solve(100, 80).falls;
        let torn = |tears: fn(u8) -> bool| {
            let mut out = clean.clone();
            tear(&g, &mut out, tears);
            out
        };
        let cells = |ps: &[Piece]| ps.iter().flat_map(Piece::cells).collect::<BTreeSet<_>>();
        let (before, after) = (cells(&clean), cells(&torn(|_| true)));
        assert!(after.is_superset(&before) && after.len() > before.len());
        assert_eq!(after, cells(&torn(|_| true)));
        assert_eq!(cells(&torn(|_| false)), before);
        for p in after.difference(&before) {
            assert_ne!(g.get(p[0].into(), p[1].into(), p[2].into()), EMPTY);
            let near = |a: usize, b: &[u32; 3]| p[a].abs_diff(b[a]) as u64;
            assert!(
                before
                    .iter()
                    .any(|b| near(0, b) + near(1, b) + near(2, b) <= TORN)
            );
        }
        let depths: BTreeSet<u32> = (0..30)
            .filter_map(|y| after.iter().filter(|p| p[1] == y).map(|p| p[0]).max())
            .collect();
        assert!(depths.len() > 1, "a straight edge: {depths:?}");
        let mut left = g.clone();
        for piece in &torn(|_| true) {
            left.apply_edits(&cut(&g, piece));
        }
        assert_eq!(left.filled(), g.filled() - after.len());
    }

    fn slab(y: u32) -> Piece {
        Piece {
            blocks: vec![crate::support::Block {
                at: [0, y, 0],
                mask: 0xFFFF,
            }],
            voxels: 16,
            grams: 0,
            centre_mm: [0; 3],
            lo: [0, y, 0],
            hi: [4, y + 1, 4],
        }
    }

    #[test]
    fn pieces_drop_to_what_stays_and_not_onto_each_other() {
        let mut g = Grid::new([0.4, 2.0, 0.4], 0.1);
        let fill = || Op::Fill(Paint::solid(0x80_80_80));
        g.fill_box([-0.2, 0.0, -0.2], [0.2, 0.2, 0.2], fill());
        g.fill_box([-0.2, 0.8, -0.2], [0.2, 0.9, 0.2], fill());
        g.fill_box([-0.2, 1.6, -0.2], [0.2, 1.7, 0.2], fill());
        // One corner of the lower slab has something close under it.
        g.fill_box([-0.2, 0.0, -0.2], [-0.1, 0.7, -0.1], fill());
        assert_eq!(drops(&g, &[slab(8), slab(16)]), vec![6, 14]);
        assert_eq!(drops(&g, &[slab(16)]), vec![7]);
    }

    #[test]
    fn a_lifted_piece_is_what_the_cut_takes_and_where_it_was() {
        let mut g = wall();
        g.fill_box([-2.7, 0.0, -0.5], [2.7, 0.5, 0.5], Op::Carve);
        let out = Structure::build(&g, &rules()).solve(100, 80);
        let edits = cut(&g, &out.falls[0]);
        let (part, at) = lift(&g, &edits).expect("it takes something");
        assert_eq!(part.filled(), out.falls[0].cells().count());
        let low = part.corner();
        let c = g.corner();
        for a in 0..3 {
            let was = c[a] + out.falls[0].lo[a] as f32 * g.voxel;
            assert!((low[a] + at[a] - was).abs() < 1e-3, "axis {a}");
        }
        assert!(lift(&g, &[]).is_none());
    }

    #[test]
    fn lifting_stops_at_the_grid_however_far_a_cut_goes() {
        let g = wall();
        let all = Edit::CutBox {
            lo: [i16::MIN; 3],
            hi: [i16::MAX; 3],
        };
        let outside = Edit::CutBlock {
            at: [-4, 0, 0],
            mask: u64::MAX,
        };
        let (part, _) = lift(&g, &[all]).expect("it takes everything");
        assert_eq!(part.filled(), g.filled());
        assert!(lift(&g, &[outside]).is_none());
    }

    #[test]
    fn voxels_standing_in_a_cell_the_piece_shares_are_left() {
        let mut g = Grid::new([0.4, 0.4, 0.4], 0.1);
        let fill = || Op::Fill(Paint::solid(0x80_80_80));
        g.fill_box([-0.2, 0.0, -0.2], [0.2, 0.4, 0.2], fill());
        let piece = Piece {
            blocks: vec![crate::support::Block {
                at: [0; 3],
                mask: 0xFFFF << 16,
            }],
            voxels: 16,
            grams: 0,
            centre_mm: [0; 3],
            lo: [0, 1, 0],
            hi: [4, 2, 4],
        };
        g.apply_edits(&cut(&g, &piece));
        assert_eq!(g.filled(), 48);
        assert_eq!(g.get(2, 1, 2), EMPTY);
        assert_ne!(g.get(2, 0, 2), EMPTY);
        assert_ne!(g.get(2, 2, 2), EMPTY);
    }
}
