import Foundation

extension GameEngine {
    static let employeeRoster = [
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
    func consumeOwnerWorkEffort(_ effort: Int) -> Bool {
        guard effort > 0, ownerRemainingWorkEffort >= effort else { return false }
        ownerWorkEffortUsed += effort
        return true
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

    func remainingWeeklyOpportunities(storeID: UUID) -> Int {
        remainingWeeklySalesOpportunities(storeID: storeID)
    }

    func remainingWeeklySalesOpportunities(storeID: UUID) -> Int {
        stores.contains(where: { $0.id == storeID }) ? ownerRemainingWorkEffort / 2 : 0
    }

    func remainingWeeklyProcurementOpportunities(storeID: UUID) -> Int {
        stores.contains(where: { $0.id == storeID }) ? ownerRemainingWorkEffort : 0
    }

    var maxEmployeesPerStore: Int { 15 }
    var employeeTrainingCost: Int { GameTuning.Payroll.trainingCost }

    private var currentHiringWageMultiplier: Double {
        min(GameTuning.Payroll.hiringWageMaximumMultiplier, max(GameTuning.Payroll.hiringWageMinimumMultiplier,
            1
                + (economicState.realActivityIndex - 1) * 0.45
                + (economicState.costPressureIndex - 1) * 0.35
        ))
    }

    func updateAnnualWages(at currentTurn: Int, notes: inout [String]) {
        guard currentTurn > 0 else { return }
        if currentTurn % 48 == 44 {
            let estimatedRaise = min(GameTuning.Payroll.annualRaiseMaximumPercent, max(0, Int(((currentHiringWageMultiplier - 1) * 100).rounded())))
            notes.append("給与改定予告：4週後の年次改定は平均約+\(estimatedRaise)%の見込みです")
            return
        }
        guard currentTurn.isMultiple(of: 48) else { return }
        let raiseRate = min(GameTuning.Payroll.annualRaiseMaximumRate, max(0, currentHiringWageMultiplier - 1))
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

    func deterministicEmployeeID(seed: Int) -> UUID {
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

    func interpolatedEmployeeEffect(score: Double, low: Double, high: Double) -> Double {
        let progress = min(1, max(0, (score - 20) / 79))
        return low + (high - low) * progress
    }

    func employeeSalesCloseAdjustment(_ employee: StoreEmployee) -> Double {
        interpolatedEmployeeEffect(score: employee.salesComposite, low: GameTuning.Closing.salespersonEffect.low, high: GameTuning.Closing.salespersonEffect.high)
    }

    func employeeAlternativeProposalAdjustment(_ employee: StoreEmployee, lead: BuyerLead, batch: InventoryBatch) -> Double {
        guard !inventoryPreferenceMatches(batch, preference: lead.preference) else { return 0 }
        return interpolatedEmployeeEffect(score: employee.salesComposite, low: GameTuning.Closing.alternativeProposalEffect.low, high: GameTuning.Closing.alternativeProposalEffect.high)
    }

    func employeeSalesCloseAdjustment(for storeID: UUID) -> Double {
        guard let store = stores.first(where: { $0.id == storeID }), store.salesControlMode == .employee,
              let employee = store.employees
            .filter({ $0.assignment == .sales })
            .max(by: { $0.salesComposite < $1.salesComposite }) else { return 0 }
        return employeeSalesCloseAdjustment(employee)
    }

    func employeeProcurementCloseAdjustment(_ employee: StoreEmployee) -> Double {
        interpolatedEmployeeEffect(score: employee.procurementComposite, low: GameTuning.StaffBuying.negotiationEffect.low, high: GameTuning.StaffBuying.negotiationEffect.high)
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
        return Int(interpolatedEmployeeEffect(
            score: skill, low: GameTuning.Specialty.technicianDiscountPercent.low, high: GameTuning.Specialty.technicianDiscountPercent.high
        ).rounded())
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
                    storeID: storeID, totalBudget: GameTuning.StaffBuying.instructionBudget,
                    minimumGrossProfit: GameTuning.StaffBuying.instructionMinimumGross, categories: Set(VehicleCategory.allCases)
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
        stores[storeIndex].employees[employeeIndex].monthlySalary += GameTuning.Payroll.salaryIncreaseAfterTraining
        stores[storeIndex].employees[employeeIndex].lastTrainingTurn = turn
        save()
        return true
    }

    @discardableResult
    func raiseEmployeeSalary(_ employeeID: UUID, at storeID: UUID) -> Bool {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              let employeeIndex = stores[storeIndex].employees.firstIndex(where: { $0.id == employeeID }),
              stores[storeIndex].employees[employeeIndex].monthlySalary < GameTuning.Payroll.manualRaiseSalaryLimit else { return false }
        stores[storeIndex].employees[employeeIndex].monthlySalary += GameTuning.Payroll.manualRaiseAmount
        save()
        return true
    }

    func progressEmployeeCareers(notes: inout [String]) {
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

    /// 店長が、任された仕事を週の工数の範囲で片づける。残った工数は接客に回る。
    func runStoreManager(for storeIndex: Int, notes: inout [String]) {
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
    func recruit(for role: EmployeeAssignment, storeID: UUID) -> StoreEmployee? {
        employeeCandidates(for: storeID).map { candidate in
            var placed = candidate
            placed.assignment = role
            return placed
        }
        .filter { $0.assignedSkill >= 60 && cash >= $0.monthlySalary * 3 }
        .max { ($0.assignedSkill, -$0.monthlySalary) < ($1.assignedSkill, -$1.monthlySalary) }
    }

    func updateEmployeePerformance(employeeID: UUID, storeIndex: Int, update: (inout EmployeeWeeklyPerformance) -> Void) {
        guard stores.indices.contains(storeIndex),
              let employeeIndex = stores[storeIndex].employees.firstIndex(where: { $0.id == employeeID }) else { return }
        update(&stores[storeIndex].employees[employeeIndex].currentWeekPerformance)
    }

    func awardEmployeeExperience(employeeID: UUID, storeIndex: Int, focus: EmployeeTrainingFocus, successful: Bool) {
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
            employee.monthlySalary += GameTuning.Payroll.salaryIncreaseAfterGrowth
        }
        stores[storeIndex].employees[employeeIndex] = employee
    }

    func resolveAutomaticService(for storeIndex: Int) {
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
                    return preview.projectedSalePrice >= Int(Double(totalCost) * GameTuning.Specialty.automaticProjectMinimumSaleMultiplier)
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

    func resumeSkippedAutomaticService(storeID: UUID) {
        guard let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        for inventoryIndex in stores[storeIndex].inventory.indices {
            stores[storeIndex].inventory[inventoryIndex].automaticServiceSkipped = false
        }
        save()
    }

    func progressAutomaticMarketing(for storeIndex: Int) {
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

    func beginEmployeeWeek() {
        for storeIndex in stores.indices {
            for employeeIndex in stores[storeIndex].employees.indices {
                stores[storeIndex].employees[employeeIndex].currentWeekPerformance = EmployeeWeeklyPerformance()
            }
        }
    }

    func finalizeEmployeeWeek(notes: inout [String]) {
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
}
