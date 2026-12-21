// mlp_tb.v — Testbench for mlp_core
// Loads w*.mem / b*.mem from tb/ (copy from scripts/ output)
// Sends one frame of 63 Q8.8 inputs, waits for done, checks class.
// Golden vectors: see scripts/gen_mem.py — it generates
//   golden_in.mem (63 values), golden_out.txt (expected class)
// Run from tb/ so $readmemh finds the .mem files:
//   iverilog -o mlp_tb.vvp ../rtl/pe_q88.v ../rtl/mlp_core.v ../rtl/mlp_top.v mlp_tb.v
//   vvp mlp_tb.vvp +exp=0
// Or Vivado Simulator: set mlp_tb as top for simulation.
//
// Drive inputs on negedge so the core samples cleanly on posedge,
// one input per clock, with s_valid high for exactly one cycle each.

`timescale 1ns / 1ps

module mlp_tb;
    reg clk = 0;
    reg rst_n = 0;
    reg signed [15:0] s_data;
    reg s_valid;
    wire s_ready;
    reg s_last;
    wire [2:0] m_data;
    wire signed [15:0] m_logit;
    wire m_valid;
    reg m_ready = 1;
    wire done;

    reg signed [15:0] golden_in [0:62];
    integer i;
    integer exp_class;
    reg [2:0] got_class;
    reg signed [15:0] got_logit;

    mlp_top dut (
        .aclk(clk), .aresetn(rst_n),
        .s_axis_tdata(s_data), .s_axis_tvalid(s_valid),
        .s_axis_tready(s_ready), .s_axis_tlast(s_last),
        .m_axis_tdata(m_data), .m_axis_logit(m_logit),
        .m_axis_tvalid(m_valid), .m_axis_tready(m_ready),
        .done(done)
    );

    always #5 clk = ~clk; // 100 MHz

    initial begin
        $readmemh("golden_in.mem", golden_in);
        if (!$value$plusargs("exp=%d", exp_class)) exp_class = -1;

        rst_n = 0; s_valid = 0; s_data = 0; s_last = 0;
        #20 rst_n = 1;
        #10;

        // Send 63 inputs, one per clock, driven on negedge
        for (i=0; i<63; i=i+1) begin
            @(negedge clk);
            s_data = golden_in[i];
            s_valid = 1;
            s_last = (i==62);
            @(posedge clk);
            // core loads at this posedge; wait until ready is still high
            // (it stays high in LOAD, goes low after last input)
        end
        @(negedge clk);
        s_valid = 0; s_last = 0;

        // Wait for done, capture result immediately (done is 1 cycle)
        wait (done == 1);
        got_class = m_data;
        got_logit = m_logit;
        $display("TB: predicted class=%0d logit=%0d (Q8.8 = %f) valid=%b done=%b",
                 got_class, got_logit, $itor(got_logit)/256.0, m_valid, done);
        if (exp_class >= 0) begin
            if (got_class == exp_class[2:0]) $display("TB: PASS");
            else $display("TB: FAIL expected %0d got %0d", exp_class, got_class);
        end else begin
            $display("TB: smoke test done (no expected class given, use +exp=N)");
        end
        #20 $finish;
    end

    initial begin
        #100000;
        $display("TB: TIMEOUT");
        $finish;
    end
endmodule
