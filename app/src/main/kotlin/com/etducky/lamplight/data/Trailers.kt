package com.etducky.lamplight.data

/** What the Trailer button does: play a trailer the server holds, or hand a web address to the device. */
@DoNotMutate
data class TrailerAction(val playItemId: String? = null, val openUrl: String? = null)

/** The first trailer address that is an ordinary web address. Servers sometimes list entries that are not. */
val Item.webTrailer: String?
    get() = remoteTrailers.map { it.url.trim() }.firstOrNull { it.startsWith("https://") || it.startsWith("http://") }

/** Whether the title's page should offer a trailer at all. */
val Item.hasTrailer: Boolean get() = localTrailerCount > 0 || webTrailer != null

/**
 * A trailer file on the server is preferred, because it plays inside the app. [local] is what the
 * server returned for the title's own trailer files, which is empty when it has none or the
 * request failed. Null means there is nothing to play after all.
 */
fun trailerAction(item: Item, local: List<Item>): TrailerAction? {
    val onServer = local.firstOrNull { it.id.isNotEmpty() }
    if (onServer != null) return TrailerAction(playItemId = onServer.id)
    return item.webTrailer?.let { TrailerAction(openUrl = it) }
}
