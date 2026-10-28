// tb_dot8.v
//
// Testbench for the dot-product coprocessor, with no Rocket core attached.
//
// Part 1 tests the functional unit (dot8_unit) on its own.
// Part 2 tests the whole coprocessor (Dot8RoCC) by acting like the core:
//         it sends instructions and checks the replies.
//
// Run it with:  make        (Icarus Verilog)
//          or:  make verilator

module tb_dot8;

    // ------------------------------------------------------------------
    // Clock and reset
    //
    // The testbench only changes inputs on the falling edge of the clock,
    // so every simulator agrees on what the coprocessor sees at each
    // rising edge.
    // ------------------------------------------------------------------
    reg clock;
    reg reset;

    initial clock = 1'b0;
    always #5 clock = ~clock;

    integer errors;
    integer checks;

    // ------------------------------------------------------------------
    // Reference model: the answer, computed the slow obvious way
    // ------------------------------------------------------------------
    function signed [31:0] ref_dot8;
        input [63:0] x;
        input [63:0] y;
        integer i;
        reg signed [7:0] xi;
        reg signed [7:0] yi;
        begin
            ref_dot8 = 0;
            for (i = 0; i < 8; i = i + 1) begin
                xi = x >> (8 * i);
                yi = y >> (8 * i);
                ref_dot8 = ref_dot8 + xi * yi;
            end
        end
    endfunction

    // ------------------------------------------------------------------
    // Part 1: the functional unit by itself
    // ------------------------------------------------------------------
    reg  [63:0]        a;
    reg  [63:0]        b;
    wire signed [31:0] fu_sum;

    dot8_unit fu (
        .a   (a),
        .b   (b),
        .sum (fu_sum)
    );

    task check_fu;
        input [63:0]        ta;
        input [63:0]        tb_in;
        input signed [31:0] expected;
        begin
            a = ta;
            b = tb_in;
            #1;
            checks = checks + 1;
            if (fu_sum !== expected) begin
                errors = errors + 1;
                $display("FAIL unit: a=%h b=%h got %0d expected %0d", ta, tb_in, fu_sum, expected);
            end
        end
    endtask

    // ------------------------------------------------------------------
    // Part 2: the whole coprocessor, driven the way Rocket drives it
    // ------------------------------------------------------------------
    reg         cmd_valid;
    wire        cmd_ready;
    reg  [6:0]  cmd_funct;
    reg         cmd_xd;
    reg  [4:0]  cmd_rd;
    reg  [63:0] cmd_rs1;
    reg  [63:0] cmd_rs2;
    reg         resp_ready;
    wire        resp_valid;
    wire [4:0]  resp_rd;
    wire [63:0] resp_data;
    wire        busy;

    Dot8RoCC dut (
        .clock                    (clock),
        .reset                    (reset),
        .rocc_cmd_ready           (cmd_ready),
        .rocc_cmd_valid           (cmd_valid),
        .rocc_cmd_bits_inst_funct (cmd_funct),
        .rocc_cmd_bits_inst_xd    (cmd_xd),
        .rocc_cmd_bits_inst_rd    (cmd_rd),
        .rocc_cmd_bits_rs1        (cmd_rs1),
        .rocc_cmd_bits_rs2        (cmd_rs2),
        .rocc_resp_ready          (resp_ready),
        .rocc_resp_valid          (resp_valid),
        .rocc_resp_bits_rd        (resp_rd),
        .rocc_resp_bits_data      (resp_data),
        .rocc_busy                (busy)
    );

    // Count rising edges where an instruction was offered, and where one
    // was taken. During a back-to-back run the two must grow together.
    integer offered;
    integer taken;

    initial offered = 0;
    initial taken = 0;

    always @(posedge clock) begin
        if (cmd_valid) begin
            offered <= offered + 1;
        end
        if (cmd_valid && cmd_ready) begin
            taken <= taken + 1;
        end
    end

    localparam [6:0] CLEAR = 7'd0;
    localparam [6:0] MAC   = 7'd1;
    localparam [6:0] READ  = 7'd2;

    // Put one instruction on the port and wait until the coprocessor will
    // take it at the next rising edge. The instruction stays on the port, so
    // calling send() again right away gives back-to-back instructions.
    // Call idle() when the burst is finished.
    task send;
        input [6:0]  funct;
        input        xd;
        input [4:0]  rd;
        input [63:0] rs1;
        input [63:0] rs2;
        begin
            @(negedge clock);
            cmd_valid = 1'b1;
            cmd_funct = funct;
            cmd_xd    = xd;
            cmd_rd    = rd;
            cmd_rs1   = rs1;
            cmd_rs2   = rs2;
            while (!cmd_ready) @(negedge clock);
        end
    endtask

    task idle;
        begin
            @(negedge clock);
            cmd_valid = 1'b0;
        end
    endtask

    // Wait for a reply and check it.
    task expect_reply;
        input [4:0]         rd;
        input signed [31:0] expected;
        reg   [63:0]        expected64;
        begin
            expected64 = expected;   // sign-extends to 64 bits
            while (!resp_valid) @(negedge clock);
            checks = checks + 1;
            if (resp_data !== expected64 || resp_rd !== rd) begin
                errors = errors + 1;
                $display("FAIL reply: rd=%0d data=%0d, expected rd=%0d data=%0d",
                         resp_rd, $signed(resp_data), rd, expected);
            end
            if (resp_ready) begin
                @(posedge clock);   // the coprocessor hands the reply over here
                @(negedge clock);
            end
        end
    endtask

    task read_and_check;
        input signed [31:0] expected;
        begin
            send(READ, 1'b1, 5'd10, 64'd0, 64'd0);
            idle();
            expect_reply(5'd10, expected);
        end
    endtask

    // Repeat one 8-bit value in all eight lanes of a 64-bit word.
    function [63:0] fill8;
        input [7:0] v;
        begin
            fill8 = {v, v, v, v, v, v, v, v};
        end
    endfunction

    // ------------------------------------------------------------------
    // The tests
    // ------------------------------------------------------------------
    integer i;
    integer offered_before;
    integer taken_before;
    reg signed [31:0] model_total;
    reg [63:0] ra;
    reg [63:0] rb;
    reg [63:0] held;

    initial begin
        errors     = 0;
        checks     = 0;
        cmd_valid  = 1'b0;
        cmd_funct  = 7'd0;
        cmd_xd     = 1'b0;
        cmd_rd     = 5'd0;
        cmd_rs1    = 64'd0;
        cmd_rs2    = 64'd0;
        resp_ready = 1'b1;
        reset      = 1'b1;
        a          = 64'd0;
        b          = 64'd0;

        // ---------------- Part 1: functional unit ----------------
        $display("Part 1: functional unit");

        // 1. All zeros.
        check_fu(64'd0, 64'd0, 0);

        // 2. One lane at a time: 3 * 5 = 15 in lane i, zero everywhere else.
        //    Catches swapped or miswired lanes.
        for (i = 0; i < 8; i = i + 1) begin
            check_fu(64'd3 << (8 * i), 64'd5 << (8 * i), 15);
        end

        // 3. Largest positive: 127 * 127 in every lane.
        check_fu(fill8(8'h7F), fill8(8'h7F), 129032);

        // 4. Largest product: -128 * -128 in every lane.
        check_fu(fill8(8'h80), fill8(8'h80), 131072);

        // 5. Most negative: -128 * 127 in every lane.
        check_fu(fill8(8'h80), fill8(8'h7F), -130048);

        // 6. Mixed signs inside one word: lanes are 1, -1, 2, -2, 3, -3, 4, -4
        //    times all 10s. Sum is 0.
        check_fu(64'hFC04_FD03_FE02_FF01, fill8(8'd10), 0);

        // 7. Random words against the reference model.
        for (i = 0; i < 2000; i = i + 1) begin
            ra = {$random, $random};
            rb = {$random, $random};
            check_fu(ra, rb, ref_dot8(ra, rb));
        end

        // ---------------- Part 2: whole coprocessor ----------------
        $display("Part 2: coprocessor");

        repeat (3) @(posedge clock);
        @(negedge clock);
        reset = 1'b0;

        // 8. After reset the total reads 0.
        read_and_check(0);

        // 9. One multiply-accumulate.
        send(MAC, 1'b0, 5'd0, fill8(8'd2), fill8(8'd3));
        idle();
        read_and_check(48);

        // 10. Clear really clears.
        send(CLEAR, 1'b0, 5'd0, 64'd0, 64'd0);
        idle();
        read_and_check(0);

        // 11. Long run: 98 back-to-back instructions at the largest product.
        //     98 * 8 = 784 pairs, one full neuron of the digit network.
        //     98 * 131072 = 12,845,056, which still fits in 32 bits.
        //     Also checks that one instruction is taken every cycle.
        offered_before = offered;
        taken_before   = taken;
        for (i = 0; i < 98; i = i + 1) begin
            send(MAC, 1'b0, 5'd0, fill8(8'h80), fill8(8'h80));
        end
        idle();
        checks = checks + 1;
        if (offered - offered_before != 98 || taken - taken_before != 98) begin
            errors = errors + 1;
            $display("FAIL throughput: 98 instructions took %0d cycles", offered - offered_before);
        end
        read_and_check(12845056);

        // 12. Reading does not change the total.
        read_and_check(12845056);

        // 13. Random back-to-back run against a running model.
        send(CLEAR, 1'b0, 5'd0, 64'd0, 64'd0);
        model_total = 0;
        for (i = 0; i < 200; i = i + 1) begin
            ra = {$random, $random};
            rb = {$random, $random};
            model_total = model_total + ref_dot8(ra, rb);
            send(MAC, 1'b0, 5'd0, ra, rb);
        end
        idle();
        read_and_check(model_total);

        // 14. The core is slow to take a reply. The coprocessor must hold
        //     the reply steady and refuse new instructions until it is taken.
        resp_ready = 1'b0;
        send(READ, 1'b1, 5'd7, 64'd0, 64'd0);
        idle();
        while (!resp_valid) @(negedge clock);
        held = resp_data;
        repeat (5) begin
            @(negedge clock);
            checks = checks + 1;
            if (!resp_valid || cmd_ready || resp_data !== held || !busy) begin
                errors = errors + 1;
                $display("FAIL backpressure: valid=%b ready=%b busy=%b", resp_valid, cmd_ready, busy);
            end
        end
        resp_ready = 1'b1;
        @(posedge clock);
        @(negedge clock);
        checks = checks + 1;
        if (resp_valid || !cmd_ready) begin
            errors = errors + 1;
            $display("FAIL backpressure release");
        end

        // 15. An instruction with xd set always gets an answer, so the core
        //     never hangs. A multiply-accumulate with xd set returns the
        //     total from before it was added.
        send(CLEAR, 1'b0, 5'd0, 64'd0, 64'd0);
        send(MAC, 1'b0, 5'd0, fill8(8'd1), fill8(8'd1));   // total = 8
        send(MAC, 1'b1, 5'd3, fill8(8'd1), fill8(8'd1));   // replies 8, total = 16
        idle();
        expect_reply(5'd3, 8);
        read_and_check(16);

        // ---------------- Done ----------------
        if (errors == 0) begin
            $display("ALL %0d CHECKS PASSED", checks);
        end
        else begin
            $display("%0d OF %0d CHECKS FAILED", errors, checks);
        end
        $finish;
    end

endmodule
