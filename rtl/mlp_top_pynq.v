// mlp_top_pynq.v — PYNQ-Z2 Top-Level (Zynq-7000 XC7Z020)
// PS (ARM, PYNQ Python) <-> PL (MLP core)
//
// Two PS paths:
//  A) AXI4-Stream (DMA): s_axis_* in, m_axis_* out. Use with AxiDMA.
//  B) AXI-Lite MMIO (simple, no DMA — recommended for demo):
//     PS writes 63x Q8.8 to 0x100..0x1FC, writes 1 to CONTROL.START,
//     polls STATUS.DONE, reads RESULT_CLASS / RESULT_LOGIT.
//     PYNQ: overlay = Overlay('mlp.bit'); mmio = overlay.mlp_top_pynq_0
//
// AXI-Lite map (32-bit, 10-bit address):
//   0x000 CONTROL      : bit0 START (pulse, auto-clears)
//   0x004 STATUS       : bit0 DONE (sticky), bit1 BUSY
//   0x008 RESULT_CLASS : 0..5, 7 = not ready
//   0x00C RESULT_LOGIT : signed Q8.8 (low 16 bits)
//   0x010 INPUT_COUNT  : 63 (RO)
//   0x014 CYCLE_COUNT  : cycles for last frame (RO, profiling)
//   0x100 + i*4, i=0..62 : INPUT[i] Q8.8 (low 16 bits)
//
// Clock: aclk 100 MHz from PS FCLK_CLK0. Reset: aresetn active-low.

`timescale 1ns / 1ps

module mlp_top_pynq (
    input  wire        aclk,
    input  wire        aresetn,
    // AXI-Lite Slave (10-bit address)
    input  wire [9:0]  s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output reg         s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output reg         s_axi_wready,
    output reg  [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [9:0]  s_axi_araddr,
    input  wire        s_axi_arvalid,
    output reg         s_axi_arready,
    output reg  [31:0] s_axi_rdata,
    output reg  [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready,
    // AXI4-Stream Slave (DMA path)
    input  wire signed [15:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,
    input  wire        s_axis_tlast,
    // AXI4-Stream Master (result)
    output wire [2:0]  m_axis_tdata,
    output wire signed [15:0] m_axis_logit,
    output wire        m_axis_tvalid,
    input  wire        m_axis_tready,
    output wire [3:0]  led,
    output wire signed [15:0] audio_sample,
    output wire        audio_valid
);

    reg done_reg, busy_reg;
    reg [2:0] result_class_reg;
    reg signed [15:0] result_logit_reg;
    reg [31:0] cycle_count_reg, cycle_counter;
    reg start_pulse;
    reg signed [15:0] mmio_in [0:62];

    // Streamer into mlp_core
    reg stream_active;
    reg [6:0] stream_idx;
    reg signed [15:0] core_tdata;
    reg core_tvalid, core_tlast;
    wire core_tready;
    wire [2:0] core_class;
    wire signed [15:0] core_logit;
    wire core_valid, core_done;

    wire use_mmio = stream_active;
    wire signed [15:0] mux_tdata = use_mmio ? core_tdata : s_axis_tdata;
    wire mux_tvalid = use_mmio ? core_tvalid : s_axis_tvalid;
    wire mux_tlast = use_mmio ? core_tlast : s_axis_tlast;
    assign s_axis_tready = use_mmio ? 1'b0 : core_tready;

    mlp_core u_core (
        .clk(aclk), .rst_n(aresetn),
        .s_axis_tdata(mux_tdata), .s_axis_tvalid(mux_tvalid),
        .s_axis_tready(core_tready), .s_axis_tlast(mux_tlast),
        .m_axis_tdata(core_class), .m_axis_logit(core_logit),
        .m_axis_tvalid(core_valid), .m_axis_tready(1'b1),
        .done(core_done)
    );

    assign m_axis_tdata = core_class;
    assign m_axis_logit = core_logit;
    assign m_axis_tvalid = core_valid;
    assign led = {1'b0, result_class_reg};

    dds_tone u_dds (
        .clk(aclk), .rst_n(aresetn),
        .class_in(result_class_reg), .enable(done_reg),
        .sample_out(audio_sample), .sample_valid(audio_valid)
    );

    // Cycle counter
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) cycle_counter <= 0;
        else if (busy_reg) cycle_counter <= cycle_counter + 1;
        else cycle_counter <= 0;
    end

    // MMIO streamer FSM
    localparam ST_IDLE=0, ST_STREAM=1, ST_WAIT=2;
    reg [1:0] stream_state;
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            stream_active <= 0; stream_idx <= 0;
            core_tdata <= 0; core_tvalid <= 0; core_tlast <= 0;
            stream_state <= ST_IDLE;
            done_reg <= 0; busy_reg <= 0;
            result_class_reg <= 3'd7; result_logit_reg <= 0;
            cycle_count_reg <= 0; start_pulse <= 0;
        end else begin
            // Clear start pulse after it is consumed
            if (stream_state==ST_IDLE && start_pulse) begin
                start_pulse <= 0;
                done_reg <= 0; busy_reg <= 1;
                stream_idx <= 0; stream_active <= 1;
                stream_state <= ST_STREAM;
            end else begin
                case (stream_state)
                    ST_STREAM: begin
                        core_tdata <= mmio_in[stream_idx];
                        core_tvalid <= 1'b1;
                        core_tlast <= (stream_idx == 62);
                        if (core_tready) begin
                            if (stream_idx == 62) begin
                                core_tvalid <= 0; core_tlast <= 0;
                                stream_active <= 0;
                                stream_state <= ST_WAIT;
                            end else stream_idx <= stream_idx + 1;
                        end
                    end
                    ST_WAIT: begin
                        if (core_done) begin
                            result_class_reg <= core_class;
                            result_logit_reg <= core_logit;
                            cycle_count_reg <= cycle_counter;
                            done_reg <= 1; busy_reg <= 0;
                            stream_state <= ST_IDLE;
                        end
                    end
                    default: begin end
                endcase
            end
            // DMA-path completion (MMIO not active)
            if (!stream_active && stream_state==ST_IDLE && core_done && !done_reg) begin
                result_class_reg <= core_class;
                result_logit_reg <= core_logit;
                cycle_count_reg <= cycle_counter;
                done_reg <= 1; busy_reg <= 0;
            end
        end
    end

    // AXI-Lite write
    reg [9:0] awaddr_r;
    reg aw_en;
    integer wi;
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            s_axi_awready <= 0; s_axi_wready <= 0;
            s_axi_bvalid <= 0; s_axi_bresp <= 0; aw_en <= 1;
        end else begin
            s_axi_awready <= 0; s_axi_wready <= 0;
            if (aw_en && s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid) begin
                awaddr_r <= s_axi_awaddr;
                s_axi_awready <= 1; s_axi_wready <= 1; aw_en <= 0;
                // Decode
                if (s_axi_awaddr == 10'h000) begin
                    if (s_axi_wdata[0]) start_pulse <= 1'b1;
                end else if (s_axi_awaddr >= 10'h100 && s_axi_awaddr < 10'h1FC) begin
                    wi = (s_axi_awaddr - 10'h100) >> 2;
                    if (wi >= 0 && wi < 63)
                        mmio_in[wi] <= s_axi_wdata[15:0];
                end
                s_axi_bvalid <= 1; s_axi_bresp <= 0;
            end
            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 0; aw_en <= 1;
            end
        end
    end

    // AXI-Lite read
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            s_axi_arready <= 0; s_axi_rvalid <= 0; s_axi_rdata <= 0; s_axi_rresp <= 0;
        end else begin
            s_axi_arready <= 0;
            if (s_axi_arvalid && !s_axi_rvalid) begin
                s_axi_arready <= 1;
                case (s_axi_araddr)
                    10'h000: s_axi_rdata <= {31'b0, start_pulse};
                    10'h004: s_axi_rdata <= {30'b0, busy_reg, done_reg};
                    10'h008: s_axi_rdata <= {29'b0, result_class_reg};
                    10'h00C: s_axi_rdata <= {{16{result_logit_reg[15]}}, result_logit_reg};
                    10'h010: s_axi_rdata <= 32'd63;
                    10'h014: s_axi_rdata <= cycle_count_reg;
                    default: begin
                        if (s_axi_araddr >= 10'h100 && s_axi_araddr < 10'h1FC) begin
                            wi = (s_axi_araddr - 10'h100) >> 2;
                            s_axi_rdata <= (wi>=0 && wi<63) ? {{16{mmio_in[wi][15]}}, mmio_in[wi]} : 32'h0;
                        end else s_axi_rdata <= 32'hDEADBEEF;
                    end
                endcase
                s_axi_rvalid <= 1; s_axi_rresp <= 0;
            end
            if (s_axi_rvalid && s_axi_rready) s_axi_rvalid <= 0;
        end
    end

endmodule
