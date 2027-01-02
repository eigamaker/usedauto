import Charts
import SwiftUI

/// 社員からの提案。本人の見込みと、これまでの当たり外れを並べる。どれを選ぶとよいかは書かない。
struct ProposalsPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        let open = game.openProposals
        let running = game.runningProposals
        let finished = game.finishedProposals.sorted { ($0.decidedTurn ?? 0) > ($1.decidedTurn ?? 0) }
        ReportPaper {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(title: "社員からの提案", subtitle: "月の初めに、社員が思いついたことを持ってきます")
                Text("採用しても、数を直しても、放っておいてもかまいません。見込みは本人の読みです。能力の高い人ほど、よく調べ、読みも確かになります。")
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading).gameCard(padding: 14)
            if open.isEmpty {
                IllustratedNote(art: "WeekQuiet", title: "届いている提案はありません", notes: [
                    game.stores.contains { $0.staff > 0 } ? "次の月の初めに、また届くことがあります。" : "社員を雇うと、担当の仕事に合わせて提案が届きます。"
                ])
            }
            ForEach(open) { ProposalCard(proposal: $0) }
            if !running.isEmpty {
                VStack(alignment: .leading, spacing: 11) {
                    SectionTitle(title: "結果待ち", subtitle: "採用から\(GameTuning.Proposals.observationWeeks)週で、見込みと比べます")
                    ForEach(running) { ProposalResultRow(proposal: $0) }
                }.gameCard(padding: 14)
            }
            if !game.proposalRecords.isEmpty { records }
            if !finished.isEmpty {
                VStack(alignment: .leading, spacing: 11) {
                    SectionTitle(title: "採用した提案の結果", subtitle: "店全体の数字なので、景気や在庫、同時に行ったほかの打ち手の影響も混ざります")
                    ForEach(finished.prefix(12)) { ProposalResultRow(proposal: $0) }
                }.gameCard(padding: 14)
            }
        }.navigationTitle("社員からの提案")
    }

    private var records: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "だれの見込みが当たったか", subtitle: "見込みの真ん中を100とした、実際の平均です")
            ForEach(game.proposalRecords) { record in
                HStack(spacing: 10) {
                    CharacterAvatarView(role: record.author.characterAvatarRole, seed: record.author.characterAvatarSeed, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(record.author.name)（\(record.author.assignment.name)）").font(.subheadline.bold())
                        Text("\(record.judged)件のうち\(record.hits)件が、見込みの幅に入りました").font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Text("\(record.averagePercent)").font(.title3.weight(.heavy).monospacedDigit()).foregroundStyle(GameTheme.navy)
                        .accessibilityLabel("実際は見込みの\(record.averagePercent)パーセント")
                }
            }
        }.gameCard(padding: 14)
    }
}

private struct ProposalCard: View {
    @EnvironmentObject private var game: GameEngine
    let proposal: StaffProposal
    @State private var plan: ProposalPlan
    @State private var asking = false
    @State private var failed = false

    init(proposal: StaffProposal) {
        self.proposal = proposal
        _plan = State(initialValue: proposal.plan)
    }

    var body: some View {
        let estimate = game.proposalEstimate(for: plan, at: proposal.storeID, by: proposal.author)
        let obstacle = game.proposalObstacle(proposal, plan: plan)
        let weeksLeft = max(1, GameTuning.Proposals.openWeeks - (game.turn - proposal.createdTurn))
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                CharacterAvatarView(role: proposal.author.characterAvatarRole, seed: proposal.author.characterAvatarSeed, size: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text(proposal.author.name).font(.headline.weight(.heavy))
                    Text(history).font(.caption).foregroundStyle(.secondary)
                }
            }
            SpecGrid([
                SpecCell("店", proposal.storeName),
                SpecCell("担当", proposal.author.assignment.name),
                SpecCell("能力", "\(proposal.author.assignedSkill)")
            ])
            Text(plan.title).font(.headline.weight(.heavy)).fixedSize(horizontal: false, vertical: true)
            Text(proposal.reason).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            ProposalGrounds(grounds: game.proposalGrounds(for: plan, at: proposal.storeID, by: proposal.author))
            if let estimate { ProposalNumbers(estimate: estimate) }
            VStack(alignment: .leading, spacing: 2) {
                Text("うまくいかない場合").font(.caption.bold()).foregroundStyle(.secondary)
                Text(proposal.risk).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            NavigationLink { ProposalCheckPage(proposal: proposal, plan: plan) } label: {
                DeskLink(art: "DetailJournal", title: "自分で確かめる", subtitle: "店の実績、景気、競合、採算の計算")
            }.buttonStyle(.gamePress)
            if case .advertising(let amount, _) = plan, game.weeklyPresentationStage == nil {
                Button {
                    game.advertisingMapRequest = AdvertisingPreview(storeID: proposal.storeID, amount: amount, fromProposal: true)
                } label: {
                    DeskLink(art: "DetailJournal", title: "地図で範囲を見る", subtitle: "この金額で、どこまで届き、来店がどれだけ増えるか")
                }.buttonStyle(.gamePress)
            }
            if let amount = plan.amount {
                Stepper(value: Binding(get: { amount }, set: { plan = plan.adjusted(to: $0) }),
                        in: plan.amountRange, step: plan.amountStep) {
                    SpecCell("数を直す", amountText(amount))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("採用すると").font(.caption.bold()).foregroundStyle(.secondary)
                Text(action).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            if let obstacle {
                Label(obstacle, systemImage: "exclamationmark.circle.fill").font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
            }
            HStack(spacing: 10) {
                Button { game.dismissProposal(proposal.id) } label: {
                    Text("見送る").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                }.buttonStyle(.gameSecondary).tint(GameTheme.navy)
                Button { asking = true } label: {
                    Text("採用する").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                }.buttonStyle(.gamePrimary).tint(GameTheme.navy).disabled(obstacle != nil)
            }
            Text("返事がなければ、あと\(weeksLeft)週で引っ込めます。").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).gameCard(padding: 14)
        .confirmationDialog("\(proposal.author.name)の提案を採用しますか？", isPresented: $asking, titleVisibility: .visible) {
            Button("採用する") { failed = !game.adoptProposal(proposal.id, plan: plan) }
            Button("やめる", role: .cancel) {}
        } message: { Text(action) }
        .alert("採用できませんでした", isPresented: $failed) { Button("OK") {} } message: { Text("店の様子が変わりました。もう一度、内容を確かめてください。") }
    }

    private var history: String {
        guard let record = game.proposalRecords.first(where: { $0.id == proposal.author.id }) else { return "結果の出た提案は、まだありません" }
        return "これまで\(record.judged)件中\(record.hits)件が見込みの幅に入り、実際は幅の真ん中の\(record.averagePercent)%"
    }

    private func amountText(_ amount: Int) -> String {
        switch plan {
        case .stock: "\(amount)台まで"
        case .advertising: "月\(amount.currency)"
        default: "相場の\(amount)%"
        }
    }

    private var action: String {
        switch plan {
        case .stock(let category, let target, _):
            "仕入れを社員に任せ、\(GameTuning.Proposals.observationWeeks)週の間、\(category.name)を\(target)台まで先にそろえます。1台の粗利は、売値の\(GameTuning.Proposals.orderMarginPercent)%まで下げて買います。出物がなければ、そろわないこともあります。"
        case .advertising(let amount, _): "広告費が、すぐに月\(amount.currency)に変わります。"
        case .price(let percent, _): "店の売値が、すぐに相場の\(percent)%に変わります。"
        case .hire: "今週の求人から1人を採用し、商談を社員に任せます。"
        case .signboard(let board): "次の週から、看板が「\(board.name)」に変わります。広告も社員の仕入れも、この看板に合わせて動きます。"
                + (game.stores.first { $0.id == proposal.storeID }.flatMap { game.staffConversionNote(for: board.customers[0], at: $0) } ?? "")
        case .clearStock: "すぐに業者へ売り、現金にします。取り消せません。"
        }
    }
}

/// 本人が調べてきたこと。事実と読みを分けて並べる。
private struct ProposalGrounds: View {
    let grounds: [ProposalGround]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("本人が調べたこと").font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(grounds) { ground in
                VStack(alignment: .leading, spacing: 2) {
                    Text(ground.topic.title).font(.subheadline.bold()).foregroundStyle(GameTheme.hudTop)
                    Text(ground.fact).font(.subheadline)
                    Text("→ \(ground.reading)").font(.subheadline.bold())
                }.fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 提案の妥当性を、社長が自分のデータで確かめる画面。答えは書かない。
struct ProposalCheckPage: View {
    @EnvironmentObject private var game: GameEngine
    let proposal: StaffProposal
    let plan: ProposalPlan
    @State private var monthlySales: Int?
    @State private var grossPerCar: Int?

    var body: some View {
        ReportPaper {
            VStack(alignment: .leading, spacing: 5) {
                SectionTitle(title: "自分で確かめる", subtitle: "\(proposal.author.name)の提案")
                Text(plan.title).font(.headline.weight(.heavy)).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading).gameCard(padding: 14)
            if let store = game.stores.first(where: { $0.id == proposal.storeID }) {
                results(store)
                if let estimate = game.proposalEstimate(for: plan, at: store.id, by: proposal.author), estimate.metric != nil {
                    calculator(store, estimate: estimate)
                }
                DemandOutlookCard(reading: game.proposalGrounds(for: plan, at: store.id, by: proposal.author).first { $0.topic == .demand }?.expected,
                                  author: proposal.author.name)
                categories(store)
            }
            StoreNewsLink()
            NavigationLink {
                ReportPaper {
                    CompetitiveBattleCard()
                    CompetitorsCard()
                }.navigationTitle("競合分析")
            } label: {
                DeskLink(art: "PressRival", title: "競合分析", subtitle: "近くの店の動きと値段")
            }.buttonStyle(.gamePress)
            NavigationLink { ReportPaper { ScenarioPlanner() }.navigationTitle("試算") } label: {
                DeskLink(art: "DetailCash", title: "もし変えたら", subtitle: "来店、広告費、借入を動かして、4週間の利益を試す")
            }.buttonStyle(.gamePress)
        }.navigationTitle("確かめる")
    }

    private func results(_ store: Store) -> some View {
        let record = game.storeSalesRecord(at: store.id, weeks: 12)
        let earlier = game.storeSalesRecord(at: store.id, weeks: 4)
        return VStack(alignment: .leading, spacing: 9) {
            SectionTitle(title: "店の実績", subtitle: record.weeks == 0 ? "まだ締めた週がありません" : "営業した直近\(record.weeks)週")
            if record.weeks > 0 {
                LedgerLine("販売、1か月あたり", String(format: "%.1f台", record.monthlySales))
                if record.weeks > 4 { LedgerLine("そのうち直近4週", "\(earlier.sales)台") }
                if let price = record.averagePrice { LedgerLine("1台の売値、平均", price.currency) }
                if let gross = record.averageGross { LedgerLine("1台の粗利、平均", gross.currency) }
            }
            LedgerLine("今週の来店", "\(store.buyerArrivalsThisWeek)組")
            LedgerLine("店の在庫", "\(store.inventoryCount)台")
            if let forecast = game.fourWeekForecast(for: store.id) { LedgerLine("固定費、月", forecast.fixedCosts.currency) }
        }.gameCard(padding: 14)
    }

    /// 社長が置いた前提で、提案の後の1か月を計算する。
    private func calculator(_ store: Store, estimate: ProposalEstimate) -> some View {
        let record = game.storeSalesRecord(at: store.id, weeks: 12)
        let usualSales = record.monthlySales
        let usualGross = record.averageGross ?? 0
        // 売値を変える提案では、1台の粗利もその分だけ変わる。
        let plannedGross: Int = if case .price(let percent, let old) = plan, old > 0 {
            usualGross + (record.averagePrice ?? 0) * (percent - old) / old
        } else { usualGross }
        let sales = monthlySales ?? Int(usualSales.rounded())
        let gross = grossPerCar ?? plannedGross
        let before = Int((usualSales * Double(usualGross)).rounded())
        let after = sales * gross
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "自分の前提で計算する", subtitle: "採用した後の1か月を、自分で置いてみます")
            Stepper(value: Binding(get: { sales }, set: { monthlySales = $0 }), in: 0...60) {
                SpecCell("月に売れる台数", "\(sales)台")
            }
            Stepper(value: Binding(get: { gross }, set: { grossPerCar = $0 }), in: -200...500, step: 5) {
                SpecCell("1台の粗利", gross.currency)
            }
            LedgerLine("変えた後の粗利、月", after.currency)
            LedgerLine("最近の粗利、月", before.currency)
            LedgerLine("固定費の増減、月", reportChange(estimate.fixedCost))
            LedgerLine("利益の増減、月", reportChange(after - before - estimate.fixedCost), total: true)
            if record.sales == 0 {
                Text("直近に売れた記録がないので、最近の粗利は0として比べています。").font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if gross > 0 {
                Text("今より利益を減らさないためには、月に\(Int((Double(before + estimate.fixedCost) / Double(gross)).rounded(.up)).formatted())台を売る必要があります。歩合や景気の変化は入れていません。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.gameCard(padding: 14)
    }

    private func categories(_ store: Store) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "この地区で探されている車", subtitle: "探す人の割合と、店の在庫")
            SpecTable(headers: ["車種", "探す人", "店の在庫"], rows: VehicleCategory.allCases.map { category in
                let share = Int((game.groundValue(.categories([category]), at: store.id) ?? 0).rounded())
                let stock = store.inventory.filter { $0.category == category }.reduce(0) { $0 + $1.count }
                return [category.name, "\(share)%", "\(stock)台"]
            })
            if let rivals = game.groundValue(.rivals, at: store.id) { LedgerLine("この地区の競合", "\(Int(rivals))店") }
        }.gameCard(padding: 14)
    }
}

/// 需要のこれまでの動きに、本人が読む8週後を重ねる。
private struct DemandOutlookCard: View {
    @EnvironmentObject private var game: GameEngine
    let reading: Double?
    let author: String

    var body: some View {
        let history = Array(game.economicHistory.suffix(24))
        let horizon = game.turn + GameTuning.Proposals.observationWeeks
        let values = history.map { $0.state.usedCarDemandIndex * 100 } + [game.marketDemandIndex * 100] + (reading.map { [$0] } ?? [])
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(title: "中古車の需要", subtitle: "平年は100%。今は\(game.marketDemandPercentage)%")
            if history.count > 1 {
                Chart {
                    ForEach(history) { week in
                        LineMark(x: .value("週", week.turn), y: .value("需要", week.state.usedCarDemandIndex * 100))
                            .foregroundStyle(GameTheme.goldDark).lineStyle(StrokeStyle(lineWidth: 2.5))
                    }
                    if let reading {
                        PointMark(x: .value("週", horizon), y: .value("本人の読み", reading))
                            .foregroundStyle(GameTheme.navy).symbolSize(70)
                            .annotation(position: .top) { Text("\(Int(reading.rounded()))%").font(.caption2.bold()) }
                    }
                }
                .chartXScale(domain: (history.first?.turn ?? 0)...(horizon + 2))
                .chartYScale(domain: ((values.min() ?? 100) - 5).rounded(.down)...((values.max() ?? 100) + 8).rounded(.up))
                .chartXAxis(.hidden).frame(height: 130)
                if reading != nil {
                    Text("点は、\(author)が読む\(GameTuning.Proposals.observationWeeks)週後です。新聞の兆しは、外れることもあります。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("週を進めると、これまでの動きが出ます。").font(.caption).foregroundStyle(.secondary)
            }
            if !game.activeEconomicEvents.isEmpty {
                Text("今起きていること：\(game.activeEconomicEvents.map(\.kind.title).joined(separator: "、"))")
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).gameCard(padding: 14)
    }
}

private struct ProposalNumbers: View {
    let estimate: ProposalEstimate

    var body: some View {
        VStack(spacing: 6) {
            if let metric = estimate.metric {
                LedgerLine("\(GameTuning.Proposals.observationWeeks)週の\(metric.name)、店全体（本人の見込み）", "\(estimate.low)〜\(estimate.high)\(metric.unit)")
                if let added = estimate.addedSales {
                    LedgerLine("売れる台数の増減、月（本人の見込み）", abs(added) < 0.05 ? "±0台" : String(format: "%+.1f台", added))
                }
                LedgerLine("粗利の増減、月（本人の見込み）", "\(reportChange(estimate.grossLow))〜\(reportChange(estimate.grossHigh))")
                LedgerLine("固定費の増減、月", reportChange(estimate.fixedCost))
            }
            if let metric = estimate.metric, let effect = estimate.effectPercent {
                Text("見込みの出し方：今のままの8週の\(metric.name) 約\(estimate.base)\(metric.unit)（本人の見立て） × 提案の効き目 約\(effect)% × 景気 \(estimate.demandPercent)%"
                     + (estimate.addedSales == nil ? "" : "\n在庫や商談の手が足りないと、来店が増えても台数は伸びません。")
                     + (estimate.recorded.map { "\n店の実績は、8週あたり\($0)\(metric.unit)です。" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if estimate.cash > 0 { LedgerLine("必要な現金の目安", estimate.cash.currency) }
            if estimate.cash < 0 { LedgerLine("すぐに入る現金", (-estimate.cash).currency) }
        }
    }
}

private struct ProposalResultRow: View {
    let proposal: StaffProposal

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(proposal.plan.title).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
            Text("\(proposal.author.name)・\(proposal.storeName)").font(.caption).foregroundStyle(.secondary)
            Text(result).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            ForEach(proposal.grounds.filter { $0.actual != nil }) { ground in
                Text(comparison(ground)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .overlay(alignment: .top) { Rectangle().fill(GameTheme.panelEdge.opacity(0.25)).frame(height: 1) }
    }

    /// 前提が外れたのか、効き目が外れたのかを、後から見分けるための1行。
    private func comparison(_ ground: ProposalGround) -> String {
        func number(_ value: Double?) -> String { "\(Int((value ?? 0).rounded()))\(ground.topic.unit)" }
        return "\(ground.topic.title)：提案の時\(number(ground.value)) → 読み\(number(ground.expected))、実際\(number(ground.actual))"
    }

    private var result: String {
        let estimate = proposal.estimate
        guard let metric = estimate.metric else { return "\(proposal.observed.currency)の現金になりました" }
        let expected = "\(metric.name)の見込み \(estimate.low)〜\(estimate.high)\(metric.unit)"
        guard proposal.status == .finished else {
            return "\(expected)。\(proposal.observedWeeks)週たって\(proposal.observed)\(metric.unit)"
        }
        let verdict = proposal.isHit ? "見込みどおり" : Double(proposal.observed) < estimate.middle ? "見込みより少ない" : "見込みより多い"
        return "\(expected)、実際 \(proposal.observed)\(metric.unit)（\(verdict)）"
    }
}
