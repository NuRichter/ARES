!> Validation: measured Mars atmosphere profile (Mars Pathfinder ASI/MET EDL derived profile, PDS) and its
!> use in the dynamics.
!>  1. Data integrity: row count / range / reference radius as in the PDS label.
!>  2. Ideal-gas consistency of the tabulated values: T = p M / (rho R*) at every node (R* = 8314.462618
!>     J/(kmol K), CODATA 2018). Tests units (mbar -> Pa) and column mapping. Limit: 5-digit table rounding.
!>  3. Hydrostatic consistency: p(z1) - p(z2) = integral of rho g dz with g = GM/(r_ref + z)^2, because the
!>     PDS pressure was obtained by integrating hydrostatic equilibrium from the density.
!>  4. Interpolator: nodes reproduced exactly; out-of-range altitudes rejected (no extrapolation).
!>  5. Dynamics: terminal velocity in the Pathfinder atmosphere vs sqrt(2 g / (rho CdA/m)) for a slow
!>     (parachute-like) body, energy non-increasing, co-rotation without drag.
program val_mars_profile
  use ares_kinds, only: dp
  use ares_constants, only: GM_MARS_SYS, DEG2RAD, SEC_PER_DAY
  use ares_status
  use ares_atm_profile
  use ares_ode
  use ares_dynamics, only: profile_drag_t
  use ares_testkit
  implicit none
  real(dp), parameter :: RSTAR = 8314.462618_dp
  type(atm_profile_t) :: pr
  type(profile_state_t) :: s
  type(profile_drag_t) :: sys
  type(ode_options_t) :: opt
  type(ode_stats_t) :: stats
  type(ode_track_t) :: tr
  real(dp) :: emax, e, dp_int, dp_tab, g1, g2, z1, z2, y0(6), y1(6), dy(6), h, v, vt, e0, e1, einc, g
  integer :: st, i, k

  call tk_begin('val_mars_profile')
  call pr%load(tk_data_dir() // '/atmosphere/mars/mpf_edl_profile.csv', st)
  if (st /= ARES_OK) then
    call tk_record('Pathfinder profile', S_SKIP, note='run python -I tools/fetch_mars_profiles.py')
    call tk_end(); stop
  end if

  ! ---- 1. integrity
  call tk_check_true('701 rows (PDS label FILE_RECORDS)', pr%n == 701)
  call tk_check_le('lowest altitude 8.959 km', abs(pr%alt_min() - 8.959_dp), 0.0_dp, 'km')
  call tk_check_le('highest altitude 140.855 km', abs(pr%alt_max() - 140.855_dp), 0.0_dp, 'km')
  call tk_check_le('reference radius 3389.72 km (PDS ALTITUDE description)', abs(pr%r_ref_km - 3389.72_dp), 0.0_dp, 'km')

  ! ---- 2. ideal gas
  emax = 0.0_dp
  do i = 1, pr%n
    e = abs(exp(pr%lnp(i)) * pr%m(i) / (exp(pr%lnrho(i)) * RSTAR) / pr%t(i) - 1.0_dp)
    emax = max(emax, e)
  end do
  call tk_check_le('ideal gas T = pM/(rho R*) at all 701 nodes (relative)', emax, 2.0e-4_dp, '', &
       'table has 5 significant digits')

  ! ---- 3. hydrostatic, trapezoid on the nodes over 9..140 km
  dp_int = 0.0_dp
  do i = 1, pr%n - 1
    z1 = pr%alt(i); z2 = pr%alt(i+1)
    g1 = GM_MARS_SYS / (pr%r_ref_km + z1)**2 * 1.0e3_dp       ! m/s^2
    g2 = GM_MARS_SYS / (pr%r_ref_km + z2)**2 * 1.0e3_dp
    ! exact integral of an exponential rho between nodes (rho log-linear), g taken as the mean
    dp_int = dp_int + 0.5_dp*(g1 + g2) * (z2 - z1)*1.0e3_dp * &
             logmean(exp(pr%lnrho(i)), exp(pr%lnrho(i+1)))
  end do
  dp_tab = exp(pr%lnp(1)) - exp(pr%lnp(pr%n))
  call tk_check_le('hydrostatic: p(9 km) - p(141 km) vs integral rho g dz (relative)', abs(dp_int/dp_tab - 1.0_dp), &
       5.0e-3_dp, '', 'g = GM/(3389.72 km + z)^2; the PDS g model is not stated')

  ! ---- 4. interpolator
  emax = 0.0_dp
  do i = 1, pr%n, 7
    call pr%eval(pr%alt(i), s, st)
    emax = max(emax, abs(log(s%rho) - pr%lnrho(i)), abs(log(s%p_pa) - pr%lnp(i)), abs(s%t_k - pr%t(i)))
  end do
  call tk_check_le('nodes reproduced by the interpolator', emax, 1.0e-12_dp)
  call pr%eval(5.0_dp, s, k)
  call pr%eval(150.0_dp, s, st)
  call tk_check_true('below 8.959 km and above 140.855 km rejected (no extrapolation)', &
       k == ARES_ERR_DOMAIN .and. st == ARES_ERR_DOMAIN)

  ! ---- 5. dynamics
  sys%mu = GM_MARS_SYS; sys%r_ref = pr%r_ref_km; sys%atm = pr
  sys%omega = 350.891982443297_dp * DEG2RAD / SEC_PER_DAY       ! IAU 2015 W1 (pck00011)
  sys%cd_a_over_m = 5.0_dp                                      ! slow descent keeps v_t quasi-steady
  y0 = [0.0_dp, 0.0_dp, pr%r_ref_km + 30.0_dp, 0.0_dp, 0.0_dp, 0.0_dp]
  opt = ode_options_t(method=ODE_DOP853, rtol=1.0e-10_dp, atol=1.0e-12_dp)
  call ode_integrate(sys, 0.0_dp, y0, 400.0_dp, opt, y1, stats, st, tr)
  h = norm2(y1(1:3)) - pr%r_ref_km
  call pr%eval(h, s, st)
  g = GM_MARS_SYS / norm2(y1(1:3))**2 * 1.0e3_dp
  vt = sqrt(2.0_dp * g / (s%rho * sys%cd_a_over_m))
  v = norm2(y1(4:6)) * 1.0e3_dp
  call tk_check_true('descent stayed inside the tabulated range', sys%n_below == 0 .and. sys%n_above == 0)
  call tk_check_le('terminal velocity at h = ' // ftoa(h) // ' km vs sqrt(2g/(rho CdA/m))', abs(v/vt - 1.0_dp), &
       0.02_dp, 'relative', 'v = ' // ftoa(v) // ' m/s')
  einc = 0.0_dp
  e0 = 0.5_dp*dot_product(tr%y(4:6,1), tr%y(4:6,1)) - GM_MARS_SYS/norm2(tr%y(1:3,1))
  do k = 2, tr%n
    e1 = 0.5_dp*dot_product(tr%y(4:6,k), tr%y(4:6,k)) - GM_MARS_SYS/norm2(tr%y(1:3,k))
    einc = max(einc, e1 - e0); e0 = e1
  end do
  call tk_check_le('mechanical energy never increases (' // itoa(tr%n) // ' steps)', einc, 1.0e-12_dp, 'km^2/s^2')
  y0 = [pr%r_ref_km + 20.0_dp, 0.0_dp, 0.0_dp, 0.0_dp, sys%omega*(pr%r_ref_km + 20.0_dp), 0.0_dp]
  call sys%rhs(0.0_dp, y0, dy)
  call tk_check_le('co-rotating particle feels no drag', norm2(dy(4:6) + GM_MARS_SYS*y0(1:3)/norm2(y0(1:3))**3), &
       1.0e-15_dp, 'km/s^2')
  call tk_end()

contains
  pure real(dp) function logmean(a, b)
    real(dp), intent(in) :: a, b
    if (abs(a - b) <= 1.0e-12_dp*max(a, b)) then
      logmean = a
    else
      logmean = (a - b) / log(a/b)
    end if
  end function logmean
  function ftoa(x) result(r)
    real(dp), intent(in) :: x
    character(len=:), allocatable :: r
    character(len=24) :: b
    write(b, '(f12.3)') x
    r = trim(adjustl(b))
  end function ftoa
  function itoa(i) result(r)
    integer, intent(in) :: i
    character(len=:), allocatable :: r
    character(len=16) :: b
    write(b, '(i0)') i
    r = trim(b)
  end function itoa
end program val_mars_profile
