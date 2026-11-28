!> ARES by NuRichter — explicit Runge-Kutta ODE integrators.
!>
!> Methods
!>   ODE_RK4    classical 4th-order, fixed step (reference / teaching / regression baseline)
!>   ODE_DP54   Dormand-Prince 5(4), adaptive, FSAL
!>   ODE_DOP853 Hairer's 8(5,3), adaptive, FSAL
!> Step-size control and the DOP853 combined 5th/3rd-order error norm follow Hairer, Norsett &
!> Wanner (1993) §II.4 and §II.10, in the same form as SciPy's solve_ivp so results can be
!> cross-checked against SciPy (tests/scientific_validation).
!>
!> Usage: extend ode_system_t, implement rhs(), call ode_integrate().
module ares_ode
  use ares_kinds, only: dp
  use ares_status
  use ares_rk_tableaux
  implicit none
  private

  integer, parameter, public :: ODE_RK4 = 1, ODE_DP54 = 2, ODE_DOP853 = 3

  type, abstract, public :: ode_system_t
  contains
    procedure(rhs_iface), deferred :: rhs
  end type ode_system_t

  abstract interface
    subroutine rhs_iface(self, t, y, dydt)
      import :: ode_system_t, dp
      class(ode_system_t), intent(inout) :: self
      real(dp), intent(in) :: t
      real(dp), intent(in) :: y(:)
      real(dp), intent(out) :: dydt(:)
    end subroutine rhs_iface
  end interface

  type, public :: ode_options_t
    integer  :: method = ODE_DOP853
    real(dp) :: rtol = 1.0e-10_dp
    real(dp) :: atol = 1.0e-10_dp
    real(dp) :: h0 = 0.0_dp          !< initial step [time units]; 0 = automatic
    real(dp) :: hmax = huge(1.0_dp)
    integer  :: max_steps = 10000000
    integer  :: rk4_steps = 1000     !< number of fixed steps for ODE_RK4
  end type ode_options_t

  type, public :: ode_stats_t
    integer :: nfev = 0
    integer :: naccept = 0
    integer :: nreject = 0
  end type ode_stats_t

  !> Optional record of accepted steps (t, y).
  type, public :: ode_track_t
    integer :: n = 0
    real(dp), allocatable :: t(:)
    real(dp), allocatable :: y(:,:)
  contains
    procedure :: push => track_push
    procedure :: clear => track_clear
  end type ode_track_t

  real(dp), parameter :: SAFETY = 0.9_dp, MIN_FACTOR = 0.2_dp, MAX_FACTOR = 10.0_dp

  public :: ode_integrate

contains

  subroutine track_clear(self)
    class(ode_track_t), intent(inout) :: self
    self%n = 0
    if (allocated(self%t)) deallocate(self%t)
    if (allocated(self%y)) deallocate(self%y)
  end subroutine track_clear

  subroutine track_push(self, t, y)
    class(ode_track_t), intent(inout) :: self
    real(dp), intent(in) :: t, y(:)
    real(dp), allocatable :: tt(:), yy(:,:)
    integer :: cap
    if (.not. allocated(self%t)) then
      allocate(self%t(256), self%y(size(y), 256))
      self%n = 0
    end if
    cap = size(self%t)
    if (self%n == cap) then
      allocate(tt(2*cap), yy(size(y), 2*cap))
      tt(1:cap) = self%t; yy(:, 1:cap) = self%y
      call move_alloc(tt, self%t); call move_alloc(yy, self%y)
    end if
    self%n = self%n + 1
    self%t(self%n) = t
    self%y(:, self%n) = y
  end subroutine track_push

  !> Integrate dy/dt = f(t, y) from t0 to t1 (t1 < t0 allowed).
  subroutine ode_integrate(sys, t0, y0, t1, opts, y1, stats, stat, track)
    class(ode_system_t), intent(inout) :: sys
    real(dp), intent(in) :: t0, t1
    real(dp), intent(in) :: y0(:)
    type(ode_options_t), intent(in) :: opts
    real(dp), intent(out) :: y1(:)
    type(ode_stats_t), intent(out) :: stats
    integer, intent(out) :: stat
    type(ode_track_t), intent(inout), optional :: track

    if (size(y1) /= size(y0)) then
      stat = ARES_ERR_INPUT; return
    end if
    stats = ode_stats_t()
    if (present(track)) then
      call track%clear()
      call track%push(t0, y0)
    end if
    if (t1 == t0) then
      y1 = y0; stat = ARES_OK; return
    end if
    select case (opts%method)
    case (ODE_RK4)
      call integrate_rk4(sys, t0, y0, t1, opts, y1, stats, stat, track)
    case (ODE_DP54, ODE_DOP853)
      if (opts%rtol <= 0.0_dp .or. opts%atol < 0.0_dp) then
        stat = ARES_ERR_INPUT; return
      end if
      call integrate_adaptive(sys, t0, y0, t1, opts, y1, stats, stat, track)
    case default
      stat = ARES_ERR_INPUT
    end select
  end subroutine ode_integrate

  subroutine integrate_rk4(sys, t0, y0, t1, opts, y1, stats, stat, track)
    class(ode_system_t), intent(inout) :: sys
    real(dp), intent(in) :: t0, t1, y0(:)
    type(ode_options_t), intent(in) :: opts
    real(dp), intent(out) :: y1(:)
    type(ode_stats_t), intent(inout) :: stats
    integer, intent(out) :: stat
    type(ode_track_t), intent(inout), optional :: track
    real(dp) :: h, t, k1(size(y0)), k2(size(y0)), k3(size(y0)), k4(size(y0)), y(size(y0))
    integer :: i
    if (opts%rk4_steps < 1) then
      stat = ARES_ERR_INPUT; return
    end if
    h = (t1 - t0) / real(opts%rk4_steps, dp)
    y = y0
    do i = 1, opts%rk4_steps
      t = t0 + (i - 1)*h
      call sys%rhs(t, y, k1)
      call sys%rhs(t + 0.5_dp*h, y + 0.5_dp*h*k1, k2)
      call sys%rhs(t + 0.5_dp*h, y + 0.5_dp*h*k2, k3)
      call sys%rhs(t + h, y + h*k3, k4)
      y = y + h/6.0_dp*(k1 + 2.0_dp*k2 + 2.0_dp*k3 + k4)
      stats%nfev = stats%nfev + 4
      stats%naccept = stats%naccept + 1
      if (present(track)) call track%push(t0 + i*h, y)
    end do
    y1 = y
    stat = ARES_OK
  end subroutine integrate_rk4

  pure real(dp) function rms_norm(x)
    real(dp), intent(in) :: x(:)
    rms_norm = norm2(x) / sqrt(real(size(x), dp))
  end function rms_norm

  subroutine integrate_adaptive(sys, t0, y0, t1, opts, y1, stats, stat, track)
    class(ode_system_t), intent(inout) :: sys
    real(dp), intent(in) :: t0, t1, y0(:)
    type(ode_options_t), intent(in) :: opts
    real(dp), intent(out) :: y1(:)
    type(ode_stats_t), intent(inout) :: stats
    integer, intent(out) :: stat
    type(ode_track_t), intent(inout), optional :: track

    integer :: n, ns, i, j, nsteps, err_order
    real(dp) :: dir, t, h, habs, hmin, tnew, err, fac, expo
    real(dp), allocatable :: k(:,:), y(:), ynew(:), ytmp(:), f(:), fnew(:), sc(:), e3v(:), e5v(:)
    real(dp) :: a(12,12), b(12), c(12), e(12), e3(12)
    logical :: rejected_last

    n = size(y0)
    if (opts%method == ODE_DP54) then
      ns = DP5_NS
      a(1:ns,1:ns) = DP5_A; b(1:ns) = DP5_B; c(1:ns) = DP5_C; e(1:ns) = DP5_E(1:ns)
      err_order = 4
    else
      ns = D8_NS
      a = D8_A; b = D8_B; c = D8_C; e = D8_E5; e3 = D8_E3
      err_order = 7
    end if
    expo = -1.0_dp / real(err_order + 1, dp)
    allocate(k(n, ns+1), y(n), ynew(n), ytmp(n), f(n), fnew(n), sc(n), e3v(n), e5v(n))

    dir = sign(1.0_dp, t1 - t0)
    t = t0
    y = y0
    call sys%rhs(t, y, f)
    stats%nfev = stats%nfev + 1

    if (opts%h0 > 0.0_dp) then
      habs = min(opts%h0, abs(t1 - t0))
    else
      habs = initial_step(sys, t0, y0, f, dir, err_order, opts%rtol, opts%atol, stats)
      habs = min(habs, abs(t1 - t0))
    end if
    habs = min(habs, opts%hmax)

    nsteps = 0
    stat = ARES_OK
    do while (dir*(t1 - t) > 0.0_dp)
      hmin = 10.0_dp * abs(spacing(t))
      if (habs < hmin) habs = hmin
      rejected_last = .false.
      do   ! attempt step until accepted
        if (habs < hmin) then
          stat = ARES_ERR_STEP_SIZE; y1 = y; return
        end if
        h = habs * dir
        tnew = t + h
        if (dir*(tnew - t1) > 0.0_dp) tnew = t1
        h = tnew - t
        habs = abs(h)

        ! stages
        k(:, 1) = f
        do i = 2, ns
          ytmp = y
          do j = 1, i - 1
            if (a(i, j) /= 0.0_dp) ytmp = ytmp + h*a(i, j)*k(:, j)
          end do
          call sys%rhs(t + c(i)*h, ytmp, k(:, i))
        end do
        ynew = y
        do j = 1, ns
          if (b(j) /= 0.0_dp) ynew = ynew + h*b(j)*k(:, j)
        end do
        call sys%rhs(tnew, ynew, fnew)
        k(:, ns+1) = fnew
        stats%nfev = stats%nfev + ns

        sc = opts%atol + max(abs(y), abs(ynew)) * opts%rtol
        if (opts%method == ODE_DP54) then
          e5v = 0.0_dp
          do j = 1, ns + 1
            e5v = e5v + DP5_E(j)*k(:, j)
          end do
          err = rms_norm(h*e5v/sc)
        else
          e5v = 0.0_dp; e3v = 0.0_dp
          do j = 1, ns
            e5v = e5v + e(j)*k(:, j)
            e3v = e3v + e3(j)*k(:, j)
          end do
          e5v = e5v / sc; e3v = e3v / sc
          err = dop853_err(e5v, e3v, habs, n)
        end if

        if (err < 1.0_dp) then
          if (err == 0.0_dp) then
            fac = MAX_FACTOR
          else
            fac = min(MAX_FACTOR, SAFETY*err**expo)
          end if
          if (rejected_last) fac = min(1.0_dp, fac)
          habs = min(habs*fac, opts%hmax)
          exit
        else
          fac = max(MIN_FACTOR, SAFETY*err**expo)
          habs = habs*fac
          rejected_last = .true.
          stats%nreject = stats%nreject + 1
        end if
      end do
      t = tnew
      y = ynew
      f = fnew
      stats%naccept = stats%naccept + 1
      if (present(track)) call track%push(t, y)
      nsteps = nsteps + 1
      if (nsteps >= opts%max_steps) then
        stat = ARES_ERR_STEP_LIMIT; y1 = y; return
      end if
    end do
    y1 = y
  end subroutine integrate_adaptive

  pure real(dp) function dop853_err(e5s, e3s, habs, n) result(err)
    real(dp), intent(in) :: e5s(:), e3s(:), habs
    integer, intent(in) :: n
    real(dp) :: n5, n3, den
    n5 = dot_product(e5s, e5s)
    n3 = dot_product(e3s, e3s)
    if (n5 == 0.0_dp .and. n3 == 0.0_dp) then
      err = 0.0_dp
      return
    end if
    den = n5 + 0.01_dp*n3
    err = habs*n5 / sqrt(den*real(n, dp))
  end function dop853_err

  !> Hairer-Norsett-Wanner initial step heuristic (Solving ODEs I, II.4).
  real(dp) function initial_step(sys, t0, y0, f0, dir, order, rtol, atol, stats) result(h)
    class(ode_system_t), intent(inout) :: sys
    real(dp), intent(in) :: t0, y0(:), f0(:), dir, rtol, atol
    integer, intent(in) :: order
    type(ode_stats_t), intent(inout) :: stats
    real(dp) :: sc(size(y0)), y1(size(y0)), f1(size(y0)), d0, d1, d2, h0, h1
    sc = atol + abs(y0)*rtol
    d0 = rms_norm(y0/sc)
    d1 = rms_norm(f0/sc)
    if (d0 < 1.0e-5_dp .or. d1 < 1.0e-5_dp) then
      h0 = 1.0e-6_dp
    else
      h0 = 0.01_dp*d0/d1
    end if
    y1 = y0 + h0*dir*f0
    call sys%rhs(t0 + h0*dir, y1, f1)
    stats%nfev = stats%nfev + 1
    d2 = rms_norm((f1 - f0)/sc) / h0
    if (d1 <= 1.0e-15_dp .and. d2 <= 1.0e-15_dp) then
      h1 = max(1.0e-6_dp, h0*1.0e-3_dp)
    else
      h1 = (0.01_dp/max(d1, d2))**(1.0_dp/real(order + 1, dp))
    end if
    h = min(100.0_dp*h0, h1)
  end function initial_step
end module ares_ode
