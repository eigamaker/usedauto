import Foundation

/// 遊びのバランスを決める数値。ここを変えると、見込みと毎週の処理の両方に効く。
/// 金額は万円、「週」「月」は名前に入れる。名前に Rate、Bonus、Lift、Effect、Chance とあるものは割合（0.10 = 10%）、Percent は百分率。
/// 式の形を決めるだけの数、乱数の種、景気や競合だけの数、凍結した機能の数は、元の場所に残している。
/// 設備の説明文（`StoreFacility.summary`）や一部のコメントには、数値が直接書かれている。変えたら文章も直す。
enum GameTuning {
    enum Visits {
        /// 比較だけで終える客の重み。競合がいない地区でも全員が来店するわけではない。
        static let deferredVisitWeight = 0.35
        /// 投資の試算と区画の比較で使う、商圏の計算上の来客のうち実際に来店する割合。
        /// バランス検証の1年目の記録では、在庫10台前後の店で0.41〜0.67（地区ごとの平均）だった。
        /// 4週間の見通しは、客の希望と品ぞろえから来店を計算するので使わない（`expectedWeeklyBuyerArrivals`）。
        static let visitRealization = 0.5

        /// 品ぞろえの集客。基準の台数までは等倍で、増やすほど伸びは小さくなる。
        static let assortmentMaximumLift = 0.60
        static let assortmentBaseStock = 10
        static let assortmentStockScale: Double = 12
        /// 離れた地区の客に見てもらえる度合い。この台数を超えると広がり、さらに wideAreaStockSpan 台で頭打ち。
        static let wideAreaMaximumReach = 0.22
        static let wideAreaStartStock = 15
        static let wideAreaStockSpan: Double = 30
        /// 店の価格水準が1上がったときに、選ばれる度合いが下がる幅。
        static let priceSensitivity = 1.35

        /// 広告の範囲。店からの距離は地図のマス（街は100×100マス、1区画は4マス）で数える。
        /// 月にこの金額（万円）で範囲がいちばん広くなる。金額を増やすほど、範囲の伸びは小さくなる。
        static let advertisingMaximumRange: Double = 70
        static let monthlyAdvertisingForMaximumRange: Double = 500
        static let advertisingRangeExponent = 0.7
        /// 広告が地区の全員にいちばん濃く届いた時に、店が選ばれやすくなる上乗せ。
        static let advertisingMaximumLift = 0.80
        /// 店のない地区で、広告がいちばん濃く届いた人に候補として見てもらえる度合い。
        static let advertisingOutsideReach = 0.25
        /// 広告の届かない人が、通りがかりに店を見つける度合い。視認性が街でいちばん高い区画の値。
        static let visibilityOutsideReach = 0.04
        static let visibilityRange = 0.78...1.12
        /// 在庫、広告、視認性を合わせた、店のない地区への届き方の上限。
        static let maximumOutsideReach = 0.45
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
        static let standardWithStockMultiplier = 1.10
        static let standardLiftPerMatchingCar = 0.045
        static let standardMaximumStockLift = 0.28
        /// 店が狙う用途と、客の用途が合うときと合わないときの倍率。
        static let purposeMultiplier = (matching: 1.18, other: 0.92)
        /// 方針を変えた直後の2週間の倍率。
        static let repositioningMultiplier = (firstWeek: 0.60, secondWeek: 0.80)
        static let regionalLeaderMultiplier = 1.10

        /// 専門の車を探す客から見た、看板の車種と、そのほかの倍率。
        static let buyerPriorityCategoryMultiplier = (matching: 1.20, other: 0.90)
        /// 普通の車を探す客から見た看板の効き目。看板の車をこの台数、店頭のこの割合までそろえると、上乗せが満ちる。
        /// 車種を1つに絞った看板は、2つの看板より客が少ない分、目立つ。
        static let signboardFullStock = 10
        static let signboardFullShare = 0.60
        static let signboardMaximumLift = (oneCategory: 2.10, moreCategories: 0.90)
        static let signboardOtherMultiplier = 0.85
        /// 看板を絞った店の広告が、看板の車を探す客とそのほかの客に効く強さ。総合の店は1倍ずつ。
        static let signboardAdvertisingEffect = (matching: 2.0, other: 0.6)
        static let priorityOriginMultiplier = (matching: 1.20, other: 0.90)
        static let buyerFacilityMultiplier = (kidsSpace: 1.18, corporateDesk: 1.22, importLounge: 1.18)
        static let sellerPriorityCategoryMultiplier = (matching: 1.75, other: 0.35)
        static let sellerFacilityMultiplier = (serviceWorkshop: 1.24, corporateDesk: 1.42, importLounge: 1.18)
    }

    enum Economy {
        /// 景気の指標が平年を下回るとき、中古車の需要の落ち込みに掛ける倍率。
        static let downturnAmplification = 1.4
        /// 新聞に載る前触れのうち、本当にならないもの。約何週に1つ混ぜるか。
        static let falseSignalInterval = 56
    }

    /// 土地の売り買いと、持っている間の税。
    enum Land {
        /// 土地の値段に対する、固定資産税と都市計画税の年の割合。
        static let annualTaxRate = 0.014
        /// 買い手の投資会社が払う額。基準の金利が1ポイント上がるごと、融資が締まるごとに下がる。
        static let buyerBaseFactor = 1.03
        static let buyerDropPerRatePoint = 0.04
        static let buyerCreditEffect = 0.30
        static let buyerFactorRange = 0.75...1.05
        static let brokerageRate = 0.03
        static let gainTaxRate = 0.20
        /// 買うときの登記と仲介の費用。売りに出ていない土地は、地主が上乗せを求める。
        static let purchaseCostRate = 0.04
        static let unlistedPremiumRate = 0.10
    }

    /// 守りの打ち手の費用と効き目。
    enum Measures {
        /// 休業と移転の間も払う、給料と維持費の割合。
        static let idlePayrollRate = 0.60
        static let idleOverheadRate = 0.35
        static let idleWeeklyReputationLoss = 0.004
        /// 設備を手放したとき、設置費のうち戻る割合。
        static let facilityRecoveryRate = 0.30
        /// 業者へまとめて売る値段。出品の手取りの見込みに掛ける。
        static let bulkSaleFactor = 0.90
        /// 在庫のない車を、注文を受けてから仕入れて待ってくれる客の割合と、値引き。
        static let orderPatienceShare = 0.18
        static let orderPriceFactor = 0.95
        static let orderHandlingCost = 8
        static let orderFailureChance = 0.06
        /// 給料を下げた後、この週数は辞めやすい。1%下げるごとに、週の退職の確率が増える分。
        static let wageCutWeeks = 24
        static let wageCutWeeklyRiskPerPercent = 0.002
        /// 利息の支払いを待ってもらう週数と、次に相談できるまでの週数。
        static let deferralWeeks = 12
        static let deferralInterval = 96
        /// 移転先へついて来る固定客の割合。
        static let relocationCustomerRate = (sameDistrict: 0.80, otherDistrict: 0.40)
        static let relocationFacilityMovingRate = 0.20
        /// 競合に店を売るとき、建物と在庫の帳簿の額に掛ける割合と、固定客1組の値段。
        static let storeSaleBuildingFactor = 0.55
        static let storeSaleInventoryFactor = 0.90
        static let storeSaleValuePerCustomer = 3
    }

    enum Competition {
        /// 競合が出店先と閉店する店を選ぶ点数。同じ地区にほかの競合が1店あるごとに、この割合だけ点数が割り引かれる。
        static let crowdingPerRivalStore = 0.35
        /// 競合が1店を出す費用（土地代を除く）と、区画の採算を比べるときの月の固定費。
        /// プレイヤーの標準店の費用を変えても、競合の出店の判断が変わらないように分けている。
        static let storeOpeningCost = 5_200
        static let assumedMonthlyFixedCost = 220
    }

    enum Closing {
        /// 商談の進め方ごとの値引きと、成約率の土台。店員は、店で決めた上限までの中から選ぶ。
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
        static let salespersonEffect = (low: -0.07, high: 0.10)
        static let alternativeProposalEffect = (low: -0.06, high: 0.09)

        // 見込みだけで使う成約率。
        /// 4週間の見通しの、商談1件あたりの成約率。
        static let forecastBaseChance = 0.64
        static let forecastMinimumChance = 0.30
        static let forecastMaximumChance = 0.90
        static let forecastLowMargin = 0.08
        static let forecastHighMargin = 0.10
        /// 在庫と客の希望が合う割合。商談が少ないうちは、この値に寄せる。
        static let forecastNeutralFit = 0.40
        /// 4週間の見通しで、1台ごとの粗利の振れを幅に入れる倍率。正規分布で8割が入る幅。
        static let forecastGrossSpread = 1.28
        /// 販売の記録が少ないうちの、1台ごとの粗利の振れ（標準偏差）。売値に対する割合。
        /// 毎週の記録のテスト（3社、1年目の152台）では、会社ごとに0.16〜0.25、全体で0.20だった。
        static let forecastGrossSpreadShareOfPrice = 0.20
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
        /// 実績も在庫もないときの1台の粗利は、平均の仕入れ値の4分の1とみる。
        static let forecastGrossDivisorOfStockCost = 4
        /// 出店画面の「月に何台売れば黒字か」の計算。店と土地のほかにかかる月の費用と、1台の粗利。
        static let breakEvenOtherMonthlyCost = 80
        static let breakEvenGrossPerCar = 32.0
        /// 土地を買ったときの月の負担は、土地代の360分の1とみる。
        static let breakEvenLandPriceDivisor = 360
        static let breakEvenMinimumLandMonthlyCost = 12
    }

    /// 投資の試算で、自社の実績がまだ足りないときに使う目安。根拠は1回目の長期検証（2026-12-26の10シード、10年）。
    /// 市場と競合について、プレイヤーに見せる推定の確かさ。
    enum MarketInformation {
        /// 地区の需要、競合の台数、投資の試算の誤差。
        static let errorRate = 0.25
        /// 流行が始まる何週前から、新聞に兆しが載るか。
        static let trendSignalWeeks = 5
        static let trendStartUncertaintyWeeks = 2
    }

    enum InvestmentForecast {
        /// 実績に混ぜる目安の重み。何週分とみるか。
        static let guideBlendWeeks: Double = 4
        /// 計画した台数のうち、ふだん並んでいる割合。出店と大型化の33回で、実際の台数は計画の42〜78%、中央値が63%だった。
        static let stockFillRate = 0.63
        /// 在庫1台を1か月持つごとに、売れ残りの出品で失う額。社長が売買した年の中央値。
        static let consignmentLossPerStockedCar = 8.4
        /// 出品した車1台ごとの損。3回目の長期検証（2026-12-28）の、何も広げない型、大型化、固定客の年の中央値。
        static let consignmentLossPerConsignedCar = 53.0
        /// 社長が売るときの値引き。商談で選べる3つ（0%、3%、7%）の真ん中とみる。社員は、店で決めた上限とこの値の小さいほう。
        static let ownerDiscountRate = Closing.strategyDiscountRate.smallDiscount
        /// 店頭で1台売るごとのクレーム費。店で買い取った車は、隠れた問題の出やすさと補償の割合から平均4.8万円。
        /// 会場で落札した車には起きないので、買取が半分とみる。
        static let claimCostPerSale = 2.4
    }

    /// 企業価値のうち、もうける力の分。直近の週の営業利益の平均に、倍率を掛ける。
    enum CompanyValue {
        static let averagedWeeks = 12
        static let weeklyProfitMultiple = 18
    }

    enum Payroll {
        /// 給料の型ごとの、相場に対する月給の割合と、粗利に対する歩合の百分率。
        /// 1か月に売る粗利が約190万円を超える販売担当は月給重視型、下回る販売担当は成果型のほうが、店の費用が少ない。
        static let planSalaryRate = (fixed: 1.1, balanced: 0.92, performance: 0.74)
        static let planCommissionPercent = (fixed: 10, balanced: 12, performance: 14)
        /// 店長の月の手当。統率が開始点を超えた分を割って足す。
        /// 店長1人の月の費用が、一般の社員の給料を下げる前とほぼ同じになる額。
        static let managerBaseAllowance = 80
        static let managerAllowanceStartSkill = 40
        static let managerAllowanceSkillDivisor = 4

        /// 能力から決まる月給の相場。いちばん高い能力、2番目、3つの平均を混ぜる。
        static let marketSalaryWeight = (best: 0.65, second: 0.20, average: 0.15)
        static let marketSalaryBase: Double = 4
        static let marketSalaryPerSkill = 0.18
        /// 1つの能力だけが飛び抜けた人の上乗せ。2番目との差がこの値を超えた分にかかる。
        static let specialistStartGap = 15
        static let specialistPremiumPerSkill = 0.05
        static let marketSalaryMinimum = 10
        static let marketSalaryMaximum = 30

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
        /// 開始時の現金と借入。創業店を建てても、開店までの仕入れの資金が残る額なので、建設費を変えるときは合わせて見直す。
        static let startingCash = 7_700
        static let startingDebt = 3_000
        /// 現金がこの額より大きく不足する週が2週続くと倒産する。
        static let bankruptcyOverdraft = 2_000
        /// 改装費は建設費の差で決まるので、3種類の差を変えると大型化の費用も変わる。
        static let buildCost = (small: 3600, standard: 6400, roadside: 11000)
        static let monthlyFixedCost = (small: 105, standard: 125, roadside: 410)
        static let constructionMonths = (small: 1, standard: 2, roadside: 3)
        static let demolitionCost = (home: 40, villa: 60, commercialBuilding: 90, warehouseAndRoadside: 120, factory: 160)
        static let facilityInstallationCost = (
            kidsSpace: 480, corporateDesk: 650, importLounge: 900, serviceWorkshop: 950, customWorkshop: 1_400
        )
        static let facilityMonthlyCost = (
            kidsSpace: 18, corporateDesk: 24, importLounge: 36, serviceWorkshop: 82, customWorkshop: 48
        )
        /// 改装費は、新しい店と今の店の建設費の差に対する百分率。最低額がある。
        static let renovationPercentOfBuildCostGap = 45
        static let renovationMinimumCost = 600
        /// 在庫セールの宣伝費。最低額と、展示できる台数1台ごとの額の、大きいほう。
        static let saleCampaignMinimumCost = (ten: 120, fifteen: 180, twenty: 260)
        static let saleCampaignCostPerSlot = (ten: 8, fifteen: 12, twenty: 16)
        /// 建物と設備は20年（960週）で償却する。
        static let depreciationWeeks = 960
        /// 店を閉めたとき、建物と設備の費用と、在庫の仕入れ値のうち、何割が戻るか。
        static let closingBuildingRecoveryTenths = 3
        static let closingInventoryRecoveryTenths = 8
    }

    /// 希少旧車の相場。株価の上げ下げに同じ割合で連動する。
    enum ClassicMarket {
        static let sensitivityToStocks = (rising: 1.0, falling: 1.0)
        static let indexRange = 0.85...1.8
    }

    enum Specialty {
        /// 在庫を改造する費用。車の価格に対する割合と最低額。何の価格に掛けるかは元の式にある。
        static let refurbishmentCostRate = (classic: 0.52, other: 0.28)
        static let refurbishmentMinimumCost = 80
        static let camperCost = (rate: 0.90, minimum: 180)
        static let workCost = (rate: 0.22, minimum: 45)
        static let outdoorCost = (rate: 0.18, minimum: 35)
        static let streetTuningCost = (rate: 0.22, minimum: 70)
        static let driftTuningCost = (rate: 0.38, minimum: 120)
        static let circuitTuningCost = (rate: 0.55, minimum: 180)
        static let liftSeatCost = (rate: 0.22, minimum: 65)
        static let wheelchairCost = (rate: 0.40, minimum: 110)
        static let mobileSalesCost = (rate: 0.30, minimum: 90)
        static let kitchenCarCost = (rate: 0.60, minimum: 170)
        /// 改装を前提にした車の仕入れを勧める上限。改装した車、改装中の車、改装を予定している車、希少旧車を合わせて数える。
        static let projectStockLimit = 4
        /// 仕事ごとの工数。在庫の改造と、客の持ち込みの両方で使う。
        static let projectWork = (
            basicService: 5, refurbishment: 20, camper: 30, workCargo: 18, outdoor: 16,
            streetTuning: 18, driftTuning: 24, circuitTuning: 30, liftSeat: 18, wheelchair: 22,
            mobileSales: 22, kitchenCar: 30
        )
        static let repairWork = (minor: 8, major: 16, immobile: 24)
        static let gradeCostMultiplier = (low: 1.0, middle: 1.6, high: 2.6)
        static let gradeWorkMultiplier = (low: 1.0, middle: 1.5, high: 2.0)
        /// 1件の仕事に、自社で投入できる週の工数の上限。
        static let weeklyWorkLimitPerProject = 20
        static let outsourcedWorkPerWeek = 20.0

        /// 外注の費用の倍率。
        static let outsourceCostMultiplier = (standard: 1.60, specialist: 1.75)
        /// 自社で作業するときの値引き（%）。整備担当の能力がもっとも低いときと高いとき、作業場の分、費用の下限。
        static let technicianDiscountPercent: (low: Double, high: Double) = (5, 40)
        static let workshopDiscountPercent = 30
        static let inHouseMinimumCostPercent = 30
        /// 社員が改造を始める条件。仕上げた車の売値が、総額の何倍以上か。
        static let automaticProjectMinimumSaleMultiplier = 1.05

        /// 客の持ち込みの材料費。参考小売価格に対する割合。
        static let orderMaterialRate = (
            streetTuning: 0.22, driftTuning: 0.38, circuitTuning: 0.55, liftSeat: 0.22, wheelchair: 0.40,
            mobileSales: 0.30, kitchenCar: 0.60, camper: 0.62, workCargo: 0.22, outdoor: 0.18,
            classicRefurbishment: 0.32, refurbishment: 0.28, basicService: 0.06, repair: 0.18
        )
        static let orderRepairWork = 8
        static let orderClassicPriceLimit = 400
        /// 専門店の試算で、投資の回収を調べる月数。10年。
        static let paybackMonthLimit = 120
        static let orderMinimumMaterialCost = 20
        static let orderMinimumGross = 35
        /// 持ち込みの代金は材料費の何倍か。専門の準備度（0〜1）に応じて増える。
        static let orderPriceMultiplier = 1.22
        static let orderPriceMultiplierPerReadiness = 0.24
        /// 持ち込みの依頼が届き始める準備度と、専門の車の紹介が届き始める準備度。
        static let orderMinimumReadiness = 0.50
        static let referralMinimumReadiness = 0.50
        /// 1週間に届く持ち込みの件数。
        static let orderWeeklyMaximum = (collector: 4.0, sportTuned: 6.0, other: 3.0)
        static let orderWeeklyBase = 0.35
        static let orderMinimumDemandShare = 0.018
        static let orderDemandRate = 0.75
        /// 流行で増える、持ち込みの件数と代金の倍率の上限。
        static let orderTrendMaximum = 1.5

        /// 会社全体の技術のうち、それぞれの店で使える割合。
        static let companyExpertiseShare = 0.25
        static let expertisePerInHouseProject = 2.0
        static let expertisePerOutsourcedProject = 1.0
        /// 内製1件で、店から見た技術が伸びる量。会社の技術の分も含む。
        static let totalExpertisePerInHouseProject = expertisePerInHouseProject * (1 + companyExpertiseShare)
        /// 専門店の知名度の点数。直近12週の販売が1台ごとに効き、上限がある。
        static let recognitionPerExpertise = 0.35
        static let recognitionPerSale = 2.5
        static let recognitionMaximumFromSales = 25.0
        static let recognitionSalesWeeks = 12
        /// 認定Lv.1〜3に必要な知名度。
        static let recognitionForTier = (first: 40, second: 60, third: 80)
    }

    enum LoyalCustomers {
        /// 車検は2年（96週）ごと。
        static let inspectionInterval = 96
        /// 車検の合間は、半年ごとに点検や修理で来店する。
        static let checkupLeads = [72, 48, 24]
        /// 売った車に残っている車検の週数。
        static let remainingInspection = 24..<96
        /// 車検で戻った客が、車検を通さずに買い替える割合。この店で車検を重ねるほど増える。
        static let replacementRates = [0.10, 0.30, 0.45]

        /// 車検の時期に店へ戻る割合。土台に、自社で受けられる店、案内の方法、点検を受けた客、口コミの分を足す。
        static let baseReturnRate = 0.50
        static let inHouseReturnBonus = 0.12
        static let checkupReturnBonus = 0.08
        static let reviewMaximumReturnEffect = 0.10
        static let maximumReturnRate = 0.92
        static let carePlanMonthlyCost = (mail: 4, call: 12)
        static let carePlanReturnBonus = (mail: 0.10, call: 0.18)
        /// 半年ごとの点検や修理に来る割合。
        static let carePlanCheckupRate = (none: 0.25, mail: 0.45, call: 0.60)

        /// 車検1件の代金と費用。税金・保険・交換部品を含む総額。
        static let inspectionTicket = (
            kei: (price: 13, cost: 6), compact: (price: 15, cost: 7), sedan: (price: 18, cost: 8),
            minivan: (price: 20, cost: 9), suvAndPickup: (price: 21, cost: 9), sports: (price: 26, cost: 11)
        )
        /// 点検1件の代金と費用。オイルやタイヤの交換と修理をならした額。
        static let checkupTicket = (
            kei: (price: 9, cost: 4), compactAndSedan: (price: 10, cost: 4),
            minivanSuvAndPickup: (price: 12, cost: 5), sports: (price: 16, cost: 6)
        )
        /// 輸入車と旧車は、部品も工賃も4割高い。
        static let premiumTicketMultiplier = 1.4
        static let inspectionWork = 2
        /// 変えるときは、固定客の見込み（`afterServiceOutlook`）の「点検1件で1工数」も直す。
        static let checkupWork = 1
        /// 提携工場へ回した車検で店に残る紹介料。
        static let referralFee = 2
    }

    /// 最後の採点。資産45点、評判10点、固定客10点、専門店10点、販売25点で100点。
    enum Ending {
        /// 固定客は全店で200組いると満点。
        static let customersPerPoint = 20
        /// 効果が出ている専門店のうち、いちばん高い認定Lv.で決まる。
        static let specialtyPointsForTier = (first: 4, second: 7, third: 10)
    }

    /// 店長に値付けと広告を任せたときの動き方。
    enum Manager {
        /// 値付けも広告も、続けて動かさない週数。
        static let reviewIntervalWeeks = 4
        static let priceStepPercent = 2
        /// この週数を過ぎた車が、店頭のこの割合を占めたら売値を下げる。
        static let slowStockWeeks = 8
        static let slowStockShare = 0.30
        /// 1台だけの売れ残りでは、店の売値を動かさない。
        static let slowStockMinimum = 2
        /// 4週で、並んでいる台数のこの割合が売れたら売値を上げる。
        static let fastSalesShare = 0.60
        static let advertisingStep = 40
        /// 増える粗利が広告費のこの倍率を超えるときだけ増やす。
        static let advertisingWorthwhileRatio = 1.2
        /// 判断に要る、直近12週の販売台数。
        static let minimumSalesRecord = 3
    }

    /// 社員からの提案。
    enum Proposals {
        static let maximumPerStore = 2
        static let maximumOpen = 5
        /// 返事のない提案を引っ込めるまでの週数。
        static let openWeeks = 4
        /// 同じ店で、同じ種類の提案を続けない週数。
        static let sameKindIntervalWeeks = 12
        /// 採用してから、結果を見込みと比べるまでの週数。
        static let observationWeeks = 8
        static let keptResults = 60

        /// 見込みのかたより。正なら強気。担当と人柄を足した値に、能力で決まる倍率を掛ける。
        static let roleLean = (sales: 0.18, procurement: 0.08, service: -0.08, manager: -0.10)
        static let personalLean = 0.20
        /// 能力0の人の倍率。能力60で0.6倍、90で0.15倍になる。
        static let leanAtNoSkill = 1.5
        static let minimumLean = 0.1
        /// 能力がこの範囲で、読みの確かさが0から1へ上がる。確かな人ほど、店の実績と、景気の出来事の先行きをもとに見込む。
        static let insightSkill = (none: 30.0, full: 90.0)
        /// 確かさ0の人が、提案ごとに読み違える幅。効果と、8週後の需要。
        static let effectMisread = 0.25
        static let demandMisread = 0.08
        /// 確かさ0の人は、この4週の需要の動きが、この倍だけ続くとみる。
        static let naiveTrendMultiplier = 1.5
        /// 能力がこれ以上の人は市場を、次のこれ以上の人は採算と副作用も調べてくる。
        static let marketResearchSkill = 45
        static let profitResearchSkill = 65
        /// 店の実績を見込みの土台にできる、最低の週数。
        static let minimumRecordWeeks = 4
        static let recordAdjustment = 0.2...2.0
        /// 件数の見込みの幅。
        static let minimumSpread = 0.15
        static let maximumSpread = 0.40
        /// かたよりは、提案で変わる分に掛ける。変わる分が小さくても、全体のこの割合までは読み違える。
        static let effectLeanMultiplier = 2.0
        static let minimumEffectLean = 0.10
        static let moneySpread = 0.30

        static let agedStockWeeks = 12
        /// 採用した在庫の提案でそろえる車に、最低でも残す粗利。売値に対する百分率。
        static let orderMarginPercent = 15
        static let maximumClearance = 5
        /// 人手が足りないと言い出す、今週の来店の下限。
        static let hireMinimumArrivals = 4
        static let stockIncrease = 4
        static let advertisingIncrease = 100
        static let advertisingDecrease = 60
    }

    enum StaffBuying {
        /// 仕入れに使わず手元に残す額。全店の月の支出の、何週分か。
        static let operatingReserveWeeks = 12
        /// 店長のいない店で、仕入れ担当が業者オークションへ出す売れ残り。この週数を過ぎた車を、4週ごとにこの台数まで。
        /// 出品は1台ごとに損が出るので、店頭で売れる見込みがほとんどなくなった車だけにする。
        static let agedStockWeeks = 36
        static let agedStockClearanceLimit = 1

        /// 店頭買取の標準の方針。1週間の予算と、1台の最低の粗利。
        static let storePurchaseWeeklyBudget = 1_000
        static let storePurchaseMinimumGross = 30
        /// 社員に任せたときに出す、標準の仕入れ指示。予算と、1台の最低の粗利。
        static let instructionBudget = 1_000
        static let instructionMinimumGross = 30

        /// 店頭買取で残す粗利。売値に対する百分率で、同じ車種区分の在庫がない店とある店。
        static let storePurchaseMarginPercent = (withoutSimilarStock: 20, withSimilarStock: 24)
        /// 希望額のこの百分率より低い提示はしない。
        static let minimumOfferPercent = 80
        /// 同じ車がこの週数以上売れ残っている店は、買い取らない。
        static let similarStockAgedWeeks = 8

        /// 売主が応じる割合。店長や社長の交渉でも使う。
        static let sellerAcceptBaseChance = 0.80
        static let sellerAcceptMaximumChance = 0.92
        static let sellerAcceptLossPerRetry = 0.10
        static let sellerAcceptLossPerDiscount = 4.1
        static let sellerAcceptLossPerRivalGap = 1.65
        static let sellerAcceptRivalFactor = (minimum: 0.40, maximum: 1.04)

        /// 仕入担当の能力がもっとも低いときと高いときの値。
        static let negotiationEffect = (low: -0.12, high: 0.06)
        static let discoveryRate = (low: 0.22, high: 0.82)
        /// 売値の読みの不確かさとして、買値から差し引く割合。
        static let priceReserveRate = (low: 0.07, high: 0.01)
        /// 競合の入札の読みのうち、下から何割の位置まで追うか。
        static let bidPercentile = (low: 0.45, high: 0.80)
        static let stockJudgement = (low: 0.30, high: 0.95)
        /// 落札の見込みがこの割合より低い車には入札しない。
        static let minimumBidSuccessChance = 0.15

        /// 同じ車種区分をそろえる台数。見込み客の人数に応じて増やす。
        static let baseStockPerCategory = 2
        static let maximumExtraStockPerCategory = 2
        /// 看板を絞った店で、看板の車をそろえる台数と、展示できる台数に対する上限の割合。
        static let signboardStock = 14
        static let signboardCapacityShare = 0.70
        /// 看板を絞った店が、そのほかの車をそろえる台数と、優先度に掛ける割合。
        static let otherStockPerCategory = 1
        static let otherStockWeight = 0.5
        /// この金額より高い車は、資金を寝かせる分だけ優先度を下げる。
        static let affordableUnitCost = 280.0
    }

    /// 創業店の契約から開店まで。
    enum Opening {
        /// 契約から開店までの週数。店の広さに関係なく同じ。
        static let preparationWeeks = 8
        /// 開店までにそろえる台数の目安。6台より少ないと、週報の「在庫不足」に当たる。
        static let stockTarget = 6
        /// 秘書が勧める車種の数と、週ごとに勧める出品の数。
        static let focusCategories = 2
        static let auctionPicks = 3
        /// 近くの競合が置いている車種を、勧める順番でどれだけ下げるか。
        static let rivalStockDiscount = 0.7
        /// 開店後の費用として、手元に残すよう勧める月数。
        static let reserveMonths = 3
        /// 入札した車が開店に間に合う、残り週数の下限。落札に1週、入庫に1週かかる。
        static let lastBidWeeks = 2
    }

    /// 場面が来た時だけ出すガイドの条件。
    enum Guide {
        /// この週数を過ぎた在庫を、売れ残りとして案内する。
        static let agedStockWeeks = 8
        /// 週の終わりに社長の工数がこれ以上残ると「余った週」、これ以下だと「足りない週」。
        static let idleOwnerEffort = 8
        static let busyOwnerEffort = 1
        static let ownerWeeksInARow = 2
        /// 成長戦略を案内するまでに、続けて黒字にする月数。
        static let profitableMonths = 3
    }
}
