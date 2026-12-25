import Foundation
@testable import UsedCarCity

/// 成長戦略の長期検証で比べる5つの型。`none` に戦略を1つだけ足したものがほかの4つ。
enum GrowthPlan: String, Codable, CaseIterable {
    case none, expansion, stores, specialty, loyalty

    var displayName: String {
        switch self {
        case .none: "何も広げない"
        case .expansion: "大型化"
        case .stores: "多店舗と店長"
        case .specialty: "専門店"
        case .loyalty: "固定客"
        }
    }
}

/// 投資の判断と、そのときゲームが見せる試算。試算は記録するだけで、判断には使わない。
struct GrowthInvestment: Codable, Equatable {
    struct Forecast: Codable, Equatable {
        var monthlyGain: Int
        var pessimisticGain: Int
        var optimisticGain: Int
        /// 回収の見込みがなければ nil。
        var paybackMonths: Int?
        /// 専門店だけ。認定までの見込み週数。
        var weeksToCertification: Int?
    }

    var turn: Int
    var title: String
    var cost: Int
    var loan: Int
    /// 投資で増える月の固定費と人件費。投資の条件の計算に使った額。
    var addedMonthlyCost: Int
    var forecast: Forecast?
    /// 次の投資か検証の終わりまでに、「何も広げない型」との差が月にどれだけ開いたか。
    var actualMonthlyGain: Int?
    /// 差の累計が、ここまでの投資額の合計に初めて届いた週。
    var recoveredTurn: Int?
}

struct GrowthManagerPlacement: Codable, Equatable {
    var turn: Int
    var storeName: String
    var monthlySalary: Int
    /// 全店の営業利益。店長を置く前の12週と、置いた後の12週。
    var profitBefore: Int
    var profitAfter: Int?
}

struct GrowthCheckpoint: Codable, Equatable {
    var years: Int
    var bankrupt: Bool
    var cash: Int
    var debt: Int
    var companyValue: Int
    var stores: Int
    var cumulativeSales: Int
    var customers: Int
}

struct GrowthRun: Codable, Equatable {
    var seed: Int
    var plan: GrowthPlan
    var foundingDistrict: String
    var specialty: String?
    var requestedWeeks: Int
    var completedWeeks: Int
    var bankrupt: Bool
    var minimumCash: Int
    var maximumDebt: Int
    var investments: [GrowthInvestment]
    var managers: [GrowthManagerPlacement]
    var secondStoreTurn: Int?
    var certifiedTurn: Int?
    /// 整備工場を入れた後、固定客の4週分の粗利が、案内・工場・整備担当の月の費用を初めて上回った週。
    var customersCoverCostTurn: Int?
    /// 仕入れ台数に占めるネットオークションの割合。
    var networkAuctionShare: Double
    /// 連続12週の営業利益の合計の、最も良かった値。投資の条件までの遠さを見る。
    var bestTwelveWeekProfit: Int?
    /// 投資を見送った月ごとの理由と回数。
    var postponed: [String: Int]
    var checkpoints: [GrowthCheckpoint]
    /// 週末ごとの営業の累計。現金−借入＋在庫と輸送中の車の仕入れ値＋これまでの投資額。
    var weeklyBalance: [Int]
    var invariantViolations: [String]
}

/// 毎週の要点を1行にしたもの。ゲームの計算を整理したときに、結果が変わらないことを確かめる。
struct GrowthWeekLine: Equatable {
    var turn: Int
    var cash: Int
    var debt: Int
    var inventory: Int
    var sales: Int
    var grossProfit: Int

    var text: String { "\(turn),\(cash),\(debt),\(inventory),\(sales),\(grossProfit)" }
}

@MainActor
final class GrowthStrategyRunner {
    /// 投資を始めてよい週と、投資後に手元へ残す支出の月数。
    static let firstInvestmentTurn = 24
    static let reserveMonths = 3
    /// 自社で車検を受け始める固定客の組数。
    static let customersForWorkshop = 120
    static let specialtyDisplayTarget = 4
    static let maximumStores = 3
    static let storeType = StoreType.standard

    private typealias Shared = LongTermSimulationRunner

    let game = GameEngine(persistenceEnabled: false)
    let seed: Int
    let plan: GrowthPlan
    let shop: SpecialtyShop
    private(set) var weeks: [GrowthWeekLine] = []
    private var ledger = Shared.Ledger()
    private var state = Shared.RunState()
    private var foundingStoreID: UUID?
    private var openedStores: Set<UUID> = []
    private var investments: [GrowthInvestment] = []
    private var invested = 0
    private var balances: [Int] = []
    private var operatingProfits: [Int] = []
    private var managers: [GrowthManagerPlacement] = []
    private var secondStoreTurn: Int?
    private var certifiedTurn: Int?
    private var customersCoverCostTurn: Int?
    private var postponed: [String: Int] = [:]
    private var checkpoints: [GrowthCheckpoint] = []

    private let prepare: ((GameEngine) -> Void)?

    private init(seed: Int, plan: GrowthPlan, prepare: ((GameEngine) -> Void)?) {
        self.seed = seed
        self.plan = plan
        self.prepare = prepare
        // シード1から順に7種類を割り当てる。10シードで全種類を1回は試せる。
        let shops = SpecialtyShop.allCases
        shop = shops[((seed - 1) % shops.count + shops.count) % shops.count]
    }

    /// `prepare` は、自動プレイヤー自体の動作を短く確かめるテストが、週の初めに会社の状態を整えるために使う。
    static func run(
        seed: Int, plan: GrowthPlan, horizonWeeks: Int, prepare: ((GameEngine) -> Void)? = nil
    ) -> (run: GrowthRun, weeks: [GrowthWeekLine]) {
        let runner = GrowthStrategyRunner(seed: seed, plan: plan, prepare: prepare)
        let result = runner.play(horizonWeeks: horizonWeeks)
        return (result, runner.weeks)
    }

    // MARK: - 進行

    private func play(horizonWeeks: Int) -> GrowthRun {
        game.simulationTransactionHandler = { [unowned self] in ledger.record($0) }
        game.startNewGame(simulationSeed: seed)
        // 5つの型で同じ土地から始める。大型化できるように、隣に土地が空いている区画を選ぶ。
        let founded = Shared.bootstrap(
            game: game, strategy: .adaptive, businessType: nil, state: &state,
            isEligible: { [game] in Self.canGrow(on: $0, game: game) }
        )
        foundingStoreID = game.stores.first?.id
        openedStores = Set(game.stores.map(\.id))
        let target = min(480, max(1, horizonWeeks))

        while founded, game.turn < target, !game.gameOver {
            prepare?(game)
            state.minimumCash = min(state.minimumCash, game.cash)
            state.maximumDebt = max(state.maximumDebt, game.debt)
            Shared.handleEmergency(game: game, strategy: .adaptive, state: &state)
            stockNewStores()
            if game.turn.isMultiple(of: 4) { runMonthlyOperations() }
            Shared.executeAdaptiveWeeklyOperations(game: game)
            if plan == .specialty, !investments.isEmpty { runSpecialtyWorkshop() }

            let previousTurn = game.turn
            game.advanceWeek()
            guard game.turn == previousTurn + 1 else {
                state.invariantViolations.append("週進行が turn \(previousTurn) で停止")
                break
            }
            recordWeek()
            Shared.validate(game: game, state: &state)
        }
        if !founded { state.invariantViolations.append("通常の創業条件で店舗を開設できませんでした") }
        return result(requestedWeeks: target)
    }

    private static func canGrow(on plot: LandPlot, game: GameEngine) -> Bool {
        CityAssetCatalog.definition(for: StoreType.roadside.cityAssetID).allowedDistricts.contains(plot.district)
            && game.footprintPlots(startingAt: plot, type: .roadside, mode: .lease).count
                == StoreType.roadside.requiredGridCells
    }

    /// 全型共通の月次の運営。違うのは `pursueGrowth` と、戦略で増える担当だけ。
    private func runMonthlyOperations() {
        for store in game.stores where store.isOperational {
            Shared.configureAutomation(storeID: store.id, game: game, strategy: .adaptive)
            for (role, count) in requiredStaff(at: store) {
                Shared.fillRole(role, count: count, storeID: store.id, game: game)
            }
            Shared.managePricing(storeID: store.id, game: game, strategy: .adaptive)
        }
        pursueGrowth()
        for store in game.stores where store.isOperational {
            Shared.manageProcurement(storeID: store.id, game: game, strategy: .adaptive)
        }
    }

    private func requiredStaff(at store: Store) -> [(EmployeeAssignment, Int)] {
        var staff: [(EmployeeAssignment, Int)] = [(.sales, 1), (.procurement, 1)]
        guard store.id == foundingStoreID else { return staff }
        // 展示が倍になる大型店では、1人の販売担当では客をさばけない。
        if plan == .expansion, store.type == .roadside { staff[0].1 = 2 }
        if [.specialty, .loyalty].contains(plan), !investments.isEmpty { staff.append((.service, 1)) }
        return staff
    }

    /// 開店した店に、創業店と同じ最初の在庫と担当をそろえ、店長を置く。
    private func stockNewStores() {
        for store in game.stores where store.isOperational && !openedStores.contains(store.id) {
            openedStores.insert(store.id)
            for category in store.marketPolicy.priorityCategories.sorted(by: { $0.rawValue < $1.rawValue }) {
                _ = game.buyInventory(category: category, count: 2, storeID: store.id)
            }
            for role in [EmployeeAssignment.sales, .procurement] {
                Shared.fillRole(role, count: 1, storeID: store.id, game: game)
            }
            Shared.configureAutomation(storeID: store.id, game: game, strategy: .adaptive)
            guard let manager = bestCandidate(for: .manager, at: store.id),
                  game.appointManager(manager.id, at: store.id) else { continue }
            managers.append(GrowthManagerPlacement(
                turn: game.turn, storeName: store.name, monthlySalary: manager.monthlySalary,
                profitBefore: operatingProfits.suffix(12).reduce(0, +), profitAfter: nil
            ))
        }
    }

    // MARK: - 投資

    private func pursueGrowth() {
        guard game.turn >= Self.firstInvestmentTurn,
              let store = game.stores.first(where: { $0.id == foundingStoreID }) else { return }
        switch plan {
        case .none:
            break
        case .expansion:
            expand(store)
        case .stores:
            openNextStore(like: store)
        case .specialty:
            specialize(store)
        case .loyalty:
            // 案内は月4万円の経費で、投資ではないので黒字の条件は付けない。
            if store.carePlan == .none { game.setCarePlan(.mail, at: store.id) }
            serveCustomersInHouse(store)
        }
    }

    private func expand(_ store: Store) {
        let next: StoreType
        switch store.type {
        case .small: next = .standard
        case .standard: next = .roadside
        case .roadside, .premium, .service: return
        }
        guard !store.isRenovating, let quote = game.renovationQuote(for: store.id, to: next) else { return }
        if let obstacle = quote.obstacle { return postpone("改装できない：\(obstacle.message)") }
        let forecast = game.expansionForecast(
            storeID: store.id, to: next, stock: targetStock(for: next), hiresSalesperson: true
        )
        invest(
            "\(next.name)へ改装", cost: quote.cost,
            addedMonthlyCost: quote.monthlyCostIncrease + salary(for: .sales),
            forecast: forecast.map { Self.summary(of: $0) }
        ) { game.renovateStore(store.id, to: next) }
    }

    private func openNextStore(like reference: Store) {
        guard game.stores.count < Self.maximumStores else { return }
        guard game.stores.allSatisfy({ $0.isOperational && !$0.isRenovating }) else { return postpone("前の店が開店前") }
        let type = Self.storeType
        // 土地を比べるのは重いので、先に黒字と、土地代を除いた資金の条件を確かめる。
        guard isProfitable else { return postpone("直近12週が赤字") }
        guard let plot = bestPlot(for: type) else { return postpone("空き区画なし") }
        let footprint = game.footprintPlots(startingAt: plot, type: type, mode: .lease)
        let policy = StoreMarketPolicy(
            priorityCategories: Set(Shared.openingCategories(for: plot.district, game: game)),
            targetPurpose: Shared.foundingPurpose(for: plot.district),
            acceptedConditions: reference.marketPolicy.acceptedConditions
        )
        let forecast = game.openingForecast(
            on: plot, type: type, mode: .lease, stock: targetStock(for: type),
            hiresSalesperson: true, hiresManager: true
        )
        let opened = invest(
            "\(game.stores.count + 1)店目を出店", cost: game.totalBuildCost(for: footprint, type: type, mode: .lease),
            addedMonthlyCost: type.monthlyFixedCost + footprint.reduce(0) { $0 + $1.monthlyRent }
                + salary(for: .sales) + salary(for: .procurement) + salary(for: .manager),
            forecast: forecast.map { Self.summary(of: $0) }
        ) {
            game.buildStore(on: plot, type: type, mode: .lease, marketPolicy: policy, loanAmount: 0)
        }
        if opened, secondStoreTurn == nil { secondStoreTurn = game.turn }
    }

    private func bestPlot(for type: StoreType) -> LandPlot? {
        game.plots.filter {
            guard $0.development == nil, case .available = $0.occupant else { return false }
            return game.footprintPlots(startingAt: $0, type: type, mode: .lease).count == type.requiredGridCells
        }.map { plot in
            let policy = StoreMarketPolicy(
                priorityCategories: Set(Shared.openingCategories(for: plot.district, game: game)),
                targetPurpose: Shared.foundingPurpose(for: plot.district)
            )
            return (plot: plot, sales: game.estimatedSales(for: plot, type: type, marketPolicy: policy).upperBound)
        }.min {
            ($0.sales, -$0.plot.monthlyRent, -$0.plot.id) > ($1.sales, -$1.plot.monthlyRent, -$1.plot.id)
        }?.plot
    }

    private func specialize(_ store: Store) {
        guard investments.isEmpty else { return }
        let facility = shop.facility
        guard !store.isRenovating, !store.facilities.contains(facility) else { return }
        let forecast = game.specialtyForecast(
            storeID: store.id, shop: shop, stock: Self.specialtyDisplayTarget, technicians: 1
        )
        invest(
            "\(shop.name)（\(facility.name)）", cost: facility.installationCost,
            addedMonthlyCost: facility.monthlyCost + salary(for: .service),
            forecast: forecast.map { Self.summary(of: $0.growth, weeksToCertification: $0.weeksToCertification) }
        ) {
            guard game.installFacility(facility, at: store.id) else { return false }
            game.focusStore(store.id, on: shop)
            Shared.fillRole(.service, count: 1, storeID: store.id, game: game)
            return true
        }
    }

    private func serveCustomersInHouse(_ store: Store) {
        guard investments.isEmpty else { return }
        guard store.customers.count > Self.customersForWorkshop else {
            return postpone("固定客が\(Self.customersForWorkshop)組以下")
        }
        let facility = StoreFacility.serviceWorkshop
        let forecast = game.afterServiceForecast(
            storeID: store.id, care: store.carePlan, technicians: 1, installsWorkshop: true
        )
        invest(
            "\(facility.name)で車検を自社対応", cost: facility.installationCost,
            addedMonthlyCost: facility.monthlyCost + salary(for: .service),
            forecast: forecast.map { Self.summary(of: $0.growth) }
        ) {
            guard game.installFacility(facility, at: store.id) else { return false }
            Shared.fillRole(.service, count: 1, storeID: store.id, game: game)
            return true
        }
    }

    private var isProfitable: Bool {
        game.reports.count >= 12 && Shared.rollingProfit(game: game, weeks: 12) > 0
    }

    /// 4つの戦略で共通の投資の条件。直近12週が黒字で、投資後に、増える費用も含めた支出の
    /// 3か月分の現金が残ること。足りない分は、借入残高が限度額の半分に届くまで借りる。
    @discardableResult
    private func invest(
        _ title: String, cost: Int, addedMonthlyCost: Int, forecast: GrowthInvestment.Forecast?,
        perform: () -> Bool
    ) -> Bool {
        guard isProfitable else { postpone("直近12週が赤字"); return false }
        let reserve = (Shared.companyMonthlyCashCost(game) + addedMonthlyCost) * Self.reserveMonths
        let shortage = max(0, cost + reserve - game.cash)
        let credit = max(0, game.borrowingLimit / 2 - game.debt)
        let loan = min(credit, Shared.roundedUpToThousand(shortage))
        guard loan >= shortage else { postpone("投資後の現金が3か月分に足りない"); return false }

        if loan > 0 { game.borrow(loan) }
        let cashBefore = game.cash
        guard perform() else {
            if loan > 0 { game.repay(loan) }
            postpone("手続きが通らない")
            return false
        }
        let spent = cashBefore - game.cash
        invested += spent
        investments.append(GrowthInvestment(
            turn: game.turn, title: title, cost: spent, loan: loan, addedMonthlyCost: addedMonthlyCost,
            forecast: forecast, actualMonthlyGain: nil, recoveredTurn: nil
        ))
        return true
    }

    private func postpone(_ reason: String) {
        postponed[reason, default: 0] += 1
    }

    private func targetStock(for type: StoreType) -> Int {
        Int((Double(type.capacity) * SimulationStrategy.adaptive.inventoryRatio).rounded())
    }

    private func bestCandidate(for role: EmployeeAssignment, at storeID: UUID) -> StoreEmployee? {
        game.employeeCandidates(for: storeID).max { Shared.skill($0, for: role) < Shared.skill($1, for: role) }
    }

    /// 今週の求人で、その担当に選ぶ人の月給。
    private func salary(for role: EmployeeAssignment) -> Int {
        foundingStoreID.flatMap { bestCandidate(for: role, at: $0)?.monthlySalary } ?? 0
    }

    private static func summary(
        of forecast: GrowthForecast, weeksToCertification: Int? = nil
    ) -> GrowthInvestment.Forecast {
        .init(
            monthlyGain: forecast.expected.monthlyGain,
            pessimisticGain: forecast.pessimistic.monthlyGain,
            optimisticGain: forecast.optimistic.monthlyGain,
            paybackMonths: forecast.expected.paybackMonths,
            weeksToCertification: weeksToCertification
        )
    }

    // MARK: - 専門店の仕事

    /// 持ち込みを受け、店頭に並べる専門の車を決まった台数まで仕上げる。
    private func runSpecialtyWorkshop() {
        guard let storeID = foundingStoreID,
              let store = game.stores.first(where: { $0.id == storeID }), store.isOperational,
              game.cash > Shared.reserveAmount(game: game, strategy: .adaptive) else { return }
        for order in game.customizationOrders(for: storeID)
            .filter({ $0.status == .pending && $0.expectedGrossProfit > 0 })
            .sorted(by: { $0.expectedGrossProfit > $1.expectedGrossProfit }) {
            _ = game.acceptCustomizationOrder(order.id)
        }
        if shop == .classic { bidForClassic(at: store) }

        let displayed = store.inventory.filter { unit in
            shop.productKinds.contains(game.marketProductKind(for: unit))
                || unit.workshopProject.map { shop.projects.contains($0.kind) } == true
        }.reduce(0) { $0 + $1.count }
        // 旧車は並べるだけで専門の車に数えるので、仕上げの実績がまだなら1台は再生する。
        let needsFirstProject = shop == .classic && (store.completedProjects[.refurbishment] ?? 0) == 0
        guard displayed < Self.specialtyDisplayTarget || needsFirstProject else { return }
        let categories = game.specialtyCategories(for: shop)
        let choices = store.inventory.filter {
            $0.count > 0 && !$0.isInWorkshop && !$0.isReserved && $0.fault == .none
                && categories.contains($0.category)
                && (shop == .classic ? $0.isRareClassic : !shop.productKinds.contains(game.marketProductKind(for: $0)))
        }.flatMap { unit in
            shop.projects.compactMap { kind -> (unit: UUID, kind: WorkshopProjectKind, profit: Int)? in
                game.workshopProjectPreview(storeID: storeID, inventoryID: unit.id, kind: kind).map {
                    (unit.id, kind, $0.projectedSalePrice - unit.averageCost - $0.cost)
                }
            }
        }
        guard let best = choices.max(by: { $0.profit < $1.profit }), best.profit > 0 else { return }
        _ = game.startWorkshopProject(storeID: storeID, inventoryID: best.unit, kind: best.kind)
    }

    /// 旧車は社員の仕入れ指示では狙えないので、認定に要る2台までオーナーが会場で入札する。
    private func bidForClassic(at store: Store) {
        func isClassic(_ modelID: String?) -> Bool {
            modelID.flatMap { VehicleCatalog.entry(id: $0) }?.isRareClassic == true
        }
        let held = store.inventory.filter(\.isRareClassic).reduce(0) { $0 + $1.count }
            + game.inboundShipments.filter { $0.storeID == store.id && isClassic($0.modelID) }.count
        guard held < shop.requiredClassicStock else { return }
        let funds = game.cash - Shared.reserveAmount(game: game, strategy: .adaptive)
        let listing = game.auctionListings
            .filter { isClassic($0.modelID) && $0.fault == .none && $0.marketPrice + $0.lane.fee + $0.lane.shippingCost <= funds }
            .min { ($0.marketPrice, $0.modelID ?? "") < ($1.marketPrice, $1.modelID ?? "") }
        guard let listing else { return }
        _ = game.reserveBid(
            listingID: listing.id, storeID: store.id, maxPrice: max(listing.reservePrice, listing.marketPrice)
        )
    }

    // MARK: - 記録

    private func recordWeek() {
        let report = game.lastReport
        operatingProfits.append(report?.operatingProfit ?? 0)
        balances.append(game.cash - game.debt + stockValue + invested)
        weeks.append(GrowthWeekLine(
            turn: game.turn, cash: game.cash, debt: game.debt,
            inventory: game.stores.reduce(0) { $0 + $1.inventoryCount },
            sales: report?.sales ?? 0, grossProfit: report?.grossProfit ?? 0
        ))
        for index in managers.indices where managers[index].turn + 12 == game.turn {
            managers[index].profitAfter = operatingProfits.suffix(12).reduce(0, +)
        }
        if let store = game.stores.first(where: { $0.id == foundingStoreID }) {
            if certifiedTurn == nil, !store.certifiedSpecialties.isDisjoint(with: shop.productKinds) {
                certifiedTurn = game.turn
            }
            if plan == .loyalty, customersCoverCostTurn == nil, store.handlesInspections {
                let gross = store.afterServiceWeeks.prefix(4).reduce(0) { $0 + $1.grossProfit }
                let cost = store.carePlan.monthlyCost + StoreFacility.serviceWorkshop.monthlyCost
                    + store.employees.filter { $0.assignment == .service }.reduce(0) { $0 + $1.monthlySalary }
                if gross > cost { customersCoverCostTurn = game.turn }
            }
        }
        if [48, 144, 240, 480].contains(game.turn) || game.gameOver {
            checkpoints.append(GrowthCheckpoint(
                years: Int((Double(game.turn) / 48).rounded(.up)),
                bankrupt: isBankrupt, cash: game.cash, debt: game.debt, companyValue: game.companyValue,
                stores: game.stores.count, cumulativeSales: game.careerStatistics.totalSales,
                customers: game.stores.reduce(0) { $0 + $1.customers.count }
            ))
            // 10年の終わりは、記録週とゲーム終了が重なる。
            if checkpoints.count > 1, checkpoints[checkpoints.count - 2].years == checkpoints.last?.years {
                checkpoints.remove(at: checkpoints.count - 2)
            }
        }
    }

    private var isBankrupt: Bool { game.financialDistressWeeks >= 2 }

    private var stockValue: Int {
        game.stores.flatMap(\.inventory).reduce(0) { $0 + $1.averageCost * $1.count }
            + game.inboundShipments.reduce(0) { $0 + $1.unitCost * $1.count }
            + game.auctionConsignments.reduce(0) { $0 + $1.vehicle.averageCost * $1.vehicle.count }
    }

    private func result(requestedWeeks: Int) -> GrowthRun {
        let bought = ledger.acquisitionsBySource.values.reduce(0, +)
        return GrowthRun(
            seed: seed, plan: plan,
            foundingDistrict: game.stores.first.flatMap { game.plot(id: $0.plotID)?.district.name } ?? "—",
            specialty: plan == .specialty ? shop.name : nil,
            requestedWeeks: requestedWeeks, completedWeeks: game.turn, bankrupt: isBankrupt,
            minimumCash: min(state.minimumCash, game.cash), maximumDebt: max(state.maximumDebt, game.debt),
            investments: investments, managers: managers, secondStoreTurn: secondStoreTurn,
            certifiedTurn: plan == .specialty ? certifiedTurn : nil,
            customersCoverCostTurn: customersCoverCostTurn,
            networkAuctionShare: bought == 0 ? 0
                : Double(ledger.acquisitionsBySource[ProcurementSource.networkAuction.rawValue] ?? 0) / Double(bought),
            bestTwelveWeekProfit: operatingProfits.count < 12 ? nil
                : (12...operatingProfits.count).map { operatingProfits[($0 - 12)..<$0].reduce(0, +) }.max(),
            postponed: postponed, checkpoints: checkpoints, weeklyBalance: balances,
            invariantViolations: state.invariantViolations
        )
    }
}

// MARK: - 「何も広げない型」との比較

struct GrowthStrategyReport: Codable, Equatable {
    var generatedAt: String
    var seeds: [Int]
    var years: Int
    var elapsedSeconds: Double
    var runs: [GrowthRun]

    @MainActor
    static func make(seeds: [Int], plans: [GrowthPlan], years: Int) -> GrowthStrategyReport {
        let started = Date()
        var runs: [GrowthRun] = []
        for seed in seeds {
            let baseline = GrowthStrategyRunner.run(seed: seed, plan: .none, horizonWeeks: years * 48).run
            runs.append(baseline)
            for plan in GrowthPlan.allCases where plan != .none && plans.contains(plan) {
                var run = GrowthStrategyRunner.run(seed: seed, plan: plan, horizonWeeks: years * 48).run
                run.compare(with: baseline)
                runs.append(run)
            }
        }
        return GrowthStrategyReport(
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            seeds: seeds, years: years, elapsedSeconds: Date().timeIntervalSince(started), runs: runs
        )
    }
}

extension GrowthRun {
    /// 同じシードの「何も広げない型」と営業の累計を比べ、投資ごとの実績を埋める。
    mutating func compare(with baseline: GrowthRun) {
        let weeks = min(weeklyBalance.count, baseline.weeklyBalance.count)
        // `gaps[t]` は t 週目が終わった時点の差。0週目は差がない。
        let gaps = [0] + (0..<weeks).map { weeklyBalance[$0] - baseline.weeklyBalance[$0] }
        var total = 0
        for index in investments.indices {
            let start = investments[index].turn
            total += investments[index].cost
            guard start < weeks else { continue }
            investments[index].recoveredTurn = (start + 1...weeks).first { gaps[$0] >= total }
            let end = index + 1 < investments.count ? min(weeks, investments[index + 1].turn) : weeks
            guard end - start >= 4 else { continue }
            investments[index].actualMonthlyGain = Int((Double(gaps[end] - gaps[start]) * 4 / Double(end - start)).rounded())
        }
    }

    /// 終わりの時点で、投資額を引いてもなお「何も広げない型」を上回っている額。
    func netGain(over baseline: GrowthRun) -> Int? {
        let weeks = min(weeklyBalance.count, baseline.weeklyBalance.count)
        guard weeks > 0 else { return nil }
        return weeklyBalance[weeks - 1] - baseline.weeklyBalance[weeks - 1] - investments.reduce(0) { $0 + $1.cost }
    }
}

extension GrowthStrategyReport {
    func markdown() -> String {
        let plans = GrowthPlan.allCases.filter { plan in runs.contains { $0.plan == plan } }
        func planRuns(_ plan: GrowthPlan) -> [GrowthRun] { runs.filter { $0.plan == plan } }
        func baseline(_ seed: Int) -> GrowthRun? { runs.first { $0.plan == .none && $0.seed == seed } }

        var lines = [
            "# 成長戦略の長期検証",
            "",
            "- 実行日時：\(generatedAt)",
            "- シード：\(seeds.map(String.init).joined(separator: "、"))",
            "- 期間：\(years)年。実行時間：\(Int(elapsedSeconds.rounded()))秒",
            "- 金額の単位は万円。「中央値（最小〜最大）」で示す",
            "- 回収：同じシードの「何も広げない型」との、営業の累計（現金−借入＋在庫の仕入れ値＋投資額）の差が、投資額の合計に初めて届いた週",
            "- 投資の条件：24週以降、直近12週の合計が黒字、投資後に支出の3か月分の現金が残る。借入は限度額の半分まで",
            "",
            "## 型ごとの結果"
        ]
        for years in [1, 3, 5, 10] where years <= self.years {
            lines += [
                "",
                "### \(years)年",
                "",
                "| 型 | 倒産 | 現金 | 借入 | 企業価値 | 店舗数 | 累計販売 | 固定客 |",
                "|---|---:|---:|---:|---:|---:|---:|---:|"
            ]
            for plan in plans {
                let all = planRuns(plan)
                let bankrupt = all.filter { $0.bankrupt && $0.completedWeeks <= years * 48 }.count
                let points = all.compactMap { $0.checkpoints.first { $0.years == years && !$0.bankrupt } }
                func cell(_ value: (GrowthCheckpoint) -> Int) -> String { Self.range(points.map(value)) }
                lines.append(
                    "| \(plan.displayName) | \(bankrupt)/\(all.count) | \(cell(\.cash)) | \(cell(\.debt)) | "
                        + "\(cell(\.companyValue)) | \(cell(\.stores)) | \(cell(\.cumulativeSales)) | \(cell(\.customers)) |"
                )
            }
        }

        lines += [
            "",
            "## 投資の回収",
            "",
            "| 型 | 投資した回数 | 最初に投資した週 | 投資額の合計 | 回収できた割合 | 回収までの週数 | 終わりの時点の差し引き |",
            "|---|---:|---:|---:|---:|---:|---:|"
        ]
        for plan in plans where plan != .none {
            let all = planRuns(plan)
            let acted = all.filter { !$0.investments.isEmpty }
            let recovered = acted.filter { $0.investments.last?.recoveredTurn != nil }
            let count = acted.reduce(0) { $0 + $1.investments.count }
            let firstTurns = acted.map { $0.investments[0].turn }
            let costs = acted.map { run in run.investments.reduce(0) { $0 + $1.cost } }
            let recoveryWeeks: [Int] = recovered.compactMap { run in
                run.investments.last?.recoveredTurn.map { $0 - run.investments[0].turn }
            }
            let gains: [Int] = acted.compactMap { run in baseline(run.seed).flatMap { run.netGain(over: $0) } }
            let cells = [
                plan.displayName, "\(acted.count)/\(all.count)回の検証、計\(count)件",
                Self.range(firstTurns), Self.range(costs), "\(recovered.count)/\(acted.count)",
                Self.range(recoveryWeeks), Self.range(gains)
            ]
            lines.append("| " + cells.joined(separator: " | ") + " |")
        }

        lines += [
            "",
            "## 投資した時点の試算と、その後の実績",
            "",
            "実績は、次の投資か検証の終わりまでに、「何も広げない型」との差が1か月あたりどれだけ開いたか。",
            "",
            "| 型 | シード | 週 | 内容 | 投資額 | 借入 | 試算の月の収支（幅） | 試算の回収 | 実績の月の収支 | 回収した週 |",
            "|---|---:|---:|---|---:|---:|---:|---:|---:|---:|"
        ]
        for run in runs {
            for item in run.investments {
                let forecast = item.forecast.map { "\($0.monthlyGain)（\($0.pessimisticGain)〜\($0.optimisticGain)）" } ?? "—"
                let payback = item.forecast.map { $0.paybackMonths.map { "\($0)か月" } ?? "回収困難" } ?? "—"
                lines.append(
                    "| \(run.plan.displayName) | \(run.seed) | \(item.turn) | \(item.title) | \(item.cost) | \(item.loan) | "
                        + "\(forecast) | \(payback) | \(item.actualMonthlyGain.map(String.init) ?? "—") | "
                        + "\(item.recoveredTurn.map(String.init) ?? "未回収") |"
                )
            }
        }

        lines += [
            "",
            "## 戦略ごとの節目",
            "",
            "| 型 | シード | 創業した地区 | 完走 | 節目 | 投資を見送った月数と理由 | 12週利益の最高 | ネットオークションの割合 | 最低現金 | 最大借入 |",
            "|---|---:|---|---|---|---|---:|---:|---:|---:|"
        ]
        for run in runs {
            let postponed = run.postponed.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
                .map { "\($0.key) \($0.value)" }.joined(separator: "、")
            lines.append(
                "| \(run.plan.displayName) | \(run.seed) | \(run.foundingDistrict) | "
                    + "\(run.bankrupt ? "倒産（\(run.completedWeeks)週）" : "\(run.completedWeeks)週") | "
                    + "\(milestones(of: run)) | \(postponed.isEmpty ? "—" : postponed) | "
                    + "\(run.bestTwelveWeekProfit.map(String.init) ?? "—") | "
                    + "\(String(format: "%.1f%%", run.networkAuctionShare * 100)) | \(run.minimumCash) | \(run.maximumDebt) |"
            )
        }

        let violations = runs.flatMap { run in run.invariantViolations.map { "- \(run.plan.displayName) シード\(run.seed)：\($0)" } }
        lines += ["", "## 整合性チェック", "", violations.isEmpty ? "- 違反なし" : violations.joined(separator: "\n")]
        return lines.joined(separator: "\n") + "\n"
    }

    private func milestones(of run: GrowthRun) -> String {
        var parts: [String] = []
        if let specialty = run.specialty {
            parts.append(specialty + (run.certifiedTurn.map { "：\($0)週に認定" } ?? "：認定なし"))
        }
        if let turn = run.secondStoreTurn { parts.append("2店目 \(turn)週") }
        for manager in run.managers {
            parts.append(
                "\(manager.turn)週に店長（月給\(manager.monthlySalary)）。前後12週の利益 \(manager.profitBefore)→\(manager.profitAfter.map(String.init) ?? "—")"
            )
        }
        if run.plan == .loyalty {
            parts.append(run.customersCoverCostTurn.map { "\($0)週に固定客の粗利が費用を超えた" } ?? "固定客の粗利は費用に届かず")
        }
        return parts.isEmpty ? "—" : parts.joined(separator: "、")
    }

    /// 中央値（最小〜最大）。
    private static func range(_ values: [Int]) -> String {
        guard let low = values.min(), let high = values.max() else { return "—" }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        return low == high ? "\(median)" : "\(median)（\(low)〜\(high)）"
    }
}
