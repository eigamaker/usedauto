import SwiftUI

// MARK: - 専門店の検討

/// 検討中の専門店計画。
struct SpecialtyPlan: Hashable {
    var storeID: UUID?
    var shop: SpecialtyShop?
    var stock = 3
    var technicians = 1

    /// 店が変わったら、いまいる整備担当より少ない人数にはしない。
    @MainActor mutating func select(_ store: Store) {
        storeID = store.id
        shop = nil
        stock = 3
        technicians = max(1, store.technicianCount)
    }

    /// 選べる専門店の試算を出す。未選択なら店の方針に合うもの、なければ認定に手が届くうちで収支の良いものを選ぶ。
    @MainActor mutating func forecasts(in game: GameEngine) -> [SpecialtyShop: SpecialtyForecast] {
        guard let store = game.stores.first(where: { $0.id == storeID }) else { return [:] }
        technicians = max(technicians, store.technicianCount)
        // 認定済みの店は、今の姿から始める。並べている改装車の台数も合わせる。
        if shop == nil, let current = game.activeSpecialty(of: store)?.shop {
            shop = current
            let displayed = store.inventory.reduce(0) {
                current.productKinds.contains(game.marketProductKind(for: $1)) && !$1.isInWorkshop && !$1.isReserved ? $0 + $1.count : $0
            }
            stock = min(10, max(1, displayed))
        }
        let found = Dictionary(uniqueKeysWithValues: SpecialtyShop.allCases.compactMap { shop in
            game.specialtyForecast(storeID: store.id, shop: shop, stock: stock, technicians: technicians).map { (shop, $0) }
        })
        if shop.flatMap({ found[$0] }) == nil {
            let current = SpecialtyShop(purpose: (store.pendingMarketPolicy ?? store.marketPolicy).targetPurpose)
            shop = current.flatMap { found[$0] == nil ? nil : $0 }
                ?? found.max {
                    ($0.value.weeksToCertification == nil ? 0 : 1, $0.value.growth.expected.monthlyGain)
                        < ($1.value.weeksToCertification == nil ? 0 : 1, $1.value.growth.expected.monthlyGain)
                }?.key
        }
        return found
    }
}

private extension Store {
    var technicianCount: Int { employees.filter { $0.assignment == .service }.count }
}

/// 店舗側から直接開くときの入り口。
struct SpecialtyStudyPage: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    @State private var plan = SpecialtyPlan()
    @State private var forecasts: [SpecialtyShop: SpecialtyForecast] = [:]

    var body: some View {
        SpecialtyStudy(plan: $plan, forecasts: $forecasts)
            .onAppear {
                if plan.storeID == nil { plan.select(store) }
                forecasts = plan.forecasts(in: game)
            }
    }
}

struct SpecialtyStudy: View {
    @EnvironmentObject private var game: GameEngine
    @Binding var plan: SpecialtyPlan
    @Binding var forecasts: [SpecialtyShop: SpecialtyForecast]

    var body: some View {
        let store = game.stores.first { $0.id == plan.storeID }
        let forecast = plan.shop.flatMap { forecasts[$0] }
        ReportPaper {
            DetailCover(art: "DetailGarage", caption: store.map { forecast?.weeksToCertification == 0 ? "\($0.name)は\(plan.shop?.name ?? "専門店")" : "\($0.name)を\(plan.shop?.name ?? "専門店")へ" } ?? "専門店の候補") {
                DetailScore("初期投資", forecast?.growth.investment.currency ?? "—")
                if let forecast, forecast.isInPlace {
                    DetailScore("持ち込み改造", String(format: "月%.1f件", forecast.afterCertification.monthlyOrders), highlight: true)
                } else {
                    DetailScore("認定後の月収支", forecast?.growth.expected.monthlyGain.signedCurrency ?? "—", highlight: true)
                }
                DetailScore("認定まで", forecast?.certificationText ?? "—")
            }
            if game.stores.count > 1 {
                VStack(alignment: .leading, spacing: 11) {
                    SectionTitle(title: "どの店を専門店にするか")
                    ForEach(game.stores.filter(\.isOperational)) { item in
                        Button { plan.select(item) } label: {
                            StoreChoiceRow(
                                art: item.type.storefront, title: item.name,
                                detail: "\(item.type.name)・看板は\(item.marketPolicy.signboard.name)",
                                note: game.activeSpecialty(of: item).map { "\($0.shop.name) 認定Lv.\($0.tier)" },
                                selected: item.id == plan.storeID
                            )
                        }.buttonStyle(.gamePress)
                    }
                }.gameCard(padding: 14)
            }
            if let store {
                VStack(alignment: .leading, spacing: 11) {
                    SectionTitle(title: "何を専門にするか", subtitle: "地区の需要と、改装1件の粗利から試算しています")
                    ForEach(SpecialtyShop.allCases) { shop in
                        shopRow(shop, forecast: forecasts[shop], store: store)
                    }
                }.gameCard(padding: 14)
                if let shop = plan.shop {
                    let progress = game.specialtyProgress(for: store, shop: shop)
                    AnalystNote(text: advice(progress, store: store))
                    SpecialtyProgressCard(store: store, progress: progress)
                }
            } else {
                IllustratedNote(art: "ShopBuilding", title: "専門店にできる店舗がありません", notes: ["開店すると専門を選べます。"])
            }
            if let store, let forecast {
                let current = store.technicianCount
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "計画の条件")
                    StockSlider(title: "店頭に並べる改装車", stock: $plan.stock, range: 1...10)
                    Stepper(value: $plan.technicians, in: max(1, current)...max(3, current)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("整備担当 \(plan.technicians)名").font(.subheadline.bold())
                            Text(current == 0 ? "今はいません。今週の求人で腕のもっとも良い人の月給で試算します" : "今は\(current)名です。1名増やすほど受けられる改造が増えます")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.gameCard(padding: 14)
                GrowthForecastCard(forecast: forecast.growth, stock: plan.stock, specialty: forecast)
            }
            CertificationLevels(shop: plan.shop)
        }
        .navigationTitle("専門店の検討")
        .onChange(of: plan) { old, new in
            var settled = old
            settled.shop = new.shop
            // 専門だけを選び直したときは、試算済みの結果をそのまま使う。
            guard settled != new || new.shop == nil else { return }
            forecasts = plan.forecasts(in: game)
        }
        .onChange(of: game.stores) { forecasts = plan.forecasts(in: game) }
    }

    private func shopRow(_ shop: SpecialtyShop, forecast: SpecialtyForecast?, store: Store) -> some View {
        let gain = forecast?.growth.expected.monthlyGain ?? 0
        let selected = shop == plan.shop
        return Button { plan.shop = shop } label: {
            HStack(spacing: 10) {
                Image(systemName: shop.icon).foregroundStyle(GameTheme.hudTop).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(shop.name).font(.subheadline.weight(.heavy))
                    Text(forecast.map { "改装1件の粗利 \($0.orderGross.currency)\n\($0.weeksToCertification == 0 ? "認定済み" : "認定まで\($0.certificationText)")" }
                         ?? "\(shop.facility.name)は、標準店以上の広さが必要です")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if let forecast {
                    if forecast.isInPlace {
                        Text("実行中").font(.subheadline.weight(.heavy)).foregroundStyle(GameTheme.teal)
                    } else {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("認定後の月収支").font(.caption2).foregroundStyle(.secondary)
                            Text(gain.signedCurrency).font(.subheadline.weight(.heavy).monospacedDigit())
                                .foregroundStyle(gain < 0 ? GameTheme.danger : profitInk)
                        }
                    }
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? GameTheme.teal : .gray)
                }
            }
            .multilineTextAlignment(.leading).padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.gamePress)
        .disabled(forecast == nil).opacity(forecast == nil ? 0.55 : 1)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func advice(_ progress: SpecialtyProgress, store: Store) -> String {
        if progress.isPaused { return "認定は受けていますが、条件が欠けて効果が止まっています。下の点線の丸が付いた条件をそろえると再開します。" }
        if progress.isCertified {
            return progress.tier < 3
                ? "認定Lv.\(progress.tier)です。知名度が\(progress.tier == 1 ? 60 : 80)に届くと次の段階へ進み、指名客と持ち込みがさらに増えます。"
                : "最高の認定Lv.3です。看板と設備、整備担当を保てば、遠方からの指名客が続きます。"
        }
        switch progress.next?.kind {
        case .policy:
            return "まず看板を合わせましょう。切り替えてから2週間は来店が減り、ほかの用途の客も少し離れます。"
        case .projects where progress.shop == .classic:
            return "まず在庫の車をリストアで仕上げましょう。技術が\(SpecialtyShop.classicOrderExpertise)に届くと、旧車の持ち込みが届き始めます。"
        case .projects, .sales:
            return store.facilities.contains(progress.shop.facility)
                ? "設備はそろっています。持ち込み改造を受けながら、改装車を店頭に並べて販売実績を作りましょう。"
                : "工房を買うのはまだ早い段階です。在庫の車を外注で改装して売り、手応えを確かめてから設備を入れましょう。"
        case .classicStock:
            return "希少旧車を探しましょう。オークションに出る台数は少なく、1台ごとの仕入れ値も高めです。"
        case .technician, .facility:
            return "実績ができました。整備担当と\(progress.shop.facility.name)をそろえると、持ち込みの依頼が毎週届き始めます。"
        case .expertise:
            return "技術は改装を仕上げるほど伸びます。自社で仕上げれば、外注の2倍の速さで身につきます。"
        case .recognition:
            return "残るは知名度です。専門の車を売り、口コミと広告で名前を広めましょう。"
        case nil:
            return "条件がそろいました。次の週に認定を受けられます。"
        }
    }
}

private extension SpecialtyForecast {
    var certificationText: String {
        guard let weeksToCertification else { return "2年以上" }
        return weeksToCertification == 0 ? "済み" : "約\(weeksToCertification)週"
    }
}

/// 認定Lv.ごとの効果。
private struct CertificationLevels: View {
    let shop: SpecialtyShop?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "認定で変わること", subtitle: "知名度が上がるほど、遠方の客に選ばれます")
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 9) {
                GridRow {
                    Text("").frame(maxWidth: .infinity).gridColumnAlignment(.leading)
                    ForEach(1...3, id: \.self) { Text("Lv.\($0)") }
                }.font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
                row("必要な知名度") { ["40", "60", "80"][$0 - 1] }
                row("地区外の指名客") { "週\($0)組" }
                row("持ち込み改造の依頼") { "\($0 + 1)倍" }
                row("専門の車の成約率") { "+\(Int(((shop ?? .outdoor).closeBonus(tier: $0) * 100).rounded()))pt" }
            }
            Text("認定後も、方針・整備担当・設備のどれかを欠くと効果は止まります。そろえ直せば再開します。")
                .font(.caption).foregroundStyle(.secondary)
        }.gameCard(padding: 14)
    }

    private func row(_ title: String, value: @escaping (Int) -> String) -> some View {
        GridRow {
            Text(title).font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
            ForEach(1...3, id: \.self) { Text(value($0)).font(.subheadline.weight(.heavy).monospacedDigit()) }
        }.lineLimit(1).minimumScaleFactor(0.7)
    }
}

// MARK: - 認定の進み具合

/// 認定の条件を取り組む順に並べ、その場で進められるものにはボタンを添える。
struct SpecialtyProgressCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let progress: SpecialtyProgress
    @State private var confirming: SpecialtyRequirement.Kind?
    @State private var message: String?

    private var shop: SpecialtyShop { progress.shop }

    var body: some View {
        // 認定後は、保ち続ける条件と知名度だけを見せる。
        let requirements = progress.isCertified
            ? progress.requirements.filter { [.policy, .technician, .facility].contains($0.kind) }
            : progress.requirements
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                SectionTitle(title: shop.name, subtitle: progress.isCertified ? "認定を保つ条件" : "認定の条件")
                Spacer(minLength: 6)
                CapsuleLabel(text: status, color: statusColor, icon: progress.tier > 0 ? "checkmark.seal.fill" : nil)
            }
            ForEach(requirements) { row($0) }
            if progress.isCertified {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("知名度").font(.subheadline.bold())
                        Spacer()
                        Text("\(progress.recognition)/100").font(.subheadline.weight(.heavy).monospacedDigit())
                    }
                    ProgressView(value: Double(progress.recognition), total: 100).tint(GameTheme.teal)
                    Text(progress.tier == 3 ? "80以上を保つと、Lv.3が続きます" : "60でLv.2、80でLv.3になります").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .gameCard(padding: 14)
        .confirmationDialog(confirmTitle, isPresented: Binding(
            get: { confirming != nil }, set: { if !$0 { confirming = nil } }
        ), titleVisibility: .visible, presenting: confirming) { kind in
            if kind == .policy {
                Button("次の週から切り替える") { game.focusStore(store.id, on: shop) }
            } else {
                Button("\(shop.facility.installationCost.currency)で設置する") {
                    message = game.installFacility(shop.facility, at: store.id)
                        ? "\(store.name)に\(shop.facility.name)を設置しました。\(ordersStart)"
                        : "設置できませんでした。資金を確認してください。"
                }
            }
            Button("やめる", role: .cancel) {}
        } message: { kind in
            Text(confirmMessage(kind))
        }
        .alert("設備の設置", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var status: String {
        if progress.isPaused { return "認定休止中" }
        return progress.isCertified ? "認定Lv.\(progress.tier)" : "条件 \(progress.metCount)/\(progress.requirements.count)"
    }

    private var statusColor: Color {
        if progress.isPaused { return GameTheme.danger }
        return progress.isCertified ? GameTheme.teal : GameTheme.navy
    }

    private func row(_ item: SpecialtyRequirement) -> some View {
        // 認定の条件は満たしていても、狙う用途が違って持ち込みの依頼だけ届かないことがある。
        let lacksOrders = item.kind == .policy && item.isMet && !game.receivesOrders(store.marketPolicy, for: shop)
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: item.isMet ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title3).foregroundStyle(item.isMet ? GameTheme.teal : GameTheme.orange)
                .accessibilityLabel(item.isMet ? "達成" : "未達成")
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title(item.kind)).font(.subheadline.bold())
                    Spacer(minLength: 4)
                    Text(value(item)).font(.subheadline.weight(.heavy).monospacedDigit())
                        .foregroundStyle(item.isMet ? GameTheme.teal : GameTheme.ink)
                }
                if !item.isMet {
                    if item.target > 1 {
                        ProgressView(value: Double(min(item.current, item.target)), total: Double(item.target)).tint(GameTheme.orange)
                    }
                    Text(hint(item.kind)).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if lacksOrders {
                    Text(game.isPreparing(shop, at: store) ? "次の週から、持ち込みの依頼が届く看板に変わります" : "持ち込みの依頼は、主なお客様が\(shop.orderPurposes.map { "「\($0.name)」" }.joined(separator: "か"))の店に届きます")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !item.isMet || lacksOrders { action(item.kind) }
        }
    }

    @ViewBuilder private func action(_ kind: SpecialtyRequirement.Kind) -> some View {
        switch kind {
        case .policy where !game.isPreparing(shop, at: store):
            Button("合わせる") { confirming = .policy }.buttonStyle(.gameSecondary).tint(GameTheme.hudTop).font(.caption.bold())
        case .facility where store.plotIDs.count >= shop.facility.minimumGridCells:
            Button("設置") { confirming = .facility }.buttonStyle(.gameSecondary).tint(GameTheme.hudTop).font(.caption.bold())
                .disabled(game.cash < shop.facility.installationCost)
        case .technician:
            link("採用", to: .team)
        case .projects:
            link("在庫へ", to: .inventory)
        case .classicStock:
            link("探す", to: .auction)
        default:
            EmptyView()
        }
    }

    private func link(_ title: String, to page: StorePanel) -> some View {
        NavigationLink(title) { StoreWorkspace(storeID: store.id, page: page) }
            .buttonStyle(.gameSecondary).tint(GameTheme.hudTop).font(.caption.bold())
    }

    private func title(_ kind: SpecialtyRequirement.Kind) -> String {
        switch kind {
        case .policy: "看板"
        case .projects: shop == .classic ? "リストアの実績" : "改装の実績"
        case .sales: "改装車の販売"
        case .classicStock: "希少旧車の在庫"
        case .technician: "整備担当"
        case .facility: shop.facility.name
        case .expertise: "専門の技術"
        case .recognition: "専門店としての知名度"
        }
    }

    private func value(_ item: SpecialtyRequirement) -> String {
        switch item.kind {
        case .policy: item.isMet ? "設定済み" : game.isPreparing(shop, at: store) ? "次の週から" : "合っていません"
        case .facility: item.isMet ? "設置済み" : shop.facility.installationCost.currency
        case .projects: "\(item.current)/\(item.target)件"
        case .sales, .classicStock: "\(item.current)/\(item.target)台"
        case .technician: item.isMet ? "\(item.current)名" : "不在"
        case .expertise, .recognition: "\(item.current)/\(item.target)"
        }
    }

    private func hint(_ kind: SpecialtyRequirement.Kind) -> String {
        switch kind {
        case .policy: "\(policyChange)ます"
        case .projects:
            shop == .classic ? "在庫の車をリストアで仕上げます。外注でも数えます" : "在庫の\(categoryNames)を改装します。外注でも数えます"
        case .sales: "仕上げた車を店頭で販売します"
        case .classicStock: "売り場に並べておくと数えます"
        case .technician: "自社で改装し、持ち込みの依頼を受ける担当です"
        case .facility:
            store.plotIDs.count >= shop.facility.minimumGridCells
                ? "月\(shop.facility.monthlyCost.currency)。\(ordersStart)"
                : "標準店以上の広さが必要です。先に店を大きくしましょう"
        case .expertise: "改装を仕上げるほど伸びます。自社なら外注の2倍です"
        case .recognition: "専門の車の販売・技術・口コミ・広告で上がります"
        }
    }

    private var ordersStart: String {
        shop == .classic
            ? "技術が\(SpecialtyShop.classicOrderExpertise)に届くと、持ち込みの依頼が届き始めます。"
            : "看板と整備担当がそろえば、次の週から持ち込みの依頼が届きます。"
    }

    private var policyChange: String {
        let next = game.focused(store.pendingMarketPolicy ?? store.marketPolicy, on: shop)
        return "看板を「\(next.signboard.name)」、主なお客様を「\(next.signboard.customerName(next.targetPurpose))」に変え"
    }

    private var categoryNames: String {
        game.specialtyCategories(for: shop).prefix(3).map(\.name).joined(separator: "・")
    }

    private var confirmTitle: String {
        confirming == .policy ? "\(store.name)の看板を変えますか？" : "\(shop.facility.name)を設置しますか？"
    }

    private func confirmMessage(_ kind: SpecialtyRequirement.Kind) -> String {
        if kind == .policy {
            return "\(policyChange)ます。切り替えから2週間は来店が減ります。"
        }
        let cost = "月の固定費は\(shop.facility.monthlyCost.currency)増えます。"
        let lacksRecord = progress.requirements.contains { [.projects, .sales].contains($0.kind) && !$0.isMet }
        return lacksRecord ? cost + "改装の実績がまだ足りません。外注で手応えを確かめてからでも遅くありません。" : cost
    }
}

/// 店舗詳細に出す、専門店としての現在地。
struct StoreSpecialtySection: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        let shown = shops.map { game.specialtyProgress(for: store, shop: $0) }
        VStack(spacing: 13) {
            ForEach(shown, id: \.shop) { SpecialtyProgressCard(store: store, progress: $0) }
            NavigationLink {
                SpecialtyStudyPage(store: store)
            } label: {
                DeskLink(
                    art: "DetailGarage",
                    title: shown.isEmpty ? "専門店をめざす" : "専門店の検討",
                    subtitle: shown.isEmpty ? "7種類の専門から、この店に合うものを選ぶ" : "ほかの専門と収支の見込みを比べる"
                )
            }.buttonStyle(.gamePress)
        }
    }

    /// 認定済みの専門と、いまの方針で目指している専門。
    private var shops: [SpecialtyShop] {
        let target = SpecialtyShop(purpose: (store.pendingMarketPolicy ?? store.marketPolicy).targetPurpose)
        return SpecialtyShop.allCases.filter {
            $0 == target || !store.certifiedSpecialties.isDisjoint(with: $0.productKinds)
        }
    }
}

// MARK: - 持ち込み改造

/// 店に届いた持ち込み改造。返事を待つ依頼と作業中の車を並べる。
struct CustomerOrdersCard: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID
    @State private var message: String?

    var body: some View {
        let orders = game.customizationOrders(for: storeID)
        if !orders.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "持ち込み改造", subtitle: orders.contains { $0.status == .pending }
                             ? "返事をしない依頼は、週が明けると他店へ流れます" : "整備担当が作業を進めています")
                ForEach(orders) { CustomerOrderRow(order: $0, message: $message) }
            }
            .gameCard(padding: 14)
            .alert("持ち込み改造", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: { Text(message ?? "") }
        }
    }
}

struct CustomerOrderRow: View {
    @EnvironmentObject private var game: GameEngine
    let order: CustomerCustomizationOrder
    @Binding var message: String?

    var body: some View {
        let productKind = MarketProductKind.resolve(
            productState: order.kind.productState ?? .stock,
            isRareClassic: VehicleCatalog.entry(id: order.modelID)?.isRareClassic == true
        )
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label("持ち込み：\(order.vehicleName)", systemImage: order.kind.icon)
                    .font(.caption.bold())
                Spacer()
                CapsuleLabel(
                    text: order.status == .active ? "作業中" : "受注待ち",
                    color: order.status == .active ? .purple : GameTheme.orange,
                    icon: order.status == .active ? "wrench.and.screwdriver.fill" : "person.crop.circle.badge.plus"
                )
            }
            SpecGrid([
                SpecCell("加工", order.kind.name),
                SpecCell("仕上げ", order.grade.name(for: productKind)),
                SpecCell("売上", order.quotedRevenue.currency),
                SpecCell("材料費", order.materialCost.currency),
                SpecCell("粗利", order.expectedGrossProfit.currency, tint: order.expectedGrossProfit < 0 ? GameTheme.danger : GameTheme.teal)
            ])
            if order.status == .active {
                HStack {
                    ProgressView(
                        value: Double(order.requiredWork - order.remainingWork),
                        total: Double(order.requiredWork)
                    )
                    .tint(.purple)
                    Text("残り\(order.remainingWork)工数").font(.caption2.bold())
                    Button("優先") {
                        game.setCustomizationOrderPriority(order.id, priority: min(3, order.priority + 1))
                    }
                    .font(.caption2.bold())
                    .buttonStyle(.gameSecondary)
                }
            } else {
                HStack {
                    Button("受注する") {
                        message = game.acceptCustomizationOrder(order.id)
                            ? "\(order.kind.name) \(order.grade.name(for: productKind))を受注し、材料を手配しました。"
                            : "材料費、担当者、対応ベイの空きを確認してください。"
                    }
                    .font(.caption2.bold())
                    .buttonStyle(.gamePrimary)
                    .tint(.purple)
                    Button("見送る", role: .destructive) {
                        game.declineCustomizationOrder(order.id)
                    }
                    .font(.caption2.bold())
                    .buttonStyle(.gameSecondary)
                }
            }
        }
        .padding(8)
        .background(Color.purple.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }
}
