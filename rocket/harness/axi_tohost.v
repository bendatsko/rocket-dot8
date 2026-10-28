// axi_tohost.v - lets the program print and exit (the simulated "console").
//
// Connects to Rocket's AXI4 I/O port (addresses 0x6000_0000 - 0x7fff_ffff),
// which Rocket never caches. The program writes 64-bit commands to tohost
// (0x6000_0000, see sw/rt/link.ld):
//   (1 << 56) | (1 << 48) | c   print character c
//   (n << 1) | 1                exit with code n
// This is the same HTIF protocol Spike uses, so one program runs on both.
//
// Every read on this port returns 0. The program reads tohost before each
// command to check that the previous one was taken; 0 means it was.
//
// +trace-mem prints every request on this port too.

module axi_tohost #(
    parameter [31:0] TOHOST = 32'h6000_0000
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
    output reg        r_last,

    // The program has exited, with this code.
    output reg        done,
    output reg [31:0] exit_code
);

    // -----------------------------------------------------------------------
    // Writes
    // -----------------------------------------------------------------------

    localparam W_ADDR = 2'd0;
    localparam W_DATA = 2'd1;
    localparam W_RESP = 2'd2;

    reg [1:0]  wstate;
    reg [31:0] waddr;
    reg        trace;

    initial begin
        trace = $test$plusargs("trace-mem");
    end

    always @(*) begin
        aw_ready = (wstate == W_ADDR);
        w_ready  = (wstate == W_DATA);
        b_valid  = (wstate == W_RESP);
        b_resp   = 2'b00;
    end

    always @(posedge clock) begin
        if (reset) begin
            wstate    <= W_ADDR;
            b_id      <= 8'd0;
            done      <= 1'b0;
            exit_code <= 32'd0;
        end
        else if (wstate == W_ADDR) begin
            if (aw_valid) begin
                if (trace) begin
                    $display("[io]  write 0x%h", aw_addr);
                end
                b_id   <= aw_id;
                waddr  <= aw_addr;
                wstate <= W_DATA;
            end
        end
        else if (wstate == W_DATA) begin
            if (w_valid) begin
                if ((waddr & 32'hFFFF_FFF8) == TOHOST && w_strb == 8'hFF) begin
                    if (w_data[63:56] == 8'd1 && w_data[55:48] == 8'd1) begin
                        $write("%c", w_data[7:0]);
                        if (w_data[7:0] == 8'h0a) begin
                            $fflush;
                        end
                    end
                    else if (w_data[63:48] == 16'd0 && w_data[0] == 1'b1) begin
                        done      <= 1'b1;
                        exit_code <= w_data[32:1];
                    end
                    else begin
                        $display("[sim] tohost: command 0x%h is not supported", w_data);
                    end
                end
                // Bursts on this port are unusual; step through them anyway.
                waddr <= waddr + 32'd8;
                if (w_last) begin
                    wstate <= W_RESP;
                end
            end
        end
        else begin
            if (b_ready) begin
                wstate <= W_ADDR;
            end
        end
    end

    // -----------------------------------------------------------------------
    // Reads: always 0
    // -----------------------------------------------------------------------

    reg       rbusy;
    reg [7:0] rlen;
    reg [7:0] rcount;

    always @(*) begin
        ar_ready = !rbusy;
        r_valid  = rbusy;
        r_data   = 64'd0;
        r_resp   = 2'b00;
        r_last   = (rcount == rlen);
    end

    always @(posedge clock) begin
        if (reset) begin
            rbusy  <= 1'b0;
            rlen   <= 8'd0;
            rcount <= 8'd0;
            r_id   <= 8'd0;
        end
        else if (!rbusy) begin
            if (ar_valid) begin
                if (trace) begin
                    $display("[io]  read  0x%h", ar_addr);
                end
                r_id   <= ar_id;
                rlen   <= ar_len;
                rcount <= 8'd0;
                rbusy  <= 1'b1;
            end
        end
        else begin
            if (r_ready) begin
                if (rcount == rlen) begin
                    rbusy <= 1'b0;
                end
                else begin
                    rcount <= rcount + 8'd1;
                end
            end
        end
    end

endmodule
