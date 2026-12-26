import LamplightCore
import SwiftUI

private let linkPollSeconds = 2.0
private let linkPolls = 150
private let fieldWidth: CGFloat = 480

/// Pick how to sign in: a server address, username and password for Emby and Jellyfin, or a link
/// code for Plex. Emby and Jellyfin share one choice, and the app asks the server which of the two it is.
struct LoginScreen: View {
    @Environment(AppModel.self) private var model
    @State private var choice = SignInChoice.password

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Connect to your server")
                    .font(Lettering.title(36))
                    .foregroundStyle(Palette.paper)
                HStack(spacing: 10) {
                    ForEach(SignInChoice.allCases, id: \.self) { option in
                        ToggleChip(label: option.label, selected: option == choice) { choice = option }
                    }
                }
                if model.server(choice.kind).usesLinkCode {
                    LinkSignIn(api: model.server(choice.kind))
                } else {
                    PasswordSignIn(api: model.server(choice.kind))
                }
                if model.features.playlists {
                    Button("Live TV playlists") { model.open(.playlists) }
                        .buttonStyle(PillButtonStyle())
                }
            }
            .padding(Layout.edge)
            .frame(maxWidth: .infinity)
        }
        .onAppear { choice = signInChoice(for: model.session.kind) }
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
    let api: MediaServer
    @Environment(AppModel.self) private var model
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var status = ""

    var body: some View {
        VStack(spacing: 16) {
            AppTextField(label: "Server address, for example media.example.com", text: $server)
                .keyboardType(.URL)
            AppTextField(label: "Username", text: $username)
            AppTextField(label: "Password", text: $password, hidden: true)
            Button("Sign in", action: signIn)
                .buttonStyle(PillButtonStyle(primary: true))
            StatusLine(text: status)
        }
        .frame(maxWidth: fieldWidth)
    }

    private func signIn() {
        status = "Signing in…"
        perform(onError: { status = $0 }) {
            try await api.login(server: server, username: username, password: password)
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
