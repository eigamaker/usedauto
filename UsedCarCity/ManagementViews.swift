import SwiftUI

/// 会社の目標と、いまの到達点。経営の画面とガイドから開く。
struct GoalsPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        ReportPaper {
            CompanyScoreCard()
            MilestonesCard()
        }
        .navigationTitle("目標")
        .onAppear { game.recordGuide(.goals) }
    }
}

struct GoalsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GoalsPage()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() }.foregroundStyle(.white) }
                }
        }
    }
}

private struct CompanyScoreCard: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        let evaluation = game.endingEvaluation
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "10年で会社を大きくする", subtitle: "\(game.maxTurns)週の終わりに、会社のランクが決まります")
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("いま終えた場合").font(.caption).foregroundStyle(.secondary)
                    Text("\(evaluation.rank.rawValue)ランク・\(evaluation.totalScore)点")
                        .font(.title2.weight(.black)).foregroundStyle(GameTheme.teal)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("企業価値").font(.caption).foregroundStyle(.secondary)
                    Text(game.companyValue.currency).font(.headline.weight(.heavy).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            ProgressView(value: game.progress).tint(GameTheme.teal)
            Text("\(game.turn)週が終わり、残り\(max(0, game.maxTurns - game.turn))週です。")
                .font(.caption.bold()).foregroundStyle(GameTheme.navy)
            Label("現金が−\(GameTuning.StoreCosts.bankruptcyOverdraft.currency)を下回る週が2週続くと、10年を待たずに倒産します。",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption.bold()).foregroundStyle(GameTheme.danger)
                .fixedSize(horizontal: false, vertical: true)
        }
        .gameCard()
    }
}

private struct MilestonesCard: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(
                title: "経営目標",
                subtitle: "上から順にめざすのがおすすめです"
            )
            HStack(spacing: 18) {
                Label("達成 \(completedCount)/\(game.milestoneStatuses.count)", systemImage: "checkmark.seal.fill")
                Label("累計 \(game.careerStatistics.totalSales.formatted())台", systemImage: "car.2.fill")
                Label("年間最高 \(game.careerStatistics.bestAnnualSales.formatted())台", systemImage: "calendar")
            }
            .font(.caption.bold())
            .foregroundStyle(GameTheme.navy)

            ForEach(game.milestoneStatuses) { status in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: status.isCompleted ? "checkmark.circle.fill" : status.id.icon)
                            .foregroundStyle(status.isCompleted ? GameTheme.teal : GameTheme.orange)
                            .frame(width: 25)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(status.id.title).font(.subheadline.bold())
                            Text(status.id.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(status.isCompleted ? "達成済" : status.progressText)
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(status.isCompleted ? GameTheme.teal : GameTheme.ink)
                    }
                    ProgressView(value: status.progress)
                        .tint(status.isCompleted ? GameTheme.teal : GameTheme.orange)
                    Label(status.id.reward, systemImage: "gift.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 35)
                }
                if status.id != game.milestoneStatuses.last?.id {
                    Divider()
                }
            }
        }
        .gameCard()
    }

    private var completedCount: Int {
        game.milestoneStatuses.filter(\.isCompleted).count
    }
}

struct CompetitorsCard: View {
    @EnvironmentObject private var game: GameEngine
    @State private var selectedOffer: CompetitorAcquisitionOffer?
    @State private var resultMessage: String?

    /// 同じ車種と種類の在庫は、1行に合計する。
    private func stockRows(_ stock: [(category: String, kind: String, count: Int)]) -> [[String]] {
        var totals: [(category: String, kind: String, count: Int)] = []
        for item in stock where item.count > 0 {
            if let index = totals.firstIndex(where: { $0.category == item.category && $0.kind == item.kind }) {
                totals[index].count += item.count
            } else {
                totals.append(item)
            }
        }
        return totals.map { [$0.category, $0.kind, "\($0.count)台"] }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "競合企業", subtitle: "実在庫・価格・広告・設備・資金と、利益市場への追随状況")
            ForEach(game.competitors) { competitor in
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 11) {
                        Image(systemName: "flag.fill").foregroundStyle(GameTheme.orange).frame(width: 38, height: 38).background(GameTheme.orange.opacity(0.1)).clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(competitor.name).font(.subheadline.bold())
                                if competitor.isMarketEntrant {
                                    CapsuleLabel(text: "新規参入", color: .purple, icon: "sparkles")
                                }
                            }
                            Text(competitor.strategy)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(competitor.category.name).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 5).background(.gray.opacity(0.1)).clipShape(Capsule())
                    }
                    let cashRange = game.competitorEstimateRange(value: competitor.cash, seed: competitor.name.count)
                    let inventoryCount = competitor.branches.reduce(0) { $0 + $1.inventoryCount }
                    let inventoryRange = game.competitorEstimateRange(value: inventoryCount, seed: competitor.name.count + 19)
                    SpecGrid([
                        SpecCell("店舗", "\(competitor.plotIDs.count)店"),
                        SpecCell("勢力", "\(Int(competitor.strength * 100))"),
                        SpecCell("見積もりの誤差", "±\(Int(GameTuning.MarketInformation.errorRate * 100))%"),
                        SpecCell("推定の現金", "\(cashRange.lowerBound.currency)〜\(cashRange.upperBound.currency)"),
                        SpecCell("推定の在庫", "\(inventoryRange.lowerBound)〜\(inventoryRange.upperBound)台")
                    ])
                    ForEach(competitor.branches) { branch in
                        let district = game.plot(id: branch.plotID)?.district ?? .suburb
                        let stock = stockRows(branch.inventory.map { ($0.category.name, $0.marketProductKind.name, $0.count) })
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(district.shortName)店").font(.caption.bold()).foregroundStyle(GameTheme.ink)
                            SpecGrid([
                                SpecCell("シェア", "\(Int(game.competitorMarketShare(competitor, in: district) * 100))%"),
                                SpecCell("価格の水準", "\(Int(branch.priceIndex * 100))"),
                                SpecCell("広告", branch.advertising.currency),
                                SpecCell("直近の売上", branch.lastRevenue.currency),
                                SpecCell("直近の利益", branch.lastProfit.currency)
                            ])
                            if stock.isEmpty {
                                LedgerLine("在庫", "なし")
                            } else {
                                SpecTable(headers: ["在庫の車種", "種類", "台数"], rows: stock)
                            }
                            LedgerLine("設備", branch.facilities.isEmpty ? "なし" : branch.facilities.map(\.name).joined(separator: "、"))
                            if !branch.productizationQueue.isEmpty {
                                SpecTable(headers: ["商品化中", "作業", "残り"], rows: branch.productizationQueue.map {
                                    [$0.marketProductKind.name, $0.outsourced ? "外注" : "内製", "\($0.weeksRemaining)週"]
                                })
                            }
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                    }
                    let following = competitor.segmentResponseWeeks.filter { $0.value >= 4 }.sorted { $0.value > $1.value }
                    if !following.isEmpty {
                        Label("流行を追いかけている分野", systemImage: "eye.trianglebadge.exclamationmark.fill")
                            .font(.caption.bold()).foregroundStyle(GameTheme.orange)
                        ForEach(following.prefix(3), id: \.key) { item in
                            let records = (competitor.segmentRecords[item.key] ?? []).suffix(4)
                            let gross = records.reduce(0) { $0 + $1.competitorRevenue - $1.competitorCost }
                            let companySales = records.reduce(0) { $0 + $1.competitorSales }
                            let marketSales = game.segmentMarkets[item.key]?.recentFourWeeks.reduce(0) { $0 + $1.fulfilled } ?? 0
                            SpecGrid([
                                SpecCell("車種", item.key.category.name),
                                SpecCell("種類", item.key.productKind.name),
                                SpecCell("段階", item.value >= 12 ? "設備投資" : item.value >= 8 ? "広告と商品化" : "検証中"),
                                SpecCell("4週の粗利", gross.currency),
                                SpecCell("成約のシェア", "\(marketSales > 0 ? companySales * 100 / marketSales : 0)%")
                            ])
                        }
                    }
                    if let offer = game.competitorAcquisitionOffers.first(where: { $0.competitorID == competitor.id }),
                       let targetPlot = game.plot(id: offer.plotID) {
                        Button {
                            selectedOffer = offer
                        } label: {
                            Label("\(targetPlot.district.shortName)店を買収・\(offer.cost.currency)", systemImage: "building.2.crop.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.gamePrimary)
                        .tint(.purple)
                        .disabled(game.cash < offer.cost)
                    }
                }
                if competitor.id != game.competitors.last?.id { Divider() }
            }
        }
        .gameCard()
        .confirmationDialog("競合店舗を買収しますか？", isPresented: Binding(get: { selectedOffer != nil }, set: { if !$0 { selectedOffer = nil } }), titleVisibility: .visible) {
            if let offer = selectedOffer {
                Button("\(offer.cost.currency)で買収") {
                    let competitorName = game.competitorName(for: offer.competitorID)
                    resultMessage = game.acquireCompetitorStore(competitorID: offer.competitorID, plotID: offer.plotID)
                        ? "\(competitorName)の店舗を買収しました"
                        : "資金、店舗上限、買収条件を確認してください"
                    selectedOffer = nil
                }
                Button("キャンセル", role: .cancel) { selectedOffer = nil }
            }
        } message: {
            Text("土地・小型店舗・在庫3台と既存顧客を引き継ぎます。")
        }
        .alert("競合店舗買収", isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } })) {
            Button("OK") { resultMessage = nil }
        } message: {
            Text(resultMessage ?? "")
        }
    }
}

struct CompetitiveBattleCard: View {
    @EnvironmentObject private var game: GameEngine
    @State private var destinationStoreID: UUID?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "競合対策本部", subtitle: "価格戦争への対応と人材獲得を選択")
            if game.activePriceWars.isEmpty {
                Label("現在、対応が必要な価格戦争はありません", systemImage: "checkmark.shield.fill")
                    .font(.subheadline).foregroundStyle(GameTheme.teal)
            } else {
                ForEach(game.activePriceWars) { challenge in
                    PriceWarOptions(challenge: challenge, message: $message)
                    if challenge.id != game.activePriceWars.last?.id { Divider() }
                }
            }

            Divider()
            VStack(alignment: .leading, spacing: 9) {
                Text("競合からの人材獲得").font(.subheadline.bold())
                if game.stores.count > 1 {
                    Picker("配属先", selection: $destinationStoreID) {
                        ForEach(game.stores) { store in Text(store.name).tag(Optional(store.id)) }
                    }
                    .pickerStyle(.menu)
                }
                ForEach(game.rivalTalentOffers) { offer in
                    HStack(spacing: 10) {
                        CharacterAvatarView(
                            role: offer.employee.characterAvatarRole,
                            seed: offer.employee.characterAvatarSeed,
                            size: 42
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(offer.employee.name).font(.subheadline.bold())
                            Text(game.competitorName(for: offer.competitorID)).font(.caption).foregroundStyle(.secondary)
                            SpecGrid([SpecCell("販売", "\(offer.employee.salesSkill)"),
                                      SpecCell("仕入", "\(offer.employee.procurementSkill)")], columns: 2)
                        }
                        Spacer()
                        Button("獲得 \(offer.signingCost.currency)") {
                            guard let storeID = destinationStoreID ?? game.stores.first?.id else { return }
                            message = game.poachRivalTalent(offer.employee.id, from: offer.competitorID, to: storeID)
                                ? "\(offer.employee.name)を獲得しました"
                                : "資金または配属先の人員上限を確認してください"
                        }
                        .buttonStyle(.gameSecondary)
                        .font(.caption.bold())
                        .disabled(game.cash < offer.signingCost || game.stores.isEmpty)
                    }
                }
            }
        }
        .gameCard()
        .onAppear { destinationStoreID = destinationStoreID ?? game.stores.first?.id }
        .alert("競合対策", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

}

struct PriceWarOptions: View {
    @EnvironmentObject private var game: GameEngine
    let challenge: PriceWarChallenge
    @Binding var message: String?
    @State private var choice: PriceWarResponse?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "tag.fill").foregroundStyle(GameTheme.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(challenge.district.shortName)地区の価格戦争").font(.subheadline.bold())
                    Text("\(game.competitorName(for: challenge.competitorID))・残り\(challenge.remainingWeeks(at: game.turn))週間")
                        .font(.caption).foregroundStyle(GameTheme.panelEdge)
                }
                Spacer()
                Text(challenge.response?.name ?? "未対応")
                    .font(.caption.bold())
                    .foregroundStyle(challenge.response == nil ? GameTheme.orange : GameTheme.teal)
            }
            if let response = challenge.response {
                Label(response.detail, systemImage: response.icon)
                    .font(.caption).foregroundStyle(GameTheme.panelEdge)
            } else {
                Label("未対応では成約率と地域シェアが低下します", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(GameTheme.orange)
                HStack(spacing: 8) {
                    ForEach(PriceWarResponse.allCases) { response in
                        let cost = game.priceWarResponseCost(response, challengeID: challenge.id)
                        Button {
                            choice = response
                        } label: {
                            VStack(spacing: 2) {
                                Label(response.name, systemImage: response.icon)
                                Text(cost.currency).font(.caption2)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.gamePrimary)
                        .tint(response == .counterSale ? GameTheme.orange : GameTheme.teal)
                        .disabled(game.cash < cost)
                    }
                }
            }
        }
        .alert("価格競争への対応", isPresented: Binding(get: { choice != nil }, set: { if !$0 { choice = nil } }), presenting: choice) { response in
            Button("キャンセル", role: .cancel) {}
            Button("\(response.name)を開始") {
                message = game.respondToPriceWar(challenge.id, with: response)
                    ? "\(response.name)を開始しました"
                    : "資金または対応期限を確認してください"
            }
        } message: { response in
            let cost = game.priceWarResponseCost(response, challengeID: challenge.id)
            Text("\(response.detail)。費用は\(cost.currency)です。")
        }
    }
}

struct CompetitionDemoView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 15) {
                    CompetitiveBattleCard()
                    CompetitorsCard()
                }
                .padding(14)
            }
            .background(GameTheme.cream)
            .navigationTitle("競合対策本部")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct RecentReportsCard: View {
    @EnvironmentObject private var game: GameEngine
    @State private var selectedReport: MonthlyReport?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "週ごとの成績", subtitle: "週を選んで、会社の結果を振り返る")
            if game.reports.isEmpty {
                Text("1週間進めると記録されます").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 20)
            } else {
                ForEach(game.reports.prefix(6)) { report in
                    Button {
                        selectedReport = report
                    } label: {
                        ResultArchiveRow(scene: report.scene, date: "\(String(report.year))年\(report.month)月 第\(report.week)週",
                                         sales: report.sales, profit: report.operatingProfit)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .gameCard()
        .sheet(item: $selectedReport) { report in
            MonthlyReportView(report: report)
        }
    }
}

struct GameEndView: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if isBankrupt {
                    Image(systemName: "building.2.crop.circle")
                        .font(.system(size: 72)).foregroundStyle(GameTheme.orange)
                    Text("資金が尽きました").font(.largeTitle.bold())
                    Text("在庫、価格、立地、固定費を見直して再挑戦しましょう。")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                } else {
                    finalEvaluation
                    careerRecord
                }
                Button("スタート画面に戻って再挑戦") { game.resetGame() }
                    .buttonStyle(.gamePrimary).tint(GameTheme.teal)
            }
            .padding(28)
        }
        .background(GameTheme.cream)
        .interactiveDismissDisabled()
    }

    private var isBankrupt: Bool { game.financialDistressWeeks >= 2 }

    private var finalEvaluation: some View {
        let evaluation = game.endingEvaluation
        return VStack(spacing: 14) {
            Image(systemName: "trophy.circle.fill")
                .font(.system(size: 66)).foregroundStyle(GameTheme.teal)
            Text("10年間の経営完了").font(.title.bold())
            Text("\(evaluation.rank.rawValue)ランク")
                .font(.system(size: 54, weight: .black, design: .rounded))
                .foregroundStyle(GameTheme.navy)
            Text(evaluation.rank.title).font(.headline)
            Text("総合 \(evaluation.totalScore) / 100点").font(.subheadline.bold().monospacedDigit())
            HStack {
                MetricView(title: "資産", value: "\(evaluation.assetScore)/45")
                MetricView(title: "販売実績", value: "\(evaluation.salesScore)/25")
            }
            HStack {
                MetricView(title: "口コミ", value: "\(evaluation.reputationScore)/10")
                MetricView(title: "固定客", value: "\(evaluation.customerScore)/10")
                MetricView(title: "専門店", value: "\(evaluation.specialtyScore)/10")
            }
            Text("最終企業価値 \(game.companyValue.currency)")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .gameCard()
    }

    private var careerRecord: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "10年間の経営記録")
            recordRow("累計販売台数", "\(game.careerStatistics.totalSales.formatted())台")
            recordRow("累計売上高", game.careerStatistics.totalRevenue.currency)
            recordRow("黒字週", "\(game.careerStatistics.profitableWeeks.formatted())週")
            recordRow("週間最高販売", "\(game.careerStatistics.bestWeeklySales.formatted())台")
            recordRow("達成目標", "\(game.careerStatistics.completedMilestones.count)/\(BusinessMilestoneID.allCases.count)")
        }
        .gameCard()
    }

    private func recordRow(_ title: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text(value).font(.subheadline.bold().monospacedDigit()).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(value).font(.subheadline.bold().monospacedDigit())
            }
        }
    }
}
