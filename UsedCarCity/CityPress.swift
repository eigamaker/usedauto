import SwiftUI
import Charts

extension StoreType {
    var storefront: String {
        switch self {
        case .small: "ShopSmall"
        case .standard: "ShopStandard"
        case .roadside: "ShopRoadside"
        case .premium: "ShopPremium"
        case .service: "ShopService"
        }
    }
}

/// The illustrated banners share a 762 × 335 safe area.
struct IllustratedBanner: View {
    let asset: String

    var body: some View {
        Image(decorative: asset).resizable().scaledToFit()
            .frame(maxWidth: .infinity)
    }
}

private extension MarketNewspaperIssue {
    var edition: String { "\(String(year))年\(month)月 第\(week)週" }
}

private extension NewspaperArticle {
    var trend: SegmentTrendKind? {
        guard section == "専門市場" else { return nil }
        return SegmentTrendKind.allCases.first { $0.name == headline }
    }

    var cover: String {
        if let trend {
            switch trend {
            case .campingBoom, .outdoorBoom: return "PressCamp"
            case .mobileSalesDemand, .kitchenCarBoom: return "PressKitchen"
            case .collectorBoom, .motorsportBoom: return "PressClassic"
            case .welfareDemand, .logistics: return "ShopService"
            case .luxuryBoom: return "ShopPremium"
            case .valueRebuild: return "ActionService"
            }
        }
        if section == "競合レポート" { return "PressRival" }
        switch systemImage {
        case "fuelpump.fill": return "PressFuel"
        case "tag.fill": return "PressSale"
        case "building.2.crop.circle.fill", "map.fill", CityEventKind.landPrice.icon: return "PressTown"
        case "flag.fill", "door.left.hand.open", "person.crop.circle.badge.minus": return "PressRival"
        case "storefront.fill", "trophy.fill", "person.3.fill": return "ShopStandard"
        case "gavel.fill": return "ActionAuction"
        default: return "PressEconomy"
        }
    }

    var summary: String {
        if let end = body.firstIndex(of: "。") { return String(body[...end]) }
        return body
    }

    var topic: String {
        if trend != nil { return systemImage == "flame.fill" ? "需要上昇" : "流行の兆し" }
        switch cover {
        case "PressFuel": return "燃料"
        case "PressSale": return "価格競争"
        case "PressTown": return "街づくり"
        case "PressRival": return "ライバル"
        default: return section
        }
    }
}

struct StoreNewsLink: View {
    @EnvironmentObject private var game: GameEngine
    @State private var open = false

    var body: some View {
        let issue = game.newspaperIssues.first
        let urgent = issue?.isBreaking == true
        Button { open = true } label: {
            HStack(spacing: 10) {
                Image(decorative: issue?.articles.first?.cover ?? "PressEconomy")
                    .resizable().scaledToFill().frame(width: 87, height: 56).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(urgent ? "号外  •  翠浜カー通信" : "今週のニュース  •  翠浜カー通信")
                        .font(.caption.weight(.heavy)).foregroundStyle(urgent ? GameTheme.danger : GameTheme.hudTop)
                    Text(issue?.leadHeadline ?? "開店特集　街の相場をチェック")
                        .font(.subheadline.bold()).foregroundStyle(GameTheme.ink).lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold())
            }
            .multilineTextAlignment(.leading)
            .padding(8).padding(.trailing, 4)
            .background(GameTheme.panel, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(GameTheme.panelLip))
        }
        .buttonStyle(.gamePress)
        .sheet(isPresented: $open) { MarketNewspaperView() }
    }
}

struct MarketNewspaperView: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    @State private var selectedIssueID: UUID?
    @State private var preview: MarketNewspaperIssue?
    @State private var desk = "一面"
    @State private var story: NewspaperArticle?
    @State private var charts = false

    private var issue: MarketNewspaperIssue? {
        game.newspaperIssues.first { $0.id == selectedIssueID } ?? game.newspaperIssues.first ?? preview
    }

    var body: some View {
        NavigationStack {
            Group {
                if let issue {
                    VStack(spacing: 0) {
                        masthead(issue)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 15) {
                                if charts {
                                    MarketCharts(facts: issue.facts)
                                } else {
                                    frontPage(issue)
                                }
                            }
                            .padding(15)
                        }
                        .id(charts ? "市況" : desk + issue.id.uuidString)
                    }
                } else {
                    ProgressView()
                }
            }
            .foregroundStyle(GameTheme.ink)
            .background(GameTheme.cream)
            .navigationTitle("翠浜カー通信")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if game.newspaperIssues.count > 1 {
                        Menu("過去号") {
                            ForEach(game.newspaperIssues) { item in
                                Button {
                                    selectedIssueID = item.id
                                    desk = "一面"
                                    charts = false
                                } label: {
                                    Label(item.edition + (item.id == game.newspaperIssues.first?.id ? "  最新" : ""),
                                          systemImage: item.id == issue?.id ? "checkmark" : "newspaper")
                                }
                            }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { dismiss() }
                }
            }
            .navigationDestination(item: $story) { article in
                if let issue {
                    PressStoryView(article: article, issue: issue, current: game.newspaperIssues.first?.id == issue.id || game.newspaperIssues.isEmpty)
                }
            }
        }
        .onAppear {
            if game.newspaperIssues.isEmpty && preview == nil { preview = game.openingMarketPreview() }
        }
    }

    private func masthead(_ issue: MarketNewspaperIssue) -> some View {
        VStack(spacing: 7) {
            HStack {
                Label(game.newspaperIssues.isEmpty ? "創刊準備号" : issue.isBreaking ? "号外" : "週刊", systemImage: "newspaper.fill")
                    .font(.caption.weight(.black)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(issue.isBreaking ? GameTheme.danger : GameTheme.navy, in: Capsule())
                Text(issue.edition).font(.subheadline.bold())
                Spacer(minLength: 4)
                Button { charts.toggle() } label: {
                    Label(charts ? "記事に戻る" : "相場を見る", systemImage: charts ? "text.alignleft" : "chart.xyaxis.line")
                        .font(.caption.bold()).foregroundStyle(GameTheme.hudTop).padding(.vertical, 9)
                }
            }
            if !charts {
                let desks = ["一面"] + ["景気・燃料","専門市場","街の動き","競合レポート"]
                    .filter { section in issue.articles.contains { $0.section == section } }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(desks, id: \.self) { title in
                            Button { desk = title } label: {
                                Text(title == "競合レポート" ? "競合" : title)
                                    .font(.subheadline.weight(.heavy))
                                    .foregroundStyle(desk == title ? .white : GameTheme.navy)
                                    .padding(.horizontal, 11).frame(minHeight: 35)
                                    .background(desk == title ? GameTheme.navy : GameTheme.cream, in: Capsule())
                            }
                            .accessibilityAddTraits(desk == title ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 8)
        .background(GameTheme.panel).overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder private func frontPage(_ issue: MarketNewspaperIssue) -> some View {
        let items = issue.articles.filter { desk == "一面" || $0.section == desk }
        if let lead = items.first {
            Button { story = lead } label: {
                VStack(alignment: .leading, spacing: 0) {
                    IllustratedBanner(asset: lead.cover)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(lead.topic).foregroundStyle(GameTheme.panelEdge)
                            Spacer()
                            Label("記事を読む", systemImage: "arrow.right.circle.fill").foregroundStyle(GameTheme.hudTop)
                        }.font(.caption.weight(.heavy))
                        Text(lead.headline).font(.title3.weight(.black)).minimumScaleFactor(0.84)
                        Text(lead.summary).lineLimit(3).font(.subheadline).foregroundStyle(GameTheme.ink.opacity(0.79))
                    }.padding(13)
                }
                .multilineTextAlignment(.leading)
                .background(GameTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(GameTheme.navy, lineWidth: 1.5))
                .shadow(color: GameTheme.panelEdge.opacity(0.22),radius: 0,y: 3)
            }
            .buttonStyle(.gamePress)
        }
        if items.count > 1 {
            Text(desk == "一面" ? "今週のトピック" : "関連記事").font(.headline.weight(.black))
            VStack(spacing: 0) {
                ForEach(items.dropFirst()) { item in
                    Button { story = item } label: {
                        HStack(spacing: 11) {
                            Image(decorative: item.cover).resizable().scaledToFill()
                                .frame(width: 96, height: 66).clipped().clipShape(RoundedRectangle(cornerRadius: 11))
                            VStack(alignment: .leading,spacing: 4) {
                                Text(item.topic).font(.caption.bold()).foregroundStyle(GameTheme.hudTop)
                                Text(item.headline).font(.subheadline.weight(.heavy)).lineLimit(3)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
                        }
                        .contentShape(Rectangle()).padding(10).multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.gamePress)
                    if item.id != items.last?.id { Divider().padding(.horizontal, 10) }
                }
            }
            .background(GameTheme.panel, in: RoundedRectangle(cornerRadius: 15))
        }
    }
}


private struct PressStoryView: View {
    @EnvironmentObject private var game: GameEngine
    let article: NewspaperArticle
    let issue: MarketNewspaperIssue
    let current: Bool
    @State private var message: String?

    private var challenge: PriceWarChallenge? {
        game.activePriceWars.first { challenge in
            challenge.id == article.id && game.stores.contains { game.plot(id: $0.plotID)?.district == challenge.district }
        }
    }

    private var shopNote: String {
        let stores = game.stores.filter(\.isOperational)
        let stock = stores.flatMap(\.inventory).filter { !$0.isInWorkshop && !$0.isReserved && $0.count > 0 }
        if let trend = article.trend {
            let count = stock.filter { game.marketProductKind(for: $0) == trend.productKind }.reduce(0) { $0 + $1.count }
            return "全店の展示車で、\(trend.productKind.name)は\(count)台。"
                + (article.systemImage == "flame.fill" ? "仕入れと自社での加工、どちらが早く店頭に並ぶか比べてみましょう。" : "まだ流行の兆しです。仕入れる前に調査してみましょう。")
        }
        switch article.cover {
        case "PressFuel":
            let count = stock.filter {
                guard let engine = VehicleCatalog.entry(id: $0.modelID)?.powertrain else { return false }
                return engine == .electric || engine == .hybrid
            }.reduce(0) { $0 + $1.count }
            return "全店で提案できるEVとハイブリッドは計\(count)台。維持費を気にするお客様には、車両価格と燃料代を合わせて説明しましょう。"
        case "PressRival": return "競合の品ぞろえと評判を見て、お客様が自店を選ぶ理由を探しましょう。"
        case "PressTown": return "出店前に地図で周辺の交通量と競合店の位置を確認しましょう。"
        case "PressSale": return "値下げを始める前に、整備費を含めた利益が残るか確認しましょう。"
        default:
            let visitors = stores.reduce(0) { $0 + game.buyerLeads(for: $1.id).count }
            return "今、全店で商談を待つお客様は\(visitors)組。提案できる展示車は\(stock.reduce(0) { $0 + $1.count })台です。"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                IllustratedBanner(asset: article.cover).clipShape(RoundedRectangle(cornerRadius: 16))
                HStack {
                    Text(article.topic).font(.caption.weight(.heavy)).foregroundStyle(.white)
                        .padding(.horizontal,10).padding(.vertical,5).background(GameTheme.navy,in: Capsule())
                    Spacer()
                    Text(issue.edition).font(.caption.bold()).foregroundStyle(GameTheme.panelEdge)
                }
                Text(article.headline).font(.title2.weight(.black)).minimumScaleFactor(0.84)
                Text(article.body).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                if current {
                    if let challenge {
                        PriceWarOptions(challenge: challenge,message: $message).gameCard()
                    } else if !game.stores.isEmpty {
                        HStack(alignment: .top, spacing: 11) {
                            GuideAvatarView(expression: .think, size: 54)
                            VStack(alignment: .leading,spacing: 5) {
                                Text("浜岡ナオのひとこと").font(.caption.weight(.heavy)).foregroundStyle(GameTheme.hudTop)
                                Text(shopNote).font(.subheadline.weight(.medium)).lineSpacing(3)
                            }
                        }.gameCard(padding: 12)
                    }
                }
                if let kind = article.researchKind { research(kind) }
            }
            .padding(16)
        }
        .foregroundStyle(GameTheme.ink)
        .background(GameTheme.cream)
        .navigationTitle(article.section)
        .navigationBarTitleDisplayMode(.inline)
        .alert("翠浜カー通信", isPresented: Binding(get: { message != nil },set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    @ViewBuilder private func research(_ kind: ResearchWorkKind) -> some View {
        let name = article.headline
        let shops = game.researchCapableStores()
        if let report = game.companyResearchReport(kind: kind,targetName: name) {
            VStack(alignment: .leading,spacing: 7) {
                Label("社内調査　精度\(report.accuracyPercent)%", systemImage: "doc.text.magnifyingglass").font(.headline)
                ForEach(report.payload.detailLines, id: \.self) { Text($0).font(.subheadline) }
            }.gameCard()
        } else if let pending = game.stores.first(where: { store in
            store.researchWorkOrders.contains { $0.kind == kind && $0.targetName == name }
        }) {
            Label("\(pending.name)に調査を依頼済み",systemImage: "clock.fill").font(.subheadline.bold())
        } else if shops.isEmpty {
            Label("店員を調査担当にすると、記事を詳しく調べられます。",systemImage: "magnifyingglass")
                .font(.footnote).foregroundStyle(GameTheme.panelEdge)
        } else {
            Menu {
                ForEach(shops) { store in
                    Button("\(store.name)で調査") {
                        message = game.enqueueResearchWork(storeID: store.id, kind: kind,targetName: name)
                            ? "\(store.name)に調査を依頼しました" : "担当者と依頼状況を確認してください"
                    }
                }
            } label: {
                Label("この記事の調査を依頼",systemImage:"magnifyingglass").font(.headline)
                    .frame(maxWidth:.infinity).padding(14).foregroundStyle(.white)
                    .background(GameTheme.navy,in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

private struct MarketCharts: View {
    let facts: [NewspaperMarketFact]

    var body: some View {
        Text("相場の動き").font(.title2.weight(.black))
        ForEach(facts) { fact in
            let tint = fact.severity >= .major ? GameTheme.danger : GameTheme.hudTop
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(fact.label).font(.headline)
                    Spacer()
                    if fact.severity != .normal {
                        Text(fact.severity == .emergency ? "緊急" : fact.severity == .major ? "重大" : "注目")
                            .font(.caption.bold()).foregroundStyle(tint)
                    }
                }
                HStack {
                    Text(fact.value).font(.title2.weight(.black))
                    Spacer()
                    if fact.history.count > 1 { Text(fact.direction).font(.subheadline.bold()).foregroundStyle(tint) }
                }
                if fact.history.count >= 2 {
                    Chart(fact.history) { point in
                        LineMark(x:.value("週",point.turn), y:.value("値",point.value))
                            .foregroundStyle(tint).lineStyle(.init(lineWidth: 3))
                        PointMark(x:.value("週",point.turn), y:.value("値",point.value)).foregroundStyle(tint)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 52)
                    HStack { Text("\(fact.history.count-1)週前"); Spacer(); Text("発行時") }
                        .font(.caption2.bold()).foregroundStyle(GameTheme.panelEdge)
                }
            }.gameCard(padding: 13)
        }
    }
}
