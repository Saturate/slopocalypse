//! Heaps of rubble (`voxkit_core::heap`) as the dictionaries that are sent.

use godot::prelude::*;
use voxkit_core::heap::Heap;

pub fn to_dictionary(heap: &Heap) -> VarDictionary {
    let mut out = VarDictionary::new();
    out.set("at", Vector2i::new(heap.at[0], heap.at[1]));
    out.set("nx", heap.nx as i64);
    out.set("tops", &PackedByteArray::from(heap.tops.as_slice()));
    out
}

/// Empty when it doesn't read as one: it may come from another machine.
pub fn from_dictionary(from: &VarDictionary) -> Heap {
    let read = || {
        let at = from.get("at")?.try_to::<Vector2i>().ok()?;
        let nx = usize::try_from(from.get("nx")?.try_to::<i64>().ok()?).ok()?;
        let tops = from.get("tops")?.try_to::<PackedByteArray>().ok()?.to_vec();
        let nz = tops.len().checked_div(nx)?;
        (nx * nz == tops.len()).then_some(Heap {
            at: [at.x, at.y],
            nx,
            nz,
            tops,
        })
    };
    read().unwrap_or_default()
}
