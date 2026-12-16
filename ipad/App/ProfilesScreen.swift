import LamplightCore
import SwiftUI

private let privacyNote = "Lamplight collects no data."
private let privacyAddress = "https://github.com/chris-m-smith/lamplight/blob/main/PRIVACY.md"

/// Switches between sign-ins on this device without typing a password again. Each one is a user on
/// a server, so this is also how to move between your own server and a friend's.
struct ProfilesScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text("Choose a profile")
                    .font(Lettering.title(32))
                    .foregroundStyle(Palette.paper)
                ForEach(model.session.profiles, id: \.self) { profile in
                    Button([profile.name, profile.place].joined(separator: factGap)) { switchTo(profile) }
                        .buttonStyle(PillButtonStyle(primary: profile.userId == model.session.userId))
                }
                HStack(spacing: 12) {
                    Button("Add a server or profile") { model.open(.login) }
                        .buttonStyle(PillButtonStyle())
                    if model.features.playlists {
                        Button("Live TV playlists") { model.open(.playlists) }
                            .buttonStyle(PillButtonStyle())
                    }
                    if model.session.isLoggedIn {
                        Button("Sign out \(model.session.activeName)", action: signOut)
                            .buttonStyle(PillButtonStyle())
                    }
                }
                TrackDefaultPickers(session: model.session)
                AboutLines(features: model.features)
            }
            .padding(Layout.edge)
            .frame(maxWidth: .infinity)
        }
    }

    private func switchTo(_ profile: Profile) {
        model.session.activate(profile)
        model.restart()
    }

    private func signOut() {
        model.session.signOut()
        model.restart()
    }
}

private struct AboutLines: View {
    let features: Features

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let name = info["CFBundleShortVersionString"] as? String ?? ""
        let build = info["CFBundleVersion"] as? String ?? ""
        return "Version \(name) (\(build))."
    }

    var body: some View {
        VStack(spacing: 6) {
            if let address = URL(string: privacyAddress) {
                Link("\(privacyNote) Privacy policy", destination: address)
                    .font(Lettering.text(13))
            }
            Text(version)
                .font(Lettering.text(13))
                .foregroundStyle(Palette.mist)
        }
    }
}

/// The languages to start every title in, on every server. They replace the track a file or server
/// marks as its default. A track picked by hand for one title still wins.
private struct TrackDefaultPickers: View {
    let session: Session
    @State private var defaults = TrackDefaults()

    private var names: [(String, String)] {
        languages.map { ($0.name, $0.name) }
    }

    var body: some View {
        VStack(spacing: 10) {
            Text("Playback defaults")
                .font(Lettering.text(16))
                .foregroundStyle(Palette.mist)
            HStack(spacing: 12) {
                PickerChip(label: "Audio", current: defaults.audio.isEmpty ? nil : defaults.audio, defaultLabel: "Server's choice", options: names) {
                    save(TrackDefaults(audio: $0 ?? "", subtitles: defaults.subtitles))
                }
                PickerChip(
                    label: "Subtitles",
                    current: defaults.subtitles.isEmpty ? nil : defaults.subtitles,
                    defaultLabel: "Server's choice",
                    options: [(noSubtitles, noSubtitles)] + names
                ) {
                    save(TrackDefaults(audio: defaults.audio, subtitles: $0 ?? ""))
                }
            }
        }
        .onAppear { defaults = session.trackDefaults }
    }

    private func save(_ changed: TrackDefaults) {
        session.trackDefaults = changed
        defaults = changed
    }
}
