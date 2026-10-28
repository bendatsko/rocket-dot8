// dot8.cc - instruction-level model of the dot-product coprocessor for Spike.
//
// Spike is the standard RISC-V instruction simulator. It is far faster than
// simulating the Rocket hardware, but it does not count real cycles. Use it
// to check that software gives correct answers, then use the Verilator
// simulation of Rocket for timing.
//
// The three instructions match hw/Dot8RoCC.v exactly:
//   funct7 = 0  CLEAR  total = 0
//   funct7 = 1  MAC    total = total + dot8(rs1, rs2)
//   funct7 = 2  READ   rd = total (sign-extended)
// Any instruction with the xd bit set returns the total from before it ran.

#include "rocc.h"
#include <cstdint>

class dot8_rocc_t : public rocc_t
{
 public:
  const char* name() const override { return "dot8"; }

  reg_t custom0(processor_t *p, rocc_insn_t insn, reg_t xs1, reg_t xs2) override
  {
    int32_t before = total;

    if (insn.funct == 0) {
      total = 0;
    }
    if (insn.funct == 1) {
      int32_t sum = 0;
      for (int i = 0; i < 8; i++) {
        int8_t a = (int8_t)(xs1 >> (8 * i));
        int8_t b = (int8_t)(xs2 >> (8 * i));
        sum += a * b;
      }
      total = (int32_t)((uint32_t)total + (uint32_t)sum);
    }
    if (insn.funct > 2) {
      illegal_instruction(*p);
    }

    return (reg_t)(int64_t)before;
  }

 private:
  int32_t total = 0;
};

REGISTER_EXTENSION(dot8, []() { static dot8_rocc_t ext; return &ext; })
