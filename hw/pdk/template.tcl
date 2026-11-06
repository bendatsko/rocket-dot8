# hw/pdk/template.tcl - settings for a process kit (PDK) of your own.
#
# To lay the coprocessor out in another kit (an open-source one, another
# foundry's, or TSMC 16 nm installed somewhere else, for which tsmc16.tcl with
# PDK_ROOT=... is enough):
#
#   1. cp hw/pdk/template.tcl hw/pdk/<name>.tcl
#   2. fill in every setting below from your kit
#   3. make layout PDK=<name> PDK_ROOT=/path/to/your/kit
#
# The tools still have to be Synopsys Design Compiler and Cadence Innovus,
# with licenses (see hw/pdk/README.md). hw/pdk/tsmc16.tcl is a filled-in
# example. Every setting is a Tcl variable; lists are Tcl lists.

set PDK_DESCRIPTION "my kit, typical corner"

# The kit's top folder. PDK_ROOT=... on the make line overrides it.
set PDK_ROOT /path/to/kit
if {[info exists ::env(PDK_ROOT)] && $::env(PDK_ROOT) ne ""} {
    set PDK_ROOT $::env(PDK_ROOT)
}

# ---------------------------------------------------------------------------
# Clock and design rules (both tools)
# ---------------------------------------------------------------------------
set CLK_PERIOD      2.0     ;# ns
set CLK_UNCERTAINTY 0.25    ;# ns
set CLK_TRANSITION  0.1     ;# ns
set MAX_FANOUT      32
set MAX_TRANSITION  0.3     ;# ns
set MAX_CAPACITANCE 0.3     ;# pF
set OUTPUT_LOAD     0.1     ;# pF on every output

# ---------------------------------------------------------------------------
# Synthesis (Design Compiler)
# ---------------------------------------------------------------------------
# folders that hold the .db timing libraries, and the libraries to map to
set SYN_SEARCH_PATH [list $PDK_ROOT/path/to/db/folder]
set SYN_TARGET_LIBS [list my_cells_typical.db]

# ---------------------------------------------------------------------------
# Place and route (Innovus, with the APR driver in hw/apr/generic_flow)
# ---------------------------------------------------------------------------
set APR_PROCESS_NM 45                          ;# for setDesignMode -process
set APR_TECH_LEF   $PDK_ROOT/path/to/tech.lef  ;# layers and vias
set APR_CELL_LEFS  [list $PDK_ROOT/path/to/cells.lef]
set APR_TIMING_LIBS [list $PDK_ROOT/path/to/cells_typical.lib]   ;# same corner as SYN_TARGET_LIBS
set APR_TEMPERATURE 25
set APR_RC_TECH    $PDK_ROOT/path/to/qrcTechFile   ;# RC extraction tech file
set APR_CELL_GDS   [list $PDK_ROOT/path/to/cells.gds]   ;# merged into the final GDS
set APR_GDS_MAP    $PDK_ROOT/path/to/innovus_gdsout.map

# routing layers (numbers), and the layer the pins go on (number and name)
set APR_MIN_LAYER 2
set APR_MAX_LAYER 6
set APR_PIN_LAYER 3
set APR_PIN_LAYER_NAME metal3
# clock tree preferred layers (bottom top): top, trunk, leaf
set APR_CTS_LAYERS {{4 6} {3 4} {2 3}}
# LEF abstract of the finished block: top layer, layers of its power pins
set APR_LEF_TOP_LAYER 6
set APR_LEF_PG_LAYERS {5 6}

# power: the names of the cells' power and ground pins (all are tied to the
# block's VDD and VSS), then rings around the core, stripes across it, and
# the rails along the cell rows
set APR_POWER_PINS  {VDD}
set APR_GROUND_PINS {VSS}
#   rings:   {top/bottom layer, left/right layer, width um, spacing um}
set APR_RINGS {{metal5 metal6 2 1}}
#   stripes: {lowest via layer, direction, layer, width um, spacing um, pitch um}
set APR_STRIPES {{metal1 vertical metal6 2 2 15}}
#   rails:   {rail layers, top via layer}
set APR_RAILS {{metal1 metal2} metal6}
#   stripes are centred in the core, never on its edge (see dot8.apr.tcl)

# floorplan: the core's width and height are rounded up to a whole number of
# APR_FP_GRID um; the margin around the core, where the rings go, is
# APR_FP_MARGIN um on every side and must hold all the rings. For a die of
# exactly the size asked (exactly square by default), make APR_FP_GRID a
# whole number of both your placement site width and your cell row height,
# and APR_FP_MARGIN a whole number of the site width and of the grid Innovus
# snaps the die edges to (see tsmc16.tcl).
set APR_FP_GRID   1.0
set APR_FP_MARGIN 6.0

# physical cells (leave a list empty if the kit has none)
set APR_ANTENNA_CELLS [list]
set APR_TIE_CELLS     [list TIEHI TIELO]
set APR_DECAP_CELLS   [list]
set APR_FILL_CELLS    [list FILL1 FILL2 FILL4 FILL8]
set APR_TAP_CELLS     [list]
set APR_WELLTAP_INTERVAL 25
# Boundary (end-cap) cells, as the APR driver's
# PDKDefaultPhysicalCells_BoundaryCellSpec takes them (see tsmc16.tcl).
# Leave empty if the kit has none; the flow then leaves them out. (The APR
# driver has only been run with TSMC 16 nm, which has them.)
set APR_BOUNDARY_CELLS [list]
set APR_CLK_BUF_CELLS [list CLKBUF1 CLKBUF2]
set APR_CLK_INV_CELLS [list CLKINV1 CLKINV2]
