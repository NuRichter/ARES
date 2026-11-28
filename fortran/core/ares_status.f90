!> ARES by NuRichter — status codes shared by the Fortran core and the C API.
!> Codes are stable: the Python bindings mirror them.
module ares_status
  implicit none
  private

  integer, parameter, public :: ARES_OK               = 0
  integer, parameter, public :: ARES_ERR_INPUT        = 1   !< invalid argument
  integer, parameter, public :: ARES_ERR_CONVERGENCE  = 2   !< iteration did not converge
  integer, parameter, public :: ARES_ERR_NO_SOLUTION  = 3   !< problem has no solution for these inputs
  integer, parameter, public :: ARES_ERR_DOMAIN       = 4   !< outside model validity range
  integer, parameter, public :: ARES_ERR_IO           = 5   !< file / data error
  integer, parameter, public :: ARES_ERR_STEP_LIMIT   = 6   !< integrator exceeded step budget
  integer, parameter, public :: ARES_ERR_STEP_SIZE    = 7   !< integrator step size underflow
  integer, parameter, public :: ARES_ERR_SINGULAR     = 8   !< geometric singularity

  public :: ares_status_message

contains

  pure function ares_status_message(code) result(msg)
    integer, intent(in) :: code
    character(len=:), allocatable :: msg
    select case (code)
    case (ARES_OK);              msg = 'OK'
    case (ARES_ERR_INPUT);       msg = 'invalid input argument'
    case (ARES_ERR_CONVERGENCE); msg = 'iteration did not converge'
    case (ARES_ERR_NO_SOLUTION); msg = 'no solution exists for the given inputs'
    case (ARES_ERR_DOMAIN);      msg = 'input outside model validity range'
    case (ARES_ERR_IO);          msg = 'file or data error'
    case (ARES_ERR_STEP_LIMIT);  msg = 'integrator exceeded maximum number of steps'
    case (ARES_ERR_STEP_SIZE);   msg = 'integrator step size fell below minimum'
    case (ARES_ERR_SINGULAR);    msg = 'geometric singularity (e.g. 180 deg transfer plane undefined)'
    case default;                msg = 'unknown status code'
    end select
  end function ares_status_message
end module ares_status
