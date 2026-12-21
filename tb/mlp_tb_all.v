// mlp_tb_all.v — Test all 6 letters in one Vivado / Icarus run
// Loads tb/golden_all.mem (378 Q8.8 values = 6 frames x 63)
// Frame order: a, b, c, g, l, y  -> expected classes 0,1,2,3,4,5
// Expected logits (Q8.8): a 1702, b 1229, c 1387, g 2062, l 1763, y 1946
// Run from tb/:
//   iverilog -o mlp_tb_all.vvp ../rtl/pe_q88.v ../rtl/mlp_core.v ../rtl/mlp_top.v mlp_tb_all.v
//   vvp mlp_tb_all.vvp
// In Vivado: set sim top to mlp_tb_all, add mlp_tb_all.v to sim_1,
//   copy golden_all.mem + w*.mem / b*.mem to the xsim dir, Run Behavioral Sim.
//   No +exp needed — it checks all 6 internally.

`timescale 1ns / 1ps

module mlp_tb_all;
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

    reg signed [15:0] golden_all [0:377];
    reg [2:0] exp_class [0:5];
    integer f, i;
    integer pass_count;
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

    task send_frame;
        input integer frame;
        integer k;
        begin
            for (k=0; k<63; k=k+1) begin
                @(negedge clk);
                s_data = golden_all[frame*63 + k];
                s_valid = 1;
                s_last = (k==62);
                @(posedge clk);
            end
            @(negedge clk);
            s_valid = 0; s_last = 0;
            wait (done == 1);
            got_class = m_data;
            got_logit = m_logit;
            if (got_class == exp_class[frame]) begin
                pass_count = pass_count + 1;
                $display("TB_ALL: frame %0d letter %s -> class %0d logit %0d PASS",
                         frame, (frame==0?"a":frame==1?"b":frame==2?"c":frame==3?"g":frame==4?"l":"y"),
                         got_class, got_logit);
            end else begin
                $display("TB_ALL: frame %0d letter %s -> class %0d logit %0d FAIL expected %0d",
                         frame, (frame==0?"a":frame==1?"b":frame==2?"c":frame==3?"g":frame==4?"l":"y"),
                         got_class, got_logit, exp_class[frame]);
            end
            // Wait for core to return to IDLE (done clears, s_ready high)
            @(posedge clk);
            #10;
        end
    endtask

    initial begin
        $readmemh("golden_all.mem", golden_all);
        exp_class[0] = 0; // a
        exp_class[1] = 1; // b
        exp_class[2] = 2; // c
        exp_class[3] = 3; // g
        exp_class[4] = 4; // l
        exp_class[5] = 5; // y
        pass_count = 0;

        rst_n = 0; s_valid = 0; s_data = 0; s_last = 0;
        #20 rst_n = 1;
        #10;

        for (f=0; f<6; f=f+1) send_frame(f);

        $display("TB_ALL: %0d/6 PASS", pass_count);
        if (pass_count == 6) $display("TB_ALL: ALL PASS");
        else $display("TB_ALL: SOME FAILED");
        #20 $finish;
    end

    initial begin
        #200000;
        $display("TB_ALL: TIMEOUT");
        $finish;
    end
endmodule
