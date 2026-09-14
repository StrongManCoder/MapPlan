import CoreLocation
import Foundation

struct DrivingRouteResult {
    let path: DrivingPath
}

struct DrivingPath {
    let distanceMeters: Int
    let durationSeconds: Int
    let tolls: Double
    let polyline: [CLLocationCoordinate2D]
    let steps: [DrivingStep]
}

struct DrivingStep {
    let road: String
    let instruction: String
    let distanceMeters: Int
    let durationSeconds: Int
}

protocol DrivingRoutePlanningService: AnyObject {
    func cancel()

    func calculate(
        origin: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D,
        avoidPoints: [AvoidPoint],
        strategy: Int,
        completion: @escaping (Result<DrivingRouteResult, Error>) -> Void
    )
}
