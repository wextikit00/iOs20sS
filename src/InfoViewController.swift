import UIKit

private struct InfoRow {
    let title: String
    let value: String
    var copyable: Bool = true
    var isBundlePath: Bool = false
}

private struct InfoSection {
    let title: String?
    let footer: String?
    let rows: [InfoRow]
}

final class MoreInfoController: UITableViewController {
    private let targetBundleID: String?
    private let targetDisplayName: String?
    private var sections: [InfoSection] = []
    private var copiedPath: IndexPath?

    init(bundleID: String? = nil, displayName: String? = nil) {
        self.targetBundleID = bundleID
        self.targetDisplayName = displayName
        super.init(style: .insetGrouped)
        title = bundleID == nil ? L10n.tr("tab.info") : (displayName ?? L10n.tr("info.app_fallback"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        navigationItem.backButtonDisplayMode = .minimal
        buildSections()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard targetBundleID == nil else { return }
        buildSections()
        tableView.reloadData()
    }

    private func hardwareModel() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }

    private func uptimeString(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let mins = (total % 3600) / 60
        if days > 0 { return L10n.fmt("info.uptime_dhm", days, hours, mins) }
        if hours > 0 { return L10n.fmt("info.uptime_hm", hours, mins) }
        return L10n.fmt("info.uptime_m", mins)
    }

    private func thermalLabel(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return L10n.tr("info.thermal.nominal")
        case .fair: return L10n.tr("info.thermal.fair")
        case .serious: return L10n.tr("info.thermal.serious")
        case .critical: return L10n.tr("info.thermal.critical")
        @unknown default: return L10n.tr("common.unknown")
        }
    }

    private func loadInfo() -> (dict: [String: Any], bundlePath: String?) {
        guard let bid = targetBundleID else {
            return (Bundle.main.infoDictionary ?? [:], Bundle.main.bundlePath)
        }
        guard let proxyClass = NSClassFromString("LSApplicationProxy") as? NSObject.Type else { return ([:], nil) }
        let sel = NSSelectorFromString("applicationProxyForIdentifier:")
        guard proxyClass.responds(to: sel),
              let proxy = proxyClass.perform(sel, with: bid)?.takeUnretainedValue() as? NSObject else { return ([:], nil) }
        let urlSel = NSSelectorFromString("bundleURL")
        guard proxy.responds(to: urlSel),
              let url = proxy.perform(urlSel)?.takeUnretainedValue() as? URL else { return ([:], nil) }
        let plistURL = url.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
            return ([:], url.path)
        }
        return (dict, url.path)
    }

    private func urlSchemes(in info: [String: Any]) -> [String] {
        guard let types = info["CFBundleURLTypes"] as? [[String: Any]] else { return [] }
        return Array(Set(types.compactMap { $0["CFBundleURLSchemes"] as? [String] }.flatMap { $0 })).sorted()
    }

    private func querySchemes(in info: [String: Any]) -> [String] {
        guard let list = info["LSApplicationQueriesSchemes"] as? [String] else { return [] }
        return Array(Set(list)).sorted()
    }

    private func nonEmpty(_ value: Any?) -> String? {
        guard let str = value as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func buildSections() {
        let (info, bundlePath) = loadInfo()
        var appRows: [InfoRow] = []
        if let bundleID = nonEmpty(info["CFBundleIdentifier"]) ?? targetBundleID {
            appRows.append(InfoRow(title: L10n.tr("info.bundle_id"), value: bundleID))
        }
        let pairs: [(String, String)] = [
            ("info.version", "CFBundleShortVersionString"),
            ("info.build", "CFBundleVersion"),
            ("info.min_ios", "MinimumOSVersion"),
            ("info.platform_name", "DTPlatformName"),
            ("info.sdk_name", "DTSDKName"),
            ("info.sdk_build", "DTSDKBuild"),
            ("info.platform_build", "DTPlatformBuild"),
            ("info.executable", "CFBundleExecutable")
        ]
        for (labelKey, plistKey) in pairs {
            if let value = nonEmpty(info[plistKey]) {
                appRows.append(InfoRow(title: L10n.tr(labelKey), value: value))
            }
        }
        appRows.append(InfoRow(title: L10n.tr("info.arch"), value: "arm64"))
        if let path = bundlePath, !path.isEmpty {
            appRows.append(InfoRow(title: L10n.tr("info.bundle_path"), value: path, isBundlePath: true))
        }

        var result: [InfoSection] = [
            InfoSection(
                title: L10n.tr("info.sec.app"),
                footer: L10n.tr("info.footer.copy"),
                rows: appRows
            )
        ]

        let schemes = urlSchemes(in: info)
        result.append(InfoSection(
            title: L10n.fmt("info.url_schemes", schemes.count),
            footer: nil,
            rows: schemes.isEmpty
                ? [InfoRow(title: L10n.tr("common.none"), value: "", copyable: false)]
                : schemes.map { InfoRow(title: $0, value: "\($0)://") }
        ))

        let queries = querySchemes(in: info)
        result.append(InfoSection(
            title: L10n.fmt("info.query_schemes", queries.count),
            footer: nil,
            rows: queries.isEmpty
                ? [InfoRow(title: L10n.tr("common.none"), value: "", copyable: false)]
                : queries.map { InfoRow(title: $0, value: "\($0)://") }
        ))

        if targetBundleID == nil {
            UIDevice.current.isBatteryMonitoringEnabled = true
            let batteryPct = UIDevice.current.batteryLevel >= 0
                ? "\(Int((UIDevice.current.batteryLevel * 100).rounded()))%" : L10n.tr("common.unknown")
            let batteryState: String
            switch UIDevice.current.batteryState {
            case .charging: batteryState = L10n.tr("info.battery.charging")
            case .full: batteryState = L10n.tr("info.battery.full")
            case .unplugged: batteryState = L10n.tr("info.battery.unplugged")
            default: batteryState = L10n.tr("common.unknown")
            }

            let store = SettingsStore()
            let fontStore = FontStore()
            let overrideCount = Set(store.overriddenAppIDs).union(fontStore.appPresets.keys).count
            let renamedCount = store.renamedAppIDs.count
            let jbPresent = FileManager.default.fileExists(atPath: "/var/jb")

            result.append(InfoSection(
                title: L10n.tr("info.sec.device"),
                footer: nil,
                rows: [
                    InfoRow(title: L10n.tr("info.device"), value: hardwareModel()),
                    InfoRow(title: L10n.tr("info.ios_version"), value: UIDevice.current.systemVersion),
                    InfoRow(title: L10n.tr("info.uptime"), value: uptimeString(ProcessInfo.processInfo.systemUptime)),
                    InfoRow(title: L10n.tr("info.thermal"), value: thermalLabel(ProcessInfo.processInfo.thermalState)),
                    InfoRow(title: L10n.tr("info.low_power"), value: ProcessInfo.processInfo.isLowPowerModeEnabled ? L10n.tr("common.on") : L10n.tr("common.off")),
                    InfoRow(title: L10n.tr("info.battery"), value: "\(batteryPct) · \(batteryState)"),
                    InfoRow(title: L10n.tr("info.jb_root"), value: jbPresent ? L10n.tr("info.jb_active") : L10n.tr("info.jb_missing")),
                    InfoRow(title: L10n.tr("info.master"), value: store.bool("Enabled") ? L10n.tr("common.enabled") : L10n.tr("common.disabled")),
                    InfoRow(title: L10n.tr("info.overrides"), value: "\(overrideCount)"),
                    InfoRow(title: L10n.tr("info.renamed_icons"), value: "\(renamedCount)"),
                    InfoRow(title: L10n.tr("info.active_font"), value: fontStore.selectedTitle),
                    InfoRow(title: L10n.tr("info.modules"), value: L10n.tr("settings.about.modules_value"))
                ]
            ))
        }

        sections = result
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].rows.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].title }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { sections[section].footer }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let row = sections[path.section].rows[path.row]
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.text = row.title
        cell.textLabel?.numberOfLines = 1
        cell.detailTextLabel?.numberOfLines = 1
        cell.detailTextLabel?.lineBreakMode = .byTruncatingMiddle
        if copiedPath == path {
            cell.detailTextLabel?.text = L10n.tr("common.copied")
            cell.detailTextLabel?.textColor = .systemGreen
        } else {
            var value = row.value
            if row.isBundlePath, let range = value.range(of: "/procursus/") {
                value = "/var/jb/" + value[range.upperBound...]
            }
            cell.detailTextLabel?.text = value
            cell.detailTextLabel?.textColor = .secondaryLabel
        }
        cell.selectionStyle = row.copyable ? .default : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        let row = sections[path.section].rows[path.row]
        guard row.copyable else { return }
        UIPasteboard.general.string = row.value
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        copiedPath = path
        tableView.reloadRows(at: [path], with: .none)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
            guard let self, self.copiedPath == path else { return }
            self.copiedPath = nil
            if self.isViewLoaded && self.view.window != nil,
               path.section < self.sections.count,
               path.row < self.sections[path.section].rows.count {
                self.tableView.reloadRows(at: [path], with: .none)
            }
        }
    }
}
