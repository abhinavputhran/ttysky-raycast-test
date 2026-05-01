`default_nettype none
// pov_ctrl.sv — On-chip POV controller using 64-entry direction LUT
// Q6.10 fixed point (1.0 = 1024)
//
// 64 precomputed directions (5.625° per step).
// Turning increments/decrements a 6-bit angle index — no trig.
// Movement adds dir * 0.05 using shift+add — no multiplier.
//
// Buttons sampled at vsync rising edge (once per frame at 60Hz).

module pov_ctrl (
  input  logic clk,
  input  logic reset,
  input  logic vsync,

  input  logic btn_fwd,
  input  logic btn_back,
  input  logic btn_left,
  input  logic btn_right,
  input  logic btn_demo,

  output logic signed [15:0] pos_x, pos_y,
  output logic signed [15:0] dir_x,  dir_y,
  output logic signed [15:0] plane_x, plane_y
);

  localparam [5:0]  INIT_IDX = 6'd32;       // index 32 = 180° = facing west
  localparam signed [15:0] INIT_PX = 16'sd8704;  // 8.5 * 1024
  localparam signed [15:0] INIT_PY = 16'sd8704;

  // LUT: [angle_idx][component] — dx, dy, px, py
  logic signed [15:0] dir_lut [0:63] [0:3];

  initial begin
    dir_lut[ 0] = {16'sd1024, 16'sd0, 16'sd0, 16'sd676};
    dir_lut[ 1] = {16'sd1019, 16'sd100, -16'sd66, 16'sd673};
    dir_lut[ 2] = {16'sd1004, 16'sd200, -16'sd132, 16'sd663};
    dir_lut[ 3] = {16'sd980, 16'sd297, -16'sd196, 16'sd647};
    dir_lut[ 4] = {16'sd946, 16'sd392, -16'sd259, 16'sd624};
    dir_lut[ 5] = {16'sd903, 16'sd483, -16'sd319, 16'sd596};
    dir_lut[ 6] = {16'sd851, 16'sd569, -16'sd375, 16'sd562};
    dir_lut[ 7] = {16'sd792, 16'sd650, -16'sd429, 16'sd522};
    dir_lut[ 8] = {16'sd724, 16'sd724, -16'sd478, 16'sd478};
    dir_lut[ 9] = {16'sd650, 16'sd792, -16'sd522, 16'sd429};
    dir_lut[10] = {16'sd569, 16'sd851, -16'sd562, 16'sd375};
    dir_lut[11] = {16'sd483, 16'sd903, -16'sd596, 16'sd319};
    dir_lut[12] = {16'sd392, 16'sd946, -16'sd624, 16'sd259};
    dir_lut[13] = {16'sd297, 16'sd980, -16'sd647, 16'sd196};
    dir_lut[14] = {16'sd200, 16'sd1004, -16'sd663, 16'sd132};
    dir_lut[15] = {16'sd100, 16'sd1019, -16'sd673, 16'sd66};
    dir_lut[16] = {16'sd0, 16'sd1024, -16'sd676, 16'sd0};
    dir_lut[17] = {-16'sd100, 16'sd1019, -16'sd673, -16'sd66};
    dir_lut[18] = {-16'sd200, 16'sd1004, -16'sd663, -16'sd132};
    dir_lut[19] = {-16'sd297, 16'sd980, -16'sd647, -16'sd196};
    dir_lut[20] = {-16'sd392, 16'sd946, -16'sd624, -16'sd259};
    dir_lut[21] = {-16'sd483, 16'sd903, -16'sd596, -16'sd319};
    dir_lut[22] = {-16'sd569, 16'sd851, -16'sd562, -16'sd375};
    dir_lut[23] = {-16'sd650, 16'sd792, -16'sd522, -16'sd429};
    dir_lut[24] = {-16'sd724, 16'sd724, -16'sd478, -16'sd478};
    dir_lut[25] = {-16'sd792, 16'sd650, -16'sd429, -16'sd522};
    dir_lut[26] = {-16'sd851, 16'sd569, -16'sd375, -16'sd562};
    dir_lut[27] = {-16'sd903, 16'sd483, -16'sd319, -16'sd596};
    dir_lut[28] = {-16'sd946, 16'sd392, -16'sd259, -16'sd624};
    dir_lut[29] = {-16'sd980, 16'sd297, -16'sd196, -16'sd647};
    dir_lut[30] = {-16'sd1004, 16'sd200, -16'sd132, -16'sd663};
    dir_lut[31] = {-16'sd1019, 16'sd100, -16'sd66, -16'sd673};
    dir_lut[32] = {-16'sd1024, 16'sd0, 16'sd0, -16'sd676};
    dir_lut[33] = {-16'sd1019, -16'sd100, 16'sd66, -16'sd673};
    dir_lut[34] = {-16'sd1004, -16'sd200, 16'sd132, -16'sd663};
    dir_lut[35] = {-16'sd980, -16'sd297, 16'sd196, -16'sd647};
    dir_lut[36] = {-16'sd946, -16'sd392, 16'sd259, -16'sd624};
    dir_lut[37] = {-16'sd903, -16'sd483, 16'sd319, -16'sd596};
    dir_lut[38] = {-16'sd851, -16'sd569, 16'sd375, -16'sd562};
    dir_lut[39] = {-16'sd792, -16'sd650, 16'sd429, -16'sd522};
    dir_lut[40] = {-16'sd724, -16'sd724, 16'sd478, -16'sd478};
    dir_lut[41] = {-16'sd650, -16'sd792, 16'sd522, -16'sd429};
    dir_lut[42] = {-16'sd569, -16'sd851, 16'sd562, -16'sd375};
    dir_lut[43] = {-16'sd483, -16'sd903, 16'sd596, -16'sd319};
    dir_lut[44] = {-16'sd392, -16'sd946, 16'sd624, -16'sd259};
    dir_lut[45] = {-16'sd297, -16'sd980, 16'sd647, -16'sd196};
    dir_lut[46] = {-16'sd200, -16'sd1004, 16'sd663, -16'sd132};
    dir_lut[47] = {-16'sd100, -16'sd1019, 16'sd673, -16'sd66};
    dir_lut[48] = {16'sd0, -16'sd1024, 16'sd676, 16'sd0};
    dir_lut[49] = {16'sd100, -16'sd1019, 16'sd673, 16'sd66};
    dir_lut[50] = {16'sd200, -16'sd1004, 16'sd663, 16'sd132};
    dir_lut[51] = {16'sd297, -16'sd980, 16'sd647, 16'sd196};
    dir_lut[52] = {16'sd392, -16'sd946, 16'sd624, 16'sd259};
    dir_lut[53] = {16'sd483, -16'sd903, 16'sd596, 16'sd319};
    dir_lut[54] = {16'sd569, -16'sd851, 16'sd562, 16'sd375};
    dir_lut[55] = {16'sd650, -16'sd792, 16'sd522, 16'sd429};
    dir_lut[56] = {16'sd724, -16'sd724, 16'sd478, 16'sd478};
    dir_lut[57] = {16'sd792, -16'sd650, 16'sd429, 16'sd522};
    dir_lut[58] = {16'sd851, -16'sd569, 16'sd375, 16'sd562};
    dir_lut[59] = {16'sd903, -16'sd483, 16'sd319, 16'sd596};
    dir_lut[60] = {16'sd946, -16'sd392, 16'sd259, 16'sd624};
    dir_lut[61] = {16'sd980, -16'sd297, 16'sd196, 16'sd647};
    dir_lut[62] = {16'sd1004, -16'sd200, 16'sd132, 16'sd663};
    dir_lut[63] = {16'sd1019, -16'sd100, 16'sd66, 16'sd673};
  end

  logic [5:0]  angle_idx;
  logic        vsync_prev;
  wire         vsync_rise = vsync && !vsync_prev;

  // Current direction from LUT (combinational)
  wire signed [15:0] cur_dx = dir_lut[angle_idx][0];
  wire signed [15:0] cur_dy = dir_lut[angle_idx][1];

  // Movement delta: dir * 51 / 1024 using shift+add
  // 51 = 32+16+2+1 = (x<<<5)+(x<<<4)+(x<<<1)+x
  wire signed [25:0] dx26 = {{10{cur_dx[15]}}, cur_dx};
  wire signed [25:0] dy26 = {{10{cur_dy[15]}}, cur_dy};
  wire signed [15:0] move_dx = 16'(signed'(((dx26<<<5)+(dx26<<<4)+(dx26<<<1)+dx26) >>> 10));
  wire signed [15:0] move_dy = 16'(signed'(((dy26<<<5)+(dy26<<<4)+(dy26<<<1)+dy26) >>> 10));

  always_ff @(posedge clk) begin
    if (reset) begin
      angle_idx  <= INIT_IDX;
      pos_x      <= INIT_PX;
      pos_y      <= INIT_PY;
      vsync_prev <= 0;
    end else begin
      vsync_prev <= vsync;
      if (vsync_rise) begin
        if (btn_demo || (btn_right && !btn_left))
          angle_idx <= angle_idx + 6'd1;  // CW
        else if (btn_left && !btn_right)
          angle_idx <= angle_idx - 6'd1;  // CCW

        if (!btn_demo) begin
          if (btn_fwd)  begin pos_x <= pos_x + move_dx; pos_y <= pos_y + move_dy; end
          if (btn_back) begin pos_x <= pos_x - move_dx; pos_y <= pos_y - move_dy; end
        end
      end
    end
  end

  assign dir_x   = dir_lut[angle_idx][0];
  assign dir_y   = dir_lut[angle_idx][1];
  assign plane_x = dir_lut[angle_idx][2];
  assign plane_y = dir_lut[angle_idx][3];

endmodule
