import Foundation

enum CityAssetCategory: String, Codable, CaseIterable, Sendable {
    case generalResidential
    case luxuryResidential
    case commercial
    case industrial
    case downtown
    case highway
    case parking
    case playerFacility
}

enum CityAssetID: String, Codable, CaseIterable, Sendable {
    // General residential: five controlled silhouette variants.
    case residentialCottage
    case residentialGable
    case residentialFlat
    case residentialTwin
    case residentialApartment

    // Luxury residential: four low-density variants.
    case luxuryCourtyard
    case luxuryGarage
    case luxuryPool
    case luxuryTerrace

    // Road-facing commercial: six standard blocks plus a four-plot mall.
    case commercialAutoDealer
    case commercialGasStation
    case commercialConvenience
    case commercialRestaurant
    case commercialShopping
    case commercialRoadside
    case commercialRegionalMall

    // Industrial: five large-mass variants.
    case industrialFactory
    case industrialWarehouse
    case industrialLoadingWarehouse
    case industrialTankWorks
    case industrialSmokestack

    // Downtown: five standard blocks plus multi-plot tower campuses.
    case downtownMixedUse
    case downtownOffice
    case downtownApartment
    case downtownParkingStructure
    case downtownCornerBlock
    case downtownOfficePlaza
    case downtownTwinTower
    case downtownResidentialTower

    // Highway / interchange surroundings.
    case highwayLogistics
    case highwayBigBox
    case highwayMotorHotel
    case surfaceParking

    // Reusable player facilities.
    case playerSmallDealer
    case playerMediumDealer
    case playerLargeDealer
    case playerDisplayParking
    case playerServiceWorkshop
    case playerBodyShop
    case playerCarWash
    case playerVehicleYard
    case playerOffice
    case playerPartsWarehouse
    case playerAuctionHouse
    case playerLogisticsCenter
    case playerHeadquarters
}

enum CityAssetOrigin: String, Codable, Sendable {
    case footprintCenterAtGround
}

struct GridClearance: Hashable, Codable, Sendable {
    let north: Int
    let east: Int
    let south: Int
    let west: Int

    static let none = GridClearance(north: 0, east: 0, south: 0, west: 0)
    static let frontOne = GridClearance(north: 0, east: 0, south: 1, west: 0)
    static let vehicleApron = GridClearance(north: 0, east: 1, south: 1, west: 1)

    var isValid: Bool { min(north, east, south, west) >= 0 }
}

struct GridSelectionVolume: Hashable, Codable, Sendable {
    let footprint: GridSize
    let horizontalInset: Float
    let maximumHeight: Float
}

struct CityAssetDefinition: Identifiable, Hashable, Codable, Sendable {
    let id: CityAssetID
    let category: CityAssetCategory
    let footprint: GridSize
    let origin: CityAssetOrigin
    let frontDirection: CardinalDirection
    let roadConnectionDirections: Set<CardinalDirection>
    let requiredClearance: GridClearance
    let allowedDistricts: Set<DistrictKind>
    let upgradeTo: CityAssetID?
    let selectionVolume: GridSelectionVolume
    let nominalHeight: Float

    var isPlayerFacility: Bool { category == .playerFacility }

    func footprint(facing worldDirection: CardinalDirection) -> GridSize {
        let turns = worldDirection.quarterTurnsClockwise(from: frontDirection)
        guard turns.isMultiple(of: 2) else {
            return GridSize(width: footprint.depth, depth: footprint.width)
        }
        return footprint
    }

    func roadConnections(facing worldDirection: CardinalDirection) -> Set<CardinalDirection> {
        let turns = worldDirection.quarterTurnsClockwise(from: frontDirection)
        return Set(roadConnectionDirections.map { $0.rotatedClockwise(turns: turns) })
    }

    func clearance(facing worldDirection: CardinalDirection) -> GridClearance {
        let turns = worldDirection.quarterTurnsClockwise(from: frontDirection)
        return requiredClearance.rotatedClockwise(turns: turns)
    }

    func selectionVolume(facing worldDirection: CardinalDirection) -> GridSelectionVolume {
        GridSelectionVolume(
            footprint: footprint(facing: worldDirection),
            horizontalInset: selectionVolume.horizontalInset,
            maximumHeight: selectionVolume.maximumHeight
        )
    }
}

extension GridClearance {
    fileprivate func rotatedClockwise(turns: Int) -> GridClearance {
        var result = self
        for _ in 0..<(turns % 4) {
            result = GridClearance(
                north: result.west,
                east: result.north,
                south: result.east,
                west: result.south
            )
        }
        return result
    }
}

struct CityAssetLODVisibility: Equatable, Sendable {
    let showsNearDetails: Bool
    let showsProps: Bool
}

enum GridCameraZoom {
    static let scaleFactors = GridOrthographicCameraSpec.foundation.zoomScaleFactors.map(CGFloat.init)
    static let defaultStep = 3
    static var baselineFactor: CGFloat { scaleFactors[clamped(defaultStep)] }

    static func clamped(_ step: Int) -> Int {
        min(scaleFactors.count - 1, max(0, step))
    }

    static func percentage(for step: Int) -> Int {
        Int((baselineFactor / scaleFactors[clamped(step)] * 100).rounded())
    }

    static func nearestStep(to factor: CGFloat) -> Int {
        scaleFactors.indices.min {
            abs(scaleFactors[$0] - factor) < abs(scaleFactors[$1] - factor)
        } ?? 0
    }
}

enum CityAssetLODPolicy {
    static func visibility(zoomFactor: CGFloat) -> CityAssetLODVisibility {
        // The new baseline is already as close as the former inspection view,
        // so its architectural details and props should remain visible.
        let baseline = GridCameraZoom.baselineFactor
        return CityAssetLODVisibility(
            showsNearDetails: zoomFactor <= baseline + 0.02,
            showsProps: zoomFactor <= baseline + 0.02
        )
    }
}

/// World-space scale policy shared by the catalog's selection bounds and the
/// SceneKit asset factory. The isometric camera compresses vertical distance,
/// so architecture needs a deliberately exaggerated height to read as real
/// buildings rather than tabletop slabs.
enum CityAssetScale {
    static func heightMultiplier(for category: CityAssetCategory) -> Float {
        switch category {
        case .generalResidential: 7.2
        case .luxuryResidential: 6.6
        case .commercial: 6.0
        case .industrial: 5.7
        case .downtown: 4.5
        case .highway: 5.7
        case .parking: 1.0
        // Player facilities previously hit a tighter 1.25× headroom cap,
        // so 3.75× is the true three-times-rendered-height equivalent.
        case .playerFacility: 3.75
        }
    }

    static func selectionMaximumHeight(
        nominalHeight: Float,
        category: CityAssetCategory
    ) -> Float {
        max(5, nominalHeight * heightMultiplier(for: category) * 1.5 + 12)
    }
}

extension CardinalDirection {
    fileprivate var clockwiseIndex: Int {
        switch self {
        case .north: 0
        case .east: 1
        case .south: 2
        case .west: 3
        }
    }

    fileprivate func quarterTurnsClockwise(from source: CardinalDirection) -> Int {
        (clockwiseIndex - source.clockwiseIndex + 4) % 4
    }

    fileprivate func rotatedClockwise(turns: Int) -> CardinalDirection {
        let target = (clockwiseIndex + turns) % 4
        return switch target {
        case 0: .north
        case 1: .east
        case 2: .south
        default: .west
        }
    }
}

enum CityAssetCatalog {
    static let definitions: [CityAssetDefinition] = ambientDefinitions + playerFacilityDefinitions

    static let ambientDefinitions: [CityAssetDefinition] = [
        // Ambient buildings occupy their entire parcel. Most districts use a
        // 4×4 street block; industrial campuses intentionally use larger
        // two- and four-plot equivalents below.
        ambient(.residentialCottage, .generalResidential, .fourByFour, [.suburb], 7),
        ambient(.residentialGable, .generalResidential, .fourByFour, [.suburb], 8),
        ambient(.residentialFlat, .generalResidential, .fourByFour, [.suburb], 7),
        ambient(.residentialTwin, .generalResidential, .fourByFour, [.suburb], 8),
        ambient(.residentialApartment, .generalResidential, .fourByFour, [.suburb], 13),

        ambient(.luxuryCourtyard, .luxuryResidential, .fourByFour, [.emerging], 8, clearance: .vehicleApron),
        ambient(.luxuryGarage, .luxuryResidential, .fourByFour, [.emerging], 9, clearance: .frontOne),
        ambient(.luxuryPool, .luxuryResidential, .fourByFour, [.emerging], 8, clearance: .vehicleApron),
        ambient(.luxuryTerrace, .luxuryResidential, .fourByFour, [.emerging], 10, clearance: .frontOne),

        ambient(.commercialAutoDealer, .commercial, .fourByFour, [.station, .highway], 10, clearance: .frontOne),
        ambient(.commercialGasStation, .commercial, .fourByFour, [.station, .highway], 7, clearance: .frontOne),
        ambient(.commercialConvenience, .commercial, .fourByFour, [.station, .highway], 7, clearance: .frontOne),
        ambient(.commercialRestaurant, .commercial, .fourByFour, [.station, .highway], 8, clearance: .frontOne),
        ambient(.commercialShopping, .commercial, .fourByFour, [.station, .highway], 12, clearance: .frontOne),
        ambient(.commercialRoadside, .commercial, .fourByFour, [.station, .highway], 9, clearance: .frontOne),
        ambient(.commercialRegionalMall, .commercial, .nineByNine, [.station, .highway], 17, clearance: .vehicleApron),

        // Industrial sites absorb the old divider between two or four
        // standard parcels. Their geometry and paved infill therefore cross
        // the former plot seam as one uninterrupted factory campus.
        ambient(.industrialFactory, .industrial, .nineByNine, [.industrial], 13, clearance: .frontOne),
        ambient(.industrialWarehouse, .industrial, .nineByFour, [.industrial], 12, clearance: .frontOne),
        ambient(.industrialLoadingWarehouse, .industrial, .nineByFour, [.industrial], 11, clearance: .vehicleApron),
        ambient(.industrialTankWorks, .industrial, .nineByNine, [.industrial], 12, clearance: .frontOne),
        ambient(.industrialSmokestack, .industrial, .nineByNine, [.industrial], 18, clearance: .frontOne),

        ambient(.downtownMixedUse, .downtown, .fourByFour, [.downtown], 28),
        ambient(.downtownOffice, .downtown, .fourByFour, [.downtown], 34),
        ambient(.downtownApartment, .downtown, .fourByFour, [.downtown], 30),
        ambient(.downtownParkingStructure, .downtown, .fourByFour, [.downtown], 18),
        ambient(.downtownCornerBlock, .downtown, .fourByFour, [.downtown], 36),
        ambient(.downtownOfficePlaza, .downtown, .nineByFour, [.downtown], 44),
        ambient(.downtownTwinTower, .downtown, .nineByFour, [.downtown], 50),
        ambient(.downtownResidentialTower, .downtown, .nineByFour, [.downtown], 40),

        ambient(.highwayLogistics, .highway, .fourByFour, [.highway, .industrial], 12, clearance: .vehicleApron),
        ambient(.highwayBigBox, .highway, .fourByFour, [.highway], 11, clearance: .vehicleApron),
        ambient(.highwayMotorHotel, .highway, .fourByFour, [.highway], 15, clearance: .frontOne),
        ambient(.surfaceParking, .parking, .fourByFour, Set(DistrictKind.allCases), 1)
    ]

    static let playerFacilityDefinitions: [CityAssetDefinition] = [
        facility(.playerSmallDealer, .twoByTwo, Set(DistrictKind.allCases), 10, .frontOne, .playerMediumDealer),
        facility(.playerMediumDealer, .threeByThree, [.downtown, .station, .suburb, .emerging, .highway], 13, .frontOne, .playerLargeDealer),
        facility(.playerLargeDealer, .fourByFour, [.suburb, .industrial, .highway], 14, .vehicleApron, nil),
        facility(.playerDisplayParking, .twoByTwo, Set(DistrictKind.allCases), 1, .frontOne, .playerVehicleYard),
        facility(.playerServiceWorkshop, .twoByThree, [.station, .industrial, .highway], 11, .vehicleApron, .playerBodyShop),
        facility(.playerBodyShop, .twoByThree, [.industrial, .highway], 12, .vehicleApron, nil),
        facility(.playerCarWash, .oneByTwo, [.station, .industrial, .highway], 7, .frontOne, nil),
        facility(.playerVehicleYard, .threeByThree, [.industrial, .highway], 2, .vehicleApron, nil),
        facility(.playerOffice, .oneByOne, Set(DistrictKind.allCases), 12, .frontOne, .playerHeadquarters),
        facility(.playerPartsWarehouse, .twoByTwo, [.industrial, .highway], 10, .vehicleApron, .playerLogisticsCenter),
        facility(.playerAuctionHouse, .fourByFour, [.industrial, .highway], 14, .vehicleApron, nil),
        facility(.playerLogisticsCenter, .fourByFour, [.industrial, .highway], 13, .vehicleApron, nil),
        facility(.playerHeadquarters, .threeByThree, [.downtown, .station], 34, .frontOne, nil)
    ]

    static func definition(for id: CityAssetID) -> CityAssetDefinition {
        guard let definition = definitions.first(where: { $0.id == id }) else {
            preconditionFailure("Missing city asset definition: \(id.rawValue)")
        }
        return definition
    }

    static func ambientAssets(for district: DistrictKind) -> [CityAssetDefinition] {
        if district == .industrial {
            return ambientDefinitions.filter { $0.category == .industrial }
        }
        if district == .highway {
            // Interchanges naturally mix logistics, roadside retail, service
            // stations, and large commercial buildings. Using every compatible
            // non-parking asset prevents a highway district made from only the
            // same three silhouettes.
            return ambientDefinitions.filter {
                $0.category != .parking
                    && $0.footprint == .fourByFour
                    && $0.allowedDistricts.contains(.highway)
            }
        }
        let category: CityAssetCategory = switch district {
        case .suburb: .generalResidential
        case .emerging: .luxuryResidential
        case .station: .commercial
        case .industrial: .industrial
        case .downtown: .downtown
        case .highway: .highway
        }
        return ambientDefinitions.filter {
            $0.category == category && $0.footprint == .fourByFour
        }
    }

    private static func ambient(
        _ id: CityAssetID,
        _ category: CityAssetCategory,
        _ footprint: GridSize,
        _ districts: Set<DistrictKind>,
        _ height: Float,
        clearance: GridClearance = .none
    ) -> CityAssetDefinition {
        CityAssetDefinition(
            id: id,
            category: category,
            footprint: footprint,
            origin: .footprintCenterAtGround,
            frontDirection: .south,
            roadConnectionDirections: [.south],
            requiredClearance: clearance,
            allowedDistricts: districts,
            upgradeTo: nil,
            selectionVolume: .init(
                footprint: footprint,
                horizontalInset: 0.4,
                // Include the distinct roof, tower and sign silhouettes as
                // well as authored map height variation.  The horizontal
                // volume remains the exact grid footprint.
                maximumHeight: CityAssetScale.selectionMaximumHeight(
                    nominalHeight: height,
                    category: category
                )
            ),
            nominalHeight: height
        )
    }

    private static func facility(
        _ id: CityAssetID,
        _ footprint: GridSize,
        _ districts: Set<DistrictKind>,
        _ height: Float,
        _ clearance: GridClearance,
        _ upgrade: CityAssetID?
    ) -> CityAssetDefinition {
        CityAssetDefinition(
            id: id,
            category: .playerFacility,
            footprint: footprint,
            origin: .footprintCenterAtGround,
            frontDirection: .south,
            roadConnectionDirections: [.south],
            requiredClearance: clearance,
            allowedDistricts: districts,
            upgradeTo: upgrade,
            selectionVolume: .init(
                footprint: footprint,
                horizontalInset: 0.25,
                maximumHeight: CityAssetScale.selectionMaximumHeight(
                    nominalHeight: height,
                    category: .playerFacility
                )
            ),
            nominalHeight: height
        )
    }
}

extension StoreType {
    var cityAssetID: CityAssetID {
        switch self {
        case .small: .playerSmallDealer
        case .standard, .premium: .playerMediumDealer
        case .roadside: .playerLargeDealer
        case .service: .playerServiceWorkshop
        }
    }

    var cityAssetHeight: Float {
        switch self {
        case .small: 10
        case .standard: 13
        case .roadside: 14
        case .premium: 16
        case .service: 11
        }
    }
}
