#!/bin/bash
set -euo pipefail
# Use a dedicated, already booted Simulator. This removes only the MS-00 test app.
device=${MS_IOS_SIMULATOR:?Specify dedicated Simulator UUID}
app=${MS_IOS_APP:?Specify Simulator Release app}
evidence=${MS_EVIDENCE_DIR:?Specify a new evidence directory}
id=com.example.MsBaseline
test -f "$app/Info.plist"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" = "$id"
mkdir "$evidence"
processes() { ps -axo pid=,ppid=,comm= | awk '/WebContentExtension\.appex\/com\.apple\.WebKit\.WebContent$/ {print $1}' | sort -u; }
xcrun simctl terminate "$device" "$id" 2>/dev/null || true
sleep 1
xcrun simctl uninstall "$device" "$id" 2>/dev/null || true
xcrun simctl install "$device" "$app"
data=$(xcrun simctl get_app_container "$device" "$id" data)
bundle=$(xcrun simctl get_app_container "$device" "$id" app)
processes > "$evidence/webcontent-before.txt"
du -sk "$bundle" | cut -f1 > "$evidence/bundle-allocated-kib.txt"
du -sk "$data" | cut -f1 > "$evidence/data-before-first-launch-kib.txt"
pid=$(xcrun simctl launch "$device" "$id" | awk '{print $NF}')
[[ $pid =~ ^[0-9]+$ ]]
parent=$(ps -o ppid= -p "$pid" | tr -d ' ')
sleep 4
candidate=$(comm -13 "$evidence/webcontent-before.txt" <(processes))
renderer=""
if [[ "$candidate" =~ ^[0-9]+$ && $(ps -o ppid= -p "$candidate" | tr -d ' ') == "$parent" ]]; then
  xcrun simctl spawn "$device" launchctl print "pid/$candidate" > "$evidence/renderer-launch-context.txt"
  lsof -nP -p "$candidate" | grep -F "$data/Library/Caches/$id/WebKit/" > "$evidence/renderer-cache-provenance.txt" || true
  if [[ -s "$evidence/renderer-cache-provenance.txt" ]]; then renderer="$candidate"; fi
fi
sleep 26
[[ "$data" == "$(xcrun simctl get_app_container "$device" "$id" data)" ]]
du -sk "$data" | cut -f1 > "$evidence/data-after-first-launch-kib.txt"
ps -p "$pid" -o rss= | tr -d ' ' > "$evidence/app-rss-kib.txt"
if [[ -n "$renderer" ]] && kill -0 "$renderer" 2>/dev/null; then
  ps -p "$renderer" -o rss= | tr -d ' ' > "$evidence/renderer-rss-kib.txt"
fi
xcrun simctl io "$device" screenshot "$evidence/first-launch.png"
