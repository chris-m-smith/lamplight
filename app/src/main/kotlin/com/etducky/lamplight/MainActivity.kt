package com.etducky.lamplight

import android.app.UiModeManager
import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import android.view.ContextThemeWrapper
import android.view.KeyEvent
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.media3.ui.PlayerView
import com.etducky.lamplight.player.LocalVideoStage
import com.etducky.lamplight.player.VideoStage
import com.etducky.lamplight.ui.AppNav
import com.etducky.lamplight.ui.AppTheme
import com.etducky.lamplight.ui.LocalIsTv
import com.etducky.lamplight.ui.fitScale


class MainActivity : ComponentActivity() {
    private var stage: VideoStage? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val isTv = isTelevision()
        if (!isTv) hideSystemBars()
        val video = PlayerView(ContextThemeWrapper(this, R.style.PlayerControls))
        val front = ComposeView(this)
        val stage = VideoStage(video, front).also { this.stage = it }
        setContentView(FrameLayout(this).apply { addView(video); addView(front) })
        front.setContent {
            CompositionLocalProvider(LocalVideoStage provides stage, LocalIsTv provides isTv) {
                FitToScreen(isTv) { AppTheme(videoShowing = stage.showing) { AppNav() } }
            }
        }
    }

    /** In kiosk mode the app is the home app, so the remote's Home button arrives here. It goes to the first screen. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.hasCategory(Intent.CATEGORY_HOME)) (application as LamplightApp).homePresses++
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean =
        stage?.onKey(event) == true || super.dispatchKeyEvent(event)

    private fun isTelevision(): Boolean {
        val mode = getSystemService(UiModeManager::class.java)?.currentModeType
        return mode == Configuration.UI_MODE_TYPE_TELEVISION || DeviceModes.isFireTv(this)
    }

    /** A tablet or phone shows the app full screen. The bars come back for a moment on a swipe from the edge. */
    private fun hideSystemBars() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        WindowInsetsControllerCompat(window, window.decorView).apply {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
    }
}

/**
 * On a touch screen shorter than the television layout, everything is drawn smaller by the same
 * amount so whole screens still fit. Content also moves up out of the way of the keyboard.
 */
@Composable
private fun FitToScreen(isTv: Boolean, content: @Composable () -> Unit) {
    val density = LocalDensity.current
    val scale = fitScale(isTv, LocalConfiguration.current.screenHeightDp)
    CompositionLocalProvider(LocalDensity provides Density(density.density * scale, density.fontScale)) {
        Box(if (isTv) Modifier.fillMaxSize() else Modifier.fillMaxSize().imePadding()) { content() }
    }
}
