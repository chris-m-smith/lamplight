package com.etducky.lamplight.ui

import android.view.KeyEvent
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.nativeKeyCode
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.tv.material3.Border
import androidx.tv.material3.ClickableSurfaceDefaults
import androidx.tv.material3.LocalTextStyle
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Surface
import androidx.tv.material3.Text
import kotlinx.coroutines.launch

private val INSET = 10.dp
private const val SCROLL_STEP = 220f

/**
 * A description shortened to [maxLines]. When it does not fit, the remote can reach it and
 * select opens the whole text. A finger taps it. Text that fits is plain and cannot be reached.
 */
@Composable
fun Overview(
    text: String,
    maxLines: Int,
    modifier: Modifier = Modifier,
    title: String = "",
    color: Color = Color.Unspecified,
    style: TextStyle = LocalTextStyle.current,
) {
    var cut by remember(text) { mutableStateOf(false) }
    var reading by remember(text) { mutableStateOf(false) }
    val click = rememberClick { if (cut) reading = true }
    Surface(
        onClick = click,
        enabled = cut,
        modifier = modifier.offset(x = -INSET).tap(click),
        shape = ClickableSurfaceDefaults.shape(CARD_SHAPE),
        colors = overviewColors(),
        scale = ClickableSurfaceDefaults.scale(focusedScale = 1f),
        border = ClickableSurfaceDefaults.border(focusedBorder = Border(BorderStroke(2.dp, Lamp), shape = CARD_SHAPE)),
    ) {
        Column(Modifier.padding(horizontal = INSET, vertical = 4.dp)) {
            Text(text, maxLines = maxLines, overflow = TextOverflow.Ellipsis, color = color, style = style, onTextLayout = {
                if (it.hasVisualOverflow) cut = true
            })
            if (cut) Text("Read more", color = Lamp, style = MaterialTheme.typography.labelLarge)
        }
    }
    if (reading) FullOverview(title, text, onDismiss = { reading = false })
}

@Composable
private fun overviewColors() = ClickableSurfaceDefaults.colors(
    containerColor = Color.Transparent,
    contentColor = Paper,
    focusedContainerColor = Slate,
    focusedContentColor = Paper,
    disabledContainerColor = Color.Transparent,
    disabledContentColor = Paper,
)

/** The whole description. Up and down scroll it, and back or select closes it. */
@Composable
private fun FullOverview(title: String, text: String, onDismiss: () -> Unit) {
    Dialog(onDismissRequest = onDismiss) {
        Surface(Modifier.widthIn(max = 760.dp).heightIn(max = 460.dp), shape = CARD_SHAPE) {
            ScrollingText(title, text, onDismiss)
        }
    }
}

@Composable
private fun ScrollingText(title: String, text: String, onDismiss: () -> Unit) {
    val scroll = rememberScrollState()
    val scope = rememberCoroutineScope()
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    Column(
        modifier = Modifier
            .focusRequester(focus)
            .onPreviewKeyEvent { event ->
                val step = scrollStep(event.key.nativeKeyCode)
                val down = event.type == KeyEventType.KeyDown
                if (down && step != 0f) scope.launch { scroll.animateScrollBy(step) }
                if (down && closes(event.key.nativeKeyCode)) onDismiss()
                step != 0f
            }
            .focusable()
            .verticalScroll(scroll)
            .padding(28.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        if (title.isNotEmpty()) Text(title, style = MaterialTheme.typography.headlineSmall)
        Text(text, style = MaterialTheme.typography.bodyLarge)
    }
}

private fun scrollStep(code: Int): Float = when (code) {
    KeyEvent.KEYCODE_DPAD_DOWN -> SCROLL_STEP
    KeyEvent.KEYCODE_DPAD_UP -> -SCROLL_STEP
    else -> 0f
}

private fun closes(code: Int): Boolean =
    code == KeyEvent.KEYCODE_DPAD_CENTER || code == KeyEvent.KEYCODE_ENTER
