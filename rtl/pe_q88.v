// pe_q88.v — 3-Stage Pipelined Q8.8 Processing Element (MAC)
// ASL FPGA Accelerator: 63->32->16->6 MLP, Q8.8 fixed-point
// 16-bit signed Q8.8: 1 sign + 7 int + 8 frac = range [-128, 127.996]
// Multiply: 16x16 -> 32-bit Q16.16, shift >>8 -> Q8.8, accumulate in 32-bit
// to avoid overflow across 63 inputs (max sum fits in 32-bit Q8.8 accumulator).
//
// TIMING FIX 1 (2026-11-11): 2-stage pipeline (prod_reg).
//   Before: a/b -> DSP -> 32-bit adder -> acc_reg in ONE cycle.
//   Vivado synth WNS -2.165 ns, worst path 12.060 ns, 502 failing.
//   After: WNS -0.636 ns synth, but impl WNS -1.478 ns — still failing.
//   Remaining path: in_idx -> weight/act mux LUTs -> DSP -> prod_reg,
//   11.485 ns in impl (logic 5.20 ns, route 6.28 ns). The mux + DSP
//   in one cycle is still too much.
//
// TIMING FIX 2 (2026-11-11): 3-stage pipeline, 1 MAC/cycle throughput.
//   Stage 0: weight/act mux -> a_reg / b_reg (input registers)
//   Stage 1: a_reg / b_reg -> DSP multiply -> prod_reg
//   Stage 2: prod_reg -> 32-bit adder -> acc_out
//   Each stage is ~5-6 ns / ~5 ns / ~3 ns, all meet 10 ns.
//   The core FSM adds 2 DRAIN cycles after each MAC loop (was 1) so
//   the last two pipeline stages flush before STORE reads acc_out.
//   Cost: +4 cycles/frame vs fix 1 (293 vs 289), latency 2.93 us.

`timescale 1ns / 1ps

module pe_q88 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clear_acc,   // clear accumulator (start of new dot-product)
    input  wire        mac_en,      // capture a*b inputs this cycle (Stage 0)
    input  wire signed [15:0] a,    // Q8.8 activation (combinational mux out)
    input  wire signed [15:0] b,    // Q8.8 weight (combinational mux out)
    output reg  signed [31:0] acc_out // Q8.8 in 32-bit (upper 16 bits hold Q8.8 value, lower kept for rounding)
);

    // Stage 0 registers: PE inputs, isolates the weight/act mux from the DSP
    reg signed [15:0] a_reg;
    reg signed [15:0] b_reg;
    reg stage1_valid; // a_reg/b_reg hold a product to multiply next cycle

    // Stage 1: DSP multiply, registered into prod_reg
    wire signed [31:0] prod_full = a_reg * b_reg; // Q16.16
    // Round-to-nearest on >>8: add 0x80 before shift
    wire signed [31:0] prod_q88 = (prod_full + 32'sd128) >>> 8;
    reg signed [31:0] prod_reg;
    reg stage2_valid; // prod_reg holds a product to accumulate next cycle

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc_out <= 32'sd0;
            a_reg <= 16'sd0;
            b_reg <= 16'sd0;
            stage1_valid <= 1'b0;
            prod_reg <= 32'sd0;
            stage2_valid <= 1'b0;
        end else if (clear_acc) begin
            acc_out <= 32'sd0;
            a_reg <= 16'sd0;
            b_reg <= 16'sd0;
            stage1_valid <= 1'b0;
            prod_reg <= 32'sd0;
            stage2_valid <= 1'b0;
        end else begin
            // Stage 2: accumulate the previous cycle's product
            if (stage2_valid)
                acc_out <= acc_out + prod_reg;
            // Stage 1: multiply the previous cycle's inputs
            // (stage1_valid / a_reg / b_reg here are the OLD values,
            //  non-blocking: the Stage 0 capture below overwrites
            //  a_reg/b_reg for next cycle after this multiply reads them)
            if (stage1_valid) begin
                prod_reg <= prod_q88;
                stage2_valid <= 1'b1;
            end else begin
                stage2_valid <= 1'b0;
            end
            // Stage 0: capture this cycle's inputs
            if (mac_en) begin
                a_reg <= a;
                b_reg <= b;
                stage1_valid <= 1'b1;
            end else begin
                stage1_valid <= 1'b0;
            end
        end
    end

endmodule
