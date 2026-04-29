`default_nettype none
// row_renderer.sv
// Q10.10 port of algofoogle/raybox-zero row_render.v
// Portrait mode: each scanline = one scene column.
//
// From raybox-zero rbzero.v:
//   bg = hpos < HALF_SIZE ? color_floor : color_sky
// From row_render.v hit condition:
//   hit = size > HALF_SIZE || (HALF_SIZE-size <= hpos && hpos <= HALF_SIZE+size)

module row_renderer #(
  parameter int SCREEN_W = 640,
  parameter int HALF_W   = 320
) (
  input  logic [9:0] hpos,
  input  logic       visible,

  input  logic [9:0] wall_height,  // o_size from wall_tracer (half-height in pixels)
  input  logic       wall_side,    // 0=X-face(light), 1=Y-face(dark)
  input  logic       wall_hit,

  input  logic [5:0] ceil_color,   // RGB222: sky/ceiling (high hpos side)
  input  logic [5:0] floor_color,  // RGB222: floor (low hpos side)
  input  logic [5:0] wall_light,   // wall color, light side
  input  logic [5:0] wall_dark,    // wall color, dark side

  output logic [1:0] red,
  output logic [1:0] green,
  output logic [1:0] blue
);

  // Hit condition — exact from raybox-zero row_render.v:
  //   hit = (size > HALF_SIZE) || (HALF_SIZE-size <= hpos && hpos <= HALF_SIZE+size)
  wire in_wall = wall_hit && (
    (wall_height > 10'(HALF_W)) ||
    (({1'b0, hpos} >= (11'(HALF_W) - {1'b0, wall_height})) &&
     ({1'b0, hpos} <= (11'(HALF_W) + {1'b0, wall_height})))
  );

  // Background — from raybox-zero rbzero.v:
  //   bg = hpos < HALF_SIZE ? color_floor : color_sky
  // floor on left (low hpos), ceiling/sky on right (high hpos)
  wire [5:0] bg = (hpos < 10'(HALF_W)) ? ceil_color : floor_color ;

  logic [5:0] pixel;
  always_comb begin
    if (!visible)
      pixel = 6'd0;
    else if (in_wall)
      pixel = wall_side ? wall_dark : wall_light;
    else
      pixel = bg;
  end

  assign red   = pixel[5:4];
  assign green = pixel[3:2];
  assign blue  = pixel[1:0];

endmodule
