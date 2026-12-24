package com.etducky.lamplight.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import com.etducky.lamplight.data.friendlyMessage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

private const val SKELETON_ROWS = 2
private const val SKELETON_CARDS = 6

sealed interface Load<out T> {
    data object Loading : Load<Nothing>
    data class Ready<T>(val value: T) : Load<T>
    data class Failed(val message: String, val retry: () -> Unit) : Load<Nothing>
}

/** What each screen last showed, so going Back draws at once and refreshes underneath. */
class ScreenCache {
    private val values = HashMap<String, Any>()

    @Suppress("UNCHECKED_CAST")
    fun <T> get(key: String?): T? = key?.let { values[it] } as T?

    fun put(key: String?, value: Any?) {
        if (key != null && value != null) values[key] = value
    }

    /** Seeds a screen with what is already known, without replacing a fuller copy. */
    fun putIfAbsent(key: String, value: Any) {
        values.putIfAbsent(key, value)
    }

    /** Drops what was kept under the keys that match, so those screens load afresh. */
    fun forget(matches: (String) -> Boolean) {
        values.keys.removeAll(matches)
    }

    fun clear() = values.clear()
}

/**
 * Runs [block] when the screen opens, when a key changes, and when the user asks to try again.
 * With a [cacheKey] the previous result is shown straight away while the new one loads.
 */
@Composable
fun <T> rememberLoad(vararg keys: Any?, cacheKey: String? = null, block: suspend () -> T): State<Load<T>> {
    val cache = app().screenCache
    var attempt by remember { mutableIntStateOf(0) }
    val cached = remember(cacheKey) { cache.get<T>(cacheKey) }
    val initial: Load<T> = if (cached != null) Load.Ready(cached) else Load.Loading
    return produceState(initial, attempt, *keys) {
        val result = runLoad(block, retry = { attempt++ })
        cache.put(cacheKey, (result as? Load.Ready)?.value)
        // A failed refresh keeps showing what was there before.
        if (result is Load.Ready || cached == null) value = result
    }
}

private suspend fun <T> runLoad(block: suspend () -> T, retry: () -> Unit): Load<T> = try {
    Load.Ready(block())
} catch (e: CancellationException) {
    throw e
} catch (e: Exception) {
    Load.Failed(friendlyMessage(e), retry)
}

@Composable
fun <T> LoadView(load: Load<T>, content: @Composable (T) -> Unit) {
    when (load) {
        is Load.Ready -> content(load.value)
        is Load.Failed -> ErrorView(load)
        Load.Loading -> Skeleton()
    }
}

/** Says what went wrong and offers the one thing that can fix it from the sofa. */
@Composable
private fun ErrorView(failure: Load.Failed) {
    Column(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(20.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(failure.message, textAlign = TextAlign.Center, modifier = Modifier.widthIn(max = 520.dp))
        FreshFocus { PillButton(onClick = failure.retry, modifier = Modifier.initialFocus()) { Text("Try again") } }
    }
}

@Composable
fun Message(text: String) {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Text(text, color = Mist, textAlign = TextAlign.Center, modifier = Modifier.widthIn(max = 520.dp))
    }
}

/** Still outlines of the cards that are about to arrive. Nothing spins. */
@Composable
fun Skeleton() {
    Column(Modifier.fillMaxSize().padding(SCREEN_PADDING), verticalArrangement = Arrangement.spacedBy(32.dp, Alignment.Bottom)) {
        repeat(SKELETON_ROWS) {
            Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                repeat(SKELETON_CARDS) { Box(Modifier.size(POSTER_WIDTH, POSTER_WIDTH).background(Slate, CARD_SHAPE)) }
            }
        }
    }
}

/** Launches a request from a button press and routes failures to [onError] so they cannot crash the app. */
fun CoroutineScope.launchSafely(onError: (String) -> Unit = {}, block: suspend () -> Unit): Job = launch {
    try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        onError(friendlyMessage(e))
    }
}
