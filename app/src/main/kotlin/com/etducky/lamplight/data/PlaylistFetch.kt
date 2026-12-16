package com.etducky.lamplight.data

import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL

private const val CONNECT_TIMEOUT_MS = 15_000
private const val READ_TIMEOUT_MS = 30_000
private val OK_RANGE = 200..299

/** Opens a playlist or guide address for reading. */
fun openPlaylistAddress(url: String): InputStream {
    val connection = URL(url.trim()).openConnection() as HttpURLConnection
    connection.connectTimeout = CONNECT_TIMEOUT_MS
    connection.readTimeout = READ_TIMEOUT_MS
    connection.setRequestProperty("User-Agent", "Lamplight")
    // An address that answers with an error is reported as that, not as a server that cannot be reached.
    val status = connection.responseCode
    if (status !in OK_RANGE) throw AddressRefused(status)
    return connection.inputStream
}
