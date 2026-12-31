import UIKit

enum AppTheme: String, CaseIterable {
    case blue
    case indigo
    case purple
    case pink
    case red
    case orange
    case green
    case mint
    case teal
    case mono

    private static let defaultsKey = "AppTheme"

    static var current: AppTheme {
        get {
            let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? "blue"
            return AppTheme(rawValue: raw) ?? .blue
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    var title: String {
        L10n.tr("theme.\(rawValue)")
    }

    var tintColor: UIColor {
        switch self {
        case .blue: return .systemBlue
        case .indigo: return .systemIndigo
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .green: return .systemGreen
        case .mint: return .systemMint
        case .teal: return .systemTeal
        case .mono:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark ? UIColor(white: 0.92, alpha: 1) : UIColor(white: 0.14, alpha: 1)
            }
        }
    }

    var switchTintColor: UIColor {
        switch self {
        case .mono:
            return UIColor { traits in
                traits.userInterfaceStyle == .dark ? UIColor(white: 0.45, alpha: 1) : UIColor(white: 0.22, alpha: 1)
            }
        default:
            return tintColor
        }
    }

    var swatchImage: UIImage? {
        UIImage(systemName: "circle.fill")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 18, weight: .regular))
            .withTintColor(tintColor, renderingMode: .alwaysOriginal)
    }

    static func apply(to window: UIWindow?) {
        let theme = current
        window?.tintColor = theme.tintColor
        UISwitch.appearance().onTintColor = theme.switchTintColor
        UINavigationBar.appearance().tintColor = theme.tintColor
        UITabBar.appearance().tintColor = theme.tintColor
        UISlider.appearance().minimumTrackTintColor = theme.tintColor
    }
}

final class ThemePickerController: UITableViewController {
    init() {
        super.init(style: .insetGrouped)
        title = L10n.tr("theme.title")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 46
        navigationItem.backButtonDisplayMode = .minimal
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        AppTheme.allCases.count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        L10n.tr("theme.footer")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let theme = AppTheme.allCases[path.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.text = theme.title
        cell.imageView?.image = theme.swatchImage
        cell.accessoryType = theme == AppTheme.current ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        let theme = AppTheme.allCases[path.row]
        guard theme != AppTheme.current else { return }
        AppTheme.current = theme
        AppTheme.apply(to: view.window)
        DispatchQueue.main.async {
            (UIApplication.shared.delegate as? AppDelegate)?.reloadUI(selectedTab: 4, pushThemePicker: true)
        }
    }
}
