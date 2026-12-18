import Foundation

@main
struct BridgeRecoveryGateTests {
    static func main() {
        testRapidInactiveActiveInvalidatesOlderAttempts()
        testRebackgroundRejectsPendingNavigation()
        testNavigationCompletionRequiresCurrentWebViewAndNavigation()
        testNavigationFailuresStopAfterConfiguredRetries()
        testDuplicateEndpointDuringReconnect()
        testRendererRestoresOnlyCurrentLocalOrigin()
        print("BridgeRecoveryGate: 6 scenarios passed")
    }

    private static func testRendererRestoresOnlyCurrentLocalOrigin() {
        let endpoint = URL(string: "http://127.0.0.1:4000/")!
        let rendered = URL(string: "http://127.0.0.1:4000/projects/23?mode=summary")!
        func recovery(_ raw: String) -> URL? {
            BridgeRecoveryGate.rendererRecoveryURL(endpoint: endpoint, lastRenderedURL: URL(string: raw))
        }
        precondition(recovery(rendered.absoluteString) == rendered)
        precondition(recovery("http://127.0.0.1:4001/projects/23") == endpoint)
        precondition(recovery("https://127.0.0.1:4000/projects/23") == endpoint)
        precondition(recovery("http://external.example/projects/23") == endpoint)
        precondition(recovery("http://user@127.0.0.1:4000/projects/23") == endpoint)
        precondition(recovery("file:///private/example") == endpoint)
        precondition(BridgeRecoveryGate.rendererRecoveryURL(endpoint: nil, lastRenderedURL: rendered) == nil)
        precondition(BridgeRecoveryGate.rendererRecoveryURL(
            endpoint: URL(string: "https://external.example/"),
            lastRenderedURL: rendered
        ) == nil)
    }

    private static func testDuplicateEndpointDuringReconnect() {
        var gate = BridgeRecoveryGate()
        let endpoint = URL(string: "http://127.0.0.1:4000/")!
        let document = URL(string: "http://127.0.0.1:4000/baseline/recovery")!
        let changed = URL(string: "http://127.0.0.1:4001/")!
        let otherRoute = URL(string: "http://127.0.0.1:4000/settings")!
        func keep(_ reconnecting: Bool, _ announced: URL?, _ previous: URL?, _ current: URL?) -> Bool {
            gate.shouldKeepCurrentDocument(reconnecting: reconnecting, announcedEndpoint: announced,
                                           previousEndpoint: previous, currentDocument: current)
        }
        precondition(keep(true, endpoint, endpoint, document))
        precondition(!keep(false, endpoint, endpoint, document))
        precondition(!keep(true, changed, endpoint, document))
        precondition(!keep(true, otherRoute, endpoint, document))
        precondition(!keep(true, endpoint, nil, document))
        precondition(!keep(true, endpoint, endpoint, nil))
        precondition(!keep(true, endpoint, endpoint, changed))
        _ = gate.queueNavigation(reason: "explicit fallback", generation: gate.generation)
        precondition(!keep(true, endpoint, endpoint, document))
    }

    private static func testRapidInactiveActiveInvalidatesOlderAttempts() {
        var gate = BridgeRecoveryGate()
        let inactiveGeneration = gate.invalidate()
        let firstActiveGeneration = gate.beginAttempt()
        let secondActiveGeneration = gate.beginAttempt()

        precondition(!gate.accepts(inactiveGeneration), "inactive work must be stale after foreground")
        precondition(!gate.accepts(firstActiveGeneration), "the earlier activation must be stale")
        precondition(gate.accepts(secondActiveGeneration), "the latest activation must remain current")
    }

    private static func testRebackgroundRejectsPendingNavigation() {
        var gate = BridgeRecoveryGate()
        let activeGeneration = gate.beginAttempt()
        let activeGenerationWasQueued = gate.queueNavigation(
            reason: "foreground",
            generation: activeGeneration
        )
        precondition(activeGenerationWasQueued)

        let backgroundGeneration = gate.invalidate()
        precondition(!gate.accepts(activeGeneration), "backgrounding must invalidate active callbacks")
        precondition(gate.accepts(backgroundGeneration), "background generation must be current")
        precondition(gate.pendingNavigation == nil, "backgrounding must clear pending navigation")
    }

    private static func testNavigationCompletionRequiresCurrentWebViewAndNavigation() {
        var gate = BridgeRecoveryGate()
        let generation = gate.beginAttempt()
        let oldView = NSObject()
        let currentView = NSObject()
        let oldNavigation = NSObject()
        let currentNavigation = NSObject()
        let queued = gate.queueNavigation(reason: "endpoint-ready", generation: generation)
        precondition(queued)
        precondition(gate.bindWebView(ObjectIdentifier(currentView), generation: generation))
        precondition(gate.bindNavigation(ObjectIdentifier(currentNavigation), generation: generation))

        precondition(
            gate.consumeFinishedNavigation(
                webViewID: ObjectIdentifier(oldView),
                navigationID: ObjectIdentifier(currentNavigation),
                generation: generation
            ) == nil,
            "a previous WebView must not complete the recovery"
        )
        precondition(
            gate.consumeFinishedNavigation(
                webViewID: ObjectIdentifier(currentView),
                navigationID: ObjectIdentifier(oldNavigation),
                generation: generation
            ) == nil,
            "a previous navigation on the current WebView must not complete the recovery"
        )
        precondition(
            gate.consumeFinishedNavigation(
                webViewID: ObjectIdentifier(currentView),
                navigationID: ObjectIdentifier(currentNavigation),
                generation: generation
            ) == "endpoint-ready"
        )
    }

    private static func testNavigationFailuresStopAfterConfiguredRetries() {
        var gate = BridgeRecoveryGate()
        let generation = gate.beginAttempt()
        let view = NSObject()
        let firstNavigation = NSObject()
        precondition(gate.queueNavigation(reason: "reload", generation: generation))
        precondition(gate.bindWebView(ObjectIdentifier(view), generation: generation))
        precondition(gate.bindNavigation(ObjectIdentifier(firstNavigation), generation: generation))

        let firstRetry = gate.prepareNavigationRetry(
            webViewID: ObjectIdentifier(view),
            navigationID: ObjectIdentifier(firstNavigation),
            generation: generation,
            maximumRetries: 2
        )
        precondition(firstRetry == 1)

        let secondNavigation = NSObject()
        precondition(gate.bindNavigation(ObjectIdentifier(secondNavigation), generation: generation))
        let secondRetry = gate.prepareNavigationRetry(
            webViewID: ObjectIdentifier(view),
            navigationID: ObjectIdentifier(secondNavigation),
            generation: generation,
            maximumRetries: 2
        )
        precondition(secondRetry == 2)

        let thirdNavigation = NSObject()
        precondition(gate.bindNavigation(ObjectIdentifier(thirdNavigation), generation: generation))
        let exhausted = gate.prepareNavigationRetry(
            webViewID: ObjectIdentifier(view),
            navigationID: ObjectIdentifier(thirdNavigation),
            generation: generation,
            maximumRetries: 2
        )
        precondition(exhausted == nil, "navigation retries must be bounded")
        gate.clearNavigation(generation: generation)
        precondition(gate.pendingNavigation == nil, "exhaustion must leave no background retry queued")
    }
}
