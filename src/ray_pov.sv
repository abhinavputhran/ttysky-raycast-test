`default_nettype none

// ray_pov.sv — SPI interface for player POV registers
// Q6.10 fixed point (16-bit, 1.0 = 1024)
//
// 96-bit SPI packet (6 x 16-bit, MSB first):
//   [95:80] pos_x  [79:64] pos_y
//   [63:48] dir_x  [47:32] dir_y
//   [31:16] plane_x [15:0] plane_y
//
// Double-buffered: RP2040 can write anytime, loads at vblank.
// inc_px/inc_py: demo mode, ignores SPI.
// Reset: player at (8.5,8.5) facing west — renders immediately.

module ray_pov (
  input  logic clk, reset,
  input  logic spi_cs_n, spi_clk, spi_mosi,
  input  logic inc_px, inc_py,
  input  logic vblank,
  output logic signed [15:0] pos_x, pos_y,
  output logic signed [15:0] dir_x, dir_y,
  output logic signed [15:0] plane_x, plane_y
);

  localparam signed [15:0] INIT_PX =  16'sd8704;
  localparam signed [15:0] INIT_PY =  16'sd8704;
  localparam signed [15:0] INIT_DX = -16'sd1024;
  localparam signed [15:0] INIT_DY =  16'sd0;
  localparam signed [15:0] INIT_VX =  16'sd0;
  localparam signed [15:0] INIT_VY =  16'sd675;
  localparam signed [15:0] NUDGE   =  16'sd20;

  logic [95:0] shift_reg;
  logic spi_clk_prev, spi_cs_prev, vblank_prev;
  logic [6:0] bit_count;
  logic staging_valid;

  logic signed [15:0] stg_px, stg_py, stg_dx, stg_dy, stg_vx, stg_vy;
  logic signed [15:0] live_px, live_py, live_dx, live_dy, live_vx, live_vy;

  assign pos_x=live_px; assign pos_y=live_py;
  assign dir_x=live_dx; assign dir_y=live_dy;
  assign plane_x=live_vx; assign plane_y=live_vy;

  // SPI receive + staging
  always_ff @(posedge clk) begin
    spi_clk_prev <= spi_clk;
    spi_cs_prev  <= spi_cs_n;
    if (reset) begin
      shift_reg <= '0; bit_count <= '0; staging_valid <= 0;
      stg_px<=INIT_PX; stg_py<=INIT_PY;
      stg_dx<=INIT_DX; stg_dy<=INIT_DY;
      stg_vx<=INIT_VX; stg_vy<=INIT_VY;
    end else if (inc_px || inc_py) begin
      staging_valid <= 0;
    end else begin
      if (!spi_cs_n && !spi_clk_prev && spi_clk) begin
        shift_reg <= {shift_reg[94:0], spi_mosi};
        bit_count <= bit_count + 7'd1;
      end
      if (spi_cs_n && !spi_cs_prev) begin
        if (bit_count == 7'd96) begin
          stg_px <= signed'(shift_reg[95:80]);
          stg_py <= signed'(shift_reg[79:64]);
          stg_dx <= signed'(shift_reg[63:48]);
          stg_dy <= signed'(shift_reg[47:32]);
          stg_vx <= signed'(shift_reg[31:16]);
          stg_vy <= signed'(shift_reg[15:0]);
          staging_valid <= 1;
        end
        bit_count <= '0;
      end
    end
  end

  // Live register update at vblank
  always_ff @(posedge clk) begin
    vblank_prev <= vblank;
    if (reset) begin
      live_px<=INIT_PX; live_py<=INIT_PY;
      live_dx<=INIT_DX; live_dy<=INIT_DY;
      live_vx<=INIT_VX; live_vy<=INIT_VY;
      vblank_prev <= 0;
    end else if (vblank && !vblank_prev) begin
      if (inc_px || inc_py) begin
        if (inc_px) live_px <= live_px + NUDGE;
        if (inc_py) live_py <= live_py + NUDGE;
      end else if (staging_valid) begin
        live_px<=stg_px; live_py<=stg_py;
        live_dx<=stg_dx; live_dy<=stg_dy;
        live_vx<=stg_vx; live_vy<=stg_vy;
      end
    end
  end

endmodule
