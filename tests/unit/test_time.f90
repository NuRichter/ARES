!> Unit tests: calendar <-> Julian date, ISO-8601 parsing, leap seconds, TDB-TT.
program test_time
  use ares_kinds, only: dp
  use ares_status
  use ares_time
  use ares_testkit
  implicit none
  real(dp) :: jd, jd2, s, worst, dat, dtt, x
  integer :: y, mo, d, h, mi, st, i, nmis, u, ios, nrow, ndiff
  character(len=256) :: line
  character(len=3) :: mon
  character(len=3), parameter :: MONS(12) = ['Jan','Feb','Mar','Apr','May','Jun', &
                                             'Jul','Aug','Sep','Oct','Nov','Dec']
  real(dp) :: mjd_f, dat_f, jd_ref
  integer :: dd, mm, yy, k

  call tk_begin('test_time')

  ! J2000 epoch definition
  jd = jd_from_calendar(2000, 1, 1, 12, 0, 0.0_dp)
  call tk_check_le('J2000 = 2451545.0', abs(jd - 2451545.0_dp), 0.0_dp, 'day')

  ! Calendar round-trip over 1800..2200 (reproducible random dates)
  call tk_rand_seed(20261128)
  worst = 0.0_dp
  do i = 1, 20000
    call random_number(x)
    jd = 2378496.5_dp + x * 146097.0_dp
    call calendar_from_jd(jd, y, mo, d, h, mi, s)
    jd2 = jd_from_calendar(y, mo, d, h, mi, s)
    worst = max(worst, abs(jd2 - jd) * 86400.0_dp)
  end do
  call tk_check_le('calendar round-trip 1800-2200 (20000 dates)', worst, 1.0e-4_dp, 's', &
       'limited by binary64 JD resolution (~40 us at JD 2.46e6)')

  ! Independent reference: JPL Horizons JD <-> calendar pairs (data/ephemeris/horizons/ text files)
  open(newunit=u, file=tk_data_dir() // '/ephemeris/horizons/horizons_499_helio_eclip.txt', &
       status='old', action='read', iostat=ios)
  if (ios /= 0) then
    call tk_record('Horizons calendar pairs', S_SKIP, note='reference file missing')
  else
    nrow = 0; nmis = 0
    do
      read(u, '(a)', iostat=ios) line
      if (ios /= 0) exit
      if (line(1:2) /= '24') cycle
      read(line(1:17), *) jd_ref
      ! "2458849.500000000, A.D. 2020-Jan-01 00:00:00.0000,"
      read(line(25:28), *) yy
      mon = line(30:32)
      read(line(34:35), *) dd
      mm = 0
      do k = 1, 12
        if (mon == MONS(k)) mm = k
      end do
      nrow = nrow + 1
      if (abs(jd_from_calendar(yy, mm, dd) - jd_ref) > 0.0_dp) nmis = nmis + 1
    end do
    close(u)
    call tk_check_le('JD vs JPL Horizons calendar (' // itoa(nrow) // ' epochs)', real(nmis, dp), 0.0_dp, &
         'mismatches')
  end if

  ! ISO-8601 parsing
  call parse_iso8601('2026-11-28T19:30:15.5', jd, st)
  call calendar_from_jd(jd, y, mo, d, h, mi, s)
  call tk_check_true('parse ISO-8601 full', st == ARES_OK .and. y == 2026 .and. mo == 11 .and. d == 28 &
       .and. h == 19 .and. mi == 30 .and. abs(s - 15.5_dp) < 1.0e-4_dp)
  call parse_iso8601('2026-02-30', jd, st)
  call tk_check_true('reject invalid date 2026-02-30', st == ARES_ERR_INPUT)
  call parse_iso8601('2024-02-29', jd, st)
  call tk_check_true('accept leap day 2024-02-29', st == ARES_OK)
  call parse_iso8601('garbage', jd, st)
  call tk_check_true('reject malformed string', st == ARES_ERR_INPUT)

  ! Leap seconds: embedded table vs IERS Leap_Second.dat
  open(newunit=u, file=tk_data_dir() // '/time/Leap_Second.dat', status='old', action='read', iostat=ios)
  if (ios /= 0) then
    call tk_record('leap-second table vs IERS file', S_SKIP, note='Leap_Second.dat missing')
  else
    nrow = 0; ndiff = 0
    do
      read(u, '(a)', iostat=ios) line
      if (ios /= 0) exit
      if (line(1:1) == '#' .or. len_trim(line) == 0) cycle
      read(line, *, iostat=ios) mjd_f, dd, mm, yy, dat_f
      if (ios /= 0) cycle
      nrow = nrow + 1
      call tai_minus_utc(mjd_f + 2400000.5_dp, dat, st)
      if (st /= ARES_OK .or. dat /= dat_f) ndiff = ndiff + 1
      call tai_minus_utc(mjd_f + 2400000.5_dp - 1.0e-3_dp, dat, st)
      if (nrow > 1 .and. (st /= ARES_OK .or. dat /= dat_f - 1.0_dp)) ndiff = ndiff + 1
    end do
    close(u)
    call tk_check_le('leap-second table vs IERS Bulletin C (' // itoa(nrow) // ' entries)', &
         real(ndiff, dp), 0.0_dp, 'mismatches')
  end if
  call tai_minus_utc(jd_from_calendar(2026, 11, 28), dat, st)
  call tk_check_le('TAI-UTC on 2026-11-28 = 37 s', abs(dat - 37.0_dp), 0.0_dp, 's')
  call tai_minus_utc(jd_from_calendar(1965, 1, 1), dat, st)
  call tk_check_true('pre-1972 UTC rejected (domain)', st == ARES_ERR_DOMAIN)

  ! TDB-TT: amplitude bounded by 1.672 ms; round-trip inverse
  worst = 0.0_dp; dtt = 0.0_dp
  do i = 0, 3650
    jd = 2451545.0_dp + i
    dtt = max(dtt, abs(jd_tt_to_tdb(jd) - jd) * 86400.0_dp)
    worst = max(worst, abs(jd_tdb_to_tt(jd_tt_to_tdb(jd)) - jd) * 86400.0_dp)
  end do
  call tk_check_le('|TDB-TT| <= 1.672 ms (two-term model)', dtt, 1.672e-3_dp, 's')
  call tk_check_le('TDB->TT inverse round-trip', worst, 1.0e-6_dp, 's')

  call tk_end()

contains
  function itoa(i) result(s)
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    character(len=16) :: b
    write(b, '(i0)') i
    s = trim(b)
  end function itoa
end program test_time
