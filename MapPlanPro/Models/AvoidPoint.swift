import CoreLocation
import Foundation

struct AvoidPoint: Identifiable, Equatable {
    static let maximumCount = 32

    let id: UUID
    var coordinate: CLLocationCoordinate2D
    var radiusMeters: CLLocationDistance
    var name: String?
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        coordinate: CLLocationCoordinate2D,
        radiusMeters: CLLocationDistance = 5,
        name: String? = nil,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.coordinate = coordinate
        self.radiusMeters = radiusMeters
        self.name = name
        self.isEnabled = isEnabled
    }

    static func == (lhs: AvoidPoint, rhs: AvoidPoint) -> Bool {
        lhs.id == rhs.id &&
        lhs.coordinate.latitude == rhs.coordinate.latitude &&
        lhs.coordinate.longitude == rhs.coordinate.longitude &&
        lhs.radiusMeters == rhs.radiusMeters &&
        lhs.name == rhs.name &&
        lhs.isEnabled == rhs.isEnabled
    }
}
