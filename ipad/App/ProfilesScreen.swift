import LamplightCore
import SwiftUI

private let privacyNote = "Lamplight collects no data."
private let privacyAddress = "https://github.com/trucule/lamplight/blob/main/PRIVACY.md"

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
                    if model.session.isLoggedIn {
                        Button("Sign out \(model.session.activeName)", action: signOut)
                            .buttonStyle(PillButtonStyle())
                    }
                }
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
