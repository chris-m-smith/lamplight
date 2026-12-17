import LamplightCore
import SwiftUI

@main
struct LamplightApp: App {
    @State private var model = AppModel(
        features: Features(info: Bundle.main.infoDictionary ?? [:]),
        store: DeviceStore()
    )

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Palette.lamp)
                .task { await prepareScreenshot(model) }
        }
    }
}
