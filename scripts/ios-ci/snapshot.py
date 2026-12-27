"""Export only the compiled entry module from a local ArkTS build. Never export credentials."""
import hashlib
import sys
import subprocess
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[2]
archive = root / "scripts/ios-ci/entry.zip"
paths = ["entry/src/main/ets", "entry/src/main/resources", "entry/src/main/module.json5",
         "AppScope", "entry/build-profile.json5", "build-profile.json5", "entry/oh-package.json5"]
files = subprocess.check_output(["git", "ls-files", "-z", "--", *paths], cwd=root).split(b"\0")
digest = hashlib.sha256()
for name in sorted(filter(None, files)):
    data = (root / name.decode()).read_bytes()
    if b"\0" not in data:
        data = data.replace(b"\r\n", b"\n")
    digest.update(name + b"\0" + hashlib.sha256(data).digest())
stamp = digest.hexdigest().encode()

def allowed(name):
    return (name.startswith("entry/") and ".." not in name and "\\" not in name
            and not name.lower().endswith((".map", ".local.json", ".p12", ".mobileprovision")))

if len(sys.argv) == 2:
    entry = Path(sys.argv[1]).resolve()
    assert entry.name == "entry" and (entry / "ets/modules.abc").is_file()
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as dest:
        dest.comment = stamp
        for path in sorted(entry.rglob("*")):
            if path.is_file():
                name = path.relative_to(entry.parent).as_posix()
                if not allowed(name):
                    raise ValueError(name)
                dest.write(path, name)
with zipfile.ZipFile(archive) as src:
    if src.comment != stamp:
        raise SystemExit("ArkTS sources changed. Rebuild and refresh the iOS entry snapshot.")
    if not all(map(allowed, src.namelist())):
        raise ValueError("Invalid iOS snapshot")
    src.extractall(root / ".arkui-x/ios/arkui-x")
print("Verified ArkTS source fingerprint", stamp.decode())
