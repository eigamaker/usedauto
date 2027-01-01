import SwiftUI
import Charts

private enum DeskPage: String, CaseIterable, Identifiable {
    case numbers = "数字", measures = "打ち手", performance = "業績", stock = "車両", stores = "店舗", plan = "試算"
    var id: Self { self }
    var icon: String {
        switch self {
        case .numbers: "yensign.circle.fill"
        case .measures: "slider.horizontal.3"
        case .performance: "chart.xyaxis.line"
        case .stock: "car.side.fill"
        case .stores: "storefront.fill"
        case .plan: "scope"
        }
    }
}

struct ManagementDesk: View {
    @EnvironmentObject private var game: GameEngine
    @State private var selection: DeskPage?
    @State private var showFinance = false

    private var networkSummary: String {
        let vacancies = game.stores.reduce(0) { $0 + $1.vacancies.count }
        guard game.stores.count > 1 || vacancies > 0 else { return "店長の任命と、店舗間の在庫移動" }
        var parts = ["店長 \(game.stores.filter { $0.manager != nil }.count)/\(game.stores.count)店"]
        if vacancies > 0 { parts.append("欠員 \(vacancies)人") }
        if game.ownerOversightEffort > 0 { parts.append("見回り 週\(game.ownerOversightEffort)工数") }
        return parts.joined(separator: " ・ ")
    }

    private var proposalSummary: String {
        let open = game.openProposals.count, running = game.runningProposals.count
        return "届いている提案 \(open)件 ・ 結果待ち \(running)件"
    }

    private var goalSummary: String {
        guard let next = game.milestoneStatuses.first(where: { !$0.isCompleted }) else { return "すべて達成しました" }
        return "次は\(next.id.title)（\(next.progressText)）"
    }

    var body: some View {
        let active = selection ?? .numbers
        VStack(spacing: 15) {
            CompanyCover()
            if !game.proposals.isEmpty || game.stores.contains(where: { $0.staff > 0 }) {
                NavigationLink { ProposalsPage() } label: {
                    DeskLink(art: "WeekHandover", title: "社員からの提案", subtitle: proposalSummary)
                }.buttonStyle(.gamePress)
            }
            NavigationLink { GoalsPage() } label: {
                DeskLink(art: "MonthCelebrate", title: "目標", subtitle: goalSummary)
            }.buttonStyle(.gamePress)
            HStack(spacing: 5) {
                ForEach(DeskPage.allCases) { page in
                    let selected = active == page
                    Button { selection = page } label: {
                        VStack(spacing: 5) {
                            Image(systemName: page.icon).font(.system(size: 18, weight: .bold))
                                .foregroundStyle(selected ? GameTheme.gold : GameTheme.hudTop)
                                .frame(height: 21)
                            Text(page.rawValue).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
                                .foregroundStyle(selected ? .white : GameTheme.ink)
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background {
                            if selected { RoundedRectangle(cornerRadius: 13).fill(GameTheme.hudGradient) }
                            else { GamePanelBackground(cornerRadius: 13, lipHeight: 2) }
                        }
                    }
                    .buttonStyle(.gamePress)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            switch active {
            case .numbers:
                if game.stores.isEmpty && game.reports.isEmpty {
                    BeforeOpeningNote()
                } else {
                    ManagementNumbers { showFinance = true }
                }
            case .measures:
                if !game.stores.contains(where: { $0.isOperational || $0.isIdle }) {
                    IllustratedNote(art: "ShopBuilding", title: "開店すると使えます", notes: ["在庫、固定費、店の大きさ、資金の打ち手が、ここに並びます。"])
                } else {
                    MeasuresDesk { showFinance = true }
                }
            case .performance:
                if game.stores.isEmpty && game.reports.isEmpty {
                    BeforeOpeningNote()
                } else {
                    BusinessHistory()
                }
                Button { showFinance = true } label: {
                    DeskLink(art: "DetailCash", title: "財務と資金繰り",
                             subtitle: "借入 \(game.debt.currency) ・ 現金 \(game.cash.currency)")
                }.buttonStyle(.gamePress)
                if !game.reports.isEmpty { RecentReportsCard() }
                MonthlyReportHistoryCard()
            case .stock:
                InventoryAnalysis()
            case .stores:
                if game.stores.isEmpty {
                    BeforeOpeningNote()
                } else {
                    GrowthStrategyLink()
                    StoreComparison()
                    NavigationLink {
                        ReportPaper {
                            CompetitiveBattleCard()
                            CompetitorsCard()
                        }.navigationTitle("競合分析")
                    } label: {
                        DeskLink(art: "PressRival", title: "競合分析", subtitle: "ライバルの出店・価格戦争・人材獲得")
                    }.buttonStyle(.gamePress)
                    NavigationLink {
                        StoreNetworkView()
                    } label: {
                        DeskLink(art: "WeekHandover", title: "多店舗運営", subtitle: networkSummary)
                    }.buttonStyle(.gamePress)
                }
            case .plan:
                if game.stores.contains(where: \.isOperational) {
                    ScenarioPlanner()
                    FourWeekPlan(forecast: game.companyFourWeekForecast, storeOnly: false)
                    GrowthStrategyLink()
                    BidExposure()
                    Button { showFinance = true } label: {
                        DeskLink(art: "DetailCash", title: "財務と資金繰り", subtitle: "資産と借入・返済")
                    }.buttonStyle(.gamePress)
                } else if game.stores.isEmpty {
                    BeforeOpeningNote()
                } else {
                    IllustratedNote(art: "ShopBuilding", title: "営業中の店がありません", notes: ["店を開けると4週間の利益を試算できます。"])
                }
            }
        }
        .sheet(isPresented: $showFinance) { FinanceView() }
    }
}

private struct CompanyCover: View {
    @EnvironmentObject private var game: GameEngine
    var body: some View {
        let frame = RoundedRectangle(cornerRadius: 19)
        VStack(spacing: 0) {
            ZStack(alignment: .leading) {
                Color.clear.frame(height: 107)
                    .overlay { Image(decorative: "DetailEstate").resizable().scaledToFill() }
                    .clipped()
                    .overlay(LinearGradient(colors: [GameTheme.hudEdge.opacity(0.96),
                                                     GameTheme.hudEdge.opacity(0.72), .clear],
                                            startPoint: .leading, endPoint: .trailing))
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(String(game.year))年\(game.month)月 第\(game.weekOfMonth)週", systemImage: "calendar")
                        .font(.caption.bold()).foregroundStyle(.white)
                    Text("企業価値").font(.caption.weight(.heavy)).foregroundStyle(GameTheme.gold)
                    Text(game.companyValue.currency).font(.system(.title, design: .rounded, weight: .black))
                        .lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.white)
                }.padding(.horizontal, 16).padding(.vertical, 10)
            }
            Rectangle().fill(GameTheme.gold).frame(height: 2)
            HStack(spacing: 6) {
                score("現金", game.cash.currency)
                score("店舗", "\(game.stores.count)店")
                score("店頭在庫", "\(game.totalInventory)台")
            }
            .padding(.horizontal, 7).padding(.vertical, 9)
            .background(GameTheme.hudBottom)
        }
        .clipShape(frame)
        .overlay(frame.strokeBorder(GameTheme.hudEdge, lineWidth: 1.5))
        .background(frame.fill(GameTheme.panelLip).offset(y: 3))
    }

    private func score(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.caption.bold()).foregroundStyle(.white.opacity(0.82))
            Text(value).font(.headline.weight(.heavy)).foregroundStyle(.white)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

private struct GrowthStrategyLink: View {
    var body: some View {
        NavigationLink { GrowthStrategyView() } label: {
            DeskLink(art: "PressTown", title: "成長戦略", subtitle: "出店・大型化・専門店・固定客を見比べて決める")
        }.buttonStyle(.gamePress)
    }
}

struct DeskLink: View {
    let art: String
    let title: String
    let subtitle: String
    var body: some View {
        HStack(spacing: 10) {
            Image(decorative: art).resizable().scaledToFill()
                .frame(width: 89, height: 65, alignment: .trailing).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline.weight(.heavy)).foregroundStyle(GameTheme.ink)
                Text(subtitle).font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(GameTheme.panelEdge)
        }.gameCard(padding: 9)
    }
}

/// 土地は地図で選ぶ。経営の画面には候補の一覧を重ねて置かない。
private struct BeforeOpeningNote: View {
    var body: some View {
        IllustratedNote(art: "DetailEstate", title: "まだ店がありません",
                        notes: ["地図の「創業候補」の札から空き地を選ぶと、開店の準備を始められます。"])
    }
}

// Start from the average gross and the expenses at the high end of the sales forecast.
// The profit endpoints also carry the spread between cars, so they cannot be split back into expenses.
// No hypothetical orders reach the engine.
private struct FourWeekPlan: View {
    let forecast: FourWeekForecast
    let storeOnly: Bool
    @State private var units: Int?
    @State private var margin: Int?
    @State private var additional = 0

    // Keep the original gross-to-sales ratio until the player overrides it.
    // Rounding a multi-store mean before multiplying can flip the profit sign.
    private struct Basis {
        let gross: Int
        let count: Int
        /// 歩合は売れた台数だけ払うので、固定費ではなく1台ごとの粗利から引く。
        let commission: Int
        var mean: Double { Double(gross) / Double(count) }
        var contribution: Int { gross - commission }
        var unitLabel: String {
            gross.isMultiple(of: count) ? (gross / count).currency : String(format: "%.1f万円", mean)
        }
        func breakeven(costs: Int) -> Int? {
            guard contribution > 0 else { return nil }
            return (costs * count + contribution - 1) / contribution
        }
    }

    var body: some View {
        let sales = units ?? forecast.salesHigh
        let baseline = Basis(gross: forecast.grossProfitAtSalesHigh, count: max(1, forecast.salesHigh),
                             commission: forecast.commissionAtSalesHigh)
        let basis = margin.map { Basis(gross: $0 * baseline.count, count: baseline.count, commission: baseline.commission) } ?? baseline
        // 車検と点検の粗利は台数によらず入るので、その分だけ損益分岐点が下がる。
        let service = forecast.serviceGrossProfit
        let expenses = forecast.fixedCosts + forecast.consignmentLoss + additional
        let amount = basis.contribution * sales / basis.count + service - expenses
        let target = basis.breakeven(costs: max(0, expenses - service))
        let initialTarget = baseline.breakeven(costs: max(0, forecast.fixedCosts + forecast.consignmentLoss - service))
        let maxUnits = max(20, forecast.salesHigh * 2 + 4, min(100, initialTarget ?? 0))
        let upperMargin = max(100, Int(baseline.mean.rounded(.up)) * 2)
        let lowerMargin = min(0, Int(baseline.mean.rounded(.down)))
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("4週間の損益分岐点", systemImage: "scope")
                    .font(.headline.weight(.heavy)).foregroundStyle(GameTheme.navy)
                Spacer(minLength: 4)
                Text("試算").font(.caption.bold()).padding(.horizontal, 9).padding(.vertical, 4)
                    .background(GameTheme.gold.opacity(0.45), in: Capsule())
            }
            HStack(alignment: .top) {
                MetricView(title: "営業利益", value: amount.currency, detail: "\(sales)台売れた場合", tint: amount < 0 ? GameTheme.danger : profitInk)
                MetricView(title: "損益分岐台数", value: target.map { "\($0)台" } ?? "—")
                MetricView(title: "台数で変わらない経費", value: expenses.currency)
            }
            BreakEvenChart(units: sales, gross: Double(basis.contribution) / Double(basis.count), costs: expenses - service, target: target,
                           high: forecast.salesHigh)
            if service > 0 {
                Text("固定客の車検・点検・修理で約\(service.currency)の粗利が見込めます。グラフの経費は、その分を差し引いています。")
                    .font(.caption.bold()).foregroundStyle(GameTheme.navy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if forecast.consignmentLoss > 0 {
                Text("経費には、売れ残りを業者オークションへ出すときの損 約\(forecast.consignmentLoss.currency)を含みます。")
                    .font(.caption.bold()).foregroundStyle(GameTheme.navy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Label(guidance(sales: sales, target: target, amount: amount),
                  systemImage: amount < 0 ? "arrow.up.right.circle.fill" : "checkmark.seal.fill")
                .font(.subheadline.bold()).foregroundStyle(amount < 0 ? GameTheme.danger : profitInk)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            input("販売台数", value: "\(sales)台", current: sales, range: 0...maxUnits) { units = $0 }
            input("1台あたりの粗利", value: basis.unitLabel, current: Int(basis.mean.rounded()), range: lowerMargin...upperMargin) { margin = $0 }
            input("追加経費", value: additional.currency, current: additional, range: 0...max(200, expenses - additional), step: 5) { additional = $0 }
            if sales > 0 {
                let required = Int(ceil(Double(max(0, expenses - service)) / Double(sales) + Double(basis.commission) / Double(basis.count)))
                Text("\(sales)台で赤字を避けるには、1台あたり\(required.currency)以上の粗利が必要です。")
                    .font(.caption.bold()).foregroundStyle(GameTheme.navy)
            }
            Button {
                units = nil
                margin = nil
                additional = 0
            } label: {
                Label("初期値に戻す", systemImage: "arrow.counterclockwise")
                    .font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 32)
            }.tint(GameTheme.navy)
            Text(forecast.salesHigh == 0
                 ? "予測販売が0台のため初期粗利は未設定です。想定の粗利と台数を入力してください。"
                 : "初期値は販売予測の上限台数と、値引き後の1台あたりの平均の粗利です。")
                .font(.caption).foregroundStyle(.secondary)
            Text("試算は店舗の設定や所持金に影響しません。社員の歩合は売れた台数だけかかり、ほかの経費は台数を変えても一定です。グラフの線は、粗利から歩合を引いた額です。")
                .font(.caption).foregroundStyle(.secondary)
        }.gameCard(padding: 14)
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "現在の営業条件での4週予測")
            HStack {
                MetricView(title: "販売台数", value: forecast.salesLow == forecast.salesHigh ? "\(forecast.salesHigh)台" : "\(forecast.salesLow)〜\(forecast.salesHigh)台")
                MetricView(title: "在庫投下資金", value: forecast.inventoryCapital.currency)
            }
            if let target, target > forecast.salesHigh {
                Label("損益分岐点は販売予測の上限より\(target - forecast.salesHigh)台多くなります。",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.bold()).foregroundStyle(GameTheme.danger)
            }
            if sales > forecast.salesHigh {
                Text("設定した台数は販売予測を超えています。仕入れ、集客、営業枠を確認しましょう。")
                    .font(.caption.bold()).foregroundStyle(GameTheme.navy)
            }
            range("営業利益", forecast.operatingProfitLow, forecast.operatingProfitHigh)
            if !storeOnly { range("経常利益", forecast.ordinaryProfitLow, forecast.ordinaryProfitHigh) }
            if !storeOnly { range("4週後の現金", forecast.endingCashLow, forecast.endingCashHigh) }
            Text(storeOnly ? "店舗単体の見込み。全社の借入利息は除きます。" :
                 "翠浜市の営業店舗と借入利息を集計。仕入れ担当に任せた分のほかの追加仕入れ・設備投資・地域事業は含みません。")
                .font(.caption).foregroundStyle(.secondary)
        }.gameCard(padding: 14)
        AnalystNote(text: forecast.bottleneck + "。在庫・客足・営業枠を据え置いた場合の見通しです。")
    }

    private func range(_ title: String, _ low: Int, _ high: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(min(low,high).currency) 〜 \(max(low,high).currency)")
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }.font(.subheadline.bold())
    }

    private func guidance(sales: Int, target: Int?, amount: Int) -> String {
        guard let target else { return "粗利がプラスになる販売条件を探しましょう。" }
        if sales < target { return "同じ粗利なら、あと\(target - sales)台で赤字を解消" }
        if amount == 0 { return "収支はちょうどゼロ。あと1台で黒字" }
        if sales == target { return "黒字に必要な最低台数を達成" }
        return "損益分岐点を\(sales - target)台上回っています"
    }

    private func input(_ name: String, value: String, current: Int, range: ClosedRange<Int>,
                       step: Int = 1, set: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 1) {
            HStack {
                Text(name)
                Spacer()
                Text(value).foregroundStyle(GameTheme.navy).monospacedDigit()
            }.font(.subheadline.bold())
            Slider(value: Binding(get: { Double(current) }, set: { set(Int($0.rounded())) }),
                   in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step))
                .tint(GameTheme.teal).accessibilityLabel(name).accessibilityValue(value)
        }
    }
}

private struct BreakEvenChart: View {
    let units: Int
    let gross: Double
    let costs: Int
    let target: Int?
    let high: Int

    var body: some View {
        let span = max(5, units + 1, high + 1)
        let end = max(span, min(span * 2, (target ?? 0) + 1))
        let peak = max(1, Double(costs), Double(end) * gross)
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                Label("粗利−歩合", systemImage: "line.diagonal").foregroundStyle(profitInk)
                Label("経費", systemImage: "minus").foregroundStyle(GameTheme.danger)
                Label("設定台数", systemImage: "circle.fill").foregroundStyle(GameTheme.navy)
                Spacer(minLength: 0)
                Text("万円").foregroundStyle(.secondary)
            }.font(.caption2.bold())
            Chart {
                ForEach([0, end], id: \.self) { count in
                    AreaMark(x: .value("台数", count), y: .value("粗利", Double(count) * gross))
                        .foregroundStyle(LinearGradient(colors: [GameTheme.teal.opacity(0.26), .clear],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("台数", count), y: .value("粗利", Double(count) * gross))
                        .foregroundStyle(profitInk).lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                RuleMark(y: .value("経費", Double(costs)))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3])).foregroundStyle(GameTheme.danger)
                RuleMark(x: .value("販売台数", units)).foregroundStyle(GameTheme.navy.opacity(0.5))
                PointMark(x: .value("販売台数", units), y: .value("粗利", Double(units) * gross))
                    .symbolSize(90).foregroundStyle(GameTheme.navy)
            }
            .chartXScale(domain: 0...end)
            .chartYScale(domain: min(0, Double(end) * gross)...(peak + max(1, peak / 9)))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine()
                    if let units = value.as(Int.self) { AxisValueLabel { Text("\(units)台") } }
                }
            }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .frame(height: 138)
        }
    }
}


private struct InventoryAnalysis: View {
    @EnvironmentObject private var game: GameEngine
    @State private var storeID: UUID?
    @State private var span: HistorySpan = .four

    var body: some View {
        let stores = game.stores.filter { storeID == nil || $0.id == storeID }
        if game.stores.count > 1 {
            Picker("在庫の対象店舗", selection: $storeID) {
                Text("全店舗").tag(UUID?.none)
                ForEach(game.stores) { store in Text(store.name).tag(Optional(store.id)) }
            }.pickerStyle(.menu).tint(GameTheme.navy)
        }
        if stores.isEmpty {
            BeforeOpeningNote()
        } else {
            StockAging(stores: stores, turn: game.turn).id(storeID)
            if let store = stores.first(where: \.isOperational), stores.allSatisfy({ $0.inventoryCount == 0 }) {
                NavigationLink {
                    StoreWorkspace(storeID: store.id, page: .auction)
                } label: {
                    DeskLink(art: "ActionAuction", title: "オークションで仕入れる", subtitle: store.name)
                }.buttonStyle(.gamePress)
            }
            if !game.reports.isEmpty { PeriodPicker(span: $span) }
            CategoryBoard(weeks: game.reports.prefix(span.count), storeID: storeID, stores: stores)
        }
    }
}

private struct StockAging: View {
    private enum Age: String, CaseIterable, Identifiable {
        case new = "0〜4週", normal = "5〜8週", slow = "9〜12週", old = "13週以上"
        var id: Self { self }
        var color: Color {
            switch self {
            case .new: profitInk
            case .normal: GameTheme.hudTop
            case .slow: GameTheme.goldDark
            case .old: GameTheme.danger
            }
        }
        init(weeks: Int) {
            switch weeks {
            case ...4: self = .new
            case ...8: self = .normal
            case ...12: self = .slow
            default: self = .old
            }
        }
    }

    private struct Holding: Identifiable {
        let storeID: UUID
        let storeName: String
        let batch: InventoryBatch
        let weeks: Int
        var id: UUID { batch.id }
        var book: Int { batch.averageCost * batch.count }
    }

    let stores: [Store]
    let turn: Int
    @State private var selection: Age?
    @State private var byCost = true
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let stock = stores.flatMap { store in
            store.inventory.filter { $0.count > 0 }.map {
                Holding(storeID: store.id, storeName: store.name, batch: $0, weeks: max(0, turn - $0.acquiredTurn))
            }
        }
        let groups = Dictionary(grouping: stock) { Age(weeks: $0.weeks) }
        let amounts = groups.mapValues { group in group.reduce(0) { $0 + (byCost ? $1.book : $1.batch.count) } }
        let sum = amounts.values.reduce(0, +)
        let oldest = groups[.old] ?? []
        let visible = (selection.map { groups[$0] ?? [] } ?? stock).sorted { $0.weeks > $1.weeks }
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "在庫の滞留期間", subtitle: "現在の店舗在庫。整備中と予約中を含みます")
            if stock.isEmpty {
                Text("在庫を仕入れると、保有期間と仕入れに使った金額がわかります。")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Picker("表示方法", selection: $byCost) {
                    Text("在庫金額").tag(true)
                    Text("保有台数").tag(false)
                }.pickerStyle(.segmented)
                layout {
                    Chart(Age.allCases) { age in
                        if let amount = amounts[age], amount > 0 {
                            SectorMark(angle: .value(age.rawValue, amount), innerRadius: .ratio(0.73), angularInset: 1)
                                .cornerRadius(3).foregroundStyle(age.color)
                                .opacity(selection == nil || selection == age ? 1 : 0.25)
                        }
                    }.frame(width: 122, height: 122)
                    .overlay {
                        VStack(spacing: 2) {
                            Text(selection?.rawValue ?? "合計").font(.caption2.bold())
                            Text(format(selection.map { amounts[$0] ?? 0 } ?? sum))
                                .font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.58)
                        }.frame(width: 78)
                    }.accessibilityHidden(true)
                    VStack(spacing: 3) {
                        ForEach(Age.allCases) { age in
                            Button { selection = age == selection ? nil : age } label: {
                                HStack(spacing: 4) {
                                    Circle().fill(age.color).frame(width: 9, height: 9)
                                    Text(age.rawValue)
                                    Spacer(minLength: 1)
                                    Text(format(amounts[age] ?? 0)).monospacedDigit()
                                }
                                .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.62)
                                .frame(minHeight: 32).padding(.horizontal, 5)
                                .background(selection == age ? age.color.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }.buttonStyle(.gamePress)
                            .accessibilityAddTraits(selection == age ? .isSelected : [])
                            .accessibilityHint("該当する車両に絞り込みます")
                        }
                    }
                }
                if !oldest.isEmpty {
                    Label("12週超の在庫に \(oldest.reduce(0) { $0 + $1.book }.currency) を投入中",
                          systemImage: "clock.badge.exclamationmark")
                        .font(.caption.bold()).foregroundStyle(GameTheme.danger)
                }
                Divider()
                HStack {
                    Text(selection.map { "\($0.rawValue)の車両" } ?? "古い在庫から確認").font(.subheadline.bold())
                    Spacer()
                    if selection != nil { Button("全期間") { selection = nil }.font(.caption.bold()) }
                }
                if visible.isEmpty { Text("該当する車両はありません").font(.caption) }
                ForEach(visible.prefix(3)) { holding in row(holding, in: visible) }
                if visible.count > 3 {
                    NavigationLink("対象の車両をすべて見る（\(visible.count)件）") {
                        ScrollView {
                            LazyVStack(spacing: 13) {
                                ForEach(visible) { holding in row(holding, in: visible).gameCard(padding: 10) }
                            }.padding(14)
                        }.background(GameTheme.cream).navigationTitle("在庫一覧")
                    }.font(.subheadline.bold())
                }
            }
        }.gameCard(padding: 13)
    }

    private func format(_ value: Int) -> String { byCost ? value.currency : "\(value)台" }

    /// `cars` は、車両詳細で横に送る順番。
    private func row(_ item: Holding, in cars: [Holding]) -> some View {
        NavigationLink {
            StockPager(cars: cars.map { StockReference(storeID: $0.storeID, id: $0.batch.id) }, opening: item.batch.id)
        } label: {
            HStack(spacing: 10) {
                CarIllustration(modelID: item.batch.modelID, category: item.batch.category,
                                vehicleID: item.batch.id, finish: VehicleFinish(item.batch))
                    .frame(width: 85, height: 47)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.batch.vehicleName).font(.subheadline.bold()).lineLimit(2)
                    SpecGrid([
                        SpecCell("店", item.storeName),
                        SpecCell("台数", "\(item.batch.count)台"),
                        SpecCell("在庫期間", "\(item.weeks)週", tint: item.weeks > 12 ? GameTheme.danger : profitInk),
                        SpecCell("簿価", item.book.currency)
                    ], columns: 2)
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold())
            }.contentShape(Rectangle())
        }.buttonStyle(.gamePress)
    }
}

private struct CategoryBoard: View {
    private struct CategorySales: Identifiable {
        let id: VehicleCategory
        var sales = 0
        var profit = 0
        var acquired = 0
        var inventory = 0
        var revenue = 0
    }

    let weeks: ArraySlice<MonthlyReport>
    let storeID: UUID?
    let stores: [Store]
    @State private var byProfit = true

    private func aggregate() -> [CategorySales] {
        var totals: [VehicleCategory: CategorySales] = [:]
        for week in weeks {
            for record in week.vehicleTransactions {
                switch record {
                case .sale(_, _, let id, _, _, let category, _, _, let count, let detail):
                    guard storeID == nil || storeID == id else { continue }
                    var row = totals[category] ?? CategorySales(id: category)
                    row.sales += count
                    row.revenue += detail.salePrice * count
                    row.profit += detail.grossProfit * count
                    totals[category] = row
                case .acquisition(_, _, let id, _, _, let category, _, let count, _):
                    guard storeID == nil || storeID == id else { continue }
                    totals[category, default: CategorySales(id: category)].acquired += count
                }
            }
        }
        for store in stores {
            for batch in store.inventory where batch.count > 0 {
                totals[batch.category, default: CategorySales(id: batch.category)].inventory += batch.count
            }
        }
        return VehicleCategory.allCases.compactMap { totals[$0] }
            .sorted { byProfit ? $0.profit > $1.profit : $0.sales > $1.sales }
    }

    var body: some View {
        let rows = aggregate()
        let scale = rows.map { byProfit ? abs($0.profit) : $0.sales }.max() ?? 1
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "車種別の採算", subtitle: weeks.isEmpty ? "最初の週を締めると実績が出ます" : "確定した直近\(weeks.count)週の車両取引と現在庫")
            if !weeks.isEmpty && !rows.isEmpty {
                Picker("並び順", selection: $byProfit) {
                    Text("粗利順").tag(true)
                    Text("販売台数順").tag(false)
                }.pickerStyle(.segmented)
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(row.id.name).font(.subheadline.weight(.heavy))
                            Spacer(minLength: 4)
                            Text(byProfit ? reportChange(row.profit) : "\(row.sales)台")
                                .foregroundStyle(byProfit && row.profit < 0 ? GameTheme.danger : profitInk)
                                .font(.subheadline.bold()).monospacedDigit()
                        }
                        SignedBar(value: byProfit ? row.profit : row.sales, limit: scale)
                        SpecGrid([
                            SpecCell("仕入", "\(row.acquired)台"),
                            SpecCell("販売", "\(row.sales)台"),
                            SpecCell("今の在庫", "\(row.inventory)台")
                        ])
                        if row.sales > 0 {
                            let mean = Double(row.profit) / Double(row.sales)
                            let rate = row.revenue > 0 ? 100 * Double(row.profit) / Double(row.revenue) : nil
                            SpecGrid([
                                SpecCell("1台あたりの粗利", "\(String(format: "%.1f", mean))万円"),
                                SpecCell("粗利率", AnalysisMetric.grossRate.format(rate))
                            ], columns: 2)
                        }
                    }
                    if row.id != rows.last?.id { Divider() }
                }
                Text("記録された車両取引のみ集計。地域事業や受託作業などを含む全社決算とは範囲が異なります。")
                    .font(.caption).foregroundStyle(.secondary)
            } else if !weeks.isEmpty {
                Text("対象期間に車両取引はありません。").font(.subheadline)
            }
        }.gameCard(padding: 14)
    }
}

private struct StoreComparison: View {
    @EnvironmentObject private var game: GameEngine
    @State private var span: HistorySpan = .four
    @State private var metric: AnalysisMetric = .profit

    private struct Entry: Identifiable {
        let store: Store
        let figures: TradingFigures
        let weeks: Int
        var id: UUID { store.id }
    }

    private func ranking() -> [Entry] {
        var totals: [UUID: TradingFigures] = [:]
        var counts: [UUID: Int] = [:]
        for report in game.reports.prefix(span.count) {
            for result in report.storeResults {
                totals[result.storeID, default: TradingFigures()].add(result)
                counts[result.storeID, default: 0] += 1
            }
        }
        return game.stores.map {
            Entry(store: $0, figures: totals[$0.id] ?? TradingFigures(), weeks: counts[$0.id] ?? 0)
        }.sorted {
            let a = $0.weeks == 0 ? nil : $0.figures.value(metric)
            let b = $1.weeks == 0 ? nil : $1.figures.value(metric)
            return (a ?? -.infinity) > (b ?? -.infinity)
        }
    }

    var body: some View {
        let rows = ranking()
        let limit = rows.compactMap { $0.figures.value(metric) }.map { abs($0) }.max() ?? 1
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "店舗別の成績", subtitle: "翠浜市の店舗別実績。全社の利息は含みません")
            if !game.reports.isEmpty {
                PeriodPicker(span: $span)
                Picker("比較指標", selection: $metric) {
                    ForEach([AnalysisMetric.profit, .margin, .units]) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            }
            ForEach(rows) { row in
                let value = row.figures.value(metric)
                NavigationLink {
                    StorePerformanceDetail(storeID: row.id, period: span, showPolicy: true)
                } label: {
                    HStack(spacing: 9) {
                        Image(decorative: row.store.type.storefront).resizable().scaledToFill()
                            .frame(width: 82, height: 76).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(row.store.name).font(.subheadline.weight(.heavy))
                            if row.weeks > 0 {
                                Text("\(row.weeks)週分 ・ \(metric.format(value))").font(.caption.bold())
                                if let value { SignedBar(value: Int(value * 100), limit: Int(limit * 100)) }
                            } else {
                                Text(row.store.isOperational ? "初回の締め前" : row.store.closedStatus).font(.caption)
                            }
                            Text("在庫 \(row.store.inventoryCount)/\(row.store.type.capacity)台")
                                .font(.caption.bold()).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }.multilineTextAlignment(.leading).contentShape(Rectangle())
                }.buttonStyle(.gamePress)
            }
        }.gameCard(padding: 13)
    }
}

struct StorePerformanceSummary: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        let results = game.reports.prefix(4).compactMap { week in
            week.storeResults.first { $0.storeID == store.id }
        }
        let sales = results.reduce(0) { $0 + $1.sales }
        let weeks = sales > 0 ? Double(store.inventoryCount * results.count) / Double(sales) : nil
        NavigationLink {
            StorePerformanceDetail(storeID: store.id, period: .twelve, showPolicy: false)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("店舗の成績と試算", systemImage: "chart.xyaxis.line").font(.headline.bold())
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                HStack {
                    MetricView(title: "前週の売上", value: results.first?.revenue.currency ?? "—")
                    MetricView(title: "前週の利益", value: results.first?.operatingProfit.currency ?? "—",
                               tint: store.lastProfit < 0 ? GameTheme.danger : profitInk)
                    MetricView(title: "在庫週数", value: AnalysisMetric.age.format(weeks))
                }
                Text(sales > 0 ? "直近\(results.count)週の販売ペースで現在庫が何週間分あるかを示します。" : "販売実績ができると、現在庫が何週間分あるかを表示します。")
                    .font(.caption).foregroundStyle(.secondary)
            }.multilineTextAlignment(.leading).gameCard(padding: 13)
        }.buttonStyle(.gamePress)
    }
}

private struct StorePerformanceDetail: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID
    @State var period: HistorySpan
    let showPolicy: Bool

    var body: some View {
        ReportPaper {
            if let store = game.stores.first(where: { $0.id == storeID }) {
                let points = game.reports.prefix(period.count + 1).compactMap { week in
                    week.storeResults.first(where: { $0.storeID == storeID }).map {
                        PerformancePoint(week: week, result: $0)
                    }
                }
                DetailCover(art: store.type.storefront, caption: store.name) {
                    DetailScore("在庫", "\(store.inventoryCount)台")
                    DetailScore("展示枠", "\(store.type.capacity)台")
                    DetailScore("平均保有", AnalysisMetric.age.format(game.averageInventoryWeeks(storeID: store.id)))
                }
                if !points.isEmpty {
                    PeriodPicker(span: $period)
                    PerformanceChart(points: Array(points.prefix(period.count).reversed()),
                                     preceding: points.count > period.count ? points.last : nil, storeOnly: true)
                        .id(period)
                }
                if store.isOperational {
                    if showPolicy {
                        NavigationLink {
                            StoreWorkspace(storeID: store.id, page: .finance)
                        } label: {
                            DeskLink(art: "DetailLedger", title: "値段と広告を変更", subtitle: "価格・広告予算・整備目標")
                        }.buttonStyle(.gamePress)
                    }
                    NavigationLink {
                        StoreWorkspace(storeID: store.id, page: .inventory)
                    } label: {
                        DeskLink(art: "DetailGarage", title: "在庫と整備を確認", subtitle: "在庫車の価格と商品化")
                    }.buttonStyle(.gamePress)
                    NavigationLink {
                        StoreWorkspace(storeID: store.id, page: .market)
                    } label: {
                        DeskLink(art: "PressTown", title: "地区の市場を調べる", subtitle: "需要・シェア・競合店")
                    }.buttonStyle(.gamePress)
                    if let forecast = game.fourWeekForecast(for: store.id) {
                        FourWeekPlan(forecast: forecast, storeOnly: true)
                    }
                } else {
                    Text("開店すると販売計画を試算できます。").font(.subheadline.bold())
                }
            }
        }.navigationTitle("店舗分析")
    }
}

