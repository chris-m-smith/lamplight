import Foundation

// Plex wraps every answer in a MediaContainer and names lists after what they hold.

struct PlexContainer {
    var size: Int = 0
    var totalSize: Int?
    var metadata: [PlexMeta] = []
    var directories: [PlexDirectory] = []
    var hubs: [[PlexMeta]] = []

    init() {}

    /// Reads a whole answer, envelope included.
    init(answer: JSON) {
        let json = answer["MediaContainer"]
        size = json["size"].int ?? 0
        totalSize = json["totalSize"].int
        metadata = json["Metadata"].array.map { PlexMeta(json: $0) }
        directories = json["Directory"].array.map { PlexDirectory(json: $0) }
        hubs = json["Hub"].array.map { hub in hub["Metadata"].array.map { PlexMeta(json: $0) } }
    }
}

/// A library section, or a tag such as a genre.
struct PlexDirectory: Equatable {
    var key: String = ""
    var title: String = ""
    var type: String = ""

    init(key: String = "", title: String = "", type: String = "") {
        self.key = key
        self.title = title
        self.type = type
    }

    init(json: JSON) {
        self.init(key: json["key"].text ?? "", title: json["title"].string ?? "", type: json["type"].string ?? "")
    }
}

struct PlexMeta {
    var ratingKey: String = ""
    var type: String = ""
    var title: String = ""
    var summary: String?
    var year: Int?
    var contentRating: String?
    var duration: Int?
    var viewOffset: Int = 0
    var viewCount: Int = 0
    var leafCount: Int?
    var viewedLeafCount: Int?
    var index: Int?
    var parentIndex: Int?
    var parentTitle: String?
    var grandparentTitle: String?
    var parentRatingKey: String?
    var grandparentRatingKey: String?
    var thumb: String?
    var art: String?
    var parentThumb: String?
    var grandparentThumb: String?
    var grandparentArt: String?
    var media: [PlexMedia] = []
    var markers: [PlexMarker] = []
    var originallyAvailableAt: String?
    var audienceRating: Double?

    init() {}

    init(json: JSON) {
        readIdentity(json)
        readProgress(json)
        readFamily(json)
        media = json["Media"].array.map { PlexMedia(json: $0) }
        markers = json["Marker"].array.map { PlexMarker(json: $0) }
    }

    private mutating func readIdentity(_ json: JSON) {
        ratingKey = json["ratingKey"].text ?? ""
        type = json["type"].string ?? ""
        title = json["title"].string ?? ""
        summary = json["summary"].string
        year = json["year"].int
        contentRating = json["contentRating"].string
        duration = json["duration"].int
        originallyAvailableAt = json["originallyAvailableAt"].string
        audienceRating = json["audienceRating"].double
    }

    private mutating func readProgress(_ json: JSON) {
        viewOffset = json["viewOffset"].int ?? 0
        viewCount = json["viewCount"].int ?? 0
        leafCount = json["leafCount"].int
        viewedLeafCount = json["viewedLeafCount"].int
        index = json["index"].int
        parentIndex = json["parentIndex"].int
    }

    private mutating func readFamily(_ json: JSON) {
        parentTitle = json["parentTitle"].string
        grandparentTitle = json["grandparentTitle"].string
        parentRatingKey = json["parentRatingKey"].text
        grandparentRatingKey = json["grandparentRatingKey"].text
        thumb = json["thumb"].string
        art = json["art"].string
        parentThumb = json["parentThumb"].string
        grandparentThumb = json["grandparentThumb"].string
        grandparentArt = json["grandparentArt"].string
    }
}

struct PlexMedia {
    var width: Int?
    var container: String?
    var videoCodec: String?
    var audioCodec: String?
    var parts: [PlexPart] = []

    init(width: Int? = nil, container: String? = nil, videoCodec: String? = nil, audioCodec: String? = nil, parts: [PlexPart] = []) {
        self.width = width
        self.container = container
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.parts = parts
    }

    init(json: JSON) {
        self.init(
            width: json["width"].int,
            container: json["container"].string,
            videoCodec: json["videoCodec"].string,
            audioCodec: json["audioCodec"].string,
            parts: json["Part"].array.map { PlexPart(json: $0) }
        )
    }
}

struct PlexPart {
    var key: String = ""
    var streams: [PlexStream] = []

    init(key: String = "", streams: [PlexStream] = []) {
        self.key = key
        self.streams = streams
    }

    init(json: JSON) {
        self.init(key: json["key"].string ?? "", streams: json["Stream"].array.map { PlexStream(json: $0) })
    }
}

/// streamType is 1 for video, 2 for audio and 3 for subtitles. A subtitle with a key is a separate file.
struct PlexStream {
    var id: Int = -1
    var streamType: Int = 0
    var codec: String?
    var displayTitle: String?
    var languageTag: String?
    var width: Int?
    var height: Int?
    var key: String?

    init(
        id: Int = -1,
        streamType: Int = 0,
        codec: String? = nil,
        displayTitle: String? = nil,
        languageTag: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        key: String? = nil
    ) {
        self.id = id
        self.streamType = streamType
        self.codec = codec
        self.displayTitle = displayTitle
        self.languageTag = languageTag
        self.width = width
        self.height = height
        self.key = key
    }

    init(json: JSON) {
        self.init(
            id: json["id"].int ?? -1,
            streamType: json["streamType"].int ?? 0,
            codec: json["codec"].string,
            displayTitle: json["displayTitle"].string,
            languageTag: json["languageTag"].string,
            width: json["width"].int,
            height: json["height"].int,
            key: json["key"].string
        )
    }
}

/// Offsets are in milliseconds.
struct PlexMarker {
    var type: String = ""
    var startTimeOffset: Int = 0
    var endTimeOffset: Int = 0

    init(type: String = "", startTimeOffset: Int = 0, endTimeOffset: Int = 0) {
        self.type = type
        self.startTimeOffset = startTimeOffset
        self.endTimeOffset = endTimeOffset
    }

    init(json: JSON) {
        self.init(
            type: json["type"].string ?? "",
            startTimeOffset: json["startTimeOffset"].int ?? 0,
            endTimeOffset: json["endTimeOffset"].int ?? 0
        )
    }
}

struct PlexUser {
    var id: String
    var username: String?
    var title: String?
}

struct PlexConnection {
    var uri: String
    var local: Bool
    var relay: Bool
}

struct PlexResource {
    var name: String
    var provides: String
    var owned: Bool
    var accessToken: String?
    var connections: [PlexConnection]
    var clientIdentifier = ""

    init(name: String = "", provides: String = "", owned: Bool = true, accessToken: String? = nil, connections: [PlexConnection] = []) {
        self.name = name
        self.provides = provides
        self.owned = owned
        self.accessToken = accessToken
        self.connections = connections
    }

    init(json: JSON) {
        self.init(
            name: json["name"].string ?? "",
            provides: json["provides"].string ?? "",
            owned: json["owned"].bool ?? true,
            accessToken: json["accessToken"].string,
            connections: json["connections"].array.map {
                PlexConnection(uri: $0["uri"].string ?? "", local: $0["local"].bool ?? false, relay: $0["relay"].bool ?? false)
            }
        )
        clientIdentifier = json["clientIdentifier"].string ?? ""
    }
}
