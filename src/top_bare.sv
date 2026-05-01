`default_nettype none

module top_bare (input logic clk,
                 input logic reset,
                 input logic btn_fwd,
                 input logic btn_back,
                 input logic btn_left,
                 input logic btn_right,
                 input logic btn_demo,

                 input logic [1:0] wall_color_sel,   // 2-bit: 0=blue, 1=red, 2=green, 3=xor

                 output logic hsync_n,
                 output logic vsync_n,
                 output logic [5:0] rgb,
                 output logic [9:0] hpos,
                 output logic [9:0] vpos,

                 output logic [5:0] dbg_angle, // (for uio pins)
                 output logic [3:0] dbg_pos);

  logic hsync, vsync, visible, hmax, vmax;
  assign hsync_n = ~hsync;
  assign vsync_n = ~vsync;

  vga u_vga (.clk(clk), .reset(reset),
             .hpos(hpos), .vpos(vpos),
             .hsync(hsync), .vsync(vsync),
             .visible(visible), .hmax(hmax), .vmax(vmax));

  logic signed [15:0] playerX, playerY;
  logic signed [15:0] facingX, facingY;
  logic signed [15:0] vplaneX, vplaneY;
  logic [5:0] angle_idx;

  pov_ctrl u_pov (.clk(clk), .reset(reset),
                  .vsync(vsync),
                  .btn_fwd  (btn_fwd),
                  .btn_back (btn_back),
                  .btn_left (btn_left),
                  .btn_right(btn_right),
                  .btn_demo (btn_demo),
                  .pos_x(playerX), .pos_y(playerY),
                  .dir_x(facingX), .dir_y(facingY),
                  .plane_x(vplaneX), .plane_y(vplaneY),
                  .angle_idx(angle_idx));

  assign dbg_angle = angle_idx;
  assign dbg_pos = {playerX[13:12], playerY[13:12]};

  logic [4:0] map_col, map_row;
  logic map_wall;
  map u_map (.cell_x(map_col), .cell_y(map_row), .is_wall(map_wall));

  logic [9:0] wall_height;
  logic wall_side, wall_hit;

  wall_tracer #(.HALF_SIZE(320)) u_wall_tracer (
                  .clk(clk), .reset(reset),
                  .vsync(vsync), .hmax(hmax),
                  .pos_x(playerX), .pos_y(playerY),
                  .dir_x(facingX), .dir_y(facingY),
                  .plane_x(vplaneX), .plane_y(vplaneY),
                  .map_col(map_col), .map_row(map_row), .map_wall(map_wall),
                  .o_wall_height(wall_height),
                  .o_wall_side(wall_side),
                  .o_wall_hit(wall_hit));

  // XOR uses screen-space hpos/vpos for a shifting pattern
  wire [5:0] xor_val = vpos[5:0] ^ hpos[5:0];
  wire [5:0] xor_color = {xor_val[5:4], xor_val[3:2], xor_val[1:0]};

  logic [5:0] wall_light, wall_dark;
  always_comb begin
    case (wall_color_sel)
      2'd0: begin wall_light = 6'b00_00_11; wall_dark = 6'b00_00_10; end // Blue
      2'd1: begin wall_light = 6'b11_00_00; wall_dark = 6'b10_00_00; end // Red
      2'd2: begin wall_light = 6'b00_11_00; wall_dark = 6'b00_10_00; end // Green
      2'd3: begin wall_light = xor_color; wall_dark = xor_color; end // XOR
    endcase
  end

  logic [1:0] r, g, b;
  assign rgb = {r, g, b};

  row_renderer #(.SCREEN_W(640), .HALF_W(320)) u_row_renderer (
                  .hpos(hpos), .visible(visible),
                  .wall_height(wall_height),
                  .wall_side(wall_side),
                  .wall_hit(wall_hit),
                  .ceil_color(6'b10_10_10),
                  .floor_color(6'b01_01_01),
                  .wall_light(wall_light),
                  .wall_dark(wall_dark),
                  .red(r), .green(g), .blue(b));

endmodule
