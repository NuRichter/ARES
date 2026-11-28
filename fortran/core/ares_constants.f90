!> ARES by NuRichter — physical and astrodynamic constants.
!>
!> Every value carries its source. Units: km, s, kg, rad unless stated.
!> Sources (retrieved 2026-11-28, copies in data/planetary/raw/):
!>  [SSD-AP] JPL SSD "Astrodynamic Parameters", https://ssd.jpl.nasa.gov/astro_par.html
!>           (planetary GM from DE440: Park et al. 2021, AJ 161:105, doi:10.3847/1538-3881/abd414)
!>  [SSD-PP] JPL SSD "Planetary Physical Parameters", https://ssd.jpl.nasa.gov/planets/phys_par.html
!>           (radii: Archinal et al. 2018, CMDA 130:22, doi:10.1007/s10569-017-9805-5)
!>  [IAU2012] IAU 2012 Resolution B2 (astronomical unit, exact)
module ares_constants
  use ares_kinds, only: dp
  implicit none
  private

  real(dp), parameter, public :: PI      = 3.141592653589793238462643383279502884_dp
  real(dp), parameter, public :: TWO_PI  = 2.0_dp * PI
  real(dp), parameter, public :: DEG2RAD = PI / 180.0_dp
  real(dp), parameter, public :: RAD2DEG = 180.0_dp / PI
  real(dp), parameter, public :: ARCSEC2RAD = DEG2RAD / 3600.0_dp

  ! --- Time [SSD-AP] ---
  real(dp), parameter, public :: SEC_PER_DAY      = 86400.0_dp
  real(dp), parameter, public :: DAYS_PER_JCENTURY = 36525.0_dp
  real(dp), parameter, public :: JD_J2000         = 2451545.0_dp   !< 2000-01-01T12:00:00 TT

  ! --- Lengths ---
  real(dp), parameter, public :: AU_KM = 149597870.700_dp           !< [IAU2012] exact
  real(dp), parameter, public :: C_LIGHT_KMS = 299792.458_dp        !< [SSD-AP] CODATA 2018, exact

  ! --- Obliquity of the ecliptic at J2000 (IAU 1976), the value used by JPL for
  !     "Ecliptic of J2000.0" frame products [SSD-AP]. ---
  real(dp), parameter, public :: OBLIQUITY_J2000 = 84381.448_dp * ARCSEC2RAD

  ! --- Gravitational parameters GM [km^3/s^2], DE440 [SSD-AP] ---
  real(dp), parameter, public :: GM_SUN      = 132712440041.279419_dp
  real(dp), parameter, public :: GM_MERCURY  = 22031.868551_dp
  real(dp), parameter, public :: GM_VENUS    = 324858.592000_dp
  real(dp), parameter, public :: GM_EARTH    = 398600.435507_dp
  real(dp), parameter, public :: GM_MOON     = 4902.800118_dp
  real(dp), parameter, public :: GM_EMB      = GM_EARTH + GM_MOON
  real(dp), parameter, public :: GM_MARS_SYS = 42828.375816_dp
  real(dp), parameter, public :: GM_JUPITER_SYS = 126712764.100000_dp
  real(dp), parameter, public :: GM_SATURN_SYS  = 37940584.841800_dp
  real(dp), parameter, public :: GM_URANUS_SYS  = 5794556.400000_dp
  real(dp), parameter, public :: GM_NEPTUNE_SYS = 6836527.100580_dp

  ! --- Radii [km] [SSD-PP] ---
  real(dp), parameter, public :: R_EARTH_EQ = 6378.1366_dp
  real(dp), parameter, public :: R_MARS_EQ  = 3396.19_dp
  real(dp), parameter, public :: R_MARS_MEAN = 3389.50_dp
end module ares_constants
