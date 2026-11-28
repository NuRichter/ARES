!> Scientific validation: Earth-to-Mars ballistic transfers against independent published data.
!>
!> Reference A — NASA/TM-2010-216764 (Burke, Falck & McGuire, NASA Glenn, 2010), "Interplanetary
!>   Mission Design Handbook: Earth-to-Mars Mission Opportunities 2026 to 2045", NTRS 20100037210.
!>   Table 2 (2026 energy minima) and Table 1 (optimal C3 per opportunity). Values computed with
!>   NASA MIDAS on a 2-day grid, reported to 2 decimals (TM text, p. 11).
!> Reference B — ULA Atlas V Mars 2020 mission overview brochure (file dated 2020-07-17): "Orbit at
!>   Separation C3 14.49 km^2/s^2, Declination (J2000) 35.32 deg, Right Ascension 13.93 deg".
!>   The brochure does not state the launch date ("All Values Approximate"). It is compared at
!>   2020-07-17, the opening of the original launch period (July 17 - Aug 5) and the brochure
!>   date; this pairing is an ARES inference (documented), so B is a weak reference with wide bands.
!>   Arrival fixed at 2021-02-18 (landing day, independent of launch day).
!> Check C — internal consistency: Lambert arc integrated numerically (DOP853) must reach Mars.
program val_earth_mars
  use ares_kinds, only: dp
  use ares_constants
  use ares_status
  use ares_time, only: jd_from_calendar, jd_utc_to_tdb
  use ares_ephemeris
  use ares_transfer
  use ares_ode
  use ares_dynamics, only: twobody_t, helio_nbody_t
  use ares_testkit
  implicit none
  type(transfer_config_t) :: cfg
  type(transfer_t) :: tr, best
  real(dp) :: jd_dep, jd_arr, c0, dlo, dhi, y0(6), y1(6), rm(3), vm(3)
  integer :: st, neval, k, mu_used, ttype
  type(ode_options_t) :: opt
  type(ode_stats_t) :: stats
  type(twobody_t) :: tb
  type(helio_nbody_t) :: nb
  ! Table 1 of the handbook: year, optimal C3, transfer type
  integer, parameter :: NY = 9
  integer, parameter :: YEARS(NY) = [2026, 2028, 2031, 2033, 2035, 2037, 2039, 2041, 2043]
  real(dp), parameter :: C3REF(NY) = [9.144_dp, 8.928_dp, 8.237_dp, 7.781_dp, 10.19_dp, 14.84_dp, &
                                      12.17_dp, 9.818_dp, 8.969_dp]
  integer, parameter :: TYPEREF(NY) = [2, 2, 2, 2, 1, 2, 2, 2, 2]

  call tk_begin('val_earth_mars')
  cfg%ephem_model = EPHEM_TABLE
  cfg%dep_park_alt = 407.0_dp       ! handbook: 407 km circular parking orbit

  ! ---------- A1: model evaluated AT the handbook dates (isolates the physics from the optimizer)
  call at_dates('TM-2010-216764 2026 Type I min-C3 (11/14/26 -> 8/9/27)', 2026, 11, 14, 2027, 8, 9, &
                11.11_dp, 120.0_dp, 28.28_dp, 2.915_dp)
  call at_dates('TM-2010-216764 2026 Type II min-C3 (10/31/26 -> 8/19/27)', 2026, 10, 31, 2027, 8, 19, &
                9.144_dp, 130.7_dp, 23.16_dp, 2.729_dp)
  call at_dates('TM-2010-216764 2026 Type II min-vinf (11/6/26 -> 9/8/27)', 2026, 11, 6, 2027, 9, 8, &
                9.646_dp, 130.0_dp, 32.8_dp, 2.565_dp)

  ! ---------- A2: optimum location for 2026 (our optimizer vs handbook grid optimum)
  dlo = jd_from_calendar(2026, 9, 1); dhi = jd_from_calendar(2027, 1, 31)
  call optimize_transfer(cfg, OBJ_C3, dlo, dhi, 120.0_dp, 420.0_dp, best, neval, st, ttype=TT_TYPE2)
  call tk_check_true('2026 Type II optimizer converged', st == ARES_OK)
  call tk_check_band('2026 Type II optimum C3 vs handbook 9.144', abs(best%c3 - 9.144_dp), 0.1_dp, 0.3_dp, &
       'km^2/s^2', 'handbook optimum on 2-day grid, 2-decimal precision')
  call tk_check_band('2026 Type II optimum departure date vs 2026-10-31', &
       abs(best%jd_dep - jd_from_calendar(2026, 10, 31)), 3.0_dp, 6.0_dp, 'day')
  call report(best, '2026 Type II min-C3 (ARES optimum)')
  ! 2026 Type I. Mars crosses its orbital node within hours of the epoch where the in-plane
  ! transfer angle crosses 180 deg, so the usual Type I/II ridge is replaced by a broad low-C3
  ! "near-nodal" region (docs/adr/ADR-005). The handbook lists the SAME dates (11/14/26 -> 8/9/27)
  ! for both Type I min-C3 and min-v_inf, the signature of a minimum pinned to a region boundary,
  ! at transfer angle 176.84 deg. Hypothesis: MIDAS's Type I region ends near that angle.
  ! (a) unrestricted ARES optimum: analysis result (no reference).
  call optimize_transfer(cfg, OBJ_C3, dlo, dhi, 120.0_dp, 420.0_dp, best, neval, st, ttype=TT_TYPE1)
  call tk_record('2026 Type I unrestricted optimum (near-nodal region): C3', S_NV, best%c3, 0.0_dp, &
       'km^2/s^2', 'transfer angle ' // ftoa(best%transfer_angle_deg) // ' deg; below handbook 11.11')
  call report(best, '2026 Type I min-C3, unrestricted (near-nodal region)')
  ! (b) boundary hypothesis test: restrict to transfer angle <= 176.84 deg; both objectives must
  !     then reproduce the handbook dates and values.
  cfg%min_sin_angle = sin((180.0_dp - 176.84_dp)*DEG2RAD)
  call optimize_transfer(cfg, OBJ_C3, dlo, dhi, 120.0_dp, 420.0_dp, best, neval, st, ttype=TT_TYPE1)
  call tk_check_band('2026 Type I (angle<=176.84) min-C3 vs handbook 11.11', abs(best%c3 - 11.11_dp), &
       0.05_dp, 0.2_dp, 'km^2/s^2')
  call tk_check_band('2026 Type I (angle<=176.84) min-C3 departure vs 2026-11-14', &
       abs(best%jd_dep - jd_from_calendar(2026, 11, 14)), 1.0_dp, 3.0_dp, 'day')
  call tk_check_band('2026 Type I (angle<=176.84) min-C3 arrival vs 2027-08-09', &
       abs(best%jd_arr - jd_from_calendar(2027, 8, 9)), 1.0_dp, 3.0_dp, 'day')
  call report(best, '2026 Type I min-C3 (angle <= 176.84 deg)')
  call optimize_transfer(cfg, OBJ_VINF_ARR, dlo, dhi, 120.0_dp, 420.0_dp, best, neval, st, ttype=TT_TYPE1)
  call tk_check_band('2026 Type I (angle<=176.84) min-v_inf vs handbook 2.915', abs(best%vinf_arr_mag - 2.915_dp), &
       0.01_dp, 0.05_dp, 'km/s')
  call tk_check_band('2026 Type I (angle<=176.84) min-v_inf arrival vs 2027-08-09', &
       abs(best%jd_arr - jd_from_calendar(2027, 8, 9)), 1.0_dp, 3.0_dp, 'day')
  cfg%min_sin_angle = 1.0e-3_dp

  ! ---------- A3: optimal C3 for every opportunity in Table 1 within the Horizons table span
  c0 = jd_from_calendar(2026, 11, 5)
  do k = 1, NY
    dlo = c0 + 779.94_dp*nint((jd_from_calendar(YEARS(k), 11, 5) - c0)/779.94_dp) - 110.0_dp
    dhi = dlo + 220.0_dp
    ttype = merge(TT_TYPE1, TT_TYPE2, TYPEREF(k) == 1)
    call optimize_transfer(cfg, OBJ_C3, dlo, dhi, 100.0_dp, 460.0_dp, best, neval, st, &
                           grid_dep_step=2.0_dp, grid_tof_step=4.0_dp, ttype=ttype)
    if (st /= ARES_OK) then
      call tk_record(itoa(YEARS(k)) // ' optimal C3', S_FAIL, note='optimizer failed: ' // itoa(st))
      cycle
    end if
    call tk_check_band(itoa(YEARS(k)) // ' optimal C3 (Type ' // itoa(TYPEREF(k)) // ') vs handbook ' // &
         ftoa(C3REF(k)), abs(best%c3 - C3REF(k)), 0.1_dp, 0.3_dp, 'km^2/s^2')
    write(*, '(4x,a,f8.3,a,f8.3,a,f7.1,a)') 'ARES C3=', best%c3, '  ref=', C3REF(k), '  TOF=', best%tof_days, ' d'
  end do

  ! ---------- B: Mars 2020 (weak reference; see header)
  call jd_utc_to_tdb(jd_from_calendar(2020, 7, 17, 12, 0, 0.0_dp), jd_dep, st)
  call jd_utc_to_tdb(jd_from_calendar(2021, 2, 18, 20, 44, 0.0_dp), jd_arr, st)
  call compute_transfer(cfg, jd_dep, jd_arr, tr)
  call tk_check_band('Mars 2020 (dep 2020-07-17) C3 vs ULA brochure 14.49', abs(tr%c3 - 14.49_dp), 0.5_dp, &
       2.0_dp, 'km^2/s^2', 'launch time of day, injection aim-point bias and B-plane target not modelled')
  call tk_check_band('Mars 2020 (dep 2020-07-17) DLA vs 35.32 deg', abs(tr%dla_deg - 35.32_dp), 1.5_dp, &
       5.0_dp, 'deg')
  call tk_check_band('Mars 2020 (dep 2020-07-17) RLA vs 13.93 deg', abs(tr%rla_deg - 13.93_dp), 1.5_dp, &
       5.0_dp, 'deg')
  call report(tr, 'Mars 2020 (2020-07-17 -> 2021-02-18)')
  call jd_utc_to_tdb(jd_from_calendar(2020, 7, 30, 12, 50, 0.0_dp), jd_dep, st)
  call compute_transfer(cfg, jd_dep, jd_arr, tr)
  call tk_record('Mars 2020 actual launch day (2020-07-30) C3', S_NV, tr%c3, 0.0_dp, 'km^2/s^2', &
       'no published reference value located for this date; informational')
  call report(tr, 'Mars 2020 (2020-07-30 -> 2021-02-18)')

  ! ---------- C: numerical consistency of the 2026 Type II optimum
  dlo = jd_from_calendar(2026, 9, 1); dhi = jd_from_calendar(2027, 1, 31)
  call optimize_transfer(cfg, OBJ_C3, dlo, dhi, 120.0_dp, 420.0_dp, best, neval, st, ttype=TT_TYPE2)
  tb%mu = GM_SUN
  y0 = [best%r1, best%v1]
  opt = ode_options_t(method=ODE_DOP853, rtol=1.0e-13_dp, atol=1.0e-6_dp)
  call ode_integrate(tb, 0.0_dp, y0, best%tof_days*SEC_PER_DAY, opt, y1, stats, st)
  call ephem_state(499, best%jd_arr, EPHEM_TABLE, FRAME_ECLIPJ2000, rm, vm, mu_used, st)
  call tk_check_le('2026 Lambert arc integrated (DOP853, Sun only) reaches Mars', norm2(y1(1:3) - rm), &
       1.0_dp, 'km', 'two independent methods: Izzo Lambert vs numerical integration')
  ! Third-body perturbations (Venus, Jupiter, Saturn; approx ephemeris) on the same initial state
  nb%mu_sun = GM_SUN; nb%jd0_tdb = best%jd_dep; nb%nper = 3
  nb%ids(1:3) = [2, 5, 6]; nb%gms(1:3) = [GM_VENUS, GM_JUPITER_SYS, GM_SATURN_SYS]
  nb%ephem_model = EPHEM_APPROX
  opt = ode_options_t(method=ODE_DOP853, rtol=1.0e-12_dp, atol=1.0e-6_dp)
  call ode_integrate(nb, 0.0_dp, y0, best%tof_days*SEC_PER_DAY, opt, y1, stats, st)
  call tk_record('2026 arc: Mars miss distance from Venus+Jupiter+Saturn perturbations', S_NV, &
       norm2(y1(1:3) - rm), 0.0_dp, 'km', 'analysis result: motivates trajectory-correction maneuvers')

  call tk_end()

contains

  subroutine at_dates(label, y1_, m1, d1, y2, m2, d2, c3ref, raref, decref, vinfref)
    character(len=*), intent(in) :: label
    integer, intent(in) :: y1_, m1, d1, y2, m2, d2
    real(dp), intent(in) :: c3ref, raref, decref, vinfref
    real(dp) :: jd1, jd2, dra
    integer :: s
    call jd_utc_to_tdb(jd_from_calendar(y1_, m1, d1), jd1, s)
    call jd_utc_to_tdb(jd_from_calendar(y2, m2, d2), jd2, s)
    call compute_transfer(cfg, jd1, jd2, tr)
    call tk_check_band(label // ': C3', abs(tr%c3 - c3ref), 0.05_dp, 0.2_dp, 'km^2/s^2', &
         'ref ' // ftoa(c3ref))
    call tk_check_band(label // ': arrival v_inf', abs(tr%vinf_arr_mag - vinfref), 0.01_dp, 0.05_dp, 'km/s', &
         'ref ' // ftoa(vinfref))
    dra = abs(modulo(tr%rla_deg - raref + 180.0_dp, 360.0_dp) - 180.0_dp)
    call tk_check_band(label // ': RLA', dra, 0.5_dp, 2.0_dp, 'deg', 'ref ' // ftoa(raref))
    call tk_check_band(label // ': DLA', abs(tr%dla_deg - decref), 0.5_dp, 2.0_dp, 'deg', 'ref ' // ftoa(decref))
    call report(tr, label)
  end subroutine at_dates

  subroutine report(t, label)
    type(transfer_t), intent(in) :: t
    character(len=*), intent(in) :: label
    write(*, '(4x,a)') label
    write(*, '(6x,a,f14.4,a,f14.4,a,f8.2)') 'JD dep=', t%jd_dep, ' JD arr=', t%jd_arr, ' TOF[d]=', t%tof_days
    write(*, '(6x,a,f9.4,a,f8.4,a,f8.2,a,f8.2,a,f8.2)') 'C3=', t%c3, ' vinf_arr=', t%vinf_arr_mag, &
         ' DLA=', t%dla_deg, ' RLA=', t%rla_deg, ' angle=', t%transfer_angle_deg
    write(*, '(6x,a,f8.4,a,f8.4,a,f8.4)') 'dv_dep=', t%dv_dep, ' dv_arr=', t%dv_arr, ' dv_tot=', t%dv_total
  end subroutine report

  function itoa(i) result(s)
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    character(len=16) :: b
    write(b, '(i0)') i
    s = trim(b)
  end function itoa

  function ftoa(x) result(s)
    real(dp), intent(in) :: x
    character(len=:), allocatable :: s
    character(len=24) :: b
    write(b, '(g0.6)') x
    s = trim(b)
  end function ftoa
end program val_earth_mars
