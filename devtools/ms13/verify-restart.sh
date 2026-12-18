#!/bin/bash
set -euo pipefail
mode=${1:?Specify ios or android}
base=${MS_EVIDENCE_DIR:?Specify evidence directory}
evidence=$(mktemp -d "$base/ms13-$mode.XXXXXX")
echo "$evidence"
ios=${MS_IOS_SIMULATOR:-}
adb="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb"
forward=""
post_pid=""
d() { "$adb" -s "${MS_ANDROID_SERIAL:?Set test emulator serial}" "$@"; }
cleanup() {
  if [[ -n $post_pid ]]; then kill "$post_pid" 2>/dev/null || true; fi
  if [[ -n $forward ]]; then d forward --remove "tcp:$forward" >/dev/null || true; fi
}
trap cleanup EXIT
device_ports() { d shell ss -ltn 2>/dev/null | sed -nE 's/.*(127\.0\.0\.1|127\.0\.0\.1\]):([0-9]+).*/\2/p' | sort -u; }

case "$mode" in
  ios)
    id=com.example.MsBaseline
    : "${MS_IOS_SIMULATOR:?Specify test simulator UUID}"
    stop() { xcrun simctl terminate "$ios" "$id" >/dev/null; }
    launch() { xcrun simctl launch "$ios" "$id" | awk '{print $NF}'; }
    ports() { lsof -nP -a -p "$pid" -iTCP -sTCP:LISTEN -Fn | sed -n 's/^n127\.0\.0\.1://p' || true; }
    stop 2>/dev/null || true
    xcrun simctl install "$ios" "${MS_IOS_APP:?Set simulator Release app}"
    ;;
  android)
    id=com.example.msbaseline
    [[ ${MS_ANDROID_SERIAL:?Specify test emulator serial} =~ ^emulator-[0-9]+$ ]]
    d emu avd name | tr -d '\r' | grep -Fx "${MS_ANDROID_AVD:?Specify the isolated AVD name}"
    stop() { d shell am force-stop "$id"; }
    launch() { d shell am start -W -n "$id/.MainActivity" >&2; d shell pidof "$id" | tr -d '\r'; }
    stop
    background_ports=$(device_ports)
    ports() { comm -23 <(device_ports) <(printf '%s\n' "$background_ports" | sed '/^$/d' | sort -u); }
    d install -r --no-incremental "${MS_ANDROID_APK:?Set signed test APK}"
    ;;
  *) exit 2;;
esac

open_app() {
  pid=$(launch)
  [[ "$pid" =~ ^[0-9]+$ ]]
  for try in {1..38}; do
    for port in $(ports); do
      if [[ $mode == android ]]; then forward=$(d forward tcp:0 "tcp:$port" | tr -d '\r'); fi
      url="http://127.0.0.1:${forward:-$port}"
      if curl -fsS --max-time 1 "$url/baseline/resume-probe?key=diagnostic" -o "$evidence/start.json" 2>/dev/null &&
         jq -e 'has("viewed") and has("count")' "$evidence/start.json" >/dev/null; then return; fi
      cleanup
      forward=""
    done
    sleep .7
  done
  return 1
}

post_phase() {
  local phase=$1
  local path=$2
  local csrf
  curl -fsS --max-time 4 -c "$evidence/cookies" "$url/baseline/resume" -o "$evidence/form.html"
  csrf=$(sed -n 's/.*name="_csrf_token" type="hidden" value="\([^"]*\)".*/\1/p' "$evidence/form.html")
  [[ -n "$csrf" ]]
  curl -fsS --max-time 65 -b "$evidence/cookies" \
    --data-urlencode "_csrf_token=$csrf" --data-urlencode "key=$path" \
    --data-urlencode "phase=$phase" --data-urlencode "title=Draft $path" "$url/baseline/resume"
}

await_condition() {
  local output=$1 key=$2
  shift 2
  for try in {1..42}; do
    if curl -fsS --max-time 1 "$url/baseline/resume-probe?key=$key" -o "$output" 2>/dev/null &&
       jq -e "$@" "$output" >/dev/null; then return; fi
    sleep .4
  done
  return 1
}

open_app
if [[ $(curl -sS --max-time 4 -o /dev/null -w '%{http_code}' "$url/") == 503 ]]; then
  post_phase startup_available unused >/dev/null
  stop
  cleanup; forward=""
  open_app
fi
for phase in committed pending; do
  key="ms13-$mode-$phase-$(date +%s)"
  expected=offer_explicit_retry
  expected_count=0
  if [[ $phase == committed ]]; then expected=confirmed; expected_count=1; fi
  post_phase "$phase" "$key" > "$evidence/$phase.post" 2> "$evidence/$phase.post.log" &
  post_pid=$!
  # The exact trial reached its before-response barrier.
  await_condition "$evidence/$phase-before.json" "$key" \
    --arg key "$key" --arg phase "$phase" '.held.key == $key and .held.phase == $phase and .write_requested == true'
  kill -0 "$post_pid"
  old_pid=$pid
  stop
  interrupted=0
  wait "$post_pid" || interrupted=$?
  [[ $interrupted == 52 || $interrupted == 56 ]]
  post_pid=""
  cleanup; forward=""
  open_app
  [[ "$pid" != "$old_pid" ]]
  printf '%s -> %s\n' "$old_pid" "$pid" > "$evidence/$phase-pids.txt"
  # Wait for a report from the actual restarted WebView before fetching HTML.
  await_condition "$evidence/$phase-after.json" "$key" \
    --arg expected "$expected" --argjson n "$expected_count" '.viewed == $expected and .count == $n and .held == null and .write_requested == false'
  curl -fsS --max-time 4 "$url/baseline/resume" -o "$evidence/$phase.html"
  grep -Fq "data-outcome=\"$expected\" data-key=\"$key\" data-rows=\"$expected_count\"" "$evidence/$phase.html"
  grep -Fq "Draft $key" "$evidence/$phase.html"
  for modifier in 'scope=other' 'schema=new'; do
    curl -fsS --max-time 4 "$url/baseline/resume?$modifier" -o "$evidence/$phase-${modifier%=*}.html"
    grep -Fq 'data-outcome="safe_screen" data-key=""' "$evidence/$phase-${modifier%=*}.html"
    ! grep -Fq "$key" "$evidence/$phase-${modifier%=*}.html"
  done
  echo "PASS $mode $phase: PID changed, recovered screen agrees with $expected_count committed rows"
done
post_phase corrupt corrupt >/dev/null
stop
cleanup; forward=""
open_app
await_condition "$evidence/corrupt-after.json" diagnostic '.viewed == "safe_screen"'
echo "PASS $mode broken snapshot: safe screen after process restart"

post_phase startup_unavailable unused >/dev/null
stop
cleanup; forward=""
started=$(date '+%Y-%m-%d %H:%M:%S')
open_app
[[ $(curl -sS --max-time 4 -o /dev/null -w '%{http_code}' "$url/") == 503 ]]
# Wait for the native app to classify the first main-frame response.
for try in {1..16}; do
  if [[ $mode == ios ]]; then
    xcrun simctl spawn "$ios" log show --start "$started" --info \
      --predicate 'subsystem == "com.example.MsBaseline" AND category == "BridgeLifecycle"' \
      > "$evidence/initial-endpoint-native.log"
  else
    d logcat -d --pid="$pid" -s BridgeLifecycle Bridge > "$evidence/initial-endpoint-native.log"
  fi
  if grep -q event=initial_endpoint_unavailable "$evidence/initial-endpoint-native.log"; then break; fi
  sleep 1
done
grep -q event=initial_endpoint_unavailable "$evidence/initial-endpoint-native.log"
! grep -Eq 'event=(webcontent_reload_started|web_renderer_rebuild_started)' "$evidence/initial-endpoint-native.log"
if [[ $mode == ios ]]; then
  kill -0 "$pid"
  xcrun simctl io "$ios" screenshot "$evidence/initial-endpoint.png"
else
  [[ $(d shell pidof "$id" | tr -d '\r') == "$pid" ]]
  d shell uiautomator dump /data/local/tmp/ms13-endpoint.xml >/dev/null
  d exec-out cat /data/local/tmp/ms13-endpoint.xml > "$evidence/initial-endpoint.xml"
  grep -q 'The local server did not become ready' "$evidence/initial-endpoint.xml"
  ! grep -qi 'Retry Connection' "$evidence/initial-endpoint.xml"
fi
post_phase startup_available unused >/dev/null
echo "PASS $mode 503 at initial endpoint: native startup failure, no renderer rebuild"
