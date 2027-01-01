import Foundation
import XCTest
@testable import UsedCarCity

/// 成長戦略の長期検証。Tools/run-long-term-simulation.sh --report growth から実行する。
@MainActor
final class GrowthStrategySimulationTests: XCTestCase {
    /// ゲームは「シード＋小さな番号」で乱数を引くので、近いシードは乱数を共有する。離すために1,000,003の倍数を使う。
    /// 1〜3倍は自動プレイヤーの運営の調整に使ったので避ける。Tools/run-long-term-simulation.sh の既定値とそろえる。
    private static let defaultSeeds = (4...13).map { $0 * 1_000_003 }

    func testGenerateGrowthStrategyReport() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["RUN_LONG_TERM_TESTS"] == "1", environment["RUN_LONG_TERM_SIMULATION"] == "1" else {
            throw XCTSkip("Tools/run-long-term-simulation.sh --report growth から明示実行する分析テストです")
        }
        let seeds = Self.seeds(environment["SIMULATION_SEEDS"]) ?? Self.defaultSeeds
        let plans = (environment["SIMULATION_GROWTH_PLANS"] ?? "").split(separator: ",")
            .compactMap { GrowthPlan(rawValue: $0.trimmingCharacters(in: .whitespaces)) }
        let years = min(10, max(1, Int(environment["SIMULATION_YEARS"] ?? "") ?? 10))
        let report = GrowthStrategyReport.make(
            seeds: seeds, plans: plans.isEmpty ? GrowthPlan.allCases : plans, years: years
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        attach(try encoder.encode(report), name: "growth-strategy-report.json", type: "public.json")
        attach(Data(report.markdown().utf8), name: "growth-strategy-report.md", type: "net.daringfireball.markdown")

        for run in report.runs {
            let name = "\(run.plan.displayName) シード\(run.seed)"
            XCTAssertTrue(run.bankrupt || run.completedWeeks == years * 48, "\(name)が途中で止まった")
            XCTAssertEqual(run.invariantViolations, [], name)
        }
    }

    /// 資金と黒字がそろった会社では、どの型も決めた投資を行い、そのときの試算を記録する。
    func testEachPlanInvestsOnceTheCompanyCanAffordIt() throws {
        func run(_ plan: GrowthPlan, seed: Int = 1, weeks: Int = 60) -> GrowthRun {
            GrowthStrategyRunner.run(seed: seed, plan: plan, horizonWeeks: weeks) { Self.makeHealthy($0) }.run
        }
        let baseline = run(.none)
        XCTAssertEqual(baseline.investments, [])

        let expansion = run(.expansion)
        XCTAssertEqual(expansion.investments.map(\.title), ["\(StoreType.standard.name)へ改装", "\(StoreType.roadside.name)へ改装"])

        // 2店目からの仕入れ担当にも、「社員まかせ」と同じく、ゲームの初期値の指示を1つだけ出す。
        var orders: [ProcurementInstruction] = []
        let stores = GrowthStrategyRunner.run(seed: 1, plan: .stores, horizonWeeks: 60) { game in
            Self.makeHealthy(game)
            for store in game.stores.dropFirst() where store.isOperational && store.headcount(.procurement) > 0 {
                let instructions = game.procurementInstructions(for: store.id)
                XCTAssertLessThanOrEqual(instructions.count, 1)
                orders += instructions
            }
        }.run
        XCTAssertFalse(orders.isEmpty)
        XCTAssertTrue(orders.allSatisfy {
            $0.totalBudget == 1_000 && $0.minimumGrossProfit == 30 && $0.categories == Set(VehicleCategory.allCases)
        })
        XCTAssertEqual(stores.investments.map(\.title), ["2店目を出店", "3店目を出店"])
        XCTAssertEqual(stores.secondStoreTurn, stores.investments.first?.turn)
        XCTAssertFalse(stores.managers.isEmpty)
        XCTAssertNotNil(stores.managers.first?.profitAfter)

        let specialty = run(.specialty)
        // カスタム工房は2区画の店にしか入らないので、先に標準店へ広げる。
        XCTAssertEqual(specialty.investments.count, 2)
        XCTAssertEqual(specialty.investments.first?.title, "\(StoreType.standard.name)へ改装")
        XCTAssertNotNil(specialty.investments.last?.forecast?.weeksToCertification)

        // 固定客の型は、整備工場を入れてよい週まで投資しない。
        let loyalty = run(.loyalty)
        XCTAssertEqual(loyalty.investments, [])

        for var result in [expansion, stores, specialty] {
            let name = result.plan.displayName
            XCTAssertEqual(result.completedWeeks, 60, name)
            XCTAssertEqual(result.invariantViolations, [], name)
            XCTAssertEqual(result.foundingDistrict, baseline.foundingDistrict, name)
            XCTAssertTrue(result.investments.allSatisfy { $0.cost > 0 && $0.addedMonthlyCost > 0 && $0.forecast != nil }, name)
            XCTAssertGreaterThanOrEqual(result.investments.first?.turn ?? 0, GrowthStrategyRunner.firstInvestmentTurn, name)
            // 投資するまでは、「何も広げない型」と同じ道をたどる。
            let turn = result.investments.first?.turn ?? 0
            XCTAssertEqual(Array(result.weeklyBalance.prefix(turn)), Array(baseline.weeklyBalance.prefix(turn)), name)
            result.compare(with: baseline)
            XCTAssertNotNil(result.investments.first?.actualMonthlyGain, name)
        }

        // 投資の条件に使う在庫の資金と、試算が前提にした台数も記録する。
        XCTAssertEqual(expansion.investments.map(\.assumedStock), [.standard, .roadside].map { OwnerOperations.targetStock(for: $0) })
        XCTAssertEqual(stores.investments.map(\.assumedStock), [12, 12])
        XCTAssertEqual(specialty.investments.last?.stockLabel, "改装車")
        XCTAssertTrue((expansion.investments + stores.investments + specialty.investments).allSatisfy {
            $0.addedStockCost > 0 && $0.actualStock != nil
        })
        // 最初の投資に残りはない。同じ店の改装は、試算が今の在庫から数え直すので残りに含めない。
        // 専門店の工房は改装車の分しか数えず、3店目は別の店なので、前の店の空きを埋める資金も残す。
        XCTAssertEqual(expansion.investments.map(\.unfilledStockCost), [0, 0])
        XCTAssertEqual(stores.investments.first?.unfilledStockCost, 0)
        XCTAssertGreaterThan(stores.investments.last?.unfilledStockCost ?? 0, 0)
        XCTAssertEqual(specialty.investments.first?.unfilledStockCost, 0)
        XCTAssertGreaterThan(specialty.investments.last?.unfilledStockCost ?? 0, 0)

        let delegated = run(.delegated)
        let runs = [baseline, expansion, stores, specialty, loyalty, delegated]
        for run in runs {
            let name = run.plan.displayName
            XCTAssertEqual(run.yearly.map(\.weeks), [48, 12], name)
            XCTAssertEqual(run.yearly[0].sales + run.yearly[0].consignedSales, run.checkpoints[0].cumulativeSales, name)
            XCTAssertGreaterThanOrEqual(run.yearly[0].consigned, run.yearly[0].consignedSales, name)
        }
        // 見通しと実績は、4週ごとに営業中の店の数だけ控え、実績の台数は毎週の記録と合う。
        XCTAssertEqual(baseline.forecasts.map(\.turn), Array(stride(from: 0, to: 60, by: 4)))
        XCTAssertEqual(baseline.forecasts.reduce(0) { $0 + $1.sales }, baseline.yearly.reduce(0) { $0 + $1.sales })
        XCTAssertTrue(Set(stores.forecasts.map(\.store)).isSuperset(of: [1, 2]))
        // 担当者を置かない型では、凍結したネットオークションから仕入れない。
        XCTAssertEqual(baseline.networkAuctionShare, 0)
        let markdown = GrowthStrategyReport(generatedAt: "", seeds: [1], years: 1, elapsedSeconds: 0, runs: runs).markdown()
        XCTAssertTrue(runs.allSatisfy { markdown.contains("| \($0.plan.displayName) | 1 | 1/1 | ") })
    }

    /// 固定客の型は、組数によらず、3年目の初めに整備工場を入れる。
    func testLoyaltyPlanOpensTheWorkshopInTheThirdYear() {
        let turn = GrowthStrategyRunner.workshopTurn
        let run = GrowthStrategyRunner.run(seed: 1, plan: .loyalty, horizonWeeks: turn + 4) {
            Self.makeHealthy($0, addsCustomers: false)
        }.run
        XCTAssertEqual(run.investments.map(\.turn), [turn])
        XCTAssertEqual(run.investments.map(\.addedStockCost), [0])
        XCTAssertEqual(run.investments.map(\.assumedStock), [nil])
        XCTAssertEqual(run.workshopOpened?.turn, turn)
        XCTAssertEqual(run.invariantViolations, [])
        let customers = run.workshopOpened?.customers ?? 0
        XCTAssertGreaterThan(customers, 0)
        let markdown = GrowthStrategyReport(generatedAt: "", seeds: [1], years: 3, elapsedSeconds: 0, runs: [run]).markdown()
        XCTAssertTrue(markdown.contains("\(turn)週に整備工場（固定客\(customers)組）"), markdown)
    }

    /// 「社員まかせ」は、任せる週までは社長の運営とまったく同じで、その後は社員だけが売買する。
    func testStaffRunTheShopAloneAfterTheHandover() {
        func run(_ plan: GrowthPlan, watch: @escaping (GameEngine) -> Void = { _ in }) -> (run: GrowthRun, weeks: [GrowthWeekLine]) {
            GrowthStrategyRunner.run(seed: 1_000_003, plan: plan, horizonWeeks: 48, prepare: watch)
        }
        var channels: Set<String> = []
        let handover = GrowthStrategyRunner.handoverTurn
        let owner = run(.none)
        let staff = run(.delegated) { game in
            // 週の初めに、直前の週の売り方を見る。社長が売れば「店頭販売」が混ざる。「AA出品」は、仕入れ担当が出した売れ残り。
            guard game.turn > handover, let store = game.stores.first else { return }
            for case .sale(_, _, _, _, _, _, _, _, _, let detail) in game.lastReport?.vehicleTransactions ?? [] {
                channels.insert(detail.channel)
            }
            XCTAssertNil(store.manager)
            XCTAssertEqual(store.salesControlMode, .employee)
            // 「店に任せる」は、整備の担当がいなくても外注の手配を社員に任せる。
            XCTAssertEqual(store.serviceControlMode, .employee)
        }
        XCTAssertEqual(staff.weeks.prefix(handover).map(\.text), owner.weeks.prefix(handover).map(\.text))
        XCTAssertNotEqual(staff.weeks.map(\.text), owner.weeks.map(\.text))
        XCTAssertEqual(channels.subtracting(["AA出品"]), ["営業担当販売"])
        XCTAssertEqual(staff.run.investments, [])
        XCTAssertEqual(staff.run.managers, [])
        XCTAssertGreaterThan(staff.run.yearly[0].personnel, owner.run.yearly[0].personnel)
        XCTAssertEqual(staff.run.invariantViolations, [])
    }

    /// 看板、不況の守り、提案の型も、途中で止まらずに進み、変えるまでは比べる相手と同じ道をたどる。
    func testSignboardDefenseAndProposalPlansFollowTheirBaseline() {
        func run(_ plan: GrowthPlan) -> GrowthRun {
            GrowthStrategyRunner.run(seed: 1_000_003, plan: plan, horizonWeeks: 60).run
        }
        let owner = run(.none), staff = run(.delegated)
        let handover = GrowthStrategyRunner.handoverTurn
        let others = [GrowthPlan.signboard, .thrift, .lighten, .proposals].map(run)
        for result in others {
            let name = result.plan.displayName
            let baseline = result.plan == .signboard ? owner : staff
            XCTAssertEqual(result.completedWeeks, 60, name)
            XCTAssertEqual(result.invariantViolations, [], name)
            XCTAssertEqual(result.investments, [], name)
            XCTAssertEqual(Array(result.weeklyBalance.prefix(handover)), Array(baseline.weeklyBalance.prefix(handover)), name)
            XCTAssertEqual(result.downturns, baseline.downturns, name)
        }
        XCTAssertNotNil(others[0].signboard)
        XCTAssertGreaterThan(others[3].receivedProposals, 0)
        let markdown = GrowthStrategyReport(
            generatedAt: "", seeds: [1_000_003], years: 1, elapsedSeconds: 0, runs: [owner, staff] + others
        ).markdown()
        XCTAssertTrue(markdown.contains("## 不況のときと、ふだんの差"))
        XCTAssertTrue(markdown.contains("## 提案の見込みと実際"))
    }

    /// 差は同じシードどうしで取り、緊急融資で生き延びた会社と倒産した会社を分けて数える。
    func testReportComparesTheStaffWithTheOwner() {
        func run(_ seed: Int, _ plan: GrowthPlan, profit: Int, loans: Int = 0, bankrupt: Bool = false) -> GrowthRun {
            var year = GrowthYear(year: 1)
            year.weeks = 48
            year.visitors = 100
            year.sales = 20
            year.operatingProfit = profit * 12
            year.faultyStockWeeks = plan == .delegated ? 96 : 0
            year.emergencyLoans = loans
            year.maximumDebt = 3_000
            return Self.run(seed: seed, plan: plan, bankrupt: bankrupt, yearly: [year])
        }
        let runs = [
            run(1, .none, profit: 100), run(1, .delegated, profit: 40, loans: 2),
            run(2, .none, profit: 200), run(2, .delegated, profit: -60, loans: 1, bankrupt: true)
        ]
        let markdown = GrowthStrategyReport(generatedAt: "", seeds: [1, 2], years: 1, elapsedSeconds: 0, runs: runs).markdown()
        XCTAssertTrue(markdown.contains(
            "| 1 | 2/2 | 150 → -10（-160） | 20.0% → 20.0%（+0.0） | 0.0 → 0.0（+0.0） | 0 → 0（+0） | 0.0 → 0.0（+0.0） | 0.0 → 2.0（+2.0） | "
                + "0/2 → 1/2 | 0/2 → 2/2（計3回） | 3000 → 3000（+0） |"
        ), markdown)
        XCTAssertTrue(markdown.contains("| 社員まかせ | 1/2 | 2/2（計3回） |"), markdown)
        // 投資をしない型は、投資の回収の表に出さない。
        XCTAssertFalse(markdown.contains("| 社員まかせ | 0/2回の検証"), markdown)
    }

    /// 「今後4週間の見通し」は、幅の端も入ったと数え、外れた向きを分けて出す。
    func testReportCountsHowOftenTheForecastHeld() {
        func check(sales: Int, profit: Int, consigned: Int = 0) -> GrowthForecastCheck {
            GrowthForecastCheck(
                turn: 0, store: 1, salesLow: 2, salesHigh: 4, profitLow: -100, profitHigh: 0,
                sales: sales, profit: profit, consignedProfit: consigned
            )
        }
        let run = Self.run(seed: 1, plan: .none, forecasts: [
            check(sales: 2, profit: 0), check(sales: 4, profit: -102), check(sales: 1, profit: -200, consigned: -40), check(sales: 3, profit: 20)
        ])
        let markdown = GrowthStrategyReport(generatedAt: "", seeds: [1], years: 1, elapsedSeconds: 0, runs: [run]).markdown()
        XCTAssertTrue(markdown.contains(
            "| 何も広げない | 4 | 75% | 25% | 0% | 3.0 → 2.5 | 25% | 50% | 25% | -50 → -51 | -10.0 |"
        ), markdown)

        // 1台ごとに赤字なら、台数の多いほうの利益が低くなる。
        let reversed = GrowthForecastCheck(
            turn: 0, store: 1, salesLow: 1, salesHigh: 2, profitLow: -50, profitHigh: -80, sales: 1, profit: -60
        )
        XCTAssertEqual(reversed.profitSide, 0)
    }

    func testInvestmentIsRecoveredWhenTheGapReachesTheCostSoFar() {
        func run(_ balance: [Int], _ investments: [GrowthInvestment] = []) -> GrowthRun {
            Self.run(seed: 1, plan: .stores, investments: investments, weeklyBalance: balance)
        }
        func investment(turn: Int, cost: Int) -> GrowthInvestment {
            GrowthInvestment(
                turn: turn, title: "", cost: cost, loan: 0, addedMonthlyCost: 0, addedStockCost: 0, unfilledStockCost: 0,
                forecast: nil, assumedStock: nil, stockLabel: nil, actualStock: nil, actualMonthlyGain: nil, recoveredTurn: nil
            )
        }
        // 差は4週目まで0、その後は毎週10ずつ開く。
        let baseline = run(Array(repeating: 100, count: 12))
        var result = run(
            (1...12).map { 100 + max(0, $0 - 4) * 10 },
            [investment(turn: 4, cost: 30), investment(turn: 8, cost: 40), investment(turn: 8, cost: 20)]
        )
        result.compare(with: baseline)
        XCTAssertEqual(result.investments.map(\.recoveredTurn), [7, 11, nil])
        XCTAssertEqual(result.investments.map(\.actualMonthlyGain), [40, nil, 40])
        XCTAssertEqual(result.netGain(over: baseline), 80 - 90)
    }

    /// 投資の後だけの、「何も広げない型」との差を、項目ごとに1か月あたりで並べる。
    func testInvestmentIsComparedItemByItem() {
        let quiet = GrowthItems(gross: 50, premises: 20, consignmentLoss: 10)
        let busy = GrowthItems(gross: 90, commission: 4, premises: 45, payroll: 6, interest: 1, consignmentLoss: 5)
        XCTAssertEqual(busy.net, 90 - 4 - 45 - 6 - 1 - 5)
        let forecast = GrowthInvestment.Forecast(
            monthlyGain: 60, pessimisticGain: 0, optimisticGain: 120, paybackMonths: 1, weeksToCertification: nil,
            expectedStock: 8, items: GrowthItems(gross: 200, premises: 100, payroll: 40)
        )
        var result = Self.run(
            seed: 1, plan: .stores,
            investments: [GrowthInvestment(
                turn: 4, title: "2店目を出店", cost: 30, loan: 0, addedMonthlyCost: 0, addedStockCost: 0, unfilledStockCost: 0,
                forecast: forecast, assumedStock: 12, stockLabel: "店頭", actualStock: nil, actualMonthlyGain: nil, recoveredTurn: nil
            )],
            weeklyBalance: (1...12).map { max(0, $0 - 4) * 20 },
            weeklyItems: Array(repeating: quiet, count: 4) + Array(repeating: busy, count: 8)
        )
        let baseline = Self.run(
            seed: 1, plan: .none, weeklyBalance: Array(repeating: 0, count: 12), weeklyItems: Array(repeating: quiet, count: 12)
        )
        result.compare(with: baseline)
        XCTAssertEqual(result.investments[0].actualItems, GrowthItems(
            gross: 160, commission: 16, premises: 100, payroll: 24, interest: 4, consignmentLoss: -20
        ))

        let markdown = GrowthStrategyReport(
            generatedAt: "", seeds: [1], years: 1, elapsedSeconds: 0, runs: [baseline, result]
        ).markdown()
        // 週に20ずつ開く差は月80。項目の合計は36なので、残りの44がその他。
        XCTAssertTrue(markdown.contains(
            "| 1 | 4 | 2店目を出店 | 12 → 8 | 200 → 160 | 0 → 16 | 0 → 0 | 100 → 100 | 40 → 24 | 0 → 0 | 0 → 4 | 0 → -20 | 60 → 80 | 44 |"
        ))
    }

    /// 投資額と支出3か月分のほかに、増える展示枠を埋める資金も要る。
    func testInvestmentNeedsCashForTheAddedStock() {
        func obstacle(funds: Int) -> String? {
            GrowthStrategyRunner.fundingObstacle(funds: funds, cost: 2_000, reserve: 900, stockCost: 1_500)
        }
        XCTAssertEqual(obstacle(funds: 2_899), "投資後の現金が支出3か月分に足りない")
        XCTAssertEqual(obstacle(funds: 2_900), "在庫の資金まで入れると足りない")
        XCTAssertEqual(obstacle(funds: 4_399), "在庫の資金まで入れると足りない")
        XCTAssertNil(obstacle(funds: 4_400))
    }

    /// 前の投資の空きを埋める資金は、今回の試算が同じ店に積み増す台数を除いて数える。
    func testUnfilledStockFromEarlierInvestmentsIsCountedOnce() {
        func cost(held: Int, covered: Int) -> Int {
            GrowthStrategyRunner.unfilledStockCost(target: 28, held: held, covered: covered, unitCost: 350)
        }
        XCTAssertEqual(cost(held: 8, covered: 0), 7_000)
        XCTAssertEqual(cost(held: 8, covered: 4), 5_600)
        XCTAssertEqual(cost(held: 8, covered: 48), 0)
        XCTAssertEqual(cost(held: 30, covered: 0), 0)
    }

    private static func run(
        seed: Int, plan: GrowthPlan, bankrupt: Bool = false, investments: [GrowthInvestment] = [],
        yearly: [GrowthYear] = [], forecasts: [GrowthForecastCheck] = [], weeklyBalance: [Int] = [],
        weeklyItems: [GrowthItems] = []
    ) -> GrowthRun {
        GrowthRun(
            seed: seed, plan: plan, foundingDistrict: "", specialty: nil, requestedWeeks: 48, completedWeeks: 48,
            bankrupt: bankrupt, minimumCash: 0, maximumDebt: 0, investments: investments, managers: [],
            secondStoreTurn: nil, certifiedTurn: nil, workshopOpened: nil, customersCoveredCost: nil,
            networkAuctionShare: 0, bestTwelveWeekProfit: nil, postponed: [:], checkpoints: [], yearly: yearly,
            forecasts: forecasts, weeklyBalance: weeklyBalance, weeklyItems: weeklyItems,
            invariantViolations: []
        )
    }

    /// 現金、黒字、固定客がそろった会社にする。
    private static func makeHealthy(_ game: GameEngine, addsCustomers: Bool = true) {
        game.cash = max(game.cash, 60_000)
        if let report = game.reports.first, report.ordinaryProfit <= 0,
           let data = try? JSONEncoder().encode(report),
           var fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            fields["operatingProfit"] = 100 + report.interest
            if let changed = try? JSONSerialization.data(withJSONObject: fields),
               let profitable = try? JSONDecoder().decode(MonthlyReport.self, from: changed) {
                game.reports[0] = profitable
            }
        }
        guard addsCustomers, let store = game.stores.first, let model = VehicleCatalog.all.first,
              store.customers.count <= 120 else { return }
        game.stores[0].customers += (0...120).map { index in
            ServiceCustomer(
                modelID: model.id, category: model.category, modelYear: 2020, mileage: 40_000, quality: 0.8,
                soldTurn: game.turn, inspectionTurn: game.turn + 24 + index % 72
            )
        }
    }

    private func attach(_ data: Data, name: String, type: String) {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: type)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 「1...10」か「1,2,3」。
    private static func seeds(_ raw: String?) -> [Int]? {
        guard let raw else { return nil }
        let bounds = raw.components(separatedBy: "...").compactMap(Int.init)
        if bounds.count == 2, bounds[0] <= bounds[1] { return Array(bounds[0]...bounds[1]) }
        let values = raw.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        return values.isEmpty ? nil : values
    }
}
