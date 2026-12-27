import Foundation

extension GameEngine {
    func bestCompetitorSaleOffer(
        category: VehicleCategory,
        purpose: CustomerPurpose,
        district: DistrictKind,
        productKind: MarketProductKind = .standard,
        desiredGrade: SpecialtyProductGrade? = nil
    ) -> CompetitorOfferBenchmark? {
        competitors.compactMap { competitor -> CompetitorOfferBenchmark? in
            let candidates = competitor.branches
                .filter { plot(id: $0.plotID)?.district == district }
                .flatMap(\.inventory)
                .filter {
                    $0.category == category
                        && $0.count > 0
                        && marketProductMatches(actual: $0.marketProductKind, desired: productKind)
                        && gradeMatches(actual: $0.productGrade, desired: desiredGrade)
                }
            guard let bucket = candidates.min(by: {
                Double($0.averageCost) * $0.averageQuality < Double($1.averageCost) * $1.averageQuality
            }), let branch = competitor.branches.first(where: {
                plot(id: $0.plotID)?.district == district && $0.inventory.contains(where: { $0.id == bucket.id })
            }) else { return nil }
            let purposeFactor = bucket.purpose == purpose ? 1.08 : 1.0
            let key = MarketSegmentKey(district: district, category: category, purpose: purpose, productKind: productKind)
            let price = max(25, Int(Double(bucket.averageCost)
                * (1.22 + competitor.strength * 0.10)
                * branch.priceIndex
                * purposeFactor
                * segmentWillingnessFactor(
                    for: key,
                    productState: bucket.productState,
                    grade: bucket.productGrade
                )))
            let cappedPrice = bucket.marketProductKind.supportsGrades
                ? min(price, competitorSpecialtyPriceCap(for: bucket))
                : price
            return CompetitorOfferBenchmark(competitorID: competitor.id, price: cappedPrice, quality: bucket.averageQuality, category: category, purpose: bucket.purpose, productKind: bucket.marketProductKind, productGrade: bucket.productGrade)
        }.min(by: { $0.price < $1.price })
    }

    private func competitorSpecialtyPriceCap(for bucket: CompetitorInventoryBucket) -> Int {
        let approximateReferenceRetail = Double(bucket.category.purchaseCost) * 1.40
        return Int(approximateReferenceRetail * specialtyPriceCeiling(
            for: bucket.marketProductKind,
            productState: bucket.productState,
            grade: bucket.productGrade
        ))
    }

    func buyerLeads(for storeID: UUID) -> [BuyerLead] {
        buyerLeads.filter { $0.storeID == storeID }
    }

    func customerTrafficFactors(for store: Store) -> [ResultCause] {
        guard let plot = plot(id: store.plotID) else { return [] }
        let district = district(for: plot)
        let stocked = store.inventory.filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }
        let inventoryDemand = stocked.isEmpty ? 0.45 : stocked.reduce(0.0) {
            $0 + (district.demands[$1.category] ?? 0.55)
        } / Double(stocked.count)
        let location = plot.visibility * plot.access * plot.traffic
        return [
            ResultCause("日経平均 \(nikkeiAverageYen.formatted())円", (economicIndex - 1) * 5.0),
            ResultCause("中古車需要 \(marketDemandPercentage)%", (marketDemandIndex - 1) * 5.0),
            ResultCause("地域人口 \(district.population.formatted())人", (Double(district.population) / 70_000.0 - 1) * 3.0),
            ResultCause("販売客の口コミ", (store.customerReviewAttraction(for: .buyer) - 1) * 8.0),
            ResultCause("立地・交通", (location - 1) * 3.0),
            ResultCause("広告・認知", (advertisingEffect(for: store) - 1) * 3.0),
            ResultCause(stocked.isEmpty ? "希望車種の在庫なし" : "地域需要と在庫", (inventoryDemand - 1) * 4.0),
            ResultCause("近隣競争", (marketShare(for: store) - 0.5) * 5.0)
        ]
    }

    // 最初の仕入れで商談を試せるようにする。成否は通常の価格・車両条件で判定する。
    func ensureOpeningBuyer(for first: InventoryBatch, storeIndex: Int) {
        let store = stores[storeIndex]
        guard let district = plot(id: store.plotID)?.district else { return }
        let price = saleQuote(for: first, store: store, district: district).price
        let hasProspect = buyerLeads.contains {
            $0.storeID == store.id && $0.desiredCategory == first.category
                && vehicleAcceptance(lead: $0, batch: first).factor >= 0.4
                && budgetAcceptance(payment: price, lead: $0) >= 0.4
        }
        guard !hasProspect else { return }
        let purpose = defaultCustomerPurpose(for: first.category, seed: store.plotID + 73)
        let lead = BuyerLead(
            id: UUID(), storeID: store.id, preference: .category(first.category),
            budget: Int(Double(price) / store.priceIndex), minimumQuality: 0.80,
            minimumModelYear: year - 12, maximumMileage: 140_000,
            priceSensitivity: 1, generatedTurn: turn, purpose: purpose
        )
        buyerLeads.append(lead)
        stores[storeIndex].weeklyBuyerArrivals += 1
        registerSegmentDemand(segmentKey(for: lead))
    }

    func tradeInAssessment(for tradeIn: TradeInVehicle, storeID: UUID) -> VehicleAssessment {
        let fault: MechanicalFaultSeverity = tradeIn.repairCost > 0 ? .minor : .none
        let restoration = restorationQuote(
            category: tradeIn.category,
            fault: fault,
            condition: tradeIn.condition,
            storeID: storeID
        )
        return vehicleAssessment(
            source: .tradeIn,
            condition: tradeIn.condition,
            fault: fault,
            actualRepairCost: restoration.finalCost,
            storeID: storeID,
            seed: tradeIn.modelYear * 107 + tradeIn.mileage / 100 + categoryIndex(tradeIn.category)
        )
    }

    func canStartInventorySaleCampaign(storeID: UUID, tier: InventorySaleTier) -> Bool {
        guard let store = stores.first(where: { $0.id == storeID }),
              store.isOperational,
              store.inventorySaleCampaign == nil,
              store.inventorySaleCooldownWeeks == 0 else { return false }
        let saleableCount = store.inventory.filter {
            $0.count > 0 && !$0.isInWorkshop && !$0.isReserved
        }.reduce(0) { $0 + $1.count }
        let requiredStock = Int(ceil(Double(store.type.capacity) * 0.40))
        return saleableCount >= requiredStock
            && cash >= tier.advertisingCost(capacity: store.type.capacity)
    }

    @discardableResult
    func startInventorySaleCampaign(storeID: UUID, tier: InventorySaleTier) -> Bool {
        guard canStartInventorySaleCampaign(storeID: storeID, tier: tier),
              let index = stores.firstIndex(where: { $0.id == storeID }) else { return false }
        let cost = tier.advertisingCost(capacity: stores[index].type.capacity)
        cash -= cost
        finance.operatingCF -= cost
        stores[index].inventorySaleCampaign = InventorySaleCampaign(
            tier: tier,
            startedTurn: turn,
            remainingWeeks: 4
        )
        save()
        return true
    }

    func customizationOrders(for storeID: UUID) -> [CustomerCustomizationOrder] {
        customerCustomizationOrders
            .filter { $0.storeID == storeID }
            .sorted {
                if $0.status != $1.status { return $0.status == .active }
                if $0.priority != $1.priority { return $0.priority > $1.priority }
                return $0.generatedTurn < $1.generatedTurn
            }
    }

    @discardableResult
    func acceptCustomizationOrder(_ orderID: UUID) -> Bool {
        guard let orderIndex = customerCustomizationOrders.firstIndex(where: {
            $0.id == orderID && $0.status == .pending
        }),
        let storeIndex = stores.firstIndex(where: {
            $0.id == customerCustomizationOrders[orderIndex].storeID
        }) else { return false }
        let order = customerCustomizationOrders[orderIndex]
        let activeInventoryBays = stores[storeIndex].inventory.filter {
            $0.workshopProject?.outsourced == false
                && $0.workshopProject?.kind.usesCustomizationBay == order.kind.usesCustomizationBay
        }.count
        let activeOrderBays = customerCustomizationOrders.filter {
            $0.storeID == order.storeID
                && $0.status == .active
                && $0.kind.usesCustomizationBay == order.kind.usesCustomizationBay
        }.count
        let requiredFacility: StoreFacility = order.kind.usesCustomizationBay ? .customWorkshop : .serviceWorkshop
        guard stores[storeIndex].facilities.contains(requiredFacility),
              stores[storeIndex].employees.contains(where: { $0.assignment == .service }),
              activeInventoryBays + activeOrderBays < stores[storeIndex].bays(for: order.kind),
              cash >= order.materialCost else { return false }
        cash -= order.materialCost
        finance.operatingCF -= order.materialCost
        customerCustomizationOrders[orderIndex].status = .active
        customerCustomizationOrders[orderIndex].startedTurn = turn
        save()
        return true
    }

    func declineCustomizationOrder(_ orderID: UUID) {
        customerCustomizationOrders.removeAll { $0.id == orderID && $0.status == .pending }
        save()
    }

    func setCustomizationOrderPriority(_ orderID: UUID, priority: Int) {
        guard let index = customerCustomizationOrders.firstIndex(where: {
            $0.id == orderID && $0.status == .active
        }) else { return }
        customerCustomizationOrders[index].priority = min(3, max(0, priority))
        save()
    }

    func manualSaleQuote(storeID: UUID, category: VehicleCategory) -> (price: Int, grossProfit: Int)? {
        guard let inventoryID = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.category == category && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved })?.id else { return nil }
        return manualSaleQuote(storeID: storeID, inventoryID: inventoryID)
    }

    func manualSaleQuote(storeID: UUID, inventoryID: UUID) -> (price: Int, grossProfit: Int)? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID),
              let batch = store.inventory.first(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }) else { return nil }
        return saleQuote(for: batch, store: store, district: plot.district)
    }

    struct PricedVehicle {
        let batch: InventoryBatch
        let price: Int
    }

    func pricedInventory(for store: Store) -> [PricedVehicle] {
        guard let district = plot(id: store.plotID)?.district else { return [] }
        return store.inventory.compactMap { batch in
            guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved else { return nil }
            let price = saleQuote(for: batch, store: store, district: district).price
            return PricedVehicle(batch: batch, price: price)
        }
    }

    func saleQuote(for batch: InventoryBatch, store: Store, district: DistrictKind) -> (price: Int, grossProfit: Int) {
        let baseVehicleMarketValue = vehicleRetailValue(
            modelID: batch.modelID,
            category: batch.category,
            modelYear: batch.modelYear,
            mileage: batch.mileage,
            quality: batch.quality,
            in: district
        )
        let ordinaryMarketValue = baseVehicleMarketValue + productizationMarketValueAddition(for: batch)
        let specialistReferenceFloor: Int
        if let model = VehicleCatalog.entry(id: batch.modelID),
           [.sportStreet, .sportDrift, .sportCircuit,
            .welfareLiftSeat, .welfareWheelchair,
            .mobileSales, .kitchenCar].contains(batch.productState) {
            specialistReferenceFloor = Int(
                Double(model.referenceRetailPrice) * (0.78 + batch.quality * 0.22)
            )
        } else {
            specialistReferenceFloor = 0
        }
        let marketValue = max(ordinaryMarketValue, specialistReferenceFloor)
        let agingFactor = inventoryAgingValueFactor(for: batch)
        let specialtyFactor = specialtyMarketFactor(for: batch, in: district)
        let disclosedIssueFactor = batch.disclosedIssue?.disclosedValueFactor ?? 1.0
        let pricingFactor = store.priceIndex
            * agingFactor
            * specialtyFactor
            * disclosedIssueFactor
            * competitivePriceFactor(in: district)
        let rawPrice = max(25, Int(Double(marketValue) * pricingFactor))
        let baseVehiclePrice = max(25, Int(Double(baseVehicleMarketValue) * pricingFactor))
        let valueSupportedPrice = customizationValueSupportedPrice(
            for: batch,
            baseVehiclePrice: baseVehiclePrice
        ) ?? 0
        let price = max(rawPrice, valueSupportedPrice)
        return (price, price - batch.averageCost)
    }

    func manualNegotiationLimit(storeID: UUID) -> Int {
        weeklyOpportunityCapacity(storeID: storeID)
    }

    func canSellManually(storeID: UUID) -> Bool {
        buyerLeads.contains { $0.storeID == storeID } && canOfferInventory(storeID: storeID)
    }

    func canSellManually(storeID: UUID, buyerLeadID: UUID) -> Bool {
        buyerLeads.contains { $0.id == buyerLeadID && $0.storeID == storeID } && canOfferInventory(storeID: storeID)
    }

    private func canOfferInventory(storeID: UUID) -> Bool {
        // A quote exists for every available batch at a valid store. Its
        // amount and closing probability do not affect eligibility.
        guard let store = stores.first(where: { $0.id == storeID }), plot(id: store.plotID) != nil else { return false }
        let remaining = ownerRemainingWorkEffort
        return store.inventory.contains { batch in
            batch.count > 0 && !batch.isInWorkshop && !batch.isReserved
                && remaining >= salesWorkEffort(for: batch.category)
        }
    }

    struct SalePreview {
        let price: Int
        let grossProfit: Int
        let closeChance: Double
        let tradeInCloseChance: Double?
        let vehicleConcern: String?
    }

    // 成約の上限は顧客側の制約。接客、専門性、セール等の効果を合算した後にも残す。
    func budgetAcceptance(payment: Int, lead: BuyerLead) -> Double {
        let excess = Double(max(0, payment - lead.budget)) / Double(max(1, lead.budget))
        let flexibility = lead.preference == .budgetFirst ? 0.06 : 0.16 / max(0.6, lead.priceSensitivity)
        let remaining = max(0, 1 - excess / flexibility)
        return remaining * (0.55 + remaining * 0.45)
    }

    func vehicleAcceptance(lead: BuyerLead, batch: InventoryBatch) -> (factor: Double, concern: String?) {
        var factor = 1.0
        var concern: String?
        if !marketProductMatches(actual: marketProductKind(for: batch), desired: lead.desiredProductKind) {
            if lead.desiredProductKind.isNiche { return (0, "希望の仕様を満たす車が必要です") }
            factor *= 0.45
            concern = "希望と異なる仕様です"
        }
        if !gradeMatches(actual: batch.productGrade, desired: lead.desiredGrade) {
            factor *= 0.30
            concern = "希望グレードに届きません"
        }
        if !inventoryPreferenceMatches(batch, preference: lead.preference) {
            let sameCategory = batch.category == lead.desiredCategory
            switch lead.preference {
            case .exactModel:
                guard sameCategory else { return (0, "車名指定のため別カテゴリは対象外です") }
                factor *= VehicleCatalog.entry(id: batch.modelID)?.maker == lead.preference.preferredMaker ? 0.35 : 0.15
                concern = "指定車種とは別の車です"
            case .maker, .categoryOrigin:
                factor *= sameCategory ? 0.42 : 0.10
                concern = "メーカー・生産国の希望と異なります"
            case .category:
                factor *= 0.28
                concern = "別カテゴリの提案です"
            case .budgetFirst: break
            }
        }
        let yearGap = max(0, lead.minimumModelYear - batch.modelYear)
        let mileageGap = max(0, batch.mileage - lead.maximumMileage)
        let qualityGap = max(0, lead.minimumQuality - batch.quality)
        if yearGap > 0 || mileageGap > 0 || qualityGap > 0 {
            factor *= max(0.20, 1 - Double(yearGap) * 0.15)
            factor *= max(0.20, 1 - Double(mileageGap) / 90_000)
            factor *= max(0.12, 1 - qualityGap * 4)
            if concern == nil {
                if yearGap > 0 { concern = "希望より\(yearGap)年古い車です" }
                else if mileageGap > 0 { concern = "希望の走行距離を超えています" }
                else { concern = "状態が希望未満です。整備で改善できます" }
            }
        }
        return (factor, concern)
    }

    func saleNegotiationPreview(storeID: UUID, category: VehicleCategory, strategy: SaleNegotiationStrategy) -> SalePreview? {
        guard let inventoryID = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.category == category && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved })?.id else { return nil }
        return saleNegotiationPreview(storeID: storeID, inventoryID: inventoryID, strategy: strategy)
    }

    func saleNegotiationPreview(storeID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy) -> SalePreview? {
        guard let batch = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }),
              let lead = preferredBuyerLead(storeID: storeID, batch: batch) else { return nil }
        return saleNegotiationPreview(storeID: storeID, buyerLeadID: lead.id, inventoryID: inventoryID, strategy: strategy)
    }

    func saleNegotiationPreview(
        storeID: UUID, buyerLeadID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy,
        salesperson: StoreEmployee? = nil
    ) -> SalePreview? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID),
              let batch = store.inventory.first(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }),
              let lead = buyerLeads.first(where: { $0.id == buyerLeadID && $0.storeID == storeID }) else { return nil }
        let quote = saleQuote(for: batch, store: store, district: plot.district)
        let purposeValue = productPurposeValueFactor(for: batch, purpose: lead.purpose)
        let desiredSegment = MarketSegmentKey(
            district: plot.district,
            category: batch.category,
            purpose: lead.purpose,
            productKind: lead.desiredProductKind
        )
        let campaignDiscount = store.inventorySaleCampaign?.tier.discountRate ?? 0
        let rawOffer = Int(Double(quote.price) * purposeValue
            * segmentWillingnessFactor(for: desiredSegment, store: store, productState: batch.productState, grade: batch.productGrade)
            * (1 - campaignDiscount) * (1 - strategy.discountRate))
        let offer: Int
        if let model = VehicleCatalog.entry(id: batch.modelID),
           marketProductKind(for: batch).supportsGrades {
            let referenceCap = specialtyReferenceRetail(for: model)
                * specialtyPriceCeiling(
                    for: marketProductKind(for: batch),
                    productState: batch.productState,
                    grade: batch.productGrade
                )
            let valueSupportedCap = Double(max(Int(referenceCap), quote.price))
                * (1 - campaignDiscount)
                * (1 - strategy.discountRate)
            offer = min(rawOffer, Int(valueSupportedCap))
        } else {
            offer = rawOffer
        }
        let demand = vehicleDemand(batch.category, in: plot.district)
        let demandEffect = (demand - 1) * GameTuning.Closing.demandEffect
        let reputationEffect = reputationCloseAdjustment(for: store)
        let acceptance = vehicleAcceptance(lead: lead, batch: batch)
        let preferenceEffect = buyerPreferenceMatchEffect(lead: lead, batch: batch)
        let catalogEffect: Double
        if let model = VehicleCatalog.entry(id: batch.modelID) {
            catalogEffect = (catalogMarketIndex(for: model, in: plot.district) - 1) * 0.10
        } else {
            catalogEffect = 0
        }
        let qualityEffect = (batch.quality - lead.minimumQuality) * GameTuning.Closing.qualityEffect
        let yearEffect = lead.minimumModelYear > 0 && batch.modelYear >= lead.minimumModelYear ? 0.03 : 0
        let mileageEffect = lead.maximumMileage < .max && batch.mileage <= lead.maximumMileage ? 0.03 : 0
        let pricingEffect = (1 - store.priceIndex) * lead.priceSensitivity * GameTuning.Closing.priceEffect
        let freshnessEffect = inventoryFreshnessCloseAdjustment(for: batch)
        let specialtyEffect = specialtyCloseAdjustment(for: batch, purpose: lead.purpose, in: plot.district)
        let disclosedIssueEffect = batch.disclosedIssue == nil ? 0.0 : -0.06
        let facilityEffect = facilityCloseAdjustment(
            store: store,
            category: batch.category,
            origin: VehicleCatalog.entry(id: batch.modelID)?.origin,
            purpose: lead.purpose
        )
        let certificationEffect = certifiedSpecialtyCloseBonus(for: store, batch: batch)
        let competitiveEffect = priceWarCloseAdjustment(in: plot.district)
        let expertiseEffect = effectiveCategoryExpertise(for: store, category: batch.category) * 0.0006
            + effectivePurposeExpertise(for: store, purpose: lead.purpose) * 0.0004
        let directRivalEffect: Double
        if let rival = lead.competitorOffer {
            let priceAdvantage = Double(rival.price - offer) / Double(max(1, rival.price)) * 0.42
            let qualityAdvantage = (batch.quality - rival.quality) * 0.34
            directRivalEffect = min(0.18, max(-0.28, priceAdvantage + qualityAdvantage))
        } else {
            directRivalEffect = 0.04
        }
        let staffEffect = salesperson.map {
            employeeSalesCloseAdjustment($0) + employeeAlternativeProposalAdjustment($0, lead: lead, batch: batch)
        } ?? 0
        let campaignCloseBonus = store.inventorySaleCampaign?.tier.closeBonus ?? 0
        let vehicleEffect = preferenceEffect + catalogEffect + qualityEffect + yearEffect + mileageEffect + disclosedIssueEffect
        let familiarityEffect = lead.isReturning ? GameTuning.Closing.returningCustomerBonus : 0
        let storeEffect = reputationEffect + expertiseEffect + facilityEffect + staffEffect + certificationEffect + familiarityEffect
        let marketEffect = demandEffect + pricingEffect + specialtyEffect + competitiveEffect + directRivalEffect
        let baseChance = strategy.baseCloseChance + campaignCloseBonus + vehicleEffect + storeEffect + marketEffect

        func probability(allowance: Int) -> Double {
            let payment = max(0, offer - allowance)
            let savings = Double(max(0, lead.budget - payment)) / Double(max(1, lead.budget))
            let priceBenefit = min(0.07, savings * 0.30) + (allowance > 0 ? 0.03 : 0)
            let chance = max(GameTuning.Closing.minimumChance, min(GameTuning.Closing.maximumChance, baseChance + priceBenefit) + freshnessEffect)
            let result = min(GameTuning.Closing.maximumChance, chance) * acceptance.factor * budgetAcceptance(payment: payment, lead: lead)
            return result < 0.005 ? 0 : result
        }
        return SalePreview(
            price: offer,
            grossProfit: offer - batch.averageCost,
            closeChance: probability(allowance: 0),
            tradeInCloseChance: lead.tradeInVehicle.map { probability(allowance: $0.appraisedValue) },
            vehicleConcern: acceptance.concern
        )
    }

    private func clampedReviewScore(_ value: Int) -> Int {
        min(100, max(10, value))
    }

    func recordCustomerReview(_ review: CustomerReview, storeIndex: Int) {
        guard stores.indices.contains(storeIndex) else { return }
        if let existing = stores[storeIndex].customerReviews.firstIndex(where: { $0.customerID == review.customerID }) {
            stores[storeIndex].customerReviews[existing] = review
        } else {
            stores[storeIndex].customerReviews.insert(review, at: 0)
        }
        stores[storeIndex].customerReviews.sort { $0.createdTurn > $1.createdTurn }
        if stores[storeIndex].customerReviews.count > 120 {
            stores[storeIndex].customerReviews.removeLast(stores[storeIndex].customerReviews.count - 120)
        }
        refreshReviewStanding(for: storeIndex)
    }

    private func refreshReviewStanding(for storeIndex: Int) {
        guard stores.indices.contains(storeIndex),
              let average = stores[storeIndex].averageReviewScore else {
            if stores.indices.contains(storeIndex) { stores[storeIndex].satisfaction = 0 }
            return
        }
        stores[storeIndex].satisfaction = average
        let confidence = min(1, Double(stores[storeIndex].reviewCount) / 12)
        let reviewReputation = 0.65 + (Double(average) - 70) / 55 * 0.32 * confidence
        stores[storeIndex].reputation = min(1.15, max(0.40, reviewReputation))
    }

    private func recordBuyerReview(
        lead: BuyerLead,
        batch: InventoryBatch,
        offerPrice: Int,
        succeeded: Bool,
        serviceScore: Int
    ) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == lead.storeID }),
              let plot = plot(id: stores[storeIndex].plotID) else { return }
        var fairPrice = vehicleRetailValue(
            modelID: batch.modelID,
            category: batch.category,
            modelYear: batch.modelYear,
            mileage: batch.mileage,
            quality: batch.quality,
            in: plot.district
        ) + productizationMarketValueAddition(for: batch)
        let fairKey = MarketSegmentKey(
            district: plot.district,
            category: batch.category,
            purpose: lead.purpose,
            productKind: lead.desiredProductKind
        )
        fairPrice = Int(Double(fairPrice)
            * productPurposeValueFactor(for: batch, purpose: lead.purpose)
            * segmentWillingnessFactor(for: fairKey, store: stores[storeIndex], productState: batch.productState, grade: batch.productGrade))
        if let issue = batch.disclosedIssue {
            fairPrice = Int((Double(fairPrice) * issue.disclosedValueFactor).rounded())
        }
        let priceRatio = Double(offerPrice) / Double(max(1, fairPrice))
        let rawPriceScore = 88
            - Int((max(0, priceRatio - 0.95) * 170).rounded())
            + Int((max(0, 0.95 - priceRatio) * 45).rounded())
        let priceScore = clampedReviewScore(rawPriceScore)
        let matchAdjustment = inventoryPreferenceMatches(batch, preference: lead.preference) ? 9 : -18
        let issueAdjustment = batch.disclosedIssue == nil ? 0 : -12
        let vehicleScore = clampedReviewScore(Int((batch.quality * 100).rounded()) + matchAdjustment + issueAdjustment)
        let service = clampedReviewScore(serviceScore)
        let overall = clampedReviewScore(Int((Double(priceScore) * 0.40 + Double(vehicleScore) * 0.35 + Double(service) * 0.25).rounded()))
        let comment: String
        if priceScore < 55 {
            comment = "店頭価格が相場より高く感じました"
        } else if vehicleScore < 55 {
            comment = "希望条件に合う車や品質の説明が物足りませんでした"
        } else if service < 50 {
            comment = "来店しましたが、十分な対応を受けられませんでした"
        } else if succeeded {
            comment = "価格と車両説明に納得して購入できました"
        } else {
            comment = "提案は受けましたが、今回は条件が合いませんでした"
        }
        recordCustomerReview(CustomerReview(
            customerID: lead.id,
            createdTurn: turn,
            channel: .buyer,
            salesPriceScore: priceScore,
            vehicleScore: vehicleScore,
            serviceScore: service,
            overallScore: overall,
            comment: comment
        ), storeIndex: storeIndex)
    }

    func recordSellerReview(
        item: PurchaseCase,
        offerPercent: Int?,
        succeeded: Bool,
        serviceScore: Int,
        declinedByStore: Bool = false
    ) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == item.storeID }) else { return }
        let purchaseScore = offerPercent.map { clampedReviewScore(20 + ($0 - 80) * 4) }
        let service = clampedReviewScore(serviceScore)
        let overall = purchaseScore.map {
            clampedReviewScore(Int((Double($0) * 0.75 + Double(service) * 0.25).rounded()))
        } ?? service
        let comment: String
        if declinedByStore {
            comment = "査定後に買取を見送られました"
        } else if let purchaseScore, purchaseScore >= 88, succeeded {
            comment = "希望額に近い高額買取で満足しました"
        } else if let purchaseScore, purchaseScore < 55 {
            comment = "査定額が期待より低く感じました"
        } else if succeeded {
            comment = "説明のある査定で、提示条件に納得しました"
        } else {
            comment = "査定は受けましたが、提示条件が合いませんでした"
        }
        recordCustomerReview(CustomerReview(
            customerID: item.id,
            createdTurn: turn,
            channel: .seller,
            purchaseOfferScore: purchaseScore,
            serviceScore: service,
            overallScore: overall,
            comment: comment
        ), storeIndex: storeIndex)
    }

    private func recordUnattendedReview(customerID: UUID, storeID: UUID, channel: CustomerReviewChannel) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        recordCustomerReview(CustomerReview(
            customerID: customerID,
            createdTurn: turn,
            channel: channel,
            serviceScore: 20,
            overallScore: 20,
            comment: "来店しましたが、担当者に対応してもらえませんでした"
        ), storeIndex: storeIndex)
    }

    private func recordClaimReview(_ claim: PendingCustomerClaim, storeIndex: Int) {
        let existing = stores[storeIndex].customerReviews.first(where: { $0.customerID == claim.customerID })
        let priceScore = existing?.salesPriceScore
        let service = min(existing?.serviceScore ?? 30, 25)
        let overall = clampedReviewScore(Int((Double(priceScore ?? 45) * 0.30 + 10 * 0.45 + Double(service) * 0.25).rounded()))
        recordCustomerReview(CustomerReview(
            customerID: claim.customerID,
            createdTurn: turn,
            channel: .buyer,
            salesPriceScore: priceScore,
            vehicleScore: 10,
            serviceScore: service,
            overallScore: overall,
            comment: "購入後に\(claim.issue.name)が判明し、車両への評価を変更しました"
        ), storeIndex: storeIndex)
    }

    func tradeInSalePreview(storeID: UUID, buyerLeadID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy) -> TradeInSalePreview? {
        guard let lead = buyerLeads.first(where: { $0.id == buyerLeadID && $0.storeID == storeID }),
              lead.tradeInVehicle != nil,
              let sale = saleNegotiationPreview(storeID: storeID, buyerLeadID: buyerLeadID, inventoryID: inventoryID, strategy: strategy) else { return nil }
        return tradeInSalePreview(lead: lead, sale: sale)
    }

    func tradeInSalePreview(lead: BuyerLead, sale: SalePreview) -> TradeInSalePreview? {
        let storeID = lead.storeID
        guard let tradeIn = lead.tradeInVehicle, let closeChance = sale.tradeInCloseChance,
              let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let customerSettlement = sale.price - tradeIn.appraisedValue
        let baseRetail = vehicleRetailValue(
            modelID: tradeIn.modelID,
            category: tradeIn.category,
            modelYear: tradeIn.modelYear,
            mileage: tradeIn.mileage,
            quality: tradeIn.condition.restoredForRetail.quality,
            in: plot.district
        )
        let expectedTradeInSalePrice = max(25, Int(Double(baseRetail) * min(1, store.priceIndex)))
        let repairCost = tradeInAssessment(for: tradeIn, storeID: storeID).repairCostRange.upperBound
        return TradeInSalePreview(
            salePrice: sale.price,
            saleGrossProfit: sale.grossProfit,
            allowance: tradeIn.appraisedValue,
            repairCost: repairCost,
            customerCashSettlement: customerSettlement,
            expectedTradeInSalePrice: expectedTradeInSalePrice,
            expectedTradeInGrossProfit: expectedTradeInSalePrice - tradeIn.appraisedValue - repairCost,
            closeChance: closeChance
        )
    }

    @discardableResult
    func negotiateManualSale(storeID: UUID, category: VehicleCategory, strategy: SaleNegotiationStrategy, acceptTradeIn: Bool = false) -> SaleNegotiationResult? {
        guard let inventoryID = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.category == category && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved })?.id else { return nil }
        return negotiateManualSale(storeID: storeID, inventoryID: inventoryID, strategy: strategy, acceptTradeIn: acceptTradeIn)
    }

    @discardableResult
    func negotiateManualSale(storeID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy, acceptTradeIn: Bool = false) -> SaleNegotiationResult? {
        guard let batch = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.id == inventoryID && !$0.isInWorkshop && !$0.isReserved }),
              let lead = preferredBuyerLead(storeID: storeID, batch: batch) else { return nil }
        return negotiateManualSale(storeID: storeID, buyerLeadID: lead.id, inventoryID: inventoryID, strategy: strategy, acceptTradeIn: acceptTradeIn)
    }

    @discardableResult
    func negotiateManualSale(storeID: UUID, buyerLeadID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy, acceptTradeIn: Bool = false) -> SaleNegotiationResult? {
        guard canSellManually(storeID: storeID),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }),
              let leadIndex = buyerLeads.firstIndex(where: { $0.id == buyerLeadID && $0.storeID == storeID }),
              let preview = saleNegotiationPreview(storeID: storeID, buyerLeadID: buyerLeadID, inventoryID: inventoryID, strategy: strategy) else { return nil }
        let lead = buyerLeads[leadIndex]
        let tradeInPreview = acceptTradeIn ? tradeInSalePreview(lead: lead, sale: preview) : nil
        guard !acceptTradeIn || tradeInPreview != nil,
              (tradeInPreview?.closeChance ?? preview.closeChance) > 0,
              cash >= (tradeInPreview?.requiredDealerCash ?? 0),
              consumeOwnerWorkEffort(salesWorkEffort(
                for: stores[storeIndex].inventory[batchIndex].category,
                includesTradeIn: acceptTradeIn
              )) else { return nil }
        let category = stores[storeIndex].inventory[batchIndex].category
        let salesAttempts = stores[storeIndex].manualNegotiationsThisWeek
        let strategyIndex = SaleNegotiationStrategy.allCases.firstIndex(of: strategy) ?? 0
        let seed = turn * 97 + stores[storeIndex].plotID * 19 + categoryIndex(category) * 31 + salesAttempts * 43 + strategyIndex * 11 + (acceptTradeIn ? 71 : 0)
        let closeChance = tradeInPreview?.closeChance ?? preview.closeChance
        let succeeded = marketRoll(seed: seed) < closeChance
        stores[storeIndex].pendingManualNegotiations = salesAttempts + 1
        buyerLeads.remove(at: leadIndex)
        let proposedVehicle = stores[storeIndex].inventory[batchIndex]
        let reviewService = (succeeded ? 82 : 60) + Int((strategy.discountRate * 100).rounded()) + (acceptTradeIn ? 4 : 0)
        recordBuyerReview(
            lead: lead,
            batch: proposedVehicle,
            offerPrice: preview.price,
            succeeded: succeeded,
            serviceScore: reviewService
        )

        var acquiredTradeIn = false
        if succeeded {
            let soldVehicle = stores[storeIndex].inventory[batchIndex]
            let unitCost = soldVehicle.averageCost
            stores[storeIndex].inventory[batchIndex].count -= 1
            if stores[storeIndex].inventory[batchIndex].count == 0 {
                stores[storeIndex].inventory.remove(at: batchIndex)
            }
            if let tradeIn = lead.tradeInVehicle, let tradeInPreview {
                cash += tradeInPreview.cashImpact
                stores[storeIndex].inventory.append(InventoryBatch(
                    modelID: tradeIn.modelID,
                    category: tradeIn.category,
                    count: 1,
                    averageCost: tradeIn.appraisedValue,
                    quality: tradeIn.quality,
                    modelYear: tradeIn.modelYear,
                    mileage: tradeIn.mileage,
                    acquiredTurn: turn,
                    condition: tradeIn.condition,
                    fault: tradeIn.repairCost > 0 ? .minor : .none,
                    faultRevealed: hasServiceTechnician(storeID: storeID)
                ))
                acquiredTradeIn = true
            } else {
                cash += preview.price
            }
            stores[storeIndex].pendingManualSales = stores[storeIndex].manualSalesThisWeek + 1
            stores[storeIndex].pendingManualRevenue += preview.price
            stores[storeIndex].pendingManualCOGS += unitCost
            recordVehicleSale(
                storeID: storeID,
                batch: soldVehicle,
                count: 1,
                channel: "店頭販売",
                unitPrice: preview.price,
                totalCashImpact: tradeInPreview?.cashImpact ?? preview.price
            )
            simulationTransactionHandler?(SimulationVehicleTransaction(
                turn: turn,
                kind: .sold,
                storeID: storeID,
                source: nil,
                category: category,
                count: 1,
                revenue: preview.price,
                cost: unitCost
            ))
            if acquiredTradeIn, let tradeIn = lead.tradeInVehicle {
                recordVehicleAcquisition(
                    storeID: storeID, source: .tradeIn, modelID: tradeIn.modelID,
                    category: tradeIn.category, count: 1,
                    unitCost: tradeIn.appraisedValue,
                    cashImpact: 0, modelYear: tradeIn.modelYear, mileage: tradeIn.mileage,
                    quality: tradeIn.quality, arrivalTurn: nil, dispositionPlan: .retail
                )
                simulationTransactionHandler?(SimulationVehicleTransaction(
                    turn: turn,
                    kind: .acquired,
                    storeID: storeID,
                    source: .tradeIn,
                    category: tradeIn.category,
                    count: 1,
                    revenue: 0,
                    cost: tradeIn.appraisedValue
                ))
            }
            stores[storeIndex].lastSales = stores[storeIndex].manualSalesThisWeek
            stores[storeIndex].lastRevenue = stores[storeIndex].pendingManualRevenue
            stores[storeIndex].lastProfit = stores[storeIndex].pendingManualRevenue - stores[storeIndex].pendingManualCOGS
            stores[storeIndex].customers.append(serviceCustomer(buying: soldVehicle, seed: seed + 389))
            scheduleCustomerClaimIfNeeded(for: soldVehicle, customerID: lead.id, storeID: storeID, salePrice: preview.price, seed: seed + 401)
            stores[storeIndex].expertise.add(category: category, purpose: lead.purpose, points: 1)
            stores[storeIndex].lifetimeProductSales[marketProductKind(for: soldVehicle), default: 0] += 1
            companyExpertise.add(category: category, purpose: lead.purpose, points: 1)
            registerPlayerSegmentSale(
                storeID: lead.storeID,
                segmentKey(for: lead),
                revenue: preview.price,
                cost: unitCost
            )
            recalculateAssets()
        } else {
            if !competitorFulfillsBuyerLead(lead) {
                registerSegmentUnmet(segmentKey(for: lead))
            }
        }
        // 成約・不成約にかかわらず「商談を体験した」時点でレッスンは達成です。
        guide.acknowledgedLessons.insert(.sellCar)
        save()
        return SaleNegotiationResult(
            succeeded: succeeded,
            salePrice: preview.price,
            grossProfit: preview.grossProfit,
            closeChance: closeChance,
            tradeInAcquired: acquiredTradeIn,
            tradeInAllowance: acquiredTradeIn ? (tradeInPreview?.allowance ?? 0) : 0,
            tradeInRepairCost: acquiredTradeIn ? (tradeInPreview?.repairCost ?? 0) : 0,
            customerCashSettlement: acquiredTradeIn ? (tradeInPreview?.customerCashSettlement ?? 0) : preview.price,
            tradeInVehicleName: acquiredTradeIn ? lead.tradeInVehicle?.vehicleName : nil
        )
    }

    private func buyerPreferenceMatchEffect(lead: BuyerLead, batch: InventoryBatch) -> Double {
        guard inventoryPreferenceMatches(batch, preference: lead.preference),
              marketProductMatches(actual: marketProductKind(for: batch), desired: lead.desiredProductKind),
              gradeMatches(actual: batch.productGrade, desired: lead.desiredGrade) else { return 0 }
        let bonus: Double = switch lead.preference {
        case .category: GameTuning.Closing.preferenceMatchBonus.category
        case .categoryOrigin: GameTuning.Closing.preferenceMatchBonus.categoryOrigin
        case .maker: GameTuning.Closing.preferenceMatchBonus.maker
        case .exactModel: GameTuning.Closing.preferenceMatchBonus.exactModel
        case .budgetFirst: GameTuning.Closing.preferenceMatchBonus.budgetFirst
        }
        return bonus + (lead.desiredProductKind.isNiche ? GameTuning.Closing.nicheMatchBonus : 0)
    }

    func inventoryPreferenceMatches(_ batch: InventoryBatch, preference: BuyerVehiclePreference) -> Bool {
        let model = VehicleCatalog.entry(id: batch.modelID)
        switch preference {
        case .category(let category): return batch.category == category
        case .categoryOrigin(let category, let origin):
            return batch.category == category && model?.origin == origin
        case .maker(let category, let maker): return batch.category == category && model?.maker == maker
        case .exactModel(let modelID): return batch.modelID == modelID
        case .budgetFirst: return true
        }
    }

    func inventoryMatchesBuyer(_ batch: InventoryBatch, lead: BuyerLead, storeID: UUID) -> Bool {
        guard let price = manualSaleQuote(storeID: storeID, inventoryID: batch.id)?.price else { return false }
        return inventoryMatchesBuyer(PricedVehicle(batch: batch, price: price), lead: lead)
    }

    func inventoryMatchesBuyer(_ vehicle: PricedVehicle, lead: BuyerLead) -> Bool {
        let batch = vehicle.batch
        guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved,
              marketProductMatches(actual: marketProductKind(for: batch), desired: lead.desiredProductKind),
              gradeMatches(actual: batch.productGrade, desired: lead.desiredGrade),
              batch.quality >= lead.minimumQuality,
              batch.modelYear >= lead.minimumModelYear,
              batch.mileage <= lead.maximumMileage,
              vehicle.price <= lead.budget else { return false }
        return inventoryPreferenceMatches(batch, preference: lead.preference)
    }

    private func preferredBuyerLead(storeID: UUID, batch: InventoryBatch) -> BuyerLead? {
        let price = manualSaleQuote(storeID: storeID, inventoryID: batch.id)?.price ?? Int.max
        let product = marketProductKind(for: batch)
        var best: (lead: BuyerLead, score: Double)?
        for lead in buyerLeads where lead.storeID == storeID {
            guard marketProductMatches(actual: product, desired: lead.desiredProductKind),
                  gradeMatches(actual: batch.productGrade, desired: lead.desiredGrade) else { continue }
            let score = vehicleAcceptance(lead: lead, batch: batch).factor
                * budgetAcceptance(payment: price, lead: lead)
            if score > (best?.score ?? -.infinity) { best = (lead, score) }
        }
        return best?.lead
    }

    @discardableResult
    func sellInventoryManually(storeID: UUID, category: VehicleCategory) -> Bool {
        negotiateManualSale(storeID: storeID, category: category, strategy: .smallDiscount)?.succeeded == true
    }

    private func policyBuyerFactor(_ policy: StoreMarketPolicy, category: VehicleCategory?) -> Double {
        guard let category, !policy.priorityCategories.isEmpty else { return 1 }
        return policy.priorityCategories.contains(category)
            ? GameTuning.Visits.buyerPriorityCategoryMultiplier.matching : GameTuning.Visits.buyerPriorityCategoryMultiplier.other
    }

    private func policyOriginFactor(_ policy: StoreMarketPolicy, origin: VehicleOrigin?) -> Double {
        guard let origin, !policy.priorityOrigins.isEmpty else { return 1 }
        return policy.priorityOrigins.contains(origin)
            ? GameTuning.Visits.priorityOriginMultiplier.matching : GameTuning.Visits.priorityOriginMultiplier.other
    }

    private func facilityBuyerFactor(_ store: Store, category: VehicleCategory?, origin: VehicleOrigin? = nil, purpose: CustomerPurpose?) -> Double {
        var factor = 1.0
        if store.facilities.contains(.kidsSpace), purpose == .family {
            factor *= GameTuning.Visits.buyerFacilityMultiplier.kidsSpace
        }
        if store.facilities.contains(.corporateDesk), [.corporate, .work].contains(purpose) {
            factor *= GameTuning.Visits.buyerFacilityMultiplier.corporateDesk
        }
        if store.facilities.contains(.importLounge), origin == .imported {
            factor *= GameTuning.Visits.buyerFacilityMultiplier.importLounge
        }
        return factor
    }

    private func facilitySellerFactor(_ store: Store, category: VehicleCategory, origin: VehicleOrigin? = nil) -> Double {
        var factor = store.facilities.contains(.serviceWorkshop) ? GameTuning.Visits.sellerFacilityMultiplier.serviceWorkshop : 1.0
        if store.facilities.contains(.corporateDesk),
           [.kei, .compact, .sedan, .minivan, .pickup].contains(category) {
            factor *= GameTuning.Visits.sellerFacilityMultiplier.corporateDesk
        }
        if store.facilities.contains(.importLounge), origin == .imported {
            factor *= GameTuning.Visits.sellerFacilityMultiplier.importLounge
        }
        return factor
    }

    func buyerAttractionFactor(for store: Store, category: VehicleCategory?, origin: VehicleOrigin? = nil, purpose: CustomerPurpose? = nil) -> Double {
        let expertise = category.map { 1 + effectiveCategoryExpertise(for: store, category: $0) * 0.0018 } ?? 1
        return policyBuyerFactor(store.marketPolicy, category: category)
            * policyOriginFactor(store.marketPolicy, origin: origin)
            * facilityBuyerFactor(store, category: category, origin: origin, purpose: purpose) * expertise
    }

    func sellerAttractionFactor(for store: Store, category: VehicleCategory, origin: VehicleOrigin? = nil) -> Double {
        let policyFactor: Double
        if store.marketPolicy.priorityCategories.isEmpty {
            policyFactor = 1
        } else {
            policyFactor = store.marketPolicy.priorityCategories.contains(category)
                ? GameTuning.Visits.sellerPriorityCategoryMultiplier.matching : GameTuning.Visits.sellerPriorityCategoryMultiplier.other
        }
        return policyFactor * policyOriginFactor(store.marketPolicy, origin: origin)
            * facilitySellerFactor(store, category: category, origin: origin)
            * (1 + effectiveCategoryExpertise(for: store, category: category) * 0.0015)
    }

    private func facilityCloseAdjustment(store: Store, category: VehicleCategory, origin: VehicleOrigin? = nil, purpose: CustomerPurpose? = nil) -> Double {
        var adjustment = 0.0
        if store.facilities.contains(.kidsSpace), purpose == .family {
            adjustment += GameTuning.Closing.facilityBonus.kidsSpace
        }
        if store.facilities.contains(.corporateDesk), [.corporate, .work].contains(purpose) {
            adjustment += GameTuning.Closing.facilityBonus.corporateDesk
        }
        if store.facilities.contains(.importLounge), origin == .imported {
            adjustment += GameTuning.Closing.facilityBonus.importLounge
        }
        return adjustment
    }

    /// 評判による成約率の増減。
    func reputationCloseAdjustment(for store: Store) -> Double {
        (store.reputation - GameTuning.Closing.neutralReputation) * GameTuning.Closing.reputationEffect
    }

    func facilitySalesCloseBonus(
        for store: Store,
        category: VehicleCategory,
        origin: VehicleOrigin? = nil,
        purpose: CustomerPurpose
    ) -> Double {
        facilityCloseAdjustment(store: store, category: category, origin: origin, purpose: purpose)
    }

    func resolveCustomerClaims(at resolvingTurn: Int, notes: inout [String]) -> [UUID: Int] {
        let dueClaims = pendingCustomerClaims.filter { $0.dueTurn <= resolvingTurn }
        var costsByStore: [UUID: Int] = [:]
        for claim in dueClaims {
            costsByStore[claim.storeID, default: 0] += claim.compensationCost
            if let storeIndex = stores.firstIndex(where: { $0.id == claim.storeID }) {
                recordClaimReview(claim, storeIndex: storeIndex)
                let detail = "\(claim.vehicleName)の\(claim.issue.name)が販売後に判明。補償費\(claim.compensationCost.currency)を支払い、店舗評判が低下しました"
                notes.append("\(stores[storeIndex].name)：\(detail)")
                recordCityEvent(CityEvent(
                    turn: resolvingTurn,
                    kind: .customerClaim,
                    title: "販売後クレーム",
                    detail: detail,
                    district: plot(id: stores[storeIndex].plotID)?.district,
                    plotID: stores[storeIndex].plotID,
                    isPositive: false
                ))
            }
            pendingCustomerClaims.removeAll { $0.id == claim.id }
        }
        return costsByStore
    }

    /// 社員運用の店で接客する社員。販売担当を腕の順に、最後に店長。
    func salesHandlers(of store: Store) -> [StoreEmployee] {
        guard store.salesControlMode == .employee else { return [] }
        return store.employees
            .filter { $0.assignment == .sales }
            .sorted { $0.salesComposite > $1.salesComposite }
            + store.employees.filter { $0.assignment == .manager }
    }

    func resolveAutomaticSales(for storeIndex: Int) -> AutomaticSaleResult {
        guard stores.indices.contains(storeIndex), stores[storeIndex].salesControlMode == .employee else { return AutomaticSaleResult() }
        let storeID = stores[storeIndex].id
        let handlers = salesHandlers(of: stores[storeIndex])
        guard !handlers.isEmpty else { return AutomaticSaleResult() }
        var result = AutomaticSaleResult()
        let strategy: SaleNegotiationStrategy = .holdPrice
        var skipped: Set<UUID> = []
        var prices: [UUID: Int] = [:]
        for handler in handlers {
            var remainingEffort = handler.remainingWorkEffort
            let leads = buyerLeads.filter { $0.storeID == storeID && !skipped.contains($0.id) }
            for lead in leads {
                guard remainingEffort > 0 else { break }
                guard let batchIndex = automaticProposal(
                    for: lead, storeIndex: storeIndex, salesperson: handler,
                    maximumWorkEffort: remainingEffort, prices: &prices
                ), let preview = saleNegotiationPreview(
                    storeID: storeID, buyerLeadID: lead.id,
                    inventoryID: stores[storeIndex].inventory[batchIndex].id,
                    strategy: strategy, salesperson: handler
                ) else { continue }
                let category = stores[storeIndex].inventory[batchIndex].category
                let tradePreview = tradeInSalePreview(lead: lead, sale: preview)
                let canFundTradeIn = cash + min(0, result.cashCollected) - procurementOperatingReserve >= (tradePreview?.requiredDealerCash ?? 0)
                let acceptTradeIn = tradePreview.map {
                    $0.expectedTradeInGrossProfit >= 0 && canFundTradeIn
                        && stores[storeIndex].inventoryCount + incomingCount(for: storeID) <= stores[storeIndex].type.capacity
                } ?? false
                let closeChance = acceptTradeIn ? (tradePreview?.closeChance ?? preview.closeChance) : preview.closeChance
                let realizedPrice = preview.price
                let payment = acceptTradeIn ? (tradePreview?.customerCashSettlement ?? realizedPrice) : realizedPrice
                guard closeChance > 0 else {
                    skipped.insert(lead.id)
                    if payment > lead.budget { result.overBudgetLosses += 1 }
                    else { result.vehicleMismatchLosses += 1 }
                    continue
                }
                let workEffort = salesWorkEffort(for: category, includesTradeIn: acceptTradeIn)
                guard remainingEffort >= workEffort else { continue }
                remainingEffort -= workEffort
                result.attempts += 1
                let employeeSeed = handler.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
                let seed = turn * 257 + stores[storeIndex].plotID * 47 + categoryIndex(category) * 31 + result.attempts * 17 + employeeSeed
                buyerLeads.removeAll { $0.id == lead.id }
                let succeeded = marketRoll(seed: seed) < closeChance
                updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                    $0.handled += 1
                    $0.workEffortUsed += workEffort
                }
                awardEmployeeExperience(employeeID: handler.id, storeIndex: storeIndex, focus: .sales, successful: succeeded)
                let proposedVehicle = stores[storeIndex].inventory[batchIndex]
                let reviewService = (succeeded ? 68 : 48)
                    + Int((handler.salesComposite * 0.22).rounded())
                    + Int((strategy.discountRate * 100).rounded())
                recordBuyerReview(
                    lead: lead,
                    batch: proposedVehicle,
                    offerPrice: realizedPrice,
                    succeeded: succeeded,
                    serviceScore: reviewService
                )
                guard succeeded else {
                    if payment > lead.budget { result.overBudgetLosses += 1 }
                    else if preview.vehicleConcern != nil { result.vehicleMismatchLosses += 1 }
                    if !competitorFulfillsBuyerLead(lead) {
                        registerSegmentUnmet(segmentKey(for: lead))
                    }
                    continue
                }

                let soldVehicle = stores[storeIndex].inventory[batchIndex]
                let unitCost = soldVehicle.averageCost
                stores[storeIndex].inventory[batchIndex].count -= 1
                if stores[storeIndex].inventory[batchIndex].count == 0 {
                    stores[storeIndex].inventory.remove(at: batchIndex)
                }
                if acceptTradeIn, let tradeIn = lead.tradeInVehicle, let tradePreview {
                    stores[storeIndex].inventory.append(InventoryBatch(
                        modelID: tradeIn.modelID,
                        category: tradeIn.category,
                        count: 1,
                        averageCost: tradeIn.appraisedValue,
                        quality: tradeIn.quality,
                        modelYear: tradeIn.modelYear,
                        mileage: tradeIn.mileage,
                        acquiredTurn: turn,
                        condition: tradeIn.condition,
                        fault: tradeIn.repairCost > 0 ? .minor : .none,
                        faultRevealed: hasServiceTechnician(storeID: storeID)
                    ))
                    result.cashCollected += tradePreview.cashImpact
                    result.tradeIns += 1
                } else {
                    result.cashCollected += realizedPrice
                }
                let grossProfit = realizedPrice - unitCost
                let commission = handler.commission(onGrossProfit: grossProfit)
                result.sales += 1
                result.revenue += realizedPrice
                result.costOfSales += unitCost
                result.commission += commission
                recordVehicleSale(
                    storeID: storeID,
                    batch: soldVehicle,
                    count: 1,
                    channel: "営業担当販売",
                    unitPrice: realizedPrice,
                    totalCashImpact: acceptTradeIn ? (tradePreview?.cashImpact ?? realizedPrice) : realizedPrice
                )
                simulationTransactionHandler?(SimulationVehicleTransaction(
                    turn: turn,
                    kind: .sold,
                    storeID: storeID,
                    source: nil,
                    category: category,
                    count: 1,
                    revenue: realizedPrice,
                    cost: unitCost
                ))
                if acceptTradeIn, let tradeIn = lead.tradeInVehicle, tradePreview != nil {
                    recordVehicleAcquisition(
                        storeID: storeID, source: .tradeIn, modelID: tradeIn.modelID,
                        category: tradeIn.category, count: 1,
                        unitCost: tradeIn.appraisedValue,
                        cashImpact: 0, modelYear: tradeIn.modelYear, mileage: tradeIn.mileage,
                        quality: tradeIn.quality, arrivalTurn: nil, dispositionPlan: .retail
                    )
                    simulationTransactionHandler?(SimulationVehicleTransaction(
                        turn: turn,
                        kind: .acquired,
                        storeID: storeID,
                        source: .tradeIn,
                        category: tradeIn.category,
                        count: 1,
                        revenue: 0,
                        cost: tradeIn.appraisedValue
                    ))
                }
                updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                    $0.successes += 1
                    $0.grossProfit += grossProfit
                    $0.commission += commission
                }
                stores[storeIndex].customers.append(serviceCustomer(buying: soldVehicle, seed: seed + 389))
                stores[storeIndex].expertise.add(category: category, purpose: lead.purpose, points: 1)
                stores[storeIndex].lifetimeProductSales[marketProductKind(for: soldVehicle), default: 0] += 1
                companyExpertise.add(category: category, purpose: lead.purpose, points: 1)
                registerPlayerSegmentSale(
                    storeID: lead.storeID,
                    segmentKey(for: lead),
                    revenue: realizedPrice,
                    cost: unitCost
                )
                scheduleCustomerClaimIfNeeded(
                    for: soldVehicle,
                    customerID: lead.id,
                    storeID: storeID,
                    salePrice: realizedPrice,
                    seed: seed + 409
                )
            }
        }
        return result
    }

    private func serviceCustomer(buying batch: InventoryBatch, seed: Int) -> ServiceCustomer {
        let remaining = GameTuning.LoyalCustomers.remainingInspection
        return ServiceCustomer(
            modelID: batch.modelID, category: batch.category, modelYear: batch.modelYear, mileage: batch.mileage,
            quality: batch.quality, soldTurn: turn,
            inspectionTurn: turn + remaining.lowerBound + Int(marketRoll(seed: seed) * Double(remaining.count))
        )
    }

    private func scheduleCustomerClaimIfNeeded(for batch: InventoryBatch, customerID: UUID, storeID: UUID, salePrice: Int, seed: Int) {
        guard let issue = batch.vehicleIssue, issue.status == .hidden else { return }
        let compensation = max(30, Int(Double(salePrice) * issue.kind.compensationRate))
        pendingCustomerClaims.append(PendingCustomerClaim(
            id: UUID(),
            customerID: customerID,
            storeID: storeID,
            vehicleName: batch.vehicleName,
            issue: issue.kind,
            salePrice: salePrice,
            compensationCost: compensation,
            dueTurn: turn + 1 + abs(seed % 3)
        ))
    }

    private func automaticProposal(
        for lead: BuyerLead, storeIndex: Int, salesperson: StoreEmployee, maximumWorkEffort: Int,
        prices: inout [UUID: Int]
    ) -> Int? {
        let store = stores[storeIndex]
        guard let district = plot(id: store.plotID)?.district else { return nil }
        var best: (index: Int, score: Double)?
        for (index, batch) in store.inventory.enumerated() {
            guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved,
                  !batch.isProtectedFromAutomaticSales,
                  salesWorkEffort(for: batch.category) <= maximumWorkEffort else { continue }
            let price = prices[batch.id] ?? saleQuote(for: batch, store: store, district: district).price
            prices[batch.id] = price
            let campaign = store.inventorySaleCampaign?.tier.discountRate ?? 0
            let offer = Int(Double(price) * (1 - campaign) * productPurposeValueFactor(for: batch, purpose: lead.purpose))
            let acceptance = vehicleAcceptance(lead: lead, batch: batch).factor
            let budget = budgetAcceptance(payment: offer, lead: lead)
            let afterTrade = budgetAcceptance(payment: offer - (lead.tradeInVehicle?.appraisedValue ?? 0), lead: lead)
            let alternative = employeeAlternativeProposalAdjustment(salesperson, lead: lead, batch: batch)
            let skill = interpolatedEmployeeEffect(score: salesperson.salesComposite, low: 0.20, high: 0.90)
            let margin = Double(offer - batch.averageCost) / Double(max(1, offer))
            let returnFactor = 1 + skill * min(0.35, max(-0.75, margin))
            let score = acceptance * (budget * 0.6 + afterTrade * 0.4)
                * (0.8 + batch.quality * 0.2 + alternative) * returnFactor
            if score > (best?.score ?? -.infinity) { best = (index, score) }
        }
        return best?.index
    }

    @discardableResult
    func expireWeeklyCustomerLeads(notes: inout [String]) -> Int {
        // 週の途中で、競合がオークションや法人の車を仕入れている。
        refreshCompetitorPurchaseOffers()
        var totalMissedBuyers = 0
        for store in stores where store.isOperational {
            let missedBuyerLeads = buyerLeads.filter { $0.storeID == store.id }
            let missedSellerCases = purchaseCases.filter { $0.storeID == store.id }
            let missedBuyers = missedBuyerLeads.count
            let missedSellers = missedSellerCases.count
            totalMissedBuyers += missedBuyers
            for lead in missedBuyerLeads {
                recordUnattendedReview(customerID: lead.id, storeID: store.id, channel: .buyer)
                if !competitorFulfillsBuyerLead(lead) {
                    registerSegmentUnmet(segmentKey(for: lead))
                }
            }
            for item in missedSellerCases {
                recordUnattendedReview(customerID: item.id, storeID: store.id, channel: .seller)
                // 直前の客の車で競合の枠が埋まることがあるので、提示額は今のものを読み直す。
                if let current = purchaseCases.first(where: { $0.id == item.id }) { competitorAcquiresPurchaseCase(current) }
            }
            if missedBuyers > 0 || missedSellers > 0 {
                notes.append("\(store.name)：未対応・不一致で販売客\(missedBuyers)人、買取客\(missedSellers)人を見送り")
            }
        }
        buyerLeads.removeAll()
        purchaseCases.removeAll()
        return totalMissedBuyers
    }

    func progressInventorySaleCampaigns(notes: inout [String]) {
        for index in stores.indices {
            if var campaign = stores[index].inventorySaleCampaign {
                campaign.remainingWeeks -= 1
                if campaign.remainingWeeks <= 0 {
                    stores[index].inventorySaleCampaign = nil
                    stores[index].inventorySaleCooldownWeeks = 12
                    notes.append("\(stores[index].name)：\(campaign.tier.name)在庫セールが終了（12週間は再開催不可）")
                } else {
                    stores[index].inventorySaleCampaign = campaign
                }
            } else if stores[index].inventorySaleCooldownWeeks > 0 {
                stores[index].inventorySaleCooldownWeeks -= 1
            }
        }
    }

    private func registerSegmentDemand(_ key: MarketSegmentKey) {
        var record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
        record.demand += 1
        openSegmentWeek[key] = record
    }

    private func registerSegmentUnmet(_ key: MarketSegmentKey) {
        var record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
        record.unmetDemand += 1
        openSegmentWeek[key] = record
    }

    private func registerPlayerSegmentSale(
        storeID: UUID,
        _ key: MarketSegmentKey,
        revenue: Int,
        cost: Int
    ) {
        var record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
        record.playerSales += 1
        record.playerRevenue += revenue
        record.playerCost += cost
        openSegmentWeek[key] = record
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        var records = stores[storeIndex].segmentRecords[key] ?? []
        if let lastIndex = records.indices.last, records[lastIndex].turn == turn {
            records[lastIndex].playerSales += 1
            records[lastIndex].playerRevenue += revenue
            records[lastIndex].playerCost += cost
        } else {
            records.append(SegmentWeekRecord(
                turn: turn,
                playerSales: 1,
                playerRevenue: revenue,
                playerCost: cost
            ))
        }
        stores[storeIndex].segmentRecords[key] = Array(records.suffix(16))
    }

    private func registerCompetitorSegmentSale(
        competitorIndex: Int,
        _ key: MarketSegmentKey,
        revenue: Int,
        cost: Int
    ) {
        var record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
        record.competitorSales += 1
        record.competitorRevenue += revenue
        record.competitorCost += cost
        openSegmentWeek[key] = record
        guard competitors.indices.contains(competitorIndex) else { return }
        var records = competitors[competitorIndex].segmentRecords[key] ?? []
        if let lastIndex = records.indices.last, records[lastIndex].turn == turn {
            records[lastIndex].competitorSales += 1
            records[lastIndex].competitorRevenue += revenue
            records[lastIndex].competitorCost += cost
        } else {
            records.append(SegmentWeekRecord(
                turn: turn,
                competitorSales: 1,
                competitorRevenue: revenue,
                competitorCost: cost
            ))
        }
        competitors[competitorIndex].segmentRecords[key] = Array(records.suffix(16))
    }

    private func segmentKey(for lead: BuyerLead) -> MarketSegmentKey {
        let district = stores.first(where: { $0.id == lead.storeID })
            .flatMap { plot(id: $0.plotID)?.district } ?? .suburb
        return MarketSegmentKey(
            district: district,
            category: lead.desiredCategory ?? .compact,
            purpose: lead.purpose,
            productKind: lead.desiredProductKind
        )
    }

    private func generateSegmentBuyer(
        district: DistrictKind,
        category: VehicleCategory,
        purpose: CustomerPurpose,
        productKind: MarketProductKind,
        seed: Int
    ) {
        let key = MarketSegmentKey(district: district, category: category, purpose: purpose, productKind: productKind)
        let desiredGrade = requestedSpecialtyGrade(for: key, seed: seed + 263)
        let preference: BuyerVehiclePreference = .category(category)
        let destination = assignedStore(
            in: district,
            buyerPreference: preference,
            buyerPurpose: purpose,
            buyerProductKind: productKind,
            buyerGrade: desiredGrade,
            sellerCategory: nil,
            seed: seed
        )
        guard case .player(let storeID) = destination else {
            registerSegmentDemand(key)
            if case .deferred = destination {
                registerSegmentUnmet(key)
            } else if !competitorHandlesBuyer(category: category, purpose: purpose, productKind: productKind, desiredGrade: desiredGrade, district: district, seed: seed) {
                registerSegmentUnmet(key)
            }
            return
        }
        let lead = makeBuyerLead(
            storeID: storeID,
            preference: preference,
            purpose: purpose,
            productKind: productKind,
            grade: desiredGrade,
            seed: seed
        )
        buyerLeads.append(lead)
        // 広域集客の客は、販売と同じく来店先の地区の需要として数える。
        let marketDistrict = stores.first(where: { $0.id == storeID })
            .flatMap { plot(id: $0.plotID)?.district } ?? district
        registerSegmentDemand(MarketSegmentKey(
            district: marketDistrict, category: category, purpose: purpose, productKind: productKind
        ))
        if let storeIndex = stores.firstIndex(where: { $0.id == storeID }) {
            stores[storeIndex].weeklyBuyerArrivals = stores[storeIndex].buyerArrivalsThisWeek + 1
        }
    }

    func generateWeeklyCustomerLeads(forceTutorialStoreID: UUID? = nil) {
        buyerLeads.removeAll()
        purchaseCases.removeAll()
        customerCustomizationOrders.removeAll { $0.status == .pending }
        openSegmentWeek = [:]
        for index in stores.indices {
            stores[index].weeklyBuyerArrivals = 0
            stores[index].weeklySellerArrivals = 0
        }

        for (districtIndex, kind) in DistrictKind.allCases.enumerated() {
            let totalBuyerPool = weeklyBuyerPool(in: kind)
            let nicheKinds = MarketProductKind.allCases.filter(\.isNiche)
            let baselineNicheShare = nicheKinds.reduce(0.0) { $0 + baseNicheDemandShare(for: $1, in: kind) }
            let standardCount = max(0, totalBuyerPool - Int((Double(totalBuyerPool) * baselineNicheShare).rounded()))
            for offset in 0..<standardCount {
                let seed = turn * 10_007 + districtIndex * 997 + offset * 61 + 17
                let preference = leadPreference(in: kind, seed: seed + 23)
                let purpose = defaultCustomerPurpose(for: preference.category, seed: seed + 29)
                generateSegmentBuyer(
                    district: kind,
                    category: preference.category ?? .compact,
                    purpose: purpose,
                    productKind: .standard,
                    seed: seed
                )
            }

            for (kindIndex, productKind) in nicheKinds.enumerated() {
                let categories = nicheCategories(for: productKind)
                for (categoryOffset, category) in categories.enumerated() {
                    let purpose = productKind.customerPurpose
                    let key = MarketSegmentKey(district: kind, category: category, purpose: purpose, productKind: productKind)
                    let expected = Double(totalBuyerPool)
                        * baseNicheDemandShare(for: productKind, in: kind)
                        * categoryDemandWeight(category, among: categories, in: kind)
                        * activeTrendMultiplier(for: key)
                    var state = segmentMarkets[key] ?? SegmentMarketState()
                    state.demandCarry += expected
                    let generated = Int(state.demandCarry.rounded(.down))
                    state.demandCarry -= Double(generated)
                    segmentMarkets[key] = state
                    for offset in 0..<generated {
                        let seed = turn * 12_011
                            + districtIndex * 1_103
                            + kindIndex * 149
                            + categoryOffset * 47
                            + offset * 71
                            + simulationSeed
                        generateSegmentBuyer(
                            district: kind,
                            category: category,
                            purpose: purpose,
                            productKind: productKind,
                            seed: seed
                        )
                    }
                }
            }

            for offset in 0..<weeklySellerPool(in: kind) {
                let seed = turn * 11_003 + districtIndex * 1_009 + offset * 67 + 41
                let category = sellerCategory(in: kind, seed: seed + 31)
                let destination = assignedStore(in: kind, buyerPreference: nil, buyerPurpose: nil, buyerProductKind: nil, sellerCategory: category, seed: seed)
                guard case .player(let storeID) = destination else {
                    if case .competitor = destination {
                        competitorHandlesSeller(category: category, district: kind, seed: seed)
                    }
                    continue
                }
                guard
                      let store = stores.first(where: { $0.id == storeID }),
                      let storePlot = plot(id: store.plotID) else { continue }
                purchaseCases.append(makePurchaseCase(storeID: storeID, plot: storePlot, category: category, seed: seed))
                if let storeIndex = stores.firstIndex(where: { $0.id == storeID }) {
                    stores[storeIndex].weeklySellerArrivals = stores[storeIndex].sellerArrivalsThisWeek + 1
                }
            }
        }

        // The service workshop also handles appraisal intake, guaranteeing two
        // additional weekly opportunities on top of its +24% seller attraction.
        for store in stores where store.isOperational && store.facilities.contains(.serviceWorkshop) {
            guard let storeIndex = stores.firstIndex(where: { $0.id == store.id }),
                  let storePlot = plot(id: store.plotID) else { continue }
            var added = 0
            var attempt = 0
            while added < 2 && attempt < 20 {
                let pendingCount = purchaseCases.filter { $0.storeID == store.id }.reduce(0) { $0 + $1.lotCount }
                let freeCapacity = store.type.capacity - store.inventoryCount - incomingCount(for: store.id) - pendingCount
                guard freeCapacity > 0 else { break }
                let seed = turn * 13_019 + store.plotID * 137 + attempt * 73
                attempt += 1
                let category = sellerCategory(in: storePlot.district, seed: seed + 31)
                guard store.marketPolicy.acceptedConditions.contains(sellerConditionBand(seed: seed)) else { continue }
                let item = makePurchaseCase(storeID: store.id, plot: storePlot, category: category, seed: seed)
                purchaseCases.append(item)
                stores[storeIndex].weeklySellerArrivals = stores[storeIndex].sellerArrivalsThisWeek + 1
                added += 1
            }
        }

        generateSpecialtyReferralPurchaseCases()
        generateCustomerCustomizationOrders()
        generateCertifiedSpecialtyDestinationLeads()
        generateReplacementLeads()

        if let storeID = forceTutorialStoreID,
           let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
           let storePlot = plot(id: stores[storeIndex].plotID) {
            let category = recommendedCategories(for: storePlot.district).first ?? .compact
            if !buyerLeads.contains(where: { $0.storeID == storeID }) {
                let purpose = defaultCustomerPurpose(for: category, seed: storePlot.id * 101 + 7)
                let key = MarketSegmentKey(district: storePlot.district, category: category, purpose: purpose, productKind: .standard)
                registerSegmentDemand(key)
                buyerLeads.append(makeBuyerLead(storeID: storeID, preference: .category(category), purpose: purpose, seed: storePlot.id * 101 + 7))
                stores[storeIndex].weeklyBuyerArrivals = stores[storeIndex].buyerArrivalsThisWeek + 1
            }
            if !purchaseCases.contains(where: { $0.storeID == storeID }) {
                purchaseCases.append(makePurchaseCase(storeID: storeID, plot: storePlot, category: category, seed: storePlot.id * 103 + 13))
                stores[storeIndex].weeklySellerArrivals = stores[storeIndex].sellerArrivalsThisWeek + 1
            }
        }
        // 後から来た客の車を競合が買い、先の客に示した店が埋まっていることがある。
        refreshCompetitorPurchaseOffers()
    }

    /// 車検を通さずに買い替える固定客。今の車を下取りに出し、よその店とは見比べない。最初に応対する。
    private func generateReplacementLeads() {
        for index in stores.indices {
            let store = stores[index]
            guard let customers = replacementCustomers[store.id], let plot = plot(id: store.plotID) else { continue }
            for (offset, customer) in customers.enumerated() {
                let seed = turn * 31_013 + store.plotID * 547 + offset * 101
                let category = marketRoll(seed: seed + 3) < 0.70
                    ? customer.category
                    : leadPreference(in: plot.district, seed: seed + 5).category ?? customer.category
                var lead = makeBuyerLead(storeID: store.id, preference: .category(category), seed: seed)
                lead.isReturning = true
                lead.competitorOffer = nil
                lead.tradeInVehicle = tradeInVehicle(of: customer, at: plot, storeID: store.id, seed: seed + 7)
                buyerLeads.insert(lead, at: offset)
                stores[index].weeklyBuyerArrivals += 1
                registerSegmentDemand(segmentKey(for: lead))
            }
        }
        replacementCustomers = [:]
    }

    private func generateCertifiedSpecialtyDestinationLeads() {
        for storeIndex in stores.indices where stores[storeIndex].isOperational {
            let store = stores[storeIndex]
            guard let plot = plot(id: store.plotID) else { continue }
            for shop in SpecialtyShop.allCases where !store.certifiedSpecialties.isDisjoint(with: shop.productKinds) {
                let tier = specialtyProgress(for: store, shop: shop).tier
                guard tier > 0 else { continue }
                let productKind = specialtyProduct(of: shop, at: store)
                let pool = referralModelPool(for: productKind, store: store)
                guard !pool.isEmpty else { continue }
                for offset in 0..<tier {
                    let seed = turn * 29_011
                        + store.plotID * 521
                        + offset * 113
                        + (productKind == .collector ? 17 : 0)
                        + simulationSeed
                    let model = pool[abs(seed) % pool.count]
                    let preference: BuyerVehiclePreference = switch shop {
                    case .classic: .exactModel(model.id)
                    case .sports: detailedBuyerPreference(from: .category(.sports), seed: seed + 23)
                    default: .category(model.category)
                    }
                    let lead = makeBuyerLead(
                        storeID: store.id,
                        preference: preference,
                        purpose: productKind.customerPurpose,
                        productKind: productKind,
                        seed: seed
                    )
                    buyerLeads.append(lead)
                    stores[storeIndex].weeklyBuyerArrivals += 1
                    let key = MarketSegmentKey(
                        district: plot.district,
                        category: model.category,
                        purpose: productKind.customerPurpose,
                        productKind: productKind
                    )
                    registerSegmentDemand(key)
                }
            }
        }
    }

    func specialtyReferralProduct(for store: Store) -> MarketProductKind? {
        switch store.marketPolicy.targetPurpose {
        case .performance: return .sportTuned
        case .welfare: return .welfare
        case .mobileBusiness: return economicIndex < 0.95 ? .kitchenCar : .mobileSales
        case .camper: return .camper
        case .work, .corporate: return .workCargo
        case .outdoor: return .outdoor
        case .general, .family:
            let restorationExpertise = store.expertise.project(.refurbishment)
                + companyExpertise.project(.refurbishment) * GameTuning.Specialty.companyExpertiseShare
            return restorationExpertise >= Double(SpecialtyShop.classicOrderExpertise) ? .collector : nil
        }
    }

    /// 専門店がいま扱う商品。移動販売は景気でキッチンカーと入れ替わる。
    func specialtyProduct(of shop: SpecialtyShop, at store: Store) -> MarketProductKind {
        specialtyReferralProduct(for: store).flatMap { shop.productKinds.contains($0) ? $0 : nil } ?? shop.productKinds[0]
    }

    func referralProjectKind(for productKind: MarketProductKind, seed: Int) -> WorkshopProjectKind {
        let roll = transactionRoll(seed: seed + 701)
        return switch productKind {
        case .sportTuned: roll < 0.50 ? .streetTuning : (roll < 0.80 ? .driftTuning : .circuitTuning)
        case .welfare: roll < 0.55 ? .liftSeatConversion : .wheelchairConversion
        case .mobileSales: .mobileSalesConversion
        case .kitchenCar: .kitchenCarConversion
        case .camper: .camperConversion
        case .workCargo: .workConversion
        case .outdoor: .outdoorConversion
        case .collector, .refurbished: .refurbishment
        case .standard: .basicService
        case .repaired: .repair
        }
    }

    func referralModelPool(for productKind: MarketProductKind, store: Store) -> [VehicleCatalogEntry] {
        let available = VehicleCatalog.available(through: turn)
        let pool: [VehicleCatalogEntry] = switch productKind {
        case .sportTuned: available.filter { $0.isSportTuningBase && !$0.isRareClassic }
        case .welfare: available.filter { [.kei, .compact, .minivan].contains($0.category) && !$0.isRareClassic }
        case .mobileSales, .kitchenCar: available.filter { [.minivan, .pickup].contains($0.category) && !$0.isRareClassic }
        case .camper: available.filter { $0.category == .minivan && !$0.isRareClassic }
        case .workCargo: available.filter { [.minivan, .pickup].contains($0.category) && !$0.isRareClassic }
        case .outdoor: available.filter { [.suv, .pickup, .minivan].contains($0.category) && !$0.isRareClassic }
        case .collector: VehicleCatalog.rareClassics
        case .standard, .repaired, .refurbished: []
        }
        let preferred = pool.filter { store.marketPolicy.priorityCategories.contains($0.category) }
        return preferred.isEmpty ? pool : preferred
    }

    private func customizationOrderTerms(
        kind: WorkshopProjectKind,
        grade: SpecialtyProductGrade,
        model: VehicleCatalogEntry,
        store: Store,
        district: DistrictKind,
        ignoresTrends: Bool
    ) -> (cost: Int, work: Int, revenue: Int) {
        let rateAndWork: (Double, Int) = switch kind {
        case .streetTuning: (GameTuning.Specialty.orderMaterialRate.streetTuning, 5)
        case .driftTuning: (GameTuning.Specialty.orderMaterialRate.driftTuning, 7)
        case .circuitTuning: (GameTuning.Specialty.orderMaterialRate.circuitTuning, 9)
        case .liftSeatConversion: (GameTuning.Specialty.orderMaterialRate.liftSeat, 5)
        case .wheelchairConversion: (GameTuning.Specialty.orderMaterialRate.wheelchair, 8)
        case .mobileSalesConversion: (GameTuning.Specialty.orderMaterialRate.mobileSales, 6)
        case .kitchenCarConversion: (GameTuning.Specialty.orderMaterialRate.kitchenCar, 10)
        case .camperConversion: (GameTuning.Specialty.orderMaterialRate.camper, 10)
        case .workConversion: (GameTuning.Specialty.orderMaterialRate.workCargo, 5)
        case .outdoorConversion: (GameTuning.Specialty.orderMaterialRate.outdoor, 4)
        case .refurbishment:
            (model.isRareClassic ? GameTuning.Specialty.orderMaterialRate.classicRefurbishment : GameTuning.Specialty.orderMaterialRate.refurbishment, 6)
        case .basicService: (GameTuning.Specialty.orderMaterialRate.basicService, 1)
        case .repair: (GameTuning.Specialty.orderMaterialRate.repair, 3)
        }
        // 旧車は相場の開きが大きいので、作業の見積もりは900万円の車を上限にする。
        let quotedPrice = model.isRareClassic ? min(GameTuning.Specialty.orderClassicPriceLimit, model.referenceRetailPrice) : model.referenceRetailPrice
        let materialCost = max(GameTuning.Specialty.orderMinimumMaterialCost, Int(Double(quotedPrice) * rateAndWork.0 * grade.costMultiplier))
        let state = kind.productState ?? .stock
        let productKind = MarketProductKind.resolve(productState: state, isRareClassic: model.isRareClassic)
        let key = MarketSegmentKey(
            district: district,
            category: model.category,
            purpose: state.purpose ?? store.marketPolicy.targetPurpose,
            productKind: productKind
        )
        let readiness = specialtyReadiness(for: store, productKind: productKind)
        let trend = segmentWillingnessFactor(for: key, store: store, productState: state, grade: grade, ignoresTrends: ignoresTrends)
        let revenue = max(
            materialCost + GameTuning.Specialty.orderMinimumGross,
            Int(Double(materialCost)
                * (GameTuning.Specialty.orderPriceMultiplier + readiness * GameTuning.Specialty.orderPriceMultiplierPerReadiness) * trend)
        )
        let baseWork: Int = switch kind {
        case .basicService: GameTuning.Specialty.projectWork.basicService
        case .repair: GameTuning.Specialty.orderRepairWork
        case .refurbishment: GameTuning.Specialty.projectWork.refurbishment
        case .camperConversion: GameTuning.Specialty.projectWork.camper
        case .circuitTuning: GameTuning.Specialty.projectWork.circuitTuning
        case .kitchenCarConversion: GameTuning.Specialty.projectWork.kitchenCar
        case .workConversion: GameTuning.Specialty.projectWork.workCargo
        case .streetTuning: GameTuning.Specialty.projectWork.streetTuning
        case .liftSeatConversion: GameTuning.Specialty.projectWork.liftSeat
        case .outdoorConversion: GameTuning.Specialty.projectWork.outdoor
        case .driftTuning: GameTuning.Specialty.projectWork.driftTuning
        case .wheelchairConversion: GameTuning.Specialty.projectWork.wheelchair
        case .mobileSalesConversion: GameTuning.Specialty.projectWork.mobileSales
        }
        let workMultiplier: Double = switch grade {
        case .low: GameTuning.Specialty.gradeWorkMultiplier.low
        case .middle: GameTuning.Specialty.gradeWorkMultiplier.middle
        case .high: GameTuning.Specialty.gradeWorkMultiplier.high
        }
        let work = Int((Double(baseWork) * workMultiplier).rounded(.up))
        return (materialCost, work, revenue)
    }

    /// 1週間に届く持ち込み改造の見込み件数。
    func expectedCustomizationOrders(
        for productKind: MarketProductKind,
        in district: DistrictKind,
        weeklyBuyers: Double,
        readiness: Double,
        trend: Double,
        tier: Int
    ) -> Double {
        let cap = productKind == .collector
            ? GameTuning.Specialty.orderWeeklyMaximum.collector
            : (productKind == .sportTuned ? GameTuning.Specialty.orderWeeklyMaximum.sportTuned : GameTuning.Specialty.orderWeeklyMaximum.other)
        return min(
            cap,
            GameTuning.Specialty.orderWeeklyBase + weeklyBuyers
                * max(GameTuning.Specialty.orderMinimumDemandShare, baseNicheDemandShare(for: productKind, in: district))
                * readiness
                * trend
                * GameTuning.Specialty.orderDemandRate
                * Double(tier + 1)
        )
    }

    func drawCustomizationOrder(
        for productKind: MarketProductKind,
        from pool: [VehicleCatalogEntry],
        store: Store,
        district: DistrictKind,
        seed: Int,
        ignoresTrends: Bool = false
    ) -> (model: VehicleCatalogEntry, kind: WorkshopProjectKind, grade: SpecialtyProductGrade, terms: (cost: Int, work: Int, revenue: Int)) {
        let model = pool[abs(seed) % pool.count]
        let kind = referralProjectKind(for: productKind, seed: seed)
        let key = MarketSegmentKey(
            district: district,
            category: model.category,
            purpose: productKind.customerPurpose,
            productKind: productKind
        )
        let grade = requestedSpecialtyGrade(for: key, seed: seed + 809, ignoresTrends: ignoresTrends) ?? .low
        return (model, kind, grade, customizationOrderTerms(
            kind: kind, grade: grade, model: model, store: store, district: district, ignoresTrends: ignoresTrends
        ))
    }

    private func generateCustomerCustomizationOrders() {
        for store in stores where store.isOperational
            && store.employees.contains(where: { $0.assignment == .service }) {
            guard let plot = plot(id: store.plotID),
                  let productKind = specialtyReferralProduct(for: store) else { continue }
            let requiredFacility: StoreFacility = productKind == .collector ? .serviceWorkshop : .customWorkshop
            guard store.facilities.contains(requiredFacility) else { continue }
            let readiness = specialtyReadiness(for: store, productKind: productKind)
            guard readiness >= GameTuning.Specialty.orderMinimumReadiness else { continue }
            let pool = referralModelPool(for: productKind, store: store)
            guard !pool.isEmpty else { continue }
            let representative = pool[abs(turn * 47 + store.plotID) % pool.count]
            let key = MarketSegmentKey(
                district: plot.district,
                category: representative.category,
                purpose: productKind.customerPurpose,
                productKind: productKind
            )
            let expected = expectedCustomizationOrders(
                for: productKind,
                in: plot.district,
                weeklyBuyers: Double(weeklyBuyerPool(in: plot.district)),
                readiness: readiness,
                trend: activeTrendMultiplier(for: key),
                tier: specialtyCertificationTier(for: store, productKind: productKind)
            )
            let whole = Int(expected.rounded(.down))
            let fractional = expected - Double(whole)
            let extra = transactionRoll(seed: turn * 23_021 + store.plotID * 419 + simulationSeed) < fractional ? 1 : 0
            let count = whole + extra
            for offset in 0..<count {
                let seed = turn * 23_123 + store.plotID * 431 + offset * 97 + simulationSeed
                let (model, kind, grade, terms) = drawCustomizationOrder(
                    for: productKind, from: pool, store: store, district: plot.district, seed: seed
                )
                customerCustomizationOrders.append(CustomerCustomizationOrder(
                    id: UUID(),
                    storeID: store.id,
                    modelID: model.id,
                    category: model.category,
                    kind: kind,
                    grade: grade,
                    quotedRevenue: terms.revenue,
                    materialCost: terms.cost,
                    requiredWork: terms.work,
                    remainingWork: terms.work,
                    generatedTurn: turn,
                    expiresTurn: turn + 1,
                    startedTurn: nil,
                    priority: 1,
                    status: .pending
                ))
            }
        }
    }

    private enum VisitDestination {
        case player(UUID)
        case competitor
        case deferred
    }

    /// 客1組が、その店を選ぶ重み。毎週の来店と、4週間の見通しの両方が使う。
    private func buyerVisitWeight(
        of store: Store, visitWeight visit: Double, in kind: DistrictKind, category desiredCategory: VehicleCategory?,
        purpose buyerPurpose: CustomerPurpose?, productKind buyerProductKind: MarketProductKind?,
        grade buyerGrade: SpecialtyProductGrade?
    ) -> Double {
        let matchingInventory = store.inventory.reduce(0) { total, batch in
            guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved,
                  desiredCategory == nil || batch.category == desiredCategory,
                  buyerProductKind == nil || marketProductMatches(actual: marketProductKind(for: batch), desired: buyerProductKind!),
                  gradeMatches(actual: batch.productGrade, desired: buyerGrade) else {
                return total
            }
            return total + batch.count
        }
        let nicheReadiness: Double
        if buyerProductKind?.isNiche == true {
            let policyFit = store.marketPolicy.targetPurpose == buyerPurpose
                || store.marketPolicy.priorityCategories.contains(desiredCategory ?? .compact)
            nicheReadiness = matchingInventory > 0
                ? 1 + min(GameTuning.Visits.nicheMaximumStockLift, Double(matchingInventory) * GameTuning.Visits.nicheLiftPerMatchingCar)
                : (policyFit
                    ? GameTuning.Visits.nicheWithoutStockMultiplier.fittingPolicy : GameTuning.Visits.nicheWithoutStockMultiplier.otherPolicy)
        } else {
            nicheReadiness = matchingInventory == 0
                ? GameTuning.Visits.standardWithoutStockMultiplier
                : GameTuning.Visits.standardWithStockMultiplier
                    + min(GameTuning.Visits.standardMaximumStockLift, Double(matchingInventory) * GameTuning.Visits.standardLiftPerMatchingCar)
        }
        let repositioning = store.marketRepositioningWeeks > 0
            ? (store.marketRepositioningWeeks == 2
                ? GameTuning.Visits.repositioningMultiplier.firstWeek : GameTuning.Visits.repositioningMultiplier.secondWeek)
            : 1.0
        let desiredKey = MarketSegmentKey(
            district: kind,
            category: desiredCategory ?? .compact,
            purpose: buyerPurpose ?? .general,
            productKind: buyerProductKind ?? .standard
        )
        // 地域一番店の判定は、専門の車だけが対象。
        let referral = desiredKey.productKind.isNiche && regionalNicheLeaderKey(for: store) == desiredKey
            ? GameTuning.Visits.regionalLeaderMultiplier : 1.0
        let specialtyBrand = specialtyBrandAttractionMultiplier(for: store, key: desiredKey)
        return visit
            * buyerAttractionFactor(for: store, category: desiredCategory, purpose: buyerPurpose)
            * (store.marketPolicy.targetPurpose == buyerPurpose
                ? GameTuning.Visits.purposeMultiplier.matching : GameTuning.Visits.purposeMultiplier.other)
            * nicheReadiness
            * repositioning
            * referral
            * specialtyBrand
    }

    /// 今の品ぞろえと方針のままなら、その店に1週間に来る客の数。週ごとの振れと季節はならす。
    /// `ordinary` は普通の車を探す客、`specialty` は改造した車や旧車を探す客。
    /// 客の希望の割合と店の選ばれ方は、毎週の `generateWeeklyCustomerLeads` と同じ計算を使う。
    /// 車検を機に買い替える固定客は、時期が決まっているので `expectedReplacementVisits` で別に数える。
    /// 方針を変えたときの姿を見積もるなら、変えた後の店を `changed` に渡す。
    func expectedWeeklyBuyerArrivals(to storeID: UUID, changed: Store? = nil) -> (ordinary: Double, specialty: Double) {
        guard let store = changed ?? stores.first(where: { $0.id == storeID }), store.isOperational else { return (0, 0) }
        let entrants = stores.compactMap { $0.isOperational ? marketEntrant($0.id == storeID ? store : $0) : nil }
        let local = DistrictKind.allCases.reduce(into: (ordinary: 0.0, specialty: 0.0)) { result, kind in
            let visits = entrants.map { ($0.store, visitWeight(of: $0, in: kind)) }.filter { $0.1 > 0 }
            guard visits.contains(where: { $0.0.id == storeID }) else { return }
            let others = competitorBuyerWeights(in: kind).reduce(GameTuning.Visits.deferredVisitWeight, +)
            @MainActor func share(_ category: VehicleCategory, _ purpose: CustomerPurpose, _ product: MarketProductKind, _ grade: SpecialtyProductGrade?) -> Double {
                let weights = visits.map {
                    (id: $0.0.id, weight: buyerVisitWeight(
                        of: $0.0, visitWeight: $0.1, in: kind, category: category, purpose: purpose, productKind: product, grade: grade
                    ))
                }
                let own = weights.first { $0.id == storeID }?.weight ?? 0
                return own / weights.reduce(others) { $0 + $1.weight }
            }
            let nicheKinds = MarketProductKind.allCases.filter(\.isNiche)
            let nicheShares = nicheKinds.map { baseNicheDemandShare(for: $0, in: kind) }
            let categories = leadCategoryWeights(in: kind)
            let categoryTotal = categories.reduce(0.0) { $0 + $1.1 }
            let standard = categories.reduce(0.0) { total, item in
                let purpose = customerPurposeShares(for: item.0)
                return total + item.1 / categoryTotal * (
                    purpose.share * share(item.0, purpose.main, .standard, nil)
                        + (1 - purpose.share) * share(item.0, purpose.other, .standard, nil)
                )
            } * max(0, 1 - nicheShares.reduce(0, +))
            let niche = zip(nicheKinds, nicheShares).reduce(0.0) { total, item in
                let options = nicheCategories(for: item.0)
                return total + options.reduce(0.0) { sum, category in
                    let purpose = item.0.customerPurpose
                    let key = MarketSegmentKey(district: kind, category: category, purpose: purpose, productKind: item.0)
                    let grades = specialtyGradeDemandShares(for: key)
                    let chosen = grades.isEmpty
                        ? share(category, purpose, item.0, nil)
                        : grades.reduce(0.0) { $0 + $1.value * share(category, purpose, item.0, $1.key) }
                    return sum + categoryDemandWeight(category, among: options, in: kind) * activeTrendMultiplier(for: key) * chosen
                } * item.1
            }
            result.ordinary += typicalWeeklyBuyers(in: kind) * standard
            result.specialty += typicalWeeklyBuyers(in: kind) * niche
        }
        // 認定を受けた専門店には、その車を指名する客が決まった数だけ来る。
        let destination = SpecialtyShop.allCases.reduce(0) { total, shop in
            guard !store.certifiedSpecialties.isDisjoint(with: shop.productKinds),
                  !referralModelPool(for: specialtyProduct(of: shop, at: store), store: store).isEmpty else { return total }
            return total + max(0, specialtyProgress(for: store, shop: shop).tier)
        }
        return (local.ordinary, local.specialty + Double(destination))
    }

    private func competitorBuyerWeights(in kind: DistrictKind) -> [Double] {
        competitors.flatMap { competitor in
            competitor.plotIDs.compactMap { plot(id: $0) }.filter { $0.district == kind }
                .map { max(0.05, competitorMarketWeight(competitor, plot: $0)) }
        }
    }

    /// これから `weeks` 週のうちに車検の時期が来て、買い替えに来ると見込む固定客の数。
    func expectedReplacementVisits(to store: Store, weeks: Int) -> Double {
        store.customers.reduce(0.0) {
            guard $1.inspectionTurn - turn <= weeks else { return $0 }
            return $0 + store.inspectionReturnRate(hadCheckup: $1.hadCheckup) * $1.replacementRate
        }
    }

    private func assignedStore(
        in kind: DistrictKind,
        buyerPreference: BuyerVehiclePreference?,
        buyerPurpose: CustomerPurpose?,
        buyerProductKind: MarketProductKind?,
        buyerGrade: SpecialtyProductGrade? = nil,
        sellerCategory: VehicleCategory?,
        seed: Int
    ) -> VisitDestination {
        let forSeller = sellerCategory != nil
        var choices: [(destination: VisitDestination, weight: Double)] = []
        for store in stores where store.isOperational {
            guard let entrant = marketEntrant(store) else { continue }
            let storePlot = entrant.plot
            let weight: Double
            if forSeller {
                guard storePlot.district == kind else { continue }
                let freeCapacity = store.type.capacity - store.inventoryCount - incomingCount(for: store.id)
                guard freeCapacity > 0 else { continue }
                guard store.marketPolicy.acceptedConditions.contains(sellerConditionBand(seed: seed)) else { continue }
                let location = storePlot.visibility * storePlot.access * storePlot.traffic
                let marketing = advertisingAttractionFactor(store.advertising)
                    * employeeMarketingEfficiency(for: store.id, buyers: false)
                weight = max(
                    0.05,
                    store.reputation * location * marketing * (0.8 + store.serviceAllocation * 0.4)
                        * store.customerReviewAttraction(for: .seller)
                        * sellerAttractionFactor(for: store, category: sellerCategory ?? .compact)
                )
            } else {
                let visit = visitWeight(of: entrant, in: kind)
                guard visit > 0 else { continue }
                weight = buyerVisitWeight(
                    of: store, visitWeight: visit, in: kind, category: buyerPreference?.category,
                    purpose: buyerPurpose, productKind: buyerProductKind, grade: buyerGrade
                )
            }
            choices.append((.player(store.id), weight))
        }
        for competitor in competitors {
            for competitorPlot in competitor.plotIDs.compactMap({ plot(id: $0) }) where competitorPlot.district == kind {
                let weight = forSeller
                    ? competitor.strength * competitorPlot.visibility * competitorPlot.access * competitorPlot.traffic
                    : competitorMarketWeight(competitor, plot: competitorPlot)
                choices.append((.competitor, max(0.05, weight)))
            }
        }
        let total = choices.reduce(GameTuning.Visits.deferredVisitWeight) { $0 + $1.weight }
        var cursor = marketRoll(seed: seed) * total
        for choice in choices {
            cursor -= choice.weight
            if cursor < 0 { return choice.destination }
        }
        return .deferred
    }

    @discardableResult
    private func competitorHandlesBuyer(
        category: VehicleCategory,
        purpose: CustomerPurpose,
        productKind: MarketProductKind,
        desiredGrade: SpecialtyProductGrade?,
        district: DistrictKind,
        seed: Int
    ) -> Bool {
        let candidates = competitors.indices.flatMap { competitorIndex in
            competitors[competitorIndex].branches.indices.compactMap { branchIndex -> (Int, Int, Int, Double)? in
                let branch = competitors[competitorIndex].branches[branchIndex]
                guard plot(id: branch.plotID)?.district == district,
                      let bucketIndex = branch.inventory.firstIndex(where: {
                          $0.category == category
                              && $0.count > 0
                              && marketProductMatches(actual: $0.marketProductKind, desired: productKind)
                              && gradeMatches(actual: $0.productGrade, desired: desiredGrade)
                      }) else { return nil }
                let bucket = branch.inventory[bucketIndex]
                let purposeFit = bucket.purpose == purpose ? 1.18 : 0.88
                let staffing = min(1.18, 0.78 + Double(branch.workforce.salesStaff) * 0.10)
                let score = purposeFit * branch.reputation * staffing * (1 + Double(branch.advertising) / 600) * (0.85 + competitors[competitorIndex].strength * 0.15)
                return (competitorIndex, branchIndex, bucketIndex, score)
            }
        }
        guard !candidates.isEmpty else { return false }
        let total = candidates.reduce(0.0) { $0 + $1.3 }
        var cursor = transactionRoll(seed: seed + 311) * total
        let selected = candidates.first(where: { candidate in cursor -= candidate.3; return cursor <= 0 }) ?? candidates[0]
        let competitorIndex = selected.0, branchIndex = selected.1, bucketIndex = selected.2
        let bucket = competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex]
        let purposeFactor = bucket.purpose == purpose ? 1.08 : 0.96
        let key = MarketSegmentKey(district: district, category: category, purpose: purpose, productKind: productKind)
        let uncappedPrice = max(25, Int(Double(bucket.averageCost)
            * (1.22 + competitors[competitorIndex].strength * 0.10)
            * competitors[competitorIndex].branches[branchIndex].priceIndex
            * purposeFactor
            * segmentWillingnessFactor(for: key, productState: bucket.productState, grade: bucket.productGrade)))
        let price = bucket.marketProductKind.supportsGrades
            ? min(uncappedPrice, competitorSpecialtyPriceCap(for: bucket))
            : uncappedPrice
        competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].count -= 1
        competitors[competitorIndex].cash += price
        competitors[competitorIndex].branches[branchIndex].currentRevenue += price
        competitors[competitorIndex].branches[branchIndex].currentProfit += price - bucket.averageCost
        competitors[competitorIndex].expertise.add(category: category, purpose: purpose, points: 1)
        registerCompetitorSegmentSale(
            competitorIndex: competitorIndex,
            key,
            revenue: price,
            cost: bucket.averageCost
        )
        return true
    }

    @discardableResult
    private func competitorFulfillsBuyerLead(_ lead: BuyerLead) -> Bool {
        guard let offer = lead.competitorOffer,
              budgetAcceptance(payment: offer.price, lead: lead) > 0,
              let competitorIndex = competitors.firstIndex(where: { $0.id == offer.competitorID }) else { return false }
        for branchIndex in competitors[competitorIndex].branches.indices {
            guard let bucketIndex = competitors[competitorIndex].branches[branchIndex].inventory.firstIndex(where: {
                $0.category == offer.category
                    && $0.count > 0
                    && marketProductMatches(actual: $0.marketProductKind, desired: lead.desiredProductKind)
                    && gradeMatches(actual: $0.productGrade, desired: lead.desiredGrade)
            }) else { continue }
            let cost = competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].averageCost
            competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].count -= 1
            competitors[competitorIndex].cash += offer.price
            competitors[competitorIndex].branches[branchIndex].currentRevenue += offer.price
            competitors[competitorIndex].branches[branchIndex].currentProfit += offer.price - cost
            competitors[competitorIndex].expertise.add(category: offer.category, purpose: lead.purpose, points: 1)
            let district = plot(id: competitors[competitorIndex].branches[branchIndex].plotID)?.district ?? .suburb
            let key = MarketSegmentKey(district: district, category: offer.category, purpose: lead.purpose, productKind: lead.desiredProductKind)
            registerCompetitorSegmentSale(
                competitorIndex: competitorIndex,
                key,
                revenue: offer.price,
                cost: cost
            )
            return true
        }
        return false
    }

    /// 来店客が希望する車種の割合。合計は1とは限らない。
    private func leadCategoryWeights(in kind: DistrictKind) -> [(VehicleCategory, Double)] {
        guard let district = districts.first(where: { $0.kind == kind }) else { return [(.compact, 1)] }
        return VehicleCategory.allCases.map { category -> (VehicleCategory, Double) in
            let demand = district.demands[category] ?? 0.42
            let economyMultiplier: Double
            switch category {
            case .sedan, .suv, .sports:
                economyMultiplier = min(1.35, max(0.65,
                    1 + (householdPurchasingPowerIndex - 1) + (economicState.consumerConfidenceIndex - 1) * 0.45
                ))
            case .kei, .compact:
                economyMultiplier = min(1.35, max(0.85,
                    1 - (householdPurchasingPowerIndex - 1) * 0.55
                        + max(0, economicState.costPressureIndex - 1) * 0.25
                ))
            case .pickup:
                economyMultiplier = min(1.30, max(0.70,
                    1 + (economicState.realActivityIndex - 1) * 0.75
                        + (economicState.creditAvailabilityIndex - 1) * 0.35
                ))
            case .minivan:
                economyMultiplier = min(1.20, max(0.80,
                    1 + (householdPurchasingPowerIndex - 1) * 0.35
                ))
            }
            let broadDemand = category == .compact ? 1.16 : (category == .kei ? 1.04 : 1.0)
            return (category, max(0.05, demand * economyMultiplier * broadDemand))
        }
    }

    private func leadCategory(in kind: DistrictKind, seed: Int) -> VehicleCategory {
        let weighted = leadCategoryWeights(in: kind)
        let total = weighted.reduce(0.0) { $0 + $1.1 }
        var cursor = marketRoll(seed: seed) * total
        for (category, weight) in weighted {
            cursor -= weight
            if cursor <= 0 { return category }
        }
        return weighted.last?.0 ?? .compact
    }

    func sellerCategory(in kind: DistrictKind, seed: Int) -> VehicleCategory {
        guard let district = districts.first(where: { $0.kind == kind }) else { return .compact }
        let weighted = VehicleCategory.allCases.map { category in
            let ownershipTurnover: Double
            switch category {
            case .kei: ownershipTurnover = 0.92
            case .compact: ownershipTurnover = 1.0
            case .sedan: ownershipTurnover = 0.86
            case .minivan: ownershipTurnover = 0.98
            case .suv: ownershipTurnover = 0.90
            case .pickup: ownershipTurnover = 0.76
            case .sports: ownershipTurnover = 0.72
            }
            let highIncomeTurnover = [.sedan, .suv, .sports].contains(category)
                ? 0.88 + district.incomeIndex * 0.24
                : 1.0
            let supply = district.supplies[category] ?? 0.58
            let demand = district.demands[category] ?? 0.58
            let balancedAvailability = supply * 0.60 + demand * 0.40
            return (
                category,
                max(0.08, balancedAvailability * ownershipTurnover * highIncomeTurnover)
            )
        }
        let total = weighted.reduce(0.0) { $0 + $1.1 }
        var cursor = marketRoll(seed: seed) * total
        for (category, weight) in weighted {
            cursor -= weight
            if cursor <= 0 { return category }
        }
        return weighted.last?.0 ?? .compact
    }

    private func leadPreference(in kind: DistrictKind, seed: Int) -> BuyerVehiclePreference {
        return .category(leadCategory(in: kind, seed: seed))
    }

    // 店頭・掲載車を見て訪れた客。既存の地域需要の一部だけを振り分け、
    // 予算は店舗の値札ではなく同等車の小売相場で決める。
    private func listingInquiry(
        storeID: UUID, category: VehicleCategory, district: DistrictKind,
        income: Double, purpose: CustomerPurpose?, seed: Int
    ) -> BuyerLead? {
        let opening = max(0, 1 - Double(turn) / 48)
        let localDemand = vehicleDemand(category, in: district)
        let inquiryRate = 0.23 + 0.10 * opening + max(0, localDemand - 0.85) * 0.08
        guard marketRoll(seed: seed + 821) < min(0.42, inquiryRate),
              let store = stores.first(where: { $0.id == storeID }) else { return nil }
        let options = store.inventory.filter {
            $0.category == category && !$0.isInWorkshop && !$0.isReserved && $0.count > 0
                && marketProductMatches(actual: marketProductKind(for: $0), desired: .standard)
                && $0.fault != .immobile && $0.fault != .major
        }
        guard !options.isEmpty else { return nil }
        let unit = options[Int(marketRoll(seed: seed + 823) * Double(options.count))]
        let retail = vehicleRetailValue(modelID: unit.modelID, category: category, modelYear: unit.modelYear,
                                        mileage: unit.mileage, quality: unit.quality, in: district)
        let pricePressure = min(1, Double(category.purchaseCost) * 2.0 / Double(max(1, retail)))
        guard marketRoll(seed: seed + 829) < pricePressure else { return nil }
        let budget = Double(retail) * (0.89 + marketRoll(seed: seed + 839) * 0.27) * income
        let preference: BuyerVehiclePreference = marketRoll(seed: seed + 853) < 0.45 ? .exactModel(unit.modelID) : .category(category)
        let purpose = purpose ?? defaultCustomerPurpose(for: category, seed: seed + 857)
        return BuyerLead(
            id: UUID(), storeID: storeID, preference: preference, budget: max(30, Int(budget)),
            minimumQuality: max(0.65, min(0.90, unit.quality - 0.07 + marketRoll(seed: seed + 859) * 0.10)),
            minimumModelYear: unit.modelYear - Int(marketRoll(seed: seed + 863) * 3),
            maximumMileage: max(10_000, unit.mileage + Int(marketRoll(seed: seed + 877) * 30_000) - 5_000),
            priceSensitivity: 0.85 + marketRoll(seed: seed + 881) * 0.4, generatedTurn: turn,
            purpose: purpose, competitorOffer: bestCompetitorSaleOffer(category: category, purpose: purpose,
                district: district, productKind: .standard, desiredGrade: nil)
        )
    }

    private func makeBuyerLead(
        storeID: UUID,
        preference: BuyerVehiclePreference,
        purpose requestedPurpose: CustomerPurpose? = nil,
        productKind: MarketProductKind = .standard,
        grade requestedGrade: SpecialtyProductGrade? = nil,
        seed: Int
    ) -> BuyerLead {
        let storePlot = stores.first(where: { $0.id == storeID }).flatMap { plot(id: $0.plotID) }
        let localDistrict = storePlot?.district ?? .suburb
        let localIncome = storePlot.map { district(for: $0).incomeIndex } ?? 1.0
        let incomeBudgetFactor = min(1.28, max(0.72,
            1
                + (householdPurchasingPowerIndex - 1) * 0.55
                + (economicState.creditAvailabilityIndex - 1) * 0.25
                + (localIncome - 1) * 0.20
        ))
        if productKind == .standard, let category = preference.category,
           let lead = listingInquiry(storeID: storeID, category: category, district: localDistrict,
                                     income: incomeBudgetFactor, purpose: requestedPurpose, seed: seed) {
            return lead
        }
        let resolvedPreference = productKind == .collector
            ? collectorBuyerPreference(category: preference.category ?? .sports, seed: seed + 401)
            : detailedBuyerPreference(from: preference, seed: seed + 401)
        let budget: Int
        let minimumQuality: Double
        let minimumModelYear: Int
        let maximumMileage: Int
        let priceSensitivity: Double
        switch resolvedPreference {
        case .category(let category):
            let budgetRate = 1.04 + marketRoll(seed: seed + 3) * 0.58
            budget = max(35, Int(Double(category.purchaseCost) * budgetRate * incomeBudgetFactor))
            minimumQuality = 0.72 + marketRoll(seed: seed + 5) * 0.12
            minimumModelYear = year - 7 - Int(marketRoll(seed: seed + 9) * 6)
            maximumMileage = 80_000 + Int(marketRoll(seed: seed + 11) * 7) * 10_000
            priceSensitivity = 0.82 + marketRoll(seed: seed + 7) * 0.36
        case .categoryOrigin(let category, let origin):
            let representative = VehicleCatalog.available(through: turn)
                .filter { $0.category == category && $0.origin == origin && !$0.isRareClassic }
                .max { $0.customerDemandIndex < $1.customerDemandIndex }
            let reference = representative.map {
                vehicleRetailValue(modelID: $0.id, category: category, modelYear: year - 3, mileage: 38_000, quality: 0.84, in: localDistrict)
            } ?? Int(Double(category.purchaseCost) * (origin == .imported ? 2.0 : 1.4))
            budget = max(60, Int(Double(reference) * (0.84 + marketRoll(seed: seed + 3) * 0.28) * incomeBudgetFactor))
            minimumQuality = 0.81 + marketRoll(seed: seed + 5) * 0.07
            minimumModelYear = max(2000, year - 5 - Int(marketRoll(seed: seed + 9) * 4))
            maximumMileage = 45_000 + Int(marketRoll(seed: seed + 11) * 65_000)
            priceSensitivity = 0.76 + marketRoll(seed: seed + 7) * 0.32
        case .maker(let category, let maker):
            let representative = VehicleCatalog.available(through: turn)
                .filter { $0.category == category && $0.maker == maker && !$0.isRareClassic }
                .max { $0.customerDemandIndex < $1.customerDemandIndex }
            let reference = representative.map {
                vehicleRetailValue(modelID: $0.id, category: category, modelYear: year - 2, mileage: 32_000, quality: 0.86, in: localDistrict)
            } ?? Int(Double(category.purchaseCost) * 1.4)
            budget = max(80, Int(Double(reference) * (0.85 + marketRoll(seed: seed + 3) * 0.27) * incomeBudgetFactor))
            minimumQuality = 0.82 + marketRoll(seed: seed + 5) * 0.08
            minimumModelYear = max(2000, year - 3 - Int(marketRoll(seed: seed + 9) * 4))
            maximumMileage = 35_000 + Int(marketRoll(seed: seed + 11) * 55_000)
            priceSensitivity = 0.72 + marketRoll(seed: seed + 7) * 0.30
        case .exactModel(let modelID):
            let model = VehicleCatalog.entry(id: modelID)
            let category = model?.category ?? .sedan
            let reference = model.map {
                vehicleRetailValue(modelID: $0.id, category: category, modelYear: year - 2, mileage: 28_000, quality: 0.88, in: localDistrict)
            } ?? Int(Double(category.purchaseCost) * 1.5)
            budget = max(80, Int(Double(reference) * (0.94 + marketRoll(seed: seed + 3) * 0.24) * incomeBudgetFactor))
            minimumQuality = 0.84 + marketRoll(seed: seed + 5) * 0.06
            // 車名指定の旧車に現行車の年式・走行距離を要求しない。
            let production = model?.classicProductionYears ?? model?.neoClassicSportYears
            let latest = production?.upperBound ?? model.map(lastProductionYear(for:)) ?? year
            let minimum = latest - 2 - Int(marketRoll(seed: seed + 9) * 4)
            minimumModelYear = max(production?.lowerBound ?? 2000, minimum)
            let ageAllowance = min(100_000, max(0, year - latest) * 8_000)
            maximumMileage = 25_000 + ageAllowance + Int(marketRoll(seed: seed + 11) * 50_000)
            priceSensitivity = 0.66 + marketRoll(seed: seed + 7) * 0.28
        case .budgetFirst:
            budget = Int(Double(80 + Int(marketRoll(seed: seed + 3) * 111)) * incomeBudgetFactor)
            minimumQuality = 0.80 + marketRoll(seed: seed + 5) * 0.03
            minimumModelYear = max(2000, year - 15)
            maximumMileage = 180_000
            priceSensitivity = 1.05 + marketRoll(seed: seed + 7) * 0.35
        }
        let forceDemoTradeIn = CommandLine.arguments.contains("-demo-proposal")
        let tradeInVehicle = (turn > 0 || forceDemoTradeIn) && (forceDemoTradeIn || marketRoll(seed: seed + 211) < 0.32)
            ? makeTradeInVehicle(storeID: storeID, seed: seed + 223)
            : nil
        let desiredCategory = resolvedPreference.category
        let purpose = requestedPurpose ?? defaultCustomerPurpose(for: desiredCategory, seed: seed + 257)
        let gradeKey = MarketSegmentKey(
            district: localDistrict,
            category: desiredCategory ?? .compact,
            purpose: purpose,
            productKind: productKind
        )
        let desiredGrade = productKind.supportsGrades
            ? (requestedGrade ?? requestedSpecialtyGrade(for: gradeKey, seed: seed + 263) ?? .low)
            : nil
        let nicheBudgetFactor: Double = switch productKind {
        case .standard: 1
        case .repaired: 1.04
        case .refurbished: 1.08
        case .camper: 1.30
        case .workCargo: 1.22
        case .outdoor: 1.15
        case .collector: 1.32
        case .sportTuned: 1.75
        case .welfare: 1.45
        case .mobileSales: 1.45
        case .kitchenCar: 1.70
        }
        return BuyerLead(
            id: UUID(),
            storeID: storeID,
            preference: resolvedPreference,
            budget: Int(Double(budget) * nicheBudgetFactor * (desiredGrade?.buyerBudgetMultiplier ?? 1)),
            minimumQuality: minimumQuality,
            minimumModelYear: minimumModelYear,
            maximumMileage: maximumMileage,
            priceSensitivity: priceSensitivity,
            generatedTurn: turn,
            tradeInVehicle: tradeInVehicle,
            purpose: purpose,
            desiredProductKind: productKind,
            desiredGrade: desiredGrade,
            competitorOffer: bestCompetitorSaleOffer(
                category: desiredCategory ?? .compact,
                purpose: purpose,
                district: localDistrict,
                productKind: productKind,
                desiredGrade: desiredGrade
            )
        )
    }

    private func collectorBuyerPreference(category: VehicleCategory, seed: Int) -> BuyerVehiclePreference {
        let candidates = VehicleCatalog.rareClassics.filter { $0.category == category }
        let pool = candidates.isEmpty ? VehicleCatalog.rareClassics : candidates
        guard !pool.isEmpty else { return .category(category) }
        return .exactModel(pool[abs(seed) % pool.count].id)
    }

    func defaultCustomerPurpose(for category: VehicleCategory?, seed: Int) -> CustomerPurpose {
        let shares = customerPurposeShares(for: category)
        return marketRoll(seed: seed) < shares.share ? shares.main : shares.other
    }

    /// その車種を探す客の用途と、主な用途の割合。
    private func customerPurposeShares(for category: VehicleCategory?) -> (main: CustomerPurpose, share: Double, other: CustomerPurpose) {
        switch category {
        case .minivan: (.family, 0.72, .camper)
        case .suv, .pickup: (.outdoor, 0.62, .family)
        case .sedan: (.corporate, 0.35, .general)
        case .kei, .compact: (.general, 0.66, .family)
        case .sports: (.performance, 1, .performance)
        case nil: (.general, 1, .general)
        }
    }

    private func detailedBuyerPreference(from preference: BuyerVehiclePreference, seed: Int) -> BuyerVehiclePreference {
        guard case .category(let category) = preference else { return preference }
        let target = vehicleModel(for: category, seed: seed)
        let roll = marketRoll(seed: seed + 17)
        if target.origin == .imported {
            // 輸入車は車体カテゴリと独立した希望条件として扱う。
            if roll < 0.45 { return .exactModel(target.id) }
            if roll < 0.75 { return .maker(category: category, maker: target.maker) }
            return .categoryOrigin(category: category, origin: .imported)
        }
        let categoryOnlyShare: Double
        switch category {
        case .kei: categoryOnlyShare = 0.50
        case .compact: categoryOnlyShare = 0.45
        case .sedan: categoryOnlyShare = 0.34
        case .minivan, .suv: categoryOnlyShare = 0.38
        case .pickup: categoryOnlyShare = 0.48
        case .sports: categoryOnlyShare = 0.18
        }
        if roll < categoryOnlyShare { return .category(category) }
        if roll < categoryOnlyShare + 0.34 { return .maker(category: category, maker: target.maker) }
        return .exactModel(target.id)
    }

    private func makeTradeInVehicle(storeID: UUID, seed: Int) -> TradeInVehicle? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let category = sellerCategory(in: plot.district, seed: seed + 3)
        let model = vehicleModel(for: category, seed: seed + 5)
        let profile = usedVehicleProfile(for: model, seed: seed + 7, maximumAge: 14)
        return tradeInVehicle(
            modelID: model.id, category: category, modelYear: profile.modelYear, mileage: profile.mileage,
            quality: profile.quality, at: plot, storeID: storeID, seed: seed
        )
    }

    /// 固定客が乗ってきた車。買ってから1年に8,000kmほど走り、状態も少しずつ下がる。
    private func tradeInVehicle(of customer: ServiceCustomer, at plot: LandPlot, storeID: UUID, seed: Int) -> TradeInVehicle {
        let years = Double(turn - customer.soldTurn) / 48
        return tradeInVehicle(
            modelID: customer.modelID, category: customer.category, modelYear: customer.modelYear,
            mileage: customer.mileage + Int(years * 8_000), quality: customer.quality - years * 0.025,
            at: plot, storeID: storeID, seed: seed
        )
    }

    private func tradeInVehicle(
        modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality: Double,
        at plot: LandPlot, storeID: UUID, seed: Int
    ) -> TradeInVehicle {
        let quality = min(0.90, max(0.50, quality - transactionRoll(seed: seed + 11) * 0.06))
        let conditionScore = Int((quality * 100).rounded())
        let condition = VehicleConditionProfile(
            exterior: conditionScore,
            interior: conditionScore,
            mechanical: conditionScore
        )
        let repairCost = restorationQuote(
            category: category,
            fault: .none,
            condition: condition,
            storeID: storeID
        ).finalCost
        let expectedRetail = vehicleRetailValue(
            modelID: modelID,
            category: category,
            modelYear: modelYear,
            mileage: mileage,
            quality: condition.restoredForRetail.quality,
            in: plot.district
        )
        // 下取りは販売成約を助けるため店舗買取よりやや薄利。
        // 査定額どおりに販売できた場合の想定粗利率を8〜20%に置く。
        let targetMargin = GameTuning.Pricing.tradeInMarginRate.minimum
            + transactionRoll(seed: seed + 13) * GameTuning.Pricing.tradeInMarginRate.spread
        let targetAllowance = expectedRetail
            - repairCost
            - Int((Double(expectedRetail) * targetMargin).rounded())
        let allowance = max(20, targetAllowance)
        return TradeInVehicle(
            modelID: modelID,
            category: category,
            modelYear: modelYear,
            mileage: mileage,
            condition: condition,
            appraisedValue: allowance,
            repairCost: repairCost
        )
    }
}
