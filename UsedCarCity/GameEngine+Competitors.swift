import Foundation

extension GameEngine {
    var activePriceWars: [PriceWarChallenge] {
        priceWarChallenges.filter { $0.isActive(at: turn) }
    }

    func competitorName(for competitorID: UUID) -> String {
        competitors.first(where: { $0.id == competitorID })?.name ?? "競合企業"
    }

    func priceWarResponseCost(_ response: PriceWarResponse, challengeID: UUID) -> Int {
        guard let challenge = priceWarChallenges.first(where: { $0.id == challengeID }) else { return 0 }
        let storeCount = stores.filter { plot(id: $0.plotID)?.district == challenge.district }.count
        switch response {
        case .counterSale: return 80 + storeCount * 25
        case .brandDefense: return 140 + storeCount * 35
        }
    }

    func priceWarCloseAdjustment(in district: DistrictKind) -> Double {
        guard let challenge = activePriceWars.first(where: { $0.district == district }) else { return 0 }
        switch challenge.response {
        case .none: return -0.12 * challenge.intensity
        case .counterSale: return 0.04
        case .brandDefense: return 0.02
        }
    }

    func competitivePriceFactor(in district: DistrictKind) -> Double {
        guard let response = activePriceWars.first(where: { $0.district == district })?.response else { return 1 }
        return response == .counterSale ? 0.96 : 1
    }

    func competitiveStoreMarketFactor(in district: DistrictKind) -> Double {
        guard let challenge = activePriceWars.first(where: { $0.district == district }) else { return 1 }
        switch challenge.response {
        case .none: return max(0.76, 1 - challenge.intensity * 0.16)
        case .counterSale: return 1.10
        case .brandDefense: return 1.06
        }
    }

    func competitiveRivalMarketFactor(_ competitorID: UUID, in district: DistrictKind) -> Double {
        guard let challenge = activePriceWars.first(where: { $0.district == district && $0.competitorID == competitorID }) else { return 1 }
        switch challenge.response {
        case .none: return 1 + challenge.intensity * 0.18
        case .counterSale: return 1.04
        case .brandDefense: return 1.02
        }
    }

    func removeCompetitorInventory(competitorIndex: Int, branchIndex: Int, category: VehicleCategory, count: Int) -> Int? {
        var remaining = count
        var cost = 0
        for index in competitors[competitorIndex].branches[branchIndex].inventory.indices.reversed() where remaining > 0 {
            let bucket = competitors[competitorIndex].branches[branchIndex].inventory[index]
            guard bucket.category == category else { continue }
            let removed = min(remaining, bucket.count)
            remaining -= removed
            cost += removed * bucket.averageCost
            competitors[competitorIndex].branches[branchIndex].inventory[index].count -= removed
        }
        return remaining == 0 ? cost : nil
    }

    var rivalTalentOffers: [RivalTalentOffer] {
        let employedIDs = Set(stores.flatMap(\.employees).map(\.id))
        let available = Self.employeeRoster
            .filter { !employedIDs.contains($0.id) }
            .sorted { $0.overallSkill > $1.overallSkill }
        guard !available.isEmpty else { return [] }
        let start = (turn / 12) % available.count
        return competitors.enumerated().map { index, competitor in
            let employee = available[(start + index) % available.count]
            return RivalTalentOffer(
                competitorID: competitor.id,
                employee: employee,
                signingCost: employee.monthlySalary * 4 + 40
            )
        }
    }

    var competitorAcquisitionOffers: [CompetitorAcquisitionOffer] {
        guard stores.count < 5 else { return [] }
        return competitors.compactMap { competitor in
            guard competitor.strength <= 0.98 || competitor.cash < 30_000,
                  let plotID = competitor.plotIDs.first,
                  let targetPlot = plot(id: plotID) else { return nil }
            let cost = max(900, targetPlot.price * 55 / 100 + StoreType.small.buildCost * 35 / 100)
            return CompetitorAcquisitionOffer(competitorID: competitor.id, plotID: plotID, cost: cost)
        }
    }

    @discardableResult
    func respondToPriceWar(_ challengeID: UUID, with response: PriceWarResponse) -> Bool {
        guard let challengeIndex = priceWarChallenges.firstIndex(where: { $0.id == challengeID }),
              priceWarChallenges[challengeIndex].isActive(at: turn),
              priceWarChallenges[challengeIndex].response == nil,
              stores.contains(where: { plot(id: $0.plotID)?.district == priceWarChallenges[challengeIndex].district }) else { return false }
        let cost = priceWarResponseCost(response, challengeID: challengeID)
        guard cash >= cost else { return false }
        let challenge = priceWarChallenges[challengeIndex]
        cash -= cost
        finance.operatingCF -= cost
        priceWarChallenges[challengeIndex].response = response
        if response == .brandDefense {
            for storeIndex in stores.indices where plot(id: stores[storeIndex].plotID)?.district == challenge.district {
                stores[storeIndex].reputation = min(1.25, stores[storeIndex].reputation + 0.04)
            }
            nationalBrandStrength = min(1.45, nationalBrandStrength + 0.01)
        }
        if let competitorIndex = competitors.firstIndex(where: { $0.id == challenge.competitorID }) {
            competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.015)
        }
        let event = CityEvent(
            turn: turn,
            kind: .priceWar,
            title: "価格戦争へ対抗",
            detail: "\(challenge.district.shortName)地区で\(response.name)を実施。\(response.detail)（費用\(cost.currency)）",
            district: challenge.district,
            isPositive: true
        )
        recordCityEvent(event)
        recalculateAssets()
        save()
        return true
    }

    @discardableResult
    func poachRivalTalent(_ employeeID: UUID, from competitorID: UUID, to storeID: UUID) -> Bool {
        guard let offer = rivalTalentOffers.first(where: { $0.employee.id == employeeID && $0.competitorID == competitorID }),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              stores[storeIndex].staff < maxEmployeesPerStore,
              cash >= offer.signingCost else { return false }
        var employee = offer.employee
        employee.monthlySalary += 5
        employee.tenureWeeks = 0
        cash -= offer.signingCost
        finance.operatingCF -= offer.signingCost
        stores[storeIndex].employees.append(employee)
        if let competitorIndex = competitors.firstIndex(where: { $0.id == competitorID }) {
            competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.02)
        }
        recordCityEvent(CityEvent(
            turn: turn,
            kind: .staffPoaching,
            title: "競合から人材を獲得",
            detail: "\(competitorName(for: competitorID))から\(employee.name)を\(stores[storeIndex].name)へ迎えました。契約金\(offer.signingCost.currency)",
            district: plot(id: stores[storeIndex].plotID)?.district,
            plotID: stores[storeIndex].plotID,
            isPositive: true
        ))
        save()
        return true
    }

    @discardableResult
    func acquireCompetitorStore(competitorID: UUID, plotID: Int) -> Bool {
        guard let offer = competitorAcquisitionOffers.first(where: { $0.competitorID == competitorID && $0.plotID == plotID }),
              let competitorIndex = competitors.firstIndex(where: { $0.id == competitorID }),
              let plotIndex = plots.firstIndex(where: { $0.id == plotID }),
              competitors[competitorIndex].plotIDs.contains(plotID),
              cash >= offer.cost,
              stores.count < 5 else { return false }
        let targetPlot = plots[plotIndex]
        let category = competitors[competitorIndex].category
        var inventory: [InventoryBatch] = []
        for offset in 0..<3 {
            let model = vehicleModel(for: category, seed: turn * 211 + plotID * 29 + offset * 31)
            let profile = usedVehicleProfile(for: model, seed: turn * 223 + plotID * 37 + offset * 41, maximumAge: 9)
            let unitCost = vehicleWholesaleValue(modelID: model.id, category: category, modelYear: profile.modelYear, mileage: profile.mileage, quality: profile.quality, in: targetPlot.district)
            inventory.append(InventoryBatch(modelID: model.id, category: category, count: 1, averageCost: unitCost, quality: profile.quality, modelYear: profile.modelYear, mileage: profile.mileage, acquiredTurn: turn))
        }
        let purpose: CustomerPurpose = category == .pickup ? .work : ([.minivan, .suv].contains(category) ? .family : .general)
        cash -= offer.cost
        finance.investingCF -= offer.cost
        var store = Store(
            name: "\(targetPlot.district.shortName)買収店",
            plotID: plotID,
            plotIDs: [plotID],
            type: .small,
            acquisition: .purchase,
            marketPolicy: StoreMarketPolicy(priorityCategories: [category], targetPurpose: purpose),
            inventory: inventory
        )
        store.landCosts = [plotID: targetPlot.price]
        store.builtTurn = turn
        stores.append(store)
        competitors[competitorIndex].plotIDs.removeAll { $0 == plotID }
        competitors[competitorIndex].cash += offer.cost / 4
        competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.08)
        plots[plotIndex].occupant = .player(storeID: store.id)
        plots[plotIndex].structure = .vacant
        synchronizeParcelUse(for: store)
        recordCityEvent(CityEvent(
            turn: turn,
            kind: .competitorAcquisition,
            title: "競合店舗を買収",
            detail: "\(competitors[competitorIndex].name)の\(targetPlot.district.shortName)店を\(offer.cost.currency)で取得。在庫3台と顧客基盤を引き継ぎました",
            district: targetPlot.district,
            plotID: plotID,
            isPositive: true
        ))
        recalculateAssets()
        assertGridOccupancyIntegrity()
        save()
        return true
    }

    func competitorCount(in district: DistrictKind) -> Int {
        competitors.reduce(0) { $0 + $1.plotIDs.compactMap { plot(id: $0) }.filter { $0.district == district }.count }
    }

    /// 競合の1店が1週間に払う固定費。広告費と設備費は月額。
    func competitorWeeklyCost(of branch: CompetitorBranch, activeCampaigns: Int) -> Int {
        35 + weeklyShare(ofMonthly: branch.advertising + branch.facilities.reduce(0) { $0 + $1.monthlyCost })
            + activeCampaigns * 25
    }

    func simulateCompetitors(notes: inout [String]) {
        progressPriceWars(notes: &notes)
        for index in competitors.indices {
            progressCompetitorProductization(competitorIndex: index, notes: &notes)
            let pressuredDistricts = Set(competitors[index].plotIDs.compactMap { plot(id: $0)?.district }).filter { district in
                let ownShare = stores
                    .filter { $0.isOperational && plot(id: $0.plotID)?.district == district }
                    .reduce(0.0) { $0 + marketShare(for: $1) }
                return ownShare > competitorMarketShare(competitors[index], in: district) + 0.08
            }.count
            let activeCampaigns = activePriceWars.filter { $0.competitorID == competitors[index].id }.count
            for branchIndex in competitors[index].branches.indices {
                let fixedCost = competitorWeeklyCost(
                    of: competitors[index].branches[branchIndex], activeCampaigns: activeCampaigns
                )
                competitors[index].cash -= fixedCost
                competitors[index].branches[branchIndex].lastRevenue = competitors[index].branches[branchIndex].currentRevenue
                competitors[index].branches[branchIndex].lastProfit = competitors[index].branches[branchIndex].currentProfit - fixedCost
                competitors[index].branches[branchIndex].currentRevenue = 0
                competitors[index].branches[branchIndex].currentProfit = 0
                for bucketIndex in competitors[index].branches[branchIndex].inventory.indices {
                    competitors[index].branches[branchIndex].inventory[bucketIndex].averageAgeWeeks += 1
                }
                updateCompetitorWorkforce(competitorIndex: index, branchIndex: branchIndex)
            }
            let strengthChange = pressuredDistricts > 0 ? -Double(pressuredDistricts) * 0.003 : 0.0005
            competitors[index].strength = min(1.28, max(0.72, competitors[index].strength + strengthChange))
            updateCompetitorSegmentResponse(competitorIndex: index, notes: &notes)
        }
        updateMarketEntrants(notes: &notes)

        if turn >= 40 && turn % 44 == 0 {
            let candidates = competitors.indices.flatMap { companyIndex in
                competitors[companyIndex].plotIDs.map { (companyIndex, $0) }
            }.filter { companyIndex, plotID in
                // 競合が1店もない地区は、そこにいる店だけが伸びすぎるので、最後の1店は閉じない。
                !competitors[companyIndex].isMarketEntrant && competitors[companyIndex].plotIDs.count > 1
                    && otherCompetitorStores(besides: plotID) > 0
            }
            if let closing = candidates.min(by: { lhs, rhs in
                guard let left = plot(id: lhs.1), let right = plot(id: rhs.1) else { return false }
                return competitorPlotScore(company: competitors[lhs.0], plot: left) < competitorPlotScore(company: competitors[rhs.0], plot: right)
            }), let plotIndex = plots.firstIndex(where: { $0.id == closing.1 }) {
                let companyName = competitors[closing.0].name
                let closedPlot = plots[plotIndex]
                competitors[closing.0].plotIDs.removeAll { $0 == closing.1 }
                plots[plotIndex].occupant = .available
                let event = CityEvent(turn: turn + 1, kind: .competitorExit, title: "\(companyName)が閉店", detail: "採算悪化により\(closedPlot.district.shortName)地区から撤退。空き物件になりました", district: closedPlot.district, plotID: closedPlot.id, isPositive: true)
                recordCityEvent(event)
                notes.append(event.title)
                return
            }
        }

        guard turn > 0, turn % 32 == 0 else { return }
        let eligible = competitors.indices.filter { competitors[$0].plotIDs.count < 5 }
        guard let companyIndex = eligible.isEmpty ? nil : eligible[(turn / 32) % eligible.count] else { return }
        let occupied = Set(competitors.flatMap(\.plotIDs) + stores.map(\.plotID))
        let company = competitors[companyIndex]
        let candidates = plots.filter {
            !occupied.contains($0.id)
                && isAvailable($0.occupant)
                && $0.development == nil
                && $0.structure != .vacant
                && $0.price + GameTuning.Competition.storeOpeningCost <= company.cash
        }
        guard let candidate = candidates.max(by: {
            competitorPlotScore(company: company, plot: $0) < competitorPlotScore(company: company, plot: $1)
        }), let plotIndex = plots.firstIndex(where: { $0.id == candidate.id }) else { return }
        competitors[companyIndex].cash -= candidate.price + GameTuning.Competition.storeOpeningCost
        let expandingCompany = competitors[companyIndex]
        var newBranch = initialCompetitorBranch(plotID: candidate.id, competitor: expandingCompany)
        newBranch.inventory = []
        competitors[companyIndex].branches.append(newBranch)
        plots[plotIndex].occupant = .competitor(name: competitors[companyIndex].name)
        let event = CityEvent(turn: turn + 1, kind: .competitorEntry, title: "競合が新規出店", detail: "\(competitors[companyIndex].name)が\(candidate.district.shortName)地区へ参入しました", district: candidate.district, plotID: candidate.id, isPositive: false)
        recordCityEvent(event)
        notes.append(event.detail)
    }

    private func updateCompetitorWorkforce(competitorIndex: Int, branchIndex: Int) {
        guard competitors.indices.contains(competitorIndex),
              competitors[competitorIndex].branches.indices.contains(branchIndex) else { return }
        var branch = competitors[competitorIndex].branches[branchIndex]
        let averageQuality = branch.inventoryCount == 0 ? 70 : Int((branch.inventory.reduce(0.0) { $0 + $1.averageQuality * Double($1.count) } / Double(max(1, branch.inventoryCount)) * 100).rounded())
        branch.reputationProfile.priceScore = min(95, max(35, 82 - Int((branch.priceIndex - 1) * 120)))
        branch.reputationProfile.vehicleScore = min(95, max(35, averageQuality))
        branch.reputationProfile.serviceScore = min(95, max(35, 56 + branch.workforce.serviceStaff * 8))
        branch.reputation = min(1.20, max(0.45, 0.45 + Double(branch.reputationProfile.overall) / 100 * 0.50))

        guard turn > 0, turn.isMultiple(of: 4) else {
            competitors[competitorIndex].branches[branchIndex] = branch
            return
        }
        let companyName = competitors[competitorIndex].name
        let event: CompetitorStaffEvent?
        if branch.lastProfit >= 100, branch.inventoryCount >= branch.workforce.salesStaff * 5, competitors[competitorIndex].cash >= 100 {
            branch.workforce.salesStaff += 1
            competitors[competitorIndex].cash -= 25
            event = CompetitorStaffEvent(turn: turn, branchPlotID: branch.plotID, kind: .salesHire, summary: "販売担当を増員し、在庫回転を高める体制にしました")
        } else if branch.productizationQueue.count > branch.workforce.serviceStaff, competitors[competitorIndex].cash >= 120 {
            branch.workforce.serviceStaff += 1
            competitors[competitorIndex].cash -= 30
            event = CompetitorStaffEvent(turn: turn, branchPlotID: branch.plotID, kind: .technicianHire, summary: "整備・架装担当を増員し、商品化能力を強化しました")
        } else if branch.lastProfit < -80, branch.workforce.totalStaff > 3 {
            if branch.workforce.salesStaff > 1 { branch.workforce.salesStaff -= 1 }
            else if branch.workforce.serviceStaff > 1 { branch.workforce.serviceStaff -= 1 }
            else { branch.workforce.procurementStaff = max(1, branch.workforce.procurementStaff - 1) }
            event = CompetitorStaffEvent(turn: turn, branchPlotID: branch.plotID, kind: .resignation, summary: "業績悪化を受けて人員が減り、現場の負担が増えています")
        } else {
            event = nil
        }
        competitors[competitorIndex].branches[branchIndex] = branch
        if let event {
            competitors[competitorIndex].staffEvents.insert(event, at: 0)
            competitors[competitorIndex].staffEvents = Array(competitors[competitorIndex].staffEvents.prefix(12))
            _ = companyName
        }
    }

    private func updateCompetitorSegmentResponse(competitorIndex: Int, notes: inout [String]) {
        guard competitors.indices.contains(competitorIndex) else { return }
        let branchDistricts = Set(competitors[competitorIndex].branches.compactMap { plot(id: $0.plotID)?.district })
        let candidateKeys = segmentMarkets.keys.filter {
            branchDistricts.contains($0.district) && $0.productKind.isNiche
        }.sorted { $0.id < $1.id }
        var bestWeeksByCategory: [VehicleCategory: Int] = [:]
        for key in candidateKeys {
            let recent = segmentMarkets[key]?.recentFourWeeks ?? []
            let ownRecent = (competitors[competitorIndex].segmentRecords[key] ?? []).filter {
                $0.turn >= turn - 3
            }
            let revenue = ownRecent.reduce(0) { $0 + $1.competitorRevenue }
            let cost = ownRecent.reduce(0) { $0 + $1.competitorCost }
            let grossProfit = revenue - cost
            let grossMargin = revenue > 0 ? Double(grossProfit) / Double(revenue) : segmentMarginRate(for: key.productKind)
            let averageUnmet = Double(recent.reduce(0) { $0 + $1.unmetDemand }) / Double(max(1, recent.count))
            let requiredCapital = Double(key.category.purchaseCost) * segmentCapitalMultiplier(for: key.productKind)
            let capitalFit = Double(max(0, competitors[competitorIndex].cash)) / max(1, requiredCapital)
            let trend = activeTrendMultiplier(for: key)
            let isLargeCompany = !competitors[competitorIndex].isMarketEntrant
            let profitableSignal = recent.count >= 4
                && grossMargin >= 0.12
                && averageUnmet >= (isLargeCompany ? 0.50 : 0.25)
                && capitalFit >= (isLargeCompany ? 0.75 : 0.35)
                && (isLargeCompany
                    ? grossProfit >= key.category.purchaseCost / 6 || trend >= 1.6
                    : averageUnmet >= 1 || competingInventory(for: key) == 0)
            let oldUnprofitable = competitors[competitorIndex].segmentUnprofitableWeeks[key] ?? 0
            let unprofitableWeeks = profitableSignal
                ? 0
                : (recent.count >= 4 ? oldUnprofitable + 1 : oldUnprofitable)
            competitors[competitorIndex].segmentUnprofitableWeeks[key] = unprofitableWeeks
            let oldWeeks = competitors[competitorIndex].segmentResponseWeeks[key] ?? 0
            let nextWeeks = profitableSignal ? oldWeeks + 1 : max(0, oldWeeks - 1)
            competitors[competitorIndex].segmentResponseWeeks[key] = nextWeeks
            bestWeeksByCategory[key.category] = max(bestWeeksByCategory[key.category] ?? 0, nextWeeks)
            if nextWeeks == 4 {
                notes.append("競合追随兆候：\(competitors[competitorIndex].name)が\(key.name)の実利益を検証しています")
            }
            if unprofitableWeeks == 12 {
                competitors[competitorIndex].segmentTargetShare[key] = max(
                    0,
                    (competitors[competitorIndex].segmentTargetShare[key] ?? 0) - 0.10
                )
                for branchIndex in competitors[competitorIndex].branches.indices
                where plot(id: competitors[competitorIndex].branches[branchIndex].plotID)?.district == key.district {
                    competitors[competitorIndex].branches[branchIndex].advertising = max(
                        20,
                        competitors[competitorIndex].branches[branchIndex].advertising - 10
                    )
                }
                notes.append("\(competitors[competitorIndex].name)は\(key.name)の12週不採算を受け、広告と目標在庫を縮小しました")
            }
            guard nextWeeks >= 8 else { continue }
            if nextWeeks == 8 || nextWeeks.isMultiple(of: 4) {
                let oldShare = competitors[competitorIndex].segmentTargetShare[key] ?? 0
                competitors[competitorIndex].segmentTargetShare[key] = min(0.65, oldShare + 0.10)
                for branchIndex in competitors[competitorIndex].branches.indices
                where plot(id: competitors[competitorIndex].branches[branchIndex].plotID)?.district == key.district {
                    competitors[competitorIndex].branches[branchIndex].advertising = min(
                        500,
                        competitors[competitorIndex].branches[branchIndex].advertising + 10
                    )
                    var policy = competitors[competitorIndex].branches[branchIndex].marketPolicy
                    policy.priorityCategories.insert(key.category)
                    policy.targetPurpose = key.purpose
                    policy.normalize()
                    competitors[competitorIndex].branches[branchIndex].marketPolicy = policy
                    startCompetitorProductization(
                        competitorIndex: competitorIndex,
                        branchIndex: branchIndex,
                        key: key
                    )
                }
            }
            if nextWeeks >= 12,
               competitors[competitorIndex].cash >= StoreFacility.customWorkshop.installationCost * 2 {
                let facility: StoreFacility = [.camper, .workCargo, .outdoor].contains(key.productKind)
                    ? .customWorkshop : .serviceWorkshop
                for branchIndex in competitors[competitorIndex].branches.indices
                where plot(id: competitors[competitorIndex].branches[branchIndex].plotID)?.district == key.district
                    && !competitors[competitorIndex].branches[branchIndex].facilities.contains(facility) {
                    competitors[competitorIndex].cash -= facility.installationCost
                    competitors[competitorIndex].branches[branchIndex].facilities.insert(facility)
                    break
                }
            }
        }

        for category in VehicleCategory.allCases {
            let next = bestWeeksByCategory[category] ?? 0
            competitors[competitorIndex].profitableSegmentWeeks[category] = next
            if next >= 8 {
                competitors[competitorIndex].targetInventoryShare[category] = min(
                    0.65,
                    max(competitors[competitorIndex].targetInventoryShare[category] ?? 0, 0.20)
                )
            } else if next == 0,
                      turn.isMultiple(of: 12),
                      let share = competitors[competitorIndex].targetInventoryShare[category],
                      share > 0 {
                competitors[competitorIndex].targetInventoryShare[category] = max(0, share - 0.10)
            }
        }

        let hasProfitableSegment = competitors[competitorIndex].segmentResponseWeeks.values.contains { $0 > 0 }
        if hasProfitableSegment {
            competitors[competitorIndex].unprofitableWeeks = 0
        } else {
            competitors[competitorIndex].unprofitableWeeks += 1
        }
    }

    private func competitorProductState(for kind: MarketProductKind) -> VehicleProductState {
        switch kind {
        case .standard: .serviced
        case .repaired: .repaired
        case .refurbished, .collector: .refurbished
        case .camper: .camper
        case .workCargo: .workCargo
        case .outdoor: .outdoor
        case .sportTuned: .sportStreet
        case .welfare: .welfareWheelchair
        case .mobileSales: .mobileSales
        case .kitchenCar: .kitchenCar
        }
    }

    private func competitorOutsourcePartner(for kind: MarketProductKind) -> OutsourcePartnerKind {
        switch kind {
        case .standard, .repaired: .generalRepair
        case .workCargo, .outdoor, .welfare, .mobileSales, .kitchenCar: .fabrication
        case .refurbished, .camper, .collector, .sportTuned: .specialist
        }
    }

    private func competitorConversionCostRate(for kind: MarketProductKind) -> Double {
        switch kind {
        case .standard: 0.08
        case .repaired: 0.30
        case .refurbished: 0.45
        case .camper: 1.80
        case .workCargo: 0.22
        case .outdoor: 0.18
        case .collector: 0.70
        case .sportTuned: 0.38
        case .welfare: 0.40
        case .mobileSales: 0.48
        case .kitchenCar: 0.60
        }
    }

    private func competitorHasFacility(
        branch: CompetitorBranch,
        for kind: MarketProductKind
    ) -> Bool {
        switch kind {
        case .camper, .workCargo, .outdoor, .sportTuned, .welfare, .mobileSales, .kitchenCar:
            branch.facilities.contains(.customWorkshop)
        case .standard, .repaired, .refurbished, .collector:
            branch.facilities.contains(.serviceWorkshop)
        }
    }

    private func startCompetitorProductization(
        competitorIndex: Int,
        branchIndex: Int,
        key: MarketSegmentKey
    ) {
        guard competitors.indices.contains(competitorIndex),
              competitors[competitorIndex].branches.indices.contains(branchIndex) else { return }
        let branch = competitors[competitorIndex].branches[branchIndex]
        let reservedCount = branch.productizationQueue.reduce(0) { $0 + $1.count }
        guard branch.inventoryCount + reservedCount < branch.capacity else { return }

        let partner = competitorOutsourcePartner(for: key.productKind)
        let hasFacility = competitorHasFacility(branch: branch, for: key.productKind)
        let responseWeeks = competitors[competitorIndex].segmentResponseWeeks[key] ?? 0
        let outsourced = !hasFacility || responseWeeks < 12
        if outsourced {
            let usedCapacity = competitors[competitorIndex].branches
                .flatMap(\.productizationQueue)
                .filter { $0.outsourcePartner == partner }
                .reduce(0) { $0 + $1.count }
            guard usedCapacity < partner.weeklyCapacity else { return }
        } else {
            let activeInHouseUnits = branch.productizationQueue
                .filter { !$0.outsourced }
                .reduce(0) { $0 + $1.count }
            guard activeInHouseUnits < max(1, branch.workforce.serviceStaff) else { return }
        }

        let trend = activeTrendMultiplier(for: key)
        let matchingTrendStart = segmentTrends.first(where: { $0.affects(key) })?.startTurn
        let procurementTrendHasReachedMarket = matchingTrendStart.map { turn >= $0 + 2 } ?? false
        let delayedProcurementPremium = procurementTrendHasReachedMarket
            ? 1 + max(0, trend - 1) * 0.22
            : 1
        let baseCost = Int(Double(key.category.purchaseCost) * delayedProcurementPremium)
        let conversionBase = Double(baseCost) * competitorConversionCostRate(for: key.productKind)
        let requestedGrade = requestedSpecialtyGrade(
            for: key,
            seed: turn * 61_157 + competitorIndex * 307 + branchIndex * 43
        )
        let selectedGrade: SpecialtyProductGrade?
        if let requestedGrade {
            selectedGrade = SpecialtyProductGrade.allCases
                .filter { $0 <= requestedGrade }
                .sorted(by: >)
                .first(where: { grade in
                    let conversionCost = Int(conversionBase * grade.costMultiplier * (outsourced ? partner.costMultiplier : 1))
                    return competitors[competitorIndex].cash >= baseCost + conversionCost
                })
        } else {
            selectedGrade = nil
        }
        let conversionCost = Int(
            conversionBase
                * (selectedGrade?.costMultiplier ?? 1)
                * (outsourced ? partner.costMultiplier : 1)
        )
        let totalUnitCost = baseCost + conversionCost
        guard competitors[competitorIndex].cash >= totalUnitCost else { return }

        var baseWeeks: Int = switch key.productKind {
        case .standard: 1
        case .repaired: 2
        case .refurbished, .collector: 6
        case .camper: 10
        case .workCargo: 5
        case .outdoor: 4
        case .sportTuned: 7
        case .welfare: 8
        case .mobileSales: 8
        case .kitchenCar: 10
        }
        if let selectedGrade {
            baseWeeks = key.productKind == .collector ? 1 : selectedGrade.rank + 2
        }
        competitors[competitorIndex].cash -= totalUnitCost
        competitors[competitorIndex].branches[branchIndex].productizationQueue.append(
            CompetitorProductizationOrder(
                category: key.category,
                purpose: key.purpose,
                productState: competitorProductState(for: key.productKind),
                marketProductKind: key.productKind,
                productGrade: selectedGrade,
                count: 1,
                unitCost: totalUnitCost,
                quality: outsourced ? (key.productKind == .collector ? 0.86 : 0.90) : (key.productKind == .collector ? 0.90 : 0.94),
                outsourced: outsourced,
                outsourcePartner: outsourced ? partner : nil,
                weeksRemaining: key.productKind.supportsGrades
                    ? min(key.productKind == .collector ? 1 : 4, max(1, baseWeeks + (outsourced ? partner.extraWeeks : 0)))
                    : max(1, baseWeeks + (outsourced ? partner.extraWeeks : 0))
            )
        )
    }

    private func progressCompetitorProductization(
        competitorIndex: Int,
        notes: inout [String]
    ) {
        guard competitors.indices.contains(competitorIndex) else { return }
        for branchIndex in competitors[competitorIndex].branches.indices {
            let queue = competitors[competitorIndex].branches[branchIndex].productizationQueue
            let serviceSlots = max(1, competitors[competitorIndex].branches[branchIndex].workforce.serviceStaff)
            let progressingInHouse = Set(queue.indices.filter { !queue[$0].outsourced }.prefix(serviceSlots))
            for orderIndex in queue.indices where queue[orderIndex].outsourced || progressingInHouse.contains(orderIndex) {
                competitors[competitorIndex].branches[branchIndex].productizationQueue[orderIndex].weeksRemaining -= 1
            }
            let completed = competitors[competitorIndex].branches[branchIndex].productizationQueue.filter {
                $0.weeksRemaining <= 0
            }
            competitors[competitorIndex].branches[branchIndex].productizationQueue.removeAll {
                $0.weeksRemaining <= 0
            }
            for order in completed {
                addCompetitorInventory(
                    competitorIndex: competitorIndex,
                    branchIndex: branchIndex,
                    category: order.category,
                    purpose: order.purpose,
                    count: order.count,
                    unitCost: order.unitCost,
                    quality: order.quality,
                    productState: order.productState,
                    marketProductKind: order.marketProductKind,
                    productGrade: order.productGrade
                )
                if order.marketProductKind.isNiche {
                    notes.append("\(competitors[competitorIndex].name)の\(order.marketProductKind.name)商品が完成しました")
                }
            }
        }
    }

    private func updateMarketEntrants(notes: inout [String]) {
        var exiting: [Int] = []
        for index in competitors.indices where competitors[index].isMarketEntrant {
            if competitors[index].cash < 0 {
                competitors[index].cashShortageWeeks += 1
            } else {
                competitors[index].cashShortageWeeks = 0
            }
            let weeklyProfit = competitors[index].branches.reduce(0) { $0 + $1.lastProfit }
            if weeklyProfit < 0 {
                competitors[index].unprofitableWeeks += 1
            } else {
                competitors[index].unprofitableWeeks = 0
            }
            if competitors[index].cashShortageWeeks >= 8 || competitors[index].unprofitableWeeks >= 12 {
                exiting.append(index)
            }
        }
        for index in exiting.sorted(by: >) {
            let company = competitors[index]
            for plotID in company.plotIDs {
                if let plotIndex = plots.firstIndex(where: { $0.id == plotID }) {
                    plots[plotIndex].occupant = .available
                }
            }
            competitors.remove(at: index)
            let event = CityEvent(
                turn: turn + 1,
                kind: .competitorExit,
                title: "\(company.name)が市場撤退",
                detail: "創業資金を使い切り、ニッチ市場から撤退しました",
                isPositive: true
            )
            recordCityEvent(event)
            notes.append(event.detail)
        }

        guard turn >= 8,
              turn.isMultiple(of: 4),
              competitors.filter(\.isMarketEntrant).count < 2 else { return }
        let candidates = segmentMarkets.compactMap { key, state -> MarketSegmentKey? in
            let recent = state.recentFourWeeks
            let averageUnmet = Double(recent.reduce(0) { $0 + $1.unmetDemand }) / Double(max(1, recent.count))
            guard key.productKind.isNiche,
                  state.blueOceanWeeks >= 8,
                  recent.count >= 4,
                  averageUnmet >= 1,
                  segmentMarginRate(for: key.productKind) >= 0.12,
                  competingInventory(for: key) == 0 else { return nil }
            return key
        }.sorted {
            let lhs = segmentMarkets[$0]?.recentFourWeeks.reduce(0) { $0 + $1.unmetDemand } ?? 0
            let rhs = segmentMarkets[$1]?.recentFourWeeks.reduce(0) { $0 + $1.unmetDemand } ?? 0
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        }
        guard let key = candidates.first else { return }
        let occupied = Set(competitors.flatMap(\.plotIDs) + stores.map(\.plotID))
        let availablePlots = plots.filter {
            $0.district == key.district
                && !occupied.contains($0.id)
                && isAvailable($0.occupant)
                && $0.development == nil
                && $0.structure != .vacant
        }
        guard let candidate = availablePlots.min(by: { $0.price < $1.price }),
              let plotIndex = plots.firstIndex(where: { $0.id == candidate.id }) else { return }

        let entrantNumber = competitors.filter(\.isMarketEntrant).count + 1
        let startupCapital = max(
            6_000,
            candidate.price + GameTuning.Competition.storeOpeningCost
                + Int(Double(key.category.purchaseCost) * segmentCapitalMultiplier(for: key.productKind))
                + 1_200
        )
        var entrant = Competitor(
            name: entrantNumber == 1 ? "ブルーウェーブ商会" : "ニッチモータース",
            strategy: "\(key.productKind.name)の専門参入",
            colorHex: entrantNumber == 1 ? "19A89D" : "D04D86",
            cash: startupCapital,
            plotIDs: [],
            strength: 0.78,
            category: key.category,
            salesAbility: 58,
            procurementAbility: 62,
            researchAbility: 72,
            serviceAbility: 55
        )
        entrant.cash -= candidate.price + GameTuning.Competition.storeOpeningCost
        entrant.isMarketEntrant = true
        entrant.segmentResponseWeeks[key] = 8
        entrant.branches = [
            CompetitorBranch(
                plotID: candidate.id,
                capacity: 16,
                inventory: [],
                priceIndex: 1.08,
                advertising: 55,
                reputation: 0.56,
                facilities: [],
                marketPolicy: StoreMarketPolicy(
                    priorityCategories: [key.category],
                    targetPurpose: key.purpose,
                    acceptedConditions: [.normal, .rough, .faulty]
                ),
                expertise: BusinessExpertise(),
                lastRevenue: 0,
                lastProfit: 0
            )
        ]
        competitors.append(entrant)
        plots[plotIndex].occupant = .competitor(name: entrant.name)
        startCompetitorProductization(
            competitorIndex: competitors.count - 1,
            branchIndex: 0,
            key: key
        )
        let event = CityEvent(
            turn: turn + 1,
            kind: .competitorEntry,
            title: "小規模競合が新規参入",
            detail: "\(entrant.name)が\(key.name)のブルーオーシャンへ参入しました",
            district: key.district,
            plotID: candidate.id,
            isPositive: false
        )
        recordCityEvent(event)
        notes.append(event.detail)
    }

    private func progressPriceWars(notes: inout [String]) {
        let resolvingTurn = turn + 1
        for challenge in priceWarChallenges where challenge.expiresTurn == resolvingTurn {
            let rivalName = competitorName(for: challenge.competitorID)
            let result: String
            let positive: Bool
            switch challenge.response {
            case .none:
                result = "対抗策を取らず、地域シェアと口コミが下がりました"
                positive = false
                for storeIndex in stores.indices where plot(id: stores[storeIndex].plotID)?.district == challenge.district {
                    stores[storeIndex].reputation = max(0.40, stores[storeIndex].reputation - 0.02)
                }
                if let competitorIndex = competitors.firstIndex(where: { $0.id == challenge.competitorID }) {
                    competitors[competitorIndex].strength = min(1.28, competitors[competitorIndex].strength + 0.025)
                }
            case .counterSale:
                result = "対抗セールで客足を奪い返し、競合の体力を削りました"
                positive = true
                if let competitorIndex = competitors.firstIndex(where: { $0.id == challenge.competitorID }) {
                    competitors[competitorIndex].cash -= 240
                    competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.025)
                }
            case .brandDefense:
                result = "価格を守ったまま顧客流出を抑え、ブランド優位を築きました"
                positive = true
                if let competitorIndex = competitors.firstIndex(where: { $0.id == challenge.competitorID }) {
                    competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.015)
                }
            }
            let event = CityEvent(
                turn: resolvingTurn,
                kind: .priceWar,
                title: "価格戦争が終結",
                detail: "\(challenge.district.shortName)地区の\(rivalName)との競争が終結。\(result)",
                district: challenge.district,
                isPositive: positive
            )
            recordCityEvent(event)
            notes.append(event.detail)
        }

        guard turn >= 12,
              turn.isMultiple(of: 24),
              !priceWarChallenges.contains(where: { $0.expiresTurn > turn }),
              !stores.isEmpty else { return }
        let playerDistricts = Set(stores.compactMap { store in
            store.isOperational ? plot(id: store.plotID)?.district : nil
        })
        let candidates = competitors.filter { competitor in
            competitor.plotIDs.contains { plotID in
                guard let district = plot(id: plotID)?.district else { return false }
                return playerDistricts.contains(district)
            }
        }
        guard !candidates.isEmpty else { return }
        let aggressor = candidates[(turn / 24) % candidates.count]
        let contestedDistricts = Set(aggressor.plotIDs.compactMap { plot(id: $0)?.district }).intersection(playerDistricts)
        guard let district = contestedDistricts.sorted(by: { $0.rawValue < $1.rawValue }).first else { return }
        let startTurn = resolvingTurn
        let challenge = PriceWarChallenge(
            competitorID: aggressor.id,
            district: district,
            startedTurn: startTurn,
            expiresTurn: startTurn + 4,
            intensity: min(1.20, max(0.85, aggressor.strength))
        )
        priceWarChallenges.append(challenge)
        priceWarChallenges.removeAll { $0.expiresTurn < resolvingTurn - 40 }
        let event = CityEvent(
            turn: resolvingTurn,
            kind: .priceWar,
            title: "競合が価格戦争を開始",
            detail: "\(aggressor.name)が\(district.shortName)地区で4週間の大幅値下げ。未対応では集客と成約率が低下します",
            district: district,
            isPositive: false
        )
        recordCityEvent(event)
        notes.append(event.detail)
    }

    /// 同じ地区にある、この区画のほかの競合の店数。
    private func otherCompetitorStores(besides plotID: Int) -> Int {
        guard let kind = plot(id: plotID)?.district else { return 0 }
        return competitors.flatMap(\.plotIDs).filter { $0 != plotID && plot(id: $0)?.district == kind }.count
    }

    private func competitorPlotScore(company: Competitor, plot: LandPlot) -> Double {
        let district = district(for: plot)
        let categoryDemand = district.demands[company.category] ?? 0.65
        let strategyFit: Double
        switch company.name {
        case "バリューオート":
            strategyFit = [.industrial, .highway].contains(plot.district) ? 1.35 : 0.9
        case "プレミアモータース":
            strategyFit = plot.district == .downtown ? 1.55 : (plot.district == .station ? 1.1 : 0.75)
        default:
            strategyFit = [.emerging, .suburb, .highway].contains(plot.district) ? 1.30 : 0.92
        }
        let affordability = max(0.55, 1.30 - Double(plot.price) / Double(max(1, company.cash)))
        let crowding = 1 + Double(otherCompetitorStores(besides: plot.id)) * GameTuning.Competition.crowdingPerRivalStore
        let profitability = profitabilityScore(for: plot, monthlyFixedCost: GameTuning.Competition.assumedMonthlyFixedCost)
        return profitability * categoryDemand * strategyFit * affordability / crowding
    }

    func addCompetitorInventory(
        competitorIndex: Int,
        branchIndex: Int,
        category: VehicleCategory,
        purpose: CustomerPurpose,
        count: Int,
        unitCost: Int,
        quality: Double,
        productState: VehicleProductState,
        marketProductKind: MarketProductKind? = nil,
        productGrade: SpecialtyProductGrade? = nil
    ) {
        guard competitors.indices.contains(competitorIndex), competitors[competitorIndex].branches.indices.contains(branchIndex), count > 0 else { return }
        let resolvedProductKind = marketProductKind ?? MarketProductKind.resolve(productState: productState, isRareClassic: false)
        if let bucketIndex = competitors[competitorIndex].branches[branchIndex].inventory.firstIndex(where: {
            $0.category == category
                && $0.purpose == purpose
                && $0.productState == productState
                && $0.marketProductKind == resolvedProductKind
                && $0.productGrade == productGrade
        }) {
            let old = competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex]
            let newCount = old.count + count
            competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].averageCost = Int((Double(old.averageCost * old.count + unitCost * count) / Double(max(1, newCount))).rounded())
            competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].averageQuality = (old.averageQuality * Double(old.count) + quality * Double(count)) / Double(max(1, newCount))
            competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].count = newCount
        } else {
            competitors[competitorIndex].branches[branchIndex].inventory.append(CompetitorInventoryBucket(
                category: category,
                purpose: purpose,
                count: count,
                averageCost: unitCost,
                averageQuality: quality,
                productState: productState,
                marketProductKind: resolvedProductKind,
                productGrade: productGrade
            ))
        }
    }

    func placeCompetitors() {
        let assignments: [(district: DistrictKind, competitorIndex: Int)] = [
            (.downtown, 0), (.station, 1), (.emerging, 2),
            (.suburb, 2), (.industrial, 0), (.highway, 1)
        ]
        for assignment in assignments {
            guard competitors.indices.contains(assignment.competitorIndex) else { continue }
            let candidates = plots.filter {
                $0.district == assignment.district
                    && $0.development == nil
                    && $0.structure != .vacant
                    && isAvailable($0.occupant)
            }
            guard let candidate = candidates.max(by: { lhs, rhs in
                let lhsScore = lhs.visibility * 0.30 + lhs.access * 0.30 + lhs.traffic * 0.40
                let rhsScore = rhs.visibility * 0.30 + rhs.access * 0.30 + rhs.traffic * 0.40
                if lhsScore == rhsScore { return lhs.id > rhs.id }
                return lhsScore < rhsScore
            }),
                  let plotIndex = plots.firstIndex(where: { $0.id == candidate.id }) else { continue }
            let company = competitors[assignment.competitorIndex]
            competitors[assignment.competitorIndex].branches.append(initialCompetitorBranch(plotID: candidate.id, competitor: company))
            plots[plotIndex].occupant = .competitor(
                name: competitors[assignment.competitorIndex].name
            )
        }
    }

    private func initialCompetitorBranch(plotID: Int, competitor: Competitor) -> CompetitorBranch {
        let secondary: VehicleCategory
        let purpose: CustomerPurpose
        let priceIndex: Double
        let facilities: Set<StoreFacility>
        switch competitor.name {
        case "バリューオート":
            secondary = .kei; purpose = .general; priceIndex = 0.92; facilities = [.serviceWorkshop]
        case "プレミアモータース":
            secondary = .suv; purpose = .general; priceIndex = 1.15; facilities = [.serviceWorkshop]
        default:
            secondary = .minivan; purpose = .outdoor; priceIndex = 1.03; facilities = [.customWorkshop]
        }
        let buckets = [
            CompetitorInventoryBucket(category: competitor.category, purpose: purpose, count: 7, averageCost: competitor.category.purchaseCost, averageQuality: 0.78, productState: purpose == .outdoor ? .outdoor : .serviced),
            CompetitorInventoryBucket(category: secondary, purpose: purpose, count: 4, averageCost: secondary.purchaseCost, averageQuality: 0.74, productState: .stock)
        ]
        var expertise = BusinessExpertise()
        expertise.add(category: competitor.category, purpose: purpose, source: .auction, points: 18)
        let accepted: Set<VehicleConditionBand> = competitor.name == "バリューオート" ? [.normal, .rough, .faulty] : [.normal, .rough]
        return CompetitorBranch(
            plotID: plotID,
            capacity: 28,
            inventory: buckets,
            priceIndex: priceIndex,
            advertising: competitor.name == "バリューオート" ? 150 : 110,
            reputation: 0.70 + competitor.strength * 0.08,
            facilities: facilities,
            marketPolicy: StoreMarketPolicy(priorityCategories: [competitor.category, secondary], targetPurpose: purpose, acceptedConditions: accepted),
            expertise: expertise,
            lastRevenue: 0,
            lastProfit: 0
        )
    }

    static func makeCompetitors() -> [Competitor] {
        [
            Competitor(id: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!, name: "バリューオート", strategy: "低価格・高回転", colorHex: "E46B35", cash: 42_000, plotIDs: [], strength: 1.02, category: .compact),
            Competitor(id: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!, name: "プレミアモータース", strategy: "輸入車と品質保証", colorHex: "7356A8", cash: 58_000, plotIDs: [], strength: 1.15, category: .sedan),
            Competitor(id: UUID(uuidString: "20000000-0000-0000-0000-000000000003")!, name: "ドライブMAX", strategy: "多店舗・大量展示", colorHex: "287DB2", cash: 64_000, plotIDs: [], strength: 1.08, category: .suv)
        ]
    }
}
