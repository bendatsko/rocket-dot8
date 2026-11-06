# hw/apr/generic_flow

Ali's Innovus APR driver, the same one Ben's Cerberus supervisor flow uses,
copied from the supervisor checkout. `hw/apr/dot8.apr.tcl` reads all four:
`APRDriver.tcl`, `utils.tcl`, `classes.tcl` and `validate_import_netlist.tcl`.

If one is ever missing, `make apr` copies it from the supervisor checkout on
the University of Michigan servers (`SUPERVISOR_FLOW` in `hw/Makefile`), or
from another checkout:
`make apr SUPERVISOR_FLOW=<supervisor checkout>/apr/generic_flow`.

The driver writes `mmmc_view_tsmc16_dot8.tcl` into this folder when it runs;
`.gitignore` keeps it out of git.
