import Foundation

// Items come back in one shape whatever the server calls its fields. Emby and Jellyfin answers
// are read in EmbyMapping.swift. Plex answers are translated in PlexMapping.swift.

public struct User: Equatable {
    public var id: String
    public var name: String

    public init(id: String, name: String = "") {
        self.id = id
        self.name = name
    }
}

public struct ItemsPage: Equatable {
    public var items: [Item]
    public var totalRecordCount: Int

    public init(items: [Item] = [], totalRecordCount: Int = 0) {
        self.items = items
        self.totalRecordCount = totalRecordCount
    }
}

public struct UserData: Equatable, Hashable {
    public var playbackPositionTicks: Int
    public var played: Bool
    public var isFavorite: Bool

    public init(playbackPositionTicks: Int = 0, played: Bool = false, isFavorite: Bool = false) {
        self.playbackPositionTicks = playbackPositionTicks
        self.played = played
        self.isFavorite = isFavorite
    }
}

/// Where an item's pictures live, for servers that address pictures by path or by full web address.
public struct ArtPaths: Equatable, Hashable {
    public var poster: String?
    public var wide: String?
    public var backdrop: String?

    public init(poster: String? = nil, wide: String? = nil, backdrop: String? = nil) {
        self.poster = poster
        self.wide = wide
        self.backdrop = backdrop
    }
}

public struct RemoteTrailer: Equatable, Hashable {
    public var url: String
    public var name: String?

    public init(url: String = "", name: String? = nil) {
        self.url = url
        self.name = name
    }
}

public struct Chapter: Equatable, Hashable {
    public var startPositionTicks: Int
    public var markerType: String?

    public init(startPositionTicks: Int = 0, markerType: String? = nil) {
        self.startPositionTicks = startPositionTicks
        self.markerType = markerType
    }
}

public struct MediaStream: Equatable, Hashable {
    public var index: Int
    public var type: String
    public var language: String?
    public var displayTitle: String?
    public var width: Int?
    public var height: Int?
    public var deliveryMethod: String?
    public var deliveryUrl: String?
    public var codec: String?

    public init(
        index: Int = -1,
        type: String = "",
        language: String? = nil,
        displayTitle: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        deliveryMethod: String? = nil,
        deliveryUrl: String? = nil,
        codec: String? = nil
    ) {
        self.index = index
        self.type = type
        self.language = language
        self.displayTitle = displayTitle
        self.width = width
        self.height = height
        self.deliveryMethod = deliveryMethod
        self.deliveryUrl = deliveryUrl
        self.codec = codec
    }

    public var label: String {
        displayTitle ?? language ?? "Track \(index)"
    }
}

public struct MediaSource: Equatable, Hashable {
    public var id: String
    public var name: String?
    public var supportsDirectPlay: Bool
    public var supportsDirectStream: Bool
    public var directStreamUrl: String?
    public var transcodingUrl: String?
    public var liveStreamId: String?
    public var mediaStreams: [MediaStream]
    public var container: String?
    /// False when the server will not convert or repackage this title for the signed-in account.
    public var supportsTranscoding: Bool

    public init(
        id: String,
        name: String? = nil,
        supportsDirectPlay: Bool = false,
        supportsDirectStream: Bool = false,
        directStreamUrl: String? = nil,
        transcodingUrl: String? = nil,
        liveStreamId: String? = nil,
        mediaStreams: [MediaStream] = [],
        container: String? = nil,
        supportsTranscoding: Bool = true
    ) {
        self.id = id
        self.name = name
        self.supportsDirectPlay = supportsDirectPlay
        self.supportsDirectStream = supportsDirectStream
        self.directStreamUrl = directStreamUrl
        self.transcodingUrl = transcodingUrl
        self.liveStreamId = liveStreamId
        self.mediaStreams = mediaStreams
        self.container = container
        self.supportsTranscoding = supportsTranscoding
    }

    /// What to call this version in a list: its picture quality, plus its own name when that adds something.
    public var label: String {
        let quality = qualityName(mediaStreams.first { $0.type == "Video" }?.width ?? 0)
        let own = name == quality ? nil : name
        let parts = [quality, own].compactMap { $0 }
        return parts.isEmpty ? "Version" : parts.joined(separator: "  ")
    }
}

private let qualityByWidth = [(3800, "4K"), (1900, "1080p"), (1260, "720p"), (1, "SD")]

/// The everyday name for a picture width. Widths are used because films are often cropped in height.
public func qualityName(_ width: Int) -> String? {
    qualityByWidth.first { width >= $0.0 }?.1
}

public struct Item: Equatable, Hashable, Identifiable {
    public var id: String = ""
    public var name: String = ""
    public var type: String = ""
    public var collectionType: String?
    public var isFolder: Bool = false
    public var overview: String?
    public var seriesName: String?
    public var seriesId: String?
    public var seasonId: String?
    public var backdropImageTags: [String] = []
    public var parentBackdropItemId: String?
    public var indexNumber: Int?
    public var parentIndexNumber: Int?
    public var productionYear: Int?
    public var officialRating: String?
    public var runTimeTicks: Int?
    public var userData: UserData?
    public var albumArtist: String?
    public var albumId: String?
    public var channelNumber: String?
    public var channelId: String?
    /// Holds the program now on a channel. A list, because a value cannot hold itself.
    public var programs: [Item] = []
    public var startDate: String?
    public var endDate: String?
    public var mediaStreams: [MediaStream] = []
    /// More than one entry means the server holds several versions, such as 4K and 1080p.
    public var mediaSources: [MediaSource] = []
    public var chapters: [Chapter] = []
    /// Trailer files kept on the server beside the title.
    public var localTrailerCount: Int = 0
    /// Trailers on the web, usually on a video site.
    public var remoteTrailers: [RemoteTrailer] = []
    /// Set only for Plex, which addresses pictures and files by path.
    public var art: ArtPaths?
    public var mediaPath: String?
    /// Set only for titles from the requests server, whose pictures are full web addresses.
    public var remoteArt: ArtPaths?
    /// Set only for titles from the requests server: where the title stands there.
    public var request: RequestInfo?
    /// The day a film was released or an episode first aired, as the server sends it.
    public var premiereDate: String?
    /// The audience score out of ten.
    public var communityRating: Double?
    public var genres: [String] = []
    /// For a series, the networks it is shown on.
    public var studios: [String] = []
    /// For a series, whether it has ended or is still being made.
    public var status: String?

    public init() {}

    public init(id: String, name: String = "", type: String = "") {
        self.id = id
        self.name = name
        self.type = type
    }

    public var currentProgram: Item? {
        programs.first
    }

    /// A copy with some fields changed, for building items in one expression.
    public func with(_ change: (inout Item) -> Void) -> Item {
        var copy = self
        change(&copy)
        return copy
    }
}

/// A titled row of items, such as "Because you watched Northbound".
public struct Shelf: Equatable {
    public var title: String
    public var items: [Item]

    public init(title: String, items: [Item]) {
        self.title = title
        self.items = items
    }
}

public extension Item {
    var isEpisode: Bool {
        type == "Episode"
    }

    /// The series an episode belongs to, when the server says which. Nil for anything else.
    var ownSeriesId: String? {
        isEpisode ? seriesId : nil
    }

    /// The title to ask the server about for "More like this". An episode asks for its series.
    var similarSource: String {
        ownSeriesId ?? id
    }

    var episodeCode: String? {
        indexNumber.map { "S\(parentIndexNumber ?? 1)E\($0)" }
    }

    var resumeTicks: Int {
        userData?.playbackPositionTicks ?? 0
    }

    /// "20 min left" for something started, otherwise its length.
    var timeLeft: String {
        guard let total = runTimeTicks else { return "" }
        return resumeTicks > 0 ? "\(formatRuntime(total - resumeTicks)) left" : formatRuntime(total)
    }

    /// How far through the item the user is, from 0 to 1.
    var progress: Double {
        guard let total = runTimeTicks, total > 0 else { return 0 }
        return min(1, max(0, Double(resumeTicks) / Double(total)))
    }

    var title: String {
        guard isEpisode else { return name }
        let series = [seriesName, episodeCode].compactMap { $0 }.joined(separator: " ")
        return series.isEmpty ? name : series
    }
}

/// The space between facts on one line.
public let factGap = "     "

/// What was picked on the title page before playing. -1 leaves a stream to the server, and an
/// empty version means the first one the server lists.
public struct TrackChoice: Equatable, Hashable {
    public var audioIndex: Int
    public var subtitleIndex: Int
    public var version: String
    /// Ask the server for a converted stream even if the device says it can play the original.
    public var convert: Bool
    /// Picked in the player. 0 keeps the original. Anything else has the server scale the picture down to fit.
    public var maxHeight: Int
    /// Picked in the player. 0 keeps the original. Anything else has the server drop frames to fit.
    public var maxFrameRate: Int

    public init(
        audioIndex: Int = serverPicks,
        subtitleIndex: Int = serverPicks,
        version: String = "",
        convert: Bool = false,
        maxHeight: Int = 0,
        maxFrameRate: Int = 0
    ) {
        self.audioIndex = audioIndex
        self.subtitleIndex = subtitleIndex
        self.version = version
        self.convert = convert
        self.maxHeight = maxHeight
        self.maxFrameRate = maxFrameRate
    }

    /// Limits are named by height, and applied by width because films are often cropped in height.
    public var maxWidth: Int {
        maxHeight * 16 / 9
    }
}

/// A stream index that leaves the pick to the server.
public let serverPicks = -1

/// A subtitle index that asks for no subtitles at all.
public let subtitlesOff = -2

private let fullBitrate = 120_000_000
private let bitrateByHeight = [(480, 2_000_000), (720, 5_000_000), (1080, 12_000_000)]

/// Heights and frame rates offered in the player, largest first.
public let heightLimits = [1080, 720, 480]
public let frameRateLimits = [30, 24]

/// A sensible bitrate, in bits a second, for a picture limited to a height. No limit gets the full rate.
public func bitrateFor(_ maxHeight: Int) -> Int {
    bitrateByHeight.first { maxHeight >= 1 && maxHeight <= $0.0 }?.1 ?? fullBitrate
}
