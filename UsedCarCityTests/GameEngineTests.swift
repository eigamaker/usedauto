import XCTest
@testable import UsedCarCity

@MainActor
final class GameEngineTests: XCTestCase {
    private struct BalanceSnapshot {
        let cash: Int
        let companyValue: Int
        let sales: Int
        let survived: Bool
        let maximumShare: Double
    }

    private enum BusinessProfile: CaseIterable {
        case family, discount, quality, business

        var name: String {
            switch self {
            case .family: "ファミリー"
            case .discount: "低価格"
            case .quality: "品質"
            case .business: "法人"
            }
        }
        var district: DistrictKind {
            switch self {
            case .family: .suburb
            case .discount: .station
            case .quality: .downtown
            case .business: .industrial
            }
        }
        var storeType: StoreType {
            switch self {
            case .family: .standard
            // 工業地区に出せるのは、小型店と大型店だけ。法人営業窓口は2区画以上の店に置ける。
            case .business: .roadside
            case .discount: .standard
            case .quality: .standard
            }
        }
        var purpose: CustomerPurpose {
            switch self {
            case .family: .family
            case .discount, .quality: .general
            case .business: .corporate
            }
        }
        var categories: Set<VehicleCategory> {
            switch self {
            case .family: [.kei, .compact, .minivan]
            case .discount: [.kei, .compact]
            case .quality: [.sedan, .suv]
            case .business: [.minivan, .pickup]
            }
        }
        var facilities: Set<StoreFacility> {
            switch self {
            case .family: [.kidsSpace]
            case .discount: [.serviceWorkshop]
            case .quality: [.importLounge]
            case .business: [.corporateDesk]
            }
        }
    }

    private func startPlayableGame(
        _ game: GameEngine,
        plan: BusinessProfile = .family,
        simulationSeed: Int? = nil
    ) {
        game.startNewGame(simulationSeed: simulationSeed)
        let preferred = game.anyLotFoundingSelection.candidates.first(where: { $0.district == plan.district })
        let candidates = ([preferred].compactMap { $0 } + game.plots.filter { $0.district == plan.district })
        let plot = candidates.first { candidate in
            guard candidate.district == plan.district, candidate.development == nil else { return false }
            guard case .available = candidate.occupant else { return false }
            return game.footprintPlots(startingAt: candidate, type: plan.storeType, mode: .lease).count == plan.storeType.requiredGridCells
        }!
        let footprint = game.footprintPlots(startingAt: plot, type: plan.storeType, mode: .lease)
        let facilities = plan.facilities
        let totalBuildCost = game.totalBuildCost(for: footprint, type: plan.storeType, mode: .lease, facilities: facilities)
        let openingWorkingCapital = 2_500
        let loan = max(0, totalBuildCost + openingWorkingCapital - game.cash)
        XCTAssertTrue(game.buildOpenedStore(
            on: plot,
            type: plan.storeType,
            mode: .lease,
            marketPolicy: StoreMarketPolicy(priorityCategories: plan.categories, targetPurpose: plan.purpose),
            facilities: facilities,
            loanAmount: loan
        ))
        let store = game.stores[0]
        for category in game.recommendedCategories(for: plot.district).prefix(2) {
            XCTAssertTrue(game.buyOpeningInventory(category: category, count: 2, storeID: store.id))
        }
        game.stores[0].pendingPurchaseNegotiations = 0
        game.completeTutorial()
    }

    /// 投資の試算が読む実績だけを入れた、1週分の記録。
    private func weeklyReport(
        for store: Store, claims: Int = 0, profit: Int = 0, _ transactions: [VehicleTransactionRecord]
    ) -> MonthlyReport {
        // 店の「販売台数」には、業者オークションに出した車も入る。
        let sales = transactions.reduce(0) {
            guard case .sale(_, _, _, _, _, _, _, _, let count, _) = $1 else { return $0 }
            return $0 + count
        }
        return MonthlyReport(
            id: UUID(), year: 2_000, month: 1, week: 1, sales: sales, revenue: 0, costOfSales: 0, grossProfit: 0, personnel: 0,
            commission: 0, rent: 0, advertising: 0, depreciation: 0, fixedCosts: 0, interest: 0, customerClaims: claims, operatingProfit: profit,
            cashChange: 0, serviceGrossProfit: 0, averageInventoryWeeks: 0, headline: "", notes: [], procurement: [],
            storeResults: [StoreWeeklyResult(
                storeID: store.id, storeName: store.name, sales: sales, revenue: 1, operatingProfit: 1, causes: []
            )],
            salesSummary: WeeklySalesSummary(negotiations: 0, sales: 0, missedBuyers: 0, tradeIns: 0, claimCount: 0, claimCost: claims),
            vehicleCashSummary: .empty,
            vehicleTransactions: transactions
        )
    }

    private func sale(at store: Store, count: Int = 1, channel: String = "店頭販売", price: Int = 300, gross: Int = 80) -> VehicleTransactionRecord {
        .sale(
            id: UUID(), turn: 0, storeID: store.id, storeName: store.name, modelID: "", category: .compact, powertrain: .gasoline,
            productState: .stock, count: count,
            detail: .init(channel: channel, salePrice: price, bookCost: price - gross, cashImpact: price)
        )
    }

    private func purchase(for store: Store, count: Int, paid: Int = 0, arrivalTurn: Int? = nil) -> VehicleTransactionRecord {
        .acquisition(
            id: UUID(), turn: 0, storeID: store.id, storeName: store.name, modelID: "", category: .compact, powertrain: .gasoline,
            count: count,
            detail: .init(
                source: arrivalTurn == nil ? .storePurchase : .auction, paidAmount: paid, cashImpact: 0, expectedSalePrice: 0,
                expectedCustomizationCost: 0, expectedGrossProfit: 0, arrivalTurn: arrivalTurn, dispositionPlan: .retail
            )
        )
    }

    /// 競合の全店の在庫を、本命の車種だけの決まった台数にそろえる。
    private func stockCompetitors(_ game: GameEngine, vehiclesPerBranch count: Int) {
        for index in game.competitors.indices {
            let category = game.competitors[index].category
            for branchIndex in game.competitors[index].branches.indices {
                game.competitors[index].branches[branchIndex].inventory = [CompetitorInventoryBucket(
                    category: category, count: count, averageCost: category.purchaseCost, averageQuality: 0.76
                )]
            }
        }
    }

    private func runBalanceScenario(
        plan: BusinessProfile,
        capital: Int,
        policy: StoreMarketPolicy,
        employeeScale: Int,
        advertising: Int,
        openingInventoryTarget: Int,
        scenarioSeed: Int,
        weeks: Int = 52
    ) -> BalanceSnapshot {
        let game = GameEngine()
        game.resetGame(simulationSeed: scenarioSeed)
        startPlayableGame(game, plan: plan, simulationSeed: scenarioSeed)
        game.cash = capital
        game.stores[0].marketPolicy = policy
        game.stores[0].pendingMarketPolicy = nil
        game.stores[0].advertising = advertising
        let roles: [EmployeeAssignment] = [.sales, .procurement, .service]
        game.stores[0].employees = (0..<employeeScale).map { index in
            let role = roles[index % roles.count]
            return StoreEmployee(
                name: "固定\(scenarioSeed)-\(index)",
                salesSkill: 72 + (scenarioSeed + index * 3) % 18,
                procurementSkill: 72 + (scenarioSeed * 2 + index * 5) % 18,
                serviceSkill: 70 + (scenarioSeed * 5 + index * 2) % 18,
                monthlySalary: 40, assignment: role
            )
        }
        game.stores[0].salesControlMode = .employee
        game.stores[0].procurementControlMode = .employee
        game.stores[0].serviceControlMode = .employee
        game.stores[0].storePurchasePolicy.weeklyBudget = 0
        game.stores[0].automaticServiceTargetQuality = 80

        let stockingOrder = policy.priorityCategories.isEmpty
            ? VehicleCategory.allCases
            : policy.priorityCategories.sorted { $0.rawValue < $1.rawValue }
        var orderIndex = scenarioSeed
        while game.stores[0].inventoryCount < openingInventoryTarget {
            let category = stockingOrder[orderIndex % stockingOrder.count]
            let count = min(3, openingInventoryTarget - game.stores[0].inventoryCount)
            guard game.buyInventory(category: category, count: count, storeID: game.stores[0].id) else { break }
            orderIndex += 1
        }

        for _ in 0..<weeks where !game.gameOver { game.advanceWeek() }
        return BalanceSnapshot(
            cash: game.cash,
            companyValue: game.companyValue,
            sales: game.reports.reduce(0) { $0 + $1.sales },
            survived: !game.gameOver && game.turn >= weeks,
            maximumShare: game.stores.map { game.marketShare(for: $0) }.max() ?? 0
        )
    }

    func testNewGameCreatesSixCoastalDistrictsWithDerivedPlots() {
        let game = GameEngine()
        game.resetGame()
        let map = CityMapDefinition.suihama
        XCTAssertEqual(game.plots.count, 179)
        XCTAssertEqual(game.districts.count, 6)
        XCTAssertEqual(game.plots.count, map.parcels.compactMap(\.legacyPlotID).count)
        for district in DistrictKind.allCases {
            let districtPlots = game.plots.filter { $0.district == district }
            XCTAssertEqual(
                districtPlots.count,
                map.parcels.filter { $0.district == district && $0.legacyPlotID != nil }.count
            )
            XCTAssertEqual(
                Set(districtPlots.map(\.localNumber)),
                Set(1...districtPlots.count)
            )
        }
    }

    func testGameplayPlotsAreDerivedFromAuthoritativeGridParcels() throws {
        let game = GameEngine()
        game.resetGame()
        let map = CityMapDefinition.suihama

        XCTAssertEqual(Set(game.plots.map(\.id)), Set(map.parcels.compactMap(\.legacyPlotID)))
        for plot in game.plots {
            let parcel = try XCTUnwrap(map.parcel(legacyPlotID: plot.id))
            XCTAssertEqual(plot.district, parcel.district)
            XCTAssertEqual(plot.area, parcel.areaSquareMeters)
            XCTAssertEqual(plot.price, try XCTUnwrap(parcel.price))
            XCTAssertEqual(plot.isForSale, parcel.isPurchasable)
            XCTAssertEqual(plot.isForLease, parcel.isPurchasable)
            let object = map.objects.first(where: { $0.parcelID == parcel.id })
            switch object?.kind {
            case .building:
                XCTAssertEqual(plot.currentUse, .ambientBuilding(assetID: try XCTUnwrap(object?.assetID)))
            case .parking:
                XCTAssertEqual(plot.currentUse, .surfaceParking)
            case nil:
                XCTAssertEqual(plot.currentUse, .vacant)
            }
        }
    }

    func testInitialCompetitorsUseSemanticDistrictPlacements() throws {
        let game = GameEngine()
        game.resetGame()

        XCTAssertTrue(game.competitors.allSatisfy { $0.plotIDs.count == 2 })
        let occupiedDistricts = try Set(game.competitors.flatMap(\.plotIDs).map { plotID in
            let plot = try XCTUnwrap(game.plot(id: plotID))
            XCTAssertNotEqual(plot.structure, .vacant)
            return plot.district
        })
        XCTAssertEqual(occupiedDistricts, Set(DistrictKind.allCases))
    }

    func testInitialVacancyMatchesTheAuthoritativeGridMap() throws {
        let game = GameEngine()
        game.resetGame()
        let map = CityMapDefinition.suihama

        for plot in game.plots {
            let parcel = try XCTUnwrap(map.parcel(legacyPlotID: plot.id))
            let hasBuilding = map.objects.contains {
                $0.parcelID == parcel.id && $0.kind == .building
            }
            XCTAssertEqual(plot.structure != .vacant, hasBuilding, parcel.id)
        }
        XCTAssertTrue(game.plots.allSatisfy { $0.isForSale && $0.isForLease })
    }

    func testStandardStoreCombinesTwoCellsAndDemolishesBothBuildings() {
        let game = GameEngine()
        game.resetGame()
        game.startNewGame()
        let plot = game.anyLotFoundingSelection.candidates.first(where: { $0.district == .suburb })!
        let footprint = game.footprintPlots(startingAt: plot, type: .standard)

        XCTAssertEqual(footprint.count, 2)
        let demolitionCost = game.demolitionCost(for: footprint)
        XCTAssertTrue(game.buildOpenedStore(on: plot, type: .standard, mode: .lease, marketPolicy: StoreMarketPolicy(priorityCategories: [.minivan], targetPurpose: .family), facilities: [.kidsSpace], loanAmount: 0))

        let store = game.stores[0]
        XCTAssertEqual(store.plotIDs.count, 2)
        XCTAssertEqual(Set(store.plotIDs), Set(footprint.map(\.id)))
        XCTAssertTrue(store.plotIDs.allSatisfy { game.plot(id: $0)?.structure == .vacant })
        XCTAssertGreaterThanOrEqual(demolitionCost, 0)
    }

    func testMultiCellBreakEvenIncludesEveryOccupiedPlot() {
        let game = GameEngine()
        game.resetGame()
        game.startNewGame()
        let plot = game.anyLotFoundingSelection.candidates.first(where: { $0.district == .suburb })!
        let footprint = game.footprintPlots(startingAt: plot, type: .standard)
        XCTAssertEqual(footprint.count, StoreType.standard.requiredGridCells)

        let rent = footprint.reduce(0) { $0 + $1.monthlyRent }
        let expectedLease = max(3, Int(ceil(Double(StoreType.standard.monthlyFixedCost + rent + 80) / 32.0)))
        XCTAssertEqual(game.breakEvenSales(for: plot, type: .standard, mode: .lease), expectedLease)

        let landValue = footprint.reduce(0) { $0 + $1.price }
        let expectedPurchase = max(3, Int(ceil(Double(StoreType.standard.monthlyFixedCost + max(12, landValue / 360) + 80) / 32.0)))
        XCTAssertEqual(game.breakEvenSales(for: plot, type: .standard, mode: .purchase), expectedPurchase)
    }

    func testRoadsideStoreUsesThreeContiguousGridCells() {
        let game = GameEngine()
        game.resetGame()
        game.cash = 100_000
        let plot = game.plots.first(where: {
            if case .available = $0.occupant {
                return game.footprintPlots(startingAt: $0, type: .roadside).count == 3
            }
            return false
        })!

        XCTAssertTrue(game.buildStore(on: plot, type: .roadside, mode: .purchase, marketPolicy: StoreMarketPolicy(priorityCategories: [.minivan, .pickup], targetPurpose: .corporate), facilities: [.corporateDesk], loanAmount: 0))
        XCTAssertEqual(game.stores[0].plotIDs.count, 3)
        let parcels = game.stores[0].plotIDs.compactMap {
            CityMapDefinition.suihama.parcel(legacyPlotID: $0)
        }
        XCTAssertTrue(
            Set(parcels.map { $0.rect.minRow }).count == 1
                || Set(parcels.map { $0.rect.minColumn }).count == 1
        )
    }

    func testStartupBeginsWithLocationSelectionOnMap() {
        let game = GameEngine()
        game.resetGame()
        game.startNewGame()
        XCTAssertTrue(game.hasStarted)
        XCTAssertEqual(game.stores.count, 0)
        XCTAssertEqual(game.totalInventory, 0)
        XCTAssertEqual(game.tutorialStep, .chooseLocation)
        XCTAssertEqual(game.foundingCandidatePlots.count, DistrictKind.allCases.count)
        XCTAssertTrue(game.foundingLots.allSatisfy { $0.structure == .vacant && $0.currentUse.isVacant })
        XCTAssertTrue(game.recommendedFoundingPlot.map(game.isFoundingCandidate) == true)
    }

    func testFoundingLocationIsFreelySelectableAndExpansionWaitsForTheOpening() throws {
        let game = GameEngine()
        game.resetGame()
        game.startNewGame()

        for candidate in game.foundingCandidatePlots {
            game.selectFoundingPlot(candidate.id)
            XCTAssertEqual(game.tutorialPlotID, candidate.id)
        }

        let foundingPlot = try XCTUnwrap(
            game.foundingCandidatePlots.first(where: { $0.district == .station })
        )
        game.selectFoundingPlot(foundingPlot.id)
        XCTAssertTrue(game.buildStore(
            on: foundingPlot,
            type: .small,
            mode: .lease,
            marketPolicy: StoreMarketPolicy(),
            loanAmount: 0
        ))
        XCTAssertEqual(game.turn, 0)
        XCTAssertTrue(game.unlockedFeatures.contains("出店"))

        let nextPlot = try XCTUnwrap(game.plots.first { plot in
            guard plot.id != foundingPlot.id, plot.development == nil else { return false }
            if case .available = plot.occupant { return true }
            return false
        })
        XCTAssertFalse(game.canPlanStore(on: nextPlot))
        game.openFoundingStoreAtOnce()
        XCTAssertTrue(game.canPlanStore(on: nextPlot))
    }

    /// 契約から8週間で開店する。準備中は賃料を取らず、仕入れた車を売れ残りに数えない。
    func testFoundingStoreOpensAfterEightWeeksOfPreparation() throws {
        let game = GameEngine()
        game.resetGame()
        game.startNewGame()
        let builtUp = try XCTUnwrap(game.plots.first { game.isAvailable($0.occupant) && !game.isFoundingLot($0) })
        XCTAssertFalse(game.canPlanStore(on: builtUp))
        let plot = try XCTUnwrap(game.recommendedFoundingPlot)
        XCTAssertEqual(game.demolitionCost(for: [plot]), 0)

        game.selectFoundingPlot(plot.id)
        XCTAssertEqual(game.tutorialStep, .buildStore)
        XCTAssertTrue(game.buildStore(on: plot, type: .small, mode: .lease, loanAmount: 0))
        XCTAssertEqual(game.tutorialStep, .prepareOpening)
        XCTAssertEqual(game.openingWeeksRemaining, 8)
        XCTAssertFalse(game.stores[0].isOperational)
        XCTAssertEqual(game.totalInventory, 0)
        XCTAssertTrue(game.buyerLeads.isEmpty)
        XCTAssertEqual(game.stores[0].advisedCategories.count, GameTuning.Opening.focusCategories)

        let storeID = game.stores[0].id
        XCTAssertTrue(game.buyInventory(category: game.stores[0].advisedCategories[0], count: 2, storeID: storeID))
        game.advanceWeek()
        XCTAssertEqual(game.openingWeeksRemaining, 7)
        XCTAssertEqual(game.lastReport?.rent, 0)

        game.advanceToOpening()
        XCTAssertEqual(game.turn, 8)
        XCTAssertTrue(game.stores[0].isOperational)
        XCTAssertEqual(game.tutorialStep, .runFirstMonth)
        XCTAssertTrue(game.stores[0].inventory.allSatisfy { game.inventoryAgeWeeks(for: $0) == 0 })
        XCTAssertFalse(game.buyerLeads(for: storeID).isEmpty)

        game.advanceWeek()
        XCTAssertEqual(game.tutorialStep, .completed)
    }

    func testFoundingInventoryUsesVehicleWholesaleValueAndStaysProfitableAcrossPlans() throws {
        for plan in BusinessProfile.allCases {
            for category in Array(GameEngine().recommendedCategories(for: plan.district).prefix(3)) {
                let game = GameEngine()
                game.resetGame()
                game.startNewGame()
                let preferred = game.anyLotFoundingSelection.candidates.first(where: { $0.district == plan.district })
                let candidates = ([preferred].compactMap { $0 } + game.plots.filter { $0.district == plan.district })
                let plot = try XCTUnwrap(candidates.first { candidate in
                    guard candidate.district == plan.district, candidate.development == nil else { return false }
                    guard case .available = candidate.occupant else { return false }
                    return game.footprintPlots(startingAt: candidate, type: plan.storeType, mode: .lease).count == plan.storeType.requiredGridCells
                })
                let footprint = game.footprintPlots(startingAt: plot, type: plan.storeType, mode: .lease)
                let facilities = plan.facilities
                let loan = max(0, game.totalBuildCost(for: footprint, type: plan.storeType, mode: .lease, facilities: facilities) - game.cash)
                XCTAssertTrue(game.buildOpenedStore(
                    on: plot,
                    type: plan.storeType,
                    mode: .lease,
                    marketPolicy: StoreMarketPolicy(priorityCategories: plan.categories, targetPurpose: plan.purpose),
                    facilities: facilities,
                    loanAmount: loan
                ))
                game.cash = 100_000
                let storeID = try XCTUnwrap(game.stores.first?.id)
                let quotedCost = try XCTUnwrap(game.inventoryPurchaseCost(category: category, count: 3, storeID: storeID))
                let cashBeforePurchase = game.cash

                XCTAssertTrue(game.buyInventory(category: category, count: 3, storeID: storeID))
                XCTAssertEqual(cashBeforePurchase - game.cash, quotedCost)

                for batch in game.stores[0].inventory {
                    let expectedWholesale = game.vehicleWholesaleValue(
                        modelID: batch.modelID,
                        category: batch.category,
                        modelYear: batch.modelYear,
                        mileage: batch.mileage,
                        quality: batch.quality,
                        in: plot.district
                    )
                    // 同一カテゴリをまとめて買うと需給が動くため、後続車の現在相場は
                    // 約定時の原価より高くなり得る。保存原価が現在相場以下であることを確認する。
                    XCTAssertLessThanOrEqual(batch.averageCost, expectedWholesale + 1, "\(plan.name): \(batch.vehicleName)")
                    let saleQuote = try XCTUnwrap(game.manualSaleQuote(storeID: storeID, inventoryID: batch.id))
                    let closeDealPrice = Int(Double(saleQuote.price) * (1 - SaleNegotiationStrategy.closeDeal.discountRate))
                    XCTAssertGreaterThanOrEqual(closeDealPrice - batch.averageCost, 0, "\(plan.name): \(batch.vehicleName)")
                }
            }
        }
    }

    func testAdvancingWeekCreatesReport() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        game.advanceWeek()
        XCTAssertEqual(game.turn, 1)
        XCTAssertEqual(game.reports.count, 1)
    }

    func testWeeklyReportHasStructuredSalesSummaryAndAlwaysOpensNewspaper() throws {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 31)
        startPlayableGame(game, plan: .discount, simulationSeed: 31)

        game.advanceWeek()

        let summary = try XCTUnwrap(game.lastReport?.salesSummary)
        XCTAssertEqual(summary.sales, game.lastReport?.sales)
        XCTAssertGreaterThanOrEqual(summary.negotiations, summary.sales)
        XCTAssertGreaterThanOrEqual(summary.missedBuyers, 0)
        XCTAssertGreaterThanOrEqual(summary.claimCost, 0)
        XCTAssertEqual(game.weeklyPresentationStage, .newspaper)
    }

    func testWeeklyPresentationShowsOnlyNewspaper() {
        let game = GameEngine(persistenceEnabled: false)

        game.beginWeeklyPresentationSequence()
        XCTAssertEqual(game.weeklyPresentationStage, .newspaper)
        game.advanceWeeklyPresentationSequence()
        XCTAssertNil(game.weeklyPresentationStage)

        game.beginWeeklyPresentationSequence(isOpeningDay: true)
        XCTAssertEqual(game.weeklyPresentationStage, .opening)
        game.advanceWeeklyPresentationSequence()
        XCTAssertEqual(game.weeklyPresentationStage, .newspaper)
    }

    func testFourthWeekCreatesMonthlyPLFromFourWeeklyReports() throws {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 41)
        startPlayableGame(game, plan: .discount, simulationSeed: 41)
        game.cash = 100_000

        for _ in 0..<4 { game.advanceWeek() }

        let monthly = try XCTUnwrap(game.lastMonthlyReport)
        XCTAssertEqual(game.monthlyReports.count, 1)
        XCTAssertEqual(monthly.year, 2026)
        XCTAssertEqual(monthly.month, 1)
        XCTAssertEqual(monthly.weeklyReports.map(\.week), [1, 2, 3, 4])
        XCTAssertEqual(monthly.sales, monthly.weeklyReports.reduce(0) { $0 + $1.sales })
        XCTAssertEqual(monthly.revenue, monthly.weeklyReports.reduce(0) { $0 + $1.revenue })
        XCTAssertEqual(monthly.costOfSales, monthly.weeklyReports.reduce(0) { $0 + $1.costOfSales })
        XCTAssertEqual(monthly.operatingProfit, monthly.weeklyReports.reduce(0) { $0 + $1.operatingProfit })
        XCTAssertEqual(monthly.cashChange, monthly.weeklyReports.reduce(0) { $0 + $1.cashChange })
        XCTAssertEqual(game.month, 2)
        XCTAssertEqual(game.weekOfMonth, 1)
    }

    func testWeeklyComparisonReportsChangesFromPreviousWeek() throws {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 73)
        startPlayableGame(game, plan: .discount, simulationSeed: 73)
        game.cash = 100_000

        game.advanceWeek()
        game.advanceWeek()

        let current = try XCTUnwrap(game.reports.first)
        let previous = try XCTUnwrap(game.reports.dropFirst().first)
        let comparison = try XCTUnwrap(game.weeklyComparison(for: current))
        XCTAssertEqual(comparison.sales, current.sales - previous.sales)
        XCTAssertEqual(comparison.revenue, current.revenue - previous.revenue)
        XCTAssertEqual(comparison.operatingProfit, current.operatingProfit - previous.operatingProfit)
        XCTAssertEqual(comparison.cashChange, current.cashChange - previous.cashChange)
        XCTAssertEqual(
            comparison.averageInventoryWeeks,
            current.averageInventoryWeeks - previous.averageInventoryWeeks,
            accuracy: 0.001
        )
    }

    func testEstablishedSpecialtyBrandGainsFirstMoverAttractionDuringBoom() throws {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 97)
        startPlayableGame(game, simulationSeed: 97)
        let storeID = try XCTUnwrap(game.stores.first?.id)
        let district = try XCTUnwrap(game.plot(id: game.stores[0].plotID)?.district)
        let key = MarketSegmentKey(
            district: district,
            category: .minivan,
            purpose: .camper,
            productKind: .camper
        )
        let baseline = game.specialtyBrandAttractionMultiplier(for: game.stores[0], key: key)

        game.stores[0].expertise.productization[.camperConversion] = 100
        game.stores[0].advertising = 500
        game.stores[0].reputation = 1.20
        game.segmentTrends = [
            SegmentTrend(
                kind: .campingBoom,
                districts: [district],
                categories: [.minivan],
                startTurn: game.turn,
                peakWeeks: 8,
                peakMultiplier: 2.2
            )
        ]

        let profile = game.specialtyBrandProfile(for: game.stores[0], productKind: .camper)
        let boosted = game.specialtyBrandAttractionMultiplier(for: game.stores[0], key: key)
        XCTAssertEqual(game.stores[0].id, storeID)
        XCTAssertGreaterThan(profile.recognition, 40)
        XCTAssertGreaterThan(profile.firstMoverBonusPercent, 0)
        XCTAssertGreaterThan(boosted, baseline)
        XCTAssertGreaterThan(boosted, 1)
    }

    func testMarketPolicyChangesLocationFit() {
        let game = GameEngine()
        game.resetGame()
        let industrial = game.plots.first(where: { $0.district == .industrial })!
        let downtown = game.plots.first(where: { $0.district == .downtown })!

        XCTAssertGreaterThan(
            game.expectedMonthlySales(for: industrial, marketPolicy: StoreMarketPolicy(priorityCategories: [.minivan, .pickup], targetPurpose: .work)),
            game.expectedMonthlySales(for: industrial, marketPolicy: StoreMarketPolicy(priorityCategories: [.sports], targetPurpose: .general))
        )
        XCTAssertGreaterThan(
            game.expectedMonthlySales(for: downtown, marketPolicy: StoreMarketPolicy(priorityCategories: [.sedan, .sports], priorityOrigins: [.imported], targetPurpose: .general)),
            game.expectedMonthlySales(for: downtown, marketPolicy: StoreMarketPolicy(priorityCategories: [.pickup], targetPurpose: .work))
        )
    }

    /// 来た客の数ではなく、そのうち買う客の数を見込む。立地のわずかな差も、端数を切らずに順位へ反映する。
    func testPlotsAreRankedByExpectedSalesInsteadOfVisitors() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        let own = try XCTUnwrap(game.plot(id: store.plotID))
        let visitors = game.typicalWeeklyBuyers(in: own.district) * 4 * game.marketShare(for: store)
            * GameTuning.Visits.visitRealization
        XCTAssertGreaterThan(visitors, 0)
        XCTAssertEqual(
            game.expectedMonthlySales(for: own), visitors * GameTuning.Closing.forecastVisitChance, accuracy: 0.001
        )

        let plot = try XCTUnwrap(game.plots.first { game.isAvailable($0.occupant) && $0.development == nil })
        var better = plot
        better.visibility *= 1.01
        XCTAssertGreaterThan(game.profitabilityScore(for: better), game.profitabilityScore(for: plot))

        // 週ごとの客足の振れと季節では、順位が入れ替わらない。
        let score = game.profitabilityScore(for: plot)
        for turn in 1...8 {
            game.turn = turn
            game.month = turn
            XCTAssertEqual(game.profitabilityScore(for: plot), score)
        }
    }

    func testStorePolicyDoesNotForceAConceptOrSignatureFacility() throws {
        let game = GameEngine()
        game.resetGame()
        game.startNewGame()
        let plot = try XCTUnwrap(game.anyLotFoundingSelection.candidates.first(where: { $0.district == .suburb }))

        XCTAssertTrue(game.buildOpenedStore(
            on: plot,
            type: .standard,
            mode: .lease,
            marketPolicy: StoreMarketPolicy(priorityCategories: [.minivan], targetPurpose: .family),
            loanAmount: 0
        ))
        let store = try XCTUnwrap(game.stores.first)
        XCTAssertEqual(store.plotIDs.count, 2)
        XCTAssertTrue(store.facilities.isEmpty)
        game.cash = 10_000
        XCTAssertTrue(game.installFacility(.kidsSpace, at: store.id))
    }

    func testBusinessSegmentTargetsCorporateBuyersAndSourcesFleetCars() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .business)
        let store = game.stores[0]

        XCTAssertTrue(store.facilities.contains(.corporateDesk))
        XCTAssertGreaterThan(
            game.buyerAttractionFactor(for: store, category: .pickup, purpose: .corporate),
            game.buyerAttractionFactor(for: store, category: .pickup, purpose: .family)
        )
        XCTAssertGreaterThan(
            game.sellerAttractionFactor(for: store, category: .pickup),
            game.sellerAttractionFactor(for: Store(
                name: "比較店", plotID: store.plotID, type: .standard, acquisition: .lease,
                marketPolicy: StoreMarketPolicy(), inventory: []
            ), category: .pickup)
        )
        XCTAssertTrue((2...4).contains(game.procurementLotSize(for: store, category: .kei, seed: 11)))
        XCTAssertEqual(game.procurementLotSize(for: store, category: .sports, seed: 11), 1)
    }

    func testSpecialFacilitiesApplyOnlyToTheirDeclaredPurposeOrVehicle() {
        let game = GameEngine()
        game.resetGame()
        let base = Store(
            name: "設備比較店", plotID: 1, type: .standard, acquisition: .lease,
            inventory: []
        )

        var kids = base
        kids.facilities = [.kidsSpace]
        XCTAssertEqual(game.buyerAttractionFactor(for: kids, category: .suv, purpose: .family), 1.18, accuracy: 0.001)
        XCTAssertEqual(game.buyerAttractionFactor(for: kids, category: .suv, purpose: .general), 1.0, accuracy: 0.001)
        XCTAssertEqual(game.facilitySalesCloseBonus(for: kids, category: .compact, purpose: .family), 0.08, accuracy: 0.001)

        var corporate = base
        corporate.facilities = [.corporateDesk]
        XCTAssertEqual(game.buyerAttractionFactor(for: corporate, category: .compact, purpose: .corporate), 1.22, accuracy: 0.001)
        XCTAssertEqual(game.buyerAttractionFactor(for: corporate, category: .compact, purpose: .general), 1.0, accuracy: 0.001)
        XCTAssertEqual(game.facilitySalesCloseBonus(for: corporate, category: .compact, purpose: .work), 0.07, accuracy: 0.001)

        var imports = base
        imports.facilities = [.importLounge]
        XCTAssertEqual(game.buyerAttractionFactor(for: imports, category: .sedan, origin: .imported, purpose: .general), 1.18, accuracy: 0.001)
        XCTAssertEqual(game.buyerAttractionFactor(for: imports, category: .suv, purpose: .general), 1.0, accuracy: 0.001)
        XCTAssertEqual(game.facilitySalesCloseBonus(for: imports, category: .sedan, origin: .imported, purpose: .general), 0.07, accuracy: 0.001)
        XCTAssertEqual(game.facilitySalesCloseBonus(for: imports, category: .suv, purpose: .general), 0, accuracy: 0.001)
    }

    func testHighValueVehiclesAppearInDowntownSellerMix() {
        let game = GameEngine()
        game.resetGame()
        let categories = (0..<1_000).map { game.sellerCategory(in: .downtown, seed: $0 * 97 + 13) }

        XCTAssertGreaterThan(categories.filter { $0 == .suv }.count, 120)
        XCTAssertGreaterThan(categories.filter { $0 == .sedan }.count, 90)
        XCTAssertLessThan(categories.filter { $0 == .sports }.count, categories.filter { $0 == .compact }.count)
    }

    func testProcurementEmployeeAutomaticallySourcesMatchingInstruction() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        game.stores[0].inventory = []
        game.stores[0].employees = [StoreEmployee(
            name: "自動仕入", salesSkill: 50, appraisalSkill: 85,
            procurementSkill: 90, monthlySalary: 45, assignment: .procurement
        )]
        game.stores[0].procurementControlMode = .employee
        game.purchaseCases = []
        XCTAssertNotNil(game.createProcurementInstruction(
            storeID: storeID,
            totalBudget: 20_000,
            minimumGrossProfit: 0,
            categories: [.suv]
        ))

        game.advanceWeek()

        let instruction = try! XCTUnwrap(game.procurementInstructions(for: storeID).first)
        XCTAssertNotEqual(instruction.lastResult, "今週は条件一致なし")
        XCTAssertTrue(
            game.inboundShipments.contains { $0.storeID == storeID && $0.category == .suv }
                || game.bidReservations.contains { $0.storeID == storeID && $0.instructionID == instruction.id }
                || game.networkAuctionBidReservations.contains { $0.storeID == storeID && $0.instructionID == instruction.id }
        )
    }

    func testUpdatedCatalogUsesHighPriceImportsAndSixHundredClassSUVs() {
        let imports = VehicleCatalog.all.filter { $0.origin == .imported && !$0.isRareClassic }
        let suvs = VehicleCatalog.all.filter { $0.category == .suv }
        let game = GameEngine()
        game.resetGame()
        game.startNewGame()
        let currentImportRetailValues = imports.filter { $0.launchTurn == 0 }.map {
            game.vehicleRetailValue(
                modelID: $0.id,
                category: $0.category,
                modelYear: 2028,
                mileage: 32_000,
                quality: 0.86,
                in: .downtown
            )
        }

        XCTAssertEqual(VehicleCategory.allCases.count, 7)
        XCTAssertGreaterThanOrEqual(imports.map(\.referenceRetailPrice).max() ?? 0, 800)
        XCTAssertGreaterThanOrEqual(currentImportRetailValues.max() ?? 0, 800)
        XCTAssertGreaterThanOrEqual(suvs.map(\.referenceRetailPrice).max() ?? 0, 600)
    }

    func testVerifiedAuctionStartsWithProfitableUpsideWithServiceTechnician() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .quality)
        let storeID = try XCTUnwrap(game.stores.first?.id)
        game.stores[0].employees.append(StoreEmployee(
            name: "整備担当", salesSkill: 40, procurementSkill: 40,
            serviceSkill: 80, monthlySalary: 50, assignment: .service
        ))
        let normalListings = game.auctionListings.filter {
            VehicleCatalog.entry(id: $0.modelID)?.isRareClassic == false
        }

        XCTAssertFalse(normalListings.isEmpty)
        for listing in normalListings {
            let minimumRetail = try XCTUnwrap(DistrictKind.allCases.map {
                game.vehicleRetailValue(
                    modelID: listing.modelID,
                    category: listing.category,
                    modelYear: listing.modelYear,
                    mileage: listing.mileage,
                    quality: listing.condition.restoredForRetail.quality,
                    in: $0
                )
            }.min())
            let sourceCosts = listing.reservePrice
                + listing.lane.fee
                + listing.lane.shippingCost
            XCTAssertLessThanOrEqual(sourceCosts, minimumRetail * 85 / 100)
            XCTAssertGreaterThanOrEqual(
                try XCTUnwrap(
                    game.auctionExpectedGrossProfit(
                        for: listing,
                        storeID: storeID,
                        maxPrice: listing.reservePrice
                    )
                ),
                minimumRetail * 15 / 100
            )
        }
    }

    func testAuctionAndOnlineShippingCostsAreAboutOneThirdOfPreviousRates() {
        XCTAssertEqual(AuctionLane.standard.shippingCost, 2)
        XCTAssertEqual(AuctionLane.logistics.shippingCost, 4)
        XCTAssertEqual(AuctionLane.premium.shippingCost, 6)
        XCTAssertEqual(AuctionLane.standard.listingPricingShippingAllowance, 5)
        XCTAssertEqual(AuctionLane.logistics.listingPricingShippingAllowance, 12)
        XCTAssertEqual(AuctionLane.premium.listingPricingShippingAllowance, 18)

        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)

        XCTAssertEqual(game.networkAuctionListings.count, 144)
        XCTAssertTrue(game.networkAuctionListings.allSatisfy { [4, 6].contains($0.shippingCost) })
    }

    func testImportedBuyerStronglyPrefersTheRequestedMakerAndModel() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .quality)
        let storeID = try XCTUnwrap(game.stores.first?.id)
        let exactModel = try XCTUnwrap(VehicleCatalog.entry(id: "nord-velar"))
        let otherModel = try XCTUnwrap(VehicleCatalog.entry(id: "rossa-luce"))
        let exact = InventoryBatch(modelID: exactModel.id, category: exactModel.category, count: 1, averageCost: 520, quality: 0.88, modelYear: 2028, mileage: 24_000, acquiredTurn: game.turn)
        let other = InventoryBatch(modelID: otherModel.id, category: otherModel.category, count: 1, averageCost: 560, quality: 0.88, modelYear: 2028, mileage: 24_000, acquiredTurn: game.turn)
        game.stores[0].inventory.append(contentsOf: [exact, other])
        let lead = BuyerLead(
            id: UUID(), storeID: storeID, preference: .exactModel(exactModel.id),
            budget: 2_000, minimumQuality: 0.82, minimumModelYear: 2026,
            maximumMileage: 50_000, priceSensitivity: 0.8, generatedTurn: game.turn
        )
        game.buyerLeads = [lead]

        let exactPreview = try XCTUnwrap(game.saleNegotiationPreview(storeID: storeID, buyerLeadID: lead.id, inventoryID: exact.id, strategy: .smallDiscount))
        let otherPreview = try XCTUnwrap(game.saleNegotiationPreview(storeID: storeID, buyerLeadID: lead.id, inventoryID: other.id, strategy: .smallDiscount))

        XCTAssertTrue(game.inventoryMatchesBuyer(exact, lead: lead, storeID: storeID))
        XCTAssertFalse(game.inventoryMatchesBuyer(other, lead: lead, storeID: storeID))
        XCTAssertGreaterThan(exactPreview.closeChance, otherPreview.closeChance + 0.35)
    }

    func testEveryGeneratedBuyerHasCategoryMakerOrModelAndOrdinarySegmentsIncludeDetailedRequests() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family, simulationSeed: 1)
        var observed: [BuyerVehiclePreference] = []

        for _ in 0..<24 {
            observed.append(contentsOf: game.buyerLeads.map(\.preference))
            game.advanceWeek()
        }

        XCTAssertFalse(observed.isEmpty)
        XCTAssertFalse(observed.contains { if case .budgetFirst = $0 { return true }; return false })
        XCTAssertTrue(observed.contains { preference in
            switch preference {
            case .maker, .exactModel: return true
            case .category, .categoryOrigin, .budgetFirst: return false
            }
        })
    }

    func testCustomerPurchaseCaseCanBecomeInventory() {
        let game = GameEngine()
        game.resetGame()
        // 希望額どおりでも約2割の客は断るので、売ってもらえるシードに固定する。
        startPlayableGame(game, simulationSeed: 1)
        game.cash = 100_000
        let store = game.stores[0]
        let beforeInventory = store.inventoryCount
        let beforeCash = game.cash
        let item = game.purchaseCases.first { $0.suggestedProjectKind == nil }!
        let beforeCases = game.purchaseCases.count

        XCTAssertTrue(game.acceptPurchaseCase(item.id))
        XCTAssertEqual(game.purchaseCases.count, beforeCases - 1)
        XCTAssertEqual(game.stores[0].inventoryCount, beforeInventory + 1)
        XCTAssertEqual(beforeCash - game.cash, item.askingPrice * item.lotCount)
        let acquired = game.stores[0].inventory.last
        XCTAssertEqual(acquired?.condition, item.condition)
        XCTAssertEqual(acquired?.averageCost, item.askingPrice)
    }

    func testCityEconomyChangesWhenWeekAdvances() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let population = game.districts.first(where: { $0.kind == .emerging })!.population
        let landPrice = game.plots[14].price

        game.advanceWeek()

        XCTAssertNotEqual(game.districts.first(where: { $0.kind == .emerging })!.population, population)
        XCTAssertNotEqual(game.plots[14].price, landPrice)
        XCTAssertNotEqual(game.plots[14].lastPriceChange, 0)
        XCTAssertFalse(game.cityEvents.isEmpty)
    }

    /// 1週の増減は1万円に満たない。切り捨てていた頃は、上向きの地区でも賃料が毎週下がっていた。
    func testLandPriceAndRentKeepWeeklyFractionsInBothDirections() {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 1)
        let rising = Set(game.plots.filter { $0.id.isMultiple(of: 2) }.map(\.id))
        for index in game.plots.indices {
            game.plots[index].lastPriceChange = rising.contains(game.plots[index].id) ? 0.009 : -0.009
        }
        let before = Dictionary(uniqueKeysWithValues: game.plots.map { ($0.id, $0) })

        for _ in 0..<8 { game.advanceWeek() }

        var rentRises = 0, rentFalls = 0
        for plot in game.plots {
            guard let old = before[plot.id] else { continue }
            XCTAssertLessThanOrEqual(abs(Double(plot.price) - plot.exactPrice), 0.5)
            XCTAssertLessThanOrEqual(abs(Double(plot.monthlyRent) - plot.exactMonthlyRent), 0.5)
            if rising.contains(plot.id) {
                XCTAssertGreaterThan(plot.price, old.price, "区画\(plot.id)")
                XCTAssertGreaterThanOrEqual(plot.monthlyRent, old.monthlyRent, "区画\(plot.id)")
            } else {
                XCTAssertLessThan(plot.price, old.price, "区画\(plot.id)")
                XCTAssertLessThanOrEqual(plot.monthlyRent, old.monthlyRent, "区画\(plot.id)")
            }
            if plot.monthlyRent > old.monthlyRent { rentRises += 1 }
            if plot.monthlyRent < old.monthlyRent { rentFalls += 1 }
        }
        XCTAssertGreaterThan(rentRises, 0, "賃料が上がる条件でも、上がった区画がない")
        XCTAssertGreaterThan(rentFalls, 0, "賃料が下がる条件でも、下がった区画がない")
    }

    /// 景気の違う2つの街を1年進めると、のべで上がる区画と下がる区画の両方が出る。
    func testLandPriceAndRentMoveBothWaysAcrossTheCityOverAYear() {
        var priceRises = 0, priceFalls = 0, rentRises = 0, rentFalls = 0
        for seed in [1, 3] {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: seed)
            game.cash = 100_000
            let before = Dictionary(uniqueKeysWithValues: game.plots.map { ($0.id, $0) })
            for _ in 0..<48 { game.advanceWeek() }
            for plot in game.plots {
                guard let old = before[plot.id] else { continue }
                if plot.price > old.price { priceRises += 1 }
                if plot.price < old.price { priceFalls += 1 }
                if plot.monthlyRent > old.monthlyRent { rentRises += 1 }
                if plot.monthlyRent < old.monthlyRent { rentFalls += 1 }
            }
        }
        XCTAssertGreaterThan(priceRises, 0)
        XCTAssertGreaterThan(priceFalls, 0)
        XCTAssertGreaterThan(rentRises, 0)
        XCTAssertGreaterThan(rentFalls, 0)
    }

    func testDevelopmentCompletesAndBoostsDistrict() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let population = game.districts.first(where: { $0.kind == .emerging })!.population
        let developmentPlotID = game.plots.first(where: { $0.development != nil })!.id
        XCTAssertNotNil(game.plot(id: developmentPlotID)?.development)

        for _ in 0..<5 { game.advanceWeek() }

        XCTAssertNil(game.plot(id: developmentPlotID)?.development)
        XCTAssertGreaterThan(game.districts.first(where: { $0.kind == .emerging })!.population, population)
        XCTAssertTrue(game.cityEvents.contains { $0.kind == .development && $0.plotID == developmentPlotID && $0.title.contains("完成") })
    }

    func testAuctionBidResultIsKnownNextWeekAndKeepsExactVehicleModel() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let listing = game.auctionListings.first!
        let store = game.stores[0]
        let cash = game.cash

        XCTAssertTrue(game.auctionListings.allSatisfy {
            VehicleCatalog.entry(id: $0.modelID)?.category == $0.category
        })
        XCTAssertEqual(VehicleCatalog.entry(id: listing.modelID)?.category, listing.category)
        XCTAssertTrue(game.reserveBid(listingID: listing.id, storeID: store.id, maxPrice: listing.marketPrice * 2))
        XCTAssertEqual(game.bidReservations.first(where: { $0.listingID == listing.id })?.resultTurn, game.turn + 1)
        XCTAssertFalse(game.auctionBidResults.contains { $0.listingID == listing.id })

        game.advanceWeek()

        XCTAssertFalse(game.bidReservations.contains { $0.listingID == listing.id })
        let result = game.auctionBidResults.first(where: { $0.listingID == listing.id })
        XCTAssertEqual(result?.status, .won)
        XCTAssertEqual(result?.resolvedTurn, game.turn)
        XCTAssertEqual(result?.modelID, listing.modelID)
        XCTAssertTrue(game.inboundShipments.contains { $0.source == .auction && $0.modelID == listing.modelID })
        XCTAssertTrue(game.lastReport?.notes.contains { $0.contains(listing.vehicleName) } == true)
        XCTAssertLessThan(game.cash, cash)

        game.advanceWeek()

        XCTAssertTrue(game.stores[0].inventory.contains {
            $0.modelID == listing.modelID && $0.modelYear == listing.modelYear && $0.mileage == listing.mileage
        })
    }

    func testAuctionBidReportsInsufficientFundsNextWeek() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let listing = game.auctionListings.first!
        let store = game.stores[0]

        XCTAssertTrue(game.reserveBid(listingID: listing.id, storeID: store.id, maxPrice: listing.marketPrice * 2))
        game.cash = 0
        game.advanceWeek()

        XCTAssertEqual(game.auctionBidResults.first(where: { $0.listingID == listing.id })?.status, .insufficientFunds)
        XCTAssertFalse(game.inboundShipments.contains { $0.modelID == listing.modelID })
        XCTAssertTrue(game.lastReport?.notes.contains { $0.contains(listing.vehicleName) && $0.contains("資金") } == true)
    }

    func testHotAuctionHasExpandedSupplyAndNamesTheCompetitorThatOutbidsPlayer() throws {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 1)
        game.cash = 100_000
        // 競合に仕入れ枠がないと、最低額で必ず競り負ける人気車は出ない。
        stockCompetitors(game, vehiclesPerBranch: 8)
        let listing = try XCTUnwrap(game.auctionListings.first {
            game.auctionBidWinChance(for: $0, maxPrice: $0.reservePrice) == 0
        })
        let store = game.stores[0]
        game.auctionListings = [listing]
        game.buyerLeads = []
        game.purchaseCases = []
        game.corporateOpportunities = []
        XCTAssertEqual(game.auctionListings.count, 1)
        XCTAssertTrue(game.reserveBid(listingID: listing.id, storeID: store.id, maxPrice: listing.reservePrice))

        game.advanceWeek()

        let result = game.auctionBidResults.first(where: { $0.listingID == listing.id })
        XCTAssertEqual(result?.status, .exceededLimit)
        XCTAssertNotNil(result?.winningCompetitorID)
        XCTAssertNotNil(result.flatMap { game.auctionWinnerName(for: $0) })
        XCTAssertTrue(game.competitorAuctionPurchases.contains { purchase in
            purchase.listingID == listing.id && purchase.competitorID == result?.winningCompetitorID
        })
        XCTAssertEqual(game.auctionListings.count, 72)
    }

    /// 毎週の入札について、画面に出る見込みの平均と、実際に落札できた割合を比べる。
    private func auctionCalibration(
        seeds: ClosedRange<Int>, weeks: Int, bidsPerWeek: Int
    ) -> [(expected: Double, won: Bool)] {
        var samples: [(expected: Double, won: Bool)] = []
        for seed in seeds {
            let game = GameEngine(persistenceEnabled: false)
            // 乱数はシードと場面の番号の和で決まる。隣り合うシードは同じ目を使い回すので、離して選ぶ。
            startPlayableGame(game, simulationSeed: seed * 1_000_003)
            let storeID = game.stores[0].id
            for week in 0..<weeks {
                game.cash = 1_000_000
                game.stores[0].inventory = []
                game.inboundShipments = []
                var expected: [UUID: Double] = [:]
                for offset in 0..<bidsPerWeek {
                    let index = (week * 7 + offset * 5 + seed) % game.auctionListings.count
                    let listing = game.auctionListings[index]
                    let price = listing.reservePrice
                        + max(0, listing.marketPrice - listing.reservePrice) * ((week + offset) % 5) / 4
                    let chance = game.auctionBidWinChance(for: listing, maxPrice: price)
                    // 仕入れ担当の入札として出し、オーナーの週の工数に縛られないようにする。
                    if game.reserveBid(listingID: listing.id, storeID: storeID, maxPrice: price, instructionID: UUID()) {
                        expected[listing.id] = chance
                    }
                }
                game.advanceWeek()
                for result in game.auctionBidResults {
                    guard let chance = expected.removeValue(forKey: result.listingID) else { continue }
                    samples.append((chance, result.status == .won))
                }
            }
        }
        return samples
    }

    func testAuctionWinChanceMatchesHowOftenBidsActuallyWin() {
        // 1週に1台だけ入札する場合。競合の枠は、見込みを出したときと締切で同じになる。
        assertCalibrated(auctionCalibration(seeds: 1...8, weeks: 20, bidsPerWeek: 1), "1台ずつ")
        // 1週に10台へ入札する場合。先の入札で競合が枠を使うので、後の入札は見込みより少し有利になる。
        assertCalibrated(auctionCalibration(seeds: 1...5, weeks: 12, bidsPerWeek: 10), "10台ずつ")
    }

    private func assertCalibrated(_ samples: [(expected: Double, won: Bool)], _ name: String) {
        for (range, tolerance) in [(0.0..<1.01, 0.08), (0.0..<0.3, 0.25), (0.3..<0.7, 0.15), (0.7..<1.01, 0.12)] {
            let part = samples.filter { range.contains($0.expected) }
            XCTAssertGreaterThan(part.count, 10, "\(name)：見込み\(range)の入札が少なすぎる")
            let expected = part.reduce(0) { $0 + $1.expected } / Double(max(1, part.count))
            let won = Double(part.filter(\.won).count) / Double(max(1, part.count))
            XCTAssertEqual(won, expected, accuracy: tolerance, "\(name)：見込み\(range)、\(part.count)件")
        }
    }

    func testOrdinaryAuctionCompetitionIsSelectiveInsteadOfEveryListing() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, simulationSeed: 17)

        let listing = try XCTUnwrap(game.auctionListings.first { listing in
            let chance = game.auctionBidWinChance(
                for: listing,
                maxPrice: listing.reservePrice
            )
            return chance > 0 && chance < 1
        })
        let chance = game.auctionBidWinChance(for: listing, maxPrice: listing.reservePrice)

        XCTAssertGreaterThan(chance, 0, "競合が見送る回がある")
        XCTAssertLessThan(chance, 1, "店舗方針に合えば競合が参加する回もある")
    }

    func testCompetitorsAvoidConditionRiskOutsideTheirSpecialties() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, simulationSeed: 17)
        let sports = try XCTUnwrap(game.auctionListings.first { $0.category == .sports })
        let riskyOutsideSpecialty = AuctionListing(
            id: UUID(),
            lane: sports.lane,
            modelID: sports.modelID,
            category: .sports,
            modelYear: sports.modelYear,
            mileage: sports.mileage,
            quality: 0.42,
            condition: VehicleConditionProfile(exterior: 45, interior: 43, mechanical: 25),
            fault: .major,
            reservePrice: 1,
            marketPrice: max(100, sports.marketPrice),
            seller: "専門外リスク検証",
            createdTurn: game.turn
        )

        XCTAssertEqual(
            game.auctionBidWinChance(for: riskyOutsideSpecialty, maxPrice: 1),
            1,
            accuracy: 0.001
        )
    }

    func testCompetitorAuctionPurchasePaysAllCostsAndAddsActualInventory() throws {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 1)
        // 在庫が展示枠の6割以上ある店は仕入れないので、枠を空けておく。
        stockCompetitors(game, vehiclesPerBranch: 8)
        let listing = try XCTUnwrap(game.auctionListings.first)
        let competitorIndex = try XCTUnwrap(game.competitors.indices.first(where: {
            game.competitors[$0].cash > listing.marketPrice + listing.lane.fee + listing.lane.shippingCost
                && game.competitors[$0].branches.contains { $0.inventoryCount < $0.capacity }
        }))
        let cashBefore = game.competitors[competitorIndex].cash
        let stockBefore = game.competitors[competitorIndex].branches.flatMap(\.inventory)
            .filter { $0.category == listing.category }.reduce(0) { $0 + $1.count }

        game.recordCompetitorAuctionPurchase(
            listing: listing, competitorIndex: competitorIndex,
            hammerPrice: listing.marketPrice, purchasedTurn: game.turn + 1
        )

        let competitor = game.competitors[competitorIndex]
        XCTAssertEqual(
            competitor.cash,
            cashBefore - listing.marketPrice - listing.lane.fee - listing.lane.shippingCost
        )
        XCTAssertEqual(
            competitor.branches.flatMap(\.inventory)
                .filter { $0.category == listing.category }.reduce(0) { $0 + $1.count },
            stockBefore + 1
        )
        XCTAssertTrue(game.competitorAuctionPurchases.contains { $0.listingID == listing.id && $0.competitorID == competitor.id })
    }

    func testAuctionChanceHasNoSeventySixPercentCapAndBidTicksMoveMeaningfully() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let listing = game.auctionListings.max(by: { $0.marketPrice < $1.marketPrice })!
        let store = game.stores[0]
        let district = game.plot(id: store.plotID)!.district
        let retail = game.vehicleRetailValue(
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            quality: listing.quality,
            in: district
        )
        let step = game.auctionBidStep(for: listing)
        let maximum = max(retail, listing.marketPrice * 3 / 2)
        let highChance = game.auctionBidWinChance(for: listing, maxPrice: maximum)

        XCTAssertGreaterThan(highChance, 0.76)
        XCTAssertGreaterThan(step, 5)

        var largestTickIncrease = 0.0
        var price = listing.reservePrice
        while price + step <= maximum {
            let current = game.auctionBidWinChance(for: listing, maxPrice: price)
            let next = game.auctionBidWinChance(for: listing, maxPrice: price + step)
            largestTickIncrease = max(largestTickIncrease, next - current)
            price += step
        }
        XCTAssertGreaterThan(largestTickIncrease, 0.02)
    }

    func testAuctionWinChanceStillReflectsCompetitionAfterAdvancingAWeek() {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 17)
        startPlayableGame(game, simulationSeed: 17)

        game.advanceWeek()

        let minivanChances = game.auctionListings
            .filter {
                $0.category == .minivan
                    && $0.fault != .major
                    && $0.fault != .immobile
            }
            .map { game.auctionBidWinChance(for: $0, maxPrice: $0.reservePrice) }
        XCTAssertFalse(minivanChances.isEmpty)
        XCTAssertTrue(
            minivanChances.allSatisfy { $0 < 1 },
            "minivan chances: \(minivanChances)"
        )
        XCTAssertGreaterThan(Set(minivanChances.map { Int(($0 * 100).rounded()) }).count, 1)
    }

    func testCompetitorAuctionBidsNeverExceedTheirResaleProfitCeiling() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let listing = game.auctionListings.first!

        for competitor in game.competitors {
            let ceiling = game.competitorAuctionProfitCeiling(for: competitor, listing: listing)
            let retailValues = competitor.plotIDs.compactMap { plotID -> Int? in
                guard let district = game.plot(id: plotID)?.district else { return nil }
                return game.vehicleRetailValue(
                    modelID: listing.modelID,
                    category: listing.category,
                    modelYear: listing.modelYear,
                    mileage: listing.mileage,
                    quality: listing.quality,
                    in: district
                )
            }
            guard let retail = retailValues.max() else {
                XCTAssertEqual(ceiling, 0)
                continue
            }
            XCTAssertLessThan(
                ceiling + listing.lane.fee + listing.lane.shippingCost,
                retail,
                "\(competitor.name)は店頭販売時の粗利を残す"
            )
        }
    }

    func testCompetitorsBuyOnlyProfitableUnopposedAuctionCarsAndNewspaperReportsThem() throws {
        for seed in 1...5 {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: seed)
            // 競合は、在庫が展示枠の6割以上ある店では入札しない。仕入れが要る状態から始める。
            stockCompetitors(game, vehiclesPerBranch: 8)
            let listings = game.auctionListings
            let ceilings = Dictionary(uniqueKeysWithValues: game.competitors.map { competitor in
                (competitor.id, Dictionary(uniqueKeysWithValues: listings.map {
                    ($0.id, game.competitorAuctionProfitCeiling(for: competitor, listing: $0))
                }))
            })

            game.advanceWeek()

            let purchases = game.competitorAuctionPurchases
            XCTAssertGreaterThan(purchases.count, 0, "seed \(seed)")
            XCTAssertLessThanOrEqual(purchases.count, 7, "seed \(seed)")
            for purchase in purchases {
                let listing = try XCTUnwrap(listings.first { $0.id == purchase.listingID })
                let ceiling = try XCTUnwrap(ceilings[purchase.competitorID]?[purchase.listingID])
                XCTAssertGreaterThanOrEqual(purchase.hammerPrice, listing.reservePrice, "seed \(seed)")
                XCTAssertLessThanOrEqual(purchase.hammerPrice, ceiling, "seed \(seed)：利益の出ない価格で仕入れた")
            }

            let buyerID = try XCTUnwrap(purchases.first?.competitorID)
            // 競合の仕入れは、翌週の新聞で誰でも読める。
            let buyer = try XCTUnwrap(game.competitors.first { $0.id == buyerID })
            let article = try XCTUnwrap(game.newspaperIssues.first?.articles.first {
                $0.section == "競合レポート" && $0.headline.hasPrefix(buyer.name)
            })
            XCTAssertTrue(article.body.contains("などを仕入れています"), article.body)
        }
    }

    func testBusinessDistrictSeparatesVehicleSupplyFromCustomerDemand() {
        let game = GameEngine()
        game.resetGame()

        XCTAssertGreaterThan(game.vehicleDemand(.pickup, in: .industrial), 1.5)
        XCTAssertGreaterThan(game.vehicleSupply(.pickup, in: .industrial), game.vehicleSupply(.pickup, in: .suburb))
        XCTAssertGreaterThan(game.vehicleSupply(.pickup, in: .highway), game.vehicleSupply(.pickup, in: .downtown))
        XCTAssertNotEqual(game.vehicleDemand(.sports, in: .downtown), game.vehicleSupply(.sports, in: .downtown))
    }

    func testCorporateFleetSupplyIsAFiniteSharedOpportunity() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .business)
        game.cash = 100_000
        let store = game.stores[0]
        let opportunity = try XCTUnwrap(game.corporateOpportunities.first(where: { $0.kind == .fleetDisposal && !$0.resolved }))

        XCTAssertTrue(game.submitCorporateBid(opportunityID: opportunity.id, storeID: store.id, unitPrice: opportunity.unitPrice * 140 / 100))
        game.advanceWeek()

        let resolved = try XCTUnwrap(game.corporateOpportunities.first(where: { $0.id == opportunity.id }))
        XCTAssertTrue(resolved.resolved)
        XCTAssertEqual(resolved.winnerName, store.name)
        XCTAssertEqual(game.incomingCount(for: store.id), opportunity.count)
    }

    func testCorporateDisposalReferenceTargetsFiveToTenPercentGrossMargin() throws {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 47)
        game.startNewGame(simulationSeed: 47)
        let opportunities = game.corporateOpportunities.filter {
            $0.kind == .fleetDisposal
        }

        XCTAssertFalse(opportunities.isEmpty)
        for opportunity in opportunities {
            let modelID = try XCTUnwrap(opportunity.modelID)
            let modelYear = try XCTUnwrap(opportunity.modelYear)
            let mileage = try XCTUnwrap(opportunity.mileage)
            let minimumRetail = try XCTUnwrap(DistrictKind.allCases.map {
                game.vehicleRetailValue(
                    modelID: modelID,
                    category: opportunity.category,
                    modelYear: modelYear,
                    mileage: mileage,
                    quality: opportunity.quality,
                    in: $0
                )
            }.min())
            let margin = Double(minimumRetail - opportunity.unitPrice) / Double(minimumRetail)
            XCTAssertGreaterThanOrEqual(margin, 0.045)
            XCTAssertLessThanOrEqual(margin, 0.105)
        }
    }

    func testProcurementSourcesExposePricePolicyOneHundredMarginGuides() {
        XCTAssertEqual(ProcurementSource.storePurchase.baselineGrossMarginLabel, "8〜24%中心")
        XCTAssertEqual(ProcurementSource.tradeIn.baselineGrossMarginLabel, "8〜20%")
        XCTAssertEqual(ProcurementSource.auction.baselineGrossMarginLabel, "-5〜25%")
        XCTAssertEqual(ProcurementSource.networkAuction.baselineGrossMarginLabel, "2〜10%中心")
        XCTAssertEqual(ProcurementSource.corporateLot.baselineGrossMarginLabel, "5〜10%")
    }

    func testCorporatePurchaseBidReservesInventoryUntilWithdrawal() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .business)
        let storeID = try XCTUnwrap(game.stores.first?.id)
        let opportunity = try XCTUnwrap(game.corporateOpportunities.first(where: { $0.kind == .fleetPurchase && !$0.resolved }))
        let model = try XCTUnwrap(VehicleCatalog.available(through: game.turn).first(where: { $0.category == opportunity.category && !$0.isRareClassic }))
        let batch = InventoryBatch(
            modelID: model.id, category: opportunity.category, count: opportunity.count,
            averageCost: opportunity.category.purchaseCost, quality: 0.80,
            modelYear: game.year - 2, mileage: 30_000, acquiredTurn: game.turn
        )
        game.stores[0].inventory = [batch]

        XCTAssertTrue(game.submitCorporateBid(
            opportunityID: opportunity.id,
            storeID: storeID,
            unitPrice: opportunity.unitPrice
        ))
        XCTAssertTrue(game.stores[0].inventory[0].isReserved)
        XCTAssertNil(game.manualSaleQuote(storeID: storeID, inventoryID: batch.id))

        game.withdrawCorporateBid(opportunityID: opportunity.id)
        XCTAssertFalse(game.stores[0].inventory[0].isReserved)
        XCTAssertNotNil(game.manualSaleQuote(storeID: storeID, inventoryID: batch.id))
    }

    func testDeclinedPurchaseMovesVehicleAndCashIntoCompetitorInventory() throws {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 1)
        stockCompetitors(game, vehiclesPerBranch: 8)
        game.advanceWeek()
        let item = try XCTUnwrap(game.purchaseCases.first(where: { $0.competitorOffer != nil }))
        let offer = try XCTUnwrap(item.competitorOffer)
        let competitorIndex = try XCTUnwrap(game.competitors.firstIndex(where: { $0.id == offer.competitorID }))
        let cashBefore = game.competitors[competitorIndex].cash
        let stockBefore = game.competitors[competitorIndex].branches.flatMap(\.inventory)
            .filter { $0.category == item.category }.reduce(0) { $0 + $1.count }

        game.declinePurchaseCase(item.id)

        let competitor = game.competitors[competitorIndex]
        let stockAfter = competitor.branches.flatMap(\.inventory)
            .filter { $0.category == item.category }.reduce(0) { $0 + $1.count }
        XCTAssertEqual(competitor.cash, cashBefore - offer.price * item.lotCount)
        XCTAssertEqual(stockAfter, stockBefore + item.lotCount)
    }

    func testEveryShownCompetitorPurchaseOfferIsHonoredWhenThePlayerDeclines() throws {
        var honored = 0
        for seed in 1...8 {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: seed * 1_000_003)
            for week in 0..<6 {
                // 前半は成り行きの在庫で確かめる。競合の店はほぼ毎週満車になり、提示は少ない。
                // 後半は店を広げ、客を割り振る途中や断った後で満車になる場合を多く通す。
                if week >= 3 {
                    stockCompetitors(game, vehiclesPerBranch: 8)
                    for index in game.competitors.indices {
                        for branch in game.competitors[index].branches.indices {
                            game.competitors[index].branches[branch].capacity = 24 + (seed + week) % 4 * 6
                        }
                    }
                }
                game.advanceWeek()
                while let item = game.purchaseCases.first {
                    let rivals = Dictionary(uniqueKeysWithValues: game.competitors.map {
                        ($0.id, (cash: $0.cash, stock: $0.branches.reduce(0) { $0 + $1.inventoryCount }))
                    })
                    game.declinePurchaseCase(item.id)
                    for competitor in game.competitors {
                        let before = try XCTUnwrap(rivals[competitor.id])
                        let bought = item.competitorOffer?.competitorID == competitor.id ? item.lotCount : 0
                        XCTAssertEqual(competitor.cash, before.cash - bought * (item.competitorOffer?.price ?? 0), "seed \(seed)")
                        XCTAssertEqual(competitor.branches.reduce(0) { $0 + $1.inventoryCount }, before.stock + bought, "seed \(seed)")
                    }
                    if item.competitorOffer != nil { honored += 1 }
                }
            }
        }
        XCTAssertGreaterThan(honored, 30, "提示のある客が少なく、確かめたことにならない")
    }

    /// 先の客の車で競合が満車になったら、待っている客の買取額は、買えるほかの競合の額に替わる。いなければ消える。
    func testCompetitorOfferIsReplacedOrRemovedWhenItsBranchFillsUp() throws {
        for hasAnotherBuyer in [true, false] {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: 1)
            stockCompetitors(game, vehiclesPerBranch: 8)
            game.advanceWeek()
            let district = try XCTUnwrap(game.plot(id: game.stores[0].plotID)?.district)
            let cases = game.purchaseCases.filter { $0.competitorOffer != nil }
            let sold = try XCTUnwrap(cases.first)
            let waiting = try XCTUnwrap(cases.dropFirst().first)
            let offer = try XCTUnwrap(waiting.competitorOffer)
            XCTAssertEqual(sold.competitorOffer?.competitorID, offer.competitorID)
            let buyer = try XCTUnwrap(game.competitors.firstIndex { $0.id == offer.competitorID })
            let branch = try XCTUnwrap(game.competitors[buyer].branches.firstIndex {
                game.plot(id: $0.plotID)?.district == district
            })
            let other = try XCTUnwrap(game.competitors.indices.first { $0 != buyer })
            if hasAnotherBuyer {
                var opened = game.competitors[buyer].branches[branch]
                opened.capacity += 20
                game.competitors[other].branches.append(opened)
            }
            game.competitors[buyer].branches[branch].capacity
                = game.competitors[buyer].branches[branch].inventoryCount + sold.lotCount

            game.declinePurchaseCase(sold.id)

            let current = try XCTUnwrap(game.purchaseCases.first { $0.id == waiting.id })
            if hasAnotherBuyer {
                let replaced = try XCTUnwrap(current.competitorOffer)
                XCTAssertEqual(replaced.competitorID, game.competitors[other].id)
                let cash = game.competitors[other].cash
                game.declinePurchaseCase(waiting.id)
                XCTAssertEqual(game.competitors[other].cash, cash - replaced.price * waiting.lotCount)
            } else {
                XCTAssertNil(current.competitorOffer, "満車の競合の買取額が残っている")
            }
        }
    }

    func testLostSaleConsumesCompetitorStockAndCreditsActualRevenue() throws {
        // 状態が希望に届かない車なので成約率は低い。偶然成約した乱数は飛ばす。
        for seed in 1...20 {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: seed)
            let storeID = try XCTUnwrap(game.stores.first?.id)
            let rivalIndex = try XCTUnwrap(game.competitors.indices.first(where: {
                game.competitors[$0].branches.contains { branch in branch.inventory.contains { $0.count > 0 } }
            }))
            let rival = game.competitors[rivalIndex]
            let rivalBucket = try XCTUnwrap(rival.branches.flatMap(\.inventory).first(where: { $0.count > 0 }))
            let model = try XCTUnwrap(VehicleCatalog.available(through: game.turn).first(where: { $0.category == rivalBucket.category && !$0.isRareClassic }))
            let playerBatch = InventoryBatch(
                modelID: model.id, category: rivalBucket.category, count: 1,
                averageCost: model.baseWholesalePrice, quality: 0.45,
                modelYear: game.year - 8, mileage: 160_000, acquiredTurn: game.turn
            )
            game.stores[0].inventory = [playerBatch]
            let offer = CompetitorOfferBenchmark(
                competitorID: rival.id, price: max(30, model.referenceRetailPrice),
                quality: rivalBucket.averageQuality,
                category: rivalBucket.category, purpose: rivalBucket.purpose
            )
            let lead = BuyerLead(
                id: UUID(), storeID: storeID, preference: .category(rivalBucket.category),
                budget: offer.price, minimumQuality: 0.95, priceSensitivity: 1,
                generatedTurn: game.turn, purpose: rivalBucket.purpose,
                competitorOffer: offer
            )
            game.buyerLeads = [lead]
            func rivalStock() -> Int {
                game.competitors[rivalIndex].branches.flatMap(\.inventory)
                    .filter { $0.category == rivalBucket.category }.reduce(0) { $0 + $1.count }
            }
            let cashBefore = game.competitors[rivalIndex].cash
            let stockBefore = rivalStock()

            let result = try XCTUnwrap(game.negotiateManualSale(
                storeID: storeID, buyerLeadID: lead.id,
                inventoryID: playerBatch.id, strategy: .holdPrice
            ))
            XCTAssertGreaterThan(result.closeChance, 0)
            XCTAssertLessThan(result.closeChance, 0.25)
            if result.succeeded {
                XCTAssertEqual(game.competitors[rivalIndex].cash, cashBefore)
                XCTAssertEqual(rivalStock(), stockBefore)
                continue
            }
            XCTAssertEqual(game.competitors[rivalIndex].cash, cashBefore + offer.price)
            XCTAssertEqual(rivalStock(), stockBefore - 1)
            return
        }
        XCTFail("20回の商談がすべて成約しました")
    }

    func testCompanyExpertiseContributesTwentyFivePercentAndDerivesBusinessName() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.stores[0].expertise.categories[.suv] = 10
        game.companyExpertise.categories[.suv] = 40
        game.stores[0].expertise.procurementSources[.auction] = 8
        game.companyExpertise.procurementSources[.auction] = 40

        XCTAssertEqual(game.effectiveCategoryExpertise(for: game.stores[0], category: .suv), 20, accuracy: 0.001)
        XCTAssertEqual(game.effectiveSourceExpertise(for: game.stores[0], source: .auction), 18, accuracy: 0.001)
        XCTAssertEqual(game.derivedBusinessName(for: game.stores[0]), "SUVに強い店")
    }

    func testCompetitorsSignalAtFourWeeksAndShiftResourcesByEightWeeks() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        func seedProfitableSegments() {
            for competitorIndex in game.competitors.indices {
                guard let district = game.competitors[competitorIndex].branches.first
                    .flatMap({ game.plot(id: $0.plotID)?.district }) else { continue }
                let key = MarketSegmentKey(
                    district: district,
                    category: .suv,
                    purpose: .outdoor,
                    productKind: .outdoor
                )
                let records = (0..<4).map { offset in
                    SegmentWeekRecord(
                        turn: game.turn - 3 + offset,
                        demand: 3,
                        competitorSales: 1,
                        unmetDemand: 2,
                        competitorRevenue: 520,
                        competitorCost: 340
                    )
                }
                game.segmentMarkets[key] = SegmentMarketState(
                    demandCarry: 0,
                    records: records,
                    blueOceanWeeks: 0
                )
                game.competitors[competitorIndex].segmentRecords[key] = records
            }
        }
        let initialAdvertising = game.competitors.flatMap(\.branches).reduce(0) { $0 + $1.advertising }

        for _ in 0..<4 {
            seedProfitableSegments()
            game.advanceWeek()
        }

        XCTAssertTrue(game.competitors.allSatisfy { ($0.profitableSegmentWeeks[.suv] ?? 0) >= 4 })
        XCTAssertTrue(game.reports.flatMap(\.notes).contains { $0.contains("競合追随兆候") && $0.contains("SUV") })

        for _ in 0..<4 {
            seedProfitableSegments()
            game.advanceWeek()
        }

        let shiftedCompetitors = game.competitors.filter { $0.category != .suv }
        XCTAssertTrue(shiftedCompetitors.allSatisfy { ($0.targetInventoryShare[.suv] ?? 0) >= 0.20 })
        XCTAssertGreaterThan(game.competitors.flatMap(\.branches).reduce(0) { $0 + $1.advertising }, initialAdvertising)
        XCTAssertTrue(game.competitors.flatMap(\.branches).contains { !$0.productizationQueue.isEmpty })
    }

    func testFiftyTwoWeekBalanceScenariosAcrossFixedSeeds() throws {
        guard ProcessInfo.processInfo.environment["RUN_LONG_TERM_TESTS"] == "1" else {
            throw XCTSkip("長期シミュレーションは RUN_LONG_TERM_TESTS=1 の明示指定時のみ実行します")
        }
        let seeds = [3, 11, 29]
        var largeGeneral: [BalanceSnapshot] = []
        var smallGeneral: [BalanceSnapshot] = []
        var smallSpecialist: [BalanceSnapshot] = []
        for seed in seeds {
            largeGeneral.append(runBalanceScenario(
                plan: .business,
                capital: 50_000,
                policy: StoreMarketPolicy(),
                employeeScale: 8,
                advertising: 500,
                openingInventoryTarget: 25,
                scenarioSeed: seed
            ))
            smallGeneral.append(runBalanceScenario(
                plan: .business,
                capital: 3_500,
                policy: StoreMarketPolicy(),
                employeeScale: 4,
                advertising: 80,
                openingInventoryTarget: 4,
                scenarioSeed: seed
            ))
            smallSpecialist.append(runBalanceScenario(
                plan: .business,
                capital: 3_500,
                policy: StoreMarketPolicy(
                    priorityCategories: [.minivan, .pickup],
                    targetPurpose: .work,
                    acceptedConditions: [.normal, .rough, .faulty]
                ),
                employeeScale: 4,
                advertising: 80,
                openingInventoryTarget: 4,
                scenarioSeed: seed
            ))
        }

        let largeSales = largeGeneral.reduce(0) { $0 + $1.sales }
        let smallSales = smallGeneral.reduce(0) { $0 + $1.sales }
        let generalCash = smallGeneral.reduce(0) { $0 + $1.cash }
        let specialistCash = smallSpecialist.reduce(0) { $0 + $1.cash }
        XCTAssertGreaterThan(largeSales, smallSales)
        XCTAssertGreaterThanOrEqual(largeGeneral.map(\.maximumShare).reduce(0, +), smallGeneral.map(\.maximumShare).reduce(0, +))
        XCTAssertGreaterThanOrEqual(
            specialistCash,
            generalCash - 300,
            "専門化はトレンド次第で総合店を下回り得るが、対象市場への適合で大幅な不利にはならない"
        )
        XCTAssertGreaterThanOrEqual(smallSpecialist.filter(\.survived).count, smallGeneral.filter(\.survived).count)
    }

    func testRobustGeneralStoresRunFor156WeeksAcrossFixedSeeds() throws {
        guard ProcessInfo.processInfo.environment["RUN_LONG_TERM_TESTS"] == "1" else {
            throw XCTSkip("長期シミュレーションは RUN_LONG_TERM_TESTS=1 の明示指定時のみ実行します")
        }
        let snapshots = [5, 17, 43].map { seed in
            runBalanceScenario(
                plan: .business,
                capital: 100_000,
                policy: StoreMarketPolicy(),
                employeeScale: 8,
                advertising: 320,
                openingInventoryTarget: 24,
                scenarioSeed: seed,
                weeks: 156
            )
        }

        XCTAssertTrue(snapshots.allSatisfy(\.survived))
        XCTAssertTrue(snapshots.allSatisfy { $0.sales > 0 })
        XCTAssertTrue(snapshots.allSatisfy { $0.cash > -2_000 })
    }

    func testAllWorkshopKindsExposeAnExternalPartnerFromTheStart() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities = []
        game.stores[0].employees = []
        let storeID = game.stores[0].id
        let normal = InventoryBatch(
            modelID: "hinode-familia",
            category: .minivan,
            count: 1,
            averageCost: 180,
            quality: 0.64,
            modelYear: 2023,
            mileage: 68_000,
            acquiredTurn: game.turn
        )
        let faulty = InventoryBatch(
            modelID: "hinode-familia",
            category: .minivan,
            count: 1,
            averageCost: 70,
            quality: 0.45,
            modelYear: 2020,
            mileage: 120_000,
            acquiredTurn: game.turn,
            condition: VehicleConditionProfile(exterior: 50, interior: 48, mechanical: 30),
            fault: .major
        )
        game.stores[0].inventory = [normal, faulty]

        let expected: [(WorkshopProjectKind, OutsourcePartnerKind)] = [
            (.basicService, .generalRepair),
            (.refurbishment, .specialist),
            (.camperConversion, .specialist),
            (.workConversion, .fabrication),
            (.outdoorConversion, .fabrication)
        ]
        for (kind, partner) in expected {
            let preview = try! XCTUnwrap(game.workshopProjectPreview(
                storeID: storeID,
                inventoryID: normal.id,
                kind: kind,
                fulfillment: .outsourced
            ))
            XCTAssertEqual(preview.outsourcePartner, partner)
        }
        XCTAssertEqual(game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: faulty.id,
            kind: .repair,
            fulfillment: .outsourced
        )?.outsourcePartner, .generalRepair)
    }

    func testTrendMultipliesDemandAndRaisesProcurementOnlyAfterTwoWeeks() {
        let game = GameEngine()
        game.resetGame(simulationSeed: 31)
        startPlayableGame(game)
        let storeID = game.stores[0].id
        let district = game.plot(id: game.stores[0].plotID)!.district
        let model = VehicleCatalog.entry(id: "hinode-familia")!
        let beforeWholesale = game.vehicleWholesaleValue(
            modelID: model.id,
            category: .minivan,
            modelYear: game.year - 3,
            mileage: 45_000,
            quality: 0.78,
            in: district
        )
        game.segmentTrends = [SegmentTrend(
            kind: .campingBoom,
            districts: [district],
            categories: [.minivan],
            startTurn: game.turn,
            peakWeeks: 8,
            peakMultiplier: 2.4
        )]
        let startWholesale = game.vehicleWholesaleValue(
            modelID: model.id,
            category: .minivan,
            modelYear: game.year - 3,
            mileage: 45_000,
            quality: 0.78,
            in: district
        )
        XCTAssertEqual(startWholesale, beforeWholesale)

        game.turn += 2
        // 客数は週ごとに振れるので、流行の効果は同じ週どうしで比べる。
        let trends = game.segmentTrends
        game.segmentTrends = []
        let baseline = try! XCTUnwrap(game.segmentOpportunityReports(storeID: storeID, district: district).first {
            $0.key.productKind == .camper && $0.key.category == .minivan
        })
        game.segmentTrends = trends
        let peak = try! XCTUnwrap(game.segmentOpportunityReports(storeID: storeID, district: district).first {
            $0.key.productKind == .camper && $0.key.category == .minivan
        })
        let afterWholesale = game.vehicleWholesaleValue(
            modelID: model.id,
            category: .minivan,
            modelYear: game.year - 3,
            mileage: 45_000,
            quality: 0.78,
            in: district
        )
        XCTAssertGreaterThan(peak.trendMultiplier, 1.0)
        XCTAssertLessThan(peak.trendMultiplier, 2.4)
        XCTAssertGreaterThan(peak.fourWeekDemand.upperBound, baseline.fourWeekDemand.upperBound)
        let marginLift = Double(peak.estimatedUnitMargin.upperBound)
            / Double(max(1, baseline.estimatedUnitMargin.upperBound))
        XCTAssertGreaterThan(marginLift, 1.25)
        XCTAssertLessThanOrEqual(marginLift, 2.0)
        XCTAssertGreaterThan(afterWholesale, startWholesale)
    }

    func testBlueOceanCanCreateFundedEntrantWithRealProductizationQueue() {
        let game = GameEngine()
        game.resetGame(simulationSeed: 53)
        startPlayableGame(game)
        game.turn = 8
        let key = MarketSegmentKey(
            district: .industrial,
            category: .pickup,
            purpose: .work,
            productKind: .workCargo
        )
        let records = (0..<4).map {
            SegmentWeekRecord(turn: game.turn - 3 + $0, demand: 3, unmetDemand: 2)
        }
        game.segmentMarkets[key] = SegmentMarketState(
            demandCarry: 0,
            records: records,
            blueOceanWeeks: 9
        )
        for competitorIndex in game.competitors.indices {
            for branchIndex in game.competitors[competitorIndex].branches.indices
            where game.plot(id: game.competitors[competitorIndex].branches[branchIndex].plotID)?.district == key.district {
                game.competitors[competitorIndex].branches[branchIndex].inventory.removeAll()
            }
        }
        let beforeCount = game.competitors.count

        game.advanceWeek()

        XCTAssertEqual(game.competitors.count, beforeCount + 1)
        let entrant = try! XCTUnwrap(game.competitors.first(where: \.isMarketEntrant))
        XCTAssertEqual(entrant.category, .pickup)
        XCTAssertGreaterThan(entrant.cash, 0)
        XCTAssertEqual(entrant.branches.count, 1)
        XCTAssertEqual(entrant.branches[0].productizationQueue.first?.marketProductKind, .workCargo)
        XCTAssertTrue(entrant.branches[0].productizationQueue.first?.outsourced == true)
    }

    func testFourSalesCanEarnRegionalNicheLeadershipAndReferralLabel() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let district = game.plot(id: game.stores[0].plotID)!.district
        let key = MarketSegmentKey(
            district: district,
            category: .suv,
            purpose: .outdoor,
            productKind: .outdoor
        )
        game.stores[0].segmentRecords[key] = [
            SegmentWeekRecord(turn: game.turn, playerSales: 4)
        ]
        for competitorIndex in game.competitors.indices {
            game.competitors[competitorIndex].segmentRecords[key] = [
                SegmentWeekRecord(turn: game.turn, competitorSales: 3)
            ]
        }

        XCTAssertEqual(game.regionalNicheLeaderKey(for: game.stores[0]), key)
        XCTAssertEqual(
            game.regionalNicheLeaderLabel(for: game.stores[0]),
            "地域ニッチNo.1・\(MarketProductKind.outdoor.name)"
        )
    }

    func testBuyingShareWithAdvertisingRaisesWeeklyFixedBurden() {
        func noSalesWeek(advertising: Int) -> (profit: Int, advertisingCost: Int) {
            let game = GameEngine()
            game.resetGame()
            startPlayableGame(game)
            game.stores[0].inventory = []
            game.stores[0].advertising = advertising
            game.buyerLeads = []
            game.purchaseCases = []
            game.corporateOpportunities = []
            game.advanceWeek()
            return (game.stores[0].lastProfit, game.finance.advertising)
        }

        let normal = noSalesWeek(advertising: 80)
        let volume = noSalesWeek(advertising: 500)
        XCTAssertGreaterThan(volume.advertisingCost, normal.advertisingCost)
        XCTAssertLessThan(volume.profit, normal.profit)
    }

    func testConsignmentUsesMarketPriceAndSettlesOnceOrReturnsOriginalCar() throws {
        var sold = false
        var returned = false
        for seed in 1...32 {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: seed)
            let store = game.stores[0]
            let car = try XCTUnwrap(store.inventory.first)
            var expensive = car
            expensive.averageCost += 500
            XCTAssertEqual(game.consignmentQuote(for: car, store: store).proceeds,
                           game.consignmentQuote(for: expensive, store: store).proceeds)
            let assets = game.finance.inventoryAssets
            XCTAssertTrue(game.consignInventory(storeID: store.id, category: car.category, count: 1))
            XCTAssertEqual(game.stores[0].inventoryCount, store.inventoryCount - 1)
            XCTAssertEqual(game.finance.inventoryAssets, assets)
            XCTAssertEqual(game.incomingCount(for: store.id), 1)
            game.advanceWeek()
            let report = try XCTUnwrap(game.lastReport)
            XCTAssertTrue(game.auctionConsignments.isEmpty)
            XCTAssertEqual(report.salesSummary.sales, 0)
            if report.sales == 1 {
                sold = true
                XCTAssertEqual(report.costOfSales, car.averageCost)
                XCTAssertEqual(report.revenue, report.vehicleCashSummary.salesCashReceived)
                XCTAssertEqual(report.storeResults.first?.revenue, report.revenue)
                XCTAssertFalse(game.stores[0].inventory.contains { $0.id == car.id })
                game.advanceWeek()
                XCTAssertEqual(game.lastReport?.revenue, 0)
            } else {
                returned = true
                XCTAssertEqual(report.sales, 0)
                XCTAssertEqual(report.revenue, 0)
                XCTAssertEqual(report.costOfSales, 0)
                XCTAssertTrue(game.stores[0].inventory.contains(car))
            }
            if sold && returned { break }
        }
        XCTAssertTrue(sold && returned)
    }

    func testStaffCanBeHiredAndFired() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id

        XCTAssertEqual(game.stores[0].staff, 0)
        XCTAssertEqual(game.weeklyOpportunityCapacity(storeID: storeID), 8)

        XCTAssertTrue(game.hireStaff(for: storeID))
        XCTAssertEqual(game.stores[0].staff, 1)
        XCTAssertFalse(game.stores[0].employees[0].name.isEmpty)
        XCTAssertGreaterThan(game.stores[0].employees[0].monthlySalary, 0)
        XCTAssertEqual(game.weeklyOpportunityCapacity(storeID: storeID), 8)

        XCTAssertTrue(game.fireStaff(for: storeID))
        XCTAssertEqual(game.stores[0].staff, 0)
        XCTAssertFalse(game.fireStaff(for: storeID))
    }

    /// 能力の高い社員ほど多く調べ、需要の読みも今ある出来事の先行きに近い。事実はだれが書いても同じ。
    func testProposalGroundsFollowTheSkillOfTheAuthor() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = game.stores[0].id
        func grounds(_ skill: Int) -> [ProposalGround] {
            var person = game.employeeCandidates(for: storeID)[0]
            person.assignment = .sales
            person.salesSkill = skill
            return game.proposalGrounds(for: .signboard(.suv), at: storeID, by: person)
        }
        let novice = grounds(20), expert = grounds(95)
        XCTAssertEqual(novice.map(\.topic), [.demand])
        XCTAssertEqual(expert.map(\.topic), [.demand, .categories([.suv, .pickup]), .sideEffect])
        XCTAssertEqual(novice[0].value, expert[0].value)
        let outlook = game.projectedDemandIndex(weeks: GameTuning.Proposals.observationWeeks) * 100
        XCTAssertEqual(try XCTUnwrap(expert[0].expected), outlook, accuracy: 0.001)
    }

    func testNamedEmployeeCandidateHasIndividualSkillsAndPayroll() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let candidates = game.employeeCandidates(for: storeID)

        XCTAssertEqual(candidates.count, 5)
        XCTAssertEqual(Set(candidates.map(\.id)).count, candidates.count)
        let candidate = candidates[1]
        XCTAssertTrue(game.hireEmployee(candidate.id, for: storeID))

        XCTAssertEqual(game.stores[0].employees, [candidate])
        XCTAssertEqual(game.stores[0].employeeMonthlyPayroll, candidate.monthlySalary)
        XCTAssertEqual(game.monthlyPersonnelCost(for: game.stores[0]), candidate.monthlySalary)
        XCTAssertFalse(game.employeeCandidates(for: storeID).contains { $0.id == candidate.id })
    }

    func testEmployeeCandidatesRefreshEveryWeekAndCoverEachSpecialty() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, simulationSeed: 29)
        let storeID = game.stores[0].id
        let firstWeek = game.employeeCandidates(for: storeID)

        let expectedSpecialties = Set(["販売専門", "仕入専門", "整備技術者"])
        XCTAssertEqual(Set(firstWeek.map(\.specialtyName)), expectedSpecialties)
        XCTAssertGreaterThanOrEqual(
            firstWeek.first(where: { $0.specialtyName == "仕入専門" })?.procurementSkill ?? 0,
            76
        )
        for candidate in firstWeek {
            let commercialSkills = [candidate.salesSkill, candidate.procurementSkill]
            XCTAssertFalse(candidate.serviceSkill >= 70 && (commercialSkills.max() ?? 0) >= 70)
            if candidate.specialtyName == "整備技術者" {
                XCTAssertLessThanOrEqual(commercialSkills.max() ?? 0, 50)
            } else {
                XCTAssertLessThanOrEqual(candidate.serviceSkill, 50)
            }
        }

        game.turn += 1
        let secondWeek = game.employeeCandidates(for: storeID)

        XCTAssertEqual(firstWeek.count, 5)
        XCTAssertEqual(secondWeek.count, 5)
        XCTAssertNotEqual(Set(firstWeek.map(\.id)), Set(secondWeek.map(\.id)))
        XCTAssertEqual(Set(secondWeek.map(\.specialtyName)), expectedSpecialties)
    }

    func testEliteAbilityDoublesAutomationCapacityAndCommandsHigherSalary() {
        let game = GameEngine()
        let low = StoreEmployee(
            name: "新人", salesSkill: 20, procurementSkill: 20,
            serviceSkill: 20, monthlySalary: 24
        )
        let elite = StoreEmployee(
            name: "エース", salesSkill: 99, procurementSkill: 99,
            serviceSkill: 99, monthlySalary: 100
        )

        XCTAssertEqual(game.employeeWeeklyCaseCapacity(for: low, assignment: .sales), 5)
        XCTAssertEqual(game.employeeWeeklyCaseCapacity(for: elite, assignment: .sales), 10)
        XCTAssertEqual(
            game.employeeWeeklyCaseCapacity(for: low, assignment: .procurement),
            game.employeeWeeklyCaseCapacity(for: low, assignment: .sales)
        )
        XCTAssertEqual(
            game.employeeWeeklyCaseCapacity(for: elite, assignment: .procurement),
            game.employeeWeeklyCaseCapacity(for: elite, assignment: .sales)
        )
        XCTAssertGreaterThanOrEqual(elite.marketMonthlySalary, low.marketMonthlySalary * 2)
        XCTAssertEqual(game.employeeSalesCloseAdjustment(low), -0.07, accuracy: 0.0001)
        XCTAssertEqual(game.employeeSalesCloseAdjustment(elite), 0.10, accuracy: 0.0001)
    }

    func testCompensationPlansKeepSalesCommissionWithinTheirRange() {
        let percent = GameTuning.Payroll.planCommissionPercent
        XCTAssertEqual(EmployeeCompensationType.fixed.commissionRate, 10)
        XCTAssertEqual(EmployeeCompensationType.balanced.commissionRate, 12)
        XCTAssertEqual(EmployeeCompensationType.performance.commissionRate, 14)
        let minimumEmployee = StoreEmployee(
            name: "歩合下限", salesSkill: 50, procurementSkill: 50,
            serviceSkill: 50,
            monthlySalary: 40, commissionRate: 0
        )
        let employee = StoreEmployee(
            name: "歩合上限", salesSkill: 70, procurementSkill: 70,
            serviceSkill: 70,
            monthlySalary: 60, commissionRate: 50
        )
        XCTAssertEqual(minimumEmployee.commissionRate, percent.fixed)
        XCTAssertEqual(employee.commissionRate, percent.performance)
    }

    /// 多く売る販売担当は月給重視型、あまり売らない販売担当は成果型のほうが、店の費用が少ない。
    func testPayPlansSuitDifferentSalesVolumes() {
        func monthlyCost(_ plan: EmployeeCompensationType, gross: Int) -> Int {
            let employee = StoreEmployee(
                name: "費用の比較", salesSkill: 85, appraisalSkill: 60, procurementSkill: 60, serviceSkill: 60,
                managementSkill: 40, compensation: plan, assignment: .sales
            )
            return employee.monthlySalary + employee.commission(onGrossProfit: gross)
        }
        XCTAssertLessThan(monthlyCost(.performance, gross: 80), monthlyCost(.fixed, gross: 80))
        XCTAssertLessThan(monthlyCost(.fixed, gross: 400), monthlyCost(.performance, gross: 400))
    }

    func testEmployeeSkillsImproveSalesAndAppraisalAccuracy() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id

        XCTAssertEqual(game.employeeSalesCloseAdjustment(for: storeID), 0)
        XCTAssertEqual(game.employeeAppraisalAccuracyBonus(for: storeID), 0)

        let employee = StoreEmployee(
            name: "技能テスト", salesSkill: 90, appraisalSkill: 86,
            procurementSkill: 90, serviceSkill: 90,
            monthlySalary: 50, assignment: .sales
        )
        game.stores[0].employees = [employee]
        game.stores[0].salesControlMode = .employee

        // 販売は能力20で-7pt、99で+10pt。買取の交渉は-12ptと+6pt。能力90はその間を直線で結んだ値になる。
        let expectedAdjustment = -0.07 + 0.17 * (90.0 - 20) / 79
        let expectedProcurementAdjustment = -0.12 + 0.18 * (90.0 - 20) / 79
        XCTAssertGreaterThan(expectedAdjustment, 0)
        XCTAssertEqual(game.employeeSalesCloseAdjustment(for: storeID), expectedAdjustment, accuracy: 0.0001)
        XCTAssertGreaterThanOrEqual(game.employeeAppraisalAccuracyBonus(employee), 10)
        XCTAssertEqual(game.employeeProcurementCloseAdjustment(employee), expectedProcurementAdjustment, accuracy: 0.0001)
        XCTAssertEqual(game.weeklyOpportunityCapacity(storeID: storeID), 8)
    }

    func testEmployeeAbilityLabelsUseSalesProcurementAndAppraisalService() {
        XCTAssertEqual(EmployeeAssignment.sales.name, "販売")
        XCTAssertEqual(EmployeeAssignment.procurement.name, "仕入")
        XCTAssertEqual(EmployeeAssignment.service.name, "査定・整備")
        XCTAssertEqual(EmployeeTrainingFocus.procurement.name, "仕入")
        XCTAssertEqual(EmployeeTrainingFocus.service.name, "査定・整備")
    }

    func testEmployeeTrainingCostsCashRaisesSkillAndSalaryOnlyOncePerWeek() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 10_000
        let storeID = game.stores[0].id
        XCTAssertTrue(game.hireStaff(for: storeID))
        let employee = game.stores[0].employees[0]
        let beforeCash = game.cash

        XCTAssertTrue(game.trainEmployee(employee.id, at: storeID, focus: .procurement))
        XCTAssertEqual(game.cash, beforeCash - game.employeeTrainingCost)
        XCTAssertEqual(game.stores[0].employees[0].procurementSkill, employee.procurementSkill + 3)
        XCTAssertEqual(game.stores[0].employees[0].monthlySalary, employee.monthlySalary + 1)
        XCTAssertFalse(game.trainEmployee(employee.id, at: storeID, focus: .sales))

        game.turn += 1
        XCTAssertTrue(game.trainEmployee(employee.id, at: storeID, focus: .sales))
    }

    func testEmployeeModelExposesOnlyFourAbilityTracksAndFiveAssignments() {
        XCTAssertEqual(Set(EmployeeTrainingFocus.allCases.map(\.rawValue)), ["sales", "procurement", "service", "management"])
        XCTAssertEqual(Set(EmployeeAssignment.allCases.map(\.rawValue)), ["unassigned", "manager", "sales", "procurement", "service"])

        let employee = StoreEmployee(
            name: "4能力", salesSkill: 61, procurementSkill: 62,
            serviceSkill: 64, managementSkill: 65,
            monthlySalary: 40, assignment: .unassigned
        )
        XCTAssertEqual(employee.salesSkill, 61)
        XCTAssertEqual(employee.procurementSkill, 62)
        XCTAssertEqual(employee.serviceSkill, 64)
        XCTAssertEqual(employee.managementSkill, 65)
    }

    func testMarketPolicyChangeIsStagedUntilTheFollowingWeek() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let original = game.stores[0].marketPolicy
        var edited = game.stores[0]
        let next = StoreMarketPolicy(
            priorityCategories: [.suv, .pickup, .sports],
            priorityOrigins: [.imported],
            targetPurpose: .outdoor,
            acceptedConditions: [.normal, .rough, .faulty]
        )
        edited.marketPolicy = next

        game.updateStore(edited)

        XCTAssertEqual(game.stores[0].marketPolicy, original)
        XCTAssertEqual(game.stores[0].pendingMarketPolicy, next)
        game.advanceWeek()
        XCTAssertEqual(game.stores[0].marketPolicy, next)
        XCTAssertNil(game.stores[0].pendingMarketPolicy)
    }

    func testMarketPolicyCanSpecializeInFaultyVehiclesWithoutAcceptingNormalCars() {
        var policy = StoreMarketPolicy(
            priorityCategories: [.pickup], targetPurpose: .work,
            acceptedConditions: [.faulty]
        )
        policy.normalize()
        XCTAssertEqual(policy.acceptedConditions, [.faulty])

        policy.acceptedConditions = []
        policy.normalize()
        XCTAssertEqual(policy.acceptedConditions, [.normal])
    }

    func testWorkshopLaborAndBaysAreIndependentBottlenecksAndWorkPausesWithoutTechnician() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities.insert(.serviceWorkshop)
        game.stores[0].employees = [StoreEmployee(
            name: "一人工数", salesSkill: 40, procurementSkill: 40,
            serviceSkill: 25,
            monthlySalary: 35, assignment: .service
        )]
        let storeID = game.stores[0].id
        let batches = (0..<3).map { offset in
            InventoryBatch(
                modelID: "hokuto-ridge", category: .suv, count: 1,
                averageCost: 180, quality: 0.62,
                modelYear: 2024, mileage: 70_000 + offset * 1_000,
                acquiredTurn: game.turn
            )
        }
        game.stores[0].inventory = batches

        XCTAssertEqual(game.stores[0].workshopBays, 2)
        let weeklyLabor = game.stores[0].weeklyWorkshopLabor
        XCTAssertEqual(weeklyLabor, 10)
        XCTAssertTrue(game.startWorkshopProject(storeID: storeID, inventoryID: batches[0].id, kind: .refurbishment))
        XCTAssertTrue(game.startWorkshopProject(storeID: storeID, inventoryID: batches[1].id, kind: .refurbishment))
        XCTAssertNil(game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: batches[2].id,
            kind: .refurbishment,
            fulfillment: .inHouse
        ))
        XCTAssertNotNil(game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: batches[2].id,
            kind: .refurbishment,
            fulfillment: .outsourced
        ))

        let before = game.stores[0].inventory.compactMap { $0.workshopProject?.remainingWork }.reduce(0, +)
        game.advanceWeek()
        let afterOneTechnicianWeek = game.stores[0].inventory.compactMap { $0.workshopProject?.remainingWork }.reduce(0, +)
        XCTAssertEqual(before - afterOneTechnicianWeek, weeklyLabor)

        game.stores[0].employees = []
        game.advanceWeek()
        let afterPausedWeek = game.stores[0].inventory.compactMap { $0.workshopProject?.remainingWork }.reduce(0, +)
        XCTAssertEqual(afterPausedWeek, afterOneTechnicianWeek)
    }

    func testEveryProductizationCanBeOutsourcedAndInHouseIsCheaperWhenAvailable() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let batch = InventoryBatch(
            modelID: "hokuto-ridge", category: .suv, count: 1,
            averageCost: 30, quality: 0.48, modelYear: 2022,
            mileage: 110_000, acquiredTurn: game.turn,
            condition: VehicleConditionProfile(exterior: 52, interior: 50, mechanical: 30),
            fault: .major
        )
        game.stores[0].inventory = [batch]

        let outsourced = try! XCTUnwrap(game.workshopProjectPreview(storeID: storeID, inventoryID: batch.id, kind: .repair))
        XCTAssertTrue(outsourced.outsourced)
        XCTAssertEqual(outsourced.requiredWork, 16)
        XCTAssertEqual(outsourced.weeks, 3)
        let outsourcedRefurbishment = try! XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: batch.id,
            kind: .refurbishment,
            fulfillment: .outsourced
        ))
        XCTAssertEqual(outsourcedRefurbishment.outsourcePartner, .specialist)
        XCTAssertEqual(outsourcedRefurbishment.qualityCap, 90)

        game.stores[0].facilities.insert(.serviceWorkshop)
        game.stores[0].employees = [StoreEmployee(
            name: "再生整備士", salesSkill: 40, procurementSkill: 70,
            serviceSkill: 75,
            monthlySalary: 45, assignment: .service
        )]
        let inHouse = try! XCTUnwrap(game.workshopProjectPreview(storeID: storeID, inventoryID: batch.id, kind: .repair))
        XCTAssertFalse(inHouse.outsourced)
        XCTAssertEqual(outsourced.finalCostRate, 100)
        let expectedRate = 100 - game.employeeServiceCostDiscount(for: storeID) - 30
        XCTAssertEqual(inHouse.finalCostRate, expectedRate)
        XCTAssertEqual(
            inHouse.cost,
            Int((Double(inHouse.outsourceBaselineCost) * Double(expectedRate) / 100).rounded())
        )
        let refurbishment = try! XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: batch.id,
            kind: .refurbishment,
            fulfillment: .inHouse
        ))
        XCTAssertLessThan(refurbishment.cost, outsourcedRefurbishment.cost)
        XCTAssertLessThanOrEqual(refurbishment.weeks, outsourcedRefurbishment.weeks)
        XCTAssertGreaterThan(refurbishment.projectedSalePrice, batch.averageCost + refurbishment.cost)
    }

    func testAllWorkshopKindsUseSkillBasedInHouseCostsAndCompatibleBays() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let technician = StoreEmployee(
            name: "査定整備士", salesSkill: 40, procurementSkill: 40,
            serviceSkill: 85,
            monthlySalary: 50, assignment: .service
        )

        for kind in WorkshopProjectKind.allCases {
            let category: VehicleCategory = switch kind {
            case .camperConversion: .minivan
            case .workConversion: .pickup
            case .outdoorConversion: .suv
            case .streetTuning, .driftTuning, .circuitTuning: .sports
            case .liftSeatConversion: .compact
            case .wheelchairConversion: .minivan
            case .mobileSalesConversion: .pickup
            case .kitchenCarConversion: .pickup
            default: .compact
            }
            let model = try! XCTUnwrap(VehicleCatalog.all.first {
                $0.category == category && !$0.isRareClassic
            })
            let batch = InventoryBatch(
                modelID: model.id, category: category, count: 1,
                averageCost: 70, quality: 0.58, modelYear: game.year - 4,
                mileage: 68_000, acquiredTurn: game.turn,
                condition: VehicleConditionProfile(exterior: 62, interior: 60, mechanical: 42),
                fault: kind == .repair ? .major : .none
            )
            game.stores[0].inventory = [batch]
            game.stores[0].facilities.remove(.serviceWorkshop)
            game.stores[0].facilities.remove(.customWorkshop)
            game.stores[0].employees = []

            let baseline = try! XCTUnwrap(game.workshopProjectPreview(
                storeID: storeID, inventoryID: batch.id, kind: kind
            ))
            XCTAssertEqual(baseline.finalCostRate, 100, kind.name)

            game.stores[0].employees = [technician]
            let staffOnly = try! XCTUnwrap(game.workshopProjectPreview(
                storeID: storeID, inventoryID: batch.id, kind: kind
            ))
            XCTAssertEqual(staffOnly.finalCostRate, 100, kind.name)
            XCTAssertTrue(staffOnly.outsourced)

            game.stores[0].employees = []
            game.stores[0].facilities.insert(kind.usesCustomizationBay ? .customWorkshop : .serviceWorkshop)
            let bayOnly = try! XCTUnwrap(game.workshopProjectPreview(
                storeID: storeID, inventoryID: batch.id, kind: kind
            ))
            XCTAssertEqual(bayOnly.finalCostRate, 100, kind.name)
            XCTAssertTrue(bayOnly.outsourced)

            game.stores[0].employees = [technician]
            let complete = try! XCTUnwrap(game.workshopProjectPreview(
                storeID: storeID, inventoryID: batch.id, kind: kind
            ))
            let expectedRate = 100 - game.employeeServiceCostDiscount(for: storeID) - 30
            XCTAssertEqual(complete.finalCostRate, expectedRate, kind.name)
            XCTAssertFalse(complete.outsourced)
            XCTAssertEqual(
                complete.cost,
                Int((Double(complete.outsourceBaselineCost) * Double(expectedRate) / 100).rounded()),
                kind.name
            )
        }
    }

    func testWrongWorkshopBayCannotRunWorkInHouse() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let model = try! XCTUnwrap(VehicleCatalog.all.first { $0.category == .compact })
        let batch = InventoryBatch(
            modelID: model.id, category: .compact, count: 1,
            averageCost: 60, quality: 0.55, modelYear: game.year - 5,
            mileage: 72_000, acquiredTurn: game.turn,
            fault: .major
        )
        game.stores[0].inventory = [batch]
        game.stores[0].facilities = [.customWorkshop]
        game.stores[0].employees = [StoreEmployee(
            name: "査定整備士", salesSkill: 40, procurementSkill: 40,
            serviceSkill: 80,
            monthlySalary: 48, assignment: .service
        )]

        XCTAssertNil(game.workshopProjectPreview(
            storeID: storeID, inventoryID: batch.id, kind: .repair, fulfillment: .inHouse
        ))
        let fallback = try! XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID, inventoryID: batch.id, kind: .repair
        ))
        XCTAssertTrue(fallback.outsourced)
        XCTAssertEqual(fallback.finalCostRate, 100)
        XCTAssertEqual(fallback.facilityDiscount, 0)
    }

    func testBulkPlayerStockDoesNotArtificiallyRaiseNormalMarketPrices() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .quality)
        let model = VehicleCatalog.entry(id: "hokuto-ridge")!
        let district = DistrictKind.downtown
        let beforeWholesale = game.vehicleWholesaleValue(
            modelID: model.id, category: .suv, modelYear: game.year - 3,
            mileage: 40_000, quality: 0.82, in: district
        )
        let beforeRetail = game.vehicleRetailValue(
            modelID: model.id, category: .suv, modelYear: game.year - 3,
            mileage: 40_000, quality: 0.82, in: district
        )
        game.stores[0].inventory.append(InventoryBatch(
            modelID: model.id, category: .suv, count: 30,
            averageCost: beforeWholesale, quality: 0.82,
            modelYear: game.year - 3, mileage: 40_000, acquiredTurn: game.turn
        ))
        let afterWholesale = game.vehicleWholesaleValue(
            modelID: model.id, category: .suv, modelYear: game.year - 3,
            mileage: 40_000, quality: 0.82, in: district
        )
        let afterRetail = game.vehicleRetailValue(
            modelID: model.id, category: .suv, modelYear: game.year - 3,
            mileage: 40_000, quality: 0.82, in: district
        )

        XCTAssertEqual(afterWholesale, beforeWholesale)
        XCTAssertEqual(afterRetail, beforeRetail)
        XCTAssertLessThanOrEqual(afterWholesale, afterRetail * 80 / 100)
    }

    func testFaultDetectionUsesOnlyBestAppraisalServiceAbility() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = game.stores[0].id
        game.stores[0].employees = [
            StoreEmployee(name: "仕入", salesSkill: 40, procurementSkill: 80, serviceSkill: 40, monthlySalary: 40, assignment: .procurement),
            StoreEmployee(name: "整備", salesSkill: 40, procurementSkill: 40, serviceSkill: 60, monthlySalary: 40, assignment: .service)
        ]
        XCTAssertEqual(game.faultDetectionPercent(for: storeID), 60)

        game.stores[0].employees.removeAll { $0.assignment == .service }
        XCTAssertEqual(game.faultDetectionPercent(for: storeID), 35)
    }

    func testEmployeesGainExperienceFromTheirAutomaticAssignments() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let salesEmployee = StoreEmployee(name: "自動販売", salesSkill: 90, appraisalSkill: 50, monthlySalary: 45, assignment: .sales)
        let procurementEmployee = StoreEmployee(name: "自動仕入", salesSkill: 60, appraisalSkill: 90, procurementSkill: 90, monthlySalary: 45, assignment: .procurement)
        game.stores[0].employees = [salesEmployee, procurementEmployee]
        game.stores[0].salesControlMode = .employee
        game.stores[0].procurementControlMode = .employee
        _ = game.createProcurementInstruction(
            storeID: game.stores[0].id,
            totalBudget: 20_000,
            minimumGrossProfit: 0,
            categories: Set(VehicleCategory.allCases)
        )

        for _ in 0..<4 {
            game.advanceWeek()
            let salesProgress = game.stores[0].employees.first {
                $0.id == salesEmployee.id
            }?.salesExperience ?? 0
            let procurementProgress = game.stores[0].employees.first {
                $0.id == procurementEmployee.id
            }?.procurementExperience ?? 0
            if salesProgress > 0, procurementProgress > 0 { break }
        }

        let updatedSales = game.stores[0].employees.first(where: { $0.id == salesEmployee.id })!
        let updatedProcurement = game.stores[0].employees.first(where: { $0.id == procurementEmployee.id })!
        XCTAssertGreaterThan(updatedSales.salesExperience, 0)
        XCTAssertGreaterThan(updatedProcurement.procurementExperience, 0)
        XCTAssertGreaterThan(updatedSales.lastWeekPerformance.handled, 0)
        XCTAssertGreaterThan(updatedProcurement.lastWeekPerformance.handled, 0)
    }

    func testSalesSkillEnablesAutomaticAlternativeProposalForUnrelatedInventory() throws {
        let lowSkill = StoreEmployee(name: "新人営業", salesSkill: 20, appraisalSkill: 40, monthlySalary: 30, assignment: .sales)
        let highSkill = StoreEmployee(name: "提案名人", salesSkill: 95, appraisalSkill: 70, procurementSkill: 90, monthlySalary: 60, assignment: .sales)

        func handledCount(exactModel: Bool) throws -> Int {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, plan: .family, simulationSeed: 11)
            let storeID = game.stores[0].id
            let batch = game.stores[0].inventory[0]
            let stocked = Set(game.stores[0].inventory.map(\.category))
            let desiredModel = try XCTUnwrap(VehicleCatalog.available(through: game.turn).first {
                !stocked.contains($0.category) && !$0.isRareClassic
            })
            let lead = BuyerLead(
                id: UUID(), storeID: storeID,
                preference: exactModel ? .exactModel(desiredModel.id) : .category(desiredModel.category),
                budget: 10_000, minimumQuality: 0.4, minimumModelYear: 2000,
                maximumMileage: 500_000, priceSensitivity: 0.5, generatedTurn: game.turn
            )
            // 提案力は能力20で-6pt、99で+9pt。販売8割・仕入2割で評価する。
            XCTAssertEqual(
                game.employeeAlternativeProposalAdjustment(lowSkill, lead: lead, batch: batch),
                -0.06 + 0.15 * (22.0 - 20) / 79, accuracy: 0.0001
            )
            XCTAssertEqual(
                game.employeeAlternativeProposalAdjustment(highSkill, lead: lead, batch: batch),
                -0.06 + 0.15 * (94.0 - 20) / 79, accuracy: 0.0001
            )

            game.stores[0].employees = [highSkill]
            game.stores[0].salesControlMode = .employee
            game.buyerLeads = [lead]
            game.advanceWeek()
            return game.stores[0].employees[0].lastWeekPerformance.handled
        }

        XCTAssertEqual(try handledCount(exactModel: false), 1)
        XCTAssertEqual(try handledCount(exactModel: true), 0, "車名指定の客には別カテゴリを提案しない")
    }

    func testEmployeeAutomationRespectsSalesToggle() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let category = game.stores[0].inventory[0].category
        let employee = StoreEmployee(
            name: "自動化テスト", salesSkill: 95, appraisalSkill: 50,
            procurementSkill: 95, monthlySalary: 40, assignment: .sales
        )
        game.stores[0].employees = [employee]
        game.stores[0].salesControlMode = .owner
        game.buyerLeads = [BuyerLead(id: UUID(), storeID: storeID, preference: .category(category), budget: 10_000, minimumQuality: 0.5, priceSensitivity: 0.5, generatedTurn: game.turn)]

        game.advanceWeek()
        XCTAssertEqual(game.stores[0].employees[0].lastWeekPerformance.handled, 0)

        game.stores[0].salesControlMode = .employee
        game.buyerLeads = (0..<2).map { offset in
            BuyerLead(id: UUID(), storeID: storeID, preference: .category(category), budget: 10_000 + offset, minimumQuality: 0.5, priceSensitivity: 0.5, generatedTurn: game.turn)
        }
        let manuallyHandledLead = game.buyerLeads[0]
        XCTAssertNotNil(game.negotiateManualSale(
            storeID: storeID,
            buyerLeadID: manuallyHandledLead.id,
            inventoryID: game.stores[0].inventory[0].id,
            strategy: .smallDiscount
        ))
        XCTAssertEqual(game.stores[0].manualNegotiationsThisWeek, 1)
        game.advanceWeek()

        XCTAssertEqual(game.stores[0].employees[0].lastWeekPerformance.handled, 1)
    }

    func testAutomaticSalesCommissionUsesOnlyPositiveGrossProfitAndHitsPersonnelCost() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let category = game.stores[0].inventory[0].category
        XCTAssertTrue(game.buyInventory(category: category, count: 4, storeID: storeID))
        let employee = StoreEmployee(
            name: "歩合テスト", salesSkill: 95, appraisalSkill: 50,
            procurementSkill: 95, monthlySalary: 40, commissionRate: 14, assignment: .sales
        )
        game.stores[0].employees = [employee]
        game.stores[0].salesControlMode = .employee
        game.buyerLeads = (0..<8).map { offset in
            BuyerLead(id: UUID(), storeID: storeID, preference: .category(category), budget: 10_000 + offset, minimumQuality: 0.4, priceSensitivity: 0.5, generatedTurn: game.turn)
        }

        game.advanceWeek()

        let performance = game.stores[0].employees[0].lastWeekPerformance
        XCTAssertGreaterThan(performance.successes, 0)
        XCTAssertGreaterThan(performance.commission, 0)
        XCTAssertLessThanOrEqual(performance.commission, max(0, performance.grossProfit) * 14 / 100)
        XCTAssertLessThan(max(0, performance.grossProfit) * 14 / 100 - performance.commission, performance.successes)
        XCTAssertGreaterThanOrEqual(game.finance.personnel, game.weeklyPersonnelCost(for: game.stores[0]) + performance.commission)
    }

    func testNewStoreHasNoReviewsUntilActualVisitorsAreHandledOrLeave() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let visitors = game.stores[0].buyerArrivalsThisWeek + game.stores[0].sellerArrivalsThisWeek

        XCTAssertGreaterThan(visitors, 0)
        XCTAssertEqual(game.stores[0].reviewCount, 0)
        XCTAssertNil(game.stores[0].reviewRating)
        XCTAssertEqual(game.stores[0].reviewRatingText, "未評価")

        game.advanceWeek()

        XCTAssertEqual(game.stores[0].reviewCount, visitors)
        XCTAssertTrue(game.stores[0].customerReviews.allSatisfy { $0.serviceScore == 20 })
    }

    func testPayingTooMuchForCustomerCarRaisesPurchaseReviewDespitePoorEconomics() {
        func purchaseScore(offerPercent: Int) -> (score: Int, attraction: Double) {
            let game = GameEngine()
            game.resetGame()
            startPlayableGame(game)
            game.cash = 100_000
            let item = game.purchaseCases.first!
            _ = game.negotiatePurchaseCase(item.id, offerPercent: offerPercent)
            return (
                game.stores[0].reviewScore(for: .purchaseOffer)!,
                game.stores[0].customerReviewAttraction(for: .seller)
            )
        }

        let highOffer = purchaseScore(offerPercent: 100)
        let lowOffer = purchaseScore(offerPercent: 85)

        XCTAssertGreaterThan(highOffer.score, lowOffer.score + 40)
        XCTAssertGreaterThan(highOffer.attraction, lowOffer.attraction)
    }

    func testHighRetailPriceCreatesLowerPriceReview() {
        func priceScore(priceIndex: Double) -> Int {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: 37)
            game.cash = 100_000
            game.stores[0].priceIndex = priceIndex
            let batch = game.stores[0].inventory.first!
            let lead = BuyerLead(
                id: UUID(), storeID: game.stores[0].id, preference: .category(batch.category),
                budget: 10_000, minimumQuality: 0.4, priceSensitivity: 1, generatedTurn: game.turn
            )
            game.buyerLeads = [lead]
            XCTAssertNotNil(game.negotiateManualSale(
                storeID: game.stores[0].id,
                buyerLeadID: lead.id,
                inventoryID: batch.id,
                strategy: .holdPrice
            ))
            return game.stores[0].reviewScore(for: .salesPrice)!
        }

        XCTAssertGreaterThan(priceScore(priceIndex: 0.88), priceScore(priceIndex: 1.18) + 20)
    }

    func testBuyerReviewsChangeFutureMarketShareBeyondLocation() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = game.stores[0].id
        let baseline = game.marketShare(for: game.stores[0])

        game.stores[0].customerReviews = (0..<10).map { index in
            CustomerReview(
                customerID: UUID(),
                createdTurn: index,
                channel: .buyer,
                salesPriceScore: 95,
                vehicleScore: 95,
                serviceScore: 95,
                overallScore: 95,
                comment: "高評価"
            )
        }
        let positiveShare = game.marketShare(for: game.stores[0])

        game.stores[0].customerReviews = (0..<10).map { index in
            CustomerReview(
                customerID: UUID(),
                createdTurn: index,
                channel: .buyer,
                salesPriceScore: 25,
                vehicleScore: 25,
                serviceScore: 25,
                overallScore: 25,
                comment: "低評価"
            )
        }
        let negativeShare = game.marketShare(for: game.stores[0])

        XCTAssertEqual(game.stores[0].id, storeID)
        XCTAssertGreaterThan(positiveShare, baseline)
        XCTAssertLessThan(negativeShare, baseline)
    }

    func testHighSkillServiceEmployeeIsStillLimitedByTwoWorkshopBays() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        for index in game.stores[0].inventory.indices {
            game.stores[0].inventory[index].quality = 0.50
        }
        let employee = StoreEmployee(
            name: "整備主任", salesSkill: 50, appraisalSkill: 90,
            serviceSkill: 90, monthlySalary: 55, assignment: .service
        )
        game.stores[0].employees = [employee]
        game.stores[0].facilities.insert(.serviceWorkshop)
        game.stores[0].serviceControlMode = .employee
        game.stores[0].automaticServiceTargetQuality = 90

        game.advanceWeek()
        XCTAssertEqual(game.stores[0].inventory.filter {
            $0.workshopProject?.outsourced == false
        }.count, 2)
        game.advanceWeek()

        XCTAssertEqual(game.stores[0].employees[0].lastWeekPerformance.servicesCompleted, 2)
        XCTAssertGreaterThanOrEqual(game.stores[0].inventory.filter { $0.quality > 0.50 }.count, 2)
    }

    func testAssignedServiceTechnicianAndWorkshopQueueOrdinaryService() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let pendingPurchase = game.purchaseCases.first!
        game.stores[0].employees = [StoreEmployee(
            name: "社内整備士", salesSkill: 40, appraisalSkill: 72,
            serviceSkill: 82, monthlySalary: 52, assignment: .service
        )]
        game.stores[0].facilities.insert(.serviceWorkshop)
        game.stores[0].inventory[0].quality = 0.60
        let batch = game.stores[0].inventory[0]
        let preview = try! XCTUnwrap(game.servicePreview(storeID: storeID, inventoryID: batch.id))
        let beforeCash = game.cash

        XCTAssertGreaterThan(preview.cost, 0)
        XCTAssertGreaterThanOrEqual(game.purchaseRepairCost(for: pendingPurchase), 0)
        XCTAssertTrue(game.serviceInventory(storeID: storeID, inventoryID: batch.id))
        XCTAssertEqual(beforeCash - game.cash, preview.cost)
        XCTAssertNotNil(game.stores[0].inventory.first(where: { $0.id == batch.id })?.workshopProject)
        game.advanceWeek()
        XCTAssertNil(game.stores[0].inventory.first(where: { $0.id == batch.id })?.workshopProject)
    }

    func testUnverifiedAssessmentUsesServiceSkillAndNotProcurementSkill() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = game.stores[0].id
        let condition = VehicleConditionProfile(exterior: 76, interior: 78, mechanical: 74)
        let owner = game.vehicleAssessment(
            source: .storePurchase,
            condition: condition,
            fault: .major,
            actualRepairCost: 80,
            storeID: storeID,
            seed: 101
        )
        XCTAssertNil(owner.condition.mechanical)
        game.stores[0].employees = [StoreEmployee(
            name: "仕入名人", salesSkill: 50, procurementSkill: 95,
            serviceSkill: 20,
            monthlySalary: 50, assignment: .procurement
        )]
        let procurementOnly = game.vehicleAssessment(
            source: .storePurchase, condition: condition, fault: .major,
            actualRepairCost: 80, storeID: storeID, seed: 101
        )
        XCTAssertEqual(procurementOnly.confidence, owner.confidence)
        XCTAssertEqual(procurementOnly.condition, owner.condition)

        game.stores[0].employees.append(StoreEmployee(
            name: "査定整備士", salesSkill: 40, procurementSkill: 30,
            serviceSkill: 90,
            monthlySalary: 55, assignment: .service
        ))
        let skilled = game.vehicleAssessment(
            source: .storePurchase, condition: condition, fault: .major,
            actualRepairCost: 80, storeID: storeID, seed: 101
        )
        XCTAssertEqual(skilled.confidence, 90)
        XCTAssertNotNil(skilled.condition.mechanical)
        XCTAssertLessThan(
            skilled.condition.exterior.upperBound - skilled.condition.exterior.lowerBound,
            owner.condition.exterior.upperBound - owner.condition.exterior.lowerBound
        )
        game.stores[0].facilities.insert(.serviceWorkshop)
        XCTAssertEqual(game.appraisalConfidence(for: storeID), 95)
        XCTAssertEqual(game.appraisalConfidence(for: storeID, source: .networkAuction), 90)
    }

    func testVerifiedAssessmentIsExactRegardlessOfEmployeeSkill() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = game.stores[0].id
        game.stores[0].employees = []
        let condition = VehicleConditionProfile(exterior: 61, interior: 73, mechanical: 52)
        for source in [ProcurementSource.auction, .corporateLot] {
            let assessment = game.vehicleAssessment(
                source: source, condition: condition, fault: .major,
                actualRepairCost: 74, storeID: storeID, seed: 5
            )
            XCTAssertTrue(assessment.isVerified)
            XCTAssertEqual(assessment.confidence, 100)
            XCTAssertEqual(assessment.condition.exterior, condition.exterior...condition.exterior)
            XCTAssertEqual(assessment.condition.interior, condition.interior...condition.interior)
            XCTAssertEqual(assessment.condition.mechanical, condition.mechanical...condition.mechanical)
            XCTAssertEqual(assessment.repairCostRange, 74...74)
            XCTAssertEqual(assessment.detectedFault, .major)
        }
    }

    func testRetailRestorationQuoteTargetsEveryConditionAt85() {
        let game = GameEngine(persistenceEnabled: false)
        let condition = VehicleConditionProfile(exterior: 72, interior: 88, mechanical: 61)

        let outsourced = game.restorationQuote(
            category: .compact,
            fault: .minor,
            condition: condition,
            storeID: nil
        )

        XCTAssertEqual(outsourced.targetCondition.exterior, 85)
        XCTAssertEqual(outsourced.targetCondition.interior, 88)
        XCTAssertEqual(outsourced.targetCondition.mechanical, 85)
        XCTAssertGreaterThan(outsourced.baseCost, 0)
        XCTAssertGreaterThan(outsourced.finalCost, outsourced.baseCost)
    }

    func testGeneratedBuyerConditionExpectationsAllowUsedVehiclesAndPreserveNicheRequirements() {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game)

        for _ in 0..<20 {
            for lead in game.buyerLeads {
                XCTAssertGreaterThanOrEqual(lead.minimumQuality, lead.desiredProductKind == .standard ? 0.65 : 0.72)
                XCTAssertLessThanOrEqual(lead.minimumQuality, 0.90)
            }
            game.advanceWeek()
        }
    }

    func testExperiencedUnderpaidEmployeeCanBePoachedByCompetitor() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        // 相場の約22万円を大きく下回る月給なら、引き抜きの確率は上限になる。
        let employee = StoreEmployee(name: "引抜 太郎", salesSkill: 95, appraisalSkill: 95, monthlySalary: 1, tenureWeeks: 12)
        game.stores[0].employees = [employee]
        XCTAssertEqual(game.employeePoachingRisk(employee), 0.12, accuracy: 0.0001)

        let plotID = game.stores[0].plotID
        let nameSeed = employee.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let selectedTurn = (0..<200).first { candidate in
            let seed = (candidate + 1) * 307 + plotID * 41 + nameSeed
            let raw = abs((seed &* 1_664_525 &+ 1_013_904_223) % 10_000)
            return Double(raw) / 10_000.0 < 0.12
        }!
        game.turn = selectedTurn

        game.advanceWeek()

        XCTAssertTrue(game.stores[0].employees.isEmpty)
        XCTAssertTrue(game.lastReport?.notes.contains { $0.contains("引き抜き") && $0.contains(employee.name) } == true)
        XCTAssertTrue(game.cityEvents.contains { $0.kind == .staffPoaching && !$0.isPositive })
    }

    func testStaffSalaryIsFullyRecordedAcrossFourWeeks() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id

        XCTAssertTrue(game.hireStaff(for: storeID))
        let monthlyPersonnel = game.monthlyPersonnelCost(for: game.stores[0])
        var recordedPersonnel = 0

        for _ in 0..<4 {
            game.advanceWeek()
            recordedPersonnel += game.finance.personnel
        }

        XCTAssertEqual(recordedPersonnel, monthlyPersonnel)
    }

    func testStoreCanBeRenovated() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let store = game.stores[0]
        game.cash = 10_000
        let cash = game.cash

        XCTAssertTrue(game.renovateStore(store.id, to: .roadside))
        XCTAssertEqual(game.stores[0].type, .standard)
        XCTAssertEqual(game.stores[0].pendingType, .roadside)
        XCTAssertEqual(game.stores[0].renovationMonthsRemaining, 2)
        XCTAssertLessThan(game.cash, cash)

        game.advanceWeek()
        XCTAssertEqual(game.stores[0].type, .standard)
        XCTAssertEqual(game.stores[0].renovationMonthsRemaining, 1)
        game.advanceWeek()
        XCTAssertEqual(game.stores[0].type, .roadside)
        XCTAssertNil(game.stores[0].pendingType)
    }

    func testRenovationChargesTheQuotedCostAndMonthlyIncrease() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let store = game.stores[0]
        let quote = try XCTUnwrap(game.renovationQuote(for: store.id, to: .roadside))
        XCTAssertNil(quote.obstacle)
        XCTAssertFalse(quote.addedPlots.isEmpty)

        game.cash = quote.cost - 1
        XCTAssertFalse(game.renovateStore(store.id, to: .roadside))
        game.cash = quote.cost
        XCTAssertTrue(game.renovateStore(store.id, to: .roadside))
        XCTAssertEqual(game.cash, 0)
        XCTAssertEqual(Set(game.stores[0].plotIDs), Set(quote.footprint.map(\.id)))
        XCTAssertEqual(game.renovationQuote(for: store.id, to: .roadside)?.obstacle, .underConstruction)
    }

    func testLargerDisplayedStockAttractsLocalAndDistantCustomers() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let district = game.plot(id: game.stores[0].plotID)!.district
        let distant = DistrictKind.allCases.first { $0 != district }!
        func stock(_ count: Int) -> Store {
            game.stores[0].inventory = [InventoryBatch(modelID: "", category: .compact, count: count, modelYear: 2023, mileage: 30_000, acquiredTurn: 0)]
            return game.stores[0]
        }

        let small = game.marketShare(for: stock(10))
        XCTAssertEqual(game.assortmentDraw(for: game.stores[0])?.localLift ?? -1, 0, accuracy: 0.0001)
        XCTAssertEqual(game.visitShare(for: game.stores[0], in: distant), 0)
        let medium = game.marketShare(for: stock(35))
        let large = game.marketShare(for: stock(60))
        XCTAssertGreaterThan(medium, small)
        XCTAssertGreaterThan(large, medium)
        XCTAssertLessThan(large - medium, medium - small)
        XCTAssertGreaterThan(game.visitShare(for: game.stores[0], in: distant), 0)
        XCTAssertGreaterThan(try XCTUnwrap(game.assortmentDraw(for: game.stores[0])).wideAreaVisitors, 0)
    }

    func testTransferKeepsVehicleConditionAndHiddenFault() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let source = game.stores[0].id
        let plot = try XCTUnwrap(game.plots.first {
            if case .available = $0.occupant { return $0.district == .highway && $0.development == nil }
            return false
        })
        XCTAssertTrue(game.buildStore(on: plot, type: .small, mode: .lease, loanAmount: 0))
        let destination = try XCTUnwrap(game.store(at: plot.id)).id
        let condition = VehicleConditionProfile(exterior: 82, interior: 74, mechanical: 41)
        let vehicle = InventoryBatch(
            modelID: "", category: .compact, count: 1, modelYear: 2019, mileage: 88_000, acquiredTurn: 0,
            condition: condition, fault: .major, faultRevealed: false
        )
        game.stores[0].inventory = [vehicle]

        XCTAssertTrue(game.transferInventory(inventoryID: vehicle.id, from: source, to: destination))
        let moved = try XCTUnwrap(game.stores.first { $0.id == destination }?.inventory.first)
        XCTAssertEqual(moved.condition, condition)
        XCTAssertEqual(moved.fault, .major)
        XCTAssertFalse(moved.faultRevealed)
        XCTAssertTrue(game.stores[0].inventory.isEmpty)
    }

    func testMapBuildingStateFollowsBuildRenovationAndClosure() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let plot = game.plots.first(where: {
            if case .available = $0.occupant {
                return $0.district == .highway && $0.development == nil
            }
            return false
        })!

        XCTAssertTrue(game.buildStore(
            on: plot,
            type: .small,
            mode: .lease,
            marketPolicy: StoreMarketPolicy(priorityCategories: [.kei, .compact]),
            facilities: [],
            loanAmount: 100_000
        ))
        let newStore = game.store(at: plot.id)!
        XCTAssertEqual(newStore.type, .small)
        XCTAssertEqual(newStore.openingMonthsRemaining, 1)
        XCTAssertEqual(
            game.plot(id: newStore.plotID)?.currentUse,
            .construction(storeID: newStore.id, targetAssetID: .playerSmallDealer)
        )
        XCTAssertEqual(game.gridOccupancyIssues, [])

        game.advanceWeek()
        XCTAssertNil(game.store(at: plot.id)?.openingMonthsRemaining)
        XCTAssertEqual(
            game.plot(id: newStore.plotID)?.currentUse,
            .playerFacility(storeID: newStore.id, assetID: .playerSmallDealer)
        )

        XCTAssertTrue(game.renovateStore(newStore.id, to: .roadside))
        XCTAssertEqual(game.gridOccupancyIssues, [])
        XCTAssertEqual(game.store(at: plot.id)?.type, .small)
        XCTAssertEqual(game.store(at: plot.id)?.pendingType, .roadside)
        XCTAssertEqual(
            game.plot(id: newStore.plotID)?.currentUse,
            .construction(storeID: newStore.id, targetAssetID: .playerLargeDealer)
        )
        game.advanceWeek()
        game.advanceWeek()
        XCTAssertEqual(game.store(at: plot.id)?.type, .roadside)
        let renovatedStore = game.store(at: plot.id)!
        XCTAssertEqual(
            game.plot(id: renovatedStore.plotID)?.currentUse,
            .playerFacility(storeID: renovatedStore.id, assetID: .playerLargeDealer)
        )
        for plotID in renovatedStore.plotIDs where plotID != renovatedStore.plotID {
            XCTAssertEqual(
                game.plot(id: plotID)?.currentUse,
                .displayParking(storeID: renovatedStore.id)
            )
        }

        game.closeStore(newStore.id)
        XCTAssertNil(game.store(at: plot.id))
        XCTAssertEqual(game.gridOccupancyIssues, [])
        for plotID in renovatedStore.plotIDs {
            XCTAssertEqual(game.plot(id: plotID)?.currentUse, .vacant)
        }
        if case .available = game.plot(id: plot.id)?.occupant {
            // The dynamic map layer now has no building to draw on this lot.
        } else {
            XCTFail("Closed store plot should become available")
        }
    }

    func testConstructionParcelUsePersistsAcrossReload() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let plot = game.plots.first(where: {
            game.footprintPlots(startingAt: $0, type: .small).count == 1
        })!

        XCTAssertTrue(game.buildStore(
            on: plot,
            type: .small,
            mode: .lease,
            marketPolicy: StoreMarketPolicy(),
            loanAmount: 100_000
        ))
        let store = game.store(at: plot.id)!

        let reloaded = GameEngine()
        reloaded.loadGame()
        XCTAssertEqual(
            reloaded.plot(id: plot.id)?.currentUse,
            .construction(storeID: store.id, targetAssetID: .playerSmallDealer)
        )
        reloaded.resetGame()
    }

    func testStoreTypesUseCatalogDistrictRestrictions() {
        let game = GameEngine()
        game.resetGame()

        let downtown = game.plots.first {
            $0.district == .downtown && game.footprintPlots(startingAt: $0, type: .small).count == 1
        }!
        XCTAssertEqual(game.footprintPlots(startingAt: downtown, type: .small).count, 1)
        XCTAssertTrue(game.footprintPlots(startingAt: downtown, type: .roadside).isEmpty)

        let highway = game.plots.first {
            $0.district == .highway
                && game.footprintPlots(startingAt: $0, type: .roadside).count == StoreType.roadside.requiredGridCells
        }!
        XCTAssertEqual(
            game.footprintPlots(startingAt: highway, type: .roadside).count,
            StoreType.roadside.requiredGridCells
        )
    }

    func testAcquisitionModeRejectsUnavailableLandBeforeBuild() {
        let game = GameEngine()
        game.resetGame()
        let candidate = game.plots.first {
            if case .available = $0.occupant { return $0.development == nil }
            return false
        }!
        let index = game.plots.firstIndex(where: { $0.id == candidate.id })!
        game.plots[index].isForSale = false
        game.plots[index].isForLease = true

        XCTAssertTrue(game.footprintPlots(startingAt: candidate, type: .small, mode: .purchase).isEmpty)
        XCTAssertEqual(game.footprintPlots(startingAt: candidate, type: .small, mode: .lease).map(\.id), [candidate.id])
    }

    func testGridOccupancyValidatorDetectsRuntimePlotMismatch() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        XCTAssertEqual(game.gridOccupancyIssues, [])

        let store = game.stores[0]
        let plotIndex = game.plots.firstIndex(where: { $0.id == store.plotID })!
        game.plots[plotIndex].occupant = .available

        XCTAssertTrue(game.gridOccupancyIssues.contains(.occupantMismatch(store.id, store.plotID)))
    }

    func testNationalExpansionCreatesRegionalNetwork() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.companyValue = 100_000
        game.cash = 100_000

        XCTAssertEqual(game.nationalCities.count, 6)
        XCTAssertTrue(game.establishRegionalOffice(in: "shinonome"))
        XCTAssertTrue(game.openFranchise(in: "shinonome"))
        XCTAssertTrue(game.acquireLocalDealer(in: "shinonome"))
        XCTAssertTrue(game.runNationalCampaign())

        let operation = game.regionalOperation(for: "shinonome")
        XCTAssertEqual(operation?.networkStores, 2)
        XCTAssertGreaterThan(game.nationalBrandStrength, 0.48)
    }

    func testUnansweredPriceWarLowersCloseChanceAndCounterSaleTradesMarginForRecovery() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 10_000
        let store = game.stores[0]
        let inventory = store.inventory[0]
        let district = game.plot(id: store.plotID)!.district
        let lead = BuyerLead(
            id: UUID(), storeID: store.id, preference: .category(inventory.category),
            budget: 10_000, minimumQuality: 0.4,
            priceSensitivity: 1.0, generatedTurn: game.turn
        )
        game.buyerLeads = [lead]
        let baselineQuote = game.manualSaleQuote(storeID: store.id, inventoryID: inventory.id)!
        let baseline = game.saleNegotiationPreview(storeID: store.id, buyerLeadID: lead.id, inventoryID: inventory.id, strategy: .holdPrice)!
        let challenge = PriceWarChallenge(
            competitorID: game.competitors[0].id, district: district,
            startedTurn: game.turn, expiresTurn: game.turn + 4, intensity: 1.0
        )
        game.priceWarChallenges = [challenge]

        let unanswered = game.saleNegotiationPreview(storeID: store.id, buyerLeadID: lead.id, inventoryID: inventory.id, strategy: .holdPrice)!
        XCTAssertLessThan(unanswered.closeChance, baseline.closeChance)
        XCTAssertEqual(game.manualSaleQuote(storeID: store.id, inventoryID: inventory.id)?.price, baselineQuote.price)

        XCTAssertTrue(game.respondToPriceWar(challenge.id, with: .counterSale))
        let countered = game.saleNegotiationPreview(storeID: store.id, buyerLeadID: lead.id, inventoryID: inventory.id, strategy: .holdPrice)!
        XCTAssertGreaterThan(countered.closeChance, unanswered.closeChance)
        XCTAssertLessThan(game.manualSaleQuote(storeID: store.id, inventoryID: inventory.id)!.price, baselineQuote.price)
        XCTAssertEqual(game.priceWarChallenges[0].response, .counterSale)
    }

    func testBrandDefensePreservesPriceAndRaisesStoreReputation() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 10_000
        let store = game.stores[0]
        let inventory = store.inventory[0]
        let district = game.plot(id: store.plotID)!.district
        let priceBefore = game.manualSaleQuote(storeID: store.id, inventoryID: inventory.id)!.price
        let reputationBefore = store.reputation
        let challenge = PriceWarChallenge(
            competitorID: game.competitors[0].id, district: district,
            startedTurn: game.turn, expiresTurn: game.turn + 4, intensity: 1.0
        )
        game.priceWarChallenges = [challenge]

        XCTAssertTrue(game.respondToPriceWar(challenge.id, with: .brandDefense))

        XCTAssertEqual(game.manualSaleQuote(storeID: store.id, inventoryID: inventory.id)?.price, priceBefore)
        XCTAssertEqual(game.stores[0].reputation, reputationBefore + 0.04, accuracy: 0.0001)
        XCTAssertEqual(game.priceWarChallenges[0].response, .brandDefense)
    }

    func testPlayerCanPoachSkilledEmployeeFromCompetitor() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 10_000
        let storeID = game.stores[0].id
        let offer = game.rivalTalentOffers[0]
        let strengthBefore = game.competitors.first(where: { $0.id == offer.competitorID })!.strength
        let cashBefore = game.cash

        XCTAssertTrue(game.poachRivalTalent(offer.employee.id, from: offer.competitorID, to: storeID))

        XCTAssertEqual(game.cash, cashBefore - offer.signingCost)
        XCTAssertEqual(game.stores[0].employees.first?.name, offer.employee.name)
        XCTAssertEqual(game.stores[0].employees.first?.monthlySalary, offer.employee.monthlySalary + 5)
        XCTAssertLessThan(game.competitors.first(where: { $0.id == offer.competitorID })!.strength, strengthBefore)
        XCTAssertTrue(game.cityEvents.contains { $0.kind == .staffPoaching && $0.isPositive })
    }

    func testWeakCompetitorStoreCanBeAcquiredWithInventoryAndCustomers() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.competitors[0].strength = 0.90
        let offer = game.competitorAcquisitionOffers.first(where: { $0.competitorID == game.competitors[0].id })!
        let rivalPlotsBefore = game.competitors[0].plotIDs.count

        XCTAssertTrue(game.acquireCompetitorStore(competitorID: offer.competitorID, plotID: offer.plotID))

        XCTAssertEqual(game.stores.count, 2)
        XCTAssertEqual(game.stores.last?.inventoryCount, 3)
        XCTAssertEqual(game.competitors[0].plotIDs.count, rivalPlotsBefore - 1)
        XCTAssertTrue(game.stores.last?.plotIDs.contains(offer.plotID) == true)
        if case .player(let storeID) = game.plot(id: offer.plotID)?.occupant {
            XCTAssertEqual(storeID, game.stores.last?.id)
        } else {
            XCTFail("Acquired competitor plot should belong to the new player store")
        }
        XCTAssertTrue(game.cityEvents.contains { $0.kind == .competitorAcquisition && $0.plotID == offer.plotID })
    }

    func testCompetitorStartsActionablePriceWarInSharedDistrict() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeDistrict = game.plot(id: game.stores[0].plotID)!.district
        XCTAssertTrue(game.competitors.contains { competitor in
            competitor.plotIDs.contains { game.plot(id: $0)?.district == storeDistrict }
        })
        game.turn = 24

        game.advanceWeek()

        XCTAssertEqual(game.turn, 25)
        XCTAssertTrue(game.activePriceWars.contains { $0.district == storeDistrict && $0.response == nil })
        XCTAssertTrue(game.cityEvents.contains { $0.kind == .priceWar && !$0.isPositive })
    }

    func testWeeklyResultsAccumulateCareerStatistics() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let reportYear = game.year
        game.stores[0].pendingManualSales = 3
        game.stores[0].pendingManualRevenue = 600
        game.stores[0].pendingManualCOGS = 300

        game.advanceWeek()

        XCTAssertEqual(game.careerStatistics.totalSales, 3)
        XCTAssertEqual(game.careerStatistics.totalRevenue, game.lastReport?.revenue)
        XCTAssertEqual(game.careerStatistics.totalOperatingProfit, game.lastReport?.operatingProfit)
        XCTAssertEqual(game.careerStatistics.bestWeeklySales, 3)
        XCTAssertEqual(game.careerStatistics.salesByYear[reportYear], 3)
    }

    func testSalesFoundationMilestonePaysRewardAndCreatesNews() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.careerStatistics.totalSales = 24
        game.careerStatistics.salesByYear[game.year] = 24
        game.stores[0].pendingManualSales = 1
        let cashBefore = game.cash
        game.cashAtLastClose = cashBefore

        game.advanceWeek()

        XCTAssertTrue(game.careerStatistics.completedMilestones.contains(.salesFoundation))
        XCTAssertEqual(game.lastReport?.cashChange, game.cash - cashBefore)
        XCTAssertTrue(game.lastReport?.notes.contains { $0.contains("累計販売25台") && $0.contains("報奨金250万円") } == true)
        XCTAssertTrue(game.cityEvents.contains { $0.kind == .milestone && $0.title.contains("累計販売25台") })
    }

    func testAnnualSalesMilestoneRaisesBorrowingLimit() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.careerStatistics.completedMilestones.insert(.salesFoundation)
        game.careerStatistics.totalSales = 99
        game.careerStatistics.salesByYear[game.year] = 99
        game.stores[0].pendingManualSales = 1

        game.advanceWeek()

        XCTAssertTrue(game.careerStatistics.completedMilestones.contains(.annualSales100))
        XCTAssertEqual(game.milestoneCreditBonus, 10_000)

        // 融資枠は週ごとの信用環境でも動くため、同じ週の実績あり・なしを比べる。
        game.debt = 0
        XCTAssertEqual(game.creditRating, "A")
        let limitWithMilestone = game.borrowingLimit
        game.careerStatistics.completedMilestones.remove(.annualSales100)
        XCTAssertEqual(game.creditRating, "A")
        let creditMultiplier = 0.65 + (game.economicState.creditAvailabilityIndex - 0.55) / 0.70 * 0.50
        XCTAssertEqual(
            Double(limitWithMilestone - game.borrowingLimit),
            10_000 * creditMultiplier,
            accuracy: 1
        )
    }

    func testNationalExpansionQuestUsesExplicitCompanyValueTarget() {
        let game = GameEngine()
        game.resetGame()
        game.companyValue = 44_999
        XCTAssertFalse(game.canExpandNationally)

        game.companyValue = 45_000
        XCTAssertTrue(game.canExpandNationally)
        XCTAssertEqual(game.milestoneStatuses.first(where: { $0.id == .nationalExpansion })?.progress, 1)
    }

    func testEndingEvaluationCombinesAssetsReputationCustomersSpecialtyAndSales() {
        let game = GameEngine()
        game.resetGame()
        XCTAssertEqual(game.endingEvaluation.rank, .d)

        startPlayableGame(game)
        game.companyValue = 100_000
        game.stores[0].reputation = 1.25
        game.careerStatistics.totalSales = 500

        XCTAssertEqual(game.endingEvaluation.assetScore, 45)
        XCTAssertEqual(game.endingEvaluation.reputationScore, 10)
        XCTAssertEqual(game.endingEvaluation.customerScore, 0)
        XCTAssertEqual(game.endingEvaluation.specialtyScore, 0)
        XCTAssertEqual(game.endingEvaluation.salesScore, 25)
        XCTAssertEqual(game.endingEvaluation.totalScore, 80)
        XCTAssertEqual(game.endingEvaluation.rank, .a)

        // 固定客は200組で満点。全国の認知度は点に入らない。
        game.nationalBrandStrength = 1.45
        game.stores[0].customers = (0..<200).map { index in
            ServiceCustomer(
                modelID: "hinode-familia", category: .minivan, modelYear: 2023, mileage: 30_000, quality: 0.8,
                soldTurn: 0, inspectionTurn: 96 + index
            )
        }
        XCTAssertEqual(game.endingEvaluation.customerScore, 10)
        XCTAssertEqual(game.endingEvaluation.totalScore, 90)
        XCTAssertEqual(game.endingEvaluation.rank, .s)
    }

    func testIntercityShipmentArrivesAtRegionalOffice() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.companyValue = 100_000
        game.cash = 100_000
        XCTAssertTrue(game.establishRegionalOffice(in: "shinonome"))
        let store = game.stores[0]
        let category = store.inventory[0].category
        let before = store.inventoryCount

        XCTAssertTrue(game.shipInventoryToRegion(cityID: "shinonome", from: store.id, category: category, count: 1))
        XCTAssertEqual(game.stores[0].inventoryCount, before - 1)
        XCTAssertEqual(game.intercityShipments.count, 1)

        game.advanceWeek()

        XCTAssertTrue(game.intercityShipments.isEmpty)
        XCTAssertEqual(game.regionalOperation(for: "shinonome")?.inventoryCount, 1)
    }

    func testWeekAdvancesCalendarMonthAfterFourTurns() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        XCTAssertEqual(game.year, 2026)
        XCTAssertEqual(game.month, 1)
        XCTAssertEqual(game.weekOfMonth, 1)

        for _ in 0..<3 { game.advanceWeek() }
        XCTAssertEqual(game.month, 1)
        XCTAssertEqual(game.weekOfMonth, 4)

        game.advanceWeek()
        XCTAssertEqual(game.month, 2)
        XCTAssertEqual(game.weekOfMonth, 1)
    }

    func testEmployeeOperationDoesNotBlockOwnerManualSales() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        let store = game.stores[0]
        let category = store.inventory[0].category
        let inventoryBefore = store.inventoryCount
        let preview = game.saleNegotiationPreview(storeID: store.id, category: category, strategy: .smallDiscount)
        XCTAssertNotNil(preview)
        XCTAssertLessThan(preview?.closeChance ?? 1, 1)
        let result = game.negotiateManualSale(storeID: store.id, category: category, strategy: .smallDiscount)
        XCTAssertNotNil(result)
        XCTAssertEqual(game.stores[0].manualNegotiationsThisWeek, 1)
        XCTAssertEqual(game.stores[0].inventoryCount, result?.succeeded == true ? inventoryBefore - 1 : inventoryBefore)

        var employeeOperatedStore = game.stores[0]
        employeeOperatedStore.salesControlMode = .employee
        game.updateStore(employeeOperatedStore)
        XCTAssertTrue(game.canSellManually(storeID: store.id))
    }

    func testDiscountImprovesButNeverGuaranteesCustomerPurchase() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        let store = game.stores[0]
        let category = store.inventory[0].category

        let hold = game.saleNegotiationPreview(storeID: store.id, category: category, strategy: .holdPrice)
        let discount = game.saleNegotiationPreview(storeID: store.id, category: category, strategy: .closeDeal)
        XCTAssertNotNil(hold)
        XCTAssertNotNil(discount)
        XCTAssertGreaterThan(discount?.closeChance ?? 0, hold?.closeChance ?? 1)
        XCTAssertLessThan(discount?.closeChance ?? 1, 1)
        XCTAssertLessThan(discount?.price ?? 0, hold?.price ?? 0)
    }

    func testBulkPurchaseCreatesSeparateVehicleRecords() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        let store = game.stores[0]
        let existingIDs = Set(store.inventory.map(\.id))

        XCTAssertTrue(game.buyInventory(category: .kei, count: 3, storeID: store.id))

        let added = game.stores[0].inventory.filter { !existingIDs.contains($0.id) }
        XCTAssertEqual(added.count, 3)
        XCTAssertEqual(Set(added.map(\.id)).count, 3)
        XCTAssertTrue(added.allSatisfy { $0.count == 1 })
    }

    func testOneRetailNegotiationCanSellAtMostOneSpecificVehicle() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        let store = game.stores[0]
        let target = store.inventory[0]
        let otherIDs = Set(store.inventory.dropFirst().map(\.id))
        let before = store.inventoryCount

        let result = game.negotiateManualSale(storeID: store.id, inventoryID: target.id, strategy: .closeDeal)

        XCTAssertNotNil(result)
        XCTAssertEqual(game.stores[0].inventoryCount, before - (result?.succeeded == true ? 1 : 0))
        XCTAssertTrue(otherIDs.isSubset(of: Set(game.stores[0].inventory.map(\.id))))
        if result?.succeeded == true {
            XCTAssertFalse(game.stores[0].inventory.contains { $0.id == target.id })
        }
    }

    func testEveryDistrictHasCompetitionAndNewStoreDividesFixedDemand() {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, plan: .discount, simulationSeed: 23)
        for kind in DistrictKind.allCases {
            XCTAssertTrue(game.competitors.contains { competitor in
                competitor.plotIDs.contains { game.plot(id: $0)?.district == kind }
            })
        }

        game.cash = 100_000
        let originalStore = game.stores[0]
        let district = game.plot(id: originalStore.plotID)!.district
        let originalShare = game.marketShare(for: originalStore)
        let buyerPool = game.weeklyBuyerPool(in: district)
        let secondPlot = game.plots.first { plot in
            guard plot.district == district, plot.development == nil else { return false }
            if case .available = plot.occupant { return true }
            return false
        }!
        XCTAssertTrue(game.buildStore(on: secondPlot, type: .small, mode: .lease, marketPolicy: StoreMarketPolicy(priorityCategories: [.kei, .compact]), loanAmount: 0))
        XCTAssertEqual(game.store(at: secondPlot.id)?.inventoryCount, 0)

        XCTAssertEqual(game.weeklyBuyerPool(in: district), buyerPool)
        game.advanceWeek()
        XCTAssertLessThan(game.marketShare(for: game.stores[0]), originalShare)

        // 客の一部は比較だけで終える。新しい店は、既存店・競合・来店しない客から同じ割合で客を分け合う。
        func shares() -> (original: Double, rivals: Double, deferred: Double) {
            let players = game.stores
                .filter { game.plot(id: $0.plotID)?.district == district }
                .reduce(0.0) { $0 + game.marketShare(for: $1) }
            let rivals = game.competitors.reduce(0.0) { $0 + game.competitorMarketShare($1, in: district) }
            return (game.marketShare(for: game.stores[0]), rivals, 1 - players - rivals)
        }
        let newStore = game.stores[1]
        let newStoreShare = game.marketShare(for: newStore)
        let withNewStore = shares()
        game.stores.remove(at: 1)
        let withoutNewStore = shares()
        game.stores.insert(newStore, at: 1)
        XCTAssertGreaterThan(newStoreShare, 0)
        XCTAssertGreaterThan(withNewStore.deferred, 0)
        XCTAssertEqual(withNewStore.original, withoutNewStore.original * (1 - newStoreShare), accuracy: 0.0001)
        XCTAssertEqual(withNewStore.rivals, withoutNewStore.rivals * (1 - newStoreShare), accuracy: 0.0001)
        XCTAssertEqual(withNewStore.deferred, withoutNewStore.deferred * (1 - newStoreShare), accuracy: 0.0001)

        for store in game.stores where game.plot(id: store.plotID)?.district == district {
            let candidate = game.employeeCandidates(for: store.id).first!
            XCTAssertTrue(game.hireEmployee(candidate.id, for: store.id))
            XCTAssertTrue(game.assignEmployee(candidate.id, at: store.id, to: .sales))
            var employeeOperatedStore = game.stores.first(where: { $0.id == store.id })!
            employeeOperatedStore.salesControlMode = .employee
            game.updateStore(employeeOperatedStore)
        }
        let availableBuyers = game.weeklyBuyerPool(in: district)
        game.advanceWeek()
        let districtSales = game.stores
            .filter { game.plot(id: $0.plotID)?.district == district }
            .reduce(0) { $0 + $1.lastSales }
        XCTAssertLessThanOrEqual(districtSales, availableBuyers)
    }

    func testOwnerSharesWeeklyEffortBetweenSalesAndProcurementWithoutStaff() throws {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, plan: .discount, simulationSeed: 29)
        game.cash = 100_000
        let storeID = game.stores[0].id
        XCTAssertEqual(game.stores[0].staff, 0)
        XCTAssertEqual(game.ownerWeeklyWorkCapacity, 16)
        XCTAssertEqual(game.weeklyOpportunityCapacity(storeID: storeID), 8)

        var remaining = game.ownerRemainingWorkEffort
        func assertRemaining(line: UInt = #line) {
            XCTAssertEqual(game.ownerRemainingWorkEffort, remaining, line: line)
            XCTAssertEqual(game.remainingWeeklyProcurementOpportunities(storeID: storeID), remaining, line: line)
            XCTAssertEqual(game.remainingWeeklySalesOpportunities(storeID: storeID), remaining / 2, line: line)
        }
        XCTAssertEqual(remaining, 14, "開店時の仕入れ2回で工数を2使っている")
        assertRemaining()

        XCTAssertTrue(game.buyInventory(category: .kei, count: 6, storeID: storeID))
        remaining -= 1
        assertRemaining()

        let purchaseCase = try XCTUnwrap(game.purchaseCases.first)
        switch game.negotiatePurchaseCase(purchaseCase.id, offerPercent: 100) {
        case .unavailable: XCTFail("The first purchase negotiation should use the owner's effort")
        case .purchased, .rejected: break
        }
        remaining -= game.transactionWorkEffort(for: purchaseCase.category)
        assertRemaining()
        XCTAssertEqual(game.stores[0].purchaseNegotiationsThisWeek, 2)

        let kei = try XCTUnwrap(game.stores[0].inventory.first { $0.category == .kei })
        game.stores[0].inventory = (0..<20).map { _ in
            InventoryBatch(
                modelID: kei.modelID, category: .kei, count: 1, averageCost: kei.averageCost,
                quality: 0.75, modelYear: kei.modelYear, mileage: kei.mileage, acquiredTurn: game.turn
            )
        }
        game.buyerLeads = (0..<20).map { _ in
            BuyerLead(
                id: UUID(), storeID: storeID, preference: .category(.kei),
                budget: 10_000, minimumQuality: 0.5,
                priceSensitivity: 1, generatedTurn: game.turn
            )
        }
        func negotiateNext() throws -> SaleNegotiationResult? {
            game.negotiateManualSale(
                storeID: storeID,
                buyerLeadID: try XCTUnwrap(game.buyerLeads.first).id,
                inventoryID: try XCTUnwrap(game.stores[0].inventory.first).id,
                strategy: .smallDiscount
            )
        }
        let expectedSalesTalks = remaining
        while remaining > 0 {
            XCTAssertNotNil(try negotiateNext())
            remaining -= 1
            assertRemaining()
        }

        XCTAssertEqual(game.stores[0].manualNegotiationsThisWeek, expectedSalesTalks)
        XCTAssertEqual(game.stores[0].purchaseNegotiationsThisWeek, 2)
        XCTAssertNil(try negotiateNext())
        XCTAssertFalse(game.buyInventory(category: .kei, count: 1, storeID: storeID), "商談で使い切った工数は仕入れにも残らない")

        game.advanceWeek()
        XCTAssertEqual(game.ownerRemainingWorkEffort, 16)
    }

    func testManualAuctionBidConsumesProcurementCapacityOnlyOnFirstBid() throws {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 141)
        startPlayableGame(game, simulationSeed: 141)
        let storeID = try XCTUnwrap(game.stores.first?.id)
        game.stores[0].inventory = []

        var remaining = game.remainingWeeklyProcurementOpportunities(storeID: storeID)
        XCTAssertEqual(remaining, 14, "開店時の仕入れ2回で工数を2使っている")
        var bids: [AuctionListing] = []
        for listing in game.auctionListings where remaining > 0 {
            let effort = game.transactionWorkEffort(for: listing.category)
            let accepted = game.reserveBid(listingID: listing.id, storeID: storeID, maxPrice: listing.reservePrice)
            XCTAssertEqual(accepted, effort <= remaining)
            if accepted {
                bids.append(listing)
                remaining -= effort
            }
            XCTAssertEqual(game.remainingWeeklyProcurementOpportunities(storeID: storeID), remaining)
            XCTAssertEqual(game.remainingWeeklySalesOpportunities(storeID: storeID), remaining / 2)
        }
        XCTAssertEqual(remaining, 0)
        XCTAssertEqual(Set(bids.map { game.transactionWorkEffort(for: $0.category) }), [1, 2])

        let first = try XCTUnwrap(bids.first)
        XCTAssertTrue(game.reserveBid(
            listingID: first.id,
            storeID: storeID,
            maxPrice: first.reservePrice + game.auctionBidStep(for: first)
        ))
        XCTAssertEqual(game.stores[0].purchaseNegotiationsThisWeek, bids.count)
        let unbid = try XCTUnwrap(game.auctionListings.first { listing in !bids.contains { $0.id == listing.id } })
        XCTAssertFalse(game.reserveBid(
            listingID: unbid.id,
            storeID: storeID,
            maxPrice: unbid.reservePrice
        ))

        game.cancelBid(listingID: first.id)
        XCTAssertEqual(game.remainingWeeklyProcurementOpportunities(storeID: storeID), 0)
        game.advanceWeek()
        XCTAssertEqual(game.remainingWeeklyProcurementOpportunities(storeID: storeID), 16)
        XCTAssertEqual(game.remainingWeeklySalesOpportunities(storeID: storeID), 8)
    }

    func testThreeWorkersCannotCreateCustomersWhenOnlyOneArrives() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        let storeID = game.stores[0].id
        for _ in 0..<3 { XCTAssertTrue(game.hireStaff(for: storeID)) }
        game.buyerLeads = [
            BuyerLead(
                id: UUID(), storeID: storeID,
                preference: .category(game.stores[0].inventory[0].category),
                budget: 300, minimumQuality: 0.5,
                priceSensitivity: 1, generatedTurn: game.turn
            )
        ]

        let effortBefore = game.ownerRemainingWorkEffort
        let lead = game.buyerLeads[0]
        let inventory = game.stores[0].inventory[0]
        XCTAssertNotNil(game.negotiateManualSale(
            storeID: storeID,
            buyerLeadID: lead.id,
            inventoryID: inventory.id,
            strategy: .smallDiscount
        ))
        XCTAssertEqual(game.weeklyOpportunityCapacity(storeID: storeID), 8)
        let effortAfter = effortBefore - game.salesWorkEffort(for: inventory.category)
        XCTAssertEqual(game.ownerRemainingWorkEffort, effortAfter)
        XCTAssertEqual(game.remainingWeeklyOpportunities(storeID: storeID), effortAfter / 2)
        XCTAssertFalse(game.canSellManually(storeID: storeID))
    }

    func testAutomaticSalesNeverExceedAvailableInventory() {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 41)
        startPlayableGame(game, plan: .discount, simulationSeed: 41)
        let storeID = game.stores[0].id
        let original = game.stores[0].inventory[0]
        game.stores[0].inventory = [InventoryBatch(
            modelID: original.modelID,
            category: original.category,
            count: 2,
            averageCost: original.averageCost,
            quality: original.quality,
            modelYear: original.modelYear,
            mileage: original.mileage,
            acquiredTurn: original.acquiredTurn
        )]
        game.stores[0].employees = [StoreEmployee(
            name: "在庫整合テスト",
            salesSkill: 99,
            procurementSkill: 40,
            serviceSkill: 30,
            monthlySalary: 60,
            assignment: .sales
        )]
        game.stores[0].salesControlMode = .employee
        game.buyerLeads = (0..<12).map { _ in
            BuyerLead(
                id: UUID(), storeID: storeID,
                preference: .category(original.category),
                budget: 100_000, minimumQuality: 0.1,
                minimumModelYear: 1990, maximumMileage: 1_000_000,
                priceSensitivity: 0, generatedTurn: game.turn
            )
        }

        game.advanceWeek()

        XCTAssertLessThanOrEqual(game.stores[0].lastSales, 2)
        XCTAssertEqual(game.stores[0].inventoryCount, 2 - game.stores[0].lastSales)
    }

    func testAdvertisingAndReputationRaiseShareWithoutCreatingRegionalDemand() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        var store = game.stores[0]
        let district = game.plot(id: store.plotID)!.district
        let regionalDemand = game.weeklyBuyerPool(in: district)
        let originalShare = game.marketShare(for: store)

        store.advertising = 500
        store.reputation = 1.1
        game.updateStore(store)

        XCTAssertGreaterThan(game.marketShare(for: game.stores[0]), originalShare)
        XCTAssertEqual(game.weeklyBuyerPool(in: district), regionalDemand)
    }

    func testNormalWeeksCanProduceZeroOrOneVisitorAtAStore() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .business)
        var observedQuietWeek = false

        for _ in 0..<40 {
            game.advanceWeek()
            let store = game.stores[0]
            if store.buyerArrivalsThisWeek + store.sellerArrivalsThisWeek <= 1 {
                observedQuietWeek = true
                break
            }
        }

        XCTAssertTrue(observedQuietWeek)
    }

    func testStoreTrafficLevelVisuallyTracksWeeklyVisitors() {
        XCTAssertEqual(StoreTrafficLevel.from(visitorCount: 0), .quiet)
        XCTAssertEqual(StoreTrafficLevel.from(visitorCount: 1), .light)
        XCTAssertEqual(StoreTrafficLevel.from(visitorCount: 9), .light)
        XCTAssertEqual(StoreTrafficLevel.from(visitorCount: 10), .steady)
        XCTAssertEqual(StoreTrafficLevel.from(visitorCount: 25), .busy)
        XCTAssertEqual(StoreTrafficLevel.from(visitorCount: 50), .packed)
    }

    func testInventoryVehiclesReceiveCatalogNamesAndRetainBusinessDetails() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)

        for vehicle in game.stores[0].inventory {
            let model = VehicleCatalog.entry(id: vehicle.modelID)
            XCTAssertNotNil(model)
            XCTAssertEqual(model?.category, vehicle.category)
            XCTAssertFalse(vehicle.vehicleName.contains("スタンダード"))
            XCTAssertGreaterThan(vehicle.averageCost, 0)
            XCTAssertGreaterThan(vehicle.quality, 0)
        }
    }

    func testNewModelLaunchPrecedesItsUsedMarketArrival() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let initialCount = game.availableVehicleCatalog.count
        let model = try! XCTUnwrap(VehicleCatalog.entry(id: "aoba-basicneo"))
        XCTAssertFalse(game.availableVehicleCatalog.contains { $0.id == "aoba-basicneo" })

        for _ in 0..<model.launchTurn { game.advanceWeek() }

        XCTAssertTrue(VehicleCatalog.releasedNewCars(through: game.turn).contains { $0.id == model.id })
        XCTAssertFalse(game.availableVehicleCatalog.contains { $0.id == model.id })
        XCTAssertTrue(game.newCarsAwaitingUsedMarket.contains { $0.id == model.id })
        XCTAssertTrue(game.cityEvents.contains { $0.title == "新型車が発売" && $0.detail.contains("BASIC NEO") })

        for _ in game.turn..<model.usedMarketTurn { game.advanceWeek() }

        XCTAssertGreaterThan(game.availableVehicleCatalog.count, initialCount)
        XCTAssertTrue(game.availableVehicleCatalog.contains { $0.id == model.id })
        XCTAssertTrue(game.cityEvents.contains { $0.title == "新型車の中古流通が開始" && $0.detail.contains("BASIC NEO") })
    }

    func testEveryManufacturerReleasesOneAnnualModelEachGameYear() {
        let annualModels = VehicleCatalog.all.filter { $0.id.hasPrefix("annual-") }
        let expectedMakers: Set<String> = ["アオバ", "ホシノ", "コーヨー", "セイカ", "ヒノデ", "ホクト", "ヤマト", "ノルド", "ヴォルトラ", "ロッサ"]

        XCTAssertEqual(annualModels.count, 100)
        for yearIndex in 0..<10 {
            let releases = annualModels.filter { ($0.launchTurn / 48) == yearIndex }
            XCTAssertEqual(releases.count, expectedMakers.count)
            XCTAssertEqual(Set(releases.map(\.maker)), expectedMakers)
        }
    }

    func testAnnualModelsWaitBeforeAppearingInUsedMarketAndStartWithLowSupply() {
        let model = try! XCTUnwrap(VehicleCatalog.entry(id: "annual-aoba-2026"))
        let game = GameEngine()
        game.resetGame()

        XCTAssertTrue(VehicleCatalog.releasedNewCars(through: model.launchTurn).contains { $0.id == model.id })
        XCTAssertFalse(VehicleCatalog.available(through: model.usedMarketTurn - 1).contains { $0.id == model.id })
        XCTAssertTrue(VehicleCatalog.available(through: model.usedMarketTurn).contains { $0.id == model.id })
        XCTAssertTrue((12...18).contains(model.usedMarketDelayWeeks))

        game.turn = model.usedMarketTurn
        XCTAssertEqual(game.usedMarketSupplyFactor(for: model), 0.12, accuracy: 0.001)
        game.turn = model.usedMarketTurn + 28
        XCTAssertEqual(game.usedMarketSupplyFactor(for: model), 0.62, accuracy: 0.001)
        game.turn = model.usedMarketTurn + 56
        XCTAssertEqual(game.usedMarketSupplyFactor(for: model), 1.0, accuracy: 0.001)
    }

    func testFuelPriceAndTimeShiftDemandFromGasolineTowardEVs() {
        let game = GameEngine()
        game.resetGame()
        let ev = try! XCTUnwrap(VehicleCatalog.entry(id: "voltra-aurex"))
        let gasoline = try! XCTUnwrap(VehicleCatalog.entry(id: "aoba-pico"))

        game.turn = 0
        game.fuelPriceIndex = 0.82
        let earlyEV = game.powertrainDemandFactor(for: ev, in: .emerging)
        let earlyGasoline = game.powertrainDemandFactor(for: gasoline, in: .emerging)

        game.turn = 400
        game.fuelPriceIndex = 1.38
        let lateEV = game.powertrainDemandFactor(for: ev, in: .emerging)
        let lateGasoline = game.powertrainDemandFactor(for: gasoline, in: .emerging)

        XCTAssertGreaterThan(lateEV, earlyEV)
        XCTAssertLessThan(lateGasoline, earlyGasoline)
        XCTAssertGreaterThan(lateEV, lateGasoline)
    }

    func testMarketConditionsStartAtFamiliarBaselinesAndMoveSmoothly() {
        for seed in [1, 2, 3].map({ $0 * 1_000_003 }) {
            let game = GameEngine()
            game.resetGame()
            startPlayableGame(game, simulationSeed: seed)

            XCTAssertEqual(game.gasolinePricePerLiter, 155)
            XCTAssertEqual(game.nikkeiAverageYen, 60_000)
            XCTAssertEqual(game.marketDemandPercentage, 100)
            XCTAssertEqual(game.customerTrafficPercentage, 100)

            let previousGasoline = game.gasolinePrice
            let previousNikkei = game.nikkeiAverage
            let previousDemand = game.marketDemandIndex
            game.advanceWeek()

            XCTAssertLessThan(abs(game.gasolinePrice - previousGasoline), 2)
            // 景気の波だけで動く幅は、週に最大で約5,970円（基準の1割）。
            XCTAssertLessThan(abs(game.nikkeiAverage - previousNikkei), 6_000)
            XCTAssertLessThan(abs(game.marketDemandIndex - previousDemand), 0.02)
            XCTAssertTrue((105.0...205.0).contains(game.gasolinePrice))
            XCTAssertTrue((15_000.0...120_000.0).contains(game.nikkeiAverage))
        }
    }

    /// 経済イベントは開始時に決まる予定表どおりに起きる。指定した種類が単独で始まる週を実際に進める。
    private func startEconomicEvent(
        _ kind: EconomicEventKind,
        persistenceEnabled: Bool = false
    ) throws -> (game: GameEngine, event: ScheduledEconomicEvent, before: EconomicState) {
        let game = GameEngine(persistenceEnabled: persistenceEnabled)
        func scheduledEvent() -> ScheduledEconomicEvent? {
            game.scheduledEconomicEvents.first { event in
                event.kind == kind && game.scheduledEconomicEvents.filter { $0.startTurn == event.startTurn }.count == 1
            }
        }
        let seed = try XCTUnwrap((1...200).first { seed in
            game.resetGame(simulationSeed: seed)
            return scheduledEvent() != nil
        }, "\(kind.title)を含む予定表が見つかりません")
        startPlayableGame(game, simulationSeed: seed)
        let event = try XCTUnwrap(scheduledEvent())
        game.turn = event.startTurn - 1
        let before = game.economicState
        game.advanceWeek()
        return (game, event, before)
    }

    func testOilCrisisRaisesFuelAndCoolsDemandOverSeveralWeeks() throws {
        let (game, event, before) = try startEconomicEvent(.geopoliticalOilCrisis)

        XCTAssertGreaterThan(game.gasolinePrice, before.gasolinePrice + 10)
        XCTAssertLessThan(game.economicState.consumerConfidenceIndex, before.consumerConfidenceIndex)
        XCTAssertLessThan(game.marketDemandIndex, before.usedCarDemandIndex)
        XCTAssertTrue(game.cityEvents.contains { $0.title == event.kind.title })
        XCTAssertEqual(game.activeEconomicEvents.first { $0.id == event.id }?.remainingWeeks, event.durationWeeks - 1)

        let firstWeekGasoline = game.gasolinePrice
        game.advanceWeek()

        XCTAssertGreaterThan(game.gasolinePrice, firstWeekGasoline)
        XCTAssertEqual(game.activeEconomicEvents.first { $0.id == event.id }?.remainingWeeks, event.durationWeeks - 2)
    }

    func testOilCrisisMovesFuelMoreThanLogisticsDisruption() throws {
        let crisis = try startEconomicEvent(.geopoliticalOilCrisis)
        let disruption = try startEconomicEvent(.logisticsDisruption)
        let crisisChange = crisis.game.gasolinePrice - crisis.before.gasolinePrice
        let disruptionChange = disruption.game.gasolinePrice - disruption.before.gasolinePrice

        XCTAssertGreaterThan(disruptionChange, 0)
        XCTAssertGreaterThan(crisisChange, disruptionChange)
        XCTAssertEqual(EconomicEventKind.geopoliticalOilCrisis.cityEventKind, .fuelPrice)
        XCTAssertEqual(EconomicEventKind.logisticsDisruption.cityEventKind, .fuelPrice)
    }

    func testOngoingEconomicEventSurvivesSaveAndLoad() throws {
        let (game, event, _) = try startEconomicEvent(.geopoliticalOilCrisis, persistenceEnabled: true)
        game.returnToTitle()

        let reloaded = GameEngine()
        reloaded.loadGame()

        XCTAssertEqual(reloaded.activeEconomicEvents.first { $0.id == event.id }?.remainingWeeks, event.durationWeeks - 1)
        XCTAssertEqual(reloaded.activeEconomicEvents, game.activeEconomicEvents)
        XCTAssertEqual(reloaded.scheduledEconomicEvents, game.scheduledEconomicEvents)
        XCTAssertEqual(reloaded.economicState.gasolinePrice, game.economicState.gasolinePrice, accuracy: 0.001)
    }

    func testCatalogMarketInformationChangesReferencePricesByRegion() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let model = VehicleCatalog.all.first(where: { $0.origin == .imported })!

        let downtown = game.catalogRetailPrice(for: model, in: .downtown)
        let industrial = game.catalogRetailPrice(for: model, in: .industrial)

        XCTAssertGreaterThan(downtown, industrial)
        XCTAssertGreaterThan(game.catalogWholesalePrice(for: model, in: .downtown), 0)
    }

    func testVehicleCategoriesSeparateBodyAndMarketSegmentsFromBudget() {
        XCTAssertFalse(VehicleCategory.allCases.map(\.name).contains("低価格車"))
        XCTAssertFalse(VehicleCategory.allCases.map(\.name).contains("輸入車"))
        XCTAssertFalse(VehicleCategory.allCases.map(\.name).contains("商用車"))
        XCTAssertEqual(VehicleOrigin.imported.name, "輸入車")
        XCTAssertEqual(VehicleCategory.pickup.name, "ピックアップトラック")
        XCTAssertTrue(VehicleCatalog.all.contains { $0.origin == .imported })
        XCTAssertTrue(VehicleCatalog.all.contains { $0.category == .pickup })
        for category in VehicleCategory.allCases {
            XCTAssertTrue(VehicleCatalog.available(through: 0).contains { $0.category == category })
        }
        XCTAssertFalse(VehicleCatalog.all.contains { $0.category == .kei && $0.origin == .imported })
        for category in VehicleCategory.allCases where category != .kei {
            XCTAssertTrue(VehicleCatalog.all.contains { $0.category == category && $0.origin == .domestic })
            XCTAssertTrue(VehicleCatalog.all.contains { $0.category == category && $0.origin == .imported })
        }
    }

    func testProcurementInstructionDoesNotExposeOriginFiltering() throws {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 17)
        startPlayableGame(game, simulationSeed: 17)
        let storeID = try XCTUnwrap(game.stores.first?.id)

        XCTAssertFalse(game.hasAvailableVehicle(category: .kei, origin: .imported))
        XCTAssertNotNil(
            game.createProcurementInstruction(
                storeID: storeID,
                totalBudget: 1_000,
                minimumGrossProfit: 30,
                categories: [.kei]
            )
        )
    }

    func testImportedMinivanAppearsInAuctionAndOnlineSupply() {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 23)
        game.startNewGame(simulationSeed: 23)

        XCTAssertTrue(game.auctionListings.contains {
            $0.category == .minivan
                && VehicleCatalog.entry(id: $0.modelID)?.origin == .imported
        })
        XCTAssertTrue(game.networkAuctionListings.contains {
            $0.category == .minivan
                && VehicleCatalog.entry(id: $0.modelID)?.origin == .imported
        })
    }

    func testSportsProcurementExistsInAuctionAndNeverInCorporateLots() {
        let game = GameEngine()
        game.resetGame(simulationSeed: 21)
        game.startNewGame(simulationSeed: 21)

        XCTAssertTrue(game.auctionListings.contains {
            $0.category == .sports && $0.lane == .premium
        })
        var sawClassicSport = game.auctionListings.contains {
            $0.category == .sports && VehicleCatalog.entry(id: $0.modelID)?.isRareClassic == true
        }
        for _ in 0..<41 where !sawClassicSport {
            game.advanceWeek()
            sawClassicSport = game.auctionListings.contains {
                $0.category == .sports && VehicleCatalog.entry(id: $0.modelID)?.isRareClassic == true
            }
        }
        XCTAssertTrue(sawClassicSport)
        XCTAssertFalse(game.corporateOpportunities.contains { $0.category == .sports })
    }

    func testMobileShopConversionRejectsKeiAndAcceptsPickup() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = try XCTUnwrap(game.stores.first?.id)
        let kei = try XCTUnwrap(VehicleCatalog.all.first {
            $0.category == .kei && !$0.isRareClassic
        })
        let pickup = try XCTUnwrap(VehicleCatalog.all.first {
            $0.category == .pickup && !$0.isRareClassic
        })
        let keiBatch = InventoryBatch(
            modelID: kei.id, category: .kei, count: 1, averageCost: 60,
            quality: 0.72, modelYear: game.year - 3, mileage: 30_000, acquiredTurn: game.turn
        )
        let pickupBatch = InventoryBatch(
            modelID: pickup.id, category: .pickup, count: 1, averageCost: 180,
            quality: 0.72, modelYear: game.year - 3, mileage: 30_000, acquiredTurn: game.turn
        )
        game.stores[0].inventory = [keiBatch, pickupBatch]

        XCTAssertNil(game.workshopProjectPreview(
            storeID: storeID, inventoryID: keiBatch.id,
            kind: .mobileSalesConversion, fulfillment: .outsourced
        ))
        XCTAssertNotNil(game.workshopProjectPreview(
            storeID: storeID, inventoryID: pickupBatch.id,
            kind: .mobileSalesConversion, fulfillment: .outsourced
        ))
    }

    func testClassicMarketFollowsStocksUpAndDown() {
        XCTAssertEqual(
            GameEngine.classicMarketChangeFactor(forNikkeiReturn: 0.10),
            1.10,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            GameEngine.classicMarketChangeFactor(forNikkeiReturn: -0.10),
            0.90,
            accuracy: 0.0001
        )
    }

    func testSportsAndClassicCertificationRequireTheirOwnPrerequisites() throws {
        let game = GameEngine()
        game.resetGame(simulationSeed: 33)
        startPlayableGame(game, simulationSeed: 33)
        let classic = try XCTUnwrap(VehicleCatalog.rareClassics.first)
        let classicBatch = {
            InventoryBatch(
                modelID: classic.id, category: classic.category, count: 1,
                averageCost: classic.baseWholesalePrice, quality: 0.60,
                modelYear: classic.classicProductionYears?.lowerBound ?? 1968,
                mileage: 80_000, acquiredTurn: game.turn
            )
        }
        game.stores[0].facilities = [.customWorkshop, .serviceWorkshop]
        game.stores[0].employees = [StoreEmployee(
            name: "専門整備士", salesSkill: 60, procurementSkill: 70,
            serviceSkill: 90, monthlySalary: 55,
            assignment: .service
        )]
        game.stores[0].marketPolicy = StoreMarketPolicy(
            priorityCategories: [.sports], targetPurpose: .performance
        )
        game.stores[0].advertising = 500
        game.stores[0].reputation = 1.25
        game.stores[0].expertise.productization[.streetTuning] = 100
        game.stores[0].expertise.productization[.refurbishment] = 100
        game.stores[0].completedProjects[.streetTuning] = 3
        game.stores[0].completedProjects[.refurbishment] = 1
        game.stores[0].lifetimeProductSales[.sportTuned] = 2
        game.stores[0].inventory = [classicBatch(), classicBatch()]

        game.advanceWeek()

        XCTAssertTrue(game.stores[0].certifiedSpecialties.contains(.sportTuned))
        XCTAssertTrue(game.stores[0].certifiedSpecialties.contains(.collector))
        XCTAssertGreaterThanOrEqual(game.specialtyCertificationTier(for: game.stores[0], productKind: .sportTuned), 1)
        XCTAssertGreaterThanOrEqual(game.specialtyCertificationTier(for: game.stores[0], productKind: .collector), 1)
        XCTAssertGreaterThanOrEqual(game.endingEvaluation.specialtyScore, 4)
    }

    func testBudgetFirstCustomerCanConsiderDifferentVehicleCategories() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        game.cash = 100_000
        let storeID = game.stores[0].id
        XCTAssertTrue(game.buyInventory(category: .kei, count: 1, storeID: storeID))
        XCTAssertTrue(game.buyInventory(category: .compact, count: 1, storeID: storeID))
        let candidates = game.stores[0].inventory.filter { [.kei, .compact].contains($0.category) }
        XCTAssertGreaterThanOrEqual(candidates.count, 2)

        let lead = BuyerLead(
            id: UUID(), storeID: storeID, preference: .budgetFirst,
            budget: 1_000, minimumQuality: 0.5,
            priceSensitivity: 1.2, generatedTurn: game.turn
        )
        game.buyerLeads = [lead]

        for inventory in candidates.prefix(2) {
            XCTAssertNotNil(game.saleNegotiationPreview(
                storeID: storeID,
                buyerLeadID: lead.id,
                inventoryID: inventory.id,
                strategy: .smallDiscount
            ))
        }
    }

    func testTradeInSaleUsesNetCashAndAddsCustomerVehicleToInventory() throws {
        // 成約は抽選なので、成立する乱数に当たるまで別のゲームで同じ商談を試す。
        for seed in 1...40 {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: seed)
            game.cash = 100_000
            let storeID = game.stores[0].id
            let soldBatch = game.stores[0].inventory[0]
            let tradeModel = try XCTUnwrap(VehicleCatalog.all.first(where: { $0.id == "aoba-pico" }))
            let tradeIn = TradeInVehicle(
                modelID: tradeModel.id,
                category: tradeModel.category,
                modelYear: 2027,
                mileage: 28_000,
                quality: 0.72,
                appraisedValue: 40,
                repairCost: 6
            )
            func makeLead(budget: Int) -> BuyerLead {
                BuyerLead(
                    id: UUID(), storeID: storeID, preference: .category(soldBatch.category),
                    budget: budget, minimumQuality: 0.4,
                    priceSensitivity: 1.0, generatedTurn: game.turn,
                    tradeInVehicle: tradeIn
                )
            }
            // 予算ちょうどの客にして、成約率の上限に届かない状態で下取りの効果を比べる。
            let probe = makeLead(budget: 10_000)
            game.buyerLeads = [probe]
            let price = try XCTUnwrap(game.saleNegotiationPreview(storeID: storeID, buyerLeadID: probe.id, inventoryID: soldBatch.id, strategy: .holdPrice)).price
            let lead = makeLead(budget: price)
            game.buyerLeads = [lead]

            let regular = try XCTUnwrap(game.saleNegotiationPreview(storeID: storeID, buyerLeadID: lead.id, inventoryID: soldBatch.id, strategy: .holdPrice))
            let tradePreview = try XCTUnwrap(game.tradeInSalePreview(storeID: storeID, buyerLeadID: lead.id, inventoryID: soldBatch.id, strategy: .holdPrice))
            XCTAssertLessThan(regular.closeChance, 0.93)
            XCTAssertGreaterThan(tradePreview.closeChance, regular.closeChance)
            let beforeCash = game.cash
            let beforeCount = game.stores[0].inventoryCount

            let result = try XCTUnwrap(game.negotiateManualSale(storeID: storeID, buyerLeadID: lead.id, inventoryID: soldBatch.id, strategy: .holdPrice, acceptTradeIn: true))
            XCTAssertEqual(result.closeChance, tradePreview.closeChance)
            guard result.succeeded else {
                XCTAssertFalse(result.tradeInAcquired)
                XCTAssertEqual(game.cash, beforeCash)
                continue
            }

            XCTAssertTrue(result.tradeInAcquired)
            XCTAssertEqual(game.cash - beforeCash, tradePreview.cashImpact)
            XCTAssertEqual(game.stores[0].inventoryCount, beforeCount)
            XCTAssertEqual(
                game.stores[0].inventory.filter { $0.id == soldBatch.id }.reduce(0) { $0 + $1.count },
                soldBatch.count - 1
            )
            let acquired = game.stores[0].inventory.first(where: { $0.modelID == tradeIn.modelID && $0.modelYear == tradeIn.modelYear && $0.mileage == tradeIn.mileage })
            XCTAssertEqual(acquired?.averageCost, tradeIn.appraisedValue)
            XCTAssertEqual(acquired?.condition, tradeIn.condition)
            XCTAssertEqual(acquired?.acquiredTurn, game.turn)
            XCTAssertEqual(result.customerCashSettlement, result.salePrice - tradeIn.appraisedValue)
            return
        }
        XCTFail("40回の商談が一度も成立しませんでした")
    }

    func testVehicleSellerCanRejectDealerLowballOffer() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let item = game.purchaseCases[0]
        let fullOffer = game.purchaseNegotiationPreview(item.id, offerPercent: 100)
        let lowOffer = game.purchaseNegotiationPreview(item.id, offerPercent: 88)

        XCTAssertGreaterThan(fullOffer?.closeChance ?? 0, lowOffer?.closeChance ?? 1)
        XCTAssertLessThan(fullOffer?.closeChance ?? 1, 1)
        XCTAssertLessThan(lowOffer?.price ?? 0, fullOffer?.price ?? 0)
    }

    func testVehicleValueRespondsToYearMileageAndQuality() {
        let game = GameEngine()
        game.resetGame()
        let model = VehicleCatalog.all.first(where: { $0.category == .compact })!

        let baseline = game.vehicleRetailValue(modelID: model.id, category: model.category, modelYear: 2028, mileage: 30_000, quality: 0.82, in: .station)
        let older = game.vehicleRetailValue(modelID: model.id, category: model.category, modelYear: 2020, mileage: 30_000, quality: 0.82, in: .station)
        let higherMileage = game.vehicleRetailValue(modelID: model.id, category: model.category, modelYear: 2028, mileage: 120_000, quality: 0.82, in: .station)
        let lowerQuality = game.vehicleRetailValue(modelID: model.id, category: model.category, modelYear: 2028, mileage: 30_000, quality: 0.58, in: .station)

        XCTAssertGreaterThan(baseline, older)
        XCTAssertGreaterThan(baseline, higherMileage)
        XCTAssertGreaterThan(baseline, lowerQuality)
    }

    func testGeneratedVehiclesKeepMileagePlausibleForModelYear() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let profiles = game.auctionListings.map { ($0.modelYear, $0.mileage) }
            + game.purchaseCases.map { ($0.modelYear, $0.mileage) }

        XCTAssertFalse(profiles.isEmpty)
        for (modelYear, mileage) in profiles {
            XCTAssertLessThanOrEqual(modelYear, game.year)
            XCTAssertGreaterThan(mileage, 0)
            if modelYear == game.year {
                XCTAssertLessThanOrEqual(mileage, 12_500)
            }
        }
    }

    func testInventoryServiceChargesCashAndRestoresEveryConditionToRetailTarget() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let batch = game.stores[0].inventory.first { game.servicePreview(storeID: storeID, inventoryID: $0.id) != nil }!
        let preview = game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: batch.id,
            kind: batch.fault == .none ? .basicService : .repair
        )!
        let beforeCash = game.cash

        XCTAssertTrue(game.serviceInventory(storeID: storeID, inventoryID: batch.id))
        XCTAssertEqual(beforeCash - game.cash, preview.cost)
        XCTAssertNotNil(game.stores[0].inventory.first(where: { $0.id == batch.id })?.workshopProject)
        for _ in 0..<3 { game.advanceWeek() }
        let serviced = game.stores[0].inventory.first(where: { $0.id == batch.id })!
        XCTAssertEqual(serviced.averageCost, batch.averageCost + preview.cost)
        XCTAssertEqual(serviced.condition, preview.resultingCondition)
        XCTAssertGreaterThanOrEqual(serviced.condition.exterior, VehicleConditionProfile.retailTarget)
        XCTAssertGreaterThanOrEqual(serviced.condition.interior, VehicleConditionProfile.retailTarget)
        XCTAssertGreaterThanOrEqual(serviced.condition.mechanical, VehicleConditionProfile.retailTarget)
        XCTAssertEqual(serviced.acquiredTurn, batch.acquiredTurn)
    }

    func testRareClassicAuctionCarsUse1970sOr1980sYearsAndCollectorPrices() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)

        let classics = game.auctionListings.filter { VehicleCatalog.entry(id: $0.modelID)?.isRareClassic == true }
        XCTAssertEqual(VehicleCatalog.rareClassics.count, 5)
        XCTAssertEqual(classics.count, 2, "通常72台の出品枠では希少旧車を周期的な2枠に限定する")
        let listing = try! XCTUnwrap(classics.first)
        let model = try! XCTUnwrap(VehicleCatalog.entry(id: listing.modelID))
        XCTAssertTrue(model.classicProductionYears?.contains(listing.modelYear) == true)
        XCTAssertLessThanOrEqual(listing.modelYear, 1970)
        XCTAssertGreaterThan(listing.marketPrice, listing.category.purchaseCost * 2)
        XCTAssertLessThan(listing.quality, 0.73)
        XCTAssertTrue(listing.seller.contains("現状渡し"))
        XCTAssertFalse(game.stores.flatMap(\.inventory).contains(where: \.isRareClassic))
    }

    func testRefurbishmentAndConversionExposeIndependentWorkRequirements() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities.insert(.customWorkshop)
        game.stores[0].employees = [StoreEmployee(name: "整備士", salesSkill: 50, procurementSkill: 65, serviceSkill: 75, monthlySalary: 48, assignment: .service)]
        let storeID = game.stores[0].id
        let normal = InventoryBatch(modelID: "hokuto-ridge", category: .suv, count: 1, averageCost: 180, quality: 0.62, modelYear: 2024, mileage: 72_000, acquiredTurn: game.turn)
        let classic = InventoryBatch(modelID: "hokuto-trailclassic", category: .pickup, count: 1, averageCost: 500, quality: 0.50, modelYear: 1985, mileage: 128_000, acquiredTurn: game.turn)
        game.stores[0].inventory.append(contentsOf: [normal, classic])

        let outdoor = try! XCTUnwrap(game.workshopProjectPreview(storeID: storeID, inventoryID: normal.id, kind: .outdoorConversion))
        let normalRefurbishment = try! XCTUnwrap(game.workshopProjectPreview(storeID: storeID, inventoryID: normal.id, kind: .refurbishment))
        let classicRefurbishment = try! XCTUnwrap(game.workshopProjectPreview(storeID: storeID, inventoryID: classic.id, kind: .refurbishment))

        XCTAssertEqual(outdoor.requiredWork, 16)
        XCTAssertEqual(normalRefurbishment.requiredWork, 20)
        XCTAssertEqual(normalRefurbishment.outsourcePartner, .specialist, "改造工房では再生できず、専門業者に出す")
        XCTAssertEqual(normalRefurbishment.estimatedWeeks, 5)
        XCTAssertLessThanOrEqual(outdoor.estimatedWeeks, 4)
        XCTAssertGreaterThan(classicRefurbishment.cost, normalRefurbishment.cost)
        XCTAssertLessThanOrEqual(classicRefurbishment.resultingQuality, 90)
    }

    func testRestorationRepairsTheFaultAndChargesForIt() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        func classic(_ fault: MechanicalFaultSeverity) -> InventoryBatch {
            InventoryBatch(modelID: "hokuto-trailclassic", category: .pickup, count: 1, averageCost: 500, quality: 0.50,
                           modelYear: 1985, mileage: 128_000, acquiredTurn: game.turn, fault: fault)
        }
        let sound = classic(.none), broken = classic(.major)
        game.stores[0].inventory = [sound, broken]
        let soundPreview = try! XCTUnwrap(game.workshopProjectPreview(storeID: storeID, inventoryID: sound.id, kind: .refurbishment))
        let brokenPreview = try! XCTUnwrap(game.workshopProjectPreview(storeID: storeID, inventoryID: broken.id, kind: .refurbishment))
        XCTAssertEqual(soundPreview.faultRepairCost, 0)
        XCTAssertGreaterThan(brokenPreview.faultRepairCost, 0)
        XCTAssertEqual(brokenPreview.cost, soundPreview.cost + brokenPreview.faultRepairCost)
        XCTAssertGreaterThan(brokenPreview.requiredWork, soundPreview.requiredWork)
        XCTAssertGreaterThanOrEqual(brokenPreview.resultingCondition.mechanical, VehicleConditionProfile.retailTarget)

        XCTAssertTrue(game.startWorkshopProject(storeID: storeID, inventoryID: broken.id, kind: .refurbishment))
        let started = try! XCTUnwrap(game.stores[0].inventory.first { $0.id == broken.id })
        XCTAssertEqual(started.valueAddedInvestment, soundPreview.cost, "修理費は車の価値に足さない")
        var notes: [String] = []
        for _ in 0..<brokenPreview.estimatedWeeks { game.progressWorkshopProjects(notes: &notes) }
        let finished = try! XCTUnwrap(game.stores[0].inventory.first { $0.id == broken.id })
        XCTAssertNil(finished.workshopProject)
        XCTAssertEqual(finished.productState, .refurbished)
        XCTAssertEqual(finished.fault, .none)
        XCTAssertTrue(finished.faultRevealed)
    }

    func testCustomProjectChargesCashBlocksSaleAndCompletesAfterSeveralWeeks() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities.insert(.customWorkshop)
        game.stores[0].employees = [StoreEmployee(name: "整備士", salesSkill: 50, procurementSkill: 65, serviceSkill: 75, monthlySalary: 48, assignment: .service)]
        let storeID = game.stores[0].id
        let batch = InventoryBatch(modelID: "hokuto-ridge", category: .suv, count: 1, averageCost: 180, quality: 0.68, modelYear: 2025, mileage: 58_000, acquiredTurn: game.turn)
        game.stores[0].inventory.append(batch)
        XCTAssertNotNil(game.manualSaleQuote(storeID: storeID, inventoryID: batch.id))
        let preview = try! XCTUnwrap(game.workshopProjectPreview(storeID: storeID, inventoryID: batch.id, kind: .outdoorConversion))
        let beforeCash = game.cash

        XCTAssertEqual(preview.requiredWork, 16)
        XCTAssertTrue(game.startWorkshopProject(storeID: storeID, inventoryID: batch.id, kind: .outdoorConversion))
        XCTAssertEqual(beforeCash - game.cash, preview.cost)
        XCTAssertNil(game.manualSaleQuote(storeID: storeID, inventoryID: batch.id))
        XCTAssertNil(game.servicePreview(storeID: storeID, inventoryID: batch.id))

        for _ in 0..<preview.weeks { game.advanceWeek() }

        let completed = try! XCTUnwrap(game.stores[0].inventory.first(where: { $0.id == batch.id }))
        XCTAssertNil(completed.workshopProject)
        XCTAssertEqual(completed.productState, .outdoor)
        XCTAssertEqual(Int((completed.quality * 100).rounded()), preview.resultingQuality)
        XCTAssertEqual(completed.averageCost, batch.averageCost + preview.cost)
        XCTAssertEqual(completed.valueAddedInvestment, preview.cost)
        // 改装は無条件の店頭価格加算ではなく、用途が一致した顧客の支払意思額を上げる。
        XCTAssertGreaterThan(game.productPurposeValueFactor(for: completed, purpose: .outdoor), 1)
        XCTAssertGreaterThan(game.manualSaleQuote(storeID: storeID, inventoryID: batch.id)?.price ?? 0, 0)
    }

    func testCamperConversionCanBeOutsourcedButStillRequiresMinivan() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let minivan = InventoryBatch(
            modelID: "hinode-familia", category: .minivan, count: 1,
            averageCost: 180, quality: 0.76, modelYear: 2026,
            mileage: 42_000, acquiredTurn: game.turn
        )
        game.stores[0].inventory.append(minivan)

        let outsourced = try! XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: minivan.id,
            kind: .camperConversion,
            fulfillment: .outsourced
        ))
        XCTAssertEqual(outsourced.outsourcePartner, .specialist)
        XCTAssertEqual(outsourced.weeks, 6)
        game.stores[0].facilities.insert(.customWorkshop)
        game.stores[0].employees = [StoreEmployee(name: "整備士", salesSkill: 50, procurementSkill: 65, serviceSkill: 75, monthlySalary: 48, assignment: .service)]
        let preview = game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: minivan.id,
            kind: .camperConversion,
            fulfillment: .inHouse
        )
        XCTAssertNotNil(preview)
        XCTAssertEqual(preview?.requiredWork, 30)
        XCTAssertLessThanOrEqual(preview?.estimatedWeeks ?? .max, 4)
        XCTAssertGreaterThan(preview?.cost ?? 0, 0)
    }

    func testCustomizationValueCoversConversionCostAndRaisesGrossProfit() throws {
        let game = GameEngine()
        game.resetGame(simulationSeed: 409)
        startPlayableGame(game, simulationSeed: 409)
        game.cash = 100_000
        game.stores[0].salesControlMode = .owner
        game.stores[0].priceIndex = 1.0
        game.segmentTrends = []
        let storeID = game.stores[0].id

        let welfareBase = InventoryBatch(
            modelID: "hoshi-minto",
            category: .kei,
            count: 1,
            averageCost: 42,
            quality: 0.52,
            modelYear: game.year - 4,
            mileage: 80_000,
            acquiredTurn: game.turn
        )
        game.stores[0].inventory = [welfareBase]
        let welfareBaseline = try XCTUnwrap(game.manualSaleQuote(
            storeID: storeID,
            inventoryID: welfareBase.id
        ))
        let welfarePreview = try XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: welfareBase.id,
            kind: .liftSeatConversion,
            fulfillment: .outsourced
        ))
        XCTAssertEqual(welfarePreview.cost, 104)
        XCTAssertGreaterThan(
            welfarePreview.projectedSalePrice - welfareBase.averageCost - welfarePreview.cost,
            welfareBaseline.grossProfit,
            "リフトアップシートの架装後は、改造前より粗利が増える"
        )

        let camperBase = InventoryBatch(
            modelID: "koyo-worka",
            category: .minivan,
            count: 1,
            averageCost: 42,
            quality: 0.52,
            modelYear: game.year - 4,
            mileage: 100_000,
            acquiredTurn: game.turn
        )
        game.stores[0].inventory = [camperBase]
        let camperBaseline = try XCTUnwrap(game.manualSaleQuote(
            storeID: storeID,
            inventoryID: camperBase.id
        ))
        let camperPreview = try XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: camperBase.id,
            kind: .camperConversion,
            fulfillment: .outsourced
        ))
        XCTAssertEqual(camperPreview.cost, 315)
        XCTAssertTrue((380...500).contains(camperPreview.projectedSalePrice))
        XCTAssertGreaterThan(
            camperPreview.projectedSalePrice - camperBase.averageCost - camperPreview.cost,
            camperBaseline.grossProfit,
            "315万円の架装費を回収し、改造前より粗利が増える"
        )

        XCTAssertTrue(game.startWorkshopProject(
            storeID: storeID,
            inventoryID: camperBase.id,
            kind: .camperConversion,
            fulfillment: .outsourced
        ))
        for _ in 0..<camperPreview.estimatedWeeks { game.advanceWeek() }
        let completed = try XCTUnwrap(game.stores[0].inventory.first {
            $0.id == camperBase.id
        })
        let completedQuote = try XCTUnwrap(game.manualSaleQuote(
            storeID: storeID,
            inventoryID: camperBase.id
        ))
        XCTAssertEqual(completed.averageCost, 357)
        XCTAssertGreaterThan(completedQuote.price, completed.averageCost)
        XCTAssertGreaterThan(completedQuote.grossProfit, 0)

        let camperBuyer = BuyerLead(
            id: UUID(),
            storeID: storeID,
            preference: .category(.minivan),
            budget: 2_000,
            minimumQuality: 0.40,
            priceSensitivity: 0.80,
            generatedTurn: game.turn,
            purpose: .camper,
            desiredProductKind: .camper,
            desiredGrade: .low
        )
        game.buyerLeads = [camperBuyer]
        let salePreview = try XCTUnwrap(game.saleNegotiationPreview(
            storeID: storeID,
            buyerLeadID: camperBuyer.id,
            inventoryID: camperBase.id,
            strategy: .holdPrice
        ))
        XCTAssertEqual(salePreview.price, completedQuote.price)
        XCTAssertGreaterThan(salePreview.grossProfit, 0)
        let discountedSalePreview = try XCTUnwrap(game.saleNegotiationPreview(
            storeID: storeID,
            buyerLeadID: camperBuyer.id,
            inventoryID: camperBase.id,
            strategy: .closeDeal
        ))
        XCTAssertLessThan(discountedSalePreview.price, salePreview.price)
        XCTAssertLessThan(discountedSalePreview.grossProfit, salePreview.grossProfit)
    }

    func testCamperCostsAreHalvedAndEveryCustomizationGradeRaisesGrossProfit() throws {
        let game = GameEngine()
        game.resetGame(simulationSeed: 419)
        startPlayableGame(game, simulationSeed: 419)
        game.cash = 100_000
        game.stores[0].priceIndex = 1.0
        game.segmentTrends = []
        let storeID = game.stores[0].id
        let specifications: [(WorkshopProjectKind, String, VehicleCategory)] = [
            (.camperConversion, "koyo-worka", .minivan),
            (.workConversion, "yamato-porter", .pickup),
            (.outdoorConversion, "hokuto-ridge", .suv),
            (.streetTuning, "aoba-razor-s13", .sports),
            (.driftTuning, "aoba-razor-s13", .sports),
            (.circuitTuning, "aoba-razor-s13", .sports),
            (.liftSeatConversion, "hoshi-minto", .kei),
            (.wheelchairConversion, "koyo-worka", .minivan),
            (.mobileSalesConversion, "yamato-porter", .pickup),
            (.kitchenCarConversion, "yamato-porter", .pickup)
        ]

        for (kind, modelID, category) in specifications {
            let batch = InventoryBatch(
                modelID: modelID,
                category: category,
                count: 1,
                averageCost: 42,
                quality: 0.65,
                modelYear: game.year - 4,
                mileage: 70_000,
                acquiredTurn: game.turn
            )
            game.stores[0].inventory = [batch]
            let previews = try SpecialtyProductGrade.allCases.map { grade in
                try XCTUnwrap(game.workshopProjectPreview(
                    storeID: storeID,
                    inventoryID: batch.id,
                    kind: kind,
                    grade: grade,
                    fulfillment: .outsourced
                ), "\(kind.name)・\(grade.rawValue)")
            }
            let grossProfits = previews.map {
                $0.projectedSalePrice - batch.averageCost - $0.cost
            }

            XCTAssertGreaterThan(grossProfits[1], grossProfits[0], "\(kind.name)のミドル粗利")
            XCTAssertGreaterThan(grossProfits[2], grossProfits[1], "\(kind.name)のハイ粗利")

            if kind == .camperConversion {
                XCTAssertEqual(previews.map(\.cost), [315, 504, 819])
            }
        }
    }

    func testConversionValueDependsOnBuyerPurposeWhileRefurbishmentAddsEightPercent() {
        let game = GameEngine()
        game.resetGame()
        let outdoor = InventoryBatch(modelID: "hokuto-ridge", category: .suv, count: 1, averageCost: 300, quality: 0.80, modelYear: 2025, mileage: 48_000, acquiredTurn: 0, productState: .outdoor)
        let refurbished = InventoryBatch(modelID: "hokuto-ridge", category: .suv, count: 1, averageCost: 300, quality: 0.80, modelYear: 2025, mileage: 48_000, acquiredTurn: 0, productState: .refurbished)

        XCTAssertEqual(game.productPurposeValueFactor(for: outdoor, purpose: .outdoor), 1.15, accuracy: 0.001)
        XCTAssertEqual(game.productPurposeValueFactor(for: outdoor, purpose: .general), 0.95, accuracy: 0.001)
        XCTAssertGreaterThan(game.specialtyCloseAdjustment(for: outdoor, purpose: .outdoor, in: .industrial), game.specialtyCloseAdjustment(for: outdoor, purpose: .general, in: .industrial))
        XCTAssertEqual(game.specialtyMarketFactor(for: refurbished, in: .suburb), 1.08, accuracy: 0.001)
    }

    func testInventoryAgingLowersPriceAndCloseChanceAfterFreshnessBoost() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.turn = 30
        let storeID = game.stores[0].id
        let inventoryID = game.stores[0].inventory[0].id
        let category = game.stores[0].inventory[0].category
        game.buyerLeads = [BuyerLead(
            id: UUID(), storeID: storeID, preference: .category(category),
            budget: 10_000, minimumQuality: 0.4,
            priceSensitivity: 1.0, generatedTurn: game.turn
        )]

        game.stores[0].inventory[0].acquiredTurn = game.turn
        let freshBatch = game.stores[0].inventory[0]
        let freshQuote = game.manualSaleQuote(storeID: storeID, inventoryID: inventoryID)!
        let freshPreview = game.saleNegotiationPreview(storeID: storeID, inventoryID: inventoryID, strategy: .smallDiscount)!

        game.stores[0].inventory[0].acquiredTurn = 0
        let agedBatch = game.stores[0].inventory[0]
        let agedQuote = game.manualSaleQuote(storeID: storeID, inventoryID: inventoryID)!
        let agedPreview = game.saleNegotiationPreview(storeID: storeID, inventoryID: inventoryID, strategy: .smallDiscount)!

        XCTAssertEqual(game.inventoryAgeLabel(for: freshBatch), "新入荷")
        XCTAssertEqual(game.inventoryAgeWeeks(for: agedBatch), 30)
        XCTAssertLessThan(game.inventoryAgingValueFactor(for: agedBatch), 1)
        XCTAssertLessThan(game.inventoryFreshnessCloseAdjustment(for: agedBatch), 0)
        XCTAssertLessThan(agedQuote.price, freshQuote.price)
        XCTAssertLessThan(agedPreview.closeChance, freshPreview.closeChance)
    }

    func testWeeklyReportRecordsAverageInventoryWeeksAndAgingWarning() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.turn = 20

        game.advanceWeek()

        XCTAssertEqual(game.lastReport?.averageInventoryWeeks ?? 0, 21, accuracy: 0.001)
        XCTAssertTrue(game.lastReport?.notes.contains { $0.contains("12週超") && $0.contains("滞留在庫") } == true)
    }

    func testSelectiveAuctionCanBeMoreAccessibleThanStorePurchase() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let purchase = game.purchaseCases[0]
        let storeChance = game.purchaseNegotiationPreview(purchase.id, offerPercent: 94)!.closeChance
        let bestAuctionChance = game.auctionListings.map {
            game.auctionBidWinChance(for: $0, maxPrice: $0.marketPrice)
        }.max() ?? 0

        XCTAssertGreaterThan(bestAuctionChance, storeChance)
        XCTAssertGreaterThan(game.auctionListings.count, game.purchaseCases.filter { $0.storeID == game.stores[0].id }.count)
    }

    func testCatalogModelsDepreciateAndContinueLaunchingAcrossGame() {
        let game = GameEngine()
        game.resetGame()
        let original = VehicleCatalog.all.first(where: { $0.id == "nord-velar" })!
        let initialPrice = game.catalogRetailPrice(for: original, in: .downtown)

        game.turn = 240
        game.year = 2035
        let agedPrice = game.catalogRetailPrice(for: original, in: .downtown)

        XCTAssertLessThan(agedPrice, initialPrice)
        XCTAssertTrue(VehicleCatalog.available(through: 240).contains { $0.launchTurn > 32 })
        XCTAssertTrue(VehicleCatalog.all.contains { $0.launchTurn > 400 })
    }

    func testDisclosedVehicleIssueLowersSaleQuote() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = game.stores[0].id
        let clean = game.stores[0].inventory[0]
        let disclosed = InventoryBatch(
            modelID: clean.modelID, category: clean.category, count: 1,
            averageCost: clean.averageCost, quality: clean.quality,
            modelYear: clean.modelYear, mileage: clean.mileage,
            acquiredTurn: clean.acquiredTurn, productState: clean.productState,
            vehicleIssue: VehicleIssueRecord(kind: .odometerRollback, status: .disclosed)
        )
        game.stores[0].inventory.append(disclosed)

        let cleanQuote = game.manualSaleQuote(storeID: storeID, inventoryID: clean.id)!
        let disclosedQuote = game.manualSaleQuote(storeID: storeID, inventoryID: disclosed.id)!

        XCTAssertLessThan(disclosedQuote.price, cleanQuote.price)
        XCTAssertEqual(game.stores[0].inventory.last?.disclosedIssue, .odometerRollback)
    }

    func testUndisclosedIssueTriggersDelayedClaimCostAndReputationLossAfterSale() throws {
        // 成約は抽選なので、成立する乱数に当たるまで別のゲームで同じ商談を試す。
        var soldGame: GameEngine?
        for seed in 1...20 where soldGame == nil {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: seed)
            game.cash = 100_000
            let storeID = game.stores[0].id
            game.stores[0].inventory[0].vehicleIssue = VehicleIssueRecord(kind: .odometerRollback, status: .hidden)
            let batch = game.stores[0].inventory[0]
            let lead = BuyerLead(
                id: UUID(), storeID: storeID, preference: .category(batch.category),
                budget: 10_000, minimumQuality: 0.4,
                priceSensitivity: 1.0, generatedTurn: game.turn
            )
            game.buyerLeads = [lead]
            let result = try XCTUnwrap(game.negotiateManualSale(storeID: storeID, buyerLeadID: lead.id, inventoryID: batch.id, strategy: .closeDeal))
            if result.succeeded {
                soldGame = game
            } else {
                XCTAssertTrue(game.pendingCustomerClaims.isEmpty)
            }
        }
        let game = try XCTUnwrap(soldGame, "20回の商談が一度も成立しませんでした")

        XCTAssertEqual(game.pendingCustomerClaims.count, 1)
        let claim = game.pendingCustomerClaims[0]
        XCTAssertEqual(claim.issue, .odometerRollback)
        XCTAssertGreaterThanOrEqual(claim.compensationCost, 30)
        let reputationBeforeClaim = game.stores[0].reputation

        var weeksAdvanced = 0
        while !game.pendingCustomerClaims.isEmpty && weeksAdvanced < 3 {
            game.advanceWeek()
            weeksAdvanced += 1
        }

        XCTAssertTrue(game.pendingCustomerClaims.isEmpty)
        XCTAssertEqual(game.finance.customerClaims, claim.compensationCost)
        XCTAssertLessThan(game.stores[0].reputation, reputationBeforeClaim)
        XCTAssertTrue(game.lastReport?.notes.contains { $0.contains("販売後") && $0.contains("メーター改ざん") } == true)
        XCTAssertTrue(game.cityEvents.contains { $0.kind == .customerClaim && !$0.isPositive })
    }

    func testNewGameUsesConstrainedStartingCapital() {
        let game = GameEngine()
        game.resetGame()
        game.startNewGame()

        XCTAssertEqual(game.cash, 7_700)
        XCTAssertEqual(game.debt, 3_000)
        XCTAssertEqual(game.year, 2026)
        XCTAssertEqual(game.month, 1)
        XCTAssertEqual(game.weekOfMonth, 1)
        XCTAssertLessThan(game.cash, 10_000)
    }

    func testFourWeekForecastShowsInventoryCapitalAndAnOperatingRange() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]

        let forecast = game.fourWeekForecast(for: store.id)

        XCTAssertNotNil(forecast)
        XCTAssertGreaterThan(forecast?.inventoryCapital ?? 0, 0)
        XCTAssertGreaterThanOrEqual(forecast?.salesHigh ?? -1, forecast?.salesLow ?? 0)
        XCTAssertGreaterThanOrEqual(forecast?.grossProfitHigh ?? Int.min, forecast?.grossProfitLow ?? Int.max)
        XCTAssertFalse(forecast?.bottleneck.isEmpty ?? true)
    }

    /// 見通しの1週目は実際に来ている客、2週目からは、振れをならした客数に、その週の季節を掛けて数える。
    func testForecastCountsThisWeeksVisitorsAndTheOnesExpectedToComeLater() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        // 2月の3週目から見た後の3週は、2月が1週と3月が2週。
        game.month = 2
        game.weekOfMonth = 3
        var store = game.stores[0]
        let arrivals = game.expectedWeeklyBuyerArrivals(to: store.id)
        let weekly = arrivals.ordinary + arrivals.specialty
        XCTAssertGreaterThan(weekly, 0)
        store.weeklyBuyerArrivals = 0
        let later = game.expectedFourWeekVisits(to: store, weekly: weekly)
        XCTAssertEqual(Double(later), weekly * (1 + 1.12 * 2), accuracy: 0.51)

        // 今週の客足の振れは、後の3週に延ばさない。今週来ている客は、そのまま数える。
        store.weeklyBuyerArrivals = 7
        XCTAssertEqual(game.expectedFourWeekVisits(to: store, weekly: weekly), later + 7)
    }

    /// 見通しの来店は、同じ在庫と方針のまま何度も客を呼んだときの平均と合う。
    func testExpectedArrivalsMatchTheAverageOfTheWeeklyDraws() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        // 4月は季節の倍率が1。
        game.month = 4
        func check(_ message: String) {
            let storeID = game.stores[0].id
            let arrivals = game.expectedWeeklyBuyerArrivals(to: storeID)
            let expected = arrivals.ordinary + arrivals.specialty
            // 客を呼ぶたびに競合の在庫も売れるので、毎回元に戻す。
            let competitors = game.competitors
            let weeks = 150
            let arrived = (0..<weeks).reduce(0) { total, week in
                game.turn = 1_000 + week
                game.competitors = competitors
                game.generateWeeklyCustomerLeads()
                return total + game.buyerLeads(for: storeID).count
            }
            XCTAssertEqual(Double(arrived) / Double(weeks) / expected, 1, accuracy: 0.10, message)
        }
        check("開業したとき")
        game.stores[0].marketPolicy.priorityCategories = [.minivan]
        game.stores[0].marketPolicy.targetPurpose = .family
        check("ミニバンと家族に絞ったとき")
        game.stores[0].inventory = []
        check("在庫がないとき")
    }

    /// 月額を4で割った余りも計上し、1か月の合計を月額にそろえる。4週間の見通しも同じ額を引く。
    func testFourWeeksOfCostsAddUpToTheMonthlyAmounts() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        for amount in [0, 1, 2, 3, 18, 79, 480] {
            let weeks = (1...4).map { week in
                game.weekOfMonth = week
                return game.weeklyShare(ofMonthly: amount)
            }
            XCTAssertEqual(weeks.reduce(0, +), amount)
            XCTAssertLessThanOrEqual(weeks.max()! - weeks.min()!, 1)
        }

        // 償却費は、どの週から数えても、960週で建物と設備の総額になる。
        let total = game.stores[0].type.buildCost + game.stores[0].facilityInvestment
        for turn in [0, 7, 95] {
            game.turn = turn
            XCTAssertEqual(game.depreciationCost(of: game.stores[0], weeks: 960), total)
            let weekly = (turn..<turn + 960).reduce(0) { sum, week in
                game.turn = week
                return sum + game.depreciationCost(of: game.stores[0])
            }
            XCTAssertEqual(weekly, total)
        }

        game.turn = 0
        game.weekOfMonth = 1
        game.stores[0].salesControlMode = .owner
        game.stores[0].advertising = 83
        game.economicState.costPressureIndex = 1.3
        let store = game.stores[0]
        let overhead = game.monthlyOverheadCost(for: store)
        XCTAssertGreaterThan(overhead, store.overheadMonthlyCost)
        let expected = game.monthlyPersonnelCost(for: store) + game.monthlyRent(for: store) + 83 + overhead
        let forecast = try XCTUnwrap(game.fourWeekForecast(for: store.id))
        XCTAssertEqual(
            forecast.expensesAtSalesHigh - forecast.consignmentLoss,
            expected + game.depreciationCost(of: store, weeks: 4)
        )
        XCTAssertEqual(
            forecast.grossProfitHigh + forecast.serviceGrossProfit - forecast.operatingProfitHigh, forecast.expensesAtSalesHigh
        )

        let overheadThisWeek = game.weeklyShare(ofMonthly: overhead)
        var rent = 0, advertising = 0
        for week in 0..<4 {
            game.advanceWeek()
            let report = try XCTUnwrap(game.lastReport)
            if week == 0 { XCTAssertEqual(report.fixedCosts, overheadThisWeek) }
            rent += report.rent
            advertising += report.advertising
        }
        XCTAssertEqual(rent, game.monthlyRent(for: store))
        XCTAssertEqual(advertising, 83)
    }

    /// 利息も月の額を4週に割り振る。少ない借入でも0にならず、会社全体の見通しも同じ額を引く。
    func testFourWeeksOfInterestAddUpToTheMonth() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        for debt in [0, 500, 3_000, 8_600] {
            game.debt = debt
            let monthly = game.monthlyInterest(on: debt)
            XCTAssertEqual(Double(monthly), Double(debt) * game.effectiveAnnualBorrowingRatePercent / 1_200, accuracy: 0.501)
            XCTAssertEqual((1...4).reduce(0) { sum, week in
                game.weekOfMonth = week
                return sum + game.weeklyShare(ofMonthly: monthly)
            }, monthly)
            let store = try XCTUnwrap(game.fourWeekForecast(for: game.stores[0].id))
            XCTAssertEqual(store.ordinaryProfitHigh - game.companyFourWeekForecast.ordinaryProfitHigh, monthly)
        }
        XCTAssertGreaterThan(game.monthlyInterest(on: 500), 0)

        game.debt = 3_000
        game.weekOfMonth = 1
        let expected = game.weeklyShare(ofMonthly: game.monthlyInterest(on: 3_000))
        game.advanceWeek()
        XCTAssertEqual(game.lastReport?.interest, expected)
    }

    /// 競合も、広告費と設備費の月額を4週ですべて払う。
    func testCompetitorsPayTheirWholeMonthlyCosts() {
        let game = GameEngine()
        game.resetGame()
        var branch = game.competitors[0].branches[0]
        branch.advertising = 83
        branch.facilities = [.kidsSpace, .importLounge]
        let paid = (1...4).reduce(0) { sum, week in
            game.weekOfMonth = week
            return sum + game.competitorWeeklyCost(of: branch, activeCampaigns: 1)
        }
        let facilities = StoreFacility.kidsSpace.monthlyCost + StoreFacility.importLounge.monthlyCost
        XCTAssertEqual(paid, 83 + facilities + (35 + 25) * 4)
    }

    /// 毎回切り捨てると少しずつ減っていくので、四捨五入する。
    func testPopulationAndCompetitorStockCostAreRoundedInsteadOfCutDown() throws {
        let game = GameEngine()
        game.resetGame()
        var notes: [String] = []
        for week in 0..<24 {
            game.turn = week
            let expected = game.districts.enumerated().map { index, district in
                let noise = game.deterministicVariation(seed: week * 31 + index * 9) - 1
                return Double(district.population) * (1 + (district.growthRate - 1) / 52 + noise * 0.0005)
            }
            game.simulateDistrictDynamics(notes: &notes)
            for (district, population) in zip(game.districts, expected) {
                XCTAssertEqual(Double(district.population), population, accuracy: 0.501)
            }
        }

        // 100万円の車が3台ある在庫に、103万円の車を1台足す。平均は100.75万円。
        game.competitors[0].branches[0].inventory = [CompetitorInventoryBucket(
            category: .compact, count: 3, averageCost: 100, averageQuality: 0.8
        )]
        game.addCompetitorInventory(
            competitorIndex: 0, branchIndex: 0, category: .compact, purpose: .general, count: 1,
            unitCost: 103, quality: 0.8, productState: .stock
        )
        let bucket = try XCTUnwrap(game.competitors[0].branches[0].inventory.first)
        XCTAssertEqual(bucket.count, 4)
        XCTAssertEqual(bucket.averageCost, 101)
    }

    /// 歩合は、社員が売ると見込む分だけ引く。
    func testForecastSubtractsTheCommissionOnCarsSoldByStaff() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        game.stores[0].employees = [StoreEmployee(
            name: "販売", salesSkill: 80, procurementSkill: 50, serviceSkill: 50,
            monthlySalary: 40, commissionRate: 14, assignment: .sales
        )]
        game.stores[0].weeklyBuyerArrivals = 20
        func forecast(_ mode: OperationControlMode, commissionRate: Int) throws -> FourWeekForecast {
            game.stores[0].salesControlMode = mode
            game.stores[0].employees[0].commissionRate = commissionRate
            return try XCTUnwrap(game.fourWeekForecast(for: game.stores[0].id))
        }

        let paid = try forecast(.employee, commissionRate: 14)
        let unpaid = try forecast(.employee, commissionRate: 0)
        XCTAssertEqual(paid.grossProfitHigh, unpaid.grossProfitHigh)
        let commission = unpaid.operatingProfitHigh - paid.operatingProfitHigh
        XCTAssertGreaterThan(commission, 0)
        XCTAssertEqual(unpaid.endingCashHigh - paid.endingCashHigh, commission)
        // 社長が売る分には付かないので、全部に付けた額より少ない。
        XCTAssertLessThan(commission, paid.grossProfitHigh * 14 / 100)

        XCTAssertEqual(try forecast(.owner, commissionRate: 14), try forecast(.owner, commissionRate: 0))
    }

    /// 1台の粗利は、在庫の平均ではなく、自店が実際に売った車の粗利に寄せる。
    func testForecastFollowsTheGrossProfitOfTheCarsActuallySold() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        game.stores[0].weeklyBuyerArrivals = 20
        func forecast(gross: Int) throws -> FourWeekForecast {
            game.reports = (0..<12).map { _ in weeklyReport(for: store, [sale(at: store, count: 2, gross: gross)]) }
            return try XCTUnwrap(game.fourWeekForecast(for: store.id))
        }
        let thin = try forecast(gross: 40)
        let thick = try forecast(gross: 160)
        XCTAssertEqual(thin.salesHigh, thick.salesHigh)
        let gap = Double(thick.grossProfitAtSalesHigh - thin.grossProfitAtSalesHigh) / Double(thin.salesHigh)
        XCTAssertGreaterThan(gap, 60)
        XCTAssertLessThan(gap, 120)
        // 幅には、台数の幅のほかに、車ごとの粗利の振れも入る。
        XCTAssertGreaterThan(thin.grossProfitHigh, thin.grossProfitAtSalesHigh)
    }

    /// 売れ残りを業者オークションへ出す損は、在庫の台数に応じて利益から引く。
    func testForecastSubtractsTheLossOnConsignedCars() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        game.pendingVehicleTransactions = []
        let store = game.stores[0]
        func forecast(loss: Int) throws -> FourWeekForecast {
            game.reports = (0..<12).map { _ in
                weeklyReport(for: store, [sale(at: store, channel: "AA出品", gross: -loss), purchase(for: store, count: 1)])
            }
            return try XCTUnwrap(game.fourWeekForecast(for: store.id))
        }
        let small = try forecast(loss: 0)
        let large = try forecast(loss: 60)
        XCTAssertGreaterThan(large.consignmentLoss, small.consignmentLoss)
        XCTAssertEqual(large.expensesAtSalesHigh - small.expensesAtSalesHigh, large.consignmentLoss - small.consignmentLoss)
    }

    /// 仕入れを任せた社員が今の指示で買う分は、実績のペースで見込む。社長が自分で買う分は数えない。
    func testForecastCountsThePurchasesLeftToStaff() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        game.stores[0].employees = [StoreEmployee(
            name: "仕入", salesSkill: 50, procurementSkill: 80, serviceSkill: 50,
            monthlySalary: 40, commissionRate: 0, assignment: .procurement
        )]
        game.reports = (0..<12).map { _ in weeklyReport(for: store, [purchase(for: store, count: 2, paid: 100)]) }
        func forecast(_ mode: OperationControlMode) throws -> FourWeekForecast {
            game.stores[0].procurementControlMode = mode
            return try XCTUnwrap(game.fourWeekForecast(for: store.id))
        }
        let staff = try forecast(.employee)
        let owner = try forecast(.owner)
        XCTAssertEqual(staff.plannedPurchases, 8)
        XCTAssertEqual(owner.plannedPurchases, 0)
        XCTAssertGreaterThanOrEqual(staff.salesHigh, owner.salesHigh)
        XCTAssertLessThan(staff.endingCashLow, owner.endingCashLow)
    }

    /// 入庫待ちの車は、仕入れ値の決まった倍率ではなく、店に並べたときの値札で見積もる。
    func testForecastPricesIncomingCarsLikeTheCarsOnDisplay() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let storeID = game.stores[0].id
        game.stores[0].weeklyBuyerArrivals = 20
        let displayed = try XCTUnwrap(game.fourWeekForecast(for: storeID))
        game.inboundShipments = game.stores[0].inventory.map {
            InboundShipment(
                storeID: storeID, source: .auction, modelID: $0.modelID, category: $0.category, count: $0.count,
                unitCost: $0.averageCost, quality: $0.quality, modelYear: $0.modelYear, mileage: $0.mileage,
                condition: $0.condition, acquiredTurn: $0.acquiredTurn, monthsRemaining: 1
            )
        }
        game.stores[0].inventory = []
        let incoming = try XCTUnwrap(game.fourWeekForecast(for: storeID))
        XCTAssertEqual(incoming.estimatedInventoryMarketValue, displayed.estimatedInventoryMarketValue)
        XCTAssertEqual(incoming.inventoryCapital, displayed.inventoryCapital)
    }

    /// 改造するつもりで仕入れた車の「想定粗利」は、工房の見積もりと同じ費用と売値で出す。
    func testPlannedProjectIsRecordedWithTheWorkshopQuote() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        let model = try XCTUnwrap(VehicleCatalog.available(through: 0).first { $0.category == .minivan && !$0.isRareClassic })
        let unit = InventoryBatch(
            modelID: model.id, category: .minivan, count: 1, averageCost: 200, quality: 0.80,
            modelYear: game.year - 3, mileage: 40_000, acquiredTurn: game.turn
        )
        let quote = try XCTUnwrap(game.workshopProjectPreview(for: unit, in: store, kind: .outdoorConversion, grade: .middle))
        game.recordVehicleAcquisition(
            storeID: store.id, source: .auction, modelID: model.id, category: .minivan, count: 1, unitCost: 200,
            cashImpact: 200, modelYear: unit.modelYear, mileage: unit.mileage, quality: unit.quality, arrivalTurn: nil,
            dispositionPlan: .customization(kind: .outdoorConversion, grade: .middle)
        )
        guard case .acquisition(_, _, _, _, _, _, _, _, let detail) = try XCTUnwrap(game.pendingVehicleTransactions.last) else {
            return XCTFail("仕入れの記録がない")
        }
        XCTAssertEqual(detail.expectedCustomizationCost, quote.cost)
        XCTAssertEqual(detail.expectedGrossProfit, quote.projectedSalePrice - 200 - quote.cost)
    }

    /// 企業価値は、直近12週の平均の利益で見る。記録が足りないうちは、ある分だけで平均する。
    func testCompanyValueAveragesTheLastTwelveWeeks() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        func record(_ profits: [Int]) {
            game.reports = profits.map { weeklyReport(for: store, profit: $0, []) }
        }
        record([])
        let assets = game.assessedCompanyValue(latestProfit: 0)
        XCTAssertGreaterThan(assets, 0)
        XCTAssertEqual(game.assessedCompanyValue(latestProfit: 100), assets + 1_800)
        record([20])
        XCTAssertEqual(game.assessedCompanyValue(latestProfit: 100), assets + 1_080)
        // 新しい順に11週分と今週。12週より前の記録は数えない。
        record(Array(repeating: 0, count: 11) + [9_999])
        XCTAssertEqual(game.assessedCompanyValue(latestProfit: 120), assets + 180)
        // 赤字が続いても、資産より低くは見ない。
        record(Array(repeating: -500, count: 11))
        XCTAssertEqual(game.assessedCompanyValue(latestProfit: 100), assets)
    }

    /// 改装を前提にした車は、改装車がたまった店と、同じ車が売れ残っている店では勧めない。普通の在庫は数えない。
    func testProjectPurchasesStopWhenProjectCarsPileUp() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let model = try XCTUnwrap(VehicleCatalog.available(through: 0).first { $0.category == .minivan && !$0.isRareClassic })
        let item = PurchaseCase(
            id: UUID(), storeID: game.stores[0].id, modelID: model.id, category: .minivan, lotCount: 1,
            modelYear: game.year - 3, mileage: 40_000, exterior: 80, interior: 80, mechanical: 80, askingPrice: 100,
            appraisedPrice: 200, repairCost: 0, expectedSalePrice: 400, expectedDays: 20, demand: 1, appraisalAccuracy: 90,
            negotiationAttempts: 0, hiddenIssue: nil, issueRevealed: true, suggestedProjectKind: .camperConversion
        )
        game.stores[0].storePurchasePolicy.minimumGrossProfit = -10_000
        func stock(_ count: Int, plan: InventoryDispositionPlan, weeks: Int = 0) {
            game.stores[0].inventory = [InventoryBatch(
                modelID: model.id, category: .minivan, count: count, averageCost: 200, modelYear: game.year - 3,
                mileage: 40_000, acquiredTurn: game.turn - weeks, dispositionPlan: plan
            )]
        }
        let camper = InventoryDispositionPlan.customization(kind: .camperConversion, grade: nil)
        let limit = GameTuning.Specialty.projectStockLimit
        stock(limit + 2, plan: .retail)
        XCTAssertNotEqual(game.storePurchaseDecision(for: item), .decline)
        stock(limit - 1, plan: camper)
        XCTAssertNotEqual(game.storePurchaseDecision(for: item), .decline)
        stock(limit, plan: camper)
        XCTAssertEqual(game.storePurchaseDecision(for: item), .decline)
        stock(1, plan: .retail, weeks: GameTuning.StaffBuying.similarStockAgedWeeks)
        XCTAssertEqual(game.storePurchaseDecision(for: item), .decline)
    }

    /// 流行で増える持ち込みの件数には上限がある。
    func testTrendRaisesCustomizationOrdersOnlyUpToTheLimit() {
        let game = GameEngine()
        game.resetGame()
        func orders(_ trend: Double) -> Double {
            game.expectedCustomizationOrders(
                for: .camper, in: .suburb, weeklyBuyers: 4, readiness: 0.5, trend: trend, tier: 0
            )
        }
        XCTAssertGreaterThan(orders(1.2), orders(1))
        XCTAssertEqual(orders(3.8), orders(GameTuning.Specialty.orderTrendMaximum))
    }

    /// 店長のいない店では、仕入れ担当が4週ごとに、売れ残った車を1台だけ業者オークションへ出す。
    func testBuyerConsignsOneAgedCarWhenThereIsNoManager() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        game.cash = 100_000
        game.turn = 40
        game.auctionConsignments = []
        let weeks = GameTuning.StaffBuying.agedStockWeeks
        let model = VehicleCatalog.available(through: 0).first { $0.category == .compact && !$0.isRareClassic }!
        game.stores[0].inventory = [weeks + 4, weeks, weeks - 1].map {
            InventoryBatch(
                modelID: model.id, category: .compact, count: 1, averageCost: 100, modelYear: game.year - 3,
                mileage: 40_000, acquiredTurn: game.turn - $0
            )
        }
        let oldest = game.stores[0].inventory[0].id
        game.stores[0].procurementControlMode = .employee
        var notes: [String] = []
        // 仕入れ担当がいなければ、何も出さない。
        game.stores[0].employees = []
        game.resolveAutomaticProcurement(for: 0, notes: &notes)
        XCTAssertTrue(game.auctionConsignments.isEmpty)

        game.stores[0].employees = [StoreEmployee(
            name: "仕入れ担当", salesSkill: 50, procurementSkill: 60, serviceSkill: 50, monthlySalary: 30, assignment: .procurement
        )]
        game.turn = 41
        game.resolveAutomaticProcurement(for: 0, notes: &notes)
        XCTAssertTrue(game.auctionConsignments.isEmpty)
        game.turn = 40
        game.resolveAutomaticProcurement(for: 0, notes: &notes)
        XCTAssertEqual(game.auctionConsignments.count, 1)
        XCTAssertFalse(game.stores[0].inventory.contains { $0.id == oldest })
    }

    /// カスタム工房の試算は、離れた一般の客の分だけ売れ残る車の、出品の損も引く。
    func testSpecialtyForecastCountsTheLossOnDisplacedCars() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        func loss() throws -> (cost: Int, sales: Double) {
            let forecast = try XCTUnwrap(game.specialtyForecast(storeID: store.id, shop: .sports, stock: 4, technicians: 1))
            return (forecast.growth.consignmentLoss, forecast.lostMonthlySales)
        }
        let changing = try loss()
        game.stores[0].marketPolicy = game.focused(store.marketPolicy, on: .sports)
        let focused = try loss()
        XCTAssertGreaterThan(changing.sales, 0)
        XCTAssertEqual(focused.sales, 0)
        XCTAssertGreaterThan(changing.cost, focused.cost)
    }

    /// 投資の試算に使う台数、出品の損、クレーム費は、売買の記録から数え、短い記録には目安を混ぜる。
    func testInvestmentForecastLearnsFromTheRecordedWeeks() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        game.pendingVehicleTransactions = []
        XCTAssertEqual(game.stockFillRate, GameTuning.InvestmentForecast.stockFillRate, accuracy: 0.001)
        XCTAssertEqual(game.consignmentLossPerStockedCar, GameTuning.InvestmentForecast.consignmentLossPerStockedCar, accuracy: 0.001)
        XCTAssertEqual(game.claimCostPerSale, GameTuning.InvestmentForecast.claimCostPerSale, accuracy: 0.001)

        // 今は4台。先週は店頭と出品で1台ずつ売れ、前の週に落札した3台が着いた。先週落札した2台は、まだ着いていない。
        XCTAssertEqual(store.inventoryCount, 4)
        game.reports = [
            weeklyReport(for: store, claims: 12, [
                sale(at: store), sale(at: store, channel: "AA出品", gross: -30), purchase(for: store, count: 2, arrivalTurn: 9)
            ]),
            weeklyReport(for: store, [purchase(for: store, count: 1), purchase(for: store, count: 3, arrivalTurn: 8)]),
            weeklyReport(for: store, [])
        ]
        XCTAssertEqual(game.recentStockLevels(weeks: 12), [4, 3, 2])
        XCTAssertEqual(game.recentStockLevels(weeks: 2), [4, 3])

        // 3週の記録に、目安を4週分混ぜる。
        let filled = 9 / Double(store.type.capacity)
        XCTAssertEqual(game.stockFillRate, (filled + GameTuning.InvestmentForecast.stockFillRate * 4) / 7, accuracy: 0.001)
        XCTAssertEqual(
            game.consignmentLossPerStockedCar,
            (30 * 4 + GameTuning.InvestmentForecast.consignmentLossPerStockedCar * 12) / 21, accuracy: 0.001
        )
        let guideSales = 4.0 / 3
        XCTAssertEqual(
            game.claimCostPerSale,
            (12 + GameTuning.InvestmentForecast.claimCostPerSale * guideSales) / (1 + guideSales), accuracy: 0.001
        )
    }

    /// 出店の試算は、店で毎月かかる費用と、売れるごとにかかる費用を全部引く。
    func testOpeningForecastSubtractsEveryCostOfTheNewStore() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        game.cash = 100_000
        let plot = try XCTUnwrap(game.openingCandidates(
            type: .small, mode: .lease, stock: 12, hiresSalesperson: false, hiresManager: false
        ).first?.plot)
        func forecast(staffed: Bool) throws -> GrowthForecast {
            try XCTUnwrap(game.openingForecast(
                on: plot, type: .small, mode: .lease, stock: 12, hiresSalesperson: staffed, hiresManager: staffed
            ))
        }

        let alone = try forecast(staffed: false)
        XCTAssertEqual(alone.addedStock, 12)
        XCTAssertEqual(alone.expectedStock, Int((12 * game.stockFillRate).rounded()))
        XCTAssertEqual(alone.interest, 0)
        XCTAssertEqual(alone.commission, 0, accuracy: 0.001)
        XCTAssertEqual(alone.consignmentLoss, Int((Double(alone.expectedStock) * game.consignmentLossPerStockedCar).rounded()))
        XCTAssertGreaterThan(alone.claims, 0)

        let staffed = try forecast(staffed: true)
        XCTAssertGreaterThan(staffed.payroll, 0)
        XCTAssertGreaterThan(staffed.commission, 0)
        for item in [alone, staffed] {
            let fixed = item.premisesCost + item.payroll + item.advertising + item.interest + item.consignmentLoss
            XCTAssertEqual(item.monthlyCostIncrease, fixed)
            XCTAssertEqual(
                item.expected.monthlyGain, Int((item.addedMonthlyGross - item.commission - item.claims).rounded()) - fixed
            )
            XCTAssertLessThanOrEqual(item.pessimistic.monthlyGain, item.expected.monthlyGain)
            XCTAssertLessThanOrEqual(item.expected.monthlyGain, item.optimistic.monthlyGain)
        }

        // 手元の現金で足りなければ、借りる分の利息も引く。
        game.cash = 0
        let borrowed = try forecast(staffed: false)
        XCTAssertGreaterThan(borrowed.interest, 0)
        XCTAssertEqual(alone.expected.monthlyGain - borrowed.expected.monthlyGain, borrowed.interest)
    }

    /// 新しい店の1台の粗利は、記録の売値をその店の値札に直し、社長が売る分だけ値引きを引く。
    func testNewStoreIsEstimatedWithItsOwnPricesAndSellers() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        let district = try XCTUnwrap(game.plot(id: store.plotID)?.district)
        let plot = try XCTUnwrap(game.plots.first {
            guard $0.district == district, $0.development == nil, case .available = $0.occupant else { return false }
            return game.footprintPlots(startingAt: $0, type: .small, mode: .lease).count == StoreType.small.requiredGridCells
        })
        // 値札300万円の車を、社長が3%引いて売った。
        game.reports = [weeklyReport(for: store, (0..<3).map { _ in sale(at: store, price: 291, gross: 80) })]
        func gross(staffed: Bool) throws -> Int {
            let forecast = try XCTUnwrap(game.openingForecast(
                on: plot, type: .small, mode: .lease, stock: 12, hiresSalesperson: staffed, hiresManager: staffed
            ))
            XCTAssertTrue(forecast.usesRecordedGross)
            return forecast.grossPerCar
        }

        XCTAssertEqual(try gross(staffed: false), 80)
        // 社員の値引きは、初めは社長と同じ3%まで。だれが売っても、1台の粗利の見込みは変わらない。
        XCTAssertEqual(try gross(staffed: true), 80)

        // 今の店だけが高めの値札なら、相場どおりに売る新しい店の粗利は、その分だけ低い。
        game.stores[0].priceIndex = 1.1
        XCTAssertLessThan(try gross(staffed: false), 80)
    }

    /// 改装車は、改装費を回収したうえで、等級の上乗せと用途に合う客の高い売値がつく。
    func testSpecialtyForecastSellsConvertedCarsLikeTheWorkshopQuote() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        let opening = try XCTUnwrap(game.openingCandidates(
            type: .small, mode: .lease, stock: 12, hiresSalesperson: false, hiresManager: false
        ).first?.forecast)
        for shop in [SpecialtyShop.outdoor, .work, .camper] where shop.facility.minimumGridCells <= store.plotIDs.count {
            let forecast = try XCTUnwrap(game.specialtyForecast(storeID: store.id, shop: shop, stock: 4, technicians: 1))
            XCTAssertGreaterThan(forecast.saleGross, opening.grossPerCar, shop.name)
            XCTAssertEqual(forecast.growth.commission, 0, accuracy: 0.001, shop.name)
            XCTAssertLessThan(forecast.growth.expectedStock, forecast.growth.addedStock, shop.name)
        }
    }

    /// 流行は半年で終わるので、流行中の高い代金や売値が続くとは見込まない。
    func testSpecialtyForecastLeavesOutPassingTrends() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        func forecast() throws -> SpecialtyForecast {
            try XCTUnwrap(game.specialtyForecast(storeID: store.id, shop: .sports, stock: 4, technicians: 1))
        }
        game.turn = 60
        game.segmentTrends = []
        let usual = try forecast()
        game.segmentTrends = [SegmentTrend(
            kind: .motorsportBoom, districts: Set(DistrictKind.allCases), categories: [.sports],
            startTurn: 50, peakWeeks: 12, peakMultiplier: 3.5
        )]
        let booming = try forecast()
        XCTAssertEqual(booming.orderGross, usual.orderGross)
        XCTAssertEqual(booming.saleGross, usual.saleGross)
        XCTAssertEqual(booming.afterCertification, usual.afterCertification)
    }

    /// 認定までと認定後を分け、方針の変更で離れる一般の客の粗利を引く。回収期間には認定までの期間も入る。
    func testSpecialtyForecastSeparatesTheTimeBeforeCertification() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        func forecast() throws -> SpecialtyForecast {
            try XCTUnwrap(game.specialtyForecast(storeID: store.id, shop: .sports, stock: 4, technicians: 1))
        }
        let changing = try forecast()
        XCTAssertLessThan(changing.beforeCertification.monthlyGain, changing.afterCertification.monthlyGain)
        XCTAssertEqual(changing.afterCertification.monthlyGain, changing.growth.expected.monthlyGain)
        XCTAssertGreaterThan(changing.lostMonthlySales, 0)
        XCTAssertGreaterThan(changing.lostMonthlyGross, 0)
        let weeks = try XCTUnwrap(changing.weeksToCertification)
        XCTAssertGreaterThan(weeks, 0)
        let gains = (before: changing.beforeCertification.monthlyGain, after: changing.afterCertification.monthlyGain)
        if gains.after > 0, let months = changing.growth.expected.paybackMonths {
            XCTAssertGreaterThanOrEqual(months, (changing.growth.investment + gains.after - 1) / gains.after)
        }

        // もう専門の方針なら、離れる客はいない。
        game.stores[0].marketPolicy = game.focused(store.marketPolicy, on: .sports)
        let focused = try forecast()
        XCTAssertEqual(focused.lostMonthlySales, 0)
        XCTAssertEqual(focused.lostMonthlyGross, 0)
    }

    /// 業者オークションへの出品は、店頭の客に売れたわけではないので、成約率に数えない。
    func testInvestmentForecastIgnoresConsignedCarsInTheCloseRate() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let store = game.stores[0]
        let plot = try XCTUnwrap(game.openingCandidates(
            type: .small, mode: .lease, stock: 12, hiresSalesperson: false, hiresManager: false
        ).first?.plot)
        func forecast(consigned: Int) -> GrowthForecast? {
            // 出品した分だけ仕入れて、在庫の台数は変えない。
            game.reports = (0..<12).map { _ in
                weeklyReport(for: store, [
                    sale(at: store), sale(at: store, count: consigned, channel: "AA出品", gross: 0), purchase(for: store, count: 1 + consigned)
                ])
            }
            return game.openingForecast(
                on: plot, type: .small, mode: .lease, stock: 12, hiresSalesperson: false, hiresManager: false
            )
        }
        let retailOnly = try XCTUnwrap(forecast(consigned: 0))
        XCTAssertGreaterThan(retailOnly.addedMonthlySales, 0)
        XCTAssertEqual(forecast(consigned: 5), retailOnly)
    }

    /// 販売後クレームは、起きるまでプレイヤーに知らせない。見通しからも分からないようにする。
    func testForecastDoesNotRevealScheduledClaims() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .family)
        let storeID = game.stores[0].id
        let before = try XCTUnwrap(game.fourWeekForecast(for: storeID))
        game.pendingCustomerClaims.append(PendingCustomerClaim(
            id: UUID(), customerID: UUID(), storeID: storeID, vehicleName: "", issue: .repairedHistory,
            salePrice: 200, compensationCost: 40, dueTurn: game.turn + 1
        ))
        XCTAssertEqual(game.fourWeekForecast(for: storeID), before)
    }

    func testCashCrisisAllowsOneRecoveryWeekBeforeGameOver() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        game.cash = -100_000

        game.advanceWeek()

        XCTAssertEqual(game.financialDistressWeeks, 1)
        XCTAssertFalse(game.gameOver)
        XCTAssertNotNil(game.financialDistressMessage)

        game.advanceWeek()

        XCTAssertEqual(game.financialDistressWeeks, 2)
        XCTAssertTrue(game.gameOver)
    }

    func testCashRecoveryClearsFinancialDistress() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        game.cash = -100_000
        game.advanceWeek()
        XCTAssertEqual(game.financialDistressWeeks, 1)

        game.cash = 5_000
        game.advanceWeek()

        XCTAssertEqual(game.financialDistressWeeks, 0)
        XCTAssertFalse(game.gameOver)
    }

    func testFinancialDistressLowersTheAvailableCreditLimit() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game, plan: .discount)
        let healthyLimit = game.borrowingLimit

        game.financialDistressWeeks = 1

        XCTAssertEqual(game.creditRating, "C")
        XCTAssertEqual(game.borrowingLimit, healthyLimit * 3 / 4)
    }

    func testMarketProductKindsSeparateStandardNichesAndCollectorCars() {
        XCTAssertEqual(MarketProductKind.resolve(productState: .stock, isRareClassic: false), .standard)
        XCTAssertEqual(MarketProductKind.resolve(productState: .serviced, isRareClassic: false), .standard)
        XCTAssertEqual(MarketProductKind.resolve(productState: .repaired, isRareClassic: false), .repaired)
        XCTAssertEqual(MarketProductKind.resolve(productState: .refurbished, isRareClassic: false), .refurbished)
        XCTAssertEqual(MarketProductKind.resolve(productState: .camper, isRareClassic: false), .camper)
        XCTAssertEqual(MarketProductKind.resolve(productState: .refurbished, isRareClassic: true), .collector)
    }

    func testNicheOpportunityHasLessDemandAndCanBeBlueOcean() {
        let game = GameEngine()
        game.resetGame(simulationSeed: 7)
        startPlayableGame(game)
        let store = game.stores[0]
        let district = game.plot(id: store.plotID)!.district
        for competitorIndex in game.competitors.indices {
            for branchIndex in game.competitors[competitorIndex].branches.indices
            where game.plot(id: game.competitors[competitorIndex].branches[branchIndex].plotID)?.district == district {
                game.competitors[competitorIndex].branches[branchIndex].inventory.removeAll()
            }
        }

        let reports = game.segmentOpportunityReports(storeID: store.id, district: district)
        let outdoor = try! XCTUnwrap(reports.first {
            $0.key.productKind == .outdoor && $0.key.category == .suv
        })
        let standard = try! XCTUnwrap(reports.first {
            $0.key.productKind == .standard && $0.key.category == .suv
        })

        XCTAssertGreaterThanOrEqual(outdoor.fourWeekDemand.lowerBound, 1)
        XCTAssertLessThan(outdoor.fourWeekDemand.upperBound, standard.fourWeekDemand.upperBound)
        XCTAssertEqual(outdoor.competingInventory, 0...0)
        XCTAssertEqual(outdoor.status, .blueOcean)
    }

    func testDistrictSpecialtyReportsUseOnlyCustomFocusedProductKinds() {
        let game = GameEngine()
        game.resetGame(simulationSeed: 71)
        startPlayableGame(game)
        let store = game.stores[0]
        let district = game.plot(id: store.plotID)!.district

        let reports = game.districtSpecialtyReports(
            storeID: store.id,
            district: district
        )
        let productKinds = Set(reports.map(\.productKind))

        XCTAssertEqual(productKinds, [
            .camper,
            .workCargo,
            .outdoor,
            .collector,
            .sportTuned,
            .welfare,
            .mobileSales, .kitchenCar
        ])
        XCTAssertFalse(productKinds.contains(.standard))
        XCTAssertFalse(productKinds.contains(.repaired))
        XCTAssertFalse(productKinds.contains(.refurbished))
    }

    func testDistrictSpecialtyReportsCountInventoryQueueAndTargetPolicyInDistrict() {
        let game = GameEngine()
        game.resetGame(simulationSeed: 73)
        startPlayableGame(game)
        let store = game.stores[0]
        let district = game.plot(id: store.plotID)!.district

        for competitorIndex in game.competitors.indices {
            game.competitors[competitorIndex].segmentTargetShare = [:]
            for branchIndex in game.competitors[competitorIndex].branches.indices {
                game.competitors[competitorIndex].branches[branchIndex].inventory.removeAll()
                game.competitors[competitorIndex].branches[branchIndex].productizationQueue.removeAll()
            }
        }

        let localCompetitorIndex = try! XCTUnwrap(
            game.competitors.indices.first { competitorIndex in
                game.competitors[competitorIndex].branches.contains {
                    game.plot(id: $0.plotID)?.district == district
                }
            }
        )
        let localBranchIndex = try! XCTUnwrap(
            game.competitors[localCompetitorIndex].branches.firstIndex {
                game.plot(id: $0.plotID)?.district == district
            }
        )
        let remoteLocation = try! XCTUnwrap(
            game.competitors.enumerated().compactMap { competitorIndex, competitor in
                competitor.branches.enumerated().first {
                    game.plot(id: $0.element.plotID)?.district != district
                }.map { (competitorIndex, $0.offset) }
            }.first
        )

        let camperInventory = CompetitorInventoryBucket(
            category: .minivan,
            purpose: .camper,
            count: 2,
            averageCost: 180,
            averageQuality: 0.82,
            productState: .camper,
            marketProductKind: .camper,
            productGrade: .middle
        )
        game.competitors[remoteLocation.0].branches[remoteLocation.1].inventory = [
            camperInventory
        ]

        var camper = try! XCTUnwrap(
            game.districtSpecialtyReports(storeID: store.id, district: district)
                .first { $0.productKind == .camper }
        )
        XCTAssertTrue(camper.isAbsent)
        XCTAssertEqual(camper.competitorBranchCount, 0)

        game.competitors[localCompetitorIndex].branches[localBranchIndex].inventory = [
            camperInventory
        ]
        camper = try! XCTUnwrap(
            game.districtSpecialtyReports(storeID: store.id, district: district)
                .first { $0.productKind == .camper }
        )
        XCTAssertEqual(camper.competitorBranchCount, 1)
        XCTAssertEqual(camper.competitorNames, [
            game.competitors[localCompetitorIndex].name
        ])
        XCTAssertEqual(game.districtSpecialtyBranchCount(in: district), 1)

        game.competitors[localCompetitorIndex].branches[localBranchIndex].inventory = []
        game.competitors[localCompetitorIndex].branches[localBranchIndex].productizationQueue = [
            CompetitorProductizationOrder(
                category: .minivan,
                purpose: .camper,
                productState: .camper,
                marketProductKind: .camper,
                productGrade: .middle,
                count: 1,
                unitCost: 240,
                quality: 0.86,
                outsourced: false,
                outsourcePartner: nil,
                weeksRemaining: 2
            )
        ]
        camper = try! XCTUnwrap(
            game.districtSpecialtyReports(storeID: store.id, district: district)
                .first { $0.productKind == .camper }
        )
        XCTAssertEqual(camper.competitorBranchCount, 1)

        game.competitors[localCompetitorIndex].branches[localBranchIndex].productizationQueue = []
        let camperKey = MarketSegmentKey(
            district: district,
            category: .minivan,
            purpose: .camper,
            productKind: .camper
        )
        game.competitors[localCompetitorIndex].segmentTargetShare[camperKey] = 0.25
        camper = try! XCTUnwrap(
            game.districtSpecialtyReports(storeID: store.id, district: district)
                .first { $0.productKind == .camper }
        )
        XCTAssertEqual(camper.competitorBranchCount, 1)

        let camperOpportunities = game.segmentOpportunityReports(
            storeID: store.id,
            district: district
        ).filter { $0.key.productKind == .camper }
        XCTAssertEqual(
            camper.fourWeekDemand,
            camperOpportunities.reduce(0) {
                $0 + $1.fourWeekDemand.lowerBound
            }...camperOpportunities.reduce(0) {
                $0 + $1.fourWeekDemand.upperBound
            }
        )
    }

    func testOutsourcedServiceHasNoBayOrWeeklyPartnerLimit() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities = []
        game.stores[0].employees = []
        let storeID = game.stores[0].id
        let batches = (0..<4).map { offset in
            InventoryBatch(
                modelID: "hokuto-ridge",
                category: .suv,
                count: 1,
                averageCost: 80,
                quality: 0.52,
                modelYear: 2022,
                mileage: 90_000 + offset * 1_000,
                acquiredTurn: game.turn,
                condition: VehicleConditionProfile(exterior: 55, interior: 54, mechanical: 42),
                fault: .minor
            )
        }
        game.stores[0].inventory = batches

        for batch in batches {
            let preview = try! XCTUnwrap(game.workshopProjectPreview(
                storeID: storeID,
                inventoryID: batch.id,
                kind: .repair,
                fulfillment: .outsourced
            ))
            XCTAssertEqual(preview.finalCostRate, 100)
            XCTAssertTrue(game.startWorkshopProject(
                storeID: storeID,
                inventoryID: batch.id,
                kind: .repair,
                fulfillment: .outsourced
            ))
        }
        XCTAssertEqual(game.stores[0].weeklyWorkshopLabor, 0)
        XCTAssertEqual(game.stores[0].inventory.filter {
            $0.workshopProject?.kind == .repair
                && $0.workshopProject?.outsourced == true
        }.count, batches.count)
    }

    func testOutsourcedCustomizationsHaveNoBayOrWeeklyPartnerLimit() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities = []
        game.stores[0].employees = []
        let storeID = game.stores[0].id
        let batches = (0..<5).map { offset in
            InventoryBatch(
                modelID: "hokuto-ridge",
                category: .suv,
                count: 1,
                averageCost: 180,
                quality: 0.72,
                modelYear: 2024,
                mileage: 40_000 + offset * 1_000,
                acquiredTurn: game.turn
            )
        }
        game.stores[0].inventory = batches

        for batch in batches {
            let preview = try! XCTUnwrap(game.workshopProjectPreview(
                storeID: storeID,
                inventoryID: batch.id,
                kind: .outdoorConversion,
                fulfillment: .outsourced
            ))
            XCTAssertEqual(preview.finalCostRate, 100)
            XCTAssertTrue(game.startWorkshopProject(
                storeID: storeID,
                inventoryID: batch.id,
                kind: .outdoorConversion,
                fulfillment: .outsourced
            ))
        }

        XCTAssertEqual(game.stores[0].customizationBays, 0)
        XCTAssertEqual(game.stores[0].inventory.filter {
            $0.workshopProject?.kind == .outdoorConversion
                && $0.workshopProject?.outsourced == true
        }.count, batches.count)
    }

    func testUpcomingTrendIsSignaledFiveWeeksAheadWithoutAnExactStart() throws {
        let game = GameEngine()
        game.resetGame(simulationSeed: 19)
        startPlayableGame(game)
        let storeID = game.stores[0].id
        let district = game.plot(id: game.stores[0].plotID)!.district
        game.stores[0].employees = []
        func scheduleTrend(in weeks: Int) {
            game.segmentTrends = [SegmentTrend(
                kind: .outdoorBoom,
                districts: [district],
                categories: [.suv, .pickup, .minivan],
                startTurn: game.turn + weeks,
                peakWeeks: 8,
                peakMultiplier: 2.1
            )]
        }

        scheduleTrend(in: 6)
        XCTAssertNil(game.trendSignal(for: .outdoor, storeID: storeID))

        scheduleTrend(in: 5)
        let signal = try XCTUnwrap(game.trendSignal(for: .outdoor, storeID: storeID))
        XCTAssertEqual(signal.kind, .outdoorBoom)
        XCTAssertEqual(signal.startRange, game.turn + 3...game.turn + 7)
        XCTAssertNil(game.trendSignal(for: .camper, storeID: storeID), "起きていない流行は知らせない")
    }

    func testMarketPivotKeepsAssetsAndUsesTwoWeekRecognitionRamp() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.stores[0].facilities.insert(.serviceWorkshop)
        game.stores[0].employees = [StoreEmployee(
            name: "残留整備士",
            salesSkill: 50,
            procurementSkill: 65,
            serviceSkill: 80,
            monthlySalary: 50,
            assignment: .service
        )]
        game.stores[0].expertise.productization[.repair] = 22
        var changed = game.stores[0]
        changed.marketPolicy = StoreMarketPolicy(
            priorityCategories: [.pickup],
            targetPurpose: .work,
            acceptedConditions: [.normal, .rough, .faulty]
        )
        game.updateStore(changed)

        game.advanceWeek()
        XCTAssertEqual(game.stores[0].marketPolicy.targetPurpose, .work)
        XCTAssertEqual(game.stores[0].marketRepositioningWeeks, 2)
        XCTAssertTrue(game.stores[0].facilities.contains(.serviceWorkshop))
        XCTAssertEqual(game.stores[0].employees.first?.name, "残留整備士")
        XCTAssertEqual(game.stores[0].expertise.productization[.repair], 22)

        game.advanceWeek()
        XCTAssertEqual(game.stores[0].marketRepositioningWeeks, 1)
        game.advanceWeek()
        XCTAssertEqual(game.stores[0].marketRepositioningWeeks, 0)
    }

    func testVintageAndNeoClassicSportsAreDisjointAndVintageEndsBy1970() {
        let vintageIDs = Set(VehicleCatalog.rareClassics.map(\.id))
        let neoClassicIDs = Set(VehicleCatalog.all.filter(\.isNeoClassicSport).map(\.id))

        XCTAssertEqual(vintageIDs.count, 5)
        XCTAssertEqual(neoClassicIDs.count, 6)
        XCTAssertTrue(vintageIDs.isDisjoint(with: neoClassicIDs))
        XCTAssertTrue(VehicleCatalog.rareClassics.allSatisfy {
            ($0.classicProductionYears?.upperBound ?? Int.max) <= 1970
        })
        XCTAssertTrue(VehicleCatalog.rareClassics.allSatisfy { !$0.isSportTuningBase || $0.isRareClassic })
    }

    func testNewSpecialtyPackagesExposePlannedCostsWorkAndProfitableValue() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities.insert(.customWorkshop)
        game.stores[0].employees.append(StoreEmployee(
            name: "専門整備士", salesSkill: 45, procurementSkill: 55,
            serviceSkill: 90,
            monthlySalary: 55, assignment: .service
        ))
        let storeID = game.stores[0].id
        let specifications: [(WorkshopProjectKind, VehicleCategory, Double, Int)] = [
            (.streetTuning, .sports, 0.22, 18),
            (.driftTuning, .sports, 0.38, 24),
            (.circuitTuning, .sports, 0.55, 30),
            (.liftSeatConversion, .compact, 0.22, 18),
            (.wheelchairConversion, .minivan, 0.40, 22),
            (.mobileSalesConversion, .pickup, 0.30, 22),
            (.kitchenCarConversion, .pickup, 0.60, 30)
        ]

        let district = try XCTUnwrap(game.plot(id: game.stores[0].plotID)?.district)
        for (kind, category, costRate, requiredWork) in specifications {
            let model = try XCTUnwrap(VehicleCatalog.all.first {
                $0.category == category && !$0.isRareClassic
            })
            let batch = InventoryBatch(
                modelID: model.id,
                category: category,
                count: 1,
                // 年式と走行距離を反映した業者間相場で仕入れる。
                averageCost: game.vehicleWholesaleValue(
                    modelID: model.id, category: category, modelYear: game.year - 4,
                    mileage: 52_000, quality: 0.74, in: district
                ),
                quality: 0.74,
                modelYear: game.year - 4,
                mileage: 52_000,
                acquiredTurn: game.turn
            )
            game.stores[0].inventory = [batch]
            let baseline = try XCTUnwrap(game.manualSaleQuote(storeID: storeID, inventoryID: batch.id), kind.name)
            let preview = try XCTUnwrap(game.workshopProjectPreview(
                storeID: storeID,
                inventoryID: batch.id,
                kind: kind,
                fulfillment: .inHouse
            ), kind.name)
            let minimumCost: Int = switch kind {
            case .streetTuning: 70
            case .driftTuning: 120
            case .circuitTuning: 180
            case .liftSeatConversion: 65
            case .wheelchairConversion: 110
            case .mobileSalesConversion: 90
            case .kitchenCarConversion: 170
            default: 0
            }
            let rawCost = max(minimumCost, Int(Double(model.referenceRetailPrice) * costRate))
            let partner = OutsourcePartnerKind.partner(for: kind)
            XCTAssertEqual(
                preview.outsourceBaselineCost,
                Int((Double(rawCost) * partner.costMultiplier).rounded()),
                kind.name
            )
            XCTAssertEqual(
                preview.requiredWork,
                requiredWork,
                kind.name
            )
            XCTAssertGreaterThanOrEqual(
                preview.estimatedWeeks,
                kind.completionInspectionWeeks + 1,
                kind.name
            )
            XCTAssertLessThanOrEqual(
                preview.estimatedWeeks,
                4,
                kind.name
            )
            XCTAssertGreaterThan(
                preview.projectedSalePrice,
                batch.averageCost + preview.cost,
                kind.name
            )
            XCTAssertGreaterThan(
                preview.projectedSalePrice - batch.averageCost - preview.cost,
                baseline.grossProfit,
                kind.name
            )
            XCTAssertEqual(kind.productState?.purpose, MarketProductKind.resolve(
                productState: kind.productState ?? .stock,
                isRareClassic: false
            ).customerPurpose)
        }

        let vintage = try XCTUnwrap(VehicleCatalog.rareClassics.first)
        let vintageBatch = InventoryBatch(
            modelID: vintage.id,
            category: vintage.category,
            count: 1,
            averageCost: vintage.baseWholesalePrice,
            quality: 0.60,
            modelYear: vintage.classicProductionYears!.upperBound,
            mileage: 80_000,
            acquiredTurn: game.turn
        )
        game.stores[0].inventory = [vintageBatch]
        XCTAssertNil(game.workshopProjectPreview(
            storeID: storeID,
            inventoryID: vintageBatch.id,
            kind: .streetTuning
        ))
    }

    func testSpecialtyGradesScaleCostPriceAndSupportIncrementalUpgrades() throws {
        let game = GameEngine()
        game.resetGame(simulationSeed: 301)
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities.insert(.customWorkshop)
        game.stores[0].employees = [StoreEmployee(
            name: "グレード担当", salesSkill: 50, procurementSkill: 60,
            serviceSkill: 90,
            monthlySalary: 55, assignment: .service
        )]
        let storeID = game.stores[0].id
        let district = try XCTUnwrap(game.plot(id: game.stores[0].plotID)?.district)
        let batch = InventoryBatch(
            modelID: "hokuto-ridge",
            category: .suv,
            count: 1,
            averageCost: 220,
            quality: 0.76,
            modelYear: game.year - 3,
            mileage: 42_000,
            acquiredTurn: game.turn
        )
        game.stores[0].inventory = [batch]
        game.segmentTrends = [SegmentTrend(
            kind: .outdoorBoom,
            districts: [district],
            categories: [.suv],
            startTurn: game.turn - 6,
            rampWeeks: 6,
            peakWeeks: 12,
            decayWeeks: 6,
            peakMultiplier: 3.4
        )]

        let low = try XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID, inventoryID: batch.id, kind: .outdoorConversion,
            grade: .low, fulfillment: .inHouse
        ))
        let middle = try XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID, inventoryID: batch.id, kind: .outdoorConversion,
            grade: .middle, fulfillment: .inHouse
        ))
        let high = try XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID, inventoryID: batch.id, kind: .outdoorConversion,
            grade: .high, fulfillment: .inHouse
        ))

        XCTAssertEqual(low.grade, .low)
        XCTAssertEqual(middle.grade, .middle)
        XCTAssertEqual(high.grade, .high)
        XCTAssertEqual(SpecialtyProductGrade.high.name(for: .camper), "ラグジュアリー")
        XCTAssertEqual(SpecialtyProductGrade.high.name(for: .collector), "純正フルレストア")
        XCTAssertGreaterThan(middle.cost, low.cost)
        XCTAssertGreaterThan(high.cost, middle.cost)
        XCTAssertGreaterThan(Double(high.cost) / Double(low.cost), 2.5)
        XCTAssertGreaterThan(high.projectedSalePrice, low.projectedSalePrice)
        let model = try XCTUnwrap(VehicleCatalog.entry(id: batch.modelID))
        XCTAssertLessThanOrEqual(
            high.projectedSalePrice,
            Int(Double(model.referenceRetailPrice) * 3.2)
        )
        XCTAssertEqual(low.requiredWork, 16)
        XCTAssertEqual(middle.requiredWork, 24)
        XCTAssertEqual(high.requiredWork, 32)

        XCTAssertTrue(game.startWorkshopProject(
            storeID: storeID, inventoryID: batch.id, kind: .outdoorConversion,
            grade: .low, fulfillment: .inHouse
        ))
        for _ in 0..<low.estimatedWeeks { game.advanceWeek() }
        XCTAssertEqual(game.stores[0].inventory.first?.productGrade, .low)
        XCTAssertNil(game.workshopProjectPreview(
            storeID: storeID, inventoryID: batch.id, kind: .outdoorConversion,
            grade: .low, fulfillment: .inHouse
        ))
        let upgrade = try XCTUnwrap(game.workshopProjectPreview(
            storeID: storeID, inventoryID: batch.id, kind: .outdoorConversion,
            grade: .middle, fulfillment: .inHouse
        ))
        XCTAssertLessThan(upgrade.cost, middle.cost)
        XCTAssertTrue(game.startWorkshopProject(
            storeID: storeID, inventoryID: batch.id, kind: .outdoorConversion,
            grade: .middle, fulfillment: .inHouse
        ))
        for _ in 0..<upgrade.estimatedWeeks { game.advanceWeek() }
        XCTAssertEqual(game.stores[0].inventory.first?.productGrade, .middle)
    }

    func testBuyerGradeIsMinimumAndHigherGradeInventoryIsAccepted() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = game.stores[0].id
        let high = InventoryBatch(
            modelID: "hokuto-ridge", category: .suv, count: 1,
            averageCost: 300, quality: 0.90, modelYear: game.year - 2,
            mileage: 30_000, acquiredTurn: game.turn,
            productState: .outdoor, productGrade: .high
        )
        let low = InventoryBatch(
            modelID: "hokuto-ridge", category: .suv, count: 1,
            averageCost: 200, quality: 0.90, modelYear: game.year - 2,
            mileage: 30_000, acquiredTurn: game.turn,
            productState: .outdoor, productGrade: .low
        )
        game.stores[0].inventory = [high, low]
        let lead = BuyerLead(
            id: UUID(), storeID: storeID, preference: .category(.suv),
            budget: 100_000, minimumQuality: 0.70,
            priceSensitivity: 1, generatedTurn: game.turn,
            purpose: .outdoor, desiredProductKind: .outdoor, desiredGrade: .middle
        )

        XCTAssertTrue(game.inventoryMatchesBuyer(high, lead: lead, storeID: storeID))
        XCTAssertFalse(game.inventoryMatchesBuyer(low, lead: lead, storeID: storeID))
    }

    func testCollectorCustomizationOrderUsesServiceBayAndKeepsExactGrade() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities = [.serviceWorkshop]
        game.stores[0].employees = [StoreEmployee(
            name: "旧車職人", salesSkill: 45, procurementSkill: 55,
            serviceSkill: 90,
            monthlySalary: 58, assignment: .service
        )]
        let classic = try XCTUnwrap(VehicleCatalog.rareClassics.first)
        let order = CustomerCustomizationOrder(
            id: UUID(), storeID: game.stores[0].id,
            modelID: classic.id, category: classic.category,
            kind: .refurbishment, grade: .high,
            quotedRevenue: 2_000, materialCost: 900,
            requiredWork: 1, remainingWork: 1,
            generatedTurn: game.turn, expiresTurn: game.turn + 1,
            startedTurn: nil, priority: 1, status: .pending
        )
        game.customerCustomizationOrders = [order]

        XCTAssertTrue(game.acceptCustomizationOrder(order.id))
        XCTAssertEqual(game.customerCustomizationOrders.first?.grade, .high)
        XCTAssertEqual(game.customerCustomizationOrders.first?.status, .active)
    }

    func testSegmentTrendUsesSixTwelveSixProfile() {
        let trend = SegmentTrend(
            kind: .campingBoom,
            districts: [.suburb],
            categories: [.minivan],
            startTurn: 10,
            rampWeeks: 6,
            peakWeeks: 12,
            decayWeeks: 6,
            peakMultiplier: 4
        )

        XCTAssertEqual(trend.endTurn, 34)
        XCTAssertGreaterThan(trend.multiplier(at: 10), 1)
        XCTAssertLessThan(trend.multiplier(at: 10), 4)
        XCTAssertEqual(trend.multiplier(at: 15), 4, accuracy: 0.001)
        XCTAssertEqual(trend.multiplier(at: 27), 4, accuracy: 0.001)
        XCTAssertLessThan(trend.multiplier(at: 28), 4)
        XCTAssertEqual(trend.multiplier(at: 34), 1, accuracy: 0.001)
    }

    func testSpecialtyGradeDemandShiftsToHighGradeAtTrendPeak() {
        let game = GameEngine()
        game.resetGame(simulationSeed: 812)
        startPlayableGame(game)
        let district = try! XCTUnwrap(game.plot(id: game.stores[0].plotID)?.district)
        let key = MarketSegmentKey(
            district: district,
            category: .suv,
            purpose: .outdoor,
            productKind: .outdoor
        )

        let baseline = game.specialtyGradeDemandShares(for: key)
        XCTAssertEqual(baseline[.low] ?? 0, 0.65, accuracy: 0.001)
        XCTAssertEqual(baseline[.middle] ?? 0, 0.30, accuracy: 0.001)
        XCTAssertEqual(baseline[.high] ?? 0, 0.05, accuracy: 0.001)

        game.segmentTrends = [SegmentTrend(
            kind: .outdoorBoom,
            districts: [key.district],
            categories: [key.category],
            startTurn: game.turn - 6,
            peakWeeks: 12,
            peakMultiplier: 4
        )]
        let peak = game.specialtyGradeDemandShares(for: key)
        XCTAssertEqual(peak[.low] ?? 0, 0.15, accuracy: 0.001)
        XCTAssertEqual(peak[.middle] ?? 0, 0.35, accuracy: 0.001)
        XCTAssertEqual(peak[.high] ?? 0, 0.50, accuracy: 0.001)
    }

    func testScheduledTrendsStartSixToTenWeeksApartWithoutSameKindOverlap() {
        let game = GameEngine()
        game.resetGame(simulationSeed: 811)
        startPlayableGame(game)
        game.cash = 1_000_000
        game.debt = 0
        var observed: [UUID: SegmentTrend] = [:]

        for _ in 0..<72 {
            game.advanceWeek()
            for trend in game.segmentTrends { observed[trend.id] = trend }
            let active = game.segmentTrends.filter {
                $0.startTurn <= game.turn && $0.endTurn > game.turn
            }
            XCTAssertLessThanOrEqual(active.count, 4)
            XCTAssertEqual(Set(active.map(\.kind)).count, active.count)
        }

        let starts = observed.values.map(\.startTurn).sorted()
        XCTAssertGreaterThan(starts.count, 6)
        XCTAssertEqual(starts.first, 8)
        for pair in zip(starts, starts.dropFirst()) {
            XCTAssertTrue((6...10).contains(pair.1 - pair.0))
        }
        XCTAssertTrue(observed.values.allSatisfy { $0.endTurn - $0.startTurn == 24 })
    }

    func testSpecialtyStorePurchasesAreMostlyPriorityCategoryAndReferralPriceIsCapped() throws {
        let game = GameEngine()
        game.resetGame(simulationSeed: 91)
        startPlayableGame(game, simulationSeed: 91)
        game.cash = 100_000
        game.stores[0].marketPolicy = StoreMarketPolicy(
            priorityCategories: [.sports],
            targetPurpose: .performance,
            acceptedConditions: [.normal, .rough]
        )
        game.stores[0].facilities.insert(.customWorkshop)
        game.stores[0].employees.append(StoreEmployee(
            name: "チューナー", salesSkill: 50, procurementSkill: 70,
            serviceSkill: 90,
            monthlySalary: 58, assignment: .service
        ))
        game.stores[0].expertise.productization[.streetTuning] = 50
        let district = game.plot(id: game.stores[0].plotID)!.district
        game.segmentTrends = [SegmentTrend(
            kind: .motorsportBoom,
            districts: [district],
            categories: [.sports],
            startTurn: game.turn,
            peakWeeks: 12,
            peakMultiplier: 3.8
        )]

        var total = 0
        var priority = 0
        var referrals: [PurchaseCase] = []
        for _ in 0..<8 {
            game.advanceWeek()
            let weekly = game.purchaseCases.filter { $0.storeID == game.stores[0].id }
            total += weekly.count
            priority += weekly.filter { $0.category == .sports }.count
            referrals += weekly.filter { $0.origin == .specialtyReferral }
        }

        XCTAssertGreaterThan(total, 0)
        XCTAssertGreaterThanOrEqual(Double(priority) / Double(total), 0.65)
        let referral = try XCTUnwrap(referrals.first)
        XCTAssertLessThanOrEqual(Double(referral.askingPrice), Double(referral.appraisedPrice) * 1.24)
        XCTAssertNotNil(referral.suggestedProjectKind)
        XCTAssertGreaterThan(game.purchaseExpectedGrossProfit(for: referral), referral.asIsExpectedGrossProfit)
    }

    func testCustomerOrdersCompeteWithInventoryForCustomizationBaysAndLabor() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        game.stores[0].facilities.insert(.customWorkshop)
        game.stores[0].employees = [StoreEmployee(
            name: "工房担当", salesSkill: 40, procurementSkill: 50,
            serviceSkill: 80,
            monthlySalary: 50, assignment: .service
        )]
        let storeID = game.stores[0].id
        let model = try XCTUnwrap(VehicleCatalog.all.first { $0.category == .sports && !$0.isRareClassic })
        let batch = InventoryBatch(
            modelID: model.id,
            category: .sports,
            count: 1,
            averageCost: model.baseWholesalePrice,
            quality: 0.70,
            modelYear: 1999,
            mileage: 82_000,
            acquiredTurn: game.turn
        )
        game.stores[0].inventory = [batch]
        XCTAssertTrue(game.startWorkshopProject(
            storeID: storeID,
            inventoryID: batch.id,
            kind: .circuitTuning,
            fulfillment: .inHouse
        ))
        let orders = (0..<2).map { offset in
            CustomerCustomizationOrder(
                id: UUID(),
                storeID: storeID,
                modelID: model.id,
                category: .sports,
                kind: .streetTuning,
                quotedRevenue: 300,
                materialCost: 100,
                requiredWork: 10,
                remainingWork: 10,
                generatedTurn: game.turn,
                expiresTurn: game.turn + 1,
                startedTurn: nil,
                priority: offset,
                status: .pending
            )
        }
        game.customerCustomizationOrders = orders
        XCTAssertTrue(game.acceptCustomizationOrder(orders[0].id))
        XCTAssertFalse(game.acceptCustomizationOrder(orders[1].id), "2ベイを在庫改造と持ち込み案件が占有する")
        XCTAssertEqual(game.stores[0].weeklyWorkshopLabor, 18)
        game.advanceWeek()
        XCTAssertEqual(game.stores[0].inventory.first { $0.id == batch.id }?.workshopProject?.remainingWork, 12)
        XCTAssertEqual(
            game.customerCustomizationOrders.first(where: { $0.id == orders[0].id })?.remainingWork,
            10,
            "在庫改造が今週の工数18をすべて使う"
        )
        game.advanceWeek()
        XCTAssertEqual(game.stores[0].inventory.first { $0.id == batch.id }?.workshopProject?.remainingWork, 0)
        XCTAssertEqual(
            game.customerCustomizationOrders.first(where: { $0.id == orders[0].id })?.remainingWork,
            4,
            "在庫改造が先に工数を使い、残った工数だけが持ち込み案件へ配分される"
        )
    }

    func testInventorySaleRequiresFortyPercentStockRunsFourWeeksAndSetsCooldown() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let required = Int(ceil(Double(game.stores[0].type.capacity) * 0.40))
        let model = VehicleCatalog.all.first { $0.category == .compact && !$0.isRareClassic }!
        game.stores[0].inventory = [InventoryBatch(
            modelID: model.id,
            category: .compact,
            count: required,
            modelYear: game.year - 3,
            mileage: 40_000,
            acquiredTurn: game.turn
        )]
        let cost = InventorySaleTier.twenty.advertisingCost(capacity: game.stores[0].type.capacity)
        let beforeCash = game.cash

        XCTAssertTrue(game.startInventorySaleCampaign(storeID: game.stores[0].id, tier: .twenty))
        XCTAssertEqual(beforeCash - game.cash, cost)
        XCTAssertEqual(game.stores[0].inventorySaleCampaign?.remainingWeeks, 4)
        XCTAssertEqual(InventorySaleTier.twenty.trafficMultiplier, 2.4)
        XCTAssertEqual(InventorySaleTier.twenty.closeBonus, 0.16)
        for _ in 0..<4 { game.advanceWeek() }
        XCTAssertNil(game.stores[0].inventorySaleCampaign)
        XCTAssertEqual(game.stores[0].inventorySaleCooldownWeeks, 12)
        XCTAssertFalse(game.canStartInventorySaleCampaign(storeID: game.stores[0].id, tier: .ten))
    }

    /// 広告費を増やすほど範囲が広がり、店のない地区からも来る。視認性は広告なしでも効く。
    func testAdvertisingRangeAndVisibilityBringVisitorsFromOtherDistricts() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let store = game.stores[0]
        let plot = try XCTUnwrap(game.plot(id: store.plotID))
        XCTAssertEqual(game.advertisingRange(0), 0, accuracy: 0.001)
        XCTAssertLessThan(game.advertisingRange(20), game.advertisingRange(120))
        let fullBudget = Int((500 * game.economicCostMultipliers.advertising).rounded(.up))
        XCTAssertEqual(game.advertisingRange(fullBudget), 70, accuracy: 0.001)
        XCTAssertEqual(game.advertisingRange(fullBudget * 2), 70, accuracy: 0.001)
        XCTAssertEqual(game.advertisingIntensity(at: plot.id, from: plot.id, advertising: 120), 1, accuracy: 0.001)

        let small = game.visitSources(for: store, advertising: 20)
        let large = game.visitSources(for: store, advertising: 300)
        XCTAssertGreaterThan(large.local, small.local)
        XCTAssertGreaterThan(large.advertising, small.advertising)
        XCTAssertGreaterThan(large.total, small.total)
        let whole = game.expectedWeeklyBuyerArrivals(to: store.id)
        XCTAssertEqual(game.visitSources(for: store).total, whole.ordinary + whole.specialty, accuracy: 0.001)

        let index = try XCTUnwrap(game.plots.firstIndex(where: { $0.id == plot.id }))
        game.plots[index].visibility = 0.78
        XCTAssertEqual(game.visitSources(for: store, advertising: 0).visibility, 0, accuracy: 0.001)
        game.plots[index].visibility = 1.12
        XCTAssertGreaterThan(game.visitSources(for: store, advertising: 0).visibility, 0)
    }

    /// 画面から採用した販売員は、そのまま商談を任される。
    func testHiringFromTheScreenPutsSalespeopleToWork() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = game.stores[0].id
        let candidate = try XCTUnwrap(game.employeeCandidates(for: storeID).first { $0.specialty == .sales })
        XCTAssertTrue(game.hireAndPutToWork(candidate.id, at: storeID))
        XCTAssertEqual(game.stores[0].employees.last?.assignment, .sales)
        XCTAssertEqual(game.stores[0].salesControlMode, .employee)
        XCTAssertTrue(game.idleStaff(at: game.stores[0]).isEmpty)
        // 担当を外すと、社長の仕事に戻る。
        XCTAssertTrue(game.assignEmployee(candidate.id, at: storeID, to: .unassigned))
        XCTAssertEqual(game.stores[0].salesControlMode, .owner)
        XCTAssertEqual(game.idleStaff(at: game.stores[0]).count, 1)
    }

    /// 画面で説明する広告の効果は、実際の集客に掛ける倍率から出す。
    func testAdvertisingIsExplainedWithTheFactorThatBringsVisitors() throws {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.stores[0].advertising = 500
        let factor = game.advertisingEffect(for: game.stores[0])
        game.advanceWeek()
        let weekly = try XCTUnwrap(game.stores[0].causes.first { $0.title == "広告" })
        XCTAssertEqual(weekly.effect, (factor - 1) * 5, accuracy: 0.05)
    }

    func testReturnToTitlePreservesSaveAndLoadRestoresIt() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 6_123
        game.fuelPriceIndex = 1.27
        game.economicIndex = 1.15
        game.careerStatistics.totalSales = 123
        game.careerStatistics.completedMilestones.insert(.salesFoundation)
        game.priceWarChallenges = [PriceWarChallenge(
            competitorID: game.competitors[0].id,
            district: .downtown,
            startedTurn: 0,
            expiresTurn: 4,
            intensity: 1.0,
            response: .brandDefense
        )]
        game.stores[0].employees = [StoreEmployee(
            name: "保存テスト", salesSkill: 88, appraisalSkill: 77,
            procurementSkill: 75, serviceSkill: 69,
            monthlySalary: 44, commissionRate: 14, assignment: .sales,
            recentCommissions: [1, 2, 3]
        )]
        game.stores[0].salesControlMode = .employee
        game.stores[0].storePurchasePolicy = StorePurchasePolicy(
            weeklyBudget: 1_200,
            spentBudget: 100,
            minimumGrossProfit: 45,
            categories: [.suv],
            modelIDs: []
        )
        game.stores[0].procurementControlMode = .employee
        let savedInstructionID = game.createProcurementInstruction(
            storeID: game.stores[0].id,
            totalBudget: 900,
            minimumGrossProfit: 55,
            categories: [.suv]
        )
        XCTAssertNotNil(savedInstructionID)
        game.stores[0].marketPolicy = StoreMarketPolicy(
            priorityCategories: [.suv], targetPurpose: .outdoor,
            acceptedConditions: [.normal, .rough, .faulty]
        )
        game.stores[0].expertise.productization[.outdoorConversion] = 18
        game.companyExpertise.categories[.suv] = 24
        let savedSeed = game.simulationSeed
        let segmentKey = MarketSegmentKey(
            district: game.plot(id: game.stores[0].plotID)!.district,
            category: .suv,
            purpose: .outdoor,
            productKind: .outdoor
        )
        let segmentRecord = SegmentWeekRecord(
            turn: game.turn,
            demand: 3,
            playerSales: 1,
            unmetDemand: 2,
            playerRevenue: 500,
            playerCost: 310
        )
        game.segmentMarkets[segmentKey] = SegmentMarketState(
            demandCarry: 0.4,
            records: [segmentRecord],
            blueOceanWeeks: 5
        )
        game.segmentTrends = [SegmentTrend(
            kind: .outdoorBoom,
            districts: [segmentKey.district],
            categories: [.suv],
            startTurn: game.turn + 2,
            peakWeeks: 8,
            peakMultiplier: 2.1
        )]
        game.stores[0].segmentRecords[segmentKey] = [segmentRecord]
        game.stores[0].marketRepositioningWeeks = 2
        game.stores[0].inventorySaleCampaign = InventorySaleCampaign(
            tier: .fifteen,
            startedTurn: game.turn,
            remainingWeeks: 3
        )
        game.stores[0].inventory[0].productState = .outdoor
        game.stores[0].inventory[0].productGrade = .high
        game.stores[0].inventorySaleCooldownWeeks = 0
        let savedCustomizationOrder = CustomerCustomizationOrder(
            id: UUID(),
            storeID: game.stores[0].id,
            modelID: "aoba-razor-s13",
            category: .sports,
            kind: .driftTuning,
            grade: .high,
            quotedRevenue: 440,
            materialCost: 220,
            requiredWork: 7,
            remainingWork: 5,
            generatedTurn: game.turn,
            expiresTurn: game.turn + 1,
            startedTurn: game.turn,
            priority: 2,
            status: .active
        )
        game.customerCustomizationOrders = [savedCustomizationOrder]
        game.competitors[0].segmentResponseWeeks[segmentKey] = 8
        game.competitors[0].segmentRecords[segmentKey] = [segmentRecord]
        game.competitors[0].branches[0].productizationQueue = [
            CompetitorProductizationOrder(
                category: .suv,
                purpose: .outdoor,
                productState: .outdoor,
                marketProductKind: .outdoor,
                productGrade: .middle,
                count: 1,
                unitCost: 420,
                quality: 0.9,
                outsourced: true,
                outsourcePartner: .fabrication,
                weeksRemaining: 4
            )
        ]

        game.returnToTitle()
        XCTAssertFalse(game.hasStarted)
        XCTAssertTrue(game.hasSaveData)

        game.cash = 1
        game.economicIndex = 0.72
        game.loadGame()
        XCTAssertTrue(game.hasStarted)
        XCTAssertEqual(game.cash, 6_123)
        XCTAssertEqual(game.fuelPriceIndex, 1.27, accuracy: 0.001)
        XCTAssertEqual(game.economicIndex, 1.15, accuracy: 0.001)
        XCTAssertEqual(game.careerStatistics.totalSales, 123)
        XCTAssertTrue(game.careerStatistics.completedMilestones.contains(.salesFoundation))
        XCTAssertEqual(game.priceWarChallenges.first?.response, .brandDefense)
        XCTAssertEqual(game.stores[0].salesControlMode, .employee)
        XCTAssertEqual(game.stores[0].storePurchasePolicy.weeklyBudget, 1_200)
        XCTAssertEqual(game.stores[0].storePurchasePolicy.spentBudget, 100)
        XCTAssertEqual(game.stores[0].storePurchasePolicy.minimumGrossProfit, 45)
        XCTAssertEqual(game.stores[0].storePurchasePolicy.categories, [.suv])
        XCTAssertEqual(game.stores[0].employees[0].assignment, .sales)
        XCTAssertEqual(game.stores[0].employees[0].procurementSkill, 75)
        XCTAssertEqual(game.stores[0].employees[0].commissionRate, 14)
        XCTAssertEqual(game.stores[0].employees[0].recentCommissions, [1, 2, 3])
        XCTAssertEqual(game.procurementInstructions.first?.id, savedInstructionID)
        XCTAssertEqual(game.procurementInstructions.first?.minimumGrossProfit, 55)
        XCTAssertEqual(game.procurementInstructions.first?.categories, [.suv])
        XCTAssertEqual(game.stores[0].procurementControlMode, .employee)
        XCTAssertFalse(game.networkAuctionListings.isEmpty)
        XCTAssertEqual(game.stores[0].marketPolicy.targetPurpose, .outdoor)
        XCTAssertEqual(game.stores[0].marketPolicy.acceptedConditions, [.normal, .rough, .faulty])
        XCTAssertEqual(game.stores[0].expertise.productization[.outdoorConversion], 18)
        XCTAssertEqual(game.companyExpertise.categories[.suv], 24)
        XCTAssertEqual(game.simulationSeed, savedSeed)
        XCTAssertEqual(game.segmentMarkets[segmentKey]?.demandCarry, 0.4)
        XCTAssertEqual(game.segmentMarkets[segmentKey]?.blueOceanWeeks, 5)
        XCTAssertEqual(game.segmentTrends.first?.peakMultiplier, 2.1)
        XCTAssertEqual(game.stores[0].segmentRecords[segmentKey]?.first?.playerSales, 1)
        XCTAssertEqual(game.stores[0].marketRepositioningWeeks, 2)
        XCTAssertEqual(game.stores[0].inventorySaleCampaign?.tier, .fifteen)
        XCTAssertEqual(game.stores[0].inventorySaleCampaign?.remainingWeeks, 3)
        XCTAssertEqual(game.stores[0].inventory.first?.productGrade, .high)
        XCTAssertEqual(game.customerCustomizationOrders.first?.id, savedCustomizationOrder.id)
        XCTAssertEqual(game.customerCustomizationOrders.first?.grade, .high)
        XCTAssertEqual(game.customerCustomizationOrders.first?.remainingWork, 5)
        XCTAssertEqual(game.competitors[0].segmentResponseWeeks[segmentKey], 8)
        XCTAssertEqual(game.competitors[0].branches[0].productizationQueue.first?.outsourcePartner, .fabrication)
        XCTAssertEqual(game.competitors[0].branches[0].productizationQueue.first?.productGrade, .middle)
    }

    func testSaveFromPreviousVersionIsNotLoaded() throws {
        let defaults = UserDefaults.standard
        let prefix = "UsedCarCity.save.v"
        func saveKeys() -> [String] { defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) } }
        func clearSaves() { saveKeys().forEach { defaults.removeObject(forKey: $0) } }
        // 起動時の読み込みは、前のテストが残した書き込みの完了を待つ。
        _ = GameEngine()
        clearSaves()
        defer { clearSaves() }

        let game = GameEngine()
        XCTAssertFalse(game.hasSaveData)
        game.resetGame()
        startPlayableGame(game)
        XCTAssertTrue(GameEngine().hasSaveData)

        // 今の保存番号で書いた中身を、1つ前の番号へ移す。
        let keys = saveKeys()
        XCTAssertEqual(keys.count, 1)
        let currentKey = try XCTUnwrap(keys.first)
        let version = try XCTUnwrap(Int(currentKey.dropFirst(prefix.count)))
        let data = try XCTUnwrap(defaults.data(forKey: currentKey))
        defaults.removeObject(forKey: currentKey)
        defaults.set(data, forKey: "\(prefix)\(version - 1)")

        let reopened = GameEngine()
        XCTAssertFalse(reopened.hasSaveData)
        reopened.loadGame()
        XCTAssertFalse(reopened.hasStarted)
    }

    func testProcurementInstructionNormalizesModelAndSupportsLifecycle() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        let storeID = game.stores[0].id
        let model = VehicleCatalog.all.first { $0.usedMarketTurn <= game.turn }!

        let instructionID = try! XCTUnwrap(game.createProcurementInstruction(
            storeID: storeID,
            totalBudget: 1_000,
            minimumGrossProfit: 30,
            categories: [model.category == .suv ? .kei : .suv],
            modelIDs: [model.id]
        ))
        var instruction = try! XCTUnwrap(game.procurementInstructions(for: storeID).first)
        XCTAssertEqual(instruction.id, instructionID)
        XCTAssertTrue(instruction.modelIDs.isEmpty)
        XCTAssertEqual(instruction.remainingBudget, 1_000)

        XCTAssertTrue(game.setProcurementInstructionStatus(instructionID, status: .paused))
        XCTAssertEqual(game.procurementInstructions(for: storeID).first?.status, .paused)
        instruction = game.procurementInstructions(for: storeID).first!
        instruction.totalBudget = 1_200
        instruction.minimumGrossProfit = 60
        XCTAssertTrue(game.updateProcurementInstruction(instruction))
        XCTAssertEqual(game.procurementInstructions(for: storeID).first?.minimumGrossProfit, 60)

        game.deleteProcurementInstruction(instructionID)
        XCTAssertTrue(game.procurementInstructions(for: storeID).isEmpty)
    }

    func testOnlineManualBidRequiresProcurementEmployeeAndAutomationOff() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let listing = game.networkAuctionListings[0]

        game.stores[0].employees = []
        XCTAssertFalse(game.reserveNetworkAuctionBid(
            listingID: listing.id,
            storeID: storeID,
            maxPrice: listing.marketPrice
        ))

        game.stores[0].employees = [StoreEmployee(
            name: "ネット仕入",
            salesSkill: 60,
            procurementSkill: 90,
            serviceSkill: 50,
            monthlySalary: 45,
            assignment: .procurement
        )]
        XCTAssertTrue(game.reserveNetworkAuctionBid(
            listingID: listing.id,
            storeID: storeID,
            maxPrice: max(listing.reservePrice, listing.marketPrice)
        ))
        game.cancelNetworkAuctionBid(listingID: listing.id)
        XCTAssertFalse(game.networkAuctionBidReservations.contains { $0.listingID == listing.id })

        game.stores[0].procurementControlMode = .employee
        XCTAssertFalse(game.reserveNetworkAuctionBid(
            listingID: listing.id,
            storeID: storeID,
            maxPrice: listing.marketPrice
        ))
    }

    func testAutomaticOnlineBidSettlesAndReleasesInstructionBudgetInWeeklyProcessing() throws {
        let game = GameEngine()
        game.resetGame()
        // 出品と、社員が見つけられるかはシードで変わるので、入札が起きるシードに固定する。
        startPlayableGame(game, simulationSeed: 1)
        game.cash = 100_000
        let storeID = game.stores[0].id
        game.stores[0].employees = [
            StoreEmployee(
                name: "故障車バイヤー",
                salesSkill: 50, procurementSkill: 95,
                serviceSkill: 50,
                monthlySalary: 55, assignment: .procurement
            ),
            StoreEmployee(
                name: "ネット査定整備士",
                salesSkill: 40, procurementSkill: 40,
                serviceSkill: 95,
                monthlySalary: 55, assignment: .service
            )
        ]
        game.stores[0].procurementControlMode = .employee
        // 故障の分かっている車は、整備も社員に任せた店でだけ、社員が入札する。
        game.stores[0].serviceControlMode = .employee
        game.purchaseCases = []
        game.auctionListings = []
        let listing = try XCTUnwrap(game.networkAuctionListings.first { listing in
            guard listing.reservePrice + listing.fee + listing.shippingCost < listing.marketPrice,
                  let categoryIndex = VehicleCategory.allCases.firstIndex(of: listing.category) else { return false }
            let seed = listing.modelYear * 17 + listing.mileage / 500 + categoryIndex * 61
            let raw = abs((seed &* 1_664_525 &+ 1_013_904_223) % 10_000)
            return Double(raw) / 10_000 <= 0.89
        })
        game.networkAuctionListings = [listing]
        let instructionID = try XCTUnwrap(game.createProcurementInstruction(
            storeID: storeID,
            totalBudget: 10_000,
            minimumGrossProfit: 0,
            categories: [listing.category],
            modelIDs: [listing.modelID]
        ))

        game.advanceWeek()

        XCTAssertFalse(game.networkAuctionBidReservations.contains { $0.instructionID == instructionID })
        let reservedInstruction = game.procurementInstructions.first { $0.id == instructionID }!
        XCTAssertEqual(reservedInstruction.reservedBudget, 0)
        let reservationReport = try XCTUnwrap(game.lastReport?.procurement.first {
            $0.instructionID == instructionID && $0.source == .networkAuction
        })
        XCTAssertGreaterThan(reservationReport.reserved, 0)
        XCTAssertTrue(reservationReport.result.contains("入札"))
        XCTAssertLessThanOrEqual(
            reservedInstruction.spentBudget + reservedInstruction.reservedBudget,
            reservedInstruction.totalBudget
        )
    }

    /// 整備を社長が受け持つ店では、社員は故障の分かっている車に入札しない。上のテストと同じ車で比べる。
    func testStaffSkipKnownFaultsWhenTheOwnerServicesCars() throws {
        let game = GameEngine()
        game.resetGame()
        // 出品と、社員が見つけられるかはシードで変わるので、入札が起きるシードに固定する。
        startPlayableGame(game, simulationSeed: 1)
        game.cash = 100_000
        let storeID = game.stores[0].id
        game.stores[0].employees = [
            StoreEmployee(
                name: "故障車バイヤー",
                salesSkill: 50, procurementSkill: 95,
                serviceSkill: 50,
                monthlySalary: 55, assignment: .procurement
            ),
            StoreEmployee(
                name: "ネット査定整備士",
                salesSkill: 40, procurementSkill: 40,
                serviceSkill: 95,
                monthlySalary: 55, assignment: .service
            )
        ]
        game.stores[0].procurementControlMode = .employee
        game.stores[0].serviceControlMode = .owner
        game.purchaseCases = []
        game.auctionListings = []
        let listing = try XCTUnwrap(game.networkAuctionListings.first { listing in
            guard listing.reservePrice + listing.fee + listing.shippingCost < listing.marketPrice,
                  let categoryIndex = VehicleCategory.allCases.firstIndex(of: listing.category) else { return false }
            let seed = listing.modelYear * 17 + listing.mileage / 500 + categoryIndex * 61
            let raw = abs((seed &* 1_664_525 &+ 1_013_904_223) % 10_000)
            return Double(raw) / 10_000 <= 0.89
        })
        XCTAssertNotEqual(game.networkAuctionAssessment(for: listing, storeID: storeID).detectedFault ?? MechanicalFaultSeverity.none, .none)
        game.networkAuctionListings = [listing]
        let instructionID = try XCTUnwrap(game.createProcurementInstruction(
            storeID: storeID,
            totalBudget: 10_000,
            minimumGrossProfit: 0,
            categories: [listing.category],
            modelIDs: [listing.modelID]
        ))

        game.advanceWeek()

        XCTAssertFalse(game.lastReport?.procurement.contains {
            $0.instructionID == instructionID && $0.source == .networkAuction
        } == true)
    }

    func testMinimumGrossProfitRejectsImportedAuctionAboveActualRetailCeiling() throws {
        func runInstruction(
            seed: Int, minimumGrossProfit: Int, prices: (Int) -> (reserve: Int, market: Int)
        ) throws -> (didBid: Bool, lastResult: String?, retail: Int) {
            let game = GameEngine(persistenceEnabled: false)
            startPlayableGame(game, simulationSeed: seed)
            game.cash = 100_000
            let storeID = game.stores[0].id
            game.stores[0].priceIndex = 0.60
            game.stores[0].employees = [StoreEmployee(
                name: "輸入車仕入88",
                salesSkill: 60,
                procurementSkill: 95,
                serviceSkill: 50,
                monthlySalary: 55,
                assignment: .procurement
            )]
            game.stores[0].procurementControlMode = .employee
            game.purchaseCases = []
            game.networkAuctionListings = []
            let model = try XCTUnwrap(VehicleCatalog.available(through: game.turn).first {
                $0.origin == .imported && !$0.isRareClassic
            })
            let condition = VehicleConditionProfile(exterior: 70, interior: 70, mechanical: 70)
            let comparisonBatch = InventoryBatch(
                modelID: model.id,
                category: model.category,
                count: 1,
                averageCost: 1,
                quality: condition.quality,
                modelYear: game.year - 2,
                mileage: 10_000,
                acquiredTurn: game.turn,
                condition: condition
            )
            game.stores[0].inventory = [comparisonBatch]
            let actualRetail = try XCTUnwrap(game.manualSaleQuote(
                storeID: storeID,
                inventoryID: comparisonBatch.id
            )).price
            game.stores[0].inventory = []

            let price = prices(actualRetail)
            let listing = AuctionListing(
                id: UUID(),
                lane: .premium,
                modelID: model.id,
                category: model.category,
                modelYear: game.year - 2,
                mileage: 10_000,
                quality: condition.quality,
                condition: condition,
                fault: .none,
                reservePrice: price.reserve,
                marketPrice: price.market,
                seller: "高値輸入車",
                createdTurn: game.turn
            )
            game.auctionListings = [listing]
            let instructionID = try XCTUnwrap(game.createProcurementInstruction(
                storeID: storeID,
                totalBudget: 10_000,
                minimumGrossProfit: minimumGrossProfit,
                categories: [model.category],
                modelIDs: [model.id]
            ))

            game.advanceWeek()

            // 自動入札はその週のうちに決済されるため、予約ではなく結果を見る。
            let didBid = game.auctionBidResults.contains { $0.listingID == listing.id }
                || game.bidReservations.contains { $0.listingID == listing.id }
            return (didBid, game.procurementInstructions.first { $0.id == instructionID }?.lastResult, actualRetail)
        }

        let rejected = "在庫・仕入条件に合う車なし"
        var cheapBids = 0
        for seed in 1...5 {
            let expensive = try runInstruction(seed: seed, minimumGrossProfit: 100) { ($0 - 50, $0) }
            XCTAssertFalse(expensive.didBid)
            XCTAssertEqual(expensive.lastResult, rejected)

            // 同じ車が十分安ければ入札し、最低粗利だけを上げると見送る。
            let cheap = try runInstruction(seed: seed, minimumGrossProfit: 100) { ($0 / 3, $0 / 2) }
            if cheap.didBid { cheapBids += 1 }
            let demanding = try runInstruction(seed: seed, minimumGrossProfit: cheap.retail) { ($0 / 3, $0 / 2) }
            XCTAssertFalse(demanding.didBid)
            XCTAssertEqual(demanding.lastResult, rejected)
        }
        XCTAssertGreaterThan(cheapBids, 0)
    }

    func testWeeklyReportNotesAreSeparatedIntoCategories() {
        XCTAssertEqual(
            WeeklyReportCategory.category(for: "中央店仕入指示：AAでコンパクトへ入札"),
            .procurement
        )
        XCTAssertEqual(
            WeeklyReportCategory.category(for: "中央店で販売商談が3台成約"),
            .sales
        )
        XCTAssertEqual(
            WeeklyReportCategory.category(for: "ガソリン価格が前週から上昇しました"),
            .market
        )
        XCTAssertEqual(
            WeeklyReportCategory.category(for: "資金危機1/2週"),
            .management
        )
        for shop in SpecialtyShop.allCases {
            XCTAssertEqual(WeeklyReportCategory.category(for: "中央店が\(shop.name)として認定されました"), .management)
        }
    }

    func testFaultyInboundWaitsUntilServiceAutomationIsEnabled() {
        let game = GameEngine()
        game.resetGame()
        startPlayableGame(game)
        game.cash = 100_000
        let storeID = game.stores[0].id
        let model = VehicleCatalog.all.first { $0.category == .compact }!
        game.stores[0].inventory = []
        game.stores[0].facilities.insert(.serviceWorkshop)
        game.stores[0].employees = [StoreEmployee(
            name: "故障車整備",
            salesSkill: 40,
            procurementSkill: 60,
            serviceSkill: 90,
            monthlySalary: 55,
            assignment: .service
        )]
        game.stores[0].serviceControlMode = .owner
        game.inboundShipments = [InboundShipment(
            storeID: storeID,
            source: .networkAuction,
            modelID: model.id,
            category: model.category,
            count: 1,
            unitCost: 60,
            quality: 0.52,
            modelYear: game.year - 6,
            mileage: 82_000,
            condition: VehicleConditionProfile(exterior: 58, interior: 55, mechanical: 38),
            fault: .major,
            acquiredTurn: game.turn,
            monthsRemaining: 1
        )]

        game.advanceWeek()

        let waiting = try! XCTUnwrap(game.stores[0].inventory.first {
            $0.modelID == model.id && $0.fault == .major
        })
        XCTAssertNil(waiting.workshopProject)

        game.stores[0].serviceControlMode = .employee
        game.advanceWeek()

        let repairing = try! XCTUnwrap(game.stores[0].inventory.first {
            $0.id == waiting.id
        })
        XCTAssertEqual(repairing.workshopProject?.kind, .repair)
    }

    func testNetworkAuctionExpandsToOneHundredFortyFourWithThreeQuarterFlowStock() {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 91)
        game.startNewGame(simulationSeed: 91)

        XCTAssertEqual(game.networkAuctionListings.count, 144)
        XCTAssertEqual(game.networkAuctionListings.filter { $0.kind == .flowStock }.count, 108)
        XCTAssertEqual(game.networkAuctionListings.filter { $0.kind == .opportunity }.count, 36)
        XCTAssertTrue(game.networkAuctionListings.filter { $0.kind == .flowStock }.allSatisfy {
            $0.fault != .major && $0.fault != .immobile
        })
        var totalRetail = 0
        var totalProfit = 0
        for listing in game.networkAuctionListings.filter({ $0.kind == .flowStock }) {
            let retail = DistrictKind.allCases.map {
                game.vehicleRetailValue(
                    modelID: listing.modelID,
                    category: listing.category,
                    modelYear: listing.modelYear,
                    mileage: listing.mileage,
                    quality: listing.condition.restoredForRetail.quality,
                    in: $0
                )
            }.min()!
            let assessment = game.networkAuctionAssessment(for: listing, storeID: UUID())
            let profit = retail - listing.reservePrice - listing.fee - listing.shippingCost - assessment.estimatedRepairCost
            // 粗利は小売の2〜10%を1万円単位に丸めた額になる。
            XCTAssertGreaterThanOrEqual(profit, Int((Double(retail) * 0.02).rounded()))
            XCTAssertLessThanOrEqual(profit, Int((Double(retail) * 0.10).rounded()))
            totalRetail += retail
            totalProfit += profit
        }
        let averageMargin = Double(totalProfit) / Double(totalRetail)
        XCTAssertGreaterThan(averageMargin, 0.02)
        XCTAssertLessThan(averageMargin, 0.10)
    }

    func testBothAuctionMarketsReplaceEveryListingEachWeek() {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 93)
        game.startNewGame(simulationSeed: 93)
        let originalVenueIDs = Set(game.auctionListings.map(\.id))
        let originalNetworkIDs = Set(game.networkAuctionListings.map(\.id))

        game.advanceWeek()

        let retainedVenue = originalVenueIDs.intersection(game.auctionListings.map(\.id))
        let retainedNetwork = originalNetworkIDs.intersection(game.networkAuctionListings.map(\.id))
        XCTAssertEqual(game.auctionListings.count, 72)
        XCTAssertEqual(game.networkAuctionListings.count, 144)
        XCTAssertTrue(retainedVenue.isEmpty)
        XCTAssertTrue(retainedNetwork.isEmpty)
    }

    func testCompetitorAuctionPlanUsesAtMostTwoSlotsPerBranchAndTargetsSixtyPercentStock() {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 94)
        game.startNewGame(simulationSeed: 94)
        let plannedSlots = Dictionary(uniqueKeysWithValues: game.competitors.map { competitor in
            let slots = competitor.branches.reduce(0) { total, branch in
                let target = Int(ceil(Double(branch.capacity) * 0.60))
                return total + min(2, max(0, target - branch.inventoryCount))
            }
            return (competitor.id, slots)
        })

        game.advanceWeek()

        for competitor in game.competitors {
            let purchases = game.competitorAuctionPurchases.filter {
                $0.competitorID == competitor.id && $0.purchasedTurn == game.turn
            }
            XCTAssertLessThanOrEqual(purchases.count, plannedSlots[competitor.id, default: 0])
        }
    }

    func testProcurementInstructionValidatesGrossProfitAndNormalizesModels() throws {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 95)
        startPlayableGame(game, simulationSeed: 95)
        let storeID = try XCTUnwrap(game.stores.first?.id)

        XCTAssertNil(game.createProcurementInstruction(
            storeID: storeID,
            totalBudget: 10_000,
            minimumGrossProfit: -1,
            categories: Set(VehicleCategory.allCases)
        ))
        let id = try XCTUnwrap(game.createProcurementInstruction(
            storeID: storeID,
            totalBudget: 10_000,
            minimumGrossProfit: 30,
            categories: [.suv],
            modelIDs: ["unknown-model"]
        ))
        let instruction = try XCTUnwrap(game.procurementInstructions.first { $0.id == id })
        XCTAssertEqual(instruction.minimumGrossProfit, 30)
        XCTAssertEqual(instruction.categories, [.suv])
        XCTAssertTrue(instruction.modelIDs.isEmpty)
    }

    func testProcurementInstructionUsesEmployeeWeeklyCapacity() throws {
        let game = GameEngine(persistenceEnabled: false)
        game.resetGame(simulationSeed: 97)
        startPlayableGame(game, simulationSeed: 97)
        game.cash = 100_000
        let storeID = try XCTUnwrap(game.stores.first?.id)
        game.stores[0].employees = [StoreEmployee(
            name: "補充責任者",
            salesSkill: 50,
            procurementSkill: 99,
            serviceSkill: 80,
            monthlySalary: 70,
            assignment: .procurement
        )]
        game.stores[0].procurementControlMode = .employee
        let id = try XCTUnwrap(game.createProcurementInstruction(
            storeID: storeID,
            totalBudget: 50_000,
            minimumGrossProfit: 0,
            categories: Set(VehicleCategory.allCases)
        ))

        game.advanceWeek()

        let instruction = try XCTUnwrap(game.procurementInstructions.first { $0.id == id })
        let reservations = game.bidReservations.filter { $0.instructionID == id }.count
            + game.networkAuctionBidReservations.filter { $0.instructionID == id }.count
        XCTAssertLessThanOrEqual(reservations, 12)
        XCTAssertGreaterThanOrEqual(instruction.reservedBudget, 0)
    }

    func testStartingUsedMarketHasElectricCarsAcrossFivePassengerCategories() {
        let categories = Set(VehicleCatalog.available(through: 0).filter { $0.powertrain == .electric }.map(\.category))
        XCTAssertTrue(categories.isSuperset(of: [.kei, .compact, .sedan, .minivan, .suv]))

        let game = GameEngine(persistenceEnabled: false)
        game.startNewGame(simulationSeed: 120)
        XCTAssertGreaterThanOrEqual(game.usedMarketEVShare, 10)
    }

    func testWeeklyAdvanceCreatesStableNaturalLanguageNewspaperWithAllCompetitors() throws {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 121)

        game.advanceWeek()

        let issue = try XCTUnwrap(game.newspaperIssues.first)
        XCTAssertEqual(issue.turn, game.turn)
        XCTAssertEqual(issue.articles.filter { $0.section == "競合レポート" }.count, game.competitors.count)
        let fullText = issue.articles.map { $0.headline + $0.body }.joined(separator: " ")
        XCTAssertFalse(fullText.contains("開始予測"))
        XCTAssertFalse(fullText.contains("確度"))
        XCTAssertFalse(fullText.contains("概況版・事後情報中心"))

        let snapshot = issue
        XCTAssertEqual(game.newspaperIssues.first, snapshot)
    }

    func testNewspaperHistoryIsCappedAtTwelveIssues() {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 122)
        game.cash = 100_000

        for _ in 0..<13 { game.advanceWeek() }

        XCTAssertEqual(game.newspaperIssues.count, 12)
        XCTAssertEqual(game.newspaperIssues.first?.turn, game.turn)
    }

    func testVehicleAcquisitionLedgerFlowsIntoWeeklyReport() throws {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 123)
        game.cash = 100_000
        let storeID = try XCTUnwrap(game.stores.first?.id)

        XCTAssertTrue(game.buyInventory(category: .compact, count: 1, storeID: storeID))
        XCTAssertFalse(game.pendingVehicleTransactions.isEmpty)

        game.advanceWeek()

        let report = try XCTUnwrap(game.lastReport)
        XCTAssertTrue(report.vehicleTransactions.contains {
            if case .acquisition = $0 { return true }
            return false
        })
        XCTAssertGreaterThan(report.vehicleCashSummary.acquisitionCashPaid, 0)
        XCTAssertTrue(game.pendingVehicleTransactions.isEmpty)
    }

    func testCustomizationPlannedInboundIsProtectedFromAutomaticSales() throws {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 124)
        game.cash = 100_000
        let storeID = try XCTUnwrap(game.stores.first?.id)
        let model = try XCTUnwrap(VehicleCatalog.available(category: .minivan, through: 0).first)
        game.stores[0].inventory = []
        game.stores[0].employees = [StoreEmployee(
            name: "営業担当", salesSkill: 95, procurementSkill: 40,
            serviceSkill: 40, monthlySalary: 50,
            assignment: .sales
        )]
        game.stores[0].salesControlMode = .employee
        game.inboundShipments = [InboundShipment(
            storeID: storeID, source: .auction, modelID: model.id,
            category: model.category, count: 1, unitCost: 120, quality: 0.8,
            modelYear: 2023, mileage: 20_000, acquiredTurn: game.turn,
            monthsRemaining: 1,
            dispositionPlan: .customization(kind: .camperConversion, grade: .middle)
        )]

        game.advanceWeek()

        let arrived = try XCTUnwrap(game.stores[0].inventory.first { $0.modelID == model.id })
        XCTAssertTrue(arrived.isProtectedFromAutomaticSales)
        XCTAssertEqual(arrived.dispositionPlan.plannedProject, .camperConversion)
    }

    func testMobileSalesAndKitchenCarAreIndependentMarketProducts() {
        XCTAssertEqual(MarketProductKind.resolve(productState: .mobileSales, isRareClassic: false), .mobileSales)
        XCTAssertEqual(MarketProductKind.resolve(productState: .kitchenCar, isRareClassic: false), .kitchenCar)
        XCTAssertNotEqual(MarketProductKind.mobileSales, .kitchenCar)
    }

    func testStorePurchasePolicyDefaultsAndVehicleFilters() throws {
        let policy = StorePurchasePolicy.standard
        XCTAssertEqual(policy.weeklyBudget, 1_000)
        XCTAssertEqual(policy.minimumGrossProfit, 30)
        XCTAssertEqual(policy.categories, Set(VehicleCategory.allCases))
        XCTAssertTrue(policy.modelIDs.isEmpty)

        let compact = try XCTUnwrap(VehicleCatalog.available(category: .compact, through: 0).first)
        let kei = try XCTUnwrap(VehicleCatalog.available(category: .kei, through: 0).first)
        XCTAssertTrue(policy.matches(category: compact.category, modelID: compact.id))

        var filtered = policy
        filtered.categories = [.compact]
        XCTAssertTrue(filtered.matches(category: compact.category, modelID: compact.id))
        XCTAssertFalse(filtered.matches(category: kei.category, modelID: kei.id))
        filtered.modelIDs = [compact.id]
        XCTAssertTrue(filtered.matches(category: compact.category, modelID: compact.id))
        XCTAssertFalse(filtered.matches(category: .compact, modelID: "another-compact"))
    }

    func testStorePurchaseDecisionUsesOneConservativeMinimumGrossProfitAndEightyPercentFloor() throws {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 131)
        game.stores[0].inventory = []
        // 同じ車種がない店では、相場の20%を値引き余地として残す。
        func room(_ item: PurchaseCase) -> Int { item.asIsExpectedSalePrice * 20 / 100 }
        func expected(_ item: PurchaseCase) -> Int {
            min(
                game.purchaseExpectedGrossProfit(for: item) / max(1, item.lotCount),
                item.asIsExpectedSalePrice - item.askingPrice
            )
        }
        let item = try XCTUnwrap(game.purchaseCases.first {
            $0.suggestedProjectKind == nil && expected($0) >= room($0)
        })
        let expectedAtAsking = expected(item)

        for candidate in game.purchaseCases where candidate.suggestedProjectKind == nil {
            game.stores[0].storePurchasePolicy.minimumGrossProfit = 0
            let withoutPolicy = game.storePurchaseDecision(for: candidate)
            game.stores[0].storePurchasePolicy.minimumGrossProfit = room(candidate)
            XCTAssertEqual(withoutPolicy, game.storePurchaseDecision(for: candidate))
            if expected(candidate) < room(candidate),
               case .acceptableAtAsking = withoutPolicy {
                XCTFail("値引き余地が足りない車を希望額で勧めています：\(candidate.vehicleName)")
            }
        }

        game.stores[0].storePurchasePolicy.minimumGrossProfit = expectedAtAsking
        XCTAssertEqual(
            game.storePurchaseDecision(for: item),
            .acceptableAtAsking(price: item.askingPrice, expectedGrossProfit: expectedAtAsking)
        )
        XCTAssertTrue(game.procurementAppraisalAdvice(for: item.id)?.contains("希望額でも十分採算") == true)

        game.stores[0].storePurchasePolicy.minimumGrossProfit = expectedAtAsking + item.askingPrice / 5
        guard case .counteroffer(_, let percent, _) = game.storePurchaseDecision(for: item) else {
            return XCTFail("希望額の80%以上なら値下げ提案になる必要があります")
        }
        XCTAssertGreaterThanOrEqual(percent, 80)
        XCTAssertTrue(game.procurementAppraisalAdvice(for: item.id)?.contains("希望額から") == true)

        game.stores[0].storePurchasePolicy.minimumGrossProfit = expectedAtAsking + item.askingPrice * 21 / 100 + 2
        XCTAssertEqual(game.storePurchaseDecision(for: item), .decline)
        XCTAssertTrue(game.procurementAppraisalAdvice(for: item.id)?.contains("見送りを勧めます") == true)

        game.stores[0].storePurchasePolicy.minimumGrossProfit = expectedAtAsking
        game.stores[0].storePurchasePolicy.categories.remove(item.category)
        XCTAssertEqual(game.storePurchaseDecision(for: item), .decline)

        // 同じ車種ばかりに資金を寄せない。上限は3台か、展示枠の5分の1の多いほう。
        game.stores[0].storePurchasePolicy.categories.insert(item.category)
        game.stores[0].storePurchasePolicy.minimumGrossProfit = 0
        XCTAssertNotEqual(game.storePurchaseDecision(for: item), .decline)
        let limit = max(3, game.stores[0].type.capacity / 5)
        let model = try XCTUnwrap(VehicleCatalog.all.first { $0.category == item.category && $0.id != item.modelID })
        game.stores[0].inventory = [InventoryBatch(
            modelID: model.id, category: item.category, count: limit,
            modelYear: game.year - 3, mileage: 40_000, acquiredTurn: game.turn
        )]
        XCTAssertEqual(game.storePurchaseDecision(for: item), .decline)
    }

    func testAutomaticStorePurchaseRunsWithoutAAInstructionAndResetsWeeklySpend() throws {
        let game = GameEngine(persistenceEnabled: false)
        startPlayableGame(game, simulationSeed: 132)
        game.cash = 100_000
        game.stores[0].inventory = []
        game.stores[0].procurementControlMode = .employee
        game.stores[0].storePurchasePolicy.weeklyBudget = 50_000
        game.stores[0].storePurchasePolicy.minimumGrossProfit = 0
        game.stores[0].storePurchasePolicy.spentBudget = 400
        game.stores[0].employees = [StoreEmployee(
            name: "店舗買取担当", salesSkill: 40, procurementSkill: 99,
            serviceSkill: 90, monthlySalary: 60,
            assignment: .procurement
        )]
        game.procurementInstructions = []
        let originalCaseIDs = Set(game.purchaseCases.map(\.id))
        XCTAssertFalse(originalCaseIDs.isEmpty)

        game.advanceWeek()

        XCTAssertFalse(originalCaseIDs.isSubset(of: Set(game.purchaseCases.map(\.id))))
        XCTAssertTrue(game.lastReport?.notes.contains { $0.contains("店舗買取") } == true)

        game.stores[0].procurementControlMode = .owner
        game.stores[0].storePurchasePolicy.spentBudget = 400
        game.advanceWeek()
        XCTAssertEqual(game.stores[0].storePurchasePolicy.spentBudget, 0)
    }

    func testVehicleIssueWarningsAreShortAndDirect() {
        XCTAssertEqual(VehicleIssueKind.odometerRollback.warningText, "メーター改ざんの恐れがあります")
        XCTAssertEqual(VehicleIssueKind.repairedHistory.warningText, "修復歴があります")
    }
}
