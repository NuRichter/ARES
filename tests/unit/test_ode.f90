!> Unit tests: ODE integrators against analytic two-body motion.
program test_ode
  use ares_kinds, only: dp
  use ares_constants, only: PI, TWO_PI, GM_EARTH
  use ares_status
  use ares_kepler
  use ares_ode
  use ares_dynamics, only: twobody_t
  use ares_testkit
  implicit none
  type(twobody_t) :: sys
  type(ode_options_t) :: opt
  type(ode_stats_t) :: stats
  type(coe_t) :: el
  real(dp) :: r0(3), v0(3), y0(6), y1(6), rref(3), vref(3), a, per, err, e1, e2, order, tf
  integer :: st, k
  character(len=24), parameter :: NAMES(4) = [character(len=24) :: 'LEO e=0.001', 'GTO e=0.73', &
                                              'Molniya e=0.74', 'HEO e=0.95']
  real(dp), parameter :: ECC(4) = [0.001_dp, 0.73_dp, 0.74_dp, 0.95_dp]
  real(dp), parameter :: PSL(4) = [6878.0_dp, 11600.0_dp, 11800.0_dp, 13000.0_dp]

  call tk_begin('test_ode')
  sys%mu = GM_EARTH

  do k = 1, 4
    el%e = ECC(k); el%p = PSL(k); el%inc = 1.1_dp; el%raan = 0.4_dp; el%argp = 4.9_dp; el%nu = 0.2_dp
    call coe_to_rv(el, GM_EARTH, r0, v0, st)
    a = el%p/(1.0_dp - el%e**2)
    per = TWO_PI*sqrt(a**3/GM_EARTH)
    tf = 10.0_dp*per
    y0 = [r0, v0]
    call propagate_universal(r0, v0, tf, GM_EARTH, rref, vref, st)

    opt = ode_options_t(method=ODE_DOP853, rtol=1.0e-12_dp, atol=1.0e-12_dp)
    call ode_integrate(sys, 0.0_dp, y0, tf, opt, y1, stats, st)
    err = norm2(y1(1:3) - rref) / a
    call tk_check_le('DOP853 rtol=1e-12, 10 revs, ' // trim(NAMES(k)) // ' |dr|/a', err, 1.0e-7_dp, '', &
         'engineering acceptance threshold (not from literature); SciPy equivalence checked separately')
    write(*, '(a,i0,a,i0,a,i0)') '    nfev=', stats%nfev, ' naccept=', stats%naccept, ' nreject=', stats%nreject

    opt = ode_options_t(method=ODE_DP54, rtol=1.0e-11_dp, atol=1.0e-11_dp)
    call ode_integrate(sys, 0.0_dp, y0, tf, opt, y1, stats, st)
    err = norm2(y1(1:3) - rref) / a
    call tk_check_le('DP5(4) rtol=1e-11, 10 revs, ' // trim(NAMES(k)) // ' |dr|/a', err, 1.0e-6_dp, '', &
         'engineering acceptance threshold (not from literature)')
    write(*, '(a,i0,a,i0,a,i0)') '    nfev=', stats%nfev, ' naccept=', stats%naccept, ' nreject=', stats%nreject
  end do

  ! Backward integration returns to the initial state
  el%e = 0.5_dp; el%p = 9000.0_dp; el%inc = 0.3_dp; el%raan = 0.0_dp; el%argp = 0.0_dp; el%nu = 0.0_dp
  call coe_to_rv(el, GM_EARTH, r0, v0, st)
  y0 = [r0, v0]
  opt = ode_options_t(method=ODE_DOP853, rtol=1.0e-12_dp, atol=1.0e-12_dp)
  call ode_integrate(sys, 0.0_dp, y0, 50000.0_dp, opt, y1, stats, st)
  call ode_integrate(sys, 50000.0_dp, y1, 0.0_dp, opt, y0, stats, st)
  call tk_check_le('DOP853 forward/backward closure', norm2(y0(1:3) - r0), 1.0e-4_dp, 'km')

  ! RK4 observed order of convergence (expect 4)
  el%e = 0.1_dp; el%p = 7000.0_dp; el%nu = 0.0_dp
  call coe_to_rv(el, GM_EARTH, r0, v0, st)
  y0 = [r0, v0]
  call propagate_universal(r0, v0, 20000.0_dp, GM_EARTH, rref, vref, st)
  opt = ode_options_t(method=ODE_RK4, rk4_steps=1600)
  call ode_integrate(sys, 0.0_dp, y0, 20000.0_dp, opt, y1, stats, st)
  e1 = norm2(y1(1:3) - rref)
  opt%rk4_steps = 3200
  call ode_integrate(sys, 0.0_dp, y0, 20000.0_dp, opt, y1, stats, st)
  e2 = norm2(y1(1:3) - rref)
  order = log(e1/e2)/log(2.0_dp)
  call tk_check_le('RK4 observed order |p - 4|', abs(order - 4.0_dp), 0.15_dp, '', &
       'from 1600 vs 3200 steps (asymptotic regime)')

  ! Invalid tolerance rejected
  opt = ode_options_t(method=ODE_DOP853, rtol=0.0_dp)
  call ode_integrate(sys, 0.0_dp, y0, 100.0_dp, opt, y1, stats, st)
  call tk_check_true('rtol = 0 rejected', st == ARES_ERR_INPUT)

  call tk_end()
end program test_ode
