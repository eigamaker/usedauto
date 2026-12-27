import Foundation

/// 遊びのバランスを決める数値。ここを変えると、見込みと毎週の処理の両方に効く。
/// 金額は万円、「週」「月」は名前に入れる。名前に Rate、Bonus、Lift、Effect、Chance とあるものは割合（0.10 = 10%）、Percent は百分率。
/// 式の形を決めるだけの数、乱数の種、景気や競合だけの数、凍結した機能の数は、元の場所に残している。
/// 設備の説明文（`StoreFacility.summary`）や一部のコメントには、数値が直接書かれている。変えたら文章も直す。
enum GameTuning {
    enum Visits {
        /// 比較だけで終える客の重み。競合がいない地区でも全員が来店するわけではない。
        static let deferredVisitWeight = 0.35
        /// 見込みで使う、商圏の計算上の来客のうち実際に来店する割合。希望の車がない客や口コミを見てやめる客がいる。
        /// バランス検証の1年目の記録では、在庫10台前後の店で0.41〜0.67（地区ごとの平均）だった。
        static let visitRealization = 0.5

        /// 品ぞろえの集客。基準の台数までは等倍で、増やすほど伸びは小さくなる。
        static let assortmentMaximumLift = 0.60
        static let assortmentBaseStock = 10
        static let assortmentStockScale: Double = 30
        /// 離れた地区の客に見てもらえる度合い。この台数を超えると広がり、さらに wideAreaStockSpan 台で頭打ち。
        static let wideAreaMaximumReach = 0.22
        static let wideAreaStartStock = 30
        static let wideAreaStockSpan: Double = 30
        /// 店の価格水準が1上がったときに、選ばれる度合いが下がる幅。
        static let priceSensitivity = 1.35

        /// 広告なしの集客係数と、広告で増える上限。月にこの金額（万円）で上限に届く。
        static let attractionWithoutAdvertising = 0.80
        static let advertisingMaximumLift = 0.80
        static let monthlyAdvertisingForMaximumLift: Double = 500
        static let liftPerFacility = 0.06
        static let facilityMaximumLift = 0.24
        /// 固定客1組の紹介で増える分。
        static let liftPerLoyalCustomer = 0.004
        static let loyalCustomerMaximumLift = 0.20
        /// 在庫セール中の集客の倍率。
        static let saleCampaignMultiplier = (ten: 1.60, fifteen: 2.00, twenty: 2.40)

        /// 専門の車を探す客から見た、合う在庫1台ごとの上乗せと上限。
        static let nicheLiftPerMatchingCar = 0.16
        static let nicheMaximumStockLift = 0.60
        /// 専門の車を探す客から見た、合う在庫がない店の倍率。
        static let nicheWithoutStockMultiplier = (fittingPolicy: 0.32, otherPolicy: 0.05)
        /// 普通の車を探す客から見た倍率。
        static let standardWithoutStockMultiplier = 0.65
        static let standardWithStockMultiplier = 1.18
        static let standardLiftPerMatchingCar = 0.03
        static let standardMaximumStockLift = 0.15
        /// 店が狙う用途と、客の用途が合うときと合わないときの倍率。
        static let purposeMultiplier = (matching: 1.18, other: 0.92)
        /// 方針を変えた直後の2週間の倍率。
        static let repositioningMultiplier = (firstWeek: 0.60, secondWeek: 0.80)
        static let regionalLeaderMultiplier = 1.10

        static let buyerPriorityCategoryMultiplier = (matching: 1.20, other: 0.90)
        static let priorityOriginMultiplier = (matching: 1.20, other: 0.90)
        static let buyerFacilityMultiplier = (kidsSpace: 1.18, corporateDesk: 1.22, importLounge: 1.18)
        static let sellerPriorityCategoryMultiplier = (matching: 1.75, other: 0.35)
        static let sellerFacilityMultiplier = (serviceWorkshop: 1.24, corporateDesk: 1.42, importLounge: 1.18)
    }

    enum Closing {
        /// 商談の進め方ごとの値引きと、成約率の土台。店員は holdPrice を使う。
        static let strategyDiscountRate: (holdPrice: Double, smallDiscount: Double, closeDeal: Double) = (0, 0.03, 0.07)
        static let strategyBaseChance = (holdPrice: 0.30, smallDiscount: 0.43, closeDeal: 0.55)
        static let minimumChance = 0.03
        static let maximumChance = 0.93

        /// 希望の条件に合う車を勧めたときの上乗せ。
        static let preferenceMatchBonus = (category: 0.16, categoryOrigin: 0.25, maker: 0.24, exactModel: 0.30, budgetFirst: 0.12)
        static let nicheMatchBonus = 0.12
        /// 評判がこの値のとき、成約率への影響は0になる。
        static let neutralReputation = 0.65
        static let reputationEffect = 0.12
        static let demandEffect = 0.08
        static let qualityEffect = 0.42
        static let priceEffect = 1.10

        static let facilityBonus = (kidsSpace: 0.08, corporateDesk: 0.07, importLounge: 0.07)
        static let saleCampaignBonus = (ten: 0.08, fifteen: 0.12, twenty: 0.16)
        /// 認定Lv.0〜3で、専門の車の成約率に加わる分。
        static let classicCertificationBonus: [Double] = [0, 0.07, 0.11, 0.15]
        static let sportsCertificationBonus: [Double] = [0, 0.05, 0.08, 0.12]
        static let otherCertificationBonus: [Double] = [0, 0.04, 0.07, 0.10]
        /// 改造した車の用途が、客の用途と合うときと合わないとき。
        static let customizedPurposeEffect = (matching: 0.14, other: -0.18)
        /// なじみの店で買い替える客の上乗せ。
        static let returningCustomerBonus = 0.10

        /// 仕入れてからの週数による上乗せと、長く残った車の下がり方。
        static let freshStockWeeks = 2
        static let freshStockBonus = 0.08
        static let recentStockWeeks = 4
        static let recentStockBonus = 0.04
        static let agedStockWeeks = 12
        static let agedStockPenaltyPerWeek = 0.005
        static let agedStockMaximumPenalty = 0.12

        /// 店員の能力がもっとも低いときと高いときの増減。
        static let salespersonEffect = (low: -0.12, high: 0.06)
        static let alternativeProposalEffect = (low: -0.06, high: 0.09)

        // 見込みだけで使う成約率。
        /// 4週間の見通しの、商談1件あたりの成約率。
        static let forecastBaseChance = 0.64
        static let forecastMinimumChance = 0.30
        static let forecastMaximumChance = 0.90
        static let forecastReputationEffect = 0.10
        static let forecastLowMargin = 0.08
        static let forecastHighMargin = 0.10
        /// 在庫と客の希望が合う割合。商談が少ないうちは、この値に寄せる。
        static let forecastNeutralFit = 0.40
        /// 出店と大型化の試算の、来店1人あたりの成約率。実績が短いうちは、この週数分だけ混ぜる。
        static let forecastVisitChance = 0.18
        static let forecastVisitChanceBlendWeeks: Double = 4
        static let forecastVisitMinimumChance = 0.08
        static let forecastVisitMaximumChance = 0.60
        /// 買い替えに来た固定客1組あたり。希望の車が店頭にない場合も含めた目安。
        static let forecastReturningCustomerChance = 0.40
        /// 専門の車を求める来店客1組あたり。希望の車種や仕上げの在庫がない場合も含めた目安。
        static let forecastSpecialtyChance = 0.30
    }

    enum Pricing {
        /// 車名の決まっていない車の売値は、仕入れの標準額の何倍か。
        static let retailMultiplierWithoutModel = 1.38
        /// 卸値は、売値のこの割合を超えない。
        static let wholesaleMaximumPercentOfRetail = 80
        /// 長く残った車の値下がり。この週数を過ぎると、1週ごとに下がる。
        static let agingStartWeeks = 4
        static let agingLossPerWeek = 0.004
        static let agingMinimumFactor = 0.82

        /// 仕上げた車の売値の倍率。用途に合わせた改造は、客の用途が合うときだけ purposeValueFactor で上乗せする。
        static let servicedPriceFactor = 1.02
        static let repairedPriceFactor = 1.04
        static let refurbishedPriceFactor = (classic: 1.32, other: 1.08)
        static let camperPurposeValueFactor = (matching: 1.30, other: 0.85)
        static let workPurposeValueFactor = (matching: 1.22, other: 0.90)
        static let outdoorPurposeValueFactor = (matching: 1.15, other: 0.95)
        static let sportPurposeValueFactor = (matching: 1.0, other: 0.70)
        static let welfarePurposeValueFactor = (matching: 1.0, other: 0.78)
        static let mobileBusinessPurposeValueFactor = (matching: 1.0, other: 0.72)
        /// 整備や修理にかけた費用のうち、売値に戻る割合。用途に合わせた改造は全額戻る。
        static let servicedCostRecoveryRate = 0.30
        static let repairedCostRecoveryRate = 0.50
        static let refurbishedCostRecoveryRate = 0.65

        /// 専門の車の売値の上限は、参考小売価格の何倍か。仕上げの等級の倍率も掛ける。
        static let sportPriceCeiling = (street: 1.45, drift: 1.75, circuit: 2.00)
        static let welfarePriceCeiling = (liftSeat: 1.30, wheelchair: 1.60)
        static let mobileBusinessPriceCeiling = (mobileSales: 1.45, kitchenCar: 1.90)
        static let productPriceCeiling = (
            standard: 1.10, repaired: 1.30, refurbished: 1.75, camper: 2.00, workCargo: 1.55, outdoor: 1.60,
            collector: 2.20, sportTuned: 2.00, welfare: 1.60, mobileSales: 1.45, kitchenCar: 1.90
        )
        static let gradePriceCeilingMultiplier = (low: 1.0, middle: 1.4, high: 2.0)
        /// 改造した車の粗利の上乗せ。改造前の粗利に対する割合と、改造費に対する割合の大きいほうを使う。
        static let gradeGrossGrowthRate = (low: 0.10, middle: 0.20, high: 0.35)
        static let gradeInvestmentMarginRate = (low: 0.02, middle: 0.06, high: 0.12)

        /// 車の種類ごとの、仕入れの標準額に対する粗利の割合と、必要な資金の倍率。
        static let segmentMarginRate = (
            standard: 0.10, repaired: 0.18, refurbished: 0.25, camper: 0.30, workCargo: 0.22, outdoor: 0.22,
            collector: 0.35, sportTuned: 0.34, welfare: 0.27, mobileSales: 0.28, kitchenCar: 0.34
        )
        static let segmentCapitalMultiplier = (
            standard: 8.0, repaired: 1.2, workCargo: 1.6, outdoor: 1.5, refurbished: 2.4, camper: 3.8,
            collector: 4.2, sportTuned: 3.0, welfare: 2.2, mobileSales: 2.4, kitchenCar: 2.8
        )

        /// 下取り車の査定で残す粗利の割合。下限と、乱数で足す幅。
        static let tradeInMarginRate = (minimum: 0.08, spread: 0.12)
        /// 持ち込みの売主の希望額。卸値に対する倍率と、店に残る粗利の割合の、下限と乱数で足す幅。
        static let sellerAskingRate = (minimum: 0.80, spread: 0.24)
        static let sellerAskingMaximumRate = 1.24
        static let sellerMarginRate = (minimum: 0.08, spread: 0.16)
        static let confidentSellerMarginRate = (minimum: -0.04, spread: 0.10)
        static let confidentSellerChance = 0.15

        // 見込みだけで使う目安。
        /// 店に在庫も入庫予定もないときの、仕入れの標準額に対する売値の倍率。粗利は売値の5分の1とみる。
        static let forecastRetailMultiplierWithoutStock = 1.35
        static let forecastGrossDivisorWithoutStock = 5
        static let forecastMinimumGross = 10
        /// 入庫待ちの車の、仕入れ値に対する売値の倍率と、最低の粗利。
        static let forecastIncomingRetailMultiplier = 1.30
        static let forecastIncomingMinimumGross = 8
        /// 改装した車1台の粗利は、普通の車の何倍か。
        static let forecastCustomizedGrossMultiplier = 1.14
        /// 実績も在庫もないときの1台の粗利は、平均の仕入れ値の4分の1とみる。
        static let forecastGrossDivisorOfStockCost = 4
        /// 出店画面の「月に何台売れば黒字か」の計算。店と土地のほかにかかる月の費用と、1台の粗利。
        static let breakEvenOtherMonthlyCost = 80
        static let breakEvenGrossPerCar = 32.0
        /// 土地を買ったときの月の負担は、土地代の360分の1とみる。
        static let breakEvenLandPriceDivisor = 360
        static let breakEvenMinimumLandMonthlyCost = 12
    }

    enum Payroll {
        /// 給料の型ごとの、相場に対する月給の割合と、粗利に対する歩合の百分率。
        static let planSalaryRate = (fixed: 1.0, balanced: 0.92, performance: 0.84)
        static let planCommissionPercent = (fixed: 2, balanced: 4, performance: 8)
        /// 店長の月の手当。統率が開始点を超えた分を割って足す。
        static let managerBaseAllowance = 5
        static let managerAllowanceStartSkill = 40
        static let managerAllowanceSkillDivisor = 4

        /// 能力から決まる月給の相場。いちばん高い能力、2番目、4つの平均を混ぜる。
        static let marketSalaryWeight = (best: 0.65, second: 0.20, average: 0.15)
        static let marketSalaryBase: Double = 10
        static let marketSalaryPerSkill = 0.95
        /// 1つの能力だけが飛び抜けた人の上乗せ。2番目との差がこの値を超えた分にかかる。
        static let specialistStartGap = 15
        static let specialistPremiumPerSkill = 0.35
        static let marketSalaryMinimum = 24
        static let marketSalaryMaximum = 130

        /// 求人の給料が景気と物価で動く範囲。
        static let hiringWageMinimumMultiplier = 0.85
        static let hiringWageMaximumMultiplier = 1.25
        static let annualRaiseMaximumRate = 0.08
        static let annualRaiseMaximumPercent = 8
        static let trainingCost = 30
        static let salaryIncreaseAfterTraining = 1
        static let manualRaiseAmount = 2
        static let manualRaiseSalaryLimit = 130
        static let salaryIncreaseAfterGrowth = 1
    }

    enum StoreCosts {
        static let buildCost = (small: 2400, standard: 5200, roadside: 9800, premium: 7200, service: 7600)
        static let monthlyFixedCost = (small: 105, standard: 220, roadside: 410, premium: 330, service: 340)
        static let constructionMonths = (small: 1, standardAndPremium: 2, roadsideAndService: 3)
        static let demolitionCost = (home: 40, villa: 60, commercialBuilding: 90, warehouseAndRoadside: 120, factory: 160)
        static let facilityInstallationCost = (
            kidsSpace: 480, corporateDesk: 650, importLounge: 900, serviceWorkshop: 950, customWorkshop: 1_400
        )
        static let facilityMonthlyCost = (
            kidsSpace: 18, corporateDesk: 24, importLounge: 36, serviceWorkshop: 34, customWorkshop: 48
        )
        /// 改装費は、新しい店と今の店の建設費の差に対する百分率。最低額がある。
        static let renovationPercentOfBuildCostGap = 65
        static let renovationMinimumCost = 600
        /// 在庫セールの宣伝費。最低額と、展示できる台数1台ごとの額の、大きいほう。
        static let saleCampaignMinimumCost = (ten: 120, fifteen: 180, twenty: 260)
        static let saleCampaignCostPerSlot = (ten: 8, fifteen: 12, twenty: 16)
        /// 建物と設備は20年（240か月 = 960週）で償却する。見込みは月ごと、毎週の処理は週ごとに割る。
        static let depreciationMonths = 240
        static let depreciationWeeks = 960
        /// 店を閉めたとき、建物と設備の費用と、在庫の仕入れ値のうち、何割が戻るか。
        static let closingBuildingRecoveryTenths = 3
        static let closingInventoryRecoveryTenths = 8
    }
}
