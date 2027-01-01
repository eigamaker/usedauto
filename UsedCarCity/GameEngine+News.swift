import Foundation

extension GameEngine {
    /// 競合の数字は外から見た推定なので、幅を持たせて見せる。
    func competitorEstimateRange(value: Int, seed: Int = 0) -> ClosedRange<Int> {
        let error = GameTuning.MarketInformation.errorRate
        let offset = (transactionRoll(seed: turn * 613 + seed) - 0.5) * error
        let center = Double(value) * (1 + offset)
        return max(0, Int((center * (1 - error)).rounded()))...max(0, Int((center * (1 + error)).rounded()))
    }

    /// 店のある地区で起きている流行と、近いうちに始まる流行の兆し。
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
        let matchingActive = segmentTrends.first {
            appliesToStore($0) && $0.startTurn <= turn && $0.endTurn > turn
        }
        if let matchingActive {
            return TrendSignal(
                id: matchingActive.id.uuidString,
                kind: matchingActive.kind,
                startRange: matchingActive.startTurn...matchingActive.startTurn,
                cause: matchingActive.cause
            )
        }
        guard let upcoming = segmentTrends.first(where: {
            appliesToStore($0) && $0.startTurn > turn
                && $0.startTurn <= turn + GameTuning.MarketInformation.trendSignalWeeks
        }) else { return nil }
        let uncertainty = GameTuning.MarketInformation.trendStartUncertaintyWeeks
        return TrendSignal(
            id: upcoming.id.uuidString,
            kind: upcoming.kind,
            startRange: max(turn + 1, upcoming.startTurn - uncertainty)...upcoming.startTurn + uncertainty,
            cause: upcoming.cause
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
        let error = GameTuning.MarketInformation.errorRate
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
                let inventoryRange = competitorEstimateRange(value: competitorInventory, seed: key.id.count)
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
        let error = GameTuning.MarketInformation.errorRate
        let seed = turn * 401 + (stores.first(where: { $0.id == storeID })?.plotID ?? 0)
        let centerError = (transactionRoll(seed: seed) - 0.5) * error
        let center = Double(value) * (1 + centerError)
        let halfWidth = Double(value) * error / 2
        return max(0, Int((center - halfWidth).rounded()))...max(0, Int((center + halfWidth).rounded()))
    }

    // Before the first weekly close the reader can browse the opening market.
    // This preview neither advances time nor takes one of the twelve archive slots.
    func openingMarketPreview() -> MarketNewspaperIssue {
        makeMarketNewspaperIssue()
    }

    func makeMarketNewspaperIssue() -> MarketNewspaperIssue {
        var articles: [NewspaperArticle] = []

        let economyHeadline: String
        let economyBody: String
        let breakingEvent = activeEconomicEvents.first { $0.startedTurn == turn && $0.kind.isMajor }
        let featuredEvent = breakingEvent ?? activeEconomicEvents.first
        if let event = featuredEvent {
            economyHeadline = event.kind.title
            economyBody = "\(economicEventDetail(event.kind))。\(powertrainMarketCommentary())"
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
        articles.append(NewspaperArticle(section: "景気・燃料", headline: economyHeadline, body: economyBody, systemImage: featuredEvent?.kind.cityEventKind.icon ?? "chart.line.uptrend.xyaxis", isPositive: marketDemandIndex >= 1))

        for signal in economicSignals {
            articles.append(NewspaperArticle(
                section: "景気・燃料", headline: signal.headline, body: signal.body,
                systemImage: "questionmark.bubble.fill", isPositive: signal.isPositive
            ))
        }

        let localDistricts = Set(stores.compactMap { plot(id: $0.plotID)?.district })
        let priorHeadlines = Set(newspaperIssues.first?.articles.map(\.headline) ?? [])
        if let storeID = stores.first?.id {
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
                    isPositive: true
                ))
            }
        }

        for competitor in competitors {
            articles.append(competitorNewspaperArticle(competitor))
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
                isPositive: event.isPositive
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
            } else if story.systemImage == "questionmark.bubble.fill" {
                score = 58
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
            let changeText = fact.direction.replacingOccurrences(of: "前週 ", with: "前週比").replacingOccurrences(of: "-", with: "−")
            let marketLine = latest.value == previous.value ? "\(fact.label)は前週と同じ\(fact.value)です。" : "\(fact.label)は前週から\(movement)し、\(fact.value)となりました。"
            let article = NewspaperArticle(
                section: "景気・燃料", headline: "\(fact.label)は\(fact.value)、\(changeText)",
                body: context + marketLine,
                systemImage: icon, isPositive: fact.kind == .gasoline ? latest.value <= previous.value : latest.value >= previous.value)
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

    private func competitorNewspaperArticle(_ competitor: Competitor) -> NewspaperArticle {
        let inventory = competitor.branches.reduce(0) { $0 + $1.inventoryCount }
        let profit = competitor.branches.reduce(0) { $0 + $1.lastProfit }
        let priorities = Set(competitor.branches.flatMap { $0.marketPolicy.priorityCategories }).map(\.name).sorted().prefix(2).joined(separator: "と")
        let workforce = competitor.branches.reduce(0) { $0 + $1.workforce.totalStaff }
        let latestEvent = competitor.staffEvents.first?.summary
        let direction = profit > 80 ? "販売を伸ばしている" : profit < 0 ? "採算の立て直しを急いでいる" : "堅調な運営を続けている"
        let inventoryRange = competitorEstimateRange(value: inventory, seed: competitor.name.count)
        let salesCapacity = competitor.branches.reduce(0) { $0 + $1.workforce.salesStaff }
        let salesLow = min(inventory, max(0, salesCapacity * 2))
        let salesHigh = min(inventory, max(salesLow, salesCapacity * 4))
        let purchases = recentCompetitorAuctionPurchases(competitorID: competitor.id, weeks: 8)
        let purchaseText = purchases.isEmpty ? "目立った会場仕入れは確認されていません" : "最近は\(purchases.prefix(2).map(\.vehicleName).joined(separator: "、"))などを仕入れています"
        let personnelText = latestEvent.map { "人員面では\($0)。" } ?? "人員は約\(workforce)人で大きな変化はありません。"
        let operationsText = "\(purchaseText)。\(personnelText)現在の在庫と営業体制なら、今後4週間で\(salesLow)〜\(salesHigh)台を販売する見通しです。"
        let voice = competitor.branches.map(\.reputationProfile).max(by: { $0.overall < $1.overall }).map { profile in
            if profile.priceScore < 60 { return "価格が高めという声が目立ちます" }
            if profile.vehicleScore >= 80 { return "車両品質への評価が高まっています" }
            if profile.serviceScore < 60 { return "接客や納車後対応への不満が見られます" }
            return "価格と品質の釣り合いはおおむね好評です"
        } ?? "口コミはおおむね安定しています"
        return NewspaperArticle(
            section: "競合レポート",
            headline: "\(competitor.name)、\(direction)",
            body: "推定在庫は\(inventoryRange.lowerBound)〜\(inventoryRange.upperBound)台。\(priorities.isEmpty ? competitor.strategy : priorities + "を軸にした品ぞろえ")が特徴です。\(operationsText) 顧客からは、\(voice)。",
            systemImage: "building.2.fill",
            isPositive: profit >= 0
        )
    }

    func signedYen(_ value: Double) -> String {
        let amount = Int(value.rounded())
        return "\(amount.formatted(.number.sign(strategy: .always())))円"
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
