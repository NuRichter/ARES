!> ARES by NuRichter — equations of motion for the ODE integrators.
!>
!>  twobody_t     point-mass central body: a = -mu r / |r|^3
!>  helio_nbody_t heliocentric point-mass Sun + third-body perturbations from planets taken from
!>                the ephemeris provider (ecliptic J2000). Includes the indirect term because the
!>                heliocentric frame is non-inertial:
!>                  a = -mu_s r/|r|^3 + sum_k mu_k [ (r_k - r)/|r_k - r|^3 - r_k/|r_k|^3 ]
!>                (Montenbruck & Gill, "Satellite Orbits", Springer 2000, eq. 3.37 form).
!>  earth_drag_t  Earth point mass + aerodynamic drag in a co-rotating U.S. Standard Atmosphere 1976:
!>                  a = -mu r/|r|^3 - 1/2 rho(h) (Cd A/m) |v_rel| v_rel,  v_rel = v - omega_E x r
!>                Earth-centred inertial frame with z along the rotation axis; h = |r| - R_eq (spherical
!>                Earth); omega_E = 7.292115e-5 rad/s (IERS Conventions 2003 Table 1.1; IAU 2009 constants).
!>                USSA-1976 covers h <= 86 km only: above it the density is taken as 0 and counted in n_above
!>                (no upper-atmosphere model yet - reported, not hidden).
!>  profile_drag_t  any body: point mass + drag in a co-rotating TABULATED atmosphere (ares_atm_profile),
!>                altitude h = |r| - r_ref (the profile's reference radius). Outside the tabulated altitudes the
!>                drag is not computed and the evaluation is counted (n_above / n_below): no extrapolation.
!> State vector y = [x, y, z, vx, vy, vz] in km and km/s; time t in seconds.
module ares_dynamics
  use ares_kinds, only: dp
  use ares_constants, only: SEC_PER_DAY, GM_EARTH, R_EARTH_EQ
  use ares_atm_ussa76, only: atm_state_t, ussa76
  use ares_atm_profile, only: atm_profile_t, profile_state_t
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

  type, extends(ode_system_t), public :: earth_drag_t
    real(dp) :: mu = GM_EARTH
    real(dp) :: r_eq = R_EARTH_EQ
    real(dp) :: omega = 7.292115e-5_dp          !< rad/s
    real(dp) :: cd_a_over_m = 0.0_dp            !< ballistic coefficient inverse, Cd*A/m [m^2/kg]
    logical  :: drag_on = .true.
    integer  :: n_above = 0                     !< evaluations above 86 km (rho taken as 0)
    integer  :: n_below = 0                     !< evaluations below -5 km (rho clamped to -5 km)
    integer  :: nrhs = 0
  contains
    procedure :: rhs => earthdrag_rhs
  end type earth_drag_t

  type, extends(ode_system_t), public :: profile_drag_t
    real(dp) :: mu = 0.0_dp                     !< km^3/s^2
    real(dp) :: r_ref = 0.0_dp                  !< km, radius the profile altitudes refer to
    real(dp) :: omega = 0.0_dp                  !< rad/s, body rotation rate (atmosphere co-rotates)
    real(dp) :: cd_a_over_m = 0.0_dp            !< m^2/kg
    type(atm_profile_t) :: atm
    integer  :: n_above = 0, n_below = 0, nrhs = 0
  contains
    procedure :: rhs => profdrag_rhs
  end type profile_drag_t

contains

  subroutine earthdrag_rhs(self, t, y, dydt)
    class(earth_drag_t), intent(inout) :: self
    real(dp), intent(in) :: t
    real(dp), intent(in) :: y(:)
    real(dp), intent(out) :: dydt(:)
    real(dp) :: r(3), v(3), vrel(3), rn, h, rho, vr
    type(atm_state_t) :: a
    integer :: st
    associate (unused => t); end associate
    r = y(1:3); v = y(4:6); rn = norm2(r)
    dydt(1:3) = v
    dydt(4:6) = -self%mu * r / rn**3
    self%nrhs = self%nrhs + 1
    if (.not. self%drag_on .or. self%cd_a_over_m <= 0.0_dp) return
    h = rn - self%r_eq
    if (h > 86.0_dp) then
      self%n_above = self%n_above + 1; return
    end if
    if (h < -5.0_dp) then
      self%n_below = self%n_below + 1; h = -5.0_dp
    end if
    call ussa76(h, a, st)
    if (st /= ARES_OK) return
    rho = a%rho
    vrel = [v(1) + self%omega*r(2), v(2) - self%omega*r(1), v(3)]     ! v - omega x r, omega = (0,0,w)
    vr = norm2(vrel)
    ! rho [kg/m^3] * (Cd A/m) [m^2/kg] * v^2 [(km/s)^2 = 1e6 m^2/s^2] -> m/s^2 ; x 1e-3 -> km/s^2
    dydt(4:6) = dydt(4:6) - 0.5_dp * rho * self%cd_a_over_m * vr * vrel * 1.0e3_dp
  end subroutine earthdrag_rhs

  subroutine profdrag_rhs(self, t, y, dydt)
    class(profile_drag_t), intent(inout) :: self
    real(dp), intent(in) :: t
    real(dp), intent(in) :: y(:)
    real(dp), intent(out) :: dydt(:)
    real(dp) :: r(3), v(3), vrel(3), rn, h, vr
    type(profile_state_t) :: a
    integer :: st
    associate (unused => t); end associate
    r = y(1:3); v = y(4:6); rn = norm2(r)
    dydt(1:3) = v
    dydt(4:6) = -self%mu * r / rn**3
    self%nrhs = self%nrhs + 1
    if (self%cd_a_over_m <= 0.0_dp .or. self%atm%n < 2) return
    h = rn - self%r_ref
    if (h > self%atm%alt_max()) then
      self%n_above = self%n_above + 1; return
    end if
    if (h < self%atm%alt_min()) then
      self%n_below = self%n_below + 1; return
    end if
    call self%atm%eval(h, a, st)
    if (st /= ARES_OK) return
    vrel = [v(1) + self%omega*r(2), v(2) - self%omega*r(1), v(3)]
    vr = norm2(vrel)
    dydt(4:6) = dydt(4:6) - 0.5_dp * a%rho * self%cd_a_over_m * vr * vrel * 1.0e3_dp
  end subroutine profdrag_rhs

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
