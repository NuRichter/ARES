!> Unit tests: Kepler's equation, element conversions, universal-variable propagation.
program test_kepler
  use ares_kinds, only: dp
  use ares_constants, only: PI, TWO_PI, GM_EARTH
  use ares_status
  use ares_kepler
  use ares_testkit
  implicit none
  real(dp) :: m, e, ea, h, worst, x(6), r(3), v(3), r2(3), v2(3), r3(3), v3(3)
  real(dp) :: mu, a, per, eps0, eps1, hv0(3), hv1(3), worst_e, worst_h
  real(dp) :: nu_err, wr, wv
  integer :: i, st, nfail
  type(coe_t) :: el, el2

  call tk_begin('test_kepler')
  call tk_rand_seed(424242)

  ! --- Kepler elliptic: residual over random (M, e), e up to 0.999
  worst = 0.0_dp; nfail = 0
  do i = 1, 100000
    call random_number(x(1:2))
    m = (x(1) - 0.5_dp) * 4.0_dp * PI
    e = 0.999_dp * x(2)
    call kepler_elliptic(m, e, ea, st)
    if (st /= ARES_OK) nfail = nfail + 1
    worst = max(worst, abs(ea - e*sin(ea) - m))
  end do
  call tk_check_le('Kepler elliptic residual (1e5 cases, e<=0.999)', worst, 1.0e-13_dp, 'rad')
  call tk_check_le('Kepler elliptic non-convergence count', real(nfail, dp), 0.0_dp)

  ! --- Kepler hyperbolic: relative residual
  worst = 0.0_dp; nfail = 0
  do i = 1, 100000
    call random_number(x(1:2))
    m = (x(1) - 0.5_dp) * 200.0_dp
    e = 1.0001_dp + 30.0_dp * x(2)
    call kepler_hyperbolic(m, e, h, st)
    if (st /= ARES_OK) nfail = nfail + 1
    worst = max(worst, abs(e*sinh(h) - h - m) / max(1.0_dp, abs(m)))
  end do
  call tk_check_le('Kepler hyperbolic relative residual (1e5 cases)', worst, 1.0e-13_dp)
  call tk_check_le('Kepler hyperbolic non-convergence count', real(nfail, dp), 0.0_dp)

  ! --- Elements -> state -> elements round trip (elliptic and hyperbolic, inclined)
  mu = GM_EARTH
  worst_e = 0.0_dp; worst_h = 0.0_dp; nfail = 0
  do i = 1, 20000
    call random_number(x)
    el%e = 0.001_dp + 2.5_dp*x(1)
    if (abs(el%e - 1.0_dp) < 1.0e-3_dp) el%e = 1.2_dp
    el%p = 7000.0_dp + 40000.0_dp*x(2)
    el%inc = 0.01_dp + (PI - 0.02_dp)*x(3)
    el%raan = TWO_PI*x(4)
    el%argp = TWO_PI*x(5)
    el%nu = TWO_PI*x(6)
    if (el%e > 1.0_dp) el%nu = (x(6) - 0.5_dp) * 1.8_dp * acos(-1.0_dp/el%e)
    call coe_to_rv(el, mu, r, v, st)
    if (st /= ARES_OK) then
      nfail = nfail + 1; cycle
    end if
    call rv_to_coe(r, v, mu, el2, st)
    if (st /= ARES_OK) then
      nfail = nfail + 1; cycle
    end if
    call coe_to_rv(el2, mu, r2, v2, st)
    worst_e = max(worst_e, abs(el2%e - el%e) + abs(el2%p - el%p)/el%p + abs(el2%inc - el%inc))
    nu_err = abs(modulo(el2%nu - el%nu + PI, TWO_PI) - PI)
    worst_e = max(worst_e, nu_err)
    worst_h = max(worst_h, norm2(r2 - r)/norm2(r) + norm2(v2 - v)/norm2(v))
  end do
  call tk_check_le('COE round-trip element error (2e4 random orbits)', worst_e, 1.0e-9_dp)
  call tk_check_le('COE round-trip state error', worst_h, 1.0e-11_dp, 'relative', &
       'hyperbolic cases near the asymptote amplify true-anomaly rounding by e*sin(nu)/(1+e*cos(nu))')
  call tk_check_le('COE round-trip failures', real(nfail, dp), 0.0_dp)

  ! --- Universal propagation: elliptic vs. Kepler-equation analytic solution
  worst = 0.0_dp; nfail = 0
  do i = 1, 5000
    call random_number(x)
    el%e = 0.95_dp*x(1)
    el%p = 7000.0_dp + 40000.0_dp*x(2)
    el%inc = PI*x(3); el%raan = TWO_PI*x(4); el%argp = TWO_PI*x(5); el%nu = TWO_PI*x(6)
    a = el%p/(1.0_dp - el%e**2)
    per = TWO_PI*sqrt(a**3/mu)
    call coe_to_rv(el, mu, r, v, st)
    call random_number(m)
    call propagate_universal(r, v, (m - 0.3_dp)*7.3_dp*per, mu, r2, v2, st)
    if (st /= ARES_OK) then
      nfail = nfail + 1; cycle
    end if
    call analytic_elliptic(el, mu, (m - 0.3_dp)*7.3_dp*per, r3, v3)
    worst = max(worst, norm2(r2 - r3)/norm2(r3) + norm2(v2 - v3)/norm2(v3))
  end do
  call tk_check_le('universal vs Kepler-equation propagation (5000 elliptic, up to 5 revs)', &
       worst, 1.0e-9_dp, 'relative')
  call tk_check_le('universal propagation failures (elliptic)', real(nfail, dp), 0.0_dp)

  ! --- Universal propagation: hyperbolic vs analytic via hyperbolic anomaly
  worst = 0.0_dp; nfail = 0
  do i = 1, 5000
    call random_number(x)
    el%e = 1.01_dp + 4.0_dp*x(1)
    el%p = 7000.0_dp + 40000.0_dp*x(2)
    el%inc = PI*x(3); el%raan = TWO_PI*x(4); el%argp = TWO_PI*x(5)
    el%nu = (x(6) - 0.5_dp)*acos(-1.0_dp/el%e)
    call coe_to_rv(el, mu, r, v, st)
    call random_number(m)
    call propagate_universal(r, v, (m - 0.5_dp)*2.0_dp*86400.0_dp, mu, r2, v2, st)
    if (st /= ARES_OK) then
      nfail = nfail + 1; cycle
    end if
    call analytic_hyperbolic(el, mu, (m - 0.5_dp)*2.0_dp*86400.0_dp, r3, v3)
    worst = max(worst, norm2(r2 - r3)/norm2(r3) + norm2(v2 - v3)/norm2(v3))
  end do
  call tk_check_le('universal vs hyperbolic-anomaly propagation (5000 cases, +/-1 day)', &
       worst, 1.0e-9_dp, 'relative')
  call tk_check_le('universal propagation failures (hyperbolic)', real(nfail, dp), 0.0_dp)

  ! --- Invariants: energy & angular momentum after forward/backward propagation
  el%e = 0.7_dp; el%p = 12000.0_dp; el%inc = 0.5_dp; el%raan = 1.0_dp; el%argp = 2.0_dp; el%nu = 0.3_dp
  call coe_to_rv(el, mu, r, v, st)
  call propagate_universal(r, v, 123456.789_dp, mu, r2, v2, st)
  eps0 = specific_energy(r, v, mu); eps1 = specific_energy(r2, v2, mu)
  hv0 = [r(2)*v(3)-r(3)*v(2), r(3)*v(1)-r(1)*v(3), r(1)*v(2)-r(2)*v(1)]
  hv1 = [r2(2)*v2(3)-r2(3)*v2(2), r2(3)*v2(1)-r2(1)*v2(3), r2(1)*v2(2)-r2(2)*v2(1)]
  call tk_check_le('energy conservation (e=0.7)', abs(eps1 - eps0)/abs(eps0), 1.0e-12_dp, 'relative')
  call tk_check_le('angular momentum conservation', norm2(hv1 - hv0)/norm2(hv0), 1.0e-12_dp, 'relative')
  call propagate_universal(r2, v2, -123456.789_dp, mu, r3, v3, st)
  call tk_check_le('forward/backward closure', norm2(r3 - r), 1.0e-6_dp, 'km')

  ! --- Secondary regression (UNVERIFIED RECALL, not counted as independent validation):
  !     Curtis, Orbital Mechanics for Engineering Students, universal-variable example
  !     (r0 = 7000 i - 12124 j km, v0 = 2.6679 i + 4.6210 j km/s, dt = 60 min, mu = 398600).
  !     Recalled answer: r = -3297.8 i + 7413.4 j km, v = -8.2977 i - 0.96309 j km/s. The source
  !     text could not be checked (docs/research/REFERENCE_VALIDATION.md). The recalled v_y violates
  !     angular-momentum conservation by 2.2 km^2/s (3.4e-5 relative) while the ARES value conserves
  !     h to 1e-15, so a velocity mismatch is reported as WARNING, not FAIL.
  call propagate_universal([7000.0_dp, -12124.0_dp, 0.0_dp], [2.6679_dp, 4.6210_dp, 0.0_dp], &
       3600.0_dp, 398600.0_dp, r2, v2, st)
  wr = norm2(r2 - [-3297.8_dp, 7413.4_dp, 0.0_dp])
  wv = norm2(v2 - [-8.2977_dp, -0.96309_dp, 0.0_dp])
  call tk_check_le('Curtis universal-variable example: position', wr, 0.1_dp, 'km', &
       'tolerance = rounding of printed 5 s.f. answer')
  call tk_check_band('Curtis universal-variable example: velocity', wv, 1.0e-4_dp, 2.0e-3_dp, 'km/s', &
       'recalled textbook value; see comment block')

  call tk_end()

contains

  subroutine analytic_elliptic(el0, mu, dt, r, v)
    type(coe_t), intent(in) :: el0
    real(dp), intent(in) :: mu, dt
    real(dp), intent(out) :: r(3), v(3)
    type(coe_t) :: e1
    real(dp) :: a, n, e0a, m0, m1, e1a
    integer :: st
    e1 = el0
    a = el0%p/(1.0_dp - el0%e**2)
    n = sqrt(mu/a**3)
    e0a = 2.0_dp*atan(sqrt((1.0_dp - el0%e)/(1.0_dp + el0%e))*tan(el0%nu/2.0_dp))
    m0 = e0a - el0%e*sin(e0a)
    m1 = m0 + n*dt
    call kepler_elliptic(m1, el0%e, e1a, st)
    e1%nu = 2.0_dp*atan(sqrt((1.0_dp + el0%e)/(1.0_dp - el0%e))*tan(e1a/2.0_dp))
    call coe_to_rv(e1, mu, r, v, st)
  end subroutine analytic_elliptic

  subroutine analytic_hyperbolic(el0, mu, dt, r, v)
    type(coe_t), intent(in) :: el0
    real(dp), intent(in) :: mu, dt
    real(dp), intent(out) :: r(3), v(3)
    type(coe_t) :: e1
    real(dp) :: a, n, h0, m0, m1, h1
    integer :: st
    e1 = el0
    a = el0%p/(el0%e**2 - 1.0_dp)
    n = sqrt(mu/a**3)
    h0 = 2.0_dp*atanh(sqrt((el0%e - 1.0_dp)/(el0%e + 1.0_dp))*tan(el0%nu/2.0_dp))
    m0 = el0%e*sinh(h0) - h0
    m1 = m0 + n*dt
    call kepler_hyperbolic(m1, el0%e, h1, st)
    e1%nu = 2.0_dp*atan(sqrt((el0%e + 1.0_dp)/(el0%e - 1.0_dp))*tanh(h1/2.0_dp))
    call coe_to_rv(e1, mu, r, v, st)
  end subroutine analytic_hyperbolic
end program test_kepler
