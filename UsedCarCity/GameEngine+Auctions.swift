import Foundation

extension GameEngine {
    func auctionBidWinChance(for listing: AuctionListing, maxPrice: Int) -> Double {
        auctionBidEstimate(for: listing).chance(at: maxPrice)
    }

    struct BidEstimate {
        let thresholds: [Int]

        func chance(at price: Int) -> Double {
            let wins = thresholds.reduce(0) { $0 + (price >= $1 ? 1 : 0) }
            return Double(wins) / Double(thresholds.count)
        }
    }

    func auctionBidEstimate(for listing: AuctionListing, sampleCount: Int = 120) -> BidEstimate {
        let baseSeed = turn * 277 + listing.modelYear * 19 + listing.mileage / 500 + categoryIndex(listing.category) * 43
        let field = auctionField(for: listing, usesRemainingPlan: false)
        return bidEstimate(field: field, baseSeed: baseSeed, sampleCount: sampleCount)
    }

    private func bidEstimate(field: AuctionField, baseSeed: Int, sampleCount: Int) -> BidEstimate {
        // 予測の標本には、実際の締切で使う入札結果を含めない。
        BidEstimate(thresholds: (0..<max(1, sampleCount)).map { sample in
            rivalBid(in: field, seed: -baseSeed - (sample + 1) * 7_919)?.maxPrice ?? field.reservePrice
        })
    }

    func auctionBidStep(for listing: AuctionListing) -> Int {
        let rawStep = max(5, listing.marketPrice / 40)
        return max(5, Int((Double(rawStep) / 5).rounded()) * 5)
    }

    @discardableResult
    func reserveBid(
        listingID: UUID,
        storeID: UUID,
        maxPrice: Int,
        instructionID: UUID? = nil,
        handlerEmployeeID: UUID? = nil
    ) -> Bool {
        guard let listing = auctionListings.first(where: { $0.id == listingID }),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }),
              maxPrice >= listing.reservePrice else { return false }
        let store = stores[storeIndex]
        let isNewManualBid = instructionID == nil
            && !bidReservations.contains(where: { $0.listingID == listingID })
        let requiredWorkEffort = transactionWorkEffort(for: listing.category)
        if isNewManualBid,
           ownerRemainingWorkEffort < requiredWorkEffort { return false }
        let otherReservedSlots = bidReservations.filter { $0.storeID == storeID && $0.listingID != listingID }.count
            + networkAuctionBidReservations.filter { $0.storeID == storeID }.count
        guard store.inventoryCount + incomingCount(for: storeID) + otherReservedSlots + 1 <= store.type.capacity else { return false }
        if let index = bidReservations.firstIndex(where: { $0.listingID == listingID }) {
            guard bidReservations[index].instructionID == instructionID else { return false }
            bidReservations[index].storeID = storeID
            bidReservations[index].maxPrice = maxPrice
            bidReservations[index].committedCost = maxPrice + listing.lane.fee + listing.lane.shippingCost
        } else {
            if isNewManualBid, !consumeOwnerWorkEffort(requiredWorkEffort) { return false }
            bidReservations.append(BidReservation(
                id: UUID(),
                listingID: listingID,
                storeID: storeID,
                maxPrice: maxPrice,
                committedCost: maxPrice + listing.lane.fee + listing.lane.shippingCost,
                resultTurn: turn + 1,
                instructionID: instructionID,
                handlerEmployeeID: handlerEmployeeID,
                targetTurn: turn + 1
            ))
            if isNewManualBid {
                stores[storeIndex].pendingPurchaseNegotiations += 1
            }
        }
        save()
        return true
    }

    func cancelBid(listingID: UUID) {
        bidReservations.removeAll { $0.listingID == listingID && $0.instructionID == nil }
        save()
    }

    func networkAuctionBidWinChance(for listing: NetworkAuctionListing, maxPrice: Int) -> Double {
        networkAuctionBidEstimate(for: listing, sampleCount: 120).chance(at: maxPrice)
    }

    func networkAuctionBidEstimate(
        for listing: NetworkAuctionListing, sampleCount: Int
    ) -> BidEstimate {
        let baseSeed = turn * 311 + listing.modelYear * 17 + listing.mileage / 500 + categoryIndex(listing.category) * 61
        let field = networkAuctionField(for: listing, usesRemainingPlan: false)
        return bidEstimate(field: field, baseSeed: baseSeed, sampleCount: sampleCount)
    }

    func networkAuctionBidStep(for listing: NetworkAuctionListing) -> Int {
        let rawStep = max(5, listing.marketPrice / 40)
        return max(5, Int((Double(rawStep) / 5).rounded()) * 5)
    }

    @discardableResult
    func reserveNetworkAuctionBid(
        listingID: UUID,
        storeID: UUID,
        maxPrice: Int,
        instructionID: UUID? = nil,
        handlerEmployeeID: UUID? = nil
    ) -> Bool {
        guard let listing = networkAuctionListings.first(where: { $0.id == listingID }),
              let storeIndex = stores.firstIndex(where: { $0.id == storeID && $0.isOperational }),
              hasProcurementEmployee(storeID: storeID),
              maxPrice >= listing.reservePrice else { return false }
        let store = stores[storeIndex]
        if instructionID == nil, store.procurementControlMode == .employee { return false }
        let isNewManualBid = instructionID == nil
            && !networkAuctionBidReservations.contains(where: { $0.listingID == listingID })
        let requiredWorkEffort = transactionWorkEffort(for: listing.category)
        if isNewManualBid,
           ownerRemainingWorkEffort < requiredWorkEffort { return false }
        let otherReservedSlots = networkAuctionBidReservations.filter { $0.storeID == storeID && $0.listingID != listingID }.count
            + bidReservations.filter { $0.storeID == storeID }.count
        guard store.inventoryCount + incomingCount(for: storeID) + otherReservedSlots + 1 <= store.type.capacity else { return false }
        if let index = networkAuctionBidReservations.firstIndex(where: { $0.listingID == listingID }) {
            guard networkAuctionBidReservations[index].instructionID == instructionID else { return false }
            networkAuctionBidReservations[index].maxPrice = maxPrice
            networkAuctionBidReservations[index].committedCost = maxPrice + listing.fee + listing.shippingCost
        } else {
            if isNewManualBid, !consumeOwnerWorkEffort(requiredWorkEffort) { return false }
            networkAuctionBidReservations.append(NetworkAuctionBidReservation(
                id: UUID(),
                listingID: listingID,
                storeID: storeID,
                maxPrice: maxPrice,
                committedCost: maxPrice + listing.fee + listing.shippingCost,
                resultTurn: turn + 1,
                instructionID: instructionID,
                handlerEmployeeID: handlerEmployeeID,
                targetTurn: turn + 1
            ))
            if isNewManualBid {
                stores[storeIndex].pendingPurchaseNegotiations += 1
            }
        }
        save()
        return true
    }

    func cancelNetworkAuctionBid(listingID: UUID) {
        networkAuctionBidReservations.removeAll { $0.listingID == listingID && $0.instructionID == nil }
        save()
    }

    @discardableResult
    func consignInventory(storeID: UUID, category: VehicleCategory, count: Int) -> Bool {
        guard count > 0, let index = stores.firstIndex(where: { $0.id == storeID && $0.isOperational }) else { return false }
        let eligible = stores[index].inventory.filter {
            $0.category == category && $0.productState == .stock && !$0.isInWorkshop && !$0.isReserved
        }
        guard eligible.reduce(0, { $0 + $1.count }) >= count else { return false }
        var remaining = count
        for batch in eligible where remaining > 0 {
            for _ in 0..<min(remaining, batch.count) {
                enqueueConsignment(storeIndex: index, inventoryID: batch.id)
                remaining -= 1
            }
        }
        recalculateAssets()
        save()
        return true
    }

    @discardableResult
    func consignInventory(storeID: UUID, inventoryID: UUID) -> Bool {
        guard let index = stores.firstIndex(where: { $0.id == storeID && $0.isOperational }),
              stores[index].inventory.contains(where: { $0.id == inventoryID && $0.count > 0 && !$0.isInWorkshop && !$0.isReserved }) else { return false }
        enqueueConsignment(storeIndex: index, inventoryID: inventoryID)
        recalculateAssets()
        save()
        return true
    }

    private func enqueueConsignment(storeIndex: Int, inventoryID: UUID) {
        let store = stores[storeIndex]
        guard let index = store.inventory.firstIndex(where: { $0.id == inventoryID }) else { return }
        let unit = store.inventory[index].singleUnit()
        let lane = VehicleCatalog.entry(id: unit.modelID).map { auctionLane(for: $0) } ?? auctionLane(for: unit.category)
        let proceeds = consignmentQuote(for: unit, store: store).proceeds
        stores[storeIndex].inventory[index].count -= 1
        if stores[storeIndex].inventory[index].count == 0 { stores[storeIndex].inventory.remove(at: index) }
        auctionConsignments.append(AuctionConsignment(
            id: UUID(), storeID: store.id, lane: lane, vehicle: unit, expectedProceeds: proceeds
        ))
    }

    // 仕入額や自店の値付けではなく、同じ年式・状態の業販相場で値決めする。
    func consignmentQuote(for unit: InventoryBatch, store: Store, inspected: Bool = false) -> (proceeds: Int, saleChance: Double) {
        let district = plot(id: store.plotID)?.district ?? .suburb
        let lane = VehicleCatalog.entry(id: unit.modelID).map { auctionLane(for: $0) } ?? auctionLane(for: unit.category)
        let wholesale = vehicleWholesaleValue(
            modelID: unit.modelID, category: unit.category, modelYear: unit.modelYear,
            mileage: unit.mileage, quality: unit.quality, in: district
        )
        let demand = vehicleDemand(unit.category, in: district)
        let age = inventoryAgingValueFactor(for: unit)
        let market = min(1.00, max(0.81, 0.90 + (demand - 0.7) * 0.12))
        let fault = inspected || unit.faultRevealed ? unit.fault : .none
        let issue = inspected ? unit.vehicleIssue?.kind : unit.disclosedIssue
        let condition = sourcingFaultDiscount(fault) * (issue?.disclosedValueFactor ?? 1)
        let improvedValue = Double(productizationMarketValueAddition(for: unit)) * 0.42
        // 出品直後の再流通は検査・輸送の負担が大きく、業者の買値が下がる。
        let relisting = 0.86 + 0.14 * min(1, Double(inventoryAgeWeeks(for: unit)) / 6)
        let hammer = (Double(wholesale) + improvedValue) * market * age * condition * relisting
        let chance = 0.79 + (demand - 0.7) * 0.20 + (unit.quality - 0.8) * 0.40
            - (1 - age) * 0.55 - (1 - condition) * 0.30
        let proceeds = max(0, Int(hammer) - lane.fee)
        return (proceeds, proceeds == 0 ? 0 : min(0.94, max(0.28, chance)))
    }

    func networkAuctionAssessment(for listing: NetworkAuctionListing, storeID: UUID) -> VehicleAssessment {
        let restoration = restorationQuote(
            category: listing.category,
            fault: listing.fault,
            condition: listing.condition,
            storeID: storeID
        )
        return vehicleAssessment(
            source: .networkAuction,
            condition: listing.condition,
            fault: listing.fault,
            actualRepairCost: restoration.finalCost,
            storeID: storeID,
            seed: listing.modelYear * 103 + listing.mileage / 100 + categoryIndex(listing.category),
            conditionVerified: listing.kind.isConditionVerified
        )
    }

    func auctionExpectedGrossProfit(
        for listing: AuctionListing,
        storeID: UUID,
        maxPrice: Int
    ) -> Int? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let targetCondition = listing.condition.restoredForRetail
        let retail = vehicleRetailValue(
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            quality: targetCondition.quality,
            in: plot.district
        )
        let repair = restorationQuote(
            category: listing.category,
            fault: listing.fault,
            condition: listing.condition,
            storeID: storeID
        ).finalCost
        let committed = maxPrice + listing.lane.fee + listing.lane.shippingCost
        // 整備担当がいない場合は、整備済み価格だけで入札を勧めない。
        if !hasServiceTechnician(storeID: storeID) {
            let currentRetail = vehicleRetailValue(
                modelID: listing.modelID, category: listing.category, modelYear: listing.modelYear,
                mileage: listing.mileage, quality: listing.condition.quality, in: plot.district
            )
            let realizable = Double(currentRetail) * sourcingFaultDiscount(listing.fault)
                * min(1, store.priceIndex) * competitivePriceFactor(in: plot.district)
            return min(Int(realizable), retail - repair) - committed
        }
        return retail - repair - committed
    }

    func networkAuctionExpectedGrossProfit(
        for listing: NetworkAuctionListing,
        storeID: UUID,
        maxPrice: Int
    ) -> Int? {
        guard let store = stores.first(where: { $0.id == storeID }),
              let plot = plot(id: store.plotID) else { return nil }
        let assessment = networkAuctionAssessment(for: listing, storeID: storeID)
        let targetCondition = assessment.condition.estimatedProfile.restoredForRetail
        let retail = vehicleRetailValue(
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            quality: targetCondition.quality,
            in: plot.district
        )
        return retail
            - maxPrice
            - listing.fee
            - listing.shippingCost
            - assessment.repairCostRange.upperBound
    }

    func auctionWinnerName(for result: AuctionBidResult) -> String? {
        result.winningCompetitorID.map { competitorName(for: $0) }
    }

    func recentCompetitorAuctionPurchases(competitorID: UUID, weeks: Int = 12) -> [CompetitorAuctionPurchase] {
        competitorAuctionPurchases.filter {
            $0.competitorID == competitorID && $0.purchasedTurn >= max(0, turn - weeks + 1)
        }
    }

    func competitorAuctionTrend(competitorID: UUID, storeID: UUID) -> String {
        guard hasMarketResearcher(storeID: storeID) else { return "市場調査担当を配置すると仕入れ動向が判明します" }
        let competitorName = competitorName(for: competitorID)
        guard currentResearchReport(storeID: storeID, kind: .competitorAnalysis, targetName: competitorName) != nil
                || currentResearchReport(storeID: storeID, kind: .competitorAnalysis) != nil else {
            return "\(competitorName)を調査キューへ追加すると仕入れ動向が判明します"
        }
        let purchases = recentCompetitorAuctionPurchases(competitorID: competitorID)
        guard !purchases.isEmpty else { return "直近12週間は目立ったAA仕入れなし" }
        let counts = Dictionary(grouping: purchases, by: \.category).mapValues(\.count)
        let categories = counts.sorted {
            $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value
        }.prefix(2).map { "\($0.key.name)\($0.value)台" }.joined(separator: "・")
        let visibleModels = marketResearchScore(for: storeID) >= 70 ? 3 : 1
        let models = purchases.prefix(visibleModels).map(\.vehicleName).joined(separator: "、")
        let range = marketForecastRange(value: purchases.count, storeID: storeID)
        return "推定\(range.lowerBound)〜\(range.upperBound)台増・\(categories)｜最近：\(models)"
    }

    func estimatedSourcingRepairCost(
        category: VehicleCategory,
        fault: MechanicalFaultSeverity,
        condition: VehicleConditionProfile,
        storeID: UUID?
    ) -> Int {
        restorationQuote(
            category: category,
            fault: fault,
            condition: condition,
            storeID: storeID
        ).finalCost
    }

    func resolveAuctionBids(at resolvingTurn: Int, notes: inout [String]) {
        let reservations = bidReservations.filter { $0.resultTurn <= resolvingTurn }
        for bid in reservations {
            let committedCost = bid.committedCost
            guard let listing = auctionListings.first(where: { $0.id == bid.listingID }) else {
                settleInstructionReservation(
                    instructionID: bid.instructionID,
                    committedCost: committedCost,
                    actualCost: nil,
                    vehicleName: "AA出品終了",
                    source: .auction,
                    failureReason: "出品終了"
                )
                bidReservations.removeAll { $0.id == bid.id }
                continue
            }
            guard stores.contains(where: { $0.id == bid.storeID }) else {
                settleInstructionReservation(
                    instructionID: bid.instructionID,
                    committedCost: committedCost,
                    actualCost: nil,
                    vehicleName: listing.vehicleName,
                    source: .auction,
                    failureReason: "対象店舗なし"
                )
                bidReservations.removeAll { $0.id == bid.id }
                continue
            }
            let seed = turn * 277 + listing.modelYear * 19 + listing.mileage / 500 + categoryIndex(listing.category) * 43
            let rivalBid = rivalBid(in: auctionField(for: listing, usesRemainingPlan: true), seed: seed)
            let rivalPrice = rivalBid?.maxPrice
            let wonCompetition = bid.maxPrice >= (rivalPrice ?? listing.reservePrice)
            let status: AuctionBidResultStatus
            var hammerPrice: Int
            let winningCompetitorID: UUID?
            if !wonCompetition {
                hammerPrice = rivalPrice ?? listing.reservePrice
                status = .exceededLimit
                winningCompetitorID = rivalBid?.competitorIndex.map { competitors[$0].id }
                if let competitorIndex = rivalBid?.competitorIndex {
                    recordCompetitorAuctionPurchase(listing: listing, competitorIndex: competitorIndex, hammerPrice: hammerPrice, purchasedTurn: resolvingTurn)
                }
                notes.append("\(listing.vehicleName)の入札は落札価格\(hammerPrice.currency)が上限\(bid.maxPrice.currency)を超え、\(winningCompetitorID.map(competitorName(for:)) ?? "他社")が落札しました")
            } else {
                hammerPrice = rivalPrice.map {
                    min(bid.maxPrice, max(listing.reservePrice, $0 + 1))
                } ?? listing.reservePrice
                let playerTotal = hammerPrice + listing.lane.fee + listing.lane.shippingCost
                if cash < playerTotal {
                    hammerPrice = rivalPrice ?? listing.reservePrice
                    status = .insufficientFunds
                    winningCompetitorID = rivalBid?.competitorIndex.map { competitors[$0].id }
                    if let competitorIndex = rivalBid?.competitorIndex {
                        recordCompetitorAuctionPurchase(
                            listing: listing,
                            competitorIndex: competitorIndex,
                            hammerPrice: rivalBid?.maxPrice ?? listing.reservePrice,
                            purchasedTurn: resolvingTurn
                        )
                    }
                    notes.append("\(listing.vehicleName)は落札圏内でしたが、諸費用込み\(playerTotal.currency)の資金を確保できず、\(winningCompetitorID.map(competitorName(for:)) ?? "他社")が落札しました")
                } else {
                    status = .won
                    winningCompetitorID = nil
                    let dispositionPlan: InventoryDispositionPlan = .retail
                    cash -= playerTotal
                    inboundShipments.append(InboundShipment(
                        id: UUID(),
                        storeID: bid.storeID,
                        source: .auction,
                        modelID: listing.modelID,
                        category: listing.category,
                        count: 1,
                        unitCost: playerTotal,
                        quality: listing.quality,
                        modelYear: listing.modelYear,
                        mileage: listing.mileage,
                        condition: listing.condition,
                        fault: listing.fault,
                        faultRevealed: true,
                        instructionID: bid.instructionID,
                        acquiredTurn: resolvingTurn,
                        monthsRemaining: 1,
                        dispositionPlan: dispositionPlan
                    ))
                    recordVehicleAcquisition(
                        storeID: bid.storeID, source: .auction, modelID: listing.modelID,
                        category: listing.category, count: 1, unitCost: playerTotal,
                        cashImpact: playerTotal, modelYear: listing.modelYear, mileage: listing.mileage,
                        quality: listing.quality, arrivalTurn: resolvingTurn + 1,
                        dispositionPlan: dispositionPlan
                    )
                    simulationTransactionHandler?(SimulationVehicleTransaction(
                        turn: resolvingTurn,
                        kind: .acquired,
                        storeID: bid.storeID,
                        source: .auction,
                        category: listing.category,
                        count: 1,
                        revenue: 0,
                        cost: playerTotal
                    ))
                    notes.append("翠浜AA・\(listing.lane.name)で\(listing.vehicleName)を\(hammerPrice.currency)で落札しました（会場費・輸送費込み \(playerTotal.currency)）")
                }
            }
            let total = hammerPrice + listing.lane.fee + listing.lane.shippingCost
            settleInstructionReservation(
                instructionID: bid.instructionID,
                committedCost: committedCost,
                actualCost: status == .won ? total : nil,
                vehicleName: listing.vehicleName,
                source: .auction,
                failureReason: status.name
            )
            auctionBidResults.insert(AuctionBidResult(
                id: UUID(),
                listingID: listing.id,
                storeID: bid.storeID,
                lane: listing.lane,
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                maxPrice: bid.maxPrice,
                hammerPrice: hammerPrice,
                totalCost: total,
                status: status,
                winningCompetitorID: winningCompetitorID,
                resolvedTurn: resolvingTurn
            ), at: 0)
            attributeAuctionResolution(
                employeeID: bid.handlerEmployeeID,
                storeID: bid.storeID,
                succeeded: status == .won,
                predictedGrossProfit: status == .won ? max(0, listing.marketPrice - total) : 0
            )
            auctionListings.removeAll { $0.id == listing.id }
            bidReservations.removeAll { $0.id == bid.id }
        }
        if auctionBidResults.count > 20 {
            auctionBidResults.removeLast(auctionBidResults.count - 20)
        }
    }

    private func attributeAuctionResolution(
        employeeID: UUID?,
        storeID: UUID,
        succeeded: Bool,
        predictedGrossProfit: Int
    ) {
        guard let employeeID,
              let storeIndex = stores.firstIndex(where: { $0.id == storeID }) else { return }
        updateEmployeePerformance(employeeID: employeeID, storeIndex: storeIndex) {
            if succeeded {
                $0.successes += 1
                $0.grossProfit += predictedGrossProfit
            }
        }
        awardEmployeeExperience(
            employeeID: employeeID,
            storeIndex: storeIndex,
            focus: .procurement,
            successful: succeeded
        )
    }

    private func settleInstructionReservation(
        instructionID: UUID?,
        committedCost: Int,
        actualCost: Int?,
        vehicleName: String,
        source: ProcurementSource,
        failureReason: String = "不成立"
    ) {
        guard let instructionID,
              let index = procurementInstructions.firstIndex(where: { $0.id == instructionID }) else { return }
        procurementInstructions[index].reservedBudget = max(
            0,
            procurementInstructions[index].reservedBudget - committedCost
        )
        if let actualCost {
            procurementInstructions[index].spentBudget += actualCost
            procurementInstructions[index].acquiredCount += 1
            procurementInstructions[index].lastResult = "\(source.name)で\(vehicleName)を取得・\(actualCost.currency)"
            recordProcurementActivity(
                instructionID: instructionID,
                source: source,
                acquiredCount: 1,
                spent: actualCost,
                result: "取得"
            )
        } else {
            procurementInstructions[index].lastResult = "\(source.name)の\(vehicleName)は\(failureReason)"
            recordProcurementActivity(
                instructionID: instructionID,
                source: source,
                result: failureReason
            )
        }
    }

    func resolveNetworkAuctionBids(at resolvingTurn: Int, notes: inout [String]) {
        let reservations = networkAuctionBidReservations.filter { $0.resultTurn <= resolvingTurn }
        for bid in reservations {
            guard let listing = networkAuctionListings.first(where: { $0.id == bid.listingID }) else {
                settleInstructionReservation(
                    instructionID: bid.instructionID,
                    committedCost: bid.committedCost,
                    actualCost: nil,
                    vehicleName: "ネット出品終了",
                    source: .networkAuction,
                    failureReason: "出品終了"
                )
                networkAuctionBidReservations.removeAll { $0.id == bid.id }
                continue
            }
            let committedCost = bid.committedCost
            guard stores.contains(where: { $0.id == bid.storeID }) else {
                settleInstructionReservation(
                    instructionID: bid.instructionID,
                    committedCost: committedCost,
                    actualCost: nil,
                    vehicleName: listing.vehicleName,
                    source: .networkAuction,
                    failureReason: "対象店舗なし"
                )
                networkAuctionBidReservations.removeAll { $0.id == bid.id }
                continue
            }
            let seed = turn * 311 + listing.modelYear * 17 + listing.mileage / 500 + categoryIndex(listing.category) * 61
            let rivalBid = rivalBid(in: networkAuctionField(for: listing, usesRemainingPlan: true), seed: seed)
            let rivalPrice = rivalBid?.maxPrice
            let wonCompetition = bid.maxPrice >= (rivalPrice ?? listing.reservePrice)
            let status: AuctionBidResultStatus
            var hammerPrice: Int
            let winningCompetitorID: UUID?
            if !wonCompetition {
                hammerPrice = rivalPrice ?? listing.reservePrice
                status = .exceededLimit
                winningCompetitorID = rivalBid?.competitorIndex.map { competitors[$0].id }
                if let competitorIndex = rivalBid?.competitorIndex {
                    recordCompetitorNetworkAuctionPurchase(
                        listing: listing,
                        competitorIndex: competitorIndex,
                        hammerPrice: hammerPrice,
                        purchasedTurn: resolvingTurn
                    )
                }
                notes.append("\(listing.vehicleName)のネット入札は落札価格\(hammerPrice.currency)が上限を超えました")
            } else {
                hammerPrice = rivalPrice.map {
                    min(bid.maxPrice, max(listing.reservePrice, $0 + 1))
                } ?? listing.reservePrice
                let playerTotal = hammerPrice + listing.fee + listing.shippingCost
                if cash < playerTotal {
                    status = .insufficientFunds
                    winningCompetitorID = rivalBid?.competitorIndex.map { competitors[$0].id }
                    if let competitorIndex = rivalBid?.competitorIndex {
                        recordCompetitorNetworkAuctionPurchase(
                            listing: listing,
                            competitorIndex: competitorIndex,
                            hammerPrice: rivalBid?.maxPrice ?? listing.reservePrice,
                            purchasedTurn: resolvingTurn
                        )
                    }
                    notes.append("\(listing.vehicleName)のネット入札は資金不足で落札できませんでした")
                } else {
                    status = .won
                    winningCompetitorID = nil
                    let dispositionPlan: InventoryDispositionPlan = .retail
                    cash -= playerTotal
                    inboundShipments.append(InboundShipment(
                        storeID: bid.storeID,
                        source: .networkAuction,
                        modelID: listing.modelID,
                        category: listing.category,
                        count: 1,
                        unitCost: playerTotal,
                        quality: listing.quality,
                        modelYear: listing.modelYear,
                        mileage: listing.mileage,
                        condition: listing.condition,
                        fault: listing.fault,
                        faultRevealed: networkAuctionAssessment(
                            for: listing,
                            storeID: bid.storeID
                        ).detectedFault != nil,
                        instructionID: bid.instructionID,
                        acquiredTurn: resolvingTurn,
                        monthsRemaining: 1,
                        dispositionPlan: dispositionPlan
                    ))
                    recordVehicleAcquisition(
                        storeID: bid.storeID, source: .networkAuction, modelID: listing.modelID,
                        category: listing.category, count: 1, unitCost: playerTotal,
                        cashImpact: playerTotal, modelYear: listing.modelYear, mileage: listing.mileage,
                        quality: listing.quality, arrivalTurn: resolvingTurn + 1,
                        dispositionPlan: dispositionPlan
                    )
                    simulationTransactionHandler?(SimulationVehicleTransaction(
                        turn: resolvingTurn,
                        kind: .acquired,
                        storeID: bid.storeID,
                        source: .networkAuction,
                        category: listing.category,
                        count: 1,
                        revenue: 0,
                        cost: playerTotal
                    ))
                    notes.append("社員専用ネットAAで\(listing.vehicleName)を\(hammerPrice.currency)で落札しました（諸費用込み \(playerTotal.currency)）")
                }
            }
            let total = hammerPrice + listing.fee + listing.shippingCost
            settleInstructionReservation(
                instructionID: bid.instructionID,
                committedCost: committedCost,
                actualCost: status == .won ? total : nil,
                vehicleName: listing.vehicleName,
                source: .networkAuction,
                failureReason: status.name
            )
            networkAuctionBidResults.insert(NetworkAuctionBidResult(
                id: UUID(),
                listingID: listing.id,
                storeID: bid.storeID,
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                maxPrice: bid.maxPrice,
                hammerPrice: hammerPrice,
                totalCost: total,
                status: status,
                winningCompetitorID: winningCompetitorID,
                resolvedTurn: resolvingTurn
            ), at: 0)
            attributeAuctionResolution(
                employeeID: bid.handlerEmployeeID,
                storeID: bid.storeID,
                succeeded: status == .won,
                predictedGrossProfit: status == .won ? max(0, listing.marketPrice - total) : 0
            )
            networkAuctionListings.removeAll { $0.id == listing.id }
            networkAuctionBidReservations.removeAll { $0.id == bid.id }
        }
        if networkAuctionBidResults.count > 20 {
            networkAuctionBidResults.removeLast(networkAuctionBidResults.count - 20)
        }
    }

    /// 競合が1回の締切で仕入れられる台数と予算。展示枠の6割まで、1店2台、現金の4割を上限にする。
    private func competitorAuctionPlan(for competitor: Competitor) -> (slots: Int, budget: Int) {
        let slots = competitor.branches.reduce(0) { total, branch in
            let target = Int(ceil(Double(branch.capacity) * 0.60))
            return total + min(2, max(0, target - branch.inventoryCount))
        }
        return (slots, max(0, competitor.cash * 40 / 100))
    }

    func prepareCompetitorAuctionPlans() {
        competitorAuctionSlotsRemaining = [:]
        competitorAuctionBudgetRemaining = [:]
        for competitor in competitors {
            let plan = competitorAuctionPlan(for: competitor)
            competitorAuctionSlotsRemaining[competitor.id] = plan.slots
            competitorAuctionBudgetRemaining[competitor.id] = plan.budget
        }
    }

    private func competitorCanUseAuctionPlan(
        index: Int,
        totalCost: Int,
        usesRemainingPlan: Bool = true
    ) -> Bool {
        guard competitors.indices.contains(index) else { return false }
        let competitor = competitors[index]
        var plan = competitorAuctionPlan(for: competitor)
        // 成約見込みは次の締切の競争を示す値なので、直前の週次処理で使い切った
        // 残り枠ではなく、今の在庫と現金で立てる次の計画を使う。残り枠は実決済だけで使う。
        if usesRemainingPlan {
            plan.slots = competitorAuctionSlotsRemaining[competitor.id] ?? plan.slots
            plan.budget = competitorAuctionBudgetRemaining[competitor.id] ?? plan.budget
        }
        return plan.slots > 0 && plan.budget >= totalCost
    }

    private func consumeCompetitorAuctionPlan(index: Int, totalCost: Int) {
        guard competitors.indices.contains(index) else { return }
        let competitor = competitors[index]
        let id = competitor.id
        let plan = competitorAuctionPlan(for: competitor)
        competitorAuctionSlotsRemaining[id] = max(0, (competitorAuctionSlotsRemaining[id] ?? plan.slots) - 1)
        competitorAuctionBudgetRemaining[id] = max(0, (competitorAuctionBudgetRemaining[id] ?? plan.budget) - totalCost)
    }

    private struct AuctionRivalBid {
        let competitorIndex: Int?
        let maxPrice: Int
    }

    // Only the rolls vary between samples. A real auction always builds a fresh
    // field, so each purchase consumes the current cash, slots and inventory.
    private struct AuctionField {
        struct Bidder {
            let index: Int
            let limit: Int
            let participation: Double
            let baseWillingness: Double
            let interestScale: Double
        }
        let bidders: [Bidder]
        let wholesaleParticipation: Double
        let reservePrice: Int
        let marketPrice: Int
        let online: Bool
    }

    private func auctionField(for listing: AuctionListing, usesRemainingPlan: Bool) -> AuctionField {
        prepareField(category: listing.category, modelID: listing.modelID, condition: listing.condition,
                     fault: listing.fault, reservePrice: listing.reservePrice, marketPrice: listing.marketPrice,
                     costs: listing.lane.fee + listing.lane.shippingCost, online: false,
                     usesRemainingPlan: usesRemainingPlan) { competitor in
            competitorAuctionProfitCeiling(for: competitor, listing: listing)
        }
    }

    private func networkAuctionField(for listing: NetworkAuctionListing, usesRemainingPlan: Bool) -> AuctionField {
        let repair = estimatedSourcingRepairCost(category: listing.category, fault: listing.fault,
                                                condition: listing.condition, storeID: nil)
        return prepareField(category: listing.category, modelID: listing.modelID, condition: listing.condition,
                            fault: listing.fault, reservePrice: listing.reservePrice, marketPrice: listing.marketPrice,
                            costs: listing.fee + listing.shippingCost, online: true,
                            usesRemainingPlan: usesRemainingPlan) { competitor in
            let retail = competitor.plotIDs.compactMap { plot(id: $0)?.district }.map { district in
                vehicleRetailValue(modelID: listing.modelID, category: listing.category,
                                   modelYear: listing.modelYear, mileage: listing.mileage,
                                   quality: listing.quality, in: district)
            }.max() ?? 0
            return retail - repair - listing.fee - listing.shippingCost - max(12, retail / 10)
        }
    }

    private func prepareField(
        category: VehicleCategory, modelID: String, condition: VehicleConditionProfile,
        fault: MechanicalFaultSeverity, reservePrice: Int, marketPrice: Int, costs: Int,
        online: Bool, usesRemainingPlan: Bool, profitCeiling: (Competitor) -> Int
    ) -> AuctionField {
        let heat = competitorListingHeat(category: category)
        let profiles = competitors.indices.compactMap { index in
            competitorBidProfile(competitorIndex: index, category: category, condition: condition,
                                 fault: fault, modelID: modelID, onlineRisk: online)
                .map { (index: index, profile: $0) }
        }
        // As before, select the hot-listing favourite before checking cash.
        let forced = competitorListingIsHot(category: category, heat: heat)
            ? profiles.max(by: { $0.profile.score < $1.profile.score })?.index : nil
        let bidders = profiles.compactMap { entry -> AuctionField.Bidder? in
            let index = entry.index
            let competitor = competitors[index]
            let available = competitor.cash - costs
            guard available >= reservePrice,
                  competitorCanUseAuctionPlan(index: index, totalCost: reservePrice + costs,
                                              usesRemainingPlan: usesRemainingPlan) else { return nil }
            let limit = min(available, profitCeiling(competitor))
            guard limit >= reservePrice else { return nil }
            let chance = forced == index ? 1 : competitorBidParticipationChance(
                competitorIndex: index, profile: entry.profile, heat: heat, onlineRisk: online, fault: fault
            )
            let match = competitor.category == category
            let strategy = competitorAuctionStrategyFit(competitor, category: category)
            let base = online ? 0.80 + (match ? 0.10 : strategy) : 0.78 + (match ? 0.09 : 0) + strategy
            let specialty = match ? 1.7 : 1.0 + (competitor.targetInventoryShare[category] ?? 0) * 0.9
            return AuctionField.Bidder(index: index, limit: limit, participation: chance,
                                       baseWillingness: base, interestScale: specialty * (0.75 + competitor.strength * 0.25))
        }
        let wholesale = wholesaleParticipation(category: category, condition: condition, fault: fault,
                                                heat: heat, onlineRisk: online)
        return AuctionField(bidders: bidders, wholesaleParticipation: wholesale, reservePrice: reservePrice,
                            marketPrice: marketPrice, online: online)
    }

    private func rivalBid(in field: AuctionField, seed: Int, namedOnly: Bool = false) -> AuctionRivalBid? {
        var winner: AuctionRivalBid?
        var bestInterest = 0.0
        for bidder in field.bidders {
            let index = bidder.index
            let rollSeed = field.online ? seed + index * 991 + 97 : seed + index * 997 + 83
            guard marketRoll(seed: rollSeed) < bidder.participation else { continue }
            let price: Int
            let interest: Double
            if field.online {
                interest = 0
                let variation = marketRoll(seed: seed + index * 53 + 11) * 0.24
                let willingness = min(1.22, max(0.76, bidder.baseWillingness + variation))
                price = min(bidder.limit, Int(Double(field.marketPrice) * willingness))
            } else {
                interest = bidder.interestScale * (0.82 + marketRoll(seed: seed + index * 31) * 0.36)
                let variation = marketRoll(seed: seed + index * 47 + 19) * 0.22
                let willingness = min(1.24, max(0.78, bidder.baseWillingness + variation + min(0.05, interest / 50)))
                price = min(bidder.limit, Int((Double(field.marketPrice) * willingness).rounded()))
            }
            guard price >= field.reservePrice else { continue }
            if let winner, price < winner.maxPrice || (price == winner.maxPrice && interest <= bestInterest) { continue }
            winner = AuctionRivalBid(competitorIndex: index, maxPrice: price)
            bestInterest = interest
        }
        if !namedOnly, let price = unaffiliatedWholesaleBid(field: field, seed: seed + (field.online ? 5_033 : 4_099)),
           price > (winner?.maxPrice ?? Int.min) {
            return AuctionRivalBid(competitorIndex: nil, maxPrice: price)
        }
        return winner
    }

    private func wholesaleParticipation(
        category: VehicleCategory, condition: VehicleConditionProfile, fault: MechanicalFaultSeverity,
        heat: Double, onlineRisk: Bool
    ) -> Double {
        // 一般流通の匿名業者は、専門設備が必要な重大故障・不動車には参加しない。
        // それらは従来どおり、整備環境と専門方針を持つ名前付き競合だけが判断する。
        guard fault != .major, fault != .immobile else { return 0 }
        let categoryInterest: Double = switch category {
        case .kei: 0.48
        case .compact: 0.44
        case .sedan: 0.32
        case .minivan: 0.56
        case .suv: 0.52
        case .sports: 0.36
        case .pickup: 0.40
        }
        let conditionFactor = min(1.08, max(0.62, 0.62 + condition.quality * 0.46))
        let faultFactor: Double = switch fault {
        case .none: 1
        case .minor: 0.82
        case .major: 0.57
        case .immobile: 0.34
        }
        let onlineFactor = onlineRisk ? 0.78 : 1.0
        let demandFactor = min(1.35, max(0.70, heat))
        return min(
            0.88,
            max(0.06, categoryInterest * conditionFactor * faultFactor * onlineFactor * demandFactor)
        )
    }

    private func unaffiliatedWholesaleBid(field: AuctionField, seed: Int) -> Int? {
        guard marketRoll(seed: seed) < field.wholesaleParticipation else { return nil }
        let reservePrice = field.reservePrice
        let marketPrice = field.marketPrice

        // 名前付き競合の在庫枠とは別に、会場には市外の業者も参加する。
        // 開始価格と業者間相場の間で上限を作り、最低額の一律100%を防ぐ。
        let priceRoll = marketRoll(seed: seed + 1_321)
        let marketCeiling = max(
            reservePrice + 1,
            Int((Double(marketPrice) * (0.90 + priceRoll * 0.16)).rounded())
        )
        let span = max(1, marketCeiling - reservePrice)
        let aggressiveness = 0.18 + marketRoll(seed: seed + 2_357) * 0.82
        return reservePrice + max(1, Int((Double(span) * aggressiveness).rounded()))
    }

    private typealias CompetitorBidProfile = (
        branchIndex: Int,
        focus: Double,
        inventoryNeed: Double,
        customerFit: Double,
        score: Double
    )

    private func competitorBidProfile(
        competitorIndex: Int,
        category: VehicleCategory,
        condition: VehicleConditionProfile,
        fault: MechanicalFaultSeverity,
        modelID: String,
        onlineRisk: Bool
    ) -> CompetitorBidProfile? {
        guard competitors.indices.contains(competitorIndex) else { return nil }
        let competitor = competitors[competitorIndex]
        let categoryInventory = competitor.branches.reduce(0) { total, branch in
            total + branch.inventory
                .filter { $0.category == category }
                .reduce(0) { $0 + $1.count }
        }
        let totalInventory = competitor.branches.reduce(0) { $0 + $1.inventoryCount }
        let currentShare = Double(categoryInventory) / Double(max(1, totalInventory))
        let anyPriority = competitor.branches.contains {
            $0.marketPolicy.priorityCategories.contains(category)
        }
        let targetShare = competitor.targetInventoryShare[category]
            ?? (anyPriority ? 0.24 : 0.07)
        let inventoryNeed = min(1, max(0, 0.45 + (targetShare - currentShare) * 3.2))
        let origin = VehicleCatalog.entry(id: modelID)?.origin

        return competitor.branches.indices.compactMap { branchIndex -> CompetitorBidProfile? in
            let branch = competitor.branches[branchIndex]
            guard branch.inventoryCount < branch.capacity,
                  branch.marketPolicy.acceptedConditions.contains(condition.band) else { return nil }
            if onlineRisk, fault == .immobile,
               !branch.marketPolicy.acceptedConditions.contains(.faulty) {
                return nil
            }

            let isPriority = branch.marketPolicy.priorityCategories.contains(category)
            let isCoreCategory = isPriority || competitor.category == category
            if !isCoreCategory {
                // 専門外は、在庫を補う合理性があっても状態リスクまでは取らない。
                // 「何でも安ければ入札」にならないよう、通常・無故障車に限定する。
                guard condition.band == .normal, fault == .none else { return nil }
            }
            if fault == .major || fault == .immobile {
                guard branch.marketPolicy.acceptedConditions.contains(.faulty),
                      branch.facilities.contains(.serviceWorkshop) else { return nil }
            }
            var focus: Double
            if isCoreCategory {
                focus = 1
            } else {
                focus = max(
                    competitor.name == "ドライブMAX" ? 0.30 : 0.10,
                    0.16 + competitorAuctionStrategyFit(competitor, category: category) * 3
                )
            }
            if competitor.name == "プレミアモータース" {
                focus *= origin == .imported ? 1.12 : 0.88
            } else if competitor.name == "バリューオート", origin == .imported {
                focus *= 0.70
            }
            focus = min(1, max(0.05, focus))

            let customerFit = competitorCustomerCategoryFit(
                purpose: branch.marketPolicy.targetPurpose,
                category: category
            )
            let capacityNeed = 1 - Double(branch.inventoryCount) / Double(max(1, branch.capacity))
            let riskFit: Double
            switch (condition.band, fault) {
            case (.faulty, _), (_, .major), (_, .immobile):
                riskFit = branch.facilities.contains(.serviceWorkshop) ? 0.75 : 0.35
            case (.rough, _), (_, .minor):
                riskFit = 0.82
            default:
                riskFit = 1
            }
            let score = (
                focus * 0.47
                    + inventoryNeed * 0.25
                    + customerFit * 0.16
                    + capacityNeed * 0.12
            ) * riskFit
            guard isPriority || inventoryNeed >= 0.35 || score >= 0.42 else { return nil }
            return (
                branchIndex: branchIndex,
                focus: focus,
                inventoryNeed: inventoryNeed,
                customerFit: customerFit,
                score: score
            )
        }.max(by: { $0.score < $1.score })
    }

    private func competitorBidParticipationChance(
        competitorIndex: Int,
        profile: CompetitorBidProfile,
        heat: Double,
        onlineRisk: Bool,
        fault: MechanicalFaultSeverity
    ) -> Double {
        let competitor = competitors[competitorIndex]
        var chance = 0.03
            + profile.focus * 0.38
            + profile.inventoryNeed * 0.24
            + profile.customerFit * 0.10
        if profile.focus < 0.50 { chance *= 0.62 }
        chance += min(0.24, max(0, heat - 1) * 0.75)
        if onlineRisk {
            chance *= min(
                0.92,
                0.56
                    + Double(competitor.researchAbility) / 400
                    + Double(competitor.serviceAbility) / 650
            )
        }
        if fault == .major || fault == .immobile {
            chance *= 0.68
        }
        return min(heat >= 1.18 ? 0.92 : 0.82, max(0.03, chance))
    }

    private func competitorCustomerCategoryFit(
        purpose: CustomerPurpose,
        category: VehicleCategory
    ) -> Double {
        switch purpose {
        case .general:
            return [.kei, .compact, .minivan].contains(category) ? 1 : 0.62
        case .family:
            return [.minivan, .suv, .kei, .compact].contains(category) ? 1 : 0.42
        case .outdoor:
            return [.suv, .pickup, .minivan].contains(category) ? 1 : 0.35
        case .camper:
            return category == .minivan ? 1 : 0.25
        case .work, .mobileBusiness:
            return [.pickup, .minivan].contains(category) ? 1 : 0.28
        case .corporate:
            return [.sedan, .compact, .minivan].contains(category) ? 1 : 0.38
        case .performance:
            return [.sports, .sedan].contains(category) ? 1 : 0.22
        case .welfare:
            return [.minivan, .kei].contains(category) ? 1 : 0.30
        }
    }

    private func competitorListingHeat(category: VehicleCategory) -> Double {
        var heat = marketDemandIndex
        for competitor in competitors {
            for branch in competitor.branches {
                guard let district = plot(id: branch.plotID)?.district else { continue }
                heat = max(heat, vehicleDemand(category, in: district))
            }
        }
        for trend in segmentTrends
            where trend.categories.contains(category)
                && trend.startTurn <= turn
                && trend.endTurn > turn {
            heat = max(heat, trend.multiplier(at: turn))
        }
        return heat
    }

    private func competitorListingIsHot(category: VehicleCategory, heat: Double) -> Bool {
        if heat >= 1.45 || marketDemandIndex >= 1.18 { return true }
        return segmentTrends.contains {
            $0.categories.contains(category)
                && $0.startTurn <= turn
                && $0.endTurn > turn
                && $0.multiplier(at: turn) >= 1.12
        }
    }

    func competitorAuctionProfitCeiling(for competitor: Competitor, listing: AuctionListing) -> Int {
        let retailValues = competitor.plotIDs.compactMap { plot(id: $0)?.district }.map { district in
            vehicleRetailValue(
                modelID: listing.modelID,
                category: listing.category,
                modelYear: listing.modelYear,
                mileage: listing.mileage,
                quality: listing.quality,
                in: district
            )
        }
        guard let bestRetail = retailValues.max() else { return 0 }
        let categoryFit = competitor.category == listing.category
        let strategyFit = competitorAuctionStrategyFit(competitor, category: listing.category)
        let targetMargin = max(0.07, 0.15 - (categoryFit ? 0.035 : 0) - max(0, strategyFit) * 0.20 - competitor.strength * 0.015)
        let requiredProfit = Int((Double(bestRetail) * targetMargin).rounded())
        return max(0, bestRetail - requiredProfit - listing.lane.fee - listing.lane.shippingCost)
    }

    private func competitorAuctionStrategyFit(_ competitor: Competitor, category: VehicleCategory) -> Double {
        switch competitor.name {
        case "バリューオート": return [.kei, .compact, .minivan].contains(category) ? 0.07 : -0.05
        case "プレミアモータース": return [.sedan, .sports].contains(category) ? 0.12 : (category == .suv ? 0.04 : -0.06)
        default: return [.suv, .minivan, .pickup].contains(category) ? 0.08 : -0.02
        }
    }

    func recordCompetitorAuctionPurchase(listing: AuctionListing, competitorIndex: Int, hammerPrice: Int, purchasedTurn: Int) {
        guard competitors.indices.contains(competitorIndex) else { return }
        let totalCost = hammerPrice + listing.lane.fee + listing.lane.shippingCost
        guard competitorCanUseAuctionPlan(index: competitorIndex, totalCost: totalCost),
              competitors[competitorIndex].cash >= totalCost,
              let branchIndex = competitors[competitorIndex].branches.indices
                .filter({ branchIndex in
                    let branch = competitors[competitorIndex].branches[branchIndex]
                    let target = Int(ceil(Double(branch.capacity) * 0.60))
                    return branch.inventoryCount < min(branch.capacity, target)
                })
                .max(by: {
                    let left = competitors[competitorIndex].branches[$0].marketPolicy.priorityCategories.contains(listing.category)
                    let right = competitors[competitorIndex].branches[$1].marketPolicy.priorityCategories.contains(listing.category)
                    return !left && right
                }) else { return }
        competitors[competitorIndex].cash -= totalCost
        addCompetitorInventory(competitorIndex: competitorIndex, branchIndex: branchIndex, category: listing.category, purpose: .general, count: 1, unitCost: totalCost, quality: listing.quality, productState: .stock)
        consumeCompetitorAuctionPlan(index: competitorIndex, totalCost: totalCost)
        competitorAuctionPurchases.insert(CompetitorAuctionPurchase(
            id: UUID(),
            listingID: listing.id,
            competitorID: competitors[competitorIndex].id,
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            hammerPrice: hammerPrice,
            purchasedTurn: purchasedTurn
        ), at: 0)
        if competitorAuctionPurchases.count > 240 {
            competitorAuctionPurchases.removeLast(competitorAuctionPurchases.count - 240)
        }
    }

    private func recordCompetitorNetworkAuctionPurchase(
        listing: NetworkAuctionListing,
        competitorIndex: Int,
        hammerPrice: Int,
        purchasedTurn: Int
    ) {
        guard competitors.indices.contains(competitorIndex) else { return }
        let totalCost = hammerPrice + listing.fee + listing.shippingCost
        guard competitorCanUseAuctionPlan(index: competitorIndex, totalCost: totalCost),
              competitors[competitorIndex].cash >= totalCost,
              let branchIndex = competitors[competitorIndex].branches.indices
                .filter({ branchIndex in
                    let branch = competitors[competitorIndex].branches[branchIndex]
                    let target = Int(ceil(Double(branch.capacity) * 0.60))
                    return branch.inventoryCount < min(branch.capacity, target)
                })
                .max(by: {
                    let left = competitors[competitorIndex].branches[$0].marketPolicy.priorityCategories.contains(listing.category)
                    let right = competitors[competitorIndex].branches[$1].marketPolicy.priorityCategories.contains(listing.category)
                    return !left && right
                }) else { return }
        competitors[competitorIndex].cash -= totalCost
        addCompetitorInventory(
            competitorIndex: competitorIndex,
            branchIndex: branchIndex,
            category: listing.category,
            purpose: .general,
            count: 1,
            unitCost: totalCost,
            quality: listing.quality,
            productState: .stock
        )
        consumeCompetitorAuctionPlan(index: competitorIndex, totalCost: totalCost)
        competitorAuctionPurchases.insert(CompetitorAuctionPurchase(
            id: UUID(),
            listingID: listing.id,
            competitorID: competitors[competitorIndex].id,
            modelID: listing.modelID,
            category: listing.category,
            modelYear: listing.modelYear,
            mileage: listing.mileage,
            hammerPrice: hammerPrice,
            purchasedTurn: purchasedTurn
        ), at: 0)
    }

    func resolveCompetitorAuctionPurchases(at resolvingTurn: Int, notes: inout [String]) {
        let listings = auctionListings
            .filter { listing in
                listing.createdTurn < resolvingTurn
                    && !bidReservations.contains(where: { $0.listingID == listing.id })
            }
            .sorted { $0.createdTurn < $1.createdTurn }
        var purchaseCounts: [UUID: Int] = [:]
        for listing in listings.prefix(7) {
            let seed = resolvingTurn * 359 + listing.modelYear * 17 + listing.mileage / 1_000
            let field = auctionField(for: listing, usesRemainingPlan: true)
            guard let bid = rivalBid(in: field, seed: seed, namedOnly: true),
                  let index = bid.competitorIndex else { continue }
            recordCompetitorAuctionPurchase(listing: listing, competitorIndex: index, hammerPrice: bid.maxPrice, purchasedTurn: resolvingTurn)
            purchaseCounts[competitors[index].id, default: 0] += 1
            auctionListings.removeAll { $0.id == listing.id }
        }
        guard !purchaseCounts.isEmpty,
              stores.contains(where: { hasMarketResearcher(storeID: $0.id) }) else { return }
        let summary = purchaseCounts.map { "\(competitorName(for: $0.key)) \($0.value)台" }.sorted().joined(separator: "、")
        notes.append("市場調査：今週の競合AA仕入れは\(summary)")
    }

    func settleAuctionConsignments(notes: inout [String]) -> (proceeds: Int, sold: Int) {
        var receipts = 0
        var sold = 0
        for order in auctionConsignments {
            guard let index = stores.firstIndex(where: { $0.id == order.storeID }) else { continue }
            let store = stores[index]
            let unit = order.vehicle
            let quote = consignmentQuote(for: unit, store: store, inspected: true)
            let seed = turn * 49_979 + store.plotID * 827 + unit.modelYear * 61
                + unit.mileage * 13 + categoryIndex(unit.category) * 101 + unit.acquiredTurn * 31
            guard store.isOperational, quote.proceeds > 0, marketRoll(seed: seed) < quote.saleChance else {
                stores[index].inventory.append(unit)
                notes.append("出品車 \(unit.vehicleName) は流札し、元の店舗へ戻りました")
                continue
            }
            let hammer = Double(quote.proceeds + order.lane.fee) * (0.92 + marketRoll(seed: seed + 139) * 0.16)
            let net = max(1, Int(hammer) - order.lane.fee)
            // 手数料控除後の売上と簿価を店舗別PLへ。入金は週末の売上回収で一度だけ行う。
            stores[index].pendingManualSales += 1
            stores[index].pendingManualRevenue += net
            stores[index].pendingManualCOGS += unit.averageCost
            receipts += net
            sold += 1
            recordVehicleSale(storeID: store.id, batch: unit, count: 1, channel: "AA出品", unitPrice: net, totalCashImpact: net)
            simulationTransactionHandler?(SimulationVehicleTransaction(
                turn: turn, kind: .sold, storeID: store.id, source: nil,
                category: unit.category, count: 1, revenue: net, cost: unit.averageCost
            ))
            notes.append("出品車 \(unit.vehicleName) が成約。手取り\(net.currency)、損益\((net - unit.averageCost).currency)")
        }
        auctionConsignments.removeAll()
        return (receipts, sold)
    }

    private var availableListingCombinations: [(category: VehicleCategory, origin: VehicleOrigin)] {
        VehicleCategory.allCases.flatMap { category in
            availableOrigins(for: category)
                .sorted { $0.rawValue < $1.rawValue }
                .map { (category: category, origin: $0) }
        }
    }

    func generateAuctionListings() {
        let targetCount = 72
        var listings = turn > 0 ? [] : auctionListings
        listings.reserveCapacity(targetCount)
        let legendary = VehicleCatalog.rareClassics.first { $0.collectorRarity == .legendary }
        let legendaryDue = turn > 0 && (turn + abs(simulationSeed % 24)).isMultiple(of: 24)
        let legendaryAlreadyListed = listings.contains {
            VehicleCatalog.entry(id: $0.modelID)?.collectorRarity == .legendary
        }
        if legendaryDue, !legendaryAlreadyListed, let model = legendary {
            let profile = usedVehicleProfile(for: model, seed: turn * 1_009 + simulationSeed)
            let vehicleState = sourcingVehicleState(
                quality: profile.quality,
                seed: turn * 1_021 + simulationSeed,
                faultRate: 0.06
            )
            let market = vehicleWholesaleValue(
                modelID: model.id,
                category: model.category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: vehicleState.condition.quality,
                in: .downtown
            )
            listings.append(AuctionListing(
                id: UUID(),
                lane: .premium,
                modelID: model.id,
                category: model.category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: vehicleState.condition.quality,
                condition: vehicleState.condition,
                fault: vehicleState.fault,
                reservePrice: max(6_000, market * 92 / 100),
                marketPrice: market,
                seller: "名門コレクション放出・伝説級",
                createdTurn: turn
            ))
            recordCityEvent(CityEvent(
                turn: turn,
                kind: .auction,
                title: "伝説級クラシックが出品",
                detail: "\(model.fullName)が都心プレミアAAへ出品されました"
            ))
        }
        var missing = availableListingCombinations.filter { combination in
            !listings.contains {
                $0.category == combination.category
                    && VehicleCatalog.entry(id: $0.modelID)?.origin == combination.origin
                    && VehicleCatalog.entry(id: $0.modelID)?.isRareClassic == false
            }
        }
        while listings.count < targetCount {
            let index = listings.count + turn * 5
            let missingCombination = missing.first
            var lane = AuctionLane.allCases[index % AuctionLane.allCases.count]
            let categories: [VehicleCategory]
            switch lane {
            case .standard: categories = [.kei, .compact, .minivan]
            case .logistics: categories = [.pickup, .suv, .minivan, .sedan]
            case .premium: categories = [.sports, .sports, .sedan, .suv]
            }
            let classicCandidates = VehicleCatalog.rareClassics.filter {
                $0.collectorRarity == .rare && categories.contains($0.category)
            }
            let isRareClassicListing = !classicCandidates.isEmpty && abs(index + turn * 17).isMultiple(of: 41)
            let model: VehicleCatalogEntry
            if isRareClassicListing {
                model = classicCandidates[abs(index * 7 + turn * 3) % classicCandidates.count]
            } else if let missingCombination,
                      let missingModel = vehicleModelIfAvailable(
                        for: missingCombination.category,
                        origin: missingCombination.origin,
                        seed: index * 43 + turn * 101
                      ) {
                model = missingModel
                lane = auctionLane(for: missingModel)
            } else {
                let normalCategory = categories[(index / 2 + turn) % categories.count]
                let premiumOrigin: VehicleOrigin? = lane == .premium
                    ? ((index % 5) < 3 ? .imported : .domestic)
                    : nil
                model = vehicleModel(
                    for: normalCategory,
                    origin: premiumOrigin,
                    seed: index * 43 + (index / 3) * 17 + turn * 101
                )
            }
            let category = model.category
            let profile = usedVehicleProfile(
                for: model,
                seed: index * 173 + turn * 109 + 31,
                maximumAge: lane == .premium ? 6 : 14
            )
            let pricingDistrict: DistrictKind = lane == .premium ? .downtown : lane == .logistics ? .industrial : .station
            let calculatedMarket = vehicleWholesaleValue(
                modelID: model.id,
                category: category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: profile.quality,
                in: pricingDistrict
            )
            var vehicleState = sourcingVehicleState(
                quality: profile.quality,
                seed: index * 197 + turn * 131,
                faultRate: 0.14
            )
            let faultDiscount = sourcingFaultDiscount(vehicleState.fault)
            let rawMarket = max(18, Int(Double(calculatedMarket) * faultDiscount))
            let market: Int
            let reserve: Int
            if model.isRareClassic {
                market = rawMarket
                reserve = max(28, market * (78 + (index % 13)) / 100)
            } else {
                var retail = DistrictKind.allCases.map {
                    vehicleRetailValue(
                        modelID: model.id,
                        category: category,
                        modelYear: profile.modelYear,
                        mileage: profile.mileage,
                        quality: vehicleState.condition.restoredForRetail.quality,
                        in: $0
                    )
                }.min() ?? standardRetailPrice(of: category)
                var repair = estimatedSourcingRepairCost(
                    category: category,
                    fault: vehicleState.fault,
                    condition: vehicleState.condition,
                    storeID: nil
                )
                let fixedCosts = lane.fee + lane.listingPricingShippingAllowance
                let minimumReserve = 10
                let minimumGross = Int((Double(retail) * 0.15).rounded())
                if retail - repair - fixedCosts - minimumReserve < minimumGross {
                    // 安価な車両に重故障を組み合わせると、開始価格まで下げても
                    // 修理費込みで赤字が確定する。検査済みAAの通常枠では、
                    // そのような車両は出品前検査で除外する。
                    vehicleState = (condition: vehicleState.condition.restoredForRetail, fault: .none)
                    retail = DistrictKind.allCases.map {
                        vehicleRetailValue(
                            modelID: model.id,
                            category: category,
                            modelYear: profile.modelYear,
                            mileage: profile.mileage,
                            quality: vehicleState.condition.restoredForRetail.quality,
                            in: $0
                        )
                    }.min() ?? standardRetailPrice(of: category)
                    repair = estimatedSourcingRepairCost(
                        category: category,
                        fault: vehicleState.fault,
                        condition: vehicleState.condition,
                        storeID: nil
                    )
                }
                // AAは開始価格なら15〜25%程度の上振れ余地を持たせ、
                // 競り上がった業者間相場では概ね-5〜12%まで振れる。
                let reserveMargin = 0.15 + transactionRoll(
                    seed: index * 229 + turn * 163 + categoryIndex(category) * 19
                ) * 0.10
                let marketMargin = -0.05 + transactionRoll(
                    seed: index * 233 + turn * 167 + categoryIndex(category) * 23
                ) * 0.17
                let reserveCeiling = max(
                    10,
                    retail
                        - Int((Double(retail) * reserveMargin).rounded())
                        - repair
                        - fixedCosts
                )
                let marketTarget = max(
                    reserveCeiling,
                    retail
                        - Int((Double(retail) * marketMargin).rounded())
                        - repair
                        - fixedCosts
                )
                reserve = reserveCeiling
                market = max(reserve, marketTarget)
            }
            let seller = isRareClassicListing
                ? "コレクター放出・現状渡し"
                : lane == .premium ? "輸入車正規店・下取車" : (index.isMultiple(of: 3) ? "法人リース" : "中古車業者")
            listings.append(AuctionListing(
                id: UUID(),
                lane: lane,
                modelID: model.id,
                category: category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: vehicleState.condition.quality,
                condition: vehicleState.condition,
                fault: vehicleState.fault,
                reservePrice: reserve,
                marketPrice: market,
                seller: seller,
                createdTurn: turn
            ))
            if !model.isRareClassic {
                missing.removeAll { $0.category == category && $0.origin == model.origin }
            }
        }
        auctionListings = listings
    }

    private func auctionLane(for model: VehicleCatalogEntry) -> AuctionLane {
        if model.isRareClassic { return .premium }
        if model.origin == .imported {
            return [.minivan, .pickup].contains(model.category) ? .logistics : .premium
        }
        return switch model.category {
        case .kei, .compact, .minivan: .standard
        case .pickup: .logistics
        case .sedan, .suv, .sports: .premium
        }
    }

    private func auctionLane(for category: VehicleCategory) -> AuctionLane {
        switch category {
        case .kei, .compact, .minivan: .standard
        case .pickup: .logistics
        case .sedan, .suv, .sports: .premium
        }
    }

    private func sourcingVehicleState(
        quality: Double,
        seed: Int,
        faultRate: Double
    ) -> (condition: VehicleConditionProfile, fault: MechanicalFaultSeverity) {
        let base = min(94, max(32, Int((quality * 100).rounded())))
        let hasFault = transactionRoll(seed: seed + 17) < faultRate
        let fault: MechanicalFaultSeverity
        if hasFault {
            let roll = transactionRoll(seed: seed + 23)
            fault = roll < 0.18 ? .immobile : (roll < 0.50 ? .major : .minor)
        } else {
            fault = .none
        }
        let condition = VehicleConditionProfile(
            exterior: max(25, base - Int(transactionRoll(seed: seed + 29) * 12)),
            interior: max(25, base - Int(transactionRoll(seed: seed + 31) * 10)),
            mechanical: max(15, base - fault.requiredWork * 8)
        )
        return (condition, fault)
    }

    private func sourcingFaultDiscount(_ fault: MechanicalFaultSeverity) -> Double {
        switch fault {
        case .none: 1
        case .minor: 0.78
        case .major: 0.48
        case .immobile: 0.25
        }
    }

    func generateNetworkAuctionListings() {
        let targetCount = 144
        var listings = turn > 0 ? [] : networkAuctionListings
        listings.reserveCapacity(targetCount)
        var missing = availableListingCombinations.filter { combination in
            !listings.contains {
                $0.category == combination.category
                    && VehicleCatalog.entry(id: $0.modelID)?.origin == combination.origin
            }
        }
        while listings.count < targetCount {
            let index = listings.count + turn * 7
            let missingCombination = missing.first
            let category = missingCombination?.category
                ?? VehicleCategory.allCases[(index * 5 + turn) % VehicleCategory.allCases.count]
            let model = vehicleModel(
                for: category,
                origin: missingCombination?.origin,
                seed: index * 73 + turn * 149
            )
            let profile = usedVehicleProfile(
                for: model,
                seed: index * 181 + turn * 127 + 47,
                maximumAge: 16
            )
            let kind: NetworkAuctionListingKind = index.isMultiple(of: 4) ? .opportunity : .flowStock
            var vehicleState = sourcingVehicleState(
                quality: profile.quality,
                seed: index * 211 + turn * 157,
                faultRate: kind == .flowStock ? 0.08 : 0.36
            )
            if kind == .flowStock {
                vehicleState = (condition: vehicleState.condition.restoredForRetail, fault: .none)
            }
            let premiumShipping = model.origin == .imported || category == .pickup
            let fee = 9
            let shippingCost = premiumShipping ? 6 : 4
            let listingPricingShippingAllowance = premiumShipping ? 18 : 12
            let cleanRetail = DistrictKind.allCases.map {
                vehicleRetailValue(
                    modelID: model.id,
                    category: category,
                    modelYear: profile.modelYear,
                    mileage: profile.mileage,
                    quality: vehicleState.condition.restoredForRetail.quality,
                    in: $0
                )
            }.min() ?? standardRetailPrice(of: category)
            // 流通補充枠は検査済みで、最安地域の想定小売に対して2〜10%の粗利を残す。
            // 機会枠は従来どおり状態リスクと上振れ余地を併せ持つ。
            let reserveMargin = kind == .flowStock
                ? 0.02 + transactionRoll(seed: index * 239 + turn * 173) * 0.08
                : 0.12 + transactionRoll(seed: index * 239 + turn * 173 + categoryIndex(category) * 29) * 0.13
            let marketMargin = kind == .flowStock
                ? reserveMargin
                : transactionRoll(seed: index * 241 + turn * 179 + categoryIndex(category) * 31) * 0.12
            let pricingShippingCost = kind == .flowStock
                ? shippingCost
                : listingPricingShippingAllowance
            let pricingRepairCost = kind == .flowStock
                ? estimatedSourcingRepairCost(
                    category: category,
                    fault: vehicleState.fault,
                    condition: vehicleState.condition,
                    storeID: nil
                )
                : 0
            let reserveTarget = cleanRetail
                - Int((Double(cleanRetail) * reserveMargin).rounded())
                - pricingRepairCost
                - fee
                - pricingShippingCost
            let marketTarget = cleanRetail
                - Int((Double(cleanRetail) * marketMargin).rounded())
                - pricingRepairCost
                - fee
                - pricingShippingCost
            let reserve = max(10, reserveTarget)
            let market = max(reserve, marketTarget)
            listings.append(NetworkAuctionListing(
                id: UUID(),
                modelID: model.id,
                category: category,
                modelYear: profile.modelYear,
                mileage: profile.mileage,
                quality: vehicleState.condition.quality,
                condition: vehicleState.condition,
                fault: vehicleState.fault,
                reservePrice: reserve,
                marketPrice: market,
                seller: kind == .flowStock ? "全国流通センター・検査済" : "全国整備工場・現状車",
                fee: fee,
                shippingCost: shippingCost,
                shippingWeeks: 1,
                kind: kind,
                createdTurn: turn
            ))
            missing.removeAll { $0.category == category && $0.origin == model.origin }
        }
        networkAuctionListings = listings
    }
}
