import SwiftUI

@main
struct UsedCarCityApp: App {
    @Environment(\.scenePhase) private var phase
    @StateObject private var game = GameEngine()

    init() {
        GameTheme.installAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(game)
                .preferredColorScheme(.light)
                .fontDesign(.rounded)
                .onChange(of: phase) { _, value in
                    if value == .background { game.finishPendingSaveInBackground() }
                }
        }
    }
}

