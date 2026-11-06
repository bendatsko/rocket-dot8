# hw/apr/generic_flow

Ali's Innovus APR driver, the same one Ben's Cerberus supervisor flow uses.
`hw/apr/dot8.apr.tcl` reads these four files:

- `APRDriver.tcl` (in this repo, copied from the supervisor flow)
- `utils.tcl`, `validate_import_netlist.tcl`, `classes.tcl`

The last three were not in the supervisor archive this was set up from.
Copy them once from the `apr/generic_flow/` folder of the supervisor
checkout on the server (copying all four keeps them the same version):

```sh
cp <supervisor checkout>/apr/generic_flow/*.tcl hw/apr/generic_flow/
```

`make apr` stops with this same instruction if any of them is missing.

The driver writes `mmmc_view_tsmc16_dot8.tcl` into this folder when it runs;
`.gitignore` keeps it out of git.
