import Foundation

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
    /// 記録が足りないうちは、ある分だけの平均。`latestProfit` は、まだ記録に入っていない今週の営業利益。
    func assessedCompanyValue(latestProfit: Int) -> Int {
        let recent = [latestProfit] + reports.prefix(GameTuning.CompanyValue.averagedWeeks - 1).map(\.operatingProfit)
        let earningPower = recent.reduce(0, +) * GameTuning.CompanyValue.weeklyProfitMultiple / recent.count
        return max(0, cash + finance.landAssets + finance.buildingAssets + finance.inventoryAssets - debt + max(0, earningPower))
    }

    var borrowingLimit: Int {
        let creditMarketMultiplier = 0.65
            + (economicState.creditAvailabilityIndex - 0.55) / (1.25 - 0.55) * 0.50
        let base = Int((Double(borrowingLimitBeforeCredit) * creditMarketMultiplier).rounded())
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

    func monthlyRent(for store: Store) -> Int {
        store.acquisition == .lease ? store.leaseContracts.reduce(0) { $0 + $1.monthlyRent } : 0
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

    private var borrowingLimitBeforeCredit: Int {
        let collateral = finance.landAssets * 6 / 10 + finance.buildingAssets * 3 / 10
        return max(15_000, collateral + 12_000) + milestoneCreditBonus
    }

    var creditRating: String {
        let utilization = Double(debt) / Double(max(1, borrowingLimitBeforeCredit))
        let recent = reports.prefix(4)
        let losses = recent.filter { $0.operatingProfit < 0 }.count
        if financialDistressWeeks > 0 || utilization >= 0.90 || losses >= 3 { return "C" }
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
        // 改造するつもりの車は、工房の見積もりと同じ費用と売値で見込む。
        let plan = dispositionPlan.plannedProject.flatMap {
            workshopProjectPreview(
                for: InventoryBatch(
                    modelID: modelID, category: category, count: 1, averageCost: unitCost, quality: quality,
                    modelYear: modelYear, mileage: mileage, acquiredTurn: turn, fault: fault
                ),
                in: store, kind: $0, grade: dispositionPlan.plannedGrade
            )
        }
        let customizationCost = plan?.cost ?? 0
        let expectedSale = plan?.projectedSalePrice ?? plot(id: store.plotID).map {
            vehicleRetailValue(modelID: modelID, category: category, modelYear: modelYear, mileage: mileage, quality: quality, in: $0.district)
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
                expectedCustomizationCost: customizationCost,
                expectedGrossProfit: expectedSale - unitCost - customizationCost,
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
            rent: weeks.reduce(0) { $0 + $1.rent },
            advertising: weeks.reduce(0) { $0 + $1.advertising },
            depreciation: weeks.reduce(0) { $0 + $1.depreciation },
            fixedCosts: weeks.reduce(0) { $0 + $1.fixedCosts },
            interest: weeks.reduce(0) { $0 + $1.interest },
            customerClaims: weeks.reduce(0) { $0 + $1.customerClaims },
            operatingProfit: weeks.reduce(0) { $0 + $1.operatingProfit },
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
        finance.landAssets = stores.filter { $0.acquisition == .purchase }.reduce(0) { total, store in
            total + store.plotIDs.compactMap { plot(id: $0)?.price }.reduce(0, +)
        }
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
