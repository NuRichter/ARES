# ARES — Environmental Models

Only implemented models are listed. Every model exposes the spec §7.5 fields below.

## 1. U.S. Standard Atmosphere 1976 (Earth, 0–86 km) — `fortran/atmosphere/ares_atm_ussa76.f90`

| Field (spec §7.5) | Value |
|---|---|
| Model identifier | `USSA1976` |
| Version / source | COESA, *U.S. Standard Atmosphere, 1976* (NOAA-S/T 76-1562, NASA-TM-X-74335), NTRS 19770009539 |
| Input conditions | none (static reference atmosphere; no latitude, season, solar activity or weather) |
| Spatial coordinate | geometric altitude Z [km] (also geopotential H [km′] entry point) |
| Epoch | not applicable (time-invariant) |
| Outputs (units) | T [K], T_M [K], P [Pa], ρ [kg/m³], a [m/s], μ [kg/(m·s)], ν [m²/s], g [m/s²], H [km′], M/M₀ |
| Validity range | −5 ≤ Z ≤ 86 km; outside → `ARES_ERR_DOMAIN` |
| Uncertainty | it is a *reference* mid-latitude mean, not a measurement: real density deviates by several percent near the ground and by tens of percent in the upper mesosphere with season and latitude (Part 2 of the standard). The implementation reproduces the standard's printed values to ≤ 4×10⁻⁵ relative. |

**How the inputs were obtained.** The NTRS PDF is a scan whose text layer is unusable OCR, so the defining
values were read from rendered page images: Table 2 (adopted constants), Table 3 (composition), Table 4
(layer bases and gradients), Table 8 (M/M₀ for 80–86 km), Table 10 (sea-level values) and five rows of Table I
for validation. Decimal exponents cropped in the scan follow unambiguously from the magnitudes.

**Equations.** H = r₀Z/(r₀ + Z); linear layers P = P_b [T_b/(T_b + L_b(H−H_b))]^(g₀′M₀/(R*L_b)); isothermal
layers P = P_b exp(−g₀′M₀(H−H_b)/(R*T_b)); ρ = PM₀/(R*T_M); a = √(γR*T_M/M₀); μ = βT^1.5/(T + S);
g = g₀(r₀/(r₀ + Z))²; T = T_M·M/M₀ (only differs above 80 km).

**Known source inconsistency (D-013).** Table 2 of the scanned printing shows S = 110 K, but the standard's
tabulated viscosities (Table 10 μ₀ = 1.7894×10⁻⁵) require S = 110.4 K, which is also what the PDAS `atmos76`
reference implementation uses. ARES uses 110.4 K.

**Validation** (`tests/environmental/val_atmosphere.f90`, 29/29 PASS): Σ F_iM_i = 28.964425 (quoted 28.9644);
sea-level ρ, a, μ vs Table 10; T, P, ρ and Z at H = 3.1, 11.1, 27.1, 38.4, 61.0 km vs Table I (P, ρ within
4×10⁻⁵ relative, T exact); continuity at all layer bases; M/M₀ endpoints; out-of-range rejection.

**Interfaces.** `ares atm <km> [--json]`; C ABI `ares_atm_ussa76_eval`; Python `ares.atmosphere_ussa76(z_km)`.

**Coupled to dynamics** (`earth_drag_t` in `fortran/physics/ares_dynamics.f90`): Earth point mass plus drag
−½ρ(h)(C_dA/m)|v_rel|v_rel in a co-rotating atmosphere (ω_E = 7.292115×10⁻⁵ rad/s, IERS Conventions 2003
Table 1.1 / IAU 2009 constants), spherical-Earth altitude. Validation `tests/environmental/val_drag.f90` (5/5):
terminal velocity vs √(2g/(ρC_dA/m)) within 0.05 %, energy non-increasing over 374 steps, zero drag for a
co-rotating particle, two-body recovered with drag off. Above 86 km the density is 0 and every such evaluation is
counted (`n_above`) — orbital decay in LEO needs an upper-atmosphere model that ARES does not have yet.

## Planned (not implemented)
Mars atmosphere (Mars Climate Database / Mars-GRAM access to be researched), Earth upper atmosphere (> 86 km,
e.g. NRLMSIS), winds, terrain, space environment.
