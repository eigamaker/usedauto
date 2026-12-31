// swift-tools-version: 6.0
import PackageDescription

// ゲームの計算だけを、画面とシミュレータなしで Mac 上でビルドするためのもの。
// アプリは今までどおり UsedCarCity.xcodeproj でビルドし、このパッケージは使わない。
// 計算側のファイルを増やしたら、下の sources にも足す。
let package = Package(
    name: "UsedCarCity",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "UsedCarCity",
            path: "UsedCarCity",
            exclude: ["Art.scnassets", "Assets.xcassets"],
            sources: [
                "CityAssetCatalog.swift",
                "GameEngine.swift",
                "GameTuning.swift",
                "GameEngine+Forecasts.swift",
                "GameEngine+Pricing.swift",
                "GameEngine+Economy.swift",
                "GameEngine+Finance.swift",
                "GameEngine+Sales.swift",
                "GameEngine+Procurement.swift",
                "GameEngine+Auctions.swift",
                "GameEngine+Workshop.swift",
                "GameEngine+Staff.swift",
                "GameEngine+Stores.swift",
                "GameEngine+Competitors.swift",
                "GameEngine+News.swift",
                "GameEngine+Frozen.swift",
                "GameEngine+Week.swift",
                "GameEngine+Vehicles.swift",
                "GameEngine+Opening.swift",
                "GameEngine+Measures.swift",
                "GameEngine+Delegation.swift",
                "GameEngine+Proposals.swift",
                "GameEngine+Signboard.swift",
                "GridMapModels.swift",
                "Models.swift",
                "SuihamaCityMap.swift",
                "TutorialGuide.swift"
            ]
        ),
        .testTarget(
            name: "UsedCarCityTests",
            dependencies: ["UsedCarCity"],
            path: "UsedCarCityTests",
            // 画面側の型と SceneKit を使うので、シミュレータのテストだけで動かす。
            exclude: ["GridMapTests.swift"]
        )
    ],
    swiftLanguageModes: [.v6]
)
