!> Scientific validation: body orientation (IAU WGCCRE 2015, NAIF pck00011) against JPL Horizons.
!>  1. Rotation matrices are orthonormal with det = +1 (all bodies, 1950-2150).
!>  2. Mars sidereal rotation period from the prime-meridian rate vs the Horizons Mars header (24.622962 h).
!>  3. Pole / equator: Sun vector relative to Mercury...Neptune in ICRF rotated to the MEAN body equator and
!>     node of date vs the Horizons REF_PLANE=BODY vector (44 epochs, 1960-2140, per planet). Metric: angle
!>     between the vectors. Threshold 0.001 deg (~60 m on the Mars surface); not tuned to the results.
!>     Finding (2026-11-29): Horizons' "body mean equator" omits the periodic pole terms; with them the
!>     Mars, Jupiter and Neptune frames differ from Horizons by 1.6, 0.0041 and 0.61 deg, without them by
!>     < 1e-13 deg. Bodies without periodic pole terms agree either way.
!>  4. Prime meridian: Mars sub-Earth point from the geocentre vs Horizons quantity 14 (west longitude,
!>     planetodetic latitude on the 3396.19/3376.20 km spheroid) and one-way light time vs quantity 21.
!>     Geometry: light-time-corrected Mars position, TRUE Mars orientation at t - LT. Horizons Q14 matches
!>     light time only (5e-5 deg); adding first-order stellar aberration moves it to 6e-3 deg, and using the
!>     mean pole moves the latitude by > 1 deg (checked below). Needs DE440s; SKIPPED without it.
program val_rotation
  use ares_kinds, only: dp
  use ares_constants, only: RAD2DEG, C_LIGHT_KMS, SEC_PER_DAY
  use ares_status
  use ares_time, only: jd_tt_to_tdb
  use ares_ephemeris
  use ares_rotation
  use ares_iau_rotation_data, only: IAU_NAIF, IAU_NBODY, IAU_PM
  use ares_testkit
  implicit none
  integer, parameter :: CENTERS(7) = [199, 299, 499, 599, 699, 799, 899]
  character(len=8), parameter :: NAMES(7) = ['Mercury ', 'Venus   ', 'Mars    ', 'Jupiter ', 'Saturn  ', &
                                             'Uranus  ', 'Neptune ']
  real(dp) :: m(3, 3), e, emax, jd, dmax, x(7), a, per_h
  integer :: i, j, st, u, n, ios
  character(len=256) :: line

  call tk_begin('val_rotation')

  ! ---- 1. orthonormality
  emax = 0.0_dp
  do i = 1, IAU_NBODY
    do j = 0, 30
      jd = 2433282.5_dp + j * 3652.5_dp
      call iau_icrf_to_body_fixed(IAU_NAIF(i), jd, m, st)
      e = maxval(abs(matmul(m, transpose(m)) - reshape([1.0_dp,0.0_dp,0.0_dp,0.0_dp,1.0_dp,0.0_dp,0.0_dp,0.0_dp,1.0_dp], &
          [3, 3]))) + abs(det3(m) - 1.0_dp)
      emax = max(emax, e)
    end do
  end do
  call tk_check_le('M M^T = I and det M = 1 (10 bodies, 31 epochs 1950-2150)', emax, 1.0e-14_dp)

  ! ---- 2. Mars sidereal period
  do i = 1, IAU_NBODY
    if (IAU_NAIF(i) == 499) per_h = 360.0_dp / IAU_PM(2, i) * 24.0_dp
  end do
  call tk_check_le('Mars sidereal rotation period 360/W1 vs Horizons 24.622962 h', abs(per_h - 24.622962_dp), &
       5.0e-7_dp, 'h', 'Horizons quotes 6 decimals')

  ! ---- 3. poles vs Horizons BODY frame
  do i = 1, size(CENTERS)
    open(newunit=u, file=tk_data_dir() // '/frames/validation/bodyeq_' // itoa(CENTERS(i)) // '.csv', &
         status='old', action='read', iostat=ios)
    if (ios /= 0) then
      call tk_record('pole ' // trim(NAMES(i)), S_SKIP, note='data/frames/validation missing'); cycle
    end if
    read(u, '(a)') line; read(u, '(a)') line
    dmax = 0.0_dp; n = 0
    do
      read(u, *, iostat=ios) x
      if (ios /= 0) exit
      call iau_icrf_to_body_equator(CENTERS(i), x(1), m, st, mean=.true.)
      dmax = max(dmax, angle_deg(matmul(m, x(2:4)), x(5:7)))
      n = n + 1
    end do
    close(u)
    call tk_check_le('pole/equator ' // trim(NAMES(i)) // ' vs Horizons BODY frame (' // itoa(n) // ' epochs)', &
         dmax, 1.0e-3_dp, 'deg')
  end do

  ! ---- 4. Mars sub-Earth point
  block
    real(dp) :: re(3), ve(3), rm(3), vm(3), p(3), lt, jdt, uu(3), lonw, latd, dlon, dlat, dlt, y(4), dmean
    real(dp) :: ra, dec, w, wd, ram, decm
    integer :: mu, k
    logical :: ok
    open(newunit=u, file=tk_data_dir() // '/frames/validation/mars_subearth.csv', status='old', action='read', &
         iostat=ios)
    call ephem_state(399, 2451545.0_dp, EPHEM_SPK, FRAME_ICRF, re, ve, mu, st)
    if (ios /= 0 .or. st /= ARES_OK) then
      call tk_record('Mars sub-Earth point', S_SKIP, note='needs data/frames/validation and the DE440s kernel')
    else
      read(u, '(a)') line; read(u, '(a)') line
      dlon = 0.0_dp; dlat = 0.0_dp; dlt = 0.0_dp; n = 0; ok = .true.; dmean = huge(1.0_dp)
      do
        read(u, *, iostat=ios) y
        if (ios /= 0) exit
        jdt = jd_tt_to_tdb(y(1))
        call ephem_state(399, jdt, EPHEM_SPK, FRAME_ICRF, re, ve, mu, st); ok = ok .and. st == ARES_OK
        lt = 0.0_dp
        do k = 1, 6
          call ephem_state(499, jdt - lt/SEC_PER_DAY, EPHEM_SPK, FRAME_ICRF, rm, vm, mu, st)
          p = rm - re
          lt = norm2(p) / C_LIGHT_KMS
        end do
        call iau_icrf_to_body_fixed(499, jdt - lt/SEC_PER_DAY, m, st)
        uu = matmul(m, -p)
        lonw = modulo(-atan2(uu(2), uu(1)) * RAD2DEG, 360.0_dp)
        latd = planetodetic_lat_of_direction(uu, 3396.19_dp, 3376.20_dp)
        a = modulo(lonw - y(2) + 180.0_dp, 360.0_dp) - 180.0_dp
        dlon = max(dlon, abs(a)); dlat = max(dlat, abs(latd - y(3)))
        dlt = max(dlt, abs(lt - y(4)*60.0_dp))
        call iau_orientation(499, jdt, ra, dec, w, wd, st)
        call iau_orientation(499, jdt, ram, decm, w, wd, st, mean=.true.)
        dmean = min(dmean, abs(dec - decm))
        n = n + 1
      end do
      close(u)
      call tk_check_true('ephemeris available for all ' // itoa(n) // ' sub-Earth epochs', ok)
      call tk_check_le('Mars sub-Earth west longitude vs Horizons Q14 (' // itoa(n) // ' epochs 1960-2140)', &
           dlon, 1.0e-3_dp, 'deg', 'prime meridian W(t - LT)')
      call tk_check_le('Mars sub-Earth planetodetic latitude vs Horizons Q14', dlat, 1.0e-3_dp, 'deg')
      call tk_check_le('one-way light time vs Horizons Q21', dlt, 1.0e-3_dp, 's')
      call tk_check_true('true and mean Mars pole differ by > 1 deg in declination at every epoch, so the '// &
           'Q14 latitude match (true pole) is a discriminating test', dmean > 1.0_dp)
    end if
  end block
  call tk_end()

contains
  pure real(dp) function det3(q)
    real(dp), intent(in) :: q(3, 3)
    det3 = q(1,1)*(q(2,2)*q(3,3) - q(2,3)*q(3,2)) - q(1,2)*(q(2,1)*q(3,3) - q(2,3)*q(3,1)) + &
           q(1,3)*(q(2,1)*q(3,2) - q(2,2)*q(3,1))
  end function det3
  pure real(dp) function angle_deg(p, q)
    real(dp), intent(in) :: p(3), q(3)
    real(dp) :: c(3)
    c = [p(2)*q(3) - p(3)*q(2), p(3)*q(1) - p(1)*q(3), p(1)*q(2) - p(2)*q(1)]
    angle_deg = atan2(norm2(c), dot_product(p, q)) * RAD2DEG
  end function angle_deg
  function itoa(k) result(r)
    integer, intent(in) :: k
    character(len=:), allocatable :: r
    character(len=16) :: s
    write(s, '(i0)') k
    r = trim(s)
  end function itoa
end program val_rotation
