# Check the actual export consumed by Verilog-In, before publishing aliases.
# This is an export-format check, not an LVS/connectivity-equivalence check.
proc validate_import_netlist {path top} {
    set fh [open $path r]
    set text [read $fh]
    close $fh
    # saveNetlist emits its command and exclusion list in a block comment.
    regsub -all {(?s)/\*.*?\*/} $text {} text
    regsub -all {//[^\n]*} $text {} text
    set modules [regexp -all -inline -line \
        {^\s*module\s+([A-Za-z_][A-Za-z0-9_$]*)\s*\(} $text]
    if {[llength $modules] != 2 || [lindex $modules 1] ne $top} {
        error "Verilog-In export must contain only the flat '$top' module: $path"
    }
    if {[string first {_LoNgNeTnAmE} $text] >= 0} {
        error "Verilog-In export already contains shortened net names: $path"
    }
    # An expanded signal bundle may become an OA bundle name during import.
    # The old GRXO bundle alone had 13415 non-whitespace characters; the
    # generated solution-output bundle had 37576. Flattening removes both.
    # 8000 is Cadence's published upper recommendation for maxNetNameLength;
    # this guard does not change the user's IC25 importer settings.
    foreach bundle [regexp -all -inline {\{[^{}]*\}} $text] {
        regsub -all {\s+} $bundle {} compact
        if {[string length $compact] > 8000} {
            error "Expanded bus bundle exceeds 8000 characters in $path; do not import this export"
        }
    }
    # A port-to-port `assign` is imported as a basic/cds_thru instance, which
    # the auCdl netlister writes as a short resistor (RThru<n>, R(SH)); the
    # extracted-schematic LVS source then has devices, nets and ports the
    # layout does not (2026-09-19: 4140 of them). The flow keeps assigns out
    # (unconnected inout feedthrough ports, buffered output copies), so any
    # assign here is an error, not a warning.
    set assigns [regexp -all -inline -line {^\s*assign\s+[^;]*;} $text]
    if {[llength $assigns] > 0} {
        error "Verilog-In export contains [llength $assigns] assign statement(s) (e.g. [string trim [lindex $assigns 0]]); each becomes a cds_thru/R(SH) in the schematic and fails LVS: $path"
    }
    puts "Verilog-In export checked: one flat $top module, no assigns, no shortened names or oversized bundles"
}
