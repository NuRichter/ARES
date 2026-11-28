!> ARES by NuRichter — ballistic interplanetary transfer analysis (patched conics).
!>
!> Model
!>  * Heliocentric arc: Lambert solution (Izzo 2015) between departure-body position at t_dep
!>    and arrival-body position at t_arr, both from the ephemeris provider (ecliptic J2000).
!>  * Hyperbolic excess velocities v_inf = v_transfer - v_planet at each end.
!>  * C3 = |v_inf,dep|^2. Departure asymptote declination/right ascension (DLA/RLA) in ICRF.
!>  * Impulsive departure from a circular parking orbit at periapsis:
!>        dv_dep = sqrt(v_inf^2 + 2 mu/r_p) - sqrt(mu/r_p)
!>  * Impulsive capture at periapsis into an orbit (r_p, r_a):
!>        dv_arr = sqrt(v_inf^2 + 2 mu/r_p) - sqrt(mu (2/r_p - 2/(r_p + r_a)))
!>  These are textbook patched-conic relations (e.g. Curtis, "Orbital Mechanics for Engineering
!>  Students", 4th ed., 2020, ch. 8; Vallado 2013 ch. 12).
!> Limitations (documented in docs/ASTRODYNAMICS.md): planets are points at their centers for the
!> heliocentric arc, no launch-vehicle performance model, no plane-change cost for a
!> parking-orbit inclination constraint, arrival asymptote expressed in ICRF (not Mars-equator).
module ares_transfer
  use ares_kinds, only: dp
  use ares_constants
  use ares_vec, only: cross, norm3, ecliptic_to_equatorial
  use ares_status
  use ares_lambert, only: lambert_izzo
  use ares_kepler, only: coe_t, rv_to_coe
  use ares_ephemeris
  use ares_neldermead, only: objective_t, nelder_mead
  use ares_bodies, only: body_t, body_lookup
  implicit none
  private

  integer, parameter, public :: OBJ_C3 = 1, OBJ_VINF_ARR = 2, OBJ_DV_TOTAL = 3

  type, public :: transfer_config_t
    integer  :: dep_body = 399
    integer  :: arr_body = 499
    integer  :: ephem_model = EPHEM_AUTO
    integer  :: nrev = 0
    logical  :: prograde = .true.
    logical  :: lowpath = .true.
    real(dp) :: mu_central = GM_SUN
    real(dp) :: mu_dep = GM_EARTH
    real(dp) :: r_dep_body = R_EARTH_EQ
    real(dp) :: dep_park_alt = 200.0_dp      !< km, circular parking orbit altitude
    real(dp) :: mu_arr = GM_MARS_SYS
    real(dp) :: r_arr_body = R_MARS_EQ
    real(dp) :: arr_peri_alt = 400.0_dp      !< km, capture-orbit periapsis altitude
    real(dp) :: arr_apo_alt  = 400.0_dp      !< km, capture-orbit apoapsis altitude
    logical  :: capture = .true.             !< include capture burn in dv_total
    !> Conditioning guard: transfers with |sin(transfer angle)| below this value have a transfer
    !> plane that rotates over seconds of epoch change (near-180/360 deg geometry). They are
    !> flagged ill_conditioned and excluded from porkchop minima and optimisation.
    !> 1e-3 (~0.057 deg from 180 deg) chosen from the 2026 near-nodal case study (docs/adr/ADR-005).
    real(dp) :: min_sin_angle = 1.0e-3_dp
  end type transfer_config_t

  type, public :: transfer_t
    integer  :: stat = ARES_ERR_INPUT
    integer  :: ephem_used_dep = 0, ephem_used_arr = 0
    logical  :: dep_body_approximated = .false.
    logical  :: ill_conditioned = .false.     !< |sin(transfer angle)| < cfg%min_sin_angle
    real(dp) :: jd_dep = 0.0_dp, jd_arr = 0.0_dp, tof_days = 0.0_dp
    real(dp) :: r1(3) = 0.0_dp, v1(3) = 0.0_dp, r2(3) = 0.0_dp, v2(3) = 0.0_dp
    real(dp) :: vp1(3) = 0.0_dp, vp2(3) = 0.0_dp
    real(dp) :: vinf_dep(3) = 0.0_dp, vinf_arr(3) = 0.0_dp
    real(dp) :: c3 = 0.0_dp, vinf_dep_mag = 0.0_dp, vinf_arr_mag = 0.0_dp
    real(dp) :: dla_deg = 0.0_dp, rla_deg = 0.0_dp
    real(dp) :: arr_dec_deg = 0.0_dp, arr_ra_deg = 0.0_dp
    real(dp) :: dv_dep = 0.0_dp, dv_arr = 0.0_dp, dv_total = 0.0_dp
    real(dp) :: transfer_angle_deg = 0.0_dp
    real(dp) :: sma_km = 0.0_dp, ecc = 0.0_dp, inc_deg = 0.0_dp
  end type transfer_t

  !> Transfer-type filter: TT_ANY, TT_TYPE1 (heliocentric transfer angle < 180 deg),
  !> TT_TYPE2 (180..360 deg). Definitions as in NASA/TM-2010-216764.
  integer, parameter, public :: TT_ANY = 0, TT_TYPE1 = 1, TT_TYPE2 = 2

  type, extends(objective_t) :: transfer_objective_t
    type(transfer_config_t) :: cfg
    integer :: which = OBJ_C3
    integer :: ttype = TT_ANY
  contains
    procedure :: eval => transfer_objective_eval
  end type transfer_objective_t

  public :: compute_transfer, porkchop, optimize_transfer, objective_value, transfer_set_bodies

contains

  !> Set departure/arrival bodies and their GM and radius from the body table (ares_bodies).
  !> The Sun is not allowed as an endpoint (no parking or capture orbit about it).
  subroutine transfer_set_bodies(cfg, dep, arr, stat)
    type(transfer_config_t), intent(inout) :: cfg
    integer, intent(in) :: dep, arr
    integer, intent(out) :: stat
    type(body_t) :: bd, ba
    stat = ARES_ERR_INPUT
    if (dep == arr .or. dep == 10 .or. arr == 10) return
    call body_lookup(dep, bd, stat); if (stat /= ARES_OK) return
    call body_lookup(arr, ba, stat); if (stat /= ARES_OK) return
    cfg%dep_body = dep; cfg%arr_body = arr
    cfg%mu_dep = bd%gm; cfg%r_dep_body = bd%r_eq
    cfg%mu_arr = ba%gm; cfg%r_arr_body = ba%r_eq
  end subroutine transfer_set_bodies

  subroutine compute_transfer(cfg, jd_dep, jd_arr, tr)
    type(transfer_config_t), intent(in) :: cfg
    real(dp), intent(in) :: jd_dep, jd_arr
    type(transfer_t), intent(out) :: tr
    real(dp) :: rp1(3), rp2(3), tof, h(3), veq(3), rp, ra, a_cap
    type(coe_t) :: el
    integer :: st

    tr%jd_dep = jd_dep; tr%jd_arr = jd_arr
    tr%tof_days = jd_arr - jd_dep
    if (tr%tof_days <= 0.0_dp) then
      tr%stat = ARES_ERR_INPUT; return
    end if
    call ephem_state(cfg%dep_body, jd_dep, cfg%ephem_model, FRAME_ECLIPJ2000, rp1, tr%vp1, &
                     tr%ephem_used_dep, tr%stat, tr%dep_body_approximated)
    if (tr%stat /= ARES_OK) return
    call ephem_state(cfg%arr_body, jd_arr, cfg%ephem_model, FRAME_ECLIPJ2000, rp2, tr%vp2, &
                     tr%ephem_used_arr, tr%stat)
    if (tr%stat /= ARES_OK) return
    tr%r1 = rp1; tr%r2 = rp2
    tof = tr%tof_days * SEC_PER_DAY
    call lambert_izzo(cfg%mu_central, rp1, rp2, tof, cfg%nrev, cfg%prograde, cfg%lowpath, &
                      tr%v1, tr%v2, tr%stat)
    if (tr%stat /= ARES_OK) return

    tr%vinf_dep = tr%v1 - tr%vp1
    tr%vinf_arr = tr%v2 - tr%vp2
    tr%vinf_dep_mag = norm3(tr%vinf_dep)
    tr%vinf_arr_mag = norm3(tr%vinf_arr)
    tr%c3 = tr%vinf_dep_mag**2

    veq = ecliptic_to_equatorial(tr%vinf_dep)
    tr%dla_deg = asin(max(-1.0_dp, min(1.0_dp, veq(3)/tr%vinf_dep_mag))) * RAD2DEG
    tr%rla_deg = modulo(atan2(veq(2), veq(1)) * RAD2DEG, 360.0_dp)
    veq = ecliptic_to_equatorial(tr%vinf_arr)
    tr%arr_dec_deg = asin(max(-1.0_dp, min(1.0_dp, veq(3)/tr%vinf_arr_mag))) * RAD2DEG
    tr%arr_ra_deg = modulo(atan2(veq(2), veq(1)) * RAD2DEG, 360.0_dp)

    ! Transfer angle measured in the direction of motion
    h = cross(rp1, tr%v1)
    tr%transfer_angle_deg = acos(max(-1.0_dp, min(1.0_dp, &
        dot_product(rp1, rp2)/(norm3(rp1)*norm3(rp2))))) * RAD2DEG
    if (dot_product(cross(rp1, rp2), h) < 0.0_dp) tr%transfer_angle_deg = 360.0_dp - tr%transfer_angle_deg
    tr%ill_conditioned = norm3(cross(rp1, rp2)) / (norm3(rp1)*norm3(rp2)) < cfg%min_sin_angle

    call rv_to_coe(rp1, tr%v1, cfg%mu_central, el, st)
    if (st == ARES_OK) then
      tr%sma_km = el%a; tr%ecc = el%e; tr%inc_deg = el%inc*RAD2DEG
    end if

    rp = cfg%r_dep_body + cfg%dep_park_alt
    tr%dv_dep = sqrt(tr%c3 + 2.0_dp*cfg%mu_dep/rp) - sqrt(cfg%mu_dep/rp)
    if (cfg%capture) then
      rp = cfg%r_arr_body + cfg%arr_peri_alt
      ra = cfg%r_arr_body + max(cfg%arr_apo_alt, cfg%arr_peri_alt)
      a_cap = 0.5_dp*(rp + ra)
      tr%dv_arr = sqrt(tr%vinf_arr_mag**2 + 2.0_dp*cfg%mu_arr/rp) &
                - sqrt(cfg%mu_arr*(2.0_dp/rp - 1.0_dp/a_cap))
    else
      tr%dv_arr = 0.0_dp
    end if
    tr%dv_total = tr%dv_dep + tr%dv_arr
    tr%stat = ARES_OK
  end subroutine compute_transfer

  pure real(dp) function objective_value(tr, which)
    type(transfer_t), intent(in) :: tr
    integer, intent(in) :: which
    select case (which)
    case (OBJ_C3);       objective_value = tr%c3
    case (OBJ_VINF_ARR); objective_value = tr%vinf_arr_mag
    case default;        objective_value = tr%dv_total
    end select
  end function objective_value

  !> Departure x time-of-flight grid. Arrays are (n_dep, n_tof).
  !> Parallelised with OpenMP over the grid; ephemeris tables are preloaded first.
  subroutine porkchop(cfg, jd_dep0, dep_step, n_dep, tof0, tof_step, n_tof, c3, vinf_arr, &
                      dv_total, stat_grid)
    type(transfer_config_t), intent(in) :: cfg
    real(dp), intent(in) :: jd_dep0, dep_step, tof0, tof_step
    integer, intent(in) :: n_dep, n_tof
    real(dp), intent(out) :: c3(n_dep, n_tof), vinf_arr(n_dep, n_tof), dv_total(n_dep, n_tof)
    integer, intent(out) :: stat_grid(n_dep, n_tof)
    integer :: i, j
    type(transfer_t) :: tr

    call ephem_preload([cfg%dep_body, cfg%arr_body])
    !$omp parallel do collapse(2) private(i, j, tr) schedule(dynamic, 16)
    do j = 1, n_tof
      do i = 1, n_dep
        call compute_transfer(cfg, jd_dep0 + (i-1)*dep_step, &
                              jd_dep0 + (i-1)*dep_step + tof0 + (j-1)*tof_step, tr)
        stat_grid(i, j) = tr%stat
        if (tr%stat == ARES_OK .and. tr%ill_conditioned) stat_grid(i, j) = ARES_ERR_SINGULAR
        if (stat_grid(i, j) == ARES_OK) then
          c3(i, j) = tr%c3
          vinf_arr(i, j) = tr%vinf_arr_mag
          dv_total(i, j) = tr%dv_total
        else
          c3(i, j) = ieee_nan()
          vinf_arr(i, j) = ieee_nan()
          dv_total(i, j) = ieee_nan()
        end if
      end do
    end do
    !$omp end parallel do
  end subroutine porkchop

  pure real(dp) function ieee_nan()
    use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan
    ieee_nan = ieee_value(1.0_dp, ieee_quiet_nan)
  end function ieee_nan

  pure logical function type_ok(tr, ttype)
    type(transfer_t), intent(in) :: tr
    integer, intent(in) :: ttype
    select case (ttype)
    case (TT_TYPE1); type_ok = tr%transfer_angle_deg < 180.0_dp
    case (TT_TYPE2); type_ok = tr%transfer_angle_deg > 180.0_dp
    case default;    type_ok = .true.
    end select
  end function type_ok

  function transfer_objective_eval(self, x) result(fx)
    class(transfer_objective_t), intent(inout) :: self
    real(dp), intent(in) :: x(:)
    real(dp) :: fx
    type(transfer_t) :: tr
    call compute_transfer(self%cfg, x(1), x(1) + x(2), tr)
    if (tr%stat == ARES_OK .and. type_ok(tr, self%ttype) .and. .not. tr%ill_conditioned) then
      fx = objective_value(tr, self%which)
    else
      fx = huge(1.0_dp) / 4.0_dp
    end if
  end function transfer_objective_eval

  !> Global grid scan (1-day departure x 2-day TOF by default) followed by Nelder-Mead refinement
  !> of the best grid cell. Optional transfer-type filter (TT_TYPE1 / TT_TYPE2).
  subroutine optimize_transfer(cfg, which, dep_lo, dep_hi, tof_lo, tof_hi, best, neval, stat, &
                               grid_dep_step, grid_tof_step, ttype)
    type(transfer_config_t), intent(in) :: cfg
    integer, intent(in) :: which
    real(dp), intent(in) :: dep_lo, dep_hi, tof_lo, tof_hi
    type(transfer_t), intent(out) :: best
    integer, intent(out) :: neval, stat
    real(dp), intent(in), optional :: grid_dep_step, grid_tof_step
    integer, intent(in), optional :: ttype
    real(dp) :: ds, ts, x(2), xopt(2), fx
    integer :: nd, nt, loc(2), i, j, tt
    real(dp), allocatable :: f(:,:)
    type(transfer_t) :: tr
    type(transfer_objective_t) :: obj

    ds = 1.0_dp; ts = 2.0_dp; tt = TT_ANY
    if (present(grid_dep_step)) ds = grid_dep_step
    if (present(grid_tof_step)) ts = grid_tof_step
    if (present(ttype)) tt = ttype
    if (dep_hi <= dep_lo .or. tof_hi <= tof_lo .or. tof_lo <= 0.0_dp .or. ds <= 0.0_dp &
        .or. ts <= 0.0_dp) then
      stat = ARES_ERR_INPUT; neval = 0; return
    end if
    nd = int((dep_hi - dep_lo)/ds) + 1
    nt = int((tof_hi - tof_lo)/ts) + 1
    allocate(f(nd, nt))
    call ephem_preload([cfg%dep_body, cfg%arr_body])
    !$omp parallel do collapse(2) private(i, j, tr) schedule(dynamic, 16)
    do j = 1, nt
      do i = 1, nd
        call compute_transfer(cfg, dep_lo + (i-1)*ds, dep_lo + (i-1)*ds + tof_lo + (j-1)*ts, tr)
        if (tr%stat == ARES_OK .and. type_ok(tr, tt) .and. .not. tr%ill_conditioned) then
          f(i, j) = objective_value(tr, which)
        else
          f(i, j) = huge(1.0_dp)
        end if
      end do
    end do
    !$omp end parallel do
    if (all(f >= huge(1.0_dp))) then
      stat = ARES_ERR_NO_SOLUTION; neval = nd*nt; return
    end if
    loc = minloc(f)
    x = [dep_lo + (loc(1)-1)*ds, tof_lo + (loc(2)-1)*ts]
    obj%cfg = cfg
    obj%which = which
    obj%ttype = tt
    call nelder_mead(obj, x, [ds, ts], [dep_lo, tof_lo], [dep_hi, tof_hi], 1.0e-6_dp, 1.0e-12_dp, &
                     2000, xopt, fx, neval, stat)
    neval = neval + nd*nt
    call compute_transfer(cfg, xopt(1), xopt(1) + xopt(2), best)
    if (best%stat /= ARES_OK) stat = best%stat
  end subroutine optimize_transfer
end module ares_transfer
