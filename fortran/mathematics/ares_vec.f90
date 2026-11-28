!> ARES by NuRichter — 3-vector algebra and elementary rotations.
module ares_vec
  use ares_kinds, only: dp
  use ares_constants, only: TWO_PI, PI, OBLIQUITY_J2000
  implicit none
  private

  public :: cross, norm3, unit3, rot_x, rot_z, wrap_2pi, wrap_pi
  public :: ecliptic_to_equatorial, equatorial_to_ecliptic

contains

  pure function cross(a, b) result(c)
    real(dp), intent(in) :: a(3), b(3)
    real(dp) :: c(3)
    c(1) = a(2)*b(3) - a(3)*b(2)
    c(2) = a(3)*b(1) - a(1)*b(3)
    c(3) = a(1)*b(2) - a(2)*b(1)
  end function cross

  !> Euclidean norm, overflow-safe via intrinsic norm2.
  pure function norm3(a) result(n)
    real(dp), intent(in) :: a(3)
    real(dp) :: n
    n = norm2(a)
  end function norm3

  !> Unit vector. Returns zero vector for a zero input (caller must check).
  pure function unit3(a) result(u)
    real(dp), intent(in) :: a(3)
    real(dp) :: u(3), n
    n = norm2(a)
    if (n > 0.0_dp) then
      u = a / n
    else
      u = 0.0_dp
    end if
  end function unit3

  !> Frame rotation about x by angle t (passive / coordinate rotation).
  pure function rot_x(t) result(m)
    real(dp), intent(in) :: t
    real(dp) :: m(3,3), c, s
    c = cos(t); s = sin(t)
    m = reshape([1.0_dp, 0.0_dp, 0.0_dp, &
                 0.0_dp, c,     -s,     &
                 0.0_dp, s,      c], [3,3])
  end function rot_x

  !> Frame rotation about z by angle t (passive / coordinate rotation).
  pure function rot_z(t) result(m)
    real(dp), intent(in) :: t
    real(dp) :: m(3,3), c, s
    c = cos(t); s = sin(t)
    m = reshape([ c,     -s,     0.0_dp, &
                  s,      c,     0.0_dp, &
                  0.0_dp, 0.0_dp, 1.0_dp], [3,3])
  end function rot_z

  pure elemental function wrap_2pi(a) result(w)
    real(dp), intent(in) :: a
    real(dp) :: w
    w = modulo(a, TWO_PI)
  end function wrap_2pi

  pure elemental function wrap_pi(a) result(w)
    real(dp), intent(in) :: a
    real(dp) :: w
    w = modulo(a + PI, TWO_PI) - PI
  end function wrap_pi

  !> Mean ecliptic & equinox of J2000 -> ICRF/J2000 equatorial (rotation about x by +eps).
  !> Matches JPL SSD "approx_pos" formulae and the Horizons "Ecliptic of J2000.0" frame
  !> (IAU 1976 obliquity 84381.448").
  pure function ecliptic_to_equatorial(x) result(y)
    real(dp), intent(in) :: x(3)
    real(dp) :: y(3), c, s
    c = cos(OBLIQUITY_J2000); s = sin(OBLIQUITY_J2000)
    y(1) = x(1)
    y(2) = c*x(2) - s*x(3)
    y(3) = s*x(2) + c*x(3)
  end function ecliptic_to_equatorial

  pure function equatorial_to_ecliptic(x) result(y)
    real(dp), intent(in) :: x(3)
    real(dp) :: y(3), c, s
    c = cos(OBLIQUITY_J2000); s = sin(OBLIQUITY_J2000)
    y(1) = x(1)
    y(2) =  c*x(2) + s*x(3)
    y(3) = -s*x(2) + c*x(3)
  end function equatorial_to_ecliptic
end module ares_vec
