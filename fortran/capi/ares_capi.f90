!> ARES by NuRichter — stable C ABI for the Python orchestration layer.
!>
!> NOTE: binding labels must never equal a module name (e.g. 'ares_lambert'): that is a
!> global-identifier clash which gfortran 16.2 accepted silently and miscompiled into infinite
!> self-recursion (found 2026-11-28). Entry points therefore use verb suffixes.
!> Design (ADR-001): coarse-grained, batched entry points; plain C types only; every function
!> returns an ARES status code (0 = OK). Arrays are C-contiguous double buffers owned by the
!> caller. No global state is mutated except the data directory and the lazy ephemeris cache.
!>
!> Transfer result layout (out[ARES_TRANSFER_NOUT = 24], 0-based C indices):
!>   0 jd_dep_tdb   1 jd_arr_tdb   2 tof_days     3 c3_km2s2     4 vinf_dep_kms 5 dla_deg
!>   6 rla_deg      7 vinf_arr_kms 8 arr_dec_deg  9 arr_ra_deg  10 dv_dep_kms  11 dv_arr_kms
!>  12 dv_total_kms 13 transfer_angle_deg 14 sma_km 15 ecc 16 inc_deg 17 ephem_used_dep
!>  18 ephem_used_arr 19 dep_body_substituted (0/1) 20 evaluations (ares_optimize only)
!>  21..23 reserved (0). State vectors are returned in vecs[12] = r1, v1, r2, v2.
module ares_capi
  use, intrinsic :: iso_c_binding
  use ares_kinds, only: dp
  use ares_status
  use ares_version, only: ARES_VERSION_STRING
  use ares_time, only: jd_utc_to_tdb, jd_tdb_to_utc
  use ares_kepler, only: propagate_universal
  use ares_lambert, only: lambert_izzo
  use ares_ephemeris
  use ares_transfer
  use ares_ode
  use ares_dynamics, only: twobody_t
  use ares_bodies, only: body_t, body_lookup
  use ares_atm_ussa76, only: atm_state_t, ussa76
  use ares_rotation, only: iau_orientation, iau_icrf_to_body_fixed
  implicit none
  private

  integer(c_int), parameter, public :: ARES_TRANSFER_NOUT = 24

contains

  integer(c_int) function ares_capi_version(buf, n) bind(C, name='ares_capi_version')
    character(kind=c_char), intent(out) :: buf(*)
    integer(c_int), value :: n
    integer :: i, l
    l = min(int(n) - 1, len(ARES_VERSION_STRING))
    do i = 1, l
      buf(i) = ARES_VERSION_STRING(i:i)
    end do
    if (n > 0) buf(max(l, 0) + 1) = c_null_char
    ares_capi_version = ARES_OK
  end function ares_capi_version

  integer(c_int) function ares_set_data_dir(path, n) bind(C, name='ares_set_data_dir')
    character(kind=c_char), intent(in) :: path(*)
    integer(c_int), value :: n
    character(len=:), allocatable :: s
    integer :: i
    allocate(character(len=n) :: s)
    do i = 1, n
      s(i:i) = path(i)
    end do
    call ephem_set_data_dir(s)
    ares_set_data_dir = ARES_OK
  end function ares_set_data_dir

  integer(c_int) function ares_utc_to_tdb(jd_utc, jd_tdb) bind(C, name='ares_utc_to_tdb')
    real(c_double), value :: jd_utc
    real(c_double), intent(out) :: jd_tdb
    integer :: st
    call jd_utc_to_tdb(jd_utc, jd_tdb, st)
    ares_utc_to_tdb = st
  end function ares_utc_to_tdb

  integer(c_int) function ares_tdb_to_utc(jd_tdb, jd_utc) bind(C, name='ares_tdb_to_utc')
    real(c_double), value :: jd_tdb
    real(c_double), intent(out) :: jd_utc
    integer :: st
    call jd_tdb_to_utc(jd_tdb, jd_utc, st)
    ares_tdb_to_utc = st
  end function ares_tdb_to_utc

  integer(c_int) function ares_lambert_solve(mu, r1, r2, tof, nrev, prograde, lowpath, v1, v2) &
      bind(C, name='ares_lambert_solve')
    real(c_double), value :: mu, tof
    real(c_double), intent(in) :: r1(3), r2(3)
    integer(c_int), value :: nrev, prograde, lowpath
    real(c_double), intent(out) :: v1(3), v2(3)
    integer :: st
    call lambert_izzo(mu, r1, r2, tof, int(nrev), prograde /= 0, lowpath /= 0, v1, v2, st)
    ares_lambert_solve = st
  end function ares_lambert_solve

  integer(c_int) function ares_kepler_propagate(r0, v0, dt, mu, r, v) bind(C, name='ares_kepler_propagate')
    real(c_double), intent(in) :: r0(3), v0(3)
    real(c_double), value :: dt, mu
    real(c_double), intent(out) :: r(3), v(3)
    integer :: st
    call propagate_universal(r0, v0, dt, mu, r, v, st)
    ares_kepler_propagate = st
  end function ares_kepler_propagate

  !> Two-body numerical propagation with a selectable integrator (for cross-validation against
  !> SciPy). method: 1 RK4 (rk4_steps), 2 DP5(4), 3 DOP853. counts(3) = nfev, naccept, nreject.
  integer(c_int) function ares_ode_twobody(mu, y0, t1, method, rtol, atol, rk4_steps, y1, counts) &
      bind(C, name='ares_ode_twobody')
    real(c_double), value :: mu, t1, rtol, atol
    real(c_double), intent(in) :: y0(6)
    integer(c_int), value :: method, rk4_steps
    real(c_double), intent(out) :: y1(6)
    integer(c_int), intent(out) :: counts(3)
    type(twobody_t) :: sys
    type(ode_options_t) :: o
    type(ode_stats_t) :: s
    integer :: st
    sys%mu = mu
    o%method = int(method); o%rtol = rtol; o%atol = atol; o%rk4_steps = int(rk4_steps)
    call ode_integrate(sys, 0.0_dp, y0, t1, o, y1, s, st)
    counts = [int(s%nfev, c_int), int(s%naccept, c_int), int(s%nreject, c_int)]
    ares_ode_twobody = st
  end function ares_ode_twobody

  integer(c_int) function ares_ephem_state(naif, jd_tdb, model, frame, r, v, model_used) &
      bind(C, name='ares_ephem_state')
    integer(c_int), value :: naif, model, frame
    real(c_double), value :: jd_tdb
    real(c_double), intent(out) :: r(3), v(3)
    integer(c_int), intent(out) :: model_used
    integer :: st, mu_
    call ephem_state(int(naif), jd_tdb, int(model), int(frame), r, v, mu_, st)
    model_used = mu_
    ares_ephem_state = st
  end function ares_ephem_state

  subroutine to_cfg(params, cfg)
    real(c_double), intent(in) :: params(8)
    type(transfer_config_t), intent(out) :: cfg
    ! params: dep_body, arr_body, ephem_model, park_alt, peri_alt, apo_alt, capture(0/1), nrev
    integer :: st
    call transfer_set_bodies(cfg, nint(params(1)), nint(params(2)), st)
    if (st /= ARES_OK) then
      cfg%dep_body = -1; cfg%arr_body = -1      ! makes compute_transfer fail with a status
    end if
    cfg%ephem_model = nint(params(3))
    cfg%dep_park_alt = params(4); cfg%arr_peri_alt = params(5); cfg%arr_apo_alt = params(6)
    cfg%capture = params(7) /= 0.0_dp
    cfg%nrev = nint(params(8))
  end subroutine to_cfg

  !> U.S. Standard Atmosphere 1976 at geometric altitude z_km. out(10) = z_km, h_km, T [K], T_M [K],
  !> P [Pa], rho [kg/m^3], a [m/s], mu [kg/(m s)], nu [m^2/s], g [m/s^2].
  integer(c_int) function ares_atm_ussa76_eval(z_km, out) bind(C, name='ares_atm_ussa76_eval')
    real(c_double), value :: z_km
    real(c_double), intent(out) :: out(10)
    type(atm_state_t) :: s
    integer :: st
    call ussa76(z_km, s, st)
    out = [s%z_km, s%h_km, s%t_k, s%tm_k, s%p_pa, s%rho, s%a_ms, s%mu, s%nu, s%g_ms2]
    ares_atm_ussa76_eval = st
  end function ares_atm_ussa76_eval

  !> IAU 2015 orientation. out(4) = pole RA [deg], pole Dec [deg], W [deg], dW/dt [deg/day];
  !> m(9) = ICRF -> body-fixed matrix, column-major (Fortran order). mean /= 0 drops periodic pole terms.
  integer(c_int) function ares_body_orientation(naif, jd_tdb, mean, out, m) bind(C, name='ares_body_orientation')
    integer(c_int), value :: naif, mean
    real(c_double), value :: jd_tdb
    real(c_double), intent(out) :: out(4), m(9)
    real(dp) :: mm(3, 3)
    integer :: st
    call iau_orientation(naif, jd_tdb, out(1), out(2), out(3), out(4), st, mean /= 0)
    m = 0.0_dp
    if (st == ARES_OK .and. mean == 0) then
      call iau_icrf_to_body_fixed(naif, jd_tdb, mm, st)
      m = reshape(mm, [9])
    end if
    ares_body_orientation = st
  end function ares_body_orientation

  !> Body constants: GM [km^3/s^2], radius [km], is_system (1 if GM includes satellites).
  integer(c_int) function ares_body_info(naif, gm, r_eq, is_system) bind(C, name='ares_body_info')
    integer(c_int), value :: naif
    real(c_double), intent(out) :: gm, r_eq
    integer(c_int), intent(out) :: is_system
    type(body_t) :: b
    integer :: st
    call body_lookup(int(naif), b, st)
    gm = b%gm; r_eq = b%r_eq; is_system = merge(1, 0, b%gm_is_system)
    ares_body_info = st
  end function ares_body_info

  !> Single transfer. params(8) as in to_cfg. out(24) layout in module header.
  !> vecs(12) = r1, v1, r2, v2 (heliocentric ecliptic J2000, km, km/s).
  integer(c_int) function ares_transfer_compute(params, jd_dep, jd_arr, out, vecs) &
      bind(C, name='ares_transfer_compute')
    real(c_double), intent(in) :: params(8)
    real(c_double), value :: jd_dep, jd_arr
    real(c_double), intent(out) :: out(ARES_TRANSFER_NOUT), vecs(12)
    type(transfer_config_t) :: cfg
    type(transfer_t) :: tr
    call to_cfg(params, cfg)
    call compute_transfer(cfg, jd_dep, jd_arr, tr)
    out = 0.0_dp
    out(1:17) = [tr%jd_dep, tr%jd_arr, tr%tof_days, tr%c3, tr%vinf_dep_mag, tr%dla_deg, tr%rla_deg, &
                 tr%vinf_arr_mag, tr%arr_dec_deg, tr%arr_ra_deg, tr%dv_dep, tr%dv_arr, tr%dv_total, &
                 tr%transfer_angle_deg, tr%sma_km, tr%ecc, tr%inc_deg]
    out(18) = tr%ephem_used_dep; out(19) = tr%ephem_used_arr
    out(20) = merge(1.0_dp, 0.0_dp, tr%dep_body_approximated)
    vecs = [tr%r1, tr%v1, tr%r2, tr%v2]
    ares_transfer_compute = tr%stat
  end function ares_transfer_compute

  !> Batched porkchop grid. Output arrays are (n_dep, n_tof) in Fortran order, i.e. C arrays of
  !> shape [n_tof][n_dep].
  integer(c_int) function ares_porkchop(params, jd_dep0, dep_step, n_dep, tof0, tof_step, n_tof, &
      c3, vinf_arr, dv_total, stat_grid) bind(C, name='ares_porkchop')
    real(c_double), intent(in) :: params(8)
    real(c_double), value :: jd_dep0, dep_step, tof0, tof_step
    integer(c_int), value :: n_dep, n_tof
    real(c_double), intent(out) :: c3(n_dep, n_tof), vinf_arr(n_dep, n_tof), dv_total(n_dep, n_tof)
    integer(c_int), intent(out) :: stat_grid(n_dep, n_tof)
    type(transfer_config_t) :: cfg
    integer, allocatable :: sg(:,:)
    if (n_dep < 1 .or. n_tof < 1 .or. dep_step <= 0.0_dp .or. tof_step <= 0.0_dp) then
      ares_porkchop = ARES_ERR_INPUT; return
    end if
    call to_cfg(params, cfg)
    allocate(sg(n_dep, n_tof))
    call porkchop(cfg, jd_dep0, dep_step, int(n_dep), tof0, tof_step, int(n_tof), c3, vinf_arr, dv_total, sg)
    stat_grid = int(sg, c_int)
    ares_porkchop = ARES_OK
  end function ares_porkchop

  !> Window optimisation. which: 1 C3, 2 v_inf arrival, 3 dv total. ttype: 0 any, 1, 2.
  integer(c_int) function ares_optimize(params, which, ttype, dep_lo, dep_hi, tof_lo, tof_hi, out, vecs) &
      bind(C, name='ares_optimize')
    real(c_double), intent(in) :: params(8)
    integer(c_int), value :: which, ttype
    real(c_double), value :: dep_lo, dep_hi, tof_lo, tof_hi
    real(c_double), intent(out) :: out(ARES_TRANSFER_NOUT), vecs(12)
    type(transfer_config_t) :: cfg
    type(transfer_t) :: tr
    integer :: neval, st
    call to_cfg(params, cfg)
    call optimize_transfer(cfg, int(which), dep_lo, dep_hi, tof_lo, tof_hi, tr, neval, st, ttype=int(ttype))
    out = 0.0_dp
    out(1:17) = [tr%jd_dep, tr%jd_arr, tr%tof_days, tr%c3, tr%vinf_dep_mag, tr%dla_deg, tr%rla_deg, &
                 tr%vinf_arr_mag, tr%arr_dec_deg, tr%arr_ra_deg, tr%dv_dep, tr%dv_arr, tr%dv_total, &
                 tr%transfer_angle_deg, tr%sma_km, tr%ecc, tr%inc_deg]
    out(18) = tr%ephem_used_dep; out(19) = tr%ephem_used_arr
    out(20) = merge(1.0_dp, 0.0_dp, tr%dep_body_approximated)
    out(21) = neval
    vecs = [tr%r1, tr%v1, tr%r2, tr%v2]
    if (tr%stat /= ARES_OK) st = tr%stat
    ares_optimize = st
  end function ares_optimize
end module ares_capi
