# ARES — Astrodynamics Models (as implemented)

Units: km, s, km/s, rad internally; degrees and days at interfaces. Frame: heliocentric mean ecliptic and
equinox of J2000 (as used by JPL "Ecliptic of J2000.0"); ICRF/J2000 equatorial via rotation by
ε = 84381.448″ (IAU 1976, the value JPL uses for that frame).

## Time (`fortran/core/ares_time.f90`)
* Gregorian calendar ↔ JD: Fliegel & Van Flandern (1968), doi:10.1145/364096.364097.
* UTC → TAI: IERS leap-second table (Bulletin C 72, July 2026; TAI−UTC = 37 s since 2017-01-01). Pre-1972 UTC
  is rejected.
* TT = TAI + 32.184 s. TDB − TT = 0.001658 sin g + 0.000014 sin 2g, g = 357.53° + 0.9856003° (JD − 2451545)
  (two-term convention, as in Orekit's TDBScale; amplitude ≤ 1.66 ms).
* Single-binary64 JD: ~40 µs resolution near 2026. Adequate for mission design; two-part JD is planned.

## Two-body mechanics (`fortran/orbital/ares_kepler.f90`)
* Stumpff C(z), S(z) with series for |z| ≤ 1e-3.
* Kepler's equation: elliptic (Danby start, Halley steps), hyperbolic (Halley).
* Classical elements ↔ state with circular/equatorial special cases (`coe_t%kind`).
* Universal-variable propagation with Laguerre–Conway iteration (Conway 1986, doi:10.1007/BF01230852);
  stopping rule at the step's rounding-noise floor; recursive arc splitting when −αχ² > 64 to bound f/g
  cancellation.

## Lambert (`fortran/orbital/ares_lambert.f90`)
Izzo 2015 (doi:10.1007/s10569-014-9587-y), single and multi-revolution, prograde/retrograde. Singular
(0°/180°) geometry returns status 8. See ADR-004.

## Ephemerides (`fortran/ephemeris/`)
See ADR-003. Native SPK reader (JPL DE440s, type-2 Chebyshev, 1849–2150; default), tabulated DE441 states
(Horizons, cubic Hermite, 2020–2045) and JPL approximate Keplerian elements (Tables 1, 2a, 2b).

## Numerical integration (`fortran/integration/ares_ode.f90`)
RK4 (fixed), Dormand–Prince 5(4) (doi:10.1016/0771-050X(80)90013-3) and DOP853 (Hairer, Nørsett & Wanner
1993) with the Hairer step-size controller and DOP853 combined 5th/3rd-order error norm. Coefficients are
generated from SciPy source text by `tools/gen_rk_tableaux.py`; step sequences are identical to SciPy.

## Dynamics (`fortran/physics/ares_dynamics.f90`)
* Two-body point mass.
* Heliocentric point-mass Sun + third-body perturbations with the indirect term.
* Earth point mass + atmospheric drag in a co-rotating USSA-1976 atmosphere (≤ 86 km).

## Ballistic transfer analysis (`fortran/trajectory/ares_transfer.f90`)
Patched conics: Lambert arc between planet centres; v∞ at both ends; C3 = |v∞,dep|²; DLA/RLA in ICRF;
impulsive departure from a circular parking orbit, Δv = √(v∞² + 2μ/r_p) − √(μ/r_p); impulsive capture into
(r_p, r_a), Δv = √(v∞² + 2μ/r_p) − √(μ(2/r_p − 1/a)). Porkchop grids (OpenMP), Type I/II filtering,
grid + Nelder–Mead optimisation, conditioning guard (ADR-005).

## Body orientation (`fortran/ephemeris/ares_rotation.f90`)
IAU WGCCRE 2015 rotational elements (Archinal et al. 2018; Mars model from Kuchynka et al. 2014) for the Sun,
the planets and the Moon, generated from NAIF `pck00011.tpc` by `tools/gen_iau_rotation.py` (no hand-typed
constants). Pole α₀, δ₀ and prime meridian W include the periodic nutation-precession terms
(quadratic phase angles for Mars). Frames: body equator and IAU node of date, M = R1(90°−δ₀) R3(90°+α₀);
body-fixed, M = R3(W) R1(90°−δ₀) R3(90°+α₀). Rotating-frame velocity v = M v − ω × r with ω = Ẇ ẑ.

Two orientations are exposed (D-014):
* **true** (default): full model, which is SPICE's `IAU_MARS`. Horizons observer quantity 14 matches it.
* **mean** (`mean=.true.`, `ares orient --mean`): periodic pole terms dropped. This is what Horizons uses
  for `REF_PLANE=BODY` ("body mean equator and node of date"). For Mars the two poles differ by ~1.6°,
  because IAU 2015 represents part of Mars precession as a 1.59° term with a ~71,000-year period.

Validation (`val_rotation`, 14/14):
* Poles of Mercury … Neptune against Horizons BODY vectors (mean model): ≤ 6×10⁻¹⁴°.
* Mars sub-Earth point against Horizons Q14, using light-time geometry and the true model:
  5×10⁻⁵° longitude, 2×10⁻⁶° latitude, 1960–2140.
* Mars sidereal period 360/W₁ = 24.6229621 h against Horizons' 24.622962 h.

## B-plane (`fortran/trajectory/ares_bplane.f90`)
Kizner (1961) B-plane for a planet-centred hyperbola. **S** is the incoming asymptote, T = S×k/|S×k| and
R = S×T for a reference pole k (normally the arrival body's true equator pole). **B** = b (S×ĥ), with
b = |h|/v∞. The outputs are B·T, B·R and θ, together with r_p(b), inclination and asymptote declination.
The inverse direction gives the periapsis state for a chosen (v∞ vector, r_p, θ). It also returns the θ that
reaches a target inclination, from cos i = cos δ∞ cos θ; inclinations below |δ∞| are reported as unreachable.

`ares bplane <dep> <arr> [--peri-alt km] [--inc deg]` reports, at patched-conic level:
* the arrival v∞ in the arrival body's true equator of date (RAP, DAP)
* the minimum inclination |DAP|
* b for the periapsis altitude
* B·T and B·R for both θ solutions

Validation (`val_bplane`, 14 PASS + 1 NOT VALIDATED):
* 300-case round trip at ≤ 1e-12 relative.
* Invariance of B·T and B·R along DOP853 arcs: 7×10⁻⁸ km.
* Far-field offset of the incoming branch from **B** matches the asymptotic q·b/(2r) to 6×10⁻⁴ and
  converges as 1/r. This independently fixes the sign convention.
* Periapsis reached by DOP853 from 10⁶ km: 3×10⁻⁶ km.
* 2026 Type II arrival: DAP −13.67°, v∞ 2.7285 km/s (handbook v∞ 2.729). No published DAP was found, so it
  is NOT VALIDATED.

## Limitations (explicit)
* No launch-vehicle model, no parking-orbit inclination/plane-change cost, no launch-site constraints.
* B-plane targeting is patched-conic only. There is no differential correction of departure/TCM through
  numerically integrated trajectories, and no approach navigation dispersions.
* Planets are points for the heliocentric arc (no sphere-of-influence patching inside SOIs).
* No finite burns, staging, gravity assists, J2/harmonics, solar radiation pressure, atmosphere, or
  navigation/TCM modelling yet. The n-body dynamics exist but are only used in one validation analysis
  (Venus+Jupiter+Saturn perturbations move the 2026 Type II arrival point by 36 700 km).
* Body orientation uses the IAU cartographic models. These are not precise Earth orientation: no IERS EOP,
  precession or nutation for Earth, and the IAU Earth model is only a low-accuracy approximation.
