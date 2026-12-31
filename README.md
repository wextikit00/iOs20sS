<p align="center">
  <img src="assets/AppLogo.png?v=3" width="140" alt="iOs20sS logo">
</p>

# iOs20sS

A rootless tweak for iPhone 8 on iOS 16.7.4 with Dopamine. It customizes the status bar, Control Center, Home Screen, Lock Screen, notifications, system fonts, alarm volume, and blocks ads system-wide from one Home Screen app.

## Project status

> **Early-stage, raw software.** iOs20sS is a work in progress with limited testing. It has been developed and tested mainly on a single iPhone 8 (iPhone10,1) running iOS 16.7.4 with Dopamine rootless and ElleKit; there is no automated test suite and many features were checked manually only. Expect bugs, rough edges, and regressions. Back up your settings and fonts before installing and use it at your own risk. Other devices and iOS versions are not supported.

<p align="center">
  <img src="assets/screenshots/tweaks.png?v=3" width="185" alt="Tweaks tab">
  <img src="assets/screenshots/style.png?v=3" width="185" alt="Style tab">
  <img src="assets/screenshots/settings.png?v=3" width="185" alt="Settings tab">
  <img src="assets/screenshots/theme.png?v=3" width="185" alt="Theme picker">
</p>

## Overview

iOs20sS is a jailbreak tweak suite for iPhone 8 on iOS 16.7.4 (Dopamine rootless + ElleKit) with a companion Home Screen app for configuration. It is built for real SpringBoard/system hooks, not stock non-root features.

- **Status bar:** toggle and style Wi-Fi, Cellular, VPN, Battery, Airplane Mode, Focus, Carrier, Rotation Lock, Alarm, Location, Bluetooth, AirPlay, Hotspot, and CarPlay indicators. Each supports color swatches, HEX/color picker, RGB cycling, custom images, scale, and X/Y offsets. Carrier can show custom text or a logo. A **Duo 3-in-1** indicator combines a battery ring, connectivity glyph, VPN dot, and optional battery percentage.
- **Control Center:** accent color, RGB cycling, Colored Icons, module tint opacity, and adjustable diagonal shimmer. Brightness and volume fills follow the rounded slider material, and disabled connectivity buttons keep contrast against the tinted cards. The 60 fps RGB animation runs only while Control Center is visible.
- **System-wide Ad Block:** blocks ads and trackers in apps and Safari without a respring using an 85,943-domain hosts list merged from AdAway, StevenBlack Unified, and Pete Lowe (`assets/adblock-hosts.txt`, sources in `assets/ADBLOCK-SOURCES.txt`). A separate tweak hooks BSD/DNS resolution and `NSURLSession` tasks.
- **Home Screen and Lock Screen:** Clean and Minimal presets, Hide Home Bar, Hide Breadcrumbs, Hide App Labels, Hide Page Dots, Hide App Badges, Transparent Dock, Hide Dock, Transparent Folders, Disable Spotlight, Disable Today View, Disable App Library, Hide Unlock Prompt, and Double Tap to Wake.
- **Notifications:** Disable Stack Dimming, Hide Background Blur, Hide Text When Locked, Auto-Clear on Open, Auto-Hide Banners, and banner icon style (hidden, circular, corner radius). Per-app Do Not Disturb and Quiet Hours include a chat keyword filter.
- **Alarm and battery:** RGB Battery, Hide Battery Percentage, and Alarm Boost at 150%, 200%, or 300% with a soft limiter.
- **Fonts and appearance:** System, Rounded, Serif, Monospaced, Quicksand (Nunito for Cyrillic), or imported TTF/OTF fonts with Cyrillic support. Ten accent themes including Teal and Monochrome. RGB Speed and RGB Palette (Rainbow, Pastel, Warm) with live preview.
- **Per-app overrides:** status bar, icon rename, font, Do Not Disturb, Quiet Hours, app info/schemes, Cold Start, and Storage quick actions from the Home Screen icon menu.
- **Utilities:** backup save/restore/export/import, automatic daily update check against the APT repository, info tab with build/device diagnostics, and six interface languages: English, Russian, Ukrainian, Polish, German, and French.

## Requirements

- iPhone 8 (iPhone10,1 or iPhone10,4)
- iOS 16.7.4
- Dopamine with ElleKit
- Sileo, Zebra, or Filza to install the package

Other devices and iOS versions are not supported.

## Installation

1. Download `com.meow.ios20ss_0.12.3_iphoneos-arm64.deb` from [Releases](../../releases).
2. Open the file in Filza and tap Install, or install it from your package manager.
3. Respring when installation finishes. The **iOs20sS** app will appear on the Home Screen.

You can also add the Sileo / Zebra repository and install updates from there:

```text
https://wextikit00.github.io/ios20ss-repo/
```

The release also includes an `.ipa` of the companion app for sideloading. It is optional: the `.deb` is what installs both the tweak and the app.

Open the app, pick a language if needed, and turn on **Enable Tweak**. The tweak is off after a fresh install. Theme, language, and update settings work independently of the tweak switch.

If you are updating from an older StatusNet build, install over it normally. The package replaces the old one and moves your settings, backups, and font selection to the new paths.

## Tweaks tab

- Quick **Respring** button and a status card that shows whether the tweak is active.
- **Presets:** Clean (labels, page dots, badges, dock, folders) and Minimal (Clean plus Home Bar, breadcrumbs, Spotlight, Today View, App Library).
- **Ad Block:** Enable Ad Block (system-wide hosts blocklist: AdAway + StevenBlack + Pete Lowe, 85,943 domains).
- **Control Center:** Control Center Styling (enable, color/RGB, Colored Icons, tint opacity, shimmer, reset).
- **Home Screen:** Hide Home Bar, Hide Breadcrumbs, Hide App Labels, Hide Page Dots, Hide App Badges, Transparent Dock, Hide Dock, Transparent Folders, Disable Spotlight, Disable Today View, Disable App Library.
- **Lock Screen:** Hide Unlock Prompt, Double Tap to Wake.
- **Battery:** RGB Battery, Hide Battery Percentage.
- **Alarm:** Alarm Boost and Boost Level (150%, 200%, or 300%).
- **Notifications:** Disable Stack Dimming, Hide Background Blur, Hide Text When Locked, Auto-Clear on Open, Auto-Hide Banners (1–30 seconds).
- **Banner Icon:** Hide Icon, Circular Icon, Corner Radius (0–24 pt).
- **Quick Actions:** Storage Menu. Long-press an app icon on the Home Screen and choose **iOs20sS · Storage** to see its badge and Data/Cache sizes, clear Cache or Data, Cold Start the app, or offload it.

Respring after toggling Disable Today View or Disable App Library. Control Center styling changes apply instantly.

## Style tab

- **Status bar indicators:** Wi-Fi, Cellular, VPN, Battery, Airplane Mode, Focus, Carrier, Rotation Lock, Alarm, Location, Bluetooth, AirPlay, Hotspot, CarPlay. Each indicator can use a color swatch, the color picker or a HEX code, RGB cycling, a custom PNG/JPEG icon, and Scale (50–180%) and X/Y offset sliders. Carrier also accepts custom text (up to 24 characters) or a custom logo.
- **Duo 3-in-1:** combines a battery ring, Wi-Fi/Cellular glyph, VPN dot, and optional battery percentage into one indicator.
- **Motion:** Smooth Fades, Network Activity Pulse, Live Speed, RGB Speed (Slow / Normal / Fast or a custom interval), and RGB Palette (Rainbow / Pastel / Warm).
- **Fonts:** System, Rounded, Serif, Monospaced, Quicksand (Nunito fallback for Cyrillic), or a TTF/OTF file imported from Files. All presets render Russian and Ukrainian text. The font picker has a live preview in the selected language.

To change the color quickly, tap the Color row. The color picker, HEX input, Auto, and preset swatches are all there.

## Apps tab

Pick any installed app, or add one by bundle ID. Per-app options include:

- Status bar on/off, individual indicators, and duplicate styling
- Icon name
- Font preset
- Do Not Disturb
- Quiet Hours with start and end times and a chat keyword filter
- App Info & Schemes: bundle ID, version, build, URL schemes and query schemes (tap a row to copy)
- Cold Start: kills the app, clears its cache, and launches it again

Unset options inherit the global settings. You can also reset all app settings from the bottom of the list.

## Info tab

Shows app build details, URL and query schemes, device model, iOS version, uptime, thermal state, battery, jailbreak root, and active tweak information. Tap any row to copy its value.

## Settings tab

- **Language:** System, Русский, Українська, English, Polski, Deutsch, Français
- **Appearance:** Theme (10 accent colors, including Teal and Monochrome)
- Save Backup and Restore Backup
- Export to Files and Import from Files
- Respring
- **Updates:** Automatic daily check against the APT repository, manual check, Open in Sileo, Open Release
- Reset Global Settings, Reset All Apps, and Reset Everything
- About: author, version, target, modules, Source Code, Report an Issue, License

Settings are mirrored automatically to `/var/mobile/Library/Application Support/iOs20sS`, so they survive a respring or a re-jailbreak. Exporting a backup to Files keeps a copy outside the device.

## Languages

The app is translated into English, Russian, Ukrainian, Polish, German, and French. By default it follows the iPhone language (including Ukrainian); otherwise it falls back to English. You can pick a different language in Settings → Language; the change applies immediately without restarting the app. Dates in backup rows and alerts also use the selected language.

## Good to know

- **Alarm Boost** sets the system alarm volume to maximum and amplifies alarm audio by the selected level (150%, 200%, or 300%) with a soft limiter. DRM-protected tracks only get the volume change.
- Fonts apply globally and to UIKit apps. Reopen an app after changing its font.
- Per-app Quiet Hours match the chat filter against the notification title, subtitle, message, and thread ID. Leave the filter empty to mute every chat in that app.
- If something does not look right after changing Home Screen options, use Respring in the app.
- If you need to turn the tweak off completely, open iOs20sS and switch off **Enable Tweak**. The app keeps working even when the tweak is disabled.

## Fonts

Quicksand and Nunito are included under the SIL Open Font License 1.1. The license texts are in `assets/Quicksand-OFL.txt` and `assets/Nunito-OFL.txt`. The Rounded, Serif, and Monospaced presets use the system SF Rounded, New York, and SF Mono fonts, so Russian, Ukrainian, and other Cyrillic text is supported without a separate download.

## License

Source code and documentation are licensed under the MIT License; see [LICENSE](LICENSE). The iOs20sS name and logo are not covered by the MIT License. Bundled fonts remain under the SIL Open Font License 1.1.
