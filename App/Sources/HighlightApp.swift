import SwiftUI

@main
@MainActor
struct HighlightApp: App {
    @StateObject private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(environment)
                .environmentObject(environment.libraryStore)
        }
    }
}
