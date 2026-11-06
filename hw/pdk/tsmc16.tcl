# hw/pdk/tsmc16.tcl - TSMC 16 nm (CRN16FFC LL), as installed on the
# University of Michigan EECS servers. This is the kit the flow is built and
# set up for: "make synth" and "make apr" use it unless you pick another PDK.
#
# Every path comes from Ben's Cerberus supervisor flow (synth/pdk.syn.tcl and
# apr/block.apr.tcl), which has taped out with this kit.
#
# Same kit installed somewhere else? Point the flow at it:
#     make layout PDK_ROOT=/path/to/CRN16FFCLL/2025.02
#
# Read by hw/synth/dot8.syn.tcl (Design Compiler) and hw/apr/dot8.apr.tcl
# (Innovus). hw/pdk/template.tcl explains every setting.

set PDK_DESCRIPTION "TSMC 16 nm CRN16FFC LL, typical corner (0.8 V, 25 C)"

set PDK_ROOT /afs/eecs.umich.edu/kits/TSMC/CRN16FFCLL/2025.02
if {[info exists ::env(PDK_ROOT)] && $::env(PDK_ROOT) ne ""} {
    set PDK_ROOT $::env(PDK_ROOT)
}

# The three threshold-voltage families of the standard cells
set CELLS_SVT  $PDK_ROOT/stdcells/tcbn16ffcllbwp16p90_100b/TSMCHOME/digital
set CELLS_LVT  $PDK_ROOT/stdcells/tcbn16ffcllbwp16p90lvt_100b/TSMCHOME/digital
set CELLS_ULVT $PDK_ROOT/stdcells/tcbn16ffcllbwp16p90ulvt_100b/TSMCHOME/digital
set TIMING_SVT  $CELLS_SVT/Front_End/timing_power_noise/CCS/tcbn16ffcllbwp16p90_100a
set TIMING_LVT  $CELLS_LVT/Front_End/timing_power_noise/CCS/tcbn16ffcllbwp16p90lvt_100a
set TIMING_ULVT $CELLS_ULVT/Front_End/timing_power_noise/CCS/tcbn16ffcllbwp16p90ulvt_100a

# ---------------------------------------------------------------------------
# Clock and design rules (both tools)
# ---------------------------------------------------------------------------
set CLK_PERIOD      1.0     ;# ns (1 GHz)
set CLK_UNCERTAINTY 0.25    ;# ns
set CLK_TRANSITION  0.07    ;# ns
set MAX_FANOUT      32
set MAX_TRANSITION  0.15    ;# ns
set MAX_CAPACITANCE 0.3     ;# pF
set OUTPUT_LOAD     0.2     ;# pF on every output

# ---------------------------------------------------------------------------
# Synthesis (Design Compiler)
# ---------------------------------------------------------------------------
set SYN_SEARCH_PATH [list $TIMING_SVT $TIMING_LVT $TIMING_ULVT]
set SYN_TARGET_LIBS [list \
    tcbn16ffcllbwp16p90tt0p8v25c_ccs.db \
    tcbn16ffcllbwp16p90lvttt0p8v25c_ccs.db \
    tcbn16ffcllbwp16p90ulvttt0p8v25c_ccs.db]

# ---------------------------------------------------------------------------
# Place and route (Innovus)
# ---------------------------------------------------------------------------
set APR_PROCESS_NM 16
set APR_TECH_LEF $PDK_ROOT/PDK/APR_Tech/Cadence/PRTF_Innovus_16nm_001_Cad_V17_1a/PR_tech/Cadence/LefHeader/Standard/VHV/PRTF_Innovus_N16_10M_2Xa1Xd4Xe2Z_RDL_9T_PODE.17_1a.tlef
set APR_CELL_LEFS [list \
    $CELLS_SVT/Back_End/lef/tcbn16ffcllbwp16p90_100a/lef/tcbn16ffcllbwp16p90.lef \
    $CELLS_LVT/Back_End/lef/tcbn16ffcllbwp16p90lvt_100a/lef/tcbn16ffcllbwp16p90lvt.lef \
    $CELLS_ULVT/Back_End/lef/tcbn16ffcllbwp16p90ulvt_100a/lef/tcbn16ffcllbwp16p90ulvt.lef]
set APR_TIMING_LIBS [list \
    $TIMING_SVT/tcbn16ffcllbwp16p90tt0p8v25c_ccs.lib \
    $TIMING_LVT/tcbn16ffcllbwp16p90lvttt0p8v25c_ccs.lib \
    $TIMING_ULVT/tcbn16ffcllbwp16p90ulvttt0p8v25c_ccs.lib]
set APR_TEMPERATURE 25
set APR_RC_TECH $PDK_ROOT/PDK/RC_Extraction/Mentor_Graphics/TN16CLBL105V1_1_0P1B/typical/Tech/typical/qrcTechFile
set APR_CELL_GDS [list \
    $CELLS_SVT/Back_End/gds/tcbn16ffcllbwp16p90_100a/tcbn16ffcllbwp16p90.gds \
    $CELLS_LVT/Back_End/gds/tcbn16ffcllbwp16p90lvt_100a/tcbn16ffcllbwp16p90lvt.gds \
    $CELLS_ULVT/Back_End/gds/tcbn16ffcllbwp16p90ulvt_100a/tcbn16ffcllbwp16p90ulvt.gds]
set APR_GDS_MAP $PDK_ROOT/PDK/APR_Tech/Cadence/PRTF_Innovus_16nm_001_Cad_V17_1a/PR_tech/Cadence/GdsOutMap/Innovus_N16_gdsout_2Xa1Xd_h_4Xe_vhvh_2Z.17_1a.map

# routing layers (numbers), the layer the pins go on
set APR_MIN_LAYER 2
set APR_MAX_LAYER 9
set APR_PIN_LAYER 3
set APR_PIN_LAYER_NAME M3
# clock tree preferred layers: top, trunk, leaf (bottom top)
set APR_CTS_LAYERS {{6 8} {4 5} {2 3}}
# LEF abstract: top layer, and the layers its power pins are on
set APR_LEF_TOP_LAYER 9
set APR_LEF_PG_LAYERS {3 7 8 9}

# power: the cells' power pins, the rings, stripes and rails
set APR_POWER_PINS  {VDD VPP}
set APR_GROUND_PINS {VSS VBB}
#   rings:   {top/bottom layer, left/right layer, width um, spacing um}
set APR_RINGS {{M8 M7 2 1} {M8 M9 2 1} {M10 M9 2 1}}
#   stripes: {lowest via layer, direction, layer, width um, spacing um, pitch um}
set APR_STRIPES {{M1 vertical M7 2 2 15} {M7 vertical M9 2 2 15} {M7 horizontal M10 2 2 15}}
#   rails:   {rail layers, top via layer}
set APR_RAILS {{M1 M2} M8}

# floorplan: the core's width and height are rounded up to a whole number of
# APR_FP_GRID um, and the margin around the core (where the rings go) is
# APR_FP_MARGIN um on every side. 2.88 um is a whole number of placement
# sites (32 x 0.09 um) and of cell rows (5 x 0.576 um), and both numbers sit
# on the 0.09 um (x) and 0.048 um (y) grids Innovus snapped the die edges to
# in the first run, so the die comes out exactly the size asked: exactly
# square unless BLOCK_ASPECT says otherwise. The rings above need 6 um.
set APR_FP_GRID   2.88
set APR_FP_MARGIN 6.48

# physical cells
set APR_ANTENNA_CELLS [list ANTENNABWP16P90]
set APR_TIE_CELLS     [list TIEHBWP16P90 TIELBWP16P90]
set APR_DECAP_CELLS [list \
    DCAP4BWP16P90 DCAP8BWP16P90 DCAP16BWP16P90 DCAP32BWP16P90 DCAP64BWP16P90 \
    DCAP4BWP16P90LVT DCAP8BWP16P90LVT DCAP16BWP16P90LVT DCAP32BWP16P90LVT DCAP64BWP16P90LVT \
    DCAP4BWP16P90ULVT DCAP8BWP16P90ULVT DCAP16BWP16P90ULVT DCAP32BWP16P90ULVT DCAP64BWP16P90ULVT]
set APR_FILL_CELLS [list \
    FILL1BWP16P90 FILL2BWP16P90 FILL3BWP16P90 FILL4BWP16P90 FILL8BWP16P90 FILL16BWP16P90 FILL32BWP16P90 FILL64BWP16P90 \
    FILL1BWP16P90LVT FILL2BWP16P90LVT FILL3BWP16P90LVT FILL4BWP16P90LVT FILL8BWP16P90LVT FILL16BWP16P90LVT FILL32BWP16P90LVT FILL64BWP16P90LVT \
    FILL1BWP16P90ULVT FILL2BWP16P90ULVT FILL3BWP16P90ULVT FILL4BWP16P90ULVT FILL8BWP16P90ULVT FILL16BWP16P90ULVT FILL32BWP16P90ULVT FILL64BWP16P90ULVT]
set APR_TAP_CELLS [list TAPCELLBWP16P90]
set APR_WELLTAP_INTERVAL 25
# boundary (end-cap) cells, in the order the APR driver's
# PDKDefaultPhysicalCells_BoundaryCellSpec takes them
set APR_BOUNDARY_CELLS [list \
    BOUNDARY_LEFTBWP16P90 BOUNDARY_RIGHTBWP16P90 \
    [list BOUNDARY_PROW1BWP16P90 BOUNDARY_PROW2BWP16P90 BOUNDARY_PROW3BWP16P90 BOUNDARY_PROW4BWP16P90] \
    [list BOUNDARY_NROW1BWP16P90 BOUNDARY_NROW2BWP16P90 BOUNDARY_NROW3BWP16P90 BOUNDARY_NROW4BWP16P90] \
    FILL4BWP16P90 FILL4BWP16P90 FILL4BWP16P90 FILL4BWP16P90 \
    BOUNDARY_PCORNERBWP16P90 BOUNDARY_NCORNERBWP16P90 true \
    BOUNDARY_NTAPBWP16P90 BOUNDARY_PTAPBWP16P90 25]
set APR_CLK_BUF_CELLS [list CKBD1BWP16P90 CKBD20BWP16P90 CKBD10BWP16P90 CKBD12BWP16P90 CKBD14BWP16P90 CKBD16BWP16P90 CKBD18BWP16P90 CKBD24BWP16P90 CKBD2BWP16P90 CKBD3BWP16P90 CKBD4BWP16P90 CKBD5BWP16P90 CKBD6BWP16P90 CKBD8BWP16P90]
set APR_CLK_INV_CELLS [list CKND10BWP16P90 CKND12BWP16P90 CKND14BWP16P90 CKND16BWP16P90 CKND18BWP16P90 CKND1BWP16P90 CKND20BWP16P90 CKND24BWP16P90 CKND2BWP16P90 CKND3BWP16P90 CKND4BWP16P90 CKND5BWP16P90 CKND6BWP16P90 CKND8BWP16P90]
