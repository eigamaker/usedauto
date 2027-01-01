import SwiftUI

struct GuideAvatarView: View {
    var expression: GuideExpression = .smile
    var size: CGFloat = 44
    var showsBackground = true

    private var portrait: Int {
        switch expression {
        case .neutral, .point: 0
        case .smile, .cheer: 1
        case .think: 2
        case .alert: 3
        }
    }

    var body: some View {
        Image("Crew\(portrait)").resizable().scaledToFit()
            .frame(width: size, height: size)
            .background(showsBackground ? GameTheme.sand : .clear, in: Circle())
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

struct CharacterAvatarView: View {
    let role: CharacterAvatarRole
    let seed: Int
    var size: CGFloat = 46

    private var image: String {
        let id = seed.magnitude
        switch role {
        case .staffSales, .staffProcurement, .staffGeneral, .staffService, .staffManager:
            return "Crew\(4 + id % 12)"
        default: return "Guest\(id % 16)"
        }
    }

    var body: some View {
        Image(image).resizable().scaledToFit()
            .frame(width: size, height: size)
            .background(LinearGradient(colors: role.backgroundColors, startPoint: .top, endPoint: .bottom))
            .clipShape(Circle())
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: role.badgeIcon).font(.system(size: size * 0.2, weight: .bold))
                    .foregroundStyle(.white).padding(3).background(GameTheme.navy, in: Circle())
                    .offset(x: size * 0.08, y: size * 0.06)
            }
            .accessibilityHidden(true)
    }
}

enum CharacterAvatarRole: Equatable {
    case valueCustomer
    case familyCustomer
    case affluentCustomer
    case craftsmanCustomer
    case outdoorCustomer
    case camperCustomer
    case corporateCustomer
    case seller
    case staffGeneral
    case staffManager
    case staffSales
    case staffProcurement
    case staffService

    var backgroundColors: [Color] {
        switch self {
        case .familyCustomer: [Color(red: 1.0, green: 0.84, blue: 0.72), Color(red: 0.96, green: 0.60, blue: 0.48)]
        case .affluentCustomer: [Color(red: 0.91, green: 0.82, blue: 0.55), Color(red: 0.56, green: 0.39, blue: 0.19)]
        case .craftsmanCustomer: [Color(red: 0.98, green: 0.76, blue: 0.42), Color(red: 0.83, green: 0.38, blue: 0.20)]
        case .outdoorCustomer, .camperCustomer: [Color(red: 0.68, green: 0.86, blue: 0.64), Color(red: 0.22, green: 0.55, blue: 0.42)]
        case .corporateCustomer: [Color(red: 0.52, green: 0.75, blue: 0.88), GameTheme.navy]
        case .seller: [Color(red: 0.91, green: 0.82, blue: 0.72), Color(red: 0.66, green: 0.52, blue: 0.43)]
        case .valueCustomer: [Color(red: 0.76, green: 0.90, blue: 0.93), GameTheme.teal]
        case .staffGeneral, .staffManager, .staffSales, .staffProcurement, .staffService:
            [Color(red: 0.78, green: 0.84, blue: 0.94), Color(red: 0.36, green: 0.48, blue: 0.67)]
        }
    }

    var badgeIcon: String {
        switch self {
        case .familyCustomer: "figure.2.and.child.holdinghands"
        case .affluentCustomer: "sparkles"
        case .craftsmanCustomer: "wrench.and.screwdriver.fill"
        case .outdoorCustomer: "leaf.fill"
        case .camperCustomer: "mountain.2.fill"
        case .corporateCustomer: "building.2.fill"
        case .seller: "car.side.fill"
        case .valueCustomer: "tag.fill"
        case .staffGeneral: "person.fill"
        case .staffManager: "key.fill"
        case .staffSales: "bubble.left.and.bubble.right.fill"
        case .staffProcurement: "car.badge.gearshape"
        case .staffService: "wrench.adjustable.fill"
        }
    }

}

extension BuyerLead {
    var characterAvatarRole: CharacterAvatarRole {
        switch purpose {
        case .family: .familyCustomer
        case .outdoor: .outdoorCustomer
        case .camper: .camperCustomer
        case .work: .craftsmanCustomer
        case .corporate: .corporateCustomer
        case .performance: .affluentCustomer
        case .welfare: .familyCustomer
        case .mobileBusiness: .craftsmanCustomer
        case .general:
            budget >= 500 || minimumQuality >= 0.88 ? .affluentCustomer : .valueCustomer
        }
    }

    var characterAvatarSeed: Int { id.characterAvatarSeed }
}

extension PurchaseCase {
    var characterAvatarRole: CharacterAvatarRole {
        if lotCount > 1 { return .corporateCustomer }
        if VehicleCatalog.entry(id: modelID)?.origin == .imported { return .affluentCustomer }
        switch category {
        case .pickup: return .craftsmanCustomer
        case .sports: return .affluentCustomer
        case .suv: return .outdoorCustomer
        default: return .seller
        }
    }

    var characterAvatarSeed: Int { id.characterAvatarSeed }
}

extension StoreEmployee {
    var characterAvatarRole: CharacterAvatarRole {
        switch assignment {
        case .sales: return .staffSales
        case .procurement: return .staffProcurement
        case .service: return .staffService
        case .manager: return .staffManager
        case .unassigned:
            let abilities: [(CharacterAvatarRole, Int)] = [
                (.staffSales, salesSkill),
                (.staffProcurement, procurementSkill),
                (.staffService, serviceSkill)
            ]
            return abilities.max(by: { $0.1 < $1.1 })?.0 ?? .staffGeneral
        }
    }

    /// 名前に合う顔を、同じ人にはいつも同じものを選ぶ。番号は `Crew4` からの並び順。
    var characterAvatarSeed: Int {
        let givenName = name.split(separator: " ").last.map(String.init) ?? name
        let faces = Self.feminineNames.contains(givenName) ? [4, 5, 6, 7, 9, 11] : [0, 1, 2, 3, 8, 10]
        return faces[Int(id.characterAvatarSeed.magnitude % UInt(faces.count))]
    }

    /// 名簿に出てくる名前のうち、女性の顔で見せるもの。
    private static let feminineNames: Set<String> = [
        "美月", "さくら", "結衣", "葵", "陽菜", "凛", "真央", "彩", "千尋", "遥"
    ]
}

private extension UUID {
    var characterAvatarSeed: Int {
        uuidString.unicodeScalars.reduce(17) { ($0 &* 31) &+ Int($1.value) }
    }
}

#Preview {
    VStack(spacing: 16) {
        HStack(spacing: 12) {
            GuideAvatarView(expression: .neutral, size: 64)
            GuideAvatarView(expression: .smile, size: 64)
            GuideAvatarView(expression: .point, size: 64)
            GuideAvatarView(expression: .think, size: 64)
            GuideAvatarView(expression: .cheer, size: 64)
            GuideAvatarView(expression: .alert, size: 64)
        }
        HStack(spacing: 12) {
            CharacterAvatarView(role: .familyCustomer, seed: 1, size: 64)
            CharacterAvatarView(role: .affluentCustomer, seed: 2, size: 64)
            CharacterAvatarView(role: .craftsmanCustomer, seed: 3, size: 64)
            CharacterAvatarView(role: .outdoorCustomer, seed: 4, size: 64)
            CharacterAvatarView(role: .staffSales, seed: 5, size: 64)
            CharacterAvatarView(role: .staffProcurement, seed: 6, size: 64)
        }
    }
    .padding()
}
