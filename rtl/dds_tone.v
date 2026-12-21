// dds_tone.v — DDS Audio Tone for ASL demo
// Software stand-in: tone_frequency = 440 + class_index * 110 Hz
//   A=440, B=550, C=660, G=770, L=880, Y=990 Hz (class order A,B,C,G,L,Y)
//   32-bit phase accumulator, 44.1 kHz sample rate, 100 MHz clock.
//   Sine via quarter-wave LUT (256 entries, 16-bit) — small, synthesizable.
//   For PYNQ-Z2 demo, feed audio_sample to an audio Pmod / PWM.
//   If no audio hardware, LED output alone still proves the pipeline.

`timescale 1ns / 1ps

module dds_tone (
    input  wire        clk,      // 100 MHz
    input  wire        rst_n,
    input  wire [2:0]  class_in, // 0..5
    input  wire        enable,   // high when a class is latched
    output reg  signed [15:0] sample_out,
    output reg         sample_valid
);

    // 44.1 kHz sample tick: 100MHz / 44100 ≈ 2267.57, use 2268
    localparam SAMPLE_DIV = 2268;
    reg [11:0] div_cnt;
    reg sample_tick;

    // Phase increment = freq * 2^32 / 100MHz
    // Precomputed for 440 + idx*110 Hz (rounded):
    //   440Hz: 18897856, 550Hz: 23622320, 660Hz: 28346784,
    //   770Hz: 33071248, 880Hz: 37795712, 990Hz: 42520176
    reg [31:0] phase_inc;
    always @* begin
        case (class_in)
            3'd0: phase_inc = 32'd18897856;
            3'd1: phase_inc = 32'd23622320;
            3'd2: phase_inc = 32'd28346784;
            3'd3: phase_inc = 32'd33071248;
            3'd4: phase_inc = 32'd37795712;
            3'd5: phase_inc = 32'd42520176;
            default: phase_inc = 32'd18897856;
        endcase
    end

    reg [31:0] phase_acc;
    reg [7:0] lut_addr;
    reg signed [15:0] sine_lut [0:255];

    // Quarter-wave sine LUT init (simulation + BRAM init)
    // Values generated as round(32767*sin(2*pi*i/1024)) for i in 0..255
    // covering 0..90 degrees; full sine is reconstructed in logic below.
    // For brevity in this starter, we use a simple triangle approximation
    // in the output logic if LUT is not initialised — see below.
    // In Vivado, replace with a $readmemh sine LUT or a CORDIC.
    integer i;
    initial begin
        for (i=0; i<256; i=i+1)
            sine_lut[i] = 16'sd0; // placeholder — see note in README
    end

    // Sample tick generator
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin div_cnt <= 0; sample_tick <= 0; end
        else if (div_cnt == SAMPLE_DIV-1) begin div_cnt <= 0; sample_tick <= 1; end
        else begin div_cnt <= div_cnt + 1; sample_tick <= 0; end
    end

    // Phase accumulator + output (triangle approx for starter — swap in LUT/CORDIC for clean sine)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            phase_acc <= 0; sample_out <= 0; sample_valid <= 0;
        end else if (sample_tick && enable) begin
            phase_acc <= phase_acc + phase_inc;
            // Triangle wave from phase[31:30] quadrant + phase[29:22] magnitude
            // This is audible and proves DDS timing; replace with sine LUT for final demo.
            case (phase_acc[31:30])
                2'b00: sample_out <= {phase_acc[29:22], 8'b0} - 16'sd8192;
                2'b01: sample_out <= 16'sd8192 - {phase_acc[29:22], 8'b0};
                2'b10: sample_out <= -{phase_acc[29:22], 8'b0} + 16'sd8192;
                default: sample_out <= -16'sd8192 + {phase_acc[29:22], 8'b0};
            endcase
            sample_valid <= 1;
        end else sample_valid <= 0;
    end

endmodule
