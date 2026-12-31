import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var game: GameEngine
    @State private var confirmNewGame = false
    @State private var showGuideIntro = false

    var body: some View {
        ZStack {
            TitleBackdrop()
                .ignoresSafeArea()

            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text("中古車店経営シミュレーション")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .tracking(2)
                        .foregroundStyle(GameTheme.hudEdge)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(GameTheme.gold))
                        .overlay(Capsule().strokeBorder(GameTheme.hudEdge, lineWidth: 1.5))
                    ZStack {
                        // 厚みのあるロゴ：影→縁→本体の順に重ねます。
                        Text("CAR CITY")
                            .foregroundStyle(GameTheme.hudEdge)
                            .offset(y: 7)
                        Text("CAR CITY")
                            .foregroundStyle(GameTheme.goldDark)
                            .offset(y: 4)
                        Text("CAR CITY")
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.white, Color(red: 1, green: 0.93, blue: 0.55), GameTheme.gold],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    }
                    .font(.system(size: 60, weight: .black, design: .rounded))
                    .tracking(1)
                    .shadow(color: GameTheme.hudEdge.opacity(0.5), radius: 0, x: 0, y: 2)
                    Text("カーシティ経営")
                        .font(.system(size: 22, weight: .black, design: .rounded))
                        .tracking(6)
                        .foregroundStyle(.white)
                        .shadow(color: GameTheme.hudEdge, radius: 0, y: 2)
                }

                Image(decorative: "TitleDealer")
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(1.08)
                    .shadow(color: GameTheme.hudEdge.opacity(0.28), radius: 13, y: 14)
                    .frame(maxWidth: 580, maxHeight: .infinity)
                    .padding(.horizontal, -16)

                VStack(spacing: 14) {
                    Button {
                        if game.hasSaveData { confirmNewGame = true }
                        else { showGuideIntro = true }
                    } label: {
                        TitleActionLabel(title: "はじめから", icon: "flag.checkered", prominent: true)
                    }
                    .buttonStyle(.gamePress)

                    Button { game.loadGame() } label: {
                        TitleActionLabel(title: "つづきから", icon: "play.fill", prominent: false)
                    }
                    .buttonStyle(.gamePress)
                    .disabled(!game.hasSaveData)
                    .saturation(game.hasSaveData ? 1 : 0.1)

                    Text(game.saveSummary ?? "セーブデータはありません")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                        .shadow(color: GameTheme.hudEdge, radius: 0, y: 1)
                }
                .frame(maxWidth: 330)

                HStack(spacing: 10) {
                    GuideAvatarView(expression: .smile, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("秘書　\(GuideCharacter.nao.name)")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(GameTheme.ink)
                        Text("開店の準備から、最初の1か月までご一緒します")
                            .font(.caption2)
                            .foregroundStyle(GameTheme.ink.opacity(0.7))
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .frame(maxWidth: 430)
                .background(GamePanelBackground(cornerRadius: 14))
                .padding(.bottom, 12)
            }
            .padding(24)
        }
        .confirmationDialog("新しいゲームを始めますか？", isPresented: $confirmNewGame, titleVisibility: .visible) {
            Button("セーブデータを上書きして開始", role: .destructive) { showGuideIntro = true }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("現在のセーブデータは削除されます。")
        }
        .fullScreenCover(isPresented: $showGuideIntro) {
            GuideIntroView { mode in
                game.startNewGame()
                game.beginGuide(mode: mode)
                if mode != .off { GuideDisplayDefaults.showCard() }
            }
        }
    }
}

private struct TitleActionLabel: View {
    let title: String
    let icon: String
    let prominent: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let top = prominent ? GameTheme.go : GameTheme.hudTop
        let lip = prominent ? GameTheme.goDark : GameTheme.hudEdge
        HStack(spacing: 10) {
            Image(systemName: icon)
            Text(title)
        }
        .font(.system(size: 22, weight: .black, design: .rounded))
        .foregroundStyle(.white)
        .shadow(color: lip, radius: 0, y: 2)
        .frame(maxWidth: .infinity)
        .frame(height: 62)
        .background {
            ZStack {
                shape.fill(lip).offset(y: 6)
                shape.stroke(GameTheme.hudEdge, lineWidth: 2).offset(y: 6)
                shape.fill(top)
                shape.fill(
                    LinearGradient(
                        colors: [.white.opacity(0.45), .white.opacity(0.02), .black.opacity(0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                shape.strokeBorder(GameTheme.hudEdge, lineWidth: 2)
                shape.strokeBorder(.white.opacity(0.35), lineWidth: 1).padding(2)
            }
        }
        .padding(.bottom, 6)
    }
}

/// 販売店のジオラマを引き立てる青空。
private struct TitleBackdrop: View {
    var body: some View {
        Canvas { context, size in
            let sky = Gradient(stops: [
                .init(color: Color(red: 0.08, green: 0.42, blue: 0.84), location: 0),
                .init(color: Color(red: 0.28, green: 0.70, blue: 0.96), location: 0.31),
                .init(color: Color(red: 0.76, green: 0.94, blue: 0.98), location: 0.50),
                .init(color: Color(red: 0.21, green: 0.64, blue: 0.78), location: 0.71),
                .init(color: Color(red: 0.05, green: 0.32, blue: 0.55), location: 1)
            ])
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
            )
            // 雲
            for (x, y, scale) in [(-0.06, 0.29, 1.2), (0.84, 0.23, 1.0), (0.07, 0.37, 0.62), (0.72, 0.33, 0.58)] {
                var cloud = Path()
                let cx = size.width * x, cy = size.height * y, unit = 26.0 * scale
                cloud.addEllipse(in: CGRect(x: cx, y: cy, width: unit * 2.2, height: unit))
                cloud.addEllipse(in: CGRect(x: cx + unit * 0.5, y: cy - unit * 0.45, width: unit * 1.3, height: unit * 1.1))
                cloud.addEllipse(in: CGRect(x: cx + unit * 1.3, y: cy - unit * 0.15, width: unit * 1.6, height: unit * 0.95))
                context.fill(cloud, with: .color(.white.opacity(0.9)))
            }
        }
    }
}
