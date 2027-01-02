import SceneKit
import SwiftUI
import UIKit

/// 地図の上に札で出す、今週できる仕事。片づくと札も消える。
struct MapJob: Hashable {
    enum Kind: Int {
        case proposals, idleStaff, visitors, sellers, orders
        /// 何店もある会社で引いて見た時に、店ごとに1つへまとめた札。
        case combined
    }

    let kind: Kind
    let storeID: UUID
    let plotID: Int
    let count: Int

    fileprivate var key: String { "\(storeID.uuidString)-\(kind.rawValue)" }
    fileprivate var text: String {
        switch kind {
        case .proposals: "提案 \(count)件"
        case .idleStaff: "担当なし \(count)人"
        case .visitors: "来店 \(count)組"
        case .sellers: "買取 \(count)件"
        case .orders: "持ち込み \(count)件"
        case .combined: "用件 \(count)件"
        }
    }
    fileprivate var icon: String {
        switch kind {
        case .proposals: "lightbulb.fill"
        case .idleStaff: "person.fill.questionmark"
        case .visitors: "person.2.fill"
        case .sellers: "car.fill"
        case .orders: "wrench.fill"
        case .combined: "tray.full.fill"
        }
    }
    fileprivate var color: UIColor {
        kind == .proposals
            ? UIColor(red: 0.84, green: 0.20, blue: 0.27, alpha: 1)
            : UIColor(red: 0.13, green: 0.42, blue: 0.80, alpha: 1)
    }
}

extension GameEngine {
    /// 社員に任せた仕事と、工数や在庫がなくて今週はもうできない仕事は入れない。
    var mapJobs: [MapJob] {
        stores.flatMap { store -> [MapJob] in
            var jobs: [MapJob] = []
            func add(_ kind: MapJob.Kind, _ count: Int) {
                if count > 0 { jobs.append(MapJob(kind: kind, storeID: store.id, plotID: store.plotID, count: count)) }
            }
            add(.proposals, openProposals.filter { $0.storeID == store.id }.count)
            if store.isOperational {
                add(.idleStaff, idleStaff(at: store).count)
                if store.salesControlMode == .owner, canSellManually(storeID: store.id) {
                    add(.visitors, buyerLeads(for: store.id).count)
                }
                if store.procurementControlMode == .owner {
                    add(.sellers, purchaseCases.filter { $0.storeID == store.id && canNegotiatePurchaseCase($0.id) }.count)
                }
                add(.orders, customizationOrders(for: store.id).filter { $0.status == .pending }.count)
            }
            return jobs
        }
    }
}

struct GridCityMapSurface: View {
    @EnvironmentObject private var game: GameEngine
    let suspended: Bool
    @Binding var layer: MapLayer
    @Binding var demandCategory: VehicleCategory
    /// 「広告の範囲」で見ている店と金額。
    let advertisingPreview: AdvertisingPreview?
    /// 下に調べものの枠を出す間、その上に映しておく場所。
    let studyFocus: MapStudyFocus?
    @Binding var selectedPlot: LandPlot?
    @Binding var showAuction: Bool
    let focusRequest: MapFocusRequest?
    @Binding var controlFrames: [String: CGRect]
    let isExpanded: Bool
    let toggleExpanded: () -> Void
    let openJob: (MapJob) -> Void
    let openSearch: () -> Void

    @State private var zoomStep = GridCameraZoom.demoInitialStep()
    @State private var zoomBeforeStudy: Int?
    @State private var cameraCommand = GridCameraCommand.none
    @State private var showsGrid = CommandLine.arguments.contains("-debug-grid")

    private let map = CityMapDefinition.suihama

    var body: some View {
        ZStack {
            GridSceneRepresentable(
                map: map,
                game: game,
                suspended: suspended,
                layer: layer,
                demandCategory: demandCategory,
                advertisingPreview: advertisingPreview,
                studyFocus: studyFocus,
                selectedPlotID: selectedPlot?.id,
                focusPlotID: effectiveFocusPlotID,
                focusRequestID: effectiveFocusRequestID,
                zoomStep: zoomStep,
                cameraCommand: cameraCommand,
                showsGrid: showsGrid,
                controlFrames: Array(controlFrames.values),
                onZoomStepChanged: { zoomStep = $0 },
                onSelectPlot: select,
                onSelectAuction: { showAuction = true },
                onSelectJob: openJob
            )
            .ignoresSafeArea()

            VStack {
                HStack {
                    Spacer()
                    VStack(spacing: 7) {
                        mapMenu
                        if isExpanded {
                            Button {
                                withAnimation(.easeInOut(duration: 0.22)) { toggleExpanded() }
                            } label: {
                                GameIconTile(title: "通常表示に戻す", icon: "arrow.down.right.and.arrow.up.left", size: 38, showsTitle: false)
                            }
                            .buttonStyle(.gamePress)
                        }
                    }
                    .reservesMapLabelSpace("menu", in: $controlFrames)
                }
                Spacer()
            }
            .padding(.top, 8)
            .padding(.horizontal, 10)
        }
        .clipped()
        // 範囲や地区の違いは、引いて見ないと分からない。
        .onChange(of: studyFocus) { old, new in
            if old == nil, new != nil {
                zoomBeforeStudy = zoomStep
                zoomStep = MapStudyFocus.zoomStep
            } else if new == nil, let zoomBeforeStudy {
                zoomStep = zoomBeforeStudy
                self.zoomBeforeStudy = nil
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("斜め上から見下ろす翠浜市の2.5Dシティマップ")
    }

    /// 地図の見方に関わる操作は、右上の1つのボタンにまとめる。
    private var mapMenu: some View {
        Menu {
            Section("色分け") {
                ForEach(MapLayer.allCases.filter { $0 != .advertising || !game.stores.isEmpty }) { item in
                    if item == .vehicleDemand {
                        Menu {
                            ForEach(VehicleCategory.allCases) { category in
                                Button {
                                    demandCategory = category
                                    withAnimation(.easeInOut(duration: 0.25)) { layer = .vehicleDemand }
                                } label: { Label(category.name, systemImage: layer == .vehicleDemand && demandCategory == category ? "checkmark" : category.icon) }
                            }
                        } label: {
                            Label(item.name, systemImage: layer == item ? "checkmark" : item.icon)
                        }
                    } else {
                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) { layer = item }
                        } label: {
                            Label(item.name, systemImage: layer == item ? "checkmark" : item.icon)
                        }
                    }
                }
            }
            Section("移動と表示") {
                Button { openSearch() } label: { Label("地区を探す", systemImage: "magnifyingglass") }
                Button {
                    zoomStep = GridCameraZoom.defaultStep
                    cameraCommand = .reset()
                } label: {
                    Label(game.stores.isEmpty ? "街の中心に戻す" : "自分の店に戻す", systemImage: "scope")
                }
                Button { zoomStep = GridCameraZoom.clamped(zoomStep + 1) } label: {
                    Label("拡大", systemImage: "plus.magnifyingglass")
                }
                Button { zoomStep = GridCameraZoom.clamped(zoomStep - 1) } label: {
                    Label("縮小", systemImage: "minus.magnifyingglass")
                }
                Toggle(isOn: $showsGrid) { Label("区画の線", systemImage: "square.grid.3x3") }
                if !isExpanded {
                    Button { withAnimation(.easeInOut(duration: 0.22)) { toggleExpanded() } } label: {
                        Label("地図だけを表示", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                }
            }
        } label: {
            GameIconTile(
                title: "地図の見方",
                icon: "square.3.layers.3d.top.filled",
                tint: layer == .normal ? GameTheme.hudTop : GameTheme.orange,
                size: 38,
                showsTitle: false
            )
        }
    }

    private var focusPlotID: Int? {
        guard let target = focusRequest?.target else { return nil }
        switch target {
        case .plot(let plotID):
            return map.parcel(legacyPlotID: plotID) == nil ? nil : plotID
        case .district(let district):
            guard let districtCenter = map.worldCenter(of: district) else { return nil }
            return map.parcels
                .filter { $0.district == district && $0.legacyPlotID != nil }
                .min { lhs, rhs in
                    let lhsCenter = map.metrics.worldBounds(of: lhs.rect, mapSize: map.size).center
                    let rhsCenter = map.metrics.worldBounds(of: rhs.rect, mapSize: map.size).center
                    return squaredDistance(lhsCenter, districtCenter)
                        < squaredDistance(rhsCenter, districtCenter)
                }?
                .legacyPlotID
        }
    }

    private var effectiveFocusPlotID: Int? {
        focusPlotID ?? GridCameraZoom.demoFocusPlotID()
    }

    private var effectiveFocusRequestID: UUID? {
        guard effectiveFocusPlotID != nil else { return nil }
        return focusRequest?.id ?? GridCameraZoom.demoFocusRequestID
    }

    private func squaredDistance(_ lhs: GridWorldPoint, _ rhs: GridWorldPoint) -> Float {
        let dx = lhs.x - rhs.x
        let dy = lhs.z - rhs.z
        return dx * dx + dy * dy
    }

    private func select(plotID: Int) {
        guard let plot = game.plot(id: plotID) else { return }
        if case .available = plot.occupant, game.stores.isEmpty {
            game.selectFoundingPlot(plot.id)
        }
        selectedPlot = plot
    }
}

extension GridCameraZoom {
    static let demoFocusRequestID = UUID()

    static func demoInitialStep(arguments: [String] = CommandLine.arguments) -> Int {
        if let argument = arguments.first(where: { $0.hasPrefix("-demo-map-zoom-step=") }),
           let value = Int(argument.split(separator: "=").last ?? "") {
            return clamped(value)
        }
        return arguments.contains("-demo-map-zoom") ? clamped(defaultStep + 2) : defaultStep
    }

    static func demoFocusPlotID(arguments: [String] = CommandLine.arguments) -> Int? {
        guard let argument = arguments.first(where: { $0.hasPrefix("-demo-map-focus-plot=") }) else {
            return nil
        }
        return Int(argument.split(separator: "=").last ?? "")
    }
}

private struct GridCameraCommand: Equatable {
    enum Action: Equatable { case none, reset }

    let id: UUID
    let action: Action

    static let none = GridCameraCommand(id: UUID(), action: .none)
    static func reset() -> GridCameraCommand { .init(id: UUID(), action: .reset) }
}

/// 起動直後は、SwiftUI の更新より後に大きさが決まる。決まった時に札を並べ直す。
private final class GridMapSceneView: SCNView {
    var onLayout: ((CGSize) -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?(bounds.size)
    }
}

private struct GridSceneRepresentable: UIViewRepresentable {
    let map: GridCityMap
    let game: GameEngine
    let suspended: Bool
    let layer: MapLayer
    let demandCategory: VehicleCategory
    let advertisingPreview: AdvertisingPreview?
    let studyFocus: MapStudyFocus?
    let selectedPlotID: Int?
    let focusPlotID: Int?
    let focusRequestID: UUID?
    let zoomStep: Int
    let cameraCommand: GridCameraCommand
    let showsGrid: Bool
    let controlFrames: [CGRect]
    let onZoomStepChanged: (Int) -> Void
    let onSelectPlot: (Int) -> Void
    let onSelectAuction: () -> Void
    let onSelectJob: (MapJob) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onZoomStepChanged: onZoomStepChanged,
            onSelectPlot: onSelectPlot,
            onSelectAuction: onSelectAuction,
            onSelectJob: onSelectJob
        )
    }

    func makeUIView(context: Context) -> SCNView {
        let sceneView = GridMapSceneView(frame: .zero, options: nil)
        let controller = GridCitySceneController(map: map, sceneView: sceneView)
        sceneView.onLayout = { [weak controller] size in controller?.updateLayout(viewSize: size) }
        context.coordinator.controller = controller
        context.coordinator.installGestures(on: sceneView)
        controller.updateRuntime(
            game: game,
            layer: layer,
            demandCategory: demandCategory,
            advertisingPreview: advertisingPreview,
            selectedPlotID: selectedPlotID,
            controlFrames: controlFrames
        )
        if let demoFocusPlotID = GridCameraZoom.demoFocusPlotID() {
            controller.focus(onLegacyPlotID: demoFocusPlotID, animated: false)
        } else {
            controller.resetCamera(animated: false, keepsZoom: true)
        }
        controller.setGridVisible(showsGrid)
        controller.setSuspended(suspended, selectedPlotID: selectedPlotID)
        return sceneView
    }

    func updateUIView(_ sceneView: SCNView, context: Context) {
        context.coordinator.onZoomStepChanged = onZoomStepChanged
        context.coordinator.onSelectPlot = onSelectPlot
        context.coordinator.onSelectAuction = onSelectAuction
        context.coordinator.onSelectJob = onSelectJob
        guard let controller = context.coordinator.controller else { return }
        controller.setSuspended(suspended, selectedPlotID: selectedPlotID)
        // Coalesce model changes behind a sheet. The first visible update
        // uses the latest game state, pending focus and actual view size.
        guard !suspended else { return }
        controller.updateLayout(viewSize: sceneView.bounds.size)
        controller.setZoomStep(zoomStep, animated: true)
        controller.setGridVisible(showsGrid)
        controller.updateRuntime(
            game: game,
            layer: layer,
            demandCategory: demandCategory,
            advertisingPreview: advertisingPreview,
            selectedPlotID: selectedPlotID,
            controlFrames: controlFrames
        )
        if context.coordinator.lastCameraCommandID != cameraCommand.id {
            context.coordinator.lastCameraCommandID = cameraCommand.id
            if cameraCommand.action == .reset { controller.resetCamera(animated: true) }
        }
        if context.coordinator.lastFocusRequestID != focusRequestID {
            context.coordinator.lastFocusRequestID = focusRequestID
            if let focusPlotID {
                let focusedZoomStep = max(zoomStep, GridCameraZoom.defaultStep + 1)
                controller.focus(onLegacyPlotID: focusPlotID, animated: true)
                if focusedZoomStep != zoomStep {
                    // A pending dock selection can be applied on sheet dismissal.
                    // Publish the zoom after SwiftUI finishes this update.
                    let coordinator = context.coordinator
                    DispatchQueue.main.async { [weak coordinator] in
                        coordinator?.onZoomStepChanged(focusedZoomStep)
                    }
                }
            }
        }
        controller.setStudyFocus(studyFocus)
        controller.revealAboveSheet(plotID: selectedPlotID)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: Coordinator) {
        coordinator.stopCameraUpdates()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var controller: GridCitySceneController?
        var onZoomStepChanged: (Int) -> Void
        var onSelectPlot: (Int) -> Void
        var onSelectAuction: () -> Void
        var onSelectJob: (MapJob) -> Void
        var lastCameraCommandID: UUID?
        var lastFocusRequestID: UUID?
        private var pinchStartFactor: CGFloat = 1
        private var pendingPan: (translation: CGPoint, size: CGSize)?
        private var pendingZoom: CGFloat?
        private var displayLink: CADisplayLink?

        // Gesture recognizers report absolute changes since .began. Only the
        // latest sample of each is needed for the next rendered frame.
        private func requestCameraUpdate(in view: SCNView) {
            guard displayLink == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(renderCameraInput))
            link.preferredFramesPerSecond = view.preferredFramesPerSecond
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        @objc private func renderCameraInput() {
            guard pendingPan != nil || pendingZoom != nil else { return }
            controller?.moveCamera(pan: pendingPan, zoom: pendingZoom)
            pendingPan = nil
            pendingZoom = nil
        }

        func stopCameraUpdates() {
            displayLink?.invalidate()
            displayLink = nil
            renderCameraInput()
        }

        init(
            onZoomStepChanged: @escaping (Int) -> Void,
            onSelectPlot: @escaping (Int) -> Void,
            onSelectAuction: @escaping () -> Void,
            onSelectJob: @escaping (MapJob) -> Void
        ) {
            self.onZoomStepChanged = onZoomStepChanged
            self.onSelectPlot = onSelectPlot
            self.onSelectAuction = onSelectAuction
            self.onSelectJob = onSelectJob
        }

        func installGestures(on view: SCNView) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            pan.minimumNumberOfTouches = 1
            pan.maximumNumberOfTouches = 1
            tap.delegate = self
            pan.delegate = self
            pinch.delegate = self
            tap.require(toFail: pan)
            view.addGestureRecognizer(tap)
            view.addGestureRecognizer(pan)
            view.addGestureRecognizer(pinch)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        /// マップの上に重なっているガイドカードの内側では、マップ操作を受け付けません。
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            !GuideOverlayHitArea.contains(touch.location(in: nil))
        }

        @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended,
                  let view = gesture.view as? SCNView,
                  let selection = controller?.selection(at: gesture.location(in: view)) else { return }
            switch selection {
            case .plot(let plotID): onSelectPlot(plotID)
            case .auction: onSelectAuction()
            case .job(let job): onSelectJob(job)
            }
        }

        @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view as? SCNView else { return }
            switch gesture.state {
            case .began:
                renderCameraInput()
                controller?.beginPan()
            case .changed:
                pendingPan = (gesture.translation(in: view), view.bounds.size)
                requestCameraUpdate(in: view)
            case .ended, .cancelled, .failed:
                if gesture.state == .ended {
                    pendingPan = (gesture.translation(in: view), view.bounds.size)
                }
                stopCameraUpdates()
            default:
                break
            }
        }

        @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view as? SCNView else { return }
            switch gesture.state {
            case .began:
                renderCameraInput()
                pinchStartFactor = controller?.zoomFactor ?? 1
            case .changed:
                pendingZoom = pinchStartFactor / gesture.scale
                requestCameraUpdate(in: view)
            case .ended, .cancelled, .failed:
                if gesture.state == .ended { pendingZoom = pinchStartFactor / gesture.scale }
                stopCameraUpdates()
                let step = GridCameraZoom.nearestStep(to: controller?.zoomFactor ?? 1)
                controller?.setZoomStep(step, animated: true)
                onZoomStepChanged(step)
            default:
                break
            }
        }
    }
}

@MainActor
private enum GridSceneSelection {
    case plot(Int)
    case auction
    case job(MapJob)
}

@MainActor
private final class GridCitySceneController {
    private let map: GridCityMap
    private weak var sceneView: SCNView?
    private let scene = SCNScene()
    private let cameraNode = SCNNode()
    private let sunNode = SCNNode()
    private let gridNode = SCNNode()
    private var parcelNodes: [String: SCNNode] = [:]
    private var staticObjectNodes: [String: SCNNode] = [:]
    private var vacantMarkerNodes: [String: SCNNode] = [:]
    private var runtimeStoreNodes: [UUID: SCNNode] = [:] {
        didSet { labelMode = nil }
    }
    private var runtimeStoreSignatures: [UUID: String] = [:]
    private var competitorLabelNodes: [Int: SCNNode] = [:] {
        didSet { labelMode = nil }
    }
    private var interactionPlotIDs: [ObjectIdentifier: Int] = [:]
    private var auctionTargets: Set<ObjectIdentifier> = []
    private var auctionBidCount = 0
    private var jobLabels: [String: (job: MapJob, node: SCNNode)] = [:]
    /// 札を店の名前の上に積む時のずれ。画面の向きの世界座標で持つ。
    private var jobOffsets: [ObjectIdentifier: CGPoint] = [:]
    private var firstStorePlotID: Int?
    private var revealedPlotID: Int?
    private var focusBeforeReveal: SCNVector3?
    private var studyFocus: MapStudyFocus?
    private var zoomBeforeStudy: (step: Int, factor: CGFloat)?
    private static let selectionMask = 1 << 5
    private var visibleLabels: [SCNNode] = []
    private var isSuspended = false
    private lazy var contentBounds = map.cameraContentBounds
    private lazy var parcelsByID = Dictionary(uniqueKeysWithValues: map.parcels.map { ($0.id, $0) })
    private lazy var occupiedCells = Set(map.parcels.flatMap { $0.rect.cells })
    private var auctionMarkerNode: SCNNode?
    private var assetLODNodes: [ObjectIdentifier: (near: SCNNode, props: SCNNode)] = [:]
    private var appliedAssetLODVisibility: CityAssetLODVisibility?

    private var focusPoint = SCNVector3Zero
    private var panStartFocus = SCNVector3Zero
    private var baseOrthographicScale: CGFloat = 1
    private var currentZoomStep = GridCameraZoom.defaultStep
    private var currentZoomFactor = GridCameraZoom.baselineFactor
    private var lastViewSize = CGSize.zero
    private lazy var assetFactory = CityBuildingFactory(cellSize: map.metrics.cellSize)

    var zoomFactor: CGFloat { currentZoomFactor }

    private var cameraScale: CGFloat {
        // Ease in a small framing margin only between the two widest steps.
        let levels = GridCameraZoom.scaleFactors
        let progress = max(0, (currentZoomFactor - levels[1]) / (levels[0] - levels[1]))
        return baseOrthographicScale * currentZoomFactor * (1 + 0.13 * progress)
    }

    init(
        map: GridCityMap,
        sceneView: SCNView
    ) {
        self.map = map
        self.sceneView = sceneView
        configureView(sceneView)
        buildScene()
        // UIViewRepresentable is initially created with a zero-sized SCNView
        // on a cold launch. Seed the camera from the screen until SwiftUI
        // supplies its final bounds; otherwise the first frame is magnified
        // into a featureless patch of ground.
        let initialViewSize = sceneView.bounds.size == .zero
            ? UIScreen.main.bounds.size
            : sceneView.bounds.size
        updateLayout(viewSize: initialViewSize)
        applyCamera(animated: false)
    }

    func updateLayout(viewSize: CGSize) {
        guard viewSize.width > 0, viewSize.height > 0, viewSize != lastViewSize else { return }
        lastViewSize = viewSize
        let projectedWidth = CGFloat(contentBounds.width + contentBounds.depth) / sqrt(2)
        let projectedHeight = CGFloat(contentBounds.width + contentBounds.depth) * 0.58 / sqrt(2)
        let aspect = max(0.25, viewSize.width / viewSize.height)
        // Keep the whole city readable while using most of a phone's narrow
        // viewport. The fixed camera may reveal a small margin for panning.
        baseOrthographicScale = max(projectedHeight * 1.08, projectedWidth / aspect * 0.58)
        applyCamera(animated: false)
    }

    func setZoomStep(_ step: Int, animated: Bool) {
        let clamped = GridCameraZoom.clamped(step)
        guard clamped != currentZoomStep || abs(currentZoomFactor - GridCameraZoom.scaleFactors[clamped]) > 0.001 else { return }
        currentZoomStep = clamped
        currentZoomFactor = GridCameraZoom.scaleFactors[clamped]
        updateAssetLODVisibility()
        applyCamera(animated: animated)
    }

    /// 店があれば自分の店、なければ街の中心を映す。
    func resetCamera(animated: Bool, keepsZoom: Bool = false) {
        let center = firstStorePlotID.flatMap { map.parcel(legacyPlotID: $0) }
            .map { map.metrics.worldBounds(of: $0.rect, mapSize: map.size).center } ?? contentBounds.center
        focusPoint = SCNVector3(center.x, 0, center.z)
        if !keepsZoom {
            currentZoomStep = GridCameraZoom.defaultStep
            currentZoomFactor = GridCameraZoom.baselineFactor
        }
        updateAssetLODVisibility()
        applyCamera(animated: animated)
    }

    func focus(onLegacyPlotID plotID: Int, animated: Bool) {
        guard let parcel = map.parcel(legacyPlotID: plotID) else { return }
        let center = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size).center
        focusPoint = SCNVector3(center.x, 0, center.z)
        let focusStep = GridCameraZoom.defaultStep + 1
        if currentZoomStep < focusStep {
            currentZoomStep = focusStep
            currentZoomFactor = GridCameraZoom.scaleFactors[focusStep]
        }
        updateAssetLODVisibility()
        applyCamera(animated: animated)
    }

    /// 店や区画のシートは画面の下6割を覆う。選んだ区画を上に残る地図へ寄せ、閉じたら元の位置に戻す。
    func revealAboveSheet(plotID: Int?) {
        guard plotID != revealedPlotID else { return }
        revealedPlotID = plotID
        if let plotID, let parcel = map.parcel(legacyPlotID: plotID) {
            if focusBeforeReveal == nil { focusBeforeReveal = focusPoint }
            let center = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size).center
            // layoutMapLabels の投影の逆算。画面の上へ、半分の高さの0.55だけ動かす。
            let shift = Float(0.55 * cameraScale * sqrt(6.0) / 2)
            focusPoint = SCNVector3(center.x + shift, 0, center.z + shift)
        } else if studyFocus != nil {
            // 調べものの途中で区画を閉じた時は、元の見え方に戻す。
            frameStudyFocus()
        } else if let focus = focusBeforeReveal {
            focusBeforeReveal = nil
            focusPoint = focus
        } else { return }
        applyCamera(animated: true)
    }

    /// 調べものの枠は画面の下の半分近くを覆う。街を引いて映し、見たい所を枠の上に置く。
    func setStudyFocus(_ target: MapStudyFocus?) {
        guard target != studyFocus else { return }
        studyFocus = target
        if target != nil {
            if focusBeforeReveal == nil { focusBeforeReveal = focusPoint }
            if zoomBeforeStudy == nil { zoomBeforeStudy = (currentZoomStep, currentZoomFactor) }
            currentZoomStep = MapStudyFocus.zoomStep
            currentZoomFactor = GridCameraZoom.scaleFactors[MapStudyFocus.zoomStep]
            updateAssetLODVisibility()
            applyCamera(animated: false)
            frameStudyFocus()
        } else {
            // 引いたまま場所を戻すと、街の端に近い店が中央へ寄せられる。先に拡大を戻す。
            if let zoom = zoomBeforeStudy {
                zoomBeforeStudy = nil
                currentZoomStep = zoom.step
                currentZoomFactor = zoom.factor
                updateAssetLODVisibility()
            }
            if revealedPlotID == nil, let focus = focusBeforeReveal {
                focusBeforeReveal = nil
                focusPoint = focus
            }
        }
        applyCamera(animated: true)
    }

    private func frameStudyFocus() {
        var center = contentBounds.center
        if case .plot(let id) = studyFocus, let parcel = map.parcel(legacyPlotID: id) {
            center = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size).center
        }
        let shift = Float(0.42 * cameraScale * sqrt(6.0) / 2)
        focusPoint = SCNVector3(center.x + shift, 0, center.z + shift)
    }

    func beginPan() {
        panStartFocus = focusPoint
    }

    func moveCamera(pan: (translation: CGPoint, size: CGSize)?, zoom: CGFloat?) {
        let previousFocus = focusPoint
        let previousZoom = currentZoomFactor
        if let zoom {
            currentZoomFactor = min(GridCameraZoom.scaleFactors.first ?? 1,
                                    max(GridCameraZoom.scaleFactors.last ?? 0.0314286, zoom))
            if previousZoom != currentZoomFactor { updateAssetLODVisibility() }
        }
        if let pan, pan.size.height > 0 {
            updatePan(by: pan.translation, viewSize: pan.size)
        }
        guard previousZoom != currentZoomFactor || previousFocus.x != focusPoint.x || previousFocus.z != focusPoint.z else { return }
        applyCamera(animated: false)
    }

    private func updatePan(by translation: CGPoint, viewSize: CGSize) {
        // Invert the same orthographic projection used by layoutMapLabels.
        // cameraScale is the half-height, and the ground is foreshortened.
        let worldPerPoint = Float(2 * cameraScale / viewSize.height)
        let inverseRootTwo = Float(1 / sqrt(2.0))
        let horizontal = Float(translation.x) * worldPerPoint
        let vertical = Float(translation.y) * worldPerPoint * sqrt(3)
        focusPoint = SCNVector3(
            panStartFocus.x - horizontal * inverseRootTwo - vertical * inverseRootTwo,
            0,
            panStartFocus.z + horizontal * inverseRootTwo - vertical * inverseRootTwo
        )
    }

    func setSuspended(_ suspended: Bool, selectedPlotID: Int?) {
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        // A half-height sheet leaves the selected lot visible. Paint just
        // that lot before pausing, then restore all colours upon dismissal.
        if suspended, let selectedPlotID, let parcel = map.parcel(legacyPlotID: selectedPlotID),
           let surface = parcelNodes[parcel.id]?.geometry?.firstMaterial {
            surface.diffuse.contents = Self.selectedColor
            surface.emission.contents = Self.selectedEmission
        }
        scene.isPaused = suspended
        sceneView?.rendersContinuously = !suspended
        sceneView?.setNeedsDisplay()
    }

    func setGridVisible(_ isVisible: Bool) {
        guard gridNode.isHidden == isVisible else { return }
        gridNode.isHidden = !isVisible
        sceneView?.setNeedsDisplay()
    }

    // Labels are drawn over the scene without depth testing. Pick their
    // visible rectangles first, including the actual animated pin position.
    private func labelSelection(at point: CGPoint, in view: SCNView) -> GridSceneSelection? {
        let displayedScale = cameraNode.presentation.camera?.orthographicScale ?? cameraScale
        let pointsPerUnit = view.bounds.height / max(1, 2 * displayedScale)
        var nearest: (distance: CGFloat, selection: GridSceneSelection)?
        for label in visibleLabels {
            guard let plane = label.geometry as? SCNPlane else { continue }
            let target: GridSceneSelection
            let job = jobLabels.values.first { $0.node === label }?.job
            if let job { target = .job(job) }
            else if let id = interactionPlotIDs[ObjectIdentifier(label)] { target = .plot(id) }
            else if auctionTargets.contains(ObjectIdentifier(label)) { target = .auction }
            else { continue }
            let center = view.projectPoint(job == nil ? label.presentation.worldPosition : label.position)
            let offset = jobOffsets[ObjectIdentifier(label)] ?? .zero
            let factor = pointsPerUnit * CGFloat(label.scale.x)
            let dx = max(0, abs(point.x - CGFloat(center.x) - offset.x * pointsPerUnit) - plane.width * factor / 2)
            let dy = max(0, abs(point.y - CGFloat(center.y) - offset.y * pointsPerUnit) - plane.height * factor / 2)
            if dx == 0 && dy == 0 { return target }
            // Expand small labels to a finger-sized target. An exact match
            // always wins over padding from an adjacent label.
            guard dx <= 4, dy <= max(3, (44 - plane.height * factor) / 2) else { continue }
            let distance = dx * dx + dy * dy
            if distance < (nearest?.distance ?? .infinity) { nearest = (distance, target) }
        }
        return nearest?.selection
    }

    func selection(at point: CGPoint) -> GridSceneSelection? {
        guard let sceneView, !isSuspended else { return nil }
        if let selection = labelSelection(at: point, in: sceneView) { return selection }
        let hits = sceneView.hitTest(point, options: [
            SCNHitTestOption.categoryBitMask: Self.selectionMask,
            SCNHitTestOption.searchMode: SCNHitTestSearchMode.closest.rawValue,
            SCNHitTestOption.ignoreHiddenNodes: true
        ])
        for hit in hits {
            var node: SCNNode? = hit.node
            while let current = node {
                if auctionTargets.contains(ObjectIdentifier(current)) { return .auction }
                if let plotID = interactionPlotIDs[ObjectIdentifier(current)] {
                    return .plot(plotID)
                }
                node = current.parent
            }
        }
        return nil
    }

    func updateRuntime(
        game: GameEngine,
        layer: MapLayer,
        demandCategory: VehicleCategory,
        advertisingPreview: AdvertisingPreview?,
        selectedPlotID: Int?,
        controlFrames: [CGRect]
    ) {
        self.controlFrames = controlFrames
        // The marker list is also the highlight lookup. Never score the whole
        // city again while colouring each individual parcel.
        updateFoundingMarkers(game: game)
        let plotByID = Dictionary(uniqueKeysWithValues: game.plots.map { ($0.id, $0) })
        let heat = heatValues(game: game, layer: layer, demandCategory: demandCategory, advertising: advertisingPreview)
        for parcel in map.parcels {
            guard let node = parcelNodes[parcel.id] else { continue }
            let plot = parcel.legacyPlotID.flatMap { plotByID[$0] }
            let color = parcelColor(
                parcel: parcel,
                plot: plot,
                layer: layer,
                heat: plot.flatMap { heat[$0.id] },
                isSelected: parcel.legacyPlotID == selectedPlotID
            )
            let emission = emissionColor(plot: plot, isSelected: parcel.legacyPlotID == selectedPlotID)
            if let material = node.geometry?.firstMaterial {
                if (material.diffuse.contents as? UIColor) != color { material.diffuse.contents = color }
                if (material.emission.contents as? UIColor) != emission { material.emission.contents = emission }
            }
            // In an analysis layer the coloured slab rises above the lot
            // surface so the heat map is not buried under the buildings.
            let elevation: Float = layer != .normal && plot != nil ? 1.55 : 0.20
            if node.position.y != elevation { node.position.y = elevation }

            let vacant = plot?.currentUse.isVacant == true
            if vacant && vacantMarkerNodes[parcel.id] == nil {
                buildVacantMarker(for: parcel)
            }
            if let marker = vacantMarkerNodes[parcel.id], marker.isHidden == vacant {
                marker.isHidden = !vacant
            }
        }

        for object in map.objects {
            guard let node = staticObjectNodes[object.id],
                  let parcel = parcelsByID[object.parcelID],
                  let plotID = parcel.legacyPlotID,
                  let plot = plotByID[plotID] else {
                staticObjectNodes[object.id]?.isHidden = false
                continue
            }
            let hidden: Bool
            switch plot.currentUse {
            case .ambientBuilding(let assetID):
                hidden = object.kind != .building || object.assetID != assetID
            case .surfaceParking:
                hidden = object.kind != .parking
            case .vacant, .construction, .playerFacility, .displayParking:
                hidden = true
            }
            if node.isHidden != hidden { node.isHidden = hidden }
        }
        firstStorePlotID = game.stores.first?.plotID
        updateStoreNodes(stores: game.stores, plotByID: plotByID)
        updateJobLabels(game.mapJobs, stores: game.stores)
        updateAuctionLabel(bids: game.bidReservations.count)
        updateCompetitorLabels(game: game)
        applyAnalysisMode(layer != .normal)
        isCompetitionLayer = layer == .competition
        layoutMapLabels()
        sceneView?.setNeedsDisplay()
    }

    private func configureView(_ view: SCNView) {
        view.scene = scene
        view.backgroundColor = UIColor(red: 0.82, green: 0.91, blue: 0.91, alpha: 1)
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond = 30
        // SceneKit can drop the first on-demand frame while SwiftUI is still
        // resolving this view's size. A steady 30 fps also keeps pan and pinch
        // motion fluid without changing any simulation state.
        view.rendersContinuously = true
        view.isJitteringEnabled = false
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        view.accessibilityLabel = "翠浜市グリッドマップ"
    }

    private func buildScene() {
        buildTerrainGround()
        buildParcelNodes()
        buildRoadNetwork()
        buildStreetscape()
        buildBridgeFurniture()
        buildStaticObjectNodes()
        buildGreenery()
        CityLandscape().buildOutskirts(of: map, in: scene.rootNode)
        buildMovingTraffic()
        buildCloudShadows()
        buildAuctionMarker()
        buildDistrictLabels()
        buildGridNode()
        buildLighting()
        buildCamera()
        updateAssetLODVisibility()
    }

    // MARK: - Terrain

    private enum GroundKind: Hashable, CaseIterable {
        case grass
        case park
        case beach
        case plaza
        case water

        var surfaceHeight: Float {
            switch self {
            case .grass: GridSceneElevation.groundSurface + 0.30
            case .park: GridSceneElevation.groundSurface + 0.31
            case .beach: GridSceneElevation.groundSurface + 0.26
            case .plaza: GridSceneElevation.groundSurface + 0.34
            case .water: GridSceneElevation.groundSurface + 0.08
            }
        }
    }

    private func groundKind(at coordinate: GridCoordinate) -> GroundKind {
        switch map.terrain[coordinate] {
        case .water: .water
        case .beach: .beach
        case .park: .park
        case .plaza: .plaza
        case nil: .grass
        }
    }

    /// The whole ground plane is merged into one static geometry per surface
    /// kind: run-length strips over the map cells plus an apron that extends
    /// every edge cell outward, so the city never reads as a floating slab.
    private func buildTerrainGround() {
        let bounds = map.metrics.worldBounds(of: map.size)
        let cell = map.metrics.cellSize
        let apron = cell * 240
        var strips: [GroundKind: [(GridWorldPoint, GridLocalSurfaceRect)]] = [:]

        func appendStrip(kind: GroundKind, minX: Float, maxX: Float, minZ: Float, maxZ: Float) {
            strips[kind, default: []].append((
                GridWorldPoint(x: (minX + maxX) / 2, z: (minZ + maxZ) / 2),
                GridLocalSurfaceRect(centerX: 0, centerZ: 0, width: maxX - minX, depth: maxZ - minZ)
            ))
        }

        for row in 0..<map.size.rows {
            var runStart = 0
            var runKind = groundKind(at: GridCoordinate(column: 0, row: row))
            func flush(_ endColumn: Int) {
                let minX = bounds.minX + Float(runStart) * cell
                let maxX = bounds.minX + Float(endColumn) * cell
                let minZ = bounds.minZ + Float(row) * cell
                appendStrip(kind: runKind, minX: minX, maxX: maxX, minZ: minZ, maxZ: minZ + cell)
            }
            for column in 1..<map.size.columns {
                let kind = groundKind(at: GridCoordinate(column: column, row: row))
                if kind != runKind {
                    flush(column)
                    runStart = column
                    runKind = kind
                }
            }
            flush(map.size.columns)

            // West/east aprons continue the row's edge cells outward.
            let minZ = bounds.minZ + Float(row) * cell
            let westKind = groundKind(at: GridCoordinate(column: 0, row: row))
            appendStrip(kind: westKind, minX: bounds.minX - apron, maxX: bounds.minX, minZ: minZ, maxZ: minZ + cell)
            let eastKind = groundKind(at: GridCoordinate(column: map.size.columns - 1, row: row))
            appendStrip(kind: eastKind, minX: bounds.maxX, maxX: bounds.maxX + apron, minZ: minZ, maxZ: minZ + cell)
        }
        for column in 0..<map.size.columns {
            let minX = bounds.minX + Float(column) * cell
            let northKind = groundKind(at: GridCoordinate(column: column, row: 0))
            appendStrip(kind: northKind, minX: minX, maxX: minX + cell, minZ: bounds.minZ - apron, maxZ: bounds.minZ)
            let southKind = groundKind(at: GridCoordinate(column: column, row: map.size.rows - 1))
            appendStrip(kind: southKind, minX: minX, maxX: minX + cell, minZ: bounds.maxZ, maxZ: bounds.maxZ + apron)
        }
        // Corner aprons continue the corner cells.
        appendStrip(kind: groundKind(at: GridCoordinate(column: 0, row: 0)),
                    minX: bounds.minX - apron, maxX: bounds.minX,
                    minZ: bounds.minZ - apron, maxZ: bounds.minZ)
        appendStrip(kind: groundKind(at: GridCoordinate(column: map.size.columns - 1, row: 0)),
                    minX: bounds.maxX, maxX: bounds.maxX + apron,
                    minZ: bounds.minZ - apron, maxZ: bounds.minZ)
        appendStrip(kind: groundKind(at: GridCoordinate(column: 0, row: map.size.rows - 1)),
                    minX: bounds.minX - apron, maxX: bounds.minX,
                    minZ: bounds.maxZ, maxZ: bounds.maxZ + apron)
        appendStrip(kind: groundKind(at: GridCoordinate(column: map.size.columns - 1, row: map.size.rows - 1)),
                    minX: bounds.maxX, maxX: bounds.maxX + apron,
                    minZ: bounds.maxZ, maxZ: bounds.maxZ + apron)

        for kind in GroundKind.allCases {
            guard let rects = strips[kind], !rects.isEmpty else { continue }
            let uvScale: Float = switch kind {
            case .grass, .park: 1 / (cell * 34)
            case .water: 1 / (cell * 57)
            case .beach, .plaza: 1 / cell
            }
            let geometry = makeHorizontalGeometry(
                rectangles: rects,
                height: kind.surfaceHeight,
                material: groundMaterial(for: kind),
                uvScale: uvScale
            )
            let node = SCNNode(geometry: geometry)
            node.name = "ground-\(kind)"
            node.castsShadow = false
            scene.rootNode.addChildNode(node)

            if kind == .water {
                // Two crest layers drifting at different speeds make the bay
                // shimmer without any per-frame work on the CPU.
                for (index, drift) in [(0, CGPoint(x: 1, y: 0.35)), (1, CGPoint(x: -0.6, y: 1))] {
                    let crestMaterial = SCNMaterial()
                    crestMaterial.diffuse.contents = CityGroundArt.waveCrestTexture()
                    crestMaterial.diffuse.mipFilter = .linear
                    crestMaterial.diffuse.wrapS = .repeat
                    crestMaterial.diffuse.wrapT = .repeat
                    crestMaterial.lightingModel = .constant
                    crestMaterial.writesToDepthBuffer = false
                    crestMaterial.transparency = index == 0 ? 0.18 : 0.09
                    let animation = CABasicAnimation(keyPath: "contentsTransform")
                    animation.fromValue = NSValue(scnMatrix4: SCNMatrix4Identity)
                    animation.toValue = NSValue(scnMatrix4: SCNMatrix4MakeTranslation(Float(drift.x), Float(drift.y), 0))
                    animation.duration = index == 0 ? 26 : 41
                    animation.repeatCount = .infinity
                    crestMaterial.diffuse.addAnimation(animation, forKey: "drift")
                    let crests = SCNNode(geometry: makeHorizontalGeometry(
                        rectangles: rects,
                        height: kind.surfaceHeight + 0.01 + Float(index) * 0.005,
                        material: crestMaterial,
                        uvScale: 1 / (cell * (index == 0 ? 4 : 7))
                    ))
                    crests.name = "water-crests-\(index)"
                    crests.castsShadow = false
                    waveCrests.append(crests)
                    scene.rootNode.addChildNode(crests)
                }
            }
        }

        buildShoreline()
        CityLandscape().waterfront(map, in: scene.rootNode)
    }

    /// Foam band along every water edge that touches land.
    private func buildShoreline() {
        let foamWidth = map.metrics.cellSize * 0.14
        var rects: [(GridWorldPoint, GridLocalSurfaceRect)] = []
        for row in 0..<map.size.rows {
            for column in 0..<map.size.columns {
                let coordinate = GridCoordinate(column: column, row: row)
                guard groundKind(at: coordinate) == .water else { continue }
                let center = map.metrics.worldCenter(of: coordinate, mapSize: map.size)
                let half = map.metrics.cellSize / 2
                for direction in CardinalDirection.allCases {
                    let neighbor = coordinate.neighbor(in: direction)
                    guard map.size.contains(neighbor), groundKind(at: neighbor) != .water, groundKind(at: neighbor) != .beach else { continue }
                    switch direction {
                    case .north:
                        rects.append((center, .init(centerX: 0, centerZ: -half + foamWidth / 2, width: map.metrics.cellSize, depth: foamWidth)))
                    case .south:
                        rects.append((center, .init(centerX: 0, centerZ: half - foamWidth / 2, width: map.metrics.cellSize, depth: foamWidth)))
                    case .east:
                        rects.append((center, .init(centerX: half - foamWidth / 2, centerZ: 0, width: foamWidth, depth: map.metrics.cellSize)))
                    case .west:
                        rects.append((center, .init(centerX: -half + foamWidth / 2, centerZ: 0, width: foamWidth, depth: map.metrics.cellSize)))
                    }
                }
            }
        }
        guard !rects.isEmpty else { return }
        let material = flatMaterial(named: "shore-foam", color: UIColor(white: 1, alpha: 0.62))
        let geometry = makeHorizontalGeometry(
            rectangles: rects,
            height: GroundKind.water.surfaceHeight + 0.02,
            material: material,
            uvScale: 0
        )
        let node = SCNNode(geometry: geometry)
        node.name = "shoreline-foam"
        node.castsShadow = false
        scene.rootNode.addChildNode(node)
    }

    // MARK: - Parcels

    private func buildParcelNodes() {
        for parcel in map.parcels {
            let bounds = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size)
            let geometry = SCNBox(
                width: CGFloat(bounds.width),
                height: 0.40,
                length: CGFloat(bounds.depth),
                chamferRadius: 0.5
            )
            // Each parcel's highlight must be independent of its neighbours.
            geometry.firstMaterial = material(color: baseDistrictColor(parcel.district)).copy() as? SCNMaterial
            let node = SCNNode(geometry: geometry)
            node.position = SCNVector3(bounds.center.x, 0.20, bounds.center.z)
            node.name = "parcel:\(parcel.id)"
            node.castsShadow = false
            setInteractionMetadata(on: node, parcel: parcel)
            parcelNodes[parcel.id] = node
            scene.rootNode.addChildNode(node)
        }
    }

    // MARK: - Roads

    private func buildRoadNetwork() {
        // Sidewalk pads first, pavement above, decals on top.
        scene.rootNode.addChildNode(makeSidewalkNode())
        for roadClass in GridRoadClass.allCases {
            scene.rootNode.addChildNode(makePavementNode(for: roadClass))
        }
        scene.rootNode.addChildNode(makeLaneMarkingNode())
    }

    /// The lane classifier also handles paired carriageways, whose adjacent
    /// cells otherwise look like a long series of four-way junctions.
    private func buildStreetscape() {
        typealias V = CityLandscape.V
        let cell = map.metrics.cellSize
        let up = V(0, 1, 0)
        let furniture = CityLandscape(), paving = CityLandscape()
        // Compact mesh bounds let SceneKit cull streets outside the camera.
        let tiles = Dictionary(grouping: map.roads.values) { CityLandscape.tile(for: $0.coordinate) }
        let roads = tiles.keys.sorted().flatMap { key in
            (tiles[key] ?? []).sorted { $0.coordinate < $1.coordinate }
        }
        var lastTile: GridCoordinate?
        func flush() {
            furniture.attach(to: scene.rootNode, name: "street-furniture")
            paving.attach(to: scene.rootNode, name: "street-masonry", shadow: false)
        }
        for road in roads {
            let coord = road.coordinate
            guard let lane = roadLanes[coord], road.roadClass != .expressway,
                  map.terrain[coord] != .water else { continue }
            let tile = CityLandscape.tile(for: coord)
            if tile != lastTile {
                flush()
                lastTile = tile
            }
            let center = map.metrics.worldCenter(of: coord, mapSize: map.size)
            let p = V(center.x, GridSceneElevation.pavementSurface, center.z)
            let half = road.roadClass.pavementWidth(cellSize: cell) / 2
            let local = road.roadClass == .local
            let index = coord.column * 31 + coord.row * 17
            if lane.axis == .junction {
                if local {
                    for x: Float in [-1, 1] {
                        for z: Float in [-1, 1] {
                            let corner = p+V(x*8,0,z*8)
                            paving.box(corner, V(4,0.35,4), 0xd8cab0)
                            paving.box(corner+up*0.21, V(1.75,0.1,1.75), 0xefaf46)
                            if x == z && index % 3 != 0 {
                                furniture.signal(corner, inward: V(-x,0,0), travel: V(0,0,-z))
                            } else if x != z && index % 3 == 0 {
                                furniture.signal(corner, inward: V(0,0,-z), travel: V(-x,0,0))
                            }
                        }
                    }
                }
                continue
            }
            guard lane.axis != .stub else { continue }
            let ns = lane.axis == .vertical
            let along = ns ? V(0,0,1) : V(1,0,0)
            let across = ns ? V(1,0,0) : V(0,0,1)
            func size(_ length: Float, _ height: Float, _ width: Float) -> V {
                along*length + up*height + across*width
            }
            for side: Float in [-1, 1] {
                let out = across*side
                let edge = p + out*half
                let median = lane.flow != 0 && side == Float(ns ? -lane.flow : lane.flow)
                paving.box(edge+out*0.27+up*0.12, size(cell,0.38,0.54), 0xe3decc)
                paving.box(edge-out*0.27, size(cell,0.017,0.54), 0x46505b)
                if median {
                    if side > 0 {
                        paving.box(edge+out, size(cell,0.85,1.15), 0xa99d83)
                        for j: Float in [-6.6,0,6.6] {
                            furniture.crown(edge+out+along*j+up*0.95, size(3.8,1.06,0.92), 0x69a537)
                        }
                    }
                    continue
                }
                if index.isMultiple(of: 2) {
                    paving.drain(edge-out*0.64+along*4+up*0.035, along: along)
                }
                let foot = edge+out*(local ? 2.11 : 0.6)
                let tag = index + (side < 0 ? 5 : 0)
                if tag.isMultiple(of: 6) {
                    furniture.lamp(foot, inward: -out)
                } else if local && tag % 4 == 1 {
                    paving.box(foot, size(7.8,0.88,3.1), 0xd6b799)
                    paving.box(foot+up*0.45, size(7.1,0.14,2.6), 0x68523c)
                    furniture.tree(foot+up*0.51, scale: 1.07 + Float(tag % 7) * 0.035, seed: tag / 4)
                    for offset: Float in [-2.35,2.35] {
                        furniture.flowerBed(foot+up*0.5+along*offset, scale: 0.52, seed: tag)
                    }
                } else if local && tag % 5 == 2 {
                    for offset: Float in [-5,5] {
                        let post = foot + along*offset
                        furniture.rod(post, post+up*1.72, 0.29, 0.25, 0x39566a)
                        furniture.rod(post+up*1.24, post+up*1.53, 0.28, 0.28, 0xffcd54)
                    }
                }
                if !local {
                    let next = coord.neighbor(in: ns ? (side > 0 ? .south : .north) : (side > 0 ? .east : .west))
                    if roadLanes[next]?.axis == .junction {
                        furniture.signal(foot+along*side*7, inward: -out, travel: along*side)
                    }
                }
            }
            if !local && lane.flow != 0 && index.isMultiple(of: 3) {
                for side: Float in [-1,1] {
                    paving.arrow(p+across*(side*half*0.5)+up*0.042, travel: along*Float(lane.flow))
                }
            }
            if local && index % 6 == 1 {
                let drain = p + across*3.2
                paving.rod(drain, drain+up*0.06, 1.02, 1.02, 0x36414a, sides: 12)
                paving.rod(drain+up*0.06, drain+up*0.09, 0.8,0.8,0x61717a,sides: 12)
            }
        }
        flush()
    }


    private func makeSidewalkNode() -> SCNNode {
        var rectangles: [(GridWorldPoint, GridLocalSurfaceRect)] = []
        for road in map.roads.values.sorted(by: { $0.coordinate < $1.coordinate })
        where road.roadClass != .expressway {
            let center = map.metrics.worldCenter(of: road.coordinate, mapSize: map.size)
            for piece in GridRoadSurfaceLayout.pieces(
                connections: road.connections, cellSize: map.metrics.cellSize,
                surfaceWidth: map.metrics.cellSize * (road.roadClass == .local ? 0.98 : 1)
            ) {
                rectangles.append((center, piece))
            }
        }
        let geometry = makeHorizontalGeometry(
            rectangles: rectangles,
            height: GridSceneElevation.sidewalkSurface,
            material: texturedMaterial(named: "sidewalk", image: CityGroundArt.sidewalkTexture(), lighting: .lambert),
            uvScale: 1 / map.metrics.cellSize
        )
        let node = SCNNode(geometry: geometry)
        node.name = "road-sidewalks"
        node.castsShadow = false
        return node
    }

    private func makePavementNode(for roadClass: GridRoadClass) -> SCNNode {
        var rectangles: [(GridWorldPoint, GridLocalSurfaceRect)] = []
        for road in map.roads.values.sorted(by: { $0.coordinate < $1.coordinate })
        where road.roadClass == roadClass {
            let center = map.metrics.worldCenter(of: road.coordinate, mapSize: map.size)
            for piece in GridRoadSurfaceLayout.pieces(
                for: road,
                in: map.roads,
                cellSize: map.metrics.cellSize,
                isSidewalk: false
            ) {
                rectangles.append((center, piece))
            }
        }
        let image: UIImage = switch roadClass {
        case .local: CityGroundArt.asphaltTexture(brightness: 0.435)
        case .arterial: CityGroundArt.asphaltTexture(brightness: 0.38)
        case .expressway: CityGroundArt.asphaltTexture(brightness: 0.32)
        }
        let geometry = makeHorizontalGeometry(
            rectangles: rectangles,
            height: GridSceneElevation.pavementSurface,
            material: texturedMaterial(named: "pavement-\(roadClass.rawValue)", image: image, lighting: .lambert),
            uvScale: 1 / map.metrics.cellSize
        )
        let node = SCNNode(geometry: geometry)
        node.name = "road-pavement-\(roadClass.rawValue)"
        node.castsShadow = false
        return node
    }

    // MARK: - Road lanes

    /// How a road cell is driven. Arterials are authored as two adjacent
    /// one-cell carriageways, so a cell is classified by the length of the
    /// straight runs through it rather than by its raw neighbour count.
    private struct RoadLane {
        enum Axis { case horizontal, vertical, junction, stub }
        let axis: Axis
        /// 0 = two-way street, +1 = one-way toward +x / +z, -1 = toward -x / -z.
        let flow: Int
    }

    private lazy var roadLanes: [GridCoordinate: RoadLane] = {
        var horizontalRun: [GridCoordinate: Int] = [:]
        var verticalRun: [GridCoordinate: Int] = [:]
        for row in 0..<map.size.rows {
            var run: [GridCoordinate] = []
            for column in 0...map.size.columns {
                let coordinate = GridCoordinate(column: column, row: row)
                if column < map.size.columns, map.roads[coordinate] != nil {
                    run.append(coordinate)
                } else {
                    run.forEach { horizontalRun[$0] = run.count }
                    run = []
                }
            }
        }
        for column in 0..<map.size.columns {
            var run: [GridCoordinate] = []
            for row in 0...map.size.rows {
                let coordinate = GridCoordinate(column: column, row: row)
                if row < map.size.rows, map.roads[coordinate] != nil {
                    run.append(coordinate)
                } else {
                    run.forEach { verticalRun[$0] = run.count }
                    run = []
                }
            }
        }
        var axes: [GridCoordinate: RoadLane.Axis] = [:]
        for coordinate in map.roads.keys {
            let alongX = (horizontalRun[coordinate] ?? 0) >= 3
            let alongZ = (verticalRun[coordinate] ?? 0) >= 3
            axes[coordinate] = alongX && alongZ ? .junction : (alongX ? .horizontal : (alongZ ? .vertical : .stub))
        }
        var result: [GridCoordinate: RoadLane] = [:]
        for (coordinate, axis) in axes {
            var flow = 0
            // Keep left: the north carriageway runs east, the east one south.
            switch axis {
            case .horizontal:
                if axes[coordinate.neighbor(in: .south)] == .horizontal { flow = 1 }
                else if axes[coordinate.neighbor(in: .north)] == .horizontal { flow = -1 }
            case .vertical:
                if axes[coordinate.neighbor(in: .west)] == .vertical { flow = 1 }
                else if axes[coordinate.neighbor(in: .east)] == .vertical { flow = -1 }
            case .junction, .stub:
                break
            }
            result[coordinate] = RoadLane(axis: axis, flow: flow)
        }
        return result
    }()

    /// Painted road markings: dashed centre lines on two-way streets, lane
    /// dividers and edge lines on arterial carriageways, plus a stop line and
    /// zebra crossing wherever a street runs into a junction.
    private func makeLaneMarkingNode() -> SCNNode {
        var white: [(GridWorldPoint, GridLocalSurfaceRect)] = []
        var yellow: [(GridWorldPoint, GridLocalSurfaceRect)] = []
        let cell = map.metrics.cellSize

        /// A rect given along/across the road axis, converted to x/z.
        func rect(_ ns: Bool, along: Float, across: Float, length: Float, width: Float) -> GridLocalSurfaceRect {
            ns
                ? .init(centerX: across, centerZ: along, width: width, depth: length)
                : .init(centerX: along, centerZ: across, width: length, depth: width)
        }

        for road in map.roads.values {
            guard let lane = roadLanes[road.coordinate],
                  lane.axis == .horizontal || lane.axis == .vertical else { continue }
            let center = map.metrics.worldCenter(of: road.coordinate, mapSize: map.size)
            let ns = lane.axis == .vertical
            let half = road.roadClass.pavementWidth(cellSize: cell) / 2
            let dashOffsets: [Float] = [-cell / 3, 0, cell / 3]
            let wide = road.roadClass != .local

            if lane.flow == 0 {
                if wide {
                    yellow.append((center, rect(ns, along: 0, across: 0, length: cell, width: 0.46)))
                    for side: Float in [-1, 1] {
                        white.append((center, rect(ns, along: 0, across: side * (half - 0.6), length: cell, width: 0.30)))
                    }
                } else {
                    for offset in dashOffsets {
                        white.append((center, rect(ns, along: offset, across: 0, length: 3.4, width: 0.36)))
                    }
                }
            } else {
                // One carriageway of a divided road: lane divider, a white
                // kerb-side edge line and a yellow line along the median.
                for offset in dashOffsets {
                    white.append((center, rect(ns, along: offset, across: 0, length: 3.6, width: 0.34)))
                }
                // The partner carriageway lies toward +z for an eastbound
                // lane and toward -x for a southbound one.
                let medianSide: Float = ns ? Float(-lane.flow) : Float(lane.flow)
                yellow.append((center, rect(ns, along: 0, across: medianSide * (half - 0.6), length: cell, width: 0.40)))
                white.append((center, rect(ns, along: 0, across: -medianSide * (half - 0.6), length: cell, width: 0.30)))
            }

            guard road.roadClass != .expressway else { continue }
            for (direction, sign) in (ns
                ? [(CardinalDirection.north, Float(-1)), (.south, 1)]
                : [(CardinalDirection.west, Float(-1)), (.east, 1)]) {
                let next = road.coordinate.neighbor(in: direction)
                guard roadLanes[next]?.axis == .junction,
                      map.roads[next]?.roadClass != .expressway else { continue }
                // Zebra crossing right at the junction mouth.
                let stripeCount = max(4, Int((half * 2 - 1.4) / 1.9))
                for index in 0..<stripeCount {
                    let t = Float(index) / Float(stripeCount - 1) - 0.5
                    white.append((center, rect(
                        ns,
                        along: sign * (cell / 2 - 2.0),
                        across: t * (half * 2 - 2.2),
                        length: 2.8,
                        width: 0.80
                    )))
                }
                // Stop line for traffic heading into the junction.
                let approaching = lane.flow == 0 || Float(lane.flow) == sign
                guard approaching else { continue }
                // Left of travel: north -> west, south -> east, east -> north, west -> south.
                let leftSign: Float = ns ? sign : -sign
                white.append((center, rect(
                    ns,
                    along: sign * (cell / 2 - 4.6),
                    across: lane.flow == 0 ? leftSign * half / 2 : 0,
                    length: 0.8,
                    width: lane.flow == 0 ? half - 0.9 : half * 2 - 1.8
                )))
            }
        }

        let node = SCNNode()
        node.name = "lane-markings"
        let whiteNode = SCNNode(geometry: makeHorizontalGeometry(
            rectangles: white,
            height: GridSceneElevation.pavementSurface + 0.015,
            material: flatMaterial(named: "lane-paint", color: UIColor(red: 0.97, green: 0.96, blue: 0.90, alpha: 1)),
            uvScale: 0
        ))
        whiteNode.castsShadow = false
        node.addChildNode(whiteNode)
        let yellowNode = SCNNode(geometry: makeHorizontalGeometry(
            rectangles: yellow,
            height: GridSceneElevation.pavementSurface + 0.016,
            material: flatMaterial(named: "lane-paint-yellow", color: UIColor(red: 1.0, green: 0.80, blue: 0.22, alpha: 1)),
            uvScale: 0
        ))
        yellowNode.castsShadow = false
        node.addChildNode(yellowNode)
        return node
    }

    // MARK: - Living city

    /// Cars drive the full length of every long street, keeping left, and
    /// loop back to the start. They are plain SCNActions: no simulation state.
    private func buildMovingTraffic() {
        let cell = map.metrics.cellSize
        let container = SCNNode()
        container.name = "moving-traffic"
        var variant = 0

        func spawn(run: [GridCoordinate], horizontal: Bool) {
            guard run.count >= 6, let first = run.first, let last = run.last,
                  let roadClass = map.roads[first]?.roadClass else { return }
            let flow = run.lazy.compactMap { self.roadLanes[$0] }
                .first { $0.axis == (horizontal ? .horizontal : .vertical) }?.flow ?? 0
            let start = map.metrics.worldCenter(of: first, mapSize: map.size)
            let end = map.metrics.worldCenter(of: last, mapSize: map.size)
            let half = roadClass.pavementWidth(cellSize: cell) / 2
            let length = Float(run.count - 1) * cell
            let speed: Float = roadClass == .expressway ? 36 : (roadClass == .arterial ? 22 : 14)
            let density = roadClass == .local ? 12 : 7
            let carCount = max(1, min(6, run.count / density))
            let directions: [Bool] = flow == 0 ? [true, false] : [flow > 0]
            for forward in directions {
                for index in 0..<carCount {
                    variant += 1
                    let seed = first.column * 31 + first.row * 17 + index * 7 + (forward ? 0 : 3)
                    guard roadClass != .local || seed % 4 != 0 else { continue }
                    let car = assetFactory.makeStreetVehicle(variant: variant)
                    // Two-way: keep left of the centre line. One-way: alternate lanes.
                    let lateral: Float = flow == 0
                        ? half * 0.5
                        : (index.isMultiple(of: 2) ? half * 0.5 : -half * 0.5)
                    let from: SCNVector3
                    let to: SCNVector3
                    let y = GridSceneElevation.pavementSurface
                    if horizontal {
                        // Heading +x, left is -z.
                        let z = start.z + (forward ? -lateral : lateral)
                        from = SCNVector3(forward ? start.x : end.x, y, z)
                        to = SCNVector3(forward ? end.x : start.x, y, z)
                        car.eulerAngles.y = forward ? 0 : .pi
                    } else {
                        // Heading +z, left is +x.
                        let x = start.x + (forward ? lateral : -lateral)
                        from = SCNVector3(x, y, forward ? start.z : end.z)
                        to = SCNVector3(x, y, forward ? end.z : start.z)
                        car.eulerAngles.y = forward ? -.pi / 2 : .pi / 2
                    }
                    let phase = (Float(index) + Float(seed % 10) / 10) / Float(carCount)
                    let t = phase - phase.rounded(.down)
                    car.position = SCNVector3(
                        from.x + (to.x - from.x) * t, y, from.z + (to.z - from.z) * t
                    )
                    let lap = TimeInterval(length / speed)
                    let loop = SCNAction.repeatForever(.sequence([
                        .move(to: from, duration: 0),
                        .move(to: to, duration: lap)
                    ]))
                    car.runAction(.sequence([
                        .move(to: to, duration: lap * TimeInterval(1 - t)),
                        loop
                    ]))
                    container.addChildNode(car)
                }
            }
        }

        func drivable(_ coordinate: GridCoordinate, horizontal: Bool) -> Bool {
            guard let lane = roadLanes[coordinate] else { return false }
            return lane.axis == .junction || lane.axis == (horizontal ? .horizontal : .vertical)
        }

        for row in 0..<map.size.rows {
            var run: [GridCoordinate] = []
            for column in 0...map.size.columns {
                let coordinate = GridCoordinate(column: column, row: row)
                if column < map.size.columns, drivable(coordinate, horizontal: true),
                   run.isEmpty || map.roads[run[0]]?.roadClass == map.roads[coordinate]?.roadClass {
                    run.append(coordinate)
                } else {
                    spawn(run: run, horizontal: true)
                    run = column < map.size.columns && drivable(coordinate, horizontal: true) ? [coordinate] : []
                }
            }
        }
        for column in 0..<map.size.columns {
            var run: [GridCoordinate] = []
            for row in 0...map.size.rows {
                let coordinate = GridCoordinate(column: column, row: row)
                if row < map.size.rows, drivable(coordinate, horizontal: false),
                   run.isEmpty || map.roads[run[0]]?.roadClass == map.roads[coordinate]?.roadClass {
                    run.append(coordinate)
                } else {
                    spawn(run: run, horizontal: false)
                    run = row < map.size.rows && drivable(coordinate, horizontal: false) ? [coordinate] : []
                }
            }
        }
        scene.rootNode.addChildNode(container)
    }

    /// Soft cloud shadows sliding across the whole map.
    private func buildCloudShadows() {
        let bounds = map.metrics.worldBounds(of: map.size)
        let material = SCNMaterial()
        material.diffuse.contents = CityGroundArt.cloudShadowTexture()
        material.lightingModel = .constant
        material.readsFromDepthBuffer = false
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        let span = bounds.width + 1_400
        for index in 0..<6 {
            let size = CGFloat(520 + (index * 137) % 360)
            let plane = SCNPlane(width: size * 1.5, height: size)
            plane.firstMaterial = material
            let cloud = SCNNode(geometry: plane)
            cloud.name = "cloud-shadow"
            cloud.eulerAngles.x = -.pi / 2
            cloud.castsShadow = false
            cloud.renderingOrder = 90
            let z = bounds.minZ + bounds.depth * Float((index * 5 + 1) % 11) / 10
            let from = SCNVector3(bounds.minX - 700, 260, z)
            let to = SCNVector3(bounds.minX - 700 + span, 260, z + 260)
            let t = Float((index * 7) % 10) / 10
            cloud.position = SCNVector3(from.x + (to.x - from.x) * t, 260, from.z + (to.z - from.z) * t)
            let lap = TimeInterval(150 + index * 23)
            cloud.runAction(.sequence([
                .move(to: to, duration: lap * TimeInterval(1 - t)),
                .repeatForever(.sequence([.move(to: from, duration: 0), .move(to: to, duration: lap)]))
            ]))
            scene.rootNode.addChildNode(cloud)
        }
    }

    /// Rails and causeway bases for every road segment that crosses water.
    private func buildBridgeFurniture() {
        typealias V = CityLandscape.V
        let art = CityLandscape()
        let cell = map.metrics.cellSize
        for road in map.roads.values where map.terrain[road.coordinate] == .water {
            let center = map.metrics.worldCenter(of: road.coordinate, mapSize: map.size)
            guard let lane = roadLanes[road.coordinate] else { continue }
            let ns = lane.axis == .vertical
            let along = ns ? V(0,0,1) : V(1,0,0)
            let across = ns ? V(1,0,0) : V(0,0,1)
            let up = V(0,1,0)
            let p = V(center.x,0,center.z)
            art.box(p+up*0.2, along*cell+up*0.42+across*cell, 0x5b7684)
            for side: Float in [-1,1] {
                if side == Float(ns ? -lane.flow : lane.flow) { continue }
                let edge = p+across*side*(cell/2-0.4)
                art.box(edge+up*0.69, along*cell+up*0.64+across*0.92, 0xeee4c9)
                art.box(edge+up*2.53, along*cell+up*0.42+across*0.58, 0x296e79)
                for offset: Float in [-8,-4,0,4,8] {
                    art.box(edge+along*offset+up*1.65, V(0.52,1.64,0.52),0x428896)
                }
                if (road.coordinate.column+road.coordinate.row).isMultiple(of: 3) {
                    art.lamp(edge+up*0.7, inward: -across*side)
                }
            }
        }
        art.attach(to: scene.rootNode, name: "bridge-furniture")
        art.cableBridge(in: scene.rootNode)
        art.bay(in: scene.rootNode)
    }


    // MARK: - Greenery

    private func buildGreenery() {
        let art = CityLandscape()
        typealias V = CityLandscape.V
        CityLandscape.forEachTile(rows: 0..<map.size.rows, columns: 0..<map.size.columns) { rows, columns in
            for row in rows {
                for column in columns {
                    let coord = GridCoordinate(column: column, row: row)
                    guard map.roads[coord] == nil, !occupiedCells.contains(coord) else { continue }
                    let point = map.metrics.worldCenter(of: coord, mapSize: map.size)
                    if row < 2 && CityLandscape.trailEntrance(at: point.x) { continue }
                    let seed = column*953 + row*307
                    let origin = V(point.x, groundKind(at: coord).surfaceHeight, point.z)
                    func rand(_ salt: Int) -> Float { CityLandscape.seed(column, row, salt) }
                    switch map.terrain[coord] {
                    case .park, nil:
                        let park = map.terrain[coord] == .park
                        let verge = CardinalDirection.allCases.contains { map.roads[coord.neighbor(in: $0)] != nil }
                        guard rand(1) < (park ? 0.87 : (verge ? 0.43 : 0.31)) else { continue }
                        let offset = V(rand(2)-0.5,0,rand(3)-0.5)*8
                        let p = origin + offset
                        art.tree(p, scale: 1.45+rand(4)*0.97, seed: seed, pine: rand(5) < 0.22)
                        if rand(6) < 0.55 {
                            art.flowerBed(p+V(3,0,2), scale: 1.15, seed: seed)
                            art.crown(p+V(-3,1,1), V(2.6,2.3,2.4), 0x6daa40)
                        }
                    case .plaza:
                        guard seed % 3 == 0 else { continue }
                        art.box(origin+V(0,0.48,0), V(8.5,1,4.5), 0xd4b788)
                        for dx: Float in [-2,2] {
                            art.flowerBed(origin+V(dx,1,0), scale: 0.83, seed: seed)
                            art.box(origin+V(dx,0.7,4.5), V(0.42,1.4,1.6), 0x364957)
                        }
                        for i in 0...2 {
                            art.box(origin+V(0,1.54,4+Float(i)*0.6), V(5.65,0.26,0.53), 0xb96935)
                        }
                        art.box(origin+V(0,2.2,3.8), V(5.65,1.45,0.3), 0xa8542e)
                    default: break
                    }
                }
            }
            art.attach(to: scene.rootNode, name: "city-greenery")
        }
    }


    private func makeHorizontalGeometry(
        rectangles: [(GridWorldPoint, GridLocalSurfaceRect)],
        height: Float,
        material: SCNMaterial,
        uvScale: Float
    ) -> SCNGeometry {
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var indices: [UInt32] = []
        vertices.reserveCapacity(rectangles.count * 4)
        normals.reserveCapacity(rectangles.count * 4)
        uvs.reserveCapacity(rectangles.count * 4)
        indices.reserveCapacity(rectangles.count * 6)

        for (worldCenter, rect) in rectangles {
            let minX = worldCenter.x + rect.minX
            let maxX = worldCenter.x + rect.maxX
            let minZ = worldCenter.z + rect.minZ
            let maxZ = worldCenter.z + rect.maxZ
            let start = UInt32(vertices.count)
            vertices.append(contentsOf: [
                SCNVector3(minX, height, minZ),
                SCNVector3(maxX, height, minZ),
                SCNVector3(maxX, height, maxZ),
                SCNVector3(minX, height, maxZ)
            ])
            normals.append(contentsOf: Array(repeating: SCNVector3(0, 1, 0), count: 4))
            let scale = CGFloat(uvScale)
            uvs.append(contentsOf: [
                CGPoint(x: CGFloat(minX) * scale, y: CGFloat(minZ) * scale),
                CGPoint(x: CGFloat(maxX) * scale, y: CGFloat(minZ) * scale),
                CGPoint(x: CGFloat(maxX) * scale, y: CGFloat(maxZ) * scale),
                CGPoint(x: CGFloat(minX) * scale, y: CGFloat(maxZ) * scale)
            ])
            indices.append(contentsOf: [start, start + 2, start + 1, start, start + 3, start + 2])
        }
        let geometry = SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: vertices),
                SCNGeometrySource(normals: normals),
                SCNGeometrySource(textureCoordinates: uvs)
            ],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)]
        )
        geometry.firstMaterial = material
        return geometry
    }

    private func buildStaticObjectNodes() {
        for object in map.objects {
            guard let parcel = parcelsByID[object.parcelID] else { continue }
            let node = makeObjectNode(object, parcel: parcel)
            staticObjectNodes[object.id] = node
            scene.rootNode.addChildNode(node)
        }
    }

    private func makeObjectNode(_ object: GridPlacedObject, parcel: GridParcel) -> SCNNode {
        let objectBounds = map.metrics.worldBounds(of: object.rect, mapSize: map.size)
        let parcelBounds = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size)
        let container = SCNNode()
        container.position = SCNVector3(
            parcelBounds.center.x,
            GridSceneElevation.assetBase,
            parcelBounds.center.z
        )
        container.name = "object:\(object.id)"
        // Selection remains attached to the exact parcel geometry. A sprite is
        // a rectangular card with transparent pixels, so attaching interaction
        // metadata to it would make taps outside the lot appear selectable.

        let definition = CityAssetCatalog.definition(for: object.assetID)
        if object.kind == .building && object.rect != parcel.rect {
            container.addChildNode(assetFactory.makeLotInfill(
                category: definition.category,
                facing: object.facing,
                width: parcelBounds.width,
                depth: parcelBounds.depth
            ))
        }

        let assetNode = assetFactory.makeAsset(
            id: object.assetID,
            facing: object.facing,
            heightHint: object.kind == .parking ? nil : object.height
        )
        // An integer grid rect cannot center an odd-difference footprint
        // exactly. When the object is the parcel's centered placement, close
        // the remaining half cell visually; authored off-center rects keep
        // their exact grid position.
        let centeredPlacement = GridPlacementRules.centeredRect(
            for: object.assetID,
            facing: object.facing,
            in: parcel
        )
        assetNode.position = object.rect == centeredPlacement
            ? SCNVector3Zero
            : SCNVector3(
                objectBounds.center.x - parcelBounds.center.x,
                0,
                objectBounds.center.z - parcelBounds.center.z
            )
        container.addChildNode(assetNode)
        if object.assetID == .industrialSmokestack {
            // Stack mouths in the authored asset's own coordinates.
            for (x, height, z) in [(Float(-56), Float(99), Float(-51)), (10, 117, -55), (61, 89, -48)] {
                let smoke = makeSmokeNode()
                smoke.position = SCNVector3(x, height, z)
                assetNode.addChildNode(smoke)
            }
        }
        registerAssetLODNodes(for: container)
        return container
    }

    private lazy var smokeImage: UIImage = {
        let size = CGSize(width: 64, height: 64)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor(white: 1, alpha: 0.9).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray,
                locations: [0.25, 1]
            )!
            context.cgContext.drawRadialGradient(
                gradient,
                startCenter: CGPoint(x: 32, y: 32), startRadius: 0,
                endCenter: CGPoint(x: 32, y: 32), endRadius: 32,
                options: []
            )
        }
    }()

    /// Slow white puffs drifting downwind from a chimney. Each puff is a
    /// billboard on a fixed loop: a particle system's sizes are not bounded
    /// under the orthographic camera and bloomed into a white-out.
    private func makeSmokeNode() -> SCNNode {
        let root = SCNNode()
        root.name = "chimney-smoke"
        let material = SCNMaterial()
        material.diffuse.contents = smokeImage
        material.lightingModel = .constant
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        let plane = SCNPlane(width: 13, height: 13)
        plane.firstMaterial = material
        let puffCount = 4
        let rise: TimeInterval = 6
        for index in 0..<puffCount {
            let puff = SCNNode(geometry: plane)
            puff.constraints = [SCNBillboardConstraint()]
            puff.castsShadow = false
            puff.opacity = 0
            let reset = SCNAction.group([
                .move(to: SCNVector3Zero, duration: 0),
                .scale(to: 0.7, duration: 0),
                .fadeOut(duration: 0)
            ])
            let drift = SCNAction.group([
                .move(to: SCNVector3(16, 44, -7), duration: rise),
                .scale(to: 2.3, duration: rise),
                .sequence([.fadeOpacity(to: 0.75, duration: 0.7), .wait(duration: 2.3), .fadeOut(duration: 3)])
            ])
            puff.runAction(.sequence([
                .wait(duration: rise * TimeInterval(index) / TimeInterval(puffCount)),
                .repeatForever(.sequence([reset, drift]))
            ]))
            root.addChildNode(puff)
        }
        return root
    }

    // Create the pad, fencing and sign only when the lot first becomes vacant.
    private func buildVacantMarker(for parcel: GridParcel) {
        let bounds = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size)
        let node = SCNNode()
        node.position = SCNVector3(
            bounds.center.x,
            GridSceneElevation.parcelSurface,
            bounds.center.z
        )
        node.name = "vacant:\(parcel.id)"
        // A prepared construction pad: graded earth, corner posts, a low
        // rope fence and a for-sale board facing the camera.
        let padHeight: Float = 0.20
        let pad = SCNBox(
            width: CGFloat(bounds.width - 6),
            height: CGFloat(padHeight),
            length: CGFloat(bounds.depth - 6),
            chamferRadius: 0.8
        )
        pad.firstMaterial = texturedMaterial(
            named: "vacant-pad",
            image: CityGroundArt.gravelTexture(),
            lighting: .lambert
        )
        let padNode = SCNNode(geometry: pad)
        padNode.position.y = padHeight / 2
        node.addChildNode(padNode)

        let postInsetX = bounds.width / 2 - 4.5
        let postInsetZ = bounds.depth / 2 - 4.5
        let postMaterial = material(color: UIColor(white: 0.94, alpha: 1))
        for (x, z) in [(-postInsetX, -postInsetZ), (postInsetX, -postInsetZ),
                       (-postInsetX, postInsetZ), (postInsetX, postInsetZ)] {
            let post = SCNBox(width: 0.9, height: 3.0, length: 0.9, chamferRadius: 0.16)
            post.firstMaterial = postMaterial
            let postNode = SCNNode(geometry: post)
            postNode.position = SCNVector3(x, padHeight + 1.5, z)
            node.addChildNode(postNode)
        }
        let ropeMaterial = material(color: UIColor(red: 0.93, green: 0.60, blue: 0.20, alpha: 1))
        for (width, depth, x, z) in [
            (postInsetX * 2, Float(0.3), Float(0), -postInsetZ),
            (postInsetX * 2, 0.3, 0, postInsetZ),
            (0.3, postInsetZ * 2, -postInsetX, 0),
            (0.3, postInsetZ * 2, postInsetX, 0)
        ] {
            let rope = SCNBox(width: CGFloat(width), height: 0.3, length: CGFloat(depth), chamferRadius: 0.1)
            rope.firstMaterial = ropeMaterial
            let ropeNode = SCNNode(geometry: rope)
            ropeNode.position = SCNVector3(x, padHeight + 2.6, z)
            node.addChildNode(ropeNode)
        }

        let sign = SCNBox(width: 8.4, height: 5.2, length: 0.5, chamferRadius: 0.2)
        let signMaterial = SCNMaterial()
        signMaterial.diffuse.contents = CityGroundArt.forSaleSignTexture()
        signMaterial.lightingModel = .lambert
        let signEdge = material(color: UIColor(white: 0.93, alpha: 1))
        sign.materials = [signMaterial, signEdge, signMaterial, signEdge, signEdge, signEdge]
        let signNode = SCNNode(geometry: sign)
        signNode.position = SCNVector3(0, padHeight + 3.4, bounds.depth / 2 - 7)
        signNode.eulerAngles.y = -.pi / 4
        node.addChildNode(signNode)

        setInteractionMetadata(on: node, parcel: parcel)
        vacantMarkerNodes[parcel.id] = node
        node.opacity = isAnalysisModeApplied ? 0 : 1
        node.isHidden = true
        scene.rootNode.addChildNode(node)
    }

    /// The auction marker sits on a named anchor of the authored map, not on
    /// a renderer-owned coordinate or an occupied parcel.
    private func buildAuctionMarker() {
        guard let coordinate = map.coordinate(for: .auction) else { return }
        let color = Self.auctionColor
        let center = map.metrics.worldCenter(of: coordinate, mapSize: map.size)
        let root = SCNNode()
        root.position = SCNVector3(center.x, GridSceneElevation.pavementSurface, center.z)
        root.name = "facility:auction"
        auctionTargets.insert(ObjectIdentifier(root))

        let plinthGeometry = SCNCylinder(radius: 3.4, height: 0.8)
        plinthGeometry.radialSegmentCount = 14
        plinthGeometry.firstMaterial = material(color: UIColor(white: 0.90, alpha: 1))
        let plinth = SCNNode(geometry: plinthGeometry)
        plinth.position.y = 0.4
        root.addChildNode(plinth)

        let poleGeometry = SCNCylinder(radius: 0.7, height: 12)
        poleGeometry.radialSegmentCount = 8
        poleGeometry.firstMaterial = material(color: UIColor(white: 0.96, alpha: 1))
        let pole = SCNNode(geometry: poleGeometry)
        pole.position.y = 6.4
        root.addChildNode(pole)

        let badgeGeometry = SCNBox(width: 7.6, height: 7.6, length: 7.6, chamferRadius: 1.8)
        let badgeMaterial = material(color: color)
        badgeMaterial.emission.contents = color.withAlphaComponent(0.22)
        badgeGeometry.firstMaterial = badgeMaterial
        let badge = SCNNode(geometry: badgeGeometry)
        badge.position.y = 14.5
        root.addChildNode(badge)

        addAuctionLabel(to: root)

        for part in [plinth, pole, badge] { part.categoryBitMask |= Self.selectionMask }
        auctionMarkerNode = root
        scene.rootNode.addChildNode(root)
    }

    private static let auctionColor = UIColor(red: 0.34, green: 0.27, blue: 0.72, alpha: 1)

    private func addAuctionLabel(to root: SCNNode) {
        let label = makeSemanticMapLabel(
            text: auctionBidCount > 0 ? "オークション会場｜入札中 \(auctionBidCount)台" : "オークション会場",
            iconName: "car.2.fill", color: Self.auctionColor
        )
        label.renderingOrder = 150
        label.position.y = 25
        auctionTargets.insert(ObjectIdentifier(label))
        root.addChildNode(label)
    }

    private func updateAuctionLabel(bids: Int) {
        guard bids != auctionBidCount, let root = auctionMarkerNode else { return }
        auctionBidCount = bids
        if let old = root.childNode(withName: "semantic-map-label", recursively: false) {
            auctionTargets.remove(ObjectIdentifier(old))
            old.removeFromParentNode()
        }
        addAuctionLabel(to: root)
        labelMode = nil
    }

    private func updateJobLabels(_ jobs: [MapJob], stores: [Store]) {
        var wanted = jobs
        if stores.count > 1 {
            for store in stores {
                // 提案は仕事と別の色の札のまま残し、押せばいつでも提案が開くようにする。
                let count = jobs.filter { $0.storeID == store.id && $0.kind != .proposals }.reduce(0) { $0 + $1.count }
                if count > 0 { wanted.append(MapJob(kind: .combined, storeID: store.id, plotID: store.plotID, count: count)) }
            }
        }
        let wantedKeys = Dictionary(uniqueKeysWithValues: wanted.map { ($0.key, $0) })
        for (key, entry) in jobLabels where wantedKeys[key] != entry.job {
            jobOffsets[ObjectIdentifier(entry.node)] = nil
            entry.node.removeFromParentNode()
            jobLabels[key] = nil
            labelMode = nil
        }
        for job in wanted where jobLabels[job.key] == nil {
            guard let parcel = map.parcel(legacyPlotID: job.plotID),
                  let store = stores.first(where: { $0.id == job.storeID }) else { continue }
            let bounds = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size)
            let label = makeSemanticMapLabel(text: job.text, iconName: job.icon, color: job.color)
            label.renderingOrder = 159 - job.kind.rawValue
            label.position = SCNVector3(bounds.center.x, storeLabelHeight(store), bounds.center.z)
            jobLabels[job.key] = (job, label)
            scene.rootNode.addChildNode(label)
            labelMode = nil
        }
    }

    private func storeLabelHeight(_ store: Store) -> Float {
        let definition = CityAssetCatalog.definition(for: store.type.cityAssetID)
        return store.type.cityAssetHeight * CityAssetScale.heightMultiplier(for: definition.category) + 14
    }

    /// 近くで見た時の店の札。先週の結果か、開店までの週数を添える。
    private func storeLabelText(_ store: Store) -> String {
        if !store.isOperational { return "\(store.name)｜\(store.closedStatus)" }
        guard store.lastSales > 0 || store.lastProfit != 0 else { return store.name }
        return "\(store.name)｜先週 \(reportChange(store.lastProfit))"
    }

    private func buildGridNode() {
        let bounds = map.metrics.worldBounds(of: map.size)
        var vertices: [SCNVector3] = []
        for column in 0...map.size.columns {
            let x = bounds.minX + Float(column) * map.metrics.cellSize
            vertices.append(SCNVector3(x, GridSceneElevation.debugOverlay, bounds.minZ))
            vertices.append(SCNVector3(x, GridSceneElevation.debugOverlay, bounds.maxZ))
        }
        for row in 0...map.size.rows {
            let z = bounds.minZ + Float(row) * map.metrics.cellSize
            vertices.append(SCNVector3(bounds.minX, GridSceneElevation.debugOverlay, z))
            vertices.append(SCNVector3(bounds.maxX, GridSceneElevation.debugOverlay, z))
        }
        let indices = Array(UInt32(0)..<UInt32(vertices.count))
        let geometry = SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .line)]
        )
        let gridMaterial = material(color: UIColor(white: 0.08, alpha: 0.30))
        gridMaterial.lightingModel = .constant
        geometry.firstMaterial = gridMaterial
        gridNode.geometry = geometry
        gridNode.name = "debug-grid"
        gridNode.renderingOrder = 20
        gridNode.isHidden = true
        scene.rootNode.addChildNode(gridNode)
    }

    private func buildLighting() {
        CityDaylight.install(in: scene, sun: sunNode)
        sunNode.light?.shadowMapSize = CGSize(width: 1536, height: 1536)
        sunNode.light?.shadowSampleCount = 4
    }

    private func buildCamera() {
        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = baseOrthographicScale
        camera.zNear = 1
        camera.zFar = 10_000
        camera.wantsHDR = false
        camera.wantsExposureAdaptation = false
        CityDaylight.configure(camera)
        cameraNode.camera = camera
        cameraNode.name = "fixed-orthographic-camera"
        scene.rootNode.addChildNode(cameraNode)
        sceneView?.pointOfView = cameraNode
    }

    private func updateStoreNodes(stores: [Store], plotByID: [Int: LandPlot]) {
        let activeIDs = Set(stores.map(\.id))
        for id in Array(runtimeStoreNodes.keys) where !activeIDs.contains(id) {
            if let node = runtimeStoreNodes[id] {
                interactionPlotIDs[ObjectIdentifier(node)] = nil
                unregisterAssetLODNodes(for: node)
                node.removeFromParentNode()
            }
            runtimeStoreNodes[id] = nil
            runtimeStoreSignatures[id] = nil
        }
        for store in stores {
            let parcelSignature = store.plotIDs.sorted().map { plotID in
                "\(plotID):\(plotByID[plotID].map(parcelUseSignature) ?? "missing")"
            }.joined(separator: ",")
            let signature = "\(storeLabelText(store))-\(store.type.rawValue)-\(store.pendingType?.rawValue ?? "none")-\(parcelSignature)"
            if runtimeStoreSignatures[store.id] == signature { continue }
            if let oldNode = runtimeStoreNodes[store.id] {
                interactionPlotIDs[ObjectIdentifier(oldNode)] = nil
                unregisterAssetLODNodes(for: oldNode)
                oldNode.removeFromParentNode()
            }
            let node = makeStoreNode(store: store, plotByID: plotByID)
            runtimeStoreNodes[store.id] = node
            runtimeStoreSignatures[store.id] = signature
            scene.rootNode.addChildNode(node)
            registerAssetLODNodes(for: node)
        }
    }

    private func makeStoreNode(store: Store, plotByID: [Int: LandPlot]) -> SCNNode {
        let root = SCNNode()
        root.name = "player-store:\(store.id.uuidString)"
        for placement in GridStorePlacementAdapter.visualPlacements(for: store, map: map) {
            guard let parcel = map.parcel(id: placement.parcelID) else { continue }
            let parcelBounds = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size)
            let underConstruction = placement.role == .primaryBuilding
                && plotByID[placement.plotID]?.currentUse.isUnderConstruction == true
            let infill = assetFactory.makeLotInfill(
                category: .playerFacility,
                facing: placement.facing,
                width: parcelBounds.width,
                depth: parcelBounds.depth,
                assetID: underConstruction ? nil : placement.assetID
            )
            infill.position = SCNVector3(
                parcelBounds.center.x,
                GridSceneElevation.assetBase,
                parcelBounds.center.z
            )
            infill.name = "player-store-lot-infill:\(store.id.uuidString):\(placement.plotID)"
            setInteractionMetadata(on: infill, parcel: parcel)
            root.addChildNode(infill)

            let node: SCNNode
            // Store placements are always the parcel's centered rect, and an
            // integer rect cannot center an odd-difference footprint exactly,
            // so the grid-native building sits on the true parcel center.
            if underConstruction {
                node = makeConstructionSiteNode(
                    width: parcelBounds.width,
                    depth: parcelBounds.depth
                )
            } else {
                node = assetFactory.makeAsset(
                    id: placement.assetID,
                    facing: placement.facing,
                    heightHint: placement.height
                )
            }
            setInteractionMetadata(on: node, parcel: parcel)
            node.position = SCNVector3(
                parcelBounds.center.x,
                GridSceneElevation.assetBase,
                parcelBounds.center.z
            )
            node.name = placement.role == .primaryBuilding
                ? "player-store-building:\(store.id.uuidString)"
                : "player-store-parking:\(store.id.uuidString):\(placement.plotID)"
            root.addChildNode(node)
        }
        if let parcel = map.parcel(legacyPlotID: store.plotID) {
            let bounds = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size)
            let labelHeight = storeLabelHeight(store)
            for compact in [true, false] {
                let label = makeSemanticMapLabel(
                    text: compact ? "自店舗" : storeLabelText(store),
                    iconName: "star.fill",
                    color: UIColor(red: 0.06, green: 0.58, blue: 0.55, alpha: 1)
                )
                if compact { label.name = "compact-store-label" }
                label.renderingOrder = 160
                label.position = SCNVector3(bounds.center.x, labelHeight, bounds.center.z)
                setInteractionMetadata(on: label, parcel: parcel)
                root.addChildNode(label)
            }
        }
        return root
    }

    private func updateCompetitorLabels(game: GameEngine) {
        let rivals: [(plot: LandPlot, name: String)] = game.plots.compactMap { plot in
            guard case .competitor(let name) = plot.occupant else { return nil }
            return (plot, name)
        }
        let activePlotIDs = Set(rivals.map { $0.plot.id })
        for plotID in Array(competitorLabelNodes.keys) where !activePlotIDs.contains(plotID) {
            competitorLabelNodes[plotID]?.removeFromParentNode()
            competitorLabelNodes[plotID] = nil
        }
        for rival in rivals where competitorLabelNodes[rival.plot.id] == nil {
            guard let parcel = map.parcel(legacyPlotID: rival.plot.id) else { continue }
            let bounds = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size)
            let root = SCNNode()
            root.name = "competitor-label:\(rival.plot.id)"
            let ambientHeight: Float
            if let object = map.objects.first(where: { $0.parcelID == parcel.id }) {
                let definition = CityAssetCatalog.definition(for: object.assetID)
                ambientHeight = object.height
                    * CityAssetScale.heightMultiplier(for: definition.category)
                    + 14
            } else {
                ambientHeight = 32
            }
            root.position = SCNVector3(bounds.center.x, ambientHeight, bounds.center.z)
            setInteractionMetadata(on: root, parcel: parcel)
            let label = makeSemanticMapLabel(
                text: "競合｜\(rival.name)",
                iconName: "flag.fill",
                color: UIColor(red: 0.91, green: 0.38, blue: 0.12, alpha: 1)
            )
            setInteractionMetadata(on: label, parcel: parcel)
            root.addChildNode(label)
            competitorLabelNodes[rival.plot.id] = root
            scene.rootNode.addChildNode(root)
        }
    }

    private func parcelUseSignature(_ plot: LandPlot) -> String {
        switch plot.currentUse {
        case .ambientBuilding(let assetID):
            return "ambient:\(assetID.rawValue)"
        case .surfaceParking:
            return "surface-parking"
        case .vacant:
            return "vacant"
        case .construction(let storeID, let assetID):
            return "construction:\(storeID.uuidString):\(assetID.rawValue)"
        case .playerFacility(let storeID, let assetID):
            return "facility:\(storeID.uuidString):\(assetID.rawValue)"
        case .displayParking(let storeID):
            return "display-parking:\(storeID.uuidString)"
        }
    }

    /// A grid-contained construction placeholder. Its foundation and frame
    /// are sized from the authoritative parcel bounds, so it cannot introduce
    /// the baked rotation or lot-edge mismatch of the legacy sprite cards.
    private func makeConstructionSiteNode(width: Float, depth: Float) -> SCNNode {
        let root = SCNNode()
        root.name = "construction-site"

        let usableWidth = max(12, width - 14)
        let usableDepth = max(12, depth - 14)
        let foundationHeight: Float = 0.7
        let frameHeight = min(12, max(7, min(usableWidth, usableDepth) * 0.18))
        let concrete = material(color: UIColor(red: 0.62, green: 0.64, blue: 0.64, alpha: 1))
        let steel = material(color: UIColor(red: 0.93, green: 0.48, blue: 0.12, alpha: 1))
        let timber = material(color: UIColor(red: 0.55, green: 0.34, blue: 0.17, alpha: 1))

        let foundation = SCNBox(
            width: CGFloat(usableWidth),
            height: CGFloat(foundationHeight),
            length: CGFloat(usableDepth),
            chamferRadius: 0.5
        )
        foundation.firstMaterial = concrete
        let foundationNode = SCNNode(geometry: foundation)
        foundationNode.position.y = foundationHeight / 2
        root.addChildNode(foundationNode)

        let columnInsetX = max(3, usableWidth / 2 - 3)
        let columnInsetZ = max(3, usableDepth / 2 - 3)
        for (x, z) in [
            (-columnInsetX, -columnInsetZ), (columnInsetX, -columnInsetZ),
            (-columnInsetX, columnInsetZ), (columnInsetX, columnInsetZ)
        ] {
            let column = SCNBox(width: 1.2, height: CGFloat(frameHeight), length: 1.2, chamferRadius: 0.15)
            column.firstMaterial = steel
            let columnNode = SCNNode(geometry: column)
            columnNode.position = SCNVector3(x, foundationHeight + frameHeight / 2, z)
            root.addChildNode(columnNode)
        }

        for z in [-columnInsetZ, columnInsetZ] {
            let beam = SCNBox(width: CGFloat(usableWidth - 4), height: 1.0, length: 1.0, chamferRadius: 0.12)
            beam.firstMaterial = steel
            let beamNode = SCNNode(geometry: beam)
            beamNode.position = SCNVector3(0, foundationHeight + frameHeight, z)
            root.addChildNode(beamNode)
        }
        for x in [-columnInsetX, columnInsetX] {
            let beam = SCNBox(width: 1.0, height: 1.0, length: CGFloat(usableDepth - 4), chamferRadius: 0.12)
            beam.firstMaterial = steel
            let beamNode = SCNNode(geometry: beam)
            beamNode.position = SCNVector3(x, foundationHeight + frameHeight, 0)
            root.addChildNode(beamNode)
        }

        let materials = SCNBox(width: 8, height: 1.8, length: 4, chamferRadius: 0.25)
        materials.firstMaterial = timber
        let materialsNode = SCNNode(geometry: materials)
        materialsNode.position = SCNVector3(0, foundationHeight + 0.9, usableDepth * 0.27)
        root.addChildNode(materialsNode)
        return root
    }

    // MARK: - Analysis layers and founding candidates

    private var isAnalysisModeApplied = false
    private var foundingMarkerNodes: [Int: SCNNode] = [:] {
        didSet { labelMode = nil }
    }
    private var foundingMarkerSignature = ""
    private var districtLabelNodes: [SCNNode] = []

    /// Buildings turn to ghosts while a heat-map layer is shown, so the
    /// coloured parcels underneath carry the picture.
    /// 色分けの間は建物を消し、色の範囲がそのまま見えるようにする。描く物が減るので、透かすより軽い。
    private func applyAnalysisMode(_ isOn: Bool) {
        let opacity: CGFloat = isOn ? 0 : 1
        if isOn != isAnalysisModeApplied {
            isAnalysisModeApplied = isOn
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.25
            staticObjectNodes.values.forEach { $0.opacity = opacity }
            vacantMarkerNodes.values.forEach { $0.opacity = opacity }
            SCNTransaction.commit()
        }
        // Store nodes are rebuilt at runtime; their labels stay fully opaque.
        for root in runtimeStoreNodes.values {
            for child in root.childNodes where child.name != "semantic-map-label" && child.name != "compact-store-label" {
                child.opacity = opacity
            }
        }
    }

    /// Before the first store exists, every vacant founding lot carries a
    /// bobbing pin and the best one is named, so "the glowing plots" in the
    /// guide are something the player can actually find.
    private func updateFoundingMarkers(game: GameEngine) {
        guard game.stores.isEmpty else {
            if !foundingMarkerNodes.isEmpty {
                for node in foundingMarkerNodes.values { removeFoundingMarker(node) }
                foundingMarkerNodes = [:]
                foundingMarkerSignature = ""
            }
            return
        }
        let signature = "\(game.turn)|\(game.plots.count)"
        guard signature != foundingMarkerSignature else { return }
        foundingMarkerSignature = signature
        for node in foundingMarkerNodes.values { removeFoundingMarker(node) }
        foundingMarkerNodes = [:]

        let recommendedID = game.recommendedFoundingPlot?.id
        for plot in game.foundingLots {
            guard let parcel = map.parcel(legacyPlotID: plot.id) else { continue }
            let bounds = map.metrics.worldBounds(of: parcel.rect, mapSize: map.size)
            var height: Float = 30
            if let object = map.objects.first(where: { $0.parcelID == parcel.id }) {
                let definition = CityAssetCatalog.definition(for: object.assetID)
                height = object.height * CityAssetScale.heightMultiplier(for: definition.category) + 16
            }
            let isRecommended = plot.id == recommendedID
            let root = SCNNode()
            root.name = "founding-marker:\(plot.id)"
            root.position = SCNVector3(bounds.center.x, height, bounds.center.z)
            let label = makeSemanticMapLabel(
                text: isRecommended ? "おすすめ候補" : "創業候補",
                iconName: isRecommended ? "hand.thumbsup.fill" : "mappin",
                color: isRecommended
                    ? UIColor(red: 0.93, green: 0.62, blue: 0.05, alpha: 1)
                    : UIColor(red: 0.24, green: 0.62, blue: 0.22, alpha: 1)
            )
            label.renderingOrder = isRecommended ? 170 : 130
            setInteractionMetadata(on: label, parcel: parcel)
            root.addChildNode(label)
            root.runAction(.repeatForever(.sequence([
                .moveBy(x: 0, y: 6, z: 0, duration: 0.55),
                .moveBy(x: 0, y: -6, z: 0, duration: 0.55)
            ])))
            foundingMarkerNodes[plot.id] = root
            scene.rootNode.addChildNode(root)
        }
    }

    private func removeFoundingMarker(_ node: SCNNode) {
        node.enumerateChildNodes { child, _ in
            self.interactionPlotIDs[ObjectIdentifier(child)] = nil
        }
        node.removeFromParentNode()
    }

    /// District names over the overview, hidden once the player zooms in.
    private func buildDistrictLabels() {
        for kind in DistrictKind.allCases {
            guard let center = map.worldCenter(of: kind) else { continue }
            let label = makeSemanticMapLabel(
                text: kind.name,
                iconName: kind.symbol,
                color: UIColor(red: 0.16, green: 0.30, blue: 0.52, alpha: 1)
            )
            label.renderingOrder = 100
            label.position = SCNVector3(center.x, 95, center.z)
            districtLabelNodes.append(label)
            scene.rootNode.addChildNode(label)
        }
    }

    private var controlFrames: [CGRect] = []
    private var waveCrests: [SCNNode] = []
    private var isCompetitionLayer = false

    private struct LabelMode: Equatable {
        let wide: Bool
        let overview: Bool
        let competition: Bool
    }
    private var labelMode: LabelMode?
    private var orderedLabels: [(label: SCNNode, priority: Int)] = []

    /// 札が指す場所。`worldPosition` には、重なりを避けて `pivot` でずらした分が入るので使わない。
    private func anchor(of label: SCNNode) -> SCNVector3 {
        label.parent?.convertPosition(label.position, to: nil) ?? label.position
    }

    private func rebuildLabelOrder(wide: Bool, overview: Bool) {
        var candidates: [(label: SCNNode, priority: Int)] = []
        func include(_ root: SCNNode, visible: Bool = true, priority: Int? = nil) {
            guard let label = root.childNode(withName: "semantic-map-label", recursively: false) else { return }
            if !visible && !label.isHidden { label.isHidden = true }
            if visible { candidates.append((label, priority ?? label.renderingOrder)) }
        }
        for root in runtimeStoreNodes.values {
            include(root, visible: !wide)
            if let compact = root.childNode(withName: "compact-store-label", recursively: false) {
                if !wide && !compact.isHidden { compact.isHidden = true }
                if wide { candidates.append((compact, compact.renderingOrder)) }
            }
        }
        let combinesJobs = wide && jobLabels.values.contains { $0.job.kind == .combined }
        for (job, label) in jobLabels.values {
            if job.kind == .proposals || (job.kind == .combined) == combinesJobs { candidates.append((label, label.renderingOrder)) }
            else if !label.isHidden { label.isHidden = true }
        }
        for root in foundingMarkerNodes.values { include(root) }
        if let auctionMarkerNode { include(auctionMarkerNode) }
        for root in competitorLabelNodes.values {
            include(root, visible: !wide || isCompetitionLayer, priority: isCompetitionLayer ? 155 : 110)
        }
        for label in districtLabelNodes {
            if !overview && !label.isHidden { label.isHidden = true }
            if overview { candidates.append((label, 100)) }
        }

        // Break ties geographically so dictionary ordering never causes flicker.
        candidates.sort {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            let a = self.anchor(of: $0.label), b = self.anchor(of: $1.label)
            return a.x == b.x ? a.z < b.z : a.x < b.x
        }
        orderedLabels = candidates
    }

    /// Project the billboard centres onto the two axes of the fixed isometric
    /// camera. Working in world units keeps the layout independent of display
    /// density and avoids reading a stale camera during animated zooms.
    private func layoutMapLabels() {
        visibleLabels.removeAll(keepingCapacity: true)
        let overview = currentZoomFactor > GridCameraZoom.scaleFactors[GridCameraZoom.defaultStep + 1] + 0.001
        let wide = currentZoomFactor > GridCameraZoom.scaleFactors[2] + 0.001
        let scale = cameraScale / (baseOrthographicScale * GridCameraZoom.baselineFactor) * (wide ? 0.82 : 0.93)
        let halfHeight = cameraScale
        let halfWidth = halfHeight * lastViewSize.width / max(1, lastViewSize.height)
        let mode = LabelMode(wide: wide, overview: overview, competition: isCompetitionLayer)
        if labelMode != mode {
            labelMode = mode
            rebuildLabelOrder(wide: wide, overview: overview)
        }
        let unitsPerPoint = 2 * halfHeight / max(1, lastViewSize.height)
        var occupied = controlFrames.map { frame in
            CGRect(x: frame.minX * unitsPerPoint - halfWidth,
                   y: frame.minY * unitsPerPoint - halfHeight,
                   width: frame.width * unitsPerPoint, height: frame.height * unitsPerPoint)
        }
        let jobNodes = Set(jobLabels.values.map { ObjectIdentifier($0.node) })
        let labelScale = scale
        for (label, priority) in orderedLabels {
            guard let plane = label.geometry as? SCNPlane else { continue }
            let district = priority == 100
            let isJob = jobNodes.contains(ObjectIdentifier(label))
            let scale = isJob ? labelScale * 0.9 : labelScale
            if district {
                let height: Float = wide ? 48 : 95
                if label.position.y != height { label.position.y = height }
            }
            let position = anchor(of: label)
            let dx = CGFloat(position.x - focusPoint.x), dz = CGFloat(position.z - focusPoint.z)
            let x = (dx - dz) / sqrt(2.0)
            let y = (dx + dz - 2 * CGFloat(position.y)) / sqrt(6.0)
            let w = plane.width * scale, h = plane.height * scale
            let bob: CGFloat = priority == 130 || priority == 170 ? 5 : 0
            if label.scale.x != Float(scale) {
                label.scale = SCNVector3(Float(scale), Float(scale), Float(scale))
            }
            var accepted = false
            // District names may float above their area. Tappable labels stay
            // anchored to the actual store, parcel or service.
            let offsets: [CGPoint] = district ? [
                .zero, CGPoint(x: w * 0.36, y: 0), CGPoint(x: -w * 0.36, y: 0),
                CGPoint(x: 0, y: -h * 1.3), CGPoint(x: w * 0.49, y: 0),
                CGPoint(x: w * 0.39, y: h * 1.3), CGPoint(x: 0, y: h * 1.3),
                CGPoint(x: 0, y: -h * 2.6)
            ] : isJob ? [1.3, 2.55, 3.8, 5.05, -1.3].map { CGPoint(x: 0, y: -h * $0) } : [.zero]
            for offset in offsets {
                let rect = CGRect(x: x + offset.x - w / 2, y: y + offset.y - h / 2, width: w, height: h)
                    .insetBy(dx: -h * 0.12, dy: -h * 0.10 - bob)
                guard abs(rect.midX) + rect.width / 2 <= halfWidth,
                      abs(rect.midY) + rect.height / 2 <= halfHeight,
                      !occupied.contains(where: { $0.intersects(rect) }) else { continue }
                if isJob { jobOffsets[ObjectIdentifier(label)] = offset }
                if district || isJob {
                    let tx = Float(-offset.x / scale), ty = Float(offset.y / scale)
                    if label.pivot.m41 != tx || label.pivot.m42 != ty {
                        label.pivot = SCNMatrix4MakeTranslation(tx, ty, 0)
                    }
                }
                occupied.append(rect)
                accepted = true
                if !district { visibleLabels.append(label) }
                break
            }
            if label.isHidden == accepted { label.isHidden = !accepted }
        }
    }

    private func makeSemanticMapLabel(text: String, iconName: String, color: UIColor) -> SCNNode {
        let baseFont = UIFont.systemFont(ofSize: 100, weight: .heavy)
        let font = baseFont.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 100) } ?? baseFont
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        let imageSize = CGSize(width: min(1680, textWidth + 230), height: 200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: imageSize, format: format)
        let image = renderer.image { context in
            // A solid game banner: coloured body with a dark lower lip, white
            // inner keyline and an icon medallion.
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            let dark = UIColor(red: red * 0.50, green: green * 0.50, blue: blue * 0.55, alpha: 1)
            let light = UIColor(
                red: red + (1 - red) * 0.30, green: green + (1 - green) * 0.30,
                blue: blue + (1 - blue) * 0.30, alpha: 1
            )
            let lipRect = CGRect(x: 6, y: 20, width: imageSize.width - 12, height: imageSize.height - 26)
            dark.setFill()
            UIBezierPath(roundedRect: lipRect, cornerRadius: 50).fill()
            let cardRect = CGRect(x: 6, y: 6, width: imageSize.width - 12, height: imageSize.height - 30)
            let card = UIBezierPath(roundedRect: cardRect, cornerRadius: 50)
            context.cgContext.saveGState()
            card.addClip()
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [light.cgColor, color.cgColor] as CFArray,
                locations: [0, 1]
            )!
            context.cgContext.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: cardRect.minY),
                end: CGPoint(x: 0, y: cardRect.maxY),
                options: []
            )
            context.cgContext.restoreGState()
            dark.setStroke()
            card.lineWidth = 8
            card.stroke()
            UIColor(white: 1, alpha: 0.45).setStroke()
            let keyline = UIBezierPath(roundedRect: cardRect.insetBy(dx: 9, dy: 9), cornerRadius: 42)
            keyline.lineWidth = 4
            keyline.stroke()

            let medallion = CGRect(x: 24, y: 22, width: 138, height: 138)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: medallion).fill()
            dark.setStroke()
            let ring = UIBezierPath(ovalIn: medallion)
            ring.lineWidth = 7
            ring.stroke()
            let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 78, weight: .black)
            if let symbol = UIImage(systemName: iconName, withConfiguration: symbolConfiguration)?
                .withTintColor(color, renderingMode: .alwaysOriginal) {
                let fit = min(84 / symbol.size.width, 84 / symbol.size.height)
                let size = CGSize(width: symbol.size.width * fit, height: symbol.size.height * fit)
                symbol.draw(in: CGRect(
                    x: medallion.midX - size.width / 2, y: medallion.midY - size.height / 2,
                    width: size.width, height: size.height
                ))
            }

            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            paragraph.alignment = .left
            let textRect = CGRect(x: 184, y: 28, width: imageSize.width - 220, height: 130)
            (text as NSString).draw(
                in: textRect.offsetBy(dx: 0, dy: 5),
                withAttributes: [.font: font, .foregroundColor: dark, .paragraphStyle: paragraph]
            )
            (text as NSString).draw(
                in: textRect,
                withAttributes: [.font: font, .foregroundColor: UIColor.white, .paragraphStyle: paragraph]
            )
        }

        let plane = SCNPlane(width: imageSize.width * 0.192, height: 38.4)
        let labelMaterial = SCNMaterial()
        labelMaterial.diffuse.contents = image
        labelMaterial.diffuse.mipFilter = .linear
        labelMaterial.lightingModel = .constant
        labelMaterial.isDoubleSided = true
        labelMaterial.transparencyMode = .aOne
        labelMaterial.readsFromDepthBuffer = false
        labelMaterial.writesToDepthBuffer = false
        plane.firstMaterial = labelMaterial

        let node = SCNNode(geometry: plane)
        node.name = "semantic-map-label"
        node.castsShadow = false
        node.renderingOrder = 120
        let billboard = SCNBillboardConstraint()
        billboard.influenceFactor = 1
        node.constraints = [billboard]
        return node
    }

    private func updateAssetLODVisibility() {
        // Fade subpixel wave detail before it turns into a repeating pattern.
        let crestOpacity = min(1, max(0, (0.44 - currentZoomFactor) / 0.26))
        for node in waveCrests where node.opacity != crestOpacity { node.opacity = crestOpacity }
        let visibility = CityAssetLODPolicy.visibility(zoomFactor: currentZoomFactor)
        guard visibility != appliedAssetLODVisibility else { return }
        appliedAssetLODVisibility = visibility
        for nodes in assetLODNodes.values {
            nodes.near.isHidden = !visibility.showsNearDetails
            nodes.props.isHidden = !visibility.showsProps
        }
    }

    private func registerAssetLODNodes(for root: SCNNode) {
        let visibility = CityAssetLODPolicy.visibility(zoomFactor: currentZoomFactor)
        var candidates = [root]
        root.enumerateChildNodes { node, _ in candidates.append(node) }
        for candidate in candidates {
            guard let near = candidate.childNode(
                withName: CityBuildingFactory.nearDetailNodeName,
                recursively: false
            ), let props = candidate.childNode(
                withName: CityBuildingFactory.propDetailNodeName,
                recursively: false
            ) else { continue }
            near.isHidden = !visibility.showsNearDetails
            props.isHidden = !visibility.showsProps
            assetLODNodes[ObjectIdentifier(candidate)] = (near, props)
        }
    }

    private func unregisterAssetLODNodes(for root: SCNNode) {
        assetLODNodes[ObjectIdentifier(root)] = nil
        root.enumerateChildNodes { node, _ in
            self.assetLODNodes[ObjectIdentifier(node)] = nil
        }
    }

    private func applyCamera(animated: Bool) {
        clampFocus()
        let cameraOffset = GridOrthographicCameraSpec.foundation.cameraOffset(
            groundDistance: max(900, Float(cameraScale)) * sqrt(2)
        )
        let changes = {
            let scale = self.cameraScale
            self.cameraNode.camera?.orthographicScale = scale
            CityDaylight.focus(self.sunNode, at: self.focusPoint, scale: scale)
            self.cameraNode.position = SCNVector3(
                self.focusPoint.x + cameraOffset.x,
                cameraOffset.y,
                self.focusPoint.z + cameraOffset.z
            )
            self.cameraNode.look(at: SCNVector3(self.focusPoint.x, 0, self.focusPoint.z))
        }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.22 : 0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        changes()
        SCNTransaction.commit()
        layoutMapLabels()
        sceneView?.setNeedsDisplay()
    }

    private func clampFocus() {
        // シートの上に選んだ区画を出す間は、街の端を越えて映してよい。閉じると元の位置に戻る。
        guard focusBeforeReveal == nil else { return }
        let clamped = GridCameraFocusPolicy.clampedFocus(
            GridWorldPoint(x: focusPoint.x, z: focusPoint.z),
            in: contentBounds,
            zoomFactor: Float(currentZoomFactor)
        )
        focusPoint.x = clamped.x
        focusPoint.z = clamped.z
        focusPoint.y = 0
    }

    private func setInteractionMetadata(on node: SCNNode, parcel: GridParcel) {
        if let plotID = parcel.legacyPlotID {
            interactionPlotIDs[ObjectIdentifier(node)] = plotID
            guard !(node.geometry is SCNPlane) else { return }
            node.categoryBitMask |= Self.selectionMask
            node.enumerateChildNodes { child, _ in
                if child.geometry != nil && !(child.geometry is SCNPlane) {
                    child.categoryBitMask |= Self.selectionMask
                }
            }
        }
    }

    private var materialCache: [String: SCNMaterial] = [:]

    private func material(color: UIColor) -> SCNMaterial {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let key = String(format: "color-%.3f-%.3f-%.3f-%.3f", red, green, blue, alpha)
        if let cached = materialCache[key] { return cached }
        let result = SCNMaterial()
        result.diffuse.contents = color
        result.lightingModel = .blinn
        result.shininess = 0.08
        result.isDoubleSided = false
        materialCache[key] = result
        return result
    }

    private func flatMaterial(named name: String, color: UIColor) -> SCNMaterial {
        if let cached = materialCache[name] { return cached }
        let result = SCNMaterial()
        result.diffuse.contents = color
        result.lightingModel = .constant
        materialCache[name] = result
        return result
    }

    private func texturedMaterial(
        named name: String,
        image: UIImage,
        lighting: SCNMaterial.LightingModel
    ) -> SCNMaterial {
        if let cached = materialCache[name] { return cached }
        let result = SCNMaterial()
        result.diffuse.contents = image
        result.diffuse.wrapS = .repeat
        result.diffuse.wrapT = .repeat
        result.diffuse.mipFilter = .linear
        result.lightingModel = lighting
        materialCache[name] = result
        return result
    }

    private func groundMaterial(for kind: GroundKind) -> SCNMaterial {
        switch kind {
        case .grass:
            return texturedMaterial(named: "ground-grass", image: CityGroundArt.grassTexture(), lighting: .lambert)
        case .park:
            return texturedMaterial(named: "ground-park", image: CityGroundArt.parkTexture(), lighting: .lambert)
        case .beach:
            return texturedMaterial(named: "ground-beach", image: CityGroundArt.sandTexture(), lighting: .lambert)
        case .plaza:
            return texturedMaterial(named: "ground-plaza", image: CityGroundArt.plazaTexture(), lighting: .lambert)
        case .water:
            let water = texturedMaterial(named: "ground-water", image: CityGroundArt.waterTexture(), lighting: .lambert)
            water.shaderModifiers = [.surface: CityLandscape.shallows]
            return water
        }
    }

    private func baseDistrictColor(_ district: DistrictKind) -> UIColor {
        // Lot aprons stay close to one warm neutral so the buildings, not the
        // ground checkerboard, carry the color of every district.
        switch district {
        case .downtown: UIColor(red: 0.76, green: 0.70, blue: 0.58, alpha: 1)
        case .station: UIColor(red: 0.75, green: 0.71, blue: 0.57, alpha: 1)
        case .emerging: UIColor(red: 0.63, green: 0.70, blue: 0.39, alpha: 1)
        case .suburb: UIColor(red: 0.60, green: 0.70, blue: 0.35, alpha: 1)
        case .industrial: UIColor(red: 0.69, green: 0.65, blue: 0.56, alpha: 1)
        case .highway: UIColor(red: 0.71, green: 0.67, blue: 0.49, alpha: 1)
        }
    }

    private func buildingColor(_ style: GridBuildingStyle) -> UIColor {
        switch style {
        case .generalResidential: UIColor(red: 0.81, green: 0.69, blue: 0.55, alpha: 1)
        case .luxuryResidential: UIColor(red: 0.83, green: 0.82, blue: 0.72, alpha: 1)
        case .commercial: UIColor(red: 0.55, green: 0.68, blue: 0.75, alpha: 1)
        case .industrial: UIColor(red: 0.54, green: 0.56, blue: 0.58, alpha: 1)
        case .downtown: UIColor(red: 0.63, green: 0.60, blue: 0.70, alpha: 1)
        case .roadside: UIColor(red: 0.72, green: 0.58, blue: 0.42, alpha: 1)
        case .parking: UIColor(red: 0.31, green: 0.34, blue: 0.35, alpha: 1)
        }
    }

    private static let selectedColor = UIColor(red: 0.92, green: 0.80, blue: 0.28, alpha: 1)
    private static let selectedEmission = UIColor(red: 0.20, green: 0.15, blue: 0.02, alpha: 1)

    private func parcelColor(
        parcel: GridParcel,
        plot: LandPlot?,
        layer: MapLayer,
        heat: Double?,
        isSelected: Bool
    ) -> UIColor {
        if isSelected { return Self.selectedColor }
        if let plot {
            switch plot.occupant {
            case .player:
                return UIColor(red: 0.15, green: 0.76, blue: 0.70, alpha: 1)
            case .competitor where layer == .normal || layer == .competition:
                return layer == .normal ? UIColor(red: 0.91, green: 0.46, blue: 0.22, alpha: 1) : UIColor(red: 0.16, green: 0.10, blue: 0.20, alpha: 1)
            case .competitor, .available, .unavailable:
                break
            }
        }
        guard plot != nil, layer != .normal else { return baseDistrictColor(parcel.district) }
        // 広告の届かない所は、範囲の端がはっきり見えるように色を抜く。
        guard let heat else { return UIColor(red: 0.66, green: 0.68, blue: 0.70, alpha: 1) }
        return MapHeat.color(heat)
    }

    /// 色分けの値。街の中でいちばん低い所を0、高い所を1にそろえて、違いがはっきり出るようにする。
    private func heatValues(
        game: GameEngine, layer: MapLayer, demandCategory: VehicleCategory, advertising: AdvertisingPreview?
    ) -> [Int: Double] {
        if layer == .normal { return [:] }
        if layer == .advertising {
            guard let advertising, let store = game.stores.first(where: { $0.id == advertising.storeID }) else { return [:] }
            return Dictionary(uniqueKeysWithValues: game.plots.compactMap { plot -> (Int, Double)? in
                let value = game.advertisingIntensity(at: plot.id, from: store.plotID, advertising: advertising.amount)
                return value > 0 ? (plot.id, value) : nil
            })
        }
        let values = game.plots.map { plot -> (Int, Double) in
            let value: Double = switch layer {
            case .normal, .advertising: 0
            case .population: Double(game.district(for: plot).population)
            case .demand: game.typicalWeeklyBuyers(in: plot.district)
            case .vehicleDemand: game.vehicleDemand(demandCategory, in: plot.district)
            case .price: Double(plot.price) / Double(max(1, plot.area))
            case .traffic: game.district(for: plot).trafficIndex * plot.traffic
            case .visibility: plot.visibility
            case .competition: Double(game.competitorCount(in: plot.district)) / max(1, game.typicalWeeklyBuyers(in: plot.district))
            case .growth: game.district(for: plot).growthRate
            case .profit: game.profitabilityScore(for: plot)
            }
            return (plot.id, value)
        }
        let numbers = values.map { $0.1 }
        guard let low = numbers.min(), let high = numbers.max() else { return [:] }
        return Dictionary(uniqueKeysWithValues: values.map { ($0.0, high > low ? ($0.1 - low) / (high - low) : 0.5) })
    }

    private func emissionColor(plot: LandPlot?, isSelected: Bool) -> UIColor {
        if isSelected { return Self.selectedEmission }
        // 創業前だけ、候補区画をほのかに光らせます。
        guard let plot, foundingMarkerNodes[plot.id] != nil else { return .black }
        return UIColor(red: 0.13, green: 0.17, blue: 0.02, alpha: 1)
    }
}

/// 色分けの色。地図と凡例で同じものを使う。青が低く、赤が高い。
enum MapHeat {
    private static let stops: [(red: Double, green: Double, blue: Double)] = [
        (0.05, 0.20, 0.86), (0.00, 0.62, 0.86), (0.98, 0.86, 0.08), (0.99, 0.46, 0.02), (0.86, 0.02, 0.06)
    ]
    static let legend = stops.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }

    static func color(_ value: Double) -> UIColor {
        let position = min(1, max(0, value)) * Double(stops.count - 1)
        let index = min(stops.count - 2, Int(position))
        func uiColor(_ stop: (red: Double, green: Double, blue: Double)) -> UIColor {
            UIColor(red: stop.red, green: stop.green, blue: stop.blue, alpha: 1)
        }
        return .interpolate(from: uiColor(stops[index]), to: uiColor(stops[index + 1]), amount: position - Double(index))
    }
}

private extension UIColor {
    static func interpolate(from: UIColor, to: UIColor, amount: Double) -> UIColor {
        var fromRed: CGFloat = 0
        var fromGreen: CGFloat = 0
        var fromBlue: CGFloat = 0
        var fromAlpha: CGFloat = 0
        var toRed: CGFloat = 0
        var toGreen: CGFloat = 0
        var toBlue: CGFloat = 0
        var toAlpha: CGFloat = 0
        from.getRed(&fromRed, green: &fromGreen, blue: &fromBlue, alpha: &fromAlpha)
        to.getRed(&toRed, green: &toGreen, blue: &toBlue, alpha: &toAlpha)
        let factor = CGFloat(min(1, max(0, amount)))
        return UIColor(
            red: fromRed + (toRed - fromRed) * factor,
            green: fromGreen + (toGreen - fromGreen) * factor,
            blue: fromBlue + (toBlue - fromBlue) * factor,
            alpha: fromAlpha + (toAlpha - fromAlpha) * factor
        )
    }
}
