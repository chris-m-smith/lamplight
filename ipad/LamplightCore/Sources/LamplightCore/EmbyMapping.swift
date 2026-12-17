import Foundation

// Reads Emby and Jellyfin answers. Both use PascalCase names. No network calls live in this file.

extension UserData {
    init(emby json: JSON) {
        self.init(
            playbackPositionTicks: json["PlaybackPositionTicks"].int ?? 0,
            played: json["Played"].bool ?? false,
            isFavorite: json["IsFavorite"].bool ?? false
        )
    }
}

extension MediaStream {
    init(emby json: JSON) {
        self.init(
            index: json["Index"].int ?? -1,
            type: json["Type"].string ?? "",
            language: json["Language"].string,
            displayTitle: json["DisplayTitle"].string,
            width: json["Width"].int,
            height: json["Height"].int,
            deliveryMethod: json["DeliveryMethod"].string,
            deliveryUrl: json["DeliveryUrl"].string,
            codec: json["Codec"].string
        )
    }
}

extension MediaSource {
    init(emby json: JSON) {
        self.init(
            id: json["Id"].text ?? "",
            name: json["Name"].string,
            supportsDirectPlay: json["SupportsDirectPlay"].bool ?? false,
            supportsDirectStream: json["SupportsDirectStream"].bool ?? false,
            directStreamUrl: json["DirectStreamUrl"].string,
            transcodingUrl: json["TranscodingUrl"].string,
            liveStreamId: json["LiveStreamId"].string,
            mediaStreams: json["MediaStreams"].array.map { MediaStream(emby: $0) },
            container: json["Container"].string,
            supportsTranscoding: json["SupportsTranscoding"].bool ?? true
        )
    }
}

extension Item {
    init(emby json: JSON) {
        self.init()
        readIdentity(json)
        readPlace(json)
        readMedia(json)
        readFacts(json)
    }

    private mutating func readFacts(_ json: JSON) {
        premiereDate = json["PremiereDate"].string
        communityRating = json["CommunityRating"].double
        genres = json["Genres"].array.compactMap { $0.string }
        studios = json["Studios"].array.compactMap { $0["Name"].string }
        status = json["Status"].string
    }

    private mutating func readIdentity(_ json: JSON) {
        id = json["Id"].text ?? ""
        name = json["Name"].string ?? ""
        type = json["Type"].string ?? ""
        collectionType = json["CollectionType"].string
        isFolder = json["IsFolder"].bool ?? false
        overview = json["Overview"].string
        productionYear = json["ProductionYear"].int
        officialRating = json["OfficialRating"].string
        runTimeTicks = json["RunTimeTicks"].int
        userData = json["UserData"].exists ? UserData(emby: json["UserData"]) : nil
    }

    private mutating func readPlace(_ json: JSON) {
        seriesName = json["SeriesName"].string
        seriesId = json["SeriesId"].text
        seasonId = json["SeasonId"].text
        backdropImageTags = json["BackdropImageTags"].array.compactMap { $0.string }
        parentBackdropItemId = json["ParentBackdropItemId"].text
        indexNumber = json["IndexNumber"].int
        parentIndexNumber = json["ParentIndexNumber"].int
        albumArtist = json["AlbumArtist"].string
        albumId = json["AlbumId"].text
        channelNumber = json["ChannelNumber"].text
        channelId = json["ChannelId"].text
        programs = json["CurrentProgram"].exists ? [Item(emby: json["CurrentProgram"])] : []
        startDate = json["StartDate"].string
        endDate = json["EndDate"].string
    }

    private mutating func readMedia(_ json: JSON) {
        mediaStreams = json["MediaStreams"].array.map { MediaStream(emby: $0) }
        mediaSources = json["MediaSources"].array.map { MediaSource(emby: $0) }
        chapters = json["Chapters"].array.map {
            Chapter(startPositionTicks: $0["StartPositionTicks"].int ?? 0, markerType: $0["MarkerType"].string)
        }
        localTrailerCount = json["LocalTrailerCount"].int ?? 0
        remoteTrailers = json["RemoteTrailers"].array.map {
            RemoteTrailer(url: $0["Url"].string ?? "", name: $0["Name"].string)
        }
    }
}

extension ItemsPage {
    /// A page of items, or a bare list of them. Emby answers either way depending on the call.
    init(emby json: JSON) {
        let listed = json["Items"].exists ? json["Items"].array : json.array
        let items = listed.map { Item(emby: $0) }
        self.init(items: items, totalRecordCount: json["TotalRecordCount"].int ?? items.count)
    }
}

/// The server groups its suggestions by what they are based on. Each group becomes one row.
func embyShelves(_ json: JSON) -> [Shelf] {
    json.array
        .map { Shelf(title: shelfTitle($0), items: $0["Items"].array.map { Item(emby: $0) }) }
        .filter { !$0.items.isEmpty }
}

private func shelfTitle(_ group: JSON) -> String {
    guard let basis = group["BaselineItemName"].string else { return "Recommended" }
    let similar = (group["RecommendationType"].string ?? "").hasPrefix("Similar")
    return similar ? "Because you watched \(basis)" : "Related to \(basis)"
}
