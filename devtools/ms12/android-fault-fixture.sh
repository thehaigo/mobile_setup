#!/bin/bash
set -euo pipefail
cd "${1:?Usage: bash android-fault-fixture.sh /path/to/disposable/ms_baseline}"
test -f lib/ms_baseline_web/live/recovery_live.ex
ruby <<'RUBY'
path = "native/android/app/src/main/java/com/example/msbaseline/MainActivity.kt"
s = File.read(path)
abort "MS-12 already applied" if s.include?("ms12Fault")
abort "Expected current MobileSetup template" unless s.include?("private var foreground = false")
s.sub!("    private var foreground = false", <<~KT.lines.map { |line| "    " + line }.join.chomp)
    private var foreground = false
    // Only in the disposable MS-12 fixture. Never install on a shared device.
    private val ms12Fault = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: android.content.Context, intent: android.content.Intent) {
            if (android.os.Build.VERSION.SDK_INT >= 29) {
                val terminated = webView?.webViewRenderProcess?.terminate() == true
                Log.i("MS12Fixture", "renderer terminate returned $terminated")
            }
        }
    }
KT
s.sub!("        bridge = Bridge(this, initial) { intent -> filePicker.launch(intent) }", <<~KT.lines.map { |line| "        " + line }.join.chomp)
    bridge = Bridge(this, initial) { intent -> filePicker.launch(intent) }
    if (android.os.Build.VERSION.SDK_INT >= 33) {
        registerReceiver(ms12Fault, android.content.IntentFilter("com.example.msbaseline.MS12_TERMINATE"),
            android.content.Context.RECEIVER_EXPORTED)
    }
KT
s.sub!("        retryDialog?.dismiss()\n        if (::bridge.isInitialized) bridge.dispose()", "        retryDialog?.dismiss()\n        if (android.os.Build.VERSION.SDK_INT >= 33) unregisterReceiver(ms12Fault)\n        if (::bridge.isInitialized) bridge.dispose()")
File.write(path,s)
RUBY
