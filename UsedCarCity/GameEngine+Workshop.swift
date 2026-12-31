import Foundation

extension GameEngine {
    func servicePreview(storeID: UUID, inventoryID: UUID) -> (cost: Int, qualityGain: Int, resultingQuality: Int)? {
        guard let preview = workshopProjectPreview(storeID: storeID, inventoryID: inventoryID, kind: .basicService) else { return nil }
        return (preview.cost, preview.qualityGain, preview.resultingQuality)
    }

    @discardableResult
    func serviceInventory(storeID: UUID, inventoryID: UUID) -> Bool {
        startWorkshopProject(storeID: storeID, inventoryID: inventoryID, kind: .basicService)
    }

    func workshopProjectPreview(
        storeID: UUID,
        inventoryID: UUID,
        kind: WorkshopProjectKind,
        grade requestedGrade: SpecialtyProductGrade? = nil,
        fulfillment requestedMode: WorkFulfillmentMode = .automatic
    ) -> WorkshopProjectPreview? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let batch = store.inventory.first(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }) else { return nil }
        return workshopProjectPreview(for: batch, in: store, kind: kind, grade: requestedGrade, fulfillment: requestedMode)
    }

    /// まだ仕入れていない車も試算できるよう、在庫になくても受け付ける。
    func workshopProjectPreview(
        for batch: InventoryBatch,
        in store: Store,
        kind: WorkshopProjectKind,
        grade requestedGrade: SpecialtyProductGrade? = nil,
        fulfillment requestedMode: WorkFulfillmentMode = .automatic,
        ignoresTrends: Bool = false
    ) -> WorkshopProjectPreview? {
        guard let plot = plot(id: store.plotID),
              let model = VehicleCatalog.entry(id: batch.modelID) else { return nil }
        let storeID = store.id
        let proposedState = kind.productState ?? batch.productState
        let proposedProductKind = MarketProductKind.resolve(
            productState: proposedState,
            isRareClassic: model.isRareClassic
        )
        let isGradeProject = proposedProductKind.supportsGrades
            && ![WorkshopProjectKind.basicService, .repair].contains(kind)
            && (kind != .refurbishment || model.isRareClassic)
        let resolvedGrade = isGradeProject ? (requestedGrade ?? .low) : nil
        let isGradeUpgrade = resolvedGrade.map {
            batch.productState == proposedState && (batch.productGrade ?? .low) < $0
        } ?? false
        let serviceEmployees = store.employees.filter { $0.assignment == .service }
        let activeInventoryProjects = store.inventory.filter {
            $0.workshopProject?.outsourced == false
                && $0.workshopProject?.kind.usesCustomizationBay == kind.usesCustomizationBay
        }.count
        let activeCustomerProjects = kind.usesCustomizationBay
            ? customerCustomizationOrders.filter { $0.storeID == storeID && $0.status == .active }.count
            : 0
        let activeInHouse = activeInventoryProjects + activeCustomerProjects
        let compatibleBays = store.bays(for: kind)
        let hasCompatibleBay = compatibleBays > 0
        let canDoInHouse = compatibleBays > activeInHouse && !serviceEmployees.isEmpty
        let partner = OutsourcePartnerKind.partner(for: kind)
        let fulfillment: WorkFulfillmentMode
        switch requestedMode {
        case .automatic:
            fulfillment = canDoInHouse ? .inHouse : .outsourced
        case .inHouse:
            guard canDoInHouse else { return nil }
            fulfillment = .inHouse
        case .outsourced:
            fulfillment = .outsourced
        }
        let outsourced = fulfillment == .outsourced
        if kind == .camperConversion && batch.category != .minivan { return nil }
        if kind == .workConversion && ![VehicleCategory.minivan, .pickup].contains(batch.category) { return nil }
        if kind == .outdoorConversion && ![VehicleCategory.suv, .pickup, .minivan].contains(batch.category) { return nil }
        if [.streetTuning, .driftTuning, .circuitTuning].contains(kind),
           (!model.isSportTuningBase || model.isRareClassic) { return nil }
        if kind == .liftSeatConversion && ![VehicleCategory.kei, .compact, .minivan].contains(batch.category) { return nil }
        if kind == .wheelchairConversion && ![VehicleCategory.kei, .minivan].contains(batch.category) { return nil }
        if kind == .mobileSalesConversion && ![VehicleCategory.minivan, .pickup].contains(batch.category) { return nil }
        if kind == .kitchenCarConversion && ![VehicleCategory.minivan, .pickup].contains(batch.category) { return nil }
        if kind == .repair && batch.fault == .none { return nil }
        if kind == .basicService && batch.condition.isRetailReady && batch.fault == .none { return nil }
        switch kind {
        case .basicService:
            guard batch.productState == .stock else { return nil }
        case .repair:
            break
        case .refurbishment:
            guard [.stock, .serviced, .repaired].contains(batch.productState) || isGradeUpgrade else { return nil }
        case .camperConversion, .workConversion, .outdoorConversion,
             .streetTuning, .driftTuning, .circuitTuning,
             .liftSeatConversion, .wheelchairConversion,
             .mobileSalesConversion, .kitchenCarConversion:
            guard [.stock, .serviced, .repaired, .refurbished].contains(batch.productState) || isGradeUpgrade else { return nil }
        }
        let currentQuality = Int((batch.quality * 100).rounded())
        let retailQuote = restorationQuote(
            category: batch.category,
            fault: batch.fault,
            condition: batch.condition,
            storeID: nil
        )
        var baseCost: Int
        var requiredWork: Int
        let requestedGain: Int
        let targetState: VehicleProductState
        switch kind {
        case .basicService:
            baseCost = max(1, retailQuote.baseCost); requiredWork = GameTuning.Specialty.projectWork.basicService
            requestedGain = max(0, retailQuote.targetCondition.score - batch.condition.score)
            targetState = .serviced
        case .repair:
            requiredWork = repairWork(for: batch.fault)
            baseCost = max(1, retailQuote.baseCost)
            requestedGain = max(0, retailQuote.targetCondition.score - batch.condition.score)
            targetState = .repaired
        case .refurbishment:
            baseCost = max(
                GameTuning.Specialty.refurbishmentMinimumCost,
                Int(Double(model.baseWholesalePrice)
                    * (model.isRareClassic ? GameTuning.Specialty.refurbishmentCostRate.classic : GameTuning.Specialty.refurbishmentCostRate.other))
            )
            requiredWork = GameTuning.Specialty.projectWork.refurbishment; requestedGain = currentQuality < 65 ? 15 : 10; targetState = .refurbished
        case .camperConversion:
            baseCost = max(GameTuning.Specialty.camperCost.minimum, Int(Double(model.baseWholesalePrice) * GameTuning.Specialty.camperCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.camper; requestedGain = 3; targetState = .camper
        case .workConversion:
            baseCost = max(GameTuning.Specialty.workCost.minimum, Int(Double(batch.category.purchaseCost) * GameTuning.Specialty.workCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.workCargo; requestedGain = 2; targetState = .workCargo
        case .outdoorConversion:
            baseCost = max(GameTuning.Specialty.outdoorCost.minimum, Int(Double(batch.category.purchaseCost) * GameTuning.Specialty.outdoorCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.outdoor; requestedGain = 2; targetState = .outdoor
        case .streetTuning:
            baseCost = max(GameTuning.Specialty.streetTuningCost.minimum, Int(Double(model.referenceRetailPrice) * GameTuning.Specialty.streetTuningCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.streetTuning; requestedGain = 3; targetState = .sportStreet
        case .driftTuning:
            baseCost = max(GameTuning.Specialty.driftTuningCost.minimum, Int(Double(model.referenceRetailPrice) * GameTuning.Specialty.driftTuningCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.driftTuning; requestedGain = 4; targetState = .sportDrift
        case .circuitTuning:
            baseCost = max(GameTuning.Specialty.circuitTuningCost.minimum, Int(Double(model.referenceRetailPrice) * GameTuning.Specialty.circuitTuningCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.circuitTuning; requestedGain = 5; targetState = .sportCircuit
        case .liftSeatConversion:
            baseCost = max(GameTuning.Specialty.liftSeatCost.minimum, Int(Double(model.referenceRetailPrice) * GameTuning.Specialty.liftSeatCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.liftSeat; requestedGain = 2; targetState = .welfareLiftSeat
        case .wheelchairConversion:
            baseCost = max(GameTuning.Specialty.wheelchairCost.minimum, Int(Double(model.referenceRetailPrice) * GameTuning.Specialty.wheelchairCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.wheelchair; requestedGain = 3; targetState = .welfareWheelchair
        case .mobileSalesConversion:
            baseCost = max(GameTuning.Specialty.mobileSalesCost.minimum, Int(Double(model.referenceRetailPrice) * GameTuning.Specialty.mobileSalesCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.mobileSales; requestedGain = 2; targetState = .mobileSales
        case .kitchenCarConversion:
            baseCost = max(GameTuning.Specialty.kitchenCarCost.minimum, Int(Double(model.referenceRetailPrice) * GameTuning.Specialty.kitchenCarCost.rate))
            requiredWork = GameTuning.Specialty.projectWork.kitchenCar; requestedGain = 3; targetState = .kitchenCar
        }
        if let resolvedGrade {
            if isGradeUpgrade {
                let currentRank = (batch.productGrade ?? .low).rank
                requiredWork = max(5, (resolvedGrade.rank - currentRank) * 10)
            } else {
                let workMultiplier: Double = switch resolvedGrade {
                case .low: GameTuning.Specialty.gradeWorkMultiplier.low
                case .middle: GameTuning.Specialty.gradeWorkMultiplier.middle
                case .high: GameTuning.Specialty.gradeWorkMultiplier.high
                }
                requiredWork = Int((Double(requiredWork) * workMultiplier).rounded(.up))
            }
        }
        let gradeCostMultiplier: Double
        if let resolvedGrade {
            let currentMultiplier = isGradeUpgrade ? (batch.productGrade ?? .low).costMultiplier : 0
            gradeCostMultiplier = max(0, resolvedGrade.costMultiplier - currentMultiplier)
        } else {
            gradeCostMultiplier = 1
        }
        baseCost = max(1, Int((Double(baseCost) * gradeCostMultiplier * economicCostMultipliers.repair).rounded()))
        // リストアは故障も直し、機関を故障修理と同じ状態まで戻す。修理の分は、仕上げの段階によらず同じ費用と工数を足す。
        let repairsFault = kind == .refurbishment && batch.fault != .none
        let baseCostWithoutFault = baseCost
        if repairsFault {
            let mechanicalDeficit = max(0, VehicleConditionProfile.retailTarget - batch.condition.mechanical)
            let mechanicalCost = Int(ceil(Double(batch.category.purchaseCost * mechanicalDeficit * 2) / 300))
            let repairCost = faultRepairBaseCost(category: batch.category, fault: batch.fault) + mechanicalCost
            baseCost += Int((Double(repairCost) * economicCostMultipliers.repair).rounded())
            requiredWork += repairWork(for: batch.fault)
        }
        let outsourceBaselineCost = Int((Double(baseCost) * partner.costMultiplier).rounded())
        let staffDiscount = outsourced || serviceEmployees.isEmpty
            ? 0
            : employeeServiceCostDiscount(for: storeID)
        let facilityDiscount = outsourced || !hasCompatibleBay ? 0 : GameTuning.Specialty.workshopDiscountPercent
        let finalCostRate = max(GameTuning.Specialty.inHouseMinimumCostPercent, 100 - staffDiscount - facilityDiscount)
        let cost = max(1, Int((Double(outsourceBaselineCost) * Double(finalCostRate) / 100).rounded()))
        let faultRepairCost = repairsFault
            ? cost - max(1, Int(((Double(baseCostWithoutFault) * partner.costMultiplier).rounded() * Double(finalCostRate) / 100).rounded()))
            : 0
        let bestSkill = serviceEmployees.map(\.serviceSkill).max() ?? 35
        let inHouseCap = min(model.isRareClassic ? 92 : 96, (model.isRareClassic ? 82 : 85) + bestSkill / 8)
        let qualityCap = outsourced ? (model.isRareClassic ? 86 : 90) : inHouseCap
        let resultingCondition: VehicleConditionProfile
        if [.basicService, .repair].contains(kind) {
            let target = batch.condition.restoredForRetail
            resultingCondition = VehicleConditionProfile(
                exterior: min(qualityCap, target.exterior),
                interior: min(qualityCap, target.interior),
                mechanical: min(qualityCap, target.mechanical)
            )
        } else {
            resultingCondition = VehicleConditionProfile(
                exterior: min(qualityCap, batch.condition.exterior + requestedGain),
                interior: min(qualityCap, batch.condition.interior + requestedGain),
                mechanical: min(qualityCap, max(
                    batch.condition.mechanical + requestedGain,
                    repairsFault ? VehicleConditionProfile.retailTarget : 0
                ))
            )
        }
        let resultingQuality = resultingCondition.score
        var projected = batch
        projected.condition = resultingCondition
        projected.averageCost += cost
        // 故障の修理は元の状態に戻すだけなので、車の価値には足さない。
        projected.valueAddedInvestment += cost - faultRepairCost
        projected.productState = targetState
        projected.productGrade = resolvedGrade
        projected.workshopProject = nil
        let baseVehicleMarketValue = vehicleRetailValue(
            modelID: projected.modelID,
            category: projected.category,
            modelYear: projected.modelYear,
            mileage: projected.mileage,
            quality: projected.quality,
            in: plot.district
        )
        let marketValue = baseVehicleMarketValue + productizationMarketValueAddition(for: projected)
        let disclosedIssueFactor = projected.disclosedIssue?.disclosedValueFactor ?? 1.0
        let projectedPurpose = targetState.purpose ?? store.marketPolicy.targetPurpose
        let purposeValue = productPurposeValueFactor(for: projected, purpose: projectedPurpose)
        let projectedKey = MarketSegmentKey(
            district: plot.district,
            category: projected.category,
            purpose: projectedPurpose,
            productKind: proposedProductKind
        )
        let listPricingFactor = store.priceIndex
            * inventoryAgingValueFactor(for: projected)
            * specialtyMarketFactor(for: projected, in: plot.district)
            * disclosedIssueFactor
        let rawListPrice = max(25, Int(Double(marketValue) * listPricingFactor))
        let baseVehiclePrice = max(25, Int(Double(baseVehicleMarketValue) * listPricingFactor))
        let valueSupportedPrice = max(
            rawListPrice,
            customizationValueSupportedPrice(
                for: projected,
                baseVehiclePrice: baseVehiclePrice
            ) ?? 0
        )
        let uncappedProjectedPrice = max(25, Int(
            Double(marketValue)
                * listPricingFactor
                * purposeValue
                * segmentWillingnessFactor(
                    for: projectedKey,
                    store: store,
                    productState: targetState,
                    grade: resolvedGrade,
                    ignoresTrends: ignoresTrends
                )
        ))
        let specialtyPriceCap = resolvedGrade != nil
            ? max(
                valueSupportedPrice,
                Int(specialtyReferenceRetail(for: model) * specialtyPriceCeiling(
                    for: proposedProductKind,
                    productState: targetState,
                    grade: resolvedGrade
                ))
            )
            : nil
        let projectedPrice = max(
            valueSupportedPrice,
            specialtyPriceCap.map { min(uncappedProjectedPrice, $0) } ?? uncappedProjectedPrice
        )
        let labor = max(1, store.weeklyWorkshopLabor)
        let effectiveExpertise = min(100, store.expertise.project(kind) + companyExpertise.project(kind) * GameTuning.Specialty.companyExpertiseShare)
        let expertiseEfficiency = 1 + min(0.20, effectiveExpertise / 500)
        let effectiveLabor = max(1, Int((Double(labor) * expertiseEfficiency).rounded()))
        let estimatedWeeks = outsourced
            ? max(1, Int(ceil(Double(requiredWork) / GameTuning.Specialty.outsourcedWorkPerWeek)) + partner.extraWeeks + kind.completionInspectionWeeks)
            : Int(ceil(Double(requiredWork) / Double(min(GameTuning.Specialty.weeklyWorkLimitPerProject, effectiveLabor)))) + kind.completionInspectionWeeks
        return WorkshopProjectPreview(
            kind: kind,
            grade: resolvedGrade,
            cost: cost,
            faultRepairCost: faultRepairCost,
            outsourceBaselineCost: outsourceBaselineCost,
            staffDiscount: staffDiscount,
            facilityDiscount: facilityDiscount,
            finalCostRate: finalCostRate,
            requiredWork: requiredWork,
            estimatedWeeks: estimatedWeeks,
            qualityGain: resultingQuality - currentQuality,
            resultingQuality: resultingQuality,
            resultingCondition: resultingCondition,
            projectedSalePrice: projectedPrice,
            outsourced: outsourced,
            fulfillmentMode: fulfillment,
            outsourcePartner: outsourced ? partner : nil,
            qualityCap: qualityCap
        )
    }

    @discardableResult
    func startWorkshopProject(
        storeID: UUID,
        inventoryID: UUID,
        kind: WorkshopProjectKind,
        grade: SpecialtyProductGrade? = nil,
        fulfillment: WorkFulfillmentMode = .automatic
    ) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }),
              let preview = workshopProjectPreview(storeID: storeID, inventoryID: inventoryID, kind: kind, grade: grade, fulfillment: fulfillment),
              cash >= preview.cost else { return false }
        let activeInventoryProjects = stores[storeIndex].inventory.filter {
            $0.workshopProject?.outsourced == false
                && $0.workshopProject?.kind.usesCustomizationBay == kind.usesCustomizationBay
        }.count
        let activeCustomerProjects = kind.usesCustomizationBay
            ? customerCustomizationOrders.filter { $0.storeID == storeID && $0.status == .active }.count
            : 0
        let activeInHouse = activeInventoryProjects + activeCustomerProjects
        guard preview.outsourced || activeInHouse < stores[storeIndex].bays(for: kind) else { return false }

        let original = stores[storeIndex].inventory[batchIndex]
        if original.count > 1 {
            stores[storeIndex].inventory[batchIndex].count = 1
            stores[storeIndex].inventory.append(InventoryBatch(
                modelID: original.modelID,
                category: original.category,
                count: original.count - 1,
                averageCost: original.averageCost,
                quality: original.quality,
                modelYear: original.modelYear,
                mileage: original.mileage,
                acquiredTurn: original.acquiredTurn,
                productState: original.productState,
                productGrade: original.productGrade,
                valueAddedInvestment: original.valueAddedInvestment,
                vehicleIssue: original.vehicleIssue,
                condition: original.condition,
                fault: original.fault,
                faultRevealed: original.faultRevealed,
                automaticServiceSkipped: original.automaticServiceSkipped
            ))
        }
        cash -= preview.cost
        finance.operatingCF -= preview.cost
        stores[storeIndex].inventory[batchIndex].averageCost += preview.cost
        stores[storeIndex].inventory[batchIndex].valueAddedInvestment += preview.cost - preview.faultRepairCost
        stores[storeIndex].inventory[batchIndex].workshopProject = VehicleWorkshopProject(
            kind: kind,
            targetGrade: preview.grade,
            requiredWork: preview.requiredWork,
            remainingWork: preview.requiredWork,
            cost: preview.cost,
            qualityGain: preview.qualityGain,
            targetCondition: preview.resultingCondition,
            startedTurn: turn,
            priority: 0,
            outsourced: preview.outsourced,
            outsourcePartner: preview.outsourcePartner,
            outsourcedWeeksRemaining: preview.outsourced ? preview.estimatedWeeks : 0,
            inspectionWeeksRemaining: preview.outsourced ? 0 : kind.completionInspectionWeeks
        )
        recalculateAssets()
        save()
        return true
    }

    @discardableResult
    func setWorkshopPriority(storeID: UUID, inventoryID: UUID, priority: Int) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.id == inventoryID }),
              stores[storeIndex].inventory[batchIndex].workshopProject != nil else { return false }
        stores[storeIndex].inventory[batchIndex].workshopProject?.priority = min(3, max(0, priority))
        save()
        return true
    }

    func effectiveCategoryExpertise(for store: Store, category: VehicleCategory) -> Double {
        min(100, store.expertise.category(category) + companyExpertise.category(category) * GameTuning.Specialty.companyExpertiseShare)
    }

    func effectivePurposeExpertise(for store: Store, purpose: CustomerPurpose) -> Double {
        min(100, store.expertise.purpose(purpose) + companyExpertise.purpose(purpose) * GameTuning.Specialty.companyExpertiseShare)
    }

    func effectiveSourceExpertise(for store: Store, source: ProcurementSource) -> Double {
        min(100, store.expertise.source(source) + companyExpertise.source(source) * GameTuning.Specialty.companyExpertiseShare)
    }

    func brandProjectKind(for productKind: MarketProductKind) -> WorkshopProjectKind {
        switch productKind {
        case .standard: .basicService
        case .repaired: .repair
        case .refurbished, .collector: .refurbishment
        case .camper: .camperConversion
        case .workCargo: .workConversion
        case .outdoor: .outdoorConversion
        case .sportTuned: .streetTuning
        case .welfare: .wheelchairConversion
        case .mobileSales: .mobileSalesConversion
        case .kitchenCar: .kitchenCarConversion
        }
    }

    func specialtyBrandProfile(for store: Store, productKind: MarketProductKind) -> SpecialtyBrandProfile {
        let projects = SpecialtyShop(productKind: productKind).map(\.projects)?
            .filter { MarketProductKind.resolve(productState: $0.productState ?? .stock, isRareClassic: productKind == .collector) == productKind }
        let expertise = specialtyExpertise(for: store, projects: projects ?? [brandProjectKind(for: productKind)])
        let recentSales = store.segmentRecords.reduce(0) { total, item in
            guard item.key.productKind == productKind else { return total }
            return total + item.value
                .filter { $0.turn >= max(0, turn - (GameTuning.Specialty.recognitionSalesWeeks - 1)) }
                .reduce(0) { $0 + $1.playerSales }
        }
        let reputationPoints = min(15, max(0, (store.reputation - 0.40) / 0.85 * 15))
        let advertisingPoints = min(15, Double(store.advertising) / 20)
        let reviewConfidence = min(1, Double(store.reviewCount) / 12)
        let reviewPoints = Double(store.averageReviewScore ?? 50) / 100 * reviewConfidence * 10
        let salesPoints = min(GameTuning.Specialty.recognitionMaximumFromSales, Double(recentSales) * GameTuning.Specialty.recognitionPerSale)
        let recognition = min(
            100,
            max(0, Int((expertise * GameTuning.Specialty.recognitionPerExpertise + salesPoints + reputationPoints + advertisingPoints + reviewPoints).rounded()))
        )
        let storeDistrict = plot(id: store.plotID)?.district
        let relevantCategories = Set(nicheCategories(for: productKind))
        let currentTrend = segmentTrends
            .filter {
                $0.kind.productKind == productKind
                    && (storeDistrict.map($0.districts.contains) ?? false)
                    && !$0.categories.isDisjoint(with: relevantCategories)
            }
            .map { $0.multiplier(at: turn) }
            .max() ?? 1
        let trendBonus = max(0, currentTrend - 1)
        let establishedRecognition = max(0, Double(recognition - 30) / 70)
        let firstMoverBonus = Int((trendBonus * establishedRecognition * 40).rounded())
        return SpecialtyBrandProfile(
            productKind: productKind,
            recognition: recognition,
            expertise: Int(expertise.rounded()),
            recentSales: recentSales,
            firstMoverBonusPercent: firstMoverBonus
        )
    }

    // MARK: 専門店の認定

    private func specialtyExpertise(for store: Store, projects: [WorkshopProjectKind]) -> Double {
        min(100, projects.reduce(0) { $0 + store.expertise.project($1) + companyExpertise.project($1) * GameTuning.Specialty.companyExpertiseShare })
    }

    /// 専門店が扱う車種。
    func specialtyCategories(for shop: SpecialtyShop) -> [VehicleCategory] {
        nicheCategories(for: shop.productKinds[0])
    }

    private func matchesPolicy(_ policy: StoreMarketPolicy, shop: SpecialtyShop) -> Bool {
        (shop.purposes.isEmpty || shop.purposes.contains(policy.targetPurpose))
            && !policy.priorityCategories.isDisjoint(with: specialtyCategories(for: shop))
    }

    /// 認定の条件に合い、持ち込みの依頼も届く方針か。
    func receivesOrders(_ policy: StoreMarketPolicy, for shop: SpecialtyShop) -> Bool {
        matchesPolicy(policy, shop: shop) && shop.orderPurposes.contains(policy.targetPurpose)
    }

    /// 次週から専門店の方針に切り替わる予定か。
    func isPreparing(_ shop: SpecialtyShop, at store: Store) -> Bool {
        store.pendingMarketPolicy.map { receivesOrders($0, for: shop) } == true
    }

    /// 看板と主なお客様だけを、専門店に合わせて変える。
    func focused(_ policy: StoreMarketPolicy, on shop: SpecialtyShop) -> StoreMarketPolicy {
        guard !receivesOrders(policy, for: shop) else { return policy }
        // 今の看板のままで足りるなら、お客様だけを変える。
        let boards = [policy.signboard] + Signboard.allCases
        for board in boards where !board.categories.isDisjoint(with: specialtyCategories(for: shop)) {
            if let customer = board.customers.first(where: shop.orderPurposes.contains) {
                return board.policy(for: customer, from: policy)
            }
        }
        return policy
    }

    /// 店の方針を専門店に合わせる。反映は次週から。
    func focusStore(_ storeID: UUID, on shop: SpecialtyShop) {
        guard let index = stores.firstIndex(where: { $0.id == storeID }) else { return }
        stagePolicy(focused(stores[index].pendingMarketPolicy ?? stores[index].marketPolicy, on: shop), at: index)
    }

    func specialtyProgress(for store: Store, shop: SpecialtyShop) -> SpecialtyProgress {
        let recognition = shop.productKinds.map { specialtyBrandProfile(for: store, productKind: $0).recognition }.max() ?? 0
        let classicStock = store.inventory.reduce(0) { $0 + ($1.isRareClassic ? $1.count : 0) }
        // 費用の軽いものから並べ、高額な設備は実績ができてから考えてもらう。
        let requirements = [
            SpecialtyRequirement(kind: .policy, current: matchesPolicy(store.marketPolicy, shop: shop) ? 1 : 0, target: 1),
            SpecialtyRequirement(kind: .projects, current: shop.projects.reduce(0) { $0 + (store.completedProjects[$1] ?? 0) }, target: shop.requiredProjects),
            SpecialtyRequirement(kind: .sales, current: shop.productKinds.reduce(0) { $0 + (store.lifetimeProductSales[$1] ?? 0) }, target: shop.requiredSales),
            SpecialtyRequirement(kind: .classicStock, current: classicStock, target: shop.requiredClassicStock),
            SpecialtyRequirement(kind: .technician, current: store.employees.filter { $0.assignment == .service }.count, target: 1),
            SpecialtyRequirement(kind: .facility, current: store.facilities.contains(shop.facility) ? 1 : 0, target: 1),
            SpecialtyRequirement(kind: .expertise, current: Int(specialtyExpertise(for: store, projects: shop.projects)), target: shop.requiredExpertise),
            SpecialtyRequirement(kind: .recognition, current: recognition, target: GameTuning.Specialty.recognitionForTier.first)
        ].filter { $0.target > 0 }
        let isCertified = !store.certifiedSpecialties.isDisjoint(with: shop.productKinds)
        let isActive = isCertified && requirements.allSatisfy {
            ![.policy, .technician, .facility].contains($0.kind) || $0.isMet
        }
        return SpecialtyProgress(
            shop: shop,
            isCertified: isCertified,
            tier: isActive
                ? (recognition >= GameTuning.Specialty.recognitionForTier.third ? 3 : recognition >= GameTuning.Specialty.recognitionForTier.second ? 2 : 1)
                : 0,
            recognition: recognition,
            requirements: requirements
        )
    }

    /// 効果が出ている専門店の認定。複数あれば認定Lv.の高いもの。
    func activeSpecialty(of store: Store) -> SpecialtyProgress? {
        guard !store.certifiedSpecialties.isEmpty else { return nil }
        return SpecialtyShop.allCases.map { specialtyProgress(for: store, shop: $0) }
            .filter { $0.tier > 0 }
            .max { $0.tier < $1.tier }
    }

    func specialtyCertificationTier(for store: Store, productKind: MarketProductKind) -> Int {
        guard store.certifiedSpecialties.contains(productKind),
              let shop = SpecialtyShop(productKind: productKind) else { return 0 }
        return specialtyProgress(for: store, shop: shop).tier
    }

    func updateSpecialtyCertifications(notes: inout [String]) {
        for storeIndex in stores.indices where stores[storeIndex].isOperational {
            for shop in SpecialtyShop.allCases {
                let store = stores[storeIndex]
                let progress = specialtyProgress(for: store, shop: shop)
                guard !progress.isCertified, progress.next == nil else { continue }
                stores[storeIndex].certifiedSpecialties.formUnion(shop.productKinds)
                notes.append("\(store.name)が\(shop.name)として認定されました")
                recordCityEvent(CityEvent(
                    turn: turn,
                    kind: .milestone,
                    title: "\(shop.name)認定",
                    detail: shop == .classic
                        ? "\(store.name)の希少車ネットワークが開通し、広域から指名客が訪れます"
                        : "\(store.name)に地区外からの指名客・買取紹介・持ち込み改造が増えます",
                    district: plot(id: store.plotID)?.district,
                    plotID: store.plotID
                ))
            }
        }
    }

    func certifiedSpecialtyCloseBonus(for store: Store, batch: InventoryBatch) -> Double {
        let productKind = marketProductKind(for: batch)
        guard let shop = SpecialtyShop(productKind: productKind) else { return 0 }
        return shop.closeBonus(tier: specialtyCertificationTier(for: store, productKind: productKind))
    }

    func specialtyBrandAttractionMultiplier(for store: Store, key: MarketSegmentKey) -> Double {
        guard key.productKind.isNiche else { return 1 }
        let recognition = Double(specialtyBrandProfile(for: store, productKind: key.productKind).recognition) / 100
        let establishedRecognition = max(0, (recognition - 0.30) / 0.70)
        let boom = max(0, activeTrendMultiplier(for: key) - 1)
        return min(1.50, 1 + boom * establishedRecognition * 0.40)
    }

    func derivedBusinessName(for store: Store) -> String {
        if let specialty = activeSpecialty(of: store) { return specialty.shop.name }
        let category = VehicleCategory.allCases.map { (effectiveCategoryExpertise(for: store, category: $0), "\($0.name)に強い店") }
        let purpose = CustomerPurpose.allCases.map { (effectivePurposeExpertise(for: store, purpose: $0), "\($0.name)に強い店") }
        let project = WorkshopProjectKind.allCases.map {
            (min(100, store.expertise.project($0) + companyExpertise.project($0) * GameTuning.Specialty.companyExpertiseShare), "\($0.name)に強い店")
        }
        let source = ProcurementSource.allCases.map {
            (min(100, store.expertise.source($0) + companyExpertise.source($0) * GameTuning.Specialty.companyExpertiseShare), "\($0.name)に強い店")
        }
        guard let best = (category + purpose + project + source).max(by: { $0.0 < $1.0 }), best.0 >= 15 else { return "総合中古車店" }
        return best.1
    }

    func regionalNicheLeaderKey(for store: Store) -> MarketSegmentKey? {
        guard let district = plot(id: store.plotID)?.district else { return nil }
        return store.segmentRecords.compactMap { key, records -> (MarketSegmentKey, Int)? in
            guard key.district == district, key.productKind.isNiche else { return nil }
            let ownSales = records.filter { $0.turn >= turn - 7 }.reduce(0) { $0 + $1.playerSales }
            guard ownSales >= 4 else { return nil }
            let otherStoreBest = stores.filter { $0.id != store.id }.map { other in
                (other.segmentRecords[key] ?? []).filter { $0.turn >= turn - 7 }.reduce(0) {
                    $0 + $1.playerSales
                }
            }.max() ?? 0
            let competitorBest = competitors.map { competitor in
                (competitor.segmentRecords[key] ?? []).filter { $0.turn >= turn - 7 }.reduce(0) {
                    $0 + $1.competitorSales
                }
            }.max() ?? 0
            guard ownSales > max(otherStoreBest, competitorBest) else { return nil }
            return (key, ownSales)
        }.max(by: { $0.1 < $1.1 })?.0
    }

    func regionalNicheLeaderLabel(for store: Store) -> String? {
        guard let key = regionalNicheLeaderKey(for: store) else { return nil }
        return "地域ニッチNo.1・\(key.productKind.name)"
    }

    /// 腕の良い整備担当から順に、使った工数を記録する。
    private func recordServiceEffort(_ amount: Int, storeIndex: Int) {
        let technicians = stores[storeIndex].employees.indices
            .filter { stores[storeIndex].employees[$0].assignment == .service }
            .sorted { stores[storeIndex].employees[$0].serviceSkill > stores[storeIndex].employees[$1].serviceSkill }
        var remaining = amount
        for index in technicians where remaining > 0 {
            let allocation = min(remaining, stores[storeIndex].employees[index].remainingWorkEffort)
            stores[storeIndex].employees[index].currentWeekPerformance.workEffortUsed += allocation
            remaining -= allocation
        }
    }

    /// 車検と点検の時期が来た固定客を迎える。整備担当の工数は、在庫の商品化より先に使う。
    func serveReturningCustomers(notes: inout [String]) -> [UUID: AfterServiceWeek] {
        var weeks: [UUID: AfterServiceWeek] = [:]
        replacementCustomers = [:]
        for index in stores.indices where stores[index].isOperational && !stores[index].customers.isEmpty {
            let store = stores[index]
            let today = turn + 1
            let capacity = store.handlesInspections ? store.weeklyWorkshopLabor : 0
            let returnRates = [false, true].map(store.inspectionReturnRate(hadCheckup:))
            var week = AfterServiceWeek(turn: today)
            var labor = capacity
            var remaining: [ServiceCustomer] = []
            for (offset, visitor) in store.customers.enumerated() {
                var customer = visitor
                let seed = today * 15_013 + store.plotID * 331 + offset * 89
                let isPremium = isPremiumVehicle(customer.modelID)
                if customer.inspectionTurn <= today {
                    guard marketRoll(seed: seed + 3) < returnRates[customer.hadCheckup ? 1 : 0] else {
                        week.departures += 1
                        continue
                    }
                    guard marketRoll(seed: seed + 5) >= customer.replacementRate else {
                        week.replacements += 1
                        replacementCustomers[store.id, default: []].append(customer)
                        continue
                    }
                    var ticket = ServiceTicket.inspection(customer.category, isPremium: isPremium)
                    if ticket.work <= labor {
                        labor -= ticket.work
                        week.inspections += 1
                    } else {
                        ticket = ticket.outsourced
                        week.outsourcedInspections += 1
                    }
                    week.revenue += ticket.price
                    week.cost += ticket.cost
                    customer.inspections += 1
                    customer.inspectionTurn = today + GameTuning.LoyalCustomers.inspectionInterval
                    customer.hadCheckup = false
                } else if customer.isCheckupDue(at: today), marketRoll(seed: seed + 7) < store.carePlan.checkupRate {
                    let ticket = ServiceTicket.checkup(customer.category, isPremium: isPremium)
                    if ticket.work <= labor {
                        labor -= ticket.work
                        week.checkups += 1
                        week.revenue += ticket.price
                        week.cost += ticket.cost
                        customer.hadCheckup = true
                    }
                }
                remaining.append(customer)
            }
            stores[index].customers = remaining
            stores[index].afterServiceWeeks.insert(week, at: 0)
            if stores[index].afterServiceWeeks.count > 12 { stores[index].afterServiceWeeks.removeLast() }
            weeks[store.id] = week
            recordServiceEffort(capacity - labor, storeIndex: index)
            if let technician = store.employees.filter({ $0.assignment == .service }).max(by: { $0.serviceSkill < $1.serviceSkill }) {
                updateEmployeePerformance(employeeID: technician.id, storeIndex: index) {
                    $0.servicesCompleted += week.inspections + week.checkups
                }
            }
            if let note = afterServiceNote(week) { notes.append("\(store.name)：\(note)") }
            if week.replacements > 0 {
                notes.append("\(store.name)：車検の時期を迎えた固定客\(week.replacements)組が、買い替えの商談に来ます")
            }
        }
        return weeks
    }

    private func afterServiceNote(_ week: AfterServiceWeek) -> String? {
        let inspections = week.inspections + week.outsourcedInspections
        var visits: [String] = []
        if inspections > 0 {
            visits.append("車検\(inspections)件" + (week.outsourcedInspections > 0 ? "（うち\(week.outsourcedInspections)件は提携工場）" : ""))
        }
        if week.checkups > 0 { visits.append("点検・修理\(week.checkups)件") }
        var parts: [String] = []
        if !visits.isEmpty { parts.append("\(visits.joined(separator: "、"))で粗利\(week.grossProfit.currency)") }
        if week.departures > 0 { parts.append("\(week.departures)組はよその店へ移りました") }
        return parts.isEmpty ? nil : "固定客の整備 " + parts.joined(separator: "、")
    }

    func progressWorkshopProjects(notes: inout [String]) {
        for storeIndex in stores.indices {
            var labor = stores[storeIndex].weeklyWorkshopLabor
            let ordered = stores[storeIndex].inventory.indices
                .filter { stores[storeIndex].inventory[$0].workshopProject != nil }
                .sorted { lhs, rhs in
                    let left = stores[storeIndex].inventory[lhs].workshopProject!
                    let right = stores[storeIndex].inventory[rhs].workshopProject!
                    if left.priority != right.priority { return left.priority > right.priority }
                    if left.startedTurn != right.startedTurn { return left.startedTurn < right.startedTurn }
                    // UUID はゲームの乱数 seed とは独立して生成されるため、
                    // 同条件の案件は永続配列上の順序で安定的に処理する。
                    return lhs < rhs
                }
            for batchIndex in ordered {
                guard var project = stores[storeIndex].inventory[batchIndex].workshopProject else { continue }
                if project.outsourced {
                    project.outsourcedWeeksRemaining -= 1
                } else if project.remainingWork > 0, labor > 0 {
                    let allocation = min(GameTuning.Specialty.weeklyWorkLimitPerProject, labor, project.remainingWork)
                    project.remainingWork -= allocation
                    labor -= allocation
                    recordServiceEffort(allocation, storeIndex: storeIndex)
                } else if project.remainingWork <= 0, project.inspectionWeeksRemaining > 0 {
                    project.inspectionWeeksRemaining -= 1
                }
                let completed = project.outsourced
                    ? project.outsourcedWeeksRemaining <= 0
                    : project.remainingWork <= 0 && project.inspectionWeeksRemaining <= 0
                if !completed {
                    stores[storeIndex].inventory[batchIndex].workshopProject = project
                    continue
                }
                stores[storeIndex].inventory[batchIndex].condition = project.targetCondition
                if let completedState = project.kind.productState {
                    stores[storeIndex].inventory[batchIndex].productState = completedState
                }
                stores[storeIndex].inventory[batchIndex].productGrade = project.targetGrade
                if [.repair, .refurbishment].contains(project.kind) {
                    stores[storeIndex].inventory[batchIndex].fault = .none
                    stores[storeIndex].inventory[batchIndex].faultRevealed = true
                }
                stores[storeIndex].inventory[batchIndex].workshopProject = nil
                stores[storeIndex].inventory[batchIndex].dispositionPlan = .retail
                stores[storeIndex].expertise.add(
                    category: stores[storeIndex].inventory[batchIndex].category,
                    purpose: stores[storeIndex].inventory[batchIndex].productState.purpose,
                    project: project.kind,
                    points: project.outsourced
                        ? GameTuning.Specialty.expertisePerOutsourcedProject : GameTuning.Specialty.expertisePerInHouseProject
                )
                stores[storeIndex].completedProjects[project.kind, default: 0] += 1
                companyExpertise.add(
                    category: stores[storeIndex].inventory[batchIndex].category,
                    purpose: stores[storeIndex].inventory[batchIndex].productState.purpose,
                    project: project.kind,
                    points: project.outsourced
                        ? GameTuning.Specialty.expertisePerOutsourcedProject : GameTuning.Specialty.expertisePerInHouseProject
                )
                if !project.outsourced,
                   let technicianID = stores[storeIndex].employees.filter({ $0.assignment == .service }).max(by: { $0.serviceSkill < $1.serviceSkill })?.id {
                    awardEmployeeExperience(employeeID: technicianID, storeIndex: storeIndex, focus: .service, successful: true)
                    updateEmployeePerformance(employeeID: technicianID, storeIndex: storeIndex) { $0.servicesCompleted += 1 }
                }
                let completedProductKind = marketProductKind(for: stores[storeIndex].inventory[batchIndex])
                let gradeText = project.targetGrade.map { "・\($0.name(for: completedProductKind))" } ?? ""
                notes.append("\(stores[storeIndex].name)：\(stores[storeIndex].inventory[batchIndex].vehicleName)の\(project.kind.name)\(gradeText)が完成（\(project.targetCondition.displayText)）")
            }

            let storeID = stores[storeIndex].id
            let orderIndices = customerCustomizationOrders.indices
                .filter {
                    customerCustomizationOrders[$0].storeID == storeID
                        && customerCustomizationOrders[$0].status == .active
                }
                .sorted {
                    let left = customerCustomizationOrders[$0]
                    let right = customerCustomizationOrders[$1]
                    if left.priority != right.priority { return left.priority > right.priority }
                    return (left.startedTurn ?? left.generatedTurn) < (right.startedTurn ?? right.generatedTurn)
                }
            var completedOrderIDs: Set<UUID> = []
            for orderIndex in orderIndices {
                if customerCustomizationOrders[orderIndex].remainingWork > 0, labor > 0 {
                    let allocation = min(
                        GameTuning.Specialty.weeklyWorkLimitPerProject, labor, customerCustomizationOrders[orderIndex].remainingWork
                    )
                    customerCustomizationOrders[orderIndex].remainingWork -= allocation
                    labor -= allocation
                    recordServiceEffort(allocation, storeIndex: storeIndex)
                } else if customerCustomizationOrders[orderIndex].remainingWork <= 0,
                          customerCustomizationOrders[orderIndex].inspectionWeeksRemaining > 0 {
                    customerCustomizationOrders[orderIndex].inspectionWeeksRemaining -= 1
                }
                guard customerCustomizationOrders[orderIndex].remainingWork <= 0,
                      customerCustomizationOrders[orderIndex].inspectionWeeksRemaining <= 0 else { continue }
                let order = customerCustomizationOrders[orderIndex]
                cash += order.quotedRevenue
                stores[storeIndex].pendingCustomizationRevenue += order.quotedRevenue
                stores[storeIndex].pendingCustomizationCOGS += order.materialCost
                stores[storeIndex].expertise.add(
                    category: order.category,
                    purpose: order.kind.productState?.purpose,
                    project: order.kind,
                    points: GameTuning.Specialty.expertisePerInHouseProject
                )
                stores[storeIndex].completedProjects[order.kind, default: 0] += 1
                companyExpertise.add(
                    category: order.category,
                    purpose: order.kind.productState?.purpose,
                    project: order.kind,
                    points: GameTuning.Specialty.expertisePerInHouseProject
                )
                completedOrderIDs.insert(order.id)
                let orderProductKind = MarketProductKind.resolve(
                    productState: order.kind.productState ?? .stock,
                    isRareClassic: VehicleCatalog.entry(id: order.modelID)?.isRareClassic == true
                )
                notes.append("\(stores[storeIndex].name)：持ち込み\(order.vehicleName)の\(order.kind.name)・\(order.grade.name(for: orderProductKind))が完成（売上\(order.quotedRevenue.currency)）")
            }
            if !completedOrderIDs.isEmpty {
                customerCustomizationOrders.removeAll { completedOrderIDs.contains($0.id) }
            }
        }
    }

    /// 部品も工賃も高い車。
    func isPremiumVehicle(_ modelID: String) -> Bool {
        guard let model = VehicleCatalog.entry(id: modelID) else { return false }
        return model.origin == .imported || model.isRareClassic
    }

    func setCarePlan(_ plan: CustomerCarePlan, at storeID: UUID) {
        guard let index = stores.firstIndex(where: { $0.id == storeID }) else { return }
        stores[index].carePlan = plan
        save()
    }

    private func repairWork(for fault: MechanicalFaultSeverity) -> Int {
        switch fault {
        case .none: 0
        case .minor: GameTuning.Specialty.repairWork.minor
        case .major: GameTuning.Specialty.repairWork.major
        case .immobile: GameTuning.Specialty.repairWork.immobile
        }
    }

    private func faultRepairBaseCost(category: VehicleCategory, fault: MechanicalFaultSeverity) -> Int {
        fault == .none ? 0 : max(24, category.purchaseCost * max(2, fault.requiredWork) / 15)
    }

    func restorationQuote(
        category: VehicleCategory,
        fault: MechanicalFaultSeverity,
        condition: VehicleConditionProfile,
        storeID: UUID?
    ) -> VehicleRestorationQuote {
        let target = condition.restoredForRetail
        let exteriorDeficit = max(0, VehicleConditionProfile.retailTarget - condition.exterior)
        let interiorDeficit = max(0, VehicleConditionProfile.retailTarget - condition.interior)
        let mechanicalDeficit = max(0, VehicleConditionProfile.retailTarget - condition.mechanical)
        let weightedDeficit = exteriorDeficit + interiorDeficit + mechanicalDeficit * 2
        let conditionCost = weightedDeficit == 0
            ? 0
            : max(6, Int(ceil(Double(category.purchaseCost * weightedDeficit) / 300.0)))
        let faultCost = faultRepairBaseCost(category: category, fault: fault)
        let baseCost = conditionCost + faultCost
        guard baseCost > 0 else {
            return VehicleRestorationQuote(
                currentCondition: condition,
                targetCondition: target,
                fault: fault,
                baseCost: 0,
                finalCost: 0
            )
        }
        let outsourceBaseline = Int(
            (Double(baseCost) * OutsourcePartnerKind.generalRepair.costMultiplier).rounded()
        )
        guard let storeID,
              let store = stores.first(where: { $0.id == storeID }),
              hasServiceTechnician(storeID: storeID),
              store.serviceBays > store.inventory.filter({
                  $0.workshopProject?.outsourced == false
                      && $0.workshopProject?.kind.usesCustomizationBay == false
              }).count else {
            return VehicleRestorationQuote(
                currentCondition: condition,
                targetCondition: target,
                fault: fault,
                baseCost: baseCost,
                finalCost: max(1, outsourceBaseline)
            )
        }
        let finalRate = max(
            GameTuning.Specialty.inHouseMinimumCostPercent,
            100 - employeeServiceCostDiscount(for: storeID) - GameTuning.Specialty.workshopDiscountPercent
        )
        return VehicleRestorationQuote(
            currentCondition: condition,
            targetCondition: target,
            fault: fault,
            baseCost: baseCost,
            finalCost: max(1, Int((Double(outsourceBaseline) * Double(finalRate) / 100).rounded()))
        )
    }
}
