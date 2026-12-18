#!/bin/bash
set -euo pipefail
o=${MS_EVIDENCE_DIR:?Set an existing evidence directory}
os=$1
mode=${2:-recover}
[[ $mode == recover || $mode == unavailable ]]
u=${MS_IOS_SIMULATOR:-}
sdk=${ANDROID_HOME:-"$HOME/Library/Android/sdk"}
e=$(mktemp -d "$o/ms12-$os.XXXXXX")
echo "$e"
d() { "$sdk/platform-tools/adb" -s "${MS_ANDROID_SERIAL:?Set isolated emulator serial}" "$@"; }
ports() { d shell ss -ltn 2>/dev/null | sed -nE 's/.*(127\.0\.0\.1|127\.0\.0\.1\]):([0-9]+).*/\2/p' | sort -u; }
fwd=""
cleanup() { if [[ -n $fwd ]]; then d forward --remove "tcp:$fwd" >/dev/null || true; fi; }
trap cleanup EXIT
if [[ $os == ios ]]; then
  : "${MS_IOS_SIMULATOR:?Set isolated Simulator UUID}"
  id=com.example.MsBaseline
  xcrun simctl terminate "$u" "$id" 2>/dev/null || true
  xcrun simctl install "$u" "${MS_IOS_APP:?Set simulator app path}"
  launch() { xcrun simctl launch "$u" "$id" | awk '{print $NF}'; }
  pid=$(launch)
  candidates() { lsof -nP -a -p "$pid" -iTCP -sTCP:LISTEN -Fn | sed -n 's/^n127\.0\.0\.1://p' || true; }
else
  [[ $os == android ]]
  id=com.example.msbaseline
  [[ ${MS_ANDROID_SERIAL:?Set isolated emulator serial} =~ ^emulator-[0-9]+$ ]]
  d emu avd name | tr -d '\r' | grep -Fx "${MS_ANDROID_AVD:?Set isolated AVD name}"
  d shell am force-stop "$id"; bg=$(ports)
  d install --no-incremental -r "${MS_ANDROID_APK:?Set the test-signed APK path}"
  launch() { d shell am start -W -n "$id/.MainActivity" >&2; d shell pidof "$id" | tr -d '\r'; }
  pid=$(launch)
  candidates() { comm -23 <(ports) <(printf '%s\n' "$bg" | sed '/^$/d' | sort -u); }
fi
find_url() {
  for i in {1..24}; do
    for port in $(candidates); do
      if [[ $os == android ]]; then fwd=$(d forward tcp:0 "tcp:$port" | tr -d '\r'); fi
      url="http://127.0.0.1:${fwd:-$port}"
      if curl -fsS --max-time 1 -c "$e/cookies" "$url/baseline" -o "$e/list.html" 2>/dev/null && grep -q 'MobileSetup SQLite baseline' "$e/list.html"; then return; fi
      cleanup; fwd=""
    done
    sleep 1
  done
  return 1
}
find_url
token=$(grep -o 'name="_csrf_token"[^>]*' "$e/list.html" | sed -n 's/.*value="\([^"]*\)".*/\1/p' | head -1)
[[ -n $token ]]
send_command() {
  name=$1; action=$2; cid="$os-$name-$(date +%s)"
  [[ $(curl -sS --max-time 4 -b "$e/cookies" --data-urlencode "_csrf_token=$token" --data-urlencode "action=$action" --data-urlencode "id=$cid" -o "$e/$name.post" -w '%{http_code}' "$url/baseline/recovery-control") = 204 ]]
}
await_report() {
  for i in {1..45}; do
    if curl -fsS --max-time 1 "$url/baseline/recovery-control" -o "$e/$name.json" && jq -e --arg id "$cid" '.report.id == $id' "$e/$name.json" >/dev/null; then return; fi
    sleep .25
  done
  return 1
}
send_command patch patch; await_report
patched="/baseline/recovery?ms12=$cid"
send_command before probe; await_report
jq -e --arg route "$patched" '.report.ack == 1 and .report.route == $route' "$e/before.json" >/dev/null
[[ $(jq -r '.report.doc' "$e/patch.json") == $(jq -r '.report.doc' "$e/before.json") ]]
if [[ $mode == unavailable ]]; then
  send_command unavailable unavailable
  [[ $(curl -sS --max-time 4 -o /dev/null -w '%{http_code}' "$url$patched") == 503 ]]
fi
started=$(date '+%Y-%m-%d %H:%M:%S')
if [[ $os == ios ]]; then
  # Fail closed: process name, simulator parent, and this app's data-container
  # WebKit resources must agree. Never send a signal based on process name alone.
  container=$(xcrun simctl get_app_container "$u" "$id" data)
  parent=$(ps -o ppid= -p "$pid" | tr -d ' ')
  [[ "$parent" =~ ^[0-9]+$ && "$parent" -gt 1 ]]
  for candidate in $(ps -axo pid=,ppid=,comm= | awk -v p="$parent" '
    $2 == p && /WebContentExtension\.appex\/com\.apple\.WebKit\.WebContent$/ { print $1 }
  '); do
    if lsof -nP -p "$candidate" | grep -F "$container/Library/Caches/$id/WebKit/" > "$e/renderer-$candidate.txt"; then
      echo "$candidate"
    fi
  done > "$e/renderer-pids.txt"
  renderer=$(cat "$e/renderer-pids.txt")
  [[ "$renderer" =~ ^[0-9]+$ ]]
  kill -KILL "$renderer"
else
  d shell am broadcast -a "$id.MS12_TERMINATE" -p "$id" > "$e/broadcast.txt"
fi
if [[ $mode == recover ]]; then
  send_command after probe; await_report
  jq -es '.[0].active == 1 and .[1].active == 1 and
  .[1].report.ack == 1 and .[0].report.doc != .[1].report.doc and
  .[0].report.mount != .[1].report.mount and
  .[0].report.route == .[1].report.route' "$e/before.json" "$e/after.json" >/dev/null
else
  # Wait for the health/navigation deadline as well as the failed attempt.
  sleep 17
fi
if [[ $os == ios ]]; then
  kill -0 "$pid"
  xcrun simctl spawn "$u" log show --start "$started" --info \
    --predicate "subsystem == \"$id\" AND category == \"BridgeLifecycle\"" > "$e/renderer.log"
  result=webcontent_recovered
  if [[ $mode == unavailable ]]; then result=webcontent_recovery_failed; fi
  for marker in webcontent_process_terminated webcontent_reload_started "$result"; do
    [[ $(grep -c "event=$marker" "$e/renderer.log") == 1 ]]
  done
else
  [[ $(d shell pidof "$id" | tr -d '\r') == "$pid" ]]
  d logcat -d --pid="$pid" -s Bridge MS12Fixture > "$e/renderer.log"
  result=web_renderer_recovered
  if [[ $mode == unavailable ]]; then result=web_renderer_recovery_failed; fi
  for marker in 'renderer terminate returned true' web_renderer_gone web_renderer_rebuild_started "$result"; do
    [[ $(grep -c "$marker" "$e/renderer.log") == 1 ]]
  done
fi
if [[ $mode == unavailable ]]; then
  ! grep -Eq 'event=web(content|_renderer)_recovered' "$e/renderer.log"
  echo "PASS $os: one failed automatic attempt without a reload loop or app restart"
else
  echo "PASS $os: a new document on the same route acknowledged a LiveView operation after one renderer reset without an app restart"
fi
