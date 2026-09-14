import UIKit

final class CameraImportViewController: UIViewController, UITextViewDelegate, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate {
    private let database = CameraDatabase.shared
    private let inputPlaceholder = "粘贴 JSON 数据到这里..."

    private var inputTextView: UITextView!
    private var previewButton: UIButton!
    private var importButton: UIButton!
    private var summaryLabel: UILabel!
    private var databaseSearchBar: UISearchBar!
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
        view.backgroundColor = .systemBackground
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
        navigationItem.rightBarButtonItems = [navigationItem.rightBarButtonItem!, exportItem]

        buildInterface()
        reloadSavedCameras()
    }

    private func buildInterface() {
        inputTextView = UITextView()
        inputTextView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        inputTextView.backgroundColor = .secondarySystemBackground
        inputTextView.layer.cornerRadius = 10
        inputTextView.layer.borderColor = UIColor.separator.cgColor
        inputTextView.layer.borderWidth = 0.5
        inputTextView.autocorrectionType = .no
        inputTextView.autocapitalizationType = .none
        inputTextView.delegate = self
        inputTextView.accessibilityIdentifier = "camera-json-input"
        inputTextView.text = inputPlaceholder
        inputTextView.textColor = .placeholderText

        let pasteButton = makeButton(title: "粘贴", action: #selector(pasteFromClipboard))
        pasteButton.setImage(UIImage(systemName: "doc.on.clipboard"), for: .normal)
        pasteButton.accessibilityLabel = "从剪贴板粘贴 JSON"

        previewButton = makeButton(title: "解析预览", action: #selector(preview))
        previewButton.setImage(UIImage(systemName: "doc.text.magnifyingglass"), for: .normal)
        previewButton.backgroundColor = .systemBlue
        previewButton.setTitleColor(.white, for: .normal)

        importButton = makeButton(title: "导入数据库", action: #selector(importParsedData))
        importButton.setImage(UIImage(systemName: "tray.and.arrow.down"), for: .normal)
        importButton.backgroundColor = .systemGreen
        importButton.setTitleColor(.white, for: .normal)
        importButton.isEnabled = false
        importButton.alpha = 0.45

        let actionStack = UIStackView(arrangedSubviews: [pasteButton, previewButton, importButton])
        actionStack.axis = .horizontal
        actionStack.spacing = 8
        actionStack.distribution = .fillEqually

        summaryLabel = UILabel()
        summaryLabel.font = .preferredFont(forTextStyle: .subheadline)
        summaryLabel.textColor = .secondaryLabel
        summaryLabel.numberOfLines = 2
        summaryLabel.text = "支持网络接口 JSON 和本地数据库导出 JSON。请先解析预览，再导入数据库。"

        let inputTitle = sectionTitle("导入摄像头数据")
        let savedTitle = sectionTitle("本地数据库")

        databaseSearchBar = UISearchBar()
        databaseSearchBar.placeholder = "按摄像头名称搜索"
        databaseSearchBar.searchBarStyle = .minimal
        databaseSearchBar.delegate = self
        databaseSearchBar.accessibilityIdentifier = "camera-name-search"

        countLabel = UILabel()
        countLabel.font = .preferredFont(forTextStyle: .subheadline)
        countLabel.textColor = .secondaryLabel

        tableView = UITableView(frame: .zero, style: .plain)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 68
        tableView.tableFooterView = UIView()
        tableView.backgroundColor = .clear
        tableView.accessibilityIdentifier = "camera-saved-list"

        activityIndicator = UIActivityIndicatorView(style: .medium)
        activityIndicator.hidesWhenStopped = true

        let stack = UIStackView(arrangedSubviews: [
            inputTitle,
            inputTextView,
            actionStack,
            summaryLabel,
            savedTitle,
            databaseSearchBar,
            countLabel,
            tableView
        ])
        stack.axis = .vertical
        stack.spacing = 10
        view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            inputTextView.heightAnchor.constraint(equalToConstant: 170),
            actionStack.heightAnchor.constraint(equalToConstant: 42)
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
        return label
    }

    private func makeButton(title: String, action: Selector) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.imagePadding = 6
        configuration.cornerStyle = .medium
        let button = UIButton(configuration: configuration)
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
        guard totalCameraCount > 0 else { return }
        let alert = UIAlertController(
            title: "清空摄像头数据？",
            message: "本地保存的 \(totalCameraCount) 条记录将被删除。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "清空", style: .destructive) { [weak self] _ in
            do {
                try self?.database.deleteAll()
                self?.reloadSavedCameras()
                self?.summaryLabel.text = "已清空本地摄像头数据。"
            } catch {
                self?.showMessage(title: "清空失败", message: error.localizedDescription)
            }
        })
        present(alert, animated: true)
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
        databaseSearchBar?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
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
                        .backgroundColor: UIColor.systemRed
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
                        .backgroundColor: UIColor.systemBlue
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

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        reloadSavedCameras()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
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
        let camera = savedCameras[indexPath.row]
        do {
            try database.delete(sourceID: camera.sourceID)
            savedCameras.remove(at: indexPath.row)
            totalCameraCount = max(0, totalCameraCount - 1)
            tableView.deleteRows(at: [indexPath], with: .automatic)
            updateCountLabel()
        } catch {
            showMessage(title: "删除失败", message: error.localizedDescription)
        }
    }
}
