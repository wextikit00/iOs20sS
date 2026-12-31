import UIKit

struct AppEntry {
    let bundleID: String
    let name: String
}

private func installedApps() -> [AppEntry] {
    var byID: [String: AppEntry] = [
        "com.apple.springboard": AppEntry(bundleID: "com.apple.springboard", name: "Home Screen (SpringBoard)")
    ]
    let defaultSel = NSSelectorFromString("defaultWorkspace")
    let allSel = NSSelectorFromString("allInstalledApplications")
    if let wsClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
       wsClass.responds(to: defaultSel),
       let ws = wsClass.perform(defaultSel)?.takeUnretainedValue() as? NSObject,
       ws.responds(to: allSel),
       let proxies = ws.perform(allSel)?.takeUnretainedValue() as? [NSObject] {
        let idSel = NSSelectorFromString("applicationIdentifier")
        let nameSel = NSSelectorFromString("localizedName")
        for proxy in proxies {
            guard proxy.responds(to: idSel),
                  let bundleID = proxy.perform(idSel)?.takeUnretainedValue() as? String,
                  !bundleID.isEmpty,
                  byID[bundleID] == nil else { continue }
            let rawName = proxy.responds(to: nameSel)
                ? proxy.perform(nameSel)?.takeUnretainedValue() as? String : nil
            let title = rawName.flatMap { $0.isEmpty ? nil : $0 } ?? bundleID
            byID[bundleID] = AppEntry(bundleID: bundleID, name: title)
        }
    }
    return byID.values.sorted { a, b in
        if a.bundleID == "com.apple.springboard" { return true }
        if b.bundleID == "com.apple.springboard" { return false }
        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }
}

private let appIconCache = NSCache<NSString, UIImage>()

private func appIcon(for bundleID: String) -> UIImage? {
    if bundleID == "com.apple.springboard" {
        return UIImage(systemName: "square.grid.2x2")
    }
    if let cached = appIconCache.object(forKey: bundleID as NSString) { return cached }
    let sel = NSSelectorFromString("_applicationIconImageForBundleIdentifier:format:scale:")
    guard UIImage.responds(to: sel), let imp = UIImage.method(for: sel) else { return nil }
    typealias IconFn = @convention(c) (AnyClass, Selector, NSString, Int32, CGFloat) -> UIImage?
    let fn = unsafeBitCast(imp, to: IconFn.self)
    guard let image = fn(UIImage.self, sel, bundleID as NSString, 0, UIScreen.main.scale) else { return nil }
    appIconCache.setObject(image, forKey: bundleID as NSString)
    return image
}

private func applyRowIcon(_ cell: UITableViewCell, bundleID: String) {
    guard let iv = cell.imageView else { return }
    iv.image = appIcon(for: bundleID) ?? UIImage(systemName: "app")
    iv.contentMode = .scaleAspectFit
    iv.layer.cornerRadius = bundleID == "com.apple.springboard" ? 0 : 6.5
    iv.layer.cornerCurve = .continuous
    iv.clipsToBounds = true
}

final class PerAppListController: UITableViewController, UISearchResultsUpdating {
    private let globalStore: SettingsStore
    private let fontStore = FontStore()
    private var installed: [AppEntry] = []
    private var namesByID: [String: String] = [:]
    private var searchQuery = ""
    private let searchController = UISearchController(searchResultsController: nil)

    init(globalStore: SettingsStore) {
        self.globalStore = globalStore
        super.init(style: .insetGrouped)
        title = "Apps"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        navigationItem.backButtonDisplayMode = .minimal
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "Search apps or Bundle ID"
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        installed = installedApps()
        for entry in installed { namesByID[entry.bundleID] = entry.name }
    }

    func updateSearchResults(for searchController: UISearchController) {
        searchQuery = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        tableView.reloadData()
    }

    private func matchesSearch(bundleID: String, name: String) -> Bool {
        guard !searchQuery.isEmpty else { return true }
        return name.localizedCaseInsensitiveContains(searchQuery) || bundleID.localizedCaseInsensitiveContains(searchQuery)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        globalStore.reload()
        fontStore.reload()
        tableView.reloadData()
    }

    private var allConfiguredIDs: Set<String> {
        var ids = Set(globalStore.overriddenAppIDs)
        ids.formUnion(globalStore.renamedAppIDs)
        ids.formUnion(fontStore.appPresets.keys)
        return ids
    }

    private var configuredIDs: [String] {
        allConfiguredIDs.filter { matchesSearch(bundleID: $0, name: namesByID[$0] ?? $0) }
            .sorted { a, b in
                (namesByID[a] ?? a).localizedCaseInsensitiveCompare(namesByID[b] ?? b) == .orderedAscending
            }
    }

    private var availableApps: [AppEntry] {
        let configured = allConfiguredIDs
        return installed.filter { !configured.contains($0.bundleID) && matchesSearch(bundleID: $0.bundleID, name: $0.name) }
    }

    private func summary(for bundleID: String) -> String {
        var parts: [String] = []
        if globalStore.hasAppOverride(bundleID) { parts.append("Status Bar") }
        if let customName = globalStore.appName(for: bundleID) { parts.append("Name: \(customName)") }
        if let preset = fontStore.preset(for: bundleID) {
            parts.append("Font: \(preset.title)")
        }
        return parts.joined(separator: " · ")
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        configuredIDs.isEmpty ? 2 : 3
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        let configured = configuredIDs
        if !configured.isEmpty {
            if section == 0 { return configured.count }
            if section == 1 { return 1 + availableApps.count }
            return 1
        }
        return section == 0 ? 1 + availableApps.count : 0
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if !configuredIDs.isEmpty {
            return ["Configured", "Add App", nil][section]
        }
        return section == 0 ? "Add App" : nil
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        let addSection = configuredIDs.isEmpty ? 0 : 1
        if section == addSection {
            return "Unset options inherit from Global settings."
        }
        return nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let configured = configuredIDs
        if !configured.isEmpty && path.section == 2 {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "Reset All Apps"
            cell.textLabel?.textColor = .systemRed
            cell.accessoryType = .none
            return cell
        }
        if !configured.isEmpty && path.section == 0 {
            let bid = configured[path.row]
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            cell.textLabel?.text = namesByID[bid] ?? bid
            cell.detailTextLabel?.text = "\(bid) · \(summary(for: bid))"
            cell.detailTextLabel?.textColor = .secondaryLabel
            cell.detailTextLabel?.numberOfLines = 0
            applyRowIcon(cell, bundleID: bid)
            cell.accessoryType = .disclosureIndicator
            return cell
        }
        if path.row == 0 {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "Add by Bundle ID"
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "plus.circle")
            cell.accessoryType = .none
            return cell
        }
        let app = availableApps[path.row - 1]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = app.name
        cell.detailTextLabel?.text = app.bundleID
        cell.detailTextLabel?.textColor = .secondaryLabel
        applyRowIcon(cell, bundleID: app.bundleID)
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        let configured = configuredIDs
        if !configured.isEmpty && path.section == 2 {
            confirmResetAll()
            return
        }
        if !configured.isEmpty && path.section == 0 {
            let bid = configured[path.row]
            openDetail(bundleID: bid, name: namesByID[bid] ?? bid)
            return
        }
        if path.row == 0 {
            promptBundleID()
            return
        }
        let app = availableApps[path.row - 1]
        openDetail(bundleID: app.bundleID, name: app.name)
    }

    private func openDetail(bundleID: String, name: String) {
        let controller = PerAppDetailController(bundleID: bundleID, displayName: name)
        navigationController?.pushViewController(controller, animated: true)
    }

    private func promptBundleID() {
        let alert = UIAlertController(title: "Bundle ID",
            message: "Example: com.apple.mobilesafari or com.apple.Preferences",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "com.example.app"
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Open", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let raw = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, raw.contains(".") else {
                let err = UIAlertController(title: "iOs20sS", message: "Enter a valid Bundle ID.", preferredStyle: .alert)
                err.addAction(UIAlertAction(title: "OK", style: .cancel))
                self.present(err, animated: true)
                return
            }
            self.openDetail(bundleID: raw, name: self.namesByID[raw] ?? raw)
        })
        present(alert, animated: true)
    }

    private func confirmResetAll() {
        let alert = UIAlertController(title: "Reset All App Settings?",
            message: "Per-app status bar and font overrides will be deleted. Global settings will be kept.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try self.globalStore.removeAllAppOverrides()
                try self.globalStore.removeAllAppNames()
                try self.fontStore.removeAllAppPresets()
                self.tableView.reloadData()
            } catch {
                let err = UIAlertController(title: "iOs20sS", message: "Failed to reset app settings.", preferredStyle: .alert)
                err.addAction(UIAlertAction(title: "OK", style: .cancel))
                self.present(err, animated: true)
            }
        })
        present(alert, animated: true)
    }
}

final class PerAppDetailController: UITableViewController {
    private let bundleID: String
    private let displayName: String
    private let store: SettingsStore
    private let fontStore = FontStore()

    init(bundleID: String, displayName: String) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.store = SettingsStore(appBundleID: bundleID)
        super.init(style: .insetGrouped)
        title = displayName
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
        navigationItem.backButtonDisplayMode = .minimal
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        store.reload()
        fontStore.reload()
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 5 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return 2 }
        if section == 1 { return 2 }
        if section == 2 { return 5 }
        if section == 3 { return 2 }
        return 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        ["Status Bar", "Icon & Font", "Notifications & Quiet Hours", "Actions & Info", nil][section]
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 { return "Bundle ID: \(bundleID)" }
        if section == 1 { return "Close and reopen the app to apply a new font. Respring may be needed for icon rename." }
        if section == 2 { return "Chat Filter matches comma-separated keywords in title, subtitle, message, or thread ID. Leave empty to mute the whole app during quiet hours." }
        return nil
    }

    private var hasAnyOverride: Bool {
        store.hasAppOverride(bundleID) || store.appName(for: bundleID) != nil || fontStore.preset(for: bundleID) != nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.textColor = .secondaryLabel
        switch (path.section, path.row) {
        case (0, 0):
            cell.textLabel?.text = "iOs20sS"
            cell.detailTextLabel?.text = store.isOverridden("Enabled")
                ? (store.bool("Enabled") ? "Enabled" : "Disabled") : "Inherit Global"
            cell.accessoryType = .disclosureIndicator
        case (0, 1):
            cell.textLabel?.text = "Indicators"
            cell.imageView?.image = UIImage(systemName: "slider.horizontal.3")
            let count = store.overriddenKeysCount
            cell.detailTextLabel?.text = count > 0 ? "Custom: \(count)" : "Global"
            cell.accessoryType = .disclosureIndicator
        case (1, 0):
            cell.textLabel?.text = "Rename Icon"
            cell.imageView?.image = UIImage(systemName: "pencil")
            cell.detailTextLabel?.text = store.appName(for: bundleID) ?? "Default"
            cell.accessoryType = .disclosureIndicator
        case (1, 1):
            cell.textLabel?.text = "Font"
            cell.imageView?.image = UIImage(systemName: "textformat")
            cell.detailTextLabel?.text = fontStore.preset(for: bundleID)?.title ?? "Inherit Global"
            cell.accessoryType = .disclosureIndicator
        case (2, 0), (2, 1):
            let key = path.row == 0 ? "DNDEnabled" : "QuietHoursEnabled"
            cell.textLabel?.text = path.row == 0 ? "Do Not Disturb" : "Quiet Hours"
            let sw = UISwitch()
            sw.isOn = store.isOverridden(key) ? store.bool(key) : false
            sw.addAction(UIAction { [weak self, weak sw] _ in
                guard let self, let sw else { return }
                self.run { try self.store.set(sw.isOn, for: key) }
            }, for: .valueChanged)
            cell.accessoryView = sw
            cell.selectionStyle = .none
        case (2, 2):
            cell.textLabel?.text = "Quiet Start"
            let val = store.isOverridden("QuietStart") ? store.string("QuietStart") : "23:00"
            cell.detailTextLabel?.text = val.isEmpty ? "23:00" : val
            cell.accessoryType = .disclosureIndicator
        case (2, 3):
            cell.textLabel?.text = "Quiet End"
            let val = store.isOverridden("QuietEnd") ? store.string("QuietEnd") : "08:00"
            cell.detailTextLabel?.text = val.isEmpty ? "08:00" : val
            cell.accessoryType = .disclosureIndicator
        case (2, 4):
            cell.textLabel?.text = "Chat Filter"
            let val = store.isOverridden("QuietThreadFilter") ? store.string("QuietThreadFilter") : ""
            cell.detailTextLabel?.text = val.isEmpty ? "All Chats" : val
            cell.accessoryType = .disclosureIndicator
        case (3, 0):
            cell.textLabel?.text = "App Info & Schemes"
            cell.imageView?.image = UIImage(systemName: "info.circle")
            cell.accessoryType = .disclosureIndicator
        case (3, 1):
            let allowed = bundleID != "com.apple.springboard" && bundleID != "com.meow.ios20ss.app"
            cell.textLabel?.text = "Cold Start"
            cell.imageView?.image = UIImage(systemName: "arrow.clockwise.circle")
            cell.detailTextLabel?.text = "Kill · Cache · Launch"
            cell.textLabel?.textColor = allowed ? view.tintColor : .tertiaryLabel
            cell.selectionStyle = allowed ? .default : .none
            cell.accessoryType = .none
        default:
            cell.textLabel?.text = "Reset App Settings"
            cell.textLabel?.textColor = hasAnyOverride ? .systemRed : .tertiaryLabel
            cell.selectionStyle = hasAnyOverride ? .default : .none
            cell.accessoryType = .none
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        switch (path.section, path.row) {
        case (0, 0): pickEnabledState()
        case (0, 1): navigationController?.pushViewController(SettingsController.indicators(store: store, title: displayName), animated: true)
        case (1, 0): promptRenameIcon()
        case (1, 1): pickFontPreset()
        case (2, 2): promptText(key: "QuietStart", title: "Quiet Start (HH:MM)", placeholder: "23:00")
        case (2, 3): promptText(key: "QuietEnd", title: "Quiet End (HH:MM)", placeholder: "08:00")
        case (2, 4): promptText(key: "QuietThreadFilter", title: "Chat Filter", placeholder: "Name1, Name2")
        case (3, 0): navigationController?.pushViewController(MoreInfoController(bundleID: bundleID, displayName: displayName), animated: true)
        case (3, 1) where bundleID != "com.apple.springboard" && bundleID != "com.meow.ios20ss.app": triggerColdStart()
        case (4, 0) where hasAnyOverride: confirmResetApp()
        default: break
        }
    }

    private func triggerColdStart() {
        let dir = URL(fileURLWithPath: "/var/mobile/Library/Application Support/iOs20sS")
        let req = dir.appendingPathComponent("coldstart.txt")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(bundleID.utf8).write(to: req, options: .atomic)
            let name = CFNotificationName(rawValue: "com.meow.ios20ss.coldstart" as CFString)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
        } catch {
            let err = UIAlertController(title: "iOs20sS", message: "Failed to trigger Cold Start.", preferredStyle: .alert)
            err.addAction(UIAlertAction(title: "OK", style: .cancel))
            present(err, animated: true)
        }
    }

    private func promptText(key: String, title: String, placeholder: String) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { [weak self] field in
            guard let self else { return }
            field.text = self.store.isOverridden(key) ? self.store.string(key) : ""
            field.placeholder = placeholder
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let raw = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self.run {
                if raw.isEmpty { try self.store.removeKeys([key]) }
                else { try self.store.set(raw, for: key) }
            }
        })
        present(alert, animated: true)
    }

    private func promptRenameIcon() {
        let alert = UIAlertController(title: "Rename Icon",
            message: "Leave empty to restore the default Home Screen name.",
            preferredStyle: .alert)
        alert.addTextField { [weak self] field in
            guard let self else { return }
            field.text = self.store.appName(for: self.bundleID) ?? ""
            field.placeholder = self.displayName
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let raw = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self.run { try self.store.setAppName(raw.isEmpty ? nil : raw, for: self.bundleID) }
        })
        present(alert, animated: true)
    }

    private func pickEnabledState() {
        let sheet = UIAlertController(title: "iOs20sS for \(displayName)", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Inherit Global", style: .default) { [weak self] _ in
            guard let self else { return }
            self.run { try self.store.removeKeys(["Enabled"]) }
        })
        sheet.addAction(UIAlertAction(title: "Enabled", style: .default) { [weak self] _ in
            guard let self else { return }
            self.run { try self.store.set(true, for: "Enabled") }
        })
        sheet.addAction(UIAlertAction(title: "Disabled", style: .default) { [weak self] _ in
            guard let self else { return }
            self.run { try self.store.set(false, for: "Enabled") }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(sheet, animated: true)
    }

    private func pickFontPreset() {
        let sheet = UIAlertController(title: "Font for \(displayName)", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Inherit Global", style: .default) { [weak self] _ in
            guard let self else { return }
            self.run { try self.fontStore.setPreset(nil, for: self.bundleID) }
        })
        for preset in FontPreset.allCases {
            if preset == .custom && fontStore.importedName == nil { continue }
            sheet.addAction(UIAlertAction(title: preset.title, style: .default) { [weak self] _ in
                guard let self else { return }
                self.run { try self.fontStore.setPreset(preset, for: self.bundleID) }
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(sheet, animated: true)
    }

    private func confirmResetApp() {
        let alert = UIAlertController(title: "Reset \"\(displayName)\"?",
            message: "All custom status bar and font settings for this app will be removed.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.run {
                try self.store.reset()
                try self.store.setAppName(nil, for: self.bundleID)
                try self.fontStore.setPreset(nil, for: self.bundleID)
            }
        })
        present(alert, animated: true)
    }

    private func run(_ block: () throws -> Void) {
        do {
            try block()
            tableView.reloadData()
        } catch {
            let err = UIAlertController(title: "iOs20sS", message: "Failed to save settings.", preferredStyle: .alert)
            err.addAction(UIAlertAction(title: "OK", style: .cancel))
            present(err, animated: true)
        }
    }
}
