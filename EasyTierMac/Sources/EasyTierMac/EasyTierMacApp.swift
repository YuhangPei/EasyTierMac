import SwiftUI

@main
struct EasyTierMacApp: App {
    @NSApplicationDelegateAdaptor(EasyTierMacApplicationDelegate.self) private var appDelegate
    @State private var store: AppStore

    init() {
        _store = State(initialValue: AppStore(client: makePreferredCoreClient()))
    }

    var body: some Scene {
        Window("EasyTier", id: "main") {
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

final class EasyTierMacApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "main" }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
