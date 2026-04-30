`default_nettype none
// top_bare.sv
// POV driven externally (from sim_main.cpp), loaded at visible_frame_end.
// Matches raybox-zero architecture: no rotation math in hardware.

module top_bare (
  input  logic        clk,
  input  logic        reset,
  // POV inputs — driven each frame by sim_main.cpp (like raybox-zero's SPI/MCU)
  input  logic        load_pov,       // Pulse high at visible_frame_end to latch new POV
  input  logic signed [19:0] i_playerX, i_playerY,
  input  logic signed [19:0] i_facingX, i_facingY,
  input  logic signed [19:0] i_vplaneX, i_vplaneY,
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

  // POV registers — latched from inputs at load_pov
  logic signed [19:0] playerX, playerY;
  logic signed [19:0] facingX, facingY;
  logic signed [19:0] vplaneX, vplaneY;

  always_ff @(posedge clk) begin
    if (reset) begin
      playerX <= 20'sd8704; playerY <= 20'sd8704;  // 8.5
      facingX <= -20'sd1024; facingY <= 20'sd0;    // facing -X
      vplaneX <= 20'sd0;    vplaneY <= 20'sd675;   // ~0.66
    end else if (load_pov) begin
      playerX <= i_playerX; playerY <= i_playerY;
      facingX <= i_facingX; facingY <= i_facingY;
      vplaneX <= i_vplaneX; vplaneY <= i_vplaneY;
    end
  end

  // Map
  logic [3:0] map_col, map_row;
  logic       map_wall;
  map u_map (.cell_x(map_col), .cell_y(map_row), .is_wall(map_wall));

  // Wall tracer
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

  // Renderer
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
