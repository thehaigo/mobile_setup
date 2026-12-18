#!/bin/bash
set -euo pipefail
o=${MS_EVIDENCE_DIR:?Set an existing evidence directory}
os=$1
u=${MS_IOS_SIMULATOR:-}
sdk=${ANDROID_HOME:-"$HOME/Library/Android/sdk"}
e=$(mktemp -d "$o/ms11-$os.XXXXXX")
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
send_command before probe; await_report
initial_doc=$(jq -r .report.doc "$e/before.json")
[[ -n "$initial_doc" && "$initial_doc" != null ]]
if [[ $os == ios ]]; then xcrun simctl launch "$u" com.apple.Preferences; else d shell am start -W -a android.settings.SETTINGS; fi
sleep 2
[[ $(launch) = "$pid" ]]
send_command after_resume probe; await_report
[[ $(jq -r .report.doc "$e/after_resume.json") = "$initial_doc" ]]
for cycle in 1 2 3 4 5; do
  if [[ $os == ios ]]; then xcrun simctl launch "$u" com.apple.Preferences; else d shell am start -W -a android.settings.SETTINGS; fi
  sleep .8
  [[ $(launch) = "$pid" ]]
  send_command "cycle-$cycle" probe; await_report
  [[ $(jq -r .report.doc "$e/cycle-$cycle.json") = "$initial_doc" ]]
done
# Do not wait for LiveView to reply between these foreground transitions.
for burst in 1 2 3; do
  if [[ $os == ios ]]; then xcrun simctl launch "$u" com.apple.Preferences; else d shell am start -W -a android.settings.SETTINGS; fi
  [[ $(launch) = "$pid" ]]
done
send_command after_burst probe; await_report
[[ $(jq -r .report.doc "$e/after_burst.json") = "$initial_doc" ]]
send_command before_drop probe; await_report
mount_before_drop=$(jq -r .report.mount "$e/before_drop.json")
send_command drop drop; await_report
[[ $(jq -r .report.mount "$e/drop.json") = "$mount_before_drop" ]]
sleep 4
send_command after_drop probe; await_report
[[ $(jq -r .report.doc "$e/after_drop.json") = "$initial_doc" ]]
[[ $(jq -r .report.mount "$e/after_drop.json") != "$mount_before_drop" ]]
jq -es 'all(.[]; .active == 1 and .max_active == 1)' "$e"/*.json >/dev/null
jq -e '.report.ack == 1' "$e/after_drop.json" >/dev/null
echo "PASS $os: identical document across repeated and burst resumes; at most one joined transport; successful operation after forced socket rejoin"
