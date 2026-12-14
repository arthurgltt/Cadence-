import AppIntents
import Foundation

// MARK: - App Intents Cadence (v20)
//
// Siri, Raccourcis, Spotlight et bouton Action passent par ces
// intents. Ils tournent dans le processus de l'app, sur le
// runtime partagé : même store, même moteur de tri local que
// l'interface. Les phrases françaises sont fournies par
// AppShortcutsProvider, sans configuration.
//
// v20 : sans `Metadata.appintents/extract.actionsdata` dans le
// bundle, le système ne découvre aucun de ces intents — c'est
// le constat v19 de l'utilisateur (Siri : « aucune action », Raccourcis
// vide). Xcode génère ce fichier via appintentsmetadataprocessor,
// absent du SDK slim xtool : il est donc généré à la main,
// fidèle au format public, dans
// `Resources/AppIntentsMetadata/` et injecté dans l'IPA par
// `Tools/inject-appintents.py`. Toute modification d'intent
// ici doit être répercutée dans ces métadonnées.
//
// Les app schemas
// Siri AI iOS 27 (@AppIntent(schema: .notes.createNote))
// exigent le plugin de macros AppIntentsMacros, absent du SDK
// Darwin « slim » d'xtool vérifié le 2026-12-14 : la tentative
// a échoué à la compilation (entité non conforme), le fichier
// schéma a donc été retiré plutôt que livré cassé. Piste :
// SDK complet ou mise à jour xtool incluant le plugin. En
// attendant, Siri AI utilise ces intents et leurs phrases.

// MARK: Entité tâche

/// Une tâche ou un rendez-vous tel que le système le voit :
/// Siri peut la nommer, Raccourcis la chaîner, Spotlight la
/// retrouver, et l'écran l'annote (appEntityIdentifier).
struct CadenceTaskEntity: AppEntity, Identifiable, Sendable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Tâche Cadence"
    )
    static let defaultQuery = CadenceTaskQuery()

    var id: UUID
    @Property(title: "Titre") var title: String
    @Property(title: "Nature") var kindLabel: String
    @Property(title: "Échéance") var date: Date?
    @Property(title: "Terminée") var isDone: Bool

    init(item: ActionItem) {
        id = item.id
        title = item.title
        kindLabel = item.kind.label
        date = item.date
        isDone = item.status == .done
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: "\(kindLabel)",
            image: .init(systemName: isDone ? "checkmark.circle.fill" : "circle")
        )
    }
}

struct CadenceTaskQuery: EntityQuery, EntityStringQuery, Sendable {
    @MainActor
    private var candidates: [ActionItem] {
        CadenceRuntime.shared.store.data.items
            .filter { $0.status == .accepted || $0.status == .done }
            .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    func entities(for identifiers: [UUID]) async throws -> [CadenceTaskEntity] {
        await MainActor.run {
            candidates
                .filter { identifiers.contains($0.id) }
                .map(CadenceTaskEntity.init)
        }
    }

    func entities(matching string: String) async throws -> [CadenceTaskEntity] {
        await MainActor.run {
            candidates
                .filter {
                    string.isEmpty
                        || $0.title.localizedStandardContains(string)
                }
                .prefix(20)
                .map(CadenceTaskEntity.init)
        }
    }

    func suggestedEntities() async throws -> [CadenceTaskEntity] {
        await MainActor.run {
            candidates
                .filter { $0.status == .accepted }
                .prefix(12)
                .map(CadenceTaskEntity.init)
        }
    }
}

// MARK: Capturer en vrac

struct CaptureNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Capturer dans Cadence"
    static let description = IntentDescription(
        "Déchargez une pensée en vrac : Cadence la trie sur l'appareil en tâches, rendez-vous, brouillons et notes datés.",
        categoryName: "Capture"
    )
    static let openAppWhenRun = false

    @Parameter(
        title: "Note en vrac",
        description: "Ce que Cadence doit organiser, par exemple « réviser l'histoire pour jeudi et appeler le dentiste demain ».",
        requestValueDialog: "Que dois-je organiser ?"
    )
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Capturer \(\.$text) dans Cadence")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let items = await CadenceRuntime.shared.engine
            .submitAndWait(text: text, source: .text)
        let message: String
        if items.isEmpty {
            message = "Je n'ai rien pu organiser à partir de ça."
        } else if items.count == 1, let first = items.first {
            message = "C'est rangé : \(first.title)"
                + dateSuffix(first) + "."
        } else {
            let titles = items.prefix(3).map(\.title).joined(separator: ", ")
            message = "C'est rangé : \(items.count) éléments — \(titles)."
        }
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }

    private func dateSuffix(_ item: ActionItem) -> String {
        guard let date = item.date else { return "" }
        return ", \(AIService.longDay(date))"
            + (item.hasTime
                ? " à \(date.formatted(date: .omitted, time: .shortened))"
                : "")
    }
}

// MARK: Prochaine échéance et résumé du jour

struct NextDeadlineIntent: AppIntent {
    static let title: LocalizedStringResource = "Prochaine échéance"
    static let description = IntentDescription(
        "La prochaine tâche ou le prochain rendez-vous daté dans Cadence.",
        categoryName: "Consultation"
    )
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let store = CadenceRuntime.shared.store
        let message: String
        if let next = store.upcomingItems.first, let date = next.date {
            message = "Prochaine échéance : \(next.title), "
                + AIService.longDay(date)
                + (next.hasTime
                    ? " à \(date.formatted(date: .omitted, time: .shortened))"
                    : "")
                + "."
        } else if let first = store.todayItems.first {
            message = "Rien après aujourd'hui. À faire aujourd'hui : \(first.title)."
        } else {
            message = "Aucune échéance à venir. Journée dégagée."
        }
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct TodaySummaryIntent: AppIntent {
    static let title: LocalizedStringResource = "Résumé du jour"
    static let description = IntentDescription(
        "Le brief du jour de Cadence, le même que sur l'écran Aujourd'hui.",
        categoryName: "Consultation"
    )
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let brief = CadenceRuntime.shared.store.brief
        return .result(value: brief, dialog: IntentDialog(stringLiteral: brief))
    }
}

// MARK: Terminer une tâche

struct CompleteTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Terminer une tâche"
    static let description = IntentDescription(
        "Marque une tâche Cadence comme terminée ; elle vit ensuite dans l'Archive.",
        categoryName: "Tâches"
    )
    static let openAppWhenRun = false

    @Parameter(title: "Tâche", requestValueDialog: "Quelle tâche terminer ?")
    var task: CadenceTaskEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Terminer \(\.$task)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = CadenceRuntime.shared.store
        guard let item = store.data.items.first(where: { $0.id == task.id }) else {
            let message = "Je ne retrouve pas cette tâche dans Cadence."
            return .result(dialog: IntentDialog(stringLiteral: message))
        }
        if item.status == .done {
            let message = "« \(item.title) » est déjà terminée."
            return .result(dialog: IntentDialog(stringLiteral: message))
        }
        store.setStatus(.done, for: item)
        store.showCompletionToast(for: item)
        let message = "Terminé : \(item.title)."
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

// MARK: Ouvrir un écran

enum CadenceDestination: String, AppEnum, Sendable {
    case today
    case archive
    case capture

    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Écran Cadence"
    )
    static let caseDisplayRepresentations: [CadenceDestination: DisplayRepresentation] = [
        .today: "Aujourd'hui",
        .archive: "Archive",
        .capture: "Nouvelle capture",
    ]

    var runtimeDestination: CadenceRuntime.Destination {
        switch self {
        case .today: .today
        case .archive: .archive
        case .capture: .capture(nil)
        }
    }
}

struct OpenCadenceIntent: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir Cadence"
    static let description = IntentDescription(
        "Ouvre Cadence sur Aujourd'hui, l'Archive ou une nouvelle capture.",
        categoryName: "Navigation"
    )
    static let openAppWhenRun = true

    @Parameter(title: "Écran", default: .today)
    var destination: CadenceDestination

    static var parameterSummary: some ParameterSummary {
        Summary("Ouvrir \(\.$destination) dans Cadence")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        CadenceRuntime.shared.request(destination.runtimeDestination)
        return .result()
    }
}

// MARK: Phrases Siri et Raccourcis, sans configuration

struct CadenceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CaptureNoteIntent(),
            phrases: [
                "Note \(\.$text) dans \(.applicationName)",
                "Capture \(\.$text) dans \(.applicationName)",
                "Organise \(\.$text) avec \(.applicationName)",
                "Ajoute \(\.$text) à \(.applicationName)",
            ],
            shortTitle: "Capturer",
            systemImageName: "plus.circle.fill"
        )
        AppShortcut(
            intent: NextDeadlineIntent(),
            phrases: [
                "Quelle est ma prochaine échéance dans \(.applicationName)",
                "Prochaine échéance \(.applicationName)",
                "Qu'est-ce qui arrive dans \(.applicationName)",
            ],
            shortTitle: "Prochaine échéance",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: TodaySummaryIntent(),
            phrases: [
                "Résumé du jour \(.applicationName)",
                "Qu'ai-je à faire aujourd'hui dans \(.applicationName)",
                "Mon brief \(.applicationName)",
            ],
            shortTitle: "Résumé du jour",
            systemImageName: "sun.max.fill"
        )
        AppShortcut(
            intent: CompleteTaskIntent(),
            phrases: [
                "Termine \(\.$task) dans \(.applicationName)",
                "Marque \(\.$task) comme terminée dans \(.applicationName)",
            ],
            shortTitle: "Terminer une tâche",
            systemImageName: "checkmark.circle.fill"
        )
        AppShortcut(
            intent: OpenCadenceIntent(),
            phrases: [
                "Ouvre \(.applicationName)",
                "Nouvelle capture \(.applicationName)",
            ],
            shortTitle: "Ouvrir Cadence",
            systemImageName: "sparkles"
        )
    }

    static var shortcutTileColor: ShortcutTileColor { .yellow }
}
