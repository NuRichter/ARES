!> ARES by NuRichter — calendars, Julian dates and time scales.
!>
!> Conventions
!>  * Julian Date (JD) as a single real64. Resolution near 2026 is ~40 microseconds,
!>    adequate for mission design. A two-part JD is planned for precision work (see ROADMAP).
!>  * Gregorian calendar only (proleptic). Fliegel & Van Flandern (1968), CACM 11(10):657.
!>  * UTC -> TAI uses the IERS leap-second table (data/time/Leap_Second.dat,
!>    "Updated through IERS Bulletin 72 issued in July 2026"; TAI-UTC = 37 s since 2017-01-01).
!>    Pre-1972 UTC (rubber seconds) is NOT supported: returns ARES_ERR_DOMAIN.
!>  * TT = TAI + 32.184 s (exact by definition).
!>  * TDB - TT two-term periodic approximation, amplitude ~1.66 ms:
!>      TDB = TT + 0.001658 sin(g) + 0.000014 sin(2g),  g = 357.53 + 0.9856003 (JD - 2451545) deg
!>    Same convention as Orekit TDBScale. Error of truncation ~ tens of microseconds.
module ares_time
  use ares_kinds, only: dp
  use ares_constants, only: SEC_PER_DAY, JD_J2000, DEG2RAD
  use ares_status
  implicit none
  private

  public :: jd_from_calendar, calendar_from_jd, parse_iso8601
  public :: tai_minus_utc, jd_utc_to_tt, jd_tt_to_tdb, jd_tdb_to_tt, jd_utc_to_tdb, jd_tdb_to_utc
  public :: format_iso8601

  ! IERS leap-second table: MJD of effect and TAI-UTC [s]. Source: Leap_Second.dat (IERS, Bulletin C 72).
  integer, parameter :: N_LEAP = 28
  real(dp), parameter :: LEAP_MJD(N_LEAP) = [ &
    41317.0_dp, 41499.0_dp, 41683.0_dp, 42048.0_dp, 42413.0_dp, 42778.0_dp, 43144.0_dp, &
    43509.0_dp, 43874.0_dp, 44239.0_dp, 44786.0_dp, 45151.0_dp, 45516.0_dp, 46247.0_dp, &
    47161.0_dp, 47892.0_dp, 48257.0_dp, 48804.0_dp, 49169.0_dp, 49534.0_dp, 50083.0_dp, &
    50630.0_dp, 51179.0_dp, 53736.0_dp, 54832.0_dp, 56109.0_dp, 57204.0_dp, 57754.0_dp ]
  real(dp), parameter :: LEAP_DAT(N_LEAP) = [ &
    10.0_dp, 11.0_dp, 12.0_dp, 13.0_dp, 14.0_dp, 15.0_dp, 16.0_dp, 17.0_dp, 18.0_dp, 19.0_dp, &
    20.0_dp, 21.0_dp, 22.0_dp, 23.0_dp, 24.0_dp, 25.0_dp, 26.0_dp, 27.0_dp, 28.0_dp, 29.0_dp, &
    30.0_dp, 31.0_dp, 32.0_dp, 33.0_dp, 34.0_dp, 35.0_dp, 36.0_dp, 37.0_dp ]
  real(dp), parameter :: MJD_OFFSET = 2400000.5_dp
  real(dp), parameter :: TT_MINUS_TAI = 32.184_dp

contains

  !> Gregorian calendar -> Julian Date (same time scale as the input).
  pure function jd_from_calendar(year, month, day, hour, minute, second) result(jd)
    integer, intent(in) :: year, month, day
    integer, intent(in), optional :: hour, minute
    real(dp), intent(in), optional :: second
    real(dp) :: jd
    integer :: a, jdn, h, mi
    real(dp) :: s
    h = 0; mi = 0; s = 0.0_dp
    if (present(hour)) h = hour
    if (present(minute)) mi = minute
    if (present(second)) s = second
    ! Fliegel & Van Flandern (1968); integer division truncates toward zero as required.
    a = (month - 14) / 12
    jdn = (1461 * (year + 4800 + a)) / 4 + (367 * (month - 2 - 12 * a)) / 12 &
        - (3 * ((year + 4900 + a) / 100)) / 4 + day - 32075
    jd = real(jdn, dp) - 0.5_dp + (real(h, dp) + (real(mi, dp) + s / 60.0_dp) / 60.0_dp) / 24.0_dp
  end function jd_from_calendar

  !> Julian Date -> Gregorian calendar. Seconds rounded to 1e-6 s; carries propagated.
  pure subroutine calendar_from_jd(jd, year, month, day, hour, minute, second)
    real(dp), intent(in) :: jd
    integer, intent(out) :: year, month, day, hour, minute
    real(dp), intent(out) :: second
    integer :: l, n, i, j, k, jdn
    real(dp) :: frac, secs
    jdn = floor(jd + 0.5_dp)
    frac = (jd + 0.5_dp) - real(jdn, dp)
    secs = anint(frac * SEC_PER_DAY * 1.0e6_dp) / 1.0e6_dp
    if (secs >= SEC_PER_DAY) then
      secs = secs - SEC_PER_DAY
      jdn = jdn + 1
    end if
    l = jdn + 68569
    n = (4 * l) / 146097
    l = l - (146097 * n + 3) / 4
    i = (4000 * (l + 1)) / 1461001
    l = l - (1461 * i) / 4 + 31
    j = (80 * l) / 2447
    k = l - (2447 * j) / 80
    l = j / 11
    j = j + 2 - 12 * l
    i = 100 * (n - 49) + i + l
    year = i; month = j; day = k
    hour = int(secs / 3600.0_dp)
    minute = int((secs - 3600.0_dp * hour) / 60.0_dp)
    second = secs - 3600.0_dp * hour - 60.0_dp * minute
  end subroutine calendar_from_jd

  !> Parse "YYYY-MM-DD", "YYYY-MM-DDTHH:MM", "YYYY-MM-DDTHH:MM:SS[.fff]" (space also accepted
  !> as separator). Returns JD in whatever scale the string is meant to be in.
  subroutine parse_iso8601(str, jd, stat)
    character(len=*), intent(in) :: str
    real(dp), intent(out) :: jd
    integer, intent(out) :: stat
    integer :: y, mo, d, h, mi, ios, n
    real(dp) :: s
    character(len=:), allocatable :: t
    t = trim(adjustl(str))
    n = len(t)
    jd = 0.0_dp; h = 0; mi = 0; s = 0.0_dp
    stat = ARES_ERR_INPUT
    if (n < 10) return
    if (t(5:5) /= '-' .or. t(8:8) /= '-') return
    read(t(1:4), *, iostat=ios) y;  if (ios /= 0) return
    read(t(6:7), *, iostat=ios) mo; if (ios /= 0) return
    read(t(9:10), *, iostat=ios) d; if (ios /= 0) return
    if (n > 10) then
      if (t(11:11) /= 'T' .and. t(11:11) /= ' ') return
      if (n < 16) return
      if (t(14:14) /= ':') return
      read(t(12:13), *, iostat=ios) h;  if (ios /= 0) return
      read(t(15:16), *, iostat=ios) mi; if (ios /= 0) return
      if (n > 16) then
        if (t(17:17) /= ':' .or. n < 19) return
        read(t(18:n), *, iostat=ios) s; if (ios /= 0) return
      end if
    end if
    if (mo < 1 .or. mo > 12 .or. d < 1 .or. d > days_in_month(y, mo)) return
    if (h < 0 .or. h > 23 .or. mi < 0 .or. mi > 59 .or. s < 0.0_dp .or. s >= 61.0_dp) return
    jd = jd_from_calendar(y, mo, d, h, mi, s)
    stat = ARES_OK
  end subroutine parse_iso8601

  function format_iso8601(jd) result(str)
    real(dp), intent(in) :: jd
    character(len=23) :: str
    integer :: y, mo, d, h, mi
    real(dp) :: s
    call calendar_from_jd(jd, y, mo, d, h, mi, s)
    write(str, '(i4.4,"-",i2.2,"-",i2.2,"T",i2.2,":",i2.2,":",f6.3)') y, mo, d, h, mi, s
    if (str(18:18) == ' ') str(18:18) = '0'
  end function format_iso8601

  pure integer function days_in_month(y, m)
    integer, intent(in) :: y, m
    integer, parameter :: dm(12) = [31,28,31,30,31,30,31,31,30,31,30,31]
    days_in_month = dm(m)
    if (m == 2) then
      if ((mod(y,4) == 0 .and. mod(y,100) /= 0) .or. mod(y,400) == 0) days_in_month = 29
    end if
  end function days_in_month

  !> TAI-UTC [s] for a UTC Julian Date. stat=ARES_ERR_DOMAIN before 1972-01-01.
  pure subroutine tai_minus_utc(jd_utc, dat, stat)
    real(dp), intent(in) :: jd_utc
    real(dp), intent(out) :: dat
    integer, intent(out) :: stat
    real(dp) :: mjd
    integer :: i
    mjd = jd_utc - MJD_OFFSET
    dat = 0.0_dp
    if (mjd < LEAP_MJD(1)) then
      stat = ARES_ERR_DOMAIN
      return
    end if
    do i = N_LEAP, 1, -1
      if (mjd >= LEAP_MJD(i)) then
        dat = LEAP_DAT(i)
        exit
      end if
    end do
    stat = ARES_OK
  end subroutine tai_minus_utc

  pure subroutine jd_utc_to_tt(jd_utc, jd_tt, stat)
    real(dp), intent(in) :: jd_utc
    real(dp), intent(out) :: jd_tt
    integer, intent(out) :: stat
    real(dp) :: dat
    call tai_minus_utc(jd_utc, dat, stat)
    jd_tt = jd_utc + (dat + TT_MINUS_TAI) / SEC_PER_DAY
  end subroutine jd_utc_to_tt

  pure elemental function tdb_minus_tt(jd) result(dt)
    real(dp), intent(in) :: jd
    real(dp) :: dt, g
    g = (357.53_dp + 0.9856003_dp * (jd - JD_J2000)) * DEG2RAD
    dt = 0.001658_dp * sin(g) + 0.000014_dp * sin(2.0_dp * g)
  end function tdb_minus_tt

  pure elemental function jd_tt_to_tdb(jd_tt) result(jd_tdb)
    real(dp), intent(in) :: jd_tt
    real(dp) :: jd_tdb
    jd_tdb = jd_tt + tdb_minus_tt(jd_tt) / SEC_PER_DAY
  end function jd_tt_to_tdb

  !> Inverse by one fixed-point iteration (error << 1 ns since d(TDB-TT)/dt ~ 1e-10).
  pure elemental function jd_tdb_to_tt(jd_tdb) result(jd_tt)
    real(dp), intent(in) :: jd_tdb
    real(dp) :: jd_tt
    jd_tt = jd_tdb - tdb_minus_tt(jd_tdb) / SEC_PER_DAY
    jd_tt = jd_tdb - tdb_minus_tt(jd_tt) / SEC_PER_DAY
  end function jd_tdb_to_tt

  pure subroutine jd_utc_to_tdb(jd_utc, jd_tdb, stat)
    real(dp), intent(in) :: jd_utc
    real(dp), intent(out) :: jd_tdb
    integer, intent(out) :: stat
    real(dp) :: jd_tt
    call jd_utc_to_tt(jd_utc, jd_tt, stat)
    jd_tdb = jd_tt_to_tdb(jd_tt)
  end subroutine jd_utc_to_tdb

  !> TDB -> UTC. The leap-second lookup uses the UTC estimate itself (two passes), so epochs
  !> within ~70 s after a leap second are resolved correctly except during the leap second.
  pure subroutine jd_tdb_to_utc(jd_tdb, jd_utc, stat)
    real(dp), intent(in) :: jd_tdb
    real(dp), intent(out) :: jd_utc
    integer, intent(out) :: stat
    real(dp) :: jd_tt, dat
    jd_tt = jd_tdb_to_tt(jd_tdb)
    call tai_minus_utc(jd_tt - (37.0_dp + TT_MINUS_TAI)/SEC_PER_DAY, dat, stat)
    jd_utc = jd_tt - (dat + TT_MINUS_TAI)/SEC_PER_DAY
    call tai_minus_utc(jd_utc, dat, stat)
    jd_utc = jd_tt - (dat + TT_MINUS_TAI)/SEC_PER_DAY
  end subroutine jd_tdb_to_utc
end module ares_time
