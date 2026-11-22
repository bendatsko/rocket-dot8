# DOT8 compiler benchmarks

All variants executed in one binary on the simulated Rocket with the DOT8 coprocessor.
Each timed call follows one warm-up call to the same variant. Input generation, output
comparison, and printing are outside the timed region. The timings include call overhead.
The MNIST row measures classification of one exported sample using the trained weights.
Every output matched the scalar version, and Rocket's retired-instruction counts matched Spike.
Cycle counts are from cycle-accurate Rocket simulation. Spike is used for correctness and
retired-instruction counts. The delay is the extra latency per external memory request.

Automatic speedup is scalar cycles divided by automatic cycles.

## Extra memory delay 0 cycles

| Kernel | Shape | Scalar cycles | Auto cycles | Handwritten cycles | Auto speedup |
| --- | --- | ---: | ---: | ---: | ---: |
| dot | n=64 | 977 | 129 | 111 | 7.57× |
| dot | n=512 | 7,502 | 685 | 481 | 10.95× |
| dot | n=4096 | 59,490 | 5,165 | 3,614 | 11.52× |
| gemv | 64x64 | 61,549 | 7,411 | 5,180 | 8.31× |
| gemv | 128x784 | 1,484,518 | 154,249 | 128,878 | 9.62× |
| gemm | 16x16x16 | 65,786 | 14,020 | 8,528 | 4.69× |
| gemm | 32x32x64 | 972,120 | 116,489 | 82,762 | 8.35× |
| conv3x3 | 10x10x8 f8 | 661,043 | 240,583 | 89,400 | 2.75× |
| conv3x3 | 10x10x16 f16 | 2,444,751 | 576,972 | 291,562 | 4.24× |
| mlp | 784-128-10 | 1,351,246 | 159,376 | 145,371 | 8.48× |

## Extra memory delay 20 cycles

| Kernel | Shape | Scalar cycles | Auto cycles | Handwritten cycles | Auto speedup |
| --- | --- | ---: | ---: | ---: | ---: |
| dot | n=64 | 997 | 129 | 131 | 7.73× |
| dot | n=512 | 7,502 | 685 | 481 | 10.95× |
| dot | n=4096 | 59,490 | 5,169 | 3,614 | 11.51× |
| gemv | 64x64 | 61,549 | 7,450 | 5,200 | 8.26× |
| gemv | 128x784 | 1,518,118 | 187,569 | 162,478 | 8.09× |
| gemm | 16x16x16 | 65,790 | 14,040 | 8,528 | 4.69× |
| gemm | 32x32x64 | 972,140 | 116,489 | 82,802 | 8.35× |
| conv3x3 | 10x10x8 f8 | 661,063 | 240,583 | 89,420 | 2.75× |
| conv3x3 | 10x10x16 f16 | 2,444,751 | 576,972 | 291,562 | 4.24× |
| mlp | 784-128-10 | 1,385,366 | 193,776 | 179,771 | 7.15× |

## Extra memory delay 40 cycles

| Kernel | Shape | Scalar cycles | Auto cycles | Handwritten cycles | Auto speedup |
| --- | --- | ---: | ---: | ---: | ---: |
| dot | n=64 | 1,017 | 129 | 151 | 7.88× |
| dot | n=512 | 7,502 | 693 | 481 | 10.83× |
| dot | n=4096 | 59,490 | 5,165 | 3,614 | 11.52× |
| gemv | 64x64 | 61,549 | 7,510 | 5,223 | 8.20× |
| gemv | 128x784 | 1,551,718 | 220,889 | 196,078 | 7.02× |
| gemm | 16x16x16 | 65,790 | 14,060 | 8,528 | 4.68× |
| gemm | 32x32x64 | 972,160 | 116,489 | 82,842 | 8.35× |
| conv3x3 | 10x10x8 f8 | 661,083 | 240,583 | 89,440 | 2.75× |
| conv3x3 | 10x10x16 f16 | 2,444,751 | 576,972 | 291,562 | 4.24× |
| mlp | 784-128-10 | 1,419,486 | 228,176 | 214,171 | 6.22× |

## Extra memory delay 80 cycles

| Kernel | Shape | Scalar cycles | Auto cycles | Handwritten cycles | Auto speedup |
| --- | --- | ---: | ---: | ---: | ---: |
| dot | n=64 | 1,057 | 129 | 191 | 8.19× |
| dot | n=512 | 7,502 | 693 | 481 | 10.83× |
| dot | n=4096 | 59,490 | 5,165 | 3,614 | 11.52× |
| gemv | 64x64 | 61,549 | 7,630 | 5,260 | 8.07× |
| gemv | 128x784 | 1,618,918 | 287,529 | 263,278 | 5.63× |
| gemm | 16x16x16 | 65,790 | 14,100 | 8,528 | 4.67× |
| gemm | 32x32x64 | 972,200 | 116,598 | 82,922 | 8.34× |
| conv3x3 | 10x10x8 f8 | 661,123 | 240,583 | 89,480 | 2.75× |
| conv3x3 | 10x10x16 f16 | 2,444,751 | 576,972 | 291,562 | 4.24× |
| mlp | 784-128-10 | 1,487,726 | 296,976 | 282,971 | 5.01× |

## Input hashes

- ELF SHA-256 `a731e16a76dfb20845b28fdabfa801e969953f3c37d7b4e863894c7ed8f66e4b`
- HEX SHA-256 `6f603c90daa37755933818a89d99d200d0c88bf4c94778f95b83ab1f2d6b18ba`
