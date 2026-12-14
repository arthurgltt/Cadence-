import Foundation
import Observation

/// Runtime unique de Cadence (v19) : l'interface, les App Intents
/// (Siri, Raccourcis, Spotlight) et les liens profonds du widget
/// partagent exactement le même store et le même moteur de tri.
/// Sans cela, un intent exécuté app ouverte écrirait dans un
/// second store et les deux se marcheraient dessus.
@MainActor
@Observable
final class CadenceRuntime {
    static let shared = CadenceRuntime()

    let store: AppStore
    let modelManager: ModelManager
    let engine: CaptureEngine

    /// Destination demandée de l'extérieur (intent d'ouverture,
    /// lien du widget). La vue racine la consomme dès qu'elle
    /// est montée, y compris au lancement à froid.
    enum Destination: Equatable, Sendable {
        case today
        case archive
        /// Capture, éventuellement dans un mode précis
        /// (boutons Écrire/Dicter/Photo du widget, v20).
        case capture(CaptureMode?)
    }
    var pendingDestination: Destination?

    private init() {
        let store = AppStore()
        let modelManager = ModelManager()
        self.store = store
        self.modelManager = modelManager
        self.engine = CaptureEngine(store: store, modelManager: modelManager)
    }

    func request(_ destination: Destination) {
        pendingDestination = destination
    }
}
