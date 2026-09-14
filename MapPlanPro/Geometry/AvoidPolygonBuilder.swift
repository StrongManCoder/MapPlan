import AMapSearchKit
import CoreLocation
import MAMapKit

enum AvoidPolygonBuilder {
    static let vertexCount = 8

    static func coordinates(for point: AvoidPoint) -> [CLLocationCoordinate2D] {
        let radius = max(0, point.radiusMeters)
        let latitudeRadians = point.coordinate.latitude * .pi / 180
        let latitudeDelta = radius / 111_320.0
        let longitudeMetersPerDegree = max(1, 111_320.0 * cos(latitudeRadians))
        let longitudeDelta = radius / longitudeMetersPerDegree

        return (0..<vertexCount).map { index in
            let angle = Double(index) * 2 * .pi / Double(vertexCount)
            return CLLocationCoordinate2D(
                latitude: point.coordinate.latitude + sin(angle) * latitudeDelta,
                longitude: point.coordinate.longitude + cos(angle) * longitudeDelta
            )
        }
    }

    static func searchPolygon(for point: AvoidPoint) -> AMapGeoPolygon {
        let points = coordinates(for: point).compactMap {
            AMapGeoPoint.location(
                withLatitude: CGFloat($0.latitude),
                longitude: CGFloat($0.longitude)
            )
        }
        return AMapGeoPolygon(points: points)
    }

    static func mapCircle(for point: AvoidPoint) -> MACircle {
        MACircle(
            center: point.coordinate,
            radius: max(0, point.radiusMeters)
        )
    }
}
