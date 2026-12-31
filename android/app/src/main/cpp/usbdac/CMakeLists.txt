cmake_minimum_required(VERSION 3.22.1)

project("lainusb")

set(LIBUSB_DIR ${CMAKE_CURRENT_SOURCE_DIR}/libusb)

add_library(
        lainusb
        SHARED
        third_party/DrLibsImpl.cpp
        state/AudioEngineState.cpp
        jni/JniPlaybackBridge.cpp
        jni/JniDspBridge.cpp
        jni/JniTelemetryBridge.cpp
        jni/JniLainBridge.cpp
        usb/UacDescriptorParser.cpp
        usb/UsbVolumeController.cpp
        usb/ControlEventDispatcher.cpp
        usb/UsbDacSession.cpp
        usb/UsbFormatNegotiator.cpp
        stream/IsoUsbStreamEngine.cpp
        stream/RingBufferDecoder.cpp
        stream/PlaybackCoordinator.cpp
        ${LIBUSB_DIR}/libusb/core.c
        ${LIBUSB_DIR}/libusb/descriptor.c
        ${LIBUSB_DIR}/libusb/hotplug.c
        ${LIBUSB_DIR}/libusb/io.c
        ${LIBUSB_DIR}/libusb/sync.c
        ${LIBUSB_DIR}/libusb/strerror.c
        ${LIBUSB_DIR}/libusb/os/linux_usbfs.c
        ${LIBUSB_DIR}/libusb/os/events_posix.c
        ${LIBUSB_DIR}/libusb/os/threads_posix.c
        ${LIBUSB_DIR}/libusb/os/linux_netlink.c
)

find_library(log-lib log)

target_include_directories(lainusb PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party
    ${CMAKE_CURRENT_SOURCE_DIR}/dsp
    ${CMAKE_CURRENT_SOURCE_DIR}/state
    ${CMAKE_CURRENT_SOURCE_DIR}/usb
    ${CMAKE_CURRENT_SOURCE_DIR}/stream
    ${LIBUSB_DIR}/android
    ${LIBUSB_DIR}/libusb
    ${LIBUSB_DIR}/libusb/os
)

target_compile_definitions(lainusb PRIVATE _GNU_SOURCE=1)

target_compile_options(lainusb PRIVATE -O2 -fvisibility=hidden -pthread)

target_link_libraries(
        lainusb
        ${log-lib}
        android)