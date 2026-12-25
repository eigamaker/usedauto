import SwiftUI
import Charts

private func assessmentRangeText(_ range: ClosedRange<Int>) -> String {
    range.lowerBound == range.upperBound
        ? "\(range.lowerBound)"
        : "\(range.lowerBound)〜\(range.upperBound)"
}

private func assessmentConditionText(_ estimate: VehicleConditionEstimate) -> String {
    "外装\(assessmentRangeText(estimate.exterior))・"
        + "内装\(assessmentRangeText(estimate.interior))・"
        + "機関\(estimate.mechanical.map(assessmentRangeText) ?? "不明")"
}

private func customerFacingRequirementText(_ lead: BuyerLead) -> String {
    var parts = [lead.minimumModelYear > 0 ? "\(lead.minimumModelYear)年式以降" : "年式不問"]
    if let grade = lead.desiredGrade {
        parts.append("\(grade.name(for: lead.desiredProductKind))以上")
    }
    return parts.joined(separator: "・")
}

private extension View {
    func storeNavigationBar() -> some View {
        toolbarBackground(GameTheme.hudBottom, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

enum StorePanel: String, Hashable {
    case sales = "店頭販売"
    case purchases = "車の買取"
    case inventory = "在庫・整備"
    case auction = "オークション"
    case team = "店員"
    case market = "市場"
    case finance = "経営"
    case details = "店舗詳細"

    static var initial: StorePanel? {
        let args = CommandLine.arguments
        if args.contains("-demo-team") { return .team }
        if args.contains("-demo-finance") { return .finance }
        if args.contains("-demo-catalog") { return .market }
        if args.contains("-demo-proposal") { return .sales }
        return nil
    }
}

struct StoreCommandCenterView: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dynamicTypeSize) private var textSize
    let storeID: UUID
    @State private var panel = StorePanel.initial
    @State private var showSettings = false

    var body: some View {
        if let store = game.stores.first(where: { $0.id == storeID }),
           let plot = game.plot(id: store.plotID) {
            VStack(spacing: 14) {
                StoreSceneHeader(store: store, plot: plot) { panel = .details }
                GuideInlineCard(showing: [.stockInventory, .sellCar, .hireStaff, .delegateWork])
                if store.isOperational {
                    if game.canSelectFoundingInventory(storeID: storeID) {
                        FoundingInventoryTutorialPanel(store: store, plot: plot)
                    }
                    operations(store)
                } else {
                    StoreConstructionPanel(store: store, plot: plot) { showSettings = true }
                }
            }
            .storeNavigationBar()
            .navigationDestination(item: $panel) { page in
                StoreWorkspace(storeID: storeID, page: page)
            }
            .sheet(isPresented: $showSettings) { StoreSettingsView(storeID: storeID) }
            .onAppear(perform: applyGuidePanelRequest)
            .onChange(of: game.guideStorePanelRequest) { _, _ in applyGuidePanelRequest() }
        }
    }

    private func operations(_ store: Store) -> some View {
        let buyers = game.buyerLeads(for: storeID).count
        let sellers = game.purchaseCases.filter { $0.storeID == storeID }.count
        let orders = game.customizationOrders(for: storeID).filter { $0.status == .pending }.count
        let incoming = game.incomingCount(for: storeID)
        let bids = game.bidReservations.filter { $0.storeID == storeID }.count
            + game.networkAuctionBidReservations.filter { $0.storeID == storeID }.count
        let open = max(0, store.type.capacity - store.inventoryCount - incoming - bids)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: textSize.isAccessibilitySize ? 1 : 2)
        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("今週の営業").font(.headline.weight(.heavy))
                Spacer()
                Text("\(game.month)月 第\(game.weekOfMonth)週")
                    .font(.subheadline.bold().monospacedDigit()).foregroundStyle(GameTheme.hudTop)
            }
            LazyVGrid(columns: columns, spacing: 11) {
                action("販売", "来店 \(buyers)組", .sales, "ActionSales")
                action("買取", "査定 \(sellers)件", .purchases, "ActionPurchase")
                action("在庫・整備", orders > 0 ? "持ち込み \(orders)件" : "\(store.inventoryCount) / \(store.type.capacity)台", .inventory, "ActionService")
                action("仕入れ", open > 0 ? "空き \(open)台" : "空きなし", .auction, "ActionAuction")
            }
            if !game.canSelectFoundingInventory(storeID: storeID) {
                suggestion(store, buyers: buyers, sellers: sellers, open: open)
            }
            StoreNewsLink()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: textSize.isAccessibilitySize ? 2 : 4)) {
                shortcut("店員", "person.3.fill") { panel = .team }
                shortcut("市場", "chart.pie.fill") { panel = .market }
                shortcut("経営", "chart.line.uptrend.xyaxis") { panel = .finance }
                shortcut("設定", "slider.horizontal.3") { showSettings = true }
            }
            .gameCard(padding: 7)
        }
        .foregroundStyle(GameTheme.ink)
    }

    private func action(_ title: String, _ detail: String, _ page: StorePanel, _ image: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 15)
        return Button { panel = page } label: {
            VStack(alignment: .leading, spacing: 9) {
                Text(title).font(.system(.headline, design: .rounded, weight: .black))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(detail).font(.caption.weight(.heavy))
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(GameTheme.navy, in: Capsule())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 10)
            .frame(minHeight: 83)
            .background {
                GeometryReader { proxy in
                    Image(decorative: image).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .trailing)
                        .overlay(LinearGradient(stops: [
                            .init(color: GameTheme.panel.opacity(0.96),location: 0),
                            .init(color: GameTheme.panel.opacity(0.88),location: page == .inventory ? 0.46 : 0.34),
                            .init(color: GameTheme.panel.opacity(0),location: 0.67)
                        ], startPoint: .leading,endPoint:.trailing))
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(GameTheme.ink, lineWidth: 1.5))
            .background(shape.fill(GameTheme.panelEdge).offset(y: 3))
            .padding(.bottom, 3)
            .contentShape(shape)
        }
        .buttonStyle(.gamePress)
    }

    private func shortcut(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.title3.bold()).foregroundStyle(GameTheme.hudTop)
                Text(title).font(.subheadline.bold())
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.gamePress)
    }

    private func suggestion(_ store: Store, buyers: Int, sellers: Int, open: Int) -> some View {
        let next: (String, String, StorePanel)
        if game.ownerRemainingWorkEffort == 0 {
            next = ("今週の工数を使い切りました", "店員に任せる業務を選べます", .finance)
        } else if game.automaticProcurementFunds == 0 && store.inventory.contains(where: {
            !$0.isInWorkshop && !$0.isReserved && game.inventoryAgeWeeks(for: $0) >= 8
        }) {
            next = ("仕入れの前に現金を確保しましょう", "長期在庫の値引きとAA出品を比べる", .inventory)
        } else if buyers > 0 && game.canSellManually(storeID: storeID)
                    && game.buyerLeads(for: storeID).contains(where: { lead in
                        store.inventory.contains { !$0.isReserved && !$0.isInWorkshop && $0.category == lead.desiredCategory }
                    }) {
            next = ("お客様に車を提案できます", "希望条件と在庫を見比べる", .sales)
        } else if open > 0 && game.automaticProcurementFunds > 0 && store.procurementControlMode == .owner,
                  let gap = game.unmetCategoryDemand(at: store) {
            next = ("\(gap.category.name)をお探しの方が\(gap.count)組", "次の来店に備えてオークションを確認", .auction)
        } else if buyers > 0 && game.canSellManually(storeID: storeID) {
            next = ("代替車の提案もできます", "見込み粗利と成約率を比べる", .sales)
        } else if open > 0 && sellers > 0 && game.automaticProcurementFunds > 0 {
            next = ("買取の相談が届いています", "希望額と見込み粗利を確認する", .purchases)
        } else if open > 0 && store.inventoryCount < 5 && game.automaticProcurementFunds > 0 {
            next = ("展示車を増やしましょう", "オークションで車を探す", .auction)
        } else if store.lastProfit < 0 {
            next = ("前週は赤字でした", "販売価格と広告予算を見直す", .finance)
        } else {
            next = ("お店の様子を確認しましょう", "営業成績とクチコミを見る", .details)
        }
        return Button { panel = next.2 } label: {
            HStack(spacing: 11) {
                GuideAvatarView(expression: .point, size: 47).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(next.0).font(.subheadline.weight(.heavy))
                    Text(next.1).font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.subheadline.bold())
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(GameTheme.panel.opacity(0.72), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(GameTheme.panelLip.opacity(0.7)))
        }
        .buttonStyle(.gamePress)
    }

    private func applyGuidePanelRequest() {
        guard let request = game.guideStorePanelRequest else { return }
        if game.stores.first(where: { $0.id == storeID })?.isOperational == true {
            switch request {
            case .store: panel = game.currentGuideLesson?.id == .sellCar ? .sales : nil
            case .team: panel = .team
            case .market: panel = .market
            case .finance: panel = .finance
            }
        }
        game.guideStorePanelRequest = nil
    }
}

/// Resolve the active store again after every action. A pushed screen must
/// never keep the snapshot from the moment the player opened it.
struct StoreWorkspace: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID
    let page: StorePanel
    @State private var showSettings = false
    @State private var actionMessage: String?

    var body: some View {
        Group {
            if let store = game.stores.first(where: { $0.id == storeID }),
               let plot = game.plot(id: store.plotID) {
                VStack(spacing: 0) {
                    StoreResources(store: store, showName: page != .auction)
                    ScrollView {
                        VStack(spacing: 13) {
                            switch page {
                            case .sales:
                                GuideInlineCard(showing: [.sellCar])
                                ManualSalesPanel(store: store)
                            case .purchases:
                                PurchaseCasesPanel(storeID: storeID)
                            case .inventory:
                                CustomerOrdersCard(storeID: storeID)
                                UpcomingInspectionsNote(store: store)
                                StoreInventoryPanel(store: store)
                            case .auction:
                                AuctionContent(storeID: storeID)
                            case .team:
                                GuideInlineCard(showing: [.hireStaff])
                                StoreTeamPanel(store: store, update: game.updateStore)
                            case .market:
                                MarketPanel(store: store, plot: plot, campaign: runCampaign)
                            case .finance:
                                GuideInlineCard(showing: [.delegateWork])
                                StoreFinancePanel(store: store, update: game.updateStore, openSettings: { showSettings = true })
                            case .details:
                                StoreDetailCard(store: store)
                                if store.isOperational {
                                    StoreCustomerCard(store: store)
                                    StoreSpecialtySection(store: store)
                                }
                                DisclosureGroup("店頭の様子を3Dで見る") {
                                    StoreDioramaView(store: store).frame(height: 185)
                                        .clipShape(RoundedRectangle(cornerRadius: 14))
                                }.font(.subheadline.bold()).gameCard(padding: 12)
                                StoreOverviewPanel(store: store)
                                PlotHero(plot: plot)
                            }
                        }
                        .padding(14)
                    }
                }
            } else {
                ContentUnavailableView("店舗が見つかりません", systemImage: "storefront")
            }
        }
        .navigationTitle(page.rawValue)
        .storeNavigationBar()
        .navigationBarTitleDisplayMode(.inline)
        .background(GameTheme.cream)
        .sheet(isPresented: $showSettings) { StoreSettingsView(storeID: storeID) }
        .alert("アクション結果", isPresented: Binding(get: { actionMessage != nil }, set: { if !$0 { actionMessage = nil } })) {
            Button("OK") { actionMessage = nil }
        } message: { Text(actionMessage ?? "") }
    }

    private func runCampaign(amount: Int, message: String) {
        guard game.increaseAdvertisingBudget(for: storeID, by: amount),
              let updated = game.stores.first(where: { $0.id == storeID }) else { return }
        actionMessage = "\(message)。広告予算は月\(updated.advertising.currency)です。"
    }
}

private struct StoreResources: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dynamicTypeSize) private var textSize
    let store: Store
    var showName = false

    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            if showName {
                Text(store.name).lineLimit(1).minimumScaleFactor(0.75)
            } else {
                Label("\(store.weeklyVisitorCount)人", systemImage: "figure.walk")
                    .accessibilityLabel("今週の来店 \(store.weeklyVisitorCount)人")
            }
            if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
            Label(game.cash.currency, systemImage: "yensign.circle.fill")
                .accessibilityLabel("所持金 \(game.cash.currency)")
            if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
            Label("残り工数 \(game.ownerRemainingWorkEffort)/\(game.ownerWeeklyWorkCapacity)", systemImage: "clock.fill")
                .accessibilityLabel("残り工数 \(game.ownerRemainingWorkEffort) / \(game.ownerWeeklyWorkCapacity)")
        }
        .font(.caption.weight(.heavy).monospacedDigit())
        .foregroundStyle(.white, GameTheme.gold)
        .labelStyle(StoreResourceLabelStyle())
        .padding(.horizontal, 13).padding(.vertical, 11)
        .frame(maxWidth: .infinity)
        .background(GameTheme.hudBottom)
    }
}

private struct StoreResourceLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.foregroundStyle(GameTheme.gold)
            configuration.title
        }
    }
}


private struct FoundingInventoryTutorialPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let plot: LandPlot

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "最初の3台を選ぶ", subtitle: "\(plot.district.name)で需要の高い順")
            ForEach(Array(game.recommendedCategories(for: plot.district).prefix(3).enumerated()), id: \.element) { rank, category in
                let purchaseCost = game.inventoryPurchaseCost(category: category, count: 3, storeID: store.id)
                    ?? category.purchaseCost * 3
                HStack(spacing: 10) {
                    Text("\(rank + 1)")
                        .font(.caption.weight(.black))
                        .foregroundStyle(.white)
                        .frame(width: 25, height: 25)
                        .background(rank == 0 ? GameTheme.orange : GameTheme.navy.opacity(0.72))
                        .clipShape(Circle())
                    CarIllustration(modelID: "", category: category).frame(width: 60, height: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.name).font(.subheadline.bold())
                        Text("地域需要 \(Int(game.vehicleDemand(category, in: plot.district) * 100)) / 3台の卸見積 \(purchaseCost.currency)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("3台仕入") {
                        _ = game.buyInventory(category: category, count: 3, storeID: store.id)
                    }
                    .font(.caption.bold())
                    .buttonStyle(.gamePrimary)
                    .tint(GameTheme.teal)
                    .disabled(game.cash < purchaseCost)
                }
            }
            Label("3台は個別在庫になり、商談・移動・出品は1台ずつ行います。", systemImage: "info.circle.fill")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .gameCard()
        .overlay {
            RoundedRectangle(cornerRadius: 18).stroke(GameTheme.orange, lineWidth: 2)
        }
    }
}

private struct StoreConstructionPanel: View {
    let store: Store
    let plot: LandPlot
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "開店準備中", subtitle: "建設が完了すると販売と買取を開始します")
            ProgressView(value: progress)
                .tint(GameTheme.orange)
            HStack {
                MetricView(title: "完成まで", value: "\(remaining)週間", tint: GameTheme.orange)
                MetricView(title: "店舗タイプ", value: store.type.name, tint: GameTheme.teal)
            }
            Label("開店前に設備と人員を確認できます。価格・広告方針はオーナーが直接設定できます。", systemImage: "info.circle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(action: openSettings) {
                Label("店舗・設備を確認", systemImage: "wrench.and.screwdriver.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.gamePrimary)
            .tint(GameTheme.teal)
        }
        .gameCard()
    }

    private var remaining: Int { store.openingMonthsRemaining ?? 0 }
    private var progress: Double {
        let total = max(1, store.type.constructionMonths)
        return min(1, max(0, Double(total - remaining) / Double(total)))
    }
}

private struct PurchaseCasesPanel: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID
    @State private var message: String?
    private var cases: [PurchaseCase] { game.purchaseCases.filter { $0.storeID == storeID } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "買取の相談")
                if !cases.isEmpty { Text("\(cases.count)件").font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 5).background(GameTheme.orange).clipShape(Capsule()) }
            }
            if cases.isEmpty {
                Label("現在、未処理の買取案件はありません", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(GameTheme.teal).padding(.vertical, 12)
            } else {
                ForEach(cases) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        let grossProfit = game.purchaseExpectedGrossProfit(for: item)
                        let saleRange = game.marketForecastRange(value: game.purchaseExpectedSale(for: item), storeID: storeID)
                        let assessment = game.purchaseAssessment(for: item)
                        let saleForecastText = "\(saleRange.lowerBound.currency)〜\(saleRange.upperBound.currency)"
                        let exteriorText = assessmentRangeText(assessment.condition.exterior)
                        let interiorText = assessmentRangeText(assessment.condition.interior)
                        let mechanicalText = assessment.condition.mechanical.map(assessmentRangeText) ?? "不明"
                        let repairText = "\(assessment.repairCostRange.lowerBound.currency)〜\(assessment.repairCostRange.upperBound.currency)"
                        let seller = item.lotCount > 1 ? 10 : Int(item.id.uuid.1) % 16
                        LotScene(modelID: item.modelID, category: item.category, guest: seller, finish: VehicleFinish(exterior: item.exterior))
                            .frame(height: 148)
                            .overlay(alignment: .topTrailing) {
                                Text("\(item.askingPrice.currency)でお願いできますか？")
                                    .font(.subheadline.weight(.heavy)).foregroundStyle(GameTheme.navy)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(.white, in: Capsule()).padding(7)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 13))
                        HStack {
                            Text(item.vehicleName).font(.headline)
                            if item.origin == .specialtyReferral {
                                CapsuleLabel(text: "指名買取", color: .purple, icon: "scope")
                            }
                        }
                        if item.lotCount > 1 {
                            Label("法人放出 \(item.lotCount)台一括・希望額と査定額、販売価格、修繕費は1台あたり", systemImage: "building.2.fill")
                                .font(.caption2.bold()).foregroundStyle(GameTheme.orange)
                        }
                        DisclosureGroup {
                            Text("\(item.category.name)・\(String(item.modelYear))年式・\(item.mileage.formatted())km")
                                .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), alignment: .leading) {
                                PurchaseMetric(title: "外装", value: exteriorText)
                                PurchaseMetric(title: "内装", value: interiorText)
                                PurchaseMetric(title: "機関", value: mechanicalText)
                                PurchaseMetric(title: "販売予想", value: saleForecastText)
                                if let preview = game.purchaseProjectPreview(for: item) {
                                    PurchaseMetric(title: preview.outsourced ? "改造費（外注）" : "改造費（自社）", value: preview.cost.currency)
                                } else {
                                    PurchaseMetric(title: "推定修繕費", value: repairText)
                                }
                                PurchaseMetric(title: item.suggestedProjectKind == nil ? "推定粗利（計）" : "改造後粗利（計）",
                                               value: grossProfit.currency, tint: grossProfit >= 0 ? GameTheme.teal : GameTheme.danger)
                            }
                        } label: {
                            HStack {
                                Label("査定 \(item.appraisedPrice.currency)", systemImage: "magnifyingglass")
                                Spacer()
                                Text("査定の内訳").font(.caption.bold())
                            }
                            .font(.subheadline.bold()).foregroundStyle(GameTheme.navy)
                        }
                        if let project = item.suggestedProjectKind {
                            HStack {
                                Label("推奨：\(project.name)", systemImage: project.icon)
                                    .font(.caption2.bold())
                                    .foregroundStyle(.purple)
                                Spacer()
                                Text("現状販売粗利 \(item.asIsExpectedGrossProfit.currency)")
                                    .font(.caption2.bold().monospacedDigit())
                                    .foregroundStyle(item.asIsExpectedGrossProfit >= 0 ? GameTheme.teal : GameTheme.danger)
                            }
                            Text("取得後、現金と工房枠があれば推奨改造へ自動投入します。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if let detectedFault = assessment.detectedFault {
                            Label(
                                detectedFault.name,
                                systemImage: detectedFault == .none ? "checkmark.seal.fill" : "wrench.adjustable.fill"
                            )
                            .font(.caption2.bold())
                            .foregroundStyle(detectedFault == .none ? GameTheme.teal : GameTheme.orange)
                        } else {
                            Label(game.hasServiceTechnician(storeID: storeID) ? "故障の有無は未確認です" : "整備担当がいないため故障の有無は不明です", systemImage: "person.crop.circle.badge.questionmark")
                                .font(.caption2.bold())
                                .foregroundStyle(GameTheme.orange)
                        }
                        if let rival = item.competitorOffer {
                            Text("競合提示目安：\(game.competitorName(for: rival.competitorID)) \(rival.price.currency)/台")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        if let advice = game.procurementAppraisalAdvice(for: item.id) {
                            let shouldDecline = game.storePurchaseDecision(for: item) == .decline
                            Label(advice, systemImage: shouldDecline ? "hand.raised.fill" : "checkmark.shield.fill")
                                .font(.caption2.bold())
                                .foregroundStyle(shouldDecline ? GameTheme.danger : GameTheme.teal)
                        }
                        if let issue = item.revealedIssue {
                            Label(issue.warningText, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption2.bold())
                                .foregroundStyle(GameTheme.danger)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(GameTheme.danger.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        if item.negotiations > 0 {
                            Label("交渉 \(item.negotiations)回・次に断られると売主が帰る可能性があります", systemImage: "exclamationmark.bubble.fill")
                                .font(.caption2)
                                .foregroundStyle(GameTheme.orange)
                        }
                        PurchaseOfferPicker(item: item) { percent in
                            submitOffer(item, percent: percent)
                        }
                    }
                    .gameCard(padding: 11)
                }
            }
        }
        .alert("買取結果", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") { message = nil } } message: { Text(message ?? "") }
    }

    private func submitOffer(_ item: PurchaseCase, percent: Int) {
        switch game.negotiatePurchaseCase(item.id, offerPercent: percent) {
        case let .purchased(price):
            message = item.revealedIssue == nil
                ? "\(item.lotCount)台を合計\(price.currency)で買取成立しました。現状のまま在庫へ追加しました。"
                : "\(item.lotCount)台を合計\(price.currency)で買取成立しました。\(item.revealedIssue?.name ?? "問題歴")を告知する在庫として追加しました。"
        case let .rejected(walkedAway):
            message = walkedAway
                ? "提示を断られ、売主は帰りました。"
                : "提示を断られました。条件を変えてもう一度だけ交渉できます。"
        case .unavailable:
            message = game.ownerRemainingWorkEffort < game.transactionWorkEffort(for: item.category)
                ? "必要な\(game.transactionWorkEffort(for: item.category))工数が残っていません。"
                : "現金または展示スペースが不足しています。"
        }
    }
}

private struct PurchaseOfferPicker: View {
    @EnvironmentObject private var game: GameEngine
    let item: PurchaseCase
    let submit: (Int) -> Void
    @State private var offer: Int?
    @State private var confirmDecline = false

    var body: some View {
        let recommended = game.storePurchaseDecision(for: item).recommendedOfferPercent
        let prices = Array(Set([100, 94, 88, 80] + (recommended.map { [$0] } ?? []))).sorted(by: >)
        let effort = game.transactionWorkEffort(for: item.category)
        let store = game.stores.first { $0.id == item.storeID }
        let noSpace = store.map { $0.inventoryCount + item.lotCount > $0.type.capacity } ?? true
        let expected = game.purchaseExpectedGrossProfit(for: item)
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            Text(item.lotCount > 1 ? "提示総額を選ぶ（\(item.lotCount)台分）" : "提示額を選ぶ").font(.subheadline.bold())
            ForEach(prices, id: \.self) { percent in
                if let quote = game.purchaseNegotiationPreview(item.id, offerPercent: percent) {
                    let cost = quote.price * item.lotCount
                    let profit = expected + (item.askingPrice - quote.price) * item.lotCount
                    Button { offer = percent } label: {
                        HStack(spacing: 8) {
                            Image(systemName: offer == percent ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(offer == percent ? GameTheme.teal : GameTheme.panelLip)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cost.currency).font(.subheadline.bold())
                                Text(percent == 100 ? "希望額" : "\(100 - percent)%引き")
                                    .font(.caption).foregroundStyle(GameTheme.panelEdge)
                            }
                            if percent == recommended {
                                Text("推奨").font(.caption.bold()).foregroundStyle(GameTheme.teal)
                            }
                            Spacer(minLength: 0)
                            VStack(alignment: .trailing, spacing: 3) {
                                Text("粗利").font(.caption2.bold())
                                Text(profit.currency).font(.caption.bold())
                            }
                            .foregroundStyle(profit < 0 ? GameTheme.danger : GameTheme.hudTop)
                            DealChance(chance: quote.closeChance)
                        }
                        .monospacedDigit().foregroundStyle(GameTheme.ink)
                        .padding(9)
                        .background(offer == percent ? GameTheme.mint.opacity(0.55) : .white, in: RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(offer == percent ? GameTheme.teal : GameTheme.sand, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(offer == percent ? .isSelected : [])
                }
            }
            let total = offer.flatMap { game.purchaseNegotiationPreview(item.id, offerPercent: $0) }.map { $0.price * item.lotCount }
            if noSpace {
                Text("展示スペースが不足しています。").font(.caption.bold()).foregroundStyle(GameTheme.danger)
            } else if !game.canNegotiatePurchaseCase(item.id) {
                Text("この交渉には\(effort)工数必要です。").font(.caption.bold()).foregroundStyle(GameTheme.danger)
            } else if let total, total > game.cash {
                Text("所持金が\((total - game.cash).currency)不足しています。").font(.caption.bold()).foregroundStyle(GameTheme.danger)
            } else {
                Text("交渉に\(effort)工数使います。").font(.caption).foregroundStyle(GameTheme.panelEdge)
            }
            HStack {
                Button("見送る", role: .destructive) { confirmDecline = true }
                    .buttonStyle(.gameSecondary).tint(GameTheme.danger)
                Button {
                    if let offer { submit(offer) }
                    offer = nil
                } label: {
                    Text(total.map { "\($0.currency)で提示" } ?? "価格を提示").frame(maxWidth: .infinity)
                }
                .buttonStyle(.gamePrimary).tint(GameTheme.teal)
                .disabled(total == nil || (total ?? 0) > game.cash || noSpace || !game.canNegotiatePurchaseCase(item.id))
            }
            .font(.subheadline.bold())
        }
        .confirmationDialog("\(item.vehicleName)の買取を見送りますか？", isPresented: $confirmDecline, titleVisibility: .visible) {
            Button("見送る", role: .destructive) { game.declinePurchaseCase(item.id) }
            Button("キャンセル", role: .cancel) {}
        }
    }
}


private struct PurchaseMetric: View {
    let title: String
    let value: String
    var tint: Color = GameTheme.ink

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(GameTheme.panelEdge).lineLimit(2)
            Text(value)
                .font(.caption2.bold().monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.68)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ManualSalesPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    @State private var message: String?
    @State private var selectedLead: BuyerLead?

    var body: some View {
        let leads = game.buyerLeads(for: store.id)
        let vehicles = leads.isEmpty ? [] : game.pricedInventory(for: store)
        let available = !leads.isEmpty && game.canSellManually(storeID: store.id)
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "本日のお客様")
            if leads.isEmpty {
                Label("今週のお客様への対応はありません。次週の来店には広告や評判、立地、在庫構成が影響します。", systemImage: "person.crop.circle.badge.questionmark")
                    .font(.subheadline).gameCard()
            } else {
                if store.inventoryCount == 0 {
                    Label("販売できる車がありません。店舗の「買取」か「仕入れ」から在庫を増やせます。", systemImage: "car.circle")
                        .font(.subheadline).gameCard()
                }
                LazyVStack(spacing: 12) {
                    ForEach(leads) { lead in
                        customerCard(lead, inventory: vehicles, available: available)
                    }
                }
                Text("商談は軽・コンパクトが1工数、その他は2工数です。下取りを含むとさらに1工数使います。")
                    .font(.caption).foregroundStyle(GameTheme.panelEdge)
            }
        }

        .sheet(item: $selectedLead) { lead in
            VehicleProposalSheet(storeID: store.id, lead: lead) { inventoryID, strategy, acceptTradeIn in
                negotiate(leadID: lead.id, inventoryID: inventoryID, strategy: strategy, acceptTradeIn: acceptTradeIn)
            }
        }
        .onAppear {
#if DEBUG
            if CommandLine.arguments.contains("-demo-proposal"), selectedLead == nil {
                selectedLead = leads.first
            }
#endif
        }
        .alert("販売結果", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private func negotiate(leadID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy, acceptTradeIn: Bool) {
        let vehicleName = store.inventory.first(where: { $0.id == inventoryID })?.vehicleName ?? "車両"
        guard let result = game.negotiateManualSale(storeID: store.id, buyerLeadID: leadID, inventoryID: inventoryID, strategy: strategy, acceptTradeIn: acceptTradeIn) else {
            message = acceptTradeIn ? "下取り差額の支払い資金、営業枠、または在庫を確認してください。" : "今週の営業枠に達したか、お客様または在庫がありません。"
            return
        }
        if result.succeeded {
            if result.tradeInAcquired {
                let settlement = result.customerCashSettlement >= 0
                    ? "お客様の差額支払い \(result.customerCashSettlement.currency)"
                    : "店舗からの差額支払い \((-result.customerCashSettlement).currency)"
                message = "交渉成立。\(vehicleName)を\(result.salePrice.currency)で販売。\(result.tradeInVehicleName ?? "下取り車")を\(result.tradeInAllowance.currency)で査定して在庫に追加。整備費は最大\(result.tradeInRepairCost.currency)の見込みです（\(settlement)）。"
            } else {
                message = "交渉成立。\(vehicleName)を\(result.salePrice.currency)で販売し、粗利は\(result.grossProfit.currency)でした。"
            }
        } else {
            message = "今回は購入を見送られました。車は在庫に残っています。"
        }
    }

    private func customerCard(_ lead: BuyerLead, inventory: [GameEngine.PricedVehicle], available: Bool) -> some View {
        let matching = inventory.reduce(0) { count, vehicle in
            count + (game.inventoryMatchesBuyer(vehicle, lead: lead) ? vehicle.batch.count : 0)
        }
        return VStack(spacing: 0) {
            CustomerConversation(lead: lead)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    if available {
                        Label(matching > 0 ? "ぴったりの車 \(matching)台" : "希望に合う在庫がありません",
                              systemImage: matching > 0 ? "star.fill" : "arrow.triangle.swap")
                            .foregroundStyle(matching > 0 ? GameTheme.teal : GameTheme.navy)
                    } else {
                        Text(game.ownerRemainingWorkEffort == 0 ? "残り工数がありません" : "在庫と工数を確認してください")
                            .foregroundStyle(GameTheme.danger)
                    }
                    Text(lead.shoppingPurpose).foregroundStyle(GameTheme.panelEdge)
                }
                .font(.caption.bold())
                Spacer(minLength: 0)
                Button { selectedLead = lead } label: {
                    Label("車を選ぶ", systemImage: "arrow.right.circle.fill").font(.subheadline.bold())
                }
                .buttonStyle(.gamePrimary).tint(GameTheme.orange)
                .disabled(!available).layoutPriority(1)
            }
            .padding(11)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .background(GamePanelBackground())
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(GameTheme.panelEdge, lineWidth: 1.5))
        .padding(.bottom, 4)
    }
}

private struct VehicleProposalSheet: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let storeID: UUID
    let lead: BuyerLead
    let negotiate: (UUID, SaleNegotiationStrategy, Bool) -> Void
    @State private var selectedInventoryID: UUID?
    @State private var acceptTradeIn = false

    private var store: Store? { game.stores.first(where: { $0.id == storeID }) }
    private struct Proposal: Identifiable {
        let vehicle: GameEngine.PricedVehicle
        let matches: Bool
        var id: UUID { vehicle.batch.id }
    }

    private func proposals() -> [Proposal] {
        guard let store else { return [] }
        return game.pricedInventory(for: store).map { vehicle in
            Proposal(vehicle: vehicle, matches: game.inventoryMatchesBuyer(vehicle, lead: lead))
        }.sorted { lhs, rhs in
            if lhs.matches != rhs.matches { return lhs.matches }
            if lead.preference == .budgetFirst { return lhs.vehicle.price < rhs.vehicle.price }
            let a = lhs.vehicle.batch, b = rhs.vehicle.batch
            if a.quality != b.quality { return a.quality > b.quality }
            return a.averageCost < b.averageCost
        }
    }

    @State private var strategy: SaleNegotiationStrategy = .holdPrice

    var body: some View {
        let inventory = proposals()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    VStack(alignment: .leading, spacing: 0) {
                        CustomerConversation(lead: lead)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(lead.shoppingPurpose) ・ \(customerFacingRequirementText(lead))")
                            if lead.maximumMileage != .max {
                                Label("\(lead.maximumMileage.formatted())km以内", systemImage: "gauge.with.dots.needle.67percent")
                            }
                            if let tradeIn = lead.tradeInVehicle {
                                Label("下取り希望　\(tradeIn.vehicleName) ・ 査定 \(tradeIn.appraisedValue.currency)", systemImage: "arrow.left.arrow.right")
                                    .foregroundStyle(GameTheme.teal)
                            }
                            if let rival = lead.competitorOffer {
                                Text("競合　\(game.competitorName(for: rival.competitorID)) \(rival.price.currency) ・ 状態 \(Int(rival.quality * 100))")
                            }
                        }
                        .padding(11).font(.caption.bold()).foregroundStyle(GameTheme.navy)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .background(GamePanelBackground())
                    SectionTitle(title: "提案する一台を選ぶ")
                    if inventory.isEmpty {
                        Text("提案できる在庫がありません。整備中・予約中の車は対象外です。").gameCard()
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 10)], spacing: 12) {
                        ForEach(inventory) { proposal in
                            let batch = proposal.vehicle.batch
                            Button {
                                strategy = .holdPrice
                                selectedInventoryID = batch.id
                            } label: {
                                ShowroomCard(batch: batch, price: proposal.vehicle.price,
                                             badge: proposal.matches ? "条件ぴったり" : "代替 ・ " + batch.category.name,
                                             tint: proposal.matches ? GameTheme.teal : GameTheme.navy)
                            }
                            .buttonStyle(.gamePress)
                        }
                    }
                }
                .padding(14)
            }
            .background(GameTheme.cream)
            .navigationTitle("車両提案")
            .storeNavigationBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } } }
            .navigationDestination(item: $selectedInventoryID) { id in
                if let proposal = inventory.first(where: { $0.id == id }) {
                    pricing(proposal.vehicle)
                } else {
                    ContentUnavailableView("この車は提案できません", systemImage: "car")
                }
            }
        }
    }

    private func pricing(_ vehicle: GameEngine.PricedVehicle) -> some View {
        let batch = vehicle.batch
        let effort = game.salesWorkEffort(for: batch.category, includesTradeIn: acceptTradeIn)
        var quotes: [SaleNegotiationStrategy: GameEngine.SalePreview] = [:]
        var trades: [SaleNegotiationStrategy: TradeInSalePreview] = [:]
        for option in SaleNegotiationStrategy.allCases {
            guard let quote = game.saleNegotiationPreview(storeID: storeID, buyerLeadID: lead.id, inventoryID: batch.id, strategy: option) else { continue }
            quotes[option] = quote
            if acceptTradeIn { trades[option] = game.tradeInSalePreview(lead: lead, sale: quote) }
        }
        let trade = trades[strategy]
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 0) {
                    LotScene(modelID: batch.modelID, category: batch.category, vehicleID: batch.id, guest: lead.portraitIndex, finish: VehicleFinish(batch))
                        .frame(height: 145)
                        .overlay(alignment: .topTrailing) {
                            Text("予算 \(lead.budget.currency)").font(.caption.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(GameTheme.navy, in: Capsule()).padding(7)
                        }
                    DisclosureGroup {
                        Text("\(batch.category.name)・\(String(batch.modelYear))年式・\(batch.mileage.formatted())km")
                            .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
                        HStack {
                            ProposalMetric(title: "外装", value: "\(batch.condition.exterior)")
                            ProposalMetric(title: "内装", value: "\(batch.condition.interior)")
                            ProposalMetric(title: "機関", value: "\(batch.condition.mechanical)")
                            ProposalMetric(title: "在庫期間", value: game.inventoryAgeLabel(for: batch))
                            ProposalMetric(title: "売価", value: vehicle.price.currency)
                        }
                    } label: {
                        HStack {
                            Text(batch.vehicleName).font(.headline).foregroundStyle(GameTheme.ink)
                            Spacer()
                            Text("車両詳細").font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                        }
                    }
                    .padding(12)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .background(GamePanelBackground())
                if let tradeIn = lead.tradeInVehicle {
                    let assessment = game.tradeInAssessment(for: tradeIn, storeID: storeID)
                    VStack(alignment: .leading, spacing: 7) {
                        Toggle(isOn: $acceptTradeIn) {
                            HStack(spacing: 7) {
                                CarIllustration(modelID: tradeIn.modelID, category: tradeIn.category, finish: VehicleFinish(exterior: tradeIn.condition.exterior)).frame(width: 66, height: 46)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("下取りする（＋1工数）").font(.subheadline.bold())
                                    Text("\(tradeIn.vehicleName) ・ \(tradeIn.appraisedValue.currency)")
                                }
                            }
                        }
                        .tint(GameTheme.teal)
                        DisclosureGroup("下取り車の査定内容") {
                            Text("\(String(tradeIn.modelYear))年式・\(tradeIn.mileage.formatted())km・\(assessmentConditionText(assessment.condition))")
                            Text("推定修繕費 \(assessment.repairCostRange.lowerBound.currency)〜\(assessment.repairCostRange.upperBound.currency)")
                        }
                        .tint(GameTheme.hudTop)
                        if acceptTradeIn {
                            Text(tradeInSettlementLabel(trade)).fontWeight(.bold).foregroundStyle(GameTheme.hudTop)
                        }
                    }
                    .font(.caption)
                    .gameCard(padding: 12)
                }
                SectionTitle(title: "提示価格を選ぶ", subtitle: acceptTradeIn ? "商談は1回限り。粗利は販売車のみの見込み額です。" : "商談は1回限りです。")
                ForEach(SaleNegotiationStrategy.allCases) { option in
                    if let quote = quotes[option] {
                        let estimate = trades[option]
                        Button { strategy = option } label: {
                            HStack(spacing: 10) {
                                Image(systemName: option == strategy ? "checkmark.circle.fill" : "circle")
                                    .font(.title2).foregroundStyle(option == strategy ? GameTheme.teal : GameTheme.panelLip)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(option.name).font(.subheadline.bold())
                                    Text("粗利 \(quote.grossProfit.currency)").font(.caption.bold())
                                        .foregroundStyle(quote.grossProfit < 0 ? GameTheme.danger : GameTheme.hudTop)
                                }
                                Spacer(minLength: 0)
                                Text(quote.price.currency).font(.headline)
                                DealChance(chance: estimate?.closeChance ?? quote.closeChance)
                            }
                            .monospacedDigit()
                            .foregroundStyle(GameTheme.ink)
                            .padding(12)
                            .background(option == strategy ? GameTheme.mint.opacity(0.55) : GameTheme.panel,
                                        in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(
                                option == strategy ? GameTheme.teal : GameTheme.panelLip, lineWidth: option == strategy ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(option == strategy ? .isSelected : [])
                    }
                }
            }
            .padding(14)
        }
        .background(GameTheme.cream)
        .navigationTitle("商談条件")
        .storeNavigationBar()
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let quote = quotes[strategy] {
                let payment = trade?.customerCashSettlement ?? quote.price
                let canClose = (trade?.closeChance ?? quote.closeChance) > 0
                VStack(spacing: 7) {
                    if payment > lead.budget {
                        Label("予算を\((payment - lead.budget).currency)超過", systemImage: "yensign.circle.fill")
                            .foregroundStyle(GameTheme.danger)
                    }
                    if let concern = quote.vehicleConcern {
                        Label(concern, systemImage: "car.side").font(.caption.bold()).foregroundStyle(GameTheme.ink)
                    }
                    if !canClose {
                        Text("条件を変えるか、別の車を選んでください").foregroundStyle(GameTheme.danger)
                    } else if game.ownerRemainingWorkEffort < effort {
                        Text("工数が不足しています（残り\(game.ownerRemainingWorkEffort)・必要\(effort)）").foregroundStyle(GameTheme.danger)
                    } else if acceptTradeIn && (trade == nil || game.cash < (trade?.requiredDealerCash ?? 0)) {
                        Text("下取り条件と支払い資金を確認してください").foregroundStyle(GameTheme.danger)
                    } else {
                        Text("残り工数 \(game.ownerRemainingWorkEffort) → \(game.ownerRemainingWorkEffort - effort)")
                    }
                    Button {
                        negotiate(batch.id, strategy, acceptTradeIn)
                        dismiss()
                    } label: {
                        Text("\(quote.price.currency)で商談する").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.gamePrimary)
                    .tint(GameTheme.teal)
                    .disabled(!canClose || game.ownerRemainingWorkEffort < effort || (acceptTradeIn && (trade == nil || game.cash < (trade?.requiredDealerCash ?? 0))))
                }
                .font(.subheadline.bold())
                .padding(12)
                .background(GameTheme.panel)
            }
        }
    }


    private func tradeInSettlementLabel(_ preview: TradeInSalePreview?) -> String {
        guard let preview else { return "下取り条件を計算できません" }
        let grossText = preview.expectedTradeInGrossProfit.currency
        if preview.customerCashSettlement >= 0 {
            return "下取り\(preview.allowance.currency)・お客様差額\(preview.customerCashSettlement.currency)・下取粗利見込\(grossText)"
        }
        return "下取り\(preview.allowance.currency)・店舗支払\((-preview.customerCashSettlement).currency)・下取粗利見込\(grossText)"
    }
}

private struct ProposalMetric: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            Text(value)
                .font(.caption.bold().monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.68)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StoreInventoryPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    private enum Filter: String, CaseIterable {
        case all = "すべて"
        case sale = "販売可能"
        case service = "整備中"
        case reserved = "予約中"
    }
    @State private var filter: Filter = .all
    @State private var search = ""
    @State private var selectedCar: UUID?

    private var filtered: [InventoryBatch] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.inventory.filter { batch in
            guard batch.count > 0 else { return false }
            let text = "\(batch.vehicleName) \(batch.category.name) #\(batch.id.uuidString.prefix(4))"
            guard query.isEmpty || text.localizedCaseInsensitiveContains(query) else { return false }
            switch filter {
            case .all: return true
            case .sale: return !batch.isInWorkshop && !batch.isReserved
            case .service: return batch.isInWorkshop
            case .reserved: return batch.isReserved
            }
        }.sorted {
            if $0.category != $1.category { return $0.category.name < $1.category.name }
            return $0.vehicleName < $1.vehicleName
        }
    }

    var body: some View {
        let visibleInventory = filtered
        LazyVStack(alignment: .leading, spacing: 11) {
            HStack {
                SectionTitle(title: "展示場  \(store.inventoryCount) / \(store.type.capacity)台")
                Spacer()
                if game.incomingCount(for: store.id) > 0 {
                    Text("入庫予定 \(game.incomingCount(for: store.id))台").font(.caption.bold())
                }
            }
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("車名・車種・在庫番号で検索", text: $search)
                    .autocorrectionDisabled().submitLabel(.search)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("検索をクリア")
                }
            }
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            Picker("在庫の状態", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if visibleInventory.isEmpty {
                Label(store.inventoryCount == 0 ? "店舗に在庫がありません" : "条件に合う在庫がありません", systemImage: "car.circle")
                    .font(.subheadline).foregroundStyle(GameTheme.panelEdge).padding(.vertical, 8)
                if store.inventoryCount > 0 {
                    Button("条件をクリア") { filter = .all; search = "" }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 10)], spacing: 12) {
                    ForEach(visibleInventory) { batch in
                        let status = status(for: batch)
                        Button { selectedCar = batch.id } label: {
                            ShowroomCard(batch: batch, price: game.manualSaleQuote(storeID: store.id, inventoryID: batch.id)?.price,
                                         badge: status.0, tint: status.1)
                        }
                        .buttonStyle(.gamePress)
                    }
                }
            }
        }
        .navigationDestination(item: $selectedCar) { id in
            StockDetail(storeID: store.id, inventoryID: id)
        }
    }

    private func status(for batch: InventoryBatch) -> (String, Color) {
        if batch.isInWorkshop { return ("整備中", .purple) }
        if batch.disclosedIssue != nil { return ("告知あり", GameTheme.danger) }
        if batch.faultRevealed && batch.fault != .none { return (batch.fault.name, GameTheme.danger) }
        if batch.isReserved { return ("予約中", GameTheme.navy) }
        if batch.isRareClassic { return ("希少旧車", GameTheme.orange) }
        if batch.productState != .stock { return (batch.productState.name, .purple) }
        return (game.inventoryAgeLabel(for: batch), game.inventoryAgeWeeks(for: batch) <= 2 ? GameTheme.teal : GameTheme.navy)
    }
}

struct StockDetail: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID
    let inventoryID: UUID
    @State private var selectedJob: WorkshopProjectKind?
    @State private var showResult = false

    var body: some View {
        ScrollView {
            if let store = game.stores.first(where: { $0.id == storeID }), let batch = store.inventory.first(where: { $0.id == inventoryID }) {
                VStack(spacing: 14) {
                    LotScene(modelID: batch.modelID, category: batch.category, vehicleID: batch.id, finish: appearance(batch), comparing: batch.workshopProject?.kind.productState)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    if batch.isInWorkshop {
                        Picker("外観を比較", selection: $showResult) {
                            Text("現在").tag(false)
                            Text("仕上がり").tag(true)
                        }.pickerStyle(.segmented)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text(batch.vehicleName).font(.title2.bold())
                        Text("\(batch.category.name) ・ \(String(batch.modelYear))年式 ・ \(batch.mileage.formatted())km")
                        Text("#\(batch.id.uuidString.prefix(4).uppercased())  ・ \(game.inventoryAgeLabel(for: batch))")
                            .foregroundStyle(GameTheme.panelEdge)
                        HStack {
                            ProposalMetric(title: "仕入れ価格", value: batch.averageCost.currency)
                            ProposalMetric(title: "販売目安", value: game.manualSaleQuote(storeID: storeID, inventoryID: batch.id)?.price.currency ?? "—")
                        }
                        if !batch.isReserved && !batch.isInWorkshop && game.inventoryAgeWeeks(for: batch) >= 8 {
                            let quote = game.consignmentQuote(for: batch, store: store)
                            let retail = game.manualSaleQuote(storeID: storeID, inventoryID: batch.id)?.price ?? 0
                            Label("在庫の入れ替えを検討", systemImage: "clock.arrow.circlepath")
                                .font(.caption.bold()).foregroundStyle(GameTheme.orange)
                            HStack {
                                ProposalMetric(title: "3%引きの粗利目安", value: (retail * 97 / 100 - batch.averageCost).currency)
                                ProposalMetric(title: "AA出品の損益目安", value: (quote.proceeds - batch.averageCost).currency)
                            }
                            Text("店頭の見積もりは表示価格が基準です。AAは手数料込みで、流札の可能性があります。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if batch.isRareClassic { Text("希少旧車").foregroundStyle(GameTheme.orange) }
                        if batch.productState != .stock {
                            let gradeName = batch.productGrade.map { " ・ " + $0.name(for: game.marketProductKind(for: batch)) } ?? ""
                            Text(batch.productState.name + gradeName).foregroundStyle(GameTheme.teal)
                        }
                        if let issue = batch.disclosedIssue { Text("告知：\(issue.name)").foregroundStyle(GameTheme.danger) }
                        if batch.isReserved { Text("法人案件に予約中").foregroundStyle(GameTheme.orange) }
                    }
                    .font(.subheadline.bold()).gameCard()
                    VStack(alignment: .leading, spacing: 10) {
                        condition("外装", batch.condition.exterior)
                        condition("内装", batch.condition.interior)
                        condition("機関", batch.faultRevealed || game.hasServiceTechnician(storeID: storeID) ? batch.condition.mechanical : nil)
                        Text(batch.faultRevealed ? batch.fault.name : "故障判定中")
                            .font(.caption.bold()).foregroundStyle(batch.faultRevealed && batch.fault != .none ? GameTheme.danger : GameTheme.navy)
                    }
                    .gameCard()
                    service(batch)
                }
                .padding(14)
            } else {
                ContentUnavailableView("在庫がありません", systemImage: "car")
            }
        }
        .navigationTitle("車両詳細")
        .storeNavigationBar()
        .background(GameTheme.cream)
        .sheet(item: $selectedJob) { job in
            InventoryCustomizationSheet(storeID: storeID, inventoryID: inventoryID, initialKind: job)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private func appearance(_ batch: InventoryBatch) -> VehicleFinish {
        guard showResult, let project = batch.workshopProject else { return VehicleFinish(batch) }
        return VehicleFinish(kind: project.kind, grade: project.targetGrade, condition: project.targetCondition)
    }

    private func condition(_ title: String, _ value: Int?) -> some View {
        HStack {
            Text(title)
            ProgressView(value: Double(value ?? 0), total: 100).tint((value ?? 0) > 65 ? GameTheme.teal : GameTheme.orange)
            Text(value.map(String.init) ?? "不明").frame(minWidth: 36)
        }
        .font(.subheadline.bold())
    }

    @ViewBuilder private func service(_ batch: InventoryBatch) -> some View {
        if let project = batch.workshopProject {
            Label(project.outsourced ? "\(project.kind.name) あと\(project.remainingWeeks)週" : "\(project.kind.name) 残\(project.remainingWork)工数", systemImage: project.kind.icon)
                .font(.caption.bold()).foregroundStyle(.purple)
        } else {
            let serviceKind: WorkshopProjectKind = batch.fault == .none ? .basicService : .repair
            let service = game.workshopProjectPreview(storeID: storeID, inventoryID: inventoryID, kind: serviceKind)
            let custom = WorkshopProjectKind.allCases.first { kind in
                kind != .basicService && kind != .repair &&
                game.workshopProjectPreview(storeID: storeID, inventoryID: inventoryID, kind: kind, grade: .high) != nil
            }
            HStack(spacing: 9) {
                if let service {
                    Button { selectedJob = service.kind } label: {
                        Label(service.kind.name, systemImage: service.kind.icon).frame(maxWidth: .infinity)
                    }.buttonStyle(.gameSecondary).tint(GameTheme.teal)
                }
                if let custom {
                    Button { selectedJob = custom } label: {
                        Label("カスタマイズ", systemImage: "paintbrush.pointed.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(.gamePrimary).tint(GameTheme.navy)
                }
                if service == nil && custom == nil {
                    Text(batch.isReserved ? "法人案件に予約中" : "現在は施工できません").foregroundStyle(GameTheme.panelEdge)
                }
            }
            .font(.subheadline.bold())
        }
    }
}

private struct StoreSceneHeader: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let plot: LandPlot
    let details: () -> Void
    @State private var showRename = false
    @State private var nameDraft = ""

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        VStack(spacing: 0) {
            IllustratedBanner(asset: store.isOperational && !store.isRenovating ? store.type.storefront : "ShopBuilding")
                .accessibilityLabel(store.type.name)
                .overlay(alignment: .topLeading) {
                    Label(plot.district.name, systemImage: plot.district.symbol)
                        .font(.caption.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(GameTheme.hudEdge.opacity(0.86), in: Capsule()).padding(8)
                }
                .overlay(alignment: .topTrailing) {
                    if let remaining = store.renovationMonthsRemaining {
                        CapsuleLabel(text: "改装中・あと\(remaining)週", color: GameTheme.orange, icon: "hammer.fill").padding(8)
                    } else if store.isOperational {
                        CapsuleLabel(text: store.trafficLevel.name, color: store.trafficLevel.color, icon: store.trafficLevel.icon).padding(8)
                    }
                }
            HStack(spacing: 8) {
                Button {
                    nameDraft = store.name
                    showRename = true
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(store.name).font(.headline.weight(.heavy)).lineLimit(2)
                            Image(systemName: "pencil").font(.caption.bold())
                        }
                        .foregroundStyle(.white)
                        Text(game.regionalNicheLeaderLabel(for: store) ?? game.derivedBusinessName(for: store))
                            .font(.caption.bold()).foregroundStyle(GameTheme.gold)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(store.name)の店名を変更")
                Spacer(minLength: 0)
                Button(action: details) {
                    HStack(spacing: 4) {
                        Text("店舗詳細")
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.bold())
                    .foregroundStyle(GameTheme.hudEdge)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(GameTheme.gold.gradient, in: Capsule())
                    .frame(minHeight: 44)
                }
                .buttonStyle(.gamePress)
                .layoutPriority(1)
            }
            .padding(.horizontal, 13).padding(.vertical, 4)
            .background(GameTheme.hudBottom)
            Divider().overlay(GameTheme.hudTop)
            StoreResources(store: store)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(GameTheme.hudEdge, lineWidth: 1.5))
        .background(shape.fill(GameTheme.hudEdge).offset(y: 3))
        .padding(.bottom, 3)
        .alert("店名を変更", isPresented: $showRename) {
            TextField("店名", text: $nameDraft)
            Button("キャンセル", role: .cancel) {}
            Button("変更") {
                var changed = store
                changed.name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                game.updateStore(changed)
            }
            .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || nameDraft.count > 24)
        } message: {
            Text("24文字以内で入力してください")
        }
    }
}


private extension StoreTrafficLevel {
    var color: Color {
        switch self {
        case .quiet: .gray
        case .light: .blue
        case .steady: GameTheme.teal
        case .busy: GameTheme.orange
        case .packed: .red
        }
    }
}

private struct StoreOverviewPanel: View {
    let store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "お客様レビュー")
                Spacer()
                Text(store.reviewRatingText).font(.system(size: 32, weight: .black, design: .rounded)).foregroundStyle(GameTheme.orange)
            }
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { star in
                    Image(systemName: Double(star) <= (store.reviewRating ?? 0) ? "star.fill" : "star")
                        .foregroundStyle(store.reviewCount == 0 ? .secondary : GameTheme.orange)
                }
                Text(store.reviewCount == 0 ? "レビューはまだありません" : "\(store.reviewCount)件の来店客評価")
                    .font(.caption).foregroundStyle(.secondary).padding(.leading, 5)
            }
            HStack {
                ReviewMetric(name: "販売価格", value: store.reviewScore(for: .salesPrice))
                ReviewMetric(name: "車両・商品", value: store.reviewScore(for: .vehicle))
                ReviewMetric(name: "買取価格", value: store.reviewScore(for: .purchaseOffer))
                ReviewMetric(name: "接客", value: store.reviewScore(for: .service))
            }
            Label(store.reviewManagementAdvice, systemImage: "signpost.right.and.left.fill")
                .font(.caption.bold())
                .foregroundStyle(GameTheme.navy)
            if !store.customerReviews.isEmpty {
                Divider()
                ForEach(Array(store.customerReviews.prefix(3))) { review in
                    HStack(alignment: .top, spacing: 8) {
                        Text(review.channel.name)
                            .font(.caption2.bold())
                            .foregroundStyle(review.channel == .buyer ? .blue : GameTheme.teal)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background((review.channel == .buyer ? Color.blue : GameTheme.teal).opacity(0.10))
                            .clipShape(Capsule())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(review.comment).font(.caption)
                            Text("評価 \(String(format: "%.1f", Double(review.overallScore) / 20))・\(review.createdTurn + 1)週目")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
        }
        .gameCard()
    }
}

private struct ReviewMetric: View {
    let name: String
    let value: Int?
    var body: some View {
        VStack(spacing: 5) {
            Text(name).font(.caption2).foregroundStyle(.secondary)
            ZStack {
                Circle().stroke(GameTheme.navy.opacity(0.1), lineWidth: 5)
                Circle().trim(from: 0, to: min(1, Double(value ?? 0) / 100))
                    .stroke((value ?? 70) < 60 ? GameTheme.orange : GameTheme.teal, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value.map(String.init) ?? "—").font(.caption.bold().monospacedDigit())
            }.frame(width: 45, height: 45)
        }.frame(maxWidth: .infinity)
    }
}

private struct StoreTeamPanel: View {
    private enum Section: String, CaseIterable {
        case roster = "担当・育成"
        case manager = "店長"
        case hiring = "採用"
        case status = "業務状況"
    }
    @State private var section: Section = .roster
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let update: (Store) -> Void

    private var employeeCandidates: [StoreEmployee] { game.employeeCandidates(for: store.id) }
    private var employeeSalesCapacity: Int {
        store.employees
            .filter { $0.assignment == .sales }
            .reduce(0) { $0 + $1.weeklyWorkCapacity }
    }
    private var employeeProcurementCapacity: Int {
        store.employees
            .filter { $0.assignment == .procurement }
            .reduce(0) { $0 + $1.weeklyWorkCapacity }
    }
    private var employeeResearchCapacity: Int {
        store.employees.filter { $0.assignment == .research }.reduce(0) { $0 + $1.weeklyWorkCapacity }
    }
    private var employeeServiceCapacity: Int {
        store.employees.filter { $0.assignment == .service }.reduce(0) { $0 + $1.weeklyWorkCapacity }
    }
    private var activeServiceBays: Int {
        store.inventory.filter {
            $0.workshopProject?.outsourced == false
                && $0.workshopProject?.kind.usesCustomizationBay == false
        }.count
    }
    private var activeCustomizationBays: Int {
        store.inventory.filter {
            $0.workshopProject?.outsourced == false
                && $0.workshopProject?.kind.usesCustomizationBay == true
        }.count + game.customerCustomizationOrders.filter {
            $0.storeID == store.id && $0.status == .active
        }.count
    }

    var body: some View {
        VStack(spacing: 14) {
            Picker("店員の管理", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            switch section {
            case .roster: roster
            case .manager: StoreManagerPanel(store: store)
            case .hiring: hiring
            case .status: status
            }
        }
    }

    private var status: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "業務の実行状況", subtitle: "設定は経営ページで変更します")
                OperationStatusRow(title: "販売", icon: "person.line.dotted.person.fill", mode: store.salesControlMode, employees: store.employees.filter { $0.assignment == .sales })
                OperationStatusRow(title: "仕入", icon: "car.badge.gearshape", mode: store.procurementControlMode, employees: store.employees.filter { $0.assignment == .procurement })
                OperationStatusRow(title: "市場調査", icon: "chart.line.uptrend.xyaxis", mode: store.researchControlMode, employees: store.employees.filter { $0.assignment == .research })
                OperationStatusRow(title: "整備", icon: "wrench.and.screwdriver.fill", mode: store.serviceControlMode, employees: store.employees.filter { $0.assignment == .service })
            }
            .gameCard()

            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    SectionTitle(title: "週間工数", subtitle: "社員は担当職種の工数だけを供給します")
                    Spacer()
                    Text("オーナー \(game.ownerWorkEffortUsed)/\(game.ownerWeeklyWorkCapacity)")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(GameTheme.orange)
                }
                HStack {
                    MetricView(title: "販売", value: "\(employeeSalesCapacity)")
                    MetricView(title: "仕入", value: "\(employeeProcurementCapacity)")
                    MetricView(title: "調査", value: "\(employeeResearchCapacity)")
                    MetricView(title: "整備", value: "\(employeeServiceCapacity)")
                }
                Text("販売・店舗買取・AA入札は軽／コンパクト1、その他2工数。下取り商談はさらに1工数。オーナー工数は全店舗で共有し、店長のいない2店目以降は1店につき週\(GameEngine.oversightEffortPerStore)工数を見回りに使います。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Divider()
                HStack {
                    MetricView(title: "整備ベイ", value: "\(activeServiceBays)/\(store.serviceBays)")
                    MetricView(title: "カスタムベイ", value: "\(activeCustomizationBays)/\(store.customizationBays)")
                    MetricView(title: "ベイ処理上限", value: "各20工数/週")
                    MetricView(title: "自動加工見送り", value: "\(store.inventory.filter(\.automaticServiceSkipped).reduce(0) { $0 + $1.count })台")
                }
                Text("担当者工数とベイ枠は別制約です。空きベイがあっても整備工数が不足すると完成は遅れます。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if store.inventory.contains(where: \.automaticServiceSkipped) {
                    Button("自動加工の見送りをすべて解除") {
                        game.resumeSkippedAutomaticService(storeID: store.id)
                    }
                    .font(.caption.bold())
                }
            }
            .gameCard()

        }
    }

    private var roster: some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "店員の情報")
            HStack {
                MetricView(title: "在籍", value: "\(store.staff)名")
                MetricView(title: "月額給与", value: store.employeeMonthlyPayroll.currency)
                MetricView(title: "オーナー残り", value: "\(game.ownerRemainingWorkEffort)工数")
                MetricView(title: "社員総工数", value: "\(employeeSalesCapacity + employeeProcurementCapacity + employeeResearchCapacity + employeeServiceCapacity)")
            }
            Text("店員の名前の下にある担当欄で、任せる仕事を選べます。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if store.employees.isEmpty {
                Label("在籍店員はいません", systemImage: "person.crop.circle.badge.questionmark")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(store.employees) { employee in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            CharacterAvatarView(
                                role: employee.characterAvatarRole,
                                seed: employee.characterAvatarSeed,
                                size: 46
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(employee.name).font(.subheadline.bold())
                                Text("\(employee.rankName)・\(employee.compensationType.name)・月給\(employee.monthlySalary.currency)\(employee.assignment == .manager ? "＋手当\(employee.managerAllowance.currency)" : "")\(employee.commissionRate > 0 ? "＋成約粗利\(employee.commissionRate)%" : "")")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Menu {
                                ForEach(EmployeeTrainingFocus.allCases) { focus in
                                    Button("\(focus.name)研修・\(game.employeeTrainingCost.currency)") {
                                        _ = game.trainEmployee(employee.id, at: store.id, focus: focus)
                                    }
                                    .disabled(employee.lastTrainingTurn == game.turn || ability(employee, focus: focus) >= 99 || game.cash < game.employeeTrainingCost)
                                }
                                Button("月給を2万円昇給") { _ = game.raiseEmployeeSalary(employee.id, at: store.id) }
                                    .disabled(employee.monthlySalary >= 130)
                                let destinations = game.stores.filter { $0.id != store.id }
                                if !destinations.isEmpty {
                                    Menu("異動") {
                                        ForEach(destinations) { destination in
                                            Button(destination.name) {
                                                _ = game.transferEmployee(employee.id, from: store.id, to: destination.id)
                                            }
                                            .disabled(destination.staff >= game.maxEmployeesPerStore)
                                        }
                                    }
                                }
                                Divider()
                                Button("解雇", role: .destructive) { _ = game.fireEmployee(employee.id, from: store.id) }
                            } label: {
                                Label("育成・待遇", systemImage: "ellipsis.circle")
                                    .font(.caption.bold())
                            }
                        }
                        Picker("担当", selection: Binding(
                            get: { employee.assignment },
                            set: { _ = game.assignEmployee(employee.id, at: store.id, to: $0) }
                        )) {
                            ForEach(EmployeeAssignment.allCases) { Label($0.name, systemImage: $0.icon).tag($0) }
                        }
                        .pickerStyle(.menu)
                        Text("週間工数 \(employee.currentWeekPerformance.workEffortUsed)/\(employee.weeklyWorkCapacity)・残り\(employee.remainingWorkEffort)")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(GameTheme.orange)
                        AbilityBar(name: "販売", value: employee.salesSkill, color: .blue)
                        AbilityBar(name: "仕入", value: employee.procurementSkill, color: .purple)
                        AbilityBar(name: "調査", value: employee.researchSkill, color: .indigo)
                        AbilityBar(name: "査定・整備", value: employee.serviceSkill, color: GameTheme.teal)
                        AbilityBar(name: "統率", value: employee.managementSkill, color: GameTheme.orange)
                        HStack {
                            Text(effectDescription(employee))
                            Spacer()
                            let risk = game.employeePoachingRisk(employee)
                            Text(risk > 0 ? "引抜リスク \(Int((risk * 100).rounded()))%/週" : "定着中")
                                .foregroundStyle(risk >= 0.04 ? GameTheme.danger : .secondary)
                        }
                        .font(.caption2).monospacedDigit()
                        Label("前週：\(employee.lastWeekPerformance.summary)\(employee.lastWeekPerformance.commission > 0 ? "・歩合\(employee.lastWeekPerformance.commission.currency)" : "")", systemImage: "clock.arrow.circlepath")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(GameTheme.cream)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                }
            }
        }
        .gameCard()

    }

    private var hiring: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "今週の店員候補", subtitle: "販売・仕入・調査・整備の専門家を毎週各1人以上紹介")
            if employeeCandidates.isEmpty {
                Label("現在紹介できる候補者はいません", systemImage: "person.crop.circle.badge.clock")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(employeeCandidates) { employee in
                    HStack(spacing: 10) {
                        CharacterAvatarView(
                            role: employee.characterAvatarRole,
                            seed: employee.characterAvatarSeed,
                            size: 48
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(employee.name)・\(employee.specialtyName)・\(employee.rankName)").font(.subheadline.bold())
                            Text("販売\(employee.salesSkill) 仕入\(employee.procurementSkill) 調査\(employee.researchSkill) 査定・整備\(employee.serviceSkill) 統率\(employee.managementSkill)")
                                .font(.caption2).foregroundStyle(.secondary)
                            Text("\(employee.compensationType.name)・月給\(employee.monthlySalary.currency)\(employee.commissionRate > 0 ? "＋成約粗利\(employee.commissionRate)%" : "")")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("採用") {
                            if game.hireEmployee(employee.id, for: store.id) { section = .roster }
                        }
                            .buttonStyle(.gamePrimary).tint(.purple)
                            .disabled(store.staff >= game.maxEmployeesPerStore)
                    }
                }
            }
        }
        .gameCard()
    }
    private func binding<Value>(_ keyPath: WritableKeyPath<Store, Value>) -> Binding<Value> {
        Binding(get: { store[keyPath: keyPath] }, set: { value in var changed = store; changed[keyPath: keyPath] = value; update(changed) })
    }

    private func ability(_ employee: StoreEmployee, focus: EmployeeTrainingFocus) -> Int {
        switch focus {
        case .sales: employee.salesSkill
        case .procurement: employee.procurementSkill
        case .research: employee.researchSkill
        case .service: employee.serviceSkill
        case .management: employee.managementSkill
        }
    }

    private func effectDescription(_ employee: StoreEmployee) -> String {
        switch employee.assignment {
        case .sales:
            let effect = Int((game.employeeSalesCloseAdjustment(employee) * 100).rounded())
            return "週\(employee.weeklyWorkCapacity)工数・基本成約率 \(effect >= 0 ? "+" : "")\(effect)pt。予算と希望条件が合う車を優先します。"
        case .procurement:
            let close = Int((game.employeeProcurementCloseAdjustment(employee) * 100).rounded())
            let discovery = Int((game.procurementDiscoveryRate(for: employee) * 100).rounded())
            let reserve = Int((game.procurementReserveRate(for: employee) * 100).rounded())
            return "週\(employee.weeklyWorkCapacity)工数・案件発見率 \(discovery)%・買取交渉 \(close >= 0 ? "+" : "")\(close)pt。売値を約\(reserve)%低く見積もります。"
        case .research:
            return "週\(employee.weeklyWorkCapacity)工数・調査キューを処理し予測と分析を更新"
        case .service:
            return "週\(employee.weeklyWorkCapacity)工数・固定客の車検と点検・機関判定・修理原価を最大\(game.employeeServiceCostDiscount(for: store.id))%削減"
        case .manager:
            return "週\(employee.weeklyWorkCapacity)工数・「店長」で任せる仕事を選べます"
        case .unassigned:
            return "担当を設定してください"
        }
    }

}

private struct StorePurchasePolicyEditor: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let storeID: UUID
    @State private var policy: StorePurchasePolicy

    init(storeID: UUID) {
        self.storeID = storeID
        _policy = State(initialValue: .standard)
    }

    private var selectedModels: [VehicleCatalogEntry] {
        game.availableVehicleCatalog.filter { policy.modelIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("採算と予算") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("1週間の買取予算")
                            Spacer()
                            Text(policy.weeklyBudget.currency).bold().monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { Double(policy.weeklyBudget) },
                                set: { policy.weeklyBudget = Int($0.rounded()) }
                            ),
                            in: 0...5_000,
                            step: 100
                        )
                        Text("0万円では査定助言だけを表示し、自動買取は行いません。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Stepper(
                        "最低粗利 \(policy.minimumGrossProfit.currency)／台",
                        value: $policy.minimumGrossProfit,
                        in: 0...1_000,
                        step: 5
                    )
                    Text("社員は修繕費の上限と売値の下振れを見込みます。最低粗利を上げると、減額提示や見送りが増えます。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("対象カテゴリ") {
                    ForEach(VehicleCategory.allCases) { category in
                        Toggle(category.name, isOn: Binding(
                            get: { policy.categories.contains(category) },
                            set: { enabled in
                                if enabled {
                                    policy.categories.insert(category)
                                } else {
                                    policy.categories.remove(category)
                                    let removedIDs = game.availableVehicleCatalog
                                        .filter { $0.category == category }
                                        .map(\.id)
                                    policy.modelIDs.subtract(removedIDs)
                                }
                            }
                        ))
                    }
                }
                Section("対象車種（任意）") {
                    if !policy.modelIDs.isEmpty {
                        Button("車種指定を解除") { policy.modelIDs.removeAll() }
                        Text("選択中：\(selectedModels.map(\.fullName).sorted().joined(separator: "、"))")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    ForEach(VehicleCategory.allCases.filter { policy.categories.contains($0) }) { category in
                        DisclosureGroup(category.name) {
                            ForEach(game.availableVehicleCatalog.filter { $0.category == category }) { model in
                                Toggle(model.fullName, isOn: Binding(
                                    get: { policy.modelIDs.contains(model.id) },
                                    set: { enabled in
                                        if enabled { policy.modelIDs.insert(model.id) }
                                        else { policy.modelIDs.remove(model.id) }
                                    }
                                ))
                            }
                        }
                    }
                    Text("車種を選ばない場合は、選択したカテゴリの全車種が対象です。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("店舗買取方針")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let store = game.stores.first(where: { $0.id == storeID }) {
                    policy = store.storePurchasePolicy
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard var store = game.stores.first(where: { $0.id == storeID }) else { return }
                        policy.spentBudget = min(policy.spentBudget, policy.weeklyBudget)
                        store.storePurchasePolicy = policy
                        game.updateStore(store)
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct ProcurementInstructionPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    @Binding var showCreate: Bool
    @State private var editingInstruction: ProcurementInstruction?

    private var instructions: [ProcurementInstruction] {
        game.procurementInstructions(for: store.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "AA仕入れ指示")
            if store.procurementControlMode == .employee {
                Label("全店の仕入余力 \(game.automaticProcurementFunds.currency)", systemImage: "banknote")
                    .font(.subheadline.bold()).foregroundStyle(GameTheme.teal)
                Text("運転資金6週分（約\(game.procurementOperatingReserve.currency)）と入札済みの金額を残し、店頭買取とAAで余力を分け合います。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if store.procurementControlMode != .owner && instructions.filter({ $0.status == .active }).isEmpty {
                Label("自動仕入れはONですが、有効なAA仕入れ指示がありません", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(GameTheme.orange)
            }

            if instructions.isEmpty {
                Text("まだ指示はありません")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(instructions.enumerated()), id: \.element.id) { position, instruction in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(instruction.targetName)
                                    .font(.subheadline.bold())
                                Text("最低粗利 \(instruction.minimumGrossProfit.currency)／台")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(instruction.status.name)
                                .font(.caption2.bold())
                                .foregroundStyle(instruction.status == .active ? GameTheme.teal : .secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background((instruction.status == .active ? GameTheme.teal : Color.gray).opacity(0.12))
                                .clipShape(Capsule())
                            Menu {
                                Button("編集") { editingInstruction = instruction }
                                if instruction.status != .completed {
                                    Button(instruction.status == .paused ? "再開" : "一時停止") {
                                        _ = game.setProcurementInstructionStatus(
                                            instruction.id,
                                            status: instruction.status == .paused ? .active : .paused
                                        )
                                    }
                                    Button("完了") {
                                        _ = game.setProcurementInstructionStatus(instruction.id, status: .completed)
                                    }
                                }
                                Button("削除", role: .destructive) {
                                    game.deleteProcurementInstruction(instruction.id)
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 72), alignment: .leading)],
                            alignment: .leading,
                            spacing: 8
                        ) {
                            ProposalMetric(title: "週間予算", value: instruction.totalBudget.currency)
                            ProposalMetric(title: "今週支出", value: instruction.spentBudget.currency)
                            ProposalMetric(title: "入札中", value: instruction.reservedBudget.currency)
                            ProposalMetric(title: "今週残り", value: instruction.remainingBudget.currency)
                            ProposalMetric(title: "取得", value: "\(instruction.acquiredCount)台")
                        }
                        ProgressView(
                            value: Double(instruction.spentBudget + instruction.reservedBudget),
                            total: Double(max(1, instruction.totalBudget))
                        )
                        .tint(GameTheme.teal)
                        HStack {
                            Text(instruction.lastResult)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button {
                                _ = game.moveProcurementInstruction(instruction.id, direction: -1)
                            } label: {
                                Image(systemName: "arrow.up")
                            }
                            .disabled(position == 0)
                            Button {
                                _ = game.moveProcurementInstruction(instruction.id, direction: 1)
                            } label: {
                                Image(systemName: "arrow.down")
                            }
                            .disabled(position == instructions.count - 1)
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(10)
                    .background(GameTheme.cream)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                }
            }
            let procurementEmployees = store.employees.filter { $0.assignment == .procurement }
            if !procurementEmployees.isEmpty {
                Divider()
                Label(
                    "社員専用ネットAA：\(procurementEmployees.map(\.name).joined(separator: "、"))",
                    systemImage: "network.badge.shield.half.filled"
                )
                .font(.caption.bold())
                .foregroundStyle(GameTheme.teal)
                Text("仕入担当が案件を探して競合の入札額を読み、整備担当が車の状態を見極めます。入札\(game.networkAuctionBidReservations.filter { $0.storeID == store.id }.count)件、直近成約\(game.networkAuctionBidResults.filter { $0.storeID == store.id && $0.status == .won }.prefix(5).count)件")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .gameCard()
        .sheet(isPresented: $showCreate) {
            ProcurementInstructionEditor(storeID: store.id, instruction: nil)
        }
        .sheet(item: $editingInstruction) { instruction in
            ProcurementInstructionEditor(storeID: store.id, instruction: instruction)
        }
    }
}

private struct ProcurementInstructionEditor: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let storeID: UUID
    let instruction: ProcurementInstruction?
    @State private var totalBudget: Int
    @State private var minimumGrossProfit: Int
    @State private var categories: Set<VehicleCategory>
    @State private var modelIDs: Set<String>

    init(storeID: UUID, instruction: ProcurementInstruction?) {
        self.storeID = storeID
        self.instruction = instruction
        _totalBudget = State(initialValue: instruction?.totalBudget ?? 1_000)
        _minimumGrossProfit = State(initialValue: instruction?.minimumGrossProfit ?? 30)
        _categories = State(initialValue: instruction?.categories ?? Set(VehicleCategory.allCases))
        _modelIDs = State(initialValue: instruction?.modelIDs ?? [])
    }

    private var selectedModels: [VehicleCatalogEntry] {
        game.availableVehicleCatalog.filter { modelIDs.contains($0.id) }
    }

    private var minimumBudget: Int {
        let committed = (instruction?.spentBudget ?? 0) + (instruction?.reservedBudget ?? 0)
        return Int(ceil(Double(committed) / 100.0)) * 100
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("採算と予算") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("1週間の仕入予算")
                            Spacer()
                            Text(totalBudget.currency).bold().monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { Double(totalBudget) },
                                set: { totalBudget = Int($0.rounded()) }
                            ),
                            in: Double(minimumBudget)...Double(max(5_000, minimumBudget)),
                            step: 100
                        )
                    }
                    Stepper("最低粗利 \(minimumGrossProfit.currency)／台", value: $minimumGrossProfit, in: 0...1_000, step: 5)
                    Text("週間予算には手数料と輸送費を含みます。社員は修理費と売値の下振れを見込み、最低粗利を守れる範囲で競合の予想額を目安に入札します。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Section("対象カテゴリ") {
                    ForEach(VehicleCategory.allCases) { category in
                        Toggle(category.name, isOn: Binding(
                            get: { categories.contains(category) },
                            set: { enabled in
                                if enabled { categories.insert(category) }
                                else {
                                    categories.remove(category)
                                    modelIDs.subtract(game.availableVehicleCatalog.filter { $0.category == category }.map(\.id))
                                }
                            }
                        ))
                    }
                }
                Section("対象車種（任意）") {
                    if !modelIDs.isEmpty {
                        Button("車種指定を解除") { modelIDs.removeAll() }
                        Text("選択中：\(selectedModels.map(\.fullName).sorted().joined(separator: "、"))")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    ForEach(VehicleCategory.allCases.filter { categories.contains($0) }) { category in
                        DisclosureGroup(category.name) {
                            ForEach(game.availableVehicleCatalog.filter { $0.category == category }) { model in
                                Toggle(model.fullName, isOn: Binding(
                                    get: { modelIDs.contains(model.id) },
                                    set: { enabled in
                                        if enabled { modelIDs.insert(model.id) } else { modelIDs.remove(model.id) }
                                    }
                                ))
                            }
                        }
                    }
                    Text("車種を選ばない場合は、選択したカテゴリの全車種が対象です。通常AAと社員専用ネットAAの両方を探索します。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(instruction == nil ? "AA仕入れ指示を追加" : "AA仕入れ指示を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if var changed = instruction {
                            changed.totalBudget = totalBudget
                            changed.minimumGrossProfit = minimumGrossProfit
                            changed.categories = categories
                            changed.modelIDs = modelIDs
                            _ = game.updateProcurementInstruction(changed)
                        } else {
                            _ = game.createProcurementInstruction(
                                storeID: storeID,
                                totalBudget: totalBudget,
                                minimumGrossProfit: minimumGrossProfit,
                                categories: categories,
                                modelIDs: modelIDs
                            )
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct OperationStatusRow: View {
    let title: String
    let icon: String
    let mode: OperationControlMode
    let employees: [StoreEmployee]

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(GameTheme.teal)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.bold())
                Text("担当\(employees.count)名・週間\(employees.reduce(0) { $0 + $1.weeklyWorkCapacity })工数")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(mode.name)
                .font(.caption.bold())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(mode == .employee ? GameTheme.teal : .secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background((mode == .employee ? GameTheme.teal : Color.secondary).opacity(0.10))
                .clipShape(Capsule())
        }
        .padding(.vertical, 6)
    }
}

struct AbilityBar: View {
    let name: String
    let value: Int
    let color: Color
    var body: some View {
        HStack(spacing: 6) {
            Text(name).font(.caption).frame(minWidth: 63, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            ProgressView(value: Double(value), total: 100).tint(color)
            Text("\(value)").font(.caption2.bold().monospacedDigit()).frame(width: 23, alignment: .trailing)
        }
    }
}

private struct OperationControlCard: View {
    let store: Store
    let update: (Store) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "業務の運用", subtitle: "店舗方針を誰が実行するか指定します")
            modeRow("販売", icon: "person.line.dotted.person.fill", keyPath: \.salesControlMode)
            modeRow("仕入", icon: "car.badge.gearshape", keyPath: \.procurementControlMode)
            modeRow("市場調査", icon: "chart.line.uptrend.xyaxis", keyPath: \.researchControlMode)
            modeRow("整備", icon: "wrench.and.screwdriver.fill", keyPath: \.serviceControlMode)
        }
        .gameCard()
    }

    private func modeRow(
        _ title: String,
        icon: String,
        keyPath: WritableKeyPath<Store, OperationControlMode>
    ) -> some View {
        HStack(spacing: 12) {
            Label(title, systemImage: icon)
                .font(.subheadline.bold())
            Spacer(minLength: 8)
            Picker(title, selection: Binding(
                get: { store[keyPath: keyPath] },
                set: { mode in
                    var changed = store
                    changed[keyPath: keyPath] = mode
                    update(changed)
                }
            )) {
                ForEach(OperationControlMode.allCases) { mode in
                    Text(mode.name).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 6)
    }
}

private enum MarketSection: String, CaseIterable, Identifiable {
    case district = "地区"
    case research = "調査"
    case procurement = "仕入れ"
    case vehicles = "車両"

    var id: String { rawValue }
}

private struct MarketPanel: View {
    let store: Store
    let plot: LandPlot
    let campaign: (Int, String) -> Void
    @State private var section: MarketSection = CommandLine.arguments.contains("-demo-catalog") ? .vehicles : .district

    var body: some View {
        VStack(spacing: 14) {
            Picker("市場表示", selection: $section) {
                ForEach(MarketSection.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            switch section {
            case .district:
                DistrictSpecialtyPanel(store: store, district: plot.district)
                DistrictMarketSharePanel(store: store, plot: plot)
                MarketConditionsPanel(store: store, plot: plot, campaign: campaign)
            case .research:
                ResearchOperationsPanel(store: store)
            case .procurement:
                ProcurementPanel(store: store, plot: plot)
            case .vehicles:
                VehicleCatalogPanel(store: store, district: plot.district)
            }
        }
    }
}

private struct ResearchOperationsPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                SectionTitle(title: "調査キュー", subtitle: "未完の調査は翌週へ持ち越します")
                Spacer()
                Menu("調査を追加") {
                    ForEach(ResearchWorkKind.allCases.filter { $0 != .competitorAnalysis }) { kind in
                        Button("\(kind.name)・\(kind.requiredEffort)工数") {
                            _ = game.enqueueResearchWork(storeID: store.id, kind: kind)
                        }
                    }
                    Menu("競合分析・5工数") {
                        ForEach(game.competitors) { competitor in
                            Button(competitor.name) {
                                _ = game.enqueueResearchWork(storeID: store.id, kind: .competitorAnalysis, targetName: competitor.name)
                            }
                        }
                    }
                }
                .disabled(!store.employees.contains(where: { $0.assignment == .research }))
            }
            if store.researchWorkOrders.isEmpty {
                Text("調査案件はありません。社員運用ではイベント予測、自店舗分析、広告分析を定期実行します。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.researchWorkOrders) { order in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(order.kind.name).font(.caption.bold())
                            Text("残り\(order.remainingEffort)/\(order.requiredEffort)工数・優先\(order.priority)\(order.repeats ? "・定期" : "")")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { game.setResearchWorkPriority(storeID: store.id, orderID: order.id, priority: order.priority + 10) } label: { Image(systemName: "arrow.up.circle") }
                        Button { game.setResearchWorkPriority(storeID: store.id, orderID: order.id, priority: order.priority - 10) } label: { Image(systemName: "arrow.down.circle") }
                        Button(role: .destructive) { game.cancelResearchWork(storeID: store.id, orderID: order.id) } label: { Image(systemName: "xmark.circle") }
                    }
                }
            }
            if !store.researchReports.isEmpty {
                Divider()
                ForEach(store.researchReports.sorted(by: { $0.completedTurn > $1.completedTurn }).prefix(6)) { report in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(report.kind.name)・精度\(report.accuracyPercent)%").font(.caption.bold())
                        Text(report.summary).font(.caption2).foregroundStyle(.secondary)
                        ForEach(report.payload.detailLines, id: \.self) { line in
                            Text(line).font(.caption2).foregroundStyle(GameTheme.ink.opacity(0.72))
                        }
                        Text(report.expiresTurn >= game.turn ? "有効：\(report.expiresTurn + 1)週目まで" : "情報が古くなっています")
                            .font(.caption2)
                            .foregroundStyle(report.expiresTurn >= game.turn ? GameTheme.teal : GameTheme.orange)
                    }
                }
            }
        }
        .gameCard()
    }
}

private struct DistrictSpecialtyPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let district: DistrictKind

    var body: some View {
        let reports = game.districtSpecialtyReports(
            storeID: store.id,
            district: district
        )
        let demandReports = reports.sorted {
            $0.fourWeekDemand.upperBound > $1.fourWeekDemand.upperBound
        }
        let nearbyReports = reports
            .filter { !$0.isAbsent }
            .sorted {
                if $0.competitorBranchCount != $1.competitorBranchCount {
                    return $0.competitorBranchCount < $1.competitorBranchCount
                }
                return $0.fourWeekDemand.upperBound > $1.fourWeekDemand.upperBound
            }

        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "この地区の需要")
            Text("各業態の需要")
                .font(.subheadline.bold())
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 145), spacing: 8)],
                spacing: 8
            ) {
                ForEach(demandReports) { report in
                    VStack(alignment: .leading, spacing: 4) {
                        Label(
                            report.productKind.name,
                            systemImage: specialtyIcon(report.productKind)
                        )
                        .font(.caption.bold())
                        Text(
                            "4週間 \(report.fourWeekDemand.lowerBound)〜\(report.fourWeekDemand.upperBound)人"
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .background(GameTheme.navy.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }

            Divider()
            Text("近隣の専門店")
                .font(.subheadline.bold())
            if nearbyReports.isEmpty {
                Text("なし")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(nearbyReports) { report in
                    HStack(spacing: 10) {
                        Image(systemName: specialtyIcon(report.productKind))
                            .foregroundStyle(GameTheme.teal)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(report.productKind.name)
                                .font(.subheadline.bold())
                            Text(report.competitorNames.joined(separator: "・"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(report.competitorBranchCount)店")
                                .font(.subheadline.bold().monospacedDigit())
                            Text(
                                "在庫 \(report.competingInventory.lowerBound)〜\(report.competingInventory.upperBound)台"
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .gameCard()
    }

    private func specialtyIcon(_ productKind: MarketProductKind) -> String {
        switch productKind {
        case .camper: "tent.fill"
        case .workCargo: "shippingbox.fill"
        case .outdoor: "mountain.2.fill"
        case .collector: "star.circle.fill"
        case .sportTuned: "flag.checkered"
        case .welfare: "figure.roll"
        case .mobileSales: "truck.box.fill"
        case .kitchenCar: "fork.knife"
        case .standard, .repaired, .refurbished: "wrench.and.screwdriver.fill"
        }
    }
}

private struct DistrictMarketSharePanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let plot: LandPlot

    private var shares: [ShareSlice] {
        var result = [
            ShareSlice(
                name: store.name,
                value: game.marketShare(for: store) * 100,
                color: GameTheme.teal
            )
        ]
        let otherOwnShare = game.stores
            .filter { $0.id != store.id }
            .reduce(0.0) { $0 + game.visitShare(for: $1, in: plot.district) }
        if otherOwnShare > 0.001 {
            result.append(
                ShareSlice(name: "自社の他店舗", value: otherOwnShare * 100, color: .blue)
            )
        }
        let rivalColors: [Color] = [GameTheme.orange, .purple, .pink, .indigo]
        for (index, competitor) in game.competitors.enumerated() {
            let share = game.competitorMarketShare(competitor, in: plot.district)
            if share > 0.001 {
                result.append(
                    ShareSlice(
                        name: competitor.name,
                        value: share * 100,
                        color: rivalColors[index % rivalColors.count]
                    )
                )
            }
        }
        let deferred = max(0, 100 - result.reduce(0.0) { $0 + $1.value })
        if deferred > 0.1 {
            result.append(ShareSlice(name: "来店保留", value: deferred, color: .gray))
        }
        return result
    }

    private var selectedStoreShare: Int {
        Int((game.marketShare(for: store) * 100).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "地区のマーケットシェア")
            HStack(spacing: 15) {
                ZStack {
                    Chart(shares) { slice in
                        SectorMark(
                            angle: .value("シェア", slice.value),
                            innerRadius: .ratio(0.62),
                            angularInset: 1.5
                        )
                        .foregroundStyle(slice.color)
                    }
                    VStack {
                        Text("この店舗").font(.caption2)
                        Text("\(selectedStoreShare)%")
                            .font(.title2.bold())
                            .foregroundStyle(GameTheme.teal)
                    }
                }
                .frame(width: 150, height: 150)

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(shares) { slice in
                        HStack {
                            Circle().fill(slice.color).frame(width: 8, height: 8)
                            Text(slice.name).font(.caption).lineLimit(1)
                            Spacer()
                            Text("\(Int(slice.value.rounded()))%")
                                .font(.caption.bold().monospacedDigit())
                        }
                    }
                }
            }
            if let draw = game.assortmentDraw(for: store) {
                Divider()
                HStack(alignment: .top) {
                    MetricView(title: "展示中の在庫", value: "\(draw.displayedStock)台")
                    MetricView(title: "品ぞろえの集客", value: "+\(Int((draw.localLift * 100).rounded()))%")
                    MetricView(title: "他地区から", value: String(format: "週%.1f人", draw.wideAreaVisitors))
                }
                Text(draw.displayedStock <= 30
                     ? "展示が10台を超えると地区内の集客が伸び、30台を超えると他地区からも来店します。"
                     : "展示台数を増やすほど集客は伸びますが、伸び方はだんだん小さくなります。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .gameCard()
    }
}

private struct MarketConditionsPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let plot: LandPlot
    let campaign: (Int, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let weeklyDemand = game.marketForecastRange(
                value: game.weeklyBuyerPool(in: plot.district),
                storeID: store.id
            )
            SectionTitle(title: "市況")
            HStack {
                ProposalMetric(
                    title: "地区の1週間の需要",
                    value: "\(weeklyDemand.lowerBound)〜\(weeklyDemand.upperBound)人"
                )
            }

            Divider()
            Text("販促").font(.subheadline.bold())
            HStack(spacing: 10) {
                CampaignCard(
                    title: "地域SNS広告",
                    detail: "+60万円/月",
                    icon: "wifi",
                    color: .blue
                ) {
                    campaign(60, "地域SNS広告を開始しました")
                }
                CampaignCard(
                    title: "ロードサイド看板",
                    detail: "+100万円/月",
                    icon: "signpost.right.fill",
                    color: GameTheme.orange
                ) {
                    campaign(100, "幹線道路に大型看板を設置しました")
                }
            }
            if let sale = store.inventorySaleCampaign {
                Label(
                    "\(sale.tier.name)在庫セール・残り\(sale.remainingWeeks)週"
                        + "・来客\(String(format: "%.1f", sale.tier.trafficMultiplier))倍"
                        + "・成約+\(Int(sale.tier.closeBonus * 100))pt",
                    systemImage: "tag.fill"
                )
                .font(.caption.bold())
                .foregroundStyle(GameTheme.orange)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text("4週間の在庫セール").font(.caption.bold())
                    HStack(spacing: 7) {
                        ForEach(InventorySaleTier.allCases) { tier in
                            Button {
                                _ = game.startInventorySaleCampaign(
                                    storeID: store.id,
                                    tier: tier
                                )
                            } label: {
                                VStack(spacing: 2) {
                                    Text(tier.name).font(.caption2.bold())
                                    Text(
                                        "来客\(String(format: "%.1f", tier.trafficMultiplier))倍"
                                    )
                                    .font(.system(size: 9, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.gameSecondary)
                            .tint(GameTheme.orange)
                            .disabled(
                                !game.canStartInventorySaleCampaign(
                                    storeID: store.id,
                                    tier: tier
                                )
                            )
                        }
                    }
                    Text(
                        store.inventorySaleCooldownWeeks > 0
                            ? "再開催まで\(store.inventorySaleCooldownWeeks)週"
                            : "販売可能在庫が店舗容量の40%以上で開始できます"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .gameCard()
    }
}

private struct ProcurementPanel: View {
    @EnvironmentObject private var game: GameEngine
    @State private var showProcurementInstructionEditor = false
    @State private var showStorePurchasePolicyEditor = false
    let store: Store
    let plot: LandPlot

    var body: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    SectionTitle(title: "店舗買取方針")
                    Spacer()
                    Button("方針を設定") { showStorePurchasePolicyEditor = true }
                        .font(.caption.bold())
                }
                let policy = store.storePurchasePolicy
                HStack {
                    MetricView(title: "週間予算", value: policy.weeklyBudget.currency)
                    MetricView(title: "最低粗利", value: "\(policy.minimumGrossProfit.currency)／台")
                    MetricView(title: "今週残り", value: policy.remainingBudget.currency)
                }
                Text(policy.categories.isEmpty
                    ? "対象車両なし"
                    : policy.modelIDs.isEmpty
                        ? "対象：\(policy.categories.sorted { $0.name < $1.name }.map(\.name).joined(separator: "、"))"
                        : "対象車種：\(policy.modelIDs.compactMap { VehicleCatalog.entry(id: $0)?.fullName }.sorted().joined(separator: "、"))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .gameCard()

            HStack {
                Spacer()
                Button("AA指示を追加") { showProcurementInstructionEditor = true }
                    .buttonStyle(.gamePrimary)
                    .tint(GameTheme.teal)
                    .font(.caption.bold())
            }
            ProcurementInstructionPanel(store: store, showCreate: $showProcurementInstructionEditor)

            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(
                    title: "共有法人案件",
                    subtitle: "法人放出は複数台一括。応募には法人窓口が必要です"
                )
                if !store.facilities.contains(.corporateDesk) {
                    Label("応募には法人窓口が必要です", systemImage: "building.2.fill")
                        .font(.caption2).foregroundStyle(.secondary)
                } else if game.corporateOpportunities.filter({ !$0.resolved }).isEmpty {
                    Text("現在募集中の案件はありません").font(.caption2).foregroundStyle(.secondary)
                } else {
                    ForEach(game.corporateOpportunities.filter { !$0.resolved }) { opportunity in
                        CorporateOpportunityRow(opportunity: opportunity, store: store)
                    }
                }
            }
            .gameCard()
        }
        .sheet(isPresented: $showStorePurchasePolicyEditor) {
            StorePurchasePolicyEditor(storeID: store.id)
        }
    }
}

private struct CorporateOpportunityRow: View {
    @EnvironmentObject private var game: GameEngine
    let opportunity: CorporateOpportunity
    let store: Store
    @State private var unitPrice: Int

    init(opportunity: CorporateOpportunity, store: Store) {
        self.opportunity = opportunity
        self.store = store
        _unitPrice = State(initialValue: opportunity.unitPrice)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(opportunity.kind.name, systemImage: opportunity.kind == .fleetDisposal ? "truck.box.fill" : "building.2.fill")
                    .font(.caption.bold())
                Spacer()
                Text("締切 次週").font(.caption2.bold()).foregroundStyle(GameTheme.orange)
            }
            Text("\(opportunity.vehicleName) \(opportunity.count)台・\(opportunity.purpose.name)用途・基準\(opportunity.unitPrice.currency)/台")
                .font(.caption2).foregroundStyle(.secondary)
            if let year = opportunity.modelYear, let mileage = opportunity.mileage {
                Text("\(year)年・\(mileage.formatted())km・状態\(Int((opportunity.quality * 100).rounded()))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Stepper(value: $unitPrice, in: max(10, opportunity.unitPrice * 60 / 100)...opportunity.unitPrice * 140 / 100, step: 5) {
                Text(opportunity.kind == .fleetDisposal ? "買取提示 \(unitPrice.currency)/台" : "販売提案 \(unitPrice.currency)/台")
                    .font(.caption.bold())
            }
            if let gross = game.corporateDisposalExpectedGrossProfit(
                for: opportunity,
                unitPrice: unitPrice,
                storeID: store.id
            ) {
                let retail = gross + unitPrice
                let margin = Int((Double(gross) / Double(max(1, retail)) * 100).rounded())
                Label(
                    "相場価格指示での予測粗利 \(gross.currency)/台（\(margin)%）",
                    systemImage: gross >= 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                )
                .font(.caption2.bold())
                .foregroundStyle(gross >= 0 ? GameTheme.teal : GameTheme.danger)
            }
            Button(opportunity.playerStoreID == store.id ? "提案を更新" : "この店舗で応募") {
                _ = game.submitCorporateBid(opportunityID: opportunity.id, storeID: store.id, unitPrice: unitPrice)
            }
            .buttonStyle(.gameSecondary).font(.caption.bold())
        }
        .padding(9)
        .background(GameTheme.cream)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct VehicleCatalogPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let district: DistrictKind
    @State private var selectedCategory: VehicleCategory?
    @State private var selectedOrigin: VehicleOrigin?
    @State private var selectedPowertrain: VehiclePowertrain?

    private var models: [VehicleCatalogEntry] {
        game.availableVehicleCatalog.filter {
            (selectedCategory == nil || $0.category == selectedCategory) &&
            (selectedOrigin == nil || $0.origin == selectedOrigin) &&
            (selectedPowertrain == nil || $0.powertrain == selectedPowertrain)
        }
    }

    var body: some View {
        let models = self.models
        let displayedModels = models.prefix(36)
        let lastID = displayedModels.last?.id
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "車両市場カタログ")
            HStack(spacing: 8) {
                Picker("カテゴリ", selection: $selectedCategory) {
                    Text("全カテゴリ").tag(Optional<VehicleCategory>.none)
                    ForEach(VehicleCategory.allCases) { category in
                        Label(category.name, systemImage: category.icon).tag(Optional(category))
                    }
                }
                .pickerStyle(.menu)
                Picker("産地", selection: $selectedOrigin) {
                    Text("全産地").tag(Optional<VehicleOrigin>.none)
                    ForEach(VehicleOrigin.allCases) { origin in
                        Label(origin.name, systemImage: origin.icon).tag(Optional(origin))
                    }
                }
                .pickerStyle(.menu)
                Picker("動力", selection: $selectedPowertrain) {
                    Text("全動力").tag(Optional<VehiclePowertrain>.none)
                    ForEach(VehiclePowertrain.allCases) { powertrain in
                        Label(powertrain.name, systemImage: powertrain.icon).tag(Optional(powertrain))
                    }
                }
                .pickerStyle(.menu)
            }

            if let nextRelease = game.nextNewVehicleRelease {
                Label("新車発売：\(nextRelease.fullName)（\(nextRelease.powertrain.name)）まであと\(nextRelease.launchTurn - game.turn)週", systemImage: "sparkles")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let waiting = game.newCarsAwaitingUsedMarket.first {
                Label("中古流通待ち：\(waiting.fullName)はあと\(waiting.usedMarketTurn - game.turn)週。流通初期は希少・高値", systemImage: "clock.arrow.circlepath")
                    .font(.caption2).foregroundStyle(GameTheme.orange)
            }

            ForEach(displayedModels) { model in
                CatalogVehicleRow(model: model, store: store, district: district)
                if model.id != lastID { Divider() }
            }
            if models.count > displayedModels.count {
                Text("条件に一致する残り\(models.count - displayedModels.count)車種は、カテゴリまたは動力で絞り込むと表示できます。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .gameCard()
    }
}

private struct CatalogVehicleRow: View {
    @EnvironmentObject private var game: GameEngine
    let model: VehicleCatalogEntry
    let store: Store
    let district: DistrictKind

    private var marketIndex: Double { game.catalogMarketIndex(for: model, in: district) }
    private var trend: Int { game.catalogPriceTrendPercent(for: model, in: district) }
    private var hasResearcher: Bool { game.hasMarketResearcher(storeID: store.id) }
    private var color: Color { marketIndex >= 1.12 ? GameTheme.teal : marketIndex >= 0.82 ? .blue : GameTheme.orange }
    private var powertrainColor: Color {
        switch model.powertrain {
        case .gasoline: return .orange
        case .hybrid: return GameTheme.teal
        case .electric: return .blue
        case .diesel: return .gray
        }
    }
    private var status: String {
        marketIndex >= 1.28 ? "需要が非常に強い" : marketIndex >= 1.12 ? "需要が強い" : marketIndex >= 0.82 ? "安定" : "弱含み"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                CarIllustration(modelID: model.id, category: model.category).frame(width: 82, height: 58)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: model.powertrain.icon).font(.caption.bold()).foregroundStyle(powertrainColor)
                            .padding(3).background(.white, in: Circle()).accessibilityLabel(model.powertrain.name)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.maker)
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(model.modelName)
                            .font(.subheadline.bold())
                            .fixedSize(horizontal: false, vertical: true)
                        Text(model.origin.shortName)
                            .font(.system(size: 8, weight: .black))
                            .foregroundStyle(model.origin == .imported ? .white : GameTheme.navy)
                            .padding(.horizontal, 5).padding(.vertical, 3)
                            .background(model.origin == .imported ? Color.purple : GameTheme.navy.opacity(0.10))
                            .clipShape(Capsule())
                    }
                    Text(model.classicProductionYears.map { "\(model.category.name)・\($0.lowerBound)〜\($0.upperBound)年製" } ?? model.category.name)
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if hasResearcher {
                    VStack(alignment: .trailing, spacing: 2) {
                    Label(status, systemImage: trend >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption2.bold()).foregroundStyle(color)
                    Text("価格 \(trend >= 0 ? "+" : "")\(trend)%")
                        .font(.caption2.bold().monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 6) {
                if model.isRareClassic {
                    CapsuleLabel(text: "希少旧車", color: GameTheme.orange, icon: "star.circle.fill")
                } else if model.isPopularCustomBase {
                    CapsuleLabel(text: "カスタム人気", color: .purple, icon: "paintbrush.fill")
                }
                if !model.isRareClassic && game.turn - model.usedMarketTurn <= 3 {
                    CapsuleLabel(text: "中古流入", color: GameTheme.orange, icon: "arrow.triangle.2.circlepath")
                }
            }
            HStack {
                ProposalMetric(title: "新車販売価格", value: model.referenceRetailPrice.currency)
                if hasResearcher {
                    ProposalMetric(title: "仕入価格相場", value: game.catalogWholesalePrice(for: model, in: district).currency)
                    ProposalMetric(title: "販売価格相場", value: game.catalogRetailPrice(for: model, in: district).currency)
                }
            }
            if model.launchTurn > 0 {
                Label("中古流通量 \(Int(game.usedMarketSupplyFactor(for: model) * 100))%（発売から\(max(0, game.turn - model.launchTurn))週）", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct ShareSlice: Identifiable {
    var id: String { name }
    let name: String
    let value: Double
    let color: Color
}

private struct CampaignCard: View {
    let title: String
    let detail: String
    let icon: String
    let color: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.title2).foregroundStyle(color)
                Text(title).font(.caption.bold()).multilineTextAlignment(.center)
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, minHeight: 102).background(color.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 13))
        }.buttonStyle(.plain)
    }
}

private struct StoreFinancePanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let update: (Store) -> Void
    let openSettings: () -> Void

    private var facilityStatus: (text: String, icon: String, color: Color)? {
        if let remaining = store.openingMonthsRemaining {
            return (
                "建設中・完成まで\(remaining)週間",
                "hammer.fill",
                GameTheme.orange
            )
        }
        if let remaining = store.renovationMonthsRemaining,
           let target = store.pendingType {
            return (
                "\(target.name)へ改装中・完成まで\(remaining)週間",
                "wrench.and.screwdriver.fill",
                GameTheme.orange
            )
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 14) {
            StorePerformanceSummary(store: store)
            VStack(alignment: .leading, spacing: 13) {
                SectionTitle(title: "店舗方針", subtitle: "社員運用時もこの指示に沿って業務を行います")
                PolicySlider(value: store.priceIndex, range: 0.90...1.10, step: 0.01, tint: GameTheme.teal,
                             commit: { binding(\.priceIndex).wrappedValue = $0 }) { price in
                    Text(priceInstructionText(price)).font(.subheadline.bold())
                }
                .id("price-\(store.id)")
                HStack {
                    Text("−10%").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("相場").font(.caption2.bold()).foregroundStyle(GameTheme.teal)
                    Spacer()
                    Text("＋10%").font(.caption2).foregroundStyle(.secondary)
                }
                Text("社員は設定価格で商談します。高めに設定すると予算を超えやすく、来店も減ります。")
                    .font(.caption2).foregroundStyle(.secondary)
                Divider()
                PolicySlider(value: Double(store.advertising), range: 0...500, step: 20, tint: GameTheme.orange,
                             commit: { binding(\.advertising).wrappedValue = Int($0) }) { budget in
                    Text("広告予算  \(Int(budget).currency)/月").font(.subheadline.bold())
                }
                .id("budget-\(store.id)")
                Text("広告で販売客と買取客を呼び込みます。調査担当の広告分析は広告を出した分だけに効きます。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Divider()
                Stepper("商品化目標品質  \(store.automaticServiceTargetQuality)", value: binding(\.automaticServiceTargetQuality), in: 70...95, step: 5)
                Picker("ベイ満杯時", selection: binding(\.workshopOverflowPolicy)) {
                    ForEach(WorkshopOverflowPolicy.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
            }
            .gameCard()

            OperationControlCard(store: store, update: update)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle(title: "店舗・設備")
                    Spacer()
                    Button(action: openSettings) {
                        Label("詳細", systemImage: "wrench.and.screwdriver.fill")
                    }
                    .buttonStyle(.gamePrimary)
                    .tint(GameTheme.navy)
                    .font(.caption.bold())
                }
                HStack {
                    MetricView(title: "店舗", value: store.type.name)
                    MetricView(title: "区画", value: "\(store.plotIDs.count)区画")
                    MetricView(title: "施設", value: "\(store.facilities.count)")
                }
                if let facilityStatus {
                    Label(facilityStatus.text, systemImage: facilityStatus.icon)
                        .font(.caption.bold())
                        .foregroundStyle(facilityStatus.color)
                }
                if store.facilities.isEmpty {
                    Text("設置施設なし")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 140), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(store.facilities.sorted(by: { $0.name < $1.name })) { facility in
                            Label(facility.name, systemImage: facility.icon)
                                .font(.caption.bold())
                                .foregroundStyle(GameTheme.teal)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(GameTheme.teal.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
            }
            .gameCard()
        }
    }

    private func binding<Value>(
        _ keyPath: WritableKeyPath<Store, Value>
    ) -> Binding<Value> {
        Binding(
            get: { store[keyPath: keyPath] },
            set: { value in
                guard var changed = game.stores.first(where: { $0.id == store.id }) else { return }
                changed[keyPath: keyPath] = value
                update(changed)
            }
        )
    }

    private func priceInstructionText(_ price: Double) -> String {
        let percent = Int(((price - 1) * 100).rounded())
        if percent == 0 { return "価格指示  相場" }
        return "価格指示  \(percent > 0 ? "＋" : "−")\(abs(percent))%"
    }
}
