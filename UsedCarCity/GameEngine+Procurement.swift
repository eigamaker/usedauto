import Foundation

extension GameEngine {
    /// 競合が持ち込み車をその値段で買える店。同じ地区の店の空きと受け入れる状態、会社の現金で決まる。
    /// 客に買取額を示すときと、断られた車を実際に買い取るときの両方で使う。
    private func competitorPurchaseBranch(
        of competitor: Competitor, lotCount: Int, condition: VehicleConditionProfile,
        district: DistrictKind, unitPrice: (CompetitorBranch) -> Int
    ) -> (index: Int, unitPrice: Int)? {
        for (index, branch) in competitor.branches.enumerated()
            where plot(id: branch.plotID)?.district == district
                && branch.inventoryCount + lotCount <= branch.capacity
                && branch.marketPolicy.acceptedConditions.contains(condition.band) {
            let price = unitPrice(branch)
            if competitor.cash >= price * lotCount { return (index, price) }
        }
        return nil
    }

    private func bestCompetitorPurchaseOffer(
        category: VehicleCategory, lotCount: Int, wholesale: Int, condition: VehicleConditionProfile,
        fault: MechanicalFaultSeverity, district: DistrictKind
    ) -> CompetitorOfferBenchmark? {
        competitors.compactMap { competitor -> CompetitorOfferBenchmark? in
            guard let (index, price) = competitorPurchaseBranch(
                of: competitor, lotCount: lotCount, condition: condition, district: district,
                unitPrice: { branch in
                    // 年式・走行距離・状態は車両ごとの卸相場に反映済み。
                    let faultFactor: Double = switch fault { case .none: 1; case .minor: 0.78; case .major: 0.48; case .immobile: 0.25 }
                    let specialty = branch.marketPolicy.priorityCategories.contains(category) ? 1.05 : 0.94
                    let skill = 0.88 + Double(competitor.procurementAbility) / 1_000
                    return max(10, Int(Double(wholesale) * faultFactor * specialty * skill))
                }
            ) else { return nil }
            return CompetitorOfferBenchmark(competitorID: competitor.id, price: price, quality: condition.quality, category: category, purpose: competitor.branches[index].marketPolicy.targetPurpose)
        }.max(by: { $0.price < $1.price })
    }

    /// 競合の在庫や現金が動いて買えなくなった買取額を、買えるほかの競合の額に替える。いなければ消す。
    func refreshCompetitorPurchaseOffers() {
        for index in purchaseCases.indices {
            let item = purchaseCases[index]
            guard let offer = item.competitorOffer,
                  let district = stores.first(where: { $0.id == item.storeID }).flatMap({ plot(id: $0.plotID)?.district }) else { continue }
            if let competitor = competitors.first(where: { $0.id == offer.competitorID }),
               competitorPurchaseBranch(
                   of: competitor, lotCount: item.lotCount, condition: item.condition,
                   district: district, unitPrice: { _ in offer.price }
               ) != nil { continue }
            purchaseCases[index].competitorOffer = bestCompetitorPurchaseOffer(
                category: item.category, lotCount: item.lotCount, wholesale: item.appraisedPrice,
                condition: item.condition, fault: item.fault, district: district
            )
        }
    }

    func inventoryPurchaseCost(category: VehicleCategory, count: Int, storeID: UUID) -> Int? {
        guard let store = stores.first(where: { $0.id == storeID }) else { return nil }
        return inventoryPurchaseBatches(category: category, count: count, store: store)
            .map { $0.reduce(0) { $0 + $1.averageCost } }
    }

    /// 卸値でその場で仕入れる。画面からは使わず、デモとテストの準備だけが使う。
    func buyInventory(category: VehicleCategory, count: Int, storeID: UUID) -> Bool {
        guard count > 0,
              let index = stores.firstIndex(where: { $0.id == storeID }),
              remainingWeeklyProcurementOpportunities(storeID: storeID) > 0,
              let inventory = inventoryPurchaseBatches(category: category, count: count, store: stores[index]) else { return false }
        let totalCost = inventory.reduce(0) { $0 + $1.averageCost }
        guard cash >= totalCost else { return false }
        let freeCapacity = stores[index].type.capacity - stores[index].inventoryCount - incomingCount(for: storeID)
        guard freeCapacity >= count,
              consumeOwnerWorkEffort(1) else { return false }
        cash -= totalCost
        stores[index].pendingPurchaseNegotiations += 1
        stores[index].inventory.append(contentsOf: inventory)
        for batch in inventory {
            recordVehicleAcquisition(
                storeID: storeID, source: .auction, modelID: batch.modelID,
                category: batch.category, count: batch.count, unitCost: batch.averageCost,
                cashImpact: batch.averageCost * batch.count,
                modelYear: batch.modelYear, mileage: batch.mileage, quality: batch.quality,
                arrivalTurn: nil, dispositionPlan: batch.dispositionPlan
            )
        }
        simulationTransactionHandler?(SimulationVehicleTransaction(
            turn: turn,
            kind: .acquired,
            storeID: storeID,
            source: .auction,
            category: category,
            count: count,
            revenue: 0,
            cost: totalCost
        ))
        stores[index].expertise.add(category: category, purpose: stores[index].marketPolicy.targetPurpose, source: .auction, points: 1)
        companyExpertise.add(category: category, purpose: stores[index].marketPolicy.targetPurpose, source: .auction, points: 1)
        recalculateAssets()
        save()
        return true
    }

    private func inventoryPurchaseBatches(category: VehicleCategory, count: Int, store: Store) -> [InventoryBatch]? {
        guard count > 0, let plot = plot(id: store.plotID) else { return nil }
        let sourceEfficiency = 1 - min(0.15, effectiveSourceExpertise(for: store, source: .auction) * 0.0015)
        return (0..<count).map { offset in
            let model = vehicleModel(for: category, seed: turn * 101 + store.plotID * 17 + offset * 29)
            let profile = usedVehicleProfile(for: model, seed: turn * 131 + store.plotID * 23 + offset * 31, maximumAge: 8)
            let wholesale = vehicleWholesaleValue(
                modelID: model.id,
                category: category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: profile.quality,
                in: plot.district
            )
            return InventoryBatch(
                modelID: model.id,
                category: category,
                count: 1,
                averageCost: Int((Double(wholesale) * sourceEfficiency).rounded()),
                quality: profile.quality,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                acquiredTurn: turn
            )
        }
    }

    func hasProcurementEmployee(storeID: UUID) -> Bool {
        stores.first(where: { $0.id == storeID })?.employees.contains {
            $0.assignment == .procurement
        } ?? false
    }

    func procurementInstructions(for storeID: UUID) -> [ProcurementInstruction] {
        procurementInstructions
            .filter { $0.storeID == storeID }
            .sorted {
                $0.priority == $1.priority ? $0.createdTurn < $1.createdTurn : $0.priority < $1.priority
            }
    }

    @discardableResult
    func createProcurementInstruction(
        storeID: UUID,
        totalBudget: Int,
        minimumGrossProfit: Int,
        categories: Set<VehicleCategory>,
        modelIDs: Set<String> = []
    ) -> UUID? {
        guard stores.contains(where: { $0.id == storeID }),
              totalBudget >= 0,
              minimumGrossProfit >= 0 else { return nil }
        let priority = (procurementInstructions(for: storeID).map(\.priority).max() ?? -1) + 1
        let instruction = ProcurementInstruction(
            storeID: storeID,
            priority: priority,
            totalBudget: totalBudget,
            minimumGrossProfit: minimumGrossProfit,
            categories: categories,
            modelIDs: modelIDs,
            createdTurn: turn
        )
        procurementInstructions.append(instruction)
        save()
        return instruction.id
    }

    @discardableResult
    func updateProcurementInstruction(_ changed: ProcurementInstruction) -> Bool {
        guard let index = procurementInstructions.firstIndex(where: { $0.id == changed.id }),
              stores.contains(where: { $0.id == changed.storeID }),
              changed.totalBudget >= changed.spentBudget + changed.reservedBudget,
              changed.totalBudget >= 0,
              changed.minimumGrossProfit >= 0 else { return false }
        var normalized = changed
        normalized.modelIDs = normalized.modelIDs.filter { id in
            VehicleCatalog.entry(id: id).map { normalized.categories.contains($0.category) } ?? false
        }
        procurementInstructions[index] = normalized
        save()
        return true
    }

    @discardableResult
    func setProcurementInstructionStatus(_ instructionID: UUID, status: ProcurementInstructionStatus) -> Bool {
        guard let index = procurementInstructions.firstIndex(where: { $0.id == instructionID }) else { return false }
        if procurementInstructions[index].status == .completed, status != .completed { return false }
        procurementInstructions[index].status = status
        if status == .completed {
            cancelAutomaticReservations(instructionID: instructionID)
            procurementInstructions[index].reservedBudget = 0
            procurementInstructions[index].lastResult = "ユーザーが完了"
        }
        save()
        return true
    }

    @discardableResult
    func moveProcurementInstruction(_ instructionID: UUID, direction: Int) -> Bool {
        guard direction != 0,
              let instruction = procurementInstructions.first(where: { $0.id == instructionID }) else { return false }
        var ordered = procurementInstructions(for: instruction.storeID)
        guard let from = ordered.firstIndex(where: { $0.id == instructionID }) else { return false }
        let to = min(ordered.count - 1, max(0, from + (direction < 0 ? -1 : 1)))
        guard from != to else { return false }
        ordered.swapAt(from, to)
        for (priority, item) in ordered.enumerated() {
            if let index = procurementInstructions.firstIndex(where: { $0.id == item.id }) {
                procurementInstructions[index].priority = priority
            }
        }
        save()
        return true
    }

    func deleteProcurementInstruction(_ instructionID: UUID) {
        cancelAutomaticReservations(instructionID: instructionID)
        procurementInstructions.removeAll { $0.id == instructionID }
        save()
    }

    private func cancelAutomaticReservations(instructionID: UUID) {
        bidReservations.removeAll { $0.instructionID == instructionID }
        networkAuctionBidReservations.removeAll { $0.instructionID == instructionID }
    }

    func appraisalConfidence(
        for storeID: UUID,
        source: ProcurementSource = .storePurchase
    ) -> Int {
        guard let store = stores.first(where: { $0.id == storeID }) else { return 35 }
        guard let skill = (store.employees
            .filter { $0.assignment == .service }
            .map(\.serviceSkill)
            .max()) else { return 35 }
        let facilityBonus = store.facilities.contains(.serviceWorkshop)
            && [.storePurchase, .tradeIn].contains(source) ? 5 : 0
        return min(95, max(40, skill + facilityBonus))
    }

    func vehicleAssessment(
        source: ProcurementSource,
        condition: VehicleConditionProfile,
        fault: MechanicalFaultSeverity,
        actualRepairCost: Int,
        storeID: UUID,
        seed: Int,
        conditionVerified: Bool? = nil
    ) -> VehicleAssessment {
        if conditionVerified ?? source.isConditionVerified {
            return VehicleAssessment(
                source: source,
                isVerified: true,
                confidence: 100,
                condition: VehicleConditionEstimate(
                    exterior: condition.exterior...condition.exterior,
                    interior: condition.interior...condition.interior,
                    mechanical: condition.mechanical...condition.mechanical
                ),
                repairCostRange: actualRepairCost...actualRepairCost,
                detectedFault: fault
            )
        }
        let confidence = appraisalConfidence(for: storeID, source: source)
        let hasTechnician = hasServiceTechnician(storeID: storeID)
        let succeeded = marketRoll(seed: seed + 701) < Double(confidence) / 100
        let conditionRadius = max(2, Int(ceil(Double(100 - confidence) / 5)))
        func estimate(_ actual: Int, salt: Int) -> ClosedRange<Int> {
            let direction = marketRoll(seed: seed + salt) < 0.5 ? -1 : 1
            let miss = succeeded ? 0 : direction * max(2, conditionRadius / 2)
            let center = min(100, max(0, actual + miss))
            return max(0, center - conditionRadius)...min(100, center + conditionRadius)
        }
        let direction = marketRoll(seed: seed + 733) < 0.5 ? -1 : 1
        let repairRadius = max(2, Int(ceil(Double(max(6, actualRepairCost)) * Double(100 - confidence) / 90)))
        let repairMiss = succeeded ? 0 : direction * max(2, repairRadius / 2)
        let repairCenter = max(0, actualRepairCost + repairMiss)
        return VehicleAssessment(
            source: source,
            isVerified: false,
            confidence: confidence,
            condition: VehicleConditionEstimate(
                exterior: estimate(condition.exterior, salt: 709),
                interior: estimate(condition.interior, salt: 719),
                mechanical: hasTechnician ? estimate(condition.mechanical, salt: 727) : nil
            ),
            repairCostRange: max(0, repairCenter - repairRadius)...max(0, repairCenter + repairRadius),
            detectedFault: hasTechnician && succeeded ? fault : nil
        )
    }

    func purchaseAssessment(for item: PurchaseCase) -> VehicleAssessment {
        let restoration = restorationQuote(
            category: item.category,
            fault: item.fault,
            condition: item.condition,
            storeID: item.storeID
        )
        return vehicleAssessment(
            source: .storePurchase,
            condition: item.condition,
            fault: item.fault,
            actualRepairCost: restoration.finalCost,
            storeID: item.storeID,
            seed: item.modelYear * 101 + item.mileage / 100 + categoryIndex(item.category)
        )
    }

    func faultDetectionPercent(for storeID: UUID) -> Int {
        appraisalConfidence(for: storeID, source: .storePurchase)
    }

    func purchaseRepairCost(for item: PurchaseCase) -> Int {
        restorationQuote(
            category: item.category,
            fault: item.fault,
            condition: item.condition,
            storeID: item.storeID
        ).finalCost
    }

    /// 推奨改造をしたときの試算。査定で見つけた故障の修理費は入れ、まだ分からない故障は入れない。
    /// 仕入れた後の工房の数字とは、見つかっていなかった故障の分だけ違うことがある。
    func purchaseProjectPreview(for item: PurchaseCase) -> WorkshopProjectPreview? {
        guard let project = item.suggestedProjectKind,
              var store = stores.first(where: { $0.id == item.storeID }) else { return nil }
        // 値下げ方針は織り込み、高値設定の上乗せ分は仕入れの原資にしない。
        store.priceIndex = min(1, store.priceIndex)
        let vehicle = InventoryBatch(
            modelID: item.modelID, category: item.category, count: 1, averageCost: item.askingPrice,
            modelYear: item.modelYear, mileage: item.mileage, acquiredTurn: turn,
            vehicleIssue: item.revealedIssue.map { VehicleIssueRecord(kind: $0, status: .disclosed) },
            condition: item.condition, fault: purchaseAssessment(for: item).detectedFault ?? .none, faultRevealed: item.faultRevealed
        )
        return workshopProjectPreview(for: vehicle, in: store, kind: project)
    }

    func purchaseExpectedSale(for item: PurchaseCase) -> Int {
        purchaseProjectPreview(for: item)?.projectedSalePrice ?? item.expectedSaleAfterAppraisal
    }

    func purchaseExpectedGrossProfit(for item: PurchaseCase) -> Int {
        if let preview = purchaseProjectPreview(for: item) {
            // 仕入れてすぐ改造に入るので、店頭向けの修繕費はかからない。
            return (preview.projectedSalePrice - item.askingPrice - preview.cost) * item.lotCount
        }
        // 値下げ方針は織り込み、高値設定の上乗せ分は仕入れの原資にしない。
        let priceIndex = stores.first(where: { $0.id == item.storeID })?.priceIndex ?? 1
        let retail = Int(Double(item.expectedSaleAfterAppraisal) * min(1, priceIndex))
        return (retail - item.askingPrice - purchaseAssessment(for: item).repairCostRange.upperBound) * item.lotCount
    }

    func purchaseNegotiationPreview(_ caseID: UUID, offerPercent: Int) -> (price: Int, closeChance: Double)? {
        guard let item = purchaseCases.first(where: { $0.id == caseID }) else { return nil }
        return purchaseOffer(for: item, percent: offerPercent)
    }

    private func purchaseOffer(
        for item: PurchaseCase, percent: Int, handler: StoreEmployee? = nil
    ) -> (price: Int, closeChance: Double) {
        let offered = item.askingPrice * min(100, max(GameTuning.StaffBuying.minimumOfferPercent, percent)) / 100
        let discount = Double(item.askingPrice - offered) / Double(max(1, item.askingPrice))
        let expertise = stores.first(where: { $0.id == item.storeID }).map {
            effectiveCategoryExpertise(for: $0, category: item.category) * 0.0005
                + effectiveSourceExpertise(for: $0, source: .storePurchase) * 0.0003
        } ?? 0
        let negotiation = handler.map(employeeProcurementCloseAdjustment) ?? 0
        let retryPenalty = Double(item.negotiations) * GameTuning.StaffBuying.sellerAcceptLossPerRetry
        let rivalGap = item.competitorOffer.map {
            Double($0.price - offered) / Double(max(1, $0.price))
        } ?? 0
        // 競合より安い提示や安値交渉には、ベテランでも覆せない限界がある。
        let rivalFactor = min(
            GameTuning.StaffBuying.sellerAcceptRivalFactor.maximum,
            max(GameTuning.StaffBuying.sellerAcceptRivalFactor.minimum, 1 - rivalGap * GameTuning.StaffBuying.sellerAcceptLossPerRivalGap)
        )
        let confidence = min(
            GameTuning.StaffBuying.sellerAcceptMaximumChance,
            max(0, GameTuning.StaffBuying.sellerAcceptBaseChance + expertise + negotiation - retryPenalty)
        )
        let chance = confidence * max(0.10, 1 - discount * GameTuning.StaffBuying.sellerAcceptLossPerDiscount) * rivalFactor
        return (offered, min(GameTuning.StaffBuying.sellerAcceptMaximumChance, chance))
    }

    func procurementAppraisalAdvice(for caseID: UUID) -> String? {
        guard let item = purchaseCases.first(where: { $0.id == caseID }),
              stores.contains(where: { $0.id == item.storeID }) else { return nil }
        switch storePurchaseDecision(for: item) {
        case .acceptableAtAsking:
            return "査定担当：顧客の希望額でも十分採算が取れる見込みです"
        case .counteroffer(let price, let percent, _):
            return "査定担当：採算性を考えると顧客の希望額は厳しいため、希望額から\(100 - percent)%下げた\(price.currency)であれば採算が取れる見込みです"
        case .decline:
            return "査定担当：今の品ぞろえや値引き後の採算を考えると、今回は見送りを勧めます"
        }
    }

    /// 改装を前提にした車を、もう1件増やしてよいか。改装した車も改装中の車もたまっておらず、同じ車が売れ残っていないこと。
    /// こうした車は買った時点で改装を始めるので、普通の在庫は数えない。
    private func hasRoomForProject(_ item: PurchaseCase, at store: Store) -> Bool {
        let projectCars = store.inventory.filter {
            $0.isRareClassic || $0.productState.purpose != nil || $0.dispositionPlan.plannedProject != nil
                || $0.workshopProject.map { ![.basicService, .repair].contains($0.kind) } == true
        }
        return projectCars.reduce(0) { $0 + $1.count } + item.lotCount <= GameTuning.Specialty.projectStockLimit
            && !store.inventory.contains {
                $0.modelID == item.modelID && inventoryAgeWeeks(for: $0) >= GameTuning.StaffBuying.similarStockAgedWeeks
            }
    }

    func storePurchaseDecision(for item: PurchaseCase) -> StorePurchaseDecision {
        guard let store = stores.first(where: { $0.id == item.storeID }),
              store.storePurchasePolicy.matches(category: item.category, modelID: item.modelID) else {
            return .decline
        }
        let expected = purchaseExpectedGrossProfit(for: item) / max(1, item.lotCount)
        let policy = store.storePurchasePolicy
        guard item.suggestedProjectKind == nil else {
            guard hasRoomForProject(item, at: store) else { return .decline }
            return purchaseDecision(item: item, expectedAtAsking: expected, minimum: policy.minimumGrossProfit)
        }
        // 仕上げを前提としない店頭の提案では値引き余地を確保し、資金の偏りも避ける。
        let comparable = store.inventory.filter { $0.category == item.category }
        guard !comparable.contains(where: { 
            $0.modelID == item.modelID && inventoryAgeWeeks(for: $0) >= GameTuning.StaffBuying.similarStockAgedWeeks
        }),
              comparable.reduce(0, { $0 + $1.count }) + item.lotCount <= max(3, store.type.capacity / 5) else { return .decline }
        let market = item.asIsExpectedSalePrice
        let room = market * (comparable.isEmpty
            ? GameTuning.StaffBuying.storePurchaseMarginPercent.withoutSimilarStock : GameTuning.StaffBuying.storePurchaseMarginPercent.withSimilarStock) / 100
        return purchaseDecision(item: item, expectedAtAsking: min(expected, market - item.askingPrice),
                                minimum: max(policy.minimumGrossProfit, room))
    }

    private func purchaseDecision(item: PurchaseCase, expectedAtAsking: Int, minimum: Int) -> StorePurchaseDecision {
        if expectedAtAsking >= minimum {
            return .acceptableAtAsking(price: item.askingPrice, expectedGrossProfit: expectedAtAsking)
        }
        let maximumOffer = item.askingPrice + expectedAtAsking - minimum
        guard maximumOffer > 0 else { return .decline }
        let percent = min(99, maximumOffer * 100 / max(1, item.askingPrice))
        guard percent >= GameTuning.StaffBuying.minimumOfferPercent else { return .decline }
        let price = item.askingPrice * percent / 100
        let expectedGrossProfit = expectedAtAsking + item.askingPrice - price
        return .counteroffer(price: price, percent: percent, expectedGrossProfit: expectedGrossProfit)
    }

    func canNegotiatePurchaseCase(_ caseID: UUID) -> Bool {
        guard let item = purchaseCases.first(where: { $0.id == caseID }),
              stores.contains(where: { $0.id == item.storeID }) else { return false }
        return ownerRemainingWorkEffort >= transactionWorkEffort(for: item.category)
    }

    @discardableResult
    func negotiatePurchaseCase(_ caseID: UUID, offerPercent: Int, tradeIn: Bool = false) -> PurchaseNegotiationOutcome {
        guard let caseIndex = purchaseCases.firstIndex(where: { $0.id == caseID }),
              let storeIndex = stores.firstIndex(where: { $0.id == purchaseCases[caseIndex].storeID }),
              let preview = purchaseNegotiationPreview(caseID, offerPercent: offerPercent) else { return .unavailable }
        let item = purchaseCases[caseIndex]
        let total = preview.price * item.lotCount
        guard cash >= total,
              stores[storeIndex].inventoryCount + incomingCount(for: item.storeID) + item.lotCount <= stores[storeIndex].type.capacity,
              ownerRemainingWorkEffort >= transactionWorkEffort(for: item.category),
              consumeOwnerWorkEffort(transactionWorkEffort(for: item.category)) else { return .unavailable }

        stores[storeIndex].pendingPurchaseNegotiations = stores[storeIndex].purchaseNegotiationsThisWeek + 1

        let seed = turn * 83 + item.modelYear * 7 + item.mileage / 1_000 + preview.price * 13 + stores[storeIndex].purchaseNegotiationsThisWeek * 37
        guard marketRoll(seed: seed) < preview.closeChance else {
            let nextAttempt = item.negotiations + 1
            let walkedAway = nextAttempt >= 2 || offerPercent <= 88
            recordSellerReview(item: item, offerPercent: min(100, max(85, offerPercent)), succeeded: false, serviceScore: walkedAway ? 48 : 58)
            if walkedAway {
                competitorAcquiresPurchaseCase(item)
                purchaseCases.remove(at: caseIndex)
            }
            else { purchaseCases[caseIndex].negotiationAttempts = nextAttempt }
            save()
            return .rejected(walkedAway: walkedAway)
        }

        cash -= total
        stores[storeIndex].inventory.append(InventoryBatch(
            modelID: item.modelID,
            category: item.category,
            count: item.lotCount,
            averageCost: preview.price,
            quality: item.condition.quality,
            modelYear: item.modelYear,
            mileage: item.mileage,
            acquiredTurn: turn,
            vehicleIssue: item.hiddenIssue.map {
                VehicleIssueRecord(kind: $0, status: item.issueRevealed ? .disclosed : .hidden)
            },
            condition: item.condition,
            fault: item.fault,
            faultRevealed: item.faultRevealed
        ))
        let source: ProcurementSource = tradeIn ? .tradeIn : .storePurchase
        recordVehicleAcquisition(
            storeID: item.storeID, source: source, modelID: item.modelID,
            category: item.category, count: item.lotCount,
            unitCost: preview.price, cashImpact: total,
            modelYear: item.modelYear, mileage: item.mileage,
            quality: item.condition.quality,
            arrivalTurn: nil,
            dispositionPlan: item.suggestedProjectKind.map { .customization(kind: $0, grade: nil) } ?? .retail,
            fault: item.fault
        )
        simulationTransactionHandler?(SimulationVehicleTransaction(
            turn: turn,
            kind: .acquired,
            storeID: item.storeID,
            source: source,
            category: item.category,
            count: item.lotCount,
            revenue: 0,
            cost: total,
            purchaseOrigin: item.origin
        ))
        let purpose = stores[storeIndex].marketPolicy.targetPurpose
        stores[storeIndex].expertise.add(category: item.category, purpose: purpose, source: source, points: 1)
        companyExpertise.add(category: item.category, purpose: purpose, source: source, points: 1)
        if let suggested = item.suggestedProjectKind,
           let inventoryID = stores[storeIndex].inventory.last?.id {
            _ = startWorkshopProject(
                storeID: item.storeID,
                inventoryID: inventoryID,
                kind: suggested,
                fulfillment: .automatic
            )
        }
        recordSellerReview(item: item, offerPercent: min(100, max(85, offerPercent)), succeeded: true, serviceScore: tradeIn ? 90 : 84)
        purchaseCases.remove(at: caseIndex)
        recalculateAssets()
        save()
        return .purchased(price: preview.price * item.lotCount)
    }

    @discardableResult
    func acceptPurchaseCase(_ caseID: UUID, negotiated: Bool = false, tradeIn: Bool = false) -> Bool {
        if case .purchased = negotiatePurchaseCase(caseID, offerPercent: negotiated ? 88 : 100, tradeIn: tradeIn) {
            return true
        }
        return false
    }

    func declinePurchaseCase(_ caseID: UUID) {
        if let item = purchaseCases.first(where: { $0.id == caseID }) {
            recordSellerReview(item: item, offerPercent: nil, succeeded: false, serviceScore: 42, declinedByStore: true)
            competitorAcquiresPurchaseCase(item)
        }
        purchaseCases.removeAll { $0.id == caseID }
        save()
    }

    func competitorAcquiresPurchaseCase(_ item: PurchaseCase) {
        guard let offer = item.competitorOffer,
              let competitorIndex = competitors.firstIndex(where: { $0.id == offer.competitorID }),
              let district = stores.first(where: { $0.id == item.storeID }).flatMap({ plot(id: $0.plotID)?.district }),
              let branch = competitorPurchaseBranch(
                  of: competitors[competitorIndex], lotCount: item.lotCount, condition: item.condition,
                  district: district, unitPrice: { _ in offer.price }
              ) else { return }
        competitors[competitorIndex].cash -= offer.price * item.lotCount
        addCompetitorInventory(
            competitorIndex: competitorIndex, branchIndex: branch.index,
            category: item.category, purpose: offer.purpose, count: item.lotCount,
            unitCost: offer.price, quality: item.condition.quality, productState: .stock
        )
        competitors[competitorIndex].expertise.add(category: item.category, purpose: offer.purpose, source: .storePurchase, points: 1)
        refreshCompetitorPurchaseOffers()
    }

    func procurementLotSize(for store: Store, category: VehicleCategory, seed: Int) -> Int {
        let isCorporateFleet = store.marketPolicy.targetPurpose == .corporate
            && store.facilities.contains(.corporateDesk)
            && [.kei, .compact, .sedan, .minivan, .pickup].contains(category)
        return isCorporateFleet ? 2 + abs(seed % 3) : 1
    }

    private enum AutomaticProcurementCandidateKind {
        case storePurchase(caseID: UUID, offerPercent: Int)
        case auction(listingID: UUID, maxPrice: Int)
        case networkAuction(listingID: UUID, maxPrice: Int)
    }

    private struct AutomaticProcurementCandidate {
        let kind: AutomaticProcurementCandidateKind
        let source: ProcurementSource
        let category: VehicleCategory
        let vehicleName: String
        let acquisitionCost: Int
        let predictedUnitGrossProfit: Int
        let successProbability: Double
        let stockWeight: Double
        /// 採用した提案の台数に、まだ届いていない車種。ほかの車より先に買う。
        let isOrdered: Bool

        var expectedGrossProfit: Double {
            Double(predictedUnitGrossProfit) * successProbability * stockWeight
        }

        var workEffort: Int { category.transactionWorkEffort }
    }

    func recordProcurementActivity(
        instructionID: UUID,
        source: ProcurementSource?,
        acquiredCount: Int = 0,
        spent: Int = 0,
        reserved: Int = 0,
        result: String? = nil
    ) {
        let key = ProcurementActivityKey(instructionID: instructionID, source: source)
        var activity = procurementWeekActivities[key] ?? ProcurementWeekActivity()
        activity.acquiredCount += acquiredCount
        activity.spent += spent
        activity.reserved += reserved
        if let result, !activity.results.contains(result) {
            activity.results.append(result)
        }
        procurementWeekActivities[key] = activity
    }

    func procurementReportLines() -> [ProcurementReportLine] {
        procurementWeekActivities.compactMap { key, activity in
            guard let instruction = procurementInstructions.first(where: { $0.id == key.instructionID }) else {
                return nil
            }
            return ProcurementReportLine(
                instructionID: instruction.id,
                storeID: instruction.storeID,
                instructionName: instruction.targetName,
                source: key.source,
                acquiredCount: activity.acquiredCount,
                spent: activity.spent,
                reserved: activity.reserved,
                result: activity.results.isEmpty ? "処理済み" : activity.results.joined(separator: "、")
            )
        }
        .sorted { lhs, rhs in
            let leftPriority = procurementInstructions.first(where: { $0.id == lhs.instructionID })?.priority ?? .max
            let rightPriority = procurementInstructions.first(where: { $0.id == rhs.instructionID })?.priority ?? .max
            if leftPriority != rightPriority { return leftPriority < rightPriority }
            return (lhs.source?.name ?? "") < (rhs.source?.name ?? "")
        }
    }

    func beginProcurementWeek() {
        for index in procurementInstructions.indices {
            procurementInstructions[index].spentBudget = 0
        }
        for index in stores.indices {
            stores[index].storePurchasePolicy.spentBudget = 0
        }
    }

    func procurementDiscoveryRate(for handler: StoreEmployee) -> Double {
        interpolatedEmployeeEffect(score: handler.procurementComposite, low: GameTuning.StaffBuying.discoveryRate.low, high: GameTuning.StaffBuying.discoveryRate.high)
    }

    // 仕入担当は売れ値の読みの不確かさを買値から差し引く。機関査定は整備担当の領域。
    func procurementReserveRate(for handler: StoreEmployee) -> Double {
        interpolatedEmployeeEffect(score: handler.procurementComposite, low: GameTuning.StaffBuying.priceReserveRate.low, high: GameTuning.StaffBuying.priceReserveRate.high)
    }

    private func predictedSourcingRetail(
        storeID: UUID,
        modelID: String,
        category: VehicleCategory,
        modelYear: Int,
        mileage: Int,
        condition: VehicleConditionProfile
    ) -> Int {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return 0 }
        // 最低粗利は「仕入れ後にそのまま店頭へ出した場合」の価格を基準にする。
        // 修理後の状態や誤差を含む市場予測を使うと、高額車ほど上振れ額が大きくなり、
        // 実際の店頭価格を超える入札上限を許してしまう。
        let targetCondition = condition.restoredForRetail
        let retail = vehicleRetailValue(
            modelID: modelID,
            category: category,
            modelYear: modelYear,
            mileage: mileage,
            quality: targetCondition.quality,
            in: plot.district
        )
        return max(
            25,
            Int(
                Double(retail)
                    * min(1, store.priceIndex)
                    * competitivePriceFactor(in: plot.district)
            )
        )
    }

    // 会場・ネットの入札は落札前でも上限額を確保する。入庫待ちの車はすでに決済済み。
    var procurementOperatingReserve: Int {
        let monthlyOverhead = stores.filter(\.isOperational).reduce(0) { subtotal, store in
            let rent = monthlyRent(for: store)
            let fixed = Double(store.overheadMonthlyCost)
                * economicCostMultipliers.storeOverhead
            return subtotal + Int(fixed.rounded(.up)) + rent + store.advertising + monthlyPersonnelCost(for: store)
        }
        return (monthlyOverhead + monthlyInterest(on: debt)) * GameTuning.StaffBuying.operatingReserveWeeks / 4
    }

    var automaticProcurementFunds: Int {
        let venue = bidReservations.reduce(0) { $0 + $1.committedCost }
        let online = networkAuctionBidReservations.reduce(0) { $0 + $1.committedCost }
        let corporate = corporateOpportunities.reduce(0) { subtotal, bid in
            guard !bid.resolved, bid.kind == .fleetDisposal, bid.playerStoreID != nil,
                  let price = bid.playerUnitPrice else { return subtotal }
            return subtotal + price * bid.count
        }
        return max(0, cash - procurementOperatingReserve - venue - online - corporate)
    }

    private struct BuyingPlan {
        var stock: [VehicleCategory: Int] = [:]
        var aging: Set<VehicleCategory> = []
        var budgets: [VehicleCategory: [Int]] = [:]
        let skill: Double
        let funds: Int
        /// 看板の車種と、1車種あたりにそろえる台数。総合の店は空。
        var signboard: Set<VehicleCategory> = []
        var signboardTarget = 0
        /// 社長が採用した提案で、決めた台数までそろえる車種。
        var orders: [VehicleCategory: Int] = [:]

        var hasOpenOrders: Bool { orders.keys.contains(where: isShort) }

        func isShort(_ category: VehicleCategory) -> Bool {
            orders[category].map { stock[category, default: 0] < $0 } ?? false
        }

        /// 1台に残す粗利。提案でそろえる車種は、安い車でも買えるように、売値に対する割合まで下げる。
        func minimumGross(_ standard: Int, category: VehicleCategory, retail: Int) -> Int {
            isShort(category) ? min(standard, retail * GameTuning.Proposals.orderMarginPercent / 100) : standard
        }

        func weight(category: VehicleCategory, retail: Int, cost: Int, units: Int = 1) -> Double {
            let held = stock[category, default: 0]
            let offers = budgets[category, default: []]
            let prospects = offers.filter { $0 * 110 / 100 >= retail }.count
            if signboard.contains(category) || orders[category] != nil {
                let goal = max(orders[category] ?? 0, signboard.contains(category) ? signboardTarget : 0)
                return plannedWeight(goal: goal, held: held, units: units, prospects: prospects, cost: cost, isAging: aging.contains(category))
            }
            let base = signboard.isEmpty ? GameTuning.StaffBuying.baseStockPerCategory : GameTuning.StaffBuying.otherStockPerCategory
            let target = base + min(GameTuning.StaffBuying.maximumExtraStockPerCategory, prospects)
            if held + units > target || (aging.contains(category) && held >= max(1, prospects)) { return 0 }
            // 高額車の額面粗利だけでなく、資金効率と見込み客の数を重視する。
            let turnover = 1 + Double(min(2, prospects)) * 0.55 - Double(held) * 0.18
            let affordable = min(1, GameTuning.StaffBuying.affordableUnitCost / Double(max(1, cost)))
            let fit = max(0.1, turnover) * affordable * (prospects == 0 ? 0.68 : 1)
            return ((1 - skill) * 0.4 + skill * fit) * (signboard.isEmpty ? 1 : GameTuning.StaffBuying.otherStockWeight)
        }

        /// 看板の車と、採用した提案の車は、今週の見込み客がいなくても、決めた台数まで先にそろえる。
        private func plannedWeight(goal: Int, held: Int, units: Int, prospects: Int, cost: Int, isAging: Bool) -> Double {
            let target = max(goal, min(prospects, GameTuning.StaffBuying.signboardStock))
            if held + units > target || (isAging && held >= max(target / 2, prospects)) { return 0 }
            let turnover = 1.3 + Double(min(2, prospects)) * 0.35 - 0.6 * Double(held) / Double(max(1, target))
            let affordable = min(1, GameTuning.StaffBuying.affordableUnitCost / Double(max(1, cost)))
            return (1 - skill) * 0.4 + skill * turnover * affordable
        }
    }

    private func buyingPlan(for store: Store, handler: StoreEmployee) -> BuyingPlan {
        var plan = BuyingPlan(
            skill: interpolatedEmployeeEffect(score: handler.procurementComposite, low: GameTuning.StaffBuying.stockJudgement.low, high: GameTuning.StaffBuying.stockJudgement.high),
            funds: automaticProcurementFunds,
            signboard: store.marketPolicy.priorityCategories,
            orders: stockOrders(at: store.id)
        )
        if !plan.signboard.isEmpty {
            let stock = min(Double(GameTuning.StaffBuying.signboardStock), Double(store.type.capacity) * GameTuning.StaffBuying.signboardCapacityShare)
            plan.signboardTarget = Int((stock / Double(plan.signboard.count)).rounded(.up))
        }
        for unit in store.inventory {
            plan.stock[unit.category, default: 0] += unit.count
            if inventoryAgeWeeks(for: unit) >= 12 { plan.aging.insert(unit.category) }
        }
        for shipment in inboundShipments where shipment.storeID == store.id {
            plan.stock[shipment.category, default: 0] += shipment.count
        }
        for bid in bidReservations where bid.storeID == store.id {
            if let listing = auctionListings.first(where: { $0.id == bid.listingID }) {
                plan.stock[listing.category, default: 0] += 1
            }
        }
        for bid in networkAuctionBidReservations where bid.storeID == store.id {
            if let listing = networkAuctionListings.first(where: { $0.id == bid.listingID }) {
                plan.stock[listing.category, default: 0] += 1
            }
        }
        for lead in buyerLeads where lead.storeID == store.id {
            if let category = lead.desiredCategory {
                plan.budgets[category, default: []].append(lead.budget)
            }
        }
        return plan
    }

    // Scoped to one handler's uninterrupted procurement pass. Settlement
    // and changes to rivals happen after the pass. Budgets stay live.
    private struct ProcurementEstimates {
        var venue: [UUID: BidEstimate] = [:]
        var online: [UUID: BidEstimate] = [:]
    }

    private func automaticProcurementCandidate(
        for instruction: ProcurementInstruction,
        estimates: inout ProcurementEstimates,
        plan: BuyingPlan,
        handler: StoreEmployee,
        storeIndex: Int,
        maximumWorkEffort: Int = .max
    ) -> AutomaticProcurementCandidate? {
        let store = stores[storeIndex]
        let storeID = store.id
        guard instruction.remainingBudget > 0 else { return nil }
        let freeCapacity = store.type.capacity
            - store.inventoryCount
            - incomingCount(for: storeID)
            - bidReservations.filter { $0.storeID == storeID }.count
            - networkAuctionBidReservations.filter { $0.storeID == storeID }.count
        guard freeCapacity > 0 else { return nil }
        let visibility = procurementDiscoveryRate(for: handler)
        let reserveRate = procurementReserveRate(for: handler)
        let bidPercentile = interpolatedEmployeeEffect(score: handler.procurementComposite, low: GameTuning.StaffBuying.bidPercentile.low, high: GameTuning.StaffBuying.bidPercentile.high)
        let competitionSamples = handler.procurementComposite >= 85
            ? 12
            : handler.procurementComposite >= 60 ? 8 : 4
        var candidates: [AutomaticProcurementCandidate] = []
        let spendingLimit = min(instruction.remainingBudget, plan.funds)
        guard spendingLimit > 0 else { return nil }
        let venueBids = Set(bidReservations.map(\.listingID))
        let onlineBids = Set(networkAuctionBidReservations.map(\.listingID))

        // 予算いっぱいに入札せず、担当者が読んだ競合の応札水準まで追う。
        func bidLimit(category: VehicleCategory, retail: Int, fixed: Int, repair: Int) -> Int {
            let cautiousRetail = Int((Double(retail) * (1 - reserveRate)).rounded(.down))
            return min(spendingLimit, cautiousRetail - repair - plan.minimumGross(instruction.minimumGrossProfit, category: category, retail: retail)) - fixed
        }

        func bidPrice(limit: Int, estimate: BidEstimate) -> Int {
            let thresholds = estimate.thresholds.sorted()
            let index = Int(Double(thresholds.count - 1) * bidPercentile)
            return min(limit, thresholds[index] + 1)
        }

        let avoidsFaults = avoidsFaultyVehicles(at: store)
        for listing in auctionListings where !venueBids.contains(listing.id) {
            guard !avoidsFaults || listing.fault == .none, instruction.matches(category: listing.category, modelID: listing.modelID),
                  transactionWorkEffort(for: listing.category) <= maximumWorkEffort else { continue }
            let seed = listing.modelYear * 19 + listing.mileage / 500 + categoryIndex(listing.category) * 43
            guard marketRoll(seed: seed + store.plotID * 113 + turn * 307) < visibility else { continue }
            let fixed = listing.lane.fee + listing.lane.shippingCost
            let predictedRetail = predictedSourcingRetail(
                storeID: storeID,
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                condition: listing.condition
            )
            let repair = estimatedSourcingRepairCost(
                category: listing.category,
                fault: listing.fault,
                condition: listing.condition,
                storeID: storeID
            )
            let limit = bidLimit(category: listing.category, retail: predictedRetail, fixed: fixed, repair: repair)
            guard limit >= listing.reservePrice else { continue }
            let weight = plan.weight(category: listing.category, retail: predictedRetail, cost: listing.reservePrice + fixed)
            guard weight > 0 else { continue }
            let estimate = estimates.venue[listing.id]
                ?? auctionBidEstimate(for: listing, sampleCount: competitionSamples)
            estimates.venue[listing.id] = estimate
            let maxPrice = bidPrice(limit: limit, estimate: estimate)
            let committed = maxPrice + fixed
            let successProbability = estimate.chance(at: maxPrice)
            guard successProbability >= GameTuning.StaffBuying.minimumBidSuccessChance else { continue }
            candidates.append(AutomaticProcurementCandidate(
                kind: .auction(listingID: listing.id, maxPrice: maxPrice),
                source: .auction,
                category: listing.category,
                vehicleName: listing.vehicleName,
                acquisitionCost: committed,
                predictedUnitGrossProfit: predictedRetail - committed - repair,
                successProbability: successProbability,
                stockWeight: weight,
                isOrdered: plan.isShort(listing.category)
            ))
        }

        for listing in networkAuctionListings where !onlineBids.contains(listing.id) {
            guard instruction.matches(category: listing.category, modelID: listing.modelID),
                  transactionWorkEffort(for: listing.category) <= maximumWorkEffort else { continue }
            let seed = listing.modelYear * 17 + listing.mileage / 500 + categoryIndex(listing.category) * 61
            guard marketRoll(seed: seed + store.plotID * 127 + turn * 313) < visibility else { continue }
            let assessment = networkAuctionAssessment(for: listing, storeID: storeID)
            guard !avoidsFaults || assessment.detectedFault.map({ $0 == MechanicalFaultSeverity.none }) ?? true else { continue }
            let assessedCondition = assessment.condition.estimatedProfile
            let fixed = listing.fee + listing.shippingCost
            let predictedRetail = predictedSourcingRetail(
                storeID: storeID,
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                condition: assessedCondition
            )
            let repair = assessment.repairCostRange.upperBound
            let limit = bidLimit(category: listing.category, retail: predictedRetail, fixed: fixed, repair: repair)
            guard limit >= listing.reservePrice else { continue }
            let weight = plan.weight(category: listing.category, retail: predictedRetail, cost: listing.reservePrice + fixed)
            guard weight > 0 else { continue }
            let estimate = estimates.online[listing.id]
                ?? networkAuctionBidEstimate(for: listing, sampleCount: competitionSamples)
            estimates.online[listing.id] = estimate
            let maxPrice = bidPrice(limit: limit, estimate: estimate)
            let committed = maxPrice + fixed
            let successProbability = estimate.chance(at: maxPrice)
            guard successProbability >= GameTuning.StaffBuying.minimumBidSuccessChance else { continue }
            candidates.append(AutomaticProcurementCandidate(
                kind: .networkAuction(listingID: listing.id, maxPrice: maxPrice),
                source: .networkAuction,
                category: listing.category,
                vehicleName: listing.vehicleName,
                acquisitionCost: committed,
                predictedUnitGrossProfit: predictedRetail - committed - repair,
                successProbability: successProbability,
                stockWeight: weight,
                isOrdered: plan.isShort(listing.category)
            ))
        }

        return candidates.max {
            if $0.isOrdered != $1.isOrdered { return $1.isOrdered }
            if $0.expectedGrossProfit != $1.expectedGrossProfit {
                return $0.expectedGrossProfit < $1.expectedGrossProfit
            }
            return $0.acquisitionCost > $1.acquisitionCost
        }
    }

    private func automaticStorePurchaseCandidate(
        plan: BuyingPlan,
        handler: StoreEmployee,
        storeIndex: Int,
        maximumWorkEffort: Int = .max
    ) -> AutomaticProcurementCandidate? {
        let store = stores[storeIndex]
        let policy = store.storePurchasePolicy
        guard policy.remainingBudget > 0 else { return nil }
        let freeCapacity = store.type.capacity - store.inventoryCount - incomingCount(for: store.id)
            - bidReservations.filter { $0.storeID == store.id }.count
            - networkAuctionBidReservations.filter { $0.storeID == store.id }.count
        let availableCash = plan.funds
        guard freeCapacity > 0, availableCash > 0 else { return nil }
        let visibility = procurementDiscoveryRate(for: handler)
        let reserveRate = procurementReserveRate(for: handler)
        let avoidsFaults = avoidsFaultyVehicles(at: store)
        return purchaseCases.compactMap { item -> AutomaticProcurementCandidate? in
            guard item.storeID == store.id,
                  !(avoidsFaults && item.faultRevealed && item.fault != .none),
                  item.suggestedProjectKind == nil || hasRoomForProject(item, at: store),
                  item.lotCount <= freeCapacity,
                  transactionWorkEffort(for: item.category) <= maximumWorkEffort,
                  policy.matches(category: item.category, modelID: item.modelID) else { return nil }
            let seed = turn * 263 + item.modelYear * 7 + item.mileage / 500 + store.plotID * 109
            guard marketRoll(seed: seed) < visibility else { return nil }
            let expected = purchaseExpectedGrossProfit(for: item) / max(1, item.lotCount)
            let reserve = Int((Double(purchaseExpectedSale(for: item)) * reserveRate).rounded())
            let decision = purchaseDecision(
                item: item, expectedAtAsking: expected - reserve,
                minimum: plan.minimumGross(policy.minimumGrossProfit, category: item.category, retail: purchaseExpectedSale(for: item))
            )
            guard let percent = decision.recommendedOfferPercent else { return nil }
            let preview = purchaseOffer(for: item, percent: percent, handler: handler)
            let cost = preview.price * item.lotCount
            guard cost <= min(policy.remainingBudget, availableCash) else { return nil }
            let weight = plan.weight(category: item.category, retail: purchaseExpectedSale(for: item),
                                     cost: cost, units: item.lotCount)
            guard weight > 0 else { return nil }
            return AutomaticProcurementCandidate(
                kind: .storePurchase(caseID: item.id, offerPercent: percent),
                source: .storePurchase,
                category: item.category,
                vehicleName: item.vehicleName,
                acquisitionCost: cost,
                predictedUnitGrossProfit: expected - reserve + item.askingPrice - preview.price,
                successProbability: preview.closeChance,
                stockWeight: weight,
                isOrdered: plan.isShort(item.category)
            )
        }.max {
            if $0.isOrdered != $1.isOrdered { return $1.isOrdered }
            return $0.expectedGrossProfit < $1.expectedGrossProfit
        }
    }

    @discardableResult
    private func executeAutomaticStorePurchase(
        _ candidate: AutomaticProcurementCandidate,
        handler: StoreEmployee,
        storeIndex: Int,
        notes: inout [String]
    ) -> Bool {
        guard case .storePurchase(let caseID, let offerPercent) = candidate.kind,
              let caseIndex = purchaseCases.firstIndex(where: { $0.id == caseID }) else { return false }
        let item = purchaseCases[caseIndex]
        let preview = purchaseOffer(for: item, percent: offerPercent, handler: handler)
        let total = preview.price * item.lotCount
        guard total <= stores[storeIndex].storePurchasePolicy.remainingBudget,
              cash >= total,
              stores[storeIndex].inventoryCount + incomingCount(for: item.storeID) + item.lotCount <= stores[storeIndex].type.capacity else { return false }
        let seed = turn * 263 + item.modelYear * 7 + item.mileage / 500 + preview.price * 29 + 907
        let succeeded = marketRoll(seed: seed) < preview.closeChance
        updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) { $0.handled += 1 }
        awardEmployeeExperience(employeeID: handler.id, storeIndex: storeIndex, focus: .procurement, successful: succeeded)
        recordSellerReview(
            item: item,
            offerPercent: offerPercent,
            succeeded: succeeded,
            serviceScore: (succeeded ? 68 : 50) + Int((handler.procurementComposite * 0.20).rounded())
        )
        if succeeded {
            let dispositionPlan = item.suggestedProjectKind
                .map { InventoryDispositionPlan.customization(kind: $0, grade: nil) } ?? .retail
            cash -= total
            stores[storeIndex].storePurchasePolicy.spentBudget += total
            stores[storeIndex].inventory.append(InventoryBatch(
                modelID: item.modelID,
                category: item.category,
                count: item.lotCount,
                averageCost: preview.price,
                quality: item.condition.quality,
                modelYear: item.modelYear,
                mileage: item.mileage,
                acquiredTurn: turn,
                vehicleIssue: item.hiddenIssue.map {
                    VehicleIssueRecord(kind: $0, status: item.issueRevealed ? .disclosed : .hidden)
                },
                condition: item.condition,
                fault: item.fault,
                faultRevealed: item.faultRevealed,
                dispositionPlan: dispositionPlan
            ))
            recordVehicleAcquisition(
                storeID: item.storeID, source: .storePurchase, modelID: item.modelID,
                category: item.category, count: item.lotCount, unitCost: preview.price,
                cashImpact: total, modelYear: item.modelYear, mileage: item.mileage,
                quality: item.condition.quality, arrivalTurn: nil,
                dispositionPlan: dispositionPlan, fault: item.fault
            )
            if let suggested = item.suggestedProjectKind,
               let inventoryID = stores[storeIndex].inventory.last?.id {
                _ = startWorkshopProject(
                    storeID: item.storeID,
                    inventoryID: inventoryID,
                    kind: suggested,
                    fulfillment: .automatic
                )
            }
            simulationTransactionHandler?(SimulationVehicleTransaction(
                turn: turn, kind: .acquired, storeID: item.storeID, source: .storePurchase,
                category: item.category, count: item.lotCount, revenue: 0, cost: total,
                purchaseOrigin: item.origin
            ))
            let purpose = stores[storeIndex].marketPolicy.targetPurpose
            stores[storeIndex].expertise.add(category: item.category, purpose: purpose, source: .storePurchase, points: 1)
            companyExpertise.add(category: item.category, purpose: purpose, source: .storePurchase, points: 1)
            updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                $0.successes += 1
                $0.grossProfit += candidate.predictedUnitGrossProfit * item.lotCount
            }
            notes.append("\(stores[storeIndex].name)店舗買取：\(item.vehicleName)\(item.lotCount)台を取得")
        } else {
            competitorAcquiresPurchaseCase(item)
        }
        purchaseCases.remove(at: caseIndex)
        return true
    }

    @discardableResult
    private func executeAutomaticProcurementCandidate(
        _ candidate: AutomaticProcurementCandidate,
        instructionID: UUID,
        handler: StoreEmployee,
        storeIndex: Int,
        notes: inout [String]
    ) -> Bool {
        guard let instructionIndex = procurementInstructions.firstIndex(where: { $0.id == instructionID }) else { return false }
        let storeID = stores[storeIndex].id
        switch candidate.kind {
        case .storePurchase:
            // 店頭案件は AA 指示の予算を使わず、店頭買取方針でのみ決済する。
            return false

        case .auction(let listingID, let maxPrice):
            guard let listing = auctionListings.first(where: { $0.id == listingID }) else { return false }
            let committed = maxPrice + listing.lane.fee + listing.lane.shippingCost
            guard committed <= procurementInstructions[instructionIndex].remainingBudget,
                  reserveBid(listingID: listingID, storeID: storeID, maxPrice: maxPrice, instructionID: instructionID, handlerEmployeeID: handler.id) else { return false }
            procurementInstructions[instructionIndex].reservedBudget += committed
            procurementInstructions[instructionIndex].lastResult = "AAで\(listing.vehicleName)へ上限\(maxPrice.currency)を入札"
            recordProcurementActivity(
                instructionID: instructionID,
                source: .auction,
                reserved: committed,
                result: "入札"
            )
            updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) { $0.handled += 1 }
            notes.append("\(stores[storeIndex].name)仕入指示：AAで\(listing.vehicleName)へ入札")
            return true

        case .networkAuction(let listingID, let maxPrice):
            guard let listing = networkAuctionListings.first(where: { $0.id == listingID }) else { return false }
            let committed = maxPrice + listing.fee + listing.shippingCost
            guard committed <= procurementInstructions[instructionIndex].remainingBudget,
                  reserveNetworkAuctionBid(listingID: listingID, storeID: storeID, maxPrice: maxPrice, instructionID: instructionID, handlerEmployeeID: handler.id) else { return false }
            procurementInstructions[instructionIndex].reservedBudget += committed
            procurementInstructions[instructionIndex].lastResult = "ネットで\(listing.vehicleName)へ上限\(maxPrice.currency)を入札"
            recordProcurementActivity(
                instructionID: instructionID,
                source: .networkAuction,
                reserved: committed,
                result: "入札"
            )
            updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) { $0.handled += 1 }
            notes.append("\(stores[storeIndex].name)仕入指示：社員専用ネットAAで\(listing.vehicleName)へ入札")
            return true
        }
    }

    /// 店長がいれば長期在庫の処分は店長に任せる。いない店では、仕入れ担当が4週ごとに古い車から出品する。
    private func clearAgedStockWithoutManager(for storeIndex: Int, notes: inout [String]) {
        let store = stores[storeIndex]
        guard turn > 0, turn.isMultiple(of: 4), store.manager == nil else { return }
        let aged = store.inventory.filter {
            $0.count > 0 && !$0.isInWorkshop && !$0.isReserved && !$0.isRareClassic && !$0.isProtectedFromAutomaticSales
                && inventoryAgeWeeks(for: $0) >= GameTuning.StaffBuying.agedStockWeeks
                && consignmentQuote(for: $0, store: store).proceeds > 0
        }.sorted { $0.acquiredTurn < $1.acquiredTurn }
        for unit in aged.prefix(GameTuning.StaffBuying.agedStockClearanceLimit)
            where consignInventory(storeID: store.id, inventoryID: unit.id) {
            notes.append("\(store.name) 仕入れ担当：\(unit.vehicleName)（保有\(inventoryAgeWeeks(for: unit))週）をAAへ出品")
        }
    }

    /// 整備を社長が受け持つ店では、社員は故障を直せない。分かっている故障車は買わない。
    private func avoidsFaultyVehicles(at store: Store) -> Bool { store.serviceControlMode == .owner }

    func resolveAutomaticProcurement(for storeIndex: Int, notes: inout [String]) {
        guard stores.indices.contains(storeIndex), stores[storeIndex].procurementControlMode == .employee else { return }
        let storeID = stores[storeIndex].id
        let handlers = stores[storeIndex].employees
            .filter { $0.assignment == .procurement }
            .sorted { $0.procurementComposite > $1.procurementComposite }
        if !handlers.isEmpty { clearAgedStockWithoutManager(for: storeIndex, notes: &notes) }
        let activeInstructions = procurementInstructions(for: storeID).filter {
            $0.status == .active && $0.remainingBudget > 0
        }
        let hasStorePurchaseBudget = stores[storeIndex].storePurchasePolicy.remainingBudget > 0
        guard hasStorePurchaseBudget || !activeInstructions.isEmpty else {
            notes.append("\(stores[storeIndex].name)自動仕入：店舗買取予算と有効なAA仕入れ指示がありません")
            return
        }
        guard !handlers.isEmpty else {
            notes.append("\(stores[storeIndex].name)自動仕入：仕入担当が未配置のため停止")
            return
        }

        let sellerCount = purchaseCases.lazy.filter { $0.storeID == storeID }.count
        var purchaseAttempts = 0
        var purchasedCases = 0
        var performedInstructionIDs: Set<UUID> = []
        for handler in handlers {
            var estimates = ProcurementEstimates()
            var remainingEffort = employeeWeeklyWorkCapacity(for: handler, assignment: .procurement)
            while remainingEffort > 0 {
                let plan = buyingPlan(for: stores[storeIndex], handler: handler)
                guard plan.funds > 0 else { break }
                /// 上の指示から順に、買える車を探す。提案の台数に足りない車種があれば、それを先に選ぶ。
                func auctionChoice() -> (ProcurementInstruction, AutomaticProcurementCandidate)? {
                    var first: (ProcurementInstruction, AutomaticProcurementCandidate)?
                    for instruction in procurementInstructions(for: storeID)
                        where instruction.status == .active && instruction.remainingBudget > 0 {
                        guard let candidate = automaticProcurementCandidate(
                            for: instruction,
                            estimates: &estimates,
                            plan: plan,
                            handler: handler,
                            storeIndex: storeIndex,
                            maximumWorkEffort: remainingEffort
                        ) else { continue }
                        if candidate.isOrdered || !plan.hasOpenOrders { return (instruction, candidate) }
                        if first == nil { first = (instruction, candidate) }
                    }
                    return first
                }
                let ordered = plan.hasOpenOrders ? auctionChoice().flatMap { $0.1.isOrdered ? $0 : nil } : nil
                if let storePurchase = automaticStorePurchaseCandidate(
                    plan: plan,
                    handler: handler,
                    storeIndex: storeIndex,
                    maximumWorkEffort: remainingEffort
                ), storePurchase.isOrdered || ordered == nil {
                    let spent = stores[storeIndex].storePurchasePolicy.spentBudget
                    if executeAutomaticStorePurchase(
                        storePurchase,
                        handler: handler,
                        storeIndex: storeIndex,
                        notes: &notes
                    ) {
                        purchaseAttempts += 1
                        if stores[storeIndex].storePurchasePolicy.spentBudget > spent { purchasedCases += 1 }
                        remainingEffort -= storePurchase.workEffort
                        updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                            $0.workEffortUsed += storePurchase.workEffort
                        }
                        continue
                    }
                }
                let selected = ordered ?? auctionChoice()
                guard let selected else { break }
                let workEffort = selected.1.workEffort
                guard remainingEffort >= workEffort else { break }
                let attempted = executeAutomaticProcurementCandidate(
                    selected.1,
                    instructionID: selected.0.id,
                    handler: handler,
                    storeIndex: storeIndex,
                    notes: &notes
                )
                if !attempted { break }
                remainingEffort -= workEffort
                updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                    $0.workEffortUsed += workEffort
                }
                performedInstructionIDs.insert(selected.0.id)
            }
        }
        if sellerCount > 0 && hasStorePurchaseBudget {
            let unhandled = sellerCount - purchaseAttempts
            notes.append("\(stores[storeIndex].name)の店舗買取：社員が\(purchaseAttempts)件交渉し、\(purchasedCases)件成立。条件・予算・工数などで\(unhandled)件見送り")
        }
        let unmatched = activeInstructions.filter { instruction in
            !performedInstructionIDs.contains(instruction.id)
                && procurementInstructions.first(where: { $0.id == instruction.id })?.status == .active
        }
        let noFunds = automaticProcurementFunds < 30
        let reason = noFunds ? "運転資金を確保するため見送り" : "在庫・仕入条件に合う車なし"
        for instruction in unmatched {
            if let index = procurementInstructions.firstIndex(where: { $0.id == instruction.id }) {
                procurementInstructions[index].lastResult = reason
            }
            recordProcurementActivity(
                instructionID: instruction.id,
                source: nil,
                result: reason
            )
        }
        if !unmatched.isEmpty {
            notes.append("\(stores[storeIndex].name)仕入指示：今週は入札なし。\(reason)")
        }
    }

    func generateSpecialtyReferralPurchaseCases() {
        for storeIndex in stores.indices where stores[storeIndex].isOperational {
            let store = stores[storeIndex]
            guard let plot = plot(id: store.plotID),
                  let productKind = specialtyReferralProduct(for: store) else { continue }
            let brandProject = brandProjectKind(for: productKind)
            let hasSpecialtyFacility = brandProject.usesCustomizationBay
                ? store.facilities.contains(.customWorkshop)
                : store.facilities.contains(.serviceWorkshop)
            guard hasSpecialtyFacility,
                  store.employees.contains(where: { $0.assignment == .service }) else { continue }
            let readiness = specialtyReadiness(for: store, productKind: productKind)
            guard readiness >= GameTuning.Specialty.referralMinimumReadiness else { continue }
            let certificationTier = specialtyCertificationTier(for: store, productKind: productKind)
            let referralMultiplier = certificationTier > 0 ? certificationTier + 1 : 1
            if productKind == .collector {
                let rareRoll = transactionRoll(seed: turn * 17_417 + store.plotID * 211 + simulationSeed)
                guard rareRoll < min(0.64, 0.16 * Double(referralMultiplier)) else { continue }
            }
            let pool = referralModelPool(for: productKind, store: store)
            guard !pool.isEmpty else { continue }
            let representative = pool[abs(turn * 31 + store.plotID) % pool.count]
            let trendKey = MarketSegmentKey(
                district: plot.district,
                category: representative.category,
                purpose: productKind.customerPurpose,
                productKind: productKind
            )
            let trendLift = max(0, activeTrendMultiplier(for: trendKey) - 1)
            let referralCap = productKind == .collector ? 4 : (productKind == .sportTuned ? 8 : 5)
            let desiredCount = min(
                referralCap,
                max(1, Int((readiness * 4 + trendLift).rounded(.down))) * referralMultiplier
            )
            var added = 0
            var attempt = 0
            while added < desiredCount && attempt < desiredCount * 4 {
                let pending = purchaseCases.filter { $0.storeID == store.id }.reduce(0) { $0 + $1.lotCount }
                guard store.inventoryCount + incomingCount(for: store.id) + pending < store.type.capacity else { break }
                let seed = turn * 19_019 + store.plotID * 313 + attempt * 83 + simulationSeed
                attempt += 1
                guard store.marketPolicy.acceptedConditions.contains(sellerConditionBand(seed: seed)) else { continue }
                let model = pool[abs(seed) % pool.count]
                var project = referralProjectKind(for: productKind, seed: seed)
                // コンパクトカーは車いす仕様にできない。
                if project == .wheelchairConversion, model.category == .compact { project = .liftSeatConversion }
                let key = MarketSegmentKey(
                    district: plot.district,
                    category: model.category,
                    purpose: productKind.customerPurpose,
                    productKind: productKind
                )
                let premium = min(
                    1.24,
                    1.04 + readiness * 0.10
                        + min(0.06, max(0, activeTrendMultiplier(for: key) - 1) * 0.03)
                        + transactionRoll(seed: seed + 719) * 0.04
                )
                purchaseCases.append(makePurchaseCase(
                    storeID: store.id,
                    plot: plot,
                    category: model.category,
                    seed: seed,
                    preferredModel: model,
                    origin: .specialtyReferral,
                    suggestedProjectKind: project,
                    askingPremium: premium
                ))
                stores[storeIndex].weeklySellerArrivals += 1
                added += 1
            }
        }
    }

    func sellerConditionBand(seed: Int) -> VehicleConditionBand {
        let roll = marketRoll(seed: seed + 149)
        if roll < 0.14 { return .faulty }
        if roll < 0.34 { return .rough }
        return .normal
    }

    func competitorHandlesSeller(category: VehicleCategory, district: DistrictKind, seed: Int) {
        let band = sellerConditionBand(seed: seed)
        let candidates = competitors.indices.flatMap { competitorIndex in
            competitors[competitorIndex].branches.indices.compactMap { branchIndex -> (Int, Int, Double)? in
                let branch = competitors[competitorIndex].branches[branchIndex]
                guard plot(id: branch.plotID)?.district == district,
                      branch.inventoryCount < branch.capacity,
                      branch.marketPolicy.acceptedConditions.contains(band) else { return nil }
                let focus = branch.marketPolicy.priorityCategories.contains(category) ? 1.25 : 0.88
                let staffing = min(1.18, 0.80 + Double(branch.workforce.procurementStaff) * 0.12)
                return (competitorIndex, branchIndex, focus * staffing * branch.reputation * Double(competitors[competitorIndex].procurementAbility) / 70)
            }
        }
        guard let selected = candidates.max(by: { $0.2 < $1.2 }) else { return }
        let quality: Double = switch band { case .normal: 0.76; case .rough: 0.58; case .faulty: 0.42 }
        let cost = max(10, Int(Double(category.purchaseCost) * (0.40 + quality * 0.55)))
        guard competitors[selected.0].cash >= cost else { return }
        competitors[selected.0].cash -= cost
        addCompetitorInventory(competitorIndex: selected.0, branchIndex: selected.1, category: category, purpose: .general, count: 1, unitCost: cost, quality: quality, productState: .stock)
        competitors[selected.0].expertise.add(category: category, purpose: .general, source: .storePurchase, points: 1)
    }

    func makePurchaseCase(
        storeID: UUID,
        plot: LandPlot,
        category: VehicleCategory,
        seed: Int,
        preferredModel: VehicleCatalogEntry? = nil,
        origin: PurchaseCaseOrigin = .walkIn,
        suggestedProjectKind: WorkshopProjectKind? = nil,
        askingPremium: Double? = nil
    ) -> PurchaseCase {
        let model = preferredModel ?? vehicleModel(for: category, seed: seed + 5)
        let profile = usedVehicleProfile(for: model, seed: seed + 7, maximumAge: 14)
        let condition = min(91, max(50, Int((profile.quality * 100).rounded())))
        let conditionBand = sellerConditionBand(seed: seed)
        let fault: MechanicalFaultSeverity
        switch conditionBand {
        case .normal:
            fault = marketRoll(seed: seed + 151) < 0.04 ? .minor : .none
        case .rough:
            fault = marketRoll(seed: seed + 151) < 0.45 ? .minor : .none
        case .faulty:
            let roll = marketRoll(seed: seed + 151)
            fault = roll < 0.20 ? .immobile : (roll < 0.58 ? .major : .minor)
        }
        let exterior = max(30, condition - (conditionBand == .rough ? 12 : 3))
        let interior = max(30, condition - (conditionBand == .rough ? 8 : -2))
        let mechanical = max(20, condition - fault.requiredWork * 7)
        let conditionProfile = VehicleConditionProfile(exterior: exterior, interior: interior, mechanical: mechanical)
        let wholesale = vehicleWholesaleValue(modelID: model.id, category: category, modelYear: profile.modelYear, mileage: profile.mileage, quality: Double(condition) / 100.0, in: plot.district)
        let faultDiscount: Double = switch fault { case .none: 1; case .minor: 0.78; case .major: 0.48; case .immobile: 0.25 }
        let askingFactor = askingPremium
            ?? (GameTuning.Pricing.sellerAskingRate.minimum + marketRoll(seed: seed + 13) * GameTuning.Pricing.sellerAskingRate.spread)
        var asking = max(12, Int(Double(wholesale) * min(GameTuning.Pricing.sellerAskingMaximumRate, askingFactor) * faultDiscount))
        let vehicle = InventoryBatch(
            modelID: model.id, category: category, count: 1, averageCost: asking,
            modelYear: profile.modelYear, mileage: profile.mileage, acquiredTurn: turn,
            condition: conditionProfile, fault: fault
        )
        // 旧車は地区によって人気が違う。ほかの車では1になる。
        let marketFactor = specialtyMarketFactor(for: vehicle, in: plot.district)
        let asIsExpectedSale = Int(Double(vehicleRetailValue(
            modelID: model.id,
            category: category,
            modelYear: profile.modelYear,
            mileage: profile.mileage,
            quality: conditionProfile.quality,
            in: plot.district
        )) * marketFactor)
        let standardRestoration = restorationQuote(
            category: category,
            fault: fault,
            condition: conditionProfile,
            storeID: storeID
        )
        let asIsRepair = 0
        let repair = standardRestoration.finalCost
        let expectedSale = Int(Double(vehicleRetailValue(
            modelID: model.id,
            category: category,
            modelYear: profile.modelYear,
            mileage: profile.mileage,
            quality: standardRestoration.targetCondition.quality,
            in: plot.district
        )) * marketFactor)
        if !model.isRareClassic && origin == .walkIn {
            // 売主は店の整備原価を知らない。標準工賃を基準に、強気の希望額も混ぜる。
            let confidentSeller = marketRoll(seed: seed + 19) < GameTuning.Pricing.confidentSellerChance
            let targetMargin = confidentSeller
                ? GameTuning.Pricing.confidentSellerMarginRate.minimum + marketRoll(seed: seed + 17) * GameTuning.Pricing.confidentSellerMarginRate.spread
                : GameTuning.Pricing.sellerMarginRate.minimum + marketRoll(seed: seed + 17) * GameTuning.Pricing.sellerMarginRate.spread
            let normalRepair = standardRestoration.baseCost
            let retailAsk = max(12, expectedSale - normalRepair - Int((Double(expectedSale) * targetMargin).rounded()))
            // 一般の持込客は下取り相場を中心に交渉。強気の売主は小売価格を重視する。
            asking = confidentSeller ? retailAsk : max(12, (asking * 2 + retailAsk) / 3)
        }
        if origin == .specialtyReferral {
            asking = min(asking, Int((Double(wholesale) * 1.24).rounded(.down)))
        }
        let assessment = vehicleAssessment(
            source: .storePurchase,
            condition: conditionProfile,
            fault: fault,
            actualRepairCost: repair,
            storeID: storeID,
            seed: profile.modelYear * 101 + profile.mileage / 100 + categoryIndex(category)
        )
        let appraisalAccuracy = assessment.confidence
        let age = max(0, year - profile.modelYear)
        let issueRate = min(0.24, 0.075 + Double(age) * 0.006 + Double(profile.mileage) / 1_200_000.0)
        let issueRoll = marketRoll(seed: seed + 509)
        let hiddenIssue: VehicleIssueKind?
        if issueRoll < issueRate {
            hiddenIssue = marketRoll(seed: seed + 37) < 0.68 ? .repairedHistory : .odometerRollback
        } else {
            hiddenIssue = nil
        }
        let issueRevealed = hiddenIssue != nil && marketRoll(seed: seed + 41) < Double(appraisalAccuracy) / 100.0
        let faultRevealed = assessment.detectedFault != nil
        let lotCount = stores.first(where: { $0.id == storeID })
            .map { procurementLotSize(for: $0, category: category, seed: seed) } ?? 1
        return PurchaseCase(
            id: UUID(), storeID: storeID, modelID: model.id, category: category,
            lotCount: lotCount,
            modelYear: profile.modelYear,
            mileage: profile.mileage,
            exterior: exterior, interior: interior, mechanical: mechanical,
            askingPrice: asking, appraisedPrice: wholesale, repairCost: repair,
            expectedSalePrice: expectedSale,
            asIsExpectedSalePrice: asIsExpectedSale,
            asIsRepairCost: asIsRepair,
            expectedDays: 20 + Int(marketRoll(seed: seed + 23) * 62),
            demand: district(for: plot).demands[category] ?? 0.72,
            appraisalAccuracy: appraisalAccuracy,
            negotiationAttempts: 0,
            hiddenIssue: hiddenIssue,
            issueRevealed: issueRevealed,
            condition: conditionProfile,
            fault: fault,
            faultRevealed: faultRevealed,
            competitorOffer: bestCompetitorPurchaseOffer(category: category, lotCount: lotCount, wholesale: wholesale, condition: conditionProfile, fault: fault, district: plot.district),
            origin: origin,
            suggestedProjectKind: suggestedProjectKind
        )
    }
}
