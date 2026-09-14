import CoreLocation

enum RouteWaypointSampler {
    static let maximumWaypointCount = 15

    static func sample(
        polyline: [CLLocationCoordinate2D],
        count: Int
    ) -> [CLLocationCoordinate2D] {
        let requestedCount = min(max(count, 0), maximumWaypointCount)
        guard requestedCount > 0, polyline.count >= 2 else { return [] }

        var segmentLengths: [CLLocationDistance] = []
        segmentLengths.reserveCapacity(polyline.count - 1)
        var totalLength: CLLocationDistance = 0

        for index in 0..<(polyline.count - 1) {
            let start = polyline[index]
            let end = polyline[index + 1]
            let length = CLLocation(
                latitude: start.latitude,
                longitude: start.longitude
            ).distance(
                from: CLLocation(latitude: end.latitude, longitude: end.longitude)
            )
            segmentLengths.append(length)
            totalLength += length
        }

        guard totalLength > 0 else { return [] }

        return (1...requestedCount).compactMap { index in
            let targetDistance = totalLength * Double(index) / Double(requestedCount + 1)
            return coordinate(
                atDistance: targetDistance,
                polyline: polyline,
                segmentLengths: segmentLengths
            )
        }
    }

    private static func coordinate(
        atDistance targetDistance: CLLocationDistance,
        polyline: [CLLocationCoordinate2D],
        segmentLengths: [CLLocationDistance]
    ) -> CLLocationCoordinate2D? {
        var accumulatedDistance: CLLocationDistance = 0

        for index in segmentLengths.indices {
            let segmentLength = segmentLengths[index]
            let start = polyline[index]
            let end = polyline[index + 1]
            guard segmentLength > 0 else { continue }

            if targetDistance <= accumulatedDistance + segmentLength {
                let progress = (targetDistance - accumulatedDistance) / segmentLength
                return CLLocationCoordinate2D(
                    latitude: start.latitude + (end.latitude - start.latitude) * progress,
                    longitude: start.longitude + (end.longitude - start.longitude) * progress
                )
            }
            accumulatedDistance += segmentLength
        }

        return polyline.last
    }
}
