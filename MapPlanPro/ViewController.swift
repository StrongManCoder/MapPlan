//
//  ViewController.swift
//  MapPlanPro
//
//  Created by LazyQiang on 2026/9/11.
//

import CoreLocation
import AMapFoundationKit
import MAMapKit
import SnapKit
import UIKit

private final class CameraMapAnnotation: MAPointAnnotation {
    private(set) var camera: CameraPosition

    init(camera: CameraPosition) {
        self.camera = camera
        super.init()
        apply(camera)
    }

    func update(with camera: CameraPosition) {
        self.camera = camera
        apply(camera)
    }

    private func apply(_ camera: CameraPosition) {
        coordinate = camera.coordinate
        title = "摄像头：\(camera.displayName)"
        let region = camera.isInsideSixthRing ? "六环内" : nil
        let status = camera.isDiscarded ? "已废弃" : "正常"
        subtitle = [camera.coordinateText, region, status]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

final class ViewController: UIViewController, MAMapViewDelegate, CLLocationManagerDelegate, UITextFieldDelegate, UITableViewDataSource, UITableViewDelegate {
    private struct CameraVisibleBounds {
        let center: CLLocationCoordinate2D
        let latitudeDelta: Double
        let longitudeDelta: Double
    }

    private enum PlaceField: Equatable {
        case origin
        case destination
    }

    private enum SearchState {
        case hidden
        case loading
        case results
        case empty
        case failure(String)
    }

    private let routeService: DrivingRoutePlanningService = AMapDrivingRouteService()
    private let placeSearchService: PlaceSearchService = AMapPlaceSearchService()
    private let locationManager = CLLocationManager()
    private var mapView: MAMapView!
    private var searchPanel: UIView!
    private var originSearchField: UITextField!
    private var destinationSearchField: UITextField!
    private var searchTableView: UITableView!
    private var searchTableHeightConstraint: Constraint!
    private var summaryLabel: UILabel!
    private var statusLabel: UILabel!
    private var planButton: UIButton!
    private var clearButton: UIButton!
    private var avoidPointsButton: UIButton!
    private var swapButton: UIButton!
    private var locationButton: UIButton!
    private var cameraToggleButton: UIButton!
    private var settingsButton: UIButton!
    private var bottomPanel: UIView!
    private var activityIndicator: UIActivityIndicatorView!
    private var navigateButton: UIButton!

    private var origin: CLLocationCoordinate2D?
    private var destination: CLLocationCoordinate2D?
    private var currentLocation: CLLocation?
    private var originUsesCurrentLocation = true
    private var isOriginFixedForRoute = false
    private var hasCenteredOnCurrentLocation = false
    private var avoidPoints: [AvoidPoint] = []
    private var avoidCircles: [MACircle] = []
    private var cameraAnnotations: [CameraMapAnnotation] = []
    private var cameraAnnotationsByID: [String: CameraMapAnnotation] = [:]
    private weak var currentLocationAnnotationView: HeadingUserLocationView?
    private var showsCameras = true
    private var routePolyline: MAPolyline?
    private var routeArrowPolyline: MAPolyline?
    private var routePath: DrivingPath?
    private var plannedOrigin: CLLocationCoordinate2D?
    private var plannedDestination: CLLocationCoordinate2D?
    private let maximumAutomaticAvoidanceAttempts = 50
    private let maximumRoutePlanningDuration: TimeInterval = 120
    private var routePlanningGeneration = 0
    private var routePlanningTimeoutWorkItem: DispatchWorkItem?
    private var cameraRouteMatchToleranceMeters: CLLocationDistance {
        NavigationSettings.activeAvoidanceRadiusMeters
    }
    private let cameraDisplayZoomThreshold: Double = 12.5
    private let maximumCameraAnnotationsAtLowZoom = 500
    private var activePlaceField: PlaceField = .origin
    private var searchResults: [PlaceSearchResult] = []
    private var searchState: SearchState = .hidden
    private var searchWorkItem: DispatchWorkItem?
    private var searchGeneration = 0
    private var cameraReloadWorkItem: DispatchWorkItem?
    private var cameraReloadGeneration = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "路径规划"
        configureNavigationBar()
        navigationController?.setNavigationBarHidden(false, animated: false)
        view.backgroundColor = .systemBackground
        buildMap()
        buildSearchPanel()
        buildControls()
        buildLocationButton()
        buildCameraToggleButton()
        buildSettingsButton()
        setInitialRegion()
        configureLocationManager()
        reloadCameraAnnotations()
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
        CameraSyncCoordinator.shared.syncIfConfigured()
    }

    deinit {
        routePlanningTimeoutWorkItem?.cancel()
        routeService.cancel()
        cameraReloadWorkItem?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        reloadCameraAnnotations()
        CameraSyncCoordinator.shared.syncIfConfigured()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        reloadCameraAnnotations()
        let key = (Bundle.main.object(forInfoDictionaryKey: "AMapAPIKey") as? String) ?? ""
        if key.isEmpty || key.contains("请在这里") {
            showMessage(title: "需要配置 Key", message: "请在 Info.plist 的 AMapAPIKey 中填入高德 iOS SDK Key。")
        }
    }

    private func configureNavigationBar() {
        guard let navigationBar = navigationController?.navigationBar else { return }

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
        navigationBar.tintColor = AppTheme.Color.brand
        navigationItem.title = "路径规划"
        navigationItem.largeTitleDisplayMode = .never
    }

    private func buildMap() {
        mapView = MAMapView(frame: .zero)
        mapView.delegate = self
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.isShowTraffic = true
        mapView.showsUserLocation = true
        mapView.mapType = .standard
        configureMapInteraction()
        let userLocationRepresentation = MAUserLocationRepresentation()
        userLocationRepresentation.locationDotFillColor = .systemBlue
        userLocationRepresentation.locationDotBgColor = .white
        userLocationRepresentation.showsHeadingIndicator = true
        userLocationRepresentation.enablePulseAnnimation = false
        mapView.headingFilter = 1
        mapView.update(userLocationRepresentation)
        view.addSubview(mapView)
        mapView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    private func buildControls() {
        bottomPanel = makePanel()
        view.addSubview(bottomPanel)
        bottomPanel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(12)
            make.bottom.equalTo(view.safeAreaLayoutGuide.snp.bottom).inset(12)
        }

        statusLabel = makeLabel(text: "请输入或选择起点和终点")
        statusLabel.textColor = .secondaryLabel
        statusLabel.font = .preferredFont(forTextStyle: .subheadline)
        statusLabel.numberOfLines = 2

        summaryLabel = makeLabel(text: "距离 --    耗时 --    收费 --")
        summaryLabel.font = UIFontMetrics(forTextStyle: .body).scaledFont(
            for: UIFont.systemFont(ofSize: 15, weight: .semibold)
        )
        summaryLabel.adjustsFontForContentSizeCategory = true
        summaryLabel.numberOfLines = 2

        planButton = makeButton(title: "开始规划", action: #selector(planRoute))
        planButton.setImage(UIImage(systemName: "point.topleft.down.curvedto.point.bottomright.up"), for: .normal)
        planButton.backgroundColor = AppTheme.Color.brand
        planButton.setTitleColor(.white, for: .normal)
        planButton.tintColor = .white
        planButton.titleLabel?.font = .preferredFont(forTextStyle: .title3)
        planButton.accessibilityLabel = "开始规划路线"

        navigateButton = makeButton(title: "高德导航", action: #selector(openAMapNavigation))
        navigateButton.setImage(UIImage(systemName: "arrow.triangle.turn.up.right.diamond.fill"), for: .normal)
        navigateButton.backgroundColor = AppTheme.Color.navigation
        navigateButton.setTitleColor(.white, for: .normal)
        navigateButton.tintColor = .white
        navigateButton.titleLabel?.font = .preferredFont(forTextStyle: .title3)
        navigateButton.accessibilityLabel = "打开高德导航"
        navigateButton.isHidden = true

        clearButton = makeButton(title: "清除", action: #selector(clearAll))
        clearButton.setImage(UIImage(systemName: "xmark.circle"), for: .normal)
        clearButton.backgroundColor = AppTheme.Color.secondarySurface
        clearButton.setTitleColor(.secondaryLabel, for: .normal)
        clearButton.tintColor = .secondaryLabel
        clearButton.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)

        avoidPointsButton = makeButton(title: "避让点", action: #selector(openAvoidPoints))
        avoidPointsButton.setImage(UIImage(systemName: "mappin.and.ellipse"), for: .normal)
        avoidPointsButton.backgroundColor = AppTheme.Color.secondarySurface
        avoidPointsButton.setTitleColor(.secondaryLabel, for: .normal)
        avoidPointsButton.tintColor = AppTheme.Color.warning
        avoidPointsButton.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)

        activityIndicator = UIActivityIndicatorView(style: .medium)
        activityIndicator.hidesWhenStopped = true

        let utilityButtonStack = UIStackView(arrangedSubviews: [
            avoidPointsButton,
            clearButton
        ])
        utilityButtonStack.axis = .horizontal
        utilityButtonStack.spacing = 8
        utilityButtonStack.distribution = .fillEqually

        let primaryButtonStack = UIStackView(arrangedSubviews: [
            planButton,
            navigateButton
        ])
        primaryButtonStack.axis = .horizontal
        primaryButtonStack.spacing = 8
        primaryButtonStack.distribution = .fillEqually

        let buttonStack = UIStackView(arrangedSubviews: [
            primaryButtonStack,
            utilityButtonStack
        ])
        buttonStack.axis = .vertical
        buttonStack.spacing = 8

        let bottomStack = UIStackView(arrangedSubviews: [
            statusLabel,
            summaryLabel,
            buttonStack,
            activityIndicator
        ])
        bottomStack.axis = .vertical
        bottomStack.spacing = AppTheme.Metrics.spacing
        bottomPanel.addSubview(bottomStack)
        bottomStack.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(AppTheme.Metrics.panelPadding)
        }
        primaryButtonStack.snp.makeConstraints { make in
            make.height.equalTo(AppTheme.Metrics.primaryControlHeight)
        }
        utilityButtonStack.snp.makeConstraints { make in
            make.height.equalTo(AppTheme.Metrics.controlHeight)
        }
    }

    private func buildLocationButton() {
        locationButton = UIButton(type: .system)
        locationButton.setImage(UIImage(systemName: "location.fill"), for: .normal)
        locationButton.tintColor = AppTheme.Color.brand
        locationButton.backgroundColor = AppTheme.Color.panel
        locationButton.layer.cornerRadius = 22
        locationButton.layer.shadowColor = UIColor.black.cgColor
        locationButton.layer.shadowOpacity = 0.16
        locationButton.layer.shadowRadius = 6
        locationButton.layer.shadowOffset = CGSize(width: 0, height: 2)
        locationButton.accessibilityLabel = "回到当前位置"
        locationButton.accessibilityHint = "将地图中心移动到当前定位"
        locationButton.addTarget(self, action: #selector(centerOnCurrentLocation), for: .touchUpInside)
        view.addSubview(locationButton)
        locationButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(16)
            make.bottom.equalTo(bottomPanel.snp.top).offset(-12)
            make.size.equalTo(44)
        }
    }

    private func buildCameraToggleButton() {
        cameraToggleButton = UIButton(type: .system)
        cameraToggleButton.setImage(UIImage(systemName: "camera.fill"), for: .normal)
        cameraToggleButton.tintColor = AppTheme.Color.camera
        cameraToggleButton.backgroundColor = AppTheme.Color.panel
        cameraToggleButton.layer.cornerRadius = 22
        cameraToggleButton.layer.shadowColor = UIColor.black.cgColor
        cameraToggleButton.layer.shadowOpacity = 0.16
        cameraToggleButton.layer.shadowRadius = 6
        cameraToggleButton.layer.shadowOffset = CGSize(width: 0, height: 2)
        cameraToggleButton.accessibilityLabel = "显示摄像头"
        cameraToggleButton.addTarget(self, action: #selector(toggleCameraAnnotations), for: .touchUpInside)
        view.addSubview(cameraToggleButton)
        cameraToggleButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(16)
            make.bottom.equalTo(locationButton.snp.top).offset(-10)
            make.size.equalTo(44)
        }
    }

    private func buildSettingsButton() {
        settingsButton = UIButton(type: .system)
        settingsButton.setImage(UIImage(systemName: "slider.horizontal.3"), for: .normal)
        settingsButton.tintColor = .label
        settingsButton.backgroundColor = AppTheme.Color.panel
        settingsButton.layer.cornerRadius = 22
        settingsButton.layer.shadowColor = UIColor.black.cgColor
        settingsButton.layer.shadowOpacity = 0.14
        settingsButton.layer.shadowRadius = 8
        settingsButton.layer.shadowOffset = CGSize(width: 0, height: 2)
        settingsButton.accessibilityLabel = "设置"
        settingsButton.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        view.addSubview(settingsButton)
        settingsButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(16)
            make.bottom.equalTo(cameraToggleButton.snp.top).offset(-10)
            make.size.equalTo(44)
        }
    }

    private func buildSearchPanel() {
        searchPanel = makeSearchPanel()
        view.addSubview(searchPanel)
        searchPanel.snp.makeConstraints { make in
            make.top.equalTo(view.safeAreaLayoutGuide.snp.top).offset(14)
            make.leading.equalToSuperview().inset(10)
            make.trailing.equalToSuperview().inset(16)
        }

        originSearchField = makePlaceSearchField(
            placeholder: "搜索起点，例如：天安门",
            identifier: "origin-search"
        )
        originSearchField.text = "我所在的位置"
        originSearchField.textColor = .label
        destinationSearchField = makePlaceSearchField(
            placeholder: "搜索终点，例如：故宫",
            identifier: "destination-search"
        )

        let originRow = makePlaceSearchRow(
            title: "起点",
            field: originSearchField,
            markerColor: AppTheme.Color.brand,
            markerStyle: .circle
        )
        let divider = makeSearchDivider()
        let destinationRow = makePlaceSearchRow(
            title: "终点",
            field: destinationSearchField,
            markerColor: AppTheme.Color.navigation,
            markerStyle: .square
        )

        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 0
        rows.addArrangedSubview(originRow)
        rows.addArrangedSubview(divider)
        rows.addArrangedSubview(destinationRow)
        divider.snp.makeConstraints { make in
            make.height.equalTo(1)
            make.leading.equalToSuperview().offset(36)
            make.trailing.equalToSuperview()
        }

        swapButton = UIButton(type: .system)
        swapButton.setImage(UIImage(systemName: "arrow.up.arrow.down"), for: .normal)
        swapButton.tintColor = AppTheme.Color.navigation
        swapButton.backgroundColor = AppTheme.Color.routeActionSurface
        swapButton.layer.cornerRadius = 20
        swapButton.accessibilityLabel = "交换起点和终点"
        swapButton.accessibilityHint = "交换当前起点和终点"
        swapButton.addTarget(self, action: #selector(swapOriginAndDestination), for: .touchUpInside)

        let searchContent = UIStackView(arrangedSubviews: [rows, swapButton])
        searchContent.axis = .horizontal
        searchContent.alignment = .center
        searchContent.spacing = 12
        searchPanel.addSubview(searchContent)
        searchContent.snp.makeConstraints { make in
            make.top.equalToSuperview().inset(10)
            make.leading.equalToSuperview()
            make.trailing.equalToSuperview().inset(14)
        }

        searchTableView = UITableView(frame: .zero, style: .plain)
        searchTableView.backgroundColor = .clear
        searchTableView.separatorInset = UIEdgeInsets(top: 0, left: 56, bottom: 0, right: 12)
        searchTableView.rowHeight = 58
        searchTableView.keyboardDismissMode = .onDrag
        searchTableView.dataSource = self
        searchTableView.delegate = self
        searchPanel.addSubview(searchTableView)
        searchTableView.snp.makeConstraints { make in
            make.top.equalTo(searchContent.snp.bottom).offset(6)
            make.leading.trailing.equalToSuperview()
            make.bottom.equalToSuperview().inset(8)
            self.searchTableHeightConstraint = make.height.equalTo(0).constraint
        }
        swapButton.snp.makeConstraints { make in
            make.size.equalTo(40)
        }
        originSearchField.snp.makeConstraints { make in
            make.height.equalTo(28)
        }
        destinationSearchField.snp.makeConstraints { make in
            make.height.equalTo(28)
        }
    }

    private enum PlaceMarkerStyle {
        case circle
        case square
    }

    private func makePlaceSearchRow(
        title: String,
        field: UITextField,
        markerColor: UIColor,
        markerStyle: PlaceMarkerStyle
    ) -> UIView {
        let markerContainer = UIView()
        markerContainer.snp.makeConstraints { make in
            make.width.equalTo(24)
        }

        let markerView = UIView()
        markerView.backgroundColor = markerColor
        markerView.layer.cornerRadius = markerStyle == .circle ? 11 : 4
        markerContainer.addSubview(markerView)
        markerView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(22)
        }

        let label = makeLabel(text: title)
        label.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
            for: UIFont.systemFont(ofSize: 13)
        )
        label.textColor = .tertiaryLabel
        label.adjustsFontForContentSizeCategory = true
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)

        let content = UIStackView(arrangedSubviews: [label, field])
        content.axis = .vertical
        content.spacing = 0

        let row = UIStackView(arrangedSubviews: [markerContainer, content])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.snp.makeConstraints { make in
            make.height.equalTo(56)
        }
        return row
    }

    private func makeSearchDivider() -> UIView {
        let divider = UIView()
        divider.backgroundColor = UIColor.separator.withAlphaComponent(0.14)
        return divider
    }

    private func makePlaceSearchField(placeholder: String, identifier: String) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.font = UIFontMetrics(forTextStyle: .body).scaledFont(
            for: UIFont.systemFont(ofSize: 17, weight: .semibold)
        )
        field.adjustsFontForContentSizeCategory = true
        field.delegate = self
        field.accessibilityIdentifier = identifier
        return field
    }

    private func makeSearchPanel() -> UIView {
        let panel = UIView()
        panel.backgroundColor = AppTheme.Color.panel
        panel.layer.cornerRadius = 14
        panel.layer.masksToBounds = true
        return panel
    }

    private func makePanel() -> UIView {
        let panel = UIView()
        panel.backgroundColor = AppTheme.Color.panel
        panel.layer.cornerRadius = AppTheme.Metrics.panelRadius
        panel.layer.shadowColor = UIColor.black.cgColor
        panel.layer.shadowOpacity = 0.14
        panel.layer.shadowRadius = 10
        panel.layer.shadowOffset = CGSize(width: 0, height: 2)
        return panel
    }

    private func makeLabel(text: String) -> UILabel {
        let label = UILabel()
        label.text = text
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
        mapView.rotationDegree = 0
        mapView.cameraDegree = 0
        mapView.centerCoordinate = CLLocationCoordinate2D(latitude: 39.9042, longitude: 116.4074)
        mapView.zoomLevel = 11
    }

    private func configureMapInteraction() {
        mapView.isZoomEnabled = true
        mapView.isScrollEnabled = true
        mapView.isRotateEnabled = false
        mapView.isRotateCameraEnabled = false
        mapView.rotationDegree = 0
        mapView.cameraDegree = 0
    }

    private func configureLocationManager() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 10

        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            locationManager.startUpdatingLocation()
            statusLabel.text = "正在获取当前位置..."
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
            statusLabel.text = "请允许定位，当前位置将作为起点"
        case .denied, .restricted:
            statusLabel.text = "定位不可用，请搜索起点"
        @unknown default:
            statusLabel.text = "请搜索起点"
        }
    }

    @objc private func swapOriginAndDestination() {
        guard origin != nil || destination != nil else {
            showMessage(title: "暂无起终点", message: "请先设置起点或终点。")
            return
        }

        swap(&origin, &destination)
        originUsesCurrentLocation = false
        let originText = originSearchField.text
        originSearchField.text = destinationSearchField.text
        destinationSearchField.text = originText

        resetAvoidancePointsForEndpointChange()
        statusLabel.text = origin == nil
            ? "起点为空，请搜索起点"
            : "起终点已交换，旧避让点已清空"
    }

    @objc private func openAvoidPoints() {
        view.endEditing(true)
        cancelPlaceSearch()
        updateSearchState(.hidden)

        let controller = AvoidPointsViewController(avoidPoints: avoidPoints)
        controller.onPointsChanged = { [weak self] points in
            guard let self else { return }
            self.isOriginFixedForRoute = false
            self.invalidateRoutePlanning()
            self.avoidPoints = points
            self.redrawAvoidanceOverlays()
            self.redrawPointAnnotations()
            self.clearRouteOverlay()
            self.summaryLabel.text = "距离 --    耗时 --    收费 --"
            self.statusLabel.text = "已配置 \(points.filter(\.isEnabled).count)/\(AvoidPoint.maximumCount) 个启用避让点，可开始规划"
        }
        let navigationController = UINavigationController(rootViewController: controller)
        navigationController.modalPresentationStyle = .pageSheet
        present(navigationController, animated: true)
    }

    @objc private func openCameraImport() {
        view.endEditing(true)
        cancelPlaceSearch()
        updateSearchState(.hidden)

        let controller = CameraImportViewController()
        let navigationController = UINavigationController(rootViewController: controller)
        navigationController.modalPresentationStyle = .pageSheet
        present(navigationController, animated: true)
    }

    @objc private func openSettings() {
        let controller = SettingsViewController(style: .insetGrouped)
        controller.onSafetySettingsChanged = { [weak self] in
            guard let self else { return }
            self.isOriginFixedForRoute = false
            self.invalidateRoutePlanning()
            let didUpdatePoints = applyAutomaticAvoidanceRadius()
            if didUpdatePoints {
                redrawAvoidanceOverlays()
                redrawPointAnnotations()
            }
            clearRouteOverlay()
            summaryLabel.text = "距离 --    耗时 --    收费 --"
            statusLabel.text = "安全模式设置已更新，可重新规划"
        }
        let navigationController = UINavigationController(rootViewController: controller)
        navigationController.modalPresentationStyle = .pageSheet
        present(navigationController, animated: true)
    }

    @objc private func toggleCameraAnnotations() {
        showsCameras.toggle()
        if showsCameras {
            reloadCameraAnnotations()
        } else {
            removeAllCameraAnnotations()
        }
        cameraToggleButton.tintColor = showsCameras ? AppTheme.Color.camera : .secondaryLabel
        cameraToggleButton.accessibilityLabel = showsCameras ? "隐藏摄像头" : "显示摄像头"
        statusLabel.text = showsCameras ? "已显示地图范围内的摄像头" : "已隐藏摄像头标注"
    }

    private func reloadCameraAnnotations() {
        guard isViewLoaded, showsCameras else { return }
        guard let visibleBounds = cameraVisibleCoordinateBounds() else { return }
        let bounds = CameraVisibleBounds(
            center: visibleBounds.center,
            latitudeDelta: visibleBounds.latitudeDelta,
            longitudeDelta: visibleBounds.longitudeDelta
        )
        cameraReloadWorkItem?.cancel()
        cameraReloadGeneration += 1
        let generation = cameraReloadGeneration
        let cameraQueryLimit = mapView.zoomLevel < cameraDisplayZoomThreshold
            ? maximumCameraAnnotationsAtLowZoom
            : nil
        let queryLatitudeDelta = min(abs(bounds.latitudeDelta) * 1.25, 80)
        let queryLongitudeDelta = min(abs(bounds.longitudeDelta) * 1.25, 180)
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do {
                let cameras = try CameraDatabase.shared.fetchAllNear(
                    latitude: bounds.center.latitude,
                    longitude: bounds.center.longitude,
                    latitudeDelta: queryLatitudeDelta,
                    longitudeDelta: queryLongitudeDelta,
                    includeDiscarded: true,
                    limit: cameraQueryLimit
                )
                DispatchQueue.main.async {
                    guard self.cameraReloadGeneration == generation, self.showsCameras else {
                        return
                    }
                    self.redrawCameraAnnotations(providedCameras: cameras)
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.cameraReloadGeneration == generation else {
                        return
                    }
                    self.statusLabel.text = "摄像头数据读取失败：\(error.localizedDescription)"
                }
            }
        }
        cameraReloadWorkItem = workItem
        DispatchQueue.global(qos: .userInitiated)
            .asyncAfter(deadline: .now() + 0.28, execute: workItem)
    }

    private func redrawCameraAnnotations(providedCameras: [CameraPosition]? = nil) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.redrawCameraAnnotations(providedCameras: providedCameras)
            }
            return
        }

        guard let providedCameras else {
            reloadCameraAnnotations()
            return
        }
        guard showsCameras else {
            removeAllCameraAnnotations()
            return
        }

        let uniqueCameras = Dictionary(
            providedCameras.map { ($0.sourceID, $0) },
            uniquingKeysWith: { _, latest in latest }
        ).values
        let incomingCameras = Array(uniqueCameras)
        let incomingIDs = Set(incomingCameras.map(\.sourceID))
        let idsToRemove = cameraAnnotationsByID.keys.filter { !incomingIDs.contains($0) }
        let annotationsToRemove = idsToRemove.compactMap { cameraAnnotationsByID[$0] }
        for id in idsToRemove {
            cameraAnnotationsByID.removeValue(forKey: id)
        }

        var annotationsToAdd: [CameraMapAnnotation] = []
        for camera in incomingCameras {
            if let annotation = cameraAnnotationsByID[camera.sourceID] {
                annotation.update(with: camera)
                if let annotationView = mapView.view(for: annotation) as? CameraAnnotationView {
                    annotationView.configure(isDiscarded: camera.isDiscarded)
                }
            } else {
                let annotation = CameraMapAnnotation(camera: camera)
                cameraAnnotationsByID[camera.sourceID] = annotation
                annotationsToAdd.append(annotation)
            }
        }

        cameraAnnotations = incomingCameras.compactMap { cameraAnnotationsByID[$0.sourceID] }
        let mapAnnotationIDs = Set(
            mapView.annotations.compactMap { ($0 as? CameraMapAnnotation)?.camera.sourceID }
        )
        let annotationsMissingFromMap = cameraAnnotations.filter {
            !mapAnnotationIDs.contains($0.camera.sourceID)
        }
        if !annotationsToRemove.isEmpty {
            mapView.removeAnnotations(annotationsToRemove)
        }
        let annotationsToInsert = annotationsToAdd + annotationsMissingFromMap.filter { annotation in
            !annotationsToAdd.contains { $0 === annotation }
        }
        if !annotationsToInsert.isEmpty {
            mapView.addAnnotations(annotationsToInsert)
        }
    }

    private func removeAllCameraAnnotations() {
        cameraReloadWorkItem?.cancel()
        cameraReloadWorkItem = nil
        cameraReloadGeneration += 1
        if !cameraAnnotations.isEmpty {
            mapView.removeAnnotations(cameraAnnotations)
        }
        cameraAnnotations.removeAll()
        cameraAnnotationsByID.removeAll()
    }

    private func cameraVisibleCoordinateBounds() -> (
        center: CLLocationCoordinate2D,
        latitudeDelta: Double,
        longitudeDelta: Double
    )? {
        guard mapView.bounds.width > 0, mapView.bounds.height > 0 else {
            let region = mapView.region
            guard region.span.latitudeDelta > 0, region.span.longitudeDelta > 0 else {
                return nil
            }
            return (
                region.center,
                abs(region.span.latitudeDelta) / 2,
                abs(region.span.longitudeDelta) / 2
            )
        }

        let cornerPoints = [
            CGPoint(x: mapView.bounds.minX, y: mapView.bounds.minY),
            CGPoint(x: mapView.bounds.maxX, y: mapView.bounds.minY),
            CGPoint(x: mapView.bounds.minX, y: mapView.bounds.maxY),
            CGPoint(x: mapView.bounds.maxX, y: mapView.bounds.maxY)
        ]
        let cornerCoordinates = cornerPoints.map {
            mapView.convert($0, toCoordinateFrom: mapView)
        }
        let latitudes = cornerCoordinates.map(\.latitude)
        let longitudes = cornerCoordinates.map(\.longitude)
        guard let minLatitude = latitudes.min(),
              let maxLatitude = latitudes.max(),
              let minLongitude = longitudes.min(),
              let maxLongitude = longitudes.max() else {
            return nil
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLatitude + maxLatitude) / 2,
            longitude: (minLongitude + maxLongitude) / 2
        )
        return (
            center,
            (maxLatitude - minLatitude) / 2,
            (maxLongitude - minLongitude) / 2
        )
    }

    func mapView(_ mapView: MAMapView!, regionDidChangeAnimated animated: Bool) {
        if mapView.rotationDegree != 0 || mapView.cameraDegree != 0 {
            mapView.rotationDegree = 0
            mapView.cameraDegree = 0
        }
        reloadCameraAnnotations()
    }

    func mapView(_ mapView: MAMapView!, regionWillChangeAnimated animated: Bool) {
        cameraReloadWorkItem?.cancel()
        cameraReloadWorkItem = nil
        cameraReloadGeneration += 1
    }

    @objc private func placeSearchTextChanged(_ textField: UITextField) {
        let field = placeField(for: textField)
        activePlaceField = field
        if field == .origin {
            originUsesCurrentLocation = false
            originSearchField.textColor = .label
        }
        clearCoordinate(for: field)

        searchWorkItem?.cancel()
        searchGeneration += 1
        let generation = searchGeneration
        let keyword = textField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard !keyword.isEmpty else {
            placeSearchService.cancel()
            searchResults.removeAll()
            updateSearchState(.hidden)
            return
        }

        updateSearchState(.loading)
        statusLabel.text = "正在搜索\(placeFieldTitle(field))"

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.placeSearchService.search(keyword: keyword, city: "全国") { [weak self] result in
                DispatchQueue.main.async {
                    guard let self, self.searchGeneration == generation else { return }
                    switch result {
                    case .success(let results):
                        self.searchResults = results
                        self.updateSearchState(results.isEmpty ? .empty : .results)
                    case .failure(let error):
                        self.searchResults.removeAll()
                        self.updateSearchState(.failure(error.localizedDescription))
                    }
                }
            }
        }
        searchWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    private func openPlaceSearch(for field: PlaceField) {
        view.endEditing(true)
        cancelPlaceSearch()
        updateSearchState(.hidden)
        activePlaceField = field

        let controller = PlaceSearchViewController(
            currentLocation: currentLocation,
            onSelect: { [weak self] result in
                self?.applyPlaceSearchResult(result, to: field)
            }
        )
        let navigationController = UINavigationController(rootViewController: controller)
        navigationController.modalPresentationStyle = .pageSheet
        present(navigationController, animated: true)
    }

    private func applyPlaceSearchResult(
        _ result: PlaceSearchResult,
        to field: PlaceField
    ) {
        let mapCoordinate = result.id == "current-location"
            ? amapCoordinate(from: result.coordinate)
            : result.coordinate
        updateSearchField(for: field, text: result.name)
        switch field {
        case .origin:
            origin = mapCoordinate
            originUsesCurrentLocation = result.id == "current-location"
            originSearchField.textColor = .label
            statusLabel.text = "起点已选择，旧避让点已清空"
        case .destination:
            destination = mapCoordinate
            statusLabel.text = "终点已选择，旧避让点已清空"
        }

        resetAvoidancePointsForEndpointChange()
        addAnnotation(coordinate: mapCoordinate, title: annotationTitle(for: field))
        mapView.setCenter(mapCoordinate, animated: true)
        mapView.zoomLevel = max(mapView.zoomLevel, 13)
    }

    private func placeField(for textField: UITextField) -> PlaceField {
        textField === destinationSearchField ? .destination : .origin
    }

    private func placeFieldTitle(_ field: PlaceField) -> String {
        switch field {
        case .origin:
            return "起点"
        case .destination:
            return "终点"
        }
    }

    private func clearCoordinate(for field: PlaceField) {
        resetAvoidancePointsForEndpointChange()
        switch field {
        case .origin:
            origin = nil
            removeAnnotation(title: "起点")
        case .destination:
            destination = nil
            removeAnnotation(title: "终点")
        }
    }

    private func updateSearchState(_ state: SearchState) {
        searchState = state
        let shouldShow = {
            switch state {
            case .hidden:
                return false
            default:
                return true
            }
        }()
        searchTableHeightConstraint.update(offset: shouldShow ? 220 : 0)
        searchTableView.reloadData()
        UIView.animate(withDuration: 0.2) {
            self.view.layoutIfNeeded()
        }
    }

    private func cancelPlaceSearch() {
        searchWorkItem?.cancel()
        searchWorkItem = nil
        searchGeneration += 1
        placeSearchService.cancel()
    }

    private func removeAnnotation(title: String) {
        let annotations = mapView.annotations.filter { annotation in
            (annotation as? MAAnnotation)?.title == title
        }
        if !annotations.isEmpty {
            mapView.removeAnnotations(annotations)
        }
    }

    @objc private func planRoute() {
        invalidateRoutePlanning()
        isOriginFixedForRoute = false
        let generation = routePlanningGeneration
        clearRouteOverlay()
        summaryLabel.text = "距离 --    耗时 --    收费 --"

        guard origin != nil, destination != nil else {
            showMessage(title: "还缺少位置", message: "请先分别设置起点和终点。")
            return
        }

        // Freeze the coordinate used by this plan while the route and any
        // automatic camera-avoidance retries are being calculated.
        isOriginFixedForRoute = true
        let deadline = Date().addingTimeInterval(maximumRoutePlanningDuration)
        scheduleRoutePlanningTimeout(for: generation, deadline: deadline)
        requestRoutePlanning(
            automaticAvoidanceAttempt: 0,
            generation: generation,
            deadline: deadline
        )
    }

    private func requestRoutePlanning(
        automaticAvoidanceAttempt: Int,
        generation: Int,
        deadline: Date
    ) {
        guard isCurrentRoutePlanning(generation) else { return }
        navigateButton.isHidden = true

        guard let origin, let destination else {
            isOriginFixedForRoute = false
            finishRoutePlanning(generation)
            showMessage(title: "还缺少位置", message: "请先分别设置起点和终点。")
            return
        }

        guard Date() < deadline else {
            failRoutePlanning(
                generation: generation,
                title: "路线规划超时",
                message: "在 \(Int(maximumRoutePlanningDuration)) 秒内未能避开路线上的摄像头，请调整起终点或避让点后重试。"
            )
            return
        }

        let didUpdateAutomaticPoints = applyAutomaticAvoidanceRadius()
        if didUpdateAutomaticPoints {
            redrawAvoidanceOverlays()
            redrawPointAnnotations()
        }

        let enabledAvoidPoints = avoidPoints.filter(\.isEnabled)
        let conflicts = enabledAvoidPoints.filter {
            distance(from: origin, to: $0.coordinate) <= $0.radiusMeters ||
            distance(from: destination, to: $0.coordinate) <= $0.radiusMeters
        }
        if !conflicts.isEmpty {
            isOriginFixedForRoute = false
            finishRoutePlanning(generation)
            showMessage(
                title: "位置落入避让区",
                message: "起点或终点位于避让半径内，请调整位置后再规划。"
            )
            return
        }

        setLoading(true)
        statusLabel.text = automaticAvoidanceAttempt == 0
            ? "正在规划，已提交 \(enabledAvoidPoints.count) 个避让点"
            : "正在重新规划，自动避让第 \(automaticAvoidanceAttempt)/\(maximumAutomaticAvoidanceAttempts) 次"
        routeService.calculate(
            origin: origin,
            destination: destination,
            avoidPoints: enabledAvoidPoints,
            strategy: 32
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                guard self.isCurrentRoutePlanning(generation) else { return }
                switch result {
                case .success(let route):
                    self.findCamerasIntersecting(
                        route: route,
                        toleranceMeters: self.cameraRouteMatchToleranceMeters
                    ) { [weak self] cameraResult in
                        guard let self, self.isCurrentRoutePlanning(generation) else { return }
                        switch cameraResult {
                        case .success(let cameras):
                            self.handleAutomaticCameraAvoidance(
                                route: route,
                                origin: origin,
                                destination: destination,
                                cameras: cameras,
                                automaticAvoidanceAttempt: automaticAvoidanceAttempt,
                                generation: generation,
                                deadline: deadline
                            )
                        case .failure(let error):
                            self.failRoutePlanning(
                                generation: generation,
                                title: "摄像头检测失败",
                                message: error.localizedDescription
                            )
                        }
                    }
                case .failure(let error):
                    self.failRoutePlanning(
                        generation: generation,
                        title: "规划失败",
                        message: error.localizedDescription
                    )
                }
            }
        }
    }

    private func handleAutomaticCameraAvoidance(
        route: DrivingRouteResult,
        origin: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D,
        cameras: [CameraPosition],
        automaticAvoidanceAttempt: Int,
        generation: Int,
        deadline: Date
    ) {
        guard isCurrentRoutePlanning(generation) else { return }
        guard !cameras.isEmpty else {
            guard render(route: route, origin: origin, destination: destination) else {
                isOriginFixedForRoute = false
                finishRoutePlanning(generation)
                return
            }
            finishRoutePlanning(generation)
            navigateButton.isHidden = false
            statusLabel.text = automaticAvoidanceAttempt == 0
                ? "路线已规划完成，默认路线未经过摄像头"
                : "已完成自动避让，路线规划成功"
            return
        }

        if automaticAvoidanceAttempt == 0 {
            guard SubscriptionManager.shared.canPerformAutomaticAvoidance else {
                // The route through the cameras is still offered for navigation, but only if it could be drawn.
                guard render(route: route, origin: origin, destination: destination) else {
                    isOriginFixedForRoute = false
                    finishRoutePlanning(generation)
                    return
                }
                finishRoutePlanning(generation)
                navigateButton.isHidden = false
                let isTrialEligible = (SubscriptionManager.shared.firstFreeTrialEligiblePlan != nil)
                statusLabel.text = isTrialEligible
                    ? "路线途经 \(cameras.count) 个摄像头（可免费试用 3 天自动避让）"
                    : "检测到路线途经 \(cameras.count) 个摄像头（开通 Pro 自动避让）"
                let reasonText = isTrialEligible
                    ? "当前路线途经 \(cameras.count) 个摄像头，今日限免次数已用完。立即 0 元开启 3 天免费试用，解锁无限次全自动避让重算！"
                    : "当前路线途经 \(cameras.count) 个摄像头，今日免费自动避让次数已用完。开通 Pro 立即解锁无限次全自动避让重算！"
                presentSubscriptionPaywall(reason: reasonText)
                return
            }
            SubscriptionManager.shared.consumeFreeAutoAvoidanceIfNeeded()
        }

        guard automaticAvoidanceAttempt < maximumAutomaticAvoidanceAttempts else {
            let radiusText = NavigationSettings.formattedRadius(cameraRouteMatchToleranceMeters)
            failRoutePlanning(
                generation: generation,
                title: "路线已无法避开摄像头",
                message: "已重新规划 \(maximumAutomaticAvoidanceAttempts) 次，首选路线仍有 \(cameras.count) 个摄像头位于路线 \(radiusText) 米范围内。"
            )
            return
        }

        let activeRadius = NavigationSettings.activeAvoidanceRadiusMeters
        var newCameras: [CameraPosition] = []
        for camera in cameras {
            let alreadyCovered = avoidPoints.contains { avoidPoint in
                avoidPoint.isEnabled &&
                distance(from: avoidPoint.coordinate, to: camera.coordinate) <= avoidPoint.radiusMeters
            }
            let coveredByNewCamera = newCameras.contains {
                distance(from: $0.coordinate, to: camera.coordinate) <= activeRadius
            }
            guard !alreadyCovered, !coveredByNewCamera else { continue }
            newCameras.append(camera)
        }

        guard !newCameras.isEmpty else {
            failRoutePlanning(
                generation: generation,
                title: "路线已无法避开摄像头",
                message: "路线上的摄像头已经全部加入避让点，但高德仍返回相同的首选路线。"
            )
            return
        }

        let availableAvoidPointCount = AvoidPoint.maximumCount - avoidPoints.filter(\.isEnabled).count
        guard newCameras.count <= availableAvoidPointCount else {
            failRoutePlanning(
                generation: generation,
                title: "路线已无法避开摄像头",
                message: "路线上的摄像头数量超过高德支持的 \(AvoidPoint.maximumCount) 个避让区域，无法继续规划。"
            )
            return
        }

        avoidPoints.append(contentsOf: newCameras.map { camera in
            AvoidPoint(
                coordinate: camera.coordinate,
                radiusMeters: NavigationSettings.activeAvoidanceRadiusMeters,
                name: "自动避让：\(camera.displayName)"
            )
        })
        redrawAvoidanceOverlays()
        redrawPointAnnotations()
        statusLabel.text = "已自动添加 \(newCameras.count) 个摄像头避让点，准备重新规划"
        requestRoutePlanning(
            automaticAvoidanceAttempt: automaticAvoidanceAttempt + 1,
            generation: generation,
            deadline: deadline
        )
    }

    @discardableResult
    private func applyAutomaticAvoidanceRadius() -> Bool {
        let activeRadius = NavigationSettings.activeAvoidanceRadiusMeters
        var didUpdate = false
        avoidPoints = avoidPoints.map { point in
            guard point.name?.hasPrefix("自动避让：") == true,
                  point.radiusMeters != activeRadius else {
                return point
            }
            var updatedPoint = point
            updatedPoint.radiusMeters = activeRadius
            didUpdate = true
            return updatedPoint
        }
        return didUpdate
    }

    private func findCamerasIntersecting(
        route: DrivingRouteResult,
        toleranceMeters: CLLocationDistance,
        completion: @escaping (Result<[CameraPosition], Error>) -> Void
    ) {
        let polyline = route.path.polyline
        DispatchQueue.global(qos: .userInitiated).async {
            guard polyline.count >= 2 else {
                DispatchQueue.main.async { completion(.success([])) }
                return
            }

            let latitudes = polyline.map(\.latitude)
            let longitudes = polyline.map(\.longitude)
            guard let minLatitude = latitudes.min(),
                  let maxLatitude = latitudes.max(),
                  let minLongitude = longitudes.min(),
                  let maxLongitude = longitudes.max() else {
                DispatchQueue.main.async { completion(.success([])) }
                return
            }

            let centerLatitude = (minLatitude + maxLatitude) / 2
            let centerLongitude = (minLongitude + maxLongitude) / 2
            let latitudeExpansion = toleranceMeters / 111_320
            let longitudeScale = max(cos(centerLatitude * .pi / 180) * 111_320, 1)
            let longitudeExpansion = toleranceMeters / longitudeScale

            do {
                let cameras = try CameraDatabase.shared.fetchAllNear(
                    latitude: centerLatitude,
                    longitude: centerLongitude,
                    latitudeDelta: (maxLatitude - minLatitude) / 2 + latitudeExpansion,
                    longitudeDelta: (maxLongitude - minLongitude) / 2 + longitudeExpansion,
                    includeDiscarded: false
                )
                let intersecting = cameras.filter {
                    Self.distance(from: $0.coordinate, toPolyline: polyline) <= toleranceMeters
                }
                DispatchQueue.main.async {
                    completion(.success(intersecting))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    private static func distance(
        from point: CLLocationCoordinate2D,
        toPolyline polyline: [CLLocationCoordinate2D]
    ) -> CLLocationDistance {
        guard polyline.count >= 2 else { return .greatestFiniteMagnitude }

        var minimumDistance = CLLocationDistance.greatestFiniteMagnitude
        for index in 0..<(polyline.count - 1) {
            minimumDistance = min(
                minimumDistance,
                distance(
                    from: point,
                    toSegmentStart: polyline[index],
                    end: polyline[index + 1]
                )
            )
        }
        return minimumDistance
    }

    private static func distance(
        from point: CLLocationCoordinate2D,
        toSegmentStart start: CLLocationCoordinate2D,
        end: CLLocationCoordinate2D
    ) -> CLLocationDistance {
        let referenceLatitude = point.latitude * .pi / 180
        let metersPerDegreeLatitude = 111_320.0
        let metersPerDegreeLongitude = max(
            cos(referenceLatitude) * metersPerDegreeLatitude,
            1
        )

        func project(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
            CGPoint(
                x: (coordinate.longitude - point.longitude) * metersPerDegreeLongitude,
                y: (coordinate.latitude - point.latitude) * metersPerDegreeLatitude
            )
        }

        let projectedStart = project(start)
        let projectedEnd = project(end)
        let segmentX = projectedEnd.x - projectedStart.x
        let segmentY = projectedEnd.y - projectedStart.y
        let segmentLengthSquared = segmentX * segmentX + segmentY * segmentY
        guard segmentLengthSquared > 0 else {
            return hypot(projectedStart.x, projectedStart.y)
        }

        let projection = max(
            0,
            min(
                1,
                (-projectedStart.x * segmentX - projectedStart.y * segmentY) / segmentLengthSquared
            )
        )
        let closestX = projectedStart.x + projection * segmentX
        let closestY = projectedStart.y + projection * segmentY
        return hypot(closestX, closestY)
    }

    @objc private func clearAll() {
        invalidateRoutePlanning()
        cancelPlaceSearch()
        isOriginFixedForRoute = false
        originUsesCurrentLocation = true
        origin = currentLocation.map { amapCoordinate(from: $0.coordinate) }
        originSearchField.text = "我所在的位置"
        originSearchField.textColor = .label
        destinationSearchField.text = nil
        searchResults.removeAll()
        updateSearchState(.hidden)
        destination = nil
        avoidPoints.removeAll()
        removeAllCameraAnnotations()
        let annotationsToRemove = mapView.annotations.filter { !($0 is MAUserLocation) }
        if !annotationsToRemove.isEmpty {
            mapView.removeAnnotations(annotationsToRemove)
        }
        clearOverlays()
        summaryLabel.text = "距离 --    耗时 --    收费 --"
        redrawPointAnnotations()
        statusLabel.text = origin == nil
            ? "正在获取当前位置..."
            : "已将当前位置设为起点"
    }

    private func setLoading(_ loading: Bool) {
        planButton.isEnabled = !loading
        avoidPointsButton.isEnabled = !loading
        originSearchField?.isEnabled = !loading
        destinationSearchField?.isEnabled = !loading
        swapButton?.isEnabled = !loading
        settingsButton?.isEnabled = !loading
        clearButton.isEnabled = true
        loading ? activityIndicator.startAnimating() : activityIndicator.stopAnimating()
    }

    private func invalidateRoutePlanning() {
        routePlanningGeneration += 1
        routePlanningTimeoutWorkItem?.cancel()
        routePlanningTimeoutWorkItem = nil
        routeService.cancel()
        setLoading(false)
        navigateButton?.isHidden = true
    }

    private func isCurrentRoutePlanning(_ generation: Int) -> Bool {
        routePlanningGeneration == generation
    }

    private func finishRoutePlanning(_ generation: Int) {
        guard isCurrentRoutePlanning(generation) else { return }
        routePlanningTimeoutWorkItem?.cancel()
        routePlanningTimeoutWorkItem = nil
        routeService.cancel()
        setLoading(false)
        routePlanningGeneration += 1
    }

    private func failRoutePlanning(
        generation: Int,
        title: String,
        message: String
    ) {
        guard isCurrentRoutePlanning(generation) else { return }
        isOriginFixedForRoute = false
        finishRoutePlanning(generation)
        navigateButton.isHidden = true
        statusLabel.text = message
        showMessage(title: title, message: message)
    }

    private func scheduleRoutePlanningTimeout(for generation: Int, deadline: Date) {
        routePlanningTimeoutWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async {
                guard self.isCurrentRoutePlanning(generation),
                      Date() >= deadline else {
                    return
                }
                self.failRoutePlanning(
                    generation: generation,
                    title: "路线规划超时",
                    message: "在 \(Int(self.maximumRoutePlanningDuration)) 秒内未能避开摄像头，请调整起终点或避让点后重试。"
                )
            }
        }
        routePlanningTimeoutWorkItem = workItem
        DispatchQueue.global(qos: .utility)
            .asyncAfter(deadline: .now() + maximumRoutePlanningDuration, execute: workItem)
    }

    @discardableResult
    private func render(
        route: DrivingRouteResult,
        origin: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D
    ) -> Bool {
        clearRouteOverlay()
        var coordinates = route.path.polyline
        guard coordinates.count >= 2,
              coordinates.allSatisfy({ coordinate in
                  coordinate.latitude.isFinite && coordinate.longitude.isFinite &&
                  (-90...90).contains(coordinate.latitude) &&
                  (-180...180).contains(coordinate.longitude)
              }) else {
            statusLabel.text = "路线没有可绘制的有效坐标"
            return false
        }
        guard let polyline = MAPolyline(
            coordinates: &coordinates,
            count: UInt(coordinates.count)
        ) else {
            statusLabel.text = "路线没有可绘制的坐标"
            return false
        }

        guard let arrowPolyline = MAPolyline(
            coordinates: &coordinates,
            count: UInt(coordinates.count)
        ) else {
            statusLabel.text = "路线方向没有可绘制的坐标"
            return false
        }

        routePath = route.path
        plannedOrigin = origin
        plannedDestination = destination
        routePolyline = polyline
        routeArrowPolyline = arrowPolyline
        mapView.addOverlays([polyline, arrowPolyline])
        mapView.showOverlays(
            [polyline],
            edgePadding: UIEdgeInsets(top: 210, left: 30, bottom: 230, right: 30),
            animated: true
        )
        updateRouteSummary()
        navigateButton.isHidden = true
        statusLabel.text = "路线已生成，正在检查摄像头"
        return true
    }

    private func updateRouteSummary() {
        guard let path = routePath else {
            summaryLabel.text = "距离 --    耗时 --    收费 --"
            return
        }

        summaryLabel.text = "距离 \(formatDistance(path.distanceMeters))    耗时 \(formatDuration(path.durationSeconds))    收费 ¥\(String(format: "%.1f", path.tolls))"
    }

    private func redrawAvoidanceOverlays() {
        if !avoidCircles.isEmpty {
            mapView.removeOverlays(avoidCircles)
        }
        avoidCircles = avoidPoints.filter(\.isEnabled).map(AvoidPolygonBuilder.mapCircle(for:))
        mapView.addOverlays(avoidCircles)
    }

    private func clearOverlays() {
        if !avoidCircles.isEmpty {
            mapView.removeOverlays(avoidCircles)
        }
        clearRouteOverlay()
        avoidCircles.removeAll()
    }

    private func resetAvoidancePointsForEndpointChange() {
        isOriginFixedForRoute = false
        invalidateRoutePlanning()
        avoidPoints.removeAll()
        redrawAvoidanceOverlays()
        redrawPointAnnotations()
        clearRouteOverlay()
        summaryLabel.text = "距离 --    耗时 --    收费 --"
    }

    private func clearRouteOverlay() {
        if let routePolyline {
            mapView.remove(routePolyline)
        }
        if let routeArrowPolyline {
            mapView.remove(routeArrowPolyline)
        }
        routePolyline = nil
        routeArrowPolyline = nil
        routePath = nil
        plannedOrigin = nil
        plannedDestination = nil
        navigateButton?.isHidden = true
    }

    @objc private func openAMapNavigation() {
        guard let origin = plannedOrigin,
              let destination = plannedDestination,
              let plannedPath = routePath else {
            showMessage(title: "暂无可导航路线", message: "请先完成路线规划。")
            return
        }

        guard origin.latitude.isFinite, origin.longitude.isFinite,
              destination.latitude.isFinite, destination.longitude.isFinite,
              (-90...90).contains(origin.latitude),
              (-180...180).contains(origin.longitude),
              (-90...90).contains(destination.latitude),
              (-180...180).contains(destination.longitude) else {
            print("[AMapNavigation] invalid coordinates")
            showMessage(title: "无法打开导航", message: "起点或终点坐标无效，请重新选择地点。")
            return
        }

        // The external AMap app recalculates the route. Pass the exact fixed
        // origin used by this plan so it does not silently replace it with its
        // own current GPS position.
        let splitRoute = NavigationSettings.splitRouteIntoWaypoints
        let waypointCount = NavigationSettings.waypointCount
        let waypoints = splitRoute
            ? RouteWaypointSampler.sample(
                polyline: plannedPath.polyline,
                count: waypointCount
            )
            : []
        let navigationURLString = AMapNavigationURLBuilder.drivingURL(
            origin: origin,
            destination: destination,
            waypoints: waypoints
        )
        print("[AMapNavigation] origin=\(origin.latitude),\(origin.longitude)")
        print("[AMapNavigation] destination=\(destination.latitude),\(destination.longitude)")
        print("[AMapNavigation] splitRoute=\(splitRoute)")
        print("[AMapNavigation] requestedWaypointCount=\(waypointCount)")
        print("[AMapNavigation] waypointCount=\(waypoints.count)")
        print("[AMapNavigation] mode=path")
        statusLabel.text = splitRoute
            ? "正在打开高德导航，已附带 \(waypoints.count) 个路线途经点"
            : "正在打开高德导航，不附带路线途经点"
        guard !navigationURLString.isEmpty else {
            print("[AMapNavigation] URL generation returned an empty string")
            showMessage(title: "无法打开导航", message: "导航地址生成失败，请检查起终点坐标。")
            return
        }
        guard let url = URL(string: navigationURLString) else {
            print("[AMapNavigation] invalid URL string: \(navigationURLString)")
            showMessage(title: "无法打开导航", message: "导航地址生成失败，请稍后重试。")
            return
        }

        print("[AMapNavigation] URL: \(url.absoluteString)")
        guard let schemeURL = URL(string: "iosamap://"),
              UIApplication.shared.canOpenURL(schemeURL) else {
            print("[AMapNavigation] canOpenURL=false for iosamap://")
            showMessage(title: "未安装高德地图", message: "请先安装高德地图后再使用导航功能。")
            return
        }

        UIApplication.shared.open(url, options: [:]) { [weak self] success in
            guard !success else { return }
            DispatchQueue.main.async {
                self?.showMessage(title: "无法打开导航", message: "高德地图拒绝打开该导航地址，请确认高德地图已安装并更新到最新版本。")
            }
        }
    }

    private func addAnnotation(coordinate: CLLocationCoordinate2D, title: String) {
        removeAnnotation(title: title)

        let annotation = MAPointAnnotation()
        annotation.coordinate = coordinate
        annotation.title = title
        mapView.addAnnotation(annotation)
    }

    private func redrawPointAnnotations() {
        let routeAnnotations = mapView.annotations.filter { annotation in
            guard let annotation = annotation as? MAAnnotation,
                  let titleValue = annotation.title,
                  let title = titleValue else { return false }
            return title == "起点" || title == "终点" || title.hasPrefix("避让点 ")
        }
        mapView.removeAnnotations(routeAnnotations)

        if let origin {
            addAnnotation(coordinate: origin, title: "起点")
        }
        if let destination {
            addAnnotation(coordinate: destination, title: "终点")
        }
        for (index, point) in avoidPoints.filter(\.isEnabled).enumerated() {
            let annotation = MAPointAnnotation()
            annotation.coordinate = point.coordinate
            annotation.title = "避让点 \(index + 1)"
            annotation.subtitle = point.name
            mapView.addAnnotation(annotation)
        }
        redrawCameraAnnotations()
    }

    private func updateSearchField(for field: PlaceField, text: String) {
        switch field {
        case .origin:
            originSearchField.text = text
        case .destination:
            destinationSearchField.text = text
        }
    }

    private func coordinateText(_ coordinate: CLLocationCoordinate2D) -> String {
        String(format: "%.6f, %.6f", coordinate.latitude, coordinate.longitude)
    }

    private func annotationTitle(for field: PlaceField) -> String {
        switch field {
        case .origin:
            return "起点"
        case .destination:
            return "终点"
        }
    }

    @objc private func centerOnCurrentLocation() {
        if let mapCoordinate = mapView.userLocation?.location?.coordinate {
            centerMap(on: mapCoordinate)
            if originUsesCurrentLocation && !isOriginFixedForRoute {
                origin = mapCoordinate
                addAnnotation(coordinate: mapCoordinate, title: "起点")
            }
            statusLabel.text = "地图已回到当前位置"
            return
        }

        guard let currentLocation else {
            switch locationManager.authorizationStatus {
            case .denied, .restricted:
                showMessage(title: "无法获取当前位置", message: "请在系统设置中允许本 App 使用定位。")
            case .notDetermined:
                locationManager.requestWhenInUseAuthorization()
                statusLabel.text = "请允许定位，正在获取当前位置..."
            default:
                locationManager.startUpdatingLocation()
                statusLabel.text = "正在获取当前位置..."
            }
            return
        }

        centerMap(on: amapCoordinate(from: currentLocation.coordinate))
        if originUsesCurrentLocation && !isOriginFixedForRoute {
            let mapCoordinate = amapCoordinate(from: currentLocation.coordinate)
            origin = mapCoordinate
            addAnnotation(coordinate: origin!, title: "起点")
        }
        statusLabel.text = "地图已回到当前位置"
    }

    private func applyCurrentLocation(_ location: CLLocation, shouldCenter: Bool) {
        guard location.horizontalAccuracy >= 0 else { return }
        currentLocation = location
        let mapCoordinate = amapCoordinate(from: location.coordinate)

        if originUsesCurrentLocation && !isOriginFixedForRoute {
            origin = mapCoordinate
            originSearchField.text = "我所在的位置"
            originSearchField.textColor = .label
            addAnnotation(coordinate: mapCoordinate, title: "起点")
            if destination == nil {
                statusLabel.text = "当前位置已设为起点，请搜索终点"
            }
        }

        if shouldCenter && !hasCenteredOnCurrentLocation {
            centerMap(on: mapCoordinate)
            hasCenteredOnCurrentLocation = true
        }
    }

    private func amapCoordinate(from coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        AMapCoordinateConvert(coordinate, AMapCoordinateType.GPS)
    }

    private func centerMap(on coordinate: CLLocationCoordinate2D) {
        mapView.setCenter(coordinate, animated: true)
        mapView.zoomLevel = max(mapView.zoomLevel, 15)
    }

    private func distance(from lhs: CLLocationCoordinate2D, to rhs: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
            .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
    }

    private func formatDistance(_ meters: Int) -> String {
        meters >= 1000 ? String(format: "%.1f km", Double(meters) / 1000) : "\(meters) m"
    }

    private func formatDuration(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        return hours > 0 ? "\(hours)小时\(minutes)分" : "\(max(1, minutes))分钟"
    }

    private func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default))
        present(alert, animated: true)
    }

    func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool {
        let field = placeField(for: textField)
        openPlaceSearch(for: field)
        return false
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        configureLocationManager()
    }

    func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard let location = locations.last else { return }
        let shouldCenter = currentLocation == nil
        applyCurrentLocation(location, shouldCenter: shouldCenter)
    }

    func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        guard currentLocation == nil else { return }
        statusLabel.text = "暂时无法获取当前位置，请搜索起点"
    }

    func mapView(
        _ mapView: MAMapView!,
        didUpdate userLocation: MAUserLocation!,
        updatingLocation: Bool
    ) {
        guard let userLocation else { return }
        currentLocationAnnotationView?.update(heading: userLocation.heading)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch searchState {
        case .results:
            return searchResults.count
        case .loading, .empty, .failure:
            return 1
        case .hidden:
            return 0
        }
    }

    func tableView(
        _ tableView: UITableView,
        cellForRowAt indexPath: IndexPath
    ) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = .clear
        cell.textLabel?.numberOfLines = 1
        cell.detailTextLabel?.numberOfLines = 1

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
            cell.detailTextLabel?.text = result.address
        case .hidden:
            break
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard case .results = searchState else { return }
        let result = searchResults[indexPath.row]
        let field = activePlaceField
        let mapCoordinate = result.id == "current-location"
            ? amapCoordinate(from: result.coordinate)
            : result.coordinate

        switch field {
        case .origin:
            origin = mapCoordinate
            originUsesCurrentLocation = result.id == "current-location"
            statusLabel.text = "起点已选择，旧避让点已清空"
        case .destination:
            destination = mapCoordinate
            statusLabel.text = "终点已选择，旧避让点已清空"
        }

        resetAvoidancePointsForEndpointChange()
        updateSearchField(for: field, text: result.name)
        addAnnotation(coordinate: mapCoordinate, title: annotationTitle(for: field))
        mapView.setCenter(mapCoordinate, animated: true)
        mapView.zoomLevel = max(mapView.zoomLevel, 13)
        view.endEditing(true)
        updateSearchState(.hidden)
    }

    func mapView(_ mapView: MAMapView!, viewFor annotation: MAAnnotation!) -> MAAnnotationView! {
        guard let annotation else { return nil }
        if let userLocation = annotation as? MAUserLocation {
            let reuseIdentifier = HeadingUserLocationView.reuseIdentifier
            let annotationView: HeadingUserLocationView
            if let reusedView = mapView.dequeueReusableAnnotationView(withIdentifier: reuseIdentifier)
                as? HeadingUserLocationView {
                annotationView = reusedView
            } else {
                annotationView = HeadingUserLocationView(
                    annotation: annotation,
                    reuseIdentifier: reuseIdentifier
                )
            }
            annotationView.annotation = userLocation
            annotationView.update(heading: userLocation.heading)
            currentLocationAnnotationView = annotationView
            return annotationView
        }

        let isCameraAnnotation: Bool
        if let titleValue = annotation.title, let title = titleValue {
            isCameraAnnotation = title.hasPrefix("摄像头：")
        } else {
            isCameraAnnotation = false
        }

        if isCameraAnnotation {
            let reuseIdentifier = CameraAnnotationView.reuseIdentifier
            let annotationView: CameraAnnotationView
            if let reusedView = mapView.dequeueReusableAnnotationView(withIdentifier: reuseIdentifier)
                as? CameraAnnotationView {
                annotationView = reusedView
            } else {
                annotationView = CameraAnnotationView(
                    annotation: annotation,
                    reuseIdentifier: reuseIdentifier
                )
            }
            annotationView.annotation = annotation
            annotationView.canShowCallout = true
            annotationView.isAccessibilityElement = true
            annotationView.accessibilityLabel = annotation.title ?? "摄像头"
            annotationView.accessibilityHint = "双击查看摄像头信息和操作"
            annotationView.configure(
                isDiscarded: (annotation as? CameraMapAnnotation)?.camera.isDiscarded == true
            )
            return annotationView
        }

        if annotation.title == "起点" || annotation.title == "终点" {
            let reuseIdentifier = EndpointAnnotationView.reuseIdentifier
            let annotationView: EndpointAnnotationView
            if let reusedView = mapView.dequeueReusableAnnotationView(withIdentifier: reuseIdentifier)
                as? EndpointAnnotationView {
                annotationView = reusedView
            } else {
                annotationView = EndpointAnnotationView(
                    annotation: annotation,
                    reuseIdentifier: reuseIdentifier
                )
            }
            annotationView.annotation = annotation
            annotationView.configure(kind: annotation.title == "起点" ? .origin : .destination)
            return annotationView
        }

        let reuseIdentifier = "route-point"
        let annotationView = ((mapView.dequeueReusableAnnotationView(withIdentifier: reuseIdentifier) as? MAPinAnnotationView)
            ?? MAPinAnnotationView(annotation: annotation, reuseIdentifier: reuseIdentifier))!
        annotationView.annotation = annotation
        annotationView.canShowCallout = true
        annotationView.pinColor = .red
        return annotationView
    }

    func mapView(_ mapView: MAMapView!, didSelect view: MAAnnotationView!) {
        guard let annotation = view.annotation,
              let titleValue = annotation.title,
              let title = titleValue,
              title.hasPrefix("摄像头：") else { return }
        let name = title.replacingOccurrences(of: "摄像头：", with: "")
        let coordinate = annotation.coordinate
        let camera = (annotation as? CameraMapAnnotation)?.camera
            ?? cameraPosition(at: coordinate, name: name)
        let alert = UIAlertController(
            title: name,
            message: "坐标：\(coordinateText(coordinate))\n摄像头数据来自本地数据库。",
            preferredStyle: .actionSheet
        )
        if let camera, !camera.isDiscarded {
            alert.addAction(UIAlertAction(title: "添加到避让点", style: .default) { [weak self] _ in
                self?.addCameraToAvoidPoints(camera: camera)
            })
            alert.addAction(UIAlertAction(title: "设置为废弃", style: .destructive) { [weak self] _ in
                self?.confirmDiscardCamera(camera)
            })
            alert.addAction(UIAlertAction(title: "手动纠偏", style: .default) { [weak self] _ in
                self?.openManualCameraCorrection(camera)
            })
        }
        if camera?.isDiscarded == true {
            alert.message = "坐标：\(coordinateText(coordinate))\n该摄像头已废弃，仅用于地图展示，不参与路线规划和避让点计算。"
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = alert.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = view.bounds
        }
        present(alert, animated: true)
    }

    private func confirmDiscardCamera(_ camera: CameraPosition) {
        _ = camera
        showAdminMaintenanceMessage()
    }

    private func cameraPosition(
        at coordinate: CLLocationCoordinate2D,
        name: String
    ) -> CameraPosition? {
        let latitudeDelta = 0.00005
        let longitudeDelta = 0.00005
        do {
            let cameras = try CameraDatabase.shared.fetchAllNear(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                latitudeDelta: latitudeDelta,
                longitudeDelta: longitudeDelta,
                includeDiscarded: true
            )
            return cameras
                .filter { $0.displayName == name }
                .min { lhs, rhs in
                    distance(from: lhs.coordinate, to: coordinate)
                        < distance(from: rhs.coordinate, to: coordinate)
                }
        } catch {
            statusLabel.text = "摄像头数据读取失败：\(error.localizedDescription)"
            return nil
        }
    }

    private func openManualCameraCorrection(_ camera: CameraPosition) {
        let controller = ManualCameraCorrectionViewController(camera: camera)
        let navigationController = UINavigationController(rootViewController: controller)
        navigationController.modalPresentationStyle = .pageSheet
        present(navigationController, animated: true)
    }

    @objc private func cameraDataDidSync() {
        reloadCameraAnnotations()
        statusLabel.text = "云端摄像头数据已同步"
    }

    @objc private func cameraSyncDidFail(_ notification: Notification) {
        guard let error = notification.object as? Error else { return }
        statusLabel.text = "云端同步失败，继续使用本地缓存：\(error.localizedDescription)"
    }

    private func showAdminMaintenanceMessage() {
        let alert = UIAlertController(
            title: "请在管理后台修改",
            message: "摄像头是云端主数据。废弃、纠偏、删除和批量导入请在管理后台完成，iOS 会在下次同步时更新。",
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

    private func addCameraToAvoidPoints(camera: CameraPosition) {
        guard !camera.isDiscarded else {
            showMessage(
                title: "摄像头已废弃",
                message: "该摄像头仅用于地图展示，不参与路线规划和避让点计算。"
            )
            return
        }

        let name = camera.displayName
        let coordinate = camera.coordinate
        guard avoidPoints.filter(\.isEnabled).count < AvoidPoint.maximumCount else {
            showMessage(title: "避让点已达上限", message: "路径规划 2.0 最多支持 \(AvoidPoint.maximumCount) 个避让区域。")
            return
        }

        if avoidPoints.contains(where: {
            $0.isEnabled &&
            distance(from: $0.coordinate, to: coordinate) <= $0.radiusMeters
        }) {
            showMessage(title: "避让点已存在", message: "该摄像头位置已经在避让点列表中。")
            return
        }

        invalidateRoutePlanning()
        avoidPoints.append(
            AvoidPoint(
                coordinate: coordinate,
                radiusMeters: NavigationSettings.activeAvoidanceRadiusMeters,
                name: name
            )
        )
        redrawAvoidanceOverlays()
        redrawPointAnnotations()
        clearRouteOverlay()
        summaryLabel.text = "距离 --    耗时 --    收费 --"
        statusLabel.text = "已将摄像头加入避让点，半径 \(NavigationSettings.formattedRadius(NavigationSettings.activeAvoidanceRadiusMeters))m"
    }

    func mapView(_ mapView: MAMapView!, rendererFor overlay: MAOverlay!) -> MAOverlayRenderer! {
        if let overlay = overlay as? MACircle {
            let renderer = MACircleRenderer(overlay: overlay)
            renderer?.fillColor = UIColor.systemRed.withAlphaComponent(0.16)
            renderer?.strokeColor = UIColor.systemRed.withAlphaComponent(0.7)
            renderer?.lineWidth = 2
            return renderer
        }
        if let overlay = overlay as? MAPolyline {
            let renderer = MAPolylineRenderer(overlay: overlay)
            renderer?.lineJoinType = kMALineJoinRound
            renderer?.lineCapType = kMALineCapRound
            if let routeArrowPolyline, overlay === routeArrowPolyline {
                renderer?.lineWidth = 12
                renderer?.strokeImage = Self.routeArrowTexture
            } else {
                renderer?.strokeColor = UIColor(
                    red: 0.10,
                    green: 0.62,
                    blue: 1.00,
                    alpha: 1
                )
                renderer?.lineWidth = 12
            }
            return renderer
        }
        return nil
    }

    private static let routeArrowTexture: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: 64, height: 64),
            format: format
        )
        return renderer.image { _ in
            let arrow = UIBezierPath()
            arrow.move(to: CGPoint(x: 32, y: 13))
            arrow.addLine(to: CGPoint(x: 51, y: 33))
            arrow.addLine(to: CGPoint(x: 39, y: 33))
            arrow.addLine(to: CGPoint(x: 39, y: 53))
            arrow.addLine(to: CGPoint(x: 25, y: 53))
            arrow.addLine(to: CGPoint(x: 25, y: 33))
            arrow.addLine(to: CGPoint(x: 13, y: 33))
            arrow.close()
            UIColor.white.withAlphaComponent(0.94).setFill()
            arrow.fill()
        }
    }()

    private func presentSubscriptionPaywall(reason: String?) {
        let paywall = SubscriptionPaywallViewController(triggerReason: reason)
        paywall.onSubscriptionUnlocked = { [weak self] in
            self?.planRoute()
        }
        let nav = UINavigationController(rootViewController: paywall)
        nav.modalPresentationStyle = .pageSheet
        present(nav, animated: true)
    }
}
