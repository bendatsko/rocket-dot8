# TODOs
# change the way top and bottom routing layers are set
#**WARN: (IMPPSP-1003):  Found use of 'setRouteMode -earlyGlobalMaxRouteLayer'. This will continue to work in this release; however, it is recommended to use 'setDesignMode -topRoutingLayer' instead.
#**WARN: (IMPPSP-1003):  Found use of 'setRouteMode -earlyGlobalMinRouteLayer'. This will continue to work in this release; however, it is recommended to use 'setDesignMode -bottomRoutingLayer' instead.
#**WARN: (IMPPSP-1003):  Found use of 'setRouteMode -earlyGlobalMinRouteLayer'. This will continue to work in this release; however, it is recommended to use 'setDesignMode -bottomRoutingLayer' instead.
#**WARN: (IMPPSP-1003):  Found use of 'setRouteMode -earlyGlobalMaxRouteLayer'. This will continue to work in this release; however, it is recommended to use 'setDesignMode -topRoutingLayer' instead


oo::class create APRDriver {
    # used for output file naming, you can call this anything
    variable PDK_NAME
    # path to the generic_flow scripts
    variable FLOW_PATH
    # desired path to outputs
    variable RESULTS_PATH
    # object of type PDKFiles containing timing and layout information for standard cells and PDK 
    variable PDK_FILES
    # defines APR specific clock parameters
    variable CLOCK_SPECS
    # path to post synthesis netlist(s)
    variable VNETLISTS_PATHS
    # path of post synthesis SDC file(s)
    variable SDC_FILE_PATHS
    # name of the module to APR
    variable TOP_LEVEL_NAME
    # desired width and height of block
    variable X_AND_Y_DIMS
    # list of GlobalPowerGroundNetDefinition type defining all power and ground nets in the chip
    variable POWER_GROUND_NET_DEFINITIONS
    variable power_net_names; # determined from the POWER_GROUND_NET_DEFINITIONS
    variable ground_net_names; # determined from the POWER_GROUND_NET_DEFINITIONS

    # pin options
    variable IO_definition
    variable IO_definition_type ; # determined from the type of object passed for IO_definition
    variable IO_is_flipchip ; # boolean
    variable allowed_TopIOspec_types ; # hardcoded in the constructor
    variable flipchip_TopIOspec_types ; # hardcoded in the constructor
    
    # floorplan offsets. list of two numbers.
    # First offset of die boundary to IO boundary. Second IO boundary to core boundary 
    variable floorplan_offsets

    # routing
    variable MAX_ROUTING_LAYER
    variable MIN_ROUTING_LAYER
    variable PDK_DEFAULT_CELLS

    # libs / lefs defined for SRAMs and other custom macros
    variable CUSTOM_LIBS
    variable CUSTOM_LEFS

    # internal variables
    variable mmmcview_write_path
    # where reports are written
    variable reports_path
    # where detailed optimization files are written
    variable optimization_and_aux_reports_path
    # where .enc db save files are written
    variable db_progress_saves_path
    variable analysis_view_setup_name
    variable analysis_view_hold_name
    # dont touch internal control logic
    variable internal_logic_verify_flow_order
    variable verify_idx2str
    variable verify_str2idx
    variable verify_order_list

    constructor {
        pdk_name
        flow_path
        results_path
        pdk_files
        clock_specs
        vnetlists_paths
        sdc_file_paths
        top_level_name
        x_and_y_dims
        pwrgnd_net_definitions
        IO_definition_
        floorplanoffsets
        max_routing_layer
        min_routing_layer
        pdk_default_cells
        {custom_lefs {}}
        {internal_logic_verify_flow_order_ {false}}
    } {
        set PDK_NAME $pdk_name
        set FLOW_PATH [validate_directory_exists $flow_path]
        set mmmcview_write_path [file join $FLOW_PATH mmmc_view_${PDK_NAME}.tcl]
        # RESULTS_PATH: directory path. Create it if it does not exist.
        if {$results_path eq ""} {
            error "results_path must be a non-empty directory path"
        }
        if {![file exists $results_path]} {
            file mkdir $results_path
        }
        set RESULTS_PATH [file normalize $results_path]
        # create reports and other output paths
        set reports_path [file join $RESULTS_PATH reports]
        if {![file exists $reports_path]} {
            file mkdir $reports_path
        }
        set optimization_and_aux_reports_path [file join $reports_path optimization_and_other_reports]
        if {![file exists $optimization_and_aux_reports_path]} {
            file mkdir $optimization_and_aux_reports_path
        }
        set db_progress_saves_path [file join $results_path dbsave]
        if {![file exists $db_progress_saves_path]} {
            file mkdir $db_progress_saves_path
        }
        #
        validate_objects_type PDKFiles $pdk_files
        set PDK_FILES $pdk_files 
        #
        # CLOCK_SPECS: required ClockSpecCstm object or list of ClockSpecCstm objects.
        validate_objects_type ClockSpecCstm $clock_specs
        set CLOCK_SPECS $clock_specs
        #
        # VNETLISTS_PATHS: required path or list of paths to .v files
        set VNETLISTS_PATHS [validate_regular_files $vnetlists_paths ".v"]
        # SDC_FILE_PATHS: required path or list of paths to .sdc files corresponding to .v files
        set SDC_FILE_PATHS [validate_regular_files $sdc_file_paths ".sdc"]
        #
        # TOP_LEVEL_NAME: only check that it is non-empty.
        if {$top_level_name eq ""} {
            error "top_level_name must be non-empty"
        }
        set TOP_LEVEL_NAME $top_level_name
        #
        # X_AND_Y_DIMS: required list containing exactly two positive numbers.
        if {[llength $x_and_y_dims] != 2} {
            error "x_and_y_dims must be a list containing exactly 2 elements"
        }
        foreach dim $x_and_y_dims {
            if {![string is double -strict $dim] || $dim <= 0} {
                error "x_and_y_dims elements must both be positive numbers. Got: $x_and_y_dims"
            }
        }
        set X_AND_Y_DIMS $x_and_y_dims
        #
        # POWER_GROUND_NET_DEFINITIONS: must be a list of GlobalPowerGroundNetDefinition type
        validate_objects_type GlobalPowerGroundNetDefinition $pwrgnd_net_definitions
        set POWER_GROUND_NET_DEFINITIONS $pwrgnd_net_definitions
        set pg_net_list_temp [GlobalPowerGroundNetDefinition get_and_verify_net_names $POWER_GROUND_NET_DEFINITIONS]
        set ground_net_names [lindex $pg_net_list_temp 0]
        set power_net_names [lindex $pg_net_list_temp 1]
        if {[llength $ground_net_names] < 1 || [llength $power_net_names] < 1} {
            error "design must include at least one power net and at least one ground net. Got powernets=$power_net_names and groundnets=$ground_net_names"
        }
        #
        # pin options
        # pin types
        set allowed_TopIOspec_types [list TypicalWirebond_TopIOSpec AreaIOFlow_TopIOSpec SiPBumpFlow_TopIOSpec PeripheralIOFlow_TopIOSpec]
        set flipchip_TopIOspec_types [list AreaIOFlow_TopIOSpec SiPBumpFlow_TopIOSpec PeripheralIOFlow_TopIOSpec]
        # parse pin options
        set IO_definition $IO_definition_
        set IO_definition_type [is_valid_object_types $allowed_TopIOspec_types $IO_definition]
        set IO_is_flipchip [validate_boolean [expr {$IO_definition_type in $flipchip_TopIOspec_types}]]
        if {$IO_definition_type eq "false"} {
            validate_objects_type SimplePinSpec $IO_definition
            set IO_definition_type SimplePinSpec
        }
        lappend allowed_TopIOspec_types SimplePinSpec
        # floorplan offsets
        set floorplan_offsets [validate_numbers $floorplanoffsets]
        if {[llength $floorplan_offsets] != 2} {
            error "expecting exactly 2 numbers in floorplanoffsets"
        }
        #
        # routing
        set MAX_ROUTING_LAYER $max_routing_layer
        set MIN_ROUTING_LAYER $min_routing_layer
        #
        # pdk cells to use
        validate_objects_type PDKDefaultPhysicalCells $pdk_default_cells
        set PDK_DEFAULT_CELLS $pdk_default_cells
        #
        # CUSTOM_LEFS: optional path or list of paths to .lef files.
        set CUSTOM_LEFS {}
        if {[llength $custom_lefs] > 0} {
            set CUSTOM_LEFS [validate_regular_files $custom_lefs [list .lef .vclef]]
        }

        # internal control logic dont touch
        set verify_idx2str [dict create 0 init 1 floorplan 2 power 3 place 4 cts 5 route 6 fix 7 output]
        set verify_str2idx [dict create]
        dict for {key value} $verify_idx2str {
            dict set verify_str2idx $value $key
        }
        set verify_order_list {}
        set internal_logic_verify_flow_order [validate_boolean $internal_logic_verify_flow_order_]
    }

    # Innovus sometimes prints important error info without causing a tcl exception
    # there are only detectable by quering innovus using report_message
    # I use this method to query the number of errors before and after running a command
    # if the number of errors (or warnings or all) increased, then I know there was an issue 
    method _get_num_errors {{sensitivity_type {errors}}} {
        # query innovus messages
        set sensitivity_type [validate_literal $sensitivity_type [list errors warnings all]]
        set message_type_set [report_message -${sensitivity_type} -count]
        # count the number of messages
        set number_of_reports 0
        foreach message_report $message_type_set {
            set message_report_list [split $message_report " "]
            set message_quantity [lindex $message_report_list 1]
            incr number_of_reports $message_quantity
        }
        return $number_of_reports
    }

    # these two methods work together to ensure users never run the flow out of order
    method _verify_order {stepname_in} {
        if {$internal_logic_verify_flow_order} {
            # check that stepname_in is a valid key if not error
            if {![dict exists $verify_str2idx $stepname_in]} {
                error "Invalid step '$stepname_in'. Valid keys are: [dict keys $verify_str2idx]"
            }
            set idxin [dict get $verify_str2idx $stepname_in]
            # check that all values with lower numbers exist in verify_order_list variable
            set missing {}
            for {set i 0} {$i < $idxin} {incr i} {
                set stage [dict get $verify_idx2str $i]
                if {$stage ni $verify_order_list} {
                    lappend missing $stage
                }
            }
            # produce an error if missing anything
            if {[llength $missing] != 0} {
                error "ran flow incorrectly. Missing the following steps $missing"
            }
        }
    }
    method _append_to_verify_order {stepname_in} {
        if {$internal_logic_verify_flow_order} {
            # check that stepname_in is a valid key if not error
            if {![dict exists $verify_str2idx $stepname_in]} {
                error "Invalid step '$stepname_in'. Valid keys are: [dict keys $verify_str2idx]"
            }
            lappend verify_order_list $stepname_in
            # verifying after appending implies order was valid before and after appending
            my _verify_order $stepname_in
        }
    }
    
    # file is called save_[stepname].enc
    # saved in results under a subdirectory
    method save_design { stepname } {
        saveDesign ${db_progress_saves_path}/save_$stepname.enc
    }

    method run_init {
        {uniquify_design {DO_NOT_UNIQUIFY_DESIGN}}
    } {
        # explicitly use the global namespace to configure init
        set ::defHierChar {/}
        set ::init_design_netlisttype {Verilog}
        # TODO consider replacing with a proper solution.
        # newer versions of innovus fail if you have a dont touch module in your netlist that you instantiate several times (which is not hierarchically APRd), so you need to uniquify
        set uniquify_design [validate_literal $uniquify_design [list UNIQUIFY_DESIGN DO_NOT_UNIQUIFY_DESIGN]]
        if {$uniquify_design eq "UNIQUIFY_DESIGN"} {
            set ::init_design_uniquify 1
        }
        #
        set ::init_verilog $VNETLISTS_PATHS
        set ::init_top_cell $TOP_LEVEL_NAME
        # power and gnd pins
        puts "initializing power nets \"$power_net_names\" and ground nets \"$ground_net_names\""
        set ::init_pwr_net $power_net_names
        set ::init_gnd_net $ground_net_names
        # write mmmc view file
        $PDK_FILES write_mmmc_view $mmmcview_write_path $SDC_FILE_PATHS
        set ::init_mmmc_file $mmmcview_write_path
        # lefs
        set ::init_lef_file [concat [$PDK_FILES get_lefs] $CUSTOM_LEFS]
        #
        init_design
        checkDesign -all
        # internal use
        set analysis_view_names [$PDK_FILES get_analysis_view_names]
        set analysis_view_setup_name [lindex $analysis_view_names 0]
        set analysis_view_hold_name [lindex $analysis_view_names 1]
        # internal control logic
        my _append_to_verify_order init
    }

    # It is up to you how you want to set quit_sensitivity
    # I recommend setting to "errors" because you will almost certainly get warnings (even if your design is correct) when you run the first time
    # for example, you may not have placed all instances which might trigger a warning about some commands
    method _connect_global_nets {{quit_sensitivity {errors}}} {
        foreach pwrgnd_net_definition $POWER_GROUND_NET_DEFINITIONS {
            set globalnetconn_cmd [$pwrgnd_net_definition get_globalNetConnectcmd]
            puts "executing globalnetconnect command \"$globalnetconn_cmd\""
            set num_messages_before [my _get_num_errors $quit_sensitivity]
            {*}$globalnetconn_cmd
            set num_messages_after [my _get_num_errors $quit_sensitivity]
            if {$num_messages_before < $num_messages_after} {
                error "APRDriver _connect_global_nets, some error or warning occured during globalNetConnect. Either fix or suppress the message (or comment this error line if you are very confident)"
            }
        }
    }

    # interpret IO_definition based on its Class type
    method run_floorplan { {macro_place_specs {}} } {
        # internal control logic
        my _verify_order floorplan
        #
        set totalX [lindex $X_AND_Y_DIMS 0]
        set totalY [lindex $X_AND_Y_DIMS 1]
        # IO box
        set Die2IO_Offset [lindex $floorplan_offsets 0]
        set IOBoxXMax [expr $totalX - $Die2IO_Offset]
        set IOBoxYMax [expr $totalY - $Die2IO_Offset]
        # Core box
        set IO2Core_Offset [lindex $floorplan_offsets 1]
        set CoreBoxXMin [expr $Die2IO_Offset + $IO2Core_Offset]
        set CoreBoxYmin [expr $Die2IO_Offset + $IO2Core_Offset]
        set CoreBoxXMax [expr $IOBoxXMax - $IO2Core_Offset]
        set CoreBoxYMax [expr $IOBoxYMax - $IO2Core_Offset]
        #floorPlan -noSnapToGrid -s $coreX $coreY $loffset $boffset $roffset $toffset
        # to size to IO box
        #floorPlan -s $coreX $coreY $loffset $boffset $roffset $toffset
        floorPlan -coreMarginsBy die -d $totalX $totalY $CoreBoxXMin $CoreBoxXMin $CoreBoxXMin $CoreBoxXMin
        # the most explicity way you can set the size is specifying bounding box
        # e.g. floorPlan -b {0 0 2000 2000 200 200 1800 1800 400 400 1600 1600}
        # makes the die 2000x2000um, the IO box 1600x1600 with lower left corner 200,200, and core box 1200x1200 with lower left corner at 400,400
        set DieBox [list 0 0 $totalX $totalY]
        set IOBox [list $Die2IO_Offset $Die2IO_Offset $IOBoxXMax $IOBoxYMax]
        set CoreBox [list $CoreBoxXMin $CoreBoxYmin $CoreBoxXMax $CoreBoxYMax]
        puts "creating floorplan with the bounding boxes"
        puts "DieBox $DieBox"
        puts "IOBox $IOBox"
        puts "CoreBox $CoreBox"
        #floorplan -b [concat $DieBox $IOBox $CoreBox]
        # snap floorplan to grid
        snapFPlan -all
        #checkFPlan
        
        #######################################################################
        ############################# Place Macros ############################
        #######################################################################
        # place macros if user manually specified locations
        foreach macro_spec $macro_place_specs {
            set macro_name [$macro_spec get_instance_name]
            placeInstance $macro_name [$macro_spec get_xlocation] [$macro_spec get_ylocation] [$macro_spec get_orientation] -fixed
            puts "APRDriver run_floorplan, placed macro \"$macro_name\""
            #placeInstance $macro_name [$macro_spec get_xlocation] [$macro_spec get_ylocation] [$macro_spec get_orientation] -softFixed
            if { [$macro_spec add_halo] } {
                if {[$macro_spec get_halo_is_list]} {
                    set extra_space [$macro_spec get_halo_size]
                    set extra_spaceL [lindex $extra_space 0]
                    set extra_spaceB [lindex $extra_space 1]
                    set extra_spaceR [lindex $extra_space 2]
                    set extra_spaceT [lindex $extra_space 3]
                } else {
                    set extra_spaceL [$macro_spec get_halo_size]
                    set extra_spaceB [$macro_spec get_halo_size]
                    set extra_spaceR [$macro_spec get_halo_size]
                    set extra_spaceT [$macro_spec get_halo_size]
                }
                addHaloToBlock $extra_spaceL $extra_spaceB $extra_spaceR $extra_spaceT $macro_name
                puts "APRDriver run_floorplan, added halo to block \"$macro_name\""
            }
        }
        checkPlace

        #######################################################################
        ############################# Read IO Spec ############################
        #######################################################################
        # there are 2 parts and globalnets are defined in between
        # For wirebond and flipchip flows, this is where bumps and IO cells are placed (first) and bumps are assigned to IO cells (second)
        # for SimplePinSpec, signal pins are placed
        
        # First part, place bumps, place IO cells, etc
        if {$IO_definition_type eq "SimplePinSpec"} {
            puts "Using SimplePinSpec flow"
        } elseif {$IO_definition_type eq "TypicalWirebond_TopIOSpec"} {
            error "Basic wirebond flow is not yet supported"
        } elseif {$IO_definition_type eq "AreaIOFlow_TopIOSpec"} {
            error "AreaIOFlow is not yet supported"
        } elseif {$IO_definition_type eq "SiPBumpFlow_TopIOSpec"} {
            error "SiPBumpFlow is not yet supported" 
        } elseif {$IO_definition_type eq "PeripheralIOFlow_TopIOSpec"} {
            $IO_definition place_peripheral_io_and_bumps [file join $FLOW_PATH autogenerated_io_assignment.io]
        } else {
            error "unknown IO definition type $IO_definition_type"
        }

        # define power/ground net connections
        clearGlobalNets
        my _connect_global_nets
        # add IO filler if the user specified IO fill cells
        # I do this here because it must be run after globalNetConnect
        if {[$PDK_DEFAULT_CELLS has_perimeter_io_fill_cells]} {
            if {$IO_definition_type eq "SimplePinSpec" || $IO_definition_type eq "AreaIOFlow_TopIOSpec"} {
                error "APRDriver, you specified IO fill cells with pdk default cells, but you do not need these for the io type \"$IO_definition_type\". Do not specify fill cells for this IO type."
            }
            addIoFiller -cell [$PDK_DEFAULT_CELLS get_perimeter_io_fill_cells] -prefix autoplaced_IO_filler_
        }
        # this command (re)applies the defined globalnetconnections
        # I run this after IO filler so that it can connect the pins of the IO filler to the global nets
        applyGlobalNets

        # Second part
        # Flip chip assign IO cells to bumps
        # simple pin spec runs flow
        if {$IO_definition_type eq "SimplePinSpec"} {
            setPinAssignMode -pinEditInBatch true
            # run all editPin commands
            foreach pinspec $IO_definition {
                set pinspec_editcmd [$pinspec get_editPin_cmd]
                {*}$pinspec_editcmd 
            }
            setPinAssignMode -pinEditInBatch false
        } elseif {$IO_definition_type eq "TypicalWirebond_TopIOSpec"} {
            error "Basic wirebond flow is not yet supported"
        } elseif {$IO_definition_type eq "AreaIOFlow_TopIOSpec"} {
            error "AreaIOFlow is not yet supported"
        } elseif {$IO_definition_type eq "SiPBumpFlow_TopIOSpec"} {
            error "SiPBumpFlow is not yet supported"
        } elseif {$IO_definition_type eq "PeripheralIOFlow_TopIOSpec"} {
            # apply user settings and assign signal bumps
            $IO_definition assign_bumps_to_peripheral_io
            # assign power/ground bumps
            set power_ground_nets_with_offchip_sources [GlobalPowerGroundNetDefinition return_offchip_nets $POWER_GROUND_NET_DEFINITIONS]
            if {[llength $power_ground_nets_with_offchip_sources] == 0} {
                error "APRDriver run_floorplan, You did not specify any offchip power or ground sources for your chip. Are you sure your chip works? If so you can ignore this error by commenting it out"
            }
            puts "APRDriver run_floorplan, assigning power ground bumps for $power_ground_nets_with_offchip_sources"
            set bump_assign_type [$IO_definition get_PG_bump_assignment_type]
            if {$bump_assign_type eq "AUTO_ALTERNATING_ROWS_PG_ASSIGN"} {
                #-connectType iopin
                assignPGBumps -nets ${power_ground_nets_with_offchip_sources} -H
            } elseif {$bump_assign_type eq "AUTO_ALTERNATING_COLUMNS_PG_ASSIGN"} {
                assignPGBumps -nets ${power_ground_nets_with_offchip_sources} -V
            } elseif {$bump_assign_type eq "AUTO_CHECKERBOARD_PG_ASSIGN"} {
                assignPGBumps -nets ${power_ground_nets_with_offchip_sources} -checkerboard
            } else {
                puts "APRDriver run_floorplan, did not auto assign any power ground bumps because you specified manual assignment."
            }
        } else {
            error "unknown IO definition type $IO_definition_type"
        }
        
        # internal control logic
        my _append_to_verify_order floorplan
    }
    
    # route power
    method run_power {
        pwr_ring_specs
        stdcell_track_spec
        pwr_stripe_specs
    } {
        # internal control logic
        my _verify_order power
        # error checking
        if {$IO_definition_type eq "PeripheralIOFlow_TopIOSpec" || $IO_definition_type eq "TypicalWirebond_TopIOSpec"} {
            # create a list of all PG net names
            set defined_pg_netnames [GlobalPowerGroundNetDefinition return_all_nets $POWER_GROUND_NET_DEFINITIONS] 
            # check the core mesh connection specs
            set core_mesh_connection_specs [$IO_definition get_core_mesh_connection_specs]
            set nets_with_core_mesh_specs [list]
            foreach core_mesh_spec $core_mesh_connection_specs {
                lappend nets_with_core_mesh_specs [$core_mesh_spec get_net_name]
                $core_mesh_spec validate_net_is_a_globalPGnet $defined_pg_netnames
                $core_mesh_spec validate_pad_pin_and_route_layers
            }
            set nets_with_core_mesh_specs [lsort -unique $nets_with_core_mesh_specs]
            # check that all defined PG nets have at least one core mesh connection spec
            if {[llength $nets_with_core_mesh_specs] == [llength $defined_pg_netnames] && [lrange $nets_with_core_mesh_specs 0 end] eq [lrange $defined_pg_netnames 0 end]} {
                puts "verified all IOPowerCell2CorePowerMeshSpec"
            } else {
                error "Not all defined PG nets have at least one corresponding IOPowerCell2CorePowerMeshSpec. For defined PG nets that you do not want to connect to core, create a IOPowerCell2CorePowerMeshSpec with DO_NOT_CONNECT_TO_MESH"
            }
        }

        # globalNetConnect is ran during floorplaning

        # add core rings. Empty list is allowed (thin abut strips: follow-pins only).
        if {[llength $pwr_ring_specs] > 0} {
            validate_objects_type PowerRingSpec $pwr_ring_specs
            foreach pwr_ring_spec $pwr_ring_specs {
                set coreSupplies [concat [$pwr_ring_spec get_vdd_name] [$pwr_ring_spec get_gnd_name]]
                set TBmet [$pwr_ring_spec get_TBmet]
                set LRmet [$pwr_ring_spec get_LRmet]
                set ringwidth [$pwr_ring_spec get_width]
                set ringspacing [$pwr_ring_spec get_spacing]
                # follow io flag creates rings abutting to the boundary
                #addRing -type core_rings -around default_power_domain -follow io -nets ${coreSupplies} -center 1 -width $ringwidth -spacing $ringspacing -layer "top $TBmet bottom $TBmet left $LRmet right $LRmet" -rectangle 1
                #addRing -type core_rings -around user_defined -nets ${coreSupplies} -center 1 -width $ringwidth -spacing $ringspacing -layer "top $TBmet bottom $TBmet left $LRmet right $LRmet" -rectangle 1
                addRing -type core_rings -around default_power_domain -nets ${coreSupplies} -center 0 -width $ringwidth -spacing $ringspacing -layer "top $TBmet bottom $TBmet left $LRmet right $LRmet" -rectangle 1
            }
        }
        #
        # stripes (optional; supervisor abut strip leaves this empty)
        if {[llength $pwr_stripe_specs] > 0} {
            validate_objects_type PowerStripeSpec $pwr_stripe_specs
            foreach pwr_stripe_spec $pwr_stripe_specs {
                setAddStripeMode -stacked_via_bottom_layer [$pwr_stripe_spec stacked_via_bottom_layer]
                setAddStripeMode -stacked_via_top_layer    [$pwr_stripe_spec stacked_via_top_layer]
                # rocket-dot8 addition: an optional absolute start for the
                # first set (see PowerStripeSpec start); none = as before.
                set stripe_start_args {}
                if {[$pwr_stripe_spec start] ne ""} {
                    set stripe_start_args [list -start [$pwr_stripe_spec start]]
                }
                addStripe \
                    -nets      [$pwr_stripe_spec stripe_set_netnames] \
                    -direction [$pwr_stripe_spec direction]           \
                    -layer     [$pwr_stripe_spec layer]               \
                    -width     [$pwr_stripe_spec width]               \
                    -spacing   [$pwr_stripe_spec spacing]             \
                    -set_to_set_distance [$pwr_stripe_spec set_to_set_distance] \
                    {*}$stripe_start_args
            }
        }
        
        ## power grid tracks for standard cells
        validate_objects_type StdCellPowerTrackSpec $stdcell_track_spec true
        set supplies [concat [$stdcell_track_spec pwr_net_name] [$stdcell_track_spec gnd_net_name]]
        set layerchangeregion [$stdcell_track_spec layer_change_region] ; # TODO respect this option
        set covtopmet [$stdcell_track_spec cross_over_via_topmet]       ; # TODO respect this option  
        # use blockPinLayerRange to prevent connecting to the RDL layer (for flipchip you usually dont want bumps connecting to power mesh in random places)
        ##sroute -nets $supplies -allowJogging 1 -blockPin useLef -connect {corePin} -crossoverViaLayerRange {1 $top_most_stripe_layer} -layerChangeRange {1 $top_most_stripe_layer}
        # A ringless block must target its stripes, not a nonexistent ring.
        # The stripes may have been placed by the caller before run_power
        # (supervisor: do_supervisor_m3_straps places each M3 pair itself),
        # so "no rings" alone selects the stripe target.
        if {[llength $pwr_ring_specs] == 0} {
            sroute -nets $supplies -allowJogging 0 -connect {corePin} \
                -corePinTarget {stripe} -layerChangeRange $layerchangeregion \
                -crossoverViaLayerRange [list [lindex $layerchangeregion 0] $covtopmet]
        } else {
            sroute -nets $supplies -allowJogging 0 -connect {corePin} -corePinTarget {ring}
        }

        # flipchip routing from bumps to IO cells
        if {$IO_is_flipchip} {
            if {$IO_definition_type eq "AreaIOFlow_TopIOSpec"} {
                error "area io flow is not yet supported"
                setFlipChipMode -connect_bump_to_bump true
                #fcroute -type signal -designStyle aio
                # fcroute with power type can connect PG bumps to rings or stripes directly (without going to peripheral IO cells first). TODO consider for areaIOflow
                #fcroute -type power
            } elseif {$IO_definition_type eq "PeripheralIOFlow_TopIOSpec"} {
                # connects power/ground cell to peripheral IO
                setFlipChipMode -connectPowerCellToBump true
                # allow not 1:1 bump:IOcell routing, and connecting groups of pads on the same net serially
                setFlipChipMode -multi_pad_routing_style star;#setFlipChipMode -multi_pad_routing_style serial
                setFlipChipMode -honor_bump_connect_target_constraint true
                setFlipChipMode -multipleConnection multiPadsToBump -ignore_pad_type_check false
                # requires newer version of innovus
                #setFlipChipMode -multipleConnection multiBumpsToMultiPads -merge_nearby_pin true ; # with multiBumpToMultiPads you must use serial routing and specify sharepairs
                # If you want mesh style PG bumps
                #setFlipChipMode -route_pg_style mesh
                # Innovus should be smart enough to know if this is legal. If you have issues with innovus placing underbump vias, enable this option
                #setFlipChipMode -prevent_via_under_bump true
                # write the constraint file
                set constraint_file_path [file join $FLOW_PATH autogenerated_bump2pad_routing.constraint]
                $IO_definition write_bump2IO_routing_constraint_file $constraint_file_path $POWER_GROUND_NET_DEFINITIONS
                # run fcroute. enabling doubleBendRoute allows fcroute to use more complicated routing shape which may help.
                # Specifying minEscapeDistance discourages fcroute from routing over (and thereby blocking) the connection points of the peripheral IO cells (so bump to pad routes do not block each other)
                ##fcroute -msgRate 1 -type signal -designStyle pio -doubleBendRoute -constraintFile $constraint_file_path ;# also connects power bumps to IO cells
            } else {
                error "flipchip routing for $IO_definition_type flow has not yet been implemented"
            }
        }
        
        # route peripheral IO cells to power mesh (for wirebond and peripheral IO flow)
        # also connect peripheral ring (requires the LEF file to contain SHAPE FEEDTHROUGH or ABUTMENT on pins)
        if {$IO_definition_type eq "PeripheralIOFlow_TopIOSpec" || $IO_definition_type eq "TypicalWirebond_TopIOSpec"} {
            sroute -connect padRing
            #
            foreach core_mesh_connection_spec [$IO_definition get_core_mesh_connection_specs] {
                if {[$core_mesh_connection_spec is_connected_to_power_mesh]} {
                    set instace_wildcard [$core_mesh_connection_spec get_inst_wildcard]
                    set instance_list [get_db [get_db insts ${instace_wildcard}] .name]
                    set pin_layers [$core_mesh_connection_spec get_pin_layers]
                    set pad_connect_routing_layers [$core_mesh_connection_spec get_routing_layers]
                    # -allowJogging 0 to disable APR from unusual routes that cause DRC violations
                    sroute -connect padPin -corePinCheckStdcellGeoms -nets [$core_mesh_connection_spec get_net_name] -inst ${instance_list} -padPinLayerRange ${pin_layers} -layerChangeRange ${pad_connect_routing_layers} -crossoverViaLayerRange ${pad_connect_routing_layers} -allowJogging 0
                }
            }
            #sroute -connect padPin -blockPin {all} -allowJogging 1 -nets [$pwrgnd_net_definition get_net_name]
        }

        # internal control logic
        my _append_to_verify_order power
    }

    # dont need to specify welltapinterval if your technology doesnt use it
    # if that is the case you can set it to anything
    method run_place {
        process_node_nm
        {welltapinterval {}}
        {max_place_density {0.5}}
        {setup_target_slack {0.05}}
        {hold_target_slack {0.05}}
        {skip_routing_netnames {}}
        {optimize_aggressive {true}}
    } {
        # internal control logic
        my _verify_order place
        #
        set optimize_aggressive [validate_boolean $optimize_aggressive]
        if {$optimize_aggressive} {
            setDesignMode -process $process_node_nm -flowEffort extreme
        } else {
            setDesignMode -process $process_node_nm
        }
        # may want to not route some nets
        if {[llength $skip_routing_netnames] > 0} {
            foreach dont_route_net $skip_routing_netnames {
                setAttribute -net $dont_route_net -skip_routing true
            }
        }
        #
        # options
        set setup_target_slack [validate_is_number $setup_target_slack true]
        set hold_target_slack [validate_is_number $hold_target_slack true]
        setOptMode -verbose true \
            -fixFanoutLoad true \
            -restruct false \
            -allEndPoints true \
            -effort high \
			-setupTargetSlack $setup_target_slack \
            -holdTargetSlack $hold_target_slack \
            -honorFence true
        setTrialRouteMode -maxRouteLayer $MAX_ROUTING_LAYER -minRouteLayer $MIN_ROUTING_LAYER
        # maybe needed for async interfaces
        setOptMode -enableDataToDataChecks true
        set max_place_density [validate_is_number $max_place_density true]
        setPlaceMode -clkGateAware true
        setPlaceMode -congEffort high
        setPlaceMode -timingDriven true -maxDensity $max_place_density
        #
        # this is an OK time to add endcaps
        if {[$PDK_DEFAULT_CELLS has_boundary_cells]} {
            # if boundary_tap is true (in the end cap mode), this will also return a set_well_tap_mode that must be executed
            set endcap_andcondwelltap_mode_cmds [$PDK_DEFAULT_CELLS get_boundary_cells_config_cmds]
            foreach cfgcmd $endcap_andcondwelltap_mode_cmds {
                {*}$cfgcmd
            }
            # addEndCap is always called after floorplan is done and before addWellTap
            # optionally use -coreBoundaryOnly flag so that end-cap dont get placed where site rows are obstructed by blockages
            addEndCap -prefix ENDCAP
        }
        # add well tap
        if {[$PDK_DEFAULT_CELLS has_tap_cells]} {
            addWellTap -cell [$PDK_DEFAULT_CELLS get_tap_cells] -prefix WELLTAPC -cellInterval [validate_is_number $welltapinterval true]
        }
        #
        # run
        timeDesign -prePlace
        place_opt_design -out_dir ${RESULTS_PATH}/${TOP_LEVEL_NAME}_placed_res
        congRepair ; # Relieves congestion. mostly used after place_design, but sometimes can be used after pre CTS optimization
        # Add Tie-High and Tie-Low Cells. Don't need if Synthesis result has them.
        addTieHiLo -cell [$PDK_DEFAULT_CELLS get_tie_cells]
        setDrawView place
        #
        # connect newly placed std cells to power
        my _connect_global_nets

        # internal control logic
        my _append_to_verify_order place
    }

    # effort must be one of high or medium
    # preferred layers should be passed as list with 2 elements, bottom layer and top layer
    method run_cts {
        clk_top_preferred_layers
        clk_trunk_preferred_layers
        clk_leaf_preferred_layers
        {ccopt_effort {high}}
    } {
        assert_is_layer_pair $clk_top_preferred_layers
        assert_is_layer_pair $clk_trunk_preferred_layers
        assert_is_layer_pair $clk_leaf_preferred_layers
        # internal control logic
        my _verify_order cts
        #
        setTrialRouteMode -maxRouteLayer $MAX_ROUTING_LAYER -minRouteLayer $MIN_ROUTING_LAYER
        setAnalysisMode -cppr both -analysisType onChipVariation
        setExtractRCMode -engine preRoute
        extractRC
        # ccopt clock route types: preferred layers only.
        # rocket-dot8 change: the double-spacing rule (R_CTS_1W2S) and the VSS
        # shielding are gone. This flow never exercised them before (its
        # clock_opt_design built no tree, see below); the first run with a
        # real clock tree left 29 routing DRC errors on the clock wires
        # (M5 span-length spacing, VIA2 enclosure, colour, end-of-line) that
        # the repair passes could not clear. The clock now routes with the
        # same rules as every other net, on its preferred layers.
        create_route_type -name clk_top_rule   -top_preferred_layer [lindex $clk_top_preferred_layers 1]   -bottom_preferred_layer [lindex $clk_top_preferred_layers 0]
        create_route_type -name clk_trunk_rule -top_preferred_layer [lindex $clk_trunk_preferred_layers 1] -bottom_preferred_layer [lindex $clk_trunk_preferred_layers 0]
        create_route_type -name clk_leaf_rule  -top_preferred_layer [lindex $clk_leaf_preferred_layers 1]  -bottom_preferred_layer [lindex $clk_leaf_preferred_layers 0]
        # ccopt options
        set_ccopt_mode -cts_opt_priority insertion_delay \
                -cts_opt_type full \
                -cts_target_nonleaf_slew [$CLOCK_SPECS get_slew] \
                -cts_target_skew [$CLOCK_SPECS get_skew] \
                -route_top_top_preferred_layer $MAX_ROUTING_LAYER \
                -route_top_bottom_preferred_layer $MIN_ROUTING_LAYER
        set_ccopt_property target_insertion_delay [$CLOCK_SPECS get_insertion_delay]
        set_ccopt_property use_inverters [$CLOCK_SPECS get_use_clk_inverter]
        set_ccopt_property target_max_trans [$CLOCK_SPECS get_max_transition]
        set_ccopt_property cts_merge_clock_gates true
        if {[$CLOCK_SPECS get_use_clk_inverter]} {
            if {[llength [$CLOCK_SPECS get_clk_inverter_cells]] > 0} {
                set_ccopt_property inverter_cells [$CLOCK_SPECS get_clk_inverter_cells]
            }
        }
        if {[$CLOCK_SPECS has_buffer_cells]} {
            if {[llength [$CLOCK_SPECS get_clk_buffer_cells]] > 0} {
                set_ccopt_property buffer_cells [$CLOCK_SPECS get_clk_buffer_cells]
            }
        }
        set_ccopt_property -net_type top    route_type clk_top_rule
        set_ccopt_property -net_type trunk  route_type clk_trunk_rule
        set_ccopt_property -net_type leaf   route_type clk_leaf_rule
        set ccopt_effort [validate_literal $ccopt_effort [list high medium]]
        set_ccopt_effort -$ccopt_effort
        # this is an automatic feature in some (newer) versions of innovus
        # ccopt spec
        create_ccopt_clock_tree_spec -file ccopt.spec
        source ccopt.spec
        #
        # run CTS
        #clock_opt_design -out_dir ${RESULTS_PATH}/${TOP_LEVEL_NAME}_cts_res
        # rocket-dot8 change: ccopt_design, not clock_opt_design. In Innovus
        # 21.14 clock_opt_design only prints "Warning: clock_opt_design
        # requires beta feature innovusClockOptFlow enabled." and builds no
        # clock tree (rocket-dot8 runs of 2026-11-06: 0 clock buffers, the
        # clock port driving all 70 flip-flops). ccopt_design is that
        # release's CCOpt command; it reads the ccopt.spec sourced above.
        ccopt_design
        report_ccopt_clock_trees -file ${optimization_and_aux_reports_path}/post_ccopt.rpt -histograms -list_special_pins -no_invalidate
        #
        # Post-CTS Optimization
        setOptMode -addInst true
        optDesign -postCTS -outDir ${optimization_and_aux_reports_path}/${TOP_LEVEL_NAME}_cts_0
        #
        # More Post-CTS Optimization targeting hold specifically
        # only enable allow setup degrade if you are having hold issues.
        # Remember, setup can be 'fixed' by running a slower clock but hold will kill your chip!
        #setOptMode -fixHoldAllowSetupTnsDegrade true
        optDesign -postCTS -hold  -outDir ${optimization_and_aux_reports_path}/${TOP_LEVEL_NAME}_cts_0_hold
        timeDesign -postCTS
        timeDesign -postCTS -hold
        report_ccopt_skew_groups > ${optimization_and_aux_reports_path}/post_opt_cts_skewgroups.rpt
        #
        optDesign -postCTS -incr -outDir ${optimization_and_aux_reports_path}/${TOP_LEVEL_NAME}_cts_1
        optDesign -postCTS -hold -incr -outDir ${optimization_and_aux_reports_path}/${TOP_LEVEL_NAME}_cts_1_hold
        #
        # internal control logic
        my _append_to_verify_order cts
    }

    method run_route {
        {signoff_optimization {false}}
        {signoff_optimization_option {all}}
    } {
        # internal control logic
        my _verify_order route
        # options
        setNanoRouteMode\
            -routeWithTimingDriven true \
            -routeWithSiDriven true \
            -routeSiEffort max \
            -routeWithSiPostRouteFix true
        # drouteAutoStop true: thin abut strips must not grind DRC repair for
        # a day when stuck (same idea as Ben block_generic_flow). Chip apr_top
        # keeps AutoStop false; this driver is the supervisor block copy.
        setNanoRouteMode\
            -drouteFixAntenna true \
            -drouteAutoStop true \
            -drouteEndIteration 30 \
            -routeDeleteAntennaReroute true \
            -routeAntennaCellName [$PDK_DEFAULT_CELLS get_antenna_cells] \
            -routeInsertAntennaDiode true \
            -drouteSearchAndRepair true
        setNanoRouteMode\
            -droutePostRouteSwapVia false \
            -routeConcurrentMinimizeViaCountEffort high \
            -routeWithViaInPin true \
            -drouteUseMultiCutViaEffort high \
            -routeBottomRoutingLayer $MIN_ROUTING_LAYER \
            -routeTopRoutingLayer $MAX_ROUTING_LAYER \
            -drouteOnGridOnly none
        # route
        puts "APRDriver, beginning first global routing."
        routeDesign -globalDetail
        #
        puts "APRDriver, completed first global routing. Setting up optimization runs"
        setDelayCalMode -engine aae -SIAware true -reportOutBound true
        setAnalysisMode -analysisType onChipVariation -cppr both
        #
        # post route optimization
        puts "APRDriver, starting optimization run 1/4"
        setOptMode -addInst true
        optDesign -postRoute       -outDir ${optimization_and_aux_reports_path}/${TOP_LEVEL_NAME}_route_0
        puts "APRDriver, starting optimization run 2/4 (hold)"
        optDesign -postRoute -hold -outDir ${optimization_and_aux_reports_path}/${TOP_LEVEL_NAME}_route_0_hold
        # more post route optimization
        puts "APRDriver, starting optimization run 3/4"
        optDesign -postRoute       -outDir ${optimization_and_aux_reports_path}/${TOP_LEVEL_NAME}_route_1
        puts "APRDriver, starting optimization run 4/4 (hold)"
        optDesign -postRoute -hold -outDir ${optimization_and_aux_reports_path}/${TOP_LEVEL_NAME}_route_1_hold
        #
        # Extra sauce need tempus license. Not required but improves Quality of Results
        set signoff_optimization [validate_boolean $signoff_optimization]
        set signoff_optimization_option [validate_literal $signoff_optimization_option [list all setup hold area drv dynamic leakage power]]
        if {$signoff_optimization} {
            set signoff_opt_args {}
            foreach opt $signoff_optimization_option {
                lappend signoff_opt_args "-$opt"
            }
            lappend signoff_opt_args -outDir
            lappend signoff_opt_args ${optimization_and_aux_reports_path}/${TOP_LEVEL_NAME}_signoffoptimization
            signoffOptDesign {*}$signoff_opt_args
        }

        # internal control logic
        my _append_to_verify_order route
    }

    
    # if fix aggressive is false then only run detail route 
    method run_fix {
        {fix_aggressive {true}}
        {fix_drc_on_fillcells {false}}
    } {
        # internal control logic
        my _verify_order fix
        #
        fixVia -minCut
        fixVia -minStep
        fixVia -short
        #
        clearDrc
        #verifyGeometry -error 1000000000
        verify_drc
        verifyConnectivity -type regular -error 1000000 -warning 500000
        verifyProcessAntenna -error 1000000
        #
        setNanoRouteMode\
            -droutePostRouteSwapVia false \
            -routeConcurrentMinimizeViaCountEffort high \
            -routeWithViaInPin true \
            -drouteUseMultiCutViaEffort high \
            -routeBottomRoutingLayer $MIN_ROUTING_LAYER \
            -routeTopRoutingLayer $MAX_ROUTING_LAYER  \
            -drouteOnGridOnly none
        #
        set fix_aggressive [validate_boolean $fix_aggressive]
        if {$fix_aggressive} {
            editDeleteViolations
            globalDetailRoute
        }
        #
        clearDrc
        verify_drc
        verifyConnectivity -type regular -error 1000000 -warning 500000
        verifyProcessAntenna -error 1000000
        detailRoute -fix_drc
        #
        # Never consume gaps with illegal SVT cells before trying LVT/ULVT.
        # The 2026-09-15 log shows 62 decaps and 9779 fillers inserted by the
        # default second pass WITHOUT DRC checking, then zero LVT/ULVT cells.
        setFillerMode -add_fillers_with_drc false
        # Retain family order, but leave incompatible gaps for later families.
        foreach vt {SVT LVT ULVT} {
            set caps {}; set fills {}
            foreach cell [$PDK_DEFAULT_CELLS get_decap_cells] {
                set kind SVT
                if {[string match *ULVT $cell]} {set kind ULVT} \
                elseif {[string match *LVT $cell]} {set kind LVT}
                if {$kind eq $vt} {lappend caps $cell}
            }
            foreach cell [$PDK_DEFAULT_CELLS get_core_fill_cells] {
                set kind SVT
                if {[string match *ULVT $cell]} {set kind ULVT} \
                elseif {[string match *LVT $cell]} {set kind LVT}
                if {$kind eq $vt} {lappend fills $cell}
            }
            if {[llength $caps]}  { addFiller -cell $caps  -prefix FILLCAPCELL_${vt} }
            if {[llength $fills]} { addFiller -cell $fills -prefix FILLCELL_${vt} }
        }
        # To resolve adjacent cell DRC violations created by the insertion of filler cells,
        # run the verify_drc command to mark these violations. Then, use the addFiller
        # command again with the -fixDRC parameter to replace the filler cells that caused the violations.
        set fix_drc_on_fillcells [validate_boolean $fix_drc_on_fillcells]
        if {$fix_drc_on_fillcells} {
            foreach vt {SVT LVT ULVT} {
                set fills {}
                foreach cell [$PDK_DEFAULT_CELLS get_core_fill_cells] {
                    set kind SVT
                    if {[string match *ULVT $cell]} {set kind ULVT} \
                    elseif {[string match *LVT $cell]} {set kind LVT}
                    if {$kind eq $vt} {lappend fills $cell}
                }
                if {[llength $fills]} {
                    # Each repair consumes the preceding geometry check.
                    # IMPSP-9082 in the saved log skipped the later repairs.
                    verifyGeometry -error 1000000
                    addFiller -fixDRC -cell $fills -prefix FILLCELL_${vt}
                }
            }
            clearDrc
            verify_drc
        }
        my _connect_global_nets
        # Post-route filler insertion can obstruct existing routes (IMPSP-5217).
        ecoRoute -target
        # Final DRC scrub: delete violating routes and re-detail.
        clearDrc
        verify_drc
        set n_drc [llength [dbGet -e top.markers]]
        if {$n_drc > 0} {
            puts "APRDriver run_fix: $n_drc DRC markers remain; editDeleteViolations + globalDetailRoute"
            editDeleteViolations
            globalDetailRoute
            detailRoute -fix_drc
            clearDrc
            verify_drc
        }
        deleteRouteBlk -all
        #
        # internal control logic
        my _append_to_verify_order fix
    }


    method final_outputs {
        map_file
        referenced_cells_gds
        lef_top_layer
        lef_PGpin_layer
        {use_signoff_timing {false}}
    } {
        # internal control logic
        my _verify_order output
        #
        setAnalysisMode -skew true -warn false -checkType hold
        #report_timing > ${reports_path}/${TOP_LEVEL_NAME}_final_hold_timing.rpt
        report_timing -max_paths 1000 > ${reports_path}/${TOP_LEVEL_NAME}_full_hold_timing.rpt
        # Setup Time
        setAnalysisMode -skew true -warn false -checkType setup
        #report_timing > ${reports_path}/${TOP_LEVEL_NAME}_final_setup_timing.rpt
        report_timing -max_paths 1000 > ${reports_path}/${TOP_LEVEL_NAME}_full_setup_timing.rpt
        # Signoff timing is more accurate but needs tempus license
        set use_signoff_timing [validate_boolean $use_signoff_timing]
        if {$use_signoff_timing} {
            signoffTimeDesign -outDir ${reports_path}/signoff_timing.rpt
        }
        # Generate SDF
        write_sdf -version 3.0 -target_application verilog -collapse_internal_pins ${RESULTS_PATH}/${TOP_LEVEL_NAME}.apr.sdf
        # Output GDSII — match Vangelis energy_monitor streamOut:
        # Merge kit stdcell GDS. The saved LVS device excess is accounted for
        # by source-omitted decaps; it is not evidence of duplicated streamout.
        set map_file [validate_regular_file $map_file]
        setStreamOutMode -snapToMGrid true -virtualConnection false
        # GDS pin-text size (um). Innovus writes 1 um texts unless told
        # otherwise; the analog blocks use 0.05. The block sets
        # ::BLOCK_GDS_TEXT_SIZE; the option lives on setStreamOutMode in
        # recent releases and on streamOut in older ones -- try both, and
        # say which one took (apr/io/add_pin_labels.py re-stamps every
        # top-cell text to the same size afterwards regardless).
        set streamOutExtra {}
        if {[info exists ::BLOCK_GDS_TEXT_SIZE] && [string is double -strict $::BLOCK_GDS_TEXT_SIZE]} {
            if {[catch {setStreamOutMode -textSize $::BLOCK_GDS_TEXT_SIZE} tsErr]} {
                puts "APRDriver final_outputs: setStreamOutMode -textSize rejected ($tsErr); trying streamOut -textSize"
                set streamOutExtra [list -textSize $::BLOCK_GDS_TEXT_SIZE]
            } else {
                puts "APRDriver final_outputs: GDS text size $::BLOCK_GDS_TEXT_SIZE um (setStreamOutMode -textSize)"
            }
        }
        set soRc [catch {
            streamOut ${RESULTS_PATH}/${TOP_LEVEL_NAME}.gds \
                -mapFile ${map_file} \
                -merge ${referenced_cells_gds} \
                -libName ${TOP_LEVEL_NAME} \
                -structureName ${TOP_LEVEL_NAME} \
                -mode ALL {*}$streamOutExtra
        } soErr]
        if {$soRc} {
            if {[llength $streamOutExtra] == 0} {
                error "streamOut failed: $soErr"
            }
            puts "WARNING: APRDriver final_outputs: streamOut -textSize rejected too ($soErr); writing the GDS with the default text size -- add_pin_labels.py re-stamps every top-cell text to $::BLOCK_GDS_TEXT_SIZE um"
            streamOut ${RESULTS_PATH}/${TOP_LEVEL_NAME}.gds \
                -mapFile ${map_file} \
                -merge ${referenced_cells_gds} \
                -libName ${TOP_LEVEL_NAME} \
                -structureName ${TOP_LEVEL_NAME} \
                -mode ALL
        }
        # One GDS only (${TOP_LEVEL_NAME}.gds, merged): the toponly/oasis
        # variants were never consumed and only invited opening a stale file.
        # Output Netlists: exactly two.
        #   <top>.apr.v           logical netlist (GLS / SDF timing)
        #   <top>.apr.physical.v  flat physical netlist with power/ground:
        #                         Virtuoso VerilogIn input (the ihdlParamFile
        #                         points here); Calibre LVS compares the GDS
        #                         against the schematic extracted from it.
        saveNetlist -excludeLeafCell ${RESULTS_PATH}/${TOP_LEVEL_NAME}.apr.v

        set lvs_source_exclude_cells [list \
            FILL1BWP16P90 FILL2BWP16P90 FILL3BWP16P90 FILL4BWP16P90 \
            FILL8BWP16P90 FILL16BWP16P90 FILL32BWP16P90 FILL64BWP16P90 \
            FILL1BWP16P90LVT FILL2BWP16P90LVT FILL3BWP16P90LVT FILL4BWP16P90LVT \
            FILL8BWP16P90LVT FILL16BWP16P90LVT FILL32BWP16P90LVT FILL64BWP16P90LVT \
            FILL1BWP16P90ULVT FILL2BWP16P90ULVT FILL3BWP16P90ULVT FILL4BWP16P90ULVT \
            FILL8BWP16P90ULVT FILL16BWP16P90ULVT FILL32BWP16P90ULVT FILL64BWP16P90ULVT \
            TAPCELLBWP16P90 TAPCELLBWP16P90LVT TAPCELLBWP16P90ULVT \
            BOUNDARY_LEFTBWP16P90 BOUNDARY_RIGHTBWP16P90 \
            BOUNDARY_NCORNERBWP16P90 BOUNDARY_PCORNERBWP16P90 \
            BOUNDARY_NROW1BWP16P90 BOUNDARY_NROW2BWP16P90 BOUNDARY_NROW3BWP16P90 BOUNDARY_NROW4BWP16P90 \
            BOUNDARY_PROW1BWP16P90 BOUNDARY_PROW2BWP16P90 BOUNDARY_PROW3BWP16P90 BOUNDARY_PROW4BWP16P90 \
            BOUNDARY_NTAPBWP16P90 BOUNDARY_PTAPBWP16P90 \
            BOUNDARY_LEFTBWP16P90LVT BOUNDARY_RIGHTBWP16P90LVT \
            BOUNDARY_NCORNERBWP16P90LVT BOUNDARY_PCORNERBWP16P90LVT \
            BOUNDARY_NROW1BWP16P90LVT BOUNDARY_NROW2BWP16P90LVT BOUNDARY_NROW3BWP16P90LVT BOUNDARY_NROW4BWP16P90LVT \
            BOUNDARY_PROW1BWP16P90LVT BOUNDARY_PROW2BWP16P90LVT BOUNDARY_PROW3BWP16P90LVT BOUNDARY_PROW4BWP16P90LVT \
            BOUNDARY_NTAPBWP16P90LVT BOUNDARY_PTAPBWP16P90LVT \
            BOUNDARY_LEFTBWP16P90ULVT BOUNDARY_RIGHTBWP16P90ULVT \
            BOUNDARY_NCORNERBWP16P90ULVT BOUNDARY_PCORNERBWP16P90ULVT \
            BOUNDARY_NROW1BWP16P90ULVT BOUNDARY_NROW2BWP16P90ULVT BOUNDARY_NROW3BWP16P90ULVT BOUNDARY_NROW4BWP16P90ULVT \
            BOUNDARY_PROW1BWP16P90ULVT BOUNDARY_PROW2BWP16P90ULVT BOUNDARY_PROW3BWP16P90ULVT BOUNDARY_PROW4BWP16P90ULVT \
            BOUNDARY_NTAPBWP16P90ULVT BOUNDARY_PTAPBWP16P90ULVT \
        ]
        puts "physical netlist exclude cells: $lvs_source_exclude_cells"
        saveNetlist ${RESULTS_PATH}/${TOP_LEVEL_NAME}.apr.physical.v \
            -phys \
            -includePowerGround \
            -flat \
            -excludeLeafCell \
            -excludeCellInst $lvs_source_exclude_cells
        validate_import_netlist ${RESULTS_PATH}/${TOP_LEVEL_NAME}.apr.physical.v $TOP_LEVEL_NAME
        # The LVS/Verilog-In netlist must expose the power nets as ports; that
        # only happens when the block has PG pins (supervisor: M10 stripes made
        # pins in do_supervisor_power_mesh). Report it either way.
        set fh [open ${RESULTS_PATH}/${TOP_LEVEL_NAME}.apr.physical.v r]
        set nlTxt [read $fh]
        close $fh
        # The port names are the global PG NET names (e.g. VDD_CLS/VSS for the
        # supervisor), not the cell pin names.
        set pgNetNames [lsort -unique [GlobalPowerGroundNetDefinition return_all_nets $POWER_GROUND_NET_DEFINITIONS]]
        set nPGports 0
        set missingPG {}
        foreach pgNet $pgNetNames {
            if {[regexp -line "^\\s*inout\\s+${pgNet}\\s*;" $nlTxt]} { incr nPGports } else { lappend missingPG $pgNet }
        }
        if {[llength $missingPG] == 0} {
            puts "APRDriver final_outputs: ${TOP_LEVEL_NAME}.apr.physical.v has [join $pgNetNames {, }] as ports"
        } else {
            puts "WARNING: APRDriver final_outputs: ${TOP_LEVEL_NAME}.apr.physical.v lacks the PG port(s) [join $missingPG {, }] ($nPGports of [llength $pgNetNames] present) -- the block has no PG pins on those nets; symbol/LVS will lack power pins"
        }
        # Stale copies of earlier runs must not survive next to the two real
        # netlists (lvs.clean.v / virtuoso_import.v / lvs.full.v were aliases
        # or diagnostics of apr.physical.v and are no longer written).
        foreach legacy {lvs.clean.v virtuoso_import.v lvs.full.v} {
            file delete -force ${RESULTS_PATH}/${TOP_LEVEL_NAME}.${legacy}
        }
        file delete -force ${RESULTS_PATH}/${TOP_LEVEL_NAME}_toponly.gds
        file delete -force ${RESULTS_PATH}/${TOP_LEVEL_NAME}.oasis

        # Generate .lib
        set_analysis_view -setup $analysis_view_setup_name -hold [concat $analysis_view_hold_name $analysis_view_setup_name]
        do_extract_model -view $analysis_view_setup_name ${RESULTS_PATH}/${TOP_LEVEL_NAME}.lib
        # Output LEF
        set lefDefOutVersion 5.8
        write_lef_abstract ${RESULTS_PATH}/${TOP_LEVEL_NAME}.lef -specifyTopLayer $lef_top_layer -stripePin -PGpinLayers $lef_PGpin_layer
        ## Miscellaneous Reports
        reportFanoutViolation -all -outfile ${reports_path}/${TOP_LEVEL_NAME}_report_fanout_viol.rpt
        reportGateCount -outfile ${reports_path}/${TOP_LEVEL_NAME}_gateCount.rpt
        summaryReport -noHtml -outfile ${reports_path}/${TOP_LEVEL_NAME}_summaryReport.rpt
        set connectivity_log ${reports_path}/${TOP_LEVEL_NAME}_connectivity.log
        redirect -file $connectivity_log {
            verifyConnectivity -type all -report ${reports_path}/${TOP_LEVEL_NAME}_connectivity.rpt
        }
        # verifyConnectivity leaves its findings as markers in the same DB
        # verify_drc counts. Without this clearDrc the 2026-09-19 run reported
        # routing=385 with a DRC-clean chip (connectivity infos counted as
        # routing violations). DRC must be counted from a clean marker DB.
        clearDrc
        set fh [open $connectivity_log r]
        set connectivity_text [read $fh]
        close $fh
        verify_drc -report ${reports_path}/${TOP_LEVEL_NAME}_drc.rpt
        set routing_violations [llength [dbGet -e top.markers]]
        # Block-level waiver hook (apr/block.apr.tcl block_drc_waiver): lets a
        # block drop markers it has documented as tool-only, and returns the
        # count that remains. Absent hook = every marker counts, as before.
        if {[info procs ::block_drc_waiver] ne ""} {
            set routing_violations [::block_drc_waiver]
        }
        # Routing-only verify_drc did not catch the implant errors in the
        # supplied run. Preserve a separate geometry/implant check as well.
        clearDrc
        redirect -file ${reports_path}/${TOP_LEVEL_NAME}_geometry.log {
            verifyGeometry -error 1000000
        }
        set geometry_violations [llength [dbGet -e top.markers]]
        verifyProcessAntenna -reportfile ${reports_path}/${TOP_LEVEL_NAME}_antenna.rpt -error 100000 -pgnet
        # Keep the actual post-filler database even when verification fails.
        my save_design final
        if {![regexp {Verification Complete\s*:\s*([0-9]+)\s+Viols\.} \
                $connectivity_text -> connectivity_violations]} {
            error "Cannot read connectivity result in $connectivity_log; APR is not verified"
        }
        # Block hook (apr/block.apr.tcl block_connectivity_violations): a block
        # may substitute its own connectivity criterion (e.g. regular nets +
        # a dedicated PG check) for the -type all count, whose "Viols" mix
        # real signal opens with special-net bookkeeping once PG pins exist.
        # The -type all report above is still written for the record. A hook
        # return of -1 means "no opinion" and keeps the count parsed above.
        if {[info procs ::block_connectivity_violations] ne ""} {
            set hook_viols [::block_connectivity_violations]
            if {$hook_viols >= 0} {
                puts "APRDriver final_outputs: connectivity gate from block hook: $hook_viols (was $connectivity_violations from -type all)"
                set connectivity_violations $hook_viols
            }
        }
        puts "APR checks: routing=$routing_violations geometry=$geometry_violations connectivity=$connectivity_violations"
        if {$routing_violations || $geometry_violations || $connectivity_violations} {
            error "APR physical checks failed; outputs are diagnostic, not clean. See $reports_path"
        }
        set fh [open ${RESULTS_PATH}/APR_CHECKS_PASSED w]
        puts $fh "Innovus routing, geometry, and connectivity checks passed. Calibre DRC/LVS and density signoff are still required."
        close $fh
        my _append_to_verify_order output
    }
}
