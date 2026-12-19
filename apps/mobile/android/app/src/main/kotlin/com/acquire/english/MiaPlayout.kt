package com.acquire.english

/** A bounded pre-roll for streamed mono PCM. All calls run on the audio thread. */
internal class MiaPlayout {
    private var waitingSince: Long? = null
    private var drainedAt: Long? = null
    private var running = false
    var targetMs = 140
        private set
    var gaps = 0
        private set
    var maxGapMs = 0L
        private set

    fun ready(now: Long, queuedMs: Int, drained: Boolean): Boolean {
        if (running && drained && queuedMs == 0) {
            drainedAt = now
            running = false
        }
        if (running) return true
        if (queuedMs == 0) return false
        if (waitingSince == null) {
            val gap = drainedAt?.let { now - it }
            // A gap is only a candidate: a normal pause between replies can
            // also leave the track empty. Don't charge a long silence.
            if (gap != null && gap in 16L..850L) {
                gaps++
                maxGapMs = maxOf(maxGapMs, gap)
                targetMs = minOf(260, targetMs + 60)
            } else if (gap != null && gap > 850) {
                targetMs = maxOf(140, targetMs - 20)
            }
            waitingSince = now
            drainedAt = null
        }
        // Hold even one large first packet briefly. Never strand a short tail.
        val waited = now - waitingSince!!
        if (waited < targetMs && (waited < 64 || queuedMs < targetMs)) return false
        waitingSince = null
        running = true
        return true
    }

    fun clear() {
        waitingSince = null
        drainedAt = null
        running = false
    }
}
