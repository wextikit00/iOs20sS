import UIKit

private struct InfoRow {
    let title: String
    let value: String
    var copyable: Bool = true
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
        title = bundleID == nil ? "Info" : (displayName ?? "App Info")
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
        if days > 0 { return "\(days)d \(hours)h \(mins)m" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }

    private func thermalLabel(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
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

    private func buildSections() {
        let (info, bundlePath) = loadInfo()
        let bundleID = (info["CFBundleIdentifier"] as? String) ?? targetBundleID ?? "Unknown"
        let version = (info["CFBundleShortVersionString"] as? String) ?? "—"
        let build = (info["CFBundleVersion"] as? String) ?? "—"
        let minOS = (info["MinimumOSVersion"] as? String) ?? "—"
        let sdkName = (info["DTSDKName"] as? String) ?? "—"
        let sdkBuild = (info["DTSDKBuild"] as? String) ?? "—"
        let platformBuild = (info["DTPlatformBuild"] as? String) ?? "—"
        let executable = (info["CFBundleExecutable"] as? String) ?? "—"

        var result: [InfoSection] = [
            InfoSection(
                title: "App",
                footer: "Tap any row to copy its value.",
                rows: [
                    InfoRow(title: "Bundle ID", value: bundleID),
                    InfoRow(title: "Version", value: version),
                    InfoRow(title: "Build", value: build),
                    InfoRow(title: "Minimum iOS", value: minOS),
                    InfoRow(title: "SDK Name", value: sdkName),
                    InfoRow(title: "SDK Build", value: sdkBuild),
                    InfoRow(title: "Platform Build", value: platformBuild),
                    InfoRow(title: "Executable", value: executable),
                    InfoRow(title: "Architecture", value: "arm64")
                ] + (bundlePath.map { [InfoRow(title: "Bundle Path", value: $0)] } ?? [])
            )
        ]

        let schemes = urlSchemes(in: info)
        result.append(InfoSection(
            title: "URL Schemes (\(schemes.count))",
            footer: nil,
            rows: schemes.isEmpty
                ? [InfoRow(title: "None", value: "—", copyable: false)]
                : schemes.map { InfoRow(title: $0, value: "\($0)://") }
        ))

        let queries = querySchemes(in: info)
        result.append(InfoSection(
            title: "Query Schemes (\(queries.count))",
            footer: nil,
            rows: queries.isEmpty
                ? [InfoRow(title: "None", value: "—", copyable: false)]
                : queries.map { InfoRow(title: $0, value: "\($0)://") }
        ))

        if targetBundleID == nil {
            UIDevice.current.isBatteryMonitoringEnabled = true
            let batteryPct = UIDevice.current.batteryLevel >= 0
                ? "\(Int((UIDevice.current.batteryLevel * 100).rounded()))%" : "Unknown"
            let batteryState: String
            switch UIDevice.current.batteryState {
            case .charging: batteryState = "Charging"
            case .full: batteryState = "Full"
            case .unplugged: batteryState = "Unplugged"
            default: batteryState = "Unknown"
            }

            let store = SettingsStore()
            let fontStore = FontStore()
            let overrideCount = Set(store.overriddenAppIDs).union(fontStore.appPresets.keys).count
            let renamedCount = store.renamedAppIDs.count
            let jbPresent = FileManager.default.fileExists(atPath: "/var/jb")

            result.append(InfoSection(
                title: "Device",
                footer: nil,
                rows: [
                    InfoRow(title: "Device", value: hardwareModel()),
                    InfoRow(title: "iOS Version", value: UIDevice.current.systemVersion),
                    InfoRow(title: "Uptime", value: uptimeString(ProcessInfo.processInfo.systemUptime)),
                    InfoRow(title: "Thermal State", value: thermalLabel(ProcessInfo.processInfo.thermalState)),
                    InfoRow(title: "Low Power Mode", value: ProcessInfo.processInfo.isLowPowerModeEnabled ? "On" : "Off"),
                    InfoRow(title: "Battery", value: "\(batteryPct) · \(batteryState)"),
                    InfoRow(title: "Jailbreak Root", value: jbPresent ? "/var/jb (Active)" : "Not found"),
                    InfoRow(title: "iOs20sS Master", value: store.bool("Enabled") ? "Enabled" : "Disabled"),
                    InfoRow(title: "Per-App Overrides", value: "\(overrideCount)"),
                    InfoRow(title: "Renamed Icons", value: "\(renamedCount)"),
                    InfoRow(title: "Active Font", value: fontStore.selectedTitle),
                    InfoRow(title: "Modules", value: "iOs20sS · Fonts · Alarm")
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
            cell.detailTextLabel?.text = "Copied"
            cell.detailTextLabel?.textColor = .systemGreen
        } else {
            var value = row.value
            if row.title == "Bundle Path", let range = value.range(of: "/procursus/") {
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
