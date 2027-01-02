#!/bin/bash
# Capture the real first-launch iPhone screen without pairing a watch or supplying credentials.
set -euo pipefail
cd "$(dirname "$0")/../.."
output="$PWD/phone-preview"
work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/assistant-phone.XXXXXXXX")
phone=""
cleanup() {
  if [[ -n "$phone" ]]; then
    xcrun simctl shutdown "$phone" >/dev/null 2>&1 || true
    xcrun simctl delete "$phone" >/dev/null 2>&1 || true
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT

# Choose a fresh, ordinary-sized iPhone supported by the newest installed runtime.
xcrun simctl list -j > "$work/devices.json"
python3 - "$work/devices.json" > "$work/model.txt" <<'PY'
import json, re, sys

with open(sys.argv[1]) as f:
    inventory = json.load(f)
phones = [d for d in inventory["devicetypes"] if d["name"].startswith("iPhone ")]
phones.sort(key=lambda d: not re.fullmatch(r"iPhone \d+", d["name"]))
for runtime in sorted(inventory["runtimes"], reverse=True,
                      key=lambda r: tuple(map(int, r["version"].split(".")))):
    if (".iOS-" not in runtime["identifier"] or not runtime.get("isAvailable", True)
            or int(runtime["version"].split(".")[0]) < 17):
        continue
    supported = {d["identifier"] for d in runtime.get("supportedDeviceTypes", [])}
    for device in phones:
        if not supported or device["identifier"] in supported:
            print(device["identifier"], runtime["identifier"])
            sys.exit(0)
sys.exit("No compatible iPhone simulator with iOS 17 or later")
PY
read -r kind runtime < "$work/model.txt"
phone=$(xcrun simctl create "Assistant Phone Preview" "$kind" "$runtime")
xcrun simctl boot "$phone"

# Remove only the nested watch build from this isolated simulator project.
# Keep the phone's source, settings, assets and entitlements as declared in project.yml.
cp -R iOSApp Shared "$work/"
ruby -ryaml -e '
  spec = YAML.load_file("project.yml")
  %w[targets schemes].each { |key| spec[key] = {"WatchContainer" => spec.fetch(key).fetch("WatchContainer")} }
  spec["targets"]["WatchContainer"].delete("dependencies")
  puts YAML.dump(spec)
' > "$work/project.yml"
cd "$work"
xcodegen generate
xcodebuild -project WatchContainer.xcodeproj -scheme WatchContainer \
  -configuration Debug -destination "platform=iOS Simulator,id=$phone" \
  -derivedDataPath build -quiet build
app=build/Build/Products/Debug-iphonesimulator/WatchContainer.app
identifier=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" "$app"
launch=$(xcrun simctl launch "$phone" "$identifier" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN)
pid=${launch##* }
[[ "$pid" =~ ^[1-9][0-9]*$ ]]
sleep 4
kill -0 "$pid"
xcrun simctl io "$phone" screenshot --type=png phone.png
kill -0 "$pid"
test -s phone.png
sips -g pixelWidth -g pixelHeight phone.png
mkdir -p "$output"
cp model.txt phone.png "$output/"
