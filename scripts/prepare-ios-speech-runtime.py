"""Install the pinned iOS speech libraries without Xcode or Windows symlink privileges."""
import hashlib
import os
from pathlib import Path, PurePosixPath
import plistlib
import shutil
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / ".arkui-x/ios/frameworks"
ARCHIVE = ROOT / ".local/sherpa-downloads/sherpa-onnx-v1.12.17-ios.tar.bz2"
URL = "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.12.17/" + ARCHIVE.name
SHA256 = "5d7394a0fe65b7f9c4fbc5a1aa4f3b61c2254ac84078a30ae5f52831c7ae84ae"
FOLDERS = ("sherpa-onnx.xcframework", "onnxruntime.xcframework")


def verified(path):
    return path.is_file() and hashlib.sha256(path.read_bytes()).hexdigest() == SHA256


def prepare_archive():
    if verified(ARCHIVE):
        return
    ARCHIVE.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ARCHIVE.parent) as tmp:
        download = Path(tmp) / ARCHIVE.name
        subprocess.run(["curl", "--fail", "--location", "--proto", "=https", "--retry", "2",
                        "--output", str(download), URL], check=True)
        if not verified(download):
            raise ValueError("iOS speech archive SHA-256 mismatch")
        download.replace(ARCHIVE)


def unpack(stage):
    # The archive also contains a symlink to the versioned ONNX directory.
    # Read only regular files and recreate the static library aliases locally.
    with tarfile.open(ARCHIVE, "r|bz2") as archive:
        for member in archive:
            parts = PurePosixPath(member.name).parts
            if not member.isfile() or ".." in parts:
                continue
            folder = next((name for name in FOLDERS if name in parts), None)
            if not folder:
                continue
            path = stage.joinpath(*parts[parts.index(folder):])
            path.parent.mkdir(parents=True, exist_ok=True)
            with archive.extractfile(member) as content, path.open("wb") as output:
                shutil.copyfileobj(content, output)
    for folder in FOLDERS:
        package = stage / folder
        info = plistlib.loads((package / "Info.plist").read_bytes())
        variants = set()
        for lib in info["AvailableLibraries"]:
            base = package / lib["LibraryIdentifier"]
            for binary in base.glob("*.a"):
                alias = base / ("lib" + binary.name)
                if not binary.name.startswith("lib") and not alias.exists():
                    try:
                        os.link(binary, alias)
                    except OSError:
                        shutil.copyfile(binary, alias)
            if not (base / lib["LibraryPath"]).stat().st_size:
                raise ValueError("Empty library in " + folder)
            if folder == "sherpa-onnx.xcframework":
                binary_data = (base / lib["LibraryPath"]).read_bytes()
                if b"TTS is not enabled. Please rebuild sherpa-onnx" in binary_data:
                    raise ValueError("iOS speech runtime was built without TTS")
            if lib["SupportedPlatform"] == "ios" and "arm64" in lib["SupportedArchitectures"]:
                variants.add(lib.get("SupportedPlatformVariant", "device"))
        if not {"device", "simulator"} <= variants:
            raise ValueError("Missing arm64 iOS slices in " + folder)
    package = stage / FOLDERS[0]
    if not (package / "Headers").exists():
        device_headers = package / "ios-arm64/Headers"
        simulator_headers = package / "ios-arm64_x86_64-simulator/Headers"
        for header in device_headers.rglob("*.h"):
            if header.read_bytes() != (simulator_headers / header.relative_to(device_headers)).read_bytes():
                raise ValueError("iOS device and simulator headers differ")
        shutil.copytree(device_headers, package / "Headers")
    if not (package / "Headers/sherpa-onnx/c-api/c-api.h").is_file():
        raise ValueError("Missing sherpa-onnx C API")


def main():
    prepare_archive()
    DEST.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DEST) as tmp:
        stage = Path(tmp)
        unpack(stage)
        for folder in FOLDERS:
            if (DEST / folder).exists():
                shutil.copytree(stage / folder, DEST / folder, dirs_exist_ok=True)
            else:
                (stage / folder).rename(DEST / folder)
            print("Prepared iOS device and simulator libraries:", folder)


if __name__ == "__main__":
    main()
