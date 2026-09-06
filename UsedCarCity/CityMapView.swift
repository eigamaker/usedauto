import SwiftUI

struct CityMapView: View {
    @EnvironmentObject private var game: GameEngine
    @Binding var isExpanded: Bool
    @State private var layer: MapLayer = CommandLine.arguments.contains("-demo-competition") ? .competition : (CommandLine.arguments.contains("-demo-vehicle-demand") ? .vehicleDemand : .normal)
    @State private var demandCategory: VehicleCategory = .kei
    @State private var inspectedPlot: LandPlot?
    @State private var selectedPlot: LandPlot?
    @State private var selectedFacility: MapFacility?
    @State private var pendingPlot: LandPlot?
    @State private var pendingFacility: MapFacility?
    @State private var focusRequest: MapFocusRequest?
    @State private var showSearch = false
    @State private var showNationalMap = false
    @State private var showCompanyDashboard = false
    @State private var showMarketNewspaper = false
    @State private var didOpenDemoFacility = false
    @State private var showGuideProfitLoss = false

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ZStack {
                    GridCityMapSurface(
                        layer: layer,
                        demandCategory: demandCategory,
                        selectedPlot: $inspectedPlot,
                        selectedFacility: $selectedFacility,
                        focusRequest: focusRequest,
                        isExpanded: isExpanded,
                        toggleExpanded: { isExpanded.toggle() }
                    )
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    VStack(spacing: 0) {
                        HStack {
                            Menu {
                                Button { showNationalMap = true } label: { Label("全国へ展開", systemImage: "globe.asia.australia.fill") }
                                Button { showCompanyDashboard = true } label: { Label("経営本部", systemImage: "chart.bar.xaxis") }
                                Button { showMarketNewspaper = true } label: { Label("街の新聞", systemImage: "newspaper.fill") }
                            } label: {
                                Label("都市メニュー", systemImage: "building.2.fill")
                                    .font(.caption.bold()).foregroundStyle(.white)
                                    .padding(.horizontal, 14).frame(height: 44)
                                    .background(GameTheme.navy.opacity(0.92)).clipShape(Capsule())
                            }
                            GuideToggleButton()
                            Spacer()
                            Menu {
                                ForEach(MapLayer.allCases) { item in
                                    if item == .vehicleDemand {
                                        Menu {
                                            ForEach(VehicleCategory.allCases) { category in
                                                Button {
                                                    demandCategory = category
                                                    withAnimation(.easeInOut(duration: 0.25)) { layer = .vehicleDemand }
                                                } label: { Label(category.name, systemImage: category.icon) }
                                            }
                                        } label: {
                                            Label(item.name, systemImage: item.icon)
                                        }
                                    } else {
                                        Button {
                                            withAnimation(.easeInOut(duration: 0.25)) { layer = item }
                                        } label: {
                                            Label(item.name, systemImage: item.icon)
                                        }
                                    }
                                }
                            } label: {
                                MapTopControlIcon(title: layer.name, icon: "square.3.layers.3d.top.filled")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 8)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(DistrictKind.allCases) { district in
                                    Button {
                                        inspectedPlot = nil
                                        focusRequest = MapFocusRequest(district: district)
                                    } label: {
                                        Label(district.shortName, systemImage: district.symbol)
                                            .font(.caption.bold()).foregroundStyle(GameTheme.ink)
                                            .padding(.horizontal, 12).frame(height: 36)
                                            .background(.regularMaterial).clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(district.name)へ移動")
                                }
                            }
                            .padding(.horizontal, 10)
                        }
                        .padding(.top, 8)
                        Spacer()
                        MapBottomHUD(layer: layer, demandCategory: demandCategory)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 8)
                            .allowsHitTesting(false)
                    }
                    VStack {
                        Spacer()
                        if let inspectedPlot, let current = game.plot(id: inspectedPlot.id) {
                            MapParcelPreview(plot: current, open: { selectedPlot = current }, close: { self.inspectedPlot = nil })
                                .padding(.horizontal, 14).padding(.bottom, 82)
                        } else {
                            MapHomeControls(
                                openStore: { store in
                                    guard let plot = game.plot(id: store.plotID) else { return }
                                    focusRequest = MapFocusRequest(plotID: plot.id)
                                    selectedPlot = plot
                                },
                                openFacility: { selectedFacility = $0 },
                                showSearch: { showSearch = true }
                            )
                            .padding(.horizontal, 14).padding(.bottom, 82)
                        }
                    }
                    GuideFloatingPanel(bounds: proxy.size, perform: handleGuideAction)
                }
            }
            .background(Color(red: 0.71, green: 0.83, blue: 0.91))
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selectedPlot) { plot in
                PlotDetailView(plotID: plot.id).presentationDetents([.large]).presentationDragIndicator(.visible)
            }
            .sheet(item: $selectedFacility, onDismiss: {
                if let pendingPlot { self.pendingPlot = nil; selectedPlot = pendingPlot }
            }) { facility in
                FacilityHubSheet(facility: facility) { plot in
                    focusRequest = MapFocusRequest(plotID: plot.id)
                    pendingPlot = plot
                    selectedFacility = nil
                }
                .presentationDetents([.height(270), .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showSearch, onDismiss: {
                if let pendingFacility { self.pendingFacility = nil; selectedFacility = pendingFacility }
            }) {
                MapSearchView { facility in pendingFacility = facility; showSearch = false } focusDistrict: { kind in
                    focusRequest = MapFocusRequest(district: kind); showSearch = false
                }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showCompanyDashboard) {
                CompanyDashboardView()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showMarketNewspaper) {
                MarketNewspaperView()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .fullScreenCover(isPresented: $showNationalMap) {
                NationalExpansionView()
            }
            .sheet(isPresented: $showGuideProfitLoss) {
                GuideProfitLossLessonView()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .onAppear(perform: openDemoFacilityIfNeeded)
        }
    }

    /// ガイドカードの誘導ボタンから、該当画面へ移動します。
    private func handleGuideAction(_ action: GuideAction) {
        switch action {
        case .focusRecommendedPlot:
            guard let plot = game.recommendedFoundingPlot else { return }
            focusRequest = MapFocusRequest(plotID: plot.id)
        case .openChosenPlot:
            let target = game.tutorialPlotID.flatMap { game.plot(id: $0) } ?? game.recommendedFoundingPlot
            guard let target else { return }
            focusRequest = MapFocusRequest(plotID: target.id)
            selectedPlot = target
        case .openStore(let panel):
            guard let store = game.stores.first, let plot = game.plot(id: store.plotID) else { return }
            game.requestGuideStorePanel(panel)
            focusRequest = MapFocusRequest(plotID: plot.id)
            selectedPlot = plot
        case .openWeeklyReport:
            guard game.lastReport != nil else { return }
            game.presentLatestWeeklyReport()
        case .openProfitLossLesson:
            showGuideProfitLoss = true
        }
    }

    private func openDemoFacilityIfNeeded() {
        guard !didOpenDemoFacility else { return }
        let storeArguments = ["-demo-store", "-demo-team", "-demo-finance", "-demo-proposal", "-demo-catalog", "-demo-tutorial-purchase"]
        if storeArguments.contains(where: CommandLine.arguments.contains),
           let store = game.stores.first, let plot = game.plot(id: store.plotID) {
            didOpenDemoFacility = true
            focusRequest = MapFocusRequest(plotID: plot.id)
            selectedPlot = plot
            return
        }
        let facility: MapFacility? = if CommandLine.arguments.contains("-demo-auction") {
            .auction
        } else if CommandLine.arguments.contains("-demo-workshop") {
            .workshop
        } else {
            nil
        }
        guard let facility else { return }
        selectedFacility = facility
        didOpenDemoFacility = true
    }

}

private struct MapParcelPreview: View {
    let plot: LandPlot
    let open: () -> Void
    let close: () -> Void

    private var status: String {
        switch plot.occupant {
        case .player: "自社店舗"
        case .competitor(let name): name
        case .available: plot.development == nil ? "取得・建替え可" : "開発中"
        case .unavailable: "対象外"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("\(plot.district.name) \(plot.localNumber)番", systemImage: plot.district.symbol)
                    .font(.subheadline.bold())
                Spacer(minLength: 4)
                Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 44, height: 44) }
                    .accessibilityLabel("区画の選択を解除")
            }
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(status).font(.caption.bold()).foregroundStyle(GameTheme.teal)
                    Text("\(plot.structure.name)・\(plot.area)㎡").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: open) {
                    Label("詳細を開く", systemImage: "arrow.right").font(.subheadline.bold()).padding(.vertical, 5)
                }
                .buttonStyle(.borderedProminent).tint(GameTheme.teal)
            }
        }
        .padding(14).background(.regularMaterial).clipShape(RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
    }
}

private struct MapTopControlIcon: View {
    let title: String
    let icon: String

    var body: some View {
        Image(systemName: icon)
            .font(.subheadline.bold())
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(GameTheme.navy.opacity(0.88))
            .clipShape(Circle())
            .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
            .accessibilityLabel(title)
    }
}

private struct MapBottomHUD: View {
    @EnvironmentObject private var game: GameEngine
    let layer: MapLayer
    let demandCategory: VehicleCategory

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Label("翠浜市", systemImage: "building.2.fill")
                    .font(.subheadline.bold())
                if layer != .normal {
                    Text(layer == .demand ? "地区ごとに固定された今週の購入需要です" : layer == .vehicleDemand ? "\(demandCategory.name)の需要が強い地域を表示" : "固定需要を自社と競合の商圏で奪い合います")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                HStack(spacing: 9) {
                    MapLegendItem(title: "自社中古車店", color: GameTheme.teal)
                    MapLegendItem(title: "競合", color: GameTheme.orange)
                    MapLegendItem(title: "タップで区画確認", color: .gray)
                }
                .padding(.top, 2)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("全\(game.plots.count)区画").font(.caption.bold())
                Text("6地域・自社\(game.stores.count)店舗").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 10)
        .background(.ultraThinMaterial.opacity(0.94))
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }
}

private struct MapLegendItem: View {
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(GameTheme.ink.opacity(0.78))
    }
}

private struct MapHomeControls: View {
    @EnvironmentObject private var game: GameEngine
    let openStore: (Store) -> Void
    let openFacility: (MapFacility) -> Void
    let showSearch: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if game.stores.count == 1, let store = game.stores.first {
                Button { openStore(store) } label: {
                    shortcutLabel("店舗", icon: "storefront.fill")
                }
                .buttonStyle(.plain)
            } else {
                Menu {
                    ForEach(game.stores) { store in
                        Button {
                            openStore(store)
                        } label: {
                            Label(store.name, systemImage: "storefront.fill")
                        }
                    }
                } label: {
                    shortcutLabel("店舗", icon: "storefront.fill")
                }
                .disabled(game.stores.isEmpty)
            }

            Button { openFacility(.auction) } label: {
                shortcutLabel("AA", icon: MapFacility.auction.icon)
            }
            .buttonStyle(.plain)

            Menu {
                ForEach(MapFacility.allCases.filter { $0 != .auction }) { facility in
                    Button { openFacility(facility) } label: {
                        Label(facility.shortName, systemImage: facility.icon)
                    }
                }
            } label: {
                shortcutLabel("その他", icon: "ellipsis.circle.fill")
            }

            Spacer()
            Button(action: showSearch) {
                Image(systemName: "magnifyingglass").font(.headline.bold()).foregroundStyle(.white).frame(width: 44, height: 44).background(GameTheme.navy.opacity(0.9)).clipShape(Circle())
            }
            .accessibilityLabel("マップ検索")
        }
        .shadow(color: .black.opacity(0.22), radius: 7, y: 3)
    }

    private func shortcutLabel(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .padding(.vertical, 11)
            .background(GameTheme.navy.opacity(0.92))
            .clipShape(Capsule())
    }
}

private struct MapSearchView: View {
    @Environment(\.dismiss) private var dismiss
    let selectFacility: (MapFacility) -> Void
    let focusDistrict: (DistrictKind) -> Void
    @State private var query = ""
    var body: some View {
        NavigationStack {
            List {
                Section("経営施設") {
                    ForEach(MapFacility.allCases.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { facility in
                        Button { selectFacility(facility) } label: { Label(facility.name, systemImage: facility.icon).foregroundStyle(GameTheme.ink) }
                    }
                }
                Section("地区") {
                    ForEach(DistrictKind.allCases.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { kind in
                        Button { focusDistrict(kind) } label: { Label(kind.name, systemImage: kind.symbol).foregroundStyle(GameTheme.ink) }
                    }
                }
            }.searchable(text: $query, prompt: "施設・地区を検索").navigationTitle("マップ検索").toolbar { ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } } }
        }
    }
}

struct NationalExpansionView: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    @State private var selectedCityID = "suihama"
    @State private var sourceStoreID: UUID?
    @State private var shippingCategory: VehicleCategory = .kei
    @State private var shippingCount = 1
    @State private var message: String?

    private var selectedCity: NationalCity {
        game.nationalCities.first(where: { $0.id == selectedCityID }) ?? game.nationalCities[0]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    nationalSummary
                    nationalExpansionQuest
                    NationalNetworkMap(cities: game.nationalCities, operations: game.regionalOperations, selection: $selectedCityID)
                    cityDetail(selectedCity)
                    if selectedCity.id != "suihama", game.regionalOperation(for: selectedCity.id) != nil {
                        logisticsCard(selectedCity)
                    }
                    nationalCampaign
                }
                .padding(15)
            }
            .background(GameTheme.cream)
            .navigationTitle("全国事業マップ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("翠浜市へ戻る") { dismiss() } }
            }
            .onAppear { sourceStoreID = sourceStoreID ?? game.stores.first?.id }
            .alert("全国展開", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: { Text(message ?? "") }
        }
    }

    private var nationalSummary: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("翠浜モーターズ 全国戦略室").font(.headline)
                    Text("本拠地の経営を維持しながら、地域市場へ進出します").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "globe.asia.australia.fill").font(.title).foregroundStyle(GameTheme.teal)
            }
            HStack {
                MetricView(title: "進出都市", value: "\(1 + game.regionalOperations.count)都市", tint: GameTheme.teal)
                MetricView(title: "域外店舗", value: "\(game.regionalOperations.reduce(0) { $0 + $1.networkStores })店")
                MetricView(title: "全国認知", value: "\(Int(game.nationalBrandStrength * 100))")
            }
        }
        .gameCard()
    }

    private var nationalExpansionQuest: some View {
        let status = game.milestoneStatuses.first(where: { $0.id == .nationalExpansion })
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: game.canExpandNationally ? "checkmark.seal.fill" : "lock.fill")
                    .foregroundStyle(game.canExpandNationally ? GameTheme.teal : GameTheme.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.canExpandNationally ? "全国展開クエスト達成" : "全国展開クエスト")
                        .font(.subheadline.bold())
                    Text("企業価値4.5億円へ成長すると地域本社を開設できます")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(status?.progressText ?? "")
                    .font(.caption.bold().monospacedDigit())
            }
            ProgressView(value: status?.progress ?? 0)
                .tint(game.canExpandNationally ? GameTheme.teal : GameTheme.orange)
        }
        .gameCard()
    }

    @ViewBuilder private func cityDetail(_ city: NationalCity) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: city.name, subtitle: "\(city.region)・人口\(city.population.formatted())人")
            HStack {
                MetricView(title: "所得", value: String(format: "%.2f", city.incomeIndex))
                MetricView(title: "地価", value: String(format: "%.2f", city.landPriceIndex))
                MetricView(title: "競争", value: String(format: "%.2f", city.competitionIndex))
                MetricView(title: "成長", value: String(format: "%+.1f%%", (city.growthRate - 1) * 100), tint: .green)
            }
            Label("主力需要：\(city.marketLabel)", systemImage: "car.2.fill")
                .font(.subheadline.bold()).foregroundStyle(GameTheme.navy)

            if city.id == "suihama" {
                Label("現在の本拠地。区画単位の店舗経営は翠浜市マップで行います。", systemImage: "star.fill")
                    .font(.caption).foregroundStyle(GameTheme.teal)
            } else if let operation = game.regionalOperation(for: city.id) {
                Divider()
                HStack {
                    MetricView(title: "販売網", value: "\(operation.networkStores)店舗")
                    MetricView(title: "地域在庫", value: "\(operation.inventoryCount)台")
                    MetricView(title: "前月販売", value: "\(operation.lastSales)台")
                    MetricView(title: "前月利益", value: operation.lastProfit.currency, tint: operation.lastProfit >= 0 ? GameTheme.teal : GameTheme.danger)
                }
                HStack(spacing: 10) {
                    expansionButton(title: "FC出店", detail: game.franchiseCost(in: city.id).currency, icon: "person.2.badge.plus", color: GameTheme.teal) {
                        message = game.openFranchise(in: city.id) ? "\(city.name)にフランチャイズ店を開設しました" : "資金または出店上限を確認してください"
                    }
                    expansionButton(title: "地場店M&A", detail: game.acquisitionCost(in: city.id).currency, icon: "building.2.crop.circle", color: .purple) {
                        message = game.acquireLocalDealer(in: city.id) ? "\(city.name)の地場販売店を取得しました" : "資金または買収上限を確認してください"
                    }
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text("地域広告 \(operation.advertisingBudget.currency)/月").font(.caption.bold())
                    Slider(value: Binding(
                        get: { Double(game.regionalOperation(for: city.id)?.advertisingBudget ?? 0) },
                        set: { game.updateRegionalAdvertising(cityID: city.id, budget: Int($0)) }
                    ), in: 0...600, step: 20).tint(GameTheme.orange)
                }
            } else {
                Divider()
                Button {
                    message = game.establishRegionalOffice(in: city.id)
                        ? "\(city.name)に地域本社を開設しました"
                        : (game.canExpandNationally ? "開設資金が不足しています" : "企業価値4.5億円以上で全国展開が解放されます")
                } label: {
                    HStack {
                        Image(systemName: "building.2.fill")
                        VStack(alignment: .leading) {
                            Text("地域本社を開設").font(.headline)
                            Text("初期投資 \(city.expansionCost.currency)・輸送\(city.shippingMonths)週間").font(.caption)
                        }
                        Spacer()
                        Image(systemName: game.canExpandNationally ? "chevron.right" : "lock.fill")
                    }
                    .padding(13).foregroundStyle(.white).background(GameTheme.navy).clipShape(RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(.plain)
            }
        }
        .gameCard()
    }

    private func logisticsCard(_ city: NationalCity) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionTitle(title: "都市間物流", subtitle: "翠浜市の在庫を\(city.name)へ輸送")
            Picker("発送元店舗", selection: $sourceStoreID) {
                ForEach(game.stores) { store in Text(store.name).tag(Optional(store.id)) }
            }
            .pickerStyle(.menu)
            Picker("車種", selection: $shippingCategory) {
                ForEach(VehicleCategory.allCases) { category in Text(category.name).tag(category) }
            }
            .pickerStyle(.menu)
            Stepper("輸送台数 \(shippingCount)台", value: $shippingCount, in: 1...5)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("所要 \(city.shippingMonths)週間").font(.subheadline.bold())
                    Text("輸送費 \(Int((Double(city.shippingCostPerVehicle * shippingCount) * game.economicCostMultipliers.logistics).rounded()).currency)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("輸送を手配") {
                    guard let sourceStoreID else { message = "発送元店舗を選択してください"; return }
                    message = game.shipInventoryToRegion(cityID: city.id, from: sourceStoreID, category: shippingCategory, count: shippingCount)
                        ? "\(shippingCategory.name)\(shippingCount)台を発送しました"
                        : "対象在庫または輸送費が不足しています"
                }
                .buttonStyle(.borderedProminent).tint(GameTheme.teal)
            }
            let shipments = game.intercityShipments.filter { $0.destinationCityID == city.id }
            ForEach(shipments) { shipment in
                HStack {
                    Image(systemName: "truck.box.fill").foregroundStyle(GameTheme.orange)
                    Text("\(shipment.category.name) \(shipment.count)台").font(.caption.bold())
                    Spacer()
                    Text("あと\(shipment.monthsRemaining)週間").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .gameCard()
    }

    private var nationalCampaign: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "全国ブランド", subtitle: "進出都市すべての集客力を底上げ")
            HStack {
                Label("現在の全国認知度 \(Int(game.nationalBrandStrength * 100))", systemImage: "megaphone.fill")
                    .font(.subheadline.bold())
                Spacer()
                Button("全国広告 1,200万円") {
                    message = game.runNationalCampaign() ? "全国広告を開始しました" : "進出都市または現金が不足しています"
                }
                .buttonStyle(.bordered).tint(GameTheme.orange)
            }
        }
        .gameCard()
    }

    private func expansionButton(title: String, detail: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption.bold())
                Text(detail).font(.caption2)
            }
            .foregroundStyle(color).frame(maxWidth: .infinity, minHeight: 76)
            .background(color.opacity(0.10)).clipShape(RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }
}

private struct NationalNetworkMap: View {
    let cities: [NationalCity]
    let operations: [RegionalOperation]
    @Binding var selection: String

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                LinearGradient(colors: [Color(red: 0.76, green: 0.88, blue: 0.94), Color(red: 0.91, green: 0.93, blue: 0.82)], startPoint: .top, endPoint: .bottom)
                Canvas { context, _ in
                    guard let home = cities.first(where: { $0.id == "suihama" }) else { return }
                    let start = CGPoint(x: home.mapX * size.width, y: home.mapY * size.height)
                    for city in cities where city.id != home.id {
                        let end = CGPoint(x: city.mapX * size.width, y: city.mapY * size.height)
                        var route = Path(); route.move(to: start); route.addLine(to: end)
                        let active = operations.contains(where: { $0.cityID == city.id })
                        context.stroke(route, with: .color(active ? GameTheme.teal.opacity(0.72) : Color.white.opacity(0.60)), style: StrokeStyle(lineWidth: active ? 3 : 1.5, dash: active ? [] : [5, 5]))
                    }
                }
                ForEach(cities) { city in
                    let active = city.id == "suihama" || operations.contains(where: { $0.cityID == city.id })
                    Button { selection = city.id } label: {
                        VStack(spacing: 4) {
                            ZStack {
                                Circle().fill(active ? GameTheme.teal : Color.gray.opacity(0.72)).frame(width: selection == city.id ? 48 : 40, height: selection == city.id ? 48 : 40)
                                Circle().stroke(.white, lineWidth: 3).frame(width: selection == city.id ? 48 : 40, height: selection == city.id ? 48 : 40)
                                Image(systemName: city.id == "suihama" ? "star.fill" : (active ? "building.2.fill" : "mappin"))
                                    .foregroundStyle(.white)
                            }
                            Text(city.name).font(.caption2.bold()).foregroundStyle(GameTheme.navy)
                                .padding(.horizontal, 6).padding(.vertical, 3).background(.white.opacity(0.88)).clipShape(Capsule())
                        }
                    }
                    .buttonStyle(.plain)
                    .position(x: city.mapX * size.width, y: city.mapY * size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).stroke(.white.opacity(0.9), lineWidth: 2))
        }
        .frame(height: 345)
        .shadow(color: GameTheme.navy.opacity(0.16), radius: 10, y: 5)
    }
}
