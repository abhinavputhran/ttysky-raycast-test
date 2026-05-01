`default_nettype none

// TinyTapeout wrapper — portrait raycaster with on-chip movement
//
// Pin mapping:
//   uo_out[0]   = hsync_n
//   uo_out[1]   = vsync_n
//   uo_out[3:2] = red[1:0]
//   uo_out[5:4] = green[1:0]
//   uo_out[7:6] = blue[1:0]
//
//   ui_in[0] = btn_fwd    (W — move forward)
//   ui_in[1] = btn_back   (S — move backward)
//   ui_in[2] = btn_left   (A — turn left)
//   ui_in[3] = btn_right  (D — turn right)
//   ui_in[4] = btn_demo   (auto-rotate)
//   ui_in[7:5] = spare

module tt_um_abhi_raycast (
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
  wire [5:0] rgb;

  assign uo_out[0]   = hsync_n;
  assign uo_out[1]   = vsync_n;
  assign uo_out[3:2] = rgb[5:4];
  assign uo_out[5:4] = rgb[3:2];
  assign uo_out[7:6] = rgb[1:0];

  top_bare u_top (
    .clk      (clk),
    .reset    (reset),
    .btn_fwd  (ui_in[0]),
    .btn_back (ui_in[1]),
    .btn_left (ui_in[2]),
    .btn_right(ui_in[3]),
    .btn_demo (ui_in[4]),
    .hsync_n  (hsync_n),
    .vsync_n  (vsync_n),
    .rgb      (rgb),
    .hpos     (),
    .vpos     ()
  );

endmodule
