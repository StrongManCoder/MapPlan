import UIKit

enum AppTheme {
    enum Color {
        static let brand = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.38, green: 0.65, blue: 1.00, alpha: 1)
                : UIColor(red: 0.11, green: 0.31, blue: 0.82, alpha: 1)
        }

        static let navigation = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.13, green: 0.58, blue: 0.53, alpha: 1)
                : UIColor(red: 0.05, green: 0.42, blue: 0.39, alpha: 1)
        }

        static let panel = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.11, green: 0.14, blue: 0.18, alpha: 0.97)
                : UIColor.white.withAlphaComponent(0.96)
        }

        static let secondarySurface = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.16, green: 0.19, blue: 0.24, alpha: 1)
                : UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1)
        }

        static let warning = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 1.00, green: 0.72, blue: 0.24, alpha: 1)
                : UIColor(red: 0.72, green: 0.36, blue: 0.02, alpha: 1)
        }

        static let camera = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 1.00, green: 0.30, blue: 0.30, alpha: 1)
                : UIColor(red: 0.84, green: 0.10, blue: 0.12, alpha: 1)
        }

        static let routeActionSurface = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.12, green: 0.30, blue: 0.23, alpha: 1)
                : UIColor(red: 0.90, green: 0.96, blue: 0.92, alpha: 1)
        }

    }

    enum Metrics {
        static let panelRadius: CGFloat = 16
        static let controlRadius: CGFloat = 10
        static let controlHeight: CGFloat = 44
        static let primaryControlHeight: CGFloat = 52
        static let panelPadding: CGFloat = 14
        static let spacing: CGFloat = 10
    }

    static func makePanel() -> UIView {
        let panel = UIView()
        panel.backgroundColor = Color.panel
        panel.layer.cornerRadius = Metrics.panelRadius
        panel.layer.shadowColor = UIColor.black.cgColor
        panel.layer.shadowOpacity = 0.14
        panel.layer.shadowRadius = 10
        panel.layer.shadowOffset = CGSize(width: 0, height: 2)
        return panel
    }

    static func applyNavigationBarStyle(to navigationBar: UINavigationBar?) {
        guard let navigationBar else { return }

        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = .systemBackground
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [
            .foregroundColor: UIColor.label,
            .font: UIFont.preferredFont(forTextStyle: .headline)
        ]

        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.prefersLargeTitles = false
        navigationBar.tintColor = Color.brand
    }

    static func scaledBodyFont(weight: UIFont.Weight = .regular) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(
            for: UIFont.systemFont(ofSize: 15, weight: weight)
        )
    }
}

final class PressFeedbackButton: UIButton {
    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.12) {
                self.alpha = self.isEnabled && !self.isHighlighted ? 1 : 0.72
            }
        }
    }

    override var isEnabled: Bool {
        didSet {
            UIView.performWithoutAnimation {
                self.alpha = self.isEnabled ? 1 : 0.45
            }
        }
    }
}
