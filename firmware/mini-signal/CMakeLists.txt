cmake_minimum_required(VERSION 3.17)
set(PICO_BOARD pico)
include("$ENV{PICO_SDK_PATH}/pico_sdk_init.cmake")
project(mini_signal C CXX ASM)
set(CMAKE_C_STANDARD 11)
set(MINI_SIGNAL_FIRMWARE_VERSION "0.3.2" CACHE STRING "Mini Signal firmware version")
if(NOT MINI_SIGNAL_FIRMWARE_VERSION MATCHES "^[0-9]+\\.[0-9]+\\.[0-9]+$")
    message(FATAL_ERROR "Use a major.minor.patch Mini Signal firmware version")
endif()
pico_sdk_init()

foreach(target mini-signal-self-test mini-signal)
    add_executable(${target} main.c)
    pico_generate_pio_header(${target} "${CMAKE_CURRENT_LIST_DIR}/pixel.pio"
        OUTPUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/${target}-pio")
    target_link_libraries(${target} PRIVATE pico_stdlib hardware_pio)
    pico_enable_stdio_uart(${target} 0)
    pico_set_program_name(${target} ${target})
    pico_add_extra_outputs(${target})
endforeach()

target_compile_definitions(mini-signal-self-test PRIVATE MINI_SIGNAL_SELF_TEST=1)
pico_set_program_version(mini-signal-self-test 0.1)
pico_enable_stdio_usb(mini-signal-self-test 0)

if(NOT TARGET tinyusb_device_unmarked)
    message(FATAL_ERROR "Initialize the Pico SDK lib/tinyusb submodule before building Mini Signal")
endif()
target_sources(mini-signal PRIVATE protocol.c)
pico_set_program_version(mini-signal ${MINI_SIGNAL_FIRMWARE_VERSION})
pico_enable_stdio_usb(mini-signal 1)
target_compile_definitions(mini-signal PRIVATE
    USBD_MANUFACTURER="Agent Light"
    USBD_PRODUCT="Mini Signal"
    MINI_SIGNAL_FIRMWARE_VERSION="${MINI_SIGNAL_FIRMWARE_VERSION}"
    PICO_STDIO_USB_DEFAULT_CRLF=0
    PICO_STDIO_USB_ENABLE_RESET_VIA_BAUD_RATE=0
    PICO_STDIO_USB_ENABLE_RESET_VIA_VENDOR_INTERFACE=0
    PICO_STDIO_USB_STDOUT_TIMEOUT_US=2000
)
