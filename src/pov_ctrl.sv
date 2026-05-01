`default_nettype none
// On-chip POV controller using 64-entry direction LUT
// Q6.10 fixed point (1.0 = 1024)
//
// 64 precomputed directions (5.625 degrees per step).
// Turning increments/decrements a 6-bit angle index.
// Movement: dir * 77 / 1024 using shift+add (no multiplier).
// Speed: change shift decomposition to adjust.
// 51 = slow, 77 = medium, 102 = fast

module pov_ctrl (input logic clk,
                 input logic reset,
                 input logic vsync,
                 input logic btn_fwd,
                 input logic btn_back,
                 input logic btn_left,
                 input logic btn_right,
                 input logic btn_demo,
                 output logic signed [15:0] pos_x, pos_y,
                 output logic signed [15:0] dir_x,  dir_y,
                 output logic signed [15:0] plane_x, plane_y,
                 output logic [5:0] angle_idx  // current direction index for debug
                 );

  localparam [5:0] INIT_IDX = 6'd32;
  localparam signed [15:0] INIT_PX = 16'sd8704;
  localparam signed [15:0] INIT_PY = 16'sd16896;

  logic signed [15:0] lut_dx [0:63];
  logic signed [15:0] lut_dy [0:63];
  logic signed [15:0] lut_vx [0:63];
  logic signed [15:0] lut_vy [0:63];

  integer i;
  initial begin
    lut_dx[0] = 16'sd1024; lut_dy[0] = 16'sd0; lut_vx[0] = 16'sd0; lut_vy[0] = 16'sd676;
    lut_dx[1] = 16'sd1019; lut_dy[1] = 16'sd100; lut_vx[1] = -16'sd66; lut_vy[1] = 16'sd673;
    lut_dx[2] = 16'sd1004; lut_dy[2] = 16'sd200; lut_vx[2] = -16'sd132; lut_vy[2] = 16'sd663;
    lut_dx[3] = 16'sd980; lut_dy[3] = 16'sd297; lut_vx[3] = -16'sd196; lut_vy[3] = 16'sd647;
    lut_dx[4] = 16'sd946; lut_dy[4] = 16'sd392; lut_vx[4] = -16'sd259; lut_vy[4] = 16'sd624;
    lut_dx[5] = 16'sd903; lut_dy[5] = 16'sd483; lut_vx[5] = -16'sd319; lut_vy[5] = 16'sd596;
    lut_dx[6] = 16'sd851; lut_dy[6] = 16'sd569; lut_vx[6] = -16'sd375; lut_vy[6] = 16'sd562;
    lut_dx[7] = 16'sd792; lut_dy[7] = 16'sd650; lut_vx[7] = -16'sd429; lut_vy[7] = 16'sd522;
    lut_dx[8] = 16'sd724; lut_dy[8] = 16'sd724; lut_vx[8] = -16'sd478; lut_vy[8] = 16'sd478;
    lut_dx[9] = 16'sd650; lut_dy[9] = 16'sd792; lut_vx[9] = -16'sd522; lut_vy[9] = 16'sd429;
    lut_dx[10] = 16'sd569; lut_dy[10] = 16'sd851; lut_vx[10] = -16'sd562; lut_vy[10] = 16'sd375;
    lut_dx[11] = 16'sd483; lut_dy[11] = 16'sd903; lut_vx[11] = -16'sd596; lut_vy[11] = 16'sd319;
    lut_dx[12] = 16'sd392; lut_dy[12] = 16'sd946; lut_vx[12] = -16'sd624; lut_vy[12] = 16'sd259;
    lut_dx[13] = 16'sd297; lut_dy[13] = 16'sd980; lut_vx[13] = -16'sd647; lut_vy[13] = 16'sd196;
    lut_dx[14] = 16'sd200; lut_dy[14] = 16'sd1004; lut_vx[14] = -16'sd663; lut_vy[14] = 16'sd132;
    lut_dx[15] = 16'sd100; lut_dy[15] = 16'sd1019; lut_vx[15] = -16'sd673; lut_vy[15] = 16'sd66;
    lut_dx[16] = 16'sd0; lut_dy[16] = 16'sd1024; lut_vx[16] = -16'sd676; lut_vy[16] = 16'sd0;
    lut_dx[17] = -16'sd100; lut_dy[17] = 16'sd1019; lut_vx[17] = -16'sd673; lut_vy[17] = -16'sd66;
    lut_dx[18] = -16'sd200; lut_dy[18] = 16'sd1004; lut_vx[18] = -16'sd663; lut_vy[18] = -16'sd132;
    lut_dx[19] = -16'sd297; lut_dy[19] = 16'sd980; lut_vx[19] = -16'sd647; lut_vy[19] = -16'sd196;
    lut_dx[20] = -16'sd392; lut_dy[20] = 16'sd946; lut_vx[20] = -16'sd624; lut_vy[20] = -16'sd259;
    lut_dx[21] = -16'sd483; lut_dy[21] = 16'sd903; lut_vx[21] = -16'sd596; lut_vy[21] = -16'sd319;
    lut_dx[22] = -16'sd569; lut_dy[22] = 16'sd851; lut_vx[22] = -16'sd562; lut_vy[22] = -16'sd375;
    lut_dx[23] = -16'sd650; lut_dy[23] = 16'sd792; lut_vx[23] = -16'sd522; lut_vy[23] = -16'sd429;
    lut_dx[24] = -16'sd724; lut_dy[24] = 16'sd724; lut_vx[24] = -16'sd478; lut_vy[24] = -16'sd478;
    lut_dx[25] = -16'sd792; lut_dy[25] = 16'sd650; lut_vx[25] = -16'sd429; lut_vy[25] = -16'sd522;
    lut_dx[26] = -16'sd851; lut_dy[26] = 16'sd569; lut_vx[26] = -16'sd375; lut_vy[26] = -16'sd562;
    lut_dx[27] = -16'sd903; lut_dy[27] = 16'sd483; lut_vx[27] = -16'sd319; lut_vy[27] = -16'sd596;
    lut_dx[28] = -16'sd946; lut_dy[28] = 16'sd392; lut_vx[28] = -16'sd259; lut_vy[28] = -16'sd624;
    lut_dx[29] = -16'sd980; lut_dy[29] = 16'sd297; lut_vx[29] = -16'sd196; lut_vy[29] = -16'sd647;
    lut_dx[30] = -16'sd1004; lut_dy[30] = 16'sd200; lut_vx[30] = -16'sd132; lut_vy[30] = -16'sd663;
    lut_dx[31] = -16'sd1019; lut_dy[31] = 16'sd100; lut_vx[31] = -16'sd66; lut_vy[31] = -16'sd673;
    lut_dx[32] = -16'sd1024; lut_dy[32] = 16'sd0; lut_vx[32] = 16'sd0; lut_vy[32] = -16'sd676;
    lut_dx[33] = -16'sd1019; lut_dy[33] = -16'sd100; lut_vx[33] = 16'sd66; lut_vy[33] = -16'sd673;
    lut_dx[34] = -16'sd1004; lut_dy[34] = -16'sd200; lut_vx[34] = 16'sd132; lut_vy[34] = -16'sd663;
    lut_dx[35] = -16'sd980; lut_dy[35] = -16'sd297; lut_vx[35] = 16'sd196; lut_vy[35] = -16'sd647;
    lut_dx[36] = -16'sd946; lut_dy[36] = -16'sd392; lut_vx[36] = 16'sd259; lut_vy[36] = -16'sd624;
    lut_dx[37] = -16'sd903; lut_dy[37] = -16'sd483; lut_vx[37] = 16'sd319; lut_vy[37] = -16'sd596;
    lut_dx[38] = -16'sd851; lut_dy[38] = -16'sd569; lut_vx[38] = 16'sd375; lut_vy[38] = -16'sd562;
    lut_dx[39] = -16'sd792; lut_dy[39] = -16'sd650; lut_vx[39] = 16'sd429; lut_vy[39] = -16'sd522;
    lut_dx[40] = -16'sd724; lut_dy[40] = -16'sd724; lut_vx[40] = 16'sd478; lut_vy[40] = -16'sd478;
    lut_dx[41] = -16'sd650; lut_dy[41] = -16'sd792; lut_vx[41] = 16'sd522; lut_vy[41] = -16'sd429;
    lut_dx[42] = -16'sd569; lut_dy[42] = -16'sd851; lut_vx[42] = 16'sd562; lut_vy[42] = -16'sd375;
    lut_dx[43] = -16'sd483; lut_dy[43] = -16'sd903; lut_vx[43] = 16'sd596; lut_vy[43] = -16'sd319;
    lut_dx[44] = -16'sd392; lut_dy[44] = -16'sd946; lut_vx[44] = 16'sd624; lut_vy[44] = -16'sd259;
    lut_dx[45] = -16'sd297; lut_dy[45] = -16'sd980; lut_vx[45] = 16'sd647; lut_vy[45] = -16'sd196;
    lut_dx[46] = -16'sd200; lut_dy[46] = -16'sd1004; lut_vx[46] = 16'sd663; lut_vy[46] = -16'sd132;
    lut_dx[47] = -16'sd100; lut_dy[47] = -16'sd1019; lut_vx[47] = 16'sd673; lut_vy[47] = -16'sd66;
    lut_dx[48] = 16'sd0; lut_dy[48] = -16'sd1024; lut_vx[48] = 16'sd676; lut_vy[48] = 16'sd0;
    lut_dx[49] = 16'sd100; lut_dy[49] = -16'sd1019; lut_vx[49] = 16'sd673; lut_vy[49] = 16'sd66;
    lut_dx[50] = 16'sd200; lut_dy[50] = -16'sd1004; lut_vx[50] = 16'sd663; lut_vy[50] = 16'sd132;
    lut_dx[51] = 16'sd297; lut_dy[51] = -16'sd980; lut_vx[51] = 16'sd647; lut_vy[51] = 16'sd196;
    lut_dx[52] = 16'sd392; lut_dy[52] = -16'sd946; lut_vx[52] = 16'sd624; lut_vy[52] = 16'sd259;
    lut_dx[53] = 16'sd483; lut_dy[53] = -16'sd903; lut_vx[53] = 16'sd596; lut_vy[53] = 16'sd319;
    lut_dx[54] = 16'sd569; lut_dy[54] = -16'sd851; lut_vx[54] = 16'sd562; lut_vy[54] = 16'sd375;
    lut_dx[55] = 16'sd650; lut_dy[55] = -16'sd792; lut_vx[55] = 16'sd522; lut_vy[55] = 16'sd429;
    lut_dx[56] = 16'sd724; lut_dy[56] = -16'sd724; lut_vx[56] = 16'sd478; lut_vy[56] = 16'sd478;
    lut_dx[57] = 16'sd792; lut_dy[57] = -16'sd650; lut_vx[57] = 16'sd429; lut_vy[57] = 16'sd522;
    lut_dx[58] = 16'sd851; lut_dy[58] = -16'sd569; lut_vx[58] = 16'sd375; lut_vy[58] = 16'sd562;
    lut_dx[59] = 16'sd903; lut_dy[59] = -16'sd483; lut_vx[59] = 16'sd319; lut_vy[59] = 16'sd596;
    lut_dx[60] = 16'sd946; lut_dy[60] = -16'sd392; lut_vx[60] = 16'sd259; lut_vy[60] = 16'sd624;
    lut_dx[61] = 16'sd980; lut_dy[61] = -16'sd297; lut_vx[61] = 16'sd196; lut_vy[61] = 16'sd647;
    lut_dx[62] = 16'sd1004; lut_dy[62] = -16'sd200; lut_vx[62] = 16'sd132; lut_vy[62] = 16'sd663;
    lut_dx[63] = 16'sd1019; lut_dy[63] = -16'sd100; lut_vx[63] = 16'sd66; lut_vy[63] = 16'sd673;
  end

  // angle_idx is now an output port
  logic vsync_prev;
  wire vsync_rise = vsync && !vsync_prev;

  wire signed [15:0] cur_dx = lut_dx[angle_idx];
  wire signed [15:0] cur_dy = lut_dy[angle_idx];

  // Movement: dir * 77 / 1024
  // 77 = 64+8+4+1 = (x<<<6)+(x<<<3)+(x<<<2)+x
  wire signed [25:0] dx26 = {{10{cur_dx[15]}}, cur_dx};
  wire signed [25:0] dy26 = {{10{cur_dy[15]}}, cur_dy};
  wire signed [15:0] move_dx = 16'(signed'(((dx26<<<6)+(dx26<<<3)+(dx26<<<2)+dx26) >>> 10));
  wire signed [15:0] move_dy = 16'(signed'(((dy26<<<6)+(dy26<<<3)+(dy26<<<2)+dy26) >>> 10));

  always_ff @(posedge clk) begin
    if (reset) begin
      angle_idx <= INIT_IDX;
      pos_x <= INIT_PX;
      pos_y <= INIT_PY;
      vsync_prev <= 0;
    end else begin
      vsync_prev <= vsync;
      if (vsync_rise) begin
        if (btn_right && !btn_left)
          angle_idx <= angle_idx - 6'd1;
        else if (btn_left && !btn_right)
          angle_idx <= angle_idx + 6'd1;
        if (!btn_demo) begin
          if (btn_fwd)  begin pos_x <= pos_x + move_dx; pos_y <= pos_y + move_dy; end
          if (btn_back) begin pos_x <= pos_x - move_dx; pos_y <= pos_y - move_dy; end
        end else begin
          pos_x <= pos_x + move_dx;
          pos_y <= pos_y;
        end
      end
    end
  end

  assign dir_x = lut_dx[angle_idx];
  assign dir_y = lut_dy[angle_idx];
  assign plane_x = lut_vx[angle_idx];
  assign plane_y = lut_vy[angle_idx];

endmodule
