package com.meidlinger.lain

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.os.Build

/**
 * Android side of the fixed mix playback mode.
 *
 * Mix means "no audio focus request": every app keeps playing, Lain is never
 * handed an exclusive route that pauses other players, and no other app can
 * ask the system to duck us through a focus event. The class only keeps the
 * noisy receiver (headphones unplugged).
 */
class AudioFocusController(
    private val context: Context,
    private val onNoisy: () -> Unit,
) {
    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                onNoisy()
            }
        }
    }
    private var noisyRegistered = false

    fun request(): Boolean {
        // Drop anything a previous request registered, then stay in mix by
        // simply not asking Android for focus.
        abandon()
        registerNoisy()
        return true
    }

    fun abandon() {
        unregisterNoisy()
    }

    private fun registerNoisy() {
        if (noisyRegistered) return
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(
                noisyReceiver,
                filter,
                Context.RECEIVER_NOT_EXPORTED,
            )
        } else {
            context.registerReceiver(noisyReceiver, filter)
        }
        noisyRegistered = true
    }

    private fun unregisterNoisy() {
        if (!noisyRegistered) return
        try {
            context.unregisterReceiver(noisyReceiver)
        } catch (_: Exception) {
        }
        noisyRegistered = false
    }
}
