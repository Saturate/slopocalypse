//! gdext binding for voxkit_core: GDScript gets `VoxelModel`, a grid generators fill with
//! shapes in metres and turn into an ArrayMesh.

// gdext's entry point must be an `unsafe impl` and its macro drops item-level allows, so
// binding crates allow unsafe at crate level. Pure crates keep it denied; keep logic there.
#![allow(unsafe_code)]

use godot::init::InitStage;
use godot::prelude::*;
use meshers::Buffers;
use std::sync::RwLock;
use voxkit_core::edits::Edit;
use voxkit_core::heap;
use voxkit_core::{Colour, Grid, Mesh, OPEN, Op, Paint};

/// Brightness per corner level (0 tucked in to 3 open) when corner shading is on, for every
/// mesh this extension makes. Set once from voxkit's data by `VoxelModel.set_corner_shading`.
static SHADING: RwLock<Option<[f32; 4]>> = RwLock::new(None);

fn shading() -> Option<[f32; 4]> {
    SHADING.read().map_or(None, |s| *s)
}

struct VoxkitExtension;

#[gdextension]
unsafe impl ExtensionLibrary for VoxkitExtension {
    fn on_stage_deinit(stage: InitStage) {
        if stage == InitStage::Scene {
            meshers::stop();
        }
    }
}

/// GDScript: `var m := VoxelModel.new(); m.setup(Vector3(2, 10, 2), 0.1)`, then fills, then
/// `mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, m.mesh_arrays())`.
/// Colours are sRGB; `jitter` (0 to 1) varies each cell's brightness, seeded by `seed`.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct VoxelModel {
    grid: Option<Grid>,
    /// Multiplies every fill's colour jitter: 0 gives flat colours, 1 what the generator asked.
    #[init(val = 1.0)]
    jitter_scale: f32,
    /// How the model stands up, once `support_start` asked.
    standing: standing::Standing,
    base: Base<RefCounted>,
}

#[godot_api]
impl VoxelModel {
    /// A model `size` metres across (x, y, z) at `voxel` metres per cell. y starts at the
    /// ground; x and z are centred.
    #[func]
    fn setup(&mut self, size: Vector3, voxel: f32) {
        self.grid = Some(Grid::new(v3(size), voxel));
    }

    #[func]
    fn fill_box(&mut self, min: Vector3, max: Vector3, colour: Color, jitter: f32, seed: i64) {
        self.with(|g, k| g.fill_box(v3(min), v3(max), Op::Fill(paint(colour, jitter * k, seed))));
    }

    #[func]
    fn fill_ellipsoid(
        &mut self,
        centre: Vector3,
        radii: Vector3,
        colour: Color,
        jitter: f32,
        seed: i64,
    ) {
        self.with(|g, k| {
            g.fill_ellipsoid(
                v3(centre),
                v3(radii),
                Op::Fill(paint(colour, jitter * k, seed)),
            )
        });
    }

    #[func]
    #[allow(clippy::too_many_arguments)]
    fn fill_capsule(
        &mut self,
        a: Vector3,
        b: Vector3,
        ra: f32,
        rb: f32,
        colour: Color,
        jitter: f32,
        seed: i64,
    ) {
        self.with(|g, k| {
            g.fill_capsule(
                v3(a),
                v3(b),
                ra,
                rb,
                Op::Fill(paint(colour, jitter * k, seed)),
            )
        });
    }

    #[func]
    #[allow(clippy::too_many_arguments)]
    fn fill_cylinder(
        &mut self,
        base: Vector3,
        radius: f32,
        height: f32,
        colour: Color,
        jitter: f32,
        seed: i64,
    ) {
        self.with(|g, k| {
            g.fill_cylinder(
                v3(base),
                radius,
                height,
                Op::Fill(paint(colour, jitter * k, seed)),
            )
        });
    }

    /// An ellipsoid with a noisy surface: `bumps` is how far (as a share of the radius) the
    /// noise pushes it in and out, `frequency` how many bumps per metre.
    #[func]
    #[allow(clippy::too_many_arguments)]
    fn fill_blob(
        &mut self,
        centre: Vector3,
        radii: Vector3,
        bumps: f32,
        frequency: f32,
        colour: Color,
        jitter: f32,
        seed: i64,
    ) {
        let s = seed as u32;
        self.with(|g, k| {
            g.fill_blob(
                v3(centre),
                v3(radii),
                bumps,
                frequency,
                s,
                Op::Fill(paint(colour, jitter * k, seed)),
            )
        });
    }

    #[func]
    fn carve_box(&mut self, min: Vector3, max: Vector3) {
        self.with(|g, _| g.fill_box(v3(min), v3(max), Op::Carve));
    }

    #[func]
    fn carve_ellipsoid(&mut self, centre: Vector3, radii: Vector3) {
        self.with(|g, _| g.fill_ellipsoid(v3(centre), v3(radii), Op::Carve));
    }

    #[func]
    fn carve_capsule(&mut self, a: Vector3, b: Vector3, ra: f32, rb: f32) {
        self.with(|g, _| g.fill_capsule(v3(a), v3(b), ra, rb, Op::Carve));
    }

    /// Recolours only cells that are already filled inside the box (markings, moss, dirt).
    #[func]
    fn paint_box(&mut self, min: Vector3, max: Vector3, colour: Color, jitter: f32, seed: i64) {
        self.with(|g, k| g.fill_box(v3(min), v3(max), Op::Paint(paint(colour, jitter * k, seed))));
    }

    #[func]
    fn paint_ellipsoid(
        &mut self,
        centre: Vector3,
        radii: Vector3,
        colour: Color,
        jitter: f32,
        seed: i64,
    ) {
        self.with(|g, k| {
            g.fill_ellipsoid(
                v3(centre),
                v3(radii),
                Op::Paint(paint(colour, jitter * k, seed)),
            )
        });
    }

    /// The material index every fill after this call writes into its cells (see
    /// `VoxMaterials` for the names); 0 is "default".
    #[func]
    fn set_material(&mut self, index: i64) {
        self.with(|g, _| g.brush = index.clamp(0, 255) as u8);
    }

    /// Sets the material of the filled cells inside the box, leaving their colour.
    #[func]
    fn mark_box(&mut self, min: Vector3, max: Vector3, index: i64) {
        self.with(|g, _| g.fill_box(v3(min), v3(max), Op::Mark(index.clamp(0, 255) as u8)));
    }

    /// Material index of the cell holding `point` (model space); 0 for air and outside. A
    /// hit point lies on a face, so callers step half a voxel into the surface first.
    #[func]
    fn material_at(&self, point: Vector3) -> i64 {
        self.grid
            .as_ref()
            .map_or(0, |g| g.material_at(v3(point)) as i64)
    }

    /// Colour of the cell holding `point` (model space); fully transparent for air.
    #[func]
    fn colour_at(&self, point: Vector3) -> Color {
        match self.grid.as_ref().map(|g| g.colour_at(v3(point))) {
            Some(c) if c != voxkit_core::EMPTY => to_color(c),
            _ => Color::from_rgba(0.0, 0.0, 0.0, 0.0),
        }
    }

    /// The material most filled cells inside the box have (model space), 0 when none has
    /// one: a wall piece's main material.
    #[func]
    fn dominant_material(&self, min: Vector3, max: Vector3) -> i64 {
        self.grid
            .as_ref()
            .map_or(0, |g| g.dominant_material(v3(min), v3(max)) as i64)
    }

    /// The filled cells merged into few `AABB`s (model space) for collision, leaving out
    /// cells of the materials in `skip` (glass, furniture).
    #[func]
    fn collision_boxes(&self, skip: PackedInt32Array) -> Array<Aabb> {
        let mut out = Array::new();
        if let Some(g) = self.grid.as_ref() {
            for b in g.boxes(&left_out(&skip)) {
                out.push(aabb(b));
            }
        }
        out
    }

    /// What is left of `boxes` (from `collision_boxes`) after an edit: the cells still filled
    /// inside each, merged again. Touches nothing outside them, so a hole in a wall doesn't
    /// cost the whole building.
    #[func]
    fn collision_boxes_within(&self, boxes: Array<Aabb>, skip: PackedInt32Array) -> Array<Aabb> {
        let mut out = Array::new();
        if let Some(g) = self.grid.as_ref() {
            let leave = left_out(&skip);
            for b in boxes.iter_shared() {
                let (lo, hi) = g.cells_in_box(v3(b.position), v3(b.position + b.size));
                let cell = |c: [i64; 3]| c.map(|a| a.max(0) as usize);
                for left in g.boxes_in(cell(lo), cell(hi), &leave) {
                    out.push(aabb(left));
                }
            }
        }
        out
    }

    /// Each connected patch of material `index`, as an `AABB` in model space, in the same
    /// order on every instance (panes of glass, numbered alike everywhere).
    #[func]
    fn components(&self, index: i64) -> Array<Aabb> {
        let mut out = Array::new();
        if let Some(g) = self.grid.as_ref() {
            for (min, max) in g.components(index.clamp(0, 255) as u8) {
                let lo = Vector3::new(min[0], min[1], min[2]);
                let hi = Vector3::new(max[0], max[1], max[2]);
                out.push(Aabb::new(lo, hi - lo));
            }
        }
        out
    }

    /// The connected patch of material `index` holding the cell at `point` (model space), as
    /// an `AABB`, or an empty `AABB` when that cell isn't that material or the patch is more
    /// than `cap` cells (a brick, not a wall).
    #[func]
    fn component_at(&self, point: Vector3, index: i64, cap: i64) -> Aabb {
        let found = self.grid.as_ref().and_then(|g| {
            g.component_at(v3(point), index.clamp(0, 255) as u8, cap.max(1) as usize)
        });
        match found {
            Some((min, max)) => {
                let lo = Vector3::new(min[0], min[1], min[2]);
                Aabb::new(lo, Vector3::new(max[0], max[1], max[2]) - lo)
            }
            None => Aabb::default(),
        }
    }

    /// How many filled cells of material `index` have their centres inside the box.
    #[func]
    fn count_material(&self, min: Vector3, max: Vector3, index: i64) -> i64 {
        self.grid.as_ref().map_or(0, |g| {
            g.count_material(v3(min), v3(max), index.clamp(0, 255) as u8) as i64
        })
    }

    /// Empties the cells of material `index` inside the box, leaving every other material.
    #[func]
    fn carve_material_box(&mut self, min: Vector3, max: Vector3, index: i64) {
        self.with(|g, _| {
            g.fill_box(
                v3(min),
                v3(max),
                Op::CarveMaterial(index.clamp(0, 255) as u8),
            )
        });
    }

    /// Recolours only the cells of material `index` inside the ellipsoid (a crack mark).
    #[func]
    fn recolour_ellipsoid(&mut self, centre: Vector3, radii: Vector3, colour: Color, index: i64) {
        self.with(|g, _| {
            g.fill_ellipsoid(
                v3(centre),
                v3(radii),
                Op::Recolour(paint(colour, 0.0, 0), index.clamp(0, 255) as u8),
            )
        });
    }

    /// Breaks the cells inside the box into fragments round `seeds` (model space), ragged by up
    /// to `jag` voxels; touching cells of material `unit` (bricks) stay together. Returns
    /// `[{model, offset, lo, hi}]` in seed order (seeds that got nothing are left out): each
    /// fragment as its own model, where its origin sits in this one, and its filled bounds.
    #[func]
    fn fracture(
        &self,
        min: Vector3,
        max: Vector3,
        seeds: PackedVector3Array,
        unit: i64,
        jag: f32,
        seed: i64,
    ) -> VarArray {
        let mut out = VarArray::new();
        let Some(grid) = self.grid.as_ref() else {
            return out;
        };
        let points: Vec<[f32; 3]> = seeds.as_slice().iter().map(|p| v3(*p)).collect();
        for f in grid.fracture(
            v3(min),
            v3(max),
            &points,
            unit.clamp(0, 255) as u8,
            jag,
            seed as u32,
        ) {
            let model = Gd::from_init_fn(|base| VoxelModel {
                standing: Default::default(),
                base,
                grid: Some(f.grid),
                jitter_scale: self.jitter_scale,
            });
            let mut d = VarDictionary::new();
            d.set("model", &model);
            d.set(
                "offset",
                Vector3::new(f.offset[0], f.offset[1], f.offset[2]),
            );
            d.set("lo", Vector3::new(f.lo[0], f.lo[1], f.lo[2]));
            d.set("hi", Vector3::new(f.hi[0], f.hi[1], f.hi[2]));
            out.push(&d.to_variant());
        }
        out
    }

    /// Scales the colour jitter of every fill after this call (0 = flat colours).
    #[func]
    fn set_jitter_scale(&mut self, scale: f32) {
        self.jitter_scale = scale.max(0.0);
    }

    #[func]
    fn voxel_count(&self) -> i64 {
        self.grid.as_ref().map_or(0, |g| g.filled() as i64)
    }

    /// Applies integer edits made by the `edit_*` functions (see voxkit_core::edits). Bytes
    /// that don't read as edits change nothing and return false.
    #[func]
    fn apply_edits(&mut self, bytes: PackedByteArray) -> bool {
        let Ok(edits) = Edit::decode_all(bytes.as_slice()) else {
            return false;
        };
        if let Some(g) = self.grid.as_mut() {
            g.apply_edits(&edits);
        }
        true
    }

    /// What each material carries, for every model, in the order of `materials.json`: density,
    /// then the weight standing on it, hanging from it and handed on sideways, in kilograms
    /// per square metre (docs/decisions/0036).
    #[func]
    fn set_material_strengths(values: PackedInt32Array) {
        standing::set_materials(values.as_slice());
    }

    /// Starts working out, on a thread of its own, what of the model nothing holds up any
    /// more: cells changed since the last time are read here first. False while an earlier one
    /// is still out, and without materials or a model.
    #[func]
    fn support_start(&mut self, strength: i64, warn: i64) -> bool {
        self.grid
            .as_mut()
            .is_some_and(|g| self.standing.start(g, strength, warn))
    }

    /// Whether `support_take` has something to give.
    #[func]
    fn support_ready(&self) -> bool {
        self.standing.ready()
    }

    /// What `support_start` found, once. `falls`: pieces, heaviest first, each `{edits, box,
    /// centre, kilos, drop, footprint}` in the model's space; `edits` take it out, `drop` is how
    /// many metres it falls before it lands, `footprint` the middles (x, z) of the 4 x 4 voxel
    /// columns it is in. `strained`: the boxes of what would fall at the `warn` share.
    /// `unfinished`: it was too much to work out, and nothing falls. Empty while still working.
    #[func]
    fn support_take(&mut self) -> VarDictionary {
        let mut out = VarDictionary::new();
        if let (Some(grid), Some(found)) = (self.grid.as_ref(), self.standing.take()) {
            out.set("unfinished", found.unfinished);
            out.set("falls", &standing::pieces(grid, &found.falls));
            out.set("strained", &standing::boxes(grid, &found.strained));
        }
        out
    }

    /// How many edits `bytes` holds, or -1 when they don't read as edits.
    #[func]
    fn edit_count(bytes: PackedByteArray) -> i64 {
        Edit::decode_all(bytes.as_slice()).map_or(-1, |e| e.len() as i64)
    }

    /// Empty every cell within squared distance `r2` (in cells) of `cell`.
    #[func]
    fn edit_cut_sphere(cell: Vector3i, r2: i64) -> PackedByteArray {
        encode(Edit::CutSphere {
            centre: i16s(cell),
            r2: r2.clamp(0, u16::MAX as i64) as u16,
        })
    }

    /// Empty every cell in `lo..hi` (cells, `hi` exclusive).
    #[func]
    fn edit_cut_box(lo: Vector3i, hi: Vector3i) -> PackedByteArray {
        encode(Edit::CutBox {
            lo: i16s(lo),
            hi: i16s(hi),
        })
    }

    /// Empty the cells of material `index` in `lo..hi`.
    #[func]
    fn edit_cut_material(lo: Vector3i, hi: Vector3i, index: i64) -> PackedByteArray {
        encode(Edit::CutMaterial {
            lo: i16s(lo),
            hi: i16s(hi),
            m: index.clamp(0, 255) as u8,
        })
    }

    /// Recolour the cells of material `index` within squared distance `r2` of `cell`.
    #[func]
    fn edit_recolour(cell: Vector3i, r2: i64, colour: Color, index: i64) -> PackedByteArray {
        encode(Edit::Recolour {
            centre: i16s(cell),
            r2: r2.clamp(0, u16::MAX as i64) as u16,
            colour: colour_of(colour),
            m: index.clamp(0, 255) as u8,
        })
    }

    /// In `lo..hi`, empty each cell of material `loose` with no face neighbour of material
    /// `holder`.
    #[func]
    fn edit_cut_loose(lo: Vector3i, hi: Vector3i, loose: i64, holder: i64) -> PackedByteArray {
        encode(Edit::CutLoose {
            lo: i16s(lo),
            hi: i16s(hi),
            loose: loose.clamp(0, 255) as u8,
            holder: holder.clamp(0, 255) as u8,
        })
    }

    /// Empty about a sphere of squared radius `r2` (cells) round `cell`, with a broken edge.
    #[func]
    fn edit_tear(cell: Vector3i, r2: i64, seed: i64) -> PackedByteArray {
        encode(Edit::Tear {
            centre: i16s(cell),
            r2: r2.clamp(0, u16::MAX as i64) as u16,
            seed: seed as u8,
        })
    }

    /// Blacken what stands within squared distance `r2` of `cell`, most at the middle.
    #[func]
    fn edit_scorch(cell: Vector3i, r2: i64, seed: i64) -> PackedByteArray {
        encode(Edit::Scorch {
            centre: i16s(cell),
            r2: r2.clamp(0, u16::MAX as i64) as u16,
            seed: seed as u8,
        })
    }

    /// Empty every piece wholly inside `lo..hi` that nothing outside it holds.
    #[func]
    fn edit_cut_adrift(lo: Vector3i, hi: Vector3i) -> PackedByteArray {
        encode(Edit::CutAdrift {
            lo: i16s(lo),
            hi: i16s(hi),
        })
    }

    /// The cell holding `point` (model space), which may lie outside the grid.
    #[func]
    fn cell_of(&self, point: Vector3) -> Vector3i {
        self.grid.as_ref().map_or(Vector3i::ZERO, |g| {
            let c = g.cell_of(v3(point));
            Vector3i::new(c[0] as i32, c[1] as i32, c[2] as i32)
        })
    }

    /// The cells whose centres are inside `min..max` (model space) as `[lo, hi]`, `hi`
    /// exclusive.
    #[func]
    fn cells_in_box(&self, min: Vector3, max: Vector3) -> Array<Vector3i> {
        let mut out = Array::new();
        if let Some(g) = self.grid.as_ref() {
            let (lo, hi) = g.cells_in_box(v3(min), v3(max));
            out.push(Vector3i::new(lo[0] as i32, lo[1] as i32, lo[2] as i32));
            out.push(Vector3i::new(hi[0] as i32, hi[1] as i32, hi[2] as i32));
        }
        out
    }

    /// A hash of the size, colours and materials: equal on every machine with equal cells.
    #[func]
    fn grid_hash(&self) -> i64 {
        self.grid.as_ref().map_or(0, |g| g.grid_hash() as i64)
    }

    /// The cells, run-length encoded; `load_snapshot` puts them back.
    #[func]
    fn snapshot(&self) -> PackedByteArray {
        self.grid.as_ref().map_or_else(PackedByteArray::new, |g| {
            PackedByteArray::from(g.snapshot().as_slice())
        })
    }

    /// Replaces the cells with a `snapshot` of a model the same size; false (and nothing
    /// changed) when it doesn't fit.
    #[func]
    fn load_snapshot(&mut self, bytes: PackedByteArray) -> bool {
        self.grid
            .as_mut()
            .is_some_and(|g| g.load_snapshot(bytes.as_slice()).is_ok())
    }

    #[func]
    fn cells(&self) -> Vector3i {
        self.grid.as_ref().map_or(Vector3i::ZERO, |g| {
            Vector3i::new(g.nx as i32, g.ny as i32, g.nz as i32)
        })
    }

    /// The cells packed for a GPU volume (see `voxkit_core::Atlas`): `{bricks: Vector3i,
    /// indirection: PackedByteArray (RGBA8 per brick), cells: Vector3i, atlas:
    /// PackedByteArray (RG8 per cell, 5-6-5 colour), used: int}`. Only bricks holding
    /// something are in the atlas, `per_row` bricks to a row and a column.
    #[func]
    fn brick_atlas(&self, brick: i64, per_row: i64) -> VarDictionary {
        let mut out = VarDictionary::new();
        let Some(grid) = self.grid.as_ref() else {
            return out;
        };
        let a = grid.brick_atlas(brick.max(1) as usize, per_row.max(1) as usize);
        let v3 = |n: [usize; 3]| Vector3i::new(n[0] as i32, n[1] as i32, n[2] as i32);
        out.set("bricks", v3(a.bricks));
        out.set("indirection", &PackedByteArray::from(a.indirection));
        out.set("cells", v3(a.cells));
        out.set("atlas", &PackedByteArray::from(a.atlas));
        out.set("used", a.used as i64);
        out
    }

    /// Which `brick`-cell cubes hold anything, as one byte each (255 or 0) in `rgba_slices`
    /// order, for an R8 `ImageTexture3D` of `brick_counts(brick)` texels.
    #[func]
    fn brick_occupancy(&self, brick: i64) -> PackedByteArray {
        self.grid.as_ref().map_or(PackedByteArray::new(), |g| {
            PackedByteArray::from(g.brick_occupancy(brick.max(1) as usize).0)
        })
    }

    /// How many bricks of `brick` cells cover the grid on each axis.
    #[func]
    fn brick_counts(&self, brick: i64) -> Vector3i {
        self.grid.as_ref().map_or(Vector3i::ZERO, |g| {
            let b = brick.max(1) as usize;
            Vector3i::new(
                g.nx.div_ceil(b) as i32,
                g.ny.div_ceil(b) as i32,
                g.nz.div_ceil(b) as i32,
            )
        })
    }

    /// Whether cell (x, y, z) is filled; outside the grid is air.
    #[func]
    fn is_filled(&self, x: i64, y: i64, z: i64) -> bool {
        self.grid
            .as_ref()
            .is_some_and(|g| g.get(x, y, z) != voxkit_core::EMPTY)
    }

    /// The cells as RGBA8 bytes for an `ImageTexture3D`: `cells().z` slices of
    /// `cells().x` by `cells().y` pixels, one after another; air is transparent black.
    #[func]
    fn rgba_slices(&self) -> PackedByteArray {
        self.grid.as_ref().map_or(PackedByteArray::new(), |g| {
            PackedByteArray::from(g.rgba_slices())
        })
    }

    #[func]
    fn voxel_size(&self) -> f32 {
        self.grid.as_ref().map_or(0.0, |g| g.voxel)
    }

    /// Arrays for `ArrayMesh.add_surface_from_arrays` (vertex, normal, colour, index), or an
    /// empty array when nothing is filled.
    /// Like `mesh_arrays`, with no face longer than `max_run` cells along z, for meshes that
    /// get bent afterwards.
    #[func]
    fn mesh_arrays_bendable(&mut self, max_run: i64) -> VarArray {
        let Some(grid) = self.grid.as_mut() else {
            return VarArray::new();
        };
        grid.corners = shading().is_some();
        arrays_of(&grid.mesh_max_run(max_run.max(1) as usize))
    }

    /// `mesh_arrays_bendable(max_run)` bent along a curve given as rows (see `Mesh::bend_rows`
    /// in voxkit_core): the model's row at z = `start` + r * `step` goes to `centres[r]`, its x
    /// along `acrosses[r]`. Done here because bending vertex by vertex in GDScript cost a road
    /// piece several milliseconds (#391).
    #[func]
    fn mesh_arrays_bent(
        &mut self,
        max_run: i64,
        start: f32,
        step: f32,
        centres: PackedVector3Array,
        acrosses: PackedVector2Array,
    ) -> VarArray {
        let Some(grid) = self.grid.as_mut() else {
            return VarArray::new();
        };
        grid.corners = shading().is_some();
        let mut mesh = grid.mesh_max_run(max_run.max(1) as usize);
        bend(&mut mesh, start, step, &centres, &acrosses);
        arrays_of(&mesh)
    }

    /// The model as seen from far above, a flat face per `across` x `along` columns (see
    /// `Grid::mesh_tops` in voxkit_core), bent as `mesh_arrays_bent` does.
    #[func]
    fn mesh_tops_bent(
        &self,
        across: i64,
        along: i64,
        start: f32,
        step: f32,
        centres: PackedVector3Array,
        acrosses: PackedVector2Array,
    ) -> VarArray {
        let Some(grid) = self.grid.as_ref() else {
            return VarArray::new();
        };
        let mut mesh = grid.mesh_tops(across.max(1) as usize, along.max(1) as usize);
        bend(&mut mesh, start, step, &centres, &acrosses);
        arrays_of(&mesh)
    }

    /// `mesh_tops_bent` left straight.
    #[func]
    fn mesh_tops(&self, across: i64, along: i64) -> VarArray {
        self.grid.as_ref().map_or_else(VarArray::new, |g| {
            arrays_of(&g.mesh_tops(across.max(1) as usize, along.max(1) as usize))
        })
    }

    #[func]
    fn mesh_arrays(&mut self) -> VarArray {
        let Some(grid) = self.grid.as_mut() else {
            return VarArray::new();
        };
        grid.corners = shading().is_some();
        arrays_of(&grid.mesh())
    }

    /// `mesh_arrays` on a mesher thread, for a model that is only wanted as a mesh: the cells
    /// go with the job, so this model is empty afterwards. Returns a job id for `mesh_ready`
    /// and `mesh_take` (0 when there is no model); every id must end in `mesh_take` or
    /// `mesh_drop`.
    #[func]
    fn mesh_start(&mut self) -> i64 {
        let Some(mut grid) = self.grid.take() else {
            return 0;
        };
        let levels = shading();
        grid.corners = levels.is_some();
        meshers::start(move || buffers_of(&grid.mesh(), levels))
    }

    /// Starts on the model as drawn from far off, on the mesher threads: job ids (as from
    /// `mesh_start`) for its outside walls, for the glass in them, and for a mesh with only
    /// its shadow to draw (see `mesh_far` and `mesh_shadow` in voxkit_core). Works on a copy,
    /// so the model may be edited meanwhile. Empty when there is no model.
    #[func]
    fn mesh_far_start(&self) -> PackedInt64Array {
        let Some(grid) = self.grid.as_ref() else {
            return PackedInt64Array::new();
        };
        let levels = shading();
        let grid = std::sync::Arc::new(grid.clone());
        let shadow = std::sync::Arc::clone(&grid);
        let (send, receive) = std::sync::mpsc::channel();
        let walls = meshers::start(move || {
            let (walls, glass) = grid.mesh_far(levels);
            // The other job may have been dropped; then nobody wants the glass.
            let _ = send.send(buffers_of(&glass, None));
            buffers_of(&walls, None)
        });
        let glass = meshers::start(move || receive.recv().unwrap_or_default());
        let shadow = meshers::start(move || buffers_of(&shadow.mesh_shadow(), None));
        PackedInt64Array::from([walls, glass, shadow])
    }

    /// Starts on every section drawn before and changed since, on the mesher threads:
    /// `{section id: [walls job, glass job]}` (ids as from `mesh_start`). Each works on a copy
    /// of its section, so the model may be edited meanwhile, and the sections count as drawn
    /// from here on: put up what the jobs give.
    #[func]
    fn remesh_edited_start(&mut self) -> VarDictionary {
        self.start_sections(voxkit_core::Grid::take_edited)
    }

    /// As `remesh_edited_start`, with the sections never drawn too.
    #[func]
    fn remesh_undrawn_start(&mut self) -> VarDictionary {
        self.start_sections(voxkit_core::Grid::take_undrawn)
    }

    /// Whether job `id` is done (true for an unknown id, so nobody waits on it).
    #[func]
    fn mesh_ready(id: i64) -> bool {
        meshers::ready(id)
    }

    /// Job `id`'s arrays, as `mesh_arrays` gives them, and the job is forgotten; empty while
    /// it is still meshing (check `mesh_ready`).
    #[func]
    fn mesh_take(id: i64) -> VarArray {
        meshers::take(id)
    }

    /// Forgets job `id`, done or not.
    #[func]
    fn mesh_drop(id: i64) {
        meshers::drop_job(id);
    }

    /// Rubble round this house once `tips` (x, z in metres, litres, how far it is thrown along
    /// z) come down on `before`, an earlier heap or empty, and stay out of `others` (lowest x
    /// and z, highest x and z of the houses beside it): {at (its lowest corner, x and z),
    /// nx, tops}, `tops` a byte for each 0.3 m cell, 0 where nothing lies.
    #[func]
    fn pile(
        &self,
        before: VarDictionary,
        others: PackedVector4Array,
        tips: PackedVector4Array,
        seed: i64,
    ) -> VarDictionary {
        let mm = |v: f32| (v * 1000.0).round() as i32;
        let tips: Vec<heap::Tip> = tips
            .as_slice()
            .iter()
            .map(|t| heap::Tip {
                at: [mm(t.x), mm(t.y)],
                litres: t.z.max(0.0) as u32,
                reach: mm(t.w),
            })
            .collect();
        let others: Vec<[i32; 4]> = others
            .as_slice()
            .iter()
            .map(|o| [mm(o.x), mm(o.y), mm(o.z), mm(o.w)])
            .collect();
        let Some(grid) = self.grid.as_ref() else {
            return VarDictionary::new();
        };
        rubble::to_dictionary(&heap::pile(
            grid,
            &others,
            &rubble::from_dictionary(&before),
            &tips,
            seed as u32,
        ))
    }

    /// The height in metres at each corner of a heap's cells (`pile`), `nx + 1` to a row.
    #[func]
    fn heap_heights(heap: VarDictionary) -> PackedFloat32Array {
        PackedFloat32Array::from(rubble::from_dictionary(&heap).heights().as_slice())
    }

    /// A heap from `pile` in voxels made of what `materials` and `colours` list, as {model,
    /// offset}. Empty when nothing lies there.
    #[func]
    fn heap_model(
        heap: VarDictionary,
        materials: PackedInt32Array,
        colours: PackedColorArray,
        voxel: f32,
        seed: i64,
    ) -> VarDictionary {
        let made_of: Vec<(u8, u32)> = materials
            .as_slice()
            .iter()
            .zip(colours.as_slice())
            .map(|(&m, &c)| (m.clamp(0, 255) as u8, colour_of(c)))
            .collect();
        let mut out = VarDictionary::new();
        let made = rubble::from_dictionary(&heap).voxels(&made_of, voxel.max(0.05), seed as u32);
        if let Some((grid, at)) = made {
            let model = Gd::from_init_fn(|base| VoxelModel {
                standing: Default::default(),
                base,
                grid: Some(grid),
                jitter_scale: 1.0,
            });
            out.set("model", &model);
            out.set("offset", Vector3::new(at[0], at[1], at[2]));
        }
        out
    }

    /// What `bytes` (a fall's `edits`) are about to take out, as a model of its own: {model,
    /// offset} with where its origin sits in this one's space. Empty when they take nothing.
    #[func]
    fn copy_of_cut(&self, bytes: PackedByteArray) -> VarDictionary {
        let mut out = VarDictionary::new();
        let lifted = self.grid.as_ref().and_then(|grid| {
            let edits = voxkit_core::edits::Edit::decode_all(bytes.as_slice()).ok()?;
            voxkit_core::falls::lift(grid, &edits)
        });
        if let Some((copy, at)) = lifted {
            let model = Gd::from_init_fn(|base| VoxelModel {
                standing: Default::default(),
                base,
                grid: Some(copy),
                jitter_scale: self.jitter_scale,
            });
            out.set("model", &model);
            out.set("offset", Vector3::new(at[0], at[1], at[2]));
        }
        out
    }

    /// A copy of the cells inside the box `min..max` (model space) as its own model:
    /// `{model, offset}`, where `offset` is where the copy's origin sits in this model, so a
    /// mesh of it placed there lines up with the original (a falling piece of wall).
    #[func]
    fn copy_box(&self, min: Vector3, max: Vector3) -> VarDictionary {
        let mut out = VarDictionary::new();
        let Some(grid) = self.grid.as_ref() else {
            return out;
        };
        let (copy, at) = grid.copy_box(v3(min), v3(max));
        let model = Gd::from_init_fn(|base| VoxelModel {
            standing: Default::default(),
            base,
            grid: Some(copy),
            jitter_scale: self.jitter_scale,
        });
        out.set("model", &model);
        out.set("offset", Vector3::new(at[0], at[1], at[2]));
        out
    }

    /// Corner shading for every voxel mesh made from now on: `levels` holds the brightness
    /// of a face corner at each level (0 tucked into an inside corner, 3 open); empty turns
    /// it off.
    #[func]
    fn set_corner_shading(levels: PackedFloat32Array) {
        let l = levels.as_slice();
        let value = (l.len() == 4).then(|| [l[0], l[1], l[2], l[3]].map(|x| x.clamp(0.0, 1.0)));
        if let Ok(mut s) = SHADING.write() {
            *s = value;
        }
    }

    /// How many 16-cell chunks the model is split into.
    #[func]
    fn chunk_count(&self) -> i64 {
        self.grid.as_ref().map_or(0, |g| g.chunk_count() as i64)
    }

    /// Draws these materials see-through (glass): they leave the normal chunk meshes and come
    /// back in `remesh_dirty_sections` as each section's clear mesh. Every chunk is remeshed.
    #[func]
    fn set_clear_materials(&mut self, indices: PackedInt32Array) {
        self.with(|g, _| {
            for m in 1..=255u8 {
                g.set_clear(m, indices.as_slice().contains(&(m as i32)));
            }
        });
    }

    /// How many sections the model is drawn as (`set_section_chunks` a side, 4 unless set).
    #[func]
    fn section_count(&self) -> i64 {
        self.grid.as_ref().map_or(0, |g| g.section_count() as i64)
    }

    /// Draws the model in sections of `chunks` chunks a side (1 to 8), before the first remesh:
    /// section ids change, so what was drawn for the old ones must be dropped. Models that get shot at use small ones: an edit re-joins its
    /// whole section.
    #[func]
    fn set_section_chunks(&mut self, chunks: i64) {
        if let Some(grid) = self.grid.as_mut() {
            grid.set_section(chunks.clamp(1, voxkit_core::MAX_SECTION as i64) as usize);
        }
    }

    /// How many sections keep their chunks' meshes (edited since their first draw).
    #[func]
    fn kept_sections(&self) -> i64 {
        self.grid.as_ref().map_or(0, |g| g.kept_sections() as i64)
    }

    /// Meshes every chunk changed since the last call and joins the sections they sit in:
    /// `{section id: [arrays, clear arrays]}` (empty arrays where a layer has nothing to
    /// draw), every section the first time. One mesh per section is what gets drawn.
    #[func]
    fn remesh_dirty_sections(&mut self) -> VarDictionary {
        let mut out = VarDictionary::new();
        if let Some(grid) = self.grid.as_mut() {
            grid.corners = shading().is_some();
            for (id, mesh, clear) in grid.remesh_dirty_sections() {
                out.set(id as i64, &section_pair(&mesh, &clear));
            }
        }
        out
    }

    /// Whether everything is drawn as it stands.
    #[func]
    fn is_drawn(&self) -> bool {
        self.grid.as_ref().is_none_or(|g| g.is_drawn())
    }

    /// Part of `remesh_dirty_sections`, for a caller with a frame to keep to: meshes up to
    /// `chunks` chunks of a section's first draw, and returns that section in the same form
    /// once it is whole. Empty means more is to come, unless `is_drawn`.
    #[func]
    fn remesh_some(&mut self, chunks: i64) -> VarDictionary {
        let mut out = VarDictionary::new();
        if let Some(grid) = self.grid.as_mut() {
            grid.corners = shading().is_some();
            if let Some((id, mesh, clear)) = grid.remesh_some(chunks.max(1) as usize) {
                out.set(id as i64, &section_pair(&mesh, &clear));
            }
        }
        out
    }
}

impl VoxelModel {
    fn start_sections(
        &mut self,
        take: fn(&mut voxkit_core::Grid) -> Vec<(usize, voxkit_core::SectionCopy)>,
    ) -> VarDictionary {
        let mut out = VarDictionary::new();
        let Some(grid) = self.grid.as_mut() else {
            return out;
        };
        let levels = shading();
        grid.corners = levels.is_some();
        for (id, section) in take(grid) {
            let (send, receive) = std::sync::mpsc::channel();
            let walls = meshers::start(move || {
                let (walls, glass) = section.mesh();
                // The other job may have been dropped; then nobody wants the glass.
                let _ = send.send(buffers_of(&glass, levels));
                buffers_of(&walls, levels)
            });
            let glass = meshers::start(move || receive.recv().unwrap_or_default());
            out.set(id as i64, &PackedInt64Array::from([walls, glass]));
        }
        out
    }

    fn with(&mut self, f: impl FnOnce(&mut Grid, f32)) {
        let k = self.jitter_scale;
        if let Some(g) = self.grid.as_mut() {
            f(g, k);
        } else {
            godot_error!("VoxelModel: call setup() before filling");
        }
    }
}

fn section_pair(mesh: &Mesh, clear: &Mesh) -> VarArray {
    let mut pair = VarArray::new();
    pair.push(&arrays_of(mesh).to_variant());
    pair.push(&arrays_of(clear).to_variant());
    pair
}

/// Materials to leave out, by index.
fn left_out(skip: &PackedInt32Array) -> [bool; 256] {
    let mut leave = [false; 256];
    for &m in skip.as_slice() {
        if (0..256).contains(&m) {
            leave[m as usize] = true;
        }
    }
    leave
}

fn aabb((min, max): ([f32; 3], [f32; 3])) -> Aabb {
    let lo = Vector3::new(min[0], min[1], min[2]);
    Aabb::new(lo, Vector3::new(max[0], max[1], max[2]) - lo)
}

fn v3(v: Vector3) -> [f32; 3] {
    [v.x, v.y, v.z]
}

fn paint(c: Color, jitter: f32, seed: i64) -> Paint {
    let ch = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u32;
    Paint {
        colour: (ch(c.r) << 16) | (ch(c.g) << 8) | ch(c.b),
        jitter: jitter.clamp(0.0, 1.0),
        seed: seed as u32,
    }
}

fn to_color(c: Colour) -> Color {
    let ch = |shift: u32| ((c >> shift) & 0xFF) as f32 / 255.0;
    Color::from_rgba(ch(16), ch(8), ch(0), 1.0 - ch(24))
}

/// Arrays for `ArrayMesh.add_surface_from_arrays`, or empty when there is nothing to draw.
fn bend(
    mesh: &mut Mesh,
    start: f32,
    step: f32,
    centres: &PackedVector3Array,
    acrosses: &PackedVector2Array,
) {
    let centres: Vec<[f32; 3]> = centres.as_slice().iter().map(|c| [c.x, c.y, c.z]).collect();
    let acrosses: Vec<[f32; 2]> = acrosses.as_slice().iter().map(|a| [a.x, a.y]).collect();
    mesh.bend_rows(start, step, &centres, &acrosses);
}

fn arrays_of(mesh: &Mesh) -> VarArray {
    buffers_of(mesh, shading()).arrays()
}

/// `mesh` in Godot's layout, face corners darkened by `levels` (`shading()`). Touches no
/// Godot API, so it can run on a mesher thread.
fn buffers_of(mesh: &Mesh, levels: Option<[f32; 4]>) -> Buffers {
    let levels = levels.unwrap_or([1.0; 4]);
    let to_vectors = |v: &[[f32; 3]]| v.iter().map(|p| Vector3::new(p[0], p[1], p[2])).collect();
    Buffers {
        vertices: to_vectors(&mesh.positions),
        normals: to_vectors(&mesh.normals),
        colours: mesh
            .colours
            .iter()
            .zip(mesh.shade.iter().chain(std::iter::repeat(&OPEN)))
            .map(|(&c, &l)| {
                let k = levels[usize::from(l.min(OPEN))];
                let col = to_color(c);
                Color::from_rgba(col.r * k, col.g * k, col.b * k, col.a)
            })
            .collect(),
        indices: mesh.indices.iter().map(|&i| i as i32).collect(),
    }
}

fn encode(e: Edit) -> PackedByteArray {
    encode_all(&[e])
}

fn encode_all(edits: &[Edit]) -> PackedByteArray {
    PackedByteArray::from(voxkit_core::edits::encode_all(edits).as_slice())
}

/// Cell coordinates as the edits carry them; models never reach `i16::MAX` cells a side.
fn i16s(v: Vector3i) -> [i16; 3] {
    [v.x, v.y, v.z].map(|c| c.clamp(i16::MIN as i32, i16::MAX as i32) as i16)
}

fn colour_of(c: Color) -> Colour {
    paint(c, 0.0, 0).colour
}

mod ground;
mod meshers;
mod rubble;
mod standing;
