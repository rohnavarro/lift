#!/usr/bin/env bash
# Walks through one app in the simulator and saves its screenshots. macOS only.
#   scripts/ui_test.sh phone|watch
set -euo pipefail
case "${1:-}" in
phone) scheme=PhoneApp sdk=iphonesimulator platform="iOS Simulator" match="iPhone 16" bundle=dev.rodrigonava.lift ;;
watch) scheme=WatchApp sdk=watchsimulator platform="watchOS Simulator" match="Apple Watch" bundle=dev.rodrigonava.lift.watchkitapp ;;
*) echo "usage: $0 phone|watch" >&2; exit 1 ;;
esac
id=$(xcrun simctl list devices available -j | python3 -c "
import json, sys
devices = [d for r in json.load(sys.stdin)['devices'].values() for d in r if d['name'] == '$match' or '$match' == 'Apple Watch' and d['name'].startswith('$match')]
print(devices[-1]['udid'] if devices else '')")
# The app is for one iPhone 16; the runner doesn't always come with one.
[ -n "$id" ] || id=$(xcrun simctl create "$match" com.apple.CoreSimulator.SimDeviceType.iPhone-16)
xcrun simctl boot "$id" 2>/dev/null || true
out="screenshots/$1"; derived="build-ui-$1"
args=(-project Lift.xcodeproj -scheme "$scheme" -destination "platform=$platform,id=$id" -derivedDataPath "$derived")
xcodebuild build-for-testing "${args[@]}" -quiet
xcrun simctl bootstatus "$id" >/dev/null
xcrun simctl install "$id" "$derived/Build/Products/Debug-$sdk/$scheme.app"
data=$(xcrun simctl get_app_container "$id" "$bundle" data)
mkdir -p "$data/Documents" && cp -R UITests/Seed/ "$data/Documents/"
status=0
# The first tap after a simulator's first boot is sometimes highlighted and then ignored; a real bug fails twice.
xcodebuild test-without-building "${args[@]}" -retry-tests-on-failure -test-iterations 2 -resultBundlePath "$derived/result.xcresult" || status=$?
mkdir -p "$out"
xcrun xcresulttool export attachments --path "$derived/result.xcresult" --output-path "$out"
python3 - "$out" <<'PY'
import json, pathlib, re, sys
out = pathlib.Path(sys.argv[1])
for test in json.loads((out / "manifest.json").read_text()):
    for a in test["attachments"]:
        # Failed lookups are attached under names that artifact uploads reject.
        (out / a["exportedFileName"]).rename(out / re.sub(r'[":<>|*?/\r\n]', "", a["suggestedHumanReadableName"]))
PY
exit $status
