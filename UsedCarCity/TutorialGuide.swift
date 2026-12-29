import Foundation

// MARK: - ガイドキャラクター

/// プレイヤーに経営を教える案内役。見た目と語り口だけを持つ軽量な定義で、
/// 進行状態は `GuideProgress` が保持します。
struct GuideCharacter {
    let name: String
    let shortName: String
    let role: String
    let tagline: String

    static let nao = GuideCharacter(
        name: "浜岡 ナオ",
        shortName: "ナオ",
        role: "翠浜商工会 中古車部会アドバイザー",
        tagline: "元・全国チェーンの店長。毎週の仕事と数字の読み方をお手伝いします。"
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
    /// 12回すべてを案内する初心者向けモード。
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
        case .full: "初めての方向け。最初の1か月で、仕入れ、整備、販売、週報の流れを一緒に練習します。"
        case .essentials: "開店と月の損益、その後の経営判断だけを案内します。毎週の仕事の練習は省きます。"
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
        case .opening: "開業まで"
        case .weekly: "毎週の仕事"
        case .growth: "店を育てる"
        }
    }
}

/// 案内する順に並べます。
enum GuideLessonID: String, Codable, CaseIterable, Identifiable {
    case goals
    case foundStore
    case firstCars
    case negotiate
    case weeklyReport
    case buying
    case service
    case monthlyProfit
    case agedStock
    case advertising
    case staffing
    case growth

    var id: String { rawValue }
    var lesson: GuideLesson { GuideCurriculum.lesson(for: self) }
}

/// レッスンの達成条件。
enum GuideGoal {
    /// 画面を見た、入札したなど、プレイヤーの操作。`recordGuide` で伝えます。
    case action
    case storeOpened
    case inventoryStocked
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
    /// 最初の目標を達成し、黒字の月が続いた。
    case steadyProfit
}

/// ガイドカードから提供する誘導ボタン。
enum GuideAction: Equatable {
    case openGoals
    case focusRecommendedPlot
    case openStore(panel: GuideStorePanel)
    case openWeeklyReport
    case openProfitLossLesson
    case openGrowthStrategy

    var title: String {
        switch self {
        case .openGoals: "目標の一覧を開く"
        case .focusRecommendedPlot: "おすすめ候補を見る"
        case .openStore(panel: .store): "店舗を開く"
        case .openStore(panel: .sales): "店舗の「販売」を開く"
        case .openStore(panel: .auction): "店舗の「仕入れ」を開く"
        case .openStore(panel: .inventory): "店舗の「在庫・整備」を開く"
        case .openStore(panel: .team): "店舗の「店員」を開く"
        case .openStore(panel: .finance): "店舗の「経営」を開く"
        case .openWeeklyReport: "週間レポートを開く"
        case .openProfitLossLesson: "月の損益を開く"
        case .openGrowthStrategy: "成長戦略を開く"
        }
    }

    var icon: String {
        switch self {
        case .openGoals: "flag.checkered"
        case .focusRecommendedPlot: "scope"
        case .openStore: "storefront.fill"
        case .openWeeklyReport: "doc.text.fill"
        case .openProfitLossLesson: "yensign.circle.fill"
        case .openGrowthStrategy: "chart.line.uptrend.xyaxis"
        }
    }
}

/// 店舗画面の移動先。`StoreCommandCenterView` の各画面へ誘導するために使います。
enum GuideStorePanel: Equatable {
    case store
    case sales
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
    var skipTitle = "スキップ"
}

// MARK: - カリキュラム

/// 1〜8回は最初の1か月で順番に（7回は整備のいる車がある時）、9〜12回はその場面が来た時に案内します。
enum GuideCurriculum {
    static let all: [GuideLesson] = [
        GuideLesson(
            id: .goals,
            chapter: .opening,
            title: "10年の目標を知る",
            speech: [
                "はじめまして。翠浜商工会の浜岡ナオです。最初の1か月、店の仕事をご一緒します。",
                "1回進めると1週間たちます。10年、480週で会社をどこまで大きくできるかの勝負です。最初の目標は、累計25台の販売です。",
                "気をつけるのは現金です。−\(GameTuning.StoreCosts.bankruptcyOverdraft.currency)を下回る週が2週続くと倒産します。"
            ],
            objective: "目標の一覧を開いてください。",
            tip: "目標は、下の「経営」からいつでも見られます。",
            expression: .smile,
            action: .openGoals
        ),
        GuideLesson(
            id: .foundStore,
            chapter: .opening,
            title: "最初の店を開く",
            speech: [
                "店を開く場所を決めましょう。地図の「おすすめ候補」の札が、客足と賃料のつり合いがいちばん良い区画です。",
                "最初は、借地に小型店を建てるのが安全です。今の現金で足りるので、新しく借りる必要がありません。残した現金は、車の仕入れに使います。"
            ],
            objective: "区画を選んで「出店計画」に進み、「借地」と「小型店」で契約してください。",
            tip: "ほかの区画も見たいときは、右上の重なった紙のボタンで「客足・需要」「競合密度」「土地価格」の3つを見比べます。",
            expression: .point,
            goal: .storeOpened,
            action: .focusRecommendedPlot
        ),
        GuideLesson(
            id: .firstCars,
            chapter: .opening,
            title: "最初の3台を仕入れる",
            speech: [
                "開店おめでとうございます。次は売る車です。",
                "1台のもうけは、売値から仕入れ値と整備費を引いた額です。これを粗利と呼びます。高く売るより先に、安く仕入れることを考えましょう。"
            ],
            objective: "「最初の3台を選ぶ」で、需要の高い車種を3台仕入れてください。",
            expression: .smile,
            goal: .inventoryStocked,
            action: .openStore(panel: .store)
        ),
        GuideLesson(
            id: .negotiate,
            chapter: .opening,
            title: "お客様と商談する",
            speech: [
                "今週のお客様に車を勧めましょう。値引きすると売れやすくなりますが、その分だけ粗利が減ります。",
                "社長が動けるのは週20工数までです。商談は、軽とコンパクトが1工数、ほかの車は2工数使います。"
            ],
            objective: "お客様を1組選び、車と価格を決めて商談してください。",
            tip: "断られるのは普通のことです。結果が出れば、この回は終わりです。",
            expression: .neutral,
            action: .openStore(panel: .sales),
            isEssential: false
        ),
        GuideLesson(
            id: .weeklyReport,
            chapter: .weekly,
            title: "1週間進めて週報を読む",
            speech: [
                "右下の「1週間進める」を押すと、その週の結果が週間レポートで届きます。",
                "最初に見るのは、売れた台数と営業利益です。次に「お金の動き」で、現金が増えた理由と減った理由を確かめます。",
                "車を仕入れた週は、黒字でも現金が減ります。車が売れると戻ってきます。"
            ],
            objective: "1週間進めて、届いた週間レポートを読んでください。",
            tip: "読み終えてレポートを閉じると、次へ進みます。",
            expression: .think,
            action: .openWeeklyReport,
            isEssential: false
        ),
        GuideLesson(
            id: .buying,
            chapter: .weekly,
            title: "次の車を仕入れる",
            speech: [
                "売る車を切らさないように、次の車を仕入れましょう。仕入れ方は2つです。",
                "業者オークションは、上限の額を決めて入札します。車を選べますが、手数料がかかり、落札した車が届くのは翌週です。",
                "店頭の買取は、売りに来たお客様と値段を交渉します。買えた車は、すぐ在庫になります。"
            ],
            objective: "「仕入れ」で1台入札するか、「買取」で1件価格を提示してください。",
            tip: "どちらも推定の粗利が出ます。粗利が残る額までにしましょう。",
            expression: .point,
            action: .openStore(panel: .auction),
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
                "ここからは、仕入れ、整備、販売、週報のくり返しです。4週目が終わると、1か月の損益が出ます。",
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
            tip: "増やした広告費が、増えた粗利より小さければ成功です。数週間続けて週報で見比べます。",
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
                "任せる順番は、販売、仕入と整備、店長です。仕入だけを任せると、故障した車がたまります。店長は2店目からで十分です。"
            ],
            objective: "「店員」の「採用」で1人雇い、担当を「販売」にしてください。見送ってもかまいません。",
            tip: "採用したら、店舗の「経営」で販売を「社員運用」にすると、自動で商談します。",
            expression: .think,
            goal: .salesStaffHired,
            action: .openStore(panel: .team),
            trigger: .busyOwner,
            skipTitle: "見送る"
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
            tip: "この後は、店舗の画面で「次にすること」を1つずつお勧めします。",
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
