#pragma once

// Candidate hiBCTR RP2040-Zero defaults. Confirm on the physical board.
// The driver targets a 24-bit, 800 kHz WS2812-compatible pixel.
#define MINI_SIGNAL_LED_GPIO 16
#define MINI_SIGNAL_LED_ORDER { GREEN, RED, BLUE }
#define MINI_SIGNAL_LED_BRIGHTNESS 32 // 0–255 per channel

// Change this profile ID if building for different hardware or pixel wiring.
#define MINI_SIGNAL_BOARD_PROFILE "rp2040-zero-gp16-grb"
