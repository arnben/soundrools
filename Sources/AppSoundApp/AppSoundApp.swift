import AppKit
import SwiftUI

@main
struct AppSoundApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("AppSound", systemImage: "speaker.wave.2.circle") {
            MenuBarView(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("AppSound Settings", id: "config") {
            ConfigView(model: model)
                .frame(minWidth: 460, minHeight: 420)
        }
        .windowResizability(.contentSize)
    }
}
