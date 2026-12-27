"""Configure Xcode manual Ad Hoc signing only in the isolated, opt-in signing job."""
import base64
import datetime
import hashlib
import os
from pathlib import Path
import plistlib
import re
import secrets
import subprocess

if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("GITHUB_EVENT_NAME") != "workflow_dispatch":
    raise SystemExit("Signing requires an explicit manual run")
temp = Path(os.environ["RUNNER_TEMP"])
certificate = temp / "identity.p12"
chain = temp / "signing.keychain-db"
key = secrets.token_hex(24)

def security(*args):
    # Avoid including command arguments (passwords) in exception logs.
    result = subprocess.run(["security", *map(str, args)], stdout=subprocess.PIPE)
    if result.returncode:
        raise SystemExit("Keychain operation failed: " + args[0])
    return result.stdout

def decode(name):
    return base64.b64decode("".join(os.environ[name].split()), validate=True)

certificate.write_bytes(decode("IOS_P12_BASE64"))
certificate.chmod(0o600)
security("create-keychain", "-p", key, chain)
security("unlock-keychain", "-p", key, chain)
security("import", certificate, "-P", os.environ["IOS_P12_PASSWORD"], "-T", "/usr/bin/codesign", "-k", chain)
certificate.unlink()
security("set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", key, chain)
security("list-keychains", "-d", "user", "-s", chain)
identities = security("find-identity", "-v", "-p", "codesigning", chain).decode()
profiledir = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
profiledir.mkdir(parents=True, exist_ok=True)
project = Path(".arkui-x/ios/app.xcodeproj/project.pbxproj")
text = project.read_text()
team = None
targets = None
for suffix, secret in [("", "IOS_APP_PROFILE_BASE64"), (".ScheduleWidget", "IOS_WIDGET_PROFILE_BASE64")]:
    bundle = "com.hdukk.studyhelper" + suffix
    path = temp / (bundle + ".mobileprovision")
    path.write_bytes(decode(secret))
    profile = plistlib.loads(security("cms", "-D", "-i", path))
    ent = profile["Entitlements"]
    team = team or profile["TeamIdentifier"][0]
    devices = set(profile.get("ProvisionedDevices", []))
    targets = devices if targets is None else targets.intersection(devices)
    uuid = profile["UUID"]
    if not (targets and re.fullmatch(r"[A-Fa-f0-9-]{36}", uuid)
            and re.fullmatch(r"[0-9A-Z]{10}", team) and team in profile["TeamIdentifier"]
            and ent["application-identifier"] == profile["ApplicationIdentifierPrefix"][0] + "." + bundle
            and "group.com.hdukk.studyhelper" in ent.get("com.apple.security.application-groups", [])
            and not ent.get("get-task-allow", False)
            and profile["ExpirationDate"] > datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
            and any(hashlib.sha1(cert).hexdigest().upper() in identities for cert in profile["DeveloperCertificates"])):
        raise SystemExit("Invalid Ad Hoc distribution settings for " + bundle)
    path.replace(profiledir / (uuid + ".mobileprovision"))
    setting = f'PRODUCT_BUNDLE_IDENTIFIER = {bundle}; DEVELOPMENT_TEAM = {team}; PROVISIONING_PROFILE = "{uuid}";'
    text, count = re.subn(r'PRODUCT_BUNDLE_IDENTIFIER = "?' + re.escape(bundle) + r'"?;', setting, text)
    if count != 2:
        raise SystemExit("Unexpected Xcode configurations for " + bundle)
project.write_text(text.replace('DEVELOPMENT_TEAM = "";', '').replace('PROVISIONING_PROFILE_SPECIFIER = "";', '')
                   .replace('CODE_SIGN_STYLE = Automatic;', 'CODE_SIGN_STYLE = Manual;')
                   .replace('"Apple Development"', '"Apple Distribution"'))
