import SwiftUI
import Charts

private func assessmentRangeText(_ range: ClosedRange<Int>) -> String {
    range.lowerBound == range.upperBound
        ? "\(range.lowerBound)"
        : "\(range.lowerBound)〜\(range.upperBound)"
}

@MainActor private func conditionCells(_ estimate: VehicleConditionEstimate) -> [SpecCell] {
    [SpecCell("外装", assessmentRangeText(estimate.exterior)),
     SpecCell("内装", assessmentRangeText(estimate.interior)),
     SpecCell("機関", estimate.mechanical.map(assessmentRangeText) ?? "不明")]
}

/// 客の希望。条件が増えても、1つずつ枠に分けて見せる。
@MainActor private func requirementCells(_ lead: BuyerLead) -> [SpecCell] {
    var cells = [SpecCell("使い道", lead.shoppingPurpose),
                 SpecCell("年式", lead.minimumModelYear > 0 ? "\(String(lead.minimumModelYear))年式以降" : "こだわらない")]
    if let grade = lead.desiredGrade { cells.append(SpecCell("仕上げ", "\(grade.name(for: lead.desiredProductKind))以上")) }
    if lead.maximumMileage != .max { cells.append(SpecCell("走行距離", "\(lead.maximumMileage.formatted())km以内")) }
    return cells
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
    case auction = "仕入れ"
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
    var onWorkspace: (Bool) -> Void = { _ in }
    @State private var panel = StorePanel.initial
    @State private var showSettings = false
    @State private var showSurvey = false
    @State private var showSignboard = false

    var body: some View {
        if let store = game.stores.first(where: { $0.id == storeID }),
           let plot = game.plot(id: store.plotID) {
            VStack(spacing: 14) {
                StoreSceneHeader(store: store) { panel = .details }
                GuideInlineCard(showing: [.research, .firstBid, .bidResult, .stockUp, .openStore, .negotiate, .buying, .service, .agedStock, .advertising, .staffing, .staffWork], perform: guideShortcut)
                if store.isOperational {
                    operations(store)
                } else if game.isPreparingToOpen {
                    preparation(store)
                } else {
                    StoreConstructionPanel(store: store, plot: plot) { showSettings = true }
                }
            }
            .storeNavigationBar()
            .navigationDestination(item: $panel) { page in
                StoreWorkspace(storeID: storeID, page: page)
            }
            .sheet(isPresented: $showSettings) { StoreSettingsView(storeID: storeID) }
            .sheet(isPresented: $showSurvey) { MarketSurveyView(storeID: storeID) }
            .sheet(isPresented: $showSignboard) { SignboardSheet(storeID: storeID) }
            .onAppear(perform: applyGuidePanelRequest)
            .onChange(of: panel) { _, page in onWorkspace(page != nil) }
            .onChange(of: game.guideStorePanelRequest) { _, _ in applyGuidePanelRequest() }
        }
    }

    /// 開店までの8週間の画面。仕入れと整備だけができる。
    private func preparation(_ store: Store) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: textSize.isAccessibilitySize ? 1 : 2)
        return VStack(alignment: .leading, spacing: 11) {
            OpeningProgressCard(store: store)
            LazyVGrid(columns: columns, spacing: 11) {
                action("仕入れ", "入札中 \(game.bidReservations.count)台", .auction, "ActionAuction")
                action("在庫・整備", "\(store.inventoryCount) / \(store.type.capacity)台", .inventory, "ActionService")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)) {
                shortcut("周りの調査", "map.fill") { showSurvey = true }
                shortcut("看板", "signpost.right.fill") { showSignboard = true }
                shortcut("設備", "wrench.and.screwdriver.fill") { showSettings = true }
            }
            .gameCard(padding: 7)
        }
        .foregroundStyle(GameTheme.ink)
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
            LazyVGrid(columns: columns, spacing: 11) {
                action("販売", "来店 \(buyers)組", .sales, "ActionSales")
                action("買取", "査定 \(sellers)件", .purchases, "ActionPurchase")
                action("在庫・整備", orders > 0 ? "持ち込み \(orders)件" : "\(store.inventoryCount) / \(store.type.capacity)台", .inventory, "ActionService")
                action("仕入れ", open > 0 ? "空き \(open)台" : "空きなし", .auction, "ActionAuction")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: textSize.isAccessibilitySize ? 2 : 5)) {
                shortcut("看板", "signpost.right.fill") { showSignboard = true }
                shortcut("店員", "person.3.fill") { panel = .team }
                shortcut("市場", "chart.pie.fill") { panel = .market }
                shortcut("経営", "chart.line.uptrend.xyaxis") { panel = .finance }
                shortcut("設備", "wrench.and.screwdriver.fill") { showSettings = true }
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

    /// 開店前の案内のうち、この画面の中で開けるもの。
    private var guideShortcut: ((GuideAction) -> Void)? {
        guard game.isPreparingToOpen else { return nil }
        switch game.currentGuideLesson?.action {
        case .openMarketSurvey: return { _ in showSurvey = true }
        case .openStore(panel: .auction): return { _ in panel = .auction }
        default: return nil
        }
    }

    private func applyGuidePanelRequest() {
        guard let request = game.guideStorePanelRequest else { return }
        let isOperational = game.stores.first(where: { $0.id == storeID })?.isOperational == true
        if isOperational || (game.isPreparingToOpen && [.store, .auction, .inventory].contains(request)) {
            switch request {
            case .store: panel = nil
            case .sales: panel = .sales
            case .purchases: panel = .purchases
            case .auction: panel = .auction
            case .inventory: panel = .inventory
            case .team: panel = .team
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
                                GuideInlineCard(showing: [.negotiate])
                                ManualSalesPanel(store: store)
                            case .purchases:
                                GuideInlineCard(showing: [.buying])
                                PurchaseCasesPanel(storeID: storeID)
                            case .inventory:
                                GuideInlineCard(showing: [.service, .agedStock])
                                CustomerOrdersCard(storeID: storeID)
                                UpcomingInspectionsNote(store: store)
                                StoreInventoryPanel(store: store)
                            case .auction:
                                GuideInlineCard(showing: [.firstBid, .bidResult, .stockUp, .buying])
                                AuctionContent(storeID: storeID)
                            case .team:
                                GuideInlineCard(showing: [.staffing, .staffWork])
                                StoreTeamPanel(store: store, update: game.updateStore)
                            case .market:
                                MarketPanel(store: store, plot: plot)
                            case .finance:
                                GuideInlineCard(showing: [.advertising])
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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("地図へ") { game.returnToMap() }.foregroundStyle(.white) }
        }
        .storeNavigationBar()
        .navigationBarTitleDisplayMode(.inline)
        .background(GameTheme.cream)
        .sheet(isPresented: $showSettings) { StoreSettingsView(storeID: storeID) }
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


private struct StoreConstructionPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let plot: LandPlot
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.idleReason == .suspended {
                SectionTitle(title: "休業中", subtitle: "費用の一部はかかり続けます。再開すると、次の週から客が来ます")
                HStack {
                    MetricView(title: "休業中の費用", value: "月\(game.monthlyIdleCost(for: store).cash.currency)")
                    MetricView(title: "在庫", value: "\(store.inventoryCount)台")
                }
                Button { _ = game.reopenStore(store.id) } label: {
                    Text("営業を再開する").frame(maxWidth: .infinity)
                }.buttonStyle(.gamePrimary).tint(GameTheme.navy)
            } else {
            SectionTitle(title: store.idleReason == .relocating ? "移転中" : "開店準備中", subtitle: "建設が完了すると販売と買取を開始します")
            ProgressView(value: progress)
                .tint(GameTheme.orange)
            HStack {
                MetricView(title: "完成まで", value: "\(remaining)週間", tint: GameTheme.orange)
                MetricView(title: "店舗タイプ", value: store.type.name, tint: GameTheme.teal)
            }
            Label("開店前に設備と人員を確認できます。価格と広告は、開店後に「経営」で決めます。", systemImage: "info.circle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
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
                            if VehicleCatalog.entry(id: item.modelID)?.isRareClassic == true {
                                CapsuleLabel(text: "希少旧車", color: GameTheme.orange)
                            }
                        }
                        if item.lotCount > 1 {
                            Label("法人放出 \(item.lotCount)台一括・希望額と査定額、販売価格、修繕費は1台あたり", systemImage: "building.2.fill")
                                .font(.caption2.bold()).foregroundStyle(GameTheme.orange)
                        }
                        DisclosureGroup {
                            VStack(spacing: 7) {
                                SpecGrid([
                                    SpecCell("車種", item.category.name),
                                    SpecCell("年式", "\(String(item.modelYear))年"),
                                    SpecCell("走行距離", "\(item.mileage.formatted())km")
                                ], conditionCells(assessment.condition))
                                SpecGrid([
                                    SpecCell("販売予想", saleForecastText),
                                    game.purchaseProjectPreview(for: item).map {
                                        SpecCell($0.outsourced ? "仕上げ費用（外注）" : "仕上げ費用（自社）", $0.cost.currency)
                                    } ?? SpecCell("推定修繕費", repairText),
                                    SpecCell(item.suggestedProjectKind == nil ? "推定粗利（計）" : "仕上げ後の粗利（計）",
                                             grossProfit.currency, tint: grossProfit >= 0 ? GameTheme.teal : GameTheme.danger)
                                ])
                            }.padding(.top, 7)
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
                                SpecGrid([
                                    SpecCell("すすめる仕上げ", project.name, tint: .purple),
                                    SpecCell("仕上げずに売る場合の粗利", item.asIsExpectedGrossProfit.currency,
                                             tint: item.asIsExpectedGrossProfit >= 0 ? GameTheme.teal : GameTheme.danger)
                                ], columns: 2)
                            }
                            Text("買い取ると、現金と工房の枠があれば自動で始めます。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if project == .refurbishment, assessment.detectedFault != MechanicalFaultSeverity.none {
                                Text(assessment.detectedFault == nil
                                     ? "故障も一緒に直します。故障が見つかると、修理費が加わります。"
                                     : "故障も一緒に直します。修理費は仕上げ費用に入っています。")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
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
                            SpecGrid([
                                SpecCell("競合の店", game.competitorName(for: rival.competitorID)),
                                SpecCell("競合の提示目安", "\(rival.price.currency)/台")
                            ], columns: 2)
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

    /// 加工中の車と、その加工。
    private func projects(at storeID: UUID) -> [UUID: WorkshopProjectKind] {
        let inventory = game.stores.first { $0.id == storeID }?.inventory ?? []
        return Dictionary(uniqueKeysWithValues: inventory.compactMap { unit in unit.workshopProject.map { (unit.id, $0.kind) } })
    }

    private func submitOffer(_ item: PurchaseCase, percent: Int) {
        let before = projects(at: item.storeID)
        let outcome = game.negotiatePurchaseCase(item.id, offerPercent: percent)
        if case .unavailable = outcome {} else { game.recordGuide(.buying) }
        switch outcome {
        case let .purchased(price):
            // 一括の買取でも見落とさないよう、買う前になかった加工を探す。
            let started = projects(at: item.storeID).first { before[$0.key] == nil }?.value
            var lines = ["\(item.lotCount)台を合計\(price.currency)で買取成立しました。"]
            if let issue = item.revealedIssue {
                lines.append("\(issue.name)を告知する在庫として追加しました。")
            } else if started == nil {
                lines.append("現状のまま在庫へ追加しました。")
            }
            if let started { lines.append("\(started.name)を始めました。") }
            message = lines.joined()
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
                                Text(item.suggestedProjectKind == nil ? "粗利" : "仕上げ後の粗利").font(.caption2.bold())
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
                Label("今週のお客様への対応はありません。次週の来店には広告や口コミ、立地、在庫構成が影響します。", systemImage: "person.crop.circle.badge.questionmark")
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
            CustomerPager(storeID: store.id, leads: leads, opening: lead.id) { leadID, inventoryID, strategy, acceptTradeIn in
                negotiate(leadID: leadID, inventoryID: inventoryID, strategy: strategy, acceptTradeIn: acceptTradeIn)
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
        game.recordGuide(.negotiate)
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

/// 来ているお客様を、横スワイプか上の矢印で行き来する。車を選んだ後の価格の画面では、お客様は替わらない。
private struct CustomerPager: View {
    @Environment(\.dismiss) private var dismiss
    let storeID: UUID
    let negotiate: (UUID, UUID, SaleNegotiationStrategy, Bool) -> Void
    /// 開いた時の並び。見ている間に順番が変わらないようにする。
    @State private var leads: [BuyerLead]
    @State private var current: UUID
    @State private var offer: Offer?

    fileprivate struct Offer: Hashable {
        let leadID: UUID
        let inventoryID: UUID
    }

    init(storeID: UUID, leads: [BuyerLead], opening: UUID, negotiate: @escaping (UUID, UUID, SaleNegotiationStrategy, Bool) -> Void) {
        self.storeID = storeID
        self.negotiate = negotiate
        _leads = State(initialValue: leads)
        _current = State(initialValue: opening)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if leads.count > 1 {
                    PagerHeader(noun: "お客様", ids: leads.map(\.id), current: $current)
                }
                TabView(selection: $current) {
                    ForEach(leads) { lead in
                        CustomerRequestPage(storeID: storeID, lead: lead) { offer = Offer(leadID: lead.id, inventoryID: $0) }
                            .tag(lead.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .background(GameTheme.cream)
            .navigationTitle("車両提案")
            .storeNavigationBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() }.foregroundStyle(.white) } }
            .navigationDestination(item: $offer) { offer in
                if let lead = leads.first(where: { $0.id == offer.leadID }) {
                    SalePricingPage(storeID: storeID, lead: lead, inventoryID: offer.inventoryID) { strategy, acceptTradeIn in
                        negotiate(lead.id, offer.inventoryID, strategy, acceptTradeIn)
                        dismiss()
                    }
                }
            }
        }
    }
}

/// 「2 / 8」と、前後の矢印。横スワイプで送る画面の上に置く。
private struct PagerHeader: View {
    let noun: String
    let ids: [UUID]
    @Binding var current: UUID

    private var index: Int { ids.firstIndex(of: current) ?? 0 }

    var body: some View {
        HStack {
            step("前の\(noun)", "chevron.left", by: -1)
            Spacer(minLength: 0)
            Text("\(index + 1) / \(ids.count)").font(.subheadline.bold().monospacedDigit())
                .accessibilityLabel("\(ids.count)件のうち\(index + 1)件目")
            Spacer(minLength: 0)
            step("次の\(noun)", "chevron.right", by: 1)
        }
        .foregroundStyle(GameTheme.hudTop)
        .padding(.horizontal, 8)
        .background(GameTheme.panel)
    }

    private func step(_ title: String, _ icon: String, by offset: Int) -> some View {
        let target = index + offset
        return Button {
            if ids.indices.contains(target) { withAnimation { current = ids[target] } }
        } label: {
            Image(systemName: icon).font(.headline).frame(width: 52, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!ids.indices.contains(target))
        .opacity(ids.indices.contains(target) ? 1 : 0.25)
        .accessibilityLabel(title)
    }
}

/// 1人のお客様の希望と、提案できる車。
private struct CustomerRequestPage: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID
    let lead: BuyerLead
    let choose: (UUID) -> Void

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

    var body: some View {
        let inventory = proposals()
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                VStack(alignment: .leading, spacing: 0) {
                    CustomerConversation(lead: lead)
                    VStack(alignment: .leading, spacing: 8) {
                        SpecGrid(requirementCells(lead), columns: 2)
                        if let tradeIn = lead.tradeInVehicle {
                            SpecGrid([SpecCell("下取りしたい車", tradeIn.vehicleName),
                                      SpecCell("査定額", tradeIn.appraisedValue.currency, tint: GameTheme.teal)], columns: 2)
                        }
                        if let rival = lead.competitorOffer {
                            SpecGrid([SpecCell("比べている店", game.competitorName(for: rival.competitorID)),
                                      SpecCell("その店の価格", rival.price.currency),
                                      SpecCell("車の状態", "\(Int(rival.quality * 100))")])
                        }
                    }
                    .padding(11)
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
                            choose(batch.id)
                        } label: {
                            ShowroomCard(batch: batch, price: proposal.vehicle.price,
                                         badge: proposal.matches ? "条件ぴったり" : "代わりの" + batch.category.name,
                                         tint: proposal.matches ? GameTheme.teal : GameTheme.navy)
                        }
                        .buttonStyle(.gamePress)
                    }
                }
            }
            .padding(14)
        }
        .background(GameTheme.cream)
    }
}

/// 選んだ車の価格を決めて、商談する。
private struct SalePricingPage: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID
    let lead: BuyerLead
    let inventoryID: UUID
    let negotiate: (SaleNegotiationStrategy, Bool) -> Void
    @State private var strategy: SaleNegotiationStrategy = .holdPrice
    @State private var acceptTradeIn = false

    var body: some View {
        if let store = game.stores.first(where: { $0.id == storeID }),
           let vehicle = game.pricedInventory(for: store).first(where: { $0.batch.id == inventoryID }) {
            pricing(vehicle)
        } else {
            ContentUnavailableView("この車は提案できません", systemImage: "car")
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
                        SpecGrid([
                            SpecCell("車種", batch.category.name),
                            SpecCell("年式", "\(String(batch.modelYear))年"),
                            SpecCell("走行距離", "\(batch.mileage.formatted())km")
                        ], batch.condition.specCells, [
                            SpecCell("在庫期間", game.inventoryAgeLabel(for: batch)),
                            SpecCell("売価", vehicle.price.currency)
                        ]).padding(.top, 7)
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
                                    Text(tradeIn.vehicleName)
                                    SpecCell("査定額", tradeIn.appraisedValue.currency)
                                }
                            }
                        }
                        .tint(GameTheme.teal)
                        DisclosureGroup("下取り車の査定内容") {
                            SpecGrid([
                                SpecCell("年式", "\(String(tradeIn.modelYear))年"),
                                SpecCell("走行距離", "\(tradeIn.mileage.formatted())km"),
                                SpecCell("推定修繕費", "\(assessment.repairCostRange.lowerBound.currency)〜\(assessment.repairCostRange.upperBound.currency)")
                            ], conditionCells(assessment.condition)).padding(.top, 5)
                        }
                        .tint(GameTheme.hudTop)
                        if acceptTradeIn {
                            if let trade {
                                SpecGrid([
                                    SpecCell("下取り額", trade.allowance.currency),
                                    SpecCell(trade.customerCashSettlement >= 0 ? "お客様が払う差額" : "店が払う差額",
                                             abs(trade.customerCashSettlement).currency),
                                    SpecCell("下取り車の粗利見込み", trade.expectedTradeInGrossProfit.currency)
                                ])
                            } else {
                                Text("下取り条件を計算できません").fontWeight(.bold)
                            }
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
                        negotiate(strategy, acceptTradeIn)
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
                SectionTitle(title: "展示場", subtitle: "\(store.type.capacity)台のうち\(store.inventoryCount)台を使用中")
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
            StockPager(cars: visibleInventory.map { StockReference(storeID: store.id, id: $0.id) }, opening: id)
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

struct StockReference: Hashable, Identifiable {
    let storeID: UUID
    let id: UUID
}

/// 車両詳細を、一覧の並び順のまま横に送って見る画面。並びは開いた時のまま変えない。
struct StockPager: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    @State private var cars: [StockReference]
    @State private var current: UUID

    init(cars: [StockReference], opening: UUID) {
        _cars = State(initialValue: cars)
        _current = State(initialValue: opening)
    }

    var body: some View {
        VStack(spacing: 0) {
            if cars.count > 1 {
                PagerHeader(noun: "車", ids: cars.map(\.id), current: $current)
            }
            TabView(selection: $current) {
                ForEach(cars) { car in
                    StockDetail(storeID: car.storeID, inventoryID: car.id) { dismiss() }.tag(car.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(GameTheme.cream)
        .navigationTitle("車両詳細")
        .navigationBarTitleDisplayMode(.inline)
        .storeNavigationBar()
        .onChange(of: current) { seen, _ in recordAgedStock(seen) }
        .onDisappear { recordAgedStock(current) }
    }

    /// 長く残っている車を見終えたら、売れ残りの案内を終える。
    private func recordAgedStock(_ id: UUID) {
        guard let car = cars.first(where: { $0.id == id }),
              let batch = game.stores.first(where: { $0.id == car.storeID })?.inventory.first(where: { $0.id == id }),
              game.inventoryAgeWeeks(for: batch) >= GameTuning.Guide.agedStockWeeks else { return }
        game.recordGuide(.agedStock)
    }
}

private struct StockDetail: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID
    let inventoryID: UUID
    /// 出品してこの車が店からなくなった時に呼ぶ。
    let removed: () -> Void
    @State private var selectedJob: WorkshopProjectKind?
    @State private var showResult = false
    @State private var confirmConsignment = false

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
                        SpecGrid([
                            SpecCell("車種", batch.category.name),
                            SpecCell("年式", "\(String(batch.modelYear))年"),
                            SpecCell("走行距離", "\(batch.mileage.formatted())km"),
                            SpecCell("在庫番号", "#\(batch.id.uuidString.prefix(4).uppercased())"),
                            SpecCell("在庫期間", game.inventoryAgeLabel(for: batch))
                        ])
                        SpecGrid([
                            SpecCell("仕入れ価格", batch.averageCost.currency),
                            SpecCell("販売目安", game.manualSaleQuote(storeID: storeID, inventoryID: batch.id)?.price.currency ?? "—", tint: GameTheme.teal)
                        ], columns: 2)
                        if !batch.isReserved && !batch.isInWorkshop && game.inventoryAgeWeeks(for: batch) >= GameTuning.Guide.agedStockWeeks {
                            let quote = game.consignmentQuote(for: batch, store: store)
                            let retail = game.manualSaleQuote(storeID: storeID, inventoryID: batch.id)?.price ?? 0
                            Label("在庫の入れ替えを検討", systemImage: "clock.arrow.circlepath")
                                .font(.caption.bold()).foregroundStyle(GameTheme.orange)
                            SpecGrid([
                                SpecCell("3%引きの粗利目安", (retail * 97 / 100 - batch.averageCost).currency),
                                SpecCell("AA出品の損益目安", (quote.proceeds - batch.averageCost).currency)
                            ], columns: 2)
                            Text("店頭の見積もりは表示価格が基準です。AAは手数料込みで、流札の可能性があります。")
                                .font(.caption).foregroundStyle(.secondary)
                            Button { confirmConsignment = true } label: {
                                Label("業者オークションへ1台出品", systemImage: "arrow.up.forward.square").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.gameSecondary).tint(.indigo)
                            .disabled(!store.isOperational)
                            .confirmationDialog("この車を業者オークションへ出品しますか？", isPresented: $confirmConsignment, titleVisibility: .visible) {
                                Button("手取り約\(quote.proceeds.currency)で出品") {
                                    if game.consignInventory(storeID: storeID, inventoryID: batch.id) {
                                        game.recordGuide(.agedStock)
                                        removed()
                                    }
                                }
                                Button("キャンセル", role: .cancel) {}
                            } message: {
                                Text("結果は次の週に分かります。売れなかった車は店に戻ります。")
                            }
                        }
                        if batch.isRareClassic { Text("希少旧車").foregroundStyle(GameTheme.orange) }
                        if batch.productState != .stock {
                            SpecGrid([SpecCell("仕様", batch.productState.name, tint: GameTheme.teal)],
                                     (batch.productGrade.map { [SpecCell("仕上げ", $0.name(for: game.marketProductKind(for: batch)), tint: GameTheme.teal)] } ?? []),
                                     columns: 2)
                        }
                        if let planned = batch.dispositionPlan.plannedProject, !batch.isInWorkshop, batch.productState != planned.productState {
                            Text("加工予定：\(batch.dispositionPlan.name)").foregroundStyle(.purple)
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

/// 店の名前、様子、使えるお金と工数。店の建物は後ろの地図で見えるので、絵は重ねない。
private struct StoreSceneHeader: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let details: () -> Void
    @State private var showRename = false
    @State private var nameDraft = ""

    @ViewBuilder private var status: some View {
        if let remaining = store.renovationMonthsRemaining {
            CapsuleLabel(text: "改装中・あと\(remaining)週", color: GameTheme.orange, icon: "hammer.fill")
        } else if store.idleReason == .suspended {
            CapsuleLabel(text: "休業中", color: GameTheme.panelEdge, icon: "moon.zzz.fill")
        } else if store.isOperational {
            CapsuleLabel(text: store.trafficLevel.name, color: store.trafficLevel.color, icon: store.trafficLevel.icon)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        VStack(spacing: 0) {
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
                status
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
                SectionTitle(title: "口コミ")
                Spacer()
                Text(store.reviewRatingText).font(.system(size: 32, weight: .black, design: .rounded)).foregroundStyle(GameTheme.orange)
            }
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { star in
                    Image(systemName: Double(star) <= (store.reviewRating ?? 0) ? "star.fill" : "star")
                        .foregroundStyle(store.reviewCount == 0 ? .secondary : GameTheme.orange)
                }
                Text(store.reviewCount == 0 ? "口コミはまだありません" : "\(store.reviewCount)件の来店客評価")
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
        case delegation = "任せる範囲"
        case hiring = "採用"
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
    private var employeeServiceCapacity: Int {
        store.employees.filter { $0.assignment == .service }.reduce(0) { $0 + $1.weeklyWorkCapacity }
    }

    var body: some View {
        VStack(spacing: 14) {
            Picker("店員の管理", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            switch section {
            case .roster: roster
            case .delegation: DelegationPanel(store: store)
            case .hiring: hiring
            }
        }
        .onChange(of: section) { _, new in
            if new == .delegation { game.recordGuide(.staffWork) }
        }
    }

    private var roster: some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "店員の情報")
            HStack {
                MetricView(title: "在籍", value: "\(store.staff)名")
                MetricView(title: "月額給与", value: store.employeeMonthlyPayroll.currency)
                MetricView(title: "オーナー残り", value: "\(game.ownerRemainingWorkEffort)工数")
                MetricView(title: "社員総工数", value: "\(employeeSalesCapacity + employeeProcurementCapacity + employeeServiceCapacity)")
            }
            Text("担当は、店員の名前の下で選びます。担当を決めれば、次に週を進めた時からその人が仕事をします。担当を外すと、あなたの仕事に戻ります。")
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
                                Text(employee.rankName).font(.caption).foregroundStyle(.secondary)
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
                                Button("解雇（手当 \(game.severancePay(for: employee).currency)）", role: .destructive) { _ = game.fireEmployee(employee.id, from: store.id) }
                            } label: {
                                Label("育成・待遇", systemImage: "ellipsis.circle")
                                    .font(.caption.bold())
                            }
                        }
                        SpecGrid(payCells(employee))
                        Picker("担当", selection: Binding(
                            get: { employee.assignment },
                            set: { _ = game.assignEmployee(employee.id, at: store.id, to: $0) }
                        )) {
                            ForEach(EmployeeAssignment.allCases) { Label($0.name, systemImage: $0.icon).tag($0) }
                        }
                        .pickerStyle(.menu)
                        if employee.assignment == .unassigned || (employee.assignment == .procurement && game.isBuyingPaused(at: store)) { waitingNote(employee) }
                        else if employee.assignment == .procurement { buyingNote }
                        SpecGrid([
                            SpecCell("週の工数", "\(employee.weeklyWorkCapacity)"),
                            SpecCell("使った工数", "\(employee.currentWeekPerformance.workEffortUsed)"),
                            SpecCell("残り", "\(employee.remainingWorkEffort)", tint: GameTheme.orange)
                        ])
                        AbilityBar(name: "販売", value: employee.salesSkill, color: .blue)
                        AbilityBar(name: "仕入", value: employee.procurementSkill, color: .purple)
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

    /// 仕入の担当は会社の現金を使うので、上限をその場で見せる。
    private var buyingNote: some View {
        let auction = game.procurementInstructions(for: store.id).filter { $0.status == .active }.reduce(0) { $0 + $1.totalBudget }
        return VStack(alignment: .leading, spacing: 7) {
            Text("この人は、会社の現金で車を買います").font(.caption.bold())
            SpecGrid([
                SpecCell("店頭の買取", "週\(store.storePurchasePolicy.weeklyBudget.currency)まで"),
                SpecCell("会場の仕入れ", "週\(auction.currency)まで"),
                SpecCell("今、使える額", game.automaticProcurementFunds.currency, tint: GameTheme.orange)
            ])
            Text("今後\(GameTuning.StaffBuying.operatingReserveWeeks)週の支払い分は残します。上限と条件は「任せる範囲」で変えられます。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 給料を払っているのに、仕事が始まっていない人。理由と、その場で直すボタンを出す。
    private func waitingNote(_ employee: StoreEmployee) -> some View {
        let paused = employee.assignment == .procurement
        let text = paused ? "あなたが仕入れを止めています。" : "担当が決まっていないので、仕事をしていません。"
        let action = paused ? "仕入れを再開する" : "「\(employee.specialty.name)」の担当にする"
        return VStack(alignment: .leading, spacing: 8) {
            Label(text, systemImage: "exclamationmark.circle.fill")
                .font(.caption.bold()).foregroundStyle(GameTheme.danger)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if paused {
                    game.setDelegated(true, .procurement, at: store.id)
                } else {
                    _ = game.assignEmployee(employee.id, at: store.id, to: employee.specialty)
                }
            } label: {
                Text(action).font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.gamePrimary).tint(GameTheme.orange)
        }
    }

    private var hiring: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "今週の店員候補", subtitle: "販売・仕入・整備の専門家を毎週各1人以上紹介")
            if employeeCandidates.isEmpty {
                Label("現在紹介できる候補者はいません", systemImage: "person.crop.circle.badge.clock")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(employeeCandidates) { employee in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 10) {
                            CharacterAvatarView(
                                role: employee.characterAvatarRole,
                                seed: employee.characterAvatarSeed,
                                size: 48
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text(employee.name).font(.subheadline.bold())
                                HStack(spacing: 5) {
                                    CapsuleLabel(text: employee.specialtyName, color: .purple)
                                    Text(employee.rankName).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("採用") {
                                if game.hireAndPutToWork(employee.id, at: store.id) { section = .roster }
                            }
                                .buttonStyle(.gamePrimary).tint(.purple)
                                .disabled(store.staff >= game.maxEmployeesPerStore)
                        }
                        SpecGrid([
                            SpecCell("販売", "\(employee.salesSkill)"),
                            SpecCell("仕入", "\(employee.procurementSkill)"),
                            SpecCell("査定・整備", "\(employee.serviceSkill)"),
                            SpecCell("統率", "\(employee.managementSkill)")
                        ], columns: 4)
                        SpecGrid(payCells(employee))
                    }
                }
            }
        }
        .gameCard()
    }

    private func payCells(_ employee: StoreEmployee) -> [SpecCell] {
        var cells = [SpecCell("給料の形", employee.compensationType.name), SpecCell("月給", employee.monthlySalary.currency)]
        if employee.assignment == .manager { cells.append(SpecCell("店長の手当", employee.managerAllowance.currency)) }
        if employee.commissionRate > 0 { cells.append(SpecCell("成約粗利の歩合", "\(employee.commissionRate)%")) }
        return cells
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<Store, Value>) -> Binding<Value> {
        Binding(get: { store[keyPath: keyPath] }, set: { value in var changed = store; changed[keyPath: keyPath] = value; update(changed) })
    }

    private func ability(_ employee: StoreEmployee, focus: EmployeeTrainingFocus) -> Int {
        switch focus {
        case .sales: employee.salesSkill
        case .procurement: employee.procurementSkill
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
        case .service:
            return "週\(employee.weeklyWorkCapacity)工数・固定客の車検と点検・機関判定・修理原価を最大\(game.employeeServiceCostDiscount(for: store.id))%削減"
        case .manager:
            return "週\(employee.weeklyWorkCapacity)工数・「任せる範囲」で店長の仕事を選べます"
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
    @State private var conditions: Set<VehicleConditionBand> = [.normal]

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
                Section("買い取る車の状態") {
                    ForEach(VehicleConditionBand.allCases) { condition in
                        Toggle(condition.name, isOn: Binding(
                            get: { conditions.contains(condition) },
                            set: { if $0 { conditions.insert(condition) } else if conditions.count > 1 { conditions.remove(condition) } }
                        ))
                    }
                }
                Section {
                    DisclosureGroup("買い取る車種を限る（\(policy.categories.count == VehicleCategory.allCases.count ? "限らない" : "\(policy.categories.count)種類")）") {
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
                } footer: {
                    Text("看板の車は、ここで限らなくても、社員が先にそろえます。")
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
                    conditions = store.marketPolicy.acceptedConditions
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }.foregroundStyle(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard var store = game.stores.first(where: { $0.id == storeID }) else { return }
                        policy.spentBudget = min(policy.spentBudget, policy.weeklyBudget)
                        store.storePurchasePolicy = policy
                        store.marketPolicy.acceptedConditions = conditions
                        game.updateStore(store)
                        dismiss()
                    }.foregroundStyle(.white)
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
                Text("運転資金\(GameTuning.StaffBuying.operatingReserveWeeks)週分（約\(game.procurementOperatingReserve.currency)）と入札済みの金額を残し、店頭買取とAAで余力を分け合います。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if store.procurementControlMode != .owner && instructions.filter({ $0.status == .active }).isEmpty {
                Label("仕入の担当がいますが、有効なAA仕入れ指示がありません", systemImage: "exclamationmark.triangle.fill")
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
                        SpecGrid([
                            SpecCell("週間予算", instruction.totalBudget.currency),
                            SpecCell("今週支出", instruction.spentBudget.currency),
                            SpecCell("入札中", instruction.reservedBudget.currency),
                            SpecCell("今週残り", instruction.remainingBudget.currency),
                            SpecCell("取得", "\(instruction.acquiredCount)台")
                        ])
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

    /// 社員専用ネットAAは、仕入担当がいる店にだけ出す。
    private var usesNetworkAuction: Bool {
        game.stores.first { $0.id == storeID }?.employees.contains { $0.assignment == .procurement } == true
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
                Section {
                    DisclosureGroup("探す車種を限る（\(categories.count == VehicleCategory.allCases.count ? "限らない" : "\(categories.count)種類")）") {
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
                } footer: {
                    Text("看板の車は、ここで限らなくても、社員が先にそろえます。")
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
                    Text("車種を選ばない場合は、選択したカテゴリの全車種が対象です。\(usesNetworkAuction ? "通常AAと社員専用ネットAAの両方を探索します。" : "")")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(instruction == nil ? "AA仕入れ指示を追加" : "AA仕入れ指示を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }.foregroundStyle(.white)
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
                    }.foregroundStyle(.white)
                }
            }
        }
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

private enum MarketSection: String, CaseIterable, Identifiable {
    case district = "地区"
    case vehicles = "車両"

    var id: String { rawValue }
}

private struct MarketPanel: View {
    let store: Store
    let plot: LandPlot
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
                MarketConditionsPanel(store: store, plot: plot)
                CorporateOpportunitiesCard(store: store)
            case .vehicles:
                VehicleCatalogPanel(store: store, district: plot.district)
            }
        }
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
                let sources = game.visitSources(for: store)
                Divider()
                HStack(alignment: .top) {
                    MetricView(title: "展示中の在庫", value: "\(draw.displayedStock)台")
                    MetricView(title: "品ぞろえの集客", value: "+\(Int((draw.localLift * 100).rounded()))%")
                }
                SpecGrid([
                    SpecCell("店のある地区から", String(format: "週%.1f人", sources.local)),
                    SpecCell("他地区、広告で", String(format: "週%.1f人", sources.advertising)),
                    SpecCell("他地区、視認性で", String(format: "週%.1f人", sources.visibility)),
                    SpecCell("他地区、在庫の多さで", String(format: "週%.1f人", sources.stock))
                ], columns: 2)
                Text(draw.displayedStock <= GameTuning.Visits.wideAreaStartStock
                     ? "展示が10台を超えると地区内の集客が伸び、\(GameTuning.Visits.wideAreaStartStock)台を超えると、在庫の多さで他地区からも来店します。"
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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let weeklyDemand = game.marketForecastRange(
                value: game.weeklyBuyerPool(in: plot.district),
                storeID: store.id
            )
            SectionTitle(title: "市況")
            SpecGrid([SpecCell("地区の1週間の需要", "\(weeklyDemand.lowerBound)〜\(weeklyDemand.upperBound)人")])

            Divider()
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

/// 社員の仕入れの条件。店頭の買取と、会場の仕入れ指示。
struct BuyingRulesPanel: View {
    @EnvironmentObject private var game: GameEngine
    @State private var showProcurementInstructionEditor = false
    @State private var showStorePurchasePolicyEditor = false
    let store: Store

    var body: some View {
        VStack(spacing: 14) {
            SignboardLink(store: store)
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
        }
        .sheet(isPresented: $showStorePurchasePolicyEditor) {
            StorePurchasePolicyEditor(storeID: store.id)
        }
    }
}

private struct CorporateOpportunitiesCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        if store.facilities.contains(.corporateDesk) {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(
                    title: "共有法人案件",
                    subtitle: "法人放出は複数台一括です"
                )
                if game.corporateOpportunities.filter({ !$0.resolved }).isEmpty {
                    Text("現在募集中の案件はありません").font(.caption2).foregroundStyle(.secondary)
                } else {
                    ForEach(game.corporateOpportunities.filter { !$0.resolved }) { opportunity in
                        CorporateOpportunityRow(opportunity: opportunity, store: store)
                    }
                }
            }
            .gameCard()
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
            Text(opportunity.vehicleName).font(.subheadline.bold())
            SpecGrid([
                SpecCell("台数", "\(opportunity.count)台"),
                SpecCell("用途", opportunity.purpose.name),
                SpecCell("基準の価格", "\(opportunity.unitPrice.currency)/台")
            ])
            if let year = opportunity.modelYear, let mileage = opportunity.mileage {
                SpecGrid([
                    SpecCell("年式", "\(String(year))年"),
                    SpecCell("走行距離", "\(mileage.formatted())km"),
                    SpecCell("状態", "\(Int((opportunity.quality * 100).rounded()))")
                ])
            }
            Stepper(value: $unitPrice, in: max(10, opportunity.unitPrice * 60 / 100)...opportunity.unitPrice * 140 / 100, step: 5) {
                SpecCell(opportunity.kind == .fleetDisposal ? "買取の提示" : "販売の提案", "\(unitPrice.currency)/台")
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
                    SpecGrid([SpecCell("車種", model.category.name)],
                             (model.classicProductionYears.map { [SpecCell("製造", "\(String($0.lowerBound))〜\(String($0.upperBound))年")] } ?? []),
                             columns: 2)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Label(status, systemImage: trend >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption2.bold()).foregroundStyle(color)
                    Text("価格 \(trend >= 0 ? "+" : "")\(trend)%")
                        .font(.caption2.bold().monospacedDigit()).foregroundStyle(.secondary)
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
            SpecGrid([
                SpecCell("新車販売価格", model.referenceRetailPrice.currency),
                SpecCell("仕入価格相場", game.catalogWholesalePrice(for: model, in: district).currency),
                SpecCell("販売価格相場", game.catalogRetailPrice(for: model, in: district).currency)
            ])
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
            SignboardLink(store: store)
            VStack(alignment: .leading, spacing: 13) {
                SectionTitle(title: "値段と広告", subtitle: managerNote)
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
                Text("高めに設定すると予算を超えやすく、来店も減ります。")
                    .font(.caption2).foregroundStyle(.secondary)
                Divider()
                PolicySlider(value: Double(store.advertising), range: 0...500, step: 20, tint: GameTheme.orange,
                             commit: { budget in
                                 guard Int(budget) != store.advertising else { return }
                                 binding(\.advertising).wrappedValue = Int(budget)
                                 game.recordGuide(.advertising)
                             }) { budget in
                    Text("広告予算  \(Int(budget).currency)/月").font(.subheadline.bold())
                }
                .id("budget-\(store.id)")
                Button {
                    game.advertisingMapRequest = AdvertisingPreview(storeID: store.id, amount: store.advertising)
                } label: {
                    Label("地図で範囲と来店の見込みを見る", systemImage: "map.fill")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.gameSecondary).tint(GameTheme.navy)
                Text("増やすほど広告の範囲が広がり、ほかの地区からもお客様が来ます。看板を絞った店の広告は、看板の車を探す客に強く、ほかの客に弱く効きます。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .gameCard()

            DelegationLink(store: store)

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
                    MetricView(title: "設備", value: "\(store.facilities.count)")
                }
                if let facilityStatus {
                    Label(facilityStatus.text, systemImage: facilityStatus.icon)
                        .font(.caption.bold())
                        .foregroundStyle(facilityStatus.color)
                }
                if store.facilities.isEmpty {
                    Text("追加した設備はありません")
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

    /// 店長に任せた分は、社長が決めても、次の見直しで範囲の中を動く。
    private var managerNote: String {
        guard store.manager != nil else { return "社員も、この値段で商談します" }
        let left = [store.managerMandate.setsPrices ? "値段" : nil, store.managerMandate.setsAdvertising ? "広告" : nil].compactMap { $0 }
        return left.isEmpty ? "社員も、この値段で商談します" : "\(left.joined(separator: "と"))は店長に任せています。範囲は「任せる範囲」で変えられます"
    }

    private func priceInstructionText(_ price: Double) -> String {
        let percent = Int(((price - 1) * 100).rounded())
        if percent == 0 { return "価格指示  相場" }
        return "価格指示  \(percent > 0 ? "＋" : "−")\(abs(percent))%"
    }
}
