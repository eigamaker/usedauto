import Foundation

extension GameEngine {
    func catalogMarketIndex(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Double {
        let identifierSeed = model.id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let movement = deterministicVariation(seed: (turn / 13) * 97 + identifierSeed)
        let age = max(0, turn - model.launchTurn)
        let newModelLift = age <= 13 ? 1.22 : age <= 39 ? 1.12 : age <= 78 ? 1.05 : 1.0
        let economyEffect: Double
        switch model.category {
        case .suv, .sports, .sedan:
            economyEffect = min(1.35, max(0.65,
                1 + (householdPurchasingPowerIndex - 1) * 0.85
                    + (economicState.consumerConfidenceIndex - 1) * 0.35
            ))
        case .kei, .compact:
            economyEffect = min(1.28, max(0.82,
                1 - (householdPurchasingPowerIndex - 1) * 0.45
            ))
        case .pickup:
            economyEffect = min(1.30, max(0.70,
                1 + (economicState.realActivityIndex - 1) * 0.70
                    + (economicState.creditAvailabilityIndex - 1) * 0.30
            ))
        case .minivan:
            economyEffect = min(1.20, max(0.80,
                1 + (householdPurchasingPowerIndex - 1) * 0.30
            ))
        }
        let newerGenerations = VehicleCatalog.newerGenerationCount(for: model, through: turn)
        let replacementEffect = max(0.70, pow(0.93, Double(newerGenerations)))
        return min(1.85, max(0.38, vehicleDemand(model.category, in: kind) * model.customerDemandIndex * movement * newModelLift * economyEffect * powertrainDemandFactor(for: model, in: kind) * replacementEffect))
    }

    func powertrainDemandFactor(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Double {
        let transition = min(1, max(0, Double(turn) / Double(maxTurns)))
        let fuelSignal = min(1.5, max(-1.0, (gasolinePrice - Self.gasolineBaseline) / 45))
        switch model.powertrain {
        case .electric:
            let infrastructure: Double
            switch kind {
            case .emerging: infrastructure = 1.14
            case .downtown: infrastructure = 1.10
            case .station: infrastructure = 1.06
            case .suburb: infrastructure = 1.00
            case .highway: infrastructure = 0.92
            case .industrial: infrastructure = 0.88
            }
            let commercialPenalty = [.minivan, .pickup].contains(model.category) ? 0.90 + transition * 0.10 : 1.0
            return min(1.85, max(0.48, (0.82 + transition * 0.50 + fuelSignal * 0.30) * infrastructure * commercialPenalty))
        case .hybrid:
            return min(1.45, max(0.78, 1.00 + transition * 0.12 + fuelSignal * 0.16))
        case .gasoline:
            let efficientSegment = [.kei, .compact].contains(model.category) ? 0.08 : 0
            return min(1.32, max(0.55, 1.06 - transition * 0.20 - fuelSignal * 0.22 + efficientSegment))
        case .diesel:
            let workVehicle = [.minivan, .pickup].contains(model.category) ? 0.13 : 0
            return min(1.30, max(0.60, 1.00 - transition * 0.16 - fuelSignal * 0.10 + workVehicle))
        }
    }

    func electricTrendIndex(in kind: DistrictKind) -> Int {
        let electricModels = VehicleCatalog.releasedNewCars(through: turn).filter { $0.isEV && !$0.isRareClassic }
        guard !electricModels.isEmpty else { return 0 }
        let average = electricModels.reduce(0.0) { $0 + powertrainDemandFactor(for: $1, in: kind) } / Double(electricModels.count)
        return Int((average * 100).rounded())
    }

    var usedMarketEVShare: Int {
        let available = VehicleCatalog.available(through: turn).filter { !$0.isRareClassic }
        guard !available.isEmpty else { return 0 }
        return Int((Double(available.filter(\.isEV).count) / Double(available.count) * 100).rounded())
    }

    func usedMarketSupplyFactor(for model: VehicleCatalogEntry) -> Double {
        if model.launchTurn == 0 { return 1 }
        let weeks = turn - model.usedMarketTurn
        guard weeks >= 0 else { return 0 }
        return min(1, 0.12 + Double(weeks) / 56.0)
    }

    private func usedMarketScarcityPriceFactor(for model: VehicleCatalogEntry) -> Double {
        if model.launchTurn == 0 { return 1 }
        let weeks = max(0, turn - model.usedMarketTurn)
        return 1 + max(0, 1 - Double(weeks) / 52.0) * 0.18
    }

    private func normalMarketPressure(_ category: VehicleCategory, in kind: DistrictKind) -> Double {
        let demand = vehicleDemand(category, in: kind)
        let supply = vehicleSupply(category, in: kind)
        let imbalance = demand / max(0.20, supply) - 1
        return min(1.06, max(0.94, 1 + imbalance * 0.08))
    }

    private func catalogGenerationDepreciation(for model: VehicleCatalogEntry) -> Double {
        if model.isRareClassic {
            return 1.0
        }
        let yearsSinceLaunch = Double(max(0, turn - model.launchTurn)) / 48.0
        return max(0.58, pow(0.94, yearsSinceLaunch))
    }

    func catalogWholesalePrice(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Int {
        if model.isRareClassic {
            return max(25, Int(Double(model.baseWholesalePrice) * classicMarketIndex))
        }
        let index = catalogMarketIndex(for: model, in: kind)
        let aging = catalogGenerationDepreciation(for: model)
        let scarcity = usedMarketScarcityPriceFactor(for: model)
        let pressure = normalMarketPressure(model.category, in: kind)
        let wholesale = Int(
            Double(model.baseWholesalePrice)
                * (0.86 + index * 0.14)
                * aging
                * scarcity
                * pressure
        )
        let retail = rawCatalogRetailPrice(
            for: model,
            in: kind,
            index: index,
            aging: aging,
            scarcity: scarcity,
            pressure: pressure
        )
        return max(25, min(wholesale, retail * GameTuning.Pricing.wholesaleMaximumPercentOfRetail / 100))
    }

    func catalogRetailPrice(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Int {
        if model.isRareClassic {
            return max(35, Int(Double(model.referenceRetailPrice) * classicMarketIndex))
        }
        let index = catalogMarketIndex(for: model, in: kind)
        let aging = catalogGenerationDepreciation(for: model)
        let scarcity = usedMarketScarcityPriceFactor(for: model)
        let pressure = normalMarketPressure(model.category, in: kind)
        return rawCatalogRetailPrice(
            for: model,
            in: kind,
            index: index,
            aging: aging,
            scarcity: scarcity,
            pressure: pressure
        )
    }

    private func rawCatalogRetailPrice(
        for model: VehicleCatalogEntry,
        in kind: DistrictKind,
        index: Double,
        aging: Double,
        scarcity: Double,
        pressure: Double
    ) -> Int {
        // 軽・コンパクトは高回転型。需要は厚い一方、1台あたりの値付け余地を抑える。
        let volumeSegmentPriceFactor: Double = switch model.category {
        case .kei: 0.92
        case .compact: 0.95
        default: 1.0
        }
        return max(
            35,
            Int(
                Double(model.referenceRetailPrice)
                    * volumeSegmentPriceFactor
                    * (0.78 + index * 0.22)
                    * aging
                    * scarcity
                    * pressure
            )
        )
    }

    func vehicleWholesaleValue(modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality: Double, in kind: DistrictKind) -> Int {
        vehicleMarketValue(modelID: modelID, category: category, modelYear: modelYear, mileage: mileage, quality: quality, in: kind, retail: false)
    }

    func vehicleRetailValue(modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality: Double, in kind: DistrictKind) -> Int {
        vehicleMarketValue(modelID: modelID, category: category, modelYear: modelYear, mileage: mileage, quality: quality, in: kind, retail: true)
    }

    private func trendProcurementPriceFactor(category: VehicleCategory, district: DistrictKind) -> Double {
        segmentTrends.reduce(1.0) { result, trend in
            guard turn >= trend.startTurn + 2,
                  trend.districts.contains(district),
                  trend.categories.contains(category) else { return result }
            let representative = MarketSegmentKey(
                district: district,
                category: category,
                purpose: trend.kind.productKind.customerPurpose,
                productKind: trend.kind.productKind
            )
            let multiplier = trend.multiplier(at: turn)
            guard trend.affects(representative) else { return result }
            return max(result, 1 + max(0, multiplier - 1) * 0.18)
        }
    }

    /// 車名の決まっていない車の、売値の目安。
    func standardRetailPrice(of category: VehicleCategory) -> Int {
        Int(Double(category.purchaseCost) * GameTuning.Pricing.retailMultiplierWithoutModel)
    }

    private func vehicleMarketValue(modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality: Double, in kind: DistrictKind, retail: Bool) -> Int {
        let base: Int
        let model = VehicleCatalog.entry(id: modelID)
        if let model {
            base = retail ? catalogRetailPrice(for: model, in: kind) : catalogWholesalePrice(for: model, in: kind)
        } else {
            base = retail ? standardRetailPrice(of: category) : category.purchaseCost
        }
        let age = max(0, year - min(year, modelYear))
        let ageFactor: Double
        let mileageFactor: Double
        if model?.isRareClassic == true {
            ageFactor = 1.0
            mileageFactor = max(0.72, 1.0 - Double(max(0, mileage)) / 500_000.0 * 0.30)
        } else if model?.origin == .imported {
            // 高額輸入車は残価が高い一方、仕入れにも同じ残価を払う。
            ageFactor = max(0.52, pow(0.925, Double(age)))
            mileageFactor = max(0.68, 1.0 - Double(max(0, mileage)) / 300_000.0 * 0.36)
        } else {
            ageFactor = max(0.38, pow(0.91, Double(age)))
            mileageFactor = max(0.56, 1.0 - Double(max(0, mileage)) / 280_000.0 * 0.45)
        }
        let qualityFactor = model?.isRareClassic == true
            ? max(0.54, 0.35 + min(0.90, max(0.35, quality)) * 0.90)
            : max(0.64, 0.42 + min(0.94, max(0.40, quality)) * 0.72)
        let procurementTrend = retail ? 1.0 : trendProcurementPriceFactor(category: category, district: kind)
        return max(retail ? 30 : 22, Int(Double(base) * ageFactor * mileageFactor * qualityFactor * procurementTrend))
    }

    func catalogPriceTrendPercent(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Int {
        let current = catalogRetailPrice(for: model, in: kind)
        return Int(((Double(current) / Double(max(1, model.referenceRetailPrice))) - 1) * 100)
    }

    func inventoryAgeWeeks(for batch: InventoryBatch) -> Int {
        max(0, turn - batch.acquiredTurn)
    }

    func inventoryAgingValueFactor(for batch: InventoryBatch) -> Double {
        let age = inventoryAgeWeeks(for: batch)
        guard age > GameTuning.Pricing.agingStartWeeks else { return 1.0 }
        return max(GameTuning.Pricing.agingMinimumFactor, 1.0 - Double(age - GameTuning.Pricing.agingStartWeeks) * GameTuning.Pricing.agingLossPerWeek)
    }

    func inventoryFreshnessCloseAdjustment(for batch: InventoryBatch) -> Double {
        let age = inventoryAgeWeeks(for: batch)
        if age <= GameTuning.Closing.freshStockWeeks { return GameTuning.Closing.freshStockBonus }
        if age <= GameTuning.Closing.recentStockWeeks { return GameTuning.Closing.recentStockBonus }
        if age <= GameTuning.Closing.agedStockWeeks { return 0 }
        return -min(GameTuning.Closing.agedStockMaximumPenalty, Double(age - GameTuning.Closing.agedStockWeeks) * GameTuning.Closing.agedStockPenaltyPerWeek)
    }

    func inventoryAgeLabel(for batch: InventoryBatch) -> String {
        let age = inventoryAgeWeeks(for: batch)
        if age <= 2 { return "新入荷" }
        if age <= 12 { return "在庫\(age)週" }
        if age <= 25 { return "滞留\(age)週" }
        return "長期在庫\(age)週"
    }

    func marketProductKind(for batch: InventoryBatch) -> MarketProductKind {
        MarketProductKind.resolve(productState: batch.productState, isRareClassic: batch.isRareClassic)
    }

    func marketProductMatches(actual: MarketProductKind, desired: MarketProductKind) -> Bool {
        switch desired {
        case .standard:
            [.standard, .repaired, .refurbished].contains(actual)
        case .repaired:
            [.repaired, .refurbished].contains(actual)
        case .refurbished:
            actual == .refurbished
        case .camper, .workCargo, .outdoor, .collector, .sportTuned, .welfare, .mobileSales, .kitchenCar:
            actual == desired
        }
    }

    func marketSegmentKey(for batch: InventoryBatch, purpose: CustomerPurpose, district: DistrictKind) -> MarketSegmentKey {
        MarketSegmentKey(
            district: district,
            category: batch.category,
            purpose: purpose,
            productKind: marketProductKind(for: batch)
        )
    }

    func activeTrendMultiplier(for key: MarketSegmentKey, at evaluatedTurn: Int? = nil) -> Double {
        let targetTurn = evaluatedTurn ?? turn
        return segmentTrends.reduce(1.0) { result, trend in
            trend.affects(key) ? max(result, trend.multiplier(at: targetTurn)) : result
        }
    }

    func activeTrendPhaseStrength(for key: MarketSegmentKey, at evaluatedTurn: Int? = nil) -> Double {
        let targetTurn = evaluatedTurn ?? turn
        return segmentTrends.reduce(0.0) { result, trend in
            trend.affects(key) ? max(result, trend.phaseStrength(at: targetTurn)) : result
        }
    }

    /// 客が求める改造の等級の割合。`ignoresTrends` は、今の流行が終わった後の姿を見積もるときに使う。
    func specialtyGradeDemandShares(for key: MarketSegmentKey, ignoresTrends: Bool = false) -> [SpecialtyProductGrade: Double] {
        guard key.productKind.supportsGrades else { return [:] }
        let strength = ignoresTrends ? 0 : activeTrendPhaseStrength(for: key)
        return [
            .low: 0.65 + (0.15 - 0.65) * strength,
            .middle: 0.30 + (0.35 - 0.30) * strength,
            .high: 0.05 + (0.50 - 0.05) * strength
        ]
    }

    func requestedSpecialtyGrade(for key: MarketSegmentKey, seed: Int, ignoresTrends: Bool = false) -> SpecialtyProductGrade? {
        guard key.productKind.supportsGrades else { return nil }
        let shares = specialtyGradeDemandShares(for: key, ignoresTrends: ignoresTrends)
        let lowShare = shares[.low] ?? 0.65
        let middleShare = shares[.middle] ?? 0.30
        let roll = transactionRoll(seed: seed)
        if roll < lowShare { return .low }
        if roll < lowShare + middleShare { return .middle }
        return .high
    }

    func gradeMatches(actual: SpecialtyProductGrade?, desired: SpecialtyProductGrade?) -> Bool {
        guard let desired else { return true }
        return (actual ?? .low) >= desired
    }

    func specialtyPriceCeiling(
        for productKind: MarketProductKind,
        productState: VehicleProductState? = nil,
        grade: SpecialtyProductGrade? = nil
    ) -> Double {
        let stateBase: Double? = switch productState {
        case .sportStreet: GameTuning.Pricing.sportPriceCeiling.street
        case .sportDrift: GameTuning.Pricing.sportPriceCeiling.drift
        case .sportCircuit: GameTuning.Pricing.sportPriceCeiling.circuit
        case .welfareLiftSeat: GameTuning.Pricing.welfarePriceCeiling.liftSeat
        case .welfareWheelchair: GameTuning.Pricing.welfarePriceCeiling.wheelchair
        case .mobileSales: GameTuning.Pricing.mobileBusinessPriceCeiling.mobileSales
        case .kitchenCar: GameTuning.Pricing.mobileBusinessPriceCeiling.kitchenCar
        default: nil
        }
        if let stateBase {
            return stateBase * (grade ?? .low).priceCeilingMultiplier
        }
        let base: Double = switch productKind {
        case .standard: GameTuning.Pricing.productPriceCeiling.standard
        case .repaired: GameTuning.Pricing.productPriceCeiling.repaired
        case .refurbished: GameTuning.Pricing.productPriceCeiling.refurbished
        case .camper: GameTuning.Pricing.productPriceCeiling.camper
        case .workCargo: GameTuning.Pricing.productPriceCeiling.workCargo
        case .outdoor: GameTuning.Pricing.productPriceCeiling.outdoor
        case .collector: GameTuning.Pricing.productPriceCeiling.collector
        case .sportTuned: GameTuning.Pricing.productPriceCeiling.sportTuned
        case .welfare: GameTuning.Pricing.productPriceCeiling.welfare
        case .mobileSales: GameTuning.Pricing.productPriceCeiling.mobileSales
        case .kitchenCar: GameTuning.Pricing.productPriceCeiling.kitchenCar
        }
        return base * (productKind.supportsGrades ? (grade ?? .low).priceCeilingMultiplier : 1)
    }

    func specialtyReferenceRetail(for model: VehicleCatalogEntry) -> Double {
        Double(model.referenceRetailPrice) * (model.isRareClassic ? classicMarketIndex : 1)
    }

    func specialtyReadiness(for store: Store, productKind: MarketProductKind) -> Double {
        guard productKind.isNiche else { return 1 }
        let categories = Set(nicheCategories(for: productKind))
        let policyPurpose = productKind != .collector
            && store.marketPolicy.targetPurpose == productKind.customerPurpose
        let categoryFit = !store.marketPolicy.priorityCategories.isDisjoint(with: categories)
        let project = brandProjectKind(for: productKind)
        let facilityReady = project.usesCustomizationBay
            ? store.facilities.contains(.customWorkshop)
            : store.facilities.contains(.serviceWorkshop)
        let staffReady = store.employees.contains { $0.assignment == .service }
        let expertise = min(1, (store.expertise.project(project) + companyExpertise.project(project) * GameTuning.Specialty.companyExpertiseShare) / 50)
        let recognition = Double(specialtyBrandProfile(for: store, productKind: productKind).recognition) / 100
        return min(1,
            (policyPurpose ? 0.25 : 0)
            + (categoryFit ? 0.15 : 0)
            + (facilityReady ? 0.20 : 0)
            + (staffReady ? 0.10 : 0)
            + expertise * 0.20
            + recognition * 0.10
        )
    }

    func segmentWillingnessFactor(
        for key: MarketSegmentKey,
        store: Store? = nil,
        productState: VehicleProductState? = nil,
        grade: SpecialtyProductGrade? = nil,
        ignoresTrends: Bool = false
    ) -> Double {
        let normalizedTrend = ignoresTrends ? 0 : activeTrendPhaseStrength(for: key)
        let readiness = store.map { specialtyReadiness(for: $0, productKind: key.productKind) } ?? 0.65
        let ceiling = specialtyPriceCeiling(for: key.productKind, productState: productState, grade: grade)
        return 1 + (ceiling - 1) * normalizedTrend * readiness
    }

    func specialtyMarketFactor(for batch: InventoryBatch, in district: DistrictKind) -> Double {
        let productFactor: Double
        switch batch.productState {
        case .stock: productFactor = 1.0
        case .serviced: productFactor = GameTuning.Pricing.servicedPriceFactor
        case .repaired: productFactor = GameTuning.Pricing.repairedPriceFactor
        case .refurbished:
            productFactor = batch.isRareClassic ? GameTuning.Pricing.refurbishedPriceFactor.classic : GameTuning.Pricing.refurbishedPriceFactor.other
        case .camper, .workCargo, .outdoor,
             .sportStreet, .sportDrift, .sportCircuit,
             .welfareLiftSeat, .welfareWheelchair,
             .mobileSales, .kitchenCar:
            // 用途改装の価値は来店客の用途と一致した時にのみ上乗せする。
            productFactor = 1.0
        }
        let districtFactor: Double
        if batch.isRareClassic {
            switch district {
            case .emerging: districtFactor = 1.18
            case .downtown: districtFactor = 1.14
            case .industrial, .highway: districtFactor = 1.02
            case .suburb: districtFactor = 0.88
            case .station: districtFactor = 0.82
            }
        } else {
            districtFactor = 1.0
        }
        return productFactor * districtFactor
    }

    func productPurposeValueFactor(for batch: InventoryBatch, purpose: CustomerPurpose) -> Double {
        switch batch.productState {
        case .camper:
            return purpose == .camper ? GameTuning.Pricing.camperPurposeValueFactor.matching : GameTuning.Pricing.camperPurposeValueFactor.other
        case .workCargo:
            return [.work, .corporate].contains(purpose)
                ? GameTuning.Pricing.workPurposeValueFactor.matching : GameTuning.Pricing.workPurposeValueFactor.other
        case .outdoor:
            return purpose == .outdoor ? GameTuning.Pricing.outdoorPurposeValueFactor.matching : GameTuning.Pricing.outdoorPurposeValueFactor.other
        case .sportStreet, .sportDrift, .sportCircuit:
            return purpose == .performance ? GameTuning.Pricing.sportPurposeValueFactor.matching : GameTuning.Pricing.sportPurposeValueFactor.other
        case .welfareLiftSeat, .welfareWheelchair:
            return purpose == .welfare ? GameTuning.Pricing.welfarePurposeValueFactor.matching : GameTuning.Pricing.welfarePurposeValueFactor.other
        case .mobileSales, .kitchenCar:
            return purpose == .mobileBusiness
                ? GameTuning.Pricing.mobileBusinessPurposeValueFactor.matching : GameTuning.Pricing.mobileBusinessPurposeValueFactor.other
        default: return 1.0
        }
    }

    func productizationMarketValueAddition(for batch: InventoryBatch) -> Int {
        let recoveryRate: Double = switch batch.productState {
        case .stock: 0
        case .serviced: GameTuning.Pricing.servicedCostRecoveryRate
        case .repaired: GameTuning.Pricing.repairedCostRecoveryRate
        case .refurbished: GameTuning.Pricing.refurbishedCostRecoveryRate
        case .camper, .workCargo, .outdoor,
             .sportStreet, .sportDrift, .sportCircuit,
             .welfareLiftSeat, .welfareWheelchair,
             .mobileSales, .kitchenCar:
            // 用途改装はまず架装費を全額回収する。付加価値による粗利の増加は
            // customizationValueSupportedPrice で、改造前の車両粗利を基準に加える。
            1.0
        }
        return Int((Double(batch.valueAddedInvestment) * recoveryRate).rounded())
    }

    func customizationValueSupportedPrice(
        for batch: InventoryBatch,
        baseVehiclePrice: Int
    ) -> Int? {
        guard batch.valueAddedInvestment > 0 else { return nil }
        switch batch.productState {
        case .camper, .workCargo, .outdoor,
             .sportStreet, .sportDrift, .sportCircuit,
             .welfareLiftSeat, .welfareWheelchair,
             .mobileSales, .kitchenCar:
            break
        case .stock, .serviced, .repaired, .refurbished:
            return nil
        }

        let originalVehicleCost = max(0, batch.averageCost - batch.valueAddedInvestment)
        let baseGrossProfit = max(0, baseVehiclePrice - originalVehicleCost)
        let grade = batch.productGrade ?? .low
        let valueAddedProfit = max(
            5,
            max(
                Int((Double(baseGrossProfit) * grade.customizationBaseGrossProfitGrowthRate).rounded()),
                Int((Double(batch.valueAddedInvestment) * grade.customizationInvestmentMarginRate).rounded())
            )
        )
        return baseVehiclePrice + batch.valueAddedInvestment + valueAddedProfit
    }

    func specialtyCloseAdjustment(for batch: InventoryBatch, purpose: CustomerPurpose, in district: DistrictKind) -> Double {
        if let productPurpose = batch.productState.purpose {
            let matches = productPurpose == purpose || (productPurpose == .work && purpose == .corporate)
            return matches ? GameTuning.Closing.customizedPurposeEffect.matching : GameTuning.Closing.customizedPurposeEffect.other
        }
        if batch.isRareClassic {
            switch district {
            case .emerging: return 0.10
            case .downtown: return 0.07
            case .industrial, .highway: return -0.02
            case .suburb: return -0.16
            case .station: return -0.22
            }
        }
        return 0
    }
}
