import AMapSearchKit
import CoreLocation
import Foundation

enum AMapRoutePlanningError: LocalizedError {
    case emptyResult
    case invalidPolyline

    var errorDescription: String? {
        switch self {
        case .emptyResult:
            return "高德没有返回可用路线，请检查起点、终点或避让区域。"
        case .invalidPolyline:
            return "路线返回成功，但没有可绘制的路线坐标。"
        }
    }
}

final class AMapDrivingRouteService: NSObject, DrivingRoutePlanningService, AMapSearchDelegate {
    private let searchAPI: AMapSearchAPI
    private var completion: ((Result<DrivingRouteResult, Error>) -> Void)?
    private var activeRequest: AMapRouteSearchBaseRequest?

    override init() {
        searchAPI = AMapSearchAPI()
        super.init()
        searchAPI.delegate = self
        searchAPI.timeout = 20
    }

    func cancel() {
        completion = nil
        activeRequest = nil
        searchAPI.cancelAllRequests()
    }

    func calculate(
        origin: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D,
        avoidPoints: [AvoidPoint],
        strategy: Int = 32,
        completion: @escaping (Result<DrivingRouteResult, Error>) -> Void
    ) {
        cancel()
        self.completion = completion

        let request = AMapDrivingCalRouteSearchRequest()
        request.origin = AMapGeoPoint.location(
            withLatitude: CGFloat(origin.latitude),
            longitude: CGFloat(origin.longitude)
        )
        request.destination = AMapGeoPoint.location(
            withLatitude: CGFloat(destination.latitude),
            longitude: CGFloat(destination.longitude)
        )
        request.strategy = strategy
        request.avoidpolygons = avoidPoints
            .filter(\.isEnabled)
            .prefix(32)
            .map { AvoidPolygonBuilder.searchPolygon(for: $0) }

        let fields: AMapDrivingRouteShowFieldType.RawValue =
            AMapDrivingRouteShowFieldType.cost.rawValue |
            AMapDrivingRouteShowFieldType.tmcs.rawValue |
            AMapDrivingRouteShowFieldType.navi.rawValue |
            AMapDrivingRouteShowFieldType.cities.rawValue |
            AMapDrivingRouteShowFieldType.polyline.rawValue
        request.showFieldType = AMapDrivingRouteShowFieldType(rawValue: fields)

        activeRequest = request
        searchAPI.aMapDrivingV2RouteSearch(request)
    }

    func aMapSearchRequest(_ request: Any!, didFailWithError error: Error!) {
        guard let request = request as? AMapRouteSearchBaseRequest,
              let activeRequest,
              request === activeRequest else {
            return
        }
        finish(
            request: request,
            result: .failure(error ?? AMapRoutePlanningError.emptyResult)
        )
    }

    func onRouteSearchDone(
        _ request: AMapRouteSearchBaseRequest!,
        response: AMapRouteSearchResponse!
    ) {
        guard let request,
              let activeRequest,
              request === activeRequest else {
            return
        }

        guard let paths = response?.route?.paths, !paths.isEmpty else {
            finish(request: request, result: .failure(AMapRoutePlanningError.emptyResult))
            return
        }

        guard let resultPath = paths.compactMap({ path -> DrivingPath? in
            let polyline = Self.parsePolyline(path.polyline)
            guard polyline.count >= 2 else { return nil }

            let steps = (path.steps ?? []).map {
                DrivingStep(
                    road: $0.road ?? "未命名道路",
                    instruction: $0.instruction ?? "",
                    distanceMeters: $0.distance,
                    durationSeconds: $0.duration
                )
            }

            return DrivingPath(
                distanceMeters: path.distance,
                durationSeconds: path.duration,
                tolls: Double(path.tolls),
                polyline: polyline,
                steps: steps
            )
        }).first else {
            finish(request: request, result: .failure(AMapRoutePlanningError.invalidPolyline))
            return
        }

        finish(
            request: request,
            result: .success(DrivingRouteResult(path: resultPath))
        )
    }

    private func finish(
        request: AMapRouteSearchBaseRequest,
        result: Result<DrivingRouteResult, Error>
    ) {
        guard let currentRequest = self.activeRequest,
              request === currentRequest else {
            return
        }
        self.activeRequest = nil
        let completion = self.completion
        self.completion = nil
        completion?(result)
    }

    private static func parsePolyline(_ value: String?) -> [CLLocationCoordinate2D] {
        guard let value, !value.isEmpty else { return [] }
        return value.split(separator: ";").compactMap { item in
            let parts = item.split(separator: ",")
            guard parts.count == 2,
                  let longitude = Double(parts[0]),
                  let latitude = Double(parts[1]),
                  latitude.isFinite,
                  longitude.isFinite,
                  (-90...90).contains(latitude),
                  (-180...180).contains(longitude) else {
                return nil
            }
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
    }
}
