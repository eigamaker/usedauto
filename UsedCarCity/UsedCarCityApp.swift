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


extension GameEngine {
    /// アプリが裏に回っても、保存を書き終えるまで動く時間をもらう。
    func finishPendingSaveInBackground() {
        guard isSaveQueued else { return }
        let token = UIApplication.shared.beginBackgroundTask(withName: "Save game")
        guard token != .invalid else { return }
        afterQueuedSaves { UIApplication.shared.endBackgroundTask(token) }
    }
}
