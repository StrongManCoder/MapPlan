import CoreLocation
import MAMapKit
import UIKit

final class ManualCameraCorrectionViewController: UIViewController, MAMapViewDelegate {
    private let camera: CameraPosition
    private let onSaved: (CameraPosition) -> Void
    private let cameraDatabase = CameraDatabase.shared

    private var mapView: MAMapView!
    private var selectedAnnotation: MAPointAnnotation?
    private var selectedCoordinate: CLLocationCoordinate2D?
    private var coordinateLabel: UILabel!
    private var saveButton: UIBarButtonItem!

    init(
        camera: CameraPosition,
        onSaved: @escaping (CameraPosition) -> Void
    ) {
        self.camera = camera
        self.onSaved = onSaved
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "手动纠偏"
        view.backgroundColor = .systemBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "xmark"),
            style: .plain,
            target: self,
            action: #selector(close)
        )
        navigationItem.leftBarButtonItem?.accessibilityLabel = "关闭"
        saveButton = UIBarButtonItem(
            title: "保存",
            style: .done,
            target: self,
            action: #selector(saveCorrection)
        )
        saveButton.isEnabled = false
        navigationItem.rightBarButtonItem = saveButton

        buildMap()
        buildInfoPanel()
        setInitialRegion()
        addOriginalAnnotation()
    }

    private func buildMap() {
        mapView = MAMapView(frame: .zero)
        mapView.delegate = self
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.mapType = .standard
        view.addSubview(mapView)
        mapView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            mapView.topAnchor.constraint(equalTo: view.topAnchor),
            mapView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mapView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func buildInfoPanel() {
        let panel = UIView()
        panel.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.95)
        panel.layer.cornerRadius = 12
        panel.layer.shadowColor = UIColor.black.cgColor
        panel.layer.shadowOpacity = 0.12
        panel.layer.shadowRadius = 8
        panel.layer.shadowOffset = CGSize(width: 0, height: 2)
        view.addSubview(panel)
        panel.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = UILabel()
        titleLabel.text = camera.displayName
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.numberOfLines = 2

        let instructionLabel = UILabel()
        instructionLabel.text = "请在原摄像头附近点击地图，选择纠偏后的摄像头位置"
        instructionLabel.textColor = .secondaryLabel
        instructionLabel.font = .preferredFont(forTextStyle: .subheadline)
        instructionLabel.numberOfLines = 2

        coordinateLabel = UILabel()
        coordinateLabel.text = "待选择新位置"
        coordinateLabel.textColor = .systemBlue
        coordinateLabel.font = .preferredFont(forTextStyle: .footnote)
        coordinateLabel.numberOfLines = 1

        let stack = UIStackView(arrangedSubviews: [
            titleLabel,
            instructionLabel,
            coordinateLabel
        ])
        stack.axis = .vertical
        stack.spacing = 5
        panel.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: panel.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12)
        ])
    }

    private func setInitialRegion() {
        mapView.centerCoordinate = camera.coordinate
        mapView.zoomLevel = 16
    }

    private func addOriginalAnnotation() {
        let annotation = MAPointAnnotation()
        annotation.coordinate = camera.coordinate
        annotation.title = "原摄像头：\(camera.displayName)"
        annotation.subtitle = camera.coordinateText
        mapView.addAnnotation(annotation)
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    @objc private func saveCorrection() {
        guard let selectedCoordinate else {
            showMessage(title: "还没有选择位置", message: "请先在地图上点击纠偏后的摄像头位置。")
            return
        }

        let correctedCamera = CameraPosition(
            sourceID: "manual-correction:\(UUID().uuidString)",
            externalID: camera.externalID,
            name: "手动纠偏\(camera.displayName)",
            longitude: selectedCoordinate.longitude,
            latitude: selectedCoordinate.latitude,
            direction: camera.direction,
            type: camera.type,
            dataSource: camera.dataSource,
            useStatus: camera.useStatus,
            zone: camera.zone,
            permitZone: camera.permitZone,
            district: camera.district,
            confidence: camera.confidence,
            panoID: camera.panoID,
            hasPano: camera.hasPano,
            createdAt: Date()
        )

        do {
            try cameraDatabase.insertCamera(correctedCamera)
            onSaved(correctedCamera)
            dismiss(animated: true)
        } catch {
            showMessage(title: "保存失败", message: error.localizedDescription)
        }
    }

    func mapView(_ mapView: MAMapView!, didSingleTappedAt coordinate: CLLocationCoordinate2D) {
        selectedCoordinate = coordinate
        if let selectedAnnotation {
            mapView.removeAnnotation(selectedAnnotation)
        }

        let annotation = MAPointAnnotation()
        annotation.coordinate = coordinate
        annotation.title = "纠偏后位置"
        annotation.subtitle = coordinateText(coordinate)
        selectedAnnotation = annotation
        mapView.addAnnotation(annotation)
        coordinateLabel.text = "新位置：\(coordinateText(coordinate))"
        saveButton.isEnabled = true
    }

    func mapView(_ mapView: MAMapView!, viewFor annotation: MAAnnotation!) -> MAAnnotationView! {
        guard let annotation else { return nil }
        let isSelected = annotation.title == "纠偏后位置"
        let reuseIdentifier = isSelected ? "corrected-camera" : "original-camera"
        let view = (mapView.dequeueReusableAnnotationView(withIdentifier: reuseIdentifier)
            ?? MAPinAnnotationView(annotation: annotation, reuseIdentifier: reuseIdentifier)) as! MAPinAnnotationView
        view.annotation = annotation
        view.canShowCallout = true
        view.pinColor = isSelected ? .green : .red
        return view
    }

    private func coordinateText(_ coordinate: CLLocationCoordinate2D) -> String {
        String(
            format: "%.6f, %.6f",
            locale: Locale(identifier: "en_US_POSIX"),
            coordinate.latitude,
            coordinate.longitude
        )
    }

    private func showMessage(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default))
        present(alert, animated: true)
    }
}
