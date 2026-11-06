# pdk.syn.tcl - load the process kit for Design Compiler.
#
# Reads hw/pdk/<PDK>.tcl, the kit picked with PDK= on the make line
# (default tsmc16), and sets Design Compiler's libraries from it.
# dot8.syn.tcl sources this after it has set search_path.

if {![info exists search_path]} {
    error "pdk.syn.tcl: define search_path before sourcing this file"
}

set BUILD_PDK $::env(BUILD_PDK)
set PDK_FILE [file join [file dirname [file dirname [file normalize [info script]]]] pdk ${BUILD_PDK}.tcl]
if {![file exists $PDK_FILE]} {
    error "pdk.syn.tcl: no settings for PDK '$BUILD_PDK': $PDK_FILE does not exist (see hw/pdk/README.md)"
}
source $PDK_FILE
puts "pdk.syn.tcl: $PDK_DESCRIPTION ($PDK_FILE, kit at $PDK_ROOT)"

foreach d $SYN_SEARCH_PATH {
    if {![file isdirectory $d]} {
        error "pdk.syn.tcl: library folder not found: $d. Is PDK_ROOT right for this computer?"
    }
    lappend search_path $d
}
set synthetic_library "standard.sldb dw_foundation.sldb"
set target_library $SYN_TARGET_LIBS
set link_library [concat "* " $target_library $synthetic_library]

set_app_var search_path [concat $search_path]
