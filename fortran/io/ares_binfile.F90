!> ARES by NuRichter — binary file reading through C stdio (ISO_C_BINDING).
!>
!> Why not Fortran unformatted I/O: with the MinGW-w64 gfortran 16.2 runtime used for ARES, any
!> unformatted read (stream or direct access) corrupts later *formatted internal* reads in the same
!> process (e.g. read(line,*) x returns 2458849.0 for '2458849.5'). Reproduced in 20 lines on
!> 2026-11-29; closest upstream reports: GCC PR 121759 (formatted reads lose decimal digits after a
!> binary stream read, Windows/MinGW) and PR 126116 (internal I/O vs NEWUNIT state). ARES parses CSV
!> and ISO-8601 text with internal reads, so binary data is read with fopen/fread instead.
!> See docs/research/ENGINEERING_DECISION_LOG.md D-011. Regression check: tests/.../val_spk.f90.
module ares_binfile
  use, intrinsic :: iso_c_binding
  use ares_status
  implicit none
  private

  interface
    function c_fopen(path, mode) bind(C, name='fopen') result(f)
      import :: c_ptr, c_char
      character(kind=c_char), intent(in) :: path(*), mode(*)
      type(c_ptr) :: f
    end function c_fopen
    function c_fclose(f) bind(C, name='fclose') result(r)
      import :: c_ptr, c_int
      type(c_ptr), value :: f
      integer(c_int) :: r
    end function c_fclose
    function c_fread(buf, sz, n, f) bind(C, name='fread') result(r)
      import :: c_ptr, c_size_t
      type(c_ptr), value :: buf, f
      integer(c_size_t), value :: sz, n
      integer(c_size_t) :: r
    end function c_fread
#ifdef _WIN32
    function c_fseek64(f, off, whence) bind(C, name='_fseeki64') result(r)
#else
    function c_fseek64(f, off, whence) bind(C, name='fseeko') result(r)
#endif
      import :: c_ptr, c_int, c_int64_t
      type(c_ptr), value :: f
      integer(c_int64_t), value :: off
      integer(c_int), value :: whence
      integer(c_int) :: r
    end function c_fseek64
  end interface

  type, public :: binfile_t
    type(c_ptr) :: fp = c_null_ptr
  contains
    procedure :: open => bf_open
    procedure :: close => bf_close
    procedure :: read_bytes => bf_read_bytes
    procedure :: read_doubles => bf_read_doubles
  end type binfile_t

contains

  subroutine bf_open(self, path, stat)
    class(binfile_t), intent(inout) :: self
    character(len=*), intent(in) :: path
    integer, intent(out) :: stat
    self%fp = c_fopen(trim(path) // c_null_char, 'rb' // c_null_char)
    if (c_associated(self%fp)) then
      stat = ARES_OK
    else
      stat = ARES_ERR_IO
    end if
  end subroutine bf_open

  subroutine bf_close(self)
    class(binfile_t), intent(inout) :: self
    integer(c_int) :: r
    if (c_associated(self%fp)) r = c_fclose(self%fp)
    self%fp = c_null_ptr
  end subroutine bf_close

  !> Read size(b) bytes starting at 0-based byte offset off.
  subroutine bf_read_bytes(self, off, b, stat)
    class(binfile_t), intent(inout) :: self
    integer(c_int64_t), intent(in) :: off
    integer(c_int8_t), intent(out), target, contiguous :: b(:)
    integer, intent(out) :: stat
    stat = ARES_ERR_IO
    if (.not. c_associated(self%fp)) return
    if (c_fseek64(self%fp, off, 0_c_int) /= 0) return
    if (c_fread(c_loc(b), 1_c_size_t, int(size(b), c_size_t), self%fp) /= int(size(b), c_size_t)) return
    stat = ARES_OK
  end subroutine bf_read_bytes

  !> Read size(d) native (little-endian IEEE) doubles starting at 0-based byte offset off.
  subroutine bf_read_doubles(self, off, d, stat)
    class(binfile_t), intent(inout) :: self
    integer(c_int64_t), intent(in) :: off
    real(c_double), intent(out), target, contiguous :: d(:)
    integer, intent(out) :: stat
    stat = ARES_ERR_IO
    if (.not. c_associated(self%fp)) return
    if (c_fseek64(self%fp, off, 0_c_int) /= 0) return
    if (c_fread(c_loc(d), 8_c_size_t, int(size(d), c_size_t), self%fp) /= int(size(d), c_size_t)) return
    stat = ARES_OK
  end subroutine bf_read_doubles
end module ares_binfile
