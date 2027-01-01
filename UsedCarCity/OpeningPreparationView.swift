import SwiftUI

extension Store {
    var advisedCategoryNames: String { advisedCategories.map { "「\($0.name)」" }.joined(separator: "と") }
}

/// 開店までの残り週数と、そろえた車、残しておく現金。
struct OpeningProgressCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        let total = GameTuning.Opening.preparationWeeks
        let target = GameTuning.Opening.stockTarget
        let monthlyCost = game.openingMonthlyCost(for: store)
        let reserve = monthlyCost * GameTuning.Opening.reserveMonths
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "開店まであと\(game.openingWeeksRemaining)週間", subtitle: "工事の間に、売る車をそろえます")
            ProgressView(value: Double(total - game.openingWeeksRemaining), total: Double(total)).tint(GameTheme.orange)
            HStack {
                MetricView(title: "仕入れた車", value: "\(game.securedCarCount) / \(target)台",
                           detail: game.incomingCount(for: store.id) > 0 ? "うち入庫待ち \(game.incomingCount(for: store.id))台" : nil,
                           tint: game.securedCarCount >= target ? GameTheme.teal : GameTheme.orange)
                MetricView(title: "開店後の費用", value: "月 約\(monthlyCost.currency)", detail: "賃料・維持費・利息")
            }
            if !store.advisedCategories.isEmpty {
                Label("ナオのおすすめは\(store.advisedCategoryNames)", systemImage: "car.2.fill")
                    .font(.caption.bold()).foregroundStyle(GameTheme.teal)
            }
            Label(game.cash < reserve
                  ? "現金が、費用の\(GameTuning.Opening.reserveMonths)か月分（\(reserve.currency)）を下回っています。仕入れを控えましょう。"
                  : "現金は、費用の\(GameTuning.Opening.reserveMonths)か月分の\(reserve.currency)を残しておきましょう。",
                  systemImage: "banknote")
                .font(.caption).foregroundStyle(game.cash < reserve ? GameTheme.danger : .secondary)
                .fixedSize(horizontal: false, vertical: true)
            Label("地図の「1週間進める」から、開店の日までまとめて進められます。", systemImage: "forward.end.fill")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .gameCard()
    }
}

/// 秘書がまとめた、店の周りの人気車種と競合。
struct MarketSurveyView: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let storeID: UUID

    var body: some View {
        NavigationStack {
            ReportPaper {
                if let store = game.stores.first(where: { $0.id == storeID }), let survey = game.marketSurvey(for: store) {
                    advice(store, survey)
                    demandCard(store, survey)
                    rivalCard(survey)
                }
            }
            .navigationTitle("周りの調査")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() }.foregroundStyle(.white) } }
        }
        .onDisappear { game.recordGuide(.research) }
    }

    private func advice(_ store: Store, _ survey: MarketSurvey) -> some View {
        HStack(alignment: .top, spacing: 11) {
            GuideAvatarView(expression: .point, size: 54).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                Text("最初は\(store.advisedCategoryNames)を中心に仕入れましょう")
                    .font(.headline.weight(.heavy))
                ForEach(survey.demands.filter { store.advisedCategories.contains($0.category) }) { demand in
                    Text(reason(for: demand)).font(.subheadline)
                }
                Text("探している車が店に並んでいると、その車種のお客様が来やすくなります。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .gameCard()
    }

    private func reason(for demand: MarketSurvey.Demand) -> String {
        "\(demand.category.name)を探す方は約\(percent(demand.customerShare))%。"
            + (demand.rivalStock == 0 ? "近くの競合は置いていません。" : "近くの競合も\(demand.rivalStock)台並べています。")
    }

    private func demandCard(_ store: Store, _ survey: MarketSurvey) -> some View {
        let most = max(0.01, survey.demands.first?.customerShare ?? 0)
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "お客様が探している車種", subtitle: "\(survey.district.name)で車を探す方の割合")
            ForEach(survey.demands) { demand in
                let isAdvised = store.advisedCategories.contains(demand.category)
                HStack(spacing: 10) {
                    CarIllustration(modelID: "", category: demand.category).frame(width: 54, height: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(demand.category.name).font(.subheadline.bold())
                            if isAdvised { CapsuleLabel(text: "おすすめ", color: GameTheme.teal, icon: "hand.thumbsup.fill") }
                            Spacer(minLength: 0)
                            Text("\(percent(demand.customerShare))%").font(.subheadline.bold().monospacedDigit())
                        }
                        ProgressView(value: demand.customerShare, total: most)
                            .tint(isAdvised ? GameTheme.teal : GameTheme.panelEdge)
                        SpecGrid([SpecCell("競合の在庫", "\(demand.rivalStock)台"),
                                  SpecCell("落札相場", demand.auctionPrice.map { "約\($0.currency)" } ?? "今週は出品なし")], columns: 2)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .gameCard()
    }

    private func rivalCard(_ survey: MarketSurvey) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "同じ地区の競合")
            if survey.rivals.isEmpty {
                Text("この地区に競合の店はありません。").font(.subheadline)
            }
            ForEach(survey.rivals) { rival in
                VStack(alignment: .leading, spacing: 3) {
                    Text(rival.name).font(.subheadline.bold())
                    Text("\(rival.strategy)・在庫\(rival.total)台")
                    if !rival.mainCategories.isEmpty {
                        Text("主な車種：\(rival.mainCategories.map(\.name).joined(separator: "、"))")
                    }
                }
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .gameCard()
    }

    private func percent(_ share: Double) -> Int { Int((share * 100).rounded()) }
}

/// 8週間の準備が終わり、開店した週に出す画面。
struct OpeningDayView: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ReportPaper {
                if let store = game.stores.first {
                    let buyers = game.buyerLeads(for: store.id).count
                    IllustratedBanner(asset: store.type.storefront)
                        .clipShape(RoundedRectangle(cornerRadius: 19))
                    HStack(alignment: .top, spacing: 11) {
                        GuideAvatarView(expression: .cheer, size: 54).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(store.name)が開店しました").font(.headline.weight(.heavy))
                            Text(store.inventoryCount == 0
                                 ? "展示場に車がありません。まずはオークションか買取で、売る車を仕入れましょう。"
                                 : "最初のお客様が\(buyers)組いらしています。希望に合う車を勧めましょう。")
                                .font(.subheadline)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .gameCard()
                    HStack {
                        MetricView(title: "展示車", value: "\(store.inventoryCount)台")
                        MetricView(title: "入庫待ち", value: "\(game.incomingCount(for: store.id))台")
                        MetricView(title: "現金", value: game.cash.currency)
                    }
                    .gameCard()
                    Label("今週から、賃料、維持費、利息が月に約\(game.openingMonthlyCost(for: store).currency)かかります。", systemImage: "yensign.circle.fill")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button { dismiss() } label: {
                    Label("営業を始める", systemImage: "door.left.hand.open").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.gamePrimary).controlSize(.large).tint(GameTheme.go)
            }
            .navigationTitle("開店の日")
        }
    }
}
