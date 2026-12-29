//! Symmetric volcanic island terrain. The lake and the four streams are NOT
//! drawn here: we only shape elevation (crater bowl, four equal-height
//! notches, four diagonal valleys). Where water goes is computed by hydrology.

use crate::config::{SoilZoneCfg, TerrainCfg};
use crate::rng::Rng;

pub const NO_FLOW: u32 = u32::MAX;

pub struct Terrain {
    pub n: usize,
    pub cell_m: f64,
    pub elev: Vec<f64>,
    pub ocean: Vec<bool>,
    pub soil_cap: Vec<f64>,
    pub infil: Vec<f64>,
    pub gw_cap: Vec<f64>,
    /// 0 ocean, 1 sand, 2 plain, 3 hill, 4 rock, 5 crater.
    pub zone: Vec<u8>,
    /// Steepest-descent D8 neighbour by bare elevation; NO_FLOW for pits.
    pub flow_to: Vec<u32>,
    /// Land cells sorted by elevation, highest first (ties by index).
    pub by_elev_desc: Vec<u32>,
    pub land_count: usize,
}

const D8: [(i32, i32); 8] = [
    (-1, -1), (0, -1), (1, -1),
    (-1, 0), (1, 0),
    (-1, 1), (0, 1), (1, 1),
];

fn smoothstep(t: f64) -> f64 {
    let t = t.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// Radial base profile. Anchors: crater rim = peak, mid slope, foot, coast.
fn base_profile(t: f64, cfg: &TerrainCfg) -> f64 {
    if t >= 1.0 {
        return -5.0 - 40.0 * (t - 1.0).min(2.0);
    }
    let rim = cfg.crater_rim_frac;
    if t < rim {
        let u = t / rim;
        return cfg.crater_floor_m + (cfg.peak_m - cfg.crater_floor_m) * u.powi(3);
    }
    let anchors = [
        (rim, cfg.peak_m),
        (0.35, 100.0),
        (0.60, 20.0),
        (1.0, 0.5),
    ];
    for w in anchors.windows(2) {
        let (t0, h0) = w[0];
        let (t1, h1) = w[1];
        if t <= t1 {
            let u = smoothstep((t - t0) / (t1 - t0));
            return h0 + (h1 - h0) * u;
        }
    }
    0.5
}

/// 4-fold symmetric value noise: sample a seeded lattice at the four 90°
/// rotations of the point and average.
struct SymNoise {
    lattice: Vec<f64>,
    ln: usize,
    scale: f64,
    n: usize,
}

impl SymNoise {
    fn new(rng: &mut Rng, n: usize, scale: f64) -> Self {
        let ln = (n as f64 / scale).ceil() as usize + 2;
        let lattice = (0..ln * ln).map(|_| rng.range_f64(-1.0, 1.0)).collect();
        Self { lattice, ln, scale, n }
    }

    fn raw(&self, x: f64, y: f64) -> f64 {
        let gx = x / self.scale;
        let gy = y / self.scale;
        let x0 = gx.floor() as usize;
        let y0 = gy.floor() as usize;
        let fx = gx - x0 as f64;
        let fy = gy - y0 as f64;
        let i = |xx: usize, yy: usize| self.lattice[yy * self.ln + xx];
        let a = i(x0, y0) * (1.0 - fx) + i(x0 + 1, y0) * fx;
        let b = i(x0, y0 + 1) * (1.0 - fx) + i(x0 + 1, y0 + 1) * fx;
        a * (1.0 - fy) + b * fy
    }

    /// Average over the four rotations; sort before summing so the result is
    /// bit-exact under rotation (float addition is order-sensitive).
    fn sym(&self, ix: usize, iy: usize) -> f64 {
        let n1 = self.n - 1;
        let pts = [
            (ix, iy),
            (iy, n1 - ix),
            (n1 - ix, n1 - iy),
            (n1 - iy, ix),
        ];
        let mut vs = [0.0f64; 4];
        for (k, (px, py)) in pts.iter().enumerate() {
            vs[k] = self.raw(*px as f64, *py as f64);
        }
        vs.sort_by(f64::total_cmp);
        (vs[0] + vs[1] + vs[2] + vs[3]) / 4.0
    }
}

pub fn generate(cfg: &TerrainCfg, rng: &mut Rng) -> Terrain {
    let n = cfg.grid;
    let c = (n as f64 - 1.0) / 2.0;
    let r_cells = (n as f64 / 2.0) * cfg.island_r_frac;
    let rim = cfg.crater_rim_frac;
    let mut noise_rng = rng.fork(0x7E44A1);
    let noise = SymNoise::new(&mut noise_rng, n, 9.0);

    // Diagonal valley directions (unit vectors).
    let s = std::f64::consts::FRAC_1_SQRT_2;
    let dirs = [(s, s), (-s, s), (-s, -s), (s, -s)];

    let mut elev = vec![0.0f64; n * n];
    for iy in 0..n {
        for ix in 0..n {
            let dx = ix as f64 - c;
            let dy = iy as f64 - c;
            let r = (dx * dx + dy * dy).sqrt();
            let t = r / r_cells;
            let mut h = base_profile(t, cfg);

            if t < 1.0 {
                // Valley carve: take the max carve over the four diagonals
                // (max is order-independent, keeping 4-fold symmetry exact).
                let mut carve: f64 = 0.0;
                let mut notch: f64 = f64::INFINITY;
                for (ux, uy) in dirs {
                    let proj = dx * ux + dy * uy;
                    if proj <= 0.0 {
                        continue;
                    }
                    let perp_m = (dx * uy - dy * ux).abs() * cfg.cell_m;
                    if t > rim {
                        let fade = smoothstep((t - rim) / rim) * (1.15 - t);
                        let v = cfg.valley_depth_m
                            * (-(perp_m / 45.0) * (perp_m / 45.0)).exp()
                            * fade;
                        carve = carve.max(v);
                    }
                    // Notch channel: cut the rim down to notch_m on each
                    // diagonal, dropping outward so lake overflow has a path.
                    if t > rim * 0.85 && t < rim * 2.2 && perp_m < 28.0 {
                        let ch = cfg.notch_m - (t - rim).max(0.0) * 600.0;
                        notch = notch.min(ch);
                    }
                }
                // Noise: zero inside the crater (keep the basin clean),
                // small on plains, larger on slopes.
                let amp = if t < rim {
                    0.0
                } else {
                    let slope_w = smoothstep((0.62 - t) / 0.35);
                    cfg.noise_amp_plain_m
                        + (cfg.noise_amp_slope_m - cfg.noise_amp_plain_m) * slope_w
                };
                h += noise.sym(ix, iy) * amp;
                h -= carve;
                if notch.is_finite() {
                    h = h.min(notch);
                }
            }
            elev[iy * n + ix] = h;
        }
    }

    let ocean: Vec<bool> = elev.iter().map(|&e| e <= 0.0).collect();

    // Soil zones from final elevation, slope and radius.
    let slope_at = |i: usize| -> f64 {
        let ix = (i % n) as i32;
        let iy = (i / n) as i32;
        let mut m: f64 = 0.0;
        for (ox, oy) in D8 {
            let (nx, ny) = (ix + ox, iy + oy);
            if nx < 0 || ny < 0 || nx >= n as i32 || ny >= n as i32 {
                continue;
            }
            let j = ny as usize * n + nx as usize;
            let dist = cfg.cell_m * ((ox * ox + oy * oy) as f64).sqrt();
            m = m.max((elev[i] - elev[j]).abs() / dist);
        }
        m
    };

    let mut soil_cap = vec![0.0; n * n];
    let mut infil = vec![0.0; n * n];
    let mut gw_cap = vec![0.0; n * n];
    let mut zone = vec![0u8; n * n];
    for i in 0..n * n {
        if ocean[i] {
            continue;
        }
        let ix = (i % n) as f64;
        let iy = (i / n) as f64;
        let r = ((ix - c).powi(2) + (iy - c).powi(2)).sqrt();
        let t = r / r_cells;
        let sl = slope_at(i);
        let (z, zc): (u8, &SoilZoneCfg) = if t < rim {
            (5, &cfg.crater)
        } else if t > 0.93 && elev[i] < 8.0 {
            (1, &cfg.sand)
        } else if sl > 0.22 {
            (4, &cfg.rock)
        } else if sl > 0.08 || elev[i] > 60.0 {
            (3, &cfg.hill)
        } else {
            (2, &cfg.plain)
        };
        zone[i] = z;
        soil_cap[i] = zc.soil_cap_m;
        infil[i] = zc.infil_m_h;
        gw_cap[i] = zc.gw_cap_m;
    }

    // Static steepest-descent target by bare elevation.
    let mut flow_to = vec![NO_FLOW; n * n];
    for i in 0..n * n {
        if ocean[i] {
            continue;
        }
        let ix = (i % n) as i32;
        let iy = (i / n) as i32;
        let mut best = NO_FLOW;
        let mut best_e = elev[i];
        for (ox, oy) in D8 {
            let (nx, ny) = (ix + ox, iy + oy);
            if nx < 0 || ny < 0 || nx >= n as i32 || ny >= n as i32 {
                continue;
            }
            let j = ny as usize * n + nx as usize;
            if elev[j] < best_e {
                best_e = elev[j];
                best = j as u32;
            }
        }
        flow_to[i] = best;
    }

    let mut by_elev_desc: Vec<u32> = (0..(n * n) as u32)
        .filter(|&i| !ocean[i as usize])
        .collect();
    by_elev_desc.sort_by(|&a, &b| {
        elev[b as usize]
            .total_cmp(&elev[a as usize])
            .then(a.cmp(&b))
    });
    let land_count = by_elev_desc.len();

    Terrain {
        n,
        cell_m: cfg.cell_m,
        elev,
        ocean,
        soil_cap,
        infil,
        gw_cap,
        zone,
        flow_to,
        by_elev_desc,
        land_count,
    }
}

impl Terrain {
    pub fn neighbours8(&self, i: usize) -> impl Iterator<Item = usize> + '_ {
        let n = self.n;
        let ix = (i % n) as i32;
        let iy = (i / n) as i32;
        D8.iter().filter_map(move |(ox, oy)| {
            let (nx, ny) = (ix + ox, iy + oy);
            if nx < 0 || ny < 0 || nx >= n as i32 || ny >= n as i32 {
                None
            } else {
                Some(ny as usize * n + nx as usize)
            }
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::Config;
    use std::path::Path;

    fn cfg() -> Config {
        let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../data");
        Config::load(&dir).unwrap()
    }

    #[test]
    fn four_fold_symmetry_is_exact() {
        let cfg = cfg();
        let mut rng = Rng::new(42);
        let t = generate(&cfg.terrain, &mut rng);
        let n = t.n;
        for iy in 0..n {
            for ix in 0..n {
                let a = t.elev[iy * n + ix];
                let b = t.elev[ix * n + (n - 1 - iy)]; // 90° rotation
                assert_eq!(a.to_bits(), b.to_bits(), "asym at ({ix},{iy})");
            }
        }
    }

    #[test]
    fn island_shape_sane() {
        let cfg = cfg();
        let mut rng = Rng::new(42);
        let t = generate(&cfg.terrain, &mut rng);
        let land_km2 = t.land_count as f64 * 0.0001;
        assert!((5.0..9.0).contains(&land_km2), "land {land_km2} km2");
        let mountain = t
            .by_elev_desc
            .iter()
            .filter(|&&i| t.elev[i as usize] > 60.0)
            .count() as f64
            / t.land_count as f64;
        assert!((0.15..0.45).contains(&mountain), "mountain frac {mountain}");
        // Crater floor must sit below the notches so a lake can form.
        let peak = t.elev[t.by_elev_desc[0] as usize];
        assert!(peak > 290.0 && peak <= 310.0, "peak {peak}");
    }
}
