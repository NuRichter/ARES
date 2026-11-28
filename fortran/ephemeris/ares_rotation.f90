!> ARES by NuRichter — orientation of Solar-System bodies from the IAU WGCCRE 2015 rotational elements.
!>
!> Data: ares_iau_rotation_data, generated from NAIF pck00011.tpc by tools/gen_iau_rotation.py.
!>   alpha0 = RA0 + RA1 T + RA2 T^2 + sum_k a_k sin(theta_k)     (ICRF right ascension of the north pole)
!>   delta0 = DE0 + DE1 T + DE2 T^2 + sum_k b_k cos(theta_k)     (ICRF declination of the north pole)
!>   W      = W0 + W1 d + W2 d^2   + sum_k c_k sin(theta_k)      (prime-meridian angle)
!>   theta_k = A_k + B_k T + C_k T^2;  T = Julian centuries TDB from J2000, d = days TDB from J2000.
!> Frames (vector components transform as x' = M x; R1, R3 are frame rotations):
!>   body mean equator and IAU node of date:  M_eq = R1(90 deg - delta0) R3(90 deg + alpha0)
!>   body-fixed (rotating):                   M_bf = R3(W) M_eq
!> The x axis of M_eq is the ascending node of the body equator on the ICRF equator.
!> "True" orientation uses the full model. "Mean" orientation (optional argument mean=.true.) drops the
!> periodic nutation-precession terms from alpha0 and delta0; this is what JPL Horizons uses for
!> REF_PLANE=BODY ("body mean equator and node of date"), verified to 5e-14 deg (val_rotation). For Mars
!> the two differ by ~1.6 deg, because IAU 2015 models Mars precession partly as a 1.59 deg term with a
!> ~71,000-year period (0.5042615 deg/century). Horizons observer quantity 14 uses the true orientation.
!> Velocities in the rotating frame: v_bf = M_bf v - omega x r_bf with omega = (0, 0, dW/dt). The pole
!> rate terms of dM/dt are neglected: for Mars |d(alpha0, delta0)/dt| < 2e-11 rad/s against
!> dW/dt = 7.09e-5 rad/s (relative effect < 3e-7).
module ares_rotation
  use ares_kinds, only: dp
  use ares_constants, only: DEG2RAD, RAD2DEG, JD_J2000, DAYS_PER_JCENTURY, SEC_PER_DAY
  use ares_status
  use ares_iau_rotation_data
  implicit none
  private
  public :: iau_has_body, iau_orientation, iau_icrf_to_body_equator, iau_icrf_to_body_fixed
  public :: iau_state_to_body_fixed, lonlat_planetocentric, planetodetic_lat_of_direction

contains

  pure integer function body_index(naif) result(k)
    integer, intent(in) :: naif
    integer :: i
    k = 0
    do i = 1, IAU_NBODY
      if (IAU_NAIF(i) == naif) then
        k = i; return
      end if
    end do
  end function body_index

  pure logical function iau_has_body(naif)
    integer, intent(in) :: naif
    iau_has_body = body_index(naif) > 0
  end function iau_has_body

  !> Pole RA/Dec [deg], prime meridian W [deg, reduced to 0..360) and dW/dt [deg/day] at jd_tdb.
  pure subroutine iau_orientation(naif, jd_tdb, ra, dec, w, wdot, stat, mean)
    integer, intent(in) :: naif
    real(dp), intent(in) :: jd_tdb
    real(dp), intent(out) :: ra, dec, w, wdot
    integer, intent(out) :: stat
    logical, intent(in), optional :: mean
    real(dp) :: d, t, th, dth, fp
    integer :: k, j
    ra = 0.0_dp; dec = 0.0_dp; w = 0.0_dp; wdot = 0.0_dp
    k = body_index(naif)
    if (k == 0) then
      stat = ARES_ERR_INPUT; return
    end if
    d = jd_tdb - JD_J2000
    t = d / DAYS_PER_JCENTURY
    ra   = IAU_RA(1, k)  + IAU_RA(2, k)*t  + IAU_RA(3, k)*t*t
    dec  = IAU_DEC(1, k) + IAU_DEC(2, k)*t + IAU_DEC(3, k)*t*t
    w    = IAU_PM(1, k)  + IAU_PM(2, k)*d  + IAU_PM(3, k)*d*d
    wdot = IAU_PM(2, k)  + 2.0_dp*IAU_PM(3, k)*d
    fp = 1.0_dp
    if (present(mean)) then
      if (mean) fp = 0.0_dp
    end if
    do j = 1, IAU_NANG(k)
      th  = (IAU_ANG(1, j, k) + IAU_ANG(2, j, k)*t + IAU_ANG(3, j, k)*t*t) * DEG2RAD
      dth = (IAU_ANG(2, j, k) + 2.0_dp*IAU_ANG(3, j, k)*t) / DAYS_PER_JCENTURY * DEG2RAD   ! rad/day
      ra   = ra   + fp * IAU_NUT_RA(j, k)  * sin(th)
      dec  = dec  + fp * IAU_NUT_DEC(j, k) * cos(th)
      w    = w    + IAU_NUT_PM(j, k)  * sin(th)
      wdot = wdot + IAU_NUT_PM(j, k)  * cos(th) * dth
    end do
    w = modulo(w, 360.0_dp)
    stat = ARES_OK
  end subroutine iau_orientation

  pure function rot1(a) result(m)
    real(dp), intent(in) :: a
    real(dp) :: m(3, 3)
    m = reshape([1.0_dp, 0.0_dp, 0.0_dp, 0.0_dp, cos(a), -sin(a), 0.0_dp, sin(a), cos(a)], [3, 3])
  end function rot1

  pure function rot3(a) result(m)
    real(dp), intent(in) :: a
    real(dp) :: m(3, 3)
    m = reshape([cos(a), -sin(a), 0.0_dp, sin(a), cos(a), 0.0_dp, 0.0_dp, 0.0_dp, 1.0_dp], [3, 3])
  end function rot3

  !> ICRF -> body equator and IAU node of date (true by default; mean=.true. for the Horizons BODY plane).
  pure subroutine iau_icrf_to_body_equator(naif, jd_tdb, m, stat, mean)
    integer, intent(in) :: naif
    real(dp), intent(in) :: jd_tdb
    real(dp), intent(out) :: m(3, 3)
    integer, intent(out) :: stat
    logical, intent(in), optional :: mean
    real(dp) :: ra, dec, w, wdot
    call iau_orientation(naif, jd_tdb, ra, dec, w, wdot, stat, mean)
    m = matmul(rot1((90.0_dp - dec)*DEG2RAD), rot3((90.0_dp + ra)*DEG2RAD))
  end subroutine iau_icrf_to_body_equator

  !> ICRF -> body-fixed (rotating, IAU prime meridian).
  pure subroutine iau_icrf_to_body_fixed(naif, jd_tdb, m, stat)
    integer, intent(in) :: naif
    real(dp), intent(in) :: jd_tdb
    real(dp), intent(out) :: m(3, 3)
    integer, intent(out) :: stat
    real(dp) :: ra, dec, w, wdot
    call iau_orientation(naif, jd_tdb, ra, dec, w, wdot, stat)
    m = matmul(rot3(w*DEG2RAD), matmul(rot1((90.0_dp - dec)*DEG2RAD), rot3((90.0_dp + ra)*DEG2RAD)))
  end subroutine iau_icrf_to_body_fixed

  !> ICRF state (km, km/s) relative to the body centre -> body-fixed state.
  pure subroutine iau_state_to_body_fixed(naif, jd_tdb, r, v, rbf, vbf, stat)
    integer, intent(in) :: naif
    real(dp), intent(in) :: jd_tdb, r(3), v(3)
    real(dp), intent(out) :: rbf(3), vbf(3)
    integer, intent(out) :: stat
    real(dp) :: m(3, 3), ra, dec, w, wdot, om
    call iau_orientation(naif, jd_tdb, ra, dec, w, wdot, stat)
    m = matmul(rot3(w*DEG2RAD), matmul(rot1((90.0_dp - dec)*DEG2RAD), rot3((90.0_dp + ra)*DEG2RAD)))
    om = wdot * DEG2RAD / SEC_PER_DAY
    rbf = matmul(m, r)
    vbf = matmul(m, v) - [-om*rbf(2), om*rbf(1), 0.0_dp]          ! - omega x r_bf
  end subroutine iau_state_to_body_fixed

  !> Planetocentric east longitude [0, 360) and latitude [deg] of a body-fixed vector.
  pure subroutine lonlat_planetocentric(r, lon_e, lat_c)
    real(dp), intent(in) :: r(3)
    real(dp), intent(out) :: lon_e, lat_c
    lon_e = modulo(atan2(r(2), r(1)) * RAD2DEG, 360.0_dp)
    lat_c = atan2(r(3), hypot(r(1), r(2))) * RAD2DEG
  end subroutine lonlat_planetocentric

  !> Planetodetic latitude [deg] of the surface point of the spheroid (equatorial radius a, polar c)
  !> that lies along body-fixed direction u from the centre (the "centre of disc" point).
  pure real(dp) function planetodetic_lat_of_direction(u, a, c) result(lat_d)
    real(dp), intent(in) :: u(3), a, c
    real(dp) :: rho
    rho = hypot(u(1), u(2))
    ! surface point p = s u; normal ~ (px/a^2, py/a^2, pz/c^2) -> tan(lat_d) = (a/c)^2 pz / rho_p
    lat_d = atan2((a/c)**2 * u(3), rho) * RAD2DEG
  end function planetodetic_lat_of_direction
end module ares_rotation
