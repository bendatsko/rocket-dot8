# hw/pdk: process kits for synthesis and layout

`make synth` and `make apr` (or `make layout`, both) turn the coprocessor
into gates and then into a chip layout. They need three things:

1. **The tools, with licenses:** Synopsys Design Compiler (`dc_shell`) for
   synthesis and Cadence Innovus (`innovus`) for place and route. On a
   computer without them, `make synth` and `make apr` say so and stop; the
   rest of the project (tests, benchmarks, results) does not need them.
2. **A process kit (PDK):** standard-cell libraries, LEF files and the rest,
   described by one file in this folder.
3. **The APR driver** in `hw/apr/generic_flow` (see the README there).

## Where it is set up to run

The University of Michigan EECS servers, with TSMC 16 nm (`tsmc16.tcl`, the
default). There, from the repo's top folder:

```sh
make layout
```

It loads the tools itself with `hw/load_modules.bash` when they are not on
the PATH yet; on those servers they already find the university's license
servers.

## Somewhere else

**Licenses.** If your tools do not already find their license servers, give
them on the make line (port@host, or a license file):

```sh
make layout SNPSLMD_LICENSE_FILE=port@host CDS_LIC_FILE=port@host
```

`LM_LICENSE_FILE` works too. Without a license, the tools stop at start-up;
`make` then says that it was a license problem.

**The same TSMC 16 nm kit, installed elsewhere:**

```sh
make layout PDK_ROOT=/path/to/CRN16FFCLL/2025.02
```

**Another kit** (an open-source one, another foundry's):

```sh
cp hw/pdk/template.tcl hw/pdk/mykit.tcl
#   fill in mykit.tcl: library paths, cell names, layers
make layout PDK=mykit PDK_ROOT=/path/to/kit
```

`template.tcl` explains every setting; `tsmc16.tcl` is a filled-in example.
Outputs go to `hw/synth/results_<PDK>/` and `hw/apr/results_<PDK>/`, so
results from different kits never mix.

## What the files are read by

| File | Reads it |
|---|---|
| `<PDK>.tcl` | `hw/synth/pdk.syn.tcl` (for Design Compiler) and `hw/apr/dot8.apr.tcl` (for Innovus) |

Synthesis and layout output is committed to git, so the team can open the
GDS in KLayout. It holds the foundry kit's library data, which is usually
under a non-disclosure agreement, so keep the repository private.
