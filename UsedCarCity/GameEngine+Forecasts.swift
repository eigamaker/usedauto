import Foundation

extension GameEngine {
    func averageInventoryWeeks(storeID: UUID? = nil) -> Double {
        let inventory = stores
            .filter { storeID == nil || $0.id == storeID }
            .flatMap(\.inventory)
            .filter { $0.count > 0 }
        let units = inventory.reduce(0) { $0 + $1.count }
        guard units > 0 else { return 0 }
        let weightedWeeks = inventory.reduce(0) { $0 + inventoryAgeWeeks(for: $1) * $1.count }
        return Double(weightedWeeks) / Double(units)
    }

    /// 店員が1週間に接客へ回せる工数。店長は決まった仕事の残りで手伝う。
    private func salesWorkCapacity(of handler: StoreEmployee) -> Int {
        handler.weeklyWorkCapacity - (handler.assignment == .manager ? ManagerDuty.routineEffort : 0)
    }

    private func staffSalesWorkCapacity(of store: Store) -> Int {
        salesHandlers(of: store).reduce(0) { $0 + salesWorkCapacity(of: $1) }
    }

    /// 1台売れるごとに見込む歩合。社長と社員は、接客に回せる工数の割合で売り分けると見る。
    /// 歩合は1台ずつ端数を切り捨てるので、平均の粗利からではなく、車ごとに計算して平均する。
    private func expectedCommissionPerSale(
        at store: Store, weeklyWorkCapacity: Double, stock: [(margin: Int, count: Int)]
    ) -> Double {
        let units = stock.reduce(0) { $0 + $1.count }
        guard units > 0, weeklyWorkCapacity > 0 else { return 0 }
        return salesHandlers(of: store).reduce(0) { total, handler in
            let commission = stock.reduce(0) { $0 + handler.commission(onGrossProfit: $1.margin) * $1.count }
            let share = Double(salesWorkCapacity(of: handler)) / weeklyWorkCapacity
            return total + Double(commission) / Double(units) * share
        }
    }

    /// 今後4週間の来店数。1週目は実際に来ている客、2週目からは今週の客足が続いたときの見込み。
    func expectedFourWeekVisits(to store: Store) -> Int {
        guard let entrant = marketEntrant(store) else { return store.buyerArrivalsThisWeek }
        let weekly = expectedWeeklyVisits(to: entrant, among: operatingEntrants) { Double(weeklyBuyerPool(in: $0)) }
            * GameTuning.Visits.visitRealization
        return store.buyerArrivalsThisWeek + Int((weekly * 3).rounded())
    }

    func fourWeekForecast(for storeID: UUID) -> FourWeekForecast? {
        guard let store = stores.first(where: { $0.id == storeID }),
              store.isOperational,
              let plot = plot(id: store.plotID) else { return nil }
        let discount = store.inventorySaleCampaign?.tier.discountRate ?? 0
        let currentQuotes = store.inventory.compactMap { batch -> (batch: InventoryBatch, price: Int, margin: Int, count: Int, effort: Int)? in
            guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved else { return nil }
            let quote = saleQuote(for: batch, store: store, district: plot.district)
            let price = Int(Double(quote.price) * (1 - discount))
            return (batch, price, price - batch.averageCost, batch.count, salesWorkEffort(for: batch.category))
        }
        let incoming = inboundShipments.filter { $0.storeID == storeID }
        let currentUnits = currentQuotes.reduce(0) { $0 + $1.count }
        let sellableUnits = currentUnits + incoming.reduce(0) { $0 + $1.count }
        let fourWeekDemand = expectedFourWeekVisits(to: store)
        let incomingUnits = incoming.reduce(0) { $0 + $1.count }
        let forecastUnits = currentUnits + incomingUnits
        let forecastEffort = currentQuotes.reduce(0) { $0 + $1.effort * $1.count }
            + incoming.reduce(0) { $0 + salesWorkEffort(for: $1.category) * $1.count }
        let averageSalesEffort = forecastUnits > 0
            ? Double(forecastEffort) / Double(forecastUnits)
            : Double(salesWorkEffort(for: recommendedCategories(for: plot.district).first ?? .compact))
        let automaticSalesWorkCapacity = staffSalesWorkCapacity(of: store)
        // オーナーの工数は全店で共有。営業枠は商談数を制限し、成約はその一部だけ。
        let ownerShare = Double(ownerWeeklyWorkCapacity) / Double(max(1, stores.filter(\.isOperational).count))
        let weeklySalesWorkCapacity = ownerShare + Double(automaticSalesWorkCapacity)
        let fourWeekCapacity = Int(weeklySalesWorkCapacity * 4 / max(1, averageSalesEffort))
        let meetings = min(fourWeekDemand, fourWeekCapacity)

        // 今週の客層と在庫の相性を、小標本では中立の見込みに寄せて使う。
        let leads = buyerLeads.lazy.filter { $0.storeID == storeID }.prefix(16)
        var coverage = 0.0
        var observations = 0
        for lead in leads where !currentQuotes.isEmpty {
            var best = 0.0
            for quote in currentQuotes {
                let payment = quote.price - (lead.tradeInVehicle?.appraisedValue ?? 0)
                let budget = budgetAcceptance(payment: payment, lead: lead)
                if budget <= best { continue }
                best = max(best, budget * vehicleAcceptance(lead: lead, batch: quote.batch).factor)
                if best >= 1 { break }
            }
            coverage += best
            observations += 1
        }
        let fit = (coverage + 4 * GameTuning.Closing.forecastNeutralFit) / Double(observations + 4)
        let skillLift = employeeSalesCloseAdjustment(for: storeID)
        let pricing = (1 - store.priceIndex) + (store.inventorySaleCampaign?.tier.closeBonus ?? 0)
        let conversion = min(GameTuning.Closing.forecastMaximumChance, max(GameTuning.Closing.forecastMinimumChance,
            GameTuning.Closing.forecastBaseChance + skillLift + pricing
                + (store.reputation - GameTuning.Closing.neutralReputation) * GameTuning.Closing.forecastReputationEffect))
        let closeLow = max(0, fit * conversion - GameTuning.Closing.forecastLowMargin)
        let closeHigh = min(GameTuning.Closing.maximumChance, fit * conversion + GameTuning.Closing.forecastHighMargin)
        let salesLow = min(sellableUnits, Int((Double(meetings) * closeLow).rounded(.down)))
        let salesHigh = min(sellableUnits, Int((Double(meetings) * closeHigh).rounded(.up)))

        let fallbackPrice = Int(Double((recommendedCategories(for: plot.district).first ?? .compact).purchaseCost)
            * GameTuning.Pricing.forecastRetailMultiplierWithoutStock)
        let fallbackMargin = max(GameTuning.Pricing.forecastMinimumGross, fallbackPrice / GameTuning.Pricing.forecastGrossDivisorWithoutStock)
        let currentPriceTotal = currentQuotes.reduce(0) { $0 + $1.price * $1.count }
        let currentMarginTotal = currentQuotes.reduce(0) { $0 + $1.margin * $1.count }
        let incomingQuotes = incoming.map { shipment -> (price: Int, margin: Int, count: Int) in
            let price = max(
                shipment.unitCost + GameTuning.Pricing.forecastIncomingMinimumGross,
                Int(Double(shipment.unitCost) * GameTuning.Pricing.forecastIncomingRetailMultiplier)
            )
            return (price, price - shipment.unitCost, shipment.count)
        }
        let incomingPriceTotal = incomingQuotes.reduce(0) { $0 + $1.price * $1.count }
        let incomingMarginTotal = incomingQuotes.reduce(0) { $0 + $1.margin * $1.count }
        let pricedUnits = currentUnits + incomingUnits
        let averagePrice = pricedUnits > 0 ? (currentPriceTotal + incomingPriceTotal) / pricedUnits : fallbackPrice
        let averageMargin = pricedUnits > 0 ? (currentMarginTotal + incomingMarginTotal) / pricedUnits : fallbackMargin
        let grossProfitLow = salesLow * averageMargin
        let grossProfitHigh = salesHigh * averageMargin
        let monthlyRent = store.acquisition == .lease
            ? store.leaseContracts.reduce(0) { $0 + $1.monthlyRent }
            : 0
        let fourWeekCashExpenses = monthlyPersonnelCost(for: store) + monthlyRent + store.advertising
            + weeklyOverheadCost(for: store) * 4
        let fourWeekDepreciation = (store.type.buildCost + store.facilityInvestment)
            / GameTuning.StoreCosts.depreciationMonths
        // 社員に売らせない車は、社長が売るので歩合が付かない。
        let commissionPerSale = expectedCommissionPerSale(
            at: store, weeklyWorkCapacity: weeklySalesWorkCapacity,
            stock: currentQuotes.map { ($0.batch.isProtectedFromAutomaticSales ? 0 : $0.margin, $0.count) }
                + incomingQuotes.map { ($0.margin, $0.count) }
        )
        let scheduledClaims = customerClaims(dueBy: turn + 4).reduce(0) {
            $1.storeID == storeID ? $0 + $1.compensationCost : $0
        }
        let variableLow = Int((Double(salesLow) * commissionPerSale).rounded()) + scheduledClaims
        let variableHigh = Int((Double(salesHigh) * commissionPerSale).rounded()) + scheduledClaims
        let serviceGrossProfit = expectedServiceGrossProfit(for: store, weeks: 4)
        let operatingProfitLow = grossProfitLow + serviceGrossProfit - fourWeekCashExpenses - fourWeekDepreciation - variableLow
        let operatingProfitHigh = grossProfitHigh + serviceGrossProfit - fourWeekCashExpenses - fourWeekDepreciation - variableHigh
        let endingCashLow = cash + salesLow * averagePrice + serviceGrossProfit - fourWeekCashExpenses - variableLow
        let endingCashHigh = cash + salesHigh * averagePrice + serviceGrossProfit - fourWeekCashExpenses - variableHigh
        let inventoryCapital = store.inventory.reduce(0) { $0 + $1.averageCost * $1.count }
            + incoming.reduce(0) { $0 + $1.unitCost * $1.count }
        let estimatedInventoryMarketValue = currentPriceTotal + incomingPriceTotal
        let bottleneck: String
        if sellableUnits == 0 {
            bottleneck = "販売可能な在庫がありません"
        } else if observations >= 3 && fit < 0.28 {
            bottleneck = "来店客の予算・希望条件に合う在庫が不足"
        } else if sellableUnits < Int((Double(meetings) * closeLow).rounded(.down)) {
            bottleneck = "需要に対して仕入れ・入庫が不足"
        } else if fourWeekCapacity < fourWeekDemand {
            bottleneck = "来店需要に対して営業枠が不足"
        } else if fourWeekDemand < max(2, sellableUnits / 2) {
            bottleneck = "在庫に対して来店需要が不足"
        } else if cash < fourWeekCashExpenses {
            bottleneck = "固定費に対して現金余力が不足"
        } else {
            bottleneck = "需要・在庫・営業枠は概ね均衡"
        }
        return FourWeekForecast(
            salesLow: salesLow,
            salesHigh: salesHigh,
            grossProfitLow: grossProfitLow,
            grossProfitHigh: grossProfitHigh,
            serviceGrossProfit: serviceGrossProfit,
            operatingProfitLow: operatingProfitLow,
            operatingProfitHigh: operatingProfitHigh,
            endingCashLow: endingCashLow,
            endingCashHigh: endingCashHigh,
            inventoryCapital: inventoryCapital,
            estimatedInventoryMarketValue: estimatedInventoryMarketValue,
            bottleneck: bottleneck
        )
    }

    var companyFourWeekForecast: FourWeekForecast {
        let forecasts = stores.compactMap { fourWeekForecast(for: $0.id) }
        let salesLow = forecasts.reduce(0) { $0 + $1.salesLow }
        let salesHigh = forecasts.reduce(0) { $0 + $1.salesHigh }
        let grossLow = forecasts.reduce(0) { $0 + $1.grossProfitLow }
        let grossHigh = forecasts.reduce(0) { $0 + $1.grossProfitHigh }
        let interest = weeklyInterestExpense * 4
        let profitLow = forecasts.reduce(0) { $0 + $1.operatingProfitLow } - interest
        let profitHigh = forecasts.reduce(0) { $0 + $1.operatingProfitHigh } - interest
        let cashDeltaLow = forecasts.reduce(0) { $0 + ($1.endingCashLow - cash) } - interest
        let cashDeltaHigh = forecasts.reduce(0) { $0 + ($1.endingCashHigh - cash) } - interest
        let inventoryCapital = forecasts.reduce(0) { $0 + $1.inventoryCapital }
        let marketValue = forecasts.reduce(0) { $0 + $1.estimatedInventoryMarketValue }
        let bottleneck = forecasts.first(where: { !$0.bottleneck.contains("概ね均衡") })?.bottleneck
            ?? (forecasts.isEmpty ? "営業中の店舗がありません" : "全店舗で大きな制約はありません")
        return FourWeekForecast(
            salesLow: salesLow,
            salesHigh: salesHigh,
            grossProfitLow: grossLow,
            grossProfitHigh: grossHigh,
            serviceGrossProfit: forecasts.reduce(0) { $0 + $1.serviceGrossProfit },
            operatingProfitLow: profitLow,
            operatingProfitHigh: profitHigh,
            endingCashLow: cash + cashDeltaLow,
            endingCashHigh: cash + cashDeltaHigh,
            inventoryCapital: inventoryCapital,
            estimatedInventoryMarketValue: marketValue,
            bottleneck: bottleneck
        )
    }

    func marketShare(for store: Store) -> Double {
        guard let plot = plot(id: store.plotID) else { return 0 }
        return visitShare(for: store, in: plot.district)
    }

    /// 地区の購入検討客のうち、その店へ来る割合。離れた地区の客は広域集客の分だけ。
    func visitShare(for store: Store, in kind: DistrictKind) -> Double {
        guard store.isOperational, let entrant = marketEntrant(store) else { return 0 }
        let weight = visitWeight(of: entrant, in: kind)
        return weight > 0 ? weight / totalMarketWeight(in: kind) : 0
    }

    func competitorMarketShare(_ competitor: Competitor, in kind: DistrictKind) -> Double {
        let weight = competitor.plotIDs.compactMap { plot(id: $0) }.filter { $0.district == kind }.reduce(0.0) {
            $0 + competitorMarketWeight(competitor, plot: $1)
        }
        let total = totalMarketWeight(in: kind)
        return total > 0 ? weight / total : 0
    }

    /// 商圏で客を取り合う自社の店。投資の試算では、仮の店や仮の在庫台数も同じ計算に載せる。
    struct MarketEntrant {
        let store: Store
        let plot: LandPlot
        let displayedStock: Int
    }

    func marketEntrant(_ store: Store, displayedStock: Int? = nil) -> MarketEntrant? {
        plot(id: store.plotID).map {
            MarketEntrant(store: store, plot: $0, displayedStock: displayedStock ?? self.displayedStock(of: store))
        }
    }

    private var operatingEntrants: [MarketEntrant] {
        stores.compactMap { $0.isOperational ? marketEntrant($0) : nil }
    }

    /// 客が店頭で選べる台数。作業中と取り置きの車は数えない。
    func displayedStock(of store: Store) -> Int {
        store.inventory.reduce(0) { $1.isInWorkshop || $1.isReserved ? $0 : $0 + $1.count }
    }

    /// 品ぞろえの集客倍率。10台までは等倍で、増やすほど伸びは小さくなる（35台で約1.34倍、70台で約1.52倍）。
    private func assortmentAttraction(displayedStock count: Int) -> Double {
        1 + GameTuning.Visits.assortmentMaximumLift
            * (1 - exp(-Double(max(0, count - GameTuning.Visits.assortmentBaseStock)) / GameTuning.Visits.assortmentStockScale))
    }

    /// 離れた地区の客に候補として見てもらえる度合い。30台を超えると広がり、60台で頭打ち。
    private func wideAreaReach(displayedStock count: Int) -> Double {
        GameTuning.Visits.wideAreaMaximumReach
            * min(1, Double(max(0, count - GameTuning.Visits.wideAreaStartStock)) / GameTuning.Visits.wideAreaStockSpan)
    }

    func visitWeight(of entrant: MarketEntrant, in kind: DistrictKind) -> Double {
        let reach = entrant.plot.district == kind ? 1 : wideAreaReach(displayedStock: entrant.displayedStock)
        guard reach > 0 else { return 0 }
        return storeMarketWeight(entrant, for: kind) * reach
    }

    private func expectedWeeklyVisits(
        to entrant: MarketEntrant,
        among entrants: [MarketEntrant],
        from kinds: [DistrictKind] = DistrictKind.allCases,
        pool: (DistrictKind) -> Double
    ) -> Double {
        kinds.reduce(0.0) { result, kind in
            let weight = visitWeight(of: entrant, in: kind)
            guard weight > 0 else { return result }
            return result + pool(kind) * weight / totalMarketWeight(in: kind, among: entrants)
        }
    }

    struct AssortmentDraw {
        let displayedStock: Int
        /// 同じ地区での集客の上乗せ（0.34なら+34%）。
        let localLift: Double
        /// ほかの地区から来る客の週あたりの見込み。
        let wideAreaVisitors: Double
    }

    func assortmentDraw(for store: Store) -> AssortmentDraw? {
        guard store.isOperational, let entrant = marketEntrant(store) else { return nil }
        return AssortmentDraw(
            displayedStock: entrant.displayedStock,
            localLift: assortmentAttraction(displayedStock: entrant.displayedStock) - 1,
            wideAreaVisitors: expectedWeeklyVisits(
                to: entrant,
                among: operatingEntrants,
                from: DistrictKind.allCases.filter { $0 != entrant.plot.district },
                pool: typicalWeeklyBuyers
            ) * GameTuning.Visits.visitRealization
        )
    }

    private func totalMarketWeight(in kind: DistrictKind, among entrants: [MarketEntrant]? = nil) -> Double {
        let playerWeight = (entrants ?? operatingEntrants).reduce(0.0) { $0 + visitWeight(of: $1, in: kind) }
        let rivalWeight = competitors.reduce(0.0) { result, competitor in
            result + competitor.plotIDs.compactMap { plot(id: $0) }.filter { $0.district == kind }.reduce(0.0) {
                $0 + competitorMarketWeight(competitor, plot: $1)
            }
        }
        return playerWeight + rivalWeight + GameTuning.Visits.deferredVisitWeight
    }

    private func storeMarketWeight(_ entrant: MarketEntrant, for kind: DistrictKind) -> Double {
        let store = entrant.store
        let plot = entrant.plot
        let district = districts.first(where: { $0.kind == kind }) ?? district(for: plot)
        let inventoryFit = demandFit(store: store, district: district)
            * assortmentAttraction(displayedStock: entrant.displayedStock)
        let location = plot.visibility * plot.access * plot.traffic
        let campaign = store.inventorySaleCampaign?.tier.trafficMultiplier ?? 1
        let marketing = advertisingAttractionFactor(store.advertising)
            * employeeMarketingEfficiency(for: store.id, buyers: true)
        let priceAppeal = 1 - (store.priceIndex - 1) * GameTuning.Visits.priceSensitivity
        let reviews = store.customerReviewAttraction(for: .buyer)
        return max(0.08, inventoryFit * facilityMarketFactor(store) * location * marketing * campaign * priceAppeal * reviews * competitiveStoreMarketFactor(in: plot.district))
    }

    func competitorMarketWeight(_ competitor: Competitor, plot: LandPlot) -> Double {
        guard let branch = competitor.branches.first(where: { $0.plotID == plot.id }) else { return 0 }
        let inventoryFit = branch.inventory.reduce(0.0) { result, bucket in
            result + vehicleDemand(bucket.category, in: plot.district) * Double(bucket.count)
        } / Double(max(1, branch.inventoryCount))
        let stockFactor = min(1.25, Double(branch.inventoryCount) / Double(max(4, branch.capacity / 2)))
        let advertising = 0.78 + min(0.48, Double(branch.advertising) / 500)
        let priceAppeal = max(0.60, 1.72 - branch.priceIndex * 0.72)
        let expertise = 1 + min(0.20, (branch.expertise.categories.values.max() ?? 0) * 0.002)
        return max(0.01, competitor.strength * inventoryFit * stockFactor * advertising * priceAppeal * branch.reputation * expertise * plot.visibility * plot.access * plot.traffic * competitiveRivalMarketFactor(competitor.id, in: plot.district))
    }

    func estimatedSales(for plot: LandPlot, type: StoreType = .standard, marketPolicy: StoreMarketPolicy = StoreMarketPolicy()) -> ClosedRange<Int> {
        if let existing = store(at: plot.id) {
            let mid = max(1, Int(Double(weeklyBuyerPool(in: plot.district) * 4) * marketShare(for: existing)))
            return max(1, Int(Double(mid) * 0.78))...max(2, Int(Double(mid) * 1.18))
        }
        let district = district(for: plot)
        let demand = district.demands.values.reduce(0, +) / Double(max(1, district.demands.count))
        let location = plot.visibility * plot.access * plot.traffic
        let focusedDemand: Double
        if marketPolicy.priorityCategories.isEmpty {
            focusedDemand = demand
        } else {
            focusedDemand = marketPolicy.priorityCategories.reduce(0) { $0 + (district.demands[$1] ?? demand) }
                / Double(marketPolicy.priorityCategories.count)
        }
        let candidateWeight = max(0.08, focusedDemand * location * type.serviceQuality)
        let share = candidateWeight / max(0.01, totalMarketWeight(in: plot.district) + candidateWeight)
        let mid = max(1, Int(Double(weeklyBuyerPool(in: plot.district) * 4) * share))
        return max(1, Int(Double(mid) * 0.78))...max(2, Int(Double(mid) * 1.18))
    }

    /// 競合がこの地区で直近4週に売った台数の推定。調査担当の能力が高いほど幅が狭まる。
    func competitorFourWeekSales(_ competitor: Competitor, in kind: DistrictKind) -> ClosedRange<Int>? {
        let weeks = min(4, turn)
        guard weeks > 0 else { return nil }
        let sold = competitor.segmentRecords.reduce(0) { total, item in
            guard item.key.district == kind else { return total }
            return total + item.value.reduce(0) {
                (turn - weeks..<turn).contains($1.turn) ? $0 + $1.competitorSales : $0
            }
        }
        return competitorEstimateRange(value: sold * 4 / weeks, storeID: leadResearchStoreID, seed: competitor.name.count + 31)
    }

    /// 市場調査がもっとも正確な店。全社の投資判断と競合の推定に使う。
    var leadResearchStoreID: UUID? {
        stores.min { marketForecastErrorRate(for: $0.id) < marketForecastErrorRate(for: $1.id) }?.id
    }

    // MARK: 成長投資の試算

    /// 開店直後に無理なくそろえられる台数。新店の試算の初期値。
    nonisolated static let plannedOpeningStock = 10

    struct OpeningCandidate: Identifiable {
        let plot: LandPlot
        let forecast: GrowthForecast
        var id: Int { plot.id }
    }

    /// 地区ごとに、立地の良い空き区画のうち収支の見込みがもっとも良いものを1つ選ぶ。
    func openingCandidates(
        type: StoreType,
        mode: AcquisitionMode,
        stock: Int,
        hiresSalesperson: Bool,
        hiresManager: Bool
    ) -> [OpeningCandidate] {
        let byID = Dictionary(uniqueKeysWithValues: plots.map { ($0.id, $0) })
        return DistrictKind.allCases.compactMap { kind in
            let options = plots
                .filter { $0.district == kind && $0.development == nil && isAvailable($0.occupant) }
                .sorted { $0.visibility * $0.access * $0.traffic > $1.visibility * $1.access * $1.traffic }
                .lazy
                .filter {
                    GridStorePlacementAdapter.footprintPlots(
                        startingAt: $0, type: type, plotByID: byID,
                        map: CityMapDefinition.suihama, acquisitionMode: mode
                    ).count == type.requiredGridCells
                }
                .prefix(5)
            return Array(options).compactMap { plot in
                openingForecast(
                    on: plot, type: type, mode: mode, stock: stock,
                    hiresSalesperson: hiresSalesperson, hiresManager: hiresManager
                ).map { OpeningCandidate(plot: plot, forecast: $0) }
            }.max { $0.forecast.expected.monthlyGain < $1.forecast.expected.monthlyGain }
        }
    }

    func openingForecast(
        on plot: LandPlot,
        type: StoreType,
        mode: AcquisitionMode,
        stock: Int,
        hiresSalesperson: Bool,
        hiresManager: Bool
    ) -> GrowthForecast? {
        let footprint = footprintPlots(startingAt: plot, type: type, mode: mode)
        guard footprint.count == type.requiredGridCells else { return nil }
        let store = Store(
            name: "", plotID: plot.id, plotIDs: footprint.map(\.id), type: type, acquisition: mode,
            inventory: assumedInventory(in: plot.district, count: stock)
        )
        let present = planningEntrants
        let rent = mode == .lease ? footprint.reduce(0) { $0 + $1.monthlyRent } : 0
        let salesperson = hiresSalesperson ? salespersonOutlook : (salary: 0, capacity: 0)
        let manager = hiresManager ? managerOutlook : (salary: 0, capacity: 0)
        let unmanaged = stores.filter { $0.manager == nil }.count
        let addedOversight = hiresManager
            ? 0 : Self.oversightEffort(unmanagedStores: unmanaged + 1) - Self.oversightEffort(unmanagedStores: unmanaged)
        return growthForecast(
            investment: totalBuildCost(for: footprint, type: type, mode: mode),
            weeks: type.constructionMonths,
            premisesCost: Int((Double(type.monthlyFixedCost) * economicCostMultipliers.storeOverhead).rounded()) + rent,
            addedStock: stock,
            payroll: salesperson.salary + manager.salary,
            addedCapacity: salesperson.capacity + manager.capacity - addedOversight,
            present: present,
            before: present,
            after: present + [MarketEntrant(store: store, plot: plot, displayedStock: stock)]
        )
    }

    /// 大型化の効果は、今の広さで展示枠を埋めきった場合との差で測る。
    /// 改装しなくても在庫を増やすだけで得られる分は、投資の成果に数えない。
    func expansionForecast(
        storeID: UUID,
        to type: StoreType,
        stock: Int,
        hiresSalesperson: Bool
    ) -> GrowthForecast? {
        guard let quote = renovationQuote(for: storeID, to: type), quote.obstacle == nil else { return nil }
        let present = planningEntrants
        guard let index = present.firstIndex(where: { $0.store.id == storeID }) else { return nil }
        let current = present[index]
        var store = current.store
        if current.displayedStock == 0, stock > 0 {
            store.inventory = assumedInventory(in: current.plot.district, count: stock)
        }
        var before = present
        before[index] = MarketEntrant(store: store, plot: current.plot, displayedStock: min(stock, store.type.capacity))
        var after = present
        after[index] = MarketEntrant(store: store, plot: current.plot, displayedStock: stock)
        let salesperson = hiresSalesperson ? salespersonOutlook : (salary: 0, capacity: 0)
        return growthForecast(
            investment: quote.cost,
            weeks: quote.weeks,
            premisesCost: quote.monthlyCostIncrease,
            addedStock: max(0, stock - current.displayedStock),
            payroll: salesperson.salary,
            addedCapacity: salesperson.capacity,
            present: present,
            before: before,
            after: after
        )
    }

    /// 専門店に育てたときの効果を、今の方針と設備を続けた場合との差で測る。
    /// 持ち込み改造の件数と代金は、毎週の依頼を作る計算と同じものを使う。
    func specialtyForecast(
        storeID: UUID,
        shop: SpecialtyShop,
        stock: Int,
        technicians: Int
    ) -> SpecialtyForecast? {
        guard let store = stores.first(where: { $0.id == storeID }), store.isOperational,
              let district = plot(id: store.plotID)?.district,
              shop.facility.minimumGridCells <= store.plotIDs.count else { return nil }
        let progress = specialtyProgress(for: store, shop: shop)
        let hired = max(0, technicians - store.employees.filter { $0.assignment == .service }.count)
        let technician = technicianOutlook

        var prepared = store
        prepared.marketPolicy = focused(store.marketPolicy, on: shop)
        prepared.facilities.insert(shop.facility)
        if let technician { prepared.employees += Array(repeating: technician, count: hired) }
        let product = specialtyProduct(of: shop, at: prepared)
        var certified = prepared
        certified.expertise.productization[brandProjectKind(for: product), default: 0] = max(
            Double(shop.requiredExpertise), prepared.expertise.project(brandProjectKind(for: product))
        )

        let pool = referralModelPool(for: product, store: prepared)
        guard !pool.isEmpty else { return nil }
        let draws = (0..<36).map {
            drawCustomizationOrder(for: product, from: pool, store: certified, district: district, seed: 23_123 + $0 * 97)
        }
        let orderGross = draws.reduce(0) { $0 + $1.terms.revenue - $1.terms.cost } / draws.count
        let averageWork = Double(draws.reduce(0) { $0 + $1.terms.work }) / Double(draws.count)
        // 1件に投入できる週の工数には上限がある。
        let averageWeeks = draws.reduce(0.0) {
            $0 + (Double($1.terms.work) / Double(GameTuning.Specialty.weeklyWorkLimitPerProject)).rounded(.up) + Double($1.kind.completionInspectionWeeks)
        } / Double(draws.count)
        let nicheBuyers = typicalWeeklyBuyers(in: district)
            * shop.productKinds.reduce(0.0) { $0 + baseNicheDemandShare(for: $1, in: district) }
        let visitShare = visitShare(for: store, in: district)

        func outlook(_ store: Store, tier: Int, stock: Int) -> (orders: Double, sales: Double, isShorthanded: Bool) {
            // 用途が合い、専門の車が並ぶ店ほど選ばれやすい。客の行き先を決める計算と同じ倍率。
            let appeal = GameTuning.Visits.purposeMultiplier.matching
                * (1 + min(GameTuning.Visits.nicheMaximumStockLift, Double(stock) * GameTuning.Visits.nicheLiftPerMatchingCar))
            let localBuyers = nicheBuyers * visitShare * appeal / (1 + visitShare * (appeal - 1))
            let sales = min(
                Double(stock),
                (localBuyers + Double(tier)) * 4 * (GameTuning.Closing.forecastSpecialtyChance + shop.closeBonus(tier: tier))
            )
            let readiness = specialtyReadiness(for: store, productKind: product)
            guard store.facilities.contains(shop.facility), readiness >= GameTuning.Specialty.orderMinimumReadiness,
                  specialtyReferralProduct(for: store) == product else { return (0, sales, false) }
            let wanted = 4 * expectedCustomizationOrders(
                for: product, in: district, weeklyBuyers: typicalWeeklyBuyers(in: district),
                readiness: readiness, trend: 1, tier: tier
            )
            let labor = store.employees.reduce(0) { $0 + ($1.assignment == .service ? $1.weeklyWorkCapacity : 0) }
            // 店頭に並べる車の改装は外注でも費用を回収できるので、工房は持ち込みに充てる。
            let laborLimit = Double(labor * 4) / averageWork
            let bayLimit = Double(store.bays(for: shop.projects[0]) * 4) / averageWeeks
            return (min(wanted, laborLimit, bayLimit), sales, laborLimit < min(wanted, bayLimit) * 0.95)
        }

        let displayed = store.inventory.reduce(0) {
            shop.productKinds.contains(marketProductKind(for: $1)) && !$1.isInWorkshop && !$1.isReserved ? $0 + $1.count : $0
        }
        let categories = specialtyCategories(for: shop)
        let baseCost = Double(categories.reduce(0) { $0 + $1.purchaseCost }) / Double(categories.count)
        let retail = retailGrossPerCar
        // 改装車は普通の車の粗利に、仕上げに応じた上乗せがつく。旧車は市場価格の幅で見積もる。
        let saleGross = shop == .classic
            ? Int(baseCost * segmentMarginRate(for: product))
            : Int(Double(retail.amount) * GameTuning.Pricing.forecastCustomizedGrossMultiplier)
        func gross(_ outlook: (orders: Double, sales: Double, isShorthanded: Bool)) -> Double {
            outlook.orders * Double(orderGross) + outlook.sales * Double(saleGross)
        }

        let now = outlook(store, tier: progress.tier, stock: displayed)
        let beforeCertification = outlook(prepared, tier: progress.tier, stock: stock)
        let planned = outlook(certified, tier: max(1, progress.tier), stock: stock)
        let addedJobs = max(0, planned.orders + planned.sales - now.orders - now.sales)
        let addedGross = gross(planned) - gross(now)
        let needsFacility = !store.facilities.contains(shop.facility)
        let addedStock = max(0, stock - displayed)
        let present = planningEntrants
        let visitors = present.reduce(0.0) {
            $0 + expectedWeeklyVisits(to: $1, among: present, pool: typicalWeeklyBuyers)
        } * GameTuning.Visits.visitRealization
        let growth = GrowthForecast(
            investment: needsFacility ? shop.facility.installationCost : 0,
            weeks: 0,
            addedStock: addedStock,
            addedStockCost: Int(Double(addedStock) * baseCost * segmentCapitalMultiplier(for: product)),
            premisesCost: needsFacility ? shop.facility.monthlyCost : 0,
            payroll: hired * (technician?.monthlySalary ?? 0),
            grossPerCar: addedJobs > 0 ? Int((addedGross / addedJobs).rounded()) : orderGross,
            usesRecordedGross: retail.isRecorded,
            weeklyVisitorsBefore: visitors,
            weeklyVisitorsAfter: visitors + Double(max(1, progress.tier) - progress.tier),
            addedMonthlySales: addedJobs,
            stockOnlySales: 0,
            errorRate: min(0.60, (leadResearchStoreID.map(marketForecastErrorRate(for:)) ?? 0.25) * 2),
            lacksSalesCapacity: planned.isShorthanded
        )
        return SpecialtyForecast(
            growth: growth,
            monthlyOrders: planned.orders,
            orderGross: orderGross,
            monthlySales: planned.sales,
            saleGross: saleGross,
            gainBeforeCertification: Int((gross(beforeCertification) - gross(now)).rounded()) - growth.monthlyCostIncrease,
            weeksToCertification: weeksToCertification(
                progress,
                recentSales: shop.productKinds.map { specialtyBrandProfile(for: store, productKind: $0).recentSales }.max() ?? 0,
                weeklyOrders: beforeCertification.orders / 4,
                weeklySales: beforeCertification.sales / 4
            )
        )
    }

    /// 今いる固定客が、これから数週間の車検と点検で生む粗利の見込み。
    private func expectedServiceGrossProfit(for store: Store, weeks: Int) -> Int {
        let returnRates = [false, true].map(store.inspectionReturnRate(hadCheckup:))
        let total = store.customers.reduce(0.0) { result, customer in
            let isPremium = isPremiumVehicle(customer.modelID)
            if customer.inspectionTurn - turn <= weeks {
                let ticket = ServiceTicket.inspection(customer.category, isPremium: isPremium)
                return result + returnRates[customer.hadCheckup ? 1 : 0] * (1 - customer.replacementRate)
                    * Double(store.handlesInspections ? ticket.gross : ticket.outsourced.gross)
            }
            guard store.handlesInspections, (1...weeks).contains(where: { customer.isCheckupDue(at: turn + $0) }) else { return result }
            let ticket = ServiceTicket.checkup(customer.category, isPremium: isPremium)
            return result + store.carePlan.checkupRate * Double(ticket.gross)
        }
        return Int(total.rounded())
    }

    /// 固定客を育てたときの効果を、今の体制を続けた場合との差で測る。
    /// 毎週の車検と同じ割合を使い、10年先までの来店を期待値で積み上げる。
    func afterServiceForecast(
        storeID: UUID,
        care: CustomerCarePlan,
        technicians: Int,
        installsWorkshop: Bool
    ) -> AfterServiceForecast? {
        guard let store = stores.first(where: { $0.id == storeID }), store.isOperational else { return nil }
        let hired = max(0, technicians - store.headcount(.service))
        let technician = inspectionTechnicianOutlook
        let needsWorkshop = installsWorkshop && !store.facilities.contains(.serviceWorkshop)
        var planned = store
        planned.carePlan = care
        if needsWorkshop { planned.facilities.insert(.serviceWorkshop) }
        if let technician { planned.employees += Array(repeating: technician, count: hired) }

        let retail = retailGrossPerCar
        let pace = weeklySalesPace(of: store)
        let now = afterServiceOutlook(for: store, weeklySales: pace, grossPerSale: retail.amount)
        let next = afterServiceOutlook(for: planned, weeklySales: pace, grossPerSale: retail.amount)
        let gains = zip(next, now).map { $0.gross - $1.gross }
        let thirdYear = 24..<36
        func average(_ months: [AfterServiceMonth], _ value: (AfterServiceMonth) -> Double) -> Double {
            months[thirdYear].reduce(0) { $0 + value($1) } / Double(thirdYear.count)
        }
        // 提携工場へ回す車検は紹介料だけなので、自社で受ける計画では件数に数えない。
        func jobs(_ month: AfterServiceMonth) -> Double {
            month.inspections + month.checkups + month.replacementSales
                + (planned.handlesInspections ? 0 : month.outsourcedInspections)
        }
        let addedJobs = average(next, jobs) - average(now, jobs)
        let addedGross = gains[thirdYear].reduce(0, +) / Double(thirdYear.count)
        let payroll = hired * (technician?.monthlySalary ?? 0)
        let premisesCost = planned.overheadMonthlyCost - store.overheadMonthlyCost
        let customers = average(next) { $0.customers }
        let tickets = averageTickets(at: store, handled: planned.handlesInspections)
        let checkupShare = planned.handlesInspections ? 1 - pow(1 - care.checkupRate, Double(GameTuning.LoyalCustomers.checkupLeads.count)) : 0
        let growth = GrowthForecast(
            investment: needsWorkshop ? StoreFacility.serviceWorkshop.installationCost : 0,
            weeks: 0,
            addedStock: 0,
            addedStockCost: 0,
            premisesCost: premisesCost,
            payroll: payroll,
            grossPerCar: abs(addedJobs) > 0.01 ? Int((addedGross / addedJobs).rounded()) : 0,
            usesRecordedGross: retail.isRecorded,
            weeklyVisitorsBefore: 0,
            weeklyVisitorsAfter: 0,
            addedMonthlySales: addedJobs,
            stockOnlySales: 0,
            errorRate: min(0.60, (leadResearchStoreID.map(marketForecastErrorRate(for:)) ?? 0.25) * 2),
            lacksSalesCapacity: planned.handlesInspections && average(next) { $0.outsourcedInspections } > 0.25,
            grossByMonth: gains
        )
        return AfterServiceForecast(
            growth: growth,
            years: (1...5).map { year in
                let months = (year - 1) * 12..<year * 12
                return .init(
                    year: year,
                    customers: Int(next[year * 12 - 1].customers.rounded()),
                    gross: Int((next[months].reduce(0) { $0 + $1.gross } / 12).rounded()),
                    addedGross: Int((gains[months].reduce(0, +) / 12).rounded())
                )
            },
            monthlyInspections: average(next) { $0.inspections + $0.outsourcedInspections },
            monthlyCheckups: average(next) { $0.checkups },
            monthlyReplacements: average(next) { $0.replacementSales },
            inspectionGross: Int(tickets.inspection.rounded()),
            checkupGross: Int(tickets.checkup.rounded()),
            returnRate: planned.inspectionReturnRate(hadCheckup: false) * (1 - checkupShare)
                + planned.inspectionReturnRate(hadCheckup: true) * checkupShare,
            handlesInspections: planned.handlesInspections,
            breakEvenCustomers: addedGross > 0 && customers > 0
                ? Int((Double(premisesCost + payroll) / (addedGross / customers)).rounded(.up)) : nil
        )
    }

    private struct AfterServiceMonth {
        var inspections = 0.0
        var outsourcedInspections = 0.0
        var checkups = 0.0
        var replacementSales = 0.0
        var gross = 0.0
        var customers = 0.0
    }

    /// 固定客が乗る車から見た、車検と点検1件の粗利。客がまだ少ない店は在庫の車種で見積もる。
    private func averageTickets(at store: Store, handled: Bool) -> (inspection: Double, checkup: Double) {
        var cars = store.customers.map { ($0.category, isPremiumVehicle($0.modelID)) }
        if cars.count < 5 { cars += store.inventory.filter { $0.count > 0 }.map { ($0.category, isPremiumVehicle($0.modelID)) } }
        if cars.isEmpty { cars = [(.compact, false)] }
        let inspection = cars.reduce(0) {
            let ticket = ServiceTicket.inspection($1.0, isPremium: $1.1)
            return $0 + (handled ? ticket.gross : ticket.outsourced.gross)
        }
        let checkup = handled ? cars.reduce(0) { $0 + ServiceTicket.checkup($1.0, isPremium: $1.1).gross } : 0
        return (Double(inspection) / Double(cars.count), Double(checkup) / Double(cars.count))
    }

    /// 直近12週の販売ペース。実績が短いうちは、週1台を4週分混ぜて振れを抑える。
    private func weeklySalesPace(of store: Store) -> Double {
        let results = reports.prefix(12).flatMap(\.storeResults).filter {
            $0.storeID == store.id && ($0.revenue != 0 || $0.operatingProfit != 0)
        }
        return Double(results.reduce(4) { $0 + $1.sales }) / Double(results.count + 4)
    }

    private func afterServiceOutlook(for store: Store, weeklySales: Double, grossPerSale: Int) -> [AfterServiceMonth] {
        let interval = GameTuning.LoyalCustomers.inspectionInterval
        let remaining = GameTuning.LoyalCustomers.remainingInspection
        let rates = GameTuning.LoyalCustomers.replacementRates
        let handled = store.handlesInspections
        let tickets = averageTickets(at: store, handled: handled)
        let labor = handled
            ? Double(store.employees.reduce(0) { $0 + ($1.assignment == .service ? $1.weeklyWorkCapacity : 0) }) : 0
        let returnRates = [false, true].map(store.inspectionReturnRate(hadCheckup:))
        let checkupRate = store.carePlan.checkupRate
        // 車検を重ねた回数ごとに、車検までの残り週数で客を並べる。次の車検までに点検を受けた客は別に数える。
        var waiting = rates.map { _ in Array(repeating: 0.0, count: interval + 1) }
        var checked = waiting
        for customer in store.customers {
            let level = min(customer.inspections, rates.count - 1)
            let week = min(interval, max(1, customer.inspectionTurn - turn))
            if customer.hadCheckup { checked[level][week] += 1 } else { waiting[level][week] += 1 }
        }
        var months: [AfterServiceMonth] = []
        for _ in 0..<120 {
            var month = AfterServiceMonth()
            for _ in 0..<4 {
                var inspected = Array(repeating: 0.0, count: rates.count)
                var sales = weeklySales
                var checkups = 0.0
                for level in rates.indices {
                    waiting[level].removeFirst()
                    checked[level].removeFirst()
                    waiting[level].append(0)
                    checked[level].append(0)
                    let returned = waiting[level][0] * returnRates[0] + checked[level][0] * returnRates[1]
                    waiting[level][0] = 0
                    checked[level][0] = 0
                    inspected[level] = returned * (1 - rates[level])
                    let replaced = returned * rates[level] * GameTuning.Closing.forecastReturningCustomerChance
                    month.replacementSales += replaced
                    sales += replaced
                    guard handled else { continue }
                    for lead in GameTuning.LoyalCustomers.checkupLeads {
                        let first = waiting[level][lead] * checkupRate
                        checkups += first + checked[level][lead] * checkupRate
                        waiting[level][lead] -= first
                        checked[level][lead] += first
                    }
                }
                let inspections = inspected.reduce(0, +)
                let inHouse = min(inspections, max(0, labor - checkups) / Double(GameTuning.LoyalCustomers.inspectionWork))
                month.inspections += inHouse
                month.outsourcedInspections += inspections - inHouse
                month.checkups += checkups
                month.gross += inHouse * tickets.inspection
                    + (inspections - inHouse) * Double(GameTuning.LoyalCustomers.referralFee)
                    + checkups * tickets.checkup
                for level in rates.indices {
                    waiting[min(level + 1, rates.count - 1)][interval] += inspected[level]
                }
                for week in remaining { waiting[0][week] += sales / Double(remaining.count) }
            }
            month.gross += month.replacementSales * Double(grossPerSale)
            month.customers = (waiting + checked).reduce(0) { $0 + $1.reduce(0, +) }
            months.append(month)
        }
        return months
    }

    /// 設備と人をそろえた後、今の見込みのペースで認定の条件が満ちるまでの週数。
    private func weeksToCertification(
        _ progress: SpecialtyProgress,
        recentSales: Int,
        weeklyOrders: Double,
        weeklySales: Double
    ) -> Int? {
        guard !progress.isCertified else { return 0 }
        func remaining(_ kind: SpecialtyRequirement.Kind) -> Double {
            progress.requirements.first { $0.kind == kind }.map { Double(max(0, $0.target - $0.current)) } ?? 0
        }
        // 内製1件で店と会社の技術が伸びる。販売する車の改装も数える。
        let expertisePerProject = GameTuning.Specialty.totalExpertisePerInHouseProject
        let weeklyProjects = weeklyOrders + weeklySales
        func salesPoints(after week: Int) -> Double {
            let kept = Double(recentSales) * max(0, 1 - Double(week) / Double(GameTuning.Specialty.recognitionSalesWeeks))
            return min(
                GameTuning.Specialty.recognitionMaximumFromSales,
                (kept + weeklySales * Double(min(GameTuning.Specialty.recognitionSalesWeeks, week))) * GameTuning.Specialty.recognitionPerSale
            )
        }
        return (1...96).first { week in
            let projects = weeklyProjects * Double(week)
            let sales = weeklySales * Double(week)
            let recognition = projects * expertisePerProject * GameTuning.Specialty.recognitionPerExpertise
                + salesPoints(after: week) - salesPoints(after: 0)
            return projects >= remaining(.projects) && projects * expertisePerProject >= remaining(.expertise)
                && sales >= remaining(.sales) && recognition >= remaining(.recognition)
        }
    }

    /// 今週の求人で整備の腕がもっとも良い人を、整備担当にした場合の姿。
    var technicianOutlook: StoreEmployee? {
        var person = stores.first.flatMap { employeeCandidates(for: $0.id).max { $0.serviceSkill < $1.serviceSkill } }
        person?.assignment = .service
        return person
    }

    /// 今週の求人で、月給の割にもっとも多くの工数をこなす整備士。車検と点検には、改装ほどの腕は要らない。
    private var inspectionTechnicianOutlook: StoreEmployee? {
        let candidates = (stores.first.map { employeeCandidates(for: $0.id) } ?? []).filter { $0.serviceSkill >= 60 }
        // 今週の整備士をもう雇っていれば、社内の整備士と同じ条件で見積もる。
        let people = candidates.isEmpty ? stores.flatMap(\.employees).filter { $0.serviceSkill >= 60 } : candidates
        return people.map {
            var person = $0
            person.assignment = .service
            return person
        }.max { $0.weeklyWorkCapacity * $1.monthlySalary < $1.weeklyWorkCapacity * $0.monthlySalary }
    }

    /// 採用候補の平均から見た、販売担当1名分の月給と週の工数。
    private var salespersonOutlook: (salary: Int, capacity: Int) {
        let candidates = stores.first.map { employeeCandidates(for: $0.id) } ?? []
        guard !candidates.isEmpty else { return (0, 0) }
        return (
            candidates.reduce(0) { $0 + $1.monthlySalary } / candidates.count,
            candidates.reduce(0) { $0 + employeeWeeklyWorkCapacity(for: $1, assignment: .sales) } / candidates.count
        )
    }

    /// 今週の求人で統率がもっとも高い人を店長にした場合の、手当込みの月給と接客に回せる工数。
    var managerOutlook: (salary: Int, capacity: Int) {
        guard var manager = stores.first.flatMap({
            employeeCandidates(for: $0.id).max { $0.managementSkill < $1.managementSkill }
        }) else { return (0, 0) }
        manager.assignment = .manager
        return (manager.monthlyPay, manager.weeklyWorkCapacity - ManagerDuty.routineEffort)
    }

    /// 地区で売れ筋の3車種をそろえた想定在庫。
    private func assumedInventory(in kind: DistrictKind, count: Int) -> [InventoryBatch] {
        let categories = recommendedCategories(for: kind).prefix(3)
        return categories.enumerated().compactMap { offset, category in
            let units = count / categories.count + (offset < count % categories.count ? 1 : 0)
            guard units > 0 else { return nil }
            return InventoryBatch(modelID: "", category: category, count: units, modelYear: year - 3, mileage: 40_000, acquiredTurn: turn)
        }
    }

    /// 建設中の店も開店後の姿で数え、続けて投資するときの客の取り合いを見落とさない。
    private var planningEntrants: [MarketEntrant] {
        stores.compactMap { store in
            guard !store.isOperational, let plot = plot(id: store.plotID) else { return marketEntrant(store) }
            var opened = store
            opened.inventory = assumedInventory(in: plot.district, count: Self.plannedOpeningStock)
            return marketEntrant(opened)
        }
    }

    /// 来店1人あたりの成約率。直近12週の実績に、標準の18%を4週分混ぜて振れを抑える。
    private func visitCloseRate(for storeID: UUID?, weeklyVisits: Double) -> Double {
        let standard = GameTuning.Closing.forecastVisitChance
        guard weeklyVisits > 0 else { return standard }
        let results = reports.prefix(12).flatMap { report in
            report.storeResults.filter {
                (storeID == nil || $0.storeID == storeID) && ($0.revenue != 0 || $0.operatingProfit != 0)
            }
        }
        let storeCount = storeID == nil ? max(1, stores.filter(\.isOperational).count) : 1
        let weeks = Double(results.count) / Double(storeCount)
        let sales = Double(results.reduce(0) { $0 + $1.sales })
        let blendWeeks = GameTuning.Closing.forecastVisitChanceBlendWeeks
        let rate = (sales + standard * weeklyVisits * blendWeeks) / (weeklyVisits * (weeks + blendWeeks))
        return min(GameTuning.Closing.forecastVisitMaximumChance, max(GameTuning.Closing.forecastVisitMinimumChance, rate))
    }

    /// 店頭での1台あたり粗利。直近12週に3台以上売れていれば実績、なければ在庫の売値から見積もる。
    private var retailGrossPerCar: (amount: Int, isRecorded: Bool) {
        let gross = reports.prefix(12).flatMap(\.vehicleTransactions).compactMap { record -> (count: Int, gross: Int)? in
            guard case .sale(_, _, _, _, _, _, _, _, let count, let detail) = record,
                  !["AA出品", "法人一括販売"].contains(detail.channel) else { return nil }
            return (count, detail.grossProfit)
        }
        let units = gross.reduce(0) { $0 + $1.count }
        if units >= 3 { return (gross.reduce(0) { $0 + $1.gross } / units, true) }
        let margins = stores.flatMap { store -> [Int] in
            guard let plot = plot(id: store.plotID) else { return [] }
            return store.inventory.filter { $0.count > 0 && !$0.isInWorkshop }.map {
                saleQuote(for: $0, store: store, district: plot.district).price - $0.averageCost
            }
        }
        if !margins.isEmpty { return (margins.reduce(0, +) / margins.count, false) }
        return (averageStockCost / GameTuning.Pricing.forecastGrossDivisorOfStockCost, false)
    }

    private var averageStockCost: Int {
        let inventory = stores.flatMap(\.inventory)
        let units = inventory.reduce(0) { $0 + $1.count }
        guard units > 0 else {
            return stores.first.flatMap { plot(id: $0.plotID) }
                .flatMap { recommendedCategories(for: $0.district).first?.purchaseCost } ?? VehicleCategory.compact.purchaseCost
        }
        return inventory.reduce(0) { $0 + $1.averageCost * $1.count } / units
    }

    private func growthForecast(
        investment: Int,
        weeks: Int,
        premisesCost: Int,
        addedStock: Int,
        payroll: Int,
        addedCapacity: Int,
        present: [MarketEntrant],
        before: [MarketEntrant],
        after: [MarketEntrant]
    ) -> GrowthForecast {
        func visits(_ entrants: [MarketEntrant]) -> [Double] {
            entrants.map { expectedWeeklyVisits(to: $0, among: entrants, pool: typicalWeeklyBuyers) * GameTuning.Visits.visitRealization }
        }
        let visitsNow = visits(present)
        let visitsBefore = visits(before)
        let visitsAfter = visits(after)
        let companyRate = visitCloseRate(for: nil, weeklyVisits: visitsNow.reduce(0, +))
        let rates = Dictionary(uniqueKeysWithValues: zip(present, visitsNow).map {
            ($0.store.id, $0.store.isOperational ? visitCloseRate(for: $0.store.id, weeklyVisits: $1) : companyRate)
        })
        // 来店と同じく、建設中の店も開店後の姿で数える。
        let currentCapacity = Self.ownerBaseWorkCapacity
            - Self.oversightEffort(unmanagedStores: stores.filter { $0.manager == nil }.count)
            + stores.reduce(0) { $0 + staffSalesWorkCapacity(of: $1) }

        // 商談の工数が足りない分は接客できず、販売にならない。
        func outlook(_ entrants: [MarketEntrant], _ visits: [Double], extraCapacity: Int) -> (sales: Double, handled: Double) {
            let workload = zip(entrants, visits).reduce(0.0) { result, item in
                let stock = item.0.store.inventory.filter { $0.count > 0 }
                let units = stock.reduce(0) { $0 + $1.count }
                let effort = units > 0
                    ? Double(stock.reduce(0) { $0 + salesWorkEffort(for: $1.category) * $1.count }) / Double(units)
                    : 1.5
                return result + item.1 * effort
            }
            let capacity = Double(max(0, currentCapacity + extraCapacity))
            let handled = min(1, capacity / max(1, workload))
            let sales = zip(entrants, visits).reduce(0.0) { result, item in
                let rate = rates[item.0.store.id] ?? companyRate
                return result + min(Double(item.0.displayedStock), item.1 * 4 * rate * handled)
            }
            return (sales, handled)
        }
        let now = outlook(present, visitsNow, extraCapacity: 0)
        let unchanged = outlook(before, visitsBefore, extraCapacity: 0)
        let planned = outlook(after, visitsAfter, extraCapacity: addedCapacity)
        let weeklyError = leadResearchStoreID.map(marketForecastErrorRate(for:)) ?? 0.25
        let gross = retailGrossPerCar
        return GrowthForecast(
            investment: investment,
            weeks: weeks,
            addedStock: addedStock,
            addedStockCost: addedStock * averageStockCost,
            premisesCost: premisesCost,
            payroll: payroll,
            grossPerCar: gross.amount,
            usesRecordedGross: gross.isRecorded,
            weeklyVisitorsBefore: visitsBefore.reduce(0, +),
            weeklyVisitorsAfter: visitsAfter.reduce(0, +),
            addedMonthlySales: max(0, planned.sales - unchanged.sales),
            stockOnlySales: max(0, unchanged.sales - now.sales),
            // 投資の回収は先の長い予測なので、週次予測の2倍の誤差を見込む。
            errorRate: min(0.60, weeklyError * 2),
            lacksSalesCapacity: planned.handled < 0.95
        )
    }

    func breakEvenSales(
        for plot: LandPlot,
        type: StoreType,
        mode: AcquisitionMode,
        facilities: Set<StoreFacility> = []
    ) -> Int {
        let footprint = footprintPlots(startingAt: plot, type: type, mode: mode)
        let cells = footprint.count == type.requiredGridCells ? footprint : [plot]
        let occupancy: Int
        switch mode {
        case .lease:
            occupancy = cells.reduce(0) { $0 + $1.monthlyRent }
        case .purchase:
            occupancy = max(
                GameTuning.Pricing.breakEvenMinimumLandMonthlyCost,
                cells.reduce(0) { $0 + $1.price } / GameTuning.Pricing.breakEvenLandPriceDivisor
            )
        }
        let facilityCost = facilities.reduce(0) { $0 + $1.monthlyCost }
        let monthlyCost = type.monthlyFixedCost + facilityCost + occupancy + GameTuning.Pricing.breakEvenOtherMonthlyCost
        return max(3, Int(ceil(Double(monthlyCost) / GameTuning.Pricing.breakEvenGrossPerCar)))
    }
}
