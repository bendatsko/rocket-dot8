# ============================================================================
# hw/apr/dot8.apr.tcl - Innovus place and route of the coprocessor block
#
# Adapted from Ben's Cerberus supervisor flow (apr/block.apr.tcl): the same
# APR driver (Ali's generic_flow) and the same steps, using that script's
# ordinary square-block path. Everything specific to the supervisor (its
# locked pin file, feedthroughs and power ladder) is left out; its
# connectivity check (signal nets, then the power nets' own check) is kept.
# The process kit (files, cells, layers, power scheme) comes from
# hw/pdk/<PDK>.tcl; the default, tsmc16.tcl, holds the supervisor flow's
# TSMC 16 nm settings.
#
# Run it with "make apr" (top folder or hw/), after "make synth". The
# Makefile sets:
#   BLOCK_TOP     module name, the same as for synthesis (dot8_block)
#   BUILD_PDK     which kit: hw/pdk/<BUILD_PDK>.tcl
#   PDK_ROOT      optional: where that kit is on this computer
#   BLOCK_ASPECT  optional die width:height (default 1: exactly square)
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
#   APR_CHECKS_PASSED         written only when routing (DRC), geometry and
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
# Floorplan grid and core margin (see tsmc16.tcl). Kit files written before
# these settings existed get the old behaviour: whole microns, 6 um margin.
if {![info exists APR_FP_GRID]}   { set APR_FP_GRID 1.0 }
if {![info exists APR_FP_MARGIN]} { set APR_FP_MARGIN 6.0 }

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

# Power rings and rails from the kit file. The stripes are made after the
# floorplan (make_stripe_specs), because where they go depends on the core.
set pwr_ring_specs {}
foreach r $APR_RINGS {
    lassign $r tb lr width spacing
    lappend pwr_ring_specs [PowerRingSpec new $PWR_NET $GND_NET $tb $lr $width $spacing]
}
set stdcell_track_spec [StdCellPowerTrackSpec new $PWR_NET $GND_NET [lindex $APR_RAILS 0] [lindex $APR_RAILS 1]]

set map_file $APR_GDS_MAP
set lef_top_layer $APR_LEF_TOP_LAYER
set lef_PGpin_layers $APR_LEF_PG_LAYERS

# ----------------------------------------------------------------------------
# Floorplan
# ----------------------------------------------------------------------------
# Round a length up to a whole number of grid steps.
proc fp_round_up {v grid} {
    if {$grid <= 0} { return [expr {ceil($v)}] }
    set k [expr {ceil($v / $grid - 1e-6)}]
    return [format %.4f [expr {$k * $grid}]]
}

# The core box {x0 y0 x1 y1} in um.
proc core_box {} {
    set core [dbGet top.fPlan.coreBox]
    if {[llength $core] == 1} { set core [lindex $core 0] }
    return $core
}

# Place pins evenly along one side, between lo and hi (um along the side),
# on the die edge at "edge" (x for LEFT/RIGHT, y for TOP/BOTTOM).
proc place_pins_on_side {pins side pinLayer lo hi edge} {
    set n [llength $pins]
    if {$n == 0} { return }
    set pitch [expr {($hi - $lo) / double($n)}]
    set i 0
    foreach t $pins {
        set c [format %.4f [expr {$lo + ($i + 0.5) * $pitch}]]
        if {$side eq "LEFT" || $side eq "RIGHT"} {
            set xy [list $edge $c]
        } else {
            set xy [list $c $edge]
        }
        editPin -pin $t -side $side -layer $pinLayer -assign $xy -fixOverlap 1 -snap TRACK
        incr i
    }
}

# Size the die from the real cell area and the pin count, then spread the
# signal pins over the four edges. (The supervisor flow's do_block_floorplan,
# square-block path, with three changes: the core is rounded up to the kit's
# floorplan grid, so a square block is exactly square; the pins stay off the
# corners, within the span of the core (in the first run two pins met at a
# corner: an end-of-line DRC error); and the clock pin is in the middle of
# the left edge instead of at its corner.)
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
    set square [expr {abs($aspect - 1.0) < 1e-9}]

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
    set W [fp_round_up [expr {$W * 1.06}] $::APR_FP_GRID]
    if {$square} {
        set H $W
    } else {
        set H [fp_round_up [expr {$H * 1.06}] $::APR_FP_GRID]
    }

    set off $::APR_FP_MARGIN
    puts "do_block_floorplan: cellArea=${cellArea}um^2 pins=${npins} aspect=${aspect} -> core ${W}x${H}um, margin ${off}um"
    floorPlan -s $W $H $off $off $off $off

    # The die as Innovus made it.
    set dieW [expr {$W + 2.0 * $off}]
    set dieH [expr {$H + 2.0 * $off}]
    if {![catch {dbGet top.fPlan.box} box]} {
        if {[llength $box] == 1} { set box [lindex $box 0] }
        if {[llength $box] == 4} {
            lassign $box bx0 by0 bx1 by1
            set dieW [expr {$bx1 - $bx0}]
            set dieH [expr {$by1 - $by0}]
        }
    }
    lassign [core_box] cx0 cy0 cx1 cy1
    puts "do_block_floorplan: die [format %.3f $dieW] x [format %.3f $dieH] um, core [format %.3f [expr {$cx1 - $cx0}]] x [format %.3f [expr {$cy1 - $cy0}]] um"
    if {$square && abs($dieW - $dieH) > 0.0005} {
        puts "WARNING: do_block_floorplan: the die is not exactly square ([format %.3f $dieW] x [format %.3f $dieH] um); check APR_FP_GRID and APR_FP_MARGIN in the kit file"
    }

    if {$npins > 0} {
        # The clock pin goes in the middle of the left edge.
        set clk ""
        foreach c {clock clk clk_i} {
            if {[lsearch -exact $terms $c] >= 0} { set clk $c; break }
        }
        if {$clk ne ""} {
            set i [lsearch -exact $terms $clk]
            set terms [lreplace $terms $i $i]
        }
        # The rest in netlist order, a quarter on each edge.
        set per [expr {int(ceil($npins / 4.0))}]
        set groups {}
        for {set i 0} {$i < 4} {incr i} {
            if {$i == 0 && $clk ne ""} {
                set g [lrange $terms 0 [expr {$per - 2}]]
                set terms [lrange $terms [expr {$per - 1}] end]
                set mid [expr {[llength $g] / 2}]
                set g [linsert $g $mid $clk]
            } else {
                set g [lrange $terms 0 [expr {$per - 1}]]
                set terms [lrange $terms $per end]
            }
            lappend groups $g
        }
        setPinAssignMode -pinEditInBatch true
        place_pins_on_side [lindex $groups 0] LEFT   $pinLayer $cy0 $cy1 0.0
        place_pins_on_side [lindex $groups 1] BOTTOM $pinLayer $cx0 $cx1 0.0
        place_pins_on_side [lindex $groups 2] RIGHT  $pinLayer $cy0 $cy1 $dieW
        place_pins_on_side [lindex $groups 3] TOP    $pinLayer $cx0 $cx1 $dieH
        setPinAssignMode -pinEditInBatch false
    }
    checkPlace
}

# Where a stripe pattern starts so that its sets sit centred in [lo, hi],
# at least 1.4 um from both ends: none on the edge of the core. (In the first
# run the first VDD stripe sat on the core's edge, and the via stacks Innovus
# built there between it and the rails made 90 DRC errors.) With the margin
# under 1.5 um, one set more never fits, so addStripe's repeat stops at the
# last set counted here.
proc centred_stripe_start {lo hi width spacing pitch} {
    set setW [expr {2.0 * $width + $spacing}]
    set span [expr {$hi - $lo}]
    set n [expr {int(floor(($span - $setW - 2.8) / $pitch)) + 1}]
    if {$n < 1} { set n 1 }
    set used [expr {($n - 1) * $pitch + $setW}]
    set s [expr {$lo + ($span - $used) / 2.0}]
    return [format %.2f $s]
}

# The stripe specs from the kit file, each centred in the core.
proc make_stripe_specs {} {
    lassign [core_box] cx0 cy0 cx1 cy1
    set specs {}
    foreach st $::APR_STRIPES {
        lassign $st via_bottom direction layer width spacing pitch
        if {$direction eq "vertical"} {
            set start [centred_stripe_start $cx0 $cx1 $width $spacing $pitch]
        } else {
            set start [centred_stripe_start $cy0 $cy1 $width $spacing $pitch]
        }
        puts "make_stripe_specs: $layer $direction stripes, $width um wide, every $pitch um, first set at $start um"
        lappend specs [PowerStripeSpec new [list $::PWR_NET $::GND_NET] $via_bottom $direction $layer $width $spacing $pitch $start]
    }
    return $specs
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

# DRC of the rings, stripes and rails alone, before placement, so the log
# says at once if the power mesh itself has errors. Report only; the final
# check decides.
proc report_power_mesh_drc {results_path top} {
    set dir [file join $results_path reports]
    file mkdir $dir
    set rpt [file join $dir ${top}_drc_power_mesh.rpt]
    clearDrc
    verify_drc -report $rpt
    set n [llength [dbGet -e top.markers]]
    clearDrc
    if {$n > 0} {
        puts "WARNING: report_power_mesh_drc: the power mesh has $n DRC marker(s) before placement (report: $rpt)"
    } else {
        puts "report_power_mesh_drc: the power mesh is DRC-clean before placement (report: $rpt)"
    }
}

# After CTS: say how many clock buffers CTS inserted, and time the rest of
# the run with the real clock network. (In the first run CTS inserted no
# clock buffers and the final timing still used an ideal clock: every
# clock pin at 0 ns.)
proc after_cts {results_path} {
    set rpt [file join $results_path reports optimization_and_other_reports post_ccopt.rpt]
    set nb "?"; set ni "?"
    if {[file exists $rpt]} {
        set fh [open $rpt r]; set txt [read $fh]; close $fh
        regexp -line {^Buffers\s+(\d+)} $txt -> nb
        regexp -line {^Inverters\s+(\d+)} $txt -> ni
    }
    puts "after_cts: CTS inserted $nb clock buffer(s) and $ni clock inverter(s) (from $rpt)"
    if {$nb eq "0" && $ni eq "0"} {
        puts "WARNING: after_cts: CTS inserted no clock buffers; the clock port drives every flip-flop directly. The CTS messages in the log say why."
    }
    if {[catch {
        set_interactive_constraint_modes [all_constraint_modes -active]
        set_propagated_clock [all_clocks]
        set_interactive_constraint_modes {}
    } err]} {
        puts "WARNING: after_cts: could not set propagated clocks ($err)"
    } else {
        puts "after_cts: timing from here on uses the real clock network (propagated clocks)"
    }
}

# Connectivity hook, called by APRDriver final_outputs in place of the
# "verifyConnectivity -type all" count (the supervisor flow's criterion).
# That count also lists, for every cell row, the band of the cells' VPP or VBB
# (well) pins, which reach VDD and VSS through the tap cells, not through
# metal Innovus can see: 77 "opens" in the first run, with every signal
# net connected and the power mesh in one piece. The -type all report is
# still written. Here:
#   signal nets  verifyConnectivity -type regular: every open counts
#   VDD and VSS  verifyConnectivity -type special: each net's rings, stripes
#                and rails must be one piece, with no dangling wire
# Returns the number of problems (0 = clean).
proc block_connectivity_violations {} {
    set dir [file join $::RESULTS_PATH reports]
    file mkdir $dir
    set top $::BLOCK_TOP

    set rpt [file join $dir ${top}_signal_connectivity.rpt]
    set log [file join $dir ${top}_signal_connectivity.log]
    clearDrc
    redirect -file $log {
        verifyConnectivity -type regular -error 1000000 -warning 500000 -report $rpt
    }
    set txt ""
    foreach f [list $log $rpt] {
        if {[file exists $f]} { set fh [open $f r]; append txt [read $fh] "\n"; close $fh }
    }
    set nSignal -1
    regexp {Verification Complete\s*:\s*(\d+)\s+Viols\.} $txt -> nSignal
    if {$nSignal < 0} {
        puts "WARNING: block_connectivity_violations: could not read $log; counting it as failed"
        set nSignal 999999
    }

    set pwr $::PWR_NET
    set gnd $::GND_NET
    set prpt [file join $dir ${top}_power_connectivity.rpt]
    set plog [file join $dir ${top}_power_connectivity.log]
    clearDrc
    redirect -file $plog {
        verifyConnectivity -type special -nets [list $pwr $gnd] \
            -noAntenna -noUnroutedNet -noUnConnPin \
            -error 100000 -warning 100000 -report $prpt
    }
    set ptxt ""
    if {[file exists $prpt]} { set fh [open $prpt r]; set ptxt [read $fh]; close $fh }
    array set pieces [list $pwr 0 $gnd 0]
    set nDangle 0
    set nBands 0
    set netRe "(${pwr}|${gnd})"
    foreach line [split $ptxt "\n"] {
        if {[regexp "^Net ${netRe}: has special routes with opens" $line -> net]} {
            incr pieces($net)
        } elseif {[regexp "^Net ${netRe}: dangling" $line]} {
            incr nDangle
        } elseif {[regexp "^Net ${netRe}: has regular routing with opens" $line]} {
            incr nBands
        }
    }
    clearDrc
    set nPower $nDangle
    foreach net [list $pwr $gnd] {
        if {$pieces($net) > 1} { incr nPower [expr {$pieces($net) - 1}] }
    }
    set summary "signal nets: $nSignal open(s) ($rpt); power: $pwr in $pieces($pwr) piece(s) of rings/stripes/rails, $gnd in $pieces($gnd), $nDangle dangling wire(s), $nBands well-pin band(s) not counted ($prpt)"
    set fh [open [file join $dir ${top}_connectivity_summary.rpt] w]
    puts $fh $summary
    close $fh
    puts "block_connectivity_violations: $summary"
    return [expr {$nSignal + $nPower}]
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
    set pwr_stripe_specs [make_stripe_specs]
    $apr_controller run_power $pwr_ring_specs $stdcell_track_spec $pwr_stripe_specs
    report_power_mesh_drc $RESULTS_PATH $BLOCK_TOP
    $apr_controller run_place $APR_PROCESS_NM $APR_WELLTAP_INTERVAL 0.5 0.05 0.05 {} false
    $apr_controller run_cts {*}$APR_CTS_LAYERS
    after_cts $RESULTS_PATH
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
