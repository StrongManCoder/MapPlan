import CoreLocation
import MAMapKit
import UIKit

final class AvoidPointsViewController: UIViewController, MAMapViewDelegate, UITextFieldDelegate, UITableViewDataSource, UITableViewDelegate {
    private enum SearchState {
        case hidden
        case loading
        case results
        case empty
        case failure(String)
    }

    private enum SearchResultSource {
        case localCameras
        case poi

        var title: String {
            switch self {
            case .localCameras:
                return "本地摄像头数据"
            case .poi:
                return "高德 POI 搜索结果"
            }
        }
    }

    private let placeSearchService: PlaceSearchService = AMapPlaceSearchService()
    private let cameraDatabase = CameraDatabase.shared
    private var avoidPoints: [AvoidPoint]
    var onPointsChanged: (([AvoidPoint]) -> Void)?

    private var mapView: MAMapView!
    private var searchPanel: UIView!
    private var searchField: UITextField!
    private var searchSourceLabel: UILabel!
    private var searchSourceHeightConstraint: NSLayoutConstraint!
    private var searchTableView: UITableView!
    private var searchTableHeightConstraint: NSLayoutConstraint!
    private var selectedPointLabel: UILabel!
    private var radiusControl: UISegmentedControl!
    private var addButton: UIButton!
    private var statusLabel: UILabel!
    private var pointsTableView: UITableView!
    private var pointsTableHeightConstraint: NSLayoutConstraint!
    private var activityIndicator: UIActivityIndicatorView!

    private var pendingCoordinate: CLLocationCoordinate2D?
    private var pendingName: String?
    private var pendingAnnotation: MAPointAnnotation?
    private var searchResults: [PlaceSearchResult] = []
    private var searchResultSource: SearchResultSource?
    private var searchState: SearchState = .hidden
    private var searchWorkItem: DispatchWorkItem?
    private var searchGeneration = 0
    private var avoidanceCircles: [MACircle] = []

    private var radiusOptions: [CLLocationDistance] {
        Array(Set([5, 10, 20, 30, 50, 100, NavigationSettings.activeAvoidanceRadiusMeters])).sorted()
    }

    init(avoidPoints: [AvoidPoint]) {
        self.avoidPoints = avoidPoints
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "避让点管理"
        view.backgroundColor = .systemBackground
        AppTheme.applyNavigationBarStyle(to: navigationController?.navigationBar)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: self,
            action: #selector(finish)
        )

        buildMap()
        buildSearchPanel()
        buildBottomPanel()
        setInitialRegion()
        redrawMap()
        refreshPointStatus()
    }

    deinit {
        cancelSearch()
    }

    private func buildMap() {
        mapView = MAMapView(frame: .zero)
        mapView.delegate = self
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.isShowTraffic = true
        mapView.mapType = .standard
        mapView.isRotateEnabled = false
        mapView.isRotateCameraEnabled = false
        mapView.rotationDegree = 0
        mapView.cameraDegree = 0
        view.addSubview(mapView)
        mapView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            mapView.topAnchor.constraint(equalTo: view.topAnchor),
            mapView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func buildSearchPanel() {
        searchPanel = makePanel()
        view.addSubview(searchPanel)
        searchPanel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            searchPanel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            searchPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            searchPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12)
        ])

        let fieldContainer = UIView()
        fieldContainer.backgroundColor = AppTheme.Color.secondarySurface
        fieldContainer.layer.cornerRadius = AppTheme.Metrics.controlRadius
        fieldContainer.translatesAutoresizingMaskIntoConstraints = false
        searchPanel.addSubview(fieldContainer)

        searchField = UITextField()
        searchField.placeholder = "搜索避让地点，例如：人民广场"
        searchField.borderStyle = .none
        searchField.backgroundColor = .clear
        searchField.clearButtonMode = .whileEditing
        searchField.returnKeyType = .search
        searchField.autocorrectionType = .no
        searchField.autocapitalizationType = .none
        searchField.delegate = self
        searchField.accessibilityIdentifier = "avoid-point-search"
        searchField.accessibilityLabel = "搜索避让地点"
        searchField.addTarget(self, action: #selector(searchTextChanged(_:)), for: .editingChanged)
        fieldContainer.addSubview(searchField)
        searchField.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            fieldContainer.topAnchor.constraint(equalTo: searchPanel.topAnchor, constant: 12),
            fieldContainer.leadingAnchor.constraint(equalTo: searchPanel.leadingAnchor, constant: 12),
            fieldContainer.trailingAnchor.constraint(equalTo: searchPanel.trailingAnchor, constant: -12),
            fieldContainer.heightAnchor.constraint(equalToConstant: AppTheme.Metrics.controlHeight),
            searchField.leadingAnchor.constraint(equalTo: fieldContainer.leadingAnchor, constant: 12),
            searchField.trailingAnchor.constraint(equalTo: fieldContainer.trailingAnchor, constant: -12),
            searchField.topAnchor.constraint(equalTo: fieldContainer.topAnchor),
            searchField.bottomAnchor.constraint(equalTo: fieldContainer.bottomAnchor)
        ])

        searchSourceLabel = UILabel()
        searchSourceLabel.font = .preferredFont(forTextStyle: .caption1)
        searchSourceLabel.textColor = .secondaryLabel
        searchSourceLabel.numberOfLines = 1
        searchSourceLabel.isHidden = true
        searchSourceLabel.accessibilityIdentifier = "avoid-point-search-source"
        searchPanel.addSubview(searchSourceLabel)
        searchSourceLabel.translatesAutoresizingMaskIntoConstraints = false
        searchSourceHeightConstraint = searchSourceLabel.heightAnchor.constraint(equalToConstant: 0)

        searchTableView = UITableView(frame: .zero, style: .plain)
        searchTableView.backgroundColor = .clear
        searchTableView.separatorInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        searchTableView.rowHeight = 58
        searchTableView.keyboardDismissMode = .onDrag
        searchTableView.dataSource = self
        searchTableView.delegate = self
        searchPanel.addSubview(searchTableView)
        searchTableView.translatesAutoresizingMaskIntoConstraints = false
        searchTableHeightConstraint = searchTableView.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            searchSourceLabel.topAnchor.constraint(equalTo: fieldContainer.bottomAnchor, constant: 6),
            searchSourceLabel.leadingAnchor.constraint(equalTo: searchPanel.leadingAnchor, constant: 14),
            searchSourceLabel.trailingAnchor.constraint(equalTo: searchPanel.trailingAnchor, constant: -14),
            searchSourceHeightConstraint,
            searchTableView.topAnchor.constraint(equalTo: searchSourceLabel.bottomAnchor, constant: 4),
            searchTableView.leadingAnchor.constraint(equalTo: searchPanel.leadingAnchor),
            searchTableView.trailingAnchor.constraint(equalTo: searchPanel.trailingAnchor),
            searchTableHeightConstraint,
            searchTableView.bottomAnchor.constraint(equalTo: searchPanel.bottomAnchor, constant: -8)
        ])
    }

    private func buildBottomPanel() {
        let panel = makePanel()
        view.addSubview(panel)
        panel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            panel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])

        selectedPointLabel = makeLabel(text: "请搜索地点或点击地图选择避让点")
        selectedPointLabel.font = AppTheme.scaledBodyFont(weight: .semibold)
        selectedPointLabel.textColor = .secondaryLabel
        selectedPointLabel.numberOfLines = 2

        let radiusTitle = makeLabel(text: "避让半径")
        radiusTitle.font = .preferredFont(forTextStyle: .subheadline)
        radiusTitle.textColor = .secondaryLabel
        radiusTitle.adjustsFontForContentSizeCategory = true
        radiusTitle.setContentHuggingPriority(.required, for: .horizontal)

        radiusControl = UISegmentedControl(
            items: radiusOptions.map {
                "\(NavigationSettings.formattedRadius($0))m"
            }
        )
        radiusControl.selectedSegmentIndex = radiusOptions.firstIndex(
            of: NavigationSettings.activeAvoidanceRadiusMeters
        ) ?? 0
        radiusControl.selectedSegmentTintColor = AppTheme.Color.warning

        let radiusRow = UIStackView(arrangedSubviews: [radiusTitle, radiusControl])
        radiusRow.axis = .horizontal
        radiusRow.spacing = 8
        radiusControl.setContentHuggingPriority(.defaultLow, for: .horizontal)

        addButton = makeButton(title: "添加避让点", action: #selector(addAvoidPoint))
        addButton.setImage(UIImage(systemName: "mappin.and.ellipse"), for: .normal)
        addButton.backgroundColor = AppTheme.Color.warning
        addButton.setTitleColor(.white, for: .normal)
        addButton.tintColor = .white
        addButton.titleLabel?.font = .preferredFont(forTextStyle: .title3)
        addButton.accessibilityLabel = "添加避让点"
        addButton.heightAnchor.constraint(equalToConstant: AppTheme.Metrics.primaryControlHeight).isActive = true

        statusLabel = makeLabel(text: "")
        statusLabel.font = .preferredFont(forTextStyle: .subheadline)
        statusLabel.textColor = .secondaryLabel
        statusLabel.adjustsFontForContentSizeCategory = true

        pointsTableView = UITableView(frame: .zero, style: .plain)
        pointsTableView.backgroundColor = .clear
        pointsTableView.rowHeight = 52
        pointsTableView.dataSource = self
        pointsTableView.delegate = self
        pointsTableView.tableFooterView = UIView()
        pointsTableView.accessibilityLabel = "避让点列表"
        pointsTableHeightConstraint = pointsTableView.heightAnchor.constraint(equalToConstant: 0)

        let stack = UIStackView(arrangedSubviews: [
            selectedPointLabel,
            radiusRow,
            addButton,
            statusLabel,
            pointsTableView
        ])
        stack.axis = .vertical
        stack.spacing = AppTheme.Metrics.spacing
        panel.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: panel.topAnchor, constant: AppTheme.Metrics.panelPadding),
            stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: AppTheme.Metrics.panelPadding),
            stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -AppTheme.Metrics.panelPadding),
            stack.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -AppTheme.Metrics.panelPadding),
            pointsTableHeightConstraint
        ])

        activityIndicator = UIActivityIndicatorView(style: .medium)
        activityIndicator.hidesWhenStopped = true
        view.addSubview(activityIndicator)
        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            activityIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            activityIndicator.centerYAnchor.constraint(equalTo: mapView.centerYAnchor)
        ])
    }

    private func makePanel() -> UIView {
        let panel = AppTheme.makePanel()
        panel.layer.masksToBounds = false
        return panel
    }

    private func makeLabel(text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func makeButton(title: String, action: Selector) -> UIButton {
        let button = PressFeedbackButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        button.layer.cornerRadius = AppTheme.Metrics.controlRadius
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.imageView?.contentMode = .scaleAspectFit
        button.accessibilityTraits = .button
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func setInitialRegion() {
        mapView.centerCoordinate = CLLocationCoordinate2D(latitude: 39.9042, longitude: 116.4074)
        mapView.zoomLevel = 11
    }

    @objc private func searchTextChanged(_ textField: UITextField) {
        cancelSearch()
        pendingCoordinate = nil
        pendingName = nil
        removePendingAnnotation()
        updateSelectedPointLabel()
        searchResultSource = nil
        updateSearchSourceLabel()

        let keyword = textField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !keyword.isEmpty else {
            searchResults.removeAll()
            updateSearchState(.hidden)
            return
        }

        let generation = searchGeneration
        updateSearchState(.loading)
        searchSourceLabel.text = "正在查询本地摄像头数据；无匹配时将搜索高德 POI"
        searchSourceLabel.isHidden = false
        searchSourceHeightConstraint.constant = 22
        activityIndicator.startAnimating()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let localCameras = ((try? self.cameraDatabase.fetchAll(nameContains: keyword)) ?? [])
                    .filter { !$0.isDiscarded }
                let localResults = localCameras.map { camera in
                    PlaceSearchResult(
                        id: "camera:\(camera.sourceID)",
                        name: camera.displayName,
                        address: self.localCameraAddress(camera),
                        coordinate: camera.coordinate
                    )
                }

                DispatchQueue.main.async {
                    guard self.searchGeneration == generation else { return }

                    if !localResults.isEmpty {
                        self.searchResults = localResults
                        self.searchResultSource = .localCameras
                        self.activityIndicator.stopAnimating()
                        self.updateSearchSourceLabel()
                        self.updateSearchState(.results)
                        return
                    }

                    self.searchSourceLabel.text = "本地摄像头无匹配，正在搜索高德 POI"
                    self.searchSourceLabel.isHidden = false
                    self.searchSourceHeightConstraint.constant = 22
                    self.placeSearchService.search(keyword: keyword, city: "全国") { [weak self] result in
                        DispatchQueue.main.async {
                            guard let self, self.searchGeneration == generation else { return }
                            self.activityIndicator.stopAnimating()
                            switch result {
                            case .success(let results):
                                self.searchResults = results
                                self.searchResultSource = .poi
                                self.updateSearchSourceLabel()
                                self.updateSearchState(results.isEmpty ? .empty : .results)
                            case .failure(let error):
                                self.searchResults.removeAll()
                                self.searchResultSource = .poi
                                self.updateSearchSourceLabel()
                                self.updateSearchState(.failure(error.localizedDescription))
                            }
                        }
                    }
                }
            }
        }
        searchWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    private func updateSearchState(_ state: SearchState) {
        searchState = state
        switch state {
        case .hidden:
            searchTableHeightConstraint.constant = 0
            searchSourceLabel.isHidden = true
            searchSourceHeightConstraint.constant = 0
        default:
            searchTableHeightConstraint.constant = 220
        }
        searchTableView.reloadData()
        UIView.animate(withDuration: 0.2) {
            self.view.layoutIfNeeded()
        }
    }

    private func updateSearchSourceLabel() {
        if case .hidden = searchState {
            searchSourceLabel.isHidden = true
            searchSourceHeightConstraint.constant = 0
            return
        }

        switch searchResultSource {
        case .localCameras:
            searchSourceLabel.text = "来源：本地摄像头数据（按名称模糊匹配）"
        case .poi:
            searchSourceLabel.text = "来源：高德 POI 搜索结果（本地无匹配）"
        case nil:
            searchSourceLabel.text = "正在查询本地摄像头数据；无匹配时将搜索高德 POI"
        }
        searchSourceLabel.isHidden = false
        searchSourceHeightConstraint.constant = 22
    }

    private func cancelSearch() {
        searchWorkItem?.cancel()
        searchWorkItem = nil
        searchGeneration += 1
        placeSearchService.cancel()
        activityIndicator?.stopAnimating()
    }

    private func updateSelectedPointLabel() {
        guard let pendingCoordinate else {
            selectedPointLabel.text = "请搜索地点或点击地图选择避让点"
            return
        }

        let name = pendingName ?? "地图选点"
        selectedPointLabel.text = "\(name)\n\(coordinateText(pendingCoordinate))"
    }

    private func coordinateText(_ coordinate: CLLocationCoordinate2D) -> String {
        String(format: "%.6f, %.6f", coordinate.latitude, coordinate.longitude)
    }

    private func localCameraAddress(_ camera: CameraPosition) -> String {
        let status = camera.isDiscarded ? "已废弃" : "正常"
        let region = camera.isInsideSixthRing ? "六环内" : (camera.zone ?? "")
        let regionText = region.isEmpty ? "" : " · \(region)"
        return "本地摄像头 · \(status)\(regionText) · \(camera.coordinateText)"
    }

    private func selectPendingPoint(coordinate: CLLocationCoordinate2D, name: String?) {
        pendingCoordinate = coordinate
        pendingName = name
        addPendingAnnotation()
        updateSelectedPointLabel()
        mapView.setCenter(coordinate, animated: true)
        mapView.zoomLevel = max(mapView.zoomLevel, 14)
        statusLabel.text = "已选择位置，确认半径后点击添加"
    }

    private func addPendingAnnotation() {
        removePendingAnnotation()
        guard let pendingCoordinate else { return }

        let annotation = MAPointAnnotation()
        annotation.coordinate = pendingCoordinate
        annotation.title = "待添加避让点"
        annotation.subtitle = pendingName
        pendingAnnotation = annotation
        mapView.addAnnotation(annotation)
    }

    private func removePendingAnnotation() {
        if let pendingAnnotation {
            mapView.removeAnnotation(pendingAnnotation)
            self.pendingAnnotation = nil
        }
    }

    @objc private func addAvoidPoint() {
        guard let pendingCoordinate else {
            showMessage(title: "还没有选择位置", message: "请先搜索地点并选择结果，或直接点击地图。")
            return
        }
        guard avoidPoints.filter(\.isEnabled).count < AvoidPoint.maximumCount else {
            showMessage(title: "避让点已达上限", message: "路径规划 2.0 最多支持 \(AvoidPoint.maximumCount) 个避让区域。")
            return
        }

        let radius = radiusOptions[radiusControl.selectedSegmentIndex]
        let point = AvoidPoint(
            coordinate: pendingCoordinate,
            radiusMeters: radius,
            name: pendingName
        )
        avoidPoints.append(point)
        self.pendingCoordinate = nil
        pendingName = nil
        searchField.text = nil
        removePendingAnnotation()
        updateSearchState(.hidden)
        pointsTableView.reloadData()
        redrawMap()
        refreshPointStatus()
        onPointsChanged?(avoidPoints)
    }

    private func refreshPointStatus() {
        let enabledCount = avoidPoints.filter(\.isEnabled).count
        statusLabel.text = enabledCount == 0
            ? "已添加 0/\(AvoidPoint.maximumCount) 个启用避让点"
            : "已添加 \(enabledCount)/\(AvoidPoint.maximumCount) 个启用避让点，左滑列表项可删除"
        addButton.isEnabled = enabledCount < AvoidPoint.maximumCount
        addButton.alpha = addButton.isEnabled ? 1 : 0.5

        let visibleRowCount: CGFloat = avoidPoints.isEmpty ? 0 : min(CGFloat(avoidPoints.count), 3)
        pointsTableHeightConstraint.constant = visibleRowCount == 0
            ? 0
            : visibleRowCount * pointsTableView.rowHeight + 8
    }

    private func redrawMap() {
        mapView.removeAnnotations(mapView.annotations)
        if !avoidanceCircles.isEmpty {
            mapView.removeOverlays(avoidanceCircles)
        }

        avoidanceCircles = []
        for (index, point) in avoidPoints.filter(\.isEnabled).enumerated() {
            let annotation = MAPointAnnotation()
            annotation.coordinate = point.coordinate
            annotation.title = "避让点 \(index + 1)"
            annotation.subtitle = point.name
            mapView.addAnnotation(annotation)

            guard let circle = MACircle(center: point.coordinate, radius: point.radiusMeters) else {
                continue
            }
            avoidanceCircles.append(circle)
        }
        mapView.addOverlays(avoidanceCircles)
        addPendingAnnotation()
    }

    @objc private func finish() {
        onPointsChanged?(avoidPoints)
        if let navigationController, navigationController.presentingViewController != nil {
            navigationController.dismiss(animated: true)
        } else {
            navigationController?.popViewController(animated: true)
        }
    }

    func mapView(_ mapView: MAMapView!, didSingleTappedAt coordinate: CLLocationCoordinate2D) {
        view.endEditing(true)
        cancelSearch()
        searchResults.removeAll()
        updateSearchState(.hidden)
        selectPendingPoint(coordinate: coordinate, name: nil)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        if !(textField.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            searchTextChanged(textField)
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if tableView === searchTableView {
            switch searchState {
            case .results:
                return searchResults.count
            case .loading, .empty, .failure:
                return 1
            case .hidden:
                return 0
            }
        }
        return avoidPoints.count
    }

    func tableView(
        _ tableView: UITableView,
        cellForRowAt indexPath: IndexPath
    ) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = .clear
        cell.textLabel?.numberOfLines = 1
        cell.detailTextLabel?.numberOfLines = 1

        if tableView === searchTableView {
            switch searchState {
            case .loading:
                cell.textLabel?.text = "正在搜索..."
                cell.detailTextLabel?.text = nil
            case .empty:
                cell.textLabel?.text = "没有找到匹配的地点"
                cell.detailTextLabel?.text = "请换一个关键词试试"
            case .failure(let message):
                cell.textLabel?.text = "搜索失败"
                cell.detailTextLabel?.text = message
            case .results:
                let result = searchResults[indexPath.row]
                cell.textLabel?.text = result.name
                if let sourceTitle = searchResultSource?.title {
                    cell.detailTextLabel?.text = "\(sourceTitle) · \(result.address)"
                } else {
                    cell.detailTextLabel?.text = result.address
                }
            case .hidden:
                break
            }
            return cell
        }

        let point = avoidPoints[indexPath.row]
        cell.textLabel?.text = point.name ?? "避让点 \(indexPath.row + 1)"
        cell.detailTextLabel?.text = "半径 \(Int(point.radiusMeters))m / \(coordinateText(point.coordinate))"
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if tableView === searchTableView {
            guard case .results = searchState else { return }
            let result = searchResults[indexPath.row]
            searchField.text = result.name
            selectPendingPoint(coordinate: result.coordinate, name: result.name)
            view.endEditing(true)
            updateSearchState(.hidden)
            return
        }

        let point = avoidPoints[indexPath.row]
        selectPendingPoint(coordinate: point.coordinate, name: point.name)
        radiusControl.selectedSegmentIndex = radiusOptions.firstIndex(of: point.radiusMeters)
            ?? radiusOptions.firstIndex(of: NavigationSettings.activeAvoidanceRadiusMeters)
            ?? 0
        tableView.deselectRow(at: indexPath, animated: true)
    }

    func tableView(
        _ tableView: UITableView,
        commit editingStyle: UITableViewCell.EditingStyle,
        forRowAt indexPath: IndexPath
    ) {
        guard tableView === pointsTableView, editingStyle == .delete else { return }
        avoidPoints.remove(at: indexPath.row)
        tableView.deleteRows(at: [indexPath], with: .automatic)
        redrawMap()
        refreshPointStatus()
        onPointsChanged?(avoidPoints)
    }

    func mapView(_ mapView: MAMapView!, viewFor annotation: MAAnnotation!) -> MAAnnotationView! {
        guard let annotation else { return nil }
        let reuseIdentifier = "avoid-point"
        let annotationView = ((mapView.dequeueReusableAnnotationView(withIdentifier: reuseIdentifier) as? MAPinAnnotationView)
            ?? MAPinAnnotationView(annotation: annotation, reuseIdentifier: reuseIdentifier))!
        annotationView.annotation = annotation
        annotationView.canShowCallout = true
        annotationView.pinColor = annotation.title == "待添加避让点" ? .purple : .red
        return annotationView
    }

    func mapView(_ mapView: MAMapView!, rendererFor overlay: MAOverlay!) -> MAOverlayRenderer! {
        guard let overlay = overlay as? MACircle else { return nil }
        let renderer = MACircleRenderer(overlay: overlay)
        renderer?.fillColor = UIColor.systemRed.withAlphaComponent(0.16)
        renderer?.strokeColor = UIColor.systemRed.withAlphaComponent(0.7)
        renderer?.lineWidth = 2
        return renderer
    }

    private func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default))
        present(alert, animated: true)
    }
}
