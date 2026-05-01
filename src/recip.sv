`default_nettype none
// recip.sv — LUT-based reciprocal, Q6.10 (16-bit, 1.0 = 1024)
// Narrowed from Q10.10 (20-bit) to Q6.10 (16-bit).
// LZC reduced from 20 to 16 cases. Shifters narrowed accordingly.
// Fractional precision unchanged: M=10, 1.0=1024.

/* verilator lint_off DECLFILENAME */
module recip_lut (
  input  logic [6:0] idx,    // scale_data[9:3], valid range [64,127]
  output logic [10:0] out    // reciprocal in [1024,2047]
);
  logic [10:0] rom [0:127];
  initial begin
    rom[64] = 11'd2032;
    rom[65] = 11'd2001;
    rom[66] = 11'd1971;
    rom[67] = 11'd1942;
    rom[68] = 11'd1913;
    rom[69] = 11'd1886;
    rom[70] = 11'd1859;
    rom[71] = 11'd1833;
    rom[72] = 11'd1808;
    rom[73] = 11'd1783;
    rom[74] = 11'd1759;
    rom[75] = 11'd1736;
    rom[76] = 11'd1713;
    rom[77] = 11'd1691;
    rom[78] = 11'd1670;
    rom[79] = 11'd1649;
    rom[80] = 11'd1628;
    rom[81] = 11'd1608;
    rom[82] = 11'd1589;
    rom[83] = 11'd1570;
    rom[84] = 11'd1551;
    rom[85] = 11'd1533;
    rom[86] = 11'd1515;
    rom[87] = 11'd1498;
    rom[88] = 11'd1481;
    rom[89] = 11'd1464;
    rom[90] = 11'd1448;
    rom[91] = 11'd1432;
    rom[92] = 11'd1417;
    rom[93] = 11'd1402;
    rom[94] = 11'd1387;
    rom[95] = 11'd1372;
    rom[96] = 11'd1358;
    rom[97] = 11'd1344;
    rom[98] = 11'd1331;
    rom[99] = 11'd1317;
    rom[100] = 11'd1304;
    rom[101] = 11'd1291;
    rom[102] = 11'd1279;
    rom[103] = 11'd1266;
    rom[104] = 11'd1254;
    rom[105] = 11'd1242;
    rom[106] = 11'd1231;
    rom[107] = 11'd1219;
    rom[108] = 11'd1208;
    rom[109] = 11'd1197;
    rom[110] = 11'd1186;
    rom[111] = 11'd1176;
    rom[112] = 11'd1165;
    rom[113] = 11'd1155;
    rom[114] = 11'd1145;
    rom[115] = 11'd1135;
    rom[116] = 11'd1125;
    rom[117] = 11'd1116;
    rom[118] = 11'd1106;
    rom[119] = 11'd1097;
    rom[120] = 11'd1088;
    rom[121] = 11'd1079;
    rom[122] = 11'd1070;
    rom[123] = 11'd1061;
    rom[124] = 11'd1053;
    rom[125] = 11'd1044;
    rom[126] = 11'd1036;
    rom[127] = 11'd1028;
    for (int i = 0; i < 64; i++) rom[i] = 11'd2047;
  end
  assign out = rom[idx];
endmodule
/* verilator lint_on DECLFILENAME */

module recip (
  input  logic [15:0] i_data,   // Q6.10 input (16-bit)
  input  logic        i_abs,
  output logic [15:0] o_data,   // Q6.10 output (16-bit)
  output logic        o_sat
);
  localparam [15:0] NSAT = 16'hFFFF;

  wire sign = i_data[15];
  wire [15:0] unsigned_data = sign ? (~i_data + 16'd1) : i_data;

  // LZC: 16-bit input, 4-bit count (0..16)
  logic [3:0] lzc;
  always_comb casez (unsigned_data)
    16'b1???????????????: lzc = 4'd0;
    16'b01??????????????: lzc = 4'd1;
    16'b001?????????????: lzc = 4'd2;
    16'b0001????????????: lzc = 4'd3;
    16'b00001???????????: lzc = 4'd4;
    16'b000001??????????: lzc = 4'd5;
    16'b0000001?????????: lzc = 4'd6;
    16'b00000001????????: lzc = 4'd7;
    16'b000000001???????: lzc = 4'd8;
    16'b0000000001??????: lzc = 4'd9;
    16'b00000000001?????: lzc = 4'd10;
    16'b000000000001????: lzc = 4'd11;
    16'b0000000000001???: lzc = 4'd12;
    16'b00000000000001??: lzc = 4'd13;
    16'b000000000000001?: lzc = 4'd14;
    16'b0000000000000001: lzc = 4'd15;
    default:              lzc = 4'd15; // zero input → saturate
  endcase

  // rescale_lzc = M_norm - lzc where M_norm = word_width-1 - target_bit = 15-9 = 6
  // (was M=10 for 20-bit input; now M=6 for 16-bit input, same fractional bits)
  wire signed [4:0] rescale_lzc = 5'sd6 - $signed({1'b0, lzc});

  // Normalize: shift so MSB lands at bit 9 → value in [512, 1023]
  wire [15:0] scale_data =
    (6 >= lzc) ? unsigned_data >> (6 - lzc) :
                 unsigned_data << (lzc - 6);

  // ROM lookup — separate module prevents constant folding
  wire [10:0] lut_out;
  recip_lut u_lut (.idx(scale_data[9:3]), .out(lut_out));

  // Rescale LUT output back
  wire [3:0] rescale_lzc_abs = rescale_lzc[4] ?
    (~rescale_lzc[3:0] + 4'd1) : rescale_lzc[3:0];
  wire [31:0] rescale_data =
    rescale_lzc[4] ? ({21'b0, lut_out} << rescale_lzc_abs) :
                     ({21'b0, lut_out} >> rescale_lzc_abs);

  // Saturate to 16-bit
  assign o_sat = |rescale_data[31:16];
  wire [15:0] sat_data = o_sat ? NSAT : rescale_data[15:0];
  assign o_data = (sign && !i_abs) ? (~sat_data + 16'd1) : sat_data;

endmodule

// `default_nettype none
// // recip.sv — LUT-based reciprocal, Q6.10 (16-bit, 1.0 = 1024)
// // Narrowed from Q10.10 (20-bit) to Q6.10 (16-bit).
// // LZC reduced from 20 to 16 cases. Shifters narrowed accordingly.
// // Fractional precision unchanged: M=10, 1.0=1024.
// 
// /* verilator lint_off DECLFILENAME */
// module recip_lut (
//   input  logic [4:0] idx,    // scale_data[9:5], valid range [16,31]
//   output logic [10:0] out    // reciprocal in [1024,2047]
// );
//   logic [10:0] rom [0:31];
//   initial begin
//     rom[16] = 11'd1986;
//     rom[17] = 11'd1872;
//     rom[18] = 11'd1771;
//     rom[19] = 11'd1680;
//     rom[20] = 11'd1598;
//     rom[21] = 11'd1524;
//     rom[22] = 11'd1456;
//     rom[23] = 11'd1394;
//     rom[24] = 11'd1337;
//     rom[25] = 11'd1285;
//     rom[26] = 11'd1237;
//     rom[27] = 11'd1192;
//     rom[28] = 11'd1150;
//     rom[29] = 11'd1111;
//     rom[30] = 11'd1074;
//     rom[31] = 11'd1040;
//     for (int i = 0; i < 16; i++) rom[i] = 11'd2047;
//   end
//   assign out = rom[idx];
// endmodule
// /* verilator lint_on DECLFILENAME */
// 
// module recip (
//   input  logic [15:0] i_data,   // Q6.10 input (16-bit)
//   input  logic        i_abs,
//   output logic [15:0] o_data,   // Q6.10 output (16-bit)
//   output logic        o_sat
// );
//   localparam [15:0] NSAT = 16'hFFFF;
// 
//   wire sign = i_data[15];
//   wire [15:0] unsigned_data = sign ? (~i_data + 16'd1) : i_data;
// 
//   // LZC: 16-bit input, 4-bit count (0..16)
//   logic [3:0] lzc;
//   always_comb casez (unsigned_data)
//     16'b1???????????????: lzc = 4'd0;
//     16'b01??????????????: lzc = 4'd1;
//     16'b001?????????????: lzc = 4'd2;
//     16'b0001????????????: lzc = 4'd3;
//     16'b00001???????????: lzc = 4'd4;
//     16'b000001??????????: lzc = 4'd5;
//     16'b0000001?????????: lzc = 4'd6;
//     16'b00000001????????: lzc = 4'd7;
//     16'b000000001???????: lzc = 4'd8;
//     16'b0000000001??????: lzc = 4'd9;
//     16'b00000000001?????: lzc = 4'd10;
//     16'b000000000001????: lzc = 4'd11;
//     16'b0000000000001???: lzc = 4'd12;
//     16'b00000000000001??: lzc = 4'd13;
//     16'b000000000000001?: lzc = 4'd14;
//     16'b0000000000000001: lzc = 4'd15;
//     default:              lzc = 4'd15; // zero input → saturate
//   endcase
// 
//   // rescale_lzc = M_norm - lzc where M_norm = word_width-1 - target_bit = 15-9 = 6
//   // (was M=10 for 20-bit input; now M=6 for 16-bit input, same fractional bits)
//   wire signed [4:0] rescale_lzc = 5'sd6 - $signed({1'b0, lzc});
// 
//   // Normalize: shift so MSB lands at bit 9 → value in [512, 1023]
//   wire [15:0] scale_data =
//     (6 >= lzc) ? unsigned_data >> (6 - lzc) :
//                  unsigned_data << (lzc - 6);
// 
//   // ROM lookup — separate module prevents constant folding
//   wire [10:0] lut_out;
//   recip_lut u_lut (.idx(scale_data[9:5]), .out(lut_out));
// 
//   // Rescale LUT output back
//   wire [3:0] rescale_lzc_abs = rescale_lzc[4] ?
//     (~rescale_lzc[3:0] + 4'd1) : rescale_lzc[3:0];
//   wire [31:0] rescale_data =
//     rescale_lzc[4] ? ({21'b0, lut_out} << rescale_lzc_abs) :
//                      ({21'b0, lut_out} >> rescale_lzc_abs);
// 
//   // Saturate to 16-bit
//   assign o_sat = |rescale_data[31:16];
//   wire [15:0] sat_data = o_sat ? NSAT : rescale_data[15:0];
//   assign o_data = (sign && !i_abs) ? (~sat_data + 16'd1) : sat_data;
// 
// endmodule
// 
// // `default_nettype none
// // // recip.sv — LUT-based reciprocal, Q6.10 (16-bit, 1.0 = 1024)
// // // Narrowed from Q10.10 (20-bit) to Q6.10 (16-bit).
// // // LZC reduced from 20 to 16 cases. Shifters narrowed accordingly.
// // // Fractional precision unchanged: M=10, 1.0=1024.
// // 
// // /* verilator lint_off DECLFILENAME */
// // module recip_lut (
// //   input  logic [5:0] idx,    // scale_data[9:4], valid range [32,63]
// //   output logic [10:0] out    // reciprocal in [1024,2047]
// // );
// //   logic [10:0] rom [0:63];
// //   initial begin
// //     rom[32] = 11'd2016;
// //     rom[33] = 11'd1956;
// //     rom[34] = 11'd1900;
// //     rom[35] = 11'd1846;
// //     rom[36] = 11'd1796;
// //     rom[37] = 11'd1748;
// //     rom[38] = 11'd1702;
// //     rom[39] = 11'd1659;
// //     rom[40] = 11'd1618;
// //     rom[41] = 11'd1579;
// //     rom[42] = 11'd1542;
// //     rom[43] = 11'd1507;
// //     rom[44] = 11'd1473;
// //     rom[45] = 11'd1440;
// //     rom[46] = 11'd1409;
// //     rom[47] = 11'd1380;
// //     rom[48] = 11'd1351;
// //     rom[49] = 11'd1324;
// //     rom[50] = 11'd1298;
// //     rom[51] = 11'd1273;
// //     rom[52] = 11'd1248;
// //     rom[53] = 11'd1225;
// //     rom[54] = 11'd1202;
// //     rom[55] = 11'd1181;
// //     rom[56] = 11'd1160;
// //     rom[57] = 11'd1140;
// //     rom[58] = 11'd1120;
// //     rom[59] = 11'd1101;
// //     rom[60] = 11'd1083;
// //     rom[61] = 11'd1066;
// //     rom[62] = 11'd1049;
// //     rom[63] = 11'd1032;
// //     for (int i = 0; i < 32; i++) rom[i] = 11'd2047;
// //   end
// //   assign out = rom[idx];
// // endmodule
// // /* verilator lint_on DECLFILENAME */
// // 
// // module recip (
// //   input  logic [15:0] i_data,   // Q6.10 input (16-bit)
// //   input  logic        i_abs,
// //   output logic [15:0] o_data,   // Q6.10 output (16-bit)
// //   output logic        o_sat
// // );
// //   localparam [15:0] NSAT = 16'hFFFF;
// // 
// //   wire sign = i_data[15];
// //   wire [15:0] unsigned_data = sign ? (~i_data + 16'd1) : i_data;
// // 
// //   // LZC: 16-bit input, 4-bit count (0..16)
// //   logic [3:0] lzc;
// //   always_comb casez (unsigned_data)
// //     16'b1???????????????: lzc = 4'd0;
// //     16'b01??????????????: lzc = 4'd1;
// //     16'b001?????????????: lzc = 4'd2;
// //     16'b0001????????????: lzc = 4'd3;
// //     16'b00001???????????: lzc = 4'd4;
// //     16'b000001??????????: lzc = 4'd5;
// //     16'b0000001?????????: lzc = 4'd6;
// //     16'b00000001????????: lzc = 4'd7;
// //     16'b000000001???????: lzc = 4'd8;
// //     16'b0000000001??????: lzc = 4'd9;
// //     16'b00000000001?????: lzc = 4'd10;
// //     16'b000000000001????: lzc = 4'd11;
// //     16'b0000000000001???: lzc = 4'd12;
// //     16'b00000000000001??: lzc = 4'd13;
// //     16'b000000000000001?: lzc = 4'd14;
// //     16'b0000000000000001: lzc = 4'd15;
// //     default:              lzc = 4'd15; // zero input → saturate
// //   endcase
// // 
// //   // rescale_lzc = M_norm - lzc where M_norm = word_width-1 - target_bit = 15-9 = 6
// //   // (was M=10 for 20-bit input; now M=6 for 16-bit input, same fractional bits)
// //   wire signed [4:0] rescale_lzc = 5'sd6 - $signed({1'b0, lzc});
// // 
// //   // Normalize: shift so MSB lands at bit 9 → value in [512, 1023]
// //   wire [15:0] scale_data =
// //     (6 >= lzc) ? unsigned_data >> (6 - lzc) :
// //                  unsigned_data << (lzc - 6);
// // 
// //   // ROM lookup — separate module prevents constant folding
// //   wire [10:0] lut_out;
// //   recip_lut u_lut (.idx(scale_data[9:4]), .out(lut_out));
// // 
// //   // Rescale LUT output back
// //   wire [3:0] rescale_lzc_abs = rescale_lzc[4] ?
// //     (~rescale_lzc[3:0] + 4'd1) : rescale_lzc[3:0];
// //   wire [31:0] rescale_data =
// //     rescale_lzc[4] ? ({21'b0, lut_out} << rescale_lzc_abs) :
// //                      ({21'b0, lut_out} >> rescale_lzc_abs);
// // 
// //   // Saturate to 16-bit
// //   assign o_sat = |rescale_data[31:16];
// //   wire [15:0] sat_data = o_sat ? NSAT : rescale_data[15:0];
// //   assign o_data = (sign && !i_abs) ? (~sat_data + 16'd1) : sat_data;
// // 
// // endmodule
// // 
// // `default_nettype none
// // // recip.sv — LUT-based reciprocal, Q6.10 (16-bit, 1.0 = 1024)
// // // Narrowed from Q10.10 (20-bit) to Q6.10 (16-bit).
// // // LZC reduced from 20 to 16 cases. Shifters narrowed accordingly.
// // // Fractional precision unchanged: M=10, 1.0=1024.
// // 
// // /* verilator lint_off DECLFILENAME */
// // module recip_lut (
// //   input  logic [6:0] idx,    // scale_data[9:3], valid range [64,127]
// //   output logic [10:0] out    // reciprocal in [1024,2047]
// // );
// //   logic [10:0] rom [0:127];
// //   initial begin
// //     rom[64]  = 11'd2032; rom[65]  = 11'd2001; rom[66]  = 11'd1971; rom[67]  = 11'd1942;
// //     rom[68]  = 11'd1913; rom[69]  = 11'd1886; rom[70]  = 11'd1859; rom[71]  = 11'd1833;
// //     rom[72]  = 11'd1808; rom[73]  = 11'd1783; rom[74]  = 11'd1759; rom[75]  = 11'd1736;
// //     rom[76]  = 11'd1713; rom[77]  = 11'd1691; rom[78]  = 11'd1670; rom[79]  = 11'd1649;
// //     rom[80]  = 11'd1628; rom[81]  = 11'd1608; rom[82]  = 11'd1589; rom[83]  = 11'd1570;
// //     rom[84]  = 11'd1551; rom[85]  = 11'd1533; rom[86]  = 11'd1515; rom[87]  = 11'd1498;
// //     rom[88]  = 11'd1481; rom[89]  = 11'd1464; rom[90]  = 11'd1448; rom[91]  = 11'd1432;
// //     rom[92]  = 11'd1417; rom[93]  = 11'd1402; rom[94]  = 11'd1387; rom[95]  = 11'd1372;
// //     rom[96]  = 11'd1358; rom[97]  = 11'd1344; rom[98]  = 11'd1331; rom[99]  = 11'd1317;
// //     rom[100] = 11'd1304; rom[101] = 11'd1291; rom[102] = 11'd1279; rom[103] = 11'd1266;
// //     rom[104] = 11'd1254; rom[105] = 11'd1242; rom[106] = 11'd1231; rom[107] = 11'd1219;
// //     rom[108] = 11'd1208; rom[109] = 11'd1197; rom[110] = 11'd1186; rom[111] = 11'd1176;
// //     rom[112] = 11'd1165; rom[113] = 11'd1155; rom[114] = 11'd1145; rom[115] = 11'd1135;
// //     rom[116] = 11'd1125; rom[117] = 11'd1116; rom[118] = 11'd1106; rom[119] = 11'd1097;
// //     rom[120] = 11'd1088; rom[121] = 11'd1079; rom[122] = 11'd1070; rom[123] = 11'd1061;
// //     rom[124] = 11'd1053; rom[125] = 11'd1044; rom[126] = 11'd1036; rom[127] = 11'd1028;
// //     for (int i = 0; i < 64; i++) rom[i] = 11'd2047;
// //   end
// //   assign out = rom[idx];
// // endmodule
// // /* verilator lint_on DECLFILENAME */
// // 
// // module recip (
// //   input  logic [15:0] i_data,   // Q6.10 input (16-bit)
// //   input  logic        i_abs,
// //   output logic [15:0] o_data,   // Q6.10 output (16-bit)
// //   output logic        o_sat
// // );
// //   localparam [15:0] NSAT = 16'hFFFF;
// // 
// //   wire sign = i_data[15];
// //   wire [15:0] unsigned_data = sign ? (~i_data + 16'd1) : i_data;
// // 
// //   // LZC: 16-bit input, 4-bit count (0..16)
// //   logic [3:0] lzc;
// //   always_comb casez (unsigned_data)
// //     16'b1???????????????: lzc = 4'd0;
// //     16'b01??????????????: lzc = 4'd1;
// //     16'b001?????????????: lzc = 4'd2;
// //     16'b0001????????????: lzc = 4'd3;
// //     16'b00001???????????: lzc = 4'd4;
// //     16'b000001??????????: lzc = 4'd5;
// //     16'b0000001?????????: lzc = 4'd6;
// //     16'b00000001????????: lzc = 4'd7;
// //     16'b000000001???????: lzc = 4'd8;
// //     16'b0000000001??????: lzc = 4'd9;
// //     16'b00000000001?????: lzc = 4'd10;
// //     16'b000000000001????: lzc = 4'd11;
// //     16'b0000000000001???: lzc = 4'd12;
// //     16'b00000000000001??: lzc = 4'd13;
// //     16'b000000000000001?: lzc = 4'd14;
// //     16'b0000000000000001: lzc = 4'd15;
// //     default:              lzc = 4'd15; // zero input → saturate
// //   endcase
// // 
// //   // rescale_lzc = M_norm - lzc where M_norm = word_width-1 - target_bit = 15-9 = 6
// //   // (was M=10 for 20-bit input; now M=6 for 16-bit input, same fractional bits)
// //   wire signed [4:0] rescale_lzc = 5'sd6 - $signed({1'b0, lzc});
// // 
// //   // Normalize: shift so MSB lands at bit 9 → value in [512, 1023]
// //   wire [15:0] scale_data =
// //     (6 >= lzc) ? unsigned_data >> (6 - lzc) :
// //                  unsigned_data << (lzc - 6);
// // 
// //   // ROM lookup — separate module prevents constant folding
// //   wire [10:0] lut_out;
// //   recip_lut u_lut (.idx(scale_data[9:3]), .out(lut_out));
// // 
// //   // Rescale LUT output back
// //   wire [3:0] rescale_lzc_abs = rescale_lzc[4] ?
// //     (~rescale_lzc[3:0] + 4'd1) : rescale_lzc[3:0];
// //   wire [31:0] rescale_data =
// //     rescale_lzc[4] ? ({21'b0, lut_out} << rescale_lzc_abs) :
// //                      ({21'b0, lut_out} >> rescale_lzc_abs);
// // 
// //   // Saturate to 16-bit
// //   assign o_sat = |rescale_data[31:16];
// //   wire [15:0] sat_data = o_sat ? NSAT : rescale_data[15:0];
// //   assign o_data = (sign && !i_abs) ? (~sat_data + 16'd1) : sat_data;
// // 
// // endmodule
// 
// // `default_nettype none
// // // recip.sv — LUT-based reciprocal, Q6.10 (16-bit, 1.0 = 1024)
// // // Narrowed from Q10.10 (20-bit) to Q6.10 (16-bit).
// // // LZC reduced from 20 to 16 cases. Shifters narrowed accordingly.
// // // Fractional precision unchanged: M=10, 1.0=1024.
// // 
// // /* verilator lint_off DECLFILENAME */
// // module recip_lut (
// //   input  logic [6:0] idx,    // scale_data[9:3], valid range [64,127]
// //   output logic [10:0] out    // reciprocal in [1024,2047]
// // );
// //   logic [10:0] rom [0:127];
// //   initial begin
// //     rom[64]  = 11'd2032; rom[65]  = 11'd2001; rom[66]  = 11'd1971; rom[67]  = 11'd1942;
// //     rom[68]  = 11'd1913; rom[69]  = 11'd1886; rom[70]  = 11'd1859; rom[71]  = 11'd1833;
// //     rom[72]  = 11'd1808; rom[73]  = 11'd1783; rom[74]  = 11'd1759; rom[75]  = 11'd1736;
// //     rom[76]  = 11'd1713; rom[77]  = 11'd1691; rom[78]  = 11'd1670; rom[79]  = 11'd1649;
// //     rom[80]  = 11'd1628; rom[81]  = 11'd1608; rom[82]  = 11'd1589; rom[83]  = 11'd1570;
// //     rom[84]  = 11'd1551; rom[85]  = 11'd1533; rom[86]  = 11'd1515; rom[87]  = 11'd1498;
// //     rom[88]  = 11'd1481; rom[89]  = 11'd1464; rom[90]  = 11'd1448; rom[91]  = 11'd1432;
// //     rom[92]  = 11'd1417; rom[93]  = 11'd1402; rom[94]  = 11'd1387; rom[95]  = 11'd1372;
// //     rom[96]  = 11'd1358; rom[97]  = 11'd1344; rom[98]  = 11'd1331; rom[99]  = 11'd1317;
// //     rom[100] = 11'd1304; rom[101] = 11'd1291; rom[102] = 11'd1279; rom[103] = 11'd1266;
// //     rom[104] = 11'd1254; rom[105] = 11'd1242; rom[106] = 11'd1231; rom[107] = 11'd1219;
// //     rom[108] = 11'd1208; rom[109] = 11'd1197; rom[110] = 11'd1186; rom[111] = 11'd1176;
// //     rom[112] = 11'd1165; rom[113] = 11'd1155; rom[114] = 11'd1145; rom[115] = 11'd1135;
// //     rom[116] = 11'd1125; rom[117] = 11'd1116; rom[118] = 11'd1106; rom[119] = 11'd1097;
// //     rom[120] = 11'd1088; rom[121] = 11'd1079; rom[122] = 11'd1070; rom[123] = 11'd1061;
// //     rom[124] = 11'd1053; rom[125] = 11'd1044; rom[126] = 11'd1036; rom[127] = 11'd1028;
// //     for (int i = 0; i < 64; i++) rom[i] = 11'd2047;
// //   end
// //   assign out = rom[idx];
// // endmodule
// // /* verilator lint_on DECLFILENAME */
// // 
// // module recip (
// //   input  logic [15:0] i_data,   // Q6.10 input (16-bit)
// //   input  logic        i_abs,
// //   output logic [15:0] o_data,   // Q6.10 output (16-bit)
// //   output logic        o_sat
// // );
// //   localparam [15:0] NSAT = 16'hFFFF;
// // 
// //   wire sign = i_data[15];
// //   wire [15:0] unsigned_data = sign ? (~i_data + 16'd1) : i_data;
// // 
// //   // LZC: 16-bit input, 4-bit count (0..16)
// //   logic [3:0] lzc;
// //   always_comb casez (unsigned_data)
// //     16'b1???????????????: lzc = 4'd0;
// //     16'b01??????????????: lzc = 4'd1;
// //     16'b001?????????????: lzc = 4'd2;
// //     16'b0001????????????: lzc = 4'd3;
// //     16'b00001???????????: lzc = 4'd4;
// //     16'b000001??????????: lzc = 4'd5;
// //     16'b0000001?????????: lzc = 4'd6;
// //     16'b00000001????????: lzc = 4'd7;
// //     16'b000000001???????: lzc = 4'd8;
// //     16'b0000000001??????: lzc = 4'd9;
// //     16'b00000000001?????: lzc = 4'd10;
// //     16'b000000000001????: lzc = 4'd11;
// //     16'b0000000000001???: lzc = 4'd12;
// //     16'b00000000000001??: lzc = 4'd13;
// //     16'b000000000000001?: lzc = 4'd14;
// //     16'b0000000000000001: lzc = 4'd15;
// //     default:              lzc = 4'd15; // zero input → saturate
// //   endcase
// // 
// //   // rescale_lzc = M - lzc = 10 - lzc (signed 5-bit)
// //   wire signed [4:0] rescale_lzc = 5'sd10 - $signed({1'b0, lzc});
// // 
// //   // Normalize to [0.5, 1.0) in Q6.10 = [512, 1023]
// //   wire [15:0] scale_data =
// //     (10 >= lzc) ? unsigned_data >> (10 - lzc) :
// //                   unsigned_data << (lzc - 10);
// // 
// //   // ROM lookup — separate module prevents constant folding
// //   wire [10:0] lut_out;
// //   recip_lut u_lut (.idx(scale_data[9:3]), .out(lut_out));
// // 
// //   // Rescale LUT output back
// //   wire [3:0] rescale_lzc_abs = rescale_lzc[4] ?
// //     (~rescale_lzc[3:0] + 4'd1) : rescale_lzc[3:0];
// //   wire [31:0] rescale_data =
// //     rescale_lzc[4] ? ({21'b0, lut_out} << rescale_lzc_abs) :
// //                      ({21'b0, lut_out} >> rescale_lzc_abs);
// // 
// //   // Saturate to 16-bit
// //   assign o_sat = |rescale_data[31:16];
// //   wire [15:0] sat_data = o_sat ? NSAT : rescale_data[15:0];
// //   assign o_data = (sign && !i_abs) ? (~sat_data + 16'd1) : sat_data;
// // 
// // endmodule
