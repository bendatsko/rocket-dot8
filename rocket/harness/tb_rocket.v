// tb_rocket.v - the top of the Rocket simulation.
//
// RocketTop (rocket/generated/RocketTop.sv) is the Rocket core with the dot8
// coprocessor. Its memory port goes to axi_mem (the program and its data),
// and its I/O port goes to axi_tohost (printing and exit).
//
// harness/sim_main.cpp drives clock and reset and stops the simulation when
// done goes high.

module tb_rocket (
    input         clock,
    input         reset,
    output        done,
    output [31:0] exit_code
);
    // Rocket's memory port
    wire        mem_aw_valid;
    wire        mem_aw_ready;
    wire [7:0]  mem_aw_id;
    wire [31:0] mem_aw_addr;
    wire [7:0]  mem_aw_len;
    wire [2:0]  mem_aw_size;
    wire [1:0]  mem_aw_burst;
    wire        mem_w_valid;
    wire        mem_w_ready;
    wire [63:0] mem_w_data;
    wire [7:0]  mem_w_strb;
    wire        mem_w_last;
    wire        mem_b_valid;
    wire        mem_b_ready;
    wire [7:0]  mem_b_id;
    wire [1:0]  mem_b_resp;
    wire        mem_ar_valid;
    wire        mem_ar_ready;
    wire [7:0]  mem_ar_id;
    wire [31:0] mem_ar_addr;
    wire [7:0]  mem_ar_len;
    wire [2:0]  mem_ar_size;
    wire [1:0]  mem_ar_burst;
    wire        mem_r_valid;
    wire        mem_r_ready;
    wire [7:0]  mem_r_id;
    wire [63:0] mem_r_data;
    wire [1:0]  mem_r_resp;
    wire        mem_r_last;

    // Rocket's I/O port
    wire        mmio_aw_valid;
    wire        mmio_aw_ready;
    wire [7:0]  mmio_aw_id;
    wire [31:0] mmio_aw_addr;
    wire [7:0]  mmio_aw_len;
    wire [2:0]  mmio_aw_size;
    wire [1:0]  mmio_aw_burst;
    wire        mmio_w_valid;
    wire        mmio_w_ready;
    wire [63:0] mmio_w_data;
    wire [7:0]  mmio_w_strb;
    wire        mmio_w_last;
    wire        mmio_b_valid;
    wire        mmio_b_ready;
    wire [7:0]  mmio_b_id;
    wire [1:0]  mmio_b_resp;
    wire        mmio_ar_valid;
    wire        mmio_ar_ready;
    wire [7:0]  mmio_ar_id;
    wire [31:0] mmio_ar_addr;
    wire [7:0]  mmio_ar_len;
    wire [2:0]  mmio_ar_size;
    wire [1:0]  mmio_ar_burst;
    wire        mmio_r_valid;
    wire        mmio_r_ready;
    wire [7:0]  mmio_r_id;
    wire [63:0] mmio_r_data;
    wire [1:0]  mmio_r_resp;
    wire        mmio_r_last;

    RocketTop dut (
        .clock(clock),
        .reset(reset),
        .mem_aw_valid(mem_aw_valid),
        .mem_aw_ready(mem_aw_ready),
        .mem_aw_id(mem_aw_id),
        .mem_aw_addr(mem_aw_addr),
        .mem_aw_len(mem_aw_len),
        .mem_aw_size(mem_aw_size),
        .mem_aw_burst(mem_aw_burst),
        .mem_w_valid(mem_w_valid),
        .mem_w_ready(mem_w_ready),
        .mem_w_data(mem_w_data),
        .mem_w_strb(mem_w_strb),
        .mem_w_last(mem_w_last),
        .mem_b_valid(mem_b_valid),
        .mem_b_ready(mem_b_ready),
        .mem_b_id(mem_b_id),
        .mem_b_resp(mem_b_resp),
        .mem_ar_valid(mem_ar_valid),
        .mem_ar_ready(mem_ar_ready),
        .mem_ar_id(mem_ar_id),
        .mem_ar_addr(mem_ar_addr),
        .mem_ar_len(mem_ar_len),
        .mem_ar_size(mem_ar_size),
        .mem_ar_burst(mem_ar_burst),
        .mem_r_valid(mem_r_valid),
        .mem_r_ready(mem_r_ready),
        .mem_r_id(mem_r_id),
        .mem_r_data(mem_r_data),
        .mem_r_resp(mem_r_resp),
        .mem_r_last(mem_r_last),
        .mmio_aw_valid(mmio_aw_valid),
        .mmio_aw_ready(mmio_aw_ready),
        .mmio_aw_id(mmio_aw_id),
        .mmio_aw_addr(mmio_aw_addr),
        .mmio_aw_len(mmio_aw_len),
        .mmio_aw_size(mmio_aw_size),
        .mmio_aw_burst(mmio_aw_burst),
        .mmio_w_valid(mmio_w_valid),
        .mmio_w_ready(mmio_w_ready),
        .mmio_w_data(mmio_w_data),
        .mmio_w_strb(mmio_w_strb),
        .mmio_w_last(mmio_w_last),
        .mmio_b_valid(mmio_b_valid),
        .mmio_b_ready(mmio_b_ready),
        .mmio_b_id(mmio_b_id),
        .mmio_b_resp(mmio_b_resp),
        .mmio_ar_valid(mmio_ar_valid),
        .mmio_ar_ready(mmio_ar_ready),
        .mmio_ar_id(mmio_ar_id),
        .mmio_ar_addr(mmio_ar_addr),
        .mmio_ar_len(mmio_ar_len),
        .mmio_ar_size(mmio_ar_size),
        .mmio_ar_burst(mmio_ar_burst),
        .mmio_r_valid(mmio_r_valid),
        .mmio_r_ready(mmio_r_ready),
        .mmio_r_id(mmio_r_id),
        .mmio_r_data(mmio_r_data),
        .mmio_r_resp(mmio_r_resp),
        .mmio_r_last(mmio_r_last)
    );

    axi_mem memory (
        .clock(clock),
        .reset(reset),
        .aw_valid(mem_aw_valid),
        .aw_ready(mem_aw_ready),
        .aw_id(mem_aw_id),
        .aw_addr(mem_aw_addr),
        .aw_len(mem_aw_len),
        .aw_size(mem_aw_size),
        .aw_burst(mem_aw_burst),
        .w_valid(mem_w_valid),
        .w_ready(mem_w_ready),
        .w_data(mem_w_data),
        .w_strb(mem_w_strb),
        .w_last(mem_w_last),
        .b_valid(mem_b_valid),
        .b_ready(mem_b_ready),
        .b_id(mem_b_id),
        .b_resp(mem_b_resp),
        .ar_valid(mem_ar_valid),
        .ar_ready(mem_ar_ready),
        .ar_id(mem_ar_id),
        .ar_addr(mem_ar_addr),
        .ar_len(mem_ar_len),
        .ar_size(mem_ar_size),
        .ar_burst(mem_ar_burst),
        .r_valid(mem_r_valid),
        .r_ready(mem_r_ready),
        .r_id(mem_r_id),
        .r_data(mem_r_data),
        .r_resp(mem_r_resp),
        .r_last(mem_r_last)
    );

    axi_tohost console (
        .clock(clock),
        .reset(reset),
        .aw_valid(mmio_aw_valid),
        .aw_ready(mmio_aw_ready),
        .aw_id(mmio_aw_id),
        .aw_addr(mmio_aw_addr),
        .aw_len(mmio_aw_len),
        .aw_size(mmio_aw_size),
        .aw_burst(mmio_aw_burst),
        .w_valid(mmio_w_valid),
        .w_ready(mmio_w_ready),
        .w_data(mmio_w_data),
        .w_strb(mmio_w_strb),
        .w_last(mmio_w_last),
        .b_valid(mmio_b_valid),
        .b_ready(mmio_b_ready),
        .b_id(mmio_b_id),
        .b_resp(mmio_b_resp),
        .ar_valid(mmio_ar_valid),
        .ar_ready(mmio_ar_ready),
        .ar_id(mmio_ar_id),
        .ar_addr(mmio_ar_addr),
        .ar_len(mmio_ar_len),
        .ar_size(mmio_ar_size),
        .ar_burst(mmio_ar_burst),
        .r_valid(mmio_r_valid),
        .r_ready(mmio_r_ready),
        .r_id(mmio_r_id),
        .r_data(mmio_r_data),
        .r_resp(mmio_r_resp),
        .r_last(mmio_r_last),
        .done(done),
        .exit_code(exit_code)
    );

endmodule
