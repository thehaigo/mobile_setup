#!/bin/bash
set -euo pipefail
cd "${1:?Specify isolated MS-00 ms_baseline project}"
case "$(pwd -P)" in /private/tmp/*/ms_baseline|/tmp/*/ms_baseline) ;; *) echo 'Use the disposable MS-00 app only' >&2; exit 1;; esac
ruby <<'RUBY'
path = "native/android/app/src/main/java/com/example/msbaseline/MainActivity.kt"
source = File.read(path)
abort "unexpected baseline" unless source.scan("reportFullyDrawn()").length == 1
abort "already applied" if source.include?("MS21Storage")
source.sub!("                    reportFullyDrawn()", <<~KOTLIN.lines.map { |line| "                    " + line }.join.chomp)
    reportFullyDrawn()
    // Test-only self-measurement. Requires no access to other apps or root.
    splash.postDelayed({
        Thread {
            try {
                val manager = getSystemService(android.app.usage.StorageStatsManager::class.java)
                val stats = manager.queryStatsForPackage(
                    applicationInfo.storageUuid, packageName, android.os.Process.myUserHandle()
                )
                val expanded = filesDir.resolve("app").walkTopDown()
                    .onEnter { !java.nio.file.Files.isSymbolicLink(it.toPath()) }
                    .filter { it.isFile && !java.nio.file.Files.isSymbolicLink(it.toPath()) }
                    .sumOf { it.length() }
                android.util.Log.i("MS21Storage",
                    "app_bytes=${stats.appBytes} data_bytes=${stats.dataBytes} " +
                    "cache_bytes=${stats.cacheBytes} release_logical_bytes=$expanded")
            } catch (failure: Exception) {
                android.util.Log.e("MS21Storage", "storage_stats_failed=${failure.javaClass.simpleName}")
            }
        }.start()
    }, 30_000L)
KOTLIN
File.write(path, source)
RUBY
