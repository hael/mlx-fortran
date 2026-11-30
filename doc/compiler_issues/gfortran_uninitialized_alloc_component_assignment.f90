! gfortran 14.0 to 14.2: the intrinsic assignment to an unallocated allocatable component of a function result is
! reported as a use of the component's uninitialized bounds and offset.
! F2018 10.2.1.3: the assignment allocates the component with the shape of the expression; nothing is read first.
! Expected: no warning, and "bounds: 1 2 3 4".
! Observed 2026-11-29 with GNU Fortran 14.2.0 (Ubuntu 14.2.0-4ubuntu2~24.04.1, x86_64-linux-gnu, -std=f2018 -Wall,
! -O0 and -O3): "bounds: 1 2 3 4", and for each component "'spec.lower.dim[0].lbound' is used uninitialized
! [-Wuninitialized]", the same for its ubound and its offset. GNU Fortran 14.3.0 and 15.2.0: no warning.
! Build and run: gfortran -std=f2018 -Wall gfortran_uninitialized_alloc_component_assignment.f90 && ./a.out
module m
implicit none
private
public :: spec_t, section
type :: spec_t
    integer, allocatable :: lower(:), upper(:)
end type spec_t
contains
    function section( lower, upper ) result(spec)
        integer, intent(in) :: lower(:), upper(:)
        type(spec_t) :: spec
        spec%lower = lower
        spec%upper = upper
    end function section
end module m

program uninitialized_alloc_component_assignment
use m, only: spec_t, section
implicit none
type(spec_t) :: s
s = section([1, 2], [3, 4])
write(*,'(a,4(1x,i0))') 'bounds:', s%lower, s%upper
end program uninitialized_alloc_component_assignment
