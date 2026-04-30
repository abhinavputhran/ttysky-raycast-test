`default_nettype none

module top_bare (
  input  logic clk,
  input  logic reset,

  // SPI POV interface (from RP2040)
  input  logic spi_cs_n,
  input  logic spi_clk,
  input  logic spi_mosi,

  // Demo mode — nudge position each frame without SPI
  input  logic inc_px,
  input  logic inc_py,

  // VGA outputs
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

  // POV registers via SPI — double buffered, updates at vblank
  logic signed [15:0] playerX, playerY;
  logic signed [15:0] facingX, facingY;
  logic signed [15:0] vplaneX, vplaneY;

  ray_pov u_pov (
    .clk      (clk),
    .reset    (reset),
    .spi_cs_n (spi_cs_n),
    .spi_clk  (spi_clk),
    .spi_mosi (spi_mosi),
    .inc_px   (inc_px),
    .inc_py   (inc_py),
    .vblank   (vsync),
    .pos_x    (playerX), .pos_y(playerY),
    .dir_x    (facingX), .dir_y(facingY),
    .plane_x  (vplaneX), .plane_y(vplaneY)
  );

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
