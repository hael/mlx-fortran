!@descr: the toy of SIMPLE's polarft_cont_calc (test only, host): sections cut on the polar calculator's samples from the Cartesian calculator's references, their tilt derivatives, the per-thread section cache and its counters
! A section of the drawn reference (state, half, rotation R_ref) at tilts w is cut at the frame F = exp([w1, w2, 0]x) R_ref:
! sample q of the polar grid reads cartft_calc's gather_ref at F^T (q1, q2, 0), and its derivative in tilt a is
! -g . (v_a x q) with g = F grad and v_a the left Jacobian's column a. Each thread of the team at new has its own
! cache: its drawn reference and the section it last cut, cut again only when the tilts differ (an exact comparison).
! The type and its procedures carry SIMPLE's names; scripts/toy_mirror.txt lists each as mirrored or as an addition.
module mlxf_toy_polarft_cont_calc
use, intrinsic :: iso_fortran_env, only: int64, real32, real64
use, intrinsic :: ieee_arithmetic, only: ieee_value, ieee_quiet_nan, ieee_is_nan
!$ use omp_lib,            only: omp_get_thread_num, omp_get_max_threads
use mlxf_test_defs,        only: POLAR_CONT_SOLVES, polar_cont_round
use mlxf_toy_polarft_calc, only: polarft_calc
use mlxf_toy_cartft_calc,  only: cartft_calc
implicit none

public :: polarft_cont_calc
private

! below this tilt angle the frame's coefficients are their Taylor forms
real(real64), parameter :: TAYLOR_BELOW = 1.e-4_real64

! why a thread's query was refused, by its code (the thread's cache keeps the code)
character(len=*), parameter :: REFUSALS(4) = [character(len=92) :: &
    &'polarft_cont_calc: refused: no drawn reference on the thread (set_view_ref)', &
    &'polarft_cont_calc: refused: the polar grid changed since new', &
    &'polarft_cont_calc: refused: the drawn reference and the particle are of different halves', &
    &'polarft_cont_calc: refused: the reference is absent on the host or a sample is outside it']

! one thread's drawn reference and the section it last cut, reused while the tilts stay unchanged; the counters of
! the solves (drawn references set), the sections cut and the evaluations; the code of its last refusal
type :: cont_sect_cache
    complex(real32), allocatable :: sect(:,:)
    complex(real32), allocatable :: dsect(:,:,:)
    real(real64)                 :: rref(3, 3) = 0._real64
    real(real64)                 :: omega(2)   = 0._real64
    integer                      :: state      = 0
    logical                      :: iseven     = .true.
    logical                      :: l_ref      = .false.
    logical                      :: l_sect     = .false.
    integer(int64)               :: nsections  = 0_int64
    integer(int64)               :: nsolves    = 0_int64
    integer(int64)               :: nevals     = 0_int64
    integer                      :: refusal    = 0
end type cont_sect_cache

! SIMPLE's members: the two calculators, the half ring and the searched shells, the polar sample positions q(2,
! pftsz, kfrom:kto) in the section frame, the caches; the toy's own: msg (the refusal of new)
type :: polarft_cont_calc
    private
    class(polarft_calc),   pointer     :: pftc       => null()
    class(cartft_calc),    pointer     :: cftc       => null()
    integer                            :: pftsz      = 0
    integer                            :: kfromto(2) = 0
    real(real32),          allocatable :: q(:,:,:)
    type(cont_sect_cache), allocatable :: cache(:)
    logical                            :: exists     = .false.
    character(len=:),      allocatable :: msg
  contains
    procedure          :: new
    procedure          :: kill
    procedure          :: set_view_ref
    procedure          :: eval
    procedure          :: eval_batch
    procedure          :: get_counts
    procedure, nopass  :: view_frame
    procedure          :: cut_section
    procedure          :: message
    procedure, private :: thread_cache
    procedure, private :: ensure_section
end type polarft_cont_calc

contains

    ! on the polar grid of pftc (its half ring and searched shells) and the references of cftc (made on its box); one
    ! cache per thread of the team at new. Both must outlive this object; a previous one is killed. Refused when a
    ! calculator does not exist or a searched shell lies beyond the Cartesian references' Nyquist shell
    subroutine new( self, pftc, cftc )
        class(polarft_cont_calc), intent(inout)         :: self
        class(polarft_calc),      target, intent(inout) :: pftc
        class(cartft_calc),       target, intent(inout) :: cftc
        real(real32), allocatable :: tmp(:,:)
        integer                   :: nthr, ithr, k, kfromto(2)
        call self%kill()
        self%msg = ''
        if( pftc%get_pftsz() < 1 .or. cftc%get_box() < 2 )then
            self%msg = 'polarft_cont_calc%new: refused: a calculator does not exist (new)'
            return
        endif
        kfromto = pftc%get_kfromto()
        if( kfromto(2) > cftc%get_box() / 2 )then
            self%msg = 'polarft_cont_calc%new: refused: polar shells beyond the Cartesian references'
            return
        endif
        self%pftc    => pftc
        self%cftc    => cftc
        self%pftsz   =  pftc%get_pftsz()
        self%kfromto =  pftc%get_kfromto()
        allocate(tmp(self%kfromto(1):self%kfromto(2), self%pftsz), self%q(2, self%pftsz, self%kfromto(1):self%kfromto(2)))
        call pftc%get_polar_coords(1, tmp)
        do k = self%kfromto(1), self%kfromto(2)
            self%q(1, :, k) = tmp(k, :)
        end do
        call pftc%get_polar_coords(2, tmp)
        do k = self%kfromto(1), self%kfromto(2)
            self%q(2, :, k) = tmp(k, :)
        end do
        nthr = 1
        !$ nthr = omp_get_max_threads()
        allocate(self%cache(nthr))
        do ithr = 1, nthr
            allocate(self%cache(ithr)%sect(self%pftsz, self%kfromto(1):self%kfromto(2)), &
                &self%cache(ithr)%dsect(self%pftsz, self%kfromto(1):self%kfromto(2), 2))
        end do
        self%exists = .true.
    end subroutine new

    ! idempotent teardown
    subroutine kill( self )
        class(polarft_cont_calc), intent(inout) :: self
        if( allocated(self%cache) ) deallocate(self%cache)
        if( allocated(self%q) ) deallocate(self%q)
        self%pftc    => null()
        self%cftc    => null()
        self%pftsz   = 0
        self%kfromto = 0
        self%exists  = .false.
    end subroutine kill

    ! the drawn reference of the calling thread's solve (state, half, rotation); empties the thread's section cache
    subroutine set_view_ref( self, state, iseven, rref )
        class(polarft_cont_calc), intent(inout) :: self
        integer,                  intent(in)    :: state
        logical,                  intent(in)    :: iseven
        real(real64),             intent(in)    :: rref(3, 3)
        integer :: ithr
        ithr = self%thread_cache()
        if( ithr == 0 ) return
        self%cache(ithr)%state   = state
        self%cache(ithr)%iseven  = iseven
        self%cache(ithr)%rref    = rref
        self%cache(ithr)%l_ref   = .true.
        self%cache(ithr)%l_sect  = .false.
        self%cache(ithr)%nsolves = self%cache(ithr)%nsolves + 1_int64
    end subroutine set_view_ref

    ! the cost of the calling thread's drawn reference at x = (shift x, shift y, rotation index, tilt x, tilt y): the
    ! raw Euclidean loss f, its gradient and, when curv is present, its Gauss-Newton matrix in the same order; a
    ! section is cut only when the tilts differ from the cached ones. NaN when refused
    subroutine eval( self, iptcl, x, f, grad, curv )
        class(polarft_cont_calc), intent(inout)         :: self
        integer,                  intent(in)            :: iptcl
        real(real64),             intent(in)            :: x(5)
        real(real64),             intent(out)           :: f, grad(5)
        real(real64),             optional, intent(out) :: curv(5, 5)
        integer :: ithr
        f    = ieee_value(f, ieee_quiet_nan)
        grad = f
        if( present(curv) ) curv = f
        ithr = self%thread_cache()
        if( ithr == 0 ) return
        if( .not. self%ensure_section(ithr, iptcl, x(4:5)) ) return
        self%cache(ithr)%nevals = self%cache(ithr)%nevals + 1_int64
        call self%pftc%gen_sect_euclid_grad_at_angle(iptcl, self%cache(ithr)%sect, self%cache(ithr)%dsect, x(1:2), &
            &x(3), f, grad, curv)
    end subroutine eval

    ! the view solve's entries of rnd (particle, drawn reference's rotation, point) evaluated in one device round: the
    ! frame and tilt Jacobian of each entry rounded once to single precision, the sections cut from the Cartesian
    ! calculator's device state, the terms finished in double; a section is cut for every entry of a round
    subroutine eval_batch( self, rnd )
        class(polarft_cont_calc), intent(inout) :: self
        type(polar_cont_round),   intent(inout) :: rnd
        real(real64) :: frame(3, 3), v(3, 2)
        integer      :: e, a, b, n
        self%msg = ''
        if( .not. self%exists .or. .not. allocated(rnd%rref) )then
            self%msg = 'polarft_cont_calc%eval_batch: refused: no calculator or no drawn references'
            return
        endif
        if( .not. allocated(self%cftc%ws) )then
            self%msg = 'polarft_cont_calc%eval_batch: refused: the Cartesian references are not on the device'
            return
        endif
        n = size(rnd%iptcl)
        rnd%solve = POLAR_CONT_SOLVES%view
        if( allocated(rnd%rows) ) deallocate(rnd%rows)
        allocate(rnd%rows(15, n))
        do e = 1, n
            call view_frame_jacobian(rnd%rref(:, :, e), rnd%x(4:5, e), frame, v)
            do a = 1, 3
                do b = 1, 3
                    rnd%rows(3 * (a - 1) + b, e) = real(frame(a, b), real32)
                end do
                do b = 1, 2
                    rnd%rows(9 + 3 * (b - 1) + a, e) = real(v(a, b), real32)
                end do
            end do
        end do
        call self%pftc%eval_round(rnd, self%cftc%ws)
        self%msg = self%pftc%message()
        self%cache(1)%nsections = self%cache(1)%nsections + int(n, int64)
        self%cache(1)%nevals    = self%cache(1)%nevals + int(n, int64)
    end subroutine eval_batch

    ! solves (drawn references set), sections cut and cost evaluations since new, over every thread
    subroutine get_counts( self, nsolves, nsections, nevals )
        class(polarft_cont_calc), intent(in)  :: self
        integer(int64),           intent(out) :: nsolves, nsections, nevals
        nsolves   = 0_int64
        nsections = 0_int64
        nevals    = 0_int64
        if( .not. allocated(self%cache) ) return
        nsolves   = sum(self%cache(:)%nsolves)
        nsections = sum(self%cache(:)%nsections)
        nevals    = sum(self%cache(:)%nevals)
    end subroutine get_counts

    ! the frame F = T(omega) R_ref at which the section of tilts omega is cut
    function view_frame( rref, omega ) result(frame)
        real(real64), intent(in) :: rref(3, 3), omega(2)
        real(real64) :: frame(3, 3), v(3, 2)
        call view_frame_jacobian(rref, omega, frame, v)
    end function view_frame

    ! the calling thread's section of particle iptcl's drawn reference at tilts omega and its two tilt derivatives,
    ! cut unless cached (the tester's query of what an evaluation reads); NaN when refused, with the refusal kept
    subroutine cut_section( self, iptcl, omega, sect, dsect )
        class(polarft_cont_calc), intent(inout) :: self
        integer,                  intent(in)    :: iptcl
        real(real64),             intent(in)    :: omega(2)
        complex(real32),          intent(out)   :: sect(:,:), dsect(:,:,:)
        real(real32) :: nan
        integer      :: ithr
        nan   = ieee_value(nan, ieee_quiet_nan)
        sect  = cmplx(nan, nan, real32)
        dsect = cmplx(nan, nan, real32)
        ithr  = self%thread_cache()
        if( ithr == 0 ) return
        if( .not. self%ensure_section(ithr, iptcl, omega) ) return
        sect  = self%cache(ithr)%sect
        dsect = self%cache(ithr)%dsect
    end subroutine cut_section

    ! the refusal of new, or of the calling thread's last query; empty when there is none
    function message( self ) result(msg)
        class(polarft_cont_calc), intent(in) :: self
        character(len=:), allocatable :: msg
        integer                       :: ithr
        msg = ''
        if( allocated(self%msg) ) msg = self%msg
        if( len(msg) > 0 .or. .not. self%exists ) return
        ithr = 1
        !$ ithr = omp_get_thread_num() + 1
        if( ithr > size(self%cache) ) return
        if( self%cache(ithr)%refusal > 0 ) msg = trim(REFUSALS(self%cache(ithr)%refusal))
    end function message

    ! ---- private ---------------------------------------------------------------------------------------------------

    ! the calling thread's cache, 0 before new or for a thread beyond the team at new
    integer function thread_cache( self ) result(ithr)
        class(polarft_cont_calc), intent(in) :: self
        ithr = 0
        if( .not. self%exists ) return
        ithr = 1
        !$ ithr = omp_get_thread_num() + 1
        if( ithr > size(self%cache) ) ithr = 0
    end function thread_cache

    ! the thread's section at tilts omega of its drawn reference, cut unless cached; false when refused
    logical function ensure_section( self, ithr, iptcl, omega ) result(ok)
        class(polarft_cont_calc), intent(inout) :: self
        integer,                  intent(in)    :: ithr, iptcl
        real(real64),             intent(in)    :: omega(2)
        real(real64) :: frame(3, 3), v(3, 2)
        ok = .false.
        associate( c => self%cache(ithr) )
            c%refusal = 0
            if( .not. c%l_ref )then
                c%refusal = 1
            else if( self%pftc%get_pftsz() /= self%pftsz .or. any(self%pftc%get_kfromto() /= self%kfromto) )then
                c%refusal = 2
            else if( self%pftc%ptcl_iseven(iptcl) .neqv. c%iseven )then
                c%refusal = 3
            endif
            if( c%refusal > 0 ) return
            if( .not. c%l_sect .or. any(transfer(omega, 0_int64, 2) /= transfer(c%omega, 0_int64, 2)) )then
                call view_frame_jacobian(c%rref, omega, frame, v)
                call cut(self, ithr, frame, v)
                c%omega     = omega
                c%l_sect    = .true.
                c%nsections = c%nsections + 1_int64
                if( any(ieee_is_nan(real(c%sect))) .or. any(ieee_is_nan(real(c%dsect))) )then
                    c%refusal = 4
                    c%l_sect  = .false.
                    return
                endif
            endif
            ok = .true.
        end associate
    end function ensure_section

    ! the section at the frame and its derivatives along the rotation directions v(:, a) (left increments F ->
    ! exp([v_a]x) F, in the section frame) into thread ithr's cache: with q the polar sample in the section frame and
    ! g = F grad V its gradient in that frame, dS = -g . (v_a x q)
    subroutine cut( self, ithr, frame, v )
        class(polarft_cont_calc), intent(inout) :: self
        integer,                  intent(in)    :: ithr
        real(real64),             intent(in)    :: frame(3, 3), v(3, 2)
        complex(real32) :: val, grad(3), gs(3)
        real(real32)    :: f(3, 3), vs(3, 2), loc(3), q1, q2
        integer         :: k, irot, a
        f  = real(frame, real32)
        vs = real(v, real32)
        do k = self%kfromto(1), self%kfromto(2)
            do irot = 1, self%pftsz
                q1  = self%q(1, irot, k)
                q2  = self%q(2, irot, k)
                loc = q1 * f(1, :) + q2 * f(2, :)
                call self%cftc%gather_ref(self%cache(ithr)%state, self%cache(ithr)%iseven, loc, val, grad)
                gs  = f(:, 1) * grad(1) + f(:, 2) * grad(2) + f(:, 3) * grad(3)
                self%cache(ithr)%sect(irot, k) = val
                do a = 1, 2
                    self%cache(ithr)%dsect(irot, k, a) = -(vs(3, a) * (q1 * gs(2) - q2 * gs(1)) + (vs(1, a) * q2 - vs(2, a) * q1) * gs(3))
                end do
            end do
        end do
    end subroutine cut

    ! F = exp([w]x) R_ref for w = (omega, 0) and the left-Jacobian columns v(:, a) = J_l(w) e_a: a change d of omega
    ! moves the frame by exp([J_l d]x) to first order, J_l = I + (1 - cos t)/t**2 [w]x + (t - sin t)/t**3 [w]x**2
    pure subroutine view_frame_jacobian( rref, omega, frame, v )
        real(real64), intent(in)  :: rref(3, 3), omega(2)
        real(real64), intent(out) :: frame(3, 3), v(3, 2)
        real(real64) :: w(3), wx(3, 3), wx2(3, 3), t, t2, s1, c1, a1, e(3, 3), jl(3, 3)
        integer      :: i
        w   = [omega(1), omega(2), 0._real64]
        wx  = reshape([0._real64, w(3), -w(2), -w(3), 0._real64, w(1), w(2), -w(1), 0._real64], [3, 3])
        wx2 = matmul(wx, wx)
        t2  = sum(w * w)
        t   = sqrt(t2)
        if( t < TAYLOR_BELOW )then
            s1 = 1._real64 - t2 / 6._real64
            c1 = 0.5_real64 - t2 / 24._real64
            a1 = 1._real64 / 6._real64 - t2 / 120._real64
        else
            s1 = sin(t) / t
            c1 = (1._real64 - cos(t)) / t2
            a1 = (t - sin(t)) / (t2 * t)
        endif
        e  = s1 * wx + c1 * wx2
        jl = c1 * wx + a1 * wx2
        do i = 1, 3
            e(i, i)  = e(i, i) + 1._real64
            jl(i, i) = jl(i, i) + 1._real64
        end do
        frame = matmul(e, rref)
        v     = jl(:, 1:2)
    end subroutine view_frame_jacobian

end module mlxf_toy_polarft_cont_calc
