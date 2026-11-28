!> ARES by NuRichter — U.S. Standard Atmosphere 1976, 0..86 km (geometric -5..86 km).
!>
!> Source: COESA, "U.S. Standard Atmosphere, 1976", NOAA-S/T 76-1562 / NASA-TM-X-74335, NTRS 19770009539
!> (scanned PDF; values below were read from the page images, see docs/ENVIRONMENTAL_MODELS.md):
!>   Table 2 adopted constants: g0 = 9.80665 m/s^2 (g0' = 9.80665 m^2/(s^2 m')), R* = 8.31432e3 J/(kmol K),
!>     P0 = 1.013250e5 Pa, r0 = 6356.766 km, T0 = 288.15 K, S (see SUTH), beta = 1.458e-6 kg/(s m K^1/2),
!>     gamma = 1.40.
!>   Table 3 sea-level composition; Table 10 sea-level values (M0 = 28.9644 kg/kmol = sum F_i M_i rounded,
!>     C_s0 = 340.294 m/s, rho0 = 1.2250 kg/m^3), used as acceptance values.
!>   Table 4 layer bases H_b and molecular-scale temperature gradients L_M,b.
!>   Table 8 molecular-weight ratio M/M0 for geometric 80..86 km (kinetic temperature T = T_M * M/M0).
!> Equations (Part 1, section 1.2-1.3): geopotential H = r0 Z/(r0 + Z); hydrostatic pressure for linear
!> (L /= 0) and isothermal (L = 0) layers; rho = P M0/(R* T_M); sound speed a = sqrt(gamma R* T_M / M0);
!> viscosity mu = beta T^1.5/(T + S); gravity g = g0 (r0/(r0 + Z))^2.
!> Scope: this is a reference (mean, mid-latitude, moderate solar activity) atmosphere, not a forecast.
!> Above 86 km the 1976 standard uses a different (diffusive, number-density) formulation: not implemented.
module ares_atm_ussa76
  use ares_kinds, only: dp
  use ares_status
  implicit none
  private

  character(len=*), parameter, public :: USSA76_ID = 'USSA1976'
  character(len=*), parameter, public :: USSA76_SOURCE = &
       'COESA U.S. Standard Atmosphere 1976 (NOAA-S/T 76-1562, NASA-TM-X-74335), NTRS 19770009539'
  real(dp), parameter, public :: USSA76_ZMIN_KM = -5.0_dp, USSA76_ZMAX_KM = 86.0_dp

  real(dp), parameter :: G0 = 9.80665_dp          ! m/s^2
  real(dp), parameter :: RSTAR = 8.31432e3_dp      ! J/(kmol K)
  real(dp), parameter :: R0_KM = 6356.766_dp
  real(dp), parameter :: T0 = 288.15_dp, P0 = 1.013250e5_dp
  ! Sutherland constant: Table 2 of the scanned printing shows "110 K", but the standard's own tabulated
  ! viscosities (Table 10: mu0 = 1.7894e-5 kg/(m s)) require 110.4 K, the value also used by the PDAS
  ! reference implementation (atmos76). 110.4 K is used so the model reproduces the tables (D-013).
  real(dp), parameter :: SUTH = 110.4_dp, BETA = 1.458e-6_dp, GAMMA = 1.40_dp
  real(dp), parameter :: M0_STD = 28.9644_dp       ! kg/kmol, Table 10 (the value the standard's tables use)
  real(dp), parameter :: HB(0:7) = [0.0_dp, 11.0_dp, 20.0_dp, 32.0_dp, 47.0_dp, 51.0_dp, 71.0_dp, 84.8520_dp]
  real(dp), parameter :: LB(0:6) = [-6.5_dp, 0.0_dp, 1.0_dp, 2.8_dp, 0.0_dp, -2.8_dp, -2.0_dp]
  ! Table 3: molecular weights [kg/kmol] and fractional volumes of sea-level dry air
  real(dp), parameter :: MI(10) = [28.0134_dp, 31.9988_dp, 39.948_dp, 44.00995_dp, 20.183_dp, 4.0026_dp, &
                                   83.80_dp, 131.30_dp, 16.04303_dp, 2.01594_dp]
  real(dp), parameter :: FI(10) = [0.78084_dp, 0.209476_dp, 0.00934_dp, 0.000314_dp, 0.00001818_dp, &
                                   0.00000524_dp, 0.00000114_dp, 0.000000087_dp, 0.000002_dp, 0.0000005_dp]
  ! Table 8: M/M0 at geometric altitudes 80.0 .. 86.0 km (0.5 km steps)
  real(dp), parameter :: MRATIO(13) = [1.000000_dp, 0.999996_dp, 0.999989_dp, 0.999971_dp, 0.999941_dp, &
       0.999909_dp, 0.999870_dp, 0.999829_dp, 0.999786_dp, 0.999741_dp, 0.999694_dp, 0.999641_dp, 0.999579_dp]

  !> Output of the model (spec 7.5: every quantity with its unit).
  type, public :: atm_state_t
    real(dp) :: z_km = 0.0_dp       !< geometric altitude [km]
    real(dp) :: h_km = 0.0_dp       !< geopotential altitude [km']
    real(dp) :: t_k = 0.0_dp        !< kinetic temperature [K]
    real(dp) :: tm_k = 0.0_dp       !< molecular-scale temperature [K]
    real(dp) :: p_pa = 0.0_dp       !< pressure [Pa]
    real(dp) :: rho = 0.0_dp        !< mass density [kg/m^3]
    real(dp) :: a_ms = 0.0_dp       !< speed of sound [m/s]
    real(dp) :: mu = 0.0_dp         !< dynamic viscosity [kg/(m s)]
    real(dp) :: nu = 0.0_dp         !< kinematic viscosity [m^2/s]
    real(dp) :: g_ms2 = 0.0_dp      !< acceleration of gravity [m/s^2]
    real(dp) :: m_ratio = 1.0_dp    !< M/M0 [-]
    integer  :: layer = -1          !< Table 4 layer index b
  end type atm_state_t

  public :: ussa76, ussa76_from_h, ussa76_m0

contains

  !> Sum F_i M_i over Table 3 [kg/kmol] (unnormalised, as in the standard: 28.964425 -> quoted 28.9644).
  pure real(dp) function ussa76_m0()
    ussa76_m0 = sum(FI * MI)
  end function ussa76_m0

  !> State at geometric altitude z_km (-5 .. 86 km).
  pure subroutine ussa76(z_km, s, stat)
    real(dp), intent(in) :: z_km
    type(atm_state_t), intent(out) :: s
    integer, intent(out) :: stat
    if (.not. (z_km >= USSA76_ZMIN_KM .and. z_km <= USSA76_ZMAX_KM)) then
      stat = ARES_ERR_DOMAIN; return
    end if
    call ussa76_from_h(R0_KM * z_km / (R0_KM + z_km), s, stat)
  end subroutine ussa76

  !> State at geopotential altitude h_km (km'), as indexed in the geopotential pages of Table I.
  pure subroutine ussa76_from_h(h_km, s, stat)
    real(dp), intent(in) :: h_km
    type(atm_state_t), intent(out) :: s
    integer, intent(out) :: stat
    real(dp) :: tb(0:7), pb(0:7), m0, gmr, dh, z
    integer :: b, k
    real(dp) :: f
    stat = ARES_OK
    z = R0_KM * h_km / (R0_KM - h_km)
    if (.not. (z >= USSA76_ZMIN_KM .and. z <= USSA76_ZMAX_KM + 1.0e-9_dp)) then
      stat = ARES_ERR_DOMAIN; return
    end if
    m0 = M0_STD
    gmr = G0 * m0 / RSTAR * 1000.0_dp           ! K per km' (= 34.1632)
    tb(0) = T0; pb(0) = P0
    do b = 0, 6
      dh = HB(b+1) - HB(b)
      tb(b+1) = tb(b) + LB(b) * dh
      if (LB(b) /= 0.0_dp) then
        pb(b+1) = pb(b) * (tb(b) / tb(b+1))**(gmr / LB(b))
      else
        pb(b+1) = pb(b) * exp(-gmr * dh / tb(b))
      end if
    end do
    b = 0
    do k = 6, 0, -1
      if (h_km >= HB(k)) then
        b = k; exit
      end if
    end do
    dh = h_km - HB(b)
    s%h_km = h_km
    s%z_km = z
    s%layer = b
    s%tm_k = tb(b) + LB(b) * dh
    if (LB(b) /= 0.0_dp) then
      s%p_pa = pb(b) * (tb(b) / s%tm_k)**(gmr / LB(b))
    else
      s%p_pa = pb(b) * exp(-gmr * dh / tb(b))
    end if
    s%rho = s%p_pa * m0 / (RSTAR * s%tm_k)
    s%m_ratio = 1.0_dp
    if (z > 80.0_dp) then
      k = min(12, int((z - 80.0_dp) / 0.5_dp) + 1)
      f = (z - (80.0_dp + 0.5_dp*(k - 1))) / 0.5_dp
      s%m_ratio = MRATIO(k) + f * (MRATIO(k+1) - MRATIO(k))
    end if
    s%t_k = s%tm_k * s%m_ratio
    s%a_ms = sqrt(GAMMA * RSTAR * s%tm_k / m0)
    s%mu = BETA * s%t_k**1.5_dp / (s%t_k + SUTH)
    s%nu = s%mu / s%rho
    s%g_ms2 = G0 * (R0_KM / (R0_KM + z))**2
  end subroutine ussa76_from_h
end module ares_atm_ussa76
