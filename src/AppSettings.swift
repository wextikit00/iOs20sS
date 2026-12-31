import UIKit

struct AppEntry {
    let bundleID: String
    let name: String
}

private typealias BoolGetterFn = @convention(c) (AnyObject, Selector) -> Bool

private func boolProperty(_ object: NSObject, selectorName: String) -> Bool? {
    let sel = NSSelectorFromString(selectorName)
    guard object.responds(to: sel), let imp = object.method(for: sel) else { return nil }
    let fn = unsafeBitCast(imp, to: BoolGetterFn.self)
    return fn(object, sel)
}

private func isAllowedBundlePath(_ path: String) -> Bool {
    if path.hasPrefix("/System/Library/") || path.hasPrefix("/private/System/Library/") {
        return false
    }
    if path.hasPrefix("/Applications/")
        || path.hasPrefix("/var/containers/Bundle/Application/")
        || path.hasPrefix("/private/var/containers/Bundle/Application/")
        || path.hasPrefix("/var/jb/Applications/")
        || path.contains("/procursus/Applications/") {
        return true
    }
    return false
}

private func isUserVisibleApp(_ proxy: NSObject, bundleID: String) -> Bool {
    if bundleID.hasSuffix(".appex") { return false }

    let urlSel = NSSelectorFromString("bundleURL")
    guard proxy.responds(to: urlSel),
          let url = proxy.perform(urlSel)?.takeUnretainedValue() as? URL,
          isAllowedBundlePath(url.path) else {
        return false
    }

    let typeSel = NSSelectorFromString("applicationType")
    let appType = proxy.responds(to: typeSel)
        ? proxy.perform(typeSel)?.takeUnretainedValue() as? String
        : nil
    if let appType, appType != "User" && appType != "System" {
        return false
    }

    if boolProperty(proxy, selectorName: "isLaunchProhibited") == true {
        return false
    }

    let tagsSel = NSSelectorFromString("appTags")
    if proxy.responds(to: tagsSel),
       let tags = proxy.perform(tagsSel)?.takeUnretainedValue() as? [String],
       tags.contains("hidden") {
        return false
    }

    // Internal system helpers occasionally reside under /Applications without a user-facing name.
    if appType == "System" {
        let nameSel = NSSelectorFromString("localizedName")
        let localized = proxy.responds(to: nameSel)
            ? proxy.perform(nameSel)?.takeUnretainedValue() as? String
            : nil
        if let name = localized?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            if name == bundleID { return false }
        } else {
            return false
        }
    }

    return true
}

private func installedApps() -> [AppEntry] {
    var byID: [String: AppEntry] = [
        "com.apple.springboard": AppEntry(bundleID: "com.apple.springboard", name: L10n.tr("apps.springboard"))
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
                  byID[bundleID] == nil,
                  isUserVisibleApp(proxy, bundleID: bundleID) else { continue }
            let rawName = proxy.responds(to: nameSel)
                ? proxy.perform(nameSel)?.takeUnretainedValue() as? String : nil
            let title = rawName.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? bundleID
            byID[bundleID] = AppEntry(bundleID: bundleID, name: title)
        }
    }
    return byID.values.sorted { a, b in
        if a.bundleID == "com.apple.springboard" { return true }
        if b.bundleID == "com.apple.springboard" { return false }
        return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
    }
}

private let appIconCache: NSCache<NSString, UIImage> = {
    let cache = NSCache<NSString, UIImage>()
    cache.countLimit = 256
    return cache
}()

private typealias SystemAppIconFn = @convention(c) (AnyClass, Selector, NSString, Int32, CGFloat) -> UIImage?
private let systemAppIconSel = NSSelectorFromString("_applicationIconImageForBundleIdentifier:format:scale:")
private let systemAppIconFn: SystemAppIconFn? = {
    guard UIImage.responds(to: systemAppIconSel), let imp = UIImage.method(for: systemAppIconSel) else { return nil }
    return unsafeBitCast(imp, to: SystemAppIconFn.self)
}()

private let fallbackIconConfig = UIImage.SymbolConfiguration(pointSize: 22, weight: .regular)
private let springBoardIcon = UIImage(systemName: "square.grid.2x2", withConfiguration: fallbackIconConfig)
private let fallbackAppIcon = UIImage(systemName: "app", withConfiguration: fallbackIconConfig)

private func appIcon(for bundleID: String) -> UIImage? {
    if bundleID == "com.apple.springboard" { return nil }
    if let cached = appIconCache.object(forKey: bundleID as NSString) { return cached }
    guard let fn = systemAppIconFn,
          let image = fn(UIImage.self, systemAppIconSel, bundleID as NSString, 0, UIScreen.main.scale),
          image.size.width > 0, image.size.height > 0 else { return nil }
    appIconCache.setObject(image, forKey: bundleID as NSString)
    return image
}

private func applyRowIcon(_ cell: UITableViewCell, bundleID: String, tint: UIColor) {
    guard let iv = cell.imageView else { return }
    iv.contentMode = .scaleAspectFit
    iv.clipsToBounds = true
    if bundleID == "com.apple.springboard" {
        iv.image = springBoardIcon
        iv.tintColor = tint
        iv.layer.cornerRadius = 0
        return
    }
    if let icon = appIcon(for: bundleID) {
        iv.image = icon
        iv.tintColor = nil
        iv.layer.cornerRadius = 6.5
        iv.layer.cornerCurve = .continuous
    } else {
        iv.image = fallbackAppIcon
        iv.tintColor = .secondaryLabel
        iv.layer.cornerRadius = 0
    }
}

private func parseHHMM(_ raw: String, fallback: (hour: Int, minute: Int)) -> (hour: Int, minute: Int) {
    let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 2,
          parts[0].count >= 1, parts[0].count <= 2, parts[0].allSatisfy(\.isASCII), parts[0].allSatisfy(\.isNumber),
          parts[1].count >= 1, parts[1].count <= 2, parts[1].allSatisfy(\.isASCII), parts[1].allSatisfy(\.isNumber),
          let hour = Int(parts[0]), let minute = Int(parts[1]),
          (0...23).contains(hour), (0...59).contains(minute) else {
        return fallback
    }
    return (hour, minute)
}

private func formatHHMM(hour: Int, minute: Int) -> String {
    String(format: "%02d:%02d", max(0, min(23, hour)), max(0, min(59, minute)))
}

private func isOvernight(start: String, end: String) -> Bool {
    let s = parseHHMM(start, fallback: (23, 0))
    let e = parseHHMM(end, fallback: (8, 0))
    return (s.hour * 60 + s.minute) > (e.hour * 60 + e.minute)
}

private final class QuietTimePickerController: UIViewController {
    private let sheetTitle: String
    private let initialTime: String
    private let otherTime: String
    private let isStart: Bool
    private let defaultTime: String
    private let onSave: (String) -> Void

    private let picker = UIDatePicker()
    private let windowLabel = UILabel()
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return cal
    }()

    init(title: String, current: String, other: String, isStart: Bool, defaultTime: String, onSave: @escaping (String) -> Void) {
        self.sheetTitle = title
        self.initialTime = current
        self.otherTime = other
        self.isStart = isStart
        self.defaultTime = defaultTime
        self.onSave = onSave
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        let navItem = UINavigationItem(title: sheetTitle)
        navItem.leftBarButtonItem = UIBarButtonItem(title: L10n.tr("common.cancel"), style: .plain, target: self, action: #selector(cancelTapped))
        navItem.rightBarButtonItem = UIBarButtonItem(title: L10n.tr("common.save"), style: .done, target: self, action: #selector(saveTapped))
        let navBar = UINavigationBar()
        navBar.setItems([navItem], animated: false)
        navBar.translatesAutoresizingMaskIntoConstraints = false

        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .wheels
        picker.locale = Locale(identifier: "en_GB")
        picker.calendar = calendar
        let defPair = parseHHMM(defaultTime, fallback: isStart ? (23, 0) : (8, 0))
        let initPair = parseHHMM(initialTime, fallback: defPair)
        picker.date = makeDate(hour: initPair.hour, minute: initPair.minute)
        picker.addTarget(self, action: #selector(timeChanged), for: .valueChanged)
        picker.translatesAutoresizingMaskIntoConstraints = false

        windowLabel.font = .preferredFont(forTextStyle: .footnote)
        windowLabel.textColor = .secondaryLabel
        windowLabel.textAlignment = .center
        windowLabel.numberOfLines = 0
        windowLabel.translatesAutoresizingMaskIntoConstraints = false

        let defaultButton = UIButton(type: .system)
        defaultButton.setTitle("\(L10n.tr("common.default")) (\(defaultTime))", for: .normal)
        defaultButton.titleLabel?.font = .preferredFont(forTextStyle: .body)
        defaultButton.addTarget(self, action: #selector(defaultTapped), for: .touchUpInside)
        defaultButton.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(navBar)
        view.addSubview(picker)
        view.addSubview(windowLabel)
        view.addSubview(defaultButton)

        NSLayoutConstraint.activate([
            navBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            navBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            picker.topAnchor.constraint(equalTo: navBar.bottomAnchor, constant: 6),
            picker.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            picker.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            picker.heightAnchor.constraint(equalToConstant: 180),

            windowLabel.topAnchor.constraint(equalTo: picker.bottomAnchor, constant: 6),
            windowLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            windowLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            defaultButton.topAnchor.constraint(equalTo: windowLabel.bottomAnchor, constant: 8),
            defaultButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            defaultButton.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])

        updateWindowHint()
    }

    private func makeDate(hour: Int, minute: Int) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day], from: Date())
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps) ?? Date()
    }

    private func selectedTimeString() -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: picker.date)
        return formatHHMM(hour: comps.hour ?? 0, minute: comps.minute ?? 0)
    }

    private func updateWindowHint() {
        let selected = selectedTimeString()
        let start = isStart ? selected : otherTime
        let end = isStart ? otherTime : selected
        let key = isOvernight(start: start, end: end) ? "app_detail.time.overnight" : "app_detail.time.window"
        windowLabel.text = L10n.fmt(key, start, end)
    }

    @objc private func timeChanged() {
        updateWindowHint()
    }

    @objc private func defaultTapped() {
        let pair = parseHHMM(defaultTime, fallback: isStart ? (23, 0) : (8, 0))
        picker.setDate(makeDate(hour: pair.hour, minute: pair.minute), animated: true)
        updateWindowHint()
    }

    @objc private func cancelTapped() {
        dismiss(animated: true)
    }

    @objc private func saveTapped() {
        let value = selectedTimeString()
        dismiss(animated: true) { [onSave] in
            onSave(value)
        }
    }
}

final class PerAppListController: UITableViewController, UISearchResultsUpdating {
    private let globalStore: SettingsStore
    private let fontStore = FontStore()
    private var installed: [AppEntry] = []
    private var namesByID: [String: String] = [:]
    private var cachedConfigured: [String] = []
    private var cachedAvailable: [AppEntry] = []
    private var searchQuery = ""
    private let searchController = UISearchController(searchResultsController: nil)

    init(globalStore: SettingsStore) {
        self.globalStore = globalStore
        super.init(style: .insetGrouped)
        title = L10n.tr("tab.apps")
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
        searchController.searchBar.placeholder = L10n.tr("apps.search_placeholder")
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        rebuildLists()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let apps = installedApps()
            var names: [String: String] = [:]
            names.reserveCapacity(apps.count)
            for entry in apps { names[entry.bundleID] = entry.name }
            DispatchQueue.main.async {
                guard let self else { return }
                self.installed = apps
                self.namesByID = names
                self.rebuildLists()
                self.tableView.reloadData()
            }
        }
    }

    func updateSearchResults(for searchController: UISearchController) {
        searchQuery = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        rebuildLists()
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
        rebuildLists()
        tableView.reloadData()
    }

    private func rebuildLists() {
        var ids = Set(globalStore.overriddenAppIDs)
        ids.formUnion(globalStore.renamedAppIDs)
        ids.formUnion(fontStore.appPresets.keys)
        cachedConfigured = ids.filter { matchesSearch(bundleID: $0, name: namesByID[$0] ?? $0) }
            .sorted { a, b in
                (namesByID[a] ?? a).localizedCaseInsensitiveCompare(namesByID[b] ?? b) == .orderedAscending
            }
        cachedAvailable = installed.filter { !ids.contains($0.bundleID) && matchesSearch(bundleID: $0.bundleID, name: $0.name) }
    }

    private var configuredIDs: [String] { cachedConfigured }
    private var availableApps: [AppEntry] { cachedAvailable }

    private func summary(for bundleID: String) -> String {
        var parts: [String] = []
        if globalStore.hasAppOverride(bundleID) { parts.append(L10n.tr("apps.summary.status_bar")) }
        if let customName = globalStore.appName(for: bundleID) { parts.append(L10n.fmt("apps.summary.name", customName)) }
        if let preset = fontStore.preset(for: bundleID) {
            parts.append(L10n.fmt("apps.summary.font", preset.title))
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
            return [L10n.tr("apps.sec.configured"), L10n.tr("apps.sec.add"), nil][section]
        }
        return section == 0 ? L10n.tr("apps.sec.add") : nil
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        let addSection = configuredIDs.isEmpty ? 0 : 1
        if section == addSection {
            return L10n.tr("apps.footer.inherit")
        }
        return nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if !cachedConfigured.isEmpty && path.section == 2 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "reset") ?? UITableViewCell(style: .default, reuseIdentifier: "reset")
            cell.textLabel?.text = L10n.tr("apps.reset_all")
            cell.textLabel?.textColor = .systemRed
            cell.imageView?.image = nil
            cell.accessoryType = .none
            return cell
        }
        if !cachedConfigured.isEmpty && path.section == 0 {
            let bid = cachedConfigured[path.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: "app") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "app")
            cell.textLabel?.text = namesByID[bid] ?? bid
            cell.textLabel?.textColor = .label
            cell.detailTextLabel?.text = "\(bid) · \(summary(for: bid))"
            cell.detailTextLabel?.textColor = .secondaryLabel
            cell.detailTextLabel?.numberOfLines = 0
            applyRowIcon(cell, bundleID: bid, tint: view.tintColor)
            cell.accessoryType = .disclosureIndicator
            return cell
        }
        if path.row == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "add") ?? UITableViewCell(style: .default, reuseIdentifier: "add")
            cell.textLabel?.text = L10n.tr("apps.add_bundle")
            cell.textLabel?.textColor = view.tintColor
            cell.imageView?.image = UIImage(systemName: "plus.circle")
            cell.imageView?.tintColor = view.tintColor
            cell.imageView?.layer.cornerRadius = 0
            cell.imageView?.contentMode = .scaleAspectFit
            cell.accessoryType = .none
            return cell
        }
        let app = cachedAvailable[path.row - 1]
        let cell = tableView.dequeueReusableCell(withIdentifier: "app") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "app")
        cell.textLabel?.text = app.name
        cell.textLabel?.textColor = .label
        cell.detailTextLabel?.text = app.bundleID
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.numberOfLines = 1
        applyRowIcon(cell, bundleID: app.bundleID, tint: view.tintColor)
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
        let alert = UIAlertController(title: L10n.tr("apps.prompt_bundle.title"),
            message: L10n.tr("apps.prompt_bundle.msg"),
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "com.example.app"
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("apps.prompt_bundle.open"), style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let raw = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, raw.contains(".") else {
                let err = UIAlertController(title: L10n.tr("app.name"), message: L10n.tr("apps.err.invalid_bundle"), preferredStyle: .alert)
                err.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .cancel))
                self.present(err, animated: true)
                return
            }
            self.openDetail(bundleID: raw, name: self.namesByID[raw] ?? raw)
        })
        present(alert, animated: true)
    }

    private func confirmResetAll() {
        let alert = UIAlertController(title: L10n.tr("reset.apps.title"),
            message: L10n.tr("reset.apps.msg"),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.reset"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try self.globalStore.removeAllAppOverrides()
                try self.globalStore.removeAllAppNames()
                try self.fontStore.removeAllAppPresets()
                self.rebuildLists()
                self.tableView.reloadData()
            } catch {
                let err = UIAlertController(title: L10n.tr("app.name"), message: L10n.tr("reset.apps.failed"), preferredStyle: .alert)
                err.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .cancel))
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

    private var quietStartValue: String {
        let raw = store.isOverridden("QuietStart") ? store.string("QuietStart") : "23:00"
        let pair = parseHHMM(raw, fallback: (23, 0))
        return formatHHMM(hour: pair.hour, minute: pair.minute)
    }

    private var quietEndValue: String {
        let raw = store.isOverridden("QuietEnd") ? store.string("QuietEnd") : "08:00"
        let pair = parseHHMM(raw, fallback: (8, 0))
        return formatHHMM(hour: pair.hour, minute: pair.minute)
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
        [
            L10n.tr("app_detail.sec.status_bar"),
            L10n.tr("app_detail.sec.icon_font"),
            L10n.tr("app_detail.sec.notif"),
            L10n.tr("app_detail.sec.actions"),
            nil
        ][section]
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 { return L10n.fmt("app_detail.footer.bundle", bundleID) }
        if section == 1 { return L10n.tr("app_detail.footer.icon_font") }
        if section == 2 {
            let start = quietStartValue
            let end = quietEndValue
            let windowKey = isOvernight(start: start, end: end)
                ? "app_detail.footer.quiet_overnight"
                : "app_detail.footer.quiet_window"
            return L10n.fmt(windowKey, start, end) + "\n" + L10n.tr("app_detail.footer.notif")
        }
        return nil
    }

    private var hasAnyOverride: Bool {
        store.hasAppOverride(bundleID) || store.appName(for: bundleID) != nil || fontStore.preset(for: bundleID) != nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.adjustsFontSizeToFitWidth = true
        cell.detailTextLabel?.minimumScaleFactor = 0.8
        switch (path.section, path.row) {
        case (0, 0):
            cell.textLabel?.text = L10n.tr("app.name")
            cell.detailTextLabel?.text = store.isOverridden("Enabled")
                ? (store.bool("Enabled") ? L10n.tr("common.enabled") : L10n.tr("common.disabled"))
                : L10n.tr("common.inherit_global")
            cell.accessoryType = .disclosureIndicator
        case (0, 1):
            cell.textLabel?.text = L10n.tr("style.indicators")
            cell.imageView?.image = UIImage(systemName: "slider.horizontal.3")
            let count = store.overriddenKeysCount
            cell.detailTextLabel?.text = count > 0 ? L10n.fmt("common.custom_count", count) : L10n.tr("common.global")
            cell.accessoryType = .disclosureIndicator
        case (1, 0):
            cell.textLabel?.text = L10n.tr("app_detail.rename_icon")
            cell.imageView?.image = UIImage(systemName: "pencil")
            cell.detailTextLabel?.text = store.appName(for: bundleID) ?? L10n.tr("common.default")
            cell.accessoryType = .disclosureIndicator
        case (1, 1):
            cell.textLabel?.text = L10n.tr("style.font")
            cell.imageView?.image = UIImage(systemName: "textformat")
            cell.detailTextLabel?.text = fontStore.preset(for: bundleID)?.title ?? L10n.tr("common.inherit_global")
            cell.accessoryType = .disclosureIndicator
        case (2, 0), (2, 1):
            let key = path.row == 0 ? "DNDEnabled" : "QuietHoursEnabled"
            cell.textLabel?.text = L10n.tr(path.row == 0 ? "app_detail.dnd" : "app_detail.quiet_hours")
            let sw = UISwitch()
            sw.isOn = store.isOverridden(key) ? store.bool(key) : false
            sw.onTintColor = AppTheme.current.switchTintColor
            sw.addAction(UIAction { [weak self, weak sw] _ in
                guard let self, let sw else { return }
                self.run { try self.store.set(sw.isOn, for: key) }
            }, for: .valueChanged)
            cell.accessoryView = sw
            cell.selectionStyle = .none
        case (2, 2):
            cell.textLabel?.text = L10n.tr("app_detail.quiet_start")
            cell.detailTextLabel?.text = quietStartValue
            cell.accessoryType = .disclosureIndicator
        case (2, 3):
            cell.textLabel?.text = L10n.tr("app_detail.quiet_end")
            cell.detailTextLabel?.text = quietEndValue
            cell.accessoryType = .disclosureIndicator
        case (2, 4):
            cell.textLabel?.text = L10n.tr("app_detail.chat_filter")
            let val = store.isOverridden("QuietThreadFilter") ? store.string("QuietThreadFilter") : ""
            cell.detailTextLabel?.text = val.isEmpty ? L10n.tr("app_detail.all_chats") : val
            cell.accessoryType = .disclosureIndicator
        case (3, 0):
            cell.textLabel?.text = L10n.tr("app_detail.info_schemes")
            cell.imageView?.image = UIImage(systemName: "info.circle")
            cell.accessoryType = .disclosureIndicator
        case (3, 1):
            let allowed = bundleID != "com.apple.springboard" && bundleID != "com.meow.ios20ss.app"
            cell.textLabel?.text = L10n.tr("app_detail.cold_start")
            cell.imageView?.image = UIImage(systemName: "arrow.clockwise.circle")
            cell.detailTextLabel?.text = L10n.tr("app_detail.cold_start.detail")
            cell.textLabel?.textColor = allowed ? view.tintColor : .tertiaryLabel
            cell.selectionStyle = allowed ? .default : .none
            cell.accessoryType = .none
        default:
            cell.textLabel?.text = L10n.tr("app_detail.reset_app")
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
        case (2, 2): presentTimePicker(key: "QuietStart", title: L10n.tr("app_detail.quiet_start"), current: quietStartValue, other: quietEndValue, isStart: true, defaultTime: "23:00")
        case (2, 3): presentTimePicker(key: "QuietEnd", title: L10n.tr("app_detail.quiet_end"), current: quietEndValue, other: quietStartValue, isStart: false, defaultTime: "08:00")
        case (2, 4): promptText(key: "QuietThreadFilter", title: L10n.tr("app_detail.chat_filter"), placeholder: "Name1, Name2")
        case (3, 0): navigationController?.pushViewController(MoreInfoController(bundleID: bundleID, displayName: displayName), animated: true)
        case (3, 1) where bundleID != "com.apple.springboard" && bundleID != "com.meow.ios20ss.app": triggerColdStart()
        case (4, 0) where hasAnyOverride: confirmResetApp()
        default: break
        }
    }

    private func presentTimePicker(key: String, title: String, current: String, other: String, isStart: Bool, defaultTime: String) {
        let controller = QuietTimePickerController(title: title, current: current, other: other, isStart: isStart, defaultTime: defaultTime) { [weak self] value in
            guard let self else { return }
            self.run { try self.store.set(value, for: key) }
        }
        if let sheet = controller.sheetPresentationController {
            let customDetent = UISheetPresentationController.Detent.custom(identifier: .init("quietTime")) { _ in 330 }
            sheet.detents = [customDetent, .medium()]
            sheet.prefersGrabberVisible = true
        }
        present(controller, animated: true)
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
            let err = UIAlertController(title: L10n.tr("app.name"), message: L10n.tr("app_detail.cold_start.failed"), preferredStyle: .alert)
            err.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .cancel))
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
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.save"), style: .default) { [weak self, weak alert] _ in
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
        let alert = UIAlertController(title: L10n.tr("app_detail.rename_icon"),
            message: L10n.tr("app_detail.rename_icon.msg"),
            preferredStyle: .alert)
        alert.addTextField { [weak self] field in
            guard let self else { return }
            field.text = self.store.appName(for: self.bundleID) ?? ""
            field.placeholder = self.displayName
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.save"), style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let raw = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self.run { try self.store.setAppName(raw.isEmpty ? nil : raw, for: self.bundleID) }
        })
        present(alert, animated: true)
    }

    private func pickEnabledState() {
        let sheet = UIAlertController(title: L10n.fmt("app_detail.enabled_for", displayName), message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: L10n.tr("common.inherit_global"), style: .default) { [weak self] _ in
            guard let self else { return }
            self.run { try self.store.removeKeys(["Enabled"]) }
        })
        sheet.addAction(UIAlertAction(title: L10n.tr("common.enabled"), style: .default) { [weak self] _ in
            guard let self else { return }
            self.run { try self.store.set(true, for: "Enabled") }
        })
        sheet.addAction(UIAlertAction(title: L10n.tr("common.disabled"), style: .default) { [weak self] _ in
            guard let self else { return }
            self.run { try self.store.set(false, for: "Enabled") }
        })
        sheet.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        present(sheet, animated: true)
    }

    private func pickFontPreset() {
        let sheet = UIAlertController(title: L10n.fmt("app_detail.font_for", displayName), message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: L10n.tr("common.inherit_global"), style: .default) { [weak self] _ in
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
        sheet.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        present(sheet, animated: true)
    }

    private func confirmResetApp() {
        let alert = UIAlertController(title: L10n.fmt("app_detail.reset_app.title", displayName),
            message: L10n.tr("app_detail.reset_app.msg"),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.tr("common.cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.tr("common.reset"), style: .destructive) { [weak self] _ in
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
            let err = UIAlertController(title: L10n.tr("app.name"), message: L10n.tr("app_detail.err.save"), preferredStyle: .alert)
            err.addAction(UIAlertAction(title: L10n.tr("common.ok"), style: .cancel))
            present(err, animated: true)
        }
    }
}
