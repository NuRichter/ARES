!> ARES by NuRichter — Lambert's problem.
!>
!> Algorithm: D. Izzo, "Revisiting Lambert's problem", Celestial Mechanics and Dynamical
!> Astronomy 121 (2015) 1-15, doi:10.1007/s10569-014-9587-y.
!> Independent Fortran implementation written from the paper. The single-revolution
!> initial-guess formulas match those of the author's reference implementation in ESA pykep
!> (mathematical formulas only; no source code copied) — see docs/adr/ADR-004.
!>
!> Notation: lambda (ll), non-dimensional time T, variable x, y = sqrt(1 - ll^2 (1 - x^2)).
module ares_lambert
  use ares_kinds, only: dp
  use ares_constants, only: PI
  use ares_vec, only: cross, norm3
  use ares_status
  implicit none
  private

  public :: lambert_izzo, lambert_max_revs

  integer, parameter :: MAXIT = 50
  real(dp), parameter :: TOL_X = 1.0e-13_dp

contains

  !> Solve Lambert's problem.
  !>  mu        gravitational parameter [km^3/s^2]
  !>  r1, r2    position vectors [km]
  !>  tof       time of flight [s] (> 0)
  !>  nrev      number of complete revolutions (0 = direct transfer)
  !>  prograde  .true.: transfer angular momentum has +z component (counter-clockwise seen from +z)
  !>  lowpath   for nrev > 0: .true. starts from the right-branch guess x0r (larger x, x > x_Tmin),
  !>            .false. from the left-branch guess x0l. Ignored for nrev = 0.
  !>  v1, v2    terminal velocities [km/s]
  !>  stat      ARES_OK or error code
  !>  iters     optional Householder iterations used
  pure subroutine lambert_izzo(mu, r1, r2, tof, nrev, prograde, lowpath, v1, v2, stat, iters)
    real(dp), intent(in) :: mu, r1(3), r2(3), tof
    integer, intent(in) :: nrev
    logical, intent(in) :: prograde, lowpath
    real(dp), intent(out) :: v1(3), v2(3)
    integer, intent(out) :: stat
    integer, intent(out), optional :: iters
    real(dp) :: c(3), cn, r1n, r2n, s, ir1(3), ir2(3), ih(3), it1(3), it2(3), hn
    real(dp) :: ll, t, x, y, gam, rho, sig, vr1, vr2, vt1, vt2
    integer :: nit

    v1 = 0.0_dp; v2 = 0.0_dp
    if (present(iters)) iters = 0
    if (mu <= 0.0_dp .or. tof <= 0.0_dp .or. nrev < 0) then
      stat = ARES_ERR_INPUT; return
    end if
    r1n = norm3(r1); r2n = norm3(r2)
    if (r1n <= 0.0_dp .or. r2n <= 0.0_dp) then
      stat = ARES_ERR_INPUT; return
    end if
    c = r2 - r1
    cn = norm3(c)
    s = 0.5_dp*(r1n + r2n + cn)
    ir1 = r1 / r1n
    ir2 = r2 / r2n
    ih = cross(ir1, ir2)
    hn = norm3(ih)
    if (hn < 1.0e-12_dp) then
      ! Transfer angle 0 or 180 deg: transfer plane undefined.
      stat = ARES_ERR_SINGULAR; return
    end if
    ih = ih / hn
    ll = sqrt(max(0.0_dp, 1.0_dp - min(1.0_dp, cn/s)))
    if (ih(3) < 0.0_dp) then
      ll = -ll
      it1 = cross(ir1, ih)
      it2 = cross(ir2, ih)
    else
      it1 = cross(ih, ir1)
      it2 = cross(ih, ir2)
    end if
    if (.not. prograde) then
      ll = -ll
      it1 = -it1
      it2 = -it2
    end if

    t = sqrt(2.0_dp*mu/s**3) * tof
    call find_xy(ll, t, nrev, lowpath, x, y, nit, stat)
    if (present(iters)) iters = nit
    if (stat /= ARES_OK) return

    gam = sqrt(mu*s/2.0_dp)
    rho = (r1n - r2n) / cn
    sig = sqrt(max(0.0_dp, 1.0_dp - rho*rho))
    vr1 =  gam*((ll*y - x) - rho*(ll*y + x)) / r1n
    vr2 = -gam*((ll*y - x) + rho*(ll*y + x)) / r2n
    vt1 =  gam*sig*(y + ll*x) / r1n
    vt2 =  gam*sig*(y + ll*x) / r2n
    v1 = vr1*ir1 + vt1*it1
    v2 = vr2*ir2 + vt2*it2
    stat = ARES_OK
  end subroutine lambert_izzo

  !> Maximum number of complete revolutions feasible for given geometry, tof and direction.
  !> Uses the same signed lambda as lambert_izzo (sign depends on transfer direction).
  pure function lambert_max_revs(mu, r1, r2, tof, prograde) result(mmax)
    real(dp), intent(in) :: mu, r1(3), r2(3), tof
    logical, intent(in), optional :: prograde
    integer :: mmax
    real(dp) :: cn, s, ll, t, t00, xm, tmin, ih(3)
    integer :: st
    logical :: pro
    pro = .true.
    if (present(prograde)) pro = prograde
    cn = norm3(r2 - r1)
    s = 0.5_dp*(norm3(r1) + norm3(r2) + cn)
    ll = sqrt(max(0.0_dp, 1.0_dp - min(1.0_dp, cn/s)))
    ih = cross(r1, r2)
    if (ih(3) < 0.0_dp) ll = -ll
    if (.not. pro) ll = -ll
    t = sqrt(2.0_dp*mu/s**3) * tof
    mmax = int(t / PI)
    t00 = acos(ll) + ll*sqrt(1.0_dp - ll*ll)
    if (mmax > 0 .and. t < t00 + mmax*PI) then
      call compute_tmin(ll, mmax, xm, tmin, st)
      if (st == ARES_OK .and. t < tmin) mmax = mmax - 1
    end if
  end function lambert_max_revs

  pure subroutine find_xy(ll, t, m, lowpath, x, y, nit, stat)
    real(dp), intent(in) :: ll, t
    integer, intent(in) :: m
    logical, intent(in) :: lowpath
    real(dp), intent(out) :: x, y
    integer, intent(out) :: nit, stat
    integer :: mmax
    real(dp) :: t00, xm, tmin, x0

    x = 0.0_dp; y = 0.0_dp; nit = 0
    if (abs(ll) >= 1.0_dp) then
      stat = ARES_ERR_INPUT; return
    end if
    mmax = int(t / PI)
    t00 = acos(ll) + ll*sqrt(1.0_dp - ll*ll)
    if (mmax > 0 .and. t < t00 + mmax*PI) then
      call compute_tmin(ll, mmax, xm, tmin, stat)
      if (stat /= ARES_OK) return
      if (t < tmin) mmax = mmax - 1
    end if
    if (m > mmax) then
      stat = ARES_ERR_NO_SOLUTION; return
    end if
    x0 = initial_guess(t, ll, m, lowpath)
    call householder(x0, t, ll, m, x, nit, stat)
    if (stat /= ARES_OK) return
    y = compute_y(x, ll)
  end subroutine find_xy

  pure real(dp) function compute_y(x, ll)
    real(dp), intent(in) :: x, ll
    compute_y = sqrt(max(0.0_dp, 1.0_dp - ll*ll*(1.0_dp - x*x)))
  end function compute_y

  pure real(dp) function compute_psi(x, y, ll)
    real(dp), intent(in) :: x, y, ll
    if (x >= -1.0_dp .and. x < 1.0_dp) then
      compute_psi = acos(max(-1.0_dp, min(1.0_dp, x*y + ll*(1.0_dp - x*x))))
    else if (x > 1.0_dp) then
      compute_psi = asinh((y - x*ll)*sqrt(x*x - 1.0_dp))
    else
      compute_psi = 0.0_dp
    end if
  end function compute_psi

  !> Gauss hypergeometric 2F1(3, 1; 5/2; z) by series (|z| < 1 in the region used).
  pure real(dp) function hyp2f1b(z)
    real(dp), intent(in) :: z
    real(dp) :: res, term, res_old
    integer :: i
    if (z >= 1.0_dp) then
      hyp2f1b = huge(1.0_dp); return
    end if
    res = 1.0_dp; term = 1.0_dp
    do i = 0, 1000
      term = term * (3.0_dp + i)*(1.0_dp + i) / (2.5_dp + i) * z / (i + 1.0_dp)
      res_old = res
      res = res + term
      if (res_old == res) exit
    end do
    hyp2f1b = res
  end function hyp2f1b

  !> Non-dimensional time of flight T(x) minus t0 (Izzo 2015 eqs. 18, 20 and series near x=1).
  pure real(dp) function tof_equation_y(x, y, t0, ll, m)
    real(dp), intent(in) :: x, y, t0, ll
    integer, intent(in) :: m
    real(dp) :: eta, s1, q, psi, tt
    if (m == 0 .and. x > sqrt(0.6_dp) .and. x < sqrt(1.4_dp)) then
      eta = y - ll*x
      s1 = 0.5_dp*(1.0_dp - ll - x*eta)
      q = 4.0_dp/3.0_dp * hyp2f1b(s1)
      tt = 0.5_dp*(eta**3*q + 4.0_dp*ll*eta)
    else
      psi = compute_psi(x, y, ll)
      tt = ((psi + m*PI)/sqrt(abs(1.0_dp - x*x)) - x + ll*y) / (1.0_dp - x*x)
    end if
    tof_equation_y = tt - t0
  end function tof_equation_y

  pure real(dp) function dtdx(x, y, t, ll)
    real(dp), intent(in) :: x, y, t, ll
    dtdx = (3.0_dp*t*x - 2.0_dp + 2.0_dp*ll**3*x/y) / (1.0_dp - x*x)
  end function dtdx

  pure real(dp) function d2tdx2(x, y, t, dt, ll)
    real(dp), intent(in) :: x, y, t, dt, ll
    d2tdx2 = (3.0_dp*t + 5.0_dp*x*dt + 2.0_dp*(1.0_dp - ll*ll)*ll**3/y**3) / (1.0_dp - x*x)
  end function d2tdx2

  pure real(dp) function d3tdx3(x, y, dt, ddt, ll)
    real(dp), intent(in) :: x, y, dt, ddt, ll
    d3tdx3 = (7.0_dp*x*ddt + 8.0_dp*dt - 6.0_dp*(1.0_dp - ll*ll)*ll**5*x/y**5) / (1.0_dp - x*x)
  end function d3tdx3

  !> Minimum non-dimensional time for m revolutions (Halley iteration on dT/dx = 0).
  pure subroutine compute_tmin(ll, m, xm, tmin, stat)
    real(dp), intent(in) :: ll
    integer, intent(in) :: m
    real(dp), intent(out) :: xm, tmin
    integer, intent(out) :: stat
    real(dp) :: x, y, t, d1, d2, d3, xn
    integer :: it
    stat = ARES_OK
    if (ll == 1.0_dp) then
      xm = 0.0_dp
      tmin = tof_equation_y(xm, compute_y(xm, ll), 0.0_dp, ll, m)
      return
    end if
    if (m == 0) then
      xm = huge(1.0_dp); tmin = 0.0_dp
      return
    end if
    x = 0.1_dp
    stat = ARES_ERR_CONVERGENCE
    do it = 1, MAXIT
      y = compute_y(x, ll)
      t = tof_equation_y(x, y, 0.0_dp, ll, m)
      d1 = dtdx(x, y, t, ll)
      d2 = d2tdx2(x, y, t, d1, ll)
      d3 = d3tdx3(x, y, d1, d2, ll)
      if (d2 == 0.0_dp) exit
      xn = x - 2.0_dp*d1*d2 / (2.0_dp*d2*d2 - d1*d3)
      if (abs(xn - x) < TOL_X) then
        x = xn
        stat = ARES_OK
        exit
      end if
      x = xn
    end do
    xm = x
    tmin = tof_equation_y(xm, compute_y(xm, ll), 0.0_dp, ll, m)
  end subroutine compute_tmin

  pure real(dp) function initial_guess(t, ll, m, lowpath)
    real(dp), intent(in) :: t, ll
    integer, intent(in) :: m
    logical, intent(in) :: lowpath
    real(dp) :: t0, t1, tmp, x0l, x0r
    if (m == 0) then
      t0 = acos(ll) + ll*sqrt(1.0_dp - ll*ll)          ! T(x=0), Izzo eq. 19
      t1 = 2.0_dp*(1.0_dp - ll**3) / 3.0_dp              ! T(x=1), Izzo eq. 21
      if (t >= t0) then
        initial_guess = -(t - t0) / (t - t0 + 4.0_dp)
      else if (t <= t1) then
        initial_guess = t1*(t1 - t) / (0.4_dp*(1.0_dp - ll**5)*t) + 1.0_dp
      else
        initial_guess = (t/t0)**(log(2.0_dp)/log(t1/t0)) - 1.0_dp
      end if
    else
      tmp = ((m*PI + PI) / (8.0_dp*t))**(2.0_dp/3.0_dp)
      x0l = (tmp - 1.0_dp) / (tmp + 1.0_dp)
      tmp = ((8.0_dp*t) / (m*PI))**(2.0_dp/3.0_dp)
      x0r = (tmp - 1.0_dp) / (tmp + 1.0_dp)
      if (lowpath) then
        initial_guess = x0r
      else
        initial_guess = x0l
      end if
    end if
  end function initial_guess

  !> Householder (3rd-order) iteration on T(x) - t0 = 0.
  pure subroutine householder(x0, t0, ll, m, x, nit, stat)
    real(dp), intent(in) :: x0, t0, ll
    integer, intent(in) :: m
    real(dp), intent(out) :: x
    integer, intent(out) :: nit, stat
    real(dp) :: p0, p, y, fv, t, d1, d2, d3
    integer :: it
    p0 = x0
    stat = ARES_ERR_CONVERGENCE
    nit = 0
    x = p0
    do it = 1, MAXIT
      y = compute_y(p0, ll)
      fv = tof_equation_y(p0, y, t0, ll, m)
      t = fv + t0
      d1 = dtdx(p0, y, t, ll)
      d2 = d2tdx2(p0, y, t, d1, ll)
      d3 = d3tdx3(p0, y, d1, d2, ll)
      p = p0 - fv*((d1*d1 - fv*d2/2.0_dp) / (d1*(d1*d1 - fv*d2) + d3*fv*fv/6.0_dp))
      nit = it
      if (.not. (abs(p) < huge(1.0_dp))) exit   ! NaN/Inf guard
      if (abs(p - p0) < TOL_X*max(1.0_dp, abs(p0))) then
        x = p
        stat = ARES_OK
        return
      end if
      p0 = p
    end do
    x = p0
  end subroutine householder
end module ares_lambert
