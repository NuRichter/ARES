!> ARES by NuRichter — numeric kinds.
!> All scientific computation uses IEEE-754 binary64 (real64).
module ares_kinds
  use, intrinsic :: iso_fortran_env, only: real64, int32, int64
  implicit none
  private

  integer, parameter, public :: dp = real64   !< working precision (binary64)
  integer, parameter, public :: i4 = int32
  integer, parameter, public :: i8 = int64
end module ares_kinds
