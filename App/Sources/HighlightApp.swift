import SwiftUI

@main
@MainActor
struct HighlightApp: App {
    @StateObject private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(environment)
                .environmentObject(environment.libraryStore)
        }
    }
}
