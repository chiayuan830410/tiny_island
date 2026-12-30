//! Save + resume must be bit-identical to running straight through.

use sim::config::Config;
use sim::world::World;
use std::path::Path;

fn cfg() -> Config {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../data");
    Config::load(&dir).unwrap()
}

#[test]
fn resume_equals_straight_run() {
    // 兩個角色在場（wake 擱置、不行動）＋ 60 天物理，驗證快照完整性。
    let mut a = World::new(cfg(), 5);
    a.spawn_slice_actors();
    for _ in 0..60 * 24 {
        a.step_hour();
    }
    let snap = a.snapshot();
    for _ in 0..40 * 24 {
        a.step_hour();
    }

    // Resume from the snapshot and run the same remaining 40 days.
    let mut b = World::from_snapshot(cfg(), snap);
    assert!(b.actors.list.len() == 2, "actors present in snapshot");
    assert!(!b.entities.trees.is_empty(), "trees present in snapshot");
    for _ in 0..40 * 24 {
        b.step_hour();
    }

    let sa = a.snapshot().to_bytes();
    let sb = b.snapshot().to_bytes();
    assert_eq!(sa.len(), sb.len());
    assert!(sa == sb, "diverged after resume");
}
