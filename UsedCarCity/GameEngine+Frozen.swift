// 遊べるまま残し、手を加えない機能
import Foundation

extension GameEngine {
    struct RegionalMonthResult {
        var sales = 0
        var revenue = 0
        var costOfSales = 0
        var fixedCosts = 0
        var advertising = 0
    }

    var nationalCities: [NationalCity] { Self.makeNationalCities() }

    @discardableResult
    func submitCorporateBid(opportunityID: UUID, storeID: UUID, unitPrice: Int) -> Bool {
        guard unitPrice > 0,
              let opportunityIndex = corporateOpportunities.firstIndex(where: { $0.id == opportunityID && !$0.resolved && $0.dueTurn > turn }),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID && $0.isOperational }),
              stores[storeIndex].facilities.contains(.corporateDesk) else { return false }
        let opportunity = corporateOpportunities[opportunityIndex]
        let isInitialBid = opportunity.playerStoreID == nil
        if isInitialBid {
            let remaining = opportunity.kind == .fleetDisposal
                ? remainingWeeklyProcurementOpportunities(storeID: storeID)
                : remainingWeeklySalesOpportunities(storeID: storeID)
            guard remaining > 0 else { return false }
        }
        releaseCorporateReservation(opportunityID: opportunityID)
        if opportunity.kind == .fleetDisposal {
            guard stores[storeIndex].inventoryCount + incomingCount(for: storeID) + opportunity.count <= stores[storeIndex].type.capacity,
                  cash >= unitPrice * opportunity.count else { return false }
            corporateOpportunities[opportunityIndex].reservedInventoryIDs = []
        } else {
            let eligible = stores[storeIndex].inventory.filter {
                $0.category == opportunity.category && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved
            }
            var remaining = opportunity.count
            var reserved: [UUID] = []
            for batch in eligible where remaining > 0 {
                reserved.append(batch.id)
                remaining -= batch.count
            }
            guard remaining <= 0 else { return false }
            for batchIndex in stores[storeIndex].inventory.indices where reserved.contains(stores[storeIndex].inventory[batchIndex].id) {
                stores[storeIndex].inventory[batchIndex].corporateReservationID = opportunityID
            }
            corporateOpportunities[opportunityIndex].reservedInventoryIDs = reserved
        }
        if isInitialBid, !consumeOwnerWorkEffort(4) {
            releaseCorporateReservation(opportunityID: opportunityID)
            return false
        }
        corporateOpportunities[opportunityIndex].playerStoreID = storeID
        corporateOpportunities[opportunityIndex].playerUnitPrice = unitPrice
        if isInitialBid {
            if opportunity.kind == .fleetDisposal {
                stores[storeIndex].pendingPurchaseNegotiations += 1
            } else {
                stores[storeIndex].pendingManualNegotiations += 1
            }
        }
        save()
        return true
    }

    func withdrawCorporateBid(opportunityID: UUID) {
        releaseCorporateReservation(opportunityID: opportunityID)
        if let index = corporateOpportunities.firstIndex(where: { $0.id == opportunityID && !$0.resolved }) {
            corporateOpportunities[index].playerStoreID = nil
            corporateOpportunities[index].playerUnitPrice = nil
            corporateOpportunities[index].reservedInventoryIDs = []
        }
        save()
    }

    private func releaseCorporateReservation(opportunityID: UUID) {
        for storeIndex in stores.indices {
            for batchIndex in stores[storeIndex].inventory.indices where stores[storeIndex].inventory[batchIndex].corporateReservationID == opportunityID {
                stores[storeIndex].inventory[batchIndex].corporateReservationID = nil
            }
        }
    }

    func corporateDisposalExpectedGrossProfit(
        for opportunity: CorporateOpportunity,
        unitPrice: Int,
        storeID: UUID
    ) -> Int? {
        guard opportunity.kind == .fleetDisposal,
              let modelID = opportunity.modelID,
              let modelYear = opportunity.modelYear,
              let mileage = opportunity.mileage,
              let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let retail = vehicleRetailValue(
            modelID: modelID,
            category: opportunity.category,
            modelYear: modelYear,
            mileage: mileage,
            quality: opportunity.quality,
            in: plot.district
        )
        return retail - unitPrice
    }

    func generateCorporateOpportunities() {
        corporateOpportunities.removeAll { $0.resolved && $0.dueTurn < turn - 3 }
        guard !corporateOpportunities.contains(where: { !$0.resolved && $0.createdTurn == turn }) else { return }
        let categories: [VehicleCategory] = [.pickup, .minivan, .kei, .compact, .sedan, .suv]
        for index in 0..<2 {
            let category = categories[(turn * 3 + index * 2) % categories.count]
            let kind: CorporateOpportunityKind = index == 0 ? .fleetDisposal : .fleetPurchase
            let count = 3 + abs((turn + index * 3) % 5)
            let district = DistrictKind.allCases[(turn + index * 2) % DistrictKind.allCases.count]
            let model = kind == .fleetDisposal
                ? vehicleModel(for: category, origin: .domestic, seed: turn * 307 + index * 41)
                : nil
            let profile = model.map {
                usedVehicleProfile(for: $0, seed: turn * 313 + index * 43, maximumAge: 8)
            }
            let unitPrice: Int
            if let model, let profile {
                let retail = DistrictKind.allCases.map {
                    vehicleRetailValue(
                        modelID: model.id,
                        category: category,
                        modelYear: profile.modelYear,
                        mileage: profile.mileage,
                        quality: profile.quality,
                        in: $0
                    )
                }.min() ?? category.purchaseCost * 13 / 10
                // 法人放出は複数台をまとめて確保できる代わりに単価利益は薄い。
                // 基準価格では店頭販売価格に対して5〜10%の粗利を残す。
                let margin = 0.05 + transactionRoll(
                    seed: turn * 347 + index * 59 + categoryIndex(category) * 17
                ) * 0.05
                unitPrice = max(
                    10,
                    retail - Int((Double(retail) * margin).rounded())
                )
            } else {
                unitPrice = Int(Double(category.purchaseCost) * 1.34)
            }
            corporateOpportunities.append(CorporateOpportunity(
                id: UUID(), kind: kind,
                district: district,
                category: category,
                purpose: kind == .fleetPurchase ? (category == .pickup ? .work : .corporate) : .general,
                count: count, unitPrice: unitPrice,
                quality: profile?.quality ?? (kind == .fleetDisposal ? 0.68 : 0.78),
                modelID: model?.id,
                modelYear: profile?.modelYear,
                mileage: profile?.mileage,
                createdTurn: turn, dueTurn: turn + 1,
                playerStoreID: nil, playerUnitPrice: nil, reservedInventoryIDs: [],
                resolved: false, winnerName: nil
            ))
        }
    }

    func resolveCorporateOpportunities(at resolvingTurn: Int, notes: inout [String]) {
        let dueIDs = corporateOpportunities.filter { !$0.resolved && $0.dueTurn <= resolvingTurn }.map(\.id)
        for opportunityID in dueIDs {
            guard let opportunityIndex = corporateOpportunities.firstIndex(where: { $0.id == opportunityID }) else { continue }
            let opportunity = corporateOpportunities[opportunityIndex]
            let playerScore: Double = {
                guard let storeID = opportunity.playerStoreID,
                      let bid = opportunity.playerUnitPrice,
                      let store = stores.first(where: { $0.id == storeID }) else { return -1 }
                if opportunity.kind == .fleetDisposal {
                    guard cash >= bid * opportunity.count,
                          store.inventoryCount + opportunity.count <= store.type.capacity else { return -1 }
                } else {
                    let reservedCount = store.inventory.filter { $0.corporateReservationID == opportunity.id && $0.category == opportunity.category }.reduce(0) { $0 + $1.count }
                    guard reservedCount >= opportunity.count else { return -1 }
                }
                let ability = opportunity.kind == .fleetDisposal
                    ? (store.employees.filter { $0.assignment == .procurement }.map(\.procurementSkill).max() ?? 50)
                    : (store.employees.filter { $0.assignment == .sales }.map(\.salesSkill).max() ?? 50)
                let priceScore = opportunity.kind == .fleetDisposal
                    ? Double(bid) / Double(max(1, opportunity.unitPrice))
                    : Double(opportunity.unitPrice) / Double(max(1, bid))
                let expertise = min(
                    1,
                    (effectiveCategoryExpertise(for: store, category: opportunity.category) * 0.6
                        + effectiveSourceExpertise(for: store, source: .corporateLot) * 0.4) / 100
                )
                let capacity = opportunity.kind == .fleetDisposal
                    ? Double(max(0, store.type.capacity - store.inventoryCount)) / Double(max(1, opportunity.count))
                    : Double(store.inventory.filter { $0.category == opportunity.category && $0.isReserved }.reduce(0) { $0 + $1.count }) / Double(max(1, opportunity.count))
                let serviceReadiness: Double
                if opportunity.kind == .fleetDisposal {
                    serviceReadiness = store.workshopBays > 0 && store.weeklyWorkshopLabor > 0
                        ? min(1, Double(store.workshopBays * store.weeklyWorkshopLabor) / Double(max(1, opportunity.count * 2)))
                        : 0
                } else {
                    serviceReadiness = 1
                }
                return priceScore * 0.50 + Double(ability) / 100 * 0.20 + expertise * 0.12
                    + min(1, capacity) * 0.08 + serviceReadiness * 0.10
            }()

            let rivalCandidates = competitors.indices.compactMap { competitorIndex -> (Int, Int, Double)? in
                let competitor = competitors[competitorIndex]
                if opportunity.kind == .fleetDisposal {
                    guard let branchIndex = competitor.branches.indices.first(where: {
                        competitor.branches[$0].inventoryCount + opportunity.count <= competitor.branches[$0].capacity
                    }), competitor.cash >= opportunity.unitPrice * opportunity.count else { return nil }
                    let branch = competitor.branches[branchIndex]
                    let bayReadiness = branch.facilities.reduce(0) { $0 + $1.workshopBays } > 0 ? 1.0 : 0.35
                    let serviceReadiness = Double(competitor.serviceAbility) / 100 * bayReadiness
                    let score = 0.50 + Double(competitor.procurementAbility) / 100 * 0.20
                        + min(0.12, competitor.expertise.category(opportunity.category) * 0.0012)
                        + (branch.marketPolicy.priorityCategories.contains(opportunity.category) ? 0.08 : 0.02)
                        + serviceReadiness * 0.10
                    return (competitorIndex, branchIndex, score)
                }
                guard let branchIndex = competitor.branches.indices.first(where: { branchIndex in
                    competitor.branches[branchIndex].inventory.filter { $0.category == opportunity.category }.reduce(0) { $0 + $1.count } >= opportunity.count
                }) else { return nil }
                let score = 0.55 + Double(competitor.salesAbility) / 100 * 0.25
                    + min(0.18, competitor.expertise.category(opportunity.category) * 0.0018)
                return (competitorIndex, branchIndex, score)
            }
            let rival = rivalCandidates.max(by: { $0.2 < $1.2 })
            if playerScore >= (rival?.2 ?? 0), let storeID = opportunity.playerStoreID, let bid = opportunity.playerUnitPrice,
               let storeIndex = stores.firstIndex(where: { $0.id == storeID }) {
                if opportunity.kind == .fleetDisposal {
                    let total = bid * opportunity.count
                    if cash >= total && stores[storeIndex].inventoryCount + opportunity.count <= stores[storeIndex].type.capacity {
                        cash -= total
                        inboundShipments.append(InboundShipment(
                            id: UUID(),
                            storeID: storeID,
                            source: .corporateLot,
                            modelID: opportunity.modelID,
                            category: opportunity.category,
                            count: opportunity.count,
                            unitCost: bid,
                            quality: opportunity.quality,
                            modelYear: opportunity.modelYear,
                            mileage: opportunity.mileage,
                            acquiredTurn: resolvingTurn,
                            monthsRemaining: 1
                        ))
                        let modelID = opportunity.modelID ?? vehicleModel(for: opportunity.category, seed: resolvingTurn + opportunity.count).id
                        recordVehicleAcquisition(
                            storeID: storeID, source: .corporateLot, modelID: modelID,
                            category: opportunity.category, count: opportunity.count, unitCost: bid,
                            cashImpact: total, modelYear: opportunity.modelYear ?? year,
                            mileage: opportunity.mileage ?? 0, quality: opportunity.quality,
                            arrivalTurn: resolvingTurn + 1, dispositionPlan: .retail
                        )
                        simulationTransactionHandler?(SimulationVehicleTransaction(
                            turn: resolvingTurn,
                            kind: .acquired,
                            storeID: storeID,
                            source: .corporateLot,
                            category: opportunity.category,
                            count: opportunity.count,
                            revenue: 0,
                            cost: total
                        ))
                        corporateOpportunities[opportunityIndex].winnerName = stores[storeIndex].name
                        stores[storeIndex].expertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                        companyExpertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                    }
                } else if let cost = removeReservedCorporateInventory(storeIndex: storeIndex, opportunityID: opportunityID, category: opportunity.category, count: opportunity.count) {
                    let revenue = bid * opportunity.count
                    cash += revenue
                    stores[storeIndex].pendingManualSales += opportunity.count
                    stores[storeIndex].pendingManualRevenue += revenue
                    stores[storeIndex].pendingManualCOGS += cost
                    let modelID = opportunity.modelID ?? vehicleModel(for: opportunity.category, seed: resolvingTurn + opportunity.count).id
                    let batch = InventoryBatch(
                        modelID: modelID, category: opportunity.category, count: opportunity.count,
                        averageCost: cost / max(1, opportunity.count), quality: opportunity.quality,
                        modelYear: opportunity.modelYear ?? year, mileage: opportunity.mileage ?? 0,
                        acquiredTurn: resolvingTurn
                    )
                    recordVehicleSale(
                        storeID: storeID, batch: batch, count: opportunity.count,
                        channel: "法人一括販売", unitPrice: bid, totalCashImpact: revenue
                    )
                    simulationTransactionHandler?(SimulationVehicleTransaction(
                        turn: resolvingTurn,
                        kind: .sold,
                        storeID: storeID,
                        source: nil,
                        category: opportunity.category,
                        count: opportunity.count,
                        revenue: revenue,
                        cost: cost
                    ))
                    corporateOpportunities[opportunityIndex].winnerName = stores[storeIndex].name
                    stores[storeIndex].expertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                    companyExpertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                }
            } else if let rival {
                let competitorIndex = rival.0, branchIndex = rival.1
                if opportunity.kind == .fleetDisposal {
                    let total = opportunity.unitPrice * opportunity.count
                    competitors[competitorIndex].cash -= total
                    addCompetitorInventory(competitorIndex: competitorIndex, branchIndex: branchIndex, category: opportunity.category, purpose: opportunity.purpose, count: opportunity.count, unitCost: opportunity.unitPrice, quality: opportunity.quality, productState: .stock)
                } else {
                    let revenue = opportunity.unitPrice * opportunity.count
                    if let cost = removeCompetitorInventory(competitorIndex: competitorIndex, branchIndex: branchIndex, category: opportunity.category, count: opportunity.count) {
                        competitors[competitorIndex].cash += revenue
                        competitors[competitorIndex].branches[branchIndex].currentRevenue += revenue
                        competitors[competitorIndex].branches[branchIndex].currentProfit += revenue - cost
                    }
                }
                competitors[competitorIndex].expertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                corporateOpportunities[opportunityIndex].winnerName = competitors[competitorIndex].name
            }
            releaseCorporateReservation(opportunityID: opportunityID)
            corporateOpportunities[opportunityIndex].resolved = true
            let winner = corporateOpportunities[opportunityIndex].winnerName ?? "該当なし"
            notes.append("\(opportunity.kind.name)（\(opportunity.category.name)\(opportunity.count)台）：\(winner)が受注")
        }
    }

    private func removeReservedCorporateInventory(storeIndex: Int, opportunityID: UUID, category: VehicleCategory, count: Int) -> Int? {
        var remaining = count
        var cost = 0
        for index in stores[storeIndex].inventory.indices.reversed() where remaining > 0 {
            let batch = stores[storeIndex].inventory[index]
            guard batch.corporateReservationID == opportunityID, batch.category == category else { continue }
            let removed = min(remaining, batch.count)
            cost += removed * batch.averageCost
            remaining -= removed
            stores[storeIndex].inventory[index].count -= removed
            if stores[storeIndex].inventory[index].count == 0 { stores[storeIndex].inventory.remove(at: index) }
        }
        return remaining == 0 ? cost : nil
    }

    func regionalOperation(for cityID: String) -> RegionalOperation? {
        regionalOperations.first(where: { $0.cityID == cityID })
    }

    var canExpandNationally: Bool {
        companyValue >= 45_000 || careerStatistics.completedMilestones.contains(.nationalExpansion)
    }

    func franchiseCost(in cityID: String) -> Int {
        guard let city = nationalCities.first(where: { $0.id == cityID }) else { return 0 }
        return Int(2_200.0 * city.landPriceIndex) + 900
    }

    func acquisitionCost(in cityID: String) -> Int {
        guard let city = nationalCities.first(where: { $0.id == cityID }) else { return 0 }
        return Int(5_200.0 * city.landPriceIndex) + 1_400
    }

    @discardableResult
    func establishRegionalOffice(in cityID: String) -> Bool {
        guard cityID != "suihama",
              canExpandNationally,
              regionalOperation(for: cityID) == nil,
              let city = nationalCities.first(where: { $0.id == cityID }),
              cash >= city.expansionCost else { return false }
        cash -= city.expansionCost
        finance.investingCF -= city.expansionCost
        regionalOperations.append(RegionalOperation(cityID: cityID))
        nationalBrandStrength = min(1.35, nationalBrandStrength + 0.04)
        recordCityEvent(CityEvent(turn: turn, kind: .expansion, title: "\(city.name)へ進出", detail: "\(city.region)の地域本社を開設しました"))
        recalculateAssets()
        save()
        return true
    }

    @discardableResult
    func openFranchise(in cityID: String) -> Bool {
        guard let city = nationalCities.first(where: { $0.id == cityID }),
              let index = regionalOperations.firstIndex(where: { $0.cityID == cityID }),
              regionalOperations[index].franchiseStores < 5 else { return false }
        let cost = franchiseCost(in: cityID)
        guard cash >= cost else { return false }
        cash -= cost
        finance.investingCF -= cost
        regionalOperations[index].franchiseStores += 1
        regionalOperations[index].brandStrength = min(1.35, regionalOperations[index].brandStrength + 0.07)
        recordCityEvent(CityEvent(turn: turn, kind: .expansion, title: "\(city.name)にFC出店", detail: "地域ネットワークが\(regionalOperations[index].networkStores)店舗になりました"))
        save()
        return true
    }

    @discardableResult
    func acquireLocalDealer(in cityID: String) -> Bool {
        guard let city = nationalCities.first(where: { $0.id == cityID }),
              let index = regionalOperations.firstIndex(where: { $0.cityID == cityID }),
              regionalOperations[index].acquiredStores < 3 else { return false }
        let cost = acquisitionCost(in: cityID)
        guard cash >= cost else { return false }
        cash -= cost
        finance.investingCF -= cost
        regionalOperations[index].acquiredStores += 1
        regionalOperations[index].brandStrength = min(1.35, regionalOperations[index].brandStrength + 0.12)
        recordCityEvent(CityEvent(turn: turn, kind: .expansion, title: "\(city.name)で地場店を買収", detail: "既存顧客と販売網を引き継ぎました"))
        save()
        return true
    }

    @discardableResult
    func runNationalCampaign(amount: Int = 1_200) -> Bool {
        guard !regionalOperations.isEmpty, amount > 0, cash >= amount else { return false }
        cash -= amount
        finance.operatingCF -= amount
        nationalBrandStrength = min(1.45, nationalBrandStrength + Double(amount) / 18_000.0)
        for index in regionalOperations.indices {
            regionalOperations[index].brandStrength = min(1.40, regionalOperations[index].brandStrength + Double(amount) / 30_000.0)
        }
        recordCityEvent(CityEvent(turn: turn, kind: .expansion, title: "全国ブランド広告を実施", detail: "全国認知度が\(Int(nationalBrandStrength * 100))になりました"))
        save()
        return true
    }

    func updateRegionalAdvertising(cityID: String, budget: Int) {
        guard let index = regionalOperations.firstIndex(where: { $0.cityID == cityID }) else { return }
        let value = min(600, max(0, budget))
        guard regionalOperations[index].advertisingBudget != value else { return }
        regionalOperations[index].advertisingBudget = value
        save()
    }

    @discardableResult
    func shipInventoryToRegion(cityID: String, from storeID: UUID, category: VehicleCategory, count: Int) -> Bool {
        guard count > 0,
              let city = nationalCities.first(where: { $0.id == cityID }),
              regionalOperation(for: cityID) != nil,
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              stores[storeIndex].inventory.filter({ $0.category == category }).reduce(0, { $0 + $1.count }) >= count else { return false }
        let shippingCost = Int((Double(city.shippingCostPerVehicle * count) * economicCostMultipliers.logistics).rounded())
        guard cash >= shippingCost else { return false }
        guard let removed = removeInventory(category: category, count: count, from: storeIndex) else { return false }
        let unitCost = removed.averageCost
        cash -= shippingCost
        finance.operatingCF -= shippingCost
        intercityShipments.append(IntercityShipment(
            id: UUID(),
            sourceStoreID: storeID,
            destinationCityID: cityID,
            modelID: removed.modelID,
            category: category,
            count: count,
            unitCost: unitCost,
            quality: removed.quality,
            modelYear: removed.modelYear,
            mileage: removed.mileage,
            acquiredTurn: removed.acquiredTurn,
            vehicleIssue: removed.vehicleIssue,
            monthsRemaining: city.shippingMonths
        ))
        recalculateAssets()
        save()
        return true
    }

    func processIntercityShipments(notes: inout [String]) {
        for index in intercityShipments.indices {
            intercityShipments[index].monthsRemaining -= 1
        }
        let arriving = intercityShipments.filter { $0.monthsRemaining <= 0 }
        for shipment in arriving {
            guard let operationIndex = regionalOperations.firstIndex(where: { $0.cityID == shipment.destinationCityID }),
                  let city = nationalCities.first(where: { $0.id == shipment.destinationCityID }) else { continue }
            if let batchIndex = regionalOperations[operationIndex].inventory.firstIndex(where: { $0.modelID == shipment.modelID && $0.modelYear == shipment.modelYear && $0.mileage == shipment.mileage && $0.averageCost == shipment.unitCost && $0.acquiredTurn == shipment.acquiredTurn && $0.vehicleIssue == shipment.vehicleIssue }) {
                regionalOperations[operationIndex].inventory[batchIndex].count += shipment.count
            } else {
                regionalOperations[operationIndex].inventory.append(InventoryBatch(modelID: shipment.modelID, category: shipment.category, count: shipment.count, averageCost: shipment.unitCost, quality: shipment.quality, modelYear: shipment.modelYear, mileage: shipment.mileage, acquiredTurn: shipment.acquiredTurn, vehicleIssue: shipment.vehicleIssue))
            }
            intercityShipments.removeAll { $0.id == shipment.id }
            notes.append("\(city.name)へ\(shipment.category.name)\(shipment.count)台が到着しました")
        }
    }

    func simulateRegionalOperations(notes: inout [String]) -> RegionalMonthResult {
        var result = RegionalMonthResult()
        for index in regionalOperations.indices {
            guard let city = nationalCities.first(where: { $0.id == regionalOperations[index].cityID }) else { continue }
            let operation = regionalOperations[index]
            let fixedCosts = (operation.officeLevel * 120 + operation.franchiseStores * 72 + operation.acquiredStores * 185) / 4
            let advertising = operation.advertisingBudget / 4
            let network = operation.networkStores
            let inventoryCount = operation.inventoryCount
            let baseDemand = Double(network * 3) + Double(city.population) / 180_000.0
            let appeal = city.incomeIndex * (0.72 + operation.brandStrength * 0.32) * (0.76 + nationalBrandStrength * 0.24)
            let competition = max(0.58, 1.14 - city.competitionIndex * 0.20)
            let growth = 0.94 + city.growthRate * 0.06
            let variation = deterministicVariation(seed: turn * 31 + index * 7 + city.population / 10_000)
            let targetSales = network == 0 ? 0 : max(0, Int(baseDemand * appeal * competition * growth * variation * 0.25))
            var remaining = min(inventoryCount, targetSales)
            var cityRevenue = 0
            var cityCOGS = 0

            let categoryOrder = city.primaryDemand + VehicleCategory.allCases.filter { !city.primaryDemand.contains($0) }
            for category in categoryOrder where remaining > 0 {
                for batchIndex in regionalOperations[index].inventory.indices where remaining > 0 && regionalOperations[index].inventory[batchIndex].category == category {
                    let sold = min(remaining, regionalOperations[index].inventory[batchIndex].count)
                    let batch = regionalOperations[index].inventory[batchIndex]
                    let demandBonus = city.primaryDemand.contains(category) ? 1.08 : 0.96
                    let margin = 1.16 + city.incomeIndex * 0.06 + operation.brandStrength * 0.05
                    cityRevenue += Int(Double(batch.averageCost * sold) * margin * demandBonus)
                    cityCOGS += batch.averageCost * sold
                    regionalOperations[index].inventory[batchIndex].count -= sold
                    remaining -= sold
                }
            }
            regionalOperations[index].inventory.removeAll { $0.count == 0 }
            let sales = min(inventoryCount, targetSales) - remaining
            let profit = cityRevenue - cityCOGS - fixedCosts - advertising
            regionalOperations[index].lastSales = sales
            regionalOperations[index].lastRevenue = cityRevenue
            regionalOperations[index].lastProfit = profit
            regionalOperations[index].brandStrength = min(1.40, max(0.42, operation.brandStrength + Double(advertising) / 40_000.0 - 0.00075))

            result.sales += sales
            result.revenue += cityRevenue
            result.costOfSales += cityCOGS
            result.fixedCosts += fixedCosts
            result.advertising += advertising
            if network > 0 {
                notes.append("\(city.name)：\(sales)台販売・営業利益\(profit.currency)")
            }
        }
        return result
    }

    static func makeNationalCities() -> [NationalCity] {
        [
            NationalCity(id: "suihama", name: "翠浜市", region: "首都圏", population: 423_000, incomeIndex: 1.08, landPriceIndex: 1.00, competitionIndex: 1.02, growthRate: 1.018, primaryDemand: [.minivan, .kei, .suv], expansionCost: 0, shippingMonths: 0, shippingCostPerVehicle: 0, mapX: 0.72, mapY: 0.42),
            NationalCity(id: "hokusei", name: "北星市", region: "北日本", population: 318_000, incomeIndex: 0.91, landPriceIndex: 0.66, competitionIndex: 0.72, growthRate: 1.004, primaryDemand: [.suv, .pickup, .minivan], expansionCost: 6_800, shippingMonths: 2, shippingCostPerVehicle: 18, mapX: 0.72, mapY: 0.12),
            NationalCity(id: "shinonome", name: "東雲市", region: "中部", population: 512_000, incomeIndex: 1.04, landPriceIndex: 0.88, competitionIndex: 0.94, growthRate: 1.023, primaryDemand: [.minivan, .compact, .pickup], expansionCost: 7_600, shippingMonths: 1, shippingCostPerVehicle: 11, mapX: 0.58, mapY: 0.48),
            NationalCity(id: "naniwa", name: "浪華市", region: "関西", population: 884_000, incomeIndex: 1.16, landPriceIndex: 1.24, competitionIndex: 1.31, growthRate: 1.011, primaryDemand: [.sedan, .suv, .minivan], expansionCost: 11_500, shippingMonths: 2, shippingCostPerVehicle: 15, mapX: 0.43, mapY: 0.55),
            NationalCity(id: "setouchi", name: "瀬戸内市", region: "中国・四国", population: 276_000, incomeIndex: 0.89, landPriceIndex: 0.58, competitionIndex: 0.63, growthRate: 1.015, primaryDemand: [.kei, .minivan, .pickup], expansionCost: 5_900, shippingMonths: 2, shippingCostPerVehicle: 17, mapX: 0.28, mapY: 0.61),
            NationalCity(id: "hinata", name: "日向市", region: "九州", population: 391_000, incomeIndex: 0.94, landPriceIndex: 0.72, competitionIndex: 0.81, growthRate: 1.029, primaryDemand: [.kei, .suv, .minivan], expansionCost: 6_500, shippingMonths: 3, shippingCostPerVehicle: 22, mapX: 0.16, mapY: 0.76)
        ]
    }
}
