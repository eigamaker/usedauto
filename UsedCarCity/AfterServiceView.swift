import Charts
import SwiftUI

// MARK: - 固定客の検討

/// 固定客を育てる計画。
struct AfterServicePlan: Hashable {
    var storeID: UUID?
    var care = CustomerCarePlan.none
    /// 車検を自社で受けるか、提携工場へ回すか。
    var inHouse = false
    var technicians = 1

    /// 今より手厚い組み合わせのうち、収支の見込みがもっとも良いものを最初の案にする。
    @MainActor mutating func select(_ store: Store, in game: GameEngine) {
        let current = store.headcount(.service)
        let cares = CustomerCarePlan.allCases.filter { $0.returnBonus >= store.carePlan.returnBonus }
        let options = (store.handlesInspections ? [true] : [false, true]).flatMap { inHouse in
            cares.map { AfterServicePlan(storeID: store.id, care: $0, inHouse: inHouse, technicians: max(1, current)) }
        }
        self = options.max {
            ($0.forecast(in: game)?.growth.expected.monthlyGain ?? .min)
                < ($1.forecast(in: game)?.growth.expected.monthlyGain ?? .min)
        } ?? self
    }

    @MainActor func forecast(in game: GameEngine) -> AfterServiceForecast? {
        guard let store = game.stores.first(where: { $0.id == storeID }) else { return nil }
        return game.afterServiceForecast(
            storeID: store.id,
            care: care,
            technicians: inHouse ? technicians : store.headcount(.service),
            installsWorkshop: inHouse && store.serviceBays == 0
        )
    }
}

/// 店舗側から直接開くときの入り口。
struct AfterServiceStudyPage: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    @State private var plan = AfterServicePlan()
    @State private var forecast: AfterServiceForecast?

    var body: some View {
        AfterServiceStudy(plan: $plan, forecast: $forecast)
            .onAppear {
                if plan.storeID == nil { plan.select(store, in: game) }
                forecast = plan.forecast(in: game)
            }
    }
}

struct AfterServiceStudy: View {
    @EnvironmentObject private var game: GameEngine
    @Binding var plan: AfterServicePlan
    @Binding var forecast: AfterServiceForecast?

    var body: some View {
        let store = game.stores.first { $0.id == plan.storeID }
        ReportPaper {
            DetailCover(art: "WeekService", caption: store.map { "\($0.name)の固定客を育てる" } ?? "固定客を育てる") {
                DetailScore("今の固定客", store.map { "\($0.customers.count)組" } ?? "—")
                if let forecast, forecast.isInPlace {
                    DetailScore("3年目の月の粗利", forecast.years[2].gross.currency, highlight: true)
                    DetailScore("5年目の固定客", "\(forecast.years[4].customers)組")
                } else {
                    DetailScore("3年目の月の収支", forecast?.growth.expected.monthlyGain.signedCurrency ?? "—", highlight: true)
                    DetailScore("回収期間", forecast?.growth.expected.paybackText ?? "—")
                }
            }
            if game.stores.count > 1 {
                VStack(alignment: .leading, spacing: 11) {
                    SectionTitle(title: "どの店で育てるか")
                    ForEach(game.stores.filter(\.isOperational)) { item in
                        Button { plan.select(item, in: game) } label: {
                            StoreChoiceRow(
                                art: item.type.storefront, title: item.name,
                                detail: "固定客 \(item.customers.count)組・\(item.handlesInspections ? "自社で車検" : "車検は提携工場へ")",
                                note: nil, selected: item.id == plan.storeID
                            )
                        }.buttonStyle(.gamePress)
                    }
                }.gameCard(padding: 14)
            }
            if let store {
                AnalystNote(text: advice(store))
                conditions(store)
                if let forecast {
                    AfterServiceForecastCard(forecast: forecast)
                    AfterServiceSteps(store: store, plan: plan)
                }
            } else {
                IllustratedNote(art: "ShopBuilding", title: "営業中の店舗がありません", notes: ["開店すると、車を売るたびに固定客が増えます。"])
            }
            CustomerCycle()
        }
        .navigationTitle("固定客の検討")
        .onChange(of: plan) { forecast = plan.forecast(in: game) }
        .onChange(of: game.stores) { forecast = plan.forecast(in: game) }
    }

    private func conditions(_ store: Store) -> some View {
        let current = store.headcount(.service)
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "計画の条件")
            if !store.handlesInspections {
                Text("車検の受け方").font(.subheadline.bold())
                Picker("車検の受け方", selection: $plan.inHouse) {
                    Text("提携工場へ回す").tag(false)
                    Text("自社で受ける").tag(true)
                }.pickerStyle(.segmented)
                Text(plan.inHouse
                     ? "整備担当\(store.serviceBays == 0 ? "と整備工場" : "")が必要です。点検と修理も受けられ、戻る客も増えます"
                     : "設備も人も要りません。店に残るのは紹介料の\(GameTuning.LoyalCustomers.referralFee.currency)だけです")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if plan.inHouse {
                Stepper(value: $plan.technicians, in: max(1, current)...max(3, current)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("整備担当 \(plan.technicians)名").font(.subheadline.bold())
                        Text(current == 0 ? "今はいません。今週の求人で、月給の割によく働く人をもとに試算します" : "今は\(current)名です。在庫の商品化より先に、固定客の車を進めます")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            Text("車検の時期の知らせ方").font(.subheadline.bold())
            CarePlanPicker(selection: $plan.care)
        }.gameCard(padding: 14)
    }

    private func advice(_ store: Store) -> String {
        guard store.customers.count >= 10 else {
            return "固定客は、車を売るたびに増えます。まずは販売を伸ばしましょう。最初の車検は、売ってから半年から2年後に来ます。"
        }
        guard let forecast else { return "" }
        if forecast.isInPlace, store.handlesInspections || plan.care != .none {
            let future = forecast.years[4].customers
            return future > store.customers.count
                ? "この計画はもう動いています。今の販売ペースなら、固定客は5年目に約\(future)組まで増える見込みです。"
                : "この計画はもう動いています。ただ、今の販売ペースでは固定客が5年目に約\(future)組まで減ります。販売を伸ばしましょう。"
        }
        let cost = forecast.growth.monthlyCostIncrease
        if plan.inHouse, !store.handlesInspections, let first = forecast.years.first, first.addedNetGross < cost {
            guard let turning = forecast.years.first(where: { $0.addedNetGross >= cost }) else {
                return "自社で受けると、5年たっても増える費用をまかなえない見込みです。しばらくは提携工場へ回して、固定客を増やしましょう。"
            }
            return "自社で受けると、1年目は月\((cost - first.addedNetGross).currency)ほど足りません。固定客が増える\(turning.year)年目から黒字になる見込みです。"
        }
        if store.carePlan == .none, plan.care == .none {
            return "車検の時期を知らせないと、半分近くの客がよその店へ移ります。はがきなら月\(CustomerCarePlan.mail.monthlyCost.currency)です。"
        }
        return forecast.growth.expected.monthlyGain > 0
            ? "固定客は少しずつ増えます。1年目の収支は低くても、年を追うごとに楽になります。"
            : "今の販売ペースでは、増える費用をまかなえません。条件を軽くするか、先に販売を伸ばしましょう。"
    }
}

/// 知らせ方の選択と、その費用と効果。
struct CarePlanPicker: View {
    @Binding var selection: CustomerCarePlan

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("車検の時期の知らせ方", selection: $selection) {
                ForEach(CustomerCarePlan.allCases) { Text($0.name).tag($0) }
            }.pickerStyle(.segmented)
            Text(selection == .none
                 ? "費用はかかりませんが、時期を忘れた客はよその店へ流れます"
                 : "月\(selection.monthlyCost.currency)。車検で戻る客が\(Int((selection.returnBonus * 100).rounded()))pt増えます")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct AfterServiceForecastCard: View {
    @EnvironmentObject private var game: GameEngine
    let forecast: AfterServiceForecast

    var body: some View {
        let growth = forecast.growth
        let cash = game.cash - growth.investment
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: forecast.isInPlace ? "今の体制の見通し" : "投資の見通し", subtitle: "今の販売ペースを続けた、3年目の月平均です")
            if !forecast.isInPlace {
                HStack(alignment: .top) {
                    MetricView(title: "初期投資", value: growth.investment.currency)
                    MetricView(title: "投資後の現金", value: cash.currency, tint: cash < 0 ? GameTheme.danger : GameTheme.ink)
                }
                HStack(alignment: .top) {
                    MetricView(title: "月にかかる費用", value: growth.monthlyCostIncrease.signedCurrency)
                    MetricView(title: "必要な固定客", value: neededCustomers, detail: "増える費用をまかなう数")
                }
                Text(growth.costBreakdown(premises: "整備工場と車検の案内")).font(.caption).foregroundStyle(.secondary)
                Divider()
            }
            HStack(alignment: .top) {
                MetricView(title: "車検", value: String(format: "月%.1f件", forecast.monthlyInspections),
                           detail: "1件の粗利 \(forecast.inspectionGross.currency)")
                MetricView(title: "点検・修理", value: String(format: "月%.1f件", forecast.monthlyCheckups),
                           detail: forecast.handlesInspections ? "1件の粗利 \(forecast.checkupGross.currency)" : "自社の整備が必要です")
                MetricView(title: "買い替え", value: String(format: "月%.1f台", forecast.monthlyReplacements),
                           detail: "1台の粗利は店頭と同じ")
            }
            MetricView(title: "車検で戻る客", value: "\(Int((forecast.returnRate * 100).rounded()))%",
                       detail: "案内・点検・自社の整備・接客の口コミで上がります")
            Divider()
            chart
            if !forecast.isInPlace {
                Divider()
                ScenarioTable(forecast: growth, title: "増える件数", unit: "件")
            }
            if growth.lacksSalesCapacity {
                Label("整備の人手が足りず、車検の一部を提携工場へ回す見込みです。整備担当を増やしましょう。",
                      systemImage: "person.fill.badge.plus")
                    .font(.caption.bold()).foregroundStyle(GameTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(forecast.isInPlace
                 ? "粗利は、車検・点検・修理と、買い替えの販売を合わせた額です。"
                 : "収支は、今の体制を続けた場合との差です。回収期間には、固定客が増えるまでの収支も含めています。整備工場で増える買取客は数えていません。誤差は±\(Int((growth.errorRate * 100).rounded()))%です。")
                .font(.caption).foregroundStyle(.secondary)
        }.gameCard(padding: 14)
    }

    private var neededCustomers: String {
        guard forecast.growth.monthlyCostIncrease > 0 else { return "—" }
        return forecast.breakEvenCustomers.map { "約\($0)組" } ?? "—"
    }

    private func gross(_ year: AfterServiceForecast.Year) -> Int {
        forecast.isInPlace ? year.gross : year.addedNetGross
    }

    private var chart: some View {
        let cost = forecast.growth.monthlyCostIncrease
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text(forecast.isInPlace ? "粗利の移り変わり" : "増える粗利の移り変わり").font(.subheadline.bold())
                Spacer(minLength: 4)
                Label("月の粗利", systemImage: "square.fill").foregroundStyle(profitInk)
                if cost > 0 { Label("費用", systemImage: "minus").foregroundStyle(GameTheme.danger) }
            }.font(.caption2.bold())
            Chart {
                ForEach(forecast.years) { year in
                    BarMark(x: .value("年", "\(year.year)年目"), y: .value("月の粗利", gross(year)), width: .ratio(0.55))
                        .foregroundStyle(profitInk.gradient)
                        .cornerRadius(4)
                }
                if cost > 0 {
                    RuleMark(y: .value("費用", cost))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3])).foregroundStyle(GameTheme.danger)
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks { value in
                    if let name = value.as(String.self), let year = forecast.years.first(where: { "\($0.year)年目" == name }) {
                        AxisValueLabel {
                            VStack(spacing: 1) {
                                Text(name).font(.caption2.bold())
                                Text(gross(year).currency).font(.caption2.bold()).foregroundStyle(profitInk)
                                Text("\(year.customers)組").font(.caption2)
                            }.fixedSize()
                        }
                    }
                }
            }
            .frame(height: 150)
        }
    }
}

/// 計画を実際に進めるための操作。そろったものから印がつく。
private struct AfterServiceSteps: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    let plan: AfterServicePlan
    @State private var confirming = false
    @State private var message: String?

    var body: some View {
        let workshop = StoreFacility.serviceWorkshop
        let technicians = store.headcount(.service)
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "この計画を進める")
            row("時期の知らせ方：\(plan.care.name)", detail: plan.care == .none ? "費用はかかりません" : "月\(plan.care.monthlyCost.currency)",
                done: store.carePlan == plan.care) {
                Button("始める") { game.setCarePlan(plan.care, at: store.id) }
            }
            if plan.inHouse {
                row("整備担当 \(plan.technicians)名", detail: "今は\(technicians)名です", done: technicians >= plan.technicians) {
                    NavigationLink("採用") { StoreWorkspace(storeID: store.id, page: .team) }
                }
                row("整備ベイ", detail: store.serviceBays > 0 ? "\(store.serviceBays)台分あります" : "整備工場 \(workshop.installationCost.currency)・月\(workshop.monthlyCost.currency)",
                    done: store.serviceBays > 0) {
                    Button("設置") { confirming = true }.disabled(game.cash < workshop.installationCost)
                }
            }
        }
        .gameCard(padding: 14)
        .confirmationDialog("整備工場を設置しますか？", isPresented: $confirming, titleVisibility: .visible) {
            Button("\(workshop.installationCost.currency)で設置する") {
                message = game.installFacility(workshop, at: store.id)
                    ? "\(store.name)に整備工場を設置しました。\(technicians > 0 ? "次の週から、車検を自社で受けます。" : "整備担当を置くと、車検を自社で受けられます。")"
                    : "設置できませんでした。資金を確認してください。"
            }
            Button("やめる", role: .cancel) {}
        } message: {
            Text("月の固定費は\(workshop.monthlyCost.currency)増えます。買取と下取りの客も増えます。")
        }
        .alert("設備の設置", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private func row(_ title: String, detail: String, done: Bool, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title3).foregroundStyle(done ? GameTheme.teal : GameTheme.orange)
                .accessibilityLabel(done ? "達成" : "未達成")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if !done { action().buttonStyle(.gameSecondary).tint(GameTheme.hudTop).font(.caption.bold()) }
        }
    }
}

/// 車を売ってから買い替えまでの流れ。
private struct CustomerCycle: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "固定客が収入になるまで")
            step("key.fill", "車を売る", "買ってくれた客が、1組ずつ固定客になります。紹介で来店も増えます")
            step("calendar.badge.clock", "点検・修理", "半年ごとに、オイルやタイヤの交換と修理で来店します。受けた客は、次の車検でも戻りやすくなります")
            step("wrench.adjustable.fill", "車検", "売ってから半年から2年後が1回目で、その後は2年ごとです")
            step("arrow.triangle.2.circlepath", "買い替え", "車検を重ねた客ほど、今の車を下取りに出して買い替えます")
            Text("車検は法律で決まっているので、不況でも件数は減りません。戻らなかった客は、よその店へ移ります。")
                .font(.caption).foregroundStyle(.secondary)
        }.gameCard(padding: 14)
    }

    private func step(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(GameTheme.hudTop).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - 店舗側の表示

/// 店舗詳細に出す、固定客の今と直近の成績。
struct StoreCustomerCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        let weeks = store.afterServiceWeeks
        let returned = weeks.reduce(0) { $0 + $1.returned }
        let decided = returned + weeks.reduce(0) { $0 + $1.departures }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                SectionTitle(title: "固定客", subtitle: store.customers.isEmpty
                             ? "車を売るたびに1組ずつ増えます"
                             : store.handlesInspections ? "車検・点検・修理を自社で受けています" : "車検は提携工場へ回しています（紹介料 \(GameTuning.LoyalCustomers.referralFee.currency)）")
                Spacer(minLength: 6)
                CapsuleLabel(text: "\(store.customers.count)組", color: GameTheme.teal, icon: "person.2.fill")
            }
            HStack(alignment: .top) {
                MetricView(title: "4週以内の車検", value: "\(store.inspectionsDue(within: 4, from: game.turn))件")
                MetricView(title: "直近12週の粗利", value: weeks.reduce(0) { $0 + $1.grossProfit }.currency)
                MetricView(title: "戻った客", value: decided > 0 ? "\(Int((Double(returned) / Double(decided) * 100).rounded()))%" : "—",
                           detail: decided > 0 ? "\(decided)組のうち\(returned)組" : nil)
            }
            Divider()
            Text("車検の時期の知らせ方").font(.subheadline.bold())
            CarePlanPicker(selection: Binding(get: { store.carePlan }, set: { game.setCarePlan($0, at: store.id) }))
            NavigationLink {
                AfterServiceStudyPage(store: store)
            } label: {
                HStack {
                    Text("固定客を育てる計画を立てる").font(.subheadline.bold())
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold())
                }.foregroundStyle(GameTheme.hudTop).padding(.top, 2).contentShape(Rectangle())
            }.buttonStyle(.gamePress)
        }.gameCard(padding: 14)
    }
}

/// 在庫の商品化より先に使う、来週の車検の工数。
struct UpcomingInspectionsNote: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        let due = store.inspectionsDue(within: 1, from: game.turn)
        if store.handlesInspections, due > 0 {
            Label("来週は固定客\(due)組が車検の時期です。整備担当は、在庫の商品化より先に車検を進めます。",
                  systemImage: "calendar.badge.clock")
                .font(.caption.bold()).foregroundStyle(GameTheme.navy)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .gameCard(padding: 12)
        }
    }
}
