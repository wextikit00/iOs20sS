import UIKit
import UniformTypeIdentifiers

private struct Indicator {
    let key: String
    let titleKey: String
    let symbol: String

    var title: String { L10n.tr(titleKey) }

    static let all: [Indicator] = [
        .init(key: "WiFi", titleKey: "ind.wifi", symbol: "wifi"),
        .init(key: "Cellular", titleKey: "ind.cellular", symbol: "cellularbars"),
        .init(key: "VPN", titleKey: "ind.vpn", symbol: "lock.shield"),
        .init(key: "Battery", titleKey: "ind.battery", symbol: "battery.75"),
        .init(key: "Airplane", titleKey: "ind.airplane", symbol: "airplane"),
        .init(key: "Focus", titleKey: "ind.focus", symbol: "moon"),
        .init(key: "Carrier", titleKey: "ind.carrier", symbol: "simcard"),
        .init(key: "Rotation", titleKey: "ind.rotation", symbol: "lock.rotation"),
        .init(key: "Alarm", titleKey: "ind.alarm", symbol: "alarm"),
        .init(key: "Location", titleKey: "ind.location", symbol: "location"),
        .init(key: "Bluetooth", titleKey: "ind.bluetooth", symbol: "wave.3.right"),
        .init(key: "AirPlay", titleKey: "ind.airplay", symbol: "airplay.video"),
        .init(key: "Hotspot", titleKey: "ind.hotspot", symbol: "personalhotspot"),
        .init(key: "CarPlay", titleKey: "ind.carplay", symbol: "car")
    ]
}

enum BackupValidationError: Error {
    case tooLarge
    case invalidStructure
    case invalidFontData

    var message: String {
        switch self {
        case .tooLarge: return L10n.tr("backup.too_large")
        case .invalidStructure: return L10n.tr("backup.invalid")
        case .invalidFontData: return L10n.tr("backup.invalid_font_data")
        }
    }
}

private struct ValidatedBackup {
    let settings: [String: Any]
    let fonts: [String: Any]?
    let appVersion: String?
    let exportedAt: Date?
}

private let maxBackupBytes = 32 * 1024 * 1024

private func validateSettingsDict(_ dict: [String: Any]) -> Result<Void, BackupValidationError> {
    if let rawOverrides = dict["AppOverrides"] {
        guard let overrides = rawOverrides as? [String: Any] else { return .failure(.invalidStructure) }
        for (_, val) in overrides {
            guard val is [String: Any] else { return .failure(.invalidStructure) }
        }
    }
    if let rawNames = dict["AppNames"] {
        guard let names = rawNames as? [String: Any] else { return .failure(.invalidStructure) }
        for (_, val) in names {
            guard val is String else { return .failure(.invalidStructure) }
        }
    }
    if let rawFontData = dict["fontData"] {
        guard let fontData = rawFontData as? Data, fontData.count <= FontStore.maxBytes else {
            return .failure(.invalidFontData)
        }
    }
    return .success(())
}

private func validateFontsDict(_ dict: [String: Any]) -> Result<Void, BackupValidationError> {
    if let rawFontData = dict["fontData"] {
        guard let fontData = rawFontData as? Data, fontData.count <= FontStore.maxBytes else {
            return .failure(.invalidFontData)
        }
    }
    if let rawAppPresets = dict["appPresets"] {
        guard let appPresets = rawAppPresets as? [String: Any] else { return .failure(.invalidStructure) }
        for (_, val) in appPresets {
            guard val is String else { return .failure(.invalidStructure) }
        }
    }
    return .success(())
}

private func parseBackupData(_ data: Data) -> Result<ValidatedBackup, BackupValidationError> {
    guard !data.isEmpty else { return .failure(.invalidStructure) }
    guard data.count <= maxBackupBytes else { return .failure(.tooLarge) }
    guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
          let dict = plist as? [String: Any] else {
        return .failure(.invalidStructure)
    }

    if dict["settings"] != nil || dict["fonts"] != nil {
        guard let settings = dict["settings"] as? [String: Any] else {
            return .failure(.invalidStructure)
        }
        if case .failure(let err) = validateSettingsDict(settings) {
            return .failure(err)
        }
        var fonts: [String: Any]?
        if let rawFonts = dict["fonts"] {
            guard let parsedFonts = rawFonts as? [String: Any] else {
                return .failure(.invalidStructure)
            }
            if case .failure(let err) = validateFontsDict(parsedFonts) {
                return .failure(err)
            }
            fonts = parsedFonts
        }
        let appVersion = dict["appVersion"] as? String
        let exportedAt = dict["exportedAt"] as? Date
        return .success(ValidatedBackup(settings: settings, fonts: fonts, appVersion: appVersion, exportedAt: exportedAt))
    }

    if case .failure(let err) = validateSettingsDict(dict) {
        return .failure(err)
    }
    return .success(ValidatedBackup(settings: dict, fonts: nil, appVersion: nil, exportedAt: nil))
}

final class SettingsStore {
    private static let file = URL(fileURLWithPath: "/var/mobile/Library/Preferences/com.meow.ios20ss.plist")
    static let backupFile = URL(fileURLWithPath: "/var/mobile/Library/Application Support/iOs20sS/settings-backup.plist")
    let appBundleID: String?
    private var values: [String: Any]

    init(appBundleID: String? = nil) {
        self.appBundleID = appBundleID
        values = Self.readDisk()
    }

    private static func readDict(from url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    private static func readDisk() -> [String: Any] {
        if let primary = readDict(from: file), !primary.isEmpty { return primary }
        if let backup = readDict(from: backupFile), !backup.isEmpty { return backup }
        return readDict(from: file) ?? [:]
    }

    var isPerApp: Bool { appBundleID != nil }

    func reload() {
        values = Self.readDisk()
    }

    func rawValues() -> [String: Any] {
        reload()
        return values
    }

    func restore(from dict: [String: Any]) throws {
        try save(dict)
    }

    func writeBackup() throws {
        let dir = Self.backupFile.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        try data.write(to: Self.backupFile, options: .atomic)
    }

    static func readBackupData() -> Result<Data, BackupValidationError>? {
        guard FileManager.default.fileExists(atPath: backupFile.path) else { return nil }
        let size = (try? backupFile.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxBackupBytes else { return .failure(.tooLarge) }
        guard let data = try? Data(contentsOf: backupFile, options: .mappedIfSafe) else { return .failure(.invalidStructure) }
        guard data.count <= maxBackupBytes else { return .failure(.tooLarge) }
        return .success(data)
    }

    private var appOverrides: [String: [String: Any]] {
        (values["AppOverrides"] as? [String: [String: Any]]) ?? [:]
    }

    private var appNames: [String: String] {
        (values["AppNames"] as? [String: String]) ?? [:]
    }

    var renamedAppIDs: [String] { Array(appNames.keys) }
    func appName(for bundleID: String) -> String? {
        guard let name = appNames[bundleID], !name.isEmpty else { return nil }
        return name
    }

    func setAppName(_ name: String?, for bundleID: String) throws {
        reload()
        var next = values
        var names = (next["AppNames"] as? [String: String]) ?? [:]
        if let name, !name.isEmpty {
            names[bundleID] = name
        } else {
            names.removeValue(forKey: bundleID)
        }
        if names.isEmpty {
            next.removeValue(forKey: "AppNames")
        } else {
            next["AppNames"] = names
        }
        try save(next)
    }

    func removeAllAppNames() throws {
        reload()
        var next = values
        next.removeValue(forKey: "AppNames")
        try save(next)
    }

    var overriddenAppIDs: [String] { Array(appOverrides.keys) }
    func hasAppOverride(_ bundleID: String) -> Bool {
        guard let dict = appOverrides[bundleID] else { return false }
        return !dict.isEmpty
    }

    var overriddenKeysCount: Int {
        guard let bid = appBundleID else { return 0 }
        return appOverrides[bid]?.count ?? 0
    }

    func isOverridden(_ key: String) -> Bool {
        guard let bid = appBundleID else { return false }
        return appOverrides[bid]?[key] != nil
    }

    private func value(for key: String) -> Any? {
        if let bid = appBundleID, let override = appOverrides[bid]?[key] {
            return override
        }
        return values[key]
    }

    func bool(_ key: String) -> Bool {
        if let num = value(for: key) as? NSNumber { return num.boolValue }
        if key == "DuoHideNative" || key == "DuoChargingPulse" || key == "CCColoredIcons" { return true }
        return false
    }
    func string(_ key: String) -> String { value(for: key) as? String ?? "" }
    func number(_ key: String, default fallback: Double = 0) -> Double {
        let value = (self.value(for: key) as? NSNumber)?.doubleValue ?? fallback
        return value.isFinite ? value : fallback
    }
    func hasPicture(_ key: String) -> Bool {
        value(for: key + "ImageData") is Data
    }
    func picture(_ key: String) -> UIImage? {
        guard let data = value(for: key + "ImageData") as? Data else { return nil }
        return UIImage(data: data)
    }

    func set(_ value: Any?, for key: String, enabling extraKey: String? = nil) throws {
        reload()
        var next = values
        if let bid = appBundleID {
            var all = (next["AppOverrides"] as? [String: [String: Any]]) ?? [:]
            var dict = all[bid] ?? [:]
            if let value { dict[key] = value } else { dict.removeValue(forKey: key) }
            if let extraKey { dict[extraKey] = true }
            if dict.isEmpty { all.removeValue(forKey: bid) } else { all[bid] = dict }
            if all.isEmpty { next.removeValue(forKey: "AppOverrides") } else { next["AppOverrides"] = all }
        } else {
            next[key] = value
            if let extraKey { next[extraKey] = true }
        }
        try save(next)
    }

    func setValues(_ updates: [String: Any]) throws {
        reload()
        var next = values
        if let bid = appBundleID {
            var all = (next["AppOverrides"] as? [String: [String: Any]]) ?? [:]
            var dict = all[bid] ?? [:]
            for (k, v) in updates { dict[k] = v }
            if dict.isEmpty { all.removeValue(forKey: bid) } else { all[bid] = dict }
            if all.isEmpty { next.removeValue(forKey: "AppOverrides") } else { next["AppOverrides"] = all }
        } else {
            for (k, v) in updates { next[k] = v }
        }
        try save(next)
    }

    func removeKeys(_ keys: [String]) throws {
        reload()
        var next = values
        if let bid = appBundleID {
            var all = (next["AppOverrides"] as? [String: [String: Any]]) ?? [:]
            var dict = all[bid] ?? [:]
            for key in keys { dict.removeValue(forKey: key) }
            if dict.isEmpty { all.removeValue(forKey: bid) } else { all[bid] = dict }
            if all.isEmpty { next.removeValue(forKey: "AppOverrides") } else { next["AppOverrides"] = all }
        } else {
            for key in keys { next.removeValue(forKey: key) }
        }
        try save(next)
    }

    func removeAllAppOverrides() throws {
        reload()
        var next = values
        next.removeValue(forKey: "AppOverrides")
        try save(next)
    }

    func resetGlobalOnly() throws {
        reload()
        var next: [String: Any] = [:]
        if let overrides = values["AppOverrides"] { next["AppOverrides"] = overrides }
        if let names = values["AppNames"] { next["AppNames"] = names }
        try save(next)
    }

    func reset() throws {
        if let bid = appBundleID {
            reload()
            var next = values
            var all = (next["AppOverrides"] as? [String: [String: Any]]) ?? [:]
            all.removeValue(forKey: bid)
            if all.isEmpty { next.removeValue(forKey: "AppOverrides") } else { next["AppOverrides"] = all }
            try save(next)
        } else {
            try save([:])
        }
    }

    private static let backupQueue = DispatchQueue(label: "com.meow.ios20ss.settings-backup", qos: .utility)
    private static let adBlockDir = "/var/jb/Library/iOs20sSAdBlock"
    private static let adBlockEnabledFile = adBlockDir + "/enabled"

    private static func writeAdBlockState(_ enabled: Bool) {
        let desired = enabled ? "1" : "0"
        let current = (try? String(contentsOfFile: adBlockEnabledFile, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if current == desired { return }
        if !enabled && current == nil { return }
        try? FileManager.default.createDirectory(atPath: adBlockDir, withIntermediateDirectories: true)
        try? desired.write(toFile: adBlockEnabledFile, atomically: true, encoding: .utf8)
        let name = CFNotificationName(rawValue: "com.meow.ios20ss.adblock-changed" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
    }

    static func syncAdBlockFromDisk() {
        writeAdBlockState(SettingsStore().bool("AdBlockEnabled"))
    }

    private func save(_ next: [String: Any]) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: next, format: .binary, options: 0)
        try data.write(to: Self.file, options: .atomic)
        values = next
        if appBundleID == nil {
            Self.writeAdBlockState((next["AdBlockEnabled"] as? NSNumber)?.boolValue ?? false)
        }
        let name = CFNotificationName(rawValue: "com.meow.ios20ss.settings-changed" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
        Self.backupQueue.async {
            let dir = Self.backupFile.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: Self.backupFile, options: .atomic)
        }
    }
}

private func colorFromHex(_ text: String) -> UIColor? {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let hex = value.hasPrefix("#") ? String(value.dropFirst()) : value
    guard hex.utf8.count == 6, hex.utf8.allSatisfy({
        (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
    }), let rgb = UInt32(hex, radix: 16) else { return nil }
    return UIColor(
        red: CGFloat((rgb >> 16) & 255) / 255,
        green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255,
        alpha: 1
    )
}

private func hexFromColor(_ color: UIColor) -> String? {
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 0
    guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
    let channels = [red, green, blue].map { Int((255 * min(1, max(0, $0))).rounded()) }
    return String(format: "#%02X%02X%02X", channels[0], channels[1], channels[2])
}

final class SettingsController: UITableViewController,
    UIDocumentPickerDelegate, UIColorPickerViewControllerDelegate {
    private enum Page {
        case tweak, ui, settings, duo, indicators, controlCenter, indicator(Indicator)
    }

    private enum Row {
        case toggle(String, String)
        case presetClean, presetMinimal
        case indicatorList, duoSettings, fontSettings, indicator(Indicator)
        case notifIconRadius, notifAutoHide, rgbSpeed, rgbPalette
        case color, colorSwatches, scale, horizontal, vertical, carrierName, pickImage, removeImage
        case backupSave, backupRestore, backupExport, backupImport
        case updateStatus, updateCheck, updateOpenSileo, updateOpenRelease
        case linkSource, linkIssue, linkLicense
        case respring, language, theme, alarmLevel
        case controlCenterSettings, resetControlCenter, ccTintOpacity, ccShimmerSpeed, ccShimmerStrength
        case resetIndicator, resetGlobal, resetApps, reset
        case info(String, String)
    }

    private static let swatches: [(labelKey: String, hex: String)] = [
        ("swatch.auto", ""), ("swatch.white", "#FFFFFF"), ("swatch.red", "#FF3B30"), ("swatch.orange", "#FF9500"),
        ("swatch.yellow", "#FFCC00"), ("swatch.green", "#34C759"), ("swatch.mint", "#00C7BE"), ("swatch.cyan", "#32ADE6"),
        ("swatch.blue", "#007AFF"), ("swatch.indigo", "#5856D6"), ("swatch.purple", "#AF52DE"), ("swatch.pink", "#FF2D55")
    ]

    private static let cleanPresetKeys = [
        "HideAppLabels", "HidePageDots", "HideBadges", "HideDockBackground", "TransparentFolders"
    ]
    private static let minimalOnlyKeys = [
        "HideHomeBar", "HideBreadcrumbs", "DisableSpotlight", "DisableTodayView", "DisableAppLibrary"
    ]

    private struct Section {
        var title: String? = nil
        var footer: String? = nil
        var rows: [Row]
    }

    private static let cachedLogo: UIImage? = Bundle.main.path(forResource: "AppLogo", ofType: "png").flatMap { UIImage(contentsOfFile: $0) }
    private static func formatBackupDate(_ date: Date) -> String {
        let cal = Calendar.current
        let timeFormatter = DateFormatter()
        timeFormatter.locale = L10n.locale
        timeFormatter.calendar = cal
        timeFormatter.dateStyle = .none
        timeFormatter.timeStyle = .short
        if cal.isDateInToday(date) {
            return L10n.fmt("common.today_time", timeFormatter.string(from: date))
        }
        if cal.isDateInYesterday(date) {
            return L10n.fmt("common.yesterday_time", timeFormatter.string(from: date))
        }
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.calendar = cal
        formatter.doesRelativeDateFormatting = false
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private let store: SettingsStore
    private let fontStore = FontStore()
    private let page: Page
    private var pickerKey: String?
    private var importingBackup = false

    private var previewRGBTimer: Timer?
    private var previewRGBPhase: Double = 0
    private var previewRGBTick: CFTimeInterval = 0
    private var previewApplyColor: ((UIColor) -> Void)?
    private var updateObserver: NSObjectProtocol?

    private var indicator: Indicator? {
        if case .indicator(let indicator) = page { return indicator }
        return nil
    }

    private var isCarrier: Bool { indicator?.key == "Carrier" }
    private var customCarrierName: String { store.string("CarrierText") }
    private var picture: UIImage? { indicator.flatMap { store.picture($0.key) } }

    static func tweak(store: SettingsStore) -> SettingsController {
        SettingsController(store: store, page: .tweak)
    }

    static func ui(store: SettingsStore) -> SettingsController {
        SettingsController(store: store, page: .ui)
    }

    static func settings(store: SettingsStore) -> SettingsController {
        SettingsController(store: store, page: .settings)
    }

    static func indicators(store: SettingsStore, title: String) -> SettingsController {
        let controller = SettingsController(store: store, page: .indicators)
        controller.title = title
        return controller
    }

    static func controlCenter(store: SettingsStore) -> SettingsController {
        SettingsController(store: store, page: .controlCenter)
    }

    private var isDuoPage: Bool {
        if case .duo = page { return true }
        return false
    }

    private var keyPrefix: String {
        switch page {
        case .duo: return "Duo"
        case .controlCenter: return "CC"
        case .indicator(let indicator): return indicator.key
        default: return ""
        }
    }

    private init(store: SettingsStore, page: Page) {
        self.store = store
        self.page = page
        super.init(style: .insetGrouped)
        switch page {
        case .tweak: title = L10n.tr("tab.tweaks")
        case .ui: title = L10n.tr("tab.style")
        case .settings: title = L10n.tr("tab.settings")
        case .duo: title = L10n.tr("style.sec.duo")
        case .indicators: title = L10n.tr("style.indicators")
        case .controlCenter: title = L10n.tr("cc.title")
        case .indicator(let indicator): title = indicator.title
        }
    }

    deinit {
        stopPreviewRGB()
        if let updateObserver {
            NotificationCenter.default.removeObserver(updateObserver)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        navigationItem.backButtonDisplayMode = .minimal
        if case .ui = page {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: L10n.tr("common.respring"), style: .plain, target: self, action: #selector(confirmRespring))
        }
        if case .settings = page {
            updateObserver = NotificationCenter.default.addObserver(
                forName: UpdateChecker.didChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self, self.isViewLoaded else { return }
                self.tableView.reloadData()
            }
            UpdateChecker.shared.checkIfNeeded()
        }
        updatePreview()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        store.reload()
        fontStore.reload()
        tableView.reloadData()
        updatePreview()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopPreviewRGB()
    }

    private func clampedRGBSpeed(_ raw: Double? = nil) -> Double {
        let val = raw ?? store.number("RGBSpeed", default: 0.12)
        guard val.isFinite else { return 0.12 }
        return min(0.30, max(0.04, (val * 100).rounded() / 100))
    }

    private func rgbSpeedLabel(_ interval: Double) -> String {
        let speedName: String
        if interval > 0.18 {
            speedName = L10n.tr("style.rgb_speed.slow")
        } else if interval <= 0.08 {
            speedName = L10n.tr("style.rgb_speed.fast")
        } else {
            speedName = L10n.tr("style.rgb_speed.normal")
        }
        let suffix = L10n.tr("unit.sec")
        return String(format: "%@ · %.2f %@", locale: L10n.locale, speedName, interval, suffix)
    }

    private func colorForRGBPhase(_ phase: Double) -> UIColor {
        let palette = store.string("RGBPalette")
        switch palette {
        case "pastel":
            return UIColor(hue: CGFloat(phase), saturation: 0.42, brightness: 1.0, alpha: 1.0)
        case "warm":
            let t = 0.5 - 0.5 * cos(phase * 2.0 * .pi)
            let hue = (-0.08 + 0.22 * t + 1.0).truncatingRemainder(dividingBy: 1.0)
            return UIColor(hue: CGFloat(hue), saturation: 0.85, brightness: 1.0, alpha: 1.0)
        default:
            return UIColor(hue: CGFloat(phase), saturation: 0.84, brightness: 1.0, alpha: 1.0)
        }
    }

    private func rgbPaletteTitle(_ raw: String? = nil) -> String {
        switch raw ?? store.string("RGBPalette") {
        case "pastel": return L10n.tr("style.rgb_palette.pastel")
        case "warm": return L10n.tr("style.rgb_palette.warm")
        default: return L10n.tr("style.rgb_palette.rainbow")
        }
    }

    private func stopPreviewRGB() {
        previewRGBTimer?.invalidate()
        previewRGBTimer = nil
        previewApplyColor = nil
        previewRGBTick = 0
    }

    private func startPreviewRGB(apply: @escaping (UIColor) -> Void) {
        stopPreviewRGB()
        previewApplyColor = apply
        let interval = clampedRGBSpeed()
        let now = CACurrentMediaTime()
        previewRGBPhase = (now.truncatingRemainder(dividingBy: 4.5)) / 4.5
        previewRGBTick = now
        apply(colorForRGBPhase(previewRGBPhase))
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, let applyColor = self.previewApplyColor else { return }
            let t = CACurrentMediaTime()
            let dt = min(0.5, max(0.0, t - self.previewRGBTick))
            self.previewRGBTick = t
            let cycle = 4.5 * (interval / 0.12)
            self.previewRGBPhase = (self.previewRGBPhase + dt / cycle).truncatingRemainder(dividingBy: 1.0)
            applyColor(self.colorForRGBPhase(self.previewRGBPhase))
        }
        timer.tolerance = min(0.03, interval * 0.25)
        RunLoop.main.add(timer, forMode: .common)
        previewRGBTimer = timer
    }

    private var sections: [Section] {
        switch page {
        case .tweak:
            return [
                Section(title: L10n.tr("tweaks.sec.general"),
                        rows: [.toggle(L10n.tr("tweaks.enable"), "Enabled")]),
                Section(title: L10n.tr("cc.title"),
                        footer: L10n.tr("cc.entry.footer"),
                        rows: [.controlCenterSettings]),
                Section(title: L10n.tr("adblock.sec"),
                        footer: L10n.tr("adblock.footer"),
                        rows: [.toggle(L10n.tr("adblock.enable"), "AdBlockEnabled")]),
                Section(title: L10n.tr("tweaks.sec.presets"),
                        footer: L10n.tr("tweaks.presets.footer"),
                        rows: [.presetClean, .presetMinimal]),
                Section(title: L10n.tr("tweaks.sec.home"),
                        footer: L10n.tr("tweaks.home.footer"),
                        rows: [
                            .toggle(L10n.tr("tweaks.hide_home_bar"), "HideHomeBar"),
                            .toggle(L10n.tr("tweaks.hide_breadcrumbs"), "HideBreadcrumbs"),
                            .toggle(L10n.tr("tweaks.hide_labels"), "HideAppLabels"),
                            .toggle(L10n.tr("tweaks.hide_dots"), "HidePageDots"),
                            .toggle(L10n.tr("tweaks.hide_badges"), "HideBadges"),
                            .toggle(L10n.tr("tweaks.transparent_dock"), "HideDockBackground"),
                            .toggle(L10n.tr("tweaks.hide_dock"), "HideDock"),
                            .toggle(L10n.tr("tweaks.transparent_folders"), "TransparentFolders"),
                            .toggle(L10n.tr("tweaks.disable_spotlight"), "DisableSpotlight"),
                            .toggle(L10n.tr("tweaks.disable_today"), "DisableTodayView"),
                            .toggle(L10n.tr("tweaks.disable_library"), "DisableAppLibrary")
                        ]),
                Section(title: L10n.tr("tweaks.sec.lock"),
                        footer: L10n.tr("tweaks.lock.footer"),
                        rows: [
                            .toggle(L10n.tr("tweaks.hide_unlock"), "HideUnlockPrompt"),
                            .toggle(L10n.tr("tweaks.double_tap_wake"), "DoubleTapToWake")
                        ]),
                Section(title: L10n.tr("tweaks.sec.battery"),
                        rows: [
                            .toggle(L10n.tr("tweaks.rgb_battery"), "BatteryRGB"),
                            .toggle(L10n.tr("tweaks.hide_battery_percent"), "BatteryHidePercent")
                        ]),
                Section(title: L10n.tr("tweaks.sec.alarm"),
                        footer: L10n.tr("tweaks.alarm.footer"),
                        rows: [
                            .toggle(L10n.tr("tweaks.alarm_boost"), "AlarmBoostEnabled"),
                            .alarmLevel
                        ]),
                Section(title: L10n.tr("tweaks.sec.notif"),
                        footer: L10n.tr("tweaks.notif.footer"),
                        rows: [
                            .toggle(L10n.tr("tweaks.no_stack_dim"), "NoStackDimming"),
                            .toggle(L10n.tr("tweaks.hide_blur"), "NotifHideBlur"),
                            .toggle(L10n.tr("tweaks.hide_text_locked"), "NotifHideTextLocked"),
                            .toggle(L10n.tr("tweaks.auto_clear"), "NotifAutoClearRead"),
                            .notifAutoHide
                        ]),
                Section(title: L10n.tr("tweaks.sec.banner_icon"),
                        footer: L10n.tr("tweaks.banner_icon.footer"),
                        rows: [
                            .toggle(L10n.tr("tweaks.hide_icon"), "NotifHideIcon"),
                            .toggle(L10n.tr("tweaks.circle_icon"), "NotifCircleIcon"),
                            .notifIconRadius
                        ]),
                Section(title: L10n.tr("tweaks.sec.quick_actions"),
                        footer: L10n.tr("tweaks.quick_actions.footer"),
                        rows: [.toggle(L10n.tr("tweaks.storage_menu"), "AppActionsEnabled")])
            ]
        case .ui:
            return [
                Section(title: L10n.tr("style.sec.status_bar"),
                        rows: [.indicatorList]),
                Section(title: L10n.tr("style.sec.duo"),
                        footer: L10n.tr("style.duo.footer"),
                        rows: [.duoSettings]),
                Section(title: L10n.tr("style.sec.motion"),
                        footer: L10n.tr("style.motion.footer"),
                        rows: [
                            .toggle(L10n.tr("style.smooth_fades"), "StatusBarAnimations"),
                            .toggle(L10n.tr("style.net_pulse"), "NetworkPulse"),
                            .toggle(L10n.tr("style.live_speed"), "ShowNetworkSpeed"),
                            .rgbSpeed,
                            .rgbPalette
                        ]),
                Section(title: L10n.tr("style.sec.fonts"),
                        footer: L10n.tr("style.fonts.footer"),
                        rows: [.fontSettings])
            ]
        case .duo:
            return [
                Section(rows: [
                    .toggle(L10n.tr("style.duo.enable"), "DuoEnabled"),
                    .toggle(L10n.tr("style.duo.hide_native"), "DuoHideNative"),
                    .toggle(L10n.tr("style.duo.show_percent"), "DuoShowPercent"),
                    .toggle(L10n.tr("style.duo.charging_pulse"), "DuoChargingPulse")
                ]),
                Section(title: L10n.tr("style.sec.appearance"),
                        footer: L10n.tr("style.duo.appearance_footer"),
                        rows: [.color, .colorSwatches, .toggle(L10n.tr("style.rgb_mode"), "DuoRGB"), .scale, .horizontal, .vertical]),
                Section(rows: [.resetIndicator])
            ]
        case .settings:
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
            var updateRows: [Row] = [.updateStatus, .updateCheck]
            if UpdateChecker.shared.availableVersion != nil {
                updateRows.append(.updateOpenSileo)
                updateRows.append(.updateOpenRelease)
            }
            let updateFooter: String
            if let date = UpdateChecker.shared.lastCheckedDate {
                updateFooter = L10n.fmt("updates.footer.checked", Self.formatBackupDate(date))
            } else {
                updateFooter = L10n.tr("updates.footer.auto")
            }
            return [
                Section(title: L10n.tr("settings.sec.backup"),
                        footer: L10n.tr("settings.backup.footer"),
                        rows: [.backupSave, .backupRestore, .backupExport, .backupImport]),
                Section(title: L10n.tr("lang.title"),
                        footer: L10n.tr("lang.footer"),
                        rows: [.language]),
                Section(title: L10n.tr("theme.section"),
                        footer: L10n.tr("theme.footer"),
                        rows: [.theme]),
                Section(title: L10n.tr("settings.sec.system"),
                        rows: [.respring]),
                Section(title: L10n.tr("settings.sec.reset"),
                        rows: [.resetGlobal, .resetApps, .reset]),
                Section(title: L10n.tr("updates.sec.title"),
                        footer: updateFooter,
                        rows: updateRows),
                Section(title: L10n.tr("settings.sec.about"),
                        rows: [
                            .info(L10n.tr("settings.about.author"), "Wextikit"),
                            .info(L10n.tr("settings.about.version"), version),
                            .info(L10n.tr("settings.about.target"), "iOS 16.7.4 · Dopamine"),
                            .info(L10n.tr("settings.about.modules"), L10n.tr("settings.about.modules_value")),
                            .linkSource,
                            .linkIssue,
                            .linkLicense
                        ])
            ]
        case .controlCenter:
            return [
                Section(title: L10n.tr("cc.sec.general"),
                        footer: L10n.tr("cc.general.footer"),
                        rows: [.toggle(L10n.tr("cc.enable"), "CCEnabled")]),
                Section(title: L10n.tr("cc.sec.color"),
                        footer: L10n.tr("cc.color.footer"),
                        rows: [
                            .color,
                            .colorSwatches,
                            .toggle(L10n.tr("style.rgb_mode"), "CCRGB"),
                            .toggle(L10n.tr("cc.colored_icons"), "CCColoredIcons")
                        ]),
                Section(title: L10n.tr("cc.sec.tint"),
                        footer: L10n.tr("cc.tint.footer"),
                        rows: [.ccTintOpacity]),
                Section(title: L10n.tr("cc.sec.shimmer"),
                        footer: L10n.tr("cc.shimmer.footer"),
                        rows: [
                            .toggle(L10n.tr("cc.shimmer"), "CCShimmer"),
                            .ccShimmerSpeed,
                            .ccShimmerStrength
                        ]),
                Section(rows: [.resetControlCenter])
            ]
        case .indicators:
            let footer = L10n.tr(store.isPerApp ? "style.indicators.footer_app" : "style.indicators.footer_global")
            return [Section(footer: footer, rows: Indicator.all.map(Row.indicator))]
        case .indicator(let item):
            var result: [Section] = []
            if item.key == "VPN" {
                result.append(Section(rows: [.toggle(L10n.tr("style.style_vpn"), "VPNEnabled")]))
            }
            if item.key == "Alarm" && !store.isPerApp {
                result.append(Section(title: L10n.tr("style.sec.sound"),
                                      rows: [
                                        .toggle(L10n.tr("tweaks.alarm_boost"), "AlarmBoostEnabled"),
                                        .alarmLevel
                                      ]))
            }
            var options: [Row] = isCarrier ? [.carrierName] : [.color, .colorSwatches, .scale, .horizontal, .vertical]
            options.append(.toggle(L10n.tr("style.rgb_mode"), item.key + "RGB"))
            result.append(Section(title: L10n.tr("style.sec.appearance"), rows: options))
            result.append(Section(title: L10n.tr("style.sec.custom_icon"), rows: [.pickImage, .removeImage]))
            result.append(Section(rows: [.resetIndicator]))
            return result
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].rows.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].title }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { sections[section].footer }

    private func key(_ field: String) -> String { keyPrefix + field }

    private func configureSwitch(_ cell: UITableViewCell, title: String, key: String) {
        cell.textLabel?.text = title
        let control = UISwitch()
        control.isOn = store.bool(key)
        control.onTintColor = AppTheme.current.switchTintColor
        control.accessibilityIdentifier = key
        control.accessibilityLabel = title
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let self, let control else { return }
            do {
                let otherKey: String?
                if key == "VPNRGB" && control.isOn {
                    otherKey = "VPNEnabled"
                } else if key.hasSuffix("RGB") && key != "DuoRGB" && control.isOn && !self.store.isPerApp && !self.store.bool("Enabled") {
                    otherKey = "Enabled"
                } else {
                    otherKey = nil
                }
                try self.store.set(control.isOn, for: key, enabling: otherKey)
                if otherKey != nil { self.tableView.reloadSections(IndexSet(integer: 0), with: .none) }
                self.updatePreview()
            } catch {
                control.setOn(self.store.bool(key), animated: true)
                self.showError(L10n.tr("err.save_tweak"))
            }
        }, for: .valueChanged)
        cell.accessoryView = control
        cell.accessoryType = .none
        cell.selectionStyle = .none
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .body)
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.accessoryType = .disclosureIndicator

        switch sections[path.section].rows[path.row] {
        case .toggle(let title, let id):
            configureSwitch(cell, title: title, key: id)
        case .presetClean, .presetMinimal:
            let isClean: Bool
            if case .presetClean = sections[path.section].rows[path.row] { isClean = true } else { isClean = false }
            let subCell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            subCell.textLabel?.text = L10n.tr(isClean ? "tweaks.preset.clean" : "tweaks.preset.minimal")
            subCell.textLabel?.font = .preferredFont(forTextStyle: .body)
            subCell.textLabel?.textColor = view.tintColor
            subCell.detailTextLabel?.text = L10n.tr(isClean ? "tweaks.preset.clean.detail" : "tweaks.preset.minimal.detail")
            subCell.detailTextLabel?.textColor = .secondaryLabel
            subCell.detailTextLabel?.numberOfLines = 0
            subCell.imageView?.image = UIImage(systemName: isClean ? "sparkles" : "rectangle.dashed")
            subCell.accessoryType = .none
            return subCell
        case .indicatorList:
            cell.textLabel?.text = L10n.tr("style.indicators")
            cell.imageView?.image = UIImage(systemName: "slider.horizontal.3")
            let count = customizedIndicatorCount()
            cell.detailTextLabel?.text = count > 0 ? L10n.fmt("common.styled_count", count) : nil
        case .duoSettings:
            cell.textLabel?.text = L10n.tr("style.duo.row")
            cell.imageView?.image = UIImage(systemName: "circle.dotted.and.circle")
            cell.detailTextLabel?.text = L10n.tr(store.bool("DuoEnabled") ? "common.on" : "common.off")
        case .fontSettings:
            cell.textLabel?.text = L10n.tr("style.font")
            cell.imageView?.image = UIImage(systemName: "textformat")
            cell.detailTextLabel?.text = fontStore.selectedTitle
        case .indicator(let item):
            cell.textLabel?.text = item.title
            cell.imageView?.image = UIImage(systemName: item.symbol)
        case .notifIconRadius:
            cell.textLabel?.text = L10n.tr("tweaks.corner_radius")
            let radius = store.number("NotifIconRadius", default: -1)
            cell.detailTextLabel?.text = radius >= 0 ? L10n.fmt("tweaks.pt_fmt", radius) : L10n.tr("common.default")
        case .notifAutoHide:
            cell.textLabel?.text = L10n.tr("tweaks.auto_hide")
            let sec = store.number("NotifAutoHideSeconds", default: 0)
            cell.detailTextLabel?.text = sec > 0 ? L10n.fmt("tweaks.auto_hide.sec_fmt", sec) : L10n.tr("common.off")
        case .rgbSpeed:
            let interval = clampedRGBSpeed()
            let titleLabel = UILabel()
            titleLabel.text = L10n.tr("style.rgb_speed")
            titleLabel.font = .preferredFont(forTextStyle: .body)
            let valueLabel = UILabel()
            valueLabel.text = rgbSpeedLabel(interval)
            valueLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
            valueLabel.textColor = .secondaryLabel
            valueLabel.textAlignment = .right
            let topRow = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
            topRow.axis = .horizontal
            topRow.spacing = 8

            let slider = UISlider()
            slider.minimumValue = 0.04
            slider.maximumValue = 0.30
            // Dragging right means faster (smaller update interval).
            slider.value = Float(0.34 - interval)
            slider.minimumValueImage = UIImage(systemName: "tortoise")
            slider.maximumValueImage = UIImage(systemName: "hare")
            slider.tintColor = view.tintColor
            slider.addAction(UIAction { [weak self, weak valueLabel, weak slider] _ in
                guard let self, let slider, let valueLabel else { return }
                let nextInterval = self.clampedRGBSpeed(0.34 - Double(slider.value))
                valueLabel.text = self.rgbSpeedLabel(nextInterval)
            }, for: .valueChanged)
            let commit = UIAction { [weak self, weak slider] _ in
                guard let self, let slider else { return }
                let nextInterval = self.clampedRGBSpeed(0.34 - Double(slider.value))
                self.save(nextInterval, for: "RGBSpeed", reloadTable: false)
            }
            slider.addAction(commit, for: .touchUpInside)
            slider.addAction(commit, for: .touchUpOutside)
            slider.addAction(commit, for: .touchCancel)
            let stack = UIStackView(arrangedSubviews: [topRow, slider])
            stack.axis = .vertical
            stack.spacing = 4
            stack.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                stack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
                stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 9),
                stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -9)
            ])
            cell.accessoryType = .none
        case .rgbPalette:
            cell.textLabel?.text = L10n.tr("style.rgb_palette")
            cell.imageView?.image = UIImage(systemName: "paintpalette")
            cell.detailTextLabel?.text = rgbPaletteTitle()
            cell.accessoryType = .disclosureIndicator
        case .updateStatus:
            cell.textLabel?.text = L10n.tr("updates.row.status")
            cell.selectionStyle = .none
            cell.accessoryType = .none
            switch UpdateChecker.shared.state {
            case .idle:
                cell.detailTextLabel?.text = L10n.tr("updates.status.idle")
                cell.detailTextLabel?.textColor = .secondaryLabel
            case .checking:
                cell.detailTextLabel?.text = L10n.tr("updates.status.checking")
                cell.detailTextLabel?.textColor = .secondaryLabel
            case .upToDate:
                cell.detailTextLabel?.text = L10n.tr("updates.status.up_to_date")
                cell.detailTextLabel?.textColor = .systemGreen
            case .updateAvailable(let ver):
                cell.detailTextLabel?.text = L10n.fmt("updates.status.available", ver)
                cell.detailTextLabel?.textColor = view.tintColor
            case .failed:
                cell.detailTextLabel?.text = L10n.tr("updates.status.failed")
                cell.detailTextLabel?.textColor = .systemOrange
            }
        case .updateCheck:
            let checking = UpdateChecker.shared.state == .checking
            cell.textLabel?.text = L10n.tr("updates.row.check")
            cell.textLabel?.textColor = checking ? .tertiaryLabel : view.tintColor
            cell.imageView?.image = UIImage(systemName: "arrow.triangle.2.circlepath")
            cell.selectionStyle = checking ? .none : .default
            if checking {
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.startAnimating()
                cell.accessoryView = spinner
                cell.accessoryType = .none
            } else {
                cell.accessoryView = nil
                cell.accessoryType = .none
            }
        case .updateOpenSileo:
            cell.textLabel?.text = L10n.tr("updates.row.sileo")
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "shippingbox")
            cell.accessoryType = .disclosureIndicator
        case .updateOpenRelease:
            cell.textLabel?.text = L10n.tr("updates.row.release")
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "safari")
            cell.accessoryType = .disclosureIndicator
        case .linkSource:
            cell.textLabel?.text = L10n.tr("about.source")
            cell.imageView?.image = UIImage(systemName: "chevron.left.forwardslash.chevron.right")
            cell.accessoryType = .disclosureIndicator
        case .linkIssue:
            cell.textLabel?.text = L10n.tr("about.issue")
            cell.imageView?.image = UIImage(systemName: "exclamationmark.bubble")
            cell.accessoryType = .disclosureIndicator
        case .linkLicense:
            cell.textLabel?.text = L10n.tr("about.license")
            cell.imageView?.image = UIImage(systemName: "doc.text")
            cell.detailTextLabel?.text = "MIT · OFL"
            cell.accessoryType = .disclosureIndicator
        case .color:
            cell.textLabel?.text = L10n.tr("style.color")
            let hex = store.string(key("Color"))
            cell.detailTextLabel?.text = colorFromHex(hex) != nil ? hex : L10n.tr("common.auto")
        case .colorSwatches:
            cell.selectionStyle = .none
            cell.accessoryType = .none
            let current = store.string(key("Color")).uppercased()
            let scroll = UIScrollView()
            scroll.showsHorizontalScrollIndicator = false
            let strip = UIStackView()
            strip.axis = .horizontal
            strip.alignment = .center
            strip.spacing = 10
            strip.translatesAutoresizingMaskIntoConstraints = false
            scroll.addSubview(strip)
            for swatch in Self.swatches {
                let button = UIButton(type: .system)
                let selected = swatch.hex.isEmpty ? current.isEmpty : current == swatch.hex.uppercased()
                button.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    button.widthAnchor.constraint(equalToConstant: 26),
                    button.heightAnchor.constraint(equalToConstant: 26)
                ])
                button.layer.cornerRadius = 13
                if swatch.hex.isEmpty {
                    button.backgroundColor = .tertiarySystemFill
                    button.setTitle("A", for: .normal)
                    button.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
                    button.setTitleColor(.label, for: .normal)
                } else {
                    button.backgroundColor = colorFromHex(swatch.hex)
                    button.layer.borderWidth = 0.5
                    button.layer.borderColor = UIColor.separator.cgColor
                }
                if selected {
                    button.layer.borderWidth = 2.5
                    button.layer.borderColor = view.tintColor.cgColor
                }
                button.accessibilityLabel = L10n.tr(swatch.labelKey)
                button.addAction(UIAction { [weak self] _ in
                    guard let self else { return }
                    self.save(swatch.hex, for: self.key("Color"))
                }, for: .touchUpInside)
                strip.addArrangedSubview(button)
            }
            scroll.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(scroll)
            NSLayoutConstraint.activate([
                scroll.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                scroll.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
                scroll.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 8),
                scroll.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -8),
                scroll.heightAnchor.constraint(equalToConstant: 32),
                strip.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
                strip.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
                strip.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
                strip.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
                strip.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
            ])
        case .scale, .horizontal, .vertical:
            let field: String
            let label: String
            let range: ClosedRange<Float>
            let fallback: Double
            let suffix: String
            let ptSuffix = " " + L10n.tr("unit.pt")
            switch sections[path.section].rows[path.row] {
            case .scale: (field, label, range, fallback, suffix) = ("Scale", L10n.tr("style.scale"), 50...180, 100, "%")
            case .horizontal: (field, label, range, fallback, suffix) = ("X", L10n.tr("style.offset_x"), -35...35, 0, ptSuffix)
            default: (field, label, range, fallback, suffix) = ("Y", L10n.tr("style.offset_y"), -12...12, 0, ptSuffix)
            }
            let settingKey = key(field)
            let value = store.number(settingKey, default: fallback)
            let titleLabel = UILabel()
            titleLabel.text = label
            titleLabel.font = .preferredFont(forTextStyle: .body)
            let valueLabel = UILabel()
            valueLabel.text = String(format: "%g%@", value, suffix)
            valueLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
            valueLabel.textColor = .secondaryLabel
            valueLabel.textAlignment = .right
            let topRow = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
            topRow.axis = .horizontal
            let slider = UISlider()
            slider.minimumValue = range.lowerBound
            slider.maximumValue = range.upperBound
            slider.value = Float(value)
            slider.addAction(UIAction { [weak valueLabel, weak slider] _ in
                guard let slider, let valueLabel else { return }
                valueLabel.text = String(format: "%g%@", slider.value.rounded(), suffix)
            }, for: .valueChanged)
            let commit = UIAction { [weak self, weak slider] _ in
                guard let self, let slider else { return }
                self.save(Double(slider.value.rounded()), for: settingKey, reloadTable: false)
            }
            slider.addAction(commit, for: .touchUpInside)
            slider.addAction(commit, for: .touchUpOutside)
            slider.addAction(commit, for: .touchCancel)
            let stack = UIStackView(arrangedSubviews: [topRow, slider])
            stack.axis = .vertical
            stack.spacing = 4
            stack.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                stack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
                stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 9),
                stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -9)
            ])
            cell.accessoryType = .none
        case .carrierName:
            cell.textLabel?.text = L10n.tr("style.carrier_name")
            cell.detailTextLabel?.text = customCarrierName.isEmpty ? L10n.tr("common.default") : customCarrierName
        case .pickImage:
            cell.textLabel?.text = L10n.tr(isCarrier ? "style.pick_logo" : "style.pick_image")
            cell.textLabel?.textColor = view.tintColor
            cell.accessoryType = .none
        case .removeImage:
            cell.textLabel?.text = L10n.tr(isCarrier ? "style.remove_logo" : "style.reset_icon")
            cell.textLabel?.textColor = picture == nil ? .tertiaryLabel : view.tintColor
            cell.selectionStyle = picture == nil ? .none : .default
            cell.accessoryType = .none
        case .backupSave:
            cell.textLabel?.text = L10n.tr("settings.backup.save")
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "arrow.down.doc")
            cell.accessoryType = .none
        case .backupRestore:
            cell.textLabel?.text = L10n.tr("settings.backup.restore")
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "arrow.counterclockwise")
            cell.detailTextLabel?.text = backupTimestampText()
            cell.detailTextLabel?.adjustsFontSizeToFitWidth = true
            cell.detailTextLabel?.minimumScaleFactor = 0.8
            cell.accessoryType = .none
        case .backupExport:
            cell.textLabel?.text = L10n.tr("settings.backup.export")
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "square.and.arrow.up")
            cell.accessoryType = .none
        case .backupImport:
            cell.textLabel?.text = L10n.tr("settings.backup.import")
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "square.and.arrow.down")
            cell.accessoryType = .none
        case .language:
            cell.textLabel?.text = L10n.tr("lang.title")
            cell.imageView?.image = UIImage(systemName: "globe")
            cell.detailTextLabel?.text = L10n.selectedLanguage.title
            cell.accessoryType = .disclosureIndicator
        case .theme:
            cell.textLabel?.text = L10n.tr("theme.title")
            cell.imageView?.image = UIImage(systemName: "paintpalette")
            cell.detailTextLabel?.text = AppTheme.current.title
            cell.accessoryType = .disclosureIndicator
        case .alarmLevel:
            cell.textLabel?.text = L10n.tr("tweaks.alarm_level")
            cell.imageView?.image = UIImage(systemName: "speaker.wave.3")
            cell.detailTextLabel?.text = "\(clampedAlarmPercent())%"
            cell.accessoryType = .disclosureIndicator
        case .controlCenterSettings:
            return centeredValueCell(title: L10n.tr("cc.styling"),
                                     symbol: "switch.2",
                                     detail: L10n.tr(store.bool("CCEnabled") ? "common.on" : "common.off"))
        case .resetControlCenter:
            cell.textLabel?.text = L10n.tr("cc.reset")
            cell.textLabel?.textColor = .systemRed
            cell.accessoryType = .none
        case .ccTintOpacity:
            let value = min(0.5, max(0.0, store.number("CCTintOpacity", default: 0.18)))
            return ccSliderCell(title: L10n.tr("cc.tint_opacity"), key: "CCTintOpacity",
                                range: 0.0...0.5, initial: value) { String(format: "%d%%", Int(($0 * 100).rounded())) }
        case .ccShimmerSpeed:
            let value = min(5.0, max(0.5, store.number("CCShimmerSpeed", default: 2.0)))
            return ccSliderCell(title: L10n.tr("cc.shimmer_speed"), key: "CCShimmerSpeed",
                                range: 0.5...5.0, initial: value) {
                String(format: "%.1f %@", locale: L10n.locale, $0, L10n.tr("unit.sec"))
            }
        case .ccShimmerStrength:
            let value = min(0.8, max(0.05, store.number("CCShimmerStrength", default: 0.35)))
            return ccSliderCell(title: L10n.tr("cc.shimmer_strength"), key: "CCShimmerStrength",
                                range: 0.05...0.8, initial: value) { String(format: "%d%%", Int(($0 * 100).rounded())) }
        case .respring:
            cell.textLabel?.text = L10n.tr("common.respring")
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "arrow.clockwise")
            cell.accessoryType = .none
        case .resetIndicator:
            cell.textLabel?.text = L10n.tr("common.reset")
            cell.textLabel?.textColor = .systemRed
            cell.accessoryType = .none
        case .resetGlobal:
            cell.textLabel?.text = L10n.tr("settings.reset.global")
            cell.textLabel?.textColor = .systemOrange
            cell.accessoryType = .none
        case .resetApps:
            cell.textLabel?.text = L10n.tr("settings.reset.apps")
            cell.textLabel?.textColor = .systemOrange
            cell.accessoryType = .none
        case .reset:
            cell.textLabel?.text = L10n.tr("settings.reset.all")
            cell.textLabel?.textColor = .systemRed
            cell.accessoryType = .none
        case .info(let label, let value):
            cell.textLabel?.text = label
            cell.detailTextLabel?.text = value
            cell.accessoryType = .none
            cell.selectionStyle = .none
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        switch sections[path.section].rows[path.row] {
        case .toggle, .info, .colorSwatches, .ccTintOpacity, .ccShimmerSpeed, .ccShimmerStrength:
            return
        case .controlCenterSettings:
            navigationController?.pushViewController(SettingsController.controlCenter(store: store), animated: true)
        case .resetControlCenter:
            confirmResetControlCenter()
        case .presetClean:
            confirmApplyPreset(minimal: false)
        case .presetMinimal:
            confirmApplyPreset(minimal: true)
        case .language:
            pickLanguage()
        case .theme:
            navigationController?.pushViewController(ThemePickerController(), animated: true)
        case .alarmLevel:
            pickAlarmLevel()
        case .respring:
            confirmRespring()
        case .indicatorList:
            navigationController?.pushViewController(SettingsController(store: store, page: .indicators), animated: true)
        case .duoSettings:
            navigationController?.pushViewController(SettingsController(store: store, page: .duo), animated: true)
        case .fontSettings:
            navigationController?.pushViewController(FontSettingsController(), animated: true)
        case .indicator(let item):
            navigationController?.pushViewController(SettingsController(store: store, page: .indicator(item)), animated: true)
        case .notifIconRadius:
            editNotifIconRadius()
        case .notifAutoHide:
            editNotifAutoHide()
        case .rgbSpeed:
            pickRGBSpeed()
        case .rgbPalette:
            pickRGBPalette()
        case .updateStatus:
            return
        case .updateCheck:
            if UpdateChecker.shared.state != .checking {
                UpdateChecker.shared.checkNow()
            }
        case .updateOpenSileo:
            UIApplication.shared.open(UpdateChecker.sileoSourceURL, options: [:]) { success in
                if !success {
                    UIApplication.shared.open(UpdateChecker.latestReleaseURL, options: [:], completionHandler: nil)
                }
            }
        case .updateOpenRelease:
            UIApplication.shared.open(UpdateChecker.latestReleaseURL, options: [:], completionHandler: nil)
        case .linkSource:
            UIApplication.shared.open(UpdateChecker.sourceCodeURL, options: [:], completionHandler: nil)
        case .linkIssue:
            UIApplication.shared.open(UpdateChecker.issuesURL, options: [:], completionHandler: nil)
        case .linkLicense:
            showLicenseInfo()
        case .color:
            editColor(key("Color"))
        case .scale:
            editNumber(key("Scale"), title: L10n.tr("style.scale.title"), range: 50...180, default: 100)
        case .horizontal:
            editNumber(key("X"), title: L10n.tr("style.offset_x.title"), range: -35...35)
        case .vertical:
            editNumber(key("Y"), title: L10n.tr("style.offset_y.title"), range: -12...12)
        case .carrierName:
            editCarrierName()
        case .pickImage:
            importingBackup = false
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.png, .jpeg], asCopy: true)
            picker.delegate = self
            present(picker, animated: true)
        case .removeImage:
            if picture != nil { save(nil, for: key("ImageData")) }
        case .backupSave:
            saveBackupNow()
        case .backupRestore:
            restoreLocalBackup()
        case .backupExport:
            exportBackupToFiles()
        case .backupImport:
            importingBackup = true
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.propertyList, .data], asCopy: true)
            picker.delegate = self
            present(picker, animated: true)
        case .resetIndicator:
            confirmResetIndicator()
        case .resetGlobal:
            confirmResetGlobal()
        case .resetApps:
            confirmResetApps()
        case .reset:
            confirmReset()
        }
    }

    private func confirmApplyPreset(minimal: Bool) {
        let titleKey = minimal ? "tweaks.preset.minimal.confirm_title" : "tweaks.preset.clean.confirm_title"
        let msgKey = minimal ? "tweaks.preset.minimal.confirm_msg" : "tweaks.preset.clean.confirm_msg"
        let alert = UIAlertController(title: L10n.tr(titleKey), message: L10n.tr(msgKey), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("tweaks.preset.apply"), style: .default) { [weak self] _ in
            guard let self else { return }
            var updates: [String: Any] = [:]
            for k in Self.cleanPresetKeys { updates[k] = true }
            for k in Self.minimalOnlyKeys { updates[k] = minimal }
            do {
                try self.store.setValues(updates)
                self.tableView.reloadData()
                self.updatePreview()
                self.showMessage(L10n.tr(minimal ? "tweaks.preset.applied_minimal" : "tweaks.preset.applied_clean"))
            } catch {
                self.showError(L10n.tr("err.save_tweak"))
            }
        })
        present(alert, animated: true)
    }

    private func pickLanguage() {
        let sheet = UIAlertController(title: L10n.tr("lang.title"), message: nil, preferredStyle: .actionSheet)
        let current = L10n.selectedLanguage
        for lang in AppLanguage.allCases {
            let label = lang == current ? "✓ \(lang.title)" : lang.title
            sheet.addAction(UIAlertAction(title: label, style: .default) { _ in
                guard L10n.selectedLanguage != lang else { return }
                DispatchQueue.main.async {
                    L10n.selectedLanguage = lang
                    (UIApplication.shared.delegate as? AppDelegate)?.reloadUI(selectedTab: 4)
                }
            })
        }
        sheet.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        present(sheet, animated: true)
    }

    private func pickRGBPalette() {
        let sheet = UIAlertController(title: L10n.tr("style.rgb_palette"), message: nil, preferredStyle: .actionSheet)
        let current = store.string("RGBPalette").isEmpty ? "rainbow" : store.string("RGBPalette")
        let options: [(id: String, key: String)] = [
            ("rainbow", "style.rgb_palette.rainbow"),
            ("pastel", "style.rgb_palette.pastel"),
            ("warm", "style.rgb_palette.warm")
        ]
        for option in options {
            let name = L10n.tr(option.key)
            let label = option.id == current ? "✓ \(name)" : name
            sheet.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                self?.save(option.id, for: "RGBPalette")
            })
        }
        sheet.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        present(sheet, animated: true)
    }

    private func showLicenseInfo() {
        let alert = UIAlertController(
            title: L10n.tr("about.license"),
            message: L10n.tr("about.license.msg"),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: L10n.tr("about.license.open"), style: .default) { _ in
            UIApplication.shared.open(UpdateChecker.licenseURL, options: [:], completionHandler: nil)
        })
        alert.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .cancel))
        present(alert, animated: true)
    }

    private func pickRGBSpeed() {
        let sheet = UIAlertController(title: L10n.tr("style.rgb_speed"), message: L10n.tr("style.rgb_speed.msg"), preferredStyle: .actionSheet)
        let options: [(String, Double)] = [
            (L10n.tr("style.rgb_speed.slow"), 0.24),
            (L10n.tr("style.rgb_speed.normal"), 0.12),
            (L10n.tr("style.rgb_speed.fast"), 0.06)
        ]
        for (name, interval) in options {
            let secSuffix = L10n.tr("unit.sec")
            let label = String(format: "%@ (%.2f %@)", locale: L10n.locale, name, interval, secSuffix)
            sheet.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                self?.save(interval, for: "RGBSpeed")
            })
        }
        sheet.addAction(UIAlertAction(title: L10n.tr("style.rgb_speed.custom"), style: .default) { [weak self] _ in
            guard let self else { return }
            let current = String(format: "%.2f", self.clampedRGBSpeed())
            self.editText(L10n.tr("style.rgb_speed.custom_title"),
                          message: L10n.tr("style.rgb_speed.custom_msg"),
                          current: current,
                          placeholder: "0.12",
                          keyboard: .decimalPad) { [weak self] raw in
                guard let self else { return }
                let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
                guard let value = Double(normalized), value.isFinite, (0.04...0.30).contains(value) else {
                    self.showError(L10n.tr("err.invalid_number"))
                    return
                }
                self.save(self.clampedRGBSpeed(value), for: "RGBSpeed")
            }
        })
        sheet.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        present(sheet, animated: true)
    }

    private func clampedAlarmPercent(_ raw: Int? = nil) -> Int {
        let value = raw ?? Int(store.number("AlarmBoostLevel", default: 200).rounded())
        let allowed = [150, 200, 300]
        return allowed.min(by: { abs($0 - value) < abs($1 - value) }) ?? 200
    }

    private func pickAlarmLevel() {
        let sheet = UIAlertController(title: L10n.tr("tweaks.alarm_level"), message: nil, preferredStyle: .actionSheet)
        let current = clampedAlarmPercent()
        for level in [150, 200, 300] {
            let mark = level == current ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: "\(mark)\(level)%", style: .default) { [weak self] _ in
                self?.save(level, for: "AlarmBoostLevel")
            })
        }
        sheet.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        present(sheet, animated: true)
    }

    private func backupTimestampText() -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: SettingsStore.backupFile.path),
              let date = attrs[.modificationDate] as? Date else { return L10n.tr("common.none") }
        return Self.formatBackupDate(date)
    }

    @objc private func confirmRespring() {
        let alert = UIAlertController(title: L10n.tr("respring.title"),
            message: L10n.tr("respring.msg"),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.respring"), style: .destructive) { _ in
            let name = CFNotificationName(rawValue: "com.meow.ios20ss.respring" as CFString)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
        })
        present(alert, animated: true)
    }

    private func makeStatusHeader() -> UIView {
        let enabled = store.bool("Enabled")
        let styledCount = customizedIndicatorCount()
        let fontName = fontStore.selectedTitle

        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 14
        card.clipsToBounds = true

        let logo = UIImageView(image: Self.cachedLogo)
        logo.contentMode = .scaleAspectFit

        let titleLabel = UILabel()
        titleLabel.text = L10n.tr("app.name")
        titleLabel.font = .systemFont(ofSize: 18, weight: .bold)

        let dot = UIView()
        dot.backgroundColor = enabled ? .systemGreen : .systemGray3
        dot.layer.cornerRadius = 4

        let statusLabel = UILabel()
        var parts = [L10n.tr(enabled ? "common.active" : "common.off")]
        if styledCount > 0 {
            parts.append(L10n.fmt("common.styled_count", styledCount))
        } else if fontStore.preset != .system {
            parts.append(fontName)
        }
        statusLabel.text = parts.joined(separator: " · ")
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.textColor = .secondaryLabel
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.78
        statusLabel.lineBreakMode = .byTruncatingTail

        let statusRow = UIStackView(arrangedSubviews: [dot, statusLabel])
        statusRow.axis = .horizontal
        statusRow.alignment = .center
        statusRow.spacing = 6

        let textStack = UIStackView(arrangedSubviews: [titleLabel, statusRow])
        textStack.axis = .vertical
        textStack.spacing = 2

        let respringBtn = UIButton(type: .system)
        var config = UIButton.Configuration.tinted()
        config.title = L10n.tr("common.respring")
        config.image = UIImage(systemName: "arrow.clockwise")
        config.imagePadding = 5
        config.cornerStyle = .capsule
        config.buttonSize = .small
        respringBtn.configuration = config
        respringBtn.addTarget(self, action: #selector(confirmRespring), for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [logo, textStack, respringBtn])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)

        let header = UIView(frame: CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 84))
        card.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(card)
        NSLayoutConstraint.activate([
            logo.widthAnchor.constraint(equalToConstant: 44),
            logo.heightAnchor.constraint(equalToConstant: 44),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            card.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            card.topAnchor.constraint(equalTo: header.topAnchor, constant: 4),
            card.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -8),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: card.centerYAnchor)
        ])
        respringBtn.setContentHuggingPriority(.required, for: .horizontal)
        respringBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
        return header
    }

    private func updatePreview() {
        stopPreviewRGB()
        if case .tweak = page {
            tableView.tableHeaderView = makeStatusHeader()
            return
        }
        if case .settings = page {
            tableView.tableHeaderView = SettingsHeaderView().fitted(to: tableView.bounds.width)
            return
        }
        if isDuoPage {
            let caption = UILabel()
            caption.text = L10n.tr("common.preview")
            caption.font = .preferredFont(forTextStyle: .caption1)
            caption.textColor = .secondaryLabel

            let scale = min(1.8, max(0.5, store.number("DuoScale", default: 100) / 100))
            let showPct = store.bool("DuoShowPercent")
            let isRGB = store.bool("DuoRGB")
            let tint = isRGB ? UIColor.systemTeal : (colorFromHex(store.string("DuoColor")) ?? UIColor.systemGreen)

            let stack = UIStackView()
            stack.axis = .horizontal
            stack.alignment = .center
            stack.spacing = 4 * scale

            let ring = UIView()
            let diameter = 24 * scale
            ring.layer.cornerRadius = diameter / 2
            ring.layer.borderWidth = max(2, 2.8 * scale)
            ring.layer.borderColor = tint.cgColor
            let wifi = UIImageView(image: UIImage(systemName: "wifi")?.withRenderingMode(.alwaysTemplate))
            wifi.tintColor = tint
            wifi.contentMode = .scaleAspectFit
            ring.addSubview(wifi)
            wifi.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                ring.widthAnchor.constraint(equalToConstant: diameter),
                ring.heightAnchor.constraint(equalToConstant: diameter),
                wifi.centerXAnchor.constraint(equalTo: ring.centerXAnchor),
                wifi.centerYAnchor.constraint(equalTo: ring.centerYAnchor),
                wifi.widthAnchor.constraint(equalToConstant: 12 * scale),
                wifi.heightAnchor.constraint(equalToConstant: 12 * scale)
            ])
            stack.addArrangedSubview(ring)
            var pctLabel: UILabel?
            if showPct {
                let pct = UILabel()
                pct.text = "86"
                pct.textColor = tint
                pct.font = .monospacedDigitSystemFont(ofSize: 15 * scale, weight: .semibold)
                stack.addArrangedSubview(pct)
                pctLabel = pct
            }
            stack.transform = CGAffineTransform(translationX: store.number("DuoX"), y: store.number("DuoY"))

            let card = UIView()
            card.backgroundColor = .secondarySystemGroupedBackground
            card.layer.cornerRadius = 12
            card.clipsToBounds = true
            let header = UIView(frame: CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 100))
            header.addSubview(card)
            card.addSubview(caption)
            card.addSubview(stack)
            for subview in [card, caption, stack] { subview.translatesAutoresizingMaskIntoConstraints = false }
            NSLayoutConstraint.activate([
                card.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
                card.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
                card.topAnchor.constraint(equalTo: header.topAnchor, constant: 4),
                card.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -8),
                caption.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
                caption.topAnchor.constraint(equalTo: card.topAnchor, constant: 11),
                stack.leadingAnchor.constraint(equalTo: caption.leadingAnchor),
                stack.centerYAnchor.constraint(equalTo: card.centerYAnchor, constant: 8)
            ])
            tableView.tableHeaderView = header
            if isRGB {
                startPreviewRGB { [weak ring, weak wifi, weak pctLabel] color in
                    ring?.layer.borderColor = color.cgColor
                    wifi?.tintColor = color
                    pctLabel?.textColor = color
                }
            }
            return
        }
        guard let item = indicator else { return }
        let caption = UILabel()
        caption.text = L10n.tr("common.preview")
        caption.font = .preferredFont(forTextStyle: .caption1)
        caption.textColor = .secondaryLabel

        let sample: UIView
        let artwork = picture
        let isRGB = store.bool(key("RGB"))
        var applyRGB: ((UIColor) -> Void)?
        if isCarrier && artwork == nil {
            let label = UILabel()
            label.text = customCarrierName.isEmpty ? L10n.tr("ind.carrier") : customCarrierName
            label.font = .preferredFont(forTextStyle: .headline)
            label.lineBreakMode = .byTruncatingTail
            if isRGB {
                label.textColor = .systemTeal
                applyRGB = { [weak label] color in label?.textColor = color }
            }
            sample = label
        } else {
            let image = artwork ?? UIImage(systemName: item.symbol)
            let tint = isRGB ? UIColor.systemTeal : colorFromHex(store.string(key("Color")))
            let renderedImage: UIImage?
            if tint != nil {
                renderedImage = image?.withRenderingMode(.alwaysTemplate)
            } else if artwork != nil {
                renderedImage = image?.withRenderingMode(.alwaysOriginal)
            } else {
                renderedImage = image
            }
            let imageView = UIImageView(image: renderedImage)
            imageView.tintColor = tint ?? .label
            imageView.contentMode = .scaleAspectFit
            let scale = min(1.8, max(0.5, store.number(key("Scale"), default: 100) / 100))
            imageView.transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                tx: store.number(key("X")), ty: store.number(key("Y")))
            if isRGB {
                applyRGB = { [weak imageView] color in imageView?.tintColor = color }
            }
            sample = imageView
        }

        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 12
        card.clipsToBounds = true
        let headerHeight = max(92, ceil(caption.font.lineHeight) + 71)
        let header = UIView(frame: CGRect(x: 0, y: 0, width: tableView.bounds.width, height: headerHeight))
        header.addSubview(card)
        card.addSubview(caption)
        card.addSubview(sample)
        for subview in [card, caption, sample] { subview.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            card.topAnchor.constraint(equalTo: header.topAnchor, constant: 4),
            card.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -8),
            caption.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            caption.topAnchor.constraint(equalTo: card.topAnchor, constant: 11),
            sample.leadingAnchor.constraint(equalTo: caption.leadingAnchor),
            sample.trailingAnchor.constraint(lessThanOrEqualTo: card.trailingAnchor, constant: -16),
            sample.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: 9),
            sample.heightAnchor.constraint(equalToConstant: 30)
        ])
        if sample is UIImageView { sample.widthAnchor.constraint(equalToConstant: isCarrier ? 100 : 30).isActive = true }
        tableView.tableHeaderView = header
        if let applyRGB {
            startPreviewRGB(apply: applyRGB)
        }
    }

    private func save(_ value: Any?, for key: String, reloadTable: Bool = true) {
        do {
            try store.set(value, for: key)
            if reloadTable { tableView.reloadData() }
            updatePreview()
        } catch { showError(L10n.tr("err.save_tweak")) }
    }

    private func showError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            let alert = UIAlertController(title: L10n.tr("app.name"), message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .cancel))
            self?.present(alert, animated: true)
        }
    }

    private func editText(_ title: String, message: String? = nil, current: String, placeholder: String? = nil,
                          keyboard: UIKeyboardType = .default, apply: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = current
            field.placeholder = placeholder
            field.keyboardType = keyboard
            field.clearButtonMode = .whileEditing
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.save"), style: .default) { [weak alert] _ in
            apply(alert?.textFields?.first?.text ?? "")
        })
        present(alert, animated: true)
    }

    private func editCarrierName() {
        editText(L10n.tr("style.carrier_name"),
                 message: L10n.tr("style.carrier_name.msg"),
                 current: customCarrierName,
                 placeholder: L10n.tr("style.carrier_name.placeholder")) { [weak self] text in
            let name = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
            self?.save(name, for: "CarrierText")
        }
    }

    private func editNumber(_ key: String, title: String, range: ClosedRange<Double>, default fallback: Double = 0) {
        let message = L10n.fmt("err.range_fmt", range.lowerBound, range.upperBound)
        let current = String(format: "%g", store.number(key, default: fallback))
        editText(title, message: message, current: current,
                 keyboard: range.lowerBound < 0 ? .numbersAndPunctuation : .decimalPad) { [weak self] text in
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            guard let value = Double(normalized), value.isFinite, range.contains(value) else {
                self?.showError(L10n.tr("err.invalid_number"))
                return
            }
            self?.save(value, for: key)
        }
    }

    private func customizedIndicatorCount() -> Int {
        Indicator.all.filter { item in
            let k = item.key
            return store.bool(k + "RGB")
                || colorFromHex(store.string(k + "Color")) != nil
                || store.hasPicture(k)
                || store.number(k + "Scale", default: 100) != 100
                || store.number(k + "X") != 0
                || store.number(k + "Y") != 0
                || (k == "Carrier" && !store.string("CarrierText").isEmpty)
                || (k == "VPN" && store.bool("VPNEnabled"))
        }.count
    }

    private func editOptionalNumber(key: String, title: String, message: String,
                                    range: ClosedRange<Double>, minPositive: Double? = nil,
                                    offTitle: String, offValue: Double) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addTextField { [weak self] field in
            let current = self?.store.number(key, default: offValue) ?? offValue
            field.text = current != offValue ? String(format: "%g", current) : ""
            let lower = minPositive ?? range.lowerBound
            field.placeholder = "\(Int(lower))–\(Int(range.upperBound))"
            field.keyboardType = .decimalPad
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: offTitle, style: .default) { [weak self] _ in
            self?.save(offValue, for: key)
        })
        alert.addAction(UIAlertAction(title: L10n.tr("common.save"), style: .default) { [weak self, weak alert] _ in
            let raw = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            if raw.isEmpty {
                self?.save(offValue, for: key)
                return
            }
            let invalidMessage = minPositive.map { L10n.fmt("err.invalid_opt_pos", Int($0), Int(range.upperBound)) }
                ?? L10n.fmt("err.invalid_opt", Int(range.lowerBound), Int(range.upperBound))
            guard let value = Double(raw), value.isFinite, range.contains(value) else {
                self?.showError(invalidMessage)
                return
            }
            if let minPositive, value != offValue, value < minPositive {
                self?.showError(invalidMessage)
                return
            }
            self?.save(value, for: key)
        })
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        present(alert, animated: true)
    }

    private func editNotifAutoHide() {
        editOptionalNumber(key: "NotifAutoHideSeconds", title: L10n.tr("tweaks.auto_hide"),
                           message: L10n.tr("tweaks.auto_hide.msg"),
                           range: 0...30, minPositive: 1, offTitle: L10n.tr("common.off"), offValue: 0)
    }

    private func editNotifIconRadius() {
        editOptionalNumber(key: "NotifIconRadius", title: L10n.tr("tweaks.corner_radius"),
                           message: L10n.tr("tweaks.corner_radius.msg"),
                           range: 0...24, offTitle: L10n.tr("common.default"), offValue: -1)
    }

    private func editColor(_ key: String) {
        let alert = UIAlertController(title: L10n.tr("style.color"), message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("style.color_picker"), style: .default) { [weak self] _ in
            guard let self else { return }
            let picker = UIColorPickerViewController()
            self.pickerKey = key
            picker.delegate = self
            picker.supportsAlpha = false
            picker.selectedColor = colorFromHex(self.store.string(key)) ?? self.view.tintColor
            self.present(picker, animated: true)
        })
        alert.addAction(UIAlertAction(title: L10n.tr("style.enter_hex"), style: .default) { [weak self] _ in
            guard let self else { return }
            self.editText(L10n.tr("style.hex"), current: self.store.string(key), placeholder: "#007AFF") { [weak self] text in
                guard let color = colorFromHex(text), let hex = hexFromColor(color) else {
                    self?.showError(L10n.tr("err.invalid_hex"))
                    return
                }
                self?.save(hex, for: key)
            }
        })
        alert.addAction(UIAlertAction(title: L10n.tr("common.auto"), style: .default) { [weak self] _ in self?.save("", for: key) })
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        present(alert, animated: true)
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        if !continuously, let key = pickerKey, let hex = hexFromColor(color) { save(hex, for: key) }
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        if let key = pickerKey, let hex = hexFromColor(viewController.selectedColor), store.string(key) != hex {
            save(hex, for: key)
        }
        pickerKey = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        importingBackup = false
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { importingBackup = false; return }
        if importingBackup {
            importingBackup = false
            importBackup(from: url)
            return
        }
        guard let item = indicator else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let maxBytes = 12 * 1024 * 1024
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxBytes, let file = try? Data(contentsOf: url, options: .mappedIfSafe), file.count <= maxBytes,
              let source = UIImage(data: file), (1...4096).contains(source.size.width),
              (1...4096).contains(source.size.height) else {
            showError(L10n.tr("err.invalid_image"))
            return
        }
        let factor = min(1, 120 / max(source.size.width, source.size.height))
        let thumbnailSize = CGSize(width: max(1, (source.size.width * factor).rounded()),
                                   height: max(1, (source.size.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: thumbnailSize, format: format).pngData { _ in
            source.draw(in: CGRect(origin: .zero, size: thumbnailSize))
        }
        save(data, for: item.key + "ImageData")
    }

    private func saveBackupNow() {
        do {
            store.reload()
            try store.writeBackup()
            let fontStore = FontStore()
            fontStore.reload()
            try fontStore.writeBackup()
            tableView.reloadData()
            showMessage(L10n.tr("backup.saved"))
        } catch { showError(L10n.tr("backup.save_failed")) }
    }

    private func applyBackup(_ payload: ValidatedBackup, successKey: String, failKey: String) {
        do {
            _ = try PropertyListSerialization.data(fromPropertyList: payload.settings, format: .binary, options: 0)
            if let fonts = payload.fonts {
                _ = try PropertyListSerialization.data(fromPropertyList: fonts, format: .binary, options: 0)
            }
            try store.restore(from: payload.settings)
            if let fonts = payload.fonts {
                try FontStore().restore(from: fonts)
            }
            fontStore.reload()
            tableView.reloadData()
            updatePreview()
            showMessage(L10n.tr(successKey))
        } catch {
            showError(L10n.tr(failKey))
        }
    }

    private func restoreLocalBackup() {
        guard let settingsResult = SettingsStore.readBackupData() else {
            showError(L10n.tr("backup.none"))
            return
        }
        let settingsData: Data
        switch settingsResult {
        case .success(let data): settingsData = data
        case .failure(let err):
            showError(err.message)
            return
        }
        guard let rawSettings = (try? PropertyListSerialization.propertyList(from: settingsData, options: [], format: nil)) as? [String: Any] else {
            showError(L10n.tr("backup.invalid"))
            return
        }
        if case .failure(let err) = validateSettingsDict(rawSettings) {
            showError(err.message)
            return
        }

        var validatedFonts: [String: Any]?
        if FileManager.default.fileExists(atPath: FontStore.backupFile.path) {
            let fontSize = (try? FontStore.backupFile.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard fontSize <= maxBackupBytes else {
                showError(L10n.tr("backup.too_large"))
                return
            }
            guard let fontData = try? Data(contentsOf: FontStore.backupFile, options: .mappedIfSafe),
                  fontData.count <= maxBackupBytes,
                  let fontDict = (try? PropertyListSerialization.propertyList(from: fontData, options: [], format: nil)) as? [String: Any] else {
                showError(L10n.tr("backup.invalid"))
                return
            }
            if case .failure(let err) = validateFontsDict(fontDict) {
                showError(err.message)
                return
            }
            validatedFonts = fontDict
        }

        let payload = ValidatedBackup(settings: rawSettings, fonts: validatedFonts, appVersion: nil, exportedAt: nil)
        let alert = UIAlertController(title: L10n.tr("backup.restore_confirm_title"),
                                      message: L10n.tr("backup.restore_confirm_msg"),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("backup.restore_confirm_action"), style: .destructive) { [weak self] _ in
            self?.applyBackup(payload, successKey: "backup.restored", failKey: "backup.restore_failed")
        })
        present(alert, animated: true)
    }

    private func exportBackupToFiles() {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.8.0"
        let bundle: [String: Any] = [
            "version": 2,
            "exportedAt": Date(),
            "appVersion": appVersion,
            "settings": store.rawValues(),
            "fonts": FontStore().rawValues()
        ]
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: bundle, format: .binary, options: 0)
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("iOs20sS-Backup.plist")
            try data.write(to: temp, options: .atomic)
            let picker = UIDocumentPickerViewController(forExporting: [temp], asCopy: true)
            present(picker, animated: true)
        } catch { showError(L10n.tr("backup.export_failed")) }
    }

    private func importBackup(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard fileSize <= maxBackupBytes else {
            showError(L10n.tr("backup.too_large"))
            return
        }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            showError(L10n.tr("backup.invalid"))
            return
        }
        let payload: ValidatedBackup
        switch parseBackupData(data) {
        case .success(let parsed):
            payload = parsed
        case .failure(let err):
            showError(err.message)
            return
        }

        var lines: [String] = [L10n.tr(payload.fonts != nil ? "backup.import_confirm_msg_fonts" : "backup.import_confirm_msg")]
        if let appVersion = payload.appVersion, !appVersion.isEmpty {
            lines.append(L10n.fmt("backup.import_meta_version", appVersion))
        }
        if let exportedAt = payload.exportedAt {
            lines.append(L10n.fmt("backup.import_meta_date", Self.formatBackupDate(exportedAt)))
        }
        let alert = UIAlertController(title: L10n.tr("backup.import_confirm_title"),
                                      message: lines.joined(separator: "\n"),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("backup.import_confirm_action"), style: .destructive) { [weak self] _ in
            self?.applyBackup(payload, successKey: "backup.imported", failKey: "backup.import_failed")
        })
        present(alert, animated: true)
    }

    private func showMessage(_ message: String) {
        let alert = UIAlertController(title: L10n.tr("app.name"), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .cancel))
        present(alert, animated: true)
    }

    private func centeredValueCell(title: String, symbol: String, detail: String) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .default
        cell.accessoryType = .disclosureIndicator
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.tintColor = view.tintColor
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24)
        ])
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        let detailLabel = UILabel()
        detailLabel.text = detail
        detailLabel.font = .preferredFont(forTextStyle: .body)
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 1
        detailLabel.setContentHuggingPriority(.required, for: .horizontal)
        detailLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let stack = UIStackView(arrangedSubviews: [icon, titleLabel, detailLabel])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -10)
        ])
        return cell
    }

    private func ccSliderCell(title: String, key: String, range: ClosedRange<Double>, initial: Double,
                              format: @escaping (Double) -> String) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none
        cell.accessoryType = .none
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .preferredFont(forTextStyle: .body)
        let valueLabel = UILabel()
        valueLabel.text = format(initial)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        valueLabel.textColor = .secondaryLabel
        valueLabel.textAlignment = .right
        let topRow = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        topRow.axis = .horizontal
        topRow.spacing = 8
        let slider = UISlider()
        slider.minimumValue = Float(range.lowerBound)
        slider.maximumValue = Float(range.upperBound)
        slider.value = Float(initial)
        slider.tintColor = view.tintColor
        slider.addAction(UIAction { [weak valueLabel, weak slider] _ in
            guard let slider, let valueLabel else { return }
            valueLabel.text = format(Double(slider.value))
        }, for: .valueChanged)
        let commit = UIAction { [weak self, weak slider] _ in
            guard let self, let slider else { return }
            self.save(Double(slider.value), for: key, reloadTable: false)
        }
        slider.addAction(commit, for: .touchUpInside)
        slider.addAction(commit, for: .touchUpOutside)
        slider.addAction(commit, for: .touchCancel)
        let stack = UIStackView(arrangedSubviews: [topRow, slider])
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -9)
        ])
        return cell
    }

    private func confirmResetControlCenter() {
        let alert = UIAlertController(title: L10n.tr("cc.reset.title"),
                                      message: L10n.tr("cc.reset.msg"),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.reset"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try self.store.removeKeys(["CCEnabled", "CCColor", "CCRGB", "CCShimmer", "CCColoredIcons",
                                           "CCShimmerSpeed", "CCShimmerStrength", "CCTintOpacity"])
                self.tableView.reloadData()
            } catch { self.showError(L10n.tr("cc.reset.failed")) }
        })
        present(alert, animated: true)
    }

    private func confirmResetIndicator() {
        if isDuoPage {
            let alert = UIAlertController(title: L10n.tr("reset.duo.title"),
                message: L10n.tr("reset.duo.msg"),
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: L10n.tr("common.reset"), style: .destructive) { [weak self] _ in
                guard let self else { return }
                let keys = ["DuoEnabled", "DuoHideNative", "DuoShowPercent", "DuoChargingPulse", "DuoColor", "DuoRGB", "DuoScale", "DuoX", "DuoY"]
                do {
                    try self.store.removeKeys(keys)
                    self.tableView.reloadData()
                    self.updatePreview()
                } catch { self.showError(L10n.tr("reset.duo.failed")) }
            })
            present(alert, animated: true)
            return
        }
        guard let item = indicator else { return }
        let alert = UIAlertController(title: L10n.fmt("reset.ind.title", item.title),
            message: L10n.tr("reset.ind.msg"),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.reset"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            var keys = ["Color", "Scale", "X", "Y", "RGB", "ImageData"].map { item.key + $0 }
            if item.key == "Carrier" { keys.append("CarrierText") }
            if item.key == "VPN" { keys.append("VPNEnabled") }
            do {
                try self.store.removeKeys(keys)
                self.tableView.reloadData()
                self.updatePreview()
            } catch { self.showError(L10n.tr("reset.ind.failed")) }
        })
        present(alert, animated: true)
    }

    private func confirmResetGlobal() {
        let alert = UIAlertController(title: L10n.tr("reset.global.title"),
            message: L10n.tr("reset.global.msg"),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.reset"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                let fontStore = FontStore()
                let savedAppPresets = fontStore.appPresets
                try fontStore.reset()
                for (bid, raw) in savedAppPresets {
                    if let preset = FontPreset(rawValue: raw) { try fontStore.setPreset(preset, for: bid) }
                }
                try self.store.resetGlobalOnly()
                self.fontStore.reload()
                self.tableView.reloadData()
                self.updatePreview()
            } catch { self.showError(L10n.tr("reset.global.failed")) }
        })
        present(alert, animated: true)
    }

    private func confirmResetApps() {
        let alert = UIAlertController(title: L10n.tr("reset.apps.title"),
            message: L10n.tr("reset.apps.msg"),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.reset"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try self.store.removeAllAppOverrides()
                try self.store.removeAllAppNames()
                try FontStore().removeAllAppPresets()
                self.tableView.reloadData()
            } catch { self.showError(L10n.tr("reset.apps.failed")) }
        })
        present(alert, animated: true)
    }

    private func confirmReset() {
        let alert = UIAlertController(title: L10n.tr("reset.all.title"),
            message: L10n.tr("reset.all.msg"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.reset"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try FontStore().reset()
                try self.store.reset()
                self.fontStore.reload()
                self.tableView.reloadData()
                self.updatePreview()
            } catch { self.showError(L10n.tr("reset.all.failed")) }
        })
        present(alert, animated: true)
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    private func makeTab(_ root: UIViewController, title: String, symbol: String) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: root)
        navigation.navigationBar.prefersLargeTitles = true
        root.navigationItem.largeTitleDisplayMode = .always
        navigation.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: symbol), tag: 0)
        return navigation
    }

    private func buildTabs() -> UITabBarController {
        let store = SettingsStore()
        let tabs = UITabBarController()
        tabs.viewControllers = [
            makeTab(SettingsController.tweak(store: store), title: L10n.tr("tab.tweaks"), symbol: "slider.horizontal.3"),
            makeTab(SettingsController.ui(store: store), title: L10n.tr("tab.style"), symbol: "paintbrush"),
            makeTab(PerAppListController(globalStore: store), title: L10n.tr("tab.apps"), symbol: "apps.iphone"),
            makeTab(MoreInfoController(), title: L10n.tr("tab.info"), symbol: "info.circle"),
            makeTab(SettingsController.settings(store: store), title: L10n.tr("tab.settings"), symbol: "gearshape")
        ]
        return tabs
    }

    func applyTheme() {
        let theme = AppTheme.current
        AppTheme.apply(to: window)
        UIView.appearance().tintColor = theme.tintColor
        guard let tabs = window?.rootViewController as? UITabBarController else { return }
        tabs.tabBar.tintColor = theme.tintColor
        for case let navigation as UINavigationController in tabs.viewControllers ?? [] {
            for controller in navigation.viewControllers where controller.isViewLoaded {
                if let table = (controller as? UITableViewController)?.tableView {
                    table.reloadData()
                }
                controller.view.setNeedsLayout()
            }
        }
    }

    func reloadUI(selectedTab: Int, pushThemePicker: Bool = false) {
        guard let window else { return }
        if let presented = window.rootViewController?.presentedViewController {
            presented.dismiss(animated: false)
        }
        let tabs = buildTabs()
        let index = min(selectedTab, (tabs.viewControllers?.count ?? 1) - 1)
        tabs.selectedIndex = index
        window.rootViewController = tabs
        window.makeKeyAndVisible()
        applyTheme()
        if pushThemePicker,
           let navigation = tabs.viewControllers?[index] as? UINavigationController {
            navigation.pushViewController(ThemePickerController(), animated: false)
        }
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        SettingsStore.syncAdBlockFromDisk()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = buildTabs()
        self.window = window
        applyTheme()
        window.makeKeyAndVisible()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            UpdateChecker.shared.checkIfNeeded()
        }
        return true
    }
}
