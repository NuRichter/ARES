!> ARES by NuRichter — command-line interface to the native scientific engine.
!>
!>   ares version
!>   ares ephem     <naif-id> <epoch-utc>              [--model M] [--frame eclip|icrf] [--json]
!>   ares transfer  <depart-utc> <arrive-utc>          [mission options] [--json]
!>   ares optimize  --dep-start D --dep-end D --tof-min N --tof-max N
!>                  [--objective c3|vinf|dv] [--type any|1|2] [mission options] [--json]
!>   ares porkchop  --dep-start D --dep-end D --tof-min N --tof-max N
!>                  [--dep-step N] [--tof-step N] --out FILE.csv [mission options]
!>
!> Epochs are UTC, ISO-8601 (YYYY-MM-DD[THH:MM[:SS]]). Internally TDB.
!> Mission options: --from NAIF (399) --to NAIF (499) --model auto|spk|table|approx
!>   --park-alt KM (200) --peri-alt KM (400) --apo-alt KM (400) --no-capture --data-dir PATH
program ares_cli
  use ares_kinds, only: dp
  use ares_constants
  use ares_status
  use ares_version
  use ares_time
  use ares_ephemeris
  use ares_transfer
  use ares_io
  use ares_atm_ussa76
  use ares_atm_profile, only: atm_profile_t, profile_state_t
  use ares_rotation, only: iau_orientation, iau_icrf_to_body_equator, iau_has_body
  use ares_bplane, only: b_from_rp, bplane_theta_for_inclination, bplane_periapsis_state, bplane_from_state, &
                         bplane_t
  use ares_vec, only: ecliptic_to_equatorial
  use, intrinsic :: iso_fortran_env, only: output_unit, error_unit
  implicit none

  character(len=:), allocatable :: cmd
  integer :: nargs

  nargs = command_argument_count()
  if (nargs < 1) then
    call usage(); stop
  end if
  cmd = arg(1)
  call apply_data_dir()
  select case (cmd)
  case ('version', '--version', '-V')
    write(*, '(a)') ares_build_info()
  case ('ephem');    call cmd_ephem()
  case ('transfer'); call cmd_transfer()
  case ('optimize'); call cmd_optimize()
  case ('porkchop'); call cmd_porkchop()
  case ('atm');      call cmd_atm()
  case ('orient');   call cmd_orient()
  case ('bplane');   call cmd_bplane()
  case ('help', '--help', '-h'); call usage()
  case default
    call fail(ARES_ERR_INPUT, 'unknown command "' // cmd // '" (try: ares help)')
  end select

contains

  subroutine usage()
    write(*, '(a)') ARES_PRODUCT // ' ' // ARES_VERSION_STRING // ' - ' // ARES_TAGLINE
    write(*, '(a)') 'Usage:'
    write(*, '(a)') '  ares version'
    write(*, '(a)') '  ares ephem    <naif-id> <epoch-utc> [--model auto|spk|table|approx] [--frame eclip|icrf] [--json]'
    write(*, '(a)') '  ares transfer <depart-utc> <arrive-utc> [mission options] [--json]'
    write(*, '(a)') '  ares optimize --dep-start D --dep-end D --tof-min N --tof-max N'
    write(*, '(a)') '                [--objective c3|vinf|dv] [--type any|1|2] [mission options] [--json]'
    write(*, '(a)') '  ares porkchop --dep-start D --dep-end D --tof-min N --tof-max N'
    write(*, '(a)') '                [--dep-step N] [--tof-step N] --out FILE.csv [mission options]'
    write(*, '(a)') '  ares atm      <altitude-km> [--body 399|499] [--json]   Earth: USSA-1976 (-5..86 km);'
    write(*, '(a)') '                Mars: Pathfinder measured EDL profile (9..141 km above the landing site)'
    write(*, '(a)') '  ares orient   <naif-id> <epoch-utc> [--mean] [--json]   (IAU 2015 pole and prime meridian)'
    write(*, '(a)') '  ares bplane   <depart-utc> <arrive-utc> [mission options] [--inc deg] [--json]'
    write(*, '(a)') '                arrival asymptote in the arrival body''s true equator; B-plane for --peri-alt'
    write(*, '(a)') 'Epochs: UTC, ISO-8601 (YYYY-MM-DD[THH:MM[:SS]]). Durations in days.'
    write(*, '(a)') 'Mission options: --from NAIF (399) --to NAIF (499) --model auto|spk|table|approx'
    write(*, '(a)') '  --park-alt KM (200) --peri-alt KM (400) --apo-alt KM (400) --no-capture'
    write(*, '(a)') '  --data-dir PATH (default: $ARES_DATA_DIR or ./data)'
  end subroutine usage

  function arg(i) result(s)
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    integer :: l
    call get_command_argument(i, length=l)
    allocate(character(len=l) :: s)
    if (l > 0) call get_command_argument(i, s)
  end function arg

  !> Value following option 'name', or '' if absent.
  function opt(name) result(v)
    character(len=*), intent(in) :: name
    character(len=:), allocatable :: v
    integer :: i
    v = ''
    do i = 2, nargs - 1
      if (arg(i) == name) then
        v = arg(i + 1); return
      end if
    end do
  end function opt

  logical function flag(name)
    character(len=*), intent(in) :: name
    integer :: i
    flag = .false.
    do i = 2, nargs
      if (arg(i) == name) flag = .true.
    end do
  end function flag

  subroutine fail(code, msg)
    integer, intent(in) :: code
    character(len=*), intent(in) :: msg
    flush(output_unit)
    write(error_unit, '(a)') 'ares: error: ' // msg // ' [' // ares_status_message(code) // ']'
    stop 2, quiet=.true.
  end subroutine fail

  subroutine apply_data_dir()
    character(len=:), allocatable :: d
    d = opt('--data-dir')
    if (len(d) > 0) call ephem_set_data_dir(d)
  end subroutine apply_data_dir

  real(dp) function epoch_tdb(s, what)
    character(len=*), intent(in) :: s, what
    real(dp) :: jd_utc
    integer :: st
    call parse_iso8601(s, jd_utc, st)
    if (st /= ARES_OK) call fail(st, 'cannot parse ' // what // ' epoch "' // s // '"')
    call jd_utc_to_tdb(jd_utc, epoch_tdb, st)
    if (st /= ARES_OK) call fail(st, what // ' epoch before 1972 (UTC leap-second table starts 1972)')
  end function epoch_tdb

  real(dp) function num(s, what, default)
    character(len=*), intent(in) :: s, what
    real(dp), intent(in) :: default
    integer :: ios
    if (len(s) == 0) then
      num = default; return
    end if
    read(s, *, iostat=ios) num
    if (ios /= 0) call fail(ARES_ERR_INPUT, 'option ' // what // ' expects a number, got "' // s // '"')
  end function num

  integer function model_from(s)
    character(len=*), intent(in) :: s
    select case (s)
    case ('', 'auto'); model_from = EPHEM_AUTO
    case ('approx');   model_from = EPHEM_APPROX
    case ('table');    model_from = EPHEM_TABLE
    case ('spk');      model_from = EPHEM_SPK
    case default
      model_from = EPHEM_AUTO
      call fail(ARES_ERR_INPUT, '--model must be auto, spk, table or approx')
    end select
  end function model_from

  function utc_str(jd_tdb) result(s)
    real(dp), intent(in) :: jd_tdb
    character(len=:), allocatable :: s
    real(dp) :: jd_utc
    integer :: st
    call jd_tdb_to_utc(jd_tdb, jd_utc, st)
    s = format_iso8601(jd_utc) // 'Z'
  end function utc_str

  subroutine read_mission(cfg)
    type(transfer_config_t), intent(inout) :: cfg
    integer :: st
    call transfer_set_bodies(cfg, nint(num(opt('--from'), '--from', 399.0_dp)), &
                             nint(num(opt('--to'), '--to', 499.0_dp)), st)
    if (st /= ARES_OK) call fail(st, '--from/--to must be two different bodies among 199 299 399 301 499 599 699 799 899 '// &
                                 '(or barycenters 1..9)')
    cfg%ephem_model = model_from(opt('--model'))
    cfg%dep_park_alt = num(opt('--park-alt'), '--park-alt', 200.0_dp)
    cfg%arr_peri_alt = num(opt('--peri-alt'), '--peri-alt', 400.0_dp)
    cfg%arr_apo_alt = num(opt('--apo-alt'), '--apo-alt', cfg%arr_peri_alt)
    cfg%capture = .not. flag('--no-capture')
    if (cfg%dep_park_alt < 0.0_dp .or. cfg%arr_peri_alt < 0.0_dp) &
      call fail(ARES_ERR_INPUT, 'altitudes must be >= 0 km')
  end subroutine read_mission

  subroutine cmd_ephem()
    integer :: naif, model, frame, used, st
    real(dp) :: jd, r(3), v(3)
    logical :: approx
    if (nargs < 3) call fail(ARES_ERR_INPUT, 'usage: ares ephem <naif-id> <epoch-utc>')
    naif = nint(num(arg(2), 'naif-id', 0.0_dp))
    jd = epoch_tdb(arg(3), 'ephem')
    model = model_from(opt('--model'))
    frame = FRAME_ECLIPJ2000
    if (opt('--frame') == 'icrf') frame = FRAME_ICRF
    call ephem_state(naif, jd, model, frame, r, v, used, st, approx)
    if (st /= ARES_OK) call fail(st, 'ephemeris lookup failed')
    if (flag('--json')) then
      write(*, '(a)') '{' // json_kv_int('naif', naif) // ', ' // json_kv_real('jd_tdb', jd) // ', ' // &
        json_kv_str('frame', trim(merge('ICRF      ', 'ECLIPJ2000', frame == FRAME_ICRF))) // ', ' // &
        json_kv_str('model', ephem_model_name(used)) // ', ' // json_kv_bool('body_substituted', approx) // &
        ', ' // json_vec3('r_km', r) // ', ' // json_vec3('v_kms', v) // '}'
    else
      write(*, '(a,i0,a,a)') 'body ', naif, '  epoch ', utc_str(jd)
      write(*, '(a,f16.6)') 'JD (TDB)        ', jd
      write(*, '(a,a)') 'model           ', ephem_model_name(used)
      if (approx .and. naif == 399) write(*, '(a)') 'note            Earth approximated by Earth-Moon barycenter (<= ~4900 km)'
      if (approx .and. naif /= 399) write(*, '(a)') &
           'note            body approximated by its system barycenter (kernel has no body segment)'
      write(*, '(a,3es24.15)') 'r [km]          ', r
      write(*, '(a,3es24.15)') 'v [km/s]        ', v
    end if
  end subroutine cmd_ephem

  subroutine print_transfer(tr, as_json)
    type(transfer_t), intent(in) :: tr
    logical, intent(in) :: as_json
    if (as_json) then
      write(*, '(a)') '{'
      write(*, '(a)') '  ' // json_kv_str('departure_utc', utc_str(tr%jd_dep)) // ','
      write(*, '(a)') '  ' // json_kv_str('arrival_utc', utc_str(tr%jd_arr)) // ','
      write(*, '(a)') '  ' // json_kv_real('jd_dep_tdb', tr%jd_dep) // ', ' // json_kv_real('jd_arr_tdb', tr%jd_arr) // ','
      write(*, '(a)') '  ' // json_kv_real('tof_days', tr%tof_days) // ','
      write(*, '(a)') '  ' // json_kv_real('c3_km2s2', tr%c3) // ', ' // json_kv_real('vinf_dep_kms', tr%vinf_dep_mag) // ','
      write(*, '(a)') '  ' // json_kv_real('dla_deg', tr%dla_deg) // ', ' // json_kv_real('rla_deg', tr%rla_deg) // ','
      write(*, '(a)') '  ' // json_kv_real('vinf_arr_kms', tr%vinf_arr_mag) // ','
      write(*, '(a)') '  ' // json_kv_real('arr_dec_deg', tr%arr_dec_deg) // ', ' // &
                      json_kv_real('arr_ra_deg', tr%arr_ra_deg) // ','
      write(*, '(a)') '  ' // json_kv_real('dv_departure_kms', tr%dv_dep) // ', ' // &
                      json_kv_real('dv_capture_kms', tr%dv_arr) // ', ' // json_kv_real('dv_total_kms', tr%dv_total) // ','
      write(*, '(a)') '  ' // json_kv_real('transfer_angle_deg', tr%transfer_angle_deg) // ', ' // &
                      json_kv_real('sma_km', tr%sma_km) // ', ' // json_kv_real('ecc', tr%ecc) // ', ' // &
                      json_kv_real('inc_deg', tr%inc_deg) // ','
      write(*, '(a)') '  ' // json_vec3('r1_km', tr%r1) // ', ' // json_vec3('v1_kms', tr%v1) // ','
      write(*, '(a)') '  ' // json_vec3('r2_km', tr%r2) // ', ' // json_vec3('v2_kms', tr%v2) // ','
      write(*, '(a)') '  ' // json_kv_str('frame', 'heliocentric ecliptic J2000') // ','
      write(*, '(a)') '  ' // json_kv_str('ephemeris_departure', ephem_model_name(tr%ephem_used_dep)) // ','
      write(*, '(a)') '  ' // json_kv_str('ephemeris_arrival', ephem_model_name(tr%ephem_used_arr)) // ','
      write(*, '(a)') '  ' // json_kv_bool('departure_body_substituted', tr%dep_body_approximated)
      write(*, '(a)') '}'
    else
      write(*, '(a)') 'ARES ballistic transfer (patched conic, Lambert/Izzo 2015)'
      write(*, '(a,a)')     '  departure (UTC)        ', utc_str(tr%jd_dep)
      write(*, '(a,a)')     '  arrival   (UTC)        ', utc_str(tr%jd_arr)
      write(*, '(a,f12.3,a)') '  time of flight         ', tr%tof_days, ' d'
      write(*, '(a,f12.3,a,a)') '  transfer angle         ', tr%transfer_angle_deg, ' deg  ', &
           merge('(Type I) ', '(Type II)', tr%transfer_angle_deg < 180.0_dp)
      write(*, '(a,f12.4,a)') '  C3                     ', tr%c3, ' km^2/s^2'
      write(*, '(a,f12.4,a)') '  v_inf departure        ', tr%vinf_dep_mag, ' km/s'
      write(*, '(a,f12.3,a)') '  DLA (ICRF)             ', tr%dla_deg, ' deg'
      write(*, '(a,f12.3,a)') '  RLA (ICRF)             ', tr%rla_deg, ' deg'
      write(*, '(a,f12.4,a)') '  v_inf arrival          ', tr%vinf_arr_mag, ' km/s'
      write(*, '(a,f12.4,a)') '  dv departure (parking) ', tr%dv_dep, ' km/s'
      write(*, '(a,f12.4,a)') '  dv capture             ', tr%dv_arr, ' km/s'
      write(*, '(a,f12.4,a)') '  dv total               ', tr%dv_total, ' km/s'
      write(*, '(a,es12.5,a,f8.5,a,f7.3,a)') '  transfer orbit a=', tr%sma_km, ' km  e=', tr%ecc, &
           '  i=', tr%inc_deg, ' deg (ecliptic)'
      write(*, '(a,a)') '  ephemeris              ', ephem_model_name(tr%ephem_used_dep)
      if (tr%dep_body_approximated) write(*, '(a)') &
           '  note: approx model uses Earth-Moon barycenter for Earth (v_inf error up to ~0.013 km/s)'
    end if
  end subroutine print_transfer

  subroutine cmd_transfer()
    type(transfer_config_t) :: cfg
    type(transfer_t) :: tr
    real(dp) :: jd1, jd2
    if (nargs < 3) call fail(ARES_ERR_INPUT, 'usage: ares transfer <depart-utc> <arrive-utc>')
    call read_mission(cfg)
    jd1 = epoch_tdb(arg(2), 'departure')
    jd2 = epoch_tdb(arg(3), 'arrival')
    call compute_transfer(cfg, jd1, jd2, tr)
    if (tr%stat /= ARES_OK) call fail(tr%stat, 'transfer computation failed')
    call print_transfer(tr, flag('--json'))
  end subroutine cmd_transfer

  subroutine window_args(d0, d1, t0, t1)
    real(dp), intent(out) :: d0, d1, t0, t1
    if (len(opt('--dep-start')) == 0 .or. len(opt('--dep-end')) == 0) &
      call fail(ARES_ERR_INPUT, '--dep-start and --dep-end are required')
    d0 = epoch_tdb(opt('--dep-start'), 'dep-start')
    d1 = epoch_tdb(opt('--dep-end'), 'dep-end')
    t0 = num(opt('--tof-min'), '--tof-min', 100.0_dp)
    t1 = num(opt('--tof-max'), '--tof-max', 450.0_dp)
    if (d1 <= d0) call fail(ARES_ERR_INPUT, '--dep-end must be after --dep-start')
    if (t0 <= 0.0_dp .or. t1 <= t0) call fail(ARES_ERR_INPUT, 'need 0 < --tof-min < --tof-max')
  end subroutine window_args

  subroutine cmd_optimize()
    type(transfer_config_t) :: cfg
    type(transfer_t) :: best
    real(dp) :: d0, d1, t0, t1
    integer :: which, tt, neval, st
    call read_mission(cfg)
    call window_args(d0, d1, t0, t1)
    select case (opt('--objective'))
    case ('', 'c3'); which = OBJ_C3
    case ('vinf');   which = OBJ_VINF_ARR
    case ('dv');     which = OBJ_DV_TOTAL
    case default;    which = OBJ_C3; call fail(ARES_ERR_INPUT, '--objective must be c3, vinf or dv')
    end select
    select case (opt('--type'))
    case ('', 'any'); tt = TT_ANY
    case ('1', 'I');  tt = TT_TYPE1
    case ('2', 'II'); tt = TT_TYPE2
    case default;     tt = TT_ANY; call fail(ARES_ERR_INPUT, '--type must be any, 1 or 2')
    end select
    call optimize_transfer(cfg, which, d0, d1, t0, t1, best, neval, st, ttype=tt)
    if (st /= ARES_OK .and. best%stat /= ARES_OK) call fail(st, 'optimization failed')
    if (.not. flag('--json')) write(*, '(a,i0,a)') 'optimizer: grid scan + Nelder-Mead, ', neval, &
         ' transfer evaluations'
    call print_transfer(best, flag('--json'))
  end subroutine cmd_optimize

  subroutine cmd_porkchop()
    type(transfer_config_t) :: cfg
    real(dp) :: d0, d1, t0, t1, ds, ts
    integer :: nd, nt, i, j, u, ios
    real(dp), allocatable :: c3(:,:), va(:,:), dv(:,:)
    integer, allocatable :: sg(:,:)
    character(len=:), allocatable :: out
    call read_mission(cfg)
    call window_args(d0, d1, t0, t1)
    ds = num(opt('--dep-step'), '--dep-step', 1.0_dp)
    ts = num(opt('--tof-step'), '--tof-step', 1.0_dp)
    if (ds <= 0.0_dp .or. ts <= 0.0_dp) call fail(ARES_ERR_INPUT, 'steps must be > 0')
    out = opt('--out')
    if (len(out) == 0) call fail(ARES_ERR_INPUT, '--out FILE.csv is required')
    nd = int((d1 - d0)/ds) + 1
    nt = int((t1 - t0)/ts) + 1
    if (real(nd, dp)*real(nt, dp) > 2.0e7_dp) call fail(ARES_ERR_INPUT, 'grid larger than 2e7 points; '// &
         'increase --dep-step/--tof-step')
    allocate(c3(nd, nt), va(nd, nt), dv(nd, nt), sg(nd, nt))
    call porkchop(cfg, d0, ds, nd, t0, ts, nt, c3, va, dv, sg)
    open(newunit=u, file=out, status='replace', action='write', iostat=ios)
    if (ios /= 0) call fail(ARES_ERR_IO, 'cannot write ' // out)
    write(u, '(a)') '# ARES by NuRichter porkchop grid | ' // ARES_VERSION_STRING
    write(u, '(a)') '# ephemeris model: ' // ephem_model_name(cfg%ephem_model) // ' | frame: heliocentric ecliptic J2000'
    write(u, '(a,f8.2,a,f8.2,a,f8.2,a)') '# parking alt ', cfg%dep_park_alt, ' km | capture peri ', &
         cfg%arr_peri_alt, ' km apo ', cfg%arr_apo_alt, ' km'
    write(u, '(a)') 'jd_dep_tdb,tof_days,c3_km2s2,vinf_arr_kms,dv_total_kms,status'
    ! Direct formatted record per row (no per-value string building); invalid points are NaN.
    do j = 1, nt
      do i = 1, nd
        write(u, '(f17.9,",",f12.6,3(",",es16.9),",",i0)') d0 + (i-1)*ds, t0 + (j-1)*ts, &
             c3(i, j), va(i, j), dv(i, j), sg(i, j)
      end do
    end do
    close(u)
    write(*, '(a,i0,a,i0,a,a)') 'porkchop: ', nd, ' x ', nt, ' grid written to ', out
    write(*, '(a,i0,a)') '  valid points: ', count(sg == ARES_OK), ''
    if (any(sg == ARES_OK)) write(*, '(a,f10.4,a)') '  min C3: ', minval(c3, mask=(sg == ARES_OK)), ' km^2/s^2'
  end subroutine cmd_porkchop

  subroutine cmd_atm()
    type(atm_state_t) :: s
    integer :: st
    if (nargs < 2) call fail(ARES_ERR_INPUT, 'usage: ares atm <geometric-altitude-km> [--body 399|499]')
    select case (opt('--body'))
    case ('', '399', 'earth')
    case ('499', 'mars')
      call atm_mars(num(arg(2), 'altitude', 0.0_dp)); return
    case default
      call fail(ARES_ERR_INPUT, '--body must be 399 (Earth, USSA-1976) or 499 (Mars, measured profile)')
    end select
    call ussa76(num(arg(2), 'altitude', 0.0_dp), s, st)
    if (st /= ARES_OK) call fail(st, 'altitude outside -5..86 km (USSA-1976 below 86 km)')
    if (flag('--json')) then
      write(*, '(a)') '{' // json_kv_str('model', USSA76_ID) // ', ' // json_kv_real('z_km', s%z_km) // ', ' // &
        json_kv_real('h_km', s%h_km) // ', ' // json_kv_real('t_k', s%t_k) // ', ' // json_kv_real('p_pa', s%p_pa) // &
        ', ' // json_kv_real('rho_kgm3', s%rho) // ', ' // json_kv_real('a_ms', s%a_ms) // ', ' // &
        json_kv_real('mu_kgms', s%mu) // ', ' // json_kv_real('g_ms2', s%g_ms2) // ', ' // &
        json_kv_str('source', USSA76_SOURCE) // '}'
    else
      write(*, '(a)') 'U.S. Standard Atmosphere 1976 (reference atmosphere, not a forecast)'
      write(*, '(a,f12.4,a)')  '  geometric altitude Z   ', s%z_km, ' km'
      write(*, '(a,f12.4,a)')  '  geopotential H         ', s%h_km, " km'"
      write(*, '(a,f12.3,a)')  '  temperature            ', s%t_k, ' K'
      write(*, '(a,es12.5,a)') '  pressure               ', s%p_pa, ' Pa'
      write(*, '(a,es12.5,a)') '  density                ', s%rho, ' kg/m^3'
      write(*, '(a,f12.3,a)')  '  speed of sound         ', s%a_ms, ' m/s'
      write(*, '(a,es12.5,a)') '  dynamic viscosity      ', s%mu, ' kg/(m s)'
      write(*, '(a,f12.5,a)')  '  gravity                ', s%g_ms2, ' m/s^2'
    end if
  end subroutine cmd_atm

  subroutine cmd_bplane()
    type(transfer_config_t) :: cfg
    type(transfer_t) :: tr
    type(bplane_t) :: bp
    real(dp) :: jd1, jd2, m(3, 3), vm(3), dap, rap, rp, b, inc, th(2), rper(3), vper(3), bt(2), br(2)
    integer :: st, i, nsol
    if (nargs < 3) call fail(ARES_ERR_INPUT, 'usage: ares bplane <depart-utc> <arrive-utc> [--inc deg]')
    call read_mission(cfg)
    jd1 = epoch_tdb(arg(2), 'departure')
    jd2 = epoch_tdb(arg(3), 'arrival')
    if (.not. iau_has_body(cfg%arr_body)) call fail(ARES_ERR_INPUT, 'no IAU rotation model for the arrival body')
    call compute_transfer(cfg, jd1, jd2, tr)
    if (tr%stat /= ARES_OK) call fail(tr%stat, 'transfer computation failed')
    call iau_icrf_to_body_equator(cfg%arr_body, jd2, m, st)
    vm = matmul(m, ecliptic_to_equatorial(tr%vinf_arr))
    dap = asin(vm(3) / norm2(vm)) * RAD2DEG
    rap = modulo(atan2(vm(2), vm(1)) * RAD2DEG, 360.0_dp)
    rp = cfg%r_arr_body + cfg%arr_peri_alt
    b = b_from_rp(rp, norm2(vm), cfg%mu_arr)
    nsol = 0
    inc = num(opt('--inc'), '--inc', -1.0_dp)
    if (inc >= 0.0_dp) then
      call bplane_theta_for_inclination(inc, dap, th(1), th(2), st)
      if (st /= ARES_OK) call fail(st, 'requested inclination is below the minimum |DAP|')
      nsol = 2
      do i = 1, 2        ! B.T, B.R from the actual periapsis state (pole = +z of the body equator frame)
        call bplane_periapsis_state(vm, cfg%mu_arr, rp, th(i), [0.0_dp, 0.0_dp, 1.0_dp], rper, vper, st)
        call bplane_from_state(rper, vper, cfg%mu_arr, [0.0_dp, 0.0_dp, 1.0_dp], bp, st)
        bt(i) = bp%b_dot_t; br(i) = bp%b_dot_r
      end do
    end if
    if (flag('--json')) then
      write(*, '(a)') '{' // json_kv_int('arrival_body', cfg%arr_body) // ', ' // &
        json_kv_str('frame', 'arrival body true equator and IAU node of date (IAU 2015)') // ', ' // &
        json_kv_real('vinf_kms', norm2(vm)) // ', ' // json_kv_real('rap_deg', rap) // ', ' // &
        json_kv_real('dap_deg', dap) // ', ' // json_kv_real('min_inclination_deg', abs(dap)) // ', ' // &
        json_kv_real('rp_km', rp) // ', ' // json_kv_real('b_km', b) // ', ' // json_kv_int('solutions', nsol)
      do i = 1, nsol
        write(*, '(a)') ', ' // json_kv_real('theta' // itoa(i) // '_deg', th(i)) // ', ' // &
          json_kv_real('bt' // itoa(i) // '_km', bt(i)) // ', ' // json_kv_real('br' // itoa(i) // '_km', br(i))
      end do
      write(*, '(a)') '}'
    else
      write(*, '(a,i0,a)') 'arrival body ', cfg%arr_body, '   frame: true equator and IAU node of date (IAU 2015)'
      write(*, '(a,a,a,a)') 'departure ', utc_str(jd1), '   arrival ', utc_str(jd2)
      write(*, '(a,f10.4)') 'v_inf arrival [km/s]      ', norm2(vm)
      write(*, '(a,f10.4)') 'RAP [deg]                 ', rap
      write(*, '(a,f10.4)') 'DAP [deg]                 ', dap
      write(*, '(a,f10.4)') 'min. inclination [deg]    ', abs(dap)
      write(*, '(a,f10.2,a,f10.2)') 'r_p [km]                  ', rp, '   b [km] ', b
      do i = 1, nsol
        write(*, '(a,f6.2,a,f9.3,a,f11.2,a,f11.2)') 'inc ', inc, '  theta [deg] ', th(i), '   B.T [km] ', bt(i), &
             '   B.R [km] ', br(i)
      end do
    end if
  end subroutine cmd_bplane

  subroutine atm_mars(z)
    real(dp), intent(in) :: z
    type(atm_profile_t) :: pr
    type(profile_state_t) :: s
    integer :: st
    call pr%load(ephem_get_data_dir() // '/atmosphere/mars/mpf_edl_profile.csv', st)
    if (st /= ARES_OK) call fail(st, 'Mars profile not found: run python -I tools/fetch_mars_profiles.py')
    call pr%eval(z, s, st)
    if (st /= ARES_OK) call fail(st, 'altitude outside the measured profile (8.959..140.855 km above the landing site)')
    if (flag('--json')) then
      write(*, '(a)') '{' // json_kv_str('model', 'MPF_EDL_1997') // ', ' // json_kv_real('alt_km', z) // ', ' // &
        json_kv_real('rho_kgm3', s%rho) // ', ' // json_kv_real('p_pa', s%p_pa) // ', ' // &
        json_kv_real('t_k', s%t_k) // ', ' // json_kv_real('rho_3s_plus', s%rho_3s_plus) // ', ' // &
        json_kv_real('rho_3s_minus', s%rho_3s_minus) // ', ' // &
        json_kv_str('source', 'PDS MPFL-M-ASIMET-4-DDR-EDL-V1.0') // '}'
    else
      write(*, '(a)') 'Mars: Pathfinder ASI/MET measured entry profile, 1997-07-04, Ares Vallis (one atmosphere state,'
      write(*, '(a)') '      not a climatology; altitude above the landing site, radius 3389.72 km)'
      write(*, '(a,f12.4,a)')  '  altitude               ', z, ' km'
      write(*, '(a,es12.5,a,es9.2,a,es9.2,a)') '  density                ', s%rho, ' kg/m^3  (3-sigma +', &
           s%rho_3s_plus, ' / -', s%rho_3s_minus, ')'
      write(*, '(a,es12.5,a)') '  pressure               ', s%p_pa, ' Pa'
      write(*, '(a,f12.3,a,f6.2,a)') '  temperature            ', s%t_k, ' K  (3-sigma +', s%t_3s_plus, ')'
      write(*, '(a,f12.3,a)')  '  mean molecular weight  ', s%m_amu, ' amu'
    end if
  end subroutine atm_mars

  subroutine cmd_orient()
    integer :: naif, st
    real(dp) :: jd, ra, dec, w, wdot
    logical :: mean
    if (nargs < 3) call fail(ARES_ERR_INPUT, 'usage: ares orient <naif-id> <epoch-utc> [--mean]')
    naif = nint(num(arg(2), 'naif-id', 0.0_dp))
    jd = epoch_tdb(arg(3), 'orient')
    mean = flag('--mean')
    call iau_orientation(naif, jd, ra, dec, w, wdot, st, mean)
    if (st /= ARES_OK) call fail(st, 'no IAU rotation model for this body (10, 199..899, 301 supported)')
    if (flag('--json')) then
      write(*, '(a)') '{' // json_kv_int('naif', naif) // ', ' // json_kv_real('jd_tdb', jd) // ', ' // &
        json_kv_str('model', trim(merge('IAU2015 mean', 'IAU2015 true', mean))) // ', ' // &
        json_kv_real('pole_ra_deg', ra) // ', ' // json_kv_real('pole_dec_deg', dec) // ', ' // &
        json_kv_real('w_deg', w) // ', ' // json_kv_real('wdot_deg_per_day', wdot) // '}'
    else
      write(*, '(a,i0,a,a)') 'body ', naif, '  epoch ', utc_str(jd)
      if (mean) then
        write(*, '(a)') 'model             IAU 2015 (NAIF pck00011), MEAN pole (no periodic terms)'
      else
        write(*, '(a)') 'model             IAU 2015 (NAIF pck00011), true pole'
      end if
      write(*, '(a,f14.8)') 'pole RA  [deg]    ', ra
      write(*, '(a,f14.8)') 'pole Dec [deg]    ', dec
      write(*, '(a,f14.8)') 'W [deg]           ', w
      write(*, '(a,f16.10)') 'dW/dt [deg/day]   ', wdot
    end if
  end subroutine cmd_orient

  function itoa(i) result(s)
    integer, intent(in) :: i
    character(len=:), allocatable :: s
    character(len=16) :: b
    write(b, '(i0)') i
    s = trim(b)
  end function itoa
end program ares_cli
