!> ARES by NuRichter — ephemeris provider facade.
!>
!> Bodies are identified by NAIF integer IDs:
!>   10 Sun; 1..8 planet-system barycenters (3 = Earth-Moon barycenter);
!>   199 Mercury, 299 Venus, 399 Earth, 499 Mars.
!> Models:
!>   EPHEM_APPROX  JPL Keplerian approximation (ares_ephem_approx). 399 -> EMB (offset up to
!>                 ~4700 km / ~12.5 m/s from Earth; reported via 'approximated' flag), 199/299/499 ->
!>                 planet (barycenter ~ body for these).
!>   EPHEM_TABLE   Tabulated JPL Horizons (DE441) states, Hermite-interpolated; files
!>                 <data_dir>/ephemeris/processed/horizons_<naif>_daily.csv, loaded lazily.
!>   EPHEM_SPK     JPL SPK kernel read natively (ares_spk), default DE440s
!>                 (<data_dir>/ephemeris/kernels/de440s.bsp or $ARES_SPK_KERNEL), 1849-2150.
!>                 499 -> Mars barycenter 4 (Phobos/Deimos shift < 1 m, not flagged);
!>                 599..999 -> system barycenters (flagged 'approximated': Jupiter's offset reaches
!>                 ~10^2 km). States are converted J2000 equatorial -> ecliptic J2000.
!>   EPHEM_AUTO    EPHEM_SPK if the kernel is present and covers the epoch, else EPHEM_TABLE,
!>                 else EPHEM_APPROX. The model actually used is always returned.
!>
!> Thread safety: table loading is serialized with an OpenMP critical section. Call
!> ephem_preload() before parallel regions to keep loads out of hot loops.
module ares_ephemeris
  use ares_kinds, only: dp
  use ares_status
  use ares_vec, only: ecliptic_to_equatorial, equatorial_to_ecliptic
  use ares_spk, only: spk_kernel_t, et_from_jd
  use ares_ephem_approx, only: approx_state_ecl
  use ares_ephem_table, only: ephem_table_t
  implicit none
  private

  integer, parameter, public :: EPHEM_AUTO = 0, EPHEM_APPROX = 1, EPHEM_TABLE = 2, EPHEM_SPK = 3
  integer, parameter, public :: FRAME_ECLIPJ2000 = 1, FRAME_ICRF = 2

  integer, parameter :: MAX_TABLES = 16
  type :: table_slot_t
    integer :: naif = -1
    logical :: tried = .false.
    logical :: ok = .false.
    type(ephem_table_t) :: tab
  end type table_slot_t

  type(table_slot_t), save :: slots(MAX_TABLES)
  integer, save :: nslots = 0
  character(len=:), allocatable, save :: data_dir
  type(spk_kernel_t), save :: spk
  logical, save :: spk_tried = .false., spk_ok = .false.

  public :: ephem_set_data_dir, ephem_get_data_dir, ephem_state, ephem_preload
  public :: ephem_model_name, ephem_reset

contains

  subroutine ephem_set_data_dir(path)
    character(len=*), intent(in) :: path
    data_dir = trim(path)
    call ephem_reset()
  end subroutine ephem_set_data_dir

  function ephem_get_data_dir() result(path)
    character(len=:), allocatable :: path
    call ensure_data_dir()
    path = data_dir
  end function ephem_get_data_dir

  subroutine ephem_reset()
    integer :: i
    do i = 1, nslots
      slots(i)%naif = -1; slots(i)%tried = .false.; slots(i)%ok = .false.
      if (allocated(slots(i)%tab%jd)) deallocate(slots(i)%tab%jd)
      if (allocated(slots(i)%tab%st)) deallocate(slots(i)%tab%st)
      slots(i)%tab%n = 0
    end do
    nslots = 0
    spk = spk_kernel_t()
    spk_tried = .false.; spk_ok = .false.
  end subroutine ephem_reset

  subroutine ensure_data_dir()
    integer :: l, st
    character(len=1024) :: buf
    if (allocated(data_dir)) return
    call get_environment_variable('ARES_DATA_DIR', buf, length=l, status=st)
    if (st == 0 .and. l > 0) then
      data_dir = trim(buf)
    else
      data_dir = 'data'
    end if
  end subroutine ensure_data_dir

  function ephem_model_name(model) result(name)
    integer, intent(in) :: model
    character(len=:), allocatable :: name
    select case (model)
    case (EPHEM_APPROX); name = 'JPL-approx-Keplerian (Standish & Williams)'
    case (EPHEM_TABLE);  name = 'JPL-Horizons-DE441-tabulated'
    case (EPHEM_SPK)
      if (spk_ok) then
        name = 'JPL-SPK ' // trim(spk%ifname) // ' (' // spk_file_name() // ')'
      else
        name = 'JPL-SPK (kernel not loaded)'
      end if
    case (EPHEM_AUTO);   name = 'auto'
    case default;        name = 'unknown'
    end select
  end function ephem_model_name

  !> Load (once) the table for a NAIF id. Returns slot index or 0 if unavailable.
  function get_table(naif) result(k)
    integer, intent(in) :: naif
    integer :: k, i, st
    character(len=:), allocatable :: path
    character(len=16) :: idstr
    k = 0
    do i = 1, nslots
      if (slots(i)%naif == naif) then
        if (slots(i)%ok) k = i
        return
      end if
    end do
    !$omp critical (ares_ephem_load)
    do i = 1, nslots
      if (slots(i)%naif == naif) then
        if (slots(i)%ok) k = i
        exit
      end if
    end do
    if (k == 0 .and. nslots < MAX_TABLES .and. .not. any(slots(1:nslots)%naif == naif)) then
      call ensure_data_dir()
      write(idstr, '(i0)') naif
      path = data_dir // '/ephemeris/processed/horizons_' // trim(idstr) // '_daily.csv'
      i = nslots + 1
      call slots(i)%tab%load(path, naif, st)
      slots(i)%tried = .true.
      slots(i)%ok = (st == ARES_OK)
      slots(i)%naif = naif
      nslots = i
      if (slots(i)%ok) k = i
    end if
    !$omp end critical (ares_ephem_load)
  end function get_table

  subroutine ephem_preload(ids)
    integer, intent(in) :: ids(:)
    integer :: i, k, st
    real(dp) :: r(3), v(3)
    logical :: ap
    do i = 1, size(ids)
      k = get_table(ids(i))
      if (spk_available()) call spk_helio(ids(i), 2451545.0_dp, r, v, st, ap)   ! loads segments
    end do
  end subroutine ephem_preload

  function spk_file_name() result(f)
    character(len=:), allocatable :: f
    integer :: i
    f = spk%path
    i = scan(f, '/\', back=.true.)
    if (i > 0) f = f(i+1:)
  end function spk_file_name

  !> Open the SPK kernel once (thread-safe). True if available.
  logical function spk_available()
    character(len=1024) :: buf
    integer :: l, st
    if (spk_tried) then
      spk_available = spk_ok; return
    end if
    !$omp critical (ares_spk_open)
    if (.not. spk_tried) then
      call ensure_data_dir()
      call get_environment_variable('ARES_SPK_KERNEL', buf, length=l, status=st)
      if (st == 0 .and. l > 0) then
        call spk%open(trim(buf), st)
      else
        call spk%open(data_dir // '/ephemeris/kernels/de440s.bsp', st)
      end if
      spk_ok = (st == ARES_OK)
      spk_tried = .true.
    end if
    !$omp end critical (ares_spk_open)
    spk_available = spk_ok
  end function spk_available

  !> Heliocentric ecliptic-J2000 state from the SPK kernel (chains segments to the SSB).
  subroutine spk_helio(naif, jd_tdb, r, v, stat, approximated)
    integer, intent(in) :: naif
    real(dp), intent(in) :: jd_tdb
    real(dp), intent(out) :: r(3), v(3)
    integer, intent(out) :: stat
    logical, intent(out) :: approximated
    integer :: tgt
    real(dp) :: et, rb(3), vb(3), rs(3), vs(3)
    r = 0.0_dp; v = 0.0_dp; approximated = .false.
    select case (naif)
    case (1:10, 199, 299, 301, 399); tgt = naif
    case (499);                      tgt = 4
    case (599, 699, 799, 899, 999);  tgt = naif / 100; approximated = .true.
    case default
      stat = ARES_ERR_INPUT; return
    end select
    et = et_from_jd(jd_tdb)
    call ssb_state(tgt, et, rb, vb, stat); if (stat /= ARES_OK) return
    call ssb_state(10, et, rs, vs, stat);  if (stat /= ARES_OK) return
    r = equatorial_to_ecliptic(rb - rs)
    v = equatorial_to_ecliptic(vb - vs)
  end subroutine spk_helio

  subroutine ssb_state(tgt, et, r, v, stat)
    integer, intent(in) :: tgt
    real(dp), intent(in) :: et
    real(dp), intent(out) :: r(3), v(3)
    integer, intent(out) :: stat
    integer :: body, ctr, hops
    real(dp) :: r1(3), v1(3)
    r = 0.0_dp; v = 0.0_dp; body = tgt
    do hops = 1, 8
      if (body == 0) then
        stat = ARES_OK; return
      end if
      call spk%state_rel(body, et, ctr, r1, v1, stat)
      if (stat /= ARES_OK) return
      r = r + r1; v = v + v1
      body = ctr
    end do
    stat = ARES_ERR_INPUT          ! chain did not reach the SSB
  end subroutine ssb_state

  !> Heliocentric state of body 'naif' at jd_tdb.
  !>  model_used  model actually used (EPHEM_APPROX or EPHEM_TABLE)
  !>  approximated  .true. when the body was substituted (e.g. Earth -> EMB in approx model)
  subroutine ephem_state(naif, jd_tdb, model, frame, r, v, model_used, stat, approximated)
    integer, intent(in) :: naif, model, frame
    real(dp), intent(in) :: jd_tdb
    real(dp), intent(out) :: r(3), v(3)
    integer, intent(out) :: model_used, stat
    logical, intent(out), optional :: approximated
    integer :: k, ib
    logical :: approx_sub

    r = 0.0_dp; v = 0.0_dp; model_used = 0; approx_sub = .false.
    if (present(approximated)) approximated = .false.
    if (frame /= FRAME_ECLIPJ2000 .and. frame /= FRAME_ICRF) then
      stat = ARES_ERR_INPUT; return
    end if
    if (naif == 10) then
      model_used = model; stat = ARES_OK
      return
    end if

    stat = ARES_ERR_INPUT
    if (model == EPHEM_SPK .or. model == EPHEM_AUTO) then
      if (spk_available()) then
        call spk_helio(naif, jd_tdb, r, v, stat, approx_sub)
        if (stat == ARES_OK) model_used = EPHEM_SPK
      else
        stat = ARES_ERR_IO
      end if
      if (model == EPHEM_SPK) then
        if (stat /= ARES_OK) return
        if (frame == FRAME_ICRF) then
          r = ecliptic_to_equatorial(r); v = ecliptic_to_equatorial(v)
        end if
        if (present(approximated)) approximated = approx_sub
        return
      end if
      if (stat == ARES_OK) then
        if (frame == FRAME_ICRF) then
          r = ecliptic_to_equatorial(r); v = ecliptic_to_equatorial(v)
        end if
        if (present(approximated)) approximated = approx_sub
        return
      end if
      approx_sub = .false.
    end if
    if (model == EPHEM_TABLE .or. model == EPHEM_AUTO) then
      k = get_table(naif)
      if (k > 0) then
        if (slots(k)%tab%covers(jd_tdb)) then
          call slots(k)%tab%state(jd_tdb, r, v, stat)
          model_used = EPHEM_TABLE
        else
          stat = ARES_ERR_DOMAIN
        end if
      else
        stat = ARES_ERR_IO
      end if
      if (model == EPHEM_TABLE .and. stat /= ARES_OK) return
    end if

    if (model == EPHEM_APPROX .or. (model == EPHEM_AUTO .and. stat /= ARES_OK)) then
      select case (naif)
      case (1:8);   ib = naif
      case (199);   ib = 1
      case (299);   ib = 2
      case (399);   ib = 3; approx_sub = .true.
      case (499);   ib = 4
      case default
        stat = ARES_ERR_INPUT; return
      end select
      call approx_state_ecl(ib, jd_tdb, r, v, stat)
      if (stat /= ARES_OK) return
      model_used = EPHEM_APPROX
    end if

    if (stat /= ARES_OK) return
    if (frame == FRAME_ICRF) then
      r = ecliptic_to_equatorial(r)
      v = ecliptic_to_equatorial(v)
    end if
    if (present(approximated)) approximated = approx_sub
  end subroutine ephem_state
end module ares_ephemeris
