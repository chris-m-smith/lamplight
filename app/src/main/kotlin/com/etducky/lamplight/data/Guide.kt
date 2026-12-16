package com.etducky.lamplight.data

import java.time.Duration
import java.time.Instant

/** One cell of a guide row. A null program is a stretch with no guide data. */
@DoNotMutate
data class GuideSlot(val program: Item?, val minutes: Int)

fun parseInstant(text: String?): Instant? = text?.let { runCatching { Instant.parse(it) }.getOrNull() }

private const val HALF_HOUR_SECONDS = 1800L

/**
 * Where the guide window starts: the half hour that is under way. Programs start on the hour and
 * the half hour, so the one that is on now is shown from its start and not as a sliver.
 */
fun guideWindowStart(now: Instant): Instant = Instant.ofEpochSecond(now.epochSecond / HALF_HOUR_SECONDS * HALF_HOUR_SECONDS)

/** A program placed in the guide window, in whole minutes from the window's start. */
private class Span(val program: Item, val from: Int, val to: Int)

/**
 * Lays a channel's programs out across the guide window, each where its times put it. A stretch
 * with no program gets an empty slot, wherever it falls, so a program is never drawn earlier than
 * it starts. Programs are taken in time order, one that overlaps the one before it starts where
 * that one ends, and the slots always add up to the full window so every row lines up.
 */
fun guideSlots(programs: List<Item>, windowStart: Instant, windowEnd: Instant): List<GuideSlot> {
    val total = minutesBetween(windowStart, windowEnd)
    var filled = 0
    val slots = programs.mapNotNull { span(it, windowStart, total) }.sortedBy { it.from }.flatMap { span ->
        val from = maxOf(span.from, filled)
        val shown = listOfNotNull(gap(from - filled), GuideSlot(span.program, span.to - from)).takeIf { span.to > from }.orEmpty()
        if (shown.isNotEmpty()) filled = span.to
        shown
    }
    return slots + listOfNotNull(gap(total - filled))
}

private fun gap(minutes: Int): GuideSlot? = GuideSlot(null, minutes).takeIf { minutes > 0 }

private fun span(program: Item, windowStart: Instant, total: Int): Span? {
    val start = parseInstant(program.startDate) ?: return null
    val end = parseInstant(program.endDate) ?: return null
    return Span(program, minuteIn(windowStart, start, total), minuteIn(windowStart, end, total))
}

/** How many minutes into the window a moment is, held to the window's edges. */
private fun minuteIn(windowStart: Instant, moment: Instant, total: Int): Int =
    minutesBetween(windowStart, moment).coerceIn(0, total)

private fun minutesBetween(start: Instant, end: Instant): Int = Duration.between(start, end).toMinutes().toInt()
