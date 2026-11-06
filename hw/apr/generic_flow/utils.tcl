# require that an environment variable exists
proc require_environment_variable {env_var_name} {
  if {![info exists ::env($env_var_name)] || $::env($env_var_name) eq ""} {
    error "Missing required env var: $env_var_name"
  }
  return $::env($env_var_name)
}


# check that a variable is true or false
proc validate_boolean {boolvar} {
    if {![string is boolean -strict $boolvar]} {
        error "$boolvar must be a boolean value"
    }
    return $boolvar
}


# check that a variable is one of several strings
proc validate_literal {literalvar validoptions} {
    if {[llength $validoptions] == 0} {
        error "No valid options provided"
    }
    # loop and check
    foreach option $validoptions {
        if {$literalvar eq $option} {
            return $literalvar
        }
    }
    error "Invalid value \"$literalvar\": must be one of [join $validoptions {, }]"
}


# check a file path exists and optionally check the file extension
proc validate_regular_file {path {fextensions ""} {normalize_path true}} {
    if {[llength $path] != 1} {
        error "expecting exactly one path. got $path"
    }
    # check that path exists and is file
    if {![file exists $path]} {
        error "file does not exist: $path"
    }
    if {![file isfile $path]} {
        error "path is not a regular file: $path"
    }
    # optional check extension
    if {$fextensions ne ""} {
        set ext [file extension $path]
        if {[lsearch -exact $fextensions $ext] < 0} {
            error "$path is wrong file type.\nExpected files of type \"$fextensions\""
        }
    }
    # normalize and return
    if {![string is boolean -strict $normalize_path]} {
        error "exactly_one must be a boolean value"
    }
    if {$normalize_path} {
        return [file normalize $path]
    } else {
        return $path
    }
}


# check a path or list of file paths exist and optionally check the file extension
proc validate_regular_files {args_list_or_single {fextensions ""} {normalize_paths true}} {
    if {[llength $args_list_or_single] == 0} {
        error "wrong # args: should be validate_regular_files path ?path ...?"
    }
    set clean_paths {}
    foreach path $args_list_or_single {
        lappend clean_paths [validate_regular_file $path $fextensions $normalize_paths]
    }
    return $clean_paths
}


proc validate_directory_exists {path} {
    if {[llength $path] != 1} {
        error "expecting exactly one directory. got $path"
    }
    if {![file exists $path]} {
        error "path does not exist: $path"
    }
    if {![file isdir $path]} {
        error "path is not a directory: $path"
    }
    return $path
}

# type validation. if exactly one is true then do not accept a list for value
proc validate_objects_type {class_name value {exactly_one false}} {
    # check the user passed at last 1 object
    if {[llength $value] < 1} {
        error "Expected $class_name object or a non-empty list of $class_name objects"
    }
    # check exactly one
    if {![string is boolean -strict $exactly_one]} {
        error "exactly_one must be a boolean value"
    }
    if {$exactly_one} {
        if {[llength $value] != 1} {
            error "Expected exactly one object, not a list. got $value"
        }
    }
    # check that objects are the correct type
    foreach obj $value {
        if {$obj eq ""} {
            error "list contains an empty object name"
        }
        if {![info object isa object $obj]} {
            error "list contains '$obj', which is not a TclOO object"
        }
        if {![info object isa typeof $obj $class_name]} {
            error "list contains '$obj', which is not a $class_name object"
        }
    }
}

# type validation when an object can be one of several types.
# For example, if class_name = Dog, Bird, or Lion. Then check that value is a dog or a bird or a lion.
# if valid return the class name, else return false
proc is_valid_object_types {class_names value} {
    # Check that at least one class was provided
    if {[llength $class_names] < 1} {
        error "Expected at least one class name"
    }

    # Check that at least one object was provided
    if {[llength $value] < 1} {
        error "Expected an object or a non-empty list of objects"
    }

    set matched_type ""

    foreach obj $value {
        if {$obj eq ""} {
            error "Object list contains an empty object name"
        }

        if {![info object isa object $obj]} {
            return false
        }

        set obj_type ""
        foreach class_name $class_names {
            if {[info object isa typeof $obj $class_name]} {
                set obj_type $class_name
                break
            }
        }

        # Object did not match any allowed type
        if {$obj_type eq ""} {
            return false
        }

        # All objects must match the same allowed type
        if {$matched_type eq ""} {
            set matched_type $obj_type
        } elseif {$matched_type ne $obj_type} {
            return false
        }
    }

    return $matched_type
}

proc validate_objects_types {class_names value {exactly_one false}} {
    # Validate exactly_one argument
    if {![string is boolean -strict $exactly_one]} {
        error "exactly_one must be a boolean value"
    }

    # Check exactly one object if requested
    if {$exactly_one && [llength $value] != 1} {
        error "Expected exactly one object, got: $value"
    }

    if {[is_valid_object_types $class_names $value] ne "false"} {
        return $value
    }

    error "Object is not one of the expected types: $class_names"
}


proc validate_is_number {value {assert_positive false}} {
    # check the user passed 1 object
    if {[llength $value] != 1} {
        error "validate_is_number expected one number. got $value"
    }
    # Check that value is a valid number
    if {![string is double -strict $value]} {
        error "value must be a number"
    }
    # validate assert_positive itself
    if {![string is boolean -strict $assert_positive]} {
        error "assert_positive must be a boolean value"
    }
    # If requested, require the number to be positive
    if {$assert_positive && $value <= 0} {
        error "value must be positive"
    }
    return $value
}

proc validate_numbers {value {assert_positive false}} {
    if {[llength $value] < 1} {
        error "validate_numbers expected at least one number. got $value"
    }
    set clean_nums {}
    foreach numval $value {
        lappend clean_nums [validate_is_number $numval $assert_positive]
    }
    return $clean_nums
}

# checks that all elements are not the empty string and returns a tcl list object
proc check_nonempty_strlist_and_listify {value} {
    if {[llength $value] == 0} {
        error "Expected a string or non-empty list of strings"
    }
    foreach item $value {
        if {$item eq ""} {
            error "list contains an empty string"
        }
    }
    return [lrange $value 0 end]
}


# check which elements in keyslist are not part of the dictionaries key's
# returns the "missing keys"
proc missingKeys {keyslist searchdict} {
    set missing {}
    foreach item $keyslist {
        if {![dict exists $searchdict $item]} {
            lappend missing $item
        }
    }
    return $missing
}


# checks if get_db returns an empty string
# if so, the layer is assumed not real (return false), else assumed real (return true)
proc is_layer_real {layername} {
    if {$layername eq ""} {
        error "is_layer_real, do not pass an empty string"
    }
    set db_return [get_db layers $layername]
    if {$db_return eq ""} {
        return [validate_boolean false]
    } else {
        return [validate_boolean true]
    }
}

proc assert_layer_is_real {layername} {
    set layer_is_real [is_layer_real $layername]
    if {!$layer_is_real} {
        set possible_issues "assert_layer_is_real, $layername was not found in the metalstack.\n"
        append possible_issues "- Maybe you need to initialize the design?\n"
        append possible_issues "- Maybe you mispelled the name or used lower/upper case letters?\n"
        error $possible_issues
    }
}

proc assert_is_layer_pair {layerpair} {
    if {[llength $layerpair] != 2} {
        error "assert_is_layer_pair, Expected a list of exactly 2 elements"
    }
    foreach layer $layerpair {
        assert_layer_is_real $layer
    }
}