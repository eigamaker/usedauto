import Foundation

/// 車の売り先のうち、店頭の実績に数えないもの。
enum VehicleSaleChannel {
    static let bulk = "業者へ一括"
    static let order = "注文販売"
    static let awayFromDisplay = ["AA出品", "法人一括販売", bulk, order]
}

/// 在庫を持たずに受けた注文。納車の週に車を仕入れ、代金を受け取る。
struct VehicleOrder: Identifiable, Codable, Hashable {
    let id: UUID
    let storeID: UUID
    let modelID: String
    let category: VehicleCategory
    let modelYear: Int
    let mileage: Int
    let quality: Double
    let price: Int
    let expectedCost: Int
    let dueTurn: Int
    let purpose: CustomerPurpose

    var vehicleName: String { VehicleCatalog.entry(id: modelID)?.fullName ?? category.name }
    var expectedGross: Int { price - expectedCost }
}

/// 守りの打ち手のうち、週をまたいで続くもの。
struct CompanyMeasures: Codable, Hashable {
    /// 今週の締めで特別損益に入れる額。現金は打ち手を実行したときに動いている。
    var pendingExtraordinary = 0
    var pendingNotes: [String] = []
    var wageCutPercent = 0
    var wageCutWeeksRemaining = 0
    var deferralWeeksRemaining = 0
    var nextDeferralTurn = 0
    var orders: [VehicleOrder] = []

    var isDeferringInterest: Bool { deferralWeeksRemaining > 0 }
    /// 給料を下げた後に、社員1人が1週間で辞める確率。
    var weeklyUnrest: Double {
        wageCutWeeksRemaining > 0 ? Double(wageCutPercent) * GameTuning.Measures.wageCutWeeklyRiskPerPercent : 0
    }
}

struct IdleCost: Hashable {
    let payroll: Int
    let rent: Int
    let overhead: Int
    let depreciation: Int
    var cash: Int { payroll + rent + overhead }
    var fixedCosts: Int { cash + depreciation }
}

/// 打ち手を実行したときに、その場で動く額。`extraordinary` は税と手数料を引いた後の特別損益。
struct MeasureOutcome: Hashable {
    let cash: Int
    let extraordinary: Int
}

struct LandSaleQuote: Hashable {
    let plots: [LandPlot]
    /// 地図に出ている今の値段と、投資会社が払う額。
    let marketPrice: Int
    let price: Int
    let bookCost: Int
    let fee: Int
    let tax: Int
    let monthlyRent: Int
    let landTax: Int

    var outcome: MeasureOutcome { MeasureOutcome(cash: price - fee - tax, extraordinary: price - fee - bookCost - tax) }
    /// 売った額に対する、1年分の賃料の割合。借入の年利と比べる。
    var rentYieldPercent: Double { price > 0 ? Double(monthlyRent * 12) / Double(price) * 100 : 0 }
}

struct LandPurchaseQuote: Hashable {
    let plot: LandPlot
    let price: Int
    let cost: Int
    let currentRent: Int
    let landTax: Int
    var total: Int { price + cost }
}

struct ShrinkQuote: Hashable {
    let type: StoreType
    let keptPlotIDs: [Int]
    let releasedPlots: [LandPlot]
    let removedFacilities: [StoreFacility]
    let constructionCost: Int
    let weeks: Int
    let outcome: MeasureOutcome
    let monthlySaving: Int
    let obstacle: String?
}

struct RelocationQuote: Identifiable, Hashable {
    let plot: LandPlot
    let footprint: [LandPlot]
    let mode: AcquisitionMode
    let landCost: Int
    let constructionCost: Int
    let weeks: Int
    let outcome: MeasureOutcome
    let monthlyLandCost: Int
    let keptCustomers: Int
    var id: Int { plot.id }
}

/// 店をたたむか、競合に売るときの内訳。
struct StoreExitQuote: Hashable {
    let buyerID: UUID?
    let buyerName: String?
    let land: Int
    let building: Int
    let inventory: Int
    let goodwill: Int
    let severance: Int
    let feeAndTax: Int
    let outcome: MeasureOutcome
}

/// 新聞に載る、起きるとは限らない前触れ。
struct EconomicSignal: Hashable {
    let headline: String
    let body: String
    let isPositive: Bool
}

extension GameEngine {
    // MARK: - 特別損益と、店を開けていない間の費用

    func recordExtraordinary(_ amount: Int, _ title: String) {
        guard amount != 0 else { return }
        measures.pendingExtraordinary += amount
        measures.pendingNotes.append("特別\(amount > 0 ? "利益" : "損失")：\(title) \(amount.currency)")
    }

    func monthlyIdleCost(for store: Store) -> IdleCost {
        IdleCost(
            payroll: Int((Double(monthlyPersonnelCost(for: store)) * GameTuning.Measures.idlePayrollRate).rounded()),
            rent: monthlyRent(for: store),
            overhead: Int((Double(monthlyOverheadCost(for: store)) * GameTuning.Measures.idleOverheadRate).rounded()),
            depreciation: depreciationCost(of: store, weeks: 4)
        )
    }

    /// 建物や設備の、減価償却を引いた帳簿の価値。
    func bookValue(of cost: Int, at store: Store) -> Int {
        let weeks = GameTuning.StoreCosts.depreciationWeeks
        return cost * max(0, weeks - (turn - store.builtTurn)) / weeks
    }

    /// 直近4週の1台の限界利益で、この固定費を払うのに要る台数。
    func breakEvenUnits(monthlyFixedCosts: Int) -> Int? {
        let figures = ManagementFigures(reports.prefix(4))
        let contribution = figures.contributionProfit - figures.serviceGrossProfit
        guard figures.sales > 0, contribution > 0 else { return nil }
        let remaining = max(0, monthlyFixedCosts - figures.serviceGrossProfit * 4 / max(1, figures.weeks))
        return (remaining * figures.sales + contribution - 1) / contribution
    }

    // MARK: - 土地

    /// 土地の買い手が、地図の値段の何倍を払うか。金利が上がり、融資が締まるほど下がる。
    var landBuyerFactor: Double {
        let tuning = GameTuning.Land.self
        let factor = tuning.buyerBaseFactor
            - (economicState.baseInterestRatePercent - 1) * tuning.buyerDropPerRatePoint
            + (economicState.creditAvailabilityIndex - 1) * tuning.buyerCreditEffect
        return min(tuning.buyerFactorRange.upperBound, max(tuning.buyerFactorRange.lowerBound, factor))
    }

    func landSaleQuote(storeID: UUID, plotIDs: [Int]) -> LandSaleQuote? {
        guard let store = stores.first(where: { $0.id == storeID }) else { return nil }
        let sold = ownedPlots(of: store).filter { plotIDs.contains($0.id) }
        guard !sold.isEmpty else { return nil }
        let market = sold.reduce(0) { $0 + $1.price }
        let price = Int((Double(market) * landBuyerFactor).rounded())
        let book = sold.reduce(0) { $0 + (store.landCosts[$1.id] ?? $1.price) }
        let fee = Int((Double(price) * GameTuning.Land.brokerageRate).rounded(.up))
        let tax = Int((Double(max(0, price - fee - book)) * GameTuning.Land.gainTaxRate).rounded())
        return LandSaleQuote(
            plots: sold, marketPrice: market, price: price, bookCost: book, fee: fee, tax: tax,
            monthlyRent: sold.reduce(0) { $0 + $1.monthlyRent }, landTax: monthlyLandTax(onPrice: market)
        )
    }

    /// 土地を売り、同じ場所を今の賃料で借りて営業を続ける。
    @discardableResult
    func sellAndLeaseBack(storeID: UUID, plotIDs: [Int]) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              let quote = landSaleQuote(storeID: storeID, plotIDs: plotIDs) else { return false }
        cash += quote.outcome.cash
        finance.investingCF += quote.outcome.cash
        recordExtraordinary(quote.outcome.extraordinary, "\(stores[index].name)の土地の売却")
        for plot in quote.plots {
            stores[index].landCosts[plot.id] = nil
            stores[index].leaseContracts.append(PlotLeaseContract(
                plotID: plot.id, monthlyRent: plot.monthlyRent, nextReviewTurn: turn + 48, announcedMonthlyRent: nil
            ))
        }
        if stores[index].ownedPlotIDs.isEmpty { stores[index].acquisition = .lease }
        finishMeasure(
            title: "\(stores[index].name)の土地を売却",
            detail: "\(quote.price.currency)で売り、同じ場所を月\(quote.monthlyRent.currency)で借りて営業を続けます", plotID: stores[index].plotID
        )
        return true
    }

    func landPurchaseQuote(storeID: UUID, plotID: Int) -> LandPurchaseQuote? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let contract = store.leaseContracts.first(where: { $0.plotID == plotID }),
              let plot = plot(id: plotID) else { return nil }
        let price = Int((Double(plot.price) * (plot.isForSale ? 1 : 1 + GameTuning.Land.unlistedPremiumRate)).rounded())
        return LandPurchaseQuote(
            plot: plot, price: price, cost: Int((Double(price) * GameTuning.Land.purchaseCostRate).rounded(.up)),
            currentRent: contract.monthlyRent, landTax: monthlyLandTax(onPrice: plot.price)
        )
    }

    @discardableResult
    func buyLeasedLand(storeID: UUID, plotID: Int) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              let quote = landPurchaseQuote(storeID: storeID, plotID: plotID), cash >= quote.total else { return false }
        cash -= quote.total
        finance.investingCF -= quote.total
        stores[index].leaseContracts.removeAll { $0.plotID == plotID }
        // 契約がすべてなくなった店は、以後の区画も買って増やす。先に直さないと、持ち物なしと見なされる。
        if stores[index].leaseContracts.isEmpty { stores[index].acquisition = .purchase }
        stores[index].landCosts[plotID] = quote.total
        finishMeasure(title: "\(stores[index].name)の借地を買い取り", detail: "\(quote.total.currency)で取得しました", plotID: plotID)
        return true
    }

    private func finishMeasure(title: String, detail: String, plotID: Int? = nil, isPositive: Bool = true) {
        recordCityEvent(CityEvent(
            turn: turn, kind: .storeGrowth, title: title, detail: detail,
            district: plotID.flatMap { plot(id: $0)?.district }, plotID: plotID, isPositive: isPositive
        ))
        recalculateAssets()
        assertGridOccupancyIntegrity()
        save()
    }

    // MARK: - 休業と設備

    /// 休業や移転を始められない理由。
    func idleObstacle(for store: Store) -> String? {
        if store.openingMonthsRemaining != nil { return "開店してからできます" }
        if store.isRenovating { return "改装工事が終わるまでできません" }
        if store.inventory.contains(where: \.isInWorkshop)
            || customerCustomizationOrders.contains(where: { $0.storeID == store.id && $0.status == .active }) {
            return "工場で作業中の車があります"
        }
        return nil
    }

    @discardableResult
    func suspendStore(_ storeID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }), stores[index].isOperational,
              idleObstacle(for: stores[index]) == nil else { return false }
        stores[index].idleReason = .suspended
        dismissVisitors(of: storeID)
        finishMeasure(title: "\(stores[index].name)が休業", detail: "再開するまで客は来ません。費用の一部はかかり続けます",
                      plotID: stores[index].plotID, isPositive: false)
        return true
    }

    @discardableResult
    func reopenStore(_ storeID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }), stores[index].idleReason == .suspended else { return false }
        stores[index].idleReason = nil
        finishMeasure(title: "\(stores[index].name)が営業を再開", detail: "来週からお客さんが来ます", plotID: stores[index].plotID)
        return true
    }

    private func dismissVisitors(of storeID: UUID) {
        buyerLeads.removeAll { $0.storeID == storeID }
        purchaseCases.removeAll { $0.storeID == storeID }
        customerCustomizationOrders.removeAll { $0.storeID == storeID }
    }

    func facilityRemovalObstacle(_ facility: StoreFacility, at store: Store) -> String? {
        if facility.workshopBaysUsed(by: store) || (facility.serviceBays + facility.customizationBays > 0
            && customerCustomizationOrders.contains { $0.storeID == store.id && $0.status == .active }) {
            return "作業中の車があります"
        }
        return nil
    }

    func facilityRemovalOutcome(_ facility: StoreFacility, at store: Store) -> MeasureOutcome {
        let recovered = Int(Double(facility.installationCost) * GameTuning.Measures.facilityRecoveryRate)
        return MeasureOutcome(cash: recovered, extraordinary: recovered - bookValue(of: facility.installationCost, at: store))
    }

    @discardableResult
    func removeFacility(_ facility: StoreFacility, from storeID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }), stores[index].facilities.contains(facility),
              facilityRemovalObstacle(facility, at: stores[index]) == nil else { return false }
        let outcome = facilityRemovalOutcome(facility, at: stores[index])
        stores[index].facilities.remove(facility)
        cash += outcome.cash
        finance.investingCF += outcome.cash
        recordExtraordinary(outcome.extraordinary, "\(stores[index].name)の\(facility.name)を手放した損")
        recalculateAssets()
        save()
        return true
    }

    // MARK: - 小さい店へ、移転、売却

    func shrinkQuote(storeID: UUID, to type: StoreType) -> ShrinkQuote? {
        guard let store = stores.first(where: { $0.id == storeID }), let primary = plot(id: store.plotID),
              type.requiredGridCells < store.type.requiredGridCells else { return nil }
        // 今の区画だけで収まる残し方のうち、最初に見つかったもの。
        let others = store.plotIDs.filter { $0 != store.plotID }
        let choices: [Set<Int>] = type.requiredGridCells == 1 ? [[store.plotID]] : others.map { [store.plotID, $0] }
        let kept = choices.first { choice in
            Set(GridStorePlacementAdapter.footprintPlots(
                startingAt: primary, type: type, plots: plots, map: CityMapDefinition.suihama,
                acquisitionMode: store.acquisition, occupiedBy: store.id, requiredExistingIDs: choice
            ).map(\.id)) == choice
        }
        let released = store.plotIDs.filter { !(kept ?? Set(store.plotIDs)).contains($0) }
        let land = landSaleQuote(storeID: storeID, plotIDs: released)?.outcome
        let facilities = store.facilities.filter { $0.minimumGridCells > type.requiredGridCells }.sorted { $0.rawValue < $1.rawValue }
        let removals = facilities.map { facilityRemovalOutcome($0, at: store) }
        let cost = Int((Double(GameTuning.StoreCosts.renovationMinimumCost) * economicCostMultipliers.construction).rounded())
        let writeOff = bookValue(of: store.type.buildCost - type.buildCost, at: store)
        var smaller = store
        smaller.type = type
        smaller.plotIDs = kept.map { Array($0) } ?? store.plotIDs
        smaller.leaseContracts.removeAll { released.contains($0.plotID) }
        smaller.facilities.subtract(facilities)
        let stock = store.inventoryCount + incomingCount(for: storeID)
        let obstacle = idleObstacle(for: store)
            ?? (kept == nil ? "今の区画の並びでは小さくできません" : nil)
            ?? (stock > type.capacity ? "在庫と入庫待ちを\(type.capacity)台以下に減らすとできます" : nil)
            ?? (CityAssetCatalog.definition(for: type.cityAssetID).allowedDistricts.contains(primary.district) ? nil : "この地区には建てられません")
        return ShrinkQuote(
            type: type, keptPlotIDs: store.plotIDs.filter { !released.contains($0) }, releasedPlots: released.compactMap { plot(id: $0) },
            removedFacilities: facilities, constructionCost: cost, weeks: type.renovationMonths(from: store.type),
            outcome: MeasureOutcome(
                cash: (land?.cash ?? 0) + removals.reduce(0) { $0 + $1.cash } - cost,
                extraordinary: (land?.extraordinary ?? 0) + removals.reduce(0) { $0 + $1.extraordinary } - writeOff - cost
            ),
            monthlySaving: monthlyOverheadCost(for: store) + monthlyRent(for: store) + depreciationCost(of: store, weeks: 4)
                - monthlyOverheadCost(for: smaller) - monthlyRent(for: smaller) - depreciationCost(of: smaller, weeks: 4),
            obstacle: obstacle
        )
    }

    @discardableResult
    func shrinkStore(_ storeID: UUID, to type: StoreType) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              let quote = shrinkQuote(storeID: storeID, to: type), quote.obstacle == nil,
              cash + quote.outcome.cash >= 0 else { return false }
        let released = quote.releasedPlots.map(\.id)
        cash += quote.outcome.cash
        finance.investingCF += quote.outcome.cash
        recordExtraordinary(quote.outcome.extraordinary, "\(stores[index].name)の縮小")
        stores[index].plotIDs = quote.keptPlotIDs
        stores[index].leaseContracts.removeAll { released.contains($0.plotID) }
        for id in released { stores[index].landCosts[id] = nil }
        stores[index].facilities.subtract(quote.removedFacilities)
        stores[index].pendingType = type
        stores[index].renovationMonthsRemaining = quote.weeks
        vacate(released)
        synchronizeParcelUse(for: stores[index])
        finishMeasure(title: "\(stores[index].name)を縮小", detail: "\(type.name)への工事を始めました。完成まで\(quote.weeks)週間です",
                      plotID: stores[index].plotID, isPositive: false)
        return true
    }

    private func vacate(_ plotIDs: [Int]) {
        for plotID in plotIDs {
            guard let index = plots.firstIndex(where: { $0.id == plotID }) else { continue }
            plots[index].occupant = .available
            plots[index].structure = .vacant
            plots[index].currentUse = .vacant
        }
    }

    /// 地区ごとに、立地の良い空き区画を1つずつ。
    func relocationQuotes(storeID: UUID, mode: AcquisitionMode) -> [RelocationQuote] {
        guard let store = stores.first(where: { $0.id == storeID }), let current = plot(id: store.plotID) else { return [] }
        let byID = Dictionary(uniqueKeysWithValues: plots.map { ($0.id, $0) })
        let land = landSaleQuote(storeID: storeID, plotIDs: store.plotIDs)?.outcome
        let recovered = store.type.buildCost * GameTuning.StoreCosts.closingBuildingRecoveryTenths / 10
        let loss = recovered - bookValue(of: store.type.buildCost, at: store)
        let moving = Int(Double(store.facilityInvestment) * GameTuning.Measures.relocationFacilityMovingRate)
        return DistrictKind.allCases.compactMap { kind in
            let site = plots
                .filter { $0.district == kind && $0.development == nil && isAvailable($0.occupant) }
                .sorted { $0.visibility * $0.access * $0.traffic > $1.visibility * $1.access * $1.traffic }
                .lazy
                .map { plot in
                    (plot, GridStorePlacementAdapter.footprintPlots(
                        startingAt: plot, type: store.type, plotByID: byID, map: CityMapDefinition.suihama, acquisitionMode: mode
                    ))
                }
                .first { $0.1.count == store.type.requiredGridCells }
            guard let (plot, footprint) = site else { return nil }
            let landCost = landAcquisitionCost(for: footprint, mode: mode)
            let construction = Int((Double(demolitionCost(for: footprint) + store.type.buildCost + moving)
                * economicCostMultipliers.construction).rounded())
            let rate = kind == current.district ? GameTuning.Measures.relocationCustomerRate.sameDistrict
                : GameTuning.Measures.relocationCustomerRate.otherDistrict
            return RelocationQuote(
                plot: plot, footprint: footprint, mode: mode, landCost: landCost, constructionCost: construction,
                weeks: store.type.constructionMonths + 1,
                outcome: MeasureOutcome(cash: (land?.cash ?? 0) + recovered - landCost - construction,
                                        extraordinary: (land?.extraordinary ?? 0) + loss - moving),
                monthlyLandCost: mode == .lease ? footprint.reduce(0) { $0 + $1.monthlyRent }
                    : monthlyLandTax(onPrice: footprint.reduce(0) { $0 + $1.price }),
                keptCustomers: Int((Double(store.customers.count) * rate).rounded())
            )
        }
    }

    @discardableResult
    func relocateStore(_ storeID: UUID, using quote: RelocationQuote) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }), idleObstacle(for: stores[index]) == nil,
              let quote = relocationQuotes(storeID: storeID, mode: quote.mode).first(where: { $0.id == quote.id }),
              cash + quote.outcome.cash >= 0 else { return false }
        cash += quote.outcome.cash
        finance.investingCF += quote.outcome.cash
        recordExtraordinary(quote.outcome.extraordinary, "\(stores[index].name)の移転")
        vacate(stores[index].plotIDs)
        stores[index].plotID = quote.plot.id
        stores[index].plotIDs = quote.footprint.map(\.id)
        stores[index].acquisition = quote.mode
        stores[index].leaseContracts = quote.mode == .purchase ? [] : quote.footprint.map {
            PlotLeaseContract(plotID: $0.id, monthlyRent: $0.monthlyRent, nextReviewTurn: turn + 48, announcedMonthlyRent: nil)
        }
        stores[index].landCosts = quote.mode == .purchase
            ? Dictionary(uniqueKeysWithValues: quote.footprint.map { ($0.id, $0.price) }) : [:]
        stores[index].builtTurn = turn
        stores[index].openingMonthsRemaining = quote.weeks
        stores[index].idleReason = .relocating
        // 近い順の記録はないので、新しく買ってくれた客から残す。
        stores[index].customers = Array(stores[index].customers.sorted { $0.soldTurn > $1.soldTurn }.prefix(quote.keptCustomers))
        for plot in quote.footprint {
            guard let plotIndex = plots.firstIndex(where: { $0.id == plot.id }) else { continue }
            plots[plotIndex].occupant = .player(storeID: storeID)
            plots[plotIndex].structure = .vacant
        }
        dismissVisitors(of: storeID)
        synchronizeParcelUse(for: stores[index])
        finishMeasure(title: "\(stores[index].name)が移転", detail: "\(quote.plot.district.name)へ移ります。開店まで\(quote.weeks)週間です", plotID: quote.plot.id)
        return true
    }

    /// 店にある車、出品中の車、入庫待ちの車の仕入れ値の合計。
    private func stockCost(of store: Store) -> Int {
        store.inventory.reduce(0) { $0 + $1.averageCost * $1.count }
            + auctionConsignments.filter { $0.storeID == store.id }.reduce(0) { $0 + $1.vehicle.averageCost * $1.vehicle.count }
            + inboundShipments.filter { $0.storeID == store.id }.reduce(0) { $0 + $1.unitCost * $1.count }
    }

    /// 店を閉じ、土地、建物、在庫を別々に売る。
    func closingQuote(storeID: UUID) -> StoreExitQuote? {
        guard let store = stores.first(where: { $0.id == storeID }) else { return nil }
        let land = landSaleQuote(storeID: storeID, plotIDs: store.plotIDs)
        let investment = store.type.buildCost + store.facilityInvestment
        let building = investment * GameTuning.StoreCosts.closingBuildingRecoveryTenths / 10
        let stock = stockCost(of: store)
        let inventory = stock * GameTuning.StoreCosts.closingInventoryRecoveryTenths / 10
        let severance = store.employees.reduce(0) { $0 + severancePay(for: $1) }
        return StoreExitQuote(
            buyerID: nil, buyerName: nil, land: land?.price ?? 0, building: building, inventory: inventory, goodwill: 0,
            severance: severance, feeAndTax: (land?.fee ?? 0) + (land?.tax ?? 0),
            outcome: MeasureOutcome(
                cash: (land?.outcome.cash ?? 0) + building + inventory - severance,
                extraordinary: (land?.outcome.extraordinary ?? 0) + building - bookValue(of: investment, at: store)
                    + inventory - stock - severance
            )
        )
    }

    func closeStore(_ storeID: UUID) {
        guard stores.count > 1, let store = stores.first(where: { $0.id == storeID }),
              let quote = closingQuote(storeID: storeID) else { return }
        settleExit(of: store, quote: quote)
        vacate(store.plotIDs)
        finishMeasure(title: "\(store.name)を閉店", detail: "土地、建物、在庫を手放しました", plotID: store.plotID, isPositive: false)
    }

    /// 店を社員、在庫、固定客ごと競合に売る。買える現金のある会社がなければ nil。
    func storeSaleQuote(storeID: UUID) -> StoreExitQuote? {
        guard let store = stores.first(where: { $0.id == storeID }), idleObstacle(for: store) == nil else { return nil }
        let demand = min(1.1, marketDemandIndex)
        let land = Int((Double(ownedPlots(of: store).reduce(0) { $0 + $1.price }) * landBuyerFactor).rounded())
        let investment = bookValue(of: store.type.buildCost + store.facilityInvestment, at: store)
        let building = Int(Double(investment) * GameTuning.Measures.storeSaleBuildingFactor * demand)
        let stock = stockCost(of: store)
        let inventory = Int(Double(stock) * GameTuning.Measures.storeSaleInventoryFactor * min(1, demand))
        let recentProfit = reports.prefix(4).flatMap(\.storeResults).filter { $0.storeID == storeID }.reduce(0) { $0 + $1.operatingProfit }
        let goodwill = store.customers.count * GameTuning.Measures.storeSaleValuePerCustomer + max(0, Int(Double(recentProfit * 6) * demand))
        let price = land + building + inventory + goodwill
        guard let buyer = competitors.filter({ $0.cash >= price + 500 }).max(by: { $0.cash < $1.cash }) else { return nil }
        let landBook = ownedPlots(of: store).reduce(0) { $0 + (store.landCosts[$1.id] ?? $1.price) }
        let fee = Int((Double(price) * GameTuning.Land.brokerageRate).rounded(.up))
        let gain = price - fee - landBook - investment - stock
        let tax = Int((Double(max(0, gain)) * GameTuning.Land.gainTaxRate).rounded())
        return StoreExitQuote(
            buyerID: buyer.id, buyerName: buyer.name, land: land, building: building, inventory: inventory, goodwill: goodwill,
            severance: 0, feeAndTax: fee + tax, outcome: MeasureOutcome(cash: price - fee - tax, extraordinary: gain - tax)
        )
    }

    @discardableResult
    func sellStoreToCompetitor(_ storeID: UUID) -> Bool {
        guard stores.count > 1, let store = stores.first(where: { $0.id == storeID }), let quote = storeSaleQuote(storeID: storeID),
              let buyer = competitors.firstIndex(where: { $0.id == quote.buyerID }) else { return false }
        settleExit(of: store, quote: quote)
        vacate(store.plotIDs)
        competitors[buyer].cash -= quote.land + quote.building + quote.inventory + quote.goodwill
        competitors[buyer].branches.append(CompetitorBranch(
            plotID: store.plotID, capacity: store.type.capacity,
            inventory: store.inventory.map {
                CompetitorInventoryBucket(category: $0.category, count: $0.count, averageCost: $0.averageCost, averageQuality: $0.quality,
                                          productState: $0.productState, productGrade: $0.productGrade)
            },
            priceIndex: store.priceIndex, advertising: 90, reputation: store.reputation, facilities: store.facilities,
            marketPolicy: store.marketPolicy, expertise: store.expertise, lastRevenue: 0, lastProfit: 0
        ))
        if let index = plots.firstIndex(where: { $0.id == store.plotID }) {
            plots[index].occupant = .competitor(name: competitors[buyer].name)
            plots[index].structure = .roadside
        }
        finishMeasure(title: "\(store.name)を\(competitors[buyer].name)へ売却",
                      detail: "社員、在庫、固定客も引き継がれ、これからは競合の店になります", plotID: store.plotID, isPositive: false)
        return true
    }

    private func settleExit(of store: Store, quote: StoreExitQuote) {
        cash += quote.outcome.cash
        finance.investingCF += quote.outcome.cash
        recordExtraordinary(quote.outcome.extraordinary, quote.buyerName.map { "\(store.name)を\($0)へ売却" } ?? "\(store.name)の閉店")
        stores.removeAll { $0.id == store.id }
        // 今週この店で売った分は、締めで失われないよう、残る店に付け替える。
        if !stores.isEmpty {
            stores[0].pendingManualSales += store.pendingManualSales
            stores[0].pendingManualRevenue += store.pendingManualRevenue
            stores[0].pendingManualCOGS += store.pendingManualCOGS
            stores[0].pendingCustomizationRevenue += store.pendingCustomizationRevenue
            stores[0].pendingCustomizationCOGS += store.pendingCustomizationCOGS
        }
        auctionConsignments.removeAll { $0.storeID == store.id }
        inboundShipments.removeAll { $0.storeID == store.id }
        bidReservations.removeAll { $0.storeID == store.id }
        networkAuctionBidReservations.removeAll { $0.storeID == store.id }
        procurementInstructions.removeAll { $0.storeID == store.id }
        measures.orders.removeAll { $0.storeID == store.id }
        dismissVisitors(of: store.id)
    }

    // MARK: - 在庫

    /// 業者がその場で払う1台の値段。出品より安いが、必ず売れてすぐ現金になる。
    func bulkSalePrice(for unit: InventoryBatch, store: Store) -> Int {
        Int(Double(consignmentQuote(for: unit, store: store).proceeds) * GameTuning.Measures.bulkSaleFactor)
    }

    func bulkSaleCandidates(at store: Store) -> [InventoryBatch] {
        store.inventory
            .filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved && bulkSalePrice(for: $0, store: store) > 0 }
            .sorted { inventoryAgeWeeks(for: $0) > inventoryAgeWeeks(for: $1) }
    }

    @discardableResult
    func sellInBulk(storeID: UUID, inventoryIDs: Set<UUID>) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID && ($0.isOperational || $0.isIdle) }) else { return false }
        let store = stores[index]
        let sold = bulkSaleCandidates(at: store).filter { inventoryIDs.contains($0.id) }
        guard !sold.isEmpty else { return false }
        for unit in sold {
            let price = bulkSalePrice(for: unit, store: store)
            cash += price * unit.count
            stores[index].pendingManualSales += unit.count
            stores[index].pendingManualRevenue += price * unit.count
            stores[index].pendingManualCOGS += unit.averageCost * unit.count
            recordVehicleSale(storeID: storeID, batch: unit, count: unit.count, channel: VehicleSaleChannel.bulk,
                              unitPrice: price, totalCashImpact: price * unit.count)
            simulationTransactionHandler?(SimulationVehicleTransaction(
                turn: turn, kind: .sold, storeID: storeID, source: nil, category: unit.category, count: unit.count,
                revenue: price * unit.count, cost: unit.averageCost * unit.count
            ))
        }
        let ids = Set(sold.map(\.id))
        stores[index].inventory.removeAll { ids.contains($0.id) }
        recalculateAssets()
        save()
        return true
    }

    /// 合う車が店になくても、取り寄せを待ってくれる客への見積もり。待てない客や、もうけの出ない注文は nil。
    func orderQuote(for lead: BuyerLead) -> VehicleOrder? {
        guard lead.desiredProductKind == .standard, let store = stores.first(where: { $0.id == lead.storeID }), store.isOperational,
              let district = plot(id: store.plotID)?.district else { return nil }
        let seed = lead.generatedTurn &* 1_987 &+ lead.budget &* 53 &+ lead.minimumModelYear &* 7 &+ store.plotID &* 131
            &+ Int(lead.priceSensitivity * 1_000)
        guard transactionRoll(seed: seed) < GameTuning.Measures.orderPatienceShare,
              !store.inventory.contains(where: { inventoryMatchesBuyer($0, lead: lead, storeID: store.id) }) else { return nil }
        let model: VehicleCatalogEntry? = switch lead.preference {
        case .category(let category): vehicleModel(for: category, seed: seed &+ 11)
        case .categoryOrigin(let category, let origin): vehicleModelIfAvailable(for: category, origin: origin, seed: seed &+ 11)
        case .maker(let category, let maker):
            VehicleCatalog.available(category: category, through: turn).first { $0.maker == maker && !$0.isRareClassic }
        case .exactModel(let id): VehicleCatalog.entry(id: id)
        case .budgetFirst: vehicleModel(for: .kei, seed: seed &+ 11)
        }
        guard let model, !model.isRareClassic else { return nil }
        let profile = usedVehicleProfile(for: model, seed: seed &+ 17, maximumAge: 8)
        let modelYear = max(profile.modelYear, lead.minimumModelYear)
        let mileage = min(profile.mileage, lead.maximumMileage)
        let quality = min(0.94, max(profile.quality, lead.minimumQuality))
        let retail = vehicleRetailValue(modelID: model.id, category: model.category, modelYear: modelYear, mileage: mileage, quality: quality, in: district)
        let price = min(lead.budget, Int(Double(retail) * store.priceIndex * GameTuning.Measures.orderPriceFactor))
        let cost = vehicleWholesaleValue(modelID: model.id, category: model.category, modelYear: modelYear, mileage: mileage, quality: quality, in: district)
            + GameTuning.Measures.orderHandlingCost
        guard price - cost >= 5 else { return nil }
        return VehicleOrder(
            id: lead.id, storeID: store.id, modelID: model.id, category: model.category, modelYear: modelYear, mileage: mileage,
            quality: quality, price: price, expectedCost: cost,
            dueTurn: turn + 2 + min(2, Int(transactionRoll(seed: seed &+ 23) * 3)), purpose: lead.purpose
        )
    }

    var orderOffers: [VehicleOrder] { buyerLeads.compactMap(orderQuote) }

    func orderWorkEffort(_ order: VehicleOrder) -> Int { salesWorkEffort(for: order.category) + 1 }

    @discardableResult
    func acceptOrder(_ order: VehicleOrder) -> Bool {
        guard let lead = buyerLeads.first(where: { $0.id == order.id }), let quote = orderQuote(for: lead),
              consumeOwnerWorkEffort(orderWorkEffort(quote)) else { return false }
        buyerLeads.removeAll { $0.id == lead.id }
        measures.orders.append(quote)
        save()
        return true
    }

    /// 納車の週を迎えた注文を仕上げ、代金から仕入れを引いた現金を返す。仕入れ値は、その週の相場で決まる。
    func settleVehicleOrders(notes: inout [String]) -> Int {
        var received = 0
        for order in measures.orders where order.dueTurn <= turn + 1 {
            guard let index = stores.firstIndex(where: { $0.id == order.storeID }),
                  let district = plot(id: stores[index].plotID)?.district else { continue }
            let seed = order.dueTurn &* 3_331 &+ order.price &* 17 &+ order.mileage / 100
            guard transactionRoll(seed: seed) >= GameTuning.Measures.orderFailureChance else {
                stores[index].reputation = max(0.40, stores[index].reputation - 0.01)
                notes.append("注文販売：\(order.vehicleName)は条件に合う車が見つからず、取り消しになりました")
                continue
            }
            let market = vehicleWholesaleValue(modelID: order.modelID, category: order.category, modelYear: order.modelYear,
                                               mileage: order.mileage, quality: order.quality, in: district)
            let cost = Int(Double(market) * (0.95 + transactionRoll(seed: seed &+ 7) * 0.14)) + GameTuning.Measures.orderHandlingCost
            let unit = InventoryBatch(modelID: order.modelID, category: order.category, count: 1, averageCost: cost, quality: order.quality,
                                      modelYear: order.modelYear, mileage: order.mileage, acquiredTurn: turn)
            received += order.price - cost
            recordVehicleAcquisition(storeID: order.storeID, source: .auction, modelID: order.modelID, category: order.category, count: 1,
                                     unitCost: cost, cashImpact: cost, modelYear: order.modelYear, mileage: order.mileage,
                                     quality: order.quality, arrivalTurn: nil, dispositionPlan: .retail)
            recordVehicleSale(storeID: order.storeID, batch: unit, count: 1, channel: VehicleSaleChannel.order,
                              unitPrice: order.price, totalCashImpact: order.price)
            let steps: [(SimulationVehicleTransaction.Kind, Int)] = [(.acquired, 0), (.sold, order.price)]
            for (kind, revenue) in steps {
                simulationTransactionHandler?(SimulationVehicleTransaction(
                    turn: turn, kind: kind, storeID: order.storeID, source: kind == .acquired ? .auction : nil,
                    category: order.category, count: 1, revenue: revenue, cost: cost
                ))
            }
            stores[index].pendingManualSales += 1
            stores[index].pendingManualRevenue += order.price
            stores[index].pendingManualCOGS += cost
            stores[index].customers.append(serviceCustomer(buying: unit, seed: seed &+ 389))
            notes.append("注文販売：\(order.vehicleName)を納車。売値\(order.price.currency)、粗利\((order.price - cost).currency)")
        }
        measures.orders.removeAll { $0.dueTurn <= turn + 1 }
        return received
    }

    // MARK: - 社員と借入

    /// 入ってすぐの人を除き、解雇には1か月分の給料を払う。
    func severancePay(for employee: StoreEmployee) -> Int { employee.tenureWeeks >= 2 ? employee.monthlyPay : 0 }

    func wageCutSaving(percent: Int) -> Int {
        stores.flatMap(\.employees).reduce(0) { $0 + $1.monthlySalary - reducedSalary($1, percent: percent) }
    }

    private func reducedSalary(_ employee: StoreEmployee, percent: Int) -> Int {
        max(1, Int((Double(employee.monthlySalary) * Double(100 - percent) / 100).rounded()))
    }

    @discardableResult
    func cutWages(percent: Int) -> Bool {
        guard [5, 10].contains(percent), measures.wageCutWeeksRemaining == 0, wageCutSaving(percent: percent) > 0 else { return false }
        for store in stores.indices {
            for person in stores[store].employees.indices {
                stores[store].employees[person].monthlySalary = reducedSalary(stores[store].employees[person], percent: percent)
            }
        }
        measures.wageCutPercent = percent
        measures.wageCutWeeksRemaining = GameTuning.Measures.wageCutWeeks
        measures.pendingNotes.append("全社員の月給を\(percent)%下げました。\(GameTuning.Measures.wageCutWeeks)週の間は、辞める人が増えます")
        save()
        return true
    }

    var canDeferInterest: Bool { debt > 0 && !measures.isDeferringInterest && turn >= measures.nextDeferralTurn }

    @discardableResult
    func requestInterestDeferral() -> Bool {
        guard canDeferInterest else { return false }
        measures.deferralWeeksRemaining = GameTuning.Measures.deferralWeeks
        measures.nextDeferralTurn = turn + GameTuning.Measures.deferralInterval
        measures.pendingNotes.append("銀行と相談し、\(GameTuning.Measures.deferralWeeks)週の利息を借入に上乗せすることになりました")
        save()
        return true
    }

    /// 今週の利息のうち、現金で払う額を返す。待ってもらっている間は借入が増える。給料の引き下げの期間もここで進める。
    func payInterest(_ interest: Int, notes: inout [String]) -> Int {
        if measures.wageCutWeeksRemaining > 0 { measures.wageCutWeeksRemaining -= 1 }
        guard measures.isDeferringInterest else { return interest }
        measures.deferralWeeksRemaining -= 1
        debt += interest
        if !measures.isDeferringInterest { notes.append("利息の支払いを待ってもらう期間が終わりました。来週から現金で払います") }
        return 0
    }

    // MARK: - 景気の前触れ

    /// 本当に起きる出来事の前触れに、起きないものを混ぜて返す。画面では区別しない。
    var economicSignals: [EconomicSignal] {
        var kinds = scheduledEconomicEvents.filter { $0.signalStartTurn <= turn && turn < $0.startTurn }.map(\.kind)
        let rumored = EconomicEventKind.allCases.filter { $0 != .globalEquityCrash }
        let interval = GameTuning.Economy.falseSignalInterval
        for slot in 0..<(maxTurns / interval) {
            let seed = simulationSeed &+ 703_001 &+ slot &* 97
            let start = 16 + slot * interval + Int(transactionRoll(seed: seed) * Double(interval - 12))
            let length = 3 + Int(transactionRoll(seed: seed &+ 7) * 5)
            guard (start..<(start + length)).contains(turn) else { continue }
            let kind = rumored[min(rumored.count - 1, Int(transactionRoll(seed: seed &+ 13) * Double(rumored.count)))]
            // 本物とすぐ続くと「外れ」にならないので、近くに同じ出来事があれば載せない。
            if !scheduledEconomicEvents.contains(where: { $0.kind == kind && abs($0.startTurn - start) < 16 }),
               !activeEconomicEvents.contains(where: { $0.kind == kind }) { kinds.append(kind) }
        }
        return Set(kinds).sorted { $0.rawValue < $1.rawValue }.map(\.signal)
    }
}

private extension StoreFacility {
    /// 自社の作業場で進めている車があるか。
    func workshopBaysUsed(by store: Store) -> Bool {
        store.inventory.contains { unit in
            guard let project = unit.workshopProject, !project.outsourced else { return false }
            switch project.kind {
            case .basicService, .repair, .refurbishment: return serviceBays > 0
            default: return customizationBays > 0
            }
        }
    }
}

private extension EconomicEventKind {
    var signal: EconomicSignal {
        let text: (String, String) = switch self {
        case .globalEquityCrash: ("海外株に荒い値動き", "調整は一時的とみる声と、売りが広がるとみる声があります。")
        case .housingCreditCrisis: ("住宅ローンの返済遅れが増加", "一部の地域に限られるとの見方と、銀行の貸し渋りにつながるとの見方があります。")
        case .broadEconomicBoom: ("企業の受注に明るさ", "景気の拡大が始まったとみる声がある一方、一時的な注文だという声もあります。")
        case .aiInvestmentBoom: ("データセンターの計画が相次ぐ", "大きな投資の始まりか、計画だけで終わるのか、見方は分かれています。")
        case .aiValuationCorrection: ("AI関連株に割高感", "業績が追いつくとの見方と、値下がりが近いとの見方が並んでいます。")
        case .geopoliticalOilCrisis: ("産油国の周辺で緊張", "供給への影響は小さいとの見方が多いものの、燃料高を警戒する声もあります。")
        case .newCarSupplyShortage: ("新車工場の部品に遅れ", "数週間で戻るとの説明ですが、納車が長引くとみる販売店もあります。")
        case .exportDemandSurge: ("海外業者の買い付けが目立つ", "中古車の輸出が増えるとの声と、今月だけの動きだとの声があります。")
        case .monetaryTightening: ("物価の上昇に中央銀行が言及", "利上げが近いとの見方と、まだ先だとの見方が分かれています。")
        case .monetaryEasing: ("利下げを求める声", "金融緩和に動くとの観測がありますが、見送りとの見方も残ります。")
        case .logisticsDisruption: ("港で荷物の滞り", "すぐに解消するとの見方と、陸送にも広がるとの見方があります。")
        case .regionalFactoryInvestment: ("大手メーカーが用地を視察", "工場の進出を期待する声がありますが、ほかの県も候補に挙がっています。")
        }
        return EconomicSignal(headline: text.0, body: text.1, isPositive: isPositive)
    }
}
