package com.etducky.lamplight.player

import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.AspectRatioFrameLayout

/**
 * How the picture is fitted to the screen. [zoom] enlarges the picture from its centre, which is
 * what removes black bars that are part of the video itself and so cannot be fitted away.
 */
@OptIn(UnstableApi::class)
enum class PictureFit(val label: String, val mode: Int, val zoom: Float = 1f) {
    ORIGINAL("Original", AspectRatioFrameLayout.RESIZE_MODE_FIT),
    FILL("Fill the screen, cropping the edges", AspectRatioFrameLayout.RESIZE_MODE_ZOOM),
    STRETCH("Stretch to the screen", AspectRatioFrameLayout.RESIZE_MODE_FILL),
    ZOOM_SMALL("Zoom 115%", AspectRatioFrameLayout.RESIZE_MODE_FIT, zoom = 1.15f),
    ZOOM_MEDIUM("Zoom 133%", AspectRatioFrameLayout.RESIZE_MODE_FIT, zoom = 1.33f),
    ZOOM_LARGE("Zoom 150%", AspectRatioFrameLayout.RESIZE_MODE_FIT, zoom = 1.5f),
}
