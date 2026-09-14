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
