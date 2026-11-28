!> Scientific validation: native SPK reader (JPL DE440s) against independent references.
!>  1. DAF/SPK structure equals NAIF's published summary for de440s.bsp (aa_summaries.txt).
!>  2. Heliocentric states vs JPL Horizons (DE441) at table nodes, 2020-2045 (no interpolation).
!>     JPL: DE440 and DE441 share the same data; DE441 is less accurate for the current century.
!>     No numeric DE440/DE441 bound is published, so the 1 km threshold is an engineering choice.
!>  3. Internal consistency: Chebyshev velocity vs finite difference; continuity across records.
!>  4. Transfer results with SPK vs the Horizons-table model at the NASA handbook 2026 point.
!> If the kernel is absent (clean clone, run tools/fetch_kernels.py), checks are SKIPPED.
program val_spk
  use ares_kinds, only: dp
  use ares_status
  use ares_spk, only: spk_kernel_t, et_from_jd
  use ares_ephem_table, only: ephem_table_t
  use ares_ephemeris
  use ares_transfer
  use ares_time, only: jd_from_calendar, jd_utc_to_tdb
  use ares_testkit
  implicit none
  type(spk_kernel_t) :: k
  type(ephem_table_t) :: tab
  integer :: st, i, n, used, ctr, ids(14), j, nb
  real(dp) :: r(3), v(3), rp(3), vp(3), rm(3), vm(3), wr, wv, h, et, worst
  logical :: ap, ok
  character(len=16) :: sid
  integer, parameter :: EXPECT(14) = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 301, 399, 199, 299]
  integer, parameter :: CENTERS(14) = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 3, 1, 2]
  type(transfer_config_t) :: cfg
  type(transfer_t) :: t1, t2
  real(dp) :: jd1, jd2

  call tk_begin('val_spk')
  call k%open(tk_data_dir() // '/ephemeris/kernels/de440s.bsp', st)
  if (st /= ARES_OK) then
    call tk_record('DE440s kernel', S_SKIP, note='kernel not present: run python -I tools/fetch_kernels.py')
    call tk_end(); stop
  end if

  ! ---- 1. structure
  call tk_check_le('segment count = 14 (NAIF aa_summaries)', abs(real(k%nseg - 14, dp)), 0.0_dp)
  ok = .true.
  do i = 1, min(14, k%nseg)
    ids(i) = k%seg(i)%target
    if (k%seg(i)%target /= EXPECT(i) .or. k%seg(i)%center /= CENTERS(i) .or. k%seg(i)%dtype /= 2 &
        .or. k%seg(i)%frame /= 1) ok = .false.
  end do
  call tk_check_true('segment targets/centers/type 2/frame J2000 match NAIF summary', ok)
  call tk_check_le('coverage starts 1849-12-26 (ET)', abs(k%seg(1)%et0 - et_from_jd(jd_from_calendar(1849, 12, 26))), &
       1.0_dp, 's')
  call tk_check_le('coverage ends 2150-01-22 (ET)', abs(k%seg(1)%et1 - et_from_jd(jd_from_calendar(2150, 1, 22))), &
       1.0_dp, 's')

  ! ---- regression: libgfortran defect (unformatted read poisons later internal reads, ADR D-011)
  block
    real(dp) :: row(3)
    character(len=40) :: line
    line = '2458849.5,-2.358e+07,1.45e+08'
    read(line, *) row
    call tk_check_le('internal list-directed read intact after SPK open (gfortran defect guard)', &
         abs(row(1) - 2458849.5_dp) + abs(row(2) + 2.358e7_dp)/1.0e7_dp, 0.0_dp, '', &
         'fails if binary reads go through libgfortran unformatted I/O on MinGW gfortran 16.2')
  end block

  ! ---- 2. vs Horizons DE441 at table nodes
  do nb = 1, 3
    select case (nb)
    case (1); sid = '399'
    case (2); sid = '499'
    case (3); sid = '3'
    end select
    call tab%load(tk_data_dir() // '/ephemeris/processed/horizons_' // trim(sid) // '_daily.csv', 0, st)
    if (st /= ARES_OK) then
      call tk_record('SPK vs Horizons ' // trim(sid), S_SKIP, note='table missing'); cycle
    end if
    read(sid, *) j
    wr = 0.0_dp; wv = 0.0_dp; n = 0
    do i = 1, tab%n, 7
      call ephem_state(j, tab%jd(i), EPHEM_SPK, FRAME_ECLIPJ2000, r, v, used, st, ap)
      if (st /= ARES_OK) cycle
      n = n + 1
      wr = max(wr, norm2(r - tab%st(1:3, i)))
      wv = max(wv, norm2(v - tab%st(4:6, i)))
    end do
    call tk_check_le('SPK DE440 vs Horizons DE441, NAIF ' // trim(sid) // ', max |dr| (' // itoa(n) // ' epochs)', &
         wr, 1.0_dp, 'km', 'engineering threshold; no published DE440/DE441 bound')
    call tk_check_le('SPK DE440 vs Horizons DE441, NAIF ' // trim(sid) // ', max |dv|', wv, 1.0e-6_dp, 'km/s')
  end do
  call ephem_state(399, 2461000.5_dp, EPHEM_SPK, FRAME_ECLIPJ2000, r, v, used, st, ap)
  call tk_check_true('Earth (399) from SPK is the body, not the EMB (approximated flag false)', st == ARES_OK .and. .not. ap)
  call ephem_state(599, 2461000.5_dp, EPHEM_SPK, FRAME_ECLIPJ2000, r, v, used, st, ap)
  call tk_check_true('Jupiter (599) is flagged as barycenter substitution', st == ARES_OK .and. ap)

  ! ---- 3. internal consistency
  ! Differenced in ET seconds directly: a binary64 JD near 2.46e6 resolves only ~40 us, which made a
  ! JD-based central difference meaningless at the 1e-8 km/s level (first version of this check).
  worst = 0.0_dp
  h = 30.0_dp
  do i = 0, 200
    et = et_from_jd(2458849.5_dp + 45.7_dp*i)
    call k%state_rel(4, et, ctr, r, v, st)
    call k%state_rel(4, et + h, ctr, rp, vp, st)
    call k%state_rel(4, et - h, ctr, rm, vm, st)
    worst = max(worst, norm2((rp - rm)/(2.0_dp*h) - v))
  end do
  call tk_check_le('Chebyshev velocity vs central difference in ET (Mars barycenter, 201 epochs)', worst, &
       1.0e-8_dp, 'km/s')
  worst = 0.0_dp
  do j = 1, k%nseg
    if (k%seg(j)%target /= 399 .and. k%seg(j)%target /= 3) cycle
    do i = 1, 400
      et = k%seg(j)%init + i*k%seg(j)%intlen          ! record boundary
      call k%state_rel(k%seg(j)%target, et - 1.0e-3_dp, ctr, rm, vm, st)
      call k%state_rel(k%seg(j)%target, et + 1.0e-3_dp, ctr, rp, vp, st)
      worst = max(worst, norm2(rp - rm - (vp + vm)*1.0e-3_dp))
    end do
  end do
  call tk_check_le('position continuity across Chebyshev records (Earth, EMB; 800 boundaries)', worst, 1.0e-3_dp, &
       'km', 'jumps of a few metres would indicate a record-indexing error')
  call ephem_state(499, jd_from_calendar(2200, 1, 1), EPHEM_SPK, FRAME_ECLIPJ2000, r, v, used, st)
  call tk_check_true('epoch outside kernel coverage -> ARES_ERR_DOMAIN', st == ARES_ERR_DOMAIN)

  ! ---- 4. transfer with SPK vs table at the handbook 2026 Type II dates
  call jd_utc_to_tdb(jd_from_calendar(2026, 10, 31), jd1, st)
  call jd_utc_to_tdb(jd_from_calendar(2027, 8, 19), jd2, st)
  cfg%ephem_model = EPHEM_SPK;   call compute_transfer(cfg, jd1, jd2, t1)
  cfg%ephem_model = EPHEM_TABLE; call compute_transfer(cfg, jd1, jd2, t2)
  call tk_check_le('2026 Type II C3: SPK vs Horizons-table model', abs(t1%c3 - t2%c3), 1.0e-3_dp, 'km^2/s^2')
  call tk_check_band('2026 Type II C3 (SPK) vs handbook 9.144', abs(t1%c3 - 9.144_dp), 0.05_dp, 0.2_dp, 'km^2/s^2')
  call tk_record('2026 Type II with SPK: model reported', S_PASS, 0.0_dp, 0.0_dp, '', ephem_model_name(t1%ephem_used_dep))

  ! ---- 5. other bodies: SPK vs Horizons (20-day files) for Mercury, Venus, Jupiter barycenters
  do nb = 1, 3
    select case (nb)
    case (1); sid = '1'
    case (2); sid = '2'
    case (3); sid = '5'
    end select
    call tab%load(tk_data_dir() // '/ephemeris/validation/horizons_' // trim(sid) // '_20d.csv', 0, st)
    if (st /= ARES_OK) then
      call tk_record('SPK vs Horizons barycenter ' // trim(sid), S_SKIP, note='file missing'); cycle
    end if
    read(sid, *) j
    wr = 0.0_dp
    do i = 1, tab%n
      call ephem_state(j, tab%jd(i), EPHEM_SPK, FRAME_ECLIPJ2000, r, v, used, st)
      if (st == ARES_OK) wr = max(wr, norm2(r - tab%st(1:3, i)))
    end do
    call tk_check_le('SPK DE440 vs Horizons DE441, barycenter ' // trim(sid) // ', max |dr|', wr, 1.0_dp, 'km', &
         'engineering threshold')
  end do

  ! ---- 6. non-Mars transfer, weak reference: New Horizons Earth -> Jupiter.
  !      JHU/APL launch press kit (FINAL-PLUTO_MO.pdf): "C3, of between 157.7 and 163.9 km2/sec2" depending on
  !      launch day and time. Launch 2006-01-19, Jupiter closest approach 2007-02-28 (dates only; the time of
  !      day, the flyby aim point and Jupiter-barycenter substitution are not modelled).
  call transfer_set_bodies(cfg, 399, 599, st)
  cfg%ephem_model = EPHEM_SPK
  call jd_utc_to_tdb(jd_from_calendar(2006, 1, 19), jd1, st)
  call jd_utc_to_tdb(jd_from_calendar(2007, 2, 28), jd2, st)
  call compute_transfer(cfg, jd1, jd2, t1)
  call tk_check_band('New Horizons Earth->Jupiter C3 outside published 157.7-163.9 range by', &
       max(0.0_dp, 157.7_dp - t1%c3, t1%c3 - 163.9_dp), 0.0_dp, 3.0_dp, 'km^2/s^2', &
       'ARES C3 = ' // ftoa(t1%c3) // '; weak reference (see comment)')

  call tk_end()

contains
  function ftoa(x) result(s)
    real(dp), intent(in) :: x
    character(len=:), allocatable :: s
    character(len=24) :: bb
    write(bb, '(f10.3)') x
    s = trim(adjustl(bb))
  end function ftoa

  function itoa(i) result(s)
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    character(len=16) :: b
    write(b, '(i0)') i
    s = trim(b)
  end function itoa
end program val_spk
