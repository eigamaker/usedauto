import SwiftUI
import Charts

/// The same framed illustration and score strip are used throughout the report.
struct DetailCover<Score: View>: View {
    let art: String
    let caption: String
    @ViewBuilder var score: () -> Score
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 0))
        let frame = RoundedRectangle(cornerRadius: 18)
        VStack(spacing: 0) {
            IllustratedBanner(asset: art)
                .overlay(alignment: .bottomLeading) {
                    Text(caption).font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(GameTheme.hudEdge.opacity(0.89), in: RoundedRectangle(cornerRadius: 9))
                        .padding(9)
                }
            layout { score() }
                .padding(.horizontal, 6).padding(.vertical, 12)
                .foregroundStyle(.white).background(GameTheme.hudBottom)
        }
        .clipShape(frame)
        .overlay(frame.strokeBorder(GameTheme.ink, lineWidth: 1.6))
        .background(frame.fill(GameTheme.panelLip).offset(y: 3))
        .padding(.bottom, 3)
    }
}

struct DetailScore: View {
    let title: String
    let value: String
    let color: Color

    init(_ title: String, _ value: String, highlight: Bool = false, loss: Bool = false) {
        self.title = title
        self.value = value
        color = loss ? Color(red: 1, green: 0.65, blue: 0.49) : highlight ? GameTheme.gold : .white
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.caption.bold())
            Text(value).font(.system(.title2, design: .rounded, weight: .black))
                .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 3).frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// Keep the subject of a panoramic scene in frame at thumbnail size.
private func thumbnailAnchor(_ art: String) -> Alignment {
    switch art {
    case "ActionPurchase", "PressSale": .trailing
    case "DetailTalk", "PressRival", "WeekHandover": .leading
    default: .center
    }
}

struct IllustratedNote: View {
    var art: String
    var title: String
    var notes: [String]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(decorative: art).resizable().scaledToFill()
                .frame(width: 95, height: 78, alignment: thumbnailAnchor(art)).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.subheadline.weight(.heavy)).foregroundStyle(GameTheme.hudTop)
                ForEach(notes.indices, id: \.self) { i in
                    if i > 0 { Divider() }
                    Text(notes[i]).font(.subheadline.weight(.medium)).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.gameCard(padding: 10)
    }
}

extension WeeklyReportCategory {
    var illustration: String {
        switch self {
        case .procurement: "ActionPurchase"
        case .sales: "WeekHandover"
        case .operations: "DetailGarage"
        case .market: "PressTown"
        case .management: "MonthReview"
        }
    }
}

struct StoreResultsBoard: View {
    @EnvironmentObject private var game: GameEngine
    let stores: [StoreWeeklyResult]
    @State private var selection: UUID?
    @State private var expanded = false

    var body: some View {
        if stores.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(stores) { store in
                        let chosen = (selection ?? stores.first?.id) == store.id
                        Button {
                            selection = store.id
                            expanded = false
                        } label: {
                            VStack(spacing: 3) {
                                Text(store.storeName).font(.caption.bold())
                                Text(reportChange(store.operatingProfit)).font(.subheadline.weight(.heavy))
                                    .foregroundStyle(chosen ? GameTheme.gold : store.operatingProfit < 0 ? GameTheme.danger : profitInk)
                            }
                            .foregroundStyle(chosen ? .white : GameTheme.ink)
                            .padding(.vertical, 7).padding(.horizontal, 13)
                            .background(chosen ? GameTheme.navy : GameTheme.panel, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .accessibilityValue(chosen ? "選択中" : "")
                        .accessibilityHint("この店舗の営業利益と販売要因を表示")
                        .buttonStyle(.gamePress)
                    }
                }
            }.scrollIndicators(.hidden)
        }
        if let store = stores.first(where: { $0.id == selection }) ?? stores.first {
            let art = game.stores.first(where: { $0.id == store.id })?.type.storefront ?? "DetailEstate"
            DetailCover(art: art, caption: store.storeName) {
                DetailScore("販売台数", "\(store.sales)台")
                DetailScore("売上高", store.revenue.currency)
                DetailScore("営業利益", reportChange(store.operatingProfit), highlight: true, loss: store.operatingProfit < 0)
            }
            if !store.causes.isEmpty {
                causes(store.causes)
            }
        } else {
            IllustratedNote(art: "ShopBuilding", title: "店舗別成績", notes: ["この週の店舗実績はありません。"])
        }
    }

    private func causes(_ factors: [ResultCause]) -> some View {
        let sorted = factors.sorted { abs($0.effect) > abs($1.effect) }
        let scale = max(abs(sorted.first?.effect ?? 0), 0.1)
        return VStack(alignment: .leading, spacing: 13) {
            Text("販売台数を左右したもの").font(.headline.weight(.heavy))
            ForEach(sorted.prefix(expanded ? factors.count : 4)) { factor in
                HStack(spacing: 11) {
                    let art = artwork(for: factor.title)
                    Image(decorative: art).resizable().scaledToFill()
                        .frame(width: 74, height: 53, alignment: thumbnailAnchor(art)).clipped().clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(spacing: 7) {
                        HStack {
                            Text(factor.title).font(.subheadline.bold())
                            Spacer(minLength: 3)
                            Text(String(format: "%+.1f台", factor.effect))
                                .font(.subheadline.weight(.heavy)).fixedSize()
                                .foregroundStyle(factor.effect < 0 ? GameTheme.danger : profitInk)
                        }
                        GeometryReader { geo in
                            let half = geo.size.width / 2
                            let width = half * abs(factor.effect) / scale
                            ZStack(alignment: .leading) {
                                Capsule().fill(GameTheme.sand.opacity(0.48))
                                Capsule().fill(factor.effect < 0 ? GameTheme.orange : GameTheme.teal)
                                    .frame(width: width).offset(x: factor.effect < 0 ? half - width : half)
                                Rectangle().fill(GameTheme.panelEdge).frame(width: 1.5, height: 16).offset(x: half - 0.75)
                            }.frame(height: 10)
                        }.frame(height: 12).accessibilityHidden(true)
                    }
                }.accessibilityElement(children: .combine)
            }
            if factors.count > 4 {
                Button {
                    expanded.toggle()
                } label: {
                    Label(expanded ? "上位4件に戻す" : "残りの\(factors.count - 4)件を見る",
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 38)
                }.buttonStyle(.gamePress)
            }
        }.gameCard(padding: 14)
    }

    private func artwork(for title: String) -> String {
        if title.contains("競") { return "PressRival" }
        if title.contains("広告") { return "PressSale" }
        if title.contains("日経") { return "PressEconomy" }
        if title.contains("立地") || title.contains("人口") { return "PressTown" }
        if title.contains("在庫") { return "ShowroomLot" }
        if title.contains("開店") { return "ShopBuilding" }
        if title.contains("口コミ") { return "WeekHandover" }
        return "DetailTalk"
    }
}

// Compare two amounts on one scale, also showing negative gross margins explicitly.
struct AmountComparison: View {
    let first: String
    let incoming: Int
    let second: String
    let outgoing: Int

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 9) {
            row(first, incoming, incoming < 0 ? GameTheme.danger : GameTheme.teal)
            row(second, outgoing, GameTheme.orange)
        }
    }

    private func row(_ title: String, _ amount: Int, _ color: Color) -> some View {
        GridRow {
            Text(title).font(.subheadline.bold())
            GeometryReader { geo in
                let fraction = CGFloat(abs(amount)) / CGFloat(max(abs(incoming), abs(outgoing), 1))
                Capsule().fill(GameTheme.sand.opacity(0.42))
                    .overlay(alignment: .leading) {
                        Capsule().fill(color.gradient).frame(width: geo.size.width * fraction)
                    }
            }.frame(height: 14).accessibilityHidden(true)
            Text(amount.currency).font(.subheadline.weight(.heavy))
                .gridColumnAlignment(.trailing)
        }.accessibilityElement(children: .combine)
    }
}

struct ExpenseWheel: View {
    let report: MonthlyPLReport
    @Environment(\.dynamicTypeSize) private var type

    private struct Expense: Identifiable {
        let id: String
        let cost: Int
        let color: Color
        init(_ name: String, _ cost: Int, _ color: Color) {
            id = name
            self.cost = cost
            self.color = color
        }
    }

    private var expenses: [Expense] {
        var items = [
            Expense("人件費", report.personnel, GameTheme.teal),
            Expense("賃料", report.rent, GameTheme.goldDark),
            Expense("広告費", report.advertising, GameTheme.hudTop),
            Expense("店舗・設備固定費", report.fixedCosts, Color(red: 0.87, green: 0.33, blue: 0.20)),
            Expense("減価償却", report.depreciation, Color(red: 0.49, green: 0.41, blue: 0.62)),
            Expense("支払利息", report.interest, Color(red: 0.45, green: 0.65, blue: 0.27))
        ]
        if report.customerClaims > 0 { items.append(Expense("販売後補償", report.customerClaims, GameTheme.panelEdge)) }
        return items.sorted { $0.cost > $1.cost }
    }

    var body: some View {
        let items = expenses
        let total = items.reduce(0) { $0 + $1.cost }
        let layout = type >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 14))
            : AnyLayout(HStackLayout(spacing: 14))
        VStack(alignment: .leading, spacing: 11) {
            Text("経費の内訳").font(.headline.weight(.heavy))
            layout {
                ZStack {
                    if total > 0 {
                        Chart(items) { item in
                            if item.cost > 0 {
                                SectorMark(angle: .value("経費", item.cost), innerRadius: .ratio(0.71), angularInset: 1)
                                    .cornerRadius(3).foregroundStyle(item.color)
                            }
                        }.accessibilityHidden(true)
                    } else {
                        Circle().strokeBorder(GameTheme.sand, lineWidth: 14)
                    }
                    VStack(spacing: 1) {
                        Image(decorative: "ResultRegister").resizable().scaledToFit()
                            .frame(width: 67).blendMode(.multiply)
                        Text(total.currency).font(.subheadline.weight(.heavy))
                            .lineLimit(1).minimumScaleFactor(0.55).frame(width: 76)
                            .accessibilityLabel("経費合計 \(total.currency)")
                    }
                }.frame(width: 124, height: 124)
                VStack(spacing: 8) {
                    ForEach(items) { item in
                        HStack(spacing: 5) {
                            Circle().fill(item.color).frame(width: 10, height: 10)
                            Text(item.id)
                            Spacer(minLength: 0)
                            Text(item.cost.currency).fontWeight(.heavy)
                        }
                        .font(.caption.bold()).accessibilityElement(children: .combine)
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).gameCard(padding: 14)
    }
}

struct WeeklyAmountBar: View {
    let amount: Int
    let high: Int
    let low: Int
    let height: CGFloat

    var body: some View {
        let unit = height / CGFloat(max(1, high - low))
        let baseline = CGFloat(high) * unit
        ZStack(alignment: .top) {
            Rectangle().fill(GameTheme.panelLip).frame(height: 1).offset(y: baseline)
            RoundedRectangle(cornerRadius: 4)
                .fill((amount >= 0 ? GameTheme.teal : GameTheme.orange).gradient)
                .frame(width: 30, height: CGFloat(abs(amount)) * unit)
                .offset(y: baseline - CGFloat(max(0, amount)) * unit)
        }.frame(height: height + 1, alignment: .top).accessibilityHidden(true)
    }
}

struct CashHistory: View {
    let weeks: [MonthlyReport]

    var body: some View {
        let high = max(0, weeks.map(\.cashChange).max() ?? 0)
        let low = min(0, weeks.map(\.cashChange).min() ?? 0)
        HStack(spacing: 0) {
            ForEach(weeks) { week in
                VStack(spacing: 6) {
                    Text("第\(week.week)週").font(.caption.bold())
                    WeeklyAmountBar(amount: week.cashChange, high: high, low: low, height: 58)
                    Text(reportChange(week.cashChange)).font(.subheadline.weight(.heavy))
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .foregroundStyle(week.cashChange < 0 ? GameTheme.danger : profitInk)
                }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            }
        }
    }
}
