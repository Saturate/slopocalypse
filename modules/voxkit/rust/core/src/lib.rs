//! Voxel models made by code: a grid of coloured cells filled with shapes given in metres,
//! and a greedy mesher that turns it into as few quads as possible. Each filled cell also
//! carries a material index (wood, glass, concrete...), which decides how it takes hits; the
//! names and rules behind the indices live in the voxkit materials data file.
//!
//! Model space: x and z are centred on the grid, y starts at 0, so a model stands on the
//! ground at its origin. Each model picks its own voxel size (a gun wants centimetres, a
//! wall a decimetre or more).

pub mod edits;
pub mod falls;
pub mod heap;
pub mod heightfield;
pub mod support;
pub mod ways;

use std::collections::BTreeMap;
use std::ops::Range;

/// A cell's colour as 0xRRGGBB; `EMPTY` is air.
pub type Colour = u32;
pub const EMPTY: Colour = u32::MAX;

#[derive(Debug, Clone)]
pub struct Grid {
    pub nx: usize,
    pub ny: usize,
    pub nz: usize,
    pub voxel: f32,
    cells: Vec<Colour>,
    /// Material index per cell, 0 ("default") for air and for models that never set one.
    materials: Vec<u8>,
    /// Material that fills write into the cells they fill.
    pub brush: u8,
    /// Materials drawn see-through (glass): the normal mesh treats their cells as air, and a
    /// second "clear" mesh holds only them.
    clear: [bool; 256],
    /// Chunks per axis, and which chunks changed since they were last meshed.
    chunks: [usize; 3],
    dirty: Vec<bool>,
    /// Each chunk's last mesh (normal, see-through), kept so the section round an edit can
    /// be joined again without meshing its unchanged chunks. Only for sections edited after
    /// their first draw (`kept`): most models are never edited, and keeping every chunk's
    /// mesh would double what they cost in memory.
    meshed: Vec<(Mesh, Mesh)>,
    /// Section side in chunks (`set_section`), and per section whether it has been drawn
    /// once and whether its chunks' meshes are kept.
    section: usize,
    built: Vec<bool>,
    kept: Vec<bool>,
    /// A section part-way through its first draw (`remesh_some`).
    partial: Option<Partial>,
    /// Darken face corners by how many cells crowd them (see `corner_level`).
    pub corners: bool,
    /// The box round every cell changed since `take_touched`, `hi` exclusive.
    touched: Option<([usize; 3], [usize; 3])>,
}

/// One piece of a `Grid::fracture`: its cells as their own grid, where that grid's origin sits
/// in the source model, and the filled cells' bounds in its own space.
pub struct Fragment {
    pub grid: Grid,
    pub offset: [f32; 3],
    pub lo: [f32; 3],
    pub hi: [f32; 3],
}

/// Chunk side in cells: each chunk meshes on its own, so an edit rebuilds only the chunks it
/// touched.
pub const CHUNK: usize = 16;
/// Default section side in chunks: what gets drawn is one mesh per section
/// (`remesh_dirty_sections`), so a building is a handful of instances instead of hundreds.
/// Models that get shot at use smaller sections (`set_section`): an edit re-joins its whole
/// section, and a big one costs milliseconds per bullet hole.
pub const SECTION: usize = 4;
/// Largest section side a model may ask for.
pub const MAX_SECTION: usize = 8;

/// Largest grid side in cells, so a typo in a parameter can't ask for gigabytes.
pub const MAX_SIDE: usize = 1024;
/// Largest cell count (about 64 MB of colours).
pub const MAX_CELLS: usize = 16 * 1024 * 1024;

#[derive(Debug, Default, Clone, PartialEq)]
pub struct Mesh {
    pub positions: Vec<[f32; 3]>,
    pub normals: Vec<[f32; 3]>,
    pub colours: Vec<Colour>,
    /// Per vertex, how open its corner is: 0 (tucked into an inside corner) to 3 (nothing
    /// crowding it). `OPEN` everywhere when corner shading is off.
    pub shade: Vec<u8>,
    pub indices: Vec<u32>,
}

/// Corner level of a vertex nothing crowds.
pub const OPEN: u8 = 3;

impl Mesh {
    pub fn quad_count(&self) -> usize {
        self.indices.len() / 6
    }

    /// Gives back the spare capacity pushing left behind, for meshes that are kept.
    pub fn shrink(&mut self) {
        self.positions.shrink_to_fit();
        self.normals.shrink_to_fit();
        self.colours.shrink_to_fit();
        self.shade.shrink_to_fit();
        self.indices.shrink_to_fit();
    }

    /// Bends a straight mesh along a curve given as rows: the vertices whose z rounds to row
    /// `r` (z = `start` + r * `step`, clamped to the rows given) move to `centres[r]` plus their
    /// x times `acrosses[r]` (the curve's sideways direction there, in x and z) and their y up.
    /// Normals turn with their row's direction, so lighting stays right on a bend. A road piece
    /// has tens of thousands of vertices: this is the hot part of building one.
    pub fn bend_rows(
        &mut self,
        start: f32,
        step: f32,
        centres: &[[f32; 3]],
        acrosses: &[[f32; 2]],
    ) {
        let rows = centres.len().min(acrosses.len());
        if rows == 0 || step <= 0.0 {
            return;
        }
        debug_assert_eq!(self.positions.len(), self.normals.len());
        let row_of =
            |z: f32| -> usize { (((z - start) / step).round().max(0.0) as usize).min(rows - 1) };
        for (p, n) in self.positions.iter_mut().zip(self.normals.iter_mut()) {
            let r = row_of(p[2]);
            let c = centres[r];
            let a = acrosses[r];
            *p = [c[0] + a[0] * p[0], c[1] + p[1], c[2] + a[1] * p[0]];
            *n = [a[0] * n[0] - a[1] * n[2], n[1], a[1] * n[0] + a[0] * n[2]];
        }
    }

    /// Adds `other`'s faces to this mesh.
    pub fn append(&mut self, other: &Mesh) {
        let base = self.positions.len() as u32;
        self.positions.extend_from_slice(&other.positions);
        self.normals.extend_from_slice(&other.normals);
        self.colours.extend_from_slice(&other.colours);
        self.shade.extend_from_slice(&other.shade);
        self.indices.extend(other.indices.iter().map(|i| i + base));
    }
}

/// A section's first draw, `done` of its `chunks` meshed so far.
#[derive(Clone, Debug)]
struct Partial {
    section: usize,
    chunks: Vec<usize>,
    done: usize,
    mesh: Mesh,
    clear: Mesh,
}

/// A section cut out of a model with the cells round it, to mesh on its own
/// (`Grid::take_edited`).
pub struct SectionCopy {
    grid: Grid,
    lo: [usize; 3],
    hi: [usize; 3],
    /// From the copy's space to the model's.
    shift: [f32; 3],
}

impl SectionCopy {
    /// The section's mesh and its see-through one, in the model's space.
    pub fn mesh(&self) -> (Mesh, Mesh) {
        let part = |clear: bool| {
            let mut mesh = self.grid.mesh_region(self.lo, self.hi, usize::MAX, clear);
            for p in &mut mesh.positions {
                for (at, shift) in p.iter_mut().zip(self.shift) {
                    *at += shift;
                }
            }
            mesh
        };
        let clear = if self.grid.has_clear() {
            part(true)
        } else {
            Mesh::default()
        };
        (part(false), clear)
    }
}

impl Grid {
    /// A grid covering `size` metres (x, y, z) at `voxel` metres per cell, clamped to the
    /// limits above.
    pub fn new(size: [f32; 3], voxel: f32) -> Grid {
        let voxel = voxel.max(0.002);
        let mut n = size.map(|s| ((s / voxel).ceil().max(1.0) as usize).min(MAX_SIDE));
        while n[0] * n[1] * n[2] > MAX_CELLS {
            n = n.map(|v| (v * 3 / 4).max(1));
        }
        let chunks = n.map(|v| v.div_ceil(CHUNK));
        Grid {
            nx: n[0],
            ny: n[1],
            nz: n[2],
            voxel,
            cells: vec![EMPTY; n[0] * n[1] * n[2]],
            materials: vec![0; n[0] * n[1] * n[2]],
            brush: 0,
            clear: [false; 256],
            chunks,
            dirty: vec![true; chunks[0] * chunks[1] * chunks[2]],
            meshed: vec![Default::default(); chunks[0] * chunks[1] * chunks[2]],
            section: SECTION,
            built: Vec::new(),
            kept: Vec::new(),
            partial: None,
            corners: false,
            touched: None,
        }
        .with_sections()
    }

    /// Fresh section bookkeeping for the current chunk layout: nothing drawn, nothing kept.
    fn with_sections(mut self) -> Self {
        self.reset_sections();
        self
    }

    fn reset_sections(&mut self) {
        let n = self.section_count();
        self.built = vec![false; n];
        self.kept = vec![false; n];
        self.partial = None;
        self.meshed = vec![Default::default(); self.dirty.len()];
    }

    /// Draws the model in sections of `chunks` chunks a side (1 to `MAX_SECTION`) from the
    /// next `remesh_dirty_sections` on; everything is drawn again. Meant before the first
    /// draw: section ids change, so a caller must drop what it drew for the old ones.
    pub fn set_section(&mut self, chunks: usize) {
        self.section = chunks.clamp(1, MAX_SECTION);
        self.reset_sections();
        self.dirty.iter_mut().for_each(|d| *d = true);
    }

    fn index(&self, x: usize, y: usize, z: usize) -> usize {
        (y * self.nz + z) * self.nx + x
    }

    pub fn get(&self, x: i64, y: i64, z: i64) -> Colour {
        if x < 0 || y < 0 || z < 0 {
            return EMPTY;
        }
        let (x, y, z) = (x as usize, y as usize, z as usize);
        if x >= self.nx || y >= self.ny || z >= self.nz {
            return EMPTY;
        }
        self.cells[self.index(x, y, z)]
    }

    pub fn set(&mut self, x: usize, y: usize, z: usize, c: Colour) {
        if x < self.nx && y < self.ny && z < self.nz {
            let m = if c == EMPTY { 0 } else { self.brush };
            self.write(x, y, z, c, m);
        }
    }

    /// Draws material `m` see-through (`on`) or not; every chunk is meshed again.
    pub fn set_clear(&mut self, m: u8, on: bool) {
        if self.clear[m as usize] != on {
            self.clear[m as usize] = on;
            self.dirty.iter_mut().for_each(|d| *d = true);
        }
    }

    /// True when some material is drawn see-through.
    pub fn has_clear(&self) -> bool {
        self.clear.iter().any(|&c| c)
    }

    /// Filled and drawn see-through.
    fn clear_at(&self, p: [i64; 3]) -> bool {
        if p.iter().any(|&v| v < 0) {
            return false;
        }
        let (x, y, z) = (p[0] as usize, p[1] as usize, p[2] as usize);
        if x >= self.nx || y >= self.ny || z >= self.nz {
            return false;
        }
        let i = self.index(x, y, z);
        self.cells[i] != EMPTY && self.clear[self.materials[i] as usize]
    }

    /// Material index of cell (x, y, z); 0 for air and outside the grid.
    pub fn material(&self, x: usize, y: usize, z: usize) -> u8 {
        if x >= self.nx || y >= self.ny || z >= self.nz {
            return 0;
        }
        self.materials[self.index(x, y, z)]
    }

    /// Material index of the cell holding `p` (model space, metres); 0 for air and outside.
    pub fn material_at(&self, p: [f32; 3]) -> u8 {
        let o = self.origin();
        let cell = [0, 1, 2].map(|a| ((p[a] - o[a]) / self.voxel).floor());
        if cell.iter().any(|&c| c < 0.0) {
            return 0;
        }
        self.material(cell[0] as usize, cell[1] as usize, cell[2] as usize)
    }

    /// Colour of the cell holding `p` (model space, metres); `EMPTY` for air and outside.
    pub fn colour_at(&self, p: [f32; 3]) -> Colour {
        let o = self.origin();
        let cell = [0, 1, 2].map(|a| ((p[a] - o[a]) / self.voxel).floor() as i64);
        self.get(cell[0], cell[1], cell[2])
    }

    /// The material most filled cells inside the box `min..max` (by cell centre) have,
    /// ignoring 0; 0 when none of them has one.
    pub fn dominant_material(&self, min: [f32; 3], max: [f32; 3]) -> u8 {
        let [(x0, x1), (y0, y1), (z0, z1)] = self.range_centres(min, max);
        let mut counts = [0usize; 256];
        for y in y0..y1 {
            for z in z0..z1 {
                for x in x0..x1 {
                    let i = self.index(x, y, z);
                    if self.cells[i] != EMPTY {
                        counts[self.materials[i] as usize] += 1;
                    }
                }
            }
        }
        (1..256)
            .max_by_key(|&m| (counts[m], std::cmp::Reverse(m)))
            .filter(|&m| counts[m] > 0)
            .map_or(0, |m| m as u8)
    }

    /// The filled cells as few boxes as a greedy merge finds (along x, then z, then y), in
    /// metres `(min, max)`, leaving out cells whose material is in `skip` (glass a round
    /// should pass, furniture nobody needs to bump). For collision: the boxes cover exactly
    /// the cells kept, so doors, windows and stairs come out as they are drawn.
    pub fn boxes(&self, skip: &[bool; 256]) -> Vec<([f32; 3], [f32; 3])> {
        self.boxes_in([0; 3], [self.nx, self.ny, self.nz], skip)
    }

    /// `boxes` for the cells `lo..hi` (`hi` exclusive, clipped to the grid) alone: what is
    /// left of a collision box after an edit went through it, without merging the whole
    /// building again.
    pub fn boxes_in(
        &self,
        lo: [usize; 3],
        hi: [usize; 3],
        skip: &[bool; 256],
    ) -> Vec<([f32; 3], [f32; 3])> {
        const FREE: u8 = 1;
        const TAKEN: u8 = 0;
        let hi = [hi[0].min(self.nx), hi[1].min(self.ny), hi[2].min(self.nz)];
        if (0..3).any(|a| lo[a] >= hi[a]) {
            return Vec::new();
        }
        let (nx, ny, nz) = (hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]);
        // A byte a cell, so whole rows are searched at once instead of cell by cell.
        let mut left: Vec<u8> = Vec::with_capacity(nx * ny * nz);
        for y in lo[1]..hi[1] {
            for z in lo[2]..hi[2] {
                let row = self.index(lo[0], y, z)..self.index(lo[0], y, z) + nx;
                left.extend(
                    self.cells[row.clone()]
                        .iter()
                        .zip(&self.materials[row])
                        .map(|(&c, &m)| u8::from(c != EMPTY && !skip[m as usize])),
                );
            }
        }
        let index = |x: usize, y: usize, z: usize| (y * nz + z) * nx + x;
        let mut out = Vec::new();
        let o = self.origin();
        for y in 0..ny {
            for z in 0..nz {
                let row = index(0, y, z);
                let mut x = 0;
                while let Some(gap) = left[row + x..row + nx].iter().position(|&c| c == FREE) {
                    x += gap;
                    let rest = &left[row + x..row + nx];
                    let x1 = x + rest.iter().position(|&c| c == TAKEN).unwrap_or(rest.len());
                    let run = |y: usize, z: usize| index(x, y, z)..index(x, y, z) + x1 - x;
                    let all_free = |y: usize, z: usize| !left[run(y, z)].contains(&TAKEN);
                    let z1 = (z + 1..nz).find(|&zz| !all_free(y, zz)).unwrap_or(nz);
                    let y1 = (y + 1..ny)
                        .find(|&yy| !(z..z1).all(|zz| all_free(yy, zz)))
                        .unwrap_or(ny);
                    for yy in y..y1 {
                        for zz in z..z1 {
                            left[run(yy, zz)].fill(TAKEN);
                        }
                    }
                    let v = self.voxel;
                    let corner = |x: usize, y: usize, z: usize| {
                        [
                            o[0] + (lo[0] + x) as f32 * v,
                            o[1] + (lo[1] + y) as f32 * v,
                            o[2] + (lo[2] + z) as f32 * v,
                        ]
                    };
                    out.push((corner(x, y, z), corner(x1, y1, z1)));
                    x = x1;
                }
            }
        }
        out
    }

    /// Each connected patch (cells sharing a face) of material `m`, as its bounding box in
    /// metres `(min, max)`, in a fixed order (by first cell in storage order), so every
    /// instance numbers them alike.
    pub fn components(&self, m: u8) -> Vec<([f32; 3], [f32; 3])> {
        if m == 0 {
            return Vec::new();
        }
        let n = [self.nx, self.ny, self.nz];
        let mut seen = vec![false; self.cells.len()];
        let mut out = Vec::new();
        let o = self.origin();
        for start in 0..self.cells.len() {
            if seen[start] || self.cells[start] == EMPTY || self.materials[start] != m {
                continue;
            }
            seen[start] = true;
            let mut lo = [usize::MAX; 3];
            let mut hi = [0usize; 3];
            let mut stack = vec![start];
            while let Some(i) = stack.pop() {
                let x = i % self.nx;
                let z = (i / self.nx) % self.nz;
                let y = i / (self.nx * self.nz);
                let p = [x, y, z];
                for a in 0..3 {
                    lo[a] = lo[a].min(p[a]);
                    hi[a] = hi[a].max(p[a]);
                }
                for a in 0..3 {
                    for d in [-1i64, 1] {
                        let v = p[a] as i64 + d;
                        if v < 0 || v as usize >= n[a] {
                            continue;
                        }
                        let mut q = p;
                        q[a] = v as usize;
                        let j = self.index(q[0], q[1], q[2]);
                        if !seen[j] && self.cells[j] != EMPTY && self.materials[j] == m {
                            seen[j] = true;
                            stack.push(j);
                        }
                    }
                }
            }
            let v = self.voxel;
            out.push((
                [0, 1, 2].map(|a| o[a] + lo[a] as f32 * v),
                [0, 1, 2].map(|a| o[a] + (hi[a] + 1) as f32 * v),
            ));
        }
        out
    }

    /// The connected patch (cells sharing a face) of material `m` holding the cell at `p`
    /// (model space), as its bounding box in metres `(min, max)`; `None` when that cell isn't
    /// `m`, or the patch is bigger than `cap` cells (not a single brick but a whole wall).
    pub fn component_at(&self, p: [f32; 3], m: u8, cap: usize) -> Option<([f32; 3], [f32; 3])> {
        let o = self.origin();
        let cell = [0, 1, 2].map(|a| ((p[a] - o[a]) / self.voxel).floor());
        let n = [self.nx, self.ny, self.nz];
        if (0..3).any(|a| cell[a] < 0.0 || cell[a] as usize >= n[a]) {
            return None;
        }
        let start = self.index(cell[0] as usize, cell[1] as usize, cell[2] as usize);
        if m == 0 || self.cells[start] == EMPTY || self.materials[start] != m {
            return None;
        }
        let mut seen = std::collections::HashSet::new();
        seen.insert(start);
        let mut stack = vec![start];
        let mut lo = [usize::MAX; 3];
        let mut hi = [0usize; 3];
        while let Some(i) = stack.pop() {
            let x = i % self.nx;
            let z = (i / self.nx) % self.nz;
            let y = i / (self.nx * self.nz);
            let q = [x, y, z];
            for a in 0..3 {
                lo[a] = lo[a].min(q[a]);
                hi[a] = hi[a].max(q[a]);
            }
            for a in 0..3 {
                for d in [-1i64, 1] {
                    let v = q[a] as i64 + d;
                    if v < 0 || v as usize >= n[a] {
                        continue;
                    }
                    let mut r = q;
                    r[a] = v as usize;
                    let j = self.index(r[0], r[1], r[2]);
                    if self.cells[j] != EMPTY && self.materials[j] == m && seen.insert(j) {
                        if seen.len() > cap {
                            return None;
                        }
                        stack.push(j);
                    }
                }
            }
        }
        let v = self.voxel;
        Some((
            [0, 1, 2].map(|a| o[a] + lo[a] as f32 * v),
            [0, 1, 2].map(|a| o[a] + (hi[a] + 1) as f32 * v),
        ))
    }

    /// Breaks the cells inside the box (by centre) into fragments round `seeds` (model space):
    /// each cell goes to the nearest seed, its distance pushed by up to `jag` voxels of noise
    /// so the breaks are ragged. Cells of material `unit` (bricks) that touch go together, by
    /// their middle, so a block is never split. Returns one `(grid, offset, lo, hi)` per seed
    /// that got cells, in seed order: the fragment as its own grid, where its origin sits in
    /// this model, and its filled cells' bounds in its own space.
    pub fn fracture(
        &self,
        min: [f32; 3],
        max: [f32; 3],
        seeds: &[[f32; 3]],
        unit: u8,
        jag: f32,
        seed: u32,
    ) -> Vec<Fragment> {
        if seeds.is_empty() {
            return Vec::new();
        }
        let r = self.range_centres(min, max);
        let [(x0, x1), (y0, y1), (z0, z1)] = r;
        let nearest = |p: [f32; 3], x: usize, y: usize, z: usize| -> usize {
            let n = (hash(x as u32, y as u32, z as u32, seed) * 2.0 - 1.0) * jag * self.voxel;
            let mut best = 0;
            let mut best_d = f32::MAX;
            for (i, s) in seeds.iter().enumerate() {
                let d = sub(p, *s);
                let dist = dot(d, d).sqrt() + n;
                if dist < best_d {
                    best_d = dist;
                    best = i;
                }
            }
            best
        };
        let owner = self.unit_owners(r, unit, &nearest);
        let mut parts: Vec<Vec<[usize; 3]>> = vec![Vec::new(); seeds.len()];
        for y in y0..y1 {
            for z in z0..z1 {
                for x in x0..x1 {
                    let i = self.index(x, y, z);
                    if self.cells[i] == EMPTY {
                        continue;
                    }
                    let to = match owner.get(&i) {
                        Some(&o) => o,
                        None => nearest(self.centre(x, y, z), x, y, z),
                    };
                    parts[to].push([x, y, z]);
                }
            }
        }
        parts
            .iter()
            .filter(|cells| !cells.is_empty())
            .map(|cells| self.fragment(cells))
            .collect()
    }

    /// `cells` as a grid of their own, no larger than they are: a dozen as large as the whole
    /// they came from took hundreds of megabytes for a tower.
    fn fragment(&self, cells: &[[usize; 3]]) -> Fragment {
        let (mut lo, mut hi) = ([usize::MAX; 3], [0; 3]);
        for c in cells {
            for a in 0..3 {
                lo[a] = lo[a].min(c[a]);
                hi[a] = hi[a].max(c[a] + 1);
            }
        }
        let n = [0, 1, 2].map(|a| hi[a] - lo[a]);
        let mut grid = self.blank(n);
        for &[x, y, z] in cells {
            let from = self.index(x, y, z);
            let to = grid.index(x - lo[0], y - lo[1], z - lo[2]);
            grid.cells[to] = self.cells[from];
            grid.materials[to] = self.materials[from];
        }
        let o = self.origin();
        let v = self.voxel;
        let own = grid.origin();
        Fragment {
            offset: [0, 1, 2].map(|a| o[a] + lo[a] as f32 * v - own[a]),
            lo: own,
            hi: [0, 1, 2].map(|a| own[a] + n[a] as f32 * v),
            grid,
        }
    }

    /// For `fracture`: every cell of material `unit` inside the cell range `r`, mapped to the
    /// seed its whole connected patch goes to (the one nearest the patch's middle).
    fn unit_owners(
        &self,
        r: [(usize, usize); 3],
        unit: u8,
        nearest: &impl Fn([f32; 3], usize, usize, usize) -> usize,
    ) -> std::collections::HashMap<usize, usize> {
        let mut owner = std::collections::HashMap::new();
        if unit == 0 {
            return owner;
        }
        let [(x0, x1), (y0, y1), (z0, z1)] = r;
        let inside = |q: [i64; 3]| (0..3).all(|a| q[a] >= r[a].0 as i64 && q[a] < r[a].1 as i64);
        let mut seen = std::collections::HashSet::new();
        for y in y0..y1 {
            for z in z0..z1 {
                for x in x0..x1 {
                    let i = self.index(x, y, z);
                    if self.cells[i] == EMPTY || self.materials[i] != unit || !seen.insert(i) {
                        continue;
                    }
                    let mut patch = vec![[x, y, z]];
                    let mut stack = vec![[x, y, z]];
                    while let Some(q) = stack.pop() {
                        for a in 0..3 {
                            for d in [-1i64, 1] {
                                let mut p = q.map(|v| v as i64);
                                p[a] += d;
                                if !inside(p) {
                                    continue;
                                }
                                let c = p.map(|v| v as usize);
                                let k = self.index(c[0], c[1], c[2]);
                                if self.cells[k] != EMPTY
                                    && self.materials[k] == unit
                                    && seen.insert(k)
                                {
                                    patch.push(c);
                                    stack.push(c);
                                }
                            }
                        }
                    }
                    let mut mid = [0f32; 3];
                    for q in &patch {
                        mid = add(mid, self.centre(q[0], q[1], q[2]));
                    }
                    let to = nearest(scale(mid, 1.0 / patch.len() as f32), x, y, z);
                    for q in patch {
                        owner.insert(self.index(q[0], q[1], q[2]), to);
                    }
                }
            }
        }
        owner
    }

    /// An empty grid of exactly `n` cells at this one's voxel size.
    fn blank(&self, n: [usize; 3]) -> Grid {
        let mut g = Grid::new(n.map(|v| v as f32 * self.voxel), self.voxel);
        g.nx = n[0];
        g.ny = n[1];
        g.nz = n[2];
        g.cells = vec![EMPTY; n[0] * n[1] * n[2]];
        g.materials = vec![0; n[0] * n[1] * n[2]];
        g.chunks = n.map(|v| v.div_ceil(CHUNK));
        g.dirty = vec![true; g.chunks[0] * g.chunks[1] * g.chunks[2]];
        g.section = self.section;
        g.reset_sections();
        g.brush = self.brush;
        g
    }

    /// How many filled cells of material `m` have their centres inside the box.
    pub fn count_material(&self, min: [f32; 3], max: [f32; 3], m: u8) -> usize {
        let [(x0, x1), (y0, y1), (z0, z1)] = self.range_centres(min, max);
        let mut count = 0;
        for y in y0..y1 {
            for z in z0..z1 {
                for x in x0..x1 {
                    let i = self.index(x, y, z);
                    if self.cells[i] != EMPTY && self.materials[i] == m {
                        count += 1;
                    }
                }
            }
        }
        count
    }

    /// Every write goes through here so the chunks it changes get remeshed. Materials don't
    /// change the mesh, but a cell's material only changes along with a write anyway.
    fn write(&mut self, x: usize, y: usize, z: usize, c: Colour, m: u8) {
        let i = self.index(x, y, z);
        self.materials[i] = m;
        if self.cells[i] == c {
            return;
        }
        self.cells[i] = c;
        let p = [x, y, z];
        self.touch(p, p.map(|v| v + 1));
        self.mark_round(p);
    }

    /// Counts the box as changed, for `take_touched`.
    pub fn touch(&mut self, lo: [usize; 3], hi: [usize; 3]) {
        let (l, h) = self.touched.unwrap_or((lo, hi));
        self.touched = Some((
            [0, 1, 2].map(|a| l[a].min(lo[a])),
            [0, 1, 2].map(|a| h[a].max(hi[a])),
        ));
    }

    /// The box round every cell filled, emptied or recoloured since the last call, if any.
    pub fn take_touched(&mut self) -> Option<([usize; 3], [usize; 3])> {
        self.touched.take()
    }

    /// Marks what a changed cell at `p` needs meshed again.
    fn mark_round(&mut self, p: [usize; 3]) {
        let n = [self.nx, self.ny, self.nz];
        let home = p.map(|v| v / CHUNK);
        self.mark(home);
        // A cell on a chunk's face also decides whether the neighbour's facing cell shows a
        // face, so that neighbour is remeshed too.
        for a in 0..3 {
            if p[a].is_multiple_of(CHUNK) && p[a] > 0 {
                let mut c = home;
                c[a] -= 1;
                self.mark(c);
            }
            if p[a] % CHUNK == CHUNK - 1 && p[a] + 1 < n[a] {
                let mut c = home;
                c[a] += 1;
                self.mark(c);
            }
        }
    }

    fn mark(&mut self, c: [usize; 3]) {
        let id = self.chunk_id(c);
        self.dirty[id] = true;
    }

    fn chunk_id(&self, c: [usize; 3]) -> usize {
        (c[1] * self.chunks[2] + c[2]) * self.chunks[0] + c[0]
    }

    /// The cells as RGBA bytes for a 3D texture: one z slice after another, each row by row
    /// along y, each row along x. Filled cells are opaque (alpha 255), air is all zero.
    pub fn rgba_slices(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.nx * self.ny * self.nz * 4);
        for z in 0..self.nz {
            for y in 0..self.ny {
                for x in 0..self.nx {
                    let c = self.cells[self.index(x, y, z)];
                    if c == EMPTY {
                        out.extend_from_slice(&[0, 0, 0, 0]);
                    } else {
                        out.extend_from_slice(&[(c >> 16) as u8, (c >> 8) as u8, c as u8, 255]);
                    }
                }
            }
        }
        out
    }

    /// Which `brick`-cell cubes hold anything, one byte each (255 filled, 0 empty), in the
    /// same order as `rgba_slices` over a grid of `ceil(n / brick)` bricks per axis. A ray
    /// walking the cells can jump over a whole empty brick at once.
    pub fn brick_occupancy(&self, brick: usize) -> (Vec<u8>, [usize; 3]) {
        let b = brick.max(1);
        let size = [self.nx, self.ny, self.nz].map(|v| v.div_ceil(b));
        let mut out = vec![0u8; size[0] * size[1] * size[2]];
        for y in 0..self.ny {
            for z in 0..self.nz {
                for x in 0..self.nx {
                    if self.cells[self.index(x, y, z)] != EMPTY {
                        out[((z / b) * size[1] + y / b) * size[0] + x / b] = 255;
                    }
                }
            }
        }
        (out, size)
    }

    /// The cells packed for the GPU: only the `brick`-cell cubes that hold anything, laid
    /// side by side in an atlas `per_row` bricks wide and deep, plus an indirection grid that
    /// says where each brick went. See `Atlas`.
    pub fn brick_atlas(&self, brick: usize, per_row: usize) -> Atlas {
        let b = brick.max(1);
        let row = per_row.clamp(1, 255);
        let bricks = [self.nx, self.ny, self.nz].map(|v| v.div_ceil(b));
        let (occupied, _) = self.brick_occupancy(b);
        let used = occupied.iter().filter(|&&o| o != 0).count();
        let layers = used.div_ceil(row * row).max(1);
        let cells = [row * b, row * b, layers * b];
        let mut atlas = vec![0u8; cells[0] * cells[1] * cells[2] * 2];
        let mut indirection = vec![0u8; occupied.len() * 4];
        let mut next = 0usize;
        for bz in 0..bricks[2] {
            for by in 0..bricks[1] {
                for bx in 0..bricks[0] {
                    let id = (bz * bricks[1] + by) * bricks[0] + bx;
                    if occupied[id] == 0 {
                        continue;
                    }
                    let slot = [next % row, (next / row) % row, next / (row * row)];
                    next += 1;
                    indirection[id * 4..id * 4 + 4].copy_from_slice(&[
                        slot[0] as u8,
                        slot[1] as u8,
                        slot[2] as u8,
                        255,
                    ]);
                    for z in 0..b {
                        for y in 0..b {
                            for x in 0..b {
                                let c = self.get(
                                    (bx * b + x) as i64,
                                    (by * b + y) as i64,
                                    (bz * b + z) as i64,
                                );
                                let at = [slot[0] * b + x, slot[1] * b + y, slot[2] * b + z];
                                let i = ((at[2] * cells[1] + at[1]) * cells[0] + at[0]) * 2;
                                let packed = pack565(c);
                                atlas[i] = (packed & 0xFF) as u8;
                                atlas[i + 1] = (packed >> 8) as u8;
                            }
                        }
                    }
                }
            }
        }
        Atlas {
            bricks,
            indirection,
            cells,
            atlas,
            used,
        }
    }

    /// How many chunks the grid is split into (ids run from 0).
    pub fn chunk_count(&self) -> usize {
        self.dirty.len()
    }

    /// The chunk holding cell (x, y, z).
    pub fn chunk_of(&self, x: usize, y: usize, z: usize) -> usize {
        self.chunk_id([x / CHUNK, y / CHUNK, z / CHUNK])
    }

    /// Chunks changed since they were last meshed, without clearing them.
    pub fn dirty_chunks(&self) -> Vec<usize> {
        (0..self.dirty.len()).filter(|&i| self.dirty[i]).collect()
    }

    /// Cell range (`lo..hi` per axis) of chunk `id`.
    pub fn chunk_cells(&self, id: usize) -> ([usize; 3], [usize; 3]) {
        let [cx, _, cz] = self.chunks;
        let c = [id % cx, id / (cx * cz), (id / cx) % cz];
        let n = [self.nx, self.ny, self.nz];
        let lo = c.map(|v| v * CHUNK);
        let hi = [0, 1, 2].map(|a| (lo[a] + CHUNK).min(n[a]));
        (lo, hi)
    }

    /// The mesh of chunk `id` alone: faces of its own cells, hidden where the neighbouring
    /// chunk's cell is filled.
    pub fn mesh_chunk(&self, id: usize) -> Mesh {
        let (lo, hi) = self.chunk_cells(id);
        self.mesh_region(lo, hi, usize::MAX, false)
    }

    /// The see-through cells of chunk `id` alone (glass): faces only where they meet air.
    pub fn mesh_chunk_clear(&self, id: usize) -> Mesh {
        // Most models draw nothing see-through; scanning their cells for it again cost a
        // shot-at water tower half as much again per hole.
        if !self.clear.iter().any(|&c| c) {
            return Mesh::default();
        }
        let (lo, hi) = self.chunk_cells(id);
        self.mesh_region(lo, hi, usize::MAX, true)
    }

    /// Like `remesh_dirty`, with each chunk's see-through mesh beside its normal one. Tests
    /// only: it marks chunks clean without refreshing kept section meshes.
    #[cfg(test)]
    pub fn remesh_dirty_layers(&mut self) -> Vec<(usize, Mesh, Mesh)> {
        let ids = self.dirty_chunks();
        let out = ids
            .iter()
            .map(|&id| (id, self.mesh_chunk(id), self.mesh_chunk_clear(id)))
            .collect();
        for id in ids {
            self.dirty[id] = false;
        }
        out
    }

    /// Sections per axis: `section` chunks a side, the last row shorter where chunks run out.
    fn sections(&self) -> [usize; 3] {
        let n = self.section;
        self.chunks.map(|c| c.div_ceil(n))
    }

    /// How many sections the grid is split into (ids run from 0).
    pub fn section_count(&self) -> usize {
        let s = self.sections();
        s[0] * s[1] * s[2]
    }

    /// The section holding chunk `id`.
    pub fn section_of_chunk(&self, id: usize) -> usize {
        let cx = id % self.chunks[0];
        let rest = id / self.chunks[0];
        let cz = rest % self.chunks[2];
        let cy = rest / self.chunks[2];
        let s = self.sections();
        let n = self.section;
        ((cy / n) * s[2] + cz / n) * s[0] + cx / n
    }

    /// The chunks inside section `id`.
    pub fn section_chunks(&self, id: usize) -> Vec<usize> {
        let s = self.sections();
        let sx = id % s[0];
        let rest = id / s[0];
        let sz = rest % s[2];
        let sy = rest / s[2];
        let n = self.section;
        let mut out = Vec::new();
        for cy in sy * n..((sy + 1) * n).min(self.chunks[1]) {
            for cz in sz * n..((sz + 1) * n).min(self.chunks[2]) {
                for cx in sx * n..((sx + 1) * n).min(self.chunks[0]) {
                    out.push(self.chunk_id([cx, cy, cz]));
                }
            }
        }
        out
    }

    /// Meshes the changed chunks (both layers) and joins the sections they sit in:
    /// `(section id, mesh, see-through mesh)` per section touched, an empty mesh where a
    /// layer has nothing to draw. The first call returns every section. A section's first
    /// draw keeps nothing; once it is edited its chunks' meshes are kept, so later edits mesh
    /// only the chunks they touch.
    pub fn remesh_dirty_sections(&mut self) -> Vec<(usize, Mesh, Mesh)> {
        // By id: a section edited while part of it was meshed comes twice, the later one right.
        let mut out = BTreeMap::new();
        while let Some((section, mesh, clear)) = self.remesh_some(usize::MAX) {
            out.insert(section, (mesh, clear));
        }
        out.into_iter().map(|(id, (m, c))| (id, m, c)).collect()
    }

    /// Whether everything is drawn as it stands.
    pub fn is_drawn(&self) -> bool {
        self.partial.is_none() && !self.dirty.contains(&true)
    }

    /// Part of `remesh_dirty_sections`, for a caller with a frame to keep to: meshes up to
    /// `limit` chunks of a section's first draw and returns the section once it is whole.
    /// `None` means more is to come, unless `is_drawn`. An edited section comes in one go.
    pub fn remesh_some(&mut self, limit: usize) -> Option<(usize, Mesh, Mesh)> {
        if let Some(partial) = self.partial.take() {
            return self.continue_section(partial, limit);
        }
        let first = self.dirty.iter().position(|&d| d)?;
        let section = self.section_of_chunk(first);
        let chunks = self.section_chunks(section);
        if !self.built[section] {
            let partial = Partial {
                section,
                chunks,
                done: 0,
                mesh: Mesh::default(),
                clear: Mesh::default(),
            };
            return self.continue_section(partial, limit);
        }
        let mut mesh = Mesh::default();
        let mut clear = Mesh::default();
        // A one-chunk section is only ever redrawn for its own chunk: nothing to keep.
        if chunks.len() == 1 {
            self.dirty[first] = false;
            return Some((
                section,
                self.mesh_chunk(first),
                self.mesh_chunk_clear(first),
            ));
        }
        // Edited: from now on this section keeps its chunks' meshes.
        let fresh = !self.kept[section];
        self.kept[section] = true;
        for &chunk in &chunks {
            if fresh || self.dirty[chunk] {
                let mut kept = (self.mesh_chunk(chunk), self.mesh_chunk_clear(chunk));
                kept.0.shrink();
                kept.1.shrink();
                self.meshed[chunk] = kept;
            }
            self.dirty[chunk] = false;
            mesh.append(&self.meshed[chunk].0);
            clear.append(&self.meshed[chunk].1);
        }
        Some((section, mesh, clear))
    }

    /// Every section drawn before and changed since, with all it takes to mesh it copied out,
    /// so that can happen on another thread while the model is edited on. They count as drawn
    /// from here on: whoever takes them must mesh them. A section still to be drawn a first
    /// time is left for `remesh_some`.
    pub fn take_edited(&mut self) -> Vec<(usize, SectionCopy)> {
        self.take_dirty(false)
    }

    /// As `take_edited`, with the sections never drawn too.
    pub fn take_undrawn(&mut self) -> Vec<(usize, SectionCopy)> {
        self.partial = None;
        self.take_dirty(true)
    }

    fn take_dirty(&mut self, new_too: bool) -> Vec<(usize, SectionCopy)> {
        let mut ids: Vec<usize> = (0..self.dirty.len())
            .filter(|&chunk| self.dirty[chunk])
            .map(|chunk| self.section_of_chunk(chunk))
            .filter(|&section| new_too || self.built[section])
            .collect();
        ids.sort_unstable();
        ids.dedup();
        ids.into_iter()
            .map(|section| {
                // Its chunks' kept meshes are of before the edit.
                for chunk in self.section_chunks(section) {
                    self.dirty[chunk] = false;
                    self.meshed[chunk] = Default::default();
                }
                self.kept[section] = false;
                self.built[section] = true;
                (section, self.copy_section(section))
            })
            .collect()
    }

    fn copy_section(&self, section: usize) -> SectionCopy {
        let chunks = self.section_chunks(section);
        let n = [self.nx, self.ny, self.nz];
        let (mut lo, mut hi) = (n, [0; 3]);
        for &chunk in &chunks {
            let (l, h) = self.chunk_cells(chunk);
            for a in 0..3 {
                lo[a] = lo[a].min(l[a]);
                hi[a] = hi[a].max(h[a]);
            }
        }
        // One cell more each way: a face shows or not, and is shaded, by the cells beside it.
        let from = lo.map(|v| v.saturating_sub(1));
        let to = [0, 1, 2].map(|a| (hi[a] + 1).min(n[a]));
        let size = [0, 1, 2].map(|a| to[a] - from[a]);
        let mut cells = Vec::with_capacity(size[0] * size[1] * size[2]);
        let mut materials = Vec::with_capacity(cells.capacity());
        for y in from[1]..to[1] {
            for z in from[2]..to[2] {
                let row = self.index(from[0], y, z);
                cells.extend_from_slice(&self.cells[row..row + size[0]]);
                materials.extend_from_slice(&self.materials[row..row + size[0]]);
            }
        }
        let grid = Grid {
            nx: size[0],
            ny: size[1],
            nz: size[2],
            voxel: self.voxel,
            cells,
            materials,
            brush: 0,
            clear: self.clear,
            chunks: [0; 3],
            dirty: Vec::new(),
            meshed: Vec::new(),
            section: self.section,
            built: Vec::new(),
            kept: Vec::new(),
            partial: None,
            corners: self.corners,
            touched: None,
        };
        let (here, there) = (self.origin(), grid.origin());
        SectionCopy {
            lo: [0, 1, 2].map(|a| lo[a] - from[a]),
            hi: [0, 1, 2].map(|a| hi[a] - from[a]),
            shift: [0, 1, 2].map(|a| here[a] + from[a] as f32 * self.voxel - there[a]),
            grid,
        }
    }

    fn continue_section(&mut self, mut p: Partial, limit: usize) -> Option<(usize, Mesh, Mesh)> {
        let end = p.done.saturating_add(limit.max(1)).min(p.chunks.len());
        for &chunk in &p.chunks[p.done..end] {
            self.dirty[chunk] = false;
            p.mesh.append(&self.mesh_chunk(chunk));
            p.clear.append(&self.mesh_chunk_clear(chunk));
        }
        p.done = end;
        if end < p.chunks.len() {
            self.partial = Some(p);
            return None;
        }
        self.built[p.section] = true;
        Some((p.section, p.mesh, p.clear))
    }

    /// Section `id` meshed from scratch, for tests and tools.
    pub fn mesh_chunks_of_section(&self, id: usize) -> Mesh {
        let mut out = Mesh::default();
        for chunk in self.section_chunks(id) {
            out.append(&self.mesh_chunk(chunk));
        }
        out
    }

    /// How many sections keep their chunks' meshes (edited since their first draw).
    pub fn kept_sections(&self) -> usize {
        self.kept.iter().filter(|&&k| k).count()
    }

    /// Meshes every changed chunk and marks it clean: `(chunk id, mesh)` per chunk, an empty
    /// mesh where a chunk has nothing left to draw.
    #[cfg(test)]
    pub fn remesh_dirty(&mut self) -> Vec<(usize, Mesh)> {
        let ids = self.dirty_chunks();
        let out = ids.iter().map(|&id| (id, self.mesh_chunk(id))).collect();
        for id in ids {
            self.dirty[id] = false;
        }
        out
    }

    pub fn filled(&self) -> usize {
        self.cells.iter().filter(|&&c| c != EMPTY).count()
    }

    fn origin(&self) -> [f32; 3] {
        [
            -(self.nx as f32) * self.voxel / 2.0,
            0.0,
            -(self.nz as f32) * self.voxel / 2.0,
        ]
    }

    /// The low corner of cell (0, 0, 0) in model space.
    pub fn corner(&self) -> [f32; 3] {
        self.origin()
    }

    /// Centre of a cell in model space.
    pub fn centre(&self, x: usize, y: usize, z: usize) -> [f32; 3] {
        let o = self.origin();
        [
            o[0] + (x as f32 + 0.5) * self.voxel,
            o[1] + (y as f32 + 0.5) * self.voxel,
            o[2] + (z as f32 + 0.5) * self.voxel,
        ]
    }

    /// Cell range covering a box in metres, clipped to the grid.
    fn range(&self, min: [f32; 3], max: [f32; 3]) -> [(usize, usize); 3] {
        let o = self.origin();
        let n = [self.nx, self.ny, self.nz];
        let mut out = [(0, 0); 3];
        for a in 0..3 {
            let lo = ((min[a] - o[a]) / self.voxel).floor().max(0.0) as usize;
            let hi = (((max[a] - o[a]) / self.voxel).ceil().max(0.0) as usize).min(n[a]);
            out[a] = (lo.min(n[a]), hi);
        }
        out
    }

    /// A new grid holding a copy of the cells whose centres are inside the box `min..max`
    /// (metres), and where the copy's model origin sits in this model's space, so the copy
    /// drawn there lines up with the original.
    pub fn copy_box(&self, min: [f32; 3], max: [f32; 3]) -> (Grid, [f32; 3]) {
        let [(x0, x1), (y0, y1), (z0, z1)] = self.range_centres(min, max);
        let n = [x1 - x0, y1 - y0, z1 - z0].map(|v| v.max(1));
        let mut out = Grid::new(n.map(|v| v as f32 * self.voxel), self.voxel);
        // Grid::new rounds the size up from metres; make sure it matches exactly.
        out.nx = n[0];
        out.ny = n[1];
        out.nz = n[2];
        out.cells = vec![EMPTY; n[0] * n[1] * n[2]];
        out.materials = vec![0; n[0] * n[1] * n[2]];
        out.brush = self.brush;
        out.clear = self.clear;
        out.chunks = n.map(|v| v.div_ceil(CHUNK));
        out.dirty = vec![true; out.chunks[0] * out.chunks[1] * out.chunks[2]];
        out.section = self.section;
        out.reset_sections();
        for y in y0..y1 {
            for z in z0..z1 {
                for x in x0..x1 {
                    let from = self.index(x, y, z);
                    let i = out.index(x - x0, y - y0, z - z0);
                    out.cells[i] = self.cells[from];
                    out.materials[i] = self.materials[from];
                }
            }
        }
        let o = self.origin();
        let v = self.voxel;
        let at = [
            o[0] + x0 as f32 * v + n[0] as f32 * v / 2.0,
            o[1] + y0 as f32 * v,
            o[2] + z0 as f32 * v + n[2] as f32 * v / 2.0,
        ];
        (out, at)
    }

    /// Cells whose centres are inside `min..max`, as ranges per axis.
    fn range_centres(&self, min: [f32; 3], max: [f32; 3]) -> [(usize, usize); 3] {
        let o = self.origin();
        let n = [self.nx, self.ny, self.nz];
        let mut out = [(0, 0); 3];
        for a in 0..3 {
            let lo = ((min[a] - o[a]) / self.voxel - 0.5).ceil().max(0.0) as usize;
            let hi = (((max[a] - o[a]) / self.voxel - 0.5).floor() + 1.0).max(0.0) as usize;
            let lo = lo.min(n[a]);
            out[a] = (lo, hi.clamp(lo, n[a]));
        }
        out
    }

    /// Runs `f` on every cell whose centre is inside the box `min..max`, with the centre.
    fn each_in(
        &mut self,
        min: [f32; 3],
        max: [f32; 3],
        mut f: impl FnMut(&mut Grid, usize, usize, usize, [f32; 3]),
    ) {
        let [(x0, x1), (y0, y1), (z0, z1)] = self.range(min, max);
        for y in y0..y1 {
            for z in z0..z1 {
                for x in x0..x1 {
                    let c = self.centre(x, y, z);
                    f(self, x, y, z, c);
                }
            }
        }
    }

    /// Applies `op` to cells whose centre `inside` accepts, within the bounding box.
    pub fn apply(
        &mut self,
        min: [f32; 3],
        max: [f32; 3],
        op: Op,
        inside: impl Fn([f32; 3]) -> bool,
    ) {
        self.each_in(min, max, |g, x, y, z, c| {
            if !inside(c) {
                return;
            }
            let i = g.index(x, y, z);
            match op {
                Op::Fill(paint) => g.write(x, y, z, paint.at(x, y, z), g.brush),
                Op::Carve => g.write(x, y, z, EMPTY, 0),
                Op::Paint(paint) => {
                    if g.cells[i] != EMPTY {
                        g.write(x, y, z, paint.at(x, y, z), g.materials[i]);
                    }
                }
                Op::Mark(m) => {
                    if g.cells[i] != EMPTY {
                        g.materials[i] = m;
                    }
                }
                Op::CarveMaterial(m) => {
                    if g.cells[i] != EMPTY && g.materials[i] == m {
                        g.write(x, y, z, EMPTY, 0);
                    }
                }
                Op::Recolour(paint, m) => {
                    if g.cells[i] != EMPTY && g.materials[i] == m {
                        g.write(x, y, z, paint.at(x, y, z), m);
                    }
                }
            }
        });
    }

    /// `apply` for a box, which most models are made of: which cells are inside is worked out
    /// per axis, and what changed is noted per row instead of per cell.
    pub fn fill_box(&mut self, min: [f32; 3], max: [f32; 3], op: Op) {
        // By cell centre, like every other shape, so float error at the edges can't add a
        // stray layer.
        let ranges = self.range(min, max);
        let [xs, ys, zs] = [0, 1, 2].map(|a| {
            let inside = |i: &usize| {
                let c = self.centre(*i, *i, *i)[a];
                c >= min[a] && c <= max[a]
            };
            let (from, to) = ranges[a];
            let first = (from..to).find(inside).unwrap_or(to);
            let last = (first..to).rev().find(inside).map_or(first, |i| i + 1);
            first..last
        });
        let brush = self.brush;
        match op {
            Op::Fill(p) => {
                self.box_cells(xs, ys, zs, |_, _, at| (p.at(at[0], at[1], at[2]), brush))
            }
            Op::Carve => self.box_cells(xs, ys, zs, |_, _, _| (EMPTY, 0)),
            Op::Paint(p) => self.box_cells(xs, ys, zs, |c, m, at| {
                let painted = c != EMPTY;
                (
                    if painted {
                        p.at(at[0], at[1], at[2])
                    } else {
                        c
                    },
                    m,
                )
            }),
            Op::Mark(to) => {
                self.box_cells(xs, ys, zs, |c, m, _| (c, if c != EMPTY { to } else { m }))
            }
            Op::CarveMaterial(of) => self.box_cells(xs, ys, zs, |c, m, _| {
                if c != EMPTY && m == of {
                    (EMPTY, 0)
                } else {
                    (c, m)
                }
            }),
            Op::Recolour(p, of) => self.box_cells(xs, ys, zs, |c, m, at| {
                let recoloured = c != EMPTY && m == of;
                (
                    if recoloured {
                        p.at(at[0], at[1], at[2])
                    } else {
                        c
                    },
                    m,
                )
            }),
        }
    }

    /// Gives every cell in the ranges the colour and material `f` makes of the ones it has and
    /// its place, and marks the chunks `write` would.
    fn box_cells(
        &mut self,
        xs: Range<usize>,
        ys: Range<usize>,
        zs: Range<usize>,
        f: impl Fn(Colour, u8, [usize; 3]) -> (Colour, u8),
    ) {
        for y in ys {
            for z in zs.clone() {
                let mut x = xs.start;
                while x < xs.end {
                    let end = xs.end.min((x / CHUNK + 1) * CHUNK);
                    let row = self.index(x, y, z)..self.index(x, y, z) + (end - x);
                    let cells = self.cells[row.clone()].iter_mut();
                    let mut changed = [None, None];
                    for ((cx, cell), material) in
                        (x..end).zip(cells).zip(self.materials[row].iter_mut())
                    {
                        let (colour, m) = f(*cell, *material, [cx, y, z]);
                        *material = m;
                        if *cell != colour {
                            *cell = colour;
                            changed = [changed[0].or(Some(cx)), Some(cx)];
                        }
                    }
                    // The run's first and last changed cells speak for the rest: only they can
                    // sit on the chunk's faces across x, and y and z are the same for all.
                    for cx in changed.into_iter().flatten() {
                        self.mark_round([cx, y, z]);
                    }
                    x = end;
                }
            }
        }
    }

    pub fn fill_ellipsoid(&mut self, centre: [f32; 3], radii: [f32; 3], op: Op) {
        let r = radii.map(|v| v.max(1e-4));
        self.apply(sub(centre, r), add(centre, r), op, |p| {
            let d = [
                (p[0] - centre[0]) / r[0],
                (p[1] - centre[1]) / r[1],
                (p[2] - centre[2]) / r[2],
            ];
            dot(d, d) <= 1.0
        });
    }

    /// A tapered capsule from `a` (radius `ra`) to `b` (radius `rb`): trunks and branches.
    pub fn fill_capsule(&mut self, a: [f32; 3], b: [f32; 3], ra: f32, rb: f32, op: Op) {
        let r = ra.max(rb);
        let lo = [a[0].min(b[0]) - r, a[1].min(b[1]) - r, a[2].min(b[2]) - r];
        let hi = [a[0].max(b[0]) + r, a[1].max(b[1]) + r, a[2].max(b[2]) + r];
        let ab = sub(b, a);
        let len2 = dot(ab, ab).max(1e-8);
        self.apply(lo, hi, op, |p| {
            let t = (dot(sub(p, a), ab) / len2).clamp(0.0, 1.0);
            let q = add(a, scale(ab, t));
            let d = sub(p, q);
            let rad = ra + (rb - ra) * t;
            dot(d, d) <= rad * rad
        });
    }

    /// An upright cylinder (posts, barrels).
    pub fn fill_cylinder(&mut self, base: [f32; 3], radius: f32, height: f32, op: Op) {
        let lo = [base[0] - radius, base[1], base[2] - radius];
        let hi = [base[0] + radius, base[1] + height, base[2] + radius];
        self.apply(lo, hi, op, |p| {
            let dx = p[0] - base[0];
            let dz = p[2] - base[2];
            dx * dx + dz * dz <= radius * radius
        });
    }

    /// An ellipsoid whose surface is pushed in and out by noise: rocks, leaf clumps.
    pub fn fill_blob(
        &mut self,
        centre: [f32; 3],
        radii: [f32; 3],
        bumps: f32,
        frequency: f32,
        seed: u32,
        op: Op,
    ) {
        let r = radii.map(|v| v.max(1e-4));
        let grow = 1.0 + bumps.abs();
        let reach = scale(r, grow);
        self.apply(sub(centre, reach), add(centre, reach), op, |p| {
            let d = [
                (p[0] - centre[0]) / r[0],
                (p[1] - centre[1]) / r[1],
                (p[2] - centre[2]) / r[2],
            ];
            let n = noise3(scale(p, frequency), seed) * 2.0 - 1.0;
            dot(d, d).sqrt() <= 1.0 + n * bumps
        });
    }

    fn solid(&self, p: [i64; 3]) -> bool {
        self.get(p[0], p[1], p[2]) != EMPTY
    }

    /// Corner levels of a face whose front cell (the air in front of it) is `front`, with
    /// the face spanning axes `u` and `v`: in the order (-u -v), (+u -v), (+u +v), (-u +v).
    fn corner_levels(&self, front: [i64; 3], u: usize, v: usize) -> [u8; 4] {
        [(-1, -1), (1, -1), (1, 1), (-1, 1)].map(|(su, sv): (i64, i64)| {
            let mut a = front;
            a[u] += su;
            let mut b = front;
            b[v] += sv;
            let mut d = a;
            d[v] += sv;
            corner_level(self.solid(a), self.solid(b), self.solid(d))
        })
    }

    /// Greedy meshing: faces between a filled cell and air, merged into rectangles of the same
    /// colour on each slice.
    pub fn mesh(&self) -> Mesh {
        self.mesh_max_run(usize::MAX)
    }

    /// Like `mesh`, but no merged face is longer than `max_run` cells along z, so the mesh
    /// can be bent afterwards (a road following its curve) without faces cutting corners.
    pub fn mesh_max_run(&self, max_run: usize) -> Mesh {
        self.mesh_region([0, 0, 0], [self.nx, self.ny, self.nz], max_run, false)
    }

    /// What the model looks like from above and far off: one flat face over every `across` x
    /// `along` columns (x, z), at the mean height and in the mean colour of the highest cells
    /// under it. Where nothing is under it there is none, so a hole through stays a hole.
    pub fn mesh_tops(&self, across: usize, along: usize) -> Mesh {
        let (across, along) = (across.max(1), along.max(1));
        let o = self.origin();
        let mut out = Mesh::default();
        for z in (0..self.nz).step_by(along) {
            for x in (0..self.nx).step_by(across) {
                let (x_end, z_end) = ((x + across).min(self.nx), (z + along).min(self.nz));
                let mut sums = [0u32; 3];
                let (mut heights, mut count) = (0usize, 0u32);
                for cz in z..z_end {
                    for cx in x..x_end {
                        let top = (0..self.ny)
                            .rev()
                            .map(|y| (y, self.cells[self.index(cx, y, cz)]))
                            .find(|&(_, c)| c != EMPTY);
                        if let Some((y, c)) = top {
                            sums = [
                                sums[0] + ((c >> 16) & 0xFF),
                                sums[1] + ((c >> 8) & 0xFF),
                                sums[2] + (c & 0xFF),
                            ];
                            heights += y + 1;
                            count += 1;
                        }
                    }
                }
                // Mostly hole: nothing to stand a face on.
                if count as usize * 2 < (x_end - x) * (z_end - z) {
                    continue;
                }
                let mean = sums.map(|s| (s + count / 2) / count);
                out.push_quad(
                    [
                        o[0] + x as f32 * self.voxel,
                        o[1] + heights as f32 / count as f32 * self.voxel,
                        o[2] + z as f32 * self.voxel,
                    ],
                    [0.0, 0.0, (z_end - z) as f32 * self.voxel],
                    [(x_end - x) as f32 * self.voxel, 0.0, 0.0],
                    [0.0, 1.0, 0.0],
                    (mean[0] << 16) | (mean[1] << 8) | mean[2],
                    [OPEN; 4],
                    false,
                );
            }
        }
        out
    }

    /// Which cells are air open to the outside: a flood from the grid's edges through empty
    /// cells. Glass counts as a wall here, so rooms behind windows stay inside.
    fn outside(&self) -> Vec<bool> {
        let n = [self.nx, self.ny, self.nz];
        let mut out = vec![false; n[0] * n[1] * n[2]];
        let mut stack: Vec<[usize; 3]> = Vec::new();
        for y in 0..n[1] {
            for z in 0..n[2] {
                for x in 0..n[0] {
                    let edge = x == 0
                        || y == 0
                        || z == 0
                        || x == n[0] - 1
                        || y == n[1] - 1
                        || z == n[2] - 1;
                    if edge && self.cells[self.index(x, y, z)] == EMPTY {
                        out[self.index(x, y, z)] = true;
                        stack.push([x, y, z]);
                    }
                }
            }
        }
        while let Some(p) = stack.pop() {
            for a in 0..3 {
                for step in [-1i64, 1] {
                    let mut q = p.map(|v| v as i64);
                    q[a] += step;
                    if q[a] < 0 || q[a] >= n[a] as i64 {
                        continue;
                    }
                    let q = q.map(|v| v as usize);
                    let i = self.index(q[0], q[1], q[2]);
                    if !out[i] && self.cells[i] == EMPTY {
                        out[i] = true;
                        stack.push(q);
                    }
                }
            }
        }
        out
    }

    /// The model from far off: `(walls, glass)`, only the faces open to the air outside, so
    /// nothing of the rooms, and neighbours of about one colour as one face in their mean. The
    /// glass is drawn a third of a cell back in its frame, which leaves room in front of it
    /// for a light behind the pane. `levels`: how bright a face corner is at each corner level.
    pub fn mesh_far(&self, levels: Option<[f32; 4]>) -> (Mesh, Mesh) {
        let outside = self.outside();
        let shown = |p: [usize; 3], q: [i64; 3], u: usize, v: usize, glass: bool| {
            let i = self.index(p[0], p[1], p[2]);
            let here = self.cells[i];
            if here == EMPTY || self.clear[usize::from(self.materials[i])] != glass {
                return None;
            }
            let n = [self.nx, self.ny, self.nz];
            let inside = (0..3).all(|a| q[a] >= 0 && q[a] < n[a] as i64);
            if inside && !outside[self.index(q[0] as usize, q[1] as usize, q[2] as usize)] {
                return None;
            }
            let shade = levels.map_or(1.0, |l| {
                let corners = self.corner_levels(q, u, v);
                corners.iter().map(|&c| l[usize::from(c)]).sum::<f32>() / 4.0
            });
            let channel = |at: u32| (((here >> at) & 0xFF) as f32 * shade) as u32;
            Some((channel(16) << 16) | (channel(8) << 8) | channel(0))
        };
        (
            self.mesh_similar(0.0, |p, q, u, v| shown(p, q, u, v, false)),
            self.mesh_similar(self.voxel / 3.0, |p, q, u, v| shown(p, q, u, v, true)),
        )
    }

    /// The same solid faces as `mesh`, without their colours: what the model's shadow needs,
    /// in far fewer faces. Glass is left out, so light still falls through a window.
    pub fn mesh_shadow(&self) -> Mesh {
        self.mesh_similar(0.0, |p, q, _, _| {
            let p = p.map(|c| c as i64);
            let shows = self.solid(p) && !self.clear_at(p) && (!self.solid(q) || self.clear_at(q));
            shows.then_some(0)
        })
    }

    /// Faces where `face(cell, the cell it looks at, u, v)` gives a colour, neighbours of
    /// about the same one merged, each `back` metres into its cell.
    fn mesh_similar(
        &self,
        back: f32,
        face: impl Fn([usize; 3], [i64; 3], usize, usize) -> Option<Colour>,
    ) -> Mesh {
        let n = [self.nx, self.ny, self.nz];
        let o = self.origin();
        let mut out = Mesh::default();
        for axis in 0..3 {
            let (u, v) = ((axis + 1) % 3, (axis + 2) % 3);
            for down in [false, true] {
                for slice in 0..n[axis] {
                    let mut mask = vec![None; n[u] * n[v]];
                    let mut any = false;
                    for j in 0..n[v] {
                        for i in 0..n[u] {
                            let mut p = [0usize; 3];
                            p[axis] = slice;
                            p[u] = i;
                            p[v] = j;
                            if self.cells[self.index(p[0], p[1], p[2])] == EMPTY {
                                continue;
                            }
                            let mut q = p.map(|c| c as i64);
                            q[axis] += if down { -1 } else { 1 };
                            mask[j * n[u] + i] = face(p, q, u, v);
                            any |= mask[j * n[u] + i].is_some();
                        }
                    }
                    if !any {
                        continue;
                    }
                    let plane = if down { slice } else { slice + 1 } as f32 * self.voxel;
                    let sign = if down { -1.0 } else { 1.0 };
                    for (i, j, w, h, colour) in merge_similar(mask, n[u], n[v]) {
                        let mut corner = [0f32; 3];
                        corner[axis] = o[axis] + plane - sign * back;
                        corner[u] = o[u] + i as f32 * self.voxel;
                        corner[v] = o[v] + j as f32 * self.voxel;
                        let (mut du, mut dv, mut normal) = ([0f32; 3], [0f32; 3], [0f32; 3]);
                        du[u] = w as f32 * self.voxel;
                        dv[v] = h as f32 * self.voxel;
                        normal[axis] = sign;
                        out.push_quad(corner, du, dv, normal, colour, [OPEN; 4], down);
                    }
                }
            }
        }
        out
    }

    /// Greedy mesh of the cells in `lo..hi` (per axis). Neighbours outside the range still
    /// hide faces, but only cells inside it get faces, so meshes of adjacent ranges meet
    /// without gaps or doubles.
    /// `clear_pass`: mesh only the see-through cells (faces where they meet air); otherwise
    /// everything else, treating see-through cells as air.
    fn mesh_region(
        &self,
        lo: [usize; 3],
        hi: [usize; 3],
        max_run: usize,
        clear_pass: bool,
    ) -> Mesh {
        let max_run = max_run.max(1);
        let mut out = Mesh::default();
        let n = [0, 1, 2].map(|a| hi[a].saturating_sub(lo[a]));
        let o = self.origin();
        let o = [0, 1, 2].map(|a| o[a] + lo[a] as f32 * self.voxel);
        for axis in 0..3 {
            let (u, v) = ((axis + 1) % 3, (axis + 2) % 3);
            // Along z (axis 2) runs are capped; u or v may be z.
            let cap = |a: usize| if a == 2 { max_run } else { usize::MAX };
            for back in [false, true] {
                for slice in 0..n[axis] {
                    let s = Slice {
                        axis,
                        u,
                        v,
                        back,
                        at: lo[axis] + slice,
                    };
                    let mask = self.face_mask(&s, lo, n, clear_pass);
                    for (i, j, w, h, key) in merge_rects(mask, n[u], n[v], cap(u), cap(v)) {
                        let plane = if back { slice } else { slice + 1 } as f32;
                        let mut corner = [0f32; 3];
                        corner[axis] = o[axis] + plane * self.voxel;
                        corner[u] = o[u] + i as f32 * self.voxel;
                        corner[v] = o[v] + j as f32 * self.voxel;
                        let mut du = [0f32; 3];
                        du[u] = w as f32 * self.voxel;
                        let mut dv = [0f32; 3];
                        dv[v] = h as f32 * self.voxel;
                        let mut normal = [0f32; 3];
                        normal[axis] = if back { -1.0 } else { 1.0 };
                        let (colour, levels) = unpack(key);
                        out.push_quad(corner, du, dv, normal, colour, levels, back);
                    }
                }
            }
        }
        out
    }

    /// Which faces of slice `s` look out into air, as merge keys (`NONE` where there is no
    /// face), over the `n[u]` x `n[v]` cells of the region starting at `lo`.
    fn face_mask(&self, s: &Slice, lo: [usize; 3], n: [usize; 3], clear_pass: bool) -> Vec<u64> {
        let mut mask = vec![NONE; n[s.u] * n[s.v]];
        for j in 0..n[s.v] {
            for i in 0..n[s.u] {
                let mut p = [0i64; 3];
                p[s.axis] = s.at as i64;
                p[s.u] = (lo[s.u] + i) as i64;
                p[s.v] = (lo[s.v] + j) as i64;
                let here = self.get(p[0], p[1], p[2]);
                let mut q = p;
                q[s.axis] += if s.back { -1 } else { 1 };
                if here == EMPTY {
                    continue;
                }
                if clear_pass {
                    // Glass shows only against air.
                    if !self.clear_at(p) || self.solid(q) {
                        continue;
                    }
                } else if self.clear_at(p) || (self.solid(q) && !self.clear_at(q)) {
                    // Glass is air to the rest: the frame's faces behind it are drawn.
                    continue;
                }
                let levels = if self.corners {
                    self.corner_levels(q, s.u, s.v)
                } else {
                    [OPEN; 4]
                };
                // Glass blends by alpha, so it carries none.
                let face = if clear_pass {
                    here
                } else {
                    with_material(
                        here,
                        self.material(p[0] as usize, p[1] as usize, p[2] as usize),
                    )
                };
                mask[j * n[s.u] + i] = pack(face, levels);
            }
        }
        mask
    }
}

/// One slice of faces: cells at depth `at` along `axis`, faces spanning `u` and `v`, looking
/// towards negative `axis` when `back`.
struct Slice {
    axis: usize,
    u: usize,
    v: usize,
    back: bool,
    at: usize,
}

/// A face's merge key: its colour in the low bits and its four corner levels above, so only
/// faces that match in both merge. `NONE` is no face.
const NONE: u64 = u64::MAX;

/// The furthest apart, per channel of 255, colours in one face of `merge_similar` may be: wider
/// than the speckle fills put on a surface, narrower than from a wall to its window frames.
const SIMILAR: u32 = 48;

/// Greedy rectangles of colours no further than `SIMILAR` apart in a `nu` x `nv` mask, each in
/// its cells' mean colour: `(i, j, width, height, colour)`.
fn merge_similar(
    mut mask: Vec<Option<Colour>>,
    nu: usize,
    nv: usize,
) -> Vec<(usize, usize, usize, usize, Colour)> {
    let channels = |c: Colour| [16, 8, 0].map(|at| (c >> at) & 0xFF);
    let mut out = Vec::new();
    for j in 0..nv {
        for i in 0..nu {
            let Some(first) = mask[j * nu + i] else {
                continue;
            };
            let (mut lo, mut hi) = (channels(first), channels(first));
            // Takes `cells` in if they all keep to the range, which then holds them too.
            let mut take = |cells: &[Option<Colour>]| {
                let (mut l, mut h) = (lo, hi);
                for cell in cells {
                    let Some(c) = cell.map(channels) else {
                        return false;
                    };
                    for a in 0..3 {
                        l[a] = l[a].min(c[a]);
                        h[a] = h[a].max(c[a]);
                        if h[a] - l[a] > SIMILAR {
                            return false;
                        }
                    }
                }
                (lo, hi) = (l, h);
                true
            };
            let mut w = 1;
            while i + w < nu && take(&mask[j * nu + i + w..=j * nu + i + w]) {
                w += 1;
            }
            let mut h = 1;
            while j + h < nv && take(&mask[(j + h) * nu + i..(j + h) * nu + i + w]) {
                h += 1;
            }
            let mut sums = [0u64; 3];
            for cell in (j..j + h).flat_map(|row| row * nu + i..row * nu + i + w) {
                let c = channels(mask[cell].take().unwrap_or(first));
                (0..3).for_each(|a| sums[a] += u64::from(c[a]));
            }
            let mean = sums.map(|s| (s / (w * h) as u64) as u32);
            out.push((i, j, w, h, (mean[0] << 16) | (mean[1] << 8) | mean[2]));
        }
    }
    out
}

/// Greedy rectangles of equal keys in a `nu` x `nv` mask, at most `cap_u` by `cap_v` cells:
/// `(i, j, width, height, key)` each.
fn merge_rects(
    mut mask: Vec<u64>,
    nu: usize,
    nv: usize,
    cap_u: usize,
    cap_v: usize,
) -> Vec<(usize, usize, usize, usize, u64)> {
    let mut out = Vec::new();
    for j in 0..nv {
        let mut i = 0;
        while i < nu {
            let c = mask[j * nu + i];
            if c == NONE {
                i += 1;
                continue;
            }
            let mut w = 1;
            while i + w < nu && w < cap_u && mask[j * nu + i + w] == c {
                w += 1;
            }
            let mut h = 1;
            while j + h < nv && h < cap_v && (0..w).all(|k| mask[(j + h) * nu + i + k] == c) {
                h += 1;
            }
            for cell in (0..h).flat_map(|jj| (0..w).map(move |k| (j + jj) * nu + i + k)) {
                mask[cell] = NONE;
            }
            out.push((i, j, w, h, c));
            i += w;
        }
    }
    out
}

impl Mesh {
    /// A quad with corners `corner`, `+du`, `+du+dv`, `+dv`, whose corner levels are
    /// `levels` in that order.
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn push_quad(
        &mut self,
        corner: [f32; 3],
        du: [f32; 3],
        dv: [f32; 3],
        normal: [f32; 3],
        c: Colour,
        levels: [u8; 4],
        back: bool,
    ) {
        let base = self.positions.len() as u32;
        for (k, p) in [
            corner,
            add(corner, du),
            add(add(corner, du), dv),
            add(corner, dv),
        ]
        .into_iter()
        .enumerate()
        {
            self.positions.push(p);
            self.normals.push(normal);
            self.colours.push(c);
            self.shade.push(levels[k]);
        }
        // Shading is blended across each triangle; splitting along the diagonal whose ends
        // are the brighter pair keeps a dark corner from drawing a crease across the face.
        let flip = u32::from(levels[0]) + u32::from(levels[2])
            < u32::from(levels[1]) + u32::from(levels[3]);
        // Godot draws clockwise triangles as front faces.
        let tris: [u32; 6] = match (back, flip) {
            (true, false) => [0, 1, 2, 0, 2, 3],
            (false, false) => [0, 2, 1, 0, 3, 2],
            (true, true) => [0, 1, 3, 1, 2, 3],
            (false, true) => [0, 3, 1, 1, 3, 2],
        };
        self.indices.extend(tris.iter().map(|t| base + t));
    }
}

/// How open a face corner is, from the three cells around it in the layer in front of the
/// face: the two beside the corner and the one diagonal to it. Both sides filled closes it
/// (0) whatever the diagonal; otherwise 3 minus how many of the three are filled.
pub fn corner_level(side_a: bool, side_b: bool, diagonal: bool) -> u8 {
    if side_a && side_b {
        return 0;
    }
    OPEN - u8::from(side_a) - u8::from(side_b) - u8::from(diagonal)
}

/// A face's colour with its voxel's material in the top byte, which colours leave empty.
pub fn with_material(colour: Colour, material: u8) -> Colour {
    (colour & 0x00FF_FFFF) | (u32::from(material) << 24)
}

fn pack(colour: Colour, levels: [u8; 4]) -> u64 {
    let l = levels
        .iter()
        .fold(0u64, |acc, &x| (acc << 2) | u64::from(x & 3));
    (l << 32) | u64::from(colour)
}

fn unpack(key: u64) -> (Colour, [u8; 4]) {
    let l = key >> 32;
    (
        (key & 0xFFFF_FFFF) as Colour,
        [
            ((l >> 6) & 3) as u8,
            ((l >> 4) & 3) as u8,
            ((l >> 2) & 3) as u8,
            (l & 3) as u8,
        ],
    )
}

/// What a fill does to the cells it covers.
#[derive(Debug, Clone, Copy)]
pub enum Op {
    Fill(Paint),
    Carve,
    /// Recolour only cells already filled (road markings on asphalt, moss on stone).
    Paint(Paint),
    /// Set the material of cells already filled, leaving their colour.
    Mark(u8),
    /// Empty the cells of one material, leaving the rest (a pane out of its frame).
    CarveMaterial(u8),
    /// Recolour only the cells of one material (a crack mark on glass, not its frame).
    Recolour(Paint, u8),
}

/// A colour with per-cell brightness jitter, so big surfaces don't look flat.
#[derive(Debug, Clone, Copy)]
pub struct Paint {
    pub colour: Colour,
    pub jitter: f32,
    pub seed: u32,
}

impl Paint {
    pub fn solid(colour: Colour) -> Paint {
        Paint {
            colour,
            jitter: 0.0,
            seed: 0,
        }
    }

    pub fn at(&self, x: usize, y: usize, z: usize) -> Colour {
        if self.jitter <= 0.0 {
            return self.colour;
        }
        let h = hash(x as u32, y as u32, z as u32, self.seed);
        let k = 1.0 + (h * 2.0 - 1.0) * self.jitter;
        let ch = |shift: u32| (((self.colour >> shift) & 0xFF) as f32 * k).clamp(0.0, 255.0) as u32;
        (ch(16) << 16) | (ch(8) << 8) | ch(0)
    }
}

/// 0..1 from integer coordinates and a seed.
/// A grid packed for the GPU (`Grid::brick_atlas`). `indirection` has 4 bytes per brick of
/// the `bricks` grid (z slices, then y rows, then x): the brick's place in the atlas in
/// bricks (x, y, z) and 255, or all zero for an empty brick. `atlas` has 2 bytes per cell of
/// the `cells` grid (same order): the colour as 5-6-5 bits, low byte first, 0 for air.
#[derive(Debug, Clone)]
pub struct Atlas {
    pub bricks: [usize; 3],
    pub indirection: Vec<u8>,
    pub cells: [usize; 3],
    pub atlas: Vec<u8>,
    pub used: usize,
}

/// A colour as 5-6-5 bits; air is 0, and a filled cell that would round to 0 (black) keeps
/// one bit of blue so it stays filled.
pub fn pack565(c: Colour) -> u16 {
    if c == EMPTY {
        return 0;
    }
    let r = ((c >> 16) & 0xFF) as u16;
    let g = ((c >> 8) & 0xFF) as u16;
    let b = (c & 0xFF) as u16;
    let packed =
        ((r * 31 + 127) / 255) << 11 | ((g * 63 + 127) / 255) << 5 | ((b * 31 + 127) / 255);
    packed.max(1)
}

pub fn hash(x: u32, y: u32, z: u32, seed: u32) -> f32 {
    let mut h = x.wrapping_mul(0x8da6_b343)
        ^ y.wrapping_mul(0xd816_3841)
        ^ z.wrapping_mul(0xcb1a_b31f)
        ^ seed.wrapping_mul(0x9e37_79b9);
    h ^= h >> 13;
    h = h.wrapping_mul(0x5bd1_e995);
    h ^= h >> 15;
    (h & 0x00FF_FFFF) as f32 / 16_777_215.0
}

/// Smooth value noise, 0..1.
pub fn noise3(p: [f32; 3], seed: u32) -> f32 {
    let f = p.map(f32::floor);
    let t = [p[0] - f[0], p[1] - f[1], p[2] - f[2]].map(|v| v * v * (3.0 - 2.0 * v));
    let i = f.map(|v| v as i32 as u32);
    let c = |dx: u32, dy: u32, dz: u32| {
        hash(
            i[0].wrapping_add(dx),
            i[1].wrapping_add(dy),
            i[2].wrapping_add(dz),
            seed,
        )
    };
    let lerp = |a: f32, b: f32, t: f32| a + (b - a) * t;
    let x00 = lerp(c(0, 0, 0), c(1, 0, 0), t[0]);
    let x10 = lerp(c(0, 1, 0), c(1, 1, 0), t[0]);
    let x01 = lerp(c(0, 0, 1), c(1, 0, 1), t[0]);
    let x11 = lerp(c(0, 1, 1), c(1, 1, 1), t[0]);
    lerp(lerp(x00, x10, t[1]), lerp(x01, x11, t[1]), t[2])
}

fn add(a: [f32; 3], b: [f32; 3]) -> [f32; 3] {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}

fn sub(a: [f32; 3], b: [f32; 3]) -> [f32; 3] {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}

fn scale(a: [f32; 3], k: f32) -> [f32; 3] {
    [a[0] * k, a[1] * k, a[2] * k]
}

fn dot(a: [f32; 3], b: [f32; 3]) -> f32 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

#[cfg(test)]
mod tests {
    use super::*;

    const RED: Colour = 0xFF0000;
    const BLUE: Colour = 0x0000FF;

    fn fill(c: Colour) -> Op {
        Op::Fill(Paint::solid(c))
    }

    #[test]
    fn faces_carry_their_material_and_two_materials_never_share_a_face() {
        let mut g = Grid::new([2.0, 1.0, 1.0], 0.5);
        g.brush = 7;
        g.fill_box([-1.0, 0.0, -0.5], [0.0, 1.0, 0.5], fill(RED));
        g.brush = 8;
        g.fill_box([0.0, 0.0, -0.5], [1.0, 1.0, 0.5], fill(RED));
        let m = g.mesh();
        let top: Vec<Colour> = (0..m.quad_count())
            .filter(|q| m.normals[q * 4][1] > 0.5)
            .map(|q| m.colours[q * 4])
            .collect();
        assert_eq!(top.len(), 2);
        assert!(top.contains(&with_material(RED, 7)) && top.contains(&with_material(RED, 8)));
    }

    /// A 3 m block with 0.3 m walls round a room, speckled, with a pane in its -z wall.
    fn room_with_a_window() -> Grid {
        let mut g = Grid::new([3.0, 3.0, 3.0], 0.1);
        let speckled = Op::Fill(Paint {
            colour: 0x00B4_5040,
            jitter: 0.1,
            seed: 3,
        });
        g.fill_box([-1.5, 0.0, -1.5], [1.5, 3.0, 1.5], speckled);
        g.fill_box([-1.2, 0.3, -1.2], [1.2, 2.7, 1.2], Op::Carve);
        g.brush = 7;
        g.fill_box([-0.5, 1.0, -1.6], [0.5, 2.0, -1.1], fill(BLUE));
        g.set_clear(7, true);
        g
    }

    #[test]
    fn far_off_a_room_is_its_outside_with_the_speckle_gone_and_the_pane_set_back() {
        let (walls, glass) = room_with_a_window().mesh_far(None);
        // Five whole sides, and four faces round the pane.
        assert_eq!(walls.quad_count(), 9);
        assert_eq!(glass.quad_count(), 1);
        assert!(
            glass
                .positions
                .iter()
                .all(|p| (p[2] + 1.5 - 0.1 / 3.0).abs() < 1e-4)
        );
    }

    #[test]
    fn far_off_a_doorway_still_shows_the_room_behind_it() {
        let mut g = room_with_a_window();
        g.fill_box([-1.6, 0.3, -0.3], [-1.1, 2.0, 0.3], Op::Carve);
        let floor = |m: &Mesh| {
            m.positions
                .iter()
                .any(|p| p[0].abs() < 1.3 && (p[1] - 0.3).abs() < 1e-4)
        };
        assert!(floor(&g.mesh_far(None).0));
    }

    #[test]
    fn a_shadow_mesh_covers_every_solid_face_and_leaves_the_window_open() {
        let g = room_with_a_window();
        let area = |m: &Mesh| -> i64 {
            area_by_colour(std::slice::from_ref(m), g.voxel)
                .values()
                .sum()
        };
        let shadow = g.mesh_shadow();
        assert_eq!(area(&shadow), area(&g.mesh()));
        assert!(shadow.quad_count() * 10 < g.mesh().quad_count());
    }

    #[test]
    fn bending_moves_each_row_onto_the_curve_and_turns_its_normals() {
        let mut m = Mesh {
            positions: vec![
                [1.0, 0.5, 0.0],
                [2.0, 0.0, 1.04],
                [0.0, 0.0, 9.0],
                [0.0, 0.0, -3.0],
            ],
            normals: vec![
                [1.0, 0.0, 0.0],
                [0.0, 0.0, 1.0],
                [0.0, 1.0, 0.0],
                [1.0, 0.0, 0.0],
            ],
            ..Mesh::default()
        };
        // Row 0 runs straight; row 1 has turned a quarter (across now points along z).
        let centres = [[10.0, 1.0, 20.0], [11.0, 2.0, 21.0]];
        let acrosses = [[1.0, 0.0], [0.0, 1.0]];
        m.bend_rows(0.0, 1.0, &centres, &acrosses);
        assert_eq!(m.positions[0], [11.0, 1.5, 20.0]);
        assert_eq!(m.normals[0], [1.0, 0.0, 0.0]);
        assert_eq!(m.positions[1], [11.0, 2.0, 23.0]);
        assert_eq!(m.normals[1], [-1.0, 0.0, 0.0]);
        // Past either end: the nearest row.
        assert_eq!(m.positions[2], [11.0, 2.0, 21.0]);
        assert_eq!(m.normals[2], [0.0, 1.0, 0.0]);
        assert_eq!(m.positions[3], [10.0, 1.0, 20.0]);
    }

    #[test]
    fn tops_average_colour_and_height_and_leave_holes_open() {
        let mut g = Grid::new([0.4, 0.3, 0.2], 0.1);
        assert_eq!((g.nx, g.nz), (4, 2));
        for z in 0..2 {
            for x in 0..2 {
                g.set(x, 0, z, 0x101010);
            }
        }
        g.set(0, 1, 0, 0x503010);
        let m = g.mesh_tops(2, 2);
        assert_eq!(m.quad_count(), 1, "the empty half has no face");
        assert_eq!(m.colours[0], 0x201810);
        let height = m.positions[0][1];
        assert!((height - 0.125).abs() < 1e-5, "{height}");
        // It faces up as the full mesh's tops do.
        let facing = |m: &Mesh, quad: usize| {
            let p = |k: usize| m.positions[m.indices[quad * 6 + k] as usize];
            let (a, b, c) = (p(0), p(1), p(2));
            let (u, v) = (add(b, a.map(|q| -q)), add(c, a.map(|q| -q)));
            u[2] * v[0] - u[0] * v[2]
        };
        let full = g.mesh();
        let up = (0..full.quad_count())
            .find(|&q| full.normals[full.indices[q * 6] as usize][1] > 0.5)
            .expect("a top");
        assert_eq!(facing(&m, 0).signum(), facing(&full, up).signum());
    }

    #[test]
    fn fills_take_the_brush_material_and_carving_clears_it() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        assert_eq!(g.material(0, 0, 0), 0);
        g.brush = 3;
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 0.5, 0.5], fill(RED));
        g.brush = 5;
        g.fill_box([-0.5, 0.5, -0.5], [0.5, 1.0, 0.5], fill(RED));
        assert_eq!(g.material(2, 1, 2), 3);
        assert_eq!(g.material(2, 8, 2), 5);
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 0.25, 0.5], Op::Carve);
        assert_eq!(g.material(2, 1, 2), 0);
        // Same colour, new material: still a change.
        g.brush = 7;
        g.fill_box([-0.5, 0.5, -0.5], [0.5, 1.0, 0.5], fill(RED));
        assert_eq!(g.material(2, 8, 2), 7);
    }

    #[test]
    fn mark_changes_the_material_of_filled_cells_only() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.brush = 1;
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 0.45, 0.5], fill(RED));
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5], Op::Mark(4));
        assert_eq!(g.material(0, 0, 0), 4);
        assert_eq!(g.get(0, 0, 0), RED);
        // Air stays air with no material.
        assert_eq!(g.material(0, 9, 0), 0);
        assert_eq!(g.get(0, 9, 0), EMPTY);
    }

    #[test]
    fn material_at_reads_the_cell_holding_a_point() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.brush = 2;
        g.fill_box([-0.5, 0.0, -0.5], [0.0, 1.0, 0.5], fill(RED));
        assert_eq!(g.material_at([-0.25, 0.5, 0.0]), 2);
        assert_eq!(g.material_at([0.25, 0.5, 0.0]), 0);
        assert_eq!(g.material_at([9.0, 0.5, 0.0]), 0);
        assert_eq!(g.material_at([-0.25, -1.0, 0.0]), 0);
    }

    #[test]
    fn the_dominant_material_is_the_most_common_one_in_the_box() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.brush = 8;
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5], fill(RED));
        g.brush = 1;
        g.fill_box([-0.5, 0.0, -0.5], [-0.3, 1.0, 0.5], fill(BLUE));
        assert_eq!(g.dominant_material([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5]), 8);
        assert_eq!(g.dominant_material([-0.5, 0.0, -0.5], [-0.3, 1.0, 0.5]), 1);
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5], Op::Carve);
        assert_eq!(g.dominant_material([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5]), 0);
    }

    #[test]
    fn colour_at_reads_the_cell_holding_a_point() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.fill_box([-0.5, 0.0, -0.5], [0.0, 1.0, 0.5], fill(RED));
        assert_eq!(g.colour_at([-0.25, 0.5, 0.0]), RED);
        assert_eq!(g.colour_at([0.25, 0.5, 0.0]), EMPTY);
        assert_eq!(g.colour_at([0.0, -3.0, 0.0]), EMPTY);
    }

    #[test]
    fn boxes_cover_exactly_the_kept_cells_in_few_boxes() {
        let mut g = Grid::new([2.0, 2.0, 2.0], 0.1);
        g.brush = 1;
        g.fill_box(
            [-1.0, 0.0, -1.0],
            [1.0, 0.2, 1.0],
            Op::Fill(Paint::solid(1)),
        );
        // A wall with a doorway, and a pane of glass to leave out.
        g.fill_box(
            [-1.0, 0.2, -0.1],
            [1.0, 2.0, 0.1],
            Op::Fill(Paint::solid(2)),
        );
        g.fill_box([-0.3, 0.2, -0.1], [0.3, 1.4, 0.1], Op::Carve);
        g.fill_box([0.5, 1.5, -0.1], [0.8, 1.8, 0.1], Op::Carve);
        g.brush = 4;
        g.fill_box([0.5, 1.5, -0.1], [0.8, 1.8, 0.1], Op::Fill(Paint::solid(3)));
        let mut skip = [false; 256];
        skip[4] = true;
        let boxes = g.boxes(&skip);
        let cells: f32 = boxes
            .iter()
            .map(|(a, b)| ((b[0] - a[0]) * (b[1] - a[1]) * (b[2] - a[2]) / 0.001).round())
            .sum();
        let kept = (0..g.cells.len())
            .filter(|&i| g.cells[i] != EMPTY && g.materials[i] != 4)
            .count();
        assert_eq!(cells as usize, kept);
        // A floor slab, a wall either side of the doorway and over it: a handful, not thousands.
        assert!(boxes.len() < 12, "{} boxes", boxes.len());
        // Nothing in the doorway.
        let hit = |p: [f32; 3]| {
            boxes
                .iter()
                .any(|(a, b)| (0..3).all(|k| p[k] > a[k] && p[k] < b[k]))
        };
        assert!(!hit([0.0, 1.0, 0.0]));
        assert!(hit([-0.6, 1.0, 0.0]));
        assert!(!hit([0.65, 1.65, 0.0]));
    }

    #[test]
    fn components_find_each_connected_patch_of_a_material() {
        let mut g = Grid::new([2.0, 1.0, 1.0], 0.1);
        g.brush = 1;
        g.fill_box([-1.0, 0.0, -0.5], [1.0, 1.0, 0.5], fill(RED));
        g.brush = 4;
        // Two panes apart, and a third material between them.
        g.fill_box([-0.8, 0.3, -0.05], [-0.4, 0.7, 0.05], fill(BLUE));
        g.fill_box([0.4, 0.3, -0.05], [0.8, 0.7, 0.05], fill(BLUE));
        let panes = g.components(4);
        assert_eq!(panes.len(), 2);
        for (min, max) in &panes {
            assert!(max[0] - min[0] > 0.35 && max[0] - min[0] < 0.6);
        }
        assert!(g.components(9).is_empty());
    }

    #[test]
    fn carving_one_material_leaves_the_rest() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.brush = 1;
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5], fill(RED));
        g.brush = 4;
        g.fill_box([-0.2, 0.3, -0.1], [0.2, 0.7, 0.1], fill(BLUE));
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5], Op::CarveMaterial(4));
        assert_eq!(g.colour_at([0.0, 0.5, 0.0]), EMPTY);
        assert_eq!(g.colour_at([-0.4, 0.5, 0.0]), RED);
    }

    #[test]
    fn recolour_changes_only_one_material() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.brush = 1;
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5], fill(RED));
        g.brush = 4;
        g.fill_box([-0.2, 0.3, -0.1], [0.2, 0.7, 0.1], fill(BLUE));
        g.fill_box(
            [-0.5, 0.0, -0.5],
            [0.5, 1.0, 0.5],
            Op::Recolour(Paint::solid(0xFFFFFF), 4),
        );
        assert_eq!(g.colour_at([0.0, 0.5, 0.0]), 0xFFFFFF);
        assert_eq!(g.colour_at([-0.4, 0.5, 0.0]), RED);
        assert_eq!(g.material_at([0.0, 0.5, 0.0]), 4);
    }

    #[test]
    fn component_at_finds_the_one_brick_round_a_point() {
        let mut g = Grid::new([2.0, 1.0, 1.0], 0.1);
        g.brush = 9;
        g.fill_box([-1.0, 0.0, -0.5], [1.0, 1.0, 0.5], fill(RED));
        g.brush = 7;
        // Two bricks with a joint between them.
        g.fill_box([-0.6, 0.2, -0.2], [-0.2, 0.4, 0.2], fill(BLUE));
        g.fill_box([-0.1, 0.2, -0.2], [0.3, 0.4, 0.2], fill(BLUE));
        let (min, max) = g.component_at([-0.4, 0.3, 0.0], 7, 1000).unwrap();
        assert!(min[0] > -0.65 && max[0] < -0.15);
        assert!(g.component_at([0.6, 0.3, 0.0], 7, 1000).is_none());
        // A patch bigger than the cap isn't a brick.
        assert!(g.component_at([0.6, 0.3, 0.0], 9, 50).is_none());
        assert_eq!(
            g.count_material([-1.0, 0.0, -0.5], [1.0, 1.0, 0.5], 7),
            2 * 4 * 2 * 4
        );
    }

    #[test]
    fn see_through_cells_go_in_their_own_mesh() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.brush = 1;
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5], fill(RED));
        g.brush = 4;
        g.fill_box([-0.2, 0.3, -0.5], [0.2, 0.7, 0.5], fill(BLUE));
        let before = g.mesh_chunk(0).quad_count();
        g.set_clear(4, true);
        let solid = g.mesh_chunk(0);
        let glass = g.mesh_chunk_clear(0);
        // No glass in the normal mesh, and the frame round the glass now shows faces.
        assert!(solid.colours.iter().all(|&c| c != BLUE));
        assert!(solid.quad_count() > before);
        // Only glass in the clear mesh, and only where it meets air (its two ends).
        assert!(!glass.colours.is_empty() && glass.colours.iter().all(|&c| c == BLUE));
        assert!(glass.normals.iter().all(|n| n[2].abs() == 1.0));
        let layers = g.remesh_dirty_layers();
        assert_eq!(layers.len(), g.chunk_count());
    }

    #[test]
    fn fracture_keeps_every_cell_and_never_splits_a_brick() {
        let mut g = Grid::new([2.0, 1.0, 1.0], 0.1);
        g.brush = 9;
        g.fill_box([-1.0, 0.0, -0.1], [1.0, 1.0, 0.1], fill(RED));
        g.brush = 7;
        g.fill_box([-0.6, 0.2, -0.1], [-0.2, 0.4, 0.1], fill(BLUE));
        let before = g.filled();
        let seeds = [[-0.4, 0.3, 0.0], [-0.35, 0.35, 0.0], [0.5, 0.5, 0.0]];
        let parts = g.fracture([-1.0, 0.0, -0.5], [1.0, 1.0, 0.5], &seeds, 7, 1.5, 3);
        assert!(parts.len() >= 2);
        assert_eq!(parts.iter().map(|p| p.grid.filled()).sum::<usize>(), before);
        let with_brick = parts
            .iter()
            .filter(|p| {
                (0..p.grid.cells.len())
                    .any(|i| p.grid.cells[i] != EMPTY && p.grid.materials[i] == 7)
            })
            .count();
        assert_eq!(with_brick, 1);
        for p in &parts {
            let size = [p.grid.nx, p.grid.ny, p.grid.nz];
            for (a, cells) in size.into_iter().enumerate() {
                let wide = p.hi[a] - p.lo[a];
                assert!((wide - cells as f32 * 0.1).abs() < 1e-4, "an empty rim");
            }
            for y in 0..size[1] {
                for z in 0..size[2] {
                    for x in 0..size[0] {
                        let cell = p.grid.cells[p.grid.index(x, y, z)];
                        let c = p.grid.centre(x, y, z);
                        let [(i, _), (j, _), (k, _)] = g.range_centres(
                            [0, 1, 2].map(|a| c[a] + p.offset[a] - 0.04),
                            [0, 1, 2].map(|a| c[a] + p.offset[a] + 0.04),
                        );
                        assert!(
                            cell == EMPTY || cell == g.cells[g.index(i, j, k)],
                            "out of place"
                        );
                    }
                }
            }
        }
        let again = g.fracture([-1.0, 0.0, -0.5], [1.0, 1.0, 0.5], &seeds, 7, 1.5, 3);
        let sizes = |f: &[Fragment]| f.iter().map(|p| p.grid.filled()).collect::<Vec<_>>();
        assert_eq!(sizes(&parts), sizes(&again));
    }

    #[test]
    fn a_copied_box_keeps_its_materials() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.brush = 6;
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 1.0, 0.5], fill(BLUE));
        let (copy, _) = g.copy_box([-0.2, 0.2, -0.2], [0.2, 0.6, 0.2]);
        assert_eq!(copy.material(0, 0, 0), 6);
    }

    /// Face area per (colour, normal), in square cells, so float sums compare exactly.
    fn area_by_colour(
        meshes: &[Mesh],
        voxel: f32,
    ) -> std::collections::BTreeMap<(Colour, [i32; 3]), i64> {
        let mut out = std::collections::BTreeMap::new();
        for m in meshes {
            for tri in m.indices.chunks(3) {
                let [a, b, c] = [0, 1, 2].map(|k| m.positions[tri[k] as usize]);
                let ab = sub(b, a);
                let ac = sub(c, a);
                let cross = [
                    ab[1] * ac[2] - ab[2] * ac[1],
                    ab[2] * ac[0] - ab[0] * ac[2],
                    ab[0] * ac[1] - ab[1] * ac[0],
                ];
                let area = dot(cross, cross).sqrt() / 2.0 / (voxel * voxel);
                let n = m.normals[tri[0] as usize].map(|v| v.round() as i32);
                // Two triangles make a quad of whole cells; halves are summed in doubles.
                *out.entry((m.colours[tri[0] as usize], n)).or_insert(0) +=
                    (area * 2.0).round() as i64;
            }
        }
        out
    }

    fn chunk_meshes(g: &Grid) -> Vec<Mesh> {
        (0..g.chunk_count()).map(|id| g.mesh_chunk(id)).collect()
    }

    /// Solid cells' faces that look into air, counted cell by cell (twice, to match the area
    /// sums in half cells).
    fn exposed_faces(g: &Grid) -> i64 {
        let mut count = 0;
        for y in 0..g.ny as i64 {
            for z in 0..g.nz as i64 {
                for x in 0..g.nx as i64 {
                    if g.get(x, y, z) == EMPTY {
                        continue;
                    }
                    for d in [
                        [1, 0, 0],
                        [-1, 0, 0],
                        [0, 1, 0],
                        [0, -1, 0],
                        [0, 0, 1],
                        [0, 0, -1],
                    ] {
                        if g.get(x + d[0], y + d[1], z + d[2]) == EMPTY {
                            count += 2;
                        }
                    }
                }
            }
        }
        count
    }

    /// Models shaped like the kit's: a rock (bumpy blob), a shed (walls, a door and windows
    /// carved out, a roof in another colour), a car (body, cabin, wheels) and a gun at fine
    /// voxels. All are bigger than one chunk.
    fn sample_models() -> Vec<Grid> {
        let jitter = |c: Colour| {
            Op::Fill(Paint {
                colour: c,
                jitter: 0.15,
                seed: 3,
            })
        };
        let mut rock = Grid::new([3.0, 2.0, 2.6], 0.1);
        rock.fill_blob(
            [0.0, 1.0, 0.0],
            [1.4, 0.9, 1.2],
            0.3,
            1.5,
            7,
            jitter(0x777066),
        );
        let mut shed = Grid::new([5.0, 3.6, 4.0], 0.15);
        shed.fill_box([-2.5, 0.0, -2.0], [2.5, 2.8, 2.0], jitter(0x8a6a4a));
        shed.fill_box([-2.3, 0.0, -1.8], [2.3, 2.8, 1.8], Op::Carve);
        shed.fill_box([-0.5, 0.0, -2.1], [0.5, 2.0, -1.7], Op::Carve);
        shed.fill_box([1.0, 1.0, -2.1], [1.8, 1.8, -1.7], Op::Carve);
        shed.fill_box([-2.5, 2.8, -2.0], [2.5, 3.2, 2.0], fill(0x555a60));
        let mut car = Grid::new([2.0, 1.6, 4.2], 0.05);
        car.fill_box([-0.9, 0.3, -2.0], [0.9, 0.9, 2.0], jitter(0x6b2a20));
        car.fill_box([-0.8, 0.9, -0.8], [0.8, 1.4, 0.9], fill(0x99aabb));
        for (x, z) in [(-0.8, -1.3), (0.8, -1.3), (-0.8, 1.3), (0.8, 1.3)] {
            car.fill_ellipsoid([x, 0.35, z], [0.15, 0.35, 0.35], fill(0x202020));
        }
        let mut gun = Grid::new([0.12, 0.3, 1.0], 0.005);
        gun.fill_box([-0.02, 0.15, -0.5], [0.02, 0.2, 0.45], fill(0x303030));
        gun.fill_box([-0.03, 0.05, 0.1], [0.03, 0.17, 0.2], jitter(0x5a4630));
        gun.fill_capsule(
            [0.0, 0.18, -0.48],
            [0.0, 0.18, 0.0],
            0.01,
            0.012,
            fill(0x252525),
        );
        vec![rock, shed, car, gun]
    }

    #[test]
    fn chunk_meshes_cover_the_same_faces_as_the_whole_mesh() {
        for g in sample_models() {
            assert!(g.chunk_count() > 1);
            let whole = area_by_colour(&[g.mesh()], g.voxel);
            let chunked = area_by_colour(&chunk_meshes(&g), g.voxel);
            assert_eq!(chunked, whole);
        }
    }

    #[test]
    fn a_model_never_drawn_can_be_meshed_whole_from_copies() {
        let mut g = Grid::new([12.0, 8.0, 9.0], 0.1);
        g.fill_box([-6.0, 0.0, -4.5], [6.0, 8.0, 4.5], fill(RED));
        let mut at_once = g.clone();
        // Part of the way through drawing it the slow way.
        g.remesh_some(1);
        let taken: Vec<Mesh> = g.take_undrawn().iter().map(|(_, s)| s.mesh().0).collect();
        assert!(g.is_drawn());
        let whole: Vec<Mesh> = at_once
            .remesh_dirty_sections()
            .into_iter()
            .map(|(_, m, _)| m)
            .collect();
        assert_eq!(
            area_by_colour(&taken, g.voxel),
            area_by_colour(&whole, g.voxel)
        );
        g.fill_box([-0.6, 1.5, -5.0], [0.7, 6.6, -3.9], Op::Carve);
        assert!(
            !g.take_edited().is_empty(),
            "an edit later is one of a drawn model"
        );
    }

    #[test]
    fn a_section_meshed_from_its_copy_is_what_the_model_would_draw() {
        let mut g = Grid::new([12.0, 8.0, 9.0], 0.1);
        g.corners = true;
        g.brush = 1;
        g.fill_box([-6.0, 0.0, -4.5], [6.0, 8.0, 4.5], fill(RED));
        g.fill_box([-5.5, 0.5, -4.0], [5.5, 7.5, 4.0], Op::Carve);
        g.brush = 4;
        g.set_clear(4, true);
        g.fill_box([-1.0, 2.0, -4.5], [1.0, 3.0, -4.0], fill(BLUE));
        assert!(g.take_edited().is_empty(), "nothing is drawn yet");
        g.remesh_dirty_sections();
        assert!(g.take_edited().is_empty(), "nothing has changed");
        g.fill_box([-0.6, 1.5, -5.0], [0.7, 6.6, -3.9], Op::Carve);
        let edited = g.take_edited();
        assert!(!edited.is_empty() && g.is_drawn());
        let bounds = |m: &Mesh| {
            [0, 1, 2].map(|a| {
                let v = m.positions.iter().map(|p| (p[a] * 1000.0).round() as i64);
                (v.clone().min(), v.max())
            })
        };
        // Its faces by how their corners are shaded, in place of their colour.
        let shaded = |m: &Mesh| {
            let mut m = m.clone();
            for (colours, s) in m.colours.chunks_mut(4).zip(m.shade.chunks(4)) {
                colours.fill(u32::from_le_bytes([s[0], s[1], s[2], s[3]]));
            }
            area_by_colour(&[m], g.voxel)
        };
        let mut panes = 0;
        for (section, copy) in edited {
            let (mesh, clear) = copy.mesh();
            let whole = g.mesh_chunks_of_section(section);
            let mut whole_clear = Mesh::default();
            for chunk in g.section_chunks(section) {
                whole_clear.append(&g.mesh_chunk_clear(chunk));
            }
            panes += clear.positions.len();
            assert_eq!(
                area_by_colour(std::slice::from_ref(&clear), g.voxel),
                area_by_colour(std::slice::from_ref(&whole_clear), g.voxel),
                "glass of section {section}"
            );
            assert!(shaded(&mesh).len() > 6, "some corners are crowded");
            assert_eq!(
                shaded(&mesh),
                shaded(&whole),
                "corners of section {section}"
            );
            assert_eq!(
                area_by_colour(std::slice::from_ref(&mesh), g.voxel),
                area_by_colour(std::slice::from_ref(&whole), g.voxel),
                "section {section}"
            );
            assert_eq!(bounds(&mesh), bounds(&whole), "section {section}");
        }
        assert!(panes > 0, "the hole left some glass");
    }

    #[test]
    fn section_meshes_cover_the_same_faces_as_the_whole_mesh() {
        for mut g in sample_models() {
            let whole = area_by_colour(&[g.mesh()], g.voxel);
            let sections = g.remesh_dirty_sections();
            assert_eq!(sections.len(), g.section_count());
            let meshes: Vec<Mesh> = sections.into_iter().map(|(_, m, _)| m).collect();
            assert_eq!(area_by_colour(&meshes, g.voxel), whole);
            // Nothing changed: nothing to draw again.
            assert!(g.remesh_dirty_sections().is_empty());
        }
    }

    #[test]
    fn sections_drawn_a_few_chunks_at_a_time_add_up_to_the_whole_mesh() {
        for mut g in sample_models() {
            let whole = area_by_colour(&[g.mesh()], g.voxel);
            let mut meshes = Vec::new();
            let mut ids = Vec::new();
            while !g.is_drawn() {
                if let Some((id, mesh, _)) = g.remesh_some(3) {
                    ids.push(id);
                    meshes.push(mesh);
                }
            }
            ids.sort_unstable();
            assert_eq!(ids, (0..g.section_count()).collect::<Vec<_>>());
            assert_eq!(area_by_colour(&meshes, g.voxel), whole);
        }
    }

    #[test]
    fn an_edit_half_way_through_a_section_is_in_what_gets_drawn() {
        let mut g = Grid::new([12.8, 1.6, 1.6], 0.1);
        g.fill_box([-6.4, 0.0, -0.8], [6.4, 1.6, 0.8], fill(RED));
        assert!(g.remesh_some(2).is_none());
        // One in a chunk that is meshed already, one in a chunk still to come.
        g.fill_box([-6.0, 0.2, -0.2], [-5.6, 0.6, 0.2], Op::Carve);
        g.fill_box([-1.0, 0.2, -0.2], [-0.6, 0.6, 0.2], Op::Carve);
        let drawn = g.remesh_dirty_sections();
        assert_eq!(
            drawn.iter().map(|(id, _, _)| *id).collect::<Vec<_>>(),
            vec![0, 1]
        );
        let meshes: Vec<Mesh> = drawn.into_iter().map(|(_, m, _)| m).collect();
        let whole = area_by_colour(&[g.mesh()], g.voxel);
        assert_eq!(area_by_colour(&meshes, g.voxel), whole);
        assert!(g.is_drawn());
    }

    #[test]
    fn new_section_sizes_half_way_start_over() {
        let mut g = Grid::new([12.8, 1.6, 1.6], 0.1);
        g.fill_box([-6.4, 0.0, -0.8], [6.4, 1.6, 0.8], fill(RED));
        assert!(g.remesh_some(2).is_none());
        g.set_section(1);
        assert_eq!(g.remesh_dirty_sections().len(), g.section_count());
    }

    fn boxes_cell_by_cell(g: &Grid, skip: &[bool; 256]) -> Vec<([f32; 3], [f32; 3])> {
        let keep = |i: usize| g.cells[i] != EMPTY && !skip[g.materials[i] as usize];
        let mut taken = vec![false; g.cells.len()];
        let mut out = Vec::new();
        let o = g.origin();
        for y in 0..g.ny {
            for z in 0..g.nz {
                for x in 0..g.nx {
                    let start = g.index(x, y, z);
                    if taken[start] || !keep(start) {
                        continue;
                    }
                    let free = |x: usize, y: usize, z: usize, taken: &Vec<bool>| {
                        let i = g.index(x, y, z);
                        !taken[i] && keep(i)
                    };
                    let mut x1 = x + 1;
                    while x1 < g.nx && free(x1, y, z, &taken) {
                        x1 += 1;
                    }
                    let mut z1 = z + 1;
                    'grow_z: while z1 < g.nz {
                        for xx in x..x1 {
                            if !free(xx, y, z1, &taken) {
                                break 'grow_z;
                            }
                        }
                        z1 += 1;
                    }
                    let mut y1 = y + 1;
                    'grow_y: while y1 < g.ny {
                        for zz in z..z1 {
                            for xx in x..x1 {
                                if !free(xx, y1, zz, &taken) {
                                    break 'grow_y;
                                }
                            }
                        }
                        y1 += 1;
                    }
                    for yy in y..y1 {
                        for zz in z..z1 {
                            for xx in x..x1 {
                                let i = g.index(xx, yy, zz);
                                taken[i] = true;
                            }
                        }
                    }
                    let v = g.voxel;
                    out.push((
                        [
                            o[0] + x as f32 * v,
                            o[1] + y as f32 * v,
                            o[2] + z as f32 * v,
                        ],
                        [
                            o[0] + x1 as f32 * v,
                            o[1] + y1 as f32 * v,
                            o[2] + z1 as f32 * v,
                        ],
                    ));
                }
            }
        }
        out
    }

    #[test]
    fn re_merging_the_boxes_a_cut_touched_covers_the_same_cells_as_merging_everything() {
        let mut g = Grid::new([4.0, 4.0, 4.0], 0.2);
        g.fill_box(
            [-1.5, 0.4, -1.5],
            [1.5, 3.4, 1.5],
            Op::Fill(Paint::solid(RED)),
        );
        let skip = [false; 256];
        let before = g.boxes(&skip);
        g.fill_ellipsoid([1.4, 1.6, 0.0], [0.9, 0.9, 0.9], Op::Carve);
        let covered = |boxes: &[([f32; 3], [f32; 3])]| -> usize {
            boxes
                .iter()
                .map(|(a, b)| {
                    (0..3)
                        .map(|i| ((b[i] - a[i]) / 0.2).round() as usize)
                        .product::<usize>()
                })
                .sum()
        };
        let mut after = Vec::new();
        for (a, b) in before {
            let (lo, hi) = g.cells_in_box(a, b);
            after.extend(g.boxes_in(lo.map(|c| c as usize), hi.map(|c| c as usize), &skip));
        }
        assert_eq!(covered(&after), g.filled());
        assert!(g.boxes_in([5, 0, 0], [5, 9, 9], &skip).is_empty());
    }

    #[test]
    fn boxes_are_the_ones_a_cell_by_cell_merge_finds() {
        let mut skip = [false; 256];
        skip[2] = true;
        for mut g in sample_models() {
            for k in 0..40u32 {
                let size = [g.nx, g.ny, g.nz].map(|n| n as f32 * g.voxel);
                let at = [0, 1, 2].map(|a| {
                    let across = hash(k, a, 5, 9) - if a == 1 { 0.0 } else { 0.5 };
                    across * size[a as usize]
                });
                let to = add(at, size.map(|v| v * 0.2));
                g.fill_box(at, to, if k % 2 == 0 { Op::Carve } else { Op::Mark(2) });
            }
            let boxes = g.boxes(&skip);
            assert!(boxes.len() > 10);
            assert_eq!(boxes, boxes_cell_by_cell(&g, &skip));
        }
    }

    #[test]
    fn a_box_changes_the_same_cells_and_chunks_as_testing_every_cell() {
        let paint = |colour, jitter| Paint {
            colour,
            jitter,
            seed: 5,
        };
        let ops = [
            Op::Fill(paint(RED, 0.0)),
            Op::Fill(paint(0x808080, 0.2)),
            Op::Carve,
            Op::Paint(paint(BLUE, 0.1)),
            Op::Mark(2),
            Op::CarveMaterial(2),
            Op::Recolour(paint(0x445566, 0.0), 1),
        ];
        let mut fast = Grid::new([4.1, 3.7, 5.3], 0.1);
        let mut slow = fast.clone();
        let mut at = 0;
        let mut roll = |lo: f32, hi: f32| {
            at += 1;
            lo + (hi - lo) * hash(at, 7, 11, 13)
        };
        for k in 0..400 {
            let brush = (k % 3) as u8;
            fast.brush = brush;
            slow.brush = brush;
            // Some thinner than a cell, some past the grid's edges, some inside out.
            let min = [roll(-2.5, 2.0), roll(-0.5, 3.5), roll(-3.0, 2.5)];
            let max = min.map(|v| v + roll(-0.1, 2.0));
            let op = ops[k % ops.len()];
            fast.fill_box(min, max, op);
            slow.apply(min, max, op, |p| {
                (0..3).all(|a| p[a] >= min[a] && p[a] <= max[a])
            });
            assert!(fast.cells == slow.cells, "cells after box {k}");
            assert!(fast.materials == slow.materials, "materials after box {k}");
            assert_eq!(fast.dirty, slow.dirty, "chunks after box {k}");
            fast.dirty.fill(false);
            slow.dirty.fill(false);
        }
    }

    #[test]
    fn sections_group_chunks_and_every_chunk_is_in_one() {
        // 8 x 2 x 3 chunks: 2 x 1 x 1 sections, the second with 4 x 2 x 3 chunks too.
        let g = Grid::new([12.8, 3.2, 4.8], 0.1);
        assert_eq!(g.chunk_count(), 48);
        assert_eq!(g.section_count(), 2);
        let mut seen = vec![0; g.chunk_count()];
        for section in 0..g.section_count() {
            for chunk in g.section_chunks(section) {
                assert_eq!(g.section_of_chunk(chunk), section);
                seen[chunk] += 1;
            }
        }
        assert!(seen.iter().all(|&n| n == 1));
        assert_eq!(g.section_of_chunk(g.chunk_of(63, 0, 0)), 0);
        assert_eq!(g.section_of_chunk(g.chunk_of(64, 0, 0)), 1);
    }

    #[test]
    fn an_edit_joins_only_the_sections_round_it_from_kept_chunk_meshes() {
        let mut g = Grid::new([12.8, 1.6, 1.6], 0.1);
        g.fill_box([-6.4, 0.0, -0.8], [6.4, 1.6, 0.8], fill(RED));
        assert_eq!(g.remesh_dirty_sections().len(), 2);
        // Inside the first section.
        g.set(8, 8, 8, BLUE);
        let again = g.remesh_dirty_sections();
        assert_eq!(
            again.iter().map(|(id, _, _)| *id).collect::<Vec<_>>(),
            vec![0]
        );
        // Across the border between chunks 3 and 4 (x = 0): both sections change.
        g.fill_box([-0.15, 0.2, -0.2], [0.15, 0.5, 0.2], Op::Carve);
        let both = g.remesh_dirty_sections();
        assert_eq!(
            both.iter().map(|(id, _, _)| *id).collect::<Vec<_>>(),
            vec![0, 1]
        );
        // The joined sections hold exactly the faces the whole model has now.
        let meshes: Vec<Mesh> = both.into_iter().map(|(_, m, _)| m).collect();
        let total: i64 = area_by_colour(&meshes, g.voxel).values().sum();
        assert_eq!(total, exposed_faces(&g));
    }

    #[test]
    fn a_model_never_edited_keeps_no_chunk_meshes() {
        let mut g = Grid::new([12.8, 1.6, 1.6], 0.1);
        g.fill_box([-6.4, 0.0, -0.8], [6.4, 1.6, 0.8], fill(RED));
        assert_eq!(g.remesh_dirty_sections().len(), 2);
        assert_eq!(g.kept_sections(), 0);
        assert!(
            g.meshed
                .iter()
                .all(|(m, c)| m.positions.is_empty() && c.positions.is_empty())
        );
    }

    #[test]
    fn only_edited_sections_keep_their_chunk_meshes_and_still_join_right() {
        let mut g = Grid::new([12.8, 1.6, 1.6], 0.1);
        g.fill_box([-6.4, 0.0, -0.8], [6.4, 1.6, 0.8], fill(RED));
        g.remesh_dirty_sections();
        g.set(8, 8, 8, BLUE);
        let first = g.remesh_dirty_sections();
        assert_eq!(g.kept_sections(), 1);
        // A second edit in the same section joins from the kept meshes.
        g.set(20, 8, 8, BLUE);
        let second = g.remesh_dirty_sections();
        assert_eq!(second.len(), 1);
        assert_eq!(first[0].0, second[0].0);
        let untouched = g.mesh_chunks_of_section(1 - second[0].0);
        let mut all: Vec<Mesh> = second.into_iter().map(|(_, m, _)| m).collect();
        all.push(untouched);
        let total: i64 = area_by_colour(&all, g.voxel).values().sum();
        assert_eq!(total, exposed_faces(&g));
    }

    #[test]
    fn smaller_sections_split_a_model_into_more_and_an_edit_touches_one() {
        let mut g = Grid::new([12.8, 3.2, 3.2], 0.1);
        g.fill_box([-6.4, 0.0, -1.6], [6.4, 3.2, 1.6], fill(RED));
        assert_eq!(g.section_count(), 2);
        g.set_section(2);
        // 8 x 2 x 2 chunks in sections of 2: 4 x 1 x 1.
        assert_eq!(g.section_count(), 4);
        assert_eq!(g.remesh_dirty_sections().len(), 4);
        g.set(8, 8, 8, BLUE);
        assert_eq!(g.remesh_dirty_sections().len(), 1);
        g.set_section(0);
        assert_eq!(g.section, 1);
        g.set_section(99);
        assert_eq!(g.section, MAX_SECTION);
    }

    #[test]
    fn see_through_cells_come_back_as_each_sections_clear_mesh() {
        let mut g = Grid::new([3.2, 1.6, 1.6], 0.1);
        g.fill_box([-1.6, 0.0, -0.8], [1.6, 1.6, 0.8], fill(RED));
        g.brush = 7;
        g.fill_box([-0.5, 0.5, -0.8], [0.5, 1.0, -0.7], fill(BLUE));
        g.set_clear(7, true);
        let sections = g.remesh_dirty_sections();
        assert_eq!(sections.len(), 1);
        let (_, mesh, clear) = &sections[0];
        assert!(clear.quad_count() > 0);
        assert!(mesh.colours.iter().all(|&c| c == RED));
        assert!(clear.colours.iter().all(|&c| c == BLUE));
    }

    #[test]
    fn an_edit_dirties_its_chunk_and_a_neighbour_only_across_a_border() {
        let mut g = Grid::new([4.8, 1.6, 1.6], 0.1);
        g.remesh_dirty();
        assert!(g.dirty_chunks().is_empty());
        // Middle of the first chunk.
        g.set(8, 8, 8, RED);
        assert_eq!(g.dirty_chunks(), vec![g.chunk_of(8, 8, 8)]);
        g.remesh_dirty();
        // Last cell of chunk 0 along x: chunk 1 shares that face.
        g.set(15, 8, 8, RED);
        assert_eq!(
            g.dirty_chunks(),
            vec![g.chunk_of(15, 8, 8), g.chunk_of(16, 8, 8)]
        );
        g.remesh_dirty();
        // First cell of chunk 2 along x.
        g.set(32, 4, 4, BLUE);
        assert_eq!(
            g.dirty_chunks(),
            vec![g.chunk_of(31, 4, 4), g.chunk_of(32, 4, 4)]
        );
        g.remesh_dirty();
        // Writing what is already there changes nothing.
        g.set(32, 4, 4, BLUE);
        assert!(g.dirty_chunks().is_empty());
    }

    #[test]
    fn carving_through_a_chunk_border_leaves_every_face_once() {
        let mut g = Grid::new([4.0, 2.0, 4.0], 0.1);
        g.fill_box([-2.0, 0.0, -2.0], [2.0, 2.0, 2.0], fill(RED));
        g.remesh_dirty();
        // Chunk borders at cells 16 and 32 (metres -0.4 and 1.2 on x and z, 1.6 on y).
        g.fill_ellipsoid([-0.4, 1.6, -0.4], [0.55, 0.45, 0.35], Op::Carve);
        g.fill_box([1.1, 0.2, -2.0], [1.3, 0.5, 2.0], Op::Carve);
        let mut meshes = chunk_meshes(&g);
        let total: i64 = area_by_colour(&meshes, g.voxel).values().sum();
        assert_eq!(total, exposed_faces(&g));
        // Rebuilding only the dirty chunks gives the same faces as rebuilding them all.
        let mut patched = Grid::new([4.0, 2.0, 4.0], 0.1);
        patched.fill_box([-2.0, 0.0, -2.0], [2.0, 2.0, 2.0], fill(RED));
        meshes = chunk_meshes(&patched);
        patched.remesh_dirty();
        patched.fill_ellipsoid([-0.4, 1.6, -0.4], [0.55, 0.45, 0.35], Op::Carve);
        patched.fill_box([1.1, 0.2, -2.0], [1.3, 0.5, 2.0], Op::Carve);
        for (id, m) in patched.remesh_dirty() {
            meshes[id] = m;
        }
        assert_eq!(
            area_by_colour(&meshes, g.voxel),
            area_by_colour(&[g.mesh()], g.voxel)
        );
    }

    #[test]
    fn rgba_slices_run_z_then_y_then_x_with_air_transparent() {
        let mut g = Grid::new([0.3, 0.2, 0.4], 0.1);
        assert_eq!([g.nx, g.ny, g.nz], [3, 2, 4]);
        g.set(2, 1, 3, 0x123456);
        g.set(0, 0, 0, 0xff0000);
        let bytes = g.rgba_slices();
        assert_eq!(bytes.len(), 3 * 2 * 4 * 4);
        let at = |x: usize, y: usize, z: usize| ((z * 2 + y) * 3 + x) * 4;
        assert_eq!(
            &bytes[at(2, 1, 3)..at(2, 1, 3) + 4],
            &[0x12, 0x34, 0x56, 255]
        );
        assert_eq!(&bytes[at(0, 0, 0)..at(0, 0, 0) + 4], &[0xff, 0, 0, 255]);
        assert_eq!(&bytes[at(1, 0, 2)..at(1, 0, 2) + 4], &[0, 0, 0, 0]);
    }

    #[test]
    fn brick_occupancy_marks_only_bricks_with_something_in_them() {
        let mut g = Grid::new([1.0, 0.5, 0.9], 0.1);
        assert_eq!([g.nx, g.ny, g.nz], [10, 5, 9]);
        g.set(9, 4, 8, 0xffffff);
        g.set(0, 0, 0, 0xffffff);
        let (bytes, size) = g.brick_occupancy(4);
        assert_eq!(size, [3, 2, 3]);
        let at = |x: usize, y: usize, z: usize| (z * 2 + y) * 3 + x;
        assert_eq!(bytes[at(2, 1, 2)], 255);
        assert_eq!(bytes[at(0, 0, 0)], 255);
        assert_eq!(bytes.iter().filter(|&&b| b == 255).count(), 2);
    }

    #[test]
    fn the_atlas_holds_every_filled_cell_where_the_indirection_says() {
        let mut g = Grid::new([1.3, 0.9, 1.1], 0.1);
        g.set(0, 0, 0, 0xff0000);
        g.set(12, 8, 10, 0x00ff00);
        g.set(5, 4, 5, 0x000000);
        let a = g.brick_atlas(4, 2);
        assert_eq!(a.bricks, [4, 3, 3]);
        assert_eq!(a.used, 3);
        assert_eq!(a.cells, [8, 8, 4]);
        let lookup = |x: usize, y: usize, z: usize| -> u16 {
            let id = ((z / 4) * a.bricks[1] + y / 4) * a.bricks[0] + x / 4;
            let ind = &a.indirection[id * 4..id * 4 + 4];
            if ind[3] == 0 {
                return 0;
            }
            let at = [
                ind[0] as usize * 4 + x % 4,
                ind[1] as usize * 4 + y % 4,
                ind[2] as usize * 4 + z % 4,
            ];
            let i = ((at[2] * a.cells[1] + at[1]) * a.cells[0] + at[0]) * 2;
            a.atlas[i] as u16 | (a.atlas[i + 1] as u16) << 8
        };
        for z in 0..g.nz {
            for y in 0..g.ny {
                for x in 0..g.nx {
                    let c = g.get(x as i64, y as i64, z as i64);
                    assert_eq!(lookup(x, y, z), pack565(c), "cell {x} {y} {z}");
                }
            }
        }
        // Black stays filled; air is the only zero.
        assert_ne!(lookup(5, 4, 5), 0);
        assert_eq!(pack565(0xff0000), 0xF800);
        assert_eq!(pack565(0x00ff00), 0x07E0);
    }

    #[test]
    fn a_copied_box_holds_the_same_cells_where_they_were() {
        let mut g = Grid::new([2.0, 1.0, 2.0], 0.1);
        g.fill_box([-1.0, 0.0, -1.0], [1.0, 0.5, 1.0], fill(RED));
        g.fill_box([0.2, 0.0, 0.2], [0.4, 0.3, 0.6], fill(BLUE));
        let (copy, at) = g.copy_box([0.0, 0.0, 0.0], [0.6, 0.4, 0.8]);
        assert_eq!((copy.nx, copy.ny, copy.nz), (6, 4, 8));
        for y in 0..copy.ny {
            for z in 0..copy.nz {
                for x in 0..copy.nx {
                    let here = copy.centre(x, y, z);
                    let there = [here[0] + at[0], here[1] + at[1], here[2] + at[2]];
                    let (sx, sy, sz) = (
                        ((there[0] + 1.0) / 0.1).floor() as i64,
                        (there[1] / 0.1).floor() as i64,
                        ((there[2] + 1.0) / 0.1).floor() as i64,
                    );
                    assert_eq!(copy.get(x as i64, y as i64, z as i64), g.get(sx, sy, sz));
                }
            }
        }
        assert_eq!(copy.filled(), 6 * 4 * 8);
    }

    /// Corner levels of the vertices of `m` at `at` on faces facing `normal`.
    fn levels_at(m: &Mesh, at: [f32; 3], normal: [f32; 3]) -> Vec<u8> {
        (0..m.positions.len())
            .filter(|&i| {
                m.normals[i] == normal && (0..3).all(|a| (m.positions[i][a] - at[a]).abs() < 1e-4)
            })
            .map(|i| m.shade[i])
            .collect()
    }

    /// Face area per (colour, normal, corner levels) in square cells, quad by quad.
    fn area_by_shade(
        meshes: &[Mesh],
        voxel: f32,
    ) -> std::collections::BTreeMap<(Colour, [i32; 3], [u8; 4]), i64> {
        let mut out = std::collections::BTreeMap::new();
        for m in meshes {
            for q in (0..m.positions.len()).step_by(4) {
                let du = sub(m.positions[q + 1], m.positions[q]);
                let dv = sub(m.positions[q + 3], m.positions[q]);
                let area =
                    (dot(du, du).sqrt() * dot(dv, dv).sqrt() / (voxel * voxel)).round() as i64;
                let n = m.normals[q].map(|v| v.round() as i32);
                let l = [m.shade[q], m.shade[q + 1], m.shade[q + 2], m.shade[q + 3]];
                *out.entry((m.colours[q], n, l)).or_insert(0) += area;
            }
        }
        out
    }

    #[test]
    fn corner_levels_follow_the_rule() {
        assert_eq!(corner_level(false, false, false), 3);
        assert_eq!(corner_level(false, false, true), 2);
        assert_eq!(corner_level(true, false, false), 2);
        assert_eq!(corner_level(true, false, true), 1);
        assert_eq!(corner_level(true, true, false), 0);
        assert_eq!(corner_level(true, true, true), 0);
    }

    #[test]
    fn a_cube_on_an_open_plane_is_open_at_every_top_corner() {
        let mut g = Grid::new([1.0, 0.5, 1.0], 0.1);
        g.corners = true;
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 0.1, 0.5], fill(BLUE));
        // One cell, x and z from 0 to 0.1, standing on the plane.
        g.fill_box([0.0, 0.1, 0.0], [0.1, 0.2, 0.1], fill(RED));
        let m = g.mesh();
        for at in [
            [0.0, 0.2, 0.0],
            [0.1, 0.2, 0.0],
            [0.1, 0.2, 0.1],
            [0.0, 0.2, 0.1],
        ] {
            assert_eq!(
                levels_at(&m, at, [0.0, 1.0, 0.0]),
                vec![OPEN],
                "top corner {at:?}"
            );
        }
        // The plane darkens where it meets the cube: its corners touch the cube's edges.
        let foot = levels_at(&m, [0.0, 0.1, 0.0], [0.0, 1.0, 0.0]);
        assert!(
            !foot.is_empty() && foot.iter().all(|&l| l < OPEN),
            "{foot:?}"
        );
        // With shading off every corner is open.
        g.corners = false;
        assert!(g.mesh().shade.iter().all(|&l| l == OPEN));
    }

    #[test]
    fn an_inside_corner_closes_and_its_edges_darken() {
        // A floor with two walls meeting at x = 0, z = 0 (an L seen from above).
        let mut g = Grid::new([2.0, 1.0, 2.0], 0.1);
        g.corners = true;
        g.fill_box([-1.0, 0.0, -1.0], [1.0, 0.1, 1.0], fill(BLUE));
        g.fill_box([-0.1, 0.1, -0.1], [0.0, 0.6, 1.0], fill(BLUE));
        g.fill_box([-0.1, 0.1, -0.1], [1.0, 0.6, 0.0], fill(BLUE));
        let m = g.mesh();
        let up = [0.0, 1.0, 0.0];
        // The floor's vertex tucked into the corner between the two walls.
        assert_eq!(levels_at(&m, [0.0, 0.1, 0.0], up), vec![0]);
        // Along the foot of each wall, away from the corner (merged faces only have vertices
        // at their ends, so look at whichever lie on the wall's foot).
        for axis in [0, 2] {
            let along: Vec<u8> = (0..m.positions.len())
                .filter(|&i| {
                    let p = m.positions[i];
                    m.normals[i] == up
                        && (p[1] - 0.1).abs() < 1e-4
                        && p[axis].abs() < 1e-4
                        && p[2 - axis] > 0.05
                        && p[2 - axis] < 0.95
                })
                .map(|i| m.shade[i])
                .collect();
            assert!(
                !along.is_empty() && along.iter().all(|&x| x == 1 || x == 2),
                "axis {axis}: {along:?}"
            );
        }
        // Open floor far from both walls.
        assert!(
            levels_at(&m, [0.8, 0.1, 0.8], up)
                .iter()
                .all(|&x| x == OPEN)
        );
    }

    #[test]
    fn faces_with_different_corner_levels_do_not_merge() {
        let mut g = Grid::new([1.0, 0.4, 0.2], 0.1);
        g.fill_box([-0.5, 0.0, -0.1], [0.5, 0.1, 0.1], fill(RED));
        let plain = g.mesh().quad_count();
        g.fill_box([-0.5, 0.1, -0.1], [-0.4, 0.2, 0.1], fill(RED));
        g.corners = false;
        let without = g.mesh().quad_count();
        g.corners = true;
        let with = g.mesh().quad_count();
        assert_eq!(plain, 6);
        // The strip's top next to the block is darker than the rest, so it is its own quad.
        assert!(with > without, "{with} vs {without}");
    }

    #[test]
    fn shaded_chunk_meshes_match_the_whole_shaded_mesh() {
        for mut g in sample_models() {
            g.corners = true;
            let whole = area_by_shade(&[g.mesh()], g.voxel);
            let chunked = area_by_shade(&chunk_meshes(&g), g.voxel);
            assert_eq!(chunked, whole);
        }
    }

    #[test]
    fn capped_runs_split_long_faces_along_z() {
        let mut g = Grid::new([0.4, 0.4, 4.0], 0.1);
        g.fill_box([-0.2, 0.0, -2.0], [0.2, 0.2, 2.0], fill(RED));
        assert_eq!(g.mesh().quad_count(), 6);
        // 40 cells long, at most 10 per face: top, bottom and both sides split in four.
        assert_eq!(g.mesh_max_run(10).quad_count(), 2 + 4 * 4);
    }

    #[test]
    fn grid_size_follows_the_voxel_size() {
        let g = Grid::new([1.0, 2.0, 0.5], 0.1);
        assert_eq!((g.nx, g.ny, g.nz), (10, 20, 5));
    }

    #[test]
    fn huge_requests_are_clamped() {
        let g = Grid::new([1000.0, 1000.0, 1000.0], 0.01);
        assert!(g.nx * g.ny * g.nz <= MAX_CELLS);
    }

    #[test]
    fn a_solid_box_meshes_to_six_quads() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.fill_box([-0.3, 0.2, -0.3], [0.3, 0.8, 0.3], fill(RED));
        assert_eq!(g.filled(), 6 * 6 * 6);
        assert_eq!(g.mesh().quad_count(), 6);
    }

    #[test]
    fn touching_boxes_share_no_inner_faces() {
        let mut g = Grid::new([2.0, 1.0, 1.0], 0.1);
        g.fill_box([-0.5, 0.0, -0.2], [0.0, 0.4, 0.2], fill(RED));
        g.fill_box([0.0, 0.0, -0.2], [0.5, 0.4, 0.2], fill(RED));
        // Same colour: one merged box.
        assert_eq!(g.mesh().quad_count(), 6);
        g.fill_box([0.0, 0.0, -0.2], [0.5, 0.4, 0.2], fill(BLUE));
        // Two colours: the shared wall stays hidden, the four long sides split in two.
        assert_eq!(g.mesh().quad_count(), 10);
    }

    #[test]
    fn carving_makes_air_and_paint_only_touches_filled_cells() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.fill_box([-0.5, 0.0, -0.5], [0.5, 0.5, 0.5], fill(RED));
        g.fill_box([-0.1, 0.0, -0.1], [0.1, 0.5, 0.1], Op::Carve);
        assert_eq!(g.filled(), 100 * 5 - 4 * 5);
        g.fill_box(
            [-0.5, 0.5, -0.5],
            [0.5, 1.0, 0.5],
            Op::Paint(Paint::solid(BLUE)),
        );
        assert_eq!(g.get(0, 7, 0), EMPTY);
    }

    #[test]
    fn capsules_and_ellipsoids_fill_roughly_their_volume() {
        let mut g = Grid::new([2.0, 2.0, 2.0], 0.05);
        g.fill_ellipsoid([0.0, 1.0, 0.0], [0.5, 0.5, 0.5], fill(RED));
        let volume = g.filled() as f32 * 0.05f32.powi(3);
        let sphere = 4.0 / 3.0 * std::f32::consts::PI * 0.125;
        assert!(
            (volume - sphere).abs() / sphere < 0.1,
            "{volume} vs {sphere}"
        );
        let mut c = Grid::new([1.0, 2.0, 1.0], 0.05);
        c.fill_capsule([0.0, 0.2, 0.0], [0.0, 1.8, 0.0], 0.2, 0.2, fill(RED));
        assert!(c.filled() > 0);
    }

    #[test]
    fn fills_outside_the_grid_are_clipped() {
        let mut g = Grid::new([1.0, 1.0, 1.0], 0.1);
        g.fill_box([-5.0, -5.0, -5.0], [5.0, 5.0, 5.0], fill(RED));
        assert_eq!(g.filled(), 1000);
    }

    #[test]
    fn jitter_varies_brightness_but_stays_near_the_colour() {
        let p = Paint {
            colour: 0x808080,
            jitter: 0.2,
            seed: 3,
        };
        let a = p.at(1, 2, 3);
        let b = p.at(4, 5, 6);
        assert_ne!(a, b);
        let r = (a >> 16) & 0xFF;
        assert!((100..=160).contains(&r));
    }

    #[test]
    fn noise_is_smooth_and_seeded() {
        let a = noise3([1.25, 2.5, 3.75], 7);
        let b = noise3([1.26, 2.5, 3.75], 7);
        assert!((a - b).abs() < 0.05);
        assert!((0.0..=1.0).contains(&a));
        assert_ne!(noise3([1.25, 2.5, 3.75], 8), a);
    }

    #[test]
    fn blobs_are_seeded() {
        let mut a = Grid::new([2.0, 2.0, 2.0], 0.05);
        a.fill_blob([0.0, 1.0, 0.0], [0.6, 0.5, 0.6], 0.3, 3.0, 1, fill(RED));
        let mut b = Grid::new([2.0, 2.0, 2.0], 0.05);
        b.fill_blob([0.0, 1.0, 0.0], [0.6, 0.5, 0.6], 0.3, 3.0, 2, fill(RED));
        assert_ne!(a.filled(), b.filled());
    }
}
