import Foundation

/// A continuous, playable miniature city. Streets, parcels and scenery are
/// generated from the same six neighborhood plans; there is no decorative city
/// outside the land that the player can inspect and acquire.
enum SuihamaCityMap {
    static let shared = makeMap()
    private static let metrics = GridMetrics(cellSize: 20)
    private static let size = GridMapSize(columns: 104, rows: 86)

    struct Neighborhood {
        let district: DistrictKind
        let origin: GridCoordinate
        let parks: Set<GridCoordinate>

        func rect(column: Int, row: Int, width: Int = 4, depth: Int = 4) -> GridRect {
            GridRect(origin: .init(column: origin.column + column * 5, row: origin.row + row * 5),
                     size: .init(width: width, depth: depth))
        }
    }

    static let neighborhoods: [Neighborhood] = [
        .init(district: .suburb, origin: .init(column: 2, row: 2),
              parks: [.init(column: 2, row: 2), .init(column: 6, row: 2), .init(column: 4, row: 0)]),
        .init(district: .emerging, origin: .init(column: 54, row: 2),
              parks: [.init(column: 3, row: 1), .init(column: 6, row: 3)]),
        .init(district: .downtown, origin: .init(column: 2, row: 29),
              parks: [.init(column: 4, row: 2), .init(column: 4, row: 3), .init(column: 0, row: 4)]),
        .init(district: .station, origin: .init(column: 54, row: 29),
              parks: [.init(column: 0, row: 2), .init(column: 1, row: 2)]),
        .init(district: .highway, origin: .init(column: 2, row: 56),
              parks: [.init(column: 4, row: 1)]),
        .init(district: .industrial, origin: .init(column: 54, row: 56),
              parks: [.init(column: 8, row: 0)])
    ]

    private struct Campus {
        let district: DistrictKind
        let column: Int
        let row: Int
        let asset: CityAssetID
    }

    private static let campuses: [Campus] = [
        .init(district: .downtown, column: 6, row: 1, asset: .downtownTwinTower),
        .init(district: .downtown, column: 6, row: 3, asset: .downtownOfficePlaza),
        .init(district: .station, column: 5, row: 1, asset: .commercialRegionalMall),
        .init(district: .highway, column: 1, row: 2, asset: .commercialRegionalMall),
        .init(district: .industrial, column: 1, row: 0, asset: .industrialFactory),
        .init(district: .industrial, column: 5, row: 0, asset: .industrialTankWorks),
        .init(district: .industrial, column: 1, row: 3, asset: .industrialWarehouse),
        .init(district: .industrial, column: 5, row: 3, asset: .industrialSmokestack),
        .init(district: .industrial, column: 3, row: 4, asset: .industrialLoadingWarehouse)
    ]

    static func bayStartColumn(row: Int) -> Int { row >= 81 ? 48 : (row < 29 ? 102 : 100) }

    static func isWater(_ coordinate: GridCoordinate) -> Bool {
        (48...49).contains(coordinate.column) || coordinate.column >= bayStartColumn(row: coordinate.row)
    }

    private static func makeMap() -> GridCityMap {
        var roadClasses: [GridCoordinate: GridRoadClass] = [:]
        var terrain: [GridCoordinate: GridTerrainFeature] = [:]
        var parcels: [GridParcel] = []
        var objects: [GridPlacedObject] = []

        func horizontal(_ row: Int, _ columns: ClosedRange<Int>, _ kind: GridRoadClass = .local) {
            for column in columns { roadClasses[.init(column: column, row: row)] = kind }
        }
        func vertical(_ column: Int, _ rows: ClosedRange<Int>, _ kind: GridRoadClass = .local) {
            for row in rows { roadClasses[.init(column: column, row: row)] = kind }
        }

        for neighborhood in neighborhoods {
            let x = neighborhood.origin.column, y = neighborhood.origin.row
            for column in 0...9 { vertical(x - 1 + column * 5, (y - 1)...(y + 24)) }
            for row in 0...5 { horizontal(y - 1 + row * 5, (x - 1)...(x + 44)) }
        }
        // Two river crossings and a continuous quay connect every local grid.
        for row in [27, 28, 54, 55] { horizontal(row, 0...99, .arterial) }
        for column in [46, 51, 52] { vertical(column, 0...81, .arterial) }
        for row in [82, 83] { horizontal(row, 0...103, .expressway) }
        for column in [1, 21, 71, 98] { vertical(column, 80...83, .arterial) }

        func appendParcel(_ rect: GridRect, district: DistrictKind, assetID: CityAssetID?, facing: CardinalDirection) {
            let plotID = parcels.count
            let parcelID = "parcel-\(plotID)"
            let definition = assetID.map(CityAssetCatalog.definition(for:))
            let parking = definition?.category == .parking
            let objectID = assetID.map { _ in "object-\(plotID)" }
            let equivalents = max(1, (rect.size.width + 1) / 5 * ((rect.size.depth + 1) / 5))
            let base: Int = switch district {
            case .downtown: 14_000
            case .station: 9_500
            case .suburb: 7_000
            case .emerging: 6_200
            case .industrial: 3_800
            case .highway: 4_700
            }
            parcels.append(GridParcel(id: parcelID, legacyPlotID: plotID, rect: rect, district: district,
                                      areaSquareMeters: 420 * equivalents, ownership: .market,
                                      isPurchasable: true, isBuildable: true, roadAccess: [facing],
                                      currentBuildingID: parking ? nil : objectID,
                                      price: base * equivalents * (88 + plotID * 17 % 27) / 100))
            guard let assetID, let definition, let objectID else { return }
            let footprint = definition.footprint(facing: facing)
            let objectRect = GridRect(origin: .init(column: rect.minColumn + (rect.size.width - footprint.width) / 2,
                                                    row: rect.minRow + (rect.size.depth - footprint.depth) / 2), size: footprint)
            let style: GridBuildingStyle = switch district {
            case .suburb: .generalResidential
            case .emerging: .luxuryResidential
            case .downtown: .downtown
            case .station: .commercial
            case .industrial: .industrial
            case .highway: .roadside
            }
            objects.append(GridPlacedObject(id: objectID, parcelID: parcelID, rect: objectRect,
                                            kind: parking ? .parking : .building, style: parking ? .parking : style,
                                            assetID: assetID, facing: facing, height: definition.nominalHeight))
        }

        for neighborhood in neighborhoods {
            let district = neighborhood.district
            let localCampuses = campuses.filter { $0.district == district }
            let campusRects = localCampuses.map { campus in
                let footprint = CityAssetCatalog.definition(for: campus.asset).footprint
                return neighborhood.rect(column: campus.column, row: campus.row, width: footprint.width, depth: footprint.depth)
            }
            for (campus, rect) in zip(localCampuses, campusRects) {
                // The entire campus, including former divider streets, is one site.
                for cell in rect.cells { roadClasses[cell] = nil }
                appendParcel(rect, district: district, assetID: campus.asset, facing: .south)
            }
            for row in 0..<5 {
                for column in 0..<9 {
                    let rect = neighborhood.rect(column: column, row: row)
                    guard !campusRects.contains(where: { $0.intersects(rect) }) else { continue }
                    if neighborhood.parks.contains(.init(column: column, row: row)) {
                        for cell in rect.cells { terrain[cell] = district == .station ? .plaza : .park }
                        continue
                    }
                    let seed = column * 7 + row * 11
                    // Consistent street fronts create coherent blocks; corner sites
                    // face the boulevard instead of alternating like a checkerboard.
                    let facing: CardinalDirection = row == 0 ? .north : .south
                    let asset: CityAssetID?
                    if seed % 23 == 8 {
                        asset = nil
                    } else if seed % 29 == 17 {
                        asset = .surfaceParking
                    } else {
                        asset = neighborhoodAsset(district: district, column: column, row: row)
                    }
                    appendParcel(rect, district: district, assetID: asset, facing: facing)
                }
            }
        }

        let occupied = Set(parcels.flatMap { $0.rect.cells })
        for row in 0..<size.rows {
            for column in 0..<size.columns {
                let cell = GridCoordinate(column: column, row: row)
                if isWater(cell) { terrain[cell] = .water; continue }
                guard roadClasses[cell] == nil, !occupied.contains(cell), terrain[cell] == nil else { continue }
                if column == 47 || column == 50 || row == 0 || row == 84 || row == 85 {
                    terrain[cell] = .park
                } else if column >= 99 {
                    terrain[cell] = row < 54 ? .beach : .plaza
                }
            }
        }
        let map = GridCityMap(id: "suihama-neighborhoods-v5", name: "翠浜市 リバーサイド・シティ",
                              size: size, metrics: metrics, roads: GridRoadNetwork.compile(roadClasses: roadClasses),
                              parcels: parcels, objects: objects,
                              anchors: [.auction: .init(column: 46, row: 74), .bank: .init(column: 46, row: 43),
                                        .realEstate: .init(column: 46, row: 13), .workshop: .init(column: 98, row: 70),
                                        .advertising: .init(column: 54, row: 41), .recruiting: .init(column: 59, row: 41),
                                        .cityHall: .init(column: 24, row: 41)], terrain: terrain)
        let issues = GridMapValidator.validate(map)
        precondition(issues.isEmpty, "City layout violates grid rules:\n\(issues.map(\.description).joined(separator: "\n"))")
        return map
    }

    private static func neighborhoodAsset(district: DistrictKind, column: Int, row: Int) -> CityAssetID {
        let seed = column * 7 + row * 11
        switch district {
        case .suburb:
            let homes: [CityAssetID] = [.residentialCottage, .residentialGable, .residentialTwin, .residentialFlat]
            return row == 4 && column.isMultiple(of: 3) ? .residentialApartment : homes[(column / 2 + row) % homes.count]
        case .emerging:
            let villas: [CityAssetID] = [.luxuryCourtyard, .luxuryTerrace, .luxuryGarage, .luxuryPool]
            return villas[(column / 3 + row) % villas.count]
        case .downtown:
            // A skyline concentrated at the river, stepping down to a walkable edge.
            let inner: [CityAssetID] = [.downtownOffice, .downtownCornerBlock, .downtownApartment]
            return column >= 5 ? inner[seed % inner.count] : (row.isMultiple(of: 2) ? .downtownMixedUse : .downtownParkingStructure)
        case .station:
            let shops: [CityAssetID] = [.commercialShopping, .commercialRestaurant, .commercialConvenience, .commercialRoadside]
            return shops[(column / 2 + row) % shops.count]
        case .industrial:
            return .highwayLogistics
        case .highway:
            let retail: [CityAssetID] = [.highwayBigBox, .commercialAutoDealer, .commercialGasStation, .highwayMotorHotel, .commercialRoadside]
            return retail[(column / 2 + row) % retail.count]
        }
    }
}

enum CityMapDefinition {
    static let suihama = SuihamaCityMap.shared
}
