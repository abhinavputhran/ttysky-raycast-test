`default_nettype none

module top_bare (
  input  logic        clk,
  input  logic        reset,
  input  logic        load_pov,
  input  logic signed [15:0] i_playerX, i_playerY,
  input  logic signed [15:0] i_facingX, i_facingY,
  input  logic signed [15:0] i_vplaneX, i_vplaneY,
  output logic        hsync_n,
  output logic        vsync_n,
  output logic [5:0]  rgb,
  output logic [9:0]  hpos,
  output logic [9:0]  vpos
);

  logic hsync, vsync, visible, hmax, vmax;
  assign hsync_n = ~hsync;
  assign vsync_n = ~vsync;

  vga u_vga (
    .clk(clk), .reset(reset),
    .hpos(hpos), .vpos(vpos),
    .hsync(hsync), .vsync(vsync),
    .visible(visible), .hmax(hmax), .vmax(vmax)
  );

  // POV registers: Q6.10 signed 16-bit
  logic signed [15:0] playerX, playerY;
  logic signed [15:0] facingX, facingY;
  logic signed [15:0] vplaneX, vplaneY;

  always_ff @(posedge clk) begin
    if (reset) begin
      // 8.5 * 1024 = 8704, facing west (-X), vplane in Y
      playerX <= 16'sd8704;  playerY <= 16'sd8704;
      facingX <= -16'sd1024; facingY <= 16'sd0;
      vplaneX <= 16'sd0;     vplaneY <= 16'sd675;
    end else if (load_pov) begin
      playerX <= i_playerX; playerY <= i_playerY;
      facingX <= i_facingX; facingY <= i_facingY;
      vplaneX <= i_vplaneX; vplaneY <= i_vplaneY;
    end
  end

  logic [3:0] map_col, map_row;
  logic       map_wall;
  map u_map (.cell_x(map_col), .cell_y(map_row), .is_wall(map_wall));

  logic [9:0] wall_height;
  logic       wall_side, wall_hit;

  wall_tracer #(.HALF_SIZE(320)) u_wall_tracer (
    .clk(clk), .reset(reset),
    .vsync(vsync), .hmax(hmax),
    .pos_x(playerX), .pos_y(playerY),
    .dir_x(facingX), .dir_y(facingY),
    .plane_x(vplaneX), .plane_y(vplaneY),
    .map_col(map_col), .map_row(map_row), .map_wall(map_wall),
    .o_wall_height(wall_height),
    .o_wall_side(wall_side),
    .o_wall_hit(wall_hit)
  );

  logic [1:0] r, g, b;
  assign rgb = {r, g, b};

  row_renderer #(.SCREEN_W(640), .HALF_W(320)) u_row_renderer (
    .hpos(hpos), .visible(visible),
    .wall_height(wall_height),
    .wall_side(wall_side),
    .wall_hit(wall_hit),
    .ceil_color(6'b10_10_10),
    .floor_color(6'b01_01_01),
    .wall_light(6'b00_00_11),
    .wall_dark(6'b00_00_10),
    .red(r), .green(g), .blue(b)
  );

endmodule
