`default_nettype none
// wall_tracer.sv
// Q10.10 port of algofoogle/raybox-zero wall_tracer.v
// Portrait-mode beam-racing raycaster: one ray per scanline.
//
// Fixed point: Q10.10 signed (20-bit). 1.0=1024.
// raybox-zero used Q11.11 (22-bit, 1.0=2048). All formulas translated accordingly.
//
// Key translations from Q11.11→Q10.10:
//   FF(mul_out): mul_out[29:10]  (was [32:11] of 44-bit in Q11.11)
//   size = size_full[12:2]       (was size_full[2:-8] = [13:3] in Q11.11)
//   rcp: n1466=1501, n10012=1025, M=10 (was 3002,2050,M=11)

module wall_tracer #(
  parameter int HALF_SIZE = 320
) (
  input  logic        clk,
  input  logic        reset,
  input  logic        vsync,    // high: hold FSM in reset (same as raybox-zero)
  input  logic        hmax,     // high: latch result, start next line

  input  logic [19:0] pos_x, pos_y,
  input  logic [19:0] dir_x,  dir_y,
  input  logic [19:0] plane_x, plane_y,

  output logic [3:0]  map_col, map_row,
  input  logic        map_wall,   // 1=wall (equivalent to i_map_val != 0)

  output logic [9:0]  o_wall_height,  // wall half-size in pixels
  output logic        o_wall_side,    // 0=X-face(light), 1=Y-face(dark)
  output logic        o_wall_hit      // 1=wall found
);

  // States matching raybox-zero exactly
  localparam [3:0]
    SDXPrep    = 4'd0,
    SDYPrep    = 4'd1,
    TracePrepX = 4'd2,
    TracePrepY = 4'd3,
    TraceStep  = 4'd4,
    SizePrep   = 4'd5,
    TraceDone  = 4'd6;

  localparam [2:0] WAITS = 3'd7; // wait states for mul to settle (same as raybox-zero)

  logic [3:0] state;
  logic [2:0] w;

  // MIN_DIST: 0.125 in Q10.10 = 128 (raybox-zero: same value, same meaning)
  localparam logic [19:0] MIN_DIST_F = 20'd128;

  // rayAddend: init = -vplane*272, step = +vplane per scanline
  // raybox-zero: -(vplaneX<<<8)-(vplaneX<<<4) = -vplaneX*256 - vplaneX*16 = -vplaneX*272
  logic signed [29:0] rayAddendX, rayAddendY;

  // rayDir = facing + (rayAddend >>> 8)  — same as raybox-zero
  wire signed [29:0] rayDirX_wide = $signed({{10{dir_x[19]}}, dir_x}) + $signed(rayAddendX >>> 8);
  wire signed [19:0] rayDirX = rayDirX_wide[19:0];
  wire signed [29:0] rayDirY_wide = $signed({{10{dir_y[19]}}, dir_y}) + $signed(rayAddendY >>> 8);
  wire signed [19:0] rayDirY = rayDirY_wide[19:0];

  wire rxi = (rayDirX > 0);  // ray going +X? (same as raybox-zero)
  wire ryi = (rayDirY > 0);

  // Integer map cell from player position — Q10.10 integer part = bits [19:10]
  // raybox-zero: wire playerMapX = FI(playerX) = playerX[QMI:0] = [10:0] of Q11.11
  // Q10.10: integer part = bits [19:10], but map only needs 4 bits → [13:10]
  wire [3:0] playerMapX = pos_x[13:10];
  wire [3:0] playerMapY = pos_y[13:10];

  // Fractional part: bits [9:0] of Q10.10
  wire [9:0] fracX = pos_x[9:0];
  wire [9:0] fracY = pos_y[9:0];

  // partialX/Y: initial distance to first grid crossing
  // raybox-zero: partialX = rxi ? intF(1) - fF(playerFracX) : fF(playerFracX)
  // intF(1) = 1<<<Qn = 1024 in Q10.10. fF(frac) = {10'b0, frac} (zero-extend)
  wire [19:0] partialX = rxi ? (20'd1024 - {10'b0, fracX}) : {10'b0, fracX};
  wire [19:0] partialY = ryi ? (20'd1024 - {10'b0, fracY}) : {10'b0, fracY};

  // Shared reciprocal (combinational core, registered FSM — same as raybox-zero)
  logic        rcp_start;
  logic [19:0] rcp_in;
  logic [19:0] rcp_out;
  logic        rcp_done;
  logic [2:0]  rcp_s;
  logic [19:0] rcp_op;
  logic [19:0] rcp_comb_data;
  logic        rcp_comb_sat;

  recip u_rcp (
    .i_data(rcp_op),
    .i_abs(1'b1),    // always take absolute value (same as raybox-zero)
    .o_data(rcp_comb_data),
    .o_sat(rcp_comb_sat)
  );

  // reciprocal_fsm equivalent: 4 wait states then latch
  // Matches raybox-zero reciprocal_fsm exactly (IDLE→WS1→WS2→WS3→DONE)
  always_ff @(posedge clk) begin
    if (vsync || reset) begin
      rcp_s <= 0; rcp_done <= 0; rcp_out <= 0; rcp_op <= 0;
    end else case (rcp_s)
      3'd0: if (rcp_start) begin
              rcp_done <= 0; rcp_op <= rcp_in; rcp_s <= 3'd1;
            end
      3'd1: rcp_s <= 3'd2;
      3'd2: rcp_s <= 3'd3;
      3'd3: rcp_s <= 3'd4;
      3'd4: begin rcp_out <= rcp_comb_data; rcp_done <= 1; rcp_s <= 3'd0; end
      default: rcp_s <= 0;
    endcase
  end

  // Shared multiplier muxed by state — same as raybox-zero assign mul_in_a/b
  // "set mul_in_a to stepDistX WHILE state==TracePrepX, because that state will
  //  then directly sample the resulting mul_out value 'within' TracePrepX state"
  logic [19:0] stepDistX, stepDistY;
  // mul_in_a: clamp stepDist to 16 bits at use time.
  // stepDist > 65535 means ray nearly parallel — trackDist exceeds map anyway.
  wire [15:0] mul_in_a =
    (state == TracePrepX) ? (|stepDistX[19:16] ? 16'hFFFF : stepDistX[15:0]) :
    (state == TracePrepY) ? (|stepDistY[19:16] ? 16'hFFFF : stepDistY[15:0]) :
                            16'd0;
  // mul_in_b: partialX/Y always in [0,1024] = 11 bits max. Exact narrowing.
  wire [10:0] mul_in_b =
    (state == TracePrepX) ? partialX[10:0] :
    (state == TracePrepY) ? partialY[10:0] :
                            11'd0;
  // 16x11 = 27-bit product. Q10.10 portion = bits [26:10].
  wire [26:0] mul_out = mul_in_a * mul_in_b;
  wire [19:0] mul_FF = {3'b0, mul_out[26:10]};

  logic [19:0] trackDistX, trackDistY; // unsigned (raybox-zero uses UF)
  logic [19:0] visualWallDist;
  logic [3:0]  mapX, mapY;
  logic        side, hit;
  logic [19:0] size_full; // full reciprocal, we extract [12:2] for size

  assign map_col = mapX;
  assign map_row = mapY;

  wire needStepX = (trackDistX < trackDistY); // unsigned compare, same as raybox-zero
  wire valid_distance = (visualWallDist >= MIN_DIST_F) &&
                        !(mapX == playerMapX && mapY == playerMapY);

  // Size: size_full[12:2] ← Q10.10 equivalent of raybox-zero's size_full[2:-8]
  // raybox-zero [2:-8]: integer bits 2..0, frac bits -1..-8 → [Qn+2 : Qn-8] = [13:3]
  // Q10.10: [Qn+2 : Qn-8] = [12 : 2]
  wire [10:0] size = size_full[12:2];

  always_ff @(posedge clk) begin
    if (vsync || reset) begin
      state       <= SDXPrep;
      // -vplane*272: -(vplane<<<8)-(vplane<<<4) — identical to raybox-zero
      rayAddendX  <= -(30'($signed({10'b0, plane_x})) <<< 8) -
                      (30'($signed({10'b0, plane_x})) <<< 4);
      rayAddendY  <= -(30'($signed({10'b0, plane_y})) <<< 8) -
                      (30'($signed({10'b0, plane_y})) <<< 4);
      rcp_start   <= 0;
      o_wall_height <= 0; o_wall_side <= 0; o_wall_hit <= 0;
      side        <= 0; hit <= 0;
      rcp_in      <= 0;
      visualWallDist <= 0;
      stepDistX   <= 0; stepDistY   <= 0;
      w           <= 0;
      trackDistX  <= 0; trackDistY  <= 0;
      mapX        <= 0; mapY        <= 0;
      size_full   <= 0;
    end else begin
      rcp_start <= 0; // default off, set explicitly below

      case (state)

        // SDXPrep: fire rcp(rayDirX) — raybox-zero SDXPrep
        SDXPrep: begin
          rcp_in    <= rayDirX; // i_abs=1 so sign doesn't matter
          rcp_start <= 1;
          state     <= SDYPrep;
        end

        // SDYPrep: wait for rcp_done, latch stepDistX, fire rcp(rayDirY)
        // raybox-zero exact pattern:
        //   SDYPrep: if (rcp_start) begin rcp_start<=0; end
        //            else if (rcp_done) begin stepDistX<=rcp_out; rcp_in<=Y; rcp_start<=1; state<=TracePrepX; end
        SDYPrep: begin
          if (rcp_start) begin
            rcp_start <= 0;
          end else if (rcp_done) begin
            stepDistX <= rcp_out;
            rcp_in    <= rayDirY;
            rcp_start <= 1;
            state     <= TracePrepX;
          end
        end

        // TracePrepX: wait for rcp_done, latch stepDistY + trackDistX from mul
        // mul has been running with stepDistX/partialX for the 4 rcp wait cycles → stable
        TracePrepX: begin
          if (rcp_start) begin
            rcp_start <= 0;
          end else if (rcp_done) begin
            stepDistY  <= rcp_out;
            // trackDistX = FF(mul_out) while state==TracePrepX
            trackDistX <= mul_FF;
            mapX       <= playerMapX;
            mapY       <= playerMapY;
            w          <= WAITS;
            state      <= TracePrepY;
            // State switches → mul_in_a/b now use stepDistY/partialY
            // stepDistY just latched this cycle → needs WAITS cycles to settle
          end
        end

        // TracePrepY: wait WAITS cycles for mul(stepDistY,partialY) to settle, latch trackDistY
        TracePrepY: begin
          if (w != 0) begin
            w <= w - 3'd1;
          end else begin
            trackDistY     <= mul_FF; // mul settled: stepDistY*partialY
            visualWallDist <= 0;
            state          <= TraceStep;
          end
        end

        // TraceStep: DDA loop — same logic as raybox-zero TraceStep
        TraceStep: begin
          if (valid_distance && map_wall) begin
            hit   <= 1;
            state <= SizePrep;
          end else begin
            if (needStepX) begin
              mapX           <= rxi ? mapX + 4'd1 : mapX - 4'd1;
              trackDistX     <= trackDistX + stepDistX;
              visualWallDist <= trackDistX;
              side           <= 0;
            end else begin
              mapY           <= ryi ? mapY + 4'd1 : mapY - 4'd1;
              trackDistY     <= trackDistY + stepDistY;
              visualWallDist <= trackDistY;
              side           <= 1;
            end
          end
        end

        // SizePrep: latch size_full = rcp_out from a separate rcp call
        // raybox-zero fires a new rcp here for visualWallDist
        // We use a separate combinational recip instance for simplicity
        SizePrep: begin
          // Use the shared rcp for wall size — fire it
          rcp_in    <= visualWallDist;
          rcp_start <= 1;
          state     <= TraceDone; // wait for it in TraceDone
        end

        // TraceDone: wait for rcp_done (size), then wait for hmax
        TraceDone: begin
          if (rcp_start) begin
            rcp_start <= 0;
          end else if (rcp_done && !hmax) begin
            size_full <= rcp_out; // latch size reciprocal
          end else if (hmax) begin
            if (rcp_done) size_full <= rcp_out; // in case they coincide
            // Latch final outputs
            o_wall_height <= hit ? (size[10] || size > 11'(HALF_SIZE) ? 10'(HALF_SIZE) : size[9:0]) : 10'd0;
            o_wall_side   <= side;
            o_wall_hit    <= hit;
            // Advance rayAddend by one vplane step
            rayAddendX <= rayAddendX + 30'($signed({10'b0, plane_x}));
            rayAddendY <= rayAddendY + 30'($signed({10'b0, plane_y}));
            // Reset for next line
            hit   <= 0;
            state <= SDXPrep;
          end
        end

        default: state <= SDXPrep;
      endcase
    end
  end

endmodule

// `default_nettype none
// // wall_tracer.sv
// // Q10.10 port of algofoogle/raybox-zero wall_tracer.v
// // Portrait-mode beam-racing raycaster: one ray per scanline.
// //
// // Fixed point: Q10.10 signed (20-bit). 1.0=1024.
// // raybox-zero used Q11.11 (22-bit, 1.0=2048). All formulas translated accordingly.
// //
// // Key translations from Q11.11→Q10.10:
// //   FF(mul_out): mul_out[29:10]  (was [32:11] of 44-bit in Q11.11)
// //   size = size_full[12:2]       (was size_full[2:-8] = [13:3] in Q11.11)
// //   rcp: n1466=1501, n10012=1025, M=10 (was 3002,2050,M=11)
// 
// module wall_tracer #(
//   parameter int HALF_SIZE = 320
// ) (
//   input  logic        clk,
//   input  logic        reset,
//   input  logic        vsync,    // high: hold FSM in reset (same as raybox-zero)
//   input  logic        hmax,     // high: latch result, start next line
// 
//   input  logic [19:0] pos_x, pos_y,
//   input  logic [19:0] dir_x,  dir_y,
//   input  logic [19:0] plane_x, plane_y,
// 
//   output logic [3:0]  map_col, map_row,
//   input  logic        map_wall,   // 1=wall (equivalent to i_map_val != 0)
// 
//   output logic [9:0]  o_wall_height,  // wall half-size in pixels
//   output logic        o_wall_side,    // 0=X-face(light), 1=Y-face(dark)
//   output logic        o_wall_hit      // 1=wall found
// );
// 
//   // States matching raybox-zero exactly
//   localparam [3:0]
//     SDXPrep    = 4'd0,
//     SDYPrep    = 4'd1,
//     TracePrepX = 4'd2,
//     TracePrepY = 4'd3,
//     TraceStep  = 4'd4,
//     SizePrep   = 4'd5,
//     TraceDone  = 4'd6;
// 
//   localparam [2:0] WAITS = 3'd7; // wait states for mul to settle (same as raybox-zero)
// 
//   logic [3:0] state;
//   logic [2:0] w;
// 
//   // MIN_DIST: 0.125 in Q10.10 = 128 (raybox-zero: same value, same meaning)
//   localparam logic [19:0] MIN_DIST_F = 20'd128;
// 
//   // rayAddend: init = -vplane*272, step = +vplane per scanline
//   // raybox-zero: -(vplaneX<<<8)-(vplaneX<<<4) = -vplaneX*256 - vplaneX*16 = -vplaneX*272
//   logic signed [29:0] rayAddendX, rayAddendY;
// 
//   // rayDir = facing + (rayAddend >>> 8)  — same as raybox-zero
//   wire signed [29:0] rayDirX_wide = $signed({{10{dir_x[19]}}, dir_x}) + $signed(rayAddendX >>> 8);
//   wire signed [19:0] rayDirX = rayDirX_wide[19:0];
//   wire signed [29:0] rayDirY_wide = $signed({{10{dir_y[19]}}, dir_y}) + $signed(rayAddendY >>> 8);
//   wire signed [19:0] rayDirY = rayDirY_wide[19:0];
// 
//   wire rxi = (rayDirX > 0);  // ray going +X? (same as raybox-zero)
//   wire ryi = (rayDirY > 0);
// 
//   // Integer map cell from player position — Q10.10 integer part = bits [19:10]
//   // raybox-zero: wire playerMapX = FI(playerX) = playerX[QMI:0] = [10:0] of Q11.11
//   // Q10.10: integer part = bits [19:10], but map only needs 4 bits → [13:10]
//   wire [3:0] playerMapX = pos_x[13:10];
//   wire [3:0] playerMapY = pos_y[13:10];
// 
//   // Fractional part: bits [9:0] of Q10.10
//   wire [9:0] fracX = pos_x[9:0];
//   wire [9:0] fracY = pos_y[9:0];
// 
//   // partialX/Y: initial distance to first grid crossing
//   // raybox-zero: partialX = rxi ? intF(1) - fF(playerFracX) : fF(playerFracX)
//   // intF(1) = 1<<<Qn = 1024 in Q10.10. fF(frac) = {10'b0, frac} (zero-extend)
//   wire [19:0] partialX = rxi ? (20'd1024 - {10'b0, fracX}) : {10'b0, fracX};
//   wire [19:0] partialY = ryi ? (20'd1024 - {10'b0, fracY}) : {10'b0, fracY};
// 
//   // Shared reciprocal (combinational core, registered FSM — same as raybox-zero)
//   logic        rcp_start;
//   logic [19:0] rcp_in;
//   logic [19:0] rcp_out;
//   logic        rcp_done;
//   logic [2:0]  rcp_s;
//   logic [19:0] rcp_op;
//   logic [19:0] rcp_comb_data;
//   logic        rcp_comb_sat;
// 
//   recip u_rcp (
//     .i_data(rcp_op),
//     .i_abs(1'b1),    // always take absolute value (same as raybox-zero)
//     .o_data(rcp_comb_data),
//     .o_sat(rcp_comb_sat)
//   );
// 
//   // reciprocal_fsm equivalent: 4 wait states then latch
//   // Matches raybox-zero reciprocal_fsm exactly (IDLE→WS1→WS2→WS3→DONE)
//   always_ff @(posedge clk) begin
//     if (vsync || reset) begin
//       rcp_s <= 0; rcp_done <= 0; rcp_out <= 0; rcp_op <= 0;
//     end else case (rcp_s)
//       3'd0: if (rcp_start) begin
//               rcp_done <= 0; rcp_op <= rcp_in; rcp_s <= 3'd1;
//             end
//       3'd1: rcp_s <= 3'd2;
//       3'd2: rcp_s <= 3'd3;
//       3'd3: rcp_s <= 3'd4;
//       3'd4: begin rcp_out <= rcp_comb_data; rcp_done <= 1; rcp_s <= 3'd0; end
//       default: rcp_s <= 0;
//     endcase
//   end
// 
//   // Shared multiplier muxed by state — same as raybox-zero assign mul_in_a/b
//   // "set mul_in_a to stepDistX WHILE state==TracePrepX, because that state will
//   //  then directly sample the resulting mul_out value 'within' TracePrepX state"
//   logic [19:0] stepDistX, stepDistY;
//   wire [19:0] mul_in_a =
//     (state == TracePrepX) ? stepDistX :
//     (state == TracePrepY) ? stepDistY :
//                             20'd0;
//   wire [19:0] mul_in_b =
//     (state == TracePrepX) ? partialX :
//     (state == TracePrepY) ? partialY :
//                             20'd0;
//   wire [39:0] mul_out = mul_in_a * mul_in_b;
//   // FF(mul_out): Q10.10 portion of Q20.20 product = bits [29:10]
//   wire [19:0] mul_FF = mul_out[29:10];
// 
//   logic [19:0] trackDistX, trackDistY; // unsigned (raybox-zero uses UF)
//   logic [19:0] visualWallDist;
//   logic [3:0]  mapX, mapY;
//   logic        side, hit;
//   logic [19:0] size_full; // full reciprocal, we extract [12:2] for size
// 
//   assign map_col = mapX;
//   assign map_row = mapY;
// 
//   wire needStepX = (trackDistX < trackDistY); // unsigned compare, same as raybox-zero
//   wire valid_distance = (visualWallDist >= MIN_DIST_F) &&
//                         !(mapX == playerMapX && mapY == playerMapY);
// 
//   // Size: size_full[12:2] ← Q10.10 equivalent of raybox-zero's size_full[2:-8]
//   // raybox-zero [2:-8]: integer bits 2..0, frac bits -1..-8 → [Qn+2 : Qn-8] = [13:3]
//   // Q10.10: [Qn+2 : Qn-8] = [12 : 2]
//   wire [10:0] size = size_full[12:2];
// 
//   always_ff @(posedge clk) begin
//     if (vsync || reset) begin
//       state       <= SDXPrep;
//       // -vplane*272: -(vplane<<<8)-(vplane<<<4) — identical to raybox-zero
//       rayAddendX  <= -(30'($signed({10'b0, plane_x})) <<< 8) -
//                       (30'($signed({10'b0, plane_x})) <<< 4);
//       rayAddendY  <= -(30'($signed({10'b0, plane_y})) <<< 8) -
//                       (30'($signed({10'b0, plane_y})) <<< 4);
//       rcp_start   <= 0;
//       o_wall_height <= 0; o_wall_side <= 0; o_wall_hit <= 0;
//       side        <= 0; hit <= 0;
//       rcp_in      <= 0;
//       visualWallDist <= 0;
//       stepDistX   <= 0; stepDistY   <= 0;
//       w           <= 0;
//       trackDistX  <= 0; trackDistY  <= 0;
//       mapX        <= 0; mapY        <= 0;
//       size_full   <= 0;
//     end else begin
//       rcp_start <= 0; // default off, set explicitly below
// 
//       case (state)
// 
//         // SDXPrep: fire rcp(rayDirX) — raybox-zero SDXPrep
//         SDXPrep: begin
//           rcp_in    <= rayDirX; // i_abs=1 so sign doesn't matter
//           rcp_start <= 1;
//           state     <= SDYPrep;
//         end
// 
//         // SDYPrep: wait for rcp_done, latch stepDistX, fire rcp(rayDirY)
//         // raybox-zero exact pattern:
//         //   SDYPrep: if (rcp_start) begin rcp_start<=0; end
//         //            else if (rcp_done) begin stepDistX<=rcp_out; rcp_in<=Y; rcp_start<=1; state<=TracePrepX; end
//         SDYPrep: begin
//           if (rcp_start) begin
//             rcp_start <= 0;
//           end else if (rcp_done) begin
//             stepDistX <= rcp_out;
//             rcp_in    <= rayDirY;
//             rcp_start <= 1;
//             state     <= TracePrepX;
//           end
//         end
// 
//         // TracePrepX: wait for rcp_done, latch stepDistY + trackDistX from mul
//         // mul has been running with stepDistX/partialX for the 4 rcp wait cycles → stable
//         TracePrepX: begin
//           if (rcp_start) begin
//             rcp_start <= 0;
//           end else if (rcp_done) begin
//             stepDistY  <= rcp_out;
//             // trackDistX = FF(mul_out) while state==TracePrepX
//             trackDistX <= mul_FF;
//             mapX       <= playerMapX;
//             mapY       <= playerMapY;
//             w          <= WAITS;
//             state      <= TracePrepY;
//             // State switches → mul_in_a/b now use stepDistY/partialY
//             // stepDistY just latched this cycle → needs WAITS cycles to settle
//           end
//         end
// 
//         // TracePrepY: wait WAITS cycles for mul(stepDistY,partialY) to settle, latch trackDistY
//         TracePrepY: begin
//           if (w != 0) begin
//             w <= w - 3'd1;
//           end else begin
//             trackDistY     <= mul_FF; // mul settled: stepDistY*partialY
//             visualWallDist <= 0;
//             state          <= TraceStep;
//           end
//         end
// 
//         // TraceStep: DDA loop — same logic as raybox-zero TraceStep
//         TraceStep: begin
//           if (valid_distance && map_wall) begin
//             hit   <= 1;
//             state <= SizePrep;
//           end else begin
//             if (needStepX) begin
//               mapX           <= rxi ? mapX + 4'd1 : mapX - 4'd1;
//               trackDistX     <= trackDistX + stepDistX;
//               visualWallDist <= trackDistX;
//               side           <= 0;
//             end else begin
//               mapY           <= ryi ? mapY + 4'd1 : mapY - 4'd1;
//               trackDistY     <= trackDistY + stepDistY;
//               visualWallDist <= trackDistY;
//               side           <= 1;
//             end
//           end
//         end
// 
//         // SizePrep: latch size_full = rcp_out from a separate rcp call
//         // raybox-zero fires a new rcp here for visualWallDist
//         // We use a separate combinational recip instance for simplicity
//         SizePrep: begin
//           // Use the shared rcp for wall size — fire it
//           rcp_in    <= visualWallDist;
//           rcp_start <= 1;
//           state     <= TraceDone; // wait for it in TraceDone
//         end
// 
//         // TraceDone: wait for rcp_done (size), then wait for hmax
//         TraceDone: begin
//           if (rcp_start) begin
//             rcp_start <= 0;
//           end else if (rcp_done && !hmax) begin
//             size_full <= rcp_out; // latch size reciprocal
//           end else if (hmax) begin
//             if (rcp_done) size_full <= rcp_out; // in case they coincide
//             // Latch final outputs
//             o_wall_height <= hit ? (size[10] || size > 11'(HALF_SIZE) ? 10'(HALF_SIZE) : size[9:0]) : 10'd0;
//             o_wall_side   <= side;
//             o_wall_hit    <= hit;
//             // Advance rayAddend by one vplane step
//             rayAddendX <= rayAddendX + 30'($signed({10'b0, plane_x}));
//             rayAddendY <= rayAddendY + 30'($signed({10'b0, plane_y}));
//             // Reset for next line
//             hit   <= 0;
//             state <= SDXPrep;
//           end
//         end
// 
//         default: state <= SDXPrep;
//       endcase
//     end
//   end
// 
// endmodule
