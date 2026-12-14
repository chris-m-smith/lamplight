import Foundation

/// A language to prefer, with the codes servers and files use for it.
public struct Language: Equatable {
    public let name: String
    public let codes: Set<String>
}

public let languages = [
    Language(name: "English", codes: ["eng", "en"]),
    Language(name: "Spanish", codes: ["spa", "es"]),
    Language(name: "French", codes: ["fre", "fra", "fr"]),
    Language(name: "German", codes: ["ger", "deu", "de"]),
    Language(name: "Italian", codes: ["ita", "it"]),
    Language(name: "Portuguese", codes: ["por", "pt"]),
    Language(name: "Japanese", codes: ["jpn", "ja"]),
    Language(name: "Korean", codes: ["kor", "ko"]),
    Language(name: "Chinese", codes: ["chi", "zho", "zh"]),
    Language(name: "Hindi", codes: ["hin", "hi"]),
    Language(name: "Russian", codes: ["rus", "ru"]),
    Language(name: "Dutch", codes: ["dut", "nld", "nl"]),
    Language(name: "Swedish", codes: ["swe", "sv"]),
]

/// The subtitle default that means none at all.
public let noSubtitles = "Off"

/// Language names from `languages`. Empty leaves the pick to the server. Subtitles may also be `noSubtitles`.
public struct TrackDefaults: Equatable {
    public var audio: String
    public var subtitles: String

    public init(audio: String = "", subtitles: String = "") {
        self.audio = audio
        self.subtitles = subtitles
    }
}

public extension Session {
    var trackDefaults: TrackDefaults {
        get { TrackDefaults(audio: text("audioDefault"), subtitles: text("subtitleDefault")) }
        set {
            save("audioDefault", newValue.audio)
            save("subtitleDefault", newValue.subtitles)
        }
    }
}

public extension TrackChoice {
    /// Fills in the audio and subtitle streams that were not picked by hand from the viewer's defaults.
    /// A default language the title does not have leaves that pick to the server.
    func withDefaults(streams: [MediaStream], defaults: TrackDefaults) -> TrackChoice {
        var filled = self
        if audioIndex == serverPicks {
            filled.audioIndex = indexIn(streams, type: "Audio", languageName: defaults.audio)
        }
        if subtitleIndex == serverPicks {
            filled.subtitleIndex = defaultSubtitle(streams, wanted: defaults.subtitles)
        }
        return filled
    }
}

private func defaultSubtitle(_ streams: [MediaStream], wanted: String) -> Int {
    wanted == noSubtitles ? subtitlesOff : indexIn(streams, type: "Subtitle", languageName: wanted)
}

private func indexIn(_ streams: [MediaStream], type: String, languageName: String) -> Int {
    guard let codes = languages.first(where: { $0.name == languageName })?.codes else { return serverPicks }
    return streams.first { $0.type == type && codes.contains(codeOf($0)) }?.index ?? serverPicks
}

/// "en-US" and "ENG" both count as English.
private func codeOf(_ stream: MediaStream) -> String {
    let language = (stream.language ?? "").lowercased()
    return String(language.split(separator: "-", omittingEmptySubsequences: false).first ?? "")
}

public extension Item {
    /// The streams of the chosen version, or of the item itself when it has only one.
    func streamsOf(_ version: String) -> [MediaStream] {
        let source = mediaSources.first { $0.id == version } ?? mediaSources.first
        guard let streams = source?.mediaStreams, !streams.isEmpty else { return mediaStreams }
        return streams
    }

    /// The picture quality of the chosen version, such as "4K". Nil when the server did not say.
    func qualityOf(_ version: String) -> String? {
        qualityName(streamsOf(version).first { $0.type == "Video" }?.width ?? 0)
    }

    /// Year, rating and length, then the picture quality of the chosen version when it is known.
    func factsFor(_ version: String) -> String {
        [facts.isEmpty ? nil : facts, qualityOf(version)].compactMap { $0 }.joined(separator: factGap)
    }

    /// The second line of a landscape card: the item's own name when the first line is something else,
    /// its quality, and the time left.
    func cardDetail(caption: String) -> String {
        [name == caption ? nil : name, qualityOf(""), timeLeft.isEmpty ? nil : timeLeft]
            .compactMap { $0 }
            .joined(separator: factGap)
    }

    /// The kind of file the chosen version of a title is, or of its first version when none was chosen.
    func containerOf(_ version: String) -> String? {
        (mediaSources.first { $0.id == version } ?? mediaSources.first)?.container
    }
}

/// The letters and digits of a name in lower case, so two spellings of one title compare equal.
public func titleKey(_ name: String) -> String {
    String(name.lowercased().replacingOccurrences(of: "&", with: "and").filter { $0.isLetter || $0.isNumber })
}

/// One card per title. A server that holds a film in two versions lists it twice once either has
/// been started. The first is kept, which is the one played most recently. Episodes are told apart
/// by their series and numbers.
public func oneCardPerTitle(_ items: [Item]) -> [Item] {
    var seen = Set<[String]>()
    return items.filter { seen.insert(cardKey($0)).inserted }
}

private func cardKey(_ item: Item) -> [String] {
    [
        item.type,
        titleKey(item.name),
        item.productionYear.map { "\($0)" } ?? "",
        item.seriesId ?? "",
        item.parentIndexNumber.map { "\($0)" } ?? "",
        item.indexNumber.map { "\($0)" } ?? "",
    ]
}
