use std::time::Instant;

use super::*;

/// A tenth of a metre and a tonne per cubic metre: one voxel weighs a kilogram, and a face
/// carries a hundredth of its limit.
const TENTH: f32 = 0.1;

/// One face carries ten voxels standing on it, two hanging and five to the side.
const CHALK: Material = Material {
    density: 1000,
    compress: 1000,
    hang: 200,
    shear: 500,
};
const STEEL: Material = Material {
    density: 1000,
    compress: 100_000,
    hang: 100_000,
    shear: 100_000,
};

fn rules(cell: usize) -> Rules {
    Rules {
        cell,
        materials: vec![CHALK, STEEL],
    }
}

fn empty(size: [usize; 3], voxel: f32) -> Grid {
    let g = Grid::new(size.map(|n| (n as f32 - 0.5) * voxel), voxel);
    assert_eq!([g.nx, g.ny, g.nz], size);
    g
}

fn fill(g: &mut Grid, material: u8, lo: [usize; 3], hi: [usize; 3]) {
    g.brush = material;
    for y in lo[1]..hi[1] {
        for z in lo[2]..hi[2] {
            for x in lo[0]..hi[0] {
                g.set(x, y, z, 0x80_8080);
            }
        }
    }
}

fn cut(g: &mut Grid, lo: [usize; 3], hi: [usize; 3]) {
    for y in lo[1]..hi[1] {
        for z in lo[2]..hi[2] {
            for x in lo[0]..hi[0] {
                g.set(x, y, z, EMPTY);
            }
        }
    }
}

/// The voxels that fall from `g` at full strength, piece by piece, each sorted.
fn falls(g: &Grid, cell: usize) -> Vec<Vec<[u32; 3]>> {
    let out = Structure::build(g, &rules(cell)).solve(100, 80);
    out.falls.iter().map(sorted).collect()
}

fn sorted(p: &Piece) -> Vec<[u32; 3]> {
    let mut v: Vec<[u32; 3]> = p.cells().collect();
    v.sort_unstable();
    v
}

#[test]
fn a_column_stands_until_its_foot_is_crushed() {
    let mut g = empty([3, 20, 3], TENTH);
    fill(&mut g, 0, [1, 0, 1], [2, 10, 2]);
    assert!(falls(&g, 1).is_empty());
    assert!(falls(&g, 4).is_empty());
    fill(&mut g, 0, [1, 10, 1], [2, 11, 2]);
    assert_eq!(falls(&g, 1)[0].len(), 11);
    assert_eq!(falls(&g, 4)[0].len(), 11);
}

#[test]
fn a_column_cut_through_drops_what_was_above_the_cut() {
    let mut g = empty([3, 20, 3], TENTH);
    fill(&mut g, 0, [1, 0, 1], [2, 9, 2]);
    cut(&mut g, [1, 5, 1], [2, 6, 2]);
    // The cut is inside a coarse cell: what is over it and what is under it are two nodes.
    let f = falls(&g, 4);
    assert_eq!(f, vec![vec![[1, 6, 1], [1, 7, 1], [1, 8, 1]]]);
}

#[test]
fn a_beam_reaches_out_as_far_as_its_strength_and_breaks_at_the_wall() {
    let mut g = empty([20, 8, 3], TENTH);
    fill(&mut g, 1, [0, 0, 0], [4, 8, 3]);
    fill(&mut g, 0, [4, 5, 1], [9, 6, 2]);
    for cell in 1..=4 {
        assert!(falls(&g, cell).is_empty(), "cells of {cell}");
    }
    fill(&mut g, 0, [9, 5, 1], [10, 6, 2]);
    for cell in 1..=4 {
        let f = falls(&g, cell);
        assert_eq!(f.len(), 1, "cells of {cell}");
        assert_eq!(f[0].len(), 6, "cells of {cell}");
        assert_eq!(f[0][0], [4, 5, 1]);
    }
}

#[test]
fn a_lamp_hangs_by_its_wire_and_falls_with_it() {
    let mut g = empty([9, 12, 9], TENTH);
    fill(&mut g, 1, [0, 0, 0], [1, 12, 9]);
    fill(&mut g, 1, [0, 11, 0], [9, 12, 9]);
    fill(&mut g, 1, [4, 6, 4], [5, 11, 5]);
    fill(&mut g, 0, [3, 4, 3], [6, 6, 6]);
    let bulb = falls(&g, 4);
    // Eighteen voxels hang from one face of chalk, which carries two.
    assert_eq!(bulb.len(), 1);
    assert_eq!(bulb[0].len(), 18);
    fill(&mut g, 1, [3, 4, 3], [6, 6, 6]);
    assert!(falls(&g, 4).is_empty());
    cut(&mut g, [4, 9, 4], [5, 10, 5]);
    let f = falls(&g, 4);
    assert_eq!(f.len(), 1);
    assert_eq!(f[0].len(), 18 + 3);
}

#[test]
fn an_arch_stands_on_both_feet_and_not_on_one() {
    let mut g = empty([14, 10, 2], TENTH);
    fill(&mut g, 0, [0, 0, 0], [3, 6, 2]);
    fill(&mut g, 0, [11, 0, 0], [14, 6, 2]);
    fill(&mut g, 0, [3, 4, 0], [11, 6, 2]);
    assert!(falls(&g, 4).is_empty());
    cut(&mut g, [11, 0, 0], [14, 1, 2]);
    let f = falls(&g, 4);
    assert_eq!(f.len(), 1);
    assert!(f[0].contains(&[13, 1, 0]) && f[0].contains(&[5, 4, 0]));
    assert!(!f[0].contains(&[0, 0, 0]) && !f[0].contains(&[2, 5, 0]));
}

#[test]
fn a_slab_on_two_walls_falls_when_one_goes_and_the_other_wall_stays() {
    let mut g = empty([12, 8, 12], TENTH);
    fill(&mut g, 1, [0, 0, 0], [2, 6, 12]);
    fill(&mut g, 1, [10, 0, 0], [12, 6, 12]);
    fill(&mut g, 0, [0, 6, 0], [12, 8, 12]);
    assert!(falls(&g, 4).is_empty());
    cut(&mut g, [10, 0, 0], [12, 6, 12]);
    let f = falls(&g, 4);
    assert_eq!(f.len(), 1);
    // It snaps off at the wall it still has; what lies on that wall stays.
    assert!(f[0].contains(&[11, 7, 5]));
    assert!(f[0].iter().all(|v| v[1] >= 6), "the wall stays");
}

#[test]
fn a_bridge_between_two_towers_falls_when_one_tower_does() {
    let mut g = empty([24, 20, 4], TENTH);
    fill(&mut g, 1, [0, 0, 0], [4, 20, 4]);
    fill(&mut g, 1, [20, 0, 0], [24, 20, 4]);
    // Sixteen long: eight from each side is more than chalk reaches, ten in all is not.
    fill(&mut g, 1, [4, 14, 0], [7, 16, 4]);
    fill(&mut g, 1, [17, 14, 0], [20, 16, 4]);
    fill(&mut g, 0, [7, 14, 0], [17, 16, 4]);
    assert!(falls(&g, 4).is_empty());
    cut(&mut g, [20, 0, 0], [24, 2, 4]);
    let f = falls(&g, 4);
    assert_eq!(f.len(), 1);
    assert!(
        f[0].contains(&[23, 2, 0]) && f[0].contains(&[23, 19, 3]) && f[0].contains(&[7, 14, 0])
    );
    assert!(
        f[0].iter().all(|v| v[0] >= 7),
        "the other tower keeps its stub"
    );
}

#[test]
fn a_gap_inside_a_coarse_cell_is_a_gap() {
    // Two posts one voxel apart in the same coarse cell; the first has no foot.
    let mut g = empty([4, 8, 4], TENTH);
    fill(&mut g, 0, [0, 1, 0], [1, 8, 1]);
    fill(&mut g, 0, [2, 0, 0], [3, 8, 1]);
    let f = falls(&g, 4);
    assert_eq!(f.len(), 1);
    assert_eq!(f[0].len(), 7);
    assert!(f[0].iter().all(|v| v[0] == 0));
}

#[test]
fn a_piece_knows_its_weight_middle_and_bounds() {
    let mut g = empty([9, 9, 9], TENTH);
    fill(&mut g, 1, [2, 3, 1], [6, 5, 7]);
    let out = Structure::build(&g, &rules(4)).solve(100, 80);
    let p = &out.falls[0];
    assert_eq!(p.voxels, 4 * 2 * 6);
    assert_eq!(p.grams, 48_000);
    assert_eq!(p.centre_mm, [400, 400, 400]);
    assert_eq!((p.lo, p.hi), ([2, 3, 1], [6, 5, 7]));
    assert_eq!(p.cells().count(), p.voxels);
}

#[test]
fn a_building_close_to_failing_says_where_before_it_falls() {
    let mut g = empty([20, 8, 3], TENTH);
    fill(&mut g, 1, [0, 0, 0], [4, 8, 3]);
    fill(&mut g, 0, [4, 5, 1], [8, 6, 2]);
    // Four of the five it can reach is 80 %: not past it yet.
    let mut s = Structure::build(&g, &rules(4));
    assert_eq!(s.solve(100, 80), Outcome::default());
    fill(&mut g, 0, [8, 5, 1], [9, 6, 2]);
    s.update(&g, [8, 5, 1], [9, 6, 2]);
    let out = s.solve(100, 80);
    assert!(out.falls.is_empty());
    assert_eq!(out.strained.len(), 1);
    assert_eq!(out.strained[0].voxels, 5);
}

#[test]
fn empty_and_odd_grids_and_rules_are_answered() {
    for size in [[1, 1, 1], [1, 7, 1], [5, 1, 9], [3, 3, 3]] {
        let g = empty(size, TENTH);
        for cell in [0, 1, 3, 4, 99] {
            let mut s = Structure::build(&g, &rules(cell));
            assert_eq!(s.solve(100, 80), Outcome::default());
            s.update(&g, [0; 3], [50; 3]);
            s.update(&g, [9; 3], [2; 3]);
            assert_eq!(s.solve(0, 0), Outcome::default());
        }
    }
    let mut g = empty([5, 5, 5], TENTH);
    fill(&mut g, 200, [0; 3], [5; 3]);
    let none = Rules {
        cell: 4,
        materials: Vec::new(),
    };
    let out = Structure::build(&g, &none).solve(100, 80);
    assert_eq!(out.falls.iter().map(|p| p.voxels).sum::<usize>(), 125);
    let huge = Material {
        density: u32::MAX,
        compress: u32::MAX,
        hang: u32::MAX,
        shear: u32::MAX,
    };
    let most = Rules {
        cell: 4,
        materials: vec![huge],
    };
    assert!(
        Structure::build(&g, &most)
            .solve(u32::MAX, u32::MAX)
            .falls
            .is_empty()
    );
}

/// The materials of `data/materials.json`, in its order, with the limits docs/decisions/0036
/// gives them.
fn city() -> Vec<Material> {
    let m = |density, compress, hang, shear| Material {
        density,
        compress,
        hang,
        shear,
    };
    let glass = m(120, 1_000, 500, 500);
    let masonry = |density| m(density, 160_000, 500, 1_000);
    vec![
        m(1000, 60_000, 4_000, 4_000),
        m(350, 40_000, 10_000, 7_000),
        glass,
        glass,
        glass,
        m(150, 1_000, 500, 500),
        m(250, 60_000, 20_000, 10_000),
        masonry(1900),
        m(2400, 400_000, 20_000, 7_000),
        masonry(1800),
        glass,
        m(500, 4_000, 1_000, 1_500),
        masonry(2400),
        m(2400, 160_000, 5_000, 9_000),
        m(350, 20_000, 2_000, 2_000),
    ]
}

const WOOD: u8 = 1;
const GLASS: u8 = 2;
const BRICK: u8 = 7;
const CONCRETE: u8 = 8;
const PLASTER: u8 = 12;
const ROOF_TILE: u8 = 13;
const FRAME: u8 = 14;

/// Where the building stands in its grid, and its plan in voxels of 0.15 m.
const X: [usize; 2] = [4, 212];
const Z: [usize; 2] = [28, 115];
const PLINTH: usize = 6;
const STOREY: usize = 16;
const FLOORS: usize = 5;
/// Where the walls across the building stand: flat, stairwell, flat, twice over.
const LINES: [usize; 7] = [0, 42, 62, 104, 146, 166, 208];
/// Clear height inside a storey; the rest is the slab over it.
const CLEAR: usize = 14;

#[derive(Clone, Copy, PartialEq, Debug)]
enum Kind {
    /// Brick walls and concrete floors.
    Brick,
    /// Closer to the apartment generator: brick with a plaster skin inside, floors a voxel of
    /// wood on a voxel of plaster.
    AsMade,
    /// Concrete all through.
    Panel,
}

/// Five floors, two stairwells with a flat either side, 0.3 m walls, windows and stairs.
fn building(kind: Kind, partitions: bool) -> Grid {
    let mut g = empty([217, 89, 144], 0.15);
    let wall = if kind == Kind::Panel { CONCRETE } else { BRICK };
    let floor = if kind == Kind::AsMade { WOOD } else { CONCRETE };
    let skin = if kind == Kind::AsMade { PLASTER } else { wall };
    let ceiling = if kind == Kind::AsMade {
        PLASTER
    } else {
        CONCRETE
    };
    let top = PLINTH + STOREY * FLOORS;
    fill(&mut g, wall, [X[0], 0, Z[0]], [X[1], top, Z[1]]);
    fill(&mut g, CONCRETE, [X[0], 0, Z[0]], [X[1], PLINTH, Z[1]]);
    let lines = LINES.map(|x| x + X[0]);
    for storey in 0..FLOORS {
        let y = PLINTH + storey * STOREY;
        for (room, w) in lines.windows(2).enumerate() {
            let lo = [if room == 0 { w[0] + 2 } else { w[0] + 1 }, y, Z[0] + 2];
            let hi = [
                if room == 5 { w[1] - 2 } else { w[1] - 1 },
                y + CLEAR,
                Z[1] - 2,
            ];
            fill(
                &mut g,
                skin,
                [lo[0] - 1, y, lo[2] - 1],
                [hi[0] + 1, hi[1], hi[2] + 1],
            );
            fill(
                &mut g,
                ceiling,
                [lo[0], hi[1], lo[2]],
                [hi[0], hi[1] + 1, hi[2]],
            );
            fill(
                &mut g,
                floor,
                [lo[0], hi[1] + 1, lo[2]],
                [hi[0], hi[1] + 2, hi[2]],
            );
            cut(&mut g, lo, hi);
            if room % 3 == 1 {
                stairs(&mut g, storey, lo, hi);
            } else if partitions {
                let part = if kind == Kind::Panel {
                    CONCRETE
                } else {
                    PLASTER
                };
                let z = Z[0] + 39;
                fill(&mut g, part, [lo[0], y, z], [hi[0], hi[1], z + 1]);
                fill(&mut g, part, [lo[0], y, z + 8], [hi[0], hi[1], z + 9]);
                let x = (lo[0] + hi[0]) / 2;
                fill(&mut g, part, [x, y, lo[2]], [x + 1, hi[1], z]);
                fill(&mut g, part, [x, y, z + 9], [x + 1, hi[1], hi[2]]);
                for at in [lo[0] + 5, hi[0] - 11] {
                    cut(&mut g, [at, y, z], [at + 6, y + 13, z + 1]);
                    cut(&mut g, [at, y, z + 8], [at + 6, y + 13, z + 9]);
                }
            }
            if room % 3 != 1 {
                for x in [w[0] + 6, w[0] + 26] {
                    for z in [Z[0], Z[1] - 2] {
                        window(&mut g, [x, y + 5, z]);
                    }
                }
            }
        }
    }
    g
}

fn window(g: &mut Grid, at: [usize; 3]) {
    let [x, y, z] = at;
    cut(g, at, [x + 8, y + 9, z + 2]);
    fill(g, GLASS, at, [x + 8, y + 9, z + 1]);
    fill(g, FRAME, [x + 4, y, z], [x + 5, y + 9, z + 1]);
    fill(g, FRAME, [x, y + 6, z], [x + 8, y + 7, z + 1]);
}

/// Two flights and a half landing in the stairwell `lo..hi`, up through the slab above.
fn stairs(g: &mut Grid, storey: usize, lo: [usize; 3], hi: [usize; 3]) {
    if storey + 1 == FLOORS {
        return;
    }
    let (y, mid) = (lo[1], (lo[0] + hi[0]) / 2);
    let from = lo[2] + 9;
    cut(
        g,
        [lo[0], y + CLEAR, from],
        [hi[0], y + STOREY, from + 16 + 8],
    );
    for k in 0..8 {
        let z = from + k * 2;
        fill(g, CONCRETE, [lo[0], y + k, z], [mid, y + k + 2, z + 2]);
        let up = y + STOREY - k;
        fill(g, CONCRETE, [mid, up - 2, z], [hi[0], up, z + 2]);
    }
    fill(
        g,
        CONCRETE,
        [lo[0], y + 7, from + 16],
        [hi[0], y + 9, from + 24],
    );
}

/// Repeatable numbers for the tests that cut at random.
struct Random(u32);

impl Random {
    fn below(&mut self, n: usize) -> usize {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        self.0 as usize % n
    }
}

fn blast(g: &mut Grid, s: &mut Structure, at: [usize; 3], r: usize) {
    let lo = at.map(|v| v.saturating_sub(r));
    let hi = at.map(|v| v + r + 1);
    for y in lo[1]..hi[1] {
        for z in lo[2]..hi[2] {
            for x in lo[0]..hi[0] {
                let d =
                    x.abs_diff(at[0]).pow(2) + y.abs_diff(at[1]).pow(2) + z.abs_diff(at[2]).pow(2);
                if d <= r * r {
                    g.set(x, y, z, EMPTY);
                }
            }
        }
    }
    s.update(g, lo, hi);
}

/// A tiled roof on gables, with the cross walls carried up to it and the loft left hollow.
fn with_roof(base: &Grid, hollow: bool) -> Grid {
    let mut g = empty([217, 140, 144], 0.15);
    for y in 0..base.ny {
        for z in 0..base.nz {
            for x in 0..base.nx {
                g.brush = base.material(x, y, z);
                g.set(x, y, z, base.get(x as i64, y as i64, z as i64));
            }
        }
    }
    let top = PLINTH + STOREY * FLOORS;
    for k in 0..(Z[1] - Z[0]) / 2 {
        let (y, z0, z1) = (top + k, Z[0] + k, Z[1] - k);
        fill(&mut g, ROOF_TILE, [X[0], y, z0], [X[1], y + 2, z1]);
        fill(&mut g, BRICK, [X[0], y, z0 + 1], [X[1], y + 1, z1 - 1]);
        if hollow && z0 + 1 < z1 - 1 {
            for w in LINES.windows(2) {
                let lo = [X[0] + w[0] + 1, y, z0 + 1];
                cut(&mut g, lo, [X[0] + w[1] - 1, y + 1, z1 - 1]);
            }
        }
    }
    g
}

fn city_rules() -> Rules {
    Rules {
        cell: 4,
        materials: city(),
    }
}

/// The building, already solved once untouched, as the game would hold it.
fn standing(kind: Kind) -> (Grid, Structure) {
    let g = building(kind, true);
    let mut s = Structure::build(&g, &city_rules());
    assert_eq!(s.solve(100, 80), Outcome::default(), "{kind:?}");
    (g, s)
}

fn change(g: &mut Grid, s: &mut Structure, lo: [usize; 3], hi: [usize; 3]) {
    cut(g, lo, hi);
    s.update(g, lo, hi);
}

fn voxels(pieces: &[Piece]) -> usize {
    pieces.iter().map(|p| p.voxels).sum()
}

const KINDS: [Kind; 3] = [Kind::Brick, Kind::AsMade, Kind::Panel];
/// The clear height of the ground floor.
const GROUND: [usize; 2] = [PLINTH, PLINTH + CLEAR];

#[test]
fn an_untouched_building_stands_without_creaking_floors_and_roof_and_all() {
    for kind in KINDS {
        let (g, _) = standing(kind);
        let roofed = with_roof(&g, true);
        let mut s = Structure::build(&roofed, &city_rules());
        assert_eq!(s.solve(100, 80), Outcome::default(), "{kind:?} with a roof");
    }
}

#[test]
fn a_loft_filled_with_solid_brick_is_too_heavy_for_the_floors() {
    let g = with_roof(&building(Kind::Brick, true), false);
    let mut s = Structure::build(&g, &city_rules());
    assert!(!s.solve(100, 80).falls.is_empty());
}

#[test]
fn one_missing_window_pier_brings_nothing_down() {
    for kind in KINDS {
        let (mut g, mut s) = standing(kind);
        let at = X[0] + 14;
        change(
            &mut g,
            &mut s,
            [at, GROUND[0], Z[0]],
            [at + 12, GROUND[1], Z[0] + 2],
        );
        assert_eq!(voxels(&s.solve(100, 80).falls), 0, "{kind:?}");
    }
}

#[test]
fn a_front_with_most_of_its_ground_floor_gone_comes_down_and_the_back_stays() {
    // Not the concrete one: its front is a beam that holds itself up between the cross walls.
    for kind in [Kind::Brick, Kind::AsMade] {
        let (mut g, mut s) = standing(kind);
        change(
            &mut g,
            &mut s,
            [X[0], GROUND[0], Z[0]],
            [X[0] + 156, GROUND[1], Z[0] + 2],
        );
        let out = s.solve(100, 80);
        // The front wall over the gap, between the windows' tops and bottoms, storey by storey.
        for storey in 1..FLOORS {
            let y = index(PLINTH + storey * STOREY + 2);
            let at = [index(X[0] + 10), y, index(Z[0])];
            assert!(
                out.falls.iter().any(|p| p.cells().any(|v| v == at)),
                "{kind:?} storey {storey}"
            );
        }
        let deepest = out.falls.iter().map(|p| p.hi[2]).max().unwrap_or(0);
        assert!(
            (deepest as usize) < Z[0] + 8,
            "{kind:?} falls back to {deepest}"
        );
    }
}

#[test]
fn a_whole_side_gone_takes_the_floors_over_it_too() {
    for kind in KINDS {
        let (mut g, mut s) = standing(kind);
        change(
            &mut g,
            &mut s,
            [X[0], GROUND[0], Z[0]],
            [X[1], GROUND[1], Z[0] + 40],
        );
        let out = s.solve(100, 80);
        let slab = [index(X[0] + 20), index(GROUND[1] + 1), index(Z[0] + 10)];
        assert!(
            out.falls.iter().any(|p| p.cells().any(|v| v == slab)),
            "{kind:?}"
        );
        let back = index(Z[1] - 1);
        assert!(
            out.falls.iter().all(|p| p.cells().all(|v| v[2] != back)),
            "{kind:?}"
        );
    }
}

#[test]
fn a_building_with_no_ground_floor_falls_whole() {
    for kind in KINDS {
        let (mut g, mut s) = standing(kind);
        change(
            &mut g,
            &mut s,
            [X[0], GROUND[0], Z[0]],
            [X[1], GROUND[1], Z[1]],
        );
        let above = g.filled() - (X[1] - X[0]) * (Z[1] - Z[0]) * PLINTH;
        let out = s.solve(100, 80);
        assert_eq!(voxels(&out.falls), above, "{kind:?}");
        assert_eq!(out.falls.len(), 1, "{kind:?}");
    }
}

#[test]
fn what_is_left_after_a_fall_stands_and_has_no_spikes() {
    let (mut g, mut s) = standing(Kind::Brick);
    let mut random = Random(77);
    let mut fell = 0;
    for _ in 0..40 {
        let at = [
            X[0] + random.below(208),
            GROUND[0] + 2 + random.below(12),
            Z[0] + random.below(20),
        ];
        blast(&mut g, &mut s, at, 7);
        let thin = spikes(&s);
        let out = s.solve(100, 80);
        fell += voxels(&out.falls);
        for p in &out.falls {
            for [x, y, z] in p.cells() {
                g.set(x as usize, y as usize, z as usize, EMPTY);
            }
            s.update(&g, p.lo.map(|v| v as usize), p.hi.map(|v| v as usize));
        }
        assert_eq!(voxels(&s.solve(100, 80).falls), 0);
        assert!(spikes(&s) <= thin, "the tear left a spike");
    }
    assert!(fell > 1000, "the blasts brought down {fell}");
}

/// How many coarse cells stand in chains one cell thick with a free end, three or longer.
fn spikes(s: &Structure) -> usize {
    let [nx, ny, nz] = s.cells;
    let mut full: Vec<bool> = (0..s.cell_count())
        .map(|c| s.first[c] < s.first[c + 1])
        .collect();
    let near = |c: usize| {
        let (x, y, z) = (c % nx, c / nx / nz, c / nx % nz);
        let mut out = Vec::new();
        for (ok, n) in [
            (x > 0, c.wrapping_sub(1)),
            (x + 1 < nx, c + 1),
            (z > 0, c.wrapping_sub(nx)),
            (z + 1 < nz, c + nx),
            (y > 0, c.wrapping_sub(nx * nz)),
            (y + 1 < ny, c + nx * nz),
        ] {
            if ok {
                out.push(n);
            }
        }
        out
    };
    let mut total = 0;
    for c in 0..full.len() {
        let mut at = c;
        let mut long = 0;
        while full[at] {
            let next: Vec<usize> = near(at).into_iter().filter(|&n| full[n]).collect();
            if next.len() != 1 {
                break;
            }
            full[at] = false;
            long += 1;
            at = next[0];
        }
        if long >= 3 {
            total += long;
        }
    }
    total
}

/// Everything about an outcome in one number.
fn outcome_hash(out: &Outcome) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325u64;
    let mut add = |v: u64| h = (h ^ v).wrapping_mul(0x0000_0100_0000_01b3);
    for p in out.falls.iter().chain(&out.strained) {
        add(p.grams);
        p.centre_mm.iter().for_each(|&v| add(v));
        for b in &p.blocks {
            b.at.iter().for_each(|&v| add(u64::from(v)));
            add(b.mask);
        }
    }
    h
}

#[test]
fn updating_after_cuts_gives_what_building_from_scratch_gives() {
    for kind in KINDS {
        let (mut g, mut s) = standing(kind);
        let mut random = Random(4242);
        for i in 0..60 {
            let at = [
                X[0] + random.below(208),
                PLINTH + random.below(40),
                Z[0] + random.below(87),
            ];
            blast(&mut g, &mut s, at, 3 + random.below(12));
            // Not after every cut, so several updates pile up between solves too.
            if i % 3 == 0 {
                let mut fresh = Structure::build(&g, &city_rules());
                assert_eq!(s.nodes, fresh.nodes);
                assert_eq!(s.solve(100, 80), fresh.solve(100, 80), "{kind:?} cut {i}");
            }
        }
    }
}

#[test]
fn updating_noise_gives_what_building_from_scratch_gives() {
    let mut random = Random(9);
    for round in 0..60 {
        let size = [
            1 + random.below(18),
            1 + random.below(18),
            1 + random.below(18),
        ];
        let mut g = empty(size, TENTH);
        for y in 0..size[1] {
            for z in 0..size[2] {
                for x in 0..size[0] {
                    if random.below(100) < 70 {
                        g.brush = u8::try_from(random.below(15)).unwrap();
                        g.set(x, y, z, 1);
                    }
                }
            }
        }
        let r = Rules {
            cell: 1 + random.below(4),
            materials: city(),
        };
        let mut s = Structure::build(&g, &r);
        for _ in 0..8 {
            let lo = size.map(|n| random.below(n));
            let hi = lo.map(|v| v + 1 + random.below(6));
            // Holes and new voxels alike.
            if random.below(3) == 0 {
                let hi = std::array::from_fn(|a| hi[a].min(size[a]));
                fill(&mut g, CONCRETE, lo, hi);
            } else {
                cut(&mut g, lo, hi);
            }
            s.update(&g, lo, hi);
            // Weak and strong in turn, so the flow it starts from does not fit either.
            let strength = 1 + u32::try_from(random.below(100)).unwrap();
            let fresh = Structure::build(&g, &r).solve(strength, 80);
            assert_eq!(s.solve(strength, 80), fresh, "round {round}");
        }
    }
}

#[test]
fn every_machine_finds_the_same_fall() {
    let (mut g, mut s) = standing(Kind::Brick);
    let mut random = Random(31);
    for _ in 0..25 {
        let at = [
            X[0] + random.below(100),
            GROUND[0] + 6,
            Z[0] + random.below(20),
        ];
        blast(&mut g, &mut s, at, 8);
    }
    let out = s.clone().solve(100, 80);
    assert!(!out.falls.is_empty() && !out.strained.is_empty());
    assert_eq!(out, s.solve(100, 80));
    assert_eq!(
        outcome_hash(&out),
        FALL_HASH,
        "got {:#x}",
        outcome_hash(&out)
    );
}

/// Fixed, so platforms can't drift apart unnoticed.
const FALL_HASH: u64 = 0x686d_174c_e6e2_90c4;

#[test]
fn a_grid_of_another_size_or_voxel_is_read_whole() {
    let mut s = Structure::build(&empty([4, 4, 4], TENTH), &rules(4));
    let mut g = empty([9, 9, 9], TENTH);
    fill(&mut g, 0, [2, 3, 1], [6, 5, 7]);
    s.update(&g, [0; 3], [1; 3]);
    assert_eq!(s.solve(100, 80).falls[0].voxels, 48);
    for voxel in [f32::NAN, f32::INFINITY, 0.0, -1.0] {
        g.voxel = voxel;
        let out = Structure::build(&g, &rules(4)).solve(100, 80);
        assert_eq!(out.falls[0].voxels, 48);
    }
}

#[test]
fn a_structure_can_be_solved_on_another_thread() {
    let mut g = empty([3, 20, 3], TENTH);
    fill(&mut g, 0, [1, 3, 1], [2, 5, 2]);
    let mut s = Structure::build(&g, &rules(4));
    drop(g);
    let out = std::thread::spawn(move || s.solve(100, 80)).join().unwrap();
    assert_eq!(out.falls[0].voxels, 2);
}

/// `cargo test --release -p voxkit_core support_times -- --ignored --nocapture`
#[test]
#[ignore = "measures time, which a busy machine spoils"]
fn support_times() {
    for kind in KINDS {
        let g = building(kind, true);
        let t = Instant::now();
        let mut s = Structure::build(&g, &city_rules());
        let built = t.elapsed();
        s.solve(100, 80);
        let first = t.elapsed();
        println!(
            "{kind:?}: {} voxels, {} nodes, built {built:?}, with first solve {first:?}",
            g.filled(),
            s.nodes.len()
        );
        let mut random = Random(5);
        let mut one = Vec::new();
        for _ in 0..200 {
            let at = [
                X[0] + random.below(208),
                PLINTH + 7 + random.below(60),
                Z[0] + random.below(87),
            ];
            let (mut g, mut s) = (g.clone(), s.clone());
            let t = Instant::now();
            blast(&mut g, &mut s, at, 7);
            s.solve(100, 80);
            one.push(t.elapsed());
        }
        one.sort_unstable();
        println!(
            "  one hole: middle {:?}, worst of 200 {:?}",
            one[100], one[199]
        );
        let (mut g, mut s) = (g.clone(), s.clone());
        let mut many = Vec::new();
        for _ in 0..60 {
            let at = [
                X[0] + random.below(208),
                GROUND[0] + 7,
                Z[0] + random.below(20),
            ];
            let t = Instant::now();
            blast(&mut g, &mut s, at, 7);
            s.solve(100, 80);
            many.push(t.elapsed());
        }
        many.sort_unstable();
        println!(
            "  60 holes along one front, a hole: middle {:?}, worst {:?}",
            many[30], many[59]
        );
        let (mut g, mut s) = standing(kind);
        let t = Instant::now();
        change(
            &mut g,
            &mut s,
            [X[0], GROUND[0], Z[0]],
            [X[1], GROUND[1], Z[1]],
        );
        s.solve(100, 80);
        println!("  whole ground floor {:?}", t.elapsed());
    }
}
