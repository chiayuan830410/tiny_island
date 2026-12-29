//! Water must never appear or vanish (SPEC §0.1), and the same seed must
//! replay bit-identically.

use sim::config::Config;
use sim::world::World;
use std::path::Path;

fn cfg() -> Config {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../data");
    Config::load(&dir).unwrap()
}

#[test]
fn water_is_conserved_over_a_wet_season() {
    let mut w = World::new(cfg(), 7);
    // 200 days spanning the wet season.
    for _ in 0..200 * 24 {
        w.step_hour();
    }
    let err = w.hydro.conservation_error(&w.terrain);
    assert!(err < 1e-9, "conservation error {err}");
    assert!(w.hydro.ledger.rain_in > 0.0);
    // No negative stores anywhere.
    for &i in &w.terrain.by_elev_desc {
        let i = i as usize;
        assert!(w.hydro.surface[i] >= 0.0);
        assert!(w.hydro.soil[i] >= 0.0);
        assert!(w.hydro.gw[i] >= 0.0);
    }
}

#[test]
fn same_seed_same_world() {
    let mut a = World::new(cfg(), 99);
    let mut b = World::new(cfg(), 99);
    for _ in 0..40 * 24 {
        a.step_hour();
        b.step_hour();
    }
    for (x, y) in a.hydro.surface.iter().zip(&b.hydro.surface) {
        assert_eq!(x.to_bits(), y.to_bits());
    }
    assert_eq!(
        a.hydro.ledger.ocean_out.to_bits(),
        b.hydro.ledger.ocean_out.to_bits()
    );
}
