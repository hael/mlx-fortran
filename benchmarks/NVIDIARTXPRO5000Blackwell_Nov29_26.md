# The workflows: the toy's CPU route and the GPU, in the same setting

Times in seconds per pass (the headline: from the first part's go to the last part's end of its timed passes, over the passes; the median of the invocations). A stage's seconds are the slowest part's in the profile pass. The ratio is CPU over GPU. The CPU pass is the toy's own CPU route; the GPU pass adds the one GPU, shared by the parts. Times never pass or fail.

## insert, size=bench, nparts=6, nthr=8

| Mode | Invocations | Per pass (s), each | Headline (s) | Spread | MLX peak, summed (B) | Largest resident (B) |
| --- | --- | --- | --- | --- | --- | --- |
| cpu | 2 | 0.717, 0.7354 | 0.7262 | 2.57 % (beyond 2.3 %) | 0 | 1308590080 |
| gpu | 2 | 0.6181, 0.6293 | 0.6237 | 1.80 % | 4881757500 | 1310654464 |

Summed median rate, cpu: 9860.8, 9433.2 plane copies per second (each invocation: every part's work over its median pass, summed over the parts).
Summed median rate, gpu: 10914, 10806 plane copies per second (each invocation: every part's work over its median pass, summed over the parts).

| Stage | CPU (s) | GPU (s) | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| prep_planes | 0.09168 | 0.07001 | 1.31 |  |
| insert_planes_batch | 0.4062 | 0.4068 | 1.00 |  |
| compress_exp | 0.1198 | 0.09263 | 1.29 |  |
| sampl_dens_correct | 0.04969 | 0.07611 | 0.65 |  |
| **headline** | 0.7262 | 0.6237 | **1.16** | |

## insert, size=bench, nparts=12, nthr=8

| Mode | Invocations | Per pass (s), each | Headline (s) | Spread | MLX peak, summed (B) | Largest resident (B) |
| --- | --- | --- | --- | --- | --- | --- |
| cpu | 2 | 0.5098, 0.5733 | 0.5415 | 12.44 % (beyond 2.3 %) | 0 | 975753216 |
| gpu | 2 | 0.6654, 0.6917 | 0.6786 | 3.95 % (beyond 2.3 %) | 5316738000 | 1057337344 |

Summed median rate, cpu: 12077, 11828 plane copies per second (each invocation: every part's work over its median pass, summed over the parts).
Summed median rate, gpu: 10389, 9554.8 plane copies per second (each invocation: every part's work over its median pass, summed over the parts).

| Stage | CPU (s) | GPU (s) | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| prep_planes | 0.04276 | 0.04563 | 0.94 |  |
| insert_planes_batch | 0.2909 | 0.3262 | 0.89 |  |
| compress_exp | 0.1439 | 0.1657 | 0.87 |  |
| sampl_dens_correct | 0.05995 | 0.1376 | 0.44 |  |
| **headline** | 0.5415 | 0.6786 | **0.80** | |

## match, size=bench, nparts=6, nthr=8

| Mode | Invocations | Per pass (s), each | Headline (s) | Spread | MLX peak, summed (B) | Largest resident (B) |
| --- | --- | --- | --- | --- | --- | --- |
| cpu | 2 | 18.03, 18.04 | 18.04 | 0.05 % | 0 | 1898094592 |
| gpu | 2 | 0.9604, 0.897 | 0.9287 | 7.07 % (beyond 2.3 %) | 25747317000 | 4549545984 |

Summed median rate, cpu: 8.4183e+05, 8.3572e+05 pairs per second (each invocation: every part's work over its median pass, summed over the parts).
Summed median rate, gpu: 1.7664e+07, 1.8575e+07 pairs per second (each invocation: every part's work over its median pass, summed over the parts).

| Stage | CPU (s) | GPU (s) | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| memoize_ptcls | 0.2831 | 0.3002 | 0.94 |  |
| fill_tab | 17.55 | 0.5274 | 33.28 | slow baseline (3.74 of the reference) |
| assign | 0.003525 | 0.005387 | 0.65 |  |
| **headline** | 18.04 | 0.9287 | **19.42** | |

## pcg, size=bench, nparts=1, nthr=8

One process with all the threads of the setting: `nparts=3 nthr=10` is run as `nparts=1 nthr=30`.

| Mode | Invocations | Per pass (s), each | Headline (s) | Spread | MLX peak, summed (B) | Largest resident (B) |
| --- | --- | --- | --- | --- | --- | --- |
| cpu | 2 | 4.352, 4.37 | 4.361 | 0.42 % | 0 | 1895788544 |
| gpu | 2 | 0.7764, 0.805 | 0.7907 | 3.69 % (beyond 2.3 %) | 4970587000 | 1777606656 |

Summed median rate, cpu: 0.46307, 0.45706 half maps per second (each invocation: every part's work over its median pass, summed over the parts).
Summed median rate, gpu: 2.5793, 2.4963 half maps per second (each invocation: every part's work over its median pass, summed over the parts).

| Stage | CPU (s) | GPU (s) | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| set_raw_accum | 0.1135 | 0.1589 | 0.71 |  |
| end_accum | 0.6708 | 0.3413 | 1.97 |  |
| solve_2 | 1.04 | 0.1086 | 9.58 |  |
| solve_5 | 2.56 | 0.1687 | 15.18 |  |
| **headline** | 4.361 | 0.7907 | **5.52** | |

No reference cost per thread is in hand for this workflow at this size.

## pose, size=bench, nparts=6, nthr=8

| Mode | Invocations | Per pass (s), each | Headline (s) | Spread | MLX peak, summed (B) | Largest resident (B) |
| --- | --- | --- | --- | --- | --- | --- |
| cpu | 2 | 15.46, 13.52 | 14.49 | 14.38 % (beyond 2.3 %) | 0 | 1597997056 |
| gpu | 2 | 3.065, 3.573 | 3.319 | 16.55 % (beyond 2.3 %) | 20234382000 | 1842073600 |

Summed median rate, cpu: 3469.9, 3800.3 particles per second (each invocation: every part's work over its median pass, summed over the parts).
Summed median rate, gpu: 15950, 14280 particles per second (each invocation: every part's work over its median pass, summed over the parts).

| Stage | CPU (s) | GPU (s) | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| set_ref | 0.2811 | 0.3886 | 0.72 |  |
| align | 12.9 | 2.556 | 5.05 |  |
| **headline** | 14.49 | 3.319 | **4.37** | |

No reference cost per thread is in hand for this workflow at this size.

## reproject, size=bench, nparts=4, nthr=8

| Mode | Invocations | Per pass (s), each | Headline (s) | Spread | MLX peak, summed (B) | Largest resident (B) |
| --- | --- | --- | --- | --- | --- | --- |
| cpu | 2 | 2.596, 2.634 | 2.615 | 1.46 % | 0 | 1966956544 |
| gpu | 2 | 0.5634, 0.5454 | 0.5544 | 3.30 % (beyond 2.3 %) | 19603537000 | 2214678528 |

Summed median rate, cpu: 8.6052e+07, 8.6252e+07 samples per second (each invocation: every part's work over its median pass, summed over the parts).
Summed median rate, gpu: 4.1779e+08, 4.5449e+08 samples per second (each invocation: every part's work over its median pass, summed over the parts).

| Stage | CPU (s) | GPU (s) | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| pad_fft | 0.29 | 0.3616 | 0.80 |  |
| expand_cmat | 0.06308 | 0.02448 | 2.58 |  |
| vol_pad2ref_pfts_opt | 2.299 | 0.02389 | 96.24 | slow baseline (9.20 of the reference) |
| memoize_refs | 0.0006926 | 0.06349 | 0.01 |  |
| **headline** | 2.615 | 0.5544 | **4.72** | |

## reproject, size=bench, nparts=6, nthr=8

| Mode | Invocations | Per pass (s), each | Headline (s) | Spread | MLX peak, summed (B) | Largest resident (B) |
| --- | --- | --- | --- | --- | --- | --- |
| cpu | 2 | 3.129, 3.096 | 3.113 | 1.04 % | 0 | 1975508992 |

Summed median rate, cpu: 1.1559e+08, 1.1221e+08 samples per second (each invocation: every part's work over its median pass, summed over the parts).

| Stage | CPU (s) | GPU (s) | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| pad_fft | 0.3136 | - | - |  |
| expand_cmat | 0.07325 | - | - |  |
| vol_pad2ref_pfts_opt | 2.556 | - | - | slow baseline (10.23 of the reference) |
| memoize_refs | 0.0008737 | - | - |  |
| **headline** | 3.113 | - | **-** | |

## reproject, size=bench, nparts=12, nthr=8

| Mode | Invocations | Per pass (s), each | Headline (s) | Spread | MLX peak, summed (B) | Largest resident (B) |
| --- | --- | --- | --- | --- | --- | --- |
| cpu | 2 | 4.23, 4.292 | 4.261 | 1.46 % | 0 | 1981857792 |

Summed median rate, cpu: 1.6912e+08, 1.6935e+08 samples per second (each invocation: every part's work over its median pass, summed over the parts).

| Stage | CPU (s) | GPU (s) | CPU / GPU | Flags |
| --- | --- | --- | --- | --- |
| pad_fft | 0.3901 | - | - |  |
| expand_cmat | 0.09469 | - | - |  |
| vol_pad2ref_pfts_opt | 3.338 | - | - | slow baseline (13.36 of the reference) |
| memoize_refs | 0.0009965 | - | - |  |
| **headline** | 4.261 | - | **-** | |
