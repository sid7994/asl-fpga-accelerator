// dds_tone.v — DDS sine tone generator for the ASL demo
//
// Maps the predicted class to an audible tone:
//   tone_frequency = 440 + class_index * 110 Hz
//   A=440, B=550, C=660, G=770, L=880, Y=990 Hz (class order A,B,C,G,L,Y)
//
// 32-bit phase accumulator advanced once per output sample. The sample
// tick divides the 100 MHz clock by 2268, giving Fs = 100 MHz / 2268
// = 44.09 kHz; the phase increments below are round(freq * 2^32 / Fs)
// so the output frequencies are as listed at that sample rate.
// The sine is a 256-entry quarter-wave LUT (0..90 degrees,
// round(32767*sin(2*pi*i/1024)) for i in 0..255) with quadrant
// reconstruction, producing signed 16-bit samples. On the PYNQ-Z2 the
// sample stream can feed an audio Pmod or a PWM output; it is not
// required for the classification pipeline itself.

`timescale 1ns / 1ps

module dds_tone (
    input  wire        clk,      // 100 MHz
    input  wire        rst_n,
    input  wire [2:0]  class_in, // 0..5
    input  wire        enable,   // high when a class is latched
    output reg  signed [15:0] sample_out,
    output reg         sample_valid
);

    // Sample tick: 100 MHz / 2268 = 44.09 kHz
    localparam SAMPLE_DIV = 2268;
    reg [11:0] div_cnt;
    reg sample_tick;

    // Phase increment per sample = round(freq * 2^32 / (100 MHz / 2268))
    reg [31:0] phase_inc;
    always @* begin
        case (class_in)
            3'd0: phase_inc = 32'd42860338; // 440 Hz
            3'd1: phase_inc = 32'd53575422; // 550 Hz
            3'd2: phase_inc = 32'd64290506; // 660 Hz
            3'd3: phase_inc = 32'd75005591; // 770 Hz
            3'd4: phase_inc = 32'd85720675; // 880 Hz
            3'd5: phase_inc = 32'd96435760; // 990 Hz
            default: phase_inc = 32'd42860338;
        endcase
    end

    reg [31:0] phase_acc;
    reg signed [15:0] sine_lut [0:255];

    // Quarter-wave sine LUT: sine_lut[i] = round(32767*sin(2*pi*i/1024))
    initial begin
        sine_lut[0] = 16'sd0; sine_lut[1] = 16'sd201; sine_lut[2] = 16'sd402; sine_lut[3] = 16'sd603; sine_lut[4] = 16'sd804; sine_lut[5] = 16'sd1005; sine_lut[6] = 16'sd1206; sine_lut[7] = 16'sd1407;
        sine_lut[8] = 16'sd1608; sine_lut[9] = 16'sd1809; sine_lut[10] = 16'sd2009; sine_lut[11] = 16'sd2210; sine_lut[12] = 16'sd2410; sine_lut[13] = 16'sd2611; sine_lut[14] = 16'sd2811; sine_lut[15] = 16'sd3012;
        sine_lut[16] = 16'sd3212; sine_lut[17] = 16'sd3412; sine_lut[18] = 16'sd3612; sine_lut[19] = 16'sd3811; sine_lut[20] = 16'sd4011; sine_lut[21] = 16'sd4210; sine_lut[22] = 16'sd4410; sine_lut[23] = 16'sd4609;
        sine_lut[24] = 16'sd4808; sine_lut[25] = 16'sd5007; sine_lut[26] = 16'sd5205; sine_lut[27] = 16'sd5404; sine_lut[28] = 16'sd5602; sine_lut[29] = 16'sd5800; sine_lut[30] = 16'sd5998; sine_lut[31] = 16'sd6195;
        sine_lut[32] = 16'sd6393; sine_lut[33] = 16'sd6590; sine_lut[34] = 16'sd6786; sine_lut[35] = 16'sd6983; sine_lut[36] = 16'sd7179; sine_lut[37] = 16'sd7375; sine_lut[38] = 16'sd7571; sine_lut[39] = 16'sd7767;
        sine_lut[40] = 16'sd7962; sine_lut[41] = 16'sd8157; sine_lut[42] = 16'sd8351; sine_lut[43] = 16'sd8545; sine_lut[44] = 16'sd8739; sine_lut[45] = 16'sd8933; sine_lut[46] = 16'sd9126; sine_lut[47] = 16'sd9319;
        sine_lut[48] = 16'sd9512; sine_lut[49] = 16'sd9704; sine_lut[50] = 16'sd9896; sine_lut[51] = 16'sd10087; sine_lut[52] = 16'sd10278; sine_lut[53] = 16'sd10469; sine_lut[54] = 16'sd10659; sine_lut[55] = 16'sd10849;
        sine_lut[56] = 16'sd11039; sine_lut[57] = 16'sd11228; sine_lut[58] = 16'sd11417; sine_lut[59] = 16'sd11605; sine_lut[60] = 16'sd11793; sine_lut[61] = 16'sd11980; sine_lut[62] = 16'sd12167; sine_lut[63] = 16'sd12353;
        sine_lut[64] = 16'sd12539; sine_lut[65] = 16'sd12725; sine_lut[66] = 16'sd12910; sine_lut[67] = 16'sd13094; sine_lut[68] = 16'sd13279; sine_lut[69] = 16'sd13462; sine_lut[70] = 16'sd13645; sine_lut[71] = 16'sd13828;
        sine_lut[72] = 16'sd14010; sine_lut[73] = 16'sd14191; sine_lut[74] = 16'sd14372; sine_lut[75] = 16'sd14553; sine_lut[76] = 16'sd14732; sine_lut[77] = 16'sd14912; sine_lut[78] = 16'sd15090; sine_lut[79] = 16'sd15269;
        sine_lut[80] = 16'sd15446; sine_lut[81] = 16'sd15623; sine_lut[82] = 16'sd15800; sine_lut[83] = 16'sd15976; sine_lut[84] = 16'sd16151; sine_lut[85] = 16'sd16325; sine_lut[86] = 16'sd16499; sine_lut[87] = 16'sd16673;
        sine_lut[88] = 16'sd16846; sine_lut[89] = 16'sd17018; sine_lut[90] = 16'sd17189; sine_lut[91] = 16'sd17360; sine_lut[92] = 16'sd17530; sine_lut[93] = 16'sd17700; sine_lut[94] = 16'sd17869; sine_lut[95] = 16'sd18037;
        sine_lut[96] = 16'sd18204; sine_lut[97] = 16'sd18371; sine_lut[98] = 16'sd18537; sine_lut[99] = 16'sd18703; sine_lut[100] = 16'sd18868; sine_lut[101] = 16'sd19032; sine_lut[102] = 16'sd19195; sine_lut[103] = 16'sd19357;
        sine_lut[104] = 16'sd19519; sine_lut[105] = 16'sd19680; sine_lut[106] = 16'sd19841; sine_lut[107] = 16'sd20000; sine_lut[108] = 16'sd20159; sine_lut[109] = 16'sd20317; sine_lut[110] = 16'sd20475; sine_lut[111] = 16'sd20631;
        sine_lut[112] = 16'sd20787; sine_lut[113] = 16'sd20942; sine_lut[114] = 16'sd21096; sine_lut[115] = 16'sd21250; sine_lut[116] = 16'sd21403; sine_lut[117] = 16'sd21554; sine_lut[118] = 16'sd21705; sine_lut[119] = 16'sd21856;
        sine_lut[120] = 16'sd22005; sine_lut[121] = 16'sd22154; sine_lut[122] = 16'sd22301; sine_lut[123] = 16'sd22448; sine_lut[124] = 16'sd22594; sine_lut[125] = 16'sd22739; sine_lut[126] = 16'sd22884; sine_lut[127] = 16'sd23027;
        sine_lut[128] = 16'sd23170; sine_lut[129] = 16'sd23311; sine_lut[130] = 16'sd23452; sine_lut[131] = 16'sd23592; sine_lut[132] = 16'sd23731; sine_lut[133] = 16'sd23870; sine_lut[134] = 16'sd24007; sine_lut[135] = 16'sd24143;
        sine_lut[136] = 16'sd24279; sine_lut[137] = 16'sd24413; sine_lut[138] = 16'sd24547; sine_lut[139] = 16'sd24680; sine_lut[140] = 16'sd24811; sine_lut[141] = 16'sd24942; sine_lut[142] = 16'sd25072; sine_lut[143] = 16'sd25201;
        sine_lut[144] = 16'sd25329; sine_lut[145] = 16'sd25456; sine_lut[146] = 16'sd25582; sine_lut[147] = 16'sd25708; sine_lut[148] = 16'sd25832; sine_lut[149] = 16'sd25955; sine_lut[150] = 16'sd26077; sine_lut[151] = 16'sd26198;
        sine_lut[152] = 16'sd26319; sine_lut[153] = 16'sd26438; sine_lut[154] = 16'sd26556; sine_lut[155] = 16'sd26674; sine_lut[156] = 16'sd26790; sine_lut[157] = 16'sd26905; sine_lut[158] = 16'sd27019; sine_lut[159] = 16'sd27133;
        sine_lut[160] = 16'sd27245; sine_lut[161] = 16'sd27356; sine_lut[162] = 16'sd27466; sine_lut[163] = 16'sd27575; sine_lut[164] = 16'sd27683; sine_lut[165] = 16'sd27790; sine_lut[166] = 16'sd27896; sine_lut[167] = 16'sd28001;
        sine_lut[168] = 16'sd28105; sine_lut[169] = 16'sd28208; sine_lut[170] = 16'sd28310; sine_lut[171] = 16'sd28411; sine_lut[172] = 16'sd28510; sine_lut[173] = 16'sd28609; sine_lut[174] = 16'sd28706; sine_lut[175] = 16'sd28803;
        sine_lut[176] = 16'sd28898; sine_lut[177] = 16'sd28992; sine_lut[178] = 16'sd29085; sine_lut[179] = 16'sd29177; sine_lut[180] = 16'sd29268; sine_lut[181] = 16'sd29358; sine_lut[182] = 16'sd29447; sine_lut[183] = 16'sd29534;
        sine_lut[184] = 16'sd29621; sine_lut[185] = 16'sd29706; sine_lut[186] = 16'sd29791; sine_lut[187] = 16'sd29874; sine_lut[188] = 16'sd29956; sine_lut[189] = 16'sd30037; sine_lut[190] = 16'sd30117; sine_lut[191] = 16'sd30195;
        sine_lut[192] = 16'sd30273; sine_lut[193] = 16'sd30349; sine_lut[194] = 16'sd30424; sine_lut[195] = 16'sd30498; sine_lut[196] = 16'sd30571; sine_lut[197] = 16'sd30643; sine_lut[198] = 16'sd30714; sine_lut[199] = 16'sd30783;
        sine_lut[200] = 16'sd30852; sine_lut[201] = 16'sd30919; sine_lut[202] = 16'sd30985; sine_lut[203] = 16'sd31050; sine_lut[204] = 16'sd31113; sine_lut[205] = 16'sd31176; sine_lut[206] = 16'sd31237; sine_lut[207] = 16'sd31297;
        sine_lut[208] = 16'sd31356; sine_lut[209] = 16'sd31414; sine_lut[210] = 16'sd31470; sine_lut[211] = 16'sd31526; sine_lut[212] = 16'sd31580; sine_lut[213] = 16'sd31633; sine_lut[214] = 16'sd31685; sine_lut[215] = 16'sd31736;
        sine_lut[216] = 16'sd31785; sine_lut[217] = 16'sd31833; sine_lut[218] = 16'sd31880; sine_lut[219] = 16'sd31926; sine_lut[220] = 16'sd31971; sine_lut[221] = 16'sd32014; sine_lut[222] = 16'sd32057; sine_lut[223] = 16'sd32098;
        sine_lut[224] = 16'sd32137; sine_lut[225] = 16'sd32176; sine_lut[226] = 16'sd32213; sine_lut[227] = 16'sd32250; sine_lut[228] = 16'sd32285; sine_lut[229] = 16'sd32318; sine_lut[230] = 16'sd32351; sine_lut[231] = 16'sd32382;
        sine_lut[232] = 16'sd32412; sine_lut[233] = 16'sd32441; sine_lut[234] = 16'sd32469; sine_lut[235] = 16'sd32495; sine_lut[236] = 16'sd32521; sine_lut[237] = 16'sd32545; sine_lut[238] = 16'sd32567; sine_lut[239] = 16'sd32589;
        sine_lut[240] = 16'sd32609; sine_lut[241] = 16'sd32628; sine_lut[242] = 16'sd32646; sine_lut[243] = 16'sd32663; sine_lut[244] = 16'sd32678; sine_lut[245] = 16'sd32692; sine_lut[246] = 16'sd32705; sine_lut[247] = 16'sd32717;
        sine_lut[248] = 16'sd32728; sine_lut[249] = 16'sd32737; sine_lut[250] = 16'sd32745; sine_lut[251] = 16'sd32752; sine_lut[252] = 16'sd32757; sine_lut[253] = 16'sd32761; sine_lut[254] = 16'sd32765; sine_lut[255] = 16'sd32766;
    end

    // Quadrant reconstruction: phase[31:30] selects the quadrant,
    // phase[29:22] the position within it (mirrored in odd quadrants).
    wire [7:0] lut_addr = phase_acc[30] ? (8'd255 - phase_acc[29:22])
                                        : phase_acc[29:22];
    wire signed [15:0] sine_mag = sine_lut[lut_addr];
    wire signed [15:0] sine_val = phase_acc[31] ? -sine_mag : sine_mag;

    // Sample tick generator
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin div_cnt <= 0; sample_tick <= 0; end
        else if (div_cnt == SAMPLE_DIV-1) begin div_cnt <= 0; sample_tick <= 1; end
        else begin div_cnt <= div_cnt + 1; sample_tick <= 0; end
    end

    // Phase accumulator + sample output. The phase holds while disabled,
    // so the tone resumes where it stopped when re-enabled.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            phase_acc <= 0; sample_out <= 0; sample_valid <= 0;
        end else if (sample_tick && enable) begin
            sample_out <= sine_val;
            phase_acc <= phase_acc + phase_inc;
            sample_valid <= 1;
        end else sample_valid <= 0;
    end

endmodule
