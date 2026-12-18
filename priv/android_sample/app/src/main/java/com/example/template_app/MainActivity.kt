package com.example.template_app

import android.graphics.Bitmap
import android.os.Bundle
import android.util.Log
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity

class MainActivity : AppCompatActivity() {
    private enum class RendererState { HEALTHY, DEFERRED, RESTORING, FAILED }

    private var webView: WebView? = null
    private lateinit var webParent: ViewGroup
    private lateinit var webLayout: ViewGroup.LayoutParams
    private lateinit var splash: View
    private lateinit var bridge: Bridge
    private var foreground = false
    private var rendererState = RendererState.HEALTHY
    private var lastRenderedRoute: String? = null
    private var retryDialog: AlertDialog? = null
    private var startupDialog: AlertDialog? = null
    private var initialPageLoaded = false
    private var startupFailed = false
    private var initialRequestFailed = false
    private var initialEndpointUnavailable = false

    private val filePicker = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { result ->
        bridge.onFilePickerResult(result.resultCode, result.data)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        val initial = findViewById<WebView>(R.id.browser)
        webView = initial
        webParent = initial.parent as ViewGroup
        webLayout = initial.layoutParams
        splash = findViewById(R.id.splash)
        configureClient(initial)
        try {
            bridge = Bridge(
                this, initial,
                launchPicker = { intent -> filePicker.launch(intent) },
                onStartupFailure = ::reportStartupFailure
            )
        } catch (_: Exception) {
            reportStartupFailure()
        }
        splash.postDelayed({
            if (!initialPageLoaded && !startupFailed && rendererState == RendererState.HEALTHY) {
                reportInitialEndpointFailure()
            }
        }, 30_000L)
    }

    private fun configureClient(web: WebView) {
        web.webViewClient = object : WebViewClient() {
            private var fullLoadPending = false
            private var lastMainFrameFailed = false
            override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                fullLoadPending = true
                lastMainFrameFailed = false
                if (view === webView) bridge.onMainFrameNavigation(view)
            }

            override fun doUpdateVisitedHistory(view: WebView, url: String, isReload: Boolean) {
                if (view !== webView || fullLoadPending || lastRenderedRoute == null ||
                    rendererState != RendererState.HEALTHY || view.url != url) return
                bridge.renderedRoute(url)?.let { lastRenderedRoute = it }
            }

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                view === webView && rendererState == RendererState.RESTORING &&
                    request.isForMainFrame && bridge.renderedRoute(request.url.toString()) == null

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) {
                    fullLoadPending = false
                    markMainFrameFailed(view)
                }
            }

            override fun onReceivedHttpError(
                view: WebView, request: WebResourceRequest, errorResponse: WebResourceResponse
            ) {
                if (request.isForMainFrame) markMainFrameFailed(view)
            }

            private fun markMainFrameFailed(view: WebView) {
                if (view !== webView) return
                lastMainFrameFailed = true
                if (rendererState == RendererState.HEALTHY && !initialPageLoaded) {
                    // WebView may report the HTTP error before onPageStarted, so
                    // do not let a later finish mark this launch as healthy.
                    initialRequestFailed = true
                    reportInitialEndpointFailure()
                } else {
                    failRestoreIfCurrent(view)
                }
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (!::bridge.isInitialized || startupFailed || initialRequestFailed ||
                    lastMainFrameFailed || view !== webView ||
                    rendererState == RendererState.FAILED || view.url != url) return
                fullLoadPending = false
                val route = bridge.renderedRoute(url)
                if (rendererState == RendererState.RESTORING) {
                    if (route == null) {
                        failRestoreIfCurrent(view)
                        return
                    }
                    rendererState = RendererState.HEALTHY
                    bridge.rendererRestored()
                    Log.i("Bridge", "event=web_renderer_recovered")
                }
                if (route != null) {
                    initialPageLoaded = true
                    initialEndpointUnavailable = false
                    startupDialog?.dismiss()
                }
                lastRenderedRoute = route
                if (view.visibility != View.VISIBLE) {
                    view.visibility = View.VISIBLE
                    splash.visibility = View.GONE
                    reportFullyDrawn()
                }
            }

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                if (view !== webView) return true
                Log.w("Bridge", "event=web_renderer_gone")
                val faultDuringRestore = rendererState == RendererState.RESTORING ||
                    rendererState == RendererState.FAILED
                disposeWebView(view)
                if (!::bridge.isInitialized || startupFailed) {
                    reportStartupFailure()
                    return true
                }
                if (faultDuringRestore) {
                    rendererState = RendererState.FAILED
                    showRendererRetry()
                } else {
                    rendererState = RendererState.DEFERRED
                    restoreRenderer()
                }
                return true
            }
        }
    }

    private fun disposeWebView(view: WebView) {
        if (::bridge.isInitialized) bridge.detachRenderer(view)
        webView = null
        webParent.removeView(view)
        view.destroy()
        splash.visibility = View.VISIBLE
    }

    private fun restoreRenderer() {
        if (!foreground || rendererState != RendererState.DEFERRED) return
        rendererState = RendererState.RESTORING
        if (!bridge.canRestoreRenderer()) {
            rendererState = RendererState.FAILED
            showRendererRetry()
            return
        }
        val replacement = WebView(this).apply {
            id = R.id.browser
            visibility = View.GONE
        }
        webView = replacement
        webParent.addView(replacement, webLayout)
        configureClient(replacement)
        bridge.restoreRenderer(replacement, lastRenderedRoute)
        Log.i("Bridge", "event=web_renderer_rebuild_started")
        splash.postDelayed({ failRestoreIfCurrent(replacement) }, 15_000L)
    }

    private fun failRestoreIfCurrent(view: WebView) {
        if (view !== webView || rendererState != RendererState.RESTORING) return
        rendererState = RendererState.FAILED
        view.stopLoading()
        Log.e("Bridge", "event=web_renderer_recovery_failed")
        showRendererRetry()
    }

    private fun showRendererRetry() {
        if (!foreground || isFinishing || isDestroyed || retryDialog?.isShowing == true) return
        retryDialog = AlertDialog.Builder(this)
            .setTitle("The web content could not be restored")
            .setPositiveButton("Retry") { _, _ ->
                webView?.let(::disposeWebView)
                rendererState = RendererState.DEFERRED
                restoreRenderer()
            }
            .setNegativeButton("Close") { _, _ -> finish() }
            .setCancelable(false)
            .show()
    }

    private fun reportInitialEndpointFailure() {
        if (initialPageLoaded || startupFailed || initialEndpointUnavailable) return
        initialEndpointUnavailable = true
        Log.e("BridgeLifecycle", "event=initial_endpoint_unavailable")
        showStartupFailure()
    }

    private fun reportStartupFailure() {
        if (initialPageLoaded || isFinishing || isDestroyed) return
        startupFailed = true
        showStartupFailure()
    }

    private fun showStartupFailure() {
        if (!foreground || isFinishing || isDestroyed || startupDialog?.isShowing == true) return
        startupDialog = AlertDialog.Builder(this)
            .setTitle("Failed to start")
            .setMessage(
                if (startupFailed) "The app runtime could not start. Close and reopen the app."
                else "The local server did not become ready. Close and reopen the app."
            )
            .setCancelable(false)
            .show()
    }

    override fun onStop() {
        super.onStop()
        foreground = false
        startupDialog?.dismiss()
        startupDialog = null
        retryDialog?.dismiss()
        retryDialog = null
        if (::bridge.isInitialized) bridge.suspendWebSocket()
    }

    override fun onStart() {
        super.onStart()
        foreground = true
        if (startupFailed || initialEndpointUnavailable) showStartupFailure()
        if (!::bridge.isInitialized || startupFailed) return
        when (rendererState) {
            RendererState.HEALTHY -> bridge.reconnectWebSocket()
            RendererState.DEFERRED -> restoreRenderer()
            RendererState.RESTORING -> Unit
            RendererState.FAILED -> showRendererRetry()
        }
    }

    override fun onDestroy() {
        startupDialog?.dismiss()
        retryDialog?.dismiss()
        if (::bridge.isInitialized) bridge.dispose()
        super.onDestroy()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && keyCode == KeyEvent.KEYCODE_BACK) {
            val current = webView
            if (rendererState == RendererState.HEALTHY && current?.canGoBack() == true) {
                current.goBack()
            } else {
                finish()
            }
            return true
        }
        return super.onKeyDown(keyCode, event)
    }
}
