`default_nettype none

// TinyTapeout wrapper — portrait raycaster with SPI POV control
//
// Pin mapping:
//   uo_out[0]   = hsync_n
//   uo_out[1]   = vsync_n
//   uo_out[3:2] = red[1:0]
//   uo_out[5:4] = green[1:0]
//   uo_out[7:6] = blue[1:0]
//
//   ui_in[0] = inc_px   (demo: auto-increment X each frame)
//   ui_in[1] = inc_py   (demo: auto-increment Y each frame)
//   ui_in[7:2] = reserved for future features
//
//   uio[0] = spi_cs_n  (active low chip select)
//   uio[1] = spi_clk   (SPI clock, idle low)
//   uio[2] = spi_mosi  (data in, MSB first)
//   uio[7:3] = unused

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
  assign uio_oe  = 8'b0;  // all bidir as inputs

  wire reset = !rst_n;

  wire hsync_n, vsync_n;
  wire [5:0] rgb;

  assign uo_out[0]   = hsync_n;
  assign uo_out[1]   = vsync_n;
  assign uo_out[3:2] = rgb[5:4];  // red
  assign uo_out[5:4] = rgb[3:2];  // green
  assign uo_out[7:6] = rgb[1:0];  // blue

  top_bare u_top (
    .clk      (clk),
    .reset    (reset),
    .spi_cs_n (uio_in[0]),
    .spi_clk  (uio_in[1]),
    .spi_mosi (uio_in[2]),
    .inc_px   (ui_in[0]),
    .inc_py   (ui_in[1]),
    .hsync_n  (hsync_n),
    .vsync_n  (vsync_n),
    .rgb      (rgb),
    .hpos     (),
    .vpos     ()
  );

endmodule
