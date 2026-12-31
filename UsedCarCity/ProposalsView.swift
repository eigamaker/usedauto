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
                Text("採用しても、数を直しても、放っておいてもかまいません。見込みは本人の読みなので、強気な人も慎重な人もいます。")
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
                    Text("\(proposal.storeName)・\(proposal.author.assignment.name)").font(.caption).foregroundStyle(.secondary)
                    Text(history).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(plan.title).font(.headline.weight(.heavy)).fixedSize(horizontal: false, vertical: true)
            Text(proposal.reason).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            if let estimate { ProposalNumbers(estimate: estimate) }
            VStack(alignment: .leading, spacing: 2) {
                Text("うまくいかない場合").font(.caption.bold()).foregroundStyle(.secondary)
                Text(proposal.risk).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            if let amount = plan.amount {
                Stepper(value: Binding(get: { amount }, set: { plan = plan.adjusted(to: $0) }),
                        in: plan.amountRange, step: plan.amountStep) {
                    Text("数を直す　\(amountText(amount))").font(.subheadline.bold())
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
        return "これまで\(record.judged)件中\(record.hits)件が見込みどおり・実際は平均\(record.averagePercent)%"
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
        case .clearStock: "すぐに業者へ売り、現金にします。取り消せません。"
        }
    }
}

private struct ProposalNumbers: View {
    let estimate: ProposalEstimate

    var body: some View {
        VStack(spacing: 6) {
            if let metric = estimate.metric {
                LedgerLine("\(GameTuning.Proposals.observationWeeks)週の\(metric.name)、店全体（本人の見込み）", "\(estimate.low)〜\(estimate.high)\(metric.unit)")
                LedgerLine("粗利の増減、月（本人の見込み）", "\(reportChange(estimate.grossLow))〜\(reportChange(estimate.grossHigh))")
                LedgerLine("固定費の増減、月", reportChange(estimate.fixedCost))
            }
            if estimate.metric != nil {
                Text("今の在庫、景気、競合が続くとした読みです。").font(.caption).foregroundStyle(.secondary)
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .overlay(alignment: .top) { Rectangle().fill(GameTheme.panelEdge.opacity(0.25)).frame(height: 1) }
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
