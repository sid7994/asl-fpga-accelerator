// mlp_core.v — Folded 16-PE MLP core
//   L1: 63 -> 32  (2016 MACs)
//   L2: 32 -> 16  ( 512 MACs)
//   L3: 16 ->  6  (  96 MACs)
//   Total 2624 MACs, 2678 parameters, Q8.8 fixed-point, 100 MHz target.
//   16 PEs are time-multiplexed across each layer's outputs; the FSM
//   includes drain cycles that flush the 3-stage pipelined PEs before
//   each store, and a 2-cycle split argmax.
//
// Weights are $readmemh-initialised arrays (simulation and Vivado
// synthesis; in the placed mlp_top implementation they map to LUT
// logic, using 0 Block RAM):
//   w1.mem 63x32, b1.mem 32, w2.mem 32x16, b2.mem 16, w3.mem 16x6, b3.mem 6
//   Q8.8, 16-bit signed. Indexing: w1[out*63+in], w2[out*32+in], w3[out*16+in]
//   Provenance of the committed .mem files: see README.md ("Weights").
//
// Interface: stream 63x Q8.8 in, output class 0..5 + logit.
// ReLU on L1/L2, argmax on L3 (no softmax in HW).

`timescale 1ns / 1ps

module mlp_core #(
    parameter IN_DIM  = 63,
    parameter H1_DIM  = 32,
    parameter H2_DIM  = 16,
    parameter OUT_DIM = 6,
    parameter N_PE    = 16
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire signed [15:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output reg         s_axis_tready,
    input  wire        s_axis_tlast,
    output reg  [2:0]  m_axis_tdata,
    output reg  signed [15:0] m_axis_logit,
    output reg         m_axis_tvalid,
    input  wire        m_axis_tready,
    output reg         done
);

    reg signed [15:0] w1_mem [0:IN_DIM*H1_DIM-1];
    reg signed [15:0] b1_mem [0:H1_DIM-1];
    reg signed [15:0] w2_mem [0:H1_DIM*H2_DIM-1];
    reg signed [15:0] b2_mem [0:H2_DIM-1];
    reg signed [15:0] w3_mem [0:H2_DIM*OUT_DIM-1];
    reg signed [15:0] b3_mem [0:OUT_DIM-1];

    reg signed [15:0] act_in [0:IN_DIM-1];
    reg signed [15:0] act_h1 [0:H1_DIM-1];
    reg signed [15:0] act_h2 [0:H2_DIM-1];
    reg signed [15:0] act_out [0:OUT_DIM-1];

    localparam S_IDLE=0, S_LOAD=1,
               S_L1_CLEAR=2, S_L1_MAC=3, S_L1_STORE=4,
               S_L2_CLEAR=5, S_L2_MAC=6, S_L2_STORE=7,
               S_L3_CLEAR=8, S_L3_MAC=9, S_L3_STORE=10,
               S_ARGMAX=11, S_DONE=12,
               // DRAIN states: 2 cycles after each MAC loop with
               // mac_en=0, so the 3-stage pipelined PE flushes:
               // DRAIN = DSP multiplies last inputs, DRAIN2 =
               // accumulator adds last product, before STORE reads acc_out.
               S_L1_DRAIN=13, S_L2_DRAIN=14, S_L3_DRAIN=15,
               S_L1_DRAIN2=16, S_L2_DRAIN2=17, S_L3_DRAIN2=18,
               // S_ARGMAX2: the 6-way argmax compare is split across
               // 2 cycles (0..2, then 3..5) to shorten the compare
               // chain in any single cycle.
               S_ARGMAX2=19;
    reg [4:0] state;
    reg [6:0] in_cnt;
    reg [6:0] in_idx;
    reg [1:0] batch; // 0..1 for L1, 0 for L2/L3

    // PE array
    reg signed [15:0] pe_a [0:N_PE-1];
    reg signed [15:0] pe_b [0:N_PE-1];
    wire signed [31:0] pe_acc [0:N_PE-1];
    wire clear_acc = (state==S_L1_CLEAR)||(state==S_L2_CLEAR)||(state==S_L3_CLEAR);
    wire mac_en = (state==S_L1_MAC)||(state==S_L2_MAC)||(state==S_L3_MAC);

    genvar g;
    generate
        for (g=0; g<N_PE; g=g+1) begin : pe_array
            pe_q88 u_pe (
                .clk(clk), .rst_n(rst_n),
                .clear_acc(clear_acc), .mac_en(mac_en),
                .a(pe_a[g]), .b(pe_b[g]),
                .acc_out(pe_acc[g])
            );
        end
    endgenerate

    initial begin
        $readmemh("w1.mem", w1_mem);
        $readmemh("b1.mem", b1_mem);
        $readmemh("w2.mem", w2_mem);
        $readmemh("b2.mem", b2_mem);
        $readmemh("w3.mem", w3_mem);
        $readmemh("b3.mem", b3_mem);
    end

    // PE input mux (combinational)
    integer gi;
    integer out_n_c; // combinational PE mux only
    integer out_n_q; // clocked STORE states only (separate var:
                     // sharing one integer across always blocks
                     // is multi-driven)
    always @* begin
        for (gi=0; gi<N_PE; gi=gi+1) begin
            pe_a[gi] = 16'sd0;
            pe_b[gi] = 16'sd0;
        end
        if (state==S_L1_MAC) begin
            for (gi=0; gi<N_PE; gi=gi+1) begin
                out_n_c = batch*16 + gi;
                if (out_n_c < H1_DIM) begin
                    pe_a[gi] = act_in[in_idx];
                    pe_b[gi] = w1_mem[out_n_c*IN_DIM + in_idx];
                end
            end
        end else if (state==S_L2_MAC) begin
            for (gi=0; gi<N_PE; gi=gi+1) begin
                out_n_c = batch*16 + gi;
                if (out_n_c < H2_DIM) begin
                    pe_a[gi] = act_h1[in_idx];
                    pe_b[gi] = w2_mem[out_n_c*H1_DIM + in_idx];
                end
            end
        end else if (state==S_L3_MAC) begin
            for (gi=0; gi<N_PE; gi=gi+1) begin
                out_n_c = batch*16 + gi;
                if (out_n_c < OUT_DIM) begin
                    pe_a[gi] = act_h2[in_idx];
                    pe_b[gi] = w3_mem[out_n_c*H2_DIM + in_idx];
                end
            end
        end
    end

    function signed [15:0] relu_sat;
        input signed [31:0] x;
        begin
            if (x < 0) relu_sat = 16'sd0;
            else if (x > 32'sd32767) relu_sat = 16'sd32767;
            else relu_sat = x[15:0];
        end
    endfunction

    function signed [15:0] sat16;
        input signed [31:0] x;
        begin
            if (x > 32'sd32767) sat16 = 16'sd32767;
            else if (x < -32'sd32768) sat16 = -16'sd32768;
            else sat16 = x[15:0];
        end
    endfunction

    integer i;
    reg signed [31:0] tmp_sum;
    // S_ARGMAX temporaries (blocking): the running max must be a
    // variable, not m_axis_logit -- non-blocking assigns in a for
    // loop compare against the STALE logit, so the first frame's
    // argmax picks the last positive logit instead of the largest.
    // These regs also hold the mid result (best of act_out[0..2])
    // across S_ARGMAX -> S_ARGMAX2.
    reg signed [15:0] best_val;
    reg [2:0] best_idx;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE; s_axis_tready <= 1'b0;
            m_axis_tvalid <= 1'b0; done <= 1'b0;
            in_cnt <= 0; in_idx <= 0; batch <= 0;
            m_axis_tdata <= 0; m_axis_logit <= 0;
        end else begin
            case (state)
                S_IDLE: begin
                    s_axis_tready <= 1'b1; done <= 1'b0; m_axis_tvalid <= 1'b0;
                    if (s_axis_tvalid) begin
                        // Load first word in IDLE so no input is dropped
                        // when the master changes data every cycle.
                        act_in[0] <= s_axis_tdata;
                        in_cnt <= 1;
                        state <= S_LOAD;
                    end else in_cnt <= 0;
                end
                S_LOAD: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        act_in[in_cnt] <= s_axis_tdata;
                        in_cnt <= in_cnt + 1;
                        if (s_axis_tlast || in_cnt == IN_DIM-1) begin
                            s_axis_tready <= 1'b0;
                            batch <= 0; in_idx <= 0;
                            state <= S_L1_CLEAR;
                        end
                    end
                end
                S_L1_CLEAR: begin in_idx <= 0; state <= S_L1_MAC; end
                S_L1_MAC: begin
                    if (in_idx == IN_DIM-1) state <= S_L1_DRAIN;
                    else in_idx <= in_idx + 1;
                end
                S_L1_DRAIN: begin state <= S_L1_DRAIN2; end
                S_L1_DRAIN2: begin state <= S_L1_STORE; end
                S_L1_STORE: begin
                    for (i=0; i<N_PE; i=i+1) begin
                        out_n_q = batch*16 + i;
                        if (out_n_q < H1_DIM) begin
                            tmp_sum = pe_acc[i] + {{16{b1_mem[out_n_q][15]}}, b1_mem[out_n_q]};
                            act_h1[out_n_q] <= relu_sat(tmp_sum);
                        end
                    end
                    if (batch == 0) begin batch <= 1; in_idx <= 0; state <= S_L1_CLEAR; end
                    else begin batch <= 0; in_idx <= 0; state <= S_L2_CLEAR; end
                end
                S_L2_CLEAR: begin in_idx <= 0; state <= S_L2_MAC; end
                S_L2_MAC: begin
                    if (in_idx == H1_DIM-1) state <= S_L2_DRAIN;
                    else in_idx <= in_idx + 1;
                end
                S_L2_DRAIN: begin state <= S_L2_DRAIN2; end
                S_L2_DRAIN2: begin state <= S_L2_STORE; end
                S_L2_STORE: begin
                    for (i=0; i<N_PE; i=i+1) begin
                        out_n_q = batch*16 + i;
                        if (out_n_q < H2_DIM) begin
                            tmp_sum = pe_acc[i] + {{16{b2_mem[out_n_q][15]}}, b2_mem[out_n_q]};
                            act_h2[out_n_q] <= relu_sat(tmp_sum);
                        end
                    end
                    batch <= 0; in_idx <= 0; state <= S_L3_CLEAR;
                end
                S_L3_CLEAR: begin in_idx <= 0; state <= S_L3_MAC; end
                S_L3_MAC: begin
                    if (in_idx == H2_DIM-1) state <= S_L3_DRAIN;
                    else in_idx <= in_idx + 1;
                end
                S_L3_DRAIN: begin state <= S_L3_DRAIN2; end
                S_L3_DRAIN2: begin state <= S_L3_STORE; end
                S_L3_STORE: begin
                    for (i=0; i<N_PE; i=i+1) begin
                        out_n_q = batch*16 + i;
                        if (out_n_q < OUT_DIM) begin
                            tmp_sum = pe_acc[i] + {{16{b3_mem[out_n_q][15]}}, b3_mem[out_n_q]};
                            act_out[out_n_q] <= sat16(tmp_sum);
                        end
                    end
                    state <= S_ARGMAX;
                end
                S_ARGMAX: begin
                    // Split argmax, first half: best of act_out[0..2]
                    // only (3 compares instead of 5). best_val /
                    // best_idx are regs, so the mid result is held for
                    // S_ARGMAX2. No output yet.
                    best_val = act_out[0];
                    best_idx = 3'd0;
                    for (i=1; i<3; i=i+1) begin
                        if (act_out[i] > best_val) begin
                            best_val = act_out[i];
                            best_idx = i[2:0];
                        end
                    end
                    state <= S_ARGMAX2;
                end
                S_ARGMAX2: begin
                    // Second half: compare act_out[3..5] against the
                    // mid best from S_ARGMAX, then output the winner.
                    // Blocking temps again, starting from the held
                    // best_val / best_idx.
                    for (i=3; i<OUT_DIM; i=i+1) begin
                        if (act_out[i] > best_val) begin
                            best_val = act_out[i];
                            best_idx = i[2:0];
                        end
                    end
                    m_axis_tdata <= best_idx;
                    m_axis_logit <= best_val;
                    m_axis_tvalid <= 1'b1;
                    state <= S_DONE;
                end
                S_DONE: begin
                    done <= 1'b1;
                    if (m_axis_tready) begin m_axis_tvalid <= 1'b0; state <= S_IDLE; end
                end
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
