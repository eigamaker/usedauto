import SwiftUI

struct BuildStoreView: View {
    @EnvironmentObject private var game: GameEngine
    let plot: LandPlot
    var type: StoreType = .small
    var mode: AcquisitionMode = .lease

    var body: some View {
        StorePlanEditor(plot: plot, plans: StorePlans(anchor: plot, plots: game.plots), type: type, mode: mode)
    }
}

// Local loan, facility and type changes only invalidate the editor. A new
// game snapshot rebuilds the plans, and buildStore revalidates on purchase.
struct StorePlans {
    static let types: [StoreType] = [.small, .standard]
    private var footprints: [AcquisitionMode: [StoreType: [LandPlot]]] = [:]

    init(anchor: LandPlot, plots: [LandPlot]) {
        let byID = Dictionary(uniqueKeysWithValues: plots.map { ($0.id, $0) })
        for mode in AcquisitionMode.allCases {
            for type in Self.types {
                footprints[mode, default: [:]][type] = GridStorePlacementAdapter.footprintPlots(
                    startingAt: anchor, type: type, plotByID: byID,
                    map: CityMapDefinition.suihama, acquisitionMode: mode
                )
            }
        }
    }

    subscript(mode: AcquisitionMode, type: StoreType) -> [LandPlot] {
        footprints[mode]?[type] ?? []
    }
}

private struct StorePlanEditor: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let plot: LandPlot
    let plans: StorePlans
    @State var type: StoreType
    @State var mode: AcquisitionMode
    @State private var facilities: Set<StoreFacility> = []
    @State private var loan = 0
    @State private var completed = false
    @State private var foundingBuildCompleted = false

    private var footprint: [LandPlot] { plans[mode, type] }
    private var isFounding: Bool { game.stores.isEmpty || foundingBuildCompleted }
    /// 最初の店は、使う区画がすべて空き地になる広さだけ。
    private var availableTypes: [StoreType] {
        StorePlans.types.filter {
            let cells = plans[mode, $0]
            return cells.count == $0.requiredGridCells && (!isFounding || cells.allSatisfy(game.isFoundingLot))
        }
    }
    private func constructionWeeks(of type: StoreType) -> Int {
        isFounding ? GameTuning.Opening.preparationWeeks : type.constructionMonths
    }
    private var landCost: Int { landCost(for: mode) }
    /// 選択中かどうかに関わらず、その取得方法を選んだ場合の土地費用。
    private func landCost(for mode: AcquisitionMode) -> Int {
        game.landAcquisitionCost(
            for: plans[mode, type],
            mode: mode
        )
    }
    private var shortfall: Int { max(0, total - game.cash - loan) }
    private var demolitionCost: Int { game.demolitionCost(for: footprint) }
    private var total: Int { game.totalBuildCost(for: footprint, type: type, mode: mode, facilities: facilities) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        GuideInlineCard(showing: [.foundStore], isCompact: true)
                        acquisitionSection
                        storeTypeSection
                        facilitiesSection
                        financingSection
                    }
                    .padding(18)
                    // 契約した後は、費用を計算し直した画面を見せません。
                    .opacity(completed ? 0 : 1)
                }
                VStack(spacing: 6) {
                    if shortfall > 0, !completed {
                        Label("資金が \(shortfall.currency) 足りません。「資金計画」の「新規調達」で借入を増やしてください", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(GameTheme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        completeBuild()
                    } label: {
                        Label(completed ? "契約しました" : "契約して出店（\(total.currency)）", systemImage: "checkmark.seal.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.gamePrimary)
                    .controlSize(.large)
                    .tint(GameTheme.go)
                    .disabled(shortfall > 0 || footprint.count != type.requiredGridCells)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(GameTheme.panel)
                .overlay(alignment: .top) { Rectangle().fill(GameTheme.panelEdge.opacity(0.5)).frame(height: 1.5) }
            }
            .background(GameTheme.cream)
            .navigationTitle("出店計画")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() }.foregroundStyle(.white) } }
            .alert(foundingBuildCompleted ? "開店の準備を始めました" : "新店舗の建設を開始しました", isPresented: $completed) {
                Button(foundingBuildCompleted ? "店舗を開く" : "閉じる") { dismiss() }
            } message: {
                if foundingBuildCompleted {
                    Text("\(type.name)の開店は\(GameTuning.Opening.preparationWeeks)週間後です。それまでに、オークションで売る車を仕入れましょう。")
                } else {
                    Text("\(footprintDescription)に\(type.name)を着工しました。完成まで\(type.constructionMonths)週間です。")
                }
            }
            .onAppear {
                ensureCompatibleStoreType()
            }
            .onChange(of: mode) { _, _ in
                if !availableTypes.contains(type), let fallback = availableTypes.first {
                    type = fallback
                }
            }
            .onChange(of: type) { _, _ in
                facilities.removeAll()
            }
        }
    }

    private var acquisitionSection: some View {
        VStack(spacing: 12) {
            SectionTitle(title: demolitionCost > 0 ? "物件取得と解体" : "土地の契約")
            HStack(spacing: 10) {
                Image(systemName: plot.structure.icon).foregroundStyle(plot.district.color)
                VStack(alignment: .leading, spacing: 2) {
                    Text("現在：\(plot.currentUse.isVacant ? "空き地" : structureText)").font(.subheadline.bold())
                    Text("\(type.name)は\(footprintDescription)を使用します").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .gameCard()
            ChoiceCard(title: "借地", subtitle: "\(footprintDescription)分の保証金 \(landCost(for: .lease).currency)・建替え可能", icon: "key.fill", selected: mode == .lease) { mode = .lease }
            ChoiceCard(title: "購入", subtitle: "\(footprintDescription)合計 \(landCost(for: .purchase).currency)・土地を資産保有", icon: "building.columns.fill", selected: mode == .purchase) { mode = .purchase }
            if demolitionCost > 0 {
                Label("解体費 \(demolitionCost.currency) は初期投資に含まれます", systemImage: "hammer.fill")
                    .font(.subheadline.bold()).foregroundStyle(GameTheme.orange)
            }
            Text(mode == .purchase ? "多額の現金を使いますが、土地を資産として保有し融資枠を広げられます。毎年、地価の1.4%の固定資産税がかかります。" : "初期資金を守りながら出店でき、撤退もしやすい一方、毎月の賃料が利益を圧迫します。")
                .font(.subheadline).foregroundStyle(.secondary).gameCard()
        }
    }

    private var storeTypeSection: some View {
        VStack(spacing: 10) {
            SectionTitle(title: "店舗の広さ", subtitle: isFounding && availableTypes == [.small] ? "この空き地は1区画です。開店した後に、隣の区画へ広げられます" : nil)
            ForEach(availableTypes) { item in
                Button { type = item } label: {
                    HStack(spacing: 11) {
                        Image(decorative: item.storefront).resizable().scaledToFill()
                            .frame(width: 108, height: 82).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).font(.headline.weight(.heavy))
                            SpecGrid([
                                SpecCell("広さ", footprintDescription(for: item)),
                                SpecCell("展示", "\(item.capacity)台"),
                                SpecCell("建設費", item.buildCost.currency),
                                SpecCell(isFounding ? "開店まで" : "工期", "\(constructionWeeks(of: item))週間")
                            ], columns: 2)
                        }.font(.caption.bold()).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: type == item ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(type == item ? GameTheme.teal : .gray)
                    }
                    .foregroundStyle(GameTheme.ink).padding(9)
                    .background(GameTheme.panel,in:RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(type == item ? GameTheme.teal : GameTheme.panelLip, lineWidth: type == item ? 2.5 : 1))
                }
                .buttonStyle(.gamePress)
                .accessibilityAddTraits(type == item ? .isSelected : [])
            }
        }
    }

    private var facilitiesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(
                title: "設備",
                subtitle: type.requiredGridCells == 1
                    ? "1区画では整備工場を追加できます"
                    : "設備を1つ追加できます"
            )
            VStack(alignment: .leading, spacing: 10) {
                ForEach(compatibleFacilities) { facility in
                    Button {
                        facilities = facilities.contains(facility) ? [] : [facility]
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: facility.icon).foregroundStyle(GameTheme.teal).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(facility.name).font(.subheadline.bold())
                                Text(facility.summary).font(.caption2).foregroundStyle(.secondary)
                                SpecGrid([SpecCell("設置費", facility.installationCost.currency),
                                          SpecCell("月の費用", facility.monthlyCost.currency)], columns: 2)
                            }
                            Spacer()
                            Image(systemName: facilities.contains(facility) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(facilities.contains(facility) ? GameTheme.teal : .gray)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .gameCard()
        }
    }

    private var financingSection: some View {
        VStack(spacing: 14) {
            SectionTitle(title: "資金計画", subtitle: "足りない分は融資でまかなえます")
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    MetricView(title: "初期投資額", value: total.currency)
                    MetricView(title: "手元の現金", value: game.cash.currency)
                    MetricView(
                        title: "契約後の現金",
                        value: (game.cash + loan - total).currency,
                        tint: shortfall > 0 ? GameTheme.danger : GameTheme.teal
                    )
                }
                Stepper(value: $loan, in: 0...max(0, game.borrowingLimit - game.debt), step: 1_000) {
                    MetricView(title: "新規調達", value: loan.currency, tint: GameTheme.teal)
                }
            }
            .gameCard()
        }
    }

    private func completeBuild() {
        let isFounding = game.stores.isEmpty
        if game.buildStore(on: plot, type: type, mode: mode, facilities: facilities, loanAmount: loan) {
            foundingBuildCompleted = isFounding
            completed = true
        }
    }

    private func ensureCompatibleStoreType() {
        if !availableTypes.contains(type), let fallback = availableTypes.first {
            type = fallback
        }
    }

    private var structureText: String {
        plot.structure == .vacant ? "なし" : plot.structure.name
    }

    private var footprintDescription: String {
        footprintDescription(for: type)
    }

    private func footprintDescription(for type: StoreType) -> String {
        type.requiredGridCells == 1 ? "1区画" : "\(type.requiredGridCells)区画連結"
    }

    private var compatibleFacilities: [StoreFacility] {
        StoreFacility.allCases.filter { $0.minimumGridCells <= type.requiredGridCells }
    }

}

private struct ChoiceCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(selected ? .white : GameTheme.teal)
                    .frame(width: 48, height: 42)
                    .background(selected ? GameTheme.teal : GameTheme.teal.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) { Text(title).font(.headline).foregroundStyle(GameTheme.ink); Text(subtitle).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? GameTheme.teal : .gray.opacity(0.4))
            }
            .padding(13).background(.white).overlay(RoundedRectangle(cornerRadius: 15).stroke(selected ? GameTheme.teal : .clear, lineWidth: 2)).clipShape(RoundedRectangle(cornerRadius: 15)).shadow(color: .black.opacity(0.04), radius: 7, y: 3)
        }
        .buttonStyle(.plain)
    }
}
