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

    /// 今後4週間の来店数。1週目は実際に来ている客、2週目からは、週ごとの振れをならした見込みに、その週の季節を掛ける。
    func expectedFourWeekVisits(to store: Store) -> Int {
        guard let entrant = marketEntrant(store) else { return store.buyerArrivalsThisWeek }
        let weekly = expectedWeeklyVisits(to: entrant, among: operatingEntrants, pool: typicalWeeklyBuyers)
            * GameTuning.Visits.visitRealization
        let laterSeasons = (1...3).reduce(0.0) {
            $0 + buyerSeasonIndex(in: weekOfMonth + $1 > 4 ? month % 12 + 1 : month)
        }
        return store.buyerArrivalsThisWeek + Int((weekly * laterSeasons).rounded())
    }

    /// 入庫待ちの車が、店に着いたときの姿。
    private func arrivedVehicle(_ shipment: InboundShipment) -> InventoryBatch {
        InventoryBatch(
            modelID: shipment.modelID ?? "", category: shipment.category, count: shipment.count,
            averageCost: shipment.unitCost, quality: shipment.quality, modelYear: shipment.modelYear ?? year,
            mileage: shipment.mileage ?? 0, acquiredTurn: shipment.acquiredTurn, condition: shipment.condition,
            fault: shipment.fault
        )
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
            GameTuning.Closing.forecastBaseChance + skillLift + pricing + reputationCloseAdjustment(for: store)))
        let closeLow = max(0, fit * conversion - GameTuning.Closing.forecastLowMargin)
        let closeHigh = min(GameTuning.Closing.maximumChance, fit * conversion + GameTuning.Closing.forecastHighMargin)
        let salesLow = min(sellableUnits, Int((Double(meetings) * closeLow).rounded(.down)))
        let salesHigh = min(sellableUnits, Int((Double(meetings) * closeHigh).rounded(.up)))

        let currentPriceTotal = currentQuotes.reduce(0) { $0 + $1.price * $1.count }
        let currentMarginTotal = currentQuotes.reduce(0) { $0 + $1.margin * $1.count }
        // 入庫待ちの車も、店に並べたときの値札で見積もる。
        let incomingQuotes = incoming.map { shipment -> (price: Int, margin: Int, count: Int) in
            let quote = saleQuote(for: arrivedVehicle(shipment), store: store, district: plot.district)
            let price = Int(Double(quote.price) * (1 - discount))
            return (price, price - shipment.unitCost, shipment.count)
        }
        let incomingPriceTotal = incomingQuotes.reduce(0) { $0 + $1.price * $1.count }
        let incomingMarginTotal = incomingQuotes.reduce(0) { $0 + $1.margin * $1.count }
        let pricedUnits = currentUnits + incomingUnits
        // 売れる車がなければ販売は0台なので、値段も0でよい。
        let averagePrice = (currentPriceTotal + incomingPriceTotal) / max(1, pricedUnits)
        let averageMargin = (currentMarginTotal + incomingMarginTotal) / max(1, pricedUnits)
        let grossProfitLow = salesLow * averageMargin
        let grossProfitHigh = salesHigh * averageMargin
        let fourWeekCashExpenses = monthlyPersonnelCost(for: store) + monthlyRent(for: store) + store.advertising
            + monthlyOverheadCost(for: store)
        let fourWeekDepreciation = depreciationCost(of: store, weeks: 4)
        // 社員に売らせない車は、社長が売るので歩合が付かない。
        let commissionPerSale = expectedCommissionPerSale(
            at: store, weeklyWorkCapacity: weeklySalesWorkCapacity,
            stock: currentQuotes.map { ($0.batch.isProtectedFromAutomaticSales ? 0 : $0.margin, $0.count) }
                + incomingQuotes.map { ($0.margin, $0.count) }
        )
        let commissionLow = Int((Double(salesLow) * commissionPerSale).rounded())
        let commissionHigh = Int((Double(salesHigh) * commissionPerSale).rounded())
        let serviceGrossProfit = expectedServiceGrossProfit(for: store, weeks: 4)
        let operatingProfitLow = grossProfitLow + serviceGrossProfit - fourWeekCashExpenses - fourWeekDepreciation - commissionLow
        let operatingProfitHigh = grossProfitHigh + serviceGrossProfit - fourWeekCashExpenses - fourWeekDepreciation - commissionHigh
        let endingCashLow = cash + salesLow * averagePrice + serviceGrossProfit - fourWeekCashExpenses - commissionLow
        let endingCashHigh = cash + salesHigh * averagePrice + serviceGrossProfit - fourWeekCashExpenses - commissionHigh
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
        let interest = monthlyInterest(on: debt)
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
        let marketing = advertisingEffect(for: store)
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

    /// その区画の店が1か月に売る台数の見込み。区画どうしを比べるために使う。
    /// 客数は週の振れと季節をならし、実際に来る割合と、来店1人あたりの成約率も、投資の試算と同じ数字を使う。
    func expectedMonthlySales(for plot: LandPlot, type: StoreType = .standard, marketPolicy: StoreMarketPolicy = StoreMarketPolicy()) -> Double {
        let share = store(at: plot.id).map(marketShare(for:)) ?? expectedShare(at: plot, type: type, marketPolicy: marketPolicy)
        return typicalWeeklyBuyers(in: plot.district) * 4 * share
            * GameTuning.Visits.visitRealization * GameTuning.Closing.forecastVisitChance
    }

    /// その区画に店を出したとき、地区の客のうち何割がその店を選ぶか。
    private func expectedShare(at plot: LandPlot, type: StoreType, marketPolicy: StoreMarketPolicy) -> Double {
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
        return candidateWeight / max(0.01, totalMarketWeight(in: plot.district) + candidateWeight)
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
        let present = salesPlan(of: planningEntrants)
        let rent = mode == .lease ? footprint.reduce(0) { $0 + $1.monthlyRent } : 0
        let hires = [hiresSalesperson ? salespersonOutlook : nil, hiresManager ? managerOutlook : nil].compactMap { $0 }
        var opened = present
        opened.entrants.append(MarketEntrant(store: store, plot: plot, displayedStock: expectedStock(of: stock)))
        opened.hires[store.id] = hires
        if !hiresManager { opened.unmanagedStores += 1 }
        return growthForecast(
            investment: totalBuildCost(for: footprint, type: type, mode: mode),
            weeks: type.constructionMonths,
            premisesCost: Int((Double(type.monthlyFixedCost) * economicCostMultipliers.storeOverhead).rounded()) + rent,
            addedStock: stock,
            present: present,
            before: present,
            after: opened,
            at: store.id
        )
    }

    /// 大型化の効果は、今の広さのまま在庫をそろえた場合との差で測る。
    /// 改装しなくても在庫を増やすだけで得られる分は、投資の成果に数えない。
    func expansionForecast(
        storeID: UUID,
        to type: StoreType,
        stock: Int,
        hiresSalesperson: Bool
    ) -> GrowthForecast? {
        guard let quote = renovationQuote(for: storeID, to: type), quote.obstacle == nil else { return nil }
        let present = salesPlan(of: planningEntrants)
        guard let index = present.entrants.firstIndex(where: { $0.store.id == storeID }) else { return nil }
        let current = present.entrants[index]
        var store = current.store
        if current.displayedStock == 0, stock > 0 {
            store.inventory = assumedInventory(in: current.plot.district, count: stock)
        }
        var before = present
        before.entrants[index] = MarketEntrant(
            store: store, plot: current.plot,
            displayedStock: expectedStock(of: min(stock, store.type.capacity), holding: current.displayedStock)
        )
        var after = present
        after.entrants[index] = MarketEntrant(
            store: store, plot: current.plot, displayedStock: expectedStock(of: stock, holding: current.displayedStock)
        )
        if hiresSalesperson, let salesperson = salespersonOutlook { after.hires[storeID] = [salesperson] }
        return growthForecast(
            investment: quote.cost,
            weeks: quote.weeks,
            premisesCost: quote.monthlyCostIncrease,
            addedStock: max(0, stock - current.displayedStock),
            present: present,
            before: before,
            after: after,
            at: storeID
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
        let retail = retailValue(at: store)
        let sale = saleOutlook(shop == .classic
            // 旧車は市場価格の幅で見積もる。
            ? RetailValue(
                price: baseCost * (1 + segmentMarginRate(for: product)), gross: baseCost * segmentMarginRate(for: product),
                isRecorded: retail.isRecorded
            )
            : convertedCarValue(of: draws.map { ($0.model, $0.kind, $0.grade) }, at: certified, buyingLike: retail), at: store)
        let saleGross = Int(sale.gross.rounded())
        func gross(_ outlook: (orders: Double, sales: Double, isShorthanded: Bool)) -> Double {
            outlook.orders * Double(orderGross) + outlook.sales * sale.gross
        }
        func net(_ outlook: (orders: Double, sales: Double, isShorthanded: Bool)) -> Double {
            gross(outlook) - outlook.sales * (sale.commission + claimCostPerSale)
        }

        let usualStock = expectedStock(of: stock, holding: displayed)
        let now = outlook(store, tier: progress.tier, stock: displayed)
        let beforeCertification = outlook(prepared, tier: progress.tier, stock: usualStock)
        let planned = outlook(certified, tier: max(1, progress.tier), stock: usualStock)
        let addedJobs = max(0, planned.orders + planned.sales - now.orders - now.sales)
        let addedGross = gross(planned) - gross(now)
        let needsFacility = !store.facilities.contains(shop.facility)
        let addedStock = max(0, stock - displayed)
        let addedUsualStock = max(0, usualStock - displayed)
        let unitCost = baseCost * segmentCapitalMultiplier(for: product)
        let investment = needsFacility ? shop.facility.installationCost : 0
        let present = planningEntrants
        let visitors = present.reduce(0.0) {
            $0 + expectedWeeklyVisits(to: $1, among: present, pool: typicalWeeklyBuyers)
        } * GameTuning.Visits.visitRealization
        let growth = GrowthForecast(
            investment: investment,
            weeks: 0,
            addedStock: addedStock,
            addedStockCost: Int(Double(addedStock) * unitCost),
            expectedStock: usualStock,
            premisesCost: monthlyOverheadCost(for: prepared) - monthlyOverheadCost(for: store),
            payroll: hired * (technician?.monthlySalary ?? 0),
            advertising: 0,
            interest: addedInterest(toFund: investment + Int(Double(addedUsualStock) * unitCost)),
            consignmentLoss: Int((Double(addedUsualStock) * consignmentLossPerStockedCar).rounded()),
            addedMonthlyGross: addedGross,
            commission: (planned.sales - now.sales) * sale.commission,
            claims: (planned.sales - now.sales) * claimCostPerSale,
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
            gainBeforeCertification: Int((net(beforeCertification) - net(now)).rounded()) - growth.monthlyCostIncrease,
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

        let retail = retailValue(at: store)
        let sale = saleOutlook(retail, at: store)
        let pace = weeklySalesPace(of: store)
        let now = afterServiceOutlook(for: store, weeklySales: pace, grossPerSale: sale.gross)
        let next = afterServiceOutlook(for: planned, weeklySales: pace, grossPerSale: sale.gross)
        let gains = zip(next, now).map { $0.gross - $1.gross }
        let salesCost = sale.commission + claimCostPerSale
        let netGains = zip(next, now).map { $0.gross - $1.gross - ($0.replacementSales - $1.replacementSales) * salesCost }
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
        let addedReplacements = average(next) { $0.replacementSales } - average(now) { $0.replacementSales }
        let investment = needsWorkshop ? StoreFacility.serviceWorkshop.installationCost : 0
        let customers = average(next) { $0.customers }
        let tickets = averageTickets(at: store, handled: planned.handlesInspections)
        let checkupShare = planned.handlesInspections ? 1 - pow(1 - care.checkupRate, Double(GameTuning.LoyalCustomers.checkupLeads.count)) : 0
        let growth = GrowthForecast(
            investment: investment,
            weeks: 0,
            addedStock: 0,
            addedStockCost: 0,
            expectedStock: 0,
            premisesCost: monthlyOverheadCost(for: planned) - monthlyOverheadCost(for: store),
            payroll: payroll,
            advertising: 0,
            interest: addedInterest(toFund: investment),
            consignmentLoss: 0,
            addedMonthlyGross: addedGross,
            commission: addedReplacements * sale.commission,
            claims: addedReplacements * claimCostPerSale,
            grossPerCar: abs(addedJobs) > 0.01 ? Int((addedGross / addedJobs).rounded()) : 0,
            usesRecordedGross: retail.isRecorded,
            weeklyVisitorsBefore: 0,
            weeklyVisitorsAfter: 0,
            addedMonthlySales: addedJobs,
            stockOnlySales: 0,
            errorRate: min(0.60, (leadResearchStoreID.map(marketForecastErrorRate(for:)) ?? 0.25) * 2),
            lacksSalesCapacity: planned.handlesInspections && average(next) { $0.outsourcedInspections } > 0.25,
            netGrossByMonth: netGains
        )
        return AfterServiceForecast(
            growth: growth,
            years: (1...5).map { year in
                let months = (year - 1) * 12..<year * 12
                return .init(
                    year: year,
                    customers: Int(next[year * 12 - 1].customers.rounded()),
                    gross: Int((next[months].reduce(0) { $0 + $1.gross } / 12).rounded()),
                    addedNetGross: Int((netGains[months].reduce(0, +) / 12).rounded())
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
            breakEvenCustomers: addedGross > growth.salesCost && customers > 0
                ? Int((Double(growth.monthlyCostIncrease) / ((addedGross - growth.salesCost) / customers)).rounded(.up)) : nil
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
        let sales = retailSales(weeks: 12).filter { $0.storeID == store.id }.count
        return Double(sales + 4) / Double(results.count + 4)
    }

    private func afterServiceOutlook(for store: Store, weeklySales: Double, grossPerSale: Double) -> [AfterServiceMonth] {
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
            month.gross += month.replacementSales * grossPerSale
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

    /// 接客をする社員1人分の、月給と、週に接客へ回せる工数。歩合は、当てはまる人たちの平均で見込む。
    struct SalesStaff {
        let salary: Int
        let capacity: Int
        let people: [StoreEmployee]

        func commission(onGrossProfit gross: Int) -> Double {
            Double(people.reduce(0) { $0 + $1.commission(onGrossProfit: gross) }) / Double(max(1, people.count))
        }
    }

    /// 採用候補の平均から見た、販売担当1名分。
    private var salespersonOutlook: SalesStaff? {
        let candidates = stores.first.map { employeeCandidates(for: $0.id) } ?? []
        guard !candidates.isEmpty else { return nil }
        return SalesStaff(
            salary: candidates.reduce(0) { $0 + $1.monthlySalary } / candidates.count,
            capacity: candidates.reduce(0) { $0 + employeeWeeklyWorkCapacity(for: $1, assignment: .sales) } / candidates.count,
            people: candidates
        )
    }

    /// 今週の求人で統率がもっとも高い人を、手当込みの月給で店長にした場合。
    var managerOutlook: SalesStaff? {
        guard var manager = stores.first.flatMap({
            employeeCandidates(for: $0.id).max { $0.managementSkill < $1.managementSkill }
        }) else { return nil }
        manager.assignment = .manager
        return SalesStaff(salary: manager.monthlyPay, capacity: salesWorkCapacity(of: manager), people: [manager])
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
            return marketEntrant(opened, displayedStock: expectedStock(of: Self.plannedOpeningStock))
        }
    }

    // MARK: 試算に使う実績

    /// 店頭で売れた1台。業者オークションへの出品と、まとめ売りは含まない。
    private struct RetailSale {
        let storeID: UUID
        let isByStaff: Bool
        let price: Int
        let gross: Int
    }

    private func retailSales(weeks: Int) -> [RetailSale] {
        reports.prefix(weeks).flatMap(\.vehicleTransactions).flatMap { record -> [RetailSale] in
            guard case .sale(_, _, let storeID, _, _, _, _, _, let count, let detail) = record,
                  !["AA出品", "法人一括販売"].contains(detail.channel) else { return [] }
            let sale = RetailSale(
                storeID: storeID, isByStaff: detail.channel == "営業担当販売", price: detail.salePrice, gross: detail.grossProfit
            )
            return Array(repeating: sale, count: count)
        }
    }

    /// 直近の週末ごとの在庫の台数。新しい週が先。台数は毎週の記録にないので、今の在庫から売買の記録をさかのぼる。
    func recentStockLevels(weeks: Int) -> [Int] {
        func sold(_ records: [VehicleTransactionRecord]) -> Int {
            records.reduce(0) {
                guard case .sale(_, _, _, _, _, _, _, _, let count, _) = $1 else { return $0 }
                return $0 + count
            }
        }
        // 会場で落札した車は、次の週に着く。
        func bought(_ records: [VehicleTransactionRecord], arrivingLater: Bool) -> Int {
            records.reduce(0) {
                guard case .acquisition(_, _, _, _, _, _, _, let count, let detail) = $1,
                      (detail.arrivalTurn != nil) == arrivingLater else { return $0 }
                return $0 + count
            }
        }
        // 今週の売買を戻すと、先週末の台数になる。出品中の車は、落札されるまで自社の在庫。
        var stock = stores.reduce(0) { $0 + $1.inventoryCount } + auctionConsignments.count
            + sold(pendingVehicleTransactions) - bought(pendingVehicleTransactions, arrivingLater: false)
        return reports.prefix(weeks).indices.map { index in
            defer {
                let earlier = index + 1 < reports.count ? reports[index + 1].vehicleTransactions : []
                stock += sold(reports[index].vehicleTransactions)
                    - bought(reports[index].vehicleTransactions, arrivingLater: false) - bought(earlier, arrivingLater: true)
            }
            return max(0, stock)
        }
    }

    /// 展示枠のうち、ふだん在庫で埋まっている割合。直近12週の実績に、目安を4週分混ぜて振れを抑える。
    var stockFillRate: Double {
        let guide = GameTuning.InvestmentForecast.stockFillRate
        let blendWeeks = GameTuning.InvestmentForecast.guideBlendWeeks
        let capacity = stores.reduce(0) { $1.isOperational ? $0 + $1.type.capacity : $0 }
        guard capacity > 0 else { return guide }
        let levels = recentStockLevels(weeks: 12)
        let filled = Double(levels.reduce(0, +)) / Double(capacity)
        return min(1, (filled + guide * blendWeeks) / (Double(levels.count) + blendWeeks))
    }

    /// 計画した台数のうち、ふだん店頭に並ぶと見込む台数。今ある台数より減るとは見ない。
    private func expectedStock(of planned: Int, holding current: Int = 0) -> Int {
        max(min(planned, current), Int((Double(planned) * stockFillRate).rounded()))
    }

    /// 在庫1台を1か月持つごとに、売れ残りを業者オークションへ出して失う額。直近48週の実績に、目安を4週分混ぜる。
    var consignmentLossPerStockedCar: Double {
        let guide = GameTuning.InvestmentForecast.consignmentLossPerStockedCar
        let levels = recentStockLevels(weeks: 48)
        let carWeeks = Double(levels.reduce(0, +))
        guard carWeeks > 0 else { return guide }
        let loss = reports.prefix(48).flatMap(\.vehicleTransactions).reduce(0) { total, record -> Int in
            guard case .sale(_, _, _, _, _, _, _, _, let count, let detail) = record, detail.channel == "AA出品" else { return total }
            return total - detail.grossProfit * count
        }
        let blendCarWeeks = carWeeks / Double(levels.count) * GameTuning.InvestmentForecast.guideBlendWeeks
        return max(0, (Double(loss) * 4 + guide * blendCarWeeks) / (carWeeks + blendCarWeeks))
    }

    /// 店頭で1台売るごとに見込む、販売後のクレーム費。もう払った分だけから見積もり、これから起きる分は知らせない。
    var claimCostPerSale: Double {
        let guide = GameTuning.InvestmentForecast.claimCostPerSale
        let sales = Double(retailSales(weeks: 48).count)
        guard sales > 0 else { return guide }
        let weeks = reports.prefix(48)
        let blendSales = sales / Double(weeks.count) * GameTuning.InvestmentForecast.guideBlendWeeks
        return (Double(weeks.reduce(0) { $0 + $1.customerClaims }) + guide * blendSales) / (sales + blendSales)
    }

    /// 今の借入に加えて `amount` を現金でまかなえない分を借りたときの、月の利息の増え方。
    private func addedInterest(toFund amount: Int) -> Int {
        monthlyInterest(on: debt + max(0, amount - cash)) - monthlyInterest(on: debt)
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
        let sales = Double(retailSales(weeks: 12).filter { storeID == nil || $0.storeID == storeID }.count)
        let blendWeeks = GameTuning.Closing.forecastVisitChanceBlendWeeks
        let rate = (sales + standard * weeklyVisits * blendWeeks) / (weeklyVisits * (weeks + blendWeeks))
        return min(GameTuning.Closing.forecastVisitMaximumChance, max(GameTuning.Closing.forecastVisitMinimumChance, rate))
    }

    /// 店頭の車1台の、値引き前の売値と粗利。
    private struct RetailValue {
        var price: Double
        var gross: Double
        var isRecorded: Bool
        /// 社員は値札どおりに売り、社長は客に合わせて値引きする。
        var ownerGross: Double { gross - price * GameTuning.InvestmentForecast.ownerDiscountRate }
    }

    /// その店で売る車1台の値札と粗利。直近12週に3台以上売れていればその記録、足りなければ会社全体の記録、
    /// それもなければ展示車から見積もる。ほかの店の車は、この店の地区と売値の設定で値札を付け直す。
    private func retailValue(at store: Store) -> RetailValue {
        guard let district = plot(id: store.plotID)?.district else { return RetailValue(price: 0, gross: 0, isRecorded: false) }
        let displayed = stores.flatMap { seller in
            seller.inventory.filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }.map { (unit: $0, seller: seller) }
        }
        let own = displayed.filter { $0.seller.id == store.id }
        let cars = own.isEmpty ? displayed : own
        func price(of unit: InventoryBatch) -> Int { saleQuote(for: unit, store: store, district: district).price }
        func average(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }

        let recent = retailSales(weeks: 12)
        let local = recent.filter { $0.storeID == store.id }
        if max(local.count, recent.count) >= 3 {
            let isLocal = local.count >= 3
            let sales = isLocal ? local : recent
            // 記録にあるのは売った値段なので、社長が売った分は値引き前に戻す。
            let discounts = sales.map { $0.isByStaff ? 0 : Double($0.price) / (1 - GameTuning.InvestmentForecast.ownerDiscountRate) - Double($0.price) }
            let shift = isLocal ? 0 : average(displayed.map { item in
                guard let home = plot(id: item.seller.plotID)?.district else { return 0 }
                return Double(price(of: item.unit) - saleQuote(for: item.unit, store: item.seller, district: home).price)
            })
            return RetailValue(
                price: average(zip(sales, discounts).map { Double($0.price) + $1 }) + shift,
                gross: average(zip(sales, discounts).map { Double($0.gross) + $1 }) + shift,
                isRecorded: true
            )
        }
        guard !cars.isEmpty else {
            let gross = Double(averageStockCost) / Double(GameTuning.Pricing.forecastGrossDivisorOfStockCost)
            return RetailValue(price: Double(averageStockCost) + gross, gross: gross, isRecorded: false)
        }
        return RetailValue(
            price: average(cars.map { Double(price(of: $0.unit)) }),
            gross: average(cars.map { Double(price(of: $0.unit) - $0.unit.averageCost) }),
            isRecorded: false
        )
    }

    /// 店頭に並べる改装車1台の値札と粗利。ふだんと同じ粗利の割合で仕入れた車を外注で改装し、工房の見積もりどおりに売る。
    private func convertedCarValue(
        of projects: [(model: VehicleCatalogEntry, kind: WorkshopProjectKind, grade: SpecialtyProductGrade)],
        at store: Store,
        buyingLike retail: RetailValue
    ) -> RetailValue {
        guard let district = plot(id: store.plotID)?.district, retail.price > 0 else { return retail }
        let cars = projects.enumerated().compactMap { index, project -> (price: Int, gross: Int)? in
            let profile = usedVehicleProfile(for: project.model, seed: 23_123 + index * 97, maximumAge: 10)
            var unit = InventoryBatch(
                modelID: project.model.id, category: project.model.category, count: 1, quality: profile.quality,
                modelYear: profile.modelYear, mileage: profile.mileage, acquiredTurn: turn
            )
            let price = saleQuote(for: unit, store: store, district: district).price
            unit.averageCost = Int(Double(price) * (1 - retail.gross / retail.price))
            return workshopProjectPreview(for: unit, in: store, kind: project.kind, grade: project.grade, fulfillment: .outsourced)
                .map { ($0.projectedSalePrice, $0.projectedSalePrice - unit.averageCost - $0.cost) }
        }
        guard !cars.isEmpty else { return retail }
        return RetailValue(
            price: Double(cars.reduce(0) { $0 + $1.price }) / Double(cars.count),
            gross: Double(cars.reduce(0) { $0 + $1.gross }) / Double(cars.count),
            isRecorded: retail.isRecorded
        )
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

    /// 比べる計画の1つ。店の顔ぶれと、新しく雇う接客の社員と、社長が見回る店の数。
    @MainActor private struct SalesPlan {
        var entrants: [MarketEntrant]
        var hires: [UUID: [SalesStaff]] = [:]
        var unmanagedStores: Int

        var ownerCapacity: Int { max(0, GameEngine.ownerBaseWorkCapacity - GameEngine.oversightEffort(unmanagedStores: unmanagedStores)) }
        /// 社長の工数は全店で分け合う。
        var ownerCapacityPerStore: Double { Double(ownerCapacity) / Double(max(1, entrants.count)) }
    }

    /// 計画どおりにした1か月の姿。粗利から、社員の歩合とクレーム費はまだ引いていない。
    private struct SalesOutlook {
        var weeklyVisits = 0.0
        var sales = 0.0
        var gross = 0.0
        var commission = 0.0
        /// 来店した客のうち、接客できる割合。
        var handled = 1.0
    }

    /// 来店と同じく、建設中の店も開店後の姿で数える。
    private func salesPlan(of entrants: [MarketEntrant]) -> SalesPlan {
        SalesPlan(entrants: entrants, unmanagedStores: stores.filter { $0.manager == nil }.count)
    }

    private func salesStaff(at store: Store, in plan: SalesPlan) -> [SalesStaff] {
        salesHandlers(of: store).map {
            SalesStaff(salary: $0.monthlyPay, capacity: salesWorkCapacity(of: $0), people: [$0])
        } + (plan.hires[store.id] ?? [])
    }

    /// 1台売るごとに見込む粗利と歩合。社長と社員は、接客に回せる工数の割合で売り分ける。
    private func saleOutlook(
        _ value: RetailValue, staff: [SalesStaff], ownerCapacity: Double
    ) -> (gross: Double, commission: Double) {
        let capacity = ownerCapacity + Double(staff.reduce(0) { $0 + $1.capacity })
        guard capacity > 0 else { return (value.ownerGross, 0) }
        return staff.reduce((gross: value.ownerGross * ownerCapacity / capacity, commission: 0)) { total, seller in
            let share = Double(seller.capacity) / capacity
            let commission = seller.commission(onGrossProfit: Int(value.gross.rounded()))
            return (total.gross + value.gross * share, total.commission + commission * share)
        }
    }

    /// 今の店の体制のまま、1台多く売るごとに見込む粗利と歩合。
    private func saleOutlook(_ value: RetailValue, at store: Store) -> (gross: Double, commission: Double) {
        let plan = salesPlan(of: planningEntrants)
        return saleOutlook(value, staff: salesStaff(at: store, in: plan), ownerCapacity: plan.ownerCapacityPerStore)
    }

    private func salesOutlook(
        of plan: SalesPlan, closeRates: [UUID: Double], standardRate: Double, values: [UUID: RetailValue]
    ) -> SalesOutlook {
        let visits = plan.entrants.map {
            expectedWeeklyVisits(to: $0, among: plan.entrants, pool: typicalWeeklyBuyers) * GameTuning.Visits.visitRealization
        }
        let workload = zip(plan.entrants, visits).reduce(0.0) { result, item in
            let stock = item.0.store.inventory.filter { $0.count > 0 }
            let units = stock.reduce(0) { $0 + $1.count }
            let effort = units > 0
                ? Double(stock.reduce(0) { $0 + salesWorkEffort(for: $1.category) * $1.count }) / Double(units)
                : 1.5
            return result + item.1 * effort
        }
        let staff = plan.entrants.map { salesStaff(at: $0.store, in: plan) }
        let capacity = plan.ownerCapacity + staff.joined().reduce(0) { $0 + $1.capacity }
        var outlook = SalesOutlook(weeklyVisits: visits.reduce(0, +))
        // 商談の工数が足りない分は接客できず、販売にならない。
        outlook.handled = min(1, Double(capacity) / max(1, workload))
        for (index, entrant) in plan.entrants.enumerated() {
            let rate = closeRates[entrant.store.id] ?? standardRate
            let sales = min(Double(entrant.displayedStock), visits[index] * 4 * rate * outlook.handled)
            outlook.sales += sales
            guard let value = values[entrant.store.id] else { continue }
            let perSale = saleOutlook(value, staff: staff[index], ownerCapacity: plan.ownerCapacityPerStore)
            outlook.gross += sales * perSale.gross
            outlook.commission += sales * perSale.commission
        }
        return outlook
    }

    /// `after` にしたときの1か月を、投資をせずに在庫だけをそろえた `before` と比べる。
    private func growthForecast(
        investment: Int,
        weeks: Int,
        premisesCost: Int,
        addedStock: Int,
        present: SalesPlan,
        before: SalesPlan,
        after: SalesPlan,
        at storeID: UUID
    ) -> GrowthForecast {
        let weeklyVisits = Dictionary(uniqueKeysWithValues: present.entrants.map {
            ($0.store.id, expectedWeeklyVisits(to: $0, among: present.entrants, pool: typicalWeeklyBuyers) * GameTuning.Visits.visitRealization)
        })
        let companyRate = visitCloseRate(for: nil, weeklyVisits: weeklyVisits.values.reduce(0, +))
        let rates = Dictionary(uniqueKeysWithValues: present.entrants.map {
            ($0.store.id, $0.store.isOperational
                ? visitCloseRate(for: $0.store.id, weeklyVisits: weeklyVisits[$0.store.id] ?? 0) : companyRate)
        })
        // 店によって、地区の相場も、売る人も、並べる車も違う。減る店の分は、その店の粗利で引く。
        let values = Dictionary(uniqueKeysWithValues: after.entrants.map { ($0.store.id, retailValue(at: $0.store)) })
        func outlook(_ plan: SalesPlan) -> SalesOutlook {
            salesOutlook(of: plan, closeRates: rates, standardRate: companyRate, values: values)
        }
        let now = outlook(present)
        let unchanged = outlook(before)
        let planned = outlook(after)
        func stock(_ plan: SalesPlan) -> Int { plan.entrants.reduce(0) { $0 + $1.displayedStock } }
        func advertising(_ plan: SalesPlan) -> Int { plan.entrants.reduce(0) { $0 + $1.store.advertising } }
        let unitCost = averageStockCost
        let addedSales = planned.sales - unchanged.sales
        let perSale = after.entrants.first { $0.store.id == storeID }.flatMap { entrant in
            values[storeID].map {
                saleOutlook($0, staff: salesStaff(at: entrant.store, in: after), ownerCapacity: after.ownerCapacityPerStore)
            }
        }
        let weeklyError = leadResearchStoreID.map(marketForecastErrorRate(for:)) ?? 0.25
        return GrowthForecast(
            investment: investment,
            weeks: weeks,
            addedStock: addedStock,
            addedStockCost: addedStock * unitCost,
            expectedStock: after.entrants.first { $0.store.id == storeID }?.displayedStock ?? 0,
            premisesCost: premisesCost,
            payroll: after.hires.values.joined().reduce(0) { $0 + $1.salary },
            advertising: advertising(after) - advertising(before),
            interest: addedInterest(toFund: investment + (stock(after) - stock(present)) * unitCost)
                - addedInterest(toFund: (stock(before) - stock(present)) * unitCost),
            consignmentLoss: Int((Double(stock(after) - stock(before)) * consignmentLossPerStockedCar).rounded()),
            addedMonthlyGross: planned.gross - unchanged.gross,
            commission: planned.commission - unchanged.commission,
            claims: addedSales * claimCostPerSale,
            grossPerCar: Int((perSale?.gross ?? 0).rounded()),
            usesRecordedGross: values[storeID]?.isRecorded ?? false,
            weeklyVisitorsBefore: unchanged.weeklyVisits,
            weeklyVisitorsAfter: planned.weeklyVisits,
            addedMonthlySales: max(0, addedSales),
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
