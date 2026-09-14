import CoreLocation
import Foundation

protocol PlaceSearchService: AnyObject {
    func search(
        keyword: String,
        city: String?,
        completion: @escaping (Result<[PlaceSearchResult], Error>) -> Void
    )

    func cancel()
}
