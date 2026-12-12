#include "protocol.h"

#include <stdlib.h>
#include <string.h>

#define HEARTBEAT_TIMEOUT_MS 3000u
#define HELLO_PREFIX "MS1 HELLO "
#define SET_PREFIX "MS1 SET "
#define BRIGHTNESS_PREFIX "MS1 BRIGHTNESS "
#define BOOTSEL_PREFIX "MS1 BOOTSEL "
#define RGB_PREFIX "MS1 RGB "

static bool valid_nonce(const char *nonce) {
    return strlen(nonce) == 32 && strspn(nonce, "0123456789abcdef") == 32;
}

SignalReply signal_protocol_byte(SignalProtocol *protocol, uint8_t byte, uint32_t now_ms) {
    if (byte != '\n') {
        if (byte < ' ' || byte > '~' || protocol->used == sizeof(protocol->line) - 1) {
            protocol->dropping_line = true;
        }
        if (!protocol->dropping_line) {
            protocol->line[protocol->used++] = (char)byte;
        }
        return (SignalReply){0};
    }

    protocol->line[protocol->used] = '\0';
    protocol->used = 0;
    if (protocol->dropping_line) {
        protocol->dropping_line = false;
        return (SignalReply){0};
    }

    if (strcmp(protocol->line, "MS1 CAP BRIGHTNESS") == 0) {
        protocol->advertise_brightness = true;
        return (SignalReply){0};
    }
    if (strcmp(protocol->line, "MS1 CAP UPDATE") == 0) {
        protocol->advertise_update = true;
        return (SignalReply){0};
    }
    if (strcmp(protocol->line, "MS1 CAP RGB") == 0) {
        protocol->advertise_rgb = true;
        return (SignalReply){0};
    }
    if (strncmp(protocol->line, HELLO_PREFIX, sizeof(HELLO_PREFIX) - 1) == 0) {
        const char *nonce = protocol->line + sizeof(HELLO_PREFIX) - 1;
        if (valid_nonce(nonce)) {
            SignalReply reply = {nonce, protocol->advertise_brightness, protocol->advertise_update, protocol->advertise_rgb};
            if (protocol->advertise_update) {
                memcpy(protocol->update_nonce, nonce, sizeof(protocol->update_nonce));
            } else {
                protocol->update_nonce[0] = '\0';
            }
            protocol->advertise_brightness = false;
            protocol->advertise_update = false;
            protocol->rgb_enabled = protocol->advertise_rgb;
            protocol->advertise_rgb = false;
            protocol->ready = true;
            protocol->color = SIGNAL_OFF;
            return reply;
        }
    }

    if (!protocol->ready) {
        return (SignalReply){0};
    }

    if (protocol->update_nonce[0] && strncmp(protocol->line, BOOTSEL_PREFIX, sizeof(BOOTSEL_PREFIX) - 1) == 0 &&
        strcmp(protocol->line + sizeof(BOOTSEL_PREFIX) - 1, protocol->update_nonce) == 0) {
        protocol->reboot_to_bootsel = true;
    } else if (strncmp(protocol->line, SET_PREFIX, sizeof(SET_PREFIX) - 1) == 0) {
        static const char *const names[] = { "off", "red", "yellow", "green" };
        const char *name = protocol->line + sizeof(SET_PREFIX) - 1;
        for (size_t index = 0; index < sizeof(names) / sizeof(names[0]); ++index) {
            if (strcmp(name, names[index]) == 0) {
                protocol->color = (SignalColor)index;
                protocol->last_set_ms = now_ms;
                break;
            }
        }
    } else if (protocol->rgb_enabled && strncmp(protocol->line, RGB_PREFIX, sizeof(RGB_PREFIX) - 1) == 0) {
        const char *value = protocol->line + sizeof(RGB_PREFIX) - 1;
        if (strlen(value) == 6 && strspn(value, "0123456789abcdef") == 6) {
            protocol->rgb = (uint32_t)strtoul(value, NULL, 16);
            protocol->color = SIGNAL_RGB;
            protocol->last_set_ms = now_ms;
        }
    } else if (strncmp(protocol->line, BRIGHTNESS_PREFIX, sizeof(BRIGHTNESS_PREFIX) - 1) == 0) {
        const char *value = protocol->line + sizeof(BRIGHTNESS_PREFIX) - 1;
        size_t digits = strspn(value, "0123456789");
        if (digits >= 1 && digits <= 3 && value[digits] == '\0') {
            unsigned brightness = 0;
            for (size_t index = 0; index < digits; ++index) {
                brightness = 10 * brightness + (unsigned)(value[index] - '0');
            }
            if (brightness <= UINT8_MAX) {
                protocol->brightness = (uint8_t)brightness;
            }
        }
    }
    return (SignalReply){0};
}

SignalColor signal_protocol_color(SignalProtocol *protocol, uint32_t now_ms) {
    if (now_ms - protocol->last_set_ms >= HEARTBEAT_TIMEOUT_MS) {
        protocol->color = SIGNAL_OFF;
    }
    return protocol->color;
}
