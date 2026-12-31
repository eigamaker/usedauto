import SwiftUI

struct FinanceView: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    @State private var statement = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 15) {
                    HStack {
                        MetricView(title: "企業価値", value: game.companyValue.currency, detail: "10年後の評価対象", tint: GameTheme.teal)
                        MetricView(title: "現金", value: game.cash.currency)
                        MetricView(title: "借入金", value: game.debt.currency)
                    }
                    .gameCard()
                    FourWeekForecastCard()
                    if game.unlockedFeatures.contains("財務") {
                        Picker("財務諸表", selection: $statement) {
                            Text("損益").tag(0)
                            Text("資産・負債").tag(1)
                            Text("資金繰り").tag(2)
                        }
                        .pickerStyle(.segmented)
                        switch statement {
                        case 0: ProfitLossCard()
                        case 1: BalanceSheetCard()
                        default: CashFlowCard()
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 9) {
                            SectionTitle(title: "全社の状況")
                            FinanceRow(title: "直近週の売上高", value: game.finance.revenue)
                            FinanceRow(title: "直近週の営業利益", value: game.finance.operatingProfit, negative: game.finance.operatingProfit < 0)
                            FinanceRow(title: "土地・建物", value: game.finance.landAssets + game.finance.buildingAssets)
                            Label("3週目の締め後に詳しい財務諸表を確認できます。", systemImage: "lock.fill")
                                .font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                        }.gameCard()
                    }
                    FinancingCard()
                    StorePLComparison()
                }
                .padding(14)
            }
            .background(GameTheme.cream)
            .navigationTitle("財務")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct FourWeekForecastCard: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        let forecast = game.companyFourWeekForecast
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "今後4週間の見通し", subtitle: "現在の在庫・入庫予定・客足・営業枠を据え置いたレンジ予測")
            HStack {
                MetricView(title: "販売", value: "\(forecast.salesLow)〜\(forecast.salesHigh)台")
                MetricView(title: "売上総利益", value: "\(forecast.grossProfitLow.currency)〜\(forecast.grossProfitHigh.currency)")
                MetricView(title: "営業利益", value: "\(forecast.operatingProfitLow.currency)〜\(forecast.operatingProfitHigh.currency)", tint: forecast.operatingProfitHigh >= 0 ? GameTheme.teal : GameTheme.danger)
            }
            HStack {
                MetricView(title: "在庫投下資金", value: forecast.inventoryCapital.currency)
                MetricView(title: "予想販売価値", value: forecast.estimatedInventoryMarketValue.currency)
                MetricView(title: "4週後現金", value: "\(forecast.endingCashLow.currency)〜\(forecast.endingCashHigh.currency)", tint: forecast.endingCashLow >= 0 ? GameTheme.teal : GameTheme.orange)
            }
            Text("営業利益から4週間の利息 \(forecast.interest.currency)を引くと、経常利益は \(forecast.ordinaryProfitLow.currency)〜\(forecast.ordinaryProfitHigh.currency)です。")
                .font(.caption.bold()).foregroundStyle(GameTheme.navy)
            if forecast.serviceGrossProfit > 0 {
                Text("営業利益には、固定客の車検・点検・修理の粗利 約\(forecast.serviceGrossProfit.currency)を含みます。")
                    .font(.caption.bold()).foregroundStyle(GameTheme.navy)
            }
            if forecast.consignmentLoss > 0 || forecast.plannedPurchases > 0 {
                Text([
                    forecast.consignmentLoss > 0 ? "売れ残りを業者オークションへ出すときの損 約\(forecast.consignmentLoss.currency)を引いています。" : nil,
                    forecast.plannedPurchases > 0 ? "仕入れ担当が今の指示のまま仕入れる 約\(forecast.plannedPurchases)台を含みます。" : nil
                ].compactMap { $0 }.joined())
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Label(forecast.bottleneck, systemImage: "arrow.triangle.branch")
                .font(.caption.bold())
                .foregroundStyle(forecast.bottleneck.contains("均衡") || forecast.bottleneck.contains("ありません") ? GameTheme.teal : GameTheme.orange)
            Text("在庫に一律の保管費は加算していません。現金拘束、展示枠、相場と成約率の変化を経営負担として扱います。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .gameCard()
    }
}

private struct FinanceRow: View {
    let title: String
    let value: Int
    var total = false
    var negative = false
    var body: some View {
        HStack {
            Text(title).font(total ? .headline : .subheadline)
            Spacer()
            Text(value.currency).font((total ? Font.headline : Font.subheadline).monospacedDigit()).foregroundStyle(negative ? GameTheme.danger : GameTheme.ink)
        }
        .padding(.vertical, total ? 8 : 3)
        .overlay(alignment: .top) { if total { Divider() } }
    }
}

private struct ProfitLossCard: View {
    @EnvironmentObject private var game: GameEngine
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "損益計算書（直近週）", subtitle: "月末には4週間を合算した月次PLを表示")
            FinanceRow(title: "売上高", value: game.finance.revenue)
            FinanceRow(title: "売上原価", value: -game.finance.costOfSales, negative: true)
            FinanceRow(title: "売上総利益", value: game.finance.revenue - game.finance.costOfSales, total: true)
            FinanceRow(title: "人件費", value: -game.finance.personnel, negative: true)
            Text("店員の固定給を週ごとに按分し、社員が自動販売で得た成約粗利歩合も人件費へ計上しています。")
                .font(.caption2).foregroundStyle(.secondary)
            FinanceRow(title: "賃料・固定資産税", value: -game.finance.rent, negative: true)
            FinanceRow(title: "広告費", value: -game.finance.advertising, negative: true)
            FinanceRow(title: "店舗・設備固定費", value: -game.finance.fixedCosts, negative: true)
            FinanceRow(title: "減価償却", value: -game.finance.depreciation, negative: true)
            if game.finance.customerClaims > 0 {
                FinanceRow(title: "販売後補償・クレーム", value: -game.finance.customerClaims, negative: true)
            }
            FinanceRow(title: "営業利益", value: game.finance.operatingProfit, total: true, negative: game.finance.operatingProfit < 0)
            FinanceRow(title: "支払利息", value: -game.finance.interest, negative: true)
            FinanceRow(title: "経常利益", value: game.finance.ordinaryProfit, total: true, negative: game.finance.ordinaryProfit < 0)
            if game.finance.extraordinaryProfit != 0 {
                FinanceRow(title: "特別損益", value: game.finance.extraordinaryProfit, negative: game.finance.extraordinaryProfit < 0)
                FinanceRow(title: "最後に残った利益", value: game.finance.netProfit, total: true, negative: game.finance.netProfit < 0)
            }
        }
        .gameCard()
    }
}

private struct BalanceSheetCard: View {
    @EnvironmentObject private var game: GameEngine
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "貸借対照表", subtitle: "会社が持つ資産と調達した資金")
            FinanceRow(title: "現金", value: game.cash)
            FinanceRow(title: "車両在庫", value: game.finance.inventoryAssets)
            FinanceRow(title: "土地", value: game.finance.landAssets)
            FinanceRow(title: "建物・設備", value: game.finance.buildingAssets)
            FinanceRow(title: "資産合計", value: game.cash + game.finance.inventoryAssets + game.finance.landAssets + game.finance.buildingAssets, total: true)
            FinanceRow(title: "借入金", value: game.debt)
            FinanceRow(title: "純資産（概算）", value: game.cash + game.finance.inventoryAssets + game.finance.landAssets + game.finance.buildingAssets - game.debt, total: true)
        }
        .gameCard()
    }
}

/// The reserved amounts are ceilings including fees. No cash leaves the
/// account when displaying this scenario.
struct BidExposure: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        let venue = game.bidReservations.reduce(0) { $0 + $1.committedCost }
        let online = game.networkAuctionBidReservations.reduce(0) { $0 + $1.committedCost }
        let reserved = venue + online
        let free = game.cash - reserved
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "入札と手元資金", subtitle: "予約中の車をすべて上限額で落札した場合")
            HStack {
                MetricView(title: "現在の現金", value: game.cash.currency)
                MetricView(title: "入札上限合計", value: reserved.currency)
                MetricView(title: "支払後の現金", value: free.currency, tint: free < 0 ? GameTheme.danger : profitInk)
            }
            if reserved > 0 {
                ProgressView(value: Double(reserved), total: Double(max(game.cash, reserved)))
                    .tint(free < 0 ? GameTheme.danger : GameTheme.orange)
                    .accessibilityLabel("手元資金に対する入札額")
                if online > 0 {
                    Text("会場 \(venue.currency) ・ ネット \(online.currency)")
                        .font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                }
            }
            if free < 0 {
                Label("現金が\(abs(free).currency)不足します。入札上限と融資余力を確認しましょう。", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.bold()).foregroundStyle(GameTheme.danger)
            }
            Text("手数料・輸送費を含む入札予約だけを差し引いた目安です。販売入金と他の支出は含みません。")
                .font(.caption).foregroundStyle(.secondary)
        }.gameCard(padding: 14)
    }
}

private struct CashFlowCard: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        if let last = game.monthlyReports.first {
            let delta = game.cash - last.endingCash
            let borrowing = game.debt - last.debt
            VStack(alignment: .leading, spacing: 9) {
                SectionTitle(title: "前月末からの現金の動き", subtitle: "\(String(last.year))年\(last.month)月の決算後から現在まで")
                FinanceRow(title: "前月末の現金", value: last.endingCash)
                FinanceRow(title: "借入残高の増減", value: borrowing, negative: borrowing < 0)
                FinanceRow(title: "その他の入出金", value: delta - borrowing, negative: delta < borrowing)
                FinanceRow(title: "現金の増減", value: delta, total: true, negative: delta < 0)
                FinanceRow(title: "現在の現金", value: game.cash, total: true, negative: game.cash < 0)
                Text("その他の入出金は、現金の増減から借入残高の増減を差し引いた額です。")
                    .font(.caption).foregroundStyle(.secondary)
            }.gameCard()
        }
        let weeks = game.reports.prefix(4)
        if !weeks.isEmpty {
            let receipts = weeks.reduce(0) { $0 + $1.vehicleCashSummary.salesCashReceived }
            let payments = weeks.reduce(0) { $0 + $1.vehicleCashSummary.acquisitionCashPaid }
            let peak = max(abs(receipts), abs(payments), 1)
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "車両取引の収支", subtitle: "確定した直近\(weeks.count)週 ・ 店舗の車両明細から集計")
                FinanceRow(title: "販売の受取額", value: receipts, negative: receipts < 0)
                SignedBar(value: receipts, limit: peak)
                FinanceRow(title: "仕入れの支払額", value: -payments, negative: payments > 0)
                SignedBar(value: -payments, limit: peak)
                FinanceRow(title: "車両収支", value: receipts - payments, total: true, negative: receipts < payments)
                Text("下取りは差額決済を反映。人件費や賃料など、車両取引以外の入出金は含みません。")
                    .font(.caption).foregroundStyle(.secondary)
            }.gameCard()
        }
        BidExposure()
    }
}

private struct FinancingCard: View {
    @EnvironmentObject private var game: GameEngine
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "銀行取引", subtitle: "土地担保で基礎枠が増え、赤字や資金危機で信用枠が縮小")
            HStack { MetricView(title: "借入残高", value: game.debt.currency); MetricView(title: "融資上限", value: game.borrowingLimit.currency) }
            HStack {
                MetricView(title: "実効年利", value: String(format: "%.1f%%", game.effectiveAnnualBorrowingRatePercent))
                MetricView(title: "信用市場", value: game.creditMarketConditionLabel)
            }
            ProgressView(value: Double(game.debt), total: Double(max(1, game.borrowingLimit))).tint(GameTheme.orange)
            HStack {
                Text("信用評価 \(game.creditRating)").font(.caption.bold())
                Spacer()
                Text("追加融資余力 \(max(0, game.borrowingLimit - game.debt).currency)").font(.caption).foregroundStyle(.secondary)
            }
            if let warning = game.financialDistressMessage {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.bold()).foregroundStyle(GameTheme.danger)
            }
            HStack {
                Button("1,000万円借入") { game.borrow(1_000) }.buttonStyle(.gamePrimary).tint(GameTheme.teal).disabled(game.debt + 1_000 > game.borrowingLimit)
                Button("1,000万円返済") { game.repay(1_000) }.buttonStyle(.gameSecondary).tint(GameTheme.navy).disabled(game.debt == 0 || game.cash < 1_000)
            }
        }
        .gameCard()
    }
}

private struct StorePLComparison: View {
    @EnvironmentObject private var game: GameEngine
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "店舗別PL", subtitle: "継続・改装・撤退の判断材料")
            ForEach(game.stores) { store in
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(store.name).font(.subheadline.bold()); Text("売上 \(store.lastRevenue.currency) / \(store.lastSales)台").font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Text(store.lastProfit.currency).font(.subheadline.bold().monospacedDigit()).foregroundStyle(store.lastProfit >= 0 ? GameTheme.teal : GameTheme.danger)
                }
                .padding(.vertical, 4)
            }
        }
        .gameCard()
    }
}
