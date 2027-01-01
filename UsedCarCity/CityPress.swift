import SwiftUI
import Charts

extension StoreType {
    var storefront: String {
        switch self {
        case .small: "ShopSmall"
        case .standard: "ShopStandard"
        case .roadside: "ShopRoadside"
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
                    HStack(spacing: 6) {
                        Text(urgent ? "号外" : "新聞").font(.caption2.weight(.black)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(urgent ? GameTheme.danger : PressStyle.ink)
                        Text("翠浜カー通信").mincho(13, .caption).foregroundStyle(PressStyle.ink)
                    }
                    Text(issue?.leadHeadline ?? "開店特集。街の相場をチェック")
                        .font(.subheadline.bold()).foregroundStyle(GameTheme.ink).lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold())
            }
            .multilineTextAlignment(.leading)
            .padding(8).padding(.trailing, 4)
            .background(PressStyle.paper)
            .overlay(Rectangle().strokeBorder(PressStyle.ink.opacity(0.55)))
        }
        .buttonStyle(.gamePress)
        .sheet(isPresented: $open) { MarketNewspaperView() }
    }
}

/// 新聞だけに使う紙と活字。ゲームの画面（角丸の札と丸い文字）と見分けるため、ほかの画面では使わない。
enum PressStyle {
    static let paper = Color(red: 0.945, green: 0.94, blue: 0.915)
    static let ink = Color(red: 0.11, green: 0.10, blue: 0.09)

}

private extension View {
    /// アプリ全体の丸い文字（`fontDesign(.rounded)`）を外さないと、明朝にならない。
    func mincho(_ size: CGFloat, _ style: Font.TextStyle) -> some View {
        font(.custom("HiraMinProN-W6", size: size, relativeTo: style)).fontDesign(nil)
    }
}

/// 新聞の太い線と細い線。
private struct PressRule: View {
    var body: some View {
        VStack(spacing: 2) {
            Rectangle().frame(height: 3)
            Rectangle().frame(height: 1)
        }
        .foregroundStyle(PressStyle.ink).accessibilityHidden(true)
    }
}

/// 白黒の報道写真。
private struct PressPhoto: View {
    let asset: String

    var body: some View {
        IllustratedBanner(asset: asset)
            .grayscale(1).contrast(1.12)
            .overlay(Rectangle().strokeBorder(PressStyle.ink, lineWidth: 1))
    }
}

/// 新聞の題字。日付と号の種類を、題字の下の枠に分けて入れる。
private struct PressMasthead: View {
    let issue: MarketNewspaperIssue
    let isPreview: Bool

    var body: some View {
        VStack(spacing: 7) {
            PressRule()
            Text("翠浜カー通信")
                .mincho(40, .largeTitle).tracking(4)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                Text("街の新聞").frame(maxWidth: .infinity)
                Divider().overlay(PressStyle.ink)
                Text(issue.edition).frame(maxWidth: .infinity)
                Divider().overlay(PressStyle.ink)
                Text(isPreview ? "創刊準備号" : issue.isBreaking ? "号外" : "週刊")
                    .fontWeight(.black)
                    .foregroundStyle(issue.isBreaking ? .white : PressStyle.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(issue.isBreaking ? GameTheme.danger : .clear)
            }
            .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
            .frame(height: 26)
            .overlay(Rectangle().strokeBorder(PressStyle.ink, lineWidth: 1))
        }
        .foregroundStyle(PressStyle.ink)
    }
}

/// 週を進めた後、紙面の前に出す。新聞が届いたことと、読まずに閉じられることを伝える。
private struct PressArrival: View {
    let issue: MarketNewspaperIssue
    /// この号が伝える週の、自分の会社の結果。
    let report: MonthlyReport?
    let hasMonth: Bool
    let isFirst: Bool
    let read: () -> Void
    let later: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Label(issue.isBreaking ? "号外が届きました" : "新聞が届きました", systemImage: "newspaper.fill")
                    .font(.title2.weight(.black)).foregroundStyle(.white)
                Button(action: read) {
                    VStack(alignment: .leading, spacing: 11) {
                        PressMasthead(issue: issue, isPreview: false)
                        Text(issue.leadHeadline).mincho(23, .title2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        PressPhoto(asset: issue.articles.first?.cover ?? "PressEconomy")
                    }
                    .foregroundStyle(PressStyle.ink)
                    .padding(15)
                    .background(PressStyle.paper)
                    .rotationEffect(.degrees(-1.5))
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 7)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("翠浜カー通信、\(issue.leadHeadline)")
                .accessibilityHint("新聞を読む")
                if let report {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text("わが社の\(report.period)").font(.headline.weight(.heavy))
                            Spacer(minLength: 0)
                            if hasMonth { Text("\(report.month)月の損益も掲載").font(.caption.bold()).foregroundStyle(GameTheme.hudTop) }
                        }
                        WeekFigures(report: report)
                    }
                    .foregroundStyle(GameTheme.ink)
                    .padding(12)
                    .background(GameTheme.panel, in: RoundedRectangle(cornerRadius: 14))
                }
                if isFirst {
                    HStack(alignment: .top, spacing: 11) {
                        GuideAvatarView(expression: .point, size: 50).accessibilityHidden(true)
                        Text("街の新聞は、週が進むたびに届きます。自分の会社の結果と、景気や流行、競合の動きが載っています。今読まなくても、地図の「新聞」からいつでも読めます。")
                            .font(.subheadline).lineSpacing(3)
                            .foregroundStyle(GameTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(GameTheme.panel, in: RoundedRectangle(cornerRadius: 14))
                }
                VStack(spacing: 11) {
                    Button(action: read) {
                        Text("新聞を読む").font(.headline).frame(maxWidth: .infinity)
                    }.buttonStyle(.gamePrimary).tint(GameTheme.orange)
                    Button(action: later) {
                        Text("読まずに閉じる").font(.subheadline.bold()).frame(maxWidth: .infinity)
                    }.buttonStyle(.gameSecondary).tint(GameTheme.navy)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 28)
        }
        .background(
            LinearGradient(colors: [Color(red: 0.36, green: 0.22, blue: 0.12), Color(red: 0.18, green: 0.10, blue: 0.05)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        )
    }
}

struct MarketNewspaperView: View {
    @EnvironmentObject private var game: GameEngine
    @Environment(\.dismiss) private var dismiss
    static let companyDesk = "自社"

    /// 週を進めて届いたとき。紙面の前に、届いたことを知らせる。
    private let arrives: Bool
    @State private var opened = false
    @State private var selectedIssueID: UUID?
    @State private var preview: MarketNewspaperIssue?
    @State private var desk: String
    @State private var story: NewspaperArticle?
    @State private var charts = false

    init(arrives: Bool = false, desk: String = "一面") {
        self.arrives = arrives
        _desk = State(initialValue: desk)
    }

    private var issue: MarketNewspaperIssue? {
        game.newspaperIssues.first { $0.id == selectedIssueID } ?? game.newspaperIssues.first ?? preview
    }

    /// 新聞と週の成績は、1週間に1つずつ、新しい順に残る。
    private var report: MonthlyReport? {
        guard let issue, let index = game.newspaperIssues.firstIndex(where: { $0.id == issue.id }),
              game.reports.indices.contains(index) else { return nil }
        return game.reports[index]
    }

    /// その号の週で月が締まった時の、月の損益。開店前の月は利息しか動かないので載せない。
    private var closedMonth: MonthlyPLReport? {
        guard let report, !report.headline.hasPrefix("開店まで") else { return nil }
        return game.monthlyReports.first { $0.weeklyReports.last?.id == report.id && $0.weeklyReports.count == 4 }
    }

    var body: some View {
        if arrives, !opened, let latest = game.newspaperIssues.first {
            PressArrival(issue: latest, report: game.reports.first, hasMonth: closedMonth != nil, isFirst: game.newspaperIssues.count == 1,
                         read: { withAnimation(.easeInOut(duration: 0.25)) { opened = true } },
                         later: { dismiss() })
        } else {
            paper
        }
    }

    private var paper: some View {
        NavigationStack {
            Group {
                if let issue {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 15) {
                            PressMasthead(issue: issue, isPreview: game.newspaperIssues.isEmpty)
                            desks(issue)
                            if charts {
                                MarketCharts(facts: issue.facts)
                            } else if desk == Self.companyDesk, let report {
                                Text("わが社の\(report.period)").mincho(25, .title2)
                                CompanyWeekDesk(report: report, month: closedMonth)
                            } else {
                                frontPage(issue)
                            }
                        }
                        .padding(15)
                    }
                    .id(issue.id)
                } else {
                    ProgressView()
                }
            }
            .foregroundStyle(PressStyle.ink)
            .background(PressStyle.paper)
            .navigationTitle("新聞")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(PressStyle.ink, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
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
                                    Label(item.edition + (item.id == game.newspaperIssues.first?.id ? "（最新）" : ""),
                                          systemImage: item.id == issue?.id ? "checkmark" : "newspaper")
                                }
                            }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { dismiss() }.foregroundStyle(.white)
                }
            }
            .weekResultPages(report)
            .navigationDestination(item: $story) { article in
                if let issue {
                    PressStoryView(article: article, issue: issue, current: game.newspaperIssues.first?.id == issue.id || game.newspaperIssues.isEmpty)
                }
            }
        }
        .onAppear {
            if game.newspaperIssues.isEmpty && preview == nil { preview = game.openingMarketPreview() }
        }
        .onDisappear {
            if report != nil { game.recordGuide(.weeklyReport) }
        }
    }

    /// 紙面の切り替え。「相場」も面の1つとして並べる。
    private func desks(_ issue: MarketNewspaperIssue) -> some View {
        let sections = ["一面"] + (report == nil ? [] : [Self.companyDesk]) + ["景気・燃料", "専門市場", "街の動き", "競合レポート"]
            .filter { section in issue.articles.contains { $0.section == section } }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(sections, id: \.self) { title in
                    deskTab(title == "競合レポート" ? "競合" : title, selected: !charts && desk == title) {
                        desk = title
                        charts = false
                    }
                }
                deskTab("相場の表", selected: charts) { charts = true }
            }
            .overlay(Rectangle().strokeBorder(PressStyle.ink, lineWidth: 1))
        }
    }

    private func deskTab(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .mincho(15, .subheadline)
                .foregroundStyle(selected ? PressStyle.paper : PressStyle.ink)
                .padding(.horizontal, 12).frame(minHeight: 38)
                .background(selected ? PressStyle.ink : .clear)
                .overlay(alignment: .trailing) { Rectangle().fill(PressStyle.ink).frame(width: 1) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func frontPage(_ issue: MarketNewspaperIssue) -> some View {
        let items = issue.articles.filter { desk == "一面" || $0.section == desk }
        if let lead = items.first {
            Button { story = lead } label: {
                VStack(alignment: .leading, spacing: 9) {
                    topic(lead)
                    Text(lead.headline).mincho(27, .title)
                        .fixedSize(horizontal: false, vertical: true)
                    PressPhoto(asset: lead.cover)
                    Text(lead.summary).font(.subheadline).lineSpacing(4).lineLimit(4)
                    Text("続きを読む").font(.caption.bold()).underline()
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        if desk == "一面", let report {
            Button { desk = Self.companyDesk } label: {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("わが社の\(report.period)").mincho(17, .headline)
                        Spacer(minLength: 0)
                        Text("くわしく").font(.caption.bold()).underline()
                    }
                    WeekFigures(report: report)
                }
                .padding(11)
                .overlay(Rectangle().strokeBorder(PressStyle.ink, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        if items.count > 1 {
            PressRule()
            VStack(spacing: 0) {
                ForEach(items.dropFirst()) { item in
                    Button { story = item } label: {
                        HStack(alignment: .top, spacing: 11) {
                            VStack(alignment: .leading, spacing: 5) {
                                topic(item)
                                Text(item.headline).mincho(17, .headline)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(decorative: item.cover).resizable().scaledToFill()
                                .frame(width: 96, height: 66).clipped().grayscale(1).contrast(1.12)
                                .overlay(Rectangle().strokeBorder(PressStyle.ink, lineWidth: 1))
                        }
                        .contentShape(Rectangle()).padding(.vertical, 11).multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                    if item.id != items.last?.id { Rectangle().fill(PressStyle.ink.opacity(0.5)).frame(height: 1) }
                }
            }
        }
    }

    private func topic(_ article: NewspaperArticle) -> some View {
        Text(article.topic).font(.caption2.weight(.black))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .overlay(Rectangle().strokeBorder(PressStyle.ink, lineWidth: 1))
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
                + (article.systemImage == "flame.fill" ? "仕入れと自社での加工、どちらが早く店頭に並ぶか比べてみましょう。" : "まだ流行の兆しです。本格的に始まる前に、扱う車種と仕入れの予算を考えておきましょう。")
        }
        switch article.cover {
        case "PressFuel":
            let count = stock.filter {
                guard let engine = VehicleCatalog.entry(id: $0.modelID)?.powertrain else { return false }
                return engine == .electric || engine == .hybrid
            }.reduce(0) { $0 + $1.count }
            return "全店で提案できるEVとハイブリッドは計\(count)台。維持費を気にするお客様には、車両価格と燃料代を合わせて説明しましょう。"
        case "PressRival": return "競合の品ぞろえと口コミを見て、お客様が自店を選ぶ理由を探しましょう。"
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
                PressRule()
                HStack {
                    Text(article.topic).font(.caption.weight(.heavy)).foregroundStyle(PressStyle.paper)
                        .padding(.horizontal, 10).padding(.vertical, 5).background(PressStyle.ink)
                    Spacer()
                    Text(issue.edition).font(.caption.bold())
                }
                Text(article.headline).mincho(27, .title).fixedSize(horizontal: false, vertical: true)
                PressPhoto(asset: article.cover)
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
            }
            .padding(16)
        }
        .foregroundStyle(PressStyle.ink)
        .background(PressStyle.paper)
        .navigationTitle(article.section)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PressStyle.ink, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .alert("翠浜カー通信", isPresented: Binding(get: { message != nil },set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

}

private struct MarketCharts: View {
    let facts: [NewspaperMarketFact]

    var body: some View {
        Text("相場の動き").mincho(25, .title2)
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
                        .font(.caption2.bold())
                }
            }
            .padding(12)
            .overlay(Rectangle().strokeBorder(PressStyle.ink, lineWidth: 1))
        }
    }
}
