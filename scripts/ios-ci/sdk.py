"""Resolve ArkUI-X iOS dependencies from the official SDK in the CI checkout only."""
import hashlib
import json
import os
import plistlib
import subprocess
import sys
import zipfile
from pathlib import Path

URL = "https://contentcenter-drcn.dbankcdn.cn/pub_1/DevEcoSpace_1_900_9/6f/v3/x-GBbqu3So2gK5Y1dc-Blw/nxSlk9koR_-dKDUKV4c26Q.zip"
SHA = "ee213c09196d4f0433273b65b7c6665083fbb7cef186257fe4bba382744fc9d0"
archive = Path(sys.argv[1])
if not archive.exists():
    archive.parent.mkdir(exist_ok=True, parents=True)
    subprocess.run(["curl", "-fsSL", "--retry", "3", "--max-time", "480", "--proto", "=https",
                    "-o", str(archive), URL], check=True)
digest = hashlib.sha256()
with archive.open("rb") as src:
    for data in iter(lambda: src.read(1048576), b""):
        digest.update(data)
if digest.hexdigest() != SHA:
    raise ValueError("Invalid ArkUI-X SDK checksum")

sdk = zipfile.ZipFile(archive)
modules = {}
for base in ("engine", "plugins/api", "plugins/component"):
    for item in json.loads(sdk.read(f"arkui-x/{base}/apiConfig.json")):
        modules[item["module"]] = (base, item)
pending = ("engine/arkui arkui-x.bridge Checkbox " + " ".join("ohos." + name for name in """
data.relationalStore data.preferences abilityAccessCtrl deviceInfo display file.fs file.streamrw
file.streamhash file.hash hilog net.http request url worker util util.stream web.webview
security.cryptoFramework multimedia.audio multimedia.image file.picker file.photoAccessHelper
data.dataSharePredicates""".split())).split()
visited = set()
libraries = {}
while pending:
    module = pending.pop()
    if module in visited:
        continue
    visited.add(module)
    base, item = modules[module]
    pending.extend(item.get("deps", {}).get("ios", []))
    for lib in item.get("library", {}).get("ios", []):
        path = "arkui-x/" + base + "/" + lib.replace("build_modes", "ios-release")
        libraries[Path(path).name] = path

ios = Path(".arkui-x/ios")
project = ios / "app.xcodeproj/project.pbxproj"
text = project.read_text(encoding="utf8")
original = text.splitlines(True)
prefixes = {"arkui-x/engine/systemres/": ios / "arkui-x/systemres"}
for name, folder in sorted(libraries.items()):
    info = plistlib.loads(sdk.read(folder + "/Info.plist"))
    variants = {i.get("SupportedPlatformVariant", "device") for i in info["AvailableLibraries"]
                if i["SupportedPlatform"] == "ios" and "arm64" in i["SupportedArchitectures"]}
    if not {"device", "simulator"} <= variants:
        raise ValueError(name + " missing an arm64 slice")
    prefixes[folder + "/"] = ios / "frameworks" / name
    if name == "libarkui_ios.xcframework":
        continue
    # Mirror the engine's link and embed build phases, with unique Xcode object IDs.
    for line in original:
        if "libarkui_ios.xcframework" not in line or "HEADER_SEARCH" in line:
            continue
        copy = line.replace("libarkui_ios.xcframework", name)
        for key in ("DF9C1B5D28B9FC3A005DCF58", "89E41E4629F505CD0004F33E", "89E41E4729F505CD0004F33E"):
            copy = copy.replace(key, hashlib.sha256((key+name).encode()).hexdigest()[:24].upper())
        if copy != line:
            text = text.replace(line, line + copy, 1)
print("SDK 26.0.0.28:", len(libraries), "frameworks")
if "--verify" in sys.argv:
    sys.exit()
if not os.environ.get("GITHUB_ACTIONS"):
    raise SystemExit("Only patch an ephemeral Actions checkout")
for file in sdk.namelist():
    if file.endswith("/") or ".." in Path(file).parts:
        continue
    for prefix, dest in prefixes.items():
        if file.startswith(prefix):
            target = dest / file[len(prefix):]
            target.parent.mkdir(exist_ok=True, parents=True)
            target.write_bytes(sdk.read(file))
            if target.parent.suffix == ".framework" and target.stem == target.parent.stem:
                target.chmod(0o755)
            break
project.write_text(text, encoding="utf8")
