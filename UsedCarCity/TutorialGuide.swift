import Foundation

// MARK: - ガイドキャラクター

/// プレイヤーに経営を教える秘書。見た目と語り口だけを持つ軽量な定義で、
/// 進行状態は `GuideProgress` が保持します。
struct GuideCharacter {
    let name: String
    let shortName: String
    let role: String
    let tagline: String

    static let nao = GuideCharacter(
        name: "浜岡 ナオ",
        shortName: "ナオ",
        role: "社長秘書",
        tagline: "元・全国チェーンの店長。店の周りの調査、仕入れの同行、数字の読み方をお手伝いします。"
    )
}

/// アバターの表情。レッスンごとに切り替えます。
enum GuideExpression {
    case neutral
    case smile
    case point
    case think
    case cheer
    case alert
}

// MARK: - 案内モード

enum GuideMode: String, Codable, CaseIterable, Identifiable {
    /// 全部の回を案内する初心者向けモード。
    case full
    /// 経験者向け。毎週の仕事の練習を省き、経営判断の要点だけを案内します。
    case essentials
    /// 案内なし。ガイドは表示されません。
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .full: "しっかり案内してほしい"
        case .essentials: "要点だけ教えてほしい"
        case .off: "案内は不要"
        }
    }

    var detail: String {
        switch self {
        case .full: "初めての方向け。開店前の調査と仕入れから、開店後1か月の販売、整備、新聞の読み方までを一緒に練習します。"
        case .essentials: "開店の準備と月の損益、その後の経営判断だけを案内します。入札や商談の練習は省きます。"
        case .off: "ガイドは表示しません。設定からいつでも呼び出せます。"
        }
    }

    var icon: String {
        switch self {
        case .full: "figure.wave"
        case .essentials: "bolt.fill"
        case .off: "xmark"
        }
    }
}

// MARK: - レッスン

enum GuideChapter: String, CaseIterable, Identifiable {
    case opening
    case weekly
    case growth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .opening: "開店まで"
        case .weekly: "毎週の仕事"
        case .growth: "店を育てる"
        }
    }
}

/// 案内する順に並べます。
enum GuideLessonID: String, Codable, CaseIterable, Identifiable {
    case goals
    case readMap
    case foundStore
    case research
    case firstBid
    case bidResult
    case stockUp
    case openStore
    case negotiate
    case weeklyReport
    case buying
    case service
    case monthlyProfit
    case agedStock
    case advertising
    case staffing
    case staffWork
    case growth

    var id: String { rawValue }
    var lesson: GuideLesson { GuideCurriculum.lesson(for: self) }
}

/// レッスンの達成条件。
enum GuideGoal {
    /// 画面を見た、入札したなど、プレイヤーの操作。`recordGuide` で伝えます。
    case action
    case storeContracted
    /// 入札の結果が1件でも出た。
    case bidResolved
    /// 開店までにそろえる台数の目安に届いた。
    case openingStockReady
    case storeOpened
    case salesStaffHired
}

/// その場面が来るまで出さないレッスンの条件。
enum GuideTrigger {
    /// 整備か修理のいる車がある。
    case carNeedsService
    /// 売れ残りの目安の週数を過ぎた車がある。
    case agedStock
    /// 社長の工数が余る週が続いた。
    case idleOwner
    /// 社長の工数が足りない週が続いた、または2店目を持った。
    case busyOwner
    /// 開いている店に店員がいる。案内の前に自分で雇った時も出す。
    case hiredStaff
    /// 最初の目標を達成し、黒字の月が続いた。
    case steadyProfit
}

/// ガイドカードから提供する誘導ボタン。
enum GuideAction: Equatable {
    case openGoals
    case startMapTour
    case focusRecommendedPlot
    case openMarketSurvey
    case advanceToOpening
    case openStore(panel: GuideStorePanel)
    case openWeeklyReport
    case openProfitLossLesson
    case openGrowthStrategy

    var title: String {
        switch self {
        case .openGoals: "目標の一覧を開く"
        case .startMapTour: "地図の色分けを順に見る"
        case .focusRecommendedPlot: "おすすめ候補を見る"
        case .openMarketSurvey: "調査の結果を開く"
        case .advanceToOpening: "開店まで進める"
        case .openStore(panel: .store): "店舗を開く"
        case .openStore(panel: .purchases): "店舗の「買取」を開く"
        case .openStore(panel: .sales): "店舗の「販売」を開く"
        case .openStore(panel: .auction): "店舗の「仕入れ」を開く"
        case .openStore(panel: .inventory): "店舗の「在庫・整備」を開く"
        case .openStore(panel: .team): "店舗の「店員」を開く"
        case .openStore(panel: .finance): "店舗の「経営」を開く"
        case .openWeeklyReport: "新聞の「自社」を開く"
        case .openProfitLossLesson: "月の損益を開く"
        case .openGrowthStrategy: "成長戦略を開く"
        }
    }

    var icon: String {
        switch self {
        case .openGoals: "flag.checkered"
        case .startMapTour: "square.3.layers.3d.top.filled"
        case .focusRecommendedPlot: "scope"
        case .openMarketSurvey: "map.fill"
        case .advanceToOpening: "forward.end.fill"
        case .openStore: "storefront.fill"
        case .openWeeklyReport: "newspaper.fill"
        case .openProfitLossLesson: "yensign.circle.fill"
        case .openGrowthStrategy: "chart.line.uptrend.xyaxis"
        }
    }
}

/// 店舗画面の移動先。`StoreCommandCenterView` の各画面へ誘導するために使います。
enum GuideStorePanel: Equatable {
    case store
    case sales
    case purchases
    case auction
    case inventory
    case team
    case finance
}

struct GuideLesson: Identifiable {
    let id: GuideLessonID
    let chapter: GuideChapter
    let title: String
    /// ふきだしのページ。1ページずつ読み進めます。
    let speech: [String]
    /// してもらうこと。
    let objective: String
    var tip: String? = nil
    let expression: GuideExpression
    var goal: GuideGoal = .action
    let action: GuideAction
    /// 要点モードでも案内するレッスンかどうか。
    var isEssential = true
    /// nil なら、前のレッスンが終わるとすぐに出します。
    var trigger: GuideTrigger? = nil
    /// 開店したら意味がなくなる回。開店した時点で終わりにする。
    var endsAtOpening = false
    var skipTitle = "スキップ"
    /// 「1週間進める」を使う回。ボタンは地図にしかないので、ほかの画面では地図へ戻るボタンを添える。
    var advancesFromMap: Bool { [.bidResult, .stockUp, .openStore, .weeklyReport].contains(id) }
}

// MARK: - カリキュラム

/// 「開店まで」は8週間の準備中に、「毎週の仕事」は開店から1か月で順番に（整備は、いる車がある時）、
/// 「店を育てる」はその場面が来た時に案内します。
enum GuideCurriculum {
    static let all: [GuideLesson] = [
        GuideLesson(
            id: .goals,
            chapter: .opening,
            title: "10年の目標を知る",
            speech: [
                "はじめまして。社長の秘書になりました、浜岡ナオです。開店までの準備と、開店してからの最初の1か月をご一緒します。",
                "1回進めると1週間たちます。10年、480週で会社をどこまで大きくできるかの勝負です。最初の目標は、累計25台の販売です。",
                "気をつけるのは現金です。−\(GameTuning.StoreCosts.bankruptcyOverdraft.currency)を下回る週が2週続くと倒産します。"
            ],
            objective: "目標の一覧を開いてください。",
            tip: "目標は、下の「経営」からいつでも見られます。",
            expression: .smile,
            action: .openGoals
        ),
        GuideLesson(
            id: .readMap,
            chapter: .opening,
            title: "地図の色分けを読む",
            speech: [
                "店の場所は、後から簡単には変えられません。決める前に、街の様子を地図で確かめましょう。",
                "右上の重なった紙のボタンを押すと、地図に色が付きます。青いほど低く、赤いほど高い所です。",
                "人口、客足、交通量、視認性、競合密度、土地価格の6つを、順にご案内します。「創業候補」の札の所が何色になるかを見てください。"
            ],
            objective: "地図の色分けを順に見て、空き地の周りの様子をつかんでください。",
            tip: "色分けは、後からいつでも右上のボタンで見直せます。",
            expression: .point,
            goal: .storeContracted,
            action: .startMapTour
        ),
        GuideLesson(
            id: .foundStore,
            chapter: .opening,
            title: "店を建てる空き地を選ぶ",
            speech: [
                "まず、店を建てる空き地を決めましょう。地図の「創業候補」の札が空き地です。「おすすめ候補」は、客足と賃料のつり合いがいちばん良い所です。",
                "最初は、土地を借りて小型店を建てるのが安全です。今の現金で足りるので、新しく借りる必要がありません。",
                "契約から開店までは\(GameTuning.Opening.preparationWeeks)週間かかります。その間に、残した現金で売る車を仕入れます。"
            ],
            objective: "空き地を選んで「出店計画」に進み、「借地」と「小型店」で契約してください。",
            tip: "迷ったら、右上の重なった紙のボタンで、客足、交通量、競合密度、土地価格の色を見直せます。",
            expression: .point,
            goal: .storeContracted,
            action: .focusRecommendedPlot
        ),
        GuideLesson(
            id: .research,
            chapter: .opening,
            title: "周りの人気車種と競合を知る",
            speech: [
                "契約おめでとうございます。工事の間に、店の周りを調べておきました。",
                "お客様が探している車種と、近くの競合が並べている車種をまとめてあります。最初に何を仕入れるかを、ここから決めましょう。"
            ],
            objective: "調査の結果を開いて、おすすめの車種を確かめてください。",
            tip: "調査の結果は、開店まで店舗の画面からいつでも読めます。",
            expression: .think,
            action: .openMarketSurvey,
            endsAtOpening: true
        ),
        GuideLesson(
            id: .firstBid,
            chapter: .opening,
            title: "オークションに同行する",
            speech: [
                "業者オークションに行きましょう。私もご一緒します。今週の出品から、おすすめの車を選んでおきました。",
                "見るのは「推定粗利」です。直して店頭に並べた時の値段から、落札額、諸費用、修繕費を引いた額です。ここが残る額までしか出しません。",
                "次に「上限」を決めます。上げるほど落札しやすくなりますが、粗利は減ります。上限までの間で、競り勝った額が落札額になります。"
            ],
            objective: "「仕入れ」で1台選び、上限を決めて入札してください。",
            tip: "入札には、社長の週\(GameEngine.ownerBaseWorkCapacity)工数を使います。軽とコンパクトは1工数、ほかの車は2工数です。",
            expression: .point,
            action: .openStore(panel: .auction),
            isEssential: false,
            endsAtOpening: true
        ),
        GuideLesson(
            id: .bidResult,
            chapter: .opening,
            title: "入札の結果を見る",
            speech: [
                "入札の結果は、1週間進めると出ます。落札した車は、その次の週に店へ届きます。",
                "一度に何台か入札しておくと、いくつか負けても車がそろいます。落札できた分だけ、現金が減ります。",
                "週を進めると、街の新聞「翠浜カー通信」も届きます。景気や流行の記事が載っているので、次に仕入れる車を考える材料になります。"
            ],
            objective: "地図の右下にある「1週間進める」で、1週間だけ進めてください。",
            tip: "結果は、新聞の「自社」と「仕入れ」の画面で確かめられます。",
            expression: .neutral,
            goal: .bidResolved,
            action: .openStore(panel: .auction),
            isEssential: false,
            endsAtOpening: true
        ),
        GuideLesson(
            id: .stockUp,
            chapter: .opening,
            title: "開店までに車をそろえる",
            speech: [
                "開店までに、\(GameTuning.Opening.stockTarget)台を目安にそろえましょう。負けた時は、上限を少し上げるか、別の車を狙います。出品は毎週入れ替わります。",
                "現金は使い切らないでください。開店すると、売れない月も賃料と維持費が出ていきます。\(GameTuning.Opening.reserveMonths)か月分は残しましょう。",
                "届いた車に傷みがあれば、開店までに「在庫・整備」で直せます。費用と売値の上がり方を比べて決めましょう。"
            ],
            objective: "入札と、地図の右下にある「1週間進める」をくり返して、\(GameTuning.Opening.stockTarget)台そろえてください。",
            tip: "落札に1週、入庫に1週かかります。開店の\(GameTuning.Opening.lastBidWeeks)週前までの入札が、開店に間に合います。",
            expression: .think,
            goal: .openingStockReady,
            action: .openStore(panel: .auction),
            endsAtOpening: true
        ),
        GuideLesson(
            id: .openStore,
            chapter: .opening,
            title: "開店の日まで進める",
            speech: [
                "売る車の用意ができました。もう少し仕入れてもかまいませんし、このまま開店の日まで進めることもできます。"
            ],
            objective: "準備ができたら、開店まで進めてください。",
            tip: "地図の右下にある「1週間進める」からも、開店まで進められます。",
            expression: .cheer,
            goal: .storeOpened,
            action: .advanceToOpening
        ),
        GuideLesson(
            id: .negotiate,
            chapter: .weekly,
            title: "お客様と商談する",
            speech: [
                "開店おめでとうございます。最初のお客様がいらしています。",
                "1台のもうけは、売値から仕入れ値と整備費を引いた額です。これを粗利と呼びます。値引きすると売れやすくなりますが、その分だけ粗利が減ります。",
                "社長が動けるのは週\(GameEngine.ownerBaseWorkCapacity)工数までです。商談は、軽とコンパクトが1工数、ほかの車は2工数使います。"
            ],
            objective: "お客様を1組選び、車と価格を決めて商談してください。",
            tip: "断られるのは普通のことです。結果が出れば、この回は終わりです。",
            expression: .smile,
            action: .openStore(panel: .sales),
            isEssential: false
        ),
        GuideLesson(
            id: .weeklyReport,
            chapter: .weekly,
            title: "1週間進めて新聞を読む",
            speech: [
                "地図の右下にある「1週間進める」を押すと、その週の結果をのせた新聞が届きます。会社の数字は「自社」の面にまとまっています。",
                "最初に見るのは、売れた台数と営業利益です。次に「お金の動き」で、現金が増えた理由と減った理由を確かめます。",
                "車を仕入れた週は、黒字でも現金が減ります。車が売れると戻ってきます。"
            ],
            objective: "1週間進めて、届いた新聞の「自社」の面を読んでください。",
            tip: "読み終えて新聞を閉じると、次へ進みます。",
            expression: .think,
            action: .openWeeklyReport,
            isEssential: false
        ),
        GuideLesson(
            id: .buying,
            chapter: .weekly,
            title: "お客様から車を買い取る",
            speech: [
                "売る車を切らさないように、次の車を仕入れましょう。開店したので、オークションのほかに店頭の買取も使えます。",
                "買取は、車を売りに来たお客様と値段を交渉します。会場の手数料がかからず、買えた車はすぐ在庫になります。"
            ],
            objective: "「買取」で1件価格を提示してください。売りに来た方がいない週は、「仕入れ」で1台入札してください。",
            tip: "どちらも推定の粗利が出ます。粗利が残る額までにしましょう。",
            expression: .point,
            action: .openStore(panel: .purchases),
            isEssential: false
        ),
        GuideLesson(
            id: .service,
            chapter: .weekly,
            title: "車を整備に出す",
            speech: [
                "車の状態は、外装、内装、機関の3つの点数で見ます。お客様が期待するのは80から90。仕上がりの目安は85です。",
                "故障した車は売れにくいので、売る前に直すかを決めます。整備の担当がいなくても、外注で直せます。",
                "直す前に、費用と売値の上がり方を比べましょう。費用のほうが大きい車は、直さずに業者オークションへ出す手もあります。整備中の車は売れません。"
            ],
            objective: "「在庫・整備」で状態の悪い車を選び、「基本整備」か「故障修理」に出してください。",
            tip: "費用に見合う車がなければ、スキップしてかまいません。「カスタマイズ」は専門店をめざす時に使います。",
            expression: .think,
            action: .openStore(panel: .inventory),
            isEssential: false,
            trigger: .carNeedsService
        ),
        GuideLesson(
            id: .monthlyProfit,
            chapter: .weekly,
            title: "1か月の損益を読む",
            speech: [
                "ここからは、仕入れ、整備、販売、結果の確認のくり返しです。4週目が終わると、1か月の損益が出ます。",
                "売れなくても、賃料や設備の費用は毎月出ていきます。この費用を、何台分の粗利で払えるかが、店の損益の分かれ目です。"
            ],
            objective: "4週目まで進めて、「月の損益」を読んでください。",
            tip: "ご自分の店の数字で、必要な台数を計算します。",
            expression: .think,
            action: .openProfitLossLesson
        ),
        GuideLesson(
            id: .agedStock,
            chapter: .growth,
            title: "売れ残った車を考える",
            speech: [
                "仕入れてから\(GameTuning.Guide.agedStockWeeks)週たった車があります。売れるまで、仕入れに使った現金は戻りません。",
                "手は2つです。店で値引きして売るか、業者オークションに出品するか。出品は早く現金になりますが、損が出やすくなります。"
            ],
            objective: "「在庫・整備」で長く残っている車を開き、値引きと出品の損益を見比べてください。",
            tip: "出品は、その車の画面からできます。",
            expression: .alert,
            action: .openStore(panel: .inventory),
            trigger: .agedStock
        ),
        GuideLesson(
            id: .advertising,
            chapter: .growth,
            title: "お客様を呼び込む",
            speech: [
                "社長の工数が半分以上余る週が続いています。まず、今週のお客様全員と商談できたか確かめましょう。",
                "全員と商談しても余るなら、来店が足りません。広告費を増やすとお客様が増えます。ただし、売れなくても費用は毎月かかります。"
            ],
            objective: "店舗の「経営」で、広告予算を1回変えてください。",
            tip: "増やした広告費が、増えた粗利より小さければ成功です。数週間続けて、新聞の「自社」で見比べます。",
            expression: .point,
            action: .openStore(panel: .finance),
            trigger: .idleOwner
        ),
        GuideLesson(
            id: .staffing,
            chapter: .growth,
            title: "人に任せる",
            speech: [
                "商談が続く週や、店が増えた時は、社長1人では手が回りません。販売の担当を1人雇うと、商談を任せられます。",
                "給料は、売れない週も出ていきます。1人分の給料を払えるだけのお客様と在庫があるかを、先に確かめましょう。",
                "任せる順番は、販売、仕入と整備、店長です。店長は2店目からで十分です。"
            ],
            objective: "「店員」の「採用」で、販売が得意な人を1人雇ってください。見送ってもかまいません。",
            tip: "担当に就いた人は、次に週を進めた時から自分で商談します。値引きの幅などは「任せる範囲」で変えられます。",
            expression: .think,
            goal: .salesStaffHired,
            action: .openStore(panel: .team),
            trigger: .busyOwner,
            skipTitle: "見送る"
        ),
        GuideLesson(
            id: .staffWork,
            chapter: .growth,
            title: "店員に働いてもらう",
            speech: [
                "店員は、担当を決めると働きます。次に週を進めた時から、販売は商談を、仕入は車の買い付けを、整備は傷んだ車の手入れを自分で進めます。",
                "能力は、その担当の数字を見ます。販売90の人も、仕入の担当にすると仕入の数字で働きます。担当を外すと、あなたの仕事に戻ります。",
                "仕入と整備は、会社の現金を使います。いくらまで、どこまで任せるかは「任せる範囲」で決めます。",
                "売れても売れなくても、給料は毎月かかります。働きぶりは、店員の画面の「前週」の件数で確かめましょう。売れないのは人だけでなく、お客様の数や在庫が足りないせいかもしれません。"
            ],
            objective: "「店員」で担当を確かめてから、「任せる範囲」を開いてください。",
            tip: "担当のない店員がいると、地図に「担当なし」の札が出ます。",
            expression: .point,
            action: .openStore(panel: .team),
            trigger: .hiredStaff
        ),
        GuideLesson(
            id: .growth,
            chapter: .growth,
            title: "会社の伸ばし方を選ぶ",
            speech: [
                "累計25台を達成し、黒字も続いています。店の土台ができました。",
                "ここからの伸ばし方は4つです。店を増やすか大きくする。店長に任せて何店も回す。専門店にする。固定客を増やす。",
                "どれも先にお金が出ていきます。試算で、何か月で元が取れるかを見比べましょう。"
            ],
            objective: "「成長戦略」を開いて、試算を見比べてください。",
            tip: "この後は案内なしで、地図の札と新聞、「経営」の数字を見ながら進めます。",
            expression: .cheer,
            action: .openGrowthStrategy,
            trigger: .steadyProfit
        )
    ]

    static func lesson(for id: GuideLessonID) -> GuideLesson {
        all.first(where: { $0.id == id }) ?? all[0]
    }

    static func lessons(for mode: GuideMode) -> [GuideLesson] {
        switch mode {
        case .full: all
        case .essentials: all.filter(\.isEssential)
        case .off: []
        }
    }
}

// MARK: - 進行状態

/// セーブデータへ載るガイドの進行状態。
struct GuideProgress: Codable, Equatable {
    var mode: GuideMode = .full
    /// いま案内しているレッスン。次の場面を待っている間は nil。
    var currentLessonID: GuideLessonID?
    var completedLessons: Set<GuideLessonID> = []
    /// 読み進めているふきだしのページ番号。
    var speechPage = 0
    /// 社長の工数が余った週と、足りなかった週が続いた数。
    var idleWeeks = 0
    var busyWeeks = 0

    /// 案内を使わない状態。
    static let dismissed = GuideProgress(mode: .off)

    var lessons: [GuideLesson] { GuideCurriculum.lessons(for: mode) }

    var currentLesson: GuideLesson? { currentLessonID.map { $0.lesson } }

    var stepNumber: Int {
        guard let currentLessonID,
              let index = lessons.firstIndex(where: { $0.id == currentLessonID }) else { return lessons.count }
        return index + 1
    }

    var totalSteps: Int { max(1, lessons.count) }
    var isFinished: Bool { lessons.allSatisfy { completedLessons.contains($0.id) } }

    var progress: Double {
        guard !lessons.isEmpty else { return 1 }
        return Double(completedLessons.intersection(lessons.map(\.id)).count) / Double(lessons.count)
    }

    mutating func recordOwnerWeek(remainingEffort: Int) {
        idleWeeks = remainingEffort >= GameTuning.Guide.idleOwnerEffort ? idleWeeks + 1 : 0
        busyWeeks = remainingEffort <= GameTuning.Guide.busyOwnerEffort ? busyWeeks + 1 : 0
    }
}
