package com.example.template_app

import java.net.URI

/** Selects only an HTTP(S) route on the embedded loopback endpoint for a new GET. */
internal object RendererRoute {
    fun forEndpoint(endpoint: String, rendered: String?): String? {
        val origin = localOrigin(endpoint) ?: return null
        return rendered?.takeIf { localOrigin(it) == origin } ?: endpoint
    }

    private data class Origin(val scheme: String, val host: String, val port: Int)

    private fun localOrigin(url: String): Origin? {
        val uri = runCatching { URI(url) }.getOrNull() ?: return null
        val scheme = uri.scheme?.lowercase() ?: return null
        val host = uri.host?.lowercase() ?: return null
        if (scheme !in setOf("http", "https") || uri.rawUserInfo != null ||
            host !in setOf("127.0.0.1", "localhost", "::1", "[::1]")) return null
        val port = if (uri.port == -1) if (scheme == "https") 443 else 80 else uri.port
        return if (port in 1..65535) Origin(scheme, host, port) else null
    }
}
