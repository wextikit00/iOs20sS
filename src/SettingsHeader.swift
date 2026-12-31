import UIKit

final class SettingsHeaderView: UIView {
    init() {
        super.init(frame: .zero)

        let logoView = UIImageView()
        if let logoPath = Bundle.main.path(forResource: "AppLogo", ofType: "png") {
            logoView.image = UIImage(contentsOfFile: logoPath)
        }
        logoView.contentMode = .scaleAspectFit

        let nameLabel = UILabel()
        nameLabel.text = L10n.tr("app.name")
        nameLabel.font = .systemFont(ofSize: 22, weight: .bold)
        nameLabel.textAlignment = .center

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let detailLabel = UILabel()
        detailLabel.text = L10n.fmt("header.version_detail", version)
        detailLabel.font = .preferredFont(forTextStyle: .footnote)
        detailLabel.textColor = .secondaryLabel
        detailLabel.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [logoView, nameLabel, detailLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            logoView.widthAnchor.constraint(equalToConstant: 84),
            logoView.heightAnchor.constraint(equalToConstant: 84),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func fitted(to width: CGFloat) -> SettingsHeaderView {
        frame = CGRect(x: 0, y: 0, width: width, height: 1)
        setNeedsLayout()
        layoutIfNeeded()
        let height = ceil(systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height)
        frame = CGRect(x: 0, y: 0, width: width, height: height)
        return self
    }
}
