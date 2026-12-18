#!/bin/bash
set -euo pipefail
p=${MS_EVIDENCE_DIR:?Set MS_EVIDENCE_DIR to an existing output directory}
os=$1
sdk=${ANDROID_HOME:-"$HOME/Library/Android/sdk"}
u=${MS_IOS_SIMULATOR:-}
out=$(mktemp -d "$p/native-$os.XXXXXX"); echo "$out"
d() { "$sdk/platform-tools/adb" -s "${MS_ANDROID_SERIAL:?Set the isolated emulator serial}" "$@"; }
ports() { d shell ss -ltn 2>/dev/null | sed -nE 's/.*(127\.0\.0\.1|127\.0\.0\.1\]):([0-9]+).*/\2/p' | sort -u; }
forward=""
trap 'if [[ -n $forward ]]; then d forward --remove "tcp:$forward" >/dev/null || true; fi' EXIT
if [[ $os == ios ]]; then
  : "${MS_IOS_SIMULATOR:?Set the isolated Simulator UUID}"
  id=com.example.MsBaseline
  xcrun simctl terminate "$u" "$id" 2>/dev/null || true
  xcrun simctl install "$u" "${MS_IOS_APP:?Set the simulator app path}"
  pid=$(xcrun simctl launch "$u" "$id" | awk '{print $NF}')
  candidates() { lsof -nP -a -p "$pid" -iTCP -sTCP:LISTEN -Fn | sed -n 's/^n127\.0\.0\.1://p' || true; }
else
  [[ $os == android ]]
  id=com.example.msbaseline
  d emu avd name | tr -d '\r' | grep -Fx "${MS_ANDROID_AVD:?Set the isolated AVD name}"
  d shell am force-stop "$id"; bg=$(ports)
  d install --no-incremental -r "${MS_ANDROID_APK:?Set the test-signed APK path}"
  d shell am start -W -n "$id/.MainActivity"
  candidates() { comm -23 <(ports) <(printf '%s\n' "$bg" | sed '/^$/d' | sort -u); }
fi
nonce="probe-$os-$(date +%s)"
for i in {1..25}; do
  for port in $(candidates); do
    if [[ $os == android ]]; then forward=$(d forward tcp:0 "tcp:$port" | tr -d '\r'); fi
    url="http://127.0.0.1:${forward:-$port}"
    code=$(curl -sS --max-time 7 "$url/baseline/native-probe?nonce=$nonce" -o "$out/result.json" -w '%{http_code}' 2>/dev/null || true)
    if [[ -n "$forward" ]]; then d forward --remove "tcp:$forward"; forward=""; fi
    if [[ $code = 200 ]] && jq -e --arg p "$os" --arg n "$nonce" '.platform == $p and .nonce == $n' "$out/result.json" >/dev/null; then
      echo "PASS $os: $(cat "$out/result.json")"; exit 0
    fi
    if [[ $code = 503 || $code = 504 ]]; then cat "$out/result.json"; exit 2; fi
  done
  sleep 1
done
exit 1
