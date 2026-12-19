package com.acquire.english

// Compile with MiaPlayout.kt. This deterministic check uses no device audio.
fun main() {
    val playout = MiaPlayout()
    check(!playout.ready(0, 20, false))
    check(!playout.ready(120, 20, false))
    check(playout.ready(144, 20, false)) // short final packet
    check(playout.ready(164, 160, true)) // data available, no added pause
    check(!playout.ready(324, 0, true))
    check(!playout.ready(390, 40, true))
    check(playout.gaps == 1 && playout.targetMs == 200)
    check(playout.ready(460, 200, true))
    check(!playout.ready(660, 0, true))
    check(!playout.ready(710, 10, true))
    check(playout.targetMs == 260)
    playout.clear()
    check(!playout.ready(2000, 0, false))
    check(!playout.ready(2010, 300, false))
    check(playout.ready(2074, 300, false))
    check(!playout.ready(2380, 0, true))
    check(!playout.ready(4000, 10, true))
    check(playout.gaps == 2 && playout.targetMs == 240)

    // 40 ms packets with periodic network stalls, replaying the same 4 s.
    fun simulate(buffer: MiaPlayout?): Pair<Int, Int> {
        var queued = 0
        var gaps = 0
        var first = -1
        var playing = false
        var consumed = 0
        var packet = 0
        for (now in 0..5000 step 8) {
            while (packet < 100 && now >= packet * 40 + (if (packet % 10 == 5) 96 else 0)) {
                queued += 40
                packet++
            }
            if (queued == 0 && playing && consumed < 4000) gaps++
            playing = (buffer?.ready(now.toLong(), queued, queued == 0) ?: true) && queued > 0
            if (playing) {
                if (first < 0) first = now
                queued -= 8
                consumed += 8
            }
        }
        check(consumed == 4000)
        return Pair(gaps, first)
    }
    val old = simulate(null)
    val buffered = simulate(MiaPlayout())
    println("gaps / startup ms: unbuffered=$old buffered=$buffered")
    check(buffered.first < old.first && buffered.second <= 144)
}
