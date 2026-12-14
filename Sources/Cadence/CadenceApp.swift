import AppIntents
import SwiftUI

@main
struct CadenceApp: App {
    init() {
        // v20 : les métadonnées App Intents sont désormais
        // embarquées (Metadata.appintents) ; ce rappel défensif
        // force le système à relire les phrases Siri à chaque
        // lancement, au cas où son catalogue serait en cache
        // d'une version précédente sans métadonnées.
        CadenceShortcuts.updateAppShortcutParameters()
    }
    // v19 : runtime partagé avec les App Intents (Siri,
    // Raccourcis) — un seul store, un seul moteur de tri.
    private let runtime = CadenceRuntime.shared
    @State private var disintegration = DisintegrationCoordinator()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(runtime.store)
                .environment(runtime.modelManager)
                .environment(runtime.engine)
                .environment(runtime)
                .environment(disintegration)
        }
    }
}
