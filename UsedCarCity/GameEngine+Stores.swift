import Foundation

extension GameEngine {
    struct RemovedInventory {
        let averageCost: Int
        let quality: Double
        let modelID: String
        let modelYear: Int
        let mileage: Int
        let acquiredTurn: Int
        let vehicleIssue: VehicleIssueRecord?
    }

    /// Keeps the parcel's visible use in lockstep with the store lifecycle.
    /// The primary parcel owns the building or construction site; additional
    /// footprint parcels become engine-aligned display parking.
    func synchronizeParcelUse(for store: Store) {
        let targetType = store.pendingType ?? store.type
        let isConstruction = store.openingMonthsRemaining != nil
            || store.renovationMonthsRemaining != nil
        for plotID in store.plotIDs {
            guard let index = plots.firstIndex(where: { $0.id == plotID }) else { continue }
            if plotID == store.plotID {
                plots[index].currentUse = isConstruction
                    ? .construction(storeID: store.id, targetAssetID: targetType.cityAssetID)
                    : .playerFacility(storeID: store.id, assetID: store.type.cityAssetID)
            } else {
                plots[index].currentUse = .displayParking(storeID: store.id)
            }
        }
    }

    var gridOccupancyIssues: [GridStoreOccupancyIssue] {
        GridStorePlacementAdapter.validate(
            plots: plots,
            stores: stores,
            map: CityMapDefinition.suihama
        )
    }

    /// 創業前でも空き区画なら計画に進めます。ガイドの有無で出店可否は変わりません。
    func canPlanStore(on plot: LandPlot) -> Bool {
        if !stores.isEmpty { return true }
        return isAvailable(plot.occupant) && plot.development == nil
    }

    func inventoryCount(modelID: String, storeID: UUID? = nil) -> Int {
        stores.filter { storeID == nil || $0.id == storeID }.flatMap(\.inventory).filter { $0.modelID == modelID }.reduce(0) { $0 + $1.count }
    }

    func canBuild(on plot: LandPlot, type: StoreType, mode: AcquisitionMode) -> Bool {
        let footprint = footprintPlots(startingAt: plot, type: type, mode: mode)
        guard footprint.count == type.requiredGridCells else { return false }
        return cash >= totalBuildCost(for: footprint, type: type, mode: mode)
    }

    func footprintPlots(startingAt plot: LandPlot, type: StoreType) -> [LandPlot] {
        footprintPlots(
            startingAt: plot,
            type: type,
            mode: nil,
            occupiedBy: nil,
            requiredExistingIDs: []
        )
    }

    func footprintPlots(
        startingAt plot: LandPlot,
        type: StoreType,
        mode: AcquisitionMode
    ) -> [LandPlot] {
        footprintPlots(
            startingAt: plot,
            type: type,
            mode: mode,
            occupiedBy: nil,
            requiredExistingIDs: []
        )
    }

    func landAcquisitionCost(for footprint: [LandPlot], mode: AcquisitionMode) -> Int {
        footprint.reduce(0) { total, cell in
            total + (mode == .purchase ? cell.price : cell.monthlyRent * 3)
        }
    }

    func demolitionCost(for footprint: [LandPlot]) -> Int {
        footprint.reduce(0) { $0 + $1.structure.demolitionCost }
    }

    func totalBuildCost(
        for footprint: [LandPlot],
        type: StoreType,
        mode: AcquisitionMode,
        facilities: Set<StoreFacility> = []
    ) -> Int {
        let constructionBase = demolitionCost(for: footprint)
            + type.buildCost
            + facilities.reduce(0) { $0 + $1.installationCost }
        let adjustedConstruction = Int((Double(constructionBase) * economicCostMultipliers.construction).rounded())
        return landAcquisitionCost(for: footprint, mode: mode) + adjustedConstruction
    }

    @discardableResult
    func buildStore(
        on plot: LandPlot,
        type: StoreType,
        mode: AcquisitionMode,
        marketPolicy: StoreMarketPolicy = StoreMarketPolicy(),
        facilities: Set<StoreFacility> = [],
        loanAmount: Int
    ) -> Bool {
        // 1店舗目は創業店として即日開店します（案内の有無では変わりません）。
        let isFoundingStore = stores.isEmpty
        let footprint = footprintPlots(startingAt: plot, type: type, mode: mode)
        guard stores.count < 5,
              footprint.count == type.requiredGridCells,
              facilities.allSatisfy({ $0.minimumGridCells <= type.requiredGridCells }) else { return false }
        let total = totalBuildCost(for: footprint, type: type, mode: mode, facilities: facilities)
        guard cash + loanAmount >= total else { return false }
        cash += loanAmount - total
        debt += loanAmount
        finance.investingCF -= total
        finance.financingCF += loanAmount
        let store = Store(
            name: "\(plot.district.shortName)\(plot.localNumber)号店",
            plotID: plot.id,
            plotIDs: footprint.map(\.id),
            type: type,
            acquisition: mode,
            leaseContracts: mode == .lease ? footprint.map {
                PlotLeaseContract(
                    plotID: $0.id,
                    monthlyRent: $0.monthlyRent,
                    nextReviewTurn: turn + 48,
                    announcedMonthlyRent: nil
                )
            } : [],
            marketPolicy: marketPolicy,
            facilities: facilities,
            inventory: [],
            openingMonthsRemaining: isFoundingStore ? nil : type.constructionMonths
        )
        stores.append(store)
        for cell in footprint {
            guard let index = plots.firstIndex(where: { $0.id == cell.id }) else { continue }
            plots[index].occupant = .player(storeID: store.id)
            plots[index].structure = .vacant
        }
        synchronizeParcelUse(for: store)
        if isFoundingStore {
            tutorialStep = .purchaseInventory
            generateWeeklyCustomerLeads(forceTutorialStoreID: store.id)
            recordCityEvent(CityEvent(turn: turn, kind: .storeGrowth, title: "創業店がオープン", detail: "既存建物を解体し、\(store.plotIDs.count)セルを使った\(store.name)が営業を開始しました", district: plot.district, plotID: plot.id))
        }
        recalculateAssets()
        assertGridOccupancyIntegrity()
        save()
        return true
    }

    func closeStore(_ storeID: UUID) {
        guard stores.count > 1,
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        let store = stores[storeIndex]
        let storePlots = store.plotIDs.compactMap { plot(id: $0) }
        let landProceeds = store.acquisition == .purchase ? storePlots.reduce(0) { $0 + $1.price } : 0
        let equipmentProceeds = (store.type.buildCost + store.facilityInvestment)
            * GameTuning.StoreCosts.closingBuildingRecoveryTenths / 10
        let returned = auctionConsignments.filter { $0.storeID == storeID }.map(\.vehicle)
        auctionConsignments.removeAll { $0.storeID == storeID }
        let inventoryProceeds = (store.inventory + returned).reduce(0) {
            $0 + $1.averageCost * $1.count * GameTuning.StoreCosts.closingInventoryRecoveryTenths / 10
        }
        let proceeds = landProceeds + equipmentProceeds + inventoryProceeds
        cash += proceeds
        finance.investingCF += landProceeds + equipmentProceeds
        for plotID in store.plotIDs {
            guard let plotIndex = plots.firstIndex(where: { $0.id == plotID }) else { continue }
            plots[plotIndex].occupant = .available
            plots[plotIndex].structure = .vacant
            plots[plotIndex].currentUse = .vacant
        }
        stores.remove(at: storeIndex)
        recalculateAssets()
        assertGridOccupancyIntegrity()
        save()
    }

    func incomingCount(for storeID: UUID) -> Int {
        // 流札した出品車が戻れるように展示枠を残す。
        inboundShipments.filter { $0.storeID == storeID }.reduce(0) { $0 + $1.count }
            + auctionConsignments.filter { $0.storeID == storeID }.count
    }

    @discardableResult
    func setInboundDisposition(_ shipmentID: UUID, plan: InventoryDispositionPlan) -> Bool {
        guard let index = inboundShipments.firstIndex(where: { $0.id == shipmentID }) else { return false }
        inboundShipments[index].dispositionPlan = plan
        save()
        return true
    }

    @discardableResult
    func setInventoryDisposition(storeID: UUID, inventoryID: UUID, plan: InventoryDispositionPlan) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.id == inventoryID }),
              stores[storeIndex].inventory[batchIndex].workshopProject == nil else { return false }
        stores[storeIndex].inventory[batchIndex].dispositionPlan = plan
        save()
        return true
    }

    func updateStore(_ store: Store) {
        guard let index = stores.firstIndex(where: { $0.id == store.id }) else { return }
        var changed = store
        changed.marketPolicy.normalize()
        changed.priceIndex = min(1.10, max(0.90, changed.priceIndex))
        changed.automaticServiceTargetQuality = min(95, max(70, changed.automaticServiceTargetQuality))
        if changed.marketPolicy != stores[index].marketPolicy {
            changed.pendingMarketPolicy = changed.marketPolicy
            changed.marketPolicy = stores[index].marketPolicy
        }
        changed.facilities = changed.facilities.filter { $0.minimumGridCells <= changed.plotIDs.count }
        let old = stores[index]
        guard changed != old else { return }
        stores[index] = changed
        if old.type != changed.type || old.pendingType != changed.pendingType ||
            old.plotID != changed.plotID || old.plotIDs != changed.plotIDs || old.openingMonthsRemaining != changed.openingMonthsRemaining ||
            old.renovationMonthsRemaining != changed.renovationMonthsRemaining {
            synchronizeParcelUse(for: changed)
        }
        save()
    }

    @discardableResult
    func installFacility(_ facility: StoreFacility, at storeID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              !stores[index].facilities.contains(facility),
              facility.minimumGridCells <= stores[index].plotIDs.count,
              cash >= facility.installationCost else { return false }
        cash -= facility.installationCost
        finance.investingCF -= facility.installationCost
        stores[index].facilities.insert(facility)
        recalculateAssets()
        save()
        return true
    }

    @discardableResult
    func increaseAdvertisingBudget(for storeID: UUID, by amount: Int) -> Bool {
        guard amount > 0,
              let index = stores.firstIndex(where: { $0.id == storeID }),
              stores[index].advertising < 500 else { return false }
        stores[index].advertising = min(500, stores[index].advertising + amount)
        save()
        return true
    }

    /// 改装の費用と可否。画面の表示と着工時の請求は、どちらもこの見積もりを使う。
    func renovationQuote(for storeID: UUID, to newType: StoreType) -> RenovationQuote? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let primary = plot(id: store.plotID) else { return nil }
        let existingIDs = Set(store.plotIDs)
        let footprint = footprintPlots(
            startingAt: primary,
            type: newType,
            mode: store.acquisition,
            occupiedBy: store.id,
            requiredExistingIDs: existingIDs
        )
        let added = footprint.filter { !existingIDs.contains($0.id) }
        let constructionBase = demolitionCost(for: added)
            + max(
                GameTuning.StoreCosts.renovationMinimumCost,
                max(0, newType.buildCost - store.type.buildCost) * GameTuning.StoreCosts.renovationPercentOfBuildCostGap / 100
            )
        let addedRent = store.acquisition == .lease ? added.reduce(0) { $0 + $1.monthlyRent } : 0
        let addedOverhead = Double(newType.monthlyFixedCost - store.type.monthlyFixedCost)
            * economicCostMultipliers.storeOverhead
        let obstacle: RenovationObstacle? = if !store.isOperational {
            .notOpen
        } else if store.isRenovating {
            .underConstruction
        } else if store.type == newType {
            .sameType
        } else if newType.capacity < store.inventoryCount {
            .tooManyVehicles(limit: newType.capacity)
        } else if !CityAssetCatalog.definition(for: newType.cityAssetID).allowedDistricts.contains(primary.district) {
            .district(primary.district)
        } else if footprint.count < newType.requiredGridCells {
            .noAdjacentLand(cells: max(1, newType.requiredGridCells - store.plotIDs.count))
        } else {
            nil
        }
        return RenovationQuote(
            type: newType,
            footprint: footprint,
            addedPlots: added,
            landCost: landAcquisitionCost(for: added, mode: store.acquisition),
            constructionCost: Int((Double(constructionBase) * economicCostMultipliers.construction).rounded()),
            monthlyCostIncrease: Int(addedOverhead.rounded()) + addedRent,
            weeks: newType.renovationMonths(from: store.type),
            obstacle: obstacle
        )
    }

    @discardableResult
    func renovateStore(_ storeID: UUID, to newType: StoreType) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              let quote = renovationQuote(for: storeID, to: newType),
              quote.obstacle == nil,
              cash >= quote.cost else { return false }
        let cost = quote.cost
        let added = quote.addedPlots
        cash -= cost
        finance.investingCF -= cost
        stores[index].pendingType = newType
        stores[index].plotIDs = quote.footprint.map(\.id)
        if stores[index].acquisition == .lease {
            stores[index].leaseContracts.append(contentsOf: added.map {
                PlotLeaseContract(
                    plotID: $0.id,
                    monthlyRent: $0.monthlyRent,
                    nextReviewTurn: turn + 48,
                    announcedMonthlyRent: nil
                )
            })
        }
        for cell in added {
            guard let plotIndex = plots.firstIndex(where: { $0.id == cell.id }) else { continue }
            plots[plotIndex].occupant = .player(storeID: storeID)
            plots[plotIndex].structure = .vacant
        }
        stores[index].renovationMonthsRemaining = quote.weeks
        synchronizeParcelUse(for: stores[index])
        recordCityEvent(CityEvent(turn: turn, kind: .storeGrowth, title: "\(stores[index].name)が改装着工", detail: "\(newType.name)へ改装中。完成まで\(stores[index].renovationMonthsRemaining ?? 1)週間です", plotID: stores[index].plotID))
        recalculateAssets()
        assertGridOccupancyIntegrity()
        save()
        return true
    }

    func transferInventory(inventoryID: UUID, from sourceID: UUID, to destinationID: UUID) -> Bool {
        guard sourceID != destinationID,
              let source = stores.firstIndex(where: { $0.id == sourceID }),
              let destination = stores.firstIndex(where: { $0.id == destinationID }),
              stores[destination].inventoryCount + incomingCount(for: destinationID) < stores[destination].type.capacity,
              let batchIndex = stores[source].inventory.firstIndex(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }) else { return false }
        // 車の状態・故障・加工予定ごと移す。自動加工の見送りだけは移動元のベイ事情なので解除する。
        var unit = stores[source].inventory[batchIndex].singleUnit()
        unit.automaticServiceSkipped = false
        stores[source].inventory[batchIndex].count -= 1
        if stores[source].inventory[batchIndex].count == 0 {
            stores[source].inventory.remove(at: batchIndex)
        }
        stores[destination].inventory.append(unit)
        save()
        return true
    }

    /// 4週以上売れていない車のうち、ほかの店のほうが売れやすいものを、差の大きい順に挙げる。
    func stockTransferIdeas(from sourceID: UUID, spareSlots: Int = 1) -> [StockTransferIdea] {
        guard let source = stores.first(where: { $0.id == sourceID && $0.isOperational }) else { return [] }
        let destinations = stores.filter { store in
            store.id != sourceID && store.isOperational
                && store.type.capacity - store.inventoryCount - incomingCount(for: store.id)
                    - bidReservations.filter { $0.storeID == store.id }.count
                    - networkAuctionBidReservations.filter { $0.storeID == store.id }.count >= spareSlots
        }
        guard !destinations.isEmpty else { return [] }
        return source.inventory.compactMap { unit -> StockTransferIdea? in
            guard unit.count > 0, !unit.isInWorkshop, !unit.isReserved, !unit.isProtectedFromAutomaticSales,
                  inventoryAgeWeeks(for: unit) >= 4 else { return nil }
            let current = stockAppeal(of: unit, at: source)
            guard current > 0,
                  let best = destinations.map({ (store: $0, appeal: stockAppeal(of: unit, at: $0)) })
                    .max(by: { $0.appeal < $1.appeal }),
                  best.appeal >= current * 1.3 else { return nil }
            return StockTransferIdea(
                unit: unit, sourceID: sourceID, destinationID: best.store.id, lift: best.appeal / current
            )
        }.sorted { $0.lift > $1.lift }
    }

    /// その店での売れやすさ。地区の需要と売値が高く、同じ車種区分の在庫が少ないほど大きい。
    private func stockAppeal(of unit: InventoryBatch, at store: Store) -> Double {
        guard let district = plot(id: store.plotID)?.district else { return 0 }
        let similar = store.inventory.filter { $0.category == unit.category }.reduce(0) { $0 + $1.count }
            - (store.inventory.contains { $0.id == unit.id } ? 1 : 0)
            + inboundShipments.filter { $0.storeID == store.id && $0.category == unit.category }.reduce(0) { $0 + $1.count }
        let price = saleQuote(for: unit, store: store, district: district).price
        return vehicleDemand(unit.category, in: district) * Double(price) / (1 + 0.35 * Double(similar))
    }

    func catchmentStrength(for store: Store) -> Double {
        guard let plot = plot(id: store.plotID) else { return 0.7 }
        let district = district(for: plot)
        let marketing = 0.78 + min(0.42, Double(store.advertising) / 520)
        let competitivePressure = max(0.58, 1.15 - district.competition * 0.22)
        return min(1.35, max(0.55, store.reputation * marketing * plot.access * competitivePressure))
    }

    /// 標準店を出したときの1か月の粗利の見込みを、家賃と店の維持費で割った値。1なら、この2つをちょうどまかなえる。
    func profitabilityScore(for plot: LandPlot) -> Double {
        let cost = Double(plot.monthlyRent + StoreType.standard.monthlyFixedCost)
        return expectedMonthlySales(for: plot) * 35 / max(1, cost)
    }

    func isAvailable(_ occupant: PlotOccupant) -> Bool {
        if case .available = occupant { return true }
        return false
    }

    func assertGridOccupancyIntegrity() {
#if DEBUG
        let issues = gridOccupancyIssues
        assert(issues.isEmpty, issues.map(\.description).joined(separator: "\n"))
#endif
    }

    private func footprintPlots(
        startingAt plot: LandPlot,
        type: StoreType,
        mode: AcquisitionMode?,
        occupiedBy storeID: UUID?,
        requiredExistingIDs: Set<Int>
    ) -> [LandPlot] {
        GridStorePlacementAdapter.footprintPlots(
            startingAt: plot,
            type: type,
            plots: plots,
            map: CityMapDefinition.suihama,
            acquisitionMode: mode,
            occupiedBy: storeID,
            requiredExistingIDs: requiredExistingIDs
        )
    }

    func demandFit(store: Store, district: District) -> Double {
        let stocked = store.inventory.filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }
        guard !stocked.isEmpty else { return 0.45 }
        let weighted = stocked.reduce(0.0) { $0 + (district.demands[$1.category] ?? 0.7) * Double($1.count) }
        return weighted / Double(max(1, store.inventoryCount)) * store.reputation
    }

    /// 月額広告0〜500で集客係数0.80〜1.60。広告投資の差が来客へ明確に表れる。
    func advertisingAttractionFactor(_ advertising: Int) -> Double {
        let effectiveAdvertising = Double(advertising) / economicCostMultipliers.advertising
        return GameTuning.Visits.attractionWithoutAdvertising
            + GameTuning.Visits.advertisingMaximumLift * min(1, max(0, effectiveAdvertising / GameTuning.Visits.monthlyAdvertisingForMaximumLift))
    }

    /// 広告と調査担当の広告分析を合わせて、販売客の来店を何倍にするか。実際の集客にも、画面の説明にも使う。
    func advertisingEffect(for store: Store) -> Double {
        advertisingAttractionFactor(store.advertising) * employeeMarketingEfficiency(for: store.id, buyers: true)
    }

    func facilityMarketFactor(_ store: Store) -> Double {
        1 + min(GameTuning.Visits.facilityMaximumLift, Double(store.facilities.count) * GameTuning.Visits.liftPerFacility)
            // 固定客の紹介。50組で上限に届く。
            + min(GameTuning.Visits.loyalCustomerMaximumLift, Double(store.customers.count) * GameTuning.Visits.liftPerLoyalCustomer)
    }

    func progressStoreProjects(notes: inout [String]) {
        for index in stores.indices {
            if let remaining = stores[index].openingMonthsRemaining {
                let next = remaining - 1
                if next <= 0 {
                    stores[index].openingMonthsRemaining = nil
                    let text = "\(stores[index].name)が完成し、営業を開始しました"
                    notes.append(text)
                    recordCityEvent(CityEvent(
                        turn: turn + 1,
                        kind: .storeGrowth,
                        title: "新店舗がオープン",
                        detail: text,
                        district: plot(id: stores[index].plotID)?.district,
                        plotID: stores[index].plotID
                    ))
                } else {
                    stores[index].openingMonthsRemaining = next
                    notes.append("\(stores[index].name)は建設中（完成まで\(next)週間）")
                }
            }

            if let remaining = stores[index].renovationMonthsRemaining,
               let target = stores[index].pendingType {
                let next = remaining - 1
                if next <= 0 {
                    stores[index].type = target
                    stores[index].pendingType = nil
                    stores[index].renovationMonthsRemaining = nil
                    let text = "\(stores[index].name)の改装が完了し、\(target.name)になりました"
                    notes.append(text)
                    recordCityEvent(CityEvent(
                        turn: turn + 1,
                        kind: .storeGrowth,
                        title: "店舗改装が完了",
                        detail: text,
                        district: plot(id: stores[index].plotID)?.district,
                        plotID: stores[index].plotID
                    ))
                } else {
                    stores[index].renovationMonthsRemaining = next
                    notes.append("\(stores[index].name)は改装中（完成まで\(next)週間）")
                }
            }
            synchronizeParcelUse(for: stores[index])
        }
    }

    func removeInventory(category: VehicleCategory, count: Int, from storeIndex: Int) -> RemovedInventory? {
        guard count > 0,
              stores.indices.contains(storeIndex),
              stores[storeIndex].inventory.filter({ $0.category == category && $0.productState == .stock && !$0.isInWorkshop && !$0.isReserved }).reduce(0, { $0 + $1.count }) >= count else { return nil }
        var remaining = count
        var totalCost = 0
        var totalQuality = 0.0
        var totalModelYear = 0
        var totalMileage = 0
        var totalAcquiredTurn = 0
        var representativeModelID: String?
        var representativeIssue: VehicleIssueRecord?
        while remaining > 0,
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.category == category && $0.count > 0 && $0.productState == .stock && !$0.isInWorkshop && !$0.isReserved }) {
            let taken = min(remaining, stores[storeIndex].inventory[batchIndex].count)
            representativeModelID = representativeModelID ?? stores[storeIndex].inventory[batchIndex].modelID
            if representativeModelID == stores[storeIndex].inventory[batchIndex].modelID, representativeIssue == nil {
                representativeIssue = stores[storeIndex].inventory[batchIndex].vehicleIssue
            }
            totalCost += stores[storeIndex].inventory[batchIndex].averageCost * taken
            totalQuality += stores[storeIndex].inventory[batchIndex].quality * Double(taken)
            totalModelYear += stores[storeIndex].inventory[batchIndex].modelYear * taken
            totalMileage += stores[storeIndex].inventory[batchIndex].mileage * taken
            totalAcquiredTurn += stores[storeIndex].inventory[batchIndex].acquiredTurn * taken
            stores[storeIndex].inventory[batchIndex].count -= taken
            remaining -= taken
            if stores[storeIndex].inventory[batchIndex].count == 0 {
                stores[storeIndex].inventory.remove(at: batchIndex)
            }
        }
        guard let representativeModelID else { return nil }
        return RemovedInventory(
            averageCost: totalCost / count,
            quality: totalQuality / Double(count),
            modelID: representativeModelID,
            modelYear: totalModelYear / count,
            mileage: totalMileage / count,
            acquiredTurn: totalAcquiredTurn / count,
            vehicleIssue: representativeIssue
        )
    }

    func processInboundShipments(notes: inout [String]) {
        for index in inboundShipments.indices { inboundShipments[index].monthsRemaining -= 1 }
        let arriving = inboundShipments.filter { $0.monthsRemaining <= 0 }
        for shipment in arriving {
            guard let storeIndex = stores.firstIndex(where: { $0.id == shipment.storeID }) else { continue }
            let free = stores[storeIndex].type.capacity - stores[storeIndex].inventoryCount
            guard free >= shipment.count else {
                if let index = inboundShipments.firstIndex(where: { $0.id == shipment.id }) { inboundShipments[index].monthsRemaining = 1 }
                notes.append("\(stores[storeIndex].name)の入庫が展示枠不足で延期されました")
                continue
            }
            addInventory(
                category: shipment.category,
                modelID: shipment.modelID,
                origin: shipment.source == .corporateLot ? .domestic : nil,
                count: shipment.count,
                unitCost: shipment.unitCost,
                quality: shipment.quality,
                modelYear: shipment.modelYear,
                mileage: shipment.mileage,
                condition: shipment.condition,
                fault: shipment.fault,
                faultRevealed: shipment.faultRevealed,
                acquiredTurn: shipment.acquiredTurn,
                dispositionPlan: shipment.dispositionPlan,
                to: storeIndex
            )
            if shipment.source != .corporateLot {
                stores[storeIndex].expertise.add(category: shipment.category, purpose: stores[storeIndex].marketPolicy.targetPurpose, source: shipment.source, points: 1)
                companyExpertise.add(category: shipment.category, purpose: stores[storeIndex].marketPolicy.targetPurpose, source: shipment.source, points: 1)
            }
            inboundShipments.removeAll { $0.id == shipment.id }
            let text = "\(shipment.source.name)の\(shipment.vehicleName)\(shipment.count)台が\(stores[storeIndex].name)へ到着"
            notes.append(text)
            recordCityEvent(CityEvent(turn: turn + 1, kind: .auction, title: "車両が入庫", detail: text, plotID: stores[storeIndex].plotID))
        }
    }

    private func addInventory(
        category: VehicleCategory,
        modelID: String?,
        origin: VehicleOrigin? = nil,
        count: Int,
        unitCost: Int,
        quality: Double,
        modelYear: Int?,
        mileage: Int?,
        condition: VehicleConditionProfile? = nil,
        fault: MechanicalFaultSeverity = .none,
        faultRevealed: Bool = true,
        acquiredTurn: Int,
        dispositionPlan: InventoryDispositionPlan = .retail,
        to storeIndex: Int
    ) {
        for offset in 0..<count {
            let qualityVariation = Double((turn + offset * 5 + categoryIndex(category)) % 7 - 3) / 100
            let model = modelID.flatMap(VehicleCatalog.entry(id:))
                ?? vehicleModel(for: category, origin: origin, seed: turn * 127 + stores[storeIndex].plotID * 19 + offset * 37)
            let profile = usedVehicleProfile(for: model, seed: turn * 149 + stores[storeIndex].plotID * 29 + offset * 41, maximumAge: 10)
            let resolvedYear = modelYear ?? profile.modelYear
            let resolvedMileage = mileage ?? profile.mileage
            let resolvedQuality = modelYear == nil || mileage == nil
                ? min(0.94, max(0.45, profile.quality * 0.70 + quality * 0.30 + qualityVariation))
                : min(0.94, max(0.45, quality))
            stores[storeIndex].inventory.append(InventoryBatch(
                modelID: model.id,
                category: category,
                count: 1,
                averageCost: unitCost,
                quality: resolvedQuality,
                modelYear: resolvedYear,
                mileage: resolvedMileage,
                acquiredTurn: acquiredTurn,
                condition: condition,
                fault: fault,
                faultRevealed: faultRevealed,
                dispositionPlan: dispositionPlan
            ))
        }
    }
}
