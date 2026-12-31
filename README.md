<p align="center">
  <img src="assets/AppLogo.png" width="140" alt="iOs20sS logo">
</p>

# iOs20sS

A rootless tweak for iPhone 8 on iOS 16.7.4 with Dopamine. It customizes the status bar, Control Center, Home Screen, Lock Screen, notifications, system fonts, alarm volume, and blocks ads system-wide from one Home Screen app.

<p align="center">
  <img src="assets/screenshots/tweaks.png" width="185" alt="Tweaks tab">
  <img src="assets/screenshots/style.png" width="185" alt="Style tab">
  <img src="assets/screenshots/settings.png" width="185" alt="Settings tab">
  <img src="assets/screenshots/theme.png" width="185" alt="Theme picker">
</p>

## What's new in 0.12.1

- **Faster and lighter Ad Block:** the tweak no longer creates a probe `NSURLSession` in every injected process at startup. The `NSURLSession` hooks install lazily when an app actually creates its first session, so processes that never use networking pay nothing.
- **Fewer Ad Block syscalls:** the enabled flag is cached for 250 ms instead of opening the file on every DNS lookup, and the hosts file is still mmap'd only on first use.
- **Battery-friendly Control Center RGB:** the 60 fps display link now pauses when Control Center is closed and resumes on open, instead of waking every frame in the background.
- **Less disk I/O in the app:** the companion app no longer rewrites the Ad Block flag file or reposts its Darwin notification on launch when the state is already correct.

## What's new in 0.12.0

- **Ukrainian language:** the whole app, alerts, backup dates, and the language picker are now available in Українська. Choose it in Settings → Language or leave Language on System with Ukrainian set as the iPhone language. All six languages (English, Russian, Ukrainian, Polish, German, French) share the same 378 localized strings.
- Ukrainian works with the bundled Cyrillic fonts: SF Rounded, New York, SF Mono, and Quicksand with Nunito fallback.
- **Two new themes:** Teal and Monochrome join the existing eight accent colors (10 total). The theme picker now uses localized theme names, color swatches, and an adaptive neutral style for Monochrome.
- Fixed the **On/Off** status label on the multiline Control Center Styling row so it stays vertically centered next to the chevron instead of drifting to the first line.
- README refreshed for the current feature set and 0.12.0 install instructions.

## What's new in 0.11.0

- **System-wide Ad Block** in Tweaks → Ad Block. One switch blocks ads and trackers in apps and Safari without a respring. It uses a merged hosts list of 85,943 domains from AdAway's default sources: AdAway, StevenBlack Unified, and Pete Lowe's list (`assets/adblock-hosts.txt`, sources and licenses in `assets/ADBLOCK-SOURCES.txt`).
- The blocker lives in a small separate tweak (`iOs20sSAdBlock.dylib`) that intercepts `getaddrinfo`, `gethostbyname`, `getaddrinfo_async_start`, and cancelled `NSURLSession` requests for blocked hosts, covering BSD sockets, `CFHost`, and `NSURLSession`/Safari network loads. It uses an mmap'd sorted list and checks the enabled flag on demand, so no respring is required to toggle it.
- The switch state is synced to `/var/jb/Library/iOs20sSAdBlock/enabled` by the companion app and survives restarts and backups. Apps that use their own DNS-over-HTTPS resolver can still load ads.

## What's new in 0.10.0

- **Control Center styling** in Tweaks → Control Center Styling: accent color, swatches, and RGB cycling, a separate **Colored Icons** switch, module tint opacity (0–50%), and a diagonal shimmer with adjustable speed and strength. Changes apply live without respring.
- **Smooth RGB:** Control Center colors animate on a 60 fps display link and only while Control Center is actually visible. Connectivity glyph accents, buttons, connectivity modules, sliders, and card tints follow the selected RGB Palette and RGB Speed.
- **Connectivity contrast fix:** disabled buttons (Airplane Mode, Cellular, AirDrop, Personal Hotspot) now use a light/dark adaptive translucent circle so they no longer blend into the tinted module background. Active buttons use the accent color.
- **Slider corners fixed:** brightness and volume fills now sit inside the original rounded material and follow its continuous corner radius at any level, including expanded sliders.
- **Dialogs and cards:** tint and shimmer overlays are placed behind module content, so labels and icons stay readable. Disabling styling restores all original Control Center colors.

## What's new in 0.9.0

- **Update checker** in Settings → Updates: checks the public Sileo repository (`Packages`) automatically once a day, or on demand with **Check for Updates**. When a newer version is available, quick actions open it in **Sileo** or on GitHub Releases.
- **About links** in Settings → About: Source Code, Report an Issue, and License (MIT + SIL OFL 1.1).
- **Color themes** in Settings → Appearance: eight accent colors (Blue, Indigo, Purple, Pink, Red, Orange, Green, Mint). The chosen color applies to buttons, switches, sliders, icons, and the tab bar right away and is remembered between launches.
- **Cyrillic-ready fonts:** Rounded, Serif, and Monospaced now load Apple's SF Rounded, New York, and SF Mono builds with full Russian support. Quicksand keeps Latin in Quicksand and renders Cyrillic with Nunito. Imported fonts without Cyrillic fall back to the system font automatically.
- **New tweaks:** Hide Dock, Hide Battery Percentage, and a selectable Alarm Boost level (150%, 200%, or 300%).
- **RGB Palette** in Style → Motion: choose between **Rainbow**, **Pastel**, and **Warm** with live preview and no respring.
- Fixed the language switcher so the action sheet closes cleanly before rebuilding the interface.
- Fixed truncated text in the Restore Backup row, the Tweaks status card, and the per-app Rename Icon row in longer languages.

## What's new in 0.8.0

- Interface languages: Русский, English, Polski, Deutsch, Français, or follow the system language. Change it in **Settings → Language**; the UI updates right away. Backup dates and confirmation dialogs use the selected language too.
- **Author** row in Settings → About.
- **RGB Speed** in Style → Motion: Slow, Normal, Fast, or a custom interval from 0.04 to 0.30 s. The preview animates live and no respring is needed.
- **Home Screen presets** in Tweaks: **Clean** and **Minimal** apply a group of options at once.
- **Apps** tab now shows only user-facing apps with their real icons, instead of system services.
- **Backup restore and import** ask for confirmation and validate the file first (32 MB file limit, font data up to 16 MB). Exported backups now include the app version and export date; older backups still import.
- **Quiet Hours** use a 24-hour time picker and show overnight windows explicitly.
- **Info** tab shows SDK and platform build details and hides empty rows.

## Requirements

- iPhone 8 (iPhone10,1 or iPhone10,4)
- iOS 16.7.4
- Dopamine with ElleKit
- Sileo, Zebra, or Filza to install the package

Other devices and iOS versions are not supported.

## Installation

1. Download `com.meow.ios20ss_0.12.1_iphoneos-arm64.deb` from [Releases](../../releases).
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
