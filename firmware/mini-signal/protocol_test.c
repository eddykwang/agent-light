#include "protocol.h"

#include <assert.h>
#include <string.h>

#define NONCE "0123456789abcdef0123456789abcdef"

static SignalReply feed(SignalProtocol *protocol, const char *command, uint32_t now_ms) {
    SignalReply reply = {0};
    while (*command) {
        reply = signal_protocol_byte(protocol, (uint8_t)*command++, now_ms);
    }
    return reply;
}

int main(void) {
    SignalProtocol protocol = {.brightness = 32};
    feed(&protocol, "MS1 SET green\n", 0);
    assert(signal_protocol_color(&protocol, 0) == SIGNAL_OFF);
    assert(feed(&protocol, "MS2 HELLO " NONCE "\n", 0).nonce == NULL);
    assert(feed(&protocol, "MS1 HELLO wrong\n", 0).nonce == NULL);
    feed(&protocol, "MS1 BRIGHTNESS 200\n", 0);
    assert(protocol.brightness == 32);
    assert(feed(&protocol, "MS1 CAP BRIGHTNESS\n", 50).nonce == NULL);
    SignalReply greeting = feed(&protocol, "MS1 HELLO " NONCE "\n", 100);
    assert(greeting.nonce && strcmp(greeting.nonce, NONCE) == 0);
    assert(greeting.advertise_brightness);
    assert(!greeting.advertise_update);
    feed(&protocol, "MS1 BOOTSEL " NONCE "\n", 150);
    assert(!protocol.reboot_to_bootsel);
    assert(signal_protocol_color(&protocol, 100) == SIGNAL_OFF);

    feed(&protocol, "MS1 SET red\n", 200);
    assert(signal_protocol_color(&protocol, 200) == SIGNAL_RED);
    feed(&protocol, "MS1 SET yellow\n", 1200);
    assert(signal_protocol_color(&protocol, 3199) == SIGNAL_YELLOW);
    feed(&protocol, "MS1 SET blue\nMS2 SET green\nMS1 SET yellow extra\n", 3900);
    feed(&protocol, "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxMS1 SET red\n", 4100);
    signal_protocol_byte(&protocol, 0, 4100);
    feed(&protocol, "MS1 SET green\n", 4100);
    feed(&protocol, "MS1 BRIGHTNESS 255\nMS1 BRIGHTNESS 256\nMS1 BRIGHTNESS -1\n", 4150);
    feed(&protocol, "MS1 BRIGHTNESS 3 extra\nMS1 BRIGHTNESS \nMS1 BRIGHTNESS 0001\n", 4190);
    assert(protocol.brightness == 255);
    assert(signal_protocol_color(&protocol, 4199) == SIGNAL_YELLOW);
    assert(signal_protocol_color(&protocol, 4200) == SIGNAL_OFF);
    feed(&protocol, "MS1 BRIGHTNESS 0\n", 4300);
    assert(protocol.brightness == 0);
    assert(signal_protocol_color(&protocol, 4300) == SIGNAL_OFF);

    feed(&protocol, "MS1 SET green\n", 5000);
    assert(signal_protocol_color(&protocol, 5000) == SIGNAL_GREEN);
    feed(&protocol, "MS1 SET off\n", 5100);
    assert(signal_protocol_color(&protocol, 5100) == SIGNAL_OFF);
    feed(&protocol, "MS1 SET red\n", 5200);
    greeting = feed(&protocol, "MS1 HELLO " NONCE "\n", 5300);
    assert(greeting.nonce && strcmp(greeting.nonce, NONCE) == 0);
    assert(!greeting.advertise_brightness);
    assert(signal_protocol_color(&protocol, 5300) == SIGNAL_OFF);

    feed(&protocol, "MS1 SET green\n", UINT32_MAX - 999);
    assert(signal_protocol_color(&protocol, 1999) == SIGNAL_GREEN);
    assert(signal_protocol_color(&protocol, 2000) == SIGNAL_OFF);

    feed(&protocol, "MS1 CAP UPDATE\nMS1 BOOTSEL " NONCE "\n", 2000);
    assert(!protocol.reboot_to_bootsel);
    greeting = feed(&protocol, "MS1 HELLO " NONCE "\n", 2001);
    assert(greeting.advertise_update);
    feed(&protocol, "MS1 BOOTSEL 00000000000000000000000000000000\n", 2002);
    assert(!protocol.reboot_to_bootsel);
    feed(&protocol, "MS1 BOOTSEL " NONCE "\n", 2003);
    assert(protocol.reboot_to_bootsel);

    SignalProtocol rgb = {.brightness = 32};
    feed(&rgb, "MS1 HELLO " NONCE "\nMS1 RGB 00b4ff\n", 0);
    assert(signal_protocol_color(&rgb, 0) == SIGNAL_OFF);
    greeting = feed(&rgb, "MS1 CAP RGB\nMS1 HELLO " NONCE "\n", 1);
    assert(greeting.advertise_rgb);
    feed(&rgb, "MS1 RGB 00b4ff\n", 100);
    assert(signal_protocol_color(&rgb, 100) == SIGNAL_RGB);
    assert(rgb.rgb == 0x00b4ff);
    feed(&rgb, "MS1 RGB fff\nMS1 RGB ffGGff\nMS1 RGB 1234567\n", 3000);
    assert(rgb.rgb == 0x00b4ff);
    assert(signal_protocol_color(&rgb, 3099) == SIGNAL_RGB);
    assert(signal_protocol_color(&rgb, 3100) == SIGNAL_OFF);
    feed(&rgb, "MS1 RGB ffffff\nMS1 SET red\n", 3200);
    assert(signal_protocol_color(&rgb, 3200) == SIGNAL_RED);
}
