import Foundation

extension GameEngine {
    struct UsedVehicleProfile {
        let modelYear: Int
        let mileage: Int
        let quality: Double
    }

    var availableVehicleCatalog: [VehicleCatalogEntry] {
        VehicleCatalog.available(through: turn).sorted {
            if $0.launchTurn != $1.launchTurn { return $0.launchTurn > $1.launchTurn }
            return $0.fullName < $1.fullName
        }
    }
    func availableOrigins(for category: VehicleCategory) -> Set<VehicleOrigin> {
        VehicleCatalog.availableOrigins(for: category, through: turn)
    }

    func hasAvailableVehicle(category: VehicleCategory, origin: VehicleOrigin?) -> Bool {
        !VehicleCatalog.available(category: category, origin: origin, through: turn).isEmpty
    }
    var recentNewVehicleReleases: [VehicleCatalogEntry] {
        VehicleCatalog.releasedNewCars(through: turn)
            .filter { $0.launchTurn > max(0, turn - 16) }
            .sorted { $0.launchTurn > $1.launchTurn }
    }
    var newCarsAwaitingUsedMarket: [VehicleCatalogEntry] {
        VehicleCatalog.releasedNewCars(through: turn)
            .filter { $0.usedMarketTurn > turn && !$0.isRareClassic }
            .sorted { $0.usedMarketTurn < $1.usedMarketTurn }
    }
    var nextNewVehicleRelease: VehicleCatalogEntry? {
        VehicleCatalog.all.filter { $0.launchTurn > turn }.min { $0.launchTurn < $1.launchTurn }
    }

    func categoryIndex(_ category: VehicleCategory) -> Int {
        VehicleCategory.allCases.firstIndex(of: category) ?? 0
    }

    private func modelPool(for category: VehicleCategory, origin: VehicleOrigin?) -> ModelPool {
        // Weights depend on the week and fuel price, never on the draw seed.
        if poolWeek?.turn != turn || poolWeek?.gas != gasolinePrice {
            modelPools.removeAll(keepingCapacity: true)
            poolWeek = (turn, gasolinePrice)
        }
        let key = ModelPoolKey(category: category, origin: origin)
        if let pool = modelPools[key] { return pool }
        let candidates = VehicleCatalog.available(
            category: category,
            origin: origin,
            through: turn
        )
        let weighted = candidates.map { model -> (model: VehicleCatalogEntry, weight: Double) in
            let identifierSeed = model.id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
            let fashion = deterministicVariation(seed: (turn / 13) * 97 + identifierSeed)
            let newerGenerations = VehicleCatalog.newerGenerationCount(for: model, through: turn)
            let replacement = max(0.68, pow(0.92, Double(newerGenerations)))
            let supply = pow(max(0.02, usedMarketSupplyFactor(for: model)), 0.78)
            let transition = powertrainDemandFactor(for: model, in: .suburb)
            let originAvailability = origin == nil && model.origin == .imported ? 0.28 : 1.0
            return (model, max(0.01, model.customerDemandIndex * fashion * replacement * supply * transition * originAvailability))
        }
        let total = weighted.reduce(0.0) { $0 + $1.weight }
        let pool = ModelPool(weighted: weighted, total: total)
        modelPools[key] = pool
        return pool
    }

    func vehicleModelIfAvailable(
        for category: VehicleCategory,
        origin: VehicleOrigin? = nil,
        seed: Int
    ) -> VehicleCatalogEntry? {
        let pool = modelPool(for: category, origin: origin)
        var cursor = transactionRoll(seed: seed) * pool.total
        for item in pool.weighted {
            cursor -= item.weight
            if cursor <= 0 { return item.model }
        }
        return pool.weighted.last?.model
    }

    func vehicleModel(
        for category: VehicleCategory,
        origin: VehicleOrigin? = nil,
        seed: Int
    ) -> VehicleCatalogEntry {
        if let model = vehicleModelIfAvailable(for: category, origin: origin, seed: seed) {
            return model
        }
        // Every category has a domestic or unfiltered base model. Explicitly
        // unavailable origin filters are handled by the caller before reaching here.
        return VehicleCatalog.available(category: category, through: turn).first!
    }

    private func launchYear(for model: VehicleCatalogEntry) -> Int {
        guard model.launchTurn > 0 else { return 2015 }
        return 2026 + model.launchTurn / 48
    }

    func lastProductionYear(for model: VehicleCatalogEntry) -> Int {
        let nextLaunch = VehicleCatalog.laterLaunches(for: model).first
        let nominalEnd = nextLaunch.map { 2026 + $0 / 48 } ?? (launchYear(for: model) + 6)
        return min(year, nominalEnd)
    }

    func usedVehicleProfile(for model: VehicleCatalogEntry, seed: Int, maximumAge: Int = 14) -> UsedVehicleProfile {
        if let years = model.classicProductionYears {
            let span = years.upperBound - years.lowerBound + 1
            let modelYear = years.lowerBound + Int(transactionRoll(seed: seed + 101) * Double(span)) % span
            let mileage = 45_000 + Int(transactionRoll(seed: seed + 103) * 145_001 / 1_000) * 1_000
            let qualityVariation = (transactionRoll(seed: seed + 109) - 0.5) * 0.16
            let quality = model.qualityBaseline - Double(mileage - 45_000) / 1_200_000.0 + qualityVariation
            return UsedVehicleProfile(
                modelYear: modelYear,
                mileage: mileage,
                quality: min(0.72, max(0.35, quality))
            )
        }
        if let years = model.neoClassicSportYears {
            let span = years.upperBound - years.lowerBound + 1
            let modelYear = years.lowerBound + Int(transactionRoll(seed: seed + 101) * Double(span)) % span
            let age = max(0, year - modelYear)
            let mileage = 55_000 + Int(transactionRoll(seed: seed + 103) * 155_001 / 1_000) * 1_000
            let partsRisk = Double(age) * 0.004 + Double(mileage) / 1_600_000
            let quality = model.qualityBaseline + 0.08 - partsRisk
                + (transactionRoll(seed: seed + 109) - 0.5) * 0.14
            return UsedVehicleProfile(
                modelYear: modelYear,
                mileage: mileage,
                quality: min(0.82, max(0.38, quality))
            )
        }
        let earliestYear = max(2015, max(launchYear(for: model), year - maximumAge))
        let latestYear = max(earliestYear, lastProductionYear(for: model))
        let span = max(0, latestYear - earliestYear)
        let yearRoll = pow(transactionRoll(seed: seed + 101), 1.35)
        let modelYear = latestYear - min(span, Int(yearRoll * Double(span + 1)))
        let age = max(0, year - modelYear)
        let annualMileage = 6_000 + Int(transactionRoll(seed: seed + 103) * 8_001)
        let partialYearMileage = 500 + Int(transactionRoll(seed: seed + 107) * Double(max(1, annualMileage - 500)))
        let rawMileage = age == 0 ? min(12_500, partialYearMileage) : age * annualMileage + partialYearMileage
        let mileage = max(500, Int((Double(rawMileage) / 500.0).rounded()) * 500)
        let qualityVariation = (transactionRoll(seed: seed + 109) - 0.5) * 0.10
        let quality = model.qualityBaseline + 0.10 - Double(age) * 0.018 - Double(mileage) / 800_000.0 + qualityVariation
        return UsedVehicleProfile(
            modelYear: modelYear,
            mileage: mileage,
            quality: min(0.94, max(0.48, quality))
        )
    }

    func announceNewModels(notes: inout [String]) {
        for model in VehicleCatalog.all where model.launchTurn == turn {
            let detail = "\(model.maker)が\(model.powertrain.name)の新型 \(model.modelName) を発売。中古流通は約\(model.usedMarketDelayWeeks)週間後の見込みです"
            notes.append(detail)
            recordCityEvent(CityEvent(turn: turn, kind: .demand, title: "新型車が発売", detail: detail))
        }
        for model in VehicleCatalog.all where model.launchTurn > 0 && model.usedMarketTurn == turn {
            let detail = "\(model.fullName)の下取り・リースアップ車が中古市場へ流入し始めました。初期は台数が少なく相場が高めです"
            notes.append(detail)
            recordCityEvent(CityEvent(turn: turn, kind: .auction, title: "新型車の中古流通が開始", detail: detail))
        }
    }
}
