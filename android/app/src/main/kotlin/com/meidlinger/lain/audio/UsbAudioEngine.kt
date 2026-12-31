package com.meidlinger.lain.audio

/**
 * Kotlin bridge to the embedded tsrossa USB Audio Class engine (libusb based,
 * see app/src/main/cpp/usbdac). JNI symbol names are renamed to this class.
 * The native library only drives the DAC while the exclusive session is open;
 * the normal mpv / Android route is untouched whenever no session exists.
 */
class UsbAudioEngine {
    companion object {
        init {
            System.loadLibrary("lainusb")
        }
    }

    external fun initUsbDac(fd: Int): Boolean
    external fun closeUsbDac()
    external fun closeUsbDacForFd(expectedFd: Int)

    external fun playAudio(filePath: String): Int
    external fun pauseAudio()
    external fun resumeAudio(): Boolean
    external fun stopAudio()
    external fun setSoftwareVolume(volume: Float)
    external fun getPosition(): Double
    external fun getDurationSeconds(): Double
    external fun seekTo(positionSeconds: Double): Boolean
    external fun isFinished(): Boolean
    external fun isPlaying(): Boolean
    external fun isDacConnected(): Boolean
    external fun getSampleRate(): Int
    external fun getNegotiatedBitDepth(): Int
    external fun getSourceBitDepth(): Int
    external fun getUacVersion(): Int
    external fun getSupportedBitDepths(): String
    external fun getSupportedSampleRates(): String
    external fun getDacInfo(): String
    external fun getLastUsbDiagnostic(): String
    external fun getTimingTelemetry(): String
    external fun isBitPerfectIntegerPassActive(): Boolean
    external fun isDeviceWedged(): Boolean
    external fun isHardwareVolumeSupported(): Boolean
    external fun isHardwareVolumeActive(): Boolean
    external fun setHardwareVolumeEnabled(enabled: Boolean)

    external fun prepareNextTrack(filePath: String): Boolean
    external fun clearNextTrack(): Boolean
    external fun cleanGarbage()

    external fun setUsbBufferProfile(transfers: Int, packets: Int)
    external fun getUsbFramesPerSec(): Int
    external fun setBackgroundBufferMs(ms: Int)
    external fun getDecodedAheadMs(): Float
    external fun getUsbQueueMs(): Float
    external fun getBufferWaterlineMs(): Float
    external fun getDecodedAheadFrames(): Long

    external fun setPeqFullConfig(
        enabled: Boolean,
        preampDb: Float,
        freqsHz: FloatArray,
        gainsDb: FloatArray,
        qs: FloatArray,
        filterTypes: IntArray
    )
    external fun setPeqEnabled(enabled: Boolean)
    external fun resetPeqState()
    external fun setCompressorFullConfig(
        enabled: Boolean,
        downThresholdDb: Float,
        downRatio: Float,
        upThresholdDb: Float,
        upRatio: Float,
        maxUpwardBoostDb: Float,
        floorThresholdDb: Float,
        kneeDb: Float,
        attackMs: Float,
        releaseMs: Float,
        makeupGainDb: Float,
        sidechainHpfHz: Float,
        useRmsDetector: Boolean
    )
    external fun resetCompressorState()
    external fun getCompressorGainDb(): Float
    external fun readLiveSignalPathSnapshot(outFloats: FloatArray, outInts: IntArray): Boolean

    // C++ -> Kotlin callbacks (method names are looked up by JNI).
    @Volatile var onTrackFinishedCallback: (() -> Unit)? = null
    @Volatile var onTrackTransitionCallback: ((String) -> Unit)? = null
    @Volatile var onUsbStallFaultCallback: (() -> Unit)? = null
    @Volatile var onDeviceForceDisconnectedCallback: (() -> Unit)? = null
    @Volatile var onFormatIncompatibleCallback: ((String, Int, Int, String) -> Unit)? = null

    fun onTrackFinished() {
        onTrackFinishedCallback?.invoke()
    }

    fun onTrackTransition(nextFilePath: String) {
        onTrackTransitionCallback?.invoke(nextFilePath)
    }

    fun onUsbStallFault() {
        onUsbStallFaultCallback?.invoke()
    }

    fun onDeviceForceDisconnected() {
        onDeviceForceDisconnectedCallback?.invoke()
    }

    fun onFormatIncompatible(filename: String, bitDepth: Int, sampleRate: Int, reason: String) {
        onFormatIncompatibleCallback?.invoke(filename, bitDepth, sampleRate, reason)
    }
}