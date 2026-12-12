#include "board_config.h"
#include "hardware/clocks.h"
#include "pico/stdlib.h"
#include "pixel.pio.h"
#include "protocol.h"

#ifndef MINI_SIGNAL_SELF_TEST
#include "pico/bootrom.h"
#include "pico/stdio_usb.h"
#include <stdio.h>
#endif

enum { RED, GREEN, BLUE };

static uint init_pixel(void) {
    uint sm = pio_claim_unused_sm(pio0, true);
    uint offset = pio_add_program(pio0, &mini_signal_pixel_program);
    pio_sm_config config = mini_signal_pixel_program_get_default_config(offset);
    sm_config_set_sideset_pins(&config, MINI_SIGNAL_LED_GPIO);
    sm_config_set_out_shift(&config, false, true, 24);
    sm_config_set_fifo_join(&config, PIO_FIFO_JOIN_TX);
    sm_config_set_clkdiv(&config, (float)clock_get_hz(clk_sys) / 8000000.0f);
    pio_gpio_init(pio0, MINI_SIGNAL_LED_GPIO);
    pio_sm_set_consecutive_pindirs(pio0, sm, MINI_SIGNAL_LED_GPIO, 1, true);
    pio_sm_init(pio0, sm, offset, &config);
    pio_sm_set_enabled(pio0, sm, true);
    return sm;
}

static void show_color(uint sm, SignalColor color, uint8_t brightness, uint32_t custom_rgb) {
    static const uint8_t wire_order[] = MINI_SIGNAL_LED_ORDER;
    _Static_assert(sizeof(wire_order) == 3, "Use three LED channels");
    _Static_assert(MINI_SIGNAL_LED_BRIGHTNESS >= 0 && MINI_SIGNAL_LED_BRIGHTNESS <= 255,
                   "LED brightness must be between 0 and 255");
    uint8_t rgb[] = {
        color == SIGNAL_RED || color == SIGNAL_YELLOW ? brightness : 0,
        color == SIGNAL_GREEN ? brightness : color == SIGNAL_YELLOW ? brightness / 2 : 0,
        0,
    };
    if (color == SIGNAL_RGB) {
        for (size_t channel = 0; channel < 3; ++channel) {
            unsigned component = (custom_rgb >> (16 - channel * 8)) & 0xffu;
            rgb[channel] = (uint8_t)((component * brightness + 127u) / 255u);
        }
    }
    uint32_t pixel = 0;
    for (size_t channel = 0; channel < sizeof(wire_order); ++channel) {
        pixel = (pixel << 8) | rgb[wire_order[channel]];
    }
    pio_sm_put_blocking(pio0, sm, pixel << 8);
    sleep_us(400); // Include the 30 µs data word and the pixel's reset interval.
}

int main(void) {
    uint sm = init_pixel();
    show_color(sm, SIGNAL_OFF, MINI_SIGNAL_LED_BRIGHTNESS, 0);

#ifdef MINI_SIGNAL_SELF_TEST
    const SignalColor sequence[] = { SIGNAL_RED, SIGNAL_YELLOW, SIGNAL_GREEN, SIGNAL_OFF };
    while (true) {
        for (size_t step = 0; step < sizeof(sequence) / sizeof(sequence[0]); ++step) {
            show_color(sm, sequence[step], MINI_SIGNAL_LED_BRIGHTNESS, 0);
            sleep_ms(1000);
        }
    }
#else
    stdio_usb_init();
    SignalProtocol protocol = {.brightness = MINI_SIGNAL_LED_BRIGHTNESS};
    SignalColor shown = SIGNAL_OFF;
    uint8_t shown_brightness = MINI_SIGNAL_LED_BRIGHTNESS;
    uint32_t shown_rgb = 0;
    bool was_connected = false;
    while (true) {
        bool connected = stdio_usb_connected();
        if (!connected && was_connected) {
            protocol = (SignalProtocol){.brightness = MINI_SIGNAL_LED_BRIGHTNESS};
        }
        was_connected = connected;

        if (connected) {
            // Bound the work per loop so serial traffic cannot starve expiry.
            for (size_t count = 0; count < 64; ++count) {
                int byte = getchar_timeout_us(0);
                if (byte < 0) {
                    break;
                }
                SignalReply reply = signal_protocol_byte(&protocol, (uint8_t)byte,
                                                        to_ms_since_boot(get_absolute_time()));
                if (reply.nonce) {
                    printf("MS1 READY %s%s%s%s\n", reply.nonce,
                           reply.advertise_brightness ? " BRIGHTNESS" : "",
                           reply.advertise_update ? " UPDATE " MINI_SIGNAL_FIRMWARE_VERSION " " MINI_SIGNAL_BOARD_PROFILE : "",
                           reply.advertise_rgb ? " RGB" : "");
                }
                if (protocol.reboot_to_bootsel) {
                    show_color(sm, SIGNAL_OFF, 0, 0);
                    rom_reset_usb_boot(0, 0);
                }
            }
        }

        SignalColor color = signal_protocol_color(&protocol, to_ms_since_boot(get_absolute_time()));
        if (shown != color || (color != SIGNAL_OFF && shown_brightness != protocol.brightness) ||
            (color == SIGNAL_RGB && shown_rgb != protocol.rgb)) {
            show_color(sm, color, protocol.brightness, protocol.rgb);
            shown = color;
            shown_brightness = protocol.brightness;
            shown_rgb = protocol.rgb;
        }
        sleep_ms(1);
    }
#endif
}
