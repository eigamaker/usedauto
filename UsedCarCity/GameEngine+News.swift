import Foundation

extension GameEngine {
    func marketResearchScore(for storeID: UUID) -> Double {
        guard let store = stores.first(where: { $0.id == storeID }) else { return 50 }
        let scores = store.employees.filter { $0.assignment == .research }.map { Double($0.researchSkill) }.sorted(by: >)
        guard let lead = scores.first else { return 50 }
        return min(99, lead + scores.dropFirst().reduce(0) { $0 + max(0, $1 - 50) * 0.25 })
    }

    func hasMarketResearcher(storeID: UUID) -> Bool {
        guard let store = stores.first(where: { $0.id == storeID }) else { return false }
        return store.employees.contains { $0.assignment == .research }
    }

    func marketForecastErrorRate(for storeID: UUID) -> Double {
        guard hasMarketResearcher(storeID: storeID) else { return 0.25 }
        let score = marketResearchScore(for: storeID)
        return interpolatedEmployeeEffect(score: score, low: 0.18, high: 0.02)
    }

    func competitorInformationErrorRate(for storeID: UUID?) -> Double {
        guard let storeID, hasMarketResearcher(storeID: storeID) else { return 0.25 }
        let score = marketResearchScore(for: storeID)
        return interpolatedEmployeeEffect(score: score, low: 0.18, high: 0.02)
    }

    func competitorEstimateRange(value: Int, storeID: UUID?, seed: Int = 0) -> ClosedRange<Int> {
        let error = competitorInformationErrorRate(for: storeID)
        let offset = (transactionRoll(seed: turn * 613 + seed) - 0.5) * error
        let center = Double(value) * (1 + offset)
        return max(0, Int((center * (1 - error)).rounded()))...max(0, Int((center * (1 + error)).rounded()))
    }

    func segmentResearchHorizon(for storeID: UUID) -> Int {
        guard hasMarketResearcher(storeID: storeID),
              stores.first(where: { $0.id == storeID })?.researchReports.contains(where: {
                  $0.kind == .segmentSurvey && $0.completedTurn <= turn && $0.expiresTurn >= turn
              }) == true else { return 0 }
        let score = marketResearchScore(for: storeID)
        if score >= 90 { return 8 }
        if score >= 75 { return 5 }
        return 2
    }

    func trendSignal(for productKind: MarketProductKind, storeID: UUID) -> TrendSignal? {
        guard productKind.isNiche else { return nil }
        guard let store = stores.first(where: { $0.id == storeID }),
              let storeDistrict = plot(id: store.plotID)?.district else { return nil }
        let relevantCategories = Set(nicheCategories(for: productKind))
        func appliesToStore(_ trend: SegmentTrend) -> Bool {
            trend.kind.productKind == productKind
                && trend.districts.contains(storeDistrict)
                && !trend.categories.isDisjoint(with: relevantCategories)
        }
        let horizon = segmentResearchHorizon(for: storeID)
        let matchingActive = segmentTrends.first {
            appliesToStore($0) && $0.startTurn <= turn && $0.endTurn > turn
        }
        if let matchingActive {
            return TrendSignal(
                id: matchingActive.id.uuidString,
                kind: matchingActive.kind,
                startRange: matchingActive.startTurn...matchingActive.startTurn,
                confidenceRange: 100...100,
                isFalsePositive: false,
                cause: matchingActive.cause
            )
        }
        guard horizon > 0 else { return nil }
        if let upcoming = segmentTrends.first(where: {
            appliesToStore($0) && $0.startTurn > turn && $0.startTurn <= turn + horizon
        }) {
            let score = marketResearchScore(for: storeID)
            let confidence: ClosedRange<Int> = score >= 85 ? 80...95 : score >= 70 ? 70...90 : 55...75
            let uncertainty = score >= 85 ? 1 : score >= 70 ? 2 : 3
            return TrendSignal(
                id: upcoming.id.uuidString,
                kind: upcoming.kind,
                startRange: max(turn + 1, upcoming.startTurn - uncertainty)...upcoming.startTurn + uncertainty,
                confidenceRange: confidence,
                isFalsePositive: false,
                cause: upcoming.cause
            )
        }
        let falseRoll = transactionRoll(seed: simulationSeed &+ turn &* 9_007 &+ productKind.rawValue.count * 131)
        let researchScore = marketResearchScore(for: storeID)
        let falseSignalRate = researchScore >= 85 ? 0.02 : researchScore >= 70 ? 0.07 : 0.15
        guard falseRoll < falseSignalRate else { return nil }
        let kind = SegmentTrendKind.allCases.first(where: { $0.productKind == productKind }) ?? .valueRebuild
        return TrendSignal(
            id: "false-\(turn)-\(productKind.rawValue)",
            kind: kind,
            startRange: turn + 1...turn + max(2, horizon),
            confidenceRange: 35...60,
            isFalsePositive: true,
            cause: narrativeCause(for: kind, startTurn: turn + 1)
        )
    }

    func segmentMarginRate(for kind: MarketProductKind) -> Double {
        switch kind {
        case .standard: GameTuning.Pricing.segmentMarginRate.standard
        case .repaired: GameTuning.Pricing.segmentMarginRate.repaired
        case .refurbished: GameTuning.Pricing.segmentMarginRate.refurbished
        case .camper: GameTuning.Pricing.segmentMarginRate.camper
        case .workCargo: GameTuning.Pricing.segmentMarginRate.workCargo
        case .outdoor: GameTuning.Pricing.segmentMarginRate.outdoor
        case .collector: GameTuning.Pricing.segmentMarginRate.collector
        case .sportTuned: GameTuning.Pricing.segmentMarginRate.sportTuned
        case .welfare: GameTuning.Pricing.segmentMarginRate.welfare
        case .mobileSales: GameTuning.Pricing.segmentMarginRate.mobileSales
        case .kitchenCar: GameTuning.Pricing.segmentMarginRate.kitchenCar
        }
    }

    func segmentCapitalMultiplier(for kind: MarketProductKind) -> Double {
        switch kind {
        case .standard: GameTuning.Pricing.segmentCapitalMultiplier.standard
        case .repaired: GameTuning.Pricing.segmentCapitalMultiplier.repaired
        case .workCargo: GameTuning.Pricing.segmentCapitalMultiplier.workCargo
        case .outdoor: GameTuning.Pricing.segmentCapitalMultiplier.outdoor
        case .refurbished: GameTuning.Pricing.segmentCapitalMultiplier.refurbished
        case .camper: GameTuning.Pricing.segmentCapitalMultiplier.camper
        case .collector: GameTuning.Pricing.segmentCapitalMultiplier.collector
        case .sportTuned: GameTuning.Pricing.segmentCapitalMultiplier.sportTuned
        case .welfare: GameTuning.Pricing.segmentCapitalMultiplier.welfare
        case .mobileSales: GameTuning.Pricing.segmentCapitalMultiplier.mobileSales
        case .kitchenCar: GameTuning.Pricing.segmentCapitalMultiplier.kitchenCar
        }
    }

    private func opportunityArchetype(for key: MarketSegmentKey) -> (name: String, tier: String) {
        switch key.productKind {
        case .standard: ("資本型総合量販", "後半")
        case .repaired: ("故障車再生", "序盤向け")
        case .workCargo: ("職人・配送仕様", "序盤向け")
        case .outdoor: ("アウトドア仕様", "序盤向け")
        case .camper: ("本格キャンピング", "資本型")
        case .refurbished where key.category == .sedan: ("高級セダン再生", "資本型")
        case .refurbished: ("完全再生", "中盤")
        case .collector: ("旧車・コレクター", "資本型")
        case .sportTuned: ("スポーツチューニング", "中盤")
        case .welfare: ("福祉車両", "中盤")
        case .mobileSales: ("移動販売バン", "中盤")
        case .kitchenCar: ("キッチンカー", "中盤")
        }
    }

    func segmentOpportunityReports(storeID: UUID, district: DistrictKind) -> [SegmentOpportunityReport] {
        guard let store = stores.first(where: { $0.id == storeID }) else { return [] }
        let fourWeekPool = max(1, weeklyBuyerPool(in: district) * 4)
        let error = marketForecastErrorRate(for: storeID)
        var reports: [SegmentOpportunityReport] = []
        for productKind in MarketProductKind.allCases {
            for category in nicheCategories(for: productKind) {
                let purpose = productKind == .standard
                    ? defaultCustomerPurpose(for: category, seed: simulationSeed + categoryIndex(category) * 31)
                    : productKind.customerPurpose
                let key = MarketSegmentKey(district: district, category: category, purpose: purpose, productKind: productKind)
                let share = productKind == .standard
                    ? max(0.72, 1 - MarketProductKind.allCases.filter(\.isNiche).reduce(0.0) { $0 + baseNicheDemandShare(for: $1, in: district) })
                        / Double(max(1, VehicleCategory.allCases.count))
                    : baseNicheDemandShare(for: productKind, in: district)
                        * categoryDemandWeight(category, among: nicheCategories(for: productKind), in: district)
                let trend = activeTrendMultiplier(for: key)
                let demandFloor = hasFourWeekNicheDemandFloor(
                    productKind: productKind,
                    district: district
                ) ? 1 : 0
                let projectedDemand = max(demandFloor, Int((Double(fourWeekPool) * share * trend).rounded()))
                let demandLow = max(demandFloor, Int(Double(projectedDemand) * (1 - error)))
                let demandHigh = max(demandFloor, Int(ceil(Double(projectedDemand) * (1 + error))))
                let demandRange: ClosedRange<Int> = demandLow...demandHigh
                let competitorInventory = competingInventory(for: key)
                let inventoryRange = competitorEstimateRange(value: competitorInventory, storeID: storeID, seed: key.id.count)
                let recent = segmentMarkets[key]?.recentFourWeeks ?? []
                let recentUnmet = recent.reduce(0) { $0 + $1.unmetDemand }
                let unmetMid = max(recentUnmet, projectedDemand - competitorInventory)
                let unmetRange = max(0, Int(Double(unmetMid) * (1 - error)))...max(0, Int(ceil(Double(unmetMid) * (1 + error))))
                let unitMargin = max(5, Int(Double(category.purchaseCost) * segmentMarginRate(for: productKind) * segmentWillingnessFactor(for: key)))
                let marginRange = max(1, Int(Double(unitMargin) * (1 - error)))...max(1, Int(ceil(Double(unitMargin) * (1 + error))))
                let requiredCapital = max(25, Int(Double(category.purchaseCost) * segmentCapitalMultiplier(for: productKind)))
                let capitalRange = max(1, Int(Double(requiredCapital) * (1 - error)))...max(1, Int(ceil(Double(requiredCapital) * (1 + error))))
                let competitorsInSegment = competitors.filter { competitor in
                    competitor.branches.contains { branch in
                        plot(id: branch.plotID)?.district == district
                            && branch.inventory.contains {
                                $0.category == category
                                    && $0.count > 0
                                    && marketProductMatches(actual: $0.marketProductKind, desired: productKind)
                            }
                    }
                }.map(\.name)
                let status: SegmentMarketStatus
                if demandRange.lowerBound > 0 && competitorInventory == 0 {
                    status = .blueOcean
                } else if trend > 1.05 {
                    status = .growing
                } else if competitorInventory > max(1, demandRange.upperBound) {
                    status = .crowded
                } else if recent.count >= 2, recent.suffix(2).last?.demand ?? 0 < recent.suffix(2).first?.demand ?? 0 {
                    status = .shrinking
                } else {
                    status = .balanced
                }
                let matchingInventory = store.inventory.filter {
                    $0.category == category && marketProductMatches(actual: marketProductKind(for: $0), desired: productKind)
                }.reduce(0) { $0 + $1.count }
                let policyFit = store.marketPolicy.priorityCategories.isEmpty || store.marketPolicy.priorityCategories.contains(category)
                let readiness = matchingInventory > 0 ? "対応在庫\(matchingInventory)台"
                    : policyFit ? "方針適合・商品化待ち" : "方針変更が必要"
                let synergy = policyFit ? 1.15 : 0.85
                let score = Double(max(0, unmetMid) * unitMargin) * synergy / Double(max(1, requiredCapital)) * 100
                let archetype = opportunityArchetype(for: key)
                reports.append(SegmentOpportunityReport(
                    key: key,
                    archetype: archetype.name,
                    capitalTier: archetype.tier,
                    fourWeekDemand: demandRange,
                    competingStores: competitorsInSegment,
                    competingInventory: inventoryRange,
                    unmetDemand: unmetRange,
                    estimatedUnitMargin: marginRange,
                    requiredWorkingCapital: capitalRange,
                    opportunityScore: score,
                    status: status,
                    trendMultiplier: trend,
                    trendSignal: trendSignal(for: productKind, storeID: storeID),
                    readiness: readiness
                ))
            }
        }
        return reports.sorted {
            if $0.status == .blueOcean && $1.status != .blueOcean { return true }
            if $1.status == .blueOcean && $0.status != .blueOcean { return false }
            return $0.opportunityScore > $1.opportunityScore
        }
    }

    private var marketOverviewSpecialtyKinds: [MarketProductKind] {
        [.camper, .workCargo, .outdoor, .collector, .sportTuned, .welfare, .mobileSales, .kitchenCar]
    }

    private func competitorTargetsSpecialty(
        _ competitor: Competitor,
        productKind: MarketProductKind,
        district: DistrictKind
    ) -> Bool {
        competitor.segmentTargetShare.contains { entry in
            entry.value > 0
                && entry.key.district == district
                && entry.key.productKind == productKind
        }
    }

    private func competitorBranchHandlesSpecialty(
        _ branch: CompetitorBranch,
        competitor: Competitor,
        productKind: MarketProductKind,
        district: DistrictKind
    ) -> Bool {
        branch.inventory.contains {
            $0.count > 0 && $0.marketProductKind == productKind
        }
            || branch.productizationQueue.contains {
                $0.count > 0 && $0.marketProductKind == productKind
            }
            || competitorTargetsSpecialty(
                competitor,
                productKind: productKind,
                district: district
            )
    }

    func districtSpecialtyReports(
        storeID: UUID,
        district: DistrictKind
    ) -> [DistrictSpecialtyReport] {
        let opportunities = segmentOpportunityReports(storeID: storeID, district: district)

        return marketOverviewSpecialtyKinds.map { productKind in
            let matchingOpportunities = opportunities.filter {
                $0.key.productKind == productKind
            }
            var branchCount = 0
            var competitorNames: Set<String> = []

            for competitor in competitors {
                let matchingBranches = competitor.branches.filter { branch in
                    plot(id: branch.plotID)?.district == district
                        && competitorBranchHandlesSpecialty(
                            branch,
                            competitor: competitor,
                            productKind: productKind,
                            district: district
                        )
                }
                if !matchingBranches.isEmpty {
                    branchCount += matchingBranches.count
                    competitorNames.insert(competitor.name)
                }
            }

            let demandLow = matchingOpportunities.reduce(0) {
                $0 + $1.fourWeekDemand.lowerBound
            }
            let demandHigh = matchingOpportunities.reduce(0) {
                $0 + $1.fourWeekDemand.upperBound
            }
            let inventoryLow = matchingOpportunities.reduce(0) {
                $0 + $1.competingInventory.lowerBound
            }
            let inventoryHigh = matchingOpportunities.reduce(0) {
                $0 + $1.competingInventory.upperBound
            }

            return DistrictSpecialtyReport(
                productKind: productKind,
                competitorBranchCount: branchCount,
                competitorNames: competitorNames.sorted(),
                fourWeekDemand: demandLow...demandHigh,
                competingInventory: inventoryLow...inventoryHigh
            )
        }
    }

    func districtSpecialtyBranchCount(in district: DistrictKind) -> Int {
        var branchIDs: Set<Int> = []
        for competitor in competitors {
            for branch in competitor.branches where plot(id: branch.plotID)?.district == district {
                let handlesSpecialty = marketOverviewSpecialtyKinds.contains { productKind in
                    competitorBranchHandlesSpecialty(
                        branch,
                        competitor: competitor,
                        productKind: productKind,
                        district: district
                    )
                }
                if handlesSpecialty {
                    branchIDs.insert(branch.plotID)
                }
            }
        }
        return branchIDs.count
    }

    func marketForecastRange(value: Int, storeID: UUID) -> ClosedRange<Int> {
        forecastRange(value: value, storeID: storeID, horizonWeeks: 1, seedSalt: 0)
    }

    private func forecastRange(value: Int, storeID: UUID, horizonWeeks: Int, seedSalt: Int) -> ClosedRange<Int> {
        let horizonPenalty = 1 + Double(max(0, horizonWeeks - 1)) * 0.08
        let error = min(0.42, marketForecastErrorRate(for: storeID) * horizonPenalty)
        let seed = turn * 401 + (stores.first(where: { $0.id == storeID })?.plotID ?? 0) + seedSalt
        let centerError = (transactionRoll(seed: seed) - 0.5) * error
        let center = Double(value) * (1 + centerError)
        let halfWidth = Double(value) * error / 2
        return max(0, Int((center - halfWidth).rounded()))...max(0, Int((center + halfWidth).rounded()))
    }

    func marketForecastHorizon(for storeID: UUID) -> Int {
        guard hasMarketResearcher(storeID: storeID),
              currentResearchReport(storeID: storeID, kind: .eventForecast) != nil else { return 1 }
        return marketResearchScore(for: storeID) >= 70 ? 3 : 2
    }

    func marketIntelligence(for storeID: UUID) -> MarketIntelligenceReport {
        let horizon = marketForecastHorizon(for: storeID)
        let projection = projectedMarketState(weeks: horizon)
        let error = marketForecastErrorRate(for: storeID)
        let gasoline = forecastRange(value: Int(projection.gasoline.rounded()), storeID: storeID, horizonWeeks: horizon, seedSalt: 17)
        let nikkei = forecastRange(value: Int(projection.nikkei.rounded()), storeID: storeID, horizonWeeks: horizon, seedSalt: 29)
        let demand = forecastRange(value: Int((projection.demand * 100).rounded()), storeID: storeID, horizonWeeks: horizon, seedSalt: 43)
        let event = upcomingEconomicEvent(within: horizon)
        let shortTerm: String
        if let event {
            if !hasMarketResearcher(storeID: storeID)
                || currentResearchReport(storeID: storeID, kind: .eventForecast) == nil {
                shortTerm = "市場変動の兆候あり。専門担当なら発生要因まで先読みできます"
            } else if marketResearchScore(for: storeID) >= 70 {
                shortTerm = "\(horizon)週以内：\(event.title)の可能性が高い"
            } else {
                shortTerm = event.cityEventKind == .fuelPrice
                    ? "2週以内：燃料相場を大きく動かす供給・需要イベントの兆候"
                    : "2週以内：景気を大きく動かすイベントの兆候"
            }
        } else {
            shortTerm = "\(horizon)週先まで大型イベントの兆候なし"
        }

        let gasDirection = projection.gasoline - gasolinePrice
        let nikkeiDirection = projection.nikkei - nikkeiAverage
        let demandDirection = projection.demand - marketDemandIndex
        let longTerm = "長期：燃料\(trendWord(gasDirection, threshold: 4))・日経\(trendWord(nikkeiDirection, threshold: 4_000))・需要\(trendWord(demandDirection, threshold: 0.04))"
        return MarketIntelligenceReport(
            horizonWeeks: horizon,
            accuracyPercent: Int(((1 - error) * 100).rounded()),
            gasolineRange: gasoline,
            nikkeiRange: nikkei,
            demandRange: demand,
            shortTermOutlook: shortTerm,
            longTermOutlook: longTerm,
            upcomingEvent: event
        )
    }

    func vehicleMarketForecast(for model: VehicleCatalogEntry, in district: DistrictKind, storeID: UUID) -> VehicleMarketForecast {
        let horizon = marketForecastHorizon(for: storeID)
        let projection = projectedMarketState(weeks: horizon)
        let currentRetail = catalogRetailPrice(for: model, in: district)
        let currentAuction = catalogWholesalePrice(for: model, in: district)
        let factor = projectedVehiclePriceFactor(powertrain: model.powertrain, projection: projection)
        let projectedRetail = max(1, Int((Double(currentRetail) * factor).rounded()))
        let projectedAuction = max(1, Int((Double(currentAuction) * (1 + (factor - 1) * 0.82)).rounded()))
        let stableSeed = model.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fff }
        return VehicleMarketForecast(
            horizonWeeks: horizon,
            retailPriceRange: forecastRange(value: projectedRetail, storeID: storeID, horizonWeeks: horizon, seedSalt: stableSeed),
            auctionPriceRange: forecastRange(value: projectedAuction, storeID: storeID, horizonWeeks: horizon, seedSalt: stableSeed + 97),
            directionPercent: Int(((factor - 1) * 100).rounded())
        )
    }

    // Before the first weekly close the reader can browse the opening market.
    // This preview neither advances time nor takes one of the twelve archive slots.
    func openingMarketPreview() -> MarketNewspaperIssue {
        makeMarketNewspaperIssue()
    }

    func makeMarketNewspaperIssue() -> MarketNewspaperIssue {
        let researchStore = stores.max {
            marketResearchScore(for: $0.id) < marketResearchScore(for: $1.id)
        }
        let researchStoreID = researchStore?.id
        var articles: [NewspaperArticle] = []

        let economyHeadline: String
        let economyBody: String
        let breakingEvent = activeEconomicEvents.first { $0.startedTurn == turn && $0.kind.isMajor }
        let featuredEvent = breakingEvent ?? activeEconomicEvents.first
        if let event = featuredEvent {
            economyHeadline = event.kind.title
            economyBody = "\(economicEventDetail(event.kind, durationWeeks: event.remainingWeeks))。\(powertrainMarketCommentary())"
        } else if marketDemandIndex < 0.92 || (economicHistory.last?.state.usedCarDemandIndex ?? marketDemandIndex) - (economicHistory.dropLast().last?.state.usedCarDemandIndex ?? marketDemandIndex) < -0.006 {
            economyHeadline = "消費者の慎重姿勢、中古車選びにも変化"
            economyBody = "景気の減速を受け、購入価格と維持費を重視する動きが広がっています。再生車や小型車への関心が強まる一方、高額車は販売期間が長くなる可能性があります。"
        } else if marketDemandIndex > 1.08 || (economicHistory.last?.state.usedCarDemandIndex ?? marketDemandIndex) - (economicHistory.dropLast().last?.state.usedCarDemandIndex ?? marketDemandIndex) > 0.006 {
            economyHeadline = "消費意欲が回復、高品質車へ追い風"
            economyBody = "景気の持ち直しを背景に、状態のよいSUVや高級車を検討する客が増えています。仕入価格も上向きやすいため、販売価格だけでなく在庫回転の見極めが重要になりそうです。"
        } else {
            economyHeadline = "中古車市場は落ち着いた商い"
            economyBody = "大きな景気変動は見られず、購入客は価格と用途を比較しながら慎重に車を選んでいます。\(powertrainMarketCommentary())"
        }
        articles.append(NewspaperArticle(section: "景気・燃料", headline: economyHeadline, body: economyBody, systemImage: featuredEvent?.kind.cityEventKind.icon ?? "chart.line.uptrend.xyaxis", isPositive: marketDemandIndex >= 1, researchKind: .marketCauseAnalysis))

        let localDistricts = Set(stores.compactMap { plot(id: $0.plotID)?.district })
        let priorHeadlines = Set(newspaperIssues.first?.articles.map(\.headline) ?? [])
        if let storeID = researchStoreID {
            let publicationTurn = turn
            // Prefer confirmed demand and fresh stories to the enum's declaration order.
            let signals = MarketProductKind.allCases.filter(\.isNiche).compactMap {
                trendSignal(for: $0, storeID: storeID)
            }.sorted { lhs, rhs in
                func rank(_ signal: TrendSignal) -> Int {
                    (signal.startRange.lowerBound <= publicationTurn ? 2 : 0) + (priorHeadlines.contains(signal.kind.name) ? 0 : 1)
                }
                return rank(lhs) > rank(rhs)
            }.prefix(4)
            for signal in signals {
                articles.append(NewspaperArticle(
                    section: "専門市場",
                    headline: signal.kind.name,
                    body: narrativeBody(for: signal),
                    systemImage: signal.startRange.lowerBound <= turn ? "flame.fill" : "newspaper.fill",
                    isPositive: true,
                    researchKind: .segmentSurvey
                ))
            }
        }

        for competitor in competitors {
            articles.append(competitorNewspaperArticle(competitor, researchStoreID: researchStoreID))
        }

        let currentEvents = cityEvents.filter { $0.turn == turn }
        let continuingEvents = cityEvents.filter { event in
            event.turn < turn && event.turn >= turn - 3
                && [.development, .priceWar, .fuelPrice, .economy, .competitorEntry, .competitorExit].contains(event.kind)
        }
        let localEvents = Set(currentEvents.filter { event in
            event.district.map(localDistricts.contains) ?? false
        }.map(\.id))
        let weeklyEvents = currentEvents.sorted { localEvents.contains($0.id) && !localEvents.contains($1.id) }
        let projects = plots.compactMap { $0.development?.title }
        var seenEventIDs: Set<UUID> = []
        for event in (weeklyEvents + continuingEvents).prefix(8) where seenEventIDs.insert(event.id).inserted {
            if event.kind == .priceWar && activePriceWars.contains(where: { $0.district == event.district }) { continue }
            if event.kind == .development && projects.contains(where: { event.title.hasPrefix($0) }) { continue }
            if event.title == featuredEvent?.kind.title { continue }
            articles.append(NewspaperArticle(
                id: event.id,
                section: "街の動き",
                headline: event.title,
                body: event.detail,
                systemImage: event.kind.icon,
                isPositive: event.isPositive,
                researchKind: [.fuelPrice, .economy].contains(event.kind) ? .marketCauseAnalysis : nil
            ))
        }

        // Large development projects and active price competition remain newsworthy
        // beyond the short city-event history window.
        for plot in plots where plot.development != nil {
            guard let project = plot.development else { continue }
            articles.append(NewspaperArticle(
                section: "街の動き",
                headline: project.title,
                body: "\(plot.district.name)で開発が続いています。完成まで約\(project.monthsRemaining)週間とみられ、人口は約\(project.populationBoost.formatted())人、周辺交通量は約\(Int((project.trafficBoost * 100).rounded()))％増える見込みです。店舗立地と車種需要への波及が注目されます。",
                systemImage: "building.2.crop.circle.fill",
                isPositive: true
            ))
        }
        for challenge in activePriceWars {
            let rival = competitorName(for: challenge.competitorID)
            let response = challenge.response.map { "発行時点で自社は「\($0.name)」を実施中です。" } ?? ""
            articles.append(NewspaperArticle(
                id: challenge.id,
                section: "街の動き",
                headline: "\(challenge.district.name)で価格競争が続く",
                body: "\(rival)の値下げ攻勢が続き、あと\(challenge.remainingWeeks(at: turn))週間ほど販売価格と来店動向への影響が見込まれます。\(response)",
                systemImage: "tag.fill",
                isPositive: false
            ))
        }

        let currentRecord = economicHistory.last
        let priorRecord = economicHistory.dropLast().last
        let gasChange = (currentRecord?.state.gasolinePrice ?? gasolinePrice)
            - (priorRecord?.state.gasolinePrice ?? gasolinePrice)
        let nikkeiChange = (currentRecord?.state.nikkeiAverage ?? nikkeiAverage)
            - (priorRecord?.state.nikkeiAverage ?? nikkeiAverage)
        let demandChange = (currentRecord?.state.usedCarDemandIndex ?? marketDemandIndex)
            - (priorRecord?.state.usedCarDemandIndex ?? marketDemandIndex)
        let landChange = (currentRecord?.cityLandPriceIndex ?? cityLandPriceIndex)
            - (priorRecord?.cityLandPriceIndex ?? cityLandPriceIndex)
        let facts = [
            NewspaperMarketFact(
                id: "nikkei", kind: .nikkei, label: "日経平均",
                value: "\(nikkeiAverageYen.formatted())円",
                direction: "前週 \(signedYen(nikkeiChange))",
                severity: metricSeverity(.nikkei),
                history: economicHistory.suffix(12).map { NewspaperMetricPoint(turn: $0.turn, value: $0.state.nikkeiAverage) }
            ),
            NewspaperMarketFact(
                id: "gas", kind: .gasoline, label: "ガソリン",
                value: "\(gasolinePricePerLiter)円/L",
                direction: "前週 \(signedYen(gasChange))/L",
                severity: metricSeverity(.gasoline),
                history: economicHistory.suffix(12).map { NewspaperMetricPoint(turn: $0.turn, value: $0.state.gasolinePrice) }
            ),
            NewspaperMarketFact(
                id: "demand", kind: .usedCarDemand, label: "中古車需要",
                value: "\(marketDemandPercentage)%",
                direction: String(format: "前週 %+.1fpt", demandChange * 100),
                severity: metricSeverity(.usedCarDemand),
                history: economicHistory.suffix(12).map { NewspaperMetricPoint(turn: $0.turn, value: $0.state.usedCarDemandIndex * 100) }
            ),
            NewspaperMarketFact(
                id: "land", kind: .cityLand, label: "市内地価",
                value: String(format: "%.1f", cityLandPriceIndex * 100),
                direction: String(format: "前週 %+.2fpt", landChange * 100),
                severity: metricSeverity(.cityLand),
                history: economicHistory.suffix(12).map { NewspaperMetricPoint(turn: $0.turn, value: $0.cityLandPriceIndex * 100) }
            )
        ]
        // Rank once at publication. Opening an old issue never consults today's
        // stores to reorder its stories or change its front page.
        var priority: [UUID: Int] = [:]
        let currentIDs = Set(currentEvents.map(\.id))
        let campaigns = Dictionary(uniqueKeysWithValues: activePriceWars.map { ($0.id, $0) })
        for story in articles {
            let score: Int
            if let challenge = campaigns[story.id] {
                score = localDistricts.contains(challenge.district) && challenge.response == nil ? 90 : 26
            } else if story.section == "景気・燃料" {
                score = breakingEvent != nil ? 120 : (featuredEvent != nil ? 65 : 35)
            } else if localEvents.contains(story.id) {
                score = 75
            } else if currentIDs.contains(story.id) {
                score = 50
            } else if story.section == "専門市場" {
                score = story.systemImage == "flame.fill" ? 68 : 43
            } else {
                score = story.section == "競合レポート" ? 12 : 28
            }
            priority[story.id] = score - (priorHeadlines.contains(story.headline) ? 14 : 0)
        }
        for fact in facts where fact.severity >= .notable {
            guard let latest = fact.history.last, let previous = fact.history.dropLast().last else { continue }
            let movement = latest.value > previous.value ? "上昇" : latest.value < previous.value ? "下落" : "横ばい"
            let icon: String
            let context: String
            switch fact.kind {
            case .gasoline:
                icon = "fuelpump.fill"
                context = powertrainMarketCommentary()
            case .cityLand:
                icon = "map.fill"
                context = "出店候補の土地代と賃料を比べ、開店後に残る仕入れ資金を確かめましょう。"
            case .usedCarDemand:
                icon = "person.3.fill"
                context = latest.value >= previous.value
                    ? "売れ筋の展示車が切れないよう、入荷予定も確認しておきましょう。"
                    : "長く残っている展示車から、価格と整備費のバランスを見直しましょう。"
            case .nikkei:
                icon = "chart.line.uptrend.xyaxis"
                context = "株価と中古車の売れ行きは同じ動きとは限りません。今週の来店数と需要も確認しましょう。"
            }
            let changeText = fact.direction.replacingOccurrences(of: "前週 ", with: "前週比")
            let marketLine = latest.value == previous.value ? "\(fact.label)は前週と同じ\(fact.value)です。" : "\(fact.label)は前週から\(movement)し、\(fact.value)となりました。"
            let article = NewspaperArticle(
                section: "景気・燃料", headline: "\(fact.label)は\(fact.value)　\(changeText)",
                body: context + marketLine,
                systemImage: icon, isPositive: fact.kind == .gasoline ? latest.value <= previous.value : latest.value >= previous.value,
                researchKind: .marketCauseAnalysis)
            let score = fact.severity == .emergency ? 130 : fact.severity == .major ? 100 : 56
            priority[article.id] = score
            articles.append(article)
        }
        var seen: Set<String> = []
        articles = articles.sorted { priority[$0.id, default: 0] > priority[$1.id, default: 0] }
            .filter { $0.section == "競合レポート" || seen.insert($0.section + "|" + $0.headline).inserted }
        let isBreaking = facts.contains { $0.severity >= .major } || breakingEvent != nil
        return MarketNewspaperIssue(
            id: UUID(), year: year, month: month, week: weekOfMonth, turn: turn,
            leadHeadline: articles.first?.headline ?? "今週の自動車市場",
            isBreaking: isBreaking,
            articles: articles,
            facts: facts
        )
    }

    private func metricSeverity(_ kind: EconomicMetricKind) -> EconomicSeverity {
        guard let current = economicHistory.last else { return .normal }
        let previous = economicHistory.dropLast().last
        switch kind {
        case .nikkei:
            let prior = previous?.state.nikkeiAverage ?? current.state.nikkeiAverage
            let rate = abs(current.state.nikkeiAverage - prior) / max(1, prior)
            if rate >= 0.10 { return .emergency }
            if rate >= 0.05 { return .major }
            if rate >= 0.02 { return .notable }
        case .gasoline:
            let change = abs(current.state.gasolinePrice - (previous?.state.gasolinePrice ?? current.state.gasolinePrice))
            if change >= 15 || current.state.gasolinePrice >= 200 { return .emergency }
            if change >= 8 || current.state.gasolinePrice >= 180 { return .major }
            if change >= 3 || current.state.gasolinePrice <= 120 { return .notable }
        case .usedCarDemand:
            let change = abs(current.state.usedCarDemandIndex - (previous?.state.usedCarDemandIndex ?? current.state.usedCarDemandIndex))
            if change >= 0.12 { return .emergency }
            if change >= 0.07 { return .major }
            if change >= 0.03 { return .notable }
        case .cityLand:
            let comparison = economicHistory.dropLast().suffix(4).first?.cityLandPriceIndex
                ?? previous?.cityLandPriceIndex
                ?? current.cityLandPriceIndex
            let rate = abs(current.cityLandPriceIndex - comparison) / max(0.01, comparison)
            if rate >= 0.06 { return .emergency }
            if rate >= 0.03 { return .major }
            if rate >= 0.01 { return .notable }
        }
        return .normal
    }

    private func powertrainDemandFactorForNewspaper(_ powertrain: VehiclePowertrain) -> String {
        let models = VehicleCatalog.available(through: turn).filter { $0.powertrain == powertrain && !$0.isRareClassic }
        guard !models.isEmpty else { return "流通なし" }
        let average = models.reduce(0.0) { $0 + powertrainDemandFactor(for: $1, in: .suburb) } / Double(models.count)
        return average >= 1.12 ? "人気上昇" : average <= 0.88 ? "弱含み" : "横ばい"
    }

    private func powertrainMarketCommentary() -> String {
        if gasolinePrice >= Self.gasolineBaseline + 15 {
            return "燃料高を受け、EVとハイブリッドを比較する客が増え、燃費のよくないガソリン車には逆風が吹いています。"
        }
        if gasolinePrice <= Self.gasolineBaseline - 15 {
            return "燃料価格が落ち着き、ガソリン車やディーゼル車にも選択肢を広げる客が戻っています。"
        }
        return "動力方式ではハイブリッドの安定感が支持され、EVは充電環境の整った地区を中心に選ばれています。"
    }

    private func narrativeBody(for signal: TrendSignal) -> String {
        let subject: String = switch signal.kind {
        case .collectorBoom: "旧車"
        case .campingBoom: "キャンピングカー"
        case .outdoorBoom: "アウトドア仕様車"
        case .motorsportBoom: "スポーツカー"
        case .mobileSalesDemand: "移動販売バン"
        case .kitchenCarBoom: "キッチンカー"
        case .welfareDemand: "福祉車両"
        case .logistics: "仕事用車両"
        case .valueRebuild: "再生中古車"
        case .luxuryBoom: "高級車"
        }
        if signal.startRange.lowerBound <= turn {
            return "\(signal.cause.sourceLabel)をきっかけに、\(subject)を探す客が増えています。専門性や完成品質を比較して店を選ぶ動きも強まっているようです。"
        }
        return "\(signal.cause.sourceLabel)の影響で、\(subject)への関心が高まり始めています。この動きが続けば、専門店を訪れる客がさらに増えるかもしれません。"
    }

    private func competitorNewspaperArticle(_ competitor: Competitor, researchStoreID: UUID?) -> NewspaperArticle {
        let inventory = competitor.branches.reduce(0) { $0 + $1.inventoryCount }
        let profit = competitor.branches.reduce(0) { $0 + $1.lastProfit }
        let priorities = Set(competitor.branches.flatMap { $0.marketPolicy.priorityCategories }).map(\.name).sorted().prefix(2).joined(separator: "と")
        let workforce = competitor.branches.reduce(0) { $0 + $1.workforce.totalStaff }
        let latestEvent = competitor.staffEvents.first?.summary
        let direction = profit > 80 ? "販売を伸ばしている" : profit < 0 ? "採算の立て直しを急いでいる" : "堅調な運営を続けている"
        let inventoryRange = competitorEstimateRange(value: inventory, storeID: researchStoreID, seed: competitor.name.count)
        let salesCapacity = competitor.branches.reduce(0) { $0 + $1.workforce.salesStaff }
        let salesLow = min(inventory, max(0, salesCapacity * 2))
        let salesHigh = min(inventory, max(salesLow, salesCapacity * 4))
        let accuracyText: String
        if let storeID = researchStoreID, hasMarketResearcher(storeID: storeID) {
            let purchases = recentCompetitorAuctionPurchases(competitorID: competitor.id, weeks: 8)
            let purchaseText = purchases.isEmpty ? "目立った会場仕入れは確認されていません" : "最近は\(purchases.prefix(2).map(\.vehicleName).joined(separator: "、"))などを仕入れています"
            let personnelText = latestEvent.map { "人員面では\($0)。" } ?? "人員は約\(workforce)人で大きな変化はありません。"
            accuracyText = "\(purchaseText)。\(personnelText)現在の在庫と営業体制なら、今後4週間で\(salesLow)〜\(salesHigh)台を販売する見通しです。"
        } else {
            accuracyText = "人員や個別の仕入車種は、追加調査が必要です。"
        }
        let voice = competitor.branches.map(\.reputationProfile).max(by: { $0.overall < $1.overall }).map { profile in
            if profile.priceScore < 60 { return "価格が高めという声が目立ちます" }
            if profile.vehicleScore >= 80 { return "車両品質への評価が高まっています" }
            if profile.serviceScore < 60 { return "接客や納車後対応への不満が見られます" }
            return "価格と品質の釣り合いはおおむね好評です"
        } ?? "評判はおおむね安定しています"
        return NewspaperArticle(
            section: "競合レポート",
            headline: "\(competitor.name)、\(direction)",
            body: "推定在庫は\(inventoryRange.lowerBound)〜\(inventoryRange.upperBound)台。\(priorities.isEmpty ? competitor.strategy : priorities + "を軸にした品ぞろえ")が特徴です。\(accuracyText) 顧客からは、\(voice)。",
            systemImage: "building.2.fill",
            isPositive: profit >= 0,
            researchKind: .competitorAnalysis
        )
    }

    func auctionMarketForecast(for listing: AuctionListing, storeID: UUID) -> ClosedRange<Int> {
        let horizon = marketForecastHorizon(for: storeID)
        let projection = projectedMarketState(weeks: horizon)
        let powertrain = VehicleCatalog.entry(id: listing.modelID)?.powertrain ?? .gasoline
        let factor = projectedVehiclePriceFactor(powertrain: powertrain, projection: projection)
        let projected = max(1, Int((Double(listing.marketPrice) * (1 + (factor - 1) * 0.82)).rounded()))
        return forecastRange(value: projected, storeID: storeID, horizonWeeks: horizon, seedSalt: listing.modelYear + listing.mileage / 1_000)
    }

    func marketResearcherName(for storeID: UUID) -> String {
        guard let employee = stores.first(where: { $0.id == storeID })?.employees
            .filter({ $0.assignment == .research })
            .max(by: { $0.researchSkill < $1.researchSkill }) else { return "オーナー調査" }
        return employee.name
    }

    func signedYen(_ value: Double) -> String {
        let amount = Int(value.rounded())
        return String(format: "%+d円", amount)
    }

    @discardableResult
    func enqueueResearchWork(
        storeID: UUID,
        kind: ResearchWorkKind,
        targetName: String? = nil,
        priority: Int = 0,
        repeats: Bool = false
    ) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              stores[storeIndex].employees.contains(where: { $0.assignment == .research }),
              !stores[storeIndex].researchWorkOrders.contains(where: {
                  $0.kind == kind && $0.targetName == targetName
              }) else { return false }
        stores[storeIndex].researchWorkOrders.append(ResearchWorkOrder(
            kind: kind,
            targetName: targetName,
            priority: priority,
            createdTurn: turn,
            repeats: repeats
        ))
        save()
        return true
    }

    func cancelResearchWork(storeID: UUID, orderID: UUID) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        stores[storeIndex].researchWorkOrders.removeAll { $0.id == orderID }
        save()
    }

    func setResearchWorkPriority(storeID: UUID, orderID: UUID, priority: Int) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let orderIndex = stores[storeIndex].researchWorkOrders.firstIndex(where: { $0.id == orderID }) else { return }
        stores[storeIndex].researchWorkOrders[orderIndex].priority = min(100, max(-100, priority))
        save()
    }

    func currentResearchReport(
        storeID: UUID,
        kind: ResearchWorkKind,
        targetName: String? = nil
    ) -> ResearchReportRecord? {
        stores.first(where: { $0.id == storeID })?.researchReports
            .filter {
                $0.kind == kind && $0.targetName == targetName
                    && $0.completedTurn <= turn && $0.expiresTurn >= turn
            }
            .max { $0.completedTurn < $1.completedTurn }
    }

    func companyResearchReport(
        kind: ResearchWorkKind,
        targetName: String? = nil
    ) -> ResearchReportRecord? {
        stores.flatMap(\.researchReports)
            .filter {
                $0.kind == kind && $0.targetName == targetName
                    && $0.completedTurn <= turn && $0.expiresTurn >= turn
            }
            .max {
                $0.accuracyPercent == $1.accuracyPercent
                    ? $0.completedTurn < $1.completedTurn
                    : $0.accuracyPercent < $1.accuracyPercent
            }
    }

    func researchCapableStores() -> [Store] {
        stores.filter { $0.employees.contains(where: { $0.assignment == .research }) }
            .sorted {
                let lhsQueue = $0.researchWorkOrders.reduce(0) { $0 + $1.remainingEffort }
                let rhsQueue = $1.researchWorkOrders.reduce(0) { $0 + $1.remainingEffort }
                return lhsQueue == rhsQueue
                    ? marketResearchScore(for: $0.id) > marketResearchScore(for: $1.id)
                    : lhsQueue < rhsQueue
            }
    }

    func researchSummary(
        kind: ResearchWorkKind,
        targetName: String?,
        storeID: UUID
    ) -> String {
        switch kind {
        case .storeAnalysis:
            guard let store = stores.first(where: { $0.id == storeID }) else { return "店舗データを取得できませんでした" }
            if store.inventoryCount > store.type.capacity * 7 / 10 { return "在庫使用率が70%を超え、在庫資金への感応度が高い状態" }
            if store.lastProfit < 0 { return "直近営業損益は赤字。粗利、広告費、固定費の寄与を分解" }
            return "在庫・粗利・来店対応は概ね均衡した状態"
        case .marketCauseAnalysis:
            return "燃料・景気・地域需要の変化が現在の相場へ与える影響を整理"
        case .competitorAnalysis:
            return "\(targetName ?? "指定競合")の在庫、仕入経路、価格方針を分析"
        case .eventForecast:
            let horizon = marketResearchScore(for: storeID) >= 70 ? 3 : 2
            if let event = scheduledEconomicEvents.first(where: {
                $0.signalStartTurn <= turn && $0.startTurn > turn && $0.startTurn <= turn + horizon
            }) {
                return "\(horizon)週以内：\(event.kind.title)の発生可能性を検出"
            }
            return "\(horizon)週先まで大型イベントの兆候なし"
        case .segmentSurvey:
            return "\(targetName ?? "指定市場")の需要、競合在庫、想定粗利を調査"
        case .advertisingAnalysis:
            return "広告費に対する販売客・買取客双方の来店効果を分析"
        }
    }

    func researchPayload(
        kind: ResearchWorkKind,
        targetName: String?,
        storeID: UUID,
        accuracy: Int
    ) -> ResearchReportPayload {
        let uncertainty = max(2, (100 - accuracy) / 3)
        switch kind {
        case .storeAnalysis:
            guard let store = stores.first(where: { $0.id == storeID }) else {
                return .storeExposure(lines: ["店舗データを取得できませんでした"])
            }
            let debtExposure = Int((effectiveAnnualBorrowingRatePercent * Double(debt) / 100).rounded())
            let rent = store.leaseContracts.reduce(0) { $0 + $1.monthlyRent }
            return .storeExposure(lines: [
                "実体景気感応度：\(store.marketPolicy.priorityCategories.contains(where: { [.sedan, .suv, .sports].contains($0) }) ? "高い" : "中程度")",
                "現在の年換算金利負担：約\(debtExposure.currency)",
                "契約賃料：\(rent.currency)/月・次回更新まで\(store.leaseContracts.map { max(0, $0.nextReviewTurn - turn) }.min() ?? 0)週",
                String(format: "店舗費指数 %.0f%%", economicCostMultipliers.storeOverhead * 100)
            ])
        case .marketCauseAnalysis:
            var findings = activeEconomicEvents.prefix(3).map { event in
                ResearchDriverFinding(
                    name: event.kind.title,
                    direction: event.kind.isPositive ? "押し上げ" : "押し下げ",
                    contributionRange: max(1, Int(event.severity * 8) - uncertainty)...Int(event.severity * 8) + uncertainty
                )
            }
            if findings.isEmpty {
                let regimeDirection = economicState.realActivityIndex >= 1 ? "押し上げ" : "押し下げ"
                findings = [ResearchDriverFinding(
                    name: "基調的な景気循環",
                    direction: regimeDirection,
                    contributionRange: max(1, Int(abs(economicState.realActivityIndex - 1) * 100) - uncertainty)...max(2, Int(abs(economicState.realActivityIndex - 1) * 100) + uncertainty)
                )]
            }
            if abs(economicState.gasolinePrice - 155) >= 20, findings.count < 3 {
                findings.append(ResearchDriverFinding(
                    name: "燃料負担",
                    direction: economicState.gasolinePrice > 155 ? "押し下げ" : "押し上げ",
                    contributionRange: max(1, Int(abs(economicState.gasolinePrice - 155) / 5) - uncertainty)...Int(abs(economicState.gasolinePrice - 155) / 5) + uncertainty
                ))
            }
            return .marketCauses(Array(findings.prefix(3)))
        case .competitorAnalysis:
            return .competitor(lines: [
                "対象：\(targetName ?? "指定競合")",
                String(format: "需要環境 %.0f%%・信用環境 %.0f%%", marketDemandIndex * 100, economicState.creditAvailabilityIndex * 100)
            ])
        case .eventForecast:
            let signals = scheduledEconomicEvents.filter {
                $0.signalStartTurn <= turn && $0.startTurn > turn && $0.startTurn <= turn + 10
            }.prefix(2)
            let findings = signals.map { event -> ResearchForecastFinding in
                let timingError = max(1, uncertainty / 4)
                let probabilityCenter = min(95, max(40, accuracy - max(0, event.startTurn - turn) * 3))
                return ResearchForecastFinding(
                    eventName: event.kind.title,
                    startTurnRange: max(turn + 1, event.startTurn - timingError)...event.startTurn + timingError,
                    probabilityRange: max(20, probabilityCenter - uncertainty)...min(98, probabilityCenter + uncertainty),
                    affectedIndicators: forecastAffectedIndicators(event.kind)
                )
            }
            return .eventForecast(Array(findings))
        case .segmentSurvey:
            let subject = targetName ?? "市内中古車市場"
            let demand = Int((marketDemandIndex * 100).rounded())
            let price = Int(((economicState.costPressureIndex - 1) * 35 + (marketDemandIndex - 1) * 25).rounded())
            let supply = Int(((economicState.realActivityIndex - 1) * 20 - (marketDemandIndex - 1) * 15).rounded())
            return .segmentSurvey([ResearchSegmentFinding(
                subject: subject,
                demandRange: max(40, demand - uncertainty)...min(160, demand + uncertainty),
                priceChangeRange: price - uncertainty...price + uncertainty,
                supplyChangeRange: supply - uncertainty...supply + uncertainty
            )])
        case .advertisingAnalysis:
            return .advertising(lines: [
                String(format: "広告費指数 %.0f%%", economicCostMultipliers.advertising * 100),
                String(format: "同額予算の実効到達率 %.0f%%", 100 / economicCostMultipliers.advertising)
            ])
        }
    }

    private func forecastAffectedIndicators(_ kind: EconomicEventKind) -> [String] {
        switch kind {
        case .geopoliticalOilCrisis, .logisticsDisruption: ["ガソリン", "費用", "中古車需要"]
        case .housingCreditCrisis, .monetaryTightening, .monetaryEasing: ["信用", "金利", "地価", "中古車需要"]
        case .newCarSupplyShortage, .exportDemandSurge: ["中古車需要", "供給", "相場"]
        case .regionalFactoryInvestment: ["法人需要", "地域地価"]
        default: ["日経平均", "実体景気", "中古車需要"]
        }
    }

    private func hasFourWeekNicheDemandFloor(
        productKind: MarketProductKind,
        district: DistrictKind
    ) -> Bool {
        switch productKind {
        case .repaired:
            true
        case .workCargo:
            [.industrial, .highway].contains(district)
        case .outdoor:
            [.suburb, .highway].contains(district)
        case .welfare:
            true
        case .mobileSales, .kitchenCar:
            [.downtown, .station, .industrial, .highway].contains(district)
        case .sportTuned:
            [.downtown, .emerging, .highway].contains(district)
        case .standard, .refurbished, .camper, .collector:
            false
        }
    }
}
