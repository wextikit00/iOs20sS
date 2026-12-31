#!/usr/bin/env python3
"""Generate the rootless app metadata and ElleKit filter."""
from pathlib import Path
import plistlib
import sys


def save(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("wb") as file:
        plistlib.dump(data, file, sort_keys=False)


root = Path(sys.argv[1])
save(root / "usr/lib/TweakInject/iOs20sS.plist", {"Filter": {"Bundles": ["com.apple.springboard"]}})
save(root / "usr/lib/TweakInject/iOs20sSFonts.plist", {"Filter": {"Bundles": ["com.apple.UIKit"]}})
save(root / "usr/lib/TweakInject/iOs20sSAlarm.plist", {
    "Filter": {
        "Bundles": ["com.apple.springboard", "com.apple.mobiletimer"],
        "Executables": ["mobiletimerd"],
    }
})
save(root / "Applications/iOs20sS.app/Info.plist", {
    "CFBundleIdentifier": "com.meow.ios20ss.app",
    "CFBundleName": "iOs20sS", "CFBundleDisplayName": "iOs20sS",
    "CFBundleExecutable": "iOs20sS", "CFBundlePackageType": "APPL",
    "CFBundleVersion": "29", "CFBundleShortVersionString": "0.7.1",
    "MinimumOSVersion": "16.7.4", "UIDeviceFamily": [1],
    "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["AppIcon60"]}},
    "UILaunchScreen": {}, "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait"],
    "LSRequiresIPhoneOS": True,
})
