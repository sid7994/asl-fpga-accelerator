// tb_pynq_axilite.v — Self-checking AXI-Lite test for mlp_top_pynq
//
// For each of the 6 golden frames (tb/golden_all.mem, order a b c g l y):
//   1. writes all 63 Q8.8 inputs via AXI-Lite to 0x100 + i*4 (i = 0..62),
//   2. reads back INPUT[62] (the last word) and INPUT_COUNT,
//   3. writes CONTROL.START, polls STATUS.DONE (with timeout),
//   4. reads RESULT_CLASS / RESULT_LOGIT and compares against the golden
//      class and logit (same expected logits as tb/mlp_tb_all.v).
// The AXI-Lite write channels are exercised three ways across frames:
// AW+W together, AW first, and W first (all legal AXI4-Lite orderings).
//
// Run from tb/ so $readmemh finds the .mem files:
//   iverilog -o tb_pynq_axilite.vvp ../rtl/pe_q88.v ../rtl/mlp_core.v \
//       ../rtl/dds_tone.v ../rtl/mlp_top_pynq.v tb_pynq_axilite.v
//   vvp tb_pynq_axilite.vvp
// Expected: TB_PYNQ: 6/6 PASS / TB_PYNQ: ALL PASS

`timescale 1ns / 1ps

module tb_pynq_axilite;
    reg clk = 0;
    reg rst_n = 0;

    // AXI-Lite
    reg  [9:0]  awaddr;  reg awvalid; wire awready;
    reg  [31:0] wdata;   reg [3:0] wstrb; reg wvalid; wire wready;
    wire [1:0]  bresp;   wire bvalid; reg bready;
    reg  [9:0]  araddr;  reg arvalid; wire arready;
    wire [31:0] rdata;   wire [1:0] rresp; wire rvalid; reg rready;

    // AXI4-Stream (held idle: this test uses the MMIO path only)
    wire s_axis_tready;
    wire [2:0] m_axis_tdata;
    wire signed [15:0] m_axis_logit;
    wire m_axis_tvalid;
    wire [3:0] led;
    wire signed [15:0] audio_sample;
    wire audio_valid;

    mlp_top_pynq dut (
        .aclk(clk), .aresetn(rst_n),
        .s_axi_awaddr(awaddr), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(wstrb),
        .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp),
        .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .s_axis_tdata(16'sd0), .s_axis_tvalid(1'b0),
        .s_axis_tready(s_axis_tready), .s_axis_tlast(1'b0),
        .m_axis_tdata(m_axis_tdata), .m_axis_logit(m_axis_logit),
        .m_axis_tvalid(m_axis_tvalid), .m_axis_tready(1'b1),
        .led(led), .audio_sample(audio_sample), .audio_valid(audio_valid)
    );

    always #5 clk = ~clk; // 100 MHz

    reg signed [15:0] golden_all [0:377];
    reg signed [15:0] exp_logit [0:5];
    integer pass_count = 0;
    integer errors = 0;
    integer stream_words = 0; // diagnostic: words accepted by the core this frame

    always @(posedge clk)
        if (dut.stream_active && dut.core_tvalid && dut.core_tready)
            stream_words = stream_words + 1;

    // AXI-Lite write. order: 0 = AW+W together, 1 = AW first, 2 = W first.
    // Signals are driven/sampled on negedge; the transfer completes on the
    // posedge that ends a cycle in which valid && ready were both high.
    task axil_write;
        input [9:0] addr;
        input [31:0] data;
        input integer order;
        begin
            bready = 0;
            fork
                begin : aw_chan
                    if (order == 2) repeat (3) @(negedge clk);
                    @(negedge clk); awaddr = addr; awvalid = 1;
                    #1; while (!awready) @(negedge clk);
                    @(posedge clk); @(negedge clk); awvalid = 0;
                end
                begin : w_chan
                    if (order == 1) repeat (3) @(negedge clk);
                    @(negedge clk); wdata = data; wstrb = 4'hF; wvalid = 1;
                    #1; while (!wready) @(negedge clk);
                    @(posedge clk); @(negedge clk); wvalid = 0;
                end
            join
            // B channel: slave must hold bvalid until bready
            @(negedge clk); while (!bvalid) @(negedge clk);
            if (bresp !== 2'b00) begin
                errors = errors + 1;
                $display("TB_PYNQ: FAIL write addr=%h bresp=%b", addr, bresp);
            end
            bready = 1;
            @(posedge clk); @(negedge clk); bready = 0;
        end
    endtask

    task axil_read;
        input [9:0] addr;
        output [31:0] data;
        begin
            rready = 0;
            @(negedge clk); araddr = addr; arvalid = 1;
            #1; while (!arready) @(negedge clk);
            @(posedge clk); @(negedge clk); arvalid = 0;
            while (!rvalid) @(negedge clk);
            data = rdata;
            if (rresp !== 2'b00) begin
                errors = errors + 1;
                $display("TB_PYNQ: FAIL read addr=%h rresp=%b", addr, rresp);
            end
            rready = 1;
            @(posedge clk); @(negedge clk); rready = 0;
        end
    endtask

    // Initialized at declaration: xsim 2022.2 mishandles the
    // uninitialized loop integer f (sticks at x, frame 0 fails)
    // even though iverilog runs it fine.
    integer f = 0;
    integer i = 0;
    integer polls = 0;
    reg [2:0] f_class = 0;
    reg [31:0] rd, status;
    reg signed [15:0] got_logit;
    reg frame_ok;

    initial begin
        $readmemh("golden_all.mem", golden_all);
        exp_logit[0] = 1702; // a
        exp_logit[1] = 1229; // b
        exp_logit[2] = 1387; // c
        exp_logit[3] = 2062; // g
        exp_logit[4] = 1763; // l
        exp_logit[5] = 1946; // y
        pass_count = 0; errors = 0; stream_words = 0;
        awaddr = 0; awvalid = 0; wdata = 0; wstrb = 0; wvalid = 0; bready = 0;
        araddr = 0; arvalid = 0; rready = 0;

        rst_n = 0;
        repeat (4) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);

        axil_read(10'h010, rd); // INPUT_COUNT
        if (rd !== 32'd63) begin
            errors = errors + 1;
            $display("TB_PYNQ: FAIL INPUT_COUNT=%0d expected 63", rd);
        end

        f = 0;
        while (f < 6) begin
            f_class = f[2:0];
            frame_ok = 1;
            stream_words = 0;
            // 1. Write all 63 inputs (rotate AW/W ordering per frame)
            i = 0;
            while (i < 63) begin
                axil_write(10'h100 + i*4,
                           {{16{golden_all[f*63+i][15]}}, golden_all[f*63+i]},
                           f % 3);
                i = i + 1;
            end
            // 2. Read back the last input word, INPUT[62] at 0x1F8
            axil_read(10'h1F8, rd);
            if (rd[15:0] !== golden_all[f*63+62]) begin
                frame_ok = 0; errors = errors + 1;
                $display("TB_PYNQ: FAIL frame %0d INPUT[62] readback=%h expected %h",
                         f, rd[15:0], golden_all[f*63+62]);
            end
            // 3. Start and poll STATUS.DONE with timeout
            axil_write(10'h000, 32'd1, 0);
            polls = 0; status = 0;
            while (!status[0] && polls < 5000) begin
                axil_read(10'h004, status);
                polls = polls + 1;
            end
            if (!status[0]) begin
                errors = errors + 1;
                $display("TB_PYNQ: FAIL frame %0d timeout polling DONE (STATUS=%h, core accepted %0d/63 streamed words)",
                         f, status, stream_words);
                $display("TB_PYNQ: %0d/6 PASS", pass_count);
                $display("TB_PYNQ: SOME FAILED");
                $finish;
            end
            if (status[1]) begin
                frame_ok = 0; errors = errors + 1;
                $display("TB_PYNQ: FAIL frame %0d BUSY still set with DONE", f);
            end
            // 4. Read and compare result
            axil_read(10'h008, rd);
            if (rd[2:0] !== f_class) frame_ok = 0;
            axil_read(10'h00C, rd);
            got_logit = rd[15:0];
            if (got_logit !== exp_logit[f]) frame_ok = 0;
            axil_read(10'h014, rd); // CYCLE_COUNT (informational)
            if (frame_ok && stream_words == 63) begin
                pass_count = pass_count + 1;
                $display("TB_PYNQ: frame %0d letter %s -> class %0d logit %0d cycles %0d words %0d/63 PASS",
                         f, (f==0?"a":f==1?"b":f==2?"c":f==3?"g":f==4?"l":"y"),
                         f, got_logit, rd, stream_words);
            end else begin
                errors = errors + 1;
                $display("TB_PYNQ: frame %0d letter %s -> logit %0d expected class %0d logit %0d words %0d/63 FAIL",
                         f, (f==0?"a":f==1?"b":f==2?"c":f==3?"g":f==4?"l":"y"),
                         got_logit, f, exp_logit[f], stream_words);
            end
            f = f + 1;
        end

        $display("TB_PYNQ: %0d/6 PASS", pass_count);
        if (pass_count == 6 && errors == 0) $display("TB_PYNQ: ALL PASS");
        else $display("TB_PYNQ: SOME FAILED (errors=%0d)", errors);
        $finish;
    end

    initial begin
        #5000000;
        $display("TB_PYNQ: TIMEOUT (global watchdog)");
        $finish;
    end
endmodule
