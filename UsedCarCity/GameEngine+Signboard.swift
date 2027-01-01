import Foundation

/// 店の看板。力を入れる車種を1か所で決め、来店、広告、社員の仕入れがそれに合わせて動く。
/// 保存するのは `StoreMarketPolicy` の重点車種と用途だけで、看板はそこから読む。
enum Signboard: String, Codable, CaseIterable, Identifiable, Hashable {
    case general, small, minivan, suv, sedan, sports

    var id: String { rawValue }

    var name: String {
        switch self {
        case .general: "総合"
        case .small: "軽・コンパクト"
        case .minivan: "ミニバン"
        case .suv: "SUV・ピックアップ"
        case .sedan: "セダン"
        case .sports: "スポーツ"
        }
    }

    var icon: String {
        switch self {
        case .general: "square.grid.2x2.fill"
        case .small: "car.side.fill"
        case .minivan: "figure.2.and.child.holdinghands"
        case .suv: "mountain.2.fill"
        case .sedan: "briefcase.fill"
        case .sports: "flag.checkered"
        }
    }

    var categories: Set<VehicleCategory> {
        switch self {
        case .general: []
        case .small: [.kei, .compact]
        case .minivan: [.minivan]
        case .suv: [.suv, .pickup]
        case .sedan: [.sedan]
        case .sports: [.sports]
        }
    }

    /// 選べる主なお客様。先頭が標準。
    var customers: [CustomerPurpose] {
        switch self {
        case .general: [.general, .family]
        case .small: [.general, .family, .welfare]
        case .minivan: [.family, .camper, .work, .welfare, .mobileBusiness]
        case .suv: [.outdoor, .work, .mobileBusiness]
        case .sedan: [.corporate, .general]
        case .sports: [.performance, .general]
        }
    }

    /// 客や成約率に、看板と合わせて効く設備。
    var facilities: [StoreFacility] {
        switch self {
        case .general: []
        case .small: [.serviceWorkshop]
        case .minivan: [.kidsSpace, .customWorkshop]
        case .suv, .sports: [.customWorkshop]
        case .sedan: [.importLounge, .corporateDesk]
        }
    }

    func customerName(_ purpose: CustomerPurpose) -> String {
        self == .sports && purpose == .general ? "旧車が好きな人" : purpose.name
    }

    /// 保存されている重点車種に、いちばん近い看板。
    init(categories: Set<VehicleCategory>) {
        self = categories.isEmpty ? .general : Self.allCases.dropFirst().max {
            Self.closeness($0.categories, categories) < Self.closeness($1.categories, categories)
        } ?? .general
    }

    private static func closeness(_ board: Set<VehicleCategory>, _ chosen: Set<VehicleCategory>) -> Double {
        Double(board.intersection(chosen).count) / Double(board.union(chosen).count)
    }

    /// 看板とお客様だけを替えた方針。買い取る車の状態は引き継ぐ。
    func policy(for customer: CustomerPurpose, from old: StoreMarketPolicy) -> StoreMarketPolicy {
        StoreMarketPolicy(priorityCategories: categories, targetPurpose: customer, acceptedConditions: old.acceptedConditions)
    }
}

extension StoreMarketPolicy {
    var signboard: Signboard { Signboard(categories: priorityCategories) }
}

/// 看板の車が、店頭にどれだけそろっているか。
struct SignboardStock: Hashable {
    let units: Int
    let displayed: Int

    var share: Double { Double(units) / Double(max(1, displayed)) }
    /// 看板の効き目。0〜1。
    var strength: Double {
        min(1, Double(units) / Double(GameTuning.Visits.signboardFullStock)) * min(1, share / GameTuning.Visits.signboardFullShare)
    }
}

/// 看板を替えた場合の来店の見込み。今の景気と競合が続くとしたときの計算で、約束ではない。
struct SignboardOutlook: Hashable {
    /// 地区の客のうち、看板の車種を探す人の割合。総合は1。
    let demandShare: Double
    /// 1週間の来店。営業していない店ではnil。
    let visitsWithCurrentStock: Double?
    let visitsWhenStocked: Double?
}

extension GameEngine {
    func signboardStock(of store: Store, categories: Set<VehicleCategory>? = nil) -> SignboardStock {
        let wanted = categories ?? store.marketPolicy.priorityCategories
        return store.inventory.reduce(SignboardStock(units: 0, displayed: 0)) { total, batch in
            guard !batch.isInWorkshop, !batch.isReserved else { return total }
            return SignboardStock(
                units: total.units + (wanted.contains(batch.category) ? batch.count : 0),
                displayed: total.displayed + batch.count
            )
        }
    }

    /// 普通の車を探す客が、看板を見て店を選ぶ倍率。看板の車がそろっているほど、その車を探す客に効く。広告も看板に寄る。
    func signboardFactor(of store: Store, category: VehicleCategory?) -> Double {
        let categories = store.marketPolicy.priorityCategories
        guard let category, !categories.isEmpty else { return 1 }
        let matches = categories.contains(category)
        // 広告の効き目は、店の来店の計算ですでに全員に掛かっているので、看板の客とそのほかの客に配り直す。
        let advertising = advertisingAttractionFactor(store.advertising)
        let effect = GameTuning.Visits.signboardAdvertisingEffect
        let targeting = (1 + (advertising - 1) * (matches ? effect.matching : effect.other)) / advertising
        guard matches else { return GameTuning.Visits.signboardOtherMultiplier * targeting }
        let lift = categories.count == 1 ? GameTuning.Visits.signboardMaximumLift.oneCategory : GameTuning.Visits.signboardMaximumLift.moreCategories
        return (1 + lift * signboardStock(of: store).strength) * targeting
    }

    /// 看板と主なお客様を替える。営業中の店は次の週から変わり、2週間は来店が減る。開店前なら、すぐに変わる。
    func changeSignboard(of storeID: UUID, to signboard: Signboard, customer: CustomerPurpose) {
        guard let index = stores.firstIndex(where: { $0.id == storeID }), signboard.customers.contains(customer) else { return }
        stagePolicy(signboard.policy(for: customer, from: stores[index].marketPolicy), at: index)
    }

    /// 主なお客様に合わせて、整備を任された社員が始める改装。ない場合はnil。
    func staffConversionNote(for customer: CustomerPurpose, at store: Store) -> String? {
        guard store.serviceControlMode == .employee else { return nil }
        let work: String
        switch customer {
        case .outdoor: work = "SUV、ピックアップ、ミニバンをアウトドア仕様に"
        case .work, .corporate: work = "ミニバンとピックアップを商用仕様に"
        case .camper: work = "ミニバンをキャンピングカーに"
        default: return nil
        }
        return "整備を社員に任せているので、\(work)改装していきます。工房がなければ外注します。改装した車は、普通の車を探すお客様には売れにくくなります。"
    }

    func stagePolicy(_ policy: StoreMarketPolicy, at index: Int) {
        if stores[index].openingMonthsRemaining != nil {
            stores[index].marketPolicy = policy
            stores[index].pendingMarketPolicy = nil
        } else {
            stores[index].pendingMarketPolicy = policy == stores[index].marketPolicy ? nil : policy
        }
        save()
    }

    func signboardOutlook(of store: Store, signboard: Signboard, customer: CustomerPurpose) -> SignboardOutlook {
        let kind = plot(id: store.plotID)?.district ?? .suburb
        let weights = leadCategoryWeights(in: kind)
        let total = weights.reduce(0) { $0 + $1.1 }
        let share = signboard == .general ? 1 : weights.filter { signboard.categories.contains($0.0) }.reduce(0) { $0 + $1.1 } / max(0.01, total)
        guard store.isOperational else { return SignboardOutlook(demandShare: share, visitsWithCurrentStock: nil, visitsWhenStocked: nil) }
        func visits(_ changed: Store) -> Double {
            let arrivals = expectedWeeklyBuyerArrivals(to: store.id, changed: changed)
            return arrivals.ordinary + arrivals.specialty
        }
        var changed = store
        changed.marketPolicy = signboard.policy(for: customer, from: store.marketPolicy)
        // 替えた直後の2週間の落ち込みは、別に書いて伝える。
        changed.marketRepositioningWeeks = 0
        var stocked = changed
        stocked.inventory = signboardLineup(signboard, count: signboardComparisonStock(of: store))
        return SignboardOutlook(demandShare: share, visitsWithCurrentStock: visits(changed), visitsWhenStocked: visits(stocked))
    }

    /// 看板どうしを同じ条件で比べるときの、店頭の台数。
    func signboardComparisonStock(of store: Store) -> Int {
        min(store.type.capacity, max(GameTuning.Visits.signboardFullStock, displayedStock(of: store)))
    }

    /// 看板の車を店頭の約7割、残りをほかの車種で均等にそろえた姿。
    private func signboardLineup(_ signboard: Signboard, count: Int) -> [InventoryBatch] {
        let others = VehicleCategory.allCases.filter { !signboard.categories.contains($0) }
        guard signboard != .general else { return assumedInventory(of: others, count: count) }
        let main = Int((Double(count) * GameTuning.StaffBuying.signboardCapacityShare).rounded(.up))
        return assumedInventory(of: VehicleCategory.allCases.filter(signboard.categories.contains), count: main)
            + assumedInventory(of: others, count: count - main)
    }
}
