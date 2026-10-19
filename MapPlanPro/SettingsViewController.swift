import UIKit

final class SettingsViewController: UITableViewController {
    private enum Section: Int, CaseIterable {
        case data
        case safety
        case navigation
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
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let section = Section(rawValue: section) else { return 0 }
        switch section {
        case .data:
            return 1
        case .safety:
            return 3
        case .navigation:
            return 2
        }
    }

    override func tableView(
        _ tableView: UITableView,
        titleForHeaderInSection section: Int
    ) -> String? {
        guard let section = Section(rawValue: section) else { return nil }
        switch section {
        case .data:
            return "数据管理"
        case .safety:
            return "安全模式"
        case .navigation:
            return "高德导航"
        }
    }

    override func tableView(
        _ tableView: UITableView,
        titleForFooterInSection section: Int
    ) -> String? {
        guard let section = Section(rawValue: section) else { return nil }
        switch section {
        case .data:
            return "云端是摄像头主数据；本地导入仅用于备份恢复，正式修改请在管理后台完成。"
        case .safety:
            return "避让半径越大，绕行越远：普通模式更保守，冒险模式更贴近最短路线。半径取值 1–1000 米。"
        case .navigation:
            return "开启拆分途经点后，跳转高德导航会附带路线采样点，用于钉住规划走向。"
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
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == Section.data.rawValue else { return }
        let controller = CameraImportViewController()
        navigationController?.pushViewController(controller, animated: true)
    }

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
