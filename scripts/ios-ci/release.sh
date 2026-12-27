#!/bin/bash
set -euo pipefail
device=$1
export MAESTRO_CLI_NO_ANALYTICS=1
export MAESTRO_DRIVER_STARTUP_TIMEOUT=240000
curl -fsSL --retry 3 -o "$RUNNER_TEMP/maestro.zip" https://github.com/mobile-dev-inc/Maestro/releases/download/cli-2.14.0/maestro.zip
echo "8ec4d45b57d8fe1cabac5063fba93fe8badd1b0768a01918be2c192b28b96500  $RUNNER_TEMP/maestro.zip" | shasum -a 256 --check
unzip -q "$RUNNER_TEMP/maestro.zip" -d "$RUNNER_TEMP/cli"
chmod +x "$RUNNER_TEMP/cli/maestro/bin/maestro"
xcrun simctl install "$device" "$RUNNER_TEMP/iphonesimulator/products/app.app"
xcrun simctl launch "$device" com.hdukk.studyhelper
sleep 10
xcrun simctl io "$device" screenshot report/first-launch.png
"$RUNNER_TEMP/cli/maestro/bin/maestro" --device "$device" test --test-output-dir "$PWD/report/maestro" scripts/ios-ci/release.yaml
swiftc scripts/ios-ci/read-screen.swift -o "$RUNNER_TEMP/read-screen"
result=0
for name in home schedule next-cold restart; do
  file=$(find report -name "$name.png" -print -quit)
  test -s "$file"
  "$RUNNER_TEMP/read-screen" "$file" | tee "report/$name.txt"
  if tr -d '[:space:]' < "report/$name.txt" | grep -Eiq 'Openin|CancelOpen|取消打开|是否打开'; then
    echo "::error::System confirmation still visible on $name"
    result=1
    continue
  fi
  pattern='历史会话|发送消息给学伴|你可以做什么|模拟对话'
  case "$name" in
    schedule|next-cold) pattern='尚未导入课表|还没到这里|导入课表|你的课程' ;;
  esac
  tr -d '[:space:]' < "report/$name.txt" | grep -Eq "$pattern" || {
    echo "::error::Unexpected app screen $name"; result=1; continue;
  }
  echo "PASS $name"
done
exit "$result"
