package com.meidlinger.lain

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Auto-detects external USB DACs / dongles and exposes their capabilities to
 * Dart. It only observes and reports; Android still owns the actual audio
 * routing, so the normal (non-DAC) playback path is never altered here.
 */
class UsbDacController(private val context: Context) {
    private val usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var eventSink: EventChannel.EventSink? = null
    private var registered = false
    private var requestedDeviceId: Int? = null

    private val permissionAction = "com.meidlinger.lain.USB_PERMISSION"
    private val handler = Handler(Looper.getMainLooper())

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) {
            when (intent.action) {
                UsbManager.ACTION_USB_DEVICE_ATTACHED -> {
                    requestedDeviceId = null
                    emit("attached")
                    // Ask as soon as the DAC is plugged in. Fall back to the
                    // periodic check below if the device list is not ready yet.
                    val device = deviceFromIntent(intent) ?: usbAudioDevice()
                    requestPermission(device)
                }
                UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                    requestedDeviceId = null
                    emit("detached")
                }
                permissionAction -> {
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    emit(if (granted) "permission_granted" else "permission_denied")
                }
            }
        }
    }

    /**
     * OEMs do not always deliver USB attach broadcasts to background receivers.
     * Poll cheaply while the app process is alive, and request access once per
     * attached device so the system dialog shows up without visiting the page.
     */
    private val permissionCheck = object : Runnable {
        override fun run() {
            if (!registered) return
            val device = usbAudioDevice()
            if (device == null) {
                requestedDeviceId = null
            } else if (!usbManager.hasPermission(device) && requestedDeviceId != device.deviceId) {
                requestPermission(device)
            }
            handler.postDelayed(this, 1200)
        }
    }

    fun register(messenger: io.flutter.plugin.common.BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getDacInfo" -> result.success(buildInfo())
                "requestPermission" -> {
                    // Manual tap always re-asks, even after a previous denial.
                    requestPermission(force = true)
                    result.success(true)
                }
                "getVolume" -> result.success(readVolume())
                "setVolume" -> {
                    val v = (call.argument<Double>("value") ?: 1.0).coerceIn(0.0, 1.0)
                    val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    audioManager.setStreamVolume(
                        AudioManager.STREAM_MUSIC,
                        Math.round(v * max).toInt(),
                        0
                    )
                    result.success(readVolume())
                }
                else -> result.notImplemented()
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

        val filter = IntentFilter().apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
            addAction(permissionAction)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(receiver, filter)
        }
        registered = true
        // Wait until the activity is resumed before asking for permission.
        handler.postDelayed(permissionCheck, 800)
    }

    fun unregister() {
        if (!registered) return
        registered = false
        handler.removeCallbacks(permissionCheck)
        try {
            context.unregisterReceiver(receiver)
        } catch (_: Exception) {
        }
        eventSink = null
    }

    private fun emit(type: String) {
        eventSink?.success(mapOf("type" to type, "info" to buildInfo()))
    }

    private fun isUsbAudio(info: AudioDeviceInfo): Boolean =
        info.type == AudioDeviceInfo.TYPE_USB_DEVICE ||
            info.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
            info.type == AudioDeviceInfo.TYPE_USB_ACCESSORY

    private fun deviceFromIntent(intent: Intent): UsbDevice? {
        return try {
            if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun usbAudioDevice(): UsbDevice? {
        for (device in usbManager.deviceList.values) {
            if (device.deviceClass == UsbConstants.USB_CLASS_AUDIO) return device
            for (i in 0 until device.interfaceCount) {
                if (device.getInterface(i).interfaceClass == UsbConstants.USB_CLASS_AUDIO) {
                    return device
                }
            }
        }
        return null
    }

    private fun buildInfo(): Map<String, Any?> {
        val device = usbAudioDevice()
        val outputs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val usbOut = outputs.firstOrNull { isUsbAudio(it) }
        val rates = usbOut?.sampleRates?.toList() ?: emptyList<Int>()
        val channels = usbOut?.channelCounts?.toList() ?: emptyList<Int>()
        val currentRate = try {
            audioManager.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)?.toIntOrNull()
        } catch (_: Exception) {
            null
        }
        return mapOf(
            "connected" to (device != null || usbOut != null),
            "name" to (usbOut?.productName?.toString() ?: device?.productName ?: ""),
            "manufacturer" to (device?.manufacturerName ?: ""),
            "productName" to (device?.productName ?: ""),
            "vendorId" to (device?.vendorId ?: 0),
            "productId" to (device?.productId ?: 0),
            "sampleRates" to rates,
            "channelCounts" to channels,
            "currentRate" to currentRate,
            "hasPermission" to (device != null && usbManager.hasPermission(device)),
        )
    }

    private fun readVolume(): Map<String, Any?> {
        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        val cur = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
        val value = if (max > 0) cur.toDouble() / max else 0.0
        val db = if (value > 0) 20 * Math.log10(value) else -96.0
        return mapOf("value" to value, "db" to db, "max" to max, "current" to cur)
    }

    private fun requestPermission(
        device: UsbDevice? = usbAudioDevice(),
        force: Boolean = false
    ) {
        if (device == null) return
        if (usbManager.hasPermission(device)) {
            requestedDeviceId = device.deviceId
            emit("permission_granted")
            return
        }
        if (!force && requestedDeviceId == device.deviceId) return
        requestedDeviceId = device.deviceId
        val flags = if (Build.VERSION.SDK_INT >= 31) {
            PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val intent = Intent(permissionAction).setPackage(context.packageName)
        val pending = PendingIntent.getBroadcast(context, 0, intent, flags)
        usbManager.requestPermission(device, pending)
    }

    companion object {
        const val CHANNEL = "com.meidlinger.lain.usb_dac"
        const val EVENTS = "com.meidlinger.lain.usb_dac_events"
    }
}
