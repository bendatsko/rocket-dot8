// sim_main.cpp - runs the Rocket simulation (Verilator).
//
// Drives the clock, holds reset for the first 100 cycles, and stops when the
// program exits. The simulator's exit code is the program's exit code, so
// "make" stops with an error when the benchmark reports a mismatch.
//
//   build/rocket-sim +program=<file.hex> [options]
//
// Options:
//   +max-cycles=<n>    give up after n cycles (default 300,000,000)
//   +trace-mem         print every memory request (see axi_mem.v)
//   +latency=<n>       extra memory delay in cycles (see axi_mem.v)
//   +waves=<file.fst>  record waveforms (only if built with TRACE=1)

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>

#include "verilated.h"
#include "Vtb_rocket.h"

#if VM_TRACE_FST
#include "verilated_fst_c.h"
#endif

// Value of +name=<value>, or nullptr if it was not given.
static const char *plusarg(VerilatedContext *ctx, const char *name)
{
    std::string prefix = std::string(name) + "=";
    const char *arg = ctx->commandArgsPlusMatch(prefix.c_str());
    if (arg == nullptr || arg[0] == '\0') {
        return nullptr;
    }
    return arg + 1 + prefix.size();   // skip "+name="
}

int main(int argc, char **argv)
{
    auto ctx = std::make_unique<VerilatedContext>();
    ctx->commandArgs(argc, argv);
    // A failed assertion in the design ends the run here (below) with a
    // message, instead of aborting the program.
    ctx->fatalOnError(false);

    unsigned long max_cycles = 300000000UL;
    const char *max_arg = plusarg(ctx.get(), "max-cycles");
    if (max_arg != nullptr) {
        max_cycles = std::strtoul(max_arg, nullptr, 10);
    }

#if VM_TRACE_FST
    const char *waves = plusarg(ctx.get(), "waves");
    if (waves != nullptr) {
        ctx->traceEverOn(true);
    }
#endif

    auto top = std::make_unique<Vtb_rocket>(ctx.get());

#if VM_TRACE_FST
    std::unique_ptr<VerilatedFstC> trace;
    if (waves != nullptr) {
        trace = std::make_unique<VerilatedFstC>();
        top->trace(trace.get(), 99);
        trace->open(waves);
        std::fprintf(stderr, "[sim] recording waveforms to %s\n", waves);
    }
#endif

    const unsigned long reset_cycles = 100;
    unsigned long cycle = 0;

    top->clock = 0;
    top->reset = 1;
    top->eval();

    while (!ctx->gotFinish() && !top->done && cycle < max_cycles) {
        top->clock = 0;
        top->reset = (cycle < reset_cycles);
        top->eval();
#if VM_TRACE_FST
        if (trace) {
            trace->dump(ctx->time());
        }
#endif
        ctx->timeInc(5);

        top->clock = 1;
        top->eval();
#if VM_TRACE_FST
        if (trace) {
            trace->dump(ctx->time());
        }
#endif
        ctx->timeInc(5);
        cycle++;
    }

    std::fflush(stdout);

    int code;
    if (top->done) {
        code = (int)top->exit_code;
        std::fprintf(stderr, "[sim] program exited with code %d after %lu cycles\n", code, cycle);
    }
    else if (ctx->gotFinish()) {
        code = 1;
        std::fprintf(stderr, "[sim] stopped by $finish or a failed assertion after %lu cycles\n", cycle);
    }
    else {
        code = 2;
        std::fprintf(stderr, "[sim] TIMEOUT: the program did not exit within %lu cycles "
                             "(raise the limit with +max-cycles=<n>)\n", cycle);
    }

    top->final();
#if VM_TRACE_FST
    if (trace) {
        trace->close();
    }
#endif
    return code;
}
