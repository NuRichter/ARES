!> ARES by NuRichter — version and build identification.
module ares_version
  implicit none
  private
  character(len=*), parameter, public :: ARES_VERSION_STRING = '0.1.0-dev'
  character(len=*), parameter, public :: ARES_PRODUCT = 'ARES by NuRichter'
  character(len=*), parameter, public :: ARES_TAGLINE = 'Crafted by NuRichter Workspace'
  public :: ares_build_info
contains
  function ares_build_info() result(s)
    use, intrinsic :: iso_fortran_env, only: compiler_version
    character(len=:), allocatable :: s
    s = ARES_PRODUCT // ' ' // ARES_VERSION_STRING // ' | ' // compiler_version()
  end function ares_build_info
end module ares_version
