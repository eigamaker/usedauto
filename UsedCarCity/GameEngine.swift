import Combine
import Foundation

struct SimulationVehicleTransaction {
    enum Kind {
        case acquired
        case sold
    }

    let turn: Int
    let kind: Kind
    let storeID: UUID
    let source: ProcurementSource?
    let category: VehicleCategory
    let count: Int
    let revenue: Int
    let cost: Int
    let purchaseOrigin: PurchaseCaseOrigin?

    init(
        turn: Int,
        kind: Kind,
        storeID: UUID,
        source: ProcurementSource?,
        category: VehicleCategory,
        count: Int,
        revenue: Int,
        cost: Int,
        purchaseOrigin: PurchaseCaseOrigin? = nil
    ) {
        self.turn = turn
        self.kind = kind
        self.storeID = storeID
        self.source = source
        self.category = category
        self.count = count
        self.revenue = revenue
        self.cost = cost
        self.purchaseOrigin = purchaseOrigin
    }
}

enum WeeklyPresentationStage: String, Identifiable {
    case opening
    /// 案内から開く、新聞の「自社」面。
    case companyDesk
    case newspaper

    var id: String { rawValue }
}

@MainActor
final class GameEngine: ObservableObject {
    @Published var hasStarted = false
    @Published var year = 2026
    @Published var month = 1
    @Published var weekOfMonth = 1
    @Published var turn = 0
    @Published var cash = GameTuning.StoreCosts.startingCash
    @Published var debt = GameTuning.StoreCosts.startingDebt
    /// 前の週を締めたときの現金。週の現金増減は、ここからの差で出す。
    var cashAtLastClose = GameTuning.StoreCosts.startingCash
    @Published var companyValue = GameTuning.StoreCosts.startingCash - GameTuning.StoreCosts.startingDebt
    @Published var hasSaveData = false
    @Published var districts: [District] = []
    @Published var plots: [LandPlot] = []
    /// 広告と視認性の届き方の控え。地図の形は変わらないので、来客ごとに距離を測り直さない。
    var storeReachCache: [StoreReachKey: StoreReach] = [:]
    @Published var stores: [Store] = []
    @Published var competitors: [Competitor] = []
    @Published var reports: [MonthlyReport] = []
    @Published var monthlyReports: [MonthlyPLReport] = []
    @Published var purchaseCases: [PurchaseCase] = []
    @Published var customerCustomizationOrders: [CustomerCustomizationOrder] = []
    @Published var buyerLeads: [BuyerLead] = []
    @Published var cityEvents: [CityEvent] = []
    @Published var auctionListings: [AuctionListing] = []
    @Published var bidReservations: [BidReservation] = []
    @Published var auctionBidResults: [AuctionBidResult] = []
    @Published var networkAuctionListings: [NetworkAuctionListing] = []
    @Published var networkAuctionBidReservations: [NetworkAuctionBidReservation] = []
    @Published var networkAuctionBidResults: [NetworkAuctionBidResult] = []
    @Published var procurementInstructions: [ProcurementInstruction] = []
    @Published var competitorAuctionPurchases: [CompetitorAuctionPurchase] = []
    @Published var inboundShipments: [InboundShipment] = []
    @Published var auctionConsignments: [AuctionConsignment] = []
    @Published var pendingCustomerClaims: [PendingCustomerClaim] = []
    @Published var finance = FinanceSnapshot()
    @Published var lastReport: MonthlyReport?
    @Published var lastMonthlyReport: MonthlyPLReport?
    @Published var weeklyPresentationStage: WeeklyPresentationStage?
    @Published var gameOver = false
    @Published var tutorialStep: TutorialStep?
    @Published var tutorialPlotID: Int?
    /// ガイド（浜岡ナオ）のレッスン進行。案内は助言のみで、操作を禁止しません。
    @Published var guide = GuideProgress.dismissed
    /// 直前に終えた案内。画面の中で「次は地図で」と知らせるためだけに使い、保存しません。
    var lastFinishedGuideLesson: GuideLessonID?
    /// ガイドから店舗画面の特定タブへ誘導するためのリクエスト。
    @Published var guideStorePanelRequest: GuideStorePanel?
    /// 増えるたびに、開いている画面を閉じて地図へ戻る。
    @Published var mapReturnRequest = 0
    /// 店や提案の画面から、地図で広告の範囲を見たい時に入れる。
    @Published var advertisingMapRequest: AdvertisingPreview?
    @Published var unlockedFeatures: Set<String> = ["仕入", "価格設定", "出店"]
    @Published var regionalOperations: [RegionalOperation] = []
    @Published var intercityShipments: [IntercityShipment] = []
    @Published var nationalBrandStrength: Double = 0.48
    @Published var gasolinePrice: Double = 155
    @Published var nikkeiAverage: Double = 60_000
    @Published var classicMarketIndex: Double = 1.0
    @Published var marketDemandIndex: Double = 1.0
    @Published var economicState = EconomicState()
    @Published var economicHistory: [EconomicWeekRecord] = []
    @Published private(set) var scheduledEconomicEvents: [ScheduledEconomicEvent] = []
    @Published var activeEconomicEvents: [ActiveEconomicEvent] = []
    @Published var careerStatistics = CareerStatistics()
    @Published var priceWarChallenges: [PriceWarChallenge] = []
    @Published var financialDistressWeeks = 0
    /// 守りの打ち手のうち、週をまたいで続くもの。
    @Published var measures = CompanyMeasures()
    /// 社員からの提案と、採用した提案の結果。
    @Published var proposals: [StaffProposal] = []
    @Published var companyExpertise = BusinessExpertise()
    @Published var corporateOpportunities: [CorporateOpportunity] = []
    @Published var segmentMarkets: [MarketSegmentKey: SegmentMarketState] = [:]
    @Published var segmentTrends: [SegmentTrend] = []
    @Published var marketSignals: [MarketSignalRecord] = []
    @Published var newspaperIssues: [MarketNewspaperIssue] = []
    @Published var pendingVehicleTransactions: [VehicleTransactionRecord] = []
    @Published var ownerWorkEffortUsed = 0
    @Published private(set) var simulationSeed = 1
    var simulationTransactionHandler: ((SimulationVehicleTransaction) -> Void)?
    var openSegmentWeek: [MarketSegmentKey: SegmentWeekRecord] = [:]
    var procurementWeekActivities: [ProcurementActivityKey: ProcurementWeekActivity] = [:]
    var competitorAuctionSlotsRemaining: [UUID: Int] = [:]
    var competitorAuctionBudgetRemaining: [UUID: Int] = [:]
    var weeklyPresentationQueue: [WeeklyPresentationStage] = []
    let persistenceEnabled: Bool

    let maxTurns = 480

    struct ProcurementActivityKey: Hashable {
        let instructionID: UUID
        let source: ProcurementSource?
    }

    struct ProcurementWeekActivity {
        var acquiredCount = 0
        var spent = 0
        var reserved = 0
        var results: [String] = []
    }

    // Weekly transactions are stored only in reports. Month-end balances
    // cannot be reconstructed from the current company, so retain those.
    private struct MonthClose: Codable, Sendable {
        let id: UUID
        let year: Int
        let month: Int
        let endingCash: Int
        let debt: Int
        let inventoryAssets: Int
        let companyValue: Int

        init(_ report: MonthlyPLReport) {
            id = report.id
            year = report.year
            month = report.month
            endingCash = report.endingCash
            debt = report.debt
            inventoryAssets = report.inventoryAssets
            companyValue = report.companyValue
        }
    }

    private struct SaveData: Codable, Sendable {
        /// Saves are bound to the city map that produced their plots; a save
        /// from another map generation must not be restored.
        let mapID: String
        let year: Int
        let month: Int
        let weekOfMonth: Int
        let turn: Int
        let cash: Int
        let cashAtLastClose: Int
        let debt: Int
        let companyValue: Int
        let districts: [District]
        let plots: [LandPlot]
        let stores: [Store]
        let competitors: [Competitor]
        let reports: [MonthlyReport]
        let monthCloses: [MonthClose]
        let purchaseCases: [PurchaseCase]
        let customerCustomizationOrders: [CustomerCustomizationOrder]
        let buyerLeads: [BuyerLead]
        let cityEvents: [CityEvent]
        let auctionListings: [AuctionListing]
        let bidReservations: [BidReservation]
        let auctionBidResults: [AuctionBidResult]
        let networkAuctionListings: [NetworkAuctionListing]
        let networkAuctionBidReservations: [NetworkAuctionBidReservation]
        let networkAuctionBidResults: [NetworkAuctionBidResult]
        let procurementInstructions: [ProcurementInstruction]
        let competitorAuctionPurchases: [CompetitorAuctionPurchase]
        let inboundShipments: [InboundShipment]
        let auctionConsignments: [AuctionConsignment]
        let pendingCustomerClaims: [PendingCustomerClaim]
        let finance: FinanceSnapshot
        let unlockedFeatures: Set<String>
        let regionalOperations: [RegionalOperation]
        let intercityShipments: [IntercityShipment]
        let nationalBrandStrength: Double
        let gasolinePrice: Double
        let nikkeiAverage: Double
        let classicMarketIndex: Double
        let marketDemandIndex: Double
        let economicState: EconomicState
        let economicHistory: [EconomicWeekRecord]
        let scheduledEconomicEvents: [ScheduledEconomicEvent]
        let activeEconomicEvents: [ActiveEconomicEvent]
        let careerStatistics: CareerStatistics
        let priceWarChallenges: [PriceWarChallenge]
        let tutorialStep: TutorialStep?
        let tutorialPlotID: Int?
        let financialDistressWeeks: Int
        let measures: CompanyMeasures
        let proposals: [StaffProposal]
        let companyExpertise: BusinessExpertise
        let corporateOpportunities: [CorporateOpportunity]
        let segmentMarkets: [MarketSegmentKey: SegmentMarketState]
        let segmentTrends: [SegmentTrend]
        let marketSignals: [MarketSignalRecord]
        let newspaperIssues: [MarketNewspaperIssue]
        let pendingVehicleTransactions: [VehicleTransactionRecord]
        let simulationSeed: Int
        let openSegmentWeek: [MarketSegmentKey: SegmentWeekRecord]
        let guide: GuideProgress
        let ownerWorkEffortUsed: Int
    }

    struct AutomaticSaleResult {
        var sales = 0
        var revenue = 0
        var costOfSales = 0
        var cashCollected = 0
        var commission = 0
        var tradeIns = 0
        var attempts = 0
        var overBudgetLosses = 0
        var vehicleMismatchLosses = 0
    }

    /// 車検を通さず買い替えると決めた客。同じ週の処理の中で、翌週の来店に変わる。
    var replacementCustomers: [UUID: [ServiceCustomer]] = [:]
    private static let saveKey = "UsedCarCity.save.v70"
    // All instances use the same slot. Serialise writes and deletion. Cancel
    // superseded jobs that have not started. A running job completes first.
    private static let saveQueue = DispatchQueue(label: "UsedCarCity.save", qos: .utility)
    private static var queuedSave: (item: DispatchWorkItem, isDeletion: Bool)?
    private static var saveRevision = 0
    var isAdvancingWeek = false

    private static func enqueueSave(_ snapshot: SaveData?) {
        let key = saveKey
        saveRevision &+= 1
        let revision = saveRevision
        // A reset must still clear the old slot if a later write fails.
        if let queuedSave, !queuedSave.isDeletion { queuedSave.item.cancel() }
        let task = DispatchWorkItem { @Sendable in
            guard let snapshot else {
                UserDefaults.standard.removeObject(forKey: key)
                return
            }
            do {
                let data = try JSONEncoder().encode(snapshot)
                UserDefaults.standard.set(data, forKey: key)
            } catch {
                NSLog("Unable to encode game: %@", String(describing: error))
            }
        }
        task.notify(queue: .main) {
            if saveRevision == revision { queuedSave = nil }
        }
        queuedSave = (task, snapshot == nil)
        saveQueue.async(execute: task)
    }

    /// 書き終えていない保存があるか。
    var isSaveQueued: Bool { persistenceEnabled && Self.queuedSave != nil }

    /// 今ある保存をすべて書き終えた後に、メインスレッドで `completion` を呼ぶ。
    func afterQueuedSaves(_ completion: @escaping @MainActor @Sendable () -> Void) {
        Self.saveQueue.async {
            DispatchQueue.main.async { completion() }
        }
    }

    static let gasolineBaseline = 155.0
    private static let gasolineRange = 95.0...240.0
    static let nikkeiBaseline = 60_000.0
    static let nikkeiRange = 15_000.0...120_000.0
    private var pendingSave: SaveData?

    init(persistenceEnabled: Bool = true) {
        self.persistenceEnabled = persistenceEnabled
        districts = Self.makeDistricts()
        plots = Self.makePlots()
        competitors = Self.makeCompetitors()
        placeCompetitors()
        if persistenceEnabled,
           let data = Self.saveQueue.sync(execute: { UserDefaults.standard.data(forKey: Self.saveKey) }),
           let saved = try? JSONDecoder().decode(SaveData.self, from: data),
           saved.mapID == CityMapDefinition.suihama.id {
            pendingSave = saved
            hasSaveData = true
        }
#if DEBUG
        if ["-demo-tutorial-purchase", "-demo-survey", "-demo-opening-day"].contains(where: CommandLine.arguments.contains), !hasStarted {
            startNewGame()
            if let plot = recommendedFoundingPlot {
                selectFoundingPlot(plot.id)
                _ = buildStore(on: plot, type: .small, mode: .lease, loanAmount: 0)
            }
            if CommandLine.arguments.contains("-demo-opening-day"), let store = stores.first {
                for category in store.advisedCategories { _ = buyInventory(category: category, count: 3, storeID: store.id) }
                openFoundingStoreAtOnce()
            }
        } else if CommandLine.arguments.contains("-demo-tutorial"), !hasStarted {
            startNewGame()
        } else if (CommandLine.arguments.contains("-demo-map") || CommandLine.arguments.contains("-demo-map-zoom") || CommandLine.arguments.contains("-demo-store") || CommandLine.arguments.contains("-demo-team") || CommandLine.arguments.contains("-demo-finance") || CommandLine.arguments.contains("-demo-proposal") || CommandLine.arguments.contains("-demo-catalog") || CommandLine.arguments.contains("-demo-auction") || CommandLine.arguments.contains("-demo-hq") || CommandLine.arguments.contains("-demo-goals") || CommandLine.arguments.contains("-demo-ending") || CommandLine.arguments.contains("-demo-competition") || CommandLine.arguments.contains("-demo-construction") || CommandLine.arguments.contains("-demo-national") || CommandLine.arguments.contains("-demo-managers") || CommandLine.arguments.contains("-demo-specialty") || CommandLine.arguments.contains("-demo-customers")) && !hasStarted {
            prepareDemoCompany()
        }
        if CommandLine.arguments.contains("-demo-goals") {
            companyValue = 32_000
            careerStatistics.totalSales = 88
            careerStatistics.totalRevenue = 24_600
            careerStatistics.bestWeeklySales = 7
            careerStatistics.profitableWeeks = 46
            careerStatistics.salesByYear[year] = 88
            careerStatistics.completedMilestones = [.salesFoundation]
        }
        if CommandLine.arguments.contains("-demo-ending") {
            companyValue = 82_000
            nationalBrandStrength = 1.18
            careerStatistics.totalSales = 516
            careerStatistics.totalRevenue = 168_400
            careerStatistics.bestWeeklySales = 12
            careerStatistics.profitableWeeks = 326
            careerStatistics.salesByYear[year] = 112
            careerStatistics.completedMilestones = Set(BusinessMilestoneID.allCases)
            stores.indices.forEach { stores[$0].reputation = 1.12 }
        }
        if CommandLine.arguments.contains("-demo-competition"),
           let store = stores.first,
           let district = plot(id: store.plotID)?.district {
            cash = 20_000
            turn = 25
            let aggressor = competitors.first(where: { competitor in
                competitor.plotIDs.contains { plot(id: $0)?.district == district }
            }) ?? competitors[0]
            priceWarChallenges = [PriceWarChallenge(
                competitorID: aggressor.id,
                district: district,
                startedTurn: turn,
                expiresTurn: turn + 4,
                intensity: 1.08
            )]
            competitors[0].strength = 0.90
        }
        if CommandLine.arguments.contains("-demo-team"), let storeID = stores.first?.id,
           stores.first?.employees.isEmpty == true {
            _ = hireStaff(for: storeID)
            _ = hireStaff(for: storeID)
        }
        if CommandLine.arguments.contains("-demo-construction"), stores.count == 1,
           let plot = plots.first(where: { $0.district == .highway && isAvailable($0.occupant) && $0.development == nil }) {
            _ = buildStore(on: plot, type: .roadside, mode: .lease, marketPolicy: StoreMarketPolicy(priorityCategories: [.minivan, .pickup], targetPurpose: .corporate), facilities: [.corporateDesk], loanAmount: 100_000)
        }
        if CommandLine.arguments.contains("-demo-managers"), stores.count == 1 { prepareManagerDemo() }
        if CommandLine.arguments.contains("-demo-managers"), proposals.isEmpty {
            var notes: [String] = []
            createProposals(notes: &notes)
        }
        if CommandLine.arguments.contains("-demo-specialty"), stores.first?.completedProjects.isEmpty == true { prepareSpecialtyDemo() }
        if CommandLine.arguments.contains("-demo-customers"), stores.first?.customers.isEmpty == true { prepareCustomerDemo() }
        if CommandLine.arguments.contains("-demo-national"), regionalOperations.isEmpty {
            companyValue = 120_000
            cash = 180_000
            _ = establishRegionalOffice(in: "shinonome")
            _ = openFranchise(in: "shinonome")
            _ = acquireLocalDealer(in: "shinonome")
            _ = establishRegionalOffice(in: "naniwa")
            _ = openFranchise(in: "naniwa")
        }
#endif
    }

    var progress: Double { Double(turn) / Double(maxTurns) }
    var totalInventory: Int { stores.reduce(0) { $0 + $1.inventoryCount } }
    var gasolinePricePerLiter: Int { Int(gasolinePrice.rounded()) }
    var nikkeiAverageYen: Int { Int(nikkeiAverage.rounded()) }
    var marketDemandPercentage: Int { Int((marketDemandIndex * 100).rounded()) }
    var customerTrafficIndex: Double { marketDemandIndex }
    var customerTrafficPercentage: Int { Int((customerTrafficIndex * 100).rounded()) }

    var householdPurchasingPowerIndex: Double {
        let fuelBurden = min(1.5, max(-0.8, (economicState.gasolinePrice - 155) / 45))
        return min(1.35, max(0.65,
            1
                + (economicState.realActivityIndex - 1) * 0.45
                + (economicState.consumerConfidenceIndex - 1) * 0.25
                - (economicState.costPressureIndex - 1) * 0.25
                - fuelBurden * 0.15
        ))
    }

    /// Existing vehicle-demand calculations continue to consume a normalized
    /// value while the player sees the familiar yen-per-litre market price.
    var fuelPriceIndex: Double {
        get { gasolinePrice / Self.gasolineBaseline }
        set {
            gasolinePrice = min(Self.gasolineRange.upperBound, max(Self.gasolineRange.lowerBound, newValue * Self.gasolineBaseline))
            economicState.gasolinePrice = gasolinePrice
        }
    }

    /// Existing callers continue to consume a normalized real-economy value,
    /// but it is no longer derived from the visible stock index.
    var economicIndex: Double {
        get { economicState.realActivityIndex }
        set {
            economicState.realActivityIndex = min(1.30, max(0.70, newValue))
        }
    }
    var currentDistrictsByKind: [DistrictKind: District] { Dictionary(uniqueKeysWithValues: districts.map { ($0.kind, $0) }) }
    /// 創業（1店舗目の契約）がまだ終わっていない状態。
    var isFoundingPhase: Bool { stores.isEmpty }

    // Score each available lot once. All lots in a district share the same
    // supply factor. Retain district and plot order to break ties as before.
    func foundingSelection(among available: [LandPlot]) -> (candidates: [LandPlot], recommended: LandPlot?) {
        let grouped = Dictionary(grouping: available, by: \.district)
        var winners: [(plot: LandPlot, score: Double)] = []
        for kind in DistrictKind.allCases {
            guard let lots = grouped[kind] else { continue }
            let supply = recommendedCategories(for: kind).prefix(3).reduce(0.0) {
                $0 + vehicleSupply($1, in: kind)
            } / 3.0
            let ranked = lots.map { plot in
                let efficiency = Double(estimatedVisitors(for: plot)) / Double(max(1, plot.monthlyRent))
                let score = efficiency * plot.visibility * plot.access * plot.traffic * (0.82 + supply * 0.18)
                return (plot: plot, score: score)
            }
            if let best = ranked.max(by: { $0.score < $1.score }) { winners.append(best) }
        }
        return (winners.map(\.plot), winners.max(by: { $0.score < $1.score })?.plot)
    }

    var foundingSelection: (candidates: [LandPlot], recommended: LandPlot?) { foundingSelection(among: foundingLots) }
    /// 地区ごとに、いちばん条件のよい空き地。
    var foundingCandidatePlots: [LandPlot] { foundingSelection.candidates }
    var recommendedFoundingPlot: LandPlot? { foundingSelection.recommended }

    var saveSummary: String? {
        guard let saved = pendingSave else { return nil }
        return "\(saved.year)年\(saved.month)月 第\(saved.weekOfMonth)週・現金\(saved.cash.currency)"
    }

    func startNewGame(simulationSeed: Int? = nil) {
        beginNewGame(simulationSeed: simulationSeed)
    }

    private func beginNewGame(simulationSeed: Int? = nil) {
        resetState(removeSave: true, simulationSeed: simulationSeed)
        hasStarted = true
        cash = GameTuning.StoreCosts.startingCash
        debt = GameTuning.StoreCosts.startingDebt
        companyValue = GameTuning.StoreCosts.startingCash - GameTuning.StoreCosts.startingDebt
        tutorialStep = .chooseLocation
        tutorialPlotID = nil
        guide = GuideProgress()
        cityEvents = plots.compactMap { plot in
            guard let project = plot.development else { return nil }
            return CityEvent(turn: 0, kind: .development, title: "\(project.title)が計画中", detail: "完成まで\(project.monthsRemaining)週間。周辺人口と交通量が増える見込みです", district: plot.district, plotID: plot.id)
        }
        generateAuctionListings()
        generateNetworkAuctionListings()
        generateCorporateOpportunities()
        recalculateAssets()
        save()
    }

    func loadGame() {
        guard let saved = pendingSave else { return }
        apply(saved)
        hasStarted = true
        // 担当と「任せる」が別だったころの保存でも、担当のいる仕事は始まるようにする。仕入れを止めた店はそのままにする。
        for store in stores { updateDuties(for: [.sales, .service], at: store.id) }
        if tutorialStep == .reviewFirstResult { completeTutorial() }
    }

    func returnToTitle() {
        // The in-memory snapshot is already current, even while encoding.
        save()
        hasStarted = false
        weeklyPresentationStage = nil
        weeklyPresentationQueue = []
        gameOver = false
    }

    func resetGame(simulationSeed: Int? = nil) {
        resetState(removeSave: true, simulationSeed: simulationSeed)
    }

    private func resetState(removeSave: Bool, simulationSeed requestedSeed: Int? = nil) {
        hasStarted = false
        year = 2026; month = 1; weekOfMonth = 1; turn = 0; cash = GameTuning.StoreCosts.startingCash; cashAtLastClose = cash; debt = GameTuning.StoreCosts.startingDebt; companyValue = GameTuning.StoreCosts.startingCash - GameTuning.StoreCosts.startingDebt
        districts = Self.makeDistricts(); plots = Self.makePlots(); competitors = Self.makeCompetitors()
        stores = []; reports = []; monthlyReports = []; purchaseCases = []; customerCustomizationOrders = []; buyerLeads = []; cityEvents = []; auctionListings = []; bidReservations = []; auctionBidResults = []; networkAuctionListings = []; networkAuctionBidReservations = []; networkAuctionBidResults = []; procurementInstructions = []; competitorAuctionPurchases = []; inboundShipments = []; auctionConsignments = []; pendingCustomerClaims = []; regionalOperations = []; intercityShipments = []; corporateOpportunities = []
        segmentMarkets = [:]; segmentTrends = []; marketSignals = []; newspaperIssues = []; pendingVehicleTransactions = []; openSegmentWeek = [:]
        ownerWorkEffortUsed = 0
        competitorAuctionSlotsRemaining = [:]; competitorAuctionBudgetRemaining = [:]
        simulationSeed = requestedSeed ?? Int.random(in: 1...Int.max / 4)
        economicState = EconomicState()
        economicHistory = []
        activeEconomicEvents = []
        scheduledEconomicEvents = makeEconomicEventSchedule()
        companyExpertise = BusinessExpertise()
        nationalBrandStrength = 0.48
        gasolinePrice = Self.gasolineBaseline
        nikkeiAverage = Self.nikkeiBaseline
        classicMarketIndex = 1.0
        marketDemandIndex = 1.0
        careerStatistics = CareerStatistics(); priceWarChallenges = []; financialDistressWeeks = 0; measures = CompanyMeasures(); proposals = []; finance = FinanceSnapshot(); lastReport = nil; lastMonthlyReport = nil; weeklyPresentationStage = nil; weeklyPresentationQueue = []; gameOver = false; tutorialStep = nil; tutorialPlotID = nil
        guide = .dismissed
        guideStorePanelRequest = nil
        unlockedFeatures = ["仕入", "価格設定", "出店"]
        placeCompetitors()
        if removeSave && persistenceEnabled {
            pendingSave = nil
            hasSaveData = false
            Self.enqueueSave(nil)
        }
    }

    private func apply(_ saved: SaveData) {
        year = saved.year
        month = saved.month
        weekOfMonth = saved.weekOfMonth
        turn = saved.turn
        cash = saved.cash
        cashAtLastClose = saved.cashAtLastClose
        debt = saved.debt
        companyValue = saved.companyValue
        districts = saved.districts
        plots = saved.plots
        stores = saved.stores
        competitors = saved.competitors
        reports = saved.reports
        let weeksByMonth = Dictionary(grouping: saved.reports) { $0.year * 12 + $0.month }
        monthlyReports = saved.monthCloses.map { close in
            let weeks = weeksByMonth[close.year * 12 + close.month, default: []].sorted { $0.week < $1.week }
            return monthlySummary(id: close.id, year: close.year, month: close.month, weeks: weeks,
                                  endingCash: close.endingCash, debt: close.debt,
                                  inventoryAssets: close.inventoryAssets, companyValue: close.companyValue)
        }
        purchaseCases = saved.purchaseCases
        customerCustomizationOrders = saved.customerCustomizationOrders
        buyerLeads = saved.buyerLeads
        cityEvents = saved.cityEvents
        auctionListings = saved.auctionListings
        bidReservations = saved.bidReservations
        auctionBidResults = saved.auctionBidResults
        networkAuctionListings = saved.networkAuctionListings
        networkAuctionBidReservations = saved.networkAuctionBidReservations
        networkAuctionBidResults = saved.networkAuctionBidResults
        procurementInstructions = saved.procurementInstructions
        competitorAuctionPurchases = saved.competitorAuctionPurchases
        inboundShipments = saved.inboundShipments
        auctionConsignments = saved.auctionConsignments
        pendingCustomerClaims = saved.pendingCustomerClaims
        finance = saved.finance
        unlockedFeatures = saved.unlockedFeatures
        regionalOperations = saved.regionalOperations
        intercityShipments = saved.intercityShipments
        nationalBrandStrength = saved.nationalBrandStrength
        gasolinePrice = saved.gasolinePrice
        nikkeiAverage = saved.nikkeiAverage
        classicMarketIndex = saved.classicMarketIndex
        marketDemandIndex = saved.marketDemandIndex
        economicState = saved.economicState
        economicHistory = saved.economicHistory
        scheduledEconomicEvents = saved.scheduledEconomicEvents
        activeEconomicEvents = saved.activeEconomicEvents
        careerStatistics = saved.careerStatistics
        priceWarChallenges = saved.priceWarChallenges
        tutorialStep = saved.tutorialStep
        tutorialPlotID = saved.tutorialPlotID
        financialDistressWeeks = saved.financialDistressWeeks
        measures = saved.measures
        proposals = saved.proposals
        companyExpertise = saved.companyExpertise
        corporateOpportunities = saved.corporateOpportunities
        segmentMarkets = saved.segmentMarkets
        segmentTrends = saved.segmentTrends
        marketSignals = saved.marketSignals
        newspaperIssues = saved.newspaperIssues
        pendingVehicleTransactions = saved.pendingVehicleTransactions
        simulationSeed = saved.simulationSeed
        openSegmentWeek = saved.openSegmentWeek
        guide = saved.guide
        ownerWorkEffortUsed = saved.ownerWorkEffortUsed
        lastReport = reports.first
        lastMonthlyReport = monthlyReports.first
    }

    func district(for plot: LandPlot) -> District { districts.first(where: { $0.kind == plot.district })! }
    // Cache positions only. Always read current occupancy and prices. A
    // different plot order (e.g. after loading) rebuilds the index on demand.
    private var plotIndices: [Int: Int] = [:]

    func plot(id: Int) -> LandPlot? {
        let current = plots
        if let index = plotIndices[id], current.indices.contains(index), current[index].id == id {
            return current[index]
        }
        plotIndices = Dictionary(uniqueKeysWithValues: current.indices.map { (current[$0].id, $0) })
        return plotIndices[id].map { current[$0] }
    }
    func store(at plotID: Int) -> Store? { stores.first(where: { $0.plotIDs.contains(plotID) }) }

    func isFoundingCandidate(_ plot: LandPlot) -> Bool {
        foundingCandidatePlots.contains(where: { $0.id == plot.id })
    }

    func selectFoundingPlot(_ plotID: Int) {
        guard stores.isEmpty,
              let plot = plot(id: plotID), isFoundingLot(plot) else { return }
        guard tutorialPlotID != plotID || tutorialStep == .chooseLocation else { return }
        tutorialPlotID = plotID
        if tutorialStep == .chooseLocation { tutorialStep = .buildStore }
        save()
    }

    func estimatedVisitors(for plot: LandPlot) -> Int {
        let district = district(for: plot)
        let base = Double(district.population) / 750
        return max(28, Int(base * district.trafficIndex * plot.traffic * plot.visibility * (1.15 - district.competition * 0.18)))
    }

    /// 購入検討客の、月ごとの多さ。
    func buyerSeasonIndex(in month: Int) -> Double {
        [3, 9].contains(month) ? 1.12 : ([1, 8].contains(month) ? 0.92 : 1.0)
    }

    func weeklyBuyerPool(in kind: DistrictKind) -> Int {
        guard let district = districts.first(where: { $0.kind == kind }) else { return 0 }
        let base = Double(district.population) / 2_800.0 * district.trafficIndex * buyerSeasonIndex(in: month) * customerTrafficIndex
        let index = DistrictKind.allCases.firstIndex(of: kind) ?? 0
        return max(0, Int((base * weeklyMarketShock(seed: turn * 149 + index * 37 + 11)).rounded()))
    }

    /// 季節と週ごとの振れをならした購入検討客数。先の週の見込みと、長期の投資判断に使う。
    func typicalWeeklyBuyers(in kind: DistrictKind) -> Double {
        guard let district = districts.first(where: { $0.kind == kind }) else { return 0 }
        // 0.986はweeklyMarketShockの平均。
        return Double(district.population) / 2_800 * district.trafficIndex * customerTrafficIndex * 0.986
    }

    func weeklySellerPool(in kind: DistrictKind) -> Int {
        guard let district = districts.first(where: { $0.kind == kind }) else { return 0 }
        let activity: Double
        switch kind {
        case .downtown: activity = 0.72
        case .station: activity = 1.05
        case .emerging: activity = 0.82
        case .suburb: activity = 1.18
        case .industrial: activity = 1.15
        case .highway: activity = 1.25
        }
        let base = Double(district.population) / 3_400.0 * district.trafficIndex * activity
        let economy = min(1.45, max(0.70, 1.10 + (1 - economicIndex) * 0.85))
        let index = DistrictKind.allCases.firstIndex(of: kind) ?? 0
        return max(0, Int((base * economy * weeklyMarketShock(seed: turn * 173 + index * 43 + 29)).rounded()))
    }

    func completeTutorial() {
        tutorialStep = .completed
        save()
    }

    // MARK: - ガイド（浜岡ナオ）

    /// いま案内中のレッスン。案内オフ、次の場面を待っている間、全レッスン修了なら nil。
    var currentGuideLesson: GuideLesson? {
        guard guide.mode != .off else { return nil }
        return guide.currentLesson
    }

    var isGuideRunning: Bool { currentGuideLesson != nil }

    /// 選んだモードで案内を最初から始めます。開店など、状態から分かる達成済みの回は飛ばします。
    func beginGuide(mode: GuideMode) {
        lastFinishedGuideLesson = nil
        guide = GuideProgress(mode: mode)
        save()
    }

    /// 設定で案内の量を変えます。終えた回はそのまま引き継ぎます。
    func setGuideMode(_ mode: GuideMode) {
        guard guide.mode != mode else { return }
        var progress = guide
        progress.mode = mode
        if !progress.lessons.contains(where: { $0.id == progress.currentLessonID }) {
            progress.currentLessonID = nil
            progress.speechPage = 0
        }
        guide = progress
        save()
    }

    /// ふきだしを次のページへ。
    func advanceGuide() {
        guard let lesson = currentGuideLesson, guide.speechPage + 1 < lesson.speech.count else { return }
        guide.speechPage += 1
    }

    func rewindGuide() {
        guard guide.speechPage > 0 else { return }
        guide.speechPage -= 1
    }

    /// 画面を見た、入札したなど、ゲームの状態からは分からない達成を伝えます。
    /// 案内中のレッスンだけを進めます。先に操作していても、説明は飛ばしません。
    func recordGuide(_ id: GuideLessonID) {
        guard currentGuideLesson?.id == id else { return }
        completeCurrentGuideLesson()
    }

    /// 現在のレッスンだけを飛ばします。
    func skipCurrentGuideLesson() {
        guard isGuideRunning else { return }
        completeCurrentGuideLesson()
    }

    private func completeCurrentGuideLesson() {
        guard let id = guide.currentLessonID else { return }
        lastFinishedGuideLesson = id
        guide.completedLessons.insert(id)
        guide.currentLessonID = nil
        save()
    }

    func requestGuideStorePanel(_ panel: GuideStorePanel) {
        guideStorePanelRequest = panel
    }

    func returnToMap() {
        mapReturnRequest += 1
    }

    /// 誘導ボタンの行き先が、もう開ける状態か。
    func canPerform(_ action: GuideAction) -> Bool {
        switch action {
        case .openWeeklyReport: lastReport != nil
        case .openProfitLossLesson: hasOperatingMonth
        case .openMarketSurvey, .advanceToOpening: isPreparingToOpen
        case .openStore(let panel):
            switch panel {
            case .store, .auction, .inventory: !stores.isEmpty
            case .sales, .purchases, .team, .finance: hasOpened
            }
        case .openGoals, .startMapTour, .focusRecommendedPlot, .openGrowthStrategy: true
        }
    }

    /// 達成済みのレッスンを畳み、次に案内するレッスンを選びます。
    func refreshGuideProgress() {
        guard guide.mode != .off else { return }
        // 落札車は翌週に届きます。月の損益を待つ間に整備のいる車が来たら、整備を先に案内します。
        if guide.currentLessonID == .monthlyProfit, !hasOperatingMonth,
           nextGuideLessonID != .monthlyProfit {
            guide.currentLessonID = nil
        }
        while let id = guide.currentLessonID ?? nextGuideLessonID {
            if guide.currentLessonID != id {
                guide.currentLessonID = id
                guide.speechPage = 0
            }
            guard isGuideGoalSatisfied(id.lesson.goal) || (id.lesson.endsAtOpening && hasOpened) else { return }
            guide.completedLessons.insert(id)
            guide.currentLessonID = nil
        }
    }

    /// 並び順に、いま出せるものを選びます。場面が来ていない回は後に回します。
    private var nextGuideLessonID: GuideLessonID? {
        let remaining = guide.lessons.filter { !guide.completedLessons.contains($0.id) }
        return remaining.first { lesson in
            guard let trigger = lesson.trigger else { return true }
            return isGuideTriggered(trigger)
        }?.id
    }

    private var hasOpened: Bool { stores.contains(where: \.isOperational) }

    /// 店を開けていた月の損益があるか。開店前の月は費用がほとんど動かないので数えない。
    private var hasOperatingMonth: Bool { monthlyReports.contains { $0.fixedCosts > 0 } }

    private func isGuideTriggered(_ trigger: GuideTrigger) -> Bool {
        switch trigger {
        case .carNeedsService:
            return stores.contains { store in
                store.inventory.contains { car in
                    [WorkshopProjectKind.basicService, .repair].contains {
                        workshopProjectPreview(storeID: store.id, inventoryID: car.id, kind: $0) != nil
                    }
                }
            }
        case .agedStock:
            return stores.contains { hasAgedStock($0) }
        case .idleOwner:
            return guide.idleWeeks >= GameTuning.Guide.ownerWeeksInARow && totalInventory > 0
        case .busyOwner:
            return guide.busyWeeks >= GameTuning.Guide.ownerWeeksInARow || stores.filter(\.isOperational).count > 1
        case .hiredStaff:
            return stores.contains { $0.isOperational && !$0.employees.isEmpty }
        case .steadyProfit:
            let months = monthlyReports.prefix(GameTuning.Guide.profitableMonths)
            return careerStatistics.completedMilestones.contains(.salesFoundation)
                && months.count == GameTuning.Guide.profitableMonths
                && months.allSatisfy { $0.ordinaryProfit > 0 }
        }
    }

    func hasAgedStock(_ store: Store) -> Bool {
        store.inventory.contains {
            $0.count > 0 && !$0.isInWorkshop && !$0.isReserved
                && inventoryAgeWeeks(for: $0) >= GameTuning.Guide.agedStockWeeks
        }
    }

    private func isGuideGoalSatisfied(_ goal: GuideGoal) -> Bool {
        switch goal {
        case .action: false
        case .storeContracted: !stores.isEmpty
        case .bidResolved: !auctionBidResults.isEmpty
        case .openingStockReady: securedCarCount >= GameTuning.Opening.stockTarget
        case .storeOpened: hasOpened
        case .salesStaffHired: stores.contains { $0.employees.contains { $0.assignment == .sales } }
        }
    }

    func mixed(_ input: UInt64) -> UInt64 {
        var value = input &+ 0x9E3779B97F4A7C15
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }

    // 来店先、希望条件、査定、成否の抽選を分離。隣り合う種でも固定の差にならない。
    func marketRoll(seed: Int) -> Double {
        let bits = mixed(UInt64(truncatingIfNeeded: simulationSeed &+ seed))
        return Double(bits >> 11) / 9_007_199_254_740_992
    }

    func recommendedCategories(for kind: DistrictKind) -> [VehicleCategory] {
        guard let district = districts.first(where: { $0.kind == kind }) else { return [.compact] }
        return district.demands.sorted { $0.value > $1.value }.map(\.key)
    }

    func demandScore(for plot: LandPlot) -> Double {
        let d = district(for: plot)
        return d.demands.values.reduce(0, +) / Double(max(1, d.demands.count)) * d.growthRate
    }

    func vehicleDemand(_ category: VehicleCategory, in kind: DistrictKind) -> Double {
        districts.first(where: { $0.kind == kind })?.demands[category] ?? 0.55
    }

    func vehicleSupply(_ category: VehicleCategory, in kind: DistrictKind) -> Double {
        districts.first(where: { $0.kind == kind })?.supplies[category] ?? 0.42
    }

    func recommendedSupplyCategories(for kind: DistrictKind) -> [VehicleCategory] {
        guard let district = districts.first(where: { $0.kind == kind }) else { return [.compact] }
        return district.supplies.sorted { $0.value > $1.value }.map(\.key)
    }

    func deterministicVariation(seed: Int) -> Double {
        let value = abs((seed &* 1_103_515_245 &+ 12_345) % 100)
        return 0.88 + Double(value) / 420.0
    }

    func transactionRoll(seed: Int) -> Double {
        let value = abs((seed &* 1_664_525 &+ 1_013_904_223) % 10_000)
        return Double(value) / 10_000.0
    }

    func recordCityEvent(_ event: CityEvent) {
        cityEvents.insert(event, at: 0)
        if cityEvents.count > 24 { cityEvents.removeLast(cityEvents.count - 24) }
    }

    struct ModelPoolKey: Hashable {
        let category: VehicleCategory
        let origin: VehicleOrigin?
    }
    struct ModelPool {
        let weighted: [(model: VehicleCatalogEntry, weight: Double)]
        let total: Double
    }
    var poolWeek: (turn: Int, gas: Double)?
    var modelPools: [ModelPoolKey: ModelPool] = [:]

    func save() {
        refreshGuideProgress()
        guard persistenceEnabled, !isAdvancingWeek else { return }
        let snapshot = SaveData(mapID: CityMapDefinition.suihama.id, year: year, month: month, weekOfMonth: weekOfMonth, turn: turn, cash: cash, cashAtLastClose: cashAtLastClose, debt: debt, companyValue: companyValue, districts: districts, plots: plots, stores: stores, competitors: competitors, reports: reports, monthCloses: monthlyReports.map(MonthClose.init), purchaseCases: purchaseCases, customerCustomizationOrders: customerCustomizationOrders, buyerLeads: buyerLeads, cityEvents: cityEvents, auctionListings: auctionListings, bidReservations: bidReservations, auctionBidResults: auctionBidResults, networkAuctionListings: networkAuctionListings, networkAuctionBidReservations: networkAuctionBidReservations, networkAuctionBidResults: networkAuctionBidResults, procurementInstructions: procurementInstructions, competitorAuctionPurchases: competitorAuctionPurchases, inboundShipments: inboundShipments, auctionConsignments: auctionConsignments, pendingCustomerClaims: pendingCustomerClaims, finance: finance, unlockedFeatures: unlockedFeatures, regionalOperations: regionalOperations, intercityShipments: intercityShipments, nationalBrandStrength: nationalBrandStrength, gasolinePrice: gasolinePrice, nikkeiAverage: nikkeiAverage, classicMarketIndex: classicMarketIndex, marketDemandIndex: marketDemandIndex, economicState: economicState, economicHistory: economicHistory, scheduledEconomicEvents: scheduledEconomicEvents, activeEconomicEvents: activeEconomicEvents, careerStatistics: careerStatistics, priceWarChallenges: priceWarChallenges, tutorialStep: tutorialStep, tutorialPlotID: tutorialPlotID, financialDistressWeeks: financialDistressWeeks, measures: measures, proposals: proposals, companyExpertise: companyExpertise, corporateOpportunities: corporateOpportunities, segmentMarkets: segmentMarkets, segmentTrends: segmentTrends, marketSignals: marketSignals, newspaperIssues: newspaperIssues, pendingVehicleTransactions: pendingVehicleTransactions, simulationSeed: simulationSeed, openSegmentWeek: openSegmentWeek, guide: guide, ownerWorkEffortUsed: ownerWorkEffortUsed)
        pendingSave = snapshot
        if !hasSaveData { hasSaveData = true }
        Self.enqueueSave(snapshot)
    }

    private func prepareDemoCompany() {
        startNewGame()
        guard let plot = foundingCandidatePlots.first(where: { $0.district == .suburb }) ?? recommendedFoundingPlot else { return }
        selectFoundingPlot(plot.id)
        _ = buildStore(
            on: plot,
            type: .standard,
            mode: .lease,
            marketPolicy: StoreMarketPolicy(targetPurpose: .family),
            facilities: [.kidsSpace],
            loanAmount: StoreFacility.kidsSpace.installationCost
        )
        openFoundingStoreAtOnce()
        if let store = stores.first {
            for category in recommendedCategories(for: plot.district).prefix(2) {
                _ = buyInventory(category: category, count: 2, storeID: store.id)
            }
        }
        completeTutorial()
    }

#if DEBUG
    /// 店員のそろった店、店長だけの店、誰もいない店を並べ、欠員と長期在庫も用意した3店舗。
    private func prepareManagerDemo() {
        cash = 14_400
        for kind in [DistrictKind.highway, .station] {
            guard let plot = plots.first(where: { $0.district == kind && isAvailable($0.occupant) && $0.development == nil }) else { continue }
            _ = buildStore(on: plot, type: .small, mode: .lease, loanAmount: 20_000)
        }
        for index in stores.indices {
            stores[index].openingMonthsRemaining = nil
            if let kind = plot(id: stores[index].plotID)?.district, stores[index].inventory.isEmpty {
                _ = buyInventory(category: recommendedCategories(for: kind)[0], count: 7, storeID: stores[index].id)
            }
            for unit in stores[index].inventory.indices {
                stores[index].inventory[unit].acquiredTurn = [-14, -6, -13, -5][unit % 4]
            }
        }
        guard stores.count > 1 else { return }
        for role in [EmployeeAssignment.sales, .procurement] {
            if let person = recruit(for: role, storeID: stores[0].id), hireEmployee(person.id, for: stores[0].id) {
                _ = assignEmployee(person.id, at: stores[0].id, to: role)
            }
        }
        for store in stores.prefix(2) {
            guard let person = employeeCandidates(for: store.id).max(by: { $0.managementSkill < $1.managementSkill }) else { continue }
            _ = appointManager(person.id, at: store.id)
            delegateOperations(at: store.id)
        }
        setStaffingPlan(1, for: .service, at: stores[0].id)
    }

    /// 開店から数年たち、車検の時期を迎える固定客が大勢いる店。整備担当と整備工場はまだない。
    private func prepareCustomerDemo() {
        guard !stores.isEmpty else { return }
        cash = 6_000
        let models = VehicleCatalog.available(through: turn).filter { !$0.isRareClassic }
        stores[0].customers = (0..<110).map { index in
            let model = models[index * 37 % models.count]
            return ServiceCustomer(
                modelID: model.id, category: model.category, modelYear: year - 6, mileage: 52_000, quality: 0.82,
                soldTurn: turn - 40 - index, inspectionTurn: turn + 1 + index * 7 % 95, inspections: index % 3
            )
        }
        save()
    }

    /// 口コミと販売実績と設備がそろい、あと1件の改造で技術が認定に届くアウトドアの店。
    private func prepareSpecialtyDemo() {
        guard !stores.isEmpty else { return }
        cash = 8_000
        focusStore(stores[0].id, on: .outdoor)
        applyPendingMarketPolicies()
        stores[0].marketRepositioningWeeks = 0
        stores[0].facilities.insert(.customWorkshop)
        if var technician = technicianOutlook {
            technician.assignment = .service
            stores[0].employees.append(technician)
        }
        _ = buyInventory(category: .suv, count: 2, storeID: stores[0].id)
        for index in stores[0].inventory.indices where stores[0].inventory[index].category == .suv {
            stores[0].inventory[index].productState = .outdoor
            stores[0].inventory[index].productGrade = .low
        }
        stores[0].expertise.add(project: .outdoorConversion, points: 18)
        stores[0].completedProjects[.outdoorConversion] = 9
        stores[0].lifetimeProductSales[.outdoor] = 7
        if let district = plot(id: stores[0].plotID)?.district {
            let key = MarketSegmentKey(district: district, category: .suv, purpose: .outdoor, productKind: .outdoor)
            stores[0].segmentRecords[key] = [SegmentWeekRecord(turn: turn, playerSales: 7)]
        }
        for _ in 0..<12 {
            recordCustomerReview(CustomerReview(
                customerID: UUID(), createdTurn: turn, channel: .buyer, salesPriceScore: 88, vehicleScore: 90,
                serviceScore: 88, overallScore: 88, comment: "遠出の相談に乗ってもらえました。"
            ), storeIndex: 0)
        }
        stores[0].advertising = 300
        generateWeeklyCustomerLeads()
        save()
    }
#endif

    func nicheCategories(for kind: MarketProductKind) -> [VehicleCategory] {
        switch kind {
        case .repaired:
            return VehicleCategory.allCases
        case .workCargo:
            return [.minivan, .pickup]
        case .outdoor:
            return [.suv, .pickup, .minivan]
        case .camper:
            return [.minivan]
        case .refurbished:
            return [.sedan]
        case .collector:
            return Array(Set(VehicleCatalog.rareClassics.map(\.category))).sorted { $0.rawValue < $1.rawValue }
        case .sportTuned:
            return [.sports]
        case .welfare:
            return [.kei, .compact, .minivan]
        case .mobileSales, .kitchenCar:
            return [.minivan, .pickup]
        case .standard:
            return VehicleCategory.allCases
        }
    }

    func baseNicheDemandShare(for kind: MarketProductKind, in district: DistrictKind) -> Double {
        switch kind {
        case .repaired:
            return 0.07
        case .workCargo:
            return [.industrial, .highway].contains(district) ? 0.055 : 0.035
        case .outdoor:
            return [.suburb, .highway].contains(district) ? 0.045 : 0.025
        case .camper:
            return [.suburb, .highway].contains(district) ? 0.025 : 0.015
        case .refurbished:
            return [.downtown, .emerging].contains(district) ? 0.015 : 0.006
        case .collector:
            return [.downtown, .emerging].contains(district) ? 0.008 : 0.003
        case .sportTuned:
            return [.downtown, .emerging, .highway].contains(district) ? 0.018 : 0.010
        case .welfare:
            return [.suburb, .station].contains(district) ? 0.020 : 0.012
        case .mobileSales:
            let base = [.downtown, .station, .industrial, .highway].contains(district) ? 0.014 : 0.008
            return base * min(1.25, max(0.60, 0.35 + economicIndex * 0.65))
        case .kitchenCar:
            let base = [.downtown, .station, .industrial, .highway].contains(district) ? 0.014 : 0.008
            let downturnEntrepreneurship = economicIndex < 0.95 ? 1.35 : economicIndex > 1.10 ? 1.08 : 1.0
            return base * downturnEntrepreneurship
        case .standard:
            return 0
        }
    }

    func categoryDemandWeight(_ category: VehicleCategory, among categories: [VehicleCategory], in district: DistrictKind) -> Double {
        let weights = categories.map { max(0.08, vehicleDemand($0, in: district)) }
        let total = weights.reduce(0, +)
        guard let index = categories.firstIndex(of: category), total > 0 else { return 0 }
        return weights[index] / total
    }

    static func makeDistricts() -> [District] {
        [
            District(kind: .downtown, population: 92_000, incomeIndex: 1.42, trafficIndex: 1.35, growthRate: 1.01, competition: 1.35, demands: [.compact: 1.38, .sedan: 1.52, .sports: 1.25, .suv: 1.18, .minivan: 0.88, .pickup: 0.62, .kei: 0.72], supplies: [.compact: 1.28, .sedan: 0.92, .sports: 0.85, .suv: 0.75, .minivan: 0.74, .pickup: 0.44, .kei: 0.55]),
            District(kind: .station, population: 76_000, incomeIndex: 1.03, trafficIndex: 1.42, growthRate: 1.015, competition: 1.28, demands: [.compact: 1.55, .kei: 1.25, .minivan: 1.08, .sedan: 1.02, .suv: 0.84, .sports: 0.65, .pickup: 0.52], supplies: [.compact: 1.55, .kei: 1.30, .minivan: 0.90, .sedan: 0.82, .suv: 0.72, .sports: 0.55, .pickup: 0.48]),
            District(kind: .emerging, population: 58_000, incomeIndex: 1.16, trafficIndex: 1.02, growthRate: 1.065, competition: 0.72, demands: [.compact: 1.34, .suv: 1.52, .minivan: 1.45, .sports: 1.10, .sedan: 1.04, .pickup: 0.88, .kei: 0.82], supplies: [.compact: 1.28, .suv: 1.12, .minivan: 1.05, .sedan: 0.80, .sports: 0.75, .pickup: 0.60, .kei: 0.72]),
            District(kind: .suburb, population: 88_000, incomeIndex: 1.08, trafficIndex: 1.18, growthRate: 1.02, competition: 1.02, demands: [.compact: 1.42, .minivan: 1.48, .kei: 1.30, .suv: 1.26, .sedan: 0.96, .sports: 0.90, .pickup: 0.82], supplies: [.compact: 1.40, .minivan: 1.45, .kei: 1.35, .suv: 1.15, .sedan: 0.86, .sports: 0.80, .pickup: 0.65]),
            District(kind: .industrial, population: 43_000, incomeIndex: 0.82, trafficIndex: 0.88, growthRate: 0.99, competition: 0.58, demands: [.compact: 1.30, .pickup: 1.55, .minivan: 1.42, .kei: 1.15, .sedan: 0.72, .suv: 0.66, .sports: 0.55], supplies: [.compact: 1.36, .pickup: 1.48, .minivan: 1.42, .kei: 0.92, .suv: 0.80, .sedan: 0.70, .sports: 0.45]),
            District(kind: .highway, population: 66_000, incomeIndex: 0.91, trafficIndex: 1.48, growthRate: 1.012, competition: 0.93, demands: [.compact: 1.36, .kei: 1.42, .sports: 1.35, .pickup: 1.34, .suv: 1.12, .minivan: 1.08, .sedan: 0.82], supplies: [.compact: 1.34, .pickup: 1.35, .minivan: 1.22, .suv: 1.18, .kei: 1.05, .sports: 1.0, .sedan: 0.72])
        ]
    }

    static func makePlots(map: GridCityMap = CityMapDefinition.suihama) -> [LandPlot] {
        var result: [LandPlot] = []
        var localCounts: [DistrictKind: Int] = [:]
        let objectByParcelID = Dictionary(
            map.objects.map { ($0.parcelID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let orderedParcels = map.parcels.sorted {
            ($0.legacyPlotID ?? .max) < ($1.legacyPlotID ?? .max)
        }
        for parcel in orderedParcels {
            guard let id = parcel.legacyPlotID else { continue }
            let local = localCounts[parcel.district, default: 0] + 1
            localCounts[parcel.district] = local
            let development: DevelopmentProject?
            if parcel.district == .emerging && local == 6 {
                development = DevelopmentProject(title: "ひかりニュータウン第2期", monthsRemaining: 5, populationBoost: 5_200, trafficBoost: 0.10)
            } else if parcel.district == .industrial && local == 12 {
                development = DevelopmentProject(title: "臨海物流パーク", monthsRemaining: 8, populationBoost: 1_800, trafficBoost: 0.13)
            } else {
                development = nil
            }
            let price = parcel.price ?? 0
            result.append(LandPlot(
                id: id,
                district: parcel.district,
                localNumber: local,
                area: parcel.areaSquareMeters,
                visibility: 0.78 + Double((id * 11) % 35) / 100,
                access: 0.80 + Double((id * 7) % 31) / 100,
                traffic: 0.82 + Double((id * 13) % 38) / 100,
                exactPrice: Double(price),
                exactMonthlyRent: Double(max(18, price / 210)),
                growth: 0.98 + Double((id * 5) % 11) / 100,
                occupant: .available,
                isForLease: parcel.isPurchasable,
                isForSale: parcel.isPurchasable,
                structure: initialStructure(
                    for: objectByParcelID[parcel.id],
                    in: parcel.district
                ),
                currentUse: initialParcelUse(for: objectByParcelID[parcel.id]),
                development: development
            ))
        }
        return result
    }

    private static func initialStructure(
        for object: GridPlacedObject?,
        in district: DistrictKind
    ) -> ParcelStructure {
        guard let object, object.kind == .building else { return .vacant }
        let definition = CityAssetCatalog.definition(for: object.assetID)
        switch definition.category {
        case .generalResidential:
            return object.assetID == .residentialApartment ? .apartment : .home
        case .luxuryResidential:
            return .villa
        case .commercial:
            return district == .highway ? .roadside : .commercial
        case .industrial:
            return [.industrialFactory, .industrialTankWorks, .industrialSmokestack]
                .contains(object.assetID) ? .factory : .warehouse
        case .downtown:
            if object.assetID == .downtownOffice { return .office }
            if object.assetID == .downtownApartment { return .apartment }
            return .commercial
        case .highway:
            return object.assetID == .highwayLogistics ? .warehouse : .roadside
        case .parking:
            return .vacant
        case .playerFacility:
            return .commercial
        }
    }

    private static func initialParcelUse(for object: GridPlacedObject?) -> CityParcelUseState {
        guard let object else { return .vacant }
        switch object.kind {
        case .building:
            return .ambientBuilding(assetID: object.assetID)
        case .parking:
            return .surfaceParking
        }
    }

}
