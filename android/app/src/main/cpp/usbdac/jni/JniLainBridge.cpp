// Lain additions on top of the tsrossa engine: buffer telemetry and tuning.
#include <jni.h>
#include <algorithm>
#include <atomic>

#include "AudioCommon.h"
#include "AudioEngineState.h"
#include "UsbDacController.h"
#include "AudioStreamer.h"
#include "StereoLinkedPeakLimiter.h"

namespace {

// Frames decoded and waiting for the USB engine (decoder ring buffer ahead of
// the playhead). Real-time, driven by the decoder thread and URB consumption.
double decoded_ahead_ms() {
    const uint32_t sr = g_audioState.sampleRate.load(std::memory_order_relaxed);
    if (sr == 0) return 0.0;
    const uint64_t decoded = g_audioState.decodedFrames.load(std::memory_order_acquire);
    const uint64_t read = g_audioState.pcmIndex.load(std::memory_order_relaxed);
    if (decoded <= read) return 0.0;
    return static_cast<double>(decoded - read) * 1000.0 / static_cast<double>(sr);
}

// Audio already handed to the USB transport (submitted isochronous URBs) that
// the DAC has yet to play, plus the DSP look-ahead latency.
double usb_queue_ms() {
    const int transfers = g_audioState.activeIsoTransfers.load(std::memory_order_relaxed);
    const int packets = g_audioState.activeIsoPacketsPerTransfer.load(std::memory_order_relaxed);
    const int fps = g_audioState.usb_frames_per_sec.load(std::memory_order_relaxed);
    if (transfers <= 0 || packets <= 0 || fps <= 0) return 0.0;
    double ms = static_cast<double>(transfers * packets) * 1000.0 / static_cast<double>(fps);
    const uint32_t sr = g_audioState.sampleRate.load(std::memory_order_relaxed);
    if ((g_audioState.lastPeqEffective.load(std::memory_order_relaxed) ||
         g_audioState.lastCompEffective.load(std::memory_order_relaxed)) &&
        sr > 0U) {
        const int la = StereoLinkedPeakLimiter::computeLimiterLookaheadFrames(sr);
        ms += static_cast<double>(la) * 1000.0 / static_cast<double>(sr);
    }
    return ms;
}

}  // namespace

extern "C" JNIEXPORT jint JNICALL
Java_com_meidlinger_lain_audio_UsbAudioEngine_getUsbFramesPerSec(JNIEnv *env, jobject thiz) {
    return g_audioState.usb_frames_per_sec.load(std::memory_order_relaxed);
}

extern "C" JNIEXPORT jfloat JNICALL
Java_com_meidlinger_lain_audio_UsbAudioEngine_getDecodedAheadMs(JNIEnv *env, jobject thiz) {
    return static_cast<jfloat>(decoded_ahead_ms());
}

extern "C" JNIEXPORT jfloat JNICALL
Java_com_meidlinger_lain_audio_UsbAudioEngine_getUsbQueueMs(JNIEnv *env, jobject thiz) {
    return static_cast<jfloat>(usb_queue_ms());
}

extern "C" JNIEXPORT jfloat JNICALL
Java_com_meidlinger_lain_audio_UsbAudioEngine_getBufferWaterlineMs(JNIEnv *env, jobject thiz) {
    return static_cast<jfloat>(decoded_ahead_ms() + usb_queue_ms());
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_meidlinger_lain_audio_UsbAudioEngine_getDecodedAheadFrames(JNIEnv *env, jobject thiz) {
    const uint64_t decoded = g_audioState.decodedFrames.load(std::memory_order_acquire);
    const uint64_t read = g_audioState.pcmIndex.load(std::memory_order_relaxed);
    return static_cast<jlong>(decoded > read ? decoded - read : 0);
}

extern "C" JNIEXPORT void JNICALL
Java_com_meidlinger_lain_audio_UsbAudioEngine_setBackgroundBufferMs(JNIEnv *env, jobject thiz, jint ms) {
    g_audioState.backgroundBufferMs.store(ms < 0 ? 0 : static_cast<int>(ms),
                                          std::memory_order_relaxed);
    g_audioState.decoderCv.notify_all();
}
extern "C" JNIEXPORT jdouble JNICALL
Java_com_meidlinger_lain_audio_UsbAudioEngine_getDurationSeconds(JNIEnv *env, jobject thiz) {
    const uint32_t sr = g_audioState.sampleRate.load(std::memory_order_relaxed);
    if (sr == 0) return 0.0;
    const uint64_t total = g_audioState.totalFrames.load(std::memory_order_acquire);
    if (total == 0 || total == 0xFFFFFFFFFFFFFFFFULL) return 0.0;
    return static_cast<jdouble>(total) / static_cast<jdouble>(sr);
}
