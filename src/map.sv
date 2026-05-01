`default_nettype none
// map.sv — 32x32 random map, hardcoded as row constants
// is_wall = bit (31-cell_x) of row[cell_y]

module map (
  input  logic [4:0] cell_x,
  input  logic [4:0] cell_y,
  output logic       is_wall
);

  logic [31:0] rows [0:31];

  initial begin
    rows[ 0] = 32'hFFFFFFFF;
    rows[ 1] = 32'hA8B64899;
    rows[ 2] = 32'h800DC215;
    rows[ 3] = 32'h81900827;
    rows[ 4] = 32'hC4104082;
    rows[ 5] = 32'h85094825;
    rows[ 6] = 32'h8674D831;
    rows[ 7] = 32'h88C420A9;
    rows[ 8] = 32'h80411669;
    rows[ 9] = 32'h85046083;
    rows[10] = 32'h8708240D;
    rows[11] = 32'h840E1041;
    rows[12] = 32'h890A00A5;
    rows[13] = 32'h80408011;
    rows[14] = 32'h840800F3;
    rows[15] = 32'h92940001;
    rows[16] = 32'h84100881;
    rows[17] = 32'hA0180A55;
    rows[18] = 32'hC0C01C93;
    rows[19] = 32'h98244011;
    rows[20] = 32'h80028B05;
    rows[21] = 32'hC0600299;
    rows[22] = 32'h8F820617;
    rows[23] = 32'h88801BC5;
    rows[24] = 32'h80030831;
    rows[25] = 32'hC0422001;
    rows[26] = 32'h80421323;
    rows[27] = 32'h80800021;
    rows[28] = 32'h92804009;
    rows[29] = 32'h800C1045;
    rows[30] = 32'h99444049;
    rows[31] = 32'hF7FFFFFF;
  end

  assign is_wall = rows[cell_y][31 - cell_x];

endmodule
