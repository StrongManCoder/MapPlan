import Foundation
import GRDB

struct CameraImportStatistics {
    let insertedCount: Int
    let duplicateCount: Int
    let invalidCount: Int
}

final class CameraDatabase {
    static let shared = CameraDatabase()

    private let databaseQueue: DatabaseQueue
    private let cameraColumns = """
        source_id, external_id, name, longitude, latitude,
        direction, type, data_source, use_status, zone, permit_zone,
        district, confidence, pano_id, has_pano, created_at
    """

    private init() {
        do {
            let databaseURL = try FileManager.default
                .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("camera_positions.sqlite")
            databaseQueue = try DatabaseQueue(path: databaseURL.path)
            try migrate()
        } catch {
            fatalError("无法初始化摄像头数据库: \(error)")
        }
    }

    private func migrate() throws {
        try databaseQueue.write { database in
            try database.execute(sql: """
                CREATE TABLE IF NOT EXISTS camera_positions (
                    source_id TEXT PRIMARY KEY NOT NULL,
                    external_id TEXT,
                    name TEXT NOT NULL,
                    longitude REAL NOT NULL,
                    latitude REAL NOT NULL,
                    direction TEXT,
                    type TEXT,
                    data_source TEXT,
                    use_status TEXT,
                    zone TEXT,
                    permit_zone TEXT,
                    district TEXT,
                    confidence TEXT,
                    pano_id TEXT,
                    has_pano INTEGER NOT NULL DEFAULT 0,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL DEFAULT 0
                )
            """)
            let columns = try database.columns(in: "camera_positions")
            if !columns.contains(where: { $0.name == "permit_zone" }) {
                try database.execute(sql: """
                    ALTER TABLE camera_positions ADD COLUMN permit_zone TEXT
                """)
            }
            if !columns.contains(where: { $0.name == "updated_at" }) {
                try database.execute(sql: """
                    ALTER TABLE camera_positions ADD COLUMN updated_at REAL NOT NULL DEFAULT 0
                """)
                try database.execute(sql: """
                    UPDATE camera_positions
                    SET updated_at = created_at
                    WHERE updated_at = 0
                """)
            }
            try database.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_camera_positions_coordinate
                ON camera_positions(latitude, longitude)
            """)
            try database.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_camera_positions_external_id
                ON camera_positions(external_id)
            """)
        }
    }

    func importCameras(_ cameras: [CameraPosition]) throws -> CameraImportStatistics {
        try databaseQueue.write { database in
            var insertedCount = 0
            var duplicateCount = 0

            for camera in cameras {
                let existingCount = try Int.fetchOne(
                    database,
                    sql: "SELECT COUNT(*) FROM camera_positions WHERE source_id = ?",
                    arguments: [camera.sourceID]
                ) ?? 0

                if existingCount > 0 {
                    duplicateCount += 1
                    continue
                }

                try database.execute(
                    sql: """
                        INSERT INTO camera_positions (
                            source_id, external_id, name, longitude, latitude,
                            direction, type, data_source, use_status, zone, permit_zone,
                            district, confidence, pano_id, has_pano, created_at, updated_at
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    arguments: [
                        camera.sourceID,
                        camera.externalID,
                        camera.name,
                        camera.longitude,
                        camera.latitude,
                        camera.direction,
                        camera.type,
                        camera.dataSource,
                        camera.useStatus,
                        camera.zone,
                        camera.permitZone,
                        camera.district,
                        camera.confidence,
                        camera.panoID,
                        camera.hasPano ? 1 : 0,
                        camera.createdAt.timeIntervalSince1970,
                        camera.createdAt.timeIntervalSince1970
                    ]
                )
                insertedCount += 1
            }

            return CameraImportStatistics(
                insertedCount: insertedCount,
                duplicateCount: duplicateCount,
                invalidCount: 0
            )
        }
    }

    func insertCamera(_ camera: CameraPosition) throws {
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO camera_positions (
                        source_id, external_id, name, longitude, latitude,
                        direction, type, data_source, use_status, zone, permit_zone,
                        district, confidence, pano_id, has_pano, created_at, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    camera.sourceID,
                    camera.externalID,
                    camera.name,
                    camera.longitude,
                    camera.latitude,
                    camera.direction,
                    camera.type,
                    camera.dataSource,
                    camera.useStatus,
                    camera.zone,
                    camera.permitZone,
                    camera.district,
                    camera.confidence,
                    camera.panoID,
                    camera.hasPano ? 1 : 0,
                    camera.createdAt.timeIntervalSince1970,
                    camera.createdAt.timeIntervalSince1970
                ]
            )
        }
    }

    func fetchAll(nameContains: String? = nil) throws -> [CameraPosition] {
        try databaseQueue.read { database in
            let keyword = nameContains?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if keyword.isEmpty {
                return try Row.fetchAll(
                    database,
                    sql: """
                        SELECT \(cameraColumns)
                        FROM camera_positions
                        ORDER BY updated_at DESC, name COLLATE NOCASE ASC
                    """
                ).map(makeCamera(from:))
            }

            return try Row.fetchAll(
                database,
                sql: """
                    SELECT \(cameraColumns)
                    FROM camera_positions
                    WHERE name LIKE ?
                    ORDER BY updated_at DESC, name COLLATE NOCASE ASC
                """,
                arguments: ["%\(keyword)%"]
            ).map(makeCamera(from:))
        }
    }

    func fetchAllNear(
        latitude: Double,
        longitude: Double,
        latitudeDelta: Double,
        longitudeDelta: Double,
        includeDiscarded: Bool = true,
        limit: Int? = nil
    ) throws -> [CameraPosition] {
        let minLatitude = latitude - abs(latitudeDelta)
        let maxLatitude = latitude + abs(latitudeDelta)
        let minLongitude = longitude - abs(longitudeDelta)
        let maxLongitude = longitude + abs(longitudeDelta)
        let limitClause = limit.map { "LIMIT \(max(1, min($0, 2_000)))" } ?? ""
        let orderClause = limit == nil
            ? "ORDER BY name COLLATE NOCASE ASC"
            : """
                ORDER BY
                    ((latitude - ?) * (latitude - ?))
                    + ((longitude - ?) * (longitude - ?)) ASC
            """
        var arguments = StatementArguments([
            minLatitude,
            maxLatitude,
            minLongitude,
            maxLongitude
        ])
        if limit != nil {
            _ = arguments.append(contentsOf: StatementArguments([
                latitude,
                latitude,
                longitude,
                longitude
            ]))
        }

        return try databaseQueue.read { database in
            let discardedCondition = includeDiscarded
                ? ""
                : "AND (use_status IS NULL OR LOWER(TRIM(use_status)) <> 'discarded')"
            return try Row.fetchAll(
                database,
                sql: """
                    SELECT \(cameraColumns)
                    FROM camera_positions
                    WHERE latitude BETWEEN ? AND ?
                      AND longitude BETWEEN ? AND ?
                      \(discardedCondition)
                    \(orderClause)
                    \(limitClause)
                """,
                arguments: arguments
            ).map(makeCamera(from:))
        }
    }

    func delete(sourceID: String) throws {
        try databaseQueue.write { database in
            try database.execute(
                sql: "DELETE FROM camera_positions WHERE source_id = ?",
                arguments: [sourceID]
            )
        }
    }

    func markDiscarded(sourceID: String, updatedAt: Date = Date()) throws {
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    UPDATE camera_positions
                    SET use_status = ?, updated_at = ?
                    WHERE source_id = ?
                """,
                arguments: [
                    "discarded",
                    updatedAt.timeIntervalSince1970,
                    sourceID
                ]
            )
        }
    }

    func deleteAll() throws {
        try databaseQueue.write { database in
            try database.execute(sql: "DELETE FROM camera_positions")
        }
    }

    func count() throws -> Int {
        try databaseQueue.read { database in
            try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM camera_positions") ?? 0
        }
    }

    private func makeCamera(from row: Row) -> CameraPosition {
        CameraPosition(
            sourceID: row["source_id"],
            externalID: row["external_id"],
            name: row["name"],
            longitude: row["longitude"],
            latitude: row["latitude"],
            direction: row["direction"],
            type: row["type"],
            dataSource: row["data_source"],
            useStatus: row["use_status"],
            zone: row["zone"],
            permitZone: row["permit_zone"],
            district: row["district"],
            confidence: row["confidence"],
            panoID: row["pano_id"],
            hasPano: (row["has_pano"] as Int) == 1,
            createdAt: Date(timeIntervalSince1970: row["created_at"])
        )
    }
}
