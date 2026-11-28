!> ARES by NuRichter — equations of motion for the ODE integrators.
!>
!>  twobody_t     point-mass central body: a = -mu r / |r|^3
!>  helio_nbody_t heliocentric point-mass Sun + third-body perturbations from planets taken from
!>                the ephemeris provider (ecliptic J2000). Includes the indirect term because the
!>                heliocentric frame is non-inertial:
!>                  a = -mu_s r/|r|^3 + sum_k mu_k [ (r_k - r)/|r_k - r|^3 - r_k/|r_k|^3 ]
!>                (Montenbruck & Gill, "Satellite Orbits", Springer 2000, eq. 3.37 form).
!> State vector y = [x, y, z, vx, vy, vz] in km and km/s; time t in seconds.
module ares_dynamics
  use ares_kinds, only: dp
  use ares_constants, only: SEC_PER_DAY
  use ares_ode, only: ode_system_t
  use ares_ephemeris, only: ephem_state, FRAME_ECLIPJ2000, EPHEM_AUTO
  use ares_status
  implicit none
  private

  type, extends(ode_system_t), public :: twobody_t
    real(dp) :: mu = 0.0_dp
    integer :: nrhs = 0
  contains
    procedure :: rhs => twobody_rhs
  end type twobody_t

  integer, parameter, public :: MAX_PERTURBERS = 10

  type, extends(ode_system_t), public :: helio_nbody_t
    real(dp) :: mu_sun = 0.0_dp
    real(dp) :: jd0_tdb = 0.0_dp                 !< epoch of t = 0
    integer  :: nper = 0
    integer  :: ids(MAX_PERTURBERS) = 0          !< NAIF ids of perturbing bodies
    real(dp) :: gms(MAX_PERTURBERS) = 0.0_dp
    integer  :: ephem_model = EPHEM_AUTO
    integer  :: last_stat = ARES_OK               !< sticky ephemeris error flag
    integer  :: nrhs = 0
  contains
    procedure :: rhs => nbody_rhs
  end type helio_nbody_t

contains

  subroutine twobody_rhs(self, t, y, dydt)
    class(twobody_t), intent(inout) :: self
    real(dp), intent(in) :: t
    real(dp), intent(in) :: y(:)
    real(dp), intent(out) :: dydt(:)
    real(dp) :: r3
    associate (unused => t); end associate
    r3 = norm2(y(1:3))**3
    dydt(1:3) = y(4:6)
    dydt(4:6) = -self%mu * y(1:3) / r3
    self%nrhs = self%nrhs + 1
  end subroutine twobody_rhs

  subroutine nbody_rhs(self, t, y, dydt)
    class(helio_nbody_t), intent(inout) :: self
    real(dp), intent(in) :: t
    real(dp), intent(in) :: y(:)
    real(dp), intent(out) :: dydt(:)
    real(dp) :: r(3), rk(3), vk(3), d(3), acc(3)
    integer :: k, used, st
    r = y(1:3)
    acc = -self%mu_sun * r / norm2(r)**3
    do k = 1, self%nper
      call ephem_state(self%ids(k), self%jd0_tdb + t/SEC_PER_DAY, self%ephem_model, &
                       FRAME_ECLIPJ2000, rk, vk, used, st)
      if (st /= ARES_OK) then
        self%last_stat = st
        cycle
      end if
      d = rk - r
      acc = acc + self%gms(k) * (d / norm2(d)**3 - rk / norm2(rk)**3)
    end do
    dydt(1:3) = y(4:6)
    dydt(4:6) = acc
    self%nrhs = self%nrhs + 1
  end subroutine nbody_rhs
end module ares_dynamics
