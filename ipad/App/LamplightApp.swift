import LamplightCore
import SwiftUI

@main
struct LamplightApp: App {
    private let features = Features(info: Bundle.main.infoDictionary ?? [:])

    var body: some Scene {
        WindowGroup {
            RootView(features: features)
                .preferredColorScheme(.dark)
                .tint(Palette.lamp)
        }
    }
}
