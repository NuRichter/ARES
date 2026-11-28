!> Unit tests: Izzo Lambert solver.
!> Verification strategy: every Lambert solution (r1, v1) is propagated over tof with the
!> independent universal-variable propagator; it must arrive at r2 with velocity v2.
program test_lambert
  use ares_kinds, only: dp
  use ares_constants, only: PI, GM_SUN, AU_KM
  use ares_status
  use ares_lambert
  use ares_kepler, only: propagate_universal
  use ares_testkit
  implicit none
  real(dp) :: v1(3), v2(3), r(3), v(3), mu, tof, r1(3), r2(3), err
  integer :: st, it, mmax

  call tk_begin('test_lambert')

  ! --- Textbook: Curtis, Orbital Mechanics for Engineering Students, Lambert example
  !     r1 = (5000, 10000, 2100) km, r2 = (-14600, 2500, 7000) km, dt = 1 h, mu = 398600, prograde.
  !     Printed answer: v1 = (-5.9925, 1.9254, 3.2456) km/s, v2 = (-3.3125, -4.1966, -0.38529) km/s.
  mu = 398600.0_dp
  r1 = [5000.0_dp, 10000.0_dp, 2100.0_dp]
  r2 = [-14600.0_dp, 2500.0_dp, 7000.0_dp]
  call lambert_izzo(mu, r1, r2, 3600.0_dp, 0, .true., .true., v1, v2, st, it)
  call tk_check_true('Curtis Lambert example: solver status OK', st == ARES_OK)
  call tk_check_le('Curtis Lambert example: v1', norm2(v1 - [-5.9925_dp, 1.9254_dp, 3.2456_dp]), &
       1.0e-4_dp, 'km/s', 'tolerance = rounding of printed 5 s.f. answer')
  call tk_check_le('Curtis Lambert example: v2', norm2(v2 - [-3.3125_dp, -4.1966_dp, -0.38529_dp]), &
       1.0e-4_dp, 'km/s')
  call tk_check_le('Curtis Lambert example: Householder iterations', real(it, dp), 6.0_dp, 'iter')
  call propagate_universal(r1, v1, 3600.0_dp, mu, r, v, st)
  call tk_check_le('Curtis Lambert example: propagation closure', norm2(r - r2), 1.0e-6_dp, 'km')

  ! --- Retrograde variant of the same geometry must also close
  call lambert_izzo(mu, r1, r2, 3600.0_dp, 0, .false., .true., v1, v2, st)
  call propagate_universal(r1, v1, 3600.0_dp, mu, r, v, st)
  call tk_check_le('retrograde solution closure', norm2(r - r2) + norm2(v - v2)*1.0e3_dp, 1.0e-6_dp, &
       'km (+ km/s*1e3)')

  ! --- Heliocentric, multi-revolution: both branches must close; mmax respected
  mu = GM_SUN
  r1 = AU_KM*[1.0_dp, 0.0_dp, 0.0_dp]
  r2 = AU_KM*[-0.3_dp, 1.4_dp, 0.05_dp]
  tof = 3.5_dp*365.25_dp*86400.0_dp
  mmax = lambert_max_revs(mu, r1, r2, tof, .true.)
  call tk_check_true('max revolutions >= 1 for 3.5-year transfer', mmax >= 1)
  call lambert_izzo(mu, r1, r2, tof, 1, .true., .true., v1, v2, st)
  call propagate_universal(r1, v1, tof, mu, r, v, st)
  err = norm2(r - r2)/norm2(r2)
  call tk_check_le('M=1 right branch closure', err, 1.0e-10_dp, 'relative')
  call lambert_izzo(mu, r1, r2, tof, 1, .true., .false., v1, v2, st)
  call propagate_universal(r1, v1, tof, mu, r, v, st)
  err = norm2(r - r2)/norm2(r2)
  call tk_check_le('M=1 left branch closure', err, 1.0e-10_dp, 'relative')
  call lambert_izzo(mu, r1, r2, tof, mmax + 1, .true., .true., v1, v2, st)
  call tk_check_true('M > Mmax reports ARES_ERR_NO_SOLUTION', st == ARES_ERR_NO_SOLUTION)

  ! --- Degenerate inputs
  call lambert_izzo(mu, r1, 2.0_dp*r1, tof, 0, .true., .true., v1, v2, st)
  call tk_check_true('collinear (0 deg) geometry -> ARES_ERR_SINGULAR', st == ARES_ERR_SINGULAR)
  call lambert_izzo(mu, r1, -1.5_dp*r1, tof, 0, .true., .true., v1, v2, st)
  call tk_check_true('180 deg geometry -> ARES_ERR_SINGULAR', st == ARES_ERR_SINGULAR)
  call lambert_izzo(mu, r1, r2, -1.0_dp, 0, .true., .true., v1, v2, st)
  call tk_check_true('negative tof -> ARES_ERR_INPUT', st == ARES_ERR_INPUT)

  call tk_end()
end program test_lambert
