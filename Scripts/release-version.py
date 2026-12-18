"""Read the GNUstep release number from the commit being packaged."""
import plistlib
import re
import subprocess

data = subprocess.check_output(["git", "show", "HEAD:BeanInfo.plist"])
version = plistlib.loads(data).get("CFBundleVersion")
if not isinstance(version, str) or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
    raise SystemExit("Missing or invalid CFBundleVersion in BeanInfo.plist (expected X.Y.Z)")
print(version)
