!> Validation: U.S. Standard Atmosphere 1976 implementation against the printed standard.
!> Reference values were read from the scanned NTRS 19770009539 (Table I, geopotential-indexed pages,
!> PDF pages 69/73/77/79/81). The scan crops the decimal exponents; they follow unambiguously from the
!> magnitudes (e.g. 6.9221 mb x 10^2). Printed to 5 significant figures -> relative tolerance 1e-4 for P and
!> rho, 5e-4 K for T (3 decimals printed).
program val_atmosphere
  use ares_kinds, only: dp
  use ares_status
  use ares_atm_ussa76
  use ares_testkit
  implicit none
  type(atm_state_t) :: s, s1, s2
  integer :: st, k
  real(dp), parameter :: H(5)   = [3.100_dp, 11.100_dp, 27.100_dp, 38.400_dp, 61.000_dp]       ! km'
  real(dp), parameter :: ZREF(5) = [3.102_dp, 11.119_dp, 27.216_dp, 38.633_dp, 61.591_dp]     ! km (rounded to m)
  real(dp), parameter :: TREF(5) = [268.000_dp, 216.650_dp, 223.750_dp, 246.570_dp, 242.650_dp]
  real(dp), parameter :: PREF(5) = [6.9221e4_dp, 2.2277e4_dp, 1.8194e3_dp, 3.4570e2_dp, 1.7660e1_dp]  ! Pa
  real(dp), parameter :: RREF(5) = [8.9980e-1_dp, 3.5822e-1_dp, 2.8328e-2_dp, 4.8844e-3_dp, 2.5355e-4_dp]
  real(dp) :: worst
  real(dp), parameter :: HBASE(6) = [11.0_dp, 20.0_dp, 32.0_dp, 47.0_dp, 51.0_dp, 71.0_dp]

  call tk_begin('val_atmosphere')
  call tk_check_le('sum F_i M_i (Table 3) rounds to M0 = 28.9644 (Table 10)', abs(ussa76_m0() - 28.9644_dp), 5.0e-5_dp, &
       'kg/kmol', 'unnormalised sum, as in the standard')
  call ussa76(0.0_dp, s, st)
  call tk_check_le('sea level: P = 101325 Pa', abs(s%p_pa - 101325.0_dp), 1.0e-9_dp, 'Pa')
  call tk_check_le('sea level: rho = 1.2250 kg/m^3 (Table 10)', abs(s%rho - 1.2250_dp), 5.0e-5_dp, 'kg/m^3')
  call tk_check_le('sea level: a = 340.294 m/s (Table 10)', abs(s%a_ms - 340.294_dp), 5.0e-4_dp, 'm/s')
  call tk_check_le('sea level: mu = 1.7894e-5 kg/(m s) (Table 10)', abs(s%mu/1.7894e-5_dp - 1.0_dp), 5.0e-5_dp, 'relative')

  do k = 1, 5
    call ussa76_from_h(H(k), s, st)
    call tk_check_le('H = ' // ftoa(H(k)) // ' km: geometric Z vs table', abs(s%z_km - ZREF(k)), 5.0e-4_dp, 'km', &
         'table Z rounded to 1 m')
    call tk_check_le('H = ' // ftoa(H(k)) // ' km: T vs Table I', abs(s%t_k - TREF(k)), 5.0e-4_dp, 'K')
    call tk_check_le('H = ' // ftoa(H(k)) // ' km: P vs Table I', abs(s%p_pa/PREF(k) - 1.0_dp), 1.0e-4_dp, 'relative')
    call tk_check_le('H = ' // ftoa(H(k)) // ' km: rho vs Table I', abs(s%rho/RREF(k) - 1.0_dp), 1.0e-4_dp, 'relative')
  end do

  ! continuity at every layer base (pressure and temperature must be continuous)
  worst = 0.0_dp
  do k = 1, 6
    call ussa76_from_h(HBASE(k) - 1.0e-9_dp, s1, st)
    call ussa76_from_h(HBASE(k) + 1.0e-9_dp, s2, st)
    worst = max(worst, abs(s2%p_pa/s1%p_pa - 1.0_dp) + abs(s2%tm_k - s1%tm_k))
  end do
  call tk_check_le('continuity across layer bases (P relative + T_M absolute)', worst, 1.0e-8_dp)
  call ussa76(80.0_dp, s1, st); call ussa76(86.0_dp, s2, st)
  call tk_check_le('M/M0 at 86 km = 0.999579 (Table 8)', abs(s2%m_ratio - 0.999579_dp), 1.0e-9_dp)
  call tk_check_le('M/M0 at 80 km = 1 (Table 8)', abs(s1%m_ratio - 1.0_dp), 1.0e-12_dp)
  call ussa76(90.0_dp, s, st)
  call tk_check_true('Z = 90 km rejected (model valid to 86 km)', st == ARES_ERR_DOMAIN)
  call tk_end()

contains
  function ftoa(x) result(r)
    real(dp), intent(in) :: x
    character(len=:), allocatable :: r
    character(len=16) :: b
    write(b, '(f8.3)') x
    r = trim(adjustl(b))
  end function ftoa
end program val_atmosphere
