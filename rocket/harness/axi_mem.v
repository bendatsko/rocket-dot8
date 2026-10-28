// axi_mem.v - main memory for the simulated Rocket core.
//
// Connects to Rocket's AXI4 memory port (addresses 0x8000_0000 and up).
// 16 MB, one byte per entry, 64-bit data bus. Handles one read and one write
// burst at a time (Rocket's caches move 64-byte lines: 8 beats of 8 bytes).
//
// Plusargs (given on the simulator's command line):
//   +program=<file.hex>  load this memory image at time 0. sw/Makefile makes
//                        it with "objcopy -O verilog --change-addresses=-0x80000000",
//                        so address 0 in the file is 0x8000_0000.
//   +latency=<n>         wait n extra cycles before the first beat of every
//                        read, and before every write response. Default 0.
//                        Use it to see how memory delay changes the speedup.
//   +trace-mem           print every read and write request. Useful when a
//                        program never prints anything: the first requests
//                        should be reads from 0x80000000 (the program start).
//
// An access outside the 16 MB gets the AXI error response (DECERR). Rocket
// then traps, and the program's trap report (sw/rt/rt.c) says so.

module axi_mem #(
    parameter [31:0] BASE  = 32'h8000_0000,
    parameter        BYTES = 16 * 1024 * 1024
) (
    input             clock,
    input             reset,

    input             aw_valid,
    output reg        aw_ready,
    input      [7:0]  aw_id,
    input      [31:0] aw_addr,
    input      [7:0]  aw_len,
    input      [2:0]  aw_size,
    input      [1:0]  aw_burst,

    input             w_valid,
    output reg        w_ready,
    input      [63:0] w_data,
    input      [7:0]  w_strb,
    input             w_last,

    output reg        b_valid,
    input             b_ready,
    output reg [7:0]  b_id,
    output reg [1:0]  b_resp,

    input             ar_valid,
    output reg        ar_ready,
    input      [7:0]  ar_id,
    input      [31:0] ar_addr,
    input      [7:0]  ar_len,
    input      [2:0]  ar_size,
    input      [1:0]  ar_burst,

    output reg        r_valid,
    input             r_ready,
    output reg [7:0]  r_id,
    output reg [63:0] r_data,
    output reg [1:0]  r_resp,
    output reg        r_last
);

    // "verilator public" keeps this 16 MB array inside the simulator's model.
    // Without it, a design that never reads memory lets Verilator turn the
    // array into a temporary on the stack, which crashes at start-up.
    reg [7:0] mem [0:BYTES-1] /*verilator public*/;

    // -----------------------------------------------------------------------
    // Load the program
    // -----------------------------------------------------------------------

    reg [8*1024-1:0] program_file;
    integer latency;
    reg     trace;
    integer i;

    initial begin
        for (i = 0; i < BYTES; i = i + 1) begin
            mem[i] = 8'h00;
        end
        if ($value$plusargs("program=%s", program_file)) begin
            $display("[sim] loading %0s", program_file);
            $readmemh(program_file, mem);
        end
        else begin
            $display("[sim] no +program=<file.hex> given, memory starts empty");
        end
        if (!$value$plusargs("latency=%d", latency)) begin
            latency = 0;
        end
        trace = $test$plusargs("trace-mem");
    end

    // -----------------------------------------------------------------------
    // Helpers
    // -----------------------------------------------------------------------

    // Is this address inside the memory?
    function in_range(input [31:0] addr);
        begin
            in_range = (addr >= BASE) && ((addr - BASE) < BYTES);
        end
    endfunction

    // Offset of the 8-byte word that holds this address.
    function [31:0] word_offset(input [31:0] addr);
        begin
            word_offset = (addr - BASE) & 32'hFFFF_FFF8;
        end
    endfunction

    // Address of the next beat of a burst.
    //   burst 0 (FIXED): same address every beat
    //   burst 1 (INCR):  next aligned address
    //   burst 2 (WRAP):  next address, wrapping inside a (len+1)*size block
    function [31:0] next_addr(input [31:0] addr, input [2:0] size,
                              input [1:0] burst, input [7:0] len);
        reg [31:0] step;
        reg [31:0] block;
        begin
            step  = 32'd1 << size;
            block = step * ({24'd0, len} + 32'd1);
            if (burst == 2'd0) begin
                next_addr = addr;
            end
            else if (burst == 2'd2) begin
                next_addr = (addr & ~(block - 32'd1)) | ((addr + step) & (block - 32'd1));
            end
            else begin
                next_addr = (addr & ~(step - 32'd1)) + step;
            end
        end
    endfunction

    // -----------------------------------------------------------------------
    // Writes: take the address, then the data beats, then send the response
    // -----------------------------------------------------------------------

    localparam W_ADDR = 2'd0;
    localparam W_DATA = 2'd1;
    localparam W_RESP = 2'd2;

    reg [1:0]  wstate;
    reg [31:0] waddr;
    reg [7:0]  wlen;
    reg [2:0]  wsize;
    reg [1:0]  wburst;
    reg        werror;
    integer    wwait;
    integer    k;

    always @(*) begin
        aw_ready = (wstate == W_ADDR);
        w_ready  = (wstate == W_DATA);
        b_valid  = (wstate == W_RESP) && (wwait == 0);
        if (werror) begin
            b_resp = 2'b11;
        end
        else begin
            b_resp = 2'b00;
        end
    end

    always @(posedge clock) begin
        if (reset) begin
            wstate <= W_ADDR;
            wwait  <= 0;
            werror <= 1'b0;
            b_id   <= 8'd0;
        end
        else if (wstate == W_ADDR) begin
            if (aw_valid) begin
                if (trace) begin
                    $display("[mem] write 0x%h, %0d beat(s)", aw_addr, aw_len + 8'd1);
                end
                b_id   <= aw_id;
                waddr  <= aw_addr;
                wlen   <= aw_len;
                wsize  <= aw_size;
                wburst <= aw_burst;
                werror <= 1'b0;
                wstate <= W_DATA;
            end
        end
        else if (wstate == W_DATA) begin
            if (w_valid) begin
                if (in_range(waddr)) begin
                    for (k = 0; k < 8; k = k + 1) begin
                        if (w_strb[k]) begin
                            mem[word_offset(waddr) + k] <= w_data[8*k +: 8];
                        end
                    end
                end
                else begin
                    werror <= 1'b1;
                end
                waddr <= next_addr(waddr, wsize, wburst, wlen);
                if (w_last) begin
                    wwait  <= latency;
                    wstate <= W_RESP;
                end
            end
        end
        else begin
            if (wwait > 0) begin
                wwait <= wwait - 1;
            end
            else if (b_ready) begin
                wstate <= W_ADDR;
            end
        end
    end

    // -----------------------------------------------------------------------
    // Reads: take the address, wait (latency), then send the data beats
    // -----------------------------------------------------------------------

    localparam R_ADDR = 2'd0;
    localparam R_WAIT = 2'd1;
    localparam R_DATA = 2'd2;

    reg [1:0]  rstate;
    reg [31:0] raddr;
    reg [7:0]  rlen;
    reg [2:0]  rsize;
    reg [1:0]  rburst;
    reg [7:0]  rcount;
    integer    rwait;
    reg [31:0] roff;

    always @(*) begin
        ar_ready = (rstate == R_ADDR);
        r_valid  = (rstate == R_DATA);
        r_last   = (rcount == rlen);
        roff     = word_offset(raddr);
        if (in_range(raddr)) begin
            r_data = {mem[roff + 7], mem[roff + 6], mem[roff + 5], mem[roff + 4],
                      mem[roff + 3], mem[roff + 2], mem[roff + 1], mem[roff + 0]};
            r_resp = 2'b00;
        end
        else begin
            r_data = 64'd0;
            r_resp = 2'b11;
        end
    end

    always @(posedge clock) begin
        if (reset) begin
            rstate <= R_ADDR;
            rcount <= 8'd0;
            rlen   <= 8'd0;
            raddr  <= BASE;
            rwait  <= 0;
            r_id   <= 8'd0;
        end
        else if (rstate == R_ADDR) begin
            if (ar_valid) begin
                if (trace) begin
                    $display("[mem] read  0x%h, %0d beat(s)", ar_addr, ar_len + 8'd1);
                end
                r_id   <= ar_id;
                raddr  <= ar_addr;
                rlen   <= ar_len;
                rsize  <= ar_size;
                rburst <= ar_burst;
                rcount <= 8'd0;
                if (latency > 0) begin
                    rwait  <= latency;
                    rstate <= R_WAIT;
                end
                else begin
                    rstate <= R_DATA;
                end
            end
        end
        else if (rstate == R_WAIT) begin
            if (rwait <= 1) begin
                rstate <= R_DATA;
            end
            else begin
                rwait <= rwait - 1;
            end
        end
        else begin
            if (r_ready) begin
                if (rcount == rlen) begin
                    rstate <= R_ADDR;
                end
                else begin
                    rcount <= rcount + 8'd1;
                    raddr  <= next_addr(raddr, rsize, rburst, rlen);
                end
            end
        end
    end

endmodule
