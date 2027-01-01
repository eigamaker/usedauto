import SwiftUI

enum MapFocusTarget: Equatable {
    case plot(Int)
    case district(DistrictKind)
}

struct MapFocusRequest: Equatable {
    let id = UUID()
    let target: MapFocusTarget

    init(plotID: Int) {
        target = .plot(plotID)
    }

    init(district: DistrictKind) {
        target = .district(district)
    }
}

/// 地図の「オークション会場」と、下のボタンの「仕入れ」から開く画面。
struct AuctionSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    GuideInlineCard(showing: [.firstBid, .bidResult, .stockUp, .buying])
                    AuctionContent()
                }.padding(15)
            }
            .background(GameTheme.cream)
            .navigationTitle("仕入れ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } } }
        }
    }
}

struct CompanyDashboardView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ReportPaper { ManagementDesk() }
                .navigationTitle("経営分析")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } }
                }
        }
    }
}

struct MonthlyReportHistoryCard: View {
    @EnvironmentObject private var game: GameEngine
    @State private var selectedReport: MonthlyPLReport?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "月次決算", subtitle: "月を選んで、その月の営業を振り返る")
            if game.monthlyReports.isEmpty {
                Label("最初の月末に月次経営レポートが作成されます", systemImage: "calendar.badge.clock")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(game.monthlyReports.prefix(3)) { report in
                    Button {
                        selectedReport = report
                    } label: {
                        ResultArchiveRow(scene: report.scene, date: "\(String(report.year))年\(report.month)月",
                                         sales: report.sales, profit: report.operatingProfit)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .gameCard()
        .sheet(item: $selectedReport) { report in
            MonthlyPLDashboardView(report: report)
        }
    }
}

extension GameEngine {
    // 今週の未商談客を使う。AA入庫までの取り置きや成約を保証しない。
    func unmetCategoryDemand(at store: Store) -> (category: VehicleCategory, count: Int, budget: Int)? {
        let leads = buyerLeads(for: store.id)
        guard !leads.isEmpty else { return nil }
        let displayed = pricedInventory(for: store)
        var selected: (category: VehicleCategory, count: Int, budget: Int)?
        for category in VehicleCategory.allCases {
            let customers = leads.filter { $0.desiredCategory == category && $0.desiredProductKind == .standard }
            guard !customers.isEmpty,
                  !inboundShipments.contains(where: { $0.storeID == store.id && $0.category == category }) else { continue }
            let cheapest = displayed.lazy.filter { $0.batch.category == category }.map(\.price).min() ?? .max
            let unmet = customers.map(\.budget).filter { $0 < cheapest }.sorted()
            guard unmet.count > (selected?.count ?? 0) else { continue }
            let budget = unmet[(unmet.count - 1) / 2]
            guard auctionListings.contains(where: {
                $0.category == category && $0.reservePrice + $0.lane.fee + $0.lane.shippingCost < budget
            }) else { continue }
            selected = (category, unmet.count, budget)
        }
        return selected
    }
}

struct AuctionContent: View {
    init(storeID: UUID? = nil) {
        _selectedStoreID = State(initialValue: storeID)
    }

    @EnvironmentObject private var game: GameEngine
    @State private var selectedStoreID: UUID?
    @State private var message: String?
    @State private var bidPlaced: String?
    @State private var category: VehicleCategory?
    @State private var origin: VehicleOrigin?
    @State private var modelID: String?
    @State private var unbidOnly = false
    @State private var sort: AuctionListingSort = .reservePrice

    private enum AuctionListingSort: String, CaseIterable, Identifiable {
        case reservePrice, expectedProfit, winChance, newest
        var id: String { rawValue }
        var name: String {
            switch self {
            case .reservePrice: "開始価格"
            case .expectedProfit: "予測粗利"
            case .winChance: "落札見込"
            case .newest: "新着"
            }
        }
        var icon: String {
            switch self {
            case .reservePrice: "yensign.circle"
            case .expectedProfit: "chart.line.uptrend.xyaxis"
            case .winChance: "percent"
            case .newest: "clock.badge"
            }
        }
    }

    private var selectedStore: Store? {
        game.stores.first(where: { $0.id == selectedStoreID }) ?? game.stores.first
    }
    private func sortedListings(using estimates: AuctionEstimates) -> [AuctionListing] {
        let storeID = selectedStore?.id
        let reserved = Set(game.bidReservations.map(\.listingID))
        let filtered = game.auctionListings.filter { listing in
            let model = VehicleCatalog.entry(id: listing.modelID)
            return (category == nil || listing.category == category)
                && (origin == nil || model?.origin == origin)
                && (modelID == nil || listing.modelID == modelID)
                && (!unbidOnly || !reserved.contains(listing.id))
        }
        switch sort {
        case .reservePrice:
            return filtered.sorted { $0.reservePrice < $1.reservePrice }
        case .expectedProfit:
            guard let storeID else { return filtered.sorted { $0.reservePrice < $1.reservePrice } }
            return filtered.map { listing in
                let profit = game.auctionExpectedGrossProfit(for: listing, storeID: storeID, maxPrice: listing.marketPrice)
                return (listing, profit ?? Int.min)
            }.sorted { $0.1 > $1.1 }.map(\.0)
        case .winChance:
            return filtered.map { listing in
                (listing, estimates.estimate(for: listing).chance(at: listing.marketPrice))
            }.sorted { $0.1 > $1.1 }.map(\.0)
        case .newest:
            return filtered.sorted { $0.createdTurn > $1.createdTurn }
        }
    }
    private var bidResults: [AuctionBidResult] {
        let storeID = selectedStore?.id
        return game.auctionBidResults.filter { result in
            storeID == nil || result.storeID == storeID
        }
    }
    private var availableModels: [VehicleCatalogEntry] {
        let ids = Set(game.auctionListings.filter {
            (category == nil || $0.category == category)
                && (origin == nil || VehicleCatalog.entry(id: $0.modelID)?.origin == origin)
        }.map(\.modelID))
        return ids.compactMap(VehicleCatalog.entry(id:)).sorted { $0.fullName < $1.fullName }
    }

    @ViewBuilder private func demandHint(for store: Store) -> some View {
        if game.automaticProcurementFunds == 0 {
            Label("運転資金と入札済みの額を引くと、仕入れに回せる余裕がありません。", systemImage: "banknote")
                .font(.caption.bold()).foregroundStyle(GameTheme.orange)
        } else if category == nil && modelID == nil && origin == nil,
                  let gap = game.unmetCategoryDemand(at: store) {
            Button {
                category = gap.category
                sort = .expectedProfit
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass.circle.fill").font(.title2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(gap.category.name)を予測粗利順で探す").font(.subheadline.bold())
                        Text("予算内の展示車がないお客様が\(gap.count)組。予算の目安は\(gap.budget.currency)です。")
                        Text("入庫は後日です。次の来店に備えましょう。")
                    }
                    .font(.caption)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .padding(10).multilineTextAlignment(.leading)
                .foregroundStyle(GameTheme.hudTop)
                .background(GameTheme.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
    }

    var body: some View {
        let estimates = AuctionEstimates(game: game)
        let listings = sortedListings(using: estimates)
        let lastID = listings.last?.id
        let results = bidResults.prefix(8)
        VStack(spacing: 14) {
            if game.stores.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("入庫店舗", selection: Binding(get: { selectedStore?.id }, set: { selectedStoreID = $0 })) {
                        ForEach(game.stores) { store in Text(store.name).tag(Optional(store.id)) }
                    }
                }
                .gameCard()
            }
            if game.isPreparingToOpen, let store = selectedStore {
                openingPicks(for: store, estimates: estimates)
            }
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    SectionTitle(title: "出品車両")
                    Spacer()
                    Text("\(listings.count)台・入札\(game.bidReservations.count)件")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(.indigo)
                }
                if let store = selectedStore { demandHint(for: store) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], alignment: .leading, spacing: 8) {
                    Menu {
                        Button { category = nil } label: { Label("全カテゴリ", systemImage: "square.grid.2x2") }
                        ForEach(VehicleCategory.allCases) { item in
                            Button { category = item } label: { Label(item.name, systemImage: item.icon) }
                        }
                    } label: {
                        auctionFilterLabel(category?.name ?? "カテゴリ", icon: category?.icon ?? "square.grid.2x2", active: category != nil)
                    }
                    Menu {
                        Button { origin = nil } label: { Label("国内外すべて", systemImage: "globe.asia.australia.fill") }
                        ForEach(VehicleOrigin.allCases, id: \.self) { item in
                            Button { origin = item } label: { Label(item.name, systemImage: item.icon) }
                        }
                    } label: {
                        auctionFilterLabel(origin?.name ?? "生産国", icon: origin?.icon ?? "globe.asia.australia.fill", active: origin != nil)
                    }
                    Menu {
                        Button { modelID = nil } label: { Label("全車種", systemImage: "car.side.fill") }
                        ForEach(availableModels, id: \.id) { model in
                            Button { modelID = model.id } label: { Label(model.fullName, systemImage: model.category.icon) }
                        }
                    } label: {
                        let model = modelID.flatMap(VehicleCatalog.entry(id:))
                        auctionFilterLabel(model?.modelName ?? "車種", icon: model?.category.icon ?? "car.side.fill", active: model != nil)
                    }
                    Menu {
                        ForEach(AuctionListingSort.allCases) { item in
                            Button { sort = item } label: { Label(item.name, systemImage: item.icon) }
                        }
                    } label: {
                        auctionFilterLabel(sort.name, icon: sort.icon, active: sort != .reservePrice)
                    }
                    Toggle(isOn: $unbidOnly) {
                        auctionFilterLabel("未入札", icon: unbidOnly ? "checkmark.circle.fill" : "circle", active: unbidOnly)
                    }
                    .toggleStyle(.button)
                }
                if let store = selectedStore {
                    LazyVStack(spacing: 0) {
                        ForEach(listings) { listing in
                            AuctionBidRow(listing: listing, storeID: store.id, estimate: estimates.estimate(for: listing), placed: { bidPlaced = $0 }) { message = $0 }
                            if listing.id != lastID { Divider() }
                        }
                    }
                }
            }.gameCard()
            if !results.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    SectionTitle(title: "入札結果", subtitle: "落札・不落札と確定価格を車種ごとに確認できます")
                    ForEach(results) { result in
                        AuctionBidResultRow(result: result, currentTurn: game.turn)
                        if result.id != results.last?.id { Divider() }
                    }
                }.gameCard()
            }
            if let store = selectedStore, store.isOperational {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "自社在庫を出品", subtitle: "手取りは手数料を引いた目安です。検査で金額が変わることがあります。流札した車は店に戻ります。")
                    ForEach(store.inventory.filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }) { batch in
                        let quote = game.consignmentQuote(for: batch, store: store)
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text(batch.vehicleName).font(.subheadline.bold())
                                Spacer(minLength: 4)
                                Button("1台出品") {
                                    message = game.consignInventory(storeID: store.id, inventoryID: batch.id) ? "翠浜AAへ1台出品しました" : "出品できませんでした"
                                }.buttonStyle(.gameSecondary).tint(.indigo)
                            }
                            SpecGrid([
                                SpecCell("車種", batch.category.name),
                                SpecCell("在庫番号", "#\(batch.id.uuidString.prefix(4).uppercased())"),
                                SpecCell("簿価", batch.averageCost.currency)
                            ], batch.condition.specCells, [
                                SpecCell("手取りの目安", quote.proceeds.currency, tint: .indigo),
                                SpecCell("成約の見込み", "\(Int((quote.saleChance * 100).rounded()))%", tint: .indigo),
                                SpecCell("売却損益の目安", (quote.proceeds - batch.averageCost).currency,
                                         tint: quote.proceeds < batch.averageCost ? GameTheme.danger : GameTheme.teal)
                            ])
                        }
                        .padding(.vertical, 4)
                    }
                }.gameCard()
            }
            if !game.inboundShipments.isEmpty || !game.auctionConsignments.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    SectionTitle(title: "進行中", subtitle: "次の週に入庫や出品結果を確認できます")
                    ForEach(game.inboundShipments) { shipment in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "truck.box.fill")
                                .foregroundStyle(.blue)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(shipment.vehicleName).font(.subheadline.bold())
                                SpecGrid([
                                    SpecCell("仕入れ先", shipment.source.name),
                                    SpecCell("台数", "\(shipment.count)台"),
                                    SpecCell("入庫まで", "あと\(shipment.monthsRemaining)週間"),
                                    SpecCell("用途", shipment.dispositionPlan.name)
                                ], columns: 2)
                            }
                            Spacer()
                            Menu {
                                Button("通常販売") {
                                    _ = game.setInboundDisposition(shipment.id, plan: .retail)
                                }
                                Menu("カスタム予定") {
                                    ForEach(WorkshopProjectKind.allCases.filter { $0.usesCustomizationBay }) { kind in
                                        Button(kind.name) {
                                            _ = game.setInboundDisposition(
                                                shipment.id,
                                                plan: .customization(kind: kind, grade: .middle)
                                            )
                                        }
                                    }
                                }
                            } label: {
                                Label("用途", systemImage: "slider.horizontal.3")
                                    .font(.caption.bold())
                            }
                            .buttonStyle(.gameSecondary)
                        }
                        .padding(.vertical, 3)
                    }
                    ForEach(game.auctionConsignments) { order in
                        FacilityRow("出品中・\(order.vehicleName)", "手取り目安 \(order.expectedProceeds.currency)", tint: .indigo)
                    }
                }.gameCard()
            }
        }
        .onAppear { if selectedStoreID == nil { selectedStoreID = game.stores.first?.id } }
        .alert("入札しました", isPresented: Binding(get: { bidPlaced != nil }, set: { if !$0 { bidPlaced = nil } })) {
            Button("ほかの車も見る", role: .cancel) { bidPlaced = nil }
            Button("地図に戻る") { bidPlaced = nil; game.returnToMap() }
        } message: {
            Text((bidPlaced ?? "") + "\n結果は1週間進めると出ます。「1週間進める」は、地図の右下にあります。")
        }
        .alert("仕入れ・出品", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") { message = nil } } message: { Text(message ?? "") }
    }

    /// 開店前に、秘書が選んだ今週の車。
    @ViewBuilder private func openingPicks(for store: Store, estimates: AuctionEstimates) -> some View {
        let picks = game.openingAuctionPicks(for: store) { estimates.estimate(for: $0).chance(at: $0.marketPrice) }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                GuideAvatarView(expression: .point, size: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("ナオのおすすめ").font(.subheadline.weight(.heavy))
                    Text(picks.isEmpty
                         ? "今週は、\(store.advisedCategoryNames)に粗利の残る車がありません。来週の出品を待ちましょう。"
                         : "\(store.advisedCategoryNames)から、粗利が残り、落札しやすい車を選びました。上限は落札相場に合わせてあります。")
                        .font(.caption).fixedSize(horizontal: false, vertical: true)
                }
            }
            if game.openingWeeksRemaining < GameTuning.Opening.lastBidWeeks {
                Label("今週入札した車が届くのは、開店の翌週です。", systemImage: "clock.fill")
                    .font(.caption.bold()).foregroundStyle(GameTheme.orange)
            }
            ForEach(picks) { listing in
                Divider()
                AuctionBidRow(listing: listing, storeID: store.id, estimate: estimates.estimate(for: listing), placed: { bidPlaced = $0 }) { message = $0 }
            }
        }
        .gameCard()
    }

    private func auctionFilterLabel(_ text: String, icon: String, active: Bool) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.bold())
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .foregroundStyle(active ? Color.white : GameTheme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 9)
            .frame(minHeight: 34)
            .background(active ? Color.indigo : GameTheme.cream)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// Scoped to a single rendering of the list. Sorting and visible rows share
// the same samples. Engine changes create a fresh set of estimates.
@MainActor
private final class AuctionEstimates {
    let game: GameEngine
    private var estimates: [UUID: GameEngine.BidEstimate] = [:]

    init(game: GameEngine) { self.game = game }

    func estimate(for listing: AuctionListing) -> GameEngine.BidEstimate {
        if let value = estimates[listing.id] { return value }
        let value = game.auctionBidEstimate(for: listing)
        estimates[listing.id] = value
        return value
    }
}

private struct AuctionBidRow: View {
    @EnvironmentObject private var game: GameEngine
    let listing: AuctionListing
    let storeID: UUID
    let placed: (String) -> Void
    let result: (String) -> Void
    @State private var maxPrice: Int

    let estimate: GameEngine.BidEstimate

    init(listing: AuctionListing, storeID: UUID, estimate: GameEngine.BidEstimate, placed: @escaping (String) -> Void, result: @escaping (String) -> Void) {
        self.estimate = estimate
        self.listing = listing
        self.storeID = storeID
        self.placed = placed
        self.result = result
        _maxPrice = State(initialValue: max(listing.reservePrice, listing.marketPrice))
    }

    private var reservation: BidReservation? { game.bidReservations.first { $0.listingID == listing.id } }
    private var reserved: Bool { reservation != nil }
    private var automaticInstruction: ProcurementInstruction? {
        reservation?.instructionID.flatMap { id in game.procurementInstructions.first { $0.id == id } }
    }
    private var retailReferencePrice: Int? {
        guard let store = game.stores.first(where: { $0.id == storeID }),
              let plot = game.plot(id: store.plotID) else { return nil }
        return game.vehicleRetailValue(
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            quality: listing.quality,
            in: plot.district
        )
    }
    private var bidStep: Int { game.auctionBidStep(for: listing) }
    private var bidUpperBound: Int {
        max(listing.reservePrice + bidStep, listing.marketPrice * 8 / 5, (retailReferencePrice ?? 0) * 11 / 10)
    }
    private var expectedGrossProfit: Int? {
        game.auctionExpectedGrossProfit(
            for: listing,
            storeID: storeID,
            maxPrice: maxPrice
        )
    }
    private var restorationCost: Int {
        game.restorationQuote(
            category: listing.category,
            fault: listing.fault,
            condition: listing.condition,
            storeID: storeID
        ).finalCost
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 9) {
                CarIllustration(modelID: listing.modelID, category: listing.category, vehicleID: listing.id, finish: VehicleFinish(exterior: listing.condition.exterior))
                    .frame(width: 94, height: 70)
                VStack(alignment: .leading, spacing: 2) {
                    Text(listing.vehicleName)
                        .font(.subheadline.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 5) {
                        if VehicleCatalog.entry(id: listing.modelID)?.isRareClassic == true {
                            Text("希少旧車").font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2).background(GameTheme.orange).clipShape(Capsule())
                        }
                        Text(listing.category.name)
                            .font(.caption2.bold()).foregroundStyle(GameTheme.navy)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(GameTheme.navy.opacity(0.1), in: Capsule())
                        if let model = VehicleCatalog.entry(id: listing.modelID), model.origin == .imported {
                            Text("需要 \(Int((model.customerDemandIndex * 100).rounded()))")
                                .font(.caption2.bold())
                                .foregroundStyle(.indigo)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.indigo.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            SpecGrid([
                SpecCell("年式", "\(String(listing.modelYear))年"),
                SpecCell("走行距離", "\(listing.mileage.formatted())km"),
                SpecCell("故障", listing.fault.name, tint: listing.fault == .none ? GameTheme.teal : GameTheme.danger)
            ], listing.condition.specCells)
            SpecGrid(priceCells)
            if let automaticInstruction {
                Label(
                    "自動入札：\(automaticInstruction.targetName)・上限\(reservation?.maxPrice.currency ?? "—")",
                    systemImage: "gearshape.fill"
                )
                .font(.caption.bold())
                .foregroundStyle(GameTheme.teal)
            } else {
                if let expectedGrossProfit {
                    Label(
                        "入札上限価格で落札した場合の推定粗利 \(expectedGrossProfit.currency)",
                        systemImage: expectedGrossProfit >= 0
                            ? "checkmark.circle.fill"
                            : "exclamationmark.triangle.fill"
                    )
                    .font(.caption.bold())
                    .foregroundStyle(expectedGrossProfit >= 0 ? GameTheme.teal : GameTheme.danger)
                    if !game.hasServiceTechnician(storeID: storeID) {
                        Text("整備担当がいないため、現状販売と整備後の粗利のうち低い方を表示しています。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                VStack(spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) {
                            bidLimitControl
                            winChanceLabel
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            bidLimitControl
                            winChanceLabel
                        }
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            bidActionButton
                            if reserved { cancelBidButton }
                        }
                        VStack(spacing: 6) {
                            bidActionButton
                            if reserved { cancelBidButton }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 3)
        .onAppear {
            if let reservation { maxPrice = reservation.maxPrice }
        }
    }

    private var bidLimitControl: some View {
        Stepper(value: $maxPrice, in: listing.reservePrice...bidUpperBound, step: bidStep) {
            SpecCell("入札の上限", maxPrice.currency)
        }
    }

    private var winChanceLabel: some View {
        SpecCell("落札の見込み", "\(Int(estimate.chance(at: maxPrice) * 100))%", tint: listing.lane.tint)
    }

    private var bidActionButton: some View {
        let workEffort = game.transactionWorkEffort(for: listing.category)
        return Button(reserved ? "入札額を変更" : "この上限で入札（\(workEffort)工数）") {
            let accepted = game.reserveBid(listingID: listing.id, storeID: storeID, maxPrice: maxPrice)
            if accepted {
                game.recordGuide(.firstBid)
                game.recordGuide(.buying)
            }
            if accepted {
                placed("\(listing.vehicleName)に、上限\(maxPrice.currency)で入札しました。")
            } else {
                result("入庫枠を確保できません")
            }
        }
        .buttonStyle(.gamePrimary)
        .tint(listing.lane.tint)
        .frame(maxWidth: .infinity)
        .disabled(!reserved && game.ownerRemainingWorkEffort < workEffort)
    }

    private var cancelBidButton: some View {
        Button("取消") {
            game.cancelBid(listingID: listing.id)
            result("入札を取り消しました")
        }
        .buttonStyle(.gameSecondary)
        .tint(.gray)
    }

    private var priceCells: [SpecCell] {
        var cells = [
            SpecCell("開始価格", listing.reservePrice.currency),
            SpecCell("落札相場", listing.marketPrice.currency)
        ]
        if let retailReferencePrice { cells.append(SpecCell("店頭の参考価格", retailReferencePrice.currency, tint: GameTheme.teal)) }
        cells.append(SpecCell("諸費用", "+\((listing.lane.fee + listing.lane.shippingCost).currency)", tint: GameTheme.orange))
        cells.append(SpecCell("修繕費", restorationCost.currency, tint: GameTheme.orange))
        return cells
    }
}

private struct AuctionBidResultRow: View {
    @EnvironmentObject private var game: GameEngine
    let result: AuctionBidResult
    let currentTurn: Int

    private var tint: Color {
        switch result.status {
        case .won: .green
        case .exceededLimit: .secondary
        case .insufficientFunds: .orange
        }
    }

    private var icon: String {
        switch result.status {
        case .won: "checkmark.circle.fill"
        case .exceededLimit: "xmark.circle.fill"
        case .insufficientFunds: "exclamationmark.triangle.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                Image(systemName: icon).foregroundStyle(tint)
                Text(result.vehicleName).font(.subheadline.bold())
                Spacer(minLength: 4)
                Text(result.status.name).font(.caption.bold()).foregroundStyle(tint)
            }
            SpecGrid(cells)
        }
    }

    private var cells: [SpecCell] {
        var cells = [
            SpecCell("車種", result.category.name),
            SpecCell("年式", "\(String(result.modelYear))年"),
            SpecCell("結果の週", result.resolvedTurn == currentTurn ? "今週" : "\(max(1, currentTurn - result.resolvedTurn))週間前"),
            SpecCell("入札の上限", result.maxPrice.currency),
            SpecCell("確定価格", result.hammerPrice.currency)
        ]
        if let winner = game.auctionWinnerName(for: result) {
            cells.append(SpecCell("落札者", winner, tint: GameTheme.orange))
        }
        return cells
    }
}

private struct FacilityRow: View {
    let title: String; let value: String; var tint: Color = GameTheme.ink
    init(_ title: String, _ value: String, tint: Color = GameTheme.ink) { self.title = title; self.value = value; self.tint = tint }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(value).font(.subheadline.bold().monospacedDigit()).foregroundStyle(tint).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline)
                Text(value).font(.subheadline.bold().monospacedDigit()).foregroundStyle(tint)
            }
        }
        .padding(.vertical, 3)
    }
}
