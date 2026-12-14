// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Cadence",
    platforms: [
        // iOS 26 minimum : Liquid Glass natif, API Tab moderne.
        // Appareil cible : iPhone 16e sous iOS 27.2.1.
        // Les app schemas Siri AI (iOS 27) sont gardés par
        // @available : rien ne casse sur iOS 26.
        .iOS(.v26),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "Cadence",
            targets: ["Cadence"]
        ),
        // v19 : extension widget (petit/moyen, écran verrouillé,
        // contrôle Centre de l'iPhone). Déclarée dans xtool.yml.
        .library(
            name: "CadenceWidget",
            targets: ["CadenceWidget"]
        ),
    ],
    targets: [
        // llama.cpp officiel (ggml-org), XCFramework précompilé de la release
        // b12977 : slice ios-arm64 avec backend Metal (shaders embarqués).
        // Épinglé par checksum pour un build reproductible.
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b12977/llama-b12977-xcframework.zip",
            checksum: "d67f2446d7ba353cd7145f4fc5ff36f1b92698334ee1fefed81de4bacfbad322"
        ),
        // v19 : instantané partagé app ↔ widget via App Group.
        // Aucune dépendance lourde : le widget reste léger.
        .target(
            name: "CadenceShared"
        ),
        .target(
            name: "Cadence",
            dependencies: ["llama", "CadenceShared"]
        ),
        .target(
            name: "CadenceWidget",
            dependencies: ["CadenceShared"],
            linkerSettings: [
                // Sans ceci, le stub d'extension xtool ne
                // référence aucun symbole du widget et le
                // lieur livre un appex vide.
                .unsafeFlags(["-Xlinker", "-all_load"]),
            ]
        ),
    ]
)
