import CoreLocation
import Foundation

struct CameraPosition: Identifiable, Equatable {
    let sourceID: String
    let externalID: String?
    let name: String
    let longitude: Double
    let latitude: Double
    let direction: String?
    let type: String?
    let dataSource: String?
    let useStatus: String?
    let zone: String?
    let permitZone: String?
    let district: String?
    let confidence: String?
    let panoID: String?
    let hasPano: Bool
    let createdAt: Date

    var id: String {
        sourceID
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var coordinateText: String {
        String(format: "%.6f, %.6f", latitude, longitude)
    }

    var displayName: String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedName.isEmpty ? "未命名摄像头" : trimmedName
    }

    var isDiscarded: Bool {
        useStatus?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "discarded"
    }

    var isInsideSixthRing: Bool {
        permitZone?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "ring6_in"
    }
}
