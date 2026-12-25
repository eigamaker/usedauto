import SwiftUI
import Charts

// All money is in the game's native unit of 10,000 yen. A missing margin
// means no revenue, which must not look like a break-even period.
enum AnalysisMetric: String, Identifiable, CaseIterable {
    case profit = "営業利益", revenue = "売上高", units = "販売台数"
    case margin = "営業利益率", gross = "粗利", grossRate = "粗利率"
    case age = "平均在庫期間", cash = "締め時の現金増減"
    case balance = "月末現金", value = "月末企業価値"

    var id: Self { self }
    var unit: String {
        switch self {
        case .units: "台"
        case .margin, .grossRate: "%"
        case .age: "週"
        default: "万円"
        }
    }

    func format(_ number: Double?, change: Bool = false) -> String {
        guard let number else { return "—" }
        let sign = change && number > 0 ? "+" : ""
        switch self {
        case .units: return sign + "\(Int(number))台"
        case .margin, .grossRate: return sign + String(format: "%.1f", number) + (change ? "pt" : "%")
        case .age: return sign + String(format: "%.1f週", number)
        default: return sign + Int(number).currency
        }
    }
}

private protocol ClosedPeriod {
    var id: UUID { get }
    var year: Int { get }
    var month: Int { get }
    var sales: Int { get }
    var revenue: Int { get }
    var grossProfit: Int { get }
    var personnel: Int { get }
    var rent: Int { get }
    var advertising: Int { get }
    var depreciation: Int { get }
    var fixedCosts: Int { get }
    var interest: Int { get }
    var customerClaims: Int { get }
    var operatingProfit: Int { get }
    var cashChange: Int { get }
    var averageInventoryWeeks: Double { get }
}

extension MonthlyReport: ClosedPeriod {}
extension MonthlyPLReport: ClosedPeriod {}

struct TradingFigures {
    var profit = 0
    var revenue = 0
    var sales = 0
    var margin: Double? { revenue > 0 ? 100 * Double(profit) / Double(revenue) : nil }

    mutating func add(_ result: StoreWeeklyResult) {
        profit += result.operatingProfit
        revenue += result.revenue
        sales += result.sales
    }

    func value(_ metric: AnalysisMetric) -> Double? {
        switch metric {
        case .profit: Double(profit)
        case .revenue: Double(revenue)
        case .units: Double(sales)
        case .margin: margin
        default: nil
        }
    }
}

struct PerformancePoint: Identifiable {
    let id: UUID
    let date: String
    let tick: String
    let figures: TradingFigures
    fileprivate let period: (any ClosedPeriod)?

    fileprivate init(_ entry: any ClosedPeriod) {
        id = entry.id
        let week = (entry as? MonthlyReport)?.week
        date = "\(String(entry.year))年\(entry.month)月" + (week.map { " 第\($0)週" } ?? "")
        tick = week.map { "\(entry.month)月\($0)週" } ?? "\(entry.month)月"
        figures = TradingFigures(profit: entry.operatingProfit, revenue: entry.revenue, sales: entry.sales)
        period = entry
    }

    init(week: MonthlyReport, result: StoreWeeklyResult) {
        id = week.id
        date = "\(String(week.year))年\(week.month)月 第\(week.week)週"
        tick = "\(week.month)月\(week.week)週"
        var totals = TradingFigures()
        totals.add(result)
        figures = totals
        period = nil
    }

    func value(_ metric: AnalysisMetric) -> Double? {
        switch metric {
        case .age: return period?.averageInventoryWeeks
        case .cash: return period.map { Double($0.cashChange) }
        case .gross: return period.map { Double($0.grossProfit) }
        case .grossRate:
            guard let period, period.revenue > 0 else { return nil }
            return 100 * Double(period.grossProfit) / Double(period.revenue)
        case .balance: return (period as? MonthlyPLReport).map { Double($0.endingCash) }
        case .value: return (period as? MonthlyPLReport).map { Double($0.companyValue) }
        default: return figures.value(metric)
        }
    }
}

private enum Expense: String, CaseIterable {
    case staff = "人件費", rent = "賃料", ads = "広告費", premises = "店舗・設備費"
    case depreciation = "減価償却", interest = "利息", claims = "補償費"

    func amount(_ row: any ClosedPeriod) -> Int {
        switch self {
        case .staff: row.personnel
        case .rent: row.rent
        case .ads: row.advertising
        case .premises: row.fixedCosts
        case .depreciation: row.depreciation
        case .interest: row.interest
        case .claims: row.customerClaims
        }
    }
}

private struct PeriodTotal {
    var gross = 0
    var figures = TradingFigures()
    var costs: [Expense: Int] = [:]

    init(_ rows: [PerformancePoint]) {
        for row in rows {
            guard let period = row.period else { continue }
            gross += period.grossProfit
            figures.sales += period.sales
            figures.profit += period.operatingProfit
            figures.revenue += period.revenue
            for item in Expense.allCases {
                costs[item, default: 0] += item.amount(period)
            }
        }
    }
}

enum HistorySpan: String, CaseIterable, Identifiable {
    case four = "4週", twelve = "12週", halfYear = "24週", months = "12か月"
    var id: Self { self }
    var count: Int {
        switch self {
        case .four: 4
        case .twelve, .months: 12
        case .halfYear: 24
        }
    }
    var monthly: Bool { self == .months }
}

struct PeriodPicker: View {
    @Binding var span: HistorySpan
    var withMonths = false

    var body: some View {
        Picker("集計期間", selection: $span) {
            ForEach(HistorySpan.allCases.filter { withMonths || !$0.monthly }) { item in
                Text(item.rawValue).tag(item)
            }
        }.pickerStyle(.segmented)
    }
}

/// A report link ends the series at that close, including when opened from
/// the archive. Only the visible window and its comparison are materialized.
struct BusinessHistory: View {
    @EnvironmentObject private var game: GameEngine
    var through: UUID? = nil
    var monthly = false
    @State private var span: HistorySpan = .twelve
    @State private var page = 0
    @State private var opened: PerformancePoint?

    private func window<T: ClosedPeriod>(_ reports: [T], length: Int) -> some View {
        let start = through.map { id in reports.firstIndex { $0.id == id } ?? reports.count } ?? 0
        let available = reports.count - start
        let offset = min(page, max(0, available - 1) / length) * length
        let recent = reports.dropFirst(start + offset).prefix(length * 2)
        let points = recent.prefix(length).reversed().map { PerformancePoint($0) }
        let previous = recent.dropFirst(length).map { PerformancePoint($0) }
        let months = T.self == MonthlyPLReport.self
        return VStack(spacing: 13) {
            if !points.isEmpty {
                HStack {
                    pageButton(-1, disabled: offset + length >= available)
                    Spacer()
                    VStack(spacing: 3) {
                        Text("\(points.count)\(months ? "か月" : "週間")の実績").font(.subheadline.weight(.heavy))
                        Text(periodRange(points)).font(.caption.bold()).minimumScaleFactor(0.75).lineLimit(1)
                    }
                    Spacer()
                    pageButton(1, disabled: offset == 0)
                }
                .foregroundStyle(GameTheme.navy)
                PerformanceChart(points: points, preceding: previous.first, monthly: months,
                                 comparison: previous, open: through == nil ? { opened = $0 } : nil)
                    .id(months)
            } else {
                IllustratedNote(art: "DetailJournal", title: months ? "月次決算は月末に作成" : "最初の週の締めを待っています",
                                notes: [months ? "毎月第4週が終わると、月別の推移と月末の資産を確認できます。" : "週を進めると、確定した売上や利益を比較できます。"])
            }
        }
    }

    private func periodRange(_ points: [PerformancePoint]) -> String {
        guard let first = points.first, let last = points.last else { return "" }
        return first.id == last.id ? first.date : first.date + " 〜 " + last.date
    }

    private func pageButton(_ direction: Int, disabled: Bool) -> some View {
        Button { page -= direction } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.bold()).frame(width: 38, height: 38)
                .background(GameTheme.panel, in: Circle())
        }
        .buttonStyle(.gamePress).disabled(disabled).opacity(disabled ? 0.32 : 1)
        .accessibilityLabel(direction < 0 ? "前の期間" : "次の期間")
    }

    var body: some View {
        VStack(spacing: 10) {
            if !monthly {
                PeriodPicker(span: $span, withMonths: through == nil)
                    .onChange(of: span) { _, _ in page = 0 }
            }
            if monthly || span.monthly {
                window(game.monthlyReports, length: HistorySpan.months.count)
            } else {
                window(game.reports, length: span.count)
            }
        }
        .sheet(item: $opened) { point in
            if let week = point.period as? MonthlyReport { MonthlyReportView(report: week) }
            if let month = point.period as? MonthlyPLReport { MonthlyPLDashboardView(report: month) }
        }
    }
}

struct PerformanceChart: View {
    let points: [PerformancePoint]
    var preceding: PerformancePoint? = nil
    var monthly = false
    var storeOnly = false
    var comparison: [PerformancePoint] = []
    var open: ((PerformancePoint) -> Void)? = nil
    @State private var metric: AnalysisMetric = .profit
    @State private var selected: Int?
    @State private var held: Double?
    @State private var singlePeriod = true

    private var metrics: [AnalysisMetric] {
        if storeOnly { return [.profit, .revenue, .units, .margin] }
        return AnalysisMetric.allCases.filter { monthly || ($0 != .balance && $0 != .value) }
    }

    var body: some View {
        if !points.isEmpty {
            let index = min(points.count - 1, max(0, selected ?? points.count - 1))
            let point = points[index]
            let prior = index > 0 ? points[index - 1] : preceding
            let value = point.value(metric)
            let baseline = prior?.value(metric)
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Menu {
                        Picker("表示する指標", selection: $metric) {
                            ForEach(metrics) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Label(metric.rawValue, systemImage: "chevron.up.chevron.down")
                            .font(.subheadline.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 11).padding(.vertical, 8)
                            .background(GameTheme.navy, in: Capsule())
                    }
                    Spacer()
                    Text("単位  \(metric.unit)").font(.caption.bold()).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(metric.format(value)).font(.title.weight(.black)).minimumScaleFactor(0.55)
                    Spacer(minLength: 4)
                    if let value, let baseline {
                        Text((monthly ? "前月比 " : "前週比 ") + metric.format(value - baseline, change: true))
                            .font(.caption.bold()).foregroundStyle(GameTheme.navy).minimumScaleFactor(0.7)
                    }
                }.lineLimit(1).monospacedDigit()
                plot(index: index)
                    .onChange(of: points.last?.id) { _, _ in
                        selected = nil
                        held = nil
                    }
                HStack {
                    Button { selected = index - 1 } label: { stepIcon("left") }
                        .disabled(index == 0).accessibilityLabel("前の記録")
                    Spacer(minLength: 4)
                    if let open {
                        Button { open(point) } label: {
                            Label(point.date, systemImage: "doc.text.magnifyingglass")
                                .font(.subheadline.bold()).underline()
                        }.accessibilityHint("この期間のレポートを開く")
                    } else {
                        Text(point.date).font(.subheadline.bold())
                    }
                    Spacer(minLength: 4)
                    Button { selected = index + 1 } label: { stepIcon("right") }
                        .disabled(index == points.count - 1).accessibilityLabel("次の記録")
                }.tint(GameTheme.navy)
                if metric == .cash {
                    Text("週の締め処理による増減。営業中の支払いを含む現金残高の差とは異なります。").font(.caption)
                } else if metric == .margin || metric == .grossRate {
                    Text("売上がゼロの期間は率を算出できないため、空欄で表示します。").font(.caption)
                }
            }.gameCard(padding: 13)
            if !storeOnly {
                if points.count > 1 {
                    Picker("利益分析の対象", selection: $singlePeriod) {
                        Text(monthly ? "選択した月" : "選択した週").tag(true)
                        Text("期間全体").tag(false)
                    }.pickerStyle(.segmented)
                }
                if singlePeriod || points.count == 1 {
                    ProfitDrivers(points: [point], previous: prior.map { [$0] } ?? [], monthly: monthly)
                } else {
                    ProfitDrivers(points: points, previous: comparison, monthly: monthly)
                }
            }
        }
    }

    private func stepIcon(_ side: String) -> some View {
        Image(systemName: "chevron.\(side).circle.fill").font(.title2)
            .frame(width: 40, height: 38).contentShape(Rectangle())
    }

    private func plot(index: Int) -> some View {
        let values = points.map { $0.value(metric) }
        let ticks = Array(Set([0, (points.count - 1) / 2, points.count - 1])).sorted()
        let lower = min(0, values.compactMap { $0 }.min() ?? 0)
        let upper = max(0, values.compactMap { $0 }.max() ?? 0)
        let pad = upper == lower ? 1.0 : max(0.1, (upper - lower) * 0.10)
        return Chart {
            RuleMark(y: .value("基準", 0.0)).foregroundStyle(GameTheme.ink.opacity(0.45))
            ForEach(points.indices, id: \.self) { i in
                if let amount = values[i] {
                    RectangleMark(xStart: .value("開始", Double(i) - 0.32),
                                  xEnd: .value("終了", Double(i) + 0.32),
                                  yStart: .value("基準", 0.0), yEnd: .value(metric.rawValue, amount))
                        .foregroundStyle(amount < 0 ? GameTheme.danger : profitInk)
                        .opacity(i == index ? 1 : 0.62)
                        .cornerRadius(3)
                        .accessibilityLabel(points[i].date)
                        .accessibilityValue(metric.format(amount))
                }
                if i == index {
                    RuleMark(x: .value("選択", Double(i)))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .foregroundStyle(GameTheme.goldDark)
                    if let amount = values[i] {
                        PointMark(x: .value("時点", Double(i)), y: .value(metric.rawValue, amount))
                            .symbolSize(75).foregroundStyle(GameTheme.navy)
                    }
                }
            }
        }
        .chartXScale(domain: -0.5...(Double(points.count) - 0.5))
        .chartYScale(domain: (lower - pad)...(upper + pad))
        .chartXAxis {
            AxisMarks(values: ticks.map(Double.init)) { value in
                if let number = value.as(Double.self), points.indices.contains(Int(number)) {
                    AxisValueLabel { Text(points[Int(number)].tick).font(.caption2.bold()) }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
        .chartXSelection(value: $held)
        .onChange(of: held) { _, value in
            if let value { selected = min(points.count - 1, max(0, Int(value.rounded()))) }
        }
        .frame(height: 164)
    }
}


private struct ProfitDrivers: View {
    struct Driver: Identifiable {
        let label: String
        let amount: Int
        var id: String { label }
    }
    let current: PeriodTotal
    let previous: PeriodTotal?
    let count: String
    let heading: String
    let drivers: [Driver]

    init(points: [PerformancePoint], previous: [PerformancePoint], monthly: Bool) {
        let total = PeriodTotal(points)
        current = total
        count = "\(points.count)" + (monthly ? "か月" : "週間")
        heading = points.count == 1 ? points[0].date : "\(count)の合計"
        let prior = previous.count == points.count ? PeriodTotal(previous) : nil
        self.previous = prior
        var entries = [Driver(label: "粗利", amount: total.gross - (prior?.gross ?? 0))]
        for cost in Expense.allCases {
            let contribution = (prior?.costs[cost] ?? 0) - (total.costs[cost] ?? 0)
            if contribution != 0 { entries.append(Driver(label: cost.rawValue, amount: contribution)) }
        }
        drivers = entries
    }

    var body: some View {
        let total = current.figures
        let scale = max(1, drivers.map { abs($0.amount) }.max() ?? 1)
        let difference = total.profit - (previous?.figures.profit ?? 0)
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: heading)
            HStack {
                MetricView(title: "売上高", value: total.revenue.currency, detail: "\(total.sales)台販売")
                MetricView(title: "営業利益", value: total.profit.currency, detail: "粗利 \(current.gross.currency)",
                           tint: total.profit < 0 ? GameTheme.danger : profitInk)
                MetricView(title: "営業利益率", value: AnalysisMetric.margin.format(total.margin))
            }
            Divider()
            HStack {
                Text(previous == nil ? "利益の内訳" : "利益が動いた理由").font(.headline.bold())
                Spacer()
                Text(reportChange(difference)).font(.headline.bold()).monospacedDigit()
                    .foregroundStyle(difference < 0 ? GameTheme.danger : profitInk)
            }
            Text(previous == nil ? "粗利から経費を引いた額が営業利益です。" : "直前の\(count)と比較。費用が減ると利益にはプラスです。")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(drivers) { item in
                HStack(spacing: 9) {
                    Text(item.label).frame(width: 72, alignment: .leading)
                    SignedBar(value: item.amount, limit: scale)
                    Text(reportChange(item.amount)).monospacedDigit().frame(width: 92, alignment: .trailing)
                }
                .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.68)
                .accessibilityElement(children: .combine)
            }
            if let previous {
                Text("前の営業利益 \(previous.figures.profit.currency)　→　\(total.profit.currency)")
                    .font(.caption.bold()).foregroundStyle(GameTheme.navy)
            }
        }.gameCard(padding: 14)
        if let key = drivers.max(by: { abs($0.amount) < abs($1.amount) }), key.amount != 0, previous != nil {
            let movement = key.amount > 0 ? "押し上げ" : "押し下げ"
            let note = key.label == "粗利" ? "車両別の粗利と販売台数を見比べてみましょう。" : "過去のレポートで「\(key.label)」が動いた時期を確認しましょう。"
            AnalystNote(text: "影響が最も大きいのは\(key.label)です。営業利益を\(abs(key.amount).currency)\(movement)ました。" + note)
        }
    }
}

struct SignedBar: View {
    let value: Int
    let limit: Int
    var body: some View {
        GeometryReader { proxy in
            let half = proxy.size.width / 2
            let width = half * CGFloat(abs(value)) / CGFloat(max(1, limit))
            ZStack(alignment: .leading) {
                Capsule().fill(GameTheme.sand.opacity(0.45)).frame(height: 8)
                Capsule().fill(value < 0 ? GameTheme.danger : profitInk)
                    .frame(width: width, height: 10).offset(x: value < 0 ? half - width : half)
                Rectangle().fill(GameTheme.ink.opacity(0.5)).frame(width: 1).offset(x: half)
            }
        }.frame(height: 15).accessibilityHidden(true)
    }
}

struct AnalystNote: View {
    let text: String
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            GuideAvatarView(expression: .point, size: 53).accessibilityHidden(true)
            Text(text).font(.subheadline.weight(.semibold)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(GameTheme.ink).gameCard(padding: 11)
    }
}

struct PerformanceHistoryLink: View {
    let id: UUID
    var monthly = false

    var body: some View {
        NavigationLink {
            ReportPaper { BusinessHistory(through: id, monthly: monthly) }
                .navigationTitle(monthly ? "月別の業績" : "週別の業績")
        } label: {
            HStack(spacing: 12) {
                Image(decorative: "DetailLedger").resizable().scaledToFill()
                    .frame(width: 83, height: 60, alignment: .trailing).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Label("業績の推移", systemImage: "chart.xyaxis.line").font(.headline.bold())
                    Text(monthly ? "この月までの利益を分析" : "この週までの利益を分析")
                        .font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold())
            }
            .gameCard(padding: 9)
        }.buttonStyle(.gamePress)
    }
}

