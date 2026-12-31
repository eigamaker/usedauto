import Foundation

/// 創業店の候補選び、開店までの8週間の準備、秘書の調査。
extension GameEngine {
    /// 創業店の契約から開店までの間。この間は次の店を出せない。
    var isPreparingToOpen: Bool { tutorialStep == .prepareOpening && !stores.isEmpty }

    /// 開店まであと何週間か。準備中でなければ0。
    var openingWeeksRemaining: Int { isPreparingToOpen ? stores.first?.openingMonthsRemaining ?? 0 : 0 }

    /// 仕入れた車の数。落札して入庫を待っている車も数える。
    var securedCarCount: Int { totalInventory + inboundShipments.reduce(0) { $0 + $1.count } }

    /// 最初の店を建てられる空き地。建物や駐車場のある区画は含めない。
    func isFoundingLot(_ plot: LandPlot) -> Bool {
        isAvailable(plot.occupant) && plot.development == nil
            && plot.structure == .vacant && plot.currentUse.isVacant
    }

    var foundingLots: [LandPlot] { plots.filter(isFoundingLot) }

    /// 開店した後、売れなくても毎月出ていく費用。
    func openingMonthlyCost(for store: Store) -> Int {
        monthlyRent(for: store) + monthlyOverheadCost(for: store) + monthlyInterest(on: debt)
    }

    // MARK: - 8週間の準備

    /// 週の処理の最後に、開店までの残りを1週減らす。開店した週だけ true を返す。
    /// 準備中は客が来ないので、賃料と維持費も取らず、仕入れた車も売れ残りの週数に数えない。
    func progressOpeningPreparation(notes: inout [String]) -> Bool {
        guard isPreparingToOpen, let remaining = stores[0].openingMonthsRemaining else { return false }
        for index in stores[0].inventory.indices { stores[0].inventory[index].acquiredTurn = turn }
        guard remaining <= 1 else {
            stores[0].openingMonthsRemaining = remaining - 1
            notes.append("\(stores[0].name)は開店準備中（開店まで\(remaining - 1)週間）")
            return false
        }
        finishOpeningPreparation()
        notes.append("\(stores[0].name)が完成し、営業を開始しました")
        return true
    }

    private func finishOpeningPreparation() {
        stores[0].openingMonthsRemaining = nil
        tutorialStep = .runFirstMonth
        synchronizeParcelUse(for: stores[0])
        recordCityEvent(CityEvent(
            turn: turn, kind: .storeGrowth, title: "創業店がオープン",
            detail: "\(stores[0].name)が営業を開始しました",
            district: plot(id: stores[0].plotID)?.district, plotID: stores[0].plotID
        ))
    }

    /// 開店した週の来店。最初の週に商談と買取を試せるよう、1組ずつは必ず来る。
    func welcomeFirstCustomers() {
        guard let store = stores.first else { return }
        generateWeeklyCustomerLeads(forceTutorialStoreID: store.id)
        if let car = stores[0].inventory.first(where: { !$0.isInWorkshop && !$0.isReserved }) {
            ensureOpeningBuyer(for: car, storeIndex: 0)
        }
    }

    /// 準備を省いてその場で開店する。デモとテストだけが使う。
    func openFoundingStoreAtOnce() {
        guard isPreparingToOpen else { return }
        finishOpeningPreparation()
        welcomeFirstCustomers()
        recalculateAssets()
        save()
    }

    /// 開店の日まで、週を続けて進める。
    func advanceToOpening() {
        while isPreparingToOpen, !gameOver {
            let previousTurn = turn
            advanceWeek()
            guard turn > previousTurn else { return }
        }
    }

    /// 開店まで進める前の確認文。
    var openingReadinessMessage: String {
        let target = GameTuning.Opening.stockTarget
        let bids = bidReservations.count
        var lines = ["仕入れた車は\(securedCarCount)台です（入庫待ちを含む）。"]
        if bids > 0 { lines.append("ほかに\(bids)台へ入札中で、結果は次の週に出ます。") }
        lines.append(securedCarCount < target
            ? "目安の\(target)台に足りません。開店まで進めると、その間の仕入れはできません。"
            : "開店まで進めると、その間の仕入れはできません。")
        return lines.joined()
    }

    // MARK: - 秘書の調査

    /// 店の地区で、どの車種を探す人が多く、近くの競合が何を並べているか。
    func marketSurvey(for store: Store) -> MarketSurvey? {
        guard let district = plot(id: store.plotID)?.district else { return nil }
        let rivals = competitors.compactMap { competitor -> MarketSurvey.Rival? in
            let branches = competitor.branches.filter { plot(id: $0.plotID)?.district == district }
            guard !branches.isEmpty else { return nil }
            var stock: [VehicleCategory: Int] = [:]
            for bucket in branches.flatMap(\.inventory) { stock[bucket.category, default: 0] += bucket.count }
            return MarketSurvey.Rival(id: competitor.id, name: competitor.name, strategy: competitor.strategy, stock: stock)
        }
        let weights = leadCategoryWeights(in: district)
        let total = max(0.01, weights.reduce(0) { $0 + $1.1 })
        let demands = weights.map { category, weight in
            let prices = auctionListings
                .filter { $0.category == category && VehicleCatalog.entry(id: $0.modelID)?.isRareClassic != true }
                .map(\.marketPrice).sorted()
            return MarketSurvey.Demand(
                category: category, customerShare: weight / total,
                rivalStock: rivals.reduce(0) { $0 + $1.stock[category, default: 0] },
                auctionPrice: prices.isEmpty ? nil : prices[prices.count / 2]
            )
        }.sorted { $0.customerShare > $1.customerShare }
        return MarketSurvey(district: district, demands: demands, rivals: rivals)
    }

    /// 秘書が最初の仕入れに勧める車種。探す人の割合が高く、近くの競合が置いていないものを選ぶ。
    func recommendedOpeningCategories(for store: Store) -> [VehicleCategory] {
        guard let survey = marketSurvey(for: store) else { return [] }
        func score(_ demand: MarketSurvey.Demand) -> Double {
            demand.customerShare * (demand.rivalStock > 0 ? GameTuning.Opening.rivalStockDiscount : 1)
        }
        return survey.demands.sorted { score($0) > score($1) }
            .prefix(GameTuning.Opening.focusCategories).map(\.category)
    }

    /// 秘書が勧める今週の出品。勧めた車種で、大きな故障がなく、相場で落札しても粗利が残る車。
    /// 1つの車種に偏らないよう、車種ごとにいちばん良い車を先に入れる。
    func openingAuctionPicks(for store: Store, winChance: (AuctionListing) -> Double) -> [AuctionListing] {
        let ranked = auctionListings.compactMap { listing -> (listing: AuctionListing, score: Double)? in
            guard store.advisedCategories.contains(listing.category),
                  listing.fault == .none || listing.fault == .minor,
                  VehicleCatalog.entry(id: listing.modelID)?.isRareClassic != true,
                  let profit = auctionExpectedGrossProfit(for: listing, storeID: store.id, maxPrice: listing.marketPrice),
                  profit > 0 else { return nil }
            return (listing, Double(profit) * winChance(listing))
        }
        .sorted { $0.score > $1.score }.map(\.listing)
        let best = store.advisedCategories.compactMap { category in ranked.first { $0.category == category } }
        let others = ranked.filter { listing in !best.contains { $0.id == listing.id } }
        return Array((best + others).prefix(GameTuning.Opening.auctionPicks))
    }
}

/// 秘書がまとめた、店の周りの人気車種と競合。
struct MarketSurvey {
    struct Demand: Identifiable {
        let category: VehicleCategory
        /// 車を探すお客様のうち、この車種を希望する人の割合。
        let customerShare: Double
        let rivalStock: Int
        /// 今週の業者オークションの落札相場の真ん中。出品がなければ nil。
        let auctionPrice: Int?
        var id: VehicleCategory { category }
    }

    struct Rival: Identifiable {
        let id: UUID
        let name: String
        let strategy: String
        let stock: [VehicleCategory: Int]
        var total: Int { stock.values.reduce(0, +) }
        var mainCategories: [VehicleCategory] {
            stock.filter { $0.value > 0 }
                .sorted { $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value }
                .prefix(3).map(\.key)
        }
    }

    let district: DistrictKind
    let demands: [Demand]
    let rivals: [Rival]
}
