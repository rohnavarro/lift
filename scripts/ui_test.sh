#!/usr/bin/env bash
# Walks through one app in the simulator and saves its screenshots. macOS only.
#   scripts/ui_test.sh phone|watch [xcodebuild test options, like -only-testing:PhoneUITests/PhoneTests/testPenaltyDay]
#   scripts/ui_test.sh film    each test of FilmTests, with the app moving, to its own video in screenshots/film
set -euo pipefail
case "${1:-}" in
phone|film) scheme=PhoneApp sdk=iphonesimulator platform="iOS Simulator" match="iPhone 16" bundle=dev.rodrigonava.lift ;;
watch) scheme=WatchApp sdk=watchsimulator platform="watchOS Simulator" match="Apple Watch" bundle=dev.rodrigonava.lift.watchkitapp ;;
*) echo "usage: $0 phone|watch|film [test options]" >&2; exit 1 ;;
esac
id=$(xcrun simctl list devices available -j | python3 -c "
import json, sys
devices = [d for r in json.load(sys.stdin)['devices'].values() for d in r if d['name'] == '$match' or '$match' == 'Apple Watch' and d['name'].startswith('$match')]
print(devices[-1]['udid'] if devices else '')")
# The app is for one iPhone 16; the runner doesn't always come with one.
[ -n "$id" ] || id=$(xcrun simctl create "$match" com.apple.CoreSimulator.SimDeviceType.iPhone-16)
# The first boot takes minutes and xcodebuild waits for it, unless it builds for no simulator in particular.
xcrun simctl bootstatus "$id" -b >/dev/null & boot=$!
out="screenshots/$1"; derived="build-ui-$1"; shift
args=(-project Lift.xcodeproj -scheme "$scheme" -derivedDataPath "$derived")
xcodebuild build-for-testing "${args[@]}" -destination "generic/platform=$platform" ARCHS=arm64 -quiet
echo "built after ${SECONDS}s"
wait "$boot"
echo "booted after ${SECONDS}s"
xcrun simctl install "$id" "$derived/Build/Products/Debug-$sdk/$scheme.app"
data=$(xcrun simctl get_app_container "$id" "$bundle" data)
mkdir -p "$data/Documents" && cp -R UITests/Seed/ "$data/Documents/"
status=0
if [ "$out" = screenshots/film ]; then
  mkdir -p "$out"
  # The question would cover the first video.
  xcrun simctl privacy "$id" grant location "$bundle"
  # Sorted, the workout comes last: the Live Activity it leaves wakes the app without the test's arguments.
  for test in $(sed -n 's/.*func \(test[A-Za-z]*\).*/\1/p' UITests/Phone/FilmTests.swift | sort); do
    xcrun simctl io "$id" recordVideo --codec h264 --force "$out/$test.mp4" & camera=$!
    xcodebuild test-without-building "${args[@]}" -destination "platform=$platform,id=$id" "-only-testing:PhoneUITests/FilmTests/$test" || status=$?
    # An interrupt, not a kill: the file is only finished then.
    kill -INT "$camera"; wait "$camera" || true
  done
  exit $status
fi
# The first tap after a simulator's first boot is sometimes highlighted and then ignored; a real bug fails twice.
xcodebuild test-without-building "${args[@]}" -destination "platform=$platform,id=$id" "$@" -retry-tests-on-failure -test-iterations 2 -resultBundlePath "$derived/result.xcresult" || status=$?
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
