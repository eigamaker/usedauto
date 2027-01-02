import SwiftUI

/// Keep the same silhouette in the catalog, on the lot and at the negotiating table.
struct CarIllustration: View {
    let modelID: String
    let category: VehicleCategory
    var vehicleID: UUID? = nil
    var finish = VehicleFinish()
    var comparing: VehicleProductState? = nil

    var body: some View {
        let design = VehicleDesign.resolve(modelID, category: category)
        Canvas { context, size in
            context.withCGContext {
                VehicleArtwork($0, design: design, finish: finish, vehicleID: vehicleID).draw(in: size, comparing: comparing)
            }
        }
        .accessibilityHidden(true)
    }
}

struct LotScene: View {
    let modelID: String
    let category: VehicleCategory
    var vehicleID: UUID? = nil
    var guest: Int? = nil
    var finish = VehicleFinish()
    var comparing: VehicleProductState? = nil

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack(alignment: .bottomLeading) {
                Image("ShowroomLot").resizable().scaledToFill()
                    .frame(width: w, height: h).clipped()
                if let guest {
                    GuestPortrait(index: guest)
                        .frame(width: min(w * 0.35, h * 0.86))
                        .offset(x: 0, y: 1)
                }
                CarIllustration(modelID: modelID, category: category, vehicleID: vehicleID, finish: finish, comparing: comparing)
                    .frame(width: w * (guest == nil ? 0.94 : 0.64), height: h * 0.76, alignment: .bottom)
                    .position(x: w * (guest == nil ? 0.5 : 0.658), y: h * (guest == nil ? 0.52 : 0.56))
            }
        }
        .clipped()
    }
}

struct ShowroomCard: View {
    let batch: InventoryBatch
    let price: Int?
    let badge: String
    let tint: Color

    var body: some View {
        VStack(spacing: 0) {
            LotScene(modelID: batch.modelID, category: batch.category, vehicleID: batch.id, finish: VehicleFinish(batch))
                .frame(height: 114)
                .clipped()
                .allowsHitTesting(false)
                .overlay(alignment: .topLeading) {
                    Text(badge).font(.caption2.weight(.heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(tint, in: Capsule()).padding(6)
                }
            VStack(alignment: .leading, spacing: 5) {
                Text(batch.vehicleName).font(.subheadline.weight(.heavy))
                    .lineLimit(1).minimumScaleFactor(0.65)
                SpecGrid([SpecCell("年式", "\(String(batch.modelYear))年"),
                          SpecCell("走行距離", "\(batch.mileage.formatted())km")], columns: 2)
                HStack(spacing: 5) {
                    if let price {
                        Image(systemName: "yensign.circle.fill").foregroundStyle(GameTheme.goldDark)
                        Text(price.currency).font(.headline.weight(.heavy))
                    } else {
                        Text("車両詳細").font(.subheadline.bold())
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right.circle.fill").foregroundStyle(GameTheme.teal)
                }
                .lineLimit(1).minimumScaleFactor(0.72)
            }
            .foregroundStyle(GameTheme.ink)
            .padding(10)
        }
        .background(GameTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(GameTheme.navy.opacity(0.22), lineWidth: 1))
        .shadow(color: GameTheme.navy.opacity(0.14), radius: 3, y: 2)
        .padding(.bottom, 3)
        // 絵は枠より大きいので、押せる範囲を見た目のカードに合わせる。
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct GuestPortrait: View {
    let index: Int

    var body: some View {
        Image("Guest\(index)").resizable().scaledToFit()
            .shadow(color: GameTheme.ink.opacity(0.2), radius: 2, y: 2)
            .accessibilityHidden(true)
    }
}

extension BuyerLead {
    var portraitIndex: Int {
        let choices: [Int] = switch purpose {
        case .general: [0, 1, 2, 3, 7, 13, 15]
        case .family: [6, 3, 7, 0, 13, 1]
        case .outdoor, .camper: [4, 5, 12]
        case .work: [8, 6, 4]
        case .corporate: [9, 10]
        case .performance: [11, 1, 15]
        case .welfare: [13, 2, 9]
        case .mobileBusiness: [14, 15, 8]
        }
        return choices[Int(id.uuid.0) % choices.count]
    }

    var shoppingPurpose: String {
        desiredProductKind.isNiche ? desiredProductKind.name : purpose.name
    }

    var request: String { isReturning ? "車検の前に乗り換えようかと。" + wish : wish }

    private var wish: String {
        switch preference {
        case .budgetFirst: return "予算内でいい車、ありますか？"
        case .maker(let category, let maker): return "\(maker)の\(category.name)が希望です。"
        case .exactModel: return "\(preference.name)を探しています。"
        case .categoryOrigin(let category, let origin): return "\(origin.name)の\(category.name)を希望しています。"
        case .category(let category):
            let name = category.name
            switch purpose {
            case .family:
                return ["家族で使う\(name)を探しています。", "\(name)で家族旅行に行きたいんです。",
                        "子どもの送り迎えに、\(name)はどうかな？", "家族全員で乗れる\(name)はありますか？"][budget % 4]
            case .outdoor: return "登山が趣味で、\(name)を探しています。"
            case .camper: return "車中泊できる\(name)が希望です。"
            case .mobileBusiness: return "移動販売に使える\(name)、ありますか？"
            case .welfare: return "送迎用の\(name)を探しています。"
            case .work, .corporate: return "仕事用の\(name)はありますか？"
            case .performance: return "\(name)で走りを楽しみたいんです。"
            default: return "\(name)を探しています。"
            }
        }
    }
}

struct CustomerConversation: View {
    let lead: BuyerLead

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            GuestPortrait(index: lead.portraitIndex)
                .frame(maxWidth: 112).offset(y: 1)
            VStack(alignment: .leading, spacing: 6) {
                Text(lead.request).font(.subheadline.bold())
                    .foregroundStyle(GameTheme.ink).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    if lead.isReturning {
                        Text("固定客").font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(GameTheme.teal, in: Capsule())
                    }
                    Image(systemName: "yensign.circle.fill").foregroundStyle(GameTheme.goldDark)
                    Text("予算 \(lead.budget.currency)").foregroundStyle(GameTheme.navy)
                    if lead.tradeInVehicle != nil {
                        Text("下取り").foregroundStyle(GameTheme.teal)
                    }
                }
                .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.white, in: RoundedRectangle(cornerRadius: 18))
            .background(alignment: .leading) {
                Rectangle().fill(.white).frame(width: 16, height: 16)
                    .rotationEffect(.degrees(45)).offset(x: -5)
            }
            .compositingGroup()
            .shadow(color: GameTheme.navy.opacity(0.16), radius: 0, y: 3)
            .padding(12).frame(minHeight: 122)
        }
        .padding(.leading, 4)
        .background {
            LinearGradient(colors: [Color(red: 0.65, green: 0.76, blue: 0.76), Color(red: 0.88, green: 0.89, blue: 0.83)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .clipped()
    }
}

struct DealChance: View {
    let chance: Double

    var body: some View {
        let tint = chance >= 0.7 ? GameTheme.teal : chance >= 0.45 ? GameTheme.hudTop : GameTheme.orange
        VStack(spacing: 4) {
            Text("成約 \(Int((chance * 100).rounded()))%").font(.caption.bold())
                .foregroundStyle(GameTheme.navy)
            ProgressView(value: chance).tint(tint)
        }
        .frame(width: 76)
    }
}
