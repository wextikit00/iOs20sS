import UIKit

enum AppTheme: String, CaseIterable {
    case blue, indigo, purple, pink, red, orange, green, mint

    var color: UIColor {
        switch self {
        case .blue: return .systemBlue
        case .indigo: return .systemIndigo
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .green: return .systemGreen
        case .mint: return .systemMint
        }
    }

    var title: String { L10n.tr("swatch.\(rawValue)") }

    static var selected: AppTheme {
        get {
            let raw = UserDefaults.standard.string(forKey: "AppTheme") ?? ""
            return AppTheme(rawValue: raw) ?? .blue
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "AppTheme")
        }
    }
}

final class ThemePickerController: UITableViewController {
    private let themes = AppTheme.allCases

    init() {
        super.init(style: .insetGrouped)
        title = L10n.tr("theme.title")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 44
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        themes.count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        L10n.tr("theme.footer")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        let theme = themes[indexPath.row]
        let size = CGSize(width: 24, height: 24)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            theme.color.setFill()
            context.cgContext.fillEllipse(in: CGRect(origin: .zero, size: size))
        }
        cell.imageView?.image = image.withRenderingMode(.alwaysOriginal)
        cell.imageView?.contentMode = .scaleAspectFit
        cell.textLabel?.text = theme.title
        cell.accessoryType = theme == AppTheme.selected ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let theme = themes[indexPath.row]
        guard theme != AppTheme.selected else { return }
        AppTheme.selected = theme
        (UIApplication.shared.delegate as? AppDelegate)?.applyTheme()
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
