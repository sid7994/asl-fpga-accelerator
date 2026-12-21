// mlp_top.v — AXI4-Stream top-level for the Zynq PL
// Wraps mlp_core with an AXI4-Stream slave (input) / master (output):
// 63x 16-bit Q8.8 landmarks in, 3-bit class + 16-bit logit out.
// This is the standalone inference core used for the Vivado
// implementation results in README.md. For the PYNQ-Z2 board top with
// AXI-Lite control, LEDs and DDS audio, see mlp_top_pynq.v.
// Target: 100 MHz, Zynq-7000 (XC7Z020).

`timescale 1ns / 1ps

module mlp_top (
    input  wire        aclk,
    input  wire        aresetn,
    // AXI4-Stream Slave (input landmarks)
    input  wire signed [15:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,
    input  wire        s_axis_tlast,
    // AXI4-Stream Master (output class)
    output wire [2:0]  m_axis_tdata,
    output wire signed [15:0] m_axis_logit,
    output wire        m_axis_tvalid,
    input  wire        m_axis_tready,
    output wire        done
);

    mlp_core u_core (
        .clk(aclk), .rst_n(aresetn),
        .s_axis_tdata(s_axis_tdata),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tlast(s_axis_tlast),
        .m_axis_tdata(m_axis_tdata),
        .m_axis_logit(m_axis_logit),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .done(done)
    );

endmodule
