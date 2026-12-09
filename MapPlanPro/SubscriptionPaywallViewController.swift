import StoreKit
import UIKit

final class SubscriptionPaywallViewController: UIViewController {
    var onSubscriptionUnlocked: (() -> Void)?

    private let triggerReason: String?
    private let subscriptionManager = SubscriptionManager.shared
    private var selectedPlan: SubscriptionPlan = .yearly
    private var isProcessing = false

    private var scrollView: UIScrollView!
    private var contentStack: UIStackView!
    private var contextBannerView: UIView!
    private var contextBannerLabel: UILabel!
    private var freeTrialCardView: UIView!
    private var freeTrialSwitch: UISwitch!
    private var trialStep3DetailLabel: UILabel!
    private var planOptionViews: [SubscriptionPlan: PlanCardView] = [:]
    private var purchaseButton: PressFeedbackButton!
    private var billingHintLabel: UILabel!
    private var restoreButton: UIButton!
    private var activityIndicator: UIActivityIndicatorView!
    private var statusBadgeLabel: UILabel!

    init(triggerReason: String? = nil) {
        self.triggerReason = triggerReason
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "MapPlanPro 会员"
        view.backgroundColor = .systemGroupedBackground
        AppTheme.applyNavigationBarStyle(to: navigationController?.navigationBar)

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close,
            target: self,
            action: #selector(closeTapped)
        )
        navigationItem.rightBarButtonItem?.accessibilityLabel = "关闭订阅页面"

        if let currentPlan = subscriptionManager.activePlan {
            selectedPlan = currentPlan
        } else if let trialPlan = subscriptionManager.firstFreeTrialEligiblePlan {
            selectedPlan = trialPlan
        }

        buildLayout()
        refreshUI()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSubscriptionChange),
            name: .subscriptionStatusDidChange,
            object: nil
        )

        Task { [weak self] in
            await self?.subscriptionManager.loadProducts()
            await self?.subscriptionManager.refreshEntitlements()
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - UI Construction

    private func buildLayout() {
        scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        let bottomBar = buildBottomActionPanel()
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)

        contentStack = UIStackView()
        contentStack.axis = .vertical
        contentStack.spacing = 16
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),

            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        if let reason = triggerReason, !reason.isEmpty {
            let banner = buildTriggerBanner(text: reason)
            contentStack.addArrangedSubview(banner)
        }

        contentStack.addArrangedSubview(buildHeaderCard())

        freeTrialCardView = buildFreeTrialCard()
        contentStack.addArrangedSubview(freeTrialCardView)

        contentStack.addArrangedSubview(buildPlanSelectionSection())
        contentStack.addArrangedSubview(buildBenefitsCard())
        contentStack.addArrangedSubview(buildComplianceNoteView())
    }

    private func buildTriggerBanner(text: String) -> UIView {
        let container = UIView()
        container.backgroundColor = AppTheme.Color.warning.withAlphaComponent(0.14)
        container.layer.cornerRadius = AppTheme.Metrics.controlRadius
        container.layer.borderWidth = 1
        container.layer.borderColor = AppTheme.Color.warning.withAlphaComponent(0.45).cgColor

        let iconView = UIImageView(image: UIImage(systemName: "exclamationmark.triangle.fill"))
        iconView.tintColor = AppTheme.Color.warning
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        contextBannerLabel = UILabel()
        contextBannerLabel.text = text
        contextBannerLabel.font = AppTheme.scaledBodyFont(weight: .semibold)
        contextBannerLabel.textColor = .label
        contextBannerLabel.numberOfLines = 0
        contextBannerLabel.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(iconView)
        container.addSubview(contextBannerLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            iconView.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),

            contextBannerLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            contextBannerLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            contextBannerLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            contextBannerLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12)
        ])

        contextBannerView = container
        return container
    }

    private func buildHeaderCard() -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = AppTheme.Metrics.panelRadius

        let badge = UILabel()
        badge.font = UIFont.preferredFont(forTextStyle: .caption1)
        badge.textColor = AppTheme.Color.brand
        badge.backgroundColor = AppTheme.Color.brand.withAlphaComponent(0.12)
        badge.layer.cornerRadius = 6
        badge.layer.masksToBounds = true
        badge.textAlignment = .center
        statusBadgeLabel = badge

        let titleLabel = UILabel()
        titleLabel.text = "解锁全自动探头避让导航"
        titleLabel.font = UIFontMetrics(forTextStyle: .title2).scaledFont(
            for: UIFont.systemFont(ofSize: 22, weight: .bold)
        )
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 0

        let subtitleLabel = UILabel()
        subtitleLabel.text = "智能识别沿途监控摄像头，最高 50 次自动迭代重算最优绕行路线，一键钉住途经点同步高德导航。"
        subtitleLabel.font = AppTheme.scaledBodyFont(weight: .regular)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [badge, titleLabel, subtitleLabel])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            badge.heightAnchor.constraint(greaterThanOrEqualToConstant: 24),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16)
        ])

        return card
    }

    private func buildFreeTrialCard() -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = AppTheme.Metrics.panelRadius
        card.layer.borderWidth = 1
        card.layer.borderColor = AppTheme.Color.navigation.withAlphaComponent(0.35).cgColor

        let topRow = UIView()
        let giftIcon = UIImageView(image: UIImage(systemName: "gift.fill"))
        giftIcon.tintColor = AppTheme.Color.navigation
        giftIcon.contentMode = .scaleAspectFit
        giftIcon.translatesAutoresizingMaskIntoConstraints = false

        let switchTitleLabel = UILabel()
        switchTitleLabel.text = "开启 3 天免费试用"
        switchTitleLabel.font = AppTheme.scaledBodyFont(weight: .semibold)
        switchTitleLabel.textColor = .label

        let switchSubtitleLabel = UILabel()
        switchSubtitleLabel.text = "0 元体验全部 Pro 功能 · 到期前随时可取消"
        switchSubtitleLabel.font = UIFont.preferredFont(forTextStyle: .caption1)
        switchSubtitleLabel.textColor = .secondaryLabel

        let titleStack = UIStackView(arrangedSubviews: [switchTitleLabel, switchSubtitleLabel])
        titleStack.axis = .vertical
        titleStack.spacing = 2
        titleStack.translatesAutoresizingMaskIntoConstraints = false

        freeTrialSwitch = UISwitch()
        freeTrialSwitch.onTintColor = AppTheme.Color.navigation
        freeTrialSwitch.addTarget(self, action: #selector(freeTrialSwitchChanged(_:)), for: .valueChanged)
        freeTrialSwitch.translatesAutoresizingMaskIntoConstraints = false

        topRow.addSubview(giftIcon)
        topRow.addSubview(titleStack)
        topRow.addSubview(freeTrialSwitch)

        NSLayoutConstraint.activate([
            giftIcon.leadingAnchor.constraint(equalTo: topRow.leadingAnchor),
            giftIcon.centerYAnchor.constraint(equalTo: topRow.centerYAnchor),
            giftIcon.widthAnchor.constraint(equalToConstant: 24),
            giftIcon.heightAnchor.constraint(equalToConstant: 24),

            titleStack.leadingAnchor.constraint(equalTo: giftIcon.trailingAnchor, constant: 10),
            titleStack.topAnchor.constraint(equalTo: topRow.topAnchor),
            titleStack.bottomAnchor.constraint(equalTo: topRow.bottomAnchor),

            freeTrialSwitch.leadingAnchor.constraint(equalTo: titleStack.trailingAnchor, constant: 8),
            freeTrialSwitch.trailingAnchor.constraint(equalTo: topRow.trailingAnchor),
            freeTrialSwitch.centerYAnchor.constraint(equalTo: topRow.centerYAnchor)
        ])

        let divider = UIView()
        divider.backgroundColor = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true

        let step1 = makeTrialStepRow(
            icon: "lock.open.fill",
            title: "今天：0 元立即解锁全部权益",
            detail: "不扣费，立享无限次路线摄像头自动避让与途经点导航。"
        ).row
        let step2 = makeTrialStepRow(
            icon: "car.fill",
            title: "第 1–3 天：无限制畅享自驾避让",
            detail: "试用期内可随时在系统“设置 > Apple ID > 订阅”中一键取消。"
        ).row
        let step3Result = makeTrialStepRow(
            icon: "bell.badge.fill",
            title: "第 3 天期满：自动续订年卡",
            detail: "试用结束后按 ¥98/年 自动续费，到期前 24 小时取消绝不扣费。"
        )
        let step3 = step3Result.row
        trialStep3DetailLabel = step3Result.detailLabel

        let timelineStack = UIStackView(arrangedSubviews: [topRow, divider, step1, step2, step3])
        timelineStack.axis = .vertical
        timelineStack.spacing = 12
        timelineStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(timelineStack)

        NSLayoutConstraint.activate([
            timelineStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            timelineStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            timelineStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            timelineStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])

        return card
    }

    private func makeTrialStepRow(
        icon: String,
        title: String,
        detail: String
    ) -> (row: UIView, detailLabel: UILabel) {
        let row = UIView()

        let iconView = UIImageView(image: UIImage(systemName: icon))
        iconView.tintColor = AppTheme.Color.navigation
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = UIFont.preferredFont(forTextStyle: .footnote)
        titleLabel.textColor = .label

        let detailLabel = UILabel()
        detailLabel.text = detail
        detailLabel.font = UIFont.preferredFont(forTextStyle: .caption2)
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0

        let textStack = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(iconView)
        row.addSubview(textStack)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 2),
            iconView.topAnchor.constraint(equalTo: row.topAnchor, constant: 2),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            textStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            textStack.topAnchor.constraint(equalTo: row.topAnchor),
            textStack.bottomAnchor.constraint(equalTo: row.bottomAnchor)
        ])

        return (row, detailLabel)
    }

    private func buildBenefitsCard() -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = AppTheme.Metrics.panelRadius

        let headerLabel = UILabel()
        headerLabel.text = "Pro 会员专享权益"
        headerLabel.font = UIFont.preferredFont(forTextStyle: .headline)
        headerLabel.textColor = .label

        let items: [(icon: String, title: String, detail: String)] = [
            (
                "shield.lefthalf.filled.badge.checkmark",
                "无限次全自动摄像头避让重算",
                "突破每日免费限制，规划路线遇到摄像头时自动追加避让区域并迭代重算（最高 50 次）。"
            ),
            (
                "point.topleft.down.curvedto.point.bottomright.up.fill",
                "高德导航等距途经点锁定",
                "自动提取最多 15 个关键途经点注入高德地图，确保外部导航严格按避让路线行驶。"
            ),
            (
                "slider.horizontal.3",
                "普通 / 冒险双安全模式自由切换",
                "支持自定义 1–1000 米避让半径与最多 32 个高德避让多边形区域叠加。"
            ),
            (
                "icloud.and.arrow.down.fill",
                "云端最新摄像头点位实时同步",
                "持续同步六环内及周边新增、纠偏与废弃摄像头数据，支持离线容灾缓存。"
            )
        ]

        let stack = UIStackView(arrangedSubviews: [headerLabel])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        for item in items {
            stack.addArrangedSubview(
                makeBenefitRow(icon: item.icon, title: item.title, detail: item.detail)
            )
        }

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16)
        ])

        return card
    }

    private func makeBenefitRow(icon: String, title: String, detail: String) -> UIView {
        let row = UIView()

        let iconContainer = UIView()
        iconContainer.backgroundColor = AppTheme.Color.brand.withAlphaComponent(0.12)
        iconContainer.layer.cornerRadius = 10
        iconContainer.translatesAutoresizingMaskIntoConstraints = false

        let imageView = UIImageView(image: UIImage(systemName: icon))
        imageView.tintColor = AppTheme.Color.brand
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        iconContainer.addSubview(imageView)

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = AppTheme.scaledBodyFont(weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 0

        let detailLabel = UILabel()
        detailLabel.text = detail
        detailLabel.font = UIFont.preferredFont(forTextStyle: .footnote)
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0

        let textStack = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        textStack.axis = .vertical
        textStack.spacing = 3
        textStack.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(iconContainer)
        row.addSubview(textStack)

        NSLayoutConstraint.activate([
            iconContainer.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            iconContainer.topAnchor.constraint(equalTo: row.topAnchor, constant: 2),
            iconContainer.widthAnchor.constraint(equalToConstant: 36),
            iconContainer.heightAnchor.constraint(equalToConstant: 36),

            imageView.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: iconContainer.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 20),
            imageView.heightAnchor.constraint(equalToConstant: 20),

            textStack.leadingAnchor.constraint(equalTo: iconContainer.trailingAnchor, constant: 12),
            textStack.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            textStack.topAnchor.constraint(equalTo: row.topAnchor),
            textStack.bottomAnchor.constraint(equalTo: row.bottomAnchor)
        ])

        return row
    }

    private func buildPlanSelectionSection() -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12

        let headerLabel = UILabel()
        headerLabel.text = "选择订阅方案"
        headerLabel.font = UIFont.preferredFont(forTextStyle: .headline)
        headerLabel.textColor = .label
        stack.addArrangedSubview(headerLabel)

        for plan in SubscriptionPlan.allCases {
            let cardView = PlanCardView(plan: plan)
            cardView.onTap = { [weak self] in
                guard let self, !self.isProcessing else { return }
                self.selectedPlan = plan
                self.refreshUI()
            }
            planOptionViews[plan] = cardView
            stack.addArrangedSubview(cardView)
        }

        return stack
    }

    private func buildComplianceNoteView() -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 10

        let noteLabel = UILabel()
        noteLabel.text = """
        订阅与免费试用说明：
        • 若您符合免费试用资格并选择含试用的方案，前 3 天免费，试用期结束前 24 小时内将按所选方案价格自动扣款续订。
        • 您可随时在系统“设置 > Apple ID > 订阅”中关闭自动续订；若在免费试用期结束前至少 24 小时取消，将不会产生任何费用。
        • 永久买断方案为一次性购买，无免费试用期且不会自动续费。
        """
        noteLabel.font = UIFont.preferredFont(forTextStyle: .caption1)
        noteLabel.textColor = .secondaryLabel
        noteLabel.numberOfLines = 0
        stack.addArrangedSubview(noteLabel)

        let linksRow = UIStackView()
        linksRow.axis = .horizontal
        linksRow.distribution = .equalCentering
        linksRow.alignment = .center

        let manageButton = makeTextLinkButton(title: "管理订阅", action: #selector(manageSubscriptionsTapped))
        let termsButton = makeTextLinkButton(title: "使用条款 (EULA)", action: #selector(openTermsTapped))
        let privacyButton = makeTextLinkButton(title: "隐私政策", action: #selector(openPrivacyTapped))

        linksRow.addArrangedSubview(manageButton)
        linksRow.addArrangedSubview(termsButton)
        linksRow.addArrangedSubview(privacyButton)
        stack.addArrangedSubview(linksRow)

        return stack
    }

    private func makeTextLinkButton(title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = UIFont.preferredFont(forTextStyle: .caption1)
        button.setTitleColor(.secondaryLabel, for: .normal)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func buildBottomActionPanel() -> UIView {
        let container = UIView()
        container.backgroundColor = .secondarySystemGroupedBackground

        let separator = UIView()
        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(separator)

        purchaseButton = PressFeedbackButton(type: .custom)
        purchaseButton.backgroundColor = AppTheme.Color.brand
        purchaseButton.layer.cornerRadius = AppTheme.Metrics.controlRadius
        purchaseButton.setTitleColor(.white, for: .normal)
        purchaseButton.titleLabel?.font = AppTheme.scaledBodyFont(weight: .semibold)
        purchaseButton.addTarget(self, action: #selector(purchaseTapped), for: .touchUpInside)
        purchaseButton.translatesAutoresizingMaskIntoConstraints = false

        activityIndicator = UIActivityIndicatorView(style: .medium)
        activityIndicator.color = .white
        activityIndicator.hidesWhenStopped = true
        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        purchaseButton.addSubview(activityIndicator)

        billingHintLabel = UILabel()
        billingHintLabel.font = UIFont.preferredFont(forTextStyle: .caption1)
        billingHintLabel.textColor = .secondaryLabel
        billingHintLabel.textAlignment = .center
        billingHintLabel.translatesAutoresizingMaskIntoConstraints = false

        restoreButton = UIButton(type: .system)
        restoreButton.setTitle("恢复已有购买", for: .normal)
        restoreButton.setTitleColor(AppTheme.Color.brand, for: .normal)
        restoreButton.titleLabel?.font = UIFont.preferredFont(forTextStyle: .subheadline)
        restoreButton.addTarget(self, action: #selector(restoreTapped), for: .touchUpInside)
        restoreButton.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(purchaseButton)
        container.addSubview(billingHintLabel)
        container.addSubview(restoreButton)

        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: container.topAnchor),
            separator.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),

            purchaseButton.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            purchaseButton.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            purchaseButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            purchaseButton.heightAnchor.constraint(equalToConstant: AppTheme.Metrics.primaryControlHeight),

            activityIndicator.centerYAnchor.constraint(equalTo: purchaseButton.centerYAnchor),
            activityIndicator.trailingAnchor.constraint(equalTo: purchaseButton.trailingAnchor, constant: -18),

            billingHintLabel.topAnchor.constraint(equalTo: purchaseButton.bottomAnchor, constant: 6),
            billingHintLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            billingHintLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),

            restoreButton.topAnchor.constraint(equalTo: billingHintLabel.bottomAnchor, constant: 2),
            restoreButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            restoreButton.heightAnchor.constraint(equalToConstant: 32),
            restoreButton.bottomAnchor.constraint(equalTo: container.safeAreaLayoutGuide.bottomAnchor, constant: -4)
        ])

        return container
    }

    // MARK: - State Refresh

    private func refreshUI() {
        let isPro = subscriptionManager.isProSubscribed
        statusBadgeLabel.text = "  \(subscriptionManager.membershipSummaryText)  "

        let eligibleTrialPlan = subscriptionManager.firstFreeTrialEligiblePlan
        freeTrialCardView.isHidden = isPro || (eligibleTrialPlan == nil)

        let isSelectedPlanTrialEligible = subscriptionManager.isEligibleForFreeTrial(for: selectedPlan)
        let selectedTrialDays = subscriptionManager.freeTrialDays(for: selectedPlan)
        freeTrialSwitch.setOn(isSelectedPlanTrialEligible, animated: true)

        let yearlyPrice = subscriptionManager.displayPrice(for: .yearly)
        trialStep3DetailLabel?.text = "试用结束后按 \(yearlyPrice)/年 自动续费，到期前 24 小时取消绝不扣费。"

        for (plan, cardView) in planOptionViews {
            let priceText = subscriptionManager.displayPrice(for: plan)
            let isCurrentActivePlan = isPro && (subscriptionManager.activePlan == plan)
            let isPlanTrialEligible = subscriptionManager.isEligibleForFreeTrial(for: plan)
            let planTrialDays = subscriptionManager.freeTrialDays(for: plan)
            cardView.configure(
                priceText: priceText,
                isSelected: selectedPlan == plan,
                isCurrentActivePlan: isCurrentActivePlan,
                isEligibleForFreeTrial: isPlanTrialEligible,
                freeTrialDays: planTrialDays
            )
        }

        let selectedPrice = subscriptionManager.displayPrice(for: selectedPlan)

        var isDebugOverride = false
        #if DEBUG
        isDebugOverride = subscriptionManager.debugProOverrideEnabled
        #endif

        if isDebugOverride {
            purchaseButton.backgroundColor = AppTheme.Color.navigation
            purchaseButton.setTitle("调试模式：已模拟 Pro 会员", for: .normal)
            purchaseButton.isEnabled = false
            billingHintLabel.text = "可在「设置 › 开发者选项」里关闭，恢复真实的付费墙流程"
        } else if isPro && subscriptionManager.activePlan == .lifetime {
            purchaseButton.backgroundColor = AppTheme.Color.navigation
            purchaseButton.setTitle("已永久解锁全部 Pro 权益", for: .normal)
            purchaseButton.isEnabled = false
            billingHintLabel.text = "感谢支持，您已拥有终身无限次自动避让权限"
        } else if isPro && subscriptionManager.activePlan == selectedPlan {
            purchaseButton.backgroundColor = AppTheme.Color.navigation
            let activeText = subscriptionManager.isInFreeTrialPeriod
                ? "当前处于 3 天免费试用期"
                : "当前已激活 \(selectedPlan.title)"
            purchaseButton.setTitle(activeText, for: .normal)
            // Already active: buying it again would re-submit a purchase for the current plan.
            purchaseButton.isEnabled = false
            billingHintLabel.text = subscriptionManager.membershipSummaryText
        } else if isSelectedPlanTrialEligible, let days = selectedTrialDays, days > 0 {
            purchaseButton.backgroundColor = AppTheme.Color.navigation
            purchaseButton.setTitle("0 元开启 \(days) 天免费试用", for: .normal)
            purchaseButton.isEnabled = !isProcessing
            billingHintLabel.text = "前 \(days) 天免费，之后 \(selectedPrice)\(selectedPlan.periodUnitText)，到期前随时可取消"
        } else {
            purchaseButton.backgroundColor = AppTheme.Color.brand
            let buttonText = "立即开通 \(selectedPlan.title)（\(selectedPrice)\(selectedPlan.periodUnitText)）"
            purchaseButton.setTitle(buttonText, for: .normal)
            purchaseButton.isEnabled = !isProcessing
            if selectedPlan == .lifetime {
                billingHintLabel.text = "一次付费永久有效 · 无需担心自动续费"
            } else {
                billingHintLabel.text = "按周期自动续订 · 随时可在系统设置中取消"
            }
        }

        restoreButton.isEnabled = !isProcessing
        if isProcessing {
            activityIndicator.startAnimating()
        } else {
            activityIndicator.stopAnimating()
        }
    }

    // MARK: - Actions

    @objc private func freeTrialSwitchChanged(_ sender: UISwitch) {
        guard !isProcessing else { return }
        if sender.isOn {
            if let trialPlan = subscriptionManager.firstFreeTrialEligiblePlan {
                selectedPlan = trialPlan
            }
        } else {
            if subscriptionManager.isEligibleForFreeTrial(for: selectedPlan) {
                selectedPlan = .monthly
            }
        }
        refreshUI()
    }

    @objc private func handleSubscriptionChange() {
        refreshUI()
    }

    @objc private func purchaseTapped() {
        guard !isProcessing else { return }
        isProcessing = true
        refreshUI()

        let planToBuy = selectedPlan
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.subscriptionManager.purchase(plan: planToBuy)
                self.isProcessing = false
                self.refreshUI()
                if self.subscriptionManager.isProSubscribed {
                    let callback = self.onSubscriptionUnlocked
                    self.dismiss(animated: true) {
                        callback?()
                    }
                }
            } catch SubscriptionError.userCancelled {
                self.isProcessing = false
                self.refreshUI()
            } catch {
                self.isProcessing = false
                self.refreshUI()
                self.presentAlert(title: "订阅未完成", message: error.localizedDescription)
            }
        }
    }

    @objc private func restoreTapped() {
        guard !isProcessing else { return }
        isProcessing = true
        refreshUI()

        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.subscriptionManager.restorePurchases()
                self.isProcessing = false
                self.refreshUI()
                if self.subscriptionManager.isProSubscribed {
                    let callback = self.onSubscriptionUnlocked
                    self.presentAlert(title: "恢复成功", message: "已恢复您的 MapPlanPro 会员权益。") {
                        self.dismiss(animated: true) {
                            callback?()
                        }
                    }
                } else {
                    self.presentAlert(title: "未找到有效订阅", message: "当前 Apple ID 下未查询到处于有效期内的 Pro 会员订单。")
                }
            } catch {
                self.isProcessing = false
                self.refreshUI()
                self.presentAlert(title: "恢复购买失败", message: error.localizedDescription)
            }
        }
    }

    @objc private func manageSubscriptionsTapped() {
        guard let windowScene = view.window?.windowScene else { return }
        Task {
            try? await AppStore.showManageSubscriptions(in: windowScene)
        }
    }

    @objc private func openTermsTapped() {
        if let url = LegalLink.termsOfUse {
            UIApplication.shared.open(url)
        }
    }

    @objc private func openPrivacyTapped() {
        // App Store 审核要求订阅付费页提供可点击的隐私政策链接。
        // 只有 Info.plist 尚未配置 PrivacyPolicyURL 时，才退回到应用内说明。
        if let url = LegalLink.privacyPolicy {
            UIApplication.shared.open(url)
            return
        }
        presentAlert(
            title: "隐私与数据说明",
            message: "MapPlanPro 仅在设备本地通过 Apple StoreKit 2 校验您的订阅与免费试用状态，不会收集或上传您的支付信息与个人身份标识。"
        )
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    private func presentAlert(title: String, message: String, onDismiss: (() -> Void)? = nil) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好的", style: .default) { _ in
            onDismiss?()
        })
        present(alert, animated: true)
    }
}

// MARK: - Legal Links

private enum LegalLink {
    static let appleStandardEULA = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")

    /// Info.plist 的 TermsOfUseURL，未配置时使用 Apple 标准 EULA。
    static var termsOfUse: URL? {
        infoPlistURL(forKey: "TermsOfUseURL") ?? appleStandardEULA
    }

    /// Info.plist 的 PrivacyPolicyURL。
    static var privacyPolicy: URL? {
        infoPlistURL(forKey: "PrivacyPolicyURL")
    }

    private static func infoPlistURL(forKey key: String) -> URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            return nil
        }
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedValue),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            return nil
        }
        return url
    }
}

// MARK: - Plan Option Card View

private final class PlanCardView: UIControl {
    var onTap: (() -> Void)?

    private let plan: SubscriptionPlan
    private let radioImageView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let priceLabel = UILabel()
    private let badgeLabel = UILabel()

    init(plan: SubscriptionPlan) {
        self.plan = plan
        super.init(frame: .zero)
        setupView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = AppTheme.Metrics.controlRadius
        layer.borderWidth = 1.5
        layer.borderColor = UIColor.separator.cgColor

        addTarget(self, action: #selector(handleTap), for: .touchUpInside)

        // The card itself is the accessibility element; its labels are purely visual.
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "双击选择此订阅方案"
        titleLabel.isAccessibilityElement = false
        subtitleLabel.isAccessibilityElement = false
        priceLabel.isAccessibilityElement = false
        badgeLabel.isAccessibilityElement = false

        radioImageView.contentMode = .scaleAspectFit
        radioImageView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.text = plan.title
        titleLabel.font = AppTheme.scaledBodyFont(weight: .semibold)
        titleLabel.textColor = .label

        subtitleLabel.font = UIFont.preferredFont(forTextStyle: .caption1)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0

        badgeLabel.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
            for: UIFont.systemFont(ofSize: 11, weight: .bold)
        )
        badgeLabel.adjustsFontForContentSizeCategory = true
        badgeLabel.textColor = .white
        badgeLabel.backgroundColor = AppTheme.Color.brand
        badgeLabel.layer.cornerRadius = 5
        badgeLabel.layer.masksToBounds = true

        let titleRow = UIStackView(arrangedSubviews: [titleLabel, badgeLabel, UIView()])
        titleRow.axis = .horizontal
        titleRow.spacing = 8
        titleRow.alignment = .center

        let leftStack = UIStackView(arrangedSubviews: [titleRow, subtitleLabel])
        leftStack.axis = .vertical
        leftStack.spacing = 4
        leftStack.isUserInteractionEnabled = false
        leftStack.translatesAutoresizingMaskIntoConstraints = false

        priceLabel.font = UIFontMetrics(forTextStyle: .body).scaledFont(
            for: UIFont.systemFont(ofSize: 18, weight: .bold)
        )
        priceLabel.adjustsFontForContentSizeCategory = true
        priceLabel.textColor = .label
        priceLabel.textAlignment = .right
        priceLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        priceLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(radioImageView)
        addSubview(leftStack)
        addSubview(priceLabel)

        NSLayoutConstraint.activate([
            radioImageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            radioImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            radioImageView.widthAnchor.constraint(equalToConstant: 22),
            radioImageView.heightAnchor.constraint(equalToConstant: 22),

            leftStack.leadingAnchor.constraint(equalTo: radioImageView.trailingAnchor, constant: 12),
            leftStack.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            leftStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),

            priceLabel.leadingAnchor.constraint(equalTo: leftStack.trailingAnchor, constant: 10),
            priceLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            priceLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            badgeLabel.heightAnchor.constraint(equalToConstant: 20)
        ])
    }

    func configure(
        priceText: String,
        isSelected: Bool,
        isCurrentActivePlan: Bool,
        isEligibleForFreeTrial: Bool,
        freeTrialDays: Int?
    ) {
        priceLabel.text = "\(priceText)\(plan.periodUnitText)"
        subtitleLabel.text = plan.subtitle(
            isEligibleForFreeTrial: isEligibleForFreeTrial,
            trialDays: freeTrialDays
        )

        if isCurrentActivePlan {
            badgeLabel.isHidden = false
            badgeLabel.text = "  当前生效  "
            badgeLabel.backgroundColor = AppTheme.Color.navigation
        } else if let badgeText = plan.badgeText(
            isEligibleForFreeTrial: isEligibleForFreeTrial,
            trialDays: freeTrialDays
        ) {
            badgeLabel.isHidden = false
            badgeLabel.text = "  \(badgeText)  "
            badgeLabel.backgroundColor = isEligibleForFreeTrial
                ? AppTheme.Color.navigation
                : AppTheme.Color.brand
        } else {
            badgeLabel.isHidden = true
        }

        let activeBorderColor = isEligibleForFreeTrial
            ? AppTheme.Color.navigation
            : AppTheme.Color.brand

        if isSelected {
            layer.borderWidth = 2
            layer.borderColor = activeBorderColor.cgColor
            backgroundColor = activeBorderColor.withAlphaComponent(0.06)
            radioImageView.image = UIImage(systemName: "checkmark.circle.fill")
            radioImageView.tintColor = activeBorderColor
        } else {
            layer.borderWidth = 1
            layer.borderColor = UIColor.separator.cgColor
            backgroundColor = .secondarySystemGroupedBackground
            radioImageView.image = UIImage(systemName: "circle")
            radioImageView.tintColor = .tertiaryLabel
        }

        let accessibilityParts: [String?] = [
            plan.title,
            "\(priceText)\(plan.periodUnitText)",
            isCurrentActivePlan ? "当前生效" : nil,
            subtitleLabel.text
        ]
        accessibilityLabel = accessibilityParts.compactMap { $0 }.joined(separator: "，")
        accessibilityTraits = isSelected ? [.button, .selected] : [.button]
    }

    @objc private func handleTap() {
        onTap?()
    }
}
