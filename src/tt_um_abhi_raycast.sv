`default_nettype none

// TinyTapeout wrapper — portrait raycaster with on-chip movement
//
// ui_in[0] = btn_fwd      W — move forward
// ui_in[1] = btn_back     S — move backward
// ui_in[2] = btn_left     A — turn left
// ui_in[3] = btn_right    D — turn right
// ui_in[4] = btn_demo     auto-rotate
// ui_in[6:5] = wall_color_sel  00=blue 01=red 10=green 11=white
// ui_in[7]   = spare
//
// uo_out[0]   = hsync_n
// uo_out[1]   = vsync_n
// uo_out[3:2] = red[1:0]
// uo_out[5:4] = green[1:0]
// uo_out[7:6] = blue[1:0]
//
// uio[5:0] = angle_idx (debug: current facing direction 0-63)
// uio[6]   = pos_x map cell bit (debug)
// uio[7]   = pos_y map cell bit (debug)
// uio_oe   = 8'hFF (all outputs)

module tt_um_abhinavputhran_raycast (
  input  wire [7:0] ui_in,
  output wire [7:0] uo_out,
  input  wire [7:0] uio_in,
  output wire [7:0] uio_out,
  output wire [7:0] uio_oe,
  input  wire       ena,
  input  wire       clk,
  input  wire       rst_n
);

  // All bidir pins as outputs for debug
  assign uio_oe = 8'hFF;

  wire reset = !rst_n;
  wire hsync_n, vsync_n;
  wire [5:0] rgb;
  wire [5:0] dbg_angle;
  wire [3:0] dbg_pos;

  assign uo_out[0]   = hsync_n;
  assign uo_out[1]   = vsync_n;
  assign uo_out[3:2] = rgb[5:4];  // red
  assign uo_out[5:4] = rgb[3:2];  // green
  assign uo_out[7:6] = rgb[1:0];  // blue

  // Debug on uio
  assign uio_out[5:0] = dbg_angle;   // angle index 0-63
  assign uio_out[6]   = dbg_pos[1];  // pos_x map cell bit
  assign uio_out[7]   = dbg_pos[3];  // pos_y map cell bit

  top_bare u_top (
    .clk           (clk),
    .reset         (reset),
    .btn_fwd       (ui_in[0]),
    .btn_back      (ui_in[1]),
    .btn_left      (ui_in[2]),
    .btn_right     (ui_in[3]),
    .btn_demo      (ui_in[4]),
    .wall_color_sel(ui_in[6:5]),
    .hsync_n       (hsync_n),
    .vsync_n       (vsync_n),
    .rgb           (rgb),
    .dbg_angle     (dbg_angle),
    .dbg_pos       (dbg_pos)
  );

endmodule
