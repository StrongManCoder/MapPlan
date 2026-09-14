import Foundation

struct CameraRemotePage {
    let cameras: [CameraPosition]
    let deletedSourceIDs: [String]
    let nextCursor: String?
    let hasMore: Bool
    let snapshotDate: Date?
    let serverDate: Date?
}

enum CameraRemoteServiceError: LocalizedError {
    case notConfigured
    case invalidURL
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "尚未配置线上摄像头 API。"
        case .invalidURL:
            return "线上摄像头 API 地址无效。"
        case .invalidResponse:
            return "线上摄像头 API 返回了无法识别的数据。"
        case .server(let message):
            return message
        }
    }
}

final class CameraRemoteService {
    private struct RemoteCameraRecord: Decodable {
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
        let createdAt: String
        let updatedAt: String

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
            case updatedAt = "updated_at"
        }

        func makeCamera() throws -> CameraPosition {
            guard (-180...180).contains(longitude), (-90...90).contains(latitude),
                  let createdDate = CameraRemoteService.parseDate(createdAt),
                  let updatedDate = CameraRemoteService.parseDate(updatedAt) else {
                throw CameraRemoteServiceError.invalidResponse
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
                createdAt: createdDate,
                updatedAt: updatedDate
            )
        }
    }

    private struct RemotePage: Decodable {
        let data: [RemoteCameraRecord]
        let deletedSourceIDs: [String]?
        let nextCursor: String?
        let hasMore: Bool
        let snapshotAt: String?
        let serverTime: String?

        enum CodingKeys: String, CodingKey {
            case data
            case deletedSourceIDs = "deleted_source_ids"
            case nextCursor = "next_cursor"
            case hasMore = "has_more"
            case snapshotAt = "snapshot_at"
            case serverTime = "server_time"
        }

        func makePage() throws -> CameraRemotePage {
            CameraRemotePage(
                cameras: try data.map { try $0.makeCamera() },
                deletedSourceIDs: deletedSourceIDs ?? [],
                nextCursor: nextCursor,
                hasMore: hasMore,
                snapshotDate: snapshotAt.flatMap(CameraRemoteService.parseDate),
                serverDate: serverTime.flatMap(CameraRemoteService.parseDate)
            )
        }
    }

    private let session: URLSession
    private let baseURL: URL?

    init(
        baseURL: URL? = CameraRemoteService.configuredBaseURL(),
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.session = session
    }

    var isConfigured: Bool {
        baseURL != nil
    }

    func fetchCameras(
        cursor: String?,
        snapshot: String?,
        completion: @escaping (Result<CameraRemotePage, Error>) -> Void
    ) {
        var queryItems = [
            URLQueryItem(name: "limit", value: "500")
        ]
        if let cursor {
            queryItems.append(URLQueryItem(name: "cursor", value: cursor))
        }
        if let snapshot {
            queryItems.append(URLQueryItem(name: "snapshot", value: snapshot))
        }
        performRequest(path: "api/v1/cameras", queryItems: queryItems) { result in
            completion(result.flatMap { page in
                do {
                    return .success(try page.makePage())
                } catch {
                    return .failure(error)
                }
            })
        }
    }

    func fetchChanges(
        since: Date,
        cursor: String?,
        snapshot: String?,
        completion: @escaping (Result<CameraRemotePage, Error>) -> Void
    ) {
        var queryItems = [
            URLQueryItem(name: "since", value: Self.iso8601String(since)),
            URLQueryItem(name: "limit", value: "500")
        ]
        if let cursor {
            queryItems.append(URLQueryItem(name: "cursor", value: cursor))
        }
        if let snapshot {
            queryItems.append(URLQueryItem(name: "snapshot", value: snapshot))
        }
        performRequest(path: "api/v1/cameras/changes", queryItems: queryItems) { result in
            completion(result.flatMap { page in
                do {
                    return .success(try page.makePage())
                } catch {
                    return .failure(error)
                }
            })
        }
    }

    private func performRequest(
        path: String,
        queryItems: [URLQueryItem],
        completion: @escaping (Result<RemotePage, Error>) -> Void
    ) {
        guard let baseURL else {
            completion(.failure(CameraRemoteServiceError.notConfigured))
            return
        }
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else {
            completion(.failure(CameraRemoteServiceError.invalidURL))
            return
        }
        components.queryItems = queryItems
        guard let url = components.url else {
            completion(.failure(CameraRemoteServiceError.invalidURL))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        session.dataTask(with: request) { data, response, error in
            if let error {
                completion(.failure(error))
                return
            }
            guard let httpResponse = response as? HTTPURLResponse,
                  let data else {
                completion(.failure(CameraRemoteServiceError.invalidResponse))
                return
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                let message = (try? JSONSerialization.jsonObject(with: data))
                    .flatMap { ($0 as? [String: Any])?["error"] as? String }
                    ?? "线上摄像头 API 请求失败（\(httpResponse.statusCode)）。"
                completion(.failure(CameraRemoteServiceError.server(message)))
                return
            }
            do {
                let page = try JSONDecoder().decode(RemotePage.self, from: data)
                completion(.success(page))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    private static func configuredBaseURL() -> URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CameraAPIBaseURL") as? String else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else {
            return nil
        }
        return url
    }

    private static func parseDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [
            .withInternetDateTime,
            .withFractionalSeconds
        ]
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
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
