import Foundation

/// 仕事を任せるときの設定と、店長に任せた値付けと広告、社長の仕事の量。
extension GameEngine {
    /// 社員が仕事をするかどうかを書き込む。ふだんは `updateDuties` が担当から決める。
    /// 社長が直接動かすのは、担当を置いたまま仕入れだけを止める時（守る打ち手）だけ。
    func setDelegated(_ isDelegated: Bool, _ role: EmployeeAssignment, at storeID: UUID) {
        guard let index = stores.firstIndex(where: { $0.id == storeID }) else { return }
        let mode: OperationControlMode = isDelegated ? .employee : .owner
        switch role {
        case .sales: stores[index].salesControlMode = mode
        case .service: stores[index].serviceControlMode = mode
        case .procurement:
            stores[index].procurementControlMode = mode
            if isDelegated, procurementInstructions(for: storeID).isEmpty {
                _ = createProcurementInstruction(
                    storeID: storeID, totalBudget: GameTuning.StaffBuying.instructionBudget,
                    minimumGrossProfit: GameTuning.StaffBuying.instructionMinimumGross, categories: Set(VehicleCategory.allCases)
                )
            }
        case .manager, .unassigned: return
        }
        save()
    }

    /// だれが仕事をするかは、担当だけで決まる。担当がいればその人が、いなければ社長がする。
    /// 販売は店長もでき、整備は店長も外注の手配ができる。
    func updateDuties(for roles: [EmployeeAssignment], at storeID: UUID) {
        guard let store = stores.first(where: { $0.id == storeID }) else { return }
        let hasManager = store.manager != nil
        func apply(_ role: EmployeeAssignment, _ current: OperationControlMode, _ staffed: Bool) {
            if (current == .employee) != staffed { setDelegated(staffed, role, at: storeID) }
        }
        if roles.contains(.sales) || roles.contains(.manager) {
            apply(.sales, store.salesControlMode, store.headcount(.sales) > 0 || hasManager)
        }
        if roles.contains(.service) || roles.contains(.manager) {
            apply(.service, store.serviceControlMode, store.headcount(.service) > 0 || hasManager)
        }
        if roles.contains(.procurement) {
            apply(.procurement, store.procurementControlMode, store.headcount(.procurement) > 0)
        }
    }

    /// 採用して、得意な仕事の担当に就ける。仕事はそのまま始まる。
    @discardableResult
    func hireAndPutToWork(_ employeeID: UUID, at storeID: UUID) -> Bool {
        guard hireEmployee(employeeID, for: storeID),
              let employee = stores.first(where: { $0.id == storeID })?.employees.first(where: { $0.id == employeeID }) else { return false }
        return assignEmployee(employeeID, at: storeID, to: employee.specialty)
    }

    /// 担当がいるのに、社長が仕入れを止めている。
    func isBuyingPaused(at store: Store) -> Bool {
        store.headcount(.procurement) > 0 && store.procurementControlMode == .owner
    }

    /// 担当が決まっていない店員。給料だけがかかっている。
    func idleStaff(at store: Store) -> [StoreEmployee] {
        store.employees.filter { $0.assignment == .unassigned }
    }

    /// 担当者のいる業務をまとめて社員に任せる。整備は、担当がいなくても社員が外注の手配をする。
    func delegateOperations(at storeID: UUID) {
        guard let store = stores.first(where: { $0.id == storeID }) else { return }
        if store.headcount(.sales) > 0 || store.manager != nil { setDelegated(true, .sales, at: storeID) }
        if !store.employees.isEmpty { setDelegated(true, .service, at: storeID) }
        if store.headcount(.procurement) > 0 { setDelegated(true, .procurement, at: storeID) }
    }

    // MARK: - 社長の仕事の量

    /// 社長が受け持つ仕事のうち、今週まだ残っている来客への対応の工数。
    struct OwnerWorkload {
        var sales = 0
        var buying = 0
        var total: Int { sales + buying }
    }

    func ownerWorkload(at storeID: UUID? = nil) -> OwnerWorkload {
        var load = OwnerWorkload()
        for store in stores where store.isOperational && (storeID == nil || store.id == storeID) {
            if store.salesControlMode == .owner {
                load.sales += buyerLeads(for: store.id).reduce(0) { $0 + ($1.desiredCategory.map { salesWorkEffort(for: $0) } ?? 2) }
            }
            if store.procurementControlMode == .owner {
                load.buying += purchaseCases.filter { $0.storeID == store.id }.reduce(0) { $0 + transactionWorkEffort(for: $1.category) }
            }
        }
        return load
    }

    // MARK: - 社員の値引き

    /// 見込みで使う、社員が売るときの値引き。任せた上限が大きくても、平均では3%ほどに落ち着くとみる。
    func expectedStaffDiscountRate(at store: Store) -> Double {
        min(store.staffDiscountLimit.discountRate, GameTuning.InvestmentForecast.ownerDiscountRate)
    }

    /// 任された値引きの範囲で、粗利の見込み（成約率×粗利）がもっとも大きい進め方を選ぶ。
    func staffSalePreview(
        for lead: BuyerLead, batch: InventoryBatch, at store: Store, salesperson: StoreEmployee
    ) -> (strategy: SaleNegotiationStrategy, preview: SalePreview)? {
        var best: (strategy: SaleNegotiationStrategy, preview: SalePreview, value: Double)?
        for strategy in SaleNegotiationStrategy.allCases where strategy.discountRate <= store.staffDiscountLimit.discountRate {
            guard let preview = saleNegotiationPreview(
                storeID: store.id, buyerLeadID: lead.id, inventoryID: batch.id, strategy: strategy, salesperson: salesperson
            ) else { continue }
            let value = preview.closeChance * Double(preview.price - batch.averageCost)
            if value > (best?.value ?? -.infinity) { best = (strategy, preview, value) }
        }
        return best.map { ($0.strategy, $0.preview) }
    }

    // MARK: - 店長に任せた値付けと広告

    /// 店長が、前に見直してから決まった週数がたったか。
    private func isDue(_ duty: ManagerDuty, at store: Store) -> Bool {
        !store.managerActivities.contains { $0.duty == duty && turn + 1 - $0.turn < GameTuning.Manager.reviewIntervalWeeks }
    }

    private func displayedCars(at store: Store) -> [InventoryBatch] {
        store.inventory.filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }
    }

    /// 売れ残りが増えたら下げ、在庫の回りが早ければ上げる。社長が決めた範囲から出ない。
    func managerPriceMove(at store: Store) -> (index: Double, detail: String)? {
        typealias Rule = GameTuning.Manager
        guard store.managerMandate.setsPrices, store.inventorySaleCampaign == nil, isDue(.price, at: store) else { return nil }
        let cars = displayedCars(at: store)
        let count = cars.reduce(0) { $0 + $1.count }
        guard count > 0 else { return nil }
        let percent = Int((store.priceIndex * 100).rounded())
        let aged = cars.filter { inventoryAgeWeeks(for: $0) >= Rule.slowStockWeeks }.reduce(0) { $0 + $1.count }
        let sold = retailSales(weeks: 4).filter { $0.storeID == store.id }.count
        let target: Int
        let reason: String
        if aged >= Rule.slowStockMinimum, Double(aged) >= Double(count) * Rule.slowStockShare {
            target = max(store.managerMandate.priceFloorPercent, percent - Rule.priceStepPercent)
            guard target < percent else { return nil }
            reason = "\(Rule.slowStockWeeks)週を過ぎた車が\(aged)台"
        } else if Double(sold) >= Double(count) * Rule.fastSalesShare {
            target = min(store.managerMandate.priceCeilingPercent, percent + Rule.priceStepPercent)
            guard target > percent else { return nil }
            reason = "4週で\(sold)台売れ、在庫の回りが早い"
        } else {
            return nil
        }
        return (Double(target) / 100, "売値を相場の\(percent)%から\(target)%へ（\(reason)）")
    }

    /// 広告を1段変えたときの粗利の見込みを、広告費と比べて決める。
    func managerAdvertisingMove(at store: Store) -> (budget: Int, detail: String)? {
        typealias Rule = GameTuning.Manager
        guard store.managerMandate.setsAdvertising, isDue(.advertise, at: store) else { return nil }
        let current = store.advertising, step = Rule.advertisingStep
        let limit = store.managerMandate.advertisingLimit
        func move(to budget: Int, _ reason: String) -> (budget: Int, detail: String) {
            (budget, "広告費を月\(current.currency)から\(budget.currency)へ（\(reason)）")
        }
        if current > limit { return move(to: limit, "任された上限に合わせた") }
        let lower = max(0, current - step), higher = min(limit, current + step)
        if cash < procurementOperatingReserve {
            return current > 0 ? move(to: lower, "手元の現金が少ない") : nil
        }
        let weeks = min(12, reports.count)
        let sales = retailSales(weeks: 12).filter { $0.storeID == store.id }
        guard weeks > 0, sales.count >= Rule.minimumSalesRecord else { return nil }
        func visits(_ budget: Int) -> Double {
            var changed = store
            changed.advertising = budget
            let arrivals = expectedWeeklyBuyerArrivals(to: store.id, changed: changed)
            return arrivals.ordinary + arrivals.specialty
        }
        let usual = visits(current)
        guard usual > 0 else { return nil }
        let closeRate = min(GameTuning.Closing.forecastVisitMaximumChance, Double(sales.count) / (usual * Double(weeks)))
        let gross = Double(sales.reduce(0) { $0 + $1.gross }) / Double(sales.count)
        let cars = displayedCars(at: store)
        let count = cars.reduce(0) { $0 + $1.count }
        let effort = count > 0 ? Double(cars.reduce(0) { $0 + salesWorkEffort(for: $1.category) * $1.count }) / Double(count) : 1.5
        let ownerShare = store.salesControlMode == .owner
            ? Double(ownerWeeklyWorkCapacity) / Double(max(1, stores.filter(\.isOperational).count)) : 0
        // 接客の手が足りないか、並べる車がなければ、客を増やしても売れない。
        let hasRoom = usual * effort < Double(staffSalesWorkCapacity(of: store)) + ownerShare && count >= ManagerMandate.minimumSharedStock
        if higher > current, hasRoom {
            let added = (visits(higher) - usual) * 4
            let gain = added * closeRate * gross
            if gain > Double(higher - current) * Rule.advertisingWorthwhileRatio {
                return move(to: higher, "来店が月\(String(format: "%.1f", added))組、粗利が\(Int(gain).currency)増える見込み")
            }
        }
        if lower < current {
            let kept = (usual - visits(lower)) * 4 * closeRate * gross
            if !hasRoom || kept * Rule.advertisingWorthwhileRatio < Double(current - lower) {
                return move(to: lower, hasRoom ? "減らしても、粗利は\(Int(max(0, kept)).currency)しか減らない見込み" : "接客の手か、並べる車が足りない")
            }
        }
        return nil
    }
}
