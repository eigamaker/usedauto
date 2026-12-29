import SwiftUI

/// 検討中の出店計画。区画は地区の候補から決まる。
private struct OpeningPlan: Hashable {
    var district: DistrictKind?
    var type: StoreType = .small
    var mode: AcquisitionMode = .lease
    var stock = GameEngine.plannedOpeningStock
    var hires = true
    var manages = false

    /// 条件に合う候補を出し、選んでいた地区に空きがなければ収支の良い地区へ移す。
    @MainActor mutating func candidates(in game: GameEngine) -> [GameEngine.OpeningCandidate] {
        let found = game.openingCandidates(type: type, mode: mode, stock: stock, hiresSalesperson: hires, hiresManager: manages)
        if !found.contains(where: { $0.plot.district == district }) {
            district = found.max { $0.forecast.expected.monthlyGain < $1.forecast.expected.monthlyGain }?.plot.district
        }
        return found
    }
}

private struct ExpansionPlan: Hashable {
    var storeID: UUID?
    var type: StoreType?
    var stock = 0
    var hires = false
}

/// 売上を伸ばす方法を選び、同じ物差しで見比べる画面。
struct GrowthStrategyView: View {
    @EnvironmentObject private var game: GameEngine
    @State private var opening = OpeningPlan()
    @State private var expansion = ExpansionPlan()
    @State private var candidates: [GameEngine.OpeningCandidate] = []
    @State private var specialty = SpecialtyPlan()
    @State private var specialtyForecasts: [SpecialtyShop: SpecialtyForecast] = [:]
    @State private var afterService = AfterServicePlan()
    @State private var afterServiceForecast: AfterServiceForecast?

    private var canOpen: Bool { game.stores.count < 5 }

    private var openingCandidate: GameEngine.OpeningCandidate? {
        candidates.first { $0.plot.district == opening.district }
    }

    private var expansionForecast: GrowthForecast? {
        guard let id = expansion.storeID, let type = expansion.type else { return nil }
        return game.expansionForecast(storeID: id, to: type, stock: expansion.stock, hiresSalesperson: expansion.hires)
    }

    private var specialtyForecast: SpecialtyForecast? { specialty.shop.flatMap { specialtyForecasts[$0] } }

    var body: some View {
        let growing = expansionForecast
        ReportPaper {
            GuideInlineCard(showing: [.growth])
            DetailCover(art: "DetailEstate", caption: "売上を伸ばす次の一手") {
                DetailScore("店舗", "\(game.stores.count)/5店")
                DetailScore("現金", game.cash.currency, highlight: true)
                DetailScore("直近4週の販売", "\(game.reports.prefix(4).reduce(0) { $0 + $1.sales })台")
            }
            NavigationLink {
                OpeningStudy(plan: $opening, candidates: $candidates)
            } label: {
                StrategyCard(
                    art: "PressTown",
                    title: "新しい街区へ出店する",
                    summary: "別の地区に商圏を広げます。少ない資金で始められますが、店ごとに人手と在庫が必要です。",
                    status: canOpen
                        ? openingCandidate.map { "候補：\($0.plot.district.name) \($0.plot.localNumber)番区画の\(opening.type.name)" } ?? "空き区画がありません"
                        : "店舗数の上限（5店）に達しています",
                    enabled: canOpen
                )
            }.buttonStyle(.gamePress).disabled(!canOpen)
            NavigationLink {
                ExpansionStudy(plan: $expansion)
            } label: {
                StrategyCard(
                    art: "ShopRoadside",
                    title: "今のお店を大きくする",
                    summary: "展示台数を増やし、豊富な品ぞろえで他地区からも客を呼びます。在庫を買いそろえる資金が必要です。",
                    status: expansionStatus,
                    enabled: true
                )
            }.buttonStyle(.gamePress)
            NavigationLink {
                SpecialtyStudy(plan: $specialty, forecasts: $specialtyForecasts)
            } label: {
                StrategyCard(
                    art: "DetailGarage",
                    title: "専門店として進化する",
                    summary: "改装の技術と評判を育て、遠方からも指名される店にします。外注で小さく始め、実績ができてから工房を入れます。",
                    status: specialtyStatus,
                    enabled: true
                )
            }.buttonStyle(.gamePress)
            NavigationLink {
                AfterServiceStudy(plan: $afterService, forecast: $afterServiceForecast)
            } label: {
                StrategyCard(
                    art: "WeekHandover",
                    title: "買ってくれた客を固定客に育てる",
                    summary: "車検・点検・買い替えで、同じ客に何度も来てもらいます。増えるまで時間はかかりますが、不況でも途切れない収入になります。",
                    status: afterServiceStatus,
                    enabled: true
                )
            }.buttonStyle(.gamePress)
            StrategyComparison(options: [
                .init(title: "出店", forecast: canOpen ? openingCandidate?.forecast : nil,
                      detail: canOpen ? openingCandidate.map { "\($0.plot.district.name)\n\(opening.type.name)" } : nil),
                .init(title: "大型化", forecast: growing, detail: expansion.type.flatMap { type in
                    game.stores.first { $0.id == expansion.storeID }.map { "\($0.name)\n\(type.name)" }
                }),
                .init(title: "専門店", forecast: specialtyForecast.flatMap { $0.isInPlace ? nil : $0.growth },
                      status: specialtyForecast?.isInPlace == true ? "今の体制で\n実行中" : nil, detail: specialty.shop.flatMap { shop in
                    game.stores.first { $0.id == specialty.storeID }.map { "\($0.name)\n\(shop.name)" }
                }, unit: "件"),
                .init(title: "固定客", forecast: afterServiceForecast.flatMap { $0.isInPlace ? nil : $0.growth },
                      status: afterServiceForecast?.isInPlace == true ? "今の体制で\n実行中" : nil,
                      detail: game.stores.first { $0.id == afterService.storeID }.map { "\($0.name)\n\(afterService.inHouse ? "自社車検" : "提携工場")" },
                      unit: "件")
            ])
            AnalystNote(text: advice(growing))
        }
        .navigationTitle("成長戦略")
        .onAppear(perform: refresh)
    }

    private var expansionStatus: String {
        guard let id = expansion.storeID, let store = game.stores.first(where: { $0.id == id }) else {
            return "改装できる店舗がありません"
        }
        if let type = expansion.type ?? store.type.expansions.first,
           let obstacle = game.renovationQuote(for: id, to: type)?.obstacle {
            return "\(store.name)：\(obstacle.message)"
        }
        return "候補：\(store.name)を\(expansion.type?.name ?? "改装")へ"
    }

    private var specialtyStatus: String {
        guard let store = game.stores.first(where: { $0.id == specialty.storeID }), let shop = specialty.shop else {
            return "専門店にできる店舗がありません"
        }
        let progress = game.specialtyProgress(for: store, shop: shop)
        if progress.isPaused { return "\(store.name)：\(shop.name)（認定休止中）" }
        return progress.isCertified
            ? "\(store.name)：\(shop.name) 認定Lv.\(progress.tier)"
            : "候補：\(store.name)を\(shop.name)へ（条件 \(progress.metCount)/\(progress.requirements.count)）"
    }

    private var afterServiceStatus: String {
        guard let store = game.stores.first(where: { $0.id == afterService.storeID }) else {
            return "開店すると、車を売るたびに固定客が増えます"
        }
        guard !store.customers.isEmpty else { return "\(store.name)：固定客はまだいません" }
        let due = store.inspectionsDue(within: 4, from: game.turn)
        return "\(store.name)：固定客 \(store.customers.count)組" + (due > 0 ? "（4週以内に車検 \(due)件）" : "")
    }

    private func advice(_ growing: GrowthForecast?) -> String {
        if let store = game.stores.first(where: { $0.id == expansion.storeID }), let growing, growing.stockOnlySales >= 1 {
            return "\(store.name)の展示は\(game.displayedStock(of: store))/\(store.type.capacity)台です。大きくする前に、まず今の展示枠を在庫で埋めましょう。改装費をかけずに販売を伸ばせます。"
        }
        let choices: [(months: Int, text: String)] = [
            (canOpen ? openingCandidate?.forecast.expected.paybackMonths : nil).map {
                ($0, "標準の見込みでは、出店がもっとも早く回収できます。店ごとに人手と在庫が要るので、店長を任せられる人がいるかも確かめましょう。")
            },
            growing?.expected.paybackMonths.map {
                ($0, "標準の見込みでは、大型化がもっとも早く回収できます。増えた展示枠を在庫で埋められるかが分かれ目です。")
            },
            specialtyForecast.flatMap { $0.weeksToCertification == nil ? nil : $0.growth.expected.paybackMonths }.map {
                ($0, specialtyForecast?.weeksToCertification == 0
                    ? "専門店は認定済みです。整備担当を増やすと、持ち込みをさらに受けられます。"
                    : "標準の見込みでは、専門店がもっとも早く回収できます。ただし認定を受けるまでは収支が低いので、まず外注で実績を作りましょう。")
            },
            afterServiceForecast.flatMap { $0.isInPlace ? nil : $0.growth.expected.paybackMonths }.map {
                ($0, "標準の見込みでは、固定客を育てる案がもっとも早く元を取れます。金額は小さくても、車が売れない週の支えになります。")
            }
        ].compactMap { $0 }
        return choices.min { $0.months < $1.months }?.text
            ?? "どの案も、今の粗利と販売ペースでは投資を回収できない見込みです。まず今の店の利益を伸ばしましょう。"
    }

    private func refresh() {
        // 前回の検討先がなくなっていたら選び直す。
        if let id = expansion.storeID, let type = expansion.type,
           game.renovationQuote(for: id, to: type)?.obstacle != nil {
            expansion = ExpansionPlan()
        }
        if expansion.type == nil { expansion = defaultExpansion }
        candidates = opening.candidates(in: game)
        if !game.stores.contains(where: { $0.id == specialty.storeID && $0.isOperational }) {
            specialty = SpecialtyPlan()
            if let store = defaultSpecialtyStore { specialty.select(store) }
        }
        specialtyForecasts = specialty.forecasts(in: game)
        if !game.stores.contains(where: { $0.id == afterService.storeID && $0.isOperational }),
           let store = game.stores.filter(\.isOperational).max(by: { $0.customers.count < $1.customers.count }) {
            afterService.select(store, in: game)
        }
        afterServiceForecast = afterService.forecast(in: game)
    }

    /// すでに専門を決めている店を優先し、なければ工房を置ける広さの店を選ぶ。
    private var defaultSpecialtyStore: Store? {
        let open = game.stores.filter(\.isOperational)
        return open.first { SpecialtyShop(purpose: ($0.pendingMarketPolicy ?? $0.marketPolicy).targetPurpose) != nil }
            ?? open.max { $0.plotIDs.count < $1.plotIDs.count }
    }

    /// 改装できる組み合わせのうち、収支の見込みがもっとも良いもの。
    private var defaultExpansion: ExpansionPlan {
        let options = game.stores.flatMap { store in
            store.type.expansions.compactMap { type -> (plan: ExpansionPlan, gain: Int)? in
                let stock = type.suggestedStock(expanding: store.type)
                return game.expansionForecast(storeID: store.id, to: type, stock: stock, hiresSalesperson: false)
                    .map { (ExpansionPlan(storeID: store.id, type: type, stock: stock), $0.expected.monthlyGain) }
            }
        }
        return options.max { $0.gain < $1.gain }?.plan
            ?? ExpansionPlan(storeID: game.stores.first(where: { !$0.type.expansions.isEmpty })?.id)
    }
}

private extension StoreType {
    /// 展示枠が増える改装先。
    var expansions: [StoreType] {
        Self.allCases.filter { $0.capacity > capacity && $0.buildCost > buildCost }
    }

    /// 試算の初期値。増えた展示枠の半分を埋める。
    func suggestedStock(expanding current: StoreType) -> Int {
        (current.capacity + capacity) / 2
    }
}

private struct StrategyCard: View {
    let art: String
    let title: String
    let summary: String
    let status: String
    let enabled: Bool

    var body: some View {
        let frame = RoundedRectangle(cornerRadius: 18)
        VStack(alignment: .leading, spacing: 0) {
            IllustratedBanner(asset: art).saturation(enabled ? 1 : 0.2)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.title3.weight(.heavy)).foregroundStyle(GameTheme.ink)
                Text(summary).font(.subheadline).foregroundStyle(GameTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Text(status).font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if enabled {
                        CapsuleLabel(text: "検討", color: GameTheme.go, icon: "magnifyingglass")
                    }
                }
            }.multilineTextAlignment(.leading).padding(14)
        }
        .background(GameTheme.panel)
        .clipShape(frame)
        .overlay(frame.strokeBorder(GameTheme.ink, lineWidth: 1.6))
        .background(frame.fill(GameTheme.panelLip).offset(y: 4))
        .padding(.bottom, 4)
        .contentShape(frame)
    }
}

private struct StrategyComparison: View {
    struct Option {
        let title: String
        let forecast: GrowthForecast?
        /// 見込みを出さない理由。候補がないとき以外に使う。
        var status: String?
        let detail: String?
        var unit = "台"
    }

    let options: [Option]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "4つの案を比べる", subtitle: "それぞれの「検討」で決めた条件を反映します")
            Grid(alignment: .trailing, horizontalSpacing: 6, verticalSpacing: 9) {
                GridRow(alignment: .top) {
                    Text("")
                    ForEach(options, id: \.title) { header($0) }
                }
                Divider()
                row("初期投資") { forecast, _ in forecast.investment.currency }
                row("在庫の積み増し") { forecast, _ in forecast.addedStockCost.currency }
                row("月にかかる費用") { forecast, _ in "+\(forecast.monthlyCostIncrease.currency)" }
                Divider()
                row("必要な追加販売") { forecast, unit in forecast.requiredSales.map { "月\($0)\(unit)" } ?? "—" }
                row("予想の追加販売") { forecast, unit in "月\(forecast.salesRange)\(unit)" }
                row("月の収支", tint: { $0.expected.monthlyGain < 0 ? GameTheme.danger : profitInk }) { forecast, _ in
                    forecast.expected.monthlyGain.signedCurrency
                }
                row("回収期間") { forecast, _ in forecast.expected.paybackText }
            }
            Text("収支と回収期間は標準の見込みです。在庫の代金は販売で戻るため、回収期間には含めていません。専門店は認定を受けた後、固定客は3年目の姿です。件数には持ち込み改造や車検を含みます。")
                .font(.caption).foregroundStyle(.secondary)
        }.gameCard(padding: 14)
    }

    private func header(_ option: Option) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(option.title).font(.subheadline.weight(.heavy)).foregroundStyle(GameTheme.navy)
            Text(option.status ?? (option.forecast == nil ? nil : option.detail) ?? "候補なし").font(.caption2).foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing).lineLimit(4).minimumScaleFactor(0.8)
        }
    }

    private func row(
        _ title: String,
        tint: @escaping (GrowthForecast) -> Color = { _ in GameTheme.ink },
        value: @escaping (GrowthForecast, String) -> String
    ) -> some View {
        GridRow {
            Text(title).font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
                .gridColumnAlignment(.leading)
            ForEach(options, id: \.title) { option in
                Text(option.forecast.map { value($0, option.unit) } ?? "—").font(.caption.weight(.heavy).monospacedDigit())
                    .foregroundStyle(option.forecast.map(tint) ?? .secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }
}

// MARK: - 出店の検討

private struct OpeningStudy: View {
    @EnvironmentObject private var game: GameEngine
    @Binding var plan: OpeningPlan
    @Binding var candidates: [GameEngine.OpeningCandidate]
    @State private var building: LandPlot?

    private var addsOversight: Bool {
        !plan.manages && game.stores.contains { $0.manager == nil }
    }

    var body: some View {
        let selected = candidates.first { $0.plot.district == plan.district }
        ReportPaper {
            DetailCover(art: "PressTown", caption: selected.map { "\($0.plot.district.name) \($0.plot.localNumber)番区画" } ?? "出店候補") {
                DetailScore("初期投資", selected?.forecast.investment.currency ?? "—")
                DetailScore("追加販売", selected.map { "月\($0.forecast.salesRange)台" } ?? "—")
                DetailScore("回収期間", selected?.forecast.expected.paybackText ?? "—", highlight: true)
            }
            VStack(alignment: .leading, spacing: 11) {
                SectionTitle(title: "どの地区に出すか", subtitle: "地区ごとに、採算の良い空き区画を1つ選んでいます")
                ForEach(candidates) { candidate in
                    districtRow(candidate, selected: candidate.plot.district == plan.district)
                }
                if candidates.isEmpty {
                    Text("この広さで出店できる空き区画がありません。").font(.subheadline.bold())
                }
                Text("ほかの区画は、地図で選んで検討できます。").font(.caption).foregroundStyle(.secondary)
            }.gameCard(padding: 14)
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "計画の条件")
                Picker("店舗の広さ", selection: $plan.type) {
                    ForEach(StorePlans.types) { Text("\($0.name) \($0.capacity)台").tag($0) }
                }.pickerStyle(.segmented)
                Picker("土地", selection: $plan.mode) {
                    Text("借地").tag(AcquisitionMode.lease)
                    Text("購入").tag(AcquisitionMode.purchase)
                }.pickerStyle(.segmented)
                StockSlider(stock: $plan.stock, range: 1...plan.type.capacity)
                Text("新しい店は、広告を出さない初めの設定で試算します。仕入れ担当も雇うなら、その月給が別にかかります。")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SalespersonToggle(isOn: $plan.hires)
                Toggle(isOn: $plan.manages) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("店長を1名採用する").font(.subheadline.bold())
                        Text("今週の求人で統率がもっとも高い人の、手当込みの月給で試算します。残った時間は接客も手伝います")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.tint(GameTheme.teal)
                if addsOversight {
                    Label("店長を置かないと、見回りであなたの工数が週\(GameEngine.oversightEffortPerStore)減ります。",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.bold()).foregroundStyle(GameTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.gameCard(padding: 14)
            if let selected {
                GrowthForecastCard(forecast: selected.forecast, stock: plan.stock)
                Button { building = selected.plot } label: {
                    Label("この区画の出店計画へ", systemImage: "hammer.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.gamePrimary).controlSize(.large).tint(GameTheme.go)
            }
        }
        .navigationTitle("出店の検討")
        .onChange(of: plan) { old, new in
            var moved = old
            moved.district = new.district
            guard moved != new else { return }
            plan.stock = min(new.stock, new.type.capacity)
            candidates = plan.candidates(in: game)
        }
        .sheet(item: $building) { BuildStoreView(plot: $0, type: plan.type, mode: plan.mode) }
    }

    private func districtRow(_ candidate: GameEngine.OpeningCandidate, selected: Bool) -> some View {
        let gain = candidate.forecast.expected.monthlyGain
        let hasStore = game.stores.contains { game.plot(id: $0.plotID)?.district == candidate.plot.district }
        return Button { plan.district = candidate.plot.district } label: {
            HStack(spacing: 10) {
                Image(systemName: candidate.plot.district.symbol).foregroundStyle(candidate.plot.district.color).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.plot.district.name).font(.subheadline.weight(.heavy))
                    Text("\(candidate.forecast.investment.currency)\(hasStore ? "・自社の店と客を分け合います" : "")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("月の収支").font(.caption2).foregroundStyle(.secondary)
                    Text(gain.signedCurrency).font(.subheadline.weight(.heavy).monospacedDigit())
                        .foregroundStyle(gain < 0 ? GameTheme.danger : profitInk)
                }
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? GameTheme.teal : .gray)
            }
            .multilineTextAlignment(.leading).padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.gamePress)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - 大型化の検討

private struct ExpansionStudy: View {
    @EnvironmentObject private var game: GameEngine
    @Binding var plan: ExpansionPlan
    @State private var confirming = false
    @State private var message: String?

    var body: some View {
        let store = game.stores.first { $0.id == plan.storeID }
        let quote = store.flatMap { store in plan.type.flatMap { game.renovationQuote(for: store.id, to: $0) } }
        let forecast = store.flatMap { store in
            plan.type.flatMap { game.expansionForecast(storeID: store.id, to: $0, stock: plan.stock, hiresSalesperson: plan.hires) }
        }
        ReportPaper {
            DetailCover(art: plan.type?.storefront ?? store?.type.storefront ?? "ShopRoadside", caption: store?.name ?? "改装候補") {
                DetailScore("初期投資", forecast?.investment.currency ?? "—")
                DetailScore("追加販売", forecast.map { "月\($0.salesRange)台" } ?? "—")
                DetailScore("回収期間", forecast?.expected.paybackText ?? "—", highlight: true)
            }
            if game.stores.count > 1 {
                VStack(alignment: .leading, spacing: 11) {
                    SectionTitle(title: "どの店を大きくするか")
                    ForEach(game.stores) { item in
                        Button { select(item) } label: {
                            StoreChoiceRow(
                                art: item.type.storefront, title: item.name,
                                detail: "\(item.type.name)・展示\(game.displayedStock(of: item))/\(item.type.capacity)台",
                                note: nil, selected: item.id == plan.storeID
                            )
                        }.buttonStyle(.gamePress)
                    }
                }.gameCard(padding: 14)
            }
            if let store {
                VStack(alignment: .leading, spacing: 11) {
                    SectionTitle(title: "どこまで大きくするか", subtitle: "今は\(store.type.name)（展示\(store.type.capacity)台）です")
                    if store.type.expansions.isEmpty {
                        Text("この店はもう最大の広さです。").font(.subheadline.bold())
                    }
                    ForEach(store.type.expansions) { type in
                        let option = game.renovationQuote(for: store.id, to: type)
                        Button { select(type, of: store) } label: {
                            StoreChoiceRow(
                                art: type.storefront, title: type.name,
                                detail: "展示\(type.capacity)台・" + (option.map { $0.obstacle?.message ?? "\($0.cost.currency)・工期\($0.weeks)週間" } ?? "—"),
                                note: option.flatMap(landNote), selected: type == plan.type
                            )
                        }
                        .buttonStyle(.gamePress)
                        .disabled(option == nil || option?.obstacle != nil)
                        .opacity(option?.obstacle == nil ? 1 : 0.55)
                    }
                }.gameCard(padding: 14)
            } else {
                IllustratedNote(art: "ShopBuilding", title: "改装できる店舗がありません", notes: ["開店すると店を大きくできます。"])
            }
            if let forecast, let type = plan.type, let store, let quote {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "計画の条件", subtitle: "広げた展示枠は、在庫で埋めるほど集客につながります")
                    StockSlider(stock: $plan.stock, range: store.type.capacity...type.capacity)
                    SalespersonToggle(isOn: $plan.hires)
                }.gameCard(padding: 14)
                if forecast.stockOnlySales >= 0.5 {
                    AnalystNote(text: "今の広さのままでも、\(store.type.capacity)台まで並べれば月に\(String(format: "%.1f", forecast.stockOnlySales))台ほど販売が増える見込みです。下の試算は、それを上回る分だけを改装の効果として数えています。")
                }
                GrowthForecastCard(forecast: forecast, stock: plan.stock)
                Button { confirming = true } label: {
                    Label("改装を始める（\(quote.cost.currency)）", systemImage: "hammer.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.gamePrimary).controlSize(.large).tint(GameTheme.go)
                .disabled(game.cash < quote.cost)
                if game.cash < quote.cost {
                    Label("資金が\((quote.cost - game.cash).currency)足りません。融資は「財務と資金繰り」で申し込めます。",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.bold()).foregroundStyle(GameTheme.danger)
                }
            }
        }
        .navigationTitle("大型化の検討")
        .confirmationDialog("改装を始めますか？", isPresented: $confirming, titleVisibility: .visible) {
            if let store, let quote {
                Button("\(quote.cost.currency)で着工する") {
                    message = game.renovateStore(store.id, to: quote.type)
                        ? "\(store.name)の改装を始めました。\(quote.weeks)週間後に\(quote.type.name)になります。工事中も営業を続けます。"
                        : "改装を始められませんでした。資金と隣の区画を確認してください。"
                }
            }
            Button("やめる", role: .cancel) {}
        } message: {
            if let quote { Text("月の固定費は\(quote.monthlyCostIncrease.currency)増えます。") }
        }
        .alert("店舗改装", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private func landNote(_ quote: RenovationQuote) -> String? {
        quote.obstacle == nil && !quote.addedPlots.isEmpty ? "隣の\(quote.addedPlots.count)区画の取得と解体を含みます" : nil
    }

    private func select(_ store: Store) {
        plan.storeID = store.id
        plan.type = nil
        if let type = store.type.expansions.first(where: { game.renovationQuote(for: store.id, to: $0)?.obstacle == nil }) {
            select(type, of: store)
        }
    }

    private func select(_ type: StoreType, of store: Store) {
        plan.type = type
        plan.stock = type.suggestedStock(expanding: store.type)
    }

}

// MARK: - 共通の部品

/// 検討する店や改装先を選ぶ行。
struct StoreChoiceRow: View {
    let art: String
    let title: String
    let detail: String
    let note: String?
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(decorative: art).resizable().scaledToFill()
                .frame(width: 82, height: 62).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.heavy))
                Text(detail).font(.caption.bold()).foregroundStyle(.secondary)
                if let note { Text(note).font(.caption2).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 4)
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? GameTheme.teal : .gray)
        }
        .multilineTextAlignment(.leading).contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct StockSlider: View {
    var title = "店頭に並べる台数"
    @Binding var stock: Int
    let range: ClosedRange<Int>

    var body: some View {
        VStack(spacing: 1) {
            HStack {
                Text(title)
                Spacer()
                Text("\(stock)台").foregroundStyle(GameTheme.navy).monospacedDigit()
            }.font(.subheadline.bold())
            Slider(value: Binding(get: { Double(stock) }, set: { stock = Int($0.rounded()) }),
                   in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
                .tint(GameTheme.teal).accessibilityLabel(title).accessibilityValue("\(stock)台")
        }
    }
}

private struct SalespersonToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text("販売担当を1名増やす").font(.subheadline.bold())
                Text("求人候補の平均的な月給と接客数で試算します").font(.caption).foregroundStyle(.secondary)
            }
        }.tint(GameTheme.teal)
    }
}

struct GrowthForecastCard: View {
    @EnvironmentObject private var game: GameEngine
    let forecast: GrowthForecast
    let stock: Int
    /// 専門店の試算なら、販売に加えて持ち込み改造の内訳も見せる。
    var specialty: SpecialtyForecast? = nil

    private var unit: String { specialty == nil ? "台" : "件" }

    var body: some View {
        if let specialty, specialty.isInPlace {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "今の体制の見通し", subtitle: "今の方針と人員、在庫を続けた1か月の姿です")
                SpecialtyStageTable(forecast: specialty)
                Text("件数は、地区の需要と店の体制から計算しています。整備担当か改装車を増やすと、増えた分の収支を試算できます。")
                    .font(.caption).foregroundStyle(.secondary)
            }.gameCard(padding: 14)
        } else {
            investmentCard
        }
    }

    private var investmentCard: some View {
        let cash = game.cash - forecast.investment
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "投資の見通し", subtitle: specialty == nil
                         ? "工期\(forecast.weeks)週間。\(stock)台の計画で、ふだんは\(forecast.expectedStock)台並ぶ見込みです"
                         : "下の表は認定を受けた後の姿です。改装車\(stock)台の計画で、ふだんは\(forecast.expectedStock)台並ぶ見込みです")
            HStack(alignment: .top) {
                MetricView(title: "初期投資", value: forecast.investment.currency)
                MetricView(title: "投資後の現金", value: cash.currency, tint: cash < 0 ? GameTheme.danger : GameTheme.ink)
            }
            HStack(alignment: .top) {
                MetricView(title: "在庫の積み増し", value: forecast.addedStockCost.currency, detail: "\(forecast.addedStock)台分")
                MetricView(title: "仕入れ後の現金", value: (cash - forecast.addedStockCost).currency,
                           tint: cash < forecast.addedStockCost ? GameTheme.danger : GameTheme.ink)
            }
            if cash < forecast.addedStockCost {
                Label("手元の現金だけでは\(stock)台をそろえられません。売りながら増やすか、融資を検討しましょう。",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.bold()).foregroundStyle(GameTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack(alignment: .top) {
                MetricView(title: "月にかかる費用", value: "+\(forecast.monthlyCostIncrease.currency)", detail: "売れた台数によらない分")
                MetricView(title: specialty == nil ? "必要な追加販売" : "必要な改造・販売",
                           value: forecast.requiredSales.map { "月\($0)\(unit)" } ?? "—", detail: "増える費用をまかなう\(unit)数")
            }
            if let specialty {
                SpecialtyStageTable(forecast: specialty)
            } else {
                HStack(alignment: .top) {
                    MetricView(title: "全店の来店", value: String(format: "週%.1f → %.1f人", forecast.weeklyVisitorsBefore, forecast.weeklyVisitorsAfter),
                               detail: forecast.stockOnlySales >= 0.5 ? "今の広さで満車の場合との比較" : nil)
                    MetricView(title: "予想の追加販売", value: "月\(forecast.salesRange)台")
                }
            }
            Text(forecast.costBreakdown).font(.caption).foregroundStyle(.secondary)
            Divider()
            ScenarioTable(forecast: forecast, title: specialty == nil ? "追加販売" : "増える件数", unit: unit)
            if forecast.lacksSalesCapacity {
                Label(specialty == nil
                      ? "接客の人手が足りず、来店した客の一部を逃す見込みです。販売担当を増やしましょう。"
                      : "整備の人手が足りず、持ち込みの一部を断る見込みです。整備担当を増やすと受けられます。",
                      systemImage: "person.fill.badge.plus")
                    .font(.caption.bold()).foregroundStyle(GameTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(assumptions).font(.caption).foregroundStyle(.secondary)
        }.gameCard(padding: 14)
    }

    private var assumptions: String {
        if specialty != nil {
            return "持ち込みの件数と代金は、地区の需要と店の体制から計算しています。誤差は±\(Int((forecast.errorRate * 100).rounded()))%です。流行は半年ほどで終わるので、件数と値段の上がり下がりは含めていません。一般の客が減って売れ残る車は、業者オークションへ出すときの損を費用に入れています。"
        }
        let gross = "1台の粗利は\(forecast.usesRecordedGross ? "直近12週の実績" : "今の在庫の見込み")から\(forecast.grossPerCar.currency)。"
        let error = "販売の誤差は±\(Int((forecast.errorRate * 100).rounded()))%です。"
        return gross + error + "並ぶ台数、売れ残りの損、クレーム費は、自社の実績に目安を混ぜて見込んでいます。"
    }
}

/// 専門店の1か月の姿を、認定を受けるまでと受けた後で並べる。
private struct SpecialtyStageTable: View {
    let forecast: SpecialtyForecast

    var body: some View {
        // 認定済みなら、今の姿だけを見せる。
        let isCertified = forecast.weeksToCertification == 0
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    Text("").frame(maxWidth: .infinity).gridColumnAlignment(.leading)
                    if !isCertified { Text("認定まで") }
                    Text(forecast.isInPlace ? "今の見込み" : "認定後")
                }.font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
                row("持ち込み改造", isCertified) { Text(String(format: "月%.1f件", $0.monthlyOrders)) }
                row("改装車の販売", isCertified) { Text(String(format: "月%.1f台", $0.monthlySales)) }
                if !forecast.isInPlace {
                    row("月の収支", isCertified) {
                        Text($0.monthlyGain.signedCurrency).foregroundStyle($0.monthlyGain < 0 ? GameTheme.danger : profitInk)
                    }
                }
            }
            Text("粗利は、持ち込み1件が\(forecast.orderGross.currency)、改装車1台が\(forecast.saleGross.currency)の見込みです。"
                 + (isCertified ? "" : forecast.weeksToCertification.map { "認定までは約\($0)週かかります。" } ?? "認定には2年以上かかります。"))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if forecast.lostMonthlyGross > 0 {
                Text("方針を変えると普通の車を探す客が減り、店頭の販売が\(String(format: "月%.1f台", forecast.lostMonthlySales))、粗利が約\(forecast.lostMonthlyGross.currency)減ります。月の収支から差し引いています。")
                    .font(.caption.bold()).foregroundStyle(GameTheme.navy)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ title: String, _ isCertified: Bool, value: (SpecialtyForecast.Stage) -> some View) -> some View {
        GridRow {
            Text(title).font(.subheadline.bold())
            if !isCertified { value(forecast.beforeCertification) }
            value(forecast.afterCertification)
        }.font(.subheadline.weight(.heavy).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
    }
}

/// 悲観・標準・楽観の3通りの見込み。
struct ScenarioTable: View {
    let forecast: GrowthForecast
    let title: String
    let unit: String

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 8) {
            GridRow {
                Text("").frame(maxWidth: .infinity).gridColumnAlignment(.leading)
                Text(title)
                Text("月の収支")
                Text("回収期間")
            }.font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
            row("悲観", forecast.pessimistic)
            row("標準", forecast.expected)
            row("楽観", forecast.optimistic)
        }
    }

    private func row(_ title: String, _ result: GrowthForecast.Scenario) -> some View {
        GridRow {
            Text(title).font(.subheadline.bold())
            Text(String(format: "月%.1f", result.addedSales) + unit)
            Text(result.monthlyGain.signedCurrency).foregroundStyle(result.monthlyGain < 0 ? GameTheme.danger : profitInk)
            Text(result.paybackText)
        }.font(.subheadline.weight(.heavy).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
    }
}

extension GrowthForecast {
    /// 毎月の費用の内訳。歩合とクレーム費は、予想どおりに売れたときの額。
    var costBreakdown: String { costBreakdown(premises: "家賃と維持費") }

    /// 固定客の試算のように、維持費の中身が違う計画では、名前を変えて見せる。
    func costBreakdown(premises: String) -> String {
        let items: [(name: String, amount: Int)] = [
            (premises, premisesCost), ("給与", payroll), ("広告", advertising), ("利息", interest),
            ("売れ残りの損", consignmentLoss), ("歩合", Int(commission.rounded())), ("クレーム費", Int(claims.rounded()))
        ]
        let shown = items.filter { $0.amount != 0 }
        return shown.isEmpty ? "増える費用はありません。" : "月の費用の内訳：" + shown.map { "\($0.name) \($0.amount.currency)" }.joined(separator: "、")
    }

    var salesRange: String {
        let low = Int(pessimistic.addedSales.rounded())
        let high = Int(optimistic.addedSales.rounded())
        return low == high ? "\(low)" : "\(low)〜\(high)"
    }
}

extension GrowthForecast.Scenario {
    var paybackText: String {
        guard let paybackMonths else { return "回収困難" }
        guard paybackMonths > 0 else { return "投資なし" }
        guard paybackMonths > 12 else { return "\(paybackMonths)か月" }
        return paybackMonths > 120 ? "10年超" : String(format: "%.1f年", Double(paybackMonths) / 12)
    }
}

extension Int {
    var signedCurrency: String { self > 0 ? "+\(currency)" : currency }
}
