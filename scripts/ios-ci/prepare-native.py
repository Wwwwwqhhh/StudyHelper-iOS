"""Apply header/link compatibility only in the disposable macOS build checkout."""
from pathlib import Path
root=Path(__file__).resolve().parents[2]
for name in ["AppDelegate.m","StudyHelperIOSBridge.mm"]:
 p=root/".arkui-x/ios/app"/name
 text=p.read_text(encoding="utf-8")
 p.write_text(text.replace("@import UserNotifications;","#import <UserNotifications/UserNotifications.h>"),encoding="utf-8")
p=root/".arkui-x/ios/app.xcodeproj/project.pbxproj"
text=p.read_text(encoding="utf-8")
p.write_text(text.replace('"-framework", WebKit, );','"-framework", WebKit, "-framework", UserNotifications, );'),encoding="utf-8")
print("Prepared notification header and framework build compatibility; no runtime/UI changes.")
