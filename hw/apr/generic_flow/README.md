# hw/apr/generic_flow

Ali's Innovus APR driver, the same one Ben's Cerberus supervisor flow uses,
copied from the supervisor checkout. `hw/apr/dot8.apr.tcl` reads all four:
`APRDriver.tcl`, `utils.tcl`, `classes.tcl` and `validate_import_netlist.tcl`.

Three changes from the supervisor copy:

- A power stripe set can be told where to start (`PowerStripeSpec`'s
  optional last argument, passed to `addStripe` as `-start`). Without it the
  first stripe sits on the edge of the core, and there Innovus builds bad via
  stacks to the cell rows' power rails (90 DRC errors in the first rocket-dot8
  layout). Code that does not pass a start behaves exactly as before.
- Clock tree synthesis runs `ccopt_design` instead of `clock_opt_design`. In
  Innovus 21.14, `clock_opt_design` only warns that it "requires beta feature
  innovusClockOptFlow enabled" and builds no clock tree, so the clock port
  drove every flip-flop directly. The supervisor copy has the same problem.
- The clock tree routes with the ordinary rules, on its preferred layers:
  no double-spacing rule and no VSS shield. The first run with a real clock
  tree left 29 routing DRC errors on the clock wires that the repair passes
  could not clear; without the special rules the routing is like every other
  net's.

If one is ever missing, `make apr` copies it from the supervisor checkout on
the University of Michigan servers (`SUPERVISOR_FLOW` in `hw/Makefile`), or
from another checkout:
`make apr SUPERVISOR_FLOW=<supervisor checkout>/apr/generic_flow`. That copy
lacks these changes, so copy `classes.tcl` and `APRDriver.tcl` from git
instead if you can.

The driver writes `mmmc_view_tsmc16_dot8.tcl` into this folder when it runs;
`.gitignore` keeps it out of git.
