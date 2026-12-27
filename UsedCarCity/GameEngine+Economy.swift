import Foundation

extension GameEngine {
    func makeEconomicEventSchedule() -> [ScheduledEconomicEvent] {
        let majorKinds: [EconomicEventKind] = [
            .globalEquityCrash, .housingCreditCrisis, .broadEconomicBoom,
            .aiInvestmentBoom, .aiValuationCorrection, .geopoliticalOilCrisis
        ]
        let mediumKinds: [EconomicEventKind] = [
            .newCarSupplyShortage, .exportDemandSurge, .monetaryTightening,
            .monetaryEasing, .logisticsDisruption, .regionalFactoryInvestment
        ]
        let majorCount = 3 + Int(transactionRoll(seed: simulationSeed &+ 701_003) * 3)
        let mediumCount = 8 + Int(transactionRoll(seed: simulationSeed &+ 701_009) * 5)
        var result: [ScheduledEconomicEvent] = []
        var majorStarts: [Int] = []

        for index in 0..<majorCount {
            let slotStart = 24 + index * (432 / majorCount)
            let slotWidth = max(24, 432 / majorCount)
            var start = slotStart + Int(transactionRoll(seed: simulationSeed &+ 701_101 + index * 37) * Double(slotWidth))
            start = min(maxTurns - 24, max(24, start))
            if let prior = majorStarts.last, start - prior < 48 {
                start = min(maxTurns - 24, prior + 48)
            }
            majorStarts.append(start)
            let kindIndex = min(
                majorKinds.count - 1,
                Int(transactionRoll(seed: simulationSeed &+ 701_201 + index * 41) * Double(majorKinds.count))
            )
            let kind = majorKinds[kindIndex]
            let duration = eventDuration(kind, seed: 701_301 + index * 43)
            let signalWeeks = eventSignalWeeks(kind, seed: 701_401 + index * 47)
            result.append(ScheduledEconomicEvent(
                id: deterministicEmployeeID(seed: simulationSeed &+ 900_000 + index),
                kind: kind,
                startTurn: start,
                durationWeeks: duration,
                signalStartTurn: max(0, start - signalWeeks),
                severity: 0.85 + transactionRoll(seed: simulationSeed &+ 701_501 + index * 53) * 0.30
            ))
        }

        for index in 0..<mediumCount {
            let rawStart = 8 + Int(transactionRoll(seed: simulationSeed &+ 702_101 + index * 59) * Double(maxTurns - 16))
            var start = rawStart
            while result.contains(where: { $0.startTurn == start }) {
                start = min(maxTurns - 4, start + 1)
            }
            let kindIndex = min(
                mediumKinds.count - 1,
                Int(transactionRoll(seed: simulationSeed &+ 702_201 + index * 61) * Double(mediumKinds.count))
            )
            let kind = mediumKinds[kindIndex]
            let duration = eventDuration(kind, seed: 702_301 + index * 67)
            for _ in 0..<120 where result.contains(where: { existing in
                let overlaps = start < existing.startTurn + existing.durationWeeks
                    && existing.startTurn < start + duration
                return overlaps && economicEventsConflict(kind, existing.kind)
            }) {
                let next = min(maxTurns - duration, start + 4)
                guard next != start else { break }
                start = next
            }
            result.append(ScheduledEconomicEvent(
                id: deterministicEmployeeID(seed: simulationSeed &+ 910_000 + index),
                kind: kind,
                startTurn: start,
                durationWeeks: duration,
                signalStartTurn: max(0, start - eventSignalWeeks(kind, seed: 702_401 + index * 71)),
                severity: 0.70 + transactionRoll(seed: simulationSeed &+ 702_501 + index * 73) * 0.35
            ))
        }
        return result.sorted { $0.startTurn < $1.startTurn }
    }

    private func economicEventsConflict(_ lhs: EconomicEventKind, _ rhs: EconomicEventKind) -> Bool {
        let pair = Set([lhs, rhs])
        return pair == Set([.broadEconomicBoom, .housingCreditCrisis])
            || pair == Set([.broadEconomicBoom, .globalEquityCrash])
            || pair == Set([.aiInvestmentBoom, .aiValuationCorrection])
            || pair == Set([.monetaryTightening, .monetaryEasing])
    }

    private func eventDuration(_ kind: EconomicEventKind, seed: Int) -> Int {
        let range = kind.durationWeeks
        return range.lowerBound + Int(
            transactionRoll(seed: simulationSeed &+ seed)
                * Double(range.upperBound - range.lowerBound + 1)
        )
    }

    private func eventSignalWeeks(_ kind: EconomicEventKind, seed: Int) -> Int {
        let range = kind.signalWeeks
        return range.lowerBound + Int(
            transactionRoll(seed: simulationSeed &+ seed)
                * Double(range.upperBound - range.lowerBound + 1)
        )
    }

    func weeklyMarketShock(seed: Int) -> Double {
        let roll = marketRoll(seed: seed)
        if roll < 0.06 { return 0.32 }
        if roll < 0.18 { return 0.55 }
        if roll > 0.92 { return 1.45 }
        return 0.62 + roll * 0.80
    }

    func updateMarketConditions(notes: inout [String]) {
        let previousGasoline = gasolinePrice
        let previousNikkei = nikkeiAverage
        let previousDemand = marketDemandIndex
        let resolvingTurn = turn + 1
        activateEconomicEvents(at: resolvingTurn, notes: &notes)
        economicState = nextEconomicState(
            from: economicState,
            at: resolvingTurn,
            activeEvents: activeEconomicEvents
        )
        gasolinePrice = economicState.gasolinePrice
        nikkeiAverage = economicState.nikkeiAverage
        marketDemandIndex = economicState.usedCarDemandIndex
        let nikkeiReturn = previousNikkei > 0 ? (nikkeiAverage - previousNikkei) / previousNikkei : 0
        classicMarketIndex = min(
            4.0,
            max(0.85, classicMarketIndex * Self.classicMarketChangeFactor(forNikkeiReturn: nikkeiReturn))
        )

        let gasolineChange = gasolinePrice - previousGasoline
        let nikkeiChange = nikkeiAverage - previousNikkei
        let demandChange = marketDemandIndex - previousDemand
        if abs(gasolineChange) >= 3 {
            notes.append("ガソリン価格が前週から\(signedYen(gasolineChange))/L動き、\(gasolinePricePerLiter)円/Lになりました")
        }
        if abs(nikkeiChange / max(1, previousNikkei)) >= 0.02 {
            notes.append("日経平均が前週から\(signedYen(nikkeiChange))動き、\(nikkeiAverageYen.formatted())円になりました")
        }
        if abs(demandChange) >= 0.03 {
            notes.append("中古車需要は前週比\(String(format: "%+.0f", demandChange * 100))ポイント、現在\(marketDemandPercentage)%です")
        }

        let strongestSeverity = economicSeverity(
            gasolineChange: gasolineChange,
            nikkeiChange: nikkeiChange,
            previousNikkei: previousNikkei,
            demandChange: demandChange
        )
        economicHistory.append(EconomicWeekRecord(
            turn: resolvingTurn,
            state: economicState,
            cityLandPriceIndex: cityLandPriceIndex,
            strongestSeverity: strongestSeverity,
            activeEventIDs: activeEconomicEvents.map(\.id)
        ))
        economicHistory = Array(economicHistory.suffix(52))
        activeEconomicEvents = activeEconomicEvents.compactMap { event in
            var updated = event
            updated.elapsedWeeks += 1
            return updated.elapsedWeeks < updated.durationWeeks ? updated : nil
        }

        if turn.isMultiple(of: 12), activeEconomicEvents.isEmpty {
            let direction = gasolineChange >= 0 ? "上昇" : "下落"
            let detail = "ガソリン\(gasolinePricePerLiter)円/L・日経平均\(nikkeiAverageYen.formatted())円・中古車需要\(marketDemandPercentage)%"
            recordCityEvent(CityEvent(turn: turn + 1, kind: .fuelPrice, title: "市場トレンド：燃料価格が\(direction)", detail: detail, isPositive: gasolinePrice <= Self.gasolineBaseline))
        }
    }

    private struct EconomicImpact {
        var realActivity = 0.0
        var confidence = 0.0
        var credit = 0.0
        var costPressure = 0.0
        var interestRate = 0.0
        var gasoline = 0.0
        var nikkei = 0.0
    }

    private func activateEconomicEvents(at resolvingTurn: Int, notes: inout [String]) {
        let starting = scheduledEconomicEvents.filter { $0.startTurn == resolvingTurn }
        for event in starting where !activeEconomicEvents.contains(where: { $0.id == event.id }) {
            let active = ActiveEconomicEvent(
                id: event.id,
                kind: event.kind,
                startedTurn: resolvingTurn,
                durationWeeks: event.durationWeeks,
                elapsedWeeks: 0,
                severity: event.severity
            )
            activeEconomicEvents.append(active)
            notes.append("経済イベント：\(event.kind.title)")
            recordCityEvent(CityEvent(
                turn: resolvingTurn,
                kind: event.kind.cityEventKind,
                title: event.kind.title,
                detail: economicEventDetail(event.kind, durationWeeks: event.durationWeeks),
                isPositive: event.kind.isPositive
            ))
        }
    }

    func economicEventDetail(_ kind: EconomicEventKind, durationWeeks: Int) -> String {
        let effect: String = switch kind {
        case .globalEquityCrash: "株価と消費者心理が急落します。信用市場へ波及しなければ、実体経済への影響は比較的短期に留まります"
        case .housingCreditCrisis: "信用収縮が企業活動、家計、自動車需要、地価へ段階的に波及します"
        case .broadEconomicBoom: "企業活動と家計需要が伸び、遅れて物価、金利、地価、人件費も上向きます"
        case .aiInvestmentBoom: "株価と法人投資が先行し、工業地・都心部へ強く波及しますが、家計への恩恵は限定的です"
        case .aiValuationCorrection: "先行して上昇した株価と投資計画が調整され、法人需要が弱まります"
        case .geopoliticalOilCrisis: "燃料と物流費が上昇し、家計余力と総需要には下押し圧力がかかります"
        case .newCarSupplyShortage: "若年中古車の供給が減り、中古車価格と需要が上向きます"
        case .exportDemandSurge: "輸出向け需要が国内の中古車供給を引き締めます"
        case .monetaryTightening: "金利上昇と信用条件の厳格化が借入と地価を抑えます"
        case .monetaryEasing: "借入条件が緩み、企業活動と地価を下支えします"
        case .logisticsDisruption: "陸送費と仕入れ日数が増加し、流通在庫が不足します"
        case .regionalFactoryInvestment: "法人需要、人口流入、周辺交通量と地価が段階的に上向きます"
        }
        return "\(effect)。影響は約\(durationWeeks)週間続く見込みです"
    }

    private func nextEconomicState(
        from current: EconomicState,
        at projectedTurn: Int,
        activeEvents: [ActiveEconomicEvent]
    ) -> EconomicState {
        let regimeWindow = projectedTurn / 32
        let regimeRoll = transactionRoll(seed: simulationSeed &+ regimeWindow * 810_013)
        let regime = (regimeRoll - 0.5) * 0.28
        var impact = EconomicImpact()
        for event in activeEvents {
            let eventImpact = economicImpact(for: event)
            impact.realActivity += eventImpact.realActivity
            impact.confidence += eventImpact.confidence
            impact.credit += eventImpact.credit
            impact.costPressure += eventImpact.costPressure
            impact.interestRate += eventImpact.interestRate
            impact.gasoline += eventImpact.gasoline
            impact.nikkei += eventImpact.nikkei
        }

        let gasolineTarget = 155 + impact.gasoline + regime * 18
        let fuelBurdenAtTarget = min(1.5, max(-0.8, (gasolineTarget - 155) / 45))
        let realTarget = 1 + regime * 0.72 + impact.realActivity - max(0, fuelBurdenAtTarget) * 0.08
        let confidenceTarget = 1 + regime * 0.85 + impact.confidence - max(0, fuelBurdenAtTarget) * 0.07
        let creditTarget = 1 + regime * 0.42 + impact.credit
        let costTarget = 1 + max(0, regime) * 0.22 + impact.costPressure + max(0, fuelBurdenAtTarget) * 0.13
        let rateTarget = 1 + max(0, costTarget - 1) * 9 + impact.interestRate
        let nikkeiTarget = 60_000 + regime * 105_000 + impact.nikkei

        var next = current
        next.realActivityIndex += (realTarget - current.realActivityIndex) * 0.08
        next.consumerConfidenceIndex += (confidenceTarget - current.consumerConfidenceIndex) * 0.25
        next.creditAvailabilityIndex += (creditTarget - current.creditAvailabilityIndex) * 0.15
        next.costPressureIndex += (costTarget - current.costPressureIndex) * 0.10
        next.baseInterestRatePercent += (rateTarget - current.baseInterestRatePercent) * 0.15
        next.gasolinePrice += (gasolineTarget - current.gasolinePrice) * 0.35
        next.nikkeiAverage += (nikkeiTarget - current.nikkeiAverage) * 0.40

        if activeEvents.contains(where: { $0.kind == .globalEquityCrash && $0.elapsedWeeks == 0 }) {
            next.nikkeiAverage *= 0.84
        }
        let fuelBurden = min(1.5, max(-0.8, (next.gasolinePrice - 155) / 45))
        let householdPower = min(1.35, max(0.65,
            1
                + (next.realActivityIndex - 1) * 0.45
                + (next.consumerConfidenceIndex - 1) * 0.25
                - (next.costPressureIndex - 1) * 0.25
                - fuelBurden * 0.15
        ))
        let demandTarget = min(1.45, max(0.60,
            1
                + (next.realActivityIndex - 1) * 0.35
                + (next.consumerConfidenceIndex - 1) * 0.30
                + (householdPower - 1) * 0.20
                + (next.creditAvailabilityIndex - 1) * 0.15
        ))
        next.usedCarDemandIndex += (demandTarget - current.usedCarDemandIndex) * 0.20

        let commonNoise = (transactionRoll(seed: simulationSeed &+ projectedTurn * 810_019) - 0.5)
        next.nikkeiAverage += commonNoise * 180
        next.gasolinePrice += commonNoise * 0.45
        next.consumerConfidenceIndex += commonNoise * 0.0015
        next.clampToGameplayRanges()
        return next
    }

    private func economicImpact(for event: ActiveEconomicEvent) -> EconomicImpact {
        let severity = event.severity
        let progress = Double(event.elapsedWeeks) / Double(max(1, event.durationWeeks))
        let phaseStrength = progress < 0.35 ? 1.0 : progress < 0.75 ? 0.72 : 0.35
        let strength = severity * phaseStrength
        return switch event.kind {
        case .globalEquityCrash:
            EconomicImpact(realActivity: -0.03 * strength, confidence: -0.14 * strength, credit: -0.06 * strength, nikkei: -12_000 * strength)
        case .housingCreditCrisis:
            EconomicImpact(realActivity: -0.24 * strength, confidence: -0.25 * strength, credit: -0.40 * strength, costPressure: -0.04 * strength, interestRate: -0.4 * strength, nikkei: -28_000 * strength)
        case .broadEconomicBoom:
            EconomicImpact(realActivity: 0.18 * strength, confidence: 0.18 * strength, credit: 0.14 * strength, costPressure: 0.10 * strength, interestRate: 0.8 * strength, gasoline: 8 * strength, nikkei: 24_000 * strength)
        case .aiInvestmentBoom:
            EconomicImpact(realActivity: 0.07 * strength, confidence: 0.05 * strength, credit: 0.08 * strength, costPressure: 0.05 * strength, gasoline: 4 * strength, nikkei: 22_000 * strength)
        case .aiValuationCorrection:
            EconomicImpact(realActivity: -0.05 * strength, confidence: -0.10 * strength, credit: -0.07 * strength, nikkei: -16_000 * strength)
        case .geopoliticalOilCrisis:
            EconomicImpact(realActivity: -0.10 * strength, confidence: -0.10 * strength, credit: -0.03 * strength, costPressure: 0.24 * strength, interestRate: 0.5 * strength, gasoline: 55 * strength, nikkei: -6_000 * strength)
        case .newCarSupplyShortage:
            EconomicImpact(confidence: -0.02 * strength, costPressure: 0.08 * strength, nikkei: -1_000 * strength)
        case .exportDemandSurge:
            EconomicImpact(realActivity: 0.06 * strength, confidence: 0.03 * strength, costPressure: 0.05 * strength, gasoline: 5 * strength, nikkei: 5_000 * strength)
        case .monetaryTightening:
            EconomicImpact(realActivity: -0.05 * strength, confidence: -0.04 * strength, credit: -0.14 * strength, costPressure: -0.03 * strength, interestRate: 2.2 * strength, nikkei: -5_000 * strength)
        case .monetaryEasing:
            EconomicImpact(realActivity: 0.04 * strength, confidence: 0.04 * strength, credit: 0.14 * strength, interestRate: -1.0 * strength, nikkei: 4_000 * strength)
        case .logisticsDisruption:
            EconomicImpact(realActivity: -0.03 * strength, confidence: -0.02 * strength, costPressure: 0.12 * strength, gasoline: 8 * strength, nikkei: -2_000 * strength)
        case .regionalFactoryInvestment:
            EconomicImpact(realActivity: 0.05 * strength, confidence: 0.03 * strength, credit: 0.03 * strength, costPressure: 0.03 * strength, nikkei: 3_000 * strength)
        }
    }

    var cityLandPriceIndex: Double {
        let baselinePlots = Self.makePlots()
        let baseline = Double(baselinePlots.reduce(0) { $0 + $1.price })
        let current = Double(plots.reduce(0) { $0 + $1.price })
        return baseline > 0 ? current / baseline : 1
    }

    var economicCostMultipliers: EconomicCostMultipliers {
        let cost = economicState.costPressureIndex
        let energy = min(1.40, max(0.75, 0.35 + 0.65 * economicState.gasolinePrice / 155))
        let wage = 1 + max(0, economicState.realActivityIndex - 1) * 0.45 + max(0, cost - 1) * 0.35
        return EconomicCostMultipliers(
            logistics: cost * 0.35 + energy * 0.65,
            storeOverhead: cost * 0.55 + energy * 0.30 + wage * 0.15,
            repair: cost * 0.55 + wage * 0.25 + energy * 0.20,
            construction: cost * 0.55 + wage * 0.45,
            advertising: cost,
            auctionFee: cost * 0.80 + wage * 0.20
        )
    }

    private func economicSeverity(
        gasolineChange: Double,
        nikkeiChange: Double,
        previousNikkei: Double,
        demandChange: Double
    ) -> EconomicSeverity {
        let stockRate = abs(nikkeiChange) / max(1, previousNikkei)
        if stockRate >= 0.10 || abs(gasolineChange) >= 15 || abs(demandChange) >= 0.12 { return .emergency }
        if stockRate >= 0.05 || abs(gasolineChange) >= 8 || abs(demandChange) >= 0.07 { return .major }
        if stockRate >= 0.02 || abs(gasolineChange) >= 3 || abs(demandChange) >= 0.03 { return .notable }
        return .normal
    }

    static func classicMarketChangeFactor(forNikkeiReturn change: Double) -> Double {
        1 + change * (change >= 0 ? 1.8 : 0.2)
    }

    func competingInventory(for key: MarketSegmentKey) -> Int {
        competitors.reduce(0) { total, competitor in
            total + competitor.branches.reduce(0) { branchTotal, branch in
                guard plot(id: branch.plotID)?.district == key.district else { return branchTotal }
                return branchTotal + branch.inventory.filter {
                    $0.category == key.category
                        && marketProductMatches(actual: $0.marketProductKind, desired: key.productKind)
                }.reduce(0) { $0 + $1.count }
            }
        }
    }

    func finalizeSegmentWeek(notes: inout [String]) {
        let keys = Set(segmentMarkets.keys).union(openSegmentWeek.keys)
        for key in keys {
            var state = segmentMarkets[key] ?? SegmentMarketState()
            let record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
            state.append(record)
            if record.demand > 0, competingInventory(for: key) == 0, record.unmetDemand > 0 {
                state.blueOceanWeeks += 1
            } else {
                state.blueOceanWeeks = max(0, state.blueOceanWeeks - 1)
            }
            segmentMarkets[key] = state
        }
        if let strongest = openSegmentWeek
            .filter({ $0.value.demand > 0 && $0.key.productKind.isNiche })
            .max(by: { $0.value.unmetDemand < $1.value.unmetDemand }),
           strongest.value.unmetDemand > 0 {
            notes.append("未充足市場：\(strongest.key.name)で\(strongest.value.unmetDemand)人の需要を取り逃しました")
        }
    }

    private func trendConfiguration(
        for kind: SegmentTrendKind
    ) -> (districts: Set<DistrictKind>, categories: Set<VehicleCategory>) {
        switch kind {
        case .valueRebuild:
            return (Set(DistrictKind.allCases), Set(VehicleCategory.allCases))
        case .logistics:
            return ([.industrial, .highway], [.minivan, .pickup])
        case .outdoorBoom:
            return ([.suburb, .highway], [.suv, .pickup, .minivan])
        case .campingBoom:
            return ([.suburb, .highway], [.minivan])
        case .luxuryBoom:
            return ([.downtown, .emerging], [.sedan, .suv, .sports])
        case .collectorBoom:
            return ([.downtown, .emerging], Set(VehicleCatalog.rareClassics.map(\.category)))
        case .motorsportBoom:
            return (Set(DistrictKind.allCases), [.sports])
        case .welfareDemand:
            return (Set(DistrictKind.allCases), [.kei, .compact, .minivan])
        case .mobileSalesDemand, .kitchenCarBoom:
            return ([.downtown, .station, .industrial, .highway], [.minivan, .pickup])
        }
    }

    func updateSegmentTrends(at resolvingTurn: Int, notes: inout [String]) {
        let ending = segmentTrends.filter { $0.endTurn == resolvingTurn }
        for trend in ending {
            notes.append("市場トレンド終了：\(trend.kind.name)")
        }
        segmentTrends.removeAll { $0.endTurn <= resolvingTurn }
        if segmentTrends.isEmpty {
            appendSegmentTrend(startTurn: 8)
        }
        for trend in segmentTrends where trend.startTurn == resolvingTurn {
            notes.append("市場トレンド開始：\(trend.kind.name)")
        }
        guard !segmentTrends.contains(where: { $0.startTurn > resolvingTurn }),
              let latestStart = segmentTrends.map(\.startTurn).max(),
              latestStart <= resolvingTurn else { return }
        let interval = 6 + Int(
            transactionRoll(seed: simulationSeed &+ latestStart &* 7_919) * 5
        )
        var nextStart = latestStart + interval
        let overlapping = segmentTrends.filter {
            $0.startTurn <= nextStart && $0.endTurn > nextStart
        }
        if overlapping.count >= 4, let earliestEnd = overlapping.map(\.endTurn).min() {
            nextStart = max(nextStart, earliestEnd)
        }
        appendSegmentTrend(startTurn: nextStart)
    }

    private func appendSegmentTrend(startTurn: Int) {
        let unavailableKinds = Set(segmentTrends.filter {
            $0.startTurn <= startTurn && $0.endTurn > startTurn
        }.map(\.kind))
        let kinds = SegmentTrendKind.allCases
            .filter { !unavailableKinds.contains($0) }
        guard !kinds.isEmpty else { return }
        let selection = min(
            kinds.count - 1,
            Int(transactionRoll(seed: simulationSeed &+ startTurn &* 8_111 + 31) * Double(kinds.count))
        )
        let kind = kinds[selection]
        let configuration = trendConfiguration(for: kind)
        let peakRange: ClosedRange<Double> = switch kind {
        case .valueRebuild: 2.0...2.8
        case .logistics, .outdoorBoom: 2.4...3.4
        case .campingBoom: 3.0...4.0
        case .luxuryBoom, .collectorBoom: 2.2...3.2
        case .motorsportBoom: 2.5...3.8
        case .welfareDemand: 1.8...2.6
        case .mobileSalesDemand: 1.7...2.5
        case .kitchenCarBoom: 2.3...3.4
        }
        let peakMultiplier = peakRange.lowerBound
            + transactionRoll(seed: simulationSeed &+ startTurn &* 8_261 + 59)
            * (peakRange.upperBound - peakRange.lowerBound)
        let cause = narrativeCause(for: kind, startTurn: startTurn)
        let trend = SegmentTrend(
            kind: kind,
            districts: configuration.districts,
            categories: configuration.categories,
            startTurn: startTurn,
            rampWeeks: 6,
            peakWeeks: 12,
            decayWeeks: 6,
            peakMultiplier: peakMultiplier,
            cause: cause
        )
        segmentTrends.append(trend)
        marketSignals.append(MarketSignalRecord(
            kind: kind,
            cause: cause,
            detectedTurn: max(0, startTurn - 8),
            expectedStartTurn: startTurn,
            matures: true,
            trendID: trend.id
        ))
        marketSignals = Array(marketSignals.suffix(48))
    }

    func narrativeCause(for kind: SegmentTrendKind, startTurn: Int) -> MarketNarrativeCause {
        let pool: [MarketNarrativeCause] = switch kind {
        case .valueRebuild: [.consumerDownturn, .sustainability, .overseasAuction, .publicSupport]
        case .logistics: [.logisticsExpansion, .constructionDemand, .tourismRecovery, .disasterPreparedness]
        case .outdoorBoom: [.hitAnimation, .leisureMedia, .remoteWork, .disasterPreparedness, .campsiteDevelopment]
        case .campingBoom: [.hitMovie, .hitAnimation, .campsiteDevelopment, .remoteWork, .leisureMedia]
        case .luxuryBoom: [.affluentConsumption, .hitMovie, .influencer, .tourismRecovery]
        case .collectorBoom: [.influencer, .hitMovie, .hitAnimation, .anniversaryEvent, .overseasAuction]
        case .motorsportBoom: [.motorsportSuccess, .tuningFestival, .influencer, .anniversaryEvent]
        case .welfareDemand: [.agingPopulation, .publicSupport, .constructionDemand, .disasterPreparedness]
        case .mobileSalesDemand: [.tourismRecovery, .logisticsExpansion, .publicSupport, .influencer]
        case .kitchenCarBoom: [.entrepreneurship, .foodFestival, .consumerDownturn, .tourismRecovery, .influencer]
        }
        let recent = Set(marketSignals.filter { $0.kind == kind }.suffix(3).map(\.cause))
        let eligible = pool.filter { !recent.contains($0) }
        let choices = eligible.isEmpty ? pool : eligible
        let index = min(choices.count - 1, Int(transactionRoll(seed: simulationSeed &+ startTurn &* 12_289 + kind.rawValue.count * 97) * Double(choices.count)))
        return choices[index]
    }

    struct ProjectedMarketState {
        let gasoline: Double
        let nikkei: Double
        let demand: Double
    }

    func projectedMarketState(weeks: Int) -> ProjectedMarketState {
        var state = economicState
        var events = activeEconomicEvents
        for offset in 1...max(1, weeks) {
            let projectedTurn = turn + offset
            for scheduled in scheduledEconomicEvents where scheduled.startTurn == projectedTurn {
                events.append(ActiveEconomicEvent(
                    id: scheduled.id, kind: scheduled.kind, startedTurn: projectedTurn,
                    durationWeeks: scheduled.durationWeeks, elapsedWeeks: 0, severity: scheduled.severity
                ))
            }
            state = nextEconomicState(from: state, at: projectedTurn, activeEvents: events)
            events = events.compactMap { event in
                var updated = event
                updated.elapsedWeeks += 1
                return updated.elapsedWeeks < updated.durationWeeks ? updated : nil
            }
        }
        return ProjectedMarketState(gasoline: state.gasolinePrice, nikkei: state.nikkeiAverage, demand: state.usedCarDemandIndex)
    }

    func upcomingEconomicEvent(within weeks: Int) -> EconomicEventKind? {
        scheduledEconomicEvents
            .filter { $0.startTurn > turn && $0.startTurn <= turn + max(1, weeks) }
            .min(by: { $0.startTurn < $1.startTurn })?
            .kind
    }

    func trendWord(_ difference: Double, threshold: Double) -> String {
        if difference >= threshold { return "上昇基調" }
        if difference <= -threshold { return "下落基調" }
        return "横ばい"
    }

    private func economicIndex(for nikkei: Double) -> Double {
        if nikkei <= Self.nikkeiBaseline {
            return 0.72 + (nikkei - Self.nikkeiRange.lowerBound) / (Self.nikkeiBaseline - Self.nikkeiRange.lowerBound) * 0.28
        }
        return 1.0 + (nikkei - Self.nikkeiBaseline) / (Self.nikkeiRange.upperBound - Self.nikkeiBaseline) * 0.28
    }

    func projectedVehiclePriceFactor(powertrain: VehiclePowertrain, projection: ProjectedMarketState) -> Double {
        let demandEffect = (projection.demand - marketDemandIndex) * 0.30
        let economyEffect = (economicIndex(for: projection.nikkei) - economicIndex) * 0.22
        let fuelChange = (projection.gasoline - gasolinePrice) / Self.gasolineBaseline
        let fuelEffect: Double
        switch powertrain {
        case .electric: fuelEffect = fuelChange * 0.22
        case .hybrid: fuelEffect = fuelChange * 0.13
        case .gasoline: fuelEffect = -fuelChange * 0.10
        case .diesel: fuelEffect = -fuelChange * 0.05
        }
        return min(1.18, max(0.82, 1 + demandEffect + economyEffect + fuelEffect))
    }

    func updateLandValues(notes: inout [String]) {
        var occupancy: [DistrictKind: (total: Int, used: Int)] = [:]
        for plot in plots {
            var counts = occupancy[plot.district] ?? (0, 0)
            counts.total += 1
            if !isAvailable(plot.occupant) { counts.used += 1 }
            occupancy[plot.district] = counts
        }
        let crisisLimit = activeEconomicEvents.contains {
            $0.kind == .housingCreditCrisis && [.onset, .acute].contains($0.phase)
        } ? 0.025 : 0.010
        var growth: [DistrictKind: Double] = [:]
        for d in districts {
            guard let counts = occupancy[d.kind] else { continue }
            let rateGap = (economicState.baseInterestRatePercent - 1) / 7
            let localTraffic = (d.trafficIndex - 1) * 0.025
            let occupiedShare = Double(counts.used) / Double(counts.total)
            let scarcity = (occupiedShare - 0.55) * 0.035
            var eventAnnualImpact = 0.0
            for event in activeEconomicEvents {
                let strength = event.severity * (event.phase == .recovery ? 0.35 : 1)
                switch event.kind {
                case .housingCreditCrisis: eventAnnualImpact -= 0.18 * strength
                case .broadEconomicBoom: eventAnnualImpact += 0.12 * strength
                case .aiInvestmentBoom where [.downtown, .industrial, .emerging].contains(d.kind):
                    eventAnnualImpact += 0.10 * strength
                case .regionalFactoryInvestment where [.industrial, .emerging, .highway].contains(d.kind):
                    eventAnnualImpact += 0.14 * strength
                case .monetaryTightening: eventAnnualImpact -= 0.05 * strength
                case .monetaryEasing: eventAnnualImpact += 0.04 * strength
                default: break
                }
            }
            let annualTarget = (d.growthRate - 1.0)
                + (economicState.realActivityIndex - 1) * 0.20
                + (economicState.creditAvailabilityIndex - 1) * 0.12
                - rateGap * 0.06
                + localTraffic
                + scarcity
                + eventAnnualImpact
            growth[d.kind] = annualTarget / 52
        }
        var largestChange: (plot: LandPlot, rate: Double)?
        var updated = plots
        for index in updated.indices {
            guard let desiredWeeklyGrowth = growth[updated[index].district] else { continue }
            let noise = (deterministicVariation(seed: turn + updated[index].id) - 1) / 1_300
            let rawGrowth = updated[index].lastPriceChange * 0.92 + desiredWeeklyGrowth * 0.08 + noise
            let weeklyGrowth = min(crisisLimit, max(-crisisLimit, rawGrowth))
            updated[index].lastPriceChange = weeklyGrowth
            // 週の増減は1万円に満たないことが多いので、端数を残して積み上げる。
            updated[index].exactPrice = max(1_200, updated[index].exactPrice * (1 + weeklyGrowth))
            let rentGrowth = weeklyGrowth * 0.35 + (economicState.costPressureIndex - 1) / 52 * 0.12
            updated[index].exactMonthlyRent = max(8, updated[index].exactMonthlyRent * (1 + rentGrowth))
            if abs(weeklyGrowth) > abs(largestChange?.rate ?? 0) { largestChange = (updated[index], weeklyGrowth) }
        }
        plots = updated
        if let change = largestChange, abs(change.rate) >= 0.002 {
            let direction = change.rate >= 0 ? "上昇" : "下落"
            recordCityEvent(CityEvent(turn: turn + 1, kind: .landPrice, title: "地価が\(direction)", detail: "\(change.plot.district.shortName)地区で前週比\(String(format: "%+.1f", change.rate * 100))%", district: change.plot.district, plotID: change.plot.id, isPositive: change.rate >= 0))
        }
        if let lastIndex = economicHistory.indices.last {
            economicHistory[lastIndex].cityLandPriceIndex = cityLandPriceIndex
        }
    }

    func updateLeaseContracts(at currentTurn: Int, notes: inout [String]) {
        for storeIndex in stores.indices where stores[storeIndex].acquisition == .lease {
            for contractIndex in stores[storeIndex].leaseContracts.indices {
                if stores[storeIndex].leaseContracts[contractIndex].nextReviewTurn == currentTurn + 4,
                   let marketRent = plot(id: stores[storeIndex].leaseContracts[contractIndex].plotID)?.monthlyRent {
                    stores[storeIndex].leaseContracts[contractIndex].announcedMonthlyRent = marketRent
                    let currentRent = stores[storeIndex].leaseContracts[contractIndex].monthlyRent
                    let difference = marketRent - currentRent
                    notes.append(
                        "賃料改定予告：\(stores[storeIndex].name)の月額賃料が4週後に"
                            + "\(currentRent.currency)から\(marketRent.currency)へ"
                            + (difference >= 0 ? "上がる見込みです" : "下がる見込みです")
                    )
                }
                guard stores[storeIndex].leaseContracts[contractIndex].nextReviewTurn <= currentTurn else { continue }
                let contract = stores[storeIndex].leaseContracts[contractIndex]
                let renewedRent = contract.announcedMonthlyRent
                    ?? plot(id: contract.plotID)?.monthlyRent
                    ?? contract.monthlyRent
                stores[storeIndex].leaseContracts[contractIndex].monthlyRent = renewedRent
                stores[storeIndex].leaseContracts[contractIndex].nextReviewTurn = currentTurn + 48
                stores[storeIndex].leaseContracts[contractIndex].announcedMonthlyRent = nil
                notes.append("賃料契約更新：\(stores[storeIndex].name)の月額賃料を\(renewedRent.currency)へ改定しました")
            }
        }
    }

    func simulateDistrictDynamics(notes: inout [String]) {
        for index in districts.indices {
            let annualGrowth = districts[index].growthRate - 1
            let noise = deterministicVariation(seed: turn * 31 + index * 9) - 1
            let populationRate = annualGrowth / 52 + noise * 0.0005
            districts[index].population = max(20_000, Int((Double(districts[index].population) * (1 + populationRate)).rounded()))
            districts[index].trafficIndex = min(1.75, max(0.65, districts[index].trafficIndex * (1 + populationRate * 0.18 + noise * 0.001)))

            for category in VehicleCategory.allCases {
                let current = districts[index].demands[category] ?? 0.68
                let categoryShift = (deterministicVariation(seed: turn * 43 + index * 13 + categoryIndex(category)) - 1) * 0.004
                let nextDemand = min(1.75, max(0.38, current + categoryShift))
                districts[index].demands[category] = nextDemand

                // 持ち込み供給は地域需要を後追いする。完全一致にはせず、
                // 地域差と週ごとの品薄・だぶつきは残す。
                let currentSupply = districts[index].supplies[category] ?? 0.58
                let supplyNoise = (
                    deterministicVariation(
                        seed: turn * 47 + index * 17 + categoryIndex(category) * 3
                    ) - 1
                ) * 0.003
                let demandCorrection = (nextDemand - currentSupply) * 0.035
                districts[index].supplies[category] = min(
                    1.65,
                    max(0.34, currentSupply + demandCorrection + supplyNoise)
                )
            }
            let storesInDistrict = competitorCount(in: districts[index].kind) + stores.filter { plot(id: $0.plotID)?.district == districts[index].kind }.count
            districts[index].competition = min(1.75, max(0.42, 0.52 + Double(storesInDistrict) * 0.17 + districts[index].trafficIndex * 0.18))
        }

        if turn.isMultiple(of: 12), let hottest = districts.max(by: { $0.population < $1.population }) {
            let category = hottest.demands.max(by: { $0.value < $1.value })?.key ?? .compact
            recordCityEvent(CityEvent(turn: turn + 1, kind: .demand, title: "\(hottest.kind.shortName)地区の需要変化", detail: "人口\(hottest.population.formatted())人・\(category.name)需要が最も強い地域です", district: hottest.kind))
        }
    }

    func progressDevelopments(notes: inout [String]) {
        for index in plots.indices where plots[index].development != nil {
            plots[index].development?.monthsRemaining -= 1
            guard let project = plots[index].development, project.monthsRemaining <= 0 else { continue }
            if let districtIndex = districts.firstIndex(where: { $0.kind == plots[index].district }) {
                districts[districtIndex].population += project.populationBoost
                districts[districtIndex].trafficIndex = min(1.8, districts[districtIndex].trafficIndex + project.trafficBoost)
                districts[districtIndex].growthRate = min(1.09, districts[districtIndex].growthRate + 0.006)
            }
            plots[index].growth += 0.06
            plots[index].visibility = min(1.2, plots[index].visibility + 0.05)
            let event = CityEvent(turn: turn + 1, kind: .development, title: "\(project.title)が完成", detail: "\(plots[index].district.shortName)地区の人口と交通量が増加しました", district: plots[index].district, plotID: plots[index].id)
            plots[index].development = nil
            recordCityEvent(event)
            notes.append(event.detail)
        }

        guard turn > 0, turn.isMultiple(of: 72), !plots.contains(where: { $0.development != nil }) else { return }
        let candidates = plots.indices.filter { isAvailable(plots[$0].occupant) }
        guard let index = candidates.max(by: { plots[$0].growth < plots[$1].growth }) else { return }
        plots[index].development = DevelopmentProject(title: "複合商業・住宅開発", monthsRemaining: 24, populationBoost: 3_600, trafficBoost: 0.08)
        let event = CityEvent(turn: turn + 1, kind: .development, title: "新しい開発計画", detail: "\(plots[index].district.shortName)地区で複合開発が始まります。完成まで24週間", district: plots[index].district, plotID: plots[index].id)
        recordCityEvent(event)
        notes.append(event.detail)
    }
}
