import CoreLocation
import UIKit

final class PlaceSearchViewController: UIViewController, UITextFieldDelegate, UITableViewDataSource, UITableViewDelegate {
    private let placeSearchService: PlaceSearchService = AMapPlaceSearchService()
    private let cameraDatabase = CameraDatabase.shared
    private let currentLocation: CLLocation?
    private let onSelect: (PlaceSearchResult) -> Void

    private var searchField: UITextField!
    private var tableView: UITableView!
    private var sourceLabel: UILabel!
    private var searchResults: [PlaceSearchResult] = []
    private var history: [PlaceSearchResult] = []
    private var searchWorkItem: DispatchWorkItem?
    private var searchGeneration = 0

    private static let historyKey = "place-search-history"
    private static let maximumHistoryCount = 10

    init(
        currentLocation: CLLocation?,
        onSelect: @escaping (PlaceSearchResult) -> Void
    ) {
        self.currentLocation = currentLocation
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "选择地点"
        view.backgroundColor = .secondarySystemBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "xmark"),
            style: .plain,
            target: self,
            action: #selector(close)
        )
        navigationItem.leftBarButtonItem?.accessibilityLabel = "关闭"
        history = Self.loadHistory()
        buildView()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        searchField.becomeFirstResponder()
    }

    private func buildView() {
        let searchContainer = UIView()
        searchContainer.backgroundColor = .systemBackground
        searchContainer.layer.cornerRadius = 12
        searchContainer.layer.shadowColor = UIColor.black.cgColor
        searchContainer.layer.shadowOpacity = 0.08
        searchContainer.layer.shadowRadius = 6
        searchContainer.layer.shadowOffset = CGSize(width: 0, height: 2)
        view.addSubview(searchContainer)
        searchContainer.translatesAutoresizingMaskIntoConstraints = false

        let searchIcon = UIImageView(image: UIImage(systemName: "magnifyingglass"))
        searchIcon.tintColor = .secondaryLabel
        searchIcon.contentMode = .scaleAspectFit

        searchField = UITextField()
        searchField.placeholder = "搜索地点、道路或摄像头"
        searchField.borderStyle = .none
        searchField.clearButtonMode = .whileEditing
        searchField.returnKeyType = .search
        searchField.autocorrectionType = .no
        searchField.delegate = self
        searchField.addTarget(self, action: #selector(searchTextChanged(_:)), for: .editingChanged)
        searchField.font = .preferredFont(forTextStyle: .body)

        let searchButton = UIButton(type: .system)
        searchButton.setTitle("搜索", for: .normal)
        searchButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        searchButton.setTitleColor(.white, for: .normal)
        searchButton.backgroundColor = .systemBlue
        searchButton.layer.cornerRadius = 9
        searchButton.addTarget(self, action: #selector(commitSearch), for: .touchUpInside)

        let searchRow = UIStackView(arrangedSubviews: [searchIcon, searchField, searchButton])
        searchRow.axis = .horizontal
        searchRow.alignment = .center
        searchRow.spacing = 8
        searchContainer.addSubview(searchRow)
        searchRow.translatesAutoresizingMaskIntoConstraints = false

        let shortcutButton = makeShortcutButton()
        view.addSubview(shortcutButton)
        shortcutButton.translatesAutoresizingMaskIntoConstraints = false

        sourceLabel = UILabel()
        sourceLabel.font = .preferredFont(forTextStyle: .subheadline)
        sourceLabel.numberOfLines = 1
        sourceLabel.text = "最近选择"
        sourceLabel.textColor = .label

        tableView = UITableView(frame: .zero, style: .insetGrouped)
        tableView.backgroundColor = .clear
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 68
        tableView.keyboardDismissMode = .onDrag
        tableView.tableFooterView = UIView()
        view.addSubview(sourceLabel)
        view.addSubview(tableView)
        sourceLabel.translatesAutoresizingMaskIntoConstraints = false
        tableView.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            searchContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            searchContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            searchContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            searchContainer.heightAnchor.constraint(equalToConstant: 52),
            searchRow.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor, constant: 12),
            searchRow.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor, constant: -8),
            searchRow.topAnchor.constraint(equalTo: searchContainer.topAnchor, constant: 7),
            searchRow.bottomAnchor.constraint(equalTo: searchContainer.bottomAnchor, constant: -7),
            searchIcon.widthAnchor.constraint(equalToConstant: 20),
            searchIcon.heightAnchor.constraint(equalToConstant: 20),
            searchButton.widthAnchor.constraint(equalToConstant: 52),
            shortcutButton.topAnchor.constraint(equalTo: searchContainer.bottomAnchor, constant: 14),
            shortcutButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            shortcutButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            shortcutButton.heightAnchor.constraint(equalToConstant: 64),
            sourceLabel.topAnchor.constraint(equalTo: shortcutButton.bottomAnchor, constant: 20),
            sourceLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            sourceLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            tableView.topAnchor.constraint(equalTo: sourceLabel.bottomAnchor, constant: 2),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func makeShortcutButton() -> UIButton {
        let button = UIButton(type: .system)
        let iconView = UIImageView(image: UIImage(systemName: "location.fill"))
        iconView.tintColor = .systemBlue
        iconView.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.12)
        iconView.layer.cornerRadius = 18
        iconView.contentMode = .center
        iconView.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(iconView)

        let titleLabel = UILabel()
        titleLabel.text = "我的位置"
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(titleLabel)

        let detailLabel = UILabel()
        detailLabel.text = currentLocation == nil ? "正在获取当前位置..." : "使用当前定位作为位置"
        detailLabel.font = .preferredFont(forTextStyle: .footnote)
        detailLabel.textColor = .secondaryLabel
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(detailLabel)

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = .tertiaryLabel
        chevron.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(chevron)

        button.backgroundColor = .systemBackground
        button.layer.cornerRadius = 12
        button.layer.borderColor = UIColor.separator.cgColor
        button.layer.borderWidth = 1
        button.addTarget(self, action: #selector(selectCurrentLocation), for: .touchUpInside)
        button.accessibilityLabel = "我的位置"
        button.accessibilityHint = "使用当前定位作为地点"
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 14),
            iconView.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 36),
            iconView.heightAnchor.constraint(equalToConstant: 36),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            titleLabel.topAnchor.constraint(equalTo: button.topAnchor, constant: 12),
            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            chevron.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -16),
            chevron.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -8),
            detailLabel.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -8)
        ])
        return button
    }

    @objc private func close() {
        searchWorkItem?.cancel()
        placeSearchService.cancel()
        dismiss(animated: true)
    }

    @objc private func selectCurrentLocation() {
        guard let currentLocation else {
            sourceLabel.text = "暂时无法获取当前位置"
            return
        }
        let result = PlaceSearchResult(
            id: "current-location",
            name: "我所在的位置",
            address: "当前位置",
            coordinate: currentLocation.coordinate
        )
        saveHistory(result)
        onSelect(result)
        dismiss(animated: true)
    }

    @objc private func commitSearch() {
        searchField.resignFirstResponder()
        searchTextChanged(searchField)
    }

    @objc private func searchTextChanged(_ textField: UITextField) {
        searchWorkItem?.cancel()
        searchGeneration += 1
        let generation = searchGeneration
        let keyword = textField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard !keyword.isEmpty else {
            searchResults.removeAll()
            sourceLabel.text = "最近选择"
            tableView.reloadData()
            return
        }

        sourceLabel.text = "正在查询本地摄像头数据"
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let localResults = (try? self.cameraDatabase.fetchAll(nameContains: keyword))?
                .filter { !$0.isDiscarded }
                .map { camera in
                    PlaceSearchResult(
                        id: "camera:\(camera.sourceID)",
                        name: camera.displayName,
                        address: "本地摄像头 · \(camera.coordinateText)",
                        coordinate: camera.coordinate
                    )
                } ?? []

            if !localResults.isEmpty {
                DispatchQueue.main.async {
                    guard self.searchGeneration == generation else { return }
                    self.searchResults = localResults
                    self.sourceLabel.text = "本地摄像头数据"
                    self.tableView.reloadData()
                }
                return
            }

            self.placeSearchService.search(keyword: keyword, city: "全国") { [weak self] result in
                DispatchQueue.main.async {
                    guard let self, self.searchGeneration == generation else { return }
                    switch result {
                    case .success(let results):
                        self.searchResults = results
                        self.sourceLabel.text = "高德 POI 搜索结果"
                    case .failure:
                        self.searchResults.removeAll()
                        self.sourceLabel.text = "没有找到匹配的位置"
                    }
                    self.tableView.reloadData()
                }
            }
        }
        searchWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: workItem)
    }

    private func saveHistory(_ result: PlaceSearchResult) {
        history.removeAll { $0.id == result.id }
        history.insert(result, at: 0)
        history = Array(history.prefix(Self.maximumHistoryCount))
        let values = history.map {
            [
                "id": $0.id,
                "name": $0.name,
                "address": $0.address,
                "latitude": $0.coordinate.latitude,
                "longitude": $0.coordinate.longitude
            ] as [String: Any]
        }
        UserDefaults.standard.set(values, forKey: Self.historyKey)
    }

    private static func loadHistory() -> [PlaceSearchResult] {
        guard let values = UserDefaults.standard.array(forKey: historyKey) as? [[String: Any]] else {
            return []
        }
        return values.compactMap { value in
            guard let id = value["id"] as? String,
                  let name = value["name"] as? String,
                  let address = value["address"] as? String,
                  let latitude = value["latitude"] as? CLLocationDegrees,
                  let longitude = value["longitude"] as? CLLocationDegrees else {
                return nil
            }
            return PlaceSearchResult(
                id: id,
                name: name,
                address: address,
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            )
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        displayedResults.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.imageView?.image = UIImage(systemName: "mappin.and.ellipse")
        cell.imageView?.tintColor = .systemGray
        let result = displayedResults[indexPath.row]
        cell.textLabel?.text = result.name
        cell.detailTextLabel?.text = result.address
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.detailTextLabel?.textColor = .secondaryLabel
        if isShowingSearchResults {
            cell.accessoryType = .disclosureIndicator
            cell.accessoryView = nil
        } else {
            let historyLabel = UILabel()
            historyLabel.text = "历史记录"
            historyLabel.font = .preferredFont(forTextStyle: .footnote)
            historyLabel.textColor = .systemBlue
            cell.accessoryView = historyLabel
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let result = displayedResults[indexPath.row]
        saveHistory(result)
        onSelect(result)
        dismiss(animated: true)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        commitSearch()
        return true
    }

    private var isShowingSearchResults: Bool {
        !(searchField.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private var displayedResults: [PlaceSearchResult] {
        isShowingSearchResults ? searchResults : history
    }
}
