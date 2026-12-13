package com.acquire.english

import android.media.AudioAttributes
import android.media.SoundPool
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Decode each short, locally synthesized cue once. Music stays on the media player. */
internal class BattleSounds(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.acquire.english/battle_sounds")
    private var pool: SoundPool? = null
    private val ids = mutableMapOf<String, Int>()
    private val ready = mutableSetOf<Int>()

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "prepare" -> {
                        val files = call.argument<Map<String, String>>("files").orEmpty()
                        reset()
                        val player = SoundPool.Builder()
                            .setMaxStreams(8)
                            .setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_GAME)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                    .build()
                            ).build()
                        pool = player
                        player.setOnLoadCompleteListener { source, id, status ->
                            if (source === pool && status == 0) ready.add(id)
                        }
                        files.forEach { (key, path) -> ids[key] = player.load(path, 1) }
                        result.success(true)
                    }
                    "play" -> {
                        val key = call.argument<String>("key").orEmpty()
                        val volume = (call.argument<Double>("volume") ?: 0.5).toFloat().coerceIn(0f, 1f)
                        val id = ids[key]
                        val priority = if (key == "shot" || key == "hit") 1 else 2
                        result.success(id != null && id in ready &&
                            (pool?.play(id, volume, volume, priority, 0, 1f) ?: 0) != 0)
                    }
                    "release" -> {
                        reset()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("battle_audio", e.message, null)
            }
        }
    }

    private fun reset() {
        pool?.release()
        pool = null
        ids.clear()
        ready.clear()
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        reset()
    }
}
