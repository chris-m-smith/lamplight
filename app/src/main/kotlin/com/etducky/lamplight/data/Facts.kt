package com.etducky.lamplight.data

import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.Locale

private const val DAY_LENGTH = 10
private const val YEAR_LENGTH = 4
private const val GENRES_SHOWN = 3
private const val FACT_GAP = "     "
private val DAY = DateTimeFormatter.ofPattern("MMM d, yyyy", Locale.ENGLISH)
private val ENDED = listOf("ended", "canceled", "cancelled")
private val RUNNING = listOf("continuing", "returning series", "in production")

/**
 * A date as people write it: Mar 5, 2021. Servers send a full moment, such as 2021-03-05T00:00:00Z.
 * Only the day is read, so the date does not move with the time zone. Null when there is no date.
 */
fun formatDay(date: String?): String? = try {
    LocalDate.parse(date.orEmpty().take(DAY_LENGTH)).format(DAY)
} catch (e: DateTimeParseException) {
    null
}

private fun yearOf(date: String?): Int? = date?.take(YEAR_LENGTH)?.toIntOrNull()

/**
 * The years a series ran: "2011 to 2019" once it has ended, "2011 to present" while it is still
 * being made, and the first year alone when the server does not say which.
 */
fun seriesYears(first: Int?, status: String?, endDate: String?): String? {
    val start = first ?: return null
    val state = status.orEmpty().lowercase()
    val last = yearOf(endDate).takeIf { state in ENDED }
    return when {
        last != null && last > start -> "$start to $last"
        state in RUNNING -> "$start to present"
        else -> start.toString()
    }
}

/** When a title came out. A series gives its years. Anything else gives the day it was released or aired, or the year alone. */
private val Item.released: String?
    get() = if (type == "Series") seriesYears(productionYear, status, endDate) else formatDay(premiereDate) ?: productionYear?.toString()

/** The audience score out of ten, to one decimal place. A score of nothing means the server has none. */
private val Item.score: String?
    get() = communityRating?.takeIf { it > 0 }?.let { "★ %.1f".format(Locale.ENGLISH, it) }

private val Item.genreLine: String?
    get() = genres.take(GENRES_SHOWN).joinToString(", ").ifEmpty { null }

/** The network a series is shown on. A film's studio says less, and is left out. */
private val Item.network: String?
    get() = studios.firstOrNull()?.name?.takeIf { it.isNotEmpty() && type == "Series" }

/**
 * What the player shows over a title when the controls come up: its age rating, its audience score
 * and who made it. An episode takes the rating and the studio from its series when it has none of its own.
 */
fun playingFacts(item: Item, series: Item?): String {
    val rating = item.officialRating.present() ?: series?.officialRating.present()
    val maker = item.studioName ?: series?.studioName
    return listOfNotNull(rating, item.score, maker).joinToString(FACT_GAP)
}

private fun String?.present(): String? = this?.takeIf { it.isNotEmpty() }

/** The first studio or network the server names. */
private val Item.studioName: String?
    get() = studios.firstOrNull { it.name.isNotEmpty() }?.name

/** Release or air date, rating, length, score, genres and network on one line, for under a title. */
val Item.facts: String
    get() = listOfNotNull(released, officialRating, runTimeTicks?.let(::formatRuntime), score, genreLine, network).joinToString(FACT_GAP)
