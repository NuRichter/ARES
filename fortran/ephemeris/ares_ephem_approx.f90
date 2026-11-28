!> ARES by NuRichter — approximate planetary positions (JPL Keplerian elements and rates).
!>
!> Source: E. M. Standish & J. G. Williams, "Keplerian Elements for Approximate Positions of
!> the Major Planets", JPL Solar System Dynamics, https://ssd.jpl.nasa.gov/planets/approx_pos.html
!> (page snapshot data/ephemeris/raw/approx_pos.html, sha256 9f7b30ca…d742, retrieved 2026-11-28).
!>
!>  * Table 1  : valid 1800 AD - 2050 AD (used inside that interval)
!>  * Table 2a/2b: valid 3000 BC - 3000 AD (used outside Table-1 interval)
!> Published nominal errors 1800-2050 (heliocentric lon / lat / dist): EMB 20" / 8" / 6000 km,
!> Mars 40" / 2" / 25000 km. Validated against JPL Horizons DE441 in tests/scientific_validation.
!>
!> Output: heliocentric position [km] and velocity [km/s] in the mean ecliptic and equinox
!> of J2000. Body index 1..8 = Mercury, Venus, Earth-Moon barycenter, Mars, ..., Neptune.
!> Velocity is the time derivative of the fitted position model, computed by a central
!> difference (h = 0.01 d; truncation < 1e-5 km/s for Mercury, < 1e-8 km/s for Mars).
module ares_ephem_approx
  use ares_kinds, only: dp
  use ares_constants, only: AU_KM, DEG2RAD, JD_J2000, DAYS_PER_JCENTURY, SEC_PER_DAY
  use ares_kepler, only: kepler_elliptic
  use ares_status
  implicit none
  private

  public :: approx_state_ecl, approx_position_ecl, APPROX_JD_MIN, APPROX_JD_MAX

  ! Table 1 (1800-2050): rows a, e, I, L, long.peri, long.node; then rates per Julian century.
  real(dp), parameter :: T1_EL(6,8) = reshape([ &
     0.38709927_dp, 0.20563593_dp,  7.00497902_dp, 252.25032350_dp,  77.45779628_dp,  48.33076593_dp, &
     0.72333566_dp, 0.00677672_dp,  3.39467605_dp, 181.97909950_dp, 131.60246718_dp,  76.67984255_dp, &
     1.00000261_dp, 0.01671123_dp, -0.00001531_dp, 100.46457166_dp, 102.93768193_dp,   0.0_dp,         &
     1.52371034_dp, 0.09339410_dp,  1.84969142_dp,  -4.55343205_dp, -23.94362959_dp,  49.55953891_dp, &
     5.20288700_dp, 0.04838624_dp,  1.30439695_dp,  34.39644051_dp,  14.72847983_dp, 100.47390909_dp, &
     9.53667594_dp, 0.05386179_dp,  2.48599187_dp,  49.95424423_dp,  92.59887831_dp, 113.66242448_dp, &
    19.18916464_dp, 0.04725744_dp,  0.77263783_dp, 313.23810451_dp, 170.95427630_dp,  74.01692503_dp, &
    30.06992276_dp, 0.00859048_dp,  1.77004347_dp, -55.12002969_dp,  44.96476227_dp, 131.78422574_dp  &
    ], [6,8])
  real(dp), parameter :: T1_RT(6,8) = reshape([ &
     0.00000037_dp,  0.00001906_dp, -0.00594749_dp, 149472.67411175_dp,  0.16047689_dp, -0.12534081_dp, &
     0.00000390_dp, -0.00004107_dp, -0.00078890_dp,  58517.81538729_dp,  0.00268329_dp, -0.27769418_dp, &
     0.00000562_dp, -0.00004392_dp, -0.01294668_dp,  35999.37244981_dp,  0.32327364_dp,  0.0_dp,         &
     0.00001847_dp,  0.00007882_dp, -0.00813131_dp,  19140.30268499_dp,  0.44441088_dp, -0.29257343_dp, &
    -0.00011607_dp, -0.00013253_dp, -0.00183714_dp,   3034.74612775_dp,  0.21252668_dp,  0.20469106_dp, &
    -0.00125060_dp, -0.00050991_dp,  0.00193609_dp,   1222.49362201_dp, -0.41897216_dp, -0.28867794_dp, &
    -0.00196176_dp, -0.00004397_dp, -0.00242939_dp,    428.48202785_dp,  0.40805281_dp,  0.04240589_dp, &
     0.00026291_dp,  0.00005105_dp,  0.00035372_dp,    218.45945325_dp, -0.32241464_dp, -0.00508664_dp  &
    ], [6,8])

  ! Table 2a (3000 BC - 3000 AD)
  real(dp), parameter :: T2_EL(6,8) = reshape([ &
     0.38709843_dp, 0.20563661_dp,  7.00559432_dp, 252.25166724_dp,  77.45771895_dp,  48.33961819_dp, &
     0.72332102_dp, 0.00676399_dp,  3.39777545_dp, 181.97970850_dp, 131.76755713_dp,  76.67261496_dp, &
     1.00000018_dp, 0.01673163_dp, -0.00054346_dp, 100.46691572_dp, 102.93005885_dp,  -5.11260389_dp, &
     1.52371243_dp, 0.09336511_dp,  1.85181869_dp,  -4.56813164_dp, -23.91744784_dp,  49.71320984_dp, &
     5.20248019_dp, 0.04853590_dp,  1.29861416_dp,  34.33479152_dp,  14.27495244_dp, 100.29282654_dp, &
     9.54149883_dp, 0.05550825_dp,  2.49424102_dp,  50.07571329_dp,  92.86136063_dp, 113.63998702_dp, &
    19.18797948_dp, 0.04685740_dp,  0.77298127_dp, 314.20276625_dp, 172.43404441_dp,  73.96250215_dp, &
    30.06952752_dp, 0.00895439_dp,  1.77005520_dp, 304.22289287_dp,  46.68158724_dp, 131.78635853_dp  &
    ], [6,8])
  real(dp), parameter :: T2_RT(6,8) = reshape([ &
     0.00000000_dp,  0.00002123_dp, -0.00590158_dp, 149472.67486623_dp,  0.15940013_dp, -0.12214182_dp, &
    -0.00000026_dp, -0.00005107_dp,  0.00043494_dp,  58517.81560260_dp,  0.05679648_dp, -0.27274174_dp, &
    -0.00000003_dp, -0.00003661_dp, -0.01337178_dp,  35999.37306329_dp,  0.31795260_dp, -0.24123856_dp, &
     0.00000097_dp,  0.00009149_dp, -0.00724757_dp,  19140.29934243_dp,  0.45223625_dp, -0.26852431_dp, &
    -0.00002864_dp,  0.00018026_dp, -0.00322699_dp,   3034.90371757_dp,  0.18199196_dp,  0.13024619_dp, &
    -0.00003065_dp, -0.00032044_dp,  0.00451969_dp,   1222.11494724_dp,  0.54179478_dp, -0.25015002_dp, &
    -0.00020455_dp, -0.00001550_dp, -0.00180155_dp,    428.49512595_dp,  0.09266985_dp,  0.05739699_dp, &
     0.00006447_dp,  0.00000818_dp,  0.00022400_dp,    218.46515314_dp,  0.01009938_dp, -0.00606302_dp  &
    ], [6,8])
  ! Table 2b: extra mean-anomaly terms b, c, s, f for Jupiter..Neptune (bodies 5..8)
  real(dp), parameter :: T2B(4,5:8) = reshape([ &
    -0.00012452_dp,  0.06064060_dp, -0.35635438_dp, 38.35125000_dp, &
     0.00025899_dp, -0.13434469_dp,  0.87320147_dp, 38.35125000_dp, &
     0.00058331_dp, -0.97731848_dp,  0.17689245_dp,  7.67025000_dp, &
    -0.00041348_dp,  0.68346318_dp, -0.10162547_dp,  7.67025000_dp  &
    ], [4,4])

  ! Validity: Table 1 1800-01-01 .. 2050-12-31 (JD 2378496.5 .. 2470172.5);
  ! Table 2 3000 BC .. 3000 AD (proleptic Gregorian -2999-01-01 .. 3000-12-31).
  real(dp), parameter :: T1_JD_MIN = 2378496.5_dp
  real(dp), parameter :: T1_JD_MAX = 2470172.5_dp
  real(dp), parameter :: APPROX_JD_MIN = 625697.5_dp
  real(dp), parameter :: APPROX_JD_MAX = 2817152.5_dp
  real(dp), parameter :: H_DIFF = 0.01_dp   ! days

contains

  !> Heliocentric ecliptic-J2000 position [km] of body ib (1..8) at jd_tdb.
  pure subroutine approx_position_ecl(ib, jd_tdb, r, stat)
    integer, intent(in) :: ib
    real(dp), intent(in) :: jd_tdb
    real(dp), intent(out) :: r(3)
    integer, intent(out) :: stat
    real(dp) :: t, el(6), a, e, inc, ll, wbar, node, w, m, ea, xp, yp
    real(dp) :: cw, sw, co, so, ci, si
    logical :: tab1

    r = 0.0_dp
    if (ib < 1 .or. ib > 8) then
      stat = ARES_ERR_INPUT; return
    end if
    if (jd_tdb < APPROX_JD_MIN .or. jd_tdb > APPROX_JD_MAX) then
      stat = ARES_ERR_DOMAIN; return
    end if
    t = (jd_tdb - JD_J2000) / DAYS_PER_JCENTURY
    tab1 = (jd_tdb >= T1_JD_MIN .and. jd_tdb <= T1_JD_MAX)
    if (tab1) then
      el = T1_EL(:, ib) + T1_RT(:, ib) * t
    else
      el = T2_EL(:, ib) + T2_RT(:, ib) * t
    end if
    a = el(1) * AU_KM
    e = el(2)
    inc = el(3) * DEG2RAD
    ll = el(4); wbar = el(5); node = el(6)        ! degrees
    w = (wbar - node) * DEG2RAD
    m = ll - wbar
    if (.not. tab1 .and. ib >= 5) then
      m = m + T2B(1,ib)*t*t + T2B(2,ib)*cos(T2B(4,ib)*t*DEG2RAD) + T2B(3,ib)*sin(T2B(4,ib)*t*DEG2RAD)
    end if
    m = modulo(m + 180.0_dp, 360.0_dp) - 180.0_dp
    call kepler_elliptic(m * DEG2RAD, e, ea, stat)
    if (stat /= ARES_OK) return
    xp = a * (cos(ea) - e)
    yp = a * sqrt(1.0_dp - e*e) * sin(ea)
    node = node * DEG2RAD
    cw = cos(w); sw = sin(w); co = cos(node); so = sin(node); ci = cos(inc); si = sin(inc)
    r(1) = (cw*co - sw*so*ci)*xp + (-sw*co - cw*so*ci)*yp
    r(2) = (cw*so + sw*co*ci)*xp + (-sw*so + cw*co*ci)*yp
    r(3) = (sw*si)*xp + (cw*si)*yp
    stat = ARES_OK
  end subroutine approx_position_ecl

  !> Heliocentric ecliptic-J2000 state: position [km], velocity [km/s].
  pure subroutine approx_state_ecl(ib, jd_tdb, r, v, stat)
    integer, intent(in) :: ib
    real(dp), intent(in) :: jd_tdb
    real(dp), intent(out) :: r(3), v(3)
    integer, intent(out) :: stat
    real(dp) :: rp(3), rm(3)
    v = 0.0_dp
    call approx_position_ecl(ib, jd_tdb, r, stat);         if (stat /= ARES_OK) return
    call approx_position_ecl(ib, jd_tdb + H_DIFF, rp, stat); if (stat /= ARES_OK) return
    call approx_position_ecl(ib, jd_tdb - H_DIFF, rm, stat); if (stat /= ARES_OK) return
    v = (rp - rm) / (2.0_dp * H_DIFF * SEC_PER_DAY)
  end subroutine approx_state_ecl
end module ares_ephem_approx
