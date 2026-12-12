package com.etducky.lamplight.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged

/**
 * Remembers which element of a screen had focus, so coming Back to the screen puts the remote
 * where you left it. [pending] is true only until that element has taken focus again.
 */
class FocusMemory(var key: String? = null) {
    var pending: Boolean = key != null

    /** True when the screen is being come back to, so focus belongs where it was left. */
    val restored: Boolean = key != null

    /** True once the screen's starting element has taken focus for the first time. */
    var started: Boolean = false
}

private val FocusMemorySaver = Saver<FocusMemory, String>(save = { it.key }, restore = { FocusMemory(it) })

val LocalFocusMemory = compositionLocalOf { FocusMemory() }

/** Gives [content] its own focus memory, kept for as long as the screen stays on the back stack. */
@Composable
fun RememberFocus(content: @Composable () -> Unit) {
    val memory = rememberSaveable(saver = FocusMemorySaver) { FocusMemory() }
    CompositionLocalProvider(LocalFocusMemory provides memory, content = content)
}

/** For dialogs and overlays: focus inside starts fresh instead of following the screen underneath. */
@Composable
fun FreshFocus(content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalFocusMemory provides remember { FocusMemory() }, content = content)
}

/** Marks an element as a place focus can return to. [key] must be unique on its screen. */
@Composable
fun Modifier.focusKey(key: String): Modifier {
    val memory = LocalFocusMemory.current
    val requester = remember { FocusRequester() }
    LaunchedEffect(key) {
        if (memory.pending && memory.key == key) {
            memory.pending = false
            runCatching { requester.requestFocus() }
        }
    }
    return focusRequester(requester).onFocusChanged { if (it.isFocused) memory.key = key }
}

/**
 * Where focus starts the first time a screen opens. Ignored when there is a remembered place.
 * On a newly opened screen the first of these always takes focus, even when the device has already
 * put focus on whatever sat nearest to the button pressed on the screen before.
 */
@Composable
fun Modifier.initialFocus(): Modifier {
    val memory = LocalFocusMemory.current
    val requester = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        if (!memory.restored && (memory.key == null || !memory.started)) {
            memory.started = true
            runCatching { requester.requestFocus() }
        }
    }
    return focusRequester(requester)
}
