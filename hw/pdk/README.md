# hw/pdk: cell libraries and process kits

No library or kit ships with this repository. There are three ways to
work, in order of how much they tell you.

## 1. No library: behavior only

```sh
make                # every test and benchmark: cycle counts on the simulated Rocket
make -C hw gates    # the coprocessor block in generic gates (Yosys)
```

This is where the speedups come from, and it needs nothing but the open
tools `install.sh` installs. It says nothing about area, clock period or
power. Do not draw physical conclusions from it.

## 2. An open cell library: Yosys

`make synth` maps the block to the cells of any Liberty (`.lib`) file and
reports the cell count and area in that library:

```sh
make synth LIB=/path/to/sky130_fd_sc_hd__tt_025C_1v80.lib
```

Output: `hw/synth/results_<library name>/dot8_block.syn.v` (netlist) and
`dot8_block.area.rpt`.

Two open libraries this was run with (Yosys 0.33):

| Library | Where to get it | Cells | Area |
|---|---|---|---|
| SkyWater 130 nm, `sky130_fd_sc_hd`, typical | [open_pdks](https://github.com/RTimothyEdwards/open_pdks) (installed by [ciel](https://github.com/fossi-foundation/ciel)), or `flow/platforms/sky130hd/lib/` in [OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts) | 3,263 | 26,728 µm² |
| FreePDK45, Nangate Open Cell Library, typical | `flow/platforms/nangate45/lib/` in OpenROAD-flow-scripts | 4,188 | 5,106 µm² |

This step gives area only. It sets no clock constraint and reports no
timing; for that, take the netlist through OpenSTA or OpenROAD with the
same library.

## 3. A kit under NDA: Design Compiler

If you have Synopsys Design Compiler and a foundry kit, describe the kit in
one file and synthesize with area, power and timing reports:

```sh
cp hw/pdk/template.tcl hw/pdk/mykit.tcl
#   fill in mykit.tcl: library folders, .db names, clock and design rules
make synth-dc PDK=mykit PDK_ROOT=/path/to/kit
```

Output: `hw/synth/results_mykit/dot8_block.syn.{v,sdc,sdf,rpt}`.

If the tool needs a license server it does not already know:
`make synth-dc PDK=mykit SNPSLMD_LICENSE_FILE=port@host`. If your computer
needs its own setup before `dc_shell` runs (`module load` lines, for
example), put it in `hw/pdk/site.bash`; `make synth-dc` sources it.

Keep kit data out of git. This repository's `.gitignore` already leaves out
every file in `hw/pdk/` except this README and `template.tcl`, and all
synthesis output (`hw/synth/results_*`), because a netlist or report made
with a foundry kit holds that kit's cell names and library data.

## The 16 nm numbers in the README

The area and timing of the 16 nm FinFET implementation come from Design
Compiler and Cadence Innovus with a foundry kit. The kit, the netlists, the
layout and the place-and-route scripts are not in this repository and
cannot be.
