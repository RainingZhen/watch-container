#!/bin/bash
# Run in the preview job's independent checkout. Never change the device IPA.
set -euo pipefail
mkdir -p preview
xcodebuild -version | tee preview/xcode.txt
xcrun simctl list runtimes -j > preview/runtimes.json
if ! grep -q 'SimRuntime.watchOS-' preview/runtimes.json; then
  xcodebuild -downloadPlatform watchOS
  xcrun simctl list runtimes -j > preview/runtimes.json
fi
xcrun simctl list devicetypes -j > preview/devices.json
python3 .github/scripts/preview-devices.py
identifier=com.zhen.watchcontainer.watchkitapp
watch=""
while read -r kind runtime; do
  echo "Trying $kind with $runtime"
  if watch=$(xcrun simctl create "Assistant Preview 45mm" "$kind" "$runtime"); then
    echo "$kind $runtime" | tee preview/model.txt
    break
  fi
  watch=""
done < preview/candidates.txt
test -n "$watch"
xcrun simctl boot "$watch"
trap 'xcrun simctl shutdown "$watch" >/dev/null 2>&1 || true' EXIT

# The preview simulator has no paired phone. Only change the generated plist in
# this job, leaving the companion target, signing and shared container untouched.
cp modules.json WatchApp/preview-modules.json
xcodegen generate
plist=WatchApp/Info.plist
plutil -remove WKCompanionAppBundleIdentifier "$plist"
plutil -insert WKWatchOnly -bool YES "$plist"
xcodebuild -project WatchContainer.xcodeproj -scheme WatchContainerWatch \
  -configuration Debug -destination "platform=watchOS Simulator,id=$watch" \
  -derivedDataPath build-preview -quiet build
app=build-preview/Build/Products/Debug-watchsimulator/WatchContainerWatch.app
test -s "$app/preview-modules.json"
xcrun simctl bootstatus "$watch" -b
xcrun simctl install "$watch" "$app"
container=$(xcrun simctl get_app_container "$watch" "$identifier" data)
marker="$container/tmp/selected-page"
mkdir -p preview/pages
while read -r number page <&3; do
  echo "Capturing $number $page"
  base="$page"
  scene=""
  case "$page" in
    cooking-detail) base=cooking; scene="$page" ;;
    todo-detail) base=todo; scene="$page" ;;
    order|glance-mid|setup) base=glance; scene="$page" ;;
    scrub|weather-*) base=weather; scene="$page" ;;
    rail-hours|rail-seconds|rail-open|launcher) base=rail-ticket; scene="$page" ;;
    parcel-*) base=parcel; scene="$page" ;;
  esac
  SIMCTL_CHILD_WATCH_PREVIEW_PAGE="$base" SIMCTL_CHILD_WATCH_PREVIEW_SCENE="$scene" xcrun simctl launch \
    --terminate-running-process "$watch" "$identifier"
  for ((n=0;n<90;n++)); do
    if [[ -f "$marker" && $(cat "$marker") == "$page" ]]; then break; fi
    sleep 0.5
  done
  if [[ ! -f "$marker" || $(cat "$marker") != "$page" ]]; then
    xcrun simctl io "$watch" screenshot "preview/failed-$page.png" || true
    echo "::error::Timed out waiting for $page"
    exit 1
  fi
  sleep 2
  test "$(cat "$marker")" = "$page"
  png="preview/pages/$number-$page.png"
  xcrun simctl io "$watch" screenshot --type=png "$png"
  sips -g pixelWidth -g pixelHeight "$png"
  if [[ "$page" == "rail-seconds" ]]; then
    before=$(cat "$container/tmp/rail-display")
    sleep 3
    xcrun simctl io "$watch" screenshot --type=png preview/pages/18-rail-later.png
    after=$(cat "$container/tmp/rail-display")
    printf '%s -> %s\n' "$before" "$after" | tee preview/clock.txt
    [[ "$before" =~ ^0[0-5]:[0-5][0-9]$ && "$after" =~ ^0[0-5]:[0-5][0-9]$ && "$after" < "$before" ]]
  fi
done 3< preview/pages.txt
python3 .github/scripts/preview-devices.py --verify
