!> ARES by NuRichter — small I/O helpers (number formatting, JSON fragments).
module ares_io
  use ares_kinds, only: dp
  use, intrinsic :: ieee_arithmetic, only: ieee_is_nan, ieee_is_finite
  implicit none
  private
  public :: fmt_real, json_kv_real, json_kv_int, json_kv_str, json_kv_bool, json_vec3

contains

  !> Shortest round-trip-safe representation (17 significant digits), JSON-compatible.
  function fmt_real(x) result(s)
    real(dp), intent(in) :: x
    character(len=:), allocatable :: s
    character(len=40) :: buf
    if (ieee_is_nan(x) .or. .not. ieee_is_finite(x)) then
      s = 'null'
      return
    end if
    write(buf, '(es24.16e3)') x
    s = trim(adjustl(buf))
  end function fmt_real

  function json_kv_real(k, x) result(s)
    character(len=*), intent(in) :: k
    real(dp), intent(in) :: x
    character(len=:), allocatable :: s
    s = '"' // k // '": ' // fmt_real(x)
  end function json_kv_real

  function json_kv_int(k, i) result(s)
    character(len=*), intent(in) :: k
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    character(len=24) :: buf
    write(buf, '(i0)') i
    s = '"' // k // '": ' // trim(buf)
  end function json_kv_int

  function json_kv_str(k, v) result(s)
    character(len=*), intent(in) :: k, v
    character(len=:), allocatable :: s
    s = '"' // k // '": "' // escape(v) // '"'
  end function json_kv_str

  function json_kv_bool(k, b) result(s)
    character(len=*), intent(in) :: k
    logical, intent(in) :: b
    character(len=:), allocatable :: s
    if (b) then
      s = '"' // k // '": true'
    else
      s = '"' // k // '": false'
    end if
  end function json_kv_bool

  function json_vec3(k, v) result(s)
    character(len=*), intent(in) :: k
    real(dp), intent(in) :: v(3)
    character(len=:), allocatable :: s
    s = '"' // k // '": [' // fmt_real(v(1)) // ', ' // fmt_real(v(2)) // ', ' // fmt_real(v(3)) // ']'
  end function json_vec3

  function escape(v) result(s)
    character(len=*), intent(in) :: v
    character(len=:), allocatable :: s
    integer :: i
    s = ''
    do i = 1, len(v)
      select case (v(i:i))
      case ('"');  s = s // '\"'
      case ('\');  s = s // '\\'
      case default
        if (iachar(v(i:i)) < 32) then
          s = s // ' '
        else
          s = s // v(i:i)
        end if
      end select
    end do
  end function escape
end module ares_io
