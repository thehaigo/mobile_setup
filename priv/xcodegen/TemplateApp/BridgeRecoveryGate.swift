import Foundation

struct BridgeRecoveryGate {
    struct PendingNavigation {
        let generation: UUID
        let reason: String
        var webViewID: ObjectIdentifier?
        var navigationID: ObjectIdentifier?
        var failureCount = 0
    }

    private(set) var generation = UUID()
    private(set) var pendingNavigation: PendingNavigation?

    @discardableResult
    mutating func invalidate() -> UUID {
        generation = UUID()
        pendingNavigation = nil
        return generation
    }

    @discardableResult
    mutating func beginAttempt() -> UUID {
        invalidate()
    }

    func accepts(_ candidate: UUID, webViewID: ObjectIdentifier? = nil) -> Bool {
        guard generation == candidate else { return false }
        guard let webViewID = webViewID else { return true }
        return pendingNavigation?.webViewID == nil || pendingNavigation?.webViewID == webViewID
    }

    func shouldKeepCurrentDocument(
        reconnecting: Bool,
        announcedEndpoint: URL?,
        previousEndpoint: URL?,
        currentDocument: URL?
    ) -> Bool {
        guard reconnecting, pendingNavigation == nil,
              let announcedEndpoint, previousEndpoint == announcedEndpoint,
              let currentDocument, let host = announcedEndpoint.host else { return false }
        return currentDocument.scheme == announcedEndpoint.scheme &&
            currentDocument.host == host &&
            currentDocument.port == announcedEndpoint.port
    }

    /// Only an already-rendered page from the current embedded endpoint is resumable.
    /// This returns a URL for a new GET, not a stored navigation request or form.
    static func rendererRecoveryURL(endpoint: URL?, lastRenderedURL: URL?) -> URL? {
        func localOrigin(_ url: URL) -> (String, String, Int)? {
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  let host = url.host?.lowercased(), ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host),
                  url.user == nil, url.password == nil else { return nil }
            let port = url.port ?? (scheme == "https" ? 443 : 80)
            guard (1...65535).contains(port) else { return nil }
            return (scheme, host, port)
        }

        guard let endpoint, let origin = localOrigin(endpoint) else { return nil }
        if let lastRenderedURL, let renderedOrigin = localOrigin(lastRenderedURL),
           renderedOrigin == origin {
            return lastRenderedURL
        }
        return endpoint
    }

    mutating func queueNavigation(
        reason: String,
        generation candidate: UUID,
        expectedWebViewID: ObjectIdentifier? = nil
    ) -> Bool {
        guard generation == candidate else { return false }
        pendingNavigation = PendingNavigation(
            generation: candidate,
            reason: reason,
            webViewID: expectedWebViewID,
            navigationID: nil
        )
        return true
    }

    @discardableResult
    mutating func bindWebView(_ webViewID: ObjectIdentifier, generation candidate: UUID) -> Bool {
        guard generation == candidate, var pending = pendingNavigation,
              pending.generation == candidate else { return false }
        pending.webViewID = webViewID
        pending.navigationID = nil
        pendingNavigation = pending
        return true
    }

    @discardableResult
    mutating func bindNavigation(_ navigationID: ObjectIdentifier, generation candidate: UUID) -> Bool {
        guard generation == candidate, var pending = pendingNavigation,
              pending.generation == candidate else { return false }
        pending.navigationID = navigationID
        pendingNavigation = pending
        return true
    }

    mutating func consumeFinishedNavigation(
        webViewID: ObjectIdentifier,
        navigationID: ObjectIdentifier?,
        generation candidate: UUID
    ) -> String? {
        guard generation == candidate, let pending = pendingNavigation,
              pending.generation == candidate, pending.webViewID == webViewID,
              pending.navigationID == navigationID else { return nil }
        pendingNavigation = nil
        return pending.reason
    }

    func matchesNavigation(
        webViewID: ObjectIdentifier,
        navigationID: ObjectIdentifier?,
        generation candidate: UUID
    ) -> Bool {
        guard generation == candidate, let pending = pendingNavigation else { return false }
        return pending.generation == candidate && pending.webViewID == webViewID &&
            pending.navigationID == navigationID
    }

    mutating func prepareNavigationRetry(
        webViewID: ObjectIdentifier,
        navigationID: ObjectIdentifier?,
        generation candidate: UUID,
        maximumRetries: Int
    ) -> Int? {
        guard generation == candidate, var pending = pendingNavigation,
              pending.generation == candidate, pending.webViewID == webViewID,
              pending.navigationID == navigationID,
              pending.failureCount < maximumRetries else { return nil }
        pending.failureCount += 1
        pending.navigationID = nil
        pendingNavigation = pending
        return pending.failureCount
    }

    mutating func clearNavigation(generation candidate: UUID) {
        guard generation == candidate else { return }
        pendingNavigation = nil
    }
}
