import SceneKit
import SwiftUI

/// A close-up of the same authored asset used by the city, viewed from its street frontage.
struct StoreDetailSceneView: UIViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    let store: Store

    func makeUIView(context: Context) -> StoreDioramaView {
        StoreDioramaView(frame: .zero)
    }

    func updateUIView(_ view: StoreDioramaView, context: Context) {
        view.update(store: store, reduceMotion: reduceMotion, active: scenePhase == .active)
    }

    static func dismantleUIView(_ view: StoreDioramaView, coordinator: ()) {
        view.scene?.isPaused = true
        view.isPlaying = false
        view.scene = nil
    }
}

/// Coordinates are in the authored asset's south-facing frame (+z faces the road).
/// Both the paved paths and the actors consume these points, so resizing the view
/// or changing the camera cannot cause traffic to cut across the lot.
private struct StoreFrontage {
    let width: Float
    let depth: Float
    let entrance: SCNVector3
    let frontageOffset: Float

    init(type: StoreType, authored: Bool) {
        let footprint = CityAssetCatalog.definition(for: type.cityAssetID).footprint
        width = Float(footprint.width) * 20
        depth = Float(footprint.depth) * 20
        frontageOffset = type == .small ? (authored ? 1.2 : 0.4) : 2
        // Matches build_city_asset_library.py's shopfront / service-bay positions.
        if authored {
            switch type {
            case .small: entrance = SCNVector3(0, 1, 6.8)
            case .standard, .premium: entrance = SCNVector3(-3, 1, 6.8)
            case .roadside: entrance = SCNVector3(-9, 1, 7.3)
            case .service: entrance = SCNVector3(-width * 0.2064, 1, depth * 0.115 + 0.7)
            }
        } else if type == .service {
            entrance = SCNVector3(0, 1, depth * 0.09 + 0.3)
        } else {
            entrance = SCNVector3(-width * 0.10, 1, depth * (type == .small ? 0.04 : 0.02) + 1.7)
        }
    }

    var leftWalk: Float { -width / 2 - 5 }
    var gate: Float { width / 2 + 10 }
    var lotFront: Float { depth / 2 + 10 }
    var sidewalk: Float { lotFront + 3 }
    var lane: Float { lotFront + 11 }
    var streetEdge: Float { width / 2 + 32 }
    var parking: SCNVector3 { SCNVector3(gate, 0.75, depth * 0.18) }
    var walkway: [SCNVector3] {
        [SCNVector3(leftWalk, 1, sidewalk), SCNVector3(leftWalk, 1, entrance.z + frontageOffset),
         SCNVector3(entrance.x, 1, entrance.z + frontageOffset), entrance]
    }

    func pedestrianRoute(fromRight: Bool) -> StoreArrivalRoute {
        StoreArrivalRoute(points: [SCNVector3(fromRight ? gate - 7 : -streetEdge, 1, sidewalk)] + walkway, radius: 1.2)
    }

    var vehicleRoute: StoreArrivalRoute {
        StoreArrivalRoute(points: [SCNVector3(-streetEdge, 0.75, lane),
                                   SCNVector3(gate, 0.75, lane), parking], radius: 5)
    }
}

/// Rounds only the corners of the road-following polyline; it never interpolates
/// directly from the street to the destination. Distance sampling keeps speed even.
private struct StoreArrivalRoute {
    let points: [SCNVector3]
    let lengths: [Float]
    let distance: Float

    init(points waypoints: [SCNVector3], radius: Float) {
        var rounded = [waypoints[0]]
        for index in 1..<(waypoints.count - 1) {
            let previous = waypoints[index - 1], corner = waypoints[index], next = waypoints[index + 1]
            let incoming = Self.length(previous, corner), outgoing = Self.length(corner, next)
            let trim = min(radius, incoming * 0.4, outgoing * 0.4)
            let start = Self.mix(corner, previous, trim / max(0.001, incoming))
            let end = Self.mix(corner, next, trim / max(0.001, outgoing))
            rounded.append(start)
            for step in 1...16 {
                let t = Float(step) / 16
                rounded.append(Self.mix(Self.mix(start, corner, t), Self.mix(corner, end, t), t))
            }
        }
        rounded.append(waypoints[waypoints.count - 1])
        points = rounded
        lengths = zip(rounded, rounded.dropFirst()).map { Self.length($0, $1) }
        distance = lengths.reduce(0, +)
    }

    func sample(_ progress: Float) -> (position: SCNVector3, heading: Float) {
        var remaining = min(1, max(0, progress)) * distance
        for index in lengths.indices {
            let length = lengths[index]
            if remaining <= length || index == lengths.count - 1 {
                let a = points[index], b = points[index + 1]
                return (Self.mix(a, b, min(1, remaining / max(0.001, length))), -atan2(b.z - a.z, b.x - a.x))
            }
            remaining -= length
        }
        return (points[0], 0)
    }

    private static func mix(_ a: SCNVector3, _ b: SCNVector3, _ t: Float) -> SCNVector3 {
        SCNVector3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
    }

    private static func length(_ a: SCNVector3, _ b: SCNVector3) -> Float {
        hypot(b.x - a.x, b.z - a.z)
    }
}

@MainActor
final class StoreDioramaView: SCNView {
    private let factory = CityBuildingFactory(cellSize: 20)
    private let cameraNode = SCNNode()
    private var actors = SCNNode()
    private var layout: StoreFrontage?
    private var buildingSignature = ""
    private var trafficSignature = ""
    private var fitWidth: Double = 120
    private var fitHeight: Double = 100

    override init(frame: CGRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 30
        backgroundColor = UIColor(red: 0.77, green: 0.85, blue: 0.83, alpha: 1)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let aspect = Double(bounds.width / max(1, bounds.height))
        cameraNode.camera?.orthographicScale = max(fitHeight, fitWidth / max(0.1, aspect)) * 0.56
    }

    func update(store: Store, reduceMotion: Bool, active: Bool) {
        let signature = "\(store.type.rawValue)|\(store.isOperational)"
        if signature != buildingSignature {
            buildingSignature = signature
            trafficSignature = ""
            build(store: store)
        }
        let traffic = "\(store.buyerArrivalsThisWeek)|\(store.sellerArrivalsThisWeek)|\(store.trafficLevel)|\(reduceMotion)"
        if trafficSignature != traffic {
            trafficSignature = traffic
            populate(store: store, reduceMotion: reduceMotion)
        }
        accessibilityLabel = "\(store.type.name)の立体表示。歩道から店舗入口へ向かうお客様と、道路から来客用駐車場へ入る車。"
        scene?.isPaused = !active || reduceMotion
        isPlaying = active && !reduceMotion && !actors.childNodes.isEmpty
        setNeedsDisplay()
    }

    private func build(store: Store) {
        let scene = SCNScene()
        self.scene = scene
        let building = factory.makeAsset(id: store.type.cityAssetID, facing: .south, heightHint: store.type.cityAssetHeight)
        let layout = StoreFrontage(type: store.type, authored: building.childNode(withName: "authored-usdz", recursively: false) != nil)
        self.layout = layout
        if store.isOperational {
            scene.rootNode.addChildNode(building)
        } else {
            scene.rootNode.addChildNode(factory.makeConstructionSite(width: layout.width, depth: layout.depth))
        }
        actors = SCNNode()
        scene.rootNode.addChildNode(actors)

        let concrete = UIColor(red: 0.74, green: 0.73, blue: 0.66, alpha: 1)
        let asphalt = CityBuildingFactory.Paint.asphalt.color
        let extent = layout.streetEdge * 2
        box(scene.rootNode, width: extent + 12, height: 0.8, depth: layout.depth + 55,
            x: 0, y: -0.5, z: 15, color: CityBuildingFactory.Paint.lawn.color)
        box(scene.rootNode, width: layout.width + 34, height: 0.35, depth: layout.depth + 10,
            x: 2, y: 0, z: 5, color: asphalt)
        box(scene.rootNode, width: extent, height: 0.7, depth: 6,
            x: 0, y: 0.25, z: layout.sidewalk, color: concrete)
        box(scene.rootNode, width: extent, height: 0.3, depth: 18,
            x: 0, y: 0, z: layout.lane + 5, color: asphalt)
        for x in stride(from: -layout.streetEdge, through: layout.streetEdge, by: 10) {
            box(scene.rootNode, width: 5, height: 0.04, depth: 0.3,
                x: x, y: 0.19, z: layout.lane + 5, color: .white)
        }
        // The driveway crosses the sidewalk only at its dropped curb.
        box(scene.rootNode, width: 9, height: 0.08, depth: layout.lane - layout.parking.z,
            x: layout.gate, y: 0.66, z: (layout.lane + layout.parking.z) / 2, color: asphalt)
        pave(layout.walkway, width: 1.8, color: UIColor(red: 0.88, green: 0.81, blue: 0.65, alpha: 1))
        for side: Float in [-1, 1] {
            box(scene.rootNode, width: 0.18, height: 0.04, depth: 8,
                x: layout.gate + side * 3, y: 0.73, z: layout.parking.z, color: .white)
        }
        box(scene.rootNode, width: 6, height: 0.04, depth: 0.18,
            x: layout.gate, y: 0.73, z: layout.parking.z - 4, color: .white)
        sign("P", x: layout.gate + 4, z: layout.parking.z - 4)
        sign("入口", x: layout.leftWalk - 2, z: layout.lotFront)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 380
        ambient.light?.color = UIColor(red: 0.74, green: 0.84, blue: 0.94, alpha: 1)
        scene.rootNode.addChildNode(ambient)
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1050
        sun.light?.color = UIColor(red: 1, green: 0.94, blue: 0.82, alpha: 1)
        sun.light?.castsShadow = true
        sun.light?.shadowRadius = 4
        sun.light?.shadowMapSize = CGSize(width: 1024, height: 1024)
        sun.light?.shadowColor = UIColor.black.withAlphaComponent(0.24)
        sun.position = SCNVector3(-80, 140, 90)
        sun.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(sun)
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.usesOrthographicProjection = true
        cameraNode.camera?.zFar = 1000
        cameraNode.camera?.wantsHDR = false
        let target = SCNVector3(0, 3, 11)
        cameraNode.position = SCNVector3(75, 100, 155)
        cameraNode.look(at: target)
        scene.rootNode.addChildNode(cameraNode)
        pointOfView = cameraNode
        // Fit every corner of the lot and building in camera space, allowing room
        // for the status overlays and for narrow or wide device layouts.
        let inverse = cameraNode.simdWorldTransform.inverse
        var xs: [Float] = [], ys: [Float] = []
        for x in [-layout.streetEdge, layout.streetEdge] {
            for z in [-layout.depth / 2, layout.lane + 14] {
                for y: Float in [0, max(20, building.boundingBox.max.y)] {
                    let p = inverse * SIMD4<Float>(x, y, z, 1)
                    xs.append(abs(p.x)); ys.append(abs(p.y))
                }
            }
        }
        fitWidth = Double(xs.max() ?? 60) * 2
        fitHeight = Double(ys.max() ?? 50) * 2
        setNeedsLayout()
    }

    private func populate(store: Store, reduceMotion: Bool) {
        actors.childNodes.forEach { $0.removeFromParentNode() }
        guard store.isOperational, let layout else { return }
        let count = min(5, max(0, store.buyerArrivalsThisWeek))
        let colors: [UIColor] = [.systemOrange, .systemTeal, .systemBlue, .systemYellow, .white]
        for index in 0..<count {
            let person = makePerson(color: colors[index])
            actors.addChildNode(person)
            animate(person, route: layout.pedestrianRoute(fromRight: index.isMultiple(of: 2)),
                    speed: 4, delay: Double(index) * 3.7, parked: 0, reduceMotion: reduceMotion,
                    staticProgress: Float(index + 1) / Float(count + 2))
        }
        // One reserved arrival bay: a second car cannot materialize inside an
        // occupied space. Demand changes the pause between visits, not car speed.
        if store.sellerArrivalsThisWeek > 0 {
            let car = factory.makeStreetVehicle(variant: 2)
            car.scale = SCNVector3(0.42, 0.42, 0.42)
            actors.addChildNode(car)
            animate(car, route: layout.vehicleRoute, speed: 8, delay: 0,
                    parked: 3, reduceMotion: reduceMotion, staticProgress: 0.43,
                    interval: store.sellerArrivalsThisWeek > 3 ? 2 : 8)
        }
    }

    private func animate(_ node: SCNNode, route: StoreArrivalRoute, speed: Float, delay: Double,
                         parked: Double, reduceMotion: Bool, staticProgress: Float, interval: Double = 2) {
        let initial = route.sample(reduceMotion ? staticProgress : 0)
        node.position = initial.position
        node.eulerAngles.y = initial.heading
        guard !reduceMotion else { return }
        node.opacity = 0
        let duration = Double(route.distance / speed)
        let move = SCNAction.customAction(duration: duration) { actor, elapsed in
            let progress = Float(elapsed) / Float(duration)
            let sample = route.sample(progress)
            actor.position = sample.position
            actor.eulerAngles.y = sample.heading
            actor.opacity = CGFloat(min(1, progress * 15))
            if parked == 0 {
                // Hide only at the doorway, after traversing the frontage path.
                actor.opacity *= CGFloat(min(1, (1 - progress) * 35))
                if let body = actor.childNode(withName: "walking-body", recursively: false) {
                    body.position.y = abs(sin(Float(elapsed) * 9)) * 0.13
                }
            }
        }
        let cycle = SCNAction.sequence([move, .wait(duration: parked), .fadeOut(duration: 0.35),
                                        .wait(duration: interval)])
        node.runAction(.sequence([.wait(duration: delay), .repeatForever(cycle)]))
    }

    private func makePerson(color: UIColor) -> SCNNode {
        let root = SCNNode(), body = SCNNode()
        body.name = "walking-body"
        root.addChildNode(body)
        box(body, width: 0.8, height: 1.2, depth: 1.05, x: 0, y: 1.45, z: 0, color: color)
        let head = SCNNode(geometry: SCNSphere(radius: 0.42))
        head.geometry?.firstMaterial?.diffuse.contents = UIColor(red: 0.85, green: 0.63, blue: 0.44, alpha: 1)
        head.position.y = 2.5
        body.addChildNode(head)
        for z: Float in [-0.3, 0.3] {
            box(body, width: 0.4, height: 0.9, depth: 0.32, x: 0, y: 0.45, z: z, color: .darkGray)
        }
        return root
    }

    private func pave(_ points: [SCNVector3], width: Float, color: UIColor) {
        guard let scene else { return }
        for (a, b) in zip(points, points.dropFirst()) {
            box(scene.rootNode, width: abs(b.x - a.x) + width, height: 0.08,
                depth: abs(b.z - a.z) + width, x: (a.x + b.x) / 2,
                y: 0.84, z: (a.z + b.z) / 2, color: color)
        }
    }

    private func sign(_ title: String, x: Float, z: Float) {
        guard let scene else { return }
        box(scene.rootNode, width: 0.3, height: 4, depth: 0.3, x: x, y: 2, z: z, color: .white)
        box(scene.rootNode, width: 3.7, height: 2.4, depth: 0.3, x: x, y: 4, z: z, color: CityBuildingFactory.Paint.brandBlue.color)
        let text = SCNText(string: title, extrusionDepth: 0.01)
        text.font = .boldSystemFont(ofSize: 1.4)
        text.flatness = 0.2
        text.firstMaterial?.diffuse.contents = UIColor.white
        let label = SCNNode(geometry: text)
        label.position = SCNVector3(x - (text.boundingBox.max.x - text.boundingBox.min.x) / 2, 3.3, z + 0.18)
        scene.rootNode.addChildNode(label)
    }

    private func box(_ parent: SCNNode, width: Float, height: Float, depth: Float,
                     x: Float, y: Float, z: Float, color: UIColor) {
        let geometry = SCNBox(width: CGFloat(width), height: CGFloat(height), length: CGFloat(depth), chamferRadius: 0)
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.lightingModel = .physicallyBased
        material.roughness.contents = 0.85
        geometry.firstMaterial = material
        let node = SCNNode(geometry: geometry)
        node.position = SCNVector3(x, y, z)
        parent.addChildNode(node)
    }
}
