import Foundation

struct CameraDatabaseExportPayload: Codable {
    static let formatIdentifier = "MapPlanPro.camera_database"
    static let currentVersion = 1

    let format: String
    let version: Int
    let exportedAt: Date
    let cameras: [CameraDatabaseExportRecord]

    init(cameras: [CameraPosition], exportedAt: Date = Date()) {
        format = Self.formatIdentifier
        version = Self.currentVersion
        self.exportedAt = exportedAt
        self.cameras = cameras.map(CameraDatabaseExportRecord.init(camera:))
    }
}

struct CameraDatabaseExportRecord: Codable {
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

    init(camera: CameraPosition) {
        sourceID = camera.sourceID
        externalID = camera.externalID
        name = camera.name
        longitude = camera.longitude
        latitude = camera.latitude
        direction = camera.direction
        type = camera.type
        dataSource = camera.dataSource
        useStatus = camera.useStatus
        zone = camera.zone
        permitZone = camera.permitZone
        district = camera.district
        confidence = camera.confidence
        panoID = camera.panoID
        hasPano = camera.hasPano
        createdAt = camera.createdAt
    }

    enum CodingKeys: String, CodingKey {
        case sourceID = "source_id"
        case externalID = "external_id"
        case name
        case longitude
        case latitude
        case direction
        case type
        case dataSource = "data_source"
        case useStatus = "use_status"
        case zone
        case permitZone = "permit_zone"
        case district
        case confidence
        case panoID = "pano_id"
        case hasPano = "has_pano"
        case createdAt = "created_at"
    }

    func makeCamera() throws -> CameraPosition {
        guard !sourceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (-180...180).contains(longitude),
              (-90...90).contains(latitude) else {
            throw CameraDatabaseExportError.invalidCameraRecord
        }

        return CameraPosition(
            sourceID: sourceID,
            externalID: externalID,
            name: name,
            longitude: longitude,
            latitude: latitude,
            direction: direction,
            type: type,
            dataSource: dataSource,
            useStatus: useStatus,
            zone: zone,
            permitZone: permitZone,
            district: district,
            confidence: confidence,
            panoID: panoID,
            hasPano: hasPano,
            createdAt: createdAt
        )
    }
}

enum CameraDatabaseExportError: LocalizedError {
    case invalidEnvelope
    case unsupportedVersion(Int)
    case invalidCameraRecord

    var errorDescription: String? {
        switch self {
        case .invalidEnvelope:
            return "数据库导出 JSON 的格式标识、版本或摄像头数组无效。"
        case .unsupportedVersion(let version):
            return "数据库导出 JSON 版本 v\(version) 暂不支持，请使用当前版本导出。"
        case .invalidCameraRecord:
            return "数据库导出 JSON 中存在缺少 source_id 或经纬度无效的记录。"
        }
    }
}

enum CameraDataTransfer {
    static func exportJSON(_ cameras: [CameraPosition]) throws -> String {
        let payload = CameraDatabaseExportPayload(cameras: cameras)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        guard let text = String(data: data, encoding: .utf8) else {
            throw CameraDatabaseExportError.invalidEnvelope
        }
        return text
    }

    static func importDatabaseExport(_ text: String) throws -> [CameraPosition] {
        guard let data = text.data(using: .utf8) else {
            throw CameraDatabaseExportError.invalidEnvelope
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload: CameraDatabaseExportPayload
        do {
            payload = try decoder.decode(CameraDatabaseExportPayload.self, from: data)
        } catch {
            throw CameraDatabaseExportError.invalidEnvelope
        }

        guard payload.format == CameraDatabaseExportPayload.formatIdentifier else {
            throw CameraDatabaseExportError.invalidEnvelope
        }
        guard payload.version == CameraDatabaseExportPayload.currentVersion else {
            throw CameraDatabaseExportError.unsupportedVersion(payload.version)
        }

        let cameras = try payload.cameras.map { try $0.makeCamera() }
        guard Set(cameras.map(\.sourceID)).count == cameras.count else {
            throw CameraDatabaseExportError.invalidEnvelope
        }
        return cameras
    }
}
