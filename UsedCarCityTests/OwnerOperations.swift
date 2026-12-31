import Foundation
@testable import UsedCarCity

/// どの型にも共通の、社長の毎週の運営（「社員まかせ」は途中でやめる）。画面で見られる数字だけで判断する。
///
/// - 売る：客ごとに、車と値引きの組み合わせの「粗利」と「成約 ◯%」を見比べる（販売の画面）
/// - 仕入れる：見込み粗利に地域の需要を掛け、店にある同じ車種の台数で割り引いた順に選ぶ。買取は「推奨」の
///   提示額（買取の画面）、会場は落札相場（オークションの画面）で買う。故障のある車、状態の悪い車、古い車には
///   入札しない
/// - 出品する：月初に、在庫期間が12週に届いた車を業者オークションへ出す（在庫の画面）
@MainActor
final class OwnerOperations {
    /// 展示枠に対する在庫の目標。小型店で12台。
    static let stockRatio = 0.8
    static let agedStockWeeks = 12
    static let minimumCloseChance = 0.08
    static let minimumGrossProfit = 30
    /// 小型店の、1週間の仕入れ額の上限と、買取の交渉と入札それぞれの件数の上限。大きい店は展示枠に比例して増やす。
    static let weeklyPurchaseBudget = 1_000
    static let weeklyDeals = 2
    /// 仕入れのあとに残す現金。
    static let cashFloor = 500
    /// 会場で入札する車の条件。
    static let auctionQuality = 0.73
    static let auctionMaximumAge = 7

    let game: GameEngine
    /// 売れる車があるのに、社長の工数が足りず対応できなかった客の数。週ごと。
    private(set) var waitingCustomers: [Int] = []

    /// 看板の車種。先に仕入れる。空なら、どの車種も同じに扱う。
    var focus: Set<VehicleCategory> = []

    init(game: GameEngine) { self.game = game }

    static func targetStock(for type: StoreType) -> Int {
        max(2, Int((Double(type.capacity) * stockRatio).rounded()))
    }

    /// 週の初めに1回だけ呼ぶ。担当者のいる店は担当者に任せ、社長は残った工数で手伝う。
    func runWeek() {
        let stores = game.stores.filter(\.isOperational)
        func has(_ role: EmployeeAssignment, _ store: Store) -> Bool {
            store.employees.contains { $0.assignment == role }
        }
        if game.turn.isMultiple(of: 4) { stores.forEach { consignAgedStock(at: $0) } }
        var waiting = 0
        for store in stores.filter({ !has(.sales, $0) }) + stores.filter({ has(.sales, $0) }) {
            waiting += sell(at: store.id)
        }
        waitingCustomers.append(waiting)
        for store in stores where !has(.procurement, store) { buy(for: store.id) }
    }

    /// 直近4週で、工数が足りず対応できなかった客が週1人以上いた。
    var needsSalesStaff: Bool {
        waitingCustomers.count >= 4 && waitingCustomers.suffix(4).reduce(0, +) >= 4
    }

    // MARK: - 販売

    private struct Proposal {
        let inventoryID: UUID
        let strategy: SaleNegotiationStrategy
        let effort: Int
        let value: Double
    }

    /// 見込みの大きい客から順に、1人1回ずつ提案する。対応できなかった客の数を返す。
    private func sell(at storeID: UUID) -> Int {
        let leads = game.buyerLeads(for: storeID)
            .compactMap { lead in bestProposal(for: lead, at: storeID).map { (id: lead.id, value: $0.value) } }
            .enumerated().sorted { ($1.element.value, $0.offset) < ($0.element.value, $1.offset) }.map(\.element.id)
        var waiting = 0
        for leadID in leads {
            // 前の客に売れた車は、もう選べない。
            guard let lead = game.buyerLeads.first(where: { $0.id == leadID }),
                  let proposal = bestProposal(for: lead, at: storeID) else { continue }
            guard proposal.effort <= game.ownerRemainingWorkEffort else { waiting += 1; continue }
            _ = game.negotiateManualSale(
                storeID: storeID, buyerLeadID: leadID, inventoryID: proposal.inventoryID, strategy: proposal.strategy
            )
        }
        return waiting
    }

    private func bestProposal(for lead: BuyerLead, at storeID: UUID) -> Proposal? {
        guard let store = game.stores.first(where: { $0.id == storeID }) else { return nil }
        var best: Proposal?
        for unit in store.inventory where unit.count > 0 && !unit.isInWorkshop && !unit.isReserved {
            for strategy in SaleNegotiationStrategy.allCases {
                guard let quote = game.saleNegotiationPreview(
                    storeID: storeID, buyerLeadID: lead.id, inventoryID: unit.id, strategy: strategy
                ), quote.closeChance >= Self.minimumCloseChance, quote.grossProfit >= 0 else { continue }
                let value = quote.closeChance * Double(max(1, quote.grossProfit))
                guard value > (best?.value ?? 0) else { continue }
                best = Proposal(
                    inventoryID: unit.id, strategy: strategy, effort: game.salesWorkEffort(for: unit.category), value: value
                )
            }
        }
        return best
    }

    // MARK: - 仕入れ

    private func buy(for storeID: UUID) {
        guard let store = game.stores.first(where: { $0.id == storeID }) else { return }
        var room = Self.targetStock(for: store.type) - store.inventoryCount - game.incomingCount(for: storeID)
        var budget = min(
            Self.weeklyPurchaseBudget * store.type.capacity / StoreType.small.capacity, game.cash - Self.cashFloor
        )
        let limit = Self.weeklyDeals * store.type.capacity / StoreType.small.capacity
        buyFromCustomers(at: storeID, limit: limit, room: &room, budget: &budget)
        bidAtAuction(for: storeID, limit: limit, room: &room, budget: &budget)
    }

    private func buyFromCustomers(at storeID: UUID, limit: Int, room: inout Int, budget: inout Int) {
        let offers = game.purchaseCases.filter { $0.storeID == storeID }.compactMap { item in
            game.storePurchaseDecision(for: item).recommendedOfferPercent
                .flatMap { percent in
                    game.purchaseNegotiationPreview(item.id, offerPercent: percent).map { (percent: percent, price: $0.price) }
                }
                .map { offer in
                    (item: item, percent: offer.percent, price: offer.price,
                     profit: game.purchaseExpectedGrossProfit(for: item) + (item.askingPrice - offer.price) * item.lotCount)
                }
        }.filter { $0.profit >= Self.minimumGrossProfit * $0.item.lotCount }
        let appeal = appeal(at: storeID)
        var attempts = 0
        for offer in offers.sorted(by: { appeal($0.item.category, $0.profit / $0.item.lotCount) > appeal($1.item.category, $1.profit / $1.item.lotCount) })
        where attempts < limit {
            let item = offer.item
            let project = game.purchaseProjectPreview(for: item)
            let cost = offer.price * item.lotCount + (project?.cost ?? 0)
            guard item.lotCount <= room, cost <= budget, game.canNegotiatePurchaseCase(item.id) else { continue }
            attempts += 1
            guard case .purchased = game.negotiatePurchaseCase(item.id, offerPercent: offer.percent) else { continue }
            room -= item.lotCount
            budget -= cost
        }
    }

    private func bidAtAuction(for storeID: UUID, limit: Int, room: inout Int, budget: inout Int) {
        guard room > 0, budget > 0 else { return }
        let candidates = game.auctionListings.compactMap { listing -> (listing: AuctionListing, price: Int, profit: Int)? in
            guard listing.fault == .none, listing.quality >= Self.auctionQuality,
                  game.year - listing.modelYear <= Self.auctionMaximumAge,
                  VehicleCatalog.entry(id: listing.modelID)?.isRareClassic != true else { return nil }
            let price = max(listing.reservePrice, listing.marketPrice)
            guard let profit = game.auctionExpectedGrossProfit(for: listing, storeID: storeID, maxPrice: price),
                  profit >= Self.minimumGrossProfit else { return nil }
            return (listing, price, profit)
        }
        let appeal = appeal(at: storeID)
        var bids = 0
        for candidate in candidates.sorted(by: { appeal($0.listing.category, $0.profit) > appeal($1.listing.category, $1.profit) })
        where room > 0 && bids < limit {
            let listing = candidate.listing
            let cost = candidate.price + listing.lane.fee + listing.lane.shippingCost
            guard cost <= budget,
                  game.reserveBid(listingID: listing.id, storeID: storeID, maxPrice: candidate.price) else { continue }
            bids += 1
            room -= 1
            budget -= cost
        }
    }

    /// 仕入れる順番。1台の見込み粗利に地域の需要を掛け、店にある同じ車種の台数で割り引く。
    private func appeal(at storeID: UUID) -> (VehicleCategory, Int) -> Double {
        guard let store = game.stores.first(where: { $0.id == storeID }),
              let district = game.plot(id: store.plotID)?.district else { return { _, profit in Double(profit) } }
        var stock: [VehicleCategory: Int] = [:]
        for unit in store.inventory { stock[unit.category, default: 0] += unit.count }
        for unit in game.inboundShipments where unit.storeID == storeID { stock[unit.category, default: 0] += unit.count }
        let weights = Dictionary(uniqueKeysWithValues: VehicleCategory.allCases.map {
            ($0, game.vehicleDemand($0, in: district) / Double(1 + stock[$0, default: 0]) * (focus.contains($0) ? 4 : 1))
        })
        return { category, profit in Double(profit) * (weights[category] ?? 1) }
    }

    // MARK: - 長期在庫

    /// 希少旧車は値崩れしにくいので、店に置いておく。
    private func consignAgedStock(at store: Store) {
        for unit in store.inventory
        where !unit.isInWorkshop && !unit.isReserved && !unit.isRareClassic
            && game.inventoryAgeWeeks(for: unit) >= Self.agedStockWeeks
            && game.consignmentQuote(for: unit, store: store).proceeds > 0 {
            for _ in 0..<unit.count { _ = game.consignInventory(storeID: store.id, inventoryID: unit.id) }
        }
    }
}

/// 準備の8週間を省いて、創業店をその場で開くための道具。
/// 検証の結果を前の記録と比べられるよう、空き地に限らず、建物のある区画でも創業する。
extension GameEngine {
    /// 建物のある区画も含めた、創業の候補とおすすめ。
    var anyLotFoundingSelection: (candidates: [LandPlot], recommended: LandPlot?) {
        foundingSelection(among: plots.filter { isAvailable($0.occupant) && $0.development == nil })
    }

    func buildOpenedStore(
        on plot: LandPlot, type: StoreType, mode: AcquisitionMode = .lease,
        marketPolicy: StoreMarketPolicy = StoreMarketPolicy(), facilities: Set<StoreFacility> = [], loanAmount: Int = 0
    ) -> Bool {
        guard buildStore(on: plot, type: type, mode: mode, marketPolicy: marketPolicy,
                         facilities: facilities, loanAmount: loanAmount) else { return false }
        openFoundingStoreAtOnce()
        return true
    }

    /// 開いたばかりの店に、卸値で車を入れる。最初の車には、商談できる客が必ず1組つく。
    func buyOpeningInventory(category: VehicleCategory, count: Int, storeID: UUID) -> Bool {
        let isFirst = totalInventory == 0
        guard buyInventory(category: category, count: count, storeID: storeID) else { return false }
        if isFirst, let index = stores.firstIndex(where: { $0.id == storeID }), let car = stores[index].inventory.first {
            ensureOpeningBuyer(for: car, storeIndex: index)
        }
        return true
    }
}
