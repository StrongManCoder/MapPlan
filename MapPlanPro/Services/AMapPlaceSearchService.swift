import AMapSearchKit
import CoreLocation
import Foundation

enum AMapPlaceSearchError: LocalizedError {
    case emptyKeyword
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .emptyKeyword:
            return "请输入地点名称或地址。"
        case .emptyResult:
            return "没有找到匹配的地点。"
        }
    }
}

final class AMapPlaceSearchService: NSObject, PlaceSearchService, AMapSearchDelegate {
    private let searchAPI: AMapSearchAPI
    private var completion: ((Result<[PlaceSearchResult], Error>) -> Void)?

    override init() {
        searchAPI = AMapSearchAPI()
        super.init()
        searchAPI.delegate = self
        searchAPI.timeout = 20
    }

    func search(
        keyword: String,
        city: String? = nil,
        completion: @escaping (Result<[PlaceSearchResult], Error>) -> Void
    ) {
        let keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else {
            completion(.failure(AMapPlaceSearchError.emptyKeyword))
            return
        }

        searchAPI.cancelAllRequests()
        self.completion = completion

        let request = AMapPOIKeywordsSearchRequest()
        request.keywords = keyword
        if let city, !city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.city = city
        } else {
            request.city = "全国"
        }
        request.cityLimit = false
        request.offset = 20
        request.page = 1
        request.sortrule = 1
        searchAPI.aMapPOIKeywordsSearch(request)
    }

    func cancel() {
        completion = nil
        searchAPI.cancelAllRequests()
    }

    func aMapSearchRequest(_ request: Any!, didFailWithError error: Error!) {
        completion?(.failure(error ?? AMapPlaceSearchError.emptyResult))
        completion = nil
    }

    func onPOISearchDone(
        _ request: AMapPOISearchBaseRequest!,
        response: AMapPOISearchResponse!
    ) {
        let results = (response?.pois ?? []).compactMap { poi -> PlaceSearchResult? in
            guard let location = poi.location else { return nil }

            let id = (poi.uid?.isEmpty == false ? poi.uid : nil) ?? UUID().uuidString
            let name = (poi.name?.isEmpty == false ? poi.name : nil) ?? "未命名地点"
            let addressParts = [
                poi.city,
                poi.district,
                poi.address
            ]
            .compactMap { value -> String? in
                guard let value, !value.isEmpty else { return nil }
                return value
            }

            return PlaceSearchResult(
                id: id,
                name: name,
                address: addressParts.isEmpty ? "暂无详细地址" : addressParts.joined(separator: " "),
                coordinate: CLLocationCoordinate2D(
                    latitude: CLLocationDegrees(location.latitude),
                    longitude: CLLocationDegrees(location.longitude)
                )
            )
        }

        if results.isEmpty {
            completion?(.failure(AMapPlaceSearchError.emptyResult))
        } else {
            completion?(.success(results))
        }
        completion = nil
    }
}
