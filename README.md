<p align="center">
  <img src="assets/AppLogo.png" width="140" alt="iOs20sS logo">
</p>

# iOs20sS

A rootless tweak for iPhone 8 on iOS 16.7.4 with Dopamine. It customizes the status bar, Home Screen, Lock Screen, notifications, system fonts, and alarm volume from one Home Screen app.

<p align="center">
  <img src="assets/screenshots/tweaks.png" width="250" alt="Tweaks tab">
  <img src="assets/screenshots/style.png" width="250" alt="Style tab">
  <img src="assets/screenshots/settings.png" width="250" alt="Settings tab">
</p>

## Requirements

- iPhone 8 (iPhone10,1 or iPhone10,4)
- iOS 16.7.4
- Dopamine with ElleKit
- Sileo, Zebra, or Filza to install the package

Other devices and iOS versions are not supported.

## Installation

1. Download `com.meow.ios20ss_0.7.1_iphoneos-arm64.deb` from [Releases](../../releases).
2. Open the file in Filza and tap Install, or install it from your package manager.
3. Respring when installation finishes. The **iOs20sS** app will appear on the Home Screen.

Open the app and turn on **Enable Tweak**. The tweak is off after a fresh install.

If you are updating from an older StatusNet build, install over it normally. The package replaces the old one and moves your settings, backups, and font selection to the new paths.

## Tweaks tab

- Quick **Respring** button and a status card that shows whether the tweak is active.
- **Home Screen:** Hide Home Bar, Hide Breadcrumbs, Hide App Labels, Hide Page Dots, Hide App Badges, Transparent Dock, Transparent Folders, Disable Spotlight, Disable Today View, Disable App Library.
- **Lock Screen:** Hide Unlock Prompt, Double Tap to Wake.
- **Battery:** RGB Battery.
- **Alarm:** 200% Alarm.
- **Notifications:** Disable Stack Dimming, Hide Background Blur, Hide Text When Locked, Auto-Clear on Open, Auto-Hide Banners (1–30 seconds).
- **Banner Icon:** Hide Icon, Circular Icon, Corner Radius (0–24 pt).
- **Quick Actions:** Storage Menu. Long-press an app icon on the Home Screen and choose **iOs20sS · Storage** to see its badge and Data/Cache sizes, clear Cache or Data, Cold Start the app, or offload it.

Respring after toggling Disable Today View or Disable App Library.

## Style tab

- **Status bar indicators:** Wi-Fi, Cellular, VPN, Battery, Airplane Mode, Focus, Carrier, Rotation Lock, Alarm, Location, Bluetooth, AirPlay, Hotspot, CarPlay. Each indicator can use a color swatch, the color picker or a HEX code, RGB cycling, a custom PNG/JPEG icon, and Scale (50–180%) and X/Y offset sliders. Carrier also accepts custom text (up to 24 characters) or a custom logo.
- **Duo 3-in-1:** combines a battery ring, Wi-Fi/Cellular glyph, VPN dot, and optional battery percentage into one indicator.
- **Motion:** Smooth Fades, Network Activity Pulse, Live Speed.
- **Fonts:** System, Rounded, Serif, Monospaced, Quicksand (Nunito is used for Cyrillic), or a TTF/OTF file imported from Files. The font picker has a live Latin and Cyrillic preview.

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

- Save Backup and Restore Backup
- Export to Files and Import from Files
- Respring
- Reset Global Settings, Reset All Apps, and Reset Everything

Settings are mirrored automatically to `/var/mobile/Library/Application Support/iOs20sS`, so they survive a respring or a re-jailbreak. Exporting a backup to Files keeps a copy outside the device.

## Good to know

- **200% Alarm** sets the system alarm volume to maximum and boosts alarm audio by 2× (+6 dB) with a soft limiter. DRM-protected tracks only get the volume change.
- Fonts apply globally and to UIKit apps. Reopen an app after changing its font.
- Per-app Quiet Hours match the chat filter against the notification title, subtitle, message, and thread ID. Leave the filter empty to mute every chat in that app.
- If something does not look right after changing Home Screen options, use Respring in the app.
- If you need to turn the tweak off completely, open iOs20sS and switch off **Enable Tweak**. The app keeps working even when the tweak is disabled.

## Fonts

Quicksand and Nunito are included under the SIL Open Font License 1.1. The license texts are in `assets/Quicksand-OFL.txt` and `assets/Nunito-OFL.txt`.
