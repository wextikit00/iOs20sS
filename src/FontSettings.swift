import UIKit
import CoreText
import UniformTypeIdentifiers

enum FontPreset: String, CaseIterable {
    case system, rounded, serif, monospaced, quicksand, custom

    var title: String {
        switch self {
        case .system: return "System"
        case .rounded: return "Rounded"
        case .serif: return "Serif"
        case .monospaced: return "Monospaced"
        case .quicksand: return "Quicksand"
        case .custom: return "Imported"
        }
    }

    var design: UIFontDescriptor.SystemDesign? {
        switch self {
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        case .system, .quicksand, .custom: return nil
        }
    }
}

final class FontStore {
    static let maxBytes = 16 * 1024 * 1024
    private static let file = URL(fileURLWithPath: "/var/jb/Library/iOs20sSFonts/font.plist")
    static let backupFile = URL(fileURLWithPath: "/var/mobile/Library/Application Support/iOs20sS/font-backup.plist")
    private var values: [String: Any]

    init() {
        values = Self.readDisk()
    }

    private static func readDict(from url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    private static func readDisk() -> [String: Any] {
        if let primary = readDict(from: file), !primary.isEmpty { return primary }
        if let backup = readDict(from: backupFile), !backup.isEmpty { return backup }
        return readDict(from: file) ?? [:]
    }

    var preset: FontPreset { FontPreset(rawValue: values["preset"] as? String ?? "") ?? .system }
    var importedName: String? { values["fontName"] as? String }
    var selectedTitle: String { preset == .custom ? importedName ?? preset.title : preset.title }

    var appPresets: [String: String] {
        (values["appPresets"] as? [String: String]) ?? [:]
    }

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

    func preset(for bundleID: String) -> FontPreset? {
        guard let raw = appPresets[bundleID] else { return nil }
        return FontPreset(rawValue: raw)
    }

    func setPreset(_ preset: FontPreset?, for bundleID: String) throws {
        reload()
        var result = values
        var overrides = (result["appPresets"] as? [String: String]) ?? [:]
        if let preset {
            overrides[bundleID] = preset.rawValue
        } else {
            overrides.removeValue(forKey: bundleID)
        }
        if overrides.isEmpty {
            result.removeValue(forKey: "appPresets")
        } else {
            result["appPresets"] = overrides
        }
        try save(result)
    }

    func removeAllAppPresets() throws {
        reload()
        var result = values
        result.removeValue(forKey: "appPresets")
        try save(result)
    }

    func select(_ preset: FontPreset) throws {
        reload()
        if preset == .custom, importedName == nil { return }
        var result = values
        result["preset"] = preset.rawValue
        try save(result)
    }

    func importFont(data: Data, name: String) throws {
        reload()
        var result = values
        result["preset"] = FontPreset.custom.rawValue
        result["fontName"] = name
        result["fontData"] = data
        try save(result)
    }

    func removeFont() throws {
        reload()
        var result = values
        result["preset"] = preset == .custom ? FontPreset.system.rawValue : preset.rawValue
        result.removeValue(forKey: "fontName")
        result.removeValue(forKey: "fontData")
        try save(result)
    }

    func reset() throws { try save([:]) }

    private func save(_ result: [String: Any]) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: result, format: .binary, options: 0)
        try data.write(to: Self.file, options: .atomic)
        let dir = Self.backupFile.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: Self.backupFile, options: .atomic)
        values = result
        let name = CFNotificationName(rawValue: "com.meow.ios20ss.font-changed" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, nil, nil, true)
    }
}

final class FontSettingsController: UITableViewController, UIDocumentPickerDelegate {
    private let store = FontStore()
    private let presets = FontPreset.allCases.filter { $0 != .custom }
    private var quicksandBase: CGFont?
    private var nunitoName: String?
    private var importedCGFont: CGFont?

    init() {
        super.init(style: .insetGrouped)
        title = "Fonts"
        loadPreviewFonts()
    }

    private func loadPreviewFonts() {
        if let provider = CGDataProvider(filename: "/var/jb/Library/iOs20sSFonts/Quicksand.ttf") {
            quicksandBase = CGFont(provider)
        }
        let nunitoURL = URL(fileURLWithPath: "/var/jb/Library/iOs20sSFonts/Nunito.ttf")
        if let provider = CGDataProvider(filename: nunitoURL.path), let font = CGFont(provider) {
            CTFontManagerRegisterFontsForURL(nunitoURL as CFURL, .process, nil)
            nunitoName = font.postScriptName as String?
        }
        if let data = store.rawValues()["fontData"] as? Data,
           let provider = CGDataProvider(data: data as CFData) {
            importedCGFont = CGFont(provider)
        }
    }

    private func previewFont(for preset: FontPreset, size: CGFloat) -> UIFont {
        switch preset {
        case .system:
            return .systemFont(ofSize: size)
        case .rounded, .serif, .monospaced:
            let base = UIFont.systemFont(ofSize: size).fontDescriptor
            if let design = preset.design, let desc = base.withDesign(design) {
                return UIFont(descriptor: desc, size: size)
            }
            return .systemFont(ofSize: size)
        case .quicksand:
            guard let cg = quicksandBase else { return .systemFont(ofSize: size) }
            var attrs: [CFString: Any] = [
                kCTFontVariationAttribute: [0x77676874: 500.0]
            ]
            if let nunitoName {
                let fbDesc = CTFontDescriptorCreateWithAttributes([
                    kCTFontNameAttribute: nunitoName,
                    kCTFontVariationAttribute: [0x77676874: 500.0]
                ] as CFDictionary)
                attrs[kCTFontCascadeListAttribute] = [fbDesc]
            }
            let desc = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
            return CTFontCreateWithGraphicsFont(cg, size, nil, desc) as UIFont
        case .custom:
            guard let cg = importedCGFont else { return .systemFont(ofSize: size) }
            return CTFontCreateWithGraphicsFont(cg, size, nil, nil) as UIFont
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? presets.count : store.importedName == nil ? 1 : 3
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Presets" : "Custom Font"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? "Applies across UIKit apps. Quicksand falls back to Nunito for Cyrillic. Reopen running apps to refresh."
            : "TTF or OTF up to 16 MB."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: path.section == 0 || path.row == 1 ? .subtitle : .default, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.textColor = .secondaryLabel
        if path.section == 0 {
            let item = presets[path.row]
            cell.textLabel?.text = item.title
            cell.textLabel?.font = previewFont(for: item, size: 17)
            cell.detailTextLabel?.text = "Abc 123 · Привет, мир!"
            cell.detailTextLabel?.font = previewFont(for: item, size: 13)
            cell.accessoryType = item == store.preset ? .checkmark : .none
        } else if path.row == 0 {
            cell.textLabel?.text = "Import TTF / OTF…"
            cell.textLabel?.textColor = view.tintColor
        } else if path.row == 1 {
            cell.textLabel?.text = store.importedName
            cell.textLabel?.font = previewFont(for: .custom, size: 17)
            cell.detailTextLabel?.text = "Abc 123 · Привет, мир!"
            cell.detailTextLabel?.font = previewFont(for: .custom, size: 13)
            cell.accessoryType = store.preset == .custom ? .checkmark : .none
        } else {
            cell.textLabel?.text = "Remove Font"
            cell.textLabel?.textColor = .systemRed
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        if path.section == 0 {
            update { try store.select(presets[path.row]) }
        } else if path.row == 0 {
            let types = ["ttf", "otf"].compactMap { UTType(filenameExtension: $0, conformingTo: .font) }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types.isEmpty ? [.font] : types, asCopy: true)
            picker.delegate = self
            present(picker, animated: true)
        } else if path.row == 1 {
            update { try store.select(.custom) }
        } else {
            importedCGFont = nil
            update { try store.removeFont() }
        }
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(title: "Font", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        present(alert, animated: true)
    }

    private func update(_ body: () throws -> Void) {
        do {
            try body()
            tableView.reloadData()
        } catch { showError("Failed to save font settings.") }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard ["ttf", "otf"].contains(url.pathExtension.lowercased()), size <= FontStore.maxBytes,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count <= FontStore.maxBytes,
              let provider = CGDataProvider(data: data as CFData), let font = CGFont(provider),
              let name = (font.fullName ?? font.postScriptName) as String? else {
            showError("Choose a valid TTF or OTF font file up to 16 MB.")
            return
        }
        importedCGFont = font
        update { try store.importFont(data: data, name: name) }
    }
}
