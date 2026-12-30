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
    // Straight: 160 days (covers landing at doy 100 so people exist).
    let mut a = World::new(cfg(), 5);
    for _ in 0..120 * 24 {
        a.step_hour();
    }
    let snap = a.snapshot();
    for _ in 0..40 * 24 {
        a.step_hour();
    }

    // Resume from the snapshot and run the same remaining 40 days.
    let mut b = World::from_snapshot(cfg(), snap);
    assert!(b.people.alive_count() > 0, "people landed before snapshot");
    for _ in 0..40 * 24 {
        b.step_hour();
    }

    let sa = a.snapshot().to_bytes();
    let sb = b.snapshot().to_bytes();
    assert_eq!(sa.len(), sb.len());
    assert!(sa == sb, "diverged after resume");
}
