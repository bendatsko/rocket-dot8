# rocket/generated

The two Rocket designs as Verilog, made on your own computer by
`rocket/generate.sh`. `setup.sh` makes them the first time, and `make` makes
them again whenever one of the files they come from changes
(`hw/Dot8RoCC.v`, `rocket/Dot8Config.scala`, `rocket/generate.sh`,
`rocket/make_wrapper.py`). They are not committed to git.

- `baseline/`: "before", the stock Rocket core
- `dot8/`: "after", Rocket with the dot8 coprocessor

Each folder holds:

- `ExampleRocketSystem.sv` and the other `.sv`/`.v` files: the design
- `RocketTop.sv`: wrapper with simple port names, used by `rocket/harness/`
- `design.dts`: the design's memory map
- `VERSION.txt`: which versions of rocket-chip, Chisel and firtool made it
