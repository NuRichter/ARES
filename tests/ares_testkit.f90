!> ARES by NuRichter — minimal test/validation harness.
!>
!> Every check records: name, status (PASS / FAIL / WARNING / SKIPPED / NOT VALIDATED),
!> measured value, threshold, unit and a note. tk_end() prints a summary, writes a JSON report to
!> $ARES_REPORT_DIR/<suite>.json (if set) and stops with exit code 1 when any check FAILs.
module ares_testkit
  use ares_kinds, only: dp
  use ares_io, only: fmt_real, json_kv_str, json_kv_real
  implicit none
  private

  character(len=*), parameter, public :: S_PASS = 'PASS', S_FAIL = 'FAIL', S_WARN = 'WARNING', &
                                         S_SKIP = 'SKIPPED', S_NV = 'NOT VALIDATED'

  type :: rec_t
    character(len=:), allocatable :: name, status, unit, note
    real(dp) :: measured = 0.0_dp, threshold = 0.0_dp
  end type rec_t

  type(rec_t), allocatable, save :: recs(:)
  integer, save :: nrec = 0
  character(len=:), allocatable, save :: suite_name

  public :: tk_begin, tk_check_le, tk_check_true, tk_record, tk_end, tk_data_dir, tk_rand_seed
  public :: tk_check_band

contains

  subroutine tk_begin(suite)
    character(len=*), intent(in) :: suite
    suite_name = suite
    nrec = 0
    allocate(recs(64))
    write(*, '(a)') '=== ARES test suite: ' // suite
  end subroutine tk_begin

  function tk_data_dir() result(d)
    character(len=:), allocatable :: d
    character(len=1024) :: buf
    integer :: l, st
    call get_environment_variable('ARES_DATA_DIR', buf, length=l, status=st)
    if (st == 0 .and. l > 0) then
      d = trim(buf)
    else
      d = 'data'
    end if
  end function tk_data_dir

  !> Deterministic seeding for reproducible scenario generation.
  subroutine tk_rand_seed(seed)
    integer, intent(in) :: seed
    integer :: n, i
    integer, allocatable :: s(:)
    call random_seed(size=n)
    allocate(s(n))
    s = [(seed + 7919*i, i = 1, n)]
    call random_seed(put=s)
  end subroutine tk_rand_seed

  subroutine tk_record(name, status, measured, threshold, unit, note)
    character(len=*), intent(in) :: name, status
    real(dp), intent(in), optional :: measured, threshold
    character(len=*), intent(in), optional :: unit, note
    type(rec_t), allocatable :: tmp(:)
    type(rec_t) :: r
    if (nrec == size(recs)) then
      allocate(tmp(2*size(recs)))
      tmp(1:nrec) = recs(1:nrec)
      call move_alloc(tmp, recs)
    end if
    r%name = name; r%status = status
    r%unit = ''; r%note = ''
    if (present(measured)) r%measured = measured
    if (present(threshold)) r%threshold = threshold
    if (present(unit)) r%unit = unit
    if (present(note)) r%note = note
    nrec = nrec + 1
    recs(nrec) = r
    write(*, '(a8,1x,a,a,a,a,a,a,a)') '[' // status // ']', name, '  measured=', fmt_real(r%measured), &
         '  threshold=', fmt_real(r%threshold), ' ', r%unit
  end subroutine tk_record

  !> PASS if measured <= threshold (NaN fails).
  subroutine tk_check_le(name, measured, threshold, unit, note)
    character(len=*), intent(in) :: name
    real(dp), intent(in) :: measured, threshold
    character(len=*), intent(in), optional :: unit, note
    character(len=:), allocatable :: u, n
    u = ''; n = ''
    if (present(unit)) u = unit
    if (present(note)) n = note
    if (measured <= threshold) then
      call tk_record(name, S_PASS, measured, threshold, u, n)
    else
      call tk_record(name, S_FAIL, measured, threshold, u, n)
    end if
  end subroutine tk_check_le

  !> PASS if measured <= pass_thr, WARNING if <= warn_thr, else FAIL.
  subroutine tk_check_band(name, measured, pass_thr, warn_thr, unit, note)
    character(len=*), intent(in) :: name
    real(dp), intent(in) :: measured, pass_thr, warn_thr
    character(len=*), intent(in), optional :: unit, note
    character(len=:), allocatable :: u, n
    u = ''; n = ''
    if (present(unit)) u = unit
    if (present(note)) n = note
    if (measured <= pass_thr) then
      call tk_record(name, S_PASS, measured, pass_thr, u, n)
    else if (measured <= warn_thr) then
      call tk_record(name, S_WARN, measured, pass_thr, u, n)
    else
      call tk_record(name, S_FAIL, measured, pass_thr, u, n)
    end if
  end subroutine tk_check_band

  subroutine tk_check_true(name, cond, note)
    character(len=*), intent(in) :: name
    logical, intent(in) :: cond
    character(len=*), intent(in), optional :: note
    character(len=:), allocatable :: n
    n = ''
    if (present(note)) n = note
    if (cond) then
      call tk_record(name, S_PASS, 1.0_dp, 1.0_dp, '', n)
    else
      call tk_record(name, S_FAIL, 0.0_dp, 1.0_dp, '', n)
    end if
  end subroutine tk_check_true

  subroutine tk_end()
    integer :: i, np, nf, nw, ns, nn, u, l, st, ios
    character(len=1024) :: dir
    np = 0; nf = 0; nw = 0; ns = 0; nn = 0
    do i = 1, nrec
      select case (recs(i)%status)
      case (S_PASS); np = np + 1
      case (S_FAIL); nf = nf + 1
      case (S_WARN); nw = nw + 1
      case (S_SKIP); ns = ns + 1
      case default;  nn = nn + 1
      end select
    end do
    write(*, '(a,i0,a,i0,a,i0,a,i0,a,i0)') '=== summary ' // suite_name // ': PASS=', np, ' FAIL=', nf, &
         ' WARNING=', nw, ' SKIPPED=', ns, ' NOT_VALIDATED=', nn

    call get_environment_variable('ARES_REPORT_DIR', dir, length=l, status=st)
    if (st == 0 .and. l > 0) then
      open(newunit=u, file=trim(dir) // '/' // suite_name // '.json', status='replace', &
           action='write', iostat=ios)
      if (ios == 0) then
        write(u, '(a)') '{'
        write(u, '(a)') '  ' // json_kv_str('suite', suite_name) // ','
        write(u, '(a,i0,a,i0,a,i0,a,i0,a,i0,a)') '  "counts": {"PASS": ', np, ', "FAIL": ', nf, &
             ', "WARNING": ', nw, ', "SKIPPED": ', ns, ', "NOT_VALIDATED": ', nn, '},'
        write(u, '(a)') '  "checks": ['
        do i = 1, nrec
          write(u, '(a)', advance='no') '    {' // json_kv_str('name', recs(i)%name) // ', ' // &
               json_kv_str('status', recs(i)%status) // ', ' // &
               json_kv_real('measured', recs(i)%measured) // ', ' // &
               json_kv_real('threshold', recs(i)%threshold) // ', ' // &
               json_kv_str('unit', recs(i)%unit) // ', ' // json_kv_str('note', recs(i)%note) // '}'
          if (i < nrec) then
            write(u, '(a)') ','
          else
            write(u, '(a)') ''
          end if
        end do
        write(u, '(a)') '  ]'
        write(u, '(a)') '}'
        close(u)
      end if
    end if
    if (nf > 0) error stop 1
  end subroutine tk_end
end module ares_testkit
