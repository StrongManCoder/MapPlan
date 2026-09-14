import CoreLocation
import Foundation

enum AMapNavigationURLBuilder {
    static func navigationURL(
        destination: CLLocationCoordinate2D
    ) -> String {
        let destinationValue = coordinateValue(destination)
        return makeURL(
            host: "navi",
            queryItems: [
                URLQueryItem(name: "sourceApplication", value: "MapPlanPro"),
                URLQueryItem(name: "poiname", value: "终点"),
                URLQueryItem(name: "lat", value: destinationValue.latitude),
                URLQueryItem(name: "lon", value: destinationValue.longitude),
                URLQueryItem(name: "dev", value: "0"),
                URLQueryItem(name: "style", value: "0")
            ]
        )
    }

    static func drivingURL(
        origin: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D,
        waypoints: [CLLocationCoordinate2D] = []
    ) -> String {
        let originValue = coordinateValue(origin)
        let destinationValue = coordinateValue(destination)
        var queryItems = [
            URLQueryItem(name: "sourceApplication", value: "MapPlanPro"),
            URLQueryItem(name: "sid", value: ""),
            URLQueryItem(name: "slat", value: originValue.latitude),
            URLQueryItem(name: "slon", value: originValue.longitude),
            URLQueryItem(name: "sname", value: "起点"),
            URLQueryItem(name: "did", value: ""),
            URLQueryItem(name: "dlat", value: destinationValue.latitude),
            URLQueryItem(name: "dlon", value: destinationValue.longitude),
            URLQueryItem(name: "dname", value: "终点"),
            URLQueryItem(name: "dev", value: "0"),
            URLQueryItem(name: "t", value: "0"),
            URLQueryItem(name: "m", value: "0")
        ]

        if !waypoints.isEmpty {
            queryItems.append(URLQueryItem(name: "vian", value: String(waypoints.count)))
            queryItems.append(
                URLQueryItem(
                    name: "vialons",
                    value: waypoints.map { coordinateValue($0).longitude }.joined(separator: "|")
                )
            )
            queryItems.append(
                URLQueryItem(
                    name: "vialats",
                    value: waypoints.map { coordinateValue($0).latitude }.joined(separator: "|")
                )
            )
            queryItems.append(
                URLQueryItem(
                    name: "vianames",
                    value: waypoints.enumerated()
                        .map { "路线途经点\($0.offset + 1)" }
                        .joined(separator: "|")
                )
            )
        }

        return makeURL(
            host: "path",
            queryItems: queryItems
        )
    }

    private static func makeURL(
        host: String,
        queryItems: [URLQueryItem]
    ) -> String {
        var components = URLComponents()
        components.scheme = "iosamap"
        components.host = host
        components.queryItems = queryItems
        return components.string ?? ""
    }

    private static func coordinateValue(
        _ coordinate: CLLocationCoordinate2D
    ) -> (latitude: String, longitude: String) {
        (
            latitude: String(
                format: "%.6f",
                locale: Locale(identifier: "en_US_POSIX"),
                coordinate.latitude
            ),
            longitude: String(
                format: "%.6f",
                locale: Locale(identifier: "en_US_POSIX"),
                coordinate.longitude
            )
        )
    }
}
