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

/// More than any building here needs; `support_times` prints what they do need.
const PASSES: u32 = 400;

fn rules(cell: usize) -> Rules {
    Rules {
        cell,
        materials: vec![CHALK, STEEL],
        passes: PASSES,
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
fn voxels_that_touch_only_by_an_edge_or_a_corner_do_not_hold_each_other() {
    for other in [[2, 1, 1], [1, 1, 2], [2, 1, 2]] {
        let mut g = empty([4, 4, 4], TENTH);
        fill(&mut g, 1, [1, 0, 1], [2, 1, 2]);
        fill(&mut g, 1, other, other.map(|v| v + 1));
        assert_eq!(falls(&g, 4), vec![vec![other.map(index)]]);
    }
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
        passes: 0,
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
        passes: PASSES,
    };
    assert!(
        Structure::build(&g, &most)
            .solve(u32::MAX, u32::MAX)
            .falls
            .is_empty()
    );
}

#[test]
fn an_earlier_node_on_top_of_a_later_one_presses_down_and_the_later_one_hangs() {
    // One coarse cell. Steel stands at x = 0 and reaches over to x = 2, so it is found first;
    // the chalk under its arm is found second and touches it by one face, from below.
    let hook = |chalk_long: usize| {
        let mut g = empty([4, 4, 4], TENTH);
        fill(&mut g, 1, [0, 0, 0], [1, 3, 1]);
        fill(&mut g, 1, [1, 2, 0], [3, 3, 1]);
        fill(&mut g, 0, [2, 1, 0], [3, 2, chalk_long]);
        g
    };
    // Hanging, a face of chalk carries two voxels. Pressing down it would carry ten.
    assert_eq!(falls(&hook(2), 4), Vec::<Vec<[u32; 3]>>::new());
    assert_eq!(
        falls(&hook(3), 4),
        vec![vec![[2, 1, 0], [2, 1, 1], [2, 1, 2]]]
    );
    // The other way round, one coarse cell up: five voxels of steel, whose lowest is beside
    // the chalk post, lie on top of the post by one face.
    let mut g = empty([4, 8, 4], TENTH);
    fill(&mut g, 1, [2, 0, 0], [3, 4, 1]);
    fill(&mut g, 0, [2, 4, 0], [3, 6, 1]);
    fill(&mut g, 1, [0, 4, 0], [1, 7, 1]);
    fill(&mut g, 1, [1, 6, 0], [3, 7, 1]);
    // Pressing down, the face carries ten; hanging it would carry two.
    assert_eq!(falls(&g, 4), Vec::<Vec<[u32; 3]>>::new());
}

/// The node holding a voxel, in cells of one.
fn node_at(s: &Structure, [x, y, z]: [usize; 3]) -> usize {
    let c = (y * s.cells[2] + z) * s.cells[0] + x;
    assert_eq!(s.first[c] + 1, s.first[c + 1], "one node at {x},{y},{z}");
    s.first[c] as usize
}

#[test]
fn flow_running_in_a_ring_is_started_over_when_unwinding_it_takes_too_long() {
    // Four steel voxels in a ring, hung by the third from a gallows, with a load on the first.
    let ring = [[1, 1, 0], [1, 1, 1], [0, 1, 1], [0, 1, 0]];
    let gallows = [[0, 2, 1], [0, 2, 2], [0, 2, 3], [0, 1, 3], [0, 0, 3]];
    let load = [1, 2, 0];
    let mut g = empty([2, 3, 4], TENTH);
    g.brush = 1;
    for [x, y, z] in ring.into_iter().chain(gallows).chain([load]) {
        g.set(x, y, z, 1);
    }
    let old = Structure::build(&g, &rules(1));
    let mut flow = Flow::new(&old, 10_000);
    let mut send = |a, b, amount| {
        let (a, b) = (node_at(&old, a), node_at(&old, b));
        let k = flow.links(a).find(|&k| flow.to[k] as usize == b).unwrap();
        flow.push(a, k, amount);
    };
    // A voxel weighs 1000. A hundred of them go round and round on top of the real weight.
    let round = 100_000;
    send(load, ring[0], 1_000);
    send(ring[0], ring[1], round + 3_000);
    send(ring[1], ring[2], round + 4_000);
    send(ring[2], ring[3], round);
    send(ring[3], ring[0], round + 1_000);
    send(ring[2], gallows[0], 5_000);
    for (i, w) in gallows.windows(2).enumerate() {
        send(w[0], w[1], 6_000 + 1_000 * i as i64);
    }
    let foot = node_at(&old, gallows[4]);
    flow.ground_room[foot] -= 10_000;
    flow.waiting[foot] -= 10_000;
    assert!(flow.waiting.iter().all(|&w| w == 0), "{:?}", flow.waiting);

    // Without the load the first is a voxel short, and so in turn is each one after it.
    cut(&mut g, load, load.map(|v| v + 1));
    let new = Structure::build(&g, &rules(1));
    let moved: Vec<u32> = (0..index(old.nodes.len()))
        .map(|i| match i.cmp(&index(node_at(&old, load))) {
            std::cmp::Ordering::Less => i,
            std::cmp::Ordering::Equal => GONE,
            std::cmp::Ordering::Greater => i - 1,
        })
        .collect();
    let mut again = Flow::new(&new, 10_000);
    again.carry(&flow, &moved);
    assert_eq!(
        again.waiting,
        vec![1_000; 9],
        "every voxel has its own weight back"
    );
    assert_eq!(again.room, again.limit);
    assert_eq!(again.ground_room, again.ground_limit);
    assert_eq!(again.run(&mut 100), Some(vec![false; 9]));
}

/// Steel rails joined by chalk rungs, the lower one on the ground, and a load on one end of the
/// upper one. A rung takes little, so the load has to go on to rungs farther and farther off.
fn rails(rungs: usize, load: usize) -> Grid {
    let mut g = empty([rungs * 2, 3 + load.div_ceil(4), 1], TENTH);
    fill(&mut g, 1, [0, 0, 0], [rungs * 2, 1, 1]);
    fill(&mut g, 1, [0, 2, 0], [rungs * 2, 3, 1]);
    for i in 0..rungs {
        fill(&mut g, 0, [i * 2, 1, 0], [i * 2 + 1, 2, 1]);
    }
    for i in 0..load {
        fill(&mut g, 1, [i % 4, 3 + i / 4, 0], [i % 4 + 1, 4 + i / 4, 1]);
    }
    g
}

fn rules_with(cell: usize, passes: u32) -> Rules {
    Rules {
        passes,
        ..rules(cell)
    }
}

#[test]
fn a_solve_that_takes_too_many_passes_says_so_and_a_later_one_ends_right() {
    // A rung passes on nine voxels besides itself, two of them rail: seven each for the load.
    // One over and it all comes down; at 80 % it does either way.
    let rungs = 60;
    for (load, falling) in [(rungs * 7, false), (rungs * 7 + 1, true)] {
        let g = rails(rungs, load);
        let mut free = Structure::build(&g, &rules(1));
        let whole = free.solve(100, 100);
        assert!(!whole.unfinished);
        assert_eq!(!whole.falls.is_empty(), falling);
        // Two rungs or so are as near as each other; the rest are a pass each.
        assert!(
            free.passes() as usize >= rungs - 5,
            "{} passes",
            free.passes()
        );

        for warn in [100, 80] {
            let whole = Structure::build(&g, &rules(1)).solve(100, warn);
            let mut s = Structure::build(&g, &rules_with(1, 7));
            let mut calls = 1;
            let mut out = s.solve(100, warn);
            assert!(out.unfinished, "seven passes are not enough");
            while out.unfinished {
                assert_eq!((out.falls.len(), out.strained.len()), (0, 0));
                assert_eq!(s.passes(), 7);
                out = s.solve(100, warn);
                calls += 1;
                assert!(calls < 100, "it never ends");
            }
            assert_eq!(out, whole, "load {load} warn {warn}");
        }

        // Cut while it is unfinished: what comes after is as from scratch.
        let mut s = Structure::build(&g, &rules_with(1, 7));
        let mut g = g;
        s.solve(100, 80);
        let (lo, hi) = ([rungs, 1, 0], [rungs + 1, 2, 1]);
        cut(&mut g, lo, hi);
        s.update(&g, lo, hi);
        let mut out = s.solve(100, 80);
        while out.unfinished {
            out = s.solve(100, 80);
        }
        assert_eq!(out, Structure::build(&g, &rules(1)).solve(100, 80));
    }
}

/// The nodes of a small grid and what each contact carries, worked out voxel by voxel from the
/// materials alone, with nothing taken from the solver.
struct Plain {
    /// By node, its voxels.
    members: Vec<Vec<[usize; 3]>>,
    weight: Vec<i64>,
    /// What node `a` can hand to node `b`, and to the ground.
    carries: Vec<Vec<i64>>,
    ground: Vec<i64>,
}

impl Plain {
    /// In thousandths of a voxel of a thousand kilograms a cubic metre, voxels a tenth of a
    /// metre: a face of limit L carries L / 100 of them, so 10 L.
    fn new(g: &Grid, r: &Rules, percent: i64) -> Plain {
        let limits = |m: Material| (m.compress, m.hang, m.shear);
        let of = |p: [usize; 3]| r.materials[usize::from(g.material(p[0], p[1], p[2]))];
        let filled = |p: [usize; 3]| g.get(p[0] as i64, p[1] as i64, p[2] as i64) != EMPTY;
        let mut all = Vec::new();
        for x in 0..g.nx {
            for y in 0..g.ny {
                for z in 0..g.nz {
                    if filled([x, y, z]) {
                        all.push([x, y, z]);
                    }
                }
            }
        }
        // Which axis two voxels are next to each other along.
        let beside = |p: [usize; 3], q: [usize; 3]| {
            let apart: Vec<usize> = (0..3).filter(|&a| p[a] != q[a]).collect();
            (apart.len() == 1 && p[apart[0]].abs_diff(q[apart[0]]) == 1).then(|| apart[0])
        };
        let mut members: Vec<Vec<[usize; 3]>> = Vec::new();
        for &p in &all {
            if members.iter().flatten().any(|&q| q == p) {
                continue;
            }
            let mut group = vec![p];
            while let Some(&more) = all.iter().find(|&&q| {
                !group.contains(&q)
                    && group.iter().any(|&o| {
                        beside(o, q).is_some()
                            && o.map(|v| v / r.cell) == q.map(|v| v / r.cell)
                            && limits(of(o)) == limits(of(q))
                    })
            }) {
                group.push(more);
            }
            members.push(group);
        }
        let n = members.len();
        let face = |limit: u32| i64::from(limit) * 10 * percent / 100;
        let mut carries = vec![vec![0; n]; n];
        let mut ground = vec![0; n];
        for a in 0..n {
            for &p in &members[a] {
                if p[1] == 0 {
                    ground[a] += face(of(p).compress);
                }
                for (b, others) in members.iter().enumerate().filter(|&(b, _)| b != a) {
                    for &q in others {
                        let (from, to) = (of(p), of(q));
                        carries[a][b] += match beside(p, q) {
                            None => 0,
                            Some(1) if q[1] < p[1] => face(from.compress.min(to.compress)),
                            Some(1) => face(from.hang.min(to.hang)),
                            Some(_) => face(from.shear.min(to.compress)),
                        };
                    }
                }
            }
        }
        let weight = members
            .iter()
            .map(|m| m.iter().map(|&p| i64::from(of(p).density)).sum())
            .collect();
        Plain {
            members,
            weight,
            carries,
            ground,
        }
    }

    /// Tries every set of nodes. The one that falls weighs most over what its contacts with the
    /// rest and the ground carry, and is the smallest that does. The voxels in it, sorted.
    fn falls(&self) -> Vec<[u32; 3]> {
        let n = self.members.len();
        let (mut best, mut chosen) = (0, 0u32);
        for set in 1u32..1 << n {
            let has = |i: usize| set >> i & 1 == 1;
            let mut over = 0;
            for a in (0..n).filter(|&a| has(a)) {
                over += self.weight[a] - self.ground[a];
                over -= (0..n)
                    .filter(|&b| !has(b))
                    .map(|b| self.carries[a][b])
                    .sum::<i64>();
            }
            if over > best || (over == best && set.count_ones() < chosen.count_ones()) {
                (best, chosen) = (over, set);
            }
        }
        let mut out: Vec<[u32; 3]> = (0..n)
            .filter(|&i| chosen >> i & 1 == 1)
            .flat_map(|i| self.members[i].iter().map(|p| p.map(index)))
            .collect();
        out.sort_unstable();
        out
    }
}

/// All voxels of the pieces, sorted, after checking what must hold for any list of pieces.
fn together(pieces: &[Piece]) -> Vec<[u32; 3]> {
    let mut owner = std::collections::BTreeMap::new();
    for (i, p) in pieces.iter().enumerate() {
        assert_eq!(p.cells().count(), p.voxels);
        for v in p.cells() {
            assert_eq!(
                owner.insert(v, i),
                None,
                "{v:?} is in two pieces or twice in one"
            );
        }
    }
    for (&v, &i) in &owner {
        for a in 0..3 {
            let mut next = v;
            next[a] += 1;
            if let Some(&j) = owner.get(&next) {
                assert_eq!(i, j, "pieces {i} and {j} touch at {v:?}");
            }
        }
    }
    owner.into_keys().collect()
}

#[test]
fn what_falls_is_what_trying_every_set_of_nodes_finds() {
    let mut random = Random(2026);
    let (mut tried, mut partly, mut creaked, mut several) = (0, 0, 0, 0);
    while tried < 1_000 {
        let size = [
            1 + random.below(4),
            2 + random.below(5),
            1 + random.below(4),
        ];
        let mut g = empty(size, TENTH);
        let full = 30 + random.below(50);
        for y in 0..size[1] {
            for z in 0..size[2] {
                for x in 0..size[0] {
                    if random.below(100) < full {
                        g.brush = u8::try_from(random.below(3)).unwrap();
                        g.set(x, y, z, 1);
                    }
                }
            }
        }
        // Limits in tens keep 80 % of a face a whole number, for both ways of working it out.
        let mut some = |most: usize| 10 * u32::try_from(random.below(most)).unwrap();
        let r = Rules {
            cell: 0,
            passes: PASSES,
            materials: (0..3)
                .map(|_| Material {
                    density: 100 + some(200),
                    compress: some(80),
                    hang: some(30),
                    shear: some(40),
                })
                .collect(),
        };
        let r = Rules {
            cell: 1 + random.below(4),
            ..r
        };
        let plain = Plain::new(&g, &r, 100);
        if plain.members.is_empty() || plain.members.len() > 13 {
            continue;
        }
        tried += 1;
        let out = Structure::build(&g, &r).solve(100, 80);
        let falls = plain.falls();
        assert_eq!(together(&out.falls), falls, "{r:?}");
        let mut both = together(&out.strained);
        assert!(both.iter().all(|v| falls.binary_search(v).is_err()));
        both.extend(&falls);
        both.sort_unstable();
        assert_eq!(both, Plain::new(&g, &r, 80).falls(), "at 80 % {r:?}");
        for p in out.falls.iter().chain(&out.strained) {
            weigh(&g, &r, p);
        }
        partly += usize::from(!falls.is_empty() && falls.len() < g.filled());
        creaked += usize::from(!out.strained.is_empty());
        several += usize::from(out.falls.len() > 1);
    }
    // Grids where all or nothing falls would prove little.
    println!("{partly} fell in part, {creaked} creaked, {several} in several pieces");
    assert!(partly > 200 && creaked > 50 && several > 50);
}

/// Adds a piece up again voxel by voxel, for voxels a tenth of a metre wide.
fn weigh(g: &Grid, r: &Rules, p: &Piece) {
    let (mut grams, mut moment) = (0, [0; 3]);
    for v in p.cells() {
        let at = v.map(|v| v as usize);
        let weight = u64::from(r.materials[usize::from(g.material(at[0], at[1], at[2]))].density);
        grams += weight;
        for a in 0..3 {
            // A voxel's middle is 50 mm in from its low side.
            moment[a] += weight * (u64::from(v[a]) * 100 + 50);
        }
    }
    assert_eq!(p.grams, grams);
    assert_eq!(p.centre_mm, moment.map(|m| m / grams));
}

#[test]
fn the_middle_of_a_piece_leans_to_its_heavy_end() {
    let mut r = rules(4);
    r.materials[1].density = 3000;
    // One voxel of 1 kg with its middle at 150 mm, one of 3 kg at 250: three quarters over.
    let mut g = empty([6, 4, 4], TENTH);
    fill(&mut g, 0, [1, 2, 1], [2, 3, 2]);
    fill(&mut g, 1, [2, 2, 1], [3, 3, 2]);
    let out = Structure::build(&g, &r).solve(100, 80);
    assert_eq!(out.falls.len(), 1);
    assert_eq!(out.falls[0].grams, 4_000);
    assert_eq!(out.falls[0].centre_mm, [225, 250, 150]);
    // The same across a coarse cell's edge, 1 kg at 350 and 3 kg at 450.
    let mut g = empty([6, 4, 4], TENTH);
    fill(&mut g, 0, [3, 2, 1], [4, 3, 2]);
    fill(&mut g, 1, [4, 2, 1], [5, 3, 2]);
    let out = Structure::build(&g, &r).solve(100, 80);
    assert_eq!(out.falls[0].centre_mm, [425, 250, 150]);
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
    let glass = m(120, 1_000, 500, 100);
    let brick = |density| m(density, 160_000, 500, 1_250);
    vec![
        m(1000, 60_000, 4_000, 4_000),
        m(350, 40_000, 10_000, 1_400),
        glass,
        glass,
        glass,
        m(150, 1_000, 500, 120),
        m(250, 60_000, 20_000, 750),
        brick(1900),
        m(2400, 400_000, 20_000, 7_000),
        brick(1800),
        glass,
        m(500, 4_000, 1_000, 1_500),
        m(2400, 160_000, 500, 1_600),
        m(2400, 160_000, 5_000, 9_000),
        m(350, 20_000, 2_000, 525),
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
    /// Bare brick walls and concrete floors. The generator makes none: it plasters every room.
    Brick,
    /// Closer to what the apartment generator marks today: brick with a plaster skin inside,
    /// the flats' floors a voxel of wood on one of plaster, the stairwells' brick on plaster.
    AsMade,
    /// The same with concrete stairwell floors, and concrete under the flats' wooden ones.
    Mended,
    /// Mended, with render in place of the brick: heavier walls.
    Rendered,
    /// Concrete all through.
    Panel,
}

/// Five floors, two stairwells with a flat either side, 0.3 m walls, windows and stairs.
fn building(kind: Kind, partitions: bool) -> Grid {
    let mut g = empty([217, 89, 144], 0.15);
    let wall = match kind {
        Kind::Panel => CONCRETE,
        Kind::Rendered => PLASTER,
        _ => BRICK,
    };
    let skin = match kind {
        Kind::AsMade | Kind::Mended | Kind::Rendered => PLASTER,
        Kind::Brick | Kind::Panel => wall,
    };
    let top = PLINTH + STOREY * FLOORS;
    fill(&mut g, wall, [X[0], 0, Z[0]], [X[1], top, Z[1]]);
    fill(&mut g, CONCRETE, [X[0], 0, Z[0]], [X[1], PLINTH, Z[1]]);
    let lines = LINES.map(|x| x + X[0]);
    for storey in 0..FLOORS {
        let y = PLINTH + storey * STOREY;
        for (room, w) in lines.windows(2).enumerate() {
            let stairwell = room % 3 == 1;
            let (ceiling, floor) = match kind {
                Kind::AsMade if stairwell => (PLASTER, BRICK),
                Kind::AsMade => (PLASTER, WOOD),
                Kind::Mended | Kind::Rendered if !stairwell => (CONCRETE, WOOD),
                _ => (CONCRETE, CONCRETE),
            };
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
            if stairwell {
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
            if !stairwell {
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
        passes: PASSES,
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

const KINDS: [Kind; 4] = [Kind::Brick, Kind::Mended, Kind::Rendered, Kind::Panel];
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
fn floors_as_the_generator_marks_them_today_are_too_weak() {
    let mut s = Structure::build(&building(Kind::AsMade, true), &city_rules());
    let out = s.solve(100, 80);
    let mut weak = together(&out.falls);
    weak.extend(together(&out.strained));
    let floor = index(PLINTH + STOREY - 1);
    for (what, x, z) in [("a flat's floor", 72, 15), ("a landing", 52, 50)] {
        let at = [index(X[0] + x), floor, index(Z[0] + z)];
        assert!(weak.contains(&at), "{what} neither falls nor creaks");
    }
}

#[test]
fn one_missing_window_pier_brings_no_building_down() {
    for kind in KINDS {
        let (mut g, mut s) = standing(kind);
        let at = X[0] + 14;
        change(
            &mut g,
            &mut s,
            [at, GROUND[0], Z[0]],
            [at + 12, GROUND[1], Z[0] + 2],
        );
        let falls = s.solve(100, 80).falls;
        if kind == Kind::Brick {
            // Bare brick loses the strip of wall over the pier, window to window, no more.
            assert!(falls.iter().all(|p| {
                p.lo[0] >= index(at - 8) && p.hi[0] <= index(at + 20) && p.hi[2] <= index(Z[0] + 8)
            }));
        } else {
            assert_eq!(voxels(&falls), 0, "{kind:?}");
        }
    }
}

#[test]
fn a_front_with_most_of_its_ground_floor_gone_comes_down_and_the_back_stays() {
    // Not the concrete one: its front is a beam that holds itself up between the cross walls.
    for kind in [Kind::Brick, Kind::Mended, Kind::Rendered] {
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
    for kind in KINDS {
        let (mut g, mut s) = standing(kind);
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
            assert_eq!(together(&out.falls).len(), voxels(&out.falls));
            fell += voxels(&out.falls);
            for p in &out.falls {
                for [x, y, z] in p.cells() {
                    g.set(x as usize, y as usize, z as usize, EMPTY);
                }
                s.update(&g, p.lo.map(|v| v as usize), p.hi.map(|v| v as usize));
            }
            assert_eq!(voxels(&s.solve(100, 80).falls), 0, "{kind:?}");
            assert!(spikes(&s) <= thin, "{kind:?}: the tear left a spike");
        }
        // Concrete all through may well shrug forty blasts off.
        assert!(kind == Kind::Panel || fell > 1_000, "{kind:?}: {fell} fell");
    }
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
            passes: PASSES,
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
const FALL_HASH: u64 = 0x92df_c311_c184_95ad;

#[test]
fn updating_with_a_grid_of_another_size_or_voxel_reads_it_whole() {
    let mut s = Structure::build(&empty([4, 4, 4], TENTH), &rules(4));
    let mut g = empty([9, 9, 9], TENTH);
    fill(&mut g, 0, [2, 3, 1], [6, 5, 7]);
    s.update(&g, [0; 3], [1; 3]);
    let p = &s.solve(100, 80).falls[0];
    assert_eq!((p.voxels, p.grams), (48, 48_000));
    // The same cells, twice as big: eight times the weight, twice as far along.
    g.voxel = 0.2;
    s.update(&g, [0; 3], [1; 3]);
    let p = &s.solve(100, 80).falls[0];
    assert_eq!((p.voxels, p.grams), (48, 384_000));
    assert_eq!(p.centre_mm, [800, 800, 800]);
    for voxel in [f32::NAN, f32::INFINITY, 0.0, -1.0] {
        g.voxel = voxel;
        s.update(&g, [0; 3], [1; 3]);
        assert_eq!(s.voxel_um, micrometres(voxel));
        assert_eq!(s.solve(100, 80).falls[0].voxels, 48);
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
        let mut most = s.passes();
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
            most = most.max(s.passes());
        }
        one.sort_unstable();
        println!(
            "  one hole: middle {:?}, worst of 200 {:?}, most passes {most}",
            one[100], one[199]
        );
        most = 0;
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
            most = most.max(s.passes());
        }
        many.sort_unstable();
        println!(
            "  60 holes along one front, a hole: middle {:?}, worst {:?}, most passes {most}",
            many[30], many[59]
        );
        let (x, z, [y0, y1]) = (X, Z, GROUND);
        for (name, lo, hi) in [
            ("a pier", [x[0] + 14, y0, z[0]], [x[0] + 26, y1, z[0] + 2]),
            (
                "three quarters of a front",
                [x[0], y0, z[0]],
                [x[0] + 156, y1, z[0] + 2],
            ),
            ("a whole side", [x[0], y0, z[0]], [x[1], y1, z[0] + 40]),
            ("half the length", [x[0], y0, z[0]], [x[0] + 104, y1, z[1]]),
            ("all but a corner", [x[0] + 20, y0, z[0]], [x[1], y1, z[1]]),
            ("the whole ground floor", [x[0], y0, z[0]], [x[1], y1, z[1]]),
        ] {
            let (mut g, mut s) = standing(kind);
            let t = Instant::now();
            change(&mut g, &mut s, lo, hi);
            let out = s.solve(100, 80);
            println!(
                "  {name} gone: {:?}, {} passes, {} voxels fall",
                t.elapsed(),
                s.passes(),
                voxels(&out.falls)
            );
        }
    }
    // Past anything a building asks for: a loft of solid brick, and long rails.
    let g = with_roof(&building(Kind::Mended, true), false);
    let mut s = Structure::build(&g, &city_rules());
    let t = Instant::now();
    s.solve(100, 80);
    println!("solid loft: {:?}, {} passes", t.elapsed(), s.passes());
    for rungs in [125, 250, 500] {
        let mut r = rules_with(1, u32::MAX);
        // The upper rail itself must not be what gives way.
        r.materials[1].compress = MAX_LIMIT;
        r.materials[1].shear = MAX_LIMIT;
        let mut s = Structure::build(&rails(rungs, rungs * 7), &r);
        let t = Instant::now();
        s.solve(100, 100);
        println!("{rungs} rungs: {:?}, {} passes", t.elapsed(), s.passes());
    }
}
