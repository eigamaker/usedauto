import SwiftUI

// MARK: - 仕事の任せ方

/// 店の「経営」に出す、任せ方の入り口。
struct DelegationLink: View {
    let store: Store

    var body: some View {
        NavigationLink { DelegationPage(storeID: store.id) } label: {
            DeskLink(art: "WeekHandover", title: "仕事の任せ方", subtitle: summary)
        }.buttonStyle(.gamePress)
    }

    private var summary: String {
        let left = [("販売", store.salesControlMode), ("仕入れ", store.procurementControlMode), ("整備", store.serviceControlMode)]
            .filter { $0.1 == .employee }.map(\.0)
        return (left.isEmpty ? "すべて自分で" : "\(left.joined(separator: "・"))を社員に")
            + (store.manager.map { "、店長 \($0.name)" } ?? "、店長なし")
    }
}

struct DelegationPage: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID

    var body: some View {
        ReportPaper {
            if let store = game.stores.first(where: { $0.id == storeID }) { DelegationPanel(store: store) }
        }.navigationTitle("仕事の任せ方")
    }
}

/// 1つの店で、だれが何をどこまで決めるか。
struct DelegationPanel: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        VStack(spacing: 14) {
            WorkloadCard(store: store)
            salesCard
            buyingCard
            serviceCard
            StoreManagerPanel(store: store)
        }
    }

    // MARK: 販売

    private var salesCard: some View {
        let people = game.salesHandlers(of: store)
        return DutyCard(store: store, role: .sales, title: "販売", mode: store.salesControlMode, people: store.employees.filter { [.sales, .manager].contains($0.assignment) }) {
            if people.isEmpty { warning("販売の担当も店長もいないので、任せてもお客様と話す人がいません") }
            Text("社員にまかせる値引き").font(.subheadline.bold())
            Picker("社員にまかせる値引き", selection: binding(\.staffDiscountLimit)) {
                Text("しない").tag(SaleNegotiationStrategy.holdPrice)
                Text("3%まで").tag(SaleNegotiationStrategy.smallDiscount)
                Text("7%まで").tag(SaleNegotiationStrategy.closeDeal)
            }.pickerStyle(.segmented)
            note("社員は、この範囲で粗利の見込みが大きい売り方を選びます。値引きを認めると、売れやすくなる代わりに1台の粗利が減ります。")
        }
    }

    // MARK: 仕入れ

    private var buyingCard: some View {
        let policy = store.storePurchasePolicy
        let orders = game.procurementInstructions(for: store.id).filter { $0.status == .active }
        return DutyCard(store: store, role: .procurement, title: "仕入れ", mode: store.procurementControlMode, people: assigned(.procurement)) {
            if assigned(.procurement).isEmpty { warning("仕入の担当がいないので、任せても車は増えません") }
            fact("店頭の買取", "週\(policy.weeklyBudget.currency)まで、1台の粗利\(policy.minimumGrossProfit.currency)から")
            fact("会場の仕入れ", orders.isEmpty ? "指示がありません"
                : "週\(orders.reduce(0) { $0 + $1.totalBudget }.currency)まで、1台の粗利\((orders.map(\.minimumGrossProfit).min() ?? 0).currency)から")
            NavigationLink { BuyingRulesPage(storeID: store.id) } label: {
                Text("仕入れの条件を決める").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 32)
            }.buttonStyle(.gameSecondary).tint(GameTheme.navy)
        }
    }

    // MARK: 整備

    private var serviceCard: some View {
        let skipped = store.inventory.filter(\.automaticServiceSkipped).reduce(0) { $0 + $1.count }
        return DutyCard(store: store, role: .service, title: "整備", mode: store.serviceControlMode, people: assigned(.service)) {
            if assigned(.service).isEmpty { note("整備の担当がいないので、直す車はすべて外注に出します。") }
            Stepper(value: binding(\.automaticServiceTargetQuality), in: 70...95, step: 5) {
                SpecCell("直す目標の品質", "\(store.automaticServiceTargetQuality)")
            }
                .font(.subheadline.bold())
            HStack {
                Text("自分の店で直せないとき").font(.subheadline.bold())
                Spacer(minLength: 4)
                Picker("自分の店で直せないとき", selection: binding(\.workshopOverflowPolicy)) {
                    ForEach(WorkshopOverflowPolicy.allCases) { Text($0.name).tag($0) }
                }.labelsHidden().pickerStyle(.menu)
            }
            fact("使っているベイ", "整備 \(busyBays(customization: false))/\(store.serviceBays)、改造 \(busyBays(customization: true))/\(store.customizationBays)")
            if skipped > 0 {
                fact("加工を見送った車", "\(skipped)台")
                Button("見送りをすべて解除") { game.resumeSkippedAutomaticService(storeID: store.id) }.font(.subheadline.bold())
            }
        }
    }

    private func busyBays(customization: Bool) -> Int {
        store.inventory.filter {
            $0.workshopProject?.outsourced == false && $0.workshopProject?.kind.usesCustomizationBay == customization
        }.count + (customization
            ? game.customerCustomizationOrders.filter { $0.storeID == store.id && $0.status == .active }.count : 0)
    }

    private func assigned(_ role: EmployeeAssignment) -> [StoreEmployee] {
        store.employees.filter { $0.assignment == role }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<Store, Value>) -> Binding<Value> {
        Binding(get: { store[keyPath: keyPath] }, set: { value in
            guard var changed = game.stores.first(where: { $0.id == store.id }) else { return }
            changed[keyPath: keyPath] = value
            game.updateStore(changed)
        })
    }

    private func fact(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            Text(text).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.caption.bold()).foregroundStyle(GameTheme.danger)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 社長の1週間の仕事と、残りの来客への対応に要る量。
private struct WorkloadCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        let here = game.ownerWorkload(at: store.id)
        let all = game.ownerWorkload()
        let left = game.ownerRemainingWorkEffort
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "あなたの今週の仕事", subtitle: "工数は全部の店で分け合います")
            HStack(alignment: .top) {
                MetricView(title: "残り", value: "\(left)/\(game.ownerWeeklyWorkCapacity)",
                           detail: game.ownerOversightEffort > 0 ? "見回りに\(game.ownerOversightEffort)" : nil)
                MetricView(title: "この店の商談", value: "\(here.sales)", detail: store.salesControlMode == .employee ? "社員に任せた" : "全員と話す場合")
                MetricView(title: "この店の買取", value: "\(here.buying)", detail: store.procurementControlMode == .employee ? "社員に任せた" : "全員と話す場合")
            }
            Text(all.total > left
                ? "\(game.stores.count > 1 ? "全部の店で" : "")来ているお客様全員と話すには\(all.total)工数が要り、\(all.total - left)工数足りません。入札にも工数を使います。"
                : "来ているお客様全員と話しても、\(left - all.total)工数残ります。入札にも工数を使います。")
                .font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }.gameCard()
    }
}

/// 1つの仕事を、自分でするか社員に任せるか。任せたときだけ、範囲の設定を出す。
private struct DutyCard<Limits: View>: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let role: EmployeeAssignment
    let title: String
    let mode: OperationControlMode
    let people: [StoreEmployee]
    @ViewBuilder let limits: () -> Limits

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(title, systemImage: role.icon).font(.headline.weight(.heavy))
            Picker(title, selection: Binding(
                get: { mode }, set: { game.setDelegated($0 == .employee, role, at: store.id) }
            )) {
                ForEach(OperationControlMode.allCases) { Text($0.name).tag($0) }
            }.pickerStyle(.segmented)
            ForEach(people) { person in
                HStack(alignment: .top) {
                    Text(person.name).font(.subheadline.bold())
                    Spacer(minLength: 4)
                    Text("週\(game.employeeWeeklyWorkCapacity(for: person))工数・前週 \(person.lastWeekPerformance.summary)")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                }
            }
            if mode == .employee {
                Divider()
                limits()
            } else if !people.isEmpty {
                Text("担当がいますが、今はあなたの仕事です。").font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).gameCard()
    }
}

/// 画面を開いたまま条件を変えても、最新の店舗を映す。
private struct BuyingRulesPage: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID

    var body: some View {
        ReportPaper {
            if let store = game.stores.first(where: { $0.id == storeID }) { BuyingRulesPanel(store: store) }
        }.navigationTitle("仕入れの条件")
    }
}
