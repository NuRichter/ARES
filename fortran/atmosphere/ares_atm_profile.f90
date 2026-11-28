!> ARES by NuRichter — tabulated vertical atmosphere profile (any body).
!>
!> CSV format (written by tools/fetch_mars_profiles.py):
!>   '#' comment lines; one may carry "reference_radius_km=<value>" (radius the altitudes refer to);
!>   header line "alt_km,rho_kgm3,p_pa,t_k,m_amu,rho_3s_plus,rho_3s_minus,t_3s_plus,t_3s_minus";
!>   rows in strictly increasing altitude.
!> Interpolation: ln(rho) and ln(p) linear in altitude (exact for an isothermal layer), T, M and the
!> uncertainties linear. Outside the tabulated range the call returns ARES_ERR_DOMAIN: there is no
!> extrapolation, because a measured profile says nothing outside the altitudes it covers.
!> A profile is one atmosphere state (one site, season, local time); it is not a climatology.
module ares_atm_profile
  use ares_kinds, only: dp
  use ares_status
  implicit none
  private

  type, public :: profile_state_t
    real(dp) :: alt_km = 0.0_dp, rho = 0.0_dp, p_pa = 0.0_dp, t_k = 0.0_dp, m_amu = 0.0_dp
    real(dp) :: rho_3s_plus = 0.0_dp, rho_3s_minus = 0.0_dp, t_3s_plus = 0.0_dp, t_3s_minus = 0.0_dp
  end type profile_state_t

  type, public :: atm_profile_t
    integer :: n = 0
    real(dp) :: r_ref_km = 0.0_dp
    character(len=512) :: source = ''
    real(dp), allocatable :: alt(:), lnrho(:), lnp(:), t(:), m(:), rsp(:), rsm(:), tsp(:), tsm(:)
  contains
    procedure :: load => profile_load
    procedure :: eval => profile_eval
    procedure :: alt_min, alt_max
  end type atm_profile_t

contains

  subroutine profile_load(self, path, stat)
    class(atm_profile_t), intent(inout) :: self
    character(len=*), intent(in) :: path
    integer, intent(out) :: stat
    integer :: u, ios, n, k, i
    character(len=1024) :: line
    real(dp) :: x(9)
    real(dp), allocatable :: buf(:, :)
    open(newunit=u, file=path, status='old', action='read', iostat=ios)
    if (ios /= 0) then
      stat = ARES_ERR_IO; return
    end if
    allocate(buf(9, 256)); n = 0; self%r_ref_km = 0.0_dp; self%source = ''
    do
      read(u, '(a)', iostat=ios) line
      if (ios /= 0) exit
      line = adjustl(line)
      if (len_trim(line) == 0) cycle
      if (line(1:1) == '#') then
        if (len_trim(self%source) == 0) self%source = trim(line(2:))
        k = index(line, 'reference_radius_km=')
        if (k > 0) then
          i = k + len('reference_radius_km=')
          read(line(i:), *, iostat=ios) self%r_ref_km
          if (ios /= 0) self%r_ref_km = 0.0_dp
        end if
        cycle
      end if
      if (line(1:3) == 'alt') cycle
      read(line, *, iostat=ios) x
      if (ios /= 0) then
        close(u); stat = ARES_ERR_IO; return
      end if
      if (n == size(buf, 2)) call grow(buf)
      n = n + 1
      buf(:, n) = x
    end do
    close(u)
    if (n < 2) then
      stat = ARES_ERR_IO; return
    end if
    if (any(buf(1, 2:n) <= buf(1, 1:n-1)) .or. any(buf(2, 1:n) <= 0.0_dp) .or. any(buf(3, 1:n) <= 0.0_dp)) then
      stat = ARES_ERR_IO; return          ! altitudes must increase strictly; rho, p positive
    end if
    self%n = n
    self%alt = buf(1, 1:n); self%lnrho = log(buf(2, 1:n)); self%lnp = log(buf(3, 1:n))
    self%t = buf(4, 1:n); self%m = buf(5, 1:n)
    self%rsp = buf(6, 1:n); self%rsm = buf(7, 1:n); self%tsp = buf(8, 1:n); self%tsm = buf(9, 1:n)
    stat = ARES_OK
  contains
    subroutine grow(b)
      real(dp), allocatable, intent(inout) :: b(:, :)
      real(dp), allocatable :: tmp(:, :)
      allocate(tmp(9, 2*size(b, 2)))
      tmp(:, 1:size(b, 2)) = b
      call move_alloc(tmp, b)
    end subroutine grow
  end subroutine profile_load

  pure real(dp) function alt_min(self)
    class(atm_profile_t), intent(in) :: self
    alt_min = self%alt(1)
  end function alt_min

  pure real(dp) function alt_max(self)
    class(atm_profile_t), intent(in) :: self
    alt_max = self%alt(self%n)
  end function alt_max

  pure subroutine profile_eval(self, alt_km, s, stat)
    class(atm_profile_t), intent(in) :: self
    real(dp), intent(in) :: alt_km
    type(profile_state_t), intent(out) :: s
    integer, intent(out) :: stat
    integer :: lo, hi, mid
    real(dp) :: w
    s%alt_km = alt_km
    if (self%n < 2) then
      stat = ARES_ERR_IO; return
    end if
    if (alt_km < self%alt(1) .or. alt_km > self%alt(self%n)) then
      stat = ARES_ERR_DOMAIN; return
    end if
    lo = 1; hi = self%n
    do while (hi - lo > 1)
      mid = (lo + hi) / 2
      if (self%alt(mid) <= alt_km) then
        lo = mid
      else
        hi = mid
      end if
    end do
    w = (alt_km - self%alt(lo)) / (self%alt(hi) - self%alt(lo))
    s%rho  = exp(self%lnrho(lo) + w*(self%lnrho(hi) - self%lnrho(lo)))
    s%p_pa = exp(self%lnp(lo) + w*(self%lnp(hi) - self%lnp(lo)))
    s%t_k  = self%t(lo) + w*(self%t(hi) - self%t(lo))
    s%m_amu = self%m(lo) + w*(self%m(hi) - self%m(lo))
    s%rho_3s_plus  = self%rsp(lo) + w*(self%rsp(hi) - self%rsp(lo))
    s%rho_3s_minus = self%rsm(lo) + w*(self%rsm(hi) - self%rsm(lo))
    s%t_3s_plus  = self%tsp(lo) + w*(self%tsp(hi) - self%tsp(lo))
    s%t_3s_minus = self%tsm(lo) + w*(self%tsm(hi) - self%tsm(lo))
    stat = ARES_OK
  end subroutine profile_eval
end module ares_atm_profile
