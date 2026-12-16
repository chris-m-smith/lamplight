package com.etducky.lamplight.data

import io.ktor.client.plugins.ResponseException
import java.io.IOException

private const val UNAUTHORIZED = 401

/**
 * What to say when a stream stops with an error. [status] is the answer the address gave when it
 * refused the request, or null when the failure was something else.
 */
fun playbackProblem(codeName: String, status: Int?, local: Boolean): String = when {
    status == null -> "Playback failed: $codeName"
    local -> "This channel's address answered with error $status. Free channels often go offline, or only play in their own country."
    else -> "The server answered with error $status when asked for the stream."
}

/** Turns a failure into a sentence that says what happened and what to check. */
fun friendlyMessage(error: Throwable): String = when {
    error is ResponseException && error.response.status.value == UNAUTHORIZED ->
        "The server did not accept that sign-in. Check the username and password."
    error is ResponseException -> "The server answered with error ${error.response.status.value}."
    error is AddressRefused -> "The address answered with error ${error.status}."
    error is IOException -> "Can't reach the server. Check the address and your network."
    else -> error.message ?: "Something went wrong."
}

/** A playlist or guide address that was reached and answered with an error, such as 404 for a file that is gone. */
class AddressRefused(val status: Int) : IOException("The address answered with error $status.")
