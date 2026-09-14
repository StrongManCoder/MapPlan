import Foundation

extension Notification.Name {
    static let cameraDataDidSync = Notification.Name("MapPlanPro.cameraDataDidSync")
    static let cameraSyncDidFail = Notification.Name("MapPlanPro.cameraSyncDidFail")
}

final class CameraSyncCoordinator {
    static let shared = CameraSyncCoordinator()

    private let database = CameraDatabase.shared
    private let remoteService = CameraRemoteService()
    private var isSyncing = false
    private var pendingCompletions: [(Result<Void, Error>) -> Void] = []
    private let workQueue = DispatchQueue(label: "MapPlanPro.camera-sync", qos: .utility)

    private init() {}

    var isConfigured: Bool {
        remoteService.isConfigured
    }

    func syncIfConfigured(completion: ((Result<Void, Error>) -> Void)? = nil) {
        guard remoteService.isConfigured else {
            completion?(.success(()))
            return
        }
        if let completion {
            pendingCompletions.append(completion)
        }
        guard !isSyncing else { return }
        isSyncing = true

        workQueue.async { [weak self] in
            self?.startSync()
        }
    }

    private func startSync() {
        do {
            let lastSync = try database.remoteSyncDate()
            if let lastSync {
                fetchChanges(since: lastSync)
            } else {
                fetchFullSnapshot()
            }
        } catch {
            finish(.failure(error))
        }
    }

    private func fetchFullSnapshot(
        cursor: String? = nil,
        snapshot: String? = nil,
        cameras: [CameraPosition] = []
    ) {
        remoteService.fetchCameras(cursor: cursor, snapshot: snapshot) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.finish(.failure(error))
            case .success(let page):
                let allCameras = cameras + page.cameras
                if page.hasMore, let nextCursor = page.nextCursor {
                    self.fetchFullSnapshot(
                        cursor: nextCursor,
                        snapshot: snapshot ?? page.snapshotDate.map(Self.iso8601String),
                        cameras: allCameras
                    )
                    return
                }
                self.workQueue.async {
                    do {
                        try self.database.replaceWithRemoteSnapshot(allCameras)
                        if let serverDate = page.snapshotDate ?? page.serverDate {
                            try self.database.setRemoteSyncDate(serverDate)
                        }
                        self.finish(.success(()))
                    } catch {
                        self.finish(.failure(error))
                    }
                }
            }
        }
    }

    private func fetchChanges(
        since: Date,
        cursor: String? = nil,
        snapshot: String? = nil,
        cameras: [CameraPosition] = [],
        deletedSourceIDs: [String] = []
    ) {
        remoteService.fetchChanges(since: since, cursor: cursor, snapshot: snapshot) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.finish(.failure(error))
            case .success(let page):
                let allCameras = cameras + page.cameras
                let allDeletedIDs = deletedSourceIDs + page.deletedSourceIDs
                if page.hasMore, let nextCursor = page.nextCursor {
                    self.fetchChanges(
                        since: since,
                        cursor: nextCursor,
                        snapshot: snapshot ?? page.serverDate.map(Self.iso8601String),
                        cameras: allCameras,
                        deletedSourceIDs: allDeletedIDs
                    )
                    return
                }
                self.workQueue.async {
                    do {
                        try self.database.upsertRemoteCameras(allCameras)
                        try self.database.removeRemoteCameras(sourceIDs: allDeletedIDs)
                        if let serverDate = page.serverDate {
                            try self.database.setRemoteSyncDate(serverDate)
                        }
                        self.finish(.success(()))
                    } catch {
                        self.finish(.failure(error))
                    }
                }
            }
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isSyncing = false
            let completions = self.pendingCompletions
            self.pendingCompletions.removeAll()
            completions.forEach { $0(result) }

            switch result {
            case .success:
                NotificationCenter.default.post(name: .cameraDataDidSync, object: nil)
            case .failure(let error):
                NotificationCenter.default.post(name: .cameraSyncDidFail, object: error)
            }
        }
    }

    private static func iso8601String(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [
            .withInternetDateTime,
            .withFractionalSeconds
        ]
        return formatter.string(from: date)
    }
}
