import SwiftUI

/// いつでも使える打ち手を、ねらいごとに並べる。事実と、使う前と後の数字だけを出し、どれがよいかは書かない。
struct MeasuresDesk: View {
    @EnvironmentObject private var game: GameEngine
    let showFinance: () -> Void

    var body: some View {
        let stores = game.stores
        let staff = stores.reduce(0) { $0 + $1.staff }
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "打ち手", subtitle: "いつでも、いくつでも使えます。使う前に、数字がどう変わるかを見られます。")
            Text("何もしないことも、ひとつの判断です。").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).gameCard(padding: 14)

        MeasureGroup(title: "在庫を抱えない", art: "DetailCash") {
            MeasureLink("まとめて業者へ売る", "店頭 \(game.totalInventory)台・仕入れ値 \(stores.reduce(0) { $0 + $1.inventory.reduce(0) { $0 + $1.averageCost * $1.count } }.currency)") { BulkSalePage() }
            MeasureLink("注文を受けてから仕入れる", "待ってくれる客 \(game.orderOffers.count)組・納車待ち \(game.measures.orders.count)台") { VehicleOrdersPage() }
            MeasureLink("仕入れと広告を抑える", "広告費 月\(stores.reduce(0) { $0 + $1.advertising }.currency)・仕入れを社員に任せた店 \(stores.filter { $0.procurementControlMode == .employee }.count)店") { SpendingPage() }
        }
        MeasureGroup(title: "固定費を抑える", art: "DetailLedger") {
            MeasureLink("給料と人数", "社員 \(staff)人・給料 月\(game.monthlyCommitment.payroll.currency)") { WagesPage() }
            MeasureLink("設備を手放す", "設備 \(stores.reduce(0) { $0 + $1.facilities.count })つ・維持費 月\(stores.reduce(0) { $0 + $1.facilityMonthlyCost }.currency)") { FacilitiesPage() }
            MeasureLink("店を休む、再開する", "営業中 \(stores.filter(\.isOperational).count)店・休業中 \(stores.filter { $0.idleReason == .suspended }.count)店") { SuspensionPage() }
        }
        MeasureGroup(title: "縮小して現金にする", art: "DetailEstate") {
            MeasureLink("土地を売って借りる", "持っている土地 \(game.finance.landAssets.currency)・借りている土地の買い取りもここで") { LandPage() }
            MeasureLink("小さい店に変える", "標準店と大型店でできます") { ShrinkPage() }
            MeasureLink("別の場所へ移る", "店の型、社員、在庫はそのまま移します") { RelocationPage() }
            MeasureLink("店を売る、たたむ", "競合に丸ごと売るか、別々に売ります") { StoreExitPage() }
        }
        MeasureGroup(title: "稼ぎ方を変える", art: "DetailGarage") {
            MeasureLink("看板を変える", stores.isEmpty ? "店を開けると使えます" : stores.map { "\($0.name)は\($0.marketPolicy.signboard.name)" }.joined(separator: "、")) { SignboardsPage() }
        }
        MeasureGroup(title: "資金を守る", art: "ShopBuilding") {
            MeasureLink("返済を相談する", game.measures.isDeferringInterest ? "あと\(game.measures.deferralWeeksRemaining)週、利息を待ってもらっています"
                        : "利息 月\(game.monthlyInterest(on: game.debt).currency)") { DeferralPage() }
            Button(action: showFinance) {
                MeasureLabel(title: "借りる、返す", fact: "借入 \(game.debt.currency)・あと借りられる額 \(max(0, game.borrowingLimit - game.debt).currency)")
            }.buttonStyle(.plain)
        }
    }
}

private struct MeasureGroup<Content: View>: View {
    let title: String
    let art: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(decorative: art).resizable().scaledToFill()
                    .frame(width: 62, height: 42).clipped().clipShape(RoundedRectangle(cornerRadius: 9))
                Text(title).font(.headline.weight(.heavy))
            }
            content()
        }.gameCard(padding: 13)
    }
}

private struct MeasureLabel: View {
    let title: String
    let fact: String

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.heavy)).foregroundStyle(GameTheme.ink)
                Text(fact).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
        }
        .padding(.vertical, 8).frame(minHeight: 44).contentShape(Rectangle())
        .overlay(alignment: .top) { Rectangle().fill(GameTheme.panelEdge.opacity(0.25)).frame(height: 1) }
    }
}

private struct MeasureLink<Destination: View>: View {
    let title: String
    let fact: String
    let destination: () -> Destination

    init(_ title: String, _ fact: String, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title
        self.fact = fact
        self.destination = destination
    }

    var body: some View {
        NavigationLink {
            ReportPaper { destination() }.navigationTitle(title)
        } label: { MeasureLabel(title: title, fact: fact) }.buttonStyle(.plain)
    }
}

/// 実行の前後で、会社の数字がどう変わるか。
private struct ImpactTable: View {
    @EnvironmentObject private var game: GameEngine
    var outcome = MeasureOutcome(cash: 0, extraordinary: 0)
    /// 1か月の固定費の増減。減れば負。
    var fixedCosts = 0
    var landAssets = 0
    var buildingAssets = 0

    var body: some View {
        let commitment = game.monthlyCommitment
        let units = game.breakEvenUnits(monthlyFixedCosts: commitment.fixedCosts)
        let nextUnits = game.breakEvenUnits(monthlyFixedCosts: commitment.fixedCosts + fixedCosts)
        VStack(spacing: 6) {
            line("", "今", "使った後", "差").font(.caption.bold()).foregroundStyle(.secondary)
            amount("現金", game.cash, outcome.cash)
            amount("毎月の固定費", commitment.fixedCosts, fixedCosts)
            if let units, let nextUnits {
                line("月の損益分岐台数", "\(units)台", "\(nextUnits)台", nextUnits == units ? "±0台" : "\(nextUnits > units ? "+" : "−")\(abs(nextUnits - units))台")
            }
            if landAssets != 0 || buildingAssets != 0 {
                let room = max(0, game.borrowingLimit - game.debt)
                let next = game.measures.isDeferringInterest ? 0 : max(0, game.borrowingLimit(
                    landAssets: game.finance.landAssets + landAssets, buildingAssets: game.finance.buildingAssets + buildingAssets) - game.debt)
                amount("あと借りられる額", room, next - room)
            }
            if outcome.extraordinary != 0 {
                Divider()
                LedgerLine(outcome.extraordinary > 0 ? "今週の特別利益" : "今週の特別損失", reportChange(outcome.extraordinary),
                           color: outcome.extraordinary < 0 ? GameTheme.danger : profitInk)
            }
        }
    }

    private func amount(_ title: String, _ now: Int, _ change: Int) -> some View {
        line(title, now.currency, (now + change).currency, reportChange(change))
    }

    private func line(_ title: String, _ now: String, _ next: String, _ change: String) -> some View {
        HStack(spacing: 5) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Text(now).frame(width: 82, alignment: .trailing)
            Text(next).frame(width: 82, alignment: .trailing)
            Text(change).frame(width: 78, alignment: .trailing).foregroundStyle(GameTheme.navy)
        }
        .font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
    }
}

/// 取り消せない打ち手は、もう一度確かめてから動かす。
private struct ConfirmButton: View {
    let title: String
    let question: String
    var message = "この操作は取り消せません。"
    var destructive = false
    let action: () -> Void
    @State private var asking = false

    var body: some View {
        Button(role: destructive ? .destructive : nil) { asking = true } label: {
            Text(title).font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.gameSecondary).tint(GameTheme.navy)
        .confirmationDialog(question, isPresented: $asking, titleVisibility: .visible) {
            Button(title, role: destructive ? .destructive : nil, action: action)
            Button("やめる", role: .cancel) {}
        } message: { Text(message) }
    }
}

private struct Fact: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private struct Obstacle: View {
    let text: String
    var body: some View { Label(text, systemImage: "exclamationmark.circle.fill").font(.caption.bold()).foregroundStyle(GameTheme.panelEdge) }
}

private struct StoreHeading: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        HStack {
            Text(store.name).font(.headline.weight(.heavy))
            Spacer()
            Text("\(game.plot(id: store.plotID)?.district.shortName ?? "")・\(store.type.name)\(store.isOperational ? "" : "・\(store.closedStatus)")")
                .font(.caption.bold()).foregroundStyle(.secondary)
        }
    }
}

// MARK: - 在庫を抱えない

private struct BulkSalePage: View {
    @EnvironmentObject private var game: GameEngine
    @State private var chosen: Set<UUID> = []

    var body: some View {
        Fact("業者がその場で全部を買い取ります。値段は出品より約1割安い代わりに、必ず売れて、すぐ現金になります。仕入れ値を下回った分は、今週の損になります。")
        ForEach(game.stores) { store in
            let cars = game.bulkSaleCandidates(at: store)
            if !cars.isEmpty {
                let selected = cars.filter { chosen.contains($0.id) }
                let receipts = selected.reduce(0) { $0 + game.bulkSalePrice(for: $1, store: store) * $1.count }
                let cost = selected.reduce(0) { $0 + $1.averageCost * $1.count }
                VStack(alignment: .leading, spacing: 9) {
                    StoreHeading(store: store)
                    HStack {
                        Button("12週を超えた車") { choose(cars.filter { game.inventoryAgeWeeks(for: $0) > 12 }, among: cars) }
                        Button("すべて") { choose(cars, among: cars) }
                        Button("選ばない") { choose([], among: cars) }
                    }.font(.caption.bold()).buttonStyle(.gameSecondary).controlSize(.small).tint(GameTheme.navy)
                    ForEach(cars) { car in
                        let price = game.bulkSalePrice(for: car, store: store)
                        Toggle(isOn: Binding(get: { chosen.contains(car.id) },
                                             set: { if $0 { chosen.insert(car.id) } else { chosen.remove(car.id) } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(car.vehicleName).font(.subheadline.bold())
                                SpecGrid([
                                    SpecCell("在庫期間", "\(game.inventoryAgeWeeks(for: car))週"),
                                    SpecCell("仕入れ値", car.averageCost.currency),
                                    SpecCell("業者の値段", price.currency),
                                    SpecCell("粗利", reportChange(price - car.averageCost), tint: price < car.averageCost ? GameTheme.danger : GameTheme.ink)
                                ], columns: 2)
                            }
                        }.tint(GameTheme.teal).padding(.trailing, 4)
                    }
                    Divider()
                    HStack(alignment: .top) {
                        MetricView(title: "選んだ車", value: "\(selected.reduce(0) { $0 + $1.count })台")
                        MetricView(title: "入る現金", value: receipts.currency)
                        MetricView(title: "粗利", value: reportChange(receipts - cost), tint: receipts < cost ? GameTheme.danger : GameTheme.ink)
                    }
                    ConfirmButton(title: "選んだ車を売る", question: "\(selected.reduce(0) { $0 + $1.count })台を\(receipts.currency)で売りますか？") {
                        if game.sellInBulk(storeID: store.id, inventoryIDs: Set(selected.map(\.id))) { chosen.subtract(selected.map(\.id)) }
                    }.disabled(selected.isEmpty)
                }.gameCard(padding: 14)
            }
        }
        if game.stores.allSatisfy({ game.bulkSaleCandidates(at: $0).isEmpty }) {
            IllustratedNote(art: "WeekQuiet", title: "売れる在庫がありません", notes: ["整備中の車と、取り置きの車は含みません。"])
        }
    }

    private func choose(_ cars: [InventoryBatch], among all: [InventoryBatch]) {
        chosen.subtract(all.map(\.id))
        chosen.formUnion(cars.map(\.id))
    }
}

private struct VehicleOrdersPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        let offers = game.orderOffers
        Fact("店に合う車がない客のうち、取り寄せを待ってくれる人の注文です。在庫も展示の場所も使いません。仕入れ値は納車の週の相場で決まるので、もうけは増えることも、なくなることもあります。車が見つからず、取り消しになることもあります。")
        if offers.isEmpty {
            IllustratedNote(art: "WeekQuiet", title: "今週は待ってくれる客がいません", notes: ["週が進むと、新しい客が来ます。"])
        }
        ForEach(offers) { order in
            VStack(alignment: .leading, spacing: 9) {
                Text(order.vehicleName).font(.headline.weight(.heavy))
                SpecGrid([
                    SpecCell("年式", "\(String(order.modelYear))年"),
                    SpecCell("走行距離", "\(order.mileage.formatted())km"),
                    SpecCell("店", game.stores.first { $0.id == order.storeID }?.name ?? "—")
                ])
                HStack(alignment: .top) {
                    MetricView(title: "売値", value: order.price.currency)
                    MetricView(title: "今の相場での仕入れ", value: order.expectedCost.currency)
                    MetricView(title: "粗利の見込み", value: order.expectedGross.currency, detail: "納車まで\(order.dueTurn - game.turn)週")
                }
                Button { _ = game.acceptOrder(order) } label: {
                    Text("注文を受ける（\(game.orderWorkEffort(order))工数）").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 32)
                }.buttonStyle(.gameSecondary).tint(GameTheme.navy)
                    .disabled(game.ownerRemainingWorkEffort < game.orderWorkEffort(order))
            }.gameCard(padding: 14)
        }
        if !game.measures.orders.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "納車待ち")
                ForEach(game.measures.orders) { order in
                    LedgerLine("\(order.vehicleName)（あと\(max(0, order.dueTurn - game.turn))週）", order.price.currency)
                }
            }.gameCard(padding: 14)
        }
    }
}

private struct SpendingPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        Fact("どちらも元に戻せます。広告費を下げると、来店も減ります。4週間の利益がどう変わるかは、「試算」で比べられます。")
        ForEach(game.stores.filter(\.isOperational)) { store in
            VStack(alignment: .leading, spacing: 9) {
                StoreHeading(store: store)
                HStack {
                    Text("月の広告費")
                    Spacer()
                    Text(store.advertising.currency).monospacedDigit().foregroundStyle(GameTheme.navy)
                }.font(.subheadline.bold())
                Slider(value: Binding(get: { Double(store.advertising) }, set: { amount in change(store) { $0.advertising = Int(amount.rounded()) } }),
                       in: 0...500, step: 20)
                    .tint(GameTheme.teal).accessibilityLabel("\(store.name)の月の広告費").accessibilityValue(store.advertising.currency)
                if store.headcount(.procurement) > 0 {
                    Toggle("社員に仕入れを任せる", isOn: Binding(
                        get: { store.procurementControlMode == .employee },
                        set: { game.setDelegated($0, .procurement, at: store.id) }
                    )).font(.subheadline.bold()).tint(GameTheme.teal).padding(.trailing, 4)
                }
            }.gameCard(padding: 14)
        }
    }

    private func change(_ store: Store, _ edit: (inout Store) -> Void) {
        guard var current = game.stores.first(where: { $0.id == store.id }) else { return }
        edit(&current)
        game.updateStore(current)
    }
}

// MARK: - 固定費を抑える

private struct WagesPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        let active = game.measures.wageCutWeeksRemaining
        if game.stores.allSatisfy({ $0.employees.isEmpty }) {
            IllustratedNote(art: "WeekQuiet", title: "社員がいません", notes: ["社員を雇うと、給料が毎月の固定費になります。"])
        } else {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "全員の月給を下げる", subtitle: "店長の手当は変わりません。\(GameTuning.Measures.wageCutWeeks)週の間は、どの社員も辞めやすくなります")
                if active > 0 {
                    Obstacle(text: "\(game.measures.wageCutPercent)%下げた後です。あと\(active)週は、続けて下げられません")
                } else {
                    ForEach([5, 10], id: \.self) { percent in
                        let saving = game.wageCutSaving(percent: percent)
                        Text("\(percent)%下げた場合").font(.subheadline.weight(.heavy))
                        ImpactTable(fixedCosts: -saving)
                        Fact("1人が1週間で辞める確率が、約\(String(format: "%.0f", Double(percent) * GameTuning.Measures.wageCutWeeklyRiskPerPercent * 100))ポイント上がります。1人ずつの昇給は、店の「店員」でできます。")
                        ConfirmButton(title: "\(percent)%下げる", question: "全社員の月給を\(percent)%下げますか？") { _ = game.cutWages(percent: percent) }
                            .disabled(saving == 0)
                        if percent == 5 { Divider() }
                    }
                }
            }.gameCard(padding: 14)
            Fact("解雇には、手当として1か月分の給料がかかり、特別損失になります。入って2週までの人には、手当はかかりません。")
            ForEach(game.stores.filter { !$0.employees.isEmpty }) { store in
                VStack(alignment: .leading, spacing: 10) {
                    StoreHeading(store: store)
                    ForEach(store.employees) { person in
                        let pay = game.severancePay(for: person)
                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(person.name).font(.subheadline.weight(.heavy))
                                Spacer()
                            }
                            SpecGrid([SpecCell("担当", person.assignment.name), SpecCell("月の給料", person.monthlyPay.currency)], columns: 2)
                            ConfirmButton(title: "解雇する（手当 \(pay.currency)）", question: "\(person.name)を解雇しますか？",
                                          message: "手当\(pay.currency)を払い、毎月の給料が\(person.monthlyPay.currency)減ります。取り消せません。", destructive: true) {
                                _ = game.fireEmployee(person.id, from: store.id)
                            }
                        }
                    }
                }.gameCard(padding: 14)
            }
        }
    }
}

private struct FacilitiesPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        Fact("手放すと、毎月の維持費がなくなり、設置費の3割が現金で戻ります。帳簿に残っている価値との差は、特別損失になります。もう一度置くには、設置費の全額がかかります。")
        if game.stores.allSatisfy({ $0.facilities.isEmpty }) {
            IllustratedNote(art: "WeekQuiet", title: "手放せる設備がありません", notes: ["設備は、店の「店舗・設備」で追加できます。"])
        }
        ForEach(game.stores.filter { !$0.facilities.isEmpty }) { store in
            VStack(alignment: .leading, spacing: 10) {
                StoreHeading(store: store)
                ForEach(store.facilities.sorted { $0.rawValue < $1.rawValue }) { facility in
                    let outcome = game.facilityRemovalOutcome(facility, at: store)
                    Divider()
                    Label(facility.name, systemImage: facility.icon).font(.subheadline.weight(.heavy))
                    Text(facility.summary).font(.caption).foregroundStyle(.secondary)
                    ImpactTable(outcome: outcome, fixedCosts: -facility.monthlyCost - facility.installationCost / (GameTuning.StoreCosts.depreciationWeeks / 4),
                                buildingAssets: -facility.installationCost)
                    if let obstacle = game.facilityRemovalObstacle(facility, at: store) {
                        Obstacle(text: obstacle)
                    } else {
                        ConfirmButton(title: "\(facility.name)を手放す", question: "\(facility.name)を手放しますか？") {
                            _ = game.removeFacility(facility, from: store.id)
                        }
                    }
                }
            }.gameCard(padding: 14)
        }
    }
}

private struct SuspensionPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        Fact("休んでいる間は客が来ません。広告費はかからず、給料は6割、店と設備の維持費は約3割に減ります。賃料や固定資産税、減価償却はそのままです。評判は週ごとに少し下がります。いつでも再開でき、次の週から客が来ます。")
        ForEach(game.stores) { store in
            let idle = game.monthlyIdleCost(for: store)
            let running = game.monthlyPersonnelCost(for: store) + game.monthlyRent(for: store) + store.advertising
                + game.monthlyOverheadCost(for: store) + game.depreciationCost(of: store, weeks: 4)
            VStack(alignment: .leading, spacing: 10) {
                StoreHeading(store: store)
                if store.idleReason == .suspended {
                    ImpactTable(fixedCosts: running - idle.fixedCosts)
                    Button { _ = game.reopenStore(store.id) } label: {
                        Text("営業を再開する").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 32)
                    }.buttonStyle(.gameSecondary).tint(GameTheme.navy)
                } else if let obstacle = game.idleObstacle(for: store) {
                    Obstacle(text: obstacle)
                } else {
                    ImpactTable(fixedCosts: idle.fixedCosts - running)
                    HStack(alignment: .top) {
                        MetricView(title: "直近の週の販売", value: "\(store.lastSales)台")
                        MetricView(title: "直近の週の店の利益", value: store.lastProfit.currency)
                        MetricView(title: "在庫", value: "\(store.inventoryCount)台")
                    }
                    ConfirmButton(title: "この店を休む", question: "\(store.name)を休業しますか？", message: "今週来ている客は帰ります。再開はいつでもできます。") {
                        _ = game.suspendStore(store.id)
                    }
                }
            }.gameCard(padding: 14)
        }
    }
}

// MARK: - 縮小して現金にする

private struct LandPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        LandMarketCard()
        ForEach(game.stores) { store in
            let owned = game.ownedPlots(of: store)
            if !owned.isEmpty { LandSaleCard(store: store, plots: owned) }
            if !store.leaseContracts.isEmpty { LeasedLandCard(store: store) }
        }
        Fact("土地を売ると、値上がりや値下がりの心配がなくなり、代わりに賃料が毎月の固定費になります。賃料は48週ごとに見直され、地価と物価が上がると上がります。土地がなくなると、銀行から借りられる額も減ります。")
    }
}

private struct LandMarketCard: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        let past = game.economicHistory.dropLast(47).last
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "土地と金利の今")
            HStack(alignment: .top) {
                MetricView(title: "市の地価", value: String(format: "%.0f", game.cityLandPriceIndex * 100),
                           detail: past.map { "約1年前 \(String(format: "%.0f", $0.cityLandPriceIndex * 100))" } ?? "開始時は100")
                MetricView(title: "会社の借入の年利", value: String(format: "%.1f%%", game.effectiveAnnualBorrowingRatePercent),
                           detail: "市場の金利 \(String(format: "%.1f%%", game.economicState.baseInterestRatePercent))")
                MetricView(title: "投資会社が払う額", value: "\(Int((game.landBuyerFactor * 100).rounded()))%", detail: "地価に対する割合")
            }
            Fact("投資会社は、金利が上がり、融資が締まるほど安く買います。地価そのものも、金利と景気で遅れて動きます。")
        }.gameCard(padding: 14)
    }
}

private struct LandSaleCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let plots: [LandPlot]
    @State private var excluded: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            StoreHeading(store: store)
            Text("土地を売り、同じ場所を借りて営業を続ける").font(.subheadline.weight(.heavy))
            if plots.count > 1 {
                ForEach(plots) { plot in
                    Toggle(isOn: Binding(get: { !excluded.contains(plot.id) },
                                         set: { if $0 { excluded.remove(plot.id) } else { excluded.insert(plot.id) } })) {
                        Text("区画\(plot.localNumber)・\(plot.price.currency)").font(.subheadline.bold())
                    }.tint(GameTheme.teal).padding(.trailing, 4)
                }
            }
            if let quote = game.landSaleQuote(storeID: store.id, plotIDs: plots.map(\.id).filter { !excluded.contains($0) }) {
                let interest = game.monthlyInterest(on: quote.outcome.cash)
                LedgerLine("買ったときの値段", quote.bookCost.currency)
                LedgerLine("今の地価", "\(quote.marketPrice.currency)（\(reportChange(quote.marketPrice - quote.bookCost))）")
                LedgerLine("投資会社が払う額", quote.price.currency)
                LedgerLine("仲介の手数料", (-quote.fee).currency)
                LedgerLine("もうけにかかる税", (-quote.tax).currency)
                LedgerLine("手元に入る現金", quote.outcome.cash.currency, total: true)
                HStack(alignment: .top) {
                    MetricView(title: "払うことになる賃料", value: "月\(quote.monthlyRent.currency)", detail: "売値の年\(String(format: "%.1f%%", quote.rentYieldPercent))")
                    MetricView(title: "なくなる固定資産税", value: "月\(quote.landTax.currency)")
                    MetricView(title: "同じ額の借入の利息", value: "月\(interest.currency)", detail: "年\(String(format: "%.1f%%", game.effectiveAnnualBorrowingRatePercent))")
                }
                Divider()
                ImpactTable(outcome: quote.outcome, fixedCosts: quote.monthlyRent - quote.landTax, landAssets: -quote.marketPrice)
                ConfirmButton(title: "この土地を売って借りる", question: "\(quote.price.currency)で売りますか？",
                              message: "手元に\(quote.outcome.cash.currency)が入り、月\(quote.monthlyRent.currency)の賃料が始まります。買い戻すときは、その時の地価に費用が加わります。") {
                    _ = game.sellAndLeaseBack(storeID: store.id, plotIDs: quote.plots.map(\.id))
                }
            }
        }.gameCard(padding: 14)
    }
}

private struct LeasedLandCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            StoreHeading(store: store)
            Text("借りている土地を買い取る").font(.subheadline.weight(.heavy))
            ForEach(store.leaseContracts) { contract in
                if let quote = game.landPurchaseQuote(storeID: store.id, plotID: contract.plotID) {
                    Divider()
                    HStack(alignment: .top) {
                        MetricView(title: "区画\(quote.plot.localNumber)の値段", value: quote.price.currency,
                                   detail: quote.plot.isForSale ? "ほかに費用 \(quote.cost.currency)" : "地主の上乗せ込み・費用 \(quote.cost.currency)")
                        MetricView(title: "今の賃料", value: "月\(quote.currentRent.currency)",
                                   detail: "見直しまで\(max(0, contract.nextReviewTurn - game.turn))週")
                        MetricView(title: "同じ額の借入の利息", value: "月\(game.monthlyInterest(on: quote.total).currency)", detail: "別に固定資産税 月\(quote.landTax.currency)")
                    }
                    DisclosureGroup("買った場合の数字") {
                        VStack(spacing: 10) {
                            ImpactTable(outcome: MeasureOutcome(cash: -quote.total, extraordinary: 0),
                                        fixedCosts: quote.landTax - quote.currentRent, landAssets: quote.plot.price)
                            if game.cash >= quote.total {
                                ConfirmButton(title: "\(quote.total.currency)で買い取る", question: "この土地を買い取りますか？") {
                                    _ = game.buyLeasedLand(storeID: store.id, plotID: contract.plotID)
                                }
                            } else {
                                Obstacle(text: "現金が\((quote.total - game.cash).currency)足りません")
                            }
                        }.padding(.top, 8)
                    }.font(.subheadline.bold())
                }
            }
        }.gameCard(padding: 14)
    }
}

private struct ShrinkPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        Fact("使わなくなる区画は、持っていれば売り、借りていれば返します。建物の小さくなる分は、帳簿の価値が特別損失になります。工事の間も営業を続けられます。")
        let shops = game.stores.filter { $0.type.requiredGridCells > 1 }
        if shops.isEmpty {
            IllustratedNote(art: "ShopBuilding", title: "小さくできる店がありません", notes: ["標準店か大型店を、より小さい店に変えられます。"])
        }
        ForEach(shops) { store in
            VStack(alignment: .leading, spacing: 10) {
                StoreHeading(store: store)
                if let obstacle = game.idleObstacle(for: store) { Obstacle(text: obstacle) }
                ForEach(game.idleObstacle(for: store) != nil ? [] : StoreType.allCases.filter { $0.requiredGridCells < store.type.requiredGridCells }) { type in
                    if let quote = game.shrinkQuote(storeID: store.id, to: type) {
                        Divider()
                        Text("\(type.name)に変える").font(.subheadline.weight(.heavy))
                        Text("展示 \(store.type.capacity)台から\(type.capacity)台・工事\(quote.weeks)週間・工事費\(quote.constructionCost.currency)・手放す区画\(quote.releasedPlots.count)つ")
                            .font(.caption).foregroundStyle(.secondary)
                        if !quote.removedFacilities.isEmpty {
                            Fact("置けなくなる設備：\(quote.removedFacilities.map(\.name).joined(separator: "、"))")
                        }
                        ImpactTable(outcome: quote.outcome, fixedCosts: -quote.monthlySaving,
                                    landAssets: -quote.releasedPlots.filter { store.ownedPlotIDs.contains($0.id) }.reduce(0) { $0 + $1.price },
                                    buildingAssets: type.buildCost - store.type.buildCost - quote.removedFacilities.reduce(0) { $0 + $1.installationCost })
                        if let obstacle = quote.obstacle {
                            Obstacle(text: obstacle)
                        } else if game.cash + quote.outcome.cash < 0 {
                            Obstacle(text: "工事費に現金が足りません")
                        } else {
                            ConfirmButton(title: "\(type.name)に変える", question: "\(store.name)を\(type.name)に変えますか？") {
                                _ = game.shrinkStore(store.id, to: type)
                            }
                        }
                    }
                }
            }.gameCard(padding: 14)
        }
    }
}

private struct RelocationPage: View {
    @EnvironmentObject private var game: GameEngine
    @State private var storeID: UUID?
    @State private var mode = AcquisitionMode.lease
    @State private var quotes: [RelocationQuote] = []

    var body: some View {
        Fact("今の土地と建物を手放し、同じ型の店を新しい場所に建てます。社員と在庫はそのまま移り、固定客の一部は離れます。開店までは客が来ず、給料の6割と維持費の一部、新しい土地の費用がかかります。")
        if let store = game.stores.first(where: { $0.id == storeID }) ?? game.stores.first {
            VStack(alignment: .leading, spacing: 10) {
                if game.stores.count > 1 {
                    Picker("移す店", selection: Binding(get: { store.id }, set: { storeID = $0 })) {
                        ForEach(game.stores) { Text($0.name).tag($0.id) }
                    }.pickerStyle(.menu)
                } else { StoreHeading(store: store) }
                Picker("新しい土地", selection: $mode) {
                    Text("借りる").tag(AcquisitionMode.lease)
                    Text("買う").tag(AcquisitionMode.purchase)
                }.pickerStyle(.segmented)
                LedgerLine("今の土地の費用", "月\(game.monthlyRent(for: store).currency)")
                if let obstacle = game.idleObstacle(for: store) { Obstacle(text: obstacle) }
            }.gameCard(padding: 14)
            .task(id: "\(store.id)|\(mode.rawValue)|\(store.plotID)|\(game.turn)") { quotes = game.relocationQuotes(storeID: store.id, mode: mode) }
            ForEach(game.idleObstacle(for: store) == nil ? quotes : []) { quote in
                VStack(alignment: .leading, spacing: 9) {
                    Text("\(quote.plot.district.name)・区画\(quote.plot.localNumber)").font(.headline.weight(.heavy))
                    HStack(alignment: .top) {
                        MetricView(title: quote.mode == .lease ? "土地の契約" : "土地代", value: quote.landCost.currency)
                        MetricView(title: "建設と引っ越し", value: quote.constructionCost.currency, detail: "開店まで\(quote.weeks)週")
                        MetricView(title: "残る固定客", value: "\(quote.keptCustomers)組", detail: "今は\(store.customers.count)組")
                    }
                    ImpactTable(outcome: quote.outcome, fixedCosts: quote.monthlyLandCost - game.monthlyRent(for: store))
                    if game.cash + quote.outcome.cash < 0 {
                        Obstacle(text: "現金が\((-game.cash - quote.outcome.cash).currency)足りません")
                    } else {
                        ConfirmButton(title: "ここへ移る", question: "\(store.name)を\(quote.plot.district.name)へ移しますか？") {
                            _ = game.relocateStore(store.id, using: quote)
                        }
                    }
                }.gameCard(padding: 14)
            }
        }
    }
}

private struct StoreExitPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        Fact("競合に売ると、社員、在庫、固定客も引き継がれ、その場所は競合の店になります。たたむと、土地、建物、在庫を別々に売り、社員に手当を払います。最後の1店は手放せません。")
        ForEach(game.stores) { store in
            let sale = game.storeSaleQuote(storeID: store.id)
            VStack(alignment: .leading, spacing: 10) {
                StoreHeading(store: store)
                Text("競合に売る").font(.subheadline.weight(.heavy))
                if let sale, let buyer = sale.buyerName {
                    LedgerLine("買い手", buyer)
                    breakdown(sale)
                    impact(store, sale)
                    if game.stores.count > 1 {
                        ConfirmButton(title: "\(buyer)に売る", question: "\(store.name)を売りますか？", destructive: true) { _ = game.sellStoreToCompetitor(store.id) }
                    }
                } else {
                    Obstacle(text: game.idleObstacle(for: store) ?? "今、この店を買える現金のある会社がありません")
                }
                if let quote = game.closingQuote(storeID: store.id) {
                    Divider()
                    DisclosureGroup("店をたたむ場合") {
                        VStack(spacing: 9) {
                            breakdown(quote)
                            impact(store, quote)
                            if game.stores.count > 1 {
                                ConfirmButton(title: "この店をたたむ", question: "\(store.name)をたたみますか？", destructive: true) { game.closeStore(store.id) }
                            }
                        }.padding(.top, 8)
                    }.font(.subheadline.bold())
                }
            }.gameCard(padding: 14)
        }
    }

    @ViewBuilder private func breakdown(_ quote: StoreExitQuote) -> some View {
        if quote.land > 0 { LedgerLine("土地", quote.land.currency) }
        LedgerLine("建物と設備", quote.building.currency)
        LedgerLine("在庫", quote.inventory.currency)
        if quote.goodwill > 0 { LedgerLine("固定客と稼ぐ力", quote.goodwill.currency) }
        if quote.severance > 0 { LedgerLine("社員への手当", (-quote.severance).currency) }
        if quote.feeAndTax > 0 { LedgerLine("手数料と税", (-quote.feeAndTax).currency) }
        LedgerLine("手元に入る現金", quote.outcome.cash.currency, total: true)
    }

    private func impact(_ store: Store, _ quote: StoreExitQuote) -> some View {
        let fixed = store.isOperational
            ? game.monthlyPersonnelCost(for: store) + game.monthlyRent(for: store) + store.advertising
                + game.monthlyOverheadCost(for: store) + game.depreciationCost(of: store, weeks: 4)
            : store.isIdle ? game.monthlyIdleCost(for: store).fixedCosts : 0
        return ImpactTable(outcome: quote.outcome, fixedCosts: -fixed,
                           landAssets: -game.ownedPlots(of: store).reduce(0) { $0 + $1.price },
                           buildingAssets: -store.type.buildCost - store.facilityInvestment)
    }
}

// MARK: - 資金を守る

private struct DeferralPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        let weeks = GameTuning.Measures.deferralWeeks
        let monthly = game.monthlyInterest(on: game.debt)
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "利息の支払いを待ってもらう", subtitle: "\(weeks)週の間、利息を現金で払わず、借入に足します")
            HStack(alignment: .top) {
                MetricView(title: "借入", value: game.debt.currency)
                MetricView(title: "払わずに済む現金", value: "約\((monthly * weeks / 4).currency)", detail: "\(weeks)週の合計")
                MetricView(title: "その後の借入", value: "約\((game.debt + monthly * weeks / 4).currency)")
            }
            Fact("費用が消えるわけではありません。利息は今までどおり損益に入ります。待ってもらう間は、新しく借りられず、信用評価がいちばん低いCになって、借入の年利も上がります。次に相談できるのは、始めてから\(GameTuning.Measures.deferralInterval)週後です。")
            if game.measures.isDeferringInterest {
                Obstacle(text: "あと\(game.measures.deferralWeeksRemaining)週、待ってもらっています")
            } else if game.debt == 0 {
                Obstacle(text: "借入がありません")
            } else if !game.canDeferInterest {
                Obstacle(text: "次に相談できるまで、あと\(game.measures.nextDeferralTurn - game.turn)週です")
            } else {
                ConfirmButton(title: "銀行に相談する", question: "\(weeks)週の利息を、借入に足してもらいますか？") { _ = game.requestInterestDeferral() }
            }
        }.gameCard(padding: 14)
    }
}
