#!/usr/bin/env bash

set -euo pipefail
if [[ "$(uname -s)" != Darwin ]]; then
  echo "此脚本需要 macOS 和 Xcode；不能在 Windows 上构建 iOS 运行库。" >&2
  exit 1
fi
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version=v1.12.17
source_root="$repo_root/.local/sherpa-ios-$version"
destination="$repo_root/.arkui-x/ios/frameworks"
for command in git cmake wget xcodebuild; do
  command -v "$command" >/dev/null || { echo "缺少工具: $command" >&2; exit 1; }
done
if [[ ! -d "$source_root/.git" ]]; then
  git clone --depth 1 --branch "$version" https://github.com/k2-fsa/sherpa-onnx.git "$source_root"
fi
if [[ "$(git -C "$source_root" describe --tags --exact-match)" != "$version" ]] ||
   [[ -n "$(git -C "$source_root" status --porcelain)" ]]; then
  echo "运行库源码版本不符或包含本地修改，请检查 $source_root" >&2
  exit 1
fi
cd "$source_root"
bash build-ios.sh
mkdir -p "$destination"

ditto build-ios/sherpa-onnx.xcframework "$destination/sherpa-onnx.xcframework"
ditto build-ios/ios-onnxruntime/onnxruntime.xcframework "$destination/onnxruntime.xcframework"
echo "iOS 运行库已准备；Paraformer 模型仍由用户在应用内按需下载。"
