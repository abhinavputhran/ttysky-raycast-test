// sim.cpp — Verilator + SDL2 for Q6.10 raycaster with load_pov interface
// Controls: W/S=move  A/D=turn  M=map  ESC=quit

#include <SDL2/SDL.h>
#include <verilated.h>
#include "Vtop_bare.h"
#include <cmath>
#include <cstdint>

static const int VGA_W = 640, VGA_H = 480;
static const int ROT_W = VGA_H, ROT_H = VGA_W;
static const int MAP_SIZE = 16, CELL_PX = 14;
static const int MAP_PX = MAP_SIZE * CELL_PX, MAP_MARGIN = 12;
static const int WIN_W = ROT_W + MAP_MARGIN + MAP_PX + MAP_MARGIN;
static const int WIN_H = ROT_H;

static const uint16_t MAP_ROWS[16] = {
    0xFFFF, 0x8001, 0x9831, 0x9831, 0x8001, 0xE3C7, 0x8001, 0xAA55,
    0x8001, 0xBF7D, 0x8105, 0xA505, 0xA425, 0xA665, 0x8001, 0xFFFF
};
static inline bool is_wall(int x, int y) {
    if (x<0||x>15||y<0||y>15) return true;
    return (MAP_ROWS[y] >> (15-x)) & 1;
}

static uint32_t framebuf[VGA_H][VGA_W];
static uint32_t rotbuf[ROT_H][ROT_W];

static void tick(Vtop_bare* dut) { dut->clk ^= 1; dut->eval(); }

static void rotate_framebuf() {
    for (int sy=0; sy<VGA_H; sy++)
        for (int sx=0; sx<VGA_W; sx++)
            rotbuf[sx][VGA_H-1-sy] = framebuf[sy][sx];
}

// Q6.10: 1.0 = 1024
static int16_t toQ(double v) { return (int16_t)(v * 1024.0); }

static void draw_map(SDL_Renderer* ren,
                     double px, double py,
                     double fx, double fy,
                     double vx, double vy) {
    int ox = ROT_W + MAP_MARGIN;
    int oy = (WIN_H - MAP_PX) / 2;
    for (int y=0; y<MAP_SIZE; y++) {
        for (int x=0; x<MAP_SIZE; x++) {
            SDL_Rect r = {ox+x*CELL_PX, oy+y*CELL_PX, CELL_PX, CELL_PX};
            if (is_wall(x,y)) SDL_SetRenderDrawColor(ren, 80, 80, 180, 255);
            else               SDL_SetRenderDrawColor(ren, 30, 30, 30, 255);
            SDL_RenderFillRect(ren, &r);
            SDL_SetRenderDrawColor(ren, 55, 55, 55, 255);
            SDL_RenderDrawRect(ren, &r);
        }
    }
    int ppx = ox+(int)(px*CELL_PX), ppy = oy+(int)(py*CELL_PX);
    SDL_Rect dot = {ppx-3, ppy-3, 6, 6};
    SDL_SetRenderDrawColor(ren, 255, 220, 0, 255);
    SDL_RenderFillRect(ren, &dot);
    SDL_RenderDrawLine(ren, ppx, ppy,
        ppx+(int)(fx*CELL_PX*1.5), ppy+(int)(fy*CELL_PX*1.5));
    int tx=ppx+(int)(fx*CELL_PX*1.5), ty=ppy+(int)(fy*CELL_PX*1.5);
    SDL_SetRenderDrawColor(ren, 0, 200, 100, 255);
    SDL_RenderDrawLine(ren, tx, ty, tx+(int)(vx*CELL_PX*1.5), ty+(int)(vy*CELL_PX*1.5));
    SDL_RenderDrawLine(ren, tx, ty, tx-(int)(vx*CELL_PX*1.5), ty-(int)(vy*CELL_PX*1.5));
    SDL_SetRenderDrawColor(ren, 0, 100, 50, 180);
    SDL_RenderDrawLine(ren, ppx, ppy, tx+(int)(vx*CELL_PX*1.5), ty+(int)(vy*CELL_PX*1.5));
    SDL_RenderDrawLine(ren, ppx, ppy, tx-(int)(vx*CELL_PX*1.5), ty-(int)(vy*CELL_PX*1.5));
}

int main(int argc, char** argv) {
    SDL_Init(SDL_INIT_VIDEO);
    SDL_Window* win = SDL_CreateWindow(
        "Raycast sim  [W/S=move  A/D=turn  M=map  ESC=quit]",
        SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED, WIN_W, WIN_H, 0);
    SDL_Renderer* ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_ACCELERATED);
    SDL_Texture* tex = SDL_CreateTexture(ren,
        SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, ROT_W, ROT_H);

    VerilatedContext* ctx = new VerilatedContext;
    ctx->commandArgs(argc, argv);
    Vtop_bare* dut = new Vtop_bare{ctx};

    double px=8.5, py=8.5, fx=-1.0, fy=0.0, vx=0.0, vy=0.66;

    // Reset
    dut->clk=0; dut->reset=1; dut->load_pov=0;
    dut->i_playerX=toQ(px); dut->i_playerY=toQ(py);
    dut->i_facingX=toQ(fx); dut->i_facingY=toQ(fy);
    dut->i_vplaneX=toQ(vx); dut->i_vplaneY=toQ(vy);
    for (int i=0; i<20; i++) tick(dut);
    dut->reset = 0;

    const double ROT  = 2.0 * M_PI / 180.0;
    const double MOVE = 0.05;

    bool running=true, show_map=true;
    SDL_Event ev;

    while (running) {
        while (SDL_PollEvent(&ev)) {
            if (ev.type == SDL_QUIT) running = false;
            if (ev.type == SDL_KEYDOWN) {
                if (ev.key.keysym.scancode == SDL_SCANCODE_ESCAPE) running = false;
                if (ev.key.keysym.scancode == SDL_SCANCODE_M) show_map = !show_map;
            }
        }

        const Uint8* keys = SDL_GetKeyboardState(nullptr);
        bool moved = false;

        if (keys[SDL_SCANCODE_W]||keys[SDL_SCANCODE_UP])
            { px+=fx*MOVE; py+=fy*MOVE; moved=true; }
        if (keys[SDL_SCANCODE_S]||keys[SDL_SCANCODE_DOWN])
            { px-=fx*MOVE; py-=fy*MOVE; moved=true; }
        if (keys[SDL_SCANCODE_A]||keys[SDL_SCANCODE_LEFT]) {
            double c=cos(-ROT),s=sin(-ROT);
            double nfx=fx*c-fy*s,nfy=fx*s+fy*c;
            double nvx=vx*c-vy*s,nvy=vx*s+vy*c;
            fx=nfx;fy=nfy;vx=nvx;vy=nvy; moved=true;
        }
        if (keys[SDL_SCANCODE_D]||keys[SDL_SCANCODE_RIGHT]) {
            double c=cos(ROT),s=sin(ROT);
            double nfx=fx*c-fy*s,nfy=fx*s+fy*c;
            double nvx=vx*c-vy*s,nvy=vx*s+vy*c;
            fx=nfx;fy=nfy;vx=nvx;vy=nvy; moved=true;
        }

        // Simulate one full frame
        for (int i=0; i<800*525*2; i++) {
            tick(dut);

            // Load new POV at end of last visible line
            if (dut->clk==1 && dut->hpos==799 && dut->vpos==479) {
                dut->i_playerX=toQ(px); dut->i_playerY=toQ(py);
                dut->i_facingX=toQ(fx); dut->i_facingY=toQ(fy);
                dut->i_vplaneX=toQ(vx); dut->i_vplaneY=toQ(vy);
                dut->load_pov=1; dut->eval();
            } else if (dut->clk==1 && dut->load_pov) {
                dut->load_pov=0;
            }

            if (dut->clk==1 && dut->hpos<VGA_W && dut->vpos<VGA_H) {
                uint8_t r=(dut->rgb>>4)&3,g=(dut->rgb>>2)&3,b=dut->rgb&3;
                framebuf[dut->vpos][dut->hpos] =
                    0xFF000000|((r*85)<<16)|((g*85)<<8)|(b*85);
            }
        }

        rotate_framebuf();
        SDL_UpdateTexture(tex, nullptr, rotbuf, ROT_W*sizeof(uint32_t));
        SDL_SetRenderDrawColor(ren, 0,0,0,255);
        SDL_RenderClear(ren);
        SDL_Rect dst={0,0,ROT_W,ROT_H};
        SDL_RenderCopy(ren, tex, nullptr, &dst);

        if (show_map) {
            SDL_Rect panel={ROT_W,0,WIN_W-ROT_W,WIN_H};
            SDL_SetRenderDrawColor(ren,15,15,15,255);
            SDL_RenderFillRect(ren,&panel);
            draw_map(ren,px,py,fx,fy,vx,vy);
        }
        SDL_RenderPresent(ren);
    }

    dut->final(); delete dut; delete ctx;
    SDL_DestroyTexture(tex); SDL_DestroyRenderer(ren);
    SDL_DestroyWindow(win); SDL_Quit();
    return 0;
}

// // sim.cpp — Verilator + SDL2 simulation for SPI-based raycaster
// // RP2040/SPI interface simulated in software
// //
// // Controls:
// //   W / UP    = move forward
// //   S / DOWN  = move backward
// //   A / LEFT  = turn left
// //   D / RIGHT = turn right
// //   TAB       = toggle demo mode (inc_px)
// //   M         = toggle map overlay
// //   ESC       = quit
// //
// // VGA output rotated 90° clockwise.
// 
// #include <SDL2/SDL.h>
// #include <verilated.h>
// #include "Vtop_bare.h"
// #include <cstdint>
// #include <cmath>
// 
// static const int VGA_W = 640, VGA_H = 480;
// static const int ROT_W = VGA_H;
// static const int ROT_H = VGA_W;
// static const int MAP_SIZE = 16, CELL_PX = 14;
// static const int MAP_PX = MAP_SIZE * CELL_PX, MAP_MARGIN = 12;
// static const int WIN_W = ROT_W + MAP_MARGIN + MAP_PX + MAP_MARGIN;
// static const int WIN_H = ROT_H;
// 
// static const uint16_t MAP_ROWS[16] = {
//     0xFFFF, 0x8001, 0x9831, 0x9831, 0x8001, 0xE3C7, 0x8001, 0xAA55,
//     0x8001, 0xBF7D, 0x8105, 0xA505, 0xA425, 0xA665, 0x8001, 0xFFFF
// };
// static inline bool is_wall(int x, int y) {
//     if (x<0||x>15||y<0||y>15) return true;
//     return (MAP_ROWS[y] >> (15-x)) & 1;
// }
// 
// static uint32_t framebuf[VGA_H][VGA_W];
// static uint32_t rotbuf[ROT_H][ROT_W];
// 
// static void tick(Vtop_bare* dut) { dut->clk ^= 1; dut->eval(); }
// 
// static void rotate_framebuf() {
//     for (int sy=0; sy<VGA_H; sy++)
//         for (int sx=0; sx<VGA_W; sx++)
//             rotbuf[sx][VGA_H-1-sy] = framebuf[sy][sx];
// }
// 
// // Bit-bang SPI — sends 96-bit POV packet to DUT
// // Q6.10: multiply float by 1024, send as 16-bit signed MSB first
// static int16_t toQ(double v) { return (int16_t)(v * 1024.0); }
// 
// static void spi_send_pov(Vtop_bare* dut,
//                           double px, double py,
//                           double fx, double fy,
//                           double vx, double vy) {
//     int16_t vals[6] = { toQ(px), toQ(py), toQ(fx), toQ(fy), toQ(vx), toQ(vy) };
// 
//     // Assert CS
//     dut->spi_cs_n = 0;
//     tick(dut); tick(dut);
// 
//     // Send 96 bits MSB first
//     for (int i = 0; i < 6; i++) {
//         for (int bit = 15; bit >= 0; bit--) {
//             dut->spi_mosi = (vals[i] >> bit) & 1;
//             dut->spi_clk  = 0;
//             tick(dut); tick(dut);
//             dut->spi_clk  = 1;
//             tick(dut); tick(dut);
//         }
//     }
// 
//     dut->spi_clk = 0;
//     tick(dut); tick(dut);
// 
//     // Deassert CS — triggers staging latch
//     dut->spi_cs_n = 1;
//     tick(dut); tick(dut);
// }
// 
// static void draw_map(SDL_Renderer* ren,
//                      double px, double py,
//                      double fx, double fy,
//                      double vx, double vy) {
//     int ox = ROT_W + MAP_MARGIN;
//     int oy = (WIN_H - MAP_PX) / 2;
// 
//     for (int y=0; y<MAP_SIZE; y++) {
//         for (int x=0; x<MAP_SIZE; x++) {
//             SDL_Rect r = {ox+x*CELL_PX, oy+y*CELL_PX, CELL_PX, CELL_PX};
//             if (is_wall(x,y)) SDL_SetRenderDrawColor(ren, 80, 80, 180, 255);
//             else               SDL_SetRenderDrawColor(ren, 30, 30, 30,  255);
//             SDL_RenderFillRect(ren, &r);
//             SDL_SetRenderDrawColor(ren, 55, 55, 55, 255);
//             SDL_RenderDrawRect(ren, &r);
//         }
//     }
//     int ppx = ox + (int)(px * CELL_PX);
//     int ppy = oy + (int)(py * CELL_PX);
//     SDL_Rect dot = {ppx-3, ppy-3, 6, 6};
//     SDL_SetRenderDrawColor(ren, 255, 220, 0, 255);
//     SDL_RenderFillRect(ren, &dot);
//     SDL_RenderDrawLine(ren, ppx, ppy,
//         ppx+(int)(fx*CELL_PX*1.5), ppy+(int)(fy*CELL_PX*1.5));
//     int tx = ppx+(int)(fx*CELL_PX*1.5), ty = ppy+(int)(fy*CELL_PX*1.5);
//     SDL_SetRenderDrawColor(ren, 0, 200, 100, 255);
//     SDL_RenderDrawLine(ren, tx, ty, tx+(int)(vx*CELL_PX*1.5), ty+(int)(vy*CELL_PX*1.5));
//     SDL_RenderDrawLine(ren, tx, ty, tx-(int)(vx*CELL_PX*1.5), ty-(int)(vy*CELL_PX*1.5));
//     SDL_SetRenderDrawColor(ren, 0, 100, 50, 180);
//     SDL_RenderDrawLine(ren, ppx, ppy, tx+(int)(vx*CELL_PX*1.5), ty+(int)(vy*CELL_PX*1.5));
//     SDL_RenderDrawLine(ren, ppx, ppy, tx-(int)(vx*CELL_PX*1.5), ty-(int)(vy*CELL_PX*1.5));
// }
// 
// int main(int argc, char** argv) {
//     SDL_Init(SDL_INIT_VIDEO);
//     SDL_Window* win = SDL_CreateWindow(
//         "Raycast sim  [W/S=move  A/D=turn  TAB=demo  M=map  ESC=quit]",
//         SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED, WIN_W, WIN_H, 0);
//     SDL_Renderer* ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_ACCELERATED);
//     SDL_Texture* tex = SDL_CreateTexture(ren,
//         SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, ROT_W, ROT_H);
// 
//     VerilatedContext* ctx = new VerilatedContext;
//     ctx->commandArgs(argc, argv);
//     Vtop_bare* dut = new Vtop_bare{ctx};
// 
//     dut->clk=0; dut->reset=1;
//     dut->spi_cs_n=1; dut->spi_clk=0; dut->spi_mosi=0;
//     dut->inc_px=0; dut->inc_py=0;
//     for (int i=0; i<20; i++) tick(dut);
//     dut->reset = 0;
// 
//     const double ROT  = 2.0 * M_PI / 180.0;  // 2° per keypress
//     const double MOVE = 0.05;
// 
//     double px=8.5, py=8.5, fx=-1.0, fy=0.0, vx=0.0, vy=0.66;
// 
//     // Send initial POV
//     spi_send_pov(dut, px, py, fx, fy, vx, vy);
// 
//     bool running=true, show_map=true, demo_mode=false;
//     SDL_Event ev;
// 
//     while (running) {
//         while (SDL_PollEvent(&ev)) {
//             if (ev.type == SDL_QUIT) running = false;
//             if (ev.type == SDL_KEYDOWN) {
//                 auto sc = ev.key.keysym.scancode;
//                 if (sc == SDL_SCANCODE_ESCAPE) running = false;
//                 if (sc == SDL_SCANCODE_M)      show_map  = !show_map;
//                 if (sc == SDL_SCANCODE_TAB)    demo_mode = !demo_mode;
//             }
//         }
// 
//         const Uint8* keys = SDL_GetKeyboardState(nullptr);
//         bool moved = false;
// 
//         if (!demo_mode) {
//             if (keys[SDL_SCANCODE_W] || keys[SDL_SCANCODE_UP]) {
//                 px += fx*MOVE; py += fy*MOVE; moved=true;
//             }
//             if (keys[SDL_SCANCODE_S] || keys[SDL_SCANCODE_DOWN]) {
//                 px -= fx*MOVE; py -= fy*MOVE; moved=true;
//             }
//             if (keys[SDL_SCANCODE_A] || keys[SDL_SCANCODE_LEFT]) {
//                 double c=cos(-ROT), s=sin(-ROT);
//                 double nfx=fx*c-fy*s, nfy=fx*s+fy*c;
//                 double nvx=vx*c-vy*s, nvy=vx*s+vy*c;
//                 fx=nfx; fy=nfy; vx=nvx; vy=nvy; moved=true;
//             }
//             if (keys[SDL_SCANCODE_D] || keys[SDL_SCANCODE_RIGHT]) {
//                 double c=cos(ROT), s=sin(ROT);
//                 double nfx=fx*c-fy*s, nfy=fx*s+fy*c;
//                 double nvx=vx*c-vy*s, nvy=vx*s+vy*c;
//                 fx=nfx; fy=nfy; vx=nvx; vy=nvy; moved=true;
//             }
//         }
// 
//         dut->inc_px = demo_mode ? 1 : 0;
//         dut->inc_py = 0;
// 
//         // Send new POV via SPI if moved
//         if (moved) spi_send_pov(dut, px, py, fx, fy, vx, vy);
// 
//         // Simulate one full frame
//         for (int i=0; i<800*525*2; i++) {
//             tick(dut);
//             if (dut->clk==1 && dut->hpos<VGA_W && dut->vpos<VGA_H) {
//                 uint8_t r=(dut->rgb>>4)&3, g=(dut->rgb>>2)&3, b=dut->rgb&3;
//                 framebuf[dut->vpos][dut->hpos] =
//                     0xFF000000|((r*85)<<16)|((g*85)<<8)|(b*85);
//             }
//         }
// 
//         rotate_framebuf();
//         SDL_UpdateTexture(tex, nullptr, rotbuf, ROT_W*sizeof(uint32_t));
//         SDL_SetRenderDrawColor(ren, 0,0,0,255);
//         SDL_RenderClear(ren);
//         SDL_Rect dst={0,0,ROT_W,ROT_H};
//         SDL_RenderCopy(ren, tex, nullptr, &dst);
// 
//         if (show_map) {
//             SDL_Rect panel={ROT_W,0,WIN_W-ROT_W,WIN_H};
//             SDL_SetRenderDrawColor(ren,15,15,15,255);
//             SDL_RenderFillRect(ren,&panel);
//             draw_map(ren, px,py,fx,fy,vx,vy);
//         }
//         SDL_RenderPresent(ren);
//     }
// 
//     dut->final(); delete dut; delete ctx;
//     SDL_DestroyTexture(tex);
//     SDL_DestroyRenderer(ren);
//     SDL_DestroyWindow(win);
//     SDL_Quit();
//     return 0;
// }
