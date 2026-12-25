import SceneKit
import UIKit

/// Procedural building factory for the isometric city.
///
/// Buildings are assembled from an explicit architectural grammar rather than
/// from stacked cuboids. Every mass is a *base course + body + cornice*, every
/// pitched roof is a solid with real eave thickness and an overhang, and every
/// street-facing elevation carries baked artwork with sills, awnings and
/// signage. Combined with the shading in `CityArtDirection`, this is what
/// separates a toy-diorama silhouette from a pile of coloured boxes.
///
/// Contract shared with tests and the scene controller:
/// - assets stay inside their oriented grid footprint and below their
///   selection volume, grounded at y = 0
/// - at most 64 geometry nodes per asset, 24 per lot infill
/// - geometries and materials are cached and reused between builds
/// - `nearDetailNodeName` / `propDetailNodeName` children gate zoom detail
@MainActor
final class CityBuildingFactory {
    static let nearDetailNodeName = "near-details"
    static let propDetailNodeName = "prop-details"
    static let vehicleScale: Float = 2

    typealias Paint = CityPalette

    private let cellSize: Float
    private var assetTemplates: [String: SCNNode] = [:]
    private var infillTemplates: [String: SCNNode] = [:]
    private var geometries: [String: SCNGeometry] = [:]

    init(cellSize: Float) {
        self.cellSize = cellSize
    }

    // MARK: - Public API

    func makeAsset(
        id: CityAssetID,
        facing: CardinalDirection,
        heightHint: Float? = nil
    ) -> SCNNode {
        let definition = CityAssetCatalog.definition(for: id)
        let height = heightHint ?? definition.nominalHeight
        let key = "\(id.rawValue)|\(facing.rawValue)|\(Int((height * 10).rounded()))"
        if let template = assetTemplates[key] { return template.clone() }

        // Orthographic 2.5D strongly flattens vertical scale, so the catalog
        // and the renderer share one explicit exaggeration policy.
        let visualHeight = height * CityAssetScale.heightMultiplier(for: definition.category)
        let footprint = definition.footprint
        let context = BuildContext(
            width: Float(footprint.width) * cellSize,
            depth: Float(footprint.depth) * cellSize,
            height: visualHeight
        )
        let built = SCNNode()
        built.name = "asset:\(id.rawValue)"
        let near = SCNNode()
        near.name = Self.nearDetailNodeName
        let props = SCNNode()
        props.name = Self.propDetailNodeName
        let parts = AssetParts(root: built, near: near, props: props, context: context)

        addFootprintPlinth(to: built, context: context, category: definition.category)
        build(id: id, context: context, into: parts)
        built.addChildNode(near)
        built.addChildNode(props)
        CityOutline.wrapMajorMasses(of: built)
        Self.ground(built)
        built.eulerAngles.y = Self.rotation(for: facing, from: definition.frontDirection)

        assetTemplates[key] = built
        return built.clone()
    }

    func makeLotInfill(
        category: CityAssetCategory,
        facing: CardinalDirection,
        width: Float,
        depth: Float
    ) -> SCNNode {
        let key = "\(category.rawValue)|\(facing.rawValue)|\(Int(width))x\(Int(depth))"
        if let template = infillTemplates[key] { return template.clone() }

        let node = SCNNode()
        node.name = "lot-infill:\(category.rawValue)"
        let near = SCNNode()
        near.name = Self.nearDetailNodeName
        let props = SCNNode()
        props.name = Self.propDetailNodeName
        buildInfill(
            category: category,
            width: width,
            depth: depth,
            root: node,
            near: near,
            props: props
        )
        node.addChildNode(near)
        node.addChildNode(props)
        node.eulerAngles.y = Self.rotation(for: facing, from: .south)

        infillTemplates[key] = node
        return node.clone()
    }

    /// SceneKit's chamfered `SCNBox` tessellation reaches a fraction of a unit
    /// past its nominal size, so a mass authored to sit on y = 0 can end up a
    /// hair below it. Placement and hit testing treat the asset's bounding box
    /// as the grid contract, so the finished asset is nudged back onto the
    /// ground plane rather than every call site being asked to leave slack.
    private static func ground(_ asset: SCNNode) {
        let sink = -asset.boundingBox.min.y
        guard sink > 0.0001 else { return }
        for child in asset.childNodes {
            child.position.y += sink
        }
    }

    private static func rotation(
        for facing: CardinalDirection,
        from front: CardinalDirection
    ) -> Float {
        func index(_ direction: CardinalDirection) -> Int {
            switch direction {
            case .south: 0
            case .east: 1
            case .north: 2
            case .west: 3
            }
        }
        let turns = (index(facing) - index(front) + 4) % 4
        return Float(turns) * .pi / 2
    }

    // MARK: - Build plumbing

    private struct BuildContext {
        let width: Float
        let depth: Float
        let height: Float

        var halfWidth: Float { width / 2 }
        var halfDepth: Float { depth / 2 }
        /// Everything decorative stays inside this inset so the footprint
        /// plinth remains the outermost geometry at every rotation.
        var innerHalfWidth: Float { max(1, width / 2 - 1.4) }
        var innerHalfDepth: Float { max(1, depth / 2 - 1.4) }
    }

    private struct AssetParts {
        let root: SCNNode
        let near: SCNNode
        let props: SCNNode
        let context: BuildContext
    }

    /// One architectural volume: an optional darker base course, the body
    /// itself, and an optional cornice band that caps it. Three cheap nodes
    /// give a mass a top, a middle and a bottom, which is most of what makes
    /// it read as a building instead of a block.
    private struct Mass {
        var x: Float = 0
        var z: Float = 0
        var width: Float
        var depth: Float
        var height: Float
        var wall: Paint
        var style: CityFacadeArt.Style
        var base: Paint? = .wallStone
        var cornice: Paint?
        var chamfer: Float = 1.0
        var shadow: Bool = true
    }

    /// A thin exact-size base makes the grid contract visible. Its outer edge
    /// follows the authored footprint after rotation; everything decorative
    /// stays inside it.
    private func addFootprintPlinth(
        to root: SCNNode,
        context: BuildContext,
        category: CityAssetCategory
    ) {
        let surface: Paint = switch category {
        case .generalResidential, .luxuryResidential: .lawn
        case .commercial, .highway, .parking, .playerFacility: .asphalt
        case .industrial, .downtown: .concretePad
        }
        let kerb = SCNNode(geometry: box(
            width: context.width,
            height: 0.26,
            depth: context.depth,
            chamfer: 0.7,
            paint: .concretePad
        ))
        kerb.name = "footprint-edge"
        kerb.position.y = 0.13
        root.addChildNode(kerb)

        let top = SCNNode(geometry: box(
            width: max(0.1, context.width - 1.6),
            height: 0.12,
            depth: max(0.1, context.depth - 1.6),
            chamfer: 0.5,
            paint: surface
        ))
        top.name = "footprint-surface"
        top.position.y = 0.29
        root.addChildNode(top)
    }

    private func build(id: CityAssetID, context c: BuildContext, into p: AssetParts) {
        switch id {
        case .residentialCottage: buildCottages(c, p, variant: .cottage)
        case .residentialGable: buildCottages(c, p, variant: .gable)
        case .residentialFlat: buildModernHomes(c, p)
        case .residentialTwin: buildCottages(c, p, variant: .row)
        case .residentialApartment: buildApartment(c, p)
        case .luxuryCourtyard: buildVilla(c, p, kind: .courtyard)
        case .luxuryGarage: buildVilla(c, p, kind: .garage)
        case .luxuryPool: buildVilla(c, p, kind: .pool)
        case .luxuryTerrace: buildVilla(c, p, kind: .terrace)
        case .commercialAutoDealer: buildDealership(c, p, brand: .brandOrange, tier: 1, player: false)
        case .commercialGasStation: buildGasStation(c, p)
        case .commercialConvenience: buildConvenience(c, p)
        case .commercialRestaurant: buildRestaurant(c, p)
        case .commercialShopping: buildShoppingCentre(c, p, large: false)
        case .commercialRoadside: buildRoadsideRetail(c, p)
        case .commercialRegionalMall: buildShoppingCentre(c, p, large: true)
        case .industrialFactory: buildFactory(c, p)
        case .industrialWarehouse: buildWarehouse(c, p, loading: false)
        case .industrialLoadingWarehouse: buildWarehouse(c, p, loading: true)
        case .industrialTankWorks: buildTankWorks(c, p)
        case .industrialSmokestack: buildPowerPlant(c, p)
        case .downtownMixedUse: buildTower(c, p, kind: .mixedUse)
        case .downtownOffice: buildTower(c, p, kind: .office)
        case .downtownApartment: buildTower(c, p, kind: .apartment)
        case .downtownParkingStructure: buildParkingStructure(c, p)
        case .downtownCornerBlock: buildTower(c, p, kind: .cornerBlock)
        case .downtownOfficePlaza: buildTower(c, p, kind: .plaza)
        case .downtownTwinTower: buildTower(c, p, kind: .twin)
        case .downtownResidentialTower: buildTower(c, p, kind: .apartment)
        case .highwayLogistics: buildLogistics(c, p, player: false)
        case .highwayBigBox: buildBigBox(c, p)
        case .highwayMotorHotel: buildMotorHotel(c, p)
        case .surfaceParking: buildSurfaceParking(c, p, player: false)
        case .playerSmallDealer: buildDealership(c, p, brand: .brandBlue, tier: 0, player: true)
        case .playerMediumDealer: buildDealership(c, p, brand: .brandBlue, tier: 1, player: true)
        case .playerLargeDealer: buildDealership(c, p, brand: .brandBlue, tier: 2, player: true)
        case .playerDisplayParking: buildSurfaceParking(c, p, player: true)
        case .playerServiceWorkshop: buildWorkshop(c, p, body: false)
        case .playerBodyShop: buildWorkshop(c, p, body: true)
        case .playerCarWash: buildCarWash(c, p)
        case .playerVehicleYard: buildVehicleYard(c, p)
        case .playerOffice: buildPlayerOffice(c, p)
        case .playerPartsWarehouse: buildPartsWarehouse(c, p)
        case .playerAuctionHouse: buildAuctionHouse(c, p)
        case .playerLogisticsCenter: buildLogistics(c, p, player: true)
        case .playerHeadquarters: buildHeadquarters(c, p)
        }
    }

    // MARK: - Massing grammar

    /// Adds a mass and returns the Y its roof should start at.
    @discardableResult
    private func addMass(_ mass: Mass, to parts: AssetParts) -> Float {
        let limit = parts.context
        let width = min(mass.width, limit.innerHalfWidth * 2 - 3.6)
        let depth = min(mass.depth, limit.innerHalfDepth * 2 - 3.6)

        if mass.shadow {
            addContactShadow(to: parts, x: mass.x, z: mass.z, width: width + 7, depth: depth + 7)
        }

        var floorY: Float = 0
        if let base = mass.base {
            let baseHeight = min(2.4, max(0.9, mass.height * 0.07))
            let course = SCNNode(geometry: box(
                width: width + 1.5,
                height: baseHeight,
                depth: depth + 1.5,
                chamfer: 0.45,
                paint: base
            ))
            course.position = SCNVector3(mass.x, baseHeight / 2, mass.z)
            parts.root.addChildNode(course)
            floorY = baseHeight * 0.86
        }

        let bodyHeight = max(1.0, mass.height - floorY)
        let body = SCNNode(geometry: facadeBox(
            width: width,
            height: bodyHeight,
            depth: depth,
            chamfer: mass.chamfer,
            wall: mass.wall,
            style: mass.style
        ))
        body.position = SCNVector3(mass.x, floorY + bodyHeight / 2, mass.z)
        parts.root.addChildNode(body)

        var top = mass.height
        if let cornice = mass.cornice {
            let corniceHeight: Float = 1.5
            let band = SCNNode(geometry: box(
                width: width + 1.7,
                height: corniceHeight,
                depth: depth + 1.7,
                chamfer: 0.4,
                paint: cornice
            ))
            band.position = SCNVector3(mass.x, top + corniceHeight / 2 - 0.2, mass.z)
            parts.root.addChildNode(band)
            top += corniceHeight - 0.2
        }
        return top
    }

    private enum Pitch { case hip, gable, shed, barrel }

    /// Pitched cap with a real eave board and overhang. `topY` is the top of
    /// the mass it sits on.
    private func addPitchedRoof(
        to parts: AssetParts,
        x: Float,
        z: Float,
        width: Float,
        depth: Float,
        topY: Float,
        rise: Float,
        overhang: Float = 1.8,
        paint: Paint,
        pitch: Pitch,
        ridgeCap: Bool = true
    ) {
        let limit = parts.context
        let roofWidth = min(width + overhang * 2, limit.innerHalfWidth * 2)
        let roofDepth = min(depth + overhang * 2, limit.innerHalfDepth * 2)
        let geometry: SCNGeometry = switch pitch {
        case .hip: hipRoof(width: roofWidth, depth: roofDepth, rise: rise, paint: paint)
        case .gable: gableRoof(width: roofWidth, depth: roofDepth, rise: rise, paint: paint)
        case .shed: shedRoof(width: roofWidth, depth: roofDepth, rise: rise, paint: paint)
        case .barrel: barrelRoof(width: roofWidth, depth: roofDepth, rise: rise, paint: paint)
        }
        let node = SCNNode(geometry: geometry)
        // Named for the visual-invariant test: traditional low-rise assets
        // must carry a faceted roof mesh rather than a box slab.
        node.name = "hipped-roof"
        node.position = SCNVector3(x, topY, z)
        parts.root.addChildNode(node)

        guard ridgeCap, pitch == .hip || pitch == .gable else { return }
        let capWidth = pitch == .gable
            ? roofWidth + 0.6
            : max(1.6, roofWidth - roofDepth) + 1.6
        let cap = SCNNode(geometry: box(
            width: min(capWidth, limit.innerHalfWidth * 2),
            height: 0.8,
            depth: 1.3,
            chamfer: 0.35,
            paint: .wallStone
        ))
        cap.position = SCNVector3(x, topY + Self.eaveThickness + rise - 0.1, z)
        parts.near.addChildNode(cap)
    }

    /// Flat roof treatment: parapet ring plus rooftop clutter under LOD.
    private func addFlatRoof(
        to parts: AssetParts,
        x: Float,
        z: Float,
        width: Float,
        depth: Float,
        topY: Float,
        parapet: Paint,
        clutter: Bool = true
    ) {
        let limit = parts.context
        let ringWidth = min(width + 1.4, limit.innerHalfWidth * 2)
        let ringDepth = min(depth + 1.4, limit.innerHalfDepth * 2)
        let ring = SCNNode(geometry: box(
            width: ringWidth, height: 1.7, depth: ringDepth, chamfer: 0.35, paint: parapet
        ))
        ring.position = SCNVector3(x, topY + 0.85, z)
        parts.root.addChildNode(ring)

        let deck = SCNNode(geometry: box(
            width: max(1, width - 1.4), height: 0.5, depth: max(1, depth - 1.4),
            chamfer: 0.2, paint: .roofCharcoal
        ))
        deck.position = SCNVector3(x, topY + 1.0, z)
        parts.near.addChildNode(deck)

        guard clutter else { return }
        let unit = SCNNode(geometry: box(
            width: min(6, max(1.5, width * 0.24)), height: 2.0,
            depth: min(5, max(1.5, depth * 0.22)),
            chamfer: 0.35, paint: .metalLight
        ))
        unit.position = SCNVector3(x - width * 0.20, topY + 2.2, z - depth * 0.14)
        parts.props.addChildNode(unit)

        let tank = SCNNode(geometry: cylinder(
            radius: min(2.2, max(0.8, width * 0.09)), height: 2.8, paint: .wallStone
        ))
        tank.position = SCNVector3(x + width * 0.22, topY + 2.6, z + depth * 0.12)
        parts.props.addChildNode(tank)
    }

    // MARK: - Residential

    private enum HouseVariant { case cottage, gable, row }

    /// A suburb parcel reads as a small neighbourhood corner: a main house
    /// facing the street, a secondary house behind it, planting and a car.
    private func buildCottages(_ c: BuildContext, _ p: AssetParts, variant: HouseVariant) {
        let palettes: [(wall: Paint, roof: Paint)] = switch variant {
        case .cottage: [(.wallCream, .roofTerracotta), (.wallSage, .roofRed)]
        case .gable: [(.wallIvory, .roofRed), (.wallSand, .roofForest)]
        case .row: [(.wallIvory, .roofOcean), (.wallCream, .roofOcean), (.wallSand, .roofNavy)]
        }
        let pitch: Pitch = variant == .gable ? .gable : .hip
        let houseHeight = c.height * 0.50

        if variant == .row {
            // Three narrow townhouses sharing one eave line.
            let unitWidth = c.width * 0.21
            for (index, palette) in palettes.enumerated() {
                let offset = Float(index - 1) * (unitWidth + 3.0)
                let top = addMass(Mass(
                    x: offset, z: c.depth * 0.06,
                    width: unitWidth, depth: c.depth * 0.30,
                    height: houseHeight * (index == 1 ? 1.08 : 1.0),
                    wall: palette.wall, style: .cottage(storeys: 2),
                    base: .wallStone, shadow: index == 1
                ), to: p)
                addPitchedRoof(
                    to: p, x: offset, z: c.depth * 0.06,
                    width: unitWidth, depth: c.depth * 0.30, topY: top,
                    rise: houseHeight * 0.44, overhang: 1.2,
                    paint: palette.roof, pitch: .gable, ridgeCap: index == 1
                )
            }
            addHedge(to: p.near, width: c.width * 0.70, x: 0, z: c.depth * 0.34)
            addTree(to: p.props, x: -c.width * 0.34, z: -c.depth * 0.28, scale: 1.0)
            addTree(to: p.props, x: c.width * 0.32, z: -c.depth * 0.24, scale: 0.85)
            addCar(to: p.props, x: c.width * 0.12, z: c.depth * 0.36, paint: .wallSlate, rotated: false)
            return
        }

        let main = palettes[0]
        let mainTop = addMass(Mass(
            x: -c.width * 0.17, z: c.depth * 0.12,
            width: c.width * 0.38, depth: c.depth * 0.30,
            height: houseHeight,
            wall: main.wall, style: .cottage(storeys: 2),
            base: .wallStone
        ), to: p)
        addPitchedRoof(
            to: p, x: -c.width * 0.17, z: c.depth * 0.12,
            width: c.width * 0.38, depth: c.depth * 0.30, topY: mainTop,
            rise: houseHeight * 0.54, paint: main.roof, pitch: pitch
        )
        addDormer(
            to: p.near, x: -c.width * 0.17, z: c.depth * 0.12 + c.depth * 0.13,
            y: mainTop + houseHeight * 0.20, paint: main.roof
        )
        addChimney(to: p.near, x: -c.width * 0.28, z: c.depth * 0.02, top: mainTop + houseHeight * 0.60)

        let annex = palettes[1]
        let annexTop = addMass(Mass(
            x: c.width * 0.23, z: -c.depth * 0.19,
            width: c.width * 0.30, depth: c.depth * 0.26,
            height: houseHeight * 0.84,
            wall: annex.wall, style: .cottage(storeys: 1),
            base: .wallStone, shadow: false
        ), to: p)
        addPitchedRoof(
            to: p, x: c.width * 0.23, z: -c.depth * 0.19,
            width: c.width * 0.30, depth: c.depth * 0.26, topY: annexTop,
            rise: houseHeight * 0.46, paint: annex.roof, pitch: pitch, ridgeCap: false
        )

        addGardenPath(to: p.near, x: -c.width * 0.17, z: c.depth * 0.34, width: c.width * 0.10, depth: c.depth * 0.16)
        addHedge(to: p.near, width: c.width * 0.40, x: c.width * 0.18, z: c.depth * 0.38)
        addTree(to: p.props, x: c.width * 0.34, z: c.depth * 0.28, scale: 1.05)
        addTree(to: p.props, x: -c.width * 0.36, z: -c.depth * 0.14, scale: 0.82)
        addCar(to: p.props, x: c.width * 0.00, z: c.depth * 0.36, paint: .roofOcean, rotated: false)
    }

    /// Two flat-roofed contemporary homes with deep parapets and a shared court.
    private func buildModernHomes(_ c: BuildContext, _ p: AssetParts) {
        let plan: [(Float, Float, Float, Float, Float, Paint)] = [
            (-c.width * 0.19, c.depth * 0.12, c.width * 0.36, c.depth * 0.30, c.height * 0.64, .wallIvory),
            (c.width * 0.23, -c.depth * 0.20, c.width * 0.30, c.depth * 0.26, c.height * 0.48, .wallSand)
        ]
        for (index, item) in plan.enumerated() {
            let (x, z, width, depth, height, wall) = item
            let top = addMass(Mass(
                x: x, z: z, width: width, depth: depth, height: height,
                wall: wall, style: .punched(floors: 2, columns: 4, balconies: false),
                base: .wallStone, chamfer: 0.7, shadow: index == 0
            ), to: p)
            addFlatRoof(
                to: p, x: x, z: z, width: width, depth: depth,
                topY: top, parapet: .wallCharcoal, clutter: index == 0
            )
            let glazing = SCNNode(geometry: box(
                width: width * 0.64, height: height * 0.32, depth: 0.9,
                chamfer: 0.25, paint: .glassDeep
            ))
            glazing.position = SCNVector3(x, height * 0.40, z + depth / 2 + 0.2)
            p.near.addChildNode(glazing)
        }
        addGardenPath(to: p.near, x: 0, z: c.depth * 0.34, width: c.width * 0.42, depth: c.depth * 0.12)
        addTree(to: p.props, x: -c.width * 0.36, z: -c.depth * 0.30, scale: 0.95)
        addCar(to: p.props, x: c.width * 0.02, z: c.depth * 0.36, paint: .roofCharcoal, rotated: false)
    }

    private func buildApartment(_ c: BuildContext, _ p: AssetParts) {
        let width = c.width * 0.64
        let depth = c.depth * 0.34
        let height = c.height * 0.86
        let floors = max(3, Int((height / 5.4).rounded()))
        let top = addMass(Mass(
            x: -c.width * 0.05, z: c.depth * 0.06,
            width: width, depth: depth, height: height,
            wall: .wallCream, style: .punched(floors: floors, columns: 6, balconies: true),
            base: .wallStone, cornice: .wallStone
        ), to: p)
        addFlatRoof(
            to: p, x: -c.width * 0.05, z: c.depth * 0.06,
            width: width, depth: depth, topY: top, parapet: .roofSlate
        )

        // Circulation core, expressed as a taller contrasting slot.
        let coreHeight = height + 3.4
        let core = SCNNode(geometry: facadeBox(
            width: width * 0.20, height: coreHeight, depth: depth * 0.62,
            chamfer: 0.7, wall: .wallClay, style: .stairCore
        ))
        core.position = SCNVector3(-c.width * 0.05 + width * 0.44, coreHeight / 2, c.depth * 0.06)
        p.root.addChildNode(core)

        addParkingApron(to: p, z: -c.depth * 0.32, width: c.width * 0.66, cars: 3)
        addTree(to: p.props, x: c.width * 0.34, z: -c.depth * 0.30, scale: 1.0)
        addHedge(to: p.near, width: c.width * 0.54, x: -c.width * 0.06, z: c.depth * 0.36)
    }

    // MARK: - Luxury residential

    private enum VillaKind { case courtyard, garage, pool, terrace }

    private func buildVilla(_ c: BuildContext, _ p: AssetParts, kind: VillaKind) {
        let wall: Paint = kind == .terrace ? .wallIvory : .wallSand
        let roof: Paint = kind == .pool ? .roofAmber : .roofSlate
        let height = c.height * 0.48

        let mainTop = addMass(Mass(
            x: -c.width * 0.13, z: -c.depth * 0.09,
            width: c.width * 0.44, depth: c.depth * 0.30, height: height,
            wall: wall, style: .cottage(storeys: 2), base: .wallStone
        ), to: p)
        if kind == .terrace {
            addFlatRoof(to: p, x: -c.width * 0.13, z: -c.depth * 0.09,
                        width: c.width * 0.44, depth: c.depth * 0.30,
                        topY: mainTop, parapet: .wallStone)
        } else {
            addPitchedRoof(
                to: p, x: -c.width * 0.13, z: -c.depth * 0.09,
                width: c.width * 0.44, depth: c.depth * 0.30, topY: mainTop,
                rise: height * 0.46, paint: roof, pitch: .hip
            )
        }

        let wingHeight = height * (kind == .terrace ? 0.66 : 0.80)
        let wingTop = addMass(Mass(
            x: c.width * 0.22, z: c.depth * 0.16,
            width: c.width * 0.30, depth: c.depth * 0.26, height: wingHeight,
            wall: wall, style: .cottage(storeys: 1), base: .wallStone, shadow: false
        ), to: p)
        if kind == .terrace {
            addFlatRoof(to: p, x: c.width * 0.22, z: c.depth * 0.16,
                        width: c.width * 0.30, depth: c.depth * 0.26,
                        topY: wingTop, parapet: .wallStone, clutter: false)
        } else {
            addPitchedRoof(
                to: p, x: c.width * 0.22, z: c.depth * 0.16,
                width: c.width * 0.30, depth: c.depth * 0.26, topY: wingTop,
                rise: wingHeight * 0.42, paint: roof, pitch: .hip, ridgeCap: false
            )
        }

        switch kind {
        case .courtyard:
            let court = SCNNode(geometry: box(
                width: c.width * 0.28, height: 0.34, depth: c.depth * 0.22,
                chamfer: 0.3, paint: .concretePad
            ))
            court.position = SCNVector3(c.width * 0.06, 0.30, -c.depth * 0.32)
            p.near.addChildNode(court)
            addTree(to: p.props, x: c.width * 0.06, z: -c.depth * 0.32, scale: 0.9)
        case .garage:
            let garage = SCNNode(geometry: facadeBox(
                width: c.width * 0.24, height: 6.4, depth: c.depth * 0.18,
                chamfer: 0.7, wall: wall, style: .rollerDoors(count: 2)
            ))
            garage.position = SCNVector3(-c.width * 0.28, 3.2, c.depth * 0.30)
            p.root.addChildNode(garage)
            addGardenPath(to: p.near, x: -c.width * 0.28, z: c.depth * 0.42, width: c.width * 0.24, depth: c.depth * 0.10)
            addCar(to: p.props, x: -c.width * 0.02, z: c.depth * 0.34, paint: .brandRed, rotated: false)
        case .pool:
            let deck = SCNNode(geometry: box(
                width: c.width * 0.32, height: 0.34, depth: c.depth * 0.24,
                chamfer: 0.4, paint: .wallIvory
            ))
            deck.position = SCNVector3(-c.width * 0.22, 0.30, c.depth * 0.30)
            p.root.addChildNode(deck)
            let pool = SCNNode(geometry: box(
                width: c.width * 0.20, height: 0.30, depth: c.depth * 0.15,
                chamfer: 0.5, paint: .poolWater
            ))
            pool.position = SCNVector3(-c.width * 0.22, 0.36, c.depth * 0.30)
            p.near.addChildNode(pool)
        case .terrace:
            addPergola(to: p.near, x: c.width * 0.22, z: c.depth * 0.16,
                       y: wingTop + 1.0, width: c.width * 0.26, depth: c.depth * 0.20)
        }
        addWallFence(to: p.near, width: c.width * 0.80, x: 0, z: -c.depth * 0.42)
        addTree(to: p.props, x: c.width * 0.36, z: -c.depth * 0.32, scale: 1.15)
    }

    // MARK: - Commercial

    /// Shared dealership grammar: a glazed showroom under a bold fascia, a
    /// service wing, a forecourt of display cars and a pylon sign.
    private func buildDealership(
        _ c: BuildContext,
        _ p: AssetParts,
        brand: Paint,
        tier: Int,
        player: Bool
    ) {
        let showroomWidth = c.width * (tier == 0 ? 0.58 : 0.52)
        let showroomDepth = c.depth * (tier == 0 ? 0.38 : 0.34)
        let showroomHeight = c.height * (tier == 2 ? 0.58 : 0.50)
        let showroomX = -c.width * 0.11
        let showroomZ = -c.depth * 0.20

        let top = addMass(Mass(
            x: showroomX, z: showroomZ,
            width: showroomWidth, depth: showroomDepth, height: showroomHeight,
            wall: .wallIvory,
            style: .showroom(fascia: brand, floors: tier == 2 ? 2 : 1),
            base: .wallStone, chamfer: 1.2
        ), to: p)

        // Deep coloured fascia — the most recognisable dealership cue.
        let fascia = SCNNode(geometry: box(
            width: showroomWidth + 2.4, height: 2.8, depth: showroomDepth + 2.4,
            chamfer: 0.5, paint: brand
        ))
        fascia.position = SCNVector3(showroomX, top + 1.2, showroomZ)
        p.root.addChildNode(fascia)

        let capping = SCNNode(geometry: box(
            width: showroomWidth + 2.9, height: 0.7, depth: showroomDepth + 2.9,
            chamfer: 0.3, paint: .signWhite
        ))
        capping.position = SCNVector3(showroomX, top + 2.7, showroomZ)
        p.near.addChildNode(capping)

        // Glazed entry pavilion projecting toward the street.
        let entryHeight = min(showroomHeight * 0.62, 11.0)
        let entry = SCNNode(geometry: facadeBox(
            width: showroomWidth * 0.30, height: entryHeight, depth: 3.6,
            chamfer: 0.8, wall: .glassSky, style: .curtain(floors: 1)
        ))
        entry.position = SCNVector3(showroomX, entryHeight / 2, showroomZ + showroomDepth / 2 + 1.5)
        p.root.addChildNode(entry)
        let entryCap = SCNNode(geometry: box(
            width: showroomWidth * 0.38, height: 1.0, depth: 4.8, chamfer: 0.3, paint: brand
        ))
        entryCap.position = SCNVector3(showroomX, entryHeight + 0.5, showroomZ + showroomDepth / 2 + 1.5)
        p.near.addChildNode(entryCap)

        if tier >= 1 {
            let serviceHeight = showroomHeight * 0.66
            let serviceTop = addMass(Mass(
                x: c.width * 0.27, z: showroomZ - c.depth * 0.02,
                width: c.width * 0.24, depth: showroomDepth * 0.90, height: serviceHeight,
                wall: .wallConcrete, style: .rollerDoors(count: 2),
                base: .wallStone, shadow: false
            ), to: p)
            addPitchedRoof(
                to: p, x: c.width * 0.27, z: showroomZ - c.depth * 0.02,
                width: c.width * 0.24, depth: showroomDepth * 0.90, topY: serviceTop,
                rise: max(2.0, serviceHeight * 0.20), overhang: 1.1,
                paint: .roofSlate, pitch: .shed, ridgeCap: false
            )
        }
        if tier == 2 || player {
            let sign = SCNNode(geometry: signBoard(width: showroomWidth * 0.52, height: 3.2))
            sign.position = SCNVector3(showroomX, top + 3.0 + 1.6, showroomZ)
            p.near.addChildNode(sign)
        }

        let displayCount = tier == 0 ? 3 : (tier == 1 ? 4 : 6)
        addDisplayForecourt(
            to: p, z: c.depth * 0.25, width: c.width * 0.78,
            rows: displayCount > 4 ? 2 : 1, cars: displayCount
        )
        addPylonSign(to: p, x: c.width * 0.36, z: c.depth * 0.36,
                     height: c.height * 0.76, brand: brand, player: player)
        for index in 0..<min(4, tier + 3) {
            addFlag(
                to: p.near,
                x: -c.width * 0.38 + Float(index) * c.width * 0.17,
                z: c.depth * 0.34,
                paint: index.isMultiple(of: 2) ? .brandRed : (player ? .brandGold : .brandYellow)
            )
        }
    }

    private func buildGasStation(_ c: BuildContext, _ p: AssetParts) {
        let kioskHeight = c.height * 0.32
        let kioskTop = addMass(Mass(
            x: -c.width * 0.28, z: -c.depth * 0.26,
            width: c.width * 0.26, depth: c.depth * 0.22, height: kioskHeight,
            wall: .wallIvory, style: .shopfront(fascia: .brandOrange, awning: true),
            base: .wallStone
        ), to: p)
        addFlatRoof(to: p, x: -c.width * 0.28, z: -c.depth * 0.26,
                    width: c.width * 0.26, depth: c.depth * 0.22,
                    topY: kioskTop, parapet: .brandOrange, clutter: false)

        // Forecourt canopy: bright soffit, coloured edge band, slim columns.
        let canopyWidth = c.width * 0.52
        let canopyDepth = c.depth * 0.42
        let canopyY = c.height * 0.34
        addContactShadow(to: p, x: c.width * 0.10, z: 0, width: canopyWidth + 6, depth: canopyDepth + 6)
        let soffit = SCNNode(geometry: box(
            width: canopyWidth, height: 1.1, depth: canopyDepth, chamfer: 0.4, paint: .signWhite
        ))
        soffit.position = SCNVector3(c.width * 0.10, canopyY, 0)
        p.root.addChildNode(soffit)
        let band = SCNNode(geometry: box(
            width: canopyWidth + 1.8, height: 1.7, depth: canopyDepth + 1.8,
            chamfer: 0.35, paint: .brandOrange
        ))
        band.position = SCNVector3(c.width * 0.10, canopyY + 1.1, 0)
        p.root.addChildNode(band)
        for (dx, dz) in [(-0.18, -0.13), (0.36, -0.13), (-0.18, 0.15), (0.36, 0.15)] {
            let column = SCNNode(geometry: cylinder(radius: 0.75, height: canopyY, paint: .metalLight))
            column.position = SCNVector3(c.width * Float(dx), canopyY / 2, c.depth * Float(dz))
            p.near.addChildNode(column)
        }
        for dz in [-0.13 as Float, 0.15] {
            let island = SCNNode(geometry: box(
                width: c.width * 0.22, height: 0.8, depth: 2.4, chamfer: 0.3, paint: .concretePad
            ))
            island.position = SCNVector3(c.width * 0.10, 0.60, c.depth * dz)
            p.near.addChildNode(island)
            let pump = SCNNode(geometry: box(
                width: 2.0, height: 3.6, depth: 1.4, chamfer: 0.35, paint: .brandRed
            ))
            pump.position = SCNVector3(c.width * 0.10, 2.6, c.depth * dz)
            p.props.addChildNode(pump)
        }
        addPylonSign(to: p, x: -c.width * 0.38, z: c.depth * 0.38,
                     height: c.height * 0.80, brand: .brandOrange, player: false)
        addCar(to: p.props, x: c.width * 0.28, z: c.depth * 0.32, paint: .glassSky, rotated: true)
    }

    private func buildConvenience(_ c: BuildContext, _ p: AssetParts) {
        let height = c.height * 0.32
        let top = addMass(Mass(
            x: -c.width * 0.10, z: -c.depth * 0.22,
            width: c.width * 0.52, depth: c.depth * 0.32, height: height,
            wall: .wallIvory, style: .shopfront(fascia: .brandBlue, awning: true),
            base: .wallStone
        ), to: p)
        addFlatRoof(to: p, x: -c.width * 0.10, z: -c.depth * 0.22,
                    width: c.width * 0.52, depth: c.depth * 0.32,
                    topY: top, parapet: .brandBlue)

        let storeTop = addMass(Mass(
            x: c.width * 0.27, z: -c.depth * 0.26,
            width: c.width * 0.22, depth: c.depth * 0.24, height: height * 0.86,
            wall: .wallConcrete, style: .blank, base: .wallStone, shadow: false
        ), to: p)
        addFlatRoof(to: p, x: c.width * 0.27, z: -c.depth * 0.26,
                    width: c.width * 0.22, depth: c.depth * 0.24,
                    topY: storeTop, parapet: .wallStone, clutter: false)

        addParkingApron(to: p, z: c.depth * 0.22, width: c.width * 0.74, cars: 4)
        addHedge(to: p.near, width: c.width * 0.70, x: 0, z: -c.depth * 0.42)
        for index in 0..<2 {
            addFlag(to: p.near, x: -c.width * 0.30 + Float(index) * c.width * 0.60,
                    z: c.depth * 0.34, paint: .brandYellow)
        }
    }

    private func buildRestaurant(_ c: BuildContext, _ p: AssetParts) {
        let height = c.height * 0.38
        let top = addMass(Mass(
            x: -c.width * 0.10, z: -c.depth * 0.16,
            width: c.width * 0.44, depth: c.depth * 0.32, height: height,
            wall: .wallCream, style: .shopfront(fascia: .roofRed, awning: true),
            base: .wallStone
        ), to: p)
        addPitchedRoof(
            to: p, x: -c.width * 0.10, z: -c.depth * 0.16,
            width: c.width * 0.44, depth: c.depth * 0.32, topY: top,
            rise: height * 0.54, paint: .roofRed, pitch: .gable
        )
        addChimney(to: p.near, x: -c.width * 0.26, z: -c.depth * 0.26, top: top + height * 0.66)

        let porch = SCNNode(geometry: box(
            width: c.width * 0.28, height: 0.7, depth: c.depth * 0.13, chamfer: 0.3, paint: .timber
        ))
        porch.position = SCNVector3(-c.width * 0.10, height * 0.64, c.depth * 0.05)
        p.near.addChildNode(porch)

        let terrace = SCNNode(geometry: box(
            width: c.width * 0.32, height: 0.3, depth: c.depth * 0.20, chamfer: 0.35, paint: .concretePad
        ))
        terrace.position = SCNVector3(c.width * 0.24, 0.30, c.depth * 0.04)
        p.near.addChildNode(terrace)
        for (dx, dz) in [(0.18, 0.02), (0.32, -0.10)] {
            let canopy = SCNNode(geometry: cone(
                topRadius: 0.10, bottomRadius: 2.6, height: 1.5, paint: .brandRed
            ))
            canopy.position = SCNVector3(c.width * Float(dx), 4.6, c.depth * Float(dz))
            p.props.addChildNode(canopy)
            let pole = SCNNode(geometry: cylinder(radius: 0.18, height: 4.0, paint: .metalLight))
            pole.position = SCNVector3(c.width * Float(dx), 2.0, c.depth * Float(dz))
            p.props.addChildNode(pole)
        }
        addParkingApron(to: p, z: c.depth * 0.32, width: c.width * 0.56, cars: 3)
    }

    private func buildShoppingCentre(_ c: BuildContext, _ p: AssetParts, large: Bool) {
        let width = c.width * (large ? 0.68 : 0.70)
        let depth = c.depth * (large ? 0.38 : 0.40)
        let height = c.height * 0.48
        let top = addMass(Mass(
            x: 0, z: -c.depth * 0.20,
            width: width, depth: depth, height: height,
            wall: .wallIvory, style: .ribbon(floors: large ? 3 : 2),
            base: .wallStone, cornice: .wallStone, chamfer: 1.4
        ), to: p)
        addFlatRoof(to: p, x: 0, z: -c.depth * 0.20, width: width, depth: depth,
                    topY: top, parapet: .roofSlate)

        // Entrance drum: a curved glazed volume breaks the long facade.
        let drumHeight = height * 0.88
        let drum = SCNNode(geometry: cylinder(radius: c.width * 0.10, height: drumHeight, paint: .glassSky))
        drum.position = SCNVector3(-c.width * 0.06, drumHeight / 2, -c.depth * 0.20 + depth / 2)
        p.root.addChildNode(drum)
        let drumCap = SCNNode(geometry: cylinder(radius: c.width * 0.115, height: 1.6, paint: .brandBlue))
        drumCap.position = SCNVector3(-c.width * 0.06, drumHeight + 0.6, -c.depth * 0.20 + depth / 2)
        p.root.addChildNode(drumCap)

        let wingHeight = height * 0.60
        let wingTop = addMass(Mass(
            x: c.width * 0.26, z: c.depth * 0.10,
            width: c.width * 0.22, depth: c.depth * 0.20, height: wingHeight,
            wall: .wallSand, style: .shopfront(fascia: .brandOrange, awning: true),
            base: .wallStone, shadow: false
        ), to: p)
        addFlatRoof(to: p, x: c.width * 0.26, z: c.depth * 0.10,
                    width: c.width * 0.22, depth: c.depth * 0.20,
                    topY: wingTop, parapet: .brandOrange, clutter: false)

        let roofSign = SCNNode(geometry: box(
            width: c.width * 0.24, height: 3.4, depth: 1.0, chamfer: 0.3, paint: .signWhite
        ))
        roofSign.position = SCNVector3(c.width * 0.14, top + 3.6, -c.depth * 0.16)
        p.near.addChildNode(roofSign)

        addParkingApron(to: p, z: c.depth * 0.32, width: c.width * 0.78, cars: large ? 6 : 5)
        addTree(to: p.props, x: -c.width * 0.36, z: c.depth * 0.14, scale: 0.9)
    }

    private func buildRoadsideRetail(_ c: BuildContext, _ p: AssetParts) {
        let height = c.height * 0.40
        let top = addMass(Mass(
            x: -c.width * 0.08, z: -c.depth * 0.20,
            width: c.width * 0.54, depth: c.depth * 0.34, height: height,
            wall: .wallSand, style: .shopfront(fascia: .brandRed, awning: true),
            base: .wallStone
        ), to: p)
        addFlatRoof(to: p, x: -c.width * 0.08, z: -c.depth * 0.20,
                    width: c.width * 0.54, depth: c.depth * 0.34,
                    topY: top, parapet: .brandRed)

        // Corner marker tower — reads at any zoom.
        let towerHeight = c.height * 0.72
        let tower = SCNNode(geometry: box(
            width: c.width * 0.14, height: towerHeight, depth: c.depth * 0.14,
            chamfer: 0.8, paint: .brandRed
        ))
        tower.position = SCNVector3(c.width * 0.27, towerHeight / 2, -c.depth * 0.18)
        p.root.addChildNode(tower)
        let towerCap = SCNNode(geometry: box(
            width: c.width * 0.18, height: 1.6, depth: c.depth * 0.18, chamfer: 0.4, paint: .signWhite
        ))
        towerCap.position = SCNVector3(c.width * 0.27, towerHeight + 0.7, -c.depth * 0.18)
        p.near.addChildNode(towerCap)

        addPylonSign(to: p, x: c.width * 0.38, z: c.depth * 0.34,
                     height: c.height * 0.68, brand: .brandRed, player: false)
        addParkingApron(to: p, z: c.depth * 0.24, width: c.width * 0.74, cars: 4)
        for index in 0..<3 {
            addFlag(to: p.near, x: -c.width * 0.34 + Float(index) * c.width * 0.20,
                    z: c.depth * 0.34, paint: index.isMultiple(of: 2) ? .brandRed : .brandYellow)
        }
    }

    // MARK: - Industrial

    private func buildFactory(_ c: BuildContext, _ p: AssetParts) {
        let hallWidth = c.width * 0.58
        let hallDepth = c.depth * 0.40
        let hallHeight = c.height * 0.40
        let hallTop = addMass(Mass(
            x: -c.width * 0.10, z: -c.depth * 0.14,
            width: hallWidth, depth: hallDepth, height: hallHeight,
            wall: .wallConcrete, style: .industrialWall, base: .wallStone
        ), to: p)
        // The two halves of the sawtooth are separate single-material meshes.
        // As one two-element geometry SceneKit failed to bind the first
        // element's material and filled the slopes with its error colour.
        for part in SawtoothPart.allCases {
            let node = SCNNode(geometry: sawtoothRoof(
                width: hallWidth + 2.0, depth: hallDepth + 2.0,
                teeth: 4, rise: c.height * 0.15, part: part
            ))
            node.name = "sawtooth-roof"
            node.position = SCNVector3(-c.width * 0.10, hallTop, -c.depth * 0.14)
            p.root.addChildNode(node)
        }

        let officeHeight = c.height * 0.32
        let officeTop = addMass(Mass(
            x: c.width * 0.28, z: c.depth * 0.18,
            width: c.width * 0.22, depth: c.depth * 0.20, height: officeHeight,
            wall: .wallIvory, style: .punched(floors: 2, columns: 4, balconies: false),
            base: .wallStone, cornice: .brandBlue, shadow: false
        ), to: p)
        addFlatRoof(to: p, x: c.width * 0.28, z: c.depth * 0.18,
                    width: c.width * 0.22, depth: c.depth * 0.20,
                    topY: officeTop, parapet: .wallStone, clutter: false)

        addSmokestack(to: p, x: c.width * 0.30, z: -c.depth * 0.30, height: c.height * 0.86, radius: 1.8)
        addSiloRow(to: p.near, x: -c.width * 0.34, z: c.depth * 0.24, count: 2, radius: 2.6, height: c.height * 0.30)
        addTruck(to: p.props, x: -c.width * 0.08, z: c.depth * 0.34)
    }

    private func buildWarehouse(_ c: BuildContext, _ p: AssetParts, loading: Bool) {
        let hallWidth = c.width * 0.68
        let hallDepth = c.depth * 0.42
        let hallHeight = c.height * 0.48
        let hallTop = addMass(Mass(
            x: 0, z: -c.depth * 0.12,
            width: hallWidth, depth: hallDepth, height: hallHeight,
            wall: loading ? .wallSlate : .wallSage,
            style: .rollerDoors(count: 3), base: .wallStone
        ), to: p)
        addPitchedRoof(
            to: p, x: 0, z: -c.depth * 0.12,
            width: hallWidth, depth: hallDepth, topY: hallTop,
            rise: max(2.5, c.height * 0.20), overhang: 1.4,
            paint: .roofSlate, pitch: .gable, ridgeCap: true
        )

        if loading {
            let canopy = SCNNode(geometry: box(
                width: hallWidth * 0.86, height: 0.8, depth: c.depth * 0.12,
                chamfer: 0.25, paint: .metalDark
            ))
            canopy.position = SCNVector3(0, hallHeight * 0.62, c.depth * 0.16)
            p.near.addChildNode(canopy)
            for index in 0..<3 {
                let dock = SCNNode(geometry: box(
                    width: 4.2, height: 1.6, depth: 2.8, chamfer: 0.25, paint: .metalDark
                ))
                dock.position = SCNVector3(Float(index - 1) * hallWidth * 0.28, 0.9, c.depth * 0.14)
                p.near.addChildNode(dock)
            }
            addTrailer(to: p.props, x: -c.width * 0.20, z: c.depth * 0.32)
            addTruck(to: p.props, x: c.width * 0.18, z: c.depth * 0.32)
        } else {
            addTruck(to: p.props, x: c.width * 0.22, z: c.depth * 0.32)
            addCrateStack(to: p.props, x: -c.width * 0.26, z: c.depth * 0.30)
        }
    }

    private func buildTankWorks(_ c: BuildContext, _ p: AssetParts) {
        for (index, dx) in [-c.width * 0.24, 0, c.width * 0.24].enumerated() {
            let radius = c.width * 0.10
            let height = c.height * (index == 1 ? 0.62 : 0.48)
            addContactShadow(to: p, x: dx, z: -c.depth * 0.14, width: radius * 3.0, depth: radius * 3.0)
            let skirt = SCNNode(geometry: cylinder(radius: radius + 0.8, height: 1.8, paint: .wallStone))
            skirt.position = SCNVector3(dx, 0.9, -c.depth * 0.14)
            p.root.addChildNode(skirt)
            let tank = SCNNode(geometry: cylinder(radius: radius, height: height, paint: .metalLight))
            tank.position = SCNVector3(dx, height / 2 + 1.4, -c.depth * 0.14)
            p.root.addChildNode(tank)
            let cap = SCNNode(geometry: cone(
                topRadius: radius * 0.18, bottomRadius: radius + 0.4,
                height: radius * 0.6, paint: .roofSlate
            ))
            cap.position = SCNVector3(dx, height + 1.4 + radius * 0.30, -c.depth * 0.14)
            p.near.addChildNode(cap)
        }
        let controlHeight = c.height * 0.26
        let controlTop = addMass(Mass(
            x: -c.width * 0.22, z: c.depth * 0.28,
            width: c.width * 0.26, depth: c.depth * 0.16, height: controlHeight,
            wall: .wallIvory, style: .punched(floors: 1, columns: 3, balconies: false),
            base: .wallStone, shadow: false
        ), to: p)
        addFlatRoof(to: p, x: -c.width * 0.22, z: c.depth * 0.28,
                    width: c.width * 0.26, depth: c.depth * 0.16,
                    topY: controlTop, parapet: .safetyYellow, clutter: false)

        let rack = SCNNode(geometry: box(
            width: c.width * 0.54, height: 0.9, depth: 1.4, chamfer: 0.25, paint: .safetyYellow
        ))
        rack.position = SCNVector3(0, c.height * 0.26, c.depth * 0.08)
        p.near.addChildNode(rack)
        addCrateStack(to: p.props, x: c.width * 0.26, z: c.depth * 0.30)
    }

    private func buildPowerPlant(_ c: BuildContext, _ p: AssetParts) {
        let hallHeight = c.height * 0.28
        let hallTop = addMass(Mass(
            x: -c.width * 0.08, z: -c.depth * 0.10,
            width: c.width * 0.54, depth: c.depth * 0.38, height: hallHeight,
            wall: .wallBrick, style: .industrialWall, base: .wallStone
        ), to: p)
        addPitchedRoof(
            to: p, x: -c.width * 0.08, z: -c.depth * 0.10,
            width: c.width * 0.54, depth: c.depth * 0.38, topY: hallTop,
            rise: max(2.5, c.height * 0.10), overhang: 1.5,
            paint: .roofCharcoal, pitch: .gable, ridgeCap: false
        )
        addSmokestack(to: p, x: c.width * 0.25, z: -c.depth * 0.26, height: c.height * 0.90, radius: 2.1)
        addSmokestack(to: p, x: c.width * 0.36, z: -c.depth * 0.06, height: c.height * 0.72, radius: 1.6)
        addSiloRow(to: p.near, x: -c.width * 0.32, z: c.depth * 0.28, count: 2, radius: 2.8, height: c.height * 0.26)
        addTruck(to: p.props, x: c.width * 0.06, z: c.depth * 0.34)
    }

    // MARK: - Downtown

    private enum TowerKind { case mixedUse, office, apartment, cornerBlock, plaza, twin }

    /// Downtown towers are built as stacked setbacks. Each step catches the
    /// key light differently, which is what stops a tall block reading as one
    /// featureless slab under an orthographic camera.
    private func buildTower(_ c: BuildContext, _ p: AssetParts, kind: TowerKind) {
        let podiumHeight = c.height * 0.15
        let podiumWidth = c.width * 0.78
        let podiumDepth = c.depth * 0.58
        _ = addMass(Mass(
            x: 0, z: c.depth * 0.04,
            width: podiumWidth, depth: podiumDepth, height: podiumHeight,
            wall: kind == .apartment ? .wallCream : .wallStone,
            style: .shopfront(fascia: kind == .mixedUse ? .brandBlue : .roofSlate, awning: false),
            base: .wallStone, cornice: .wallStone, chamfer: 1.2
        ), to: p)
        let podiumTop = podiumHeight + 1.3

        let towerHeight = max(10, c.height * 0.92 - podiumTop)
        switch kind {
        case .mixedUse:
            addSetbackTower(
                to: p, x: -c.width * 0.06, z: -c.depth * 0.02, baseY: podiumTop,
                width: c.width * 0.46, depth: c.depth * 0.38, height: towerHeight,
                wall: .wallCream, style: .punched(floors: 0, columns: 5, balconies: false),
                crown: .roofOcean, steps: 2
            )
        case .office, .plaza:
            addSetbackTower(
                to: p, x: -c.width * 0.04, z: -c.depth * 0.04, baseY: podiumTop,
                width: c.width * (kind == .plaza ? 0.40 : 0.44),
                depth: c.depth * 0.36, height: towerHeight,
                wall: .glassTeal, style: .curtain(floors: 0),
                crown: .roofSlate, steps: kind == .plaza ? 3 : 2
            )
            let fin = SCNNode(geometry: box(
                width: 1.5, height: towerHeight * 0.92, depth: c.depth * 0.38,
                chamfer: 0.3, paint: .wallIvory
            ))
            fin.position = SCNVector3(
                -c.width * 0.04 - c.width * 0.22,
                podiumTop + towerHeight * 0.46,
                -c.depth * 0.04
            )
            p.near.addChildNode(fin)
        case .apartment:
            addSetbackTower(
                to: p, x: -c.width * 0.03, z: -c.depth * 0.05, baseY: podiumTop,
                width: c.width * 0.50, depth: c.depth * 0.34, height: towerHeight,
                wall: .wallIvory, style: .punched(floors: 0, columns: 6, balconies: true),
                crown: .roofRed, steps: 2
            )
        case .cornerBlock, .twin:
            addSetbackTower(
                to: p, x: -c.width * 0.17, z: -c.depth * 0.06, baseY: podiumTop,
                width: c.width * 0.32, depth: c.depth * 0.30, height: towerHeight,
                wall: .wallSlate, style: .punched(floors: 0, columns: 4, balconies: false),
                crown: .roofNavy, steps: 2
            )
            addSetbackTower(
                to: p, x: c.width * 0.19, z: c.depth * 0.02, baseY: podiumTop,
                width: c.width * 0.26, depth: c.depth * 0.26, height: towerHeight * 0.70,
                wall: .wallBrick, style: .punched(floors: 0, columns: 4, balconies: false),
                crown: .roofSlate, steps: 1
            )
        }

        addStreetTree(to: p.props, x: c.width * 0.32, z: c.depth * 0.32)
        addPlanter(to: p.near, x: -c.width * 0.30, z: c.depth * 0.32)
    }

    /// Stacked volumes of decreasing footprint, topped by a crown and a mast.
    /// `steps` counts the setbacks above the first shaft.
    private func addSetbackTower(
        to p: AssetParts,
        x: Float,
        z: Float,
        baseY: Float,
        width: Float,
        depth: Float,
        height: Float,
        wall: Paint,
        style: CityFacadeArt.Style,
        crown: Paint,
        steps: Int
    ) {
        addContactShadow(to: p, x: x, z: z, width: width + 9, depth: depth + 9)
        var y = baseY
        var currentWidth = width
        var currentDepth = depth
        let sliceCount = max(1, steps + 1)
        let weightTotal = Float((1...sliceCount).reduce(0, +))
        for index in 0..<sliceCount {
            // Lower shafts are taller; upper setbacks get progressively shorter.
            let share = Float(sliceCount - index) / weightTotal
            let sliceHeight = max(5, height * share)
            let floors = max(2, Int(sliceHeight / 5.6))
            let sliceStyle = CityFacadeArt.Style.resolvingFloors(style, floors: floors)
            let slice = SCNNode(geometry: facadeBox(
                width: currentWidth, height: sliceHeight, depth: currentDepth,
                chamfer: 1.2, wall: wall, style: sliceStyle
            ))
            slice.position = SCNVector3(x, y + sliceHeight / 2, z)
            p.root.addChildNode(slice)

            let band = SCNNode(geometry: box(
                width: currentWidth + 1.6, height: 1.3, depth: currentDepth + 1.6,
                chamfer: 0.3, paint: index == sliceCount - 1 ? crown : .wallIvory
            ))
            band.position = SCNVector3(x, y + sliceHeight + 0.25, z)
            p.root.addChildNode(band)

            y += sliceHeight + 0.9
            currentWidth *= 0.80
            currentDepth *= 0.80
        }

        let crownBlock = SCNNode(geometry: box(
            width: max(1.5, currentWidth * 0.72), height: 2.6,
            depth: max(1.5, currentDepth * 0.72), chamfer: 0.5, paint: crown
        ))
        crownBlock.position = SCNVector3(x, y + 1.3, z)
        p.near.addChildNode(crownBlock)
        let mast = SCNNode(geometry: cylinder(radius: 0.36, height: 7.5, paint: .metalLight))
        mast.position = SCNVector3(x, y + 6.3, z)
        p.props.addChildNode(mast)
        let beacon = SCNNode(geometry: sphere(radius: 0.85, paint: .brandRed))
        beacon.position = SCNVector3(x, y + 10.2, z)
        p.props.addChildNode(beacon)
    }

    private func buildParkingStructure(_ c: BuildContext, _ p: AssetParts) {
        let width = c.width * 0.70
        let depth = c.depth * 0.54
        let height = c.height * 0.82
        let levels = max(3, Int(height / 7.0))
        let top = addMass(Mass(
            x: 0, z: -c.depth * 0.04,
            width: width, depth: depth, height: height,
            wall: .wallConcrete, style: .parkingDecks(levels: levels),
            base: .wallStone, cornice: .wallStone, chamfer: 1.0
        ), to: p)
        addFlatRoof(to: p, x: 0, z: -c.depth * 0.04, width: width, depth: depth,
                    topY: top, parapet: .wallStone, clutter: false)

        let core = SCNNode(geometry: facadeBox(
            width: c.width * 0.14, height: height + 4.2, depth: c.depth * 0.15,
            chamfer: 0.8, wall: .brandBlue, style: .stairCore
        ))
        core.position = SCNVector3(c.width * 0.28, (height + 4.2) / 2, c.depth * 0.16)
        p.root.addChildNode(core)

        addCar(to: p.props, x: -c.width * 0.18, z: c.depth * 0.32, paint: .brandRed, rotated: true)
        addCar(to: p.props, x: c.width * 0.02, z: c.depth * 0.32, paint: .glassSky, rotated: true)
    }

    // MARK: - Highway

    private func buildLogistics(_ c: BuildContext, _ p: AssetParts, player: Bool) {
        let hallWidth = c.width * 0.74
        let hallDepth = c.depth * 0.38
        let hallHeight = c.height * 0.46
        let top = addMass(Mass(
            x: 0, z: -c.depth * 0.20,
            width: hallWidth, depth: hallDepth, height: hallHeight,
            wall: .wallIvory, style: .rollerDoors(count: player ? 5 : 4),
            base: .wallStone, cornice: player ? .brandBlue : .roofOcean, chamfer: 1.1
        ), to: p)
        addPitchedRoof(
            to: p, x: 0, z: -c.depth * 0.20,
            width: hallWidth, depth: hallDepth, topY: top,
            rise: max(2.0, c.height * 0.11), overhang: 1.6,
            paint: .roofSlate, pitch: .shed, ridgeCap: false
        )
        let canopy = SCNNode(geometry: box(
            width: hallWidth * 0.92, height: 0.9, depth: c.depth * 0.11,
            chamfer: 0.3, paint: .metalLight
        ))
        canopy.position = SCNVector3(0, hallHeight * 0.68, -c.depth * 0.20 + hallDepth / 2 + c.depth * 0.05)
        p.near.addChildNode(canopy)

        for index in 0..<(player ? 4 : 3) {
            addTrailer(
                to: p.props,
                x: -c.width * 0.26 + Float(index) * c.width * 0.18,
                z: c.depth * 0.16
            )
        }
        addTruck(to: p.props, x: c.width * 0.30, z: c.depth * 0.36)
        if player {
            addPylonSign(to: p, x: -c.width * 0.38, z: c.depth * 0.36,
                         height: c.height * 0.60, brand: .brandBlue, player: true)
        }
    }

    private func buildBigBox(_ c: BuildContext, _ p: AssetParts) {
        let width = c.width * 0.68
        let depth = c.depth * 0.42
        let height = c.height * 0.46
        let top = addMass(Mass(
            x: 0, z: -c.depth * 0.22,
            width: width, depth: depth, height: height,
            wall: .wallSand, style: .shopfront(fascia: .brandOrange, awning: false),
            base: .wallStone, chamfer: 1.2
        ), to: p)
        addFlatRoof(to: p, x: 0, z: -c.depth * 0.22, width: width, depth: depth,
                    topY: top, parapet: .brandOrange)

        let entryHeight = height * 0.78
        let entryZ = -c.depth * 0.22 + depth / 2 + c.depth * 0.05
        let entry = SCNNode(geometry: facadeBox(
            width: c.width * 0.20, height: entryHeight, depth: c.depth * 0.13,
            chamfer: 0.9, wall: .glassSky, style: .curtain(floors: 1)
        ))
        entry.position = SCNVector3(-c.width * 0.10, entryHeight / 2, entryZ)
        p.root.addChildNode(entry)
        let entryBand = SCNNode(geometry: box(
            width: c.width * 0.24, height: 1.8, depth: c.depth * 0.16, chamfer: 0.35, paint: .brandOrange
        ))
        entryBand.position = SCNVector3(-c.width * 0.10, entryHeight + 0.7, entryZ)
        p.near.addChildNode(entryBand)

        addParkingApron(to: p, z: c.depth * 0.26, width: c.width * 0.80, cars: 5)
        addPylonSign(to: p, x: c.width * 0.38, z: c.depth * 0.38,
                     height: c.height * 0.72, brand: .brandOrange, player: false)
    }

    private func buildMotorHotel(_ c: BuildContext, _ p: AssetParts) {
        let wingHeight = c.height * 0.42
        let longTop = addMass(Mass(
            x: -c.width * 0.02, z: -c.depth * 0.30,
            width: c.width * 0.70, depth: c.depth * 0.18, height: wingHeight,
            wall: .wallIvory, style: .punched(floors: 2, columns: 8, balconies: true),
            base: .wallStone, cornice: .roofNavy
        ), to: p)
        addPitchedRoof(
            to: p, x: -c.width * 0.02, z: -c.depth * 0.30,
            width: c.width * 0.70, depth: c.depth * 0.18, topY: longTop,
            rise: max(2.0, c.height * 0.12), overhang: 1.6,
            paint: .roofNavy, pitch: .gable, ridgeCap: false
        )

        let shortTop = addMass(Mass(
            x: -c.width * 0.29, z: c.depth * 0.02,
            width: c.width * 0.17, depth: c.depth * 0.36, height: wingHeight,
            wall: .wallIvory, style: .punched(floors: 2, columns: 4, balconies: true),
            base: .wallStone, cornice: .roofNavy, shadow: false
        ), to: p)
        addPitchedRoof(
            to: p, x: -c.width * 0.29, z: c.depth * 0.02,
            width: c.width * 0.17, depth: c.depth * 0.36, topY: shortTop,
            rise: max(2.0, c.height * 0.11), overhang: 1.4,
            paint: .roofNavy, pitch: .gable, ridgeCap: false
        )

        let lobbyHeight = wingHeight * 0.76
        let lobbyTop = addMass(Mass(
            x: c.width * 0.24, z: c.depth * 0.08,
            width: c.width * 0.20, depth: c.depth * 0.17, height: lobbyHeight,
            wall: .wallBrick, style: .shopfront(fascia: .roofNavy, awning: true),
            base: .wallStone, shadow: false
        ), to: p)
        addPitchedRoof(
            to: p, x: c.width * 0.24, z: c.depth * 0.08,
            width: c.width * 0.20, depth: c.depth * 0.17, topY: lobbyTop,
            rise: lobbyHeight * 0.44, paint: .roofNavy, pitch: .hip, ridgeCap: false
        )

        addPylonSign(to: p, x: c.width * 0.38, z: c.depth * 0.38,
                     height: c.height * 0.70, brand: .roofNavy, player: false)
        addParkingApron(to: p, z: c.depth * 0.34, width: c.width * 0.56, cars: 4)
    }

    private func buildSurfaceParking(_ c: BuildContext, _ p: AssetParts, player: Bool) {
        let lot = SCNNode(geometry: bayLotGeometry(
            width: c.width * 0.88, depth: c.depth * 0.88, rows: player ? 2 : 3
        ))
        lot.position = SCNVector3(0, 0.36, 0)
        p.root.addChildNode(lot)

        let booth = SCNNode(geometry: box(
            width: 4.4, height: 4.6, depth: 3.8, chamfer: 0.6,
            paint: player ? .brandBlue : .wallIvory
        ))
        booth.position = SCNVector3(-c.width * 0.32, 2.3, c.depth * 0.32)
        p.root.addChildNode(booth)
        let boothRoof = SCNNode(geometry: box(
            width: 5.8, height: 0.8, depth: 5.2, chamfer: 0.35,
            paint: player ? .brandGold : .roofSlate
        ))
        boothRoof.position = SCNVector3(-c.width * 0.32, 4.9, c.depth * 0.32)
        p.root.addChildNode(boothRoof)

        let barrier = SCNNode(geometry: box(
            width: c.width * 0.20, height: 0.4, depth: 0.4, chamfer: 0.15, paint: .safetyYellow
        ))
        barrier.position = SCNVector3(-c.width * 0.18, 1.9, c.depth * 0.32)
        p.near.addChildNode(barrier)

        if player {
            let banner = SCNNode(geometry: box(
                width: c.width * 0.50, height: 2.0, depth: 0.6, chamfer: 0.3, paint: .brandBlue
            ))
            banner.position = SCNVector3(0, 2.6, -c.depth * 0.38)
            p.near.addChildNode(banner)
            for index in 0..<2 {
                addFlag(to: p.near, x: -c.width * 0.28 + Float(index) * c.width * 0.56,
                        z: -c.depth * 0.34, paint: .brandGold)
            }
        }

        let paints: [Paint] = [.brandRed, .glassSky, .wallIvory, .roofNavy, .roofCharcoal, .brandGold]
        let count = player ? 4 : 6
        for index in 0..<count {
            addCar(
                to: p.props,
                x: -c.width * 0.28 + Float(index % 3) * c.width * 0.28,
                z: -c.depth * 0.16 + Float(index / 3) * c.depth * 0.28,
                paint: paints[index % paints.count],
                rotated: true
            )
        }
    }

    // MARK: - Player facilities

    private func buildWorkshop(_ c: BuildContext, _ p: AssetParts, body: Bool) {
        let hallWidth = c.width * 0.66
        let hallDepth = c.depth * 0.42
        let hallHeight = c.height * 0.48
        let top = addMass(Mass(
            x: 0, z: -c.depth * 0.14,
            width: hallWidth, depth: hallDepth, height: hallHeight,
            wall: body ? .wallSlate : .wallIvory,
            style: .rollerDoors(count: 3),
            base: .wallStone, cornice: .brandBlue, chamfer: 1.1
        ), to: p)
        addPitchedRoof(
            to: p, x: 0, z: -c.depth * 0.14,
            width: hallWidth, depth: hallDepth, topY: top,
            rise: max(2.5, c.height * 0.16), overhang: 1.5,
            paint: .roofOcean, pitch: body ? .barrel : .gable, ridgeCap: !body
        )
        let sign = SCNNode(geometry: signBoard(width: hallWidth * 0.44, height: 2.6))
        sign.position = SCNVector3(0, hallHeight * 0.78, -c.depth * 0.14 + hallDepth / 2 + 0.6)
        p.near.addChildNode(sign)

        if body {
            let extractor = SCNNode(geometry: cylinder(radius: 1.3, height: c.height * 0.22, paint: .metalLight))
            extractor.position = SCNVector3(c.width * 0.22, top + c.height * 0.18, -c.depth * 0.26)
            p.near.addChildNode(extractor)
        }
        addToolBay(to: p.near, x: -c.width * 0.26, z: c.depth * 0.26)
        addCar(to: p.props, x: -c.width * 0.04, z: c.depth * 0.30, paint: .roofCharcoal, rotated: false)
        addCar(to: p.props, x: c.width * 0.24, z: c.depth * 0.30, paint: .brandGold, rotated: false)
    }

    private func buildCarWash(_ c: BuildContext, _ p: AssetParts) {
        let tunnelHeight = c.height * 0.48
        let width = c.width * 0.60
        let depth = c.depth * 0.46
        let top = addMass(Mass(
            x: 0, z: -c.depth * 0.08,
            width: width, depth: depth, height: tunnelHeight,
            wall: .wallIvory, style: .rollerDoors(count: 1),
            base: .wallStone, chamfer: 1.4
        ), to: p)
        addPitchedRoof(
            to: p, x: 0, z: -c.depth * 0.08, width: width, depth: depth,
            topY: top, rise: max(2.5, c.height * 0.18), overhang: 1.4,
            paint: .glassSky, pitch: .barrel, ridgeCap: false
        )
        let band = SCNNode(geometry: box(
            width: width + 1.8, height: 1.5, depth: depth + 1.8, chamfer: 0.35, paint: .brandBlue
        ))
        band.position = SCNVector3(0, top + 0.6, -c.depth * 0.08)
        p.root.addChildNode(band)

        let totem = SCNNode(geometry: box(
            width: 2.4, height: 7.0, depth: 1.2, chamfer: 0.45, paint: .brandGold
        ))
        totem.position = SCNVector3(-c.width * 0.28, 3.5, c.depth * 0.32)
        p.near.addChildNode(totem)
        addCar(to: p.props, x: c.width * 0.04, z: c.depth * 0.32, paint: .brandRed, rotated: false)
    }

    private func buildVehicleYard(_ c: BuildContext, _ p: AssetParts) {
        let yard = SCNNode(geometry: box(
            width: c.width * 0.88, height: 0.30, depth: c.depth * 0.88, chamfer: 0.4, paint: .gravel
        ))
        yard.position = SCNVector3(0, 0.36, 0)
        p.root.addChildNode(yard)

        let officeHeight = c.height * 0.50
        let officeTop = addMass(Mass(
            x: -c.width * 0.28, z: c.depth * 0.30,
            width: c.width * 0.20, depth: c.depth * 0.14, height: officeHeight,
            wall: .wallIvory, style: .shopfront(fascia: .brandBlue, awning: false),
            base: .wallStone
        ), to: p)
        addFlatRoof(to: p, x: -c.width * 0.28, z: c.depth * 0.30,
                    width: c.width * 0.20, depth: c.depth * 0.14,
                    topY: officeTop, parapet: .brandBlue, clutter: false)

        let paints: [Paint] = [.wallIvory, .roofCharcoal, .glassSky, .brandRed, .roofNavy, .wallSand]
        for index in 0..<6 {
            addCar(
                to: p.props,
                x: -c.width * 0.26 + Float(index % 3) * c.width * 0.26,
                z: -c.depth * 0.22 + Float(index / 3) * c.depth * 0.24,
                paint: paints[index],
                rotated: true
            )
        }
        addPerimeterFence(to: p.near, width: c.width * 0.88, depth: c.depth * 0.88)
    }

    private func buildPlayerOffice(_ c: BuildContext, _ p: AssetParts) {
        let width = c.width * 0.58
        let depth = c.depth * 0.52
        let height = c.height * 0.80
        addSetbackTower(
            to: p, x: 0, z: -c.depth * 0.02, baseY: 0,
            width: width, depth: depth, height: height,
            wall: .wallIvory, style: .punched(floors: 0, columns: 4, balconies: false),
            crown: .brandBlue, steps: 1
        )
        let entry = SCNNode(geometry: box(
            width: width * 0.54, height: 4.6, depth: c.depth * 0.12, chamfer: 0.6, paint: .brandBlue
        ))
        entry.position = SCNVector3(0, 2.3, c.depth * 0.26)
        p.root.addChildNode(entry)
        let awning = SCNNode(geometry: box(
            width: width * 0.64, height: 0.6, depth: c.depth * 0.16, chamfer: 0.25, paint: .brandGold
        ))
        awning.position = SCNVector3(0, 5.0, c.depth * 0.27)
        p.near.addChildNode(awning)
    }

    private func buildPartsWarehouse(_ c: BuildContext, _ p: AssetParts) {
        let hallWidth = c.width * 0.68
        let hallDepth = c.depth * 0.44
        let hallHeight = c.height * 0.52
        let top = addMass(Mass(
            x: 0, z: -c.depth * 0.10,
            width: hallWidth, depth: hallDepth, height: hallHeight,
            wall: .wallSage, style: .rollerDoors(count: 2),
            base: .wallStone, cornice: .brandBlue, chamfer: 1.1
        ), to: p)
        addPitchedRoof(
            to: p, x: 0, z: -c.depth * 0.10, width: hallWidth, depth: hallDepth,
            topY: top, rise: max(2.5, c.height * 0.16), overhang: 1.5,
            paint: .roofSlate, pitch: .gable, ridgeCap: true
        )
        addCrateStack(to: p.props, x: -c.width * 0.24, z: c.depth * 0.30)
        addTruck(to: p.props, x: c.width * 0.20, z: c.depth * 0.32)
    }

    private func buildAuctionHouse(_ c: BuildContext, _ p: AssetParts) {
        let hallWidth = c.width * 0.58
        let hallDepth = c.depth * 0.38
        let hallHeight = c.height * 0.50
        let top = addMass(Mass(
            x: -c.width * 0.08, z: -c.depth * 0.18,
            width: hallWidth, depth: hallDepth, height: hallHeight,
            wall: .wallIvory, style: .ribbon(floors: 2),
            base: .wallStone, cornice: .brandBlue, chamfer: 1.4
        ), to: p)
        addPitchedRoof(
            to: p, x: -c.width * 0.08, z: -c.depth * 0.18,
            width: hallWidth, depth: hallDepth, topY: top,
            rise: max(3.0, c.height * 0.18), overhang: 2.0,
            paint: .roofOcean, pitch: .barrel, ridgeCap: false
        )

        let lobbyHeight = hallHeight * 0.62
        let lobby = SCNNode(geometry: facadeBox(
            width: c.width * 0.24, height: lobbyHeight, depth: c.depth * 0.18,
            chamfer: 1.0, wall: .glassTeal, style: .curtain(floors: 2)
        ))
        lobby.position = SCNVector3(c.width * 0.25, lobbyHeight / 2, c.depth * 0.08)
        p.root.addChildNode(lobby)
        let lobbyCap = SCNNode(geometry: box(
            width: c.width * 0.28, height: 1.3, depth: c.depth * 0.22, chamfer: 0.3, paint: .brandGold
        ))
        lobbyCap.position = SCNVector3(c.width * 0.25, lobbyHeight + 0.55, c.depth * 0.08)
        p.root.addChildNode(lobbyCap)

        for index in 0..<4 {
            addFlag(to: p.near, x: -c.width * 0.32 + Float(index) * c.width * 0.19,
                    z: c.depth * 0.34, paint: .brandGold)
        }
        addDisplayForecourt(to: p, z: c.depth * 0.24, width: c.width * 0.78, rows: 1, cars: 4)
    }

    private func buildHeadquarters(_ c: BuildContext, _ p: AssetParts) {
        let podiumHeight = c.height * 0.12
        _ = addMass(Mass(
            x: 0, z: c.depth * 0.04,
            width: c.width * 0.74, depth: c.depth * 0.54, height: podiumHeight,
            wall: .wallIvory, style: .shopfront(fascia: .brandBlue, awning: false),
            base: .wallStone, cornice: .brandGold, chamfer: 1.2
        ), to: p)
        addSetbackTower(
            to: p, x: -c.width * 0.05, z: -c.depth * 0.04, baseY: podiumHeight + 1.3,
            width: c.width * 0.40, depth: c.depth * 0.34,
            height: max(12, c.height * 0.90 - podiumHeight),
            wall: .glassTeal, style: .curtain(floors: 0),
            crown: .brandGold, steps: 2
        )
        for index in 0..<3 {
            addFlag(to: p.near, x: -c.width * 0.18 + Float(index) * c.width * 0.18,
                    z: c.depth * 0.34, paint: .brandGold)
        }
        addStreetTree(to: p.props, x: c.width * 0.30, z: c.depth * 0.26)
    }

    // MARK: - Lot infill

    private func buildInfill(
        category: CityAssetCategory,
        width: Float,
        depth: Float,
        root: SCNNode,
        near: SCNNode,
        props: SCNNode
    ) {
        let plateWidth = width - 2.0
        let plateDepth = depth - 2.0

        func addPlate(_ paint: Paint) {
            let kerb = SCNNode(geometry: box(
                width: width, height: 0.24, depth: depth, chamfer: 0.6, paint: .concretePad
            ))
            kerb.position = SCNVector3(0, 0.12, 0)
            root.addChildNode(kerb)
            let plate = SCNNode(geometry: box(
                width: plateWidth, height: 0.20, depth: plateDepth, chamfer: 0.5, paint: paint
            ))
            plate.position = SCNVector3(0, 0.24, 0)
            root.addChildNode(plate)
        }

        switch category {
        case .generalResidential, .luxuryResidential:
            addPlate(.lawn)
            let path = SCNNode(geometry: box(
                width: width * 0.13, height: 0.10, depth: plateDepth * 0.46,
                chamfer: 0.2, paint: .concretePad
            ))
            path.position = SCNVector3(0, 0.34, plateDepth * 0.26)
            near.addChildNode(path)
            addHedge(to: near, width: plateWidth * 0.66, x: 0, z: plateDepth * 0.42)
        case .commercial, .highway:
            addPlate(.asphalt)
            let apron = SCNNode(geometry: box(
                width: width * 0.32, height: 0.10, depth: depth * 0.15,
                chamfer: 0.2, paint: .concretePad
            ))
            apron.position = SCNVector3(0, 0.34, plateDepth / 2 - depth * 0.08)
            near.addChildNode(apron)
        case .industrial:
            addPlate(.concretePad)
            let markings = SCNNode(geometry: box(
                width: width * 0.42, height: 0.08, depth: 0.7, chamfer: 0, paint: .safetyYellow
            ))
            markings.position = SCNVector3(0, 0.34, plateDepth * 0.28)
            near.addChildNode(markings)
        case .downtown:
            addPlate(.concretePad)
            for x in [-plateWidth * 0.34, plateWidth * 0.34] {
                addPlanter(to: near, x: x, z: plateDepth * 0.34)
            }
        case .parking:
            addPlate(.asphalt)
        case .playerFacility:
            addPlate(.asphalt)
            let welcome = SCNNode(geometry: box(
                width: width * 0.26, height: 0.10, depth: depth * 0.09,
                chamfer: 0.2, paint: .brandBlue
            ))
            welcome.position = SCNVector3(0, 0.34, plateDepth / 2 - depth * 0.05)
            near.addChildNode(welcome)
            addFlag(to: props, x: -plateWidth * 0.40, z: plateDepth * 0.34, paint: .brandGold)
        }
    }

    // MARK: - Shared components

    /// Soft baked contact shadow. The directional shadow map handles the long
    /// cast shadow; this is the tight darkening right under a mass that sells
    /// the contact point.
    private func addContactShadow(
        to parts: AssetParts,
        x: Float,
        z: Float,
        width: Float,
        depth: Float
    ) {
        let limit = parts.context
        let clampedWidth = min(width, limit.innerHalfWidth * 2)
        let clampedDepth = min(depth, limit.innerHalfDepth * 2)
        let key = "contact-\(Int(clampedWidth))x\(Int(clampedDepth))"
        let geometry: SCNGeometry
        if let cached = geometries[key] {
            geometry = cached
        } else {
            let plane = SCNPlane(width: CGFloat(clampedWidth), height: CGFloat(clampedDepth))
            plane.firstMaterial = CityMaterialLibrary.shared.contactShadow()
            geometries[key] = plane
            geometry = plane
        }
        let node = SCNNode(geometry: geometry)
        node.name = "contact-shadow"
        node.eulerAngles.x = -.pi / 2
        node.position = SCNVector3(x, 0.37, z)
        node.castsShadow = false
        parts.root.addChildNode(node)
    }

    private func addDormer(to parent: SCNNode, x: Float, z: Float, y: Float, paint: Paint) {
        let dormer = SCNNode(geometry: box(width: 4.6, height: 3.2, depth: 3.6, chamfer: 0.5, paint: .wallIvory))
        dormer.position = SCNVector3(x, y, z)
        parent.addChildNode(dormer)
        let cap = SCNNode(geometry: box(width: 5.6, height: 0.8, depth: 4.4, chamfer: 0.3, paint: paint))
        cap.position = SCNVector3(x, y + 1.8, z)
        parent.addChildNode(cap)
    }

    private func addChimney(to parent: SCNNode, x: Float, z: Float, top: Float) {
        let stack = SCNNode(geometry: box(width: 2.0, height: 6.0, depth: 2.0, chamfer: 0.3, paint: .wallBrick))
        stack.position = SCNVector3(x, top - 1.6, z)
        parent.addChildNode(stack)
        let cap = SCNNode(geometry: box(width: 2.7, height: 0.6, depth: 2.7, chamfer: 0.2, paint: .wallStone))
        cap.position = SCNVector3(x, top + 1.6, z)
        parent.addChildNode(cap)
    }

    private func addPergola(to parent: SCNNode, x: Float, z: Float, y: Float, width: Float, depth: Float) {
        let beams = SCNNode(geometry: box(width: width, height: 0.6, depth: depth, chamfer: 0.2, paint: .timber))
        beams.position = SCNVector3(x, y + 2.8, z)
        parent.addChildNode(beams)
        for dx in [-width / 2 + 0.7, width / 2 - 0.7] {
            let post = SCNNode(geometry: box(width: 0.8, height: 3.0, depth: 0.8, chamfer: 0.15, paint: .timber))
            post.position = SCNVector3(x + dx, y + 1.5, z)
            parent.addChildNode(post)
        }
    }

    private func addSmokestack(to p: AssetParts, x: Float, z: Float, height: Float, radius: Float) {
        let stack = SCNNode(geometry: cone(
            topRadius: radius * 0.70, bottomRadius: radius, height: height, paint: .wallConcrete
        ))
        stack.position = SCNVector3(x, height / 2, z)
        p.root.addChildNode(stack)
        let band = SCNNode(geometry: cylinder(radius: radius * 0.80, height: 2.4, paint: .brandRed))
        band.position = SCNVector3(x, height - 2.6, z)
        p.near.addChildNode(band)
    }

    private func addSiloRow(to parent: SCNNode, x: Float, z: Float, count: Int, radius: Float, height: Float) {
        for index in 0..<count {
            let silo = SCNNode(geometry: cylinder(radius: radius, height: height, paint: .metalLight))
            silo.position = SCNVector3(x + Float(index) * radius * 2.3, height / 2, z)
            parent.addChildNode(silo)
        }
    }

    private func addToolBay(to parent: SCNNode, x: Float, z: Float) {
        let bench = SCNNode(geometry: box(width: 5.4, height: 1.6, depth: 2.4, chamfer: 0.3, paint: .metalDark))
        bench.position = SCNVector3(x, 1.0, z)
        parent.addChildNode(bench)
        let tyres = SCNNode(geometry: cylinder(radius: 1.6, height: 2.4, paint: .rubber))
        tyres.position = SCNVector3(x + 4.4, 1.2, z)
        parent.addChildNode(tyres)
    }

    /// A tidy asphalt apron with painted bays and a few parked cars.
    private func addParkingApron(to parts: AssetParts, z: Float, width: Float, cars: Int) {
        let strip = SCNNode(geometry: bayLotGeometry(width: width, depth: 11.0, rows: 1))
        strip.position = SCNVector3(0, 0.36, z)
        parts.near.addChildNode(strip)
        let paints: [Paint] = [.brandRed, .glassSky, .wallIvory, .roofCharcoal, .roofNavy, .wallSand]
        for index in Swift.stride(from: 0, to: cars, by: 2) {
            addCar(
                to: parts.props,
                x: -width / 2 + width * (Float(index) + 0.6) / Float(max(1, cars)),
                z: z,
                paint: paints[index % paints.count],
                rotated: false
            )
        }
    }

    /// Display rows in front of a dealership, on a painted apron.
    private func addDisplayForecourt(to parts: AssetParts, z: Float, width: Float, rows: Int, cars: Int) {
        let apron = SCNNode(geometry: bayLotGeometry(
            width: width, depth: Float(rows) * 11.0, rows: rows
        ))
        apron.position = SCNVector3(0, 0.36, z)
        parts.near.addChildNode(apron)

        let paints: [Paint] = [.brandRed, .glassSky, .wallIvory, .roofNavy, .roofCharcoal, .brandGold]
        let perRow = max(1, (cars + rows - 1) / rows)
        for index in 0..<cars {
            let row = index / perRow
            let column = index % perRow
            addCar(
                to: parts.props,
                x: -width / 2 + width * (Float(column) + 0.5) / Float(perRow),
                z: z + (Float(row) - Float(rows - 1) / 2) * 10.0,
                paint: paints[index % paints.count],
                rotated: false
            )
        }
    }

    /// Tall roadside sign — a slim mast, a lit panel and a gold cap for
    /// player-owned sites.
    private func addPylonSign(
        to parts: AssetParts,
        x: Float,
        z: Float,
        height: Float,
        brand: Paint,
        player: Bool
    ) {
        let mast = SCNNode(geometry: box(width: 1.3, height: height, depth: 1.3, chamfer: 0.3, paint: .metalDark))
        mast.position = SCNVector3(x, height / 2, z)
        parts.near.addChildNode(mast)
        let panel = SCNNode(geometry: signPanel(
            width: 7.2, height: 4.4, brand: brand, player: player
        ))
        panel.position = SCNVector3(x, height - 2.4, z)
        parts.near.addChildNode(panel)
        let cap = SCNNode(geometry: box(
            width: 7.0, height: 0.9, depth: 1.5, chamfer: 0.25,
            paint: player ? .brandGold : .signWhite
        ))
        cap.position = SCNVector3(x, height + 0.3, z)
        parts.near.addChildNode(cap)
    }

    /// Nobori: the tall narrow banner every Japanese roadside forecourt is
    /// lined with. Two nodes, and nothing else says "car lot on a trunk road"
    /// as quickly at map zoom.
    private func addFlag(to parent: SCNNode, x: Float, z: Float, paint: Paint) {
        let pole = SCNNode(geometry: cylinder(radius: 0.20, height: 11.0, paint: .metalLight))
        pole.position = SCNVector3(x, 5.5, z)
        parent.addChildNode(pole)
        let banner = SCNNode(geometry: noboriCloth(paint: paint))
        banner.position = SCNVector3(x, 7.4, z + 1.5)
        parent.addChildNode(banner)
    }

    private func noboriCloth(paint: Paint) -> SCNGeometry {
        let key = "nobori-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }
        let geometry = SCNBox(width: 0.4, height: 7.2, length: 2.8, chamferRadius: 0.08)
        let face = CityMaterialLibrary.shared.textured(
            key: "nobori-cloth-\(paint.rawValue)",
            image: CityFacadeArt.noboriTexture(colour: paint.color)
        )
        let edge = CityMaterialLibrary.shared.paint(paint)
        geometry.materials = [face, edge, face, edge, edge, edge]
        geometries[key] = geometry
        return geometry
    }

    private func signPanel(width: Float, height: Float, brand: Paint, player: Bool) -> SCNGeometry {
        let key = "signpanel-\(Int(width * 10))x\(Int(height * 10))-\(brand.rawValue)-\(player ? 1 : 0)"
        if let cached = geometries[key] { return cached }
        let geometry = SCNBox(
            width: CGFloat(width), height: CGFloat(height), length: 1.2, chamferRadius: 0.3
        )
        let face = CityMaterialLibrary.shared.textured(
            key: "sign-panel-\(brand.rawValue)-\(player ? 1 : 0)",
            image: CityFacadeArt.pylonPanelTexture(brand: brand.color, player: player)
        )
        let edge = CityMaterialLibrary.shared.paint(brand)
        geometry.materials = [face, edge, face, edge, edge, edge]
        geometries[key] = geometry
        return geometry
    }

    /// Chunky two-part tree. Two nodes keeps the budget low while still giving
    /// a rounded, hand-modelled silhouette.
    private func addTree(to parent: SCNNode, x: Float, z: Float, scale: Float) {
        let trunk = SCNNode(geometry: cone(
            topRadius: 0.6 * scale, bottomRadius: 1.15 * scale, height: 3.6 * scale, paint: .timber
        ))
        trunk.position = SCNVector3(x, 1.8 * scale, z)
        parent.addChildNode(trunk)
        let canopy = SCNNode(geometry: sphere(radius: 3.8 * scale, paint: .leafMid))
        canopy.position = SCNVector3(x, 6.0 * scale, z)
        canopy.scale = SCNVector3(1.0, 0.86, 1.0)
        parent.addChildNode(canopy)
    }

    private func addStreetTree(to parent: SCNNode, x: Float, z: Float) {
        addTree(to: parent, x: x, z: z, scale: 0.95)
        let planter = SCNNode(geometry: box(width: 5.0, height: 1.1, depth: 5.0, chamfer: 0.35, paint: .wallStone))
        planter.position = SCNVector3(x, 0.9, z)
        parent.addChildNode(planter)
    }

    private func addPlanter(to parent: SCNNode, x: Float, z: Float) {
        let trough = SCNNode(geometry: box(width: 4.8, height: 1.7, depth: 4.8, chamfer: 0.4, paint: .wallStone))
        trough.position = SCNVector3(x, 1.2, z)
        parent.addChildNode(trough)
        let shrub = SCNNode(geometry: sphere(radius: 2.1, paint: .leafDeep))
        shrub.position = SCNVector3(x, 2.7, z)
        shrub.scale = SCNVector3(1.0, 0.70, 1.0)
        parent.addChildNode(shrub)
    }

    private func addHedge(to parent: SCNNode, width: Float, x: Float, z: Float) {
        let hedge = SCNNode(geometry: box(width: width, height: 2.0, depth: 2.2, chamfer: 0.85, paint: .leafDeep))
        hedge.position = SCNVector3(x, 1.35, z)
        parent.addChildNode(hedge)
    }

    private func addWallFence(to parent: SCNNode, width: Float, x: Float, z: Float) {
        let wall = SCNNode(geometry: box(width: width, height: 2.6, depth: 1.1, chamfer: 0.3, paint: .wallStone))
        wall.position = SCNVector3(x, 1.5, z)
        parent.addChildNode(wall)
        let coping = SCNNode(geometry: box(width: width + 0.7, height: 0.45, depth: 1.7, chamfer: 0.18, paint: .wallIvory))
        coping.position = SCNVector3(x, 2.9, z)
        parent.addChildNode(coping)
    }

    private func addPerimeterFence(to parent: SCNNode, width: Float, depth: Float) {
        for (w, d, x, z) in [
            (width, Float(0.6), Float(0), -depth / 2),
            (width, 0.6, 0, depth / 2),
            (0.6, depth, -width / 2, 0),
            (0.6, depth, width / 2, 0)
        ] {
            let rail = SCNNode(geometry: box(width: w, height: 2.4, depth: d, chamfer: 0.16, paint: .metalDark))
            rail.position = SCNVector3(x, 1.5, z)
            parent.addChildNode(rail)
        }
    }

    private func addGardenPath(to parent: SCNNode, x: Float, z: Float, width: Float, depth: Float) {
        let path = SCNNode(geometry: box(width: width, height: 0.16, depth: depth, chamfer: 0.2, paint: .concretePad))
        path.position = SCNVector3(x, 0.38, z)
        parent.addChildNode(path)
    }

    private func addCrateStack(to parent: SCNNode, x: Float, z: Float) {
        let lower = SCNNode(geometry: box(width: 4.8, height: 2.6, depth: 3.6, chamfer: 0.25, paint: .timber))
        lower.position = SCNVector3(x, 1.3, z)
        parent.addChildNode(lower)
        let upper = SCNNode(geometry: box(width: 3.2, height: 2.0, depth: 2.8, chamfer: 0.25, paint: .safetyYellow))
        upper.position = SCNVector3(x - 0.5, 3.6, z + 0.3)
        parent.addChildNode(upper)
    }

    // MARK: - Vehicles

    /// One merged mesh per paint colour: body, cabin glass and wheels in a
    /// single node, which keeps busy forecourts inside the node budget.
    private func addCar(to parent: SCNNode, x: Float, z: Float, paint: Paint, rotated: Bool) {
        let car = SCNNode(geometry: carGeometry(paint: paint))
        car.name = "vehicle:car"
        car.scale = SCNVector3(Self.vehicleScale, Self.vehicleScale, Self.vehicleScale)
        car.position = SCNVector3(x, 0, z)
        if rotated { car.eulerAngles.y = .pi / 2 }
        parent.addChildNode(car)
    }

    private func addTruck(to parent: SCNNode, x: Float, z: Float) {
        let truck = SCNNode(geometry: truckGeometry())
        truck.name = "vehicle:truck"
        truck.scale = SCNVector3(Self.vehicleScale, Self.vehicleScale, Self.vehicleScale)
        truck.position = SCNVector3(x, 0, z)
        parent.addChildNode(truck)
    }

    private func addTrailer(to parent: SCNNode, x: Float, z: Float) {
        let trailer = SCNNode(geometry: trailerGeometry())
        trailer.name = "vehicle:trailer"
        trailer.position = SCNVector3(x, 0, z)
        trailer.scale = SCNVector3(Self.vehicleScale, Self.vehicleScale, Self.vehicleScale)
        parent.addChildNode(trailer)
    }

    private func carGeometry(paint: Paint) -> SCNGeometry {
        let key = "car-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }

        // Length runs along X, width along Z. Values are pre-`vehicleScale`.
        let body = taperedBox(
            lowY: 0.40, highY: 1.30,
            lowHalfWidth: 2.30, lowHalfDepth: 1.14,
            highHalfWidth: 2.16, highHalfDepth: 1.00,
            capTop: false
        )
        let cabin = taperedBox(
            lowY: 1.26, highY: 2.06,
            lowHalfWidth: 1.44, lowHalfDepth: 0.98,
            highHalfWidth: 1.02, highHalfDepth: 0.80,
            offsetX: -0.20,
            capTop: true
        )
        var wheels: [[SCNVector3]] = []
        for zSign in [-1.0 as Float, 1.0] {
            wheels.append(contentsOf: taperedBox(
                lowY: 0.04, highY: 0.60,
                lowHalfWidth: 1.90, lowHalfDepth: 0.20,
                highHalfWidth: 1.90, highHalfDepth: 0.20,
                offsetZ: zSign * 1.04,
                capTop: true
            ))
        }
        let geometry = facetedGeometry(faceGroups: [
            (body, CityMaterialLibrary.shared.paint(paint)),
            (cabin, CityMaterialLibrary.shared.paint(.glassDeep)),
            (wheels, CityMaterialLibrary.shared.paint(.rubber))
        ])
        geometries[key] = geometry
        return geometry
    }

    private func truckGeometry() -> SCNGeometry {
        let key = "truck-merged"
        if let cached = geometries[key] { return cached }
        let cab = taperedBox(
            lowY: 0.70, highY: 3.10,
            lowHalfWidth: 1.10, lowHalfDepth: 1.28,
            highHalfWidth: 1.00, highHalfDepth: 1.16,
            offsetX: -2.90, capTop: true
        )
        let cargo = taperedBox(
            lowY: 0.90, highY: 3.60,
            lowHalfWidth: 3.00, lowHalfDepth: 1.30,
            highHalfWidth: 3.00, highHalfDepth: 1.30,
            offsetX: 0.90, capTop: true
        )
        var wheels: [[SCNVector3]] = []
        for zSign in [-1.0 as Float, 1.0] {
            wheels.append(contentsOf: taperedBox(
                lowY: 0.04, highY: 0.80,
                lowHalfWidth: 3.50, lowHalfDepth: 0.24,
                highHalfWidth: 3.50, highHalfDepth: 0.24,
                offsetZ: zSign * 1.14, capTop: true
            ))
        }
        let geometry = facetedGeometry(faceGroups: [
            (cab, CityMaterialLibrary.shared.paint(.brandBlue)),
            (cargo, CityMaterialLibrary.shared.paint(.wallIvory)),
            (wheels, CityMaterialLibrary.shared.paint(.rubber))
        ])
        geometries[key] = geometry
        return geometry
    }

    private func trailerGeometry() -> SCNGeometry {
        let key = "trailer-merged"
        if let cached = geometries[key] { return cached }
        let box = taperedBox(
            lowY: 1.30, highY: 4.00,
            lowHalfWidth: 3.60, lowHalfDepth: 1.30,
            highHalfWidth: 3.60, highHalfDepth: 1.30,
            capTop: true
        )
        var wheels: [[SCNVector3]] = []
        for zSign in [-1.0 as Float, 1.0] {
            wheels.append(contentsOf: taperedBox(
                lowY: 0.04, highY: 1.00,
                lowHalfWidth: 1.40, lowHalfDepth: 0.24,
                highHalfWidth: 1.40, highHalfDepth: 0.24,
                offsetX: 2.00, offsetZ: zSign * 1.14, capTop: true
            ))
        }
        let geometry = facetedGeometry(faceGroups: [
            (box, CityMaterialLibrary.shared.paint(.metalLight)),
            (wheels, CityMaterialLibrary.shared.paint(.rubber))
        ])
        geometries[key] = geometry
        return geometry
    }

    private func signBoard(width: Float, height: Float) -> SCNGeometry {
        let key = "sign-\(Int(width * 10))x\(Int(height * 10))"
        if let cached = geometries[key] { return cached }
        let geometry = SCNBox(
            width: CGFloat(width), height: CGFloat(height), length: 1.0, chamferRadius: 0.3
        )
        let face = CityMaterialLibrary.shared.textured(
            key: "dealer-sign", image: CityFacadeArt.dealerSignTexture()
        )
        let side = CityMaterialLibrary.shared.paint(.brandBlue)
        geometry.materials = [face, side, face, side, side, side]
        geometries[key] = geometry
        return geometry
    }

    // MARK: - Geometry cache

    private func box(width: Float, height: Float, depth: Float, chamfer: Float, paint: Paint) -> SCNGeometry {
        let key = "box-\(Int((width * 100).rounded()))-\(Int((height * 100).rounded()))-\(Int((depth * 100).rounded()))-\(Int((chamfer * 100).rounded()))-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }
        let geometry = SCNBox(
            width: CGFloat(width), height: CGFloat(height), length: CGFloat(depth),
            chamferRadius: CGFloat(max(0, min(chamfer, min(width, min(height, depth)) / 2.05)))
        )
        geometry.chamferSegmentCount = 3
        geometry.firstMaterial = CityMaterialLibrary.shared.paint(paint)
        geometries[key] = geometry
        return geometry
    }

    private func cylinder(radius: Float, height: Float, paint: Paint) -> SCNGeometry {
        let key = "cyl-\(Int((radius * 100).rounded()))-\(Int((height * 100).rounded()))-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }
        let geometry = SCNCylinder(radius: CGFloat(radius), height: CGFloat(height))
        geometry.radialSegmentCount = 14
        geometry.firstMaterial = CityMaterialLibrary.shared.paint(paint)
        geometries[key] = geometry
        return geometry
    }

    private func cone(topRadius: Float, bottomRadius: Float, height: Float, paint: Paint) -> SCNGeometry {
        let key = "cone-\(Int((topRadius * 100).rounded()))-\(Int((bottomRadius * 100).rounded()))-\(Int((height * 100).rounded()))-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }
        let geometry = SCNCone(
            topRadius: CGFloat(topRadius), bottomRadius: CGFloat(bottomRadius), height: CGFloat(height)
        )
        geometry.radialSegmentCount = 12
        geometry.firstMaterial = CityMaterialLibrary.shared.paint(paint)
        geometries[key] = geometry
        return geometry
    }

    private func sphere(radius: Float, paint: Paint) -> SCNGeometry {
        let key = "sphere-\(Int((radius * 100).rounded()))-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }
        let geometry = SCNSphere(radius: CGFloat(radius))
        geometry.segmentCount = 12
        geometry.firstMaterial = CityMaterialLibrary.shared.paint(paint)
        geometries[key] = geometry
        return geometry
    }

    /// Wall box whose four elevations carry baked facade artwork.
    private func facadeBox(
        width: Float,
        height: Float,
        depth: Float,
        chamfer: Float,
        wall: Paint,
        style: CityFacadeArt.Style
    ) -> SCNGeometry {
        let key = "facade-\(Int((width * 100).rounded()))-\(Int((height * 100).rounded()))-\(Int((depth * 100).rounded()))-\(wall.rawValue)-\(style.cacheKey)"
        if let cached = geometries[key] { return cached }
        let geometry = SCNBox(
            width: CGFloat(width), height: CGFloat(height), length: CGFloat(depth),
            chamferRadius: CGFloat(max(0, min(chamfer, min(width, min(height, depth)) / 2.05)))
        )
        geometry.chamferSegmentCount = 3
        let front = facadeMaterial(wall: wall, style: style, wide: true)
        let side = facadeMaterial(wall: wall, style: style, wide: false)
        let roof = CityMaterialLibrary.shared.paint(.roofCharcoal)
        let underside = CityMaterialLibrary.shared.paint(.wallStone)
        // SCNBox side order: +z, +x, -z, -x, top, bottom.
        geometry.materials = [front, side, front, side, roof, underside]
        geometries[key] = geometry
        return geometry
    }

    private func facadeMaterial(wall: Paint, style: CityFacadeArt.Style, wide: Bool) -> SCNMaterial {
        CityMaterialLibrary.shared.textured(
            key: "facade-\(wall.rawValue)-\(style.cacheKey)-\(wide ? "w" : "n")",
            image: CityFacadeArt.texture(style: style, wall: wall.color, wide: wide)
        )
    }

    /// Painted parking bays on a thin slab, baked as one geometry.
    private func bayLotGeometry(width: Float, depth: Float, rows: Int) -> SCNGeometry {
        let key = "baylot-\(Int(width))x\(Int(depth))x\(rows)"
        if let cached = geometries[key] { return cached }
        let geometry = SCNBox(width: CGFloat(width), height: 0.24, length: CGFloat(depth), chamferRadius: 0.12)
        let top = CityMaterialLibrary.shared.textured(
            key: "parking-bays-\(rows)", image: CityFacadeArt.parkingBayTexture(rows: rows)
        )
        let side = CityMaterialLibrary.shared.paint(.asphalt)
        geometry.materials = [side, side, side, side, top, side]
        geometries[key] = geometry
        return geometry
    }

    // MARK: - Faceted roof solids

    /// Every pitched roof gets this much vertical eave board before the slope
    /// starts, so the overhang casts a readable shadow line on the wall.
    fileprivate static let eaveThickness: Float = 1.5

    private func hipRoof(width: Float, depth: Float, rise: Float, paint: Paint) -> SCNGeometry {
        let key = "hip-\(Int(width * 10))-\(Int(depth * 10))-\(Int(rise * 10))-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }

        let hw = width / 2
        let hd = depth / 2
        let eave = Self.eaveThickness
        let ridgeHalf = max(0.8, (width - depth) / 2)
        let low = [
            SCNVector3(-hw, 0, -hd), SCNVector3(hw, 0, -hd),
            SCNVector3(hw, 0, hd), SCNVector3(-hw, 0, hd)
        ]
        let mid = low.map { SCNVector3($0.x, eave, $0.z) }
        let ridgeA = SCNVector3(-ridgeHalf, eave + rise, 0)
        let ridgeB = SCNVector3(ridgeHalf, eave + rise, 0)

        var faces: [[SCNVector3]] = []
        for index in 0..<4 {
            let next = (index + 1) % 4
            faces.append([low[index], low[next], mid[next], mid[index]])
        }
        faces.append([mid[0], mid[1], ridgeB, ridgeA])
        faces.append([mid[2], mid[3], ridgeA, ridgeB])
        faces.append([mid[1], mid[2], ridgeB])
        faces.append([mid[3], mid[0], ridgeA])
        faces.append([low[3], low[2], low[1], low[0]])

        let geometry = facetedGeometry(faces: faces, paint: paint)
        geometries[key] = geometry
        return geometry
    }

    private func gableRoof(width: Float, depth: Float, rise: Float, paint: Paint) -> SCNGeometry {
        let key = "gable-\(Int(width * 10))-\(Int(depth * 10))-\(Int(rise * 10))-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }

        let hw = width / 2
        let hd = depth / 2
        let eave = Self.eaveThickness
        let low = [
            SCNVector3(-hw, 0, -hd), SCNVector3(hw, 0, -hd),
            SCNVector3(hw, 0, hd), SCNVector3(-hw, 0, hd)
        ]
        let mid = low.map { SCNVector3($0.x, eave, $0.z) }
        let ridgeA = SCNVector3(-hw, eave + rise, 0)
        let ridgeB = SCNVector3(hw, eave + rise, 0)

        var faces: [[SCNVector3]] = []
        for index in 0..<4 {
            let next = (index + 1) % 4
            faces.append([low[index], low[next], mid[next], mid[index]])
        }
        faces.append([mid[0], mid[1], ridgeB, ridgeA])
        faces.append([mid[2], mid[3], ridgeA, ridgeB])
        faces.append([mid[1], mid[2], ridgeB])
        faces.append([mid[3], mid[0], ridgeA])
        faces.append([low[3], low[2], low[1], low[0]])

        let geometry = facetedGeometry(faces: faces, paint: paint)
        geometries[key] = geometry
        return geometry
    }

    /// Single-pitch roof, high at the back and low toward the street.
    private func shedRoof(width: Float, depth: Float, rise: Float, paint: Paint) -> SCNGeometry {
        let key = "shed-\(Int(width * 10))-\(Int(depth * 10))-\(Int(rise * 10))-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }

        let hw = width / 2
        let hd = depth / 2
        let eave = Self.eaveThickness
        let low = [
            SCNVector3(-hw, 0, -hd), SCNVector3(hw, 0, -hd),
            SCNVector3(hw, 0, hd), SCNVector3(-hw, 0, hd)
        ]
        let top = [
            SCNVector3(-hw, eave + rise, -hd), SCNVector3(hw, eave + rise, -hd),
            SCNVector3(hw, eave, hd), SCNVector3(-hw, eave, hd)
        ]
        var faces: [[SCNVector3]] = []
        for index in 0..<4 {
            let next = (index + 1) % 4
            faces.append([low[index], low[next], top[next], top[index]])
        }
        faces.append([top[0], top[1], top[2], top[3]])
        faces.append([low[3], low[2], low[1], low[0]])

        let geometry = facetedGeometry(faces: faces, paint: paint)
        geometries[key] = geometry
        return geometry
    }

    /// Curved barrel vault — reads as a modern service building and softens a
    /// street that would otherwise be all straight ridges.
    private func barrelRoof(width: Float, depth: Float, rise: Float, paint: Paint) -> SCNGeometry {
        let key = "barrel-\(Int(width * 10))-\(Int(depth * 10))-\(Int(rise * 10))-\(paint.rawValue)"
        if let cached = geometries[key] { return cached }

        let hw = width / 2
        let hd = depth / 2
        let eave = Self.eaveThickness
        let segments = 7
        let arc: [SCNVector3] = (0...segments).map { index in
            let angle = Float.pi * Float(index) / Float(segments)
            return SCNVector3(0, eave + sin(angle) * rise, -hd * cos(angle))
        }

        var faces: [[SCNVector3]] = []
        let low = [
            SCNVector3(-hw, 0, -hd), SCNVector3(hw, 0, -hd),
            SCNVector3(hw, 0, hd), SCNVector3(-hw, 0, hd)
        ]
        let mid = low.map { SCNVector3($0.x, eave, $0.z) }
        for index in 0..<4 {
            let next = (index + 1) % 4
            faces.append([low[index], low[next], mid[next], mid[index]])
        }
        for index in 0..<segments {
            let a = arc[index]
            let b = arc[index + 1]
            faces.append([
                SCNVector3(-hw, a.y, a.z), SCNVector3(hw, a.y, a.z),
                SCNVector3(hw, b.y, b.z), SCNVector3(-hw, b.y, b.z)
            ])
        }
        // Gable ends closing the vault.
        for sign in [-1.0 as Float, 1.0] {
            let end: [SCNVector3] = arc.map { SCNVector3(hw * sign, $0.y, $0.z) }
            faces.append(end)
        }
        faces.append([low[3], low[2], low[1], low[0]])

        let geometry = facetedGeometry(faces: faces, paint: paint)
        geometries[key] = geometry
        return geometry
    }

    /// North-lit factory roof, built in two passes: the sloping panels and the
    /// vertical glazing between them.
    fileprivate enum SawtoothPart: String, CaseIterable {
        case slopes, glazing
    }

    private func sawtoothRoof(
        width: Float, depth: Float, teeth: Int, rise: Float, part: SawtoothPart
    ) -> SCNGeometry {
        let key = "saw-\(Int(width * 10))-\(Int(depth * 10))-\(teeth)-\(Int(rise * 10))-\(part.rawValue)"
        if let cached = geometries[key] { return cached }

        let halfWidth = width / 2
        let halfDepth = depth / 2
        let toothWidth = width / Float(teeth)
        var faces: [[SCNVector3]] = []
        for index in 0..<teeth {
            let x0 = -halfWidth + Float(index) * toothWidth
            let x1 = x0 + toothWidth
            switch part {
            case .slopes:
                faces.append([
                    SCNVector3(x0, 0, -halfDepth),
                    SCNVector3(x1, rise, -halfDepth),
                    SCNVector3(x1, rise, halfDepth),
                    SCNVector3(x0, 0, halfDepth)
                ])
            case .glazing:
                faces.append([
                    SCNVector3(x1, rise, -halfDepth),
                    SCNVector3(x1, 0, -halfDepth),
                    SCNVector3(x1, 0, halfDepth),
                    SCNVector3(x1, rise, halfDepth)
                ])
            }
        }
        let geometry = facetedGeometry(
            faces: faces, paint: part == .slopes ? .roofSlate : .glassSky
        )
        geometries[key] = geometry
        return geometry
    }

    // MARK: - Mesh helpers

    /// Side (and optionally top) faces of a box whose top rectangle may be
    /// smaller than its bottom one. Used for vehicle bodies and cabins.
    private func taperedBox(
        lowY: Float,
        highY: Float,
        lowHalfWidth: Float,
        lowHalfDepth: Float,
        highHalfWidth: Float,
        highHalfDepth: Float,
        offsetX: Float = 0,
        offsetZ: Float = 0,
        capTop: Bool
    ) -> [[SCNVector3]] {
        let low = [
            SCNVector3(offsetX - lowHalfWidth, lowY, offsetZ - lowHalfDepth),
            SCNVector3(offsetX + lowHalfWidth, lowY, offsetZ - lowHalfDepth),
            SCNVector3(offsetX + lowHalfWidth, lowY, offsetZ + lowHalfDepth),
            SCNVector3(offsetX - lowHalfWidth, lowY, offsetZ + lowHalfDepth)
        ]
        let high = [
            SCNVector3(offsetX - highHalfWidth, highY, offsetZ - highHalfDepth),
            SCNVector3(offsetX + highHalfWidth, highY, offsetZ - highHalfDepth),
            SCNVector3(offsetX + highHalfWidth, highY, offsetZ + highHalfDepth),
            SCNVector3(offsetX - highHalfWidth, highY, offsetZ + highHalfDepth)
        ]
        var faces: [[SCNVector3]] = []
        for index in 0..<4 {
            let next = (index + 1) % 4
            faces.append([low[index], low[next], high[next], high[index]])
        }
        if capTop { faces.append([high[0], high[1], high[2], high[3]]) }
        return faces
    }

    private func facetedGeometry(faces: [[SCNVector3]], paint: Paint) -> SCNGeometry {
        facetedGeometry(faceGroups: [(faces, CityMaterialLibrary.shared.paint(paint))])
    }

    private func facetedGeometry(
        faceGroups: [([[SCNVector3]], SCNMaterial)]
    ) -> SCNGeometry {
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var elements: [SCNGeometryElement] = []
        var elementMaterials: [SCNMaterial] = []

        // Back-face culling depends on triangle winding, so every face is
        // re-wound to face away from the shape's centroid before indexing.
        let allVertices = faceGroups.flatMap { $0.0.flatMap { $0 } }
        let count = Float(max(1, allVertices.count))
        let centroid = allVertices.reduce(SCNVector3Zero) {
            SCNVector3($0.x + $1.x / count, $0.y + $1.y / count, $0.z + $1.z / count)
        }

        for (faces, faceMaterial) in faceGroups {
            var indices: [UInt32] = []
            for rawFace in faces {
                guard rawFace.count >= 3 else { continue }
                var face = rawFace
                var normal = faceNormal(face)
                let faceCount = Float(face.count)
                let faceCenter = face.reduce(SCNVector3Zero) {
                    SCNVector3($0.x + $1.x / faceCount, $0.y + $1.y / faceCount, $0.z + $1.z / faceCount)
                }
                let outward = SCNVector3(
                    faceCenter.x - centroid.x,
                    faceCenter.y - centroid.y,
                    faceCenter.z - centroid.z
                )
                if normal.x * outward.x + normal.y * outward.y + normal.z * outward.z < 0 {
                    face.reverse()
                    normal = SCNVector3(-normal.x, -normal.y, -normal.z)
                }
                let start = UInt32(vertices.count)
                vertices.append(contentsOf: face)
                normals.append(contentsOf: Array(repeating: normal, count: face.count))
                for index in 1..<(face.count - 1) {
                    indices.append(start)
                    indices.append(start + UInt32(index))
                    indices.append(start + UInt32(index + 1))
                }
            }
            elements.append(SCNGeometryElement(indices: indices, primitiveType: .triangles))
            elementMaterials.append(faceMaterial)
        }

        let geometry = SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: vertices),
                SCNGeometrySource(normals: normals)
            ],
            elements: elements
        )
        geometry.materials = elementMaterials
        return geometry
    }

    private func faceNormal(_ face: [SCNVector3]) -> SCNVector3 {
        let a = face[0]
        let b = face[1]
        let c = face[2]
        let ab = SCNVector3(b.x - a.x, b.y - a.y, b.z - a.z)
        let ac = SCNVector3(c.x - a.x, c.y - a.y, c.z - a.z)
        var normal = SCNVector3(
            ab.y * ac.z - ab.z * ac.y,
            ab.z * ac.x - ab.x * ac.z,
            ab.x * ac.y - ab.y * ac.x
        )
        let length = max(0.0001, sqrt(normal.x * normal.x + normal.y * normal.y + normal.z * normal.z))
        normal.x /= length
        normal.y /= length
        normal.z /= length
        return normal
    }
}

// MARK: - Facade artwork

/// Baked elevations. Drawing windows, sills, shopfronts and awnings into a
/// texture buys an enormous amount of apparent detail for zero extra geometry,
/// and the vertical gradient in every sheet doubles as free ambient occlusion.
@MainActor
enum CityFacadeArt {
    enum Style {
        case punched(floors: Int, columns: Int, balconies: Bool)
        case ribbon(floors: Int)
        case curtain(floors: Int)
        case shopfront(fascia: CityPalette, awning: Bool)
        case showroom(fascia: CityPalette, floors: Int)
        case rollerDoors(count: Int)
        case parkingDecks(levels: Int)
        case cottage(storeys: Int)
        case stairCore
        case industrialWall
        case blank

        var cacheKey: String {
            switch self {
            case .punched(let floors, let columns, let balconies):
                "p\(floors)-\(columns)-\(balconies ? 1 : 0)"
            case .ribbon(let floors): "r\(floors)"
            case .curtain(let floors): "c\(floors)"
            case .shopfront(let fascia, let awning): "s\(fascia.rawValue)-\(awning ? 1 : 0)"
            case .showroom(let fascia, let floors): "m\(fascia.rawValue)-\(floors)"
            case .rollerDoors(let count): "d\(count)"
            case .parkingDecks(let levels): "k\(levels)"
            case .cottage(let storeys): "h\(storeys)"
            case .stairCore: "x"
            case .industrialWall: "i"
            case .blank: "b"
            }
        }

        /// Tower slices only know their storey count once their height is
        /// resolved, so the caller re-stamps it here.
        static func resolvingFloors(_ style: Style, floors: Int) -> Style {
            switch style {
            case .punched(_, let columns, let balconies):
                .punched(floors: floors, columns: columns, balconies: balconies)
            case .ribbon: .ribbon(floors: floors)
            case .curtain: .curtain(floors: floors)
            default: style
            }
        }
    }

    private static var cache: [String: UIImage] = [:]

    static func texture(style: Style, wall: UIColor, wide: Bool) -> UIImage {
        let key = "\(style.cacheKey)-\(wall.description)-\(wide ? "w" : "n")"
        if let image = cache[key] { return image }

        let size = CGSize(width: wide ? 320 : 208, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            drawWallBase(wall: wall, size: size, context: context.cgContext)
            draw(style: style, size: size, context: context.cgContext)
            drawGroundShade(size: size, context: context.cgContext)
        }
        cache[key] = image
        return image
    }

    // Shared ink.
    private static let glass = UIColor(red: 0.16, green: 0.27, blue: 0.36, alpha: 1)
    private static let glassLit = UIColor(red: 0.53, green: 0.73, blue: 0.84, alpha: 1)
    private static let glassWarm = UIColor(red: 0.98, green: 0.85, blue: 0.58, alpha: 1)
    private static let mullion = UIColor(white: 0.98, alpha: 0.82)
    private static let recess = UIColor(red: 0.18, green: 0.16, blue: 0.20, alpha: 0.45)

    /// Base plaster with a top-lit vertical gradient and a little grain.
    private static func drawWallBase(wall: UIColor, size: CGSize, context: CGContext) {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        wall.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let top = UIColor(
            hue: hue, saturation: max(0, saturation - 0.05),
            brightness: min(1, brightness * 1.07), alpha: 1
        )
        let bottom = UIColor(
            hue: hue, saturation: min(1, saturation + 0.06),
            brightness: brightness * 0.86, alpha: 1
        )
        let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [top.cgColor, wall.cgColor, bottom.cgColor] as CFArray,
            locations: [0, 0.55, 1]
        )!
        context.drawLinearGradient(
            gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: []
        )

        var generator = CityGroundArt.SeededGenerator(seed: 97)
        for _ in 0..<110 {
            let tone = generator.unit() > 0.5
                ? UIColor(white: 1, alpha: 0.05)
                : UIColor(white: 0, alpha: 0.045)
            tone.setFill()
            UIRectFill(CGRect(
                x: generator.unit() * size.width,
                y: generator.unit() * size.height,
                width: 2 + generator.unit() * 5,
                height: 2 + generator.unit() * 5
            ))
        }
    }

    /// Contact shade along the bottom of every elevation.
    private static func drawGroundShade(size: CGSize, context: CGContext) {
        let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                UIColor(red: 0.12, green: 0.14, blue: 0.24, alpha: 0.0).cgColor,
                UIColor(red: 0.12, green: 0.14, blue: 0.24, alpha: 0.28).cgColor
            ] as CFArray,
            locations: [0, 1]
        )!
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: size.height * 0.74),
            end: CGPoint(x: 0, y: size.height),
            options: []
        )
    }

    private static func drawWindow(_ rect: CGRect, lit: Bool, sill: Bool) {
        recess.setFill()
        UIRectFill(rect.insetBy(dx: -2.5, dy: -2.5))
        (lit ? glassLit : glass).setFill()
        UIRectFill(rect)
        // Diagonal sky reflection.
        UIColor(white: 1, alpha: 0.20).setFill()
        let highlight = UIBezierPath()
        highlight.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        highlight.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        highlight.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        highlight.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        highlight.close()
        highlight.fill()
        if sill {
            UIColor(white: 1, alpha: 0.85).setFill()
            UIRectFill(CGRect(x: rect.minX - 3, y: rect.maxY + 1, width: rect.width + 6, height: 2.6))
        }
    }

    private static func draw(style: Style, size: CGSize, context: CGContext) {
        switch style {
        case .punched(let floors, let columns, let balconies):
            let rows = max(1, floors)
            let columnCount = max(1, columns)
            let marginY = size.height * 0.05
            let floorHeight = (size.height - marginY * 2) / CGFloat(rows)
            let columnWidth = size.width / CGFloat(columnCount)
            for floor in 0..<rows {
                let y = marginY + CGFloat(floor) * floorHeight
                for column in 0..<columnCount {
                    let x = CGFloat(column) * columnWidth
                    drawWindow(
                        CGRect(
                            x: x + columnWidth * 0.24,
                            y: y + floorHeight * 0.18,
                            width: columnWidth * 0.52,
                            height: floorHeight * 0.48
                        ),
                        lit: (floor * 3 + column * 5).isMultiple(of: 4),
                        sill: !balconies
                    )
                }
                if balconies {
                    UIColor(white: 1, alpha: 0.88).setFill()
                    UIRectFill(CGRect(x: 0, y: y + floorHeight * 0.70, width: size.width, height: 4))
                    UIColor(white: 0, alpha: 0.16).setFill()
                    UIRectFill(CGRect(x: 0, y: y + floorHeight * 0.74, width: size.width, height: 5))
                }
            }

        case .ribbon(let floors):
            let rows = max(1, floors)
            let floorHeight = size.height / CGFloat(rows + 1)
            for floor in 0..<rows {
                let y = floorHeight * (0.6 + CGFloat(floor))
                let band = CGRect(x: 8, y: y, width: size.width - 16, height: floorHeight * 0.46)
                recess.setFill()
                UIRectFill(band.insetBy(dx: -3, dy: -3))
                glass.setFill()
                UIRectFill(band)
                UIColor(white: 1, alpha: 0.22).setFill()
                UIRectFill(CGRect(x: band.minX, y: band.minY, width: band.width, height: band.height * 0.4))
                mullion.setFill()
                var x = band.minX
                while x < band.maxX {
                    UIRectFill(CGRect(x: x, y: band.minY, width: 2.2, height: band.height))
                    x += size.width / 11
                }
                UIColor(white: 1, alpha: 0.9).setFill()
                UIRectFill(CGRect(x: 4, y: band.maxY + 2, width: size.width - 8, height: 3))
            }

        case .curtain(let floors):
            let rows = max(2, floors)
            glass.setFill()
            UIRectFill(CGRect(x: 3, y: 3, width: size.width - 6, height: size.height - 6))
            // Big diagonal sky reflection across the whole elevation.
            UIColor(red: 0.74, green: 0.87, blue: 0.95, alpha: 0.40).setFill()
            context.beginPath()
            context.move(to: CGPoint(x: 0, y: size.height * 0.16))
            context.addLine(to: CGPoint(x: size.width, y: 0))
            context.addLine(to: CGPoint(x: size.width, y: size.height * 0.34))
            context.addLine(to: CGPoint(x: 0, y: size.height * 0.52))
            context.closePath()
            context.fillPath()
            UIColor(red: 0.96, green: 0.86, blue: 0.62, alpha: 0.16).setFill()
            context.beginPath()
            context.move(to: CGPoint(x: 0, y: size.height * 0.70))
            context.addLine(to: CGPoint(x: size.width, y: size.height * 0.56))
            context.addLine(to: CGPoint(x: size.width, y: size.height * 0.74))
            context.addLine(to: CGPoint(x: 0, y: size.height * 0.88))
            context.closePath()
            context.fillPath()
            // Spandrel + mullion grid.
            for floor in 0...rows {
                let y = 3 + (size.height - 6) * CGFloat(floor) / CGFloat(rows)
                UIColor(white: 0.16, alpha: 0.55).setFill()
                UIRectFill(CGRect(x: 3, y: y - 3, width: size.width - 6, height: 6))
                mullion.setFill()
                UIRectFill(CGRect(x: 3, y: y - 1, width: size.width - 6, height: 2))
            }
            mullion.withAlphaComponent(0.55).setFill()
            for column in 0...9 {
                let x = 3 + (size.width - 6) * CGFloat(column) / 9
                UIRectFill(CGRect(x: x - 1, y: 3, width: 2, height: size.height - 6))
            }

        case .shopfront(let fascia, let awning):
            let window = CGRect(
                x: size.width * 0.05, y: size.height * 0.40,
                width: size.width * 0.90, height: size.height * 0.54
            )
            recess.setFill()
            UIRectFill(window.insetBy(dx: -4, dy: -4))
            glass.setFill()
            UIRectFill(window)
            glassWarm.withAlphaComponent(0.55).setFill()
            UIRectFill(CGRect(x: window.minX, y: window.midY, width: window.width, height: window.height / 2))
            UIColor(white: 1, alpha: 0.22).setFill()
            UIRectFill(CGRect(x: window.minX, y: window.minY, width: window.width, height: window.height * 0.30))
            mullion.setFill()
            for index in 1..<6 {
                let x = window.minX + window.width * CGFloat(index) / 6
                UIRectFill(CGRect(x: x - 1.4, y: window.minY, width: 2.8, height: window.height))
            }
            UIColor(white: 0.10, alpha: 0.45).setFill()
            UIRectFill(CGRect(
                x: size.width * 0.42, y: size.height * 0.58,
                width: size.width * 0.16, height: size.height * 0.36
            ))

            if awning {
                let strip = CGRect(x: 0, y: size.height * 0.34, width: size.width, height: size.height * 0.09)
                fascia.color.setFill()
                UIRectFill(strip)
                UIColor(white: 1, alpha: 0.85).setFill()
                var x: CGFloat = 0
                while x < size.width {
                    UIRectFill(CGRect(x: x, y: strip.minY, width: strip.width / 18, height: strip.height))
                    x += strip.width / 9
                }
                UIColor(white: 0, alpha: 0.22).setFill()
                UIRectFill(CGRect(x: 0, y: strip.maxY, width: size.width, height: 5))
            }
            fascia.color.setFill()
            UIRectFill(CGRect(x: 0, y: size.height * 0.08, width: size.width, height: size.height * 0.20))
            UIColor(white: 0, alpha: 0.16).setFill()
            UIRectFill(CGRect(x: 0, y: size.height * 0.26, width: size.width, height: 5))
            UIColor(white: 1, alpha: 0.94).setFill()
            UIRectFill(CGRect(
                x: size.width * 0.24, y: size.height * 0.135,
                width: size.width * 0.52, height: size.height * 0.075
            ))

        case .showroom(let fascia, let floors):
            let glazing = CGRect(
                x: size.width * 0.04, y: size.height * 0.22,
                width: size.width * 0.92, height: size.height * 0.72
            )
            recess.setFill()
            UIRectFill(glazing.insetBy(dx: -4, dy: -4))
            glass.setFill()
            UIRectFill(glazing)
            UIColor(red: 0.72, green: 0.86, blue: 0.94, alpha: 0.45).setFill()
            context.beginPath()
            context.move(to: CGPoint(x: glazing.minX, y: glazing.minY + glazing.height * 0.42))
            context.addLine(to: CGPoint(x: glazing.maxX, y: glazing.minY))
            context.addLine(to: CGPoint(x: glazing.maxX, y: glazing.minY + glazing.height * 0.30))
            context.addLine(to: CGPoint(x: glazing.minX, y: glazing.minY + glazing.height * 0.72))
            context.closePath()
            context.fillPath()
            glassWarm.withAlphaComponent(0.34).setFill()
            UIRectFill(CGRect(
                x: glazing.minX, y: glazing.maxY - glazing.height * 0.28,
                width: glazing.width, height: glazing.height * 0.28
            ))
            mullion.setFill()
            for index in 1..<7 {
                let x = glazing.minX + glazing.width * CGFloat(index) / 7
                UIRectFill(CGRect(x: x - 1.6, y: glazing.minY, width: 3.2, height: glazing.height))
            }
            if floors > 1 {
                mullion.setFill()
                UIRectFill(CGRect(x: glazing.minX, y: glazing.midY - 2, width: glazing.width, height: 4))
            }
            fascia.color.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.17))
            UIColor(white: 0, alpha: 0.18).setFill()
            UIRectFill(CGRect(x: 0, y: size.height * 0.16, width: size.width, height: 5))

        case .rollerDoors(let count):
            let doors = max(1, count)
            let doorWidth = size.width / CGFloat(doors)
            for index in 0..<doors {
                let x = CGFloat(index) * doorWidth
                let door = CGRect(
                    x: x + doorWidth * 0.13,
                    y: size.height * 0.30,
                    width: doorWidth * 0.74,
                    height: size.height * 0.64
                )
                UIColor(white: 0.24, alpha: 1).setFill()
                UIRectFill(door.insetBy(dx: -3.5, dy: -3.5))
                let shutter = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [
                        UIColor(white: 0.76, alpha: 1).cgColor,
                        UIColor(white: 0.56, alpha: 1).cgColor
                    ] as CFArray,
                    locations: [0, 1]
                )!
                context.saveGState()
                context.clip(to: door)
                context.drawLinearGradient(
                    shutter,
                    start: CGPoint(x: door.minX, y: door.minY),
                    end: CGPoint(x: door.minX, y: door.maxY),
                    options: []
                )
                context.restoreGState()
                UIColor(white: 0.34, alpha: 0.55).setFill()
                var y = door.minY + 5
                while y < door.maxY {
                    UIRectFill(CGRect(x: door.minX, y: y, width: door.width, height: 2))
                    y += 9
                }
                UIColor(white: 0, alpha: 0.24).setFill()
                UIRectFill(CGRect(x: door.minX, y: door.minY, width: door.width, height: 6))
            }
            UIColor(white: 1, alpha: 0.5).setFill()
            UIRectFill(CGRect(x: 0, y: size.height * 0.22, width: size.width, height: 4))

        case .parkingDecks(let levels):
            let rows = max(1, levels)
            let levelHeight = size.height / CGFloat(rows)
            for level in 0..<rows {
                let y = CGFloat(level) * levelHeight
                let opening = CGRect(
                    x: 6, y: y + levelHeight * 0.26,
                    width: size.width - 12, height: levelHeight * 0.46
                )
                UIColor(white: 0.10, alpha: 1).setFill()
                UIRectFill(opening)
                UIColor(white: 0.32, alpha: 1).setFill()
                UIRectFill(CGRect(x: opening.minX, y: opening.maxY - 4, width: opening.width, height: 4))
                UIColor(white: 0.88, alpha: 1).setFill()
                UIRectFill(CGRect(x: 0, y: y + levelHeight * 0.74, width: size.width, height: levelHeight * 0.20))
                UIColor(white: 0, alpha: 0.14).setFill()
                UIRectFill(CGRect(x: 0, y: y + levelHeight * 0.92, width: size.width, height: 4))
            }

        case .cottage(let storeys):
            let rows = max(1, min(2, storeys))
            let windowWidth = size.width * 0.16
            let windowHeight = size.height * (rows == 2 ? 0.19 : 0.26)
            let tops: [CGFloat] = rows == 2 ? [0.15, 0.50] : [0.34]
            for top in tops {
                for x in [size.width * 0.13, size.width * 0.68] {
                    let window = CGRect(x: x, y: size.height * top, width: windowWidth, height: windowHeight)
                    drawWindow(window, lit: top > 0.4, sill: true)
                    UIColor(white: 1, alpha: 0.9).setFill()
                    UIRectFill(CGRect(x: window.midX - 1.2, y: window.minY, width: 2.4, height: window.height))
                    UIRectFill(CGRect(x: window.minX, y: window.midY - 1.2, width: window.width, height: 2.4))
                    UIColor(red: 0.30, green: 0.45, blue: 0.42, alpha: 0.85).setFill()
                    UIRectFill(CGRect(x: window.minX - 7, y: window.minY, width: 6, height: window.height))
                    UIRectFill(CGRect(x: window.maxX + 1, y: window.minY, width: 6, height: window.height))
                }
            }
            let door = CGRect(
                x: size.width * 0.43, y: size.height * (rows == 2 ? 0.62 : 0.60),
                width: size.width * 0.14, height: size.height * (rows == 2 ? 0.32 : 0.34)
            )
            UIColor(white: 0, alpha: 0.28).setFill()
            UIRectFill(door.insetBy(dx: -3, dy: -3))
            UIColor(red: 0.44, green: 0.28, blue: 0.20, alpha: 1).setFill()
            UIRectFill(door)
            UIColor(white: 1, alpha: 0.55).setFill()
            UIRectFill(CGRect(x: door.minX, y: door.minY, width: door.width, height: 3))

        case .stairCore:
            let slot = CGRect(
                x: size.width * 0.30, y: size.height * 0.06,
                width: size.width * 0.40, height: size.height * 0.88
            )
            UIColor(white: 0, alpha: 0.20).setFill()
            UIRectFill(slot)
            glassLit.withAlphaComponent(0.75).setFill()
            UIRectFill(slot.insetBy(dx: 4, dy: 4))
            UIColor(white: 1, alpha: 0.75).setFill()
            var y = slot.minY + 8
            while y < slot.maxY {
                UIRectFill(CGRect(x: slot.minX, y: y, width: slot.width, height: 3))
                y += size.height * 0.11
            }

        case .industrialWall:
            UIColor(white: 0, alpha: 0.10).setFill()
            var x: CGFloat = 0
            while x < size.width {
                UIRectFill(CGRect(x: x, y: 0, width: 3, height: size.height))
                x += size.width / 14
            }
            let band = CGRect(x: 0, y: size.height * 0.24, width: size.width, height: size.height * 0.16)
            recess.setFill()
            UIRectFill(band.insetBy(dx: -2, dy: -2))
            glass.setFill()
            UIRectFill(band)
            glassLit.withAlphaComponent(0.5).setFill()
            UIRectFill(CGRect(x: band.minX, y: band.minY, width: band.width, height: band.height * 0.45))
            UIColor(white: 1, alpha: 0.7).setFill()
            UIRectFill(CGRect(x: 0, y: band.maxY + 2, width: size.width, height: 3))

        case .blank:
            UIColor(white: 0, alpha: 0.06).setFill()
            UIRectFill(CGRect(x: 0, y: size.height * 0.62, width: size.width, height: 3))
        }
    }

    /// Vertical-lettered nobori cloth.
    static func noboriTexture(colour: UIColor) -> UIImage {
        let key = "nobori-\(colour.description)"
        if let image = cache[key] { return image }
        let size = CGSize(width: 48, height: 108)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            colour.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            UIRectFill(CGRect(x: 3, y: 3, width: size.width - 6, height: size.height - 6))
            colour.setFill()
            UIRectFill(CGRect(x: 6, y: 6, width: size.width - 12, height: size.height - 12))
            drawVertical(
                "展示中",
                in: CGRect(x: 0, y: 10, width: size.width, height: size.height - 20),
                fontSize: 19, colour: .white
            )
        }
        cache[key] = image
        return image
    }

    /// Roadside pylon face: a red banner over a white price board, exactly the
    /// signage language of a Japanese used-car lot.
    static func pylonPanelTexture(brand: UIColor, player: Bool) -> UIImage {
        let key = "pylon-\(brand.description)-\(player ? 1 : 0)"
        if let image = cache[key] { return image }
        let size = CGSize(width: 224, height: 136)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor(white: 0.98, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            brand.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.48))
            drawCentred(
                player ? "翠浜モータース" : "中古車",
                in: CGRect(x: 0, y: 2, width: size.width, height: size.height * 0.46),
                fontSize: player ? 30 : 48, colour: .white
            )
            drawCentred(
                "軽・SUV 在庫多数",
                in: CGRect(x: 0, y: size.height * 0.50, width: size.width, height: size.height * 0.26),
                fontSize: 21, colour: CityPalette.brandBlue.color
            )
            (player ? CityPalette.brandGold.color : CityPalette.brandYellow.color).setFill()
            UIRectFill(CGRect(x: 10, y: size.height * 0.80, width: size.width - 20, height: size.height * 0.13))
        }
        cache[key] = image
        return image
    }

    private static func drawCentred(_ text: String, in rect: CGRect, fontSize: CGFloat, colour: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
            .foregroundColor: colour
        ]
        let string = text as NSString
        let measured = string.size(withAttributes: attributes)
        string.draw(
            at: CGPoint(x: rect.midX - measured.width / 2, y: rect.midY - measured.height / 2),
            withAttributes: attributes
        )
    }

    private static func drawVertical(_ text: String, in rect: CGRect, fontSize: CGFloat, colour: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
            .foregroundColor: colour
        ]
        let characters = Array(text)
        let step = rect.height / CGFloat(max(1, characters.count))
        for (index, character) in characters.enumerated() {
            let string = String(character) as NSString
            let measured = string.size(withAttributes: attributes)
            string.draw(
                at: CGPoint(
                    x: rect.midX - measured.width / 2,
                    y: rect.minY + step * CGFloat(index) + (step - measured.height) / 2
                ),
                withAttributes: attributes
            )
        }
    }

    static func parkingBayTexture(rows: Int) -> UIImage {
        let key = "bays-\(rows)"
        if let image = cache[key] { return image }
        let rowCount = max(1, rows)
        let size = CGSize(width: 256, height: 128 * rowCount)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            CityPalette.asphalt.color.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            var generator = CityGroundArt.SeededGenerator(seed: 55)
            for _ in 0..<130 {
                UIColor(white: generator.unit() > 0.5 ? 1 : 0, alpha: 0.045).setFill()
                UIRectFill(CGRect(
                    x: generator.unit() * size.width,
                    y: generator.unit() * size.height,
                    width: 2 + generator.unit() * 4,
                    height: 2 + generator.unit() * 4
                ))
            }
            let rowHeight = size.height / CGFloat(rowCount)
            for row in 0..<rowCount {
                let top = CGFloat(row) * rowHeight + rowHeight * 0.14
                let length = rowHeight * 0.58
                UIColor(red: 0.98, green: 0.92, blue: 0.72, alpha: 0.88).setFill()
                for index in 0...8 {
                    let x = size.width * CGFloat(index) / 8
                    UIRectFill(CGRect(x: x - 1.6, y: top, width: 3.2, height: length))
                }
                UIRectFill(CGRect(x: 0, y: top - 1.6, width: size.width, height: 3.2))
            }
        }
        cache[key] = image
        return image
    }

    static func dealerSignTexture() -> UIImage {
        let key = "dealer-sign"
        if let image = cache[key] { return image }
        let size = CGSize(width: 512, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    CityPalette.brandBlue.color.cgColor,
                    CityPalette.roofNavy.color.cgColor
                ] as CFArray,
                locations: [0, 1]
            )!
            context.cgContext.drawLinearGradient(
                gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: []
            )
            CityPalette.brandGold.color.setFill()
            UIRectFill(CGRect(x: 0, y: size.height - 9, width: size.width, height: 9))
            UIRectFill(CGRect(x: 0, y: 0, width: size.width, height: 6))

            let text = "SUIHAMA MOTORS" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 48, weight: .black),
                .foregroundColor: UIColor.white,
                .kern: 1.5
            ]
            let textSize = text.size(withAttributes: attributes)
            text.draw(
                at: CGPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2 - 2),
                withAttributes: attributes
            )
        }
        cache[key] = image
        return image
    }
}
