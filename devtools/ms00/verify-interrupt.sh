#!/bin/bash
set -euo pipefail
p=${MS_EVIDENCE_DIR:?Set MS_EVIDENCE_DIR to an existing output directory}
os=$1
out=$(mktemp -d "$p/$os-interrupt.XXXXXX"); echo "$out"
u=${MS_IOS_SIMULATOR:-}
sdk=${ANDROID_HOME:-"$HOME/Library/Android/sdk"}
d() { "$sdk/platform-tools/adb" -s "${MS_ANDROID_SERIAL:?Set the isolated emulator serial}" "$@"; }
fwd=""
cleanup() { if [[ -n "$fwd" ]]; then d forward --remove "tcp:$fwd" >/dev/null || true; fi; }
trap cleanup EXIT
ports() { d shell ss -ltn 2>/dev/null | sed -nE 's/.*(127\.0\.0\.1|127\.0\.0\.1\]):([0-9]+).*/\2/p' | sort -u; }
if [[ $os == ios ]]; then
  : "${MS_IOS_SIMULATOR:?Set the isolated Simulator UUID}"
  app=com.example.MsBaseline
  xcrun simctl terminate "$u" "$app" 2>/dev/null || true
  xcrun simctl install "$u" "${MS_IOS_APP:?Set the simulator app path}"
  launch() { xcrun simctl launch "$u" "$app" | awk '{print $NF}'; }
  candidates() { lsof -nP -a -p "$1" -iTCP -sTCP:LISTEN -Fn | sed -n 's/^n127\.0\.0\.1://p' || true; }
else
  [[ $os == android ]]
  app=com.example.msbaseline
  d emu avd name | tr -d '\r' | grep -Fx "${MS_ANDROID_AVD:?Set the isolated AVD name}"
  d install --no-incremental -r "${MS_ANDROID_APK:?Set the test-signed APK path}"
  d shell am force-stop "$app"
  background=$(ports)
  launch() { d shell am start -W -n "$app/.MainActivity" >&2; d shell pidof "$app" | tr -d '\r'; }
  candidates() { comm -23 <(ports) <(printf '%s\n' "$background" | sed '/^$/d' | sort -u); }
fi
find_url() {
  for i in {1..25}; do
    for port in $(candidates "$1"); do
      if [[ $os == android ]]; then fwd=$(d forward tcp:0 "tcp:$port" | tr -d '\r'); else fwd=""; fi
      url="http://127.0.0.1:${fwd:-$port}"
      if curl -fsS --max-time 1 -c "$out/cookies" "$url/baseline" -o "$out/list.html" 2>/dev/null && grep -q 'MobileSetup SQLite baseline' "$out/list.html"; then return; fi
      cleanup; fwd=""
    done
    sleep 1
  done
  return 1
}
old=$(launch)
find_url "$old"
token=$(grep -o 'name="_csrf_token"[^>]*' "$out/list.html" | sed -n 's/.*value="\([^"]*\)".*/\1/p' | head -1)
[[ -n $token ]]
seed=committed-$os-$(date +%s)
pending=interrupted-$os-$(date +%s)
[[ $(curl -sS -b "$out/cookies" --data-urlencode "_csrf_token=$token" --data-urlencode "entry=$seed" -o /dev/null -w '%{http_code}' "$url/baseline") = 303 ]]
curl -sS --max-time 33 -b "$out/cookies" --data-urlencode "_csrf_token=$token" --data-urlencode "entry=$pending" --data 'mode=interrupt' -o "$out/interrupted.html" "$url/baseline" 2>"$out/interrupted.log" &
job=$!
reached=
for i in {1..40}; do
  if [[ $(curl -fsS --max-time 1 "$url/baseline/interrupt-status" 2>/dev/null) = "$pending" ]]; then reached=1; break; fi
  sleep .25
done
[[ $reached = 1 ]]
if [[ $os == ios ]]; then
  ps -p "$old" -o comm= | grep -q '/MsBaseline.app/MsBaseline$'
  kill -KILL "$old"
else
  d shell am force-stop "$app"
fi
if wait "$job"; then echo "Expected request interruption"; exit 2; fi
cleanup; fwd=""
new=$(launch)
[[ "$new" != "$old" ]]
find_url "$new"
grep -Fq "$seed" "$out/list.html"
if grep -Fq "$pending" "$out/list.html"; then echo "Uncommitted write was unexpectedly visible"; exit 3; fi
echo "PASS $os: committed=$seed retained; interrupted=$pending absent; PID $old -> $new"
