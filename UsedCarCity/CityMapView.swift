import SwiftUI

extension View {
    /// 地図の上に置いた操作部品の実際の場所を伝え、地図の札がその下に隠れないようにする。
    func reservesMapLabelSpace(_ name: String, in frames: Binding<[String: CGRect]>) -> some View {
        onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named("city-map"))
        } action: { frame in
            frames.wrappedValue[name] = frame
        }
        .onDisappear { frames.wrappedValue[name] = nil }
    }
}

struct CityMapView: View {
    @State private var controlFrames: [String: CGRect] = [:]
    @EnvironmentObject private var game: GameEngine
    @Environment(\.scenePhase) private var scenePhase
    @Binding var isExpanded: Bool
    var settingsPresented = false
    @State private var layer: MapLayer = CommandLine.arguments.contains("-demo-competition") ? .competition : (CommandLine.arguments.contains("-demo-vehicle-demand") ? .vehicleDemand : .normal)
    @State private var advertisingPreview: AdvertisingPreview?
    /// 創業前の、色分けの案内で見ている順番。
    @State private var tourStep: Int?
    @State private var demandCategory: VehicleCategory = .kei
    @State private var selectedPlot: LandPlot?
    @State private var showAuction = false
    @State private var focusRequest: MapFocusRequest?
    @State private var showSearch = false
    @State private var showNationalMap = false
    @State private var showCompanyDashboard = false
    @State private var showMarketNewspaper = false
    @State private var didOpenDemoAuction = false
    @State private var showProposals = false
    /// 店と区画のシートの高さ。はじめは地図を上に残し、仕事の画面に入ると全体に広げる。
    @State private var plotDetent = CityMapView.mapDetent
    @State private var showGoals = false
    @State private var showGrowthStrategy = false
    @State private var showGuideProfitLoss = false
    @State private var showMarketSurvey = false
    @State private var confirmOpening = false

    private static let mapDetent = PresentationDetent.fraction(0.6)

    private var suspendMap: Bool {
        scenePhase != .active || (selectedPlot != nil && plotDetent == .large) || showAuction || showProposals || showGoals || showGrowthStrategy ||
        showSearch || showNationalMap || showCompanyDashboard || showMarketNewspaper ||
        showGuideProfitLoss || showMarketSurvey || settingsPresented || game.weeklyPresentationStage != nil || game.gameOver
    }

    /// 色分けを調べている間は、下のメニューをしまって地図を広く見せる。
    private var isStudyingMap: Bool { studyFocus != nil }

    private var studyFocus: MapStudyFocus? {
        if tourStep != nil { return .city }
        guard layer == .advertising else { return nil }
        return game.stores.first { $0.id == advertisingPreview?.storeID }.map { MapStudyFocus.plot($0.plotID) } ?? .city
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ZStack {
                    GridCityMapSurface(
                        suspended: suspendMap,
                        layer: $layer,
                        demandCategory: $demandCategory,
                        advertisingPreview: advertisingPreview,
                        studyFocus: studyFocus,
                        selectedPlot: $selectedPlot,
                        showAuction: $showAuction,
                        focusRequest: focusRequest,
                        controlFrames: $controlFrames,
                        isExpanded: isExpanded,
                        toggleExpanded: { isExpanded.toggle() },
                        openJob: openJob,
                        openSearch: { showSearch = true }
                    )
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    VStack(spacing: 0) {
                        HStack(alignment: .top, spacing: 8) {
                            GuideToggleButton()
                            MapCityPlaque()
                            Spacer(minLength: 0)
                        }
                        // 右上は、地図側の「地図の見方」ボタンの場所。
                        .padding(.leading, 10)
                        .padding(.trailing, 56)
                        .padding(.top, 8)
                        .reservesMapLabelSpace("status", in: $controlFrames)
                        Spacer()
                        // レイヤーの説明は下端に置き、上部の案内カードに隠れないようにします。
                        if let step = tourStep {
                            MapTourPanel(step: step, move: showTourStep, finish: finishTour) { endTour() }
                                .padding(10)
                                .reservesMapLabelSpace("study", in: $controlFrames)
                        } else if layer == .advertising, let preview = advertisingPreview {
                            AdvertisingRangePanel(preview: preview, change: { advertisingPreview = $0 }, backToProposal: {
                                layer = .normal
                                showProposals = true
                            }) { withAnimation(.easeInOut(duration: 0.25)) { layer = .normal } }
                                .padding(10)
                                .reservesMapLabelSpace("study", in: $controlFrames)
                        } else {
                            HStack(alignment: .bottom, spacing: 8) {
                                if layer != .normal {
                                    MapLayerBanner(layer: layer, demandCategory: demandCategory) {
                                        withAnimation(.easeInOut(duration: 0.25)) { layer = .normal }
                                    }
                                    .padding(.bottom, 3)
                                    .reservesMapLabelSpace("layer", in: $controlFrames)
                                } else {
                                    Spacer()
                                }
                                AdvanceWeekButton().reservesMapLabelSpace("advance", in: $controlFrames)
                            }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 10)
                        }
                        if !isExpanded, !isStudyingMap {
                            MapDock(
                                openStore: { store in
                                    guard let plot = game.plot(id: store.plotID) else { return }
                                    focusRequest = MapFocusRequest(plotID: plot.id)
                                    selectedPlot = plot
                                },
                                openAuction: { showAuction = true },
                                openCompany: { showCompanyDashboard = true },
                                openNewspaper: { showMarketNewspaper = true },
                                openNational: { showNationalMap = true }
                            )
                            .reservesMapLabelSpace("dock", in: $controlFrames)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    // 区画・店舗シートには同じ案内がシート内に出るため、重ねて表示しません。
                    if selectedPlot == nil, !isStudyingMap {
                        GuideFloatingPanel(bounds: proxy.size, perform: handleGuideAction)
                    }
                }
                .coordinateSpace(name: "city-map")
            }
            .background(Color(red: 0.24, green: 0.62, blue: 0.80))
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selectedPlot, onDismiss: { plotDetent = Self.mapDetent }) { plot in
                PlotDetailView(plotID: plot.id) { isWorking in
                    plotDetent = isWorking ? .large : Self.mapDetent
                }
                .presentationDetents([Self.mapDetent, .large], selection: $plotDetent)
                .presentationContentInteraction(.scrolls)
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showAuction) {
                AuctionSheet()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showProposals) {
                NavigationStack {
                    ProposalsPage()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { showProposals = false }.foregroundStyle(.white) }
                        }
                }
            }
            .sheet(isPresented: $showSearch) {
                MapSearchView { kind in
                    focusRequest = MapFocusRequest(district: kind); showSearch = false
                }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showGoals) {
                GoalsView()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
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
                GuideProfitLossLessonView(month: game.monthlyReports.first)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showMarketSurvey) {
                if let store = game.stores.first {
                    MarketSurveyView(storeID: store.id)
                        .presentationDetents([.large])
                        .presentationDragIndicator(.visible)
                }
            }
            .confirmationDialog("開店まであと\(game.openingWeeksRemaining)週間です", isPresented: $confirmOpening, titleVisibility: .visible) {
                Button("開店まで進める（\(game.openingWeeksRemaining)週間）") { game.advanceToOpening() }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text(game.openingReadinessMessage)
            }
            .sheet(isPresented: $showGrowthStrategy) {
                NavigationStack {
                    GrowthStrategyView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { showGrowthStrategy = false }.foregroundStyle(.white) }
                        }
                }
            }
            // 新しい回が始まったら、畳んでいたカードを開いて知らせます。
            .onChange(of: game.guide.currentLessonID) { _, lesson in
                if lesson != nil { UserDefaults.standard.set(false, forKey: GuideDisplayDefaults.minimizedKey) }
            }
            .onChange(of: game.mapReturnRequest) { _, _ in
                selectedPlot = nil
                showAuction = false
                showGrowthStrategy = false
                showCompanyDashboard = false
            }
            .onChange(of: layer) { _, new in
                if new != .advertising {
                    advertisingPreview = nil
                } else if advertisingPreview == nil, let store = game.stores.first {
                    advertisingPreview = AdvertisingPreview(storeID: store.id, amount: store.advertising)
                }
                // 案内の途中で別の色分けを選んだら、自分で見たいということなので案内を閉じる。
                if let tourStep, MapTour.steps[tourStep].layer != new { self.tourStep = nil }
            }
            .onChange(of: game.advertisingMapRequest) { _, request in
                guard let request else { return }
                game.advertisingMapRequest = nil
                showAdvertising(request)
            }
            .onAppear(perform: openDemoAuctionIfNeeded)
        }
    }

    /// 地図の札から、その仕事の画面を直接開く。
    private func openJob(_ job: MapJob) {
        switch job.kind {
        case .proposals: showProposals = true
        case .idleStaff: openStore(job.plotID, panel: .team)
        case .visitors: openStore(job.plotID, panel: .sales)
        case .sellers: openStore(job.plotID, panel: .purchases)
        case .orders: openStore(job.plotID, panel: .inventory)
        case .combined: openStore(job.plotID, panel: nil)
        }
    }

    private func openStore(_ plotID: Int, panel: GuideStorePanel?) {
        guard let plot = game.plot(id: plotID) else { return }
        if let panel {
            game.requestGuideStorePanel(panel)
            plotDetent = .large
        }
        selectedPlot = plot
    }

    private func showAdvertising(_ preview: AdvertisingPreview) {
        selectedPlot = nil
        showProposals = false
        showCompanyDashboard = false
        advertisingPreview = preview
        layer = .advertising
    }

    private func showTourStep(_ step: Int) {
        guard MapTour.steps.indices.contains(step) else { return }
        tourStep = step
        withAnimation(.easeInOut(duration: 0.25)) { layer = MapTour.steps[step].layer }
    }

    private func endTour() {
        tourStep = nil
        withAnimation(.easeInOut(duration: 0.25)) { layer = .normal }
    }

    private func finishTour() {
        endTour()
        game.recordGuide(.readMap)
    }

    /// ガイドカードの誘導ボタンから、該当画面へ移動します。
    private func handleGuideAction(_ action: GuideAction) {
        switch action {
        case .openGoals:
            showGoals = true
        case .startMapTour:
            showTourStep(0)
        case .focusRecommendedPlot:
            guard let plot = game.recommendedFoundingPlot else { return }
            focusRequest = MapFocusRequest(plotID: plot.id)
            // 候補は画面中央に来るので、案内カードは畳んで地図を見せます。
            UserDefaults.standard.set(true, forKey: GuideDisplayDefaults.minimizedKey)
        case .openMarketSurvey:
            showMarketSurvey = true
        case .advanceToOpening:
            confirmOpening = true
        case .openStore(let panel):
            let aged = game.currentGuideLesson?.id == .agedStock ? game.stores.first { game.hasAgedStock($0) } : nil
            guard let store = aged ?? game.stores.first, let plot = game.plot(id: store.plotID) else { return }
            game.requestGuideStorePanel(panel)
            if panel != .store { plotDetent = .large }
            focusRequest = MapFocusRequest(plotID: plot.id)
            selectedPlot = plot
        case .openWeeklyReport:
            guard game.lastReport != nil else { return }
            game.presentLatestWeeklyReport()
        case .openProfitLossLesson:
            showGuideProfitLoss = true
        case .openGrowthStrategy:
            showGrowthStrategy = true
        }
    }

    private func openDemoAuctionIfNeeded() {
#if DEBUG
        if CommandLine.arguments.contains("-demo-map-tour"), tourStep == nil { showTourStep(0) }
        if CommandLine.arguments.contains("-demo-advertising-map"), advertisingPreview == nil, let store = game.stores.first {
            showAdvertising(AdvertisingPreview(storeID: store.id, amount: 120))
        }
#endif
        guard !didOpenDemoAuction, CommandLine.arguments.contains("-demo-auction") else { return }
        showAuction = true
        didOpenDemoAuction = true
    }
}

/// 地図の左上の札。今週、社長があとどれだけ動けるかを示す。週を進める前に見る数字。
private struct MapCityPlaque: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        HStack(spacing: 7) {
            if game.stores.isEmpty {
                Text("翠浜市")
            } else {
                Image(systemName: "clock.fill").foregroundStyle(GameTheme.gold)
                Text("残り工数 \(game.ownerRemainingWorkEffort)/\(game.ownerWeeklyWorkCapacity)")
            }
        }
        .font(.system(size: 13, weight: .heavy, design: .rounded).monospacedDigit())
        .foregroundStyle(.white)
        .lineLimit(1)
        .shadow(color: .black.opacity(0.35), radius: 0, y: 1)
        .padding(.horizontal, 12)
        .frame(height: 38)
        .gameHUDPlate(cornerRadius: 11)
        .padding(.bottom, 3)
        .accessibilityElement(children: .combine)
    }
}

/// 分析レイヤーを表示している間だけ出る説明帯。
private struct MapLayerBanner: View {
    let layer: MapLayer
    let demandCategory: VehicleCategory
    let close: () -> Void

    private var detail: String {
        switch layer {
        case .vehicleDemand: "\(demandCategory.name)を探す人が多い地区ほど赤くなります"
        case .growth: "人口が増えている地区ほど赤くなります"
        case .profit: "標準店を出した時の、売上と費用のつり合いです。赤いほど良い所です"
        default: MapTour.steps.first { $0.layer == layer }?.text ?? ""
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: layer.icon)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(GameTheme.gold)
            VStack(alignment: .leading, spacing: 1) {
                Text(layer.name)
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                // 色の意味を示す凡例
                HeatLegend()
                .foregroundStyle(.white)
            }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.black.opacity(0.3))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("通常表示に戻す")
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .gameHUDPlate(cornerRadius: 11)
        .padding(.bottom, 3)
    }
}

/// 地図の色と同じ色の凡例。
private struct HeatLegend: View {
    var low = "低"
    var high = "高"

    var body: some View {
        HStack(spacing: 4) {
            Text(low)
            LinearGradient(colors: MapHeat.legend, startPoint: .leading, endPoint: .trailing)
                .frame(height: 8)
                .clipShape(Capsule())
            Text(high)
        }
        .font(.system(size: 9, weight: .heavy, design: .rounded))
    }
}

/// 創業前に見てもらう色分けと、その読み方。
enum MapTour {
    struct Step {
        let layer: MapLayer
        let text: String
    }

    static let steps = [
        Step(layer: .population, text: "赤い地区ほど、住んでいる人が多い所です。お客様の元になる数です。"),
        Step(layer: .demand, text: "人口に人の流れを掛けた、週に車を探す人の数です。赤い地区ほど、来店を見込める人が多くいます。"),
        Step(layer: .traffic, text: "前の道を通る車の多さです。同じ地区の中でも、区画で違います。赤いほど、店に寄ってもらいやすくなります。"),
        Step(layer: .visibility, text: "通りからの見えやすさです。赤い区画ほど、広告の届かない地区の人にも見つけてもらえます。"),
        Step(layer: .competition, text: "車を探す人の数に対して、競合の店が多い地区ほど赤くなります。黒い区画が競合の店です。"),
        Step(layer: .price, text: "赤いほど、土地の値段と賃料が高い所です。賃料は、売れない月も出ていきます。")
    ]
}

/// 調べものの間だけ、地図の下に出す枠。
private struct MapStudyFrame<Content: View>: View {
    let icon: String
    let title: String
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(GameTheme.orange)
                Text(title).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark").font(.caption.weight(.black))
                        .frame(width: 30, height: 30)
                        .background(GameTheme.sand, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("通常表示に戻す")
            }
            .font(.headline.weight(.heavy))
            content()
        }
        .foregroundStyle(GameTheme.ink)
        .gameCard(padding: 12)
    }
}

/// 創業地を決める前に、色分けを1つずつ見る案内。
private struct MapTourPanel: View {
    @EnvironmentObject private var game: GameEngine
    let step: Int
    let move: (Int) -> Void
    let finish: () -> Void
    let close: () -> Void

    var body: some View {
        let item = MapTour.steps[step]
        let isLast = step == MapTour.steps.count - 1
        MapStudyFrame(icon: item.layer.icon, title: "\(item.layer.name)　\(step + 1)/\(MapTour.steps.count)", close: close) {
            Text(item.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            HeatLegend()
            if !cells(item.layer).isEmpty { SpecGrid(cells(item.layer)) }
            if isLast {
                Text("何を重く見るかは、社長しだいです。右上のボタンで、いつでも見直せます。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button { move(step - 1) } label: {
                    Text("前へ").frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.gameSecondary).tint(GameTheme.navy).disabled(step == 0)
                Button { if isLast { finish() } else { move(step + 1) } } label: {
                    Text(isLast ? "空き地を選ぶ" : "次へ").frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.gamePrimary).tint(GameTheme.orange)
            }
            .font(.subheadline.bold())
        }
    }

    /// 地区で決まる数字は、色だけでなく値も並べる。
    private func cells(_ layer: MapLayer) -> [SpecCell] {
        DistrictKind.allCases.compactMap { kind -> SpecCell? in
            guard let district = game.districts.first(where: { $0.kind == kind }) else { return nil }
            switch layer {
            case .population: return SpecCell(kind.shortName, String(format: "%.1f万人", Double(district.population) / 10_000))
            case .demand: return SpecCell(kind.shortName, "週\(Int(game.typicalWeeklyBuyers(in: kind).rounded()))人")
            case .competition: return SpecCell(kind.shortName, "\(game.competitorCount(in: kind))店／週\(Int(game.typicalWeeklyBuyers(in: kind).rounded()))人")
            default: return nil
            }
        }
    }
}

/// 広告の金額を動かし、範囲と来店の見込みを見比べる。来店の数は、毎週の来客と同じ計算で出す。
private struct AdvertisingRangePanel: View {
    @EnvironmentObject private var game: GameEngine
    let preview: AdvertisingPreview
    let change: (AdvertisingPreview) -> Void
    let backToProposal: () -> Void
    let close: () -> Void

    var body: some View {
        if let store = game.stores.first(where: { $0.id == preview.storeID }) {
            MapStudyFrame(icon: MapLayer.advertising.icon, title: "広告の範囲", close: close) {
                if game.stores.count > 1, !preview.fromProposal {
                    Picker("店", selection: Binding(get: { store.id }, set: { id in
                        if let other = game.stores.first(where: { $0.id == id }) {
                            change(AdvertisingPreview(storeID: id, amount: other.advertising))
                        }
                    })) {
                        ForEach(game.stores) { Text($0.name).tag($0.id) }
                    }
                }
                Stepper(value: Binding(get: { preview.amount }, set: {
                    change(AdvertisingPreview(storeID: preview.storeID, amount: $0, fromProposal: preview.fromProposal))
                }), in: 0...500, step: 20) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("月\(preview.amount.currency)").font(.title3.weight(.heavy).monospacedDigit())
                        Text("今は\(store.advertising.currency)").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                }
                HeatLegend(low: "弱く届く", high: "強く届く")
                if store.isOperational {
                    // 社員の提案と同じ前提にそろえ、数字を見比べられるようにする。
                    let ready = ManagementScenario(finishesWorkshop: true).applied(to: store)
                    let now = game.visitSources(for: ready)
                    let planned = game.visitSources(for: ready, advertising: preview.amount)
                    SpecTable(headers: ["週の来店の見込み", "今", "月\(preview.amount.currency)"], rows: [
                        ["店のある地区", people(now.local), people(planned.local)],
                        ["他地区、広告で", people(now.advertising), people(planned.advertising)],
                        ["他地区、視認性で", people(now.visibility), people(planned.visibility)],
                        ["他地区、在庫の多さで", people(now.stock), people(planned.stock)],
                        ["合計", people(now.total), people(planned.total)]
                    ])
                    if preview.amount != store.advertising {
                        Text("費用は月\(reportChange(preview.amount - store.advertising))、来店は週\(String(format: "%+.1f", planned.total - now.total))人の見込みです。")
                            .font(.caption.bold()).fixedSize(horizontal: false, vertical: true)
                    }
                    if store.inventory.contains(where: \.isInWorkshop) {
                        Text("整備中の車も、店頭に並んだとした見込みです。").font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Text("来店の見込みは、店が開くと出ます。").font(.caption).foregroundStyle(.secondary)
                }
                if preview.fromProposal {
                    Button(action: backToProposal) {
                        Text("提案に戻る").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.gamePrimary).tint(GameTheme.navy)
                } else if preview.amount != store.advertising {
                    Button { apply(to: store.id) } label: {
                        Text("広告費を月\(preview.amount.currency)にする").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.gamePrimary).tint(GameTheme.orange)
                }
            }
        }
    }

    private func people(_ value: Double) -> String { String(format: "%.1f人", value) }

    private func apply(to storeID: UUID) {
        guard var changed = game.stores.first(where: { $0.id == storeID }) else { return }
        changed.advertising = preview.amount
        game.updateStore(changed)
        game.recordGuide(.advertising)
    }
}

/// 画面下端のメインメニュー。街づくりゲームのドックにあたります。
private struct MapDock: View {
    @EnvironmentObject private var game: GameEngine
    let openStore: (Store) -> Void
    let openAuction: () -> Void
    let openCompany: () -> Void
    let openNewspaper: () -> Void
    let openNational: () -> Void

    private static let tileSize: CGFloat = 52

    var body: some View {
        HStack(spacing: 0) {
            slot {
                if game.stores.count == 1, let store = game.stores.first {
                    Button { openStore(store) } label: { storeTile }
                        .buttonStyle(.gamePress)
                } else {
                    Menu {
                        ForEach(game.stores) { store in
                            Button { openStore(store) } label: {
                                let buyers = game.buyerLeads(for: store.id).count
                                let sellers = game.purchaseCases.filter { $0.storeID == store.id }.count
                                Label {
                                    Text(store.name)
                                    if !store.isOperational {
                                        Text(store.closedStatus)
                                    } else {
                                        Text("販売 \(buyers)組・買取 \(sellers)件・在庫 \(store.inventoryCount)台")
                                    }
                                } icon: {
                                    Image(systemName: store.isOperational ? "storefront.fill" : store.idleReason == .suspended ? "moon.zzz.fill" : "hammer.fill")
                                }
                            }
                        }
                    } label: { storeTile }
                    .disabled(game.stores.isEmpty)
                    .saturation(game.stores.isEmpty ? 0.1 : 1)
                }
            }
            slot {
                Button(action: openAuction) {
                    tile("仕入れ", "car.2.fill", Color(red: 0.48, green: 0.36, blue: 0.86))
                }
                .buttonStyle(.gamePress)
                .accessibilityLabel("仕入れ")
            }
            slot {
                Button(action: openCompany) {
                    let proposals = game.openProposals.count
                    tile("経営", "chart.bar.xaxis", GameTheme.orange, badge: proposals > 0 ? "提案\(proposals)" : nil)
                }
                .buttonStyle(.gamePress)
                .accessibilityValue(game.openProposals.isEmpty ? "" : "届いている提案 \(game.openProposals.count)件")
            }
            slot {
                Button(action: openNewspaper) {
                    let breaking = game.newspaperIssues.first?.isBreaking == true
                    tile(breaking ? "号外" : "新聞", "newspaper.fill", breaking ? GameTheme.danger : Color(red: 0.55, green: 0.39, blue: 0.24))
                }
                .buttonStyle(.gamePress)
            }
            if game.canExpandNationally {
                slot {
                    Button(action: openNational) {
                        tile("全国", "globe.asia.australia.fill", Color(red: 0.26, green: 0.66, blue: 0.30))
                    }
                    .buttonStyle(.gamePress)
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 9)
        .padding(.bottom, 4)
        .background(
            GameTheme.hudGradient
                .overlay(alignment: .top) {
                    VStack(spacing: 0) {
                        Rectangle().fill(GameTheme.hudEdge).frame(height: 2)
                        Rectangle().fill(GameTheme.gold).frame(height: 2)
                    }
                }
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var storeTile: some View {
        tile("店舗", "storefront.fill", GameTheme.teal)
    }

    private func tile(_ title: String, _ icon: String, _ tint: Color, badge: String? = nil) -> some View {
        GameIconTile(title: title, icon: icon, tint: tint, size: Self.tileSize, badge: badge)
    }

    private func slot<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().frame(maxWidth: .infinity)
    }
}

private struct MapSearchView: View {
    @Environment(\.dismiss) private var dismiss
    let focusDistrict: (DistrictKind) -> Void
    var body: some View {
        NavigationStack {
            List {
                ForEach(DistrictKind.allCases) { kind in
                    Button { focusDistrict(kind) } label: { Label(kind.name, systemImage: kind.symbol).foregroundStyle(GameTheme.ink) }
                }
            }.navigationTitle("地区を探す").toolbar { ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() }.foregroundStyle(.white) } }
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
                ToolbarItem(placement: .topBarTrailing) { Button("翠浜市へ戻る") { dismiss() }.foregroundStyle(.white) }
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
                    PolicySlider(value: Double(operation.advertisingBudget), range: 0...600, step: 20, tint: GameTheme.orange,
                                 commit: { game.updateRegionalAdvertising(cityID: city.id, budget: Int($0)) }) { budget in
                        Text("地域広告 \(Int(budget).currency)/月").font(.caption.bold())
                    }
                    .id(city.id)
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
                .buttonStyle(.gamePrimary).tint(GameTheme.teal)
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
                .buttonStyle(.gameSecondary).tint(GameTheme.orange)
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
