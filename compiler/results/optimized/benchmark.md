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
| dot | n=64 | 977 | 75 | 111 | 13.03× |
| dot | n=512 | 7,502 | 306 | 481 | 24.52× |
| dot | n=4096 | 59,522 | 2,126 | 3,614 | 28.00× |
| gemv | 64x64 | 61,540 | 4,561 | 5,180 | 13.49× |
| gemv | 128x784 | 1,484,252 | 77,444 | 128,911 | 19.17× |
| gemm | 16x16x16 | 65,786 | 9,823 | 8,528 | 6.70× |
| gemm | 32x32x64 | 972,166 | 66,830 | 82,785 | 14.55× |
| conv3x3 | 10x10x8 f8 | 689,203 | 98,530 | 90,422 | 6.99× |
| conv3x3 | 10x10x16 f16 | 2,559,202 | 319,998 | 283,242 | 8.00× |
| mlp | 784-128-10 | 1,248,441 | 83,406 | 143,295 | 14.97× |

## Extra memory delay 20 cycles

| Kernel | Shape | Scalar cycles | Auto cycles | Handwritten cycles | Auto speedup |
| --- | --- | ---: | ---: | ---: | ---: |
| dot | n=64 | 997 | 75 | 134 | 13.29× |
| dot | n=512 | 7,502 | 306 | 481 | 24.52× |
| dot | n=4096 | 59,542 | 2,146 | 3,613 | 27.75× |
| gemv | 64x64 | 61,549 | 4,581 | 5,203 | 13.44× |
| gemv | 128x784 | 1,517,472 | 110,924 | 162,531 | 13.68× |
| gemm | 16x16x16 | 65,786 | 9,843 | 8,528 | 6.68× |
| gemm | 32x32x64 | 972,226 | 66,830 | 82,816 | 14.55× |
| conv3x3 | 10x10x8 f8 | 689,223 | 98,530 | 90,442 | 7.00× |
| conv3x3 | 10x10x16 f16 | 2,559,202 | 319,998 | 283,242 | 8.00× |
| mlp | 784-128-10 | 1,282,722 | 117,846 | 177,395 | 10.88× |

## Extra memory delay 40 cycles

| Kernel | Shape | Scalar cycles | Auto cycles | Handwritten cycles | Auto speedup |
| --- | --- | ---: | ---: | ---: | ---: |
| dot | n=64 | 1,017 | 75 | 154 | 13.56× |
| dot | n=512 | 7,502 | 306 | 481 | 24.52× |
| dot | n=4096 | 59,562 | 2,166 | 3,617 | 27.50× |
| gemv | 64x64 | 61,549 | 4,601 | 5,223 | 13.38× |
| gemv | 128x784 | 1,550,692 | 144,404 | 196,211 | 10.74× |
| gemm | 16x16x16 | 65,786 | 9,863 | 8,528 | 6.67× |
| gemm | 32x32x64 | 972,286 | 66,830 | 82,856 | 14.55× |
| conv3x3 | 10x10x8 f8 | 689,243 | 98,530 | 90,462 | 7.00× |
| conv3x3 | 10x10x16 f16 | 2,559,202 | 319,998 | 283,242 | 8.00× |
| mlp | 784-128-10 | 1,317,001 | 152,286 | 211,498 | 8.65× |

## Extra memory delay 80 cycles

| Kernel | Shape | Scalar cycles | Auto cycles | Handwritten cycles | Auto speedup |
| --- | --- | ---: | ---: | ---: | ---: |
| dot | n=64 | 1,057 | 75 | 194 | 14.09× |
| dot | n=512 | 7,502 | 306 | 481 | 24.52× |
| dot | n=4096 | 59,602 | 2,206 | 3,613 | 27.02× |
| gemv | 64x64 | 61,549 | 4,641 | 5,263 | 13.26× |
| gemv | 128x784 | 1,617,132 | 211,364 | 263,391 | 7.65× |
| gemm | 16x16x16 | 65,786 | 9,903 | 8,528 | 6.64× |
| gemm | 32x32x64 | 972,406 | 66,829 | 82,936 | 14.55× |
| conv3x3 | 10x10x8 f8 | 689,283 | 98,530 | 90,502 | 7.00× |
| conv3x3 | 10x10x16 f16 | 2,559,202 | 319,998 | 283,242 | 8.00× |
| mlp | 784-128-10 | 1,385,561 | 221,166 | 279,695 | 6.26× |

## Input hashes

- ELF SHA-256 `ac62ce16d5d5ddad6b22228f314a826c8114dbcc21a356ad1b33500d7f2bdd3e`
- HEX SHA-256 `05db207d33e22f5554718199069752dc7e87f7c13ec20ef96bf4a7c9a98b31e4`
