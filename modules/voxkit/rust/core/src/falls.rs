//! What falls (`support`), as edits every machine can apply: the server works a fall out, the
//! rest only replay it.

use std::collections::BTreeSet;

use crate::edits::Edit;
use crate::support::{MAX_CELL, Piece};
use crate::{EMPTY, Grid};

const SIDE: u32 = MAX_CELL as u32;

fn cell16(p: [u32; 3]) -> [i16; 3] {
    p.map(|v| i16::try_from(v).unwrap_or(i16::MAX))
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

/// The filled voxels of the coarse cell at `at`, as a `Block` has them.
fn standing(grid: &Grid, at: [u32; 3]) -> u64 {
    let mut mask = 0;
    for bit in 0..64 {
        let [x, y, z] = place(at, bit);
        if grid.get(x, y, z) != EMPTY {
            mask |= 1 << bit;
        }
    }
    mask
}

/// Where bit `bit` of a block at `at` is.
fn place(at: [u32; 3], bit: u32) -> [i64; 3] {
    [
        i64::from(at[0] + (bit & 3)),
        i64::from(at[1] + (bit >> 4)),
        i64::from(at[2] + ((bit >> 2) & 3)),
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
