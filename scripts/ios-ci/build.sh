#!/bin/bash
set -euo pipefail
sdk=$1
case "$sdk" in
  iphoneos)
    flags=(CODE_SIGNING_ALLOWED=NO)
    variant=unsigned
    if [[ "${2:-}" == adhoc ]]; then
      flags=("CODE_SIGN_IDENTITY=Apple Distribution")
      variant=AdHoc
    fi ;;
  iphonesimulator) flags=(CODE_SIGN_IDENTITY=-) ;;
  *) exit 2 ;;
esac
mkdir -p report packages
arch=arm64
if [[ "$sdk" == iphonesimulator ]]; then arch=$(uname -m); fi
case "$arch" in arm64|x86_64) ;; *) echo "Unsupported architecture: $arch"; exit 2 ;; esac
xcodebuild -project .arkui-x/ios/app.xcodeproj -target app -configuration Release \
  -sdk "$sdk" ARCHS="$arch" ONLY_ACTIVE_ARCH=NO ENABLE_USER_SCRIPT_SANDBOXING=NO \
  SYMROOT="$RUNNER_TEMP/$sdk/build" OBJROOT="$RUNNER_TEMP/$sdk/obj" \
  CONFIGURATION_BUILD_DIR="$RUNNER_TEMP/$sdk/products" "${flags[@]}" build \
  > "report/$sdk.log" 2>&1 || {
    grep -E 'error:|undefined symbols|Undefined symbols|fatal error' "report/$sdk.log" | head -60 || true
    tail -25 "report/$sdk.log"
    exit 1
  }
app="$RUNNER_TEMP/$sdk/products/app.app"
test -s "$app/app"
test -s "$app/PlugIns/ScheduleWidget.appex/ScheduleWidget"
test -s "$app/arkui-x/entry/ets/modules.abc"
test -d "$app/Frameworks/libbridge.framework"
if [[ "$sdk" == iphoneos ]]; then
  if [[ "$variant" == AdHoc ]]; then
    test -s "$app/embedded.mobileprovision"
    test -s "$app/PlugIns/ScheduleWidget.appex/embedded.mobileprovision"
    codesign --verify --deep --strict "$app"
  fi
  mkdir -p "$RUNNER_TEMP/Payload"
  ditto "$app" "$RUNNER_TEMP/Payload/app.app"
  package="packages/StudyHelper-$variant.ipa"
  ditto -c -k --keepParent "$RUNNER_TEMP/Payload" "$package"
else
  package=packages/StudyHelper-simulator.app.zip
  ditto -c -k --keepParent "$app" "$package"
fi
IOS_SIMULATOR_ARCH="$arch" python3 scripts/ios-ci/verify.py "$package"
