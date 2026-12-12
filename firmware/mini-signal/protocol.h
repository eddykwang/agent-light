#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef enum { SIGNAL_OFF, SIGNAL_RED, SIGNAL_YELLOW, SIGNAL_GREEN, SIGNAL_RGB } SignalColor;

typedef struct {
    char line[64];
    size_t used;
    bool dropping_line;
    bool ready;
    bool advertise_brightness;
    bool advertise_update;
    bool advertise_rgb;
    bool rgb_enabled;
    bool reboot_to_bootsel;
    char update_nonce[33];
    SignalColor color;
    uint32_t rgb;
    uint8_t brightness;
    uint32_t last_set_ms;
} SignalProtocol;

typedef struct {
    const char *nonce;
    bool advertise_brightness;
    bool advertise_update;
    bool advertise_rgb;
} SignalReply;

// On HELLO, the reply's nonce is valid until the next input byte.
SignalReply signal_protocol_byte(SignalProtocol *protocol, uint8_t byte, uint32_t now_ms);
SignalColor signal_protocol_color(SignalProtocol *protocol, uint32_t now_ms);
