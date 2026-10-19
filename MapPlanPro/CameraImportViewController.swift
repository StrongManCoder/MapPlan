import UIKit

final class CameraImportViewController: UIViewController, UITextViewDelegate, UITextFieldDelegate, UITableViewDataSource, UITableViewDelegate {
    private let database = CameraDatabase.shared
    private let inputPlaceholder = "粘贴 JSON 数据到这里..."

    private var inputTextView: UITextView!
    private var previewButton: UIButton!
    private var importButton: UIButton!
    private var summaryLabel: UILabel!
    private var databaseSearchField: UITextField!
    private var countLabel: UILabel!
    private var tableView: UITableView!
    private var activityIndicator: UIActivityIndicatorView!

    private var parsedResult: CameraJSONImportResult?
    private var savedCameras: [CameraPosition] = []
    private var totalCameraCount = 0
    private var cameraLoadGeneration = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "摄像头数据导入/导出"
        view.backgroundColor = .secondarySystemBackground
        AppTheme.applyNavigationBarStyle(to: navigationController?.navigationBar)
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close,
            target: self,
            action: #selector(close)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "清空",
            style: .plain,
            target: self,
            action: #selector(clearAll)
        )
        let exportItem = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"),
            style: .plain,
            target: self,
            action: #selector(exportDatabaseToClipboard)
        )
        exportItem.accessibilityLabel = "导出摄像头数据并复制"
        let syncItem = UIBarButtonItem(
            image: UIImage(systemName: "arrow.triangle.2.circlepath"),
            style: .plain,
            target: self,
            action: #selector(syncCloudData)
        )
        syncItem.accessibilityLabel = "同步云端摄像头数据"
        navigationItem.rightBarButtonItems = [navigationItem.rightBarButtonItem!, syncItem, exportItem]

        buildInterface()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(cameraDataDidSync),
            name: .cameraDataDidSync,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(cameraSyncDidFail(_:)),
            name: .cameraSyncDidFail,
            object: nil
        )
        reloadSavedCameras()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func buildInterface() {
        view.backgroundColor = .secondarySystemBackground

        inputTextView = UITextView()
        inputTextView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        inputTextView.backgroundColor = AppTheme.Color.secondarySurface
        inputTextView.layer.cornerRadius = AppTheme.Metrics.controlRadius
        inputTextView.layer.borderColor = UIColor.separator.cgColor
        inputTextView.layer.borderWidth = 0.5
        inputTextView.autocorrectionType = .no
        inputTextView.autocapitalizationType = .none
        inputTextView.delegate = self
        inputTextView.accessibilityIdentifier = "camera-json-input"
        inputTextView.accessibilityLabel = "摄像头 JSON 数据输入"
        inputTextView.text = inputPlaceholder
        inputTextView.textColor = .placeholderText

        let pasteButton = makeButton(title: "粘贴", action: #selector(pasteFromClipboard))
        pasteButton.setImage(UIImage(systemName: "doc.on.clipboard"), for: .normal)
        pasteButton.accessibilityLabel = "从剪贴板粘贴 JSON"
        pasteButton.backgroundColor = AppTheme.Color.secondarySurface
        pasteButton.setTitleColor(.secondaryLabel, for: .normal)
        pasteButton.tintColor = .secondaryLabel

        previewButton = makeButton(title: "解析预览", action: #selector(preview))
        previewButton.setImage(UIImage(systemName: "doc.text.magnifyingglass"), for: .normal)
        previewButton.backgroundColor = AppTheme.Color.secondarySurface
        previewButton.setTitleColor(AppTheme.Color.brand, for: .normal)
        previewButton.tintColor = AppTheme.Color.brand

        importButton = makeButton(title: "导入数据库", action: #selector(importParsedData))
        importButton.setImage(UIImage(systemName: "tray.and.arrow.down"), for: .normal)
        importButton.backgroundColor = AppTheme.Color.brand
        importButton.setTitleColor(.white, for: .normal)
        importButton.tintColor = .white
        importButton.isEnabled = false

        let actionStack = UIStackView(arrangedSubviews: [pasteButton, previewButton, importButton])
        actionStack.axis = .horizontal
        actionStack.spacing = 8
        actionStack.distribution = .fillEqually

        summaryLabel = UILabel()
        summaryLabel.font = .preferredFont(forTextStyle: .subheadline)
        summaryLabel.textColor = .secondaryLabel
        summaryLabel.numberOfLines = 0
        summaryLabel.adjustsFontForContentSizeCategory = true
        summaryLabel.text = "本地导入仅用于备份恢复，不会上传云端。正式数据请在管理后台维护。"

        let importPanel = AppTheme.makePanel()
        let importStack = UIStackView(arrangedSubviews: [
            sectionTitle("导入摄像头数据"),
            inputTextView,
            actionStack,
            summaryLabel
        ])
        importStack.axis = .vertical
        importStack.spacing = AppTheme.Metrics.spacing
        importPanel.addSubview(importStack)
        importStack.translatesAutoresizingMaskIntoConstraints = false

        databaseSearchField = UITextField()
        databaseSearchField.placeholder = "按摄像头名称搜索"
        databaseSearchField.borderStyle = .none
        databaseSearchField.clearButtonMode = .whileEditing
        databaseSearchField.returnKeyType = .search
        databaseSearchField.autocorrectionType = .no
        databaseSearchField.autocapitalizationType = .none
        databaseSearchField.delegate = self
        databaseSearchField.accessibilityIdentifier = "camera-name-search"
        databaseSearchField.accessibilityLabel = "按摄像头名称搜索"
        databaseSearchField.addTarget(self, action: #selector(databaseSearchChanged(_:)), for: .editingChanged)

        let searchContainer = UIView()
        searchContainer.backgroundColor = AppTheme.Color.secondarySurface
        searchContainer.layer.cornerRadius = AppTheme.Metrics.controlRadius
        searchContainer.translatesAutoresizingMaskIntoConstraints = false
        searchContainer.addSubview(databaseSearchField)
        databaseSearchField.translatesAutoresizingMaskIntoConstraints = false

        countLabel = UILabel()
        countLabel.font = .preferredFont(forTextStyle: .subheadline)
        countLabel.textColor = .secondaryLabel
        countLabel.adjustsFontForContentSizeCategory = true

        tableView = UITableView(frame: .zero, style: .plain)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 68
        tableView.tableFooterView = UIView()
        tableView.backgroundColor = .clear
        tableView.keyboardDismissMode = .onDrag
        tableView.accessibilityIdentifier = "camera-saved-list"
        tableView.setContentHuggingPriority(.defaultLow, for: .vertical)
        tableView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        activityIndicator = UIActivityIndicatorView(style: .medium)
        activityIndicator.hidesWhenStopped = true

        let databasePanel = AppTheme.makePanel()
        let databaseStack = UIStackView(arrangedSubviews: [
            sectionTitle("本地数据库"),
            searchContainer,
            countLabel,
            tableView
        ])
        databaseStack.axis = .vertical
        databaseStack.spacing = AppTheme.Metrics.spacing
        databasePanel.addSubview(databaseStack)
        databaseStack.translatesAutoresizingMaskIntoConstraints = false

        let rootStack = UIStackView(arrangedSubviews: [importPanel, databasePanel])
        rootStack.axis = .vertical
        rootStack.spacing = 12
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            rootStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            rootStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            rootStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            importStack.topAnchor.constraint(equalTo: importPanel.topAnchor, constant: AppTheme.Metrics.panelPadding),
            importStack.leadingAnchor.constraint(equalTo: importPanel.leadingAnchor, constant: AppTheme.Metrics.panelPadding),
            importStack.trailingAnchor.constraint(equalTo: importPanel.trailingAnchor, constant: -AppTheme.Metrics.panelPadding),
            importStack.bottomAnchor.constraint(equalTo: importPanel.bottomAnchor, constant: -AppTheme.Metrics.panelPadding),
            inputTextView.heightAnchor.constraint(equalToConstant: 150),
            actionStack.heightAnchor.constraint(equalToConstant: AppTheme.Metrics.controlHeight),
            databaseStack.topAnchor.constraint(equalTo: databasePanel.topAnchor, constant: AppTheme.Metrics.panelPadding),
            databaseStack.leadingAnchor.constraint(equalTo: databasePanel.leadingAnchor, constant: AppTheme.Metrics.panelPadding),
            databaseStack.trailingAnchor.constraint(equalTo: databasePanel.trailingAnchor, constant: -AppTheme.Metrics.panelPadding),
            databaseStack.bottomAnchor.constraint(equalTo: databasePanel.bottomAnchor, constant: -AppTheme.Metrics.panelPadding),
            searchContainer.heightAnchor.constraint(equalToConstant: AppTheme.Metrics.controlHeight),
            databaseSearchField.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor, constant: 12),
            databaseSearchField.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor, constant: -12),
            databaseSearchField.topAnchor.constraint(equalTo: searchContainer.topAnchor),
            databaseSearchField.bottomAnchor.constraint(equalTo: searchContainer.bottomAnchor)
        ])

        view.addSubview(activityIndicator)
        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            activityIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            activityIndicator.centerYAnchor.constraint(equalTo: tableView.centerYAnchor)
        ])
    }

    private func sectionTitle(_ title: String) -> UILabel {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func makeButton(title: String, action: Selector) -> UIButton {
        let button = PressFeedbackButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.layer.cornerRadius = AppTheme.Metrics.controlRadius
        button.imageView?.contentMode = .scaleAspectFit
        button.accessibilityTraits = .button
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    @objc private func pasteFromClipboard() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            showMessage(title: "剪贴板为空", message: "请先复制摄像头 JSON 数据。")
            return
        }
        inputTextView.text = text
        inputTextView.textColor = .label
        parsedResult = nil
        updateImportState()
        summaryLabel.text = "已粘贴数据，请点击“解析预览”。"
    }

    @objc private func preview() {
        view.endEditing(true)
        do {
            let text = inputTextView.text == inputPlaceholder ? "" : (inputTextView.text ?? "")
            let result = try CameraJSONImporter.parse(text)
            parsedResult = result
            summaryLabel.text = """
            数据类型：\(result.format.displayName)
            共 \(result.totalCount) 条，预览有效 \(result.cameras.count) 条，重复 \(result.duplicateCount) 条，无效 \(result.invalidCount) 条
            导入时会自动跳过数据库中已有的 source_id，不会覆盖已有记录。
            """
            updateImportState()
        } catch {
            parsedResult = nil
            updateImportState()
            showMessage(title: "解析失败", message: error.localizedDescription)
        }
    }

    @objc private func importParsedData() {
        guard let parsedResult else {
            showMessage(title: "请先解析", message: "先点击“解析预览”，确认数据有效后再导入。")
            return
        }
        guard !parsedResult.cameras.isEmpty else {
            showMessage(title: "没有可导入数据", message: "当前 JSON 中没有包含有效经纬度的摄像头。")
            return
        }

        setLoading(true)
        let searchText = databaseSearchText
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let statistics = try self.database.importCameras(parsedResult.cameras)
                let cameras = try self.database.fetchAll(nameContains: searchText)
                let totalCount = try self.database.count()
                DispatchQueue.main.async {
                    self.setLoading(false)
                    self.savedCameras = cameras
                    self.totalCameraCount = totalCount
                    self.updateCountLabel()
                    self.tableView.reloadData()
                    self.parsedResult = nil
                    self.updateImportState()
                    self.summaryLabel.text = "导入完成：新增 \(statistics.insertedCount) 条，重复 \(statistics.duplicateCount + parsedResult.duplicateCount) 条，无效 \(parsedResult.invalidCount) 条。"
                }
            } catch {
                DispatchQueue.main.async {
                    self.setLoading(false)
                    self.showMessage(title: "导入失败", message: error.localizedDescription)
                }
            }
        }
    }

    @objc private func clearAll() {
        showAdminMaintenanceMessage()
    }

    @objc private func syncCloudData() {
        guard CameraSyncCoordinator.shared.isConfigured else {
            showMessage(
                title: "尚未配置云端 API",
                message: "请在 Info.plist 的 CameraAPIBaseURL 中填入 Vercel API 地址。"
            )
            return
        }
        setLoading(true)
        summaryLabel.text = "正在同步云端摄像头数据..."
        CameraSyncCoordinator.shared.syncIfConfigured { [weak self] result in
            guard let self else { return }
            self.setLoading(false)
            switch result {
            case .success:
                self.summaryLabel.text = "云端同步完成，已刷新本地缓存。"
                self.reloadSavedCameras()
            case .failure(let error):
                self.summaryLabel.text = "云端同步失败，继续使用本地缓存。"
                self.showMessage(title: "同步失败", message: error.localizedDescription)
            }
        }
    }

    @objc private func exportDatabaseToClipboard() {
        setLoading(true)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let cameras = try self.database.fetchAll()
                let text = try CameraDataTransfer.exportJSON(cameras)
                DispatchQueue.main.async {
                    self.setLoading(false)
                    UIPasteboard.general.string = text
                    self.showMessage(
                        title: "导出成功",
                        message: "已导出并复制 \(cameras.count) 条摄像头数据。该数据是本地数据库导出格式，可在本页面再次粘贴导入。"
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self.setLoading(false)
                    self.showMessage(title: "导出失败", message: error.localizedDescription)
                }
            }
        }
    }

    private func reloadSavedCameras() {
        let keyword = databaseSearchText
        cameraLoadGeneration += 1
        let generation = cameraLoadGeneration

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let cameras = try self.database.fetchAll(nameContains: keyword)
                let totalCount = try self.database.count()
                DispatchQueue.main.async {
                    guard self.cameraLoadGeneration == generation else { return }
                    self.savedCameras = cameras
                    self.totalCameraCount = totalCount
                    self.updateCountLabel()
                    self.tableView?.reloadData()
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.cameraLoadGeneration == generation else { return }
                    self.showMessage(title: "读取失败", message: error.localizedDescription)
                }
            }
        }
    }

    private var databaseSearchText: String {
        databaseSearchField?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    @objc private func databaseSearchChanged(_ textField: UITextField) {
        reloadSavedCameras()
    }

    private func updateCountLabel() {
        let keyword = databaseSearchText
        countLabel?.text = keyword.isEmpty
            ? "已保存 \(totalCameraCount) 个摄像头"
            : "匹配 \(savedCameras.count) 个 / 共 \(totalCameraCount) 个摄像头"
    }

    private func cameraTitle(_ camera: CameraPosition) -> NSAttributedString {
        let title = NSMutableAttributedString(
            string: camera.displayName,
            attributes: [
                .font: UIFont.preferredFont(forTextStyle: .body),
                .foregroundColor: UIColor.label
            ]
        )

        if camera.isDiscarded {
            title.append(
                NSAttributedString(
                    string: "  已废弃",
                    attributes: [
                        .font: UIFont.preferredFont(forTextStyle: .caption1),
                        .foregroundColor: UIColor.white,
                        .backgroundColor: AppTheme.Color.camera
                    ]
                )
            )
        }

        if camera.isInsideSixthRing {
            title.append(
                NSAttributedString(
                    string: "  六环内",
                    attributes: [
                        .font: UIFont.preferredFont(forTextStyle: .caption1),
                        .foregroundColor: UIColor.white,
                        .backgroundColor: AppTheme.Color.brand
                    ]
                )
            )
        }
        return title
    }

    private func updateImportState() {
        let canImport = parsedResult?.cameras.isEmpty == false
        importButton.isEnabled = canImport
        importButton.alpha = canImport ? 1 : 0.45
    }

    private func setLoading(_ loading: Bool) {
        previewButton.isEnabled = !loading
        importButton.isEnabled = !loading && parsedResult?.cameras.isEmpty == false
        navigationItem.rightBarButtonItems?.forEach { $0.isEnabled = !loading }
        loading ? activityIndicator.startAnimating() : activityIndicator.stopAnimating()
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    private func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default))
        present(alert, animated: true)
    }

    private func showAdminMaintenanceMessage() {
        let alert = UIAlertController(
            title: "请在管理后台修改",
            message: "摄像头是云端主数据。删除、废弃、纠偏和批量导入请在管理后台完成，iOS 会在下次同步时更新。",
            preferredStyle: .alert
        )
        if let value = Bundle.main.object(forInfoDictionaryKey: "CameraAdminURL") as? String {
            let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedValue.isEmpty, let url = URL(string: trimmedValue) {
                alert.addAction(UIAlertAction(title: "打开管理后台", style: .default) { _ in
                    UIApplication.shared.open(url)
                })
            }
        }
        alert.addAction(UIAlertAction(title: "知道了", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func cameraDataDidSync() {
        reloadSavedCameras()
        summaryLabel.text = "云端同步完成，已刷新本地缓存。"
    }

    @objc private func cameraSyncDidFail(_ notification: Notification) {
        guard let error = notification.object as? Error else { return }
        summaryLabel.text = "云端同步失败，继续使用本地缓存：\(error.localizedDescription)"
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        if textView.text == inputPlaceholder {
            textView.text = ""
            textView.textColor = .label
        }
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        if textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            textView.text = inputPlaceholder
            textView.textColor = .placeholderText
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        savedCameras.count
    }

    func tableView(
        _ tableView: UITableView,
        cellForRowAt indexPath: IndexPath
    ) -> UITableViewCell {
        let camera = savedCameras[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.attributedText = cameraTitle(camera)
        cell.textLabel?.numberOfLines = 2
        let region = camera.isInsideSixthRing ? "六环内" : (camera.zone ?? "")
        let regionText = region.isEmpty ? "" : "  \(region)"
        cell.detailTextLabel?.text = "\(camera.coordinateText)\(regionText)  \(camera.district ?? "")"
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let camera = savedCameras[indexPath.row]
        let details = [
            camera.displayName,
            camera.coordinateText,
            camera.isDiscarded ? "状态：已废弃" : "状态：正常",
            camera.isInsideSixthRing ? "区域：六环内" : camera.zone.map { "区域：\($0)" },
            camera.direction.map { "方向：\($0)" },
            camera.type.map { "类型：\($0)" },
            camera.district.map { "区域：\($0)" }
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
        showMessage(title: "摄像头信息", message: details)
        tableView.deselectRow(at: indexPath, animated: true)
    }

    func tableView(
        _ tableView: UITableView,
        commit editingStyle: UITableViewCell.EditingStyle,
        forRowAt indexPath: IndexPath
    ) {
        guard editingStyle == .delete else { return }
        showAdminMaintenanceMessage()
    }
}
