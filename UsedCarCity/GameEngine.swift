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
    case weeklyReport
    case monthlyPL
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
    @Published var cash = 6_500
    @Published var debt = 3_000
    @Published var companyValue = 3_500
    @Published var hasSaveData = false
    @Published var districts: [District] = []
    @Published var plots: [LandPlot] = []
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
    /// ガイドから店舗画面の特定タブへ誘導するためのリクエスト。
    @Published var guideStorePanelRequest: GuideStorePanel?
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
    private var weeklyPresentationQueue: [WeeklyPresentationStage] = []
    private let persistenceEnabled: Bool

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

    private struct RegionalMonthResult {
        var sales = 0
        var revenue = 0
        var costOfSales = 0
        var fixedCosts = 0
        var advertising = 0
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

    struct UsedVehicleProfile {
        let modelYear: Int
        let mileage: Int
        let quality: Double
    }

    /// 車検を通さず買い替えると決めた客。同じ週の処理の中で、翌週の来店に変わる。
    var replacementCustomers: [UUID: [ServiceCustomer]] = [:]
    private static let saveKey = "UsedCarCity.save.v62"
    // All instances use the same slot. Serialise writes and deletion. Cancel
    // superseded jobs that have not started. A running job completes first.
    private static let saveQueue = DispatchQueue(label: "UsedCarCity.save", qos: .utility)
    private static var queuedSave: (item: DispatchWorkItem, isDeletion: Bool)?
    private static var saveRevision = 0
    private var isAdvancingWeek = false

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
        if CommandLine.arguments.contains("-demo-tutorial-purchase"), !hasStarted {
            startNewGame()
            if let plot = foundingCandidatePlots.first(where: { $0.district == .suburb }) ?? recommendedFoundingPlot {
                selectFoundingPlot(plot.id)
                _ = buildStore(
                    on: plot,
                    type: .standard,
                    mode: .lease,
                    marketPolicy: StoreMarketPolicy(targetPurpose: .family),
                    facilities: [.kidsSpace],
                    loanAmount: StoreFacility.kidsSpace.installationCost
                )
            }
        } else if CommandLine.arguments.contains("-demo-tutorial"), !hasStarted {
            startNewGame()
        } else if (CommandLine.arguments.contains("-demo-map") || CommandLine.arguments.contains("-demo-map-zoom") || CommandLine.arguments.contains("-demo-store") || CommandLine.arguments.contains("-demo-team") || CommandLine.arguments.contains("-demo-finance") || CommandLine.arguments.contains("-demo-proposal") || CommandLine.arguments.contains("-demo-catalog") || CommandLine.arguments.contains("-demo-auction") || CommandLine.arguments.contains("-demo-workshop") || CommandLine.arguments.contains("-demo-hq") || CommandLine.arguments.contains("-demo-goals") || CommandLine.arguments.contains("-demo-ending") || CommandLine.arguments.contains("-demo-competition") || CommandLine.arguments.contains("-demo-construction") || CommandLine.arguments.contains("-demo-national") || CommandLine.arguments.contains("-demo-managers") || CommandLine.arguments.contains("-demo-specialty") || CommandLine.arguments.contains("-demo-customers")) && !hasStarted {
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
    func canSelectFoundingInventory(storeID: UUID) -> Bool {
        turn == 0
            && tutorialStep == .purchaseInventory
            && stores.count == 1
            && stores.first?.id == storeID
            && totalInventory == 0
    }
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
    var availableVehicleCatalog: [VehicleCatalogEntry] {
        VehicleCatalog.available(through: turn).sorted {
            if $0.launchTurn != $1.launchTurn { return $0.launchTurn > $1.launchTurn }
            return $0.fullName < $1.fullName
        }
    }
    func availableOrigins(for category: VehicleCategory) -> Set<VehicleOrigin> {
        VehicleCatalog.availableOrigins(for: category, through: turn)
    }

    func hasAvailableVehicle(category: VehicleCategory, origin: VehicleOrigin?) -> Bool {
        !VehicleCatalog.available(category: category, origin: origin, through: turn).isEmpty
    }
    var recentNewVehicleReleases: [VehicleCatalogEntry] {
        VehicleCatalog.releasedNewCars(through: turn)
            .filter { $0.launchTurn > max(0, turn - 16) }
            .sorted { $0.launchTurn > $1.launchTurn }
    }
    var newCarsAwaitingUsedMarket: [VehicleCatalogEntry] {
        VehicleCatalog.releasedNewCars(through: turn)
            .filter { $0.usedMarketTurn > turn && !$0.isRareClassic }
            .sorted { $0.usedMarketTurn < $1.usedMarketTurn }
    }
    var nextNewVehicleRelease: VehicleCatalogEntry? {
        VehicleCatalog.all.filter { $0.launchTurn > turn }.min { $0.launchTurn < $1.launchTurn }
    }
    var currentDistrictsByKind: [DistrictKind: District] { Dictionary(uniqueKeysWithValues: districts.map { ($0.kind, $0) }) }
    var nationalCities: [NationalCity] { Self.makeNationalCities() }
    /// 創業（1店舗目の開店）がまだ終わっていない状態。
    var isFoundingPhase: Bool { stores.isEmpty }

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

    // Score each available lot once. All lots in a district share the same
    // supply factor. Retain district and plot order to break ties as before.
    var foundingSelection: (candidates: [LandPlot], recommended: LandPlot?) {
        let available = plots.filter { isAvailable($0.occupant) && $0.development == nil }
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
        cash = 6_500
        debt = 3_000
        companyValue = 3_500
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
        year = 2026; month = 1; weekOfMonth = 1; turn = 0; cash = 6_500; debt = 3_000; companyValue = 3_500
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
        careerStatistics = CareerStatistics(); priceWarChallenges = []; financialDistressWeeks = 0; finance = FinanceSnapshot(); lastReport = nil; lastMonthlyReport = nil; weeklyPresentationStage = nil; weeklyPresentationQueue = []; gameOver = false; tutorialStep = nil; tutorialPlotID = nil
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
        includesMonthlyPL: Bool
    ) {
        var stages: [WeeklyPresentationStage] = []
        if newspaperIssues.first?.isBreaking == true {
            stages.append(.newspaper)
        }
        if includesWeeklyReport { stages.append(.weeklyReport) }
        if includesMonthlyPL { stages.append(.monthlyPL) }
        // 新しい週の市況は、自動週次レポート設定に関係なく必ず知らせる。
        if newspaperIssues.first?.isBreaking != true {
            stages.append(.newspaper)
        }
        weeklyPresentationStage = stages.first
        weeklyPresentationQueue = Array(stages.dropFirst())
    }

    private func apply(_ saved: SaveData) {
        year = saved.year
        month = saved.month
        weekOfMonth = saved.weekOfMonth
        turn = saved.turn
        cash = saved.cash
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
              let plot = plot(id: plotID), isAvailable(plot.occupant), plot.development == nil else { return }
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

    func weeklyBuyerPool(in kind: DistrictKind) -> Int {
        guard let district = districts.first(where: { $0.kind == kind }) else { return 0 }
        let season = [3, 9].contains(month) ? 1.12 : ([1, 8].contains(month) ? 0.92 : 1.0)
        let base = Double(district.population) / 2_800.0 * district.trafficIndex * season * customerTrafficIndex
        let index = DistrictKind.allCases.firstIndex(of: kind) ?? 0
        return max(0, Int((base * weeklyMarketShock(seed: turn * 149 + index * 37 + 11)).rounded()))
    }

    /// 季節と週ごとの振れをならした購入検討客数。長期の投資判断に使う。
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

    // 比較だけで終える客もいる。競合がいない地区でも全員が来店するわけではない。
    let deferredVisitWeight = 0.35

    /// 商圏の計算上の来客のうち、実際に来店する割合。希望の車がない客や口コミを見てやめる客がいる。
    /// バランス検証の1年目の記録では、在庫10台前後の店で0.41〜0.67（地区ごとの平均）だった。
    let visitRealization = 0.5

    func completeTutorial() {
        tutorialStep = .completed
        save()
    }

    // MARK: - ガイド（浜岡ナオ）

    /// いま案内中のレッスン。案内オフ、または全レッスン修了なら nil。
    var currentGuideLesson: GuideLesson? {
        guard guide.mode != .off else { return nil }
        return guide.currentLesson
    }

    var isGuideRunning: Bool { currentGuideLesson != nil }

    /// 開始時の確認で選んだモードで案内を始めます。
    func beginGuide(mode: GuideMode) {
        var progress = GuideProgress(mode: mode)
        progress.hasChosenMode = true
        progress.currentLessonID = GuideCurriculum.lessons(for: mode).first?.id
        progress.speechPage = 0
        guide = progress
        refreshGuideProgress()
        save()
    }

    /// 途中から案内を呼び戻します。達成済みのレッスンは自動で読み飛ばします。
    func restartGuide(mode: GuideMode = .full) {
        beginGuide(mode: mode)
    }

    /// 指定した章の先頭から読み直します。
    func replayGuideChapter(_ chapter: GuideChapter) {
        guard guide.mode != .off else { return }
        guard let first = guide.lessons.first(where: { $0.chapter == chapter }) else { return }
        guide.completedLessons.remove(first.id)
        guide.currentLessonID = first.id
        guide.speechPage = 0
        save()
    }

    /// ふきだしを次のページへ。最終ページなら「確認済み」として次のレッスンへ進みます。
    func advanceGuide() {
        guard let lesson = currentGuideLesson else { return }
        if guide.speechPage + 1 < lesson.speech.count {
            guide.speechPage += 1
            return
        }
        acknowledgeGuide(lesson.id)
    }

    func rewindGuide() {
        guard guide.speechPage > 0 else { return }
        guide.speechPage -= 1
    }

    /// レッスンの達成条件が「確認」のものを満たしたことを記録します。
    /// 画面を開いた・商談したなど、状態から判定できない達成に使います。
    func acknowledgeGuide(_ id: GuideLessonID) {
        guard guide.mode != .off else { return }
        guard !guide.acknowledgedLessons.contains(id) else {
            refreshGuideProgress()
            return
        }
        guide.acknowledgedLessons.insert(id)
        refreshGuideProgress()
        save()
    }

    /// 現在のレッスンだけを飛ばします。
    func skipCurrentGuideLesson() {
        guard let lesson = currentGuideLesson else { return }
        guide.completedLessons.insert(lesson.id)
        guide.currentLessonID = guide.nextLessonID(after: lesson.id)
        guide.speechPage = 0
        save()
    }

    /// 案内そのものを終了します（設定からいつでも再開できます）。
    func stopGuide() {
        guide.currentLessonID = nil
        guide.speechPage = 0
        save()
    }

    func requestGuideStorePanel(_ panel: GuideStorePanel) {
        guideStorePanelRequest = panel
    }

    /// 達成済みのレッスンを畳んで、案内位置を最新へ揃えます。
    func refreshGuideProgress() {
        guard guide.mode != .off else { return }
        var safety = 0
        while let id = guide.currentLessonID, safety < GuideLessonID.allCases.count + 2 {
            safety += 1
            guard isGuideGoalSatisfied(id.lesson) else { break }
            guide.completedLessons.insert(id)
            let next = guide.nextLessonID(after: id)
            guide.currentLessonID = next
            guide.speechPage = 0
        }
    }

    private func isGuideGoalSatisfied(_ lesson: GuideLesson) -> Bool {
        switch lesson.goal {
        case .acknowledge:
            return guide.acknowledgedLessons.contains(lesson.id)
        case .plotSelected:
            return tutorialPlotID != nil || !stores.isEmpty
        case .storeOpened:
            return !stores.isEmpty
        case .inventoryStocked:
            return totalInventory > 0
        case .weekAdvanced:
            return turn >= 1
        case .staffAssigned:
            return stores.contains { store in
                store.employees.contains { $0.assignment != .unassigned }
            }
        case .automationEnabled:
            return stores.contains {
                $0.salesControlMode == .employee || $0.procurementControlMode == .employee
                    || $0.researchControlMode == .employee || $0.serviceControlMode == .employee
            }
        }
    }

    @discardableResult
    func submitCorporateBid(opportunityID: UUID, storeID: UUID, unitPrice: Int) -> Bool {
        guard unitPrice > 0,
              let opportunityIndex = corporateOpportunities.firstIndex(where: { $0.id == opportunityID && !$0.resolved && $0.dueTurn > turn }),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID && $0.isOperational }),
              stores[storeIndex].facilities.contains(.corporateDesk) else { return false }
        let opportunity = corporateOpportunities[opportunityIndex]
        let isInitialBid = opportunity.playerStoreID == nil
        if isInitialBid {
            let remaining = opportunity.kind == .fleetDisposal
                ? remainingWeeklyProcurementOpportunities(storeID: storeID)
                : remainingWeeklySalesOpportunities(storeID: storeID)
            guard remaining > 0 else { return false }
        }
        releaseCorporateReservation(opportunityID: opportunityID)
        if opportunity.kind == .fleetDisposal {
            guard stores[storeIndex].inventoryCount + incomingCount(for: storeID) + opportunity.count <= stores[storeIndex].type.capacity,
                  cash >= unitPrice * opportunity.count else { return false }
            corporateOpportunities[opportunityIndex].reservedInventoryIDs = []
        } else {
            let eligible = stores[storeIndex].inventory.filter {
                $0.category == opportunity.category && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved
            }
            var remaining = opportunity.count
            var reserved: [UUID] = []
            for batch in eligible where remaining > 0 {
                reserved.append(batch.id)
                remaining -= batch.count
            }
            guard remaining <= 0 else { return false }
            for batchIndex in stores[storeIndex].inventory.indices where reserved.contains(stores[storeIndex].inventory[batchIndex].id) {
                stores[storeIndex].inventory[batchIndex].corporateReservationID = opportunityID
            }
            corporateOpportunities[opportunityIndex].reservedInventoryIDs = reserved
        }
        if isInitialBid, !consumeOwnerWorkEffort(4) {
            releaseCorporateReservation(opportunityID: opportunityID)
            return false
        }
        corporateOpportunities[opportunityIndex].playerStoreID = storeID
        corporateOpportunities[opportunityIndex].playerUnitPrice = unitPrice
        if isInitialBid {
            if opportunity.kind == .fleetDisposal {
                stores[storeIndex].pendingPurchaseNegotiations += 1
            } else {
                stores[storeIndex].pendingManualNegotiations += 1
            }
        }
        save()
        return true
    }

    func withdrawCorporateBid(opportunityID: UUID) {
        releaseCorporateReservation(opportunityID: opportunityID)
        if let index = corporateOpportunities.firstIndex(where: { $0.id == opportunityID && !$0.resolved }) {
            corporateOpportunities[index].playerStoreID = nil
            corporateOpportunities[index].playerUnitPrice = nil
            corporateOpportunities[index].reservedInventoryIDs = []
        }
        save()
    }

    private func releaseCorporateReservation(opportunityID: UUID) {
        for storeIndex in stores.indices {
            for batchIndex in stores[storeIndex].inventory.indices where stores[storeIndex].inventory[batchIndex].corporateReservationID == opportunityID {
                stores[storeIndex].inventory[batchIndex].corporateReservationID = nil
            }
        }
    }

    func corporateDisposalExpectedGrossProfit(
        for opportunity: CorporateOpportunity,
        unitPrice: Int,
        storeID: UUID
    ) -> Int? {
        guard opportunity.kind == .fleetDisposal,
              let modelID = opportunity.modelID,
              let modelYear = opportunity.modelYear,
              let mileage = opportunity.mileage,
              let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let retail = vehicleRetailValue(
            modelID: modelID,
            category: opportunity.category,
            modelYear: modelYear,
            mileage: mileage,
            quality: opportunity.quality,
            in: plot.district
        )
        return retail - unitPrice
    }

    private func generateCorporateOpportunities() {
        corporateOpportunities.removeAll { $0.resolved && $0.dueTurn < turn - 3 }
        guard !corporateOpportunities.contains(where: { !$0.resolved && $0.createdTurn == turn }) else { return }
        let categories: [VehicleCategory] = [.pickup, .minivan, .kei, .compact, .sedan, .suv]
        for index in 0..<2 {
            let category = categories[(turn * 3 + index * 2) % categories.count]
            let kind: CorporateOpportunityKind = index == 0 ? .fleetDisposal : .fleetPurchase
            let count = 3 + abs((turn + index * 3) % 5)
            let district = DistrictKind.allCases[(turn + index * 2) % DistrictKind.allCases.count]
            let model = kind == .fleetDisposal
                ? vehicleModel(for: category, origin: .domestic, seed: turn * 307 + index * 41)
                : nil
            let profile = model.map {
                usedVehicleProfile(for: $0, seed: turn * 313 + index * 43, maximumAge: 8)
            }
            let unitPrice: Int
            if let model, let profile {
                let retail = DistrictKind.allCases.map {
                    vehicleRetailValue(
                        modelID: model.id,
                        category: category,
                        modelYear: profile.modelYear,
                        mileage: profile.mileage,
                        quality: profile.quality,
                        in: $0
                    )
                }.min() ?? category.purchaseCost * 13 / 10
                // 法人放出は複数台をまとめて確保できる代わりに単価利益は薄い。
                // 基準価格では店頭販売価格に対して5〜10%の粗利を残す。
                let margin = 0.05 + transactionRoll(
                    seed: turn * 347 + index * 59 + categoryIndex(category) * 17
                ) * 0.05
                unitPrice = max(
                    10,
                    retail - Int((Double(retail) * margin).rounded())
                )
            } else {
                unitPrice = Int(Double(category.purchaseCost) * 1.34)
            }
            corporateOpportunities.append(CorporateOpportunity(
                id: UUID(), kind: kind,
                district: district,
                category: category,
                purpose: kind == .fleetPurchase ? (category == .pickup ? .work : .corporate) : .general,
                count: count, unitPrice: unitPrice,
                quality: profile?.quality ?? (kind == .fleetDisposal ? 0.68 : 0.78),
                modelID: model?.id,
                modelYear: profile?.modelYear,
                mileage: profile?.mileage,
                createdTurn: turn, dueTurn: turn + 1,
                playerStoreID: nil, playerUnitPrice: nil, reservedInventoryIDs: [],
                resolved: false, winnerName: nil
            ))
        }
    }

    private func resolveCorporateOpportunities(at resolvingTurn: Int, notes: inout [String]) {
        let dueIDs = corporateOpportunities.filter { !$0.resolved && $0.dueTurn <= resolvingTurn }.map(\.id)
        for opportunityID in dueIDs {
            guard let opportunityIndex = corporateOpportunities.firstIndex(where: { $0.id == opportunityID }) else { continue }
            let opportunity = corporateOpportunities[opportunityIndex]
            let playerScore: Double = {
                guard let storeID = opportunity.playerStoreID,
                      let bid = opportunity.playerUnitPrice,
                      let store = stores.first(where: { $0.id == storeID }) else { return -1 }
                if opportunity.kind == .fleetDisposal {
                    guard cash >= bid * opportunity.count,
                          store.inventoryCount + opportunity.count <= store.type.capacity else { return -1 }
                } else {
                    let reservedCount = store.inventory.filter { $0.corporateReservationID == opportunity.id && $0.category == opportunity.category }.reduce(0) { $0 + $1.count }
                    guard reservedCount >= opportunity.count else { return -1 }
                }
                let ability = opportunity.kind == .fleetDisposal
                    ? (store.employees.filter { $0.assignment == .procurement }.map(\.procurementSkill).max() ?? 50)
                    : (store.employees.filter { $0.assignment == .sales }.map(\.salesSkill).max() ?? 50)
                let priceScore = opportunity.kind == .fleetDisposal
                    ? Double(bid) / Double(max(1, opportunity.unitPrice))
                    : Double(opportunity.unitPrice) / Double(max(1, bid))
                let expertise = min(
                    1,
                    (effectiveCategoryExpertise(for: store, category: opportunity.category) * 0.6
                        + effectiveSourceExpertise(for: store, source: .corporateLot) * 0.4) / 100
                )
                let capacity = opportunity.kind == .fleetDisposal
                    ? Double(max(0, store.type.capacity - store.inventoryCount)) / Double(max(1, opportunity.count))
                    : Double(store.inventory.filter { $0.category == opportunity.category && $0.isReserved }.reduce(0) { $0 + $1.count }) / Double(max(1, opportunity.count))
                let serviceReadiness: Double
                if opportunity.kind == .fleetDisposal {
                    serviceReadiness = store.workshopBays > 0 && store.weeklyWorkshopLabor > 0
                        ? min(1, Double(store.workshopBays * store.weeklyWorkshopLabor) / Double(max(1, opportunity.count * 2)))
                        : 0
                } else {
                    serviceReadiness = 1
                }
                return priceScore * 0.50 + Double(ability) / 100 * 0.20 + expertise * 0.12
                    + min(1, capacity) * 0.08 + serviceReadiness * 0.10
            }()

            let rivalCandidates = competitors.indices.compactMap { competitorIndex -> (Int, Int, Double)? in
                let competitor = competitors[competitorIndex]
                if opportunity.kind == .fleetDisposal {
                    guard let branchIndex = competitor.branches.indices.first(where: {
                        competitor.branches[$0].inventoryCount + opportunity.count <= competitor.branches[$0].capacity
                    }), competitor.cash >= opportunity.unitPrice * opportunity.count else { return nil }
                    let branch = competitor.branches[branchIndex]
                    let bayReadiness = branch.facilities.reduce(0) { $0 + $1.workshopBays } > 0 ? 1.0 : 0.35
                    let serviceReadiness = Double(competitor.serviceAbility) / 100 * bayReadiness
                    let score = 0.50 + Double(competitor.procurementAbility) / 100 * 0.20
                        + min(0.12, competitor.expertise.category(opportunity.category) * 0.0012)
                        + (branch.marketPolicy.priorityCategories.contains(opportunity.category) ? 0.08 : 0.02)
                        + serviceReadiness * 0.10
                    return (competitorIndex, branchIndex, score)
                }
                guard let branchIndex = competitor.branches.indices.first(where: { branchIndex in
                    competitor.branches[branchIndex].inventory.filter { $0.category == opportunity.category }.reduce(0) { $0 + $1.count } >= opportunity.count
                }) else { return nil }
                let score = 0.55 + Double(competitor.salesAbility) / 100 * 0.25
                    + min(0.18, competitor.expertise.category(opportunity.category) * 0.0018)
                return (competitorIndex, branchIndex, score)
            }
            let rival = rivalCandidates.max(by: { $0.2 < $1.2 })
            if playerScore >= (rival?.2 ?? 0), let storeID = opportunity.playerStoreID, let bid = opportunity.playerUnitPrice,
               let storeIndex = stores.firstIndex(where: { $0.id == storeID }) {
                if opportunity.kind == .fleetDisposal {
                    let total = bid * opportunity.count
                    if cash >= total && stores[storeIndex].inventoryCount + opportunity.count <= stores[storeIndex].type.capacity {
                        cash -= total
                        inboundShipments.append(InboundShipment(
                            id: UUID(),
                            storeID: storeID,
                            source: .corporateLot,
                            modelID: opportunity.modelID,
                            category: opportunity.category,
                            count: opportunity.count,
                            unitCost: bid,
                            quality: opportunity.quality,
                            modelYear: opportunity.modelYear,
                            mileage: opportunity.mileage,
                            acquiredTurn: resolvingTurn,
                            monthsRemaining: 1
                        ))
                        let modelID = opportunity.modelID ?? vehicleModel(for: opportunity.category, seed: resolvingTurn + opportunity.count).id
                        recordVehicleAcquisition(
                            storeID: storeID, source: .corporateLot, modelID: modelID,
                            category: opportunity.category, count: opportunity.count, unitCost: bid,
                            cashImpact: total, modelYear: opportunity.modelYear ?? year,
                            mileage: opportunity.mileage ?? 0, quality: opportunity.quality,
                            arrivalTurn: resolvingTurn + 1, dispositionPlan: .retail
                        )
                        simulationTransactionHandler?(SimulationVehicleTransaction(
                            turn: resolvingTurn,
                            kind: .acquired,
                            storeID: storeID,
                            source: .corporateLot,
                            category: opportunity.category,
                            count: opportunity.count,
                            revenue: 0,
                            cost: total
                        ))
                        corporateOpportunities[opportunityIndex].winnerName = stores[storeIndex].name
                        stores[storeIndex].expertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                        companyExpertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                    }
                } else if let cost = removeReservedCorporateInventory(storeIndex: storeIndex, opportunityID: opportunityID, category: opportunity.category, count: opportunity.count) {
                    let revenue = bid * opportunity.count
                    cash += revenue
                    stores[storeIndex].pendingManualSales += opportunity.count
                    stores[storeIndex].pendingManualRevenue += revenue
                    stores[storeIndex].pendingManualCOGS += cost
                    let modelID = opportunity.modelID ?? vehicleModel(for: opportunity.category, seed: resolvingTurn + opportunity.count).id
                    let batch = InventoryBatch(
                        modelID: modelID, category: opportunity.category, count: opportunity.count,
                        averageCost: cost / max(1, opportunity.count), quality: opportunity.quality,
                        modelYear: opportunity.modelYear ?? year, mileage: opportunity.mileage ?? 0,
                        acquiredTurn: resolvingTurn
                    )
                    recordVehicleSale(
                        storeID: storeID, batch: batch, count: opportunity.count,
                        channel: "法人一括販売", unitPrice: bid, totalCashImpact: revenue
                    )
                    simulationTransactionHandler?(SimulationVehicleTransaction(
                        turn: resolvingTurn,
                        kind: .sold,
                        storeID: storeID,
                        source: nil,
                        category: opportunity.category,
                        count: opportunity.count,
                        revenue: revenue,
                        cost: cost
                    ))
                    corporateOpportunities[opportunityIndex].winnerName = stores[storeIndex].name
                    stores[storeIndex].expertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                    companyExpertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                }
            } else if let rival {
                let competitorIndex = rival.0, branchIndex = rival.1
                if opportunity.kind == .fleetDisposal {
                    let total = opportunity.unitPrice * opportunity.count
                    competitors[competitorIndex].cash -= total
                    addCompetitorInventory(competitorIndex: competitorIndex, branchIndex: branchIndex, category: opportunity.category, purpose: opportunity.purpose, count: opportunity.count, unitCost: opportunity.unitPrice, quality: opportunity.quality, productState: .stock)
                } else {
                    let revenue = opportunity.unitPrice * opportunity.count
                    if let cost = removeCompetitorInventory(competitorIndex: competitorIndex, branchIndex: branchIndex, category: opportunity.category, count: opportunity.count) {
                        competitors[competitorIndex].cash += revenue
                        competitors[competitorIndex].branches[branchIndex].currentRevenue += revenue
                        competitors[competitorIndex].branches[branchIndex].currentProfit += revenue - cost
                    }
                }
                competitors[competitorIndex].expertise.add(category: opportunity.category, purpose: opportunity.purpose, source: .corporateLot, points: 3)
                corporateOpportunities[opportunityIndex].winnerName = competitors[competitorIndex].name
            }
            releaseCorporateReservation(opportunityID: opportunityID)
            corporateOpportunities[opportunityIndex].resolved = true
            let winner = corporateOpportunities[opportunityIndex].winnerName ?? "該当なし"
            notes.append("\(opportunity.kind.name)（\(opportunity.category.name)\(opportunity.count)台）：\(winner)が受注")
        }
    }

    private func removeReservedCorporateInventory(storeIndex: Int, opportunityID: UUID, category: VehicleCategory, count: Int) -> Int? {
        var remaining = count
        var cost = 0
        for index in stores[storeIndex].inventory.indices.reversed() where remaining > 0 {
            let batch = stores[storeIndex].inventory[index]
            guard batch.corporateReservationID == opportunityID, batch.category == category else { continue }
            let removed = min(remaining, batch.count)
            cost += removed * batch.averageCost
            remaining -= removed
            stores[storeIndex].inventory[index].count -= removed
            if stores[storeIndex].inventory[index].count == 0 { stores[storeIndex].inventory.remove(at: index) }
        }
        return remaining == 0 ? cost : nil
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

    func regionalOperation(for cityID: String) -> RegionalOperation? {
        regionalOperations.first(where: { $0.cityID == cityID })
    }

    var canExpandNationally: Bool {
        companyValue >= 45_000 || careerStatistics.completedMilestones.contains(.nationalExpansion)
    }

    func franchiseCost(in cityID: String) -> Int {
        guard let city = nationalCities.first(where: { $0.id == cityID }) else { return 0 }
        return Int(2_200.0 * city.landPriceIndex) + 900
    }

    func acquisitionCost(in cityID: String) -> Int {
        guard let city = nationalCities.first(where: { $0.id == cityID }) else { return 0 }
        return Int(5_200.0 * city.landPriceIndex) + 1_400
    }

    @discardableResult
    func establishRegionalOffice(in cityID: String) -> Bool {
        guard cityID != "suihama",
              canExpandNationally,
              regionalOperation(for: cityID) == nil,
              let city = nationalCities.first(where: { $0.id == cityID }),
              cash >= city.expansionCost else { return false }
        cash -= city.expansionCost
        finance.investingCF -= city.expansionCost
        regionalOperations.append(RegionalOperation(cityID: cityID))
        nationalBrandStrength = min(1.35, nationalBrandStrength + 0.04)
        recordCityEvent(CityEvent(turn: turn, kind: .expansion, title: "\(city.name)へ進出", detail: "\(city.region)の地域本社を開設しました"))
        recalculateAssets()
        save()
        return true
    }

    @discardableResult
    func openFranchise(in cityID: String) -> Bool {
        guard let city = nationalCities.first(where: { $0.id == cityID }),
              let index = regionalOperations.firstIndex(where: { $0.cityID == cityID }),
              regionalOperations[index].franchiseStores < 5 else { return false }
        let cost = franchiseCost(in: cityID)
        guard cash >= cost else { return false }
        cash -= cost
        finance.investingCF -= cost
        regionalOperations[index].franchiseStores += 1
        regionalOperations[index].brandStrength = min(1.35, regionalOperations[index].brandStrength + 0.07)
        recordCityEvent(CityEvent(turn: turn, kind: .expansion, title: "\(city.name)にFC出店", detail: "地域ネットワークが\(regionalOperations[index].networkStores)店舗になりました"))
        save()
        return true
    }

    @discardableResult
    func acquireLocalDealer(in cityID: String) -> Bool {
        guard let city = nationalCities.first(where: { $0.id == cityID }),
              let index = regionalOperations.firstIndex(where: { $0.cityID == cityID }),
              regionalOperations[index].acquiredStores < 3 else { return false }
        let cost = acquisitionCost(in: cityID)
        guard cash >= cost else { return false }
        cash -= cost
        finance.investingCF -= cost
        regionalOperations[index].acquiredStores += 1
        regionalOperations[index].brandStrength = min(1.35, regionalOperations[index].brandStrength + 0.12)
        recordCityEvent(CityEvent(turn: turn, kind: .expansion, title: "\(city.name)で地場店を買収", detail: "既存顧客と販売網を引き継ぎました"))
        save()
        return true
    }

    @discardableResult
    func runNationalCampaign(amount: Int = 1_200) -> Bool {
        guard !regionalOperations.isEmpty, amount > 0, cash >= amount else { return false }
        cash -= amount
        finance.operatingCF -= amount
        nationalBrandStrength = min(1.45, nationalBrandStrength + Double(amount) / 18_000.0)
        for index in regionalOperations.indices {
            regionalOperations[index].brandStrength = min(1.40, regionalOperations[index].brandStrength + Double(amount) / 30_000.0)
        }
        recordCityEvent(CityEvent(turn: turn, kind: .expansion, title: "全国ブランド広告を実施", detail: "全国認知度が\(Int(nationalBrandStrength * 100))になりました"))
        save()
        return true
    }

    func updateRegionalAdvertising(cityID: String, budget: Int) {
        guard let index = regionalOperations.firstIndex(where: { $0.cityID == cityID }) else { return }
        let value = min(600, max(0, budget))
        guard regionalOperations[index].advertisingBudget != value else { return }
        regionalOperations[index].advertisingBudget = value
        save()
    }

    @discardableResult
    func shipInventoryToRegion(cityID: String, from storeID: UUID, category: VehicleCategory, count: Int) -> Bool {
        guard count > 0,
              let city = nationalCities.first(where: { $0.id == cityID }),
              regionalOperation(for: cityID) != nil,
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              stores[storeIndex].inventory.filter({ $0.category == category }).reduce(0, { $0 + $1.count }) >= count else { return false }
        let shippingCost = Int((Double(city.shippingCostPerVehicle * count) * economicCostMultipliers.logistics).rounded())
        guard cash >= shippingCost else { return false }
        guard let removed = removeInventory(category: category, count: count, from: storeIndex) else { return false }
        let unitCost = removed.averageCost
        cash -= shippingCost
        finance.operatingCF -= shippingCost
        intercityShipments.append(IntercityShipment(
            id: UUID(),
            sourceStoreID: storeID,
            destinationCityID: cityID,
            modelID: removed.modelID,
            category: category,
            count: count,
            unitCost: unitCost,
            quality: removed.quality,
            modelYear: removed.modelYear,
            mileage: removed.mileage,
            acquiredTurn: removed.acquiredTurn,
            vehicleIssue: removed.vehicleIssue,
            monthsRemaining: city.shippingMonths
        ))
        recalculateAssets()
        save()
        return true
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
        let reportYear = year, reportMonth = month, reportWeek = weekOfMonth
        var totalSales = 0, revenue = 0, costOfSales = 0, personnel = 0, rent = 0, ads = 0, depreciation = 0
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
            progressAutomaticMarketing(for: index)
            resolveAutomaticService(for: index)
            resolveAutomaticProcurement(for: index, notes: &notes)
        }
        // 手動・自動を問わず、その週に行った入札は同じ週次締切で一度だけ確定する。
        // 自動仕入れより先に決済すると、自動入札だけ翌々週へ持ち越されてしまう。
        resolveAuctionBids(at: turn + 1, notes: &notes)
        resolveNetworkAuctionBids(at: turn + 1, notes: &notes)
        resolveCompetitorAuctionPurchases(at: turn + 1, notes: &notes)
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
                stores[index].causes = [ResultCause("開店準備中", -1)]
                continue
            }
            let previousVisualTier = stores[index].visualTier
            let district = district(for: plot)
            let demand = demandFit(store: stores[index], district: district)
            let conceptMatch = 1.0
            let marketing = 0.85 + min(0.35, Double(stores[index].advertising) / 600.0)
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
            let combinedRent = stores[index].leaseContracts.reduce(0) { $0 + $1.monthlyRent }
            let storeRent = stores[index].acquisition == .lease ? max(1, combinedRent / 4) : 0
            let weeklyAdvertising = stores[index].advertising / 4
            let weeklyFixedCost = Int((
                Double(stores[index].overheadMonthlyCost)
                    * economicCostMultipliers.storeOverhead / 4
            ).rounded())
            let storeDepreciation = (stores[index].type.buildCost + stores[index].facilityInvestment) / 960
            let storeClaimCosts = claimCostsByStore[stores[index].id] ?? 0
            let storeProfit = storeRevenue - storeCOGS - staffCost - storeRent - weeklyAdvertising - weeklyFixedCost - storeDepreciation - storeClaimCosts
            stores[index].lastSales = sales
            stores[index].lastRevenue = storeRevenue
            stores[index].lastProfit = storeProfit
            stores[index].causes = makeCauses(demand: demand, concept: conceptMatch, conceptName: derivedBusinessName(for: stores[index]), marketing: marketing, competition: competition, inventory: capacity)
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
            if stores[index].visualTier > previousVisualTier {
                recordCityEvent(CityEvent(turn: turn + 1, kind: .storeGrowth, title: "\(stores[index].name)が成長", detail: "評判と業績が向上し、店舗外観がレベル\(stores[index].visualTier)になりました", district: plot.district, plotID: plot.id))
                notes.append("\(stores[index].name)の店舗外観が成長しました")
            }
            totalSales += sales; revenue += storeRevenue; costOfSales += storeCOGS; personnel += staffCost; rent += storeRent; ads += weeklyAdvertising; depreciation += storeDepreciation
        }

        progressEmployeeCareers(notes: &notes)

        let regional = simulateRegionalOperations(notes: &notes)
        totalSales += regional.sales
        revenue += regional.revenue
        revenueToCollect += regional.revenue
        costOfSales += regional.costOfSales
        personnel += Int((Double(regional.fixedCosts) * economicCostMultipliers.storeOverhead).rounded())
        ads += regional.advertising

        let fixed = stores.filter(\.isOperational).reduce(0) {
            $0 + Int((
                Double($1.overheadMonthlyCost)
                    * economicCostMultipliers.storeOverhead / 4
            ).rounded())
        }
        let interest = weeklyInterestExpense
        let operatingProfit = revenue - costOfSales - personnel - rent - ads - depreciation - fixed - interest - claimCosts
        var cashChange = revenueToCollect - personnel - rent - ads - fixed - interest - claimCosts
        cash += cashChange
        finance = FinanceSnapshot(
            revenue: revenue,
            costOfSales: costOfSales,
            personnel: personnel,
            rent: rent,
            advertising: ads,
            depreciation: depreciation,
            fixedCosts: fixed,
            interest: interest,
            customerClaims: claimCosts,
            operatingProfit: operatingProfit,
            landAssets: finance.landAssets,
            buildingAssets: finance.buildingAssets,
            inventoryAssets: inventoryAssetValue(),
            debt: debt,
            operatingCF: operatingProfit + depreciation,
            investingCF: 0,
            financingCF: -interest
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
        generateWeeklyCustomerLeads()
        generateAuctionListings()
        generateNetworkAuctionListings()
        generateCorporateOpportunities()
        unlockTutorial(notes: &notes)
        recalculateAssets()
        companyValue = max(0, cash + finance.landAssets + finance.buildingAssets + finance.inventoryAssets - debt + max(0, operatingProfit * 18))
        recordCareerProgress(year: reportYear, sales: totalSales, revenue: revenue, operatingProfit: operatingProfit)
        let cashBeforeMilestones = cash
        let achievedMilestones = evaluateMilestones(notes: &notes)
        cashChange += cash - cashBeforeMilestones
        companyValue = max(0, cash + finance.landAssets + finance.buildingAssets + finance.inventoryAssets - debt + max(0, operatingProfit * 18))
        if cash < -2_000 {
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
        else if let milestone = achievedMilestones.first { headline = "目標達成：\(milestone.title)" }
        else if claimCosts > 0 { headline = "販売後クレームが発生。査定と告知体制を見直しましょう" }
        else if operatingProfit > 100 { headline = "好調な一週間。次の仕入れを考えましょう" }
        else if operatingProfit >= 0 { headline = "黒字を確保。店舗ごとの差を確認しましょう" }
        else { headline = "赤字です。原因を確認して手を打ちましょう" }
        if totalInventory < stores.count * 5 { notes.append("在庫が少なく、販売機会を逃す店舗があります") }
        let averageInventoryWeeks = averageInventoryWeeks()
        let agingInventory = stores.flatMap(\.inventory).reduce(0) { total, batch in
            total + (inventoryAgeWeeks(for: batch) > 12 ? batch.count : 0)
        }
        if agingInventory > 0 {
            notes.append("12週超の滞留在庫が\(agingInventory)台あります。値引き販売や在庫構成の見直しを検討しましょう")
        }
        let vehicleTransactions = pendingVehicleTransactions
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
            rent: rent,
            advertising: ads,
            depreciation: depreciation,
            fixedCosts: fixed,
            interest: interest,
            customerClaims: claimCosts,
            operatingProfit: operatingProfit,
            cashChange: cashChange,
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
                sales: totalSales - consignment.sold,
                missedBuyers: missedBuyers,
                tradeIns: weeklyTradeIns,
                claimCount: resolvedClaimCount,
                claimCost: claimCosts
            ),
            vehicleCashSummary: vehicleCashSummary,
            vehicleTransactions: vehicleTransactions
        )
        reports.insert(report, at: 0); lastReport = report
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
        if isFirstTutorialMonth || (tutorialStep != nil && tutorialStep != .completed && !stores.isEmpty) {
            tutorialStep = .completed
        }
        let automaticallyShowReport = persistenceEnabled
            ? UserDefaults.standard.object(forKey: "settings.autoShowWeeklyReport") as? Bool ?? true
            : false
        beginWeeklyPresentationSequence(
            includesWeeklyReport: automaticallyShowReport,
            includesMonthlyPL: automaticallyShowReport && reportWeek == 4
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

    private func applyPendingMarketPolicies() {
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

    private func makeCauses(demand: Double, concept: Double, conceptName: String, marketing: Double, competition: Double, inventory: Int) -> [ResultCause] {
        var causes = [ResultCause(demand >= 1 ? "地区需要との相性" : "需要とのミスマッチ", (demand - 1) * 4.2)]
        causes.append(ResultCause("\(conceptName)と立地", (concept - 1) * 4.8))
        causes.append(ResultCause("広告と認知度", (marketing - 0.9) * 5))
        causes.append(ResultCause("競合店舗の影響", (competition - 1) * 4.5))
        if inventory < 6 { causes.append(ResultCause("在庫不足", -1.4)) }
        return causes
    }

    private func unlockTutorial(notes: inout [String]) {
        switch turn {
        case 0: unlockedFeatures.insert("整備"); notes.append("整備品質が解放されました")
        case 1: unlockedFeatures.insert("広告"); notes.append("地区広告が解放されました")
        case 2: unlockedFeatures.insert("人員配置"); notes.append("採用と人員配置が解放されました")
        case 3: unlockedFeatures.insert("財務"); notes.append("PL・BS・CFの詳細が解放されました")
        default: break
        }
    }

    private func recordCareerProgress(year: Int, sales: Int, revenue: Int, operatingProfit: Int) {
        careerStatistics.totalSales += sales
        careerStatistics.totalRevenue += revenue
        careerStatistics.totalOperatingProfit += operatingProfit
        careerStatistics.bestWeeklySales = max(careerStatistics.bestWeeklySales, sales)
        if operatingProfit > 0 {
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

    func recordCityEvent(_ event: CityEvent) {
        cityEvents.insert(event, at: 0)
        if cityEvents.count > 24 { cityEvents.removeLast(cityEvents.count - 24) }
    }

    func categoryIndex(_ category: VehicleCategory) -> Int {
        VehicleCategory.allCases.firstIndex(of: category) ?? 0
    }

    private struct ModelPoolKey: Hashable {
        let category: VehicleCategory
        let origin: VehicleOrigin?
    }
    private struct ModelPool {
        let weighted: [(model: VehicleCatalogEntry, weight: Double)]
        let total: Double
    }
    private var poolWeek: (turn: Int, gas: Double)?
    private var modelPools: [ModelPoolKey: ModelPool] = [:]

    private func modelPool(for category: VehicleCategory, origin: VehicleOrigin?) -> ModelPool {
        // Weights depend on the week and fuel price, never on the draw seed.
        if poolWeek?.turn != turn || poolWeek?.gas != gasolinePrice {
            modelPools.removeAll(keepingCapacity: true)
            poolWeek = (turn, gasolinePrice)
        }
        let key = ModelPoolKey(category: category, origin: origin)
        if let pool = modelPools[key] { return pool }
        let candidates = VehicleCatalog.available(
            category: category,
            origin: origin,
            through: turn
        )
        let weighted = candidates.map { model -> (model: VehicleCatalogEntry, weight: Double) in
            let identifierSeed = model.id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
            let fashion = deterministicVariation(seed: (turn / 13) * 97 + identifierSeed)
            let newerGenerations = VehicleCatalog.newerGenerationCount(for: model, through: turn)
            let replacement = max(0.68, pow(0.92, Double(newerGenerations)))
            let supply = pow(max(0.02, usedMarketSupplyFactor(for: model)), 0.78)
            let transition = powertrainDemandFactor(for: model, in: .suburb)
            let originAvailability = origin == nil && model.origin == .imported ? 0.28 : 1.0
            return (model, max(0.01, model.customerDemandIndex * fashion * replacement * supply * transition * originAvailability))
        }
        let total = weighted.reduce(0.0) { $0 + $1.weight }
        let pool = ModelPool(weighted: weighted, total: total)
        modelPools[key] = pool
        return pool
    }

    func vehicleModelIfAvailable(
        for category: VehicleCategory,
        origin: VehicleOrigin? = nil,
        seed: Int
    ) -> VehicleCatalogEntry? {
        let pool = modelPool(for: category, origin: origin)
        var cursor = transactionRoll(seed: seed) * pool.total
        for item in pool.weighted {
            cursor -= item.weight
            if cursor <= 0 { return item.model }
        }
        return pool.weighted.last?.model
    }

    func vehicleModel(
        for category: VehicleCategory,
        origin: VehicleOrigin? = nil,
        seed: Int
    ) -> VehicleCatalogEntry {
        if let model = vehicleModelIfAvailable(for: category, origin: origin, seed: seed) {
            return model
        }
        // Every category has a domestic or unfiltered base model. Explicitly
        // unavailable origin filters are handled by the caller before reaching here.
        return VehicleCatalog.available(category: category, through: turn).first!
    }

    private func launchYear(for model: VehicleCatalogEntry) -> Int {
        guard model.launchTurn > 0 else { return 2015 }
        return 2026 + model.launchTurn / 48
    }

    func lastProductionYear(for model: VehicleCatalogEntry) -> Int {
        let nextLaunch = VehicleCatalog.laterLaunches(for: model).first
        let nominalEnd = nextLaunch.map { 2026 + $0 / 48 } ?? (launchYear(for: model) + 6)
        return min(year, nominalEnd)
    }

    func usedVehicleProfile(for model: VehicleCatalogEntry, seed: Int, maximumAge: Int = 14) -> UsedVehicleProfile {
        if let years = model.classicProductionYears {
            let span = years.upperBound - years.lowerBound + 1
            let modelYear = years.lowerBound + Int(transactionRoll(seed: seed + 101) * Double(span)) % span
            let mileage = 45_000 + Int(transactionRoll(seed: seed + 103) * 145_001 / 1_000) * 1_000
            let qualityVariation = (transactionRoll(seed: seed + 109) - 0.5) * 0.16
            let quality = model.qualityBaseline - Double(mileage - 45_000) / 1_200_000.0 + qualityVariation
            return UsedVehicleProfile(
                modelYear: modelYear,
                mileage: mileage,
                quality: min(0.72, max(0.35, quality))
            )
        }
        if let years = model.neoClassicSportYears {
            let span = years.upperBound - years.lowerBound + 1
            let modelYear = years.lowerBound + Int(transactionRoll(seed: seed + 101) * Double(span)) % span
            let age = max(0, year - modelYear)
            let mileage = 55_000 + Int(transactionRoll(seed: seed + 103) * 155_001 / 1_000) * 1_000
            let partsRisk = Double(age) * 0.004 + Double(mileage) / 1_600_000
            let quality = model.qualityBaseline + 0.08 - partsRisk
                + (transactionRoll(seed: seed + 109) - 0.5) * 0.14
            return UsedVehicleProfile(
                modelYear: modelYear,
                mileage: mileage,
                quality: min(0.82, max(0.38, quality))
            )
        }
        let earliestYear = max(2015, max(launchYear(for: model), year - maximumAge))
        let latestYear = max(earliestYear, lastProductionYear(for: model))
        let span = max(0, latestYear - earliestYear)
        let yearRoll = pow(transactionRoll(seed: seed + 101), 1.35)
        let modelYear = latestYear - min(span, Int(yearRoll * Double(span + 1)))
        let age = max(0, year - modelYear)
        let annualMileage = 6_000 + Int(transactionRoll(seed: seed + 103) * 8_001)
        let partialYearMileage = 500 + Int(transactionRoll(seed: seed + 107) * Double(max(1, annualMileage - 500)))
        let rawMileage = age == 0 ? min(12_500, partialYearMileage) : age * annualMileage + partialYearMileage
        let mileage = max(500, Int((Double(rawMileage) / 500.0).rounded()) * 500)
        let qualityVariation = (transactionRoll(seed: seed + 109) - 0.5) * 0.10
        let quality = model.qualityBaseline + 0.10 - Double(age) * 0.018 - Double(mileage) / 800_000.0 + qualityVariation
        return UsedVehicleProfile(
            modelYear: modelYear,
            mileage: mileage,
            quality: min(0.94, max(0.48, quality))
        )
    }

    private func announceNewModels(notes: inout [String]) {
        for model in VehicleCatalog.all where model.launchTurn == turn {
            let detail = "\(model.maker)が\(model.powertrain.name)の新型 \(model.modelName) を発売。中古流通は約\(model.usedMarketDelayWeeks)週間後の見込みです"
            notes.append(detail)
            recordCityEvent(CityEvent(turn: turn, kind: .demand, title: "新型車が発売", detail: detail))
        }
        for model in VehicleCatalog.all where model.launchTurn > 0 && model.usedMarketTurn == turn {
            let detail = "\(model.fullName)の下取り・リースアップ車が中古市場へ流入し始めました。初期は台数が少なく相場が高めです"
            notes.append(detail)
            recordCityEvent(CityEvent(turn: turn, kind: .auction, title: "新型車の中古流通が開始", detail: detail))
        }
    }

    private func processIntercityShipments(notes: inout [String]) {
        for index in intercityShipments.indices {
            intercityShipments[index].monthsRemaining -= 1
        }
        let arriving = intercityShipments.filter { $0.monthsRemaining <= 0 }
        for shipment in arriving {
            guard let operationIndex = regionalOperations.firstIndex(where: { $0.cityID == shipment.destinationCityID }),
                  let city = nationalCities.first(where: { $0.id == shipment.destinationCityID }) else { continue }
            if let batchIndex = regionalOperations[operationIndex].inventory.firstIndex(where: { $0.modelID == shipment.modelID && $0.modelYear == shipment.modelYear && $0.mileage == shipment.mileage && $0.averageCost == shipment.unitCost && $0.acquiredTurn == shipment.acquiredTurn && $0.vehicleIssue == shipment.vehicleIssue }) {
                regionalOperations[operationIndex].inventory[batchIndex].count += shipment.count
            } else {
                regionalOperations[operationIndex].inventory.append(InventoryBatch(modelID: shipment.modelID, category: shipment.category, count: shipment.count, averageCost: shipment.unitCost, quality: shipment.quality, modelYear: shipment.modelYear, mileage: shipment.mileage, acquiredTurn: shipment.acquiredTurn, vehicleIssue: shipment.vehicleIssue))
            }
            intercityShipments.removeAll { $0.id == shipment.id }
            notes.append("\(city.name)へ\(shipment.category.name)\(shipment.count)台が到着しました")
        }
    }

    private func simulateRegionalOperations(notes: inout [String]) -> RegionalMonthResult {
        var result = RegionalMonthResult()
        for index in regionalOperations.indices {
            guard let city = nationalCities.first(where: { $0.id == regionalOperations[index].cityID }) else { continue }
            let operation = regionalOperations[index]
            let fixedCosts = (operation.officeLevel * 120 + operation.franchiseStores * 72 + operation.acquiredStores * 185) / 4
            let advertising = operation.advertisingBudget / 4
            let network = operation.networkStores
            let inventoryCount = operation.inventoryCount
            let baseDemand = Double(network * 3) + Double(city.population) / 180_000.0
            let appeal = city.incomeIndex * (0.72 + operation.brandStrength * 0.32) * (0.76 + nationalBrandStrength * 0.24)
            let competition = max(0.58, 1.14 - city.competitionIndex * 0.20)
            let growth = 0.94 + city.growthRate * 0.06
            let variation = deterministicVariation(seed: turn * 31 + index * 7 + city.population / 10_000)
            let targetSales = network == 0 ? 0 : max(0, Int(baseDemand * appeal * competition * growth * variation * 0.25))
            var remaining = min(inventoryCount, targetSales)
            var cityRevenue = 0
            var cityCOGS = 0

            let categoryOrder = city.primaryDemand + VehicleCategory.allCases.filter { !city.primaryDemand.contains($0) }
            for category in categoryOrder where remaining > 0 {
                for batchIndex in regionalOperations[index].inventory.indices where remaining > 0 && regionalOperations[index].inventory[batchIndex].category == category {
                    let sold = min(remaining, regionalOperations[index].inventory[batchIndex].count)
                    let batch = regionalOperations[index].inventory[batchIndex]
                    let demandBonus = city.primaryDemand.contains(category) ? 1.08 : 0.96
                    let margin = 1.16 + city.incomeIndex * 0.06 + operation.brandStrength * 0.05
                    cityRevenue += Int(Double(batch.averageCost * sold) * margin * demandBonus)
                    cityCOGS += batch.averageCost * sold
                    regionalOperations[index].inventory[batchIndex].count -= sold
                    remaining -= sold
                }
            }
            regionalOperations[index].inventory.removeAll { $0.count == 0 }
            let sales = min(inventoryCount, targetSales) - remaining
            let profit = cityRevenue - cityCOGS - fixedCosts - advertising
            regionalOperations[index].lastSales = sales
            regionalOperations[index].lastRevenue = cityRevenue
            regionalOperations[index].lastProfit = profit
            regionalOperations[index].brandStrength = min(1.40, max(0.42, operation.brandStrength + Double(advertising) / 40_000.0 - 0.00075))

            result.sales += sales
            result.revenue += cityRevenue
            result.costOfSales += cityCOGS
            result.fixedCosts += fixedCosts
            result.advertising += advertising
            if network > 0 {
                notes.append("\(city.name)：\(sales)台販売・営業利益\(profit.currency)")
            }
        }
        return result
    }

    func save() {
        refreshGuideProgress()
        guard persistenceEnabled, !isAdvancingWeek else { return }
        let snapshot = SaveData(mapID: CityMapDefinition.suihama.id, year: year, month: month, weekOfMonth: weekOfMonth, turn: turn, cash: cash, debt: debt, companyValue: companyValue, districts: districts, plots: plots, stores: stores, competitors: competitors, reports: reports, monthCloses: monthlyReports.map(MonthClose.init), purchaseCases: purchaseCases, customerCustomizationOrders: customerCustomizationOrders, buyerLeads: buyerLeads, cityEvents: cityEvents, auctionListings: auctionListings, bidReservations: bidReservations, auctionBidResults: auctionBidResults, networkAuctionListings: networkAuctionListings, networkAuctionBidReservations: networkAuctionBidReservations, networkAuctionBidResults: networkAuctionBidResults, procurementInstructions: procurementInstructions, competitorAuctionPurchases: competitorAuctionPurchases, inboundShipments: inboundShipments, auctionConsignments: auctionConsignments, pendingCustomerClaims: pendingCustomerClaims, finance: finance, unlockedFeatures: unlockedFeatures, regionalOperations: regionalOperations, intercityShipments: intercityShipments, nationalBrandStrength: nationalBrandStrength, gasolinePrice: gasolinePrice, nikkeiAverage: nikkeiAverage, classicMarketIndex: classicMarketIndex, marketDemandIndex: marketDemandIndex, economicState: economicState, economicHistory: economicHistory, scheduledEconomicEvents: scheduledEconomicEvents, activeEconomicEvents: activeEconomicEvents, careerStatistics: careerStatistics, priceWarChallenges: priceWarChallenges, tutorialStep: tutorialStep, tutorialPlotID: tutorialPlotID, financialDistressWeeks: financialDistressWeeks, companyExpertise: companyExpertise, corporateOpportunities: corporateOpportunities, segmentMarkets: segmentMarkets, segmentTrends: segmentTrends, marketSignals: marketSignals, newspaperIssues: newspaperIssues, pendingVehicleTransactions: pendingVehicleTransactions, simulationSeed: simulationSeed, openSegmentWeek: openSegmentWeek, guide: guide, ownerWorkEffortUsed: ownerWorkEffortUsed)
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
        cash = 12_000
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
        setStaffingPlan(1, for: .research, at: stores[0].id)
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

    static func makeNationalCities() -> [NationalCity] {
        [
            NationalCity(id: "suihama", name: "翠浜市", region: "首都圏", population: 423_000, incomeIndex: 1.08, landPriceIndex: 1.00, competitionIndex: 1.02, growthRate: 1.018, primaryDemand: [.minivan, .kei, .suv], expansionCost: 0, shippingMonths: 0, shippingCostPerVehicle: 0, mapX: 0.72, mapY: 0.42),
            NationalCity(id: "hokusei", name: "北星市", region: "北日本", population: 318_000, incomeIndex: 0.91, landPriceIndex: 0.66, competitionIndex: 0.72, growthRate: 1.004, primaryDemand: [.suv, .pickup, .minivan], expansionCost: 6_800, shippingMonths: 2, shippingCostPerVehicle: 18, mapX: 0.72, mapY: 0.12),
            NationalCity(id: "shinonome", name: "東雲市", region: "中部", population: 512_000, incomeIndex: 1.04, landPriceIndex: 0.88, competitionIndex: 0.94, growthRate: 1.023, primaryDemand: [.minivan, .compact, .pickup], expansionCost: 7_600, shippingMonths: 1, shippingCostPerVehicle: 11, mapX: 0.58, mapY: 0.48),
            NationalCity(id: "naniwa", name: "浪華市", region: "関西", population: 884_000, incomeIndex: 1.16, landPriceIndex: 1.24, competitionIndex: 1.31, growthRate: 1.011, primaryDemand: [.sedan, .suv, .minivan], expansionCost: 11_500, shippingMonths: 2, shippingCostPerVehicle: 15, mapX: 0.43, mapY: 0.55),
            NationalCity(id: "setouchi", name: "瀬戸内市", region: "中国・四国", population: 276_000, incomeIndex: 0.89, landPriceIndex: 0.58, competitionIndex: 0.63, growthRate: 1.015, primaryDemand: [.kei, .minivan, .pickup], expansionCost: 5_900, shippingMonths: 2, shippingCostPerVehicle: 17, mapX: 0.28, mapY: 0.61),
            NationalCity(id: "hinata", name: "日向市", region: "九州", population: 391_000, incomeIndex: 0.94, landPriceIndex: 0.72, competitionIndex: 0.81, growthRate: 1.029, primaryDemand: [.kei, .suv, .minivan], expansionCost: 6_500, shippingMonths: 3, shippingCostPerVehicle: 22, mapX: 0.16, mapY: 0.76)
        ]
    }
}
