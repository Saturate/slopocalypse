//! Meshing on threads of the extension's own (docs/decisions/0021): the main thread hands over
//! work that owns its inputs, polls the id it got, and takes the result as Godot arrays.

use godot::classes::mesh::ArrayType;
use godot::prelude::*;
use std::collections::HashMap;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::sync::atomic::{AtomicI64, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, LazyLock, Mutex};
use std::thread::{self, JoinHandle};

/// A mesh in Godot's layout, made without calling into Godot.
#[derive(Default)]
pub struct Buffers {
    pub vertices: Vec<Vector3>,
    pub normals: Vec<Vector3>,
    pub colours: Vec<Color>,
    pub indices: Vec<i32>,
}

impl Buffers {
    /// Arrays for `ArrayMesh.add_surface_from_arrays`, or empty when there is nothing to draw.
    pub fn arrays(&self) -> VarArray {
        if self.indices.is_empty() {
            return VarArray::new();
        }
        let mut arrays = VarArray::new();
        arrays.resize(ArrayType::MAX.ord() as usize, &Variant::nil());
        let mut set = |slot: ArrayType, value: Variant| arrays.set(slot.ord() as usize, &value);
        set(
            ArrayType::VERTEX,
            PackedVector3Array::from(self.vertices.as_slice()).to_variant(),
        );
        set(
            ArrayType::NORMAL,
            PackedVector3Array::from(self.normals.as_slice()).to_variant(),
        );
        set(
            ArrayType::COLOR,
            PackedColorArray::from(self.colours.as_slice()).to_variant(),
        );
        set(
            ArrayType::INDEX,
            PackedInt32Array::from(self.indices.as_slice()).to_variant(),
        );
        arrays
    }
}

/// Touches no Godot API (only gdext's plain value types), so it can run on any thread.
type Work = Box<dyn FnOnce() -> Buffers + Send>;

/// A job handed to the mesher threads: waiting, meshed, or failed (the mesher panicked; the
/// main thread reports it, as a mesher thread can't call into Godot). A dropped one has no
/// entry.
enum Slot {
    Waiting,
    Done(Buffers),
    Failed,
}

static SLOTS: LazyLock<Mutex<HashMap<i64, Slot>>> = LazyLock::new(|| Mutex::new(HashMap::new()));
static NEXT_ID: AtomicI64 = AtomicI64::new(1);
static POOL: Mutex<Option<Pool>> = Mutex::new(None);

struct Pool {
    queue: Sender<(i64, Work)>,
    threads: Vec<JoinHandle<()>>,
}

fn slots() -> std::sync::MutexGuard<'static, HashMap<i64, Slot>> {
    // A mesher that panicked holding the lock leaves plain data behind: still usable.
    SLOTS.lock().unwrap_or_else(|e| e.into_inner())
}

/// The mesher threads, started on first use. Godot's worker pool already keeps every core
/// busy with ground and scenery sampling, so meshing gets a few threads of its own, at most
/// half the cores: enough to keep up with a car (a tile is a few milliseconds at most).
fn start_pool() -> Pool {
    let (queue, receive) = channel::<(i64, Work)>();
    let receive = Arc::new(Mutex::new(receive));
    let count = thread::available_parallelism()
        .map_or(2, |n| n.get() / 2)
        .clamp(1, 4);
    let mut threads = Vec::new();
    for k in 0..count {
        let receive = Arc::clone(&receive);
        let spawned = thread::Builder::new()
            .name(format!("voxel mesher {k}"))
            .spawn(move || mesher(&receive));
        match spawned {
            Ok(thread) => threads.push(thread),
            Err(_) => godot_error!("voxkit: could not start a mesher thread"),
        }
    }
    Pool { queue, threads }
}

/// Forgets every job and waits for the threads to end: they run this library's code, so none
/// may be left when Godot unloads it.
pub fn stop() {
    let pool = POOL.lock().unwrap_or_else(|e| e.into_inner()).take();
    slots().clear();
    if let Some(Pool { queue, threads }) = pool {
        drop(queue);
        for thread in threads {
            let _ = thread.join();
        }
    }
}

fn mesher(receive: &Mutex<Receiver<(i64, Work)>>) {
    loop {
        let next = receive.lock().unwrap_or_else(|e| e.into_inner()).recv();
        let Ok((id, work)) = next else {
            return;
        };
        // Dropped while it waited: not worth meshing.
        if !slots().contains_key(&id) {
            continue;
        }
        // A panic must not take the thread (and every job queued behind it) down: the job
        // comes back failed instead.
        let meshed = catch_unwind(AssertUnwindSafe(work));
        if let Some(slot) = slots().get_mut(&id) {
            *slot = meshed.map_or(Slot::Failed, Slot::Done);
        }
    }
}

/// Queues `work`: its job id, or 0 when no thread can take it. Every id must end in `take` or
/// `drop_job`.
pub fn start(work: impl FnOnce() -> Buffers + Send + 'static) -> i64 {
    let id = NEXT_ID.fetch_add(1, Ordering::Relaxed);
    slots().insert(id, Slot::Waiting);
    let sent = POOL
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .get_or_insert_with(start_pool)
        .queue
        .send((id, Box::new(work)));
    if sent.is_err() {
        slots().remove(&id);
        godot_error!("voxkit: no mesher thread to take the job");
        return 0;
    }
    id
}

/// Whether job `id` is done (true for an unknown id, so nobody waits on it).
pub fn ready(id: i64) -> bool {
    !matches!(slots().get(&id), Some(Slot::Waiting))
}

/// Job `id`'s arrays, and the job is forgotten; empty while it is still meshing, for an
/// unknown id, with nothing to draw, or when meshing failed (reported as an error).
pub fn take(id: i64) -> VarArray {
    let mut slots = slots();
    if matches!(slots.get(&id), Some(Slot::Waiting) | None) {
        return VarArray::new();
    }
    let taken = slots.remove(&id);
    drop(slots);
    match taken {
        Some(Slot::Done(buffers)) => buffers.arrays(),
        _ => {
            godot_error!("voxkit: meshing failed on a mesher thread");
            VarArray::new()
        }
    }
}

/// Forgets job `id`, done or not: its result is thrown away.
pub fn drop_job(id: i64) {
    slots().remove(&id);
}

/// How many jobs are waiting, or meshed but not taken.
pub fn jobs() -> i64 {
    slots().len() as i64
}
