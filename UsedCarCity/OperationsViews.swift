import SwiftUI

struct InventoryView: View {
    @EnvironmentObject private var game: GameEngine
    @State private var selectedStoreID: UUID?

    private var selectedStore: Store? {
        let id = selectedStoreID ?? game.stores.first?.id
        return game.stores.first(where: { $0.id == id })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 15) {
                    storePicker
                    if let store = selectedStore {
                        InventorySummary(store: store)
                        VStack(alignment: .leading, spacing: 11) {
                            SectionTitle(title: "現在の在庫", subtitle: "地区需要と在庫構成を合わせましょう")
                            if store.inventory.isEmpty {
                                ContentUnavailableView("在庫がありません", systemImage: "car.side", description: Text("下の市場から仕入れてください"))
                            } else {
                                ForEach(store.inventory) { batch in InventoryRow(batch: batch, store: store) }
                            }
                        }
                        .gameCard()
                    }
                }
                .padding(14)
            }
            .background(GameTheme.cream)
            .navigationTitle("在庫管理")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { if selectedStoreID == nil { selectedStoreID = game.stores.first?.id } }
        }
    }

    private var storePicker: some View {
        Picker("店舗", selection: Binding(get: { selectedStoreID ?? game.stores.first?.id }, set: { selectedStoreID = $0 })) {
            ForEach(game.stores) { store in Text(store.name).tag(Optional(store.id)) }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
    }
}

private struct InventorySummary: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store
    var body: some View {
        HStack {
            MetricView(title: "展示在庫", value: "\(store.inventoryCount)台", detail: "上限 \(store.type.capacity)台")
            MetricView(title: "空きスペース", value: "\(max(0, store.type.capacity - store.inventoryCount))台")
            MetricView(title: "平均在庫", value: String(format: "%.1f週", game.averageInventoryWeeks(storeID: store.id)))
        }
        .gameCard()
    }
}

private struct InventoryRow: View {
    @EnvironmentObject private var game: GameEngine
    let batch: InventoryBatch
    let store: Store
    @State private var showCustomization = false

    var body: some View {
        HStack(spacing: 11) {
            CarIllustration(modelID: batch.modelID, category: batch.category, vehicleID: batch.id, finish: VehicleFinish(batch)).frame(width: 76, height: 55)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(batch.vehicleName).font(.subheadline.bold())
                    if batch.isRareClassic { Text("希少旧車").font(.caption2.bold()).foregroundStyle(GameTheme.orange) }
                    if batch.productState != .stock { Text(batch.productState.name).font(.caption2.bold()).foregroundStyle(.purple) }
                    if let grade = batch.productGrade {
                        Text(grade.name(for: game.marketProductKind(for: batch))).font(.caption2.bold()).foregroundStyle(GameTheme.orange)
                    }
                    if let issue = batch.disclosedIssue { Text("告知：\(issue.name)").font(.caption2.bold()).foregroundStyle(GameTheme.danger) }
                }
                Text("\(batch.category.name)・\(String(batch.modelYear))年式・\(batch.mileage.formatted())km・\(batch.condition.displayText)").font(.caption).foregroundStyle(.secondary)
                if let project = batch.workshopProject {
                    let gradeText = project.targetGrade.map {
                        "・\($0.name(for: MarketProductKind.resolve(productState: project.kind.productState ?? batch.productState, isRareClassic: batch.isRareClassic)))"
                    } ?? ""
                    Text("\(project.kind.name)\(gradeText)・あと\(project.remainingWeeks)週・簿価 \(batch.averageCost.currency)・#\(batch.id.uuidString.prefix(4).uppercased())").font(.caption2).foregroundStyle(.purple)
                } else {
                    Text("仕入れ値 \(batch.averageCost.currency)・販売目安 \((game.manualSaleQuote(storeID: store.id, inventoryID: batch.id)?.price ?? 0).currency)・#\(batch.id.uuidString.prefix(4).uppercased())").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("1台").font(.headline.monospacedDigit())
                Text(game.inventoryAgeLabel(for: batch))
                    .font(.caption2.bold())
                    .foregroundStyle(ageTint)
            }
            if game.stores.count > 1 {
                Menu {
                    ForEach(game.stores.filter { $0.id != store.id }) { destination in
                        Button(destination.name) {
                            _ = game.transferInventory(inventoryID: batch.id, from: store.id, to: destination.id)
                        }
                        .disabled(destination.inventoryCount >= destination.type.capacity || batch.isInWorkshop)
                    }
                } label: {
                    Image(systemName: "arrow.left.arrow.right.circle.fill")
                        .foregroundStyle(GameTheme.teal)
                }
            }
            Button {
                showCustomization = true
            } label: {
                Image(systemName: "paintbrush.pointed.fill")
                    .foregroundStyle(.purple)
            }
            .buttonStyle(.plain)
            .disabled(!hasCustomizationOption)
            .opacity(hasCustomizationOption ? 1 : 0.28)
            .accessibilityLabel("\(batch.vehicleName)をカスタマイズ")
        }
        .padding(.vertical, 3)
        .sheet(isPresented: $showCustomization) {
            InventoryCustomizationSheet(storeID: store.id, inventoryID: batch.id)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var hasCustomizationOption: Bool {
        guard !batch.isInWorkshop, !batch.isReserved else { return false }
        return WorkshopProjectKind.allCases.contains {
            game.workshopProjectPreview(
                storeID: store.id,
                inventoryID: batch.id,
                kind: $0, grade: .high
            ) != nil
        }
    }

    private var ageTint: Color {
        let weeks = game.inventoryAgeWeeks(for: batch)
        return weeks <= 2 ? GameTheme.teal : weeks <= 12 ? GameTheme.navy : weeks <= 25 ? GameTheme.orange : GameTheme.danger
    }
}

/// A single quote supplies the drawing, price and the work order. Toggling
/// the artwork never starts work or changes the underlying vehicle.
struct InventoryCustomizationSheet: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let storeID: UUID
    let inventoryID: UUID
    var initialKind: WorkshopProjectKind? = nil
    @State private var selected: WorkshopProjectKind?
    @State private var grade: SpecialtyProductGrade?
    @State private var finished = true
    @State private var message: String?

    private var batch: InventoryBatch? {
        game.stores.first(where: { $0.id == storeID })?.inventory.first(where: { $0.id == inventoryID })
    }

    private func quote(_ kind: WorkshopProjectKind, _ grade: SpecialtyProductGrade?) -> WorkshopProjectPreview? {
        game.workshopProjectPreview(storeID: storeID, inventoryID: inventoryID, kind: kind, grade: grade)
    }

    private func plans(_ batch: InventoryBatch) -> [WorkshopProjectPreview] {
        WorkshopProjectKind.allCases.flatMap { kind -> [WorkshopProjectPreview] in
            let product = MarketProductKind.resolve(productState: kind.productState ?? batch.productState,
                                                    isRareClassic: batch.isRareClassic)
            if product.supportsGrades && kind != .basicService && kind != .repair {
                return SpecialtyProductGrade.allCases.compactMap { quote(kind, $0) }
            }
            return [quote(kind, nil)].compactMap { $0 }
        }
    }

    var body: some View {
        NavigationStack {
            if let batch {
                let options = plans(batch)
                let kinds = WorkshopProjectKind.allCases.filter { kind in options.contains { $0.kind == kind } }
                let kind = selected ?? initialKind ?? kinds.first
                let matches = options.filter { $0.kind == kind }
                if let preview = matches.first(where: { $0.grade == grade }) ?? matches.first ?? options.first {
                    workshop(batch, preview, kinds, options)
                } else {
                    ContentUnavailableView("現在は施工できません", systemImage: "wrench.and.screwdriver")
                        .toolbar { closeButton }
                }
            } else {
                ContentUnavailableView("在庫が見つかりません", systemImage: "car")
                    .toolbar { closeButton }
            }
        }
        .alert("施工の受付", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK") {
                if batch?.isInWorkshop == true { dismiss() }
            }
        } message: { Text(message ?? "") }
    }

    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } }
    }

    private func choose(_ kind: WorkshopProjectKind) {
        selected = kind
        grade = nil
        finished = true
    }

    private func projectPicker(_ kinds: [WorkshopProjectKind], selection: WorkshopProjectKind) -> some View {
        let index = kinds.firstIndex(of: selection) ?? 0
        return HStack(spacing: 8) {
            if kinds.count > 1 {
                Button { choose(kinds[(index + kinds.count - 1) % kinds.count]) } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }.accessibilityLabel("前の施工プラン")
            }
            Menu {
                ForEach(kinds) { kind in
                    Button { choose(kind) } label: {
                        Label(kind.name, systemImage: selection == kind ? "checkmark" : kind.icon)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: selection.icon)
                    Text(selection.name).lineLimit(1).minimumScaleFactor(0.7)
                    if kinds.count > 1 { Image(systemName: "chevron.down").font(.caption.bold()) }
                }
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(.white)
                .background(GameTheme.navy, in: RoundedRectangle(cornerRadius: 12))
            }.disabled(kinds.count == 1)
            if kinds.count > 1 {
                Button { choose(kinds[(index + 1) % kinds.count]) } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }.accessibilityLabel("次の施工プラン")
            }
        }
        .font(.subheadline.bold()).foregroundStyle(GameTheme.navy)
        .background(GameTheme.panel, in: RoundedRectangle(cornerRadius: 12))
        .buttonStyle(.gamePress)
    }

    private func workshop(_ car: InventoryBatch, _ preview: WorkshopProjectPreview,
                          _ kinds: [WorkshopProjectKind], _ options: [WorkshopProjectPreview]) -> some View {
        let kind = preview.kind
        let product = MarketProductKind.resolve(productState: kind.productState ?? car.productState, isRareClassic: car.isRareClassic)
        let grades = options.filter { $0.kind == kind }.compactMap(\.grade)
        let after = VehicleFinish(kind: kind, grade: preview.grade, condition: preview.resultingCondition)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 0) {
                    LotScene(modelID: car.modelID, category: car.category, vehicleID: car.id,
                             finish: finished ? after : VehicleFinish(car), comparing: after.state)
                        .frame(height: 230)
                        .overlay(alignment: .topLeading) {
                            Text(finished ? "完成予想" : car.productState.name)
                                .font(.caption.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(GameTheme.navy, in: Capsule()).padding(10)
                        }
                    Picker("外観を比較", selection: $finished) {
                        Text("現在").tag(false)
                        Text("仕上がり").tag(true)
                    }
                    .pickerStyle(.segmented).padding(10)
                }
                .background(GameTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 16))

                projectPicker(kinds, selection: kind)

                VStack(alignment: .leading, spacing: 14) {
                    if let current = preview.grade {
                        HStack(spacing: 3) {
                            ForEach(grades) { option in
                                Button {
                                    grade = option
                                    finished = true
                                } label: {
                                    Text(option.name(for: product))
                                        .font(.caption.bold()).lineLimit(2).minimumScaleFactor(0.78)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .foregroundStyle(current == option ? Color.white : GameTheme.navy)
                                        .background(current == option ? GameTheme.navy : GameTheme.cream,
                                                    in: RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.gamePress)
                                .accessibilityAddTraits(current == option ? .isSelected : [])
                            }
                        }.accessibilityLabel("仕上げ")
                    }
                    HStack {
                        MetricView(title: "施工費", value: preview.cost.currency)
                        MetricView(title: "納期", value: "\(preview.estimatedWeeks)週")
                        MetricView(title: "販売目安", value: preview.projectedSalePrice.currency, tint: GameTheme.teal)
                    }
                    HStack {
                        Text("外装")
                        Text("\(car.condition.exterior) → \(preview.resultingCondition.exterior)")
                        Spacer()
                        Label(preview.fulfillmentMode.name, systemImage: "wrench.and.screwdriver")
                    }
                    .font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                    DisclosureGroup("車両状態と施工方法") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("現在　\(car.condition.displayText)")
                            Text("完了時　\(preview.resultingCondition.displayText)")
                            Text("整備担当と設備が空いていれば内製し、それ以外は外注します。")
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 5)
                    }
                    .font(.caption).tint(GameTheme.navy)
                }.gameCard()
            }
            .padding(14)
        }
        .background(GameTheme.cream)
        .navigationTitle(car.vehicleName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(GameTheme.hudBottom, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar { closeButton }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                if game.cash < preview.cost {
                    Text("資金が\((preview.cost - game.cash).currency)不足しています").font(.caption.bold()).foregroundStyle(GameTheme.danger)
                }
                Button {
                    let started = game.startWorkshopProject(storeID: storeID, inventoryID: inventoryID,
                                                            kind: kind, grade: preview.grade, fulfillment: preview.fulfillmentMode)
                    message = started ? "\(kind.name)を\(preview.fulfillmentMode.name)で開始しました。" : "現金、設備、担当者、車両状態をご確認ください。"
                } label: {
                    Text("\(preview.cost.currency)で\(kind.name)を開始").font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                }
                .buttonStyle(.gamePrimary).tint(GameTheme.teal).disabled(game.cash < preview.cost)
            }
            .padding(12).background(GameTheme.panel)
        }
    }
}

struct StoresView: View {
    @EnvironmentObject private var game: GameEngine
    @State private var selectedStore: Store?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(game.stores) { store in
                        Button { selectedStore = store } label: { StoreOperatingCard(store: store) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(14)
            }
            .background(GameTheme.cream)
            .navigationTitle("店舗経営")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selectedStore) { store in StoreSettingsView(storeID: store.id) }
        }
    }
}

private struct StoreOperatingCard: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.name).font(.headline).foregroundStyle(GameTheme.ink)
                    let businessLabel = game.regionalNicheLeaderLabel(for: store) ?? game.derivedBusinessName(for: store)
                    Text("\(businessLabel)・\(store.marketPolicy.targetPurpose.name)狙い")
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            HStack {
                MetricView(title: "販売", value: "\(store.lastSales)台")
                MetricView(title: "売上", value: store.lastRevenue.currency)
                MetricView(title: "営業利益", value: store.lastProfit.currency, tint: store.lastProfit >= 0 ? GameTheme.teal : GameTheme.danger)
            }
            HStack(spacing: 10) {
                Label("在庫 \(store.inventoryCount)/\(store.type.capacity)", systemImage: "car.2.fill")
                Label("口コミ \(store.reviewRatingText)（\(store.reviewCount)件）", systemImage: "hand.thumbsup.fill")
                Label("店員 \(store.staff)", systemImage: "person.2.fill")
            }
            .font(.caption.bold()).foregroundStyle(.secondary)
            if let strongest = store.causes.max(by: { abs($0.effect) < abs($1.effect) }) {
                HStack {
                    Image(systemName: strongest.effect >= 0 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                    Text(strongest.title)
                    Spacer()
                    Text(String(format: "%+.1f台", strongest.effect)).monospacedDigit()
                }
                .font(.caption.bold())
                .foregroundStyle(strongest.effect >= 0 ? GameTheme.teal : GameTheme.orange)
                .padding(9).background((strongest.effect >= 0 ? GameTheme.teal : GameTheme.orange).opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .gameCard()
    }
}

struct StoreSettingsView: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let storeID: UUID
    @State private var draft: Store?
    @State private var confirmClose = false
    @State private var renovationMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let store = Binding($draft) {
                    VStack(spacing: 16) {
                        if let remaining = store.wrappedValue.openingMonthsRemaining {
                            Label("新店舗を建設中・完成まで\(remaining)週間", systemImage: "hammer.fill")
                                .font(.subheadline.bold())
                                .foregroundStyle(GameTheme.navy)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(13)
                                .background(Color.yellow.opacity(0.34))
                                .clipShape(RoundedRectangle(cornerRadius: 13))
                        } else if let remaining = store.wrappedValue.renovationMonthsRemaining,
                                  let target = store.wrappedValue.pendingType {
                            Label("\(target.name)へ改装中・完成まで\(remaining)週間", systemImage: "wrench.and.screwdriver.fill")
                                .font(.subheadline.bold())
                                .foregroundStyle(GameTheme.navy)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(13)
                                .background(GameTheme.orange.opacity(0.16))
                                .clipShape(RoundedRectangle(cornerRadius: 13))
                        }
                        VStack(alignment: .leading, spacing: 13) {
                            SectionTitle(title: "店舗方針", subtitle: "保存した変更は次週の来店配分から反映されます")
                            if store.wrappedValue.pendingMarketPolicy != nil {
                                Label("次週反映予定の方針があります", systemImage: "clock.arrow.circlepath")
                                    .font(.caption).foregroundStyle(GameTheme.orange)
                            }
                            let pricePercent = Int(((store.wrappedValue.priceIndex - 1) * 100).rounded())
                            Text(pricePercent == 0 ? "価格指示  相場" : "価格指示  \(pricePercent > 0 ? "＋" : "−")\(abs(pricePercent))%")
                                .font(.subheadline.bold())
                            Slider(value: store.priceIndex, in: 0.90...1.10, step: 0.01).tint(GameTheme.teal)
                            HStack {
                                Text("−10%").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text("相場").font(.caption.bold()).foregroundStyle(GameTheme.teal)
                                Spacer()
                                Text("＋10%").font(.caption).foregroundStyle(.secondary)
                            }
                            Picker("狙う用途", selection: store.marketPolicy.targetPurpose) {
                                ForEach(CustomerPurpose.allCases) { Text($0.name).tag($0) }
                            }.pickerStyle(.menu)
                            Text("重点車種（最大3車種）").font(.caption.bold())
                            ForEach(VehicleCategory.allCases) { category in
                                Button {
                                    if store.wrappedValue.marketPolicy.priorityCategories.contains(category) {
                                        store.wrappedValue.marketPolicy.priorityCategories.remove(category)
                                    } else if store.wrappedValue.marketPolicy.priorityCategories.count < 3 {
                                        store.wrappedValue.marketPolicy.priorityCategories.insert(category)
                                    }
                                } label: {
                                    Label(category.name, systemImage: store.wrappedValue.marketPolicy.priorityCategories.contains(category) ? "checkmark.circle.fill" : "circle")
                                }
                                .buttonStyle(.plain)
                            }
                            Text("産地ラベル").font(.caption.bold())
                            HStack(spacing: 12) {
                                ForEach(VehicleOrigin.allCases) { origin in
                                    Button {
                                        if store.wrappedValue.marketPolicy.priorityOrigins.contains(origin) {
                                            store.wrappedValue.marketPolicy.priorityOrigins.remove(origin)
                                        } else {
                                            store.wrappedValue.marketPolicy.priorityOrigins.insert(origin)
                                        }
                                    } label: {
                                        Label(origin.name, systemImage: store.wrappedValue.marketPolicy.priorityOrigins.contains(origin) ? "checkmark.circle.fill" : "circle")
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            Text("受け入れる車両状態").font(.caption.bold())
                            ForEach(VehicleConditionBand.allCases) { condition in
                                Button {
                                    guard condition != .normal else { return }
                                    if store.wrappedValue.marketPolicy.acceptedConditions.contains(condition) {
                                        store.wrappedValue.marketPolicy.acceptedConditions.remove(condition)
                                    } else {
                                        store.wrappedValue.marketPolicy.acceptedConditions.insert(condition)
                                    }
                                } label: {
                                    Label(condition.name, systemImage: store.wrappedValue.marketPolicy.acceptedConditions.contains(condition) ? "checkmark.circle.fill" : "circle")
                                }
                                .buttonStyle(.plain)
                            }
                            if !store.wrappedValue.facilities.isEmpty {
                                Divider()
                                ForEach(store.wrappedValue.facilities.sorted(by: { $0.name < $1.name })) { facility in
                                    Label("\(facility.name)・月\(facility.monthlyCost.currency)", systemImage: facility.icon)
                                        .font(.caption.bold()).foregroundStyle(GameTheme.teal)
                                }
                            }
                            let installable = StoreFacility.allCases.filter {
                                !store.wrappedValue.facilities.contains($0) && $0.minimumGridCells <= store.wrappedValue.plotIDs.count
                            }
                            if !installable.isEmpty {
                                Divider()
                                Text("施設を追加（業態と独立）").font(.caption.bold())
                                ForEach(installable) { facility in
                                    HStack {
                                        Label("\(facility.name)・\(facility.installationCost.currency)", systemImage: facility.icon)
                                            .font(.caption)
                                        Spacer()
                                        Button("設置") {
                                            if game.installFacility(facility, at: storeID) {
                                                draft = game.stores.first(where: { $0.id == storeID })
                                            }
                                        }
                                        .buttonStyle(.gameSecondary).font(.caption.bold())
                                        .disabled(game.cash < facility.installationCost)
                                    }
                                }
                            }
                        }
                        .gameCard()
                        if game.stores.count > 1 {
                            Button(role: .destructive) { confirmClose = true } label: {
                                Label("この店舗を撤退・売却する", systemImage: "rectangle.portrait.and.arrow.right")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.gameSecondary)
                        }
                        VStack(alignment: .leading, spacing: 13) {
                            SectionTitle(title: "広告と整備能力", subtitle: "整備担当の工数と設備ベイは独立した制約です")
                            Text("広告予算  \(store.wrappedValue.advertising.currency)/月").font(.subheadline.bold())
                            Slider(value: Binding(get: { Double(store.wrappedValue.advertising) }, set: { store.wrappedValue.advertising = Int($0) }), in: 0...500, step: 20).tint(GameTheme.orange)
                            Text("設定額だけを費用計上し、社員運用中もこの上限に沿って集客します。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Divider()
                            Stepper(
                                "商品化目標品質  \(store.wrappedValue.automaticServiceTargetQuality)",
                                value: store.automaticServiceTargetQuality,
                                in: 70...95,
                                step: 5
                            )
                            Picker("ベイ満杯時", selection: store.workshopOverflowPolicy) {
                                ForEach(WorkshopOverflowPolicy.allCases) { Text($0.name).tag($0) }
                            }
                            .pickerStyle(.menu)
                            HStack {
                                MetricView(title: "週次工数", value: "\(store.wrappedValue.weeklyWorkshopLabor)")
                                MetricView(
                                    title: "ベイ",
                                    value: "整備\(store.wrappedValue.serviceBays)／カスタム\(store.wrappedValue.customizationBays)"
                                )
                                MetricView(title: "進行中", value: "\(store.wrappedValue.inventory.filter { $0.isInWorkshop }.count)台")
                            }
                        }
                        .gameCard()
                        VStack(alignment: .leading, spacing: 13) {
                            SectionTitle(title: "店員配置", subtitle: "個人ごとの能力と給与で運営")
                            HStack {
                                MetricView(title: "店員", value: "\(store.wrappedValue.staff)名")
                                MetricView(title: "月額給与", value: store.wrappedValue.employeeMonthlyPayroll.currency)
                                MetricView(
                                    title: "担当枠",
                                    value: "軽10〜20／他5〜10件"
                                )
                                MetricView(title: "固定客", value: "\(store.wrappedValue.customers.count)組")
                            }
                            Text("採用・担当配置・4能力研修・自動化設定は店舗画面の「店員」で行います。販売・店舗買取・AA入札は軽／コンパクト1工数、その他2工数です。仕入担当は店舗買取と2種類のAAで工数を共有します。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .gameCard()
                        let upgrades = store.wrappedValue.isOperational && !store.wrappedValue.isRenovating
                            ? StoreType.allCases.filter { $0 != store.wrappedValue.type && $0.buildCost > store.wrappedValue.type.buildCost && $0.capacity >= store.wrappedValue.inventoryCount }
                            : []
                        if !upgrades.isEmpty {
                            VStack(alignment: .leading, spacing: 11) {
                                SectionTitle(title: "店舗改装", subtitle: "営業を続けながら設備と展示能力を拡張")
                                ForEach(upgrades) { type in
                                    let quote = game.renovationQuote(for: storeID, to: type)
                                    HStack {
                                        Image(decorative: type.storefront).resizable().scaledToFill()
                                            .frame(width: 79, height: 68).clipped()
                                            .clipShape(RoundedRectangle(cornerRadius: 9))
                                        VStack(alignment: .leading) {
                                            Text(type.name).font(.subheadline.bold())
                                            if let obstacle = quote?.obstacle {
                                                Text("展示\(type.capacity)台・\(obstacle.message)").font(.caption).foregroundStyle(.secondary)
                                            } else if let quote {
                                                Text("展示\(type.capacity)台・工期\(quote.weeks)週間・改装費\(quote.cost.currency)").font(.caption).foregroundStyle(.secondary)
                                                if !quote.addedPlots.isEmpty {
                                                    Text("隣の\(quote.addedPlots.count)区画の取得と解体を含みます").font(.caption2).foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                        Spacer()
                                        Button("改装") {
                                            if game.renovateStore(storeID, to: type) {
                                                draft = game.stores.first(where: { $0.id == storeID })
                                                renovationMessage = "\(type.name)への改装を開始しました。マップ上で工事の進行を確認できます"
                                            } else {
                                                let shortfall = (quote?.cost ?? 0) - game.cash
                                                renovationMessage = shortfall > 0
                                                    ? "資金が\(shortfall.currency)足りません"
                                                    : "この店舗は改装できません"
                                            }
                                        }.buttonStyle(.gameSecondary).tint(GameTheme.teal)
                                            .disabled(quote == nil || quote?.obstacle != nil)
                                    }
                                }
                            }.gameCard()
                        }
                    }
                    .padding(15)
                }
            }
            .background(GameTheme.cream)
            .navigationTitle("店舗・運営方針")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button("保存") { if let draft { game.updateStore(draft) }; dismiss() }.bold() }
            }
            .onAppear { draft = game.stores.first(where: { $0.id == storeID }) }
            .confirmationDialog("この店舗から撤退しますか？", isPresented: $confirmClose, titleVisibility: .visible) {
                Button("撤退・資産を売却", role: .destructive) {
                    game.closeStore(storeID)
                    dismiss()
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("所有地は時価、設備は簿価の30%、在庫は原価の80%で売却します。この店の固定客は離れます。店舗と設備は撤去され、使用していた区画は更地になります。この操作は取り消せません。")
            }
            .alert("店舗改装", isPresented: Binding(get: { renovationMessage != nil }, set: { if !$0 { renovationMessage = nil } })) {
                Button("OK") { renovationMessage = nil }
            } message: { Text(renovationMessage ?? "") }
        }
    }
}
