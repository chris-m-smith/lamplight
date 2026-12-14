import Foundation

/// What this build of the app contains. Decided when the app is built, never while it runs.
public struct Features: Equatable {
    /// Live TV playlists. A build made with `LAMPLIGHT_PLAYLISTS=NO` leaves them out.
    public let playlists: Bool

    public init(playlists: Bool) {
        self.playlists = playlists
    }

    /// Reads the switches the build wrote into the app's Info.plist.
    public init(info: [String: Any]) {
        self.init(playlists: Features.isOn(info["LamplightPlaylists"]))
    }

    /// A switch is on only when the build says YES. A missing or unreadable value leaves the feature out.
    static func isOn(_ value: Any?) -> Bool {
        guard let text = value as? String else { return false }
        return text.uppercased() == "YES"
    }
}
