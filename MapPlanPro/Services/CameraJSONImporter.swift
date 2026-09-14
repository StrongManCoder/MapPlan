import Foundation

struct CameraJSONImportResult {
    let cameras: [CameraPosition]
    let invalidCount: Int
    let duplicateCount: Int
    let totalCount: Int
    let format: CameraJSONImportFormat
}

enum CameraJSONImportFormat {
    case networkAPI
    case databaseExport

    var displayName: String {
        switch self {
        case .networkAPI:
            return "网络接口 JSON"
        case .databaseExport:
            return "本地数据库导出 JSON"
        }
    }
}

enum CameraJSONImportError: LocalizedError {
    case emptyInput
    case invalidJSON
    case unsupportedFormat

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "请先粘贴摄像头 JSON 数据。"
        case .invalidJSON:
            return "JSON 格式无法解析，请检查括号、引号和逗号。"
        case .unsupportedFormat:
            return "JSON 顶层必须是摄像头数组，或包含 data 数组的对象。"
        }
    }
}

enum CameraJSONImporter {
    static func parse(_ text: String) throws -> CameraJSONImportResult {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else {
            throw CameraJSONImportError.emptyInput
        }

        guard let data = trimmedText.data(using: .utf8) else {
            throw CameraJSONImportError.invalidJSON
        }

        let jsonObject: Any
        do {
            jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw CameraJSONImportError.invalidJSON
        }

        if let object = jsonObject as? [String: Any], object["format"] != nil {
            guard object["format"] as? String == CameraDatabaseExportPayload.formatIdentifier else {
                throw CameraJSONImportError.unsupportedFormat
            }
            let cameras = try CameraDataTransfer.importDatabaseExport(trimmedText)
            return CameraJSONImportResult(
                cameras: cameras,
                invalidCount: 0,
                duplicateCount: 0,
                totalCount: cameras.count,
                format: .databaseExport
            )
        }

        let rawItems: [[String: Any]]
        if let array = jsonObject as? [[String: Any]] {
            rawItems = array
        } else if let object = jsonObject as? [String: Any],
                  let array = object["data"] as? [[String: Any]] {
            rawItems = array
        } else {
            throw CameraJSONImportError.unsupportedFormat
        }

        var cameras: [CameraPosition] = []
        var invalidCount = 0
        var duplicateCount = 0
        var sourceIDs = Set<String>()

        for item in rawItems {
            guard let longitude = firstDoubleValue(
                in: item,
                keys: ["longitude", "lng", "lon"]
            ),
                  let latitude = firstDoubleValue(
                    in: item,
                    keys: ["latitude", "lat"]
                  ),
                  (-180...180).contains(longitude),
                  (-90...90).contains(latitude) else {
                invalidCount += 1
                continue
            }

            let externalID = firstStringValue(
                in: item,
                keys: ["externalId", "externalID", "cameraId", "camera_id"]
            )
            let name = stringValue(item["name"]) ?? "未命名摄像头"
            let sourceID = makeSourceID(
                item: item,
                externalID: externalID,
                name: name,
                longitude: longitude,
                latitude: latitude
            )

            guard sourceIDs.insert(sourceID).inserted else {
                duplicateCount += 1
                continue
            }

            cameras.append(
                CameraPosition(
                    sourceID: sourceID,
                    externalID: externalID,
                    name: name,
                    longitude: longitude,
                    latitude: latitude,
                    direction: firstStringValue(in: item, keys: ["direction", "heading"]),
                    type: firstStringValue(in: item, keys: ["type", "cameraType"]),
                    dataSource: firstStringValue(in: item, keys: ["dataSource", "source"]),
                    useStatus: firstStringValue(in: item, keys: ["useStatus", "status"]),
                    zone: firstStringValue(in: item, keys: ["zone", "area"]),
                    permitZone: firstStringValue(in: item, keys: ["permitZone", "permit_zone"]),
                    district: firstStringValue(in: item, keys: ["district", "districtName"]),
                    confidence: stringValue(item["confidence"]),
                    panoID: firstStringValue(in: item, keys: ["panoId", "panoID", "pano_id"]),
                    hasPano: firstBoolValue(in: item, keys: ["hasPano", "has_pano"]),
                    createdAt: firstDateValue(
                        in: item,
                        keys: ["createDate", "createdAt", "created_at"]
                    ) ?? Date()
                )
            )
        }

        return CameraJSONImportResult(
            cameras: cameras,
            invalidCount: invalidCount,
            duplicateCount: duplicateCount,
            totalCount: rawItems.count,
            format: .networkAPI
        )
    }

    private static func makeSourceID(
        item: [String: Any],
        externalID: String?,
        name: String,
        longitude: Double,
        latitude: Double
    ) -> String {
        if let id = firstStringValue(in: item, keys: ["id", "cameraId", "camera_id"]),
           !id.isEmpty {
            return "id:\(id)"
        }

        let coordinateKey = String(format: "%.6f,%.6f", longitude, latitude)
        if let externalID, !externalID.isEmpty {
            return "external:\(externalID)|\(coordinateKey)"
        }

        return "name:\(name)|\(coordinateKey)"
    }

    private static func stringValue(_ value: Any?) -> String? {
        guard let value else { return nil }
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let string = value as? String {
            return Double(string.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func firstStringValue(
        in item: [String: Any],
        keys: [String]
    ) -> String? {
        keys.lazy.compactMap { stringValue(item[$0]) }.first
    }

    private static func firstDoubleValue(
        in item: [String: Any],
        keys: [String]
    ) -> Double? {
        keys.lazy.compactMap { doubleValue(item[$0]) }.first
    }

    private static func boolValue(_ value: Any?) -> Bool {
        if let bool = value as? Bool {
            return bool
        }
        if let number = value as? NSNumber {
            return number.boolValue
        }
        if let string = value as? String {
            return ["true", "1", "yes"].contains(string.lowercased())
        }
        return false
    }

    private static func dateValue(_ value: Any?) -> Date? {
        if let number = value as? NSNumber {
            let timestamp = number.doubleValue
            if timestamp > 100_000_000_000 {
                return Date(timeIntervalSince1970: timestamp / 1000)
            }
            if timestamp > 0 {
                return Date(timeIntervalSince1970: timestamp)
            }
        }

        guard let string = stringValue(value) else { return nil }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: string) {
            return date
        }

        formatter.formatOptions = [
            .withInternetDateTime,
            .withDashSeparatorInDate,
            .withColonSeparatorInTime,
            .withColonSeparatorInTimeZone,
            .withFractionalSeconds
        ]
        return formatter.date(from: string)
    }

    private static func firstDateValue(
        in item: [String: Any],
        keys: [String]
    ) -> Date? {
        keys.lazy.compactMap { dateValue(item[$0]) }.first
    }

    private static func firstBoolValue(
        in item: [String: Any],
        keys: [String]
    ) -> Bool {
        keys.lazy.map { boolValue(item[$0]) }.first(where: { $0 }) ?? false
    }
}
