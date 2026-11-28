!> ARES by NuRichter — tabulated ephemeris with cubic Hermite interpolation.
!>
!> Reads the ARES CSV ephemeris format produced by tools/horizons_to_csv.py:
!>   '#' comment lines, one column-header line, then rows
!>   jd_tdb,x_km,y_km,z_km,vx_kms,vy_kms,vz_kms   (heliocentric, ecliptic J2000)
!> Interpolation uses position and velocity at the two bracketing nodes (piecewise cubic
!> Hermite, C1-continuous, exact at nodes). Step need not be uniform; a uniform step
!> enables O(1) lookup.
module ares_ephem_table
  use ares_kinds, only: dp
  use ares_constants, only: SEC_PER_DAY
  use ares_status
  implicit none
  private

  type, public :: ephem_table_t
    integer :: naif_id = 0
    integer :: n = 0
    logical :: uniform = .false.
    real(dp) :: step_days = 0.0_dp
    real(dp), allocatable :: jd(:)
    real(dp), allocatable :: st(:,:)   !< (6, n): km, km/s
    character(len=:), allocatable :: source_file
  contains
    procedure :: load => table_load
    procedure :: state => table_state
    procedure :: covers => table_covers
  end type ephem_table_t

contains

  subroutine table_load(self, path, naif_id, stat)
    class(ephem_table_t), intent(inout) :: self
    character(len=*), intent(in) :: path
    integer, intent(in) :: naif_id
    integer, intent(out) :: stat
    integer :: u, ios, n, i, cap
    character(len=512) :: line
    real(dp) :: row(7)
    real(dp), allocatable :: jd(:), st(:,:), tmpj(:), tmps(:,:)
    logical :: header_seen

    stat = ARES_ERR_IO
    open(newunit=u, file=path, status='old', action='read', iostat=ios)
    if (ios /= 0) return
    cap = 4096
    allocate(jd(cap), st(6, cap))
    n = 0
    header_seen = .false.
    do
      read(u, '(a)', iostat=ios) line
      if (ios /= 0) exit
      if (len_trim(line) == 0) cycle
      if (line(1:1) == '#') cycle
      if (.not. header_seen) then
        if (index(line, 'jd_tdb') /= 1) then
          close(u); return
        end if
        header_seen = .true.
        cycle
      end if
      read(line, *, iostat=ios) row
      if (ios /= 0) then
        close(u); return
      end if
      if (n == cap) then
        cap = 2*cap
        allocate(tmpj(cap), tmps(6, cap))
        tmpj(1:n) = jd(1:n); tmps(:, 1:n) = st(:, 1:n)
        call move_alloc(tmpj, jd); call move_alloc(tmps, st)
      end if
      n = n + 1
      jd(n) = row(1)
      st(:, n) = row(2:7)
    end do
    close(u)
    if (n < 2) return
    do i = 2, n
      if (jd(i) <= jd(i-1)) return
    end do
    self%naif_id = naif_id
    self%n = n
    self%jd = jd(1:n)
    self%st = st(:, 1:n)
    self%step_days = (jd(n) - jd(1)) / real(n - 1, dp)
    self%uniform = all(abs((jd(2:n) - jd(1:n-1)) - self%step_days) < 1.0e-9_dp)
    self%source_file = path
    stat = ARES_OK
  end subroutine table_load

  pure logical function table_covers(self, jd_tdb)
    class(ephem_table_t), intent(in) :: self
    real(dp), intent(in) :: jd_tdb
    table_covers = .false.
    if (self%n < 2) return
    table_covers = (jd_tdb >= self%jd(1) .and. jd_tdb <= self%jd(self%n))
  end function table_covers

  !> Interpolated state. Position [km], velocity [km/s].
  pure subroutine table_state(self, jd_tdb, r, v, stat)
    class(ephem_table_t), intent(in) :: self
    real(dp), intent(in) :: jd_tdb
    real(dp), intent(out) :: r(3), v(3)
    integer, intent(out) :: stat
    integer :: i, lo, hi, mid
    real(dp) :: hs, s, h00, h10, h01, h11, d00, d10, d01, d11
    real(dp) :: p0(3), p1(3), m0(3), m1(3)

    r = 0.0_dp; v = 0.0_dp
    if (.not. self%covers(jd_tdb)) then
      stat = ARES_ERR_DOMAIN; return
    end if
    if (self%uniform) then
      i = min(self%n - 1, 1 + int((jd_tdb - self%jd(1)) / self%step_days))
    else
      lo = 1; hi = self%n
      do while (hi - lo > 1)
        mid = (lo + hi) / 2
        if (self%jd(mid) <= jd_tdb) then
          lo = mid
        else
          hi = mid
        end if
      end do
      i = lo
    end if
    hs = (self%jd(i+1) - self%jd(i)) * SEC_PER_DAY      ! interval [s]
    s = (jd_tdb - self%jd(i)) / (self%jd(i+1) - self%jd(i))
    p0 = self%st(1:3, i);   m0 = self%st(4:6, i) * hs
    p1 = self%st(1:3, i+1); m1 = self%st(4:6, i+1) * hs
    h00 = (1.0_dp + 2.0_dp*s)*(1.0_dp - s)**2
    h10 = s*(1.0_dp - s)**2
    h01 = s*s*(3.0_dp - 2.0_dp*s)
    h11 = s*s*(s - 1.0_dp)
    d00 = 6.0_dp*s*s - 6.0_dp*s
    d10 = 3.0_dp*s*s - 4.0_dp*s + 1.0_dp
    d01 = -6.0_dp*s*s + 6.0_dp*s
    d11 = 3.0_dp*s*s - 2.0_dp*s
    r = h00*p0 + h10*m0 + h01*p1 + h11*m1
    v = (d00*p0 + d10*m0 + d01*p1 + d11*m1) / hs
    stat = ARES_OK
  end subroutine table_state
end module ares_ephem_table
