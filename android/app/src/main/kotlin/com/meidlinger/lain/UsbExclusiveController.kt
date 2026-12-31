package com.meidlinger.lain

import android.content.Context
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbManager
import android.os.Handler
import android.os.Looper
import com.meidlinger.lain.audio.UsbAudioEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.Executors

/**
 * Exclusive USB DAC playback (libusb / USB Audio Class directly, bypassing
 * Android's AudioFlinger). It only runs when Dart asks for it for a local
 * FLAC/WAV file while a DAC is attached, permitted and the USB output switch
 * is on. Any failure, unsupported format or detach closes the session so the
 * regular mpv path takes over again.
 */
class UsbExclusiveController(private val context: Context) {
    private val usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
    private val engine = UsbAudioEngine()
    private val handler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var eventSink: EventChannel.EventSink? = null

    private var connection: UsbDeviceConnection? = null
    private var device: UsbDevice? = null
    private var fd: Int = -1
    private var opened = false
    private var appliedTransfers = 0
    private var appliedPackets = 0
    private var appliedFps = 0

    fun register(messenger: io.flutter.plugin.common.BinaryMessenger) {
        engine.onTrackFinishedCallback = { emit(mapOf("type" to "finished")) }
        engine.onTrackTransitionCallback = { path ->
            emit(mapOf("type" to "transition", "path" to path))
        }
        engine.onUsbStallFaultCallback = { emit(mapOf("type" to "stall")) }
        engine.onDeviceForceDisconnectedCallback = { emit(mapOf("type" to "disconnected")) }
        engine.onFormatIncompatibleCallback = { file, bits, rate, reason ->
            emit(
                mapOf(
                    "type" to "incompatible",
                    "file" to file,
                    "bits" to bits,
                    "rate" to rate,
                    "reason" to reason
                )
            )
        }

        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
            worker.execute {
                var reply: Any? = null
                try {
                    reply = when (call.method) {
                        "open" -> openSession(
                            (args["fgMs"] as? Number)?.toInt() ?: 200,
                            (args["bgMs"] as? Number)?.toInt() ?: 1500
                        )
                        "close" -> {
                            closeSession()
                            true
                        }
                        "configure" -> configure(
                            (args["fgMs"] as? Number)?.toInt() ?: 200,
                            (args["bgMs"] as? Number)?.toInt() ?: 1500
                        )
                        "play" -> play(
                            args["path"] as? String ?: "",
                            (args["volume"] as? Number)?.toDouble() ?: 1.0,
                            args["hardware"] == true,
                            (args["fgMs"] as? Number)?.toInt() ?: 200,
                            (args["bgMs"] as? Number)?.toInt() ?: 1500,
                            args["dsp"] as? Map<*, *>
                        )
                        "pause" -> {
                            runCatching { engine.pauseAudio() }
                            true
                        }
                        "resume" -> if (opened) runCatching { engine.resumeAudio() }.getOrDefault(false) else false
                        "stop" -> {
                            runCatching { engine.stopAudio() }
                            true
                        }
                        "seek" -> if (opened) {
                            runCatching {
                                engine.seekTo((args["seconds"] as? Number)?.toDouble() ?: 0.0)
                            }.getOrDefault(false)
                        } else false
                        "position" -> if (opened) runCatching { engine.getPosition() }.getOrDefault(0.0) else 0.0
                        "duration" -> if (opened) runCatching { engine.getDurationSeconds() }.getOrDefault(0.0) else 0.0
                        "isPlaying" -> opened && runCatching { engine.isPlaying() }.getOrDefault(false)
                        "isFinished" -> opened && runCatching { engine.isFinished() }.getOrDefault(false)
                        "setVolume" -> {
                            setVolume(
                                (args["volume"] as? Number)?.toDouble() ?: 1.0,
                                args["hardware"] == true
                            )
                            true
                        }
                        "setDsp" -> {
                            applyDsp(args["dsp"] as? Map<*, *>)
                            true
                        }
                        "snapshot" -> snapshot()
                        else -> null
                    }
                } catch (e: Throwable) {
                    reply = null
                }
                handler.post {
                    if (reply == null && call.method != "snapshot") {
                        if (call.method == "open" || call.method == "seek" || call.method == "resume") {
                            result.success(false)
                        } else if (call.method == "play") {
                            result.success(-9)
                        } else if (call.method == "position" || call.method == "duration") {
                            result.success(0.0)
                        } else {
                            result.success(null)
                        }
                    } else {
                        result.success(reply)
                    }
                }
            }
        }
        EventChannel(messenger, EVENTS).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                eventSink = sink
            }

            override fun onCancel(args: Any?) {
                eventSink = null
            }
        })
    }

    fun release() {
        worker.execute {
            closeSession()
        }
        worker.shutdown()
    }

    private fun emit(payload: Map<String, Any?>) {
        handler.post {
            try {
                eventSink?.success(payload)
            } catch (_: Throwable) {
            }
        }
    }

    private fun usbAudioDevice(): UsbDevice? {
        for (dev in usbManager.deviceList.values) {
            if (dev.deviceClass == UsbConstants.USB_CLASS_AUDIO) return dev
            for (i in 0 until dev.interfaceCount) {
                if (dev.getInterface(i).interfaceClass == UsbConstants.USB_CLASS_AUDIO) return dev
            }
        }
        return null
    }

    private fun openSession(fgMs: Int, bgMs: Int): Boolean {
        if (opened && engine.isDacConnected()) {
            configure(fgMs, bgMs)
            return true
        }
        closeSession()
        val dev = usbAudioDevice() ?: return false
        if (!usbManager.hasPermission(dev)) return false
        val conn = try {
            usbManager.openDevice(dev)
        } catch (_: Throwable) {
            null
        } ?: return false
        val descriptor = try {
            conn.fileDescriptor
        } catch (_: Throwable) {
            -1
        }
        if (descriptor < 0) {
            runCatching { conn.close() }
            return false
        }
        // Pre-claim the audio interfaces exactly like the reference app does;
        // libusb claims them again through usbfs, which is tolerated.
        for (i in 0 until dev.interfaceCount) {
            val iface = dev.getInterface(i)
            if (iface.interfaceClass == UsbConstants.USB_CLASS_AUDIO) {
                runCatching { conn.claimInterface(iface, true) }
            }
        }
        val ok = try {
            engine.initUsbDac(descriptor)
        } catch (_: Throwable) {
            false
        }
        if (!ok) {
            runCatching { engine.closeUsbDac() }
            runCatching { conn.close() }
            return false
        }
        connection = conn
        device = dev
        fd = descriptor
        opened = true
        engine.setBackgroundBufferMs(bgMs.coerceAtLeast(0))
        configure(fgMs, bgMs)
        return true
    }

    private fun closeSession() {
        if (opened || connection != null || fd >= 0) {
            runCatching { engine.stopAudio() }
            runCatching { engine.closeUsbDacForFd(fd) }
            if (runCatching { engine.isDacConnected() }.getOrDefault(false)) {
                runCatching { engine.closeUsbDac() }
            }
        }
        runCatching { connection?.close() }
        connection = null
        device = null
        fd = -1
        opened = false
        appliedTransfers = 0
        appliedPackets = 0
        appliedFps = 0
    }

    /**
     * Maps the foreground buffer target (ms) onto the isochronous URB geometry
     * (transfers x packets), so the setting really changes how much audio sits
     * in flight on the USB transport. Background buffer caps decoded read-ahead.
     */
    private fun configure(fgMs: Int, bgMs: Int): Map<String, Any?> {
        val out = HashMap<String, Any?>()
        engine.setBackgroundBufferMs(bgMs.coerceAtLeast(0))
        out["backgroundMs"] = bgMs.coerceAtLeast(0)
        var fps = runCatching { engine.getUsbFramesPerSec() }.getOrDefault(1000)
        if (fps <= 0) fps = 1000
        out["fps"] = fps
        if (!opened) {
            out["applied"] = false
            return out
        }
        val ms = fgMs.coerceIn(40, 1500)
        val t: Int
        val p: Int
        when {
            fps >= 8000 -> {
                t = 24
                p = Math.round(ms * fps / (1000.0 * t)).toInt().coerceIn(8, 64)
            }
            fps >= 4000 -> {
                t = 12
                p = Math.round(ms * fps / (1000.0 * t)).toInt().coerceIn(4, 32)
            }
            else -> {
                t = 12
                p = Math.round(ms * fps / (1000.0 * t)).toInt().coerceIn(4, 16)
            }
        }
        runCatching { engine.setUsbBufferProfile(t, p) }
        appliedTransfers = t
        appliedPackets = p
        appliedFps = fps
        out["applied"] = true
        out["transfers"] = t
        out["packets"] = p
        out["depthMs"] = t * p * 1000.0 / fps
        return out
    }

    private fun setVolume(volume: Double, hardware: Boolean) {
        val v = volume.coerceIn(0.0, 1.0).toFloat()
        val canHardware = runCatching { engine.isHardwareVolumeSupported() }.getOrDefault(false)
        runCatching { engine.setHardwareVolumeEnabled(hardware && canHardware) }
        runCatching { engine.setSoftwareVolume(v) }
    }

    private fun applyDsp(dsp: Map<*, *>?) {
        val enabled = dsp?.get("enabled") == true
        val freqs = floatArray(dsp?.get("freqs"))
        val gains = floatArray(dsp?.get("gains"))
        val qs = floatArray(dsp?.get("qs"))
        val rawTypes = dsp?.get("types") as? List<*>
        val types = IntArray(freqs.size) { i ->
            // Dart order: lowShelf, peaking, highShelf, lowPass, highPass, notch
            // Engine order: peaking=0, lowShelf=1, highShelf=2. Pass types have
            // no engine equivalent and are neutralised (gain 0 -> identity).
            when ((rawTypes?.getOrNull(i) as? Number)?.toInt() ?: 1) {
                0 -> 1
                2 -> 2
                else -> 0
            }
        }
        if (enabled) {
            val preamp = (dsp?.get("preamp") as? Number)?.toFloat() ?: 0f
            runCatching { engine.setPeqFullConfig(true, preamp, freqs, gains, qs, types) }
        } else {
            runCatching { engine.setPeqEnabled(false) }
        }
        val comp = dsp?.get("comp") as? Map<*, *>
        if (enabled && comp != null && comp["enabled"] == true) {
            val threshold = (comp["threshold"] as? Number)?.toFloat() ?: -18f
            val ratio = (comp["ratio"] as? Number)?.toFloat() ?: 4f
            val attack = (comp["attack"] as? Number)?.toFloat() ?: 10f
            val release = (comp["release"] as? Number)?.toFloat() ?: 120f
            val makeup = (comp["makeup"] as? Number)?.toFloat() ?: 0f
            runCatching {
                engine.setCompressorFullConfig(
                    true,
                    threshold,
                    ratio,
                    -60f,
                    1f,
                    0f,
                    -60f,
                    6f,
                    attack,
                    release,
                    makeup,
                    20f,
                    false
                )
            }
        } else {
            runCatching {
                engine.setCompressorFullConfig(
                    false,
                    0f,
                    1f,
                    0f,
                    1f,
                    0f,
                    0f,
                    0f,
                    10f,
                    120f,
                    0f,
                    20f,
                    false
                )
            }
        }
    }

    private fun floatArray(raw: Any?): FloatArray {
        val list = raw as? List<*> ?: return FloatArray(0)
        return FloatArray(list.size) { i ->
            (list[i] as? Number)?.toFloat() ?: 0f
        }
    }

    private fun play(
        path: String,
        volume: Double,
        hardware: Boolean,
        fgMs: Int,
        bgMs: Int,
        dsp: Map<*, *>?
    ): Int {
        if (path.isEmpty()) return -1
        if (!openSession(fgMs, bgMs)) return -3
        configure(fgMs, bgMs)
        applyDsp(dsp)
        setVolume(volume, hardware)
        return runCatching { engine.playAudio(path) }.getOrDefault(-1)
    }

    private fun snapshot(): Map<String, Any?> {
        val out = HashMap<String, Any?>()
        out["opened"] = opened
        if (!opened) return out
        val floats = FloatArray(7)
        val ints = IntArray(6)
        val ok = runCatching { engine.readLiveSignalPathSnapshot(floats, ints) }.getOrDefault(false)
        out["waterlineMs"] = runCatching { engine.getBufferWaterlineMs().toDouble() }.getOrDefault(0.0)
        out["queueMs"] = runCatching { engine.getUsbQueueMs().toDouble() }.getOrDefault(0.0)
        out["decodedAheadMs"] = runCatching { engine.getDecodedAheadMs().toDouble() }.getOrDefault(0.0)
        out["decodedAheadFrames"] = runCatching { engine.getDecodedAheadFrames() }.getOrDefault(0L)
        out["sampleRate"] = runCatching { engine.getSampleRate() }.getOrDefault(0)
        out["bitDepth"] = runCatching { engine.getNegotiatedBitDepth() }.getOrDefault(0)
        out["sourceBitDepth"] = runCatching { engine.getSourceBitDepth() }.getOrDefault(0)
        out["uacVersion"] = runCatching { engine.getUacVersion() }.getOrDefault(0)
        out["bitPerfect"] = runCatching { engine.isBitPerfectIntegerPassActive() }.getOrDefault(false)
        out["hardwareVolumeSupported"] =
            runCatching { engine.isHardwareVolumeSupported() }.getOrDefault(false)
        out["hardwareVolumeActive"] =
            runCatching { engine.isHardwareVolumeActive() }.getOrDefault(false)
        out["compressorGainDb"] = runCatching { engine.getCompressorGainDb().toDouble() }.getOrDefault(0.0)
        out["transfers"] = appliedTransfers
        out["packets"] = appliedPackets
        out["fps"] = appliedFps
        if (ok) {
            out["latencyMs"] = floats[6].toDouble()
            out["dspGainDb"] = floats[1].toDouble()
            out["limiterGrDb"] = floats[3].toDouble()
            out["flags"] = ints[0]
            out["bitDepth"] = ints[1].takeIf { it > 0 } ?: out["bitDepth"]
            out["channels"] = ints[2]
            out["activeTransfers"] = ints[3]
            out["activePackets"] = ints[4]
            out["fps"] = ints[5].takeIf { it > 0 } ?: out["fps"]
        }
        val dacRaw = runCatching { engine.getDacInfo() }.getOrDefault("{}")
        out["dac"] = runCatching {
            val json = JSONObject(dacRaw)
            val map = HashMap<String, Any?>()
            for (key in json.keys()) {
                val value = json.get(key)
                if (value is Boolean || value is Number || value is String) {
                    map[key] = value
                }
            }
            map
        }.getOrDefault(emptyMap<String, Any?>())
        out["supportedRates"] = runCatching { engine.getSupportedSampleRates() }.getOrDefault("")
        out["supportedDepths"] = runCatching { engine.getSupportedBitDepths() }.getOrDefault("")
        return out
    }

    companion object {
        const val CHANNEL = "com.meidlinger.lain.usb_exclusive"
        const val EVENTS = "com.meidlinger.lain.usb_exclusive_events"
    }
}