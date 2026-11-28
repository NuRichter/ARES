!> ARES benchmark: porkchop throughput (Lambert transfers per second) vs OpenMP thread count.
!> Compute only (no I/O). Grid: 2026 window, 0.25-day steps (737 x 1601 = 1.18e6 transfers).
program bench_porkchop
  use ares_kinds, only: dp
  use ares_time, only: jd_from_calendar
  use ares_ephemeris
  use ares_transfer
  use omp_lib
  implicit none
  type(transfer_config_t) :: cfg
  integer, parameter :: ND = 737, NT = 1601
  real(dp), allocatable :: c3(:,:), va(:,:), dv(:,:)
  integer, allocatable :: sg(:,:)
  integer :: k, nth(5) = [1, 2, 4, 6, 12], rep
  real(dp) :: t0, t1, best, ref
  allocate(c3(ND, NT), va(ND, NT), dv(ND, NT), sg(ND, NT))
  cfg%ephem_model = EPHEM_TABLE
  call ephem_preload([399, 499])
  write(*, '(a,i0,a,i0,a,i0)') 'grid ', ND, ' x ', NT, ' = ', ND*NT
  write(*, '(a)') 'threads  best_wall_s  transfers_per_s  speedup'
  ref = 0.0_dp
  do k = 1, size(nth)
    if (nth(k) > omp_get_num_procs()) cycle
    call omp_set_num_threads(nth(k))
    best = huge(1.0_dp)
    do rep = 1, 3
      t0 = omp_get_wtime()
      call porkchop(cfg, jd_from_calendar(2026, 8, 1), 0.25_dp, ND, 100.0_dp, 0.25_dp, NT, c3, va, dv, sg)
      t1 = omp_get_wtime()
      best = min(best, t1 - t0)
    end do
    if (k == 1) ref = best
    write(*, '(i7,f13.3,es17.4,f9.2)') nth(k), best, real(ND*NT, dp)/best, ref/best
  end do
  write(*, '(a,f10.4)') 'checksum min C3 = ', minval(c3, mask=(sg == 0))
end program bench_porkchop
