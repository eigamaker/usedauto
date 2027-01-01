import SwiftUI

// MARK: - 看板

/// 店の画面から開く、看板だけの画面。
struct SignboardSheet: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    let storeID: UUID

    var body: some View {
        NavigationStack {
            SignboardPage(storeID: storeID)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() }.foregroundStyle(.white) } }
        }
    }
}

/// 店の「経営」と「任せる」に出す、今の看板と入り口。
struct SignboardLink: View {
    let store: Store

    var body: some View {
        let policy = store.marketPolicy
        NavigationLink { SignboardPage(storeID: store.id) } label: {
            DeskLink(
                art: "DetailGarage", title: "看板：\(policy.signboard.name)",
                subtitle: policy.signboard == .general ? "力を入れる車は決めず、だれにでも売っています" : "広告も社員の仕入れも、この車を先にします"
            )
        }.buttonStyle(.gamePress)
    }
}

/// 打ち手の一覧から開く、全店の看板。
struct SignboardsPage: View {
    @EnvironmentObject private var game: GameEngine

    var body: some View {
        if game.stores.isEmpty {
            IllustratedNote(art: "ShopBuilding", title: "看板を出せる店がありません", notes: ["出店すると、店ごとに看板を選べます。"])
        }
        ForEach(game.stores) { store in
            VStack(alignment: .leading, spacing: 9) {
                Text(store.name).font(.headline.weight(.heavy))
                SignboardStatus(store: store)
                NavigationLink { SignboardPage(storeID: store.id) } label: {
                    Text("看板を見る、替える").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 32)
                }.buttonStyle(.gameSecondary).tint(GameTheme.navy)
            }.gameCard(padding: 14)
        }
    }
}

/// 今の看板と、看板の車のそろい具合。
private struct SignboardStatus: View {
    @EnvironmentObject private var game: GameEngine
    let store: Store

    var body: some View {
        let policy = store.marketPolicy
        let board = policy.signboard
        VStack(alignment: .leading, spacing: 8) {
            Label(board.name, systemImage: board.icon).font(.title3.weight(.black)).foregroundStyle(GameTheme.navy)
            Text("主なお客様：\(board.customerName(policy.targetPurpose))").font(.subheadline.bold())
            if board != .general {
                let stock = game.signboardStock(of: store)
                HStack {
                    Text("看板の車").font(.subheadline.bold())
                    Spacer()
                    Text("\(stock.units)台・店頭の\(Int((stock.share * 100).rounded()))%").font(.subheadline.weight(.heavy).monospacedDigit())
                }
                ProgressView(value: stock.strength).tint(GameTheme.teal)
                    .accessibilityLabel("看板の効き目").accessibilityValue("\(Int((stock.strength * 100).rounded()))パーセント")
                Text("看板の効き目 \(Int((stock.strength * 100).rounded()))%。\(GameTuning.Visits.signboardFullStock)台以上、店頭の\(Int(GameTuning.Visits.signboardFullShare * 100))%以上そろうと100%です。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let next = store.pendingMarketPolicy {
                Label("次の週から「\(next.signboard.name)」（\(next.signboard.customerName(next.targetPurpose))）に変わります", systemImage: "clock.arrow.circlepath")
                    .font(.caption.bold()).foregroundStyle(GameTheme.navy)
            } else if store.marketRepositioningWeeks > 0 {
                Label("替えたばかりで、あと\(store.marketRepositioningWeeks)週は来店が少なめです", systemImage: "clock.arrow.circlepath")
                    .font(.caption.bold()).foregroundStyle(GameTheme.navy)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 1つの店の看板を選ぶ。数字だけを並べ、どれがよいかは書かない。
struct SignboardPage: View {
    @EnvironmentObject private var game: GameEngine
    let storeID: UUID
    @State private var chosen: Signboard?
    @State private var customer: CustomerPurpose = .general
    @State private var outlooks: [Signboard: SignboardOutlook] = [:]
    @State private var asking = false

    var body: some View {
        ReportPaper {
            if let store = game.stores.first(where: { $0.id == storeID }) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "今の看板")
                    SignboardStatus(store: store)
                }.gameCard(padding: 14)
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(title: "看板を選ぶ", subtitle: "いつでも、何度でも替えられます")
                    Text("絞ると、その車を探す客が増え、ほかの客は減ります。流行や景気が逆に動くと、まとめて影響を受けます。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    ForEach(Signboard.allCases) { board in
                        row(board, store: store)
                        if board == chosen { decision(board, store: store) }
                    }
                }.gameCard(padding: 14)
                if store.isOperational {
                    Text("来店は、今の景気、競合、広告が続くとした計算です。約束ではありません。「入れ替えた場合」は、店頭を\(game.signboardComparisonStock(of: store))台とし、約7割を看板の車、残りをほかの車種で均等にした姿です。今の在庫より減ることもあります。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                IllustratedNote(art: "ShopBuilding", title: "店舗が見つかりません", notes: [])
            }
        }
        .navigationTitle("看板")
        .onAppear(perform: load)
    }

    private func load() {
        guard let store = game.stores.first(where: { $0.id == storeID }) else { return }
        let policy = store.pendingMarketPolicy ?? store.marketPolicy
        if chosen == nil {
            chosen = policy.signboard
            customer = policy.targetPurpose
        }
        outlooks = Dictionary(uniqueKeysWithValues: Signboard.allCases.map { board in
            (board, game.signboardOutlook(of: store, signboard: board, customer: board == chosen ? customer : usualCustomer(of: board, at: store)))
        })
    }

    /// 今の看板や、次の週からの看板なら、店が決めているお客様。ほかの看板は標準のお客様。
    private func usualCustomer(of board: Signboard, at store: Store) -> CustomerPurpose {
        [store.pendingMarketPolicy, store.marketPolicy].compactMap { $0 }.first { $0.signboard == board }?.targetPurpose ?? board.customers[0]
    }

    private func row(_ board: Signboard, store: Store) -> some View {
        let selected = board == chosen
        let shape = RoundedRectangle(cornerRadius: 12)
        return Button {
            chosen = board
            customer = usualCustomer(of: board, at: store)
            load()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Label(board.name, systemImage: board.icon).font(.subheadline.weight(.heavy))
                    Spacer(minLength: 4)
                    if board == store.marketPolicy.signboard { Text("今の看板").font(.caption.bold()).foregroundStyle(GameTheme.navy) }
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle").foregroundStyle(GameTheme.navy)
                }
                if let outlook = outlooks[board] {
                    Text(board == .general
                        ? "お客様全員に向けた店です。店頭 \(game.displayedStock(of: store))台"
                        : "この地区で探す人 \(Int((outlook.demandShare * 100).rounded()))%・店頭 \(game.signboardStock(of: store, categories: board.categories).units)台")
                        .font(.caption).foregroundStyle(.secondary)
                    if let now = outlook.visitsWithCurrentStock, let stocked = outlook.visitsWhenStocked {
                        SpecGrid([
                            SpecCell("週の来店、今の在庫", visits(now)),
                            SpecCell("週の来店、入れ替えた場合", visits(stocked))
                        ], columns: 2)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? GameTheme.navy.opacity(0.09) : .clear, in: shape)
            .overlay(shape.strokeBorder(selected ? GameTheme.navy : GameTheme.panelEdge.opacity(0.3), lineWidth: selected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func visits(_ value: Double) -> String { String(format: "%.1f組", value) }

    @ViewBuilder private func decision(_ board: Signboard, store: Store) -> some View {
        let current = store.pendingMarketPolicy ?? store.marketPolicy
        let changes = current.signboard != board || current.targetPurpose != customer
        // 予定を取り消して、今の看板に戻すところ。
        let keepsCurrent = store.pendingMarketPolicy != nil
            && store.marketPolicy.signboard == board && store.marketPolicy.targetPurpose == customer
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(title: "「\(board.name)」のお客様")
            Picker("主なお客様", selection: $customer) {
                ForEach(options(board)) { Text(board.customerName($0)).tag($0) }
            }
            .pickerStyle(.menu)
            .onChange(of: customer) { load() }
            if !board.facilities.isEmpty {
                fact("合う設備", board.facilities.map { $0.name + (store.facilities.contains($0) ? "（あり）" : "") }.joined(separator: "、"))
            }
            let shops = SpecialtyShop.allCases.filter { game.receivesOrders(board.policy(for: customer, from: store.marketPolicy), for: $0) }
            if !shops.isEmpty { fact("この先の専門店", shops.map(\.name).joined(separator: "、")) }
            if changes {
                if keepsCurrent {
                    fact("選ぶと", "次の週に替える予定を取り消し、今の看板のまま続けます")
                } else if store.openingMonthsRemaining != nil {
                    fact("替えると", "開店前なので、すぐに変わります")
                } else {
                    fact("替えると", "次の週から変わり、2週間は来店が2〜4割減ります。車種の評判は、売った実績で積み直しです")
                }
                if let conversion = game.staffConversionNote(for: customer, at: store) { fact("整備の社員は", conversion) }
                Button { asking = true } label: {
                    Text(keepsCurrent ? "今の看板のまま続ける" : "この看板にする").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.gamePrimary).tint(GameTheme.navy)
                .confirmationDialog(keepsCurrent ? "看板を替える予定を取り消しますか？" : "\(store.name)の看板を「\(board.name)」にしますか？", isPresented: $asking, titleVisibility: .visible) {
                    Button(keepsCurrent ? "取り消す" : "この看板にする") {
                        game.changeSignboard(of: storeID, to: board, customer: customer)
                        load()
                    }
                    Button("やめる", role: .cancel) {}
                } message: { Text(keepsCurrent ? "来店も品ぞろえも、今の看板のまま続きます。" : "広告も、社員の仕入れも、この看板に合わせて動きます。今ある在庫はそのまま残ります。") }
            }
        }.padding(.horizontal, 10).padding(.bottom, 12)
    }

    private func options(_ board: Signboard) -> [CustomerPurpose] {
        board.customers.contains(customer) ? board.customers : board.customers + [customer]
    }

    private func fact(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            Text(text).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
        }
    }
}
