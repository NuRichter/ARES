!> Scientific validation: B-plane (ares_bplane).
!>  1. Inverse/forward round trip over 300 random approach geometries (v_inf 1-8 km/s, r_p 1-6 planet radii,
!>     random asymptote and B-plane angle, random reference pole).
!>  2. Inclination identity cos i = cos(delta_inf) cos(theta) (B-plane geometry, e.g. JPL Publ. 82-43).
!>  3. Independent propagation: B.T, B.R evaluated on states propagated by DOP853 (+/- 2 days) equal those
!>     at periapsis (B-plane quantities are invariants of the hyperbola).
!>  4. Asymptotic geometry: the offset of the incoming trajectory from the line through the planet centre
!>     along S converges to the B vector as 1/r (universal-variable propagation to r ~ 1e6 and 1e7 km).
!>     This fixes the sign/orientation convention independently of the closed-form expressions.
!>  5. Periapsis reached by numerical integration from the far state: |r| = r_p and r.v = 0.
!>  6. Application, NOT VALIDATED (no published reference found): arrival asymptote of the handbook
!>     2026 Type II transfer in the Mars true equator of date; minimum inclination; theta for a polar orbit.
program val_bplane
  use ares_kinds, only: dp
  use ares_constants, only: GM_MARS_SYS, R_MARS_EQ, DEG2RAD, RAD2DEG
  use ares_status
  use ares_vec, only: cross, ecliptic_to_equatorial
  use ares_time, only: jd_from_calendar, jd_utc_to_tdb
  use ares_kepler, only: propagate_universal
  use ares_ode
  use ares_dynamics, only: twobody_t
  use ares_bplane
  use ares_rotation, only: iau_icrf_to_body_equator
  use ares_ephemeris, only: EPHEM_TABLE
  use ares_transfer
  use ares_testkit
  implicit none
  real(dp), parameter :: MU = GM_MARS_SYS
  type(bplane_t) :: bp, bq
  type(twobody_t) :: tb
  type(ode_options_t) :: opt
  type(ode_stats_t) :: stats
  real(dp) :: vinf(3), k(3), rp, th, rper(3), vper(3), u(6), e1, e2, e3, e4, e5, eid, y1(6), y2(6)
  real(dp) :: r1(3), v1(3), d(2), rfar(2), t1, t2
  integer :: i, st, nfail
  real(dp) :: err_bt, err_s, rfar_act(2), q

  call tk_begin('val_bplane')
  call tk_rand_seed(20261129)
  tb%mu = MU

  ! ---- 1 & 2. round trip and inclination identity
  e1 = 0; e2 = 0; e3 = 0; e4 = 0; e5 = 0; eid = 0; nfail = 0
  do i = 1, 300
    call random_number(u)
    vinf = (1.0_dp + 7.0_dp*u(1)) * unitvec(u(2), u(3))
    k = unitvec(u(4), u(5))
    rp = R_MARS_EQ * (1.0_dp + 5.0_dp*u(6))
    call random_number(th); th = -180.0_dp + 360.0_dp*th
    call bplane_periapsis_state(vinf, MU, rp, th, k, rper, vper, st)
    if (st /= ARES_OK) then
      nfail = nfail + 1; cycle
    end if
    call bplane_from_state(rper, vper, MU, k, bp, st)
    if (st /= ARES_OK) then
      nfail = nfail + 1; cycle
    end if
    e1 = max(e1, abs(bp%vinf - norm2(vinf)) / norm2(vinf))
    e2 = max(e2, angle(bp%s_hat, vinf))
    e3 = max(e3, abs(bp%rp - rp) / rp)
    e4 = max(e4, abs(modulo(bp%theta_deg - th + 180.0_dp, 360.0_dp) - 180.0_dp))
    e5 = max(e5, abs(bp%b_mag - b_from_rp(rp, norm2(vinf), MU)) / bp%b_mag)
    eid = max(eid, abs(cos(bp%inc_deg*DEG2RAD) - cos(bp%dec_inf_deg*DEG2RAD)*cos(bp%theta_deg*DEG2RAD)))
  end do
  call tk_check_true('300 random geometries solved (no singular cases)', nfail == 0)
  call tk_check_le('round trip |v_inf| (relative)', e1, 1.0e-12_dp)
  call tk_check_le('round trip asymptote direction S', e2, 1.0e-9_dp, 'deg')
  call tk_check_le('round trip r_p (relative)', e3, 1.0e-11_dp)
  call tk_check_le('round trip B-plane angle theta', e4, 1.0e-9_dp, 'deg')
  call tk_check_le('b(r_p) closed form vs |h|/v_inf (relative)', e5, 1.0e-12_dp)
  call tk_check_le('identity cos i = cos(delta_inf) cos(theta)', eid, 1.0e-12_dp)

  ! reference case for 3-5: Mars, v_inf 2.65 km/s, r_p = R + 250 km, theta = 35 deg, tilted pole
  vinf = 2.65_dp * unitvec(0.31_dp, 0.62_dp)
  k = unitvec(0.83_dp, 0.12_dp)
  rp = R_MARS_EQ + 250.0_dp
  call bplane_periapsis_state(vinf, MU, rp, 35.0_dp, k, rper, vper, st)
  call bplane_from_state(rper, vper, MU, k, bp, st)

  ! ---- 3. invariance under numerical propagation
  opt = ode_options_t(method=ODE_DOP853, rtol=1.0e-12_dp, atol=1.0e-9_dp)
  err_bt = 0.0_dp
  do i = 1, 2
    t1 = merge(-2.0_dp, 2.0_dp, i == 1) * 86400.0_dp
    call ode_integrate(tb, 0.0_dp, [rper, vper], t1, opt, y1, stats, st)
    call bplane_from_state(y1(1:3), y1(4:6), MU, k, bq, st)
    err_bt = max(err_bt, abs(bq%b_dot_t - bp%b_dot_t), abs(bq%b_dot_r - bp%b_dot_r))
  end do
  call tk_check_le('B.T, B.R invariant along DOP853 arc (+/- 2 d)', err_bt, 1.0e-3_dp, 'km')

  ! ---- 4. asymptotic geometry (incoming branch, t < 0)
  rfar = [1.0e6_dp, 1.0e7_dp]
  do i = 1, 2
    t1 = -rfar(i) / bp%vinf
    call propagate_universal(rper, vper, t1, MU, r1, v1, st)
    d(i) = norm2((r1 - dot_product(r1, bp%s_hat)*bp%s_hat) - bp%b_vec)
    rfar_act(i) = norm2(r1)
    if (i == 2) err_s = angle(v1, bp%s_hat)
  end do
  q = MU / bp%vinf**2
  ! a hyperbola approaches its asymptote as q b / (2 r) (q = mu/v_inf^2 = semi-major axis magnitude)
  call tk_check_le('offset of incoming branch from B at 1e7 km vs asymptotic q b/(2r): |ratio - 1|', &
       abs(d(2) / (q*bp%b_mag/(2.0_dp*rfar_act(2))) - 1.0_dp), 0.1_dp)
  call tk_check_le('offset converges as 1/r: |ratio(1e6 km : 1e7 km) - 10| / 10', abs(d(1)/d(2) - 10.0_dp)/10.0_dp, &
       0.1_dp)
  call tk_check_le('incoming velocity at 1e7 km parallel to S', err_s, 1.0e-4_dp, 'deg', &
       'remaining bending ~ q b / r^2 = ' // 'about 3e-5 deg here')

  ! ---- 5. periapsis reached numerically from the far state
  t2 = -1.0e6_dp / bp%vinf
  call propagate_universal(rper, vper, t2, MU, r1, v1, st)
  call ode_integrate(tb, 0.0_dp, [r1, v1], -t2, opt, y2, stats, st)
  call tk_check_le('DOP853 from 1e6 km: |r| at t_p equals r_p', abs(norm2(y2(1:3)) - rp), 1.0e-3_dp, 'km')
  call tk_check_le('DOP853 from 1e6 km: radial velocity at t_p', abs(dot_product(y2(1:3), y2(4:6)))/norm2(y2(1:3)), &
       1.0e-6_dp, 'km/s')

  ! ---- unreachable inclination
  call bplane_theta_for_inclination(10.0_dp, 25.0_dp, t1, t2, st)
  call tk_check_true('inclination below |delta_inf| reported as no solution', st == ARES_ERR_NO_SOLUTION)

  ! ---- 6. application (NOT VALIDATED)
  block
    type(transfer_config_t) :: cfg
    type(transfer_t) :: tr
    real(dp) :: jd1, jd2, m(3, 3), vm(3), ra, ta, tb2
    character(len=160) :: note
    cfg%ephem_model = EPHEM_TABLE
    call jd_utc_to_tdb(jd_from_calendar(2026, 10, 31), jd1, st)
    call jd_utc_to_tdb(jd_from_calendar(2027, 8, 19), jd2, st)
    call compute_transfer(cfg, jd1, jd2, tr)
    call iau_icrf_to_body_equator(499, jd2, m, st)
    vm = matmul(m, ecliptic_to_equatorial(tr%vinf_arr))
    ra = modulo(atan2(vm(2), vm(1)) * RAD2DEG, 360.0_dp)
    call bplane_theta_for_inclination(90.0_dp, asin(vm(3)/norm2(vm))*RAD2DEG, ta, tb2, st)
    write(note, '(a,f7.3,a,f8.3,a,f7.3,a,f8.3,a,f8.3)') 'v_inf ', norm2(vm), ' km/s, RAP ', ra, ' deg, DAP ', &
         asin(vm(3)/norm2(vm))*RAD2DEG, ' deg; polar orbit theta ', ta, ' / ', tb2
    call tk_record('2026 Type II (10/31/26 -> 8/19/27) arrival asymptote in Mars true equator of date', S_NV, &
         asin(vm(3)/norm2(vm))*RAD2DEG, unit='deg', note=trim(note))
  end block
  call tk_end()

contains
  function unitvec(a, b) result(w)
    real(dp), intent(in) :: a, b
    real(dp) :: w(3), z, phi
    z = 2.0_dp*a - 1.0_dp; phi = 2.0_dp*acos(-1.0_dp)*b
    w = [sqrt(1.0_dp - z*z)*cos(phi), sqrt(1.0_dp - z*z)*sin(phi), z]
  end function unitvec
  pure real(dp) function angle(p, q)
    real(dp), intent(in) :: p(3), q(3)
    angle = atan2(norm2(cross(p, q)), dot_product(p, q)) * RAD2DEG
  end function angle
end program val_bplane
