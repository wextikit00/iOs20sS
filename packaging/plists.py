#!/usr/bin/env python3
"""Generate the rootless app metadata and ElleKit filter."""
from pathlib import Path
import plistlib
import sys


def save(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("wb") as file:
        plistlib.dump(data, file, sort_keys=False)


def load_sdk_metadata(sdk_path: Path):
    meta = {}
    sdk_settings = sdk_path / "SDKSettings.plist"
    if sdk_settings.is_file():
        with sdk_settings.open("rb") as file:
            data = plistlib.load(file)
        canonical = data.get("CanonicalName")
        if isinstance(canonical, str) and canonical:
            meta["DTSDKName"] = canonical
        platform = (data.get("DefaultProperties") or {}).get("PLATFORM_NAME")
        if isinstance(platform, str) and platform:
            meta["DTPlatformName"] = platform
    sys_version = sdk_path / "System/Library/CoreServices/SystemVersion.plist"
    if sys_version.is_file():
        with sys_version.open("rb") as file:
            data = plistlib.load(file)
        build = data.get("ProductBuildVersion")
        if isinstance(build, str) and build:
            meta["DTSDKBuild"] = build
            meta["DTPlatformBuild"] = build
    return meta


root = Path(sys.argv[1])
sdk = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).resolve().parent.parent / ".build/sdks/iPhoneOS16.5.sdk"
save(root / "usr/lib/TweakInject/iOs20sS.plist", {"Filter": {"Bundles": ["com.apple.springboard"]}})
save(root / "usr/lib/TweakInject/iOs20sSFonts.plist", {"Filter": {"Bundles": ["com.apple.UIKit"]}})
save(root / "usr/lib/TweakInject/iOs20sSAlarm.plist", {
    "Filter": {
        "Bundles": ["com.apple.springboard", "com.apple.mobiletimer"],
        "Executables": ["mobiletimerd"],
    }
})
save(root / "usr/lib/TweakInject/iOs20sSAdBlock.plist", {
    "Filter": {
        "Bundles": ["com.apple.Foundation", "com.apple.CFNetwork"],
    }
})
info = {
    "CFBundleIdentifier": "com.meow.ios20ss.app",
    "CFBundleName": "iOs20sS", "CFBundleDisplayName": "iOs20sS",
    "CFBundleExecutable": "iOs20sS", "CFBundlePackageType": "APPL",
    "CFBundleVersion": "38", "CFBundleShortVersionString": "0.12.0",
    "CFBundleDevelopmentRegion": "en",
    "CFBundleLocalizations": ["en", "ru", "uk", "pl", "de", "fr"],
    "MinimumOSVersion": "16.7.4", "UIDeviceFamily": [1],
    "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["AppIcon60"]}},
    "UILaunchScreen": {}, "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait"],
    "LSRequiresIPhoneOS": True,
}
info.update(load_sdk_metadata(sdk))
save(root / "Applications/iOs20sS.app/Info.plist", info)
