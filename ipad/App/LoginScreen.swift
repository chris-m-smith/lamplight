import LamplightCore
import SwiftUI

private let linkPollSeconds = 2.0
private let linkPolls = 150
private let fieldWidth: CGFloat = 480

/// One sign-in for every kind of server. An address with a username and password signs in to Emby
/// or Jellyfin, whichever the address is. A Plex server's address, or no address, signs in with a
/// Plex account and offers the servers it can use. A Plex link code is there for accounts that have
/// no password or use two-step verification.
struct LoginScreen: View {
    @Environment(AppModel.self) private var model
    @State private var byCode = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Connect to your server")
                    .font(Lettering.title(36))
                    .foregroundStyle(Palette.paper)
                if byCode {
                    LinkSignIn(api: model.server(.plex))
                    Button("Sign in with a password") { byCode = false }
                        .buttonStyle(PillButtonStyle())
                } else {
                    PasswordSignIn(direct: model.server(.emby), plex: model.server(.plex)) { byCode = true }
                }
                if model.features.playlists {
                    Button("Live TV playlists") { model.open(.playlists) }
                        .buttonStyle(PillButtonStyle())
                }
            }
            .padding(Layout.edge)
            .frame(maxWidth: .infinity)
        }
    }
}

struct AppTextField: View {
    let label: String
    @Binding var text: String
    var hidden = false

    var body: some View {
        Group {
            if hidden {
                SecureField(label, text: $text)
            } else {
                TextField(label, text: $text)
            }
        }
        .font(Lettering.text(18))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Palette.slate, in: RoundedRectangle(cornerRadius: Layout.corner))
        .foregroundStyle(Palette.paper)
    }
}

private struct PasswordSignIn: View {
    let direct: MediaServer
    let plex: MediaServer
    let onUseCode: () -> Void
    @Environment(AppModel.self) private var model
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var status = ""
    @State private var offered: [LinkedServer]?

    var body: some View {
        VStack(spacing: 16) {
            StatusLine(text: "Emby, Jellyfin and Plex sign in here. Leave the address empty to sign in with a Plex account.")
            AppTextField(label: "Server address, for example media.example.com", text: $server)
                .keyboardType(.URL)
            AppTextField(label: "Username or email", text: $username)
            AppTextField(label: "Password", text: $password, hidden: true)
            HStack(spacing: 10) {
                Button("Sign in", action: start)
                    .buttonStyle(PillButtonStyle(primary: true))
                Button("Use a Plex link code", action: onUseCode)
                    .buttonStyle(PillButtonStyle())
            }
            if let offered {
                ServerChoices(servers: offered, onChoose: choose)
            }
            StatusLine(text: status)
        }
        .frame(maxWidth: fieldWidth)
    }

    private func start() {
        status = "Signing in…"
        offered = nil
        perform(onError: { status = $0 }) {
            let found = try await signInAnywhere(direct: direct, plex: plex, server: server, username: username, password: password)
            guard let found else {
                model.restart()
                return
            }
            offered = found
            status = ""
        }
    }

    private func choose(_ chosen: LinkedServer) {
        status = "Connecting to \(chosen.name)…"
        perform(onError: { status = $0 }) {
            try await plex.signIn(to: chosen)
            model.restart()
        }
    }
}

private struct StatusLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Lettering.text(16))
            .foregroundStyle(Palette.mist)
            .multilineTextAlignment(.center)
    }
}

/// Shows a short code to enter on another device, waits for the account to be connected, then
/// offers every server that account can use, its own and those shared by friends.
private struct LinkSignIn: View {
    let api: MediaServer
    @Environment(AppModel.self) private var model
    @State private var link: LinkCode?
    @State private var servers: [LinkedServer]?
    @State private var status = ""

    var body: some View {
        VStack(spacing: 16) {
            Button(link == nil ? "Get a link code" : "Get a new code", action: requestCode)
                .buttonStyle(PillButtonStyle(primary: true))
            if let servers {
                ServerChoices(servers: servers, onChoose: choose)
            } else if let link {
                Text("On a phone or computer, open \(link.url) and enter this code.")
                    .font(Lettering.text(18))
                    .foregroundStyle(Palette.paper)
                Text(link.code)
                    .font(Lettering.title(64))
                    .foregroundStyle(Palette.paper)
                    .task(id: link.id) { await waitForLink(link) }
            }
            StatusLine(text: status)
        }
    }

    private func requestCode() {
        status = ""
        servers = nil
        perform(onError: { status = $0 }) {
            link = try await api.requestLinkCode()
        }
    }

    private func choose(_ server: LinkedServer) {
        status = "Connecting to \(server.name)…"
        perform(onError: { status = $0 }) {
            try await api.signIn(to: server)
            model.restart()
        }
    }

    /// Asks every couple of seconds whether the code has been entered, until it has or it expires.
    private func waitForLink(_ link: LinkCode) async {
        do {
            for _ in 0..<linkPolls {
                try await Task.sleep(for: .seconds(linkPollSeconds))
                if let found = try await api.completeLink(link) {
                    servers = found
                    return
                }
            }
            status = "That code has expired. Get a new one."
        } catch {
            if !Task.isCancelled {
                status = friendlyMessage(error)
            }
        }
    }
}

private struct ServerChoices: View {
    let servers: [LinkedServer]
    let onChoose: (LinkedServer) -> Void

    var body: some View {
        if servers.isEmpty {
            StatusLine(text: "This account has no servers to connect to.")
        } else {
            Text("Choose a server")
                .font(Lettering.text(18))
                .foregroundStyle(Palette.paper)
            ForEach(servers, id: \.self) { server in
                Button(server.owned ? server.name : "\(server.name) (shared with you)") { onChoose(server) }
                    .buttonStyle(PillButtonStyle())
            }
        }
    }
}
