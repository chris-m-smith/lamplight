import LamplightCore
import SwiftUI

/// The first screen. It holds the app's name until sign-in is built on top of it.
struct RootView: View {
    let features: Features

    var body: some View {
        ZStack {
            Palette.ink.ignoresSafeArea()
            VStack(spacing: 12) {
                Text("Lamplight")
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(Palette.paper)
                Text("A media client for your own server.")
                    .font(.title3)
                    .foregroundStyle(Palette.mist)
            }
        }
    }
}
