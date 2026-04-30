`default_nettype none
// recip.sv — LUT-based reciprocal, Q10.10 (1.0 = 1024)
// Replaces two-multiplier polynomial with a 64-entry ROM LUT.
// LUT is kept in a separate module so Yosys infers it as $memrd and
// doesn't fold it away during opt passes on the parent.

module recip_lut (
  input  logic [6:0] idx,    // scale_data[9:3], valid range [64,127]
  output logic [10:0] out    // reciprocal in [1024,2047]
);
  logic [10:0] rom [0:127];
  initial begin
    // entries 0..63: unused (input always normalized to [64,127])
    // entries 64..127: recip of x where x = (idx*8+4)/1024.0
    rom[64]  = 11'd2032; rom[65]  = 11'd2001; rom[66]  = 11'd1971; rom[67]  = 11'd1942;
    rom[68]  = 11'd1913; rom[69]  = 11'd1886; rom[70]  = 11'd1859; rom[71]  = 11'd1833;
    rom[72]  = 11'd1808; rom[73]  = 11'd1783; rom[74]  = 11'd1759; rom[75]  = 11'd1736;
    rom[76]  = 11'd1713; rom[77]  = 11'd1691; rom[78]  = 11'd1670; rom[79]  = 11'd1649;
    rom[80]  = 11'd1628; rom[81]  = 11'd1608; rom[82]  = 11'd1589; rom[83]  = 11'd1570;
    rom[84]  = 11'd1551; rom[85]  = 11'd1533; rom[86]  = 11'd1515; rom[87]  = 11'd1498;
    rom[88]  = 11'd1481; rom[89]  = 11'd1464; rom[90]  = 11'd1448; rom[91]  = 11'd1432;
    rom[92]  = 11'd1417; rom[93]  = 11'd1402; rom[94]  = 11'd1387; rom[95]  = 11'd1372;
    rom[96]  = 11'd1358; rom[97]  = 11'd1344; rom[98]  = 11'd1331; rom[99]  = 11'd1317;
    rom[100] = 11'd1304; rom[101] = 11'd1291; rom[102] = 11'd1279; rom[103] = 11'd1266;
    rom[104] = 11'd1254; rom[105] = 11'd1242; rom[106] = 11'd1231; rom[107] = 11'd1219;
    rom[108] = 11'd1208; rom[109] = 11'd1197; rom[110] = 11'd1186; rom[111] = 11'd1176;
    rom[112] = 11'd1165; rom[113] = 11'd1155; rom[114] = 11'd1145; rom[115] = 11'd1135;
    rom[116] = 11'd1125; rom[117] = 11'd1116; rom[118] = 11'd1106; rom[119] = 11'd1097;
    rom[120] = 11'd1088; rom[121] = 11'd1079; rom[122] = 11'd1070; rom[123] = 11'd1061;
    rom[124] = 11'd1053; rom[125] = 11'd1044; rom[126] = 11'd1036; rom[127] = 11'd1028;
    // fill unused lower entries with saturation value
    for (int i = 0; i < 64; i++) rom[i] = 11'd2047;
  end
  assign out = rom[idx];
endmodule

module recip (
  input  logic [19:0] i_data,
  input  logic        i_abs,
  output logic [19:0] o_data,
  output logic        o_sat
);
  localparam [19:0] NSAT = 20'hFFFFF;

  wire sign = i_data[19];
  wire [19:0] unsigned_data = sign ? (~i_data + 20'd1) : i_data;

  // LZC (unchanged)
  logic [4:0] lzc;
  always_comb casez (unsigned_data)
    20'b1???????????????????: lzc = 5'd0;  20'b01??????????????????: lzc = 5'd1;
    20'b001?????????????????: lzc = 5'd2;  20'b0001????????????????: lzc = 5'd3;
    20'b00001???????????????: lzc = 5'd4;  20'b000001??????????????: lzc = 5'd5;
    20'b0000001?????????????: lzc = 5'd6;  20'b00000001????????????: lzc = 5'd7;
    20'b000000001???????????: lzc = 5'd8;  20'b0000000001??????????: lzc = 5'd9;
    20'b00000000001?????????: lzc = 5'd10; 20'b000000000001????????: lzc = 5'd11;
    20'b0000000000001???????: lzc = 5'd12; 20'b00000000000001??????: lzc = 5'd13;
    20'b000000000000001?????: lzc = 5'd14; 20'b0000000000000001????: lzc = 5'd15;
    20'b00000000000000001???: lzc = 5'd16; 20'b000000000000000001??: lzc = 5'd17;
    20'b0000000000000000001?: lzc = 5'd18; 20'b00000000000000000001: lzc = 5'd19;
    default:                  lzc = 5'd20;
  endcase

  wire signed [5:0] rescale_lzc = 6'sd10 - $signed({1'b0, lzc});

  wire [19:0] scale_data =
    (10 >= lzc) ? unsigned_data >> (10 - lzc) :
                  unsigned_data << (lzc - 10);

  // ROM lookup — separate module to prevent opt from folding constants away
  wire [10:0] lut_out;
  recip_lut u_lut (.idx(scale_data[9:3]), .out(lut_out));

  // Rescale (unchanged)
  wire [4:0] rescale_lzc_abs = rescale_lzc[5] ? (~rescale_lzc[4:0] + 5'd1) : rescale_lzc[4:0];
  wire [39:0] rescale_data =
    rescale_lzc[5] ? ({29'b0, lut_out} << rescale_lzc_abs) :
                     ({29'b0, lut_out} >> rescale_lzc_abs);

  assign o_sat = |rescale_data[39:20];
  wire [19:0] sat_data = o_sat ? NSAT : rescale_data[19:0];
  assign o_data = (sign && !i_abs) ? (~sat_data + 20'd1) : sat_data;

endmodule
