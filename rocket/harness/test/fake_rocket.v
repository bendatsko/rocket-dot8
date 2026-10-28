// fake_rocket.v - a stand-in for the Rocket core, for testing the harness.
//
// Same ports as the real RocketTop. Instead of running a program it walks
// through a fixed list of memory-port and I/O-port transfers and checks the
// answers: program loading, full and partial writes, data sent before the
// address, wrapping bursts, out-of-range addresses, and the console. It then
// prints "harness ok" through the console and exits with code 42.
//
// Signals change only on the falling clock edge and are checked there, so
// there are no races with the harness, which acts on the rising edge.
//
// Run it with: make test (in rocket/)

module RocketTop (
    input             clock,
    input             reset,
    output reg mem_aw_valid,
    input      mem_aw_ready,
    output reg [7:0] mem_aw_id,
    output reg [31:0] mem_aw_addr,
    output reg [7:0] mem_aw_len,
    output reg [2:0] mem_aw_size,
    output reg [1:0] mem_aw_burst,
    output reg mem_w_valid,
    input      mem_w_ready,
    output reg [63:0] mem_w_data,
    output reg [7:0] mem_w_strb,
    output reg mem_w_last,
    input      mem_b_valid,
    output reg mem_b_ready,
    input      [7:0] mem_b_id,
    input      [1:0] mem_b_resp,
    output reg mem_ar_valid,
    input      mem_ar_ready,
    output reg [7:0] mem_ar_id,
    output reg [31:0] mem_ar_addr,
    output reg [7:0] mem_ar_len,
    output reg [2:0] mem_ar_size,
    output reg [1:0] mem_ar_burst,
    input      mem_r_valid,
    output reg mem_r_ready,
    input      [7:0] mem_r_id,
    input      [63:0] mem_r_data,
    input      [1:0] mem_r_resp,
    input      mem_r_last,
    output reg mmio_aw_valid,
    input      mmio_aw_ready,
    output reg [7:0] mmio_aw_id,
    output reg [31:0] mmio_aw_addr,
    output reg [7:0] mmio_aw_len,
    output reg [2:0] mmio_aw_size,
    output reg [1:0] mmio_aw_burst,
    output reg mmio_w_valid,
    input      mmio_w_ready,
    output reg [63:0] mmio_w_data,
    output reg [7:0] mmio_w_strb,
    output reg mmio_w_last,
    input      mmio_b_valid,
    output reg mmio_b_ready,
    input      [7:0] mmio_b_id,
    input      [1:0] mmio_b_resp,
    output reg mmio_ar_valid,
    input      mmio_ar_ready,
    output reg [7:0] mmio_ar_id,
    output reg [31:0] mmio_ar_addr,
    output reg [7:0] mmio_ar_len,
    output reg [2:0] mmio_ar_size,
    output reg [1:0] mmio_ar_burst,
    input      mmio_r_valid,
    output reg mmio_r_ready,
    input      [7:0] mmio_r_id,
    input      [63:0] mmio_r_data,
    input      [1:0] mmio_r_resp,
    input      mmio_r_last
);

    integer    errors;
    reg [63:0] got [0:15];
    reg [1:0]  got_resp [0:15];
    reg [1:0]  last_bresp;
    integer    i;

    task check(input ok, input [8*48-1:0] what);
        begin
            if (!ok) begin
                errors = errors + 1;
                $display("[harness test] FAIL: %0s", what);
            end
        end
    endtask

    // Write len+1 beats on the memory port. Beat i carries first + i*step.
    // If data_first is 1, the first beat is offered two cycles before the
    // address (AXI allows that).
    task mem_write(input [31:0] addr, input [7:0] len, input [2:0] size,
                   input [7:0] strb, input [63:0] first, input [63:0] step,
                   input data_first);
        integer beat;
        begin
            @(negedge clock);
            if (data_first) begin
                mem_w_valid = 1;
                mem_w_data  = first;
                mem_w_strb  = strb;
                mem_w_last  = (len == 0);
                @(negedge clock);
                @(negedge clock);
            end
            mem_aw_valid = 1;
            mem_aw_id    = 8'd5;
            mem_aw_addr  = addr;
            mem_aw_len   = len;
            mem_aw_size  = size;
            mem_aw_burst = 2'd1;
            while (!mem_aw_ready) @(negedge clock);
            @(negedge clock);
            mem_aw_valid = 0;
            for (beat = 0; beat <= len; beat = beat + 1) begin
                mem_w_valid = 1;
                mem_w_data  = first + beat * step;
                mem_w_strb  = strb;
                mem_w_last  = (beat == len);
                while (!mem_w_ready) @(negedge clock);
                @(negedge clock);
            end
            mem_w_valid = 0;
            mem_w_last  = 0;
            mem_b_ready = 1;
            while (!mem_b_valid) @(negedge clock);
            last_bresp = mem_b_resp;
            check(mem_b_id == 8'd5, "write response id");
            @(negedge clock);
            mem_b_ready = 0;
        end
    endtask

    // Read len+1 beats on the memory port into got[].
    task mem_read(input [31:0] addr, input [7:0] len, input [2:0] size, input [1:0] burst);
        integer beat;
        begin
            @(negedge clock);
            mem_ar_valid = 1;
            mem_ar_id    = 8'd9;
            mem_ar_addr  = addr;
            mem_ar_len   = len;
            mem_ar_size  = size;
            mem_ar_burst = burst;
            while (!mem_ar_ready) @(negedge clock);
            @(negedge clock);
            mem_ar_valid = 0;
            mem_r_ready  = 1;
            for (beat = 0; beat <= len; beat = beat + 1) begin
                while (!mem_r_valid) @(negedge clock);
                got[beat]      = mem_r_data;
                got_resp[beat] = mem_r_resp;
                check(mem_r_id == 8'd9, "read id");
                check(mem_r_last == (beat == len), "read last flag");
                @(negedge clock);
            end
            mem_r_ready = 0;
        end
    endtask

    // One 8-byte write on the I/O port.
    task mmio_write(input [31:0] addr, input [63:0] data);
        begin
            @(negedge clock);
            mmio_aw_valid = 1;
            mmio_aw_id    = 8'd3;
            mmio_aw_addr  = addr;
            mmio_aw_len   = 8'd0;
            mmio_aw_size  = 3'd3;
            mmio_aw_burst = 2'd1;
            while (!mmio_aw_ready) @(negedge clock);
            @(negedge clock);
            mmio_aw_valid = 0;
            mmio_w_valid  = 1;
            mmio_w_data   = data;
            mmio_w_strb   = 8'hFF;
            mmio_w_last   = 1;
            while (!mmio_w_ready) @(negedge clock);
            @(negedge clock);
            mmio_w_valid = 0;
            mmio_w_last  = 0;
            mmio_b_ready = 1;
            while (!mmio_b_valid) @(negedge clock);
            check(mmio_b_id == 8'd3, "I/O write response id");
            @(negedge clock);
            mmio_b_ready = 0;
        end
    endtask

    // One 8-byte read on the I/O port into got[0].
    task mmio_read(input [31:0] addr);
        begin
            @(negedge clock);
            mmio_ar_valid = 1;
            mmio_ar_id    = 8'd4;
            mmio_ar_addr  = addr;
            mmio_ar_len   = 8'd0;
            mmio_ar_size  = 3'd3;
            mmio_ar_burst = 2'd1;
            while (!mmio_ar_ready) @(negedge clock);
            @(negedge clock);
            mmio_ar_valid = 0;
            mmio_r_ready  = 1;
            while (!mmio_r_valid) @(negedge clock);
            got[0] = mmio_r_data;
            check(mmio_r_id == 8'd4, "I/O read id");
            check(mmio_r_last == 1'b1, "I/O read last flag");
            @(negedge clock);
            mmio_r_ready = 0;
        end
    endtask

    task print_char(input [7:0] c);
        begin
            mmio_write(32'h6000_0000, {8'd1, 8'd1, 40'd0, c});
        end
    endtask

    localparam [63:0] ONES = 64'h1111_1111_1111_1111;

    initial begin
        mem_aw_valid = 0;
        mem_aw_id = 0;
        mem_aw_addr = 0;
        mem_aw_len = 0;
        mem_aw_size = 0;
        mem_aw_burst = 0;
        mem_w_valid = 0;
        mem_w_data = 0;
        mem_w_strb = 0;
        mem_w_last = 0;
        mem_b_ready = 0;
        mem_ar_valid = 0;
        mem_ar_id = 0;
        mem_ar_addr = 0;
        mem_ar_len = 0;
        mem_ar_size = 0;
        mem_ar_burst = 0;
        mem_r_ready = 0;
        mmio_aw_valid = 0;
        mmio_aw_id = 0;
        mmio_aw_addr = 0;
        mmio_aw_len = 0;
        mmio_aw_size = 0;
        mmio_aw_burst = 0;
        mmio_w_valid = 0;
        mmio_w_data = 0;
        mmio_w_strb = 0;
        mmio_w_last = 0;
        mmio_b_ready = 0;
        mmio_ar_valid = 0;
        mmio_ar_id = 0;
        mmio_ar_addr = 0;
        mmio_ar_len = 0;
        mmio_ar_size = 0;
        mmio_ar_burst = 0;
        mmio_r_ready = 0;
        errors = 0;

        while (reset) @(negedge clock);
        @(negedge clock);

        // 1. The program file was loaded: test.hex holds bytes 00, 01, 02, ...
        mem_read(32'h8000_0000, 8'd1, 3'd3, 2'd1);
        check(got[0] == 64'h0706_0504_0302_0100, "program load, word 0");
        check(got[1] == 64'h0f0e_0d0c_0b0a_0908, "program load, word 1");
        check(got_resp[0] == 2'b00, "program load, response");

        // 2. A full cache line (8 beats), then read it back.
        mem_write(32'h8000_0100, 8'd7, 3'd3, 8'hFF, ONES, ONES, 0);
        check(last_bresp == 2'b00, "line write, response");
        mem_read(32'h8000_0100, 8'd7, 3'd3, 2'd1);
        for (i = 0; i < 8; i = i + 1) begin
            check(got[i] == ONES * (i + 1), "line read back");
        end

        // 3. A 4-byte write into the upper half of a word.
        mem_write(32'h8000_0104, 8'd0, 3'd2, 8'hF0, 64'hDEAD_BEEF_0000_0000, 64'd0, 0);
        mem_read(32'h8000_0100, 8'd0, 3'd3, 2'd1);
        check(got[0] == 64'hDEAD_BEEF_1111_1111, "partial write");

        // 4. Data offered before the address.
        mem_write(32'h8000_0200, 8'd1, 3'd3, 8'hFF, 64'hA5A5_0000_0000_0001, 64'd1, 1);
        mem_read(32'h8000_0200, 8'd1, 3'd3, 2'd1);
        check(got[0] == 64'hA5A5_0000_0000_0001, "data before address, beat 0");
        check(got[1] == 64'hA5A5_0000_0000_0002, "data before address, beat 1");

        // 5. Wrapping burst: 4 beats from 0x110 visit 0x110, 0x118, 0x100, 0x108.
        mem_read(32'h8000_0110, 8'd3, 3'd3, 2'd2);
        check(got[0] == ONES * 3, "wrap beat 0");
        check(got[1] == ONES * 4, "wrap beat 1");
        check(got[2] == 64'hDEAD_BEEF_1111_1111, "wrap beat 2");
        check(got[3] == ONES * 2, "wrap beat 3");

        // 6. Just past the end of the 16 MB: error response, nothing written.
        mem_read(32'h8100_0000, 8'd0, 3'd3, 2'd1);
        check(got_resp[0] == 2'b11, "read past the end");
        mem_write(32'h8100_0000, 8'd0, 3'd3, 8'hFF, 64'd1, 64'd0, 0);
        check(last_bresp == 2'b11, "write past the end");

        // 7. Console: tohost reads as 0, then print a line.
        mmio_read(32'h6000_0000);
        check(got[0] == 64'd0, "tohost reads 0");

        if (errors == 0) begin
            print_char("h"); print_char("a"); print_char("r"); print_char("n");
            print_char("e"); print_char("s"); print_char("s"); print_char(" ");
            print_char("o"); print_char("k"); print_char(8'h0a);
            mmio_write(32'h6000_0000, (64'd42 << 1) | 64'd1);
        end
        else begin
            $display("[harness test] %0d check(s) failed", errors);
            mmio_write(32'h6000_0000, (64'd1 << 1) | 64'd1);
        end
    end

endmodule
