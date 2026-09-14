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
        district, confidence, pano_id, has_pano, created_at, updated_at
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
                    updated_at REAL NOT NULL DEFAULT 0,
                    deleted_at REAL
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
            if !columns.contains(where: { $0.name == "deleted_at" }) {
                try database.execute(sql: """
                    ALTER TABLE camera_positions ADD COLUMN deleted_at REAL
                """)
            }
            try database.execute(sql: """
                CREATE TABLE IF NOT EXISTS camera_sync_metadata (
                    key TEXT PRIMARY KEY NOT NULL,
                    value TEXT
                )
            """)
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
                            district, confidence, pano_id, has_pano, created_at, updated_at, deleted_at
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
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
                        camera.updatedAt.timeIntervalSince1970,
                        nil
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
                        district, confidence, pano_id, has_pano, created_at, updated_at, deleted_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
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
                    camera.updatedAt.timeIntervalSince1970,
                    nil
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
                        WHERE deleted_at IS NULL
                        ORDER BY updated_at DESC, name COLLATE NOCASE ASC
                    """
                ).map(makeCamera(from:))
            }

            return try Row.fetchAll(
                database,
                sql: """
                    SELECT \(cameraColumns)
                    FROM camera_positions
                    WHERE deleted_at IS NULL
                      AND name LIKE ?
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
                      AND deleted_at IS NULL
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
            try Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM camera_positions WHERE deleted_at IS NULL"
            ) ?? 0
        }
    }

    func upsertRemoteCameras(_ cameras: [CameraPosition]) throws {
        guard !cameras.isEmpty else { return }
        try databaseQueue.write { database in
            for camera in cameras {
                try database.execute(
                    sql: """
                        INSERT INTO camera_positions (
                            source_id, external_id, name, longitude, latitude,
                            direction, type, data_source, use_status, zone, permit_zone,
                            district, confidence, pano_id, has_pano, created_at, updated_at, deleted_at
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
                        ON CONFLICT(source_id) DO UPDATE SET
                            external_id = excluded.external_id,
                            name = excluded.name,
                            longitude = excluded.longitude,
                            latitude = excluded.latitude,
                            direction = excluded.direction,
                            type = excluded.type,
                            data_source = excluded.data_source,
                            use_status = excluded.use_status,
                            zone = excluded.zone,
                            permit_zone = excluded.permit_zone,
                            district = excluded.district,
                            confidence = excluded.confidence,
                            pano_id = excluded.pano_id,
                            has_pano = excluded.has_pano,
                            created_at = excluded.created_at,
                            updated_at = excluded.updated_at,
                            deleted_at = NULL
                    """,
                    arguments: remoteArguments(for: camera)
                )
            }
        }
    }

    func removeRemoteCameras(sourceIDs: [String]) throws {
        guard !sourceIDs.isEmpty else { return }
        try databaseQueue.write { database in
            for sourceID in sourceIDs {
                try database.execute(
                    sql: """
                        UPDATE camera_positions
                        SET deleted_at = ?, updated_at = ?
                        WHERE source_id = ?
                    """,
                    arguments: [Date().timeIntervalSince1970, Date().timeIntervalSince1970, sourceID]
                )
            }
        }
    }

    func replaceWithRemoteSnapshot(_ cameras: [CameraPosition]) throws {
        try databaseQueue.write { database in
            try database.inTransaction {
                try database.execute(sql: "DELETE FROM camera_positions")
                for camera in cameras {
                    try database.execute(
                        sql: """
                            INSERT INTO camera_positions (
                                source_id, external_id, name, longitude, latitude,
                                direction, type, data_source, use_status, zone, permit_zone,
                                district, confidence, pano_id, has_pano, created_at, updated_at, deleted_at
                            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL)
                        """,
                        arguments: remoteArguments(for: camera)
                    )
                }
                return .commit
            }
        }
    }

    func remoteSyncDate() throws -> Date? {
        try databaseQueue.read { database in
            guard let value = try String.fetchOne(
                database,
                sql: "SELECT value FROM camera_sync_metadata WHERE key = ?",
                arguments: ["last_remote_sync"]
            ) else {
                return nil
            }
            return Date(timeIntervalSince1970: Double(value) ?? 0)
        }
    }

    func setRemoteSyncDate(_ date: Date) throws {
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO camera_sync_metadata (key, value)
                    VALUES (?, ?)
                    ON CONFLICT(key) DO UPDATE SET value = excluded.value
                """,
                arguments: ["last_remote_sync", String(date.timeIntervalSince1970)]
            )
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
            createdAt: Date(timeIntervalSince1970: row["created_at"]),
            updatedAt: Date(timeIntervalSince1970: row["updated_at"])
        )
    }

    private func remoteArguments(for camera: CameraPosition) -> StatementArguments {
        let values: [(any DatabaseValueConvertible)?] = [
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
            camera.updatedAt.timeIntervalSince1970
        ]
        return StatementArguments(values)
    }
}
