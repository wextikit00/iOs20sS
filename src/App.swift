import UIKit
import UniformTypeIdentifiers

private struct Indicator {
    let key: String
    let title: String
    let symbol: String

    static let all: [Indicator] = [
        .init(key: "WiFi", title: "Wi-Fi", symbol: "wifi"),
        .init(key: "Cellular", title: "Cellular", symbol: "cellularbars"),
        .init(key: "VPN", title: "VPN", symbol: "lock.shield"),
        .init(key: "Battery", title: "Battery", symbol: "battery.75"),
        .init(key: "Airplane", title: "Airplane Mode", symbol: "airplane"),
        .init(key: "Focus", title: "Focus", symbol: "moon"),
        .init(key: "Carrier", title: "Carrier", symbol: "simcard"),
        .init(key: "Rotation", title: "Rotation Lock", symbol: "lock.rotation"),
        .init(key: "Alarm", title: "Alarm", symbol: "alarm"),
        .init(key: "Location", title: "Location", symbol: "location"),
        .init(key: "Bluetooth", title: "Bluetooth", symbol: "wave.3.right"),
        .init(key: "AirPlay", title: "AirPlay", symbol: "airplay.video"),
        .init(key: "Hotspot", title: "Hotspot", symbol: "personalhotspot"),
        .init(key: "CarPlay", title: "CarPlay", symbol: "car")
    ]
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

    static func readBackup() -> [String: Any]? {
        readDict(from: backupFile)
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
        if key == "DuoHideNative" || key == "DuoChargingPulse" { return true }
        return false
    }
    func string(_ key: String) -> String { value(for: key) as? String ?? "" }
    func number(_ key: String, default fallback: Double = 0) -> Double {
        let value = (self.value(for: key) as? NSNumber)?.doubleValue ?? fallback
        return value.isFinite ? value : fallback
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

    private func save(_ next: [String: Any]) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: next, format: .binary, options: 0)
        try data.write(to: Self.file, options: .atomic)
        let dir = Self.backupFile.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: Self.backupFile, options: .atomic)
        values = next
        let name = CFNotificationName(rawValue: "com.meow.ios20ss.settings-changed" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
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
        case tweak, ui, settings, duo, indicators, indicator(Indicator)
    }

    private enum Row {
        case toggle(String, String)
        case indicatorList, duoSettings, fontSettings, indicator(Indicator)
        case notifIconRadius, notifAutoHide
        case color, colorSwatches, scale, horizontal, vertical, carrierName, pickImage, removeImage
        case backupSave, backupRestore, backupExport, backupImport
        case respring
        case resetIndicator, resetGlobal, resetApps, reset
        case info(String, String)
    }

    private static let swatches: [(label: String, hex: String)] = [
        ("Auto", ""), ("White", "#FFFFFF"), ("Red", "#FF3B30"), ("Orange", "#FF9500"),
        ("Yellow", "#FFCC00"), ("Green", "#34C759"), ("Mint", "#00C7BE"), ("Cyan", "#32ADE6"),
        ("Blue", "#007AFF"), ("Indigo", "#5856D6"), ("Purple", "#AF52DE"), ("Pink", "#FF2D55")
    ]

    private struct Section {
        var title: String? = nil
        var footer: String? = nil
        var rows: [Row]
    }

    private let store: SettingsStore
    private let page: Page
    private var pickerKey: String?
    private var importingBackup = false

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

    private var isDuoPage: Bool {
        if case .duo = page { return true }
        return false
    }

    private var keyPrefix: String { isDuoPage ? "Duo" : (indicator?.key ?? "") }

    private init(store: SettingsStore, page: Page) {
        self.store = store
        self.page = page
        super.init(style: .insetGrouped)
        switch page {
        case .tweak: title = "Tweaks"
        case .ui: title = "Style"
        case .settings: title = "Settings"
        case .duo: title = "Duo 3-in-1"
        case .indicators: title = "Indicators"
        case .indicator(let indicator): title = indicator.title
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
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Respring", style: .plain, target: self, action: #selector(confirmRespring))
        }
        updatePreview()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        store.reload()
        tableView.reloadData()
        updatePreview()
    }

    private var sections: [Section] {
        switch page {
        case .tweak:
            return [
                Section(title: "General",
                        rows: [.toggle("Enable Tweak", "Enabled")]),
                Section(title: "Home Screen",
                        footer: "Respring after toggling Today View or App Library.",
                        rows: [
                            .toggle("Hide Home Bar", "HideHomeBar"),
                            .toggle("Hide Breadcrumbs", "HideBreadcrumbs"),
                            .toggle("Hide App Labels", "HideAppLabels"),
                            .toggle("Hide Page Dots", "HidePageDots"),
                            .toggle("Hide App Badges", "HideBadges"),
                            .toggle("Transparent Dock", "HideDockBackground"),
                            .toggle("Transparent Folders", "TransparentFolders"),
                            .toggle("Disable Spotlight", "DisableSpotlight"),
                            .toggle("Disable Today View", "DisableTodayView"),
                            .toggle("Disable App Library", "DisableAppLibrary")
                        ]),
                Section(title: "Lock Screen",
                        footer: "Double-tap works when dimmed (iPhone 8 LCD has no deep-sleep tap-to-wake).",
                        rows: [
                            .toggle("Hide Unlock Prompt", "HideUnlockPrompt"),
                            .toggle("Double Tap to Wake", "DoubleTapToWake")
                        ]),
                Section(title: "Battery",
                        rows: [.toggle("RGB Battery", "BatteryRGB")]),
                Section(title: "Alarm",
                        footer: "Sets volume to max and boosts alarm audio 2× with a soft limiter. DRM tracks get volume only.",
                        rows: [.toggle("200% Alarm", "AlarmBoostEnabled")]),
                Section(title: "Notifications",
                        footer: "Per-app DND and Quiet Hours are in Apps.",
                        rows: [
                            .toggle("Disable Stack Dimming", "NoStackDimming"),
                            .toggle("Hide Background Blur", "NotifHideBlur"),
                            .toggle("Hide Text When Locked", "NotifHideTextLocked"),
                            .toggle("Auto-Clear on Open", "NotifAutoClearRead"),
                            .notifAutoHide
                        ]),
                Section(title: "Banner Icon",
                        footer: "Circular overrides Corner Radius. 0 pt gives square corners.",
                        rows: [
                            .toggle("Hide Icon", "NotifHideIcon"),
                            .toggle("Circular Icon", "NotifCircleIcon"),
                            .notifIconRadius
                        ]),
                Section(title: "Quick Actions",
                        footer: "Long-press an app icon and pick \"iOs20sS · Storage\".",
                        rows: [.toggle("Storage Menu", "AppActionsEnabled")])
            ]
        case .ui:
            return [
                Section(title: "Status Bar",
                        rows: [.indicatorList]),
                Section(title: "Duo 3-in-1",
                        footer: "Battery ring, Wi-Fi/Cellular glyph, VPN dot, and optional % in one indicator.",
                        rows: [.duoSettings]),
                Section(title: "Motion",
                        rows: [
                            .toggle("Smooth Fades", "StatusBarAnimations"),
                            .toggle("Network Activity Pulse", "NetworkPulse"),
                            .toggle("Live Speed", "ShowNetworkSpeed")
                        ]),
                Section(title: "Fonts",
                        footer: "Applies globally. Override per app in Apps.",
                        rows: [.fontSettings])
            ]
        case .duo:
            return [
                Section(rows: [
                    .toggle("Enable Duo 3-in-1", "DuoEnabled"),
                    .toggle("Hide Native Icons", "DuoHideNative"),
                    .toggle("Show Battery %", "DuoShowPercent"),
                    .toggle("Charging Pulse", "DuoChargingPulse")
                ]),
                Section(title: "Appearance",
                        footer: "Auto uses green charging, yellow Low Power, and red at 20% or lower.",
                        rows: [.color, .colorSwatches, .toggle("RGB Mode", "DuoRGB"), .scale, .horizontal, .vertical]),
                Section(rows: [.resetIndicator])
            ]
        case .settings:
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
            return [
                Section(title: "Backup",
                        footer: "Mirrored to Application Support automatically.",
                        rows: [.backupSave, .backupRestore, .backupExport, .backupImport]),
                Section(title: "System",
                        rows: [.respring]),
                Section(title: "Reset",
                        rows: [.resetGlobal, .resetApps, .reset]),
                Section(title: "About",
                        rows: [
                            .info("Version", version),
                            .info("Target", "iOS 16.7.4 · Dopamine"),
                            .info("Modules", "iOs20sS · Fonts · Alarm")
                        ])
            ]
        case .indicators:
            let footer = store.isPerApp
                ? "Applies only to this app."
                : "Icons appear when active in iOS."
            return [Section(footer: footer,
                            rows: Indicator.all.map(Row.indicator))]
        case .indicator(let item):
            var result: [Section] = []
            if item.key == "VPN" {
                result.append(Section(rows: [.toggle("Style VPN", "VPNEnabled")]))
            }
            if item.key == "Alarm" && !store.isPerApp {
                result.append(Section(title: "Sound",
                                      rows: [.toggle("200% Alarm", "AlarmBoostEnabled")]))
            }
            var options: [Row] = isCarrier ? [.carrierName] : [.color, .colorSwatches, .scale, .horizontal, .vertical]
            options.append(.toggle("RGB Mode", item.key + "RGB"))
            result.append(Section(title: "Appearance", rows: options))
            result.append(Section(title: "Custom Icon", rows: [.pickImage, .removeImage]))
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
                self.showError("Failed to save tweak settings.")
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
        case .indicatorList:
            cell.textLabel?.text = "Indicators"
            cell.imageView?.image = UIImage(systemName: "slider.horizontal.3")
            let count = customizedIndicatorCount()
            cell.detailTextLabel?.text = count > 0 ? "\(count) styled" : nil
        case .duoSettings:
            cell.textLabel?.text = "Duo 3-in-1 Icon"
            cell.imageView?.image = UIImage(systemName: "circle.dotted.and.circle")
            cell.detailTextLabel?.text = store.bool("DuoEnabled") ? "On" : "Off"
        case .fontSettings:
            cell.textLabel?.text = "Font"
            cell.imageView?.image = UIImage(systemName: "textformat")
            cell.detailTextLabel?.text = FontStore().selectedTitle
        case .indicator(let item):
            cell.textLabel?.text = item.title
            cell.imageView?.image = UIImage(systemName: item.symbol)
        case .notifIconRadius:
            cell.textLabel?.text = "Corner Radius"
            let radius = store.number("NotifIconRadius", default: -1)
            cell.detailTextLabel?.text = radius >= 0 ? String(format: "%g pt", radius) : "Default"
        case .notifAutoHide:
            cell.textLabel?.text = "Auto-Hide Banners"
            let sec = store.number("NotifAutoHideSeconds", default: 0)
            cell.detailTextLabel?.text = sec > 0 ? String(format: "%g s", sec) : "Off"
        case .color:
            cell.textLabel?.text = "Color"
            let hex = store.string(key("Color"))
            cell.detailTextLabel?.text = colorFromHex(hex) != nil ? hex : "Auto"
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
                button.accessibilityLabel = swatch.label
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
            switch sections[path.section].rows[path.row] {
            case .scale: (field, label, range, fallback, suffix) = ("Scale", "Scale", 50...180, 100, "%")
            case .horizontal: (field, label, range, fallback, suffix) = ("X", "Offset X", -35...35, 0, " pt")
            default: (field, label, range, fallback, suffix) = ("Y", "Offset Y", -12...12, 0, " pt")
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
                self.save(Double(slider.value.rounded()), for: settingKey)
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
            cell.textLabel?.text = "Carrier Name"
            cell.detailTextLabel?.text = customCarrierName.isEmpty ? "Default" : customCarrierName
        case .pickImage:
            cell.textLabel?.text = isCarrier ? "Pick Logo…" : "Pick Image…"
            cell.textLabel?.textColor = view.tintColor
            cell.accessoryType = .none
        case .removeImage:
            cell.textLabel?.text = isCarrier ? "Remove Logo" : "Reset Icon"
            cell.textLabel?.textColor = picture == nil ? .tertiaryLabel : view.tintColor
            cell.selectionStyle = picture == nil ? .none : .default
            cell.accessoryType = .none
        case .backupSave:
            cell.textLabel?.text = "Save Backup"
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "arrow.down.doc")
            cell.accessoryType = .none
        case .backupRestore:
            cell.textLabel?.text = "Restore Backup"
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "arrow.counterclockwise")
            cell.detailTextLabel?.text = backupTimestampText()
            cell.accessoryType = .none
        case .backupExport:
            cell.textLabel?.text = "Export to Files"
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "square.and.arrow.up")
            cell.accessoryType = .none
        case .backupImport:
            cell.textLabel?.text = "Import from Files"
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "square.and.arrow.down")
            cell.accessoryType = .none
        case .respring:
            cell.textLabel?.text = "Respring"
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "arrow.clockwise")
            cell.accessoryType = .none
        case .resetIndicator:
            cell.textLabel?.text = "Reset"
            cell.textLabel?.textColor = .systemRed
            cell.accessoryType = .none
        case .resetGlobal:
            cell.textLabel?.text = "Reset Global Settings"
            cell.textLabel?.textColor = .systemOrange
            cell.accessoryType = .none
        case .resetApps:
            cell.textLabel?.text = "Reset All Apps"
            cell.textLabel?.textColor = .systemOrange
            cell.accessoryType = .none
        case .reset:
            cell.textLabel?.text = "Reset Everything"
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
        case .toggle, .info, .colorSwatches:
            return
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
        case .color:
            editColor(key("Color"))
        case .scale:
            editNumber(key("Scale"), title: "Scale, %", range: 50...180, default: 100)
        case .horizontal:
            editNumber(key("X"), title: "Offset X, pt", range: -35...35)
        case .vertical:
            editNumber(key("Y"), title: "Offset Y, pt", range: -12...12)
        case .carrierName:
            editCarrierName()
        case .pickImage:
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

    private func backupTimestampText() -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: SettingsStore.backupFile.path),
              let date = attrs[.modificationDate] as? Date else { return "None" }
        let formatter = DateFormatter()
        formatter.doesRelativeDateFormatting = true
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    @objc private func confirmRespring() {
        let alert = UIAlertController(title: "Respring?",
            message: "Restarts SpringBoard to apply Home Screen changes.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Respring", style: .destructive) { _ in
            let name = CFNotificationName(rawValue: "com.meow.ios20ss.respring" as CFString)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
        })
        present(alert, animated: true)
    }

    private func makeStatusHeader() -> UIView {
        let enabled = store.bool("Enabled")
        let styledCount = customizedIndicatorCount()
        let fontName = FontStore().selectedTitle

        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 14
        card.clipsToBounds = true

        let logo = UIImageView()
        if let path = Bundle.main.path(forResource: "AppLogo", ofType: "png") {
            logo.image = UIImage(contentsOfFile: path)
        }
        logo.contentMode = .scaleAspectFit

        let titleLabel = UILabel()
        titleLabel.text = "iOs20sS"
        titleLabel.font = .systemFont(ofSize: 18, weight: .bold)

        let dot = UIView()
        dot.backgroundColor = enabled ? .systemGreen : .systemGray3
        dot.layer.cornerRadius = 4

        let statusLabel = UILabel()
        var parts = [enabled ? "Active" : "Off"]
        if styledCount > 0 {
            parts.append("\(styledCount) styled")
        } else if fontName != "System" {
            parts.append(fontName)
        }
        statusLabel.text = parts.joined(separator: " · ")
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.textColor = .secondaryLabel

        let statusRow = UIStackView(arrangedSubviews: [dot, statusLabel])
        statusRow.axis = .horizontal
        statusRow.alignment = .center
        statusRow.spacing = 6

        let textStack = UIStackView(arrangedSubviews: [titleLabel, statusRow])
        textStack.axis = .vertical
        textStack.spacing = 2

        let respringBtn = UIButton(type: .system)
        var config = UIButton.Configuration.tinted()
        config.title = "Respring"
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
            caption.text = "Preview"
            caption.font = .preferredFont(forTextStyle: .caption1)
            caption.textColor = .secondaryLabel

            let scale = min(1.8, max(0.5, store.number("DuoScale", default: 100) / 100))
            let showPct = store.bool("DuoShowPercent")
            let tint = store.bool("DuoRGB") ? UIColor.systemTeal : (colorFromHex(store.string("DuoColor")) ?? UIColor.systemGreen)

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
            if showPct {
                let pct = UILabel()
                pct.text = "86"
                pct.textColor = tint
                pct.font = .monospacedDigitSystemFont(ofSize: 15 * scale, weight: .semibold)
                stack.addArrangedSubview(pct)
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
            return
        }
        guard let item = indicator else { return }
        let caption = UILabel()
        caption.text = "Preview"
        caption.font = .preferredFont(forTextStyle: .caption1)
        caption.textColor = .secondaryLabel

        let sample: UIView
        let artwork = picture
        if isCarrier && artwork == nil {
            let label = UILabel()
            label.text = customCarrierName.isEmpty ? "Carrier" : customCarrierName
            label.font = .preferredFont(forTextStyle: .headline)
            label.lineBreakMode = .byTruncatingTail
            if store.bool(key("RGB")) { label.textColor = .systemTeal }
            sample = label
        } else {
            let image = artwork ?? UIImage(systemName: item.symbol)
            let tint = store.bool(key("RGB"))
                ? UIColor.systemTeal : colorFromHex(store.string(key("Color")))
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
    }

    private func save(_ value: Any?, for key: String) {
        do {
            try store.set(value, for: key)
            tableView.reloadData()
            updatePreview()
        } catch { showError("Failed to save tweak settings.") }
    }

    private func showError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            let alert = UIAlertController(title: "iOs20sS", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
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
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak alert] _ in
            apply(alert?.textFields?.first?.text ?? "")
        })
        present(alert, animated: true)
    }

    private func editCarrierName() {
        editText("Carrier Name", message: "Up to 24 characters. Leave empty to restore the iOS name.",
                 current: customCarrierName, placeholder: "iOS Default") { [weak self] text in
            let name = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
            self?.save(name, for: "CarrierText")
        }
    }

    private func editNumber(_ key: String, title: String, range: ClosedRange<Double>, default fallback: Double = 0) {
        let message = String(format: "From %g to %g", range.lowerBound, range.upperBound)
        let current = String(format: "%g", store.number(key, default: fallback))
        editText(title, message: message, current: current,
                 keyboard: range.lowerBound < 0 ? .numbersAndPunctuation : .decimalPad) { [weak self] text in
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            guard let value = Double(normalized), value.isFinite, range.contains(value) else {
                self?.showError("Enter a number in the specified range.")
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
                || store.picture(k) != nil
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
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak alert] _ in
            let raw = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            if raw.isEmpty {
                self?.save(offValue, for: key)
                return
            }
            let invalidMessage = minPositive.map { "Enter 0 (off) or a number from \(Int($0)) to \(Int(range.upperBound))." }
                ?? "Enter a number from \(Int(range.lowerBound)) to \(Int(range.upperBound))."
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
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    private func editNotifAutoHide() {
        editOptionalNumber(key: "NotifAutoHideSeconds", title: "Auto-Hide Banners",
                           message: "Seconds before dismissing (1 to 30), or 0 to turn off.",
                           range: 0...30, minPositive: 1, offTitle: "Off", offValue: 0)
    }

    private func editNotifIconRadius() {
        editOptionalNumber(key: "NotifIconRadius", title: "Corner Radius",
                           message: "0 to 24 pt, or reset to iOS default.",
                           range: 0...24, offTitle: "Default", offValue: -1)
    }

    private func editColor(_ key: String) {
        let alert = UIAlertController(title: "Color", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Color Picker", style: .default) { [weak self] _ in
            guard let self else { return }
            let picker = UIColorPickerViewController()
            self.pickerKey = key
            picker.delegate = self
            picker.supportsAlpha = false
            picker.selectedColor = colorFromHex(self.store.string(key)) ?? self.view.tintColor
            self.present(picker, animated: true)
        })
        alert.addAction(UIAlertAction(title: "Enter HEX", style: .default) { [weak self] _ in
            guard let self else { return }
            self.editText("HEX", current: self.store.string(key), placeholder: "#007AFF") { [weak self] text in
                guard let color = colorFromHex(text), let hex = hexFromColor(color) else {
                    self?.showError("Enter six hexadecimal digits.")
                    return
                }
                self?.save(hex, for: key)
            }
        })
        alert.addAction(UIAlertAction(title: "Auto", style: .default) { [weak self] _ in self?.save("", for: key) })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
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
            showError("Choose a PNG or JPEG image up to 12 MB and 4096 × 4096 pixels.")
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
            showMessage("Backup saved (settings, carrier, icons, per-app rules, and fonts).")
        } catch { showError("Failed to save backup.") }
    }

    private func restoreLocalBackup() {
        guard let prefs = SettingsStore.readBackup() else {
            showError("No local backup found yet.")
            return
        }
        do {
            try store.restore(from: prefs)
            if let fontData = try? Data(contentsOf: FontStore.backupFile),
               let fontDict = (try? PropertyListSerialization.propertyList(from: fontData, options: [], format: nil)) as? [String: Any] {
                try FontStore().restore(from: fontDict)
            }
            tableView.reloadData()
            showMessage("Settings restored from local backup.")
        } catch { showError("Failed to restore backup.") }
    }

    private func exportBackupToFiles() {
        let bundle: [String: Any] = [
            "settings": store.rawValues(),
            "fonts": FontStore().rawValues()
        ]
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: bundle, format: .binary, options: 0)
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("iOs20sS-Backup.plist")
            try data.write(to: temp, options: .atomic)
            let picker = UIDocumentPickerViewController(forExporting: [temp], asCopy: true)
            present(picker, animated: true)
        } catch { showError("Failed to export backup.") }
    }

    private func importBackup(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
            showError("Invalid iOs20sS backup file.")
            return
        }
        do {
            if let settings = dict["settings"] as? [String: Any] {
                try store.restore(from: settings)
                if let fonts = dict["fonts"] as? [String: Any] {
                    try FontStore().restore(from: fonts)
                }
            } else {
                try store.restore(from: dict)
            }
            tableView.reloadData()
            showMessage("Backup imported successfully.")
        } catch { showError("Failed to import backup.") }
    }

    private func showMessage(_ message: String) {
        let alert = UIAlertController(title: "iOs20sS", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        present(alert, animated: true)
    }

    private func confirmResetIndicator() {
        if isDuoPage {
            let alert = UIAlertController(title: "Reset Duo 3-in-1?",
                message: "All Duo 3-in-1 icon options (color, RGB, scale, offsets, toggles) will be reset.",
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
                guard let self else { return }
                let keys = ["DuoEnabled", "DuoHideNative", "DuoShowPercent", "DuoChargingPulse", "DuoColor", "DuoRGB", "DuoScale", "DuoX", "DuoY"]
                do {
                    try self.store.removeKeys(keys)
                    self.tableView.reloadData()
                    self.updatePreview()
                } catch { self.showError("Failed to reset Duo 3-in-1 settings.") }
            })
            present(alert, animated: true)
            return
        }
        guard let item = indicator else { return }
        let alert = UIAlertController(title: "Reset \"\(item.title)\"?",
            message: "Color, RGB, scale, offsets, and custom image will be reset for this indicator.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            guard let self else { return }
            var keys = ["Color", "Scale", "X", "Y", "RGB", "ImageData"].map { item.key + $0 }
            if item.key == "Carrier" { keys.append("CarrierText") }
            if item.key == "VPN" { keys.append("VPNEnabled") }
            do {
                try self.store.removeKeys(keys)
                self.tableView.reloadData()
                self.updatePreview()
            } catch { self.showError("Failed to reset indicator settings.") }
        })
        present(alert, animated: true)
    }

    private func confirmResetGlobal() {
        let alert = UIAlertController(title: "Reset Global Settings?",
            message: "Global status bar, alarm, and font settings will be reset. Per-app overrides will be kept.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                let fontStore = FontStore()
                let savedAppPresets = fontStore.appPresets
                try fontStore.reset()
                for (bid, raw) in savedAppPresets {
                    if let preset = FontPreset(rawValue: raw) { try fontStore.setPreset(preset, for: bid) }
                }
                try self.store.resetGlobalOnly()
                self.tableView.reloadData()
            } catch { self.showError("Failed to reset global settings.") }
        })
        present(alert, animated: true)
    }

    private func confirmResetApps() {
        let alert = UIAlertController(title: "Reset All App Settings?",
            message: "Per-app status bar and font overrides will be deleted. Global settings will be kept.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try self.store.removeAllAppOverrides()
                try self.store.removeAllAppNames()
                try FontStore().removeAllAppPresets()
                self.tableView.reloadData()
            } catch { self.showError("Failed to reset app settings.") }
        })
        present(alert, animated: true)
    }

    private func confirmReset() {
        let alert = UIAlertController(title: "Reset All Settings?",
            message: "The tweak will turn off. All global and per-app settings, images, and fonts will be deleted.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try FontStore().reset()
                try self.store.reset()
                self.tableView.reloadData()
            } catch { self.showError("Failed to reset settings.") }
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

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let store = SettingsStore()
        let tabs = UITabBarController()
        tabs.viewControllers = [
            makeTab(SettingsController.tweak(store: store), title: "Tweaks", symbol: "slider.horizontal.3"),
            makeTab(SettingsController.ui(store: store), title: "Style", symbol: "paintbrush"),
            makeTab(PerAppListController(globalStore: store), title: "Apps", symbol: "apps.iphone"),
            makeTab(MoreInfoController(), title: "Info", symbol: "info.circle"),
            makeTab(SettingsController.settings(store: store), title: "Settings", symbol: "gearshape")
        ]

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = tabs
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}
