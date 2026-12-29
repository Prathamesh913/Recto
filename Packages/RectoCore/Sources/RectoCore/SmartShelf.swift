import Foundation

/// A saved Library filter and sort combination.
public struct SmartShelfPreset: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var filter: LibraryFilter
    public var collectionFilterID: String?
    public var ratingFilter: LibraryRatingFilter
    public var completionFilter: LibraryCompletionFilter
    public var reviewFilter: LibraryReviewFilter
    public var sort: LibrarySort
    public var ascending: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        filter: LibraryFilter = .all,
        collectionFilterID: String? = nil,
        ratingFilter: LibraryRatingFilter = .any,
        completionFilter: LibraryCompletionFilter = .any,
        reviewFilter: LibraryReviewFilter = .any,
        sort: LibrarySort = .recentlyRead,
        ascending: Bool = false
    ) {
        self.id = id
        self.name = name
        self.filter = filter
        self.collectionFilterID = collectionFilterID
        self.ratingFilter = ratingFilter
        self.completionFilter = completionFilter
        self.reviewFilter = reviewFilter
        self.sort = sort
        self.ascending = ascending
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case filter
        case collectionFilterID
        case ratingFilter
        case completionFilter
        case reviewFilter
        case sort
        case ascending
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)

        let filterRaw = try container.decode(String.self, forKey: .filter)
        guard let decodedFilter = LibraryFilter(rawValue: filterRaw) else {
            throw DecodingError.dataCorruptedError(
                forKey: .filter,
                in: container,
                debugDescription: "Unknown library filter: \(filterRaw)"
            )
        }
        filter = decodedFilter

        collectionFilterID = try container.decodeIfPresent(String.self, forKey: .collectionFilterID)

        let ratingRaw = try container.decode(String.self, forKey: .ratingFilter)
        guard let decodedRating = LibraryRatingFilter(rawValue: ratingRaw) else {
            throw DecodingError.dataCorruptedError(
                forKey: .ratingFilter,
                in: container,
                debugDescription: "Unknown rating filter: \(ratingRaw)"
            )
        }
        ratingFilter = decodedRating

        let completionRaw = try container.decode(String.self, forKey: .completionFilter)
        guard let decodedCompletion = LibraryCompletionFilter(rawValue: completionRaw) else {
            throw DecodingError.dataCorruptedError(
                forKey: .completionFilter,
                in: container,
                debugDescription: "Unknown completion filter: \(completionRaw)"
            )
        }
        completionFilter = decodedCompletion

        let reviewRaw = try container.decode(String.self, forKey: .reviewFilter)
        guard let decodedReview = LibraryReviewFilter(rawValue: reviewRaw) else {
            throw DecodingError.dataCorruptedError(
                forKey: .reviewFilter,
                in: container,
                debugDescription: "Unknown review filter: \(reviewRaw)"
            )
        }
        reviewFilter = decodedReview

        let sortRaw = try container.decode(String.self, forKey: .sort)
        guard let decodedSort = LibrarySort(rawValue: sortRaw) else {
            throw DecodingError.dataCorruptedError(
                forKey: .sort,
                in: container,
                debugDescription: "Unknown library sort: \(sortRaw)"
            )
        }
        sort = decodedSort

        ascending = try container.decode(Bool.self, forKey: .ascending)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(filter.rawValue, forKey: .filter)
        try container.encodeIfPresent(collectionFilterID, forKey: .collectionFilterID)
        try container.encode(ratingFilter.rawValue, forKey: .ratingFilter)
        try container.encode(completionFilter.rawValue, forKey: .completionFilter)
        try container.encode(reviewFilter.rawValue, forKey: .reviewFilter)
        try container.encode(sort.rawValue, forKey: .sort)
        try container.encode(ascending, forKey: .ascending)
    }

    public func matches(
        filter: LibraryFilter,
        collectionFilterID: String?,
        ratingFilter: LibraryRatingFilter,
        completionFilter: LibraryCompletionFilter,
        reviewFilter: LibraryReviewFilter,
        sort: LibrarySort,
        ascending: Bool
    ) -> Bool {
        self.filter == filter
            && self.collectionFilterID == collectionFilterID
            && self.ratingFilter == ratingFilter
            && self.completionFilter == completionFilter
            && self.reviewFilter == reviewFilter
            && self.sort == sort
            && self.ascending == ascending
    }
}

/// Persists saved smart shelves in UserDefaults.
public final class SmartShelfStore {
    public static let storageKey = "recto.smartShelves.v1"

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [SmartShelfPreset] {
        guard
            let data = defaults.data(forKey: Self.storageKey),
            let decoded = try? decoder.decode([SmartShelfPreset].self, from: data)
        else {
            return []
        }
        return decoded
    }

    public func save(_ presets: [SmartShelfPreset]) {
        guard let data = try? encoder.encode(presets) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
