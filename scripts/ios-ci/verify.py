"""Verify device/simulator platform from Mach-O load commands, including the widget."""
import hashlib
from pathlib import Path
import plistlib
import struct
import sys
import zipfile

def platform(binary):
    if binary[:4] == b"\xca\xfe\xba\xbe":
        for index in range(struct.unpack_from(">I", binary, 4)[0]):
            cpu, _, start, length, _ = struct.unpack_from(">5I", binary, 8 + 20 * index)
            if cpu == 0x100000C:
                return platform(binary[start:start+length])
    magic, cpu = struct.unpack_from("<II", binary)
    if (magic, cpu) != (0xfeedfacf, 0x100000C):
        raise ValueError("Expected arm64 Mach-O")
    pos = 32
    for _ in range(struct.unpack_from("<I", binary, 16)[0]):
        cmd, size = struct.unpack_from("<II", binary, pos)
        if cmd == 0x32:
            return struct.unpack_from("<I", binary, pos+8)[0]
        pos += size
    raise ValueError("Missing platform")

for filename in sys.argv[1:]:
    file = Path(filename)
    device = file.suffix == ".ipa"
    prefix = "Payload/app.app/" if device else "app.app/"
    with zipfile.ZipFile(file) as src:
        for folder, identifier in [("", "com.hdukk.studyhelper"),
                                   ("PlugIns/ScheduleWidget.appex/", "com.hdukk.studyhelper.ScheduleWidget")]:
            info = plistlib.loads(src.read(prefix + folder + "Info.plist"))
            if info["CFBundleIdentifier"] != identifier or info["StudyHelperAppGroup"] != "group.com.hdukk.studyhelper":
                raise ValueError(identifier)
            if platform(src.read(prefix + folder + info["CFBundleExecutable"])) != (2 if device else 7):
                raise ValueError("Wrong platform " + identifier)
            print(identifier, info["CFBundleShortVersionString"], "arm64", info["DTPlatformName"])
        for lib in ("libarkui_ios", "libbridge", "libdata_relationalstore", "libweb_webview"):
            src.getinfo(prefix + f"Frameworks/{lib}.framework/{lib}")
        if any(n.endswith((".local.json", ".p12", ".map")) for n in src.namelist()):
            raise ValueError("Unexpected local credentials or maps")
        abc = src.read(prefix + "arkui-x/entry/ets/modules.abc")
        with zipfile.ZipFile(Path(__file__).with_name("entry.zip")) as snapshot:
            if abc != snapshot.read("entry/ets/modules.abc"):
                raise ValueError("Stale entry")
            print("modules.abc SHA-256", hashlib.sha256(abc).hexdigest())
            raw = Path(__file__).resolve().parents[2] / "entry/src/main/resources/rawfile"
            pdf = raw / "knowledge-pdf"
            files = sorted(f for f in pdf.rglob("*") if f.is_file())
            if not files:
                raise ValueError("No knowledge PDF sources")
            for f in files:
                name = "entry/resources/rawfile/" + f.relative_to(raw).as_posix()
                payload = src.read(prefix + "arkui-x/" + name)
                if payload != snapshot.read(name):
                    raise ValueError("Missing or stale payload " + name)
                source = f.read_bytes()
                if payload != source and (b"\0" in source or payload.replace(b"\r\n",b"\n") != source.replace(b"\r\n",b"\n")):
                    raise ValueError("Outdated PDF source " + name)
            print("Verified knowledge PDF resources against sources:", len(files))
        print(file.name, hashlib.sha256(file.read_bytes()).hexdigest())
