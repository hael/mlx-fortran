!@descr: shared numerical tolerances, seeds, benchmark dimensions and expected failures for binding tests
module mlxf_test_defs
use, intrinsic :: iso_fortran_env, only: real32, real64
implicit none
private :: real32, real64

! Match the exact suite and assertion text. The question number identifies the upstream defect.
type :: expected_failure
    character(len=32) :: suite    = ''
    character(len=96) :: message  = ''
    integer           :: question = 0
end type expected_failure

! the failures a CUDA session expects, one line an assertion. Only a defect of MLX with its versioned record enters, never
! a rounding miss of the library; a listed assertion that passes is a failure, so the list only shrinks
type(expected_failure), parameter :: CUDA_EXPECTED(*) = [expected_failure ::]

! the small user-cost fixtures' float32 rounding allowance, relative to max(1, abs(host reference))
real(real64), parameter :: USER_COST_TOL = real(1.e-5_real32, real64)

! Dimensions of the batched conjugate-transpose product in the BLAS benchmark.
integer, parameter :: BLAS_POLAR_NB  = 16
integer, parameter :: BLAS_POLAR_NR  = 32
integer, parameter :: BLAS_POLAR_N2K = 122
integer, parameter :: BLAS_POLAR_N1  = 183

! the samplers' tester: the size of a sample, and the standard errors within which a sample's mean and variance must
! lie of the distribution's (the normal approximation of an estimator's error: a false failure about 6e-7 a check)
integer,      parameter :: RANDOM_NSAMPLES = 2**20
real(real64), parameter :: RANDOM_SIGMAS   = 5._real64

! the elementwise testers: points per function, the calibration seed and the seeds it judges
integer,      parameter :: ELEM_NPOINTS          = 1024
integer,      parameter :: ELEM_SEED_CALIBRATION = 1
integer,      parameter :: ELEM_SEEDS_JUDGED(2)  = [2, 3]
! the ceiling of a float32 tolerance (64 epsilons) and the floors of every tolerance (4 epsilons of the result's
! kind), errors relative to max(1, |reference|)
real(real64), parameter :: ELEM_CEILING          = 64._real64*real(epsilon(1._real32), real64)
real(real64), parameter :: ELEM_FLOOR32          = 4._real64*real(epsilon(1._real32), real64)
real(real64), parameter :: ELEM_FLOOR64          = 4._real64*epsilon(1._real64)
! a function's largest error relative to max(1, |reference|): f32 for float32 results on either device, f64 for
! float64 results on the CPU device
type :: elem_tolerance
    character(len=24) :: name = ''
    real(real64)      :: f32  = 0._real64
    real(real64)      :: f64  = 0._real64
end type elem_tolerance

! Use twice the largest seed-1 error on either device or the arithmetic floor, whichever is larger. The table
! allows float32 rounding for sin and cos. A separate CPU test checks their float64 precision.
type(elem_tolerance), parameter :: ELEM_TOLERANCES(41) = [&
    &elem_tolerance('abs', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('sin', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('cos', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('tan', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('sinh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('cosh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('tanh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('log', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('log10', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('erf', 1.509527616e-06_real64, 7.614142292e-07_real64), &
    &elem_tolerance('asin', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('acos', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('atan', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('asinh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('acosh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('atanh', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('floor', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('ceiling', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('aint', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_round', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_sign', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_sigmoid', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('mlx_square', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_reciprocal', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_rsqrt', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_expm1', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_log1p', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_log2', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_erfinv', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('mlx_degrees', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_radians', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_stop_gradient', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_copy', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('operator(+)', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('atan2', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('modulo', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('min', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('operator(**)', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_logaddexp', 4.768371582e-07_real64, 4.768371582e-07_real64), &
    &elem_tolerance('mlx_floor_divide', 4.768371582e-07_real64, 8.881784197e-16_real64), &
    &elem_tolerance('mlx_divmod', 4.768371582e-07_real64, 8.881784197e-16_real64)]

! The general GPU sweep allows twice the seed-1 error. A separate accuracy test checks the tighter bound.
real(real64), parameter :: ELEM_GPU_EXPM1 = 4.010555858e-05_real64

! the reduction testers' fixtures per seed: a form with dimensions runs on this many at once, so that a seed's
! largest error is taken over about a thousand reduced values
integer, parameter :: REDUCE_NBATCH = 16

! Scale errors by max(1, |reference|) and calibrate as for ELEM_TOLERANCES. Use float32 bounds for logsumexp,
! logcumsumexp and softmax even with float64 storage.
type(elem_tolerance), parameter :: REDUCE_TOLERANCES(16) = [&
    &elem_tolerance('sum', 1.795589924e-06_real64, ELEM_FLOOR64), &
    &elem_tolerance('product', ELEM_FLOOR32, 2.251676254e-15_real64), &
    &elem_tolerance('mlx_mean', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_median', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_var', 8.436885142e-07_real64, 1.117111451e-15_real64), &
    &elem_tolerance('mlx_std', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_logsumexp', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_cumsum', 3.725346026e-06_real64, ELEM_FLOOR64), &
    &elem_tolerance('mlx_cumprod', 6.648052118e-07_real64, ELEM_FLOOR64), &
    &elem_tolerance('mlx_logcumsumexp', 5.597391568e-07_real64, ELEM_FLOOR32), &
    &elem_tolerance('mlx_softmax', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_linspace', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_bartlett', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_blackman', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_hamming', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_hanning', ELEM_FLOOR32, ELEM_FLOOR64)]

! the transform testers' fixtures per seed, along a fourth dimension: a seed's largest error is taken over about
! a thousand transformed values
integer, parameter :: FFT_NBATCH = 8

! Scale transforms by max(1, peak |reference|) and frequencies by max(1, |reference|) per entry. Use float32
! bounds even for CPU float64 inputs.
type(elem_tolerance), parameter :: FFT_TOLERANCES(8) = [&
    &elem_tolerance('mlx_fftn', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_ifftn', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_rfftn', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_irfftn', 4.979893410e-07_real64, 4.979893410e-07_real64), &
    &elem_tolerance('mlx_rfft2', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_irfft2', 4.796738626e-07_real64, 4.796738626e-07_real64), &
    &elem_tolerance('mlx_fftfreq', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_rfftfreq', ELEM_FLOOR32, ELEM_FLOOR32)]

! Scale dot-product errors by max(1, (|a| |b|)(i,j)). Only segmented products use the float64 column on CPU.
type(elem_tolerance), parameter :: MM_TOLERANCES(3) = [&
    &elem_tolerance('mlx_gather_mm', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_block_masked_mm', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_segmented_mm', ELEM_FLOOR32, ELEM_FLOOR64)]

! Scale each error by max(1, the same product of magnitudes). The Hadamard transform uses only the float32
! bound.
type(elem_tolerance), parameter :: PRODUCT_TOLERANCES(9) = [&
    &elem_tolerance('mlx_inner', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_outer', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_kron', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_vecdot', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_cross', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_tensordot', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_einsum', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_addmm', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_hadamard_transform', ELEM_FLOOR32, ELEM_FLOOR64)]

! the bound of a backward-stable factorisation or solve: this many times the matrix order times the epsilon of the
! result's kind, for a backward error, a residual and the departure of a factor from orthogonal
real(real64), parameter :: LINALG_RESIDUAL_FACTOR = 10._real64

! Scale determinant and norm errors by max(1, |reference|). Use the result kind's floor.
type(elem_tolerance), parameter :: MATRIX_TOLERANCES(5) = [&
    &elem_tolerance('mlx_det', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_slogdet', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('norm2', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_norm', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_norm_matrix', ELEM_FLOOR32, ELEM_FLOOR64)]

! Compare convolutions against the sum of absolute terms with a scale floor of one. Only the float32 bound
! applies.
type(elem_tolerance), parameter :: CONV_TOLERANCES(7) = [&
    &elem_tolerance('mlx_conv1d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv2d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv3d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv_general', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv_transpose1d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv_transpose2d', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_conv_transpose3d', ELEM_FLOOR32, ELEM_FLOOR32)]

! Compare with real64 loops at scale max(1, |reference|). Use float32 bounds for float64 storage too. At 64
! features, also check the fused GPU attention kernel.
type(elem_tolerance), parameter :: FAST_TOLERANCES(6) = [&
    &elem_tolerance('mlx_layer_norm', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_rms_norm', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_rope', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_attention', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_attention_fused', ELEM_FLOOR32, ELEM_FLOOR32), &
    &elem_tolerance('mlx_cross_entropy', ELEM_FLOOR32, ELEM_FLOOR32)]

! Rotary embedding errors grow with angle and vary across GPUs. Double the largest GPU error from seed 1 and
! keep the CPU bound separate.
real(real64), parameter :: FAST_GPU_ROPE = 4.942484934e-06_real64

! Check transform derivatives against closed forms with error scaled by max(1, the corresponding sum of
! magnitudes).
type(elem_tolerance), parameter :: GRAD_TOLERANCES(3) = [&
    &elem_tolerance('mlx_value_and_grad', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_vjp', ELEM_FLOOR32, ELEM_FLOOR64), &
    &elem_tolerance('mlx_jvp', ELEM_FLOOR32, ELEM_FLOOR64)]

! Compare the JVP with a central difference of step h and check <c, J t> = <J^T c, t> independently using the
! VJP. Scale both errors by the larger magnitude or one, whichever is greater.
real(real64), parameter :: GRAD_STEP64         = 1.e-5_real64
real(real64), parameter :: GRAD_FORWARD64      = 1.e-7_real64
real(real64), parameter :: GRAD_REVERSE64      = 1.e-12_real64
real(real64), parameter :: GRAD_STEP32         = 1.e-2_real64
real(real64), parameter :: GRAD_FORWARD32      = 1.e-3_real64
real(real64), parameter :: GRAD_REVERSE32      = 1.e-4_real64
! the seeds of the comparison's tangents and cotangents (one more for each input or output) and of the weights
! of the tests' scalar functions
integer,      parameter :: GRAD_TANGENT_SEED   = 7100
integer,      parameter :: GRAD_COTANGENT_SEED = 7200
integer,      parameter :: GRAD_WEIGHT_SEED    = 7300

! the modes of a derivative a comparison checks: both, or the only one MLX has for an operation (forward:
! mlx_jvp; reverse: mlx_vjp, then held against the central difference at the forward floor)
type :: grad_mode_kinds
    integer :: both    = 1
    integer :: forward = 2
    integer :: reverse = 3
end type grad_mode_kinds
type(grad_mode_kinds), parameter :: GRAD_MODES = grad_mode_kinds()

end module mlxf_test_defs
