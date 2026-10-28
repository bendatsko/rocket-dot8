// Dot8Config.scala - the two Rocket designs we simulate.
//
//   BaselineConfig  "before": rocket-chip's standard DefaultConfig (one Rocket
//                   core with caches and a floating-point unit), unchanged
//                   except for two things the simulation needs (2 and 3 below).
//                   Neither changes how fast the core runs a program.
//   Dot8Config      "after": BaselineConfig plus the dot8 coprocessor (1).
//                   Any later change to the processor goes here too, so the
//                   baseline always stays the stock core.
//
// generate.sh copies this file into rocket-chip and turns both designs into
// Verilog (rocket/generated/baseline and rocket/generated/dot8). No other
// Scala is needed.

package dot8

import org.chipsalliance.cde.config.{Config, Parameters}
import org.chipsalliance.diplomacy.lazymodule.LazyModule
import freechips.rocketchip.devices.debug.DebugModuleKey
import freechips.rocketchip.devices.tilelink.BootROMLocated
import freechips.rocketchip.tile.{BlackBoxExample, BuildRoCC, OpcodeSet}

// 1. Attach the coprocessor. BlackBoxExample is rocket-chip's standard wrapper
//    for a coprocessor written in Verilog: given the name "Dot8RoCC" it uses
//    the module Dot8RoCC from /vsrc/Dot8RoCC.v (our hw/Dot8RoCC.v) and connects
//    it to the core's coprocessor port, on the custom-0 opcode (0x0B) that
//    sw/dot8.h uses.
class WithDot8RoCC extends Config((site, here, up) => {
  case BuildRoCC => up(BuildRoCC) ++ Seq((p: Parameters) => {
    val dot8 = LazyModule(new BlackBoxExample(OpcodeSet.custom0, "Dot8RoCC")(p))
    dot8
  })
})

// 2. Start at the first instruction of the boot ROM (0x10000), which jumps
//    straight to the program at 0x80000000. By default the core instead waits
//    at 0x10040 for a debugger to load the program, and we have no debugger.
//    appendDTB = false leaves the device-tree description out of the boot ROM:
//    our program never reads it, and building it needs the dtc tool.
class WithBootToProgram extends Config((site, here, up) => {
  case BootROMLocated(x) =>
    up(BootROMLocated(x)).map(_.copy(hang = BigInt(0x10000), appendDTB = false))
})

// 3. No debug module. Nothing would drive its debugger port.
class WithoutDebugModule extends Config((site, here, up) => {
  case DebugModuleKey => None
})

// "Before": the stock core.
class BaselineConfig extends Config(
  new WithBootToProgram ++
  new WithoutDebugModule ++
  new freechips.rocketchip.system.DefaultConfig)

// "After": the stock core plus our changes.
class Dot8Config extends Config(
  new WithDot8RoCC ++
  new BaselineConfig)
