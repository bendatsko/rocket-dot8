# ============================================================================
# hw/apr/dot8.apr.tcl - Innovus place and route of the coprocessor block
#
# Adapted from Ben's Cerberus supervisor flow (apr/block.apr.tcl): the same
# APR driver (Ali's generic_flow) and the same steps, using that script's
# ordinary square-block path. Everything specific to the supervisor (its
# locked pin file, feedthroughs, power ladder and extra checks) is left out.
# The process kit (files, cells, layers, power scheme) comes from
# hw/pdk/<PDK>.tcl; the default, tsmc16.tcl, holds the supervisor flow's
# TSMC 16 nm settings.
#
# Run it with "make apr" (top folder or hw/), after "make synth". The
# Makefile sets:
#   BLOCK_TOP     module name, the same as for synthesis (dot8_block)
#   BUILD_PDK     which kit: hw/pdk/<BUILD_PDK>.tcl
#   PDK_ROOT      optional: where that kit is on this computer
#   BLOCK_ASPECT  optional die width:height (default 1, square)
#
# Inputs:  hw/synth/results_<pdk>/<top>.syn.v and <top>.syn.sdc
# Outputs: hw/apr/results_<pdk>/<top>/
#   <top>.gds                 layout (standard-cell GDS merged in)
#   <top>.apr.v               netlist after place and route
#   <top>.apr.physical.v      flat netlist with power, for LVS
#   <top>.apr.sdf             delays, for gate-level simulation
#   <top>.layout.gif          picture of the finished block (needs a display,
#                             for example a VNC session)
#   reports/                  timing, area (gate count), DRC, connectivity
#   APR_CHECKS_PASSED         written only when routing, geometry and
#                             connectivity checks are clean
# ============================================================================
set CURRENT_PATH [file normalize [pwd]]
set SCRIPTS_PATH [file dirname [file normalize [info script]]]
source [file join $SCRIPTS_PATH generic_flow utils.tcl]
source [file join $SCRIPTS_PATH generic_flow validate_import_netlist.tcl]
source [file join $SCRIPTS_PATH generic_flow classes.tcl]
source [file join $SCRIPTS_PATH generic_flow APRDriver.tcl]

setMultiCpuUsage -acquireLicense 8 -localCpu 8

set BUILD_PDK [require_environment_variable BUILD_PDK]
if {![info exists ::env(BLOCK_TOP)] || $::env(BLOCK_TOP) eq ""} {
    error "dot8.apr.tcl: environment variable BLOCK_TOP must be set"
}
set BLOCK_TOP $::env(BLOCK_TOP)

# Die width:height. 1.0 = square.
set BLOCK_ASPECT 1.0
if {[info exists ::env(BLOCK_ASPECT)] && [string is double -strict $::env(BLOCK_ASPECT)] \
    && $::env(BLOCK_ASPECT) > 0} {
    set BLOCK_ASPECT $::env(BLOCK_ASPECT)
}

set HW_DIR          [file dirname $SCRIPTS_PATH]
set SYNTH_RESULTS   [validate_directory_exists $HW_DIR/synth/results_${BUILD_PDK}]
set SRC_NETLIST     [validate_regular_file $SYNTH_RESULTS/${BLOCK_TOP}.syn.v]
set SRC_SDC         [validate_regular_file $SYNTH_RESULTS/${BLOCK_TOP}.syn.sdc]
set RESULTS_PATH    [file join $SCRIPTS_PATH results_${BUILD_PDK} $BLOCK_TOP]
file mkdir $RESULTS_PATH
file delete -force [file join $RESULTS_PATH APR_CHECKS_PASSED]

# Read the netlist and SDC from a copy in the work folder (on AFS, a file DC
# wrote seconds ago on another host may not be visible to Innovus yet).
set BLOCK_NETLIST [file join [pwd] ${BLOCK_TOP}.syn.v]
set BLOCK_SDC     [file join [pwd] ${BLOCK_TOP}.syn.sdc]
file copy -force $SRC_NETLIST $BLOCK_NETLIST
file copy -force $SRC_SDC     $BLOCK_SDC

# ----------------------------------------------------------------------------
# The process kit: hw/pdk/<BUILD_PDK>.tcl
# ----------------------------------------------------------------------------
set PDK_FILE [file join $HW_DIR pdk ${BUILD_PDK}.tcl]
if {![file exists $PDK_FILE]} {
    error "dot8.apr.tcl: no settings for PDK '$BUILD_PDK': $PDK_FILE does not exist (see hw/pdk/README.md)"
}
source $PDK_FILE
puts "dot8.apr.tcl: $PDK_DESCRIPTION ($PDK_FILE, kit at $PDK_ROOT)"
foreach f [concat [list $APR_TECH_LEF $APR_RC_TECH $APR_GDS_MAP] $APR_CELL_LEFS $APR_TIMING_LIBS $APR_CELL_GDS] {
    if {![file exists $f]} {
        error "dot8.apr.tcl: kit file not found: $f. Is PDK_ROOT right for this computer?"
    }
}

# One corner only (the kit file's): this is a block layout for area, timing
# and a picture, not a signoff run. The numbers after the temperature are
# the supervisor flow's.
set timing_typical [TimingInfo new \
    "typical" \
    $APR_TIMING_LIBS \
    $APR_TEMPERATURE 1.0 1.0 0.0 0.0 1.0 1.0 1.0 0.0 0.0 $APR_RC_TECH \
]
set pdk_files [PDKFiles new $APR_TECH_LEF $APR_CELL_LEFS {} $timing_typical]

# clock tree cells
set clock_specs [ClockSpecCstm new 0.05 0.1 0.05 0.1 true $APR_CLK_INV_CELLS $APR_CLK_BUF_CELLS]

# physical cells: antenna, tie, decap, filler, tap, I/O filler (none), boundary
set pdk_args {}
lappend pdk_args $APR_ANTENNA_CELLS
lappend pdk_args $APR_TIE_CELLS
lappend pdk_args $APR_DECAP_CELLS
lappend pdk_args $APR_FILL_CELLS
lappend pdk_args $APR_TAP_CELLS
lappend pdk_args {}
if {[llength $APR_BOUNDARY_CELLS] > 0} {
    lappend pdk_args [PDKDefaultPhysicalCells_BoundaryCellSpec new {*}$APR_BOUNDARY_CELLS]
}
set pdk_default_cells [PDKDefaultPhysicalCells new {*}$pdk_args]
set referenced_cells_gds $APR_CELL_GDS

# The APRDriver constructor needs a pin spec; the pins are really placed by
# do_block_floorplan below, spread over all four edges.
set dummy_pin_spec [list [SimplePinSpec new [list clock] SIGNAL TOP true $APR_PIN_LAYER_NAME 2]]

set MAX_ROUTING_LAYER $APR_MAX_LAYER
set MIN_ROUTING_LAYER $APR_MIN_LAYER

# The block's power nets; every cell's power pins connect to them.
set PWR_NET VDD
set GND_NET VSS
set pg_net_defs {}
set first 1
foreach pin $APR_POWER_PINS {
    if {$first} {
        lappend pg_net_defs [GlobalPowerGroundNetDefinition new $PWR_NET OFFCHIP_PWR all $pin false autotie]
    } else {
        lappend pg_net_defs [GlobalPowerGroundNetDefinition new $PWR_NET OFFCHIP_PWR all $pin]
    }
    set first 0
}
set first 1
foreach pin $APR_GROUND_PINS {
    if {$first} {
        lappend pg_net_defs [GlobalPowerGroundNetDefinition new $GND_NET OFFCHIP_GND all $pin false autotie]
    } else {
        lappend pg_net_defs [GlobalPowerGroundNetDefinition new $GND_NET OFFCHIP_GND all $pin]
    }
    set first 0
}

# Placeholder die size; do_block_floorplan sizes the real die after init.
set apr_args {}
lappend apr_args "${BUILD_PDK}_dot8"
lappend apr_args [file join $SCRIPTS_PATH generic_flow]
lappend apr_args $RESULTS_PATH
lappend apr_args $pdk_files
lappend apr_args $clock_specs
lappend apr_args $BLOCK_NETLIST
lappend apr_args $BLOCK_SDC
lappend apr_args $BLOCK_TOP
lappend apr_args [list 100 100]
lappend apr_args $pg_net_defs
lappend apr_args $dummy_pin_spec
lappend apr_args [list 0 5]
lappend apr_args $MAX_ROUTING_LAYER
lappend apr_args $MIN_ROUTING_LAYER
lappend apr_args $pdk_default_cells
set apr_controller [APRDriver new {*}$apr_args]

# Power: rings, stripes and rails from the kit file.
set pwr_ring_specs {}
foreach r $APR_RINGS {
    lassign $r tb lr width spacing
    lappend pwr_ring_specs [PowerRingSpec new $PWR_NET $GND_NET $tb $lr $width $spacing]
}
set pwr_stripe_specs {}
foreach st $APR_STRIPES {
    lassign $st via_bottom direction layer width spacing pitch
    lappend pwr_stripe_specs [PowerStripeSpec new [list $PWR_NET $GND_NET] $via_bottom $direction $layer $width $spacing $pitch]
}
set stdcell_track_spec [StdCellPowerTrackSpec new $PWR_NET $GND_NET [lindex $APR_RAILS 0] [lindex $APR_RAILS 1]]

set map_file $APR_GDS_MAP
set lef_top_layer $APR_LEF_TOP_LAYER
set lef_PGpin_layers $APR_LEF_PG_LAYERS

# ----------------------------------------------------------------------------
# Floorplan: size the die from the real cell area and the pin count, then
# spread the signal pins evenly over the four edges. (The supervisor flow's
# do_block_floorplan, square-block path.)
# ----------------------------------------------------------------------------
proc do_block_floorplan {util pinLayer {aspect 1.0}} {
    set cellArea 0.0
    foreach sx [dbGet -e top.insts.cell.size_x] sy [dbGet -e top.insts.cell.size_y] {
        if {[string is double -strict $sx] && [string is double -strict $sy]} {
            set cellArea [expr {$cellArea + $sx * $sy}]
        }
    }
    set terms [dbGet -e top.terms.name]
    set npins [llength $terms]
    if {$cellArea <= 0} { set cellArea 100.0 }
    if {![string is double -strict $aspect] || $aspect <= 0} { set aspect 1.0 }

    # area-limited rectangle of the requested width:height
    set dieArea [expr {$cellArea / $util}]
    set W [expr {sqrt($dieArea * $aspect)}]
    set H [expr {$dieArea / $W}]
    # grow it if the edges cannot hold all pins at a comfortable pitch
    set pinPitch  0.45
    set perimNeed [expr {$npins * $pinPitch * 1.15}]
    set perimHave [expr {2.0 * ($W + $H)}]
    if {$perimHave < $perimNeed} {
        set k [expr {$perimNeed / $perimHave}]
        set W [expr {$W * $k}]
        set H [expr {$H * $k}]
    }
    set W [expr {ceil($W * 1.06)}]
    set H [expr {ceil($H * 1.06)}]

    set off 6.0
    puts "do_block_floorplan: cellArea=${cellArea}um^2 pins=${npins} aspect=${aspect} -> die ${W}x${H}um"
    floorPlan -s $W $H $off $off $off $off

    if {$npins > 0} {
        set sides {LEFT BOTTOM RIGHT TOP}
        set per [expr {int(ceil($npins / 4.0))}]
        setPinAssignMode -pinEditInBatch true
        for {set i 0} {$i < 4} {incr i} {
            set lo [expr {$i * $per}]
            set hi [expr {($i + 1) * $per - 1}]
            if {$hi >= $npins} { set hi [expr {$npins - 1}] }
            if {$lo > $hi} { continue }
            set grp [lrange $terms $lo $hi]
            editPin -pin $grp -side [lindex $sides $i] -layer $pinLayer \
                -spreadType SIDE -fixOverlap 1 -snap TRACK \
                -spreadDirection clockwise
        }
        setPinAssignMode -pinEditInBatch false
    }
    checkPlace
}

# Bind every cell's power pins (VDD/VPP/VSS/VBB) to the power nets before
# the power routing, so sroute finds them. (From the supervisor flow.)
proc connect_global_pg_nets {pg_net_defs} {
    foreach d $pg_net_defs {
        set cmd [$d get_globalNetConnectcmd]
        puts "connect_global_pg_nets: $cmd"
        {*}$cmd
    }
}

# Picture of the finished block, for slides. Needs an X display (VNC);
# without one it says so and the run still finishes. (From the supervisor
# flow.)
proc dump_block_image {results_path top} {
    if {![info exists ::env(DISPLAY)] || $::env(DISPLAY) eq ""} {
        puts "dump_block_image: no DISPLAY set; skipping the picture (run make apr from a VNC session to get it)"
        return
    }
    set gif [file join $results_path ${top}.layout.gif]
    if {[catch {
        win
        fit
        redraw
        catch {exec sleep 2}
        dumpToGIF $gif
        puts "dump_block_image: wrote $gif"
    } err]} {
        puts "dump_block_image: picture skipped ($err)"
    }
}

# ----------------------------------------------------------------------------
# The flow. catch (not try/finally) so Innovus always reaches an exit, with a
# nonzero code on failure, instead of waiting at its prompt.
# ----------------------------------------------------------------------------
if {[catch {
    $apr_controller run_init
    do_block_floorplan 0.55 $APR_PIN_LAYER $BLOCK_ASPECT
    saveIoFile -locations [file join $RESULTS_PATH ${BLOCK_TOP}.save.io]
    connect_global_pg_nets $pg_net_defs
    $apr_controller run_power $pwr_ring_specs $stdcell_track_spec $pwr_stripe_specs
    $apr_controller run_place $APR_PROCESS_NM $APR_WELLTAP_INTERVAL 0.5 0.05 0.05 {} false
    $apr_controller run_cts {*}$APR_CTS_LAYERS
    $apr_controller run_route
    $apr_controller run_fix true true
    $apr_controller final_outputs $map_file $referenced_cells_gds $lef_top_layer $lef_PGpin_layers
    dump_block_image $RESULTS_PATH $BLOCK_TOP
} aprErr]} {
    puts "================================================================"
    puts "APR FAILED for ${BLOCK_TOP}: $aprErr"
    if {[info exists ::errorInfo]} { puts $::errorInfo }
    puts "================================================================"
    exit 1
}

exit
