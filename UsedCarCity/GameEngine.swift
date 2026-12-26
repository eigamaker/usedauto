import Foundation
import SwiftUI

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
    @Published private(set) var gasolinePrice: Double = 155
    @Published private(set) var nikkeiAverage: Double = 60_000
    @Published private(set) var classicMarketIndex: Double = 1.0
    @Published private(set) var marketDemandIndex: Double = 1.0
    @Published private(set) var economicState = EconomicState()
    @Published private(set) var economicHistory: [EconomicWeekRecord] = []
    @Published private(set) var scheduledEconomicEvents: [ScheduledEconomicEvent] = []
    @Published private(set) var activeEconomicEvents: [ActiveEconomicEvent] = []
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
    @Published private(set) var ownerWorkEffortUsed = 0
    @Published private(set) var simulationSeed = 1
    var simulationTransactionHandler: ((SimulationVehicleTransaction) -> Void)?
    private var openSegmentWeek: [MarketSegmentKey: SegmentWeekRecord] = [:]
    private var procurementWeekActivities: [ProcurementActivityKey: ProcurementWeekActivity] = [:]
    private var competitorAuctionSlotsRemaining: [UUID: Int] = [:]
    private var competitorAuctionBudgetRemaining: [UUID: Int] = [:]
    private var weeklyPresentationQueue: [WeeklyPresentationStage] = []
    private let persistenceEnabled: Bool

    let maxTurns = 480

    private struct ProcurementActivityKey: Hashable {
        let instructionID: UUID
        let source: ProcurementSource?
    }

    private struct ProcurementWeekActivity {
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

    private struct AutomaticSaleResult {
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

    private struct UsedVehicleProfile {
        let modelYear: Int
        let mileage: Int
        let quality: Double
    }

    private struct RemovedInventory {
        let averageCost: Int
        let quality: Double
        let modelID: String
        let modelYear: Int
        let mileage: Int
        let acquiredTurn: Int
        let vehicleIssue: VehicleIssueRecord?
    }

    /// 車検を通さず買い替えると決めた客。同じ週の処理の中で、翌週の来店に変わる。
    private var replacementCustomers: [UUID: [ServiceCustomer]] = [:]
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

    func finishPendingSaveInBackground() {
        guard persistenceEnabled, Self.queuedSave != nil else { return }
        let token = UIApplication.shared.beginBackgroundTask(withName: "Save game")
        guard token != .invalid else { return }
        Self.saveQueue.async {
            DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(token) }
        }
    }

    private static let gasolineBaseline = 155.0
    private static let gasolineRange = 95.0...240.0
    private static let nikkeiBaseline = 60_000.0
    private static let nikkeiRange = 15_000.0...120_000.0
    private static let employeeRoster = [
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!, name: "山田 悠斗", salesSkill: 62, appraisalSkill: 48, procurementSkill: 55, marketingSkill: 58, serviceSkill: 45, marketResearchSkill: 52, managementSkill: 44, compensation: .fixed),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!, name: "小林 美月", salesSkill: 74, appraisalSkill: 55, procurementSkill: 61, marketingSkill: 70, serviceSkill: 48, marketResearchSkill: 68, managementSkill: 58, compensation: .balanced),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!, name: "中村 海斗", salesSkill: 51, appraisalSkill: 76, procurementSkill: 79, marketingSkill: 46, serviceSkill: 69, marketResearchSkill: 72, managementSkill: 46, compensation: .fixed),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000004")!, name: "加藤 さくら", salesSkill: 68, appraisalSkill: 69, procurementSkill: 70, marketingSkill: 66, serviceSkill: 64, marketResearchSkill: 73, managementSkill: 64, compensation: .balanced),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000005")!, name: "吉田 颯太", salesSkill: 45, appraisalSkill: 61, procurementSkill: 66, marketingSkill: 52, serviceSkill: 74, marketResearchSkill: 55, managementSkill: 42, compensation: .fixed),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000006")!, name: "佐々木 結衣", salesSkill: 80, appraisalSkill: 63, procurementSkill: 68, marketingSkill: 77, serviceSkill: 55, marketResearchSkill: 74, managementSkill: 70, compensation: .performance),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000007")!, name: "山口 陸", salesSkill: 57, appraisalSkill: 83, procurementSkill: 86, marketingSkill: 51, serviceSkill: 78, marketResearchSkill: 79, managementSkill: 55, compensation: .fixed),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000008")!, name: "松本 葵", salesSkill: 71, appraisalSkill: 73, procurementSkill: 72, marketingSkill: 75, serviceSkill: 68, marketResearchSkill: 81, managementSkill: 74, compensation: .balanced),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000009")!, name: "井上 陽菜", salesSkill: 54, appraisalSkill: 52, procurementSkill: 47, marketingSkill: 82, serviceSkill: 50, marketResearchSkill: 71, managementSkill: 50, compensation: .fixed),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000010")!, name: "木村 蓮", salesSkill: 77, appraisalSkill: 46, procurementSkill: 72, marketingSkill: 61, serviceSkill: 43, marketResearchSkill: 58, managementSkill: 57, compensation: .performance),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000011")!, name: "清水 凛", salesSkill: 49, appraisalSkill: 79, procurementSkill: 73, marketingSkill: 55, serviceSkill: 88, marketResearchSkill: 68, managementSkill: 48, compensation: .fixed),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000012")!, name: "林 直樹", salesSkill: 66, appraisalSkill: 65, procurementSkill: 68, marketingSkill: 64, serviceSkill: 67, marketResearchSkill: 66, managementSkill: 71, compensation: .balanced),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000013")!, name: "斎藤 真央", salesSkill: 84, appraisalSkill: 72, procurementSkill: 77, marketingSkill: 80, serviceSkill: 60, marketResearchSkill: 83, managementSkill: 82, compensation: .performance),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000014")!, name: "森 大地", salesSkill: 59, appraisalSkill: 86, procurementSkill: 88, marketingSkill: 48, serviceSkill: 82, marketResearchSkill: 84, managementSkill: 52, compensation: .fixed),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000015")!, name: "池田 彩", salesSkill: 73, appraisalSkill: 81, procurementSkill: 80, marketingSkill: 78, serviceSkill: 76, marketResearchSkill: 86, managementSkill: 79, compensation: .balanced),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000016")!, name: "橋本 翼", salesSkill: 88, appraisalSkill: 58, procurementSkill: 82, marketingSkill: 69, serviceSkill: 52, marketResearchSkill: 76, managementSkill: 61, compensation: .performance),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000017")!, name: "阿部 千尋", salesSkill: 64, appraisalSkill: 88, procurementSkill: 90, marketingSkill: 60, serviceSkill: 91, marketResearchSkill: 85, managementSkill: 60, compensation: .fixed),
        StoreEmployee(id: UUID(uuidString: "10000000-0000-0000-0000-000000000018")!, name: "石川 遥", salesSkill: 82, appraisalSkill: 84, procurementSkill: 83, marketingSkill: 86, serviceSkill: 80, marketResearchSkill: 92, managementSkill: 88, compensation: .balanced)
    ]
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
    static let ownerBaseWorkCapacity = 20
    /// 店長のいない2店目以降は、オーナーが毎週見回る。1店につきこの工数を使う。
    static let oversightEffortPerStore = 4
    static func oversightEffort(unmanagedStores count: Int) -> Int { max(0, count - 1) * oversightEffortPerStore }
    var ownerOversightEffort: Int {
        Self.oversightEffort(unmanagedStores: stores.filter { $0.isOperational && $0.manager == nil }.count)
    }
    var ownerWeeklyWorkCapacity: Int { Self.ownerBaseWorkCapacity - ownerOversightEffort }
    var ownerRemainingWorkEffort: Int { max(0, ownerWeeklyWorkCapacity - ownerWorkEffortUsed) }

    @discardableResult
    private func consumeOwnerWorkEffort(_ effort: Int) -> Bool {
        guard effort > 0, ownerRemainingWorkEffort >= effort else { return false }
        ownerWorkEffortUsed += effort
        return true
    }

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

    var endingEvaluation: EndingEvaluation {
        let assetScore = min(45, max(0, Int(Double(companyValue) / 100_000.0 * 45.0)))
        let nationalComponent = min(20, max(0, Int((nationalBrandStrength - 0.48) / 0.97 * 20.0)))
        let averageReputation = stores.isEmpty ? 0.65 : stores.reduce(0.0) { $0 + $1.reputation } / Double(stores.count)
        let localComponent = min(10, max(0, Int((averageReputation - 0.65) / 0.60 * 10.0)))
        let brandScore = nationalComponent + localComponent
        let salesScore = min(25, max(0, careerStatistics.totalSales / 20))
        let total = min(100, assetScore + brandScore + salesScore)
        let rank: EndingRank
        switch total {
        case 85...: rank = .s
        case 70...: rank = .a
        case 55...: rank = .b
        case 35...: rank = .c
        default: rank = .d
        }
        return EndingEvaluation(rank: rank, totalScore: total, assetScore: assetScore, brandScore: brandScore, salesScore: salesScore)
    }

    var milestoneCreditBonus: Int {
        careerStatistics.completedMilestones.contains(.annualSales100) ? 10_000 : 0
    }

    var activePriceWars: [PriceWarChallenge] {
        priceWarChallenges.filter { $0.isActive(at: turn) }
    }

    func competitorName(for competitorID: UUID) -> String {
        competitors.first(where: { $0.id == competitorID })?.name ?? "競合企業"
    }

    func bestCompetitorSaleOffer(
        category: VehicleCategory,
        purpose: CustomerPurpose,
        district: DistrictKind,
        productKind: MarketProductKind = .standard,
        desiredGrade: SpecialtyProductGrade? = nil
    ) -> CompetitorOfferBenchmark? {
        competitors.compactMap { competitor -> CompetitorOfferBenchmark? in
            let candidates = competitor.branches
                .filter { plot(id: $0.plotID)?.district == district }
                .flatMap(\.inventory)
                .filter {
                    $0.category == category
                        && $0.count > 0
                        && marketProductMatches(actual: $0.marketProductKind, desired: productKind)
                        && gradeMatches(actual: $0.productGrade, desired: desiredGrade)
                }
            guard let bucket = candidates.min(by: {
                Double($0.averageCost) * $0.averageQuality < Double($1.averageCost) * $1.averageQuality
            }), let branch = competitor.branches.first(where: {
                plot(id: $0.plotID)?.district == district && $0.inventory.contains(where: { $0.id == bucket.id })
            }) else { return nil }
            let purposeFactor = bucket.purpose == purpose ? 1.08 : 1.0
            let key = MarketSegmentKey(district: district, category: category, purpose: purpose, productKind: productKind)
            let price = max(25, Int(Double(bucket.averageCost)
                * (1.22 + competitor.strength * 0.10)
                * branch.priceIndex
                * purposeFactor
                * segmentWillingnessFactor(
                    for: key,
                    productState: bucket.productState,
                    grade: bucket.productGrade
                )))
            let cappedPrice = bucket.marketProductKind.supportsGrades
                ? min(price, competitorSpecialtyPriceCap(for: bucket))
                : price
            return CompetitorOfferBenchmark(competitorID: competitor.id, price: cappedPrice, quality: bucket.averageQuality, category: category, purpose: bucket.purpose, productKind: bucket.marketProductKind, productGrade: bucket.productGrade)
        }.min(by: { $0.price < $1.price })
    }

    private func competitorSpecialtyPriceCap(for bucket: CompetitorInventoryBucket) -> Int {
        let approximateReferenceRetail = Double(bucket.category.purchaseCost) * 1.40
        return Int(approximateReferenceRetail * specialtyPriceCeiling(
            for: bucket.marketProductKind,
            productState: bucket.productState,
            grade: bucket.productGrade
        ))
    }

    /// 競合が持ち込み車をその値段で買える店。同じ地区の店の空きと受け入れる状態、会社の現金で決まる。
    /// 客に買取額を示すときと、断られた車を実際に買い取るときの両方で使う。
    private func competitorPurchaseBranch(
        of competitor: Competitor, lotCount: Int, condition: VehicleConditionProfile,
        district: DistrictKind, unitPrice: (CompetitorBranch) -> Int
    ) -> (index: Int, unitPrice: Int)? {
        for (index, branch) in competitor.branches.enumerated()
            where plot(id: branch.plotID)?.district == district
                && branch.inventoryCount + lotCount <= branch.capacity
                && branch.marketPolicy.acceptedConditions.contains(condition.band) {
            let price = unitPrice(branch)
            if competitor.cash >= price * lotCount { return (index, price) }
        }
        return nil
    }

    private func bestCompetitorPurchaseOffer(
        category: VehicleCategory, lotCount: Int, wholesale: Int, condition: VehicleConditionProfile,
        fault: MechanicalFaultSeverity, district: DistrictKind
    ) -> CompetitorOfferBenchmark? {
        competitors.compactMap { competitor -> CompetitorOfferBenchmark? in
            guard let (index, price) = competitorPurchaseBranch(
                of: competitor, lotCount: lotCount, condition: condition, district: district,
                unitPrice: { branch in
                    // 年式・走行距離・状態は車両ごとの卸相場に反映済み。
                    let faultFactor: Double = switch fault { case .none: 1; case .minor: 0.78; case .major: 0.48; case .immobile: 0.25 }
                    let specialty = branch.marketPolicy.priorityCategories.contains(category) ? 1.05 : 0.94
                    let skill = 0.88 + Double(competitor.procurementAbility) / 1_000
                    return max(10, Int(Double(wholesale) * faultFactor * specialty * skill))
                }
            ) else { return nil }
            return CompetitorOfferBenchmark(competitorID: competitor.id, price: price, quality: condition.quality, category: category, purpose: competitor.branches[index].marketPolicy.targetPurpose)
        }.max(by: { $0.price < $1.price })
    }

    /// 競合の在庫や現金が動いて買えなくなった買取額を、買えるほかの競合の額に替える。いなければ消す。
    private func refreshCompetitorPurchaseOffers() {
        for index in purchaseCases.indices {
            let item = purchaseCases[index]
            guard let offer = item.competitorOffer,
                  let district = stores.first(where: { $0.id == item.storeID }).flatMap({ plot(id: $0.plotID)?.district }) else { continue }
            if let competitor = competitors.first(where: { $0.id == offer.competitorID }),
               competitorPurchaseBranch(
                   of: competitor, lotCount: item.lotCount, condition: item.condition,
                   district: district, unitPrice: { _ in offer.price }
               ) != nil { continue }
            purchaseCases[index].competitorOffer = bestCompetitorPurchaseOffer(
                category: item.category, lotCount: item.lotCount, wholesale: item.appraisedPrice,
                condition: item.condition, fault: item.fault, district: district
            )
        }
    }

    func priceWarResponseCost(_ response: PriceWarResponse, challengeID: UUID) -> Int {
        guard let challenge = priceWarChallenges.first(where: { $0.id == challengeID }) else { return 0 }
        let storeCount = stores.filter { plot(id: $0.plotID)?.district == challenge.district }.count
        switch response {
        case .counterSale: return 80 + storeCount * 25
        case .brandDefense: return 140 + storeCount * 35
        }
    }

    func priceWarCloseAdjustment(in district: DistrictKind) -> Double {
        guard let challenge = activePriceWars.first(where: { $0.district == district }) else { return 0 }
        switch challenge.response {
        case .none: return -0.12 * challenge.intensity
        case .counterSale: return 0.04
        case .brandDefense: return 0.02
        }
    }

    private func competitivePriceFactor(in district: DistrictKind) -> Double {
        guard let response = activePriceWars.first(where: { $0.district == district })?.response else { return 1 }
        return response == .counterSale ? 0.96 : 1
    }

    private func competitiveStoreMarketFactor(in district: DistrictKind) -> Double {
        guard let challenge = activePriceWars.first(where: { $0.district == district }) else { return 1 }
        switch challenge.response {
        case .none: return max(0.76, 1 - challenge.intensity * 0.16)
        case .counterSale: return 1.10
        case .brandDefense: return 1.06
        }
    }

    private func competitiveRivalMarketFactor(_ competitorID: UUID, in district: DistrictKind) -> Double {
        guard let challenge = activePriceWars.first(where: { $0.district == district && $0.competitorID == competitorID }) else { return 1 }
        switch challenge.response {
        case .none: return 1 + challenge.intensity * 0.18
        case .counterSale: return 1.04
        case .brandDefense: return 1.02
        }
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

    /// Keeps the parcel's visible use in lockstep with the store lifecycle.
    /// The primary parcel owns the building or construction site; additional
    /// footprint parcels become engine-aligned display parking.
    private func synchronizeParcelUse(for store: Store) {
        let targetType = store.pendingType ?? store.type
        let isConstruction = store.openingMonthsRemaining != nil
            || store.renovationMonthsRemaining != nil
        for plotID in store.plotIDs {
            guard let index = plots.firstIndex(where: { $0.id == plotID }) else { continue }
            if plotID == store.plotID {
                plots[index].currentUse = isConstruction
                    ? .construction(storeID: store.id, targetAssetID: targetType.cityAssetID)
                    : .playerFacility(storeID: store.id, assetID: store.type.cityAssetID)
            } else {
                plots[index].currentUse = .displayParking(storeID: store.id)
            }
        }
    }

    var gridOccupancyIssues: [GridStoreOccupancyIssue] {
        GridStorePlacementAdapter.validate(
            plots: plots,
            stores: stores,
            map: CityMapDefinition.suihama
        )
    }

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

    /// 創業前でも空き区画なら計画に進めます。ガイドの有無で出店可否は変わりません。
    func canPlanStore(on plot: LandPlot) -> Bool {
        if !stores.isEmpty { return true }
        return isAvailable(plot.occupant) && plot.development == nil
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

    /// 店員は職種能力に応じて週10〜20工数を持つ。販売・仕入の件数表示は
    /// 標準案件2工数で割った目安として残す。
    var employeeWeeklyCaseCapacity: Int { 8 }
    var employeeWeeklyCaseCapacityRange: ClosedRange<Int> { 5...10 }

    func employeeWeeklyCaseCapacity(
        for employee: StoreEmployee,
        assignment: EmployeeAssignment? = nil
    ) -> Int {
        var copy = employee
        if let assignment { copy.assignment = assignment }
        return copy.weeklyWorkCapacity / 2
    }

    func employeeWeeklyWorkCapacity(
        for employee: StoreEmployee,
        assignment: EmployeeAssignment? = nil
    ) -> Int {
        var copy = employee
        if let assignment { copy.assignment = assignment }
        return copy.weeklyWorkCapacity
    }

    func transactionWorkEffort(for category: VehicleCategory) -> Int {
        category.transactionWorkEffort
    }

    func salesWorkEffort(for category: VehicleCategory, includesTradeIn: Bool = false) -> Int {
        transactionWorkEffort(for: category) + (includesTradeIn ? 1 : 0)
    }

    func weeklyOpportunityCapacity(storeID: UUID) -> Int {
        stores.contains(where: { $0.id == storeID }) ? ownerWeeklyWorkCapacity / 2 : 0
    }

    func weeklySalesCapacity(storeID: UUID) -> Int { weeklyOpportunityCapacity(storeID: storeID) }

    func weeklyProcurementCapacity(storeID: UUID) -> Int { weeklyOpportunityCapacity(storeID: storeID) }

    func catalogMarketIndex(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Double {
        let identifierSeed = model.id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let movement = deterministicVariation(seed: (turn / 13) * 97 + identifierSeed)
        let age = max(0, turn - model.launchTurn)
        let newModelLift = age <= 13 ? 1.22 : age <= 39 ? 1.12 : age <= 78 ? 1.05 : 1.0
        let economyEffect: Double
        switch model.category {
        case .suv, .sports, .sedan:
            economyEffect = min(1.35, max(0.65,
                1 + (householdPurchasingPowerIndex - 1) * 0.85
                    + (economicState.consumerConfidenceIndex - 1) * 0.35
            ))
        case .kei, .compact:
            economyEffect = min(1.28, max(0.82,
                1 - (householdPurchasingPowerIndex - 1) * 0.45
            ))
        case .pickup:
            economyEffect = min(1.30, max(0.70,
                1 + (economicState.realActivityIndex - 1) * 0.70
                    + (economicState.creditAvailabilityIndex - 1) * 0.30
            ))
        case .minivan:
            economyEffect = min(1.20, max(0.80,
                1 + (householdPurchasingPowerIndex - 1) * 0.30
            ))
        }
        let newerGenerations = VehicleCatalog.newerGenerationCount(for: model, through: turn)
        let replacementEffect = max(0.70, pow(0.93, Double(newerGenerations)))
        return min(1.85, max(0.38, vehicleDemand(model.category, in: kind) * model.customerDemandIndex * movement * newModelLift * economyEffect * powertrainDemandFactor(for: model, in: kind) * replacementEffect))
    }

    func powertrainDemandFactor(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Double {
        let transition = min(1, max(0, Double(turn) / Double(maxTurns)))
        let fuelSignal = min(1.5, max(-1.0, (gasolinePrice - Self.gasolineBaseline) / 45))
        switch model.powertrain {
        case .electric:
            let infrastructure: Double
            switch kind {
            case .emerging: infrastructure = 1.14
            case .downtown: infrastructure = 1.10
            case .station: infrastructure = 1.06
            case .suburb: infrastructure = 1.00
            case .highway: infrastructure = 0.92
            case .industrial: infrastructure = 0.88
            }
            let commercialPenalty = [.minivan, .pickup].contains(model.category) ? 0.90 + transition * 0.10 : 1.0
            return min(1.85, max(0.48, (0.82 + transition * 0.50 + fuelSignal * 0.30) * infrastructure * commercialPenalty))
        case .hybrid:
            return min(1.45, max(0.78, 1.00 + transition * 0.12 + fuelSignal * 0.16))
        case .gasoline:
            let efficientSegment = [.kei, .compact].contains(model.category) ? 0.08 : 0
            return min(1.32, max(0.55, 1.06 - transition * 0.20 - fuelSignal * 0.22 + efficientSegment))
        case .diesel:
            let workVehicle = [.minivan, .pickup].contains(model.category) ? 0.13 : 0
            return min(1.30, max(0.60, 1.00 - transition * 0.16 - fuelSignal * 0.10 + workVehicle))
        }
    }

    func electricTrendIndex(in kind: DistrictKind) -> Int {
        let electricModels = VehicleCatalog.releasedNewCars(through: turn).filter { $0.isEV && !$0.isRareClassic }
        guard !electricModels.isEmpty else { return 0 }
        let average = electricModels.reduce(0.0) { $0 + powertrainDemandFactor(for: $1, in: kind) } / Double(electricModels.count)
        return Int((average * 100).rounded())
    }

    var usedMarketEVShare: Int {
        let available = VehicleCatalog.available(through: turn).filter { !$0.isRareClassic }
        guard !available.isEmpty else { return 0 }
        return Int((Double(available.filter(\.isEV).count) / Double(available.count) * 100).rounded())
    }

    func usedMarketSupplyFactor(for model: VehicleCatalogEntry) -> Double {
        if model.launchTurn == 0 { return 1 }
        let weeks = turn - model.usedMarketTurn
        guard weeks >= 0 else { return 0 }
        return min(1, 0.12 + Double(weeks) / 56.0)
    }

    private func usedMarketScarcityPriceFactor(for model: VehicleCatalogEntry) -> Double {
        if model.launchTurn == 0 { return 1 }
        let weeks = max(0, turn - model.usedMarketTurn)
        return 1 + max(0, 1 - Double(weeks) / 52.0) * 0.18
    }

    private func normalMarketPressure(_ category: VehicleCategory, in kind: DistrictKind) -> Double {
        let demand = vehicleDemand(category, in: kind)
        let supply = vehicleSupply(category, in: kind)
        let imbalance = demand / max(0.20, supply) - 1
        return min(1.06, max(0.94, 1 + imbalance * 0.08))
    }

    private func catalogGenerationDepreciation(for model: VehicleCatalogEntry) -> Double {
        if model.isRareClassic {
            return 1.0
        }
        let yearsSinceLaunch = Double(max(0, turn - model.launchTurn)) / 48.0
        return max(0.58, pow(0.94, yearsSinceLaunch))
    }

    func catalogWholesalePrice(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Int {
        if model.isRareClassic {
            return max(25, Int(Double(model.baseWholesalePrice) * classicMarketIndex))
        }
        let index = catalogMarketIndex(for: model, in: kind)
        let aging = catalogGenerationDepreciation(for: model)
        let scarcity = usedMarketScarcityPriceFactor(for: model)
        let pressure = normalMarketPressure(model.category, in: kind)
        let wholesale = Int(
            Double(model.baseWholesalePrice)
                * (0.86 + index * 0.14)
                * aging
                * scarcity
                * pressure
        )
        let retail = rawCatalogRetailPrice(
            for: model,
            in: kind,
            index: index,
            aging: aging,
            scarcity: scarcity,
            pressure: pressure
        )
        return max(25, min(wholesale, retail * 80 / 100))
    }

    func catalogRetailPrice(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Int {
        if model.isRareClassic {
            return max(35, Int(Double(model.referenceRetailPrice) * classicMarketIndex))
        }
        let index = catalogMarketIndex(for: model, in: kind)
        let aging = catalogGenerationDepreciation(for: model)
        let scarcity = usedMarketScarcityPriceFactor(for: model)
        let pressure = normalMarketPressure(model.category, in: kind)
        return rawCatalogRetailPrice(
            for: model,
            in: kind,
            index: index,
            aging: aging,
            scarcity: scarcity,
            pressure: pressure
        )
    }

    private func rawCatalogRetailPrice(
        for model: VehicleCatalogEntry,
        in kind: DistrictKind,
        index: Double,
        aging: Double,
        scarcity: Double,
        pressure: Double
    ) -> Int {
        // 軽・コンパクトは高回転型。需要は厚い一方、1台あたりの値付け余地を抑える。
        let volumeSegmentPriceFactor: Double = switch model.category {
        case .kei: 0.92
        case .compact: 0.95
        default: 1.0
        }
        return max(
            35,
            Int(
                Double(model.referenceRetailPrice)
                    * volumeSegmentPriceFactor
                    * (0.78 + index * 0.22)
                    * aging
                    * scarcity
                    * pressure
            )
        )
    }

    func vehicleWholesaleValue(modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality: Double, in kind: DistrictKind) -> Int {
        vehicleMarketValue(modelID: modelID, category: category, modelYear: modelYear, mileage: mileage, quality: quality, in: kind, retail: false)
    }

    func vehicleRetailValue(modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality: Double, in kind: DistrictKind) -> Int {
        vehicleMarketValue(modelID: modelID, category: category, modelYear: modelYear, mileage: mileage, quality: quality, in: kind, retail: true)
    }

    private func trendProcurementPriceFactor(category: VehicleCategory, district: DistrictKind) -> Double {
        segmentTrends.reduce(1.0) { result, trend in
            guard turn >= trend.startTurn + 2,
                  trend.districts.contains(district),
                  trend.categories.contains(category) else { return result }
            let representative = MarketSegmentKey(
                district: district,
                category: category,
                purpose: trend.kind.productKind.customerPurpose,
                productKind: trend.kind.productKind
            )
            let multiplier = trend.multiplier(at: turn)
            guard trend.affects(representative) else { return result }
            return max(result, 1 + max(0, multiplier - 1) * 0.18)
        }
    }

    private func vehicleMarketValue(modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality: Double, in kind: DistrictKind, retail: Bool) -> Int {
        let base: Int
        let model = VehicleCatalog.entry(id: modelID)
        if let model {
            base = retail ? catalogRetailPrice(for: model, in: kind) : catalogWholesalePrice(for: model, in: kind)
        } else {
            base = retail ? Int(Double(category.purchaseCost) * 1.38) : category.purchaseCost
        }
        let age = max(0, year - min(year, modelYear))
        let ageFactor: Double
        let mileageFactor: Double
        if model?.isRareClassic == true {
            ageFactor = 1.0
            mileageFactor = max(0.72, 1.0 - Double(max(0, mileage)) / 500_000.0 * 0.30)
        } else if model?.origin == .imported {
            // 高額輸入車は残価が高い一方、仕入れにも同じ残価を払う。
            ageFactor = max(0.52, pow(0.925, Double(age)))
            mileageFactor = max(0.68, 1.0 - Double(max(0, mileage)) / 300_000.0 * 0.36)
        } else {
            ageFactor = max(0.38, pow(0.91, Double(age)))
            mileageFactor = max(0.56, 1.0 - Double(max(0, mileage)) / 280_000.0 * 0.45)
        }
        let qualityFactor = model?.isRareClassic == true
            ? max(0.54, 0.35 + min(0.90, max(0.35, quality)) * 0.90)
            : max(0.64, 0.42 + min(0.94, max(0.40, quality)) * 0.72)
        let procurementTrend = retail ? 1.0 : trendProcurementPriceFactor(category: category, district: kind)
        return max(retail ? 30 : 22, Int(Double(base) * ageFactor * mileageFactor * qualityFactor * procurementTrend))
    }

    func catalogPriceTrendPercent(for model: VehicleCatalogEntry, in kind: DistrictKind) -> Int {
        let current = catalogRetailPrice(for: model, in: kind)
        return Int(((Double(current) / Double(max(1, model.referenceRetailPrice))) - 1) * 100)
    }

    func inventoryCount(modelID: String, storeID: UUID? = nil) -> Int {
        stores.filter { storeID == nil || $0.id == storeID }.flatMap(\.inventory).filter { $0.modelID == modelID }.reduce(0) { $0 + $1.count }
    }

    func inventoryAgeWeeks(for batch: InventoryBatch) -> Int {
        max(0, turn - batch.acquiredTurn)
    }

    func inventoryAgingValueFactor(for batch: InventoryBatch) -> Double {
        let age = inventoryAgeWeeks(for: batch)
        guard age > 4 else { return 1.0 }
        return max(0.82, 1.0 - Double(age - 4) * 0.004)
    }

    func inventoryFreshnessCloseAdjustment(for batch: InventoryBatch) -> Double {
        let age = inventoryAgeWeeks(for: batch)
        if age <= 2 { return 0.08 }
        if age <= 4 { return 0.04 }
        if age <= 12 { return 0 }
        return -min(0.12, Double(age - 12) * 0.005)
    }

    func inventoryAgeLabel(for batch: InventoryBatch) -> String {
        let age = inventoryAgeWeeks(for: batch)
        if age <= 2 { return "新入荷" }
        if age <= 12 { return "在庫\(age)週" }
        if age <= 25 { return "滞留\(age)週" }
        return "長期在庫\(age)週"
    }

    func marketProductKind(for batch: InventoryBatch) -> MarketProductKind {
        MarketProductKind.resolve(productState: batch.productState, isRareClassic: batch.isRareClassic)
    }

    private func marketProductMatches(actual: MarketProductKind, desired: MarketProductKind) -> Bool {
        switch desired {
        case .standard:
            [.standard, .repaired, .refurbished].contains(actual)
        case .repaired:
            [.repaired, .refurbished].contains(actual)
        case .refurbished:
            actual == .refurbished
        case .camper, .workCargo, .outdoor, .collector, .sportTuned, .welfare, .mobileSales, .kitchenCar:
            actual == desired
        }
    }

    func marketSegmentKey(for batch: InventoryBatch, purpose: CustomerPurpose, district: DistrictKind) -> MarketSegmentKey {
        MarketSegmentKey(
            district: district,
            category: batch.category,
            purpose: purpose,
            productKind: marketProductKind(for: batch)
        )
    }

    func activeTrendMultiplier(for key: MarketSegmentKey, at evaluatedTurn: Int? = nil) -> Double {
        let targetTurn = evaluatedTurn ?? turn
        return segmentTrends.reduce(1.0) { result, trend in
            trend.affects(key) ? max(result, trend.multiplier(at: targetTurn)) : result
        }
    }

    func activeTrendPhaseStrength(for key: MarketSegmentKey, at evaluatedTurn: Int? = nil) -> Double {
        let targetTurn = evaluatedTurn ?? turn
        return segmentTrends.reduce(0.0) { result, trend in
            trend.affects(key) ? max(result, trend.phaseStrength(at: targetTurn)) : result
        }
    }

    func specialtyGradeDemandShares(for key: MarketSegmentKey) -> [SpecialtyProductGrade: Double] {
        guard key.productKind.supportsGrades else { return [:] }
        let strength = activeTrendPhaseStrength(for: key)
        return [
            .low: 0.65 + (0.15 - 0.65) * strength,
            .middle: 0.30 + (0.35 - 0.30) * strength,
            .high: 0.05 + (0.50 - 0.05) * strength
        ]
    }

    private func requestedSpecialtyGrade(for key: MarketSegmentKey, seed: Int) -> SpecialtyProductGrade? {
        guard key.productKind.supportsGrades else { return nil }
        let shares = specialtyGradeDemandShares(for: key)
        let lowShare = shares[.low] ?? 0.65
        let middleShare = shares[.middle] ?? 0.30
        let roll = transactionRoll(seed: seed)
        if roll < lowShare { return .low }
        if roll < lowShare + middleShare { return .middle }
        return .high
    }

    private func gradeMatches(actual: SpecialtyProductGrade?, desired: SpecialtyProductGrade?) -> Bool {
        guard let desired else { return true }
        return (actual ?? .low) >= desired
    }

    private func specialtyPriceCeiling(
        for productKind: MarketProductKind,
        productState: VehicleProductState? = nil,
        grade: SpecialtyProductGrade? = nil
    ) -> Double {
        let stateBase: Double? = switch productState {
        case .sportStreet: 1.45
        case .sportDrift: 1.75
        case .sportCircuit: 2.00
        case .welfareLiftSeat: 1.30
        case .welfareWheelchair: 1.60
        case .mobileSales: 1.45
        case .kitchenCar: 1.90
        default: nil
        }
        if let stateBase {
            return stateBase * (grade ?? .low).priceCeilingMultiplier
        }
        let base: Double = switch productKind {
        case .standard: 1.10
        case .repaired: 1.30
        case .refurbished: 1.75
        case .camper: 2.00
        case .workCargo: 1.55
        case .outdoor: 1.60
        case .collector: 2.20
        case .sportTuned: 2.00
        case .welfare: 1.60
        case .mobileSales: 1.45
        case .kitchenCar: 1.90
        }
        return base * (productKind.supportsGrades ? (grade ?? .low).priceCeilingMultiplier : 1)
    }

    private func specialtyReferenceRetail(for model: VehicleCatalogEntry) -> Double {
        Double(model.referenceRetailPrice) * (model.isRareClassic ? classicMarketIndex : 1)
    }

    func specialtyReadiness(for store: Store, productKind: MarketProductKind) -> Double {
        guard productKind.isNiche else { return 1 }
        let categories = Set(nicheCategories(for: productKind))
        let policyPurpose = productKind != .collector
            && store.marketPolicy.targetPurpose == productKind.customerPurpose
        let categoryFit = !store.marketPolicy.priorityCategories.isDisjoint(with: categories)
        let project = brandProjectKind(for: productKind)
        let facilityReady = project.usesCustomizationBay
            ? store.facilities.contains(.customWorkshop)
            : store.facilities.contains(.serviceWorkshop)
        let staffReady = store.employees.contains { $0.assignment == .service }
        let expertise = min(1, (store.expertise.project(project) + companyExpertise.project(project) * 0.25) / 50)
        let recognition = Double(specialtyBrandProfile(for: store, productKind: productKind).recognition) / 100
        return min(1,
            (policyPurpose ? 0.25 : 0)
            + (categoryFit ? 0.15 : 0)
            + (facilityReady ? 0.20 : 0)
            + (staffReady ? 0.10 : 0)
            + expertise * 0.20
            + recognition * 0.10
        )
    }

    private func segmentWillingnessFactor(
        for key: MarketSegmentKey,
        store: Store? = nil,
        productState: VehicleProductState? = nil,
        grade: SpecialtyProductGrade? = nil
    ) -> Double {
        let normalizedTrend = activeTrendPhaseStrength(for: key)
        let readiness = store.map { specialtyReadiness(for: $0, productKind: key.productKind) } ?? 0.65
        let ceiling = specialtyPriceCeiling(for: key.productKind, productState: productState, grade: grade)
        return 1 + (ceiling - 1) * normalizedTrend * readiness
    }

    func specialtyMarketFactor(for batch: InventoryBatch, in district: DistrictKind) -> Double {
        let productFactor: Double
        switch batch.productState {
        case .stock: productFactor = 1.0
        case .serviced: productFactor = 1.02
        case .repaired: productFactor = 1.04
        case .refurbished: productFactor = batch.isRareClassic ? 1.32 : 1.08
        case .camper, .workCargo, .outdoor,
             .sportStreet, .sportDrift, .sportCircuit,
             .welfareLiftSeat, .welfareWheelchair,
             .mobileSales, .kitchenCar:
            // 用途改装の価値は来店客の用途と一致した時にのみ上乗せする。
            productFactor = 1.0
        }
        let districtFactor: Double
        if batch.isRareClassic {
            switch district {
            case .emerging: districtFactor = 1.18
            case .downtown: districtFactor = 1.14
            case .industrial, .highway: districtFactor = 1.02
            case .suburb: districtFactor = 0.88
            case .station: districtFactor = 0.82
            }
        } else {
            districtFactor = 1.0
        }
        return productFactor * districtFactor
    }

    func productPurposeValueFactor(for batch: InventoryBatch, purpose: CustomerPurpose) -> Double {
        switch batch.productState {
        case .camper: return purpose == .camper ? 1.30 : 0.85
        case .workCargo: return [.work, .corporate].contains(purpose) ? 1.22 : 0.90
        case .outdoor: return purpose == .outdoor ? 1.15 : 0.95
        case .sportStreet, .sportDrift, .sportCircuit: return purpose == .performance ? 1.0 : 0.70
        case .welfareLiftSeat, .welfareWheelchair: return purpose == .welfare ? 1.0 : 0.78
        case .mobileSales, .kitchenCar: return purpose == .mobileBusiness ? 1.0 : 0.72
        default: return 1.0
        }
    }

    func productizationMarketValueAddition(for batch: InventoryBatch) -> Int {
        let recoveryRate: Double = switch batch.productState {
        case .stock: 0
        case .serviced: 0.30
        case .repaired: 0.50
        case .refurbished: 0.65
        case .camper, .workCargo, .outdoor,
             .sportStreet, .sportDrift, .sportCircuit,
             .welfareLiftSeat, .welfareWheelchair,
             .mobileSales, .kitchenCar:
            // 用途改装はまず架装費を全額回収する。付加価値による粗利の増加は
            // customizationValueSupportedPrice で、改造前の車両粗利を基準に加える。
            1.0
        }
        return Int((Double(batch.valueAddedInvestment) * recoveryRate).rounded())
    }

    private func customizationValueSupportedPrice(
        for batch: InventoryBatch,
        baseVehiclePrice: Int
    ) -> Int? {
        guard batch.valueAddedInvestment > 0 else { return nil }
        switch batch.productState {
        case .camper, .workCargo, .outdoor,
             .sportStreet, .sportDrift, .sportCircuit,
             .welfareLiftSeat, .welfareWheelchair,
             .mobileSales, .kitchenCar:
            break
        case .stock, .serviced, .repaired, .refurbished:
            return nil
        }

        let originalVehicleCost = max(0, batch.averageCost - batch.valueAddedInvestment)
        let baseGrossProfit = max(0, baseVehiclePrice - originalVehicleCost)
        let grade = batch.productGrade ?? .low
        let valueAddedProfit = max(
            5,
            max(
                Int((Double(baseGrossProfit) * grade.customizationBaseGrossProfitGrowthRate).rounded()),
                Int((Double(batch.valueAddedInvestment) * grade.customizationInvestmentMarginRate).rounded())
            )
        )
        return baseVehiclePrice + batch.valueAddedInvestment + valueAddedProfit
    }

    func specialtyCloseAdjustment(for batch: InventoryBatch, purpose: CustomerPurpose, in district: DistrictKind) -> Double {
        if let productPurpose = batch.productState.purpose {
            let matches = productPurpose == purpose || (productPurpose == .work && purpose == .corporate)
            return matches ? 0.14 : -0.18
        }
        if batch.isRareClassic {
            switch district {
            case .emerging: return 0.10
            case .downtown: return 0.07
            case .industrial, .highway: return -0.02
            case .suburb: return -0.16
            case .station: return -0.22
            }
        }
        return 0
    }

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

    /// 社員運用の店で、店員が1週間に接客へ回せる工数。店長は決まった仕事の残りで手伝う。
    private func staffSalesWorkCapacity(of store: Store) -> Int {
        guard store.salesControlMode == .employee else { return 0 }
        return store.employees.reduce(0) { total, employee in
            switch employee.assignment {
            case .sales: total + employee.weeklyWorkCapacity
            case .manager: total + employee.weeklyWorkCapacity - ManagerDuty.routineEffort
            default: total
            }
        }
    }

    func fourWeekForecast(for storeID: UUID) -> FourWeekForecast? {
        guard let store = stores.first(where: { $0.id == storeID }),
              store.isOperational,
              let plot = plot(id: store.plotID) else { return nil }
        let discount = store.inventorySaleCampaign?.tier.discountRate ?? 0
        let currentQuotes = store.inventory.compactMap { batch -> (batch: InventoryBatch, price: Int, margin: Int, count: Int, effort: Int)? in
            guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved else { return nil }
            let quote = saleQuote(for: batch, store: store, district: plot.district)
            let price = Int(Double(quote.price) * (1 - discount))
            return (batch, price, price - batch.averageCost, batch.count, salesWorkEffort(for: batch.category))
        }
        let incoming = inboundShipments.filter { $0.storeID == storeID }
        let currentUnits = currentQuotes.reduce(0) { $0 + $1.count }
        let sellableUnits = currentUnits + incoming.reduce(0) { $0 + $1.count }
        let normalDemand = marketEntrant(store).map {
            expectedWeeklyVisits(to: $0, among: operatingEntrants) { Double(weeklyBuyerPool(in: $0)) }
        } ?? 0
        let fourWeekDemand = store.buyerArrivalsThisWeek + Int((normalDemand * 3).rounded())
        let incomingUnits = incoming.reduce(0) { $0 + $1.count }
        let forecastUnits = currentUnits + incomingUnits
        let forecastEffort = currentQuotes.reduce(0) { $0 + $1.effort * $1.count }
            + incoming.reduce(0) { $0 + salesWorkEffort(for: $1.category) * $1.count }
        let averageSalesEffort = forecastUnits > 0
            ? Double(forecastEffort) / Double(forecastUnits)
            : Double(salesWorkEffort(for: recommendedCategories(for: plot.district).first ?? .compact))
        let automaticSalesWorkCapacity = staffSalesWorkCapacity(of: store)
        // オーナーの工数は全店で共有。営業枠は商談数を制限し、成約はその一部だけ。
        let ownerShare = Double(ownerWeeklyWorkCapacity) / Double(max(1, stores.filter(\.isOperational).count))
        let weeklySalesWorkCapacity = ownerShare + Double(automaticSalesWorkCapacity)
        let fourWeekCapacity = Int(weeklySalesWorkCapacity * 4 / max(1, averageSalesEffort))
        let meetings = min(fourWeekDemand, fourWeekCapacity)

        // 今週の客層と在庫の相性を、小標本では中立の見込みに寄せて使う。
        let leads = buyerLeads.lazy.filter { $0.storeID == storeID }.prefix(16)
        var coverage = 0.0
        var observations = 0
        for lead in leads where !currentQuotes.isEmpty {
            var best = 0.0
            for quote in currentQuotes {
                let payment = quote.price - (lead.tradeInVehicle?.appraisedValue ?? 0)
                let budget = budgetAcceptance(payment: payment, lead: lead)
                if budget <= best { continue }
                best = max(best, budget * vehicleAcceptance(lead: lead, batch: quote.batch).factor)
                if best >= 1 { break }
            }
            coverage += best
            observations += 1
        }
        let fit = (coverage + 4 * 0.40) / Double(observations + 4)
        let skillLift = employeeSalesCloseAdjustment(for: storeID)
        let pricing = (1 - store.priceIndex) + (store.inventorySaleCampaign?.tier.closeBonus ?? 0)
        let conversion = min(0.90, max(0.30, 0.64 + skillLift + pricing + (store.reputation - 0.65) * 0.10))
        let closeLow = max(0, fit * conversion - 0.08)
        let closeHigh = min(0.93, fit * conversion + 0.10)
        let salesLow = min(sellableUnits, Int((Double(meetings) * closeLow).rounded(.down)))
        let salesHigh = min(sellableUnits, Int((Double(meetings) * closeHigh).rounded(.up)))

        let fallbackPrice = Int(Double((recommendedCategories(for: plot.district).first ?? .compact).purchaseCost) * 1.35)
        let fallbackMargin = max(10, fallbackPrice / 5)
        let currentPriceTotal = currentQuotes.reduce(0) { $0 + $1.price * $1.count }
        let currentMarginTotal = currentQuotes.reduce(0) { $0 + $1.margin * $1.count }
        let incomingPriceTotal = incoming.reduce(0) { total, shipment in
            let estimatedPrice = max(shipment.unitCost + 8, Int(Double(shipment.unitCost) * 1.30))
            return total + estimatedPrice * shipment.count
        }
        let incomingMarginTotal = incoming.reduce(0) { total, shipment in
            let estimatedPrice = max(shipment.unitCost + 8, Int(Double(shipment.unitCost) * 1.30))
            return total + (estimatedPrice - shipment.unitCost) * shipment.count
        }
        let pricedUnits = currentUnits + incomingUnits
        let averagePrice = pricedUnits > 0 ? (currentPriceTotal + incomingPriceTotal) / pricedUnits : fallbackPrice
        let averageMargin = pricedUnits > 0 ? (currentMarginTotal + incomingMarginTotal) / pricedUnits : fallbackMargin
        let grossProfitLow = salesLow * averageMargin
        let grossProfitHigh = salesHigh * averageMargin
        let monthlyRent = store.acquisition == .lease
            ? store.leaseContracts.reduce(0) { $0 + $1.monthlyRent }
            : 0
        let fourWeekCashExpenses = monthlyPersonnelCost(for: store) + monthlyRent + store.advertising + store.overheadMonthlyCost
        let fourWeekDepreciation = (store.type.buildCost + store.facilityInvestment) / 240
        let fourWeekOperatingExpenses = fourWeekCashExpenses + fourWeekDepreciation
        let serviceGrossProfit = expectedServiceGrossProfit(for: store, weeks: 4)
        let operatingProfitLow = grossProfitLow + serviceGrossProfit - fourWeekOperatingExpenses
        let operatingProfitHigh = grossProfitHigh + serviceGrossProfit - fourWeekOperatingExpenses
        let endingCashLow = cash + salesLow * averagePrice + serviceGrossProfit - fourWeekCashExpenses
        let endingCashHigh = cash + salesHigh * averagePrice + serviceGrossProfit - fourWeekCashExpenses
        let inventoryCapital = store.inventory.reduce(0) { $0 + $1.averageCost * $1.count }
            + incoming.reduce(0) { $0 + $1.unitCost * $1.count }
        let estimatedInventoryMarketValue = currentPriceTotal + incomingPriceTotal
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
            endingCashLow: endingCashLow,
            endingCashHigh: endingCashHigh,
            inventoryCapital: inventoryCapital,
            estimatedInventoryMarketValue: estimatedInventoryMarketValue,
            bottleneck: bottleneck
        )
    }

    var companyFourWeekForecast: FourWeekForecast {
        let forecasts = stores.compactMap { fourWeekForecast(for: $0.id) }
        let salesLow = forecasts.reduce(0) { $0 + $1.salesLow }
        let salesHigh = forecasts.reduce(0) { $0 + $1.salesHigh }
        let grossLow = forecasts.reduce(0) { $0 + $1.grossProfitLow }
        let grossHigh = forecasts.reduce(0) { $0 + $1.grossProfitHigh }
        let interest = weeklyInterestExpense * 4
        let profitLow = forecasts.reduce(0) { $0 + $1.operatingProfitLow } - interest
        let profitHigh = forecasts.reduce(0) { $0 + $1.operatingProfitHigh } - interest
        let cashDeltaLow = forecasts.reduce(0) { $0 + ($1.endingCashLow - cash) } - interest
        let cashDeltaHigh = forecasts.reduce(0) { $0 + ($1.endingCashHigh - cash) } - interest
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
            endingCashLow: cash + cashDeltaLow,
            endingCashHigh: cash + cashDeltaHigh,
            inventoryCapital: inventoryCapital,
            estimatedInventoryMarketValue: marketValue,
            bottleneck: bottleneck
        )
    }

    func remainingWeeklyOpportunities(storeID: UUID) -> Int {
        remainingWeeklySalesOpportunities(storeID: storeID)
    }

    func remainingWeeklySalesOpportunities(storeID: UUID) -> Int {
        stores.contains(where: { $0.id == storeID }) ? ownerRemainingWorkEffort / 2 : 0
    }

    func remainingWeeklyProcurementOpportunities(storeID: UUID) -> Int {
        stores.contains(where: { $0.id == storeID }) ? ownerRemainingWorkEffort : 0
    }

    func buyerLeads(for storeID: UUID) -> [BuyerLead] {
        buyerLeads.filter { $0.storeID == storeID }
    }

    func customerTrafficFactors(for store: Store) -> [ResultCause] {
        guard let plot = plot(id: store.plotID) else { return [] }
        let district = district(for: plot)
        let stocked = store.inventory.filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }
        let inventoryDemand = stocked.isEmpty ? 0.45 : stocked.reduce(0.0) {
            $0 + (district.demands[$1.category] ?? 0.55)
        } / Double(stocked.count)
        let location = plot.visibility * plot.access * plot.traffic
        let advertisingLift = min(0.42, Double(store.advertising) / 520.0)
        return [
            ResultCause("日経平均 \(nikkeiAverageYen.formatted())円", (economicIndex - 1) * 5.0),
            ResultCause("中古車需要 \(marketDemandPercentage)%", (marketDemandIndex - 1) * 5.0),
            ResultCause("地域人口 \(district.population.formatted())人", (Double(district.population) / 70_000.0 - 1) * 3.0),
            ResultCause("販売客の口コミ", (store.customerReviewAttraction(for: .buyer) - 1) * 8.0),
            ResultCause("立地・交通", (location - 1) * 3.0),
            ResultCause("広告・認知", (advertisingLift - 0.15) * 3.0),
            ResultCause(stocked.isEmpty ? "希望車種の在庫なし" : "地域需要と在庫", (inventoryDemand - 1) * 4.0),
            ResultCause("近隣競争", (marketShare(for: store) - 0.5) * 5.0)
        ]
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

    // 比較だけで終える客もいる。競合がいない地区でも全員が来店するわけではない。
    private let deferredVisitWeight = 0.35

    /// 商圏で客を取り合う自社の店。投資の試算では、仮の店や仮の在庫台数も同じ計算に載せる。
    private struct MarketEntrant {
        let store: Store
        let plot: LandPlot
        let displayedStock: Int
    }

    private func marketEntrant(_ store: Store, displayedStock: Int? = nil) -> MarketEntrant? {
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

    /// 品ぞろえの集客倍率。10台までは等倍で、増やすほど伸びは小さくなる（35台で約1.34倍、70台で約1.52倍）。
    private func assortmentAttraction(displayedStock count: Int) -> Double {
        1 + 0.60 * (1 - exp(-Double(max(0, count - 10)) / 30))
    }

    /// 離れた地区の客に候補として見てもらえる度合い。30台を超えると広がり、60台で頭打ち。
    private func wideAreaReach(displayedStock count: Int) -> Double {
        0.22 * min(1, Double(max(0, count - 30)) / 30)
    }

    private func visitWeight(of entrant: MarketEntrant, in kind: DistrictKind) -> Double {
        let reach = entrant.plot.district == kind ? 1 : wideAreaReach(displayedStock: entrant.displayedStock)
        guard reach > 0 else { return 0 }
        return storeMarketWeight(entrant, for: kind) * reach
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

    /// 商圏の計算上の来客のうち、実際に来店する割合。希望の車がない客や口コミを見てやめる客がいる。
    /// バランス検証の1年目の記録では、在庫10台前後の店で0.41〜0.67（地区ごとの平均）だった。
    private let visitRealization = 0.5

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
            ) * visitRealization
        )
    }

    private func totalMarketWeight(in kind: DistrictKind, among entrants: [MarketEntrant]? = nil) -> Double {
        let playerWeight = (entrants ?? operatingEntrants).reduce(0.0) { $0 + visitWeight(of: $1, in: kind) }
        let rivalWeight = competitors.reduce(0.0) { result, competitor in
            result + competitor.plotIDs.compactMap { plot(id: $0) }.filter { $0.district == kind }.reduce(0.0) {
                $0 + competitorMarketWeight(competitor, plot: $1)
            }
        }
        return playerWeight + rivalWeight + deferredVisitWeight
    }

    private func storeMarketWeight(_ entrant: MarketEntrant, for kind: DistrictKind) -> Double {
        let store = entrant.store
        let plot = entrant.plot
        let district = districts.first(where: { $0.kind == kind }) ?? district(for: plot)
        let inventoryFit = demandFit(store: store, district: district)
            * assortmentAttraction(displayedStock: entrant.displayedStock)
        let location = plot.visibility * plot.access * plot.traffic
        let campaign = store.inventorySaleCampaign?.tier.trafficMultiplier ?? 1
        let marketing = advertisingAttractionFactor(store.advertising)
            * employeeMarketingEfficiency(for: store.id, buyers: true)
        let priceAppeal = 1 - (store.priceIndex - 1) * 1.35
        let reviews = store.customerReviewAttraction(for: .buyer)
        return max(0.08, inventoryFit * facilityMarketFactor(store) * location * marketing * campaign * priceAppeal * reviews * competitiveStoreMarketFactor(in: plot.district))
    }

    private func competitorMarketWeight(_ competitor: Competitor, plot: LandPlot) -> Double {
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

    func estimatedSales(for plot: LandPlot, type: StoreType = .standard, marketPolicy: StoreMarketPolicy = StoreMarketPolicy()) -> ClosedRange<Int> {
        if let existing = store(at: plot.id) {
            let mid = max(1, Int(Double(weeklyBuyerPool(in: plot.district) * 4) * marketShare(for: existing)))
            return max(1, Int(Double(mid) * 0.78))...max(2, Int(Double(mid) * 1.18))
        }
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
        let share = candidateWeight / max(0.01, totalMarketWeight(in: plot.district) + candidateWeight)
        let mid = max(1, Int(Double(weeklyBuyerPool(in: plot.district) * 4) * share))
        return max(1, Int(Double(mid) * 0.78))...max(2, Int(Double(mid) * 1.18))
    }

    /// 競合がこの地区で直近4週に売った台数の推定。調査担当の能力が高いほど幅が狭まる。
    func competitorFourWeekSales(_ competitor: Competitor, in kind: DistrictKind) -> ClosedRange<Int>? {
        let weeks = min(4, turn)
        guard weeks > 0 else { return nil }
        let sold = competitor.segmentRecords.reduce(0) { total, item in
            guard item.key.district == kind else { return total }
            return total + item.value.reduce(0) {
                (turn - weeks..<turn).contains($1.turn) ? $0 + $1.competitorSales : $0
            }
        }
        return competitorEstimateRange(value: sold * 4 / weeks, storeID: leadResearchStoreID, seed: competitor.name.count + 31)
    }

    /// 市場調査がもっとも正確な店。全社の投資判断と競合の推定に使う。
    var leadResearchStoreID: UUID? {
        stores.min { marketForecastErrorRate(for: $0.id) < marketForecastErrorRate(for: $1.id) }?.id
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
        let present = planningEntrants
        let rent = mode == .lease ? footprint.reduce(0) { $0 + $1.monthlyRent } : 0
        let salesperson = hiresSalesperson ? salespersonOutlook : (salary: 0, capacity: 0)
        let manager = hiresManager ? managerOutlook : (salary: 0, capacity: 0)
        let unmanaged = stores.filter { $0.manager == nil }.count
        let addedOversight = hiresManager
            ? 0 : Self.oversightEffort(unmanagedStores: unmanaged + 1) - Self.oversightEffort(unmanagedStores: unmanaged)
        return growthForecast(
            investment: totalBuildCost(for: footprint, type: type, mode: mode),
            weeks: type.constructionMonths,
            premisesCost: Int((Double(type.monthlyFixedCost) * economicCostMultipliers.storeOverhead).rounded()) + rent,
            addedStock: stock,
            payroll: salesperson.salary + manager.salary,
            addedCapacity: salesperson.capacity + manager.capacity - addedOversight,
            present: present,
            before: present,
            after: present + [MarketEntrant(store: store, plot: plot, displayedStock: stock)]
        )
    }

    /// 大型化の効果は、今の広さで展示枠を埋めきった場合との差で測る。
    /// 改装しなくても在庫を増やすだけで得られる分は、投資の成果に数えない。
    func expansionForecast(
        storeID: UUID,
        to type: StoreType,
        stock: Int,
        hiresSalesperson: Bool
    ) -> GrowthForecast? {
        guard let quote = renovationQuote(for: storeID, to: type), quote.obstacle == nil else { return nil }
        let present = planningEntrants
        guard let index = present.firstIndex(where: { $0.store.id == storeID }) else { return nil }
        let current = present[index]
        var store = current.store
        if current.displayedStock == 0, stock > 0 {
            store.inventory = assumedInventory(in: current.plot.district, count: stock)
        }
        var before = present
        before[index] = MarketEntrant(store: store, plot: current.plot, displayedStock: min(stock, store.type.capacity))
        var after = present
        after[index] = MarketEntrant(store: store, plot: current.plot, displayedStock: stock)
        let salesperson = hiresSalesperson ? salespersonOutlook : (salary: 0, capacity: 0)
        return growthForecast(
            investment: quote.cost,
            weeks: quote.weeks,
            premisesCost: quote.monthlyCostIncrease,
            addedStock: max(0, stock - current.displayedStock),
            payroll: salesperson.salary,
            addedCapacity: salesperson.capacity,
            present: present,
            before: before,
            after: after
        )
    }

    /// なじみの店で買い替える客の、成約率の上乗せ。
    private static let returningCustomerCloseBonus = 0.10
    /// 買い替えに来た固定客1組あたりの成約率。希望の車が店頭にない場合も含めた目安。
    private static let returningCustomerCloseRate = 0.40

    /// 専門の車を求める来店客1組あたりの成約率。希望の車種や仕上げの在庫がない場合も含めた目安。
    private static let specialtyCloseRate = 0.30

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
            drawCustomizationOrder(for: product, from: pool, store: certified, district: district, seed: 23_123 + $0 * 97)
        }
        let orderGross = draws.reduce(0) { $0 + $1.terms.revenue - $1.terms.cost } / draws.count
        let averageWork = Double(draws.reduce(0) { $0 + $1.terms.work }) / Double(draws.count)
        // 1件に投入できるのは週20工数まで。
        let averageWeeks = draws.reduce(0.0) {
            $0 + (Double($1.terms.work) / 20).rounded(.up) + Double($1.kind.completionInspectionWeeks)
        } / Double(draws.count)
        let nicheBuyers = typicalWeeklyBuyers(in: district)
            * shop.productKinds.reduce(0.0) { $0 + baseNicheDemandShare(for: $1, in: district) }
        let visitShare = visitShare(for: store, in: district)

        func outlook(_ store: Store, tier: Int, stock: Int) -> (orders: Double, sales: Double, isShorthanded: Bool) {
            // 用途が合い、専門の車が並ぶ店ほど選ばれやすい。客の行き先を決める計算と同じ倍率。
            let appeal = 1.18 * (1 + min(0.60, Double(stock) * 0.16))
            let localBuyers = nicheBuyers * visitShare * appeal / (1 + visitShare * (appeal - 1))
            let sales = min(
                Double(stock),
                (localBuyers + Double(tier)) * 4 * (Self.specialtyCloseRate + shop.closeBonus(tier: tier))
            )
            let readiness = specialtyReadiness(for: store, productKind: product)
            guard store.facilities.contains(shop.facility), readiness >= 0.50,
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
        let retail = retailGrossPerCar
        // 改装車は普通の車の粗利に、仕上げに応じた上乗せがつく。旧車は市場価格の幅で見積もる。
        let saleGross = shop == .classic
            ? Int(baseCost * segmentMarginRate(for: product))
            : Int(Double(retail.amount) * 1.14)
        func gross(_ outlook: (orders: Double, sales: Double, isShorthanded: Bool)) -> Double {
            outlook.orders * Double(orderGross) + outlook.sales * Double(saleGross)
        }

        let now = outlook(store, tier: progress.tier, stock: displayed)
        let beforeCertification = outlook(prepared, tier: progress.tier, stock: stock)
        let planned = outlook(certified, tier: max(1, progress.tier), stock: stock)
        let addedJobs = max(0, planned.orders + planned.sales - now.orders - now.sales)
        let addedGross = gross(planned) - gross(now)
        let needsFacility = !store.facilities.contains(shop.facility)
        let addedStock = max(0, stock - displayed)
        let present = planningEntrants
        let visitors = present.reduce(0.0) {
            $0 + expectedWeeklyVisits(to: $1, among: present, pool: typicalWeeklyBuyers)
        } * visitRealization
        let growth = GrowthForecast(
            investment: needsFacility ? shop.facility.installationCost : 0,
            weeks: 0,
            addedStock: addedStock,
            addedStockCost: Int(Double(addedStock) * baseCost * segmentCapitalMultiplier(for: product)),
            premisesCost: needsFacility ? shop.facility.monthlyCost : 0,
            payroll: hired * (technician?.monthlySalary ?? 0),
            grossPerCar: addedJobs > 0 ? Int((addedGross / addedJobs).rounded()) : orderGross,
            usesRecordedGross: retail.isRecorded,
            weeklyVisitorsBefore: visitors,
            weeklyVisitorsAfter: visitors + Double(max(1, progress.tier) - progress.tier),
            addedMonthlySales: addedJobs,
            stockOnlySales: 0,
            errorRate: min(0.60, (leadResearchStoreID.map(marketForecastErrorRate(for:)) ?? 0.25) * 2),
            lacksSalesCapacity: planned.isShorthanded
        )
        return SpecialtyForecast(
            growth: growth,
            monthlyOrders: planned.orders,
            orderGross: orderGross,
            monthlySales: planned.sales,
            saleGross: saleGross,
            gainBeforeCertification: Int((gross(beforeCertification) - gross(now)).rounded()) - growth.monthlyCostIncrease,
            weeksToCertification: weeksToCertification(
                progress,
                recentSales: shop.productKinds.map { specialtyBrandProfile(for: store, productKind: $0).recentSales }.max() ?? 0,
                weeklyOrders: beforeCertification.orders / 4,
                weeklySales: beforeCertification.sales / 4
            )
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

        let retail = retailGrossPerCar
        let pace = weeklySalesPace(of: store)
        let now = afterServiceOutlook(for: store, weeklySales: pace, grossPerSale: retail.amount)
        let next = afterServiceOutlook(for: planned, weeklySales: pace, grossPerSale: retail.amount)
        let gains = zip(next, now).map { $0.gross - $1.gross }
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
        let premisesCost = planned.overheadMonthlyCost - store.overheadMonthlyCost
        let customers = average(next) { $0.customers }
        let tickets = averageTickets(at: store, handled: planned.handlesInspections)
        let checkupShare = planned.handlesInspections ? 1 - pow(1 - care.checkupRate, Double(ServiceCustomer.checkupLeads.count)) : 0
        let growth = GrowthForecast(
            investment: needsWorkshop ? StoreFacility.serviceWorkshop.installationCost : 0,
            weeks: 0,
            addedStock: 0,
            addedStockCost: 0,
            premisesCost: premisesCost,
            payroll: payroll,
            grossPerCar: abs(addedJobs) > 0.01 ? Int((addedGross / addedJobs).rounded()) : 0,
            usesRecordedGross: retail.isRecorded,
            weeklyVisitorsBefore: 0,
            weeklyVisitorsAfter: 0,
            addedMonthlySales: addedJobs,
            stockOnlySales: 0,
            errorRate: min(0.60, (leadResearchStoreID.map(marketForecastErrorRate(for:)) ?? 0.25) * 2),
            lacksSalesCapacity: planned.handlesInspections && average(next) { $0.outsourcedInspections } > 0.25,
            grossByMonth: gains
        )
        return AfterServiceForecast(
            growth: growth,
            years: (1...5).map { year in
                let months = (year - 1) * 12..<year * 12
                return .init(
                    year: year,
                    customers: Int(next[year * 12 - 1].customers.rounded()),
                    gross: Int((next[months].reduce(0) { $0 + $1.gross } / 12).rounded()),
                    addedGross: Int((gains[months].reduce(0, +) / 12).rounded())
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
            breakEvenCustomers: addedGross > 0 && customers > 0
                ? Int((Double(premisesCost + payroll) / (addedGross / customers)).rounded(.up)) : nil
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
        return Double(results.reduce(4) { $0 + $1.sales }) / Double(results.count + 4)
    }

    private func afterServiceOutlook(for store: Store, weeklySales: Double, grossPerSale: Int) -> [AfterServiceMonth] {
        let interval = ServiceCustomer.inspectionInterval
        let remaining = ServiceCustomer.remainingInspection
        let rates = ServiceCustomer.replacementRates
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
                    let replaced = returned * rates[level] * Self.returningCustomerCloseRate
                    month.replacementSales += replaced
                    sales += replaced
                    guard handled else { continue }
                    for lead in ServiceCustomer.checkupLeads {
                        let first = waiting[level][lead] * checkupRate
                        checkups += first + checked[level][lead] * checkupRate
                        waiting[level][lead] -= first
                        checked[level][lead] += first
                    }
                }
                let inspections = inspected.reduce(0, +)
                let inHouse = min(inspections, max(0, labor - checkups) / 2)
                month.inspections += inHouse
                month.outsourcedInspections += inspections - inHouse
                month.checkups += checkups
                month.gross += inHouse * tickets.inspection
                    + (inspections - inHouse) * Double(ServiceTicket.referralFee)
                    + checkups * tickets.checkup
                for level in rates.indices {
                    waiting[min(level + 1, rates.count - 1)][interval] += inspected[level]
                }
                for week in remaining { waiting[0][week] += sales / Double(remaining.count) }
            }
            month.gross += month.replacementSales * Double(grossPerSale)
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
        // 内製1件で店の技術が2、会社の技術が2の4分の1だけ伸びる。販売する車の改装も数える。
        let weeklyProjects = weeklyOrders + weeklySales
        func salesPoints(after week: Int) -> Double {
            let kept = Double(recentSales) * max(0, 1 - Double(week) / 12)
            return min(25, (kept + weeklySales * Double(min(12, week))) * 2.5)
        }
        return (1...96).first { week in
            let projects = weeklyProjects * Double(week)
            let sales = weeklySales * Double(week)
            let recognition = projects * 2.5 * 0.35 + salesPoints(after: week) - salesPoints(after: 0)
            return projects >= remaining(.projects) && projects * 2.5 >= remaining(.expertise)
                && sales >= remaining(.sales) && recognition >= remaining(.recognition)
        }
    }

    /// 今週の求人で整備の腕がもっとも良い人を、整備担当にした場合の姿。
    private var technicianOutlook: StoreEmployee? {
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

    /// 採用候補の平均から見た、販売担当1名分の月給と週の工数。
    private var salespersonOutlook: (salary: Int, capacity: Int) {
        let candidates = stores.first.map { employeeCandidates(for: $0.id) } ?? []
        guard !candidates.isEmpty else { return (0, 0) }
        return (
            candidates.reduce(0) { $0 + $1.monthlySalary } / candidates.count,
            candidates.reduce(0) { $0 + employeeWeeklyWorkCapacity(for: $1, assignment: .sales) } / candidates.count
        )
    }

    /// 今週の求人で統率がもっとも高い人を店長にした場合の、手当込みの月給と接客に回せる工数。
    var managerOutlook: (salary: Int, capacity: Int) {
        guard var manager = stores.first.flatMap({
            employeeCandidates(for: $0.id).max { $0.managementSkill < $1.managementSkill }
        }) else { return (0, 0) }
        manager.assignment = .manager
        return (manager.monthlyPay, manager.weeklyWorkCapacity - ManagerDuty.routineEffort)
    }

    /// 地区で売れ筋の3車種をそろえた想定在庫。
    private func assumedInventory(in kind: DistrictKind, count: Int) -> [InventoryBatch] {
        let categories = recommendedCategories(for: kind).prefix(3)
        return categories.enumerated().compactMap { offset, category in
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
            return marketEntrant(opened)
        }
    }

    /// 来店1人あたりの成約率。直近12週の実績に、標準の18%を4週分混ぜて振れを抑える。
    private func visitCloseRate(for storeID: UUID?, weeklyVisits: Double) -> Double {
        let standard = 0.18
        guard weeklyVisits > 0 else { return standard }
        let results = reports.prefix(12).flatMap { report in
            report.storeResults.filter {
                (storeID == nil || $0.storeID == storeID) && ($0.revenue != 0 || $0.operatingProfit != 0)
            }
        }
        let storeCount = storeID == nil ? max(1, stores.filter(\.isOperational).count) : 1
        let weeks = Double(results.count) / Double(storeCount)
        let sales = Double(results.reduce(0) { $0 + $1.sales })
        let rate = (sales + standard * weeklyVisits * 4) / (weeklyVisits * (weeks + 4))
        return min(0.60, max(0.08, rate))
    }

    /// 店頭での1台あたり粗利。直近12週に3台以上売れていれば実績、なければ在庫の売値から見積もる。
    private var retailGrossPerCar: (amount: Int, isRecorded: Bool) {
        let gross = reports.prefix(12).flatMap(\.vehicleTransactions).compactMap { record -> (count: Int, gross: Int)? in
            guard case .sale(_, _, _, _, _, _, _, _, let count, let detail) = record,
                  !["AA出品", "法人一括販売"].contains(detail.channel) else { return nil }
            return (count, detail.grossProfit)
        }
        let units = gross.reduce(0) { $0 + $1.count }
        if units >= 3 { return (gross.reduce(0) { $0 + $1.gross } / units, true) }
        let margins = stores.flatMap { store -> [Int] in
            guard let plot = plot(id: store.plotID) else { return [] }
            return store.inventory.filter { $0.count > 0 && !$0.isInWorkshop }.map {
                saleQuote(for: $0, store: store, district: plot.district).price - $0.averageCost
            }
        }
        if !margins.isEmpty { return (margins.reduce(0, +) / margins.count, false) }
        return (averageStockCost / 4, false)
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

    private func growthForecast(
        investment: Int,
        weeks: Int,
        premisesCost: Int,
        addedStock: Int,
        payroll: Int,
        addedCapacity: Int,
        present: [MarketEntrant],
        before: [MarketEntrant],
        after: [MarketEntrant]
    ) -> GrowthForecast {
        func visits(_ entrants: [MarketEntrant]) -> [Double] {
            entrants.map { expectedWeeklyVisits(to: $0, among: entrants, pool: typicalWeeklyBuyers) * visitRealization }
        }
        let visitsNow = visits(present)
        let visitsBefore = visits(before)
        let visitsAfter = visits(after)
        let companyRate = visitCloseRate(for: nil, weeklyVisits: visitsNow.reduce(0, +))
        let rates = Dictionary(uniqueKeysWithValues: zip(present, visitsNow).map {
            ($0.store.id, $0.store.isOperational ? visitCloseRate(for: $0.store.id, weeklyVisits: $1) : companyRate)
        })
        // 来店と同じく、建設中の店も開店後の姿で数える。
        let currentCapacity = Self.ownerBaseWorkCapacity
            - Self.oversightEffort(unmanagedStores: stores.filter { $0.manager == nil }.count)
            + stores.reduce(0) { $0 + staffSalesWorkCapacity(of: $1) }

        // 商談の工数が足りない分は接客できず、販売にならない。
        func outlook(_ entrants: [MarketEntrant], _ visits: [Double], extraCapacity: Int) -> (sales: Double, handled: Double) {
            let workload = zip(entrants, visits).reduce(0.0) { result, item in
                let stock = item.0.store.inventory.filter { $0.count > 0 }
                let units = stock.reduce(0) { $0 + $1.count }
                let effort = units > 0
                    ? Double(stock.reduce(0) { $0 + salesWorkEffort(for: $1.category) * $1.count }) / Double(units)
                    : 1.5
                return result + item.1 * effort
            }
            let capacity = Double(max(0, currentCapacity + extraCapacity))
            let handled = min(1, capacity / max(1, workload))
            let sales = zip(entrants, visits).reduce(0.0) { result, item in
                let rate = rates[item.0.store.id] ?? companyRate
                return result + min(Double(item.0.displayedStock), item.1 * 4 * rate * handled)
            }
            return (sales, handled)
        }
        let now = outlook(present, visitsNow, extraCapacity: 0)
        let unchanged = outlook(before, visitsBefore, extraCapacity: 0)
        let planned = outlook(after, visitsAfter, extraCapacity: addedCapacity)
        let weeklyError = leadResearchStoreID.map(marketForecastErrorRate(for:)) ?? 0.25
        let gross = retailGrossPerCar
        return GrowthForecast(
            investment: investment,
            weeks: weeks,
            addedStock: addedStock,
            addedStockCost: addedStock * averageStockCost,
            premisesCost: premisesCost,
            payroll: payroll,
            grossPerCar: gross.amount,
            usesRecordedGross: gross.isRecorded,
            weeklyVisitorsBefore: visitsBefore.reduce(0, +),
            weeklyVisitorsAfter: visitsAfter.reduce(0, +),
            addedMonthlySales: max(0, planned.sales - unchanged.sales),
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
            occupancy = max(12, cells.reduce(0) { $0 + $1.price } / 360)
        }
        let facilityCost = facilities.reduce(0) { $0 + $1.monthlyCost }
        return max(3, Int(ceil(Double(type.monthlyFixedCost + facilityCost + occupancy + 80) / 32.0)))
    }

    func canBuild(on plot: LandPlot, type: StoreType, mode: AcquisitionMode) -> Bool {
        let footprint = footprintPlots(startingAt: plot, type: type, mode: mode)
        guard footprint.count == type.requiredGridCells else { return false }
        return cash >= totalBuildCost(for: footprint, type: type, mode: mode)
    }

    func footprintPlots(startingAt plot: LandPlot, type: StoreType) -> [LandPlot] {
        footprintPlots(
            startingAt: plot,
            type: type,
            mode: nil,
            occupiedBy: nil,
            requiredExistingIDs: []
        )
    }

    func footprintPlots(
        startingAt plot: LandPlot,
        type: StoreType,
        mode: AcquisitionMode
    ) -> [LandPlot] {
        footprintPlots(
            startingAt: plot,
            type: type,
            mode: mode,
            occupiedBy: nil,
            requiredExistingIDs: []
        )
    }

    func landAcquisitionCost(for footprint: [LandPlot], mode: AcquisitionMode) -> Int {
        footprint.reduce(0) { total, cell in
            total + (mode == .purchase ? cell.price : cell.monthlyRent * 3)
        }
    }

    func demolitionCost(for footprint: [LandPlot]) -> Int {
        footprint.reduce(0) { $0 + $1.structure.demolitionCost }
    }

    func totalBuildCost(
        for footprint: [LandPlot],
        type: StoreType,
        mode: AcquisitionMode,
        facilities: Set<StoreFacility> = []
    ) -> Int {
        let constructionBase = demolitionCost(for: footprint)
            + type.buildCost
            + facilities.reduce(0) { $0 + $1.installationCost }
        let adjustedConstruction = Int((Double(constructionBase) * economicCostMultipliers.construction).rounded())
        return landAcquisitionCost(for: footprint, mode: mode) + adjustedConstruction
    }

    @discardableResult
    func buildStore(
        on plot: LandPlot,
        type: StoreType,
        mode: AcquisitionMode,
        marketPolicy: StoreMarketPolicy = StoreMarketPolicy(),
        facilities: Set<StoreFacility> = [],
        loanAmount: Int
    ) -> Bool {
        // 1店舗目は創業店として即日開店します（案内の有無では変わりません）。
        let isFoundingStore = stores.isEmpty
        let footprint = footprintPlots(startingAt: plot, type: type, mode: mode)
        guard stores.count < 5,
              footprint.count == type.requiredGridCells,
              facilities.allSatisfy({ $0.minimumGridCells <= type.requiredGridCells }) else { return false }
        let total = totalBuildCost(for: footprint, type: type, mode: mode, facilities: facilities)
        guard cash + loanAmount >= total else { return false }
        cash += loanAmount - total
        debt += loanAmount
        finance.investingCF -= total
        finance.financingCF += loanAmount
        let store = Store(
            name: "\(plot.district.shortName)\(plot.localNumber)号店",
            plotID: plot.id,
            plotIDs: footprint.map(\.id),
            type: type,
            acquisition: mode,
            leaseContracts: mode == .lease ? footprint.map {
                PlotLeaseContract(
                    plotID: $0.id,
                    monthlyRent: $0.monthlyRent,
                    nextReviewTurn: turn + 48,
                    announcedMonthlyRent: nil
                )
            } : [],
            marketPolicy: marketPolicy,
            facilities: facilities,
            inventory: [],
            openingMonthsRemaining: isFoundingStore ? nil : type.constructionMonths
        )
        stores.append(store)
        for cell in footprint {
            guard let index = plots.firstIndex(where: { $0.id == cell.id }) else { continue }
            plots[index].occupant = .player(storeID: store.id)
            plots[index].structure = .vacant
        }
        synchronizeParcelUse(for: store)
        if isFoundingStore {
            tutorialStep = .purchaseInventory
            generateWeeklyCustomerLeads(forceTutorialStoreID: store.id)
            recordCityEvent(CityEvent(turn: turn, kind: .storeGrowth, title: "創業店がオープン", detail: "既存建物を解体し、\(store.plotIDs.count)セルを使った\(store.name)が営業を開始しました", district: plot.district, plotID: plot.id))
        }
        recalculateAssets()
        assertGridOccupancyIntegrity()
        save()
        return true
    }

    func closeStore(_ storeID: UUID) {
        guard stores.count > 1,
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        let store = stores[storeIndex]
        let storePlots = store.plotIDs.compactMap { plot(id: $0) }
        let landProceeds = store.acquisition == .purchase ? storePlots.reduce(0) { $0 + $1.price } : 0
        let equipmentProceeds = (store.type.buildCost + store.facilityInvestment) * 3 / 10
        let returned = auctionConsignments.filter { $0.storeID == storeID }.map(\.vehicle)
        auctionConsignments.removeAll { $0.storeID == storeID }
        let inventoryProceeds = (store.inventory + returned).reduce(0) { $0 + $1.averageCost * $1.count * 8 / 10 }
        let proceeds = landProceeds + equipmentProceeds + inventoryProceeds
        cash += proceeds
        finance.investingCF += landProceeds + equipmentProceeds
        for plotID in store.plotIDs {
            guard let plotIndex = plots.firstIndex(where: { $0.id == plotID }) else { continue }
            plots[plotIndex].occupant = .available
            plots[plotIndex].structure = .vacant
            plots[plotIndex].currentUse = .vacant
        }
        stores.remove(at: storeIndex)
        recalculateAssets()
        assertGridOccupancyIntegrity()
        save()
    }

    func inventoryPurchaseCost(category: VehicleCategory, count: Int, storeID: UUID) -> Int? {
        guard let store = stores.first(where: { $0.id == storeID }) else { return nil }
        return inventoryPurchaseBatches(category: category, count: count, store: store)
            .map { $0.reduce(0) { $0 + $1.averageCost } }
    }

    func buyInventory(category: VehicleCategory, count: Int, storeID: UUID) -> Bool {
        guard count > 0,
              let index = stores.firstIndex(where: { $0.id == storeID }),
              remainingWeeklyProcurementOpportunities(storeID: storeID) > 0,
              let inventory = inventoryPurchaseBatches(category: category, count: count, store: stores[index]) else { return false }
        let totalCost = inventory.reduce(0) { $0 + $1.averageCost }
        guard cash >= totalCost else { return false }
        let freeCapacity = stores[index].type.capacity - stores[index].inventoryCount - incomingCount(for: storeID)
        guard freeCapacity >= count,
              consumeOwnerWorkEffort(1) else { return false }
        cash -= totalCost
        stores[index].pendingPurchaseNegotiations += 1
        stores[index].inventory.append(contentsOf: inventory)
        for batch in inventory {
            recordVehicleAcquisition(
                storeID: storeID, source: .auction, modelID: batch.modelID,
                category: batch.category, count: batch.count, unitCost: batch.averageCost,
                cashImpact: batch.averageCost * batch.count,
                modelYear: batch.modelYear, mileage: batch.mileage, quality: batch.quality,
                arrivalTurn: nil, dispositionPlan: batch.dispositionPlan
            )
        }
        simulationTransactionHandler?(SimulationVehicleTransaction(
            turn: turn,
            kind: .acquired,
            storeID: storeID,
            source: .auction,
            category: category,
            count: count,
            revenue: 0,
            cost: totalCost
        ))
        stores[index].expertise.add(category: category, purpose: stores[index].marketPolicy.targetPurpose, source: .auction, points: 1)
        companyExpertise.add(category: category, purpose: stores[index].marketPolicy.targetPurpose, source: .auction, points: 1)
        if tutorialStep == .purchaseInventory {
            if turn == 0, let first = inventory.first {
                ensureOpeningBuyer(for: first, storeIndex: index)
            }
            tutorialStep = .runFirstMonth
        }
        recalculateAssets()
        save()
        return true
    }

    // 最初の仕入れで商談を試せるようにする。成否は通常の価格・車両条件で判定する。
    private func ensureOpeningBuyer(for first: InventoryBatch, storeIndex: Int) {
        let store = stores[storeIndex]
        guard let district = plot(id: store.plotID)?.district else { return }
        let price = saleQuote(for: first, store: store, district: district).price
        let hasProspect = buyerLeads.contains {
            $0.storeID == store.id && $0.desiredCategory == first.category
                && vehicleAcceptance(lead: $0, batch: first).factor >= 0.4
                && budgetAcceptance(payment: price, lead: $0) >= 0.4
        }
        guard !hasProspect else { return }
        let purpose = defaultCustomerPurpose(for: first.category, seed: store.plotID + 73)
        let lead = BuyerLead(
            id: UUID(), storeID: store.id, preference: .category(first.category),
            budget: Int(Double(price) / store.priceIndex), minimumQuality: 0.80,
            minimumModelYear: year - 12, maximumMileage: 140_000,
            priceSensitivity: 1, generatedTurn: turn, purpose: purpose
        )
        buyerLeads.append(lead)
        stores[storeIndex].weeklyBuyerArrivals += 1
        registerSegmentDemand(segmentKey(for: lead))
    }

    private func inventoryPurchaseBatches(category: VehicleCategory, count: Int, store: Store) -> [InventoryBatch]? {
        guard count > 0, let plot = plot(id: store.plotID) else { return nil }
        let sourceEfficiency = 1 - min(0.15, effectiveSourceExpertise(for: store, source: .auction) * 0.0015)
        return (0..<count).map { offset in
            let model = vehicleModel(for: category, seed: turn * 101 + store.plotID * 17 + offset * 29)
            let profile = usedVehicleProfile(for: model, seed: turn * 131 + store.plotID * 23 + offset * 31, maximumAge: 8)
            let wholesale = vehicleWholesaleValue(
                modelID: model.id,
                category: category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: profile.quality,
                in: plot.district
            )
            return InventoryBatch(
                modelID: model.id,
                category: category,
                count: 1,
                averageCost: Int((Double(wholesale) * sourceEfficiency).rounded()),
                quality: profile.quality,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                acquiredTurn: turn
            )
        }
    }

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

    func incomingCount(for storeID: UUID) -> Int {
        // 流札した出品車が戻れるように展示枠を残す。
        inboundShipments.filter { $0.storeID == storeID }.reduce(0) { $0 + $1.count }
            + auctionConsignments.filter { $0.storeID == storeID }.count
    }

    @discardableResult
    func setInboundDisposition(_ shipmentID: UUID, plan: InventoryDispositionPlan) -> Bool {
        guard let index = inboundShipments.firstIndex(where: { $0.id == shipmentID }) else { return false }
        inboundShipments[index].dispositionPlan = plan
        save()
        return true
    }

    @discardableResult
    func setInventoryDisposition(storeID: UUID, inventoryID: UUID, plan: InventoryDispositionPlan) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.id == inventoryID }),
              stores[storeIndex].inventory[batchIndex].workshopProject == nil else { return false }
        stores[storeIndex].inventory[batchIndex].dispositionPlan = plan
        save()
        return true
    }

    func hasProcurementEmployee(storeID: UUID) -> Bool {
        stores.first(where: { $0.id == storeID })?.employees.contains {
            $0.assignment == .procurement
        } ?? false
    }

    func procurementInstructions(for storeID: UUID) -> [ProcurementInstruction] {
        procurementInstructions
            .filter { $0.storeID == storeID }
            .sorted {
                $0.priority == $1.priority ? $0.createdTurn < $1.createdTurn : $0.priority < $1.priority
            }
    }

    @discardableResult
    func createProcurementInstruction(
        storeID: UUID,
        totalBudget: Int,
        minimumGrossProfit: Int,
        categories: Set<VehicleCategory>,
        modelIDs: Set<String> = []
    ) -> UUID? {
        guard stores.contains(where: { $0.id == storeID }),
              totalBudget >= 0,
              minimumGrossProfit >= 0 else { return nil }
        let priority = (procurementInstructions(for: storeID).map(\.priority).max() ?? -1) + 1
        let instruction = ProcurementInstruction(
            storeID: storeID,
            priority: priority,
            totalBudget: totalBudget,
            minimumGrossProfit: minimumGrossProfit,
            categories: categories,
            modelIDs: modelIDs,
            createdTurn: turn
        )
        procurementInstructions.append(instruction)
        save()
        return instruction.id
    }

    @discardableResult
    func updateProcurementInstruction(_ changed: ProcurementInstruction) -> Bool {
        guard let index = procurementInstructions.firstIndex(where: { $0.id == changed.id }),
              stores.contains(where: { $0.id == changed.storeID }),
              changed.totalBudget >= changed.spentBudget + changed.reservedBudget,
              changed.totalBudget >= 0,
              changed.minimumGrossProfit >= 0 else { return false }
        var normalized = changed
        normalized.modelIDs = normalized.modelIDs.filter { id in
            VehicleCatalog.entry(id: id).map { normalized.categories.contains($0.category) } ?? false
        }
        procurementInstructions[index] = normalized
        save()
        return true
    }

    @discardableResult
    func setProcurementInstructionStatus(_ instructionID: UUID, status: ProcurementInstructionStatus) -> Bool {
        guard let index = procurementInstructions.firstIndex(where: { $0.id == instructionID }) else { return false }
        if procurementInstructions[index].status == .completed, status != .completed { return false }
        procurementInstructions[index].status = status
        if status == .completed {
            cancelAutomaticReservations(instructionID: instructionID)
            procurementInstructions[index].reservedBudget = 0
            procurementInstructions[index].lastResult = "ユーザーが完了"
        }
        save()
        return true
    }

    @discardableResult
    func moveProcurementInstruction(_ instructionID: UUID, direction: Int) -> Bool {
        guard direction != 0,
              let instruction = procurementInstructions.first(where: { $0.id == instructionID }) else { return false }
        var ordered = procurementInstructions(for: instruction.storeID)
        guard let from = ordered.firstIndex(where: { $0.id == instructionID }) else { return false }
        let to = min(ordered.count - 1, max(0, from + (direction < 0 ? -1 : 1)))
        guard from != to else { return false }
        ordered.swapAt(from, to)
        for (priority, item) in ordered.enumerated() {
            if let index = procurementInstructions.firstIndex(where: { $0.id == item.id }) {
                procurementInstructions[index].priority = priority
            }
        }
        save()
        return true
    }

    func deleteProcurementInstruction(_ instructionID: UUID) {
        cancelAutomaticReservations(instructionID: instructionID)
        procurementInstructions.removeAll { $0.id == instructionID }
        save()
    }

    private func cancelAutomaticReservations(instructionID: UUID) {
        bidReservations.removeAll { $0.instructionID == instructionID }
        networkAuctionBidReservations.removeAll { $0.instructionID == instructionID }
    }

    func auctionBidWinChance(for listing: AuctionListing, maxPrice: Int) -> Double {
        auctionBidEstimate(for: listing).chance(at: maxPrice)
    }

    struct BidEstimate {
        let thresholds: [Int]

        func chance(at price: Int) -> Double {
            let wins = thresholds.reduce(0) { $0 + (price >= $1 ? 1 : 0) }
            return Double(wins) / Double(thresholds.count)
        }
    }

    func auctionBidEstimate(for listing: AuctionListing, sampleCount: Int = 120) -> BidEstimate {
        let baseSeed = turn * 277 + listing.modelYear * 19 + listing.mileage / 500 + categoryIndex(listing.category) * 43
        let field = auctionField(for: listing, usesRemainingPlan: false)
        return bidEstimate(field: field, baseSeed: baseSeed, sampleCount: sampleCount)
    }

    private func bidEstimate(field: AuctionField, baseSeed: Int, sampleCount: Int) -> BidEstimate {
        // 予測の標本には、実際の締切で使う入札結果を含めない。
        BidEstimate(thresholds: (0..<max(1, sampleCount)).map { sample in
            rivalBid(in: field, seed: -baseSeed - (sample + 1) * 7_919)?.maxPrice ?? field.reservePrice
        })
    }

    func auctionBidStep(for listing: AuctionListing) -> Int {
        let rawStep = max(5, listing.marketPrice / 40)
        return max(5, Int((Double(rawStep) / 5).rounded()) * 5)
    }

    @discardableResult
    func reserveBid(
        listingID: UUID,
        storeID: UUID,
        maxPrice: Int,
        instructionID: UUID? = nil,
        handlerEmployeeID: UUID? = nil
    ) -> Bool {
        guard let listing = auctionListings.first(where: { $0.id == listingID }),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              maxPrice >= listing.reservePrice else { return false }
        let store = stores[storeIndex]
        let isNewManualBid = instructionID == nil
            && !bidReservations.contains(where: { $0.listingID == listingID })
        let requiredWorkEffort = transactionWorkEffort(for: listing.category)
        if isNewManualBid,
           ownerRemainingWorkEffort < requiredWorkEffort { return false }
        let otherReservedSlots = bidReservations.filter { $0.storeID == storeID && $0.listingID != listingID }.count
            + networkAuctionBidReservations.filter { $0.storeID == storeID }.count
        guard store.inventoryCount + incomingCount(for: storeID) + otherReservedSlots + 1 <= store.type.capacity else { return false }
        if let index = bidReservations.firstIndex(where: { $0.listingID == listingID }) {
            guard bidReservations[index].instructionID == instructionID else { return false }
            bidReservations[index].storeID = storeID
            bidReservations[index].maxPrice = maxPrice
            bidReservations[index].committedCost = maxPrice + listing.lane.fee + listing.lane.shippingCost
        } else {
            if isNewManualBid, !consumeOwnerWorkEffort(requiredWorkEffort) { return false }
            bidReservations.append(BidReservation(
                id: UUID(),
                listingID: listingID,
                storeID: storeID,
                maxPrice: maxPrice,
                committedCost: maxPrice + listing.lane.fee + listing.lane.shippingCost,
                resultTurn: turn + 1,
                instructionID: instructionID,
                handlerEmployeeID: handlerEmployeeID,
                targetTurn: turn + 1
            ))
            if isNewManualBid {
                stores[storeIndex].pendingPurchaseNegotiations += 1
            }
        }
        save()
        return true
    }

    func cancelBid(listingID: UUID) {
        bidReservations.removeAll { $0.listingID == listingID && $0.instructionID == nil }
        save()
    }

    func networkAuctionBidWinChance(for listing: NetworkAuctionListing, maxPrice: Int) -> Double {
        networkAuctionBidEstimate(for: listing, sampleCount: 120).chance(at: maxPrice)
    }

    private func networkAuctionBidEstimate(
        for listing: NetworkAuctionListing, sampleCount: Int
    ) -> BidEstimate {
        let baseSeed = turn * 311 + listing.modelYear * 17 + listing.mileage / 500 + categoryIndex(listing.category) * 61
        let field = networkAuctionField(for: listing, usesRemainingPlan: false)
        return bidEstimate(field: field, baseSeed: baseSeed, sampleCount: sampleCount)
    }

    func networkAuctionBidStep(for listing: NetworkAuctionListing) -> Int {
        let rawStep = max(5, listing.marketPrice / 40)
        return max(5, Int((Double(rawStep) / 5).rounded()) * 5)
    }

    @discardableResult
    func reserveNetworkAuctionBid(
        listingID: UUID,
        storeID: UUID,
        maxPrice: Int,
        instructionID: UUID? = nil,
        handlerEmployeeID: UUID? = nil
    ) -> Bool {
        guard let listing = networkAuctionListings.first(where: { $0.id == listingID }),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID && $0.isOperational }),
              hasProcurementEmployee(storeID: storeID),
              maxPrice >= listing.reservePrice else { return false }
        let store = stores[storeIndex]
        if instructionID == nil, store.procurementControlMode == .employee { return false }
        let isNewManualBid = instructionID == nil
            && !networkAuctionBidReservations.contains(where: { $0.listingID == listingID })
        let requiredWorkEffort = transactionWorkEffort(for: listing.category)
        if isNewManualBid,
           ownerRemainingWorkEffort < requiredWorkEffort { return false }
        let otherReservedSlots = networkAuctionBidReservations.filter { $0.storeID == storeID && $0.listingID != listingID }.count
            + bidReservations.filter { $0.storeID == storeID }.count
        guard store.inventoryCount + incomingCount(for: storeID) + otherReservedSlots + 1 <= store.type.capacity else { return false }
        if let index = networkAuctionBidReservations.firstIndex(where: { $0.listingID == listingID }) {
            guard networkAuctionBidReservations[index].instructionID == instructionID else { return false }
            networkAuctionBidReservations[index].maxPrice = maxPrice
            networkAuctionBidReservations[index].committedCost = maxPrice + listing.fee + listing.shippingCost
        } else {
            if isNewManualBid, !consumeOwnerWorkEffort(requiredWorkEffort) { return false }
            networkAuctionBidReservations.append(NetworkAuctionBidReservation(
                id: UUID(),
                listingID: listingID,
                storeID: storeID,
                maxPrice: maxPrice,
                committedCost: maxPrice + listing.fee + listing.shippingCost,
                resultTurn: turn + 1,
                instructionID: instructionID,
                handlerEmployeeID: handlerEmployeeID,
                targetTurn: turn + 1
            ))
            if isNewManualBid {
                stores[storeIndex].pendingPurchaseNegotiations += 1
            }
        }
        save()
        return true
    }

    func cancelNetworkAuctionBid(listingID: UUID) {
        networkAuctionBidReservations.removeAll { $0.listingID == listingID && $0.instructionID == nil }
        save()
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

    private func removeCompetitorInventory(competitorIndex: Int, branchIndex: Int, category: VehicleCategory, count: Int) -> Int? {
        var remaining = count
        var cost = 0
        for index in competitors[competitorIndex].branches[branchIndex].inventory.indices.reversed() where remaining > 0 {
            let bucket = competitors[competitorIndex].branches[branchIndex].inventory[index]
            guard bucket.category == category else { continue }
            let removed = min(remaining, bucket.count)
            remaining -= removed
            cost += removed * bucket.averageCost
            competitors[competitorIndex].branches[branchIndex].inventory[index].count -= removed
        }
        return remaining == 0 ? cost : nil
    }

    @discardableResult
    func consignInventory(storeID: UUID, category: VehicleCategory, count: Int) -> Bool {
        guard count > 0, let index = stores.firstIndex(where: { $0.id == storeID && $0.isOperational }) else { return false }
        let eligible = stores[index].inventory.filter {
            $0.category == category && $0.productState == .stock && !$0.isInWorkshop && !$0.isReserved
        }
        guard eligible.reduce(0, { $0 + $1.count }) >= count else { return false }
        var remaining = count
        for batch in eligible where remaining > 0 {
            for _ in 0..<min(remaining, batch.count) {
                enqueueConsignment(storeIndex: index, inventoryID: batch.id)
                remaining -= 1
            }
        }
        recalculateAssets()
        save()
        return true
    }

    @discardableResult
    func consignInventory(storeID: UUID, inventoryID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID && $0.isOperational }),
              stores[index].inventory.contains(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }) else { return false }
        enqueueConsignment(storeIndex: index, inventoryID: inventoryID)
        recalculateAssets()
        save()
        return true
    }

    private func enqueueConsignment(storeIndex: Int, inventoryID: UUID) {
        let store = stores[storeIndex]
        guard let index = store.inventory.firstIndex(where: { $0.id == inventoryID }) else { return }
        let unit = store.inventory[index].singleUnit()
        let lane = VehicleCatalog.entry(id: unit.modelID).map { auctionLane(for: $0) } ?? auctionLane(for: unit.category)
        let proceeds = consignmentQuote(for: unit, store: store).proceeds
        stores[storeIndex].inventory[index].count -= 1
        if stores[storeIndex].inventory[index].count == 0 { stores[storeIndex].inventory.remove(at: index) }
        auctionConsignments.append(AuctionConsignment(
            id: UUID(), storeID: store.id, lane: lane, vehicle: unit, expectedProceeds: proceeds
        ))
    }

    // 仕入額や自店の値付けではなく、同じ年式・状態の業販相場で値決めする。
    func consignmentQuote(for unit: InventoryBatch, store: Store, inspected: Bool = false) -> (proceeds: Int, saleChance: Double) {
        let district = plot(id: store.plotID)?.district ?? .suburb
        let lane = VehicleCatalog.entry(id: unit.modelID).map { auctionLane(for: $0) } ?? auctionLane(for: unit.category)
        let wholesale = vehicleWholesaleValue(
            modelID: unit.modelID, category: unit.category, modelYear: unit.modelYear,
            mileage: unit.mileage, quality: unit.quality, in: district
        )
        let demand = vehicleDemand(unit.category, in: district)
        let age = inventoryAgingValueFactor(for: unit)
        let market = min(1.00, max(0.81, 0.90 + (demand - 0.7) * 0.12))
        let fault = inspected || unit.faultRevealed ? unit.fault : .none
        let issue = inspected ? unit.vehicleIssue?.kind : unit.disclosedIssue
        let condition = sourcingFaultDiscount(fault) * (issue?.disclosedValueFactor ?? 1)
        let improvedValue = Double(productizationMarketValueAddition(for: unit)) * 0.42
        // 出品直後の再流通は検査・輸送の負担が大きく、業者の買値が下がる。
        let relisting = 0.86 + 0.14 * min(1, Double(inventoryAgeWeeks(for: unit)) / 6)
        let hammer = (Double(wholesale) + improvedValue) * market * age * condition * relisting
        let chance = 0.79 + (demand - 0.7) * 0.20 + (unit.quality - 0.8) * 0.40
            - (1 - age) * 0.55 - (1 - condition) * 0.30
        let proceeds = max(0, Int(hammer) - lane.fee)
        return (proceeds, proceeds == 0 ? 0 : min(0.94, max(0.28, chance)))
    }

    func updateStore(_ store: Store) {
        guard let index = stores.firstIndex(where: { $0.id == store.id }) else { return }
        var changed = store
        changed.marketPolicy.normalize()
        changed.priceIndex = min(1.10, max(0.90, changed.priceIndex))
        changed.automaticServiceTargetQuality = min(95, max(70, changed.automaticServiceTargetQuality))
        if changed.marketPolicy != stores[index].marketPolicy {
            changed.pendingMarketPolicy = changed.marketPolicy
            changed.marketPolicy = stores[index].marketPolicy
        }
        changed.facilities = changed.facilities.filter { $0.minimumGridCells <= changed.plotIDs.count }
        let old = stores[index]
        guard changed != old else { return }
        stores[index] = changed
        if old.type != changed.type || old.pendingType != changed.pendingType ||
            old.plotID != changed.plotID || old.plotIDs != changed.plotIDs || old.openingMonthsRemaining != changed.openingMonthsRemaining ||
            old.renovationMonthsRemaining != changed.renovationMonthsRemaining {
            synchronizeParcelUse(for: changed)
        }
        save()
    }

    @discardableResult
    func installFacility(_ facility: StoreFacility, at storeID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              !stores[index].facilities.contains(facility),
              facility.minimumGridCells <= stores[index].plotIDs.count,
              cash >= facility.installationCost else { return false }
        cash -= facility.installationCost
        finance.investingCF -= facility.installationCost
        stores[index].facilities.insert(facility)
        recalculateAssets()
        save()
        return true
    }

    var maxEmployeesPerStore: Int { 15 }
    var employeeTrainingCost: Int { 30 }

    private var currentHiringWageMultiplier: Double {
        min(1.25, max(0.85,
            1
                + (economicState.realActivityIndex - 1) * 0.45
                + (economicState.costPressureIndex - 1) * 0.35
        ))
    }

    private func updateAnnualWages(at currentTurn: Int, notes: inout [String]) {
        guard currentTurn > 0 else { return }
        if currentTurn % 48 == 44 {
            let estimatedRaise = min(8, max(0, Int(((currentHiringWageMultiplier - 1) * 100).rounded())))
            notes.append("給与改定予告：4週後の年次改定は平均約+\(estimatedRaise)%の見込みです")
            return
        }
        guard currentTurn.isMultiple(of: 48) else { return }
        let raiseRate = min(0.08, max(0, currentHiringWageMultiplier - 1))
        guard raiseRate > 0 else {
            notes.append("年次給与改定：景気と採用相場を踏まえ、在籍社員の給与を据え置きました")
            return
        }
        for storeIndex in stores.indices {
            for employeeIndex in stores[storeIndex].employees.indices {
                let salary = stores[storeIndex].employees[employeeIndex].monthlySalary
                stores[storeIndex].employees[employeeIndex].monthlySalary = max(
                    salary + 1,
                    Int((Double(salary) * (1 + raiseRate)).rounded())
                )
            }
        }
        notes.append("年次給与改定：採用相場と物価を反映し、在籍社員の給与を平均+\(Int((raiseRate * 100).rounded()))%改定しました")
    }

    func monthlyPersonnelCost(for store: Store) -> Int {
        store.employeeMonthlyPayroll
    }

    func weeklyPersonnelCost(for store: Store) -> Int {
        let monthlyCost = monthlyPersonnelCost(for: store)
        let base = monthlyCost / 4
        let remainder = monthlyCost % 4
        return base + (weekOfMonth <= remainder ? 1 : 0)
    }

    func employeeCandidates(for storeID: UUID) -> [StoreEmployee] {
        guard let store = stores.first(where: { $0.id == storeID }) else { return [] }
        let employedIDs = Set(stores.flatMap(\.employees).map(\.id))
        let surnames = [
            "佐藤", "鈴木", "高橋", "田中", "伊藤", "渡辺", "山本", "中村",
            "小林", "加藤", "吉田", "山田", "佐々木", "山口", "松本", "井上"
        ]
        let givenNames = [
            "悠斗", "美月", "海斗", "さくら", "颯太", "結衣", "陸", "葵",
            "陽菜", "蓮", "凛", "直樹", "真央", "大地", "彩", "千尋"
        ]

        return (0..<6).compactMap { slot -> StoreEmployee? in
            let seed = simulationSeed
                &+ turn &* 10_007
                &+ store.plotID &* 379
                &+ slot &* 1_543
            let candidateID = deterministicEmployeeID(seed: seed)
            guard !employedIDs.contains(candidateID) else { return nil }

            // 店や週が違っても同じ人物像が並ばないよう、偏りのない乱数を使う。
            let randomSkill: (ClosedRange<Int>, Int) -> Int = { range, salt in
                let count = range.upperBound - range.lowerBound + 1
                return range.lowerBound
                    + min(count - 1, Int(self.marketRoll(seed: seed &+ salt) * Double(count)))
            }

            // 毎週、販売・仕入・調査・整備の各専門家を最低1人ずつ紹介する。
            // 残り2枠は専門を独立抽選し、若手も含む採用上の選択肢にする。
            let specialtyRotation = (turn + store.plotID) % 4
            let primary = slot < 4
                ? (slot + specialtyRotation) % 4
                : min(3, Int(marketRoll(seed: seed &+ 101) * 4))
            let careerTier = slot < 4
                ? 1 + min(2, Int(marketRoll(seed: seed &+ 107) * 3))
                : min(3, Int(marketRoll(seed: seed &+ 107) * 4))

            let primaryRange: ClosedRange<Int>
            let commercialSupportRange: ClosedRange<Int>
            let crossTrackRange: ClosedRange<Int>
            switch careerTier {
            case 0:
                primaryRange = 58...72
                commercialSupportRange = 28...48
                crossTrackRange = 16...35
            case 1:
                primaryRange = 76...86
                commercialSupportRange = 38...60
                crossTrackRange = 20...40
            case 2:
                primaryRange = 87...94
                commercialSupportRange = 45...68
                crossTrackRange = 24...45
            default:
                primaryRange = 94...99
                commercialSupportRange = 52...74
                crossTrackRange = 28...50
            }

            var skills: [Int]
            if primary == 3 {
                // 整備は別職種。技術者は整備を主能力とし、営業系3能力は低く抑える。
                skills = (0..<3).map { randomSkill(crossTrackRange, 211 + $0 * 17) }
                skills.append(randomSkill(primaryRange, 281))
            } else {
                // 営業系は販売・仕入・調査のうち一分野に特化し、整備とは分離する。
                skills = (0..<3).map { randomSkill(commercialSupportRange, 311 + $0 * 17) }
                skills[primary] = randomSkill(primaryRange, 381)
                skills.append(randomSkill(crossTrackRange, 387))
            }

            // 統率は専門能力とは別の素質。整備一筋の技術者はやや低い。
            let managementRange: ClosedRange<Int> = [18...42, 28...58, 36...70, 45...82][careerTier]
            let managementSkill = max(15, randomSkill(managementRange, 457) - (primary == 3 ? 8 : 0))

            let compensationIndex = min(
                EmployeeCompensationType.allCases.count - 1,
                Int(marketRoll(seed: seed &+ 601) * Double(EmployeeCompensationType.allCases.count))
            )
            let compensation = EmployeeCompensationType.allCases[compensationIndex]
            let surname = surnames[min(
                surnames.count - 1,
                Int(marketRoll(seed: seed &+ 607) * Double(surnames.count))
            )]
            let givenName = givenNames[min(
                givenNames.count - 1,
                Int(marketRoll(seed: seed &+ 613) * Double(givenNames.count))
            )]
            var candidate = StoreEmployee(
                id: candidateID,
                name: "\(surname) \(givenName)",
                salesSkill: skills[0],
                procurementSkill: skills[1],
                researchSkill: skills[2],
                serviceSkill: skills[3],
                managementSkill: managementSkill,
                monthlySalary: 24,
                commissionRate: compensation.commissionRate
            )
            candidate.monthlySalary = Int(
                (Double(candidate.marketMonthlySalary) * compensation.salaryFactor * currentHiringWageMultiplier).rounded()
            )
            return candidate
        }
    }

    private func mixed(_ input: UInt64) -> UInt64 {
        var value = input &+ 0x9E3779B97F4A7C15
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }

    // 来店先、希望条件、査定、成否の抽選を分離。隣り合う種でも固定の差にならない。
    private func marketRoll(seed: Int) -> Double {
        let bits = mixed(UInt64(truncatingIfNeeded: simulationSeed &+ seed))
        return Double(bits >> 11) / 9_007_199_254_740_992
    }

    private func deterministicEmployeeID(seed: Int) -> UUID {
        let first = mixed(UInt64(bitPattern: Int64(truncatingIfNeeded: seed)))
        let second = mixed(first ^ UInt64(bitPattern: Int64(truncatingIfNeeded: simulationSeed)))
        return UUID(uuid: (
            UInt8(truncatingIfNeeded: first >> 56),
            UInt8(truncatingIfNeeded: first >> 48),
            UInt8(truncatingIfNeeded: first >> 40),
            UInt8(truncatingIfNeeded: first >> 32),
            UInt8(truncatingIfNeeded: first >> 24),
            UInt8(truncatingIfNeeded: first >> 16),
            UInt8(truncatingIfNeeded: first >> 8),
            UInt8(truncatingIfNeeded: first),
            UInt8(truncatingIfNeeded: second >> 56),
            UInt8(truncatingIfNeeded: second >> 48),
            UInt8(truncatingIfNeeded: second >> 40),
            UInt8(truncatingIfNeeded: second >> 32),
            UInt8(truncatingIfNeeded: second >> 24),
            UInt8(truncatingIfNeeded: second >> 16),
            UInt8(truncatingIfNeeded: second >> 8),
            UInt8(truncatingIfNeeded: second)
        ))
    }

    private func interpolatedEmployeeEffect(score: Double, low: Double, high: Double) -> Double {
        let progress = min(1, max(0, (score - 20) / 79))
        return low + (high - low) * progress
    }

    func employeeSalesCloseAdjustment(_ employee: StoreEmployee) -> Double {
        interpolatedEmployeeEffect(score: employee.salesComposite, low: -0.12, high: 0.06)
    }

    func employeeAlternativeProposalAdjustment(_ employee: StoreEmployee, lead: BuyerLead, batch: InventoryBatch) -> Double {
        guard !inventoryPreferenceMatches(batch, preference: lead.preference) else { return 0 }
        return interpolatedEmployeeEffect(score: employee.salesComposite, low: -0.06, high: 0.09)
    }

    func employeeSalesCloseAdjustment(for storeID: UUID) -> Double {
        guard let store = stores.first(where: { $0.id == storeID }), store.salesControlMode == .employee,
              let employee = store.employees
            .filter({ $0.assignment == .sales })
            .max(by: { $0.salesComposite < $1.salesComposite }) else { return 0 }
        return employeeSalesCloseAdjustment(employee)
    }

    func employeeProcurementCloseAdjustment(_ employee: StoreEmployee) -> Double {
        interpolatedEmployeeEffect(score: employee.procurementComposite, low: -0.12, high: 0.06)
    }

    func employeeAppraisalAccuracyBonus(_ employee: StoreEmployee) -> Int {
        Int(interpolatedEmployeeEffect(score: employee.appraisalComposite, low: -18, high: 24).rounded())
    }

    func employeeAppraisalAccuracyBonus(for storeID: UUID) -> Int {
        guard let store = stores.first(where: { $0.id == storeID }) else { return 0 }
        let facilityBonus = store.facilities.contains(.serviceWorkshop) ? 5 : 0
        let employeeBonus = store.employees
            .filter { $0.assignment == .service }
            .map(employeeAppraisalAccuracyBonus)
            .max() ?? 0
        return facilityBonus + employeeBonus
    }

    func appraisalConfidence(
        for storeID: UUID,
        source: ProcurementSource = .storePurchase
    ) -> Int {
        guard let store = stores.first(where: { $0.id == storeID }) else { return 35 }
        guard let skill = (store.employees
            .filter { $0.assignment == .service }
            .map(\.serviceSkill)
            .max()) else { return 35 }
        let facilityBonus = store.facilities.contains(.serviceWorkshop)
            && [.storePurchase, .tradeIn].contains(source) ? 5 : 0
        return min(95, max(40, skill + facilityBonus))
    }

    func vehicleAssessment(
        source: ProcurementSource,
        condition: VehicleConditionProfile,
        fault: MechanicalFaultSeverity,
        actualRepairCost: Int,
        storeID: UUID,
        seed: Int,
        conditionVerified: Bool? = nil
    ) -> VehicleAssessment {
        if conditionVerified ?? source.isConditionVerified {
            return VehicleAssessment(
                source: source,
                isVerified: true,
                confidence: 100,
                condition: VehicleConditionEstimate(
                    exterior: condition.exterior...condition.exterior,
                    interior: condition.interior...condition.interior,
                    mechanical: condition.mechanical...condition.mechanical
                ),
                repairCostRange: actualRepairCost...actualRepairCost,
                detectedFault: fault
            )
        }
        let confidence = appraisalConfidence(for: storeID, source: source)
        let hasTechnician = hasServiceTechnician(storeID: storeID)
        let succeeded = marketRoll(seed: seed + 701) < Double(confidence) / 100
        let conditionRadius = max(2, Int(ceil(Double(100 - confidence) / 5)))
        func estimate(_ actual: Int, salt: Int) -> ClosedRange<Int> {
            let direction = marketRoll(seed: seed + salt) < 0.5 ? -1 : 1
            let miss = succeeded ? 0 : direction * max(2, conditionRadius / 2)
            let center = min(100, max(0, actual + miss))
            return max(0, center - conditionRadius)...min(100, center + conditionRadius)
        }
        let direction = marketRoll(seed: seed + 733) < 0.5 ? -1 : 1
        let repairRadius = max(2, Int(ceil(Double(max(6, actualRepairCost)) * Double(100 - confidence) / 90)))
        let repairMiss = succeeded ? 0 : direction * max(2, repairRadius / 2)
        let repairCenter = max(0, actualRepairCost + repairMiss)
        return VehicleAssessment(
            source: source,
            isVerified: false,
            confidence: confidence,
            condition: VehicleConditionEstimate(
                exterior: estimate(condition.exterior, salt: 709),
                interior: estimate(condition.interior, salt: 719),
                mechanical: hasTechnician ? estimate(condition.mechanical, salt: 727) : nil
            ),
            repairCostRange: max(0, repairCenter - repairRadius)...max(0, repairCenter + repairRadius),
            detectedFault: hasTechnician && succeeded ? fault : nil
        )
    }

    func purchaseAssessment(for item: PurchaseCase) -> VehicleAssessment {
        let restoration = restorationQuote(
            category: item.category,
            fault: item.fault,
            condition: item.condition,
            storeID: item.storeID
        )
        return vehicleAssessment(
            source: .storePurchase,
            condition: item.condition,
            fault: item.fault,
            actualRepairCost: restoration.finalCost,
            storeID: item.storeID,
            seed: item.modelYear * 101 + item.mileage / 100 + categoryIndex(item.category)
        )
    }

    func networkAuctionAssessment(for listing: NetworkAuctionListing, storeID: UUID) -> VehicleAssessment {
        let restoration = restorationQuote(
            category: listing.category,
            fault: listing.fault,
            condition: listing.condition,
            storeID: storeID
        )
        return vehicleAssessment(
            source: .networkAuction,
            condition: listing.condition,
            fault: listing.fault,
            actualRepairCost: restoration.finalCost,
            storeID: storeID,
            seed: listing.modelYear * 103 + listing.mileage / 100 + categoryIndex(listing.category),
            conditionVerified: listing.kind.isConditionVerified
        )
    }

    func auctionExpectedGrossProfit(
        for listing: AuctionListing,
        storeID: UUID,
        maxPrice: Int
    ) -> Int? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let targetCondition = listing.condition.restoredForRetail
        let retail = vehicleRetailValue(
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            quality: targetCondition.quality,
            in: plot.district
        )
        let repair = restorationQuote(
            category: listing.category,
            fault: listing.fault,
            condition: listing.condition,
            storeID: storeID
        ).finalCost
        let committed = maxPrice + listing.lane.fee + listing.lane.shippingCost
        // 整備担当がいない場合は、整備済み価格だけで入札を勧めない。
        if !hasServiceTechnician(storeID: storeID) {
            let currentRetail = vehicleRetailValue(
                modelID: listing.modelID, category: listing.category, modelYear: listing.modelYear,
                mileage: listing.mileage, quality: listing.condition.quality, in: plot.district
            )
            let realizable = Double(currentRetail) * sourcingFaultDiscount(listing.fault)
                * min(1, store.priceIndex) * competitivePriceFactor(in: plot.district)
            return min(Int(realizable), retail - repair) - committed
        }
        return retail - repair - committed
    }

    func networkAuctionExpectedGrossProfit(
        for listing: NetworkAuctionListing,
        storeID: UUID,
        maxPrice: Int
    ) -> Int? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let assessment = networkAuctionAssessment(for: listing, storeID: storeID)
        let targetCondition = assessment.condition.estimatedProfile.restoredForRetail
        let retail = vehicleRetailValue(
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            quality: targetCondition.quality,
            in: plot.district
        )
        return retail
            - maxPrice
            - listing.fee
            - listing.shippingCost
            - assessment.repairCostRange.upperBound
    }

    func tradeInAssessment(for tradeIn: TradeInVehicle, storeID: UUID) -> VehicleAssessment {
        let fault: MechanicalFaultSeverity = tradeIn.repairCost > 0 ? .minor : .none
        let restoration = restorationQuote(
            category: tradeIn.category,
            fault: fault,
            condition: tradeIn.condition,
            storeID: storeID
        )
        return vehicleAssessment(
            source: .tradeIn,
            condition: tradeIn.condition,
            fault: fault,
            actualRepairCost: restoration.finalCost,
            storeID: storeID,
            seed: tradeIn.modelYear * 107 + tradeIn.mileage / 100 + categoryIndex(tradeIn.category)
        )
    }

    func hasServiceTechnician(storeID: UUID) -> Bool {
        stores.first(where: { $0.id == storeID })?.employees.contains {
            $0.assignment == .service
        } ?? false
    }

    func employeeServiceCostDiscount(for storeID: UUID) -> Int {
        guard let skill = stores.first(where: { $0.id == storeID })?.employees
            .filter({ $0.assignment == .service })
            .map(\.serviceComposite)
            .max() else { return 0 }
        return Int(interpolatedEmployeeEffect(score: skill, low: 5, high: 40).rounded())
    }

    func faultDetectionPercent(for storeID: UUID) -> Int {
        appraisalConfidence(for: storeID, source: .storePurchase)
    }

    func purchaseRepairCost(for item: PurchaseCase) -> Int {
        restorationQuote(
            category: item.category,
            fault: item.fault,
            condition: item.condition,
            storeID: item.storeID
        ).finalCost
    }

    /// 推奨改造をしたときの試算。仕入れた後に工房で見る数字と同じになる。
    func purchaseProjectPreview(for item: PurchaseCase) -> WorkshopProjectPreview? {
        guard let project = item.suggestedProjectKind,
              var store = stores.first(where: { $0.id == item.storeID }) else { return nil }
        // 値下げ方針は織り込み、高値設定の上乗せ分は仕入れの原資にしない。
        store.priceIndex = min(1, store.priceIndex)
        let vehicle = InventoryBatch(
            modelID: item.modelID, category: item.category, count: 1, averageCost: item.askingPrice,
            modelYear: item.modelYear, mileage: item.mileage, acquiredTurn: turn,
            vehicleIssue: item.revealedIssue.map { VehicleIssueRecord(kind: $0, status: .disclosed) },
            condition: item.condition, fault: item.fault, faultRevealed: item.faultRevealed
        )
        return workshopProjectPreview(for: vehicle, in: store, kind: project)
    }

    func purchaseExpectedSale(for item: PurchaseCase) -> Int {
        purchaseProjectPreview(for: item)?.projectedSalePrice ?? item.expectedSaleAfterAppraisal
    }

    func purchaseExpectedGrossProfit(for item: PurchaseCase) -> Int {
        if let preview = purchaseProjectPreview(for: item) {
            // 仕入れてすぐ改造に入るので、店頭向けの修繕費はかからない。
            return (preview.projectedSalePrice - item.askingPrice - preview.cost) * item.lotCount
        }
        // 値下げ方針は織り込み、高値設定の上乗せ分は仕入れの原資にしない。
        let priceIndex = stores.first(where: { $0.id == item.storeID })?.priceIndex ?? 1
        let retail = Int(Double(item.expectedSaleAfterAppraisal) * min(1, priceIndex))
        return (retail - item.askingPrice - purchaseAssessment(for: item).repairCostRange.upperBound) * item.lotCount
    }

    func assignedEmployees(storeID: UUID, assignment: EmployeeAssignment) -> [StoreEmployee] {
        stores.first(where: { $0.id == storeID })?.employees.filter { $0.assignment == assignment } ?? []
    }

    func employeeMarketingScore(for storeID: UUID) -> Double {
        guard let store = stores.first(where: { $0.id == storeID }), store.researchControlMode == .employee else { return 50 }
        let scores = store.employees.filter { $0.assignment == .research }.map(\.researchComposite).sorted(by: >)
        guard let lead = scores.first else { return 50 }
        return min(99, lead + scores.dropFirst().reduce(0) { $0 + max(0, $1 - 50) * 0.25 })
    }

    func employeeMarketingEfficiency(for storeID: UUID, buyers: Bool) -> Double {
        guard let store = stores.first(where: { $0.id == storeID }), store.researchControlMode == .employee,
              store.employees.contains(where: { $0.assignment == .research }),
              currentResearchReport(storeID: storeID, kind: .advertisingAnalysis) != nil else { return 1 }
        // 広告分析は広告で増えた来店分にだけ作用する。
        let attraction = advertisingAttractionFactor(store.advertising)
        let paidShare = (attraction - advertisingAttractionFactor(0)) / attraction
        let lift = interpolatedEmployeeEffect(score: employeeMarketingScore(for: storeID), low: -0.20, high: 0.32)
        return 1 + paidShare * lift
    }

    func marketResearchScore(for storeID: UUID) -> Double {
        guard let store = stores.first(where: { $0.id == storeID }) else { return 50 }
        let scores = store.employees.filter { $0.assignment == .research }.map { Double($0.researchSkill) }.sorted(by: >)
        guard let lead = scores.first else { return 50 }
        return min(99, lead + scores.dropFirst().reduce(0) { $0 + max(0, $1 - 50) * 0.25 })
    }

    func hasMarketResearcher(storeID: UUID) -> Bool {
        guard let store = stores.first(where: { $0.id == storeID }) else { return false }
        return store.employees.contains { $0.assignment == .research }
    }

    func auctionWinnerName(for result: AuctionBidResult) -> String? {
        result.winningCompetitorID.map { competitorName(for: $0) }
    }

    func recentCompetitorAuctionPurchases(competitorID: UUID, weeks: Int = 12) -> [CompetitorAuctionPurchase] {
        competitorAuctionPurchases.filter {
            $0.competitorID == competitorID && $0.purchasedTurn >= max(0, turn - weeks + 1)
        }
    }

    func competitorAuctionTrend(competitorID: UUID, storeID: UUID) -> String {
        guard hasMarketResearcher(storeID: storeID) else { return "市場調査担当を配置すると仕入れ動向が判明します" }
        let competitorName = competitorName(for: competitorID)
        guard currentResearchReport(storeID: storeID, kind: .competitorAnalysis, targetName: competitorName) != nil
                || currentResearchReport(storeID: storeID, kind: .competitorAnalysis) != nil else {
            return "\(competitorName)を調査キューへ追加すると仕入れ動向が判明します"
        }
        let purchases = recentCompetitorAuctionPurchases(competitorID: competitorID)
        guard !purchases.isEmpty else { return "直近12週間は目立ったAA仕入れなし" }
        let counts = Dictionary(grouping: purchases, by: \.category).mapValues(\.count)
        let categories = counts.sorted {
            $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value
        }.prefix(2).map { "\($0.key.name)\($0.value)台" }.joined(separator: "・")
        let visibleModels = marketResearchScore(for: storeID) >= 70 ? 3 : 1
        let models = purchases.prefix(visibleModels).map(\.vehicleName).joined(separator: "、")
        let range = marketForecastRange(value: purchases.count, storeID: storeID)
        return "推定\(range.lowerBound)〜\(range.upperBound)台増・\(categories)｜最近：\(models)"
    }

    func marketForecastErrorRate(for storeID: UUID) -> Double {
        guard hasMarketResearcher(storeID: storeID) else { return 0.25 }
        let score = marketResearchScore(for: storeID)
        return interpolatedEmployeeEffect(score: score, low: 0.18, high: 0.02)
    }

    func competitorInformationErrorRate(for storeID: UUID?) -> Double {
        guard let storeID, hasMarketResearcher(storeID: storeID) else { return 0.25 }
        let score = marketResearchScore(for: storeID)
        return interpolatedEmployeeEffect(score: score, low: 0.18, high: 0.02)
    }

    func competitorEstimateRange(value: Int, storeID: UUID?, seed: Int = 0) -> ClosedRange<Int> {
        let error = competitorInformationErrorRate(for: storeID)
        let offset = (transactionRoll(seed: turn * 613 + seed) - 0.5) * error
        let center = Double(value) * (1 + offset)
        return max(0, Int((center * (1 - error)).rounded()))...max(0, Int((center * (1 + error)).rounded()))
    }

    func segmentResearchHorizon(for storeID: UUID) -> Int {
        guard hasMarketResearcher(storeID: storeID),
              stores.first(where: { $0.id == storeID })?.researchReports.contains(where: {
                  $0.kind == .segmentSurvey && $0.completedTurn <= turn && $0.expiresTurn >= turn
              }) == true else { return 0 }
        let score = marketResearchScore(for: storeID)
        if score >= 90 { return 8 }
        if score >= 75 { return 5 }
        return 2
    }

    func trendSignal(for productKind: MarketProductKind, storeID: UUID) -> TrendSignal? {
        guard productKind.isNiche else { return nil }
        guard let store = stores.first(where: { $0.id == storeID }),
              let storeDistrict = plot(id: store.plotID)?.district else { return nil }
        let relevantCategories = Set(nicheCategories(for: productKind))
        func appliesToStore(_ trend: SegmentTrend) -> Bool {
            trend.kind.productKind == productKind
                && trend.districts.contains(storeDistrict)
                && !trend.categories.isDisjoint(with: relevantCategories)
        }
        let horizon = segmentResearchHorizon(for: storeID)
        let matchingActive = segmentTrends.first {
            appliesToStore($0) && $0.startTurn <= turn && $0.endTurn > turn
        }
        if let matchingActive {
            return TrendSignal(
                id: matchingActive.id.uuidString,
                kind: matchingActive.kind,
                startRange: matchingActive.startTurn...matchingActive.startTurn,
                confidenceRange: 100...100,
                isFalsePositive: false,
                cause: matchingActive.cause
            )
        }
        guard horizon > 0 else { return nil }
        if let upcoming = segmentTrends.first(where: {
            appliesToStore($0) && $0.startTurn > turn && $0.startTurn <= turn + horizon
        }) {
            let score = marketResearchScore(for: storeID)
            let confidence: ClosedRange<Int> = score >= 85 ? 80...95 : score >= 70 ? 70...90 : 55...75
            let uncertainty = score >= 85 ? 1 : score >= 70 ? 2 : 3
            return TrendSignal(
                id: upcoming.id.uuidString,
                kind: upcoming.kind,
                startRange: max(turn + 1, upcoming.startTurn - uncertainty)...upcoming.startTurn + uncertainty,
                confidenceRange: confidence,
                isFalsePositive: false,
                cause: upcoming.cause
            )
        }
        let falseRoll = transactionRoll(seed: simulationSeed &+ turn &* 9_007 &+ productKind.rawValue.count * 131)
        let researchScore = marketResearchScore(for: storeID)
        let falseSignalRate = researchScore >= 85 ? 0.02 : researchScore >= 70 ? 0.07 : 0.15
        guard falseRoll < falseSignalRate else { return nil }
        let kind = SegmentTrendKind.allCases.first(where: { $0.productKind == productKind }) ?? .valueRebuild
        return TrendSignal(
            id: "false-\(turn)-\(productKind.rawValue)",
            kind: kind,
            startRange: turn + 1...turn + max(2, horizon),
            confidenceRange: 35...60,
            isFalsePositive: true,
            cause: narrativeCause(for: kind, startTurn: turn + 1)
        )
    }

    private func segmentMarginRate(for kind: MarketProductKind) -> Double {
        switch kind {
        case .standard: 0.10
        case .repaired: 0.18
        case .refurbished: 0.25
        case .camper: 0.30
        case .workCargo: 0.22
        case .outdoor: 0.22
        case .collector: 0.35
        case .sportTuned: 0.34
        case .welfare: 0.27
        case .mobileSales: 0.28
        case .kitchenCar: 0.34
        }
    }

    private func segmentCapitalMultiplier(for kind: MarketProductKind) -> Double {
        switch kind {
        case .standard: 8.0
        case .repaired: 1.2
        case .workCargo: 1.6
        case .outdoor: 1.5
        case .refurbished: 2.4
        case .camper: 3.8
        case .collector: 4.2
        case .sportTuned: 3.0
        case .welfare: 2.2
        case .mobileSales: 2.4
        case .kitchenCar: 2.8
        }
    }

    private func opportunityArchetype(for key: MarketSegmentKey) -> (name: String, tier: String) {
        switch key.productKind {
        case .standard: ("資本型総合量販", "後半")
        case .repaired: ("故障車再生", "序盤向け")
        case .workCargo: ("職人・配送仕様", "序盤向け")
        case .outdoor: ("アウトドア仕様", "序盤向け")
        case .camper: ("本格キャンピング", "資本型")
        case .refurbished where key.category == .sedan: ("高級セダン再生", "資本型")
        case .refurbished: ("完全再生", "中盤")
        case .collector: ("旧車・コレクター", "資本型")
        case .sportTuned: ("スポーツチューニング", "中盤")
        case .welfare: ("福祉車両", "中盤")
        case .mobileSales: ("移動販売バン", "中盤")
        case .kitchenCar: ("キッチンカー", "中盤")
        }
    }

    func segmentOpportunityReports(storeID: UUID, district: DistrictKind) -> [SegmentOpportunityReport] {
        guard let store = stores.first(where: { $0.id == storeID }) else { return [] }
        let fourWeekPool = max(1, weeklyBuyerPool(in: district) * 4)
        let error = marketForecastErrorRate(for: storeID)
        var reports: [SegmentOpportunityReport] = []
        for productKind in MarketProductKind.allCases {
            for category in nicheCategories(for: productKind) {
                let purpose = productKind == .standard
                    ? defaultCustomerPurpose(for: category, seed: simulationSeed + categoryIndex(category) * 31)
                    : productKind.customerPurpose
                let key = MarketSegmentKey(district: district, category: category, purpose: purpose, productKind: productKind)
                let share = productKind == .standard
                    ? max(0.72, 1 - MarketProductKind.allCases.filter(\.isNiche).reduce(0.0) { $0 + baseNicheDemandShare(for: $1, in: district) })
                        / Double(max(1, VehicleCategory.allCases.count))
                    : baseNicheDemandShare(for: productKind, in: district)
                        * categoryDemandWeight(category, among: nicheCategories(for: productKind), in: district)
                let trend = activeTrendMultiplier(for: key)
                let demandFloor = hasFourWeekNicheDemandFloor(
                    productKind: productKind,
                    district: district
                ) ? 1 : 0
                let projectedDemand = max(demandFloor, Int((Double(fourWeekPool) * share * trend).rounded()))
                let demandLow = max(demandFloor, Int(Double(projectedDemand) * (1 - error)))
                let demandHigh = max(demandFloor, Int(ceil(Double(projectedDemand) * (1 + error))))
                let demandRange: ClosedRange<Int> = demandLow...demandHigh
                let competitorInventory = competingInventory(for: key)
                let inventoryRange = competitorEstimateRange(value: competitorInventory, storeID: storeID, seed: key.id.count)
                let recent = segmentMarkets[key]?.recentFourWeeks ?? []
                let recentUnmet = recent.reduce(0) { $0 + $1.unmetDemand }
                let unmetMid = max(recentUnmet, projectedDemand - competitorInventory)
                let unmetRange = max(0, Int(Double(unmetMid) * (1 - error)))...max(0, Int(ceil(Double(unmetMid) * (1 + error))))
                let unitMargin = max(5, Int(Double(category.purchaseCost) * segmentMarginRate(for: productKind) * segmentWillingnessFactor(for: key)))
                let marginRange = max(1, Int(Double(unitMargin) * (1 - error)))...max(1, Int(ceil(Double(unitMargin) * (1 + error))))
                let requiredCapital = max(25, Int(Double(category.purchaseCost) * segmentCapitalMultiplier(for: productKind)))
                let capitalRange = max(1, Int(Double(requiredCapital) * (1 - error)))...max(1, Int(ceil(Double(requiredCapital) * (1 + error))))
                let competitorsInSegment = competitors.filter { competitor in
                    competitor.branches.contains { branch in
                        plot(id: branch.plotID)?.district == district
                            && branch.inventory.contains {
                                $0.category == category
                                    && $0.count > 0
                                    && marketProductMatches(actual: $0.marketProductKind, desired: productKind)
                            }
                    }
                }.map(\.name)
                let status: SegmentMarketStatus
                if demandRange.lowerBound > 0 && competitorInventory == 0 {
                    status = .blueOcean
                } else if trend > 1.05 {
                    status = .growing
                } else if competitorInventory > max(1, demandRange.upperBound) {
                    status = .crowded
                } else if recent.count >= 2, recent.suffix(2).last?.demand ?? 0 < recent.suffix(2).first?.demand ?? 0 {
                    status = .shrinking
                } else {
                    status = .balanced
                }
                let matchingInventory = store.inventory.filter {
                    $0.category == category && marketProductMatches(actual: marketProductKind(for: $0), desired: productKind)
                }.reduce(0) { $0 + $1.count }
                let policyFit = store.marketPolicy.priorityCategories.isEmpty || store.marketPolicy.priorityCategories.contains(category)
                let readiness = matchingInventory > 0 ? "対応在庫\(matchingInventory)台"
                    : policyFit ? "方針適合・商品化待ち" : "方針変更が必要"
                let synergy = policyFit ? 1.15 : 0.85
                let score = Double(max(0, unmetMid) * unitMargin) * synergy / Double(max(1, requiredCapital)) * 100
                let archetype = opportunityArchetype(for: key)
                reports.append(SegmentOpportunityReport(
                    key: key,
                    archetype: archetype.name,
                    capitalTier: archetype.tier,
                    fourWeekDemand: demandRange,
                    competingStores: competitorsInSegment,
                    competingInventory: inventoryRange,
                    unmetDemand: unmetRange,
                    estimatedUnitMargin: marginRange,
                    requiredWorkingCapital: capitalRange,
                    opportunityScore: score,
                    status: status,
                    trendMultiplier: trend,
                    trendSignal: trendSignal(for: productKind, storeID: storeID),
                    readiness: readiness
                ))
            }
        }
        return reports.sorted {
            if $0.status == .blueOcean && $1.status != .blueOcean { return true }
            if $1.status == .blueOcean && $0.status != .blueOcean { return false }
            return $0.opportunityScore > $1.opportunityScore
        }
    }

    private var marketOverviewSpecialtyKinds: [MarketProductKind] {
        [.camper, .workCargo, .outdoor, .collector, .sportTuned, .welfare, .mobileSales, .kitchenCar]
    }

    private func competitorTargetsSpecialty(
        _ competitor: Competitor,
        productKind: MarketProductKind,
        district: DistrictKind
    ) -> Bool {
        competitor.segmentTargetShare.contains { entry in
            entry.value > 0
                && entry.key.district == district
                && entry.key.productKind == productKind
        }
    }

    private func competitorBranchHandlesSpecialty(
        _ branch: CompetitorBranch,
        competitor: Competitor,
        productKind: MarketProductKind,
        district: DistrictKind
    ) -> Bool {
        branch.inventory.contains {
            $0.count > 0 && $0.marketProductKind == productKind
        }
            || branch.productizationQueue.contains {
                $0.count > 0 && $0.marketProductKind == productKind
            }
            || competitorTargetsSpecialty(
                competitor,
                productKind: productKind,
                district: district
            )
    }

    func districtSpecialtyReports(
        storeID: UUID,
        district: DistrictKind
    ) -> [DistrictSpecialtyReport] {
        let opportunities = segmentOpportunityReports(storeID: storeID, district: district)

        return marketOverviewSpecialtyKinds.map { productKind in
            let matchingOpportunities = opportunities.filter {
                $0.key.productKind == productKind
            }
            var branchCount = 0
            var competitorNames: Set<String> = []

            for competitor in competitors {
                let matchingBranches = competitor.branches.filter { branch in
                    plot(id: branch.plotID)?.district == district
                        && competitorBranchHandlesSpecialty(
                            branch,
                            competitor: competitor,
                            productKind: productKind,
                            district: district
                        )
                }
                if !matchingBranches.isEmpty {
                    branchCount += matchingBranches.count
                    competitorNames.insert(competitor.name)
                }
            }

            let demandLow = matchingOpportunities.reduce(0) {
                $0 + $1.fourWeekDemand.lowerBound
            }
            let demandHigh = matchingOpportunities.reduce(0) {
                $0 + $1.fourWeekDemand.upperBound
            }
            let inventoryLow = matchingOpportunities.reduce(0) {
                $0 + $1.competingInventory.lowerBound
            }
            let inventoryHigh = matchingOpportunities.reduce(0) {
                $0 + $1.competingInventory.upperBound
            }

            return DistrictSpecialtyReport(
                productKind: productKind,
                competitorBranchCount: branchCount,
                competitorNames: competitorNames.sorted(),
                fourWeekDemand: demandLow...demandHigh,
                competingInventory: inventoryLow...inventoryHigh
            )
        }
    }

    func districtSpecialtyBranchCount(in district: DistrictKind) -> Int {
        var branchIDs: Set<Int> = []
        for competitor in competitors {
            for branch in competitor.branches where plot(id: branch.plotID)?.district == district {
                let handlesSpecialty = marketOverviewSpecialtyKinds.contains { productKind in
                    competitorBranchHandlesSpecialty(
                        branch,
                        competitor: competitor,
                        productKind: productKind,
                        district: district
                    )
                }
                if handlesSpecialty {
                    branchIDs.insert(branch.plotID)
                }
            }
        }
        return branchIDs.count
    }

    func marketForecastRange(value: Int, storeID: UUID) -> ClosedRange<Int> {
        forecastRange(value: value, storeID: storeID, horizonWeeks: 1, seedSalt: 0)
    }

    private func forecastRange(value: Int, storeID: UUID, horizonWeeks: Int, seedSalt: Int) -> ClosedRange<Int> {
        let horizonPenalty = 1 + Double(max(0, horizonWeeks - 1)) * 0.08
        let error = min(0.42, marketForecastErrorRate(for: storeID) * horizonPenalty)
        let seed = turn * 401 + (stores.first(where: { $0.id == storeID })?.plotID ?? 0) + seedSalt
        let centerError = (transactionRoll(seed: seed) - 0.5) * error
        let center = Double(value) * (1 + centerError)
        let halfWidth = Double(value) * error / 2
        return max(0, Int((center - halfWidth).rounded()))...max(0, Int((center + halfWidth).rounded()))
    }

    func marketForecastHorizon(for storeID: UUID) -> Int {
        guard hasMarketResearcher(storeID: storeID),
              currentResearchReport(storeID: storeID, kind: .eventForecast) != nil else { return 1 }
        return marketResearchScore(for: storeID) >= 70 ? 3 : 2
    }

    func marketIntelligence(for storeID: UUID) -> MarketIntelligenceReport {
        let horizon = marketForecastHorizon(for: storeID)
        let projection = projectedMarketState(weeks: horizon)
        let error = marketForecastErrorRate(for: storeID)
        let gasoline = forecastRange(value: Int(projection.gasoline.rounded()), storeID: storeID, horizonWeeks: horizon, seedSalt: 17)
        let nikkei = forecastRange(value: Int(projection.nikkei.rounded()), storeID: storeID, horizonWeeks: horizon, seedSalt: 29)
        let demand = forecastRange(value: Int((projection.demand * 100).rounded()), storeID: storeID, horizonWeeks: horizon, seedSalt: 43)
        let event = upcomingEconomicEvent(within: horizon)
        let shortTerm: String
        if let event {
            if !hasMarketResearcher(storeID: storeID)
                || currentResearchReport(storeID: storeID, kind: .eventForecast) == nil {
                shortTerm = "市場変動の兆候あり。専門担当なら発生要因まで先読みできます"
            } else if marketResearchScore(for: storeID) >= 70 {
                shortTerm = "\(horizon)週以内：\(event.title)の可能性が高い"
            } else {
                shortTerm = event.cityEventKind == .fuelPrice
                    ? "2週以内：燃料相場を大きく動かす供給・需要イベントの兆候"
                    : "2週以内：景気を大きく動かすイベントの兆候"
            }
        } else {
            shortTerm = "\(horizon)週先まで大型イベントの兆候なし"
        }

        let gasDirection = projection.gasoline - gasolinePrice
        let nikkeiDirection = projection.nikkei - nikkeiAverage
        let demandDirection = projection.demand - marketDemandIndex
        let longTerm = "長期：燃料\(trendWord(gasDirection, threshold: 4))・日経\(trendWord(nikkeiDirection, threshold: 4_000))・需要\(trendWord(demandDirection, threshold: 0.04))"
        return MarketIntelligenceReport(
            horizonWeeks: horizon,
            accuracyPercent: Int(((1 - error) * 100).rounded()),
            gasolineRange: gasoline,
            nikkeiRange: nikkei,
            demandRange: demand,
            shortTermOutlook: shortTerm,
            longTermOutlook: longTerm,
            upcomingEvent: event
        )
    }

    func vehicleMarketForecast(for model: VehicleCatalogEntry, in district: DistrictKind, storeID: UUID) -> VehicleMarketForecast {
        let horizon = marketForecastHorizon(for: storeID)
        let projection = projectedMarketState(weeks: horizon)
        let currentRetail = catalogRetailPrice(for: model, in: district)
        let currentAuction = catalogWholesalePrice(for: model, in: district)
        let factor = projectedVehiclePriceFactor(powertrain: model.powertrain, projection: projection)
        let projectedRetail = max(1, Int((Double(currentRetail) * factor).rounded()))
        let projectedAuction = max(1, Int((Double(currentAuction) * (1 + (factor - 1) * 0.82)).rounded()))
        let stableSeed = model.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fff }
        return VehicleMarketForecast(
            horizonWeeks: horizon,
            retailPriceRange: forecastRange(value: projectedRetail, storeID: storeID, horizonWeeks: horizon, seedSalt: stableSeed),
            auctionPriceRange: forecastRange(value: projectedAuction, storeID: storeID, horizonWeeks: horizon, seedSalt: stableSeed + 97),
            directionPercent: Int(((factor - 1) * 100).rounded())
        )
    }

    // Before the first weekly close the reader can browse the opening market.
    // This preview neither advances time nor takes one of the twelve archive slots.
    func openingMarketPreview() -> MarketNewspaperIssue {
        makeMarketNewspaperIssue()
    }

    private func makeMarketNewspaperIssue() -> MarketNewspaperIssue {
        let researchStore = stores.max {
            marketResearchScore(for: $0.id) < marketResearchScore(for: $1.id)
        }
        let researchStoreID = researchStore?.id
        var articles: [NewspaperArticle] = []

        let economyHeadline: String
        let economyBody: String
        let breakingEvent = activeEconomicEvents.first { $0.startedTurn == turn && $0.kind.isMajor }
        let featuredEvent = breakingEvent ?? activeEconomicEvents.first
        if let event = featuredEvent {
            economyHeadline = event.kind.title
            economyBody = "\(economicEventDetail(event.kind, durationWeeks: event.remainingWeeks))。\(powertrainMarketCommentary())"
        } else if marketDemandIndex < 0.92 || (economicHistory.last?.state.usedCarDemandIndex ?? marketDemandIndex) - (economicHistory.dropLast().last?.state.usedCarDemandIndex ?? marketDemandIndex) < -0.006 {
            economyHeadline = "消費者の慎重姿勢、中古車選びにも変化"
            economyBody = "景気の減速を受け、購入価格と維持費を重視する動きが広がっています。再生車や小型車への関心が強まる一方、高額車は販売期間が長くなる可能性があります。"
        } else if marketDemandIndex > 1.08 || (economicHistory.last?.state.usedCarDemandIndex ?? marketDemandIndex) - (economicHistory.dropLast().last?.state.usedCarDemandIndex ?? marketDemandIndex) > 0.006 {
            economyHeadline = "消費意欲が回復、高品質車へ追い風"
            economyBody = "景気の持ち直しを背景に、状態のよいSUVや高級車を検討する客が増えています。仕入価格も上向きやすいため、販売価格だけでなく在庫回転の見極めが重要になりそうです。"
        } else {
            economyHeadline = "中古車市場は落ち着いた商い"
            economyBody = "大きな景気変動は見られず、購入客は価格と用途を比較しながら慎重に車を選んでいます。\(powertrainMarketCommentary())"
        }
        articles.append(NewspaperArticle(section: "景気・燃料", headline: economyHeadline, body: economyBody, systemImage: featuredEvent?.kind.cityEventKind.icon ?? "chart.line.uptrend.xyaxis", isPositive: marketDemandIndex >= 1, researchKind: .marketCauseAnalysis))

        let localDistricts = Set(stores.compactMap { plot(id: $0.plotID)?.district })
        let priorHeadlines = Set(newspaperIssues.first?.articles.map(\.headline) ?? [])
        if let storeID = researchStoreID {
            let publicationTurn = turn
            // Prefer confirmed demand and fresh stories to the enum's declaration order.
            let signals = MarketProductKind.allCases.filter(\.isNiche).compactMap {
                trendSignal(for: $0, storeID: storeID)
            }.sorted { lhs, rhs in
                func rank(_ signal: TrendSignal) -> Int {
                    (signal.startRange.lowerBound <= publicationTurn ? 2 : 0) + (priorHeadlines.contains(signal.kind.name) ? 0 : 1)
                }
                return rank(lhs) > rank(rhs)
            }.prefix(4)
            for signal in signals {
                articles.append(NewspaperArticle(
                    section: "専門市場",
                    headline: signal.kind.name,
                    body: narrativeBody(for: signal),
                    systemImage: signal.startRange.lowerBound <= turn ? "flame.fill" : "newspaper.fill",
                    isPositive: true,
                    researchKind: .segmentSurvey
                ))
            }
        }

        for competitor in competitors {
            articles.append(competitorNewspaperArticle(competitor, researchStoreID: researchStoreID))
        }

        let currentEvents = cityEvents.filter { $0.turn == turn }
        let continuingEvents = cityEvents.filter { event in
            event.turn < turn && event.turn >= turn - 3
                && [.development, .priceWar, .fuelPrice, .economy, .competitorEntry, .competitorExit].contains(event.kind)
        }
        let localEvents = Set(currentEvents.filter { event in
            event.district.map(localDistricts.contains) ?? false
        }.map(\.id))
        let weeklyEvents = currentEvents.sorted { localEvents.contains($0.id) && !localEvents.contains($1.id) }
        let projects = plots.compactMap { $0.development?.title }
        var seenEventIDs: Set<UUID> = []
        for event in (weeklyEvents + continuingEvents).prefix(8) where seenEventIDs.insert(event.id).inserted {
            if event.kind == .priceWar && activePriceWars.contains(where: { $0.district == event.district }) { continue }
            if event.kind == .development && projects.contains(where: { event.title.hasPrefix($0) }) { continue }
            if event.title == featuredEvent?.kind.title { continue }
            articles.append(NewspaperArticle(
                id: event.id,
                section: "街の動き",
                headline: event.title,
                body: event.detail,
                systemImage: event.kind.icon,
                isPositive: event.isPositive,
                researchKind: [.fuelPrice, .economy].contains(event.kind) ? .marketCauseAnalysis : nil
            ))
        }

        // Large development projects and active price competition remain newsworthy
        // beyond the short city-event history window.
        for plot in plots where plot.development != nil {
            guard let project = plot.development else { continue }
            articles.append(NewspaperArticle(
                section: "街の動き",
                headline: project.title,
                body: "\(plot.district.name)で開発が続いています。完成まで約\(project.monthsRemaining)週間とみられ、人口は約\(project.populationBoost.formatted())人、周辺交通量は約\(Int((project.trafficBoost * 100).rounded()))％増える見込みです。店舗立地と車種需要への波及が注目されます。",
                systemImage: "building.2.crop.circle.fill",
                isPositive: true
            ))
        }
        for challenge in activePriceWars {
            let rival = competitorName(for: challenge.competitorID)
            let response = challenge.response.map { "発行時点で自社は「\($0.name)」を実施中です。" } ?? ""
            articles.append(NewspaperArticle(
                id: challenge.id,
                section: "街の動き",
                headline: "\(challenge.district.name)で価格競争が続く",
                body: "\(rival)の値下げ攻勢が続き、あと\(challenge.remainingWeeks(at: turn))週間ほど販売価格と来店動向への影響が見込まれます。\(response)",
                systemImage: "tag.fill",
                isPositive: false
            ))
        }

        let currentRecord = economicHistory.last
        let priorRecord = economicHistory.dropLast().last
        let gasChange = (currentRecord?.state.gasolinePrice ?? gasolinePrice)
            - (priorRecord?.state.gasolinePrice ?? gasolinePrice)
        let nikkeiChange = (currentRecord?.state.nikkeiAverage ?? nikkeiAverage)
            - (priorRecord?.state.nikkeiAverage ?? nikkeiAverage)
        let demandChange = (currentRecord?.state.usedCarDemandIndex ?? marketDemandIndex)
            - (priorRecord?.state.usedCarDemandIndex ?? marketDemandIndex)
        let landChange = (currentRecord?.cityLandPriceIndex ?? cityLandPriceIndex)
            - (priorRecord?.cityLandPriceIndex ?? cityLandPriceIndex)
        let facts = [
            NewspaperMarketFact(
                id: "nikkei", kind: .nikkei, label: "日経平均",
                value: "\(nikkeiAverageYen.formatted())円",
                direction: "前週 \(signedYen(nikkeiChange))",
                severity: metricSeverity(.nikkei),
                history: economicHistory.suffix(12).map { NewspaperMetricPoint(turn: $0.turn, value: $0.state.nikkeiAverage) }
            ),
            NewspaperMarketFact(
                id: "gas", kind: .gasoline, label: "ガソリン",
                value: "\(gasolinePricePerLiter)円/L",
                direction: "前週 \(signedYen(gasChange))/L",
                severity: metricSeverity(.gasoline),
                history: economicHistory.suffix(12).map { NewspaperMetricPoint(turn: $0.turn, value: $0.state.gasolinePrice) }
            ),
            NewspaperMarketFact(
                id: "demand", kind: .usedCarDemand, label: "中古車需要",
                value: "\(marketDemandPercentage)%",
                direction: String(format: "前週 %+.1fpt", demandChange * 100),
                severity: metricSeverity(.usedCarDemand),
                history: economicHistory.suffix(12).map { NewspaperMetricPoint(turn: $0.turn, value: $0.state.usedCarDemandIndex * 100) }
            ),
            NewspaperMarketFact(
                id: "land", kind: .cityLand, label: "市内地価",
                value: String(format: "%.1f", cityLandPriceIndex * 100),
                direction: String(format: "前週 %+.2fpt", landChange * 100),
                severity: metricSeverity(.cityLand),
                history: economicHistory.suffix(12).map { NewspaperMetricPoint(turn: $0.turn, value: $0.cityLandPriceIndex * 100) }
            )
        ]
        // Rank once at publication. Opening an old issue never consults today's
        // stores to reorder its stories or change its front page.
        var priority: [UUID: Int] = [:]
        let currentIDs = Set(currentEvents.map(\.id))
        let campaigns = Dictionary(uniqueKeysWithValues: activePriceWars.map { ($0.id, $0) })
        for story in articles {
            let score: Int
            if let challenge = campaigns[story.id] {
                score = localDistricts.contains(challenge.district) && challenge.response == nil ? 90 : 26
            } else if story.section == "景気・燃料" {
                score = breakingEvent != nil ? 120 : (featuredEvent != nil ? 65 : 35)
            } else if localEvents.contains(story.id) {
                score = 75
            } else if currentIDs.contains(story.id) {
                score = 50
            } else if story.section == "専門市場" {
                score = story.systemImage == "flame.fill" ? 68 : 43
            } else {
                score = story.section == "競合レポート" ? 12 : 28
            }
            priority[story.id] = score - (priorHeadlines.contains(story.headline) ? 14 : 0)
        }
        for fact in facts where fact.severity >= .notable {
            guard let latest = fact.history.last, let previous = fact.history.dropLast().last else { continue }
            let movement = latest.value > previous.value ? "上昇" : latest.value < previous.value ? "下落" : "横ばい"
            let icon: String
            let context: String
            switch fact.kind {
            case .gasoline:
                icon = "fuelpump.fill"
                context = powertrainMarketCommentary()
            case .cityLand:
                icon = "map.fill"
                context = "出店候補の土地代と賃料を比べ、開店後に残る仕入れ資金を確かめましょう。"
            case .usedCarDemand:
                icon = "person.3.fill"
                context = latest.value >= previous.value
                    ? "売れ筋の展示車が切れないよう、入荷予定も確認しておきましょう。"
                    : "長く残っている展示車から、価格と整備費のバランスを見直しましょう。"
            case .nikkei:
                icon = "chart.line.uptrend.xyaxis"
                context = "株価と中古車の売れ行きは同じ動きとは限りません。今週の来店数と需要も確認しましょう。"
            }
            let changeText = fact.direction.replacingOccurrences(of: "前週 ", with: "前週比")
            let marketLine = latest.value == previous.value ? "\(fact.label)は前週と同じ\(fact.value)です。" : "\(fact.label)は前週から\(movement)し、\(fact.value)となりました。"
            let article = NewspaperArticle(
                section: "景気・燃料", headline: "\(fact.label)は\(fact.value)　\(changeText)",
                body: context + marketLine,
                systemImage: icon, isPositive: fact.kind == .gasoline ? latest.value <= previous.value : latest.value >= previous.value,
                researchKind: .marketCauseAnalysis)
            let score = fact.severity == .emergency ? 130 : fact.severity == .major ? 100 : 56
            priority[article.id] = score
            articles.append(article)
        }
        var seen: Set<String> = []
        articles = articles.sorted { priority[$0.id, default: 0] > priority[$1.id, default: 0] }
            .filter { $0.section == "競合レポート" || seen.insert($0.section + "|" + $0.headline).inserted }
        let isBreaking = facts.contains { $0.severity >= .major } || breakingEvent != nil
        return MarketNewspaperIssue(
            id: UUID(), year: year, month: month, week: weekOfMonth, turn: turn,
            leadHeadline: articles.first?.headline ?? "今週の自動車市場",
            isBreaking: isBreaking,
            articles: articles,
            facts: facts
        )
    }

    private func metricSeverity(_ kind: EconomicMetricKind) -> EconomicSeverity {
        guard let current = economicHistory.last else { return .normal }
        let previous = economicHistory.dropLast().last
        switch kind {
        case .nikkei:
            let prior = previous?.state.nikkeiAverage ?? current.state.nikkeiAverage
            let rate = abs(current.state.nikkeiAverage - prior) / max(1, prior)
            if rate >= 0.10 { return .emergency }
            if rate >= 0.05 { return .major }
            if rate >= 0.02 { return .notable }
        case .gasoline:
            let change = abs(current.state.gasolinePrice - (previous?.state.gasolinePrice ?? current.state.gasolinePrice))
            if change >= 15 || current.state.gasolinePrice >= 200 { return .emergency }
            if change >= 8 || current.state.gasolinePrice >= 180 { return .major }
            if change >= 3 || current.state.gasolinePrice <= 120 { return .notable }
        case .usedCarDemand:
            let change = abs(current.state.usedCarDemandIndex - (previous?.state.usedCarDemandIndex ?? current.state.usedCarDemandIndex))
            if change >= 0.12 { return .emergency }
            if change >= 0.07 { return .major }
            if change >= 0.03 { return .notable }
        case .cityLand:
            let comparison = economicHistory.dropLast().suffix(4).first?.cityLandPriceIndex
                ?? previous?.cityLandPriceIndex
                ?? current.cityLandPriceIndex
            let rate = abs(current.cityLandPriceIndex - comparison) / max(0.01, comparison)
            if rate >= 0.06 { return .emergency }
            if rate >= 0.03 { return .major }
            if rate >= 0.01 { return .notable }
        }
        return .normal
    }

    private func powertrainDemandFactorForNewspaper(_ powertrain: VehiclePowertrain) -> String {
        let models = VehicleCatalog.available(through: turn).filter { $0.powertrain == powertrain && !$0.isRareClassic }
        guard !models.isEmpty else { return "流通なし" }
        let average = models.reduce(0.0) { $0 + powertrainDemandFactor(for: $1, in: .suburb) } / Double(models.count)
        return average >= 1.12 ? "人気上昇" : average <= 0.88 ? "弱含み" : "横ばい"
    }

    private func powertrainMarketCommentary() -> String {
        if gasolinePrice >= Self.gasolineBaseline + 15 {
            return "燃料高を受け、EVとハイブリッドを比較する客が増え、燃費のよくないガソリン車には逆風が吹いています。"
        }
        if gasolinePrice <= Self.gasolineBaseline - 15 {
            return "燃料価格が落ち着き、ガソリン車やディーゼル車にも選択肢を広げる客が戻っています。"
        }
        return "動力方式ではハイブリッドの安定感が支持され、EVは充電環境の整った地区を中心に選ばれています。"
    }

    private func narrativeBody(for signal: TrendSignal) -> String {
        let subject: String = switch signal.kind {
        case .collectorBoom: "旧車"
        case .campingBoom: "キャンピングカー"
        case .outdoorBoom: "アウトドア仕様車"
        case .motorsportBoom: "スポーツカー"
        case .mobileSalesDemand: "移動販売バン"
        case .kitchenCarBoom: "キッチンカー"
        case .welfareDemand: "福祉車両"
        case .logistics: "仕事用車両"
        case .valueRebuild: "再生中古車"
        case .luxuryBoom: "高級車"
        }
        if signal.startRange.lowerBound <= turn {
            return "\(signal.cause.sourceLabel)をきっかけに、\(subject)を探す客が増えています。専門性や完成品質を比較して店を選ぶ動きも強まっているようです。"
        }
        return "\(signal.cause.sourceLabel)の影響で、\(subject)への関心が高まり始めています。この動きが続けば、専門店を訪れる客がさらに増えるかもしれません。"
    }

    private func competitorNewspaperArticle(_ competitor: Competitor, researchStoreID: UUID?) -> NewspaperArticle {
        let inventory = competitor.branches.reduce(0) { $0 + $1.inventoryCount }
        let profit = competitor.branches.reduce(0) { $0 + $1.lastProfit }
        let priorities = Set(competitor.branches.flatMap { $0.marketPolicy.priorityCategories }).map(\.name).sorted().prefix(2).joined(separator: "と")
        let workforce = competitor.branches.reduce(0) { $0 + $1.workforce.totalStaff }
        let latestEvent = competitor.staffEvents.first?.summary
        let direction = profit > 80 ? "販売を伸ばしている" : profit < 0 ? "採算の立て直しを急いでいる" : "堅調な運営を続けている"
        let inventoryRange = competitorEstimateRange(value: inventory, storeID: researchStoreID, seed: competitor.name.count)
        let salesCapacity = competitor.branches.reduce(0) { $0 + $1.workforce.salesStaff }
        let salesLow = min(inventory, max(0, salesCapacity * 2))
        let salesHigh = min(inventory, max(salesLow, salesCapacity * 4))
        let accuracyText: String
        if let storeID = researchStoreID, hasMarketResearcher(storeID: storeID) {
            let purchases = recentCompetitorAuctionPurchases(competitorID: competitor.id, weeks: 8)
            let purchaseText = purchases.isEmpty ? "目立った会場仕入れは確認されていません" : "最近は\(purchases.prefix(2).map(\.vehicleName).joined(separator: "、"))などを仕入れています"
            let personnelText = latestEvent.map { "人員面では\($0)。" } ?? "人員は約\(workforce)人で大きな変化はありません。"
            accuracyText = "\(purchaseText)。\(personnelText)現在の在庫と営業体制なら、今後4週間で\(salesLow)〜\(salesHigh)台を販売する見通しです。"
        } else {
            accuracyText = "人員や個別の仕入車種は、追加調査が必要です。"
        }
        let voice = competitor.branches.map(\.reputationProfile).max(by: { $0.overall < $1.overall }).map { profile in
            if profile.priceScore < 60 { return "価格が高めという声が目立ちます" }
            if profile.vehicleScore >= 80 { return "車両品質への評価が高まっています" }
            if profile.serviceScore < 60 { return "接客や納車後対応への不満が見られます" }
            return "価格と品質の釣り合いはおおむね好評です"
        } ?? "評判はおおむね安定しています"
        return NewspaperArticle(
            section: "競合レポート",
            headline: "\(competitor.name)、\(direction)",
            body: "推定在庫は\(inventoryRange.lowerBound)〜\(inventoryRange.upperBound)台。\(priorities.isEmpty ? competitor.strategy : priorities + "を軸にした品ぞろえ")が特徴です。\(accuracyText) 顧客からは、\(voice)。",
            systemImage: "building.2.fill",
            isPositive: profit >= 0,
            researchKind: .competitorAnalysis
        )
    }

    func auctionMarketForecast(for listing: AuctionListing, storeID: UUID) -> ClosedRange<Int> {
        let horizon = marketForecastHorizon(for: storeID)
        let projection = projectedMarketState(weeks: horizon)
        let powertrain = VehicleCatalog.entry(id: listing.modelID)?.powertrain ?? .gasoline
        let factor = projectedVehiclePriceFactor(powertrain: powertrain, projection: projection)
        let projected = max(1, Int((Double(listing.marketPrice) * (1 + (factor - 1) * 0.82)).rounded()))
        return forecastRange(value: projected, storeID: storeID, horizonWeeks: horizon, seedSalt: listing.modelYear + listing.mileage / 1_000)
    }

    func marketResearcherName(for storeID: UUID) -> String {
        guard let employee = stores.first(where: { $0.id == storeID })?.employees
            .filter({ $0.assignment == .research })
            .max(by: { $0.researchSkill < $1.researchSkill }) else { return "オーナー調査" }
        return employee.name
    }

    func employeePoachingRisk(_ employee: StoreEmployee) -> Double {
        guard employee.tenureWeeks >= 12, employee.overallSkill >= 70 else { return 0 }
        let marketSalary = employee.marketMonthlySalary
        let skillRisk = Double(employee.overallSkill - 70) * 0.0015
        let salaryRisk = Double(max(0, marketSalary - employee.recentTotalCompensation)) * 0.004
        let retention = Double(max(0, employee.recentTotalCompensation - marketSalary)) * 0.003
        return min(0.12, max(0, 0.01 + skillRisk + salaryRisk - retention)) * managerRetentionFactor(for: employee)
    }

    /// 店長のいる店では、統率が高いほど店員が辞めにくい。店長本人には効かない。
    private func managerRetentionFactor(for employee: StoreEmployee) -> Double {
        guard employee.assignment != .manager,
              let manager = stores.first(where: { $0.employees.contains { $0.id == employee.id } })?.manager else { return 1 }
        return managerRetentionFactor(manager)
    }

    func managerRetentionFactor(_ manager: StoreEmployee) -> Double {
        interpolatedEmployeeEffect(score: Double(manager.managementSkill), low: 0.95, high: 0.50)
    }

    var rivalTalentOffers: [RivalTalentOffer] {
        let employedIDs = Set(stores.flatMap(\.employees).map(\.id))
        let available = Self.employeeRoster
            .filter { !employedIDs.contains($0.id) }
            .sorted { $0.overallSkill > $1.overallSkill }
        guard !available.isEmpty else { return [] }
        let start = (turn / 12) % available.count
        return competitors.enumerated().map { index, competitor in
            let employee = available[(start + index) % available.count]
            return RivalTalentOffer(
                competitorID: competitor.id,
                employee: employee,
                signingCost: employee.monthlySalary * 4 + 40
            )
        }
    }

    var competitorAcquisitionOffers: [CompetitorAcquisitionOffer] {
        guard stores.count < 5 else { return [] }
        return competitors.compactMap { competitor in
            guard competitor.strength <= 0.98 || competitor.cash < 30_000,
                  let plotID = competitor.plotIDs.first,
                  let targetPlot = plot(id: plotID) else { return nil }
            let cost = max(900, targetPlot.price * 55 / 100 + StoreType.small.buildCost * 35 / 100)
            return CompetitorAcquisitionOffer(competitorID: competitor.id, plotID: plotID, cost: cost)
        }
    }

    @discardableResult
    func respondToPriceWar(_ challengeID: UUID, with response: PriceWarResponse) -> Bool {
        guard let challengeIndex = priceWarChallenges.firstIndex(where: { $0.id == challengeID }),
              priceWarChallenges[challengeIndex].isActive(at: turn),
              priceWarChallenges[challengeIndex].response == nil,
              stores.contains(where: { plot(id: $0.plotID)?.district == priceWarChallenges[challengeIndex].district }) else { return false }
        let cost = priceWarResponseCost(response, challengeID: challengeID)
        guard cash >= cost else { return false }
        let challenge = priceWarChallenges[challengeIndex]
        cash -= cost
        finance.operatingCF -= cost
        priceWarChallenges[challengeIndex].response = response
        if response == .brandDefense {
            for storeIndex in stores.indices where plot(id: stores[storeIndex].plotID)?.district == challenge.district {
                stores[storeIndex].reputation = min(1.25, stores[storeIndex].reputation + 0.04)
            }
            nationalBrandStrength = min(1.45, nationalBrandStrength + 0.01)
        }
        if let competitorIndex = competitors.firstIndex(where: { $0.id == challenge.competitorID }) {
            competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.015)
        }
        let event = CityEvent(
            turn: turn,
            kind: .priceWar,
            title: "価格戦争へ対抗",
            detail: "\(challenge.district.shortName)地区で\(response.name)を実施。\(response.detail)（費用\(cost.currency)）",
            district: challenge.district,
            isPositive: true
        )
        recordCityEvent(event)
        recalculateAssets()
        save()
        return true
    }

    @discardableResult
    func poachRivalTalent(_ employeeID: UUID, from competitorID: UUID, to storeID: UUID) -> Bool {
        guard let offer = rivalTalentOffers.first(where: { $0.employee.id == employeeID && $0.competitorID == competitorID }),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              stores[storeIndex].staff < maxEmployeesPerStore,
              cash >= offer.signingCost else { return false }
        var employee = offer.employee
        employee.monthlySalary += 5
        employee.tenureWeeks = 0
        cash -= offer.signingCost
        finance.operatingCF -= offer.signingCost
        stores[storeIndex].employees.append(employee)
        if let competitorIndex = competitors.firstIndex(where: { $0.id == competitorID }) {
            competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.02)
        }
        recordCityEvent(CityEvent(
            turn: turn,
            kind: .staffPoaching,
            title: "競合から人材を獲得",
            detail: "\(competitorName(for: competitorID))から\(employee.name)を\(stores[storeIndex].name)へ迎えました。契約金\(offer.signingCost.currency)",
            district: plot(id: stores[storeIndex].plotID)?.district,
            plotID: stores[storeIndex].plotID,
            isPositive: true
        ))
        save()
        return true
    }

    @discardableResult
    func acquireCompetitorStore(competitorID: UUID, plotID: Int) -> Bool {
        guard let offer = competitorAcquisitionOffers.first(where: { $0.competitorID == competitorID && $0.plotID == plotID }),
              let competitorIndex = competitors.firstIndex(where: { $0.id == competitorID }),
              let plotIndex = plots.firstIndex(where: { $0.id == plotID }),
              competitors[competitorIndex].plotIDs.contains(plotID),
              cash >= offer.cost,
              stores.count < 5 else { return false }
        let targetPlot = plots[plotIndex]
        let category = competitors[competitorIndex].category
        var inventory: [InventoryBatch] = []
        for offset in 0..<3 {
            let model = vehicleModel(for: category, seed: turn * 211 + plotID * 29 + offset * 31)
            let profile = usedVehicleProfile(for: model, seed: turn * 223 + plotID * 37 + offset * 41, maximumAge: 9)
            let unitCost = vehicleWholesaleValue(modelID: model.id, category: category, modelYear: profile.modelYear, mileage: profile.mileage, quality: profile.quality, in: targetPlot.district)
            inventory.append(InventoryBatch(modelID: model.id, category: category, count: 1, averageCost: unitCost, quality: profile.quality, modelYear: profile.modelYear, mileage: profile.mileage, acquiredTurn: turn))
        }
        let purpose: CustomerPurpose = category == .pickup ? .work : ([.minivan, .suv].contains(category) ? .family : .general)
        cash -= offer.cost
        finance.investingCF -= offer.cost
        let store = Store(
            name: "\(targetPlot.district.shortName)買収店",
            plotID: plotID,
            plotIDs: [plotID],
            type: .small,
            acquisition: .purchase,
            marketPolicy: StoreMarketPolicy(priorityCategories: [category], targetPurpose: purpose),
            inventory: inventory
        )
        stores.append(store)
        competitors[competitorIndex].plotIDs.removeAll { $0 == plotID }
        competitors[competitorIndex].cash += offer.cost / 4
        competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.08)
        plots[plotIndex].occupant = .player(storeID: store.id)
        plots[plotIndex].structure = .vacant
        synchronizeParcelUse(for: store)
        recordCityEvent(CityEvent(
            turn: turn,
            kind: .competitorAcquisition,
            title: "競合店舗を買収",
            detail: "\(competitors[competitorIndex].name)の\(targetPlot.district.shortName)店を\(offer.cost.currency)で取得。在庫3台と顧客基盤を引き継ぎました",
            district: targetPlot.district,
            plotID: plotID,
            isPositive: true
        ))
        recalculateAssets()
        assertGridOccupancyIntegrity()
        save()
        return true
    }

    @discardableResult
    func hireEmployee(_ employeeID: UUID, for storeID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              stores[index].staff < maxEmployeesPerStore,
              let candidate = employeeCandidates(for: storeID).first(where: { $0.id == employeeID }) else { return false }
        stores[index].employees.append(candidate)
        save()
        return true
    }

    @discardableResult
    func hireStaff(for storeID: UUID) -> Bool {
        guard let candidate = employeeCandidates(for: storeID).first else { return false }
        return hireEmployee(candidate.id, for: storeID)
    }

    @discardableResult
    func fireEmployee(_ employeeID: UUID, from storeID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              let employeeIndex = stores[index].employees.firstIndex(where: { $0.id == employeeID }) else { return false }
        let employee = stores[index].employees.remove(at: employeeIndex)
        lowerStaffingPlan(for: employee.assignment, storeIndex: index)
        save()
        return true
    }

    @discardableResult
    func fireStaff(for storeID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              let employee = stores[index].employees.last else { return false }
        return fireEmployee(employee.id, from: storeID)
    }

    @discardableResult
    func assignEmployee(_ employeeID: UUID, at storeID: UUID, to assignment: EmployeeAssignment) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let employeeIndex = stores[storeIndex].employees.firstIndex(where: { $0.id == employeeID }) else { return false }
        let previous = stores[storeIndex].employees[employeeIndex].assignment
        guard previous != assignment else { return true }
        // 店長は1店に1人。前の店長は入れ替わりで、新しい店長がいた担当に就く。
        if assignment == .manager,
           let former = stores[storeIndex].employees.firstIndex(where: { $0.assignment == .manager }) {
            stores[storeIndex].employees[former].assignment = previous
        } else {
            lowerStaffingPlan(for: previous, storeIndex: storeIndex)
        }
        stores[storeIndex].employees[employeeIndex].assignment = assignment
        raiseStaffingPlan(for: assignment, storeIndex: storeIndex)
        save()
        return true
    }

    /// 人員計画は、オーナーが自分で決めた配置に合わせて動かす。
    /// 引き抜きによる退職では動かさないので、その差が欠員として残る。
    private func raiseStaffingPlan(for role: EmployeeAssignment, storeIndex: Int) {
        guard EmployeeAssignment.staffedRoles.contains(role) else { return }
        stores[storeIndex].staffingPlan[role] = max(
            stores[storeIndex].staffingPlan[role, default: 0], stores[storeIndex].headcount(role)
        )
    }

    private func lowerStaffingPlan(for role: EmployeeAssignment, storeIndex: Int) {
        guard let planned = stores[storeIndex].staffingPlan[role], planned > 0 else { return }
        stores[storeIndex].staffingPlan[role] = planned - 1
    }

    func setStaffingPlan(_ count: Int, for role: EmployeeAssignment, at storeID: UUID) {
        guard EmployeeAssignment.staffedRoles.contains(role),
              let index = stores.firstIndex(where: { $0.id == storeID }) else { return }
        stores[index].staffingPlan[role] = min(maxEmployeesPerStore, max(stores[index].headcount(role), count))
        save()
    }

    /// 担当はそのまま引き継ぐ。店長だけは、異動先に店長がいる場合があるので未配置で着任する。
    @discardableResult
    func transferEmployee(_ employeeID: UUID, from sourceID: UUID, to destinationID: UUID, keepsRole: Bool = true) -> Bool {
        guard sourceID != destinationID,
              let source = stores.firstIndex(where: { $0.id == sourceID }),
              let destination = stores.firstIndex(where: { $0.id == destinationID }),
              stores[destination].staff < maxEmployeesPerStore,
              let employeeIndex = stores[source].employees.firstIndex(where: { $0.id == employeeID }) else { return false }
        var employee = stores[source].employees.remove(at: employeeIndex)
        lowerStaffingPlan(for: employee.assignment, storeIndex: source)
        if !keepsRole || employee.assignment == .manager { employee.assignment = .unassigned }
        stores[destination].employees.append(employee)
        raiseStaffingPlan(for: employee.assignment, storeIndex: destination)
        save()
        return true
    }

    /// この店の店員、ほかの店の店員、今週の求人のいずれかを店長にする。
    @discardableResult
    func appointManager(_ employeeID: UUID, at storeID: UUID) -> Bool {
        if let current = stores.first(where: { $0.employees.contains { $0.id == employeeID } }) {
            guard current.id == storeID || transferEmployee(employeeID, from: current.id, to: storeID, keepsRole: false) else { return false }
        } else {
            guard hireEmployee(employeeID, for: storeID) else { return false }
        }
        return assignEmployee(employeeID, at: storeID, to: .manager)
    }

    /// 担当者のいる業務をまとめて社員運用にし、仕入れ指示がなければ標準の指示を出す。
    func delegateOperations(at storeID: UUID) {
        guard let index = stores.firstIndex(where: { $0.id == storeID }) else { return }
        if stores[index].headcount(.sales) > 0 || stores[index].manager != nil { stores[index].salesControlMode = .employee }
        if stores[index].headcount(.research) > 0 { stores[index].researchControlMode = .employee }
        if stores[index].headcount(.service) > 0 { stores[index].serviceControlMode = .employee }
        if stores[index].headcount(.procurement) > 0 {
            stores[index].procurementControlMode = .employee
            if procurementInstructions(for: storeID).isEmpty {
                _ = createProcurementInstruction(
                    storeID: storeID, totalBudget: 1_000, minimumGrossProfit: 30, categories: Set(VehicleCategory.allCases)
                )
            }
        }
        save()
    }

    @discardableResult
    func trainEmployee(_ employeeID: UUID, at storeID: UUID, focus: EmployeeTrainingFocus) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let employeeIndex = stores[storeIndex].employees.firstIndex(where: { $0.id == employeeID }),
              stores[storeIndex].employees[employeeIndex].lastTrainingTurn != turn,
              cash >= employeeTrainingCost else { return false }
        cash -= employeeTrainingCost
        finance.operatingCF -= employeeTrainingCost
        switch focus {
        case .sales:
            stores[storeIndex].employees[employeeIndex].salesSkill = min(99, stores[storeIndex].employees[employeeIndex].salesSkill + 3)
        case .procurement:
            stores[storeIndex].employees[employeeIndex].procurementSkill = min(99, stores[storeIndex].employees[employeeIndex].procurementSkill + 3)
        case .research:
            stores[storeIndex].employees[employeeIndex].researchSkill = min(99, stores[storeIndex].employees[employeeIndex].researchSkill + 3)
        case .service:
            stores[storeIndex].employees[employeeIndex].serviceSkill = min(99, stores[storeIndex].employees[employeeIndex].serviceSkill + 3)
        case .management:
            stores[storeIndex].employees[employeeIndex].managementSkill = min(99, stores[storeIndex].employees[employeeIndex].managementSkill + 3)
        }
        stores[storeIndex].employees[employeeIndex].monthlySalary += 1
        stores[storeIndex].employees[employeeIndex].lastTrainingTurn = turn
        save()
        return true
    }

    @discardableResult
    func raiseEmployeeSalary(_ employeeID: UUID, at storeID: UUID) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let employeeIndex = stores[storeIndex].employees.firstIndex(where: { $0.id == employeeID }),
              stores[storeIndex].employees[employeeIndex].monthlySalary < 130 else { return false }
        stores[storeIndex].employees[employeeIndex].monthlySalary += 2
        save()
        return true
    }

    @discardableResult
    func increaseAdvertisingBudget(for storeID: UUID, by amount: Int) -> Bool {
        guard amount > 0,
              let index = stores.firstIndex(where: { $0.id == storeID }),
              stores[index].advertising < 500 else { return false }
        stores[index].advertising = min(500, stores[index].advertising + amount)
        save()
        return true
    }

    func canStartInventorySaleCampaign(storeID: UUID, tier: InventorySaleTier) -> Bool {
        guard let store = stores.first(where: { $0.id == storeID }),
              store.isOperational,
              store.inventorySaleCampaign == nil,
              store.inventorySaleCooldownWeeks == 0 else { return false }
        let saleableCount = store.inventory.filter {
            $0.count > 0 && !$0.isInWorkshop && !$0.isReserved
        }.reduce(0) { $0 + $1.count }
        let requiredStock = Int(ceil(Double(store.type.capacity) * 0.40))
        return saleableCount >= requiredStock
            && cash >= tier.advertisingCost(capacity: store.type.capacity)
    }

    @discardableResult
    func startInventorySaleCampaign(storeID: UUID, tier: InventorySaleTier) -> Bool {
        guard canStartInventorySaleCampaign(storeID: storeID, tier: tier),
              let index = stores.firstIndex(where: { $0.id == storeID }) else { return false }
        let cost = tier.advertisingCost(capacity: stores[index].type.capacity)
        cash -= cost
        finance.operatingCF -= cost
        stores[index].inventorySaleCampaign = InventorySaleCampaign(
            tier: tier,
            startedTurn: turn,
            remainingWeeks: 4
        )
        save()
        return true
    }

    func customizationOrders(for storeID: UUID) -> [CustomerCustomizationOrder] {
        customerCustomizationOrders
            .filter { $0.storeID == storeID }
            .sorted {
                if $0.status != $1.status { return $0.status == .active }
                if $0.priority != $1.priority { return $0.priority > $1.priority }
                return $0.generatedTurn < $1.generatedTurn
            }
    }

    @discardableResult
    func acceptCustomizationOrder(_ orderID: UUID) -> Bool {
        guard let orderIndex = customerCustomizationOrders.firstIndex(where: {
            $0.id == orderID && $0.status == .pending
        }),
        let storeIndex = stores.firstIndex(where: {
            $0.id == customerCustomizationOrders[orderIndex].storeID
        }) else { return false }
        let order = customerCustomizationOrders[orderIndex]
        let activeInventoryBays = stores[storeIndex].inventory.filter {
            $0.workshopProject?.outsourced == false
                && $0.workshopProject?.kind.usesCustomizationBay == order.kind.usesCustomizationBay
        }.count
        let activeOrderBays = customerCustomizationOrders.filter {
            $0.storeID == order.storeID
                && $0.status == .active
                && $0.kind.usesCustomizationBay == order.kind.usesCustomizationBay
        }.count
        let requiredFacility: StoreFacility = order.kind.usesCustomizationBay ? .customWorkshop : .serviceWorkshop
        guard stores[storeIndex].facilities.contains(requiredFacility),
              stores[storeIndex].employees.contains(where: { $0.assignment == .service }),
              activeInventoryBays + activeOrderBays < stores[storeIndex].bays(for: order.kind),
              cash >= order.materialCost else { return false }
        cash -= order.materialCost
        finance.operatingCF -= order.materialCost
        customerCustomizationOrders[orderIndex].status = .active
        customerCustomizationOrders[orderIndex].startedTurn = turn
        save()
        return true
    }

    func declineCustomizationOrder(_ orderID: UUID) {
        customerCustomizationOrders.removeAll { $0.id == orderID && $0.status == .pending }
        save()
    }

    func setCustomizationOrderPriority(_ orderID: UUID, priority: Int) {
        guard let index = customerCustomizationOrders.firstIndex(where: {
            $0.id == orderID && $0.status == .active
        }) else { return }
        customerCustomizationOrders[index].priority = min(3, max(0, priority))
        save()
    }

    func manualSaleQuote(storeID: UUID, category: VehicleCategory) -> (price: Int, grossProfit: Int)? {
        guard let inventoryID = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.category == category && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved })?.id else { return nil }
        return manualSaleQuote(storeID: storeID, inventoryID: inventoryID)
    }

    func manualSaleQuote(storeID: UUID, inventoryID: UUID) -> (price: Int, grossProfit: Int)? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID),
              let batch = store.inventory.first(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }) else { return nil }
        return saleQuote(for: batch, store: store, district: plot.district)
    }

    struct PricedVehicle {
        let batch: InventoryBatch
        let price: Int
    }

    func pricedInventory(for store: Store) -> [PricedVehicle] {
        guard let district = plot(id: store.plotID)?.district else { return [] }
        return store.inventory.compactMap { batch in
            guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved else { return nil }
            let price = saleQuote(for: batch, store: store, district: district).price
            return PricedVehicle(batch: batch, price: price)
        }
    }

    private func saleQuote(for batch: InventoryBatch, store: Store, district: DistrictKind) -> (price: Int, grossProfit: Int) {
        let baseVehicleMarketValue = vehicleRetailValue(
            modelID: batch.modelID,
            category: batch.category,
            modelYear: batch.modelYear,
            mileage: batch.mileage,
            quality: batch.quality,
            in: district
        )
        let ordinaryMarketValue = baseVehicleMarketValue + productizationMarketValueAddition(for: batch)
        let specialistReferenceFloor: Int
        if let model = VehicleCatalog.entry(id: batch.modelID),
           [.sportStreet, .sportDrift, .sportCircuit,
            .welfareLiftSeat, .welfareWheelchair,
            .mobileSales, .kitchenCar].contains(batch.productState) {
            specialistReferenceFloor = Int(
                Double(model.referenceRetailPrice) * (0.78 + batch.quality * 0.22)
            )
        } else {
            specialistReferenceFloor = 0
        }
        let marketValue = max(ordinaryMarketValue, specialistReferenceFloor)
        let agingFactor = inventoryAgingValueFactor(for: batch)
        let specialtyFactor = specialtyMarketFactor(for: batch, in: district)
        let disclosedIssueFactor = batch.disclosedIssue?.disclosedValueFactor ?? 1.0
        let pricingFactor = store.priceIndex
            * agingFactor
            * specialtyFactor
            * disclosedIssueFactor
            * competitivePriceFactor(in: district)
        let rawPrice = max(25, Int(Double(marketValue) * pricingFactor))
        let baseVehiclePrice = max(25, Int(Double(baseVehicleMarketValue) * pricingFactor))
        let valueSupportedPrice = customizationValueSupportedPrice(
            for: batch,
            baseVehiclePrice: baseVehiclePrice
        ) ?? 0
        let price = max(rawPrice, valueSupportedPrice)
        return (price, price - batch.averageCost)
    }

    func manualNegotiationLimit(storeID: UUID) -> Int {
        weeklyOpportunityCapacity(storeID: storeID)
    }

    func canSellManually(storeID: UUID) -> Bool {
        buyerLeads.contains { $0.storeID == storeID } && canOfferInventory(storeID: storeID)
    }

    func canSellManually(storeID: UUID, buyerLeadID: UUID) -> Bool {
        buyerLeads.contains { $0.id == buyerLeadID && $0.storeID == storeID } && canOfferInventory(storeID: storeID)
    }

    private func canOfferInventory(storeID: UUID) -> Bool {
        // A quote exists for every available batch at a valid store. Its
        // amount and closing probability do not affect eligibility.
        guard let store = stores.first(where: { $0.id == storeID }), plot(id: store.plotID) != nil else { return false }
        let remaining = ownerRemainingWorkEffort
        return store.inventory.contains { batch in
            batch.count > 0 && !batch.isInWorkshop && !batch.isReserved
                && remaining >= salesWorkEffort(for: batch.category)
        }
    }

    struct SalePreview {
        let price: Int
        let grossProfit: Int
        let closeChance: Double
        let tradeInCloseChance: Double?
        let vehicleConcern: String?
    }

    // 成約の上限は顧客側の制約。接客、専門性、セール等の効果を合算した後にも残す。
    private func budgetAcceptance(payment: Int, lead: BuyerLead) -> Double {
        let excess = Double(max(0, payment - lead.budget)) / Double(max(1, lead.budget))
        let flexibility = lead.preference == .budgetFirst ? 0.06 : 0.16 / max(0.6, lead.priceSensitivity)
        let remaining = max(0, 1 - excess / flexibility)
        return remaining * (0.55 + remaining * 0.45)
    }

    private func vehicleAcceptance(lead: BuyerLead, batch: InventoryBatch) -> (factor: Double, concern: String?) {
        var factor = 1.0
        var concern: String?
        if !marketProductMatches(actual: marketProductKind(for: batch), desired: lead.desiredProductKind) {
            if lead.desiredProductKind.isNiche { return (0, "希望の仕様を満たす車が必要です") }
            factor *= 0.45
            concern = "希望と異なる仕様です"
        }
        if !gradeMatches(actual: batch.productGrade, desired: lead.desiredGrade) {
            factor *= 0.30
            concern = "希望グレードに届きません"
        }
        if !inventoryPreferenceMatches(batch, preference: lead.preference) {
            let sameCategory = batch.category == lead.desiredCategory
            switch lead.preference {
            case .exactModel:
                guard sameCategory else { return (0, "車名指定のため別カテゴリは対象外です") }
                factor *= VehicleCatalog.entry(id: batch.modelID)?.maker == lead.preference.preferredMaker ? 0.35 : 0.15
                concern = "指定車種とは別の車です"
            case .maker, .categoryOrigin:
                factor *= sameCategory ? 0.42 : 0.10
                concern = "メーカー・生産国の希望と異なります"
            case .category:
                factor *= 0.28
                concern = "別カテゴリの提案です"
            case .budgetFirst: break
            }
        }
        let yearGap = max(0, lead.minimumModelYear - batch.modelYear)
        let mileageGap = max(0, batch.mileage - lead.maximumMileage)
        let qualityGap = max(0, lead.minimumQuality - batch.quality)
        if yearGap > 0 || mileageGap > 0 || qualityGap > 0 {
            factor *= max(0.20, 1 - Double(yearGap) * 0.15)
            factor *= max(0.20, 1 - Double(mileageGap) / 90_000)
            factor *= max(0.12, 1 - qualityGap * 4)
            if concern == nil {
                if yearGap > 0 { concern = "希望より\(yearGap)年古い車です" }
                else if mileageGap > 0 { concern = "希望の走行距離を超えています" }
                else { concern = "状態が希望未満です。整備で改善できます" }
            }
        }
        return (factor, concern)
    }

    func saleNegotiationPreview(storeID: UUID, category: VehicleCategory, strategy: SaleNegotiationStrategy) -> SalePreview? {
        guard let inventoryID = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.category == category && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved })?.id else { return nil }
        return saleNegotiationPreview(storeID: storeID, inventoryID: inventoryID, strategy: strategy)
    }

    func saleNegotiationPreview(storeID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy) -> SalePreview? {
        guard let batch = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }),
              let lead = preferredBuyerLead(storeID: storeID, batch: batch) else { return nil }
        return saleNegotiationPreview(storeID: storeID, buyerLeadID: lead.id, inventoryID: inventoryID, strategy: strategy)
    }

    func saleNegotiationPreview(
        storeID: UUID, buyerLeadID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy,
        salesperson: StoreEmployee? = nil
    ) -> SalePreview? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID),
              let batch = store.inventory.first(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }),
              let lead = buyerLeads.first(where: { $0.id == buyerLeadID && $0.storeID == storeID }) else { return nil }
        let quote = saleQuote(for: batch, store: store, district: plot.district)
        let purposeValue = productPurposeValueFactor(for: batch, purpose: lead.purpose)
        let desiredSegment = MarketSegmentKey(
            district: plot.district,
            category: batch.category,
            purpose: lead.purpose,
            productKind: lead.desiredProductKind
        )
        let campaignDiscount = store.inventorySaleCampaign?.tier.discountRate ?? 0
        let rawOffer = Int(Double(quote.price) * purposeValue
            * segmentWillingnessFactor(for: desiredSegment, store: store, productState: batch.productState, grade: batch.productGrade)
            * (1 - campaignDiscount) * (1 - strategy.discountRate))
        let offer: Int
        if let model = VehicleCatalog.entry(id: batch.modelID),
           marketProductKind(for: batch).supportsGrades {
            let referenceCap = specialtyReferenceRetail(for: model)
                * specialtyPriceCeiling(
                    for: marketProductKind(for: batch),
                    productState: batch.productState,
                    grade: batch.productGrade
                )
            let valueSupportedCap = Double(max(Int(referenceCap), quote.price))
                * (1 - campaignDiscount)
                * (1 - strategy.discountRate)
            offer = min(rawOffer, Int(valueSupportedCap))
        } else {
            offer = rawOffer
        }
        let demand = vehicleDemand(batch.category, in: plot.district)
        let demandEffect = (demand - 1) * 0.08
        let reputationEffect = (store.reputation - 0.65) * 0.12
        let acceptance = vehicleAcceptance(lead: lead, batch: batch)
        let preferenceEffect = buyerPreferenceMatchEffect(lead: lead, batch: batch)
        let catalogEffect: Double
        if let model = VehicleCatalog.entry(id: batch.modelID) {
            catalogEffect = (catalogMarketIndex(for: model, in: plot.district) - 1) * 0.10
        } else {
            catalogEffect = 0
        }
        let qualityEffect = (batch.quality - lead.minimumQuality) * 0.42
        let yearEffect = lead.minimumModelYear > 0 && batch.modelYear >= lead.minimumModelYear ? 0.03 : 0
        let mileageEffect = lead.maximumMileage < .max && batch.mileage <= lead.maximumMileage ? 0.03 : 0
        let pricingEffect = (1 - store.priceIndex) * lead.priceSensitivity * 1.10
        let freshnessEffect = inventoryFreshnessCloseAdjustment(for: batch)
        let specialtyEffect = specialtyCloseAdjustment(for: batch, purpose: lead.purpose, in: plot.district)
        let disclosedIssueEffect = batch.disclosedIssue == nil ? 0.0 : -0.06
        let facilityEffect = facilityCloseAdjustment(
            store: store,
            category: batch.category,
            origin: VehicleCatalog.entry(id: batch.modelID)?.origin,
            purpose: lead.purpose
        )
        let certificationEffect = certifiedSpecialtyCloseBonus(for: store, batch: batch)
        let competitiveEffect = priceWarCloseAdjustment(in: plot.district)
        let expertiseEffect = effectiveCategoryExpertise(for: store, category: batch.category) * 0.0006
            + effectivePurposeExpertise(for: store, purpose: lead.purpose) * 0.0004
        let directRivalEffect: Double
        if let rival = lead.competitorOffer {
            let priceAdvantage = Double(rival.price - offer) / Double(max(1, rival.price)) * 0.42
            let qualityAdvantage = (batch.quality - rival.quality) * 0.34
            directRivalEffect = min(0.18, max(-0.28, priceAdvantage + qualityAdvantage))
        } else {
            directRivalEffect = 0.04
        }
        let staffEffect = salesperson.map {
            employeeSalesCloseAdjustment($0) + employeeAlternativeProposalAdjustment($0, lead: lead, batch: batch)
        } ?? 0
        let campaignCloseBonus = store.inventorySaleCampaign?.tier.closeBonus ?? 0
        let vehicleEffect = preferenceEffect + catalogEffect + qualityEffect + yearEffect + mileageEffect + disclosedIssueEffect
        let familiarityEffect = lead.isReturning ? Self.returningCustomerCloseBonus : 0
        let storeEffect = reputationEffect + expertiseEffect + facilityEffect + staffEffect + certificationEffect + familiarityEffect
        let marketEffect = demandEffect + pricingEffect + specialtyEffect + competitiveEffect + directRivalEffect
        let baseChance = strategy.baseCloseChance + campaignCloseBonus + vehicleEffect + storeEffect + marketEffect

        func probability(allowance: Int) -> Double {
            let payment = max(0, offer - allowance)
            let savings = Double(max(0, lead.budget - payment)) / Double(max(1, lead.budget))
            let priceBenefit = min(0.07, savings * 0.30) + (allowance > 0 ? 0.03 : 0)
            let chance = max(0.03, min(0.93, baseChance + priceBenefit) + freshnessEffect)
            let result = min(0.93, chance) * acceptance.factor * budgetAcceptance(payment: payment, lead: lead)
            return result < 0.005 ? 0 : result
        }
        return SalePreview(
            price: offer,
            grossProfit: offer - batch.averageCost,
            closeChance: probability(allowance: 0),
            tradeInCloseChance: lead.tradeInVehicle.map { probability(allowance: $0.appraisedValue) },
            vehicleConcern: acceptance.concern
        )
    }

    private func clampedReviewScore(_ value: Int) -> Int {
        min(100, max(10, value))
    }

    private func recordCustomerReview(_ review: CustomerReview, storeIndex: Int) {
        guard stores.indices.contains(storeIndex) else { return }
        if let existing = stores[storeIndex].customerReviews.firstIndex(where: { $0.customerID == review.customerID }) {
            stores[storeIndex].customerReviews[existing] = review
        } else {
            stores[storeIndex].customerReviews.insert(review, at: 0)
        }
        stores[storeIndex].customerReviews.sort { $0.createdTurn > $1.createdTurn }
        if stores[storeIndex].customerReviews.count > 120 {
            stores[storeIndex].customerReviews.removeLast(stores[storeIndex].customerReviews.count - 120)
        }
        refreshReviewStanding(for: storeIndex)
    }

    private func refreshReviewStanding(for storeIndex: Int) {
        guard stores.indices.contains(storeIndex),
              let average = stores[storeIndex].averageReviewScore else {
            if stores.indices.contains(storeIndex) { stores[storeIndex].satisfaction = 0 }
            return
        }
        stores[storeIndex].satisfaction = average
        let confidence = min(1, Double(stores[storeIndex].reviewCount) / 12)
        let reviewReputation = 0.65 + (Double(average) - 70) / 55 * 0.32 * confidence
        stores[storeIndex].reputation = min(1.15, max(0.40, reviewReputation))
    }

    private func recordBuyerReview(
        lead: BuyerLead,
        batch: InventoryBatch,
        offerPrice: Int,
        succeeded: Bool,
        serviceScore: Int
    ) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == lead.storeID }),
              let plot = plot(id: stores[storeIndex].plotID) else { return }
        var fairPrice = vehicleRetailValue(
            modelID: batch.modelID,
            category: batch.category,
            modelYear: batch.modelYear,
            mileage: batch.mileage,
            quality: batch.quality,
            in: plot.district
        ) + productizationMarketValueAddition(for: batch)
        let fairKey = MarketSegmentKey(
            district: plot.district,
            category: batch.category,
            purpose: lead.purpose,
            productKind: lead.desiredProductKind
        )
        fairPrice = Int(Double(fairPrice)
            * productPurposeValueFactor(for: batch, purpose: lead.purpose)
            * segmentWillingnessFactor(for: fairKey, store: stores[storeIndex], productState: batch.productState, grade: batch.productGrade))
        if let issue = batch.disclosedIssue {
            fairPrice = Int((Double(fairPrice) * issue.disclosedValueFactor).rounded())
        }
        let priceRatio = Double(offerPrice) / Double(max(1, fairPrice))
        let rawPriceScore = 88
            - Int((max(0, priceRatio - 0.95) * 170).rounded())
            + Int((max(0, 0.95 - priceRatio) * 45).rounded())
        let priceScore = clampedReviewScore(rawPriceScore)
        let matchAdjustment = inventoryPreferenceMatches(batch, preference: lead.preference) ? 9 : -18
        let issueAdjustment = batch.disclosedIssue == nil ? 0 : -12
        let vehicleScore = clampedReviewScore(Int((batch.quality * 100).rounded()) + matchAdjustment + issueAdjustment)
        let service = clampedReviewScore(serviceScore)
        let overall = clampedReviewScore(Int((Double(priceScore) * 0.40 + Double(vehicleScore) * 0.35 + Double(service) * 0.25).rounded()))
        let comment: String
        if priceScore < 55 {
            comment = "店頭価格が相場より高く感じました"
        } else if vehicleScore < 55 {
            comment = "希望条件に合う車や品質の説明が物足りませんでした"
        } else if service < 50 {
            comment = "来店しましたが、十分な対応を受けられませんでした"
        } else if succeeded {
            comment = "価格と車両説明に納得して購入できました"
        } else {
            comment = "提案は受けましたが、今回は条件が合いませんでした"
        }
        recordCustomerReview(CustomerReview(
            customerID: lead.id,
            createdTurn: turn,
            channel: .buyer,
            salesPriceScore: priceScore,
            vehicleScore: vehicleScore,
            serviceScore: service,
            overallScore: overall,
            comment: comment
        ), storeIndex: storeIndex)
    }

    private func recordSellerReview(
        item: PurchaseCase,
        offerPercent: Int?,
        succeeded: Bool,
        serviceScore: Int,
        declinedByStore: Bool = false
    ) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == item.storeID }) else { return }
        let purchaseScore = offerPercent.map { clampedReviewScore(20 + ($0 - 80) * 4) }
        let service = clampedReviewScore(serviceScore)
        let overall = purchaseScore.map {
            clampedReviewScore(Int((Double($0) * 0.75 + Double(service) * 0.25).rounded()))
        } ?? service
        let comment: String
        if declinedByStore {
            comment = "査定後に買取を見送られました"
        } else if let purchaseScore, purchaseScore >= 88, succeeded {
            comment = "希望額に近い高額買取で満足しました"
        } else if let purchaseScore, purchaseScore < 55 {
            comment = "査定額が期待より低く感じました"
        } else if succeeded {
            comment = "説明のある査定で、提示条件に納得しました"
        } else {
            comment = "査定は受けましたが、提示条件が合いませんでした"
        }
        recordCustomerReview(CustomerReview(
            customerID: item.id,
            createdTurn: turn,
            channel: .seller,
            purchaseOfferScore: purchaseScore,
            serviceScore: service,
            overallScore: overall,
            comment: comment
        ), storeIndex: storeIndex)
    }

    private func recordUnattendedReview(customerID: UUID, storeID: UUID, channel: CustomerReviewChannel) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        recordCustomerReview(CustomerReview(
            customerID: customerID,
            createdTurn: turn,
            channel: channel,
            serviceScore: 20,
            overallScore: 20,
            comment: "来店しましたが、担当者に対応してもらえませんでした"
        ), storeIndex: storeIndex)
    }

    private func recordClaimReview(_ claim: PendingCustomerClaim, storeIndex: Int) {
        let existing = stores[storeIndex].customerReviews.first(where: { $0.customerID == claim.customerID })
        let priceScore = existing?.salesPriceScore
        let service = min(existing?.serviceScore ?? 30, 25)
        let overall = clampedReviewScore(Int((Double(priceScore ?? 45) * 0.30 + 10 * 0.45 + Double(service) * 0.25).rounded()))
        recordCustomerReview(CustomerReview(
            customerID: claim.customerID,
            createdTurn: turn,
            channel: .buyer,
            salesPriceScore: priceScore,
            vehicleScore: 10,
            serviceScore: service,
            overallScore: overall,
            comment: "購入後に\(claim.issue.name)が判明し、車両への評価を変更しました"
        ), storeIndex: storeIndex)
    }

    func tradeInSalePreview(storeID: UUID, buyerLeadID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy) -> TradeInSalePreview? {
        guard let lead = buyerLeads.first(where: { $0.id == buyerLeadID && $0.storeID == storeID }),
              lead.tradeInVehicle != nil,
              let sale = saleNegotiationPreview(storeID: storeID, buyerLeadID: buyerLeadID, inventoryID: inventoryID, strategy: strategy) else { return nil }
        return tradeInSalePreview(lead: lead, sale: sale)
    }

    func tradeInSalePreview(lead: BuyerLead, sale: SalePreview) -> TradeInSalePreview? {
        let storeID = lead.storeID
        guard let tradeIn = lead.tradeInVehicle, let closeChance = sale.tradeInCloseChance,
              let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let customerSettlement = sale.price - tradeIn.appraisedValue
        let baseRetail = vehicleRetailValue(
            modelID: tradeIn.modelID,
            category: tradeIn.category,
            modelYear: tradeIn.modelYear,
            mileage: tradeIn.mileage,
            quality: tradeIn.condition.restoredForRetail.quality,
            in: plot.district
        )
        let expectedTradeInSalePrice = max(25, Int(Double(baseRetail) * min(1, store.priceIndex)))
        let repairCost = tradeInAssessment(for: tradeIn, storeID: storeID).repairCostRange.upperBound
        return TradeInSalePreview(
            salePrice: sale.price,
            saleGrossProfit: sale.grossProfit,
            allowance: tradeIn.appraisedValue,
            repairCost: repairCost,
            customerCashSettlement: customerSettlement,
            expectedTradeInSalePrice: expectedTradeInSalePrice,
            expectedTradeInGrossProfit: expectedTradeInSalePrice - tradeIn.appraisedValue - repairCost,
            closeChance: closeChance
        )
    }

    @discardableResult
    func negotiateManualSale(storeID: UUID, category: VehicleCategory, strategy: SaleNegotiationStrategy, acceptTradeIn: Bool = false) -> SaleNegotiationResult? {
        guard let inventoryID = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.category == category && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved })?.id else { return nil }
        return negotiateManualSale(storeID: storeID, inventoryID: inventoryID, strategy: strategy, acceptTradeIn: acceptTradeIn)
    }

    @discardableResult
    func negotiateManualSale(storeID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy, acceptTradeIn: Bool = false) -> SaleNegotiationResult? {
        guard let batch = stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.id == inventoryID && !$0.isInWorkshop && !$0.isReserved }),
              let lead = preferredBuyerLead(storeID: storeID, batch: batch) else { return nil }
        return negotiateManualSale(storeID: storeID, buyerLeadID: lead.id, inventoryID: inventoryID, strategy: strategy, acceptTradeIn: acceptTradeIn)
    }

    @discardableResult
    func negotiateManualSale(storeID: UUID, buyerLeadID: UUID, inventoryID: UUID, strategy: SaleNegotiationStrategy, acceptTradeIn: Bool = false) -> SaleNegotiationResult? {
        guard canSellManually(storeID: storeID),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }),
              let leadIndex = buyerLeads.firstIndex(where: { $0.id == buyerLeadID && $0.storeID == storeID }),
              let preview = saleNegotiationPreview(storeID: storeID, buyerLeadID: buyerLeadID, inventoryID: inventoryID, strategy: strategy) else { return nil }
        let lead = buyerLeads[leadIndex]
        let tradeInPreview = acceptTradeIn ? tradeInSalePreview(lead: lead, sale: preview) : nil
        guard !acceptTradeIn || tradeInPreview != nil,
              (tradeInPreview?.closeChance ?? preview.closeChance) > 0,
              cash >= (tradeInPreview?.requiredDealerCash ?? 0),
              consumeOwnerWorkEffort(salesWorkEffort(
                for: stores[storeIndex].inventory[batchIndex].category,
                includesTradeIn: acceptTradeIn
              )) else { return nil }
        let category = stores[storeIndex].inventory[batchIndex].category
        let salesAttempts = stores[storeIndex].manualNegotiationsThisWeek
        let strategyIndex = SaleNegotiationStrategy.allCases.firstIndex(of: strategy) ?? 0
        let seed = turn * 97 + stores[storeIndex].plotID * 19 + categoryIndex(category) * 31 + salesAttempts * 43 + strategyIndex * 11 + (acceptTradeIn ? 71 : 0)
        let closeChance = tradeInPreview?.closeChance ?? preview.closeChance
        let succeeded = marketRoll(seed: seed) < closeChance
        stores[storeIndex].pendingManualNegotiations = salesAttempts + 1
        buyerLeads.remove(at: leadIndex)
        let proposedVehicle = stores[storeIndex].inventory[batchIndex]
        let reviewService = (succeeded ? 82 : 60) + Int((strategy.discountRate * 100).rounded()) + (acceptTradeIn ? 4 : 0)
        recordBuyerReview(
            lead: lead,
            batch: proposedVehicle,
            offerPrice: preview.price,
            succeeded: succeeded,
            serviceScore: reviewService
        )

        var acquiredTradeIn = false
        if succeeded {
            let soldVehicle = stores[storeIndex].inventory[batchIndex]
            let unitCost = soldVehicle.averageCost
            stores[storeIndex].inventory[batchIndex].count -= 1
            if stores[storeIndex].inventory[batchIndex].count == 0 {
                stores[storeIndex].inventory.remove(at: batchIndex)
            }
            if let tradeIn = lead.tradeInVehicle, let tradeInPreview {
                cash += tradeInPreview.cashImpact
                stores[storeIndex].inventory.append(InventoryBatch(
                    modelID: tradeIn.modelID,
                    category: tradeIn.category,
                    count: 1,
                    averageCost: tradeIn.appraisedValue,
                    quality: tradeIn.quality,
                    modelYear: tradeIn.modelYear,
                    mileage: tradeIn.mileage,
                    acquiredTurn: turn,
                    condition: tradeIn.condition,
                    fault: tradeIn.repairCost > 0 ? .minor : .none,
                    faultRevealed: hasServiceTechnician(storeID: storeID)
                ))
                acquiredTradeIn = true
            } else {
                cash += preview.price
            }
            stores[storeIndex].pendingManualSales = stores[storeIndex].manualSalesThisWeek + 1
            stores[storeIndex].pendingManualRevenue += preview.price
            stores[storeIndex].pendingManualCOGS += unitCost
            recordVehicleSale(
                storeID: storeID,
                batch: soldVehicle,
                count: 1,
                channel: "店頭販売",
                unitPrice: preview.price,
                totalCashImpact: tradeInPreview?.cashImpact ?? preview.price
            )
            simulationTransactionHandler?(SimulationVehicleTransaction(
                turn: turn,
                kind: .sold,
                storeID: storeID,
                source: nil,
                category: category,
                count: 1,
                revenue: preview.price,
                cost: unitCost
            ))
            if acquiredTradeIn, let tradeIn = lead.tradeInVehicle {
                recordVehicleAcquisition(
                    storeID: storeID, source: .tradeIn, modelID: tradeIn.modelID,
                    category: tradeIn.category, count: 1,
                    unitCost: tradeIn.appraisedValue,
                    cashImpact: 0, modelYear: tradeIn.modelYear, mileage: tradeIn.mileage,
                    quality: tradeIn.quality, arrivalTurn: nil, dispositionPlan: .retail
                )
                simulationTransactionHandler?(SimulationVehicleTransaction(
                    turn: turn,
                    kind: .acquired,
                    storeID: storeID,
                    source: .tradeIn,
                    category: tradeIn.category,
                    count: 1,
                    revenue: 0,
                    cost: tradeIn.appraisedValue
                ))
            }
            stores[storeIndex].lastSales = stores[storeIndex].manualSalesThisWeek
            stores[storeIndex].lastRevenue = stores[storeIndex].pendingManualRevenue
            stores[storeIndex].lastProfit = stores[storeIndex].pendingManualRevenue - stores[storeIndex].pendingManualCOGS
            stores[storeIndex].customers.append(serviceCustomer(buying: soldVehicle, seed: seed + 389))
            scheduleCustomerClaimIfNeeded(for: soldVehicle, customerID: lead.id, storeID: storeID, salePrice: preview.price, seed: seed + 401)
            stores[storeIndex].expertise.add(category: category, purpose: lead.purpose, points: 1)
            stores[storeIndex].lifetimeProductSales[marketProductKind(for: soldVehicle), default: 0] += 1
            companyExpertise.add(category: category, purpose: lead.purpose, points: 1)
            registerPlayerSegmentSale(
                storeID: lead.storeID,
                segmentKey(for: lead),
                revenue: preview.price,
                cost: unitCost
            )
            recalculateAssets()
        } else {
            if !competitorFulfillsBuyerLead(lead) {
                registerSegmentUnmet(segmentKey(for: lead))
            }
        }
        // 成約・不成約にかかわらず「商談を体験した」時点でレッスンは達成です。
        guide.acknowledgedLessons.insert(.sellCar)
        save()
        return SaleNegotiationResult(
            succeeded: succeeded,
            salePrice: preview.price,
            grossProfit: preview.grossProfit,
            closeChance: closeChance,
            tradeInAcquired: acquiredTradeIn,
            tradeInAllowance: acquiredTradeIn ? (tradeInPreview?.allowance ?? 0) : 0,
            tradeInRepairCost: acquiredTradeIn ? (tradeInPreview?.repairCost ?? 0) : 0,
            customerCashSettlement: acquiredTradeIn ? (tradeInPreview?.customerCashSettlement ?? 0) : preview.price,
            tradeInVehicleName: acquiredTradeIn ? lead.tradeInVehicle?.vehicleName : nil
        )
    }

    private func buyerPreferenceMatchEffect(lead: BuyerLead, batch: InventoryBatch) -> Double {
        guard inventoryPreferenceMatches(batch, preference: lead.preference),
              marketProductMatches(actual: marketProductKind(for: batch), desired: lead.desiredProductKind),
              gradeMatches(actual: batch.productGrade, desired: lead.desiredGrade) else { return 0 }
        let bonus: Double = switch lead.preference {
        case .category: 0.16
        case .categoryOrigin: 0.25
        case .maker: 0.24
        case .exactModel: 0.30
        case .budgetFirst: 0.12
        }
        return bonus + (lead.desiredProductKind.isNiche ? 0.12 : 0)
    }

    private func inventoryPreferenceMatches(_ batch: InventoryBatch, preference: BuyerVehiclePreference) -> Bool {
        let model = VehicleCatalog.entry(id: batch.modelID)
        switch preference {
        case .category(let category): return batch.category == category
        case .categoryOrigin(let category, let origin):
            return batch.category == category && model?.origin == origin
        case .maker(let category, let maker): return batch.category == category && model?.maker == maker
        case .exactModel(let modelID): return batch.modelID == modelID
        case .budgetFirst: return true
        }
    }

    func inventoryMatchesBuyer(_ batch: InventoryBatch, lead: BuyerLead, storeID: UUID) -> Bool {
        guard let price = manualSaleQuote(storeID: storeID, inventoryID: batch.id)?.price else { return false }
        return inventoryMatchesBuyer(PricedVehicle(batch: batch, price: price), lead: lead)
    }

    func inventoryMatchesBuyer(_ vehicle: PricedVehicle, lead: BuyerLead) -> Bool {
        let batch = vehicle.batch
        guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved,
              marketProductMatches(actual: marketProductKind(for: batch), desired: lead.desiredProductKind),
              gradeMatches(actual: batch.productGrade, desired: lead.desiredGrade),
              batch.quality >= lead.minimumQuality,
              batch.modelYear >= lead.minimumModelYear,
              batch.mileage <= lead.maximumMileage,
              vehicle.price <= lead.budget else { return false }
        return inventoryPreferenceMatches(batch, preference: lead.preference)
    }

    private func preferredBuyerLead(storeID: UUID, batch: InventoryBatch) -> BuyerLead? {
        let price = manualSaleQuote(storeID: storeID, inventoryID: batch.id)?.price ?? Int.max
        let product = marketProductKind(for: batch)
        var best: (lead: BuyerLead, score: Double)?
        for lead in buyerLeads where lead.storeID == storeID {
            guard marketProductMatches(actual: product, desired: lead.desiredProductKind),
                  gradeMatches(actual: batch.productGrade, desired: lead.desiredGrade) else { continue }
            let score = vehicleAcceptance(lead: lead, batch: batch).factor
                * budgetAcceptance(payment: price, lead: lead)
            if score > (best?.score ?? -.infinity) { best = (lead, score) }
        }
        return best?.lead
    }

    @discardableResult
    func sellInventoryManually(storeID: UUID, category: VehicleCategory) -> Bool {
        negotiateManualSale(storeID: storeID, category: category, strategy: .smallDiscount)?.succeeded == true
    }

    /// 改装の費用と可否。画面の表示と着工時の請求は、どちらもこの見積もりを使う。
    func renovationQuote(for storeID: UUID, to newType: StoreType) -> RenovationQuote? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let primary = plot(id: store.plotID) else { return nil }
        let existingIDs = Set(store.plotIDs)
        let footprint = footprintPlots(
            startingAt: primary,
            type: newType,
            mode: store.acquisition,
            occupiedBy: store.id,
            requiredExistingIDs: existingIDs
        )
        let added = footprint.filter { !existingIDs.contains($0.id) }
        let constructionBase = demolitionCost(for: added)
            + max(600, max(0, newType.buildCost - store.type.buildCost) * 65 / 100)
        let addedRent = store.acquisition == .lease ? added.reduce(0) { $0 + $1.monthlyRent } : 0
        let addedOverhead = Double(newType.monthlyFixedCost - store.type.monthlyFixedCost)
            * economicCostMultipliers.storeOverhead
        let obstacle: RenovationObstacle? = if !store.isOperational {
            .notOpen
        } else if store.isRenovating {
            .underConstruction
        } else if store.type == newType {
            .sameType
        } else if newType.capacity < store.inventoryCount {
            .tooManyVehicles(limit: newType.capacity)
        } else if !CityAssetCatalog.definition(for: newType.cityAssetID).allowedDistricts.contains(primary.district) {
            .district(primary.district)
        } else if footprint.count < newType.requiredGridCells {
            .noAdjacentLand(cells: max(1, newType.requiredGridCells - store.plotIDs.count))
        } else {
            nil
        }
        return RenovationQuote(
            type: newType,
            footprint: footprint,
            addedPlots: added,
            landCost: landAcquisitionCost(for: added, mode: store.acquisition),
            constructionCost: Int((Double(constructionBase) * economicCostMultipliers.construction).rounded()),
            monthlyCostIncrease: Int(addedOverhead.rounded()) + addedRent,
            weeks: newType.renovationMonths(from: store.type),
            obstacle: obstacle
        )
    }

    @discardableResult
    func renovateStore(_ storeID: UUID, to newType: StoreType) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID }),
              let quote = renovationQuote(for: storeID, to: newType),
              quote.obstacle == nil,
              cash >= quote.cost else { return false }
        let cost = quote.cost
        let added = quote.addedPlots
        cash -= cost
        finance.investingCF -= cost
        stores[index].pendingType = newType
        stores[index].plotIDs = quote.footprint.map(\.id)
        if stores[index].acquisition == .lease {
            stores[index].leaseContracts.append(contentsOf: added.map {
                PlotLeaseContract(
                    plotID: $0.id,
                    monthlyRent: $0.monthlyRent,
                    nextReviewTurn: turn + 48,
                    announcedMonthlyRent: nil
                )
            })
        }
        for cell in added {
            guard let plotIndex = plots.firstIndex(where: { $0.id == cell.id }) else { continue }
            plots[plotIndex].occupant = .player(storeID: storeID)
            plots[plotIndex].structure = .vacant
        }
        stores[index].renovationMonthsRemaining = quote.weeks
        synchronizeParcelUse(for: stores[index])
        recordCityEvent(CityEvent(turn: turn, kind: .storeGrowth, title: "\(stores[index].name)が改装着工", detail: "\(newType.name)へ改装中。完成まで\(stores[index].renovationMonthsRemaining ?? 1)週間です", plotID: stores[index].plotID))
        recalculateAssets()
        assertGridOccupancyIntegrity()
        save()
        return true
    }

    func transferInventory(inventoryID: UUID, from sourceID: UUID, to destinationID: UUID) -> Bool {
        guard sourceID != destinationID,
              let source = stores.firstIndex(where: { $0.id == sourceID }),
              let destination = stores.firstIndex(where: { $0.id == destinationID }),
              stores[destination].inventoryCount + incomingCount(for: destinationID) < stores[destination].type.capacity,
              let batchIndex = stores[source].inventory.firstIndex(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }) else { return false }
        // 車の状態・故障・加工予定ごと移す。自動加工の見送りだけは移動元のベイ事情なので解除する。
        var unit = stores[source].inventory[batchIndex].singleUnit()
        unit.automaticServiceSkipped = false
        stores[source].inventory[batchIndex].count -= 1
        if stores[source].inventory[batchIndex].count == 0 {
            stores[source].inventory.remove(at: batchIndex)
        }
        stores[destination].inventory.append(unit)
        save()
        return true
    }

    /// 4週以上売れていない車のうち、ほかの店のほうが売れやすいものを、差の大きい順に挙げる。
    func stockTransferIdeas(from sourceID: UUID, spareSlots: Int = 1) -> [StockTransferIdea] {
        guard let source = stores.first(where: { $0.id == sourceID && $0.isOperational }) else { return [] }
        let destinations = stores.filter { store in
            store.id != sourceID && store.isOperational
                && store.type.capacity - store.inventoryCount - incomingCount(for: store.id)
                    - bidReservations.filter { $0.storeID == store.id }.count
                    - networkAuctionBidReservations.filter { $0.storeID == store.id }.count >= spareSlots
        }
        guard !destinations.isEmpty else { return [] }
        return source.inventory.compactMap { unit -> StockTransferIdea? in
            guard unit.count > 0, !unit.isInWorkshop, !unit.isReserved, !unit.isProtectedFromAutomaticSales,
                  inventoryAgeWeeks(for: unit) >= 4 else { return nil }
            let current = stockAppeal(of: unit, at: source)
            guard current > 0,
                  let best = destinations.map({ (store: $0, appeal: stockAppeal(of: unit, at: $0)) })
                    .max(by: { $0.appeal < $1.appeal }),
                  best.appeal >= current * 1.3 else { return nil }
            return StockTransferIdea(
                unit: unit, sourceID: sourceID, destinationID: best.store.id, lift: best.appeal / current
            )
        }.sorted { $0.lift > $1.lift }
    }

    /// その店での売れやすさ。地区の需要と売値が高く、同じ車種区分の在庫が少ないほど大きい。
    private func stockAppeal(of unit: InventoryBatch, at store: Store) -> Double {
        guard let district = plot(id: store.plotID)?.district else { return 0 }
        let similar = store.inventory.filter { $0.category == unit.category }.reduce(0) { $0 + $1.count }
            - (store.inventory.contains { $0.id == unit.id } ? 1 : 0)
            + inboundShipments.filter { $0.storeID == store.id && $0.category == unit.category }.reduce(0) { $0 + $1.count }
        let price = saleQuote(for: unit, store: store, district: district).price
        return vehicleDemand(unit.category, in: district) * Double(price) / (1 + 0.35 * Double(similar))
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

    func purchaseNegotiationPreview(_ caseID: UUID, offerPercent: Int) -> (price: Int, closeChance: Double)? {
        guard let item = purchaseCases.first(where: { $0.id == caseID }) else { return nil }
        return purchaseOffer(for: item, percent: offerPercent)
    }

    private func purchaseOffer(
        for item: PurchaseCase, percent: Int, handler: StoreEmployee? = nil
    ) -> (price: Int, closeChance: Double) {
        let offered = item.askingPrice * min(100, max(80, percent)) / 100
        let discount = Double(item.askingPrice - offered) / Double(max(1, item.askingPrice))
        let expertise = stores.first(where: { $0.id == item.storeID }).map {
            effectiveCategoryExpertise(for: $0, category: item.category) * 0.0005
                + effectiveSourceExpertise(for: $0, source: .storePurchase) * 0.0003
        } ?? 0
        let negotiation = handler.map(employeeProcurementCloseAdjustment) ?? 0
        let retryPenalty = Double(item.negotiations) * 0.10
        let rivalGap = item.competitorOffer.map {
            Double($0.price - offered) / Double(max(1, $0.price))
        } ?? 0
        // 競合より安い提示や安値交渉には、ベテランでも覆せない限界がある。
        let rivalFactor = min(1.04, max(0.40, 1 - rivalGap * 1.65))
        let confidence = min(0.92, max(0, 0.80 + expertise + negotiation - retryPenalty))
        let chance = confidence * max(0.10, 1 - discount * 4.1) * rivalFactor
        return (offered, min(0.92, chance))
    }

    func procurementAppraisalAdvice(for caseID: UUID) -> String? {
        guard let item = purchaseCases.first(where: { $0.id == caseID }),
              stores.contains(where: { $0.id == item.storeID }) else { return nil }
        switch storePurchaseDecision(for: item) {
        case .acceptableAtAsking:
            return "査定担当：顧客の希望額でも十分採算が取れる見込みです"
        case .counteroffer(let price, let percent, _):
            return "査定担当：採算性を考えると顧客の希望額は厳しいため、希望額から\(100 - percent)%下げた\(price.currency)であれば採算が取れる見込みです"
        case .decline:
            return "査定担当：今の品ぞろえや値引き後の採算を考えると、今回は見送りを勧めます"
        }
    }

    func storePurchaseDecision(for item: PurchaseCase) -> StorePurchaseDecision {
        guard let store = stores.first(where: { $0.id == item.storeID }),
              store.storePurchasePolicy.matches(category: item.category, modelID: item.modelID) else {
            return .decline
        }
        let expected = purchaseExpectedGrossProfit(for: item) / max(1, item.lotCount)
        let policy = store.storePurchasePolicy
        guard item.suggestedProjectKind == nil else {
            return purchaseDecision(item: item, expectedAtAsking: expected, minimum: policy.minimumGrossProfit)
        }
        // 仕上げを前提としない店頭の提案では値引き余地を確保し、資金の偏りも避ける。
        let comparable = store.inventory.filter { $0.category == item.category }
        guard !comparable.contains(where: { $0.modelID == item.modelID && inventoryAgeWeeks(for: $0) >= 8 }),
              comparable.reduce(0, { $0 + $1.count }) + item.lotCount <= max(3, store.type.capacity / 5) else { return .decline }
        let market = item.asIsExpectedSalePrice
        let room = market * (comparable.isEmpty ? 20 : 24) / 100
        return purchaseDecision(item: item, expectedAtAsking: min(expected, market - item.askingPrice),
                                minimum: max(policy.minimumGrossProfit, room))
    }

    private func purchaseDecision(item: PurchaseCase, expectedAtAsking: Int, minimum: Int) -> StorePurchaseDecision {
        if expectedAtAsking >= minimum {
            return .acceptableAtAsking(price: item.askingPrice, expectedGrossProfit: expectedAtAsking)
        }
        let maximumOffer = item.askingPrice + expectedAtAsking - minimum
        guard maximumOffer > 0 else { return .decline }
        let percent = min(99, maximumOffer * 100 / max(1, item.askingPrice))
        guard percent >= 80 else { return .decline }
        let price = item.askingPrice * percent / 100
        let expectedGrossProfit = expectedAtAsking + item.askingPrice - price
        return .counteroffer(price: price, percent: percent, expectedGrossProfit: expectedGrossProfit)
    }

    func canNegotiatePurchaseCase(_ caseID: UUID) -> Bool {
        guard let item = purchaseCases.first(where: { $0.id == caseID }),
              stores.contains(where: { $0.id == item.storeID }) else { return false }
        return ownerRemainingWorkEffort >= transactionWorkEffort(for: item.category)
    }

    @discardableResult
    func negotiatePurchaseCase(_ caseID: UUID, offerPercent: Int, tradeIn: Bool = false) -> PurchaseNegotiationOutcome {
        guard let caseIndex = purchaseCases.firstIndex(where: { $0.id == caseID }),
              let storeIndex = stores.firstIndex(where: { $0.id == purchaseCases[caseIndex].storeID }),
              let preview = purchaseNegotiationPreview(caseID, offerPercent: offerPercent) else { return .unavailable }
        let item = purchaseCases[caseIndex]
        let total = preview.price * item.lotCount
        guard cash >= total,
              stores[storeIndex].inventoryCount + incomingCount(for: item.storeID) + item.lotCount <= stores[storeIndex].type.capacity,
              ownerRemainingWorkEffort >= transactionWorkEffort(for: item.category),
              consumeOwnerWorkEffort(transactionWorkEffort(for: item.category)) else { return .unavailable }

        stores[storeIndex].pendingPurchaseNegotiations = stores[storeIndex].purchaseNegotiationsThisWeek + 1

        let seed = turn * 83 + item.modelYear * 7 + item.mileage / 1_000 + preview.price * 13 + stores[storeIndex].purchaseNegotiationsThisWeek * 37
        guard marketRoll(seed: seed) < preview.closeChance else {
            let nextAttempt = item.negotiations + 1
            let walkedAway = nextAttempt >= 2 || offerPercent <= 88
            recordSellerReview(item: item, offerPercent: min(100, max(85, offerPercent)), succeeded: false, serviceScore: walkedAway ? 48 : 58)
            if walkedAway {
                competitorAcquiresPurchaseCase(item)
                purchaseCases.remove(at: caseIndex)
            }
            else { purchaseCases[caseIndex].negotiationAttempts = nextAttempt }
            save()
            return .rejected(walkedAway: walkedAway)
        }

        cash -= total
        stores[storeIndex].inventory.append(InventoryBatch(
            modelID: item.modelID,
            category: item.category,
            count: item.lotCount,
            averageCost: preview.price,
            quality: item.condition.quality,
            modelYear: item.modelYear,
            mileage: item.mileage,
            acquiredTurn: turn,
            vehicleIssue: item.hiddenIssue.map {
                VehicleIssueRecord(kind: $0, status: item.issueRevealed ? .disclosed : .hidden)
            },
            condition: item.condition,
            fault: item.fault,
            faultRevealed: item.faultRevealed
        ))
        let source: ProcurementSource = tradeIn ? .tradeIn : .storePurchase
        recordVehicleAcquisition(
            storeID: item.storeID, source: source, modelID: item.modelID,
            category: item.category, count: item.lotCount,
            unitCost: preview.price, cashImpact: total,
            modelYear: item.modelYear, mileage: item.mileage,
            quality: item.condition.quality,
            arrivalTurn: nil,
            dispositionPlan: item.suggestedProjectKind.map { .customization(kind: $0, grade: nil) } ?? .retail
        )
        simulationTransactionHandler?(SimulationVehicleTransaction(
            turn: turn,
            kind: .acquired,
            storeID: item.storeID,
            source: source,
            category: item.category,
            count: item.lotCount,
            revenue: 0,
            cost: total,
            purchaseOrigin: item.origin
        ))
        let purpose = stores[storeIndex].marketPolicy.targetPurpose
        stores[storeIndex].expertise.add(category: item.category, purpose: purpose, source: source, points: 1)
        companyExpertise.add(category: item.category, purpose: purpose, source: source, points: 1)
        if let suggested = item.suggestedProjectKind,
           let inventoryID = stores[storeIndex].inventory.last?.id {
            _ = startWorkshopProject(
                storeID: item.storeID,
                inventoryID: inventoryID,
                kind: suggested,
                fulfillment: .automatic
            )
        }
        recordSellerReview(item: item, offerPercent: min(100, max(85, offerPercent)), succeeded: true, serviceScore: tradeIn ? 90 : 84)
        purchaseCases.remove(at: caseIndex)
        recalculateAssets()
        save()
        return .purchased(price: preview.price * item.lotCount)
    }

    @discardableResult
    func acceptPurchaseCase(_ caseID: UUID, negotiated: Bool = false, tradeIn: Bool = false) -> Bool {
        if case .purchased = negotiatePurchaseCase(caseID, offerPercent: negotiated ? 88 : 100, tradeIn: tradeIn) {
            return true
        }
        return false
    }

    func servicePreview(storeID: UUID, inventoryID: UUID) -> (cost: Int, qualityGain: Int, resultingQuality: Int)? {
        guard let preview = workshopProjectPreview(storeID: storeID, inventoryID: inventoryID, kind: .basicService) else { return nil }
        return (preview.cost, preview.qualityGain, preview.resultingQuality)
    }

    @discardableResult
    func serviceInventory(storeID: UUID, inventoryID: UUID) -> Bool {
        startWorkshopProject(storeID: storeID, inventoryID: inventoryID, kind: .basicService)
    }

    func workshopProjectPreview(
        storeID: UUID,
        inventoryID: UUID,
        kind: WorkshopProjectKind,
        grade requestedGrade: SpecialtyProductGrade? = nil,
        fulfillment requestedMode: WorkFulfillmentMode = .automatic
    ) -> WorkshopProjectPreview? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let batch = store.inventory.first(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }) else { return nil }
        return workshopProjectPreview(for: batch, in: store, kind: kind, grade: requestedGrade, fulfillment: requestedMode)
    }

    /// まだ仕入れていない車も試算できるよう、在庫になくても受け付ける。
    private func workshopProjectPreview(
        for batch: InventoryBatch,
        in store: Store,
        kind: WorkshopProjectKind,
        grade requestedGrade: SpecialtyProductGrade? = nil,
        fulfillment requestedMode: WorkFulfillmentMode = .automatic
    ) -> WorkshopProjectPreview? {
        guard let plot = plot(id: store.plotID),
              let model = VehicleCatalog.entry(id: batch.modelID) else { return nil }
        let storeID = store.id
        let proposedState = kind.productState ?? batch.productState
        let proposedProductKind = MarketProductKind.resolve(
            productState: proposedState,
            isRareClassic: model.isRareClassic
        )
        let isGradeProject = proposedProductKind.supportsGrades
            && ![WorkshopProjectKind.basicService, .repair].contains(kind)
            && (kind != .refurbishment || model.isRareClassic)
        let resolvedGrade = isGradeProject ? (requestedGrade ?? .low) : nil
        let isGradeUpgrade = resolvedGrade.map {
            batch.productState == proposedState && (batch.productGrade ?? .low) < $0
        } ?? false
        let serviceEmployees = store.employees.filter { $0.assignment == .service }
        let activeInventoryProjects = store.inventory.filter {
            $0.workshopProject?.outsourced == false
                && $0.workshopProject?.kind.usesCustomizationBay == kind.usesCustomizationBay
        }.count
        let activeCustomerProjects = kind.usesCustomizationBay
            ? customerCustomizationOrders.filter { $0.storeID == storeID && $0.status == .active }.count
            : 0
        let activeInHouse = activeInventoryProjects + activeCustomerProjects
        let compatibleBays = store.bays(for: kind)
        let hasCompatibleBay = compatibleBays > 0
        let canDoInHouse = compatibleBays > activeInHouse && !serviceEmployees.isEmpty
        let partner = OutsourcePartnerKind.partner(for: kind)
        let fulfillment: WorkFulfillmentMode
        switch requestedMode {
        case .automatic:
            fulfillment = canDoInHouse ? .inHouse : .outsourced
        case .inHouse:
            guard canDoInHouse else { return nil }
            fulfillment = .inHouse
        case .outsourced:
            fulfillment = .outsourced
        }
        let outsourced = fulfillment == .outsourced
        if kind == .camperConversion && batch.category != .minivan { return nil }
        if kind == .workConversion && ![VehicleCategory.minivan, .pickup].contains(batch.category) { return nil }
        if kind == .outdoorConversion && ![VehicleCategory.suv, .pickup, .minivan].contains(batch.category) { return nil }
        if [.streetTuning, .driftTuning, .circuitTuning].contains(kind),
           (!model.isSportTuningBase || model.isRareClassic) { return nil }
        if kind == .liftSeatConversion && ![VehicleCategory.kei, .compact, .minivan].contains(batch.category) { return nil }
        if kind == .wheelchairConversion && ![VehicleCategory.kei, .minivan].contains(batch.category) { return nil }
        if kind == .mobileSalesConversion && ![VehicleCategory.minivan, .pickup].contains(batch.category) { return nil }
        if kind == .kitchenCarConversion && ![VehicleCategory.minivan, .pickup].contains(batch.category) { return nil }
        if kind == .repair && batch.fault == .none { return nil }
        if kind == .basicService && batch.condition.isRetailReady && batch.fault == .none { return nil }
        switch kind {
        case .basicService:
            guard batch.productState == .stock else { return nil }
        case .repair:
            break
        case .refurbishment:
            guard [.stock, .serviced, .repaired].contains(batch.productState) || isGradeUpgrade else { return nil }
        case .camperConversion, .workConversion, .outdoorConversion,
             .streetTuning, .driftTuning, .circuitTuning,
             .liftSeatConversion, .wheelchairConversion,
             .mobileSalesConversion, .kitchenCarConversion:
            guard [.stock, .serviced, .repaired, .refurbished].contains(batch.productState) || isGradeUpgrade else { return nil }
        }
        let currentQuality = Int((batch.quality * 100).rounded())
        let retailQuote = restorationQuote(
            category: batch.category,
            fault: batch.fault,
            condition: batch.condition,
            storeID: nil
        )
        var baseCost: Int
        var requiredWork: Int
        let requestedGain: Int
        let targetState: VehicleProductState
        switch kind {
        case .basicService:
            baseCost = max(1, retailQuote.baseCost); requiredWork = 5
            requestedGain = max(0, retailQuote.targetCondition.score - batch.condition.score)
            targetState = .serviced
        case .repair:
            requiredWork = switch batch.fault {
            case .none: 0
            case .minor: 8
            case .major: 16
            case .immobile: 24
            }
            baseCost = max(1, retailQuote.baseCost)
            requestedGain = max(0, retailQuote.targetCondition.score - batch.condition.score)
            targetState = .repaired
        case .refurbishment:
            baseCost = max(80, Int(Double(model.baseWholesalePrice) * (model.isRareClassic ? 0.52 : 0.28)))
            requiredWork = 20; requestedGain = currentQuality < 65 ? 15 : 10; targetState = .refurbished
        case .camperConversion:
            baseCost = max(180, Int(Double(model.baseWholesalePrice) * 0.90)); requiredWork = 30; requestedGain = 3; targetState = .camper
        case .workConversion:
            baseCost = max(45, Int(Double(batch.category.purchaseCost) * 0.22)); requiredWork = 18; requestedGain = 2; targetState = .workCargo
        case .outdoorConversion:
            baseCost = max(35, Int(Double(batch.category.purchaseCost) * 0.18)); requiredWork = 16; requestedGain = 2; targetState = .outdoor
        case .streetTuning:
            baseCost = max(70, Int(Double(model.referenceRetailPrice) * 0.22)); requiredWork = 18; requestedGain = 3; targetState = .sportStreet
        case .driftTuning:
            baseCost = max(120, Int(Double(model.referenceRetailPrice) * 0.38)); requiredWork = 24; requestedGain = 4; targetState = .sportDrift
        case .circuitTuning:
            baseCost = max(180, Int(Double(model.referenceRetailPrice) * 0.55)); requiredWork = 30; requestedGain = 5; targetState = .sportCircuit
        case .liftSeatConversion:
            baseCost = max(65, Int(Double(model.referenceRetailPrice) * 0.22)); requiredWork = 18; requestedGain = 2; targetState = .welfareLiftSeat
        case .wheelchairConversion:
            baseCost = max(110, Int(Double(model.referenceRetailPrice) * 0.40)); requiredWork = 22; requestedGain = 3; targetState = .welfareWheelchair
        case .mobileSalesConversion:
            baseCost = max(90, Int(Double(model.referenceRetailPrice) * 0.30)); requiredWork = 22; requestedGain = 2; targetState = .mobileSales
        case .kitchenCarConversion:
            baseCost = max(170, Int(Double(model.referenceRetailPrice) * 0.60)); requiredWork = 30; requestedGain = 3; targetState = .kitchenCar
        }
        if let resolvedGrade {
            if isGradeUpgrade {
                let currentRank = (batch.productGrade ?? .low).rank
                requiredWork = max(5, (resolvedGrade.rank - currentRank) * 10)
            } else {
                let workMultiplier: Double = switch resolvedGrade {
                case .low: 1.0
                case .middle: 1.5
                case .high: 2.0
                }
                requiredWork = Int((Double(requiredWork) * workMultiplier).rounded(.up))
            }
        }
        let gradeCostMultiplier: Double
        if let resolvedGrade {
            let currentMultiplier = isGradeUpgrade ? (batch.productGrade ?? .low).costMultiplier : 0
            gradeCostMultiplier = max(0, resolvedGrade.costMultiplier - currentMultiplier)
        } else {
            gradeCostMultiplier = 1
        }
        baseCost = max(1, Int((Double(baseCost) * gradeCostMultiplier * economicCostMultipliers.repair).rounded()))
        let outsourceBaselineCost = Int((Double(baseCost) * partner.costMultiplier).rounded())
        let staffDiscount = outsourced || serviceEmployees.isEmpty
            ? 0
            : employeeServiceCostDiscount(for: storeID)
        let facilityDiscount = outsourced || !hasCompatibleBay ? 0 : 30
        let finalCostRate = max(30, 100 - staffDiscount - facilityDiscount)
        let cost = max(1, Int((Double(outsourceBaselineCost) * Double(finalCostRate) / 100).rounded()))
        let bestSkill = serviceEmployees.map(\.serviceSkill).max() ?? 35
        let inHouseCap = min(model.isRareClassic ? 92 : 96, (model.isRareClassic ? 82 : 85) + bestSkill / 8)
        let qualityCap = outsourced ? (model.isRareClassic ? 86 : 90) : inHouseCap
        let resultingCondition: VehicleConditionProfile
        if [.basicService, .repair].contains(kind) {
            let target = batch.condition.restoredForRetail
            resultingCondition = VehicleConditionProfile(
                exterior: min(qualityCap, target.exterior),
                interior: min(qualityCap, target.interior),
                mechanical: min(qualityCap, target.mechanical)
            )
        } else {
            resultingCondition = VehicleConditionProfile(
                exterior: min(qualityCap, batch.condition.exterior + requestedGain),
                interior: min(qualityCap, batch.condition.interior + requestedGain),
                mechanical: min(qualityCap, batch.condition.mechanical + requestedGain)
            )
        }
        let resultingQuality = resultingCondition.score
        var projected = batch
        projected.condition = resultingCondition
        projected.averageCost += cost
        projected.valueAddedInvestment += cost
        projected.productState = targetState
        projected.productGrade = resolvedGrade
        projected.workshopProject = nil
        let baseVehicleMarketValue = vehicleRetailValue(
            modelID: projected.modelID,
            category: projected.category,
            modelYear: projected.modelYear,
            mileage: projected.mileage,
            quality: projected.quality,
            in: plot.district
        )
        let marketValue = baseVehicleMarketValue + productizationMarketValueAddition(for: projected)
        let disclosedIssueFactor = projected.disclosedIssue?.disclosedValueFactor ?? 1.0
        let projectedPurpose = targetState.purpose ?? store.marketPolicy.targetPurpose
        let purposeValue = productPurposeValueFactor(for: projected, purpose: projectedPurpose)
        let projectedKey = MarketSegmentKey(
            district: plot.district,
            category: projected.category,
            purpose: projectedPurpose,
            productKind: proposedProductKind
        )
        let listPricingFactor = store.priceIndex
            * inventoryAgingValueFactor(for: projected)
            * specialtyMarketFactor(for: projected, in: plot.district)
            * disclosedIssueFactor
        let rawListPrice = max(25, Int(Double(marketValue) * listPricingFactor))
        let baseVehiclePrice = max(25, Int(Double(baseVehicleMarketValue) * listPricingFactor))
        let valueSupportedPrice = max(
            rawListPrice,
            customizationValueSupportedPrice(
                for: projected,
                baseVehiclePrice: baseVehiclePrice
            ) ?? 0
        )
        let uncappedProjectedPrice = max(25, Int(
            Double(marketValue)
                * listPricingFactor
                * purposeValue
                * segmentWillingnessFactor(
                    for: projectedKey,
                    store: store,
                    productState: targetState,
                    grade: resolvedGrade
                )
        ))
        let specialtyPriceCap = resolvedGrade != nil
            ? max(
                valueSupportedPrice,
                Int(specialtyReferenceRetail(for: model) * specialtyPriceCeiling(
                    for: proposedProductKind,
                    productState: targetState,
                    grade: resolvedGrade
                ))
            )
            : nil
        let projectedPrice = max(
            valueSupportedPrice,
            specialtyPriceCap.map { min(uncappedProjectedPrice, $0) } ?? uncappedProjectedPrice
        )
        let labor = max(1, store.weeklyWorkshopLabor)
        let effectiveExpertise = min(100, store.expertise.project(kind) + companyExpertise.project(kind) * 0.25)
        let expertiseEfficiency = 1 + min(0.20, effectiveExpertise / 500)
        let effectiveLabor = max(1, Int((Double(labor) * expertiseEfficiency).rounded()))
        let estimatedWeeks = outsourced
            ? max(1, Int(ceil(Double(requiredWork) / 20.0)) + partner.extraWeeks + kind.completionInspectionWeeks)
            : Int(ceil(Double(requiredWork) / Double(min(20, effectiveLabor)))) + kind.completionInspectionWeeks
        return WorkshopProjectPreview(
            kind: kind,
            grade: resolvedGrade,
            cost: cost,
            outsourceBaselineCost: outsourceBaselineCost,
            staffDiscount: staffDiscount,
            facilityDiscount: facilityDiscount,
            finalCostRate: finalCostRate,
            requiredWork: requiredWork,
            estimatedWeeks: estimatedWeeks,
            qualityGain: resultingQuality - currentQuality,
            resultingQuality: resultingQuality,
            resultingCondition: resultingCondition,
            projectedSalePrice: projectedPrice,
            outsourced: outsourced,
            fulfillmentMode: fulfillment,
            outsourcePartner: outsourced ? partner : nil,
            qualityCap: qualityCap
        )
    }

    @discardableResult
    func startWorkshopProject(
        storeID: UUID,
        inventoryID: UUID,
        kind: WorkshopProjectKind,
        grade: SpecialtyProductGrade? = nil,
        fulfillment: WorkFulfillmentMode = .automatic
    ) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }),
              let preview = workshopProjectPreview(storeID: storeID, inventoryID: inventoryID, kind: kind, grade: grade, fulfillment: fulfillment),
              cash >= preview.cost else { return false }
        let activeInventoryProjects = stores[storeIndex].inventory.filter {
            $0.workshopProject?.outsourced == false
                && $0.workshopProject?.kind.usesCustomizationBay == kind.usesCustomizationBay
        }.count
        let activeCustomerProjects = kind.usesCustomizationBay
            ? customerCustomizationOrders.filter { $0.storeID == storeID && $0.status == .active }.count
            : 0
        let activeInHouse = activeInventoryProjects + activeCustomerProjects
        guard preview.outsourced || activeInHouse < stores[storeIndex].bays(for: kind) else { return false }

        let original = stores[storeIndex].inventory[batchIndex]
        if original.count > 1 {
            stores[storeIndex].inventory[batchIndex].count = 1
            stores[storeIndex].inventory.append(InventoryBatch(
                modelID: original.modelID,
                category: original.category,
                count: original.count - 1,
                averageCost: original.averageCost,
                quality: original.quality,
                modelYear: original.modelYear,
                mileage: original.mileage,
                acquiredTurn: original.acquiredTurn,
                productState: original.productState,
                productGrade: original.productGrade,
                valueAddedInvestment: original.valueAddedInvestment,
                vehicleIssue: original.vehicleIssue,
                condition: original.condition,
                fault: original.fault,
                faultRevealed: original.faultRevealed,
                automaticServiceSkipped: original.automaticServiceSkipped
            ))
        }
        cash -= preview.cost
        finance.operatingCF -= preview.cost
        stores[storeIndex].inventory[batchIndex].averageCost += preview.cost
        stores[storeIndex].inventory[batchIndex].valueAddedInvestment += preview.cost
        stores[storeIndex].inventory[batchIndex].workshopProject = VehicleWorkshopProject(
            kind: kind,
            targetGrade: preview.grade,
            requiredWork: preview.requiredWork,
            remainingWork: preview.requiredWork,
            cost: preview.cost,
            qualityGain: preview.qualityGain,
            targetCondition: preview.resultingCondition,
            startedTurn: turn,
            priority: 0,
            outsourced: preview.outsourced,
            outsourcePartner: preview.outsourcePartner,
            outsourcedWeeksRemaining: preview.outsourced ? preview.estimatedWeeks : 0,
            inspectionWeeksRemaining: preview.outsourced ? 0 : kind.completionInspectionWeeks
        )
        recalculateAssets()
        save()
        return true
    }

    @discardableResult
    func setWorkshopPriority(storeID: UUID, inventoryID: UUID, priority: Int) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.id == inventoryID }),
              stores[storeIndex].inventory[batchIndex].workshopProject != nil else { return false }
        stores[storeIndex].inventory[batchIndex].workshopProject?.priority = min(3, max(0, priority))
        save()
        return true
    }

    func declinePurchaseCase(_ caseID: UUID) {
        if let item = purchaseCases.first(where: { $0.id == caseID }) {
            recordSellerReview(item: item, offerPercent: nil, succeeded: false, serviceScore: 42, declinedByStore: true)
            competitorAcquiresPurchaseCase(item)
        }
        purchaseCases.removeAll { $0.id == caseID }
        save()
    }

    private func competitorAcquiresPurchaseCase(_ item: PurchaseCase) {
        guard let offer = item.competitorOffer,
              let competitorIndex = competitors.firstIndex(where: { $0.id == offer.competitorID }),
              let district = stores.first(where: { $0.id == item.storeID }).flatMap({ plot(id: $0.plotID)?.district }),
              let branch = competitorPurchaseBranch(
                  of: competitors[competitorIndex], lotCount: item.lotCount, condition: item.condition,
                  district: district, unitPrice: { _ in offer.price }
              ) else { return }
        competitors[competitorIndex].cash -= offer.price * item.lotCount
        addCompetitorInventory(
            competitorIndex: competitorIndex, branchIndex: branch.index,
            category: item.category, purpose: offer.purpose, count: item.lotCount,
            unitCost: offer.price, quality: item.condition.quality, productState: .stock
        )
        competitors[competitorIndex].expertise.add(category: item.category, purpose: offer.purpose, source: .storePurchase, points: 1)
        refreshCompetitorPurchaseOffers()
    }

    func borrow(_ amount: Int) {
        guard amount > 0, debt + amount <= borrowingLimit else { return }
        debt += amount; cash += amount; finance.financingCF += amount
        if cash >= -2_000 { financialDistressWeeks = 0 }
        save()
    }

    func repay(_ amount: Int) {
        let actual = min(amount, debt, cash)
        debt -= actual; cash -= actual; finance.financingCF -= actual
        save()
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

    private var weeklyInterestExpense: Int {
        max(0, Int((Double(debt) * effectiveAnnualBorrowingRatePercent / 100 / 52).rounded()))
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

    private func makeVehicleCashSummary(from transactions: [VehicleTransactionRecord]) -> WeeklyVehicleCashSummary {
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

    private func recordVehicleAcquisition(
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
        dispositionPlan: InventoryDispositionPlan
    ) {
        guard let store = stores.first(where: { $0.id == storeID }) else { return }
        let baseRetail = plot(id: store.plotID).map {
            vehicleRetailValue(modelID: modelID, category: category, modelYear: modelYear, mileage: mileage, quality: quality, in: $0.district)
        } ?? max(unitCost, category.purchaseCost * 13 / 10)
        let customizationCost: Int
        let valueMultiplier: Double
        switch dispositionPlan.plannedProject {
        case .camperConversion: customizationCost = Int(Double(unitCost) * 0.75); valueMultiplier = 1.65
        case .refurbishment: customizationCost = Int(Double(unitCost) * 0.35); valueMultiplier = 1.42
        case .streetTuning, .driftTuning, .circuitTuning: customizationCost = Int(Double(unitCost) * 0.30); valueMultiplier = 1.38
        case .mobileSalesConversion, .kitchenCarConversion: customizationCost = Int(Double(unitCost) * 0.55); valueMultiplier = 1.55
        case .wheelchairConversion, .liftSeatConversion: customizationCost = Int(Double(unitCost) * 0.38); valueMultiplier = 1.45
        case .workConversion, .outdoorConversion: customizationCost = Int(Double(unitCost) * 0.22); valueMultiplier = 1.32
        case .basicService, .repair: customizationCost = Int(Double(unitCost) * 0.12); valueMultiplier = 1.18
        case nil: customizationCost = 0; valueMultiplier = 1
        }
        let expectedSale = Int(Double(baseRetail) * valueMultiplier)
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

    private func recordVehicleSale(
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

    private func makeMonthlyPLReport(year: Int, month: Int) -> MonthlyPLReport {
        let weeks = reports
            .filter { $0.year == year && $0.month == month }
            .sorted { $0.week < $1.week }
        return monthlySummary(id: UUID(), year: year, month: month, weeks: weeks,
                              endingCash: cash, debt: debt, inventoryAssets: inventoryAssetValue(),
                              companyValue: companyValue)
    }

    private func monthlySummary(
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

    func catchmentStrength(for store: Store) -> Double {
        guard let plot = plot(id: store.plotID) else { return 0.7 }
        let district = district(for: plot)
        let marketing = 0.78 + min(0.42, Double(store.advertising) / 520)
        let competitivePressure = max(0.58, 1.15 - district.competition * 0.22)
        return min(1.35, max(0.55, store.reputation * marketing * plot.access * competitivePressure))
    }

    func profitabilityScore(for plot: LandPlot) -> Double {
        let sales = estimatedSales(for: plot).upperBound
        let cost = Double(plot.monthlyRent + StoreType.standard.monthlyFixedCost)
        return Double(sales * 35) / max(1, cost)
    }

    private func isAvailable(_ occupant: PlotOccupant) -> Bool {
        if case .available = occupant { return true }
        return false
    }

    private func assertGridOccupancyIntegrity() {
#if DEBUG
        let issues = gridOccupancyIssues
        assert(issues.isEmpty, issues.map(\.description).joined(separator: "\n"))
#endif
    }

    private func footprintPlots(
        startingAt plot: LandPlot,
        type: StoreType,
        mode: AcquisitionMode?,
        occupiedBy storeID: UUID?,
        requiredExistingIDs: Set<Int>
    ) -> [LandPlot] {
        GridStorePlacementAdapter.footprintPlots(
            startingAt: plot,
            type: type,
            plots: plots,
            map: CityMapDefinition.suihama,
            acquisitionMode: mode,
            occupiedBy: storeID,
            requiredExistingIDs: requiredExistingIDs
        )
    }

    private func competitorCount(in district: DistrictKind) -> Int {
        competitors.reduce(0) { $0 + $1.plotIDs.compactMap { plot(id: $0) }.filter { $0.district == district }.count }
    }

    private func demandFit(store: Store, district: District) -> Double {
        let stocked = store.inventory.filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }
        guard !stocked.isEmpty else { return 0.45 }
        let weighted = stocked.reduce(0.0) { $0 + (district.demands[$1.category] ?? 0.7) * Double($1.count) }
        return weighted / Double(max(1, store.inventoryCount)) * store.reputation
    }

    private func policyBuyerFactor(_ policy: StoreMarketPolicy, category: VehicleCategory?) -> Double {
        guard let category, !policy.priorityCategories.isEmpty else { return 1 }
        return policy.priorityCategories.contains(category) ? 1.20 : 0.90
    }

    private func policyOriginFactor(_ policy: StoreMarketPolicy, origin: VehicleOrigin?) -> Double {
        guard let origin, !policy.priorityOrigins.isEmpty else { return 1 }
        return policy.priorityOrigins.contains(origin) ? 1.20 : 0.90
    }

    func effectiveCategoryExpertise(for store: Store, category: VehicleCategory) -> Double {
        min(100, store.expertise.category(category) + companyExpertise.category(category) * 0.25)
    }

    func effectivePurposeExpertise(for store: Store, purpose: CustomerPurpose) -> Double {
        min(100, store.expertise.purpose(purpose) + companyExpertise.purpose(purpose) * 0.25)
    }

    func effectiveSourceExpertise(for store: Store, source: ProcurementSource) -> Double {
        min(100, store.expertise.source(source) + companyExpertise.source(source) * 0.25)
    }

    private func brandProjectKind(for productKind: MarketProductKind) -> WorkshopProjectKind {
        switch productKind {
        case .standard: .basicService
        case .repaired: .repair
        case .refurbished, .collector: .refurbishment
        case .camper: .camperConversion
        case .workCargo: .workConversion
        case .outdoor: .outdoorConversion
        case .sportTuned: .streetTuning
        case .welfare: .wheelchairConversion
        case .mobileSales: .mobileSalesConversion
        case .kitchenCar: .kitchenCarConversion
        }
    }

    func specialtyBrandProfile(for store: Store, productKind: MarketProductKind) -> SpecialtyBrandProfile {
        let projects = SpecialtyShop(productKind: productKind).map(\.projects)?
            .filter { MarketProductKind.resolve(productState: $0.productState ?? .stock, isRareClassic: productKind == .collector) == productKind }
        let expertise = specialtyExpertise(for: store, projects: projects ?? [brandProjectKind(for: productKind)])
        let recentSales = store.segmentRecords.reduce(0) { total, item in
            guard item.key.productKind == productKind else { return total }
            return total + item.value
                .filter { $0.turn >= max(0, turn - 11) }
                .reduce(0) { $0 + $1.playerSales }
        }
        let reputationPoints = min(15, max(0, (store.reputation - 0.40) / 0.85 * 15))
        let advertisingPoints = min(15, Double(store.advertising) / 20)
        let reviewConfidence = min(1, Double(store.reviewCount) / 12)
        let reviewPoints = Double(store.averageReviewScore ?? 50) / 100 * reviewConfidence * 10
        let salesPoints = min(25, Double(recentSales) * 2.5)
        let recognition = min(
            100,
            max(0, Int((expertise * 0.35 + salesPoints + reputationPoints + advertisingPoints + reviewPoints).rounded()))
        )
        let storeDistrict = plot(id: store.plotID)?.district
        let relevantCategories = Set(nicheCategories(for: productKind))
        let currentTrend = segmentTrends
            .filter {
                $0.kind.productKind == productKind
                    && (storeDistrict.map($0.districts.contains) ?? false)
                    && !$0.categories.isDisjoint(with: relevantCategories)
            }
            .map { $0.multiplier(at: turn) }
            .max() ?? 1
        let trendBonus = max(0, currentTrend - 1)
        let establishedRecognition = max(0, Double(recognition - 30) / 70)
        let firstMoverBonus = Int((trendBonus * establishedRecognition * 40).rounded())
        return SpecialtyBrandProfile(
            productKind: productKind,
            recognition: recognition,
            expertise: Int(expertise.rounded()),
            recentSales: recentSales,
            firstMoverBonusPercent: firstMoverBonus
        )
    }

    func specialtyBrandProfiles(for store: Store) -> [SpecialtyBrandProfile] {
        [.sportTuned, .welfare, .mobileSales, .kitchenCar, .camper, .outdoor, .collector, .workCargo, .refurbished]
            .map { specialtyBrandProfile(for: store, productKind: $0) }
            .sorted {
                $0.recognition == $1.recognition
                    ? $0.productKind.rawValue < $1.productKind.rawValue
                    : $0.recognition > $1.recognition
            }
    }

    // MARK: 専門店の認定

    private func specialtyExpertise(for store: Store, projects: [WorkshopProjectKind]) -> Double {
        min(100, projects.reduce(0) { $0 + store.expertise.project($1) + companyExpertise.project($1) * 0.25 })
    }

    /// 専門店が扱う車種。
    func specialtyCategories(for shop: SpecialtyShop) -> [VehicleCategory] {
        nicheCategories(for: shop.productKinds[0])
    }

    private func matchesPolicy(_ policy: StoreMarketPolicy, shop: SpecialtyShop) -> Bool {
        (shop.purposes.isEmpty || shop.purposes.contains(policy.targetPurpose))
            && !policy.priorityCategories.isDisjoint(with: specialtyCategories(for: shop))
    }

    /// 認定の条件に合い、持ち込みの依頼も届く方針か。
    func receivesOrders(_ policy: StoreMarketPolicy, for shop: SpecialtyShop) -> Bool {
        matchesPolicy(policy, shop: shop) && shop.orderPurposes.contains(policy.targetPurpose)
    }

    /// 次週から専門店の方針に切り替わる予定か。
    func isPreparing(_ shop: SpecialtyShop, at store: Store) -> Bool {
        store.pendingMarketPolicy.map { receivesOrders($0, for: shop) } == true
    }

    /// 狙う用途と重点車種だけを、専門店に合わせて変える。
    private func focused(_ policy: StoreMarketPolicy, on shop: SpecialtyShop) -> StoreMarketPolicy {
        guard !receivesOrders(policy, for: shop) else { return policy }
        var focused = policy
        if !shop.orderPurposes.contains(policy.targetPurpose) { focused.targetPurpose = shop.orderPurposes[0] }
        focused.priorityCategories = Set(specialtyCategories(for: shop).prefix(3))
        focused.normalize()
        return focused
    }

    /// 店の方針を専門店に合わせる。反映は次週から。
    func focusStore(_ storeID: UUID, on shop: SpecialtyShop) {
        guard let index = stores.firstIndex(where: { $0.id == storeID }) else { return }
        let policy = focused(stores[index].pendingMarketPolicy ?? stores[index].marketPolicy, on: shop)
        stores[index].pendingMarketPolicy = policy == stores[index].marketPolicy ? nil : policy
        save()
    }

    func specialtyProgress(for store: Store, shop: SpecialtyShop) -> SpecialtyProgress {
        let recognition = shop.productKinds.map { specialtyBrandProfile(for: store, productKind: $0).recognition }.max() ?? 0
        let classicStock = store.inventory.reduce(0) { $0 + ($1.isRareClassic ? $1.count : 0) }
        // 費用の軽いものから並べ、高額な設備は実績ができてから考えてもらう。
        let requirements = [
            SpecialtyRequirement(kind: .policy, current: matchesPolicy(store.marketPolicy, shop: shop) ? 1 : 0, target: 1),
            SpecialtyRequirement(kind: .projects, current: shop.projects.reduce(0) { $0 + (store.completedProjects[$1] ?? 0) }, target: shop.requiredProjects),
            SpecialtyRequirement(kind: .sales, current: shop.productKinds.reduce(0) { $0 + (store.lifetimeProductSales[$1] ?? 0) }, target: shop.requiredSales),
            SpecialtyRequirement(kind: .classicStock, current: classicStock, target: shop.requiredClassicStock),
            SpecialtyRequirement(kind: .technician, current: store.employees.filter { $0.assignment == .service }.count, target: 1),
            SpecialtyRequirement(kind: .facility, current: store.facilities.contains(shop.facility) ? 1 : 0, target: 1),
            SpecialtyRequirement(kind: .expertise, current: Int(specialtyExpertise(for: store, projects: shop.projects)), target: shop.requiredExpertise),
            SpecialtyRequirement(kind: .recognition, current: recognition, target: SpecialtyShop.requiredRecognition)
        ].filter { $0.target > 0 }
        let isCertified = !store.certifiedSpecialties.isDisjoint(with: shop.productKinds)
        let isActive = isCertified && requirements.allSatisfy {
            ![.policy, .technician, .facility].contains($0.kind) || $0.isMet
        }
        return SpecialtyProgress(
            shop: shop,
            isCertified: isCertified,
            tier: isActive ? (recognition >= 80 ? 3 : recognition >= 60 ? 2 : 1) : 0,
            recognition: recognition,
            requirements: requirements
        )
    }

    /// 効果が出ている専門店の認定。複数あれば認定Lv.の高いもの。
    func activeSpecialty(of store: Store) -> SpecialtyProgress? {
        guard !store.certifiedSpecialties.isEmpty else { return nil }
        return SpecialtyShop.allCases.map { specialtyProgress(for: store, shop: $0) }
            .filter { $0.tier > 0 }
            .max { $0.tier < $1.tier }
    }

    func specialtyCertificationTier(for store: Store, productKind: MarketProductKind) -> Int {
        guard store.certifiedSpecialties.contains(productKind),
              let shop = SpecialtyShop(productKind: productKind) else { return 0 }
        return specialtyProgress(for: store, shop: shop).tier
    }

    private func updateSpecialtyCertifications(notes: inout [String]) {
        for storeIndex in stores.indices where stores[storeIndex].isOperational {
            for shop in SpecialtyShop.allCases {
                let store = stores[storeIndex]
                let progress = specialtyProgress(for: store, shop: shop)
                guard !progress.isCertified, progress.next == nil else { continue }
                stores[storeIndex].certifiedSpecialties.formUnion(shop.productKinds)
                notes.append("\(store.name)が\(shop.name)として認定されました")
                recordCityEvent(CityEvent(
                    turn: turn,
                    kind: .milestone,
                    title: "\(shop.name)認定",
                    detail: shop == .classic
                        ? "\(store.name)の希少車ネットワークが開通し、広域から指名客が訪れます"
                        : "\(store.name)に地区外からの指名客・買取紹介・持ち込み改造が増えます",
                    district: plot(id: store.plotID)?.district,
                    plotID: store.plotID
                ))
            }
        }
    }

    private func certifiedSpecialtyCloseBonus(for store: Store, batch: InventoryBatch) -> Double {
        let productKind = marketProductKind(for: batch)
        guard let shop = SpecialtyShop(productKind: productKind) else { return 0 }
        return shop.closeBonus(tier: specialtyCertificationTier(for: store, productKind: productKind))
    }

    func storeRecognitionScore(for store: Store) -> Int {
        let reputation = min(45, max(0, (store.reputation - 0.40) / 0.85 * 45))
        let advertising = min(25, Double(store.advertising) / 16)
        let reviews = min(20, Double(store.reviewCount) * Double(store.averageReviewScore ?? 50) / 100)
        let national = min(10, max(0, (nationalBrandStrength - 0.48) / 0.97 * 10))
        return min(100, max(0, Int((reputation + advertising + reviews + national).rounded())))
    }

    func specialtyBrandAttractionMultiplier(for store: Store, key: MarketSegmentKey) -> Double {
        guard key.productKind.isNiche else { return 1 }
        let recognition = Double(specialtyBrandProfile(for: store, productKind: key.productKind).recognition) / 100
        let establishedRecognition = max(0, (recognition - 0.30) / 0.70)
        let boom = max(0, activeTrendMultiplier(for: key) - 1)
        return min(1.50, 1 + boom * establishedRecognition * 0.40)
    }

    func derivedBusinessName(for store: Store) -> String {
        if let specialty = activeSpecialty(of: store) { return specialty.shop.name }
        let category = VehicleCategory.allCases.map { (effectiveCategoryExpertise(for: store, category: $0), "\($0.name)に強い店") }
        let purpose = CustomerPurpose.allCases.map { (effectivePurposeExpertise(for: store, purpose: $0), "\($0.name)に強い店") }
        let project = WorkshopProjectKind.allCases.map {
            (min(100, store.expertise.project($0) + companyExpertise.project($0) * 0.25), "\($0.name)に強い店")
        }
        let source = ProcurementSource.allCases.map {
            (min(100, store.expertise.source($0) + companyExpertise.source($0) * 0.25), "\($0.name)に強い店")
        }
        guard let best = (category + purpose + project + source).max(by: { $0.0 < $1.0 }), best.0 >= 15 else { return "総合中古車店" }
        return best.1
    }

    func regionalNicheLeaderKey(for store: Store) -> MarketSegmentKey? {
        guard let district = plot(id: store.plotID)?.district else { return nil }
        return store.segmentRecords.compactMap { key, records -> (MarketSegmentKey, Int)? in
            guard key.district == district, key.productKind.isNiche else { return nil }
            let ownSales = records.filter { $0.turn >= turn - 7 }.reduce(0) { $0 + $1.playerSales }
            guard ownSales >= 4 else { return nil }
            let otherStoreBest = stores.filter { $0.id != store.id }.map { other in
                (other.segmentRecords[key] ?? []).filter { $0.turn >= turn - 7 }.reduce(0) {
                    $0 + $1.playerSales
                }
            }.max() ?? 0
            let competitorBest = competitors.map { competitor in
                (competitor.segmentRecords[key] ?? []).filter { $0.turn >= turn - 7 }.reduce(0) {
                    $0 + $1.competitorSales
                }
            }.max() ?? 0
            guard ownSales > max(otherStoreBest, competitorBest) else { return nil }
            return (key, ownSales)
        }.max(by: { $0.1 < $1.1 })?.0
    }

    func regionalNicheLeaderLabel(for store: Store) -> String? {
        guard let key = regionalNicheLeaderKey(for: store) else { return nil }
        return "地域ニッチNo.1・\(key.productKind.name)"
    }

    private func facilityBuyerFactor(_ store: Store, category: VehicleCategory?, origin: VehicleOrigin? = nil, purpose: CustomerPurpose?) -> Double {
        var factor = 1.0
        if store.facilities.contains(.kidsSpace), purpose == .family {
            factor *= 1.18
        }
        if store.facilities.contains(.corporateDesk), [.corporate, .work].contains(purpose) {
            factor *= 1.22
        }
        if store.facilities.contains(.importLounge), origin == .imported {
            factor *= 1.18
        }
        return factor
    }

    private func facilitySellerFactor(_ store: Store, category: VehicleCategory, origin: VehicleOrigin? = nil) -> Double {
        var factor = store.facilities.contains(.serviceWorkshop) ? 1.24 : 1.0
        if store.facilities.contains(.corporateDesk),
           [.kei, .compact, .sedan, .minivan, .pickup].contains(category) {
            factor *= 1.42
        }
        if store.facilities.contains(.importLounge), origin == .imported {
            factor *= 1.18
        }
        return factor
    }

    func buyerAttractionFactor(for store: Store, category: VehicleCategory?, origin: VehicleOrigin? = nil, purpose: CustomerPurpose? = nil) -> Double {
        let expertise = category.map { 1 + effectiveCategoryExpertise(for: store, category: $0) * 0.0018 } ?? 1
        return policyBuyerFactor(store.marketPolicy, category: category)
            * policyOriginFactor(store.marketPolicy, origin: origin)
            * facilityBuyerFactor(store, category: category, origin: origin, purpose: purpose) * expertise
    }

    /// 月額広告0〜500で集客係数0.80〜1.60。広告投資の差が来客へ明確に表れる。
    func advertisingAttractionFactor(_ advertising: Int) -> Double {
        let effectiveAdvertising = Double(advertising) / economicCostMultipliers.advertising
        return 0.80 + 0.80 * min(1, max(0, effectiveAdvertising / 500))
    }

    func sellerAttractionFactor(for store: Store, category: VehicleCategory, origin: VehicleOrigin? = nil) -> Double {
        let policyFactor: Double
        if store.marketPolicy.priorityCategories.isEmpty {
            policyFactor = 1
        } else {
            policyFactor = store.marketPolicy.priorityCategories.contains(category) ? 1.75 : 0.35
        }
        return policyFactor * policyOriginFactor(store.marketPolicy, origin: origin)
            * facilitySellerFactor(store, category: category, origin: origin)
            * (1 + effectiveCategoryExpertise(for: store, category: category) * 0.0015)
    }

    func procurementLotSize(for store: Store, category: VehicleCategory, seed: Int) -> Int {
        let isCorporateFleet = store.marketPolicy.targetPurpose == .corporate
            && store.facilities.contains(.corporateDesk)
            && [.kei, .compact, .sedan, .minivan, .pickup].contains(category)
        return isCorporateFleet ? 2 + abs(seed % 3) : 1
    }

    private func facilityMarketFactor(_ store: Store) -> Double {
        1 + min(0.24, Double(store.facilities.count) * 0.06)
            // 固定客の紹介。50組で上限に届く。
            + min(0.20, Double(store.customers.count) * 0.004)
    }

    private func facilityCloseAdjustment(store: Store, category: VehicleCategory, origin: VehicleOrigin? = nil, purpose: CustomerPurpose? = nil) -> Double {
        var adjustment = 0.0
        if store.facilities.contains(.kidsSpace), purpose == .family {
            adjustment += 0.08
        }
        if store.facilities.contains(.corporateDesk), [.corporate, .work].contains(purpose) {
            adjustment += 0.07
        }
        if store.facilities.contains(.importLounge), origin == .imported {
            adjustment += 0.07
        }
        return adjustment
    }

    func facilitySalesCloseBonus(
        for store: Store,
        category: VehicleCategory,
        origin: VehicleOrigin? = nil,
        purpose: CustomerPurpose
    ) -> Double {
        facilityCloseAdjustment(store: store, category: category, origin: origin, purpose: purpose)
    }

    private func deterministicVariation(seed: Int) -> Double {
        let value = abs((seed &* 1_103_515_245 &+ 12_345) % 100)
        return 0.88 + Double(value) / 420.0
    }

    private func transactionRoll(seed: Int) -> Double {
        let value = abs((seed &* 1_664_525 &+ 1_013_904_223) % 10_000)
        return Double(value) / 10_000.0
    }

    private func makeEconomicEventSchedule() -> [ScheduledEconomicEvent] {
        let majorKinds: [EconomicEventKind] = [
            .globalEquityCrash, .housingCreditCrisis, .broadEconomicBoom,
            .aiInvestmentBoom, .aiValuationCorrection, .geopoliticalOilCrisis
        ]
        let mediumKinds: [EconomicEventKind] = [
            .newCarSupplyShortage, .exportDemandSurge, .monetaryTightening,
            .monetaryEasing, .logisticsDisruption, .regionalFactoryInvestment
        ]
        let majorCount = 3 + Int(transactionRoll(seed: simulationSeed &+ 701_003) * 3)
        let mediumCount = 8 + Int(transactionRoll(seed: simulationSeed &+ 701_009) * 5)
        var result: [ScheduledEconomicEvent] = []
        var majorStarts: [Int] = []

        for index in 0..<majorCount {
            let slotStart = 24 + index * (432 / majorCount)
            let slotWidth = max(24, 432 / majorCount)
            var start = slotStart + Int(transactionRoll(seed: simulationSeed &+ 701_101 + index * 37) * Double(slotWidth))
            start = min(maxTurns - 24, max(24, start))
            if let prior = majorStarts.last, start - prior < 48 {
                start = min(maxTurns - 24, prior + 48)
            }
            majorStarts.append(start)
            let kindIndex = min(
                majorKinds.count - 1,
                Int(transactionRoll(seed: simulationSeed &+ 701_201 + index * 41) * Double(majorKinds.count))
            )
            let kind = majorKinds[kindIndex]
            let duration = eventDuration(kind, seed: 701_301 + index * 43)
            let signalWeeks = eventSignalWeeks(kind, seed: 701_401 + index * 47)
            result.append(ScheduledEconomicEvent(
                id: deterministicEmployeeID(seed: simulationSeed &+ 900_000 + index),
                kind: kind,
                startTurn: start,
                durationWeeks: duration,
                signalStartTurn: max(0, start - signalWeeks),
                severity: 0.85 + transactionRoll(seed: simulationSeed &+ 701_501 + index * 53) * 0.30
            ))
        }

        for index in 0..<mediumCount {
            let rawStart = 8 + Int(transactionRoll(seed: simulationSeed &+ 702_101 + index * 59) * Double(maxTurns - 16))
            var start = rawStart
            while result.contains(where: { $0.startTurn == start }) {
                start = min(maxTurns - 4, start + 1)
            }
            let kindIndex = min(
                mediumKinds.count - 1,
                Int(transactionRoll(seed: simulationSeed &+ 702_201 + index * 61) * Double(mediumKinds.count))
            )
            let kind = mediumKinds[kindIndex]
            let duration = eventDuration(kind, seed: 702_301 + index * 67)
            for _ in 0..<120 where result.contains(where: { existing in
                let overlaps = start < existing.startTurn + existing.durationWeeks
                    && existing.startTurn < start + duration
                return overlaps && economicEventsConflict(kind, existing.kind)
            }) {
                let next = min(maxTurns - duration, start + 4)
                guard next != start else { break }
                start = next
            }
            result.append(ScheduledEconomicEvent(
                id: deterministicEmployeeID(seed: simulationSeed &+ 910_000 + index),
                kind: kind,
                startTurn: start,
                durationWeeks: duration,
                signalStartTurn: max(0, start - eventSignalWeeks(kind, seed: 702_401 + index * 71)),
                severity: 0.70 + transactionRoll(seed: simulationSeed &+ 702_501 + index * 73) * 0.35
            ))
        }
        return result.sorted { $0.startTurn < $1.startTurn }
    }

    private func economicEventsConflict(_ lhs: EconomicEventKind, _ rhs: EconomicEventKind) -> Bool {
        let pair = Set([lhs, rhs])
        return pair == Set([.broadEconomicBoom, .housingCreditCrisis])
            || pair == Set([.broadEconomicBoom, .globalEquityCrash])
            || pair == Set([.aiInvestmentBoom, .aiValuationCorrection])
            || pair == Set([.monetaryTightening, .monetaryEasing])
    }

    private func eventDuration(_ kind: EconomicEventKind, seed: Int) -> Int {
        let range = kind.durationWeeks
        return range.lowerBound + Int(
            transactionRoll(seed: simulationSeed &+ seed)
                * Double(range.upperBound - range.lowerBound + 1)
        )
    }

    private func eventSignalWeeks(_ kind: EconomicEventKind, seed: Int) -> Int {
        let range = kind.signalWeeks
        return range.lowerBound + Int(
            transactionRoll(seed: simulationSeed &+ seed)
                * Double(range.upperBound - range.lowerBound + 1)
        )
    }

    private func weeklyMarketShock(seed: Int) -> Double {
        let roll = marketRoll(seed: seed)
        if roll < 0.06 { return 0.32 }
        if roll < 0.18 { return 0.55 }
        if roll > 0.92 { return 1.45 }
        return 0.62 + roll * 0.80
    }

    private func updateMarketConditions(notes: inout [String]) {
        let previousGasoline = gasolinePrice
        let previousNikkei = nikkeiAverage
        let previousDemand = marketDemandIndex
        let resolvingTurn = turn + 1
        activateEconomicEvents(at: resolvingTurn, notes: &notes)
        economicState = nextEconomicState(
            from: economicState,
            at: resolvingTurn,
            activeEvents: activeEconomicEvents
        )
        gasolinePrice = economicState.gasolinePrice
        nikkeiAverage = economicState.nikkeiAverage
        marketDemandIndex = economicState.usedCarDemandIndex
        let nikkeiReturn = previousNikkei > 0 ? (nikkeiAverage - previousNikkei) / previousNikkei : 0
        classicMarketIndex = min(
            4.0,
            max(0.85, classicMarketIndex * Self.classicMarketChangeFactor(forNikkeiReturn: nikkeiReturn))
        )

        let gasolineChange = gasolinePrice - previousGasoline
        let nikkeiChange = nikkeiAverage - previousNikkei
        let demandChange = marketDemandIndex - previousDemand
        if abs(gasolineChange) >= 3 {
            notes.append("ガソリン価格が前週から\(signedYen(gasolineChange))/L動き、\(gasolinePricePerLiter)円/Lになりました")
        }
        if abs(nikkeiChange / max(1, previousNikkei)) >= 0.02 {
            notes.append("日経平均が前週から\(signedYen(nikkeiChange))動き、\(nikkeiAverageYen.formatted())円になりました")
        }
        if abs(demandChange) >= 0.03 {
            notes.append("中古車需要は前週比\(String(format: "%+.0f", demandChange * 100))ポイント、現在\(marketDemandPercentage)%です")
        }

        let strongestSeverity = economicSeverity(
            gasolineChange: gasolineChange,
            nikkeiChange: nikkeiChange,
            previousNikkei: previousNikkei,
            demandChange: demandChange
        )
        economicHistory.append(EconomicWeekRecord(
            turn: resolvingTurn,
            state: economicState,
            cityLandPriceIndex: cityLandPriceIndex,
            strongestSeverity: strongestSeverity,
            activeEventIDs: activeEconomicEvents.map(\.id)
        ))
        economicHistory = Array(economicHistory.suffix(52))
        activeEconomicEvents = activeEconomicEvents.compactMap { event in
            var updated = event
            updated.elapsedWeeks += 1
            return updated.elapsedWeeks < updated.durationWeeks ? updated : nil
        }

        if turn.isMultiple(of: 12), activeEconomicEvents.isEmpty {
            let direction = gasolineChange >= 0 ? "上昇" : "下落"
            let detail = "ガソリン\(gasolinePricePerLiter)円/L・日経平均\(nikkeiAverageYen.formatted())円・中古車需要\(marketDemandPercentage)%"
            recordCityEvent(CityEvent(turn: turn + 1, kind: .fuelPrice, title: "市場トレンド：燃料価格が\(direction)", detail: detail, isPositive: gasolinePrice <= Self.gasolineBaseline))
        }
    }

    private struct EconomicImpact {
        var realActivity = 0.0
        var confidence = 0.0
        var credit = 0.0
        var costPressure = 0.0
        var interestRate = 0.0
        var gasoline = 0.0
        var nikkei = 0.0
    }

    private func activateEconomicEvents(at resolvingTurn: Int, notes: inout [String]) {
        let starting = scheduledEconomicEvents.filter { $0.startTurn == resolvingTurn }
        for event in starting where !activeEconomicEvents.contains(where: { $0.id == event.id }) {
            let active = ActiveEconomicEvent(
                id: event.id,
                kind: event.kind,
                startedTurn: resolvingTurn,
                durationWeeks: event.durationWeeks,
                elapsedWeeks: 0,
                severity: event.severity
            )
            activeEconomicEvents.append(active)
            notes.append("経済イベント：\(event.kind.title)")
            recordCityEvent(CityEvent(
                turn: resolvingTurn,
                kind: event.kind.cityEventKind,
                title: event.kind.title,
                detail: economicEventDetail(event.kind, durationWeeks: event.durationWeeks),
                isPositive: event.kind.isPositive
            ))
        }
    }

    private func economicEventDetail(_ kind: EconomicEventKind, durationWeeks: Int) -> String {
        let effect: String = switch kind {
        case .globalEquityCrash: "株価と消費者心理が急落します。信用市場へ波及しなければ、実体経済への影響は比較的短期に留まります"
        case .housingCreditCrisis: "信用収縮が企業活動、家計、自動車需要、地価へ段階的に波及します"
        case .broadEconomicBoom: "企業活動と家計需要が伸び、遅れて物価、金利、地価、人件費も上向きます"
        case .aiInvestmentBoom: "株価と法人投資が先行し、工業地・都心部へ強く波及しますが、家計への恩恵は限定的です"
        case .aiValuationCorrection: "先行して上昇した株価と投資計画が調整され、法人需要が弱まります"
        case .geopoliticalOilCrisis: "燃料と物流費が上昇し、家計余力と総需要には下押し圧力がかかります"
        case .newCarSupplyShortage: "若年中古車の供給が減り、中古車価格と需要が上向きます"
        case .exportDemandSurge: "輸出向け需要が国内の中古車供給を引き締めます"
        case .monetaryTightening: "金利上昇と信用条件の厳格化が借入と地価を抑えます"
        case .monetaryEasing: "借入条件が緩み、企業活動と地価を下支えします"
        case .logisticsDisruption: "陸送費と仕入れ日数が増加し、流通在庫が不足します"
        case .regionalFactoryInvestment: "法人需要、人口流入、周辺交通量と地価が段階的に上向きます"
        }
        return "\(effect)。影響は約\(durationWeeks)週間続く見込みです"
    }

    private func nextEconomicState(
        from current: EconomicState,
        at projectedTurn: Int,
        activeEvents: [ActiveEconomicEvent]
    ) -> EconomicState {
        let regimeWindow = projectedTurn / 32
        let regimeRoll = transactionRoll(seed: simulationSeed &+ regimeWindow * 810_013)
        let regime = (regimeRoll - 0.5) * 0.28
        var impact = EconomicImpact()
        for event in activeEvents {
            let eventImpact = economicImpact(for: event)
            impact.realActivity += eventImpact.realActivity
            impact.confidence += eventImpact.confidence
            impact.credit += eventImpact.credit
            impact.costPressure += eventImpact.costPressure
            impact.interestRate += eventImpact.interestRate
            impact.gasoline += eventImpact.gasoline
            impact.nikkei += eventImpact.nikkei
        }

        let gasolineTarget = 155 + impact.gasoline + regime * 18
        let fuelBurdenAtTarget = min(1.5, max(-0.8, (gasolineTarget - 155) / 45))
        let realTarget = 1 + regime * 0.72 + impact.realActivity - max(0, fuelBurdenAtTarget) * 0.08
        let confidenceTarget = 1 + regime * 0.85 + impact.confidence - max(0, fuelBurdenAtTarget) * 0.07
        let creditTarget = 1 + regime * 0.42 + impact.credit
        let costTarget = 1 + max(0, regime) * 0.22 + impact.costPressure + max(0, fuelBurdenAtTarget) * 0.13
        let rateTarget = 1 + max(0, costTarget - 1) * 9 + impact.interestRate
        let nikkeiTarget = 60_000 + regime * 105_000 + impact.nikkei

        var next = current
        next.realActivityIndex += (realTarget - current.realActivityIndex) * 0.08
        next.consumerConfidenceIndex += (confidenceTarget - current.consumerConfidenceIndex) * 0.25
        next.creditAvailabilityIndex += (creditTarget - current.creditAvailabilityIndex) * 0.15
        next.costPressureIndex += (costTarget - current.costPressureIndex) * 0.10
        next.baseInterestRatePercent += (rateTarget - current.baseInterestRatePercent) * 0.15
        next.gasolinePrice += (gasolineTarget - current.gasolinePrice) * 0.35
        next.nikkeiAverage += (nikkeiTarget - current.nikkeiAverage) * 0.40

        if activeEvents.contains(where: { $0.kind == .globalEquityCrash && $0.elapsedWeeks == 0 }) {
            next.nikkeiAverage *= 0.84
        }
        let fuelBurden = min(1.5, max(-0.8, (next.gasolinePrice - 155) / 45))
        let householdPower = min(1.35, max(0.65,
            1
                + (next.realActivityIndex - 1) * 0.45
                + (next.consumerConfidenceIndex - 1) * 0.25
                - (next.costPressureIndex - 1) * 0.25
                - fuelBurden * 0.15
        ))
        let demandTarget = min(1.45, max(0.60,
            1
                + (next.realActivityIndex - 1) * 0.35
                + (next.consumerConfidenceIndex - 1) * 0.30
                + (householdPower - 1) * 0.20
                + (next.creditAvailabilityIndex - 1) * 0.15
        ))
        next.usedCarDemandIndex += (demandTarget - current.usedCarDemandIndex) * 0.20

        let commonNoise = (transactionRoll(seed: simulationSeed &+ projectedTurn * 810_019) - 0.5)
        next.nikkeiAverage += commonNoise * 180
        next.gasolinePrice += commonNoise * 0.45
        next.consumerConfidenceIndex += commonNoise * 0.0015
        next.clampToGameplayRanges()
        return next
    }

    private func economicImpact(for event: ActiveEconomicEvent) -> EconomicImpact {
        let severity = event.severity
        let progress = Double(event.elapsedWeeks) / Double(max(1, event.durationWeeks))
        let phaseStrength = progress < 0.35 ? 1.0 : progress < 0.75 ? 0.72 : 0.35
        let strength = severity * phaseStrength
        return switch event.kind {
        case .globalEquityCrash:
            EconomicImpact(realActivity: -0.03 * strength, confidence: -0.14 * strength, credit: -0.06 * strength, nikkei: -12_000 * strength)
        case .housingCreditCrisis:
            EconomicImpact(realActivity: -0.24 * strength, confidence: -0.25 * strength, credit: -0.40 * strength, costPressure: -0.04 * strength, interestRate: -0.4 * strength, nikkei: -28_000 * strength)
        case .broadEconomicBoom:
            EconomicImpact(realActivity: 0.18 * strength, confidence: 0.18 * strength, credit: 0.14 * strength, costPressure: 0.10 * strength, interestRate: 0.8 * strength, gasoline: 8 * strength, nikkei: 24_000 * strength)
        case .aiInvestmentBoom:
            EconomicImpact(realActivity: 0.07 * strength, confidence: 0.05 * strength, credit: 0.08 * strength, costPressure: 0.05 * strength, gasoline: 4 * strength, nikkei: 22_000 * strength)
        case .aiValuationCorrection:
            EconomicImpact(realActivity: -0.05 * strength, confidence: -0.10 * strength, credit: -0.07 * strength, nikkei: -16_000 * strength)
        case .geopoliticalOilCrisis:
            EconomicImpact(realActivity: -0.10 * strength, confidence: -0.10 * strength, credit: -0.03 * strength, costPressure: 0.24 * strength, interestRate: 0.5 * strength, gasoline: 55 * strength, nikkei: -6_000 * strength)
        case .newCarSupplyShortage:
            EconomicImpact(confidence: -0.02 * strength, costPressure: 0.08 * strength, nikkei: -1_000 * strength)
        case .exportDemandSurge:
            EconomicImpact(realActivity: 0.06 * strength, confidence: 0.03 * strength, costPressure: 0.05 * strength, gasoline: 5 * strength, nikkei: 5_000 * strength)
        case .monetaryTightening:
            EconomicImpact(realActivity: -0.05 * strength, confidence: -0.04 * strength, credit: -0.14 * strength, costPressure: -0.03 * strength, interestRate: 2.2 * strength, nikkei: -5_000 * strength)
        case .monetaryEasing:
            EconomicImpact(realActivity: 0.04 * strength, confidence: 0.04 * strength, credit: 0.14 * strength, interestRate: -1.0 * strength, nikkei: 4_000 * strength)
        case .logisticsDisruption:
            EconomicImpact(realActivity: -0.03 * strength, confidence: -0.02 * strength, costPressure: 0.12 * strength, gasoline: 8 * strength, nikkei: -2_000 * strength)
        case .regionalFactoryInvestment:
            EconomicImpact(realActivity: 0.05 * strength, confidence: 0.03 * strength, credit: 0.03 * strength, costPressure: 0.03 * strength, nikkei: 3_000 * strength)
        }
    }

    var cityLandPriceIndex: Double {
        let baselinePlots = Self.makePlots()
        let baseline = Double(baselinePlots.reduce(0) { $0 + $1.price })
        let current = Double(plots.reduce(0) { $0 + $1.price })
        return baseline > 0 ? current / baseline : 1
    }

    var economicCostMultipliers: EconomicCostMultipliers {
        let cost = economicState.costPressureIndex
        let energy = min(1.40, max(0.75, 0.35 + 0.65 * economicState.gasolinePrice / 155))
        let wage = 1 + max(0, economicState.realActivityIndex - 1) * 0.45 + max(0, cost - 1) * 0.35
        return EconomicCostMultipliers(
            logistics: cost * 0.35 + energy * 0.65,
            storeOverhead: cost * 0.55 + energy * 0.30 + wage * 0.15,
            repair: cost * 0.55 + wage * 0.25 + energy * 0.20,
            construction: cost * 0.55 + wage * 0.45,
            advertising: cost,
            auctionFee: cost * 0.80 + wage * 0.20
        )
    }

    private func economicSeverity(
        gasolineChange: Double,
        nikkeiChange: Double,
        previousNikkei: Double,
        demandChange: Double
    ) -> EconomicSeverity {
        let stockRate = abs(nikkeiChange) / max(1, previousNikkei)
        if stockRate >= 0.10 || abs(gasolineChange) >= 15 || abs(demandChange) >= 0.12 { return .emergency }
        if stockRate >= 0.05 || abs(gasolineChange) >= 8 || abs(demandChange) >= 0.07 { return .major }
        if stockRate >= 0.02 || abs(gasolineChange) >= 3 || abs(demandChange) >= 0.03 { return .notable }
        return .normal
    }

    static func classicMarketChangeFactor(forNikkeiReturn change: Double) -> Double {
        1 + change * (change >= 0 ? 1.8 : 0.2)
    }

    func competingInventory(for key: MarketSegmentKey) -> Int {
        competitors.reduce(0) { total, competitor in
            total + competitor.branches.reduce(0) { branchTotal, branch in
                guard plot(id: branch.plotID)?.district == key.district else { return branchTotal }
                return branchTotal + branch.inventory.filter {
                    $0.category == key.category
                        && marketProductMatches(actual: $0.marketProductKind, desired: key.productKind)
                }.reduce(0) { $0 + $1.count }
            }
        }
    }

    private func finalizeSegmentWeek(notes: inout [String]) {
        let keys = Set(segmentMarkets.keys).union(openSegmentWeek.keys)
        for key in keys {
            var state = segmentMarkets[key] ?? SegmentMarketState()
            let record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
            state.append(record)
            if record.demand > 0, competingInventory(for: key) == 0, record.unmetDemand > 0 {
                state.blueOceanWeeks += 1
            } else {
                state.blueOceanWeeks = max(0, state.blueOceanWeeks - 1)
            }
            segmentMarkets[key] = state
        }
        if let strongest = openSegmentWeek
            .filter({ $0.value.demand > 0 && $0.key.productKind.isNiche })
            .max(by: { $0.value.unmetDemand < $1.value.unmetDemand }),
           strongest.value.unmetDemand > 0 {
            notes.append("未充足市場：\(strongest.key.name)で\(strongest.value.unmetDemand)人の需要を取り逃しました")
        }
    }

    private func trendConfiguration(
        for kind: SegmentTrendKind
    ) -> (districts: Set<DistrictKind>, categories: Set<VehicleCategory>) {
        switch kind {
        case .valueRebuild:
            return (Set(DistrictKind.allCases), Set(VehicleCategory.allCases))
        case .logistics:
            return ([.industrial, .highway], [.minivan, .pickup])
        case .outdoorBoom:
            return ([.suburb, .highway], [.suv, .pickup, .minivan])
        case .campingBoom:
            return ([.suburb, .highway], [.minivan])
        case .luxuryBoom:
            return ([.downtown, .emerging], [.sedan, .suv, .sports])
        case .collectorBoom:
            return ([.downtown, .emerging], Set(VehicleCatalog.rareClassics.map(\.category)))
        case .motorsportBoom:
            return (Set(DistrictKind.allCases), [.sports])
        case .welfareDemand:
            return (Set(DistrictKind.allCases), [.kei, .compact, .minivan])
        case .mobileSalesDemand, .kitchenCarBoom:
            return ([.downtown, .station, .industrial, .highway], [.minivan, .pickup])
        }
    }

    private func updateSegmentTrends(at resolvingTurn: Int, notes: inout [String]) {
        let ending = segmentTrends.filter { $0.endTurn == resolvingTurn }
        for trend in ending {
            notes.append("市場トレンド終了：\(trend.kind.name)")
        }
        segmentTrends.removeAll { $0.endTurn <= resolvingTurn }
        if segmentTrends.isEmpty {
            appendSegmentTrend(startTurn: 8)
        }
        for trend in segmentTrends where trend.startTurn == resolvingTurn {
            notes.append("市場トレンド開始：\(trend.kind.name)")
        }
        guard !segmentTrends.contains(where: { $0.startTurn > resolvingTurn }),
              let latestStart = segmentTrends.map(\.startTurn).max(),
              latestStart <= resolvingTurn else { return }
        let interval = 6 + Int(
            transactionRoll(seed: simulationSeed &+ latestStart &* 7_919) * 5
        )
        var nextStart = latestStart + interval
        let overlapping = segmentTrends.filter {
            $0.startTurn <= nextStart && $0.endTurn > nextStart
        }
        if overlapping.count >= 4, let earliestEnd = overlapping.map(\.endTurn).min() {
            nextStart = max(nextStart, earliestEnd)
        }
        appendSegmentTrend(startTurn: nextStart)
    }

    private func appendSegmentTrend(startTurn: Int) {
        let unavailableKinds = Set(segmentTrends.filter {
            $0.startTurn <= startTurn && $0.endTurn > startTurn
        }.map(\.kind))
        let kinds = SegmentTrendKind.allCases
            .filter { !unavailableKinds.contains($0) }
        guard !kinds.isEmpty else { return }
        let selection = min(
            kinds.count - 1,
            Int(transactionRoll(seed: simulationSeed &+ startTurn &* 8_111 + 31) * Double(kinds.count))
        )
        let kind = kinds[selection]
        let configuration = trendConfiguration(for: kind)
        let peakRange: ClosedRange<Double> = switch kind {
        case .valueRebuild: 2.0...2.8
        case .logistics, .outdoorBoom: 2.4...3.4
        case .campingBoom: 3.0...4.0
        case .luxuryBoom, .collectorBoom: 2.2...3.2
        case .motorsportBoom: 2.5...3.8
        case .welfareDemand: 1.8...2.6
        case .mobileSalesDemand: 1.7...2.5
        case .kitchenCarBoom: 2.3...3.4
        }
        let peakMultiplier = peakRange.lowerBound
            + transactionRoll(seed: simulationSeed &+ startTurn &* 8_261 + 59)
            * (peakRange.upperBound - peakRange.lowerBound)
        let cause = narrativeCause(for: kind, startTurn: startTurn)
        let trend = SegmentTrend(
            kind: kind,
            districts: configuration.districts,
            categories: configuration.categories,
            startTurn: startTurn,
            rampWeeks: 6,
            peakWeeks: 12,
            decayWeeks: 6,
            peakMultiplier: peakMultiplier,
            cause: cause
        )
        segmentTrends.append(trend)
        marketSignals.append(MarketSignalRecord(
            kind: kind,
            cause: cause,
            detectedTurn: max(0, startTurn - 8),
            expectedStartTurn: startTurn,
            matures: true,
            trendID: trend.id
        ))
        marketSignals = Array(marketSignals.suffix(48))
    }

    private func narrativeCause(for kind: SegmentTrendKind, startTurn: Int) -> MarketNarrativeCause {
        let pool: [MarketNarrativeCause] = switch kind {
        case .valueRebuild: [.consumerDownturn, .sustainability, .overseasAuction, .publicSupport]
        case .logistics: [.logisticsExpansion, .constructionDemand, .tourismRecovery, .disasterPreparedness]
        case .outdoorBoom: [.hitAnimation, .leisureMedia, .remoteWork, .disasterPreparedness, .campsiteDevelopment]
        case .campingBoom: [.hitMovie, .hitAnimation, .campsiteDevelopment, .remoteWork, .leisureMedia]
        case .luxuryBoom: [.affluentConsumption, .hitMovie, .influencer, .tourismRecovery]
        case .collectorBoom: [.influencer, .hitMovie, .hitAnimation, .anniversaryEvent, .overseasAuction]
        case .motorsportBoom: [.motorsportSuccess, .tuningFestival, .influencer, .anniversaryEvent]
        case .welfareDemand: [.agingPopulation, .publicSupport, .constructionDemand, .disasterPreparedness]
        case .mobileSalesDemand: [.tourismRecovery, .logisticsExpansion, .publicSupport, .influencer]
        case .kitchenCarBoom: [.entrepreneurship, .foodFestival, .consumerDownturn, .tourismRecovery, .influencer]
        }
        let recent = Set(marketSignals.filter { $0.kind == kind }.suffix(3).map(\.cause))
        let eligible = pool.filter { !recent.contains($0) }
        let choices = eligible.isEmpty ? pool : eligible
        let index = min(choices.count - 1, Int(transactionRoll(seed: simulationSeed &+ startTurn &* 12_289 + kind.rawValue.count * 97) * Double(choices.count)))
        return choices[index]
    }

    private struct ProjectedMarketState {
        let gasoline: Double
        let nikkei: Double
        let demand: Double
    }

    private func projectedMarketState(weeks: Int) -> ProjectedMarketState {
        var state = economicState
        var events = activeEconomicEvents
        for offset in 1...max(1, weeks) {
            let projectedTurn = turn + offset
            for scheduled in scheduledEconomicEvents where scheduled.startTurn == projectedTurn {
                events.append(ActiveEconomicEvent(
                    id: scheduled.id, kind: scheduled.kind, startedTurn: projectedTurn,
                    durationWeeks: scheduled.durationWeeks, elapsedWeeks: 0, severity: scheduled.severity
                ))
            }
            state = nextEconomicState(from: state, at: projectedTurn, activeEvents: events)
            events = events.compactMap { event in
                var updated = event
                updated.elapsedWeeks += 1
                return updated.elapsedWeeks < updated.durationWeeks ? updated : nil
            }
        }
        return ProjectedMarketState(gasoline: state.gasolinePrice, nikkei: state.nikkeiAverage, demand: state.usedCarDemandIndex)
    }

    private func upcomingEconomicEvent(within weeks: Int) -> EconomicEventKind? {
        scheduledEconomicEvents
            .filter { $0.startTurn > turn && $0.startTurn <= turn + max(1, weeks) }
            .min(by: { $0.startTurn < $1.startTurn })?
            .kind
    }

    private func trendWord(_ difference: Double, threshold: Double) -> String {
        if difference >= threshold { return "上昇基調" }
        if difference <= -threshold { return "下落基調" }
        return "横ばい"
    }

    private func economicIndex(for nikkei: Double) -> Double {
        if nikkei <= Self.nikkeiBaseline {
            return 0.72 + (nikkei - Self.nikkeiRange.lowerBound) / (Self.nikkeiBaseline - Self.nikkeiRange.lowerBound) * 0.28
        }
        return 1.0 + (nikkei - Self.nikkeiBaseline) / (Self.nikkeiRange.upperBound - Self.nikkeiBaseline) * 0.28
    }

    private func projectedVehiclePriceFactor(powertrain: VehiclePowertrain, projection: ProjectedMarketState) -> Double {
        let demandEffect = (projection.demand - marketDemandIndex) * 0.30
        let economyEffect = (economicIndex(for: projection.nikkei) - economicIndex) * 0.22
        let fuelChange = (projection.gasoline - gasolinePrice) / Self.gasolineBaseline
        let fuelEffect: Double
        switch powertrain {
        case .electric: fuelEffect = fuelChange * 0.22
        case .hybrid: fuelEffect = fuelChange * 0.13
        case .gasoline: fuelEffect = -fuelChange * 0.10
        case .diesel: fuelEffect = -fuelChange * 0.05
        }
        return min(1.18, max(0.82, 1 + demandEffect + economyEffect + fuelEffect))
    }

    private func signedYen(_ value: Double) -> String {
        let amount = Int(value.rounded())
        return String(format: "%+d円", amount)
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

    private func simulateCompetitors(notes: inout [String]) {
        progressPriceWars(notes: &notes)
        for index in competitors.indices {
            progressCompetitorProductization(competitorIndex: index, notes: &notes)
            let pressuredDistricts = Set(competitors[index].plotIDs.compactMap { plot(id: $0)?.district }).filter { district in
                let ownShare = stores
                    .filter { $0.isOperational && plot(id: $0.plotID)?.district == district }
                    .reduce(0.0) { $0 + marketShare(for: $1) }
                return ownShare > competitorMarketShare(competitors[index], in: district) + 0.08
            }.count
            let activeCampaigns = activePriceWars.filter { $0.competitorID == competitors[index].id }.count
            for branchIndex in competitors[index].branches.indices {
                let facilityCost = competitors[index].branches[branchIndex].facilities.reduce(0) { $0 + $1.monthlyCost } / 4
                let fixedCost = 35 + competitors[index].branches[branchIndex].advertising / 4 + facilityCost + activeCampaigns * 25
                competitors[index].cash -= fixedCost
                competitors[index].branches[branchIndex].lastRevenue = competitors[index].branches[branchIndex].currentRevenue
                competitors[index].branches[branchIndex].lastProfit = competitors[index].branches[branchIndex].currentProfit - fixedCost
                competitors[index].branches[branchIndex].currentRevenue = 0
                competitors[index].branches[branchIndex].currentProfit = 0
                for bucketIndex in competitors[index].branches[branchIndex].inventory.indices {
                    competitors[index].branches[branchIndex].inventory[bucketIndex].averageAgeWeeks += 1
                }
                updateCompetitorWorkforce(competitorIndex: index, branchIndex: branchIndex)
            }
            let strengthChange = pressuredDistricts > 0 ? -Double(pressuredDistricts) * 0.003 : 0.0005
            competitors[index].strength = min(1.28, max(0.72, competitors[index].strength + strengthChange))
            updateCompetitorSegmentResponse(competitorIndex: index, notes: &notes)
        }
        updateMarketEntrants(notes: &notes)

        if turn >= 40 && turn % 44 == 0 {
            let candidates = competitors.indices.flatMap { companyIndex in
                competitors[companyIndex].plotIDs.map { (companyIndex, $0) }
            }.filter { companyIndex, _ in
                !competitors[companyIndex].isMarketEntrant && competitors[companyIndex].plotIDs.count > 1
            }
            if let closing = candidates.min(by: { lhs, rhs in
                guard let left = plot(id: lhs.1), let right = plot(id: rhs.1) else { return false }
                return competitorPlotScore(company: competitors[lhs.0], plot: left) < competitorPlotScore(company: competitors[rhs.0], plot: right)
            }), let plotIndex = plots.firstIndex(where: { $0.id == closing.1 }) {
                let companyName = competitors[closing.0].name
                let closedPlot = plots[plotIndex]
                competitors[closing.0].plotIDs.removeAll { $0 == closing.1 }
                plots[plotIndex].occupant = .available
                let event = CityEvent(turn: turn + 1, kind: .competitorExit, title: "\(companyName)が閉店", detail: "採算悪化により\(closedPlot.district.shortName)地区から撤退。空き物件になりました", district: closedPlot.district, plotID: closedPlot.id, isPositive: true)
                recordCityEvent(event)
                notes.append(event.title)
                return
            }
        }

        guard turn > 0, turn % 32 == 0 else { return }
        let eligible = competitors.indices.filter { competitors[$0].plotIDs.count < 5 }
        guard let companyIndex = eligible.isEmpty ? nil : eligible[(turn / 32) % eligible.count] else { return }
        let occupied = Set(competitors.flatMap(\.plotIDs) + stores.map(\.plotID))
        let company = competitors[companyIndex]
        let candidates = plots.filter {
            !occupied.contains($0.id)
                && isAvailable($0.occupant)
                && $0.development == nil
                && $0.structure != .vacant
                && $0.price + StoreType.standard.buildCost <= company.cash
        }
        guard let candidate = candidates.max(by: {
            competitorPlotScore(company: company, plot: $0) < competitorPlotScore(company: company, plot: $1)
        }), let plotIndex = plots.firstIndex(where: { $0.id == candidate.id }) else { return }
        competitors[companyIndex].cash -= candidate.price + StoreType.standard.buildCost
        let expandingCompany = competitors[companyIndex]
        var newBranch = initialCompetitorBranch(plotID: candidate.id, competitor: expandingCompany)
        newBranch.inventory = []
        competitors[companyIndex].branches.append(newBranch)
        plots[plotIndex].occupant = .competitor(name: competitors[companyIndex].name)
        let event = CityEvent(turn: turn + 1, kind: .competitorEntry, title: "競合が新規出店", detail: "\(competitors[companyIndex].name)が\(candidate.district.shortName)地区へ参入しました", district: candidate.district, plotID: candidate.id, isPositive: false)
        recordCityEvent(event)
        notes.append(event.detail)
    }

    private func updateCompetitorWorkforce(competitorIndex: Int, branchIndex: Int) {
        guard competitors.indices.contains(competitorIndex),
              competitors[competitorIndex].branches.indices.contains(branchIndex) else { return }
        var branch = competitors[competitorIndex].branches[branchIndex]
        let averageQuality = branch.inventoryCount == 0 ? 70 : Int((branch.inventory.reduce(0.0) { $0 + $1.averageQuality * Double($1.count) } / Double(max(1, branch.inventoryCount)) * 100).rounded())
        branch.reputationProfile.priceScore = min(95, max(35, 82 - Int((branch.priceIndex - 1) * 120)))
        branch.reputationProfile.vehicleScore = min(95, max(35, averageQuality))
        branch.reputationProfile.serviceScore = min(95, max(35, 56 + branch.workforce.serviceStaff * 8))
        branch.reputation = min(1.20, max(0.45, 0.45 + Double(branch.reputationProfile.overall) / 100 * 0.50))

        guard turn > 0, turn.isMultiple(of: 4) else {
            competitors[competitorIndex].branches[branchIndex] = branch
            return
        }
        let companyName = competitors[competitorIndex].name
        let event: CompetitorStaffEvent?
        if branch.lastProfit >= 100, branch.inventoryCount >= branch.workforce.salesStaff * 5, competitors[competitorIndex].cash >= 100 {
            branch.workforce.salesStaff += 1
            competitors[competitorIndex].cash -= 25
            event = CompetitorStaffEvent(turn: turn, branchPlotID: branch.plotID, kind: .salesHire, summary: "販売担当を増員し、在庫回転を高める体制にしました")
        } else if branch.productizationQueue.count > branch.workforce.serviceStaff, competitors[competitorIndex].cash >= 120 {
            branch.workforce.serviceStaff += 1
            competitors[competitorIndex].cash -= 30
            event = CompetitorStaffEvent(turn: turn, branchPlotID: branch.plotID, kind: .technicianHire, summary: "整備・架装担当を増員し、商品化能力を強化しました")
        } else if branch.lastProfit < -80, branch.workforce.totalStaff > 3 {
            if branch.workforce.salesStaff > 1 { branch.workforce.salesStaff -= 1 }
            else if branch.workforce.serviceStaff > 1 { branch.workforce.serviceStaff -= 1 }
            else { branch.workforce.procurementStaff = max(1, branch.workforce.procurementStaff - 1) }
            event = CompetitorStaffEvent(turn: turn, branchPlotID: branch.plotID, kind: .resignation, summary: "業績悪化を受けて人員が減り、現場の負担が増えています")
        } else {
            event = nil
        }
        competitors[competitorIndex].branches[branchIndex] = branch
        if let event {
            competitors[competitorIndex].staffEvents.insert(event, at: 0)
            competitors[competitorIndex].staffEvents = Array(competitors[competitorIndex].staffEvents.prefix(12))
            _ = companyName
        }
    }

    private func updateCompetitorSegmentResponse(competitorIndex: Int, notes: inout [String]) {
        guard competitors.indices.contains(competitorIndex) else { return }
        let branchDistricts = Set(competitors[competitorIndex].branches.compactMap { plot(id: $0.plotID)?.district })
        let candidateKeys = segmentMarkets.keys.filter {
            branchDistricts.contains($0.district) && $0.productKind.isNiche
        }.sorted { $0.id < $1.id }
        var bestWeeksByCategory: [VehicleCategory: Int] = [:]
        for key in candidateKeys {
            let recent = segmentMarkets[key]?.recentFourWeeks ?? []
            let ownRecent = (competitors[competitorIndex].segmentRecords[key] ?? []).filter {
                $0.turn >= turn - 3
            }
            let revenue = ownRecent.reduce(0) { $0 + $1.competitorRevenue }
            let cost = ownRecent.reduce(0) { $0 + $1.competitorCost }
            let grossProfit = revenue - cost
            let grossMargin = revenue > 0 ? Double(grossProfit) / Double(revenue) : segmentMarginRate(for: key.productKind)
            let averageUnmet = Double(recent.reduce(0) { $0 + $1.unmetDemand }) / Double(max(1, recent.count))
            let requiredCapital = Double(key.category.purchaseCost) * segmentCapitalMultiplier(for: key.productKind)
            let capitalFit = Double(max(0, competitors[competitorIndex].cash)) / max(1, requiredCapital)
            let trend = activeTrendMultiplier(for: key)
            let isLargeCompany = !competitors[competitorIndex].isMarketEntrant
            let profitableSignal = recent.count >= 4
                && grossMargin >= 0.12
                && averageUnmet >= (isLargeCompany ? 0.50 : 0.25)
                && capitalFit >= (isLargeCompany ? 0.75 : 0.35)
                && (isLargeCompany
                    ? grossProfit >= key.category.purchaseCost / 6 || trend >= 1.6
                    : averageUnmet >= 1 || competingInventory(for: key) == 0)
            let oldUnprofitable = competitors[competitorIndex].segmentUnprofitableWeeks[key] ?? 0
            let unprofitableWeeks = profitableSignal
                ? 0
                : (recent.count >= 4 ? oldUnprofitable + 1 : oldUnprofitable)
            competitors[competitorIndex].segmentUnprofitableWeeks[key] = unprofitableWeeks
            let oldWeeks = competitors[competitorIndex].segmentResponseWeeks[key] ?? 0
            let nextWeeks = profitableSignal ? oldWeeks + 1 : max(0, oldWeeks - 1)
            competitors[competitorIndex].segmentResponseWeeks[key] = nextWeeks
            bestWeeksByCategory[key.category] = max(bestWeeksByCategory[key.category] ?? 0, nextWeeks)
            if nextWeeks == 4 {
                notes.append("競合追随兆候：\(competitors[competitorIndex].name)が\(key.name)の実利益を検証しています")
            }
            if unprofitableWeeks == 12 {
                competitors[competitorIndex].segmentTargetShare[key] = max(
                    0,
                    (competitors[competitorIndex].segmentTargetShare[key] ?? 0) - 0.10
                )
                for branchIndex in competitors[competitorIndex].branches.indices
                where plot(id: competitors[competitorIndex].branches[branchIndex].plotID)?.district == key.district {
                    competitors[competitorIndex].branches[branchIndex].advertising = max(
                        20,
                        competitors[competitorIndex].branches[branchIndex].advertising - 10
                    )
                }
                notes.append("\(competitors[competitorIndex].name)は\(key.name)の12週不採算を受け、広告と目標在庫を縮小しました")
            }
            guard nextWeeks >= 8 else { continue }
            if nextWeeks == 8 || nextWeeks.isMultiple(of: 4) {
                let oldShare = competitors[competitorIndex].segmentTargetShare[key] ?? 0
                competitors[competitorIndex].segmentTargetShare[key] = min(0.65, oldShare + 0.10)
                for branchIndex in competitors[competitorIndex].branches.indices
                where plot(id: competitors[competitorIndex].branches[branchIndex].plotID)?.district == key.district {
                    competitors[competitorIndex].branches[branchIndex].advertising = min(
                        500,
                        competitors[competitorIndex].branches[branchIndex].advertising + 10
                    )
                    var policy = competitors[competitorIndex].branches[branchIndex].marketPolicy
                    policy.priorityCategories.insert(key.category)
                    policy.targetPurpose = key.purpose
                    policy.normalize()
                    competitors[competitorIndex].branches[branchIndex].marketPolicy = policy
                    startCompetitorProductization(
                        competitorIndex: competitorIndex,
                        branchIndex: branchIndex,
                        key: key
                    )
                }
            }
            if nextWeeks >= 12,
               competitors[competitorIndex].cash >= StoreFacility.customWorkshop.installationCost * 2 {
                let facility: StoreFacility = [.camper, .workCargo, .outdoor].contains(key.productKind)
                    ? .customWorkshop : .serviceWorkshop
                for branchIndex in competitors[competitorIndex].branches.indices
                where plot(id: competitors[competitorIndex].branches[branchIndex].plotID)?.district == key.district
                    && !competitors[competitorIndex].branches[branchIndex].facilities.contains(facility) {
                    competitors[competitorIndex].cash -= facility.installationCost
                    competitors[competitorIndex].branches[branchIndex].facilities.insert(facility)
                    break
                }
            }
        }

        for category in VehicleCategory.allCases {
            let next = bestWeeksByCategory[category] ?? 0
            competitors[competitorIndex].profitableSegmentWeeks[category] = next
            if next >= 8 {
                competitors[competitorIndex].targetInventoryShare[category] = min(
                    0.65,
                    max(competitors[competitorIndex].targetInventoryShare[category] ?? 0, 0.20)
                )
            } else if next == 0,
                      turn.isMultiple(of: 12),
                      let share = competitors[competitorIndex].targetInventoryShare[category],
                      share > 0 {
                competitors[competitorIndex].targetInventoryShare[category] = max(0, share - 0.10)
            }
        }

        let hasProfitableSegment = competitors[competitorIndex].segmentResponseWeeks.values.contains { $0 > 0 }
        if hasProfitableSegment {
            competitors[competitorIndex].unprofitableWeeks = 0
        } else {
            competitors[competitorIndex].unprofitableWeeks += 1
        }
    }

    private func competitorProductState(for kind: MarketProductKind) -> VehicleProductState {
        switch kind {
        case .standard: .serviced
        case .repaired: .repaired
        case .refurbished, .collector: .refurbished
        case .camper: .camper
        case .workCargo: .workCargo
        case .outdoor: .outdoor
        case .sportTuned: .sportStreet
        case .welfare: .welfareWheelchair
        case .mobileSales: .mobileSales
        case .kitchenCar: .kitchenCar
        }
    }

    private func competitorOutsourcePartner(for kind: MarketProductKind) -> OutsourcePartnerKind {
        switch kind {
        case .standard, .repaired: .generalRepair
        case .workCargo, .outdoor, .welfare, .mobileSales, .kitchenCar: .fabrication
        case .refurbished, .camper, .collector, .sportTuned: .specialist
        }
    }

    private func competitorConversionCostRate(for kind: MarketProductKind) -> Double {
        switch kind {
        case .standard: 0.08
        case .repaired: 0.30
        case .refurbished: 0.45
        case .camper: 1.80
        case .workCargo: 0.22
        case .outdoor: 0.18
        case .collector: 0.70
        case .sportTuned: 0.38
        case .welfare: 0.40
        case .mobileSales: 0.48
        case .kitchenCar: 0.60
        }
    }

    private func competitorHasFacility(
        branch: CompetitorBranch,
        for kind: MarketProductKind
    ) -> Bool {
        switch kind {
        case .camper, .workCargo, .outdoor, .sportTuned, .welfare, .mobileSales, .kitchenCar:
            branch.facilities.contains(.customWorkshop)
        case .standard, .repaired, .refurbished, .collector:
            branch.facilities.contains(.serviceWorkshop)
        }
    }

    private func startCompetitorProductization(
        competitorIndex: Int,
        branchIndex: Int,
        key: MarketSegmentKey
    ) {
        guard competitors.indices.contains(competitorIndex),
              competitors[competitorIndex].branches.indices.contains(branchIndex) else { return }
        let branch = competitors[competitorIndex].branches[branchIndex]
        let reservedCount = branch.productizationQueue.reduce(0) { $0 + $1.count }
        guard branch.inventoryCount + reservedCount < branch.capacity else { return }

        let partner = competitorOutsourcePartner(for: key.productKind)
        let hasFacility = competitorHasFacility(branch: branch, for: key.productKind)
        let responseWeeks = competitors[competitorIndex].segmentResponseWeeks[key] ?? 0
        let outsourced = !hasFacility || responseWeeks < 12
        if outsourced {
            let usedCapacity = competitors[competitorIndex].branches
                .flatMap(\.productizationQueue)
                .filter { $0.outsourcePartner == partner }
                .reduce(0) { $0 + $1.count }
            guard usedCapacity < partner.weeklyCapacity else { return }
        } else {
            let activeInHouseUnits = branch.productizationQueue
                .filter { !$0.outsourced }
                .reduce(0) { $0 + $1.count }
            guard activeInHouseUnits < max(1, branch.workforce.serviceStaff) else { return }
        }

        let trend = activeTrendMultiplier(for: key)
        let matchingTrendStart = segmentTrends.first(where: { $0.affects(key) })?.startTurn
        let procurementTrendHasReachedMarket = matchingTrendStart.map { turn >= $0 + 2 } ?? false
        let delayedProcurementPremium = procurementTrendHasReachedMarket
            ? 1 + max(0, trend - 1) * 0.22
            : 1
        let baseCost = Int(Double(key.category.purchaseCost) * delayedProcurementPremium)
        let conversionBase = Double(baseCost) * competitorConversionCostRate(for: key.productKind)
        let requestedGrade = requestedSpecialtyGrade(
            for: key,
            seed: turn * 61_157 + competitorIndex * 307 + branchIndex * 43
        )
        let selectedGrade: SpecialtyProductGrade?
        if let requestedGrade {
            selectedGrade = SpecialtyProductGrade.allCases
                .filter { $0 <= requestedGrade }
                .sorted(by: >)
                .first(where: { grade in
                    let conversionCost = Int(conversionBase * grade.costMultiplier * (outsourced ? partner.costMultiplier : 1))
                    return competitors[competitorIndex].cash >= baseCost + conversionCost
                })
        } else {
            selectedGrade = nil
        }
        let conversionCost = Int(
            conversionBase
                * (selectedGrade?.costMultiplier ?? 1)
                * (outsourced ? partner.costMultiplier : 1)
        )
        let totalUnitCost = baseCost + conversionCost
        guard competitors[competitorIndex].cash >= totalUnitCost else { return }

        var baseWeeks: Int = switch key.productKind {
        case .standard: 1
        case .repaired: 2
        case .refurbished, .collector: 6
        case .camper: 10
        case .workCargo: 5
        case .outdoor: 4
        case .sportTuned: 7
        case .welfare: 8
        case .mobileSales: 8
        case .kitchenCar: 10
        }
        if let selectedGrade {
            baseWeeks = key.productKind == .collector ? 1 : selectedGrade.rank + 2
        }
        competitors[competitorIndex].cash -= totalUnitCost
        competitors[competitorIndex].branches[branchIndex].productizationQueue.append(
            CompetitorProductizationOrder(
                category: key.category,
                purpose: key.purpose,
                productState: competitorProductState(for: key.productKind),
                marketProductKind: key.productKind,
                productGrade: selectedGrade,
                count: 1,
                unitCost: totalUnitCost,
                quality: outsourced ? (key.productKind == .collector ? 0.86 : 0.90) : (key.productKind == .collector ? 0.90 : 0.94),
                outsourced: outsourced,
                outsourcePartner: outsourced ? partner : nil,
                weeksRemaining: key.productKind.supportsGrades
                    ? min(key.productKind == .collector ? 1 : 4, max(1, baseWeeks + (outsourced ? partner.extraWeeks : 0)))
                    : max(1, baseWeeks + (outsourced ? partner.extraWeeks : 0))
            )
        )
    }

    private func progressCompetitorProductization(
        competitorIndex: Int,
        notes: inout [String]
    ) {
        guard competitors.indices.contains(competitorIndex) else { return }
        for branchIndex in competitors[competitorIndex].branches.indices {
            let queue = competitors[competitorIndex].branches[branchIndex].productizationQueue
            let serviceSlots = max(1, competitors[competitorIndex].branches[branchIndex].workforce.serviceStaff)
            let progressingInHouse = Set(queue.indices.filter { !queue[$0].outsourced }.prefix(serviceSlots))
            for orderIndex in queue.indices where queue[orderIndex].outsourced || progressingInHouse.contains(orderIndex) {
                competitors[competitorIndex].branches[branchIndex].productizationQueue[orderIndex].weeksRemaining -= 1
            }
            let completed = competitors[competitorIndex].branches[branchIndex].productizationQueue.filter {
                $0.weeksRemaining <= 0
            }
            competitors[competitorIndex].branches[branchIndex].productizationQueue.removeAll {
                $0.weeksRemaining <= 0
            }
            for order in completed {
                addCompetitorInventory(
                    competitorIndex: competitorIndex,
                    branchIndex: branchIndex,
                    category: order.category,
                    purpose: order.purpose,
                    count: order.count,
                    unitCost: order.unitCost,
                    quality: order.quality,
                    productState: order.productState,
                    marketProductKind: order.marketProductKind,
                    productGrade: order.productGrade
                )
                if order.marketProductKind.isNiche {
                    notes.append("\(competitors[competitorIndex].name)の\(order.marketProductKind.name)商品が完成しました")
                }
            }
        }
    }

    private func updateMarketEntrants(notes: inout [String]) {
        var exiting: [Int] = []
        for index in competitors.indices where competitors[index].isMarketEntrant {
            if competitors[index].cash < 0 {
                competitors[index].cashShortageWeeks += 1
            } else {
                competitors[index].cashShortageWeeks = 0
            }
            let weeklyProfit = competitors[index].branches.reduce(0) { $0 + $1.lastProfit }
            if weeklyProfit < 0 {
                competitors[index].unprofitableWeeks += 1
            } else {
                competitors[index].unprofitableWeeks = 0
            }
            if competitors[index].cashShortageWeeks >= 8 || competitors[index].unprofitableWeeks >= 12 {
                exiting.append(index)
            }
        }
        for index in exiting.sorted(by: >) {
            let company = competitors[index]
            for plotID in company.plotIDs {
                if let plotIndex = plots.firstIndex(where: { $0.id == plotID }) {
                    plots[plotIndex].occupant = .available
                }
            }
            competitors.remove(at: index)
            let event = CityEvent(
                turn: turn + 1,
                kind: .competitorExit,
                title: "\(company.name)が市場撤退",
                detail: "創業資金を使い切り、ニッチ市場から撤退しました",
                isPositive: true
            )
            recordCityEvent(event)
            notes.append(event.detail)
        }

        guard turn >= 8,
              turn.isMultiple(of: 4),
              competitors.filter(\.isMarketEntrant).count < 2 else { return }
        let candidates = segmentMarkets.compactMap { key, state -> MarketSegmentKey? in
            let recent = state.recentFourWeeks
            let averageUnmet = Double(recent.reduce(0) { $0 + $1.unmetDemand }) / Double(max(1, recent.count))
            guard key.productKind.isNiche,
                  state.blueOceanWeeks >= 8,
                  recent.count >= 4,
                  averageUnmet >= 1,
                  segmentMarginRate(for: key.productKind) >= 0.12,
                  competingInventory(for: key) == 0 else { return nil }
            return key
        }.sorted {
            let lhs = segmentMarkets[$0]?.recentFourWeeks.reduce(0) { $0 + $1.unmetDemand } ?? 0
            let rhs = segmentMarkets[$1]?.recentFourWeeks.reduce(0) { $0 + $1.unmetDemand } ?? 0
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        }
        guard let key = candidates.first else { return }
        let occupied = Set(competitors.flatMap(\.plotIDs) + stores.map(\.plotID))
        let availablePlots = plots.filter {
            $0.district == key.district
                && !occupied.contains($0.id)
                && isAvailable($0.occupant)
                && $0.development == nil
                && $0.structure != .vacant
        }
        guard let candidate = availablePlots.min(by: { $0.price < $1.price }),
              let plotIndex = plots.firstIndex(where: { $0.id == candidate.id }) else { return }

        let entrantNumber = competitors.filter(\.isMarketEntrant).count + 1
        let startupCapital = max(
            6_000,
            candidate.price + StoreType.standard.buildCost
                + Int(Double(key.category.purchaseCost) * segmentCapitalMultiplier(for: key.productKind))
                + 1_200
        )
        var entrant = Competitor(
            name: entrantNumber == 1 ? "ブルーウェーブ商会" : "ニッチモータース",
            strategy: "\(key.productKind.name)の専門参入",
            colorHex: entrantNumber == 1 ? "19A89D" : "D04D86",
            cash: startupCapital,
            plotIDs: [],
            strength: 0.78,
            category: key.category,
            salesAbility: 58,
            procurementAbility: 62,
            researchAbility: 72,
            serviceAbility: 55
        )
        entrant.cash -= candidate.price + StoreType.standard.buildCost
        entrant.isMarketEntrant = true
        entrant.segmentResponseWeeks[key] = 8
        entrant.branches = [
            CompetitorBranch(
                plotID: candidate.id,
                capacity: 16,
                inventory: [],
                priceIndex: 1.08,
                advertising: 55,
                reputation: 0.56,
                facilities: [],
                marketPolicy: StoreMarketPolicy(
                    priorityCategories: [key.category],
                    targetPurpose: key.purpose,
                    acceptedConditions: [.normal, .rough, .faulty]
                ),
                expertise: BusinessExpertise(),
                lastRevenue: 0,
                lastProfit: 0
            )
        ]
        competitors.append(entrant)
        plots[plotIndex].occupant = .competitor(name: entrant.name)
        startCompetitorProductization(
            competitorIndex: competitors.count - 1,
            branchIndex: 0,
            key: key
        )
        let event = CityEvent(
            turn: turn + 1,
            kind: .competitorEntry,
            title: "小規模競合が新規参入",
            detail: "\(entrant.name)が\(key.name)のブルーオーシャンへ参入しました",
            district: key.district,
            plotID: candidate.id,
            isPositive: false
        )
        recordCityEvent(event)
        notes.append(event.detail)
    }

    private func progressPriceWars(notes: inout [String]) {
        let resolvingTurn = turn + 1
        for challenge in priceWarChallenges where challenge.expiresTurn == resolvingTurn {
            let rivalName = competitorName(for: challenge.competitorID)
            let result: String
            let positive: Bool
            switch challenge.response {
            case .none:
                result = "対抗策を取らず、地域シェアと店舗評判に傷が残りました"
                positive = false
                for storeIndex in stores.indices where plot(id: stores[storeIndex].plotID)?.district == challenge.district {
                    stores[storeIndex].reputation = max(0.40, stores[storeIndex].reputation - 0.02)
                }
                if let competitorIndex = competitors.firstIndex(where: { $0.id == challenge.competitorID }) {
                    competitors[competitorIndex].strength = min(1.28, competitors[competitorIndex].strength + 0.025)
                }
            case .counterSale:
                result = "対抗セールで客足を奪い返し、競合の体力を削りました"
                positive = true
                if let competitorIndex = competitors.firstIndex(where: { $0.id == challenge.competitorID }) {
                    competitors[competitorIndex].cash -= 240
                    competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.025)
                }
            case .brandDefense:
                result = "価格を守ったまま顧客流出を抑え、ブランド優位を築きました"
                positive = true
                if let competitorIndex = competitors.firstIndex(where: { $0.id == challenge.competitorID }) {
                    competitors[competitorIndex].strength = max(0.72, competitors[competitorIndex].strength - 0.015)
                }
            }
            let event = CityEvent(
                turn: resolvingTurn,
                kind: .priceWar,
                title: "価格戦争が終結",
                detail: "\(challenge.district.shortName)地区の\(rivalName)との競争が終結。\(result)",
                district: challenge.district,
                isPositive: positive
            )
            recordCityEvent(event)
            notes.append(event.detail)
        }

        guard turn >= 12,
              turn.isMultiple(of: 24),
              !priceWarChallenges.contains(where: { $0.expiresTurn > turn }),
              !stores.isEmpty else { return }
        let playerDistricts = Set(stores.compactMap { store in
            store.isOperational ? plot(id: store.plotID)?.district : nil
        })
        let candidates = competitors.filter { competitor in
            competitor.plotIDs.contains { plotID in
                guard let district = plot(id: plotID)?.district else { return false }
                return playerDistricts.contains(district)
            }
        }
        guard !candidates.isEmpty else { return }
        let aggressor = candidates[(turn / 24) % candidates.count]
        let contestedDistricts = Set(aggressor.plotIDs.compactMap { plot(id: $0)?.district }).intersection(playerDistricts)
        guard let district = contestedDistricts.sorted(by: { $0.rawValue < $1.rawValue }).first else { return }
        let startTurn = resolvingTurn
        let challenge = PriceWarChallenge(
            competitorID: aggressor.id,
            district: district,
            startedTurn: startTurn,
            expiresTurn: startTurn + 4,
            intensity: min(1.20, max(0.85, aggressor.strength))
        )
        priceWarChallenges.append(challenge)
        priceWarChallenges.removeAll { $0.expiresTurn < resolvingTurn - 40 }
        let event = CityEvent(
            turn: resolvingTurn,
            kind: .priceWar,
            title: "競合が価格戦争を開始",
            detail: "\(aggressor.name)が\(district.shortName)地区で4週間の大幅値下げ。未対応では集客と成約率が低下します",
            district: district,
            isPositive: false
        )
        recordCityEvent(event)
        notes.append(event.detail)
    }

    private func competitorPlotScore(company: Competitor, plot: LandPlot) -> Double {
        let district = district(for: plot)
        let categoryDemand = district.demands[company.category] ?? 0.65
        let strategyFit: Double
        switch company.name {
        case "バリューオート":
            strategyFit = [.industrial, .highway].contains(plot.district) ? 1.35 : 0.9
        case "プレミアモータース":
            strategyFit = plot.district == .downtown ? 1.55 : (plot.district == .station ? 1.1 : 0.75)
        default:
            strategyFit = [.emerging, .suburb, .highway].contains(plot.district) ? 1.30 : 0.92
        }
        let affordability = max(0.55, 1.30 - Double(plot.price) / Double(max(1, company.cash)))
        return profitabilityScore(for: plot) * categoryDemand * strategyFit * affordability
    }

    private func updateLandValues(notes: inout [String]) {
        var occupancy: [DistrictKind: (total: Int, used: Int)] = [:]
        for plot in plots {
            var counts = occupancy[plot.district] ?? (0, 0)
            counts.total += 1
            if !isAvailable(plot.occupant) { counts.used += 1 }
            occupancy[plot.district] = counts
        }
        let crisisLimit = activeEconomicEvents.contains {
            $0.kind == .housingCreditCrisis && [.onset, .acute].contains($0.phase)
        } ? 0.025 : 0.010
        var growth: [DistrictKind: Double] = [:]
        for d in districts {
            guard let counts = occupancy[d.kind] else { continue }
            let rateGap = (economicState.baseInterestRatePercent - 1) / 7
            let localTraffic = (d.trafficIndex - 1) * 0.025
            let occupiedShare = Double(counts.used) / Double(counts.total)
            let scarcity = (occupiedShare - 0.55) * 0.035
            var eventAnnualImpact = 0.0
            for event in activeEconomicEvents {
                let strength = event.severity * (event.phase == .recovery ? 0.35 : 1)
                switch event.kind {
                case .housingCreditCrisis: eventAnnualImpact -= 0.18 * strength
                case .broadEconomicBoom: eventAnnualImpact += 0.12 * strength
                case .aiInvestmentBoom where [.downtown, .industrial, .emerging].contains(d.kind):
                    eventAnnualImpact += 0.10 * strength
                case .regionalFactoryInvestment where [.industrial, .emerging, .highway].contains(d.kind):
                    eventAnnualImpact += 0.14 * strength
                case .monetaryTightening: eventAnnualImpact -= 0.05 * strength
                case .monetaryEasing: eventAnnualImpact += 0.04 * strength
                default: break
                }
            }
            let annualTarget = (d.growthRate - 1.0)
                + (economicState.realActivityIndex - 1) * 0.20
                + (economicState.creditAvailabilityIndex - 1) * 0.12
                - rateGap * 0.06
                + localTraffic
                + scarcity
                + eventAnnualImpact
            growth[d.kind] = annualTarget / 52
        }
        var largestChange: (plot: LandPlot, rate: Double)?
        var updated = plots
        for index in updated.indices {
            guard let desiredWeeklyGrowth = growth[updated[index].district] else { continue }
            let noise = (deterministicVariation(seed: turn + updated[index].id) - 1) / 1_300
            let rawGrowth = updated[index].lastPriceChange * 0.92 + desiredWeeklyGrowth * 0.08 + noise
            let weeklyGrowth = min(crisisLimit, max(-crisisLimit, rawGrowth))
            updated[index].lastPriceChange = weeklyGrowth
            // 週の増減は1万円に満たないことが多いので、端数を残して積み上げる。
            updated[index].exactPrice = max(1_200, updated[index].exactPrice * (1 + weeklyGrowth))
            let rentGrowth = weeklyGrowth * 0.35 + (economicState.costPressureIndex - 1) / 52 * 0.12
            updated[index].exactMonthlyRent = max(8, updated[index].exactMonthlyRent * (1 + rentGrowth))
            if abs(weeklyGrowth) > abs(largestChange?.rate ?? 0) { largestChange = (updated[index], weeklyGrowth) }
        }
        plots = updated
        if let change = largestChange, abs(change.rate) >= 0.002 {
            let direction = change.rate >= 0 ? "上昇" : "下落"
            recordCityEvent(CityEvent(turn: turn + 1, kind: .landPrice, title: "地価が\(direction)", detail: "\(change.plot.district.shortName)地区で前週比\(String(format: "%+.1f", change.rate * 100))%", district: change.plot.district, plotID: change.plot.id, isPositive: change.rate >= 0))
        }
        if let lastIndex = economicHistory.indices.last {
            economicHistory[lastIndex].cityLandPriceIndex = cityLandPriceIndex
        }
    }

    private func updateLeaseContracts(at currentTurn: Int, notes: inout [String]) {
        for storeIndex in stores.indices where stores[storeIndex].acquisition == .lease {
            for contractIndex in stores[storeIndex].leaseContracts.indices {
                if stores[storeIndex].leaseContracts[contractIndex].nextReviewTurn == currentTurn + 4,
                   let marketRent = plot(id: stores[storeIndex].leaseContracts[contractIndex].plotID)?.monthlyRent {
                    stores[storeIndex].leaseContracts[contractIndex].announcedMonthlyRent = marketRent
                    let currentRent = stores[storeIndex].leaseContracts[contractIndex].monthlyRent
                    let difference = marketRent - currentRent
                    notes.append(
                        "賃料改定予告：\(stores[storeIndex].name)の月額賃料が4週後に"
                            + "\(currentRent.currency)から\(marketRent.currency)へ"
                            + (difference >= 0 ? "上がる見込みです" : "下がる見込みです")
                    )
                }
                guard stores[storeIndex].leaseContracts[contractIndex].nextReviewTurn <= currentTurn else { continue }
                let contract = stores[storeIndex].leaseContracts[contractIndex]
                let renewedRent = contract.announcedMonthlyRent
                    ?? plot(id: contract.plotID)?.monthlyRent
                    ?? contract.monthlyRent
                stores[storeIndex].leaseContracts[contractIndex].monthlyRent = renewedRent
                stores[storeIndex].leaseContracts[contractIndex].nextReviewTurn = currentTurn + 48
                stores[storeIndex].leaseContracts[contractIndex].announcedMonthlyRent = nil
                notes.append("賃料契約更新：\(stores[storeIndex].name)の月額賃料を\(renewedRent.currency)へ改定しました")
            }
        }
    }

    private func simulateDistrictDynamics(notes: inout [String]) {
        for index in districts.indices {
            let annualGrowth = districts[index].growthRate - 1
            let noise = deterministicVariation(seed: turn * 31 + index * 9) - 1
            let populationRate = annualGrowth / 52 + noise * 0.0005
            districts[index].population = max(20_000, Int(Double(districts[index].population) * (1 + populationRate)))
            districts[index].trafficIndex = min(1.75, max(0.65, districts[index].trafficIndex * (1 + populationRate * 0.18 + noise * 0.001)))

            for category in VehicleCategory.allCases {
                let current = districts[index].demands[category] ?? 0.68
                let categoryShift = (deterministicVariation(seed: turn * 43 + index * 13 + categoryIndex(category)) - 1) * 0.004
                let nextDemand = min(1.75, max(0.38, current + categoryShift))
                districts[index].demands[category] = nextDemand

                // 持ち込み供給は地域需要を後追いする。完全一致にはせず、
                // 地域差と週ごとの品薄・だぶつきは残す。
                let currentSupply = districts[index].supplies[category] ?? 0.58
                let supplyNoise = (
                    deterministicVariation(
                        seed: turn * 47 + index * 17 + categoryIndex(category) * 3
                    ) - 1
                ) * 0.003
                let demandCorrection = (nextDemand - currentSupply) * 0.035
                districts[index].supplies[category] = min(
                    1.65,
                    max(0.34, currentSupply + demandCorrection + supplyNoise)
                )
            }
            let storesInDistrict = competitorCount(in: districts[index].kind) + stores.filter { plot(id: $0.plotID)?.district == districts[index].kind }.count
            districts[index].competition = min(1.75, max(0.42, 0.52 + Double(storesInDistrict) * 0.17 + districts[index].trafficIndex * 0.18))
        }

        if turn.isMultiple(of: 12), let hottest = districts.max(by: { $0.population < $1.population }) {
            let category = hottest.demands.max(by: { $0.value < $1.value })?.key ?? .compact
            recordCityEvent(CityEvent(turn: turn + 1, kind: .demand, title: "\(hottest.kind.shortName)地区の需要変化", detail: "人口\(hottest.population.formatted())人・\(category.name)需要が最も強い地域です", district: hottest.kind))
        }
    }

    private func progressDevelopments(notes: inout [String]) {
        for index in plots.indices where plots[index].development != nil {
            plots[index].development?.monthsRemaining -= 1
            guard let project = plots[index].development, project.monthsRemaining <= 0 else { continue }
            if let districtIndex = districts.firstIndex(where: { $0.kind == plots[index].district }) {
                districts[districtIndex].population += project.populationBoost
                districts[districtIndex].trafficIndex = min(1.8, districts[districtIndex].trafficIndex + project.trafficBoost)
                districts[districtIndex].growthRate = min(1.09, districts[districtIndex].growthRate + 0.006)
            }
            plots[index].growth += 0.06
            plots[index].visibility = min(1.2, plots[index].visibility + 0.05)
            let event = CityEvent(turn: turn + 1, kind: .development, title: "\(project.title)が完成", detail: "\(plots[index].district.shortName)地区の人口と交通量が増加しました", district: plots[index].district, plotID: plots[index].id)
            plots[index].development = nil
            recordCityEvent(event)
            notes.append(event.detail)
        }

        guard turn > 0, turn.isMultiple(of: 72), !plots.contains(where: { $0.development != nil }) else { return }
        let candidates = plots.indices.filter { isAvailable(plots[$0].occupant) }
        guard let index = candidates.max(by: { plots[$0].growth < plots[$1].growth }) else { return }
        plots[index].development = DevelopmentProject(title: "複合商業・住宅開発", monthsRemaining: 24, populationBoost: 3_600, trafficBoost: 0.08)
        let event = CityEvent(turn: turn + 1, kind: .development, title: "新しい開発計画", detail: "\(plots[index].district.shortName)地区で複合開発が始まります。完成まで24週間", district: plots[index].district, plotID: plots[index].id)
        recordCityEvent(event)
        notes.append(event.detail)
    }

    private func recordCityEvent(_ event: CityEvent) {
        cityEvents.insert(event, at: 0)
        if cityEvents.count > 24 { cityEvents.removeLast(cityEvents.count - 24) }
    }

    private func categoryIndex(_ category: VehicleCategory) -> Int {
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

    private func vehicleModelIfAvailable(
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

    private func vehicleModel(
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

    private func lastProductionYear(for model: VehicleCatalogEntry) -> Int {
        let nextLaunch = VehicleCatalog.laterLaunches(for: model).first
        let nominalEnd = nextLaunch.map { 2026 + $0 / 48 } ?? (launchYear(for: model) + 6)
        return min(year, nominalEnd)
    }

    private func usedVehicleProfile(for model: VehicleCatalogEntry, seed: Int, maximumAge: Int = 14) -> UsedVehicleProfile {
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

    private func recalculateAssets() {
        finance.landAssets = stores.filter { $0.acquisition == .purchase }.reduce(0) { total, store in
            total + store.plotIDs.compactMap { plot(id: $0)?.price }.reduce(0, +)
        }
        finance.buildingAssets = stores.reduce(0) { $0 + $1.type.buildCost + $1.facilityInvestment }
            + regionalOperations.reduce(0) { $0 + $1.officeLevel * 2_400 + $1.franchiseStores * 1_100 + $1.acquiredStores * 4_200 }
        finance.inventoryAssets = inventoryAssetValue()
        finance.debt = debt
    }

    private func resolveCustomerClaims(at resolvingTurn: Int, notes: inout [String]) -> [UUID: Int] {
        let dueClaims = pendingCustomerClaims.filter { $0.dueTurn <= resolvingTurn }
        var costsByStore: [UUID: Int] = [:]
        for claim in dueClaims {
            costsByStore[claim.storeID, default: 0] += claim.compensationCost
            if let storeIndex = stores.firstIndex(where: { $0.id == claim.storeID }) {
                recordClaimReview(claim, storeIndex: storeIndex)
                let detail = "\(claim.vehicleName)の\(claim.issue.name)が販売後に判明。補償費\(claim.compensationCost.currency)を支払い、店舗評判が低下しました"
                notes.append("\(stores[storeIndex].name)：\(detail)")
                recordCityEvent(CityEvent(
                    turn: resolvingTurn,
                    kind: .customerClaim,
                    title: "販売後クレーム",
                    detail: detail,
                    district: plot(id: stores[storeIndex].plotID)?.district,
                    plotID: stores[storeIndex].plotID,
                    isPositive: false
                ))
            }
            pendingCustomerClaims.removeAll { $0.id == claim.id }
        }
        return costsByStore
    }

    private func progressEmployeeCareers(notes: inout [String]) {
        for storeIndex in stores.indices {
            for employeeIndex in stores[storeIndex].employees.indices {
                stores[storeIndex].employees[employeeIndex].tenureWeeks += 1
            }
            let departures = stores[storeIndex].employees.filter { employee in
                let risk = employeePoachingRisk(employee)
                guard risk > 0 else { return false }
                let nameSeed = employee.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
                return transactionRoll(seed: (turn + 1) * 307 + stores[storeIndex].plotID * 41 + nameSeed) < risk
            }
            for employee in departures {
                stores[storeIndex].employees.removeAll { $0.id == employee.id }
                let detail = employee.assignment == .manager
                    ? "店長の\(employee.name)が競合店からの引き抜きに応じて退職しました。次の店長を選んでください"
                    : "\(employee.name)が競合店からの引き抜きに応じて退職しました。昇給で流出リスクを下げられます"
                notes.append("\(stores[storeIndex].name)：\(detail)")
                recordCityEvent(CityEvent(
                    turn: turn + 1,
                    kind: .staffPoaching,
                    title: "競合による人材引き抜き",
                    detail: detail,
                    district: plot(id: stores[storeIndex].plotID)?.district,
                    plotID: stores[storeIndex].plotID,
                    isPositive: false
                ))
            }
        }
    }

    /// 腕の良い整備担当から順に、使った工数を記録する。
    private func recordServiceEffort(_ amount: Int, storeIndex: Int) {
        let technicians = stores[storeIndex].employees.indices
            .filter { stores[storeIndex].employees[$0].assignment == .service }
            .sorted { stores[storeIndex].employees[$0].serviceSkill > stores[storeIndex].employees[$1].serviceSkill }
        var remaining = amount
        for index in technicians where remaining > 0 {
            let allocation = min(remaining, stores[storeIndex].employees[index].remainingWorkEffort)
            stores[storeIndex].employees[index].currentWeekPerformance.workEffortUsed += allocation
            remaining -= allocation
        }
    }

    /// 車検と点検の時期が来た固定客を迎える。整備担当の工数は、在庫の商品化より先に使う。
    private func serveReturningCustomers(notes: inout [String]) -> [UUID: AfterServiceWeek] {
        var weeks: [UUID: AfterServiceWeek] = [:]
        replacementCustomers = [:]
        for index in stores.indices where stores[index].isOperational && !stores[index].customers.isEmpty {
            let store = stores[index]
            let today = turn + 1
            let capacity = store.handlesInspections ? store.weeklyWorkshopLabor : 0
            let returnRates = [false, true].map(store.inspectionReturnRate(hadCheckup:))
            var week = AfterServiceWeek(turn: today)
            var labor = capacity
            var remaining: [ServiceCustomer] = []
            for (offset, visitor) in store.customers.enumerated() {
                var customer = visitor
                let seed = today * 15_013 + store.plotID * 331 + offset * 89
                let isPremium = isPremiumVehicle(customer.modelID)
                if customer.inspectionTurn <= today {
                    guard marketRoll(seed: seed + 3) < returnRates[customer.hadCheckup ? 1 : 0] else {
                        week.departures += 1
                        continue
                    }
                    guard marketRoll(seed: seed + 5) >= customer.replacementRate else {
                        week.replacements += 1
                        replacementCustomers[store.id, default: []].append(customer)
                        continue
                    }
                    var ticket = ServiceTicket.inspection(customer.category, isPremium: isPremium)
                    if ticket.work <= labor {
                        labor -= ticket.work
                        week.inspections += 1
                    } else {
                        ticket = ticket.outsourced
                        week.outsourcedInspections += 1
                    }
                    week.revenue += ticket.price
                    week.cost += ticket.cost
                    customer.inspections += 1
                    customer.inspectionTurn = today + ServiceCustomer.inspectionInterval
                    customer.hadCheckup = false
                } else if customer.isCheckupDue(at: today), marketRoll(seed: seed + 7) < store.carePlan.checkupRate {
                    let ticket = ServiceTicket.checkup(customer.category, isPremium: isPremium)
                    if ticket.work <= labor {
                        labor -= ticket.work
                        week.checkups += 1
                        week.revenue += ticket.price
                        week.cost += ticket.cost
                        customer.hadCheckup = true
                    }
                }
                remaining.append(customer)
            }
            stores[index].customers = remaining
            stores[index].afterServiceWeeks.insert(week, at: 0)
            if stores[index].afterServiceWeeks.count > 12 { stores[index].afterServiceWeeks.removeLast() }
            weeks[store.id] = week
            recordServiceEffort(capacity - labor, storeIndex: index)
            if let technician = store.employees.filter({ $0.assignment == .service }).max(by: { $0.serviceSkill < $1.serviceSkill }) {
                updateEmployeePerformance(employeeID: technician.id, storeIndex: index) {
                    $0.servicesCompleted += week.inspections + week.checkups
                }
            }
            if let note = afterServiceNote(week) { notes.append("\(store.name)：\(note)") }
            if week.replacements > 0 {
                notes.append("\(store.name)：車検の時期を迎えた固定客\(week.replacements)組が、買い替えの商談に来ます")
            }
        }
        return weeks
    }

    private func afterServiceNote(_ week: AfterServiceWeek) -> String? {
        let inspections = week.inspections + week.outsourcedInspections
        var visits: [String] = []
        if inspections > 0 {
            visits.append("車検\(inspections)件" + (week.outsourcedInspections > 0 ? "（うち\(week.outsourcedInspections)件は提携工場）" : ""))
        }
        if week.checkups > 0 { visits.append("点検・修理\(week.checkups)件") }
        var parts: [String] = []
        if !visits.isEmpty { parts.append("\(visits.joined(separator: "、"))で粗利\(week.grossProfit.currency)") }
        if week.departures > 0 { parts.append("\(week.departures)組はよその店へ移りました") }
        return parts.isEmpty ? nil : "固定客の整備 " + parts.joined(separator: "、")
    }

    private func progressWorkshopProjects(notes: inout [String]) {
        for storeIndex in stores.indices {
            var labor = stores[storeIndex].weeklyWorkshopLabor
            let ordered = stores[storeIndex].inventory.indices
                .filter { stores[storeIndex].inventory[$0].workshopProject != nil }
                .sorted { lhs, rhs in
                    let left = stores[storeIndex].inventory[lhs].workshopProject!
                    let right = stores[storeIndex].inventory[rhs].workshopProject!
                    if left.priority != right.priority { return left.priority > right.priority }
                    if left.startedTurn != right.startedTurn { return left.startedTurn < right.startedTurn }
                    // UUID はゲームの乱数 seed とは独立して生成されるため、
                    // 同条件の案件は永続配列上の順序で安定的に処理する。
                    return lhs < rhs
                }
            for batchIndex in ordered {
                guard var project = stores[storeIndex].inventory[batchIndex].workshopProject else { continue }
                if project.outsourced {
                    project.outsourcedWeeksRemaining -= 1
                } else if project.remainingWork > 0, labor > 0 {
                    let allocation = min(20, labor, project.remainingWork)
                    project.remainingWork -= allocation
                    labor -= allocation
                    recordServiceEffort(allocation, storeIndex: storeIndex)
                } else if project.remainingWork <= 0, project.inspectionWeeksRemaining > 0 {
                    project.inspectionWeeksRemaining -= 1
                }
                let completed = project.outsourced
                    ? project.outsourcedWeeksRemaining <= 0
                    : project.remainingWork <= 0 && project.inspectionWeeksRemaining <= 0
                if !completed {
                    stores[storeIndex].inventory[batchIndex].workshopProject = project
                    continue
                }
                stores[storeIndex].inventory[batchIndex].condition = project.targetCondition
                if let completedState = project.kind.productState {
                    stores[storeIndex].inventory[batchIndex].productState = completedState
                }
                stores[storeIndex].inventory[batchIndex].productGrade = project.targetGrade
                if project.kind == .repair {
                    stores[storeIndex].inventory[batchIndex].fault = .none
                    stores[storeIndex].inventory[batchIndex].faultRevealed = true
                }
                stores[storeIndex].inventory[batchIndex].workshopProject = nil
                stores[storeIndex].inventory[batchIndex].dispositionPlan = .retail
                stores[storeIndex].expertise.add(
                    category: stores[storeIndex].inventory[batchIndex].category,
                    purpose: stores[storeIndex].inventory[batchIndex].productState.purpose,
                    project: project.kind,
                    points: project.outsourced ? 1 : 2
                )
                stores[storeIndex].completedProjects[project.kind, default: 0] += 1
                companyExpertise.add(
                    category: stores[storeIndex].inventory[batchIndex].category,
                    purpose: stores[storeIndex].inventory[batchIndex].productState.purpose,
                    project: project.kind,
                    points: project.outsourced ? 1 : 2
                )
                if !project.outsourced,
                   let technicianID = stores[storeIndex].employees.filter({ $0.assignment == .service }).max(by: { $0.serviceSkill < $1.serviceSkill })?.id {
                    awardEmployeeExperience(employeeID: technicianID, storeIndex: storeIndex, focus: .service, successful: true)
                    updateEmployeePerformance(employeeID: technicianID, storeIndex: storeIndex) { $0.servicesCompleted += 1 }
                }
                let completedProductKind = marketProductKind(for: stores[storeIndex].inventory[batchIndex])
                let gradeText = project.targetGrade.map { "・\($0.name(for: completedProductKind))" } ?? ""
                notes.append("\(stores[storeIndex].name)：\(stores[storeIndex].inventory[batchIndex].vehicleName)の\(project.kind.name)\(gradeText)が完成（\(project.targetCondition.displayText)）")
            }

            let storeID = stores[storeIndex].id
            let orderIndices = customerCustomizationOrders.indices
                .filter {
                    customerCustomizationOrders[$0].storeID == storeID
                        && customerCustomizationOrders[$0].status == .active
                }
                .sorted {
                    let left = customerCustomizationOrders[$0]
                    let right = customerCustomizationOrders[$1]
                    if left.priority != right.priority { return left.priority > right.priority }
                    return (left.startedTurn ?? left.generatedTurn) < (right.startedTurn ?? right.generatedTurn)
                }
            var completedOrderIDs: Set<UUID> = []
            for orderIndex in orderIndices {
                if customerCustomizationOrders[orderIndex].remainingWork > 0, labor > 0 {
                    let allocation = min(20, labor, customerCustomizationOrders[orderIndex].remainingWork)
                    customerCustomizationOrders[orderIndex].remainingWork -= allocation
                    labor -= allocation
                    recordServiceEffort(allocation, storeIndex: storeIndex)
                } else if customerCustomizationOrders[orderIndex].remainingWork <= 0,
                          customerCustomizationOrders[orderIndex].inspectionWeeksRemaining > 0 {
                    customerCustomizationOrders[orderIndex].inspectionWeeksRemaining -= 1
                }
                guard customerCustomizationOrders[orderIndex].remainingWork <= 0,
                      customerCustomizationOrders[orderIndex].inspectionWeeksRemaining <= 0 else { continue }
                let order = customerCustomizationOrders[orderIndex]
                cash += order.quotedRevenue
                stores[storeIndex].pendingCustomizationRevenue += order.quotedRevenue
                stores[storeIndex].pendingCustomizationCOGS += order.materialCost
                stores[storeIndex].expertise.add(
                    category: order.category,
                    purpose: order.kind.productState?.purpose,
                    project: order.kind,
                    points: 2
                )
                stores[storeIndex].completedProjects[order.kind, default: 0] += 1
                companyExpertise.add(
                    category: order.category,
                    purpose: order.kind.productState?.purpose,
                    project: order.kind,
                    points: 2
                )
                completedOrderIDs.insert(order.id)
                let orderProductKind = MarketProductKind.resolve(
                    productState: order.kind.productState ?? .stock,
                    isRareClassic: VehicleCatalog.entry(id: order.modelID)?.isRareClassic == true
                )
                notes.append("\(stores[storeIndex].name)：持ち込み\(order.vehicleName)の\(order.kind.name)・\(order.grade.name(for: orderProductKind))が完成（売上\(order.quotedRevenue.currency)）")
            }
            if !completedOrderIDs.isEmpty {
                customerCustomizationOrders.removeAll { completedOrderIDs.contains($0.id) }
            }
        }
    }

    private func progressStoreProjects(notes: inout [String]) {
        for index in stores.indices {
            if let remaining = stores[index].openingMonthsRemaining {
                let next = remaining - 1
                if next <= 0 {
                    stores[index].openingMonthsRemaining = nil
                    let text = "\(stores[index].name)が完成し、営業を開始しました"
                    notes.append(text)
                    recordCityEvent(CityEvent(
                        turn: turn + 1,
                        kind: .storeGrowth,
                        title: "新店舗がオープン",
                        detail: text,
                        district: plot(id: stores[index].plotID)?.district,
                        plotID: stores[index].plotID
                    ))
                } else {
                    stores[index].openingMonthsRemaining = next
                    notes.append("\(stores[index].name)は建設中（完成まで\(next)週間）")
                }
            }

            if let remaining = stores[index].renovationMonthsRemaining,
               let target = stores[index].pendingType {
                let next = remaining - 1
                if next <= 0 {
                    stores[index].type = target
                    stores[index].pendingType = nil
                    stores[index].renovationMonthsRemaining = nil
                    let text = "\(stores[index].name)の改装が完了し、\(target.name)になりました"
                    notes.append(text)
                    recordCityEvent(CityEvent(
                        turn: turn + 1,
                        kind: .storeGrowth,
                        title: "店舗改装が完了",
                        detail: text,
                        district: plot(id: stores[index].plotID)?.district,
                        plotID: stores[index].plotID
                    ))
                } else {
                    stores[index].renovationMonthsRemaining = next
                    notes.append("\(stores[index].name)は改装中（完成まで\(next)週間）")
                }
            }
            synchronizeParcelUse(for: stores[index])
        }
    }

    private func inventoryAssetValue() -> Int {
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

    private func removeInventory(category: VehicleCategory, count: Int, from storeIndex: Int) -> RemovedInventory? {
        guard count > 0,
              stores.indices.contains(storeIndex),
              stores[storeIndex].inventory.filter({ $0.category == category && $0.productState == .stock && !$0.isInWorkshop && !$0.isReserved }).reduce(0, { $0 + $1.count }) >= count else { return nil }
        var remaining = count
        var totalCost = 0
        var totalQuality = 0.0
        var totalModelYear = 0
        var totalMileage = 0
        var totalAcquiredTurn = 0
        var representativeModelID: String?
        var representativeIssue: VehicleIssueRecord?
        while remaining > 0,
              let batchIndex = stores[storeIndex].inventory.firstIndex(where: { $0.category == category && $0.count > 0 && $0.productState == .stock && !$0.isInWorkshop && !$0.isReserved }) {
            let taken = min(remaining, stores[storeIndex].inventory[batchIndex].count)
            representativeModelID = representativeModelID ?? stores[storeIndex].inventory[batchIndex].modelID
            if representativeModelID == stores[storeIndex].inventory[batchIndex].modelID, representativeIssue == nil {
                representativeIssue = stores[storeIndex].inventory[batchIndex].vehicleIssue
            }
            totalCost += stores[storeIndex].inventory[batchIndex].averageCost * taken
            totalQuality += stores[storeIndex].inventory[batchIndex].quality * Double(taken)
            totalModelYear += stores[storeIndex].inventory[batchIndex].modelYear * taken
            totalMileage += stores[storeIndex].inventory[batchIndex].mileage * taken
            totalAcquiredTurn += stores[storeIndex].inventory[batchIndex].acquiredTurn * taken
            stores[storeIndex].inventory[batchIndex].count -= taken
            remaining -= taken
            if stores[storeIndex].inventory[batchIndex].count == 0 {
                stores[storeIndex].inventory.remove(at: batchIndex)
            }
        }
        guard let representativeModelID else { return nil }
        return RemovedInventory(
            averageCost: totalCost / count,
            quality: totalQuality / Double(count),
            modelID: representativeModelID,
            modelYear: totalModelYear / count,
            mileage: totalMileage / count,
            acquiredTurn: totalAcquiredTurn / count,
            vehicleIssue: representativeIssue
        )
    }

    private func processInboundShipments(notes: inout [String]) {
        for index in inboundShipments.indices { inboundShipments[index].monthsRemaining -= 1 }
        let arriving = inboundShipments.filter { $0.monthsRemaining <= 0 }
        for shipment in arriving {
            guard let storeIndex = stores.firstIndex(where: { $0.id == shipment.storeID }) else { continue }
            let free = stores[storeIndex].type.capacity - stores[storeIndex].inventoryCount
            guard free >= shipment.count else {
                if let index = inboundShipments.firstIndex(where: { $0.id == shipment.id }) { inboundShipments[index].monthsRemaining = 1 }
                notes.append("\(stores[storeIndex].name)の入庫が展示枠不足で延期されました")
                continue
            }
            addInventory(
                category: shipment.category,
                modelID: shipment.modelID,
                origin: shipment.source == .corporateLot ? .domestic : nil,
                count: shipment.count,
                unitCost: shipment.unitCost,
                quality: shipment.quality,
                modelYear: shipment.modelYear,
                mileage: shipment.mileage,
                condition: shipment.condition,
                fault: shipment.fault,
                faultRevealed: shipment.faultRevealed,
                acquiredTurn: shipment.acquiredTurn,
                dispositionPlan: shipment.dispositionPlan,
                to: storeIndex
            )
            if shipment.source != .corporateLot {
                stores[storeIndex].expertise.add(category: shipment.category, purpose: stores[storeIndex].marketPolicy.targetPurpose, source: shipment.source, points: 1)
                companyExpertise.add(category: shipment.category, purpose: stores[storeIndex].marketPolicy.targetPurpose, source: shipment.source, points: 1)
            }
            inboundShipments.removeAll { $0.id == shipment.id }
            let text = "\(shipment.source.name)の\(shipment.vehicleName)\(shipment.count)台が\(stores[storeIndex].name)へ到着"
            notes.append(text)
            recordCityEvent(CityEvent(turn: turn + 1, kind: .auction, title: "車両が入庫", detail: text, plotID: stores[storeIndex].plotID))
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

    /// 店長が、任された仕事を週の工数の範囲で片づける。残った工数は接客に回る。
    private func runStoreManager(for storeIndex: Int, notes: inout [String]) {
        guard let manager = stores[storeIndex].manager else { return }
        let storeID = stores[storeIndex].id
        let mandate = stores[storeIndex].managerMandate
        let week = turn + 1
        var effort = manager.weeklyWorkCapacity - ManagerDuty.routineEffort
        var finished: [ManagerActivity] = []
        func finish(_ duty: ManagerDuty, _ detail: String) {
            effort -= duty.effort
            finished.append(ManagerActivity(turn: week, duty: duty, detail: detail))
        }

        if mandate.fillsVacancies, let role = stores[storeIndex].vacancies.first, effort >= ManagerDuty.hire.effort {
            if let newcomer = recruit(for: role, storeID: storeID),
               hireEmployee(newcomer.id, for: storeID),
               assignEmployee(newcomer.id, at: storeID, to: role) {
                finish(.hire, "\(role.name)担当に\(newcomer.name)を採用（月給\(newcomer.monthlySalary.currency)）")
            } else {
                notes.append("\(stores[storeIndex].name) 店長：\(role.name)担当の欠員は、条件に合う候補者がいないため来週も募集します")
            }
        }
        if mandate.sharesStock {
            // 自店の品ぞろえを崩さず、移動先の仕入れも妨げないよう展示枠を2台分残す。長期在庫は出品に回す。
            for _ in 0..<2 where effort >= ManagerDuty.shareStock.effort {
                guard stores[storeIndex].inventoryCount > ManagerMandate.minimumSharedStock,
                      let idea = stockTransferIdeas(from: storeID, spareSlots: 3)
                    .first(where: { inventoryAgeWeeks(for: $0.unit) < mandate.agedStockWeeks }),
                      let destination = stores.first(where: { $0.id == idea.destinationID }),
                      transferInventory(inventoryID: idea.unit.id, from: storeID, to: destination.id) else { break }
                finish(.shareStock, "\(idea.unit.vehicleName)を\(destination.name)へ移動")
            }
        }
        if mandate.clearsAgedStock {
            let monthStart = week - (weekOfMonth - 1)
            var remaining = mandate.monthlyClearanceLimit
                - stores[storeIndex].managerActivities.filter { $0.duty == .clearStock && $0.turn >= monthStart }.count
            while remaining > 0, effort >= ManagerDuty.clearStock.effort,
                  let unit = stores[storeIndex].inventory
                    .filter({
                        $0.count > 0 && !$0.isInWorkshop && !$0.isReserved && !$0.isProtectedFromAutomaticSales
                            && inventoryAgeWeeks(for: $0) >= mandate.agedStockWeeks
                            && consignmentQuote(for: $0, store: stores[storeIndex]).proceeds > 0
                    })
                    .min(by: { $0.acquiredTurn < $1.acquiredTurn }),
                  consignInventory(storeID: storeID, inventoryID: unit.id) {
                remaining -= 1
                finish(.clearStock, "\(unit.vehicleName)（保有\(inventoryAgeWeeks(for: unit))週）をAAへ出品")
            }
        }

        updateEmployeePerformance(employeeID: manager.id, storeIndex: storeIndex) {
            $0.workEffortUsed = manager.weeklyWorkCapacity - effort
            $0.dutiesCompleted = finished.count
        }
        awardEmployeeExperience(
            employeeID: manager.id, storeIndex: storeIndex, focus: .management,
            successful: stores[storeIndex].lastProfit > 0
        )
        guard !finished.isEmpty else { return }
        stores[storeIndex].managerActivities = Array((finished + stores[storeIndex].managerActivities).prefix(40))
        notes.append("\(stores[storeIndex].name) 店長 \(manager.name)：\(finished.map(\.detail).joined(separator: "、"))")
    }

    /// 欠員に充てる候補。その担当の能力が60以上で、給与3か月分の現金がある場合だけ採る。
    private func recruit(for role: EmployeeAssignment, storeID: UUID) -> StoreEmployee? {
        employeeCandidates(for: storeID).map { candidate in
            var placed = candidate
            placed.assignment = role
            return placed
        }
        .filter { $0.assignedSkill >= 60 && cash >= $0.monthlySalary * 3 }
        .max { ($0.assignedSkill, -$0.monthlySalary) < ($1.assignedSkill, -$1.monthlySalary) }
    }

    private func resolveAutomaticSales(for storeIndex: Int) -> AutomaticSaleResult {
        guard stores.indices.contains(storeIndex), stores[storeIndex].salesControlMode == .employee else { return AutomaticSaleResult() }
        let storeID = stores[storeIndex].id
        let handlers = stores[storeIndex].employees
            .filter { $0.assignment == .sales }
            .sorted { $0.salesComposite > $1.salesComposite }
            + stores[storeIndex].employees.filter { $0.assignment == .manager }
        guard !handlers.isEmpty else { return AutomaticSaleResult() }
        var result = AutomaticSaleResult()
        let strategy: SaleNegotiationStrategy = .holdPrice
        var skipped: Set<UUID> = []
        var prices: [UUID: Int] = [:]
        for handler in handlers {
            var remainingEffort = handler.remainingWorkEffort
            let leads = buyerLeads.filter { $0.storeID == storeID && !skipped.contains($0.id) }
            for lead in leads {
                guard remainingEffort > 0 else { break }
                guard let batchIndex = automaticProposal(
                    for: lead, storeIndex: storeIndex, salesperson: handler,
                    maximumWorkEffort: remainingEffort, prices: &prices
                ), let preview = saleNegotiationPreview(
                    storeID: storeID, buyerLeadID: lead.id,
                    inventoryID: stores[storeIndex].inventory[batchIndex].id,
                    strategy: strategy, salesperson: handler
                ) else { continue }
                let category = stores[storeIndex].inventory[batchIndex].category
                let tradePreview = tradeInSalePreview(lead: lead, sale: preview)
                let canFundTradeIn = cash + min(0, result.cashCollected) - procurementOperatingReserve >= (tradePreview?.requiredDealerCash ?? 0)
                let acceptTradeIn = tradePreview.map {
                    $0.expectedTradeInGrossProfit >= 0 && canFundTradeIn
                        && stores[storeIndex].inventoryCount + incomingCount(for: storeID) <= stores[storeIndex].type.capacity
                } ?? false
                let closeChance = acceptTradeIn ? (tradePreview?.closeChance ?? preview.closeChance) : preview.closeChance
                let realizedPrice = preview.price
                let payment = acceptTradeIn ? (tradePreview?.customerCashSettlement ?? realizedPrice) : realizedPrice
                guard closeChance > 0 else {
                    skipped.insert(lead.id)
                    if payment > lead.budget { result.overBudgetLosses += 1 }
                    else { result.vehicleMismatchLosses += 1 }
                    continue
                }
                let workEffort = salesWorkEffort(for: category, includesTradeIn: acceptTradeIn)
                guard remainingEffort >= workEffort else { continue }
                remainingEffort -= workEffort
                result.attempts += 1
                let employeeSeed = handler.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
                let seed = turn * 257 + stores[storeIndex].plotID * 47 + categoryIndex(category) * 31 + result.attempts * 17 + employeeSeed
                buyerLeads.removeAll { $0.id == lead.id }
                let succeeded = marketRoll(seed: seed) < closeChance
                updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                    $0.handled += 1
                    $0.workEffortUsed += workEffort
                }
                awardEmployeeExperience(employeeID: handler.id, storeIndex: storeIndex, focus: .sales, successful: succeeded)
                let proposedVehicle = stores[storeIndex].inventory[batchIndex]
                let reviewService = (succeeded ? 68 : 48)
                    + Int((handler.salesComposite * 0.22).rounded())
                    + Int((strategy.discountRate * 100).rounded())
                recordBuyerReview(
                    lead: lead,
                    batch: proposedVehicle,
                    offerPrice: realizedPrice,
                    succeeded: succeeded,
                    serviceScore: reviewService
                )
                guard succeeded else {
                    if payment > lead.budget { result.overBudgetLosses += 1 }
                    else if preview.vehicleConcern != nil { result.vehicleMismatchLosses += 1 }
                    if !competitorFulfillsBuyerLead(lead) {
                        registerSegmentUnmet(segmentKey(for: lead))
                    }
                    continue
                }

                let soldVehicle = stores[storeIndex].inventory[batchIndex]
                let unitCost = soldVehicle.averageCost
                stores[storeIndex].inventory[batchIndex].count -= 1
                if stores[storeIndex].inventory[batchIndex].count == 0 {
                    stores[storeIndex].inventory.remove(at: batchIndex)
                }
                if acceptTradeIn, let tradeIn = lead.tradeInVehicle, let tradePreview {
                    stores[storeIndex].inventory.append(InventoryBatch(
                        modelID: tradeIn.modelID,
                        category: tradeIn.category,
                        count: 1,
                        averageCost: tradeIn.appraisedValue,
                        quality: tradeIn.quality,
                        modelYear: tradeIn.modelYear,
                        mileage: tradeIn.mileage,
                        acquiredTurn: turn,
                        condition: tradeIn.condition,
                        fault: tradeIn.repairCost > 0 ? .minor : .none,
                        faultRevealed: hasServiceTechnician(storeID: storeID)
                    ))
                    result.cashCollected += tradePreview.cashImpact
                    result.tradeIns += 1
                } else {
                    result.cashCollected += realizedPrice
                }
                let grossProfit = realizedPrice - unitCost
                let commission = max(0, grossProfit) * handler.commissionRate / 100
                result.sales += 1
                result.revenue += realizedPrice
                result.costOfSales += unitCost
                result.commission += commission
                recordVehicleSale(
                    storeID: storeID,
                    batch: soldVehicle,
                    count: 1,
                    channel: "営業担当販売",
                    unitPrice: realizedPrice,
                    totalCashImpact: acceptTradeIn ? (tradePreview?.cashImpact ?? realizedPrice) : realizedPrice
                )
                simulationTransactionHandler?(SimulationVehicleTransaction(
                    turn: turn,
                    kind: .sold,
                    storeID: storeID,
                    source: nil,
                    category: category,
                    count: 1,
                    revenue: realizedPrice,
                    cost: unitCost
                ))
                if acceptTradeIn, let tradeIn = lead.tradeInVehicle, tradePreview != nil {
                    recordVehicleAcquisition(
                        storeID: storeID, source: .tradeIn, modelID: tradeIn.modelID,
                        category: tradeIn.category, count: 1,
                        unitCost: tradeIn.appraisedValue,
                        cashImpact: 0, modelYear: tradeIn.modelYear, mileage: tradeIn.mileage,
                        quality: tradeIn.quality, arrivalTurn: nil, dispositionPlan: .retail
                    )
                    simulationTransactionHandler?(SimulationVehicleTransaction(
                        turn: turn,
                        kind: .acquired,
                        storeID: storeID,
                        source: .tradeIn,
                        category: tradeIn.category,
                        count: 1,
                        revenue: 0,
                        cost: tradeIn.appraisedValue
                    ))
                }
                updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                    $0.successes += 1
                    $0.grossProfit += grossProfit
                    $0.commission += commission
                }
                stores[storeIndex].customers.append(serviceCustomer(buying: soldVehicle, seed: seed + 389))
                stores[storeIndex].expertise.add(category: category, purpose: lead.purpose, points: 1)
                stores[storeIndex].lifetimeProductSales[marketProductKind(for: soldVehicle), default: 0] += 1
                companyExpertise.add(category: category, purpose: lead.purpose, points: 1)
                registerPlayerSegmentSale(
                    storeID: lead.storeID,
                    segmentKey(for: lead),
                    revenue: realizedPrice,
                    cost: unitCost
                )
                scheduleCustomerClaimIfNeeded(
                    for: soldVehicle,
                    customerID: lead.id,
                    storeID: storeID,
                    salePrice: realizedPrice,
                    seed: seed + 409
                )
            }
        }
        return result
    }

    private func updateEmployeePerformance(employeeID: UUID, storeIndex: Int, update: (inout EmployeeWeeklyPerformance) -> Void) {
        guard stores.indices.contains(storeIndex),
              let employeeIndex = stores[storeIndex].employees.firstIndex(where: { $0.id == employeeID }) else { return }
        update(&stores[storeIndex].employees[employeeIndex].currentWeekPerformance)
    }

    private func awardEmployeeExperience(employeeID: UUID, storeIndex: Int, focus: EmployeeTrainingFocus, successful: Bool) {
        guard stores.indices.contains(storeIndex),
              let employeeIndex = stores[storeIndex].employees.firstIndex(where: { $0.id == employeeID }) else { return }
        var employee = stores[storeIndex].employees[employeeIndex]
        let oldOverall = employee.overallSkill
        let gained = successful ? 4 : 2
        func advanced(_ skill: Int, _ experience: Int) -> (skill: Int, experience: Int) {
            let total = experience + gained
            guard skill < 99, total >= 12 else { return (skill, skill >= 99 ? min(12, total) : total) }
            return (skill + 1, total - 12)
        }
        switch focus {
        case .sales:
            (employee.salesSkill, employee.salesExperience) = advanced(employee.salesSkill, employee.salesExperience)
        case .procurement:
            (employee.procurementSkill, employee.procurementExperience) = advanced(employee.procurementSkill, employee.procurementExperience)
        case .research:
            (employee.researchSkill, employee.researchExperience) = advanced(employee.researchSkill, employee.researchExperience)
        case .service:
            (employee.serviceSkill, employee.serviceExperience) = advanced(employee.serviceSkill, employee.serviceExperience)
        case .management:
            (employee.managementSkill, employee.managementExperience) = advanced(employee.managementSkill, employee.managementExperience)
        }
        let newOverall = employee.overallSkill
        if newOverall / 5 > oldOverall / 5 {
            employee.monthlySalary += 1
        }
        stores[storeIndex].employees[employeeIndex] = employee
    }

    private func serviceCustomer(buying batch: InventoryBatch, seed: Int) -> ServiceCustomer {
        let remaining = ServiceCustomer.remainingInspection
        return ServiceCustomer(
            modelID: batch.modelID, category: batch.category, modelYear: batch.modelYear, mileage: batch.mileage,
            quality: batch.quality, soldTurn: turn,
            inspectionTurn: turn + remaining.lowerBound + Int(marketRoll(seed: seed) * Double(remaining.count))
        )
    }

    /// 部品も工賃も高い車。
    private func isPremiumVehicle(_ modelID: String) -> Bool {
        guard let model = VehicleCatalog.entry(id: modelID) else { return false }
        return model.origin == .imported || model.isRareClassic
    }

    func setCarePlan(_ plan: CustomerCarePlan, at storeID: UUID) {
        guard let index = stores.firstIndex(where: { $0.id == storeID }) else { return }
        stores[index].carePlan = plan
        save()
    }

    private func scheduleCustomerClaimIfNeeded(for batch: InventoryBatch, customerID: UUID, storeID: UUID, salePrice: Int, seed: Int) {
        guard let issue = batch.vehicleIssue, issue.status == .hidden else { return }
        let compensation = max(30, Int(Double(salePrice) * issue.kind.compensationRate))
        pendingCustomerClaims.append(PendingCustomerClaim(
            id: UUID(),
            customerID: customerID,
            storeID: storeID,
            vehicleName: batch.vehicleName,
            issue: issue.kind,
            salePrice: salePrice,
            compensationCost: compensation,
            dueTurn: turn + 1 + abs(seed % 3)
        ))
    }

    private func automaticProposal(
        for lead: BuyerLead, storeIndex: Int, salesperson: StoreEmployee, maximumWorkEffort: Int,
        prices: inout [UUID: Int]
    ) -> Int? {
        let store = stores[storeIndex]
        guard let district = plot(id: store.plotID)?.district else { return nil }
        var best: (index: Int, score: Double)?
        for (index, batch) in store.inventory.enumerated() {
            guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved,
                  !batch.isProtectedFromAutomaticSales,
                  salesWorkEffort(for: batch.category) <= maximumWorkEffort else { continue }
            let price = prices[batch.id] ?? saleQuote(for: batch, store: store, district: district).price
            prices[batch.id] = price
            let campaign = store.inventorySaleCampaign?.tier.discountRate ?? 0
            let offer = Int(Double(price) * (1 - campaign) * productPurposeValueFactor(for: batch, purpose: lead.purpose))
            let acceptance = vehicleAcceptance(lead: lead, batch: batch).factor
            let budget = budgetAcceptance(payment: offer, lead: lead)
            let afterTrade = budgetAcceptance(payment: offer - (lead.tradeInVehicle?.appraisedValue ?? 0), lead: lead)
            let alternative = employeeAlternativeProposalAdjustment(salesperson, lead: lead, batch: batch)
            let skill = interpolatedEmployeeEffect(score: salesperson.salesComposite, low: 0.20, high: 0.90)
            let margin = Double(offer - batch.averageCost) / Double(max(1, offer))
            let returnFactor = 1 + skill * min(0.35, max(-0.75, margin))
            let score = acceptance * (budget * 0.6 + afterTrade * 0.4)
                * (0.8 + batch.quality * 0.2 + alternative) * returnFactor
            if score > (best?.score ?? -.infinity) { best = (index, score) }
        }
        return best?.index
    }

    private enum AutomaticProcurementCandidateKind {
        case storePurchase(caseID: UUID, offerPercent: Int)
        case auction(listingID: UUID, maxPrice: Int)
        case networkAuction(listingID: UUID, maxPrice: Int)
    }

    private struct AutomaticProcurementCandidate {
        let kind: AutomaticProcurementCandidateKind
        let source: ProcurementSource
        let category: VehicleCategory
        let vehicleName: String
        let acquisitionCost: Int
        let predictedUnitGrossProfit: Int
        let successProbability: Double
        let stockWeight: Double

        var expectedGrossProfit: Double {
            Double(predictedUnitGrossProfit) * successProbability * stockWeight
        }

        var workEffort: Int { category.transactionWorkEffort }
    }

    private func recordProcurementActivity(
        instructionID: UUID,
        source: ProcurementSource?,
        acquiredCount: Int = 0,
        spent: Int = 0,
        reserved: Int = 0,
        result: String? = nil
    ) {
        let key = ProcurementActivityKey(instructionID: instructionID, source: source)
        var activity = procurementWeekActivities[key] ?? ProcurementWeekActivity()
        activity.acquiredCount += acquiredCount
        activity.spent += spent
        activity.reserved += reserved
        if let result, !activity.results.contains(result) {
            activity.results.append(result)
        }
        procurementWeekActivities[key] = activity
    }

    private func procurementReportLines() -> [ProcurementReportLine] {
        procurementWeekActivities.compactMap { key, activity in
            guard let instruction = procurementInstructions.first(where: { $0.id == key.instructionID }) else {
                return nil
            }
            return ProcurementReportLine(
                instructionID: instruction.id,
                storeID: instruction.storeID,
                instructionName: instruction.targetName,
                source: key.source,
                acquiredCount: activity.acquiredCount,
                spent: activity.spent,
                reserved: activity.reserved,
                result: activity.results.isEmpty ? "処理済み" : activity.results.joined(separator: "、")
            )
        }
        .sorted { lhs, rhs in
            let leftPriority = procurementInstructions.first(where: { $0.id == lhs.instructionID })?.priority ?? .max
            let rightPriority = procurementInstructions.first(where: { $0.id == rhs.instructionID })?.priority ?? .max
            if leftPriority != rightPriority { return leftPriority < rightPriority }
            return (lhs.source?.name ?? "") < (rhs.source?.name ?? "")
        }
    }

    private func beginProcurementWeek() {
        for index in procurementInstructions.indices {
            procurementInstructions[index].spentBudget = 0
        }
        for index in stores.indices {
            stores[index].storePurchasePolicy.spentBudget = 0
        }
    }

    func procurementDiscoveryRate(for handler: StoreEmployee) -> Double {
        interpolatedEmployeeEffect(score: handler.procurementComposite, low: 0.22, high: 0.82)
    }

    // 仕入担当は売れ値の読みの不確かさを買値から差し引く。機関査定は整備担当の領域。
    func procurementReserveRate(for handler: StoreEmployee) -> Double {
        interpolatedEmployeeEffect(score: handler.procurementComposite, low: 0.07, high: 0.01)
    }

    private func estimatedSourcingRepairCost(
        category: VehicleCategory,
        fault: MechanicalFaultSeverity,
        condition: VehicleConditionProfile,
        storeID: UUID?
    ) -> Int {
        restorationQuote(
            category: category,
            fault: fault,
            condition: condition,
            storeID: storeID
        ).finalCost
    }

    func restorationQuote(
        category: VehicleCategory,
        fault: MechanicalFaultSeverity,
        condition: VehicleConditionProfile,
        storeID: UUID?
    ) -> VehicleRestorationQuote {
        let target = condition.restoredForRetail
        let exteriorDeficit = max(0, VehicleConditionProfile.retailTarget - condition.exterior)
        let interiorDeficit = max(0, VehicleConditionProfile.retailTarget - condition.interior)
        let mechanicalDeficit = max(0, VehicleConditionProfile.retailTarget - condition.mechanical)
        let weightedDeficit = exteriorDeficit + interiorDeficit + mechanicalDeficit * 2
        let conditionCost = weightedDeficit == 0
            ? 0
            : max(6, Int(ceil(Double(category.purchaseCost * weightedDeficit) / 300.0)))
        let faultCost = fault == .none
            ? 0
            : max(24, category.purchaseCost * max(2, fault.requiredWork) / 15)
        let baseCost = conditionCost + faultCost
        guard baseCost > 0 else {
            return VehicleRestorationQuote(
                currentCondition: condition,
                targetCondition: target,
                fault: fault,
                baseCost: 0,
                finalCost: 0
            )
        }
        let outsourceBaseline = Int(
            (Double(baseCost) * OutsourcePartnerKind.generalRepair.costMultiplier).rounded()
        )
        guard let storeID,
              let store = stores.first(where: { $0.id == storeID }),
              hasServiceTechnician(storeID: storeID),
              store.serviceBays > store.inventory.filter({
                  $0.workshopProject?.outsourced == false
                      && $0.workshopProject?.kind.usesCustomizationBay == false
              }).count else {
            return VehicleRestorationQuote(
                currentCondition: condition,
                targetCondition: target,
                fault: fault,
                baseCost: baseCost,
                finalCost: max(1, outsourceBaseline)
            )
        }
        let finalRate = max(
            30,
            100 - employeeServiceCostDiscount(for: storeID) - 30
        )
        return VehicleRestorationQuote(
            currentCondition: condition,
            targetCondition: target,
            fault: fault,
            baseCost: baseCost,
            finalCost: max(1, Int((Double(outsourceBaseline) * Double(finalRate) / 100).rounded()))
        )
    }

    private func predictedSourcingRetail(
        storeID: UUID,
        modelID: String,
        category: VehicleCategory,
        modelYear: Int,
        mileage: Int,
        condition: VehicleConditionProfile
    ) -> Int {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return 0 }
        // 最低粗利は「仕入れ後にそのまま店頭へ出した場合」の価格を基準にする。
        // 修理後の状態や誤差を含む市場予測を使うと、高額車ほど上振れ額が大きくなり、
        // 実際の店頭価格を超える入札上限を許してしまう。
        let targetCondition = condition.restoredForRetail
        let retail = vehicleRetailValue(
            modelID: modelID,
            category: category,
            modelYear: modelYear,
            mileage: mileage,
            quality: targetCondition.quality,
            in: plot.district
        )
        return max(
            25,
            Int(
                Double(retail)
                    * min(1, store.priceIndex)
                    * competitivePriceFactor(in: plot.district)
            )
        )
    }

    // 会場・ネットの入札は落札前でも上限額を確保する。入庫待ちの車はすでに決済済み。
    var procurementOperatingReserve: Int {
        let monthlyOverhead = stores.filter(\.isOperational).reduce(0) { subtotal, store in
            let rent = store.leaseContracts.reduce(0) { $0 + $1.monthlyRent }
            let fixed = Double(store.overheadMonthlyCost)
                * economicCostMultipliers.storeOverhead
            return subtotal + Int(fixed.rounded(.up)) + rent + store.advertising + monthlyPersonnelCost(for: store)
        }
        return (monthlyOverhead + weeklyInterestExpense * 4) * 3 / 2
    }

    var automaticProcurementFunds: Int {
        let venue = bidReservations.reduce(0) { $0 + $1.committedCost }
        let online = networkAuctionBidReservations.reduce(0) { $0 + $1.committedCost }
        let corporate = corporateOpportunities.reduce(0) { subtotal, bid in
            guard !bid.resolved, bid.kind == .fleetDisposal, bid.playerStoreID != nil,
                  let price = bid.playerUnitPrice else { return subtotal }
            return subtotal + price * bid.count
        }
        return max(0, cash - procurementOperatingReserve - venue - online - corporate)
    }

    private struct BuyingPlan {
        var stock: [VehicleCategory: Int] = [:]
        var aging: Set<VehicleCategory> = []
        var budgets: [VehicleCategory: [Int]] = [:]
        let skill: Double
        let funds: Int

        func weight(category: VehicleCategory, retail: Int, cost: Int, units: Int = 1) -> Double {
            let held = stock[category, default: 0]
            let offers = budgets[category, default: []]
            let prospects = offers.filter { $0 * 110 / 100 >= retail }.count
            let target = 2 + min(2, prospects)
            if held + units > target || (aging.contains(category) && held >= max(1, prospects)) { return 0 }
            // 高額車の額面粗利だけでなく、資金効率と見込み客の数を重視する。
            let turnover = 1 + Double(min(2, prospects)) * 0.55 - Double(held) * 0.18
            let affordable = min(1, 280 / Double(max(1, cost)))
            let fit = max(0.1, turnover) * affordable * (prospects == 0 ? 0.68 : 1)
            return (1 - skill) * 0.4 + skill * fit
        }
    }

    private func buyingPlan(for store: Store, handler: StoreEmployee) -> BuyingPlan {
        var plan = BuyingPlan(
            skill: interpolatedEmployeeEffect(score: handler.procurementComposite, low: 0.30, high: 0.95),
            funds: automaticProcurementFunds
        )
        for unit in store.inventory {
            plan.stock[unit.category, default: 0] += unit.count
            if inventoryAgeWeeks(for: unit) >= 12 { plan.aging.insert(unit.category) }
        }
        for shipment in inboundShipments where shipment.storeID == store.id {
            plan.stock[shipment.category, default: 0] += shipment.count
        }
        for bid in bidReservations where bid.storeID == store.id {
            if let listing = auctionListings.first(where: { $0.id == bid.listingID }) {
                plan.stock[listing.category, default: 0] += 1
            }
        }
        for bid in networkAuctionBidReservations where bid.storeID == store.id {
            if let listing = networkAuctionListings.first(where: { $0.id == bid.listingID }) {
                plan.stock[listing.category, default: 0] += 1
            }
        }
        for lead in buyerLeads where lead.storeID == store.id {
            if let category = lead.desiredCategory {
                plan.budgets[category, default: []].append(lead.budget)
            }
        }
        return plan
    }

    // Scoped to one handler's uninterrupted procurement pass. Settlement
    // and changes to rivals happen after the pass. Budgets stay live.
    private struct ProcurementEstimates {
        var venue: [UUID: BidEstimate] = [:]
        var online: [UUID: BidEstimate] = [:]
    }

    private func automaticProcurementCandidate(
        for instruction: ProcurementInstruction,
        estimates: inout ProcurementEstimates,
        plan: BuyingPlan,
        handler: StoreEmployee,
        storeIndex: Int,
        maximumWorkEffort: Int = .max
    ) -> AutomaticProcurementCandidate? {
        let store = stores[storeIndex]
        let storeID = store.id
        guard instruction.remainingBudget > 0 else { return nil }
        let freeCapacity = store.type.capacity
            - store.inventoryCount
            - incomingCount(for: storeID)
            - bidReservations.filter { $0.storeID == storeID }.count
            - networkAuctionBidReservations.filter { $0.storeID == storeID }.count
        guard freeCapacity > 0 else { return nil }
        let visibility = procurementDiscoveryRate(for: handler)
        let reserveRate = procurementReserveRate(for: handler)
        let bidPercentile = interpolatedEmployeeEffect(score: handler.procurementComposite, low: 0.45, high: 0.80)
        let competitionSamples = handler.procurementComposite >= 85
            ? 12
            : handler.procurementComposite >= 60 ? 8 : 4
        var candidates: [AutomaticProcurementCandidate] = []
        let spendingLimit = min(instruction.remainingBudget, plan.funds)
        guard spendingLimit > 0 else { return nil }
        let venueBids = Set(bidReservations.map(\.listingID))
        let onlineBids = Set(networkAuctionBidReservations.map(\.listingID))

        // 予算いっぱいに入札せず、担当者が読んだ競合の応札水準まで追う。
        func bidLimit(retail: Int, fixed: Int, repair: Int) -> Int {
            let cautiousRetail = Int((Double(retail) * (1 - reserveRate)).rounded(.down))
            return min(spendingLimit, cautiousRetail - repair - instruction.minimumGrossProfit) - fixed
        }

        func bidPrice(limit: Int, estimate: BidEstimate) -> Int {
            let thresholds = estimate.thresholds.sorted()
            let index = Int(Double(thresholds.count - 1) * bidPercentile)
            return min(limit, thresholds[index] + 1)
        }

        for listing in auctionListings where !venueBids.contains(listing.id) {
            guard instruction.matches(category: listing.category, modelID: listing.modelID),
                  transactionWorkEffort(for: listing.category) <= maximumWorkEffort else { continue }
            let seed = listing.modelYear * 19 + listing.mileage / 500 + categoryIndex(listing.category) * 43
            guard marketRoll(seed: seed + store.plotID * 113 + turn * 307) < visibility else { continue }
            let fixed = listing.lane.fee + listing.lane.shippingCost
            let predictedRetail = predictedSourcingRetail(
                storeID: storeID,
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                condition: listing.condition
            )
            let repair = estimatedSourcingRepairCost(
                category: listing.category,
                fault: listing.fault,
                condition: listing.condition,
                storeID: storeID
            )
            let limit = bidLimit(retail: predictedRetail, fixed: fixed, repair: repair)
            guard limit >= listing.reservePrice else { continue }
            let weight = plan.weight(category: listing.category, retail: predictedRetail, cost: listing.reservePrice + fixed)
            guard weight > 0 else { continue }
            let estimate = estimates.venue[listing.id]
                ?? auctionBidEstimate(for: listing, sampleCount: competitionSamples)
            estimates.venue[listing.id] = estimate
            let maxPrice = bidPrice(limit: limit, estimate: estimate)
            let committed = maxPrice + fixed
            let successProbability = estimate.chance(at: maxPrice)
            guard successProbability >= 0.15 else { continue }
            candidates.append(AutomaticProcurementCandidate(
                kind: .auction(listingID: listing.id, maxPrice: maxPrice),
                source: .auction,
                category: listing.category,
                vehicleName: listing.vehicleName,
                acquisitionCost: committed,
                predictedUnitGrossProfit: predictedRetail - committed - repair,
                successProbability: successProbability,
                stockWeight: weight
            ))
        }

        for listing in networkAuctionListings where !onlineBids.contains(listing.id) {
            guard instruction.matches(category: listing.category, modelID: listing.modelID),
                  transactionWorkEffort(for: listing.category) <= maximumWorkEffort else { continue }
            let seed = listing.modelYear * 17 + listing.mileage / 500 + categoryIndex(listing.category) * 61
            guard marketRoll(seed: seed + store.plotID * 127 + turn * 313) < visibility else { continue }
            let assessment = networkAuctionAssessment(for: listing, storeID: storeID)
            let assessedCondition = assessment.condition.estimatedProfile
            let fixed = listing.fee + listing.shippingCost
            let predictedRetail = predictedSourcingRetail(
                storeID: storeID,
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                condition: assessedCondition
            )
            let repair = assessment.repairCostRange.upperBound
            let limit = bidLimit(retail: predictedRetail, fixed: fixed, repair: repair)
            guard limit >= listing.reservePrice else { continue }
            let weight = plan.weight(category: listing.category, retail: predictedRetail, cost: listing.reservePrice + fixed)
            guard weight > 0 else { continue }
            let estimate = estimates.online[listing.id]
                ?? networkAuctionBidEstimate(for: listing, sampleCount: competitionSamples)
            estimates.online[listing.id] = estimate
            let maxPrice = bidPrice(limit: limit, estimate: estimate)
            let committed = maxPrice + fixed
            let successProbability = estimate.chance(at: maxPrice)
            guard successProbability >= 0.15 else { continue }
            candidates.append(AutomaticProcurementCandidate(
                kind: .networkAuction(listingID: listing.id, maxPrice: maxPrice),
                source: .networkAuction,
                category: listing.category,
                vehicleName: listing.vehicleName,
                acquisitionCost: committed,
                predictedUnitGrossProfit: predictedRetail - committed - repair,
                successProbability: successProbability,
                stockWeight: weight
            ))
        }

        return candidates.max {
            if $0.expectedGrossProfit != $1.expectedGrossProfit {
                return $0.expectedGrossProfit < $1.expectedGrossProfit
            }
            return $0.acquisitionCost > $1.acquisitionCost
        }
    }

    private func automaticStorePurchaseCandidate(
        plan: BuyingPlan,
        handler: StoreEmployee,
        storeIndex: Int,
        maximumWorkEffort: Int = .max
    ) -> AutomaticProcurementCandidate? {
        let store = stores[storeIndex]
        let policy = store.storePurchasePolicy
        guard policy.remainingBudget > 0 else { return nil }
        let freeCapacity = store.type.capacity - store.inventoryCount - incomingCount(for: store.id)
            - bidReservations.filter { $0.storeID == store.id }.count
            - networkAuctionBidReservations.filter { $0.storeID == store.id }.count
        let availableCash = plan.funds
        guard freeCapacity > 0, availableCash > 0 else { return nil }
        let visibility = procurementDiscoveryRate(for: handler)
        let reserveRate = procurementReserveRate(for: handler)
        return purchaseCases.compactMap { item -> AutomaticProcurementCandidate? in
            guard item.storeID == store.id,
                  item.lotCount <= freeCapacity,
                  transactionWorkEffort(for: item.category) <= maximumWorkEffort,
                  policy.matches(category: item.category, modelID: item.modelID) else { return nil }
            let seed = turn * 263 + item.modelYear * 7 + item.mileage / 500 + store.plotID * 109
            guard marketRoll(seed: seed) < visibility else { return nil }
            let expected = purchaseExpectedGrossProfit(for: item) / max(1, item.lotCount)
            let reserve = Int((Double(purchaseExpectedSale(for: item)) * reserveRate).rounded())
            let decision = purchaseDecision(
                item: item, expectedAtAsking: expected - reserve, minimum: policy.minimumGrossProfit
            )
            guard let percent = decision.recommendedOfferPercent else { return nil }
            let preview = purchaseOffer(for: item, percent: percent, handler: handler)
            let cost = preview.price * item.lotCount
            guard cost <= min(policy.remainingBudget, availableCash) else { return nil }
            let weight = plan.weight(category: item.category, retail: purchaseExpectedSale(for: item),
                                     cost: cost, units: item.lotCount)
            guard weight > 0 else { return nil }
            return AutomaticProcurementCandidate(
                kind: .storePurchase(caseID: item.id, offerPercent: percent),
                source: .storePurchase,
                category: item.category,
                vehicleName: item.vehicleName,
                acquisitionCost: cost,
                predictedUnitGrossProfit: expected - reserve + item.askingPrice - preview.price,
                successProbability: preview.closeChance,
                stockWeight: weight
            )
        }.max { $0.expectedGrossProfit < $1.expectedGrossProfit }
    }

    @discardableResult
    private func executeAutomaticStorePurchase(
        _ candidate: AutomaticProcurementCandidate,
        handler: StoreEmployee,
        storeIndex: Int,
        notes: inout [String]
    ) -> Bool {
        guard case .storePurchase(let caseID, let offerPercent) = candidate.kind,
              let caseIndex = purchaseCases.firstIndex(where: { $0.id == caseID }) else { return false }
        let item = purchaseCases[caseIndex]
        let preview = purchaseOffer(for: item, percent: offerPercent, handler: handler)
        let total = preview.price * item.lotCount
        guard total <= stores[storeIndex].storePurchasePolicy.remainingBudget,
              cash >= total,
              stores[storeIndex].inventoryCount + incomingCount(for: item.storeID) + item.lotCount <= stores[storeIndex].type.capacity else { return false }
        let seed = turn * 263 + item.modelYear * 7 + item.mileage / 500 + preview.price * 29 + 907
        let succeeded = marketRoll(seed: seed) < preview.closeChance
        updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) { $0.handled += 1 }
        awardEmployeeExperience(employeeID: handler.id, storeIndex: storeIndex, focus: .procurement, successful: succeeded)
        recordSellerReview(
            item: item,
            offerPercent: offerPercent,
            succeeded: succeeded,
            serviceScore: (succeeded ? 68 : 50) + Int((handler.procurementComposite * 0.20).rounded())
        )
        if succeeded {
            let dispositionPlan = item.suggestedProjectKind
                .map { InventoryDispositionPlan.customization(kind: $0, grade: nil) } ?? .retail
            cash -= total
            stores[storeIndex].storePurchasePolicy.spentBudget += total
            stores[storeIndex].inventory.append(InventoryBatch(
                modelID: item.modelID,
                category: item.category,
                count: item.lotCount,
                averageCost: preview.price,
                quality: item.condition.quality,
                modelYear: item.modelYear,
                mileage: item.mileage,
                acquiredTurn: turn,
                vehicleIssue: item.hiddenIssue.map {
                    VehicleIssueRecord(kind: $0, status: item.issueRevealed ? .disclosed : .hidden)
                },
                condition: item.condition,
                fault: item.fault,
                faultRevealed: item.faultRevealed,
                dispositionPlan: dispositionPlan
            ))
            if let suggested = item.suggestedProjectKind,
               let inventoryID = stores[storeIndex].inventory.last?.id {
                _ = startWorkshopProject(
                    storeID: item.storeID,
                    inventoryID: inventoryID,
                    kind: suggested,
                    fulfillment: .automatic
                )
            }
            recordVehicleAcquisition(
                storeID: item.storeID, source: .storePurchase, modelID: item.modelID,
                category: item.category, count: item.lotCount, unitCost: preview.price,
                cashImpact: total, modelYear: item.modelYear, mileage: item.mileage,
                quality: item.condition.quality, arrivalTurn: nil,
                dispositionPlan: dispositionPlan
            )
            simulationTransactionHandler?(SimulationVehicleTransaction(
                turn: turn, kind: .acquired, storeID: item.storeID, source: .storePurchase,
                category: item.category, count: item.lotCount, revenue: 0, cost: total,
                purchaseOrigin: item.origin
            ))
            let purpose = stores[storeIndex].marketPolicy.targetPurpose
            stores[storeIndex].expertise.add(category: item.category, purpose: purpose, source: .storePurchase, points: 1)
            companyExpertise.add(category: item.category, purpose: purpose, source: .storePurchase, points: 1)
            updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                $0.successes += 1
                $0.grossProfit += candidate.predictedUnitGrossProfit * item.lotCount
            }
            notes.append("\(stores[storeIndex].name)店舗買取：\(item.vehicleName)\(item.lotCount)台を取得")
        } else {
            competitorAcquiresPurchaseCase(item)
        }
        purchaseCases.remove(at: caseIndex)
        return true
    }

    @discardableResult
    private func executeAutomaticProcurementCandidate(
        _ candidate: AutomaticProcurementCandidate,
        instructionID: UUID,
        handler: StoreEmployee,
        storeIndex: Int,
        notes: inout [String]
    ) -> Bool {
        guard let instructionIndex = procurementInstructions.firstIndex(where: { $0.id == instructionID }) else { return false }
        let storeID = stores[storeIndex].id
        switch candidate.kind {
        case .storePurchase:
            // 店頭案件は AA 指示の予算を使わず、店頭買取方針でのみ決済する。
            return false

        case .auction(let listingID, let maxPrice):
            guard let listing = auctionListings.first(where: { $0.id == listingID }) else { return false }
            let committed = maxPrice + listing.lane.fee + listing.lane.shippingCost
            guard committed <= procurementInstructions[instructionIndex].remainingBudget,
                  reserveBid(listingID: listingID, storeID: storeID, maxPrice: maxPrice, instructionID: instructionID, handlerEmployeeID: handler.id) else { return false }
            procurementInstructions[instructionIndex].reservedBudget += committed
            procurementInstructions[instructionIndex].lastResult = "AAで\(listing.vehicleName)へ上限\(maxPrice.currency)を入札"
            recordProcurementActivity(
                instructionID: instructionID,
                source: .auction,
                reserved: committed,
                result: "入札"
            )
            updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) { $0.handled += 1 }
            notes.append("\(stores[storeIndex].name)仕入指示：AAで\(listing.vehicleName)へ入札")
            return true

        case .networkAuction(let listingID, let maxPrice):
            guard let listing = networkAuctionListings.first(where: { $0.id == listingID }) else { return false }
            let committed = maxPrice + listing.fee + listing.shippingCost
            guard committed <= procurementInstructions[instructionIndex].remainingBudget,
                  reserveNetworkAuctionBid(listingID: listingID, storeID: storeID, maxPrice: maxPrice, instructionID: instructionID, handlerEmployeeID: handler.id) else { return false }
            procurementInstructions[instructionIndex].reservedBudget += committed
            procurementInstructions[instructionIndex].lastResult = "ネットで\(listing.vehicleName)へ上限\(maxPrice.currency)を入札"
            recordProcurementActivity(
                instructionID: instructionID,
                source: .networkAuction,
                reserved: committed,
                result: "入札"
            )
            updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) { $0.handled += 1 }
            notes.append("\(stores[storeIndex].name)仕入指示：社員専用ネットAAで\(listing.vehicleName)へ入札")
            return true
        }
    }

    private func resolveAutomaticProcurement(for storeIndex: Int, notes: inout [String]) {
        guard stores.indices.contains(storeIndex), stores[storeIndex].procurementControlMode == .employee else { return }
        let storeID = stores[storeIndex].id
        let handlers = stores[storeIndex].employees
            .filter { $0.assignment == .procurement }
            .sorted { $0.procurementComposite > $1.procurementComposite }
        let activeInstructions = procurementInstructions(for: storeID).filter {
            $0.status == .active && $0.remainingBudget > 0
        }
        let hasStorePurchaseBudget = stores[storeIndex].storePurchasePolicy.remainingBudget > 0
        guard hasStorePurchaseBudget || !activeInstructions.isEmpty else {
            notes.append("\(stores[storeIndex].name)自動仕入：店舗買取予算と有効なAA仕入れ指示がありません")
            return
        }
        guard !handlers.isEmpty else {
            notes.append("\(stores[storeIndex].name)自動仕入：仕入担当が未配置のため停止")
            return
        }

        let sellerCount = purchaseCases.lazy.filter { $0.storeID == storeID }.count
        var purchaseAttempts = 0
        var purchasedCases = 0
        var performedInstructionIDs: Set<UUID> = []
        for handler in handlers {
            var estimates = ProcurementEstimates()
            var remainingEffort = employeeWeeklyWorkCapacity(for: handler, assignment: .procurement)
            while remainingEffort > 0 {
                let plan = buyingPlan(for: stores[storeIndex], handler: handler)
                guard plan.funds > 0 else { break }
                if let storePurchase = automaticStorePurchaseCandidate(
                    plan: plan,
                    handler: handler,
                    storeIndex: storeIndex,
                    maximumWorkEffort: remainingEffort
                ) {
                    let spent = stores[storeIndex].storePurchasePolicy.spentBudget
                    if executeAutomaticStorePurchase(
                        storePurchase,
                        handler: handler,
                        storeIndex: storeIndex,
                        notes: &notes
                    ) {
                        purchaseAttempts += 1
                        if stores[storeIndex].storePurchasePolicy.spentBudget > spent { purchasedCases += 1 }
                        remainingEffort -= storePurchase.workEffort
                        updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                            $0.workEffortUsed += storePurchase.workEffort
                        }
                        continue
                    }
                }
                var selected: (ProcurementInstruction, AutomaticProcurementCandidate)?
                for instruction in procurementInstructions(for: storeID)
                    where instruction.status == .active && instruction.remainingBudget > 0 {
                    if let candidate = automaticProcurementCandidate(
                        for: instruction,
                        estimates: &estimates,
                        plan: plan,
                        handler: handler,
                        storeIndex: storeIndex,
                        maximumWorkEffort: remainingEffort
                    ) {
                        selected = (instruction, candidate)
                        break
                    }
                }
                guard let selected else { break }
                let workEffort = selected.1.workEffort
                guard remainingEffort >= workEffort else { break }
                let attempted = executeAutomaticProcurementCandidate(
                    selected.1,
                    instructionID: selected.0.id,
                    handler: handler,
                    storeIndex: storeIndex,
                    notes: &notes
                )
                if !attempted { break }
                remainingEffort -= workEffort
                updateEmployeePerformance(employeeID: handler.id, storeIndex: storeIndex) {
                    $0.workEffortUsed += workEffort
                }
                performedInstructionIDs.insert(selected.0.id)
            }
        }
        if sellerCount > 0 && hasStorePurchaseBudget {
            let unhandled = sellerCount - purchaseAttempts
            notes.append("\(stores[storeIndex].name)の店舗買取：社員が\(purchaseAttempts)件交渉し、\(purchasedCases)件成立。条件・予算・工数などで\(unhandled)件見送り")
        }
        let unmatched = activeInstructions.filter { instruction in
            !performedInstructionIDs.contains(instruction.id)
                && procurementInstructions.first(where: { $0.id == instruction.id })?.status == .active
        }
        let noFunds = automaticProcurementFunds < 30
        let reason = noFunds ? "運転資金を確保するため見送り" : "在庫・仕入条件に合う車なし"
        for instruction in unmatched {
            if let index = procurementInstructions.firstIndex(where: { $0.id == instruction.id }) {
                procurementInstructions[index].lastResult = reason
            }
            recordProcurementActivity(
                instructionID: instruction.id,
                source: nil,
                result: reason
            )
        }
        if !unmatched.isEmpty {
            notes.append("\(stores[storeIndex].name)仕入指示：今週は入札なし。\(reason)")
        }
    }

    private func resolveAutomaticService(for storeIndex: Int) {
        guard stores.indices.contains(storeIndex), stores[storeIndex].serviceControlMode == .employee else { return }
        let storeID = stores[storeIndex].id
        // 持ち込みは翌週には他店へ流れるので、在庫の改装より先に受ける。
        for order in customizationOrders(for: storeID).sorted(by: { $0.expectedGrossProfit > $1.expectedGrossProfit })
            where order.status == .pending && order.materialCost <= automaticProcurementFunds {
            acceptCustomizationOrder(order.id)
        }
        func projectKind(for batch: InventoryBatch) -> WorkshopProjectKind? {
            if let planned = batch.dispositionPlan.plannedProject { return planned }
            if batch.fault != .none { return .repair }
            let purpose = stores[storeIndex].marketPolicy.targetPurpose
            if purpose == .camper,
               batch.category == .minivan,
               batch.productState != .camper {
                return .camperConversion
            }
            if [.work, .corporate].contains(purpose),
               [.minivan, .pickup].contains(batch.category),
               batch.productState != .workCargo {
                return .workConversion
            }
            if purpose == .outdoor,
               [.suv, .pickup, .minivan].contains(batch.category),
               batch.productState != .outdoor {
                return .outdoorConversion
            }
            let threshold = stores[storeIndex].automaticServiceTargetQuality
            guard Int((batch.quality * 100).rounded()) < threshold else { return nil }
            return batch.productState == .stock ? .basicService : .refurbishment
        }
        let maximumStarts = max(1, stores[storeIndex].inventory.count)
        for _ in 0..<maximumStarts {
            let candidates = stores[storeIndex].inventory.filter { batch in
                batch.count > 0
                    && !batch.isInWorkshop
                    && !batch.isReserved
                    && !batch.automaticServiceSkipped
                    && projectKind(for: batch) != nil
            }.sorted { $0.quality < $1.quality }
            let viable = candidates.compactMap { batch -> (InventoryBatch, WorkshopProjectPreview)? in
                guard let kind = projectKind(for: batch) else { return nil }
                let productKind = MarketProductKind.resolve(
                    productState: kind.productState ?? batch.productState,
                    isRareClassic: batch.isRareClassic
                )
                let isGradeProject = productKind.supportsGrades
                    && ![WorkshopProjectKind.basicService, .repair].contains(kind)
                    && (kind != .refurbishment || batch.isRareClassic)
                let grades: [SpecialtyProductGrade?] = isGradeProject
                    ? (batch.dispositionPlan.plannedGrade.map { [Optional.some($0)] }
                        ?? SpecialtyProductGrade.allCases.map(Optional.some))
                    : [nil]
                let fulfillment: WorkFulfillmentMode = switch stores[storeIndex].workshopOverflowPolicy {
                case .wait, .skip: .inHouse
                case .profitableOutsource: .automatic
                case .alwaysOutsource: .outsourced
                }
                let previews = grades.compactMap { grade in
                    workshopProjectPreview(
                        storeID: storeID,
                        inventoryID: batch.id,
                        kind: kind,
                        grade: grade,
                        fulfillment: fulfillment
                    )
                }.filter { preview in
                    guard productKind.supportsGrades || preview.outsourced else { return true }
                    let totalCost = batch.averageCost + preview.cost
                    return preview.projectedSalePrice >= Int(Double(totalCost) * 1.05)
                }
                guard let preview = previews.max(by: {
                    ($0.projectedSalePrice - batch.averageCost - $0.cost)
                        < ($1.projectedSalePrice - batch.averageCost - $1.cost)
                }) else { return nil }
                return (batch, preview)
            }
            let selectedCandidate = viable.first
            guard let selected = selectedCandidate else {
                if stores[storeIndex].workshopOverflowPolicy == .skip,
                   let skipped = candidates.first,
                   let skippedIndex = stores[storeIndex].inventory.firstIndex(where: { $0.id == skipped.id }) {
                    stores[storeIndex].inventory[skippedIndex].automaticServiceSkipped = true
                    stores[storeIndex].inventory[skippedIndex].dispositionPlan = .retail
                    continue
                }
                break
            }
            guard startWorkshopProject(
                storeID: storeID,
                inventoryID: selected.0.id,
                kind: selected.1.kind,
                grade: selected.1.grade,
                fulfillment: selected.1.fulfillmentMode
            ) else { break }
        }
    }

    @discardableResult
    func enqueueResearchWork(
        storeID: UUID,
        kind: ResearchWorkKind,
        targetName: String? = nil,
        priority: Int = 0,
        repeats: Bool = false
    ) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              stores[storeIndex].employees.contains(where: { $0.assignment == .research }),
              !stores[storeIndex].researchWorkOrders.contains(where: {
                  $0.kind == kind && $0.targetName == targetName
              }) else { return false }
        stores[storeIndex].researchWorkOrders.append(ResearchWorkOrder(
            kind: kind,
            targetName: targetName,
            priority: priority,
            createdTurn: turn,
            repeats: repeats
        ))
        save()
        return true
    }

    func cancelResearchWork(storeID: UUID, orderID: UUID) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        stores[storeIndex].researchWorkOrders.removeAll { $0.id == orderID }
        save()
    }

    func resumeSkippedAutomaticService(storeID: UUID) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        for inventoryIndex in stores[storeIndex].inventory.indices {
            stores[storeIndex].inventory[inventoryIndex].automaticServiceSkipped = false
        }
        save()
    }

    func setResearchWorkPriority(storeID: UUID, orderID: UUID, priority: Int) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let orderIndex = stores[storeIndex].researchWorkOrders.firstIndex(where: { $0.id == orderID }) else { return }
        stores[storeIndex].researchWorkOrders[orderIndex].priority = min(100, max(-100, priority))
        save()
    }

    func currentResearchReport(
        storeID: UUID,
        kind: ResearchWorkKind,
        targetName: String? = nil
    ) -> ResearchReportRecord? {
        stores.first(where: { $0.id == storeID })?.researchReports
            .filter {
                $0.kind == kind && $0.targetName == targetName
                    && $0.completedTurn <= turn && $0.expiresTurn >= turn
            }
            .max { $0.completedTurn < $1.completedTurn }
    }

    func companyResearchReport(
        kind: ResearchWorkKind,
        targetName: String? = nil
    ) -> ResearchReportRecord? {
        stores.flatMap(\.researchReports)
            .filter {
                $0.kind == kind && $0.targetName == targetName
                    && $0.completedTurn <= turn && $0.expiresTurn >= turn
            }
            .max {
                $0.accuracyPercent == $1.accuracyPercent
                    ? $0.completedTurn < $1.completedTurn
                    : $0.accuracyPercent < $1.accuracyPercent
            }
    }

    func researchCapableStores() -> [Store] {
        stores.filter { $0.employees.contains(where: { $0.assignment == .research }) }
            .sorted {
                let lhsQueue = $0.researchWorkOrders.reduce(0) { $0 + $1.remainingEffort }
                let rhsQueue = $1.researchWorkOrders.reduce(0) { $0 + $1.remainingEffort }
                return lhsQueue == rhsQueue
                    ? marketResearchScore(for: $0.id) > marketResearchScore(for: $1.id)
                    : lhsQueue < rhsQueue
            }
    }

    private func researchSummary(
        kind: ResearchWorkKind,
        targetName: String?,
        storeID: UUID
    ) -> String {
        switch kind {
        case .storeAnalysis:
            guard let store = stores.first(where: { $0.id == storeID }) else { return "店舗データを取得できませんでした" }
            if store.inventoryCount > store.type.capacity * 7 / 10 { return "在庫使用率が70%を超え、在庫資金への感応度が高い状態" }
            if store.lastProfit < 0 { return "直近営業損益は赤字。粗利、広告費、固定費の寄与を分解" }
            return "在庫・粗利・来店対応は概ね均衡した状態"
        case .marketCauseAnalysis:
            return "燃料・景気・地域需要の変化が現在の相場へ与える影響を整理"
        case .competitorAnalysis:
            return "\(targetName ?? "指定競合")の在庫、仕入経路、価格方針を分析"
        case .eventForecast:
            let horizon = marketResearchScore(for: storeID) >= 70 ? 3 : 2
            if let event = scheduledEconomicEvents.first(where: {
                $0.signalStartTurn <= turn && $0.startTurn > turn && $0.startTurn <= turn + horizon
            }) {
                return "\(horizon)週以内：\(event.kind.title)の発生可能性を検出"
            }
            return "\(horizon)週先まで大型イベントの兆候なし"
        case .segmentSurvey:
            return "\(targetName ?? "指定市場")の需要、競合在庫、想定粗利を調査"
        case .advertisingAnalysis:
            return "広告費に対する販売客・買取客双方の来店効果を分析"
        }
    }

    private func researchPayload(
        kind: ResearchWorkKind,
        targetName: String?,
        storeID: UUID,
        accuracy: Int
    ) -> ResearchReportPayload {
        let uncertainty = max(2, (100 - accuracy) / 3)
        switch kind {
        case .storeAnalysis:
            guard let store = stores.first(where: { $0.id == storeID }) else {
                return .storeExposure(lines: ["店舗データを取得できませんでした"])
            }
            let debtExposure = Int((effectiveAnnualBorrowingRatePercent * Double(debt) / 100).rounded())
            let rent = store.leaseContracts.reduce(0) { $0 + $1.monthlyRent }
            return .storeExposure(lines: [
                "実体景気感応度：\(store.marketPolicy.priorityCategories.contains(where: { [.sedan, .suv, .sports].contains($0) }) ? "高い" : "中程度")",
                "現在の年換算金利負担：約\(debtExposure.currency)",
                "契約賃料：\(rent.currency)/月・次回更新まで\(store.leaseContracts.map { max(0, $0.nextReviewTurn - turn) }.min() ?? 0)週",
                String(format: "店舗費指数 %.0f%%", economicCostMultipliers.storeOverhead * 100)
            ])
        case .marketCauseAnalysis:
            var findings = activeEconomicEvents.prefix(3).map { event in
                ResearchDriverFinding(
                    name: event.kind.title,
                    direction: event.kind.isPositive ? "押し上げ" : "押し下げ",
                    contributionRange: max(1, Int(event.severity * 8) - uncertainty)...Int(event.severity * 8) + uncertainty
                )
            }
            if findings.isEmpty {
                let regimeDirection = economicState.realActivityIndex >= 1 ? "押し上げ" : "押し下げ"
                findings = [ResearchDriverFinding(
                    name: "基調的な景気循環",
                    direction: regimeDirection,
                    contributionRange: max(1, Int(abs(economicState.realActivityIndex - 1) * 100) - uncertainty)...max(2, Int(abs(economicState.realActivityIndex - 1) * 100) + uncertainty)
                )]
            }
            if abs(economicState.gasolinePrice - 155) >= 20, findings.count < 3 {
                findings.append(ResearchDriverFinding(
                    name: "燃料負担",
                    direction: economicState.gasolinePrice > 155 ? "押し下げ" : "押し上げ",
                    contributionRange: max(1, Int(abs(economicState.gasolinePrice - 155) / 5) - uncertainty)...Int(abs(economicState.gasolinePrice - 155) / 5) + uncertainty
                ))
            }
            return .marketCauses(Array(findings.prefix(3)))
        case .competitorAnalysis:
            return .competitor(lines: [
                "対象：\(targetName ?? "指定競合")",
                String(format: "需要環境 %.0f%%・信用環境 %.0f%%", marketDemandIndex * 100, economicState.creditAvailabilityIndex * 100)
            ])
        case .eventForecast:
            let signals = scheduledEconomicEvents.filter {
                $0.signalStartTurn <= turn && $0.startTurn > turn && $0.startTurn <= turn + 10
            }.prefix(2)
            let findings = signals.map { event -> ResearchForecastFinding in
                let timingError = max(1, uncertainty / 4)
                let probabilityCenter = min(95, max(40, accuracy - max(0, event.startTurn - turn) * 3))
                return ResearchForecastFinding(
                    eventName: event.kind.title,
                    startTurnRange: max(turn + 1, event.startTurn - timingError)...event.startTurn + timingError,
                    probabilityRange: max(20, probabilityCenter - uncertainty)...min(98, probabilityCenter + uncertainty),
                    affectedIndicators: forecastAffectedIndicators(event.kind)
                )
            }
            return .eventForecast(Array(findings))
        case .segmentSurvey:
            let subject = targetName ?? "市内中古車市場"
            let demand = Int((marketDemandIndex * 100).rounded())
            let price = Int(((economicState.costPressureIndex - 1) * 35 + (marketDemandIndex - 1) * 25).rounded())
            let supply = Int(((economicState.realActivityIndex - 1) * 20 - (marketDemandIndex - 1) * 15).rounded())
            return .segmentSurvey([ResearchSegmentFinding(
                subject: subject,
                demandRange: max(40, demand - uncertainty)...min(160, demand + uncertainty),
                priceChangeRange: price - uncertainty...price + uncertainty,
                supplyChangeRange: supply - uncertainty...supply + uncertainty
            )])
        case .advertisingAnalysis:
            return .advertising(lines: [
                String(format: "広告費指数 %.0f%%", economicCostMultipliers.advertising * 100),
                String(format: "同額予算の実効到達率 %.0f%%", 100 / economicCostMultipliers.advertising)
            ])
        }
    }

    private func forecastAffectedIndicators(_ kind: EconomicEventKind) -> [String] {
        switch kind {
        case .geopoliticalOilCrisis, .logisticsDisruption: ["ガソリン", "費用", "中古車需要"]
        case .housingCreditCrisis, .monetaryTightening, .monetaryEasing: ["信用", "金利", "地価", "中古車需要"]
        case .newCarSupplyShortage, .exportDemandSurge: ["中古車需要", "供給", "相場"]
        case .regionalFactoryInvestment: ["法人需要", "地域地価"]
        default: ["日経平均", "実体景気", "中古車需要"]
        }
    }

    private func progressAutomaticMarketing(for storeIndex: Int) {
        guard stores.indices.contains(storeIndex), stores[storeIndex].researchControlMode == .employee else { return }
        let researchers = stores[storeIndex].employees.indices
            .filter { stores[storeIndex].employees[$0].assignment == .research }
            .sorted { stores[storeIndex].employees[$0].researchSkill > stores[storeIndex].employees[$1].researchSkill }
        guard !researchers.isEmpty else { return }

        if let event = activeEconomicEvents.first(where: { $0.kind.isMajor }),
           !stores[storeIndex].researchWorkOrders.contains(where: {
               $0.kind == .marketCauseAnalysis && $0.targetName == event.kind.title
           }),
           currentResearchReport(
               storeID: stores[storeIndex].id,
               kind: .marketCauseAnalysis,
               targetName: event.kind.title
           ) == nil {
            stores[storeIndex].researchWorkOrders.append(ResearchWorkOrder(
                kind: .marketCauseAnalysis,
                targetName: event.kind.title,
                priority: 60,
                createdTurn: turn
            ))
        }

        let defaults: [(ResearchWorkKind, Int)] = [
            (.eventForecast, 30),
            (.storeAnalysis, 20),
            (.advertisingAnalysis, 10)
        ]
        for (kind, priority) in defaults where !stores[storeIndex].researchWorkOrders.contains(where: { $0.kind == kind }) {
            stores[storeIndex].researchWorkOrders.append(ResearchWorkOrder(
                kind: kind,
                priority: priority,
                createdTurn: turn,
                repeats: true
            ))
        }

        for employeeIndex in researchers {
            var remaining = stores[storeIndex].employees[employeeIndex].weeklyWorkCapacity
            while remaining > 0 {
                guard let orderIndex = stores[storeIndex].researchWorkOrders.indices
                    .filter({
                        stores[storeIndex].researchWorkOrders[$0].remainingEffort > 0
                            && stores[storeIndex].researchWorkOrders[$0].createdTurn <= turn
                    })
                    .sorted(by: {
                        let lhs = stores[storeIndex].researchWorkOrders[$0]
                        let rhs = stores[storeIndex].researchWorkOrders[$1]
                        return lhs.priority == rhs.priority ? lhs.createdTurn < rhs.createdTurn : lhs.priority > rhs.priority
                    })
                    .first else { break }
                let allocation = min(remaining, stores[storeIndex].researchWorkOrders[orderIndex].remainingEffort)
                stores[storeIndex].researchWorkOrders[orderIndex].remainingEffort -= allocation
                stores[storeIndex].researchWorkOrders[orderIndex].completedEffort += allocation
                stores[storeIndex].researchWorkOrders[orderIndex].accumulatedSkillEffort += allocation * stores[storeIndex].employees[employeeIndex].researchSkill
                stores[storeIndex].employees[employeeIndex].currentWeekPerformance.workEffortUsed += allocation
                remaining -= allocation

                guard stores[storeIndex].researchWorkOrders[orderIndex].remainingEffort == 0 else { continue }
                let order = stores[storeIndex].researchWorkOrders[orderIndex]
                let averageSkill = order.accumulatedSkillEffort / max(1, order.completedEffort)
                let accuracy = min(98, max(55, 50 + averageSkill / 2))
                stores[storeIndex].researchReports.removeAll {
                    $0.kind == order.kind && $0.targetName == order.targetName
                }
                stores[storeIndex].researchReports.append(ResearchReportRecord(
                    id: UUID(),
                    kind: order.kind,
                    targetName: order.targetName,
                    completedTurn: turn + 1,
                    expiresTurn: turn + order.kind.validityWeeks,
                    accuracyPercent: accuracy,
                    summary: researchSummary(kind: order.kind, targetName: order.targetName, storeID: stores[storeIndex].id),
                    payload: researchPayload(
                        kind: order.kind,
                        targetName: order.targetName,
                        storeID: stores[storeIndex].id,
                        accuracy: accuracy
                    )
                ))
                stores[storeIndex].employees[employeeIndex].currentWeekPerformance.handled += 1
                awardEmployeeExperience(employeeID: stores[storeIndex].employees[employeeIndex].id, storeIndex: storeIndex, focus: .research, successful: true)
                if order.repeats {
                    stores[storeIndex].researchWorkOrders[orderIndex].remainingEffort = order.requiredEffort
                    stores[storeIndex].researchWorkOrders[orderIndex].completedEffort = 0
                    stores[storeIndex].researchWorkOrders[orderIndex].accumulatedSkillEffort = 0
                    stores[storeIndex].researchWorkOrders[orderIndex].createdTurn = turn + 1
                } else {
                    stores[storeIndex].researchWorkOrders.remove(at: orderIndex)
                }
            }
        }
    }

    private func beginEmployeeWeek() {
        for storeIndex in stores.indices {
            for employeeIndex in stores[storeIndex].employees.indices {
                stores[storeIndex].employees[employeeIndex].currentWeekPerformance = EmployeeWeeklyPerformance()
            }
        }
    }

    private func finalizeEmployeeWeek(notes: inout [String]) {
        for storeIndex in stores.indices {
            for employeeIndex in stores[storeIndex].employees.indices {
                let performance = stores[storeIndex].employees[employeeIndex].currentWeekPerformance
                stores[storeIndex].employees[employeeIndex].lastWeekPerformance = performance
                stores[storeIndex].employees[employeeIndex].recentCommissions.append(performance.commission)
                stores[storeIndex].employees[employeeIndex].recentCommissions = Array(stores[storeIndex].employees[employeeIndex].recentCommissions.suffix(4))
                if performance.handled > 0 || performance.servicesCompleted > 0 {
                    let employee = stores[storeIndex].employees[employeeIndex]
                    let commissionText = performance.commission > 0 ? "・歩合\(performance.commission.currency)" : ""
                    notes.append("\(stores[storeIndex].name) \(employee.name)：\(performance.summary)\(commissionText)")
                }
                stores[storeIndex].employees[employeeIndex].currentWeekPerformance = EmployeeWeeklyPerformance()
            }
            if stores[storeIndex].researchControlMode == .employee,
               let researcher = stores[storeIndex].employees.filter({ $0.assignment == .research }).max(by: { $0.researchSkill < $1.researchSkill }) {
                notes.append("\(stores[storeIndex].name) \(researcher.name)：広告効率\(Int((employeeMarketingEfficiency(for: stores[storeIndex].id, buyers: true) * 100).rounded()))%・市場予測±\(Int((marketForecastErrorRate(for: stores[storeIndex].id) * 100).rounded()))%")
            }
        }
    }

    @discardableResult
    private func expireWeeklyCustomerLeads(notes: inout [String]) -> Int {
        // 週の途中で、競合がオークションや法人の車を仕入れている。
        refreshCompetitorPurchaseOffers()
        var totalMissedBuyers = 0
        for store in stores where store.isOperational {
            let missedBuyerLeads = buyerLeads.filter { $0.storeID == store.id }
            let missedSellerCases = purchaseCases.filter { $0.storeID == store.id }
            let missedBuyers = missedBuyerLeads.count
            let missedSellers = missedSellerCases.count
            totalMissedBuyers += missedBuyers
            for lead in missedBuyerLeads {
                recordUnattendedReview(customerID: lead.id, storeID: store.id, channel: .buyer)
                if !competitorFulfillsBuyerLead(lead) {
                    registerSegmentUnmet(segmentKey(for: lead))
                }
            }
            for item in missedSellerCases {
                recordUnattendedReview(customerID: item.id, storeID: store.id, channel: .seller)
                // 直前の客の車で競合の枠が埋まることがあるので、提示額は今のものを読み直す。
                if let current = purchaseCases.first(where: { $0.id == item.id }) { competitorAcquiresPurchaseCase(current) }
            }
            if missedBuyers > 0 || missedSellers > 0 {
                notes.append("\(store.name)：未対応・不一致で販売客\(missedBuyers)人、買取客\(missedSellers)人を見送り")
            }
        }
        buyerLeads.removeAll()
        purchaseCases.removeAll()
        return totalMissedBuyers
    }

    private func progressInventorySaleCampaigns(notes: inout [String]) {
        for index in stores.indices {
            if var campaign = stores[index].inventorySaleCampaign {
                campaign.remainingWeeks -= 1
                if campaign.remainingWeeks <= 0 {
                    stores[index].inventorySaleCampaign = nil
                    stores[index].inventorySaleCooldownWeeks = 12
                    notes.append("\(stores[index].name)：\(campaign.tier.name)在庫セールが終了（12週間は再開催不可）")
                } else {
                    stores[index].inventorySaleCampaign = campaign
                }
            } else if stores[index].inventorySaleCooldownWeeks > 0 {
                stores[index].inventorySaleCooldownWeeks -= 1
            }
        }
    }

    private func resolveAuctionBids(at resolvingTurn: Int, notes: inout [String]) {
        let reservations = bidReservations.filter { $0.resultTurn <= resolvingTurn }
        for bid in reservations {
            let committedCost = bid.committedCost
            guard let listing = auctionListings.first(where: { $0.id == bid.listingID }) else {
                settleInstructionReservation(
                    instructionID: bid.instructionID,
                    committedCost: committedCost,
                    actualCost: nil,
                    vehicleName: "AA出品終了",
                    source: .auction,
                    failureReason: "出品終了"
                )
                bidReservations.removeAll { $0.id == bid.id }
                continue
            }
            guard stores.contains(where: { $0.id == bid.storeID }) else {
                settleInstructionReservation(
                    instructionID: bid.instructionID,
                    committedCost: committedCost,
                    actualCost: nil,
                    vehicleName: listing.vehicleName,
                    source: .auction,
                    failureReason: "対象店舗なし"
                )
                bidReservations.removeAll { $0.id == bid.id }
                continue
            }
            let seed = turn * 277 + listing.modelYear * 19 + listing.mileage / 500 + categoryIndex(listing.category) * 43
            let rivalBid = rivalBid(in: auctionField(for: listing, usesRemainingPlan: true), seed: seed)
            let rivalPrice = rivalBid?.maxPrice
            let wonCompetition = bid.maxPrice >= (rivalPrice ?? listing.reservePrice)
            let status: AuctionBidResultStatus
            var hammerPrice: Int
            let winningCompetitorID: UUID?
            if !wonCompetition {
                hammerPrice = rivalPrice ?? listing.reservePrice
                status = .exceededLimit
                winningCompetitorID = rivalBid?.competitorIndex.map { competitors[$0].id }
                if let competitorIndex = rivalBid?.competitorIndex {
                    recordCompetitorAuctionPurchase(listing: listing, competitorIndex: competitorIndex, hammerPrice: hammerPrice, purchasedTurn: resolvingTurn)
                }
                notes.append("\(listing.vehicleName)の入札は落札価格\(hammerPrice.currency)が上限\(bid.maxPrice.currency)を超え、\(winningCompetitorID.map(competitorName(for:)) ?? "他社")が落札しました")
            } else {
                hammerPrice = rivalPrice.map {
                    min(bid.maxPrice, max(listing.reservePrice, $0 + 1))
                } ?? listing.reservePrice
                let playerTotal = hammerPrice + listing.lane.fee + listing.lane.shippingCost
                if cash < playerTotal {
                    hammerPrice = rivalPrice ?? listing.reservePrice
                    status = .insufficientFunds
                    winningCompetitorID = rivalBid?.competitorIndex.map { competitors[$0].id }
                    if let competitorIndex = rivalBid?.competitorIndex {
                        recordCompetitorAuctionPurchase(
                            listing: listing,
                            competitorIndex: competitorIndex,
                            hammerPrice: rivalBid?.maxPrice ?? listing.reservePrice,
                            purchasedTurn: resolvingTurn
                        )
                    }
                    notes.append("\(listing.vehicleName)は落札圏内でしたが、諸費用込み\(playerTotal.currency)の資金を確保できず、\(winningCompetitorID.map(competitorName(for:)) ?? "他社")が落札しました")
                } else {
                    status = .won
                    winningCompetitorID = nil
                    let dispositionPlan: InventoryDispositionPlan = .retail
                    cash -= playerTotal
                    inboundShipments.append(InboundShipment(
                        id: UUID(),
                        storeID: bid.storeID,
                        source: .auction,
                        modelID: listing.modelID,
                        category: listing.category,
                        count: 1,
                        unitCost: playerTotal,
                        quality: listing.quality,
                        modelYear: listing.modelYear,
                        mileage: listing.mileage,
                        condition: listing.condition,
                        fault: listing.fault,
                        faultRevealed: true,
                        instructionID: bid.instructionID,
                        acquiredTurn: resolvingTurn,
                        monthsRemaining: 1,
                        dispositionPlan: dispositionPlan
                    ))
                    recordVehicleAcquisition(
                        storeID: bid.storeID, source: .auction, modelID: listing.modelID,
                        category: listing.category, count: 1, unitCost: playerTotal,
                        cashImpact: playerTotal, modelYear: listing.modelYear, mileage: listing.mileage,
                        quality: listing.quality, arrivalTurn: resolvingTurn + 1,
                        dispositionPlan: dispositionPlan
                    )
                    simulationTransactionHandler?(SimulationVehicleTransaction(
                        turn: resolvingTurn,
                        kind: .acquired,
                        storeID: bid.storeID,
                        source: .auction,
                        category: listing.category,
                        count: 1,
                        revenue: 0,
                        cost: playerTotal
                    ))
                    notes.append("翠浜AA・\(listing.lane.name)で\(listing.vehicleName)を\(hammerPrice.currency)で落札しました（会場費・輸送費込み \(playerTotal.currency)）")
                }
            }
            let total = hammerPrice + listing.lane.fee + listing.lane.shippingCost
            settleInstructionReservation(
                instructionID: bid.instructionID,
                committedCost: committedCost,
                actualCost: status == .won ? total : nil,
                vehicleName: listing.vehicleName,
                source: .auction,
                failureReason: status.name
            )
            auctionBidResults.insert(AuctionBidResult(
                id: UUID(),
                listingID: listing.id,
                storeID: bid.storeID,
                lane: listing.lane,
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                maxPrice: bid.maxPrice,
                hammerPrice: hammerPrice,
                totalCost: total,
                status: status,
                winningCompetitorID: winningCompetitorID,
                resolvedTurn: resolvingTurn
            ), at: 0)
            attributeAuctionResolution(
                employeeID: bid.handlerEmployeeID,
                storeID: bid.storeID,
                succeeded: status == .won,
                predictedGrossProfit: status == .won ? max(0, listing.marketPrice - total) : 0
            )
            auctionListings.removeAll { $0.id == listing.id }
            bidReservations.removeAll { $0.id == bid.id }
        }
        if auctionBidResults.count > 20 {
            auctionBidResults.removeLast(auctionBidResults.count - 20)
        }
    }

    private func attributeAuctionResolution(
        employeeID: UUID?,
        storeID: UUID,
        succeeded: Bool,
        predictedGrossProfit: Int
    ) {
        guard let employeeID,
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        updateEmployeePerformance(employeeID: employeeID, storeIndex: storeIndex) {
            if succeeded {
                $0.successes += 1
                $0.grossProfit += predictedGrossProfit
            }
        }
        awardEmployeeExperience(
            employeeID: employeeID,
            storeIndex: storeIndex,
            focus: .procurement,
            successful: succeeded
        )
    }

    private func settleInstructionReservation(
        instructionID: UUID?,
        committedCost: Int,
        actualCost: Int?,
        vehicleName: String,
        source: ProcurementSource,
        failureReason: String = "不成立"
    ) {
        guard let instructionID,
              let index = procurementInstructions.firstIndex(where: { $0.id == instructionID }) else { return }
        procurementInstructions[index].reservedBudget = max(
            0,
            procurementInstructions[index].reservedBudget - committedCost
        )
        if let actualCost {
            procurementInstructions[index].spentBudget += actualCost
            procurementInstructions[index].acquiredCount += 1
            procurementInstructions[index].lastResult = "\(source.name)で\(vehicleName)を取得・\(actualCost.currency)"
            recordProcurementActivity(
                instructionID: instructionID,
                source: source,
                acquiredCount: 1,
                spent: actualCost,
                result: "取得"
            )
        } else {
            procurementInstructions[index].lastResult = "\(source.name)の\(vehicleName)は\(failureReason)"
            recordProcurementActivity(
                instructionID: instructionID,
                source: source,
                result: failureReason
            )
        }
    }

    private func resolveNetworkAuctionBids(at resolvingTurn: Int, notes: inout [String]) {
        let reservations = networkAuctionBidReservations.filter { $0.resultTurn <= resolvingTurn }
        for bid in reservations {
            guard let listing = networkAuctionListings.first(where: { $0.id == bid.listingID }) else {
                settleInstructionReservation(
                    instructionID: bid.instructionID,
                    committedCost: bid.committedCost,
                    actualCost: nil,
                    vehicleName: "ネット出品終了",
                    source: .networkAuction,
                    failureReason: "出品終了"
                )
                networkAuctionBidReservations.removeAll { $0.id == bid.id }
                continue
            }
            let committedCost = bid.committedCost
            guard stores.contains(where: { $0.id == bid.storeID }) else {
                settleInstructionReservation(
                    instructionID: bid.instructionID,
                    committedCost: committedCost,
                    actualCost: nil,
                    vehicleName: listing.vehicleName,
                    source: .networkAuction,
                    failureReason: "対象店舗なし"
                )
                networkAuctionBidReservations.removeAll { $0.id == bid.id }
                continue
            }
            let seed = turn * 311 + listing.modelYear * 17 + listing.mileage / 500 + categoryIndex(listing.category) * 61
            let rivalBid = rivalBid(in: networkAuctionField(for: listing, usesRemainingPlan: true), seed: seed)
            let rivalPrice = rivalBid?.maxPrice
            let wonCompetition = bid.maxPrice >= (rivalPrice ?? listing.reservePrice)
            let status: AuctionBidResultStatus
            var hammerPrice: Int
            let winningCompetitorID: UUID?
            if !wonCompetition {
                hammerPrice = rivalPrice ?? listing.reservePrice
                status = .exceededLimit
                winningCompetitorID = rivalBid?.competitorIndex.map { competitors[$0].id }
                if let competitorIndex = rivalBid?.competitorIndex {
                    recordCompetitorNetworkAuctionPurchase(
                        listing: listing,
                        competitorIndex: competitorIndex,
                        hammerPrice: hammerPrice,
                        purchasedTurn: resolvingTurn
                    )
                }
                notes.append("\(listing.vehicleName)のネット入札は落札価格\(hammerPrice.currency)が上限を超えました")
            } else {
                hammerPrice = rivalPrice.map {
                    min(bid.maxPrice, max(listing.reservePrice, $0 + 1))
                } ?? listing.reservePrice
                let playerTotal = hammerPrice + listing.fee + listing.shippingCost
                if cash < playerTotal {
                    status = .insufficientFunds
                    winningCompetitorID = rivalBid?.competitorIndex.map { competitors[$0].id }
                    if let competitorIndex = rivalBid?.competitorIndex {
                        recordCompetitorNetworkAuctionPurchase(
                            listing: listing,
                            competitorIndex: competitorIndex,
                            hammerPrice: rivalBid?.maxPrice ?? listing.reservePrice,
                            purchasedTurn: resolvingTurn
                        )
                    }
                    notes.append("\(listing.vehicleName)のネット入札は資金不足で落札できませんでした")
                } else {
                    status = .won
                    winningCompetitorID = nil
                    let dispositionPlan: InventoryDispositionPlan = .retail
                    cash -= playerTotal
                    inboundShipments.append(InboundShipment(
                        storeID: bid.storeID,
                        source: .networkAuction,
                        modelID: listing.modelID,
                        category: listing.category,
                        count: 1,
                        unitCost: playerTotal,
                        quality: listing.quality,
                        modelYear: listing.modelYear,
                        mileage: listing.mileage,
                        condition: listing.condition,
                        fault: listing.fault,
                        faultRevealed: networkAuctionAssessment(
                            for: listing,
                            storeID: bid.storeID
                        ).detectedFault != nil,
                        instructionID: bid.instructionID,
                        acquiredTurn: resolvingTurn,
                        monthsRemaining: 1,
                        dispositionPlan: dispositionPlan
                    ))
                    recordVehicleAcquisition(
                        storeID: bid.storeID, source: .networkAuction, modelID: listing.modelID,
                        category: listing.category, count: 1, unitCost: playerTotal,
                        cashImpact: playerTotal, modelYear: listing.modelYear, mileage: listing.mileage,
                        quality: listing.quality, arrivalTurn: resolvingTurn + 1,
                        dispositionPlan: dispositionPlan
                    )
                    simulationTransactionHandler?(SimulationVehicleTransaction(
                        turn: resolvingTurn,
                        kind: .acquired,
                        storeID: bid.storeID,
                        source: .networkAuction,
                        category: listing.category,
                        count: 1,
                        revenue: 0,
                        cost: playerTotal
                    ))
                    notes.append("社員専用ネットAAで\(listing.vehicleName)を\(hammerPrice.currency)で落札しました（諸費用込み \(playerTotal.currency)）")
                }
            }
            let total = hammerPrice + listing.fee + listing.shippingCost
            settleInstructionReservation(
                instructionID: bid.instructionID,
                committedCost: committedCost,
                actualCost: status == .won ? total : nil,
                vehicleName: listing.vehicleName,
                source: .networkAuction,
                failureReason: status.name
            )
            networkAuctionBidResults.insert(NetworkAuctionBidResult(
                id: UUID(),
                listingID: listing.id,
                storeID: bid.storeID,
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                maxPrice: bid.maxPrice,
                hammerPrice: hammerPrice,
                totalCost: total,
                status: status,
                winningCompetitorID: winningCompetitorID,
                resolvedTurn: resolvingTurn
            ), at: 0)
            attributeAuctionResolution(
                employeeID: bid.handlerEmployeeID,
                storeID: bid.storeID,
                succeeded: status == .won,
                predictedGrossProfit: status == .won ? max(0, listing.marketPrice - total) : 0
            )
            networkAuctionListings.removeAll { $0.id == listing.id }
            networkAuctionBidReservations.removeAll { $0.id == bid.id }
        }
        if networkAuctionBidResults.count > 20 {
            networkAuctionBidResults.removeLast(networkAuctionBidResults.count - 20)
        }
    }

    /// 競合が1回の締切で仕入れられる台数と予算。展示枠の6割まで、1店2台、現金の4割を上限にする。
    private func competitorAuctionPlan(for competitor: Competitor) -> (slots: Int, budget: Int) {
        let slots = competitor.branches.reduce(0) { total, branch in
            let target = Int(ceil(Double(branch.capacity) * 0.60))
            return total + min(2, max(0, target - branch.inventoryCount))
        }
        return (slots, max(0, competitor.cash * 40 / 100))
    }

    private func prepareCompetitorAuctionPlans() {
        competitorAuctionSlotsRemaining = [:]
        competitorAuctionBudgetRemaining = [:]
        for competitor in competitors {
            let plan = competitorAuctionPlan(for: competitor)
            competitorAuctionSlotsRemaining[competitor.id] = plan.slots
            competitorAuctionBudgetRemaining[competitor.id] = plan.budget
        }
    }

    private func competitorCanUseAuctionPlan(
        index: Int,
        totalCost: Int,
        usesRemainingPlan: Bool = true
    ) -> Bool {
        guard competitors.indices.contains(index) else { return false }
        let competitor = competitors[index]
        var plan = competitorAuctionPlan(for: competitor)
        // 成約見込みは次の締切の競争を示す値なので、直前の週次処理で使い切った
        // 残り枠ではなく、今の在庫と現金で立てる次の計画を使う。残り枠は実決済だけで使う。
        if usesRemainingPlan {
            plan.slots = competitorAuctionSlotsRemaining[competitor.id] ?? plan.slots
            plan.budget = competitorAuctionBudgetRemaining[competitor.id] ?? plan.budget
        }
        return plan.slots > 0 && plan.budget >= totalCost
    }

    private func consumeCompetitorAuctionPlan(index: Int, totalCost: Int) {
        guard competitors.indices.contains(index) else { return }
        let competitor = competitors[index]
        let id = competitor.id
        let plan = competitorAuctionPlan(for: competitor)
        competitorAuctionSlotsRemaining[id] = max(0, (competitorAuctionSlotsRemaining[id] ?? plan.slots) - 1)
        competitorAuctionBudgetRemaining[id] = max(0, (competitorAuctionBudgetRemaining[id] ?? plan.budget) - totalCost)
    }

    private struct AuctionRivalBid {
        let competitorIndex: Int?
        let maxPrice: Int
    }

    // Only the rolls vary between samples. A real auction always builds a fresh
    // field, so each purchase consumes the current cash, slots and inventory.
    private struct AuctionField {
        struct Bidder {
            let index: Int
            let limit: Int
            let participation: Double
            let baseWillingness: Double
            let interestScale: Double
        }
        let bidders: [Bidder]
        let wholesaleParticipation: Double
        let reservePrice: Int
        let marketPrice: Int
        let online: Bool
    }

    private func auctionField(for listing: AuctionListing, usesRemainingPlan: Bool) -> AuctionField {
        prepareField(category: listing.category, modelID: listing.modelID, condition: listing.condition,
                     fault: listing.fault, reservePrice: listing.reservePrice, marketPrice: listing.marketPrice,
                     costs: listing.lane.fee + listing.lane.shippingCost, online: false,
                     usesRemainingPlan: usesRemainingPlan) { competitor in
            competitorAuctionProfitCeiling(for: competitor, listing: listing)
        }
    }

    private func networkAuctionField(for listing: NetworkAuctionListing, usesRemainingPlan: Bool) -> AuctionField {
        let repair = estimatedSourcingRepairCost(category: listing.category, fault: listing.fault,
                                                condition: listing.condition, storeID: nil)
        return prepareField(category: listing.category, modelID: listing.modelID, condition: listing.condition,
                            fault: listing.fault, reservePrice: listing.reservePrice, marketPrice: listing.marketPrice,
                            costs: listing.fee + listing.shippingCost, online: true,
                            usesRemainingPlan: usesRemainingPlan) { competitor in
            let retail = competitor.plotIDs.compactMap { plot(id: $0)?.district }.map { district in
                vehicleRetailValue(modelID: listing.modelID, category: listing.category,
                                   modelYear: listing.modelYear, mileage: listing.mileage,
                                   quality: listing.quality, in: district)
            }.max() ?? 0
            return retail - repair - listing.fee - listing.shippingCost - max(12, retail / 10)
        }
    }

    private func prepareField(
        category: VehicleCategory, modelID: String, condition: VehicleConditionProfile,
        fault: MechanicalFaultSeverity, reservePrice: Int, marketPrice: Int, costs: Int,
        online: Bool, usesRemainingPlan: Bool, profitCeiling: (Competitor) -> Int
    ) -> AuctionField {
        let heat = competitorListingHeat(category: category)
        let profiles = competitors.indices.compactMap { index in
            competitorBidProfile(competitorIndex: index, category: category, condition: condition,
                                 fault: fault, modelID: modelID, onlineRisk: online)
                .map { (index: index, profile: $0) }
        }
        // As before, select the hot-listing favourite before checking cash.
        let forced = competitorListingIsHot(category: category, heat: heat)
            ? profiles.max(by: { $0.profile.score < $1.profile.score })?.index : nil
        let bidders = profiles.compactMap { entry -> AuctionField.Bidder? in
            let index = entry.index
            let competitor = competitors[index]
            let available = competitor.cash - costs
            guard available >= reservePrice,
                  competitorCanUseAuctionPlan(index: index, totalCost: reservePrice + costs,
                                              usesRemainingPlan: usesRemainingPlan) else { return nil }
            let limit = min(available, profitCeiling(competitor))
            guard limit >= reservePrice else { return nil }
            let chance = forced == index ? 1 : competitorBidParticipationChance(
                competitorIndex: index, profile: entry.profile, heat: heat, onlineRisk: online, fault: fault
            )
            let match = competitor.category == category
            let strategy = competitorAuctionStrategyFit(competitor, category: category)
            let base = online ? 0.80 + (match ? 0.10 : strategy) : 0.78 + (match ? 0.09 : 0) + strategy
            let specialty = match ? 1.7 : 1.0 + (competitor.targetInventoryShare[category] ?? 0) * 0.9
            return AuctionField.Bidder(index: index, limit: limit, participation: chance,
                                       baseWillingness: base, interestScale: specialty * (0.75 + competitor.strength * 0.25))
        }
        let wholesale = wholesaleParticipation(category: category, condition: condition, fault: fault,
                                                heat: heat, onlineRisk: online)
        return AuctionField(bidders: bidders, wholesaleParticipation: wholesale, reservePrice: reservePrice,
                            marketPrice: marketPrice, online: online)
    }

    private func rivalBid(in field: AuctionField, seed: Int, namedOnly: Bool = false) -> AuctionRivalBid? {
        var winner: AuctionRivalBid?
        var bestInterest = 0.0
        for bidder in field.bidders {
            let index = bidder.index
            let rollSeed = field.online ? seed + index * 991 + 97 : seed + index * 997 + 83
            guard marketRoll(seed: rollSeed) < bidder.participation else { continue }
            let price: Int
            let interest: Double
            if field.online {
                interest = 0
                let variation = marketRoll(seed: seed + index * 53 + 11) * 0.24
                let willingness = min(1.22, max(0.76, bidder.baseWillingness + variation))
                price = min(bidder.limit, Int(Double(field.marketPrice) * willingness))
            } else {
                interest = bidder.interestScale * (0.82 + marketRoll(seed: seed + index * 31) * 0.36)
                let variation = marketRoll(seed: seed + index * 47 + 19) * 0.22
                let willingness = min(1.24, max(0.78, bidder.baseWillingness + variation + min(0.05, interest / 50)))
                price = min(bidder.limit, Int((Double(field.marketPrice) * willingness).rounded()))
            }
            guard price >= field.reservePrice else { continue }
            if let winner, price < winner.maxPrice || (price == winner.maxPrice && interest <= bestInterest) { continue }
            winner = AuctionRivalBid(competitorIndex: index, maxPrice: price)
            bestInterest = interest
        }
        if !namedOnly, let price = unaffiliatedWholesaleBid(field: field, seed: seed + (field.online ? 5_033 : 4_099)),
           price > (winner?.maxPrice ?? Int.min) {
            return AuctionRivalBid(competitorIndex: nil, maxPrice: price)
        }
        return winner
    }

    private func wholesaleParticipation(
        category: VehicleCategory, condition: VehicleConditionProfile, fault: MechanicalFaultSeverity,
        heat: Double, onlineRisk: Bool
    ) -> Double {
        // 一般流通の匿名業者は、専門設備が必要な重大故障・不動車には参加しない。
        // それらは従来どおり、整備環境と専門方針を持つ名前付き競合だけが判断する。
        guard fault != .major, fault != .immobile else { return 0 }
        let categoryInterest: Double = switch category {
        case .kei: 0.48
        case .compact: 0.44
        case .sedan: 0.32
        case .minivan: 0.56
        case .suv: 0.52
        case .sports: 0.36
        case .pickup: 0.40
        }
        let conditionFactor = min(1.08, max(0.62, 0.62 + condition.quality * 0.46))
        let faultFactor: Double = switch fault {
        case .none: 1
        case .minor: 0.82
        case .major: 0.57
        case .immobile: 0.34
        }
        let onlineFactor = onlineRisk ? 0.78 : 1.0
        let demandFactor = min(1.35, max(0.70, heat))
        return min(
            0.88,
            max(0.06, categoryInterest * conditionFactor * faultFactor * onlineFactor * demandFactor)
        )
    }

    private func unaffiliatedWholesaleBid(field: AuctionField, seed: Int) -> Int? {
        guard marketRoll(seed: seed) < field.wholesaleParticipation else { return nil }
        let reservePrice = field.reservePrice
        let marketPrice = field.marketPrice

        // 名前付き競合の在庫枠とは別に、会場には市外の業者も参加する。
        // 開始価格と業者間相場の間で上限を作り、最低額の一律100%を防ぐ。
        let priceRoll = marketRoll(seed: seed + 1_321)
        let marketCeiling = max(
            reservePrice + 1,
            Int((Double(marketPrice) * (0.90 + priceRoll * 0.16)).rounded())
        )
        let span = max(1, marketCeiling - reservePrice)
        let aggressiveness = 0.18 + marketRoll(seed: seed + 2_357) * 0.82
        return reservePrice + max(1, Int((Double(span) * aggressiveness).rounded()))
    }

    private typealias CompetitorBidProfile = (
        branchIndex: Int,
        focus: Double,
        inventoryNeed: Double,
        customerFit: Double,
        score: Double
    )

    private func competitorBidProfile(
        competitorIndex: Int,
        category: VehicleCategory,
        condition: VehicleConditionProfile,
        fault: MechanicalFaultSeverity,
        modelID: String,
        onlineRisk: Bool
    ) -> CompetitorBidProfile? {
        guard competitors.indices.contains(competitorIndex) else { return nil }
        let competitor = competitors[competitorIndex]
        let categoryInventory = competitor.branches.reduce(0) { total, branch in
            total + branch.inventory
                .filter { $0.category == category }
                .reduce(0) { $0 + $1.count }
        }
        let totalInventory = competitor.branches.reduce(0) { $0 + $1.inventoryCount }
        let currentShare = Double(categoryInventory) / Double(max(1, totalInventory))
        let anyPriority = competitor.branches.contains {
            $0.marketPolicy.priorityCategories.contains(category)
        }
        let targetShare = competitor.targetInventoryShare[category]
            ?? (anyPriority ? 0.24 : 0.07)
        let inventoryNeed = min(1, max(0, 0.45 + (targetShare - currentShare) * 3.2))
        let origin = VehicleCatalog.entry(id: modelID)?.origin

        return competitor.branches.indices.compactMap { branchIndex -> CompetitorBidProfile? in
            let branch = competitor.branches[branchIndex]
            guard branch.inventoryCount < branch.capacity,
                  branch.marketPolicy.acceptedConditions.contains(condition.band) else { return nil }
            if onlineRisk, fault == .immobile,
               !branch.marketPolicy.acceptedConditions.contains(.faulty) {
                return nil
            }

            let isPriority = branch.marketPolicy.priorityCategories.contains(category)
            let isCoreCategory = isPriority || competitor.category == category
            if !isCoreCategory {
                // 専門外は、在庫を補う合理性があっても状態リスクまでは取らない。
                // 「何でも安ければ入札」にならないよう、通常・無故障車に限定する。
                guard condition.band == .normal, fault == .none else { return nil }
            }
            if fault == .major || fault == .immobile {
                guard branch.marketPolicy.acceptedConditions.contains(.faulty),
                      branch.facilities.contains(.serviceWorkshop) else { return nil }
            }
            var focus: Double
            if isCoreCategory {
                focus = 1
            } else {
                focus = max(
                    competitor.name == "ドライブMAX" ? 0.30 : 0.10,
                    0.16 + competitorAuctionStrategyFit(competitor, category: category) * 3
                )
            }
            if competitor.name == "プレミアモータース" {
                focus *= origin == .imported ? 1.12 : 0.88
            } else if competitor.name == "バリューオート", origin == .imported {
                focus *= 0.70
            }
            focus = min(1, max(0.05, focus))

            let customerFit = competitorCustomerCategoryFit(
                purpose: branch.marketPolicy.targetPurpose,
                category: category
            )
            let capacityNeed = 1 - Double(branch.inventoryCount) / Double(max(1, branch.capacity))
            let riskFit: Double
            switch (condition.band, fault) {
            case (.faulty, _), (_, .major), (_, .immobile):
                riskFit = branch.facilities.contains(.serviceWorkshop) ? 0.75 : 0.35
            case (.rough, _), (_, .minor):
                riskFit = 0.82
            default:
                riskFit = 1
            }
            let score = (
                focus * 0.47
                    + inventoryNeed * 0.25
                    + customerFit * 0.16
                    + capacityNeed * 0.12
            ) * riskFit
            guard isPriority || inventoryNeed >= 0.35 || score >= 0.42 else { return nil }
            return (
                branchIndex: branchIndex,
                focus: focus,
                inventoryNeed: inventoryNeed,
                customerFit: customerFit,
                score: score
            )
        }.max(by: { $0.score < $1.score })
    }

    private func competitorBidParticipationChance(
        competitorIndex: Int,
        profile: CompetitorBidProfile,
        heat: Double,
        onlineRisk: Bool,
        fault: MechanicalFaultSeverity
    ) -> Double {
        let competitor = competitors[competitorIndex]
        var chance = 0.03
            + profile.focus * 0.38
            + profile.inventoryNeed * 0.24
            + profile.customerFit * 0.10
        if profile.focus < 0.50 { chance *= 0.62 }
        chance += min(0.24, max(0, heat - 1) * 0.75)
        if onlineRisk {
            chance *= min(
                0.92,
                0.56
                    + Double(competitor.researchAbility) / 400
                    + Double(competitor.serviceAbility) / 650
            )
        }
        if fault == .major || fault == .immobile {
            chance *= 0.68
        }
        return min(heat >= 1.18 ? 0.92 : 0.82, max(0.03, chance))
    }

    private func competitorCustomerCategoryFit(
        purpose: CustomerPurpose,
        category: VehicleCategory
    ) -> Double {
        switch purpose {
        case .general:
            return [.kei, .compact, .minivan].contains(category) ? 1 : 0.62
        case .family:
            return [.minivan, .suv, .kei, .compact].contains(category) ? 1 : 0.42
        case .outdoor:
            return [.suv, .pickup, .minivan].contains(category) ? 1 : 0.35
        case .camper:
            return category == .minivan ? 1 : 0.25
        case .work, .mobileBusiness:
            return [.pickup, .minivan].contains(category) ? 1 : 0.28
        case .corporate:
            return [.sedan, .compact, .minivan].contains(category) ? 1 : 0.38
        case .performance:
            return [.sports, .sedan].contains(category) ? 1 : 0.22
        case .welfare:
            return [.minivan, .kei].contains(category) ? 1 : 0.30
        }
    }

    private func competitorListingHeat(category: VehicleCategory) -> Double {
        var heat = marketDemandIndex
        for competitor in competitors {
            for branch in competitor.branches {
                guard let district = plot(id: branch.plotID)?.district else { continue }
                heat = max(heat, vehicleDemand(category, in: district))
            }
        }
        for trend in segmentTrends
            where trend.categories.contains(category)
                && trend.startTurn <= turn
                && trend.endTurn > turn {
            heat = max(heat, trend.multiplier(at: turn))
        }
        return heat
    }

    private func competitorListingIsHot(category: VehicleCategory, heat: Double) -> Bool {
        if heat >= 1.45 || marketDemandIndex >= 1.18 { return true }
        return segmentTrends.contains {
            $0.categories.contains(category)
                && $0.startTurn <= turn
                && $0.endTurn > turn
                && $0.multiplier(at: turn) >= 1.12
        }
    }

    func competitorAuctionProfitCeiling(for competitor: Competitor, listing: AuctionListing) -> Int {
        let retailValues = competitor.plotIDs.compactMap { plot(id: $0)?.district }.map { district in
            vehicleRetailValue(
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                quality: listing.quality,
                in: district
            )
        }
        guard let bestRetail = retailValues.max() else { return 0 }
        let categoryFit = competitor.category == listing.category
        let strategyFit = competitorAuctionStrategyFit(competitor, category: listing.category)
        let targetMargin = max(0.07, 0.15 - (categoryFit ? 0.035 : 0) - max(0, strategyFit) * 0.20 - competitor.strength * 0.015)
        let requiredProfit = Int((Double(bestRetail) * targetMargin).rounded())
        return max(0, bestRetail - requiredProfit - listing.lane.fee - listing.lane.shippingCost)
    }

    private func competitorAuctionStrategyFit(_ competitor: Competitor, category: VehicleCategory) -> Double {
        switch competitor.name {
        case "バリューオート": return [.kei, .compact, .minivan].contains(category) ? 0.07 : -0.05
        case "プレミアモータース": return [.sedan, .sports].contains(category) ? 0.12 : (category == .suv ? 0.04 : -0.06)
        default: return [.suv, .minivan, .pickup].contains(category) ? 0.08 : -0.02
        }
    }

    func recordCompetitorAuctionPurchase(listing: AuctionListing, competitorIndex: Int, hammerPrice: Int, purchasedTurn: Int) {
        guard competitors.indices.contains(competitorIndex) else { return }
        let totalCost = hammerPrice + listing.lane.fee + listing.lane.shippingCost
        guard competitorCanUseAuctionPlan(index: competitorIndex, totalCost: totalCost),
              competitors[competitorIndex].cash >= totalCost,
              let branchIndex = competitors[competitorIndex].branches.indices
                .filter({ branchIndex in
                    let branch = competitors[competitorIndex].branches[branchIndex]
                    let target = Int(ceil(Double(branch.capacity) * 0.60))
                    return branch.inventoryCount < min(branch.capacity, target)
                })
                .max(by: {
                    let left = competitors[competitorIndex].branches[$0].marketPolicy.priorityCategories.contains(listing.category)
                    let right = competitors[competitorIndex].branches[$1].marketPolicy.priorityCategories.contains(listing.category)
                    return !left && right
                }) else { return }
        competitors[competitorIndex].cash -= totalCost
        addCompetitorInventory(competitorIndex: competitorIndex, branchIndex: branchIndex, category: listing.category, purpose: .general, count: 1, unitCost: totalCost, quality: listing.quality, productState: .stock)
        consumeCompetitorAuctionPlan(index: competitorIndex, totalCost: totalCost)
        competitorAuctionPurchases.insert(CompetitorAuctionPurchase(
            id: UUID(),
            listingID: listing.id,
            competitorID: competitors[competitorIndex].id,
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            hammerPrice: hammerPrice,
            purchasedTurn: purchasedTurn
        ), at: 0)
        if competitorAuctionPurchases.count > 240 {
            competitorAuctionPurchases.removeLast(competitorAuctionPurchases.count - 240)
        }
    }

    private func recordCompetitorNetworkAuctionPurchase(
        listing: NetworkAuctionListing,
        competitorIndex: Int,
        hammerPrice: Int,
        purchasedTurn: Int
    ) {
        guard competitors.indices.contains(competitorIndex) else { return }
        let totalCost = hammerPrice + listing.fee + listing.shippingCost
        guard competitorCanUseAuctionPlan(index: competitorIndex, totalCost: totalCost),
              competitors[competitorIndex].cash >= totalCost,
              let branchIndex = competitors[competitorIndex].branches.indices
                .filter({ branchIndex in
                    let branch = competitors[competitorIndex].branches[branchIndex]
                    let target = Int(ceil(Double(branch.capacity) * 0.60))
                    return branch.inventoryCount < min(branch.capacity, target)
                })
                .max(by: {
                    let left = competitors[competitorIndex].branches[$0].marketPolicy.priorityCategories.contains(listing.category)
                    let right = competitors[competitorIndex].branches[$1].marketPolicy.priorityCategories.contains(listing.category)
                    return !left && right
                }) else { return }
        competitors[competitorIndex].cash -= totalCost
        addCompetitorInventory(
            competitorIndex: competitorIndex,
            branchIndex: branchIndex,
            category: listing.category,
            purpose: .general,
            count: 1,
            unitCost: totalCost,
            quality: listing.quality,
            productState: .stock
        )
        consumeCompetitorAuctionPlan(index: competitorIndex, totalCost: totalCost)
        competitorAuctionPurchases.insert(CompetitorAuctionPurchase(
            id: UUID(),
            listingID: listing.id,
            competitorID: competitors[competitorIndex].id,
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            hammerPrice: hammerPrice,
            purchasedTurn: purchasedTurn
        ), at: 0)
    }

    private func addCompetitorInventory(
        competitorIndex: Int,
        branchIndex: Int,
        category: VehicleCategory,
        purpose: CustomerPurpose,
        count: Int,
        unitCost: Int,
        quality: Double,
        productState: VehicleProductState,
        marketProductKind: MarketProductKind? = nil,
        productGrade: SpecialtyProductGrade? = nil
    ) {
        guard competitors.indices.contains(competitorIndex), competitors[competitorIndex].branches.indices.contains(branchIndex), count > 0 else { return }
        let resolvedProductKind = marketProductKind ?? MarketProductKind.resolve(productState: productState, isRareClassic: false)
        if let bucketIndex = competitors[competitorIndex].branches[branchIndex].inventory.firstIndex(where: {
            $0.category == category
                && $0.purpose == purpose
                && $0.productState == productState
                && $0.marketProductKind == resolvedProductKind
                && $0.productGrade == productGrade
        }) {
            let old = competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex]
            let newCount = old.count + count
            competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].averageCost = (old.averageCost * old.count + unitCost * count) / max(1, newCount)
            competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].averageQuality = (old.averageQuality * Double(old.count) + quality * Double(count)) / Double(max(1, newCount))
            competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].count = newCount
        } else {
            competitors[competitorIndex].branches[branchIndex].inventory.append(CompetitorInventoryBucket(
                category: category,
                purpose: purpose,
                count: count,
                averageCost: unitCost,
                averageQuality: quality,
                productState: productState,
                marketProductKind: resolvedProductKind,
                productGrade: productGrade
            ))
        }
    }

    private func resolveCompetitorAuctionPurchases(at resolvingTurn: Int, notes: inout [String]) {
        let listings = auctionListings
            .filter { listing in
                listing.createdTurn < resolvingTurn
                    && !bidReservations.contains(where: { $0.listingID == listing.id })
            }
            .sorted { $0.createdTurn < $1.createdTurn }
        var purchaseCounts: [UUID: Int] = [:]
        for listing in listings.prefix(7) {
            let seed = resolvingTurn * 359 + listing.modelYear * 17 + listing.mileage / 1_000
            let field = auctionField(for: listing, usesRemainingPlan: true)
            guard let bid = rivalBid(in: field, seed: seed, namedOnly: true),
                  let index = bid.competitorIndex else { continue }
            recordCompetitorAuctionPurchase(listing: listing, competitorIndex: index, hammerPrice: bid.maxPrice, purchasedTurn: resolvingTurn)
            purchaseCounts[competitors[index].id, default: 0] += 1
            auctionListings.removeAll { $0.id == listing.id }
        }
        guard !purchaseCounts.isEmpty,
              stores.contains(where: { hasMarketResearcher(storeID: $0.id) }) else { return }
        let summary = purchaseCounts.map { "\(competitorName(for: $0.key)) \($0.value)台" }.sorted().joined(separator: "、")
        notes.append("市場調査：今週の競合AA仕入れは\(summary)")
    }

    private func settleAuctionConsignments(notes: inout [String]) -> (proceeds: Int, sold: Int) {
        var receipts = 0
        var sold = 0
        for order in auctionConsignments {
            guard let index = stores.firstIndex(where: { $0.id == order.storeID }) else { continue }
            let store = stores[index]
            let unit = order.vehicle
            let quote = consignmentQuote(for: unit, store: store, inspected: true)
            let seed = turn * 49_979 + store.plotID * 827 + unit.modelYear * 61
                + unit.mileage * 13 + categoryIndex(unit.category) * 101 + unit.acquiredTurn * 31
            guard store.isOperational, quote.proceeds > 0, marketRoll(seed: seed) < quote.saleChance else {
                stores[index].inventory.append(unit)
                notes.append("出品車 \(unit.vehicleName) は流札し、元の店舗へ戻りました")
                continue
            }
            let hammer = Double(quote.proceeds + order.lane.fee) * (0.92 + marketRoll(seed: seed + 139) * 0.16)
            let net = max(1, Int(hammer) - order.lane.fee)
            // 手数料控除後の売上と簿価を店舗別PLへ。入金は週末の売上回収で一度だけ行う。
            stores[index].pendingManualSales += 1
            stores[index].pendingManualRevenue += net
            stores[index].pendingManualCOGS += unit.averageCost
            receipts += net
            sold += 1
            recordVehicleSale(storeID: store.id, batch: unit, count: 1, channel: "AA出品", unitPrice: net, totalCashImpact: net)
            simulationTransactionHandler?(SimulationVehicleTransaction(
                turn: turn, kind: .sold, storeID: store.id, source: nil,
                category: unit.category, count: 1, revenue: net, cost: unit.averageCost
            ))
            notes.append("出品車 \(unit.vehicleName) が成約。手取り\(net.currency)、損益\((net - unit.averageCost).currency)")
        }
        auctionConsignments.removeAll()
        return (receipts, sold)
    }

    private func addInventory(
        category: VehicleCategory,
        modelID: String?,
        origin: VehicleOrigin? = nil,
        count: Int,
        unitCost: Int,
        quality: Double,
        modelYear: Int?,
        mileage: Int?,
        condition: VehicleConditionProfile? = nil,
        fault: MechanicalFaultSeverity = .none,
        faultRevealed: Bool = true,
        acquiredTurn: Int,
        dispositionPlan: InventoryDispositionPlan = .retail,
        to storeIndex: Int
    ) {
        for offset in 0..<count {
            let qualityVariation = Double((turn + offset * 5 + categoryIndex(category)) % 7 - 3) / 100
            let model = modelID.flatMap(VehicleCatalog.entry(id:))
                ?? vehicleModel(for: category, origin: origin, seed: turn * 127 + stores[storeIndex].plotID * 19 + offset * 37)
            let profile = usedVehicleProfile(for: model, seed: turn * 149 + stores[storeIndex].plotID * 29 + offset * 41, maximumAge: 10)
            let resolvedYear = modelYear ?? profile.modelYear
            let resolvedMileage = mileage ?? profile.mileage
            let resolvedQuality = modelYear == nil || mileage == nil
                ? min(0.94, max(0.45, profile.quality * 0.70 + quality * 0.30 + qualityVariation))
                : min(0.94, max(0.45, quality))
            stores[storeIndex].inventory.append(InventoryBatch(
                modelID: model.id,
                category: category,
                count: 1,
                averageCost: unitCost,
                quality: resolvedQuality,
                modelYear: resolvedYear,
                mileage: resolvedMileage,
                acquiredTurn: acquiredTurn,
                condition: condition,
                fault: fault,
                faultRevealed: faultRevealed,
                dispositionPlan: dispositionPlan
            ))
        }
    }

    private var availableListingCombinations: [(category: VehicleCategory, origin: VehicleOrigin)] {
        VehicleCategory.allCases.flatMap { category in
            availableOrigins(for: category)
                .sorted { $0.rawValue < $1.rawValue }
                .map { (category: category, origin: $0) }
        }
    }

    private func generateAuctionListings() {
        let targetCount = 72
        var listings = turn > 0 ? [] : auctionListings
        listings.reserveCapacity(targetCount)
        let legendary = VehicleCatalog.rareClassics.first { $0.collectorRarity == .legendary }
        let legendaryDue = turn > 0 && (turn + abs(simulationSeed % 24)).isMultiple(of: 24)
        let legendaryAlreadyListed = listings.contains {
            VehicleCatalog.entry(id: $0.modelID)?.collectorRarity == .legendary
        }
        if legendaryDue, !legendaryAlreadyListed, let model = legendary {
            let profile = usedVehicleProfile(for: model, seed: turn * 1_009 + simulationSeed)
            let vehicleState = sourcingVehicleState(
                quality: profile.quality,
                seed: turn * 1_021 + simulationSeed,
                faultRate: 0.06
            )
            let market = vehicleWholesaleValue(
                modelID: model.id,
                category: model.category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: vehicleState.condition.quality,
                in: .downtown
            )
            listings.append(AuctionListing(
                id: UUID(),
                lane: .premium,
                modelID: model.id,
                category: model.category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: vehicleState.condition.quality,
                condition: vehicleState.condition,
                fault: vehicleState.fault,
                reservePrice: max(6_000, market * 92 / 100),
                marketPrice: market,
                seller: "名門コレクション放出・伝説級",
                createdTurn: turn
            ))
            recordCityEvent(CityEvent(
                turn: turn,
                kind: .auction,
                title: "伝説級クラシックが出品",
                detail: "\(model.fullName)が都心プレミアAAへ出品されました"
            ))
        }
        var missing = availableListingCombinations.filter { combination in
            !listings.contains {
                $0.category == combination.category
                    && VehicleCatalog.entry(id: $0.modelID)?.origin == combination.origin
                    && VehicleCatalog.entry(id: $0.modelID)?.isRareClassic == false
            }
        }
        while listings.count < targetCount {
            let index = listings.count + turn * 5
            let missingCombination = missing.first
            var lane = AuctionLane.allCases[index % AuctionLane.allCases.count]
            let categories: [VehicleCategory]
            switch lane {
            case .standard: categories = [.kei, .compact, .minivan]
            case .logistics: categories = [.pickup, .suv, .minivan, .sedan]
            case .premium: categories = [.sports, .sports, .sedan, .suv]
            }
            let classicCandidates = VehicleCatalog.rareClassics.filter {
                $0.collectorRarity == .rare && categories.contains($0.category)
            }
            let isRareClassicListing = !classicCandidates.isEmpty && abs(index + turn * 17).isMultiple(of: 41)
            let model: VehicleCatalogEntry
            if isRareClassicListing {
                model = classicCandidates[abs(index * 7 + turn * 3) % classicCandidates.count]
            } else if let missingCombination,
                      let missingModel = vehicleModelIfAvailable(
                        for: missingCombination.category,
                        origin: missingCombination.origin,
                        seed: index * 43 + turn * 101
                      ) {
                model = missingModel
                lane = auctionLane(for: missingModel)
            } else {
                let normalCategory = categories[(index / 2 + turn) % categories.count]
                let premiumOrigin: VehicleOrigin? = lane == .premium
                    ? ((index % 5) < 3 ? .imported : .domestic)
                    : nil
                model = vehicleModel(
                    for: normalCategory,
                    origin: premiumOrigin,
                    seed: index * 43 + (index / 3) * 17 + turn * 101
                )
            }
            let category = model.category
            let profile = usedVehicleProfile(
                for: model,
                seed: index * 173 + turn * 109 + 31,
                maximumAge: lane == .premium ? 6 : 14
            )
            let pricingDistrict: DistrictKind = lane == .premium ? .downtown : lane == .logistics ? .industrial : .station
            let calculatedMarket = vehicleWholesaleValue(
                modelID: model.id,
                category: category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: profile.quality,
                in: pricingDistrict
            )
            var vehicleState = sourcingVehicleState(
                quality: profile.quality,
                seed: index * 197 + turn * 131,
                faultRate: 0.14
            )
            let faultDiscount = sourcingFaultDiscount(vehicleState.fault)
            let rawMarket = max(18, Int(Double(calculatedMarket) * faultDiscount))
            let market: Int
            let reserve: Int
            if model.isRareClassic {
                market = rawMarket
                reserve = max(28, market * (78 + (index % 13)) / 100)
            } else {
                var retail = DistrictKind.allCases.map {
                    vehicleRetailValue(
                        modelID: model.id,
                        category: category,
                        modelYear: profile.modelYear,
                        mileage: profile.mileage,
                        quality: vehicleState.condition.restoredForRetail.quality,
                        in: $0
                    )
                }.min() ?? category.purchaseCost * 13 / 10
                var repair = estimatedSourcingRepairCost(
                    category: category,
                    fault: vehicleState.fault,
                    condition: vehicleState.condition,
                    storeID: nil
                )
                let fixedCosts = lane.fee + lane.listingPricingShippingAllowance
                let minimumReserve = 10
                let minimumGross = Int((Double(retail) * 0.15).rounded())
                if retail - repair - fixedCosts - minimumReserve < minimumGross {
                    // 安価な車両に重故障を組み合わせると、開始価格まで下げても
                    // 修理費込みで赤字が確定する。検査済みAAの通常枠では、
                    // そのような車両は出品前検査で除外する。
                    vehicleState = (condition: vehicleState.condition.restoredForRetail, fault: .none)
                    retail = DistrictKind.allCases.map {
                        vehicleRetailValue(
                            modelID: model.id,
                            category: category,
                            modelYear: profile.modelYear,
                            mileage: profile.mileage,
                            quality: vehicleState.condition.restoredForRetail.quality,
                            in: $0
                        )
                    }.min() ?? category.purchaseCost * 13 / 10
                    repair = estimatedSourcingRepairCost(
                        category: category,
                        fault: vehicleState.fault,
                        condition: vehicleState.condition,
                        storeID: nil
                    )
                }
                // AAは開始価格なら15〜25%程度の上振れ余地を持たせ、
                // 競り上がった業者間相場では概ね-5〜12%まで振れる。
                let reserveMargin = 0.15 + transactionRoll(
                    seed: index * 229 + turn * 163 + categoryIndex(category) * 19
                ) * 0.10
                let marketMargin = -0.05 + transactionRoll(
                    seed: index * 233 + turn * 167 + categoryIndex(category) * 23
                ) * 0.17
                let reserveCeiling = max(
                    10,
                    retail
                        - Int((Double(retail) * reserveMargin).rounded())
                        - repair
                        - fixedCosts
                )
                let marketTarget = max(
                    reserveCeiling,
                    retail
                        - Int((Double(retail) * marketMargin).rounded())
                        - repair
                        - fixedCosts
                )
                reserve = reserveCeiling
                market = max(reserve, marketTarget)
            }
            let seller = isRareClassicListing
                ? "コレクター放出・現状渡し"
                : lane == .premium ? "輸入車正規店・下取車" : (index.isMultiple(of: 3) ? "法人リース" : "中古車業者")
            listings.append(AuctionListing(
                id: UUID(),
                lane: lane,
                modelID: model.id,
                category: category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: vehicleState.condition.quality,
                condition: vehicleState.condition,
                fault: vehicleState.fault,
                reservePrice: reserve,
                marketPrice: market,
                seller: seller,
                createdTurn: turn
            ))
            if !model.isRareClassic {
                missing.removeAll { $0.category == category && $0.origin == model.origin }
            }
        }
        auctionListings = listings
    }

    private func auctionLane(for model: VehicleCatalogEntry) -> AuctionLane {
        if model.isRareClassic { return .premium }
        if model.origin == .imported {
            return [.minivan, .pickup].contains(model.category) ? .logistics : .premium
        }
        return switch model.category {
        case .kei, .compact, .minivan: .standard
        case .pickup: .logistics
        case .sedan, .suv, .sports: .premium
        }
    }

    private func auctionLane(for category: VehicleCategory) -> AuctionLane {
        switch category {
        case .kei, .compact, .minivan: .standard
        case .pickup: .logistics
        case .sedan, .suv, .sports: .premium
        }
    }

    private func sourcingVehicleState(
        quality: Double,
        seed: Int,
        faultRate: Double
    ) -> (condition: VehicleConditionProfile, fault: MechanicalFaultSeverity) {
        let base = min(94, max(32, Int((quality * 100).rounded())))
        let hasFault = transactionRoll(seed: seed + 17) < faultRate
        let fault: MechanicalFaultSeverity
        if hasFault {
            let roll = transactionRoll(seed: seed + 23)
            fault = roll < 0.18 ? .immobile : (roll < 0.50 ? .major : .minor)
        } else {
            fault = .none
        }
        let condition = VehicleConditionProfile(
            exterior: max(25, base - Int(transactionRoll(seed: seed + 29) * 12)),
            interior: max(25, base - Int(transactionRoll(seed: seed + 31) * 10)),
            mechanical: max(15, base - fault.requiredWork * 8)
        )
        return (condition, fault)
    }

    private func sourcingFaultDiscount(_ fault: MechanicalFaultSeverity) -> Double {
        switch fault {
        case .none: 1
        case .minor: 0.78
        case .major: 0.48
        case .immobile: 0.25
        }
    }

    private func generateNetworkAuctionListings() {
        let targetCount = 144
        var listings = turn > 0 ? [] : networkAuctionListings
        listings.reserveCapacity(targetCount)
        var missing = availableListingCombinations.filter { combination in
            !listings.contains {
                $0.category == combination.category
                    && VehicleCatalog.entry(id: $0.modelID)?.origin == combination.origin
            }
        }
        while listings.count < targetCount {
            let index = listings.count + turn * 7
            let missingCombination = missing.first
            let category = missingCombination?.category
                ?? VehicleCategory.allCases[(index * 5 + turn) % VehicleCategory.allCases.count]
            let model = vehicleModel(
                for: category,
                origin: missingCombination?.origin,
                seed: index * 73 + turn * 149
            )
            let profile = usedVehicleProfile(
                for: model,
                seed: index * 181 + turn * 127 + 47,
                maximumAge: 16
            )
            let kind: NetworkAuctionListingKind = index.isMultiple(of: 4) ? .opportunity : .flowStock
            var vehicleState = sourcingVehicleState(
                quality: profile.quality,
                seed: index * 211 + turn * 157,
                faultRate: kind == .flowStock ? 0.08 : 0.36
            )
            if kind == .flowStock {
                vehicleState = (condition: vehicleState.condition.restoredForRetail, fault: .none)
            }
            let premiumShipping = model.origin == .imported || category == .pickup
            let fee = 9
            let shippingCost = premiumShipping ? 6 : 4
            let listingPricingShippingAllowance = premiumShipping ? 18 : 12
            let cleanRetail = DistrictKind.allCases.map {
                vehicleRetailValue(
                    modelID: model.id,
                    category: category,
                    modelYear: profile.modelYear,
                    mileage: profile.mileage,
                    quality: vehicleState.condition.restoredForRetail.quality,
                    in: $0
                )
            }.min() ?? category.purchaseCost * 13 / 10
            // 流通補充枠は検査済みで、最安地域の想定小売に対して2〜10%の粗利を残す。
            // 機会枠は従来どおり状態リスクと上振れ余地を併せ持つ。
            let reserveMargin = kind == .flowStock
                ? 0.02 + transactionRoll(seed: index * 239 + turn * 173) * 0.08
                : 0.12 + transactionRoll(seed: index * 239 + turn * 173 + categoryIndex(category) * 29) * 0.13
            let marketMargin = kind == .flowStock
                ? reserveMargin
                : transactionRoll(seed: index * 241 + turn * 179 + categoryIndex(category) * 31) * 0.12
            let pricingShippingCost = kind == .flowStock
                ? shippingCost
                : listingPricingShippingAllowance
            let pricingRepairCost = kind == .flowStock
                ? estimatedSourcingRepairCost(
                    category: category,
                    fault: vehicleState.fault,
                    condition: vehicleState.condition,
                    storeID: nil
                )
                : 0
            let reserveTarget = cleanRetail
                - Int((Double(cleanRetail) * reserveMargin).rounded())
                - pricingRepairCost
                - fee
                - pricingShippingCost
            let marketTarget = cleanRetail
                - Int((Double(cleanRetail) * marketMargin).rounded())
                - pricingRepairCost
                - fee
                - pricingShippingCost
            let reserve = max(10, reserveTarget)
            let market = max(reserve, marketTarget)
            listings.append(NetworkAuctionListing(
                id: UUID(),
                modelID: model.id,
                category: category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: vehicleState.condition.quality,
                condition: vehicleState.condition,
                fault: vehicleState.fault,
                reservePrice: reserve,
                marketPrice: market,
                seller: kind == .flowStock ? "全国流通センター・検査済" : "全国整備工場・現状車",
                fee: fee,
                shippingCost: shippingCost,
                shippingWeeks: 1,
                kind: kind,
                createdTurn: turn
            ))
            missing.removeAll { $0.category == category && $0.origin == model.origin }
        }
        networkAuctionListings = listings
    }

    private func save() {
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

    private func placeCompetitors() {
        let assignments: [(district: DistrictKind, competitorIndex: Int)] = [
            (.downtown, 0), (.station, 1), (.emerging, 2),
            (.suburb, 2), (.industrial, 0), (.highway, 1)
        ]
        for assignment in assignments {
            guard competitors.indices.contains(assignment.competitorIndex) else { continue }
            let candidates = plots.filter {
                $0.district == assignment.district
                    && $0.development == nil
                    && $0.structure != .vacant
                    && isAvailable($0.occupant)
            }
            guard let candidate = candidates.max(by: { lhs, rhs in
                let lhsScore = lhs.visibility * 0.30 + lhs.access * 0.30 + lhs.traffic * 0.40
                let rhsScore = rhs.visibility * 0.30 + rhs.access * 0.30 + rhs.traffic * 0.40
                if lhsScore == rhsScore { return lhs.id > rhs.id }
                return lhsScore < rhsScore
            }),
                  let plotIndex = plots.firstIndex(where: { $0.id == candidate.id }) else { continue }
            let company = competitors[assignment.competitorIndex]
            competitors[assignment.competitorIndex].branches.append(initialCompetitorBranch(plotID: candidate.id, competitor: company))
            plots[plotIndex].occupant = .competitor(
                name: competitors[assignment.competitorIndex].name
            )
        }
    }

    private func initialCompetitorBranch(plotID: Int, competitor: Competitor) -> CompetitorBranch {
        let secondary: VehicleCategory
        let purpose: CustomerPurpose
        let priceIndex: Double
        let facilities: Set<StoreFacility>
        switch competitor.name {
        case "バリューオート":
            secondary = .kei; purpose = .general; priceIndex = 0.92; facilities = [.serviceWorkshop]
        case "プレミアモータース":
            secondary = .suv; purpose = .general; priceIndex = 1.15; facilities = [.serviceWorkshop]
        default:
            secondary = .minivan; purpose = .outdoor; priceIndex = 1.03; facilities = [.customWorkshop]
        }
        let buckets = [
            CompetitorInventoryBucket(category: competitor.category, purpose: purpose, count: 7, averageCost: competitor.category.purchaseCost, averageQuality: 0.78, productState: purpose == .outdoor ? .outdoor : .serviced),
            CompetitorInventoryBucket(category: secondary, purpose: purpose, count: 4, averageCost: secondary.purchaseCost, averageQuality: 0.74, productState: .stock)
        ]
        var expertise = BusinessExpertise()
        expertise.add(category: competitor.category, purpose: purpose, source: .auction, points: 18)
        let accepted: Set<VehicleConditionBand> = competitor.name == "バリューオート" ? [.normal, .rough, .faulty] : [.normal, .rough]
        return CompetitorBranch(
            plotID: plotID,
            capacity: 28,
            inventory: buckets,
            priceIndex: priceIndex,
            advertising: competitor.name == "バリューオート" ? 150 : 110,
            reputation: 0.70 + competitor.strength * 0.08,
            facilities: facilities,
            marketPolicy: StoreMarketPolicy(priorityCategories: [competitor.category, secondary], targetPurpose: purpose, acceptedConditions: accepted),
            expertise: expertise,
            lastRevenue: 0,
            lastProfit: 0
        )
    }

    private func nicheCategories(for kind: MarketProductKind) -> [VehicleCategory] {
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

    private func hasFourWeekNicheDemandFloor(
        productKind: MarketProductKind,
        district: DistrictKind
    ) -> Bool {
        switch productKind {
        case .repaired:
            true
        case .workCargo:
            [.industrial, .highway].contains(district)
        case .outdoor:
            [.suburb, .highway].contains(district)
        case .welfare:
            true
        case .mobileSales, .kitchenCar:
            [.downtown, .station, .industrial, .highway].contains(district)
        case .sportTuned:
            [.downtown, .emerging, .highway].contains(district)
        case .standard, .refurbished, .camper, .collector:
            false
        }
    }

    private func categoryDemandWeight(_ category: VehicleCategory, among categories: [VehicleCategory], in district: DistrictKind) -> Double {
        let weights = categories.map { max(0.08, vehicleDemand($0, in: district)) }
        let total = weights.reduce(0, +)
        guard let index = categories.firstIndex(of: category), total > 0 else { return 0 }
        return weights[index] / total
    }

    private func registerSegmentDemand(_ key: MarketSegmentKey) {
        var record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
        record.demand += 1
        openSegmentWeek[key] = record
    }

    private func registerSegmentUnmet(_ key: MarketSegmentKey) {
        var record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
        record.unmetDemand += 1
        openSegmentWeek[key] = record
    }

    private func registerPlayerSegmentSale(
        storeID: UUID,
        _ key: MarketSegmentKey,
        revenue: Int,
        cost: Int
    ) {
        var record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
        record.playerSales += 1
        record.playerRevenue += revenue
        record.playerCost += cost
        openSegmentWeek[key] = record
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        var records = stores[storeIndex].segmentRecords[key] ?? []
        if let lastIndex = records.indices.last, records[lastIndex].turn == turn {
            records[lastIndex].playerSales += 1
            records[lastIndex].playerRevenue += revenue
            records[lastIndex].playerCost += cost
        } else {
            records.append(SegmentWeekRecord(
                turn: turn,
                playerSales: 1,
                playerRevenue: revenue,
                playerCost: cost
            ))
        }
        stores[storeIndex].segmentRecords[key] = Array(records.suffix(16))
    }

    private func registerCompetitorSegmentSale(
        competitorIndex: Int,
        _ key: MarketSegmentKey,
        revenue: Int,
        cost: Int
    ) {
        var record = openSegmentWeek[key] ?? SegmentWeekRecord(turn: turn)
        record.competitorSales += 1
        record.competitorRevenue += revenue
        record.competitorCost += cost
        openSegmentWeek[key] = record
        guard competitors.indices.contains(competitorIndex) else { return }
        var records = competitors[competitorIndex].segmentRecords[key] ?? []
        if let lastIndex = records.indices.last, records[lastIndex].turn == turn {
            records[lastIndex].competitorSales += 1
            records[lastIndex].competitorRevenue += revenue
            records[lastIndex].competitorCost += cost
        } else {
            records.append(SegmentWeekRecord(
                turn: turn,
                competitorSales: 1,
                competitorRevenue: revenue,
                competitorCost: cost
            ))
        }
        competitors[competitorIndex].segmentRecords[key] = Array(records.suffix(16))
    }

    private func segmentKey(for lead: BuyerLead) -> MarketSegmentKey {
        let district = stores.first(where: { $0.id == lead.storeID })
            .flatMap { plot(id: $0.plotID)?.district } ?? .suburb
        return MarketSegmentKey(
            district: district,
            category: lead.desiredCategory ?? .compact,
            purpose: lead.purpose,
            productKind: lead.desiredProductKind
        )
    }

    private func generateSegmentBuyer(
        district: DistrictKind,
        category: VehicleCategory,
        purpose: CustomerPurpose,
        productKind: MarketProductKind,
        seed: Int
    ) {
        let key = MarketSegmentKey(district: district, category: category, purpose: purpose, productKind: productKind)
        let desiredGrade = requestedSpecialtyGrade(for: key, seed: seed + 263)
        let preference: BuyerVehiclePreference = .category(category)
        let destination = assignedStore(
            in: district,
            buyerPreference: preference,
            buyerPurpose: purpose,
            buyerProductKind: productKind,
            buyerGrade: desiredGrade,
            sellerCategory: nil,
            seed: seed
        )
        guard case .player(let storeID) = destination else {
            registerSegmentDemand(key)
            if case .deferred = destination {
                registerSegmentUnmet(key)
            } else if !competitorHandlesBuyer(category: category, purpose: purpose, productKind: productKind, desiredGrade: desiredGrade, district: district, seed: seed) {
                registerSegmentUnmet(key)
            }
            return
        }
        let lead = makeBuyerLead(
            storeID: storeID,
            preference: preference,
            purpose: purpose,
            productKind: productKind,
            grade: desiredGrade,
            seed: seed
        )
        buyerLeads.append(lead)
        // 広域集客の客は、販売と同じく来店先の地区の需要として数える。
        let marketDistrict = stores.first(where: { $0.id == storeID })
            .flatMap { plot(id: $0.plotID)?.district } ?? district
        registerSegmentDemand(MarketSegmentKey(
            district: marketDistrict, category: category, purpose: purpose, productKind: productKind
        ))
        if let storeIndex = stores.firstIndex(where: { $0.id == storeID }) {
            stores[storeIndex].weeklyBuyerArrivals = stores[storeIndex].buyerArrivalsThisWeek + 1
        }
    }

    private func generateWeeklyCustomerLeads(forceTutorialStoreID: UUID? = nil) {
        buyerLeads.removeAll()
        purchaseCases.removeAll()
        customerCustomizationOrders.removeAll { $0.status == .pending }
        openSegmentWeek = [:]
        for index in stores.indices {
            stores[index].weeklyBuyerArrivals = 0
            stores[index].weeklySellerArrivals = 0
        }

        for (districtIndex, kind) in DistrictKind.allCases.enumerated() {
            let totalBuyerPool = weeklyBuyerPool(in: kind)
            let nicheKinds = MarketProductKind.allCases.filter(\.isNiche)
            let baselineNicheShare = nicheKinds.reduce(0.0) { $0 + baseNicheDemandShare(for: $1, in: kind) }
            let standardCount = max(0, totalBuyerPool - Int((Double(totalBuyerPool) * baselineNicheShare).rounded()))
            for offset in 0..<standardCount {
                let seed = turn * 10_007 + districtIndex * 997 + offset * 61 + 17
                let preference = leadPreference(in: kind, seed: seed + 23)
                let purpose = defaultCustomerPurpose(for: preference.category, seed: seed + 29)
                generateSegmentBuyer(
                    district: kind,
                    category: preference.category ?? .compact,
                    purpose: purpose,
                    productKind: .standard,
                    seed: seed
                )
            }

            for (kindIndex, productKind) in nicheKinds.enumerated() {
                let categories = nicheCategories(for: productKind)
                for (categoryOffset, category) in categories.enumerated() {
                    let purpose = productKind.customerPurpose
                    let key = MarketSegmentKey(district: kind, category: category, purpose: purpose, productKind: productKind)
                    let expected = Double(totalBuyerPool)
                        * baseNicheDemandShare(for: productKind, in: kind)
                        * categoryDemandWeight(category, among: categories, in: kind)
                        * activeTrendMultiplier(for: key)
                    var state = segmentMarkets[key] ?? SegmentMarketState()
                    state.demandCarry += expected
                    let generated = Int(state.demandCarry.rounded(.down))
                    state.demandCarry -= Double(generated)
                    segmentMarkets[key] = state
                    for offset in 0..<generated {
                        let seed = turn * 12_011
                            + districtIndex * 1_103
                            + kindIndex * 149
                            + categoryOffset * 47
                            + offset * 71
                            + simulationSeed
                        generateSegmentBuyer(
                            district: kind,
                            category: category,
                            purpose: purpose,
                            productKind: productKind,
                            seed: seed
                        )
                    }
                }
            }

            for offset in 0..<weeklySellerPool(in: kind) {
                let seed = turn * 11_003 + districtIndex * 1_009 + offset * 67 + 41
                let category = sellerCategory(in: kind, seed: seed + 31)
                let destination = assignedStore(in: kind, buyerPreference: nil, buyerPurpose: nil, buyerProductKind: nil, sellerCategory: category, seed: seed)
                guard case .player(let storeID) = destination else {
                    if case .competitor = destination {
                        competitorHandlesSeller(category: category, district: kind, seed: seed)
                    }
                    continue
                }
                guard
                      let store = stores.first(where: { $0.id == storeID }),
                      let storePlot = plot(id: store.plotID) else { continue }
                purchaseCases.append(makePurchaseCase(storeID: storeID, plot: storePlot, category: category, seed: seed))
                if let storeIndex = stores.firstIndex(where: { $0.id == storeID }) {
                    stores[storeIndex].weeklySellerArrivals = stores[storeIndex].sellerArrivalsThisWeek + 1
                }
            }
        }

        // The service workshop also handles appraisal intake, guaranteeing two
        // additional weekly opportunities on top of its +24% seller attraction.
        for store in stores where store.isOperational && store.facilities.contains(.serviceWorkshop) {
            guard let storeIndex = stores.firstIndex(where: { $0.id == store.id }),
                  let storePlot = plot(id: store.plotID) else { continue }
            var added = 0
            var attempt = 0
            while added < 2 && attempt < 20 {
                let pendingCount = purchaseCases.filter { $0.storeID == store.id }.reduce(0) { $0 + $1.lotCount }
                let freeCapacity = store.type.capacity - store.inventoryCount - incomingCount(for: store.id) - pendingCount
                guard freeCapacity > 0 else { break }
                let seed = turn * 13_019 + store.plotID * 137 + attempt * 73
                attempt += 1
                let category = sellerCategory(in: storePlot.district, seed: seed + 31)
                guard store.marketPolicy.acceptedConditions.contains(sellerConditionBand(seed: seed)) else { continue }
                let item = makePurchaseCase(storeID: store.id, plot: storePlot, category: category, seed: seed)
                purchaseCases.append(item)
                stores[storeIndex].weeklySellerArrivals = stores[storeIndex].sellerArrivalsThisWeek + 1
                added += 1
            }
        }

        generateSpecialtyReferralPurchaseCases()
        generateCustomerCustomizationOrders()
        generateCertifiedSpecialtyDestinationLeads()
        generateReplacementLeads()

        if let storeID = forceTutorialStoreID,
           let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
           let storePlot = plot(id: stores[storeIndex].plotID) {
            let category = recommendedCategories(for: storePlot.district).first ?? .compact
            if !buyerLeads.contains(where: { $0.storeID == storeID }) {
                let purpose = defaultCustomerPurpose(for: category, seed: storePlot.id * 101 + 7)
                let key = MarketSegmentKey(district: storePlot.district, category: category, purpose: purpose, productKind: .standard)
                registerSegmentDemand(key)
                buyerLeads.append(makeBuyerLead(storeID: storeID, preference: .category(category), purpose: purpose, seed: storePlot.id * 101 + 7))
                stores[storeIndex].weeklyBuyerArrivals = stores[storeIndex].buyerArrivalsThisWeek + 1
            }
            if !purchaseCases.contains(where: { $0.storeID == storeID }) {
                purchaseCases.append(makePurchaseCase(storeID: storeID, plot: storePlot, category: category, seed: storePlot.id * 103 + 13))
                stores[storeIndex].weeklySellerArrivals = stores[storeIndex].sellerArrivalsThisWeek + 1
            }
        }
        // 後から来た客の車を競合が買い、先の客に示した店が埋まっていることがある。
        refreshCompetitorPurchaseOffers()
    }

    /// 車検を通さずに買い替える固定客。今の車を下取りに出し、よその店とは見比べない。最初に応対する。
    private func generateReplacementLeads() {
        for index in stores.indices {
            let store = stores[index]
            guard let customers = replacementCustomers[store.id], let plot = plot(id: store.plotID) else { continue }
            for (offset, customer) in customers.enumerated() {
                let seed = turn * 31_013 + store.plotID * 547 + offset * 101
                let category = marketRoll(seed: seed + 3) < 0.70
                    ? customer.category
                    : leadPreference(in: plot.district, seed: seed + 5).category ?? customer.category
                var lead = makeBuyerLead(storeID: store.id, preference: .category(category), seed: seed)
                lead.isReturning = true
                lead.competitorOffer = nil
                lead.tradeInVehicle = tradeInVehicle(of: customer, at: plot, storeID: store.id, seed: seed + 7)
                buyerLeads.insert(lead, at: offset)
                stores[index].weeklyBuyerArrivals += 1
                registerSegmentDemand(segmentKey(for: lead))
            }
        }
        replacementCustomers = [:]
    }

    private func generateCertifiedSpecialtyDestinationLeads() {
        for storeIndex in stores.indices where stores[storeIndex].isOperational {
            let store = stores[storeIndex]
            guard let plot = plot(id: store.plotID) else { continue }
            for shop in SpecialtyShop.allCases where !store.certifiedSpecialties.isDisjoint(with: shop.productKinds) {
                let tier = specialtyProgress(for: store, shop: shop).tier
                guard tier > 0 else { continue }
                let productKind = specialtyProduct(of: shop, at: store)
                let pool = referralModelPool(for: productKind, store: store)
                guard !pool.isEmpty else { continue }
                for offset in 0..<tier {
                    let seed = turn * 29_011
                        + store.plotID * 521
                        + offset * 113
                        + (productKind == .collector ? 17 : 0)
                        + simulationSeed
                    let model = pool[abs(seed) % pool.count]
                    let preference: BuyerVehiclePreference = switch shop {
                    case .classic: .exactModel(model.id)
                    case .sports: detailedBuyerPreference(from: .category(.sports), seed: seed + 23)
                    default: .category(model.category)
                    }
                    let lead = makeBuyerLead(
                        storeID: store.id,
                        preference: preference,
                        purpose: productKind.customerPurpose,
                        productKind: productKind,
                        seed: seed
                    )
                    buyerLeads.append(lead)
                    stores[storeIndex].weeklyBuyerArrivals += 1
                    let key = MarketSegmentKey(
                        district: plot.district,
                        category: model.category,
                        purpose: productKind.customerPurpose,
                        productKind: productKind
                    )
                    registerSegmentDemand(key)
                }
            }
        }
    }

    private func specialtyReferralProduct(for store: Store) -> MarketProductKind? {
        switch store.marketPolicy.targetPurpose {
        case .performance: return .sportTuned
        case .welfare: return .welfare
        case .mobileBusiness: return economicIndex < 0.95 ? .kitchenCar : .mobileSales
        case .camper: return .camper
        case .work, .corporate: return .workCargo
        case .outdoor: return .outdoor
        case .general, .family:
            let restorationExpertise = store.expertise.project(.refurbishment)
                + companyExpertise.project(.refurbishment) * 0.25
            return restorationExpertise >= Double(SpecialtyShop.classicOrderExpertise) ? .collector : nil
        }
    }

    /// 専門店がいま扱う商品。移動販売は景気でキッチンカーと入れ替わる。
    private func specialtyProduct(of shop: SpecialtyShop, at store: Store) -> MarketProductKind {
        specialtyReferralProduct(for: store).flatMap { shop.productKinds.contains($0) ? $0 : nil } ?? shop.productKinds[0]
    }

    private func referralProjectKind(for productKind: MarketProductKind, seed: Int) -> WorkshopProjectKind {
        let roll = transactionRoll(seed: seed + 701)
        return switch productKind {
        case .sportTuned: roll < 0.50 ? .streetTuning : (roll < 0.80 ? .driftTuning : .circuitTuning)
        case .welfare: roll < 0.55 ? .liftSeatConversion : .wheelchairConversion
        case .mobileSales: .mobileSalesConversion
        case .kitchenCar: .kitchenCarConversion
        case .camper: .camperConversion
        case .workCargo: .workConversion
        case .outdoor: .outdoorConversion
        case .collector, .refurbished: .refurbishment
        case .standard: .basicService
        case .repaired: .repair
        }
    }

    private func referralModelPool(for productKind: MarketProductKind, store: Store) -> [VehicleCatalogEntry] {
        let available = VehicleCatalog.available(through: turn)
        let pool: [VehicleCatalogEntry] = switch productKind {
        case .sportTuned: available.filter { $0.isSportTuningBase && !$0.isRareClassic }
        case .welfare: available.filter { [.kei, .compact, .minivan].contains($0.category) && !$0.isRareClassic }
        case .mobileSales, .kitchenCar: available.filter { [.minivan, .pickup].contains($0.category) && !$0.isRareClassic }
        case .camper: available.filter { $0.category == .minivan && !$0.isRareClassic }
        case .workCargo: available.filter { [.minivan, .pickup].contains($0.category) && !$0.isRareClassic }
        case .outdoor: available.filter { [.suv, .pickup, .minivan].contains($0.category) && !$0.isRareClassic }
        case .collector: VehicleCatalog.rareClassics
        case .standard, .repaired, .refurbished: []
        }
        let preferred = pool.filter { store.marketPolicy.priorityCategories.contains($0.category) }
        return preferred.isEmpty ? pool : preferred
    }

    private func generateSpecialtyReferralPurchaseCases() {
        for storeIndex in stores.indices where stores[storeIndex].isOperational {
            let store = stores[storeIndex]
            guard let plot = plot(id: store.plotID),
                  let productKind = specialtyReferralProduct(for: store) else { continue }
            let brandProject = brandProjectKind(for: productKind)
            let hasSpecialtyFacility = brandProject.usesCustomizationBay
                ? store.facilities.contains(.customWorkshop)
                : store.facilities.contains(.serviceWorkshop)
            guard hasSpecialtyFacility,
                  store.employees.contains(where: { $0.assignment == .service }) else { continue }
            let readiness = specialtyReadiness(for: store, productKind: productKind)
            guard readiness >= 0.50 else { continue }
            let certificationTier = specialtyCertificationTier(for: store, productKind: productKind)
            let referralMultiplier = certificationTier > 0 ? certificationTier + 1 : 1
            if productKind == .collector {
                let rareRoll = transactionRoll(seed: turn * 17_417 + store.plotID * 211 + simulationSeed)
                guard rareRoll < min(0.64, 0.16 * Double(referralMultiplier)) else { continue }
            }
            let pool = referralModelPool(for: productKind, store: store)
            guard !pool.isEmpty else { continue }
            let representative = pool[abs(turn * 31 + store.plotID) % pool.count]
            let trendKey = MarketSegmentKey(
                district: plot.district,
                category: representative.category,
                purpose: productKind.customerPurpose,
                productKind: productKind
            )
            let trendLift = max(0, activeTrendMultiplier(for: trendKey) - 1)
            let referralCap = productKind == .collector ? 4 : (productKind == .sportTuned ? 8 : 5)
            let desiredCount = min(
                referralCap,
                max(1, Int((readiness * 4 + trendLift).rounded(.down))) * referralMultiplier
            )
            var added = 0
            var attempt = 0
            while added < desiredCount && attempt < desiredCount * 4 {
                let pending = purchaseCases.filter { $0.storeID == store.id }.reduce(0) { $0 + $1.lotCount }
                guard store.inventoryCount + incomingCount(for: store.id) + pending < store.type.capacity else { break }
                let seed = turn * 19_019 + store.plotID * 313 + attempt * 83 + simulationSeed
                attempt += 1
                guard store.marketPolicy.acceptedConditions.contains(sellerConditionBand(seed: seed)) else { continue }
                let model = pool[abs(seed) % pool.count]
                var project = referralProjectKind(for: productKind, seed: seed)
                // コンパクトカーは車いす仕様にできない。
                if project == .wheelchairConversion, model.category == .compact { project = .liftSeatConversion }
                let key = MarketSegmentKey(
                    district: plot.district,
                    category: model.category,
                    purpose: productKind.customerPurpose,
                    productKind: productKind
                )
                let premium = min(
                    1.24,
                    1.04 + readiness * 0.10
                        + min(0.06, max(0, activeTrendMultiplier(for: key) - 1) * 0.03)
                        + transactionRoll(seed: seed + 719) * 0.04
                )
                purchaseCases.append(makePurchaseCase(
                    storeID: store.id,
                    plot: plot,
                    category: model.category,
                    seed: seed,
                    preferredModel: model,
                    origin: .specialtyReferral,
                    suggestedProjectKind: project,
                    askingPremium: premium
                ))
                stores[storeIndex].weeklySellerArrivals += 1
                added += 1
            }
        }
    }

    private func customizationOrderTerms(
        kind: WorkshopProjectKind,
        grade: SpecialtyProductGrade,
        model: VehicleCatalogEntry,
        store: Store,
        district: DistrictKind
    ) -> (cost: Int, work: Int, revenue: Int) {
        let rateAndWork: (Double, Int) = switch kind {
        case .streetTuning: (0.22, 5)
        case .driftTuning: (0.38, 7)
        case .circuitTuning: (0.55, 9)
        case .liftSeatConversion: (0.22, 5)
        case .wheelchairConversion: (0.40, 8)
        case .mobileSalesConversion: (0.30, 6)
        case .kitchenCarConversion: (0.60, 10)
        case .camperConversion: (0.62, 10)
        case .workConversion: (0.22, 5)
        case .outdoorConversion: (0.18, 4)
        case .refurbishment: (model.isRareClassic ? 0.32 : 0.28, 6)
        case .basicService: (0.06, 1)
        case .repair: (0.18, 3)
        }
        // 旧車は相場の開きが大きいので、作業の見積もりは900万円の車を上限にする。
        let quotedPrice = model.isRareClassic ? min(900, model.referenceRetailPrice) : model.referenceRetailPrice
        let materialCost = max(20, Int(Double(quotedPrice) * rateAndWork.0 * grade.costMultiplier))
        let state = kind.productState ?? .stock
        let productKind = MarketProductKind.resolve(productState: state, isRareClassic: model.isRareClassic)
        let key = MarketSegmentKey(
            district: district,
            category: model.category,
            purpose: state.purpose ?? store.marketPolicy.targetPurpose,
            productKind: productKind
        )
        let readiness = specialtyReadiness(for: store, productKind: productKind)
        let trend = segmentWillingnessFactor(for: key, store: store, productState: state, grade: grade)
        let revenue = max(
            materialCost + 35,
            Int(Double(materialCost) * (1.35 + readiness * 0.50) * trend)
        )
        let baseWork: Int = switch kind {
        case .basicService: 5
        case .repair: 8
        case .refurbishment: 20
        case .camperConversion, .circuitTuning, .kitchenCarConversion: 30
        case .workConversion, .streetTuning, .liftSeatConversion: 18
        case .outdoorConversion: 16
        case .driftTuning: 24
        case .wheelchairConversion, .mobileSalesConversion: 22
        }
        let workMultiplier: Double = switch grade {
        case .low: 1.0
        case .middle: 1.5
        case .high: 2.0
        }
        let work = Int((Double(baseWork) * workMultiplier).rounded(.up))
        return (materialCost, work, revenue)
    }

    /// 1週間に届く持ち込み改造の見込み件数。
    private func expectedCustomizationOrders(
        for productKind: MarketProductKind,
        in district: DistrictKind,
        weeklyBuyers: Double,
        readiness: Double,
        trend: Double,
        tier: Int
    ) -> Double {
        let cap = productKind == .collector ? 4.0 : (productKind == .sportTuned ? 6.0 : 3.0)
        return min(
            cap,
            0.35 + weeklyBuyers
                * max(0.018, baseNicheDemandShare(for: productKind, in: district))
                * readiness
                * trend
                * 0.75
                * Double(tier + 1)
        )
    }

    private func drawCustomizationOrder(
        for productKind: MarketProductKind,
        from pool: [VehicleCatalogEntry],
        store: Store,
        district: DistrictKind,
        seed: Int
    ) -> (model: VehicleCatalogEntry, kind: WorkshopProjectKind, grade: SpecialtyProductGrade, terms: (cost: Int, work: Int, revenue: Int)) {
        let model = pool[abs(seed) % pool.count]
        let kind = referralProjectKind(for: productKind, seed: seed)
        let key = MarketSegmentKey(
            district: district,
            category: model.category,
            purpose: productKind.customerPurpose,
            productKind: productKind
        )
        let grade = requestedSpecialtyGrade(for: key, seed: seed + 809) ?? .low
        return (model, kind, grade, customizationOrderTerms(kind: kind, grade: grade, model: model, store: store, district: district))
    }

    private func generateCustomerCustomizationOrders() {
        for store in stores where store.isOperational
            && store.employees.contains(where: { $0.assignment == .service }) {
            guard let plot = plot(id: store.plotID),
                  let productKind = specialtyReferralProduct(for: store) else { continue }
            let requiredFacility: StoreFacility = productKind == .collector ? .serviceWorkshop : .customWorkshop
            guard store.facilities.contains(requiredFacility) else { continue }
            let readiness = specialtyReadiness(for: store, productKind: productKind)
            guard readiness >= 0.50 else { continue }
            let pool = referralModelPool(for: productKind, store: store)
            guard !pool.isEmpty else { continue }
            let representative = pool[abs(turn * 47 + store.plotID) % pool.count]
            let key = MarketSegmentKey(
                district: plot.district,
                category: representative.category,
                purpose: productKind.customerPurpose,
                productKind: productKind
            )
            let expected = expectedCustomizationOrders(
                for: productKind,
                in: plot.district,
                weeklyBuyers: Double(weeklyBuyerPool(in: plot.district)),
                readiness: readiness,
                trend: activeTrendMultiplier(for: key),
                tier: specialtyCertificationTier(for: store, productKind: productKind)
            )
            let whole = Int(expected.rounded(.down))
            let fractional = expected - Double(whole)
            let extra = transactionRoll(seed: turn * 23_021 + store.plotID * 419 + simulationSeed) < fractional ? 1 : 0
            let count = whole + extra
            for offset in 0..<count {
                let seed = turn * 23_123 + store.plotID * 431 + offset * 97 + simulationSeed
                let (model, kind, grade, terms) = drawCustomizationOrder(
                    for: productKind, from: pool, store: store, district: plot.district, seed: seed
                )
                customerCustomizationOrders.append(CustomerCustomizationOrder(
                    id: UUID(),
                    storeID: store.id,
                    modelID: model.id,
                    category: model.category,
                    kind: kind,
                    grade: grade,
                    quotedRevenue: terms.revenue,
                    materialCost: terms.cost,
                    requiredWork: terms.work,
                    remainingWork: terms.work,
                    generatedTurn: turn,
                    expiresTurn: turn + 1,
                    startedTurn: nil,
                    priority: 1,
                    status: .pending
                ))
            }
        }
    }

    private enum VisitDestination {
        case player(UUID)
        case competitor
        case deferred
    }

    private func assignedStore(
        in kind: DistrictKind,
        buyerPreference: BuyerVehiclePreference?,
        buyerPurpose: CustomerPurpose?,
        buyerProductKind: MarketProductKind?,
        buyerGrade: SpecialtyProductGrade? = nil,
        sellerCategory: VehicleCategory?,
        seed: Int
    ) -> VisitDestination {
        let forSeller = sellerCategory != nil
        var choices: [(destination: VisitDestination, weight: Double)] = []
        for store in stores where store.isOperational {
            guard let entrant = marketEntrant(store) else { continue }
            let storePlot = entrant.plot
            let weight: Double
            if forSeller {
                guard storePlot.district == kind else { continue }
                let freeCapacity = store.type.capacity - store.inventoryCount - incomingCount(for: store.id)
                guard freeCapacity > 0 else { continue }
                guard store.marketPolicy.acceptedConditions.contains(sellerConditionBand(seed: seed)) else { continue }
                let location = storePlot.visibility * storePlot.access * storePlot.traffic
                let marketing = advertisingAttractionFactor(store.advertising)
                    * employeeMarketingEfficiency(for: store.id, buyers: false)
                weight = max(
                    0.05,
                    store.reputation * location * marketing * (0.8 + store.serviceAllocation * 0.4)
                        * store.customerReviewAttraction(for: .seller)
                        * sellerAttractionFactor(for: store, category: sellerCategory ?? .compact)
                )
            } else {
                let visit = visitWeight(of: entrant, in: kind)
                guard visit > 0 else { continue }
                let desiredCategory = buyerPreference?.category
                let matchingInventory = store.inventory.reduce(0) { total, batch in
                    guard batch.count > 0, !batch.isInWorkshop, !batch.isReserved,
                          desiredCategory == nil || batch.category == desiredCategory,
                          buyerProductKind == nil || marketProductMatches(actual: marketProductKind(for: batch), desired: buyerProductKind!),
                          gradeMatches(actual: batch.productGrade, desired: buyerGrade) else {
                        return total
                    }
                    return total + batch.count
                }
                let nicheReadiness: Double
                if buyerProductKind?.isNiche == true {
                    let policyFit = store.marketPolicy.targetPurpose == buyerPurpose
                        || store.marketPolicy.priorityCategories.contains(desiredCategory ?? .compact)
                    nicheReadiness = matchingInventory > 0
                        ? 1 + min(0.60, Double(matchingInventory) * 0.16)
                        : (policyFit ? 0.32 : 0.05)
                } else {
                    nicheReadiness = matchingInventory == 0 ? 0.65 : 1.18 + min(0.15, Double(matchingInventory) * 0.03)
                }
                let repositioning = store.marketRepositioningWeeks > 0
                    ? (store.marketRepositioningWeeks == 2 ? 0.60 : 0.80)
                    : 1.0
                let desiredKey = MarketSegmentKey(
                    district: kind,
                    category: desiredCategory ?? .compact,
                    purpose: buyerPurpose ?? .general,
                    productKind: buyerProductKind ?? .standard
                )
                let referral = regionalNicheLeaderKey(for: store) == desiredKey ? 1.10 : 1.0
                let specialtyBrand = specialtyBrandAttractionMultiplier(for: store, key: desiredKey)
                weight = visit
                    * buyerAttractionFactor(for: store, category: desiredCategory, purpose: buyerPurpose)
                    * (store.marketPolicy.targetPurpose == buyerPurpose ? 1.18 : 0.92)
                    * nicheReadiness
                    * repositioning
                    * referral
                    * specialtyBrand
            }
            choices.append((.player(store.id), weight))
        }
        for competitor in competitors {
            for competitorPlot in competitor.plotIDs.compactMap({ plot(id: $0) }) where competitorPlot.district == kind {
                let weight = forSeller
                    ? competitor.strength * competitorPlot.visibility * competitorPlot.access * competitorPlot.traffic
                    : competitorMarketWeight(competitor, plot: competitorPlot)
                choices.append((.competitor, max(0.05, weight)))
            }
        }
        let total = choices.reduce(deferredVisitWeight) { $0 + $1.weight }
        var cursor = marketRoll(seed: seed) * total
        for choice in choices {
            cursor -= choice.weight
            if cursor < 0 { return choice.destination }
        }
        return .deferred
    }

    private func sellerConditionBand(seed: Int) -> VehicleConditionBand {
        let roll = marketRoll(seed: seed + 149)
        if roll < 0.14 { return .faulty }
        if roll < 0.34 { return .rough }
        return .normal
    }

    @discardableResult
    private func competitorHandlesBuyer(
        category: VehicleCategory,
        purpose: CustomerPurpose,
        productKind: MarketProductKind,
        desiredGrade: SpecialtyProductGrade?,
        district: DistrictKind,
        seed: Int
    ) -> Bool {
        let candidates = competitors.indices.flatMap { competitorIndex in
            competitors[competitorIndex].branches.indices.compactMap { branchIndex -> (Int, Int, Int, Double)? in
                let branch = competitors[competitorIndex].branches[branchIndex]
                guard plot(id: branch.plotID)?.district == district,
                      let bucketIndex = branch.inventory.firstIndex(where: {
                          $0.category == category
                              && $0.count > 0
                              && marketProductMatches(actual: $0.marketProductKind, desired: productKind)
                              && gradeMatches(actual: $0.productGrade, desired: desiredGrade)
                      }) else { return nil }
                let bucket = branch.inventory[bucketIndex]
                let purposeFit = bucket.purpose == purpose ? 1.18 : 0.88
                let staffing = min(1.18, 0.78 + Double(branch.workforce.salesStaff) * 0.10)
                let score = purposeFit * branch.reputation * staffing * (1 + Double(branch.advertising) / 600) * (0.85 + competitors[competitorIndex].strength * 0.15)
                return (competitorIndex, branchIndex, bucketIndex, score)
            }
        }
        guard !candidates.isEmpty else { return false }
        let total = candidates.reduce(0.0) { $0 + $1.3 }
        var cursor = transactionRoll(seed: seed + 311) * total
        let selected = candidates.first(where: { candidate in cursor -= candidate.3; return cursor <= 0 }) ?? candidates[0]
        let competitorIndex = selected.0, branchIndex = selected.1, bucketIndex = selected.2
        let bucket = competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex]
        let purposeFactor = bucket.purpose == purpose ? 1.08 : 0.96
        let key = MarketSegmentKey(district: district, category: category, purpose: purpose, productKind: productKind)
        let uncappedPrice = max(25, Int(Double(bucket.averageCost)
            * (1.22 + competitors[competitorIndex].strength * 0.10)
            * competitors[competitorIndex].branches[branchIndex].priceIndex
            * purposeFactor
            * segmentWillingnessFactor(for: key, productState: bucket.productState, grade: bucket.productGrade)))
        let price = bucket.marketProductKind.supportsGrades
            ? min(uncappedPrice, competitorSpecialtyPriceCap(for: bucket))
            : uncappedPrice
        competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].count -= 1
        competitors[competitorIndex].cash += price
        competitors[competitorIndex].branches[branchIndex].currentRevenue += price
        competitors[competitorIndex].branches[branchIndex].currentProfit += price - bucket.averageCost
        competitors[competitorIndex].expertise.add(category: category, purpose: purpose, points: 1)
        registerCompetitorSegmentSale(
            competitorIndex: competitorIndex,
            key,
            revenue: price,
            cost: bucket.averageCost
        )
        return true
    }

    private func competitorHandlesSeller(category: VehicleCategory, district: DistrictKind, seed: Int) {
        let band = sellerConditionBand(seed: seed)
        let candidates = competitors.indices.flatMap { competitorIndex in
            competitors[competitorIndex].branches.indices.compactMap { branchIndex -> (Int, Int, Double)? in
                let branch = competitors[competitorIndex].branches[branchIndex]
                guard plot(id: branch.plotID)?.district == district,
                      branch.inventoryCount < branch.capacity,
                      branch.marketPolicy.acceptedConditions.contains(band) else { return nil }
                let focus = branch.marketPolicy.priorityCategories.contains(category) ? 1.25 : 0.88
                let staffing = min(1.18, 0.80 + Double(branch.workforce.procurementStaff) * 0.12)
                return (competitorIndex, branchIndex, focus * staffing * branch.reputation * Double(competitors[competitorIndex].procurementAbility) / 70)
            }
        }
        guard let selected = candidates.max(by: { $0.2 < $1.2 }) else { return }
        let quality: Double = switch band { case .normal: 0.76; case .rough: 0.58; case .faulty: 0.42 }
        let cost = max(10, Int(Double(category.purchaseCost) * (0.40 + quality * 0.55)))
        guard competitors[selected.0].cash >= cost else { return }
        competitors[selected.0].cash -= cost
        addCompetitorInventory(competitorIndex: selected.0, branchIndex: selected.1, category: category, purpose: .general, count: 1, unitCost: cost, quality: quality, productState: .stock)
        competitors[selected.0].expertise.add(category: category, purpose: .general, source: .storePurchase, points: 1)
    }

    @discardableResult
    private func competitorFulfillsBuyerLead(_ lead: BuyerLead) -> Bool {
        guard let offer = lead.competitorOffer,
              budgetAcceptance(payment: offer.price, lead: lead) > 0,
              let competitorIndex = competitors.firstIndex(where: { $0.id == offer.competitorID }) else { return false }
        for branchIndex in competitors[competitorIndex].branches.indices {
            guard let bucketIndex = competitors[competitorIndex].branches[branchIndex].inventory.firstIndex(where: {
                $0.category == offer.category
                    && $0.count > 0
                    && marketProductMatches(actual: $0.marketProductKind, desired: lead.desiredProductKind)
                    && gradeMatches(actual: $0.productGrade, desired: lead.desiredGrade)
            }) else { continue }
            let cost = competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].averageCost
            competitors[competitorIndex].branches[branchIndex].inventory[bucketIndex].count -= 1
            competitors[competitorIndex].cash += offer.price
            competitors[competitorIndex].branches[branchIndex].currentRevenue += offer.price
            competitors[competitorIndex].branches[branchIndex].currentProfit += offer.price - cost
            competitors[competitorIndex].expertise.add(category: offer.category, purpose: lead.purpose, points: 1)
            let district = plot(id: competitors[competitorIndex].branches[branchIndex].plotID)?.district ?? .suburb
            let key = MarketSegmentKey(district: district, category: offer.category, purpose: lead.purpose, productKind: lead.desiredProductKind)
            registerCompetitorSegmentSale(
                competitorIndex: competitorIndex,
                key,
                revenue: offer.price,
                cost: cost
            )
            return true
        }
        return false
    }

    private func leadCategory(in kind: DistrictKind, seed: Int) -> VehicleCategory {
        guard let district = districts.first(where: { $0.kind == kind }) else { return .compact }
        let weighted = VehicleCategory.allCases.map { category -> (VehicleCategory, Double) in
            let demand = district.demands[category] ?? 0.42
            let economyMultiplier: Double
            switch category {
            case .sedan, .suv, .sports:
                economyMultiplier = min(1.35, max(0.65,
                    1 + (householdPurchasingPowerIndex - 1) + (economicState.consumerConfidenceIndex - 1) * 0.45
                ))
            case .kei, .compact:
                economyMultiplier = min(1.35, max(0.85,
                    1 - (householdPurchasingPowerIndex - 1) * 0.55
                        + max(0, economicState.costPressureIndex - 1) * 0.25
                ))
            case .pickup:
                economyMultiplier = min(1.30, max(0.70,
                    1 + (economicState.realActivityIndex - 1) * 0.75
                        + (economicState.creditAvailabilityIndex - 1) * 0.35
                ))
            case .minivan:
                economyMultiplier = min(1.20, max(0.80,
                    1 + (householdPurchasingPowerIndex - 1) * 0.35
                ))
            }
            let broadDemand = category == .compact ? 1.16 : (category == .kei ? 1.04 : 1.0)
            return (category, max(0.05, demand * economyMultiplier * broadDemand))
        }
        let total = weighted.reduce(0.0) { $0 + $1.1 }
        var cursor = marketRoll(seed: seed) * total
        for (category, weight) in weighted {
            cursor -= weight
            if cursor <= 0 { return category }
        }
        return weighted.last?.0 ?? .compact
    }

    func sellerCategory(in kind: DistrictKind, seed: Int) -> VehicleCategory {
        guard let district = districts.first(where: { $0.kind == kind }) else { return .compact }
        let weighted = VehicleCategory.allCases.map { category in
            let ownershipTurnover: Double
            switch category {
            case .kei: ownershipTurnover = 0.92
            case .compact: ownershipTurnover = 1.0
            case .sedan: ownershipTurnover = 0.86
            case .minivan: ownershipTurnover = 0.98
            case .suv: ownershipTurnover = 0.90
            case .pickup: ownershipTurnover = 0.76
            case .sports: ownershipTurnover = 0.72
            }
            let highIncomeTurnover = [.sedan, .suv, .sports].contains(category)
                ? 0.88 + district.incomeIndex * 0.24
                : 1.0
            let supply = district.supplies[category] ?? 0.58
            let demand = district.demands[category] ?? 0.58
            let balancedAvailability = supply * 0.60 + demand * 0.40
            return (
                category,
                max(0.08, balancedAvailability * ownershipTurnover * highIncomeTurnover)
            )
        }
        let total = weighted.reduce(0.0) { $0 + $1.1 }
        var cursor = marketRoll(seed: seed) * total
        for (category, weight) in weighted {
            cursor -= weight
            if cursor <= 0 { return category }
        }
        return weighted.last?.0 ?? .compact
    }

    private func leadPreference(in kind: DistrictKind, seed: Int) -> BuyerVehiclePreference {
        return .category(leadCategory(in: kind, seed: seed))
    }

    // 店頭・掲載車を見て訪れた客。既存の地域需要の一部だけを振り分け、
    // 予算は店舗の値札ではなく同等車の小売相場で決める。
    private func listingInquiry(
        storeID: UUID, category: VehicleCategory, district: DistrictKind,
        income: Double, purpose: CustomerPurpose?, seed: Int
    ) -> BuyerLead? {
        let opening = max(0, 1 - Double(turn) / 48)
        let localDemand = vehicleDemand(category, in: district)
        let inquiryRate = 0.23 + 0.10 * opening + max(0, localDemand - 0.85) * 0.08
        guard marketRoll(seed: seed + 821) < min(0.42, inquiryRate),
              let store = stores.first(where: { $0.id == storeID }) else { return nil }
        let options = store.inventory.filter {
            $0.category == category && !$0.isInWorkshop && !$0.isReserved && $0.count > 0
                && marketProductMatches(actual: marketProductKind(for: $0), desired: .standard)
                && $0.fault != .immobile && $0.fault != .major
        }
        guard !options.isEmpty else { return nil }
        let unit = options[Int(marketRoll(seed: seed + 823) * Double(options.count))]
        let retail = vehicleRetailValue(modelID: unit.modelID, category: category, modelYear: unit.modelYear,
                                        mileage: unit.mileage, quality: unit.quality, in: district)
        let pricePressure = min(1, Double(category.purchaseCost) * 2.0 / Double(max(1, retail)))
        guard marketRoll(seed: seed + 829) < pricePressure else { return nil }
        let budget = Double(retail) * (0.89 + marketRoll(seed: seed + 839) * 0.27) * income
        let preference: BuyerVehiclePreference = marketRoll(seed: seed + 853) < 0.45 ? .exactModel(unit.modelID) : .category(category)
        let purpose = purpose ?? defaultCustomerPurpose(for: category, seed: seed + 857)
        return BuyerLead(
            id: UUID(), storeID: storeID, preference: preference, budget: max(30, Int(budget)),
            minimumQuality: max(0.65, min(0.90, unit.quality - 0.07 + marketRoll(seed: seed + 859) * 0.10)),
            minimumModelYear: unit.modelYear - Int(marketRoll(seed: seed + 863) * 3),
            maximumMileage: max(10_000, unit.mileage + Int(marketRoll(seed: seed + 877) * 30_000) - 5_000),
            priceSensitivity: 0.85 + marketRoll(seed: seed + 881) * 0.4, generatedTurn: turn,
            purpose: purpose, competitorOffer: bestCompetitorSaleOffer(category: category, purpose: purpose,
                district: district, productKind: .standard, desiredGrade: nil)
        )
    }

    private func makeBuyerLead(
        storeID: UUID,
        preference: BuyerVehiclePreference,
        purpose requestedPurpose: CustomerPurpose? = nil,
        productKind: MarketProductKind = .standard,
        grade requestedGrade: SpecialtyProductGrade? = nil,
        seed: Int
    ) -> BuyerLead {
        let storePlot = stores.first(where: { $0.id == storeID }).flatMap { plot(id: $0.plotID) }
        let localDistrict = storePlot?.district ?? .suburb
        let localIncome = storePlot.map { district(for: $0).incomeIndex } ?? 1.0
        let incomeBudgetFactor = min(1.28, max(0.72,
            1
                + (householdPurchasingPowerIndex - 1) * 0.55
                + (economicState.creditAvailabilityIndex - 1) * 0.25
                + (localIncome - 1) * 0.20
        ))
        if productKind == .standard, let category = preference.category,
           let lead = listingInquiry(storeID: storeID, category: category, district: localDistrict,
                                     income: incomeBudgetFactor, purpose: requestedPurpose, seed: seed) {
            return lead
        }
        let resolvedPreference = productKind == .collector
            ? collectorBuyerPreference(category: preference.category ?? .sports, seed: seed + 401)
            : detailedBuyerPreference(from: preference, seed: seed + 401)
        let budget: Int
        let minimumQuality: Double
        let minimumModelYear: Int
        let maximumMileage: Int
        let priceSensitivity: Double
        switch resolvedPreference {
        case .category(let category):
            let budgetRate = 1.04 + marketRoll(seed: seed + 3) * 0.58
            budget = max(35, Int(Double(category.purchaseCost) * budgetRate * incomeBudgetFactor))
            minimumQuality = 0.72 + marketRoll(seed: seed + 5) * 0.12
            minimumModelYear = year - 7 - Int(marketRoll(seed: seed + 9) * 6)
            maximumMileage = 80_000 + Int(marketRoll(seed: seed + 11) * 7) * 10_000
            priceSensitivity = 0.82 + marketRoll(seed: seed + 7) * 0.36
        case .categoryOrigin(let category, let origin):
            let representative = VehicleCatalog.available(through: turn)
                .filter { $0.category == category && $0.origin == origin && !$0.isRareClassic }
                .max { $0.customerDemandIndex < $1.customerDemandIndex }
            let reference = representative.map {
                vehicleRetailValue(modelID: $0.id, category: category, modelYear: year - 3, mileage: 38_000, quality: 0.84, in: localDistrict)
            } ?? Int(Double(category.purchaseCost) * (origin == .imported ? 2.0 : 1.4))
            budget = max(60, Int(Double(reference) * (0.84 + marketRoll(seed: seed + 3) * 0.28) * incomeBudgetFactor))
            minimumQuality = 0.81 + marketRoll(seed: seed + 5) * 0.07
            minimumModelYear = max(2000, year - 5 - Int(marketRoll(seed: seed + 9) * 4))
            maximumMileage = 45_000 + Int(marketRoll(seed: seed + 11) * 65_000)
            priceSensitivity = 0.76 + marketRoll(seed: seed + 7) * 0.32
        case .maker(let category, let maker):
            let representative = VehicleCatalog.available(through: turn)
                .filter { $0.category == category && $0.maker == maker && !$0.isRareClassic }
                .max { $0.customerDemandIndex < $1.customerDemandIndex }
            let reference = representative.map {
                vehicleRetailValue(modelID: $0.id, category: category, modelYear: year - 2, mileage: 32_000, quality: 0.86, in: localDistrict)
            } ?? Int(Double(category.purchaseCost) * 1.4)
            budget = max(80, Int(Double(reference) * (0.85 + marketRoll(seed: seed + 3) * 0.27) * incomeBudgetFactor))
            minimumQuality = 0.82 + marketRoll(seed: seed + 5) * 0.08
            minimumModelYear = max(2000, year - 3 - Int(marketRoll(seed: seed + 9) * 4))
            maximumMileage = 35_000 + Int(marketRoll(seed: seed + 11) * 55_000)
            priceSensitivity = 0.72 + marketRoll(seed: seed + 7) * 0.30
        case .exactModel(let modelID):
            let model = VehicleCatalog.entry(id: modelID)
            let category = model?.category ?? .sedan
            let reference = model.map {
                vehicleRetailValue(modelID: $0.id, category: category, modelYear: year - 2, mileage: 28_000, quality: 0.88, in: localDistrict)
            } ?? Int(Double(category.purchaseCost) * 1.5)
            budget = max(80, Int(Double(reference) * (0.94 + marketRoll(seed: seed + 3) * 0.24) * incomeBudgetFactor))
            minimumQuality = 0.84 + marketRoll(seed: seed + 5) * 0.06
            // 車名指定の旧車に現行車の年式・走行距離を要求しない。
            let production = model?.classicProductionYears ?? model?.neoClassicSportYears
            let latest = production?.upperBound ?? model.map(lastProductionYear(for:)) ?? year
            let minimum = latest - 2 - Int(marketRoll(seed: seed + 9) * 4)
            minimumModelYear = max(production?.lowerBound ?? 2000, minimum)
            let ageAllowance = min(100_000, max(0, year - latest) * 8_000)
            maximumMileage = 25_000 + ageAllowance + Int(marketRoll(seed: seed + 11) * 50_000)
            priceSensitivity = 0.66 + marketRoll(seed: seed + 7) * 0.28
        case .budgetFirst:
            budget = Int(Double(80 + Int(marketRoll(seed: seed + 3) * 111)) * incomeBudgetFactor)
            minimumQuality = 0.80 + marketRoll(seed: seed + 5) * 0.03
            minimumModelYear = max(2000, year - 15)
            maximumMileage = 180_000
            priceSensitivity = 1.05 + marketRoll(seed: seed + 7) * 0.35
        }
        let forceDemoTradeIn = CommandLine.arguments.contains("-demo-proposal")
        let tradeInVehicle = (turn > 0 || forceDemoTradeIn) && (forceDemoTradeIn || marketRoll(seed: seed + 211) < 0.32)
            ? makeTradeInVehicle(storeID: storeID, seed: seed + 223)
            : nil
        let desiredCategory = resolvedPreference.category
        let purpose = requestedPurpose ?? defaultCustomerPurpose(for: desiredCategory, seed: seed + 257)
        let gradeKey = MarketSegmentKey(
            district: localDistrict,
            category: desiredCategory ?? .compact,
            purpose: purpose,
            productKind: productKind
        )
        let desiredGrade = productKind.supportsGrades
            ? (requestedGrade ?? requestedSpecialtyGrade(for: gradeKey, seed: seed + 263) ?? .low)
            : nil
        let nicheBudgetFactor: Double = switch productKind {
        case .standard: 1
        case .repaired: 1.04
        case .refurbished: 1.08
        case .camper: 1.30
        case .workCargo: 1.22
        case .outdoor: 1.15
        case .collector: 1.32
        case .sportTuned: 1.75
        case .welfare: 1.45
        case .mobileSales: 1.45
        case .kitchenCar: 1.70
        }
        return BuyerLead(
            id: UUID(),
            storeID: storeID,
            preference: resolvedPreference,
            budget: Int(Double(budget) * nicheBudgetFactor * (desiredGrade?.buyerBudgetMultiplier ?? 1)),
            minimumQuality: minimumQuality,
            minimumModelYear: minimumModelYear,
            maximumMileage: maximumMileage,
            priceSensitivity: priceSensitivity,
            generatedTurn: turn,
            tradeInVehicle: tradeInVehicle,
            purpose: purpose,
            desiredProductKind: productKind,
            desiredGrade: desiredGrade,
            competitorOffer: bestCompetitorSaleOffer(
                category: desiredCategory ?? .compact,
                purpose: purpose,
                district: localDistrict,
                productKind: productKind,
                desiredGrade: desiredGrade
            )
        )
    }

    private func collectorBuyerPreference(category: VehicleCategory, seed: Int) -> BuyerVehiclePreference {
        let candidates = VehicleCatalog.rareClassics.filter { $0.category == category }
        let pool = candidates.isEmpty ? VehicleCatalog.rareClassics : candidates
        guard !pool.isEmpty else { return .category(category) }
        return .exactModel(pool[abs(seed) % pool.count].id)
    }

    private func defaultCustomerPurpose(for category: VehicleCategory?, seed: Int) -> CustomerPurpose {
        switch category {
        case .minivan: return marketRoll(seed: seed) < 0.72 ? .family : .camper
        case .suv, .pickup: return marketRoll(seed: seed) < 0.62 ? .outdoor : .family
        case .sedan: return marketRoll(seed: seed) < 0.35 ? .corporate : .general
        case .kei, .compact: return marketRoll(seed: seed) < 0.66 ? .general : .family
        case .sports: return .performance
        case nil: return .general
        }
    }

    private func detailedBuyerPreference(from preference: BuyerVehiclePreference, seed: Int) -> BuyerVehiclePreference {
        guard case .category(let category) = preference else { return preference }
        let target = vehicleModel(for: category, seed: seed)
        let roll = marketRoll(seed: seed + 17)
        if target.origin == .imported {
            // 輸入車は車体カテゴリと独立した希望条件として扱う。
            if roll < 0.45 { return .exactModel(target.id) }
            if roll < 0.75 { return .maker(category: category, maker: target.maker) }
            return .categoryOrigin(category: category, origin: .imported)
        }
        let categoryOnlyShare: Double
        switch category {
        case .kei: categoryOnlyShare = 0.50
        case .compact: categoryOnlyShare = 0.45
        case .sedan: categoryOnlyShare = 0.34
        case .minivan, .suv: categoryOnlyShare = 0.38
        case .pickup: categoryOnlyShare = 0.48
        case .sports: categoryOnlyShare = 0.18
        }
        if roll < categoryOnlyShare { return .category(category) }
        if roll < categoryOnlyShare + 0.34 { return .maker(category: category, maker: target.maker) }
        return .exactModel(target.id)
    }

    private func makeTradeInVehicle(storeID: UUID, seed: Int) -> TradeInVehicle? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let category = sellerCategory(in: plot.district, seed: seed + 3)
        let model = vehicleModel(for: category, seed: seed + 5)
        let profile = usedVehicleProfile(for: model, seed: seed + 7, maximumAge: 14)
        return tradeInVehicle(
            modelID: model.id, category: category, modelYear: profile.modelYear, mileage: profile.mileage,
            quality: profile.quality, at: plot, storeID: storeID, seed: seed
        )
    }

    /// 固定客が乗ってきた車。買ってから1年に8,000kmほど走り、状態も少しずつ下がる。
    private func tradeInVehicle(of customer: ServiceCustomer, at plot: LandPlot, storeID: UUID, seed: Int) -> TradeInVehicle {
        let years = Double(turn - customer.soldTurn) / 48
        return tradeInVehicle(
            modelID: customer.modelID, category: customer.category, modelYear: customer.modelYear,
            mileage: customer.mileage + Int(years * 8_000), quality: customer.quality - years * 0.025,
            at: plot, storeID: storeID, seed: seed
        )
    }

    private func tradeInVehicle(
        modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality: Double,
        at plot: LandPlot, storeID: UUID, seed: Int
    ) -> TradeInVehicle {
        let quality = min(0.90, max(0.50, quality - transactionRoll(seed: seed + 11) * 0.06))
        let conditionScore = Int((quality * 100).rounded())
        let condition = VehicleConditionProfile(
            exterior: conditionScore,
            interior: conditionScore,
            mechanical: conditionScore
        )
        let repairCost = restorationQuote(
            category: category,
            fault: .none,
            condition: condition,
            storeID: storeID
        ).finalCost
        let expectedRetail = vehicleRetailValue(
            modelID: modelID,
            category: category,
            modelYear: modelYear,
            mileage: mileage,
            quality: condition.restoredForRetail.quality,
            in: plot.district
        )
        // 下取りは販売成約を助けるため店舗買取よりやや薄利。
        // 査定額どおりに販売できた場合の想定粗利率を8〜20%に置く。
        let targetMargin = 0.08 + transactionRoll(seed: seed + 13) * 0.12
        let targetAllowance = expectedRetail
            - repairCost
            - Int((Double(expectedRetail) * targetMargin).rounded())
        let allowance = max(20, targetAllowance)
        return TradeInVehicle(
            modelID: modelID,
            category: category,
            modelYear: modelYear,
            mileage: mileage,
            condition: condition,
            appraisedValue: allowance,
            repairCost: repairCost
        )
    }

    private func makePurchaseCase(
        storeID: UUID,
        plot: LandPlot,
        category: VehicleCategory,
        seed: Int,
        preferredModel: VehicleCatalogEntry? = nil,
        origin: PurchaseCaseOrigin = .walkIn,
        suggestedProjectKind: WorkshopProjectKind? = nil,
        askingPremium: Double? = nil
    ) -> PurchaseCase {
        let model = preferredModel ?? vehicleModel(for: category, seed: seed + 5)
        let profile = usedVehicleProfile(for: model, seed: seed + 7, maximumAge: 14)
        let condition = min(91, max(50, Int((profile.quality * 100).rounded())))
        let conditionBand = sellerConditionBand(seed: seed)
        let fault: MechanicalFaultSeverity
        switch conditionBand {
        case .normal:
            fault = marketRoll(seed: seed + 151) < 0.04 ? .minor : .none
        case .rough:
            fault = marketRoll(seed: seed + 151) < 0.45 ? .minor : .none
        case .faulty:
            let roll = marketRoll(seed: seed + 151)
            fault = roll < 0.20 ? .immobile : (roll < 0.58 ? .major : .minor)
        }
        let exterior = max(30, condition - (conditionBand == .rough ? 12 : 3))
        let interior = max(30, condition - (conditionBand == .rough ? 8 : -2))
        let mechanical = max(20, condition - fault.requiredWork * 7)
        let conditionProfile = VehicleConditionProfile(exterior: exterior, interior: interior, mechanical: mechanical)
        let wholesale = vehicleWholesaleValue(modelID: model.id, category: category, modelYear: profile.modelYear, mileage: profile.mileage, quality: Double(condition) / 100.0, in: plot.district)
        let faultDiscount: Double = switch fault { case .none: 1; case .minor: 0.78; case .major: 0.48; case .immobile: 0.25 }
        let askingFactor = askingPremium
            ?? (0.80 + marketRoll(seed: seed + 13) * 0.24)
        var asking = max(12, Int(Double(wholesale) * min(1.24, askingFactor) * faultDiscount))
        let vehicle = InventoryBatch(
            modelID: model.id, category: category, count: 1, averageCost: asking,
            modelYear: profile.modelYear, mileage: profile.mileage, acquiredTurn: turn,
            condition: conditionProfile, fault: fault
        )
        // 旧車は地区によって人気が違う。ほかの車では1になる。
        let marketFactor = specialtyMarketFactor(for: vehicle, in: plot.district)
        let asIsExpectedSale = Int(Double(vehicleRetailValue(
            modelID: model.id,
            category: category,
            modelYear: profile.modelYear,
            mileage: profile.mileage,
            quality: conditionProfile.quality,
            in: plot.district
        )) * marketFactor)
        let standardRestoration = restorationQuote(
            category: category,
            fault: fault,
            condition: conditionProfile,
            storeID: storeID
        )
        let asIsRepair = 0
        let repair = standardRestoration.finalCost
        let expectedSale = Int(Double(vehicleRetailValue(
            modelID: model.id,
            category: category,
            modelYear: profile.modelYear,
            mileage: profile.mileage,
            quality: standardRestoration.targetCondition.quality,
            in: plot.district
        )) * marketFactor)
        if !model.isRareClassic && origin == .walkIn {
            // 売主は店の整備原価を知らない。標準工賃を基準に、強気の希望額も混ぜる。
            let confidentSeller = marketRoll(seed: seed + 19) < 0.15
            let targetMargin = confidentSeller
                ? -0.04 + marketRoll(seed: seed + 17) * 0.10
                : 0.08 + marketRoll(seed: seed + 17) * 0.16
            let normalRepair = standardRestoration.baseCost
            let retailAsk = max(12, expectedSale - normalRepair - Int((Double(expectedSale) * targetMargin).rounded()))
            // 一般の持込客は下取り相場を中心に交渉。強気の売主は小売価格を重視する。
            asking = confidentSeller ? retailAsk : max(12, (asking * 2 + retailAsk) / 3)
        }
        if origin == .specialtyReferral {
            asking = min(asking, Int((Double(wholesale) * 1.24).rounded(.down)))
        }
        let assessment = vehicleAssessment(
            source: .storePurchase,
            condition: conditionProfile,
            fault: fault,
            actualRepairCost: repair,
            storeID: storeID,
            seed: profile.modelYear * 101 + profile.mileage / 100 + categoryIndex(category)
        )
        let appraisalAccuracy = assessment.confidence
        let age = max(0, year - profile.modelYear)
        let issueRate = min(0.24, 0.075 + Double(age) * 0.006 + Double(profile.mileage) / 1_200_000.0)
        let issueRoll = marketRoll(seed: seed + 509)
        let hiddenIssue: VehicleIssueKind?
        if issueRoll < issueRate {
            hiddenIssue = marketRoll(seed: seed + 37) < 0.68 ? .repairedHistory : .odometerRollback
        } else {
            hiddenIssue = nil
        }
        let issueRevealed = hiddenIssue != nil && marketRoll(seed: seed + 41) < Double(appraisalAccuracy) / 100.0
        let faultRevealed = assessment.detectedFault != nil
        let lotCount = stores.first(where: { $0.id == storeID })
            .map { procurementLotSize(for: $0, category: category, seed: seed) } ?? 1
        return PurchaseCase(
            id: UUID(), storeID: storeID, modelID: model.id, category: category,
            lotCount: lotCount,
            modelYear: profile.modelYear,
            mileage: profile.mileage,
            exterior: exterior, interior: interior, mechanical: mechanical,
            askingPrice: asking, appraisedPrice: wholesale, repairCost: repair,
            expectedSalePrice: expectedSale,
            asIsExpectedSalePrice: asIsExpectedSale,
            asIsRepairCost: asIsRepair,
            expectedDays: 20 + Int(marketRoll(seed: seed + 23) * 62),
            demand: district(for: plot).demands[category] ?? 0.72,
            appraisalAccuracy: appraisalAccuracy,
            negotiationAttempts: 0,
            hiddenIssue: hiddenIssue,
            issueRevealed: issueRevealed,
            condition: conditionProfile,
            fault: fault,
            faultRevealed: faultRevealed,
            competitorOffer: bestCompetitorPurchaseOffer(category: category, lotCount: lotCount, wholesale: wholesale, condition: conditionProfile, fault: fault, district: plot.district),
            origin: origin,
            suggestedProjectKind: suggestedProjectKind
        )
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

    static func makeCompetitors() -> [Competitor] {
        [
            Competitor(id: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!, name: "バリューオート", strategy: "低価格・高回転", colorHex: "E46B35", cash: 42_000, plotIDs: [], strength: 1.02, category: .compact),
            Competitor(id: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!, name: "プレミアモータース", strategy: "輸入車と品質保証", colorHex: "7356A8", cash: 58_000, plotIDs: [], strength: 1.15, category: .sedan),
            Competitor(id: UUID(uuidString: "20000000-0000-0000-0000-000000000003")!, name: "ドライブMAX", strategy: "多店舗・大量展示", colorHex: "287DB2", cash: 64_000, plotIDs: [], strength: 1.08, category: .suv)
        ]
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
