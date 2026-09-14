import Foundation

enum AvoidanceSafetyMode: Int, CaseIterable {
    case normal
    case adventure

    var title: String {
        switch self {
        case .normal:
            return "普通模式"
        case .adventure:
            return "冒险模式"
        }
    }
}

enum NavigationSettings {
    private enum Key {
        static let splitRouteIntoWaypoints = "navigation.splitRouteIntoWaypoints"
        static let waypointCount = "navigation.waypointCount"
        static let avoidanceSafetyMode = "navigation.avoidanceSafetyMode"
        static let normalAvoidanceRadiusMeters = "navigation.normalAvoidanceRadiusMeters"
        static let adventureAvoidanceRadiusMeters = "navigation.adventureAvoidanceRadiusMeters"
    }

    static let minimumAvoidanceRadiusMeters = 1.0
    static let maximumAvoidanceRadiusMeters = 1000.0

    static var splitRouteIntoWaypoints: Bool {
        get {
            guard UserDefaults.standard.object(forKey: Key.splitRouteIntoWaypoints) != nil else {
                return true
            }
            return UserDefaults.standard.bool(forKey: Key.splitRouteIntoWaypoints)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Key.splitRouteIntoWaypoints)
        }
    }

    static var waypointCount: Int {
        get {
            let savedValue = UserDefaults.standard.integer(forKey: Key.waypointCount)
            return [8, 15].contains(savedValue) ? savedValue : 15
        }
        set {
            UserDefaults.standard.set([8, 15].contains(newValue) ? newValue : 15, forKey: Key.waypointCount)
        }
    }

    static var avoidanceSafetyMode: AvoidanceSafetyMode {
        get {
            let savedValue = UserDefaults.standard.integer(forKey: Key.avoidanceSafetyMode)
            return AvoidanceSafetyMode(rawValue: savedValue) ?? .normal
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Key.avoidanceSafetyMode)
        }
    }

    static var normalAvoidanceRadiusMeters: Double {
        get {
            radius(
                forKey: Key.normalAvoidanceRadiusMeters,
                defaultValue: 20
            )
        }
        set {
            guard newValue.isFinite else { return }
            UserDefaults.standard.set(
                clampedRadius(newValue),
                forKey: Key.normalAvoidanceRadiusMeters
            )
        }
    }

    static var adventureAvoidanceRadiusMeters: Double {
        get {
            radius(
                forKey: Key.adventureAvoidanceRadiusMeters,
                defaultValue: 10
            )
        }
        set {
            guard newValue.isFinite else { return }
            UserDefaults.standard.set(
                clampedRadius(newValue),
                forKey: Key.adventureAvoidanceRadiusMeters
            )
        }
    }

    static var activeAvoidanceRadiusMeters: Double {
        switch avoidanceSafetyMode {
        case .normal:
            return normalAvoidanceRadiusMeters
        case .adventure:
            return adventureAvoidanceRadiusMeters
        }
    }

    static func formattedRadius(_ value: Double) -> String {
        value.rounded() == value
            ? String(Int(value))
            : String(format: "%.1f", value)
    }

    private static func radius(forKey key: String, defaultValue: Double) -> Double {
        guard UserDefaults.standard.object(forKey: key) != nil else {
            return defaultValue
        }
        let savedValue = UserDefaults.standard.double(forKey: key)
        guard savedValue.isFinite, savedValue >= minimumAvoidanceRadiusMeters else {
            return defaultValue
        }
        return min(savedValue, maximumAvoidanceRadiusMeters)
    }

    private static func clampedRadius(_ value: Double) -> Double {
        return min(
            max(value, minimumAvoidanceRadiusMeters),
            maximumAvoidanceRadiusMeters
        )
    }
}
