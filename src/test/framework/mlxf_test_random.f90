!@descr: the test library's own random numbers (test only): one sequence on every compiler and runtime library, the one gfortran's random_number draws after the same seed
! A seeded fixture and the tolerances frozen on it need the same numbers everywhere, and the intrinsic draws from the
! runtime library the program loads, which is not always the compiler's own: test code draws here (rule ownrandom).
! xoshiro256** (Blackman and Vigna), seeded and turned into reals as gfortran's library does from version 10 on: a
! seed's eight integers fill the state's four words, the last pair first and the earlier of a pair high, each word
! xor a key; a real64 is a word's top 53 bits, a real32 its top 24. One state a program: no draw in a parallel region.
module mlxf_test_random
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
implicit none
public :: set_fixed_seed, seeded_random
private

! x uniform in [0, 1), in place of the intrinsic random_number: a scalar, or an array of any rank filled in array
! element order, one word of the sequence an element
interface seeded_random
    module procedure seeded_random_r64, seeded_random_r32
end interface seeded_random

integer,        parameter :: NSEED        = 8
! the seed of a draw made before any call of set_fixed_seed
integer,        parameter :: DEFAULT_SEED = 0
integer(int64), parameter :: LOW32        = int(z'FFFFFFFF', int64)
integer(int64), parameter :: SEED_STEP    = 2654435761_int64
integer(int64), parameter :: SEED_MODULUS = 2147483647_int64

integer(int64), parameter :: XOR_KEYS(4) = [int(z'BD0C5B6E50C2DF49', int64), int(z'D46061CD46E1DF38', int64), &
                                            &int(z'BB4F4D4ED6103544', int64), int(z'114A583D0756AD39', int64)]

real(real64),   parameter :: UNIT64 = 2._real64**(-53)
real(real32),   parameter :: UNIT32 = 2._real32**(-24)

integer(int64) :: state(4) = 0_int64
logical        :: seeded   = .false.

contains

    ! seeds the generator with a fixed, reproducible state derived from base_seed
    subroutine set_fixed_seed( base_seed )
        integer, intent(in) :: base_seed
        integer(int64) :: seed(NSEED)
        integer        :: i
        do i = 1, NSEED
            seed(i) = modulo(int(base_seed, int64) + SEED_STEP * int(i, int64), SEED_MODULUS)
        end do
        do i = 1, 4
            state(i) = ieor(ior(shiftl(seed(NSEED - 2 * i + 1), 32), seed(NSEED - 2 * i + 2)), XOR_KEYS(i))
        end do
        seeded = .true.
    end subroutine set_fixed_seed

    impure elemental subroutine seeded_random_r64( x )
        real(real64), intent(out) :: x
        x = real(shiftr(next_word(), 11), real64) * UNIT64
    end subroutine seeded_random_r64

    impure elemental subroutine seeded_random_r32( x )
        real(real32), intent(out) :: x
        x = real(shiftr(next_word(), 40), real32) * UNIT32
    end subroutine seeded_random_r32

    ! the next word of the sequence; the state moves on by one step
    function next_word() result(r)
        integer(int64) :: r, t
        if( .not. seeded ) call set_fixed_seed(DEFAULT_SEED)
        r = ishftc(sum64(shiftl(state(2), 2), state(2)), 7)
        r = sum64(shiftl(r, 3), r)
        t = shiftl(state(2), 17)
        state(3) = ieor(state(3), state(1))
        state(4) = ieor(state(4), state(2))
        state(2) = ieor(state(2), state(3))
        state(1) = ieor(state(1), state(4))
        state(3) = ieor(state(3), t)
        state(4) = ishftc(state(4), 45)
    end function next_word

    ! a + b modulo 2**64, the words read as unsigned, summed in halves of 32 bits so that no partial sum leaves the
    ! range of the kind (the generator's products by 5 and 9 are a shift and such a sum)
    pure function sum64( a, b ) result(c)
        integer(int64), intent(in) :: a, b
        integer(int64) :: c, lo, hi
        lo = iand(a, LOW32) + iand(b, LOW32)
        hi = shiftr(a, 32) + shiftr(b, 32) + shiftr(lo, 32)
        c  = ior(shiftl(hi, 32), iand(lo, LOW32))
    end function sum64

end module mlxf_test_random
