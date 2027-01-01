import SwiftUI

// MARK: - 店長

/// 店長の任命と、任せる仕事・人員計画の設定。
struct StoreManagerPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    @State private var choosing = false

    var body: some View {
        VStack(spacing: 14) {
            if let manager = store.manager {
                ManagerProfile(store: store, manager: manager) { choosing = true }
                MandateCard(store: store)
            } else {
                vacancyCard
            }
            StaffingPlanCard(store: store)
            if store.manager != nil || !store.managerActivities.isEmpty {
                ManagerActivityCard(store: store)
            }
        }
        .sheet(isPresented: $choosing) { ManagerPicker(storeID: store.id) }
    }

    private var vacancyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "店長がいません", subtitle: "\(store.name)に店長を置くと、次の仕事を毎週任せられます")
            benefit(.hire, "欠員の補充", "辞めた店員の代わりを、求人から採用します")
            benefit(.shareStock, "在庫の融通", "売れ残りを、もっと売れやすい自社の店へ移します")
            benefit(.clearStock, "長期在庫の処分", "長く売れない車を業者オークションへ出します")
            benefit(.price, "売値と広告の調整", "あなたが決めた範囲の中で、4週ごとに見直します")
            Text("残った時間は接客も手伝います。月給のほかに店長手当がかかります。")
                .font(.caption).foregroundStyle(.secondary)
            Button { choosing = true } label: {
                Label("店長を選ぶ", systemImage: "person.badge.key.fill").frame(maxWidth: .infinity)
            }.buttonStyle(.gamePrimary).tint(GameTheme.go)
        }.gameCard()
    }

    private func benefit(_ duty: ManagerDuty, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: duty.icon).foregroundStyle(GameTheme.teal).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ManagerProfile: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let manager: StoreEmployee
    let replace: () -> Void

    /// 担当者がいるのに、まだ社長が受け持つ業務。
    private var pending: [String] {
        [
            store.salesControlMode == .owner ? "販売" : nil,
            store.procurementControlMode == .owner && store.headcount(.procurement) > 0 ? "仕入" : nil,
            store.serviceControlMode == .owner ? "整備" : nil
        ].compactMap { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                CharacterAvatarView(role: manager.characterAvatarRole, seed: manager.characterAvatarSeed, size: 62)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(store.name) 店長").font(.caption.bold()).foregroundStyle(GameTheme.orange)
                    Text(manager.name).font(.title3.weight(.heavy))
                    Text("月給\(manager.monthlySalary.currency)＋手当\(manager.managerAllowance.currency)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("交代", action: replace).font(.subheadline.bold())
            }
            AbilityBar(name: "統率", value: manager.managementSkill, color: GameTheme.orange)
            AbilityBar(name: "販売", value: manager.salesSkill, color: .blue)
            HStack(alignment: .top) {
                MetricView(title: "週の工数", value: "\(manager.weeklyWorkCapacity)", detail: "うち\(ManagerDuty.routineEffort)は店の管理")
                MetricView(title: "店員の離職", value: "−\(Int(((1 - game.managerRetentionFactor(manager)) * 100).rounded()))%", detail: "引き抜かれる確率")
                MetricView(title: "前週", value: "\(manager.lastWeekPerformance.dutiesCompleted)件",
                           detail: "接客\(manager.lastWeekPerformance.handled)件・成功\(manager.lastWeekPerformance.successes)件")
            }
            Text("統率は店長を続けると伸びます。「担当・育成」の研修でも伸ばせます。")
                .font(.caption).foregroundStyle(.secondary)
            if !pending.isEmpty {
                Divider()
                Text("\(pending.joined(separator: "・"))は、まだあなたの担当です。").font(.subheadline.bold())
                Button { game.delegateOperations(at: store.id) } label: {
                    Label("\(pending.joined(separator: "・"))を店に任せる", systemImage: "person.3.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.gamePrimary).tint(GameTheme.teal)
                if pending.contains("仕入"), game.procurementInstructions(for: store.id).isEmpty {
                    Text("オークションの仕入れ指示がないため、週1,000万円まで・最低粗利30万円・全車種の指示も作ります。後から変えられます。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.gameCard()
    }
}

private struct MandateCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        let mandate = store.managerMandate
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "店長に任せる仕事", subtitle: "工数が足りない分は、上から順に優先します")
            duty(.hire, "欠員の補充", "人員計画を下回ったら、週に1人ずつ採用します", \.fillsVacancies)
            Divider()
            duty(.shareStock, "在庫の融通", "4週売れない車を、売れやすい店へ週2台まで移します。展示が\(ManagerMandate.minimumSharedStock)台以下なら動かしません", \.sharesStock)
            Divider()
            duty(.clearStock, "長期在庫の処分", "オークションへ出品します。原価を下回ることもあります", \.clearsAgedStock)
            if mandate.clearsAgedStock {
                Stepper("保有\(mandate.agedStockWeeks)週を過ぎたら", value: binding(\.agedStockWeeks), in: ManagerMandate.agedStockWeeksRange, step: 2)
                    .font(.subheadline)
                Stepper("月に\(mandate.monthlyClearanceLimit)台まで", value: binding(\.monthlyClearanceLimit), in: ManagerMandate.clearanceLimitRange)
                    .font(.subheadline)
            }
            Divider()
            duty(.price, "売値の調整", "売れ残りが増えたら下げ、回りが早ければ上げます。\(GameTuning.Manager.reviewIntervalWeeks)週に1度、\(GameTuning.Manager.priceStepPercent)%ずつです", \.setsPrices)
            if mandate.setsPrices {
                Stepper("下げてよいのは相場の\(mandate.priceFloorPercent)%まで", value: binding(\.priceFloorPercent), in: ManagerMandate.priceFloorRange)
                    .font(.subheadline)
                Stepper("上げてよいのは相場の\(mandate.priceCeilingPercent)%まで", value: binding(\.priceCeilingPercent), in: ManagerMandate.priceCeilingRange)
                    .font(.subheadline)
            }
            Divider()
            duty(.advertise, "広告の調整", "増える粗利と広告費を比べて、\(GameTuning.Manager.reviewIntervalWeeks)週に1度、月\(GameTuning.Manager.advertisingStep.currency)ずつ動かします", \.setsAdvertising)
            if mandate.setsAdvertising {
                Stepper("広告費は月\(mandate.advertisingLimit.currency)まで", value: binding(\.advertisingLimit), in: ManagerMandate.advertisingLimitRange, step: 20)
                    .font(.subheadline)
            }
        }.gameCard()
    }

    private func duty(_ duty: ManagerDuty, _ title: String, _ detail: String, _ keyPath: WritableKeyPath<ManagerMandate, Bool>) -> some View {
        Toggle(isOn: binding(keyPath)) {
            VStack(alignment: .leading, spacing: 2) {
                Label("\(title)（工数\(duty.effort)）", systemImage: duty.icon).font(.subheadline.bold())
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.tint(GameTheme.teal)
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<ManagerMandate, Value>) -> Binding<Value> {
        Binding(get: { store.managerMandate[keyPath: keyPath] }, set: { value in
            var changed = store
            changed.managerMandate[keyPath: keyPath] = value
            game.updateStore(changed)
        })
    }
}

private struct StaffingPlanCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(
                title: "人員計画",
                subtitle: store.manager == nil
                    ? "店員の担当を決めると、その人数が計画になります"
                    : "人数を増やすと、店長が求人から採用します"
            )
            ForEach(EmployeeAssignment.staffedRoles) { role in
                Stepper(value: Binding(
                    get: { store.staffingPlan[role, default: 0] },
                    set: { game.setStaffingPlan($0, for: role, at: store.id) }
                ), in: store.headcount(role)...max(game.maxEmployeesPerStore, store.headcount(role))) {
                    HStack(spacing: 8) {
                        Label(role.name, systemImage: role.icon).font(.subheadline.bold())
                        Spacer(minLength: 4)
                        Text("\(store.headcount(role))/\(store.staffingPlan[role, default: 0])人").font(.subheadline.monospacedDigit())
                        if store.openings(role) > 0 {
                            CapsuleLabel(text: "欠員", color: GameTheme.orange)
                        }
                    }
                }
            }
            if store.manager == nil, !store.vacancies.isEmpty {
                Text("店長がいないため、欠員は自動では補充されません。「採用」で候補者を選んでください。")
                    .font(.caption.bold()).foregroundStyle(GameTheme.danger).fixedSize(horizontal: false, vertical: true)
            }
        }.gameCard()
    }
}

private struct ManagerActivityCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "店長の仕事の記録")
            if store.managerActivities.isEmpty {
                Text("次の週から記録が残ります。").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(store.managerActivities.prefix(8).enumerated()), id: \.offset) { _, activity in
                ManagerActivityRow(activity: activity)
            }
        }.gameCard()
    }
}

private struct ManagerActivityRow: View {
    @EnvironmentObject private var game: GameEngine
    let activity: ManagerActivity

    var body: some View {
        let weeks = game.turn - activity.turn
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: activity.duty.icon).foregroundStyle(GameTheme.teal).frame(width: 22)
            Text(activity.detail).frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(weeks <= 0 ? "前週" : "\(weeks + 1)週前").foregroundStyle(.secondary)
        }.font(.caption)
    }
}

/// この店の店員、ほかの店の店員、今週の求人を並べ、統率の高い順に選べる。
private struct ManagerPicker: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let storeID: UUID
    @State private var message: String?
    @State private var moving: StoreEmployee?

    var body: some View {
        let store = game.stores.first { $0.id == storeID }
        let others = game.stores.filter { $0.id != storeID }
        NavigationStack {
            ReportPaper {
                AnalystNote(text: "店長は「統率」で選びましょう。統率が高いほど週に多くの仕事をこなし、店員も辞めにくくなります。販売が得意な人なら、残った時間の接客にも期待できます。")
                section("この店の店員", store?.employees.filter { $0.assignment != .manager } ?? [], empty: "ほかに店員がいません") {
                    duty(of: $0)
                }
                if !others.isEmpty {
                    section("ほかの店から異動", others.flatMap(\.employees), empty: "ほかの店に店員がいません") {
                        "\(home(of: $0)?.name ?? "")・\(duty(of: $0))"
                    }
                }
                section("今週の求人から採用", game.employeeCandidates(for: storeID), empty: "紹介できる候補者がいません") {
                    $0.specialtyName
                }
            }
            .navigationTitle("店長を選ぶ")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() }.foregroundStyle(.white) } }
            .alert("店長の任命", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: { Text(message ?? "") }
            .confirmationDialog(
                "\(moving?.name ?? "")を異動させますか？",
                isPresented: Binding(get: { moving != nil }, set: { if !$0 { moving = nil } }),
                titleVisibility: .visible,
                presenting: moving
            ) { person in
                Button("\(store?.name ?? "")の店長にする") { appoint(person) }
                Button("やめる", role: .cancel) {}
            } message: { person in
                let left = home(of: person)?.name ?? ""
                Text(person.assignment == .manager ? "\(left)は店長がいなくなります。" : "\(left)の店員が1人減ります（\(duty(of: person))）。")
            }
        }
    }

    private func home(of person: StoreEmployee) -> Store? {
        game.stores.first { $0.employees.contains { $0.id == person.id } }
    }

    private func duty(of person: StoreEmployee) -> String {
        [.manager, .unassigned].contains(person.assignment) ? person.assignment.name : "\(person.assignment.name)担当"
    }

    private func appoint(_ person: StoreEmployee) {
        if game.appointManager(person.id, at: storeID) { dismiss() }
        else { message = "任命できませんでした。1店に置ける店員は\(game.maxEmployeesPerStore)人までです。" }
    }

    private func section(
        _ title: String, _ people: [StoreEmployee], empty: String, post: @escaping (StoreEmployee) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: title)
            if people.isEmpty { Text(empty).font(.subheadline).foregroundStyle(.secondary) }
            ForEach(people.sorted { $0.managementSkill > $1.managementSkill }) { person in
                HStack(spacing: 10) {
                    CharacterAvatarView(role: person.characterAvatarRole, seed: person.characterAvatarSeed, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.name).font(.subheadline.bold())
                        Text(post(person)).font(.caption).foregroundStyle(.secondary)
                        SpecGrid([
                            SpecCell("統率", "\(person.managementSkill)", tint: GameTheme.hudTop),
                            SpecCell("販売", "\(person.salesSkill)", tint: GameTheme.hudTop),
                            SpecCell("手当込みの月給", (person.monthlySalary + person.managerAllowance).currency)
                        ])
                    }
                    Spacer(minLength: 0)
                    Button("任命") {
                        // ほかの店の店員は、抜けた後の影響を見せてから動かす。
                        if let home = home(of: person), home.id != storeID { moving = person } else { appoint(person) }
                    }.buttonStyle(.gamePrimary).tint(GameTheme.go)
                }
            }
        }.gameCard(padding: 14)
    }
}

// MARK: - 多店舗運営

/// 全店の成績、店長、在庫の融通を1か所で見渡す画面。
struct StoreNetworkView: View {
    @EnvironmentObject private var game: GameEngine
    @State private var message: String?

    var body: some View {
        let operating = game.stores.filter(\.isOperational)
        ReportPaper {
            DetailCover(art: "WeekHandover", caption: "全店の様子") {
                DetailScore("店舗", "\(game.stores.count)/5店")
                DetailScore("店長", "\(game.stores.filter { $0.manager != nil }.count)人")
                DetailScore("あなたの工数", "週\(game.ownerWeeklyWorkCapacity)", highlight: true, loss: game.ownerOversightEffort > 0)
            }
            AnalystNote(text: advice)
            ForEach(game.stores) { NetworkStoreCard(store: $0) }
            if operating.count > 1 {
                ideas(operating)
                manualTransfers(operating)
            }
        }
        .navigationTitle("多店舗運営")
        .alert("在庫の移動", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var advice: String {
        let perStore = GameEngine.oversightEffortPerStore
        if game.ownerOversightEffort > 0 {
            return "店長のいない店が2つ以上あるので、見回りに毎週\(game.ownerOversightEffort)工数を使っています。店長を1人置くと、\(perStore)工数が戻ります。"
        }
        if game.stores.count < 2 {
            return "2店目からは、店長のいない店を1つ増やすごとに、見回りで毎週\(perStore)工数を使います。出店の前に、店長になれる人を育てておきましょう。"
        }
        return "見回りの負担はありません。店長に任せた店は、成績と欠員だけ気にかければ十分です。"
    }

    private func ideas(_ operating: [Store]) -> some View {
        let ideas = operating.flatMap { game.stockTransferIdeas(from: $0.id) }.sorted { $0.lift > $1.lift }
        return VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "移すと売れやすい車", subtitle: "4週以上売れず、ほかの店のほうが合う車です")
            if ideas.isEmpty {
                Text("今は移したほうがよい車はありません。").font(.subheadline)
            }
            ForEach(ideas.prefix(6)) { idea in
                HStack(spacing: 10) {
                    Image(systemName: idea.unit.category.icon).foregroundStyle(GameTheme.teal).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(idea.unit.vehicleName).font(.subheadline.bold())
                        Text("\(name(idea.sourceID)) → \(name(idea.destinationID))").font(.caption)
                        Text("保有\(game.inventoryAgeWeeks(for: idea.unit))週・売れやすさ \(String(format: "%.1f", idea.lift))倍")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("移す") { move(idea.unit.id, from: idea.sourceID, to: idea.destinationID) }
                        .buttonStyle(.gamePrimary).tint(GameTheme.teal)
                }
            }
        }.gameCard(padding: 14)
    }

    private func manualTransfers(_ operating: [Store]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "自分で選んで移す")
            ForEach(operating) { store in
                let movable = store.inventory.filter { $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }
                DisclosureGroup("\(store.name)（\(movable.reduce(0) { $0 + $1.count })台）") {
                    ForEach(movable) { unit in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(unit.vehicleName).font(.caption.bold())
                                Text((["保有\(game.inventoryAgeWeeks(for: unit))週"] + conditions(of: unit)).joined(separator: "・"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Menu("移す") {
                                ForEach(operating.filter { $0.id != store.id }) { destination in
                                    Button(destination.name) { move(unit.id, from: store.id, to: destination.id) }
                                }
                            }.font(.caption.bold())
                        }.padding(.vertical, 3)
                    }
                }.font(.subheadline.bold())
            }
        }.gameCard(padding: 14)
    }

    private func name(_ id: UUID) -> String { game.stores.first { $0.id == id }?.name ?? "" }

    /// 同じ車名の車を見分ける手がかり。
    private func conditions(of unit: InventoryBatch) -> [String] {
        [
            unit.faultRevealed && unit.fault != .none ? unit.fault.name : nil,
            unit.dispositionPlan.plannedProject.flatMap { $0.productState == unit.productState ? nil : "加工予定" },
            unit.disclosedIssue == nil ? nil : "告知あり"
        ].compactMap { $0 }
    }

    private func move(_ unit: UUID, from source: UUID, to destination: UUID) {
        message = game.transferInventory(inventoryID: unit, from: source, to: destination)
            ? "\(name(destination))へ1台移しました。" : "移動先の展示枠が空いていません。"
    }
}

private struct NetworkStoreCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        let modes = [store.salesControlMode, store.procurementControlMode, store.serviceControlMode]
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 11) {
                Image(decorative: store.type.storefront).resizable().scaledToFill()
                    .frame(width: 82, height: 62).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.name).font(.headline.weight(.heavy))
                    Text("\(game.plot(id: store.plotID)?.district.name ?? "")・\(store.type.name)").font(.caption).foregroundStyle(.secondary)
                    if !store.isOperational {
                        Text(store.closedStatus).font(.caption.bold()).foregroundStyle(GameTheme.orange)
                    }
                }
            }
            if store.isOperational {
                HStack(alignment: .top) {
                    MetricView(title: "前週の販売", value: "\(store.lastSales)台")
                    MetricView(title: "前週の利益", value: store.lastProfit.currency,
                               tint: store.lastProfit < 0 ? GameTheme.danger : profitInk)
                    MetricView(title: "在庫", value: "\(store.inventoryCount)/\(store.type.capacity)台")
                }
                HStack(alignment: .top) {
                    MetricView(title: "店員", value: "\(store.staff)人",
                               detail: store.vacancies.isEmpty ? nil : "欠員 \(store.vacancies.map(\.name).joined(separator: "・"))")
                    MetricView(title: "社員に任せた仕事", value: "\(modes.filter { $0 == .employee }.count)/\(modes.count)業務")
                    MetricView(title: "12週以上の在庫", value: "\(agedStock)台", tint: agedStock > 0 ? GameTheme.danger : GameTheme.ink)
                }
            }
            Divider()
            NavigationLink {
                DelegationPage(storeID: store.id)
            } label: {
                HStack(spacing: 10) {
                    if let manager = store.manager {
                        CharacterAvatarView(role: manager.characterAvatarRole, seed: manager.characterAvatarSeed, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("店長 \(manager.name)").font(.subheadline.bold())
                            Text("統率\(manager.managementSkill)・\(manager.lastWeekPerformance.summary)").font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Image(systemName: "person.crop.circle.badge.questionmark").font(.title2).foregroundStyle(GameTheme.orange).frame(width: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("店長がいません").font(.subheadline.bold())
                            Text("店長を選ぶ").font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
                }.multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.gamePress)
            if let recent = store.managerActivities.first, recent.turn == game.turn {
                ForEach(Array(store.managerActivities.prefix { $0.turn == game.turn }.enumerated()), id: \.offset) { _, activity in
                    ManagerActivityRow(activity: activity)
                }
            }
        }.gameCard(padding: 14)
    }

    private var agedStock: Int {
        store.inventory.filter { game.inventoryAgeWeeks(for: $0) >= 12 }.reduce(0) { $0 + $1.count }
    }
}
