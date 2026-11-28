!> ARES by NuRichter — B-plane description of planetary approach hyperbolas (Kizner 1961,
!> Planet. Space Sci. 7:125, doi:10.1016/0032-0633(61)90293-8).
!>
!> For a planet-centred hyperbolic state (r, v) with gravitational parameter mu:
!>   h = r x v,  e_vec = ((v^2 - mu/r) r - (r.v) v)/mu,  v_inf^2 = v^2 - 2 mu/r
!>   S = (1/e) e_hat + (sqrt(e^2-1)/e) (h_hat x e_hat)      incoming asymptote direction
!>   T = S x k / |S x k|,  R = S x T                         k: reference pole (e.g. planet true equator)
!>   B = b (S x h_hat),  b = |h| / v_inf                     from the planet centre to the asymptote
!>   B.T, B.R, theta = atan2(B.R, B.T)
!>   r_p = (mu/v_inf^2) (sqrt(1 + (b v_inf^2/mu)^2) - 1),  i = acos(h_hat . k);  cos i = cos(delta_inf) cos(theta)
!> Inverse (patched-conic targeting): given the incoming v_inf vector, r_p and theta, the periapsis is
!>   e = 1 + r_p v_inf^2/mu,  e_hat = (1/e) S + (sqrt(e^2-1)/e) B_hat,  r = r_p e_hat,
!>   v = sqrt(v_inf^2 + 2 mu/r_p) (h_hat x e_hat),  h_hat = B_hat x S.
module ares_bplane
  use ares_kinds, only: dp
  use ares_constants, only: RAD2DEG, DEG2RAD
  use ares_status
  use ares_vec, only: cross
  implicit none
  private

  type, public :: bplane_t
    real(dp) :: s_hat(3) = 0.0_dp, t_hat(3) = 0.0_dp, r_hat(3) = 0.0_dp, b_vec(3) = 0.0_dp
    real(dp) :: b_dot_t = 0.0_dp, b_dot_r = 0.0_dp, b_mag = 0.0_dp, theta_deg = 0.0_dp
    real(dp) :: vinf = 0.0_dp, rp = 0.0_dp, ecc = 0.0_dp, inc_deg = 0.0_dp
    real(dp) :: dec_inf_deg = 0.0_dp            !< declination of S w.r.t. the reference equator
  end type bplane_t

  public :: bplane_from_state, bplane_periapsis_state, b_from_rp, rp_from_b, bplane_theta_for_inclination

contains

  pure real(dp) function b_from_rp(rp, vinf, mu)
    real(dp), intent(in) :: rp, vinf, mu
    b_from_rp = rp * sqrt(1.0_dp + 2.0_dp*mu/(rp*vinf*vinf))
  end function b_from_rp

  pure real(dp) function rp_from_b(b, vinf, mu)
    real(dp), intent(in) :: b, vinf, mu
    real(dp) :: q
    q = mu / (vinf*vinf)
    rp_from_b = q * (sqrt(1.0_dp + (b/q)**2) - 1.0_dp)
  end function rp_from_b

  !> T, R axes for asymptote s and pole k. stat = ARES_ERR_SINGULAR if s is (anti)parallel to k.
  pure subroutine tr_axes(s, k, t, r, stat)
    real(dp), intent(in) :: s(3), k(3)
    real(dp), intent(out) :: t(3), r(3)
    integer, intent(out) :: stat
    real(dp) :: c(3)
    c = cross(s, k)
    if (norm2(c) < 1.0e-10_dp) then
      t = 0.0_dp; r = 0.0_dp; stat = ARES_ERR_SINGULAR; return
    end if
    t = c / norm2(c)
    r = cross(s, t)
    stat = ARES_OK
  end subroutine tr_axes

  pure subroutine bplane_from_state(r, v, mu, k_pole, bp, stat)
    real(dp), intent(in) :: r(3), v(3), mu, k_pole(3)
    type(bplane_t), intent(out) :: bp
    integer, intent(out) :: stat
    real(dp) :: h(3), hh(3), ev(3), eh(3), rn, v2, k(3)
    rn = norm2(r); v2 = dot_product(v, v)
    if (v2 - 2.0_dp*mu/rn <= 0.0_dp) then
      stat = ARES_ERR_DOMAIN; return            ! not hyperbolic
    end if
    k = k_pole / norm2(k_pole)
    h = cross(r, v); hh = h / norm2(h)
    ev = ((v2 - mu/rn)*r - dot_product(r, v)*v) / mu
    bp%ecc = norm2(ev); eh = ev / bp%ecc
    bp%vinf = sqrt(v2 - 2.0_dp*mu/rn)
    bp%s_hat = eh/bp%ecc + sqrt(bp%ecc**2 - 1.0_dp)/bp%ecc * cross(hh, eh)
    call tr_axes(bp%s_hat, k, bp%t_hat, bp%r_hat, stat)
    if (stat /= ARES_OK) return
    bp%b_mag = norm2(h) / bp%vinf
    bp%b_vec = bp%b_mag * cross(bp%s_hat, hh)
    bp%b_dot_t = dot_product(bp%b_vec, bp%t_hat)
    bp%b_dot_r = dot_product(bp%b_vec, bp%r_hat)
    bp%theta_deg = atan2(bp%b_dot_r, bp%b_dot_t) * RAD2DEG
    bp%rp = rp_from_b(bp%b_mag, bp%vinf, mu)
    bp%inc_deg = acos(max(-1.0_dp, min(1.0_dp, dot_product(hh, k)))) * RAD2DEG
    bp%dec_inf_deg = asin(max(-1.0_dp, min(1.0_dp, dot_product(bp%s_hat, k)))) * RAD2DEG
  end subroutine bplane_from_state

  !> Periapsis state of the approach hyperbola with incoming v_inf vector, periapsis radius rp and
  !> B-plane angle theta (measured from T toward R) about pole k.
  pure subroutine bplane_periapsis_state(vinf_vec, mu, rp, theta_deg, k_pole, rper, vper, stat)
    real(dp), intent(in) :: vinf_vec(3), mu, rp, theta_deg, k_pole(3)
    real(dp), intent(out) :: rper(3), vper(3)
    integer, intent(out) :: stat
    real(dp) :: s(3), t(3), r(3), bh(3), hh(3), eh(3), vinf, e, th
    rper = 0.0_dp; vper = 0.0_dp
    vinf = norm2(vinf_vec)
    if (vinf <= 0.0_dp .or. rp <= 0.0_dp .or. mu <= 0.0_dp) then
      stat = ARES_ERR_INPUT; return
    end if
    s = vinf_vec / vinf
    call tr_axes(s, k_pole / norm2(k_pole), t, r, stat)
    if (stat /= ARES_OK) return
    th = theta_deg * DEG2RAD
    bh = cos(th)*t + sin(th)*r
    hh = cross(bh, s)
    e = 1.0_dp + rp*vinf*vinf/mu
    eh = s/e + sqrt(e*e - 1.0_dp)/e * bh
    rper = rp * eh
    vper = sqrt(vinf*vinf + 2.0_dp*mu/rp) * cross(hh, eh)
  end subroutine bplane_periapsis_state

  !> B-plane angles giving orbit inclination inc_deg about pole k for asymptote declination dec_deg:
  !> cos i = cos(dec) cos(theta)  ->  theta = +/- acos(cos i / cos dec). Unreachable if i < |dec|.
  pure subroutine bplane_theta_for_inclination(inc_deg, dec_deg, theta1, theta2, stat)
    real(dp), intent(in) :: inc_deg, dec_deg
    real(dp), intent(out) :: theta1, theta2
    integer, intent(out) :: stat
    real(dp) :: c
    theta1 = 0.0_dp; theta2 = 0.0_dp
    c = cos(inc_deg*DEG2RAD) / cos(dec_deg*DEG2RAD)
    if (abs(c) > 1.0_dp) then
      stat = ARES_ERR_NO_SOLUTION; return       ! i below the minimum |dec| (or above 180 - |dec|)
    end if
    theta1 = acos(c) * RAD2DEG
    theta2 = -theta1
    stat = ARES_OK
  end subroutine bplane_theta_for_inclination
end module ares_bplane
