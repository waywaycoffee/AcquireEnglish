package com.acquire.english

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AudioEffect
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.ArrayDeque
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.sqrt

/** In-memory mono s16le. One serial audio thread owns capture, output, routing and teardown. */
internal class MiaPcmAudio(private val context: Context, messenger: BinaryMessenger) {
    private companion object {
        const val MIC_RATE = 16000
        const val MIC_BYTES = MIC_RATE * 2 * 40 / 1000
        const val OUT_RATE = 24000
        const val BYTES_PER_MS = OUT_RATE * 2 / 1000
        const val WINDOW_BYTES = OUT_RATE * 2 * 20 / 1000
        const val MAX_QUEUED = OUT_RATE * 2 * 30
        val methods = setOf("start", "play", "clear", "stop")
    }

    private val channel = MethodChannel(messenger, "acquire/mia_pcm")
    private val main = Handler(Looper.getMainLooper())
    private val audioThread = lazy {
        val thread = HandlerThread("MiaPcm", Process.THREAD_PRIORITY_AUDIO)
        thread.start()
        Handler(thread.looper)
    }
    private val audio by audioThread
    @Volatile private var foreground = false
    @Volatile private var disposed = false
    @Volatile private var session: Session? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val bytes = call.arguments as? ByteArray
            if (call.method !in methods) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (call.method == "play" && (bytes == null || bytes.size % 2 != 0)) {
                result.error("bad_pcm", "bad_pcm", null)
                return@setMethodCallHandler
            }
            if (call.method != "start" && !audioThread.isInitialized()) {
                result.success(null)
                return@setMethodCallHandler
            }
            audio.post {
                val failure = try {
                    when (call.method) {
                        "start" -> start()
                        "stop" -> close()
                        "clear" -> session?.clear()
                        "play" -> session?.enqueue(bytes!!)
                    }
                    null
                } catch (_: SecurityException) {
                    "permission_denied"
                } catch (_: Exception) {
                    if (call.method == "start") "audio_start" else "audio_output"
                }
                if (failure != null) close()
                main.post {
                    if (failure == null) result.success(null)
                    else result.error(failure, failure, null)
                }
            }
        }
    }

    fun onStart() { foreground = true }

    fun onStop() {
        foreground = false
        if (audioThread.isInitialized()) audio.post { close("background") }
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        foreground = false
        channel.setMethodCallHandler(null)
        if (audioThread.isInitialized()) audio.post {
            close()
            audio.looper.quitSafely()
        }
    }

    private fun start() {
        check(foreground && !disposed)
        if (session != null) return
        if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            throw SecurityException()
        }
        val next = Session()
        session = next
        next.begin()
    }

    private fun close(reason: String? = null) {
        val old = session ?: return
        session = null
        old.release()
        main.post {
            if (!disposed && session == null) {
                channel.invokeMethod("level", 0.0)
                if (reason != null) channel.invokeMethod("error", reason)
            }
        }
    }

    private data class Window(val endFrame: Long, val level: Double)

    private inner class Session : Runnable {
        private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        private val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            .setAudioAttributes(attributes)
            .setOnAudioFocusChangeListener({ change ->
                if (change < 0 && session === this) close("audio_focus")
            }, audio)
            .build()
        private val route = CallRoute(manager)
        private var input: AudioRecord? = null
        private var output: AudioTrack? = null
        private val effects = mutableListOf<AudioEffect>()
        private var mic = ByteArray(MIC_BYTES)
        private var used = 0
        private val pendingMic = AtomicInteger()
        private val queue = ArrayDeque<ByteArray>()
        private var offset = 0
        private var queued = 0
        private val levels = ArrayDeque<Window>()
        private val playout = MiaPlayout()
        private var interrupts = 0
        private var micDrops = 0
        private var written = 0L
        private var nextMeter = 0L
        private var silent = true
        @Volatile private var generation = 0

        @SuppressLint("MissingPermission")
        fun begin() {
            check(manager.requestAudioFocus(focus) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
            route.open(audio)
            val monoIn = AudioFormat.CHANNEL_IN_MONO
            val monoOut = AudioFormat.CHANNEL_OUT_MONO
            val pcm = AudioFormat.ENCODING_PCM_16BIT
            val minIn = AudioRecord.getMinBufferSize(MIC_RATE, monoIn, pcm)
            val minOut = AudioTrack.getMinBufferSize(OUT_RATE, monoOut, pcm)
            check(minIn > 0 && minOut > 0)
            val recorder = AudioRecord.Builder()
                .setAudioSource(MediaRecorder.AudioSource.VOICE_COMMUNICATION)
                .setAudioFormat(AudioFormat.Builder().setSampleRate(MIC_RATE)
                    .setChannelMask(monoIn).setEncoding(pcm).build())
                .setBufferSizeInBytes(maxOf(minIn, MIC_BYTES * 4))
                .build()
            input = recorder
            check(recorder.state == AudioRecord.STATE_INITIALIZED)
            // Some devices already enable these effects for VOICE_COMMUNICATION.
            effect { AcousticEchoCanceler.create(recorder.audioSessionId) }
            effect { NoiseSuppressor.create(recorder.audioSessionId) }
            val track = AudioTrack.Builder()
                .setAudioAttributes(attributes)
                .setAudioFormat(AudioFormat.Builder().setSampleRate(OUT_RATE)
                    .setChannelMask(monoOut).setEncoding(pcm).build())
                .setBufferSizeInBytes(maxOf(minOut, WINDOW_BYTES * 8))
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()
            output = track
            check(track.state == AudioTrack.STATE_INITIALIZED)
            if (Build.VERSION.SDK_INT >= 31) {
                runCatching { track.setStartThresholdInFrames(WINDOW_BYTES / 2) }
            }
            check(foreground && !disposed)
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            audio.post(this)
        }

        private fun effect(create: () -> AudioEffect?) {
            runCatching {
                create()?.let {
                    effects.add(it)
                    if (!it.enabled) it.setEnabled(true)
                }
            }
        }

        fun enqueue(bytes: ByteArray) {
            if (bytes.isEmpty()) return
            if (bytes.size > MAX_QUEUED - queued) {
                close("playback_overflow")
                return
            }
            queue.addLast(bytes)
            queued += bytes.size
        }

        // Never block the command queue on a read/write. clear() can interrupt
        // a long buffered answer before the next short block reaches the DAC.
        override fun run() {
            if (session !== this) return
            if (!foreground || disposed) {
                close("background")
                return
            }
            try {
                capture(input!!)
                render(output!!)
                audio.postDelayed(this, 8L)
            } catch (_: Exception) {
                close("audio_io")
            }
        }

        private fun capture(recorder: AudioRecord) {
            repeat(4) {
                val n = recorder.read(mic, used, MIC_BYTES - used, AudioRecord.READ_NON_BLOCKING)
                check(n >= 0)
                if (n == 0) return
                used += n
                if (used == MIC_BYTES) {
                    used = 0
                    // Bound stale speech when Flutter's main thread is stalled.
                    if (pendingMic.get() < 4) {
                        pendingMic.incrementAndGet()
                        val packet = mic
                        mic = ByteArray(MIC_BYTES)
                        main.post {
                            pendingMic.decrementAndGet()
                            if (foreground && session === this) channel.invokeMethod("mic", packet)
                        }
                    } else {
                        micDrops++
                    }
                }
            }
        }

        private fun render(track: AudioTrack) {
            val now = SystemClock.uptimeMillis()
            val played = track.playbackHeadPosition.toLong() and 0xffffffffL
            val drained = written > 0 && played == written
            val before = playout.gaps
            val ready = playout.ready(now, (queued + BYTES_PER_MS - 1) / BYTES_PER_MS, drained)
            if (before != playout.gaps) {
                android.util.Log.i("MiaPlayout", "gapCandidates=${playout.gaps} maxMs=${playout.maxGapMs} targetMs=${playout.targetMs}")
            }
            var budget = if (ready) WINDOW_BYTES * 8 else 0
            while (budget > 0 && queue.isNotEmpty()) {
                val bytes = queue.getFirst()
                val count = minOf(WINDOW_BYTES, bytes.size - offset, budget)
                val n = track.write(bytes, offset, count, AudioTrack.WRITE_NON_BLOCKING)
                check(n >= 0 && n % 2 == 0)
                if (n == 0) break
                written += n / 2
                levels.addLast(Window(written, rms(bytes, offset, n)))
                offset += n
                queued -= n
                budget -= n
                if (offset == bytes.size) {
                    queue.removeFirst()
                    offset = 0
                }
            }
            if (written > 0 && ready && track.playState != AudioTrack.PLAYSTATE_PLAYING) track.play()
            // The server can stream ahead. Drive the mouth from the playback
            // head, never from network arrival or the AudioTrack write cursor.
            if (now < nextMeter || levels.isEmpty()) return
            nextMeter = now + 20
            val head = track.playbackHeadPosition.toLong() and 0xffffffffL
            // Some devices report the old head briefly after pause/flush.
            if (head == 0L || head > written) return
            while (levels.isNotEmpty() && levels.getFirst().endFrame <= head) levels.removeFirst()
            level(levels.peekFirst()?.level ?: 0.0)
        }

        private fun rms(data: ByteArray, start: Int, count: Int): Double {
            var sum = 0.0
            var i = start
            while (i < start + count) {
                val sample = (data[i].toInt() and 255) or (data[i + 1].toInt() shl 8)
                sum += sample.toDouble() * sample
                i += 2
            }
            val value = sqrt(sum / (count / 2)) / 6500.0
            return if (value < 0.01) 0.0 else value.coerceAtMost(1.0)
        }

        private fun level(value: Double, force: Boolean = false) {
            if (!force && silent && value == 0.0) return
            silent = value == 0.0
            val epoch = generation
            main.post {
                if (session === this && epoch == generation) channel.invokeMethod("level", value)
            }
        }

        fun clear() {
            if (queued > 0 || levels.isNotEmpty()) interrupts++
            playout.clear()
            generation++
            queue.clear()
            levels.clear()
            offset = 0
            queued = 0
            written = 0
            nextMeter = 0
            output?.let {
                if (it.playState == AudioTrack.PLAYSTATE_PLAYING) it.pause()
                it.flush()
            }
            level(0.0, force = true)
        }

        fun release() {
            audio.removeCallbacks(this)
            runCatching { input?.stop() }
            android.util.Log.i("MiaPlayout", "gapCandidates=${playout.gaps} maxMs=${playout.maxGapMs} interrupts=$interrupts micDrops=$micDrops underruns=${output?.underrunCount}")
            runCatching { clear() }
            effects.forEach { runCatching { it.release() } }
            runCatching { input?.release() }
            runCatching { output?.release() }
            route.restore()
            runCatching { manager.abandonAudioFocusRequest(focus) }
        }
    }

    /** Prefer an attached headset. Speaker only when no call-capable headset is available. */
    @Suppress("DEPRECATION")
    private class CallRoute(private val manager: AudioManager) : AudioDeviceCallback() {
        private var oldMode = AudioManager.MODE_NORMAL
        private var oldSpeaker = false
        private var oldSco = false
        private var startedSco = false
        private var selectedId: Int? = null
        private var active = false

        fun open(handler: Handler) {
            oldMode = manager.mode
            check(oldMode != AudioManager.MODE_IN_CALL)
            if (Build.VERSION.SDK_INT < 31) {
                oldSpeaker = manager.isSpeakerphoneOn
                oldSco = manager.isBluetoothScoOn
            }
            active = true
            manager.mode = AudioManager.MODE_IN_COMMUNICATION
            manager.registerAudioDeviceCallback(this, handler)
            switchDevice()
        }

        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) = update()
        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) = update()

        private fun update() {
            if (active) runCatching { switchDevice() }
        }

        private fun isWired(device: AudioDeviceInfo): Boolean = when (device.type) {
            AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_USB_HEADSET, AudioDeviceInfo.TYPE_USB_DEVICE -> true
            else -> false
        }

        private fun switchDevice() {
            if (Build.VERSION.SDK_INT >= 31) {
                val devices = manager.availableCommunicationDevices
                val target = devices.firstOrNull(::isWired)
                    ?: devices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                            it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                            it.type == AudioDeviceInfo.TYPE_HEARING_AID
                    }
                    ?: devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
                    ?: return
                if (selectedId == target.id) return
                if (manager.setCommunicationDevice(target)) {
                    selectedId = target.id
                } else if (selectedId != null) {
                    manager.clearCommunicationDevice()
                    selectedId = null
                }
                return
            }
            val devices = manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            val wired = devices.any(::isWired)
            val bluetooth = !wired && devices.any { it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO }
            manager.isSpeakerphoneOn = !wired && !bluetooth
            if (bluetooth && !startedSco && !oldSco) {
                manager.startBluetoothSco()
                startedSco = true
                manager.isBluetoothScoOn = true
            } else if (!bluetooth && startedSco) {
                stopSco()
            }
        }

        private fun stopSco() {
            runCatching { manager.stopBluetoothSco() }
            runCatching { manager.isBluetoothScoOn = oldSco }
            startedSco = false
        }

        fun restore() {
            if (!active) return
            active = false
            runCatching { manager.unregisterAudioDeviceCallback(this) }
            if (Build.VERSION.SDK_INT >= 31) {
                // Release our request so Android restores its prior policy and
                // does not pin this app to a disconnected communication device.
                if (selectedId != null) runCatching { manager.clearCommunicationDevice() }
            } else {
                if (startedSco) stopSco()
                runCatching { manager.isSpeakerphoneOn = oldSpeaker }
            }
            runCatching {
                if (manager.mode == AudioManager.MODE_IN_COMMUNICATION) manager.mode = oldMode
            }
        }
    }
}
