`default_nettype none
// wall_tracer.sv — Q6.10 (16-bit, 1.0=1024) port
// Narrowed from Q10.10 (20-bit) to Q6.10 (16-bit) to save cells.
// Fractional precision unchanged (M=10). Integer range reduced from
// [-512,511] to [-32,31] — sufficient for 16x16 map and unit vectors.
//
// stepDist uses unsigned 16-bit (range [0,63.999]) since 1/rayDir
// can reach ~32 at extreme angles and must stay positive.
// All other signals use signed 16-bit.

module wall_tracer #(
  parameter int HALF_SIZE = 320
) (
  input  logic        clk,
  input  logic        reset,
  input  logic        vsync,
  input  logic        hmax,

  input  logic signed [15:0] pos_x, pos_y,
  input  logic signed [15:0] dir_x,  dir_y,
  input  logic signed [15:0] plane_x, plane_y,

  output logic [4:0]  map_col, map_row,
  input  logic        map_wall,

  output logic [9:0]  o_wall_height,
  output logic        o_wall_side,
  output logic        o_wall_hit
);

  localparam [3:0]
    SDXPrep    = 4'd0,
    SDYPrep    = 4'd1,
    TracePrepX = 4'd2,
    TracePrepY = 4'd3,
    TraceStep  = 4'd4,
    SizePrep   = 4'd5,
    TraceDone  = 4'd6;

  // WAITS=3 sufficient for 16x11 mul at 25MHz
  localparam [1:0] WAITS = 2'd3;

  logic [3:0] state;
  logic [1:0] w;

  // MIN_DIST: 0.125 in Q6.10 = 128
  localparam logic [15:0] MIN_DIST_F = 16'd128;

  // rayAddend: stays 22-bit — accumulates plane*272 which overflows 16-bit
  // range: [-plane*272, -plane*272 + 480*plane] fits in 22-bit signed
  logic signed [19:0] rayAddendX, rayAddendY;

  // rayDir = facing + (rayAddend >>> 8), result fits in 16-bit signed
  wire signed [19:0] rayDirX_wide = $signed({{4{dir_x[15]}}, dir_x}) +
                                     $signed(rayAddendX >>> 8);
  wire signed [15:0] rayDirX = rayDirX_wide[15:0];
  wire signed [19:0] rayDirY_wide = $signed({{4{dir_y[15]}}, dir_y}) +
                                     $signed(rayAddendY >>> 8);
  wire signed [15:0] rayDirY = rayDirY_wide[15:0];

  wire rxi = (rayDirX > 0);
  wire ryi = (rayDirY > 0);

  // Q6.10: integer part = bits [15:10], map needs bits [13:10] (4 bits for 0-15)
  wire [4:0] playerMapX = pos_x[14:10];
  wire [4:0] playerMapY = pos_y[14:10];

  // Fractional part: bits [9:0]
  wire [9:0] fracX = pos_x[9:0];
  wire [9:0] fracY = pos_y[9:0];

  // partial: distance to first grid crossing, unsigned, range [0, 1024]
  wire [10:0] partialX = rxi ? (11'd1024 - {1'b0, fracX}) : {1'b0, fracX};
  wire [10:0] partialY = ryi ? (11'd1024 - {1'b0, fracY}) : {1'b0, fracY};

  // Reciprocal FSM
  logic        rcp_start;
  logic [15:0] rcp_in;
  logic [15:0] rcp_out;
  logic        rcp_done;
  logic [2:0]  rcp_s;
  logic [15:0] rcp_op;
  logic [15:0] rcp_comb_data;
  logic        rcp_comb_sat;

  recip u_rcp (
    .i_data(rcp_op),
    .i_abs(1'b1),
    .o_data(rcp_comb_data),
    .o_sat(rcp_comb_sat)
  );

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

  // Multiplier: stepDist (16-bit unsigned) × partial (11-bit unsigned)
  // = 27-bit product. Q6.10 result = bits [26:10], zero-padded to 16-bit.
  logic [15:0] stepDistX, stepDistY; // unsigned Q6.10

  wire [15:0] mul_in_a =
    (state == TracePrepX) ? stepDistX :
    (state == TracePrepY) ? stepDistY :
                            16'd0;
  wire [10:0] mul_in_b =
    (state == TracePrepX) ? partialX :
    (state == TracePrepY) ? partialY :
                            11'd0;
  wire [26:0] mul_out = mul_in_a * mul_in_b;
  // Q6.10 × Q0.10 = Q6.20, extract Q6.10 = bits [25:10], clamp to 16-bit
  wire [15:0] mul_FF = mul_out[25:10];

  logic [15:0] trackDistX, trackDistY; // unsigned Q6.10
  logic [15:0] visualWallDist;         // unsigned Q6.10
  logic [4:0]  mapX, mapY;
  logic        side, hit;
  logic [15:0] size_full; // reciprocal of visualWallDist in Q6.10

  assign map_col = mapX;
  assign map_row = mapY;

  wire needStepX = (trackDistX < trackDistY);
  wire valid_distance = (visualWallDist >= MIN_DIST_F);

  // size_full is Q6.10 reciprocal of distance.
  // wall height in pixels = HALF_SIZE / dist = HALF_SIZE * recip(dist) / 1024
  // Extract: size_full[12:2] gives HALF_SIZE-scaled height for Q6.10
  // (same bit extraction as Q10.10 version since M=10 unchanged)
  wire [10:0] size = size_full[12:2];

  always_ff @(posedge clk) begin
    if (vsync || reset) begin
      state         <= SDXPrep;
      // rayAddend init: -(plane * 272) = -(plane<<<8) - (plane<<<4)
      // plane is 16-bit signed, widen to 22-bit before shifting
      rayAddendX    <= -(20'($signed({{4{plane_x[15]}}, plane_x}) <<< 8)) -
                        (20'($signed({{4{plane_x[15]}}, plane_x}) <<< 4));
      rayAddendY    <= -(20'($signed({{4{plane_y[15]}}, plane_y}) <<< 8)) -
                        (20'($signed({{4{plane_y[15]}}, plane_y}) <<< 4));
      rcp_start     <= 0;
      o_wall_height <= 0; o_wall_side <= 0; o_wall_hit <= 0;
      side          <= 0; hit <= 0;
      rcp_in        <= 0;
      visualWallDist <= 0;
      stepDistX     <= 0; stepDistY  <= 0;
      w             <= 0;
      trackDistX    <= 0; trackDistY <= 0;
      mapX          <= 0; mapY       <= 0;
      size_full     <= 0;
    end else begin
      rcp_start <= 0;

      case (state)

        SDXPrep: begin
          rcp_in    <= rayDirX;
          rcp_start <= 1;
          state     <= SDYPrep;
        end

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

        TracePrepX: begin
          if (rcp_start) begin
            rcp_start <= 0;
          end else if (rcp_done) begin
            stepDistY  <= rcp_out;
            trackDistX <= mul_FF;
            mapX       <= playerMapX;
            mapY       <= playerMapY;
            w          <= WAITS;
            state      <= TracePrepY;
          end
        end

        TracePrepY: begin
          if (w != 0) begin
            w <= w - 2'd1;
          end else begin
            trackDistY     <= mul_FF;
            visualWallDist <= 0;
            state          <= TraceStep;
          end
        end

        TraceStep: begin
          if (valid_distance && map_wall) begin
            hit   <= 1;
            state <= SizePrep;
          end else begin
            if (needStepX) begin
              mapX           <= rxi ? mapX + 5'd1 : mapX - 5'd1;
              trackDistX     <= trackDistX + stepDistX;
              visualWallDist <= trackDistX;
              side           <= 0;
            end else begin
              mapY           <= ryi ? mapY + 5'd1 : mapY - 5'd1;
              trackDistY     <= trackDistY + stepDistY;
              visualWallDist <= trackDistY;
              side           <= 1;
            end
          end
        end

        SizePrep: begin
          rcp_in    <= visualWallDist;
          rcp_start <= 1;
          state     <= TraceDone;
        end

        TraceDone: begin
          if (rcp_start) begin
            rcp_start <= 0;
          end else if (rcp_done && !hmax) begin
            size_full <= rcp_out;
          end else if (hmax) begin
            if (rcp_done) size_full <= rcp_out;
            o_wall_height <= hit ? (size[10] || size > 11'(HALF_SIZE) ?
                                   10'(HALF_SIZE) : size[9:0]) : 10'd0;
            o_wall_side   <= side;
            o_wall_hit    <= hit;
            // Advance rayAddend: widen plane to 22-bit before adding
            rayAddendX <= rayAddendX +
                          20'($signed({{4{plane_x[15]}}, plane_x}));
            rayAddendY <= rayAddendY +
                          20'($signed({{4{plane_y[15]}}, plane_y}));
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
// // wall_tracer.sv — Q6.10 (16-bit, 1.0=1024) port
// // Narrowed from Q10.10 (20-bit) to Q6.10 (16-bit) to save cells.
// // Fractional precision unchanged (M=10). Integer range reduced from
// // [-512,511] to [-32,31] — sufficient for 16x16 map and unit vectors.
// //
// // stepDist uses unsigned 16-bit (range [0,63.999]) since 1/rayDir
// // can reach ~32 at extreme angles and must stay positive.
// // All other signals use signed 16-bit.
// 
// module wall_tracer #(
//   parameter int HALF_SIZE = 320
// ) (
//   input  logic        clk,
//   input  logic        reset,
//   input  logic        vsync,
//   input  logic        hmax,
// 
//   input  logic signed [15:0] pos_x, pos_y,
//   input  logic signed [15:0] dir_x,  dir_y,
//   input  logic signed [15:0] plane_x, plane_y,
// 
//   output logic [4:0]  map_col, map_row,
//   input  logic        map_wall,
// 
//   output logic [9:0]  o_wall_height,
//   output logic        o_wall_side,
//   output logic        o_wall_hit
// );
// 
//   localparam [3:0]
//     SDXPrep    = 4'd0,
//     SDYPrep    = 4'd1,
//     TracePrepX = 4'd2,
//     TracePrepY = 4'd3,
//     TraceStep  = 4'd4,
//     SizePrep   = 4'd5,
//     TraceDone  = 4'd6;
// 
//   // WAITS=3 sufficient for 16x11 mul at 25MHz
//   localparam [1:0] WAITS = 2'd3;
// 
//   logic [3:0] state;
//   logic [1:0] w;
// 
//   // MIN_DIST: 0.125 in Q6.10 = 128
//   localparam logic [15:0] MIN_DIST_F = 16'd128;
// 
//   // rayAddend: stays 22-bit — accumulates plane*272 which overflows 16-bit
//   // range: [-plane*272, -plane*272 + 480*plane] fits in 22-bit signed
//   logic signed [19:0] rayAddendX, rayAddendY;
// 
//   // rayDir = facing + (rayAddend >>> 8), result fits in 16-bit signed
//   wire signed [19:0] rayDirX_wide = $signed({{4{dir_x[15]}}, dir_x}) +
//                                      $signed(rayAddendX >>> 8);
//   wire signed [15:0] rayDirX = rayDirX_wide[15:0];
//   wire signed [19:0] rayDirY_wide = $signed({{4{dir_y[15]}}, dir_y}) +
//                                      $signed(rayAddendY >>> 8);
//   wire signed [15:0] rayDirY = rayDirY_wide[15:0];
// 
//   wire rxi = (rayDirX > 0);
//   wire ryi = (rayDirY > 0);
// 
//   // Q6.10: integer part = bits [15:10], map needs bits [13:10] (4 bits for 0-15)
//   wire [4:0] playerMapX = pos_x[14:10];
//   wire [4:0] playerMapY = pos_y[14:10];
// 
//   // Fractional part: bits [9:0]
//   wire [9:0] fracX = pos_x[9:0];
//   wire [9:0] fracY = pos_y[9:0];
// 
//   // partial: distance to first grid crossing, unsigned, range [0, 1024]
//   wire [10:0] partialX = rxi ? (11'd1024 - {1'b0, fracX}) : {1'b0, fracX};
//   wire [10:0] partialY = ryi ? (11'd1024 - {1'b0, fracY}) : {1'b0, fracY};
// 
//   // Reciprocal FSM
//   logic        rcp_start;
//   logic [15:0] rcp_in;
//   logic [15:0] rcp_out;
//   logic        rcp_done;
//   logic [2:0]  rcp_s;
//   logic [15:0] rcp_op;
//   logic [15:0] rcp_comb_data;
//   logic        rcp_comb_sat;
// 
//   recip u_rcp (
//     .i_data(rcp_op),
//     .i_abs(1'b1),
//     .o_data(rcp_comb_data),
//     .o_sat(rcp_comb_sat)
//   );
// 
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
//   // Multiplier: stepDist (16-bit unsigned) × partial (11-bit unsigned)
//   // = 27-bit product. Q6.10 result = bits [26:10], zero-padded to 16-bit.
//   logic [15:0] stepDistX, stepDistY; // unsigned Q6.10
// 
//   wire [15:0] mul_in_a =
//     (state == TracePrepX) ? stepDistX :
//     (state == TracePrepY) ? stepDistY :
//                             16'd0;
//   wire [10:0] mul_in_b =
//     (state == TracePrepX) ? partialX :
//     (state == TracePrepY) ? partialY :
//                             11'd0;
//   wire [26:0] mul_out = mul_in_a * mul_in_b;
//   // Q6.10 × Q0.10 = Q6.20, extract Q6.10 = bits [25:10], clamp to 16-bit
//   wire [15:0] mul_FF = mul_out[25:10];
// 
//   logic [15:0] trackDistX, trackDistY; // unsigned Q6.10
//   logic [15:0] visualWallDist;         // unsigned Q6.10
//   logic [4:0]  mapX, mapY;
//   logic        side, hit;
//   logic [15:0] size_full; // reciprocal of visualWallDist in Q6.10
// 
//   assign map_col = mapX;
//   assign map_row = mapY;
// 
//   wire needStepX = (trackDistX < trackDistY);
//   wire valid_distance = (visualWallDist >= MIN_DIST_F) &&
//                         !(mapX == playerMapX && mapY == playerMapY);
// 
//   // size_full is Q6.10 reciprocal of distance.
//   // wall height in pixels = HALF_SIZE / dist = HALF_SIZE * recip(dist) / 1024
//   // Extract: size_full[12:2] gives HALF_SIZE-scaled height for Q6.10
//   // (same bit extraction as Q10.10 version since M=10 unchanged)
//   wire [10:0] size = size_full[12:2];
// 
//   always_ff @(posedge clk) begin
//     if (vsync || reset) begin
//       state         <= SDXPrep;
//       // rayAddend init: -(plane * 272) = -(plane<<<8) - (plane<<<4)
//       // plane is 16-bit signed, widen to 22-bit before shifting
//       rayAddendX    <= -(20'($signed({{4{plane_x[15]}}, plane_x}) <<< 8)) -
//                         (20'($signed({{4{plane_x[15]}}, plane_x}) <<< 4));
//       rayAddendY    <= -(20'($signed({{4{plane_y[15]}}, plane_y}) <<< 8)) -
//                         (20'($signed({{4{plane_y[15]}}, plane_y}) <<< 4));
//       rcp_start     <= 0;
//       o_wall_height <= 0; o_wall_side <= 0; o_wall_hit <= 0;
//       side          <= 0; hit <= 0;
//       rcp_in        <= 0;
//       visualWallDist <= 0;
//       stepDistX     <= 0; stepDistY  <= 0;
//       w             <= 0;
//       trackDistX    <= 0; trackDistY <= 0;
//       mapX          <= 0; mapY       <= 0;
//       size_full     <= 0;
//     end else begin
//       rcp_start <= 0;
// 
//       case (state)
// 
//         SDXPrep: begin
//           rcp_in    <= rayDirX;
//           rcp_start <= 1;
//           state     <= SDYPrep;
//         end
// 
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
//         TracePrepX: begin
//           if (rcp_start) begin
//             rcp_start <= 0;
//           end else if (rcp_done) begin
//             stepDistY  <= rcp_out;
//             trackDistX <= mul_FF;
//             mapX       <= playerMapX;
//             mapY       <= playerMapY;
//             w          <= WAITS;
//             state      <= TracePrepY;
//           end
//         end
// 
//         TracePrepY: begin
//           if (w != 0) begin
//             w <= w - 2'd1;
//           end else begin
//             trackDistY     <= mul_FF;
//             visualWallDist <= 0;
//             state          <= TraceStep;
//           end
//         end
// 
//         TraceStep: begin
//           if (valid_distance && map_wall) begin
//             hit   <= 1;
//             state <= SizePrep;
//           end else begin
//             if (needStepX) begin
//               mapX           <= rxi ? mapX + 5'd1 : mapX - 5'd1;
//               trackDistX     <= trackDistX + stepDistX;
//               visualWallDist <= trackDistX;
//               side           <= 0;
//             end else begin
//               mapY           <= ryi ? mapY + 5'd1 : mapY - 5'd1;
//               trackDistY     <= trackDistY + stepDistY;
//               visualWallDist <= trackDistY;
//               side           <= 1;
//             end
//           end
//         end
// 
//         SizePrep: begin
//           rcp_in    <= visualWallDist;
//           rcp_start <= 1;
//           state     <= TraceDone;
//         end
// 
//         TraceDone: begin
//           if (rcp_start) begin
//             rcp_start <= 0;
//           end else if (rcp_done && !hmax) begin
//             size_full <= rcp_out;
//           end else if (hmax) begin
//             if (rcp_done) size_full <= rcp_out;
//             o_wall_height <= hit ? (size[10] || size > 11'(HALF_SIZE) ?
//                                    10'(HALF_SIZE) : size[9:0]) : 10'd0;
//             o_wall_side   <= side;
//             o_wall_hit    <= hit;
//             // Advance rayAddend: widen plane to 22-bit before adding
//             rayAddendX <= rayAddendX +
//                           20'($signed({{4{plane_x[15]}}, plane_x}));
//             rayAddendY <= rayAddendY +
//                           20'($signed({{4{plane_y[15]}}, plane_y}));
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

// `default_nettype none
// // wall_tracer.sv — Q6.10 (16-bit, 1.0=1024) port
// // Narrowed from Q10.10 (20-bit) to Q6.10 (16-bit) to save cells.
// // Fractional precision unchanged (M=10). Integer range reduced from
// // [-512,511] to [-32,31] — sufficient for 16x16 map and unit vectors.
// //
// // stepDist uses unsigned 16-bit (range [0,63.999]) since 1/rayDir
// // can reach ~32 at extreme angles and must stay positive.
// // All other signals use signed 16-bit.
// 
// module wall_tracer #(
//   parameter int HALF_SIZE = 320
// ) (
//   input  logic        clk,
//   input  logic        reset,
//   input  logic        vsync,
//   input  logic        hmax,
// 
//   input  logic signed [15:0] pos_x, pos_y,
//   input  logic signed [15:0] dir_x,  dir_y,
//   input  logic signed [15:0] plane_x, plane_y,
// 
//   output logic [4:0]  map_col, map_row,
//   input  logic        map_wall,
// 
//   output logic [9:0]  o_wall_height,
//   output logic        o_wall_side,
//   output logic        o_wall_hit
// );
// 
//   localparam [3:0]
//     SDXPrep    = 4'd0,
//     SDYPrep    = 4'd1,
//     TracePrepX = 4'd2,
//     TracePrepY = 4'd3,
//     TraceStep  = 4'd4,
//     SizePrep   = 4'd5,
//     TraceDone  = 4'd6;
// 
//   // WAITS=3 sufficient for 16x11 mul at 25MHz
//   localparam [1:0] WAITS = 2'd3;
// 
//   logic [3:0] state;
//   logic [1:0] w;
// 
//   // MIN_DIST: 0.125 in Q6.10 = 128
//   localparam logic [15:0] MIN_DIST_F = 16'd128;
// 
//   // rayAddend: stays 22-bit — accumulates plane*272 which overflows 16-bit
//   // range: [-plane*272, -plane*272 + 480*plane] fits in 22-bit signed
//   logic signed [21:0] rayAddendX, rayAddendY;
// 
//   // rayDir = facing + (rayAddend >>> 8), result fits in 16-bit signed
//   wire signed [21:0] rayDirX_wide = $signed({{6{dir_x[15]}}, dir_x}) +
//                                      $signed(rayAddendX >>> 8);
//   wire signed [15:0] rayDirX = rayDirX_wide[15:0];
//   wire signed [21:0] rayDirY_wide = $signed({{6{dir_y[15]}}, dir_y}) +
//                                      $signed(rayAddendY >>> 8);
//   wire signed [15:0] rayDirY = rayDirY_wide[15:0];
// 
//   wire rxi = (rayDirX > 0);
//   wire ryi = (rayDirY > 0);
// 
//   // Q6.10: integer part = bits [15:10], map needs bits [13:10] (4 bits for 0-15)
//   wire [4:0] playerMapX = pos_x[14:10];
//   wire [4:0] playerMapY = pos_y[14:10];
// 
//   // Fractional part: bits [9:0]
//   wire [9:0] fracX = pos_x[9:0];
//   wire [9:0] fracY = pos_y[9:0];
// 
//   // partial: distance to first grid crossing, unsigned, range [0, 1024]
//   wire [10:0] partialX = rxi ? (11'd1024 - {1'b0, fracX}) : {1'b0, fracX};
//   wire [10:0] partialY = ryi ? (11'd1024 - {1'b0, fracY}) : {1'b0, fracY};
// 
//   // Reciprocal FSM
//   logic        rcp_start;
//   logic [15:0] rcp_in;
//   logic [15:0] rcp_out;
//   logic        rcp_done;
//   logic [2:0]  rcp_s;
//   logic [15:0] rcp_op;
//   logic [15:0] rcp_comb_data;
//   logic        rcp_comb_sat;
// 
//   recip u_rcp (
//     .i_data(rcp_op),
//     .i_abs(1'b1),
//     .o_data(rcp_comb_data),
//     .o_sat(rcp_comb_sat)
//   );
// 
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
//   // Multiplier: stepDist (16-bit unsigned) × partial (11-bit unsigned)
//   // = 27-bit product. Q6.10 result = bits [26:10], zero-padded to 16-bit.
//   logic [15:0] stepDistX, stepDistY; // unsigned Q6.10
// 
//   wire [15:0] mul_in_a =
//     (state == TracePrepX) ? stepDistX :
//     (state == TracePrepY) ? stepDistY :
//                             16'd0;
//   wire [10:0] mul_in_b =
//     (state == TracePrepX) ? partialX :
//     (state == TracePrepY) ? partialY :
//                             11'd0;
//   wire [26:0] mul_out = mul_in_a * mul_in_b;
//   // Q6.10 × Q0.10 = Q6.20, extract Q6.10 = bits [25:10], clamp to 16-bit
//   wire [15:0] mul_FF = mul_out[25:10];
// 
//   logic [15:0] trackDistX, trackDistY; // unsigned Q6.10
//   logic [15:0] visualWallDist;         // unsigned Q6.10
//   logic [4:0]  mapX, mapY;
//   logic        side, hit;
//   logic [15:0] size_full; // reciprocal of visualWallDist in Q6.10
// 
//   assign map_col = mapX;
//   assign map_row = mapY;
// 
//   wire needStepX = (trackDistX < trackDistY);
//   wire valid_distance = (visualWallDist >= MIN_DIST_F) &&
//                         !(mapX == playerMapX && mapY == playerMapY);
// 
//   // size_full is Q6.10 reciprocal of distance.
//   // wall height in pixels = HALF_SIZE / dist = HALF_SIZE * recip(dist) / 1024
//   // Extract: size_full[12:2] gives HALF_SIZE-scaled height for Q6.10
//   // (same bit extraction as Q10.10 version since M=10 unchanged)
//   wire [10:0] size = size_full[12:2];
// 
//   always_ff @(posedge clk) begin
//     if (vsync || reset) begin
//       state         <= SDXPrep;
//       // rayAddend init: -(plane * 272) = -(plane<<<8) - (plane<<<4)
//       // plane is 16-bit signed, widen to 22-bit before shifting
//       rayAddendX    <= -(22'($signed({{6{plane_x[15]}}, plane_x}) <<< 8)) -
//                         (22'($signed({{6{plane_x[15]}}, plane_x}) <<< 4));
//       rayAddendY    <= -(22'($signed({{6{plane_y[15]}}, plane_y}) <<< 8)) -
//                         (22'($signed({{6{plane_y[15]}}, plane_y}) <<< 4));
//       rcp_start     <= 0;
//       o_wall_height <= 0; o_wall_side <= 0; o_wall_hit <= 0;
//       side          <= 0; hit <= 0;
//       rcp_in        <= 0;
//       visualWallDist <= 0;
//       stepDistX     <= 0; stepDistY  <= 0;
//       w             <= 0;
//       trackDistX    <= 0; trackDistY <= 0;
//       mapX          <= 0; mapY       <= 0;
//       size_full     <= 0;
//     end else begin
//       rcp_start <= 0;
// 
//       case (state)
// 
//         SDXPrep: begin
//           rcp_in    <= rayDirX;
//           rcp_start <= 1;
//           state     <= SDYPrep;
//         end
// 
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
//         TracePrepX: begin
//           if (rcp_start) begin
//             rcp_start <= 0;
//           end else if (rcp_done) begin
//             stepDistY  <= rcp_out;
//             trackDistX <= mul_FF;
//             mapX       <= playerMapX;
//             mapY       <= playerMapY;
//             w          <= WAITS;
//             state      <= TracePrepY;
//           end
//         end
// 
//         TracePrepY: begin
//           if (w != 0) begin
//             w <= w - 2'd1;
//           end else begin
//             trackDistY     <= mul_FF;
//             visualWallDist <= 0;
//             state          <= TraceStep;
//           end
//         end
// 
//         TraceStep: begin
//           if (valid_distance && map_wall) begin
//             hit   <= 1;
//             state <= SizePrep;
//           end else begin
//             if (needStepX) begin
//               mapX           <= rxi ? mapX + 5'd1 : mapX - 5'd1;
//               trackDistX     <= trackDistX + stepDistX;
//               visualWallDist <= trackDistX;
//               side           <= 0;
//             end else begin
//               mapY           <= ryi ? mapY + 5'd1 : mapY - 5'd1;
//               trackDistY     <= trackDistY + stepDistY;
//               visualWallDist <= trackDistY;
//               side           <= 1;
//             end
//           end
//         end
// 
//         SizePrep: begin
//           rcp_in    <= visualWallDist;
//           rcp_start <= 1;
//           state     <= TraceDone;
//         end
// 
//         TraceDone: begin
//           if (rcp_start) begin
//             rcp_start <= 0;
//           end else if (rcp_done && !hmax) begin
//             size_full <= rcp_out;
//           end else if (hmax) begin
//             if (rcp_done) size_full <= rcp_out;
//             o_wall_height <= hit ? (size[10] || size > 11'(HALF_SIZE) ?
//                                    10'(HALF_SIZE) : size[9:0]) : 10'd0;
//             o_wall_side   <= side;
//             o_wall_hit    <= hit;
//             // Advance rayAddend: widen plane to 22-bit before adding
//             rayAddendX <= rayAddendX +
//                           22'($signed({{6{plane_x[15]}}, plane_x}));
//             rayAddendY <= rayAddendY +
//                           22'($signed({{6{plane_y[15]}}, plane_y}));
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
