import Foundation

private let decadeYears = 10
private let libraryTypes = ["Movie", "Series", "Video"]
private let searchTypes = libraryTypes + ["Episode"]

public enum SortOption: String, CaseIterable, Hashable {
    case name
    case added
    case released
    case rating

    public var label: String {
        switch self {
        case .name: return "A to Z"
        case .added: return "Recently added"
        case .released: return "Release date"
        case .rating: return "Rating"
        }
    }

    var sortBy: String {
        switch self {
        case .name: return "SortName"
        case .added: return "DateCreated"
        case .released: return "PremiereDate"
        case .rating: return "CommunityRating"
        }
    }

    var order: String {
        self == .name ? "Ascending" : "Descending"
    }
}

/// The state of the filter chips. The default value means "show everything, A to Z".
public struct ItemFilter: Equatable, Hashable {
    public var types: Set<String>
    public var unwatched: Bool
    public var favorites: Bool
    public var genre: String?
    public var decade: Int?
    public var sort: SortOption

    public init(
        types: Set<String> = [],
        unwatched: Bool = false,
        favorites: Bool = false,
        genre: String? = nil,
        decade: Int? = nil,
        sort: SortOption = .name
    ) {
        self.types = types
        self.unwatched = unwatched
        self.favorites = favorites
        self.genre = genre
        self.decade = decade
        self.sort = sort
    }

    public func toggling(type: String) -> ItemFilter {
        var changed = self
        if types.contains(type) {
            changed.types.remove(type)
        } else {
            changed.types.insert(type)
        }
        return changed
    }
}

/// Everything that decides which items a grid shows. A nil parent means the whole server.
public struct BrowseQuery: Equatable, Hashable {
    public var parentId: String?
    public var term: String
    public var filter: ItemFilter
    public var music: Bool

    public init(parentId: String?, term: String = "", filter: ItemFilter = ItemFilter(), music: Bool = false) {
        self.parentId = parentId
        self.term = term
        self.filter = filter
        self.music = music
    }

    var trimmedTerm: String {
        term.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Translates the chips and search text into the query parameters of Emby's Items endpoint.
public func browseParameters(_ query: BrowseQuery) -> [String: String] {
    let filter = query.filter
    var result = [
        "Recursive": "true",
        "IncludeItemTypes": itemTypes(query).joined(separator: ","),
        "SortBy": filter.sort.sortBy,
        "SortOrder": filter.sort.order,
    ]
    result["ParentId"] = query.parentId
    result["SearchTerm"] = query.trimmedTerm.isEmpty ? nil : query.trimmedTerm
    let status = statusFilters(filter)
    result["Filters"] = status.isEmpty ? nil : status.joined(separator: ",")
    result["Genres"] = filter.genre
    result["Years"] = filter.decade.map { decade in (decade..<decade + decadeYears).map { "\($0)" }.joined(separator: ",") }
    return result
}

private func itemTypes(_ query: BrowseQuery) -> [String] {
    if query.music { return ["MusicAlbum"] }
    if !query.filter.types.isEmpty { return query.filter.types.sorted() }
    return query.trimmedTerm.isEmpty ? libraryTypes : searchTypes
}

private func statusFilters(_ filter: ItemFilter) -> [String] {
    [filter.unwatched ? "IsUnplayed" : nil, filter.favorites ? "IsFavorite" : nil].compactMap { $0 }
}

/// The chips a grid offers, as a label and the value it stands for.
public let typeChips = [("Movies", "Movie"), ("Shows", "Series"), ("Episodes", "Episode")]
public let decadeChoices = stride(from: 2020, through: 1950, by: -10).map { ("\($0)s", $0) }
public let sortChoices = SortOption.allCases.filter { $0 != .name }

/// The episode that follows the current one in a list that is already in viewing order.
public func nextAfter(_ episodes: [Item], currentId: String) -> Item? {
    guard let position = episodes.firstIndex(where: { $0.id == currentId }) else { return nil }
    return position + 1 < episodes.count ? episodes[position + 1] : nil
}

/// The episode to offer on a show's page: the first one not yet watched.
public func nextUnwatched(_ episodes: [Item]) -> Item? {
    episodes.first { $0.userData?.played != true }
}
