!> Scientific validation: ephemeris models against JPL Horizons (DE441).
!>
!> 1. JPL approximate Keplerian model vs Horizons, 2020-2036 (20-day sampling), compared with the
!>    nominal errors published by JPL for 1800-2050 (heliocentric longitude, latitude, distance).
!> 2. Hermite interpolation error of the tabulated provider by leave-one-out on the daily tables.
!> 3. Earth (399) vs Earth-Moon barycenter (3) offset — size of the approximation made when the
!>    Keplerian model substitutes the EMB for the Earth.
program val_ephemeris
  use ares_kinds, only: dp
  use ares_constants, only: RAD2DEG, PI, TWO_PI
  use ares_status
  use ares_ephem_approx, only: approx_state_ecl
  use ares_ephem_table, only: ephem_table_t
  use ares_testkit
  implicit none
  integer, parameter :: NB = 5
  integer, parameter :: IDS(NB) = [1, 2, 3, 4, 5]
  character(len=8), parameter :: BNAME(NB) = [character(len=8) :: 'Mercury', 'Venus', 'EMB', 'Mars', &
                                              'Jupiter']
  ! JPL nominal errors 1800-2050: lon ["], lat ["], dist [km]
  real(dp), parameter :: NOM(3, NB) = reshape([15.0_dp, 1.0_dp, 1000.0_dp, 20.0_dp, 1.0_dp, 4000.0_dp, &
       20.0_dp, 8.0_dp, 6000.0_dp, 40.0_dp, 2.0_dp, 25000.0_dp, 400.0_dp, 10.0_dp, 600000.0_dp], [3, NB])
  type(ephem_table_t) :: ref, full, half
  real(dp) :: r(3), v(3), lonr, latr, lona, lata, dl, db, dr, mx(3), rms(3), rmsv, vmax
  integer :: b, i, st, n, nh
  character(len=16) :: sid
  real(dp) :: wr, wv, rr(3), vv(3)

  call tk_begin('val_ephemeris')

  do b = 1, NB
    write(sid, '(i0)') IDS(b)
    call ref%load(tk_data_dir() // '/ephemeris/validation/horizons_' // trim(sid) // '_20d.csv', IDS(b), st)
    if (st /= ARES_OK) then
      call tk_record(trim(BNAME(b)) // ' approx vs DE441', S_SKIP, note='reference file missing')
      cycle
    end if
    mx = 0.0_dp; rms = 0.0_dp; rmsv = 0.0_dp; vmax = 0.0_dp
    do i = 1, ref%n
      call approx_state_ecl(IDS(b), ref%jd(i), r, v, st)
      lonr = atan2(ref%st(2, i), ref%st(1, i)); latr = asin(ref%st(3, i)/norm2(ref%st(1:3, i)))
      lona = atan2(r(2), r(1));                 lata = asin(r(3)/norm2(r))
      dl = abs(modulo(lona - lonr + PI, TWO_PI) - PI) * RAD2DEG * 3600.0_dp
      db = abs(lata - latr) * RAD2DEG * 3600.0_dp
      dr = abs(norm2(r) - norm2(ref%st(1:3, i)))
      mx = max(mx, [dl, db, dr])
      rms = rms + [dl, db, dr]**2
      rmsv = rmsv + sum((v - ref%st(4:6, i))**2)
      vmax = max(vmax, norm2(v - ref%st(4:6, i)))
    end do
    rmsv = sqrt(rmsv / ref%n)
    rms = sqrt(rms / ref%n)
    ! JPL does not state whether its nominal errors are RMS or maxima. ARES treats them as RMS
    ! (PASS criterion) and reports maxima against 3x nominal (WARNING band) for transparency.
    call tk_check_le(trim(BNAME(b)) // ' approx vs DE441 2020-2036: RMS longitude error', rms(1), NOM(1, b), &
         'arcsec', 'threshold = JPL published nominal error (1800-2050), interpreted as RMS')
    call tk_check_le(trim(BNAME(b)) // ' approx vs DE441: RMS latitude error', rms(2), NOM(2, b), 'arcsec')
    call tk_check_le(trim(BNAME(b)) // ' approx vs DE441: RMS distance error', rms(3), NOM(3, b), 'km')
    call tk_check_band(trim(BNAME(b)) // ' approx vs DE441: max longitude error', mx(1), &
         NOM(1, b), 3.0_dp*NOM(1, b), 'arcsec', 'PASS if <= nominal, WARNING if <= 3x nominal')
    call tk_check_band(trim(BNAME(b)) // ' approx vs DE441: max latitude error', mx(2), NOM(2, b), &
         3.0_dp*NOM(2, b), 'arcsec')
    call tk_check_band(trim(BNAME(b)) // ' approx vs DE441: max distance error', mx(3), NOM(3, b), &
         3.0_dp*NOM(3, b), 'km')
    call tk_record(trim(BNAME(b)) // ' approx vs DE441: max velocity error', S_NV, vmax, 0.0_dp, 'km/s', &
         'no published velocity accuracy for the approximate model; informational')
  end do

  ! --- Hermite leave-one-out on daily tables (2-day node spacing, evaluated at skipped days)
  do b = 1, 2
    if (b == 1) then
      sid = '399'
    else
      sid = '499'
    end if
    call full%load(tk_data_dir() // '/ephemeris/processed/horizons_' // trim(sid) // '_daily.csv', 0, st)
    if (st /= ARES_OK) then
      call tk_record('Hermite leave-one-out ' // trim(sid), S_SKIP, note='daily table missing')
      cycle
    end if
    nh = (full%n + 1)/2
    half%n = nh
    half%jd = full%jd(1:full%n:2)
    half%st = full%st(:, 1:full%n:2)
    half%step_days = half%jd(2) - half%jd(1)
    half%uniform = .true.
    wr = 0.0_dp; wv = 0.0_dp; n = 0
    do i = 2, full%n - 1, 2
      call half%state(full%jd(i), rr, vv, st)
      if (st /= ARES_OK) cycle
      n = n + 1
      wr = max(wr, norm2(rr - full%st(1:3, i)))
      wv = max(wv, norm2(vv - full%st(4:6, i)))
    end do
    ! Hermite cubic error scales as h^4: 1-day table error ~ (2-day error)/16
    call tk_check_le('Hermite 2-day spacing, NAIF ' // trim(sid) // ': max position error', wr, 5.0_dp, 'km', &
         'implies <= ~0.3 km for the 1-day production table (h^4 scaling)')
    call tk_check_le('Hermite 2-day spacing, NAIF ' // trim(sid) // ': max velocity error', wv, 1.0e-4_dp, &
         'km/s')
    ! Exactness at nodes
    call full%state(full%jd(100), rr, vv, st)
    call tk_check_le('table exact at node, NAIF ' // trim(sid), norm2(rr - full%st(1:3, 100)), 1.0e-6_dp, 'km')
  end do

  ! --- Earth vs EMB offset (approximation used by the Keplerian model for NAIF 399)
  call full%load(tk_data_dir() // '/ephemeris/processed/horizons_399_daily.csv', 399, st)
  call half%load(tk_data_dir() // '/ephemeris/processed/horizons_3_daily.csv', 3, st)
  if (st == ARES_OK .and. full%n == half%n) then
    wr = maxval(norm2(full%st(1:3, :) - half%st(1:3, :), dim=1))
    wv = maxval(norm2(full%st(4:6, :) - half%st(4:6, :), dim=1))
    call tk_check_le('Earth-EMB max offset (position)', wr, 5000.0_dp, 'km', &
         'physical bound: m_moon/(m_earth+m_moon) * max lunar distance ~ 4.9e3 km')
    call tk_record('Earth-EMB max offset (velocity)', S_NV, wv, 0.0_dp, 'km/s', &
         'error introduced in v_inf when approx model is used for Earth departure')
  end if

  call tk_end()
end program val_ephemeris
