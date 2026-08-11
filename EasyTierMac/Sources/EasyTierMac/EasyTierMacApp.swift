import SwiftUI

@main
struct EasyTierMacApp: App {
    @State private var store = AppStore(client: makePreferredCoreClient())

    var body: some Scene {
        WindowGroup("EasyTier", id: "main") {
            RootView()
                .environment(store)
                .frame(minWidth: 820, minHeight: 560)
        }
        .defaultSize(width: 1040, height: 720)

        MenuBarExtra {
            MenuBarView()
                .environment(store)
        } label: {
            Image(systemName: store.isGlobalRunning ? "network" : "network.slash")
        }

        Settings {
            SettingsView()
                .environment(store)
        }
    }
}
