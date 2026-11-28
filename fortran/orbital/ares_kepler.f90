!> ARES by NuRichter — two-body (Keplerian) mechanics.
!>
!> Contents
!>  * Stumpff functions C(z), S(z) with series near z = 0.
!>  * Kepler's equation, elliptic and hyperbolic (Newton with safeguarded starts).
!>  * Classical orbital elements <-> Cartesian state (Vallado, "Fundamentals of
!>    Astrodynamics and Applications", 4th ed., 2013, algorithms 9 & 10 — independent
!>    implementation).
!>  * Universal-variable propagation (Bate, Mueller & White 1971; Vallado alg. 8) with
!>    Laguerre-Conway iteration (Conway 1986, Celest. Mech. 39:199) for robustness.
module ares_kepler
  use ares_kinds, only: dp
  use ares_constants, only: PI, TWO_PI
  use ares_vec, only: cross, norm3, wrap_2pi
  use ares_status
  implicit none
  private

  !> Classical orbital elements. Angles in radians. For e >= 1 'a' is negative (hyperbola)
  !> or infinite (parabola); 'p' (semi-latus rectum) is always defined.
  type, public :: coe_t
    real(dp) :: p    = 0.0_dp   !< semi-latus rectum [km]
    real(dp) :: a    = 0.0_dp   !< semi-major axis [km] (huge() for parabola)
    real(dp) :: e    = 0.0_dp   !< eccentricity
    real(dp) :: inc  = 0.0_dp   !< inclination
    real(dp) :: raan = 0.0_dp   !< right ascension / longitude of ascending node
    real(dp) :: argp = 0.0_dp   !< argument of periapsis
    real(dp) :: nu   = 0.0_dp   !< true anomaly
    !> Orbit type flags: 0 elliptical inclined, 1 circular inclined (argp=0, nu=arg. of latitude),
    !> 2 elliptical equatorial (raan=0, argp=longitude of periapsis), 3 circular equatorial
    !> (raan=argp=0, nu=true longitude).
    integer  :: kind = 0
  end type coe_t

  real(dp), parameter :: SMALL_E = 1.0e-11_dp
  real(dp), parameter :: SMALL_I = 1.0e-11_dp

  public :: stumpff_c, stumpff_s, kepler_elliptic, kepler_hyperbolic
  public :: coe_to_rv, rv_to_coe, propagate_universal, specific_energy

contains

  pure elemental function stumpff_c(z) result(c)
    real(dp), intent(in) :: z
    real(dp) :: c, sz
    if (z > 1.0e-3_dp) then
      sz = sqrt(z)
      c = (1.0_dp - cos(sz)) / z
    else if (z < -1.0e-3_dp) then
      sz = sqrt(-z)
      c = (cosh(sz) - 1.0_dp) / (-z)
    else
      ! 1/2 - z/24 + z^2/720 - z^3/40320 + z^4/3628800 (truncation < 1e-19 for |z|<=1e-3)
      c = 0.5_dp + z*(-1.0_dp/24.0_dp + z*(1.0_dp/720.0_dp + z*(-1.0_dp/40320.0_dp &
          + z/3628800.0_dp)))
    end if
  end function stumpff_c

  pure elemental function stumpff_s(z) result(s)
    real(dp), intent(in) :: z
    real(dp) :: s, sz
    if (z > 1.0e-3_dp) then
      sz = sqrt(z)
      s = (sz - sin(sz)) / (sz*sz*sz)
    else if (z < -1.0e-3_dp) then
      sz = sqrt(-z)
      s = (sinh(sz) - sz) / (sz*sz*sz)
    else
      s = 1.0_dp/6.0_dp + z*(-1.0_dp/120.0_dp + z*(1.0_dp/5040.0_dp + z*(-1.0_dp/362880.0_dp &
          + z/39916800.0_dp)))
    end if
  end function stumpff_s

  !> Solve M = E - e sin E for 0 <= e < 1. Returns E with the same 2*pi branch as M.
  pure subroutine kepler_elliptic(m, e, ea, stat)
    real(dp), intent(in) :: m, e
    real(dp), intent(out) :: ea
    integer, intent(out) :: stat
    real(dp) :: mm, f, fp, de, k
    integer :: it
    if (e < 0.0_dp .or. e >= 1.0_dp) then
      ea = 0.0_dp; stat = ARES_ERR_INPUT; return
    end if
    k = m - modulo(m + PI, TWO_PI) + PI   ! multiple of 2pi removed
    mm = m - k                              ! mm in [-pi, pi)
    ! Danby (1988) starting value E0 = M + 0.85 e sign(sin M): bounded iteration count for all e < 1.
    ea = mm + 0.85_dp*e*sign(1.0_dp, sin(mm))
    if (mm == 0.0_dp) ea = 0.0_dp
    stat = ARES_ERR_CONVERGENCE
    do it = 1, 50
      f  = ea - e*sin(ea) - mm
      fp = 1.0_dp - e*cos(ea)
      ! Converged when the residual is at the rounding floor of its terms (handles ulp-level
      ! oscillation of the step at high e).
      if (abs(f) <= 2.0_dp*epsilon(1.0_dp)*(abs(ea) + e*abs(sin(ea)) + abs(mm))) then
        stat = ARES_OK
        exit
      end if
      de = -f / fp
      ! Halley correction for faster, safer convergence at high e
      de = -f / (fp + 0.5_dp*de*e*sin(ea))
      ea = ea + de
      if (abs(de) <= 4.0_dp*epsilon(1.0_dp)*max(1.0_dp, abs(ea))) then
        stat = ARES_OK
        exit
      end if
    end do
    ea = ea + k
  end subroutine kepler_elliptic

  !> Solve M = e sinh H - H for e > 1.
  pure subroutine kepler_hyperbolic(m, e, h, stat)
    real(dp), intent(in) :: m, e
    real(dp), intent(out) :: h
    integer, intent(out) :: stat
    real(dp) :: f, fp, dh
    integer :: it
    if (e <= 1.0_dp) then
      h = 0.0_dp; stat = ARES_ERR_INPUT; return
    end if
    ! Start: asinh-based guess, good for all M (asymptotically H ~ asinh(M/e))
    h = asinh(m / e)
    if (abs(m) < 1.0_dp .and. e < 1.6_dp) h = m / (e - 1.0_dp) * 0.5_dp + h * 0.5_dp
    stat = ARES_ERR_CONVERGENCE
    do it = 1, 100
      f  = e*sinh(h) - h - m
      fp = e*cosh(h) - 1.0_dp
      dh = -f / fp
      dh = -f / (fp + 0.5_dp*dh*e*sinh(h))
      h = h + dh
      if (abs(dh) <= 4.0_dp*epsilon(1.0_dp)*max(1.0_dp, abs(h))) then
        stat = ARES_OK
        exit
      end if
    end do
  end subroutine kepler_hyperbolic

  pure function specific_energy(r, v, mu) result(eps)
    real(dp), intent(in) :: r(3), v(3), mu
    real(dp) :: eps
    eps = 0.5_dp*dot_product(v, v) - mu / norm3(r)
  end function specific_energy

  !> Classical elements -> inertial state. Uses p, e, inc, raan, argp, nu.
  pure subroutine coe_to_rv(el, mu, r, v, stat)
    type(coe_t), intent(in) :: el
    real(dp), intent(in) :: mu
    real(dp), intent(out) :: r(3), v(3)
    integer, intent(out) :: stat
    real(dp) :: rpf(3), vpf(3), cn, sn, rr, sp, q(3,3)
    real(dp) :: co, so, cw, sw, ci, si
    r = 0.0_dp; v = 0.0_dp
    if (el%p <= 0.0_dp .or. el%e < 0.0_dp .or. mu <= 0.0_dp) then
      stat = ARES_ERR_INPUT; return
    end if
    cn = cos(el%nu); sn = sin(el%nu)
    if (1.0_dp + el%e*cn <= 0.0_dp) then   ! beyond hyperbolic asymptote
      stat = ARES_ERR_DOMAIN; return
    end if
    rr = el%p / (1.0_dp + el%e*cn)
    sp = sqrt(mu / el%p)
    rpf = [rr*cn, rr*sn, 0.0_dp]
    vpf = [-sp*sn, sp*(el%e + cn), 0.0_dp]
    co = cos(el%raan); so = sin(el%raan)
    cw = cos(el%argp); sw = sin(el%argp)
    ci = cos(el%inc);  si = sin(el%inc)
    ! Perifocal -> inertial: R3(-raan) R1(-inc) R3(-argp)
    q(1,1) =  co*cw - so*sw*ci; q(1,2) = -co*sw - so*cw*ci; q(1,3) =  so*si
    q(2,1) =  so*cw + co*sw*ci; q(2,2) = -so*sw + co*cw*ci; q(2,3) = -co*si
    q(3,1) =  sw*si;            q(3,2) =  cw*si;            q(3,3) =  ci
    r = matmul(q, rpf)
    v = matmul(q, vpf)
    stat = ARES_OK
  end subroutine coe_to_rv

  !> Inertial state -> classical elements, with special-case handling (see coe_t%kind).
  pure subroutine rv_to_coe(r, v, mu, el, stat)
    real(dp), intent(in) :: r(3), v(3), mu
    type(coe_t), intent(out) :: el
    integer, intent(out) :: stat
    real(dp) :: h(3), n(3), ev(3), rm, vm, hm, nm, rdv, en
    rm = norm3(r); vm = norm3(v)
    h = cross(r, v); hm = norm3(h)
    if (rm <= 0.0_dp .or. mu <= 0.0_dp .or. hm <= 1.0e-12_dp*rm*vm) then
      stat = ARES_ERR_SINGULAR   ! rectilinear or degenerate
      return
    end if
    n = [-h(2), h(1), 0.0_dp]; nm = norm3(n)
    rdv = dot_product(r, v)
    ev = ((vm*vm - mu/rm)*r - rdv*v) / mu
    el%e = norm3(ev)
    el%p = hm*hm / mu
    en = 0.5_dp*vm*vm - mu/rm
    if (abs(el%e - 1.0_dp) > 1.0e-12_dp) then
      el%a = -mu / (2.0_dp*en)
    else
      el%a = huge(1.0_dp)
    end if
    el%inc = acos(max(-1.0_dp, min(1.0_dp, h(3)/hm)))

    if (nm > SMALL_I*hm) then
      el%raan = acos(max(-1.0_dp, min(1.0_dp, n(1)/nm)))
      if (n(2) < 0.0_dp) el%raan = TWO_PI - el%raan
    else
      el%raan = 0.0_dp
    end if

    if (el%e > SMALL_E .and. nm > SMALL_I*hm) then
      el%kind = 0
      el%argp = acos(max(-1.0_dp, min(1.0_dp, dot_product(n, ev)/(nm*el%e))))
      if (ev(3) < 0.0_dp) el%argp = TWO_PI - el%argp
      el%nu = acos(max(-1.0_dp, min(1.0_dp, dot_product(ev, r)/(el%e*rm))))
      if (rdv < 0.0_dp) el%nu = TWO_PI - el%nu
    else if (el%e <= SMALL_E .and. nm > SMALL_I*hm) then
      el%kind = 1   ! circular inclined: nu := argument of latitude
      el%argp = 0.0_dp
      el%nu = acos(max(-1.0_dp, min(1.0_dp, dot_product(n, r)/(nm*rm))))
      if (r(3) < 0.0_dp) el%nu = TWO_PI - el%nu
    else if (el%e > SMALL_E) then
      el%kind = 2   ! elliptical equatorial: argp := longitude of periapsis
      el%argp = atan2(ev(2), ev(1))
      if (h(3) < 0.0_dp) el%argp = -el%argp
      el%argp = wrap_2pi(el%argp)
      el%nu = acos(max(-1.0_dp, min(1.0_dp, dot_product(ev, r)/(el%e*rm))))
      if (rdv < 0.0_dp) el%nu = TWO_PI - el%nu
    else
      el%kind = 3   ! circular equatorial: nu := true longitude
      el%argp = 0.0_dp
      el%nu = atan2(r(2), r(1))
      if (h(3) < 0.0_dp) el%nu = -el%nu
      el%nu = wrap_2pi(el%nu)
    end if
    stat = ARES_OK
  end subroutine rv_to_coe

  !> Propagate a two-body state by dt [s] (any sign) using universal variables.
  !> Handles elliptic, parabolic and hyperbolic orbits.
  !> Conditioning: for hyperbolic arcs the Lagrange f, g coefficients cancel terms growing like
  !> exp(sqrt(-z)), z = alpha*chi^2, amplifying rounding by roughly that factor. When the converged
  !> -z exceeds Z_SPLIT the arc is split in two halves recursively (max depth 30), which bounds
  !> the amplification near exp(8) ~ 3e3 per segment. Found by the ARES scenario battery
  !> (extreme-hyperbolic category), see docs/VALIDATION_PROTOCOL.md.
  pure subroutine propagate_universal(r0, v0, dt, mu, r, v, stat, iters)
    real(dp), intent(in) :: r0(3), v0(3), dt, mu
    real(dp), intent(out) :: r(3), v(3)
    integer, intent(out) :: stat
    integer, intent(out), optional :: iters
    integer :: n1
    call split_propagate(r0, v0, dt, mu, r, v, stat, n1, 0)
    if (present(iters)) iters = n1
  end subroutine propagate_universal

  pure recursive subroutine split_propagate(r0, v0, dt, mu, r, v, stat, iters, depth)
    real(dp), intent(in) :: r0(3), v0(3), dt, mu
    real(dp), intent(out) :: r(3), v(3)
    integer, intent(out) :: stat, iters
    integer, intent(in) :: depth
    real(dp), parameter :: Z_SPLIT = 64.0_dp
    real(dp) :: zf, rh(3), vh(3)
    integer :: n1, n2
    call universal_kernel(r0, v0, dt, mu, r, v, stat, iters, zf)
    ! Split on poor conditioning, or on non-convergence (which arises from the same large |z|).
    if (depth < 30 .and. ((stat == ARES_OK .and. zf < -Z_SPLIT) .or. stat == ARES_ERR_CONVERGENCE)) then
      call split_propagate(r0, v0, 0.5_dp*dt, mu, rh, vh, stat, n1, depth + 1)
      if (stat /= ARES_OK) return
      call split_propagate(rh, vh, dt - 0.5_dp*dt, mu, r, v, stat, n2, depth + 1)
      iters = iters + n1 + n2
    end if
  end subroutine split_propagate

  pure subroutine universal_kernel(r0, v0, dt, mu, r, v, stat, iters, zfinal)
    real(dp), intent(in) :: r0(3), v0(3), dt, mu
    real(dp), intent(out) :: r(3), v(3)
    integer, intent(out) :: stat
    integer, intent(out) :: iters
    real(dp), intent(out) :: zfinal
    real(dp) :: r0m, v0m, vr0, alpha, sqmu, chi, z, c, s, f, fp, fpp, dchi, dtt
    real(dp) :: ff, gg, fdot, gdot, rm, period, a, disc, denom, t1, t2, t3, fscale
    integer :: it
    real(dp), parameter :: NLAG = 5.0_dp

    r = r0; v = v0
    iters = 0
    zfinal = 0.0_dp
    if (mu <= 0.0_dp) then
      stat = ARES_ERR_INPUT; return
    end if
    if (dt == 0.0_dp) then
      stat = ARES_OK; return
    end if
    r0m = norm3(r0); v0m = norm3(v0)
    if (r0m <= 0.0_dp) then
      stat = ARES_ERR_INPUT; return
    end if
    sqmu = sqrt(mu)
    vr0 = dot_product(r0, v0) / r0m
    alpha = 2.0_dp/r0m - v0m*v0m/mu      ! 1/a
    dtt = dt

    ! Initial guess (Vallado alg. 8)
    if (alpha > 1.0e-12_dp) then
      period = TWO_PI / (sqrt(alpha)**3 * sqmu)
      dtt = dt - period * aint(dt / period)      ! reduce whole revolutions
      chi = sqmu * dtt * alpha
    else if (alpha < -1.0e-12_dp) then
      a = 1.0_dp / alpha
      denom = dot_product(r0, v0) + sign(1.0_dp, dtt)*sqrt(-mu*a)*(1.0_dp - r0m*alpha)
      if (denom /= 0.0_dp .and. (-2.0_dp*mu*alpha*dtt) / denom > 0.0_dp) then
        chi = sign(1.0_dp, dtt) * sqrt(-a) * log((-2.0_dp*mu*alpha*dtt) / denom)
      else
        chi = sqmu * dtt / r0m          ! Vallado guess undefined: fall back to near-field guess
      end if
      if (.not. (abs(chi) < huge(1.0_dp))) chi = sqmu * dtt / r0m
    else
      chi = sqmu * dtt / r0m
    end if

    stat = ARES_ERR_CONVERGENCE
    do it = 1, 200
      z = alpha*chi*chi
      c = stumpff_c(z); s = stumpff_s(z)
      t1 = r0m*vr0/sqmu*chi*chi*c
      t2 = (1.0_dp - alpha*r0m)*chi**3*s
      t3 = r0m*chi
      f   = t1 + t2 + t3 - sqmu*dtt
      fp  = r0m*vr0/sqmu*chi*(1.0_dp - z*s) + (1.0_dp - alpha*r0m)*chi*chi*c + r0m
      fpp = r0m*vr0/sqmu*(1.0_dp - z*c) + (1.0_dp - alpha*r0m)*chi*(1.0_dp - z*s)
      ! Rounding noise of f is ~eps*fscale, so the smallest meaningful step is ~eps*fscale/f'.
      ! Stop when the step is below max(relative tolerance, that noise floor). Far from the root
      ! the step itself is large, so this cannot accept a wrong chi (unlike a residual test).
      fscale = abs(t1) + abs(t2) + abs(t3) + abs(sqmu*dtt)
      ! Laguerre-Conway step (n = 5)
      disc = abs((NLAG - 1.0_dp)**2*fp*fp - NLAG*(NLAG - 1.0_dp)*f*fpp)
      dchi = NLAG*f / (fp + sign(sqrt(disc), fp))
      chi = chi - dchi
      iters = it
      if (.not. (abs(chi) < huge(1.0_dp))) exit          ! NaN / overflow guard
      if (abs(dchi) <= max(1.0e-13_dp*max(1.0_dp, abs(chi)), 16.0_dp*epsilon(1.0_dp)*fscale/abs(fp))) then
        stat = ARES_OK
        exit
      end if
    end do
    if (stat /= ARES_OK) return

    z = alpha*chi*chi
    c = stumpff_c(z); s = stumpff_s(z)
    ff = 1.0_dp - chi*chi/r0m*c
    gg = dtt - chi**3/sqmu*s
    r = ff*r0 + gg*v0
    rm = norm3(r)
    fdot = sqmu/(rm*r0m)*(alpha*chi**3*s - chi)
    gdot = 1.0_dp - chi*chi/rm*c
    v = fdot*r0 + gdot*v0
    zfinal = z
  end subroutine universal_kernel
end module ares_kepler
