# hw/pdk/template.tcl - settings for a process kit (PDK) of your own, for
# synthesis with Synopsys Design Compiler (make synth-dc).
#
#   1. cp hw/pdk/template.tcl hw/pdk/<name>.tcl
#   2. fill in every setting below from your kit
#   3. make synth-dc PDK=<name> PDK_ROOT=/path/to/your/kit
#
# git ignores every file in this folder except this one and the README, so
# a filled-in kit file, with its library names and paths, is never committed.
# Every setting is a Tcl variable; lists are Tcl lists.

set PDK_DESCRIPTION "my kit, typical corner"

# The kit's top folder. PDK_ROOT=... on the make line overrides it.
set PDK_ROOT /path/to/kit
if {[info exists ::env(PDK_ROOT)] && $::env(PDK_ROOT) ne ""} {
    set PDK_ROOT $::env(PDK_ROOT)
}

# ---------------------------------------------------------------------------
# Clock and design rules
# ---------------------------------------------------------------------------
set CLK_PERIOD      2.0     ;# ns
set CLK_UNCERTAINTY 0.25    ;# ns
set CLK_TRANSITION  0.1     ;# ns
set MAX_FANOUT      32
set MAX_TRANSITION  0.3     ;# ns
set MAX_CAPACITANCE 0.3     ;# pF
set OUTPUT_LOAD     0.1     ;# pF on every output

# ---------------------------------------------------------------------------
# Libraries
# ---------------------------------------------------------------------------
# folders that hold the .db timing libraries, and the libraries to map to
set SYN_SEARCH_PATH [list $PDK_ROOT/path/to/db/folder]
set SYN_TARGET_LIBS [list my_cells_typical.db]
