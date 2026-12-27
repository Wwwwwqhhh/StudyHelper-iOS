"""Read-only iOS resource, XCFramework and optional package parity checks."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import sys
from xml.etree import ElementTree
import zipfile

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / ".arkui-x/ios"
ASSETS = IOS / "arkui-x"
PROJECT = (IOS / "app.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
parser = argparse.ArgumentParser()
parser.add_argument("--packages", action="store_true", help="compare local APK, HAP and iOS main modules")
parser.add_argument("--device", action="store_true", help="also require native Xcode and signing settings")
args = parser.parse_args()
errors = []


def check(condition, message, native=False):
    if not condition:
        if native and not args.device:
            print("MAC:", message)
        else:
            errors.append(message)


def plist(path):
    return plistlib.loads(path.read_bytes())


def values(key):
    return re.findall(r'(?m)^\s*' + key + r'\s*=\s*"?([^";\n]*)"?;', PROJECT)


def framework(name, native=False):
    folder = IOS / "frameworks" / (name + ".xcframework")
    check("frameworks/" + folder.name in PROJECT, "Target reference missing: " + name)
    if not (folder / "Info.plist").is_file():
        check(False, "Missing " + folder.name, native)
        return
    variants = set()
    for item in plist(folder / "Info.plist")["AvailableLibraries"]:
        if item["SupportedPlatform"] != "ios":
            continue
        binary = folder / item["LibraryIdentifier"] / item["LibraryPath"]
        if binary.suffix == ".framework":
            binary = binary / binary.stem
        check(binary.is_file() and binary.stat().st_size > 0, "Missing binary " + str(binary))
        if "arm64" in item["SupportedArchitectures"]:
            variants.add(item.get("SupportedPlatformVariant", "device"))
    check({"simulator", "device"} <= variants, "Missing arm64 simulator or device slice: " + name)


def configuration():
    info = plist(IOS / "app/Info.plist")
    check(info["CFBundleDisplayName"] == "课间学伴", "Unexpected application name")
    for key in ("NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSLocalNetworkUsageDescription"):
        check(bool(info.get(key)), "Missing " + key)
    check(not info.get("NSAppTransportSecurity", {}).get("NSAllowsArbitraryLoads"), "Global ATS exception")
    check(len(values("MARKETING_VERSION")) == 4 and len(set(values("MARKETING_VERSION"))) == 1,
          "App and extension versions differ")
    groups = values("STUDYHELPER_APP_GROUP")
    check(len(groups) == 4 and len(set(groups)) == 1 and groups[0].startswith("group."), "App Group mismatch")
    for name in ("app/StudyHelper.entitlements", "ScheduleWidget/ScheduleWidget.entitlements"):
        check(plist(IOS / name).get("com.apple.security.application-groups") == ["$(STUDYHELPER_APP_GROUP)"],
              "Missing group entitlement in " + name)
        check(plist(IOS / Path(name).parent / "Info.plist").get("StudyHelperAppGroup") == "$(STUDYHELPER_APP_GROUP)",
              "Missing runtime group in " + name)
    teams = values("DEVELOPMENT_TEAM")
    check(bool(teams) and all(teams) and len(set(teams)) == 1, "Set the same development team for app and widget", True)
    check(sys.platform == "darwin" and shutil.which("xcodebuild"), "Xcode device build and signing still required", True)
    story = ElementTree.parse(IOS / "app/Base.lproj/LaunchScreen.storyboard")
    check(story.find(".//imageView[@image='LaunchIcon']") is not None, "Missing launch image")
    launch = IOS / "app/Assets.xcassets/LaunchIcon.imageset"
    image = json.loads((launch / "Contents.json").read_text(encoding="utf-8"))["images"][0]["filename"]
    check((launch / image).read_bytes() == (ROOT / "entry/src/main/resources/base/media/startIcon.png").read_bytes(),
          "Launch icon differs from shared source")


def resources():
    for file in ("entry/module.json", "entry/resources.index", "systemres/resources.index"):
        check((ASSETS / file).stat().st_size > 0, "Empty " + file)
    check(not (ASSETS / "entry_test").exists(), "Unexpected entry_test assets; rerun prepare-ios-assets.mjs")
    for name in ("ai-credentials.local.json", "ai-config.local.json", "sourceMaps.map"):
        check(not any(ASSETS.rglob(name)), "Unexpected local asset: " + name)
    abc = (ASSETS / "entry/ets/modules.abc").read_bytes()
    for marker in (b"StudyHelperIOS", b"IOSPageEvents", b"scheduleWidgetRefresh", b"IOSSpeechCapture",
                   b"IOSQuestionImage", b"scheduleWidgetTooLarge"):
        check(marker in abc, "Missing compiled adapter: " + marker.decode())
    compiled = ROOT / "entry/build/default/intermediates/loader_out/default/ets/modules.abc"
    if compiled.exists():
        check(abc == compiled.read_bytes(), "Stale iOS main module")
    if args.packages:
        for name, module in (
            (".arkui-x/android/app/build/outputs/apk/debug/app-debug.apk", "assets/arkui-x/entry/ets/modules.abc"),
            ("entry/build/default/outputs/default/entry-default-unsigned.hap", "ets/modules.abc")
        ):
            with zipfile.ZipFile(ROOT / name) as package:
                check(abc == package.read(module), "Main module differs: " + name)
    print("iOS modules.abc SHA-256", hashlib.sha256(abc).hexdigest())


for task in (configuration, resources, lambda: framework("sherpa-onnx"),
             lambda: framework("onnxruntime"), lambda: framework("libarkui_ios", native=True)):
    try:
        task()
    except (OSError, ValueError, KeyError, IndexError, ElementTree.ParseError,
            plistlib.InvalidFileException, zipfile.BadZipFile) as exc:
        errors.append(str(exc))
check((IOS / "frameworks/sherpa-onnx.xcframework/Headers/sherpa-onnx/c-api/c-api.h").is_file(),
      "Missing speech header")
for error in errors:
    print("ERROR:", error)
if errors:
    sys.exit(1)
print("Selected static checks passed. Native compilation and runtime behavior are not tested.")
