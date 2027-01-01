import SwiftUI

// Presentation uses the completed period, including when opened from the archive.
let profitInk = Color(red: 0.02, green: 0.40, blue: 0.36)
func reportChange(_ value: Int) -> String {
    value == 0 ? "±0円" : (value > 0 ? "+" : "") + value.currency
}

private func rate(_ value: Double) -> String { String(format: "%.1f%%", value * 100) }

extension MonthlyReport {
    var scene: String {
        if headline.hasPrefix("資金危機") || customerClaims > 0 { return "WeekService" }
        if sales == 0 { return "WeekQuiet" }
        return ordinaryProfit < 0 ? "WeekService" : "WeekHandover"
    }

    /// 新聞の日付は発行した週なので、結果の方には、どの週の数字かを書く。
    var period: String { "\(month)月 第\(week)週" }

    var message: String {
        if headline.hasPrefix("資金危機") || headline.hasPrefix("目標達成") || customerClaims > 0 { return headline }
        if headline.hasPrefix("開店") { return headline }
        if extraordinaryProfit != 0 {
            return "今週は、毎月の商売とは別の\(extraordinaryProfit > 0 ? "利益" : "損失")が\(abs(extraordinaryProfit).currency)ありました。経常利益と分けて見ましょう。"
        }
        if sales == 0 {
            if salesSummary.missedBuyers > 0 { return "成約のない週でした。見送ったお客様の希望に合う車を探してみましょう。" }
            return "静かな一週間でした。お店の品ぞろえと広告を見直してみましょう。"
        }
        if ordinaryProfit < 0, operatingProfit >= 0 { return "本業では赤字になりませんでしたが、借入の利息を引くと赤字です。" }
        if ordinaryProfit < 0 { return "車は売れましたが、赤字です。「お金の動き」で粗利と経費を比べましょう。" }
        if ordinaryProfit == 0 { return "今週は収支がとんとん。売れた車の仕入れ値を振り返ってみましょう。" }
        if averageInventoryWeeks > 12 { return "平均在庫が12週を超えました。長く残っている車から販売価格を見直しましょう。" }
        return headline
    }
}

extension MonthlyPLReport {
    var scene: String {
        if ordinaryProfit < 0 || endingCash < 0 { return "MonthReview" }
        return ordinaryProfit > 0 ? "MonthCelebrate" : "MonthSunset"
    }

    // The lesson must use the selected month, not the most recent week's figures.
    var incomeStatement: FinanceSnapshot {
        FinanceSnapshot(revenue: revenue, costOfSales: costOfSales, personnel: personnel, commission: commission,
                        rent: rent, advertising: advertising, depreciation: depreciation,
                        fixedCosts: fixedCosts, interest: interest, customerClaims: customerClaims,
                        operatingProfit: operatingProfit, extraordinaryProfit: extraordinaryProfit)
    }

    fileprivate var advice: [String] {
        var tips: [String] = []
        if endingCash < 0 { tips.append("月末の現金がマイナスです。次の仕入れの前に、支払いに回せる資金を確保しましょう。") }
        if extraordinaryProfit != 0 {
            tips.append("土地や店の売却、縮小、移転、解雇手当など、毎月は起きない\(extraordinaryProfit > 0 ? "利益" : "損失")が\(abs(extraordinaryProfit).currency)ありました。経常利益と分けて見ましょう。")
        }
        if sales == 0 {
            tips.append("今月は販売がありませんでした。週ごとに商談の数と見送りの理由を振り返りましょう。")
        } else if ordinaryProfit < 0, operatingProfit >= 0 {
            tips.append("本業では赤字になりませんでしたが、借入の利息を引くと赤字です。")
        } else if ordinaryProfit < 0 {
            tips.append("今月は赤字です。週ごとの結果を開いて、どのお店で利益が落ちたか見てみましょう。")
        } else if ordinaryProfit == 0 {
            tips.append("今月の収支はとんとんです。仕入れと整備にかかった費用を確認しましょう。")
        } else if operatingMargin < 0.08 {
            tips.append("黒字ですが、営業利益率は8%未満です。値引きの幅を小さくできる車はありますか？")
        }
        if revenue > 0 && grossMargin < 0.18 {
            tips.append("粗利率が18%を下回りました。仕入れ値と整備費を合わせて、販売価格を決めましょう。")
        }
        if averageInventoryWeeks > 12 { tips.append("平均在庫が12週を超えています。他店への移動やオークション出品も検討しましょう。") }
        if cashChange < 0 { tips.append("手元の現金が減りました。仕入れや設備投資でいくら使ったか、振り返ってみましょう。") }
        if tips.isEmpty { tips.append("今月はしっかり利益が残りましたね。来月に向けて、売れ筋の車を補充しましょう！") }
        return tips
    }
}

private struct ResultCover: View {
    let scene: String
    let period: String
    let profit: Int
    let sales: Int
    let message: String
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 0))
        VStack(spacing: 0) {
            IllustratedBanner(asset: scene)
                .overlay(alignment: .bottomLeading) {
                    Text(period).font(.caption.weight(.heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(GameTheme.hudEdge.opacity(0.88), in: Capsule()).padding(9)
                }
            layout {
                number("営業利益", symbol: "yensign.circle.fill", value: reportChange(profit),
                       color: profit < 0 ? Color(red: 1, green: 0.62, blue: 0.46) : GameTheme.gold)
                if !type.isAccessibilitySize { Capsule().fill(.white.opacity(0.25)).frame(width: 1, height: 45) }
                number("販売台数", symbol: "car.fill", value: "\(sales)台", color: .white)
            }
            .padding(.vertical, 11).background(GameTheme.hudBottom)
            HStack(spacing: 10) {
                GuideAvatarView(expression: scene == "MonthReview" || scene == "WeekService" ? .alert : profit > 0 ? .smile : .think, size: 47)
                Text(message).font(.subheadline.weight(.semibold)).lineSpacing(3)
                    .frame(maxWidth: .infinity,alignment: .leading).fixedSize(horizontal: false,vertical: true)
            }
            .padding(12).background(GameTheme.panel)
        }
        .clipShape(RoundedRectangle(cornerRadius: 19))
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(GameTheme.ink,lineWidth: 1.6))
        .background(RoundedRectangle(cornerRadius: 19).fill(GameTheme.panelLip).offset(y: 3))
        .padding(.bottom, 3)
    }

    private func number(_ label: String, symbol: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Label(label,systemImage: symbol).font(.caption.bold()).foregroundStyle(.white)
            Text(value).font(.system(.title,design:.rounded,weight:.black))
                .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.56)
        }
        .padding(.horizontal, 6).frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private enum ResultPage: String, Identifiable {
    case sales = "車の売買"
    case shops = "店舗別成績"
    case money = "お金の動き"
    case diary = "できごと"
    case statement = "損益計算書"
    case assets = "会社の資産"

    var id: Self { self }
    var image: String {
        switch self {
        case .sales: "ResultKeys"
        case .shops: "ResultShop"
        case .money: "ResultWallet"
        case .diary: "ResultDiary"
        case .statement: "ResultRegister"
        case .assets: "ResultSafe"
        }
    }
}

private struct ResultMenu: View {
    let entries: [ResultPage]
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(),spacing: 10),count: type.isAccessibilitySize ? 1 : 2),spacing: 11) {
            ForEach(entries) { entry in
                NavigationLink(value: entry) {
                    HStack(spacing: 4) {
                        Image(decorative: entry.image).resizable().scaledToFit().frame(width: 67)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .blendMode(.multiply)
                        Text(entry.rawValue).font(.subheadline.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(GameTheme.panelEdge)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 45).padding(.leading, 5).padding(.trailing, 8).padding(.vertical, 6)
                    .background(GamePanelBackground(cornerRadius: 14,lipHeight: 3)).padding(.bottom, 3)
                }.buttonStyle(.gamePress)
            }
        }
    }
}

struct ReportPaper<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 15) { content() }
                .frame(maxWidth: 575).padding(15).frame(maxWidth: .infinity)
        }
        .foregroundStyle(GameTheme.ink).background(GameTheme.cream)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(GameTheme.hudBottom,for: .navigationBar)
        .toolbarBackground(.visible,for: .navigationBar)
        .toolbarColorScheme(.dark,for: .navigationBar)
    }
}

struct LedgerLine: View {
    let title: String
    let amount: String
    var color: Color = GameTheme.ink
    var total = false

    init(_ title: String,_ amount: String, color: Color = GameTheme.ink, total: Bool = false) {
        self.title = title
        self.amount = amount
        self.color = color
        self.total = total
    }

    var body: some View {
        HStack(alignment:.firstTextBaseline) {
            Text(title)
            Spacer(minLength: 6)
            Text(amount).fontWeight(.bold).foregroundStyle(color).monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .font(total ? .headline : .subheadline)
        .accessibilityElement(children: .combine)
    }
}

private struct ReportBlock<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading,spacing: 10) {
            Text(title).font(.headline.weight(.heavy)).foregroundStyle(GameTheme.navy)
            content()
        }
        .frame(maxWidth: .infinity,alignment: .leading).gameCard(padding: 14)
    }
}

// MARK: - Weekly results

/// 過去の週の成績を、新聞とは別に1週ずつ読み返す画面。
struct MonthlyReportView: View {
    @Environment(\.dismiss) private var dismiss
    let report: MonthlyReport

    var body: some View {
        NavigationStack {
            WeekSummary(report: report)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() }.foregroundStyle(.white) }
                }
        }
    }
}

private extension VehicleTransactionRecord {
    var sale: Sale? {
        if case .sale(_,_,_,_,_,_,_,_,_,let value) = self { return value }
        return nil
    }

    var category: VehicleCategory {
        switch self {
        case .sale(_,_,_,_,_,let category,_,_,_,_), .acquisition(_,_,_,_,_,let category,_,_,_): category
        }
    }

    var finish: VehicleFinish {
        var result = VehicleFinish()
        if case .sale(_,_,_,_,_,_,_,let state,_,_) = self { result.state = state }
        return result
    }
}

private struct WeekSummary: View {
    let report: MonthlyReport

    // Compare the per-unit margin, even when a transaction contains several cars.
    private var featured: VehicleTransactionRecord? {
        report.vehicleTransactions.filter { $0.sale != nil }.max {
            ($0.sale?.grossProfit ?? 0) < ($1.sale?.grossProfit ?? 0)
        } ?? report.vehicleTransactions.first
    }

    var body: some View {
        ReportPaper {
            ResultCover(scene: report.scene, period: "\(String(report.year))年\(report.month)月 第\(report.week)週",
                        profit: report.operatingProfit, sales: report.sales, message: report.message)
            if let car = featured {
                NavigationLink(value: ResultPage.sales) {
                    HStack(spacing: 12) {
                        LotScene(modelID: car.modelID, category: car.category,finish: car.finish)
                            .frame(width: 130, height: 92).clipShape(RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 5) {
                            Label(car.sale == nil ? "今週の仕入れ" : "今週の一台",systemImage: "star.fill")
                                .font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
                            Text(car.vehicleName).font(.headline.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.8)
                            if let sale = car.sale {
                                Text("1台の粗利 \(reportChange(sale.grossProfit))").font(.caption.bold())
                                    .foregroundStyle(sale.grossProfit < 0 ? GameTheme.danger : profitInk)
                            } else {
                                Text(car.storeName).font(.caption.bold()).foregroundStyle(GameTheme.navy)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
                    }
                    .multilineTextAlignment(.leading).padding(.trailing,4).gameCard(padding: 8)
                }.buttonStyle(.gamePress)
            } else if !report.headline.hasPrefix("開店まで") {
                NavigationLink(value: ResultPage.sales) {
                    HStack(spacing: 12) {
                        Image(decorative: "ActionSales").resizable().scaledToFill()
                            .frame(width: 96, height: 68,alignment: .trailing).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading,spacing: 5) {
                            Text("今週の商談").font(.headline.weight(.heavy))
                            SpecGrid([SpecCell("商談", "\(report.salesSummary.negotiations)件"),
                                      SpecCell("見送った客", "\(report.salesSummary.missedBuyers)人")], columns: 2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName:"chevron.right").font(.caption.bold())
                    }.gameCard(padding: 10)
                }.buttonStyle(.gamePress)
            }
            ResultMenu(entries: [.sales,.shops,.money,.diary])
            PerformanceHistoryLink(id: report.id)
        }
        .navigationTitle("週の成績")
        .weekResultPages(report)
    }
}

extension View {
    /// 週の成績から開く「車の売買」「お金の動き」など。新聞の「自社」面と、過去の週の成績で使う。
    func weekResultPages(_ report: MonthlyReport?) -> some View {
        navigationDestination(for: ResultPage.self) { page in
            if let report { WeekResultDetail(report: report, page: page) }
        }
    }
}

/// 新聞の「自社」面。その週の会社の結果を、数字、ひとこと、くわしい頁の順に置く。
struct CompanyWeekDesk: View {
    let report: MonthlyReport
    let month: MonthlyPLReport?
    @State private var showMonth = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            WeekFigures(report: report)
            Text(report.message).font(.subheadline).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            GuideInlineCard(showing: [.weeklyReport])
            if let month {
                Button { showMonth = true } label: {
                    HStack {
                        Label("\(month.month)月の損益が出ました", systemImage: "yensign.circle.fill").font(.subheadline.bold())
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .foregroundStyle(.white).padding(13).background(PressStyle.ink)
                }
                .buttonStyle(.plain)
            }
            ResultMenu(entries: [.sales, .shops, .money, .diary])
        }
        .sheet(isPresented: $showMonth) {
            if let month { MonthlyPLDashboardView(report: month) }
        }
    }
}

/// 週の結果の数字。新聞の一面、「自社」面、届いた時の画面で同じ枠を使う。
struct WeekFigures: View {
    let report: MonthlyReport

    var body: some View {
        SpecGrid([
            SpecCell("販売", "\(report.sales)台"),
            SpecCell("営業利益", reportChange(report.operatingProfit), tint: report.operatingProfit < 0 ? GameTheme.danger : GameTheme.ink),
            SpecCell("現金の増減", reportChange(report.cashChange), tint: report.cashChange < 0 ? GameTheme.danger : GameTheme.ink)
        ])
    }
}

private struct WeekResultDetail: View {
    @EnvironmentObject private var game: GameEngine
    let report: MonthlyReport
    let page: ResultPage

    var body: some View {
        ReportPaper {
            switch page {
            case .sales: deals
            case .shops: StoreResultsBoard(stores: report.storeResults)
            case .money: cash
            case .diary: events
            default: EmptyView()
            }
        }.navigationTitle(page.rawValue)
    }

    @ViewBuilder private var deals: some View {
        let summary = report.salesSummary
        DetailCover(art: "DetailTalk", caption: detailDate) {
            DetailScore("商談", "\(summary.negotiations)件")
            DetailScore("成約", "\(summary.sales)台", highlight: true)
            DetailScore("見送り", "\(summary.missedBuyers)人")
        }
        let consignments = report.vehicleTransactions.compactMap(\.sale).filter { $0.channel == "AA出品" }
        if !consignments.isEmpty {
            ReportBlock("AA出品の結果") {
                LedgerLine("成約", "\(consignments.count)台")
                LedgerLine("手数料を引いた売上", consignments.reduce(0) { $0 + $1.cashImpact }.currency)
                LedgerLine("売却損益", reportChange(consignments.reduce(0) { $0 + $1.grossProfit }))
                Text("出品分は商談成約と分けて表示しています。店舗の売上と原価に計上済みです。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        DisclosureGroup {
            VStack(spacing: 8) {
                LedgerLine("下取り", "\(summary.tradeIns)台")
                LedgerLine("クレーム", "\(summary.claimCount)件")
                LedgerLine("補償費", summary.claimCost.currency)
            }.padding(.top, 8)
        } label: {
            HStack {
                Image(decorative: "ResultKeys").resizable().scaledToFit().frame(width: 60).blendMode(.multiply)
                Text("下取り・販売後の対応").font(.subheadline.bold())
                if summary.claimCount > 0 {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(GameTheme.danger)
                }
            }
        }.gameCard(padding: 9)
        ForEach([true,false],id: \.self) { sold in
            let cars = report.vehicleTransactions.filter { ($0.sale != nil) == sold }
            if !cars.isEmpty {
                Text(sold ? "販売した車" : "仕入れた車").font(.headline.weight(.heavy))
                LazyVStack(spacing: 15) {
                    ForEach(cars) { car in
                        TradeSlip(car: car)
                    }
                }
            }
        }
        if !report.procurement.isEmpty {
            ReportBlock("仕入れ指示の結果") {
                ForEach(report.procurement) { line in
                    DisclosureGroup("\(line.instructionName)・\(line.source?.name ?? "全経路")") {
                        VStack(alignment: .leading, spacing: 8) {
                            LedgerLine("取得", "\(line.acquiredCount)台")
                            LedgerLine("支出", line.spent.currency)
                            LedgerLine("入札額", line.reserved.currency)
                            Text(line.result).font(.subheadline)
                        }.padding(.top, 8)
                    }.font(.subheadline.bold())
                }
            }
        }
    }

    @ViewBuilder private var cash: some View {
        let movement = report.vehicleCashSummary
        DetailCover(art: "DetailCash", caption: detailDate) {
            DetailScore("現金増減", reportChange(report.cashChange), highlight: true, loss: report.cashChange < 0)
            DetailScore("営業利益", reportChange(report.operatingProfit), loss: report.operatingProfit < 0)
        }
        ReportBlock("車の売買と現金") {
            AmountComparison(first: "実入金", incoming: movement.salesCashReceived,
                             second: "仕入支払", outgoing: movement.acquisitionCashPaid)
            Divider()
            LedgerLine("車両の純入金", reportChange(movement.netVehicleCash),
                       color: movement.netVehicleCash < 0 ? GameTheme.danger : profitInk, total: true)
            DisclosureGroup("下取りと売買の総額") {
                VStack(spacing: 8) {
                    LedgerLine("販売総額", movement.salesRevenue.currency)
                    LedgerLine("下取り充当", movement.tradeInAllowance.currency)
                    LedgerLine("仕入価額", movement.acquisitionValue.currency)
                }.padding(.top, 8)
            }.font(.subheadline.bold())
        }
        ReportBlock("今週の稼ぎと経費") {
            AmountComparison(first: "売上総利益", incoming: report.grossProfit,
                             second: "経費合計", outgoing: report.grossProfit - report.operatingProfit)
            Divider()
            HStack {
                Image(decorative: "ResultShop").resizable().scaledToFit()
                    .frame(width: 93).blendMode(.multiply)
                VStack(spacing: 6) {
                    LedgerLine("売上高", report.revenue.currency)
                    if report.serviceGrossProfit != 0 {
                        LedgerLine("粗利のうち車検など", report.serviceGrossProfit.currency)
                    }
                    LedgerLine("支払利息", report.interest.currency)
                    LedgerLine("経常利益", reportChange(report.ordinaryProfit),
                               color: report.ordinaryProfit < 0 ? GameTheme.danger : profitInk)
                    if report.extraordinaryProfit != 0 {
                        LedgerLine("特別損益", reportChange(report.extraordinaryProfit),
                                   color: report.extraordinaryProfit < 0 ? GameTheme.danger : profitInk)
                    }
                    LedgerLine("平均在庫", String(format: "%.1f週", report.averageInventoryWeeks))
                }
            }
            Text("現金増減は、前の週の締めからの残高の差です。仕入れ、投資、借入も入るので、利益とは一致しません。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if let delta = game.weeklyComparison(for: report) {
            DisclosureGroup("前週との差") {
                VStack(spacing: 9) {
                    LedgerLine("販売台数", String(format: "%+d台", delta.sales))
                    LedgerLine("売上高", reportChange(delta.revenue))
                    LedgerLine("売上総利益", reportChange(delta.grossProfit))
                    LedgerLine("営業利益", reportChange(delta.operatingProfit))
                    LedgerLine("現金増減", reportChange(delta.cashChange))
                    LedgerLine("平均在庫", String(format: "%+.1f週", delta.averageInventoryWeeks))
                }.padding(.top, 9)
            }.font(.headline.bold()).gameCard(padding: 14)
        }
    }

    private var detailDate: String {
        "\(String(report.year))年\(report.month)月 第\(report.week)週"
    }

    @ViewBuilder private var events: some View {
        DetailCover(art: "DetailJournal", caption: detailDate) {
            Text(report.headline).font(.subheadline.bold()).lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(WeeklyReportCategory.allCases) { category in
            let notes = report.notes(in: category)
            if !notes.isEmpty {
                IllustratedNote(art: category.illustration, title: category.title, notes: notes)
            }
        }
    }
}

private struct TradeSlip: View {
    let car: VehicleTransactionRecord

    var body: some View {
        VStack(alignment: .leading,spacing: 10) {
            HStack(spacing: 11) {
                LotScene(modelID: car.modelID,category: car.category,finish: car.finish)
                    .frame(width: 107,height: 72).clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading,spacing: 3) {
                    Text(car.vehicleName).font(.headline)
                    Text(car.storeName).font(.caption).foregroundStyle(GameTheme.panelEdge)
                }.font(.caption.bold())
            }
            switch car {
            case .sale(_,_,_,_,_,_,let power,let state,let count,let sale):
                SpecGrid([SpecCell("動力", power.name), SpecCell("仕様", state.name),
                          SpecCell("販売先", "\(sale.channel)"), SpecCell("台数", "\(count)台")], columns: 2)
                SpecGrid([
                    SpecCell("販売単価", sale.salePrice.currency),
                    SpecCell("原価", sale.bookCost.currency),
                    SpecCell("粗利", sale.grossProfit.currency, tint: sale.grossProfit < 0 ? GameTheme.danger : profitInk)
                ])
            case .acquisition(_,_,_,_,_,_,let power,let count,let purchase):
                SpecGrid([SpecCell("動力", power.name), SpecCell("仕入れ先", purchase.source.name),
                          SpecCell("用途", purchase.dispositionPlan.name), SpecCell("台数", "\(count)台")], columns: 2)
                SpecGrid([
                    SpecCell("仕入単価", purchase.paidAmount.currency),
                    SpecCell("想定売価", purchase.expectedSalePrice.currency),
                    SpecCell("想定粗利", purchase.expectedGrossProfit.currency, tint: purchase.expectedGrossProfit < 0 ? GameTheme.danger : profitInk)
                ])
                if purchase.expectedCustomizationCost > 0 {
                    Text("想定粗利は、修理や改造の見込み \(purchase.expectedCustomizationCost.currency)を引いた額です。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let arrival = purchase.arrivalTurn {
                    Label("第\(arrival)週の終わりに届く予定",systemImage: "truck.box.fill").font(.caption.bold())
                }
            }
        }.gameCard(padding: 12)
    }
}

// MARK: - Month end

struct MonthlyPLDashboardView: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let report: MonthlyPLReport
    @State private var showGuideLesson = false
    @State private var selectedWeek: MonthlyReport?

    private var previous: MonthlyPLReport? {
        guard let index = game.monthlyReports.firstIndex(where: { $0.id == report.id }),
              game.monthlyReports.indices.contains(index+1) else { return nil }
        return game.monthlyReports[index+1]
    }

    var body: some View {
        NavigationStack {
            ReportPaper {
                ResultCover(scene: report.scene,period: "\(String(report.year))年\(report.month)月",
                            profit: report.operatingProfit,sales: report.sales,message: report.advice[0])
                if !report.weeklyReports.isEmpty {
                    WeekTimeline(weeks: report.weeklyReports,selected: $selectedWeek)
                }
                ResultMenu(entries:[.statement,.assets])
                PerformanceHistoryLink(id: report.id, monthly: true)
                lesson
            }
            .navigationTitle("月次決算")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() }.foregroundStyle(.white) }
            }
            .navigationDestination(for: ResultPage.self) { page in
                ReportPaper {
                    if page == .statement { statement } else { assets }
                }.navigationTitle(page.rawValue)
            }
            .sheet(item: $selectedWeek) { week in MonthlyReportView(report:week) }
            .sheet(isPresented:$showGuideLesson) { GuideProfitLossLessonView(month: report) }
        }
    }

    private var lesson: some View {
        Button { showGuideLesson = true } label: {
            HStack(spacing: 10) {
                GuideAvatarView(expression: .point,size: 40)
                Text("ナオに決算の読み方を教わる").font(.subheadline.bold())
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold())
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(GameTheme.panel.opacity(0.8),in:RoundedRectangle(cornerRadius:15))
        }.buttonStyle(.gamePress)
    }

    private var detailDate: String { "\(String(report.year))年\(report.month)月" }

    @ViewBuilder private var statement: some View {
        DetailCover(art: "DetailLedger", caption: detailDate) {
            DetailScore("営業利益", reportChange(report.operatingProfit),
                        highlight: true, loss: report.operatingProfit < 0)
            DetailScore("営業利益率", report.revenue > 0 ? rate(report.operatingMargin) : "—")
        }
        ReportBlock("売上から利益が残るまで") {
            HStack {
                MetricView(title: "売上高", value: report.revenue.currency)
                MetricView(title: "売上原価", value: report.costOfSales.currency)
                MetricView(title: "粗利率", value: report.revenue > 0 ? rate(report.grossMargin) : "—")
            }
            Divider()
            AmountComparison(first: "売上総利益", incoming: report.grossProfit,
                             second: "経費合計", outgoing: report.grossProfit - report.operatingProfit)
            if report.serviceGrossProfit != 0 {
                LedgerLine("粗利のうち車検など", report.serviceGrossProfit.currency)
            }
            Divider()
            LedgerLine("営業利益", reportChange(report.operatingProfit),
                       color: report.operatingProfit < 0 ? GameTheme.danger : profitInk)
            LedgerLine("支払利息", (-report.interest).currency)
            LedgerLine("経常利益", reportChange(report.ordinaryProfit),
                       color: report.ordinaryProfit < 0 ? GameTheme.danger : profitInk, total: true)
            if report.extraordinaryProfit != 0 {
                LedgerLine("特別損益", reportChange(report.extraordinaryProfit))
                LedgerLine("最後に残った利益", reportChange(report.netProfit),
                           color: report.netProfit < 0 ? GameTheme.danger : profitInk, total: true)
            }
        }
        ExpenseWheel(report: report)
        if let previous {
            ReportBlock("前月との差") {
                LedgerLine("売上高", reportChange(report.revenue - previous.revenue))
                LedgerLine("営業利益", reportChange(report.operatingProfit - previous.operatingProfit))
                LedgerLine("経常利益", reportChange(report.ordinaryProfit - previous.ordinaryProfit))
            }
        }
        lesson
    }

    @ViewBuilder private var assets: some View {
        DetailCover(art: "DetailEstate", caption: detailDate) {
            DetailScore("企業価値", report.companyValue.currency, highlight: true, loss: report.companyValue < 0)
            DetailScore("月末現金", report.endingCash.currency, loss: report.endingCash < 0)
        }
        ReportBlock("手元の現金の増減") {
            if !report.weeklyReports.isEmpty { CashHistory(weeks: report.weeklyReports) }
            LedgerLine("今月の合計", reportChange(report.cashChange),
                       color: report.cashChange < 0 ? GameTheme.danger : profitInk, total: true)
        }
        HStack(spacing: 12) {
            Image(decorative: "ResultSafe").resizable().scaledToFit().frame(width: 94).blendMode(.multiply)
            VStack(spacing: 7) {
                LedgerLine("借入金", report.debt.currency)
                LedgerLine("在庫資産", report.inventoryAssets.currency)
                LedgerLine("平均在庫", String(format: "%.1f週", report.averageInventoryWeeks))
            }
        }.gameCard(padding: 12)
        HStack(alignment: .top, spacing: 11) {
            GuideAvatarView(expression: report.operatingProfit < 0 ? .alert : .point, size: 59)
            VStack(alignment: .leading, spacing: 6) {
                Text("ナオの経営チェック").font(.subheadline.weight(.heavy)).foregroundStyle(GameTheme.hudTop)
                ForEach(report.advice, id: \.self) { line in
                    Text(line).font(.subheadline.weight(.medium)).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.gameCard(padding: 12)
    }
}

private struct WeekTimeline: View {
    let weeks: [MonthlyReport]
    @Binding var selected: MonthlyReport?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment:.leading,spacing: 10) {
            HStack {
                Text("週ごとの営業利益").font(.headline.weight(.heavy))
                Spacer()
                Label("週を選んで見る",systemImage: "hand.tap.fill").font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
            }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: type >= .xxLarge ? 2 : 4)
            let high = max(0, weeks.map(\.operatingProfit).max() ?? 0)
            let low = min(0, weeks.map(\.operatingProfit).min() ?? 0)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(weeks) { week in
                    Button { selected = week } label: {
                        VStack(spacing: 5) {
                            Color.clear.frame(height: 51)
                                .overlay { Image(decorative: week.scene).resizable().scaledToFill() }
                                .clipped()
                            Text("第\(week.week)週").font(.caption.bold())
                            WeeklyAmountBar(amount: week.operatingProfit, high: high, low: low, height: 33)
                            Text(reportChange(week.operatingProfit)).font(.subheadline.weight(.heavy))
                                .foregroundStyle(week.operatingProfit < 0 ? GameTheme.danger : profitInk)
                                .lineLimit(1).minimumScaleFactor(0.55).padding(.horizontal, 2)
                        }
                        .padding(.bottom, 8)
                        .background(GameTheme.panel).clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(GameTheme.panelLip))
                        .background(RoundedRectangle(cornerRadius: 12).fill(GameTheme.panelLip).offset(y: 2))
                    }
                    .buttonStyle(.gamePress)
                }
            }
        }
    }
}

/// Visually match archive entries to the scene on the corresponding report.
struct ResultArchiveRow: View {
    let scene: String
    let date: String
    let sales: Int
    let profit: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(decorative: scene).resizable().scaledToFill()
                .frame(width: 80,height: 51).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading,spacing: 3) {
                Text(date).font(.subheadline.bold())
                Text("販売 \(sales)台").font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
            }
            Spacer(minLength: 0)
            Text(reportChange(profit)).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.72)
                .foregroundStyle(profit < 0 ? GameTheme.danger : profitInk)
                .accessibilityLabel("営業利益 \(profit.currency)")
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
        }
        .foregroundStyle(GameTheme.ink)
        .contentShape(Rectangle())
    }
}
