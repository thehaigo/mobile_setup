//
//  ContentView.swift
//  TemplateApp
//

import SwiftUI
import UIKit
import WebKit

struct ContentView: View {
    @State var isActive: Bool = false
    @State var webview: WebViewController?
    @State var errorMessage: String?
    @State private var bridge: Bridge?
    @State private var canRetryRecovery = false
    @State private var didLaunch = false
    @State private var initialEndpointUnavailable = false
    @State private var terminalStartupFailure = false
    @State private var webviewIdentity = UUID()

    private func reportInitialEndpointFailure() {
        guard !isActive, !terminalStartupFailure, !initialEndpointUnavailable else { return }
        initialEndpointUnavailable = true
        canRetryRecovery = false
        errorMessage = "The local server did not become ready. Close and reopen the app."
        bridge?.logInitialEndpointFailure()
    }

    private func bindWebView(_ bridge: Bridge) {
        DesktopStartupTimeline.mark(.webViewControllerConstructionStarted)
        let wv = WebViewController()
        DesktopStartupTimeline.mark(.webViewControllerConstructed)
        wv.webview.onFinish { target, navigation in
            DispatchQueue.main.async {
                guard bridge.isCurrentWebView(target), !self.terminalStartupFailure else { return }
                if self.initialEndpointUnavailable {
                    self.initialEndpointUnavailable = false
                    self.errorMessage = nil
                }
                DesktopStartupTimeline.mark(.webviewNavigationFinished)
                self.isActive = true
                bridge.webViewDidFinishNavigation(webView: target, navigation: navigation)
            }
        }
        wv.webview.onFail { target, navigation, error in
            DispatchQueue.main.async {
                if bridge.isCurrentWebView(target), (error as NSError).code != NSURLErrorCancelled {
                    self.reportInitialEndpointFailure()
                }
                bridge.webViewDidFailNavigation(webView: target, navigation: navigation, error: error)
            }
        }
        wv.webview.sameDocumentURLChanged = { [weak bridge] target in
            bridge?.rememberRenderedRoute(target)
        }
        wv.webview.processTerminated = { [weak bridge] target in
            bridge?.webContentDidTerminate(target)
        }
        wv.webview.allowRendererNavigation = { [weak bridge] url in
            bridge?.allowsRendererNavigation(to: url) ?? false
        }
        wv.webview.allowRendererResponse = { [weak bridge] response in
            if !self.isActive, let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                self.reportInitialEndpointFailure()
                return false
            }
            return bridge?.allowsRendererResponse(response) ?? false
        }
        self.webviewIdentity = UUID()
        self.webview = wv
        bridge.setWebView(view: wv)
    }

    var body: some View {
        VStack {
            if let error = errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundColor(.red)
                    Text(canRetryRecovery ? "Connection interrupted" : "Failed to start")
                        .font(.headline)
                    Text(error)
                        .accessibilityIdentifier(canRetryRecovery ? "renderer-recovery-message" : "startup-failure-message")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    if canRetryRecovery {
                        Button("Retry Connection") {
                            guard let bridge = self.bridge else { return }
                            self.errorMessage = nil
                            self.canRetryRecovery = false
                            bridge.retryWebViewRecovery()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemBackground))
                .ignoresSafeArea()
            } else if self.isActive, let wv = webview {
                wv.ignoresSafeArea().id(webviewIdentity)
            } else {
                Color("SplashBackground")
                    .ignoresSafeArea()
            }
        }
        .onAppear {
            DesktopStartupTimeline.mark(.swiftuiRootAppeared)
            // Guard against SwiftUI calling onAppear multiple times
            guard !didLaunch else { return }
            didLaunch = true

            // Bridge init is lightweight (no I/O).
            // Heavy zip extraction runs on a background thread to
            // avoid blocking the UI and triggering the watchdog.
            DesktopStartupTimeline.mark(.bridgeInitializationStarted)
            let bridge: Bridge
            do {
                bridge = try Bridge()
            } catch {
                print("Bridge init failed: \(error)")
                self.errorMessage = error.localizedDescription
                return
            }
            DesktopStartupTimeline.mark(.bridgeInitializationCompleted)

            bridge.startupFailed = {
                guard !self.isActive else { return }
                self.terminalStartupFailure = true
                self.initialEndpointUnavailable = false
                self.canRetryRecovery = false
                self.errorMessage = "The app runtime could not start. Close and reopen the app."
            }
            bridge.webViewRecoveryFailed = { message in
                guard !self.terminalStartupFailure else { return }
                guard self.isActive else {
                    self.reportInitialEndpointFailure()
                    return
                }
                self.errorMessage = message
                self.canRetryRecovery = true
            }
            bridge.webViewRecoverySucceeded = {
                guard !self.terminalStartupFailure else { return }
                self.initialEndpointUnavailable = false
                self.errorMessage = nil
                self.canRetryRecovery = false
                self.isActive = true
            }
            self.bridge = bridge
            // A missing first page is not evidence of a renderer crash.
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                guard !self.isActive, self.errorMessage == nil else { return }
                self.reportInitialEndpointFailure()
            }

            DesktopStartupTimeline.mark(.appExtractionDispatchRequested)
            DispatchQueue.global(qos: .userInitiated).async {
                DesktopStartupTimeline.mark(.appExtractionWorkerStarted)
                do {
                    try bridge.extractAppIfNeeded()
                } catch {
                    DispatchQueue.main.async {
                        print("Bridge extract failed: \(error)")
                        self.errorMessage = error.localizedDescription
                    }
                    return
                }

                DesktopStartupTimeline.mark(.appExtractionWorkerCompleted)
                DesktopStartupTimeline.mark(.listenerSetupDispatched)
                DispatchQueue.main.async {
                    DesktopStartupTimeline.mark(.listenerSetupStarted)
                    bridge.setupListener()
                    self.bindWebView(bridge)
                }
            }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
