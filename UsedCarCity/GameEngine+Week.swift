import Foundation

extension GameEngine {
    var leadingDistricts: [DistrictKind] {
        DistrictKind.allCases.filter { kind in
            let ownStores = stores.filter { $0.isOperational && plot(id: $0.plotID)?.district == kind }
            guard !ownStores.isEmpty else { return false }
            let ownShare = ownStores.reduce(0.0) { $0 + marketShare(for: $1) }
            let strongestRival = competitors.map { competitorMarketShare($0, in: kind) }.max() ?? 0
            return ownShare >= 0.34 && ownShare > strongestRival
        }
    }

    var milestoneStatuses: [MilestoneStatus] {
        let completed = careerStatistics.completedMilestones
        return [
            MilestoneStatus(id: .salesFoundation, current: careerStatistics.totalSales, target: 25, isCompleted: completed.contains(.salesFoundation)),
            MilestoneStatus(id: .annualSales100, current: careerStatistics.bestAnnualSales, target: 100, isCompleted: completed.contains(.annualSales100)),
            MilestoneStatus(id: .districtLeader, current: leadingDistricts.isEmpty ? 0 : 1, target: 1, isCompleted: completed.contains(.districtLeader)),
            MilestoneStatus(id: .nationalExpansion, current: companyValue, target: 45_000, isCompleted: completed.contains(.nationalExpansion)),
            MilestoneStatus(id: .lifetimeSales500, current: careerStatistics.totalSales, target: 500, isCompleted: completed.contains(.lifetimeSales500))
        ]
    }

    func presentLatestWeeklyReport() {
        guard lastReport != nil else { return }
        weeklyPresentationQueue = []
        weeklyPresentationStage = .weeklyReport
    }

    func advanceWeeklyPresentationSequence() {
        weeklyPresentationStage = weeklyPresentationQueue.isEmpty
            ? nil
            : weeklyPresentationQueue.removeFirst()
    }

    func beginWeeklyPresentationSequence(
        includesWeeklyReport: Bool,
        includesMonthlyPL: Bool,
        isOpeningDay: Bool = false
    ) {
        // 開店した週は、準備中の週報の代わりに開店の画面を出す。
        var stages: [WeeklyPresentationStage] = isOpeningDay ? [.opening] : []
        if newspaperIssues.first?.isBreaking == true {
            stages.append(.newspaper)
        }
        if includesWeeklyReport, !isOpeningDay { stages.append(.weeklyReport) }
        if includesMonthlyPL { stages.append(.monthlyPL) }
        // 新しい週の市況は、自動週次レポート設定に関係なく必ず知らせる。
        if newspaperIssues.first?.isBreaking != true {
            stages.append(.newspaper)
        }
        weeklyPresentationStage = stages.first
        weeklyPresentationQueue = Array(stages.dropFirst())
    }

    func advanceWeek() {
        guard !gameOver, !isAdvancingWeek else { return }
        // Automated orders call the same commands as interactive play. Only
        // publish a save of the completed week, never a partial settlement.
        isAdvancingWeek = true
        defer {
            isAdvancingWeek = false
            save()
        }
        // ガイドは助言のみで、週の進行や画面操作を禁止しません。
        let isFirstTutorialMonth = tutorialStep == .runFirstMonth
        let wasPreparingToOpen = isPreparingToOpen
        let reportYear = year, reportMonth = month, reportWeek = weekOfMonth
        var totalSales = 0, revenue = 0, costOfSales = 0, personnel = 0, commission = 0, rent = 0, ads = 0, depreciation = 0, fixed = 0
        var revenueToCollect = 0
        var weeklyNegotiations = 0
        var weeklyTradeIns = 0
        var notes: [String] = []
        updateLeaseContracts(at: turn, notes: &notes)
        updateAnnualWages(at: turn, notes: &notes)
        procurementWeekActivities = [:]
        beginProcurementWeek()
        beginEmployeeWeek()
        let resolvedClaimCount = pendingCustomerClaims.filter { $0.dueTurn <= turn + 1 }.count
        let claimCostsByStore = resolveCustomerClaims(at: turn + 1, notes: &notes)
        let claimCosts = claimCostsByStore.values.reduce(0, +)
        let consignment = settleAuctionConsignments(notes: &notes)
        revenueToCollect += consignment.proceeds
        revenueToCollect += settleVehicleOrders(notes: &notes)
        processInboundShipments(notes: &notes)
        processIntercityShipments(notes: &notes)
        let servedByStore = serveReturningCustomers(notes: &notes)
        let serviceGrossProfit = servedByStore.values.reduce(0) { $0 + $1.grossProfit }
        revenueToCollect += serviceGrossProfit
        progressWorkshopProjects(notes: &notes)
        progressStoreProjects(notes: &notes)
        prepareCompetitorAuctionPlans()
        var automaticSalesByStore: [UUID: AutomaticSaleResult] = [:]
        for index in stores.indices where stores[index].isOperational {
            runStoreManager(for: index, notes: &notes)
        }
        for index in stores.indices where stores[index].isOperational {
            resolveAutomaticService(for: index)
            resolveAutomaticProcurement(for: index, notes: &notes)
        }
        // 手動・自動を問わず、その週に行った入札は同じ週次締切で一度だけ確定する。
        // 自動仕入れより先に決済すると、自動入札だけ翌々週へ持ち越されてしまう。
        resolveAuctionBids(at: turn + 1, notes: &notes)
        resolveNetworkAuctionBids(at: turn + 1, notes: &notes)
        resolveCompetitorAuctionPurchases(at: turn + 1)
        resolveCorporateOpportunities(at: turn + 1, notes: &notes)
        for index in stores.indices where stores[index].isOperational {
            automaticSalesByStore[stores[index].id] = resolveAutomaticSales(for: index)
        }
        finalizeEmployeeWeek(notes: &notes)

        for index in stores.indices {
            guard let plot = plot(id: stores[index].plotID) else { continue }
            guard stores[index].isOperational else {
                stores[index].lastSales = 0
                stores[index].lastRevenue = 0
                stores[index].lastProfit = 0
                stores[index].causes = [ResultCause(stores[index].idleReason == .suspended ? "休業中" : "開店準備中", -1)]
                guard stores[index].isIdle else { continue }
                // 休業中と移転中の店は、売上がなくても費用の一部がかかる。まとめて売った車もここで計上する。
                let idle = monthlyIdleCost(for: stores[index])
                let payroll = weeklyShare(ofMonthly: idle.payroll), land = weeklyShare(ofMonthly: idle.rent)
                let overhead = weeklyShare(ofMonthly: idle.overhead), wear = depreciationCost(of: stores[index])
                let income = stores[index].pendingManualRevenue, cost = stores[index].pendingManualCOGS
                stores[index].lastSales = stores[index].pendingManualSales
                stores[index].lastRevenue = income
                stores[index].lastProfit = income - cost - payroll - land - overhead - wear - (claimCostsByStore[stores[index].id] ?? 0)
                stores[index].reputation = max(0.40, stores[index].reputation - GameTuning.Measures.idleWeeklyReputationLoss)
                totalSales += stores[index].pendingManualSales; revenue += income; costOfSales += cost
                personnel += payroll; rent += land; fixed += overhead; depreciation += wear
                stores[index].pendingManualSales = 0
                stores[index].pendingManualRevenue = 0
                stores[index].pendingManualCOGS = 0
                continue
            }
            let district = district(for: plot)
            let demand = demandFit(store: stores[index], district: district)
            let conceptMatch = 1.0
            let share = marketShare(for: stores[index])
            let competition = 0.62 + share * 0.76
            let capacity = min(stores[index].inventoryCount, stores[index].type.capacity)
            let automatic = automaticSalesByStore[stores[index].id] ?? AutomaticSaleResult()
            let manualSales = stores[index].pendingManualSales
            let sales = automatic.sales + manualSales
            weeklyNegotiations += automatic.attempts + stores[index].pendingManualNegotiations
            weeklyTradeIns += automatic.tradeIns
            if automatic.overBudgetLosses + automatic.vehicleMismatchLosses > 0 {
                notes.append("\(stores[index].name)の社員販売：見送り・不成立のうち予算超過が\(automatic.overBudgetLosses)件、車両条件の不一致が\(automatic.vehicleMismatchLosses)件")
            }

            let served = servedByStore[stores[index].id]
            let storeRevenue = stores[index].pendingManualRevenue
                + stores[index].pendingCustomizationRevenue
                + automatic.revenue
                + (served?.revenue ?? 0)
            let storeCOGS = stores[index].pendingManualCOGS
                + stores[index].pendingCustomizationCOGS
                + automatic.costOfSales
                + (served?.cost ?? 0)
            revenueToCollect += automatic.cashCollected
            if automatic.tradeIns > 0 {
                notes.append("\(stores[index].name)社員：販売商談と同時に下取り車\(automatic.tradeIns)台を在庫化")
            }
            let staffCost = weeklyPersonnelCost(for: stores[index]) + automatic.commission
            let storeRent = weeklyShare(ofMonthly: monthlyRent(for: stores[index]))
            let weeklyAdvertising = weeklyShare(ofMonthly: stores[index].advertising)
            let weeklyFixedCost = weeklyShare(ofMonthly: monthlyOverheadCost(for: stores[index]))
            let storeDepreciation = depreciationCost(of: stores[index])
            let storeClaimCosts = claimCostsByStore[stores[index].id] ?? 0
            let storeProfit = storeRevenue - storeCOGS - staffCost - storeRent - weeklyAdvertising - weeklyFixedCost - storeDepreciation - storeClaimCosts
            stores[index].lastSales = sales
            stores[index].lastRevenue = storeRevenue
            stores[index].lastProfit = storeProfit
            stores[index].causes = makeCauses(demand: demand, concept: conceptMatch, conceptName: derivedBusinessName(for: stores[index]), marketing: advertisingEffect(for: stores[index]), competition: competition, inventory: capacity)
            stores[index].causes.append(ResultCause(
                stores[index].reviewCount == 0 ? "口コミ実績なし" : "来店客口コミ",
                (stores[index].customerReviewAttraction(for: .buyer) - 1) * 5
            ))
            if let draw = assortmentDraw(for: stores[index]), draw.localLift > 0 {
                stores[index].causes.append(ResultCause("展示\(draw.displayedStock)台の品ぞろえ", draw.localLift * 5))
            }
            stores[index].pendingManualSales = 0
            stores[index].pendingManualRevenue = 0
            stores[index].pendingManualCOGS = 0
            stores[index].pendingCustomizationRevenue = 0
            stores[index].pendingCustomizationCOGS = 0
            stores[index].pendingManualNegotiations = 0
            stores[index].pendingPurchaseNegotiations = 0
            totalSales += sales; revenue += storeRevenue; costOfSales += storeCOGS; personnel += staffCost; commission += automatic.commission; rent += storeRent; ads += weeklyAdvertising; depreciation += storeDepreciation; fixed += weeklyFixedCost
        }

        progressEmployeeCareers(notes: &notes)

        let regional = simulateRegionalOperations(notes: &notes)
        totalSales += regional.sales
        revenue += regional.revenue
        revenueToCollect += regional.revenue
        costOfSales += regional.costOfSales
        personnel += Int((Double(regional.fixedCosts) * economicCostMultipliers.storeOverhead).rounded())
        ads += regional.advertising

        let interest = weeklyShare(ofMonthly: monthlyInterest(on: debt))
        let operatingProfit = revenue - costOfSales - personnel - rent - ads - depreciation - fixed - claimCosts
        let ordinaryProfit = operatingProfit - interest
        let interestPaid = payInterest(interest, notes: &notes)
        let extraordinaryProfit = measures.pendingExtraordinary
        notes.append(contentsOf: measures.pendingNotes)
        measures.pendingExtraordinary = 0
        measures.pendingNotes = []
        cash += revenueToCollect - personnel - rent - ads - fixed - interestPaid - claimCosts
        finance = FinanceSnapshot(
            revenue: revenue,
            costOfSales: costOfSales,
            personnel: personnel,
            commission: commission,
            rent: rent,
            advertising: ads,
            depreciation: depreciation,
            fixedCosts: fixed,
            interest: interest,
            customerClaims: claimCosts,
            operatingProfit: operatingProfit,
            extraordinaryProfit: extraordinaryProfit,
            landAssets: finance.landAssets,
            buildingAssets: finance.buildingAssets,
            inventoryAssets: inventoryAssetValue(),
            debt: debt,
            operatingCF: ordinaryProfit + depreciation,
            investingCF: 0,
            financingCF: -interestPaid
        )
        simulateDistrictDynamics(notes: &notes)
        updateMarketConditions(notes: &notes)
        updateLandValues(notes: &notes)
        progressDevelopments(notes: &notes)
        let missedBuyers = expireWeeklyCustomerLeads(notes: &notes)
        progressInventorySaleCampaigns(notes: &notes)
        finalizeSegmentWeek(notes: &notes)
        updateSegmentTrends(at: turn + 1, notes: &notes)
        simulateCompetitors(notes: &notes)
        turn += 1
        if stores.contains(where: \.isOperational) { guide.recordOwnerWeek(remainingEffort: ownerRemainingWorkEffort) }
        ownerWorkEffortUsed = 0
        announceNewModels(notes: &notes)
        weekOfMonth += 1
        if weekOfMonth > 4 {
            weekOfMonth = 1
            month += 1
            if month > 12 { month = 1; year += 1 }
        }
        applyPendingMarketPolicies()
        updateSpecialtyCertifications(notes: &notes)
        let didOpen = progressOpeningPreparation(notes: &notes)
        if didOpen { welcomeFirstCustomers() } else { generateWeeklyCustomerLeads() }
        generateAuctionListings()
        generateNetworkAuctionListings()
        generateCorporateOpportunities()
        unlockFinanceDetails(notes: &notes)
        recalculateAssets()
        companyValue = assessedCompanyValue(latestProfit: ordinaryProfit)
        recordCareerProgress(year: reportYear, sales: totalSales, revenue: revenue, operatingProfit: operatingProfit, ordinaryProfit: ordinaryProfit)
        let achievedMilestones = evaluateMilestones(notes: &notes)
        companyValue = assessedCompanyValue(latestProfit: ordinaryProfit)
        if cash < -GameTuning.StoreCosts.bankruptcyOverdraft {
            financialDistressWeeks += 1
            notes.append("資金危機\(financialDistressWeeks)/2週。融資余力\(max(0, borrowingLimit - debt).currency)、在庫売却、店舗固定費を確認してください")
            if financialDistressWeeks == 1 {
                recordCityEvent(CityEvent(turn: turn, kind: .milestone, title: "資金繰り警報", detail: "支払余力が危険水準です。次週までに資金を回復できなければ経営継続が困難になります", isPositive: false))
            }
        } else {
            financialDistressWeeks = 0
        }
        let headline: String
        if financialDistressWeeks > 0 { headline = "資金危機です。次週までに資金繰りを立て直してください" }
        else if didOpen { headline = "開店の日を迎えました。最初のお客様をお迎えしましょう" }
        else if wasPreparingToOpen { headline = "開店まであと\(openingWeeksRemaining)週間。仕入れと整備を進めましょう" }
        else if let milestone = achievedMilestones.first { headline = "目標達成：\(milestone.title)" }
        else if claimCosts > 0 { headline = "販売後クレームが発生。査定と告知体制を見直しましょう" }
        else if ordinaryProfit > 100 { headline = "好調な一週間。次の仕入れを考えましょう" }
        else if ordinaryProfit >= 0 { headline = "黒字を確保。店舗ごとの差を確認しましょう" }
        else { headline = "赤字です。原因を確認して手を打ちましょう" }
        if !wasPreparingToOpen, totalInventory < stores.count * 5 { notes.append("在庫が少なく、販売機会を逃す店舗があります") }
        let averageInventoryWeeks = averageInventoryWeeks()
        let agingInventory = stores.flatMap(\.inventory).reduce(0) { total, batch in
            total + (inventoryAgeWeeks(for: batch) > 12 ? batch.count : 0)
        }
        if agingInventory > 0 {
            notes.append("12週超の滞留在庫が\(agingInventory)台あります。値引き販売や在庫構成の見直しを検討しましょう")
        }
        let vehicleTransactions = pendingVehicleTransactions
        progressProposals(soldThisWeek: vehicleTransactions, notes: &notes)
        let bulkUnits = vehicleTransactions.reduce(0) { total, record in
            guard case .sale(_, _, _, _, _, _, _, _, let count, let detail) = record,
                  detail.channel == VehicleSaleChannel.bulk else { return total }
            return total + count
        }
        let vehicleCashSummary = makeVehicleCashSummary(from: vehicleTransactions)
        let report = MonthlyReport(
            id: UUID(),
            year: reportYear,
            month: reportMonth,
            week: reportWeek,
            sales: totalSales,
            revenue: revenue,
            costOfSales: costOfSales,
            grossProfit: revenue - costOfSales,
            personnel: personnel,
            commission: commission,
            rent: rent,
            advertising: ads,
            depreciation: depreciation,
            fixedCosts: fixed,
            interest: interest,
            customerClaims: claimCosts,
            operatingProfit: operatingProfit,
            extraordinaryProfit: extraordinaryProfit,
            deferredInterest: interest - interestPaid,
            cashChange: cash - cashAtLastClose,
            serviceGrossProfit: serviceGrossProfit,
            averageInventoryWeeks: averageInventoryWeeks,
            headline: headline,
            notes: notes,
            procurement: procurementReportLines(),
            storeResults: stores.map {
                StoreWeeklyResult(
                    storeID: $0.id,
                    storeName: $0.name,
                    sales: $0.lastSales,
                    revenue: $0.lastRevenue,
                    operatingProfit: $0.lastProfit,
                    causes: $0.causes
                )
            },
            salesSummary: WeeklySalesSummary(
                negotiations: weeklyNegotiations,
                sales: totalSales - consignment.sold - bulkUnits,
                missedBuyers: missedBuyers,
                tradeIns: weeklyTradeIns,
                claimCount: resolvedClaimCount,
                claimCost: claimCosts
            ),
            vehicleCashSummary: vehicleCashSummary,
            vehicleTransactions: vehicleTransactions
        )
        reports.insert(report, at: 0); lastReport = report
        cashAtLastClose = cash
        pendingVehicleTransactions.removeAll()
        let newspaperIssue = makeMarketNewspaperIssue()
        newspaperIssues.insert(newspaperIssue, at: 0)
        if newspaperIssues.count > 12 {
            newspaperIssues.removeLast(newspaperIssues.count - 12)
        }
        if reportWeek == 4 {
            let completedMonth = makeMonthlyPLReport(year: reportYear, month: reportMonth)
            monthlyReports.removeAll { $0.year == reportYear && $0.month == reportMonth }
            monthlyReports.insert(completedMonth, at: 0)
            lastMonthlyReport = completedMonth
        }
        if isFirstTutorialMonth { tutorialStep = .completed }
        let automaticallyShowReport = persistenceEnabled
            ? UserDefaults.standard.object(forKey: "settings.autoShowWeeklyReport") as? Bool ?? true
            : false
        beginWeeklyPresentationSequence(
            includesWeeklyReport: automaticallyShowReport,
            // 開店前の月は利息しか動かないので、月の損益は出さない。
            includesMonthlyPL: automaticallyShowReport && reportWeek == 4 && !wasPreparingToOpen,
            isOpeningDay: didOpen
        )
        if financialDistressWeeks >= 2 { gameOver = true }
        if turn >= maxTurns { gameOver = true }
        recalculateAssets()
    }

    func weeklyComparison(for report: MonthlyReport) -> WeeklyReportComparison? {
        guard let index = reports.firstIndex(where: { $0.id == report.id }),
              reports.indices.contains(index + 1) else { return nil }
        let previous = reports[index + 1]
        return WeeklyReportComparison(
            sales: report.sales - previous.sales,
            revenue: report.revenue - previous.revenue,
            grossProfit: report.grossProfit - previous.grossProfit,
            operatingProfit: report.operatingProfit - previous.operatingProfit,
            cashChange: report.cashChange - previous.cashChange,
            averageInventoryWeeks: report.averageInventoryWeeks - previous.averageInventoryWeeks
        )
    }

    func applyPendingMarketPolicies() {
        for index in stores.indices {
            if var policy = stores[index].pendingMarketPolicy {
                policy.normalize()
                stores[index].marketPolicy = policy
                stores[index].pendingMarketPolicy = nil
                stores[index].marketRepositioningWeeks = 2
            } else if stores[index].marketRepositioningWeeks > 0 {
                stores[index].marketRepositioningWeeks -= 1
            }
        }
    }

    private func makeCauses(demand: Double, concept: Double, conceptName: String, marketing: Double, competition: Double, inventory: Int) -> [ResultCause] {
        var causes = [ResultCause(demand >= 1 ? "地区需要との相性" : "需要とのミスマッチ", (demand - 1) * 4.2)]
        causes.append(ResultCause("\(conceptName)と立地", (concept - 1) * 4.8))
        causes.append(ResultCause("広告", (marketing - 1) * 5))
        causes.append(ResultCause("競合店舗の影響", (competition - 1) * 4.5))
        if inventory < 6 { causes.append(ResultCause("在庫不足", -1.4)) }
        return causes
    }

    private func unlockFinanceDetails(notes: inout [String]) {
        guard turn == 3 else { return }
        unlockedFeatures.insert("財務")
        notes.append("PL・BS・CFの詳細が解放されました")
    }

    private func recordCareerProgress(year: Int, sales: Int, revenue: Int, operatingProfit: Int, ordinaryProfit: Int) {
        careerStatistics.totalSales += sales
        careerStatistics.totalRevenue += revenue
        careerStatistics.totalOperatingProfit += operatingProfit
        careerStatistics.bestWeeklySales = max(careerStatistics.bestWeeklySales, sales)
        if ordinaryProfit > 0 {
            careerStatistics.profitableWeeks += 1
        }
        careerStatistics.salesByYear[year, default: 0] += sales
    }

    private func evaluateMilestones(notes: inout [String]) -> [BusinessMilestoneID] {
        let achieved = milestoneStatuses.compactMap { status -> BusinessMilestoneID? in
            guard !status.isCompleted, status.current >= status.target else { return nil }
            return status.id
        }

        for milestone in achieved {
            careerStatistics.completedMilestones.insert(milestone)
            switch milestone {
            case .salesFoundation:
                cash += 250
                finance.financingCF += 250
            case .annualSales100:
                break
            case .districtLeader:
                for index in stores.indices where leadingDistricts.contains(where: {
                    plot(id: stores[index].plotID)?.district == $0
                }) {
                    stores[index].reputation = min(1.25, stores[index].reputation + 0.05)
                }
                nationalBrandStrength = min(1.45, nationalBrandStrength + 0.05)
            case .nationalExpansion:
                unlockedFeatures.insert("全国展開")
            case .lifetimeSales500:
                nationalBrandStrength = min(1.45, nationalBrandStrength + 0.10)
                for index in stores.indices {
                    stores[index].reputation = min(1.25, stores[index].reputation + 0.03)
                }
            }

            let event = CityEvent(
                turn: turn,
                kind: .milestone,
                title: "目標達成：\(milestone.title)",
                detail: "\(milestone.detail)。報酬：\(milestone.reward)",
                isPositive: true
            )
            recordCityEvent(event)
            notes.append("\(event.title)（\(milestone.reward)）")
        }
        return achieved
    }
}
