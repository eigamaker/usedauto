import Foundation
@testable import UsedCarCity

/// 成長戦略の長期検証で比べる10の型。4つの戦略は `none` に投資を1つずつ足したもの。
/// `delegated` は投資をせず、`none` と同じ店の売買を途中から社員に任せきりにしたもの。
/// `signboard` は `none` の店の看板を途中で絞ったもの。
/// `thrift` と `lighten` は、`delegated` の会社が不況の間だけ守りの打ち手を使うもの。`proposals` は、`delegated` の会社の社長が、社員の提案だけを数字で選んで採用するもの。
enum GrowthPlan: String, Codable, CaseIterable {
    case none, expansion, stores, specialty, loyalty, delegated, signboard, thrift, lighten, proposals

    var displayName: String {
        switch self {
        case .none: "何も広げない"
        case .expansion: "大型化"
        case .stores: "多店舗と店長"
        case .specialty: "専門店"
        case .loyalty: "固定客"
        case .delegated: "社員まかせ"
        case .signboard: "看板を絞る"
        case .thrift: "社員まかせ＋不況で給料と利息"
        case .lighten: "社員まかせ＋不況で在庫を減らす"
        case .proposals: "提案で決める"
        }
    }

    var invests: Bool { [.expansion, .stores, .specialty, .loyalty].contains(self) }
    /// 途中から売買を社員に任せる型。
    var handsOver: Bool { [.delegated, .thrift, .lighten, .proposals].contains(self) }
}

/// 投資の判断と、そのときゲームが見せる試算。判断に使うのは、試算のうち在庫の積み増しにかかる資金だけ。
/// 収支と回収月数は、実績と比べるために記録するだけで、判断には使わない。
/// 投資の試算と実績を比べる、粗利と費用の項目。費用は、増えるほど大きい正の数。
struct GrowthItems: Codable, Equatable {
    /// 店頭、持ち込みの改造、固定客の整備の粗利。業者オークションへの出品は含まない。
    var gross = 0
    var commission = 0
    var claims = 0
    /// 家賃と、店と設備の維持費。
    var premises = 0
    var payroll = 0
    var advertising = 0
    var interest = 0
    /// 業者オークションに出した車の損。
    var consignmentLoss = 0

    static let columns: [(name: String, path: WritableKeyPath<GrowthItems, Int> & Sendable)] = [
        ("粗利", \.gross), ("歩合", \.commission), ("クレーム費", \.claims), ("家賃と維持費", \.premises),
        ("人件費", \.payroll), ("広告費", \.advertising), ("利息", \.interest), ("出品損", \.consignmentLoss)
    ]

    /// 粗利から費用をすべて引いた額。
    var net: Int { gross * 2 - Self.columns.reduce(0) { $0 + self[keyPath: $1.path] } }

    /// 2つの週の並びの同じ期間の差を、1か月あたりに直す。
    static func monthlyGap(_ weeks: ArraySlice<GrowthItems>, over baseline: ArraySlice<GrowthItems>) -> GrowthItems? {
        guard !weeks.isEmpty, weeks.count == baseline.count else { return nil }
        var result = GrowthItems()
        for (_, path) in columns {
            let gap = weeks.reduce(0) { $0 + $1[keyPath: path] } - baseline.reduce(0) { $0 + $1[keyPath: path] }
            result[keyPath: path] = Int((Double(gap) * 4 / Double(weeks.count)).rounded())
        }
        return result
    }
}

struct GrowthInvestment: Codable, Equatable {
    struct Forecast: Codable, Equatable {
        var monthlyGain: Int
        var pessimisticGain: Int
        var optimisticGain: Int
        /// 回収の見込みがなければ nil。
        var paybackMonths: Int?
        /// 専門店だけ。認定までの見込み週数。
        var weeksToCertification: Int?
        /// 試算が見込む台数。在庫がいつも埋まっているとはみない。
        var expectedStock: Int
        var items: GrowthItems
    }

    var turn: Int
    var title: String
    var cost: Int
    var loan: Int
    /// 投資で増える月の固定費と人件費。投資の条件の計算に使った額。
    var addedMonthlyCost: Int
    /// 試算の台数まで在庫を積み増す資金。投資の条件の計算に使った額。
    var addedStockCost: Int
    /// 前の投資で見込んだ在庫のうち、まだ埋まっていない分の資金。これも投資の条件の計算に使う。
    var unfilledStockCost: Int
    var forecast: Forecast?
    /// 試算が前提にした台数と、その数え方。固定客の型の試算は在庫を前提にしない。
    var assumedStock: Int?
    var stockLabel: String?
    /// 同じ数え方の、実際の平均の台数。工事が終わってから、次の投資か検証の終わりまで。
    var actualStock: Double?
    /// 次の投資か検証の終わりまでに、「何も広げない型」との差が月にどれだけ開いたか。
    var actualMonthlyGain: Int?
    /// 同じ期間の、同じ相手との差を、項目ごとに1か月あたりに直したもの。
    var actualItems: GrowthItems? = nil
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

/// 固定客の型の節目。その週と、そのときの固定客の組数。
struct GrowthCustomerMilestone: Codable, Equatable {
    var turn: Int
    var customers: Int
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

/// 1年ごとの内訳。赤字のとき、運営が下手なのか、ゲームが厳しいのかを見分けるために使う。全店の合計。
struct GrowthYear: Codable, Equatable {
    var year: Int
    var weeks = 0
    /// 週末ごとの台数の合計。平均は週数で割る。
    var stockWeeks = 0
    var targetStockWeeks = 0
    /// 在庫のうち、故障を直さないまま店に置いている台数。工場に入っている車は含まない。
    var faultyStockWeeks = 0
    var visitors = 0
    /// 来店のうち、買い替えに来た固定客と、専門の車を探す客。残りが一般の客。
    var returningVisitors = 0
    var specialtyVisitors = 0
    /// 離れた地区から来る客の見込み（人）。客1人ずつの出どころはゲームに残らないので、店ごとの見込みを足す。
    var wideAreaVisitors = 0.0
    /// 創業店の地区で車を探す客の数と、そのうち創業店を選ぶ割合。週ごとの値の合計。平均は週数で割る。
    var districtBuyers = 0
    var foundingShare = 0.0
    /// 地区ごとの、競合の店数。週末ごとの合計。
    var rivalStoreWeeks: [String: Int] = [:]
    /// 在庫のうち、改装を前提に仕入れた車、改装中の車、改装した車。
    var projectStockWeeks = 0
    /// 社員が仕入れた台数と、そのうち故障していた台数。
    var staffPurchases = 0
    var faultyStaffPurchases = 0
    /// 売れる車はあったのに、社長の工数が足りず対応できなかった客。
    var waiting = 0
    /// 店頭で売れた台数と粗利。業者オークションへの出品は含まない。
    var sales = 0
    var salesGross = 0
    var purchases = 0
    /// 家賃、店の維持費、広告費。
    var fixedCosts = 0
    var personnel = 0
    var interest = 0
    /// 売れ残って業者オークションに出した台数、成約した台数、その損益。
    var consigned = 0
    var consignedSales = 0
    var consignedProfit = 0
    var operatingProfit = 0
    /// 現金が月の支出の半分を切り、自動プレイヤーが借りた回数。これで生き延びた会社を、健全と読み違えないために数える。
    var emergencyLoans = 0
    var maximumDebt = 0

    var closeRate: Double { visitors == 0 ? 0 : Double(sales) / Double(visitors) }
    var grossPerSale: Double { sales == 0 ? 0 : Double(salesGross) / Double(sales) }
    func monthly(_ total: Int) -> Double { weeks == 0 ? 0 : Double(total) * 4 / Double(weeks) }
    func average(_ total: Int) -> Double { weeks == 0 ? 0 : Double(total) / Double(weeks) }
}

/// ゲームが見せる「今後4週間の見通し」の幅と、その後の4週の実績。1つの店の分。
struct GrowthForecastCheck: Codable, Equatable {
    /// 見通しを出した週と、何店目か。創業店が1。
    var turn: Int
    var store: Int
    var salesLow: Int
    var salesHigh: Int
    var profitLow: Int
    var profitHigh: Int
    /// 4週で店頭で売れた台数と、店の営業利益。
    var sales = 0
    var profit = 0
    /// 営業利益のうち、業者オークションに出した車の損益。見通しは、この出品を見込まない。
    var consignedProfit = 0

    /// 幅に入れば0、幅より少なければ-1、多ければ1。
    var salesSide: Int { Self.side(sales, salesLow, salesHigh) }
    var profitSide: Int { Self.side(profit, profitLow, profitHigh) }

    /// 1台あたりの粗利が赤字のときは、台数が多いほうの利益が低くなる。
    private static func side(_ value: Int, _ first: Int, _ second: Int) -> Int {
        value < min(first, second) ? -1 : value > max(first, second) ? 1 : 0
    }
}

/// 採用した提案の見込みと、8週後の実際。
struct GrowthProposalResult: Codable, Equatable {
    var turn: Int
    var kind: String
    var role: String
    var isJudged: Bool
    var isHit: Bool
    var low: Int
    var high: Int
    var observed: Int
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
    /// 固定客の型で、整備工場を入れた週。
    var workshopOpened: GrowthCustomerMilestone?
    /// 整備工場を入れた後、固定客の4週分の粗利が、案内・工場・整備担当の月の費用を初めて上回った週。
    var customersCoveredCost: GrowthCustomerMilestone?
    /// 仕入れ台数に占めるネットオークションの割合。
    var networkAuctionShare: Double
    /// 連続12週の営業利益の合計の、最も良かった値。投資の条件までの遠さを見る。
    var bestTwelveWeekProfit: Int?
    /// 投資を見送った月ごとの理由と回数。
    var postponed: [String: Int]
    var checkpoints: [GrowthCheckpoint]
    var yearly: [GrowthYear]
    /// 4週ごと、店ごとの「今後4週間の見通し」と実績。
    var forecasts: [GrowthForecastCheck]
    /// 週末ごとの営業の累計。現金−借入＋在庫と輸送中の車の仕入れ値＋これまでの投資額。
    var weeklyBalance: [Int]
    /// 週ごとの、全店の粗利と費用。
    var weeklyItems: [GrowthItems]
    var invariantViolations: [String]
    /// 週末ごとの、中古車の需要が平年の92%を下回っていたか。
    var downturns: [Bool] = []
    var proposals: [GrowthProposalResult] = []
    /// 届いた提案の数。
    var receivedProposals = 0
    /// 看板を絞る型で選んだ看板。
    var signboard: String? = nil

    func emergencyLoans(throughYear year: Int = .max) -> Int {
        yearly.filter { $0.year <= year }.reduce(0) { $0 + $1.emergencyLoans }
    }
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
    /// 「社員まかせ」の型で、社長が売買をやめて社員に任せる週。
    nonisolated static let handoverTurn = 24
    static let reserveMonths = 3
    /// 中古車の需要が平年のこの割合を下回る週を、不況とみる。画面にも出る数字。
    nonisolated static let downturnDemand = 0.92
    /// 固定客の型で、整備工場を入れ始めてよい週。3年目の初め。計画の目標「固定客は3年目から黒字」を確かめる。
    nonisolated static let workshopTurn = 96
    static let specialtyDisplayTarget = 4
    static let maximumStores = 3
    /// 創業店と、多店舗の型で増やす店。1段ずつ大きくできるように、いちばん小さい店から始める。
    static let storeType = StoreType.small
    /// 店を開いたときの初期設定。客層と車種を絞ると、合わない客が来にくくなる。
    static let marketPolicy = StoreMarketPolicy()

    private typealias Shared = LongTermSimulationRunner

    /// 投資で見込んだ在庫。実際の台数の記録と、次の投資のときに残しておく資金の計算に使う。
    private struct StockPlan {
        /// 投資した店。新しく出す店は、投資の時点ではまだないので nil。
        let storeID: UUID?
        let target: Int
        let unitCost: Double
        /// 今の台数。工事中は nil。
        let count: () -> Int?
        var total = 0
        var weeks = 0
    }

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
    private var stockPlans: [StockPlan] = []
    private var balances: [Int] = []
    private var items: [GrowthItems] = []
    private var operatingProfits: [Int] = []
    private var managers: [GrowthManagerPlacement] = []
    private var secondStoreTurn: Int?
    private var certifiedTurn: Int?
    private var workshopOpened: GrowthCustomerMilestone?
    private var customersCoveredCost: GrowthCustomerMilestone?
    private var postponed: [String: Int] = [:]
    private var checkpoints: [GrowthCheckpoint] = []
    private var years: [GrowthYear] = []
    private var forecasts: [GrowthForecastCheck] = []
    /// 実績がまだ4週分そろっていない見通し。
    private var openForecasts: [(storeID: UUID, check: GrowthForecastCheck)] = []
    private var downturns: [Bool] = []
    private var proposalResults: [UUID: GrowthProposalResult] = [:]
    private var receivedProposals: Set<UUID> = []
    private var signboard: Signboard?
    private let owner: OwnerOperations
    private let prepare: ((GameEngine) -> Void)?

    private init(seed: Int, plan: GrowthPlan, prepare: ((GameEngine) -> Void)?) {
        self.seed = seed
        self.plan = plan
        self.prepare = prepare
        owner = OwnerOperations(game: game)
        // シードを7で割った余りで7種類を割り当てる。長期検証の既定の10シードで、全種類を1回は試せる。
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
        // どの型も同じ土地から始める。大型化できるように、隣に土地が空いている区画を選ぶ。
        let founded = Shared.bootstrap(
            game: game, strategy: .adaptive, businessType: nil, state: &state, storeType: Self.storeType,
            marketPolicy: Self.marketPolicy, extraLoan: 0, hiresStaff: false,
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
            if game.turn.isMultiple(of: 4) {
                runMonthlyOperations()
                recordForecasts()
            }
            if plan == .proposals, isDelegated { decideProposals() }
            if [.thrift, .lighten].contains(plan), isDelegated, isDownturn { defend() }
            let visitors = visitorCounts()
            let ownerWorks = !isDelegated
            if ownerWorks { owner.runWeek() }
            if plan == .specialty { runSpecialtyWorkshop() }

            let previousTurn = game.turn
            let consigned = game.auctionConsignments.count
            let ownedBefore = Set(game.stores.flatMap(\.inventory).map(\.id))
            game.advanceWeek()
            guard game.turn == previousTurn + 1 else {
                state.invariantViolations.append("週進行が turn \(previousTurn) で停止")
                break
            }
            recordWeek()
            if plan == .proposals { recordProposals() }
            recordForecastResults()
            recordYear(
                visitors: visitors, waiting: ownerWorks ? owner.waitingCustomers.last ?? 0 : 0, consigned: consigned,
                ownedBefore: ownedBefore
            )
            Shared.validate(game: game, state: &state)
        }
        if !founded { state.invariantViolations.append("通常の創業条件で店舗を開設できませんでした") }
        return result(requestedWeeks: target)
    }

    private static func canGrow(on plot: LandPlot, game: GameEngine) -> Bool {
        [StoreType.standard, .roadside].allSatisfy {
            CityAssetCatalog.definition(for: $0.cityAssetID).allowedDistricts.contains(plot.district)
        }
            && game.footprintPlots(startingAt: plot, type: .roadside, mode: .lease).count
                == StoreType.roadside.requiredGridCells
    }

    /// 全型共通の月次の運営。違うのは `pursueGrowth` と、戦略で増える担当だけ。
    /// 売値は相場どおりのままにし、値引きは客ごとに `OwnerOperations` が決める。
    private func runMonthlyOperations() {
        if isDelegated { return delegateToStaff() }
        for store in game.stores where store.isOperational {
            Shared.configureAutomation(storeID: store.id, game: game, strategy: .adaptive)
            for (role, count) in requiredStaff(at: store) {
                Shared.fillRole(role, count: count, storeID: store.id, game: game)
            }
        }
        pursueGrowth()
        for store in game.stores where store.isOperational { instructBuyer(at: store.id) }
    }

    /// 仕入れ担当への指示。どの型も、ゲームの「店に任せる」と同じ初期値で頼み、在庫が目標に届いた月は止める。
    private func instructBuyer(at storeID: UUID) {
        guard let store = game.stores.first(where: { $0.id == storeID }), store.headcount(.procurement) > 0 else { return }
        game.delegateOperations(at: storeID)
        // 在庫を減らす型は、不況の間、いつもの半分までしか仕入れない。
        let goal = targetStock(for: store.type) / (plan == .lighten && isDownturn ? 2 : 1)
        let needsStock = store.inventoryCount + game.incomingCount(for: storeID) < goal
        for instruction in game.procurementInstructions(for: storeID) {
            _ = game.setProcurementInstructionStatus(instruction.id, status: needsStock ? .active : .paused)
        }
    }

    private var isDelegated: Bool { plan.handsOver && game.turn >= Self.handoverTurn }

    // MARK: - 不況の守りと、提案

    private var isDownturn: Bool { game.marketDemandIndex < Self.downturnDemand }

    /// 不況の間だけ使う守りの打ち手。使えない週は、ゲームが断る。
    private func defend() {
        if plan == .thrift {
            _ = game.cutWages(percent: 10)
            _ = game.requestInterestDeferral()
            return
        }
        for store in game.stores where store.isOperational {
            let aged = game.bulkSaleCandidates(at: store).filter { game.inventoryAgeWeeks(for: $0) >= 8 }
            _ = game.sellInBulk(storeID: store.id, inventoryIDs: Set(aged.map(\.id)))
        }
    }

    /// 画面に出る数字だけで決める。粗利の見込みを、その人のこれまでの当たり具合で割り引き、固定費の増加を上回れば採用する。
    /// 長期在庫の売却は、現金が支出の3か月分を切ったときだけ。
    private func decideProposals() {
        let monthlyCost = Shared.companyMonthlyCashCost(game)
        for proposal in game.openProposals {
            receivedProposals.insert(proposal.id)
            let estimate = proposal.estimate
            let accepts: Bool
            if estimate.metric == nil {
                accepts = game.cash < monthlyCost * 3
            } else {
                let record = game.proposalRecords.first { $0.id == proposal.author.id }?.averagePercent ?? 100
                let trust = min(1.5, max(0.3, Double(record) / 100))
                accepts = Double(estimate.grossLow + estimate.grossHigh) / 2 * trust > Double(estimate.fixedCost)
                    && game.cash - max(0, estimate.cash) >= monthlyCost * 2
            }
            if !accepts || !game.adoptProposal(proposal.id, plan: proposal.plan) { game.dismissProposal(proposal.id) }
        }
    }

    /// 結果の出た提案を控え、見込みの幅に届かなかった広告と売値は元に戻す。
    private func recordProposals() {
        for proposal in game.finishedProposals where proposalResults[proposal.id] == nil {
            proposalResults[proposal.id] = GrowthProposalResult(
                turn: proposal.decidedTurn ?? game.turn, kind: proposal.plan.kind, role: proposal.author.assignment.name,
                isJudged: proposal.isJudged, isHit: proposal.isHit,
                low: proposal.estimate.low, high: proposal.estimate.high, observed: proposal.observed
            )
            guard proposal.isJudged, proposal.observed < proposal.estimate.low,
                  var store = game.stores.first(where: { $0.id == proposal.storeID }) else { continue }
            switch proposal.plan {
            case .advertising(let amount, let old) where store.advertising == amount:
                store.advertising = old
            case .price(let percent, let old) where Int((store.priceIndex * 100).rounded()) == percent:
                store.priceIndex = Double(old) / 100
            default: continue
            }
            game.updateStore(store)
        }
    }

    /// 看板の車をそろえたときに、いちばん客が来る見込みの看板へ替える。総合に負ける見込みでも替えて、その差を測る。
    private func narrowSignboard(_ store: Store) {
        guard signboard == nil else { return }
        let boards = Signboard.allCases.filter { $0 != .general }.map { board in
            (board: board, visits: game.signboardOutlook(of: store, signboard: board, customer: board.customers[0]).visitsWhenStocked ?? 0)
        }
        guard let best = boards.max(by: { $0.visits < $1.visits })?.board else { return }
        signboard = best
        owner.focus = best.categories
        game.changeSignboard(of: store.id, to: best, customer: best.customers[0])
    }

    /// 「社員まかせ」の月次の運営。プレイヤーがしないと社員が動かないこと（欠員の補充と、オークションの仕入れ指示）だけをする。
    /// 店頭買取の予算は毎週戻るので、触らなくてよい。店長がいないので、売れ残った車は仕入れ担当が4週ごとに出品する。
    private func delegateToStaff() {
        for store in game.stores where store.isOperational {
            for role in [EmployeeAssignment.sales, .procurement] {
                Shared.fillRole(role, count: 1, storeID: store.id, game: game)
            }
            instructBuyer(at: store.id)
        }
    }

    private func requiredStaff(at store: Store) -> [(EmployeeAssignment, Int)] {
        // 創業店は社長が自分で回し、2店目からは担当者に任せる。
        guard store.id == foundingStoreID else { return [(.sales, 1), (.procurement, 1)] }
        var staff: [(EmployeeAssignment, Int)] = []
        // 展示が倍になる大型店では、販売担当を1人置く。ほかの型でも、社長の手が足りなければ雇う。
        if (plan == .expansion && store.type == .roadside) || needsSalesStaff(at: store) { staff.append((.sales, 1)) }
        if [.specialty, .loyalty].contains(plan), !store.facilities.isEmpty { staff.append((.service, 1)) }
        return staff
    }

    /// 雇った後の3か月分の支出が手元にあるときだけ雇う。一度置いた担当は、欠員が出たら補う。
    private func needsSalesStaff(at store: Store) -> Bool {
        if store.staffingPlan[.sales, default: 0] > 0 { return true }
        let monthlyCost = Shared.companyMonthlyCashCost(game) + salary(for: .sales)
        return owner.needsSalesStaff && game.cash >= monthlyCost * Self.reserveMonths
    }

    /// 開店した店に、創業店と同じ最初の在庫と担当をそろえ、店長を置く。
    private func stockNewStores() {
        for store in game.stores where store.isOperational && !openedStores.contains(store.id) {
            openedStores.insert(store.id)
            guard let district = game.plot(id: store.plotID)?.district else { continue }
            for category in Shared.openingCategories(for: district, game: game) {
                _ = game.buyInventory(category: category, count: 2, storeID: store.id)
            }
            for role in [EmployeeAssignment.sales, .procurement] {
                Shared.fillRole(role, count: 1, storeID: store.id, game: game)
            }
            Shared.configureAutomation(storeID: store.id, game: game, strategy: .adaptive)
            instructBuyer(at: store.id)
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
        case .none, .delegated, .thrift, .lighten, .proposals:
            break
        case .signboard:
            narrowSignboard(store)
        case .expansion:
            expand(store)
        case .stores:
            openNextStore()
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
        case .roadside: return
        }
        renovate(store, to: next)
    }

    private func renovate(_ store: Store, to next: StoreType) {
        guard !store.isRenovating, let quote = game.renovationQuote(for: store.id, to: next) else { return }
        if let obstacle = quote.obstacle { return postpone("改装できない：\(obstacle.message)") }
        let hiresSalesperson = next == .roadside
        let forecast = game.expansionForecast(
            storeID: store.id, to: next, stock: targetStock(for: next), hiresSalesperson: hiresSalesperson
        )
        invest(
            "\(next.name)へ改装", at: store.id, cost: quote.cost,
            addedMonthlyCost: quote.monthlyCostIncrease + (hiresSalesperson ? salary(for: .sales) : 0),
            forecast: forecast, assumedStock: targetStock(for: next),
            countStock: { [game] in
                game.stores.first { $0.id == store.id && $0.type == next && !$0.isRenovating }
                    .map { game.displayedStock(of: $0) }
            }
        ) { game.renovateStore(store.id, to: next) }
    }

    private func openNextStore() {
        guard game.stores.count < Self.maximumStores else { return }
        guard game.stores.allSatisfy({ $0.isOperational && !$0.isRenovating }) else { return postpone("前の店が開店前") }
        let type = Self.storeType
        // 土地を比べるのは重いので、先に黒字と、土地代を除いた資金の条件を確かめる。
        guard isProfitable else { return postpone("直近12週が赤字") }
        guard let plot = bestPlot(for: type) else { return postpone("空き区画なし") }
        let footprint = game.footprintPlots(startingAt: plot, type: type, mode: .lease)
        let forecast = game.openingForecast(
            on: plot, type: type, mode: .lease, stock: targetStock(for: type),
            hiresSalesperson: true, hiresManager: true
        )
        let existing = Set(game.stores.map(\.id))
        let opened = invest(
            "\(game.stores.count + 1)店目を出店", cost: game.totalBuildCost(for: footprint, type: type, mode: .lease),
            addedMonthlyCost: type.monthlyFixedCost + footprint.reduce(0) { $0 + $1.monthlyRent }
                + salary(for: .sales) + salary(for: .procurement) + salary(for: .manager),
            forecast: forecast, assumedStock: targetStock(for: type),
            countStock: { [game] in
                game.stores.first { !existing.contains($0.id) && $0.isOperational }.map { game.displayedStock(of: $0) }
            }
        ) {
            game.buildStore(on: plot, type: type, mode: .lease, marketPolicy: Self.marketPolicy, loanAmount: 0)
        }
        if opened, secondStoreTurn == nil { secondStoreTurn = game.turn }
    }

    /// 不動産の画面の「おすすめ物件」と同じ、収益性予測の高い順で選ぶ。
    private func bestPlot(for type: StoreType) -> LandPlot? {
        game.plots.filter {
            guard $0.development == nil, case .available = $0.occupant else { return false }
            return game.footprintPlots(startingAt: $0, type: type, mode: .lease).count == type.requiredGridCells
        }.map { (plot: $0, score: game.profitabilityScore(for: $0)) }
            .min { ($1.score, $0.plot.id) < ($0.score, $1.plot.id) }?.plot
    }

    private func specialize(_ store: Store) {
        let facility = shop.facility
        guard !store.isRenovating, !store.facilities.contains(facility) else { return }
        // カスタム工房は2区画の店にしか入らないので、先に標準店へ広げる。
        guard store.plotIDs.count >= facility.minimumGridCells else { return renovate(store, to: .standard) }
        let forecast = game.specialtyForecast(
            storeID: store.id, shop: shop, stock: Self.specialtyDisplayTarget, technicians: 1
        )
        invest(
            "\(shop.name)（\(facility.name)）", at: store.id, cost: facility.installationCost,
            addedMonthlyCost: facility.monthlyCost + salary(for: .service),
            forecast: forecast?.growth, weeksToCertification: forecast?.weeksToCertification,
            assumedStock: Self.specialtyDisplayTarget, stockLabel: "改装車",
            countStock: { [game, shop] in
                game.stores.first { $0.id == store.id }?.inventory.filter {
                    !$0.isInWorkshop && !$0.isReserved && shop.productKinds.contains(game.marketProductKind(for: $0))
                }.reduce(0) { $0 + $1.count }
            }
        ) {
            guard game.installFacility(facility, at: store.id) else { return false }
            game.focusStore(store.id, on: shop)
            Shared.fillRole(.service, count: 1, storeID: store.id, game: game)
            return true
        }
    }

    private func serveCustomersInHouse(_ store: Store) {
        guard investments.isEmpty, game.turn >= Self.workshopTurn else { return }
        let facility = StoreFacility.serviceWorkshop
        let forecast = game.afterServiceForecast(
            storeID: store.id, care: store.carePlan, technicians: 1, installsWorkshop: true
        )
        let opened = invest(
            "\(facility.name)で車検を自社対応", at: store.id, cost: facility.installationCost,
            addedMonthlyCost: facility.monthlyCost + salary(for: .service),
            forecast: forecast?.growth
        ) {
            guard game.installFacility(facility, at: store.id) else { return false }
            Shared.fillRole(.service, count: 1, storeID: store.id, game: game)
            return true
        }
        if opened { workshopOpened = GrowthCustomerMilestone(turn: game.turn, customers: store.customers.count) }
    }

    private var isProfitable: Bool {
        game.reports.count >= 12 && Shared.rollingProfit(game: game, weeks: 12) > 0
    }

    /// 手元の現金と借りられる額を足した資金で、投資をまかなえない理由。足りていれば nil。
    static func fundingObstacle(funds: Int, cost: Int, reserve: Int, stockCost: Int) -> String? {
        if funds < cost + reserve { return "投資後の現金が支出3か月分に足りない" }
        if funds < cost + reserve + stockCost { return "在庫の資金まで入れると足りない" }
        return nil
    }

    /// 前の投資で見込んだ在庫のうち、まだ埋まっていない分の資金。
    /// `covered` は、今回の試算が同じ店に積み増す台数。その資金は試算に入っているので、ここでは数えない。
    nonisolated static func unfilledStockCost(target: Int, held: Int, covered: Int, unitCost: Double) -> Int {
        Int((Double(max(0, target - held - covered)) * unitCost).rounded())
    }

    /// 4つの戦略で共通の投資の条件。直近12週が黒字で、投資後に、増える費用も含めた支出の3か月分と、試算の台数まで
    /// 在庫を積み増す資金が残ること。前の投資で見込んだ在庫がまだ埋まっていなければ、その資金も残す。
    /// 足りない分は、借入残高が限度額の半分に届くまで借りる。`storeID` は投資する店で、新しく出す店なら nil。
    @discardableResult
    private func invest(
        _ title: String, at storeID: UUID? = nil, cost: Int, addedMonthlyCost: Int, forecast: GrowthForecast?, weeksToCertification: Int? = nil,
        assumedStock: Int? = nil, stockLabel: String = "店頭", countStock: (() -> Int?)? = nil,
        perform: () -> Bool
    ) -> Bool {
        guard isProfitable else { postpone("直近12週が赤字"); return false }
        // 在庫の資金が分からないまま投資しない。
        guard let forecast else { postpone("試算が出ない"); return false }
        let reserve = (Shared.companyMonthlyCashCost(game) + addedMonthlyCost) * Self.reserveMonths
        let unfilled = stockPlans.reduce(0) { total, plan in
            let covered = storeID != nil && plan.storeID == storeID ? forecast.addedStock : 0
            return total + Self.unfilledStockCost(
                target: plan.target, held: plan.count() ?? 0, covered: covered, unitCost: plan.unitCost
            )
        }
        let stockCost = forecast.addedStockCost + unfilled
        let credit = max(0, game.borrowingLimit / 2 - game.debt)
        if let obstacle = Self.fundingObstacle(
            funds: game.cash + credit, cost: cost, reserve: reserve, stockCost: stockCost
        ) {
            postpone(obstacle)
            return false
        }
        let shortage = max(0, cost + reserve + stockCost - game.cash)
        let loan = min(credit, Shared.roundedUpToThousand(shortage))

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
            addedStockCost: forecast.addedStockCost, unfilledStockCost: unfilled,
            forecast: Self.summary(of: forecast, weeksToCertification: weeksToCertification),
            assumedStock: assumedStock, stockLabel: assumedStock == nil ? nil : stockLabel, actualStock: nil,
            actualMonthlyGain: nil, recoveredTurn: nil
        ))
        if let countStock, let assumedStock {
            stockPlans.append(StockPlan(
                storeID: storeID, target: assumedStock,
                unitCost: Double(forecast.addedStockCost) / Double(max(1, forecast.addedStock)), count: countStock
            ))
        }
        return true
    }

    private func postpone(_ reason: String) {
        postponed[reason, default: 0] += 1
    }

    private func targetStock(for type: StoreType) -> Int {
        OwnerOperations.targetStock(for: type)
    }

    private func bestCandidate(for role: EmployeeAssignment, at storeID: UUID) -> StoreEmployee? {
        game.employeeCandidates(for: storeID).max { Shared.skill($0, for: role) < Shared.skill($1, for: role) }
    }

    /// 今週の求人で、その担当に選ぶ人の月給。
    private func salary(for role: EmployeeAssignment) -> Int {
        foundingStoreID.flatMap { bestCandidate(for: role, at: $0)?.monthlySalary } ?? 0
    }

    private static func summary(
        of forecast: GrowthForecast, weeksToCertification: Int?
    ) -> GrowthInvestment.Forecast {
        .init(
            monthlyGain: forecast.expected.monthlyGain,
            pessimisticGain: forecast.pessimistic.monthlyGain,
            optimisticGain: forecast.optimistic.monthlyGain,
            paybackMonths: forecast.expected.paybackMonths,
            weeksToCertification: weeksToCertification,
            expectedStock: forecast.expectedStock,
            items: GrowthItems(
                gross: Int(forecast.addedMonthlyGross.rounded()), commission: Int(forecast.commission.rounded()),
                claims: Int(forecast.claims.rounded()), premises: forecast.premisesCost, payroll: forecast.payroll,
                advertising: forecast.advertising, interest: forecast.interest, consignmentLoss: forecast.consignmentLoss
            )
        )
    }

    // MARK: - 専門店の仕事

    /// 持ち込みを受け、店頭に並べる専門の車を決まった台数まで仕上げる。
    private func runSpecialtyWorkshop() {
        guard let storeID = foundingStoreID,
              let store = game.stores.first(where: { $0.id == storeID }), store.isOperational,
              store.facilities.contains(shop.facility),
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
        operatingProfits.append(report?.ordinaryProfit ?? 0)
        balances.append(game.cash - game.debt + stockValue + invested)
        items.append(report.map(weeklyItems) ?? GrowthItems())
        downturns.append(isDownturn)
        weeks.append(GrowthWeekLine(
            turn: game.turn, cash: game.cash, debt: game.debt,
            inventory: game.stores.reduce(0) { $0 + $1.inventoryCount },
            sales: report?.sales ?? 0, grossProfit: report?.grossProfit ?? 0
        ))
        if var latest = stockPlans.last, let count = latest.count() {
            latest.total += count
            latest.weeks += 1
            stockPlans[stockPlans.count - 1] = latest
            investments[investments.count - 1].actualStock = Double(latest.total) / Double(latest.weeks)
        }
        for index in managers.indices where managers[index].turn + 12 == game.turn {
            managers[index].profitAfter = operatingProfits.suffix(12).reduce(0, +)
        }
        if let store = game.stores.first(where: { $0.id == foundingStoreID }) {
            if certifiedTurn == nil, !store.certifiedSpecialties.isDisjoint(with: shop.productKinds) {
                certifiedTurn = game.turn
            }
            if plan == .loyalty, customersCoveredCost == nil, store.handlesInspections {
                let gross = store.afterServiceWeeks.prefix(4).reduce(0) { $0 + $1.grossProfit }
                let cost = store.carePlan.monthlyCost + StoreFacility.serviceWorkshop.monthlyCost
                    + store.employees.filter { $0.assignment == .service }.reduce(0) { $0 + $1.monthlySalary }
                if gross > cost {
                    customersCoveredCost = GrowthCustomerMilestone(turn: game.turn, customers: store.customers.count)
                }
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

    private func weeklyItems(of report: MonthlyReport) -> GrowthItems {
        let consignedProfit = report.vehicleTransactions.reduce(0) { total, transaction in
            guard case .sale(_, _, _, _, _, _, _, _, let count, let detail) = transaction, detail.channel == "AA出品" else { return total }
            return total + detail.grossProfit * count
        }
        let commission = game.stores.flatMap(\.employees).reduce(0) { $0 + $1.lastWeekPerformance.commission }
        return GrowthItems(
            gross: report.grossProfit - consignedProfit, commission: commission, claims: report.customerClaims,
            premises: report.rent + report.fixedCosts, payroll: report.personnel - commission,
            advertising: report.advertising, interest: report.interest, consignmentLoss: -consignedProfit
        )
    }

    /// 月の運営を決めた後、その週の売買を始める前の見通しを控える。読むだけなので、自動プレイヤーの動きは変わらない。
    private func recordForecasts() {
        openForecasts = game.stores.enumerated().compactMap { index, store in
            game.fourWeekForecast(for: store.id).map {
                (store.id, GrowthForecastCheck(
                    turn: game.turn, store: index + 1, salesLow: $0.salesLow, salesHigh: $0.salesHigh,
                    profitLow: $0.operatingProfitLow, profitHigh: $0.operatingProfitHigh
                ))
            }
        }
    }

    private func recordForecastResults() {
        guard let report = game.lastReport else { return }
        for index in openForecasts.indices {
            let storeID = openForecasts[index].storeID
            openForecasts[index].check.profit += report.storeResults.first { $0.storeID == storeID }?.operatingProfit ?? 0
            for case .sale(_, _, let seller, _, _, _, _, _, let count, let detail) in report.vehicleTransactions
            where seller == storeID {
                if detail.channel == "AA出品" {
                    openForecasts[index].check.consignedProfit += detail.grossProfit * count
                } else {
                    openForecasts[index].check.sales += count
                }
            }
        }
        // 途中で倒産して4週に満たない分は、比べない。
        guard game.turn.isMultiple(of: 4) else { return }
        forecasts += openForecasts.map(\.check)
        openForecasts = []
    }

    private struct VisitorCounts {
        var all = 0
        var returning = 0
        var specialty = 0
        var wideArea = 0.0
        var districtBuyers = 0
        var foundingShare = 0.0
    }

    /// その週の営業が始まる前の来店。ゲームの値を読むだけなので、進み方は変わらない。
    private func visitorCounts() -> VisitorCounts {
        var counts = VisitorCounts(
            all: game.buyerLeads.count,
            returning: game.buyerLeads.filter(\.isReturning).count,
            specialty: game.buyerLeads.filter { !$0.isReturning && $0.desiredProductKind.isNiche }.count,
            wideArea: game.stores.reduce(0) { $0 + (game.assortmentDraw(for: $1)?.wideAreaVisitors ?? 0) }
        )
        if let store = game.stores.first(where: { $0.id == foundingStoreID }),
           let district = game.plot(id: store.plotID)?.district {
            counts.districtBuyers = game.weeklyBuyerPool(in: district)
            counts.foundingShare = game.marketShare(for: store)
        }
        return counts
    }

    /// `ownedBefore` は、社長の売買が終わり、社員が動く前の在庫。その後に増えた車を、社員のいる店では社員の仕入れと数える。
    private func recordYear(visitors: VisitorCounts, waiting: Int, consigned: Int, ownedBefore: Set<UUID>) {
        guard let report = game.lastReport else { return }
        let year = (game.turn - 1) / 48 + 1
        if years.last?.year != year { years.append(GrowthYear(year: year)) }
        var entry = years.removeLast()
        entry.weeks += 1
        for store in game.stores where store.isOperational {
            entry.stockWeeks += store.inventoryCount
            entry.targetStockWeeks += OwnerOperations.targetStock(for: store.type)
            entry.faultyStockWeeks += store.inventory.filter { $0.fault != .none && !$0.isInWorkshop }
                .reduce(0) { $0 + $1.count }
            entry.projectStockWeeks += store.inventory.filter {
                $0.productState.purpose != nil || $0.dispositionPlan.plannedProject != nil
                    || $0.workshopProject.map { ![.basicService, .repair].contains($0.kind) } == true
            }.reduce(0) { $0 + $1.count }
            if store.headcount(.procurement) > 0 {
                // ほかの店から移した車と、流札して戻った車は除く。どちらも仕入れてから4週以上たっている。
                let arrived = store.inventory.filter { !ownedBefore.contains($0.id) && game.inventoryAgeWeeks(for: $0) < 4 }
                entry.staffPurchases += arrived.reduce(0) { $0 + $1.count }
                entry.faultyStaffPurchases += arrived.filter { $0.fault != .none }.reduce(0) { $0 + $1.count }
            }
        }
        for plotID in game.competitors.flatMap(\.plotIDs) {
            guard let district = game.plot(id: plotID)?.district else { continue }
            entry.rivalStoreWeeks[district.name, default: 0] += 1
        }
        entry.visitors += visitors.all
        entry.returningVisitors += visitors.returning
        entry.specialtyVisitors += visitors.specialty
        entry.wideAreaVisitors += visitors.wideArea
        entry.districtBuyers += visitors.districtBuyers
        entry.foundingShare += visitors.foundingShare
        entry.waiting += waiting
        entry.consigned += consigned
        for transaction in report.vehicleTransactions {
            switch transaction {
            case .acquisition(_, _, _, _, _, _, _, let count, _):
                entry.purchases += count
            case .sale(_, _, _, _, _, _, _, _, let count, let detail):
                if detail.channel == "AA出品" {
                    entry.consignedSales += count
                    entry.consignedProfit += detail.grossProfit * count
                } else {
                    entry.sales += count
                    entry.salesGross += detail.grossProfit * count
                }
            }
        }
        entry.fixedCosts += report.rent + report.fixedCosts + report.advertising
        entry.personnel += report.personnel
        entry.interest += report.interest
        entry.operatingProfit += report.ordinaryProfit
        entry.emergencyLoans = state.decisions.filter { $0.action == "緊急融資" && $0.turn / 48 + 1 == year }.count
        entry.maximumDebt = max(entry.maximumDebt, game.debt)
        years.append(entry)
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
            workshopOpened: workshopOpened, customersCoveredCost: customersCoveredCost,
            networkAuctionShare: bought == 0 ? 0
                : Double(ledger.acquisitionsBySource[ProcurementSource.networkAuction.rawValue] ?? 0) / Double(bought),
            bestTwelveWeekProfit: operatingProfits.count < 12 ? nil
                : (12...operatingProfits.count).map { operatingProfits[($0 - 12)..<$0].reduce(0, +) }.max(),
            postponed: postponed, checkpoints: checkpoints, yearly: years, forecasts: forecasts, weeklyBalance: balances,
            weeklyItems: items,
            invariantViolations: state.invariantViolations,
            downturns: downturns,
            proposals: proposalResults.values.sorted { ($0.turn, $0.kind) < ($1.turn, $1.kind) },
            receivedProposals: receivedProposals.count, signboard: signboard?.name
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
            guard end <= min(weeklyItems.count, baseline.weeklyItems.count) else { continue }
            investments[index].actualItems = GrowthItems.monthlyGap(
                weeklyItems[start..<end], over: baseline.weeklyItems[start..<end]
            )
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
            "- 緊急融資：現金が月の支出の半分を切り、自動プレイヤーが借りた会社の数と、回数の合計。倒産していなくても、借りて生き延びた会社は健全とは言えない",
            "- 社員まかせ：\(GrowthStrategyRunner.handoverTurn)週から販売担当と仕入れ担当に任せ、社長は売買も出品もしない。店長は置かず、設定は画面の初期値のまま",
            "- 投資の条件：24週以降（固定客の整備工場は\(GrowthStrategyRunner.workshopTurn)週以降）、直近12週の合計が黒字、投資後に支出の3か月分と、"
                + "試算の台数まで在庫を積み増す資金が残る。前の投資で見込んだ在庫が埋まっていなければ、その資金も残す。借入は限度額の半分まで",
            "",
            "## 型ごとの結果"
        ]
        for years in [1, 3, 5, 10] where years <= self.years {
            lines += [
                "",
                "### \(years)年",
                "",
                "| 型 | 倒産 | 緊急融資 | 現金 | 借入 | 企業価値 | 店舗数 | 累計販売 | 固定客 |",
                "|---|---:|---:|---:|---:|---:|---:|---:|---:|"
            ]
            for plan in plans {
                let all = planRuns(plan)
                let points = all.compactMap { $0.checkpoints.first { $0.years == years && !$0.bankrupt } }
                func cell(_ value: (GrowthCheckpoint) -> Int) -> String { Self.range(points.map(value)) }
                lines.append(
                    "| \(plan.displayName) | \(Self.bankruptcies(all, by: years)) | \(Self.emergencyLoans(all, by: years)) | \(cell(\.cash)) | \(cell(\.debt)) | "
                        + "\(cell(\.companyValue)) | \(cell(\.stores)) | \(cell(\.cumulativeSales)) | \(cell(\.customers)) |"
                )
            }
        }

        lines += [
            "",
            "## 年ごとの内訳",
            "",
            "赤字の原因が、運営の下手さか、ゲームの厳しさかを見分けるための数字。すべて1か月あたりの全店合計で、検証どうしの中央値。",
            "途中で倒産した年も、続いた週数で1か月あたりに直して入れる。",
            "",
            "| 型 | 年 | 検証の数 | 平均在庫／目標 | 来店 | うち工数切れ | 成約 | 成約率 | 1台の粗利 | 仕入れ | 固定費 | 人件費 | 利息 | 出品→成約 | 出品の損益 | 営業利益 |",
            "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"
        ]
        for plan in plans {
            let all = planRuns(plan)
            for number in 1...self.years {
                let entries = all.flatMap(\.yearly).filter { $0.year == number }
                guard !entries.isEmpty else { continue }
                func median(digits: Int = 1, _ value: (GrowthYear) -> Double) -> String {
                    String(format: "%.\(digits)f", Self.median(entries.map(value)))
                }
                func monthly(_ total: KeyPath<GrowthYear, Int>, digits: Int = 1) -> String {
                    median(digits: digits) { $0.monthly($0[keyPath: total]) }
                }
                let stock = median { $0.average($0.stockWeeks) } + "／" + median { $0.average($0.targetStockWeeks) }
                let cells = [
                    plan.displayName, "\(number)", "\(entries.count)/\(all.count)", stock,
                    monthly(\.visitors), monthly(\.waiting), monthly(\.sales), median { $0.closeRate * 100 } + "%",
                    median { $0.grossPerSale }, monthly(\.purchases), monthly(\.fixedCosts, digits: 0), monthly(\.personnel, digits: 0),
                    monthly(\.interest, digits: 0), monthly(\.consigned) + "→" + monthly(\.consignedSales),
                    monthly(\.consignedProfit, digits: 0), monthly(\.operatingProfit, digits: 0)
                ]
                lines.append("| " + cells.joined(separator: " | ") + " |")
            }
        }

        lines += visitorLines(plans)
        lines += delegationLines()
        lines += downturnLines(plans)
        lines += proposalLines()
        lines += [
            "",
            "## 投資の回収",
            "",
            "| 型 | 投資した回数 | 最初に投資した週 | 投資額の合計 | 回収できた割合 | 回収までの週数 | 終わりの時点の差し引き |",
            "|---|---:|---:|---:|---:|---:|---:|"
        ]
        for plan in plans where plan.invests {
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
            "在庫の資金は、試算の台数まで積み増すのにかかる額。前の投資の残りは、前の投資で見込んだ在庫のうち、まだ埋まっていなかった分の資金。",
            "在庫の台数は、投資した店の、試算の前提と実際の平均。",
            "実際の平均は、工事が終わってから、次の投資か検証の終わりまで。専門店は、並べた改装車の台数で比べる。",
            "台数が試算に届かなければ在庫不足、届いているのに収支が外れたなら、来店か成約率の見込み違いを疑う。",
            "",
            "| 型 | シード | 週 | 内容 | 投資額 | 在庫の資金 | 前の投資の残り | 借入 | 在庫の台数（試算→実際） | 試算の月の収支（幅） | 試算の回収 | 実績の月の収支 | 回収した週 |",
            "|---|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|"
        ]
        for run in runs {
            for item in run.investments {
                let forecast = item.forecast.map { "\($0.monthlyGain)（\($0.pessimisticGain)〜\($0.optimisticGain)）" } ?? "—"
                let payback = item.forecast.map { $0.paybackMonths.map { "\($0)か月" } ?? "回収困難" } ?? "—"
                let actual = item.actualStock.map { String(format: "%.1f", $0) } ?? "—"
                let stock = item.assumedStock.map { "\(item.stockLabel ?? "") \($0)→\(actual)" } ?? "—"
                lines.append(
                    "| \(run.plan.displayName) | \(run.seed) | \(item.turn) | \(item.title) | \(item.cost) | "
                        + "\(item.addedStockCost) | \(item.unfilledStockCost) | \(item.loan) | \(stock) | \(forecast) | \(payback) | \(item.actualMonthlyGain.map(String.init) ?? "—") | "
                        + "\(item.recoveredTurn.map(String.init) ?? "未回収") |"
                )
            }
        }

        lines += itemLines()
        lines += forecastLines(for: plans)
        lines += [
            "",
            "## 戦略ごとの節目",
            "",
            "| 型 | シード | 創業した地区 | 完走 | 節目 | 投資を見送った月数と理由 | 12週利益の最高 | ネットオークションの割合 | 緊急融資 | 最低現金 | 最大借入 |",
            "|---|---:|---|---|---|---|---:|---:|---:|---:|---:|"
        ]
        for run in runs {
            let postponed = run.postponed.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
                .map { "\($0.key) \($0.value)" }.joined(separator: "、")
            lines.append(
                "| \(run.plan.displayName) | \(run.seed) | \(run.foundingDistrict) | "
                    + "\(run.bankrupt ? "倒産（\(run.completedWeeks)週）" : "\(run.completedWeeks)週") | "
                    + "\(milestones(of: run)) | \(postponed.isEmpty ? "—" : postponed) | "
                    + "\(run.bestTwelveWeekProfit.map(String.init) ?? "—") | "
                    + "\(String(format: "%.1f%%", run.networkAuctionShare * 100)) | \(run.emergencyLoans())回 | \(run.minimumCash) | \(run.maximumDebt) |"
            )
        }

        let violations = runs.flatMap { run in run.invariantViolations.map { "- \(run.plan.displayName) シード\(run.seed)：\($0)" } }
        lines += ["", "## 整合性チェック", "", violations.isEmpty ? "- 違反なし" : violations.joined(separator: "\n")]
        return lines.joined(separator: "\n") + "\n"
    }

    /// 不況の週と、ほかの週の利益。
    private func downturnLines(_ plans: [GrowthPlan]) -> [String] {
        guard runs.contains(where: { !$0.downturns.isEmpty }) else { return [] }
        var lines = [
            "",
            "## 不況のときと、ふだんの差",
            "",
            "不況は、中古車の需要が平年の\(Int(GrowthStrategyRunner.downturnDemand * 100))%を下回った週。利益は1か月あたりの、粗利から費用と利息を引いた額（特別損益は含まない）。検証どうしの中央値。",
            "終わりの累計は、現金−借入＋在庫の仕入れ値＋投資額。",
            "",
            "| 型 | 不況の週 | 不況の月の利益 | ふだんの月の利益 | 不況の月が赤字の会社 | 倒産 | 緊急融資 | 最低現金 | 終わりの累計 |",
            "|---|---:|---:|---:|---:|---:|---:|---:|---:|"
        ]
        for plan in plans {
            let all = runs.filter { $0.plan == plan }
            func profit(_ run: GrowthRun, _ isDownturn: Bool) -> Double? {
                let weeks = zip(run.weeklyItems, run.downturns).filter { $0.1 == isDownturn }.map(\.0.net)
                return weeks.isEmpty ? nil : Double(weeks.reduce(0, +)) * 4 / Double(weeks.count)
            }
            let bad = all.compactMap { profit($0, true) }, usual = all.compactMap { profit($0, false) }
            let cells = [
                plan.displayName, Self.range(all.map { $0.downturns.filter { $0 }.count }),
                Self.range(bad.map { Int($0.rounded()) }), Self.range(usual.map { Int($0.rounded()) }),
                "\(bad.filter { $0 < 0 }.count)/\(bad.count)", Self.bankruptcies(all, by: years), Self.emergencyLoans(all, by: years),
                Self.range(all.map(\.minimumCash)), Self.range(all.compactMap(\.weeklyBalance.last))
            ]
            lines.append("| " + cells.joined(separator: " | ") + " |")
        }
        let boards = runs.compactMap { run in run.signboard.map { "\(run.seed) \($0)" } }
        if !boards.isEmpty { lines += ["", "選んだ看板：" + boards.joined(separator: "、")] }
        return lines
    }

    /// 採用した提案の、見込みの当たり具合。
    private func proposalLines() -> [String] {
        let all = runs.filter { $0.plan == .proposals }
        guard !all.isEmpty else { return [] }
        let results = all.flatMap(\.proposals)
        var lines = [
            "",
            "## 提案の見込みと実際",
            "",
            "届いた提案 \(all.reduce(0) { $0 + $1.receivedProposals })件、結果まで出た提案 \(results.count)件。実際の割合は、見込みの真ん中を100とした中央値。",
            "",
            "| 種類 | 担当 | 採用 | 幅に入った | 幅より少ない | 幅より多い | 実際の割合 |",
            "|---|---|---:|---:|---:|---:|---:|"
        ]
        let groups = Dictionary(grouping: results) { [$0.kind, $0.role] }
        for key in groups.keys.sorted(by: { $0.joined() < $1.joined() }) {
            let items = groups[key] ?? [], judged = items.filter(\.isJudged)
            let ratio = Self.median(judged.map { Double($0.observed) * 200 / Double(max(1, $0.low + $0.high)) })
            let cells = [
                key[0], key[1], "\(items.count)", "\(judged.filter(\.isHit).count)/\(judged.count)",
                "\(judged.filter { $0.observed < $0.low }.count)", "\(judged.filter { $0.observed > $0.high }.count)",
                judged.isEmpty ? "—" : String(format: "%.0f", ratio)
            ]
            lines.append("| " + cells.joined(separator: " | ") + " |")
        }
        return lines
    }

    /// 同じシードの「何も広げない型」と「社員まかせ」を、年ごとに並べる。
    private func delegationLines() -> [String] {
        let pairs = runs.filter { $0.plan == .delegated }.compactMap { run in
            runs.first { $0.plan == .none && $0.seed == run.seed }.map { (owner: $0, staff: run) }
        }
        guard !pairs.isEmpty else { return [] }
        var lines = [
            "",
            "## 「社員まかせ」と「何も広げない型」の差",
            "",
            "左が社長の運営（何も広げない型）、右が社員まかせ。どちらも中央値で、かっこの中は、同じシードどうしの差の中央値。",
            "営業利益と人件費は1か月あたり。1年目は、最初の\(GrowthStrategyRunner.handoverTurn)週がどちらも社長の運営。",
            "比べるのは、その年に両方が続いていたシードだけ。倒産と緊急融資は、その年の終わりまでの累計。",
            "故障したままの在庫は、平均在庫のうち、故障を直さずに店に置いている台数。社員まかせでは、整備は初期値のまま社長の担当なので直されない。",
            "",
            "| 年 | 比べた数 | 営業利益 | 成約率 | 1台の粗利 | 人件費 | 平均在庫 | 故障したままの在庫 | 倒産 | 緊急融資 | 最大の借入 |",
            "|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"
        ]
        for number in 1...years {
            let entries = pairs.compactMap { pair -> (owner: GrowthYear, staff: GrowthYear)? in
                guard let owner = pair.owner.yearly.first(where: { $0.year == number }),
                      let staff = pair.staff.yearly.first(where: { $0.year == number }) else { return nil }
                return (owner, staff)
            }
            guard !entries.isEmpty else { continue }
            func cell(digits: Int = 0, unit: String = "", _ value: (GrowthYear) -> Double) -> String {
                let owner = Self.median(entries.map { value($0.owner) })
                let staff = Self.median(entries.map { value($0.staff) })
                let gap = Self.median(entries.map { value($0.staff) - value($0.owner) })
                return String(format: "%.\(digits)f\(unit) → %.\(digits)f\(unit)（%+.\(digits)f）", owner, staff, gap)
            }
            let owners = pairs.map(\.owner), staff = pairs.map(\.staff)
            let cells = [
                "\(number)", "\(entries.count)/\(pairs.count)",
                cell { $0.monthly($0.operatingProfit) }, cell(digits: 1, unit: "%%") { $0.closeRate * 100 },
                cell(digits: 1) { $0.grossPerSale }, cell { $0.monthly($0.personnel) },
                cell(digits: 1) { $0.average($0.stockWeeks) }, cell(digits: 1) { $0.average($0.faultyStockWeeks) },
                Self.bankruptcies(owners, by: number) + " → " + Self.bankruptcies(staff, by: number),
                Self.emergencyLoans(owners, by: number) + " → " + Self.emergencyLoans(staff, by: number),
                cell { Double($0.maximumDebt) }
            ]
            lines.append("| " + cells.joined(separator: " | ") + " |")
        }
        return lines
    }

    /// 来店が増減した理由と、在庫の中身。見積もりが外れたとき、どこがずれたのかを見る。
    private func visitorLines(_ plans: [GrowthPlan]) -> [String] {
        var lines = [
            "",
            "## 来店と競合、在庫の中身",
            "",
            "検証どうしの中央値。来店と仕入れは1か月あたり、競合の店数と台数は平均。競合の店数は、創業した地区と全地区の合計。",
            "他地区からの来店は、店ごとの見込みの合計。固定客と専門の客は、実際に来た数。社員の仕入れには、担当者を雇う前に落札した車が少し混じる。",
            "",
            "| 型 | 年 | 地区で車を探す客 | 創業店を選ぶ割合 | 競合の店数（地区／全体） | 来店 | 固定客 | 専門の客 | 他地区から | 平均在庫 | 改装の車 | 社員の仕入れ | うち故障車 |",
            "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"
        ]
        for plan in plans {
            for number in 1...years {
                let entries = runs.filter { $0.plan == plan }.flatMap { run in
                    run.yearly.filter { $0.year == number }.map { (year: $0, district: run.foundingDistrict) }
                }
                guard !entries.isEmpty else { continue }
                func median(_ format: String = "%.1f", _ value: (GrowthYear) -> Double) -> String {
                    String(format: format, Self.median(entries.map { value($0.year) }))
                }
                let local = Self.median(entries.map { $0.year.average($0.year.rivalStoreWeeks[$0.district, default: 0]) })
                let cells = [
                    plan.displayName, "\(number)", median { $0.monthly($0.districtBuyers) },
                    median { $0.weeks == 0 ? 0 : $0.foundingShare / Double($0.weeks) * 100 } + "%",
                    String(format: "%.1f", local) + "／" + median { $0.average($0.rivalStoreWeeks.values.reduce(0, +)) },
                    median { $0.monthly($0.visitors) }, median { $0.monthly($0.returningVisitors) },
                    median { $0.monthly($0.specialtyVisitors) },
                    median { $0.weeks == 0 ? 0 : $0.wideAreaVisitors * 4 / Double($0.weeks) },
                    median { $0.average($0.stockWeeks) }, median { $0.average($0.projectStockWeeks) },
                    median { $0.monthly($0.staffPurchases) }, median("%.2f") { $0.monthly($0.faultyStaffPurchases) }
                ]
                lines.append("| " + cells.joined(separator: " | ") + " |")
            }
        }
        return lines
    }

    /// 「今後4週間の見通し」の幅に、実績が入った割合。
    /// 試算が外れたとき、粗利と費用のどの項目がずれたのかを見る。
    private func itemLines() -> [String] {
        var lines = [
            "",
            "## 投資の試算と実績の、項目ごとの差",
            "",
            "どの欄も「試算 → 実績」で、1か月あたり。実績は、上の表と同じ期間の「何も広げない型」との差。費用は、増えるほど大きい正の数。",
            "その他は、実績の月の収支のうち、項目の合計で説明できない残り。代金を受け払いする時期のずれなどが入る。",
            "在庫は、投資した店の計画の台数と、試算が見込んだ台数。",
            "",
            "| 型 | シード | 週 | 内容 | 在庫（計画→見込み） | " + GrowthItems.columns.map(\.name).joined(separator: " | ") + " | 収支 | その他 |",
            "|---|---:|---:|---|---:|" + String(repeating: "---:|", count: GrowthItems.columns.count + 2)
        ]
        for run in runs {
            for item in run.investments {
                guard let forecast = item.forecast else { continue }
                func cell(_ expected: Int, _ actual: Int?) -> String { "\(expected) → \(actual.map(String.init) ?? "—")" }
                let columns = GrowthItems.columns.map { column in
                    cell(forecast.items[keyPath: column.path], item.actualItems?[keyPath: column.path])
                }
                let rest = item.actualMonthlyGain.flatMap { gain in item.actualItems.map { gain - $0.net } }
                let cells = [
                    run.plan.displayName, "\(run.seed)", "\(item.turn)", item.title,
                    item.assumedStock.map { "\($0) → \(forecast.expectedStock)" } ?? "—"
                ] + columns + [cell(forecast.monthlyGain, item.actualMonthlyGain), rest.map(String.init) ?? "—"]
                lines.append("| " + cells.joined(separator: " | ") + " |")
            }
        }
        return lines
    }

    private func forecastLines(for plans: [GrowthPlan]) -> [String] {
        var lines = [
            "",
            "## 「今後4週間の見通し」と、その後4週の実績",
            "",
            "4週ごとに、店ごとの見通しの幅を控え、その後4週の実績と比べた。目標は、台数も営業利益も、幅に入る割合が70%以上。",
            "見通しは、その時点の在庫と入庫予定のまま続けたときの数字で、その後の仕入れ、投資、業者オークションへの出品は見込まない。",
            "台数は店頭で売れた分だけで、業者オークションに出した車は含まない。営業利益は、出品の損益も含む店の実績。",
            "真ん中は、幅の下限と上限の平均。真ん中と実績は、どちらも中央値。",
            "",
            "| 型 | 比べた数 | 台数：幅に入った | 幅より少ない | 幅より多い | 真ん中 → 実績 | 営業利益：幅に入った | 幅より少ない | 幅より多い | 真ん中 → 実績 | うち出品の損益（平均） |",
            "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"
        ]
        for plan in plans {
            let checks = runs.filter { $0.plan == plan }.flatMap(\.forecasts)
            guard !checks.isEmpty else { continue }
            func shares(_ side: KeyPath<GrowthForecastCheck, Int>) -> [String] {
                [0, -1, 1].map { value in
                    let count = checks.filter { $0[keyPath: side] == value }.count
                    return String(format: "%.0f%%", Double(count) * 100 / Double(checks.count))
                }
            }
            func medians(digits: Int, _ low: KeyPath<GrowthForecastCheck, Int>, _ high: KeyPath<GrowthForecastCheck, Int>,
                         _ actual: KeyPath<GrowthForecastCheck, Int>) -> String {
                let middle = Self.median(checks.map { Double($0[keyPath: low] + $0[keyPath: high]) / 2 })
                return String(format: "%.\(digits)f → %.\(digits)f", middle, Self.median(checks.map { Double($0[keyPath: actual]) }))
            }
            let consigned = Double(checks.reduce(0) { $0 + $1.consignedProfit }) / Double(checks.count)
            let cells = [plan.displayName, "\(checks.count)"]
                + shares(\.salesSide) + [medians(digits: 1, \.salesLow, \.salesHigh, \.sales)]
                + shares(\.profitSide) + [medians(digits: 0, \.profitLow, \.profitHigh, \.profit)]
                + [String(format: "%.1f", consigned)]
            lines.append("| " + cells.joined(separator: " | ") + " |")
        }
        return lines
    }

    private static func bankruptcies(_ runs: [GrowthRun], by year: Int) -> String {
        "\(runs.filter { $0.bankrupt && $0.completedWeeks <= year * 48 }.count)/\(runs.count)"
    }

    /// 緊急融資を受けた会社の数と、その回数の合計。
    private static func emergencyLoans(_ runs: [GrowthRun], by year: Int) -> String {
        let counts = runs.map { $0.emergencyLoans(throughYear: year) }.filter { $0 > 0 }
        return counts.isEmpty ? "0/\(runs.count)" : "\(counts.count)/\(runs.count)（計\(counts.reduce(0, +))回）"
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
            guard let opened = run.workshopOpened else { return "整備工場は入れていない" }
            parts.append("\(opened.turn)週に整備工場（固定客\(opened.customers)組）")
            parts.append(run.customersCoveredCost.map {
                "\($0.turn)週に固定客の粗利が費用を超えた（\($0.customers)組）"
            } ?? "固定客の粗利は費用に届かず")
        }
        return parts.isEmpty ? "—" : parts.joined(separator: "、")
    }

    /// 中央値（最小〜最大）。
    private static func range(_ values: [Int]) -> String {
        guard let low = values.min(), let high = values.max() else { return "—" }
        let median = Int(Self.median(values.map(Double.init)))
        return low == high ? "\(median)" : "\(median)（\(low)〜\(high)）"
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
