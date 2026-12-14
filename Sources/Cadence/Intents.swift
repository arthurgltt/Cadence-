import AppIntents
import Foundation

// MARK: - App Intents Cadence (v23)
//
// Siri, Raccourcis, Spotlight et bouton Action passent par ces
// intents. Ils tournent dans le processus de l'app, sur le
// runtime partagé : même store, même moteur de tri local que
// l'interface. Les phrases françaises sont fournies par
// AppShortcutsProvider, sans configuration.
//
// Sans `Metadata.appintents/extract.actionsdata` dans le
// bundle, le système ne découvre aucun de ces intents — c'est
// le constat v19 de l'utilisateur (Siri : « aucune action », Raccourcis
// vide). Xcode génère ce fichier via appintentsmetadataprocessor,
// absent du SDK slim xtool : il est donc généré à la main,
// fidèle au format public, dans
// `Resources/AppIntentsMetadata/` et injecté dans l'IPA par
// `Tools/inject-appintents.py`. Toute modification d'intent
// ici (titre, paramètre, phrase, icône) doit être répercutée
// dans ce script, qui valide la cohérence de ses métadonnées.
// Et le numéro de build doit changer à chaque livraison :
// le démon Raccourcis met le catalogue en cache par version,
// réinstaller la même version peut servir l'ancien catalogue.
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
/// Les brouillons et notes n'en font pas partie : ce ne sont
/// pas des échéances, et « terminer » un brouillon n'a pas de
/// sens. Leur annotation à l'écran ne se résoudra simplement
/// pas en entité.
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
        // La date dans le sous-titre aide Siri et Raccourcis à
        // désambiguïser deux tâches du même nom.
        let subtitle: String
        if let date {
            subtitle = "\(kindLabel) · \(AIService.longDay(date))"
        } else {
            subtitle = kindLabel
        }
        return DisplayRepresentation(
            title: "\(title)",
            subtitle: "\(subtitle)",
            image: .init(
                systemName: isDone ? "checkmark.circle.fill" : "circle"
            )
        )
    }
}

struct CadenceTaskQuery: EntityQuery, EntityStringQuery, Sendable {
    /// Tâches et rendez-vous connus du système, dans l'ordre
    /// des échéances, sans date en dernier.
    @MainActor
    private func candidates(
        statuses: Set<ItemStatus>
    ) -> [ActionItem] {
        CadenceRuntime.shared.store.data.items
            .filter {
                ($0.kind == .task || $0.kind == .event)
                    && statuses.contains($0.status)
            }
            .sorted {
                ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture)
            }
    }

    func entities(for identifiers: [UUID]) async throws -> [CadenceTaskEntity] {
        await MainActor.run {
            // Résolution par identifiant : inclure l'attente de
            // validation, une carte annotée à l'écran doit se
            // résoudre même pas encore rangée. L'ordre demandé
            // est respecté.
            let pool = candidates(statuses: [.pending, .accepted, .done])
            return identifiers.compactMap { identifier in
                pool.first { $0.id == identifier }
                    .map(CadenceTaskEntity.init)
            }
        }
    }

    func entities(matching string: String) async throws -> [CadenceTaskEntity] {
        await MainActor.run {
            candidates(statuses: [.accepted])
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
            candidates(statuses: [.accepted])
                .prefix(12)
                .map(CadenceTaskEntity.init)
        }
    }
}

// MARK: Capturer en vrac

struct CaptureNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Capturer dans Cadence"
    static let description = IntentDescription(
        "Déchargez une pensée en vrac : Cadence la trie sur l'appareil en tâches, événements, notes, idées et listes.",
        categoryName: "Capture",
        searchKeywords: ["note", "capture", "tâche", "organiser", "rappel"]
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
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let message = "Dites-moi ce que je dois organiser."
            return .result(
                value: message,
                dialog: IntentDialog(stringLiteral: message)
            )
        }
        let items = await CadenceRuntime.shared.engine
            .submitAndWait(text: trimmed, source: .text)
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
        categoryName: "Consultation",
        searchKeywords: ["échéance", "prochain", "rendez-vous"]
    )
    static let openAppWhenRun = false

    static var parameterSummary: some ParameterSummary {
        Summary("Prochaine échéance dans Cadence")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let store = CadenceRuntime.shared.store
        let now = Date()
        // La vraie prochaine échéance : datée et encore à venir,
        // aujourd'hui compris — pas seulement demain et après.
        let nextDated = store.acceptedItems
            .filter { item in
                guard item.kind == .task || item.kind == .event,
                      let date = item.date
                else { return false }
                return item.hasTime
                    ? date >= now
                    : date >= Calendar.current.startOfDay(for: now)
            }
            .min { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        let message: String
        if let next = nextDated, let date = next.date {
            message = "Prochaine échéance : \(next.title), "
                + AIService.longDay(date)
                + (next.hasTime
                    ? " à \(date.formatted(date: .omitted, time: .shortened))"
                    : "")
                + "."
        } else if let first = store.todayItems.first {
            message = "Rien de daté à venir. À faire aujourd'hui : \(first.title)."
        } else {
            message = "Aucune échéance à venir. Journée dégagée."
        }
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct TodaySummaryIntent: AppIntent {
    static let title: LocalizedStringResource = "Résumé du jour"
    static let description = IntentDescription(
        "Le brief du jour de Cadence : les échéances du jour, comme en haut de la page Notes.",
        categoryName: "Consultation",
        searchKeywords: ["résumé", "jour", "brief", "aujourd'hui"]
    )
    static let openAppWhenRun = false

    static var parameterSummary: some ParameterSummary {
        Summary("Résumé du jour dans Cadence")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let brief = CadenceRuntime.shared.store.brief
        let message = brief.isEmpty
            ? "Rien de prévu aujourd'hui. Journée dégagée."
            : brief
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

// MARK: Terminer une tâche

struct CompleteTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Terminer une tâche"
    static let description = IntentDescription(
        "Marque une tâche Cadence comme terminée ; elle vit ensuite dans les Notes, section Terminées.",
        categoryName: "Tâches",
        searchKeywords: ["terminer", "cocher", "fait"]
    )
    static let openAppWhenRun = false

    @Parameter(title: "Tâche", requestValueDialog: "Quelle tâche terminer ?")
    var task: CadenceTaskEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Terminer \(\.$task) dans Cadence")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = CadenceRuntime.shared.store
        guard let item = store.data.items.first(where: { $0.id == task.id }) else {
            let message = "Je ne retrouve pas cette tâche dans Cadence."
            return .result(dialog: IntentDialog(stringLiteral: message))
        }
        guard item.kind == .task || item.kind == .event else {
            let message = "« \(item.title) » n'est pas une tâche à terminer."
            return .result(dialog: IntentDialog(stringLiteral: message))
        }
        if item.status == .done {
            let message = "« \(item.title) » est déjà terminée."
            return .result(dialog: IntentDialog(stringLiteral: message))
        }
        guard item.status == .accepted || item.status == .pending else {
            let message = "« \(item.title) » n'est pas encore rangée dans Cadence."
            return .result(dialog: IntentDialog(stringLiteral: message))
        }
        store.setStatus(.done, for: item)
        store.showCompletionToast(for: item)
        let message = "Terminé : \(item.title)."
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

// MARK: Ouvrir un écran

/// Les deux pages de Cadence (v23). Le runtime garde ses
/// destinations historiques : Écrire passe par `.capture(.write)`,
/// Notes par `.library` — la racine traduit en pages.
enum CadenceDestination: String, AppEnum, Sendable {
    case write
    case notes

    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Page Cadence"
    )
    static let caseDisplayRepresentations: [CadenceDestination: DisplayRepresentation] = [
        .write: "Jour",
        .notes: "Notes",
    ]

    var runtimeDestination: CadenceRuntime.Destination {
        switch self {
        case .write: .today
        case .notes: .library
        }
    }
}

struct OpenCadenceIntent: AppIntent {
    static let title: LocalizedStringResource = "Ouvrir Cadence"
    static let description = IntentDescription(
        "Ouvre Cadence sur la page Jour ou sur la page Notes.",
        categoryName: "Navigation",
        searchKeywords: ["ouvrir", "écrire", "notes"]
    )
    static let openAppWhenRun = true

    @Parameter(title: "Page", default: .notes)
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

/// Ouvrir directement la page Écrire. Intent séparé, sans
/// paramètre : une phrase Siri ne peut pas régler l'énumération
/// d'OpenCadenceIntent — exactement le genre de « ça ne marche
/// pas » qui casse la confiance en Siri.
struct OpenCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Écrire dans Cadence"
    static let description = IntentDescription(
        "Ouvre Cadence directement sur la page Écrire, curseur actif.",
        categoryName: "Capture",
        searchKeywords: ["écrire", "capture", "nouvelle", "note"]
    )
    static let openAppWhenRun = true

    static var parameterSummary: some ParameterSummary {
        Summary("Écrire dans Cadence")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        CadenceRuntime.shared.request(.capture(nil))
        return .result()
    }
}

// MARK: Phrases Siri et Raccourcis, sans configuration
//
// Chaque phrase contient le nom de l'app, exigé par le
// système. Pour les paramètres libres (texte, tâche), une
// phrase place le paramètre en fin d'énoncé — c'est la forme
// que Siri reconnaît le plus sûrement en français.
// Miroir exact dans Tools/inject-appintents.py.

struct CadenceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CaptureNoteIntent(),
            phrases: [
                "Note \(\.$text) dans \(.applicationName)",
                "Capture \(\.$text) dans \(.applicationName)",
                "Dans \(.applicationName), note \(\.$text)",
                "Ajoute \(\.$text) à \(.applicationName)",
            ],
            shortTitle: "Capturer",
            systemImageName: "square.and.pencil"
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
                "Dans \(.applicationName), termine \(\.$task)",
                "Marque \(\.$task) comme terminée dans \(.applicationName)",
            ],
            shortTitle: "Terminer une tâche",
            systemImageName: "checkmark.circle.fill"
        )
        AppShortcut(
            intent: OpenCaptureIntent(),
            phrases: [
                "Écrire dans \(.applicationName)",
                "Nouvelle note \(.applicationName)",
                "Nouvelle capture \(.applicationName)",
            ],
            shortTitle: "Écrire",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: OpenCadenceIntent(),
            phrases: [
                "Ouvre \(.applicationName)",
                "Ouvre \(\.$destination) dans \(.applicationName)",
            ],
            shortTitle: "Ouvrir Cadence",
            systemImageName: "house.fill"
        )
    }

    /// Tuile Raccourcis : le système n'offre aucun gris pur,
    /// grayBlue est la teinte la moins colorée disponible.
    static var shortcutTileColor: ShortcutTileColor { .grayBlue }
}
