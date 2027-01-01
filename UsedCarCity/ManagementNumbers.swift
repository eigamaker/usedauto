import SwiftUI
import Charts

/// 金額の表記と同じ、全角幅のマイナス記号にそろえる。
private func signed(_ text: String) -> String { text.replacingOccurrences(of: "-", with: "−") }
private func pointChange(_ value: Double) -> String {
    abs(value) < 0.05 ? "±0pt" : signed(String(format: "%+.1fpt", value))
}

/// 経営の数字を1か所に集めた画面。事実だけを並べ、良し悪しや打つべき手は書かない。
struct ManagementNumbers: View {
    @EnvironmentObject private var game: GameEngine
    let showFinance: () -> Void

    var body: some View {
        if game.reports.isEmpty {
            IllustratedNote(art: "DetailLedger", title: "最初の週の締めを待っています",
                            notes: ["週を進めると、売上から利益が残るまでの数字がここに並びます。"])
        } else {
            ProfitWaterfall(current: ManagementFigures(game.reports.prefix(4)),
                            previous: game.reports.count >= 8 ? ManagementFigures(game.reports.dropFirst(4).prefix(4)) : nil)
        }
        CommitmentCard(commitment: game.monthlyCommitment, cash: game.cash)
        if !game.reports.isEmpty { CashMovement(figures: ManagementFigures(game.reports.prefix(4)), cash: game.cash) }
        StockAndDebt(showFinance: showFinance)
        EconomyAndProfit()
    }
}

private struct FigureRow: View {
    enum Rank { case item, subtotal }
    let title: String
    let value: Int
    var previous: Int? = nil
    var rank: Rank = .item

    var body: some View {
        HStack(spacing: 6) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Text(value.currency).frame(width: 104, alignment: .trailing)
                .foregroundStyle(rank == .subtotal ? (value < 0 ? GameTheme.danger : profitInk) : GameTheme.ink)
            Text(previous.map { reportChange(value - $0) } ?? "—").font(.caption.bold())
                .frame(width: 84, alignment: .trailing).foregroundStyle(.secondary)
        }
        .font(rank == .subtotal ? .subheadline.weight(.heavy) : .subheadline)
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        .padding(.vertical, rank == .subtotal ? 5 : 1)
        .overlay(alignment: .top) { if rank == .subtotal { Divider() } }
        .accessibilityElement(children: .combine)
    }
}

private struct ProfitWaterfall: View {
    let current: ManagementFigures
    let previous: ManagementFigures?

    private func row(_ title: String, _ value: (ManagementFigures) -> Int, rank: FigureRow.Rank = .item) -> FigureRow {
        FigureRow(title: title, value: value(current), previous: previous.map(value), rank: rank)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionTitle(title: "売上から利益が残るまで", subtitle: "直近\(current.weeks)週の合計。右は、その前の4週との差")
                .padding(.bottom, 4)
            row("売上高（\(current.sales)台）", { $0.revenue })
            row("売上原価", { -$0.costOfSales })
            row("販売の歩合・補償", { -($0.commission + $0.customerClaims) })
            row("限界利益", { $0.contributionProfit }, rank: .subtotal)
            row("給料", { -($0.personnel - $0.commission) })
            row("賃料・固定資産税", { -$0.rent })
            row("広告費", { -$0.advertising })
            row("店と設備の維持費", { -$0.fixedCosts })
            row("減価償却", { -$0.depreciation })
            row("営業利益", { $0.operatingProfit }, rank: .subtotal)
            row("支払利息", { -$0.interest })
            row("経常利益", { $0.ordinaryProfit }, rank: .subtotal)
            if current.extraordinaryProfit != 0 || (previous?.extraordinaryProfit ?? 0) != 0 {
                row("特別損益（土地の売却など）", { $0.extraordinaryProfit })
                row("最後に残った利益", { $0.netProfit }, rank: .subtotal)
            }
            Divider().padding(.vertical, 3)
            HStack(alignment: .top) {
                MetricView(title: "変動費", value: current.variableCosts.currency, detail: "売れた分だけかかる")
                MetricView(title: "固定費", value: current.totalFixedCosts.currency, detail: "売れなくてもかかる")
                MetricView(title: "損益分岐台数", value: current.breakEvenUnits.map { "\($0)台" } ?? "—",
                           detail: "実績は\(current.sales)台")
            }
        }.gameCard(padding: 14)
    }
}

private struct CommitmentCard: View {
    let commitment: MonthlyCommitment
    let cash: Int

    var body: some View {
        let items = [("給料", commitment.payroll), ("賃料・固定資産税", commitment.rent), ("広告費", commitment.advertising),
                     ("店と設備の維持費", commitment.overhead), ("減価償却", commitment.depreciation)]
        let largest = max(1, items.map(\.1).max() ?? 1)
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(title: "毎月の固定費", subtitle: "今の店と社員のままで、1か月にかかる額")
            HStack(alignment: .top) {
                MetricView(title: "固定費の合計", value: commitment.fixedCosts.currency)
                MetricView(title: "現金で出ていく額", value: commitment.cash.currency, detail: "利息を含み、減価償却を除く")
                MetricView(title: "現金で払える期間",
                           value: commitment.cash > 0 ? String(format: "%.1fか月", Double(max(0, cash)) / Double(commitment.cash)) : "—",
                           detail: "1台も売れない場合")
            }
            ForEach(items, id: \.0) { item in
                HStack(spacing: 9) {
                    Text(item.0).frame(width: 118, alignment: .leading)
                    GeometryReader { space in
                        Capsule().fill(GameTheme.hudTop)
                            .frame(width: space.size.width * CGFloat(item.1) / CGFloat(largest), height: 9)
                            .frame(maxHeight: .infinity)
                    }.frame(height: 14).accessibilityHidden(true)
                    Text(item.1.currency).monospacedDigit().frame(width: 78, alignment: .trailing)
                }
                .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityElement(children: .combine)
            }
        }.gameCard(padding: 14)
    }
}

private struct CashMovement: View {
    let figures: ManagementFigures
    let cash: Int

    var body: some View {
        let trade = figures.vehicleReceipts - figures.vehiclePayments
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "現金の動き", subtitle: "直近\(figures.weeks)週の締めまで。利益とは別に動きます")
            HStack(alignment: .top) {
                MetricView(title: "今の現金", value: cash.currency, tint: cash < 0 ? GameTheme.danger : GameTheme.ink)
                MetricView(title: "現金の増減", value: reportChange(figures.cashChange),
                           tint: figures.cashChange < 0 ? GameTheme.danger : profitInk)
                MetricView(title: "経常利益", value: reportChange(figures.ordinaryProfit),
                           tint: figures.ordinaryProfit < 0 ? GameTheme.danger : profitInk)
            }
            LedgerLine("車を売って入った額", reportChange(figures.vehicleReceipts))
            LedgerLine("車の仕入れに払った額", reportChange(-figures.vehiclePayments))
            LedgerLine("経費と利息に払った額", reportChange(-figures.cashExpenses))
            LedgerLine("借入・投資・売却・整備など", reportChange(figures.cashChange - trade + figures.cashExpenses))
        }.gameCard(padding: 14)
    }
}

private struct StockAndDebt: View {
    @EnvironmentObject private var game: GameEngine
    let showFinance: () -> Void

    var body: some View {
        let room = max(0, game.borrowingLimit - game.debt)
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "在庫と借入")
            HStack(alignment: .top) {
                MetricView(title: "在庫に入れたお金", value: game.inventoryAssetValue().currency, detail: "店頭 \(game.totalInventory)台")
                MetricView(title: "平均の在庫期間", value: String(format: "%.1f週", game.averageInventoryWeeks()))
                MetricView(title: "12週を超えた車", value: "\(oldUnits)台")
            }
            Divider()
            HStack(alignment: .top) {
                MetricView(title: "借入残高", value: game.debt.currency, detail: "利息 月\(game.monthlyInterest(on: game.debt).currency)")
                MetricView(title: "借入の年利", value: String(format: "%.1f%%", game.effectiveAnnualBorrowingRatePercent),
                           detail: "信用評価 \(game.creditRating)")
                MetricView(title: "あと借りられる額", value: room.currency)
            }
            Button(action: showFinance) {
                Label("財務諸表と借入・返済", systemImage: "yensign.circle.fill")
                    .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 34)
            }.buttonStyle(.gameSecondary).tint(GameTheme.navy)
        }.gameCard(padding: 14)
    }

    private var oldUnits: Int {
        game.stores.flatMap(\.inventory).reduce(0) { $0 + (game.inventoryAgeWeeks(for: $1) > 12 ? $1.count : 0) }
    }
}

/// 1年間の利益と、同じ月の外部環境。目盛りの違う数字は、同じ横軸の別の図に分ける。
private struct EconomyAndProfit: View {
    @EnvironmentObject private var game: GameEngine

    private struct Month: Identifiable {
        let id: Int
        let tick: String
        let profit: Int
        let demand: Double?
    }

    private var months: [Month] {
        let demand = Dictionary(grouping: game.economicHistory) { ($0.turn - 1) / 4 }
            .mapValues { weeks in weeks.reduce(0) { $0 + $1.state.usedCarDemandIndex } / Double(weeks.count) * 100 }
        return game.monthlyReports.prefix(12).reversed().map { report in
            let order = (report.year - 2026) * 12 + report.month - 1
            return Month(id: order, tick: "\(report.month)月", profit: report.ordinaryProfit, demand: demand[order])
        }
    }

    var body: some View {
        let months = months
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "外の動きと利益", subtitle: "今の値と、4週前からの変化")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: 3),
                      alignment: .leading, spacing: 10) {
                fact("中古車の需要", percent: \.state.usedCarDemandIndex, now: game.marketDemandIndex)
                fact("地価", percent: \.cityLandPriceIndex, now: game.cityLandPriceIndex)
                fact("物価", percent: \.state.costPressureIndex, now: game.economicState.costPressureIndex)
                MetricView(title: "市場の金利", value: String(format: "%.1f%%", game.economicState.baseInterestRatePercent),
                           detail: past.map { pointChange(game.economicState.baseInterestRatePercent - $0.state.baseInterestRatePercent) })
                MetricView(title: "銀行の貸し方", value: game.creditMarketConditionLabel)
                MetricView(title: "採用の給料相場", value: "\(Int((game.currentHiringWageMultiplier * 100).rounded()))%")
            }
            if months.count > 1 {
                Divider()
                Text("月の経常利益（万円）").font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                Chart(months) { month in
                    BarMark(x: .value("月", month.id), y: .value("経常利益", month.profit), width: .fixed(14))
                        .foregroundStyle(month.profit < 0 ? GameTheme.danger : profitInk)
                        .accessibilityLabel(month.tick).accessibilityValue(month.profit.currency)
                }
                .chartXScale(domain: span(months)).chartXAxis(.hidden)
                .chartYAxis { axis }.frame(height: 104)
                Text("中古車の需要（平年は100）").font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                Chart(months) { month in
                    if let demand = month.demand {
                        LineMark(x: .value("月", month.id), y: .value("需要", demand))
                            .foregroundStyle(GameTheme.goldDark).lineStyle(StrokeStyle(lineWidth: 2.5))
                            .accessibilityLabel(month.tick).accessibilityValue("\(Int(demand.rounded()))")
                    }
                }
                .chartXScale(domain: span(months)).chartYScale(domain: demandRange(months))
                .chartXAxis {
                    AxisMarks(values: months.map(\.id)) { value in
                        if let id = value.as(Int.self), let month = months.first(where: { $0.id == id }) {
                            AxisValueLabel { Text(month.tick).font(.caption2) }
                        }
                    }
                }
                .chartYAxis { axis }.frame(height: 92)
            } else {
                Text("月の締めを2回迎えると、利益と需要の動きを見比べられます。").font(.caption).foregroundStyle(.secondary)
            }
        }.gameCard(padding: 14)
    }

    // 2つの図の横の位置をそろえるため、縦の目盛りの幅を同じにする。
    private var axis: some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
            AxisGridLine()
            AxisValueLabel {
                if let amount = value.as(Double.self) {
                    Text(Int(amount.rounded()).formatted()).font(.caption2).frame(width: 40, alignment: .trailing)
                }
            }
        }
    }

    private func span(_ months: [Month]) -> ClosedRange<Double> {
        Double(months.first?.id ?? 0) - 0.5 ... Double(months.last?.id ?? 0) + 0.5
    }

    /// 動きの小さい月が続いても、目盛りが同じ整数に重ならない幅を取る。
    private func demandRange(_ months: [Month]) -> ClosedRange<Double> {
        let values = months.compactMap(\.demand)
        return ((values.min() ?? 100) - 5).rounded(.down)...((values.max() ?? 100) + 5).rounded(.up)
    }

    private var past: EconomicWeekRecord? { game.economicHistory.dropLast(4).last }

    private func fact(_ title: String, percent value: KeyPath<EconomicWeekRecord, Double>, now: Double) -> MetricView {
        MetricView(title: title, value: "\(Int((now * 100).rounded()))%",
                   detail: past.map { pointChange((now - $0[keyPath: value]) * 100) })
    }
}

/// 打ち手を実行する前に、同じ見通しの計算へ仮の条件を入れて、前と後を並べる。
struct ScenarioPlanner: View {
    @EnvironmentObject private var game: GameEngine
    @State private var scenario = ManagementScenario()

    var body: some View {
        let before = game.companyFourWeekForecast
        let after = game.companyFourWeekForecast(in: scenario)
        let stores = game.stores.filter(\.isOperational)
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "もし変えたら", subtitle: "条件を動かすと、4週間の数字がどう変わるかを試せます。会社には影響しません。")
            VStack(spacing: 7) {
                HStack(spacing: 6) {
                    Text("4週間").frame(maxWidth: .infinity, alignment: .leading)
                    Text("今のまま").frame(width: 88, alignment: .trailing)
                    Text("変えた後").frame(width: 88, alignment: .trailing)
                    Text("差").frame(width: 72, alignment: .trailing)
                }.font(.caption.bold()).foregroundStyle(.secondary)
                compare("固定費", before.fixedCosts, after.fixedCosts)
                HStack(spacing: 6) {
                    Text("損益分岐台数").frame(maxWidth: .infinity, alignment: .leading)
                    Text(units(before.breakEvenUnits)).frame(width: 88, alignment: .trailing)
                    Text(units(after.breakEvenUnits)).frame(width: 88, alignment: .trailing)
                    Text("").frame(width: 72)
                }.modifier(ScenarioRow())
                HStack(spacing: 6) {
                    Text("販売台数").frame(maxWidth: .infinity, alignment: .leading)
                    Text(salesRange(before)).frame(width: 88, alignment: .trailing)
                    Text(salesRange(after)).frame(width: 88, alignment: .trailing)
                    Text("").frame(width: 72)
                }.modifier(ScenarioRow())
                compare("営業利益", middle(before.operatingProfitLow, before.operatingProfitHigh),
                        middle(after.operatingProfitLow, after.operatingProfitHigh))
                compare("支払利息", before.interest, after.interest)
                compare("経常利益", middle(before.ordinaryProfitLow, before.ordinaryProfitHigh),
                        middle(after.ordinaryProfitLow, after.ordinaryProfitHigh))
                compare("4週後の現金", middle(before.endingCashLow, before.endingCashHigh),
                        middle(after.endingCashLow, after.endingCashHigh))
            }
            Divider()
            slider("来店の増減（景気など）", value: scenario.visitChangePercent, range: -40...40, step: 5,
                   label: scenario.visitChangePercent == 0 ? "±0%" : signed(String(format: "%+d%%", scenario.visitChangePercent))) { scenario.visitChangePercent = $0 }
            ForEach(stores) { store in
                let amount = scenario.advertising[store.id] ?? store.advertising
                slider(stores.count > 1 ? "\(store.name)の広告費" : "月の広告費", value: amount, range: 0...500, step: 20,
                       label: amount.currency) { scenario.advertising[store.id] = $0 == store.advertising ? nil : $0 }
            }
            let lowest = -(min(game.debt, max(0, game.cash)) / 500 * 500)
            let highest = max(0, game.borrowingLimit - game.debt) / 500 * 500
            if lowest < highest {
                slider("借入と返済", value: scenario.borrowing, range: lowest...highest, step: 500,
                       label: scenario.borrowing == 0 ? "なし" : scenario.borrowing > 0
                           ? "\(scenario.borrowing.currency)借りる" : "\((-scenario.borrowing).currency)返す") { scenario.borrowing = $0 }
            }
            if before.plannedPurchases > 0 {
                Toggle("社員の仕入れを止める（約\(before.plannedPurchases)台分）", isOn: $scenario.stopsStaffBuying)
                    .font(.subheadline.bold()).tint(GameTheme.teal)
            }
            if stores.contains(where: { !$0.employees.isEmpty }) {
                DisclosureGroup("社員を減らした場合") {
                    VStack(spacing: 8) {
                        ForEach(stores) { store in
                            ForEach(store.employees) { employee in
                                Toggle(isOn: Binding(
                                    get: { scenario.dismissedEmployees.contains(employee.id) },
                                    set: { leaves in
                                        if leaves { scenario.dismissedEmployees.insert(employee.id) }
                                        else { scenario.dismissedEmployees.remove(employee.id) }
                                    }
                                )) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(employee.name).font(.subheadline.bold())
                                        SpecGrid([SpecCell("店", store.name), SpecCell("担当", employee.assignment.name),
                                                  SpecCell("月給", employee.monthlySalary.currency)])
                                    }
                                }.tint(GameTheme.teal).padding(.trailing, 4)
                            }
                        }
                    }.padding(.top, 8)
                }.font(.subheadline.bold())
            }
            Button { scenario = ManagementScenario() } label: {
                Label("今の条件に戻す", systemImage: "arrow.counterclockwise")
                    .font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 32)
            }.tint(GameTheme.navy).disabled(scenario == ManagementScenario())
            Text("利益と現金は、見通しの幅の真ん中の額です。下の「損益分岐点」は、予測の上限まで売れた場合から始まるので、額が違います。在庫とほかの条件が今のまま続くとした計算で、結果を約束するものではありません。金利は今の年利で計算します。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.gameCard(padding: 14)
    }

    private func salesRange(_ forecast: FourWeekForecast) -> String {
        forecast.salesLow == forecast.salesHigh ? "\(forecast.salesHigh)台" : "\(forecast.salesLow)〜\(forecast.salesHigh)台"
    }
    private func middle(_ low: Int, _ high: Int) -> Int { (low + high) / 2 }
    private func units(_ count: Int?) -> String { count.map { "\($0)台" } ?? "—" }

    private func compare(_ title: String, _ before: Int, _ after: Int) -> some View {
        HStack(spacing: 6) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Text(before.currency).frame(width: 88, alignment: .trailing)
            Text(after.currency).frame(width: 88, alignment: .trailing)
            Text(reportChange(after - before)).frame(width: 72, alignment: .trailing).foregroundStyle(GameTheme.navy)
        }.modifier(ScenarioRow())
    }

    private func slider(_ title: String, value: Int, range: ClosedRange<Int>, step: Int, label: String,
                        set: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 1) {
            HStack {
                Text(title)
                Spacer()
                Text(label).foregroundStyle(GameTheme.navy).monospacedDigit()
            }.font(.subheadline.bold())
            Slider(value: Binding(get: { Double(value) }, set: { set(Int($0.rounded())) }),
                   in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step))
                .tint(GameTheme.teal).accessibilityLabel(title).accessibilityValue(label)
        }
    }
}

private struct ScenarioRow: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityElement(children: .combine)
    }
}
