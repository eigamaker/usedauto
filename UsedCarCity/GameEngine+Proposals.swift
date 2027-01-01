import Foundation

/// 社員が持ってくる提案の中身。どれも、社長が自分でもできる打ち手。
enum ProposalPlan: Codable, Hashable {
    /// 仕入れ担当が、決めた台数までその車種を並べる。
    case stock(VehicleCategory, target: Int, held: Int)
    /// 月の広告費。
    case advertising(Int, from: Int)
    /// 相場に対する売値の百分率。
    case price(Int, from: Int)
    case hire
    case signboard(Signboard)
    /// 長く残った車を、まとめて業者へ売る。
    case clearStock([UUID])

    /// 同じ種類の提案が続かないように見分ける名前。
    var kind: String {
        switch self {
        case .stock: "stock"
        case .advertising: "advertising"
        case .price: "price"
        case .hire: "hire"
        case .signboard: "signboard"
        case .clearStock: "clearStock"
        }
    }

    var title: String {
        switch self {
        case .stock(let category, let target, _): "\(category.name)を、店頭に\(target)台まで増やしたい"
        case .advertising(let amount, let old): "広告費を、月\(amount.currency)に\(amount == old ? "したい" : amount > old ? "増やしたい" : "減らしたい")"
        case .price(let percent, let old): "売値を、相場の\(percent)%に\(percent == old ? "したい" : percent > old ? "上げたい" : "下げたい")"
        case .hire: "販売の担当を、1人雇いたい"
        case .signboard(let board): "看板を、「\(board.name)」に替えたい"
        case .clearStock(let cars): "長く残った\(cars.count)台を、業者へ売りたい"
        }
    }

    /// 社長が、採用する前に直せる数。
    var amount: Int? {
        switch self {
        case .stock(_, let target, _): target
        case .advertising(let amount, _): amount
        case .price(let percent, _): percent
        case .hire, .signboard, .clearStock: nil
        }
    }

    var amountRange: ClosedRange<Int> {
        switch self {
        case .stock(_, _, let held): (held + 1)...(held + 10)
        case .advertising: 0...500
        case .price: 90...110
        case .hire, .signboard, .clearStock: 0...0
        }
    }

    var amountStep: Int { if case .advertising = self { 20 } else { 1 } }

    func adjusted(to amount: Int) -> ProposalPlan {
        switch self {
        case .stock(let category, _, let held): .stock(category, target: amount, held: held)
        case .advertising(_, let old): .advertising(amount, from: old)
        case .price(_, let old): .price(amount, from: old)
        case .hire, .signboard, .clearStock: self
        }
    }
}

/// 提案した社員が見込む数字。人によって強気にも慎重にも寄る。
struct ProposalEstimate: Codable, Hashable {
    enum Metric: String, Codable {
        case visits, sales

        var name: String { self == .visits ? "来店" : "販売" }
        var unit: String { self == .visits ? "組" : "台" }
    }

    /// 結果を確かめる数字。すぐに結果の決まる提案ではnil。
    var metric: Metric?
    /// 採用してから8週の合計。
    var low = 0
    var high = 0
    /// 1か月の粗利の増減。
    var grossLow = 0
    var grossHigh = 0
    /// 1か月の固定費の増減。決まった額なので、人によって変わらない。
    var fixedCost = 0
    /// 採用してから出ていく現金。入る場合は負。
    var cash = 0

    /// 見込みの土台にした、今の8週分。本人の見立てなので、店の実績と違うことがある。
    var base = 0
    /// 店の直近の実績を8週分に直した台数。記録が足りないときと、来店の見込みではnil。
    var recorded: Int?
    /// 8週の平均の需要が、今の何%になると見ているか。
    var demandPercent = 100

    var middle: Double { Double(low + high) / 2 }
    /// 提案の効き目で、土台が何%になると見ているか。土台が0ならnil。
    var effectPercent: Int?
    /// 来店の提案で、1か月に売れる台数がどれだけ変わると見ているか。
    var addedSales: Double?
}

/// 提案の根拠1つ。事実はゲームの記録そのまま、読みは本人の考え。
struct ProposalGround: Identifiable, Codable, Hashable {
    enum Topic: Codable, Hashable {
        /// 中古車の需要。平年を100とする。
        case demand
        /// 地区で車を探す人のうち、その車種を探す割合。
        case categories(Set<VehicleCategory>)
        case rivals
        case profit
        case sideEffect

        var title: String {
            switch self {
            case .demand: "景気"
            case .categories: "この地区の人気"
            case .rivals: "近くの競合"
            case .profit: "採算"
            case .sideEffect: "気をつけること"
            }
        }

        var unit: String { if case .rivals = self { "店" } else { "%" } }
    }

    let topic: Topic
    let fact: String
    let reading: String
    /// 後から見比べられる数字。提案した時の値、本人が読んだ8週後、実際の8週後。
    var value: Double?
    var expected: Double?
    var actual: Double?

    var id: Topic { topic }
}

/// 店の直近の実績。
struct StoreSalesRecord: Hashable {
    let weeks: Int
    let sales: Int
    let gross: Int
    let revenue: Int

    var averageGross: Int? { sales > 0 ? gross / sales : nil }
    var averagePrice: Int? { sales > 0 ? revenue / sales : nil }
    /// 1か月あたりの台数。
    var monthlySales: Double { weeks > 0 ? Double(sales) * 4 / Double(weeks) : 0 }
}

struct StaffProposal: Identifiable, Codable, Hashable {
    enum Status: String, Codable {
        case open, running, finished, dropped
    }

    let id: UUID
    let storeID: UUID
    let storeName: String
    /// 提案した時の本人。辞めた後も、だれの提案だったかを残す。
    let author: StoreEmployee
    let createdTurn: Int
    var plan: ProposalPlan
    var estimate: ProposalEstimate
    let reason: String
    let risk: String
    var grounds: [ProposalGround] = []
    var status = Status.open
    var decidedTurn: Int?
    var observedWeeks = 0
    var observed = 0

    var isJudged: Bool { status == .finished && estimate.metric != nil }
    var isHit: Bool { isJudged && observed >= estimate.low && observed <= estimate.high }
}

/// 社員1人の、これまでの見込みと結果。
struct ProposalRecord: Identifiable, Hashable {
    let author: StoreEmployee
    let judged: Int
    let hits: Int
    /// 見込みの真ん中を100としたときの、実際の平均。
    let averagePercent: Int
    var id: UUID { author.id }
}

extension GameEngine {
    var openProposals: [StaffProposal] { proposals.filter { $0.status == .open } }
    var runningProposals: [StaffProposal] { proposals.filter { $0.status == .running } }
    var finishedProposals: [StaffProposal] { proposals.filter { $0.status == .finished } }

    /// 新しい提案を出した順ではなく、件数の多い人から並べる。良し悪しの順にはしない。
    var proposalRecords: [ProposalRecord] {
        Dictionary(grouping: proposals.filter(\.isJudged), by: \.author.id).values.compactMap { list in
            guard let latest = list.max(by: { $0.createdTurn < $1.createdTurn }) else { return nil }
            let ratios = list.map { Double($0.observed) / max(1, $0.estimate.middle) }
            return ProposalRecord(
                author: latest.author, judged: list.count, hits: list.filter(\.isHit).count,
                averagePercent: Int((ratios.reduce(0, +) / Double(ratios.count) * 100).rounded())
            )
        }.sorted { ($0.judged, $0.author.name) > ($1.judged, $1.author.name) }
    }

    /// 採用した在庫の提案のうち、今も続いているもの。仕入れ担当は、この台数まで先にそろえる。
    func stockOrders(at storeID: UUID) -> [VehicleCategory: Int] {
        runningProposals.reduce(into: [:]) { orders, proposal in
            guard proposal.storeID == storeID, case .stock(let category, let target, _) = proposal.plan else { return }
            orders[category] = max(target, orders[category, default: 0])
        }
    }

    /// 店にある車と、入荷待ちの車。
    private func stockHeld(of category: VehicleCategory, at store: Store) -> Int {
        store.inventory.filter { $0.category == category }.reduce(0) { $0 + $1.count }
            + inboundShipments.filter { $0.storeID == store.id && $0.category == category }.reduce(0) { $0 + $1.count }
    }

    // MARK: - 見込み

    /// 読みの確かさ。0なら勘、1なら実績と先行きを正しく織り込む。
    private func proposalInsight(of author: StoreEmployee) -> Double {
        let skill = GameTuning.Proposals.insightSkill
        return min(1, max(0, (Double(author.assignedSkill) - skill.none) / (skill.full - skill.none)))
    }

    /// 確かでない人の、その月の読み違い。-1〜1。返事を待つ間に変わらないよう、月ごとに決める。
    private func proposalMisread(of author: StoreEmployee, salt: Int) -> Double {
        let nameSeed = author.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return (transactionRoll(seed: simulationSeed &+ nameSeed * 29 &+ turn / 4 * 613 &+ salt) * 2 - 1)
            * (1 - proposalInsight(of: author))
    }

    /// この社員が読む、8週後の需要。確かな人は出来事の先行きから、そうでない人は最近の動きの続きで考える。
    private func expectedDemandIndex(by author: StoreEmployee) -> Double {
        typealias Rule = GameTuning.Proposals
        let insight = proposalInsight(of: author)
        let past = economicHistory.dropLast(4).last?.state.usedCarDemandIndex ?? marketDemandIndex
        let naive = marketDemandIndex + (marketDemandIndex - past) * Rule.naiveTrendMultiplier
            + proposalMisread(of: author, salt: 5) * Rule.demandMisread
        let informed = projectedDemandIndex(weeks: Rule.observationWeeks)
        return min(1.45, max(0.60, naive * (1 - insight) + informed * insight))
    }

    func storeSalesRecord(at storeID: UUID, weeks: Int) -> StoreSalesRecord {
        let sales = retailSales(weeks: weeks).filter { $0.storeID == storeID }
        // 開店前の週は数えない。
        let open = reports.prefix(weeks).filter { report in report.storeResults.contains { $0.storeID == storeID } }.count
        return StoreSalesRecord(
            weeks: open, sales: sales.count, gross: sales.reduce(0) { $0 + $1.gross }, revenue: sales.reduce(0) { $0 + $1.price }
        )
    }

    /// 見込みのかたより。正なら強気。担当と人柄で決まり、腕が上がるほど小さくなる。
    private func proposalBias(of author: StoreEmployee) -> Double {
        typealias Rule = GameTuning.Proposals
        let lean: Double = switch author.assignment {
        case .sales: Rule.roleLean.sales
        case .procurement: Rule.roleLean.procurement
        case .service: Rule.roleLean.service
        case .manager: Rule.roleLean.manager
        case .unassigned: 0
        }
        let nameSeed = author.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let nature = (transactionRoll(seed: nameSeed * 53 + 7) * 2 - 1) * Rule.personalLean
        let scale = max(Rule.minimumLean, Rule.leanAtNoSkill * (1 - Double(author.assignedSkill) / 100))
        return (lean + nature) * scale + proposalMisread(of: author, salt: 17) * Rule.effectMisread
    }

    /// この社員が、この提案の効果をどう見込むか。店の見通しと同じ計算に、本人のかたよりを足す。
    func proposalEstimate(for plan: ProposalPlan, at storeID: UUID, by author: StoreEmployee) -> ProposalEstimate? {
        typealias Rule = GameTuning.Proposals
        guard let store = stores.first(where: { $0.id == storeID && $0.isOperational }) else { return nil }
        // 作業中の車は8週のうちに店頭へ出るので、並んだ姿どうしを比べる。
        let current = ManagementScenario(finishesWorkshop: true)
        var scenario = current
        var estimate = ProposalEstimate()
        switch plan {
        case .clearStock(let ids):
            let cars = bulkSaleCandidates(at: store).filter { ids.contains($0.id) }
            guard !cars.isEmpty else { return nil }
            estimate.cash = -cars.reduce(0) { $0 + bulkSalePrice(for: $1, store: store) * $1.count }
            return estimate
        case .stock(let category, let target, _):
            let held = stockHeld(of: category, at: store)
            guard target > held, let district = plot(id: store.plotID)?.district else { return nil }
            // 仕入れ値は、店の見積もりと同じ粗利の割合が残る額と見る。
            let divisor = GameTuning.Pricing.forecastGrossDivisorOfStockCost
            let added = assumedInventory(of: [category], count: target - held).map { car in
                var car = car
                car.averageCost = saleQuote(for: car, store: store, district: district).price * divisor / (divisor + 1)
                return car
            }
            scenario.addedStock[storeID] = added
            estimate.cash = added.reduce(0) { $0 + $1.averageCost * $1.count }
            estimate.metric = .sales
        case .advertising(let amount, _):
            scenario.advertising[storeID] = amount
            estimate.metric = .visits
        case .price(let percent, _):
            scenario.prices[storeID] = percent
            estimate.metric = .sales
        case .hire:
            guard var person = recruit(for: .sales, storeID: storeID), store.staff < maxEmployeesPerStore else { return nil }
            person.assignment = .sales
            scenario.hires[storeID] = person
            estimate.metric = .sales
        case .signboard(let board):
            scenario.policies[storeID] = board.policy(for: board.customers[0], from: store.marketPolicy)
            estimate.metric = .visits
        }
        guard let now = fourWeekForecast(for: storeID, scenario: current), let next = fourWeekForecast(for: storeID, scenario: scenario) else { return nil }
        let bias = proposalBias(of: author)
        let insight = proposalInsight(of: author)
        let weeks = Double(Rule.observationWeeks)
        // 8週の間に少しずつ変わるので、今と8週後の真ん中でならす。
        let demand = (1 + expectedDemandIndex(by: author) / max(0.01, marketDemandIndex)) / 2
        estimate.demandPercent = Int((demand * 100).rounded())
        // 台数にも粗利にも、変わる分に同じかたよりを掛ける。別々に掛けると、2つの見込みがつり合わない。
        func claimed(_ change: Double, outOf whole: Double) -> Double {
            change + bias * max(abs(change) * Rule.effectLeanMultiplier, whole * Rule.minimumEffectLean)
        }
        let total: Double
        // 見通しの計算と、店の実績とのずれ。確かな人ほど、実績に合わせて直す。
        var adjustment = 1.0
        if estimate.metric == .visits {
            let usual = expectedWeeklyBuyerArrivals(to: storeID)
            let arrivals = expectedWeeklyBuyerArrivals(to: storeID, changed: scenario.applied(to: store))
            var dip = 0.0
            if case .signboard = plan {
                // 替えた直後の2週間の落ち込みは、確かな人しか数えない。
                let multiplier = GameTuning.Visits.repositioningMultiplier
                dip = (2 - multiplier.firstWeek - multiplier.secondWeek) / weeks * insight
            }
            let before = (usual.ordinary + usual.specialty) * weeks
            let after = (arrivals.ordinary + arrivals.specialty) * weeks * (1 - dip)
            estimate.base = Int(before.rounded())
            let planned = max(0, before + claimed(after - before, outOf: before))
            if before > 0 { estimate.effectPercent = Int((planned / before * 100).rounded()) }
            estimate.addedSales = claimed(next.steadySales - now.steadySales, outOf: now.steadySales) * demand
            total = planned * demand
        } else {
            let record = storeSalesRecord(at: storeID, weeks: Rule.observationWeeks)
            let usual = now.steadySales * weeks / 4
            if record.weeks >= Rule.minimumRecordWeeks {
                let actual = record.monthlySales * weeks / 4
                estimate.recorded = Int(actual.rounded())
                if usual > 0 {
                    let range = Rule.recordAdjustment
                    adjustment = 1 + (min(range.upperBound, max(range.lowerBound, actual / usual)) - 1) * insight
                }
            }
            estimate.base = Int((usual * adjustment).rounded())
            let planned = max(0, usual + claimed(next.steadySales * weeks / 4 - usual, outOf: usual))
            if usual > 0 { estimate.effectPercent = Int((planned / usual * 100).rounded()) }
            total = planned * adjustment * demand
        }
        // 件数が少ないほど、偶然で大きく外れる。
        let spread = min(Rule.maximumSpread, max(Rule.minimumSpread, 1 / max(1, total).squareRoot()))
        estimate.low = max(0, Int((total * (1 - spread)).rounded(.down)))
        estimate.high = max(1, Int((total * (1 + spread)).rounded(.up)))
        var change = next.steadyGrossProfit - now.steadyGrossProfit
        let record = storeSalesRecord(at: storeID, weeks: 12)
        if case .price(let percent, let old) = plan, old > 0, let gross = record.averageGross, let price = record.averagePrice {
            // 確かな人は、実際に売れた車の粗利から、値段を変えた後の粗利を出す。
            let changed = Double(gross) + Double(price * (percent - old)) / Double(old)
            change = change * (1 - insight) + (next.steadySales * changed - now.steadySales * Double(gross)) * insight
        }
        let money = claimed(change, outOf: now.steadyGrossProfit) * adjustment * demand
        let width = abs(money) * Rule.moneySpread
        estimate.grossLow = Int((money - width).rounded())
        estimate.grossHigh = Int((money + width).rounded())
        estimate.fixedCost = next.fixedCosts - now.fixedCosts
        return estimate
    }

    // MARK: - 根拠

    /// 後から見比べる根拠の、今の数字。
    func groundValue(_ topic: ProposalGround.Topic, at storeID: UUID) -> Double? {
        guard let store = stores.first(where: { $0.id == storeID }), let kind = plot(id: store.plotID)?.district else { return nil }
        switch topic {
        case .demand: return marketDemandIndex * 100
        case .categories(let wanted):
            let weights = leadCategoryWeights(in: kind)
            return weights.filter { wanted.contains($0.0) }.reduce(0) { $0 + $1.1 } / max(0.01, weights.reduce(0) { $0 + $1.1 }) * 100
        case .rivals: return Double(competitorCount(in: kind))
        case .profit, .sideEffect: return nil
        }
    }

    /// 提案に付ける根拠。事実はだれが書いても正しく、先の読みと、どこまで調べるかは能力で変わる。
    func proposalGrounds(for plan: ProposalPlan, at storeID: UUID, by author: StoreEmployee) -> [ProposalGround] {
        typealias Rule = GameTuning.Proposals
        guard let store = stores.first(where: { $0.id == storeID }), let district = plot(id: store.plotID)?.district else { return [] }
        let skill = author.assignedSkill
        func percent(_ value: Double) -> Int { Int(value.rounded()) }
        var grounds: [ProposalGround] = []

        let demand = marketDemandIndex * 100
        let expected = expectedDemandIndex(by: author) * 100
        let past = economicHistory.dropLast(4).last.map { $0.state.usedCarDemandIndex * 100 }
        let events = activeEconomicEvents.map { "「\($0.kind.title)」" }.joined()
        let knowsMarket = skill >= Rule.marketResearchSkill
        grounds.append(ProposalGround(
            topic: .demand,
            fact: "中古車の需要は、平年の\(percent(demand))%です。"
                + (past.map { "4週前は\(percent($0))%でした。" } ?? "")
                + (knowsMarket && !events.isEmpty ? "\(events)の影響が出ています。" : ""),
            reading: (!knowsMarket ? "最近の動きと勘から、"
                      : events.isEmpty ? "大きな出来事は起きていないので、" : "この影響がどう薄れるかも考えて、")
                + "\(Rule.observationWeeks)週後は\(percent(expected))%ほどと見ています。",
            value: demand, expected: expected
        ))

        if knowsMarket {
            let wanted: Set<VehicleCategory>? = switch plan {
            case .stock(let category, _, _): [category]
            case .signboard(let board): board.categories
            default: nil
            }
            if let wanted, let share = groundValue(.categories(wanted), at: storeID) {
                let held = wanted.reduce(0) { $0 + stockHeld(of: $1, at: store) }
                let names = VehicleCategory.allCases.filter(wanted.contains).map(\.name).joined(separator: "と")
                grounds.append(ProposalGround(
                    topic: .categories(wanted),
                    fact: "この地区で車を探す方の\(percent(share))%が、\(names)を探しています。店には、入荷待ちを含めて\(held)台です。",
                    reading: "この割合が続くと見ています。", value: share, expected: share
                ))
            } else if case .clearStock = plan {
                // 業者への売却に、近くの競合は関わらない。
            } else if let rivals = groundValue(.rivals, at: storeID) {
                grounds.append(ProposalGround(
                    topic: .rivals, fact: "\(district.name)には、競合が\(Int(rivals))店あります。",
                    reading: rivals == 0 ? "新しい店が来ないと見ています。" : "店の数が増えないと見ています。", value: rivals, expected: rivals
                ))
            }
        }

        guard skill >= Rule.profitResearchSkill else { return grounds }
        let record = storeSalesRecord(at: storeID, weeks: 12)
        switch plan {
        case .advertising, .hire:
            guard let estimate = proposalEstimate(for: plan, at: storeID, by: author), estimate.fixedCost > 0,
                  let gross = record.averageGross, gross > 0 else { break }
            let units = Int((Double(estimate.fixedCost) / Double(gross)).rounded(.up))
            grounds.append(ProposalGround(
                topic: .profit, fact: "最近の1台の粗利は、平均\(gross.currency)です。費用は、月に\(estimate.fixedCost.currency)増えます。",
                reading: "費用を取り戻すには、月に\(units)台、多く売る必要があります。"
            ))
        case .price(let percent, let old) where percent < old:
            guard let gross = record.averageGross, let price = record.averagePrice, gross > 0, old > 0 else { break }
            let after = gross - price * (old - percent) / old
            grounds.append(ProposalGround(
                topic: .profit, fact: "最近の1台は、平均\(price.currency)で売れ、粗利は\(gross.currency)です。値下げの後は、粗利が約\(after.currency)になります。",
                reading: after > 0
                    ? "今と同じ粗利を残すには、\(String(format: "%.2f", Double(gross) / Double(after)))倍の台数を売る必要があります。"
                    : "台数が増えても、粗利は残りません。"
            ))
        case .price: break
        case .stock:
            guard let cost = proposalEstimate(for: plan, at: storeID, by: author)?.cash, cost > 0 else { break }
            let monthly = monthlyPersonnelCost(for: store) + monthlyRent(for: store) + store.advertising + monthlyOverheadCost(for: store)
            grounds.append(ProposalGround(
                topic: .profit, fact: "仕入れに約\(cost.currency)かかります。今の現金は\(cash.currency)で、この店の固定費は月に\(monthly.currency)です。",
                reading: "売れるまで、現金は戻りません。"
            ))
        case .signboard(let board):
            grounds.append(ProposalGround(
                topic: .sideEffect, fact: "替えた後の2週間は、来店が2〜4割減ります。",
                reading: staffConversionNote(for: board.customers[0], at: store) ?? "ほかの車を探す方も減ります。"
            ))
        case .clearStock(let ids):
            let cars = bulkSaleCandidates(at: store).filter { ids.contains($0.id) }
            let book = cars.reduce(0) { $0 + $1.averageCost * $1.count }
            let proceeds = cars.reduce(0) { $0 + bulkSalePrice(for: $1, store: store) * $1.count }
            grounds.append(ProposalGround(
                topic: .profit, fact: "仕入れ値は合わせて\(book.currency)、戻る現金は\(proceeds.currency)です。",
                reading: proceeds < book ? "差の\((book - proceeds).currency)は、今月の損になります。" : "損は出ません。"
            ))
        }
        return grounds
    }

    // MARK: - 提案が届く

    /// 月の初めに、社員が今の店の様子を見て提案を持ってくる。
    func createProposals(notes: inout [String]) {
        typealias Rule = GameTuning.Proposals
        for store in stores where store.isOperational {
            let people = store.employees.filter { $0.assignment != .unassigned }.sorted {
                proposalRoll($0, salt: 3) < proposalRoll($1, salt: 3)
            }
            var remaining = Rule.maximumPerStore - openProposals.filter { $0.storeID == store.id }.count
            for person in people where remaining > 0 && openProposals.count < Rule.maximumOpen {
                guard !proposals.contains(where: { $0.author.id == person.id && ($0.status == .open || $0.status == .running) }),
                      let proposal = draftProposal(by: person, at: store) else { continue }
                proposals.append(proposal)
                remaining -= 1
                notes.append("\(store.name)：\(person.name)から提案が届きました。「\(proposal.plan.title)」")
            }
        }
    }

    private func proposalRoll(_ person: StoreEmployee, salt: Int) -> Double {
        let nameSeed = person.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return transactionRoll(seed: turn * 131 + nameSeed * 17 + salt)
    }

    private func draftProposal(by person: StoreEmployee, at store: Store) -> StaffProposal? {
        let ideas = proposalIdeas(of: person, at: store).filter { idea in
            !proposals.contains {
                $0.storeID == store.id && $0.plan.kind == idea.plan.kind
                    && ($0.status == .running || turn - $0.createdTurn < GameTuning.Proposals.sameKindIntervalWeeks)
            }
        }
        guard !ideas.isEmpty else { return nil }
        let first = Int(proposalRoll(person, salt: 11) * Double(ideas.count)) % ideas.count
        for offset in ideas.indices {
            let idea = ideas[(first + offset) % ideas.count]
            guard let estimate = proposalEstimate(for: idea.plan, at: store.id, by: person),
                  // 本人の見込みでも粗利が増えず、費用も減らないことは持ってこない。
                  estimate.metric == nil || estimate.fixedCost < 0 || estimate.grossHigh > 0 else { continue }
            return StaffProposal(
                id: UUID(), storeID: store.id, storeName: store.name, author: person, createdTurn: turn,
                plan: idea.plan, estimate: estimate, reason: idea.reason, risk: idea.risk,
                grounds: proposalGrounds(for: idea.plan, at: store.id, by: person)
            )
        }
        return nil
    }

    private typealias ProposalIdea = (plan: ProposalPlan, reason: String, risk: String)

    /// 担当の目に入ることから、今の店でできる提案だけを挙げる。会社にとって良いとは限らない。
    private func proposalIdeas(of person: StoreEmployee, at store: Store) -> [ProposalIdea] {
        typealias Rule = GameTuning.Proposals
        let mandate = store.manager == nil ? nil : store.managerMandate
        let mandateClears = mandate?.clearsAgedStock == true
        let percent = Int((store.priceIndex * 100).rounded())
        let cars = store.inventory.filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }
        let count = cars.reduce(0) { $0 + $1.count }
        let aged = bulkSaleCandidates(at: store).filter { inventoryAgeWeeks(for: $0) >= Rule.agedStockWeeks }
        let sold = retailSales(weeks: 4).filter { $0.storeID == store.id }.count
        var ideas: [ProposalIdea] = []

        func addClearance() {
            let list = Array(aged.prefix(Rule.maximumClearance))
            let units = list.reduce(0) { $0 + $1.count }
            // 店長が毎月の仕事で売る分は、わざわざ提案しない。
            let routine = mandateClears ? store.managerMandate.monthlyClearanceLimit : 0
            guard units >= 2, units > routine else { return }
            let cost = list.reduce(0) { $0 + $1.averageCost * $1.count }
            let total = aged.reduce(0) { $0 + $1.count }
            ideas.append((.clearStock(list.map(\.id)),
                          "\(Rule.agedStockWeeks)週を過ぎた車が、\(total)台あります。\(units < total ? "このうち\(units)台の" : "")仕入れ値は、合わせて\(cost.currency)です。",
                          "待てば、店頭でもっと高く売れる車が混ざっているかもしれません。"))
        }
        func addHire() {
            guard store.buyerArrivalsThisWeek >= Rule.hireMinimumArrivals,
                  fourWeekForecast(for: store.id)?.bottleneck.contains("営業枠") == true else { return }
            ideas.append((.hire, "今週の来店は\(store.buyerArrivalsThisWeek)組です。このお客様の数に、商談する人の手が追いついていません。",
                          "お客様が減っても、給料は毎月かかります。"))
        }

        switch person.assignment {
        case .sales:
            addHire()
            if mandate?.setsAdvertising != true, store.advertising < 500, count > 0 {
                ideas.append((.advertising(min(500, store.advertising + Rule.advertisingIncrease), from: store.advertising),
                              "今週の来店は\(store.buyerArrivalsThisWeek)組で、店頭には\(count)台あります。もっと多くの方に見てもらいたいです。",
                              "売れなくても、広告費は出ていきます。近くの競合も同じお客様を狙っています。"))
            }
            if mandate?.setsPrices != true, percent > 92, count > 0 {
                ideas.append((.price(max(90, percent - 3), from: percent),
                              "この4週で売れたのは\(sold)台です。値段で迷って帰るお客様がいます。",
                              "すべての車が安くなるので、1台ごとの粗利が減ります。"))
            }
        case .procurement:
            let free = store.type.capacity - store.inventoryCount - incomingCount(for: store.id)
            if free >= 3, let kind = plot(id: store.plotID)?.district {
                let wanted = leadCategoryWeights(in: kind).max {
                    $0.1 / Double(stockHeld(of: $0.0, at: store) + 1) < $1.1 / Double(stockHeld(of: $1.0, at: store) + 1)
                }
                if let category = wanted?.0, automaticProcurementFunds >= category.purchaseCost * 2 {
                    let now = stockHeld(of: category, at: store)
                    ideas.append((.stock(category, target: now + min(free, Rule.stockIncrease), held: now),
                                  "この地区では\(category.name)を探す方が多いのに、\(now == 0 ? "店には1台もありません" : "入荷待ちを含めて\(now)台しかありません")。",
                                  "人気がほかの車種へ移ると、売れ残ります。現金も車に変わります。"))
                }
            }
            if store.marketPolicy.signboard == .general, store.pendingMarketPolicy == nil, count > 0 {
                let boards = Signboard.allCases.filter { $0 != .general }.map { board in
                    (board: board, stock: signboardStock(of: store, categories: board.categories).units)
                }
                if let best = boards.max(by: { $0.stock < $1.stock }), best.stock >= 3 {
                    ideas.append((.signboard(best.board),
                                  "店頭の\(count)台のうち、\(best.stock)台が\(best.board.name)の車です。看板をそろえれば、探している方が来ます。",
                                  "替えた後の2週間は来店が減ります。ほかの車を探す方も減ります。"))
                }
            }
        case .service:
            addClearance()
        case .manager:
            addClearance()
            addHire()
            if mandate?.setsAdvertising != true, store.advertising > 0 {
                ideas.append((.advertising(max(0, store.advertising - Rule.advertisingDecrease), from: store.advertising),
                              "広告に、月\(store.advertising.currency)かけています。この4週で売れたのは\(sold)台です。",
                              "来店が減ると、景気が良くなった時に出遅れます。"))
            }
            if mandate?.setsPrices != true, percent < 108, count > 0, sold >= 3, Double(sold) >= Double(count) * 0.5 {
                ideas.append((.price(percent + 2, from: percent),
                              "この4週で\(sold)台売れ、在庫の回りが早くなっています。",
                              "予算に合わないお客様が、競合へ流れます。"))
            }
        case .unassigned:
            break
        }
        return ideas
    }

    // MARK: - 決める

    /// 採用できない理由。できる場合はnil。
    func proposalObstacle(_ proposal: StaffProposal, plan: ProposalPlan) -> String? {
        guard let store = stores.first(where: { $0.id == proposal.storeID && $0.isOperational }) else { return "店が営業していません" }
        switch plan {
        case .advertising(let amount, _) where amount == store.advertising: return "今の広告費と同じです"
        case .price(let percent, _) where percent == Int((store.priceIndex * 100).rounded()): return "今の売値と同じです"
        default: break
        }
        guard let estimate = proposalEstimate(for: plan, at: store.id, by: proposal.author) else {
            return switch plan {
            case .stock: "もう、その台数がそろっています"
            case .hire: "今週は、条件に合う候補者がいません"
            default: "今の店では、もうできません"
            }
        }
        if case .stock = plan, store.headcount(.procurement) == 0 { return "仕入の担当がいません" }
        if estimate.cash > 0, estimate.cash > cash { return "現金が足りません" }
        return nil
    }

    /// 提案どおり、または社長が直した数で実行する。結果は8週後に見込みと比べる。
    @discardableResult
    func adoptProposal(_ id: UUID, plan: ProposalPlan) -> Bool {
        guard let index = proposals.firstIndex(where: { $0.id == id && $0.status == .open }),
              proposalObstacle(proposals[index], plan: plan) == nil,
              let estimate = proposalEstimate(for: plan, at: proposals[index].storeID, by: proposals[index].author),
              var store = stores.first(where: { $0.id == proposals[index].storeID }) else { return false }
        let grounds = proposalGrounds(for: plan, at: store.id, by: proposals[index].author)
        switch plan {
        case .advertising(let amount, _):
            store.advertising = amount
            updateStore(store)
        case .price(let percent, _):
            store.priceIndex = Double(percent) / 100
            updateStore(store)
        case .hire:
            guard let person = recruit(for: .sales, storeID: store.id), hireEmployee(person.id, for: store.id),
                  assignEmployee(person.id, at: store.id, to: .sales) else { return false }
            setDelegated(true, .sales, at: store.id)
        case .signboard(let board):
            changeSignboard(of: store.id, to: board, customer: board.customers[0])
        case .clearStock(let ids):
            guard sellInBulk(storeID: store.id, inventoryIDs: Set(ids)) else { return false }
        case .stock(let category, _, _):
            let covered = procurementInstructions(for: store.id).contains { $0.status == .active && $0.categories.contains(category) && $0.modelIDs.isEmpty }
            if !covered {
                _ = createProcurementInstruction(
                    storeID: store.id, totalBudget: GameTuning.StaffBuying.instructionBudget,
                    minimumGrossProfit: GameTuning.StaffBuying.instructionMinimumGross, categories: [category]
                )
            }
            setDelegated(true, .procurement, at: store.id)
        }
        proposals[index].plan = plan
        proposals[index].estimate = estimate
        proposals[index].grounds = grounds
        proposals[index].decidedTurn = turn
        proposals[index].status = estimate.metric == nil ? .finished : .running
        if estimate.metric == nil { proposals[index].observed = -estimate.cash }
        save()
        return true
    }

    func dismissProposal(_ id: UUID) {
        guard let index = proposals.firstIndex(where: { $0.id == id && $0.status == .open }) else { return }
        proposals[index].status = .dropped
        proposals[index].decidedTurn = turn
        save()
    }

    // MARK: - 週の締め

    /// 返事を待つ間に、売りたい車がなくなったか、台数がそろった提案。
    private func isOutdated(_ proposal: StaffProposal) -> Bool {
        guard let store = stores.first(where: { $0.id == proposal.storeID && $0.isOperational }) else { return true }
        return switch proposal.plan {
        case .clearStock(let ids): !Set(ids).isSubset(of: bulkSaleCandidates(at: store).map(\.id))
        case .stock(let category, let target, _): stockHeld(of: category, at: store) >= target
        case .advertising, .price, .hire, .signboard: false
        }
    }

    /// 採用した提案の結果を1週分数え、8週たったものを見込みと比べる。返事のない提案は、そのまま引っ込める。
    func progressProposals(soldThisWeek records: [VehicleTransactionRecord], notes: inout [String]) {
        typealias Rule = GameTuning.Proposals
        let sales = retailSales(in: records)
        for index in proposals.indices {
            let proposal = proposals[index]
            switch proposal.status {
            case .open:
                if turn - proposal.createdTurn >= Rule.openWeeks || isOutdated(proposal) { proposals[index].status = .dropped }
            case .running:
                guard let store = stores.first(where: { $0.id == proposal.storeID && $0.isOperational }) else {
                    proposals[index].status = .dropped
                    continue
                }
                proposals[index].observed += proposal.estimate.metric == .visits
                    ? store.buyerArrivalsThisWeek : sales.filter { $0.storeID == store.id }.count
                proposals[index].observedWeeks += 1
                if proposals[index].observedWeeks >= Rule.observationWeeks {
                    proposals[index].status = .finished
                    for ground in proposals[index].grounds.indices where proposals[index].grounds[ground].value != nil {
                        proposals[index].grounds[ground].actual = groundValue(proposals[index].grounds[ground].topic, at: store.id)
                    }
                    let done = proposals[index]
                    if let metric = done.estimate.metric {
                        notes.append("\(store.name)：\(done.author.name)の提案「\(done.plan.title)」から\(Rule.observationWeeks)週。\(metric.name)は見込み\(done.estimate.low)〜\(done.estimate.high)\(metric.unit)、実際\(done.observed)\(metric.unit)")
                    }
                }
            case .finished, .dropped:
                break
            }
        }
        proposals.removeAll { $0.status == .dropped && turn - $0.createdTurn >= Rule.sameKindIntervalWeeks }
        let surplus = finishedProposals.count - Rule.keptResults
        if surplus > 0 {
            let old = Set(finishedProposals.sorted { $0.createdTurn < $1.createdTurn }.prefix(surplus).map(\.id))
            proposals.removeAll { old.contains($0.id) }
        }
        if weekOfMonth == 1 { createProposals(notes: &notes) }
    }
}
