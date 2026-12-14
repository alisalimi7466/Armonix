import SwiftUI

@main
struct V2RayPersonalApp: App {
    @NSApplicationDelegateAdaptor(JetAppDelegate.self) private var delegate
    var body: some Scene {
        Window("Armonix", id: "main") {
            ContentView()
                .frame(minWidth: 760, minHeight: 700)
        }
        .defaultSize(width: 900, height: 940)
        .windowStyle(.titleBar)
    }
}
