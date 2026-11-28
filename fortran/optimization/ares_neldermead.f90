!> ARES by NuRichter — Nelder-Mead downhill simplex (derivative-free local minimizer).
!>
!> J. A. Nelder & R. Mead, "A simplex method for function minimization", The Computer Journal
!> 7(4) (1965) 308-313, doi:10.1093/comjnl/7.4.308. Standard coefficients
!> (reflection 1, expansion 2, contraction 0.5, shrink 0.5). Box bounds are enforced by
!> clamping trial points (projection), adequate for low-dimensional launch-window refinement.
module ares_neldermead
  use ares_kinds, only: dp
  use ares_status
  implicit none
  private

  type, abstract, public :: objective_t
  contains
    procedure(obj_iface), deferred :: eval
  end type objective_t

  abstract interface
    function obj_iface(self, x) result(fx)
      import :: objective_t, dp
      class(objective_t), intent(inout) :: self
      real(dp), intent(in) :: x(:)
      real(dp) :: fx
    end function obj_iface
  end interface

  public :: nelder_mead

contains

  subroutine nelder_mead(obj, x0, step, lo, hi, xtol, ftol, max_eval, xbest, fbest, neval, stat)
    class(objective_t), intent(inout) :: obj
    real(dp), intent(in) :: x0(:), step(:), lo(:), hi(:), xtol, ftol
    integer, intent(in) :: max_eval
    real(dp), intent(out) :: xbest(:), fbest
    integer, intent(out) :: neval, stat
    integer :: n, i, ilo, ihi, inh
    real(dp), allocatable :: s(:,:), fs(:), xc(:), xr(:), xe(:), xk(:)
    real(dp) :: fr, fe, fk

    n = size(x0)
    allocate(s(n, n+1), fs(n+1), xc(n), xr(n), xe(n), xk(n))
    s(:, 1) = clamp(x0)
    do i = 1, n
      s(:, i+1) = s(:, 1)
      s(i, i+1) = s(i, 1) + step(i)
      s(:, i+1) = clamp(s(:, i+1))
    end do
    do i = 1, n + 1
      fs(i) = obj%eval(s(:, i))
    end do
    neval = n + 1
    stat = ARES_ERR_CONVERGENCE

    do while (neval < max_eval)
      ilo = minloc(fs, 1); ihi = maxloc(fs, 1)
      inh = ilo
      do i = 1, n + 1
        if (i /= ihi .and. fs(i) >= fs(inh)) inh = i
      end do
      if (maxval(abs(s - spread(s(:, ilo), 2, n+1))) <= xtol .and. &
          abs(fs(ihi) - fs(ilo)) <= ftol) then
        stat = ARES_OK
        exit
      end if
      xc = (sum(s, dim=2) - s(:, ihi)) / real(n, dp)
      xr = clamp(xc + (xc - s(:, ihi)))
      fr = obj%eval(xr); neval = neval + 1
      if (fr < fs(ilo)) then
        xe = clamp(xc + 2.0_dp*(xc - s(:, ihi)))
        fe = obj%eval(xe); neval = neval + 1
        if (fe < fr) then
          s(:, ihi) = xe; fs(ihi) = fe
        else
          s(:, ihi) = xr; fs(ihi) = fr
        end if
      else if (fr < fs(inh)) then
        s(:, ihi) = xr; fs(ihi) = fr
      else
        if (fr < fs(ihi)) then
          xk = clamp(xc + 0.5_dp*(xr - xc))      ! outside contraction
        else
          xk = clamp(xc + 0.5_dp*(s(:, ihi) - xc)) ! inside contraction
        end if
        fk = obj%eval(xk); neval = neval + 1
        if (fk < min(fr, fs(ihi))) then
          s(:, ihi) = xk; fs(ihi) = fk
        else
          do i = 1, n + 1
            if (i == ilo) cycle
            s(:, i) = clamp(s(:, ilo) + 0.5_dp*(s(:, i) - s(:, ilo)))
            fs(i) = obj%eval(s(:, i)); neval = neval + 1
          end do
        end if
      end if
    end do
    ilo = minloc(fs, 1)
    xbest = s(:, ilo)
    fbest = fs(ilo)

  contains
    pure function clamp(x) result(y)
      real(dp), intent(in) :: x(:)
      real(dp) :: y(size(x))
      y = min(max(x, lo), hi)
    end function clamp
  end subroutine nelder_mead
end module ares_neldermead
