//! The deer loop must neither instantly collapse nor need any cap to stay
//! finite over a few years, and water stays conserved with biota draws.

use sim::config::Config;
use sim::world::World;
use std::path::Path;

fn cfg() -> Config {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../data");
    Config::load(&dir).unwrap()
}

#[test]
fn deer_and_plants_run_three_years() {
    let mut w = World::new(cfg(), 11);
    for _ in 0..3 {
        w.step_year();
    }
    let n = w.eco.deer.len();
    assert!(n >= 10, "herd collapsed to {n}");
    assert!(n <= 400, "herd exploded to {n}");
    for &i in &w.terrain.by_elev_desc {
        assert!(w.eco.grass[i as usize] >= 0.0);
        assert!(w.eco.tree[i as usize] >= 0.0);
    }
    assert!(w.hydro.ledger.biota_out > 0.0, "plants/deer never drew water");
    let err = w.hydro.conservation_error(&w.terrain);
    assert!(err < 1e-9, "conservation error {err}");
}
