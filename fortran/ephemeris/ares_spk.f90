!> ARES by NuRichter — native reader for JPL/NAIF SPK kernels (DAF architecture, SPK type 2).
!>
!> Independent implementation from the NAIF format specifications (no SPICE code used):
!>  * DAF Required Reading (daf.req): file record (LOCIDW, ND, NI, FWARD, LOCFMT), summary records
!>    (NEXT, PREV, NSUM, packed summaries of ND doubles + NI integers), double-word addressing.
!>  * SPK Required Reading (spk.req): segment descriptor (ET begin/end; target, center, frame, type,
!>    initial/final address); type 2 = Chebyshev position records [MID, RADIUS, X, Y, Z coefficients]
!>    with trailing directory [INIT, INTLEN, RSIZE, N]; velocity by differentiating the polynomial.
!> Supported: little-endian ("LTL-IEEE") files, SPK type 2 (all segments of DE440s/DE442s).
!> Segment data are loaded into memory on first use (lazy), so evaluation is thread-safe and fast;
!> only segments that are actually used occupy memory. Binary reads go through C stdio
!> (ares_binfile) because of a MinGW gfortran runtime defect with unformatted I/O (see there).
!> Times: ET = TDB seconds past J2000. Output frame: the kernel's (J2000 equatorial for JPL DE).
module ares_spk
  use, intrinsic :: iso_fortran_env, only: int32, int64, int8
  use ares_binfile, only: binfile_t
  use ares_kinds, only: dp
  use ares_constants, only: SEC_PER_DAY, JD_J2000
  use ares_status
  implicit none
  private

  type, public :: spk_segment_t
    integer :: target = 0, center = 0, frame = 0, dtype = 0
    integer :: a0 = 0, a1 = 0                 !< initial / final double-word address (1-based)
    real(dp) :: et0 = 0.0_dp, et1 = 0.0_dp    !< coverage [s past J2000 TDB]
    real(dp) :: init = 0.0_dp, intlen = 0.0_dp
    integer :: rsize = 0, n = 0, ncoef = 0
    logical :: loaded = .false.
    real(dp), allocatable :: data(:)          !< records only (directory stripped)
  end type spk_segment_t

  type, public :: spk_kernel_t
    character(len=:), allocatable :: path
    character(len=60) :: ifname = ''
    integer :: nseg = 0
    type(spk_segment_t), allocatable :: seg(:)
    logical :: opened = .false.
  contains
    procedure :: open => spk_open
    procedure :: state_rel => spk_state_rel
    procedure :: find => spk_find
  end type spk_kernel_t

  public :: et_from_jd

contains

  pure elemental real(dp) function et_from_jd(jd_tdb)
    real(dp), intent(in) :: jd_tdb
    et_from_jd = (jd_tdb - JD_J2000) * SEC_PER_DAY
  end function et_from_jd

  !> Read the file record and all segment descriptors (segment data are loaded lazily).
  subroutine spk_open(self, path, stat)
    class(spk_kernel_t), intent(inout) :: self
    character(len=*), intent(in) :: path
    integer, intent(out) :: stat
    integer :: ios, nd, ni, fward, rec, nsum, k, ss, off
    character(len=8) :: locidw, locfmt
    real(dp) :: drec(128), dirv(4)
    integer(int32) :: irec(256)
    integer(int8) :: b(1024)
    type(spk_segment_t), allocatable :: tmp(:)
    type(binfile_t) :: f

    stat = ARES_ERR_IO
    call f%open(path, ios)
    if (ios /= ARES_OK) return
    call f%read_bytes(0_int64, b, ios)
    if (ios /= ARES_OK) then
      call f%close(); return
    end if
    locidw = transfer(b(1:8), locidw)
    nd = transfer(b(9:12), nd); ni = transfer(b(13:16), ni)
    self%ifname = transfer(b(17:76), self%ifname)
    fward = transfer(b(77:80), fward)
    locfmt = transfer(b(89:96), locfmt)
    if (locidw(1:7) /= 'DAF/SPK' .or. locfmt /= 'LTL-IEEE' .or. nd /= 2 .or. ni /= 6) then
      call f%close(); return
    end if
    ss = nd + (ni + 1) / 2                  ! summary size in double words (= 5 for SPK)
    allocate(self%seg(64)); self%nseg = 0
    rec = fward
    do while (rec > 0)
      call f%read_bytes(int(rec - 1, int64)*1024, b, ios)
      if (ios /= ARES_OK) then
        call f%close(); return
      end if
      drec = transfer(b, drec)
      irec = transfer(b, irec)
      nsum = nint(drec(3))
      do k = 0, nsum - 1
        off = 3 + k*ss                      ! 0-based double-word offset of this summary
        if (self%nseg == size(self%seg)) then
          allocate(tmp(2*size(self%seg))); tmp(1:self%nseg) = self%seg(1:self%nseg)
          call move_alloc(tmp, self%seg)
        end if
        self%nseg = self%nseg + 1
        associate (s => self%seg(self%nseg))
          s%et0 = drec(off + 1); s%et1 = drec(off + 2)
          ! integers start at double word off+2 (0-based) -> int32 index 2*(off+2)+1 (1-based)
          s%target = irec(2*(off+2) + 1); s%center = irec(2*(off+2) + 2)
          s%frame  = irec(2*(off+2) + 3); s%dtype  = irec(2*(off+2) + 4)
          s%a0     = irec(2*(off+2) + 5); s%a1     = irec(2*(off+2) + 6)
          if (s%dtype == 2) then
            call f%read_doubles(int(s%a1 - 4, int64)*8, dirv, ios)
            s%init = dirv(1); s%intlen = dirv(2); s%rsize = nint(dirv(3)); s%n = nint(dirv(4))
            s%ncoef = (s%rsize - 2) / 3
            if (ios /= ARES_OK .or. s%n < 1 .or. s%rsize < 5 .or. s%a1 - s%a0 + 1 /= s%rsize*s%n + 4) then
              call f%close(); stat = ARES_ERR_IO; return
            end if
          end if
        end associate
      end do
      rec = nint(drec(1))                   ! NEXT summary record (0 = none)
    end do
    call f%close()
    self%path = path
    self%opened = .true.
    stat = ARES_OK
  end subroutine spk_open

  !> Index of the type-2 segment for target covering et (0 if none).
  integer function spk_find(self, target, et) result(k)
    class(spk_kernel_t), intent(in) :: self
    integer, intent(in) :: target
    real(dp), intent(in) :: et
    integer :: i
    k = 0
    do i = self%nseg, 1, -1                  ! later segments take precedence (DAF convention)
      if (self%seg(i)%target == target .and. self%seg(i)%dtype == 2 .and. &
          et >= self%seg(i)%et0 .and. et <= self%seg(i)%et1) then
        k = i; return
      end if
    end do
  end function spk_find

  subroutine load_segment(self, k, stat)
    class(spk_kernel_t), intent(inout) :: self
    integer, intent(in) :: k
    integer, intent(out) :: stat
    integer :: ios, nwords
    type(binfile_t) :: f
    stat = ARES_OK
    !$omp critical (ares_spk_load)
    if (.not. self%seg(k)%loaded) then
      nwords = self%seg(k)%rsize * self%seg(k)%n
      allocate(self%seg(k)%data(nwords))
      call f%open(self%path, ios)
      if (ios == ARES_OK) call f%read_doubles(int(self%seg(k)%a0 - 1, int64)*8, self%seg(k)%data, ios)
      call f%close()
      if (ios == ARES_OK) then
        self%seg(k)%loaded = .true.
      else
        deallocate(self%seg(k)%data); stat = ARES_ERR_IO
      end if
    end if
    !$omp end critical (ares_spk_load)
  end subroutine load_segment

  !> State of target relative to its segment center at et. r [km], v [km/s], kernel frame.
  subroutine spk_state_rel(self, target, et, center, r, v, stat)
    class(spk_kernel_t), intent(inout) :: self
    integer, intent(in) :: target
    real(dp), intent(in) :: et
    integer, intent(out) :: center, stat
    real(dp), intent(out) :: r(3), v(3)
    integer :: k, idx, base, nc, c, j
    real(dp) :: x, t(0:63), dt(0:63)
    r = 0.0_dp; v = 0.0_dp; center = -1
    k = self%find(target, et)
    if (k == 0) then
      stat = ARES_ERR_DOMAIN; return
    end if
    if (.not. self%seg(k)%loaded) then
      call load_segment(self, k, stat)
      if (stat /= ARES_OK) return
    end if
    associate (s => self%seg(k))
      center = s%center
      idx = min(s%n - 1, max(0, int((et - s%init) / s%intlen)))
      base = idx * s%rsize                  ! 0-based offset of the record
      nc = s%ncoef
      if (nc > 64) then
        stat = ARES_ERR_INPUT; return
      end if
      x = (et - s%data(base + 1)) / s%data(base + 2)
      t(0) = 1.0_dp; dt(0) = 0.0_dp
      if (nc > 1) then
        t(1) = x; dt(1) = 1.0_dp
      end if
      do j = 2, nc - 1
        t(j) = 2.0_dp*x*t(j-1) - t(j-2)
        dt(j) = 2.0_dp*t(j-1) + 2.0_dp*x*dt(j-1) - dt(j-2)
      end do
      do c = 1, 3
        r(c) = dot_product(s%data(base + 3 + (c-1)*nc : base + 2 + c*nc), t(0:nc-1))
        v(c) = dot_product(s%data(base + 3 + (c-1)*nc : base + 2 + c*nc), dt(0:nc-1)) / s%data(base + 2)
      end do
    end associate
    stat = ARES_OK
  end subroutine spk_state_rel
end module ares_spk
