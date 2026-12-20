package com.etducky.lamplight.data

/** One press of Earlier or Later moves the sound this far against the picture. */
const val AUDIO_STEP_MS = 50

/** The furthest the sound can be moved either way. */
const val AUDIO_LIMIT_MS = 5000

/** The sound delay after [steps] presses, positive for later. It stays within the limit. */
fun nudged(delayMs: Int, steps: Int): Int = (delayMs + steps * AUDIO_STEP_MS).coerceIn(-AUDIO_LIMIT_MS, AUDIO_LIMIT_MS)

/** What the sound delay means, in words. */
fun timingLabel(delayMs: Int): String = when {
    delayMs > 0 -> "Sound $delayMs ms later"
    delayMs < 0 -> "Sound ${-delayMs} ms earlier"
    else -> "Sound as recorded"
}

/**
 * The time the picture follows, from the time of the sound being heard. The player shows each
 * picture when this time reaches it, so moving it ahead by the delay puts the sound behind the picture
 * by the same amount. It never goes below zero.
 */
fun shiftedClockUs(positionUs: Long, delayMs: Int): Long = maxOf(0L, positionUs + delayMs * 1000L)
