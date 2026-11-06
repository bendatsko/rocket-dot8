
# QRC capacitance and operating conditions temperature look up table
oo::class create TimingInfo {
    # name should be e.g. typical, fast, slow
    variable name
    # libs
    variable lib_file_paths
    # QRC
    variable T
    variable preRoute_res
    variable preRoute_cap
    variable preRoute_clkres
    variable preRoute_clkcap
    variable postRoute_res
    variable postRoute_cap
    variable postRoute_xcap
    variable postRoute_clkres
    variable postRoute_clkcap
    variable qx_tech_file

    constructor {
        name_
        lib_file_paths_
        T_
        preRoute_res_
        preRoute_cap_
        preRoute_clkres_
        preRoute_clkcap_
        postRoute_res_
        postRoute_cap_
        postRoute_xcap_
        postRoute_clkres_
        postRoute_clkcap_
        qx_tech_file_
    } {
        set name              $name_
        set lib_file_paths    [validate_regular_files $lib_file_paths_]
        set T                 $T_
        set preRoute_res      [validate_is_number $preRoute_res_]
        set preRoute_cap      [validate_is_number $preRoute_cap_]
        set preRoute_clkres   [validate_is_number $preRoute_clkres_]
        set preRoute_clkcap   [validate_is_number $preRoute_clkcap_]
        set postRoute_res     [validate_is_number $postRoute_res_]
        set postRoute_cap     [validate_is_number $postRoute_cap_]
        set postRoute_xcap    [validate_is_number $postRoute_xcap_]
        set postRoute_clkres  [validate_is_number $postRoute_clkres_]
        set postRoute_clkcap  [validate_is_number $postRoute_clkcap_]
        set qx_tech_file      [validate_regular_file $qx_tech_file_]
    }

    method get_name {} {
        return $name
    }

    method get_create_rc_corner_str {} {
        set rc_cmd [format "create_rc_corner -name rc_%s -T \{%d\} -preRoute_res \{%.3f\} -preRoute_cap \{%.3f\} -preRoute_clkres \{%.3f\} -preRoute_clkcap \{%.3f\} -postRoute_res \{%.3f\} -postRoute_cap \{%.3f\} -postRoute_xcap \{%.3f\} -postRoute_clkres \{%.3f\} -postRoute_clkcap \{%.3f\} -qx_tech_file %s" \
            $name \
            $T \
            $preRoute_res \
            $preRoute_cap \
            $preRoute_clkres \
            $preRoute_clkcap \
            $postRoute_res \
            $postRoute_cap \
            $postRoute_xcap \
            $postRoute_clkres \
            $postRoute_clkcap \
            $qx_tech_file]
        return $rc_cmd
    }

    method get_create_library_set_str {} {
        set libset_cmd "create_library_set -name libs_$name -timing \{$lib_file_paths\}"
        return $libset_cmd
    }

    # TODO dont use this
    # it does not make sense to set the constraints here. most scripts use one constraint? so set in the PDK_FILES class
    method get_create_constraint_mode_str {syn_sdc_file_path} {
        set ccm_cmd [list create_constraint_mode \
            -name constraint_mode_$name \
            -sdc_files $syn_sdc_file_path]
        return $ccm_cmd
    }

    method get_create_delay_corner_str {} {
        set cdc_cmd "create_delay_corner -name delay_$name -library_set \{libs_${name}\} -rc_corner \{rc_${name}\}"
        return $cdc_cmd
    }

    method get_create_analysis_view_str {} {
        set cav_cmd "create_analysis_view -name analyze_$name -constraint_mode \{constraint_mode_${name}\} -delay_corner \{delay_${name}\}"
        return $cav_cmd
    }

    method get_analysis_view_name {} {
        return analyze_$name
    }
}


# contains the pdk tech lef and standard cell files
oo::class create PDKFiles {
    variable PDK_TECH_LEF
    variable STD_CELLS_LEFS
    variable IO_LEFS
    variable has_io_lefs
    # QRC and lib timing files
    variable TIMING_TYP
    variable TIMING_FAST
    variable TIMING_SLOW

    constructor {
        pdk_tech_lef
        std_cells_lef
        io_cells_lef
        timing_typ
        {timing_fast {}}
        {timing_slow {}}
    } {
        # lefs are regular files
        set PDK_TECH_LEF [validate_regular_file $pdk_tech_lef]
        set STD_CELLS_LEFS [validate_regular_files $std_cells_lef]
        if {$io_cells_lef eq ""} {
            set has_io_lefs [validate_boolean false]
            puts "No IO lefs specified"
        } else {
            set has_io_lefs [validate_boolean true]
            set IO_LEFS [validate_regular_files $io_cells_lef]
        }
        # qrc
        set TIMING_TYP $timing_typ
        validate_objects_type TimingInfo $TIMING_TYP true
        set TIMING_FAST $timing_fast
        if {[llength $TIMING_FAST] > 0} {
            validate_objects_type TimingInfo $TIMING_FAST true
        }
        set TIMING_SLOW $timing_slow
        if {[llength $TIMING_SLOW] > 0} {
            validate_objects_type TimingInfo $TIMING_SLOW true
        }
    }

    method std_cells_libs {} {
        return $STD_CELLS_LIBS
    }

    method std_cells_lefs {} {
        return $STD_CELLS_LEFS
    }

    method pdk_tech_lef {} {
        return $PDK_TECH_LEF
    }

    method get_lefs {} {
        if {$has_io_lefs} {
            return [concat $PDK_TECH_LEF $STD_CELLS_LEFS $IO_LEFS]
        } else {
            return [concat $PDK_TECH_LEF $STD_CELLS_LEFS]
        }
    }

    method write_mmmc_view {
        write_path
        syn_sdc_file_path
    } {
        set mmmcviewfile [open $write_path w]

        puts $mmmcviewfile "# Version:1.0 MMMC View Definition File"
        puts $mmmcviewfile "# Do Not Remove Above Line\n\n# Create RC Corners"
        #
        # write the rc corner commands
        puts $mmmcviewfile [$TIMING_TYP get_create_rc_corner_str]
        if {[llength $TIMING_FAST] > 0} {
            puts $mmmcviewfile [$TIMING_FAST get_create_rc_corner_str]
        }
        if {[llength $TIMING_SLOW] > 0} {
            puts $mmmcviewfile [$TIMING_SLOW get_create_rc_corner_str]
        }
        #
        # write the library set commands
        puts $mmmcviewfile [$TIMING_TYP get_create_library_set_str]
        if {[llength $TIMING_FAST] > 0} {
            puts $mmmcviewfile [$TIMING_FAST get_create_library_set_str]
        }
        if {[llength $TIMING_SLOW] > 0} {
            puts $mmmcviewfile [$TIMING_SLOW get_create_library_set_str]
        }
        #
        # sdc constraint TODO improve
        # this does not have any effect the way I have it setup because it will be three of the same command (regardless if the libs are different)
        puts $mmmcviewfile "\n# Create Constraint Mode with sdc file"
        puts $mmmcviewfile [$TIMING_TYP get_create_constraint_mode_str $syn_sdc_file_path]
        if {[llength $TIMING_FAST] > 0} {
            puts $mmmcviewfile [$TIMING_FAST get_create_constraint_mode_str $syn_sdc_file_path]
        }
        if {[llength $TIMING_SLOW] > 0} {
            puts $mmmcviewfile [$TIMING_SLOW get_create_constraint_mode_str $syn_sdc_file_path]
        }
        #
        # create delay corners
        puts $mmmcviewfile "\n# Create Delay Corners"
        puts $mmmcviewfile [$TIMING_TYP get_create_delay_corner_str]
        if {[llength $TIMING_FAST] > 0} {
            puts $mmmcviewfile [$TIMING_FAST get_create_delay_corner_str]
        }
        if {[llength $TIMING_SLOW] > 0} {
            puts $mmmcviewfile [$TIMING_SLOW get_create_delay_corner_str]
        }
        #
        # analysis views
        puts $mmmcviewfile "\n# Create Analysis Views"
        puts $mmmcviewfile [$TIMING_TYP get_create_analysis_view_str]
        if {[llength $TIMING_FAST] > 0} {
            puts $mmmcviewfile [$TIMING_FAST get_create_analysis_view_str]
        }
        if {[llength $TIMING_SLOW] > 0} {
            puts $mmmcviewfile [$TIMING_SLOW get_create_analysis_view_str]
        }
        #
        puts $mmmcviewfile "\n# Set Analysis Views"
        set setup_timing_name [$TIMING_TYP get_name]
        if {[llength $TIMING_SLOW] > 0} {
            set setup_timing_name [$TIMING_SLOW get_name]
        }
        set hold_timing_name [$TIMING_TYP get_name]
        if {[llength $TIMING_FAST] > 0} {
            set hold_timing_name [$TIMING_FAST get_name]
        }
        puts $mmmcviewfile "set_analysis_view -setup \{analyze_${setup_timing_name}\} -hold \{analyze_${hold_timing_name}\}"
        puts $mmmcviewfile "\n"

        # done writing
        close $mmmcviewfile
    }

    # returns [list setup_view_name hold_view_name]
    method get_analysis_view_names {} {
        set setup_timing_name [$TIMING_TYP get_name]
        if {[llength $TIMING_SLOW] > 0} {
            set setup_timing_name [$TIMING_SLOW get_name]
        }
        set hold_timing_name [$TIMING_TYP get_name]
        if {[llength $TIMING_FAST] > 0} {
            set hold_timing_name [$TIMING_FAST get_name]
        }
        return [list analyze_${setup_timing_name} analyze_${hold_timing_name}]
    }
}


# a class used by PDKDefaultPhysicalCells to specify boundary cells
# boundary cells are complicated and differ between technologies
# some technologies dont require boundary cells
# this class helps to deal with the diversity required
oo::class create PDKDefaultPhysicalCells_BoundaryCellSpec {
    # Some technologies only require left and right edge.
    # Others allow specifying many more.
    # Older technologies do not need these at all!

    # these are required if you want to specify a boundary cell spec
    variable rightEdgeOfCore
    # from innovus docs leftEdgeOfCore should be one cell
    variable leftEdgeOfCore

    # these may be required in advanced technologies and can be lists of cells
    variable topEdge
    variable bottomEdge
    variable leftTopEdge
    variable leftBottomEdge
    variable rightTopEdge
    variable rightBottomEdge
    variable leftTopCorner
    variable leftBottomCorner

    # boolean. leave empty for default behavoir (false)
    # for some TSMC technologies 20nm and below, this is set to true
    # if true, inserts well tap cells on the top and bottom rows by honoring command set_well_tap_mode
    # see https://web.archive.org/web/20260611020733/https://pdfcoffee.com/end-cap-cells-invs-pdf-free.html
    variable BOUNDARY_TAP
    # only if boundary tap is set to true should you set these options
    variable BT_BOT_TAP_CELL
    variable BT_TOP_TAP_CELL
    variable BT_RULE


    # from Innovus docs
    # """
    # The options with *EVEN/*ODD are only for 10nm designs that need to fit even and odd sites.
    # These options should not be used with the options that do not have *EVEN/*ODD
    # """
    # this class does not support those options yet
    constructor {
        left_edge_of_core
        right_edge_of_core
        {top_edge {}}
        {bottom_edge {}}
        {left_top_edge {}}
        {left_bottom_edge {}}
        {right_top_edge {}}
        {right_bottom_edge {}}
        {left_top_corner {}}
        {left_bottom_corner {}}
        {cell_boundary_tap {}}
        {bottom_tap_cell {}}
        {top_tap_cell {}}
        {rule {}}
    } {
        # required cell lists
        if {[llength $left_edge_of_core] == 0} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: left_edge_of_core must not be empty. If you don't need to specify this, chances are you shouldn't use this class"
        }
        if {[llength $right_edge_of_core] == 0} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: right_edge_of_core must not be empty. If you don't need to specify this, chances are you shouldn't use this class"
        }

        if {[llength $left_edge_of_core] != 1} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: left_edge_of_core should be exactly one cell"
        }
        set leftEdgeOfCore $left_edge_of_core
        set rightEdgeOfCore $right_edge_of_core
        set topEdge $top_edge
        set bottomEdge $bottom_edge
        set leftTopEdge $left_top_edge
        set leftBottomEdge $left_bottom_edge
        set rightTopEdge $right_top_edge
        set rightBottomEdge $right_bottom_edge
        set leftTopCorner $left_top_corner
        set leftBottomCorner $left_bottom_corner
        
        # boolean boundary_tap
        if {[llength $cell_boundary_tap] == 0} {
            set BOUNDARY_TAP ""
            set BT_TOP_TAP_CELL ""
            set BT_BOT_TAP_CELL ""
            set BT_RULE ""
        } else {
            set BOUNDARY_TAP [validate_boolean $cell_boundary_tap]
            if {$BOUNDARY_TAP} {
                if {[llength $top_tap_cell] == 0} {
                    error "PDKDefaultPhysicalCells_BoundaryCellSpec: BOUNDARY_TAP is true so you must specify top_tap_cell"
                }
                if {[llength $bottom_tap_cell] == 0} {
                    error "PDKDefaultPhysicalCells_BoundaryCellSpec: BOUNDARY_TAP is true so you must specify bottom_tap_cell"
                }
                set BT_TOP_TAP_CELL $top_tap_cell
                set BT_BOT_TAP_CELL $bottom_tap_cell
                set BT_RULE [validate_is_number $rule true]
            }
        }
    }

    method get_leftEdge {} { return $leftEdgeOfCore }
    method get_rightEdge {} { return $rightEdgeOfCore }

    method has_topEdge {} { return [expr {[llength $topEdge] > 0}] }
    method get_topEdge {} {
        if {![my has_topEdge]} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: topEdge cell list is empty"
        }
        return $topEdge
    }

    method has_bottomEdge {} { return [expr {[llength $bottomEdge] > 0}] }
    method get_bottomEdge {} {
        if {![my has_bottomEdge]} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: bottomEdge cell list is empty"
        }
        return $bottomEdge
    }

    method has_leftTopEdge {} { return [expr {[llength $leftTopEdge] > 0}] }
    method get_leftTopEdge {} {
        if {![my has_leftTopEdge]} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: leftTopEdge cell list is empty"
        }
        return $leftTopEdge
    }

    method has_leftBottomEdge {} { return [expr {[llength $leftBottomEdge] > 0}] }
    method get_leftBottomEdge {} {
        if {![my has_leftBottomEdge]} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: leftBottomEdge cell list is empty"
        }
        return $leftBottomEdge
    }

    method has_rightTopEdge {} { return [expr {[llength $rightTopEdge] > 0}] }
    method get_rightTopEdge {} {
        if {![my has_rightTopEdge]} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: rightTopEdge cell list is empty"
        }
        return $rightTopEdge
    }

    method has_rightBottomEdge {} { return [expr {[llength $rightBottomEdge] > 0}] }
    method get_rightBottomEdge {} {
        if {![my has_rightBottomEdge]} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: rightBottomEdge cell list is empty"
        }
        return $rightBottomEdge
    }

    method has_leftTopCorner {} { return [expr {[llength $leftTopCorner] > 0}] }
    method get_leftTopCorner {} {
        if {![my has_leftTopCorner]} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: leftTopCorner cell list is empty"
        }
        return $leftTopCorner
    }

    method has_leftBottomCorner {} { return [expr {[llength $leftBottomCorner] > 0}] }
    method get_leftBottomCorner {} {
        if {![my has_leftBottomCorner]} {
            error "PDKDefaultPhysicalCells_BoundaryCellSpec: leftBottomCorner cell list is empty"
        }
        return $leftBottomCorner
    }

    method get_all_cells {} {
        return [concat $leftEdgeOfCore $rightEdgeOfCore $topEdge $bottomEdge $leftTopEdge $leftBottomEdge $rightTopEdge $rightBottomEdge $leftTopCorner $leftBottomCorner]
    }

    # returns a list of commands that must be executed
    method get_config_cmds {} {
        set cmds {}
        # cap mode
        # -rightEdge option specifies the cell that has n-well cap on its right edge when in R0 orientation
        # Thus, these cells are used to cap the left edge of the core
        set cmdcapmode [list setEndCapMode -rightEdge $leftEdgeOfCore -leftEdge $rightEdgeOfCore]
        if {[my has_topEdge]} { lappend cmdcapmode -topEdge $topEdge }
        if {[my has_bottomEdge]} { lappend cmdcapmode -bottomEdge $bottomEdge }
        if {[my has_leftTopEdge]} { lappend cmdcapmode -leftTopEdge $leftTopEdge }
        if {[my has_leftBottomEdge]} { lappend cmdcapmode -leftBottomEdge $leftBottomEdge }
        if {[my has_rightTopEdge]} { lappend cmdcapmode -rightTopEdge $rightTopEdge }
        if {[my has_rightBottomEdge]} { lappend cmdcapmode -rightBottomEdge $rightBottomEdge }
        if {[my has_leftTopCorner]} { lappend cmdcapmode -leftTopCorner $leftTopCorner }
        if {[my has_leftBottomCorner]} { lappend cmdcapmode -leftBottomCorner $leftBottomCorner }
        if {$BOUNDARY_TAP ne ""} {
            lappend cmdcapmode -boundary_tap $BOUNDARY_TAP
        }
        lappend cmds $cmdcapmode
        # if boundary tap is true, then also need the set_well_tap_mode command
        if {$BOUNDARY_TAP ne ""} {
            if {$BOUNDARY_TAP} {
                lappend cmds [list set_well_tap_mode -bottom_tap_cell $BT_BOT_TAP_CELL -top_tap_cell $BT_TOP_TAP_CELL -rule $BT_RULE]
            }
        }
        return $cmds
    }
}


# define which physical cells to use
oo::class create PDKDefaultPhysicalCells {
    # antenna diodes to fix antenna DRC violations
    variable ANTENNA_CELLS
    # tie nets to vdd or ground
    variable TIE_CELLS
    # decoupling capacitance
    variable DECAP_CELLS
    # well continuity cells
    variable CORE_FILL_CELLS
    
    # well tap cells. Older technologies may not have. set to empty string if you dont need these
    variable TAP_CELLS
    
    # perimeter IO continuity cells
    variable PERIMETER_IO_FILL_CELLS
    
    # boundary cells are placed at the edge of standard cell rows
    # they are not required in all technologies
    variable BOUNDARY_CELL_OBJ
    # internal use only
    variable has_boundary_cells_obj

    # this will default to all fill cells, decap cells, welltap cells, and boundary cells
    variable EXCLUDE_FROM_NETLIST_CELLS
    # internal use only
    variable flat_boundary_cells

    constructor {
        antenna_cells
        tie_cells
        decap_cells
        core_fill_cells
        tap_cells
        {perimeter_io_fill_cells {}}
        {boundary_cells {}}
        {exclude_from_netlist_cells {autodefault}}
    } {
        # required physical cell lists
        if {[llength $antenna_cells] == 0} {
            error "PDKDefaultPhysicalCells: antenna_cells must not be empty"
        }
        if {[llength $tie_cells] == 0} {
            error "PDKDefaultPhysicalCells: tie_cells must not be empty"
        }
        if {[llength $decap_cells] == 0} {
            error "PDKDefaultPhysicalCells: decap_cells must not be empty"
        }
        if {[llength $core_fill_cells] == 0} {
            error "PDKDefaultPhysicalCells: core_fill_cells must not be empty"
        }

        # antenna cells
        set ANTENNA_CELLS $antenna_cells
        # tie high / tie low cells
        set TIE_CELLS $tie_cells
        # decap cells
        set DECAP_CELLS $decap_cells
        # core fill cells
        set CORE_FILL_CELLS $core_fill_cells

        # tap cells
        set TAP_CELLS $tap_cells
        if {[llength $tap_cells] == 0} {
            puts "PDKDefaultPhysicalCells: tap cells not specified. assuming your technology does not require them."
            set TAP_CELLS ""
        }
        
        # boundary cells
        set flat_boundary_cells ""
        set has_boundary_cells_obj false
        if {[llength $boundary_cells] == 0} {
            set BOUNDARY_CELL_OBJ ""
        } elseif {[llength $boundary_cells] != 1} {
            error "PDKDefaultPhysicalCells: boundary_cells can either be left empty or specify exactly 1 object of type PDKDefaultPhysicalCells_BoundaryCellSpec"
        } else {
            validate_objects_type PDKDefaultPhysicalCells_BoundaryCellSpec $boundary_cells true
            set BOUNDARY_CELL_OBJ $boundary_cells
            set flat_boundary_cells [$BOUNDARY_CELL_OBJ get_all_cells]
            set has_boundary_cells_obj true
        }

        # perimeter IO fill cells
        # optional, only needed if IO cells are used
        set PERIMETER_IO_FILL_CELLS $perimeter_io_fill_cells
        if {[llength $PERIMETER_IO_FILL_CELLS] == 0} {
            puts "No perimeter IO fill cells specified"
        }

        # optional cells to exclude from the netlist
        # if you pass the string "autodefault"
        # set to empty string if you want this to be empty.
        if { $exclude_from_netlist_cells eq "autodefault" } {
            set EXCLUDE_FROM_NETLIST_CELLS [concat $DECAP_CELLS $CORE_FILL_CELLS $PERIMETER_IO_FILL_CELLS $TAP_CELLS $flat_boundary_cells]
        } elseif {[llength $exclude_from_netlist_cells] == 0} {
            puts "no exclude cells from netlist specified"
            set EXCLUDE_FROM_NETLIST_CELLS ""
        } else {
            set EXCLUDE_FROM_NETLIST_CELLS $exclude_from_netlist_cells
        }
    }

    method get_antenna_cells {} { return $ANTENNA_CELLS }
    method get_tie_cells {} { return $TIE_CELLS }
    method get_decap_cells {} { return $DECAP_CELLS }
    method get_core_fill_cells {} { return $CORE_FILL_CELLS }
    
    method has_boundary_cells {} { return [validate_boolean $has_boundary_cells_obj]}
    method get_boundary_cells_config_cmds {} {
        if {![my has_boundary_cells]} {
            error "PDKDefaultPhysicalCells: boundary cells are not specified"
        }
        if {$BOUNDARY_CELL_OBJ eq ""} {
            error "PDKDefaultPhysicalCells: internal logical error must be debugged in the APR scripts. has_boundary_cells is true, but BOUNDARY_CELL_OBJ is empty"
        }
        return [$BOUNDARY_CELL_OBJ get_config_cmds]
    }
    
    method has_tap_cells {} { return [expr {[llength $TAP_CELLS] > 0}] }
    method get_tap_cells {} {
        if {![my has_tap_cells]} {
            error "PDKDefaultPhysicalCells: TAP_CELLS is empty"
        }
        return $TAP_CELLS
    }

    method has_perimeter_io_fill_cells {} {
        if {[llength $PERIMETER_IO_FILL_CELLS] == 0} {
            return false
        }
        return true
    }
    method get_perimeter_io_fill_cells {} {
        if {![my has_perimeter_io_fill_cells]} {
            error "no io fill cells"
        }
        return $PERIMETER_IO_FILL_CELLS
    }

    method get_exclude_from_netlist_cells {} {
        return $EXCLUDE_FROM_NETLIST_CELLS
    }
}


# defines APR specific clock properties
# sdc file creates clock so no need to define period and nets
oo::class create ClockSpecCstm {
    variable slew
    variable skew
    variable max_transition
    variable insertion_delay
    variable use_clk_inverter
    variable clk_inverter_cells
    variable clk_buffer_cells

    # internal variables
    variable has_clk_buffer_cells

    # all args are optional
    constructor {
        {slew_ {0.05}}
        {skew_ {0.1}}
        {max_transition_ {0.05}}
        {insertion_delay_ {0.1}}
        {use_clk_inverter_ {false}}
        {clk_inverter_cells_ {}}
        {clk_buffer_cells_ {}}
    } {
        set clk_buffer_cells $clk_buffer_cells_
        set has_clk_buffer_cells true
        if {[llength $clk_buffer_cells] < 1} {
            set has_clk_buffer_cells false
            puts ""
            puts "You did not specify a clock buffer. Innovus will automatically pick"
            puts ""
        }
        set slew [validate_is_number $slew_ true]
        set skew [validate_is_number $skew_ true]
        set max_transition [validate_is_number $max_transition_ true]
        set insertion_delay [validate_is_number $insertion_delay_ true]
        set use_clk_inverter $use_clk_inverter_
        if {![string is boolean -strict $use_clk_inverter]} {
            error "use_clk_inverter must be a boolean value"
        }
        set clk_inverter_cells $clk_inverter_cells_
        if {$use_clk_inverter} {
            if {[llength $clk_inverter_cells] < 1} {
                puts ""
                puts "You did not specify a clock inverter. Innovus will automatically pick"
                puts ""
            }
        } else {
            if {[llength $clk_inverter_cells] != 0} {
                error "Dont specify clock inverter cells and set use_clk_inverter to false"
            }
        }
    }

    method get_slew             {} { return $slew             }
    method get_skew             {} { return $skew             }
    method get_max_transition   {} { return $max_transition   }
    method get_insertion_delay  {} { return $insertion_delay  }
    method get_use_clk_inverter {} { return $use_clk_inverter }
    
    method get_clk_inverter_cells {} {
        if {[llength $clk_inverter_cells] < 1} {
            error "dont call get_clk_buffer_cells on a ClockSpecCstm that doesn't define clk inverter cells"
        }
        return $clk_inverter_cells
    }
    method get_clk_buffer_cells {} {
        if {$has_clk_buffer_cells} {
            return $clk_buffer_cells
        }
        error "dont call get_clk_buffer_cells on a ClockSpecCstm that doesn't define clk buffer cells"
    }
    method has_buffer_cells {} {
        return $has_clk_buffer_cells
    }
}



# specify location and extra space (halo) around a macro
# this is optional but preferred because APR is not very good at auto placing macros
oo::class create PlaceMacroSpec {
    # name must be exactly as it appears in the netlist otherwise place command will error
    variable instance_name
    # you can check legal orientations for a cell using the command 'dbGet [dbGetInstByName instName].cell.symmetryR90 or symmetryX or symmetryY'
    # you can see what is searchable using 'dbGet [dbGetInstByName instName].cell.?' 
    # or look in the LEF file for lines starting with symmetry
    # one of R0 R90 R180 R270 MX MX90 MY MY90
    variable orientation
    # x,y coordinate of cell origin
    variable xlocation
    variable ylocation
    # add extra empty space around the macro. disable this by setting to 0
    # you can set this to a list of exactly 4 elements to specify left, bottom, right, top halos
    variable halo_size
    variable halo_is_list ; # internal variable

    constructor {
        instance_name_
        orientation_
        xlocation_
        ylocation_
        halo_size_
    } {
        set instance_name $instance_name_
        if { $instance_name eq "" } {
            error "instance_name must not be an empty string"
        }
        set orientation [validate_literal $orientation_ [list R0 R90 R180 R270 MX MX90 MY MY90]]
        set xlocation [validate_is_number $xlocation_]
        set ylocation [validate_is_number $ylocation_]
        # verify that halo_size is a non-negative number or a list of exactly four non-negative numbers
        set halo_size $halo_size_
        if {[string is double -strict $halo_size]} {
            if {$halo_size < 0} {
                error "halo_size must be non-negative"
            }
            set halo_is_list false
        } elseif {[llength $halo_size] == 4} {
            foreach x $halo_size {
                if {![string is double -strict $x] || $x < 0} {
                    error "halo_size must be a non-negative number or a list of exactly four non-negative numbers"
                }
            }
            set halo_is_list true
        } else {
            error "halo_size must be a non-negative number or a list of exactly four non-negative numbers"
        }
    }

    method add_halo {} {
        return [expr { $halo_size != 0 ? "true" : "false" }]
    }
    method get_instance_name {} { return $instance_name }
    method get_orientation {} { return $orientation }
    method get_xlocation {} { return $xlocation }
    method get_ylocation {} { return $ylocation }
    method get_halo_is_list {} {return [validate_boolean $halo_is_list]}
    method get_halo_size {} { return $halo_size }
}


###############################################################################
###############################################################################
#################################### Power ####################################
###############################################################################
###############################################################################


oo::class create PowerRingSpec {
    # name of vdd and gnd for this ring
    variable vdd_name
    variable gnd_name
    # metal to place on top and bottom edges of ring. metal placed horizontally
    variable TBmet
    # metal to place on left and right edges of ring. metal placed vertically
    variable LRmet
    # the thickness of the ring. how wide to make the metals
    variable width
    # spacing
    variable spacing

    constructor {
        vdd_name_
        gnd_name_
        TBmet_
        LRmet_
        width_
        spacing_
    } {
        set vdd_name $vdd_name_
        set gnd_name $gnd_name_
        set TBmet $TBmet_
        set LRmet $LRmet_
        set width [validate_is_number $width_ true]
        set spacing [validate_is_number $spacing_ true]
    }

    method get_vdd_name {} { return $vdd_name }
    method get_gnd_name {} { return $gnd_name }
    method get_TBmet {} { return $TBmet }
    method get_LRmet {} { return $LRmet }
    method get_width {} { return $width }
    method get_spacing {} { return $spacing }
}


# meant to be used to call sroute command
oo::class create StdCellPowerTrackSpec {
    variable pwr_net_name
    variable gnd_net_name
    # Allows routing between the specified bottom-most and top-most layer, inclusive
    # Default: If you do not specify this parameter, the tool can use any layer
    variable layer_change_region
    # highest layer for via stacking at the crossover point between power structures
    variable cross_over_via_topmet

    constructor {
        pwr_net_name_
        gnd_net_name_
        {layer_change_region_ {M1 M2}}
        {cross_over_via_topmet_ {M2}}
    } {
        set pwr_net_name $pwr_net_name_
        set gnd_net_name $gnd_net_name_
        set layer_change_region $layer_change_region_
        set cross_over_via_topmet $cross_over_via_topmet_
    }

    # if this causes bugs, change to get_methodnames
    method pwr_net_name {} { return $pwr_net_name }
    method gnd_net_name {} { return $gnd_net_name }
    method layer_change_region {} { return $layer_change_region }
    method cross_over_via_topmet {} { return $cross_over_via_topmet }
}


oo::class create PowerStripeSpec {
    # the nets you want to place stripes for
    # The most common stripe set is VDD VSS
    variable stripe_set_netnames

    # options for setAddStripeMode
    # when the tool is placing stripes and finds a stripe net directly underneath the stripe it will try to connect to the stripe
    # by default it will connect to the net using a stack of vias (through all metals if needed) from the stripe to the net
    # these options control how large a via stack is allowed
    # for example, if the stripes are on metal 10 but the net I am trying to connect is on metal 1,
    # I can prevent innovus from connecting the net to the stripe by restricting stacked_via_bottom_layer to M3
    variable stacked_via_bottom_layer
    # the stacked_via_top_layer should be the same as the stripe layer
    
    # must be one of horizontal or vertical
    variable direction
    # the metal layer to place the stripes on
    variable layer
    # how wide to make each stripe
    variable width
    # how far apart to place stripes in the same set (spacing) and separation between sets (set_to_set_distance)
    # typically the stripe set consists of VDD and VSS
    # For example, for vertical stripes it looks like
    # |VDD|<-spacing->|VSS| <----- set_to_set_distance -----> |VDD|<-spacing->|VSS| ... etc
    variable spacing
    variable set_to_set_distance
    # optional (rocket-dot8 addition): where the first set starts, in um,
    # passed to addStripe as -start (absolute x of the first stripe's left
    # edge for vertical stripes, y of its bottom edge for horizontal ones).
    # Empty = addStripe's default, the edge of the core. A stripe set on the
    # core edge gets malformed via stacks where the cell rows' power rails
    # end (rocket-dot8 run of 2026-11-06: 90 DRC errors on the first VDD
    # stripe), so rocket-dot8 centres its stripes inside the core.
    variable start

    constructor {
        stripe_set_netnames_
        stacked_via_bottom_layer_
        direction_
        layer_
        width_
        spacing_
        set_to_set_distance_
        {start_ {}}
    } {
        # set is typically {VDD VSS}
        set stripe_set_netnames $stripe_set_netnames_

        set stacked_via_bottom_layer $stacked_via_bottom_layer_
        set direction [validate_literal $direction_ [list horizontal vertical]]
        set layer $layer_
        set width [validate_is_number $width_ true]
        set spacing [validate_is_number $spacing_ true]
        set set_to_set_distance [validate_is_number $set_to_set_distance_ true]
        set start $start_
        if {$start ne ""} {
            set start [validate_is_number $start_ true]
        }
    }

    method stripe_set_netnames {} { return $stripe_set_netnames }
    method stacked_via_bottom_layer {} {
        assert_layer_is_real $stacked_via_bottom_layer
        return $stacked_via_bottom_layer
    }
    method direction                {} { return $direction }
    method width                    {} { return $width }
    method spacing                  {} { return $spacing }
    method set_to_set_distance      {} { return $set_to_set_distance }
    method start                    {} { return $start }

    method layer {} {
        assert_layer_is_real $layer
        return $layer
    }
    # same as layer
    method stacked_via_top_layer {} {
        return [my layer]
    }
}


# Tell APR which nets are global power/ground and which instances to connect them to
# for instance, you can specify VDD/VSS and N/P well biasing as global nets then connect them to all instances using instances=*
oo::class create GlobalPowerGroundNetDefinition {
    # This is the name of the global net. Call it whatever you want
    variable global_net_name
    # net_type is one of DERIVED_PWR, DERIVED_GND, OFFCHIP_PWR, OFFCHIP_GND
    # offchip prefix indicates that this power/ground net must be connected directly to bumps or wirebond
    # not all power/ground sources are from offchip. Some nets are created from onchip power circuits (so they are derived from offchip power but not directly shorted to offchip power)
    # For example, some IO cells have a power-on-control ground net derived from common ground
    variable net_type
    # internal variable list containing DERIVED_PWR, DERIVED_GND, OFFCHIP_PWR, OFFCHIP_GND (instance variable created in constructor)
    variable ACCEPTABLE_NET_TYPES

    # these are the instances that contain pins that should be connected to the global net
    # This should be a single instance name or pattern OR a list of intance names or patterns
    variable instances_that_need_PGconnection
    # this is the name of the pin in those instances that need to be connected to the global net
    variable name_of_PGpin_in_instances
    # there is exactly one instance that needs to be connected to this PG pin and the instance name should exactly match the name
    variable single_instance_connection

    # constructor sets this to true if the type of the pin should be -type tiehi or -type tielow
    variable is_tie_type
    # should this net be used for digital 1'b1 connections (tying a pin to power is still done through a tie cell if you specify one)
    variable is_tiehi
    # should this net be used for digital 1'b0 connections (tying a pin is done through tie cell if you specify one)
    variable is_tielo
    # variable nice to have
    variable tie_usage

    # constructor will set this to true if insts=*
    variable connect_all_insts

    # tie_usage is one of [tielo tiehi autotie none]
    # only specify tie usage if this net should be used for digital 1'b1 or 1'b0
    # net_type is either TypePWR or TypeGND. All nets created from this class must be classified as one or the other
    constructor {
        global_net_name_
        net_type_
        instances_that_need_PGconnection_
        name_of_PGpin_in_instances_
        {single_instance_connection_ {false}}
        {tie_usage_ {none}}
    } {
        if {$global_net_name_ eq ""} {
            error "GlobalPowerGroundNetDefinition global net name must be a non empty string. got an empty string"
        }
        set global_net_name $global_net_name_
        # verify type
        set ACCEPTABLE_NET_TYPES [list DERIVED_PWR DERIVED_GND OFFCHIP_PWR OFFCHIP_GND]
        set net_type [validate_literal $net_type_ $ACCEPTABLE_NET_TYPES]
        #
        if {$instances_that_need_PGconnection_ eq ""} {
            error "GlobalPowerGroundNetDefinition You have defined a global net that does not connect to any instances"
        }
        set connect_all_insts [validate_boolean false]
        if {$instances_that_need_PGconnection_ eq "*" || $instances_that_need_PGconnection_ eq "all"} {
            set connect_all_insts [validate_boolean true]
        }
        set instances_that_need_PGconnection $instances_that_need_PGconnection_
        # tie high and low
        set tie_usage [validate_literal $tie_usage_ [list tielo tiehi autotie none]]
        set is_tiehi [validate_boolean [expr {$tie_usage eq "tiehi"}]]
        set is_tielo [validate_boolean [expr {$tie_usage eq "tielo"}]]
        set is_tie_type [expr {$is_tiehi || $is_tielo}]
        # -pin option
        if {$name_of_PGpin_in_instances_ eq "" && !$is_tie_type} {
            error "GlobalPowerGroundNetDefinition you must specify the name of the power/ground pin in instances if the type of this global net is not tiehi or tielow"
        }
        if {$name_of_PGpin_in_instances_ ne "" && $is_tie_type} {
            error "GlobalPowerGroundNetDefinition specifying name of power/ground pin in instances has no effect if the pin type is tiehi or tielow"
        }
        set name_of_PGpin_in_instances $name_of_PGpin_in_instances_
        # the instance name is the name of a single instance if this is true
        set single_instance_connection [validate_boolean $single_instance_connection_]
    }

    method get_globalNetConnectcmd {} {
        set gnccmd [list ]
        lappend gnccmd globalNetConnect
        lappend gnccmd $global_net_name
        # set the pin type
        if {$is_tie_type} {
            lappend gnccmd -type
            lappend gnccmd $tie_usage
        } else {
            lappend gnccmd -type
            lappend gnccmd pgpin
            # name of pin on the instances
            lappend gnccmd -pin
            lappend gnccmd $name_of_PGpin_in_instances
        }
        # instance name or all
        if {$connect_all_insts} {
            lappend gnccmd -all
        } elseif {$single_instance_connection} {
            lappend gnccmd -singleInstance
            lappend gnccmd $instances_that_need_PGconnection
        } else {
            lappend gnccmd -inst
            lappend gnccmd $instances_that_need_PGconnection
        }
        # autotie if that was specified
        if {$tie_usage eq "autotie"} {
            lappend gnccmd -autoTie
        }
        lappend gnccmd -verbose
        lappend gnccmd -override
        # return
        return $gnccmd
    }

    method get_net_name {} {
        return $global_net_name
    }

    method is_gnd_net {} {
        return [validate_boolean [expr {$net_type eq "DERIVED_GND" || $net_type eq "OFFCHIP_GND"}]]
    }

    method get_net_type {} {return $net_type}

    # class method that verifies GlobalPowerGroundNetDefinition(s) and returns the global net names
    # returns {{gndnetnames} {powernetnames}}
    self method get_and_verify_net_names {pwrgnd_net_definitions} {
        set net_set [dict create]
        # verify all definitions agree and uniquify
        foreach PGnet_def $pwrgnd_net_definitions {
            set PGnet_name [$PGnet_def get_net_name]
            if {![dict exists $net_set $PGnet_name]} {
                dict set net_set $PGnet_name $PGnet_def
            } else {
                set stored_net_def [dict get $net_set $PGnet_name]
                if {[$stored_net_def get_net_type] ne [$PGnet_def get_net_type]} {
                    set errmsg "List of GlobalPowerGroundNetDefinition(s) are incompatible."
                    append errmsg "You defined or used \"$PGnet_name\" more than once (not a problem), but defined with different net types (problem)"
                    append errmsg "You can define or use a net more than once but all definitions must agree. A net must be one of $ACCEPTABLE_NET_TYPES"
                    error $errmsg
                }
            }
        }
        # construct the power or ground lists
        set pwr_nets [list ]
        set gnd_nets [list ]
        dict for {PGnet_name PGnet_def} $net_set {
            if {[$PGnet_def is_gnd_net]} {
                lappend gnd_nets $PGnet_name
            } else {
                lappend pwr_nets $PGnet_name
            }
        }
        return [list $gnd_nets $pwr_nets]
    }

    # class method that returns a list of net names for nets defined as offchip sources
    self method return_offchip_nets {pwrgnd_net_definitions} {
        set offchip_pg_list [list]
        foreach PGnet_def $pwrgnd_net_definitions {
            set find_offchip_loc [string first "OFFCHIP" [$PGnet_def get_net_type]]
            set is_off_chip [validate_boolean [expr {$find_offchip_loc == 0}]]
            set net_name [$PGnet_def get_net_name]
            if {$is_off_chip} {
                puts "GlobalPowerGroundNetDefinition return_offchip_nets, $net_name is classified as an offchip power/ground net"
                lappend offchip_pg_list $net_name
            } else {
                puts "GlobalPowerGroundNetDefinition return_offchip_nets, $net_name is classified as a derived power/ground net"
            }
        }
        # make unique and return
        set unique_offchip_pg_list [lsort -unique $offchip_pg_list]
        return $unique_offchip_pg_list
    }

    self method return_all_nets {pwrgnd_net_definitions} {
        set pg_list [list]
        foreach PGnet_def $pwrgnd_net_definitions {
            set net_name [$PGnet_def get_net_name]
            lappend pg_list $net_name
        }
        # make unique and return
        set unique_pg_list [lsort -unique $pg_list]
        return $unique_pg_list
    }
}



###############################################################################
###############################################################################
########################### IO Classes, Pick One ##############################
###############################################################################
###############################################################################
# Run the full Innovus top chip flows to place IO pads, add bumps for flipchip, or other common packaging paradigms
# Not all flows are supported
# Flows are
#   - SimplePinSpec             : Use for non-top flows. Convienient class for quick subblock APRs that do not have IO cells / pad ring etc. Uses editPin to place logical pins.
#   - TypicalWirebond_TopIOSpec : A simple non-flipchip IO floorplan for top SoC. Creates A single IO ring and generates an IO assignment file
# FlipChip flows are
#   - AreaIOFlow_TopIOSpec       : FlipChip. IO PADs and bumps are placed in the core area
#   - PeripheralIOFlow_TopIOSpec : IO PADs are placed on the periphery of the die (like in wirebond), and the pad pin is routed to bumps in the core area using the redistribution layer (e.g. AP in TSMC16)
#   - SiPBumpFlow_TopIOSpec      : System-in-Package combines multiple chips (dies) and passive components into a single package.


# for TypicalWirebond_TopIOSpec, PeripheralIOFlow_TopIOSpec, and AreaIOFlow_TopIOSpec designs, the user must specify how to connect the power from the IO cells to the core mesh
# Although it is possible to let Innovus attempt the routing automatically, it is not reliable, so I force the user to do specify routing manually
# the user must provide AT LEAST ONE IOPowerCell2CorePowerMeshSpec for each Power/Ground net defined with the GlobalPowerGroundNetDefinition class
# Not all Power/Ground nets require routing to a core mesh. In those cases, the user must still specify an IOPowerCell2CorePowerMeshSpec with the NO_CONNECTION option
oo::class create IOPowerCell2CorePowerMeshSpec {
    # name of the Power/Ground net for this IOPowerCell2CorePowerMeshSpec
    variable net_name
    # Answer the question "does this net get connected directly to a core power mesh?" if so this variable should be set to CONNECT_TO_MESH
    # must be one of CONNECT_TO_MESH or DO_NOT_CONNECT_TO_MESH
    variable requires_connection
    # a wild card specifying the names of all instances that provide ESD for this net
    # typically these are the only cells that are allowed to connect directly to the core mesh
    variable io_cells_to_connect_to_core
    # the pin/port layers that have "CLASS CORE" in the LEF file. Not all ports on a pin should be connected directly to the core mesh
    # For example, many IO ESD cells will specify "CLASS CORE" only on lower metals of a pin (e.g. M1-M4) meaning only the M1-M4 connection points should be routed directly to the core mesh
    # this may be required because some technologies have ESD rules requiring the resistance from Bump to IOcell to be lower than resistance from bump to core mesh
    # specify the variable as a list of two elements {min_layer_name, max_layer_name}
    # Both should be the names of valid routing layers
    variable class_core_pad_pin_layers
    # specify the allowed bottom and top routing layers
    variable bottom_and_top_routing_layers

    variable net_name_has_been_verified
    variable pad_pin_layers_verified

    # TODO use this class in APRDriver to sroute -connect padPin
    constructor {
        net_name_
        requires_connection_
        {io_cells_to_connect_to_core_ {}}
        {class_core_pad_pin_layers_ {}}
        {bottom_and_top_routing_layers_ {}}
    } {
        # APRDriver should check during power routing that a global net with this name exists
        set net_name_has_been_verified [validate_boolean false]
        if {$net_name_ eq ""} {
            error "IOPowerCell2CorePowerMeshSpec constructor, net_name_ cannot be empty. got \"$net_name_\""
        }
        set net_name $net_name_
        #
        set requires_connection [validate_literal $requires_connection_ [list CONNECT_TO_MESH DO_NOT_CONNECT_TO_MESH]]
        #
        set pad_pin_layers_verified [validate_boolean false]
        if {$requires_connection eq "CONNECT_TO_MESH"} {
            if {$io_cells_to_connect_to_core_ eq ""} {
                error "IOPowerCell2CorePowerMeshSpec constructor, You specified CONNECT_TO_MESH so you must specify io_cells_to_connect_to_core_"
            }
            if {[llength $io_cells_to_connect_to_core_] ne 1} {
                error "IOPowerCell2CorePowerMeshSpec constructor, when you specify instance names use a single wild card enclosed in qoutes, not a list of instance names or wildcards. Got \"$class_core_pad_pin_layers_\" for net \"${net_name}\". To specify multiple wildcards create several IOPowerCell2CorePowerMeshSpec instances"
            }
            set io_cells_to_connect_to_core $io_cells_to_connect_to_core_
            if {$class_core_pad_pin_layers_ eq ""} {
                error "IOPowerCell2CorePowerMeshSpec constructor, You specified CONNECT_TO_MESH so you must specify class_core_pad_pin_layers_"
            }
            if {[llength $class_core_pad_pin_layers_] ne 2} {
                error "IOPowerCell2CorePowerMeshSpec constructor, class_core_pad_pin_layers_ must be a list with exactly 2 elements: min_layer_name and max_layer_name"
            }
            set class_core_pad_pin_layers $class_core_pad_pin_layers_
            #
            if {$bottom_and_top_routing_layers_ eq ""} {
                error "IOPowerCell2CorePowerMeshSpec constructor, You specified CONNECT_TO_MESH so you must specify bottom_and_top_routing_layers_"
            }
            if {[llength $bottom_and_top_routing_layers_] ne 2} {
                error "IOPowerCell2CorePowerMeshSpec constructor, bottom_and_top_routing_layers_ must be a list with exactly 2 elements: min_layer_name and max_layer_name"
            }
            set bottom_and_top_routing_layers $bottom_and_top_routing_layers_
        } else {
            if {$io_cells_to_connect_to_core_ ne "" || $class_core_pad_pin_layers_ ne ""} {
                error "IOPowerCell2CorePowerMeshSpec constructor, You specified that net $net_name does not require connection to core mesh, but then specified more options. Please do not specify any options after DO_NOT_CONNECT_TO_MESH"
            }
        }
    }

    method get_net_name {} { return $net_name }
    method get_inst_wildcard {} {
        if {$requires_connection eq "DO_NOT_CONNECT_TO_MESH"} {
            error "no inst names. The Power/Ground net \"$net_name\" should not be connected to the core mesh, but you called the get_inst_wildcard method"
        }
        return $io_cells_to_connect_to_core
    }
    method get_pin_layers {} {
        if {$requires_connection eq "DO_NOT_CONNECT_TO_MESH"} {
            error "no pad pin layers. The Power/Ground net \"$net_name\" should not be connected to the core mesh, but you called the get_pin_layers method"
        }
        return $class_core_pad_pin_layers
    }
    method get_routing_layers {} {
        if {$requires_connection eq "DO_NOT_CONNECT_TO_MESH"} {
            error "no pad pin layers. The Power/Ground net \"$net_name\" should not be connected to the core mesh, but you called the get_routing_layers method"
        }
        return $bottom_and_top_routing_layers
    }

    method is_connected_to_power_mesh {} {
        if {$requires_connection eq "DO_NOT_CONNECT_TO_MESH"} {
            return [validate_boolean false]
        }
        return [validate_boolean true]
    }

    method validate_net_is_a_globalPGnet {valid_pg_net_names} {
        # if this net is found then it has been verified, else error
        if {[lsearch -exact $valid_pg_net_names $net_name] >= 0} {
            set net_name_has_been_verified [validate_boolean true]
        } else {
            error "IOPowerCell2CorePowerMeshSpec, validate_net_is_a_globalPGnet: an IOPowerCell2CorePowerMeshSpec is defined for net \"$net_name\", but that net does not have a corresponding GlobalPowerGroundNetDefinition. These PG nets were found $valid_pg_net_names"
        }
    }

    # call this anytime after init design
    method validate_pad_pin_and_route_layers {} {
        if {$requires_connection eq "CONNECT_TO_MESH"} {
            # pad pin layers
            set min_layer [lindex $class_core_pad_pin_layers 0]
            set max_layer [lindex $class_core_pad_pin_layers 1]
            set isminlayer [get_db layers $min_layer]
            set ismaxlayer [get_db layers $max_layer]
            if {$isminlayer eq ""} {
                error "IOPowerCell2CorePowerMeshSpec validate_pad_pin_and_route_layers, \"$min_layer\" is not a valid routing layer but was specified as pad pin min layer"
            }
            if {$ismaxlayer eq ""} {
                error "IOPowerCell2CorePowerMeshSpec validate_pad_pin_and_route_layers, \"$max_layer\" is not a valid routing layer but was specified as pad pin max layer"
            }
            # bottom and top routing layers
            set isminlayer [get_db layers [lindex $bottom_and_top_routing_layers 0]]
            set ismaxlayer [get_db layers [lindex $bottom_and_top_routing_layers 0]]
            if {$isminlayer eq ""} {
                error "IOPowerCell2CorePowerMeshSpec validate_pad_pin_and_route_layers, \"$min_layer\" is not a valid routing layer but was specified as routing min layer"
            }
            if {$ismaxlayer eq ""} {
                error "IOPowerCell2CorePowerMeshSpec validate_pad_pin_and_route_layers, \"$max_layer\" is not a valid routing layer but was specified as routing max layer"
            }
        }
        set pad_pin_layers_verified [validate_boolean true]
    }
}


# Several of the below flows require an IO assignment file.
# Some files want only certain element of the IO file specified
# This class genereates an IO assignment file and methods to verify it contains "authorized" elements only (depending on the flow)
oo::class create IOAssignmentFileSpec {

    variable start_offset
    variable spacing
    # defaults to fixed. fixed, placed, or covered 
    variable place_status

    variable pads
    variable pins
    # verify variables
    variable has_no_pads
    variable has_no_pins
    # corner cells dictionary {cornername: [inst_name optionalcellname]}
    variable corner_cells
    # does not exist before the user calls write_file
    variable IOAssignmentFilename
    # Specifies the order of the I/O pads and pins. One of clockwise, counterclockwise, or default
    # The default I/O order is from bottom to top and from left to right
    variable ordering

    constructor {
        startoffset
        spacing_
        {ordering_ {default}}
        {placestatus {fixed}}
    } {
        # Default values (same as Python)
        set start_offset [validate_is_number $startoffset]
        set spacing [validate_is_number $spacing_]
        set place_status [validate_literal $placestatus [list fixed placed covered]]

        set ordering [validate_literal $ordering_ [list default clockwise counterclockwise]]

        # Dictionary:
        # top -> list of pad dicts
        set pads [dict create \
            top {} \
            bottom {} \
            left {} \
            right {}]

        set pins [dict create \
            top {} \
            bottom {} \
            left {} \
            right {}]
        
        # verify vars
        set has_no_pads [validate_boolean true]
        set has_no_pins [validate_boolean true]

        # cells
        set pads [list]; # this is technically not treated as a list, do not be confused.
        set pins [list]
        set corner_cells [dict create]
        # other
        set IOAssignmentFilename ""
    }

    method has_pins {} { return [validate_boolean [expr {!$has_no_pins}]]}
    method has_pads {} { return [validate_boolean [expr {!$has_no_pads}]]}

    # returns a list of all the instancenames of pads that have been added
    # you should call this after placing at least 1 pad on each side and all corners
    # if you need special behavoir it is easy to modify the method to remove the errors
    method get_all_pad_names {} {
        set pad_names [list]
        foreach side [list left right top bottom] {
            foreach pad [dict get $pads $side] {
                set name [dict get $pad name]
                lappend pad_names $name
            }
        }
        # verify corners are present
        set missing_corners [missingKeys [list topleft topright bottomright bottomleft] $corner_cells]
        if {[llength $missing_corners]} {
            error "You must specify all corner cells. Missing $missing_corners"
        }
        # add corner instances
        foreach corner [list topleft topright bottomleft bottomright] {
            set corner_props [dict get $corner_cells $corner]
            set inst_name [lindex $corner_props 0]
            lappend pad_names $inst_name
        }
        return $pad_names
    }

    # Cell name is optional because the user may have set the cell in the netlist
    method add_corner_cell {inst_name corner {cell_name {}}} {
        set corner [validate_literal $corner [list topleft topright bottomleft bottomright]]
        if {$inst_name eq ""} {
            error "corner cell instance name must not be empty. got $inst_name"
        }
        #
        if {$cell_name eq ""} {
            dict set corner_cells $corner [list $inst_name]
        } else {
            dict set corner_cells $corner [list $inst_name $cell_name]
        }
    }

    # instance name = what to name this pad instance
    # size = size of the pad cell in micron
    # side = which edge top,left,right,or bottom to place the cell
    # pre_spacing = extra space to add before placing the cell (added to the current offset)
    # cellname option like in add_corner_cell or the user can set the cell in the netlist
    # If you need to specify signal pins to your pad you cannot use cellname option (you must specify from netlist)
    method add_pad {inst_name size side {pre_spacing {0.0}} {cellname {}} } {
        set side [string tolower $side]
        if {$side ni {top bottom left right}} {
            error "Invalid pad side '$side'. Must be one of {top bottom left right}"
        }
        set pre_spacing [validate_is_number $pre_spacing]
        set pad [dict create \
            name $inst_name \
            size $size \
            pre_spacing $pre_spacing \
            cell_name $cellname]
        #if {$cellname ne ""} {
        #    dict set pad cell_name $cellname
        #}
        dict lappend pads $side $pad
        #
        set has_no_pads [validate_boolean false]
    }

    method add_pin {name side {offset ""} {layer ""}} {
        set side [string tolower $side]
        if {$side ni {top bottom left right}} {
            error "Invalid pin side '$side'. Must be one of {top bottom left right}"
        }
        set pin [dict create \
            name $name \
            offset $offset \
            layer $layer]
        dict lappend pins $side $pin
        #
        set has_no_pins [validate_boolean false]
    }

    method _generate_corner_cell {corner} {
        set corner [validate_literal $corner [list topleft topright bottomleft bottomright]]
        set corner_props [dict get $corner_cells $corner]
        if {[llength $corner_props]==1} {
            set cell_name ""
        } elseif {[llength $corner_props]==2} {
            set cell_name [lindex $corner_props 1]
        } else {
            error "implementation bug encountered in IOAssignmentFileSpec _generate_corner_cell method"
        }
        set inst_name [lindex $corner_props 0]
        # create and return text
        set    text "    ($corner"
        if {$cell_name eq ""} {
            append text "        (inst name=\"$inst_name\")\n"
        } else {
            append text "        (inst name=\"$inst_name\" cell=\"$cell_name\")\n"
        }
        append text "    )\n"
        return $text
    }

    method _generate_side_pads {side} {
        # check that there are pads on this side
        if {![dict exists $pads $side]} {
            puts "IOAssignmentFileSpec _generate_side_pads: no IO cells specified for side $side."
            return "\n"
        }

        set text "\t($side\n"
        set offset $start_offset
        
        # Pads
        foreach pad [dict get $pads $side] {
            set name [dict get $pad name]
            set size [dict get $pad size]
            set prespacing [dict get $pad pre_spacing]
            set cellname [dict get $pad cell_name]
            #
            set actual_offset [expr {$prespacing + $offset}]
            if {$cellname eq ""} {
                append text "\t\t(inst name=\"$name\" offset=$actual_offset place_status=$place_status)\n"
            } else {
                append text "\t\t(inst cell=\"$cellname\" name=\"$name\" offset=$actual_offset place_status=$place_status)\n"
            }
            set offset [expr {$actual_offset + $size + $spacing}]
        }

        append text "\t)\n"
        return $text
    }

    method _generate_side_pins {side} {
        set text "\t($side\n"
        set offset $start_offset
        
        # Pins
        foreach pin [dict get $pins $side] {
            set name [dict get $pin name]
            set pin_offset [dict get $pin offset]
            set layer [dict get $pin layer]

            if {$pin_offset eq ""} {
                set pin_offset $offset
                set auto_offset 1
            } else {
                set auto_offset 0
            }

            if {$layer ne ""} {
                set layer_text " layer=$layer"
            } else {
                set layer_text ""
            }

            append text \
                "\t\t(pin name=\"$name\" offset=$pin_offset$layer_text place_status=$place_status)\n"
            if {$auto_offset} {
                incr offset $spacing
            }
        }

        append text "\t)\n"
        return $text
    }

    # TODO use _generate_side_pins to include iopin section
    method write_file {
        IOAssignmentFile
    } {
        validate_directory_exists [file dirname $IOAssignmentFile]
        set IOAssignmentFilename $IOAssignmentFile

        set missing_corners [missingKeys [list topleft topright bottomright bottomleft] $corner_cells]
        if {[llength $missing_corners]} {
            error "You must specify all corner cells. Missing $missing_corners"
        }

        # Header
        set text "#  Innovus IO Assignment\n"
        append text "(globals\n"
        append text "    version =3\n"
        append text "    io_order = $ordering\n"
        append text ")\n"
        # IO Pads
        if {[my has_pads]} {
            append text "(iopad\n"
            append text [my _generate_corner_cell topleft]
            append text [my _generate_side_pads top]
            append text [my _generate_corner_cell topright]
            append text [my _generate_side_pads right]
            append text [my _generate_corner_cell bottomright]
            append text [my _generate_side_pads bottom]
            append text [my _generate_corner_cell bottomleft]
            append text [my _generate_side_pads left]
            append text ")\n"
        }
        if {[my has_pins]} {
            error "IOAssignmentFileSpec write_file pins are not implemented"
        }

        set fp [open $IOAssignmentFilename w]
        puts $fp $text
        close $fp

        set IOAssignmentFilename [validate_regular_file $IOAssignmentFile]
    }

    method get_filename {} {
        if {$IOAssignmentFilename eq ""} {
            error "you must call write_file with a valid path before calling IOAssignmentFileSpec get_filename"
        }
        return $IOAssignmentFilename
    }
}


namespace eval Bump2PadRouting {
    # Constraint superclass useful for easy type checking
    oo::class create Constraint {
        constructor {} {
            error "You are not allowed to construct an instance of Abstract class Constraint"
        }

        method get_constraint {} {
            error "generic_flow implementation error. Constraint subclass must implement get_constraint method"
        }
    }

    # This is an abstract parent class that implements most of PAIR and SHAREPAIR constraints as they are very similar
    # Innovus allows pairs/sharepairs for any net, but I constrain to only allow PG nets
    # pairs/sharepairs are less useful for signal nets because you mostly use 1 bump and 1 pad for signals
    oo::class create _Bump2PadPairingConstraint {
        superclass Constraint
        variable PGnet_name
        variable IOcell_list
        variable bump_list

        # a simple verification called at the end of the constructor
        # for the base class it does nothing, but child classes can override
        method post_constructor_verify {} { 
            error "do not instantiate abstract class _Bump2PadPairingConstraint. You must override method post_constructor_verify even to do nothing"
        }
        
        constructor {
            pgnet_name_
            iocell_list_
            bump_list_
        } {
            if {$pgnet_name_ eq ""} {
                error "_Bump2PadPairingConstraint, PG net name cannot be empty"
            }
            set PGnet_name $pgnet_name_
            if {[llength $iocell_list_] < 1} {
                error "_Bump2PadPairingConstraint, iocell list must be a list containing at least one IO cell instance name"
            }
            set IOcell_list $iocell_list_
            if {[llength $bump_list_] < 1} {
                error "_Bump2PadPairingConstraint, bump list must be a list containing at least one bump instance name"
            }
            set bump_list $bump_list_
            #
            my post_constructor_verify
        }

        method get_net_name    {} { return $PGnet_name }
        method get_IOcell_list {} { return $IOcell_list }
        method get_bump_list   {} { return $bump_list }

        method get_constraint {} {
            error "_Bump2PadPairingConstraint get_constraint is an abstract method that must be implemented in child classes"
        }

        # ensure that sharepairs do not override eachother and sharepairs are only used for PG nets
        self method verify {
            sharepairs
            pwrgnd_net_names
            IOcell_instance_names
            bump_instance_names
        } {
            set bump_dictionary [dict create]
            # check sharepairs for the following
            # - contains valid PG net, real IO cell instances, real bump instances
            # - a single bump is not part of multiple sharepairs. Bumps appear at most once.
            foreach sharepair $sharepairs {
                set net_name [$sharepair get_net_name]
                set iocell_list [$sharepair get_IOcell_list]
                set bumps_list [$sharepair get_bump_list]
                # check that the net name is a defined power/ground net
                if {[lsearch -exact $pwrgnd_net_names $net_name] == -1} {
                    error "SharePair verify, failed to find $net_name in defined PG nets $pwrgnd_net_names"
                }
                # check that every IO cell instance in the sharepair is a real instance
                foreach iocell_inst $iocell_list {
                    if {[lsearch -exact $IOcell_instance_names $iocell_inst] == -1} {
                        error "SharePair verify, failed to find IOcell $iocell_inst in defined IO cells $IOcell_instance_names"
                    }
                }
                foreach bump_inst $bumps_list {
                    if {[lsearch -exact $bump_instance_names $bump_inst] == -1} {
                        error "SharePair verify, failed to find Bump cell $bump_inst in defined bump cells $bump_instance_names"
                    }
                    # check bumps appear at most once
                    if {[dict exists $bump_dictionary $bump_inst]} {
                        error "SharePair verify, bumps can appear at most once, but bump \"$bump_inst\" appears at least twice."
                    } else {
                        dict set bump_dictionary $bump_inst 1
                    }
                }
            }
        }

    }

    # Share Pair allows multi pads to multi bumps. TODO Not yet supported because need to upgrade to newer version of Innovus and setFlipChipmode -multipleConnection multiBumpsToMultiPads -multi_pad_routing_style serial
    # not sure this is worth it because Pair works pretty well. drawback is you can only have the single bump to multi pad and the issue with shorting separate pins in the same instance (for common ground) which I dont know share pair fixes
    oo::class create SharePair {
        superclass _Bump2PadPairingConstraint

        method post_constructor_verify {} { }
        
        method get_constraint {} {
            set multiconnect_status [getflipchipmode -multipleConnection -quiet]
            set multipadroutestyle_status [getflipchipmode -multi_pad_routing_style -quiet]
            if {$multiconnect_status ne "multiBumpsToMultiPads" || $multipadroutestyle_status ne "serial"} {
                error "Bump2PadRouting Share Pair constraint does not work well unless you configure \"setFlipChipMode -multipleConnection multiBumpsToMultiPads -multi_pad_routing_style serial\". multiBumpsToMultiPads requires new versions of Innovus like v25 and these scripts do not support that yet. As such, you CANNOT use share pair in this version"
            }
            my variable PGnet_name IOcell_list bump_list
            return "SHARE_PAIR\n${PGnet_name} ${IOcell_list} ${bump_list}\nEND SHARE_PAIR\n"
        }

        # Tcl oo self method's dont get inhereted by children, so call the parent verify here
        self method verify {
            sharepairs
            pwrgnd_net_names
            IOcell_instance_names
            bump_instance_names
        } {
            _Bump2PadPairingConstraint verify $sharepairs $pwrgnd_net_names $IOcell_instance_names $bump_instance_names
        }
    }
    
    oo::class create Pair {
        superclass _Bump2PadPairingConstraint

        method post_constructor_verify {} {
            my variable bump_list
            if {[llength $bump_list] ne 1} {
                error "Bump2PadRouting Pair, Pair constraints dont accept more than one bump. You should still pass the bump instance in a list, but it must be a list containing exactly one name."
            }
        }

        method get_constraint {} {
            set multiconnect_status [getflipchipmode -multipleConnection -quiet]
            if {$multiconnect_status ne "multiPadsToBump"} {
                error "Bump2PadRouting Pair constraint does not work well unless you configure \"setFlipChipMode -multipleConnection multiPadsToBump\""
            }
            my variable PGnet_name IOcell_list bump_list
            return "PAIR\n${PGnet_name} ${IOcell_list} ${bump_list}\nEND PAIR\n"
        }

        # Tcl oo self method's dont get inhereted by children, so call the parent verify here
        self method verify {
            sharepairs
            pwrgnd_net_names
            IOcell_instance_names
            bump_instance_names
        } {
            Bump2PadRouting::_Bump2PadPairingConstraint verify $sharepairs $pwrgnd_net_names $IOcell_instance_names $bump_instance_names
        }
    }

    # Specify routing width, spacing, and max width for a list of nets
    oo::class create Nets {
        superclass Constraint
        # set to GLOBAL if this constraint applies to all nets or LOCAL for local nets (and can specify net names)
        variable application_scope; # either GLOBAL or LOCAL
        # list of net names for which the constraint applies. This should be empty for global constraint
        variable net_names
        # routing width in microns 
        variable width
        # distance in microns between different wires
        variable spacing
        # optional
        # control the SPREAD_WIDTH option which allows router to expand wire width when routing space allows
        # separate from WIDTHRANGE which is only an option for pio style routing (and used for MAXRES resistance matching)
        variable max_width

        constructor {
            application_scope_
            net_names_
            width_
            {spacing_ {}}
            {max_width_ {}}
        } {
            set application_scope [validate_literal $application_scope_ [list GLOBAL LOCAL]]
            # net names
            if {$net_names_ eq "" && $application_scope eq "LOCAL"} {
                error "Nets, cannot leave net_names empty if you specify LOCAL scope"
            } elseif {$net_names_ ne "" && $application_scope eq "GLOBAL"} {
                error "Nets, you must set net_names to empty string \"\" if you specify GLOBAL scope"
            }
            set net_names $net_names_
            # width
            set width [validate_is_number $width_ true]
            # spacing
            if {$spacing_ eq ""} {
                set spacing ""
            } else {
                set spacing [validate_is_number $spacing_ true]
            }
            # max width
            if {$max_width_ eq ""} {
                set max_width ""
            } else {
                if {$application_scope eq "GLOBAL"} {
                    error "Nets, you are not allowed to set a max_width for GLOBAL Nets constraint"
                }
                set max_width [validate_is_number $max_width_ true]
            }
        }

        method get_net_names {} { return $net_names }

        method is_global {} {
            return [validate_boolean [expr {$application_scope eq "GLOBAL"}]]
        }

        method get_constraint {} {
            set linespace [expr {[my is_global] ? "\n" : "\n\t"}]
            set constraint_string ""
            # write constraint
            if {![my is_global]} {
                append constraint_string "NETS${linespace}"
            }
            append constraint_string "WIDTH ${width}${linespace}"
            if {$max_width ne ""} {
                # should never be ran for global because global checks that max width is empty string
                append constraint_string "SPREAD_WIDTH ${max_width}${linespace}"
            }
            if {$spacing ne ""} {
                append constraint_string "SPACING ${spacing}${linespace}"
            }
            if {![my is_global]} {
                append constraint_string "${net_names}\nEND NETS\n"
            }
            return $constraint_string
        }

        # TODO somehow go through the list of nets and actually check elements in the list do not appear in more than one Constraint
        # checks that there is exactly one global constraint
        self method verify {listofNetsConstraints} {
            validate_objects_type "Bump2PadRouting::Nets" $listofNetsConstraints
            set namesofconstrainednets [dict create]
            if {[llength $listofNetsConstraints] < 1} {
                error "Nets verify, you should have at least 1 Nets Constraint (which should be the global nets constraint)"
            }
            set has_global [validate_boolean false]
            foreach netconstraint $listofNetsConstraints {
                set net_names [$netconstraint get_net_names]
                if {[dict exists $namesofconstrainednets $net_names]} {
                    error "Nets verify, you cannot constrain the same nets multiple times but \"$net_names\" appears more than once"
                } else {
                    dict set namesofconstrainednets $net_names 1
                }
                # verify exactly one global constraint
                set is_global [$netconstraint is_global]
                if {$is_global} {
                    if {$has_global} {
                        error "Nets verify, you must specify exactly one GLOBAL nets constraint. You specified more than 1"
                    } else {
                        set has_global [validate_boolean true]
                    }
                }
            }
            if {!$has_global} {
                error "Nets verify, you must specify exactly one GLOBAL nets constraint. You specified none."
            }
        }
    }

    # writes constraint file to from a list of Constraints
    # writes to "write_file_path"
    proc write_constraint_file {
        write_file_path
        constraints
        pwrgnd_net_names
        IOcell_instance_names
        bump_instance_names
    } {
        validate_objects_type "Bump2PadRouting::Constraint" $constraints
        # categorize constraint types and verify constraints
        set nets_constraints [list]
        set pair_constraints [list]
        foreach constraint $constraints {
            if {[is_valid_object_types [list "Bump2PadRouting::Nets"] $constraint] ne "false"} {
                lappend nets_constraints $constraint
            } elseif {[is_valid_object_types [list "Bump2PadRouting::Pair"] $constraint] ne "false"} {
                lappend pair_constraints $constraint
            } elseif {[is_valid_object_types [list "Bump2PadRouting::SharePair"] $constraint] ne "false"} {
                error "Bump2PadRouting Sharepair not supported yet. Need to upgrade to Innovus v25"
            } else {
                error "Bump2PadRouting write_constraint_file, unrecognized object type"
            }
        }
        if {[llength $pair_constraints] > 0} {
            Pair verify $pair_constraints $pwrgnd_net_names $IOcell_instance_names $bump_instance_names
        }
        if {[llength $nets_constraints] > 0} {
            Nets verify $nets_constraints
        }
        # write constraints to file
        set constraint_content ""
        foreach constraint $constraints {
            append constraint_content [$constraint get_constraint]
        }
        set constraint_file [open $write_file_path w]
        puts $constraint_file $constraint_content
        close $constraint_file
    }

}

# options to create a bump and assign to a net for flipchip
# TODO add an option to use addBumpConnectTargetConstraint to use port numbering
# assigning bump to a specific IO cell is already possible because signals typically only have one bump
# and PG nets can use the SharePair constraint
oo::class create CreateBumpSpec {
    # name of bump cell
    variable bumpcell
    # name of instance
    variable instname
    # x,y coordinates of cell center of the bump
    variable locx
    variable locy
    # corresponding net is optional. It should be the name of a net to assign to the bump. The net can be signal or power
    # if the user specifies it, then it will be respected
    # if the user leaves empty, assignBump will auto assign the a net to the bump
    variable corresponding_net


    constructor {
        bumpcell_
        locx_
        locy_
        instname_
        {corresponding_net_ {}}
    } {
        set bumpcell $bumpcell_
        set instname $instname_
        set locx [validate_is_number $locx_]
        set locy [validate_is_number $locy_]
        if {$instname eq ""} {
            error "you must specify a unique instance name for all bumps"
        }
        set corresponding_net $corresponding_net_
    }

    method get_create_bump_cmd {} {
        set cmd [list]
        lappend cmd create_bump
        # cell name
        lappend cmd -cell
        lappend cmd $bumpcell
        # specify the location to place the bump
        lappend cmd -loc
        lappend cmd $locx
        lappend cmd $locy
        # define that location to be the lower left corner of the bump geometry
        lappend cmd -loc_type
        lappend cmd geometry_lowerleft
        # name and logical pin
        if {$instname ne ""} {
            lappend cmd -name_format
            lappend cmd $instname
        }
        return $cmd
    }

    method has_corresponding_net {} {
        if {$corresponding_net ne ""} {
            return [validate_boolean true]
        }
        return [validate_boolean false]
    }

    method get_assignSigToBump_cmd {} {
        if {$corresponding_net eq ""} {
            error "logical pin was not manually assigned to this bump."
        }
        set aspcmd [list assignSigToBump -net $corresponding_net -bumps $instname]
        return $aspcmd
    }

    method get_inst_name {} { return $instname }

    self method verify_unique_names {listofbumpspecs} {
        validate_objects_type CreateBumpSpec $listofbumpspecs
        set bumphash [dict create]
        foreach bumpspec $listofbumpspecs {
            set bumpinstname [$bumpspec get_inst_name]
            if {![dict exists $bumphash $bumpinstname]} {
                dict set net_set $bumpinstname 1
            } else {
                error "CreateBumpSpec verify_unique_names, multiple bumps have the same name \"$bumpinstname\""
            }
        }
    }
}

# this class can only set pins on one edge. contains all information needed to run the editPin command in batch mode with pins set on one side
# It is easiest to use this class to run APR on a sub block in a design. For a true chip top with IO and pads, you should use one of the *_TopIOSpec objects
oo::class create SimplePinSpec {
    # name or list of names of pins
    variable PIN_NAMES
    # type used for all pins, must be one of (SIGNAL, CLOCK, POWER, GROUND, ANALOG, TIELO, TIEHI)
    # You should set these if you have different routing constraints (e.g. more spacing for analog pins). otherwise you can set all to default "SIGNAL"
    #SIGNAL: The default value.
    #CLOCK: Specifically designates a pin for clock signals, which may trigger different routing rules or CTS (Clock Tree Synthesis) treatment.
    #POWER: power connection (e.g., VDD).
    #GROUND: ground connection (e.g., VSS).
    #ANALOG: analog signals, can be used to prevent digital routers from interfering with specific shielding or spacing requirements.
    #TIELO / TIEHI: Used for pins that are permanently tied to logic 0 or logic 1.
    variable PIN_TYPE
    # side to place the pins on (TOP, BOTTOM, LEFT, or RIGHT)
    variable SIDE
    # place pins clockwise (true) or counter CW (false)
    variable PLACE_PINS_CW
    # metal layer to use for the pins
    variable LAYER
    # spacing between the pins (typically in microns)
    variable SPACING

    constructor {
        pin_names
        pin_type
        side
        place_pins_cw
        layer
        {spacing {2}}
    } {
        set PIN_NAMES $pin_names
        if {[llength $PIN_NAMES] < 1} {
            error "Expected at list one pin name. got $PIN_NAMES"
        }
        set PIN_TYPE [validate_literal $pin_type [list SIGNAL CLOCK POWER GROUND ANALOG TIELO TIEHI]]
        set SIDE [validate_literal $side [list TOP BOTTOM LEFT RIGHT]]
        set PLACE_PINS_CW [validate_boolean $place_pins_cw]
        # TODO what error checks should we have for layer?
        set LAYER $layer
        #
        set SPACING [validate_is_number $spacing true]
    }

    method get_editPin_cmd {} {
        set pin_directions COUNTERCLOCKWISE
        if {$PLACE_PINS_CW} {
            set pin_directions CLOCKWISE
        }
        #set ep_cmd [list editPin -pin $PIN_NAMES -spreadType SIDE \
        #    -side $SIDE -fixOverlap 1 -snap TRACK -layer $LAYER -use $PIN_TYPE \
        #    -unit TRACK -fixedPin -spacing $SPACING -spreadDirection $pin_directions]
        set ep_cmd [list editPin -pin $PIN_NAMES -spreadType CENTER \
            -side $SIDE -fixOverlap 1 -snap TRACK -layer $LAYER -use $PIN_TYPE \
            -unit MICRON -fixedPin -spacing $SPACING -spreadDirection $pin_directions]
        return $ep_cmd
    }
}

# TODO implement TypicalWirebond_TopIOSpec
oo::class create TypicalWirebond_TopIOSpec {
    constructor {} {
        error "TypicalWirebond_TopIOSpec is not implemented"
    }
}

# TODO implement AreaIOFlow_TopIOSpec
oo::class create AreaIOFlow_TopIOSpec {
    constructor {} {
        error "AreaIOFlow_TopIOSpec is not implemented"
    }
}

# TODO implement SiPBumpFlow_TopIOSpec. This is rarely used in academia (do last)
oo::class create SiPBumpFlow_TopIOSpec {
    constructor {} {
        error "SiPBumpFlow_TopIOSpec is not implemented"
    }
}


# IO PADs are placed on the periphery of the die.
# The pin of the pad is routed to the bumps using the redistribution layer (RDL).
# These bumps are located in the core area. Bumps are autoassigned to IO
oo::class create PeripheralIOFlow_TopIOSpec {
    # must be of type IOAssignmentFileSpec and contain only pads
    variable peripheral_padcells
    # must be a list of Constraint subtypes
    variable bump_connection_specs
    # must be a list of IOPowerCell2CorePowerMeshSpec
    variable core_mesh_connection_specs
    # must be a list of CreateBumpSpec
    variable bump_placements
    # assign any global PG source from offchip automatically to remaining bumps
    # PG nets are assigned horizontally (assigning rows alternating for each PG net)
    # options are ALL_MANUAL_PG_ASSIGN, AUTO_ALTERNATING_ROWS_PG_ASSIGN, AUTO_ALTERNATING_COLUMNS_PG_ASSIGN, AUTO_CHECKERBOARD_PG_ASSIGN
    variable PG_bump_assignment_type

    constructor {
        peripheral_padcells_
        bump_connection_specs_
        core_mesh_connection_specs_
        bump_placements_
        {PG_bump_assignment_type_ {ALL_MANUAL_PG_ASSIGN}}
    } {
        validate_objects_type IOAssignmentFileSpec $peripheral_padcells_ true
        set peripheral_padcells $peripheral_padcells_
        if {[$peripheral_padcells has_pins]} {
            error "PeripheralIOFlow_TopIOSpec expects an IOAssignmentFileSpec without any pins, but you passed an IOAssignmentFileSpec that included pins"
        }

        validate_objects_type Bump2PadRouting::Constraint $bump_connection_specs_
        set bump_connection_specs $bump_connection_specs_

        validate_objects_type IOPowerCell2CorePowerMeshSpec $core_mesh_connection_specs_
        set core_mesh_connection_specs $core_mesh_connection_specs_

        validate_objects_type CreateBumpSpec $bump_placements_
        CreateBumpSpec verify_unique_names $bump_placements_
        set bump_placements $bump_placements_

        set PG_bump_assignment_type [validate_literal $PG_bump_assignment_type_ [list ALL_MANUAL_PG_ASSIGN AUTO_ALTERNATING_ROWS_PG_ASSIGN AUTO_ALTERNATING_COLUMNS_PG_ASSIGN AUTO_CHECKERBOARD_PG_ASSIGN]]
    }
    
    method get_bump_connection_specs {} { return $bump_connection_specs }
    method get_PG_bump_assignment_type {} { return $PG_bump_assignment_type }
    
    method get_core_mesh_connection_specs {} {
        if {[llength $core_mesh_connection_specs] < 1} {
            error "You may have a design that does not have any defined PG nets, or something else. I am not sure the flow will run properly. You can try anyways by commenting out this error (and other likes it)."
        }
        return $core_mesh_connection_specs
    }

    method place_peripheral_io_and_bumps {
        ResultFilePath
    } {
        # create pad cells
        $peripheral_padcells write_file $ResultFilePath
        loadIoFile -noAdjustDieSize [$peripheral_padcells get_filename]
        # create bumps
        foreach bump_placement $bump_placements {
            set bumpcreatecmd [$bump_placement get_create_bump_cmd]
            {*}$bumpcreatecmd
        }
    }

    method write_bump2IO_routing_constraint_file {
        write_file_path
        pwrgnd_net_defs
    } {
        set pwrgnd_net_names [GlobalPowerGroundNetDefinition return_all_nets $pwrgnd_net_defs]
        set IOcell_instance_names [$peripheral_padcells get_all_pad_names]
        set bump_instance_names [list]
        foreach bumpspec $bump_placements {
            lappend bump_instance_names [$bumpspec get_inst_name]
        }
        Bump2PadRouting::write_constraint_file $write_file_path $bump_connection_specs $pwrgnd_net_names $IOcell_instance_names $bump_instance_names
    }
    
    method assign_bumps_to_peripheral_io {} {
        # create user set signal to bump assignments
        foreach bump_placement $bump_placements {
            if {[$bump_placement has_corresponding_net]} {
                set assignbump2sigcmd [$bump_placement get_assignSigToBump_cmd]
                {*}$assignbump2sigcmd
            }
        }
        # assign remaining bumps automatically (but not PG bumps)
        assignBump
    }

}

