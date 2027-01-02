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

    func staffSalesWorkCapacity(of store: Store) -> Int {
        salesHandlers(of: store).reduce(0) { $0 + salesWorkCapacity(of: $1) }
    }

    /// 今後4週間の来店数。1週目は実際に来ている客、2週目からは、週ごとの振れをならした見込みに、その週の季節を掛ける。
    /// `weekly` は、季節をならした1週間の見込み。
    func expectedFourWeekVisits(to store: Store, weekly: Double) -> Int {
        let laterSeasons = (1...3).reduce(0.0) {
            $0 + buyerSeasonIndex(in: weekOfMonth + $1 > 4 ? month % 12 + 1 : month)
        }
        return store.buyerArrivalsThisWeek
            + Int((weekly * laterSeasons + expectedReplacementVisits(to: store, weeks: 3)).rounded())
    }

    /// 見通しに使う、店の車1台。`appeal` は、今週の客に選ばれる見込みの合計。
    private struct ForecastCar {
        let price: Int
        let margin: Int
        let count: Int
        let isOwnerOnly: Bool
        var appeal = 0.0
    }

    /// 店頭で1台売れるごとに見込む、値引き後の値段と粗利。粗利は車ごとに違うので、散らばりも持つ。
    private struct ExpectedSale {
        var price = 0.0
        var gross = 0.0
        var spread = 0.0
        var commission = 0.0
    }

    /// 直近12週の自店の販売記録に、今の在庫からの見積もりを4週分混ぜる。
    /// 在庫の平均をそのまま使うと、予算に合わず売れ残る高い車の粗利まで数えてしまうので、今週の客に選ばれやすい車ほど重く数える。
    private func expectedSale(
        at store: Store, cars: [ForecastCar], fourWeekSales: Double, weeklyWorkCapacity: Double
    ) -> ExpectedSale {
        let recorded = retailSales(weeks: 12).filter { $0.storeID == store.id }
        let handlers = salesHandlers(of: store)
        let staffShare = weeklyWorkCapacity > 0 ? min(1, Double(staffSalesWorkCapacity(of: store)) / weeklyWorkCapacity) : 0
        // 客に合う車が1台もなければ、どの車も同じ重みで見る。
        let hasAppeal = cars.contains { $0.appeal > 0 }
        let weights = cars.map { hasAppeal ? $0.appeal : Double($0.count) }
        let totalWeight = weights.reduce(0, +)
        let blend = totalWeight > 0
            ? max(1, fourWeekSales * GameTuning.InvestmentForecast.guideBlendWeeks / 4) : 0
        let total = Double(recorded.count) + blend
        guard total > 0 else { return ExpectedSale() }
        let discount = GameTuning.InvestmentForecast.ownerDiscountRate * (1 - staffShare)
            + expectedStaffDiscountRate(at: store) * staffShare
        let stock = zip(cars, weights).map {
            (weight: $1 * blend / max(totalWeight, .leastNonzeroMagnitude),
             price: Double($0.price) * (1 - discount), gross: Double($0.margin) - Double($0.price) * discount)
        }
        let samples = recorded.map { (weight: 1.0, price: Double($0.price), gross: Double($0.gross)) } + stock
        func average(_ value: ((weight: Double, price: Double, gross: Double)) -> Double) -> Double {
            samples.reduce(0) { $0 + $1.weight * value($1) } / total
        }
        var sale = ExpectedSale(price: average(\.price), gross: average(\.gross))
        // 散らばりは平均より多くの記録がないと小さく出るので、48週分に目安を同じ重みで混ぜて測る。
        let longRecord = retailSales(weeks: 48).filter { $0.storeID == store.id }
        let guide = sale.price * GameTuning.Closing.forecastGrossSpreadShareOfPrice
        let guideWeight = max(1, blend)
        let squares = longRecord.reduce(guide * guide * guideWeight) {
            $0 + (Double($1.gross) - sale.gross) * (Double($1.gross) - sale.gross)
        }
        sale.spread = (squares / (Double(longRecord.count) + guideWeight)).squareRoot()
        // 社員に売らせない車は、社長が売るので歩合が付かない。
        let ownerOnly = totalWeight > 0 ? zip(cars, weights).reduce(0) { $1.0.isOwnerOnly ? $0 + $1.1 : $0 } / totalWeight : 0
        sale.commission = weeklyWorkCapacity > 0 ? handlers.reduce(0) {
            $0 + Double($1.commission(onGrossProfit: Int(sale.gross.rounded())))
                * Double(salesWorkCapacity(of: $1)) / weeklyWorkCapacity
        } * (1 - ownerOnly) : 0
        return sale
    }

    /// 業者オークションの出品損の、4週間ごとの振れ（分散）。まとめて出す月と出さない月があるので、直近48週の記録から測る。
    private func consignmentLossVariance(at store: Store) -> Double {
        let recent = reports.prefix(48)
        guard !recent.isEmpty else { return 0 }
        let squares = recent.flatMap(\.vehicleTransactions).reduce(0.0) { total, record in
            guard case .sale(_, _, store.id, _, _, _, _, _, let count, let detail) = record, detail.channel == "AA出品" else { return total }
            return total + Double(detail.grossProfit * detail.grossProfit * count)
        }
        return squares * 4 / Double(recent.count)
    }

    /// 仕入れを任せた社員が、今の指示のまま4週間に仕入れると見込む台数と費用。直近12週の実績のペースで続くと見る。
    /// 社長が自分で仕入れる車は、これから決めることなので数えない。
    private func expectedStaffPurchases(at store: Store) -> (count: Int, cost: Int) {
        let hasOrders = store.storePurchasePolicy.weeklyBudget > 0
            || procurementInstructions(for: store.id).contains { $0.status == .active && $0.totalBudget > 0 }
        guard store.procurementControlMode == .employee, store.headcount(.procurement) > 0, hasOrders else { return (0, 0) }
        let recent = reports.prefix(12)
        guard !recent.isEmpty else { return (0, 0) }
        let bought = recent.flatMap(\.vehicleTransactions).reduce(into: (count: 0, cost: 0)) { total, record in
            guard case .acquisition(_, _, store.id, _, _, _, _, let count, let detail) = record, detail.source != .tradeIn else { return }
            total.count += count
            total.cost += detail.paidAmount * count
        }
        let pace = 4 / Double(recent.count)
        return (Int((Double(bought.count) * pace).rounded()), Int((Double(bought.cost) * pace).rounded()))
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

    func fourWeekForecast(for storeID: UUID, scenario: ManagementScenario = ManagementScenario()) -> FourWeekForecast? {
        guard let store = stores.first(where: { $0.id == storeID }).map(scenario.applied(to:)),
              store.isOperational,
              let plot = plot(id: store.plotID) else { return nil }
        let discount = store.inventorySaleCampaign?.tier.discountRate ?? 0
        var displayed = store.inventory.compactMap { batch -> (batch: InventoryBatch, car: ForecastCar)? in
            guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved else { return nil }
            let price = Int(Double(saleQuote(for: batch, store: store, district: plot.district).price) * (1 - discount))
            return (batch, ForecastCar(
                price: price, margin: price - batch.averageCost, count: batch.count, isOwnerOnly: batch.isProtectedFromAutomaticSales
            ))
        }
        let shipments = inboundShipments.filter { $0.storeID == storeID }
        // 入庫待ちの車も、店に並べたときの値札で見積もる。
        let incoming = shipments.map { shipment -> ForecastCar in
            let quote = saleQuote(for: arrivedVehicle(shipment), store: store, district: plot.district)
            let price = Int(Double(quote.price) * (1 - discount))
            return ForecastCar(price: price, margin: price - shipment.unitCost, count: shipment.count, isOwnerOnly: false)
        }
        let purchases = scenario.stopsStaffBuying ? (count: 0, cost: 0) : expectedStaffPurchases(at: store)
        let unitsOnHand = displayed.reduce(0) { $0 + $1.car.count } + incoming.reduce(0) { $0 + $1.count }
        let sellableUnits = unitsOnHand + purchases.count
        let efforts = displayed.map { (salesWorkEffort(for: $0.batch.category), $0.car.count) }
            + shipments.map { (salesWorkEffort(for: $0.category), $0.count) }
        let averageSalesEffort = unitsOnHand > 0
            ? Double(efforts.reduce(0) { $0 + $1.0 * $1.1 }) / Double(unitsOnHand)
            : Double(salesWorkEffort(for: recommendedCategories(for: plot.district).first ?? .compact))
        // オーナーの工数は全店で共有。営業枠は商談数を制限し、成約はその一部だけ。
        let ownerShare = Double(ownerWeeklyWorkCapacity) / Double(max(1, stores.filter(\.isOperational).count))
        let weeklySalesWorkCapacity = ownerShare + Double(staffSalesWorkCapacity(of: store))
        let arrivals = expectedWeeklyBuyerArrivals(to: storeID, changed: store)
        let fourWeekDemand = Int((
            Double(expectedFourWeekVisits(to: store, weekly: arrivals.ordinary + arrivals.specialty))
                * (1 + Double(scenario.visitChangePercent) / 100)
        ).rounded())
        // 成約率は今までの実績から出すので、仮の条件で変わる前の来店数と比べる。
        let usual = scenario == ManagementScenario() ? arrivals : expectedWeeklyBuyerArrivals(to: storeID)
        let weeklyVisits = usual.ordinary + usual.specialty
        let fourWeekCapacity = Int(weeklySalesWorkCapacity * 4 / max(1, averageSalesEffort))
        let meetings = min(fourWeekDemand, fourWeekCapacity)

        // 今週の客層と在庫の相性を、小標本では中立の見込みに寄せて使う。
        let leads = buyerLeads.lazy.filter { $0.storeID == storeID }.prefix(16)
        var coverage = 0.0
        var observations = 0
        for lead in leads where !displayed.isEmpty {
            let chances = displayed.map { item -> Double in
                let payment = item.car.price - (lead.tradeInVehicle?.appraisedValue ?? 0)
                let budget = budgetAcceptance(payment: payment, lead: lead)
                return budget > 0 ? min(1, budget * vehicleAcceptance(lead: lead, batch: item.batch).factor) : 0
            }
            let best = chances.max() ?? 0
            coverage += best
            observations += 1
            // 客が買うのは1台なので、その客の見込みを、合う度合いで車に振り分ける。
            let total = zip(chances, displayed).reduce(0) { $0 + $1.0 * Double($1.1.car.count) }
            guard total > 0 else { continue }
            for index in displayed.indices {
                displayed[index].car.appeal += best * chances[index] * Double(displayed[index].car.count) / total
            }
        }
        let fit = (coverage + 4 * GameTuning.Closing.forecastNeutralFit) / Double(observations + 4)
        let skillLift = employeeSalesCloseAdjustment(in: store)
        let pricing = (1 - store.priceIndex) + (store.inventorySaleCampaign?.tier.closeBonus ?? 0)
        let conversion = min(GameTuning.Closing.forecastMaximumChance, max(GameTuning.Closing.forecastMinimumChance,
            GameTuning.Closing.forecastBaseChance + skillLift + pricing + reputationCloseAdjustment(for: store)))
        let closeRate = visitCloseRate(for: storeID, weeklyVisits: weeklyVisits, standard: fit * conversion)
        let closeLow = max(0, closeRate - GameTuning.Closing.forecastLowMargin)
        let closeHigh = min(GameTuning.Closing.maximumChance, closeRate + GameTuning.Closing.forecastHighMargin)
        let salesLow = min(sellableUnits, Int((Double(meetings) * closeLow).rounded(.down)))
        let salesHigh = min(sellableUnits, Int((Double(meetings) * closeHigh).rounded(.up)))
        let expectedSales = min(Double(sellableUnits), Double(meetings) * closeRate)

        // 仮の条件が4週とも効いたときの台数。小さな差も比べられるように、来店を整数に丸めない。
        let steadyVisits = ((arrivals.ordinary + arrivals.specialty) * 4 + expectedReplacementVisits(to: store, weeks: 4))
            * (1 + Double(scenario.visitChangePercent) / 100)
        let steadyMeetings = min(steadyVisits, weeklySalesWorkCapacity * 4 / Double(max(1, averageSalesEffort)))
        let steadySales = min(Double(sellableUnits), steadyMeetings * closeRate)

        let sale = expectedSale(
            at: store, cars: displayed.map(\.car) + incoming, fourWeekSales: expectedSales,
            weeklyWorkCapacity: weeklySalesWorkCapacity
        )
        // 台数の外れ、売れる車ごとの粗利の違い、出品損の振れは別々に起きるので、二乗して足す。
        let swing = GameTuning.Closing.forecastGrossSpread
            * (sale.spread * sale.spread * expectedSales + consignmentLossVariance(at: store)).squareRoot()
        func grossProfit(at sales: Int, _ direction: Double) -> Int {
            let salesGap = (Double(sales) - expectedSales) * sale.gross
            return Int((expectedSales * sale.gross + direction * (salesGap * salesGap + swing * swing).squareRoot()).rounded())
        }
        let grossProfitLow = grossProfit(at: salesLow, -1)
        let grossProfitHigh = grossProfit(at: salesHigh, 1)
        let grossProfitAtSalesHigh = Int((Double(salesHigh) * sale.gross).rounded())
        let fourWeekCashExpenses = monthlyPersonnelCost(for: store) + monthlyRent(for: store) + store.advertising
            + monthlyOverheadCost(for: store)
        let fourWeekDepreciation = depreciationCost(of: store, weeks: 4)
        let commissionLow = Int((Double(salesLow) * sale.commission).rounded())
        let commissionHigh = Int((Double(salesHigh) * sale.commission).rounded())
        let serviceGrossProfit = expectedServiceGrossProfit(for: store, weeks: 4)
        let consignmentLoss = Int((Double(unitsOnHand) * consignmentLossPerStockedCar).rounded())
        let fixedCosts = fourWeekCashExpenses + fourWeekDepreciation
        let costs = fixedCosts + consignmentLoss
        let operatingProfitLow = grossProfitLow + serviceGrossProfit - costs - commissionLow
        let operatingProfitHigh = grossProfitHigh + serviceGrossProfit - costs - commissionHigh
        // 仕入れ担当に任せた分の支払いは、指示を変えない限り出ていく。
        let cashBeforeSales = cash + serviceGrossProfit - fourWeekCashExpenses - purchases.cost
        let endingCashLow = cashBeforeSales + Int((Double(salesLow) * sale.price).rounded()) - commissionLow
        let endingCashHigh = cashBeforeSales + Int((Double(salesHigh) * sale.price).rounded()) - commissionHigh
        let inventoryCapital = store.inventory.reduce(0) { $0 + $1.averageCost * $1.count }
            + shipments.reduce(0) { $0 + $1.unitCost * $1.count }
        let estimatedInventoryMarketValue = (displayed.map(\.car) + incoming).reduce(0) { $0 + $1.price * $1.count }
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
            grossProfitAtSalesHigh: grossProfitAtSalesHigh,
            commissionAtSalesHigh: commissionHigh,
            fixedCosts: fixedCosts,
            interest: 0,
            consignmentLoss: consignmentLoss,
            plannedPurchases: purchases.count,
            endingCashLow: endingCashLow,
            endingCashHigh: endingCashHigh,
            inventoryCapital: inventoryCapital,
            estimatedInventoryMarketValue: estimatedInventoryMarketValue,
            bottleneck: bottleneck,
            steadySales: steadySales,
            steadyGrossProfit: steadySales * sale.gross
        )
    }

    var companyFourWeekForecast: FourWeekForecast { companyFourWeekForecast(in: ManagementScenario()) }

    func companyFourWeekForecast(in scenario: ManagementScenario) -> FourWeekForecast {
        let forecasts = stores.compactMap { fourWeekForecast(for: $0.id, scenario: scenario) }
        let salesLow = forecasts.reduce(0) { $0 + $1.salesLow }
        let salesHigh = forecasts.reduce(0) { $0 + $1.salesHigh }
        let grossLow = forecasts.reduce(0) { $0 + $1.grossProfitLow }
        let grossHigh = forecasts.reduce(0) { $0 + $1.grossProfitHigh }
        let interest = monthlyInterest(on: max(0, debt + scenario.borrowing))
        let interestPaid = interest - interest * min(4, measures.deferralWeeksRemaining) / 4
        // 休業中と移転中の店は、見通しの台数には入らないが、費用はかかる。
        let idle = stores.filter(\.isIdle).map(monthlyIdleCost)
        let idleFixed = idle.reduce(0) { $0 + $1.fixedCosts }
        let idleCash = idle.reduce(0) { $0 + $1.cash }
        let profitLow = forecasts.reduce(0) { $0 + $1.operatingProfitLow } - idleFixed
        let profitHigh = forecasts.reduce(0) { $0 + $1.operatingProfitHigh } - idleFixed
        let cashDeltaLow = forecasts.reduce(0) { $0 + ($1.endingCashLow - cash) } - interestPaid - idleCash + scenario.borrowing
        let cashDeltaHigh = forecasts.reduce(0) { $0 + ($1.endingCashHigh - cash) } - interestPaid - idleCash + scenario.borrowing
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
            grossProfitAtSalesHigh: forecasts.reduce(0) { $0 + $1.grossProfitAtSalesHigh },
            commissionAtSalesHigh: forecasts.reduce(0) { $0 + $1.commissionAtSalesHigh },
            fixedCosts: forecasts.reduce(0) { $0 + $1.fixedCosts } + idleFixed,
            interest: interest,
            consignmentLoss: forecasts.reduce(0) { $0 + $1.consignmentLoss },
            plannedPurchases: forecasts.reduce(0) { $0 + $1.plannedPurchases },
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

    /// 品ぞろえの集客倍率。10台までは等倍で、増やすほど伸びは小さくなる（20台で約1.34倍、35台で約1.53倍）。
    private func assortmentAttraction(displayedStock count: Int) -> Double {
        1 + GameTuning.Visits.assortmentMaximumLift
            * (1 - exp(-Double(max(0, count - GameTuning.Visits.assortmentBaseStock)) / GameTuning.Visits.assortmentStockScale))
    }

    /// 離れた地区の客に候補として見てもらえる度合い。15台を超えると広がり、45台で頭打ち。
    private func wideAreaReach(displayedStock count: Int) -> Double {
        GameTuning.Visits.wideAreaMaximumReach
            * min(1, Double(max(0, count - GameTuning.Visits.wideAreaStartStock)) / GameTuning.Visits.wideAreaStockSpan)
    }

    /// 店のない地区から来てもらえる度合いを、理由ごとに分けたもの。
    private func outsideReach(of entrant: MarketEntrant, in kind: DistrictKind) -> (stock: Double, advertising: Double, visibility: Double, total: Double) {
        let stock = wideAreaReach(displayedStock: entrant.displayedStock)
        let reach = storeReach(from: entrant.plot, advertising: entrant.store.advertising, in: kind)
        let total = min(GameTuning.Visits.maximumOutsideReach, stock + reach.advertising + reach.visibility)
        return (stock, reach.advertising, reach.visibility, total)
    }

    func visitWeight(of entrant: MarketEntrant, in kind: DistrictKind) -> Double {
        let reach = entrant.plot.district == kind ? 1 : outsideReach(of: entrant, in: kind).total
        guard reach > 0 else { return 0 }
        return storeMarketWeight(entrant, for: kind) * reach
    }

    /// 週の来店の見込みを、来てくれる理由で分けたもの。
    struct VisitSources {
        var local = 0.0
        var advertising = 0.0
        var visibility = 0.0
        var stock = 0.0
        var outside: Double { advertising + visibility + stock }
        var total: Double { local + outside }
    }

    /// 広告費を `advertising` にした時の週の来店の見込み。毎週の来客と同じ計算で出す。
    func visitSources(for store: Store, advertising: Int? = nil) -> VisitSources {
        var changed = store
        changed.advertising = advertising ?? store.advertising
        guard let entrant = marketEntrant(changed) else { return VisitSources() }
        return DistrictKind.allCases.reduce(into: VisitSources()) { result, kind in
            let visits = expectedWeeklyBuyerArrivals(to: store.id, changed: changed, in: [kind])
            let arrivals = visits.ordinary + visits.specialty
            guard entrant.plot.district != kind else { result.local += arrivals; return }
            let reach = outsideReach(of: entrant, in: kind)
            let sum = reach.stock + reach.advertising + reach.visibility
            guard sum > 0 else { return }
            result.advertising += arrivals * reach.advertising / sum
            result.visibility += arrivals * reach.visibility / sum
            result.stock += arrivals * reach.stock / sum
        }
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
        let marketing = advertisingLift(from: plot, advertising: store.advertising, in: kind)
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

    /// 競合がこの地区で直近4週に売った台数の推定。
    func competitorFourWeekSales(_ competitor: Competitor, in kind: DistrictKind) -> ClosedRange<Int>? {
        let weeks = min(4, turn)
        guard weeks > 0 else { return nil }
        let sold = competitor.segmentRecords.reduce(0) { total, item in
            guard item.key.district == kind else { return total }
            return total + item.value.reduce(0) {
                (turn - weeks..<turn).contains($1.turn) ? $0 + $1.competitorSales : $0
            }
        }
        return competitorEstimateRange(value: sold * 4 / weeks, seed: competitor.name.count + 31)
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
        let rent = mode == .lease ? footprint.reduce(0) { $0 + $1.monthlyRent }
            : monthlyLandTax(onPrice: footprint.reduce(0) { $0 + $1.price })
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
            drawCustomizationOrder(for: product, from: pool, store: certified, district: district, seed: 23_123 + $0 * 97, ignoresTrends: true)
        }
        // 流行は半年で終わり、設備は残る。流行中の値段が続くとは見ずに、終わった後の代金で見積もる。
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
        let addedUsualStock = max(0, usualStock - displayed)
        // 方針を専門に合わせると、ほかの用途の客が離れ、仕入れも方針の車種に寄るので、合う車のない客も来なくなる。
        // 店頭で売れるはずだった分の粗利を差し引く。
        let ordinaryBefore = expectedWeeklyBuyerArrivals(to: storeID).ordinary
        var ordinaryAfter = ordinaryBefore
        if prepared.marketPolicy != store.marketPolicy {
            var focused = prepared
            focused.inventory = assumedInventory(
                of: VehicleCategory.allCases.filter(prepared.marketPolicy.priorityCategories.contains),
                count: max(0, displayedStock(of: store) - addedUsualStock)
            )
            ordinaryAfter = expectedWeeklyBuyerArrivals(to: storeID, changed: focused).ordinary
        }
        let ordinarySale = saleOutlook(retail, at: store)
        let lostSales = max(0, ordinaryBefore - ordinaryAfter) * 4 * visitCloseRate(for: storeID, weeklyVisits: ordinaryBefore)
        let lostGross = lostSales * ordinarySale.gross
        let lostNet = lostSales * (ordinarySale.gross - ordinarySale.commission - claimCostPerSale)
        // 認定を受けるまでは、設備と人の費用だけが先にかかる。回収期間は、その期間も入れて数える。
        let weeksToCertification = weeksToCertification(
            progress,
            recentSales: shop.productKinds.map { specialtyBrandProfile(for: store, productKind: $0).recentSales }.max() ?? 0,
            weeklyOrders: beforeCertification.orders / 4,
            weeklySales: beforeCertification.sales / 4
        )
        let netBefore = net(beforeCertification) - net(now) - lostNet
        let netAfter = net(planned) - net(now) - lostNet
        let monthsBefore = weeksToCertification.map { ($0 + 3) / 4 } ?? GameTuning.Specialty.paybackMonthLimit
        let addedJobs = max(0, planned.orders + planned.sales - now.orders - now.sales)
        let addedGross = gross(planned) - gross(now) - lostGross
        let needsFacility = !store.facilities.contains(shop.facility)
        let addedStock = max(0, stock - displayed)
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
            // 一般の客が減って売れなくなる車は、業者オークションへ出すとみる。
            consignmentLoss: Int((
                Double(addedUsualStock) * consignmentLossPerStockedCar
                    + lostSales * GameTuning.InvestmentForecast.consignmentLossPerConsignedCar
            ).rounded()),
            addedMonthlyGross: addedGross,
            commission: (planned.sales - now.sales) * sale.commission - lostSales * ordinarySale.commission,
            claims: (planned.sales - now.sales - lostSales) * claimCostPerSale,
            grossPerCar: addedJobs > 0 ? Int((addedGross / addedJobs).rounded()) : orderGross,
            usesRecordedGross: retail.isRecorded,
            weeklyVisitorsBefore: visitors,
            weeklyVisitorsAfter: visitors + Double(max(1, progress.tier) - progress.tier),
            addedMonthlySales: addedJobs,
            stockOnlySales: 0,
            errorRate: GameTuning.MarketInformation.errorRate * 2,
            lacksSalesCapacity: planned.isShorthanded,
            netGrossByMonth: weeksToCertification == 0 ? [] : (0..<GameTuning.Specialty.paybackMonthLimit).map {
                $0 < monthsBefore ? netBefore : netAfter
            }
        )
        return SpecialtyForecast(
            growth: growth,
            orderGross: orderGross,
            saleGross: saleGross,
            beforeCertification: .init(
                monthlyOrders: beforeCertification.orders, monthlySales: beforeCertification.sales,
                monthlyGain: Int(netBefore.rounded()) - growth.monthlyCostIncrease
            ),
            afterCertification: .init(
                monthlyOrders: planned.orders, monthlySales: planned.sales, monthlyGain: growth.expected.monthlyGain
            ),
            lostMonthlySales: lostSales,
            lostMonthlyGross: Int(lostGross.rounded()),
            weeksToCertification: weeksToCertification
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
            errorRate: GameTuning.MarketInformation.errorRate * 2,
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
        assumedInventory(of: Array(recommendedCategories(for: kind).prefix(3)), count: count)
    }

    func assumedInventory(of categories: [VehicleCategory], count: Int) -> [InventoryBatch] {
        categories.enumerated().compactMap { offset, category in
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
    struct RetailSale {
        let storeID: UUID
        let isByStaff: Bool
        let price: Int
        let gross: Int
    }

    func retailSales(weeks: Int) -> [RetailSale] {
        retailSales(in: reports.prefix(weeks).flatMap(\.vehicleTransactions))
    }

    func retailSales(in records: [VehicleTransactionRecord]) -> [RetailSale] {
        records.flatMap { record -> [RetailSale] in
            guard case .sale(_, _, let storeID, _, _, _, _, _, let count, let detail) = record,
                  !VehicleSaleChannel.awayFromDisplay.contains(detail.channel) else { return [] }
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

    /// 来店1人あたりの成約率。直近12週の実績に、標準の値を4週分混ぜて振れを抑える。
    private func visitCloseRate(
        for storeID: UUID?, weeklyVisits: Double, standard: Double = GameTuning.Closing.forecastVisitChance
    ) -> Double {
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
        var ownerGross: Double { gross(discount: GameTuning.InvestmentForecast.ownerDiscountRate) }
        func gross(discount: Double) -> Double { gross - price * discount }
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
            // 記録にあるのは売った値段なので、値引き前に戻す。
            let staffRates = Dictionary(uniqueKeysWithValues: stores.map { ($0.id, expectedStaffDiscountRate(at: $0)) })
            let discounts = sales.map { sale -> Double in
                let rate = sale.isByStaff ? staffRates[sale.storeID] ?? 0 : GameTuning.InvestmentForecast.ownerDiscountRate
                return Double(sale.price) / (1 - rate) - Double(sale.price)
            }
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
            return workshopProjectPreview(for: unit, in: store, kind: project.kind, grade: project.grade, fulfillment: .outsourced, ignoresTrends: true)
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
        _ value: RetailValue, staff: [SalesStaff], staffDiscount: Double, ownerCapacity: Double
    ) -> (gross: Double, commission: Double) {
        let capacity = ownerCapacity + Double(staff.reduce(0) { $0 + $1.capacity })
        guard capacity > 0 else { return (value.ownerGross, 0) }
        let staffGross = value.gross(discount: staffDiscount)
        return staff.reduce((gross: value.ownerGross * ownerCapacity / capacity, commission: 0)) { total, seller in
            let share = Double(seller.capacity) / capacity
            let commission = seller.commission(onGrossProfit: Int(staffGross.rounded()))
            return (total.gross + staffGross * share, total.commission + commission * share)
        }
    }

    /// 今の店の体制のまま、1台多く売るごとに見込む粗利と歩合。
    private func saleOutlook(_ value: RetailValue, at store: Store) -> (gross: Double, commission: Double) {
        let plan = salesPlan(of: planningEntrants)
        return saleOutlook(value, staff: salesStaff(at: store, in: plan), staffDiscount: expectedStaffDiscountRate(at: store), ownerCapacity: plan.ownerCapacityPerStore)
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
            let perSale = saleOutlook(value, staff: staff[index], staffDiscount: expectedStaffDiscountRate(at: entrant.store), ownerCapacity: plan.ownerCapacityPerStore)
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
                saleOutlook($0, staff: salesStaff(at: entrant.store, in: after), staffDiscount: expectedStaffDiscountRate(at: entrant.store),
                            ownerCapacity: after.ownerCapacityPerStore)
            }
        }
        let weeklyError = GameTuning.MarketInformation.errorRate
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
