#!/bin/bash
set -euo pipefail
bundle=com.hdukk.studyhelper
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys,os
items=json.load(sys.stdin)["devices"]
print(next(d["udid"] for r in sorted(items,key=lambda r:(os.getenv("RUN_XCODE_DIAGNOSTICS")=="true" and ".iOS-18-" in r,r),reverse=True) if ".iOS-" in r for d in items[r] if d["name"].startswith("iPhone")))')
echo "Simulator $device"
xcrun simctl list runtimes
if [[ "${1:-}" == start ]]; then xcrun simctl boot "$device"; exit 0; fi
xcrun simctl bootstatus "$device" -b
xcrun simctl io "$device" screenshot report/boot.png
if [[ "${RUN_XCODE_DIAGNOSTICS:-false}" != true ]]; then
  exec bash scripts/ios-ci/release.sh "$device"
fi
if ! ruby -rxcodeproj -e 'puts Xcodeproj::VERSION'; then
  gem install xcodeproj -v 1.27.0 --user-install --no-document
fi
ruby scripts/ios-ci/ui.rb
# XCUIApplication.open relaunches the app. Send both links via SpringBoard.
deliver_links() {
  local data="$HOME/Library/Developer/CoreSimulator/Devices/$device/data/Containers/Data/Application"
  local route url
  for route in schedule next; do
    until compgen -G "$data/*/tmp/studyhelper-$route.request" > /dev/null; do sleep 1; done
    url=studyhelper://schedule
    if [[ "$route" == next ]]; then url+=/next; fi
    echo "Opening $url via simctl"
    xcrun simctl openurl "$device" "$url"
  done
}
deliver_links &
links=$!
collect() {
  kill "$links" 2>/dev/null || true
  local result="$RUNNER_TEMP/tests.xcresult"
  if [[ -d "$result" ]]; then
    xcrun xcresulttool get test-results summary --path "$result" | tee report/tests.json || true
    xcrun xcresulttool export attachments --path "$result" --output-path report/screens || true
  fi
  xcrun simctl io "$device" screenshot report/final.png || true
  xcrun simctl spawn "$device" log show --last 15m --style compact --predicate 'process == "app"' > report/app.log
  if grep -F 'Main Thread Checker: UI API called on a background thread' report/app.log; then exit 1; fi
}
trap collect EXIT
xcodebuild test -project .arkui-x/ios/app.xcodeproj -scheme CloudUITests \
  -configuration Release -destination "platform=iOS Simulator,id=$device,arch=$(uname -m)" \
  -parallel-testing-enabled NO -resultBundlePath "$RUNNER_TEMP/tests.xcresult" \
  -derivedDataPath "$RUNNER_TEMP/ui" -quiet ENABLE_USER_SCRIPT_SANDBOXING=NO \
  CODE_SIGN_IDENTITY=- ONLY_ACTIVE_ARCH=YES
