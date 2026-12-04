// Dot8RoCC.v
//
// An 8-wide dot-product coprocessor for the Rocket core, attached through
// Rocket's coprocessor port (RoCC).
//
// Two modules live in this one file, because Rocket's black-box loader reads
// exactly one Verilog file:
//
//   dot8_unit  The functional unit. Multiplies eight pairs of signed 8-bit
//              numbers and adds the eight products. Pure logic, no clock.
//              This is the only module to synthesize for area and timing.
//
//   Dot8RoCC   The coprocessor. Takes instructions from Rocket, keeps a
//              32-bit running total, and sends the total back on request.
//              Its port list must match rocket-chip's RoccBlackBox.v
//              exactly, so it is copied from that file unchanged.
//
// Instructions (all use the custom-0 opcode, 0x0B; funct7 picks the operation)
//
//   funct7 = 0   CLEAR   total = 0
//   funct7 = 1   MAC     total = total + dot8(rs1, rs2)
//   funct7 = 2   READ    rd = total (sign-extended to 64 bits)
//
// Any instruction with the xd bit set gets a reply holding the total, so the
// core never waits forever on a register it asked for.

module dot8_unit (
    input  [63:0]        a,     // eight signed 8-bit numbers, number 0 in bits 7:0
    input  [63:0]        b,     // eight signed 8-bit numbers, number 0 in bits 7:0
    output signed [31:0] sum    // a0*b0 + a1*b1 + ... + a7*b7
);
    // Each product of two 8-bit numbers fits in 16 bits.
    wire signed [15:0] p0 = $signed(a[ 7: 0]) * $signed(b[ 7: 0]);
    wire signed [15:0] p1 = $signed(a[15: 8]) * $signed(b[15: 8]);
    wire signed [15:0] p2 = $signed(a[23:16]) * $signed(b[23:16]);
    wire signed [15:0] p3 = $signed(a[31:24]) * $signed(b[31:24]);
    wire signed [15:0] p4 = $signed(a[39:32]) * $signed(b[39:32]);
    wire signed [15:0] p5 = $signed(a[47:40]) * $signed(b[47:40]);
    wire signed [15:0] p6 = $signed(a[55:48]) * $signed(b[55:48]);
    wire signed [15:0] p7 = $signed(a[63:56]) * $signed(b[63:56]);

    // Adder tree: four adds, then two, then one. Each level is one bit
    // wider than the last (sign bit copied), so nothing can overflow:
    // the largest possible total, 8 * (-128 * -128) = 131072, fits in 19 bits.
    wire [16:0] s01 = {p0[15], p0} + {p1[15], p1};
    wire [16:0] s23 = {p2[15], p2} + {p3[15], p3};
    wire [16:0] s45 = {p4[15], p4} + {p5[15], p5};
    wire [16:0] s67 = {p6[15], p6} + {p7[15], p7};
    wire [17:0] s03 = {s01[16], s01} + {s23[16], s23};
    wire [17:0] s47 = {s45[16], s45} + {s67[16], s67};
    wire [18:0] s07 = {s03[17], s03} + {s47[17], s47};

    assign sum = {{13{s07[18]}}, s07};
endmodule

// Parameter and port list copied from rocket-chip's RoccBlackBox.v (commit
// ece7b9ad, the one Chipyard 1.15.0 uses), which is licensed under the
// Apache License 2.0 (LICENSE.SiFive in rocket-chip). The body is new.
module Dot8RoCC
  #( parameter xLen = 64,
     PRV_SZ = 2,
     coreMaxAddrBits = 40,
     dcacheReqTagBits = 9,
     M_SZ = 5,
     mem_req_bits_size_width = 2,
     coreDataBits = 64,
     coreDataBytes = 8,
     paddrBits = 32,
     vaddrBitsExtended = 40,
     FPConstants_RM_SZ = 3,
     fLen = 64,
     FPConstants_FLAGS_SZ  = 5)
  ( input clock,
    input                                reset,
    output                               rocc_cmd_ready,
    input                                rocc_cmd_valid,
    input [6:0]                          rocc_cmd_bits_inst_funct,
    input [4:0]                          rocc_cmd_bits_inst_rs2,
    input [4:0]                          rocc_cmd_bits_inst_rs1,
    input                                rocc_cmd_bits_inst_xd,
    input                                rocc_cmd_bits_inst_xs1,
    input                                rocc_cmd_bits_inst_xs2,
    input [4:0]                          rocc_cmd_bits_inst_rd,
    input [6:0]                          rocc_cmd_bits_inst_opcode,
    input [xLen-1:0]                     rocc_cmd_bits_rs1,
    input [xLen-1:0]                     rocc_cmd_bits_rs2,
    input                                rocc_cmd_bits_status_debug,
    input                                rocc_cmd_bits_status_cease,
    input                                rocc_cmd_bits_status_wfi,
    input [31:0]                         rocc_cmd_bits_status_isa,
    input [PRV_SZ-1:0]                   rocc_cmd_bits_status_dprv,
    input                                rocc_cmd_bits_status_dv,
    input [PRV_SZ-1:0]                   rocc_cmd_bits_status_prv,
    input                                rocc_cmd_bits_status_v,
    input                                rocc_cmd_bits_status_sd,
    input [22:0]                         rocc_cmd_bits_status_zero2,
    input                                rocc_cmd_bits_status_mpv,
    input                                rocc_cmd_bits_status_gva,
    input                                rocc_cmd_bits_status_mbe,
    input                                rocc_cmd_bits_status_sbe,
    input [1:0]                          rocc_cmd_bits_status_sxl,
    input [1:0]                          rocc_cmd_bits_status_uxl,
    input                                rocc_cmd_bits_status_sd_rv32,
    input [7:0]                          rocc_cmd_bits_status_zero1,
    input                                rocc_cmd_bits_status_tsr,
    input                                rocc_cmd_bits_status_tw,
    input                                rocc_cmd_bits_status_tvm,
    input                                rocc_cmd_bits_status_mxr,
    input                                rocc_cmd_bits_status_sum,
    input                                rocc_cmd_bits_status_mprv,
    input [1:0]                          rocc_cmd_bits_status_xs,
    input [1:0]                          rocc_cmd_bits_status_fs,
    input [1:0]                          rocc_cmd_bits_status_vs,
    input [1:0]                          rocc_cmd_bits_status_mpp,
    input [0:0]                          rocc_cmd_bits_status_spp,
    input                                rocc_cmd_bits_status_mpie,
    input                                rocc_cmd_bits_status_ube,
    input                                rocc_cmd_bits_status_spie,
    input                                rocc_cmd_bits_status_upie,
    input                                rocc_cmd_bits_status_mie,
    input                                rocc_cmd_bits_status_hie,
    input                                rocc_cmd_bits_status_sie,
    input                                rocc_cmd_bits_status_uie,
    input                                rocc_resp_ready,
    output                               rocc_resp_valid,
    output [4:0]                         rocc_resp_bits_rd,
    output [xLen-1:0]                    rocc_resp_bits_data,
    input                                rocc_mem_req_ready,
    output                               rocc_mem_req_valid,
    output [coreMaxAddrBits-1:0]         rocc_mem_req_bits_addr,
    output [dcacheReqTagBits-1:0]        rocc_mem_req_bits_tag,
    output [M_SZ-1:0]                    rocc_mem_req_bits_cmd,
    output [mem_req_bits_size_width-1:0] rocc_mem_req_bits_size,
    output                               rocc_mem_req_bits_signed,
    output                               rocc_mem_req_bits_phys,
    output                               rocc_mem_req_bits_no_alloc,
    output                               rocc_mem_req_bits_no_xcpt,
    output                               rocc_mem_req_bits_no_resp,
    output [1:0]                         rocc_mem_req_bits_dprv,
    output                               rocc_mem_req_bits_dv,
    output [coreDataBits-1:0]            rocc_mem_req_bits_data,
    output [coreDataBytes-1:0]           rocc_mem_req_bits_mask,
    output                               rocc_mem_s1_kill,
    output [coreDataBits-1:0]            rocc_mem_s1_data_data,
    output [coreDataBytes-1:0]           rocc_mem_s1_data_mask,
    input                                rocc_mem_s2_nack,
    input                                rocc_mem_s2_nack_cause_raw,
    output                               rocc_mem_s2_kill,
    input                                rocc_mem_s2_uncached,
    input [paddrBits-1:0]                rocc_mem_s2_paddr,
    input [vaddrBitsExtended-1:0]        rocc_mem_s2_gpa,
    input                                rocc_mem_s2_gpa_is_pte,
    input                                rocc_mem_resp_valid,
    input [coreMaxAddrBits-1:0]          rocc_mem_resp_bits_addr,
    input [dcacheReqTagBits-1:0]         rocc_mem_resp_bits_tag,
    input [M_SZ-1:0]                     rocc_mem_resp_bits_cmd,
    input [mem_req_bits_size_width-1:0]  rocc_mem_resp_bits_size,
    input                                rocc_mem_resp_bits_signed,
    input [coreDataBits-1:0]             rocc_mem_resp_bits_data,
    input [coreDataBytes-1:0]            rocc_mem_resp_bits_mask,
    input                                rocc_mem_resp_bits_replay,
    input                                rocc_mem_resp_bits_has_data,
    input [coreDataBits-1:0]             rocc_mem_resp_bits_data_word_bypass,
    input [coreDataBits-1:0]             rocc_mem_resp_bits_data_raw,
    input [coreDataBits-1:0]             rocc_mem_resp_bits_store_data,
    input [1:0]                          rocc_mem_resp_bits_dprv,
    input                                rocc_mem_resp_bits_dv,
    input                                rocc_mem_replay_next,
    input                                rocc_mem_s2_xcpt_ma_ld,
    input                                rocc_mem_s2_xcpt_ma_st,
    input                                rocc_mem_s2_xcpt_pf_ld,
    input                                rocc_mem_s2_xcpt_pf_st,
    input                                rocc_mem_s2_xcpt_gf_ld,
    input                                rocc_mem_s2_xcpt_gf_st,
    input                                rocc_mem_s2_xcpt_ae_ld,
    input                                rocc_mem_s2_xcpt_ae_st,
    input                                rocc_mem_ordered,
    input                                rocc_mem_store_pending,
    input                                rocc_mem_perf_acquire,
    input                                rocc_mem_perf_release,
    input                                rocc_mem_perf_grant,
    input                                rocc_mem_perf_tlbMiss,
    input                                rocc_mem_perf_blocked,
    input                                rocc_mem_perf_canAcceptStoreThenLoad,
    input                                rocc_mem_perf_canAcceptStoreThenRMW,
    input                                rocc_mem_perf_canAcceptLoadThenLoad,
    input                                rocc_mem_perf_storeBufferEmptyAfterLoad,
    input                                rocc_mem_perf_storeBufferEmptyAfterStore,
    output                               rocc_mem_keep_clock_enabled,
    input                                rocc_mem_clock_enabled,
    output                               rocc_busy,
    output                               rocc_interrupt,
    input                                rocc_exception,
    input                                rocc_fpu_req_ready,
    output                               rocc_fpu_req_valid,
    output                               rocc_fpu_req_bits_ldst,
    output                               rocc_fpu_req_bits_wen,
    output                               rocc_fpu_req_bits_ren1,
    output                               rocc_fpu_req_bits_ren2,
    output                               rocc_fpu_req_bits_ren3,
    output                               rocc_fpu_req_bits_swap12,
    output                               rocc_fpu_req_bits_swap23,
    output [1:0]                         rocc_fpu_req_bits_typeTagIn,
    output [1:0]                         rocc_fpu_req_bits_typeTagOut,
    output                               rocc_fpu_req_bits_fromint,
    output                               rocc_fpu_req_bits_toint,
    output                               rocc_fpu_req_bits_fastpipe,
    output                               rocc_fpu_req_bits_fma,
    output                               rocc_fpu_req_bits_div,
    output                               rocc_fpu_req_bits_sqrt,
    output                               rocc_fpu_req_bits_wflags,
    output [FPConstants_RM_SZ-1:0]       rocc_fpu_req_bits_rm,
    output [1:0]                         rocc_fpu_req_bits_fmaCmd,
    output [1:0]                         rocc_fpu_req_bits_typ,
    output [1:0]                         rocc_fpu_req_bits_fmt,
    output [fLen:0]                      rocc_fpu_req_bits_in1,
    output [fLen:0]                      rocc_fpu_req_bits_in2,
    output [fLen:0]                      rocc_fpu_req_bits_in3,
    output                               rocc_fpu_req_bits_vec,
    output                               rocc_fpu_resp_ready,
    input                                rocc_fpu_resp_valid,
    input [fLen:0]                       rocc_fpu_resp_bits_data,
    input [FPConstants_FLAGS_SZ-1:0]     rocc_fpu_resp_bits_exc );

    // ------------------------------------------------------------------
    // Operation codes (funct7 field of the instruction)
    // ------------------------------------------------------------------
    localparam [6:0] FUNCT_CLEAR = 7'd0;
    localparam [6:0] FUNCT_MAC   = 7'd1;
    // READ (funct7 = 2) needs no case of its own: it is sent with the xd bit
    // set, and every instruction with xd set is answered with the total.

    // ------------------------------------------------------------------
    // The functional unit works directly on the two register values
    // that arrive with each instruction.
    // ------------------------------------------------------------------
    wire signed [31:0] dot8_sum;

    dot8_unit fu (
        .a   (rocc_cmd_bits_rs1),
        .b   (rocc_cmd_bits_rs2),
        .sum (dot8_sum)
    );

    // ------------------------------------------------------------------
    // Running total and the reply to the core
    // ------------------------------------------------------------------
    reg [31:0] total;
    reg        reply_valid;
    reg [4:0]  reply_rd;
    reg [31:0] reply_data;

    // Take a new instruction only when no reply is still waiting.
    assign rocc_cmd_ready = !reply_valid;

    wire cmd_fire   = rocc_cmd_valid & rocc_cmd_ready;
    wire reply_done = reply_valid & rocc_resp_ready;

    always @(posedge clock) begin
        if (reset) begin
            total       <= 32'd0;
            reply_valid <= 1'b0;
            reply_rd    <= 5'd0;
            reply_data  <= 32'd0;
        end
        else begin
            if (reply_done) begin
                reply_valid <= 1'b0;
            end

            if (cmd_fire) begin
                if (rocc_cmd_bits_inst_funct == FUNCT_CLEAR) begin
                    total <= 32'd0;
                end
                if (rocc_cmd_bits_inst_funct == FUNCT_MAC) begin
                    total <= total + dot8_sum;
                end
                if (rocc_cmd_bits_inst_xd) begin
                    reply_valid <= 1'b1;
                    reply_rd    <= rocc_cmd_bits_inst_rd;
                    reply_data  <= total;
                end
            end
        end
    end

    assign rocc_resp_valid     = reply_valid;
    assign rocc_resp_bits_rd   = reply_rd;
    assign rocc_resp_bits_data = {{(xLen-32){reply_data[31]}}, reply_data};

    assign rocc_busy           = reply_valid;
    assign rocc_interrupt      = 1'b0;
    assign rocc_fpu_resp_ready = 1'b1;

    // ------------------------------------------------------------------
    // Unused: this coprocessor never touches memory or the FPU.
    // ------------------------------------------------------------------
    assign rocc_mem_req_valid = 0;
    assign rocc_mem_req_bits_addr = 0;
    assign rocc_mem_req_bits_tag = 0;
    assign rocc_mem_req_bits_cmd = 0;
    assign rocc_mem_req_bits_size = 0;
    assign rocc_mem_req_bits_signed = 0;
    assign rocc_mem_req_bits_phys = 0;
    assign rocc_mem_req_bits_no_alloc = 0;
    assign rocc_mem_req_bits_no_xcpt = 0;
    assign rocc_mem_req_bits_no_resp = 0;
    assign rocc_mem_req_bits_dprv = 0;
    assign rocc_mem_req_bits_dv = 0;
    assign rocc_mem_req_bits_data = 0;
    assign rocc_mem_req_bits_mask = 0;
    assign rocc_mem_s1_kill = 0;
    assign rocc_mem_s1_data_data = 0;
    assign rocc_mem_s1_data_mask = 0;
    assign rocc_mem_s2_kill = 0;
    assign rocc_mem_keep_clock_enabled = 0;
    assign rocc_fpu_req_valid = 0;
    assign rocc_fpu_req_bits_ldst = 0;
    assign rocc_fpu_req_bits_wen = 0;
    assign rocc_fpu_req_bits_ren1 = 0;
    assign rocc_fpu_req_bits_ren2 = 0;
    assign rocc_fpu_req_bits_ren3 = 0;
    assign rocc_fpu_req_bits_swap12 = 0;
    assign rocc_fpu_req_bits_swap23 = 0;
    assign rocc_fpu_req_bits_typeTagIn = 0;
    assign rocc_fpu_req_bits_typeTagOut = 0;
    assign rocc_fpu_req_bits_fromint = 0;
    assign rocc_fpu_req_bits_toint = 0;
    assign rocc_fpu_req_bits_fastpipe = 0;
    assign rocc_fpu_req_bits_fma = 0;
    assign rocc_fpu_req_bits_div = 0;
    assign rocc_fpu_req_bits_sqrt = 0;
    assign rocc_fpu_req_bits_wflags = 0;
    assign rocc_fpu_req_bits_rm = 0;
    assign rocc_fpu_req_bits_fmaCmd = 0;
    assign rocc_fpu_req_bits_typ = 0;
    assign rocc_fpu_req_bits_fmt = 0;
    assign rocc_fpu_req_bits_in1 = 0;
    assign rocc_fpu_req_bits_in2 = 0;
    assign rocc_fpu_req_bits_in3 = 0;
    assign rocc_fpu_req_bits_vec = 0;

endmodule
