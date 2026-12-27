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
}
