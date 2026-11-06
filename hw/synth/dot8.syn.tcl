# ============================================================================
# hw/synth/dot8.syn.tcl - Design Compiler synthesis of the coprocessor block
#
# Adapted from Ben's Cerberus supervisor flow (synth/block.syn.tcl): the same
# steps and settings, with the supervisor-only parts (feedthrough checks,
# analog false paths, its two clocks) taken out. The process kit comes from
# hw/pdk/<PDK>.tcl (default tsmc16), loaded by pdk.syn.tcl.
#
# Run it with "make synth" (top folder or hw/), which sets:
#   BLOCK_TOP   module to synthesize (dot8_block)
#   BLOCK_SRCS  Verilog files, relative to hw/ (Dot8RoCC.v dot8_block.v)
#   BUILD_PDK   which kit: hw/pdk/<BUILD_PDK>.tcl
#
# Outputs, in hw/synth/results_<pdk>/:
#   <top>.syn.v     gate-level netlist   (read by hw/apr/dot8.apr.tcl)
#   <top>.syn.sdc   timing constraints   (read by hw/apr/dot8.apr.tcl)
#   <top>.syn.sdf   gate delays, for gate-level simulation
#   <top>.syn.rpt   area, power, cells, violations, worst timing paths
# ============================================================================
set_app_var html_log_enable false
set_host_options -max_cores 16
set sh_continue_on_error false

proc require_env {name} {
    global env
    if {![info exists env($name)] || $env($name) eq ""} {
        error "dot8.syn.tcl: environment variable '$name' must be set"
    }
    return $env($name)
}

set BLOCK_TOP  [require_env BLOCK_TOP]
set BLOCK_SRCS [require_env BLOCK_SRCS]

# ---- paths ------------------------------------------------------------------
set SYN_SCRIPT_DIR [file dirname [file normalize [info script]]]
set HW_DIR         [file dirname $SYN_SCRIPT_DIR]
set TOP_LEVEL_NAME $BLOCK_TOP

set src_abs {}
set src_dirs {}
foreach s $BLOCK_SRCS {
    set p [file normalize [file join $HW_DIR $s]]
    if {![file exists $p]} { error "dot8.syn.tcl: source not found: $p" }
    lappend src_abs $p
    lappend src_dirs [file dirname $p]
}

# search_path must exist before sourcing pdk.syn.tcl (it appends the kit).
set search_path [lsort -unique $src_dirs]
source -verbose [file join $SYN_SCRIPT_DIR pdk.syn.tcl]

set SYN_RESULTS_DIR [file join $SYN_SCRIPT_DIR results_${BUILD_PDK}]
file mkdir $SYN_RESULTS_DIR

# ---- read / elaborate -------------------------------------------------------
analyze -format sverilog -vcs "-sverilog +v2k +define+SYNTHESIS" $src_abs
elaborate $TOP_LEVEL_NAME
current_design $TOP_LEVEL_NAME
link

# ---- design rules (values from the PDK file) --------------------------------
set_max_fanout $MAX_FANOUT $TOP_LEVEL_NAME
set_max_transition $MAX_TRANSITION $TOP_LEVEL_NAME
set_input_transition $MAX_TRANSITION [all_inputs]
set_max_transition $MAX_TRANSITION [all_outputs]
set_max_capacitance $MAX_CAPACITANCE $TOP_LEVEL_NAME
set_wire_load_mode "segmented"
set_load $OUTPUT_LOAD [all_outputs]
# No port-to-port assign statements in the netlist (buffer them instead).
set_fix_multiple_port_nets -all -buffer_constants [get_designs *]

# ---- clock ------------------------------------------------------------------
# Rocket's clock port is called "clock".
set clk_port ""
foreach p {clock clk clk_i} {
    if {[sizeof_collection [get_ports -quiet $p]] > 0} {
        set clk_port $p
        break
    }
}
if {$clk_port eq ""} {
    error "dot8.syn.tcl: no clock port found on $TOP_LEVEL_NAME"
}
set clk_hold_uncertainty [expr {$CLK_UNCERTAINTY * 0.2}]
create_clock -name $clk_port -period $CLK_PERIOD [get_ports $clk_port]
set_clock_uncertainty -setup $CLK_UNCERTAINTY [get_clocks $clk_port]
set_clock_uncertainty -hold  $clk_hold_uncertainty [get_clocks $clk_port]
set_clock_transition  $CLK_TRANSITION [get_clocks $clk_port]
set_dont_touch_network [all_clocks]

# Rocket puts a small queue (registers) on both sides of the coprocessor
# port, so the paths outside the block are short. Still give 40% of the
# period to the core's side of each path (the supervisor flow's rule).
set io_delay [expr {$CLK_PERIOD * 0.4}]
set_input_delay  -max $io_delay -clock $clk_port [remove_from_collection [all_inputs] [get_ports $clk_port]]
set_output_delay -max $io_delay -clock $clk_port [all_outputs]

# ---- synthesize -------------------------------------------------------------
check_design
compile_ultra
change_names -rules verilog -hierarchy

# ---- outputs ----------------------------------------------------------------
write -hierarchy -format verilog -output [file join $SYN_RESULTS_DIR ${TOP_LEVEL_NAME}.syn.v]
write_sdc [file join $SYN_RESULTS_DIR ${TOP_LEVEL_NAME}.syn.sdc]
write_sdf [file join $SYN_RESULTS_DIR ${TOP_LEVEL_NAME}.syn.sdf]

set rpt_file [file join $SYN_RESULTS_DIR ${TOP_LEVEL_NAME}.syn.rpt]
check_design > $rpt_file
report_area  >> $rpt_file
report_power -analysis_effort low >> $rpt_file
report_cell  >> $rpt_file
report_constraint -all_violators >> $rpt_file
report_timing -path full -delay max -max_paths 20 -nworst 50 >> $rpt_file

# The two numbers people ask for first, on the screen.
report_area
report_timing -delay max -max_paths 1

puts "dot8.syn.tcl: wrote ${SYN_RESULTS_DIR}/${TOP_LEVEL_NAME}.syn.{v,sdc,sdf,rpt}"
quit
