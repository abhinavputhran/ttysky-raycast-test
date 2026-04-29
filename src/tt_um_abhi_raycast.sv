/*
 * Copyright (c) 2024 Your Name
 * SPDX-License-Identifier: Apache-2.0
 */

 `default_nettype none

// First submission: no SPI, fixed POV from reset defaults
// (player at map center 8.5,8.5 facing west)
//
// Pin mapping:
//   uo_out[0]   = hsync_n
//   uo_out[1]   = vsync_n
//   uo_out[3:2] = red[1:0]    (RGB222)
//   uo_out[5:4] = green[1:0]
//   uo_out[7:6] = blue[1:0]
//
//   ui_in       = unused (reserved for SPI in v2)
//   uio         = unused

module tt_um_raycast (
  input  wire [7:0] ui_in,
  output wire [7:0] uo_out,
  input  wire [7:0] uio_in,
  output wire [7:0] uio_out,
  output wire [7:0] uio_oe,
  input  wire       ena,
  input  wire       clk,
  input  wire       rst_n
);

  assign uio_out = 8'b0;
  assign uio_oe  = 8'b0;

  wire reset = !rst_n;

  wire hsync_n, vsync_n;
  wire [5:0] rgb;  // {red[1:0], green[1:0], blue[1:0]}

  assign uo_out[0]   = hsync_n;
  assign uo_out[1]   = vsync_n;
  assign uo_out[3:2] = rgb[5:4];  // red
  assign uo_out[5:4] = rgb[3:2];  // green
  assign uo_out[7:6] = rgb[1:0];  // blue

  top_bare u_top (
    .clk       (clk),
    .reset     (reset),
    .load_pov  (1'b0),
    .i_playerX (16'sd0),
    .i_playerY (16'sd0),
    .i_facingX (16'sd0),
    .i_facingY (16'sd0),
    .i_vplaneX (16'sd0),
    .i_vplaneY (16'sd0),
    .hsync_n   (hsync_n),
    .vsync_n   (vsync_n),
    .rgb       (rgb),
    .hpos      (),
    .vpos      ()
  );

endmodule

// `default_nettype none
// 
// module tt_um_example (
//     input  wire [7:0] ui_in,    // Dedicated inputs
//     output wire [7:0] uo_out,   // Dedicated outputs
//     input  wire [7:0] uio_in,   // IOs: Input path
//     output wire [7:0] uio_out,  // IOs: Output path
//     output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
//     input  wire       ena,      // always 1 when the design is powered, so you can ignore it
//     input  wire       clk,      // clock
//     input  wire       rst_n     // reset_n - low to reset
// );
// 
//   // All output pins must be assigned. If not used, assign to 0.
//   assign uio_out[7:1] = 7'b0;
//   assign uio_oe[0] = 1'b1; // error is output
//   assign uio_oe[7:1] = 7'b0;
// 
//   RangeFinder #(.WIDTH(8)) inst (.data_in(ui_in),
//                                  .clock(clk),
//                                  .reset(~rst_n),
//                                  .go(uio_in[0]),
//                                  .finish(uio_in[1]),
//                                  .range(uo_out),
//                                  .error(uio_out[0]));
// 
//   // List all unused inputs to prevent warnings
//   wire _unused = &{ena, clk, rst_n, 1'b0};
// endmodule
