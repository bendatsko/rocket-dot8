# rocket-dot8 results

Written by `make` on 2026-11-09 17:59 from these runs: Spike, Before: stock Rocket, After: Rocket with dot8, Before: stock Rocket, memory +20, After: Rocket with dot8, memory +20, Before: stock Rocket, memory +40, After: Rocket with dot8, memory +40, Before: stock Rocket, memory +80, After: Rocket with dot8, memory +80.

Benchmark program compiled with GCC 16.2.0.

Every coprocessor version gave the same answers as the plain version.

## Before and after: cycles on the simulated Rocket core

- **Before**: the stock Rocket core (rocket-chip's DefaultConfig, unchanged) running the plain version of each kernel.
- **After**: Rocket with our changes (the dot8 coprocessor) running the coprocessor version.
- **Speedup**: before divided by after.

### Before and after, no extra memory delay

| Kernel | Shape | MACs | Before (cycles) | After (cycles) | Speedup |
|---|---|---|---|---|---|
| dot | n=64 | 64 | 833 | 108 | 7.71x |
| dot | n=512 | 512 | 6,156 | 568 | 10.84x |
| dot | n=4096 | 4,096 | 49,537 | 3,911 | 12.67x |
| gemv | 64x64 | 4,096 | 46,108 | 5,143 | 8.97x |
| gemv | 128x784 | 100,352 | 1,129,091 | 114,049 | 9.90x |
| gemm | 16x16x16 | 4,096 | 52,643 | 9,368 | 5.62x |
| gemm | 32x32x64 | 65,536 | 801,320 | 86,505 | 9.26x |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,470 | 130,013 | 4.12x |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,046 | 350,961 | 5.36x |
| fir | 256 out 16 taps | 4,096 | 52,594 | 13,925 | 3.78x |
| fir | 256 out 64 taps | 16,384 | 199,753 | 26,342 | 7.58x |
| mlp | layer1 784->128 | 100,352 | 1,101,741 | 130,749 | 8.43x |
| mlp | layer2 128->10 | 1,280 | 14,430 | 1,505 | 9.59x |
| mlp | 784-128-10 | 101,632 | 1,116,718 | 132,868 | 8.40x |

Check: the plain code takes exactly the same number of cycles on both cores, so our changes did not slow down anything else.

#### Where the speedup comes from, no extra memory delay

Speedup = fewer instructions x fewer cycles per instruction. "Before" is the plain version on the stock core, "after" the coprocessor version on the core with dot8. README.md, "Where the speedup comes from", explains both factors.

| Kernel | Shape | Instr. per MAC, before | Instr. per MAC, after | Cycles per instr., before | Cycles per instr., after | Fewer instructions | Fewer cycles per instr. | Speedup |
|---|---|---|---|---|---|---|---|---|
| dot | n=64 | 7.30 | 1.12 | 1.78 | 1.50 | 6.49x | 1.19x | 7.71x |
| dot | n=512 | 7.04 | 0.80 | 1.71 | 1.39 | 8.83x | 1.23x | 10.84x |
| dot | n=4096 | 7.00 | 0.76 | 1.73 | 1.26 | 9.27x | 1.37x | 12.67x |
| gemv | 64x64 | 7.11 | 0.90 | 1.58 | 1.40 | 7.94x | 1.13x | 8.97x |
| gemv | 128x784 | 7.01 | 0.76 | 1.61 | 1.49 | 9.20x | 1.08x | 9.90x |
| gemm | 16x16x16 | 7.50 | 1.37 | 1.71 | 1.67 | 5.48x | 1.03x | 5.62x |
| gemm | 32x32x64 | 7.12 | 0.90 | 1.72 | 1.47 | 7.93x | 1.17x | 9.26x |
| conv3x3 | 10x10x8 f8 | 9.43 | 3.22 | 1.54 | 1.09 | 2.92x | 1.41x | 4.12x |
| conv3x3 | 10x10x16 f16 | 8.20 | 1.98 | 1.56 | 1.20 | 4.15x | 1.29x | 5.36x |
| fir | 256 out 16 taps | 7.44 | 2.39 | 1.73 | 1.42 | 3.12x | 1.21x | 3.78x |
| fir | 256 out 64 taps | 7.11 | 1.35 | 1.71 | 1.19 | 5.28x | 1.44x | 7.58x |
| mlp | layer1 784->128 | 7.03 | 0.78 | 1.56 | 1.67 | 9.00x | 0.94x | 8.43x |
| mlp | layer2 128->10 | 7.17 | 0.93 | 1.57 | 1.27 | 7.74x | 1.24x | 9.59x |
| mlp | 784-128-10 | 7.03 | 0.78 | 1.56 | 1.67 | 8.98x | 0.94x | 8.40x |

### Before and after, memory +20 cycles

| Kernel | Shape | MACs | Before (cycles) | After (cycles) | Speedup |
|---|---|---|---|---|---|
| dot | n=64 | 64 | 850 | 102 | 8.33x |
| dot | n=512 | 512 | 6,153 | 625 | 9.84x |
| dot | n=4096 | 4,096 | 49,785 | 4,091 | 12.17x |
| gemv | 64x64 | 4,096 | 46,148 | 5,323 | 8.67x |
| gemv | 128x784 | 100,352 | 1,162,471 | 147,289 | 7.89x |
| gemm | 16x16x16 | 4,096 | 52,643 | 9,388 | 5.61x |
| gemm | 32x32x64 | 65,536 | 801,380 | 86,545 | 9.26x |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,470 | 130,033 | 4.12x |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,086 | 351,027 | 5.36x |
| fir | 256 out 16 taps | 4,096 | 52,614 | 13,945 | 3.77x |
| fir | 256 out 64 taps | 16,384 | 199,753 | 26,342 | 7.58x |
| mlp | layer1 784->128 | 100,352 | 1,135,421 | 164,466 | 6.90x |
| mlp | layer2 128->10 | 1,280 | 14,470 | 1,505 | 9.61x |
| mlp | 784-128-10 | 101,632 | 1,151,163 | 167,113 | 6.89x |

Check: the plain code takes exactly the same number of cycles on both cores, so our changes did not slow down anything else.

#### Where the speedup comes from, memory +20 cycles

Speedup = fewer instructions x fewer cycles per instruction. "Before" is the plain version on the stock core, "after" the coprocessor version on the core with dot8. README.md, "Where the speedup comes from", explains both factors.

| Kernel | Shape | Instr. per MAC, before | Instr. per MAC, after | Cycles per instr., before | Cycles per instr., after | Fewer instructions | Fewer cycles per instr. | Speedup |
|---|---|---|---|---|---|---|---|---|
| dot | n=64 | 7.30 | 1.12 | 1.82 | 1.42 | 6.49x | 1.28x | 8.33x |
| dot | n=512 | 7.04 | 0.80 | 1.71 | 1.53 | 8.83x | 1.11x | 9.84x |
| dot | n=4096 | 7.00 | 0.76 | 1.74 | 1.32 | 9.27x | 1.31x | 12.17x |
| gemv | 64x64 | 7.11 | 0.90 | 1.58 | 1.45 | 7.94x | 1.09x | 8.67x |
| gemv | 128x784 | 7.01 | 0.76 | 1.65 | 1.93 | 9.20x | 0.86x | 7.89x |
| gemm | 16x16x16 | 7.50 | 1.37 | 1.71 | 1.67 | 5.48x | 1.02x | 5.61x |
| gemm | 32x32x64 | 7.12 | 0.90 | 1.72 | 1.47 | 7.93x | 1.17x | 9.26x |
| conv3x3 | 10x10x8 f8 | 9.43 | 3.22 | 1.54 | 1.09 | 2.92x | 1.41x | 4.12x |
| conv3x3 | 10x10x16 f16 | 8.20 | 1.98 | 1.56 | 1.20 | 4.15x | 1.29x | 5.36x |
| fir | 256 out 16 taps | 7.44 | 2.39 | 1.73 | 1.43 | 3.12x | 1.21x | 3.77x |
| fir | 256 out 64 taps | 7.11 | 1.35 | 1.71 | 1.19 | 5.28x | 1.44x | 7.58x |
| mlp | layer1 784->128 | 7.03 | 0.78 | 1.61 | 2.10 | 9.00x | 0.77x | 6.90x |
| mlp | layer2 128->10 | 7.17 | 0.93 | 1.58 | 1.27 | 7.74x | 1.24x | 9.61x |
| mlp | 784-128-10 | 7.03 | 0.78 | 1.61 | 2.10 | 8.98x | 0.77x | 6.89x |

### Before and after, memory +40 cycles

| Kernel | Shape | MACs | Before (cycles) | After (cycles) | Speedup |
|---|---|---|---|---|---|
| dot | n=64 | 64 | 870 | 97 | 8.97x |
| dot | n=512 | 512 | 6,153 | 685 | 8.98x |
| dot | n=4096 | 4,096 | 50,045 | 4,271 | 11.72x |
| gemv | 64x64 | 4,096 | 46,188 | 5,503 | 8.39x |
| gemv | 128x784 | 100,352 | 1,195,851 | 180,529 | 6.62x |
| gemm | 16x16x16 | 4,096 | 52,646 | 9,408 | 5.60x |
| gemm | 32x32x64 | 65,536 | 801,440 | 86,585 | 9.26x |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,464 | 130,053 | 4.12x |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,126 | 351,106 | 5.36x |
| fir | 256 out 16 taps | 4,096 | 52,634 | 13,965 | 3.77x |
| fir | 256 out 64 taps | 16,384 | 199,753 | 26,342 | 7.58x |
| mlp | layer1 784->128 | 100,352 | 1,169,101 | 198,166 | 5.90x |
| mlp | layer2 128->10 | 1,280 | 14,510 | 1,505 | 9.64x |
| mlp | 784-128-10 | 101,632 | 1,185,603 | 201,404 | 5.89x |

Check: the plain code takes exactly the same number of cycles on both cores, so our changes did not slow down anything else.

#### Where the speedup comes from, memory +40 cycles

Speedup = fewer instructions x fewer cycles per instruction. "Before" is the plain version on the stock core, "after" the coprocessor version on the core with dot8. README.md, "Where the speedup comes from", explains both factors.

| Kernel | Shape | Instr. per MAC, before | Instr. per MAC, after | Cycles per instr., before | Cycles per instr., after | Fewer instructions | Fewer cycles per instr. | Speedup |
|---|---|---|---|---|---|---|---|---|
| dot | n=64 | 7.30 | 1.12 | 1.86 | 1.35 | 6.49x | 1.38x | 8.97x |
| dot | n=512 | 7.04 | 0.80 | 1.71 | 1.68 | 8.83x | 1.02x | 8.98x |
| dot | n=4096 | 7.00 | 0.76 | 1.74 | 1.38 | 9.27x | 1.26x | 11.72x |
| gemv | 64x64 | 7.11 | 0.90 | 1.58 | 1.50 | 7.94x | 1.06x | 8.39x |
| gemv | 128x784 | 7.01 | 0.76 | 1.70 | 2.36 | 9.20x | 0.72x | 6.62x |
| gemm | 16x16x16 | 7.50 | 1.37 | 1.71 | 1.68 | 5.48x | 1.02x | 5.60x |
| gemm | 32x32x64 | 7.12 | 0.90 | 1.72 | 1.47 | 7.93x | 1.17x | 9.26x |
| conv3x3 | 10x10x8 f8 | 9.43 | 3.22 | 1.54 | 1.09 | 2.92x | 1.41x | 4.12x |
| conv3x3 | 10x10x16 f16 | 8.20 | 1.98 | 1.56 | 1.20 | 4.15x | 1.29x | 5.36x |
| fir | 256 out 16 taps | 7.44 | 2.39 | 1.73 | 1.43 | 3.12x | 1.21x | 3.77x |
| fir | 256 out 64 taps | 7.11 | 1.35 | 1.71 | 1.19 | 5.28x | 1.44x | 7.58x |
| mlp | layer1 784->128 | 7.03 | 0.78 | 1.66 | 2.53 | 9.00x | 0.66x | 5.90x |
| mlp | layer2 128->10 | 7.17 | 0.93 | 1.58 | 1.27 | 7.74x | 1.25x | 9.64x |
| mlp | 784-128-10 | 7.03 | 0.78 | 1.66 | 2.53 | 8.98x | 0.66x | 5.89x |

### Before and after, memory +80 cycles

| Kernel | Shape | MACs | Before (cycles) | After (cycles) | Speedup |
|---|---|---|---|---|---|
| dot | n=64 | 64 | 910 | 95 | 9.58x |
| dot | n=512 | 512 | 6,153 | 805 | 7.64x |
| dot | n=4096 | 4,096 | 50,565 | 4,631 | 10.92x |
| gemv | 64x64 | 4,096 | 46,268 | 5,863 | 7.89x |
| gemv | 128x784 | 100,352 | 1,262,611 | 247,009 | 5.11x |
| gemm | 16x16x16 | 4,096 | 52,646 | 9,448 | 5.57x |
| gemm | 32x32x64 | 65,536 | 801,560 | 86,665 | 9.25x |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,464 | 130,093 | 4.12x |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,206 | 351,267 | 5.36x |
| fir | 256 out 16 taps | 4,096 | 52,674 | 14,005 | 3.76x |
| fir | 256 out 64 taps | 16,384 | 199,753 | 26,342 | 7.58x |
| mlp | layer1 784->128 | 100,352 | 1,236,461 | 265,566 | 4.66x |
| mlp | layer2 128->10 | 1,280 | 14,590 | 1,505 | 9.69x |
| mlp | 784-128-10 | 101,632 | 1,254,477 | 269,951 | 4.65x |

Check: the plain code takes exactly the same number of cycles on both cores, so our changes did not slow down anything else.

#### Where the speedup comes from, memory +80 cycles

Speedup = fewer instructions x fewer cycles per instruction. "Before" is the plain version on the stock core, "after" the coprocessor version on the core with dot8. README.md, "Where the speedup comes from", explains both factors.

| Kernel | Shape | Instr. per MAC, before | Instr. per MAC, after | Cycles per instr., before | Cycles per instr., after | Fewer instructions | Fewer cycles per instr. | Speedup |
|---|---|---|---|---|---|---|---|---|
| dot | n=64 | 7.30 | 1.12 | 1.95 | 1.32 | 6.49x | 1.48x | 9.58x |
| dot | n=512 | 7.04 | 0.80 | 1.71 | 1.97 | 8.83x | 0.87x | 7.64x |
| dot | n=4096 | 7.00 | 0.76 | 1.76 | 1.50 | 9.27x | 1.18x | 10.92x |
| gemv | 64x64 | 7.11 | 0.90 | 1.59 | 1.60 | 7.94x | 0.99x | 7.89x |
| gemv | 128x784 | 7.01 | 0.76 | 1.80 | 3.23 | 9.20x | 0.56x | 5.11x |
| gemm | 16x16x16 | 7.50 | 1.37 | 1.71 | 1.68 | 5.48x | 1.02x | 5.57x |
| gemm | 32x32x64 | 7.12 | 0.90 | 1.72 | 1.47 | 7.93x | 1.17x | 9.25x |
| conv3x3 | 10x10x8 f8 | 9.43 | 3.22 | 1.54 | 1.09 | 2.92x | 1.41x | 4.12x |
| conv3x3 | 10x10x16 f16 | 8.20 | 1.98 | 1.56 | 1.21 | 4.15x | 1.29x | 5.36x |
| fir | 256 out 16 taps | 7.44 | 2.39 | 1.73 | 1.43 | 3.12x | 1.21x | 3.76x |
| fir | 256 out 64 taps | 7.11 | 1.35 | 1.71 | 1.19 | 5.28x | 1.44x | 7.58x |
| mlp | layer1 784->128 | 7.03 | 0.78 | 1.75 | 3.39 | 9.00x | 0.52x | 4.66x |
| mlp | layer2 128->10 | 7.17 | 0.93 | 1.59 | 1.27 | 7.74x | 1.25x | 9.69x |
| mlp | 784-128-10 | 7.03 | 0.78 | 1.76 | 3.39 | 8.98x | 0.52x | 4.65x |

## Instructions (Spike)

Spike counts instructions, not time. The ratio shows how many fewer instructions the coprocessor version needs; the cycle tables above show what that buys on real hardware.

| Kernel | Shape | MACs | Plain (instructions) | dot8 (instructions) | Ratio |
|---|---|---|---|---|---|
| dot | n=64 | 64 | 467 | 72 | 6.49x |
| dot | n=512 | 512 | 3,603 | 408 | 8.83x |
| dot | n=4096 | 4,096 | 28,691 | 3,096 | 9.27x |
| gemv | 64x64 | 4,096 | 29,142 | 3,672 | 7.94x |
| gemv | 128x784 | 100,352 | 703,382 | 76,440 | 9.20x |
| gemm | 16x16x16 | 4,096 | 30,726 | 5,608 | 5.48x |
| gemm | 32x32x64 | 65,536 | 466,406 | 58,792 | 7.93x |
| conv3x3 | 10x10x8 f8 | 36,864 | 347,569 | 118,867 | 2.92x |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,209,265 | 291,411 | 4.15x |
| fir | 256 out 16 taps | 4,096 | 30,484 | 9,782 | 3.12x |
| fir | 256 out 64 taps | 16,384 | 116,500 | 22,070 | 5.28x |
| mlp | layer1 784->128 | 100,352 | 705,469 | 78,397 | 9.00x |
| mlp | layer2 128->10 | 1,280 | 9,175 | 1,186 | 7.74x |
| mlp | 784-128-10 | 101,632 | 714,643 | 79,581 | 8.98x |

## Raw counts of every run

### Spike

| Kernel | Shape | MACs | Instructions plain | Instructions dot8 | Ratio | Check |
|---|---|---|---|---|---|---|
| dot | n=64 | 64 | 467 | 72 | 6.49x | PASS |
| dot | n=512 | 512 | 3,603 | 408 | 8.83x | PASS |
| dot | n=4096 | 4,096 | 28,691 | 3,096 | 9.27x | PASS |
| gemv | 64x64 | 4,096 | 29,142 | 3,672 | 7.94x | PASS |
| gemv | 128x784 | 100,352 | 703,382 | 76,440 | 9.20x | PASS |
| gemm | 16x16x16 | 4,096 | 30,726 | 5,608 | 5.48x | PASS |
| gemm | 32x32x64 | 65,536 | 466,406 | 58,792 | 7.93x | PASS |
| conv3x3 | 10x10x8 f8 | 36,864 | 347,569 | 118,867 | 2.92x | PASS |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,209,265 | 291,411 | 4.15x | PASS |
| fir | 256 out 16 taps | 4,096 | 30,484 | 9,782 | 3.12x | PASS |
| fir | 256 out 64 taps | 16,384 | 116,500 | 22,070 | 5.28x | PASS |
| mlp | layer1 784->128 | 100,352 | 705,469 | 78,397 | 9.00x | PASS |
| mlp | layer2 128->10 | 1,280 | 9,175 | 1,186 | 7.74x | PASS |
| mlp | 784-128-10 | 101,632 | 714,643 | 79,581 | 8.98x | PASS |

CSV: `spike.csv`

### Before: stock Rocket

| Kernel | Shape | MACs | Cycles | Instructions |
|---|---|---|---|---|
| dot | n=64 | 64 | 833 | 467 |
| dot | n=512 | 512 | 6,156 | 3,603 |
| dot | n=4096 | 4,096 | 49,537 | 28,691 |
| gemv | 64x64 | 4,096 | 46,108 | 29,142 |
| gemv | 128x784 | 100,352 | 1,129,091 | 703,382 |
| gemm | 16x16x16 | 4,096 | 52,643 | 30,726 |
| gemm | 32x32x64 | 65,536 | 801,320 | 466,406 |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,470 | 347,569 |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,046 | 1,209,265 |
| fir | 256 out 16 taps | 4,096 | 52,594 | 30,484 |
| fir | 256 out 64 taps | 16,384 | 199,753 | 116,500 |
| mlp | layer1 784->128 | 100,352 | 1,101,741 | 705,469 |
| mlp | layer2 128->10 | 1,280 | 14,430 | 9,175 |
| mlp | 784-128-10 | 101,632 | 1,116,718 | 714,643 |

CSV: `rocket-baseline.csv`

### After: Rocket with dot8

| Kernel | Shape | MACs | Cycles plain | Cycles dot8 | Speedup | Instructions plain | Instructions dot8 | Check |
|---|---|---|---|---|---|---|---|---|
| dot | n=64 | 64 | 833 | 108 | 7.71x | 467 | 72 | PASS |
| dot | n=512 | 512 | 6,156 | 568 | 10.84x | 3,603 | 408 | PASS |
| dot | n=4096 | 4,096 | 49,537 | 3,911 | 12.67x | 28,691 | 3,096 | PASS |
| gemv | 64x64 | 4,096 | 46,108 | 5,143 | 8.97x | 29,142 | 3,672 | PASS |
| gemv | 128x784 | 100,352 | 1,129,091 | 114,049 | 9.90x | 703,382 | 76,440 | PASS |
| gemm | 16x16x16 | 4,096 | 52,643 | 9,368 | 5.62x | 30,726 | 5,608 | PASS |
| gemm | 32x32x64 | 65,536 | 801,320 | 86,505 | 9.26x | 466,406 | 58,792 | PASS |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,470 | 130,013 | 4.12x | 347,569 | 118,867 | PASS |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,046 | 350,961 | 5.36x | 1,209,265 | 291,411 | PASS |
| fir | 256 out 16 taps | 4,096 | 52,594 | 13,925 | 3.78x | 30,484 | 9,782 | PASS |
| fir | 256 out 64 taps | 16,384 | 199,753 | 26,342 | 7.58x | 116,500 | 22,070 | PASS |
| mlp | layer1 784->128 | 100,352 | 1,101,741 | 130,749 | 8.43x | 705,469 | 78,397 | PASS |
| mlp | layer2 128->10 | 1,280 | 14,430 | 1,505 | 9.59x | 9,175 | 1,186 | PASS |
| mlp | 784-128-10 | 101,632 | 1,116,718 | 132,868 | 8.40x | 714,643 | 79,581 | PASS |

CSV: `rocket.csv`

### Before: stock Rocket, memory +20

| Kernel | Shape | MACs | Cycles | Instructions |
|---|---|---|---|---|
| dot | n=64 | 64 | 850 | 467 |
| dot | n=512 | 512 | 6,153 | 3,603 |
| dot | n=4096 | 4,096 | 49,785 | 28,691 |
| gemv | 64x64 | 4,096 | 46,148 | 29,142 |
| gemv | 128x784 | 100,352 | 1,162,471 | 703,382 |
| gemm | 16x16x16 | 4,096 | 52,643 | 30,726 |
| gemm | 32x32x64 | 65,536 | 801,380 | 466,406 |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,470 | 347,569 |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,086 | 1,209,265 |
| fir | 256 out 16 taps | 4,096 | 52,614 | 30,484 |
| fir | 256 out 64 taps | 16,384 | 199,753 | 116,500 |
| mlp | layer1 784->128 | 100,352 | 1,135,421 | 705,469 |
| mlp | layer2 128->10 | 1,280 | 14,470 | 9,175 |
| mlp | 784-128-10 | 101,632 | 1,151,163 | 714,643 |

CSV: `rocket-baseline-latency20.csv`

### After: Rocket with dot8, memory +20

| Kernel | Shape | MACs | Cycles plain | Cycles dot8 | Speedup | Instructions plain | Instructions dot8 | Check |
|---|---|---|---|---|---|---|---|---|
| dot | n=64 | 64 | 850 | 102 | 8.33x | 467 | 72 | PASS |
| dot | n=512 | 512 | 6,153 | 625 | 9.84x | 3,603 | 408 | PASS |
| dot | n=4096 | 4,096 | 49,785 | 4,091 | 12.17x | 28,691 | 3,096 | PASS |
| gemv | 64x64 | 4,096 | 46,148 | 5,323 | 8.67x | 29,142 | 3,672 | PASS |
| gemv | 128x784 | 100,352 | 1,162,471 | 147,289 | 7.89x | 703,382 | 76,440 | PASS |
| gemm | 16x16x16 | 4,096 | 52,643 | 9,388 | 5.61x | 30,726 | 5,608 | PASS |
| gemm | 32x32x64 | 65,536 | 801,380 | 86,545 | 9.26x | 466,406 | 58,792 | PASS |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,470 | 130,033 | 4.12x | 347,569 | 118,867 | PASS |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,086 | 351,027 | 5.36x | 1,209,265 | 291,411 | PASS |
| fir | 256 out 16 taps | 4,096 | 52,614 | 13,945 | 3.77x | 30,484 | 9,782 | PASS |
| fir | 256 out 64 taps | 16,384 | 199,753 | 26,342 | 7.58x | 116,500 | 22,070 | PASS |
| mlp | layer1 784->128 | 100,352 | 1,135,421 | 164,466 | 6.90x | 705,469 | 78,397 | PASS |
| mlp | layer2 128->10 | 1,280 | 14,470 | 1,505 | 9.61x | 9,175 | 1,186 | PASS |
| mlp | 784-128-10 | 101,632 | 1,151,163 | 167,113 | 6.89x | 714,643 | 79,581 | PASS |

CSV: `rocket-latency20.csv`

### Before: stock Rocket, memory +40

| Kernel | Shape | MACs | Cycles | Instructions |
|---|---|---|---|---|
| dot | n=64 | 64 | 870 | 467 |
| dot | n=512 | 512 | 6,153 | 3,603 |
| dot | n=4096 | 4,096 | 50,045 | 28,691 |
| gemv | 64x64 | 4,096 | 46,188 | 29,142 |
| gemv | 128x784 | 100,352 | 1,195,851 | 703,382 |
| gemm | 16x16x16 | 4,096 | 52,646 | 30,726 |
| gemm | 32x32x64 | 65,536 | 801,440 | 466,406 |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,464 | 347,569 |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,126 | 1,209,265 |
| fir | 256 out 16 taps | 4,096 | 52,634 | 30,484 |
| fir | 256 out 64 taps | 16,384 | 199,753 | 116,500 |
| mlp | layer1 784->128 | 100,352 | 1,169,101 | 705,469 |
| mlp | layer2 128->10 | 1,280 | 14,510 | 9,175 |
| mlp | 784-128-10 | 101,632 | 1,185,603 | 714,643 |

CSV: `rocket-baseline-latency40.csv`

### After: Rocket with dot8, memory +40

| Kernel | Shape | MACs | Cycles plain | Cycles dot8 | Speedup | Instructions plain | Instructions dot8 | Check |
|---|---|---|---|---|---|---|---|---|
| dot | n=64 | 64 | 870 | 97 | 8.97x | 467 | 72 | PASS |
| dot | n=512 | 512 | 6,153 | 685 | 8.98x | 3,603 | 408 | PASS |
| dot | n=4096 | 4,096 | 50,045 | 4,271 | 11.72x | 28,691 | 3,096 | PASS |
| gemv | 64x64 | 4,096 | 46,188 | 5,503 | 8.39x | 29,142 | 3,672 | PASS |
| gemv | 128x784 | 100,352 | 1,195,851 | 180,529 | 6.62x | 703,382 | 76,440 | PASS |
| gemm | 16x16x16 | 4,096 | 52,646 | 9,408 | 5.60x | 30,726 | 5,608 | PASS |
| gemm | 32x32x64 | 65,536 | 801,440 | 86,585 | 9.26x | 466,406 | 58,792 | PASS |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,464 | 130,053 | 4.12x | 347,569 | 118,867 | PASS |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,126 | 351,106 | 5.36x | 1,209,265 | 291,411 | PASS |
| fir | 256 out 16 taps | 4,096 | 52,634 | 13,965 | 3.77x | 30,484 | 9,782 | PASS |
| fir | 256 out 64 taps | 16,384 | 199,753 | 26,342 | 7.58x | 116,500 | 22,070 | PASS |
| mlp | layer1 784->128 | 100,352 | 1,169,101 | 198,166 | 5.90x | 705,469 | 78,397 | PASS |
| mlp | layer2 128->10 | 1,280 | 14,510 | 1,505 | 9.64x | 9,175 | 1,186 | PASS |
| mlp | 784-128-10 | 101,632 | 1,185,603 | 201,404 | 5.89x | 714,643 | 79,581 | PASS |

CSV: `rocket-latency40.csv`

### Before: stock Rocket, memory +80

| Kernel | Shape | MACs | Cycles | Instructions |
|---|---|---|---|---|
| dot | n=64 | 64 | 910 | 467 |
| dot | n=512 | 512 | 6,153 | 3,603 |
| dot | n=4096 | 4,096 | 50,565 | 28,691 |
| gemv | 64x64 | 4,096 | 46,268 | 29,142 |
| gemv | 128x784 | 100,352 | 1,262,611 | 703,382 |
| gemm | 16x16x16 | 4,096 | 52,646 | 30,726 |
| gemm | 32x32x64 | 65,536 | 801,560 | 466,406 |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,464 | 347,569 |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,206 | 1,209,265 |
| fir | 256 out 16 taps | 4,096 | 52,674 | 30,484 |
| fir | 256 out 64 taps | 16,384 | 199,753 | 116,500 |
| mlp | layer1 784->128 | 100,352 | 1,236,461 | 705,469 |
| mlp | layer2 128->10 | 1,280 | 14,590 | 9,175 |
| mlp | 784-128-10 | 101,632 | 1,254,477 | 714,643 |

CSV: `rocket-baseline-latency80.csv`

### After: Rocket with dot8, memory +80

| Kernel | Shape | MACs | Cycles plain | Cycles dot8 | Speedup | Instructions plain | Instructions dot8 | Check |
|---|---|---|---|---|---|---|---|---|
| dot | n=64 | 64 | 910 | 95 | 9.58x | 467 | 72 | PASS |
| dot | n=512 | 512 | 6,153 | 805 | 7.64x | 3,603 | 408 | PASS |
| dot | n=4096 | 4,096 | 50,565 | 4,631 | 10.92x | 28,691 | 3,096 | PASS |
| gemv | 64x64 | 4,096 | 46,268 | 5,863 | 7.89x | 29,142 | 3,672 | PASS |
| gemv | 128x784 | 100,352 | 1,262,611 | 247,009 | 5.11x | 703,382 | 76,440 | PASS |
| gemm | 16x16x16 | 4,096 | 52,646 | 9,448 | 5.57x | 30,726 | 5,608 | PASS |
| gemm | 32x32x64 | 65,536 | 801,560 | 86,665 | 9.25x | 466,406 | 58,792 | PASS |
| conv3x3 | 10x10x8 f8 | 36,864 | 535,464 | 130,093 | 4.12x | 347,569 | 118,867 | PASS |
| conv3x3 | 10x10x16 f16 | 147,456 | 1,881,206 | 351,267 | 5.36x | 1,209,265 | 291,411 | PASS |
| fir | 256 out 16 taps | 4,096 | 52,674 | 14,005 | 3.76x | 30,484 | 9,782 | PASS |
| fir | 256 out 64 taps | 16,384 | 199,753 | 26,342 | 7.58x | 116,500 | 22,070 | PASS |
| mlp | layer1 784->128 | 100,352 | 1,236,461 | 265,566 | 4.66x | 705,469 | 78,397 | PASS |
| mlp | layer2 128->10 | 1,280 | 14,590 | 1,505 | 9.69x | 9,175 | 1,186 | PASS |
| mlp | 784-128-10 | 101,632 | 1,254,477 | 269,951 | 4.65x | 714,643 | 79,581 | PASS |

CSV: `rocket-latency80.csv`
