import Foundation

/// 何週間分かの週報を合わせた損益と、車の売買の現金。
struct ManagementFigures: ProfitStatement {
    let weeks: Int
    let sales: Int
    let revenue: Int
    let costOfSales: Int
    let personnel: Int
    let commission: Int
    let rent: Int
    let advertising: Int
    let depreciation: Int
    let fixedCosts: Int
    let interest: Int
    let deferredInterest: Int
    let customerClaims: Int
    let operatingProfit: Int
    let extraordinaryProfit: Int
    let serviceGrossProfit: Int
    let cashChange: Int
    let vehicleReceipts: Int
    let vehiclePayments: Int

    init(_ reports: some Collection<MonthlyReport>) {
        func total(_ value: (MonthlyReport) -> Int) -> Int { reports.reduce(0) { $0 + value($1) } }
        weeks = reports.count
        sales = total(\.sales)
        revenue = total(\.revenue)
        costOfSales = total(\.costOfSales)
        personnel = total(\.personnel)
        commission = total(\.commission)
        rent = total(\.rent)
        advertising = total(\.advertising)
        depreciation = total(\.depreciation)
        fixedCosts = total(\.fixedCosts)
        interest = total(\.interest)
        deferredInterest = total(\.deferredInterest)
        customerClaims = total(\.customerClaims)
        operatingProfit = total(\.operatingProfit)
        extraordinaryProfit = total(\.extraordinaryProfit)
        serviceGrossProfit = total(\.serviceGrossProfit)
        cashChange = total(\.cashChange)
        vehicleReceipts = total(\.vehicleCashSummary.salesCashReceived)
        vehiclePayments = total(\.vehicleCashSummary.acquisitionCashPaid)
    }

    /// 期間中に現金で払った、車の仕入れのほかの経費と利息。
    var cashExpenses: Int { personnel + rent + advertising + fixedCosts + customerClaims + interest - deferredInterest }
    /// 車検などの粗利で払えない固定費を、車の限界利益で払い切るのに要る台数。
    var breakEvenUnits: Int? {
        let contribution = contributionProfit - serviceGrossProfit
        guard sales > 0, contribution > 0 else { return nil }
        return (max(0, totalFixedCosts - serviceGrossProfit) * sales + contribution - 1) / contribution
    }
}

/// 今の店と社員のままで、1か月にかかる費用。売れても売れなくても出ていく。
struct MonthlyCommitment {
    var payroll = 0
    var rent = 0
    var advertising = 0
    var overhead = 0
    var depreciation = 0
    var interest = 0
    /// 支払いを待ってもらっている間の利息。費用にはなるが、現金は出ない。
    var deferredInterest = 0

    var fixedCosts: Int { payroll + rent + advertising + overhead + depreciation }
    /// 減価償却は現金が出ないので除き、利息を足す。
    var cash: Int { payroll + rent + advertising + overhead + interest - deferredInterest }
}

extension GameEngine {
    var endingEvaluation: EndingEvaluation {
        let assetScore = min(45, max(0, Int(Double(companyValue) / 100_000.0 * 45.0)))
        let averageReputation = stores.isEmpty ? 0.65 : stores.reduce(0.0) { $0 + $1.reputation } / Double(stores.count)
        let reputationScore = min(10, max(0, Int((averageReputation - 0.65) / 0.60 * 10.0)))
        let customerScore = min(10, stores.reduce(0) { $0 + $1.customers.count } / GameTuning.Ending.customersPerPoint)
        let specialtyPoints = GameTuning.Ending.specialtyPointsForTier
        let specialtyScore = switch stores.compactMap({ activeSpecialty(of: $0)?.tier }).max() ?? 0 {
        case 0: 0
        case 1: specialtyPoints.first
        case 2: specialtyPoints.second
        default: specialtyPoints.third
        }
        let salesScore = min(25, max(0, careerStatistics.totalSales / 20))
        let total = min(100, assetScore + reputationScore + customerScore + specialtyScore + salesScore)
        let rank: EndingRank
        switch total {
        case 85...: rank = .s
        case 70...: rank = .a
        case 55...: rank = .b
        case 35...: rank = .c
        default: rank = .d
        }
        return EndingEvaluation(
            rank: rank, totalScore: total, assetScore: assetScore, reputationScore: reputationScore,
            customerScore: customerScore, specialtyScore: specialtyScore, salesScore: salesScore
        )
    }

    var milestoneCreditBonus: Int {
        careerStatistics.completedMilestones.contains(.annualSales100) ? 10_000 : 0
    }

    func borrow(_ amount: Int) {
        guard amount > 0, debt + amount <= borrowingLimit else { return }
        debt += amount; cash += amount; finance.financingCF += amount
        if cash >= -GameTuning.StoreCosts.bankruptcyOverdraft { financialDistressWeeks = 0 }
        save()
    }

    func repay(_ amount: Int) {
        let actual = min(amount, debt, cash)
        debt -= actual; cash -= actual; finance.financingCF -= actual
        save()
    }

    /// 純資産に、もうける力の分を足した額。1週だけの当たりで跳ね上がらないよう、直近の週の平均の利益で見る。
    /// 記録が足りないうちは、ある分だけの平均。`latestProfit` は、まだ記録に入っていない今週の、利息を引いた後の利益。
    func assessedCompanyValue(latestProfit: Int) -> Int {
        let recent = [latestProfit] + reports.prefix(GameTuning.CompanyValue.averagedWeeks - 1).map(\.ordinaryProfit)
        let earningPower = recent.reduce(0, +) * GameTuning.CompanyValue.weeklyProfitMultiple / recent.count
        return max(0, cash + finance.landAssets + finance.buildingAssets + finance.inventoryAssets - debt + max(0, earningPower))
    }

    var borrowingLimit: Int {
        // 返済の相談をしている間は、新しくは借りられない。
        let limit = borrowingLimit(landAssets: finance.landAssets, buildingAssets: finance.buildingAssets)
        return measures.isDeferringInterest ? min(limit, debt) : limit
    }

    /// 土地と建物の額が変わったときの、借りられる上限。
    func borrowingLimit(landAssets: Int, buildingAssets: Int) -> Int {
        let creditMarketMultiplier = 0.65
            + (economicState.creditAvailabilityIndex - 0.55) / (1.25 - 0.55) * 0.50
        let base = Int((Double(borrowingLimitBeforeCredit(landAssets: landAssets, buildingAssets: buildingAssets)) * creditMarketMultiplier).rounded())
        switch creditRating {
        case "C": return base * 3 / 4
        case "B": return base * 9 / 10
        default: return base
        }
    }

    var effectiveAnnualBorrowingRatePercent: Double {
        let spread: Double = switch creditRating {
        case "C": 5.0
        case "B": 3.0
        default: 1.5
        }
        return min(13, economicState.baseInterestRatePercent + spread)
    }

    var creditMarketConditionLabel: String {
        switch economicState.creditAvailabilityIndex {
        case ..<0.82: "信用収縮"
        case ..<0.95: "融資慎重"
        case 1.08...: "融資積極"
        default: "通常"
        }
    }

    /// 月額のうち、今週に計上する分。4で割った余りは月の初めの週に1ずつ足し、1か月の合計を月額にそろえる。
    func weeklyShare(ofMonthly amount: Int) -> Int {
        amount / 4 + (weekOfMonth <= amount % 4 ? 1 : 0)
    }

    /// 1か月に払う店の維持費。物価の指数で上下する。
    func monthlyOverheadCost(for store: Store) -> Int {
        Int((Double(store.overheadMonthlyCost) * economicCostMultipliers.storeOverhead).rounded())
    }

    /// 1か月の土地の費用。借りている区画の賃料と、持っている区画の固定資産税。
    func monthlyRent(for store: Store) -> Int {
        store.leaseContracts.reduce(0) { $0 + $1.monthlyRent } + monthlyLandTax(for: store)
    }

    func monthlyLandTax(for store: Store) -> Int { monthlyLandTax(onPrice: ownedPlots(of: store).reduce(0) { $0 + $1.price }) }

    func monthlyLandTax(onPrice price: Int) -> Int {
        Int((Double(price) * GameTuning.Land.annualTaxRate / 12).rounded())
    }

    func ownedPlots(of store: Store) -> [LandPlot] { store.ownedPlotIDs.compactMap { plot(id: $0) } }

    var monthlyCommitment: MonthlyCommitment {
        var total = MonthlyCommitment(interest: monthlyInterest(on: debt))
        total.deferredInterest = total.interest * min(4, measures.deferralWeeksRemaining) / 4
        for store in stores where store.isOperational {
            total.payroll += monthlyPersonnelCost(for: store)
            total.rent += monthlyRent(for: store)
            total.advertising += store.advertising
            total.overhead += monthlyOverheadCost(for: store)
            total.depreciation += depreciationCost(of: store, weeks: 4)
        }
        for store in stores where store.isIdle {
            let idle = monthlyIdleCost(for: store)
            total.payroll += idle.payroll
            total.rent += idle.rent
            total.overhead += idle.overhead
            total.depreciation += idle.depreciation
        }
        for operation in regionalOperations {
            total.overhead += Int((Double(operation.monthlyFixedCosts) * economicCostMultipliers.storeOverhead).rounded())
            total.advertising += operation.advertisingBudget
        }
        return total
    }

    /// 建物と設備を20年で償却する、今週からの費用。累計の差で割り振るので、端数が消えない。
    func depreciationCost(of store: Store, weeks: Int = 1) -> Int {
        let total = store.type.buildCost + store.facilityInvestment
        let periods = GameTuning.StoreCosts.depreciationWeeks
        return total * (turn + weeks) / periods - total * turn / periods
    }

    /// 1か月に払う利息。1年は12か月（48週）。
    func monthlyInterest(on debt: Int) -> Int {
        max(0, Int((Double(debt) * effectiveAnnualBorrowingRatePercent / 100 / 12).rounded()))
    }

    private func borrowingLimitBeforeCredit(landAssets: Int, buildingAssets: Int) -> Int {
        let collateral = landAssets * 6 / 10 + buildingAssets * 3 / 10
        return max(15_000, collateral + 12_000) + milestoneCreditBonus
    }

    var creditRating: String {
        let utilization = Double(debt) / Double(max(1, borrowingLimitBeforeCredit(
            landAssets: finance.landAssets, buildingAssets: finance.buildingAssets
        )))
        let recent = reports.prefix(4)
        let losses = recent.filter { $0.ordinaryProfit < 0 }.count
        if financialDistressWeeks > 0 || measures.isDeferringInterest || utilization >= 0.90 || losses >= 3 { return "C" }
        if utilization >= 0.60 || losses >= 2 { return "B" }
        return "A"
    }

    var financialDistressMessage: String? {
        guard financialDistressWeeks > 0 else { return nil }
        return "資金危機 \(financialDistressWeeks)/2週：次の週間処理までに借入、在庫売却、固定費削減で現金を回復してください"
    }

    func makeVehicleCashSummary(from transactions: [VehicleTransactionRecord]) -> WeeklyVehicleCashSummary {
        var salesRevenue = 0
        var salesCash = 0
        var acquisitionValue = 0
        var acquisitionCash = 0
        var tradeInAllowance = 0
        for transaction in transactions {
            switch transaction {
            case .sale(_, _, _, _, _, _, _, _, let count, let detail):
                salesRevenue += detail.salePrice * count
                salesCash += detail.cashImpact
            case .acquisition(_, _, _, _, _, _, _, let count, let detail):
                acquisitionValue += detail.paidAmount * count
                acquisitionCash += detail.cashImpact
                if detail.source == .tradeIn {
                    tradeInAllowance += detail.paidAmount * count
                }
            }
        }
        return WeeklyVehicleCashSummary(
            salesRevenue: salesRevenue,
            salesCashReceived: salesCash,
            acquisitionValue: acquisitionValue,
            acquisitionCashPaid: acquisitionCash,
            tradeInAllowance: tradeInAllowance,
            netVehicleCash: salesCash - acquisitionCash
        )
    }

    func recordVehicleAcquisition(
        storeID: UUID,
        source: ProcurementSource,
        modelID: String,
        category: VehicleCategory,
        count: Int,
        unitCost: Int,
        cashImpact: Int,
        modelYear: Int,
        mileage: Int,
        quality: Double,
        arrivalTurn: Int?,
        dispositionPlan: InventoryDispositionPlan,
        fault: MechanicalFaultSeverity = .none
    ) {
        guard let store = stores.first(where: { $0.id == storeID }) else { return }
        // 改造するつもりの車と故障した車は、工房の見積もりと同じ費用と売値で見込む。それ以外は、この店の値札で見込む。
        let unit = InventoryBatch(
            modelID: modelID, category: category, count: 1, averageCost: unitCost, quality: quality,
            modelYear: modelYear, mileage: mileage, acquiredTurn: turn, fault: fault
        )
        let plan = dispositionPlan.plannedProject.flatMap {
            workshopProjectPreview(for: unit, in: store, kind: $0, grade: dispositionPlan.plannedGrade)
        } ?? (fault == .none ? nil : workshopProjectPreview(for: unit, in: store, kind: .repair))
        let preparationCost = plan?.cost ?? 0
        let expectedSale = plan?.projectedSalePrice ?? plot(id: store.plotID).map {
            saleQuote(for: unit, store: store, district: $0.district).price
        } ?? unitCost
        pendingVehicleTransactions.append(.acquisition(
            id: UUID(), turn: turn, storeID: storeID, storeName: store.name,
            modelID: modelID, category: category,
            powertrain: VehicleCatalog.entry(id: modelID)?.powertrain ?? .gasoline,
            count: count,
            detail: .init(
                source: source,
                paidAmount: unitCost,
                cashImpact: cashImpact,
                expectedSalePrice: expectedSale,
                expectedCustomizationCost: preparationCost,
                expectedGrossProfit: expectedSale - unitCost - preparationCost,
                arrivalTurn: arrivalTurn,
                dispositionPlan: dispositionPlan
            )
        ))
    }

    func recordVehicleSale(
        storeID: UUID,
        batch: InventoryBatch,
        count: Int,
        channel: String,
        unitPrice: Int,
        totalCashImpact: Int
    ) {
        guard let store = stores.first(where: { $0.id == storeID }) else { return }
        pendingVehicleTransactions.append(.sale(
            id: UUID(), turn: turn, storeID: storeID, storeName: store.name,
            modelID: batch.modelID, category: batch.category,
            powertrain: VehicleCatalog.entry(id: batch.modelID)?.powertrain ?? .gasoline,
            productState: batch.productState, count: count,
            detail: .init(channel: channel, salePrice: unitPrice, bookCost: batch.averageCost, cashImpact: totalCashImpact)
        ))
    }

    func makeMonthlyPLReport(year: Int, month: Int) -> MonthlyPLReport {
        let weeks = reports
            .filter { $0.year == year && $0.month == month }
            .sorted { $0.week < $1.week }
        return monthlySummary(id: UUID(), year: year, month: month, weeks: weeks,
                              endingCash: cash, debt: debt, inventoryAssets: inventoryAssetValue(),
                              companyValue: companyValue)
    }

    func monthlySummary(
        id: UUID, year: Int, month: Int, weeks: [MonthlyReport],
        endingCash: Int, debt: Int, inventoryAssets: Int, companyValue: Int
    ) -> MonthlyPLReport {
        MonthlyPLReport(
            id: id,
            year: year,
            month: month,
            weeklyReports: weeks,
            sales: weeks.reduce(0) { $0 + $1.sales },
            revenue: weeks.reduce(0) { $0 + $1.revenue },
            costOfSales: weeks.reduce(0) { $0 + $1.costOfSales },
            grossProfit: weeks.reduce(0) { $0 + $1.grossProfit },
            personnel: weeks.reduce(0) { $0 + $1.personnel },
            commission: weeks.reduce(0) { $0 + $1.commission },
            rent: weeks.reduce(0) { $0 + $1.rent },
            advertising: weeks.reduce(0) { $0 + $1.advertising },
            depreciation: weeks.reduce(0) { $0 + $1.depreciation },
            fixedCosts: weeks.reduce(0) { $0 + $1.fixedCosts },
            interest: weeks.reduce(0) { $0 + $1.interest },
            customerClaims: weeks.reduce(0) { $0 + $1.customerClaims },
            operatingProfit: weeks.reduce(0) { $0 + $1.operatingProfit },
            extraordinaryProfit: weeks.reduce(0) { $0 + $1.extraordinaryProfit },
            cashChange: weeks.reduce(0) { $0 + $1.cashChange },
            averageInventoryWeeks: weeks.isEmpty
                ? averageInventoryWeeks()
                : weeks.reduce(0) { $0 + $1.averageInventoryWeeks } / Double(weeks.count),
            endingCash: endingCash,
            debt: debt,
            inventoryAssets: inventoryAssets,
            companyValue: companyValue
        )
    }

    func recalculateAssets() {
        finance.landAssets = stores.flatMap(ownedPlots).reduce(0) { $0 + $1.price }
        finance.buildingAssets = stores.reduce(0) { $0 + $1.type.buildCost + $1.facilityInvestment }
            + regionalOperations.reduce(0) { $0 + $1.officeLevel * 2_400 + $1.franchiseStores * 1_100 + $1.acquiredStores * 4_200 }
        finance.inventoryAssets = inventoryAssetValue()
        finance.debt = debt
    }

    func inventoryAssetValue() -> Int {
        let local = stores.reduce(0) { total, store in
            let district = plot(id: store.plotID)?.district ?? .downtown
            return total + store.inventory.reduce(0) { subtotal, batch in
                guard batch.isRareClassic else { return subtotal + batch.averageCost * batch.count }
                return subtotal + vehicleWholesaleValue(
                    modelID: batch.modelID,
                    category: batch.category,
                    modelYear: batch.modelYear,
                    mileage: batch.mileage,
                    quality: batch.quality,
                    in: district
                ) * batch.count
            }
        }
        let regional = regionalOperations.flatMap(\.inventory).reduce(0) { subtotal, batch in
            guard batch.isRareClassic else { return subtotal + batch.averageCost * batch.count }
            return subtotal + vehicleWholesaleValue(
                modelID: batch.modelID,
                category: batch.category,
                modelYear: batch.modelYear,
                mileage: batch.mileage,
                quality: batch.quality,
                in: .downtown
            ) * batch.count
        }
        return local + regional
            + auctionConsignments.reduce(0) { $0 + $1.vehicle.averageCost }
            + intercityShipments.reduce(0) { $0 + $1.unitCost * $1.count }
    }
}
