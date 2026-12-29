//! Rubble piled up where a building came down: how high it lies in each cell of a grid seen
//! from above. The server works it out and sends the heights; nobody else has to.

use crate::{EMPTY, Grid, hash};

/// Cell side in millimetres.
pub const CELL: i32 = 300;
/// Millimetres to each step of a sent height, and the height step 1 stands for.
pub const STEP: i32 = 25;
pub const LOWEST: i32 = -500;
/// What stands higher than this over the street stops rubble; what is lower it lies on.
const WALL: i32 = 1_800;
/// How far out of the house, and past its ends, rubble may lie.
const OUT: i32 = 6_000;
const PAST_ENDS: i32 = 3_000;
/// One load, in millimetres on a cell.
const LOAD: i32 = 220;
/// Rubble holds a slope of so much a cell, less in some places than others.
const SLOPES: (i32, i32) = (90, 170);
/// The same onto bare ground: its foot runs out thin.
const FOOT: i32 = 40;
const MOST_ROUNDS: usize = 400;
/// How far its edge sinks, millimetres, and how far under the street that needs to be: any
/// deeper makes the first step up it too steep to walk.
const EDGE: i32 = 250;
const JUST_UNDER: i32 = -30;
/// Rubble higher than this at its edge has a wall there: in the open it would have slid.
const TOE: i32 = 300;
/// Most a corner of the surface rises over the next. Less than 45 degrees, the steepest a
/// character walks up, also across a cell.
const CLIMB: i32 = 200;
const UNDERGROUND: i32 = -3_000;
/// Voxels drawn down from the surface: nobody sees further in.
const DEEP: usize = 6;

/// Heights of rubble over a rectangle of cells whose lowest corner is at `at` (x, z, model
/// space, millimetres). 0 is no rubble, otherwise `LOWEST + STEP * n`.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Heap {
    pub at: [i32; 2],
    pub nx: usize,
    pub nz: usize,
    pub tops: Vec<u8>,
}

/// Rubble let go over a place (x, z, millimetres), thrown up to `reach` that way along z.
#[derive(Clone, Copy, Debug)]
pub struct Tip {
    pub at: [i32; 2],
    pub litres: u32,
    pub reach: i32,
}

impl Heap {
    /// Millimetres, or none where nothing lies.
    pub fn top(&self, x: usize, z: usize) -> Option<i32> {
        match self.tops.get(z * self.nx + x) {
            None | Some(0) => None,
            Some(&n) => Some(LOWEST + STEP * i32::from(n)),
        }
    }

    /// How high the corner shared by cells (x - 1, z - 1) and (x, z) is: what lies round it on
    /// average, sinking under the ground at the edge, unless it leans on a wall there.
    fn corner(&self, x: usize, z: usize) -> Option<i32> {
        let beside = [(1, 1), (0, 1), (1, 0), (0, 0)].map(|(i, k)| {
            let (x, z) = (x.checked_sub(i)?, z.checked_sub(k)?);
            (x < self.nx).then(|| self.top(x, z))?
        });
        let there: Vec<i32> = beside.into_iter().flatten().collect();
        let lowest = there.iter().min()?;
        Some(if there.len() == 4 || *lowest > TOE {
            there.iter().sum::<i32>() / there.len() as i32
        } else {
            (lowest - EDGE).max(JUST_UNDER.min(*lowest))
        })
    }

    /// Every corner, a row of `nx + 1` along x after another, none of them more than `CLIMB`
    /// over the next: whatever falls, someone on foot gets up it.
    fn corners(&self) -> Vec<i32> {
        if self.tops.is_empty() {
            return Vec::new();
        }
        let wide = self.nx + 1;
        let mut out: Vec<i32> = (0..=self.nz)
            .flat_map(|z| (0..wide).map(move |x| (x, z)))
            .map(|(x, z)| self.corner(x, z).unwrap_or(UNDERGROUND))
            .collect();
        let lower = |out: &mut [i32], i: usize, by: usize| {
            if out[by] > UNDERGROUND {
                out[i] = out[i].min(out[by] + CLIMB);
            }
        };
        // Once from each end reaches everything, as distances along a grid do.
        for i in 0..out.len() {
            if i % wide > 0 {
                lower(&mut out, i, i - 1);
            }
            if i >= wide {
                lower(&mut out, i, i - wide);
            }
        }
        for i in (0..out.len()).rev() {
            if i % wide + 1 < wide {
                lower(&mut out, i, i + 1);
            }
            if i + wide < out.len() {
                lower(&mut out, i, i + wide);
            }
        }
        out
    }

    /// How high each corner of its cells is, a row of `nx + 1` along x after another, in
    /// metres. Where nothing lies it is far underground, so the surface has no open edge.
    pub fn heights(&self) -> Vec<f32> {
        let metres = |mm: i32| mm as f32 / 1000.0;
        self.corners().into_iter().map(metres).collect()
    }

    /// The heap in voxels of (material, colour) picked from `made_of`, and where the grid's
    /// origin sits in the space of `at`. None when it is empty.
    pub fn voxels(&self, made_of: &[(u8, u32)], voxel: f32, seed: u32) -> Option<(Grid, [f32; 3])> {
        let highest = self.tops.iter().max().filter(|&&n| n > 0)?;
        if made_of.is_empty() {
            return None;
        }
        let corners = self.corners();
        let metres = |mm: i32| mm as f32 / 1000.0;
        let tall = metres(STEP * i32::from(*highest)) + 2.0 * voxel;
        let size = [self.nx, self.nz].map(|n| metres(n as i32 * CELL));
        let mut g = Grid::new([size[0], tall, size[1]], voxel);
        for z in 0..g.nz {
            for x in 0..g.nx {
                let place = [x, z].map(|v| (v as f32 + 0.5) * voxel / metres(CELL));
                let (i, k) = (place[0] as usize, place[1] as usize);
                if i >= self.nx || k >= self.nz || self.top(i, k).is_none() {
                    continue;
                }
                let (u, v) = (place[0] - i as f32, place[1] - k as f32);
                let at = |a: usize, b: usize| {
                    corners[(k + b) * (self.nx + 1) + i + a].max(LOWEST) as f32
                };
                let across = |b: usize| at(0, b) * (1.0 - u) + at(1, b) * u;
                let top = (across(0) * (1.0 - v) + across(1) * v - LOWEST as f32) / 1000.0 / voxel;
                let rough = hash(x as u32 / 2, 7, z as u32 / 2, seed) * 2.4 - 1.2;
                let to = (top + rough).round().clamp(0.0, g.ny as f32) as usize;
                for y in to.saturating_sub(DEEP)..to {
                    // Clumps two voxels long, as broken brickwork comes.
                    let of = |s: u32| hash((x as u32 + y as u32) / 2, y as u32, z as u32, seed + s);
                    let (material, colour) =
                        made_of[(of(1) * made_of.len() as f32) as usize % made_of.len()];
                    let shade = 0.72 + 0.34 * of(2);
                    let index = g.index(x, y, z);
                    g.cells[index] = shaded(colour, shade);
                    g.materials[index] = material;
                }
            }
        }
        let at = [
            metres(self.at[0]) + size[0] / 2.0,
            metres(LOWEST),
            metres(self.at[1]) + size[1] / 2.0,
        ];
        Some((g, at))
    }

    fn top_at(&self, at: [i32; 2]) -> Option<i32> {
        let x = usize::try_from(at[0].saturating_sub(self.at[0]).div_euclid(CELL)).ok()?;
        let z = usize::try_from(at[1].saturating_sub(self.at[1]).div_euclid(CELL)).ok()?;
        (x < self.nx && z < self.nz).then(|| self.top(x, z))?
    }
}

fn shaded(colour: u32, by: f32) -> u32 {
    let part = |shift: u32| {
        let v = (colour >> shift & 0xFF) as f32 * by;
        (v.clamp(0.0, 255.0) as u32) << shift
    };
    part(0) | part(8) | part(16) | (colour & 0xFF00_0000)
}

struct Field {
    at: [i32; 2],
    nx: usize,
    nz: usize,
    /// What rubble lies on, none where a wall is.
    ground: Vec<Option<i32>>,
    /// How much lies there.
    lies: Vec<i32>,
}

impl Field {
    fn new(house: &Grid, others: &[[i32; 4]]) -> Field {
        let mm = |v: f32| (v * 1000.0).round() as i32;
        let corner = house.corner();
        let voxel = mm(house.voxel);
        let low = [mm(corner[0]) - PAST_ENDS, mm(corner[2]) - OUT];
        let long = |cells: usize, more: i32| ((cells as i32 * voxel + 2 * more) / CELL) as usize;
        let (nx, nz) = (long(house.nx, PAST_ENDS), long(house.nz, OUT));
        let base = mm(corner[1]);
        let from = i64::from((WALL - base) / voxel);
        let mut ground = Vec::with_capacity(nx * nz);
        for z in 0..nz as i32 {
            for x in 0..nx as i32 {
                let cell = |i: i32, a: usize, c: f32| {
                    i64::from((low[a] + i * CELL + CELL / 2 - mm(c)).div_euclid(voxel))
                };
                let (i, k) = (cell(x, 0, corner[0]), cell(z, 1, corner[2]));
                let filled = |y: &i64| house.get(i, *y, k) != EMPTY;
                let [px, pz] = [low[0] + x * CELL + CELL / 2, low[1] + z * CELL + CELL / 2];
                let taken = |o: &[i32; 4]| px >= o[0] && pz >= o[1] && px < o[2] && pz < o[3];
                ground.push(if filled(&from) || others.iter().any(taken) {
                    None
                } else {
                    let top = (0..from).rev().find(filled);
                    Some(top.map_or(0, |y| (base + (y as i32 + 1) * voxel).max(0)))
                });
            }
        }
        Field {
            at: low,
            nx,
            nz,
            lies: vec![0; ground.len()],
            ground,
        }
    }

    fn cell(&self, at: [i32; 2]) -> Option<usize> {
        let x = usize::try_from(at[0].saturating_sub(self.at[0]).div_euclid(CELL)).ok()?;
        let z = usize::try_from(at[1].saturating_sub(self.at[1]).div_euclid(CELL)).ok()?;
        (x < self.nx && z < self.nz).then_some(z * self.nx + x)
    }

    /// What slides past the edge of the field is swept away, so the heap ends low there.
    fn sweep_edges(&mut self) {
        let (nx, nz) = (self.nx, self.nz);
        for (i, lies) in self.lies.iter_mut().enumerate() {
            let (x, z) = (i % nx, i / nx);
            if x == 0 || z == 0 || x + 1 == nx || z + 1 == nz {
                *lies = 0;
            }
        }
    }

    /// Slides what is too steep down to its neighbours until it holds.
    fn settle(&mut self, seed: u32) {
        let (nx, nz) = (self.nx, self.nz);
        for _ in 0..MOST_ROUNDS {
            let mut slid = false;
            self.sweep_edges();
            for z in 0..nz {
                for x in 0..nx {
                    let i = z * nx + x;
                    let Some(ground) = self.ground[i] else {
                        continue;
                    };
                    let rough = hash(x as u32, 0, z as u32, seed);
                    let holds = SLOPES.0 + ((SLOPES.1 - SLOPES.0) as f32 * rough) as i32;
                    let beside = [
                        (x > 0).then(|| i - 1),
                        (x + 1 < nx).then(|| i + 1),
                        (z > 0).then(|| i - nx),
                        (z + 1 < nz).then(|| i + nx),
                    ];
                    for j in beside.into_iter().flatten() {
                        let Some(other) = self.ground[j] else {
                            continue;
                        };
                        let holds = if self.lies[j] < STEP {
                            FOOT.min(holds)
                        } else {
                            holds
                        };
                        let steep = ground + self.lies[i] - other - self.lies[j] - holds;
                        let slides = (steep / 2).min(self.lies[i]);
                        if slides > STEP {
                            self.lies[i] -= slides;
                            self.lies[j] += slides;
                            slid = true;
                        }
                    }
                }
            }
            if !slid {
                return;
            }
        }
    }

    /// Only the part something lies in.
    fn heap(&self) -> Heap {
        let lying = |x: usize, z: usize| self.lies[z * self.nx + x] >= STEP;
        let cells = (0..self.nz).flat_map(|z| (0..self.nx).map(move |x| (x, z)));
        let (mut lo, mut hi) = ([usize::MAX; 2], [0; 2]);
        for (x, z) in cells.filter(|&(x, z)| lying(x, z)) {
            lo = [lo[0].min(x), lo[1].min(z)];
            hi = [hi[0].max(x + 1), hi[1].max(z + 1)];
        }
        if hi[0] == 0 {
            return Heap::default();
        }
        let mut tops = Vec::with_capacity((hi[0] - lo[0]) * (hi[1] - lo[1]));
        for z in lo[1]..hi[1] {
            for x in lo[0]..hi[0] {
                let i = z * self.nx + x;
                tops.push(match self.ground[i] {
                    Some(ground) if lying(x, z) => {
                        ((ground + self.lies[i] - LOWEST) / STEP).clamp(1, 255) as u8
                    }
                    _ => 0,
                });
            }
        }
        Heap {
            at: [0, 1].map(|a| self.at[a] + lo[a] as i32 * CELL),
            nx: hi[0] - lo[0],
            nz: hi[1] - lo[1],
            tops,
        }
    }
}

/// The heap round `house` once `tips` have come down on `before`. `others` are the houses round
/// it, from above: lowest x and z, then highest, in millimetres of its space.
pub fn pile(house: &Grid, others: &[[i32; 4]], before: &Heap, tips: &[Tip], seed: u32) -> Heap {
    let mut field = Field::new(house, others);
    for z in 0..field.nz {
        for x in 0..field.nx {
            let i = z * field.nx + x;
            let middle = [
                field.at[0] + x as i32 * CELL + CELL / 2,
                field.at[1] + z as i32 * CELL + CELL / 2,
            ];
            if let (Some(ground), Some(top)) = (field.ground[i], before.top_at(middle)) {
                field.lies[i] = (top - ground).max(0);
            }
        }
    }
    // Millimetres a litre stands on one cell.
    let per_litre = 1_000_000 / (CELL * CELL);
    for (n, tip) in tips.iter().enumerate() {
        let mut left = i32::try_from(tip.litres).unwrap_or(i32::MAX / per_litre) * per_litre;
        let mut load = 0;
        while left > 0 {
            let far = hash(n as u32, load, 0, seed);
            // Nearer more often than far.
            let out = (tip.reach as f32 * far * far) as i32;
            let there = field.cell([tip.at[0], tip.at[1] + out]);
            if let Some(i) = there.filter(|&i| field.ground[i].is_some()) {
                field.lies[i] += left.min(LOAD);
            }
            left -= LOAD;
            load += 1;
        }
    }
    field.settle(seed);
    field.heap()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Op, Paint};

    /// A house with a front wall to one side of a gap.
    fn house() -> Grid {
        let mut g = Grid::new([12.0, 6.0, 8.0], 0.15);
        let fill = || Op::Fill(Paint::solid(0x80_80_80));
        g.fill_box([-6.0, 0.0, -4.0], [0.0, 6.0, -3.7], fill());
        g
    }

    fn tips(litres: u32) -> Vec<Tip> {
        (0..10)
            .map(|i| Tip {
                at: [300 + i * 500, -3_900],
                litres,
                reach: -3_000,
            })
            .collect()
    }

    fn litres(heap: &Heap) -> i32 {
        let tall: i32 = (0..heap.nz)
            .flat_map(|z| (0..heap.nx).map(move |x| (x, z)))
            .filter_map(|(x, z)| heap.top(x, z))
            .sum();
        tall * CELL / 1000 * CELL / 1000
    }

    #[test]
    fn what_falls_lies_there_and_more_of_it_lies_higher() {
        let one = pile(&house(), &[], &Heap::default(), &tips(1_500), 3);
        let all = litres(&one);
        assert!((12_000..16_500).contains(&all), "{all} litres");
        let two = pile(&house(), &[], &one, &tips(1_500), 4);
        assert!(litres(&two) > all * 17 / 10, "{} litres", litres(&two));
        let tallest = |h: &Heap| h.tops.iter().max().copied().unwrap_or(0);
        assert!(tallest(&two) > tallest(&one));
    }

    #[test]
    fn no_step_in_it_is_too_steep_to_climb() {
        let heap = pile(&house(), &[], &Heap::default(), &tips(3_000), 5);
        for z in 0..heap.nz {
            for x in 0..heap.nx {
                for (i, k) in [(x + 1, z), (x, z + 1)] {
                    let other = (i < heap.nx).then(|| heap.top(i, k)).flatten();
                    if let (Some(a), Some(b)) = (heap.top(x, z), other) {
                        assert!((a - b).abs() <= SLOPES.1 + 3 * STEP, "{a} beside {b}");
                    }
                }
            }
        }
    }

    #[test]
    fn its_voxels_reach_as_high_as_its_surface() {
        let heap = pile(&house(), &[], &Heap::default(), &tips(3_000), 5);
        let heights = heap.heights();
        assert_eq!(heights.len(), (heap.nx + 1) * (heap.nz + 1));
        let highest = heights.iter().copied().fold(f32::MIN, f32::max);
        let made = heap.voxels(&[(3, 0x40_50_60)], 0.15, 1);
        let (grid, at) = made.expect("something lies there");
        assert!((grid.corner()[0] + at[0] - heap.at[0] as f32 / 1000.0).abs() < 0.01);
        let row = grid.nx * grid.nz;
        let filled = |y: &usize| (0..row).any(|i| grid.cells[y * row + i] != EMPTY);
        let tallest = (0..grid.ny).rev().find(filled).expect("filled");
        let top = grid.corner()[1] + at[1] + (tallest + 1) as f32 * 0.15;
        assert!((top - highest).abs() < 0.35, "{top} against {highest}");
    }

    #[test]
    fn it_ends_low_however_much_falls() {
        let mut heap = Heap::default();
        for seed in 0..4 {
            heap = pile(&house(), &[], &heap, &tips(9_000), seed);
        }
        let border = |x: usize, z: usize| x == 0 || z == 0 || x + 1 == heap.nx || z + 1 == heap.nz;
        for z in 0..heap.nz {
            for x in 0..heap.nx {
                if let Some(top) = heap.top(x, z).filter(|_| border(x, z)) {
                    assert!(top <= SLOPES.1 + 2 * STEP, "{top} at the border");
                }
            }
        }
    }

    /// The steepest of the surface's triangles above the street, in thousandths (1000: 45
    /// degrees), and the highest its edge starts over the street, in millimetres.
    fn steepest(heap: &Heap) -> (i32, i32) {
        let heights = heap.heights();
        let wide = heap.nx + 1;
        let (mut steep, mut lip) = (0.0_f32, i32::MIN);
        for z in 0..heap.nz {
            for x in 0..heap.nx {
                // Beside the wall that stands nobody walks.
                let [px, pz] = [x, z].map(|v| v as i32 * CELL);
                if heap.at[0] + px < CELL && (heap.at[1] + pz + 3_850).abs() < 3 * CELL {
                    continue;
                }
                let at = |i: usize, k: usize| heights[(z + k) * wide + x + i];
                let [a, b, c, d] = [at(0, 0), at(1, 0), at(0, 1), at(1, 1)];
                for [side, one, two] in [[a, b, c], [d, c, b]] {
                    if side.max(one).max(two) > 0.0 && side.min(one).min(two) > -1.0 {
                        let up = (one - side).hypot(two - side) / (CELL as f32 / 1000.0);
                        steep = steep.max(up);
                    }
                }
            }
        }
        for x in 0..heap.nx {
            if let Some(z) = (0..heap.nz).find(|&z| heap.top(x, z).is_some()) {
                lip = lip.max((heights[z * wide + x] * 1000.0) as i32);
            }
        }
        ((steep * 1000.0) as i32, lip)
    }

    #[test]
    fn someone_on_foot_gets_up_it_from_the_street() {
        let mut worst = (0, i32::MIN);
        for seed in 0..200 {
            let once = pile(&house(), &[], &Heap::default(), &tips(1_500), seed);
            let twice = pile(&house(), &[], &once, &tips(2_500), seed);
            for heap in [once, twice] {
                let (steep, lip) = steepest(&heap);
                worst = (worst.0.max(steep), worst.1.max(lip));
            }
        }
        // 45 degrees is the steepest a character walks up, and a rounded foot takes a low lip.
        assert!(worst.0 < 1_000 && worst.1 <= 60, "{worst:?}");
    }

    #[test]
    fn it_does_not_go_into_the_house_next_door() {
        let next_door = [2_000, -9_000, 9_000, 4_000];
        let heap = pile(&house(), &[next_door], &Heap::default(), &tips(3_000), 5);
        assert!(heap.top_at([600, -4_500]).is_some());
        for x in [2_300, 3_000, 4_000] {
            assert_eq!(heap.top_at([x, -4_500]), None);
        }
    }

    #[test]
    fn walls_that_stand_hold_it_back() {
        let heap = pile(&house(), &[], &Heap::default(), &tips(3_000), 5);
        assert!(heap.top_at([600, -3_900]).is_some());
        assert_eq!(heap.top_at([-600, -3_850]), None);
    }

    #[test]
    fn nothing_that_falls_leaves_nothing() {
        assert_eq!(
            pile(&house(), &[], &Heap::default(), &[], 1),
            Heap::default()
        );
    }
}
