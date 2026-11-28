!> Validation: Earth drag dynamics (earth_drag_t) coupled to the USSA-1976 atmosphere.
!>  1. Terminal velocity: a body dropped over the pole (no co-rotation term) settles at the local analytic
!>     limit v_t = sqrt(2 g(h) / (rho(h) Cd A/m)). Quasi-steady, so agreement is limited by the slow change
!>     of rho along the fall; 1 % threshold.
!>  2. Mechanical energy never increases with drag on.
!>  3. A particle co-rotating with the atmosphere at the equator feels no drag.
!>  4. With drag off the system is the two-body problem (closure vs universal-variable propagation).
program val_drag
  use ares_kinds, only: dp
  use ares_constants, only: GM_EARTH, R_EARTH_EQ
  use ares_status
  use ares_ode
  use ares_dynamics, only: earth_drag_t
  use ares_atm_ussa76, only: atm_state_t, ussa76
  use ares_kepler, only: propagate_universal
  use ares_testkit
  implicit none
  type(earth_drag_t) :: sys
  type(ode_options_t) :: opt
  type(ode_stats_t) :: stats
  type(ode_track_t) :: tr
  type(atm_state_t) :: a
  real(dp) :: y0(6), y1(6), dy(6), h, vt, v, e0, e1, emax_inc, rr(3), vv(3)
  integer :: st, k

  call tk_begin('val_drag')

  ! ---- 1. terminal velocity
  sys%cd_a_over_m = 0.05_dp                       ! m^2/kg (e.g. sphere Cd 0.47, d ~ 0.37 m, m ~ 1 kg)
  y0 = [0.0_dp, 0.0_dp, R_EARTH_EQ + 20.0_dp, 0.0_dp, 0.0_dp, 0.0_dp]
  opt = ode_options_t(method=ODE_DOP853, rtol=1.0e-10_dp, atol=1.0e-12_dp)
  call ode_integrate(sys, 0.0_dp, y0, 600.0_dp, opt, y1, stats, st, tr)
  h = norm2(y1(1:3)) - R_EARTH_EQ
  call ussa76(h, a, st)
  vt = sqrt(2.0_dp * a%g_ms2 / (a%rho * sys%cd_a_over_m)) * 1.0e-3_dp     ! km/s
  v = norm2(y1(4:6))
  call tk_check_le('terminal velocity at h = ' // ftoa(h) // ' km vs analytic sqrt(2g/(rho CdA/m))', &
       abs(v/vt - 1.0_dp), 0.01_dp, 'relative', 'v = ' // ftoa(v*1000.0_dp) // ' m/s, v_t = ' // ftoa(vt*1000.0_dp))

  ! ---- 2. energy non-increasing along the accepted steps
  emax_inc = 0.0_dp
  e0 = 0.5_dp*dot_product(tr%y(4:6,1), tr%y(4:6,1)) - GM_EARTH/norm2(tr%y(1:3,1))
  do k = 2, tr%n
    e1 = 0.5_dp*dot_product(tr%y(4:6,k), tr%y(4:6,k)) - GM_EARTH/norm2(tr%y(1:3,k))
    emax_inc = max(emax_inc, e1 - e0)
    e0 = e1
  end do
  call tk_check_le('mechanical energy never increases (' // itoa(tr%n) // ' steps)', emax_inc, 1.0e-12_dp, 'km^2/s^2')

  ! ---- 3. co-rotating particle at the equator, 10 km altitude: drag must vanish
  y0 = [R_EARTH_EQ + 10.0_dp, 0.0_dp, 0.0_dp, 0.0_dp, sys%omega*(R_EARTH_EQ + 10.0_dp), 0.0_dp]
  call sys%rhs(0.0_dp, y0, dy)
  call tk_check_le('co-rotating particle: drag acceleration', &
       norm2(dy(4:6) + GM_EARTH*y0(1:3)/norm2(y0(1:3))**3), 1.0e-15_dp, 'km/s^2')

  ! ---- 4. drag off -> two-body
  sys%drag_on = .false.
  y0 = [7000.0_dp, 100.0_dp, 200.0_dp, 0.1_dp, 7.4_dp, 1.0_dp]
  call ode_integrate(sys, 0.0_dp, y0, 20000.0_dp, opt, y1, stats, st)
  call propagate_universal(y0(1:3), y0(4:6), 20000.0_dp, GM_EARTH, rr, vv, st)
  call tk_check_le('drag off equals two-body (DOP853 vs universal variables)', norm2(y1(1:3) - rr), 1.0e-3_dp, 'km')

  ! ---- 5. reporting above the model ceiling
  sys%drag_on = .true.; sys%n_above = 0
  y0 = [R_EARTH_EQ + 300.0_dp, 0.0_dp, 0.0_dp, 0.0_dp, 7.7_dp, 0.0_dp]
  call sys%rhs(0.0_dp, y0, dy)
  call tk_check_true('above 86 km: no density model -> counted in n_above (not silently zero)', sys%n_above == 1)
  call tk_end()

contains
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
end program val_drag
