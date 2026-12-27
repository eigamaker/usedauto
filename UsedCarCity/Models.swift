import Foundation

enum DistrictKind: String, Codable, CaseIterable, Identifiable {
    case downtown, suburb, station, industrial, emerging, highway
    var id: String { rawValue }

    var name: String {
        switch self {
        case .downtown: "都心商業"
        case .suburb: "一般住宅街"
        case .station: "駅周辺"
        case .industrial: "工業地区"
        case .emerging: "高級住宅街"
        case .highway: "幹線・IC周辺"
        }
    }

    var shortName: String {
        switch self {
        case .downtown: "都心"
        case .suburb: "一般住宅"
        case .station: "駅前"
        case .industrial: "工業"
        case .emerging: "高級住宅"
        case .highway: "幹線IC"
        }
    }

    var symbol: String {
        switch self {
        case .downtown: "building.2.fill"
        case .suburb: "house.and.flag.fill"
        case .station: "tram.fill"
        case .industrial: "gearshape.2.fill"
        case .emerging: "tree.fill"
        case .highway: "road.lanes"
        }
    }
}

/// 創業フローの内部進行。プレイヤーへの案内は `GuideProgress`（浜岡ナオ）が担当し、
/// こちらは「創業地を選んだ／店を建てた」といった段階の記録と、
/// 既存セーブとの互換のために残しています。ケースは削除しないでください。
enum TutorialStep: String, Codable, CaseIterable, Identifiable {
    case chooseLocation
    case buildStore
    case purchaseInventory
    case setPrice
    case runFirstMonth
    case reviewFirstResult
    case completed

    var id: String { rawValue }
}

enum VehicleCategory: String, Codable, CaseIterable, Identifiable {
    case kei, compact, sedan, minivan, suv, sports, pickup
    var id: String { rawValue }

    var name: String {
        switch self {
        case .kei: "軽自動車"
        case .compact: "コンパクト"
        case .sedan: "セダン"
        case .minivan: "ミニバン"
        case .suv: "SUV"
        case .sports: "スポーツカー"
        case .pickup: "ピックアップトラック"
        }
    }

    var icon: String {
        switch self {
        case .pickup: "truck.pickup.side.fill"
        case .sports: "flag.checkered"
        default: "car.side.fill"
        }
    }

    var purchaseCost: Int {
        switch self {
        case .kei: 75
        case .compact: 105
        case .sedan: 220
        case .minivan: 180
        case .suv: 330
        case .sports: 285
        case .pickup: 235
        }
    }

    /// 販売商談・店舗買取・AA入札で車両1案件を扱う基本工数。
    /// 低価格帯を主力にする店舗は、同じ担当者工数で回転数を増やせる。
    var transactionWorkEffort: Int {
        switch self {
        case .kei, .compact: 1
        case .sedan, .minivan, .suv, .sports, .pickup: 2
        }
    }
}

enum VehicleOrigin: String, Codable, CaseIterable, Identifiable, Hashable {
    case domestic
    case imported

    var id: String { rawValue }
    var name: String { self == .domestic ? "国産車" : "輸入車" }
    var shortName: String { self == .domestic ? "国産" : "輸入" }
    var icon: String { self == .domestic ? "building.columns.fill" : "globe.europe.africa.fill" }
}

enum CollectorRarity: String, Codable, CaseIterable, Identifiable, Hashable {
    case rare
    case legendary

    var id: String { rawValue }
    var name: String { self == .rare ? "希少クラシック" : "伝説級クラシック" }
}

enum VehiclePowertrain: String, Codable, CaseIterable, Identifiable, Hashable {
    case gasoline
    case hybrid
    case electric
    case diesel

    var id: String { rawValue }
    var name: String {
        switch self {
        case .gasoline: "ガソリン"
        case .hybrid: "ハイブリッド"
        case .electric: "EV"
        case .diesel: "ディーゼル"
        }
    }
    var icon: String {
        switch self {
        case .gasoline: "fuelpump.fill"
        case .hybrid: "leaf.fill"
        case .electric: "bolt.car.fill"
        case .diesel: "engine.combustion.fill"
        }
    }
}

struct VehicleCatalogEntry: Identifiable, Codable, Hashable {
    let id: String
    let maker: String
    let modelName: String
    let category: VehicleCategory
    let origin: VehicleOrigin
    let baseWholesalePrice: Int
    let referenceRetailPrice: Int
    let qualityBaseline: Double
    let popularity: Double
    let launchTurn: Int
    let powertrain: VehiclePowertrain
    let usedMarketDelayWeeks: Int
    let collectorRarity: CollectorRarity?

    init(id: String, maker: String, modelName: String, category: VehicleCategory, origin: VehicleOrigin = .domestic, baseWholesalePrice: Int, referenceRetailPrice: Int, qualityBaseline: Double, popularity: Double, launchTurn: Int, powertrain: VehiclePowertrain = .gasoline, usedMarketDelayWeeks: Int? = nil, collectorRarity: CollectorRarity? = nil) {
        self.id = id
        self.maker = maker
        self.modelName = modelName
        self.category = category
        self.origin = origin
        self.baseWholesalePrice = baseWholesalePrice
        self.referenceRetailPrice = referenceRetailPrice
        self.qualityBaseline = qualityBaseline
        self.popularity = popularity
        self.launchTurn = launchTurn
        self.powertrain = powertrain
        self.usedMarketDelayWeeks = usedMarketDelayWeeks ?? (launchTurn == 0 ? 0 : 12)
        self.collectorRarity = collectorRarity
    }

    var fullName: String { "\(maker) \(modelName)" }
    var usedMarketTurn: Int { launchTurn + usedMarketDelayWeeks }
    var isEV: Bool { powertrain == .electric }

    /// 輸入車ではメーカー自体の指名力も需要に影響する。
    var marqueAppeal: Double {
        guard origin == .imported else { return 1 }
        return switch maker {
        case "ロッサ": 1.10
        case "ヴォルトラ": 1.06
        case "ノルド": 1.00
        default: 0.96
        }
    }

    var customerDemandIndex: Double { popularity * marqueAppeal }

    /// 1970年以前のオリジナル価値を重視するヴィンテージ市場。
    var classicProductionYears: ClosedRange<Int>? {
        switch id {
        case "aoba-sprint70": 1963...1970
        case "yamato-falconrs": 1965...1970
        case "hokuto-trailclassic": 1960...1969
        case "rossa-stellagt": 1962...1970
        case "yamato-falcon-s20": 1967...1970
        default: nil
        }
    }

    var isRareClassic: Bool { collectorRarity != nil }

    /// 1980〜2000年代の、改造ベースとして価値が高いスポーツ車。
    var neoClassicSportYears: ClosedRange<Int>? {
        switch id {
        case "aoba-razor-s13": 1988...1993
        case "aoba-razor-s15": 1999...2002
        case "yamato-aero-gt": 1986...1991
        case "yamato-aero-z": 1991...2000
        case "seika-comet-r": 1985...1992
        case "hokuto-ridge-rs": 1993...2001
        default: nil
        }
    }

    var isNeoClassicSport: Bool { neoClassicSportYears != nil }
    var isSportTuningBase: Bool {
        category == .sports || isNeoClassicSport
    }

    /// 1.0以上はカスタム市場で特に人気のあるベース車。
    var customAppeal: Double {
        switch id {
        case "aoba-basic", "aoba-basicneo": 1.22
        case "koyo-lino", "koyo-linox", "koyo-linog": 1.04
        case "hokuto-ridge", "hokuto-ridgex", "hokuto-ridgez": 1.30
        case "seika-terra", "seika-terrae": 1.02
        case "hokuto-trail", "hokuto-trailx", "hokuto-trailpro": 1.36
        case "yamato-porter", "yamato-porter2", "yamato-porter3": 0.96
        case "aoba-razor-s13": 1.62
        case "aoba-razor-s15": 1.68
        case "yamato-aero-gt": 1.58
        case "yamato-aero-z": 1.55
        case "seika-comet-r": 1.44
        case "hokuto-ridge-rs": 1.48
        case "aoba-razor-r", "yamato-aero-n", "seika-comet-rs", "hokuto-ridge-s": 1.38
        case "aoba-sprint70": 1.34
        case "yamato-falconrs": 1.48
        case "hokuto-trailclassic": 1.52
        case "rossa-stellagt": 1.42
        default: 0.48
        }
    }

    var isPopularCustomBase: Bool { customAppeal >= 0.85 }
}

enum VehicleCatalog {
    private static let coreModels: [VehicleCatalogEntry] = [
        VehicleCatalogEntry(id: "aoba-pico", maker: "アオバ", modelName: "PICO", category: .kei, baseWholesalePrice: 70, referenceRetailPrice: 98, qualityBaseline: 0.73, popularity: 1.05, launchTurn: 0),
        VehicleCatalogEntry(id: "hoshi-minto", maker: "ホシノ", modelName: "MINTO", category: .kei, baseWholesalePrice: 79, referenceRetailPrice: 112, qualityBaseline: 0.78, popularity: 0.96, launchTurn: 0),
        VehicleCatalogEntry(id: "aoba-basic", maker: "アオバ", modelName: "BASIC", category: .kei, baseWholesalePrice: 48, referenceRetailPrice: 72, qualityBaseline: 0.64, popularity: 1.07, launchTurn: 0),
        VehicleCatalogEntry(id: "aoba-pico2", maker: "アオバ", modelName: "PICO II", category: .kei, baseWholesalePrice: 86, referenceRetailPrice: 124, qualityBaseline: 0.84, popularity: 1.14, launchTurn: 12),
        VehicleCatalogEntry(id: "aoba-pico-e", maker: "アオバ", modelName: "PICO e", category: .kei, baseWholesalePrice: 108, referenceRetailPrice: 158, qualityBaseline: 0.86, popularity: 1.04, launchTurn: 0, powertrain: .electric),

        VehicleCatalogEntry(id: "koyo-lino", maker: "コーヨー", modelName: "LINO", category: .compact, baseWholesalePrice: 98, referenceRetailPrice: 138, qualityBaseline: 0.75, popularity: 1.04, launchTurn: 0, powertrain: .hybrid),
        VehicleCatalogEntry(id: "seika-comet", maker: "セイカ", modelName: "COMET", category: .compact, baseWholesalePrice: 112, referenceRetailPrice: 156, qualityBaseline: 0.81, popularity: 0.98, launchTurn: 0),
        VehicleCatalogEntry(id: "hinode-value", maker: "ヒノデ", modelName: "VALUE", category: .compact, baseWholesalePrice: 56, referenceRetailPrice: 82, qualityBaseline: 0.69, popularity: 0.96, launchTurn: 0),
        VehicleCatalogEntry(id: "aoba-basicneo", maker: "アオバ", modelName: "BASIC NEO", category: .compact, baseWholesalePrice: 63, referenceRetailPrice: 94, qualityBaseline: 0.75, popularity: 1.15, launchTurn: 8),
        VehicleCatalogEntry(id: "koyo-linox", maker: "コーヨー", modelName: "LINO X", category: .compact, baseWholesalePrice: 121, referenceRetailPrice: 172, qualityBaseline: 0.86, popularity: 1.13, launchTurn: 16),

        VehicleCatalogEntry(id: "seika-regal", maker: "セイカ", modelName: "REGAL", category: .sedan, baseWholesalePrice: 205, referenceRetailPrice: 292, qualityBaseline: 0.80, popularity: 1.04, launchTurn: 0, powertrain: .hybrid),
        VehicleCatalogEntry(id: "hinode-salon", maker: "ヒノデ", modelName: "SALON", category: .sedan, baseWholesalePrice: 238, referenceRetailPrice: 342, qualityBaseline: 0.84, popularity: 1.01, launchTurn: 0),

        VehicleCatalogEntry(id: "hinode-familia", maker: "ヒノデ", modelName: "FAMILIA", category: .minivan, baseWholesalePrice: 170, referenceRetailPrice: 238, qualityBaseline: 0.77, popularity: 1.08, launchTurn: 0, powertrain: .hybrid),
        VehicleCatalogEntry(id: "yamato-grandia", maker: "ヤマト", modelName: "GRANDIA", category: .minivan, baseWholesalePrice: 193, referenceRetailPrice: 274, qualityBaseline: 0.83, popularity: 0.96, launchTurn: 0),
        VehicleCatalogEntry(id: "hinode-familia2", maker: "ヒノデ", modelName: "FAMILIA II", category: .minivan, baseWholesalePrice: 206, referenceRetailPrice: 298, qualityBaseline: 0.88, popularity: 1.16, launchTurn: 20),
        VehicleCatalogEntry(id: "hinode-civia-e", maker: "ヒノデ", modelName: "CIVIA e", category: .minivan, baseWholesalePrice: 244, referenceRetailPrice: 356, qualityBaseline: 0.88, popularity: 1.02, launchTurn: 0, powertrain: .electric),

        VehicleCatalogEntry(id: "hokuto-ridge", maker: "ホクト", modelName: "RIDGE", category: .suv, baseWholesalePrice: 280, referenceRetailPrice: 410, qualityBaseline: 0.79, popularity: 1.10, launchTurn: 0),
        VehicleCatalogEntry(id: "seika-terra", maker: "セイカ", modelName: "TERRA", category: .suv, baseWholesalePrice: 360, referenceRetailPrice: 540, qualityBaseline: 0.84, popularity: 1.02, launchTurn: 0, powertrain: .hybrid),
        VehicleCatalogEntry(id: "hokuto-ridgex", maker: "ホクト", modelName: "RIDGE X", category: .suv, baseWholesalePrice: 410, referenceRetailPrice: 600, qualityBaseline: 0.89, popularity: 1.18, launchTurn: 24),
        VehicleCatalogEntry(id: "seika-terra-e1", maker: "セイカ", modelName: "TERRA e", category: .suv, baseWholesalePrice: 430, referenceRetailPrice: 628, qualityBaseline: 0.89, popularity: 1.03, launchTurn: 0, powertrain: .electric),

        VehicleCatalogEntry(id: "nord-velar", maker: "ノルド", modelName: "VELAR", category: .suv, origin: .imported, baseWholesalePrice: 680, referenceRetailPrice: 980, qualityBaseline: 0.84, popularity: 1.04, launchTurn: 0),
        VehicleCatalogEntry(id: "voltra-aurex", maker: "ヴォルトラ", modelName: "AUREX", category: .sedan, origin: .imported, baseWholesalePrice: 780, referenceRetailPrice: 1_180, qualityBaseline: 0.91, popularity: 0.94, launchTurn: 0, powertrain: .electric),
        VehicleCatalogEntry(id: "rossa-luce", maker: "ロッサ", modelName: "LUCE", category: .sedan, origin: .imported, baseWholesalePrice: 720, referenceRetailPrice: 1_080, qualityBaseline: 0.88, popularity: 1.08, launchTurn: 0),
        VehicleCatalogEntry(id: "rossa-stella", maker: "ロッサ", modelName: "STELLA", category: .sports, origin: .imported, baseWholesalePrice: 760, referenceRetailPrice: 1_160, qualityBaseline: 0.86, popularity: 1.12, launchTurn: 0),
        VehicleCatalogEntry(id: "voltra-aurexs", maker: "ヴォルトラ", modelName: "AUREX S", category: .sports, origin: .imported, baseWholesalePrice: 980, referenceRetailPrice: 1_480, qualityBaseline: 0.93, popularity: 1.17, launchTurn: 30, powertrain: .electric, usedMarketDelayWeeks: 16),
        VehicleCatalogEntry(id: "nord-arctic", maker: "ノルド", modelName: "ARCTIC", category: .minivan, origin: .imported, baseWholesalePrice: 420, referenceRetailPrice: 640, qualityBaseline: 0.84, popularity: 1.02, launchTurn: 0),
        VehicleCatalogEntry(id: "voltra-ion", maker: "ヴォルトラ", modelName: "ION", category: .compact, origin: .imported, baseWholesalePrice: 210, referenceRetailPrice: 330, qualityBaseline: 0.87, popularity: 1.03, launchTurn: 0, powertrain: .electric),
        VehicleCatalogEntry(id: "rossa-toro", maker: "ロッサ", modelName: "TORO", category: .pickup, origin: .imported, baseWholesalePrice: 510, referenceRetailPrice: 760, qualityBaseline: 0.82, popularity: 1.00, launchTurn: 0, powertrain: .diesel),

        VehicleCatalogEntry(id: "hokuto-trail", maker: "ホクト", modelName: "TRAIL", category: .pickup, baseWholesalePrice: 225, referenceRetailPrice: 318, qualityBaseline: 0.79, popularity: 1.06, launchTurn: 0),
        VehicleCatalogEntry(id: "yamato-ranger", maker: "ヤマト", modelName: "RANGER", category: .pickup, baseWholesalePrice: 248, referenceRetailPrice: 352, qualityBaseline: 0.82, popularity: 0.98, launchTurn: 0, powertrain: .diesel),
        VehicleCatalogEntry(id: "hokuto-trailx", maker: "ホクト", modelName: "TRAIL X", category: .pickup, baseWholesalePrice: 272, referenceRetailPrice: 392, qualityBaseline: 0.87, popularity: 1.16, launchTurn: 26),

        VehicleCatalogEntry(id: "yamato-porter", maker: "ヤマト", modelName: "PORTER", category: .pickup, baseWholesalePrice: 136, referenceRetailPrice: 188, qualityBaseline: 0.76, popularity: 1.03, launchTurn: 0, powertrain: .diesel),
        VehicleCatalogEntry(id: "koyo-worka", maker: "コーヨー", modelName: "WORKA", category: .minivan, baseWholesalePrice: 154, referenceRetailPrice: 216, qualityBaseline: 0.80, popularity: 0.98, launchTurn: 0, powertrain: .diesel),
        VehicleCatalogEntry(id: "yamato-porter2", maker: "ヤマト", modelName: "PORTER II", category: .pickup, baseWholesalePrice: 168, referenceRetailPrice: 238, qualityBaseline: 0.86, popularity: 1.12, launchTurn: 28),

        // Neo-classic performance cars: plentiful enough to trade, valuable
        // mainly as tuning bases rather than originality-first collectibles.
        VehicleCatalogEntry(id: "aoba-razor-s13", maker: "アオバ", modelName: "RAZOR S13", category: .sports, baseWholesalePrice: 245, referenceRetailPrice: 430, qualityBaseline: 0.58, popularity: 1.18, launchTurn: 0),
        VehicleCatalogEntry(id: "aoba-razor-s15", maker: "アオバ", modelName: "RAZOR S15", category: .sports, baseWholesalePrice: 370, referenceRetailPrice: 620, qualityBaseline: 0.66, popularity: 1.24, launchTurn: 0),
        VehicleCatalogEntry(id: "yamato-aero-gt", maker: "ヤマト", modelName: "AERO GT", category: .sports, baseWholesalePrice: 310, referenceRetailPrice: 540, qualityBaseline: 0.55, popularity: 1.12, launchTurn: 0),
        VehicleCatalogEntry(id: "yamato-aero-z", maker: "ヤマト", modelName: "AERO Z", category: .sports, baseWholesalePrice: 420, referenceRetailPrice: 690, qualityBaseline: 0.62, popularity: 1.16, launchTurn: 0),
        VehicleCatalogEntry(id: "seika-comet-r", maker: "セイカ", modelName: "COMET R", category: .sports, baseWholesalePrice: 205, referenceRetailPrice: 350, qualityBaseline: 0.60, popularity: 1.10, launchTurn: 0),
        VehicleCatalogEntry(id: "hokuto-ridge-rs", maker: "ホクト", modelName: "RIDGE RS", category: .sports, baseWholesalePrice: 355, referenceRetailPrice: 590, qualityBaseline: 0.64, popularity: 1.14, launchTurn: 0),

        // Very rare collector cars. Their prices represent the collector market,
        // not the price when they were new, and they only enter normal play rarely.
        VehicleCatalogEntry(id: "aoba-sprint70", maker: "アオバ", modelName: "SPRINT 70", category: .compact, baseWholesalePrice: 410, referenceRetailPrice: 680, qualityBaseline: 0.55, popularity: 0.58, launchTurn: 0, collectorRarity: .rare),
        VehicleCatalogEntry(id: "yamato-falconrs", maker: "ヤマト", modelName: "FALCON RS", category: .sports, baseWholesalePrice: 720, referenceRetailPrice: 1_180, qualityBaseline: 0.50, popularity: 0.62, launchTurn: 0, collectorRarity: .rare),
        VehicleCatalogEntry(id: "hokuto-trailclassic", maker: "ホクト", modelName: "TRAIL CLASSIC", category: .pickup, baseWholesalePrice: 530, referenceRetailPrice: 860, qualityBaseline: 0.57, popularity: 0.66, launchTurn: 0, collectorRarity: .rare),
        VehicleCatalogEntry(id: "rossa-stellagt", maker: "ロッサ", modelName: "STELLA GT", category: .sports, origin: .imported, baseWholesalePrice: 920, referenceRetailPrice: 1_480, qualityBaseline: 0.49, popularity: 0.60, launchTurn: 0, collectorRarity: .rare),
        VehicleCatalogEntry(id: "yamato-falcon-s20", maker: "ヤマト", modelName: "FALCON S20", category: .sports, baseWholesalePrice: 7_500, referenceRetailPrice: 12_000, qualityBaseline: 0.54, popularity: 0.72, launchTurn: 0, collectorRarity: .legendary),

        // The catalog continues to refresh throughout the ten-year game.
        VehicleCatalogEntry(id: "aoba-pico3", maker: "アオバ", modelName: "PICO III", category: .kei, baseWholesalePrice: 96, referenceRetailPrice: 139, qualityBaseline: 0.88, popularity: 1.16, launchTurn: 52),
        VehicleCatalogEntry(id: "aoba-razor-r", maker: "アオバ", modelName: "RAZOR R", category: .sports, baseWholesalePrice: 405, referenceRetailPrice: 620, qualityBaseline: 0.90, popularity: 1.18, launchTurn: 36),
        VehicleCatalogEntry(id: "koyo-linog", maker: "コーヨー", modelName: "LINO G", category: .compact, baseWholesalePrice: 132, referenceRetailPrice: 188, qualityBaseline: 0.89, popularity: 1.15, launchTurn: 78),
        VehicleCatalogEntry(id: "hinode-familia3", maker: "ヒノデ", modelName: "FAMILIA III", category: .minivan, baseWholesalePrice: 224, referenceRetailPrice: 326, qualityBaseline: 0.90, popularity: 1.17, launchTurn: 104),
        VehicleCatalogEntry(id: "hokuto-ridgez", maker: "ホクト", modelName: "RIDGE Z", category: .suv, baseWholesalePrice: 420, referenceRetailPrice: 610, qualityBaseline: 0.91, popularity: 1.19, launchTurn: 130),
        VehicleCatalogEntry(id: "yamato-aero-n", maker: "ヤマト", modelName: "AERO N", category: .sports, baseWholesalePrice: 520, referenceRetailPrice: 790, qualityBaseline: 0.92, popularity: 1.20, launchTurn: 144),
        VehicleCatalogEntry(id: "nord-velar2", maker: "ノルド", modelName: "VELAR II", category: .suv, origin: .imported, baseWholesalePrice: 820, referenceRetailPrice: 1_220, qualityBaseline: 0.93, popularity: 1.16, launchTurn: 182),
        VehicleCatalogEntry(id: "yamato-ranger2", maker: "ヤマト", modelName: "RANGER II", category: .pickup, baseWholesalePrice: 294, referenceRetailPrice: 426, qualityBaseline: 0.90, popularity: 1.15, launchTurn: 208),
        VehicleCatalogEntry(id: "koyo-worka2", maker: "コーヨー", modelName: "WORKA II", category: .minivan, baseWholesalePrice: 184, referenceRetailPrice: 262, qualityBaseline: 0.89, popularity: 1.14, launchTurn: 234),
        VehicleCatalogEntry(id: "aoba-picoev", maker: "アオバ", modelName: "PICO EV", category: .kei, baseWholesalePrice: 112, referenceRetailPrice: 164, qualityBaseline: 0.91, popularity: 1.18, launchTurn: 260, powertrain: .electric, usedMarketDelayWeeks: 16),
        VehicleCatalogEntry(id: "seika-comet-rs", maker: "セイカ", modelName: "COMET RS", category: .sports, baseWholesalePrice: 590, referenceRetailPrice: 890, qualityBaseline: 0.93, popularity: 1.21, launchTurn: 264, powertrain: .hybrid),
        VehicleCatalogEntry(id: "seika-comet2", maker: "セイカ", modelName: "COMET II", category: .compact, baseWholesalePrice: 146, referenceRetailPrice: 208, qualityBaseline: 0.91, popularity: 1.16, launchTurn: 286),
        VehicleCatalogEntry(id: "hinode-familiaev", maker: "ヒノデ", modelName: "FAMILIA EV", category: .minivan, baseWholesalePrice: 252, referenceRetailPrice: 368, qualityBaseline: 0.93, popularity: 1.18, launchTurn: 312, powertrain: .electric, usedMarketDelayWeeks: 16),
        VehicleCatalogEntry(id: "seika-terrae", maker: "セイカ", modelName: "TERRA E", category: .suv, baseWholesalePrice: 440, referenceRetailPrice: 640, qualityBaseline: 0.93, popularity: 1.18, launchTurn: 338, powertrain: .electric, usedMarketDelayWeeks: 16),
        VehicleCatalogEntry(id: "rossa-luce2", maker: "ロッサ", modelName: "LUCE II", category: .sedan, origin: .imported, baseWholesalePrice: 960, referenceRetailPrice: 1_440, qualityBaseline: 0.94, popularity: 1.17, launchTurn: 390),
        VehicleCatalogEntry(id: "hokuto-ridge-s", maker: "ホクト", modelName: "RIDGE S", category: .sports, baseWholesalePrice: 680, referenceRetailPrice: 1_040, qualityBaseline: 0.94, popularity: 1.22, launchTurn: 384, powertrain: .electric, usedMarketDelayWeeks: 16),
        VehicleCatalogEntry(id: "hokuto-trailpro", maker: "ホクト", modelName: "TRAIL PRO", category: .pickup, baseWholesalePrice: 326, referenceRetailPrice: 472, qualityBaseline: 0.92, popularity: 1.16, launchTurn: 416),
        VehicleCatalogEntry(id: "yamato-porter3", maker: "ヤマト", modelName: "PORTER III", category: .pickup, baseWholesalePrice: 204, referenceRetailPrice: 292, qualityBaseline: 0.91, popularity: 1.15, launchTurn: 442)
    ]

    static let all: [VehicleCatalogEntry] = coreModels + makeAnnualModels()

    private static let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    private static let byCategory = Dictionary(grouping: all, by: \.category)
    private static let launchesByCategory = byCategory.mapValues { entries in
        Dictionary(grouping: entries, by: \.maker).mapValues { $0.map(\.launchTurn).sorted() }
    }

    static func entry(id: String) -> VehicleCatalogEntry? { byID[id] }

    static func laterLaunches(for model: VehicleCatalogEntry) -> ArraySlice<Int> {
        let launches = launchesByCategory[model.category]?[model.maker] ?? []
        return launches.drop(while: { $0 <= model.launchTurn })
    }

    static func newerGenerationCount(for model: VehicleCatalogEntry, through turn: Int) -> Int {
        laterLaunches(for: model).prefix(while: { $0 <= turn }).count
    }

    static func releasedNewCars(through turn: Int) -> [VehicleCatalogEntry] {
        all.filter { $0.launchTurn <= turn }
    }

    static func available(through turn: Int) -> [VehicleCatalogEntry] {
        all.filter { $0.usedMarketTurn <= turn }
    }

    static func available(
        category: VehicleCategory,
        origin: VehicleOrigin? = nil,
        through turn: Int
    ) -> [VehicleCatalogEntry] {
        (byCategory[category] ?? []).filter {
            $0.usedMarketTurn <= turn
                && !$0.isRareClassic
                && (origin == nil || $0.origin == origin)
        }
    }

    static func availableOrigins(
        for category: VehicleCategory,
        through turn: Int
    ) -> Set<VehicleOrigin> {
        Set(available(category: category, through: turn).map(\.origin))
    }

    static let rareClassics = all.filter(\.isRareClassic)

    private struct AnnualLine {
        let makerID: String
        let maker: String
        let names: [String]
        let categories: [VehicleCategory]
        let origin: VehicleOrigin
        let initialPowertrain: VehiclePowertrain
        let electrificationYear: Int
    }

    private static func makeAnnualModels() -> [VehicleCatalogEntry] {
        let lines: [AnnualLine] = [
            AnnualLine(makerID: "aoba", maker: "アオバ", names: ["PICO", "BASIC"], categories: [.kei, .compact], origin: .domestic, initialPowertrain: .gasoline, electrificationYear: 4),
            AnnualLine(makerID: "hoshi", maker: "ホシノ", names: ["MINTO", "LUMI"], categories: [.kei, .compact], origin: .domestic, initialPowertrain: .gasoline, electrificationYear: 5),
            AnnualLine(makerID: "koyo", maker: "コーヨー", names: ["LINO", "WORKA"], categories: [.compact, .minivan], origin: .domestic, initialPowertrain: .hybrid, electrificationYear: 6),
            AnnualLine(makerID: "seika", maker: "セイカ", names: ["COMET", "TERRA", "REGAL"], categories: [.compact, .suv, .sedan], origin: .domestic, initialPowertrain: .hybrid, electrificationYear: 3),
            AnnualLine(makerID: "hinode", maker: "ヒノデ", names: ["FAMILIA", "CIVIA", "SALON"], categories: [.minivan, .compact, .sedan], origin: .domestic, initialPowertrain: .hybrid, electrificationYear: 4),
            AnnualLine(makerID: "hokuto", maker: "ホクト", names: ["RIDGE", "TRAIL"], categories: [.suv, .pickup], origin: .domestic, initialPowertrain: .gasoline, electrificationYear: 7),
            AnnualLine(makerID: "yamato", maker: "ヤマト", names: ["GRANDIA", "RANGER", "PORTER"], categories: [.minivan, .pickup, .sedan], origin: .domestic, initialPowertrain: .diesel, electrificationYear: 6),
            AnnualLine(makerID: "nord", maker: "ノルド", names: ["VELAR", "ARCTIC", "FJORD"], categories: [.suv, .minivan, .pickup], origin: .imported, initialPowertrain: .hybrid, electrificationYear: 3),
            AnnualLine(makerID: "voltra", maker: "ヴォルトラ", names: ["AUREX", "ION", "VOLT"], categories: [.sedan, .compact, .suv], origin: .imported, initialPowertrain: .electric, electrificationYear: 0),
            AnnualLine(makerID: "rossa", maker: "ロッサ", names: ["LUCE", "STELLA"], categories: [.sedan, .sports], origin: .imported, initialPowertrain: .gasoline, electrificationYear: 8)
        ]
        var models: [VehicleCatalogEntry] = []
        for yearIndex in 0..<10 {
            for (makerIndex, line) in lines.enumerated() {
                let category = line.categories[yearIndex % line.categories.count]
                let baseName = line.names[yearIndex % line.names.count]
                let launchTurn = yearIndex * 48 + 2 + makerIndex * 4
                guard launchTurn < 480 else { continue }
                let powertrain: VehiclePowertrain
                if line.initialPowertrain == .electric || yearIndex >= line.electrificationYear {
                    powertrain = .electric
                } else if line.initialPowertrain == .diesel && [.minivan, .pickup].contains(category) {
                    powertrain = .diesel
                } else if yearIndex >= max(1, line.electrificationYear - 3) {
                    powertrain = .hybrid
                } else {
                    powertrain = line.initialPowertrain
                }
                let year = 2026 + yearIndex
                let inflation = 1.0 + Double(yearIndex) * 0.024
                let segmentPremium: Double = line.origin == .imported ? 1.16 : 1.0
                let technologyPremium: Double = powertrain == .electric ? 1.14 : powertrain == .hybrid ? 1.07 : 1.0
                let wholesale = max(45, Int(Double(category.purchaseCost) * 1.06 * inflation * segmentPremium * technologyPremium))
                let retail = Int(Double(wholesale) * (line.origin == .imported ? 1.48 : 1.40))
                let popularity = 0.94 + Double((makerIndex * 7 + yearIndex * 11) % 25) / 100.0
                let delay = 12 + (makerIndex * 3 + yearIndex * 5) % 5 + (powertrain == .electric ? 2 : 0)
                models.append(VehicleCatalogEntry(
                    id: "annual-\(line.makerID)-\(year)",
                    maker: line.maker,
                    modelName: "\(baseName) \(String(year).suffix(2))",
                    category: category,
                    origin: line.origin,
                    baseWholesalePrice: wholesale,
                    referenceRetailPrice: retail,
                    qualityBaseline: min(0.96, 0.84 + Double(yearIndex) * 0.009 + Double(makerIndex % 3) * 0.015),
                    popularity: popularity,
                    launchTurn: launchTurn,
                    powertrain: powertrain,
                    usedMarketDelayWeeks: delay
                ))
            }
        }
        return models
    }
}

enum SaleNegotiationStrategy: String, CaseIterable, Identifiable {
    case holdPrice
    case smallDiscount
    case closeDeal

    var id: String { rawValue }
    var name: String {
        switch self {
        case .holdPrice: "価格を維持"
        case .smallDiscount: "3%値引き"
        case .closeDeal: "7%値引き"
        }
    }
    var detail: String {
        switch self {
        case .holdPrice: "粗利優先・離脱しやすい"
        case .smallDiscount: "粗利と成約率のバランス"
        case .closeDeal: "成約優先・粗利は下がる"
        }
    }

    var discountRate: Double {
        switch self {
        case .holdPrice: GameTuning.Closing.strategyDiscountRate.holdPrice
        case .smallDiscount: GameTuning.Closing.strategyDiscountRate.smallDiscount
        case .closeDeal: GameTuning.Closing.strategyDiscountRate.closeDeal
        }
    }
    var baseCloseChance: Double {
        switch self {
        case .holdPrice: GameTuning.Closing.strategyBaseChance.holdPrice
        case .smallDiscount: GameTuning.Closing.strategyBaseChance.smallDiscount
        case .closeDeal: GameTuning.Closing.strategyBaseChance.closeDeal
        }
    }
}

struct SaleNegotiationResult {
    let succeeded: Bool
    let salePrice: Int
    let grossProfit: Int
    let closeChance: Double
    let tradeInAcquired: Bool
    let tradeInAllowance: Int
    let tradeInRepairCost: Int
    let customerCashSettlement: Int
    let tradeInVehicleName: String?

    init(succeeded: Bool, salePrice: Int, grossProfit: Int, closeChance: Double, tradeInAcquired: Bool = false, tradeInAllowance: Int = 0, tradeInRepairCost: Int = 0, customerCashSettlement: Int = 0, tradeInVehicleName: String? = nil) {
        self.succeeded = succeeded
        self.salePrice = salePrice
        self.grossProfit = grossProfit
        self.closeChance = closeChance
        self.tradeInAcquired = tradeInAcquired
        self.tradeInAllowance = tradeInAllowance
        self.tradeInRepairCost = tradeInRepairCost
        self.customerCashSettlement = customerCashSettlement
        self.tradeInVehicleName = tradeInVehicleName
    }
}

struct TradeInVehicle: Codable, Hashable {
    let modelID: String
    let category: VehicleCategory
    let modelYear: Int
    let mileage: Int
    let condition: VehicleConditionProfile
    let appraisedValue: Int
    let repairCost: Int

    var vehicleName: String {
        VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }

    var quality: Double { condition.quality }
    var conditionScore: Int { condition.score }

    init(modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality: Double, appraisedValue: Int, repairCost: Int) {
        let score = Int((quality * 100).rounded())
        self.init(
            modelID: modelID,
            category: category,
            modelYear: modelYear,
            mileage: mileage,
            condition: VehicleConditionProfile(exterior: score, interior: score, mechanical: score),
            appraisedValue: appraisedValue,
            repairCost: repairCost
        )
    }

    init(modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, condition: VehicleConditionProfile, appraisedValue: Int, repairCost: Int) {
        self.modelID = modelID
        self.category = category
        self.modelYear = modelYear
        self.mileage = mileage
        self.condition = condition
        self.appraisedValue = appraisedValue
        self.repairCost = repairCost
    }
}

struct TradeInSalePreview {
    let salePrice: Int
    let saleGrossProfit: Int
    let allowance: Int
    let repairCost: Int
    let customerCashSettlement: Int
    let expectedTradeInSalePrice: Int
    let expectedTradeInGrossProfit: Int
    let closeChance: Double

    var cashImpact: Int { customerCashSettlement }
    var requiredDealerCash: Int { max(0, -cashImpact) }
}

enum BuyerVehiclePreference: Codable, Hashable {
    case category(VehicleCategory)
    case categoryOrigin(category: VehicleCategory, origin: VehicleOrigin)
    case maker(category: VehicleCategory, maker: String)
    case exactModel(String)
    case budgetFirst

    var name: String {
        switch self {
        case .category(let category): category.name
        case .categoryOrigin(let category, let origin): "\(origin.shortName)・\(category.name)"
        case .maker(_, let maker): "\(maker)指定"
        case .exactModel(let modelID): VehicleCatalog.entry(id: modelID)?.fullName ?? "車種指定"
        case .budgetFirst: "予算優先"
        }
    }

    var icon: String {
        switch self {
        case .category(let category): category.icon
        case .categoryOrigin(let category, _): category.icon
        case .maker(let category, _): category.icon
        case .exactModel(let modelID): VehicleCatalog.entry(id: modelID)?.category.icon ?? "car.side.fill"
        case .budgetFirst: "yensign.circle.fill"
        }
    }

    var customerDescription: String {
        switch self {
        case .category(let category): "\(category.name)を探しているお客様"
        case .categoryOrigin(let category, let origin): "\(origin.name)の\(category.name)を探しているお客様"
        case .maker(let category, let maker): "\(maker)の\(category.name)を指名するお客様"
        case .exactModel(let modelID): "\(VehicleCatalog.entry(id: modelID)?.fullName ?? modelID)を指名するお客様"
        case .budgetFirst: "予算内の車を探しているお客様"
        }
    }

    var category: VehicleCategory? {
        switch self {
        case .category(let category), .categoryOrigin(let category, _), .maker(let category, _): category
        case .exactModel(let modelID): VehicleCatalog.entry(id: modelID)?.category
        case .budgetFirst: nil
        }
    }

    var preferredMaker: String? {
        switch self {
        case .maker(_, let maker): maker
        case .exactModel(let modelID): VehicleCatalog.entry(id: modelID)?.maker
        case .category, .categoryOrigin, .budgetFirst: nil
        }
    }

    var preferredOrigin: VehicleOrigin? {
        switch self {
        case .categoryOrigin(_, let origin): origin
        case .maker(_, let maker):
            VehicleCatalog.all.first(where: { $0.maker == maker })?.origin
        case .exactModel(let modelID):
            VehicleCatalog.entry(id: modelID)?.origin
        case .category, .budgetFirst:
            nil
        }
    }

    var preferredModelID: String? {
        guard case .exactModel(let modelID) = self else { return nil }
        return modelID
    }
}

struct BuyerLead: Identifiable, Codable, Hashable {
    let id: UUID
    let storeID: UUID
    let preference: BuyerVehiclePreference
    let budget: Int
    let minimumQuality: Double
    let minimumModelYear: Int
    let maximumMileage: Int
    let priceSensitivity: Double
    let generatedTurn: Int
    var tradeInVehicle: TradeInVehicle?
    let purpose: CustomerPurpose
    let desiredProductKind: MarketProductKind
    let desiredGrade: SpecialtyProductGrade?
    var competitorOffer: CompetitorOfferBenchmark?
    /// この店で買った車から乗り換える固定客。
    var isReturning = false

    init(id: UUID, storeID: UUID, preference: BuyerVehiclePreference, budget: Int, minimumQuality: Double, minimumModelYear: Int = 0, maximumMileage: Int = .max, priceSensitivity: Double, generatedTurn: Int, tradeInVehicle: TradeInVehicle? = nil, purpose: CustomerPurpose = .general, desiredProductKind: MarketProductKind = .standard, desiredGrade: SpecialtyProductGrade? = nil, competitorOffer: CompetitorOfferBenchmark? = nil) {
        self.id = id
        self.storeID = storeID
        self.preference = preference
        self.budget = budget
        self.minimumQuality = minimumQuality
        self.minimumModelYear = minimumModelYear
        self.maximumMileage = maximumMileage
        self.priceSensitivity = priceSensitivity
        self.generatedTurn = generatedTurn
        self.tradeInVehicle = tradeInVehicle
        self.purpose = purpose
        self.desiredProductKind = desiredProductKind
        self.desiredGrade = desiredGrade
        self.competitorOffer = competitorOffer
    }

    var desiredCategory: VehicleCategory? { preference.category }

    var vehicleRequirementDescription: String {
        let yearText = minimumModelYear > 0 ? "\(minimumModelYear)年式以降" : "年式不問"
        let mileageText = maximumMileage < Int.max ? "走行\(maximumMileage.formatted())km以下" : "走行距離不問"
        let gradeText = desiredGrade.map { "・\($0.name(for: desiredProductKind))以上" } ?? ""
        return "\(yearText)・\(mileageText)・3項目の状態目安\(Int(minimumQuality * 100))以上\(gradeText)"
    }
}

enum PurchaseNegotiationOutcome {
    case purchased(price: Int)
    case rejected(walkedAway: Bool)
    case unavailable
}

struct NationalCity: Identifiable, Hashable {
    let id: String
    let name: String
    let region: String
    let population: Int
    let incomeIndex: Double
    let landPriceIndex: Double
    let competitionIndex: Double
    let growthRate: Double
    let primaryDemand: [VehicleCategory]
    let expansionCost: Int
    let shippingMonths: Int
    let shippingCostPerVehicle: Int
    let mapX: Double
    let mapY: Double

    var marketLabel: String {
        primaryDemand.prefix(2).map(\.name).joined(separator: "・")
    }
}

struct RegionalOperation: Identifiable, Codable, Hashable {
    var cityID: String
    var officeLevel: Int
    var franchiseStores: Int
    var acquiredStores: Int
    var brandStrength: Double
    var advertisingBudget: Int
    var inventory: [InventoryBatch]
    var lastSales: Int
    var lastRevenue: Int
    var lastProfit: Int

    var id: String { cityID }
    var networkStores: Int { franchiseStores + acquiredStores }
    var inventoryCount: Int { inventory.reduce(0) { $0 + $1.count } }

    init(cityID: String, officeLevel: Int = 1) {
        self.cityID = cityID
        self.officeLevel = officeLevel
        franchiseStores = 0
        acquiredStores = 0
        brandStrength = 0.55
        advertisingBudget = 80
        inventory = []
        lastSales = 0
        lastRevenue = 0
        lastProfit = 0
    }
}

struct IntercityShipment: Identifiable, Codable, Hashable {
    let id: UUID
    let sourceStoreID: UUID
    let destinationCityID: String
    let modelID: String
    let category: VehicleCategory
    let count: Int
    let unitCost: Int
    let quality: Double
    let modelYear: Int
    let mileage: Int
    let acquiredTurn: Int
    let vehicleIssue: VehicleIssueRecord?
    var monthsRemaining: Int
}

enum CustomerPurpose: String, Codable, CaseIterable, Identifiable, Hashable {
    case general, family, outdoor, camper, work, corporate, performance, welfare, mobileBusiness
    var id: String { rawValue }
    var name: String {
        switch self {
        case .general: "一般・価格重視"
        case .family: "ファミリー"
        case .outdoor: "アウトドア"
        case .camper: "キャンピング"
        case .work: "職人・配送"
        case .corporate: "法人"
        case .performance: "スポーツ走行"
        case .welfare: "福祉・送迎"
        case .mobileBusiness: "移動販売・開業"
        }
    }
}

enum VehicleConditionBand: String, Codable, CaseIterable, Identifiable, Hashable {
    case normal, rough, faulty
    var id: String { rawValue }
    var name: String {
        switch self {
        case .normal: "通常車"
        case .rough: "要商品化車"
        case .faulty: "故障車"
        }
    }
}

struct StoreMarketPolicy: Codable, Hashable {
    var priorityCategories: Set<VehicleCategory> = []
    var priorityOrigins: Set<VehicleOrigin> = []
    var targetPurpose: CustomerPurpose = .general
    var acceptedConditions: Set<VehicleConditionBand> = [.normal]

    mutating func normalize() {
        if priorityCategories.count > 3 {
            priorityCategories = Set(priorityCategories.sorted { $0.rawValue < $1.rawValue }.prefix(3))
        }
        if acceptedConditions.isEmpty { acceptedConditions = [.normal] }
    }
}

enum StoreFacility: String, Codable, CaseIterable, Identifiable, Hashable {
    case kidsSpace
    case corporateDesk
    case importLounge
    case serviceWorkshop
    case customWorkshop

    var id: String { rawValue }
    var name: String {
        switch self {
        case .kidsSpace: "キッズスペース"
        case .corporateDesk: "法人営業窓口"
        case .importLounge: "輸入車商談ラウンジ"
        case .serviceWorkshop: "整備工場"
        case .customWorkshop: "カスタム工房"
        }
    }
    var icon: String {
        switch self {
        case .kidsSpace: "figure.2.and.child.holdinghands"
        case .corporateDesk: "briefcase.fill"
        case .importLounge: "sparkles"
        case .serviceWorkshop: "wrench.adjustable.fill"
        case .customWorkshop: "wrench.and.screwdriver.fill"
        }
    }
    var summary: String {
        switch self {
        case .kidsSpace: "ファミリー客 +18%／成約率 +8pt"
        case .corporateDesk: "法人・仕事客 +22%／成約率 +7pt／対象の売却客 +42%"
        case .importLounge: "輸入車の売買客 +18%／成約率 +7pt"
        case .serviceWorkshop: "整備ベイ +2／固定客の車検・点検・修理を自社で受ける／買取・下取り客 +24%／機関・故障判定を支援／週の買取受付 +2"
        case .customWorkshop: "カスタムベイ +2。キャンパー・仕事・アウトドア架装の設備費を圧縮"
        }
    }
    var installationCost: Int {
        switch self {
        case .kidsSpace: GameTuning.StoreCosts.facilityInstallationCost.kidsSpace
        case .corporateDesk: GameTuning.StoreCosts.facilityInstallationCost.corporateDesk
        case .importLounge: GameTuning.StoreCosts.facilityInstallationCost.importLounge
        case .serviceWorkshop: GameTuning.StoreCosts.facilityInstallationCost.serviceWorkshop
        case .customWorkshop: GameTuning.StoreCosts.facilityInstallationCost.customWorkshop
        }
    }
    var monthlyCost: Int {
        switch self {
        case .kidsSpace: GameTuning.StoreCosts.facilityMonthlyCost.kidsSpace
        case .corporateDesk: GameTuning.StoreCosts.facilityMonthlyCost.corporateDesk
        case .importLounge: GameTuning.StoreCosts.facilityMonthlyCost.importLounge
        case .serviceWorkshop: GameTuning.StoreCosts.facilityMonthlyCost.serviceWorkshop
        case .customWorkshop: GameTuning.StoreCosts.facilityMonthlyCost.customWorkshop
        }
    }
    var minimumGridCells: Int {
        switch self {
        case .kidsSpace, .corporateDesk, .importLounge, .customWorkshop: 2
        case .serviceWorkshop: 1
        }
    }
    var serviceBays: Int { self == .serviceWorkshop ? 2 : 0 }
    var customizationBays: Int { self == .customWorkshop ? 2 : 0 }
    var workshopBays: Int { serviceBays + customizationBays }
}

enum StoreType: String, Codable, CaseIterable, Identifiable {
    case small, standard, roadside, premium, service
    var id: String { rawValue }
    var name: String {
        switch self {
        case .small: "小型販売店"
        case .standard: "標準店"
        case .roadside: "大型ロードサイド店"
        case .premium: "輸入車ショールーム"
        case .service: "整備併設店"
        }
    }
    var icon: String {
        switch self {
        case .small: "storefront"
        case .standard: "storefront.fill"
        case .roadside: "building.2.crop.circle.fill"
        case .premium: "sparkles.rectangle.stack.fill"
        case .service: "wrench.and.screwdriver.fill"
        }
    }
    var capacity: Int {
        switch self { case .small: 15; case .standard: 35; case .roadside: 70; case .premium: 12; case .service: 30 }
    }
    var buildCost: Int {
        switch self {
        case .small: GameTuning.StoreCosts.buildCost.small
        case .standard: GameTuning.StoreCosts.buildCost.standard
        case .roadside: GameTuning.StoreCosts.buildCost.roadside
        case .premium: GameTuning.StoreCosts.buildCost.premium
        case .service: GameTuning.StoreCosts.buildCost.service
        }
    }
    var monthlyFixedCost: Int {
        switch self {
        case .small: GameTuning.StoreCosts.monthlyFixedCost.small
        case .standard: GameTuning.StoreCosts.monthlyFixedCost.standard
        case .roadside: GameTuning.StoreCosts.monthlyFixedCost.roadside
        case .premium: GameTuning.StoreCosts.monthlyFixedCost.premium
        case .service: GameTuning.StoreCosts.monthlyFixedCost.service
        }
    }
    var constructionMonths: Int {
        switch self {
        case .small: GameTuning.StoreCosts.constructionMonths.small
        case .standard, .premium: GameTuning.StoreCosts.constructionMonths.standardAndPremium
        case .roadside, .service: GameTuning.StoreCosts.constructionMonths.roadsideAndService
        }
    }
    func renovationMonths(from current: StoreType) -> Int {
        max(1, min(2, constructionMonths - (current.constructionMonths > 1 ? 1 : 0)))
    }
    var serviceQuality: Double {
        switch self { case .small: 0.85; case .standard: 1.0; case .roadside: 1.05; case .premium: 1.18; case .service: 1.30 }
    }
    var requiredGridCells: Int {
        switch self {
        case .small, .premium: 1
        case .standard, .service: 2
        case .roadside: 3
        }
    }
    var baseServiceBays: Int { self == .service ? 2 : 0 }
    var baseWorkshopBays: Int { baseServiceBays }

    var footprintName: String { "\(requiredGridCells)セル" }
}

enum AcquisitionMode: String, Codable, CaseIterable, Identifiable {
    case purchase, lease
    var id: String { rawValue }
    var name: String { self == .purchase ? "購入" : "賃借" }
}

enum StoreTrafficLevel: Int, CaseIterable, Equatable {
    case quiet
    case light
    case steady
    case busy
    case packed

    static func from(visitorCount: Int) -> StoreTrafficLevel {
        switch max(0, visitorCount) {
        case 0: .quiet
        case 1...9: .light
        case 10...24: .steady
        case 25...49: .busy
        default: .packed
        }
    }

    var name: String {
        switch self {
        case .quiet: "閑散"
        case .light: "ゆっくり"
        case .steady: "通常"
        case .busy: "にぎわい"
        case .packed: "混雑"
        }
    }

    var icon: String {
        switch self {
        case .quiet: "moon.zzz.fill"
        case .light: "person.fill"
        case .steady: "person.2.fill"
        case .busy: "person.3.fill"
        case .packed: "figure.walk.motion"
        }
    }
}

enum MapLayer: String, CaseIterable, Identifiable {
    case normal, demand, vehicleDemand, price, traffic, competition, growth, profit
    var id: String { rawValue }
    var name: String {
        switch self {
        case .normal: "通常"
        case .demand: "客足・需要"
        case .vehicleDemand: "車種別需要"
        case .price: "土地価格"
        case .traffic: "交通量"
        case .competition: "競合密度"
        case .growth: "人口成長"
        case .profit: "収益予測"
        }
    }
    var icon: String {
        switch self {
        case .normal: "map.fill"
        case .demand: "person.3.fill"
        case .vehicleDemand: "car.side.fill"
        case .price: "yensign.circle.fill"
        case .traffic: "car.2.fill"
        case .competition: "flag.2.crossed.fill"
        case .growth: "chart.line.uptrend.xyaxis"
        case .profit: "chart.bar.fill"
        }
    }
}

struct DevelopmentProject: Codable, Hashable {
    var title: String
    var monthsRemaining: Int
    var populationBoost: Int
    var trafficBoost: Double
}

enum CityEventKind: String, Codable, Hashable {
    case development, competitorEntry, competitorExit, priceWar, competitorAcquisition, landPrice, demand, fuelPrice, economy, storeGrowth, auction, expansion, customerClaim, staffPoaching, milestone

    var icon: String {
        switch self {
        case .development: "building.2.crop.circle.fill"
        case .competitorEntry: "flag.fill"
        case .competitorExit: "door.left.hand.open"
        case .priceWar: "tag.fill"
        case .competitorAcquisition: "building.2.crop.circle.fill"
        case .landPrice: "yensign.arrow.trianglehead.counterclockwise.rotate.90"
        case .demand: "person.3.fill"
        case .fuelPrice: "fuelpump.fill"
        case .economy: "chart.line.uptrend.xyaxis"
        case .storeGrowth: "storefront.fill"
        case .auction: "gavel.fill"
        case .expansion: "globe.asia.australia.fill"
        case .customerClaim: "exclamationmark.bubble.fill"
        case .staffPoaching: "person.crop.circle.badge.minus"
        case .milestone: "trophy.fill"
        }
    }
}

enum EconomicMetricKind: String, Codable, Hashable, CaseIterable, Identifiable {
    case nikkei
    case gasoline
    case usedCarDemand
    case cityLand

    var id: String { rawValue }
}

enum EconomicSeverity: Int, Codable, Hashable, Comparable {
    case normal
    case notable
    case major
    case emergency

    static func < (lhs: EconomicSeverity, rhs: EconomicSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// The shared causal state behind the visible market indicators. Values other
/// than yen and percentages are normalized around 1.0.
struct EconomicState: Codable, Hashable {
    var realActivityIndex: Double = 1.0
    var consumerConfidenceIndex: Double = 1.0
    var creditAvailabilityIndex: Double = 1.0
    var costPressureIndex: Double = 1.0
    var baseInterestRatePercent: Double = 1.0
    var gasolinePrice: Double = 155
    var nikkeiAverage: Double = 60_000
    var usedCarDemandIndex: Double = 1.0

    mutating func clampToGameplayRanges() {
        realActivityIndex = min(1.30, max(0.70, realActivityIndex))
        consumerConfidenceIndex = min(1.35, max(0.65, consumerConfidenceIndex))
        creditAvailabilityIndex = min(1.25, max(0.55, creditAvailabilityIndex))
        costPressureIndex = min(1.45, max(0.80, costPressureIndex))
        baseInterestRatePercent = min(8.0, max(0, baseInterestRatePercent))
        gasolinePrice = min(240, max(95, gasolinePrice))
        nikkeiAverage = min(120_000, max(15_000, nikkeiAverage))
        usedCarDemandIndex = min(1.45, max(0.60, usedCarDemandIndex))
    }
}

struct EconomicWeekRecord: Identifiable, Codable, Hashable {
    var id: Int { turn }
    let turn: Int
    let state: EconomicState
    var cityLandPriceIndex: Double
    let strongestSeverity: EconomicSeverity
    let activeEventIDs: [UUID]
}

enum EconomicEventPhase: String, Codable, Hashable {
    case signal
    case onset
    case acute
    case aftermath
    case recovery
}

enum EconomicEventKind: String, Codable, Hashable, CaseIterable {
    case globalEquityCrash
    case housingCreditCrisis
    case broadEconomicBoom
    case aiInvestmentBoom
    case aiValuationCorrection
    case geopoliticalOilCrisis
    case newCarSupplyShortage
    case exportDemandSurge
    case monetaryTightening
    case monetaryEasing
    case logisticsDisruption
    case regionalFactoryInvestment

    var title: String {
        switch self {
        case .globalEquityCrash: "世界同時株安"
        case .housingCreditCrisis: "住宅信用不安"
        case .broadEconomicBoom: "世界的な景気拡大"
        case .aiInvestmentBoom: "AI・半導体投資特需"
        case .aiValuationCorrection: "AI関連株の評価調整"
        case .geopoliticalOilCrisis: "産油地域の供給危機"
        case .newCarSupplyShortage: "新車供給の長期停滞"
        case .exportDemandSurge: "輸出需要の急拡大"
        case .monetaryTightening: "物価高を受けた金融引き締め"
        case .monetaryEasing: "景気下支えの金融緩和"
        case .logisticsDisruption: "広域物流網の混乱"
        case .regionalFactoryInvestment: "大型工場投資計画"
        }
    }

    var isMajor: Bool {
        switch self {
        case .globalEquityCrash, .housingCreditCrisis, .broadEconomicBoom,
             .aiInvestmentBoom, .aiValuationCorrection, .geopoliticalOilCrisis:
            true
        default:
            false
        }
    }

    var signalWeeks: ClosedRange<Int> {
        switch self {
        case .globalEquityCrash: 0...1
        case .geopoliticalOilCrisis: 0...3
        case .housingCreditCrisis: 4...10
        case .broadEconomicBoom, .aiInvestmentBoom, .aiValuationCorrection: 3...8
        default: 2...6
        }
    }

    var durationWeeks: ClosedRange<Int> {
        switch self {
        case .globalEquityCrash: 6...12
        case .housingCreditCrisis: 36...80
        case .broadEconomicBoom: 24...52
        case .aiInvestmentBoom: 24...60
        case .aiValuationCorrection: 8...24
        case .geopoliticalOilCrisis: 8...24
        case .newCarSupplyShortage: 12...32
        case .regionalFactoryInvestment: 24...52
        default: 8...20
        }
    }

    var cityEventKind: CityEventKind {
        switch self {
        case .geopoliticalOilCrisis, .logisticsDisruption: .fuelPrice
        case .regionalFactoryInvestment: .development
        default: .economy
        }
    }

    var isPositive: Bool {
        switch self {
        case .broadEconomicBoom, .aiInvestmentBoom, .exportDemandSurge,
             .monetaryEasing, .regionalFactoryInvestment:
            true
        default:
            false
        }
    }
}

struct ScheduledEconomicEvent: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: EconomicEventKind
    let startTurn: Int
    let durationWeeks: Int
    let signalStartTurn: Int
    let severity: Double

    init(
        id: UUID = UUID(),
        kind: EconomicEventKind,
        startTurn: Int,
        durationWeeks: Int,
        signalStartTurn: Int,
        severity: Double
    ) {
        self.id = id
        self.kind = kind
        self.startTurn = startTurn
        self.durationWeeks = durationWeeks
        self.signalStartTurn = signalStartTurn
        self.severity = severity
    }
}

struct ActiveEconomicEvent: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: EconomicEventKind
    let startedTurn: Int
    let durationWeeks: Int
    var elapsedWeeks: Int
    let severity: Double

    var remainingWeeks: Int { max(0, durationWeeks - elapsedWeeks) }
    var phase: EconomicEventPhase {
        let progress = Double(elapsedWeeks) / Double(max(1, durationWeeks))
        if elapsedWeeks == 0 { return .onset }
        if progress < 0.35 { return .acute }
        if progress < 0.75 { return .aftermath }
        return .recovery
    }
}

struct EconomicCostMultipliers: Codable, Hashable {
    let logistics: Double
    let storeOverhead: Double
    let repair: Double
    let construction: Double
    let advertising: Double
    let auctionFee: Double

    static let neutral = EconomicCostMultipliers(
        logistics: 1, storeOverhead: 1, repair: 1,
        construction: 1, advertising: 1, auctionFee: 1
    )
}

struct CityEvent: Identifiable, Codable, Hashable {
    let id: UUID
    let turn: Int
    let kind: CityEventKind
    let title: String
    let detail: String
    let district: DistrictKind?
    let plotID: Int?
    let isPositive: Bool

    init(turn: Int, kind: CityEventKind, title: String, detail: String, district: DistrictKind? = nil, plotID: Int? = nil, isPositive: Bool = true) {
        id = UUID()
        self.turn = turn
        self.kind = kind
        self.title = title
        self.detail = detail
        self.district = district
        self.plotID = plotID
        self.isPositive = isPositive
    }
}

struct District: Identifiable, Codable, Hashable {
    let kind: DistrictKind
    var population: Int
    var incomeIndex: Double
    var trafficIndex: Double
    var growthRate: Double
    var competition: Double
    var demands: [VehicleCategory: Double]
    var supplies: [VehicleCategory: Double]
    var id: DistrictKind { kind }
}

enum PlotOccupant: Codable, Hashable {
    case available
    case player(storeID: UUID)
    case competitor(name: String)
    case unavailable
}

enum ParcelStructure: String, Codable, CaseIterable, Hashable {
    case commercial
    case office
    case apartment
    case home
    case villa
    case factory
    case warehouse
    case roadside
    case vacant

    var name: String {
        switch self {
        case .commercial: "商業ビル"
        case .office: "オフィスビル"
        case .apartment: "集合住宅"
        case .home: "一般住宅"
        case .villa: "高級住宅"
        case .factory: "工場"
        case .warehouse: "物流倉庫"
        case .roadside: "ロードサイド店舗"
        case .vacant: "更地"
        }
    }

    var demolitionCost: Int {
        switch self {
        case .home: GameTuning.StoreCosts.demolitionCost.home
        case .villa: GameTuning.StoreCosts.demolitionCost.villa
        case .commercial, .office, .apartment: GameTuning.StoreCosts.demolitionCost.commercialBuilding
        case .warehouse, .roadside: GameTuning.StoreCosts.demolitionCost.warehouseAndRoadside
        case .factory: GameTuning.StoreCosts.demolitionCost.factory
        case .vacant: 0
        }
    }

    var icon: String {
        switch self {
        case .commercial, .roadside: "storefront.fill"
        case .office: "building.2.fill"
        case .apartment: "building.fill"
        case .home, .villa: "house.fill"
        case .factory: "gearshape.2.fill"
        case .warehouse: "shippingbox.fill"
        case .vacant: "square.dashed"
        }
    }
}

/// The visible, current use of a city parcel. Unlike `ParcelStructure`, which
/// records the pre-acquisition structure for pricing and demolition rules,
/// this state follows the parcel through construction, operation, and
/// demolition and is the authority used by the grid renderer.
enum CityParcelUseState: Codable, Hashable {
    case ambientBuilding(assetID: CityAssetID)
    case surfaceParking
    case vacant
    case construction(storeID: UUID, targetAssetID: CityAssetID)
    case playerFacility(storeID: UUID, assetID: CityAssetID)
    case displayParking(storeID: UUID)

    var isVacant: Bool {
        if case .vacant = self { return true }
        return false
    }

    var isUnderConstruction: Bool {
        if case .construction = self { return true }
        return false
    }
}

struct LandPlot: Identifiable, Codable, Hashable {
    let id: Int
    let district: DistrictKind
    let localNumber: Int
    let area: Int
    var visibility: Double
    let access: Double
    let traffic: Double
    /// 週ごとの増減を積み上げる、端数つきの地価と月額賃料。
    var exactPrice: Double
    var exactMonthlyRent: Double
    var growth: Double
    var occupant: PlotOccupant
    var isForLease: Bool
    var isForSale: Bool
    var structure: ParcelStructure
    var currentUse: CityParcelUseState = .vacant
    var lastPriceChange: Double = 0
    var development: DevelopmentProject? = nil

    /// 表示と支払いに使う、1万円単位の地価と月額賃料。
    var price: Int {
        get { Int(exactPrice.rounded()) }
        set { exactPrice = Double(newValue) }
    }
    var monthlyRent: Int {
        get { Int(exactMonthlyRent.rounded()) }
        set { exactMonthlyRent = Double(newValue) }
    }
}

enum VehicleProductState: String, Codable, Hashable {
    case stock
    case serviced
    case repaired
    case refurbished
    case camper
    case workCargo
    case outdoor
    case sportStreet
    case sportDrift
    case sportCircuit
    case welfareLiftSeat
    case welfareWheelchair
    case mobileSales
    case kitchenCar

    static var restored: Self { .refurbished }
    static var custom: Self { .outdoor }

    var name: String {
        switch self {
        case .stock: "ノーマル"
        case .serviced: "基本整備済"
        case .repaired: "修理済"
        case .refurbished: "完全再生"
        case .camper: "キャンピング仕様"
        case .workCargo: "職人・配送仕様"
        case .outdoor: "アウトドア仕様"
        case .sportStreet: "ストリートチューン"
        case .sportDrift: "ドリフト仕様"
        case .sportCircuit: "サーキット仕様"
        case .welfareLiftSeat: "リフトアップシート車"
        case .welfareWheelchair: "車いす仕様車"
        case .mobileSales: "移動販売バン"
        case .kitchenCar: "キッチンカー"
        }
    }

    var purpose: CustomerPurpose? {
        switch self {
        case .camper: .camper
        case .workCargo: .work
        case .outdoor: .outdoor
        case .sportStreet, .sportDrift, .sportCircuit: .performance
        case .welfareLiftSeat, .welfareWheelchair: .welfare
        case .mobileSales, .kitchenCar: .mobileBusiness
        default: nil
        }
    }
}

enum MarketProductKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case standard
    case repaired
    case refurbished
    case camper
    case workCargo
    case outdoor
    case collector
    case sportTuned
    case welfare
    case mobileSales
    case kitchenCar

    var id: String { rawValue }

    var name: String {
        switch self {
        case .standard: "一般中古車"
        case .repaired: "故障車再生"
        case .refurbished: "完全再生"
        case .camper: "キャンピング"
        case .workCargo: "職人・配送"
        case .outdoor: "アウトドア"
        case .collector: "ヴィンテージ・コレクター"
        case .sportTuned: "スポーツチューニング"
        case .welfare: "福祉車両"
        case .mobileSales: "移動販売バン"
        case .kitchenCar: "キッチンカー"
        }
    }

    var isNiche: Bool { self != .standard }

    var supportsGrades: Bool {
        switch self {
        case .camper, .workCargo, .outdoor, .collector, .sportTuned, .welfare, .mobileSales, .kitchenCar:
            true
        case .standard, .repaired, .refurbished:
            false
        }
    }

    var customerPurpose: CustomerPurpose {
        switch self {
        case .camper: .camper
        case .workCargo: .work
        case .outdoor: .outdoor
        case .sportTuned: .performance
        case .welfare: .welfare
        case .mobileSales, .kitchenCar: .mobileBusiness
        case .standard, .repaired, .refurbished, .collector: .general
        }
    }

    static func resolve(productState: VehicleProductState, isRareClassic: Bool) -> Self {
        if isRareClassic { return .collector }
        return switch productState {
        case .stock, .serviced: .standard
        case .repaired: .repaired
        case .refurbished: .refurbished
        case .camper: .camper
        case .workCargo: .workCargo
        case .outdoor: .outdoor
        case .sportStreet, .sportDrift, .sportCircuit: .sportTuned
        case .welfareLiftSeat, .welfareWheelchair: .welfare
        case .mobileSales: .mobileSales
        case .kitchenCar: .kitchenCar
        }
    }
}

enum SpecialtyProductGrade: String, Codable, CaseIterable, Identifiable, Comparable, Hashable {
    case low
    case middle
    case high

    var id: String { rawValue }

    var rank: Int {
        switch self {
        case .low: 0
        case .middle: 1
        case .high: 2
        }
    }

    var costMultiplier: Double {
        switch self {
        case .low: GameTuning.Specialty.gradeCostMultiplier.low
        case .middle: GameTuning.Specialty.gradeCostMultiplier.middle
        case .high: GameTuning.Specialty.gradeCostMultiplier.high
        }
    }

    var priceCeilingMultiplier: Double {
        switch self {
        case .low: GameTuning.Pricing.gradePriceCeilingMultiplier.low
        case .middle: GameTuning.Pricing.gradePriceCeilingMultiplier.middle
        case .high: GameTuning.Pricing.gradePriceCeilingMultiplier.high
        }
    }

    var buyerBudgetMultiplier: Double {
        switch self {
        case .low: 1.0
        case .middle: 1.5
        case .high: 2.2
        }
    }

    var customizationBaseGrossProfitGrowthRate: Double {
        switch self {
        case .low: GameTuning.Pricing.gradeGrossGrowthRate.low
        case .middle: GameTuning.Pricing.gradeGrossGrowthRate.middle
        case .high: GameTuning.Pricing.gradeGrossGrowthRate.high
        }
    }

    var customizationInvestmentMarginRate: Double {
        switch self {
        case .low: GameTuning.Pricing.gradeInvestmentMarginRate.low
        case .middle: GameTuning.Pricing.gradeInvestmentMarginRate.middle
        case .high: GameTuning.Pricing.gradeInvestmentMarginRate.high
        }
    }

    func name(for productKind: MarketProductKind) -> String {
        switch (productKind, self) {
        case (.camper, .low): "ベーシック"
        case (.camper, .middle): "コンフォート"
        case (.camper, .high): "ラグジュアリー"
        case (.outdoor, .low): "トレイル"
        case (.outdoor, .middle): "アドベンチャー"
        case (.outdoor, .high): "エクスペディション"
        case (.sportTuned, .low): "Stage 1"
        case (.sportTuned, .middle): "Stage 2"
        case (.sportTuned, .high): "Stage 3"
        case (.workCargo, .low): "ユーティリティ"
        case (.workCargo, .middle): "プロ"
        case (.workCargo, .high): "ヘビーデューティ"
        case (.welfare, .low): "サポート"
        case (.welfare, .middle): "ケアプラス"
        case (.welfare, .high): "プレミアムケア"
        case (.mobileSales, .low), (.kitchenCar, .low): "スターター"
        case (.mobileSales, .middle), (.kitchenCar, .middle): "ビジネス"
        case (.mobileSales, .high), (.kitchenCar, .high): "フラッグシップ"
        case (.collector, .low): "コンディション再生"
        case (.collector, .middle): "オリジナル準拠レストア"
        case (.collector, .high): "純正フルレストア"
        default:
            switch self {
            case .low: "ロー"
            case .middle: "ミドル"
            case .high: "ハイ"
            }
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

struct MarketSegmentKey: Codable, Hashable, Identifiable {
    let district: DistrictKind
    let category: VehicleCategory
    let purpose: CustomerPurpose
    let productKind: MarketProductKind

    var id: String {
        "\(district.rawValue)|\(category.rawValue)|\(purpose.rawValue)|\(productKind.rawValue)"
    }

    var name: String {
        "\(district.shortName)・\(category.name)・\(productKind.name)"
    }
}

struct SegmentWeekRecord: Codable, Hashable {
    let turn: Int
    var demand: Int = 0
    var playerSales: Int = 0
    var competitorSales: Int = 0
    var unmetDemand: Int = 0
    var playerRevenue: Int = 0
    var playerCost: Int = 0
    var competitorRevenue: Int = 0
    var competitorCost: Int = 0

    var fulfilled: Int { playerSales + competitorSales }
    var totalRevenue: Int { playerRevenue + competitorRevenue }
    var totalCost: Int { playerCost + competitorCost }
    var grossProfit: Int { totalRevenue - totalCost }
    var grossMargin: Double {
        guard totalRevenue > 0 else { return 0 }
        return Double(grossProfit) / Double(totalRevenue)
    }
}

struct SegmentMarketState: Codable, Hashable {
    var demandCarry: Double = 0
    var records: [SegmentWeekRecord] = []
    var blueOceanWeeks: Int = 0

    mutating func append(_ record: SegmentWeekRecord) {
        records.append(record)
        records = Array(records.suffix(16))
    }

    var recentFourWeeks: [SegmentWeekRecord] { Array(records.suffix(4)) }
    var recentEightWeeks: [SegmentWeekRecord] { Array(records.suffix(8)) }
}

enum SegmentTrendKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case valueRebuild
    case logistics
    case outdoorBoom
    case campingBoom
    case luxuryBoom
    case collectorBoom
    case motorsportBoom
    case welfareDemand
    case mobileSalesDemand
    case kitchenCarBoom

    var id: String { rawValue }

    var name: String {
        switch self {
        case .valueRebuild: "節約・再生車需要"
        case .logistics: "物流・建設需要"
        case .outdoorBoom: "アウトドアブーム"
        case .campingBoom: "キャンピングブーム"
        case .luxuryBoom: "高級輸入車需要"
        case .collectorBoom: "旧車・コレクターブーム"
        case .motorsportBoom: "モータースポーツブーム"
        case .welfareDemand: "福祉・送迎需要"
        case .mobileSalesDemand: "移動販売需要"
        case .kitchenCarBoom: "キッチンカー開業ブーム"
        }
    }

    var productKind: MarketProductKind {
        switch self {
        case .valueRebuild: .repaired
        case .logistics: .workCargo
        case .outdoorBoom: .outdoor
        case .campingBoom: .camper
        case .luxuryBoom: .refurbished
        case .collectorBoom: .collector
        case .motorsportBoom: .sportTuned
        case .welfareDemand: .welfare
        case .mobileSalesDemand: .mobileSales
        case .kitchenCarBoom: .kitchenCar
        }
    }
}

enum MarketNarrativeCause: String, Codable, CaseIterable, Hashable {
    case influencer
    case hitMovie
    case hitAnimation
    case anniversaryEvent
    case overseasAuction
    case leisureMedia
    case campsiteDevelopment
    case disasterPreparedness
    case remoteWork
    case motorsportSuccess
    case tuningFestival
    case logisticsExpansion
    case constructionDemand
    case publicSupport
    case agingPopulation
    case consumerDownturn
    case sustainability
    case affluentConsumption
    case tourismRecovery
    case foodFestival
    case entrepreneurship

    var sourceLabel: String {
        switch self {
        case .influencer: "SNSでの発信"
        case .hitMovie: "大ヒット映画"
        case .hitAnimation: "話題のアニメ作品"
        case .anniversaryEvent: "記念イベント"
        case .overseasAuction: "海外オークション"
        case .leisureMedia: "レジャー特集"
        case .campsiteDevelopment: "キャンプ施設の開業"
        case .disasterPreparedness: "防災意識の高まり"
        case .remoteWork: "働き方と余暇の変化"
        case .motorsportSuccess: "モータースポーツでの活躍"
        case .tuningFestival: "チューニングイベント"
        case .logisticsExpansion: "物流需要の拡大"
        case .constructionDemand: "建設需要の増加"
        case .publicSupport: "自治体の支援策"
        case .agingPopulation: "送迎需要の増加"
        case .consumerDownturn: "景気の減速"
        case .sustainability: "再利用志向の広がり"
        case .affluentConsumption: "高額消費の回復"
        case .tourismRecovery: "観光客の回復"
        case .foodFestival: "地域の食イベント"
        case .entrepreneurship: "小規模開業の増加"
        }
    }
}

struct SegmentTrend: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: SegmentTrendKind
    let districts: Set<DistrictKind>
    let categories: Set<VehicleCategory>
    let startTurn: Int
    let rampWeeks: Int
    let peakWeeks: Int
    let decayWeeks: Int
    let peakMultiplier: Double
    let cause: MarketNarrativeCause

    init(
        id: UUID = UUID(),
        kind: SegmentTrendKind,
        districts: Set<DistrictKind>,
        categories: Set<VehicleCategory>,
        startTurn: Int,
        rampWeeks: Int = 6,
        peakWeeks: Int,
        decayWeeks: Int = 6,
        peakMultiplier: Double,
        cause: MarketNarrativeCause = .influencer
    ) {
        self.id = id
        self.kind = kind
        self.districts = districts
        self.categories = categories
        self.startTurn = startTurn
        self.rampWeeks = rampWeeks
        self.peakWeeks = peakWeeks
        self.decayWeeks = decayWeeks
        self.peakMultiplier = peakMultiplier
        self.cause = cause
    }

    var endTurn: Int { startTurn + rampWeeks + peakWeeks + decayWeeks }

    func affects(_ key: MarketSegmentKey) -> Bool {
        key.productKind == kind.productKind
            && districts.contains(key.district)
            && categories.contains(key.category)
    }

    func multiplier(at turn: Int) -> Double {
        let offset = turn - startTurn
        guard offset >= 0, turn < endTurn else { return 1 }
        if offset < rampWeeks {
            return 1 + (peakMultiplier - 1) * Double(offset + 1) / Double(max(1, rampWeeks))
        }
        if offset < rampWeeks + peakWeeks { return peakMultiplier }
        let decayOffset = offset - rampWeeks - peakWeeks
        return 1 + (peakMultiplier - 1)
            * Double(max(0, decayWeeks - decayOffset - 1))
            / Double(max(1, decayWeeks))
    }

    func phaseStrength(at turn: Int) -> Double {
        guard peakMultiplier > 1 else { return 0 }
        return min(1, max(0, (multiplier(at: turn) - 1) / (peakMultiplier - 1)))
    }
}

struct TrendSignal: Identifiable, Hashable {
    let id: String
    let kind: SegmentTrendKind
    let startRange: ClosedRange<Int>
    let confidenceRange: ClosedRange<Int>
    let isFalsePositive: Bool
    let cause: MarketNarrativeCause
}

struct MarketSignalRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: SegmentTrendKind
    let cause: MarketNarrativeCause
    let detectedTurn: Int
    let expectedStartTurn: Int
    let matures: Bool
    let trendID: UUID?

    init(id: UUID = UUID(), kind: SegmentTrendKind, cause: MarketNarrativeCause, detectedTurn: Int, expectedStartTurn: Int, matures: Bool, trendID: UUID?) {
        self.id = id
        self.kind = kind
        self.cause = cause
        self.detectedTurn = detectedTurn
        self.expectedStartTurn = expectedStartTurn
        self.matures = matures
        self.trendID = trendID
    }
}

enum SegmentMarketStatus: String, Hashable {
    case blueOcean
    case growing
    case balanced
    case crowded
    case shrinking

    var name: String {
        switch self {
        case .blueOcean: "ブルーオーシャン"
        case .growing: "成長中"
        case .balanced: "均衡"
        case .crowded: "過密"
        case .shrinking: "縮小中"
        }
    }
}

struct SegmentOpportunityReport: Identifiable, Hashable {
    let key: MarketSegmentKey
    let archetype: String
    let capitalTier: String
    let fourWeekDemand: ClosedRange<Int>
    let competingStores: [String]
    let competingInventory: ClosedRange<Int>
    let unmetDemand: ClosedRange<Int>
    let estimatedUnitMargin: ClosedRange<Int>
    let requiredWorkingCapital: ClosedRange<Int>
    let opportunityScore: Double
    let status: SegmentMarketStatus
    let trendMultiplier: Double
    let trendSignal: TrendSignal?
    let readiness: String

    var id: String { key.id }
}

struct DistrictSpecialtyReport: Identifiable, Hashable {
    let productKind: MarketProductKind
    let competitorBranchCount: Int
    let competitorNames: [String]
    let fourWeekDemand: ClosedRange<Int>
    let competingInventory: ClosedRange<Int>

    var id: MarketProductKind { productKind }
    var isAbsent: Bool { competitorBranchCount == 0 }
}

enum WorkFulfillmentMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case automatic
    case inHouse
    case outsourced

    var id: String { rawValue }
    var name: String {
        switch self {
        case .automatic: "自動選択"
        case .inHouse: "内製"
        case .outsourced: "外注"
        }
    }
}

enum OutsourcePartnerKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case generalRepair
    case fabrication
    case specialist

    var id: String { rawValue }
    var name: String {
        switch self {
        case .generalRepair: "一般修理工場"
        case .fabrication: "架装業者"
        case .specialist: "専門ビルダー"
        }
    }

    var weeklyCapacity: Int {
        switch self {
        case .generalRepair: 3
        case .fabrication: 2
        case .specialist: 1
        }
    }

    var costMultiplier: Double {
        switch self {
        case .generalRepair, .fabrication: GameTuning.Specialty.outsourceCostMultiplier.standard
        case .specialist: GameTuning.Specialty.outsourceCostMultiplier.specialist
        }
    }

    var extraWeeks: Int {
        switch self {
        case .generalRepair: 2
        case .fabrication: 3
        case .specialist: 4
        }
    }

    func supports(_ kind: WorkshopProjectKind) -> Bool {
        switch self {
        case .generalRepair: [.basicService, .repair].contains(kind)
        case .fabrication:
            [.workConversion, .outdoorConversion, .liftSeatConversion, .wheelchairConversion,
             .mobileSalesConversion, .kitchenCarConversion].contains(kind)
        case .specialist:
            [.refurbishment, .camperConversion, .streetTuning, .driftTuning, .circuitTuning].contains(kind)
        }
    }

    static func partner(for kind: WorkshopProjectKind) -> Self {
        switch kind {
        case .basicService, .repair: .generalRepair
        case .workConversion, .outdoorConversion, .liftSeatConversion, .wheelchairConversion,
             .mobileSalesConversion, .kitchenCarConversion: .fabrication
        case .refurbishment, .camperConversion, .streetTuning, .driftTuning, .circuitTuning: .specialist
        }
    }
}

enum WorkshopProjectKind: String, Codable, Hashable, CaseIterable, Identifiable {
    case basicService
    case repair
    case refurbishment
    case camperConversion
    case workConversion
    case outdoorConversion
    case streetTuning
    case driftTuning
    case circuitTuning
    case liftSeatConversion
    case wheelchairConversion
    case mobileSalesConversion
    case kitchenCarConversion

    static var restoration: Self { .refurbishment }
    static var customization: Self { .outdoorConversion }

    var id: String { rawValue }
    var name: String {
        switch self {
        case .basicService: "基本整備"
        case .repair: "故障修理"
        case .refurbishment: "リストア・完全再生"
        case .camperConversion: "キャンピングカー改造"
        case .workConversion: "職人・配送仕様"
        case .outdoorConversion: "アウトドア仕様"
        case .streetTuning: "ストリートチューン"
        case .driftTuning: "ドリフト仕様"
        case .circuitTuning: "サーキット仕様"
        case .liftSeatConversion: "リフトアップシート改造"
        case .wheelchairConversion: "車いす仕様改造"
        case .mobileSalesConversion: "移動販売バン架装"
        case .kitchenCarConversion: "キッチンカー架装"
        }
    }
    var icon: String {
        switch self {
        case .basicService: "checkmark.seal.fill"
        case .repair: "wrench.adjustable.fill"
        case .refurbishment: "wrench.and.screwdriver.fill"
        case .camperConversion: "tent.fill"
        case .workConversion: "shippingbox.fill"
        case .outdoorConversion: "mountain.2.fill"
        case .streetTuning: "gauge.with.dots.needle.67percent"
        case .driftTuning: "arrow.trianglehead.2.clockwise.rotate.90"
        case .circuitTuning: "flag.checkered"
        case .liftSeatConversion: "figure.roll"
        case .wheelchairConversion: "figure.roll.runningpace"
        case .mobileSalesConversion: "storefront.fill"
        case .kitchenCarConversion: "fork.knife"
        }
    }
    var usesCustomizationBay: Bool {
        switch self {
        case .camperConversion, .workConversion, .outdoorConversion,
             .streetTuning, .driftTuning, .circuitTuning,
             .liftSeatConversion, .wheelchairConversion,
             .mobileSalesConversion, .kitchenCarConversion: true
        case .basicService, .repair, .refurbishment: false
        }
    }

    var completionInspectionWeeks: Int {
        switch self {
        case .streetTuning, .driftTuning, .circuitTuning: 1
        default: 0
        }
    }

    var maximumCompletionWeeks: Int {
        usesCustomizationBay ? 4 : 1
    }

    var maximumWorkWeeks: Int {
        max(1, maximumCompletionWeeks - completionInspectionWeeks)
    }

    var productState: VehicleProductState? {
        switch self {
        case .basicService: .serviced
        case .repair: .repaired
        case .refurbishment: .refurbished
        case .camperConversion: .camper
        case .workConversion: .workCargo
        case .outdoorConversion: .outdoor
        case .streetTuning: .sportStreet
        case .driftTuning: .sportDrift
        case .circuitTuning: .sportCircuit
        case .liftSeatConversion: .welfareLiftSeat
        case .wheelchairConversion: .welfareWheelchair
        case .mobileSalesConversion: .mobileSales
        case .kitchenCarConversion: .kitchenCar
        }
    }
}

enum MechanicalFaultSeverity: String, Codable, CaseIterable, Identifiable, Hashable {
    case none, minor, major, immobile
    var id: String { rawValue }
    var name: String {
        switch self {
        case .none: "故障なし"
        case .minor: "軽度故障"
        case .major: "重大故障"
        case .immobile: "不動"
        }
    }
    var requiredWork: Int {
        switch self { case .none: 0; case .minor: 2; case .major: 5; case .immobile: 8 }
    }
}

struct VehicleConditionProfile: Codable, Hashable {
    static let retailTarget = 85
    var exterior: Int
    var interior: Int
    var mechanical: Int

    init(exterior: Int, interior: Int, mechanical: Int) {
        self.exterior = min(100, max(0, exterior))
        self.interior = min(100, max(0, interior))
        self.mechanical = min(100, max(0, mechanical))
    }

    var score: Int { (exterior + interior + mechanical) / 3 }
    var quality: Double { Double(score) / 100 }
    var isRetailReady: Bool {
        exterior >= Self.retailTarget
            && interior >= Self.retailTarget
            && mechanical >= Self.retailTarget
    }
    var restoredForRetail: Self {
        Self(
            exterior: max(exterior, Self.retailTarget),
            interior: max(interior, Self.retailTarget),
            mechanical: max(mechanical, Self.retailTarget)
        )
    }
    var displayText: String { "外装\(exterior)・内装\(interior)・機関\(mechanical)" }
    var band: VehicleConditionBand {
        score >= 68 ? .normal : score >= 48 ? .rough : .faulty
    }
}

struct VehicleConditionEstimate: Codable, Hashable {
    let exterior: ClosedRange<Int>
    let interior: ClosedRange<Int>
    let mechanical: ClosedRange<Int>?

    var estimatedProfile: VehicleConditionProfile {
        VehicleConditionProfile(
            exterior: (exterior.lowerBound + exterior.upperBound) / 2,
            interior: (interior.lowerBound + interior.upperBound) / 2,
            mechanical: mechanical.map { ($0.lowerBound + $0.upperBound) / 2 }
                ?? VehicleConditionProfile.retailTarget
        )
    }
}

struct VehicleRestorationQuote: Codable, Hashable {
    let currentCondition: VehicleConditionProfile
    let targetCondition: VehicleConditionProfile
    let fault: MechanicalFaultSeverity
    let baseCost: Int
    let finalCost: Int

    var conditionDeficit: Int {
        max(0, VehicleConditionProfile.retailTarget - currentCondition.exterior)
            + max(0, VehicleConditionProfile.retailTarget - currentCondition.interior)
            + max(0, VehicleConditionProfile.retailTarget - currentCondition.mechanical) * 2
    }
}

struct VehicleWorkshopProject: Codable, Hashable {
    let kind: WorkshopProjectKind
    let targetGrade: SpecialtyProductGrade?
    let requiredWork: Int
    var remainingWork: Int
    let cost: Int
    let qualityGain: Int
    let targetCondition: VehicleConditionProfile
    let startedTurn: Int
    var priority: Int
    let outsourced: Bool
    let outsourcePartner: OutsourcePartnerKind?
    var outsourcedWeeksRemaining: Int
    var inspectionWeeksRemaining: Int

    init(
        kind: WorkshopProjectKind,
        targetGrade: SpecialtyProductGrade? = nil,
        requiredWork: Int,
        remainingWork: Int,
        cost: Int,
        qualityGain: Int,
        targetCondition: VehicleConditionProfile,
        startedTurn: Int,
        priority: Int,
        outsourced: Bool,
        outsourcePartner: OutsourcePartnerKind?,
        outsourcedWeeksRemaining: Int,
        inspectionWeeksRemaining: Int? = nil
    ) {
        self.kind = kind
        self.targetGrade = targetGrade
        self.requiredWork = requiredWork
        self.remainingWork = remainingWork
        self.cost = cost
        self.qualityGain = qualityGain
        self.targetCondition = targetCondition
        self.startedTurn = startedTurn
        self.priority = priority
        self.outsourced = outsourced
        self.outsourcePartner = outsourcePartner
        self.outsourcedWeeksRemaining = outsourcedWeeksRemaining
        self.inspectionWeeksRemaining = inspectionWeeksRemaining ?? kind.completionInspectionWeeks
    }

    var totalWeeks: Int { max(1, requiredWork + kind.completionInspectionWeeks) }
    var remainingWeeks: Int {
        outsourced
            ? outsourcedWeeksRemaining
            : max(0, remainingWork) + max(0, inspectionWeeksRemaining)
    }
}

struct WorkshopProjectPreview: Hashable {
    let kind: WorkshopProjectKind
    let grade: SpecialtyProductGrade?
    let cost: Int
    let outsourceBaselineCost: Int
    let staffDiscount: Int
    let facilityDiscount: Int
    let finalCostRate: Int
    let requiredWork: Int
    let estimatedWeeks: Int
    let qualityGain: Int
    let resultingQuality: Int
    let resultingCondition: VehicleConditionProfile
    let projectedSalePrice: Int
    let outsourced: Bool
    let fulfillmentMode: WorkFulfillmentMode
    let outsourcePartner: OutsourcePartnerKind?
    let qualityCap: Int
    var weeks: Int { estimatedWeeks }
}

enum CustomizationOrderStatus: String, Codable, Hashable {
    case pending
    case active
}

struct CustomerCustomizationOrder: Identifiable, Codable, Hashable {
    let id: UUID
    let storeID: UUID
    let modelID: String
    let category: VehicleCategory
    let kind: WorkshopProjectKind
    let grade: SpecialtyProductGrade
    let quotedRevenue: Int
    let materialCost: Int
    let requiredWork: Int
    var remainingWork: Int
    var inspectionWeeksRemaining: Int
    let generatedTurn: Int
    let expiresTurn: Int
    var startedTurn: Int?
    var priority: Int
    var status: CustomizationOrderStatus

    init(
        id: UUID,
        storeID: UUID,
        modelID: String,
        category: VehicleCategory,
        kind: WorkshopProjectKind,
        grade: SpecialtyProductGrade = .low,
        quotedRevenue: Int,
        materialCost: Int,
        requiredWork: Int,
        remainingWork: Int,
        inspectionWeeksRemaining: Int? = nil,
        generatedTurn: Int,
        expiresTurn: Int,
        startedTurn: Int?,
        priority: Int,
        status: CustomizationOrderStatus
    ) {
        self.id = id
        self.storeID = storeID
        self.modelID = modelID
        self.category = category
        self.kind = kind
        self.grade = grade
        self.quotedRevenue = quotedRevenue
        self.materialCost = materialCost
        self.requiredWork = requiredWork
        self.remainingWork = remainingWork
        self.inspectionWeeksRemaining = inspectionWeeksRemaining ?? kind.completionInspectionWeeks
        self.generatedTurn = generatedTurn
        self.expiresTurn = expiresTurn
        self.startedTurn = startedTurn
        self.priority = priority
        self.status = status
    }

    var vehicleName: String { VehicleCatalog.entry(id: modelID)?.fullName ?? modelID }
    var expectedGrossProfit: Int { quotedRevenue - materialCost }
}

enum InventorySaleTier: Int, Codable, CaseIterable, Identifiable, Hashable {
    case ten = 10
    case fifteen = 15
    case twenty = 20

    var id: Int { rawValue }
    var name: String { "\(rawValue)%OFF" }
    var discountRate: Double { Double(rawValue) / 100 }
    var trafficMultiplier: Double {
        switch self {
        case .ten: GameTuning.Visits.saleCampaignMultiplier.ten
        case .fifteen: GameTuning.Visits.saleCampaignMultiplier.fifteen
        case .twenty: GameTuning.Visits.saleCampaignMultiplier.twenty
        }
    }
    var closeBonus: Double {
        switch self {
        case .ten: GameTuning.Closing.saleCampaignBonus.ten
        case .fifteen: GameTuning.Closing.saleCampaignBonus.fifteen
        case .twenty: GameTuning.Closing.saleCampaignBonus.twenty
        }
    }
    func advertisingCost(capacity: Int) -> Int {
        switch self {
        case .ten: max(GameTuning.StoreCosts.saleCampaignMinimumCost.ten, capacity * GameTuning.StoreCosts.saleCampaignCostPerSlot.ten)
        case .fifteen: max(GameTuning.StoreCosts.saleCampaignMinimumCost.fifteen, capacity * GameTuning.StoreCosts.saleCampaignCostPerSlot.fifteen)
        case .twenty: max(GameTuning.StoreCosts.saleCampaignMinimumCost.twenty, capacity * GameTuning.StoreCosts.saleCampaignCostPerSlot.twenty)
        }
    }
}

struct InventorySaleCampaign: Codable, Hashable {
    let tier: InventorySaleTier
    let startedTurn: Int
    var remainingWeeks: Int
}

enum VehicleIssueKind: String, Codable, Hashable {
    case repairedHistory
    case odometerRollback

    var name: String {
        switch self {
        case .repairedHistory: "修復歴あり"
        case .odometerRollback: "メーター改ざん"
        }
    }

    var detail: String {
        switch self {
        case .repairedHistory: "骨格部位の修復歴が確認されました"
        case .odometerRollback: "実走行距離と表示値に不整合があります"
        }
    }

    var warningText: String {
        switch self {
        case .repairedHistory: "修復歴があります"
        case .odometerRollback: "メーター改ざんの恐れがあります"
        }
    }

    var disclosedValueFactor: Double { self == .repairedHistory ? 0.78 : 0.68 }
    var compensationRate: Double { self == .repairedHistory ? 0.18 : 0.27 }
    var reputationPenalty: Double { self == .repairedHistory ? 0.06 : 0.09 }
}

enum VehicleIssueStatus: String, Codable, Hashable {
    case hidden
    case disclosed
}

struct VehicleIssueRecord: Codable, Hashable {
    let kind: VehicleIssueKind
    var status: VehicleIssueStatus
}

struct PendingCustomerClaim: Identifiable, Codable, Hashable {
    let id: UUID
    let customerID: UUID
    let storeID: UUID
    let vehicleName: String
    let issue: VehicleIssueKind
    let salePrice: Int
    let compensationCost: Int
    let dueTurn: Int
}

enum InventoryDispositionPlan: Codable, Hashable {
    case retail
    case customization(kind: WorkshopProjectKind, grade: SpecialtyProductGrade?)

    var name: String {
        switch self {
        case .retail: "通常販売"
        case .customization(let kind, let grade):
            grade.map { "\(kind.name)・\($0.name(for: MarketProductKind.resolve(productState: kind.productState ?? .stock, isRareClassic: false)))" }
                ?? kind.name
        }
    }

    var plannedProject: WorkshopProjectKind? {
        guard case .customization(let kind, _) = self else { return nil }
        return kind
    }

    var plannedGrade: SpecialtyProductGrade? {
        guard case .customization(_, let grade) = self else { return nil }
        return grade
    }

    var protectsFromAutomaticSales: Bool {
        if case .customization = self { return true }
        return false
    }
}

struct InventoryBatch: Identifiable, Codable, Hashable {
    private(set) var id: UUID

    // 複数台の一部を別管理するときだけ、新しい車両IDを振る。
    func singleUnit() -> InventoryBatch {
        var unit = self
        if count > 1 { unit.id = UUID() }
        unit.count = 1
        return unit
    }
    var modelID: String
    var category: VehicleCategory
    var count: Int
    var averageCost: Int
    var modelYear: Int
    var mileage: Int
    var acquiredTurn: Int
    var productState: VehicleProductState
    var productGrade: SpecialtyProductGrade?
    var valueAddedInvestment: Int
    var workshopProject: VehicleWorkshopProject?
    var vehicleIssue: VehicleIssueRecord?
    var condition: VehicleConditionProfile
    var fault: MechanicalFaultSeverity
    var faultRevealed: Bool
    var corporateReservationID: UUID?
    var dispositionPlan: InventoryDispositionPlan
    var automaticServiceSkipped: Bool

    var quality: Double {
        get { condition.quality }
        set {
            let score = Int((newValue * 100).rounded())
            condition = VehicleConditionProfile(exterior: score, interior: score, mechanical: score)
        }
    }

    init(id: UUID = UUID(), modelID: String, category: VehicleCategory, count: Int, averageCost: Int? = nil, quality: Double = 0.75, modelYear: Int, mileage: Int, acquiredTurn: Int, productState: VehicleProductState = .stock, productGrade: SpecialtyProductGrade? = nil, valueAddedInvestment: Int = 0, workshopProject: VehicleWorkshopProject? = nil, vehicleIssue: VehicleIssueRecord? = nil, condition: VehicleConditionProfile? = nil, fault: MechanicalFaultSeverity = .none, faultRevealed: Bool = true, corporateReservationID: UUID? = nil, dispositionPlan: InventoryDispositionPlan = .retail, automaticServiceSkipped: Bool = false) {
        self.id = id
        self.modelID = modelID
        self.category = category
        self.count = count
        self.averageCost = averageCost ?? category.purchaseCost
        self.modelYear = modelYear
        self.mileage = mileage
        self.acquiredTurn = acquiredTurn
        self.productState = productState
        self.productGrade = productGrade
        self.valueAddedInvestment = max(0, valueAddedInvestment)
        self.workshopProject = workshopProject
        self.vehicleIssue = vehicleIssue
        let score = Int((quality * 100).rounded())
        self.condition = condition ?? VehicleConditionProfile(exterior: score, interior: score, mechanical: score)
        self.fault = fault
        self.faultRevealed = faultRevealed
        self.corporateReservationID = corporateReservationID
        self.dispositionPlan = dispositionPlan
        self.automaticServiceSkipped = automaticServiceSkipped
    }

    var vehicleName: String {
        VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }

    var isRareClassic: Bool { VehicleCatalog.entry(id: modelID)?.isRareClassic == true }
    var isInWorkshop: Bool { workshopProject != nil }
    var isReserved: Bool { corporateReservationID != nil }
    var isProtectedFromAutomaticSales: Bool { dispositionPlan.protectsFromAutomaticSales && workshopProject == nil }
    var disclosedIssue: VehicleIssueKind? {
        guard vehicleIssue?.status == .disclosed else { return nil }
        return vehicleIssue?.kind
    }
}

enum AuctionLane: String, Codable, CaseIterable, Identifiable {
    case standard, logistics, premium
    var id: String { rawValue }

    var name: String {
        switch self {
        case .standard: "標準レーン"
        case .logistics: "物流レーン"
        case .premium: "プレミアレーン"
        }
    }
    var specialty: String {
        switch self {
        case .standard: "軽・コンパクト・ミニバン"
        case .logistics: "ピックアップ・SUV・ミニバン"
        case .premium: "スポーツ・輸入高級車"
        }
    }
    var icon: String {
        switch self {
        case .standard: "car.side.fill"
        case .logistics: "truck.box.fill"
        case .premium: "sparkles"
        }
    }
    var fee: Int { switch self { case .standard: 7; case .logistics: 9; case .premium: 16 } }
    /// 落札後に実際に支払う陸送費。従来値のおよそ3分の1。
    var shippingCost: Int { switch self { case .standard: 2; case .logistics: 4; case .premium: 6 } }
    /// 出品価格の生成に使う従来相当の物流余力。
    /// 陸送費の値下げ分で開始価格そのものが上がり、仕入改善が相殺されるのを防ぐ。
    var listingPricingShippingAllowance: Int {
        switch self {
        case .standard: 5
        case .logistics: 12
        case .premium: 18
        }
    }
    var shippingMonths: Int { 1 }
}

struct AuctionListing: Identifiable, Codable, Hashable {
    let id: UUID
    let lane: AuctionLane
    let modelID: String
    let category: VehicleCategory
    let modelYear: Int
    let mileage: Int
    let condition: VehicleConditionProfile
    let fault: MechanicalFaultSeverity
    let reservePrice: Int
    let marketPrice: Int
    let seller: String
    let createdTurn: Int

    var quality: Double { condition.quality }

    init(id: UUID, lane: AuctionLane, modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality _: Double, condition: VehicleConditionProfile, fault: MechanicalFaultSeverity, reservePrice: Int, marketPrice: Int, seller: String, createdTurn: Int) {
        self.id = id
        self.lane = lane
        self.modelID = modelID
        self.category = category
        self.modelYear = modelYear
        self.mileage = mileage
        self.condition = condition
        self.fault = fault
        self.reservePrice = reservePrice
        self.marketPrice = marketPrice
        self.seller = seller
        self.createdTurn = createdTurn
    }

    var vehicleName: String {
        VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }
}

struct BidReservation: Identifiable, Codable, Hashable {
    let id: UUID
    let listingID: UUID
    var storeID: UUID
    var maxPrice: Int
    var committedCost: Int
    let resultTurn: Int
    let instructionID: UUID?
    let handlerEmployeeID: UUID?
    let targetTurn: Int
}

enum AuctionBidResultStatus: String, Codable, Hashable {
    case won
    case exceededLimit
    case insufficientFunds

    var name: String {
        switch self {
        case .won: "落札"
        case .exceededLimit: "不落札"
        case .insufficientFunds: "資金不足"
        }
    }
}

struct AuctionBidResult: Identifiable, Codable, Hashable {
    let id: UUID
    let listingID: UUID
    let storeID: UUID
    let lane: AuctionLane
    let modelID: String
    let category: VehicleCategory
    let modelYear: Int
    let mileage: Int
    let maxPrice: Int
    let hammerPrice: Int
    let totalCost: Int
    let status: AuctionBidResultStatus
    let winningCompetitorID: UUID?
    let resolvedTurn: Int

    var vehicleName: String {
        VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }
}

struct CompetitorAuctionPurchase: Identifiable, Codable, Hashable {
    let id: UUID
    let listingID: UUID
    let competitorID: UUID
    let modelID: String
    let category: VehicleCategory
    let modelYear: Int
    let mileage: Int
    let hammerPrice: Int
    let purchasedTurn: Int

    var vehicleName: String {
        VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }
}

enum ProcurementSource: String, Codable, Hashable, CaseIterable, Identifiable {
    case storePurchase, tradeIn, auction, corporateLot, networkAuction
    var id: String { rawValue }
    var name: String {
        switch self {
        case .storePurchase: "店舗買取"
        case .tradeIn: "下取り"
        case .auction: "オークション"
        case .corporateLot: "法人一括"
        case .networkAuction: "社員専用ネットAA"
        }
    }
    var isConditionVerified: Bool {
        switch self {
        case .auction, .corporateLot: true
        case .storePurchase, .tradeIn, .networkAuction: false
        }
    }
    var baselineGrossMarginLabel: String {
        switch self {
        case .storePurchase: "8〜24%中心"
        case .tradeIn: "8〜20%"
        case .auction: "-5〜25%"
        case .corporateLot: "5〜10%"
        case .networkAuction: "2〜10%中心"
        }
    }
}

/// Player-facing inspection information. The true condition stays on the
/// source vehicle and is not exposed by an unverified assessment.
struct VehicleAssessment: Codable, Hashable {
    let source: ProcurementSource
    let isVerified: Bool
    let confidence: Int
    let condition: VehicleConditionEstimate
    let repairCostRange: ClosedRange<Int>
    let detectedFault: MechanicalFaultSeverity?

    var estimatedCondition: Int { condition.estimatedProfile.score }
    var estimatedRepairCost: Int { (repairCostRange.lowerBound + repairCostRange.upperBound) / 2 }
}

struct InboundShipment: Identifiable, Codable, Hashable {
    let id: UUID
    let storeID: UUID
    let source: ProcurementSource
    let modelID: String?
    let category: VehicleCategory
    let count: Int
    let unitCost: Int
    let modelYear: Int?
    let mileage: Int?
    let condition: VehicleConditionProfile?
    let fault: MechanicalFaultSeverity
    let faultRevealed: Bool
    let instructionID: UUID?
    let acquiredTurn: Int
    var monthsRemaining: Int
    var dispositionPlan: InventoryDispositionPlan

    var quality: Double { condition?.quality ?? 0.75 }

    init(
        id: UUID = UUID(),
        storeID: UUID,
        source: ProcurementSource,
        modelID: String?,
        category: VehicleCategory,
        count: Int,
        unitCost: Int,
        quality: Double,
        modelYear: Int?,
        mileage: Int?,
        condition: VehicleConditionProfile? = nil,
        fault: MechanicalFaultSeverity = .none,
        faultRevealed: Bool = true,
        instructionID: UUID? = nil,
        acquiredTurn: Int,
        monthsRemaining: Int,
        dispositionPlan: InventoryDispositionPlan = .retail
    ) {
        self.id = id
        self.storeID = storeID
        self.source = source
        self.modelID = modelID
        self.category = category
        self.count = count
        self.unitCost = unitCost
        self.modelYear = modelYear
        self.mileage = mileage
        let score = Int((quality * 100).rounded())
        self.condition = condition ?? VehicleConditionProfile(
            exterior: score,
            interior: score,
            mechanical: score
        )
        self.fault = fault
        self.faultRevealed = faultRevealed
        self.instructionID = instructionID
        self.acquiredTurn = acquiredTurn
        self.monthsRemaining = monthsRemaining
        self.dispositionPlan = dispositionPlan
    }

    var vehicleName: String {
        guard let modelID else { return category.name }
        return VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }
}

enum NetworkAuctionListingKind: String, Codable, Hashable, CaseIterable {
    case flowStock
    case opportunity

    var name: String {
        switch self {
        case .flowStock: "流通補充枠"
        case .opportunity: "機会枠"
        }
    }

    var isConditionVerified: Bool { self == .flowStock }
}

struct NetworkAuctionListing: Identifiable, Codable, Hashable {
    let id: UUID
    let modelID: String
    let category: VehicleCategory
    let modelYear: Int
    let mileage: Int
    let condition: VehicleConditionProfile
    let fault: MechanicalFaultSeverity
    let reservePrice: Int
    let marketPrice: Int
    let seller: String
    let fee: Int
    let shippingCost: Int
    let shippingWeeks: Int
    let kind: NetworkAuctionListingKind
    let createdTurn: Int

    var quality: Double { condition.quality }

    init(id: UUID, modelID: String, category: VehicleCategory, modelYear: Int, mileage: Int, quality _: Double, condition: VehicleConditionProfile, fault: MechanicalFaultSeverity, reservePrice: Int, marketPrice: Int, seller: String, fee: Int, shippingCost: Int, shippingWeeks: Int, kind: NetworkAuctionListingKind, createdTurn: Int) {
        self.id = id
        self.modelID = modelID
        self.category = category
        self.modelYear = modelYear
        self.mileage = mileage
        self.condition = condition
        self.fault = fault
        self.reservePrice = reservePrice
        self.marketPrice = marketPrice
        self.seller = seller
        self.fee = fee
        self.shippingCost = shippingCost
        self.shippingWeeks = shippingWeeks
        self.kind = kind
        self.createdTurn = createdTurn
    }

    var vehicleName: String {
        VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }
}

struct NetworkAuctionBidReservation: Identifiable, Codable, Hashable {
    let id: UUID
    let listingID: UUID
    let storeID: UUID
    var maxPrice: Int
    var committedCost: Int
    let resultTurn: Int
    let instructionID: UUID?
    let handlerEmployeeID: UUID?
    let targetTurn: Int
}

struct NetworkAuctionBidResult: Identifiable, Codable, Hashable {
    let id: UUID
    let listingID: UUID
    let storeID: UUID
    let modelID: String
    let category: VehicleCategory
    let modelYear: Int
    let mileage: Int
    let maxPrice: Int
    let hammerPrice: Int
    let totalCost: Int
    let status: AuctionBidResultStatus
    let winningCompetitorID: UUID?
    let resolvedTurn: Int

    var vehicleName: String {
        VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }
}

enum ProcurementInstructionStatus: String, Codable, Hashable, CaseIterable, Identifiable {
    case active, paused, completed
    var id: String { rawValue }
    var name: String {
        switch self {
        case .active: "実行中"
        case .paused: "一時停止"
        case .completed: "完了"
        }
    }
}

struct ProcurementInstruction: Identifiable, Codable, Hashable {
    let id: UUID
    let storeID: UUID
    var priority: Int
    var status: ProcurementInstructionStatus
    var totalBudget: Int
    var spentBudget: Int
    var reservedBudget: Int
    var minimumGrossProfit: Int
    var categories: Set<VehicleCategory>
    var modelIDs: Set<String>
    var acquiredCount: Int
    let createdTurn: Int
    var lastResult: String

    init(
        id: UUID = UUID(),
        storeID: UUID,
        priority: Int,
        status: ProcurementInstructionStatus = .active,
        totalBudget: Int,
        spentBudget: Int = 0,
        reservedBudget: Int = 0,
        minimumGrossProfit: Int,
        categories: Set<VehicleCategory> = Set(VehicleCategory.allCases),
        modelIDs: Set<String> = [],
        acquiredCount: Int = 0,
        createdTurn: Int,
        lastResult: String = "探索待ち"
    ) {
        self.id = id
        self.storeID = storeID
        self.priority = priority
        self.status = status
        self.totalBudget = totalBudget
        self.spentBudget = spentBudget
        self.reservedBudget = reservedBudget
        self.minimumGrossProfit = minimumGrossProfit
        self.categories = categories
        self.modelIDs = modelIDs.filter { id in
            guard let model = VehicleCatalog.entry(id: id) else { return false }
            return categories.contains(model.category)
        }
        self.acquiredCount = acquiredCount
        self.createdTurn = createdTurn
        self.lastResult = lastResult
    }

    var remainingBudget: Int {
        max(0, totalBudget - spentBudget - reservedBudget)
    }

    var targetName: String {
        if !modelIDs.isEmpty {
            let names = modelIDs.compactMap { VehicleCatalog.entry(id: $0)?.fullName }.sorted()
            return names.count == 1 ? names[0] : "指定車種\(names.count)件"
        }
        if categories.count == VehicleCategory.allCases.count { return "全カテゴリ" }
        return categories.sorted { $0.name < $1.name }.map(\.name).joined(separator: "・")
    }

    func matches(category: VehicleCategory, modelID: String) -> Bool {
        categories.contains(category) && (modelIDs.isEmpty || modelIDs.contains(modelID))
    }
}

struct BusinessExpertise: Codable, Hashable {
    var categories: [VehicleCategory: Double] = [:]
    var purposes: [CustomerPurpose: Double] = [:]
    var productization: [WorkshopProjectKind: Double] = [:]
    var procurementSources: [ProcurementSource: Double] = [:]

    mutating func add(category: VehicleCategory? = nil, purpose: CustomerPurpose? = nil, project: WorkshopProjectKind? = nil, source: ProcurementSource? = nil, points: Double) {
        if let category { categories[category] = min(100, (categories[category] ?? 0) + points) }
        if let purpose { purposes[purpose] = min(100, (purposes[purpose] ?? 0) + points) }
        if let project { productization[project] = min(100, (productization[project] ?? 0) + points) }
        if let source { procurementSources[source] = min(100, (procurementSources[source] ?? 0) + points) }
    }

    func category(_ category: VehicleCategory) -> Double { categories[category] ?? 0 }
    func purpose(_ purpose: CustomerPurpose) -> Double { purposes[purpose] ?? 0 }
    func project(_ kind: WorkshopProjectKind) -> Double { productization[kind] ?? 0 }
    func source(_ source: ProcurementSource) -> Double { procurementSources[source] ?? 0 }
}

struct CompetitorOfferBenchmark: Codable, Hashable {
    let competitorID: UUID
    let price: Int
    let quality: Double
    let category: VehicleCategory
    let purpose: CustomerPurpose
    let productKind: MarketProductKind
    let productGrade: SpecialtyProductGrade?

    init(
        competitorID: UUID,
        price: Int,
        quality: Double,
        category: VehicleCategory,
        purpose: CustomerPurpose,
        productKind: MarketProductKind = .standard,
        productGrade: SpecialtyProductGrade? = nil
    ) {
        self.competitorID = competitorID
        self.price = price
        self.quality = quality
        self.category = category
        self.purpose = purpose
        self.productKind = productKind
        self.productGrade = productGrade
    }
}

struct CompetitorInventoryBucket: Identifiable, Codable, Hashable {
    let id: UUID
    var category: VehicleCategory
    var purpose: CustomerPurpose
    var count: Int
    var averageCost: Int
    var averageQuality: Double
    var productState: VehicleProductState
    var marketProductKind: MarketProductKind
    var productGrade: SpecialtyProductGrade?
    var averageAgeWeeks: Int

    init(id: UUID = UUID(), category: VehicleCategory, purpose: CustomerPurpose = .general, count: Int, averageCost: Int, averageQuality: Double, productState: VehicleProductState = .stock, marketProductKind: MarketProductKind? = nil, productGrade: SpecialtyProductGrade? = nil, averageAgeWeeks: Int = 0) {
        self.id = id
        self.category = category
        self.purpose = purpose
        self.count = count
        self.averageCost = averageCost
        self.averageQuality = averageQuality
        self.productState = productState
        self.marketProductKind = marketProductKind ?? MarketProductKind.resolve(productState: productState, isRareClassic: false)
        self.productGrade = productGrade
        self.averageAgeWeeks = averageAgeWeeks
    }
}

struct CompetitorProductizationOrder: Identifiable, Codable, Hashable {
    let id: UUID
    let category: VehicleCategory
    let purpose: CustomerPurpose
    let productState: VehicleProductState
    let marketProductKind: MarketProductKind
    let productGrade: SpecialtyProductGrade?
    let count: Int
    let unitCost: Int
    let quality: Double
    let outsourced: Bool
    let outsourcePartner: OutsourcePartnerKind?
    var weeksRemaining: Int

    init(
        id: UUID = UUID(),
        category: VehicleCategory,
        purpose: CustomerPurpose,
        productState: VehicleProductState,
        marketProductKind: MarketProductKind,
        productGrade: SpecialtyProductGrade? = nil,
        count: Int,
        unitCost: Int,
        quality: Double,
        outsourced: Bool,
        outsourcePartner: OutsourcePartnerKind?,
        weeksRemaining: Int
    ) {
        self.id = id
        self.category = category
        self.purpose = purpose
        self.productState = productState
        self.marketProductKind = marketProductKind
        self.productGrade = productGrade
        self.count = count
        self.unitCost = unitCost
        self.quality = quality
        self.outsourced = outsourced
        self.outsourcePartner = outsourcePartner
        self.weeksRemaining = weeksRemaining
    }
}

struct CompetitorWorkforceState: Codable, Hashable {
    var salesStaff: Int = 2
    var procurementStaff: Int = 1
    var serviceStaff: Int = 1

    var totalStaff: Int { salesStaff + procurementStaff + serviceStaff }
}

enum CompetitorStaffEventKind: String, Codable, Hashable {
    case salesHire
    case procurementHire
    case technicianHire
    case resignation
}

struct CompetitorStaffEvent: Identifiable, Codable, Hashable {
    let id: UUID
    let turn: Int
    let branchPlotID: Int
    let kind: CompetitorStaffEventKind
    let summary: String

    init(id: UUID = UUID(), turn: Int, branchPlotID: Int, kind: CompetitorStaffEventKind, summary: String) {
        self.id = id
        self.turn = turn
        self.branchPlotID = branchPlotID
        self.kind = kind
        self.summary = summary
    }
}

struct CompetitorReputationProfile: Codable, Hashable {
    var priceScore: Int = 70
    var vehicleScore: Int = 70
    var serviceScore: Int = 70

    var overall: Int { (priceScore + vehicleScore + serviceScore) / 3 }
}

struct CompetitorBranch: Identifiable, Codable, Hashable {
    var id: Int { plotID }
    let plotID: Int
    var capacity: Int
    var inventory: [CompetitorInventoryBucket]
    var priceIndex: Double
    var advertising: Int
    var reputation: Double
    var facilities: Set<StoreFacility>
    var marketPolicy: StoreMarketPolicy
    var expertise: BusinessExpertise
    var lastRevenue: Int
    var lastProfit: Int
    var currentRevenue: Int = 0
    var currentProfit: Int = 0
    var productizationQueue: [CompetitorProductizationOrder] = []
    var workforce: CompetitorWorkforceState = CompetitorWorkforceState()
    var reputationProfile: CompetitorReputationProfile = CompetitorReputationProfile()

    var inventoryCount: Int { inventory.reduce(0) { $0 + $1.count } }
}

enum CorporateOpportunityKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case fleetDisposal
    case fleetPurchase
    var id: String { rawValue }
    var name: String { self == .fleetDisposal ? "法人売却ロット" : "法人購入依頼" }
}

struct CorporateOpportunity: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: CorporateOpportunityKind
    let district: DistrictKind
    let category: VehicleCategory
    let purpose: CustomerPurpose
    let count: Int
    let unitPrice: Int
    let quality: Double
    let modelID: String?
    let modelYear: Int?
    let mileage: Int?
    let createdTurn: Int
    let dueTurn: Int
    var playerStoreID: UUID?
    var playerUnitPrice: Int?
    var reservedInventoryIDs: [UUID]
    var resolved: Bool
    var winnerName: String?

    var vehicleName: String {
        guard let modelID else { return category.name }
        return VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }
}

struct AuctionConsignment: Identifiable, Codable, Hashable {
    let id: UUID
    let storeID: UUID
    let lane: AuctionLane
    let vehicle: InventoryBatch
    let expectedProceeds: Int
    var vehicleName: String { vehicle.vehicleName }
}

enum EmployeeTrainingFocus: String, Codable, CaseIterable, Identifiable {
    case sales
    case procurement
    case research
    case service
    case management

    static var appraisal: Self { .service }
    static var marketing: Self { .research }
    static var marketResearch: Self { .research }

    var id: String { rawValue }
    var name: String {
        switch self {
        case .sales: "販売"
        case .procurement: "仕入"
        case .research: "調査"
        case .service: "査定・整備"
        case .management: "統率"
        }
    }
}

enum EmployeeAssignment: String, Codable, CaseIterable, Identifiable {
    case unassigned
    case manager
    case sales
    case procurement
    case research
    case service

    static var marketingResearch: Self { .research }
    /// 人数を決めて配置する担当。店長は1店に1人なので含めない。
    static let staffedRoles: [Self] = [.sales, .procurement, .service, .research]

    var id: String { rawValue }
    var name: String {
        switch self {
        case .unassigned: "未配置"
        case .manager: "店長"
        case .sales: "販売"
        case .procurement: "仕入"
        case .research: "調査"
        case .service: "査定・整備"
        }
    }
    var icon: String {
        switch self {
        case .unassigned: "person.crop.circle.badge.questionmark"
        case .manager: "person.badge.key.fill"
        case .sales: "person.line.dotted.person.fill"
        case .procurement: "car.badge.gearshape"
        case .research: "chart.line.uptrend.xyaxis"
        case .service: "wrench.and.screwdriver.fill"
        }
    }
}

enum EmployeeCompensationType: String, Codable, CaseIterable, Identifiable {
    case fixed
    case balanced
    case performance

    var id: String { rawValue }
    var name: String {
        switch self {
        case .fixed: "固定給型"
        case .balanced: "バランス型"
        case .performance: "成果型"
        }
    }
    var salaryFactor: Double {
        switch self {
        case .fixed: GameTuning.Payroll.planSalaryRate.fixed
        case .balanced: GameTuning.Payroll.planSalaryRate.balanced
        case .performance: GameTuning.Payroll.planSalaryRate.performance
        }
    }
    var commissionRate: Int {
        switch self {
        case .fixed: GameTuning.Payroll.planCommissionPercent.fixed
        case .balanced: GameTuning.Payroll.planCommissionPercent.balanced
        case .performance: GameTuning.Payroll.planCommissionPercent.performance
        }
    }
}

struct EmployeeWeeklyPerformance: Codable, Hashable {
    var handled = 0
    var successes = 0
    var grossProfit = 0
    var commission = 0
    var issuesFound = 0
    var servicesCompleted = 0
    var workEffortUsed = 0
    var dutiesCompleted = 0

    var summary: String {
        if dutiesCompleted > 0 {
            let served = handled > 0 ? "・接客\(handled)件・成功\(successes)件" : ""
            return "店長の仕事\(dutiesCompleted)件\(served)・工数\(workEffortUsed)"
        }
        if servicesCompleted > 0 { return "整備\(servicesCompleted)台・工数\(workEffortUsed)" }
        if handled > 0 { return "対応\(handled)件・成功\(successes)件・工数\(workEffortUsed)・粗利\(grossProfit.currency)" }
        return "実績なし"
    }
}

enum ResearchWorkKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case storeAnalysis
    case marketCauseAnalysis
    case competitorAnalysis
    case eventForecast
    case segmentSurvey
    case advertisingAnalysis

    var id: String { rawValue }
    var name: String {
        switch self {
        case .storeAnalysis: "自店舗分析"
        case .marketCauseAnalysis: "市場変動の原因分析"
        case .competitorAnalysis: "競合分析"
        case .eventForecast: "イベント発生予測"
        case .segmentSurvey: "地域・車種別相場調査"
        case .advertisingAnalysis: "広告効果分析"
        }
    }
    var requiredEffort: Int {
        switch self {
        case .storeAnalysis, .advertisingAnalysis: 3
        case .marketCauseAnalysis, .competitorAnalysis: 5
        case .eventForecast, .segmentSurvey: 7
        }
    }
    var validityWeeks: Int {
        switch self {
        case .storeAnalysis, .eventForecast: 1
        case .marketCauseAnalysis: 2
        case .competitorAnalysis, .segmentSurvey, .advertisingAnalysis: 4
        }
    }
}

struct ResearchWorkOrder: Identifiable, Codable, Hashable {
    let id: UUID
    var kind: ResearchWorkKind
    var targetName: String?
    var requiredEffort: Int
    var remainingEffort: Int
    var accumulatedSkillEffort: Int
    var completedEffort: Int
    var priority: Int
    var createdTurn: Int
    var repeats: Bool

    init(
        id: UUID = UUID(),
        kind: ResearchWorkKind,
        targetName: String? = nil,
        priority: Int = 0,
        createdTurn: Int,
        repeats: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.targetName = targetName
        requiredEffort = kind.requiredEffort
        remainingEffort = kind.requiredEffort
        accumulatedSkillEffort = 0
        completedEffort = 0
        self.priority = priority
        self.createdTurn = createdTurn
        self.repeats = repeats
    }
}

struct ResearchReportRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: ResearchWorkKind
    let targetName: String?
    let completedTurn: Int
    let expiresTurn: Int
    let accuracyPercent: Int
    let summary: String
    let payload: ResearchReportPayload
}

struct ResearchDriverFinding: Codable, Hashable {
    let name: String
    let direction: String
    let contributionRange: ClosedRange<Int>
}

struct ResearchForecastFinding: Codable, Hashable {
    let eventName: String
    let startTurnRange: ClosedRange<Int>
    let probabilityRange: ClosedRange<Int>
    let affectedIndicators: [String]
}

struct ResearchSegmentFinding: Codable, Hashable {
    let subject: String
    let demandRange: ClosedRange<Int>
    let priceChangeRange: ClosedRange<Int>
    let supplyChangeRange: ClosedRange<Int>
}

enum ResearchReportPayload: Codable, Hashable {
    case storeExposure(lines: [String])
    case marketCauses([ResearchDriverFinding])
    case competitor(lines: [String])
    case eventForecast([ResearchForecastFinding])
    case segmentSurvey([ResearchSegmentFinding])
    case advertising(lines: [String])

    var detailLines: [String] {
        switch self {
        case .storeExposure(let lines), .competitor(let lines), .advertising(let lines):
            lines
        case .marketCauses(let findings):
            findings.map {
                "\($0.name)：\($0.direction) \($0.contributionRange.lowerBound)〜\($0.contributionRange.upperBound)pt"
            }
        case .eventForecast(let findings):
            findings.map {
                "\($0.eventName)：\($0.startTurnRange.lowerBound)〜\($0.startTurnRange.upperBound)週目・確率\($0.probabilityRange.lowerBound)〜\($0.probabilityRange.upperBound)%・\($0.affectedIndicators.joined(separator: "／"))"
            }
        case .segmentSurvey(let findings):
            findings.map {
                "\($0.subject)：需要\($0.demandRange.lowerBound)〜\($0.demandRange.upperBound)%・価格\($0.priceChangeRange.lowerBound)〜\($0.priceChangeRange.upperBound)%・供給\($0.supplyChangeRange.lowerBound)〜\($0.supplyChangeRange.upperBound)%"
            }
        }
    }
}

enum WorkshopOverflowPolicy: String, Codable, CaseIterable, Identifiable {
    case wait
    case profitableOutsource
    case alwaysOutsource
    case skip

    var id: String { rawValue }
    var name: String {
        switch self {
        case .wait: "ベイが空くまで待機"
        case .profitableOutsource: "利益条件内なら外注"
        case .alwaysOutsource: "常に外注"
        case .skip: "加工せず販売"
        }
    }
}

enum OperationControlMode: String, Codable, CaseIterable, Identifiable {
    case owner
    case employee

    var id: String { rawValue }
    var name: String {
        switch self {
        case .owner: "オーナー対応"
        case .employee: "社員運用"
        }
    }
}

/// 店長が自分の判断で進める仕事。工数の範囲で、上から順に片づける。
enum ManagerDuty: String, Codable, Hashable {
    case hire, shareStock, clearStock

    /// 朝礼や売上の確認など、毎週必ず使う工数。
    static let routineEffort = 4

    var effort: Int {
        switch self {
        case .hire: 4
        case .shareStock: 2
        case .clearStock: 3
        }
    }
    var icon: String {
        switch self {
        case .hire: "person.badge.plus"
        case .shareStock: "arrow.left.arrow.right"
        case .clearStock: "hammer.fill"
        }
    }
}

/// 店長に任せる仕事の範囲。
struct ManagerMandate: Codable, Hashable {
    static let agedStockWeeksRange = 8...24
    static let clearanceLimitRange = 1...5
    /// 展示がこの台数以下の店からは、ほかの店へ車を回さない。
    static let minimumSharedStock = 5

    var fillsVacancies = true
    var sharesStock = true
    var clearsAgedStock = true
    /// この週数を過ぎても売れない車を、業者オークションへ出す。
    var agedStockWeeks = 12
    var monthlyClearanceLimit = 2
}

/// ほかの店へ移したほうが売れやすい在庫。保存データには含めない。
struct StockTransferIdea: Identifiable {
    let unit: InventoryBatch
    let sourceID: UUID
    let destinationID: UUID
    /// 今の店を1としたときの、移動先での売れやすさ。
    let lift: Double
    var id: UUID { unit.id }
}

struct ManagerActivity: Codable, Hashable {
    let turn: Int
    let duty: ManagerDuty
    let detail: String
}

struct StoreEmployee: Identifiable, Codable, Hashable {
    let id: UUID
    let name: String
    var salesSkill: Int
    var procurementSkill: Int
    var researchSkill: Int
    var serviceSkill: Int
    /// 店をまとめる力。店長の工数と、店員の定着を左右する。
    var managementSkill: Int
    var salesExperience: Int
    var procurementExperience: Int
    var researchExperience: Int
    var serviceExperience: Int
    var managementExperience: Int
    var monthlySalary: Int
    var commissionRate: Int
    var assignment: EmployeeAssignment
    var recentCommissions: [Int]
    var currentWeekPerformance: EmployeeWeeklyPerformance
    var lastWeekPerformance: EmployeeWeeklyPerformance
    var tenureWeeks: Int
    var lastTrainingTurn: Int?

    var assignedSkill: Int {
        switch assignment {
        case .sales: salesSkill
        case .procurement: procurementSkill
        case .research: researchSkill
        case .service: serviceSkill
        case .manager: managementSkill
        case .unassigned: overallSkill
        }
    }

    var weeklyWorkCapacity: Int {
        switch assignedSkill {
        case ..<45: 10
        case ..<60: 12
        case ..<75: 15
        case ..<88: 18
        default: 20
        }
    }

    var remainingWorkEffort: Int {
        max(0, weeklyWorkCapacity - currentWeekPerformance.workEffortUsed)
    }

    init(
        id: UUID = UUID(),
        name: String,
        salesSkill: Int,
        procurementSkill: Int,
        researchSkill: Int,
        serviceSkill: Int,
        managementSkill: Int = 40,
        monthlySalary: Int,
        commissionRate: Int = 2,
        assignment: EmployeeAssignment = .unassigned,
        salesExperience: Int = 0,
        procurementExperience: Int = 0,
        researchExperience: Int = 0,
        serviceExperience: Int = 0,
        managementExperience: Int = 0,
        recentCommissions: [Int] = [],
        currentWeekPerformance: EmployeeWeeklyPerformance = EmployeeWeeklyPerformance(),
        lastWeekPerformance: EmployeeWeeklyPerformance = EmployeeWeeklyPerformance(),
        tenureWeeks: Int = 0,
        lastTrainingTurn: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.salesSkill = salesSkill
        self.procurementSkill = procurementSkill
        self.researchSkill = researchSkill
        self.serviceSkill = serviceSkill
        self.managementSkill = managementSkill
        self.salesExperience = salesExperience
        self.procurementExperience = procurementExperience
        self.researchExperience = researchExperience
        self.serviceExperience = serviceExperience
        self.managementExperience = managementExperience
        self.monthlySalary = monthlySalary
        self.commissionRate = min(8, max(2, commissionRate))
        self.assignment = assignment
        self.recentCommissions = Array(recentCommissions.suffix(4))
        self.currentWeekPerformance = currentWeekPerformance
        self.lastWeekPerformance = lastWeekPerformance
        self.tenureWeeks = tenureWeeks
        self.lastTrainingTurn = lastTrainingTurn
    }

    init(
        id: UUID = UUID(),
        name: String,
        salesSkill: Int,
        appraisalSkill: Int,
        procurementSkill: Int? = nil,
        marketingSkill: Int? = nil,
        serviceSkill: Int? = nil,
        marketResearchSkill: Int? = nil,
        monthlySalary: Int,
        commissionRate: Int = 2,
        assignment: EmployeeAssignment = .unassigned,
        recentCommissions: [Int] = [],
        currentWeekPerformance: EmployeeWeeklyPerformance = EmployeeWeeklyPerformance(),
        lastWeekPerformance: EmployeeWeeklyPerformance = EmployeeWeeklyPerformance(),
        tenureWeeks: Int = 0,
        lastTrainingTurn: Int? = nil
    ) {
        self.init(
            id: id, name: name, salesSkill: salesSkill,
            procurementSkill: procurementSkill ?? (salesSkill + appraisalSkill) / 2,
            researchSkill: marketResearchSkill ?? marketingSkill ?? (salesSkill + appraisalSkill) / 2,
            serviceSkill: serviceSkill ?? appraisalSkill,
            monthlySalary: monthlySalary, commissionRate: commissionRate, assignment: assignment,
            recentCommissions: recentCommissions, currentWeekPerformance: currentWeekPerformance,
            lastWeekPerformance: lastWeekPerformance, tenureWeeks: tenureWeeks, lastTrainingTurn: lastTrainingTurn
        )
    }

    init(
        id: UUID = UUID(),
        name: String,
        salesSkill: Int,
        appraisalSkill: Int,
        procurementSkill: Int,
        marketingSkill: Int,
        serviceSkill: Int,
        marketResearchSkill: Int,
        managementSkill: Int = 40,
        compensation: EmployeeCompensationType,
        assignment: EmployeeAssignment = .unassigned,
        recentCommissions: [Int] = []
    ) {
        let resolvedResearch = (marketingSkill + marketResearchSkill) / 2
        let resolvedService = (appraisalSkill + serviceSkill) / 2
        let marketSalary = Self.marketSalary(
            sales: salesSkill,
            procurement: procurementSkill,
            research: resolvedResearch,
            service: resolvedService
        )
        self.init(
            id: id,
            name: name,
            salesSkill: salesSkill,
            procurementSkill: procurementSkill,
            researchSkill: resolvedResearch,
            serviceSkill: resolvedService,
            managementSkill: managementSkill,
            monthlySalary: Int((Double(marketSalary) * compensation.salaryFactor).rounded()),
            commissionRate: compensation.commissionRate,
            assignment: assignment,
            recentCommissions: recentCommissions
        )
    }

    var skills: [Int] { [salesSkill, procurementSkill, researchSkill, serviceSkill] }
    var marketValueSkill: Int {
        let sorted = skills.sorted(by: >)
        let average = Double(skills.reduce(0, +)) / Double(skills.count)
        return Int(
            (Double(sorted[0]) * 0.65 + Double(sorted[1]) * 0.20 + average * 0.15)
                .rounded()
        )
    }
    var overallSkill: Int { marketValueSkill }
    var marketMonthlySalary: Int {
        Self.marketSalary(
            sales: salesSkill,
            procurement: procurementSkill,
            research: researchSkill,
            service: serviceSkill
        )
    }
    var compensationType: EmployeeCompensationType {
        commissionRate >= GameTuning.Payroll.planCommissionPercent.performance
            ? .performance : commissionRate >= GameTuning.Payroll.planCommissionPercent.balanced ? .balanced : .fixed
    }
    /// 店長を任せている間だけ、月給に上乗せする手当。
    var managerAllowance: Int {
        GameTuning.Payroll.managerBaseAllowance
            + max(0, managementSkill - GameTuning.Payroll.managerAllowanceStartSkill) / GameTuning.Payroll.managerAllowanceSkillDivisor
    }
    var monthlyPay: Int { monthlySalary + (assignment == .manager ? managerAllowance : 0) }
    var recentTotalCompensation: Int { monthlyPay + recentCommissions.reduce(0, +) }
    /// 1台売ったときの歩合。1万円に満たない分は切り捨てる。
    func commission(onGrossProfit grossProfit: Int) -> Int { max(0, grossProfit) * commissionRate / 100 }
    var salesComposite: Double { Double(salesSkill) * 0.8 + Double(researchSkill) * 0.2 }
    var procurementComposite: Double { Double(procurementSkill) * 0.8 + Double(salesSkill) * 0.2 }
    var appraisalComposite: Double { Double(serviceSkill) }
    var marketingComposite: Double { Double(researchSkill) * 0.8 + Double(salesSkill) * 0.2 }
    var researchComposite: Double { Double(researchSkill) }
    var serviceComposite: Double { Double(serviceSkill) }
    var appraisalServiceSkill: Int {
        get { serviceSkill }
        set { serviceSkill = newValue }
    }
    var appraisalSkill: Int {
        get { serviceSkill }
        set { serviceSkill = newValue }
    }
    var marketingSkill: Int {
        get { researchSkill }
        set { researchSkill = newValue }
    }
    var marketResearchSkill: Int {
        get { researchSkill }
        set { researchSkill = newValue }
    }
    var appraisalExperience: Int {
        get { serviceExperience }
        set { serviceExperience = newValue }
    }
    var marketingExperience: Int {
        get { researchExperience }
        set { researchExperience = newValue }
    }
    var marketResearchExperience: Int {
        get { researchExperience }
        set { researchExperience = newValue }
    }
    var rankName: String {
        let best = skills.max() ?? 0
        if best >= 92 && overallSkill >= 76 { return "エース" }
        if best >= 84 { return "スペシャリスト" }
        if overallSkill >= 66 { return "中堅" }
        return "新人"
    }
    var specialtyName: String {
        let commercialSkills = [salesSkill, procurementSkill, researchSkill]
        guard serviceSkill > (commercialSkills.max() ?? 0) else {
            if procurementSkill > salesSkill && procurementSkill > researchSkill { return "仕入専門" }
            if researchSkill > salesSkill && researchSkill > procurementSkill { return "調査専門" }
            return "販売専門"
        }
        return "整備技術者"
    }

    private static func marketSalary(
        sales: Int,
        procurement: Int,
        research: Int,
        service: Int
    ) -> Int {
        let values = [sales, procurement, research, service]
        let sorted = values.sorted(by: >)
        let average = Double(values.reduce(0, +)) / Double(values.count)
        let weight = GameTuning.Payroll.marketSalaryWeight
        let marketValue = Double(sorted[0]) * weight.best + Double(sorted[1]) * weight.second + average * weight.average
        let specialistPremium = Double(max(0, sorted[0] - sorted[1] - GameTuning.Payroll.specialistStartGap))
            * GameTuning.Payroll.specialistPremiumPerSkill
        let salary = Int((GameTuning.Payroll.marketSalaryBase + marketValue * GameTuning.Payroll.marketSalaryPerSkill + specialistPremium).rounded())
        return min(GameTuning.Payroll.marketSalaryMaximum, max(GameTuning.Payroll.marketSalaryMinimum, salary))
    }
}

enum CustomerReviewChannel: String, Codable, Hashable {
    case buyer
    case seller

    var name: String {
        switch self {
        case .buyer: "販売客"
        case .seller: "買取客"
        }
    }
}

enum CustomerReviewMetric: Hashable {
    case salesPrice
    case vehicle
    case purchaseOffer
    case service
}

struct CustomerReview: Identifiable, Codable, Hashable {
    let id: UUID
    let customerID: UUID
    let createdTurn: Int
    let channel: CustomerReviewChannel
    let salesPriceScore: Int?
    let vehicleScore: Int?
    let purchaseOfferScore: Int?
    let serviceScore: Int
    let overallScore: Int
    let comment: String

    init(
        id: UUID = UUID(),
        customerID: UUID,
        createdTurn: Int,
        channel: CustomerReviewChannel,
        salesPriceScore: Int? = nil,
        vehicleScore: Int? = nil,
        purchaseOfferScore: Int? = nil,
        serviceScore: Int,
        overallScore: Int,
        comment: String
    ) {
        self.id = id
        self.customerID = customerID
        self.createdTurn = createdTurn
        self.channel = channel
        self.salesPriceScore = salesPriceScore
        self.vehicleScore = vehicleScore
        self.purchaseOfferScore = purchaseOfferScore
        self.serviceScore = serviceScore
        self.overallScore = overallScore
        self.comment = comment
    }
}

struct StorePurchasePolicy: Codable, Hashable {
    var weeklyBudget: Int
    var spentBudget: Int
    var minimumGrossProfit: Int
    var categories: Set<VehicleCategory>
    var modelIDs: Set<String>

    static let standard = StorePurchasePolicy(
        weeklyBudget: GameTuning.StaffBuying.storePurchaseWeeklyBudget,
        spentBudget: 0,
        minimumGrossProfit: GameTuning.StaffBuying.storePurchaseMinimumGross,
        categories: Set(VehicleCategory.allCases),
        modelIDs: []
    )

    var remainingBudget: Int {
        max(0, weeklyBudget - spentBudget)
    }

    func matches(category: VehicleCategory, modelID: String) -> Bool {
        categories.contains(category) && (modelIDs.isEmpty || modelIDs.contains(modelID))
    }
}

enum StorePurchaseDecision: Hashable {
    case acceptableAtAsking(price: Int, expectedGrossProfit: Int)
    case counteroffer(price: Int, percent: Int, expectedGrossProfit: Int)
    case decline

    var recommendedOfferPercent: Int? {
        switch self {
        case .acceptableAtAsking: 100
        case .counteroffer(_, let percent, _): percent
        case .decline: nil
        }
    }

    var recommendedPrice: Int? {
        switch self {
        case .acceptableAtAsking(let price, _), .counteroffer(let price, _, _): price
        case .decline: nil
        }
    }
}

struct PlotLeaseContract: Identifiable, Codable, Hashable {
    var id: Int { plotID }
    let plotID: Int
    var monthlyRent: Int
    var nextReviewTurn: Int
    var announcedMonthlyRent: Int?
}

struct Store: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    let plotID: Int
    var plotIDs: [Int]
    var type: StoreType
    var acquisition: AcquisitionMode
    var leaseContracts: [PlotLeaseContract]
    var marketPolicy: StoreMarketPolicy
    var pendingMarketPolicy: StoreMarketPolicy?
    var expertise: BusinessExpertise
    var facilities: Set<StoreFacility>
    var inventory: [InventoryBatch]
    var employees: [StoreEmployee]
    /// 担当ごとに置くと決めた人数。退職で下回った分が欠員になる。
    var staffingPlan: [EmployeeAssignment: Int] = [:]
    var managerMandate = ManagerMandate()
    var managerActivities: [ManagerActivity] = []
    var advertising: Int
    var priceIndex: Double
    var reputation: Double
    var serviceAllocation: Double
    var salesControlMode: OperationControlMode
    var procurementControlMode: OperationControlMode
    var researchControlMode: OperationControlMode
    var serviceControlMode: OperationControlMode
    var storePurchasePolicy: StorePurchasePolicy
    var automaticServiceTargetQuality: Int
    var lastSales: Int
    var lastRevenue: Int
    var lastProfit: Int
    var satisfaction: Int
    var causes: [ResultCause]
    var openingMonthsRemaining: Int?
    var pendingType: StoreType?
    var renovationMonthsRemaining: Int?
    var pendingManualSales: Int
    var pendingManualRevenue: Int
    var pendingManualCOGS: Int
    var pendingCustomizationRevenue: Int
    var pendingCustomizationCOGS: Int
    var pendingManualNegotiations: Int
    var pendingPurchaseNegotiations: Int
    var weeklyBuyerArrivals: Int
    var weeklySellerArrivals: Int
    /// この店で車を買い、車検や買い替えで戻ってくるお客さん。
    var customers: [ServiceCustomer] = []
    var carePlan = CustomerCarePlan.none
    /// 直近12週に受けた車検と点検。新しい週が先頭。
    var afterServiceWeeks: [AfterServiceWeek] = []
    var customerReviews: [CustomerReview]
    var segmentRecords: [MarketSegmentKey: [SegmentWeekRecord]] = [:]
    var certifiedSpecialties: Set<MarketProductKind> = []
    var completedProjects: [WorkshopProjectKind: Int] = [:]
    var lifetimeProductSales: [MarketProductKind: Int] = [:]
    var marketRepositioningWeeks: Int = 0
    var inventorySaleCampaign: InventorySaleCampaign?
    var inventorySaleCooldownWeeks: Int = 0
    var researchWorkOrders: [ResearchWorkOrder]
    var researchReports: [ResearchReportRecord]
    var workshopOverflowPolicy: WorkshopOverflowPolicy

    init(name: String, plotID: Int, plotIDs: [Int]? = nil, type: StoreType, acquisition: AcquisitionMode, leaseContracts: [PlotLeaseContract] = [], marketPolicy: StoreMarketPolicy = StoreMarketPolicy(), facilities: Set<StoreFacility> = [], inventory: [InventoryBatch], employees: [StoreEmployee] = [], openingMonthsRemaining: Int? = nil) {
        id = UUID()
        self.name = name
        self.plotID = plotID
        self.plotIDs = plotIDs ?? [plotID]
        self.type = type
        self.acquisition = acquisition
        self.leaseContracts = leaseContracts
        self.marketPolicy = marketPolicy
        pendingMarketPolicy = nil
        expertise = BusinessExpertise()
        self.facilities = facilities
        self.inventory = inventory
        self.employees = employees
        advertising = 0
        priceIndex = 1.0
        reputation = 0.65
        serviceAllocation = 0.35
        salesControlMode = .owner
        procurementControlMode = .owner
        researchControlMode = .owner
        serviceControlMode = .owner
        storePurchasePolicy = .standard
        automaticServiceTargetQuality = 85
        lastSales = 0
        lastRevenue = 0
        lastProfit = 0
        satisfaction = 0
        causes = []
        self.openingMonthsRemaining = openingMonthsRemaining
        pendingType = nil
        renovationMonthsRemaining = nil
        pendingManualSales = 0
        pendingManualRevenue = 0
        pendingManualCOGS = 0
        pendingCustomizationRevenue = 0
        pendingCustomizationCOGS = 0
        pendingManualNegotiations = 0
        pendingPurchaseNegotiations = 0
        weeklyBuyerArrivals = 0
        weeklySellerArrivals = 0
        customerReviews = []
        certifiedSpecialties = []
        completedProjects = [:]
        lifetimeProductSales = [:]
        inventorySaleCampaign = nil
        inventorySaleCooldownWeeks = 0
        researchWorkOrders = []
        researchReports = []
        workshopOverflowPolicy = .profitableOutsource
    }

    var inventoryCount: Int { inventory.reduce(0) { $0 + $1.count } }
    var staff: Int { employees.count }
    var employeeMonthlyPayroll: Int { employees.reduce(0) { $0 + $1.monthlyPay } }
    var manager: StoreEmployee? { employees.first { $0.assignment == .manager } }
    func headcount(_ role: EmployeeAssignment) -> Int { employees.filter { $0.assignment == role }.count }
    func openings(_ role: EmployeeAssignment) -> Int { max(0, staffingPlan[role, default: 0] - headcount(role)) }
    var vacancies: [EmployeeAssignment] {
        EmployeeAssignment.staffedRoles.flatMap { Array(repeating: $0, count: openings($0)) }
    }
    var facilityMonthlyCost: Int { facilities.reduce(0) { $0 + $1.monthlyCost } }
    /// 店舗・設備と、固定客への案内にかかる月の固定費。
    var overheadMonthlyCost: Int { type.monthlyFixedCost + facilityMonthlyCost + carePlan.monthlyCost }
    var facilityInvestment: Int { facilities.reduce(0) { $0 + $1.installationCost } }
    var serviceBays: Int { type.baseServiceBays + facilities.reduce(0) { $0 + $1.serviceBays } }
    var customizationBays: Int { facilities.reduce(0) { $0 + $1.customizationBays } }
    var workshopBays: Int { serviceBays + customizationBays }
    func bays(for kind: WorkshopProjectKind) -> Int {
        switch kind {
        case .basicService, .repair, .refurbishment: serviceBays
        case .camperConversion, .workConversion, .outdoorConversion,
             .streetTuning, .driftTuning, .circuitTuning,
             .liftSeatConversion, .wheelchairConversion,
             .mobileSalesConversion, .kitchenCarConversion: customizationBays
        }
    }
    var weeklyWorkshopLabor: Int {
        employees.filter { $0.assignment == .service }.reduce(0) { $0 + $1.remainingWorkEffort }
    }
    var derivedBusinessName: String {
        let bestCategory = expertise.categories.max(by: { $0.value < $1.value })
        let bestPurpose = expertise.purposes.max(by: { $0.value < $1.value })
        let bestProject = expertise.productization.max(by: { $0.value < $1.value })
        let bestSource = expertise.procurementSources.max(by: { $0.value < $1.value })
        let choices: [(Double, String)] = [
            bestCategory.map { ($0.value, "\($0.key.name)に強い店") },
            bestPurpose.map { ($0.value, "\($0.key.name)に強い店") },
            bestProject.map { ($0.value, "\($0.key.name)に強い店") },
            bestSource.map { ($0.value, "\($0.key.name)に強い店") }
        ].compactMap { $0 }
        guard let best = choices.max(by: { $0.0 < $1.0 }), best.0 >= 15 else { return "総合中古車店" }
        return best.1
    }
    var isOperational: Bool { openingMonthsRemaining == nil }
    var isRenovating: Bool { pendingType != nil && renovationMonthsRemaining != nil }
    var manualSalesThisWeek: Int { pendingManualSales }
    var manualNegotiationsThisWeek: Int { pendingManualNegotiations }
    var purchaseNegotiationsThisWeek: Int { pendingPurchaseNegotiations }
    var buyerArrivalsThisWeek: Int { weeklyBuyerArrivals }
    var sellerArrivalsThisWeek: Int { weeklySellerArrivals }
    var weeklyVisitorCount: Int { buyerArrivalsThisWeek + sellerArrivalsThisWeek }
    var trafficLevel: StoreTrafficLevel { .from(visitorCount: weeklyVisitorCount) }
    var usedOpportunitiesThisWeek: Int { manualNegotiationsThisWeek + purchaseNegotiationsThisWeek }
    var reviewCount: Int { customerReviews.count }
    var averageReviewScore: Int? {
        guard !customerReviews.isEmpty else { return nil }
        return Int((Double(customerReviews.reduce(0) { $0 + $1.overallScore }) / Double(customerReviews.count)).rounded())
    }
    var reviewRating: Double? { averageReviewScore.map { Double($0) / 20 } }
    var reviewRatingText: String { reviewRating.map { String(format: "%.1f", $0) } ?? "未評価" }

    func reviewScore(for metric: CustomerReviewMetric) -> Int? {
        let values: [Int] = customerReviews.compactMap { review in
            switch metric {
            case .salesPrice: review.salesPriceScore
            case .vehicle: review.vehicleScore
            case .purchaseOffer: review.purchaseOfferScore
            case .service: review.serviceScore
            }
        }
        guard !values.isEmpty else { return nil }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    func customerReviewAttraction(for channel: CustomerReviewChannel) -> Double {
        let reviews = customerReviews.filter { $0.channel == channel }
        guard !reviews.isEmpty else { return 1 }
        let average = Double(reviews.reduce(0) { $0 + $1.overallScore }) / Double(reviews.count)
        let confidence = min(1, Double(reviews.count) / 10)
        return min(1.28, max(0.68, 1 + (average - 70) / 100 * confidence))
    }

    var reviewManagementAdvice: String {
        guard !customerReviews.isEmpty else {
            return "まだ来店客の評価はありません。最初の接客・査定・価格提示が店舗の評判を作ります"
        }
        let salesPrice = reviewScore(for: .salesPrice)
        let vehicle = reviewScore(for: .vehicle)
        let purchase = reviewScore(for: .purchaseOffer)
        let service = reviewScore(for: .service)
        if let purchase, purchase >= 85, lastProfit < 0 {
            return "高額買取で買取客の評判は高い一方、利益を圧迫しています。査定・整備体制と買取上限を見直しましょう"
        }
        if let salesPrice, salesPrice < 60 {
            return "販売価格への低評価が客足を下げています。価格指数・値引き方針・付加価値のバランスを見直しましょう"
        }
        if let vehicle, vehicle < 60 {
            return "車両品質・品揃えへの不満が目立ちます。整備品質と地域需要に合う在庫を優先しましょう"
        }
        if let service, service < 60 {
            return "接客・未対応への不満が客足を下げています。担当者配置と週間対応枠を増やしましょう"
        }
        if let purchase, purchase < 60 {
            return "買取価格への評価が低く、売却客を競合へ逃しています。採算を守りつつ提示条件を改善しましょう"
        }
        return "口コミは安定しています。高評価項目を維持しながら、最も低い項目を次の改善対象にしましょう"
    }
    var visualTier: Int {
        let profitTier = lastProfit >= 500 ? 2 : lastProfit >= 120 ? 1 : 0
        let reputationTier = reputation >= 0.95 ? 1 : 0
        return min(4, max(1, 1 + profitTier + reputationTier))
    }
}

// MARK: - 固定客

/// 車を買ってくれたお客さん。車検の時期が来るたびに、店へ戻るか、買い替えるか、よその店へ移るかを決める。
struct ServiceCustomer: Codable, Hashable {
    let modelID: String
    let category: VehicleCategory
    let modelYear: Int
    /// 販売したときの走行距離と状態。
    let mileage: Int
    let quality: Double
    let soldTurn: Int
    var inspectionTurn: Int
    var inspections = 0
    /// 前の車検より後に、この店で点検や修理を受けた。
    var hadCheckup = false

    var replacementRate: Double {
        GameTuning.LoyalCustomers.replacementRates[min(inspections, GameTuning.LoyalCustomers.replacementRates.count - 1)]
    }
    func isCheckupDue(at turn: Int) -> Bool { GameTuning.LoyalCustomers.checkupLeads.contains(inspectionTurn - turn) }
}

/// 固定客の整備1件の代金と費用。車検は税金・保険・交換部品を含む総額、点検はオイルやタイヤの交換と修理をならした額。
struct ServiceTicket: Hashable {
    let price: Int
    let cost: Int
    /// 整備担当が使う工数。
    let work: Int

    var gross: Int { price - cost }
    var outsourced: ServiceTicket { ServiceTicket(price: price, cost: price - GameTuning.LoyalCustomers.referralFee, work: 0) }

    static func inspection(_ category: VehicleCategory, isPremium: Bool) -> ServiceTicket {
        let amounts: (price: Int, cost: Int) = switch category {
        case .kei: GameTuning.LoyalCustomers.inspectionTicket.kei
        case .compact: GameTuning.LoyalCustomers.inspectionTicket.compact
        case .sedan: GameTuning.LoyalCustomers.inspectionTicket.sedan
        case .minivan: GameTuning.LoyalCustomers.inspectionTicket.minivan
        case .suv, .pickup: GameTuning.LoyalCustomers.inspectionTicket.suvAndPickup
        case .sports: GameTuning.LoyalCustomers.inspectionTicket.sports
        }
        return ticket(amounts, isPremium: isPremium, work: GameTuning.LoyalCustomers.inspectionWork)
    }

    static func checkup(_ category: VehicleCategory, isPremium: Bool) -> ServiceTicket {
        let amounts: (price: Int, cost: Int) = switch category {
        case .kei: GameTuning.LoyalCustomers.checkupTicket.kei
        case .compact, .sedan: GameTuning.LoyalCustomers.checkupTicket.compactAndSedan
        case .minivan, .suv, .pickup: GameTuning.LoyalCustomers.checkupTicket.minivanSuvAndPickup
        case .sports: GameTuning.LoyalCustomers.checkupTicket.sports
        }
        return ticket(amounts, isPremium: isPremium, work: GameTuning.LoyalCustomers.checkupWork)
    }

    private static func ticket(_ amounts: (price: Int, cost: Int), isPremium: Bool, work: Int) -> ServiceTicket {
        let rate = isPremium ? GameTuning.LoyalCustomers.premiumTicketMultiplier : 1
        return ServiceTicket(
            price: Int((Double(amounts.price) * rate).rounded()),
            cost: Int((Double(amounts.cost) * rate).rounded()),
            work: work
        )
    }
}

/// 固定客に車検や点検の時期を知らせる方法。
enum CustomerCarePlan: String, Codable, CaseIterable, Identifiable {
    case none, mail, call

    var id: String { rawValue }
    var name: String {
        switch self {
        case .none: "案内しない"
        case .mail: "はがき"
        case .call: "電話"
        }
    }
    var monthlyCost: Int {
        switch self {
        case .none: 0
        case .mail: GameTuning.LoyalCustomers.carePlanMonthlyCost.mail
        case .call: GameTuning.LoyalCustomers.carePlanMonthlyCost.call
        }
    }
    /// 車検で戻ってくる割合の上乗せ。
    var returnBonus: Double {
        switch self {
        case .none: 0
        case .mail: GameTuning.LoyalCustomers.carePlanReturnBonus.mail
        case .call: GameTuning.LoyalCustomers.carePlanReturnBonus.call
        }
    }
    /// 半年ごとの点検や修理に来る割合。
    var checkupRate: Double {
        switch self {
        case .none: GameTuning.LoyalCustomers.carePlanCheckupRate.none
        case .mail: GameTuning.LoyalCustomers.carePlanCheckupRate.mail
        case .call: GameTuning.LoyalCustomers.carePlanCheckupRate.call
        }
    }
}

/// 1店舗が1週間に迎えた固定客の記録。
struct AfterServiceWeek: Codable, Hashable {
    let turn: Int
    var inspections = 0
    /// 自社で受けられず、提携工場へ回した車検。
    var outsourcedInspections = 0
    var checkups = 0
    /// 買い替えの商談に進んだ客と、よその店へ移った客。
    var replacements = 0
    var departures = 0
    var revenue = 0
    var cost = 0

    var grossProfit: Int { revenue - cost }
    var returned: Int { inspections + outsourcedInspections + replacements }
    var isEmpty: Bool { returned + checkups + departures == 0 }
}

extension Store {
    /// 整備ベイと整備担当がそろい、車検と点検を自社で受けられる店。
    var handlesInspections: Bool { serviceBays > 0 && headcount(.service) > 0 }

    /// 車検の時期を迎えた客が店へ戻る割合。
    func inspectionReturnRate(hadCheckup: Bool) -> Double {
        let service = Double((reviewScore(for: .service) ?? 70) - 70) * 0.004
        let rate = GameTuning.LoyalCustomers.baseReturnRate + (handlesInspections ? GameTuning.LoyalCustomers.inHouseReturnBonus : 0) + carePlan.returnBonus
            + (hadCheckup ? GameTuning.LoyalCustomers.checkupReturnBonus : 0)
            + min(GameTuning.LoyalCustomers.reviewMaximumReturnEffect, max(-GameTuning.LoyalCustomers.reviewMaximumReturnEffect, service))
        return min(GameTuning.LoyalCustomers.maximumReturnRate, rate)
    }

    func inspectionsDue(within weeks: Int, from turn: Int) -> Int {
        customers.reduce(0) { $0 + ($1.inspectionTurn - turn <= weeks ? 1 : 0) }
    }
}

struct ResultCause: Identifiable, Codable, Hashable {
    let id: UUID
    let title: String
    let effect: Double
    init(_ title: String, _ effect: Double) { id = UUID(); self.title = title; self.effect = effect }
}

struct Competitor: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var strategy: String
    var colorHex: String
    var cash: Int
    var branches: [CompetitorBranch]
    var strength: Double
    var category: VehicleCategory
    var salesAbility: Int
    var procurementAbility: Int
    var researchAbility: Int
    var serviceAbility: Int
    var expertise: BusinessExpertise
    var profitableSegmentWeeks: [VehicleCategory: Int]
    var targetInventoryShare: [VehicleCategory: Double]
    var segmentResponseWeeks: [MarketSegmentKey: Int] = [:]
    var segmentTargetShare: [MarketSegmentKey: Double] = [:]
    var segmentRecords: [MarketSegmentKey: [SegmentWeekRecord]] = [:]
    var segmentUnprofitableWeeks: [MarketSegmentKey: Int] = [:]
    var isMarketEntrant: Bool = false
    var cashShortageWeeks: Int = 0
    var unprofitableWeeks: Int = 0
    var staffEvents: [CompetitorStaffEvent] = []

    var plotIDs: [Int] {
        get { branches.map(\.plotID) }
        set {
            let existing = Dictionary(uniqueKeysWithValues: branches.map { ($0.plotID, $0) })
            branches = newValue.map { plotID in
                existing[plotID] ?? CompetitorBranch(
                    plotID: plotID, capacity: 24, inventory: [], priceIndex: 1,
                    advertising: 90, reputation: 0.68, facilities: [],
                    marketPolicy: StoreMarketPolicy(priorityCategories: [category], targetPurpose: .general, acceptedConditions: [.normal]),
                    expertise: BusinessExpertise(), lastRevenue: 0, lastProfit: 0
                )
            }
        }
    }

    init(id: UUID = UUID(), name: String, strategy: String, colorHex: String, cash: Int, plotIDs: [Int], strength: Double, category: VehicleCategory, salesAbility: Int = 70, procurementAbility: Int = 70, researchAbility: Int = 70, serviceAbility: Int = 65, expertise: BusinessExpertise = BusinessExpertise(), profitableSegmentWeeks: [VehicleCategory: Int] = [:], targetInventoryShare: [VehicleCategory: Double] = [:]) {
        self.id = id
        self.name = name
        self.strategy = strategy
        self.colorHex = colorHex
        self.cash = cash
        self.branches = []
        self.strength = strength
        self.category = category
        self.salesAbility = salesAbility
        self.procurementAbility = procurementAbility
        self.researchAbility = researchAbility
        self.serviceAbility = serviceAbility
        self.expertise = expertise
        self.profitableSegmentWeeks = profitableSegmentWeeks
        self.targetInventoryShare = targetInventoryShare.isEmpty ? [category: 0.55] : targetInventoryShare
        self.plotIDs = plotIDs
    }
}

enum PriceWarResponse: String, Codable, CaseIterable, Identifiable, Hashable {
    case counterSale
    case brandDefense

    var id: String { rawValue }
    var name: String {
        switch self {
        case .counterSale: "対抗セール"
        case .brandDefense: "ブランド防衛"
        }
    }
    var detail: String {
        switch self {
        case .counterSale: "期間中は売価を4%下げ、成約率と集客を回復"
        case .brandDefense: "広告と保証訴求で価格を維持し、評判を上げる"
        }
    }
    var icon: String {
        switch self {
        case .counterSale: "tag.fill"
        case .brandDefense: "shield.checkered"
        }
    }
}

struct PriceWarChallenge: Identifiable, Codable, Hashable {
    let id: UUID
    let competitorID: UUID
    let district: DistrictKind
    let startedTurn: Int
    let expiresTurn: Int
    let intensity: Double
    var response: PriceWarResponse?

    init(id: UUID = UUID(), competitorID: UUID, district: DistrictKind, startedTurn: Int, expiresTurn: Int, intensity: Double, response: PriceWarResponse? = nil) {
        self.id = id
        self.competitorID = competitorID
        self.district = district
        self.startedTurn = startedTurn
        self.expiresTurn = expiresTurn
        self.intensity = intensity
        self.response = response
    }

    func isActive(at turn: Int) -> Bool { turn >= startedTurn && turn < expiresTurn }
    func remainingWeeks(at turn: Int) -> Int { max(0, expiresTurn - turn) }
}

struct RivalTalentOffer: Identifiable, Hashable {
    let competitorID: UUID
    let employee: StoreEmployee
    let signingCost: Int

    var id: UUID { employee.id }
}

struct CompetitorAcquisitionOffer: Identifiable, Hashable {
    let competitorID: UUID
    let plotID: Int
    let cost: Int

    var id: Int { plotID }
}

struct ProcurementReportLine: Identifiable, Codable, Hashable {
    let id: UUID
    let instructionID: UUID
    let storeID: UUID
    let instructionName: String
    let source: ProcurementSource?
    let acquiredCount: Int
    let spent: Int
    let reserved: Int
    let result: String

    init(
        id: UUID = UUID(),
        instructionID: UUID,
        storeID: UUID,
        instructionName: String,
        source: ProcurementSource?,
        acquiredCount: Int,
        spent: Int,
        reserved: Int,
        result: String
    ) {
        self.id = id
        self.instructionID = instructionID
        self.storeID = storeID
        self.instructionName = instructionName
        self.source = source
        self.acquiredCount = acquiredCount
        self.spent = spent
        self.reserved = reserved
        self.result = result
    }
}

struct StoreWeeklyResult: Identifiable, Codable, Hashable {
    let storeID: UUID
    let storeName: String
    let sales: Int
    let revenue: Int
    let operatingProfit: Int
    let causes: [ResultCause]

    var id: UUID { storeID }
}

struct WeeklySalesSummary: Codable, Hashable {
    let negotiations: Int
    let sales: Int
    let missedBuyers: Int
    let tradeIns: Int
    let claimCount: Int
    let claimCost: Int
}

enum VehicleTransactionRecord: Identifiable, Codable, Hashable {
    struct Sale: Codable, Hashable {
        let channel: String
        let salePrice: Int
        let bookCost: Int
        let cashImpact: Int
        var grossProfit: Int { salePrice - bookCost }
    }

    struct Acquisition: Codable, Hashable {
        let source: ProcurementSource
        let paidAmount: Int
        let cashImpact: Int
        let expectedSalePrice: Int
        let expectedCustomizationCost: Int
        let expectedGrossProfit: Int
        let arrivalTurn: Int?
        let dispositionPlan: InventoryDispositionPlan
    }

    case sale(id: UUID, turn: Int, storeID: UUID, storeName: String, modelID: String, category: VehicleCategory, powertrain: VehiclePowertrain, productState: VehicleProductState, count: Int, detail: Sale)
    case acquisition(id: UUID, turn: Int, storeID: UUID, storeName: String, modelID: String, category: VehicleCategory, powertrain: VehiclePowertrain, count: Int, detail: Acquisition)

    var id: UUID {
        switch self {
        case .sale(let id, _, _, _, _, _, _, _, _, _), .acquisition(let id, _, _, _, _, _, _, _, _): id
        }
    }
    var turn: Int {
        switch self {
        case .sale(_, let turn, _, _, _, _, _, _, _, _), .acquisition(_, let turn, _, _, _, _, _, _, _): turn
        }
    }
    var storeName: String {
        switch self {
        case .sale(_, _, _, let storeName, _, _, _, _, _, _), .acquisition(_, _, _, let storeName, _, _, _, _, _): storeName
        }
    }
    var modelID: String {
        switch self {
        case .sale(_, _, _, _, let modelID, _, _, _, _, _), .acquisition(_, _, _, _, let modelID, _, _, _, _): modelID
        }
    }
    var vehicleName: String { VehicleCatalog.entry(id: modelID)?.fullName ?? modelID }
}

struct WeeklyVehicleCashSummary: Codable, Hashable {
    let salesRevenue: Int
    let salesCashReceived: Int
    let acquisitionValue: Int
    let acquisitionCashPaid: Int
    let tradeInAllowance: Int
    let netVehicleCash: Int

    static let empty = WeeklyVehicleCashSummary(
        salesRevenue: 0,
        salesCashReceived: 0,
        acquisitionValue: 0,
        acquisitionCashPaid: 0,
        tradeInAllowance: 0,
        netVehicleCash: 0
    )
}

struct NewspaperArticle: Identifiable, Codable, Hashable {
    let id: UUID
    let section: String
    let headline: String
    let body: String
    let systemImage: String
    let isPositive: Bool
    let researchKind: ResearchWorkKind?

    init(id: UUID = UUID(), section: String, headline: String, body: String, systemImage: String, isPositive: Bool = true, researchKind: ResearchWorkKind? = nil) {
        self.id = id
        self.section = section
        self.headline = headline
        self.body = body
        self.systemImage = systemImage
        self.isPositive = isPositive
        self.researchKind = researchKind
    }
}

struct NewspaperMarketFact: Identifiable, Codable, Hashable {
    let id: String
    let kind: EconomicMetricKind
    let label: String
    let value: String
    let direction: String
    let severity: EconomicSeverity
    let history: [NewspaperMetricPoint]
}

struct NewspaperMetricPoint: Identifiable, Codable, Hashable {
    var id: Int { turn }
    let turn: Int
    let value: Double
}

struct MarketNewspaperIssue: Identifiable, Codable, Hashable {
    let id: UUID
    let year: Int
    let month: Int
    let week: Int
    let turn: Int
    let leadHeadline: String
    let isBreaking: Bool
    let articles: [NewspaperArticle]
    let facts: [NewspaperMarketFact]
}

enum WeeklyReportCategory: String, CaseIterable, Identifiable {
    case procurement
    case sales
    case operations
    case market
    case management

    var id: String { rawValue }

    var title: String {
        switch self {
        case .procurement: "仕入れレポート"
        case .sales: "販売レポート"
        case .operations: "店舗・人員レポート"
        case .market: "市場レポート"
        case .management: "経営レポート"
        }
    }

    var icon: String {
        switch self {
        case .procurement: "car.badge.gearshape"
        case .sales: "person.crop.circle.badge.checkmark"
        case .operations: "building.2.crop.circle"
        case .market: "chart.line.uptrend.xyaxis"
        case .management: "briefcase.fill"
        }
    }

    static func category(for note: String) -> WeeklyReportCategory {
        let procurementTerms = ["仕入", "店舗買取", "入庫", "落札", "入札", "業者間", "AA", "ネット市場", "下取り車"]
        if procurementTerms.contains(where: note.contains) { return .procurement }

        let salesTerms = ["販売", "商談", "成約", "出品車", "受注", "クレーム", "販売客"]
        if salesTerms.contains(where: note.contains) { return .sales }

        let marketTerms = ["市場", "競合", "ガソリン", "日経", "需要", "価格戦争", "新型", "地価"]
        if marketTerms.contains(where: note.contains) { return .market }

        let operationsTerms = ["社員", "整備", "完成", "建設", "改装", "店舗外観", "開店", "引き抜き", "仕入担当"]
        if operationsTerms.contains(where: note.contains) { return .operations }

        return .management
    }
}

struct MonthlyReport: Identifiable, Codable, Hashable {
    let id: UUID
    let year: Int
    let month: Int
    var week: Int
    let sales: Int
    let revenue: Int
    let costOfSales: Int
    let grossProfit: Int
    let personnel: Int
    let rent: Int
    let advertising: Int
    let depreciation: Int
    let fixedCosts: Int
    let interest: Int
    let customerClaims: Int
    let operatingProfit: Int
    let cashChange: Int
    /// 売上総利益のうち、固定客の車検・点検・修理で得た分。
    let serviceGrossProfit: Int
    let averageInventoryWeeks: Double
    let headline: String
    let notes: [String]
    let procurement: [ProcurementReportLine]
    let storeResults: [StoreWeeklyResult]
    let salesSummary: WeeklySalesSummary
    let vehicleCashSummary: WeeklyVehicleCashSummary
    let vehicleTransactions: [VehicleTransactionRecord]

    func notes(in category: WeeklyReportCategory) -> [String] {
        notes.filter { WeeklyReportCategory.category(for: $0) == category }
    }
}

struct WeeklyReportComparison: Hashable {
    let sales: Int
    let revenue: Int
    let grossProfit: Int
    let operatingProfit: Int
    let cashChange: Int
    let averageInventoryWeeks: Double
}

struct MonthlyPLReport: Identifiable, Codable, Hashable {
    let id: UUID
    let year: Int
    let month: Int
    let weeklyReports: [MonthlyReport]
    let sales: Int
    let revenue: Int
    let costOfSales: Int
    let grossProfit: Int
    let personnel: Int
    let rent: Int
    let advertising: Int
    let depreciation: Int
    let fixedCosts: Int
    let interest: Int
    let customerClaims: Int
    let operatingProfit: Int
    let cashChange: Int
    let averageInventoryWeeks: Double
    let endingCash: Int
    let debt: Int
    let inventoryAssets: Int
    let companyValue: Int

    var serviceGrossProfit: Int { weeklyReports.reduce(0) { $0 + $1.serviceGrossProfit } }

    var grossMargin: Double {
        guard revenue > 0 else { return 0 }
        return Double(grossProfit) / Double(revenue)
    }

    var operatingMargin: Double {
        guard revenue > 0 else { return 0 }
        return Double(operatingProfit) / Double(revenue)
    }
}

struct SpecialtyBrandProfile: Identifiable, Hashable {
    let productKind: MarketProductKind
    let recognition: Int
    let expertise: Int
    let recentSales: Int
    let firstMoverBonusPercent: Int

    var id: MarketProductKind { productKind }

    var tierName: String {
        switch recognition {
        case 80...: "全国指名ブランド"
        case 60...: "地域トップブランド"
        case 40...: "専門店として定着"
        case 20...: "地域で認知"
        default: "ブランド育成中"
        }
    }
}

/// 認定を受けられる専門店。狙う客・改装の種類・扱う商品をひとまとめにする。
enum SpecialtyShop: String, CaseIterable, Identifiable, Hashable {
    case outdoor, work, welfare, mobileBusiness, camper, sports, classic

    /// クラシックの持ち込み依頼が届き始める、リストアの技術。
    static let classicOrderExpertise = 15

    init?(productKind: MarketProductKind) {
        guard let shop = Self.allCases.first(where: { $0.productKinds.contains(productKind) }) else { return nil }
        self = shop
    }

    /// 店の方針に合う専門店。用途を問わないクラシックは対象外。
    init?(purpose: CustomerPurpose) {
        guard let shop = Self.allCases.first(where: { $0.purposes.contains(purpose) }) else { return nil }
        self = shop
    }

    var id: String { rawValue }

    var name: String {
        switch self {
        case .outdoor: "アウトドア専門店"
        case .work: "商用車専門店"
        case .welfare: "福祉車両専門店"
        case .mobileBusiness: "移動販売車専門店"
        case .camper: "キャンピングカー専門店"
        case .sports: "スポーツ専門店"
        case .classic: "クラシック専門店"
        }
    }

    var icon: String {
        switch self {
        case .outdoor: "mountain.2.fill"
        case .work: "shippingbox.fill"
        case .welfare: "figure.roll"
        case .mobileBusiness: "truck.box.fill"
        case .camper: "tent.fill"
        case .sports: "flag.checkered"
        case .classic: "clock.arrow.circlepath"
        }
    }

    var productKinds: [MarketProductKind] {
        switch self {
        case .outdoor: [.outdoor]
        case .work: [.workCargo]
        case .welfare: [.welfare]
        case .mobileBusiness: [.mobileSales, .kitchenCar]
        case .camper: [.camper]
        case .sports: [.sportTuned]
        case .classic: [.collector]
        }
    }

    /// 店が狙う用途。先頭が標準。空なら用途は問わず、重点車種だけを見る。
    var purposes: [CustomerPurpose] {
        switch self {
        case .outdoor: [.outdoor]
        case .work: [.work, .corporate]
        case .welfare: [.welfare]
        case .mobileBusiness: [.mobileBusiness]
        case .camper: [.camper]
        case .sports: [.performance]
        case .classic: []
        }
    }

    /// 持ち込み改造の依頼が届く用途。クラシックの認定は用途を問わないが、依頼は一般と家族の店に届く。
    var orderPurposes: [CustomerPurpose] { self == .classic ? [.general, .family] : purposes }

    /// 認定の実績と技術に数える仕事。
    var projects: [WorkshopProjectKind] {
        switch self {
        case .outdoor: [.outdoorConversion]
        case .work: [.workConversion]
        case .welfare: [.liftSeatConversion, .wheelchairConversion]
        case .mobileBusiness: [.mobileSalesConversion, .kitchenCarConversion]
        case .camper: [.camperConversion]
        case .sports: [.streetTuning, .driftTuning, .circuitTuning]
        case .classic: [.refurbishment]
        }
    }

    var facility: StoreFacility { self == .classic ? .serviceWorkshop : .customWorkshop }
    var requiredProjects: Int { self == .classic ? 1 : 3 }
    var requiredSales: Int { self == .classic ? 0 : 2 }
    var requiredExpertise: Int { self == .classic ? 25 : 20 }
    var requiredClassicStock: Int { self == .classic ? 2 : 0 }

    /// 認定Lv.1〜3で、専門の車の成約率に加わる分。
    func closeBonus(tier: Int) -> Double {
        let bonuses: [Double] = switch self {
        case .classic: GameTuning.Closing.classicCertificationBonus
        case .sports: GameTuning.Closing.sportsCertificationBonus
        default: GameTuning.Closing.otherCertificationBonus
        }
        return bonuses[min(3, max(0, tier))]
    }
}

/// 認定に必要な条件ひとつ分の進み具合。
struct SpecialtyRequirement: Identifiable, Hashable {
    enum Kind: Hashable {
        case policy, projects, sales, technician, facility, expertise, classicStock, recognition
    }

    let kind: Kind
    let current: Int
    let target: Int

    var id: Kind { kind }
    var isMet: Bool { current >= target }
}

struct SpecialtyProgress: Hashable {
    let shop: SpecialtyShop
    let isCertified: Bool
    /// 効果が出ている認定Lv.。認定済みでも方針・設備・担当者を欠くと0になる。
    let tier: Int
    let recognition: Int
    /// 取り組む順に並んだ認定の条件。
    let requirements: [SpecialtyRequirement]

    var isPaused: Bool { isCertified && tier == 0 }
    var metCount: Int { requirements.filter(\.isMet).count }
    var next: SpecialtyRequirement? { requirements.first { !$0.isMet } }
}

enum BusinessMilestoneID: String, Codable, CaseIterable, Identifiable, Hashable {
    case salesFoundation
    case annualSales100
    case districtLeader
    case nationalExpansion
    case lifetimeSales500

    var id: String { rawValue }
    var title: String {
        switch self {
        case .salesFoundation: "累計販売25台"
        case .annualSales100: "年間販売100台"
        case .districtLeader: "地区シェアNo.1"
        case .nationalExpansion: "企業価値4.5億円"
        case .lifetimeSales500: "累計販売500台"
        }
    }
    var detail: String {
        switch self {
        case .salesFoundation: "地域店としての販売基盤を築く"
        case .annualSales100: "同一年内に100台を販売する"
        case .districtLeader: "いずれかの地区で競合各社を上回る"
        case .nationalExpansion: "全国展開に耐える企業規模へ成長する"
        case .lifetimeSales500: "長期経営で確かな販売実績を残す"
        }
    }
    var reward: String {
        switch self {
        case .salesFoundation: "地域表彰・報奨金250万円"
        case .annualSales100: "銀行の融資上限+1億円"
        case .districtLeader: "店舗評判と全国認知が上昇"
        case .nationalExpansion: "全国事業マップを解放"
        case .lifetimeSales500: "殿堂表彰・ブランド力上昇"
        }
    }
    var icon: String {
        switch self {
        case .salesFoundation: "car.2.fill"
        case .annualSales100: "banknote.fill"
        case .districtLeader: "medal.fill"
        case .nationalExpansion: "globe.asia.australia.fill"
        case .lifetimeSales500: "trophy.fill"
        }
    }
}

struct CareerStatistics: Codable, Hashable {
    var totalSales: Int = 0
    var totalRevenue: Int = 0
    var totalOperatingProfit: Int = 0
    var bestWeeklySales: Int = 0
    var profitableWeeks: Int = 0
    var salesByYear: [Int: Int] = [:]
    var completedMilestones: Set<BusinessMilestoneID> = []

    var bestAnnualSales: Int { salesByYear.values.max() ?? 0 }
}

struct MilestoneStatus: Identifiable, Hashable {
    let id: BusinessMilestoneID
    let current: Int
    let target: Int
    let isCompleted: Bool

    var progress: Double { isCompleted ? 1 : min(1, Double(current) / Double(max(1, target))) }
    var progressText: String {
        switch id {
        case .districtLeader: isCompleted ? "達成" : "未達成"
        case .nationalExpansion: "\(current.currency) / \(target.currency)"
        default: "\(current.formatted()) / \(target.formatted())台"
        }
    }
}

enum EndingRank: String, CaseIterable, Hashable {
    case s = "S"
    case a = "A"
    case b = "B"
    case c = "C"
    case d = "D"

    var title: String {
        switch self {
        case .s: "全国を代表する中古車グループ"
        case .a: "地域を牽引する優良企業"
        case .b: "堅実に成長した有力店"
        case .c: "地域に根付いた中古車店"
        case .d: "再建途上の販売会社"
        }
    }
}

struct EndingEvaluation: Hashable {
    let rank: EndingRank
    let totalScore: Int
    let assetScore: Int
    let brandScore: Int
    let salesScore: Int
}

struct PurchaseCase: Identifiable, Codable, Hashable {
    let id: UUID
    let storeID: UUID
    let modelID: String
    let category: VehicleCategory
    let lotCount: Int
    let modelYear: Int
    let mileage: Int
    let askingPrice: Int
    let appraisedPrice: Int
    let repairCost: Int
    let expectedSalePrice: Int
    let asIsExpectedSalePrice: Int
    let asIsRepairCost: Int
    let expectedDays: Int
    let demand: Double
    var appraisalAccuracy: Int
    var negotiationAttempts: Int
    let hiddenIssue: VehicleIssueKind?
    var issueRevealed: Bool
    let condition: VehicleConditionProfile
    let fault: MechanicalFaultSeverity
    var faultRevealed: Bool
    var competitorOffer: CompetitorOfferBenchmark?
    let origin: PurchaseCaseOrigin
    let suggestedProjectKind: WorkshopProjectKind?

    var exterior: Int { condition.exterior }
    var interior: Int { condition.interior }
    var mechanical: Int { condition.mechanical }

    init(id: UUID, storeID: UUID, modelID: String, category: VehicleCategory, lotCount: Int, modelYear: Int, mileage: Int, exterior: Int, interior: Int, mechanical: Int, askingPrice: Int, appraisedPrice: Int, repairCost: Int, expectedSalePrice: Int, asIsExpectedSalePrice: Int? = nil, asIsRepairCost: Int? = nil, expectedDays: Int, demand: Double, appraisalAccuracy: Int, negotiationAttempts: Int, hiddenIssue: VehicleIssueKind?, issueRevealed: Bool, condition: VehicleConditionProfile? = nil, fault: MechanicalFaultSeverity = .none, faultRevealed: Bool = true, competitorOffer: CompetitorOfferBenchmark? = nil, origin: PurchaseCaseOrigin = .walkIn, suggestedProjectKind: WorkshopProjectKind? = nil) {
        self.id = id
        self.storeID = storeID
        self.modelID = modelID
        self.category = category
        self.lotCount = lotCount
        self.modelYear = modelYear
        self.mileage = mileage
        self.askingPrice = askingPrice
        self.appraisedPrice = appraisedPrice
        self.repairCost = repairCost
        self.expectedSalePrice = expectedSalePrice
        self.asIsExpectedSalePrice = asIsExpectedSalePrice ?? expectedSalePrice
        self.asIsRepairCost = asIsRepairCost ?? repairCost
        self.expectedDays = expectedDays
        self.demand = demand
        self.appraisalAccuracy = appraisalAccuracy
        self.negotiationAttempts = negotiationAttempts
        self.hiddenIssue = hiddenIssue
        self.issueRevealed = issueRevealed
        self.condition = condition ?? VehicleConditionProfile(exterior: exterior, interior: interior, mechanical: mechanical)
        self.fault = fault
        self.faultRevealed = faultRevealed
        self.competitorOffer = competitorOffer
        self.origin = origin
        self.suggestedProjectKind = suggestedProjectKind
    }

    var revealedIssue: VehicleIssueKind? { issueRevealed ? hiddenIssue : nil }
    var expectedSaleAfterAppraisal: Int { afterAppraisal(expectedSalePrice) }
    /// 査定で判明した欠点の分だけ値を下げる。
    private func afterAppraisal(_ price: Int) -> Int {
        guard let revealedIssue else { return price }
        return Int(Double(price) * revealedIssue.disclosedValueFactor)
    }
    var expectedGrossProfit: Int { (expectedSaleAfterAppraisal - askingPrice - repairCost) * lotCount }
    var asIsExpectedGrossProfit: Int { (afterAppraisal(asIsExpectedSalePrice) - askingPrice - asIsRepairCost) * lotCount }
    var conditionScore: Int { condition.score }
    var negotiations: Int { negotiationAttempts }
    var vehicleName: String {
        VehicleCatalog.entry(id: modelID)?.fullName ?? modelID
    }
}

enum PurchaseCaseOrigin: String, Codable, Hashable {
    case walkIn
    case specialtyReferral

    var name: String {
        switch self {
        case .walkIn: "通常の店頭買取"
        case .specialtyReferral: "専門店指名買取"
        }
    }
}

struct FinanceSnapshot: Codable, Hashable {
    var revenue: Int = 0
    var costOfSales: Int = 0
    var personnel: Int = 0
    var rent: Int = 0
    var advertising: Int = 0
    var depreciation: Int = 0
    var fixedCosts: Int = 0
    var interest: Int = 0
    var customerClaims: Int = 0
    var operatingProfit: Int = 0
    var landAssets: Int = 0
    var buildingAssets: Int = 0
    var inventoryAssets: Int = 0
    var debt: Int = 0
    var operatingCF: Int = 0
    var investingCF: Int = 0
    var financingCF: Int = 0
}

struct FourWeekForecast: Hashable {
    let salesLow: Int
    let salesHigh: Int
    let grossProfitLow: Int
    let grossProfitHigh: Int
    /// 固定客の車検と点検で見込める粗利。車の販売粗利には含めない。
    let serviceGrossProfit: Int
    let operatingProfitLow: Int
    let operatingProfitHigh: Int
    /// 1台の粗利は車ごとに大きく違うので、粗利と利益の幅には台数の幅のほかに、その振れも入る。
    /// `salesHigh` 台を平均の粗利で売ったときの粗利と、そのときの経費。損益分岐点の計算に使う。
    let grossProfitAtSalesHigh: Int
    let expensesAtSalesHigh: Int
    /// 売れ残りを業者オークションへ出して失うと見込む額。利益から引いてある。
    let consignmentLoss: Int
    /// 仕入れ担当が、今の指示のまま4週間に仕入れると見込む台数。
    let plannedPurchases: Int
    let endingCashLow: Int
    let endingCashHigh: Int
    let inventoryCapital: Int
    let estimatedInventoryMarketValue: Int
    let bottleneck: String
}

/// 改装できない理由。資金の不足は見積もり額と現金を比べて判断する。
enum RenovationObstacle: Hashable {
    case notOpen, underConstruction, sameType
    case tooManyVehicles(limit: Int)
    case district(DistrictKind)
    case noAdjacentLand(cells: Int)

    var message: String {
        switch self {
        case .notOpen: "開店すると改装できます"
        case .underConstruction: "改装工事が終わるまでお待ちください"
        case .sameType: "現在の店舗です"
        case .tooManyVehicles(let limit): "在庫を\(limit)台以下に減らすと改装できます"
        case .district(let kind): "\(kind.name)には建てられません"
        case .noAdjacentLand(let cells): "隣に続く空き区画が\(cells)つ必要です"
        }
    }
}

struct RenovationQuote: Hashable {
    let type: StoreType
    let footprint: [LandPlot]
    let addedPlots: [LandPlot]
    let landCost: Int
    let constructionCost: Int
    /// 店舗の固定費と、増える区画の賃料。
    let monthlyCostIncrease: Int
    let weeks: Int
    let obstacle: RenovationObstacle?

    var cost: Int { landCost + constructionCost }
}

/// 出店と大型化を同じ物差しで比べるための試算。保存データには含めない。
struct GrowthForecast: Hashable {
    struct Scenario: Hashable {
        let addedSales: Double
        /// 月の現金収支の変化。減価償却と在庫の仕入れは含めない。
        let monthlyGain: Int
        /// 初期投資を取り戻すまでの月数。収支が増えなければnil。
        let paybackMonths: Int?
    }

    let investment: Int
    let weeks: Int
    let addedStock: Int
    let addedStockCost: Int
    /// 計画した台数のうち、ふだん並んでいると見込む台数。来店と販売、在庫にかかる費用は、この台数で計算する。
    let expectedStock: Int
    // 売れた台数によらず、毎月増える費用。
    /// 家賃と、店と設備の維持費。
    let premisesCost: Int
    /// 新しく雇う社員の月額。
    let payroll: Int
    let advertising: Int
    /// 投資と在庫の代金のうち、手元の現金で足りない分を借りたときの利息。
    let interest: Int
    /// 売れ残った車を業者オークションに出して失う額。
    let consignmentLoss: Int
    // 見込みどおりに売れた月の粗利と、そこから引く費用。どちらも投資をしない場合との差。
    let addedMonthlyGross: Double
    let commission: Double
    let claims: Double
    /// 投資した店で1台（専門店と固定客は1件）売るごとの粗利。
    let grossPerCar: Int
    let usesRecordedGross: Bool
    let weeklyVisitorsBefore: Double
    let weeklyVisitorsAfter: Double
    let addedMonthlySales: Double
    /// 投資をせず、今の展示枠を在庫で埋めるだけで増える月の販売台数。
    let stockOnlySales: Double
    let errorRate: Double
    let lacksSalesCapacity: Bool
    /// 効果が少しずつ増える計画の、歩合とクレーム費を引いた月ごとの粗利の増え方。空なら最初の月から出そろう。
    var netGrossByMonth: [Double] = []

    var monthlyCostIncrease: Int { premisesCost + payroll + advertising + interest + consignmentLoss }
    /// 売れるごとに引く、歩合とクレーム費。
    var salesCost: Double { commission + claims }
    var requiredSales: Int? {
        let net = addedMonthlySales > 0.1 ? (addedMonthlyGross - salesCost) / addedMonthlySales : Double(grossPerCar)
        return net > 0 ? Int((Double(monthlyCostIncrease) / net).rounded(.up)) : nil
    }
    var pessimistic: Scenario { scenario(error: -errorRate) }
    var expected: Scenario { scenario(error: 0) }
    var optimistic: Scenario { scenario(error: errorRate) }

    private func scenario(error: Double) -> Scenario {
        let net = addedMonthlyGross - salesCost
        let gain = Int((net + abs(net) * error).rounded()) - monthlyCostIncrease
        return Scenario(
            addedSales: addedMonthlySales * (1 + error),
            monthlyGain: gain,
            paybackMonths: gain > 0 ? paybackMonths(gain: gain, rate: 1 + error) : nil
        )
    }

    private func paybackMonths(gain: Int, rate: Double) -> Int? {
        guard !netGrossByMonth.isEmpty else { return (investment + gain - 1) / gain }
        var balance = -Double(investment)
        for (month, gross) in netGrossByMonth.enumerated() {
            balance += gross * rate - Double(monthlyCostIncrease)
            if balance >= 0 { return investment == 0 && month == 0 ? 0 : month + 1 }
        }
        return nil
    }
}

/// 専門店に育てたときの試算。販売台数には持ち込み改造の件数を含める。
struct SpecialtyForecast: Hashable {
    /// 1か月の姿。`monthlyGain` は、専門店にしない場合との月の収支の差。
    struct Stage: Hashable {
        let monthlyOrders: Double
        let monthlySales: Double
        let monthlyGain: Int
    }

    /// 認定を受けた後の姿。回収期間は、認定までの収支の低い期間も数える。
    let growth: GrowthForecast
    let orderGross: Int
    let saleGross: Int
    /// 設備と人をそろえてから、認定を受けるまで。
    let beforeCertification: Stage
    let afterCertification: Stage
    /// 方針を変えると来なくなる、普通の車を探す客への月の販売台数と、その粗利。
    let lostMonthlySales: Double
    let lostMonthlyGross: Int
    /// 認定までの目安。2年以内に届かない見込みならnil。
    let weeksToCertification: Int?
}

/// 固定客を育てたときの試算。販売台数には、車検・点検と買い替えの件数を含める。
struct AfterServiceForecast: Hashable {
    struct Year: Hashable, Identifiable {
        let year: Int
        /// 年末の固定客。
        let customers: Int
        /// 固定客から入る月の粗利。
        let gross: Int
        /// 今の体制を続けた場合との粗利の差。買い替えの販売にかかる歩合とクレーム費を引いた額。
        let addedNetGross: Int
        var id: Int { year }
    }

    let growth: GrowthForecast
    let years: [Year]
    let monthlyInspections: Double
    let monthlyCheckups: Double
    let monthlyReplacements: Double
    let inspectionGross: Int
    let checkupGross: Int
    let returnRate: Double
    let handlesInspections: Bool
    /// 増える固定費を、増える粗利でまかなえる固定客の数。
    let breakEvenCustomers: Int?

    /// 計画どおりの体制がもう整っていて、比べる差がない。
    var isInPlace: Bool {
        growth.investment == 0 && growth.monthlyCostIncrease == 0 && abs(growth.addedMonthlySales) < 0.01
    }
}

/// A store-specific view of the market. This is derived from the live market
/// state, so it deliberately is not part of saved-game data.
struct MarketIntelligenceReport: Hashable {
    let horizonWeeks: Int
    let accuracyPercent: Int
    let gasolineRange: ClosedRange<Int>
    let nikkeiRange: ClosedRange<Int>
    let demandRange: ClosedRange<Int>
    let shortTermOutlook: String
    let longTermOutlook: String
    let upcomingEvent: EconomicEventKind?
}

struct VehicleMarketForecast: Hashable {
    let horizonWeeks: Int
    let retailPriceRange: ClosedRange<Int>
    let auctionPriceRange: ClosedRange<Int>
    let directionPercent: Int
}

extension Int {
    var currency: String {
        let sign = self < 0 ? "−" : ""
        let value = abs(self)
        if value >= 10_000 {
            let oku = Double(value) / 10_000
            return String(format: "%@%.2f億円", sign, oku)
        }
        return "\(sign)\(value.formatted())万円"
    }
}
