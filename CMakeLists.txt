cmake_minimum_required(VERSION 3.24)
project(ARES VERSION 0.1.0 LANGUAGES Fortran)

# ARES by NuRichter — Advanced Rocket & Interplanetary Engineering Simulator
# Crafted by NuRichter Workspace.

option(ARES_OPENMP "Enable OpenMP CPU parallelism" ON)
option(ARES_NATIVE "Optimise for the build machine (-march=native); off = portable x86-64-v3" OFF)
option(ARES_BUILD_TESTS "Build test programs" ON)
option(ARES_BUILD_CAPI "Build the C-ABI shared library used by the Python layer" ON)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Release CACHE STRING "Debug | Release | Validation | Performance" FORCE)
endif()

set(CMAKE_Fortran_MODULE_DIRECTORY ${CMAKE_BINARY_DIR}/mod)

if(CMAKE_Fortran_COMPILER_ID STREQUAL "GNU")
  # -Wno-compare-reals: exact comparisons against 0.0 are deliberate (zero-weight skips, exact-zero guards).
  set(ARES_WARN -Wall -Wextra -Wimplicit-interface -Wno-maybe-uninitialized -Wno-compare-reals
                -fimplicit-none -std=f2018)
  if(ARES_NATIVE)
    set(ARES_ARCH -march=native)
  else()
    set(ARES_ARCH -march=x86-64-v3)
  endif()
  set(CMAKE_Fortran_FLAGS_DEBUG "-O0 -g -fcheck=all -fbacktrace -ffpe-trap=invalid,zero,overflow")
  set(CMAKE_Fortran_FLAGS_RELEASE "-O2 -g0")
  # Validation: optimised but with runtime bounds/argument checks kept on.
  set(CMAKE_Fortran_FLAGS_VALIDATION "-O2 -g -fcheck=bounds,do,mem,pointer -fbacktrace")
  # Performance: no -ffast-math (it would break IEEE semantics the validation relies on).
  set(CMAKE_Fortran_FLAGS_PERFORMANCE "-O3 -funroll-loops")
  add_compile_options(${ARES_WARN} ${ARES_ARCH})
endif()

if(ARES_OPENMP)
  find_package(OpenMP REQUIRED COMPONENTS Fortran)
endif()

set(ARES_CORE_SOURCES
  fortran/core/ares_kinds.f90
  fortran/core/ares_constants.f90
  fortran/core/ares_status.f90
  fortran/core/ares_time.f90
  fortran/core/ares_bodies.f90
  fortran/mathematics/ares_vec.f90
  fortran/orbital/ares_kepler.f90
  fortran/orbital/ares_lambert.f90
  fortran/ephemeris/ares_ephem_approx.f90
  fortran/ephemeris/ares_ephem_table.f90
  fortran/io/ares_binfile.F90
  fortran/ephemeris/ares_spk.f90
  fortran/ephemeris/ares_iau_rotation_data.f90
  fortran/ephemeris/ares_rotation.f90
  fortran/ephemeris/ares_ephemeris.f90
  fortran/integration/ares_rk_tableaux.f90
  fortran/integration/ares_ode.f90
  fortran/atmosphere/ares_atm_ussa76.f90
  fortran/atmosphere/ares_atm_profile.f90
  fortran/physics/ares_dynamics.f90
  fortran/optimization/ares_neldermead.f90
  fortran/trajectory/ares_transfer.f90
  fortran/trajectory/ares_bplane.f90
  fortran/io/ares_io.f90
  fortran/core/ares_version.f90
)

add_library(ares_core STATIC ${ARES_CORE_SOURCES})
target_include_directories(ares_core PUBLIC ${CMAKE_Fortran_MODULE_DIRECTORY})
if(ARES_OPENMP)
  target_link_libraries(ares_core PUBLIC OpenMP::OpenMP_Fortran)
endif()

add_executable(ares app/ares_cli.f90)
target_link_libraries(ares PRIVATE ares_core)

if(ARES_BUILD_CAPI)
  add_library(ares_capi SHARED fortran/capi/ares_capi.f90 ${ARES_CORE_SOURCES})
  set_target_properties(ares_capi PROPERTIES Fortran_MODULE_DIRECTORY ${CMAKE_BINARY_DIR}/mod_capi
                                             PREFIX "")
  if(MINGW)
    # Self-contained DLL: libgfortran, libquadmath and libgomp linked statically (GCC Runtime
    # Library Exception), so Python can load it without the MinGW toolchain on PATH.
    # FindOpenMP resolves to the import library libgomp.dll.a, so OpenMP is added by flag here.
    if(ARES_OPENMP)
      target_compile_options(ares_capi PRIVATE ${OpenMP_Fortran_FLAGS})
      target_link_options(ares_capi PRIVATE ${OpenMP_Fortran_FLAGS})
    endif()
    target_link_options(ares_capi PRIVATE -static-libgfortran -static-libgcc -static)
  elseif(ARES_OPENMP)
    target_link_libraries(ares_capi PRIVATE OpenMP::OpenMP_Fortran)
  endif()
endif()

if(ARES_BUILD_TESTS)
  enable_testing()
  set(ARES_TEST_ENV "ARES_DATA_DIR=${CMAKE_SOURCE_DIR}/data;ARES_REPORT_DIR=${CMAKE_SOURCE_DIR}/tests/reports")
  add_library(ares_testkit STATIC tests/ares_testkit.f90)
  target_link_libraries(ares_testkit PUBLIC ares_core)
  foreach(t
      unit/test_time
      unit/test_kepler
      unit/test_lambert
      unit/test_ode
      scientific_validation/val_ephemeris
      scientific_validation/val_earth_mars
      scientific_validation/val_spk
      scientific_validation/val_rotation
      scientific_validation/val_bplane
      environmental/val_atmosphere
      environmental/val_drag
      environmental/val_mars_profile
      scenarios/scn_lambert_battery)
    get_filename_component(tname ${t} NAME)
    add_executable(${tname} tests/${t}.f90)
    target_link_libraries(${tname} PRIVATE ares_testkit)
    add_test(NAME ${tname} COMMAND ${tname})
    set_tests_properties(${tname} PROPERTIES ENVIRONMENT "${ARES_TEST_ENV}")
  endforeach()
endif()

# Benchmarks (not run by CTest)
add_executable(bench_porkchop benchmarks/bench_porkchop.f90)
target_link_libraries(bench_porkchop PRIVATE ares_core)
