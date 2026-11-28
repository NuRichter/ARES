!> ARES by NuRichter — physical constants per body, keyed by NAIF ID.
!>
!> Sources (copies in data/planetary/raw/, retrieved 2026-11-28/29):
!>  GM   JPL SSD "Astrodynamic Parameters" (DE440): Sun, Mercury, Venus, Earth, Moon and planet *systems*
!>       Mars..Neptune (the system GM includes the satellites; flagged gm_is_system).
!>  R    JPL SSD "Planetary Physical Parameters": equatorial radii (Archinal et al. 2018);
!>       Moon mean radius 1737.4 km from JPL SSD "Planetary Satellite Physical Parameters";
!>       Sun 695 700 km = radius reported in the JPL Horizons headers stored in data/ephemeris/horizons/.
!> Values are checked against those pages by tests/python/test_bodies.py.
module ares_bodies
  use ares_kinds, only: dp
  use ares_constants
  use ares_status
  implicit none
  private

  type, public :: body_t
    integer :: naif = 0
    character(len=12) :: name = ''
    real(dp) :: gm = 0.0_dp            !< km^3/s^2
    real(dp) :: r_eq = 0.0_dp          !< km (Moon: mean radius)
    logical :: gm_is_system = .false.  !< GM of planet + satellites
  end type body_t

  public :: body_lookup

contains

  !> Body constants. Barycenter IDs 1..9 resolve to the corresponding planet entry.
  pure subroutine body_lookup(naif, b, stat)
    integer, intent(in) :: naif
    type(body_t), intent(out) :: b
    integer, intent(out) :: stat
    integer :: id
    id = naif
    if (naif >= 1 .and. naif <= 9) id = naif*100 + 99
    stat = ARES_OK
    select case (id)
    case (10);  b = body_t(10,  'Sun',     GM_SUN,         695700.0_dp, .false.)
    case (199); b = body_t(199, 'Mercury', GM_MERCURY,     2440.53_dp,  .false.)
    case (299); b = body_t(299, 'Venus',   GM_VENUS,       6051.8_dp,   .false.)
    case (399); b = body_t(399, 'Earth',   GM_EARTH,       R_EARTH_EQ,  .false.)
    case (301); b = body_t(301, 'Moon',    GM_MOON,        1737.4_dp,   .false.)
    case (499); b = body_t(499, 'Mars',    GM_MARS_SYS,    R_MARS_EQ,   .true.)
    case (599); b = body_t(599, 'Jupiter', GM_JUPITER_SYS, 71492.0_dp,  .true.)
    case (699); b = body_t(699, 'Saturn',  GM_SATURN_SYS,  60268.0_dp,  .true.)
    case (799); b = body_t(799, 'Uranus',  GM_URANUS_SYS,  25559.0_dp,  .true.)
    case (899); b = body_t(899, 'Neptune', GM_NEPTUNE_SYS, 24764.0_dp,  .true.)
    case default
      b = body_t(); stat = ARES_ERR_INPUT
    end select
    if (stat == ARES_OK) b%naif = naif
  end subroutine body_lookup
end module ares_bodies
