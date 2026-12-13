package com.etducky.lamplight.data

private val SPACES = Regex("""\s+""")

/** What narrows the channel list in Live TV. The default shows everything. */
@DoNotMutate
data class ChannelFilter(val group: String? = null, val term: String = "", val favoritesOnly: Boolean = false)

/**
 * The channels to list in Live TV: those in the chosen group whose name has every word typed, in
 * any order and any case, and that are starred when only favorites are wanted. [groupOf] gives a
 * channel's group by its id. Channels from a media server have none, so they only show while no
 * group is chosen.
 */
fun channelsMatching(
    channels: List<Item>,
    filter: ChannelFilter,
    groupOf: (String) -> String?,
    isFavorite: (String) -> Boolean,
): List<Item> {
    // Nothing typed leaves one empty word, which every name contains.
    val words = filter.term.trim().split(SPACES)
    return channels.filter { channel ->
        (filter.group == null || groupOf(channel.id) == filter.group) &&
            (!filter.favoritesOnly || isFavorite(channel.id)) &&
            words.firstOrNull { !channel.name.contains(it, ignoreCase = true) } == null
    }
}

/**
 * What a starred channel is remembered by. A playlist channel is known by its address, because its
 * id is only its place in the playlist and moves when the playlist changes.
 */
fun favoriteKey(id: String, playlistAddress: String?): String = playlistAddress ?: id

/** Stars a channel, or takes the star off one that has it. */
fun toggleFavorite(favorites: Set<String>, key: String): Set<String> = if (key in favorites) favorites - key else favorites + key

/**
 * The channel a step away from the one playing, in the order Live TV last listed them. The list
 * wraps round at both ends. Null when the one playing is not in the list, or is the only one in it.
 */
fun neighbourChannel(lineup: List<String>, current: String, step: Int): String? {
    val at = lineup.indexOf(current)
    if (at < 0 || lineup.size < 2) return null
    return lineup[Math.floorMod(at + step, lineup.size)]
}
