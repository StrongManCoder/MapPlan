import UIKit

final class SettingsViewController: UITableViewController {
    private enum Section: Int, CaseIterable {
        case subscription
        case data
        case safety
        case navigation
        #if DEBUG
        case debug
        #endif
    }

    var onSafetySettingsChanged: (() -> Void)?

    private var safetyModeControl: UISegmentedControl!
    private var normalRadiusField: UITextField!
    private var adventureRadiusField: UITextField!
    private var splitSwitch: UISwitch!
    private var waypointCountControl: UISegmentedControl!

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "设置"
        view.backgroundColor = .systemGroupedBackground
        AppTheme.applyNavigationBarStyle(to: navigationController?.navigationBar)
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close,
            target: self,
            action: #selector(close)
        )
        navigationItem.leftBarButtonItem?.accessibilityLabel = "关闭设置"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "settings-cell")
        tableView.tableFooterView = UIView()
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(subscriptionStatusChanged),
            name: .subscriptionStatusDidChange,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let section = Section(rawValue: section) else { return 0 }
        switch section {
        case .subscription:
            return 1
        case .data:
            return 1
        case .safety:
            return 3
        case .navigation:
            return 2
        #if DEBUG
        case .debug:
            return 3
        #endif
        }
    }

    override func tableView(
        _ tableView: UITableView,
        titleForHeaderInSection section: Int
    ) -> String? {
        guard let section = Section(rawValue: section) else { return nil }
        switch section {
        case .subscription:
            return "会员服务"
        case .data:
            return "数据管理"
        case .safety:
            return "安全模式"
        case .navigation:
            return "高德导航"
        #if DEBUG
        case .debug:
            return "开发者选项"
        #endif
        }
    }

    override func tableView(
        _ tableView: UITableView,
        titleForFooterInSection section: Int
    ) -> String? {
        guard let section = Section(rawValue: section) else { return nil }
        switch section {
        case .subscription:
            return "开通 Pro 会员可解锁无限次路线摄像头全自动避让重算（支持连续包月、连续包年及永久买断）。"
        case .data:
            return "云端是摄像头主数据；本地导入仅用于备份恢复，正式修改请在管理后台完成。"
        case .safety:
            return "避让半径越大，绕行越远：普通模式更保守，冒险模式更贴近最短路线。半径取值 1–1000 米。"
        case .navigation:
            return "开启拆分途经点后，跳转高德导航会附带路线采样点，用于钉住规划走向。"
        #if DEBUG
        case .debug:
            return "仅 Debug 构建可见，不会编进发布版本。模拟 Pro 会员后不扣免费额度、不触发付费墙；关闭后恢复真实流程。"
        #endif
        }
    }

    override func tableView(
        _ tableView: UITableView,
        cellForRowAt indexPath: IndexPath
    ) -> UITableViewCell {
        guard let section = Section(rawValue: indexPath.section) else {
            return UITableViewCell()
        }

        switch section {
        case .subscription:
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "subscription-cell")
            let isPro = SubscriptionManager.shared.isProSubscribed
            cell.textLabel?.text = isPro ? "MapPlanPro 会员已激活" : "升级 MapPlanPro 会员"
            cell.textLabel?.font = AppTheme.scaledBodyFont(weight: .semibold)
            cell.textLabel?.adjustsFontForContentSizeCategory = true
            cell.textLabel?.numberOfLines = 0
            cell.detailTextLabel?.text = SubscriptionManager.shared.membershipSummaryText
            cell.detailTextLabel?.textColor = isPro ? AppTheme.Color.navigation : .secondaryLabel
            cell.detailTextLabel?.numberOfLines = 0
            cell.imageView?.image = UIImage(systemName: isPro ? "crown.fill" : "crown")
            cell.imageView?.tintColor = isPro ? AppTheme.Color.navigation : AppTheme.Color.brand
            cell.accessoryType = .disclosureIndicator
            return cell

        case .data:
            let cell = UITableViewCell(style: .value1, reuseIdentifier: "settings-cell")
            cell.textLabel?.text = "摄像头数据导入/导出"
            cell.detailTextLabel?.text = "云端同步、本地备份和管理后台"
            cell.imageView?.image = UIImage(systemName: "camera.viewfinder")
            cell.imageView?.tintColor = AppTheme.Color.warning
            cell.accessoryType = .disclosureIndicator
            return cell

        case .safety:
            if indexPath.row == 0 {
                let cell = UITableViewCell(style: .default, reuseIdentifier: "settings-cell")
                cell.textLabel?.text = "规划安全模式"
                safetyModeControl = UISegmentedControl(
                    items: AvoidanceSafetyMode.allCases.map(\.title)
                )
                safetyModeControl.selectedSegmentIndex = NavigationSettings.avoidanceSafetyMode.rawValue
                safetyModeControl.selectedSegmentTintColor = AppTheme.Color.brand
                safetyModeControl.addTarget(
                    self,
                    action: #selector(safetyModeChanged(_:)),
                    for: .valueChanged
                )
                cell.accessoryView = safetyModeControl
                return cell
            }

            let cell = UITableViewCell(style: .default, reuseIdentifier: "settings-cell")
            let isNormalMode = indexPath.row == 1
            cell.textLabel?.text = isNormalMode ? "普通模式避让半径" : "冒险模式避让半径"
            let field: UITextField
            if isNormalMode {
                normalRadiusField = normalRadiusField ?? makeRadiusField(
                    accessibilityLabel: "普通模式避让半径"
                )
                field = normalRadiusField
                field.text = NavigationSettings.formattedRadius(
                    NavigationSettings.normalAvoidanceRadiusMeters
                )
            } else {
                adventureRadiusField = adventureRadiusField ?? makeRadiusField(
                    accessibilityLabel: "冒险模式避让半径"
                )
                field = adventureRadiusField
                field.text = NavigationSettings.formattedRadius(
                    NavigationSettings.adventureAvoidanceRadiusMeters
                )
            }
            cell.accessoryView = field
            return cell

        case .navigation:
            if indexPath.row == 0 {
                let cell = UITableViewCell(style: .default, reuseIdentifier: "settings-cell")
                cell.textLabel?.text = "拆分途经点"
                splitSwitch = UISwitch()
                splitSwitch.isOn = NavigationSettings.splitRouteIntoWaypoints
                splitSwitch.onTintColor = AppTheme.Color.brand
                splitSwitch.addTarget(self, action: #selector(splitSwitchChanged(_:)), for: .valueChanged)
                cell.accessoryView = splitSwitch
                return cell
            }

            let cell = UITableViewCell(style: .default, reuseIdentifier: "settings-cell")
            cell.textLabel?.text = "途经点数量"
            waypointCountControl = UISegmentedControl(items: ["8 个", "15 个"])
            waypointCountControl.selectedSegmentIndex = NavigationSettings.waypointCount == 8 ? 0 : 1
            waypointCountControl.selectedSegmentTintColor = AppTheme.Color.brand
            waypointCountControl.addTarget(self, action: #selector(waypointCountChanged(_:)), for: .valueChanged)
            waypointCountControl.isEnabled = NavigationSettings.splitRouteIntoWaypoints
            cell.accessoryView = waypointCountControl
            return cell

        #if DEBUG
        case .debug:
            switch indexPath.row {
            case 0:
                let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "debug-pro-override-cell")
                cell.textLabel?.text = "模拟 Pro 会员"
                cell.textLabel?.numberOfLines = 0
                cell.detailTextLabel?.text = "开启后自动避让不受限，不触发付费墙"
                cell.detailTextLabel?.textColor = .secondaryLabel
                cell.detailTextLabel?.numberOfLines = 0
                cell.imageView?.image = UIImage(systemName: "hammer.fill")
                cell.imageView?.tintColor = AppTheme.Color.warning
                let control = UISwitch()
                control.isOn = SubscriptionManager.shared.debugProOverrideEnabled
                control.onTintColor = AppTheme.Color.warning
                control.accessibilityLabel = "模拟 Pro 会员"
                control.addTarget(
                    self,
                    action: #selector(debugProOverrideChanged(_:)),
                    for: .valueChanged
                )
                cell.accessoryView = control
                cell.selectionStyle = .none
                return cell

            case 1:
                let cell = UITableViewCell(style: .value1, reuseIdentifier: "settings-cell")
                cell.textLabel?.text = "重置今日免费额度"
                let remaining = SubscriptionManager.shared.remainingFreeAutoAvoidanceCount
                cell.detailTextLabel?.text = "剩余 \(remaining) 次"
                cell.detailTextLabel?.textColor = .secondaryLabel
                cell.accessoryType = .disclosureIndicator
                return cell

            default:
                let cell = UITableViewCell(style: .default, reuseIdentifier: "settings-cell")
                cell.textLabel?.text = "清除订阅缓存并重新同步"
                cell.textLabel?.textColor = .systemRed
                cell.accessoryType = .disclosureIndicator
                return cell
            }
        #endif
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let section = Section(rawValue: indexPath.section) else { return }
        switch section {
        case .subscription:
            let paywall = SubscriptionPaywallViewController()
            let nav = UINavigationController(rootViewController: paywall)
            nav.modalPresentationStyle = .pageSheet
            present(nav, animated: true)
        case .data:
            let controller = CameraImportViewController()
            navigationController?.pushViewController(controller, animated: true)
        case .safety, .navigation:
            break
        #if DEBUG
        case .debug:
            if indexPath.row == 1 {
                SubscriptionManager.shared.debugResetDailyFreeQuota()
            } else if indexPath.row == 2 {
                confirmDebugResetSubscriptionState()
            }
        #endif
        }
    }

    @objc private func subscriptionStatusChanged() {
        guard isViewLoaded else { return }

        #if DEBUG
        // Only the two sections that show subscription state; leave the rows
        // holding the switches and radius fields alone.
        let sections = IndexSet([Section.subscription.rawValue, Section.debug.rawValue])
        #else
        let sections = IndexSet(integer: Section.subscription.rawValue)
        #endif

        if tableView.window != nil {
            tableView.reloadSections(sections, with: .none)
        } else {
            // Not on screen yet: a plain data reload is safe at any time.
            tableView.reloadData()
        }
    }

    #if DEBUG
    @objc private func debugProOverrideChanged(_ sender: UISwitch) {
        SubscriptionManager.shared.debugProOverrideEnabled = sender.isOn
    }

    private func confirmDebugResetSubscriptionState() {
        let alert = UIAlertController(
            title: "清除订阅缓存",
            message: "会清空本地缓存的订阅与试用状态，然后从 StoreKit 重新读取。StoreKit 里已有的购买或测试交易不会被删除。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "清除", style: .destructive) { _ in
            Task { await SubscriptionManager.shared.debugResetSubscriptionState() }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }
    #endif

    @objc private func splitSwitchChanged(_ sender: UISwitch) {
        NavigationSettings.splitRouteIntoWaypoints = sender.isOn
        waypointCountControl?.isEnabled = sender.isOn
    }

    @objc private func waypointCountChanged(_ sender: UISegmentedControl) {
        NavigationSettings.waypointCount = sender.selectedSegmentIndex == 0 ? 8 : 15
    }

    @objc private func safetyModeChanged(_ sender: UISegmentedControl) {
        guard let mode = AvoidanceSafetyMode(rawValue: sender.selectedSegmentIndex) else {
            return
        }
        NavigationSettings.avoidanceSafetyMode = mode
        onSafetySettingsChanged?()
    }

    @objc private func normalRadiusChanged(_ sender: UITextField) {
        let radius = committedRadius(
            from: sender,
            fallback: NavigationSettings.normalAvoidanceRadiusMeters
        )
        NavigationSettings.normalAvoidanceRadiusMeters = radius
        onSafetySettingsChanged?()
    }

    @objc private func adventureRadiusChanged(_ sender: UITextField) {
        let radius = committedRadius(
            from: sender,
            fallback: NavigationSettings.adventureAvoidanceRadiusMeters
        )
        NavigationSettings.adventureAvoidanceRadiusMeters = radius
        onSafetySettingsChanged?()
    }

    private func makeRadiusField(accessibilityLabel: String) -> UITextField {
        let field = UITextField(frame: CGRect(x: 0, y: 0, width: 78, height: 34))
        field.borderStyle = .roundedRect
        field.textAlignment = .right
        field.keyboardType = .decimalPad
        field.returnKeyType = .done
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.accessibilityLabel = accessibilityLabel
        field.accessibilityHint = "请输入 1 到 1000 米"
        field.inputAccessoryView = makeKeyboardToolbar()
        field.addTarget(
            self,
            action: accessibilityLabel == "普通模式避让半径"
                ? #selector(normalRadiusChanged(_:))
                : #selector(adventureRadiusChanged(_:)),
            for: .editingDidEnd
        )
        return field
    }

    private func committedRadius(from field: UITextField, fallback: Double) -> Double {
        guard let value = Double(field.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""),
              value.isFinite else {
            field.text = NavigationSettings.formattedRadius(fallback)
            return fallback
        }

        let clampedValue = min(
            max(value, NavigationSettings.minimumAvoidanceRadiusMeters),
            NavigationSettings.maximumAvoidanceRadiusMeters
        )
        field.text = NavigationSettings.formattedRadius(clampedValue)
        return clampedValue
    }

    private func makeKeyboardToolbar() -> UIToolbar {
        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        toolbar.items = [
            UIBarButtonItem(
                barButtonSystemItem: .flexibleSpace,
                target: nil,
                action: nil
            ),
            UIBarButtonItem(
                barButtonSystemItem: .done,
                target: self,
                action: #selector(dismissKeyboard)
            )
        ]
        return toolbar
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @objc private func close() {
        view.endEditing(true)
        dismiss(animated: true)
    }
}
