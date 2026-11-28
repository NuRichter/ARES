!> Scenario battery: reproducible randomized Lambert problems (seeded).
!> Categories: heliocentric short/long way, near-180 deg, hyperbolic (solar-escape) arcs,
!> multi-revolution (M = 1..3, both branches), retrograde, LEO-scale geocentric, and an
!> extreme-hyperbolic stress category (chord speeds up to 5000 km/s).
!> Tolerance: 1e-8 relative closure for every category. History: the extreme category first
!> failed (closure up to 0.41) because the universal-variable check propagator lost accuracy at
!> |z| = |alpha chi^2| >> 1; endpoint energy/angular-momentum consistency and an independent DOP853
!> integration showed the Lambert solutions were correct. Fixed by recursive arc splitting in
!> propagate_universal (2026-11-28); worst closure is now ~2e-10.
!> Each scenario is verified by universal-variable propagation closure.
!> Writes per-category counts; a FAIL is any feasible case with closure error > 1e-8 relative
!> or any solver failure on a case the feasibility check (lambert_max_revs) says is solvable.
program scn_lambert_battery
  use ares_kinds, only: dp
  use ares_constants, only: PI, TWO_PI, GM_SUN, GM_EARTH, AU_KM
  use ares_status
  use ares_lambert
  use ares_kepler, only: propagate_universal
  use ares_testkit
  implicit none
  integer, parameter :: NCAT = 8
  character(len=40), parameter :: CATS(NCAT) = [character(len=40) :: &
    'heliocentric M=0 prograde', 'heliocentric M=0 retrograde', 'near-180 deg transfer', &
    'hyperbolic arcs (40-150 km/s chord)', 'multi-rev M=1..3 right branch', 'multi-rev M=1..3 left branch', &
    'geocentric LEO-GEO M=0', 'extreme hyperbolic (stress)']
  real(dp), parameter :: TOL(NCAT) = 1.0e-8_dp
  integer, parameter :: NPER = 300
  integer :: c, i, st, m, mmax, nsolve, nfeas, nfailclose, nfailsolve, ntot
  real(dp) :: mu, r1(3), r2(3), tof, v1(3), v2(3), r(3), v(3), x(8), worst, err, ang, rr1, rr2
  logical :: pro, low

  call tk_begin('scn_lambert_battery')
  call tk_rand_seed(5000)
  ntot = 0
  do c = 1, NCAT
    worst = 0.0_dp; nsolve = 0; nfeas = 0; nfailclose = 0; nfailsolve = 0
    do i = 1, NPER
      call random_number(x)
      pro = .true.; low = .true.; m = 0
      mu = GM_SUN
      rr1 = AU_KM*(0.4_dp + 5.0_dp*x(1)); rr2 = AU_KM*(0.4_dp + 5.0_dp*x(2))
      ang = 0.05_dp + (TWO_PI - 0.1_dp)*x(3)
      tof = (20.0_dp + 1500.0_dp*x(4))*86400.0_dp
      select case (c)
      case (2)
        pro = .false.
      case (3)
        ang = PI + (x(3) - 0.5_dp)*2.0e-3_dp       ! within +/-0.06 deg of 180
      case (4)
        ! tof from chord / characteristic speed in 40..150 km/s (above solar escape at ~1 AU)
        tof = sqrt(rr1**2 + rr2**2 - 2.0_dp*rr1*rr2*cos(ang)) / (40.0_dp + 110.0_dp*x(4))
      case (8)
        tof = (0.5_dp + 5.0_dp*x(4))*86400.0_dp     ! chord speeds up to ~5000 km/s
      case (5, 6)
        m = 1 + int(3.0_dp*x(5))
        tof = (2.0_dp + 12.0_dp*x(4))*365.25_dp*86400.0_dp
        low = (c == 5)
      case (7)
        mu = GM_EARTH
        rr1 = 6578.0_dp + 1000.0_dp*x(1); rr2 = 6578.0_dp + 40000.0_dp*x(2)
        tof = (600.0_dp + 40000.0_dp*x(4))
      end select
      r1 = rr1*[1.0_dp, 0.0_dp, 0.0_dp]
      r2 = rr2*[cos(ang), sin(ang)*cos(0.3_dp*(x(6) - 0.5_dp)), sin(ang)*sin(0.3_dp*(x(6) - 0.5_dp))]
      if (c == 3) then
        r2 = rr2*[cos(ang), sin(ang), 1.0e-3_dp*(x(6) - 0.5_dp)]   ! keep plane defined
      end if
      ntot = ntot + 1
      mmax = lambert_max_revs(mu, r1, r2, tof, pro)
      if (m > mmax) cycle                         ! infeasible by construction: not counted
      nfeas = nfeas + 1
      call lambert_izzo(mu, r1, r2, tof, m, pro, low, v1, v2, st)
      if (st /= ARES_OK) then
        nfailsolve = nfailsolve + 1
        cycle
      end if
      nsolve = nsolve + 1
      call propagate_universal(r1, v1, tof, mu, r, v, st)
      err = norm2(r - r2)/norm2(r2) + norm2(v - v2)/norm2(v2)
      if (st /= ARES_OK .or. .not. (err <= TOL(c))) nfailclose = nfailclose + 1
      if (st == ARES_OK) worst = max(worst, err)
    end do
    call tk_check_le(trim(CATS(c)) // ': worst closure (' // itoa(nsolve) // '/' // itoa(nfeas) // &
         ' solved)', worst, TOL(c), 'relative')
    call tk_check_le(trim(CATS(c)) // ': solver failures on feasible cases', real(nfailsolve, dp), &
         0.0_dp, 'cases')
    call tk_check_le(trim(CATS(c)) // ': closure failures', real(nfailclose, dp), 0.0_dp, 'cases')
  end do
  call tk_record('scenarios generated', S_PASS, real(ntot, dp), real(NCAT*NPER, dp), 'cases', &
       'seed 5000; reproducible')
  call tk_end()

contains
  function itoa(i) result(s)
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    character(len=16) :: b
    write(b, '(i0)') i
    s = trim(b)
  end function itoa
end program scn_lambert_battery
