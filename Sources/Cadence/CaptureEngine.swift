import Foundation
import Observation

/// Cœur de Cadence : friction zéro, organisation en essaim (v6).
///
/// 1. L'envoi crée des fragments provisoires nettoyés (analyse locale
///    instantanée) qui vivent dans l'essaim du coin supérieur droit,
///    sans aucun texte affiché — ils n'entrent jamais dans les listes
///    sous leur forme brute.
/// 2. Le modèle organise en arrière-plan, dans une file séquentielle.
///    Les phases affichées sont les états réels de la file :
///    Lecture → Découpage → Rangement → Atterrissage.
/// 3. À la fin (succès, échec ou timeout), les cartes se **déposent**
///    reformulées et prêtes, avec annulation en un geste.
@MainActor
@Observable
final class CaptureEngine {
    private let store: AppStore
    private let modelManager: ModelManager

    /// Phase réelle du traitement d'une capture.
    enum Phase: Int, Comparable, Sendable {
        case lecture = 0     // note reçue, désintégration en cours
        case decoupage = 1   // fragments détectés, en lévitation
        case rangement = 2   // le modèle organise
        case atterrissage = 3 // les cartes se déposent

        var label: String {
            switch self {
            case .lecture: "Lecture"
            case .decoupage: "Découpage"
            case .rangement: "Rangement"
            case .atterrissage: "Rangement"
            }
        }

        static func < (lhs: Phase, rhs: Phase) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// Un fragment en lévitation : étiquette propre, jamais de scorie.
    struct Fragment: Identifiable, Equatable, Sendable {
        let id: UUID
        var label: String
        var meta: String?
    }

    /// Une capture en cours d'organisation, visible en essaim.
    struct ReasoningSession: Identifiable, Equatable {
        let id: UUID // captureID
        var fragments: [Fragment]
        var phase: Phase
        var phaseChangedAt: Date
        var originTab: Int
        var startedAt: Date
    }

    /// Sessions en cours, de la plus ancienne à la plus récente.
    private(set) var sessions: [ReasoningSession] = []
    var isProcessing: Bool { !sessions.isEmpty }
    /// La session affichée est celle que le modèle traite (la première),
    /// pas celle qui attend son tour dans la file.
    var primarySession: ReasoningSession? { sessions.first }
    /// Nombre total de fragments en organisation (sous-essaims).
    var totalFragments: Int {
        sessions.reduce(0) { $0 + $1.fragments.count }
    }

    /// Cartes qui viennent de se déposer (matérialisation + haptique,
    /// pilotées par la vue racine qui possède le coordinateur).
    private(set) var landingIDs: [UUID] = []
    private(set) var landingToken = 0
    /// Capture dont les cartes viennent de se déposer (v27) :
    /// la scène de glyphes attend ce signal précis, pas un autre.
    private(set) var landingCaptureID: UUID?
    /// Onglet d'où la capture est partie : la recomposition vise ses
    /// cartes là, ou attend proprement dans le nid si l'utilisateur
    /// est ailleurs.
    private(set) var landingOriginTab = 0

    /// Onglet courant, tenu à jour par la vue racine : l'essaim vit
    /// dans le coin, visible partout ; la recomposition sait d'où la
    /// capture est partie.
    var currentTab = 0

    private var chain: Task<Void, Never>?

    /// Diagnostic du dernier tri (v10, raison ajoutée en v11),
    /// visible en Réglages : durée réelle, moteur utilisé, repli
    /// ou non, et raison du repli en français simple (vide si un
    /// modèle a réussi). Persisté pour rester lisible après
    /// relance de l'app.
    struct LastSort: Equatable, Sendable {
        var date: Date
        var seconds: Double
        var engine: String
        var usedFallback: Bool
        var cardCount: Int
        var reason: String = ""
    }
    private(set) var lastSort: LastSort?

    /// Plafond absolu côté CaptureEngine, en plus de l'échéance
    /// interne d'AIService (7,5 s en v11) : même si l'extraction
    /// avait un bug, les cartes se déposent. Jamais de « Cadence
    /// trie » éternel.
    private static let hardDeadlineSeconds: Double = 8
    /// Durée minimale de lévitation : pas de flash si le modèle est rapide.
    private static let minimumFloat: Duration = .milliseconds(900)

    init(store: AppStore, modelManager: ModelManager) {
        self.store = store
        self.modelManager = modelManager
        let defaults = UserDefaults.standard
        if let date = defaults.object(forKey: "cadence.lastSort.date") as? Date,
           let engine = defaults.string(forKey: "cadence.lastSort.engine") {
            lastSort = LastSort(
                date: date,
                seconds: defaults.double(forKey: "cadence.lastSort.seconds"),
                engine: engine,
                usedFallback: defaults.bool(forKey: "cadence.lastSort.fallback"),
                cardCount: defaults.integer(forKey: "cadence.lastSort.cards"),
                reason: defaults.string(forKey: "cadence.lastSort.reason") ?? ""
            )
        }
    }

    private func recordLastSort(
        seconds: Double, engine: String, usedFallback: Bool,
        cardCount: Int, reason: String
    ) {
        let sort = LastSort(
            date: Date(), seconds: seconds, engine: engine,
            usedFallback: usedFallback, cardCount: cardCount,
            reason: reason
        )
        lastSort = sort
        let defaults = UserDefaults.standard
        defaults.set(sort.date, forKey: "cadence.lastSort.date")
        defaults.set(sort.seconds, forKey: "cadence.lastSort.seconds")
        defaults.set(sort.engine, forKey: "cadence.lastSort.engine")
        defaults.set(sort.usedFallback, forKey: "cadence.lastSort.fallback")
        defaults.set(sort.cardCount, forKey: "cadence.lastSort.cards")
        defaults.set(sort.reason, forKey: "cadence.lastSort.reason")
    }

    /// Capture depuis un App Intent (Siri, Raccourcis, v19) :
    /// même chemin que l'interface, mais l'appelant attend la
    /// fin du tri pour pouvoir répondre à voix haute. Borné :
    /// le tri a déjà son échéance dure de 8 s, on n'attend
    /// jamais au-delà de 12 s.
    func submitAndWait(text: String, source: CaptureSource) async -> [ActionItem] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let before = Set(store.data.captures.map(\.id))
        submit(text: trimmed, source: source)
        guard let capture = store.data.captures.first(where: {
            !before.contains($0.id)
        }) else { return [] }
        let deadline = ContinuousClock.now + .seconds(12)
        while sessions.contains(where: { $0.id == capture.id }),
              ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(120))
        }
        return store.data.items.filter {
            $0.captureID == capture.id && $0.status != .organizing
        }
    }

    /// Point d'entrée unique de toutes les captures (texte, voix, photo).
    /// Retourne immédiatement ; tout le reste se passe en arrière-plan.
    @discardableResult
    func submit(text: String, source: CaptureSource) -> [UUID] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let capture = store.addCapture(text: trimmed, source: source)
        var provisional = LocalParser.provisionalItems(from: trimmed, captureID: capture.id)
        // v4 : les provisoires flottent, elles ne vivent pas dans les listes.
        for index in provisional.indices {
            provisional[index].status = .organizing
        }
        store.addItems(provisional)
        let provisionalIDs = provisional.map(\.id)

        sessions.append(ReasoningSession(
            id: capture.id,
            fragments: provisional.map { item in
                Fragment(
                    id: item.id,
                    label: item.title,
                    meta: item.date.map {
                        AIService.shortDate($0, hasTime: item.hasTime)
                    }
                )
            },
            phase: .lecture,
            phaseChangedAt: Date(),
            originTab: currentTab,
            startedAt: Date()
        ))

        // Les fragments émergent dès la désintégration, même si une
        // capture précédente occupe encore le modèle.
        let captureID = capture.id
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            self?.setPhase(.decoupage, for: captureID)
        }

        // v9, direction de l'utilisateur : « simplement un bon modèle,
        // performant, rapide et léger, avec un bon prompt système ».
        // Un seul chemin : le moteur rapide (Apple Foundation Models
        // quand disponible, sinon LFM3 Q4_K_M) structure la note,
        // les garde-fous déterministes jugent sa sortie, puis les
        // cartes se déposent. Plus de chemin rapide qui dépose une
        // structure devinée avant le modèle : en v8, il s'est déclaré
        // confiant sur « pour vendredi, faire… » et a déposé 3 cartes
        // fausses. Le déterministe ne sert qu'en garde-fou (dates
        // explicites, anti-parasite, anti-invention, table de
        // dates) et en repli si aucun moteur ne répond. En v11, le
        // modèle a le temps de réussir (budget Apple 4,5 s, plafond
        // 7,5 s) : juste en quelques secondes vaut mieux que faux
        // tout de suite, essaim non bloquant pendant ce temps.
        let previous = chain
        chain = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await self.organize(
                capture: capture,
                text: trimmed,
                provisionalIDs: provisionalIDs
            )
        }
        return provisionalIDs
    }

    private func setPhase(_ phase: Phase, for captureID: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == captureID }) else { return }
        if phase > sessions[index].phase {
            sessions[index].phase = phase
            sessions[index].phaseChangedAt = Date()
        }
    }

    private func organize(capture: CaptureRecord, text: String, provisionalIDs: [UUID]) async {
        setPhase(.rangement, for: capture.id)

        let targetStatus: ItemStatus = store.validationMode ? .pending : .accepted
        let started = ContinuousClock.now
        let modelPath = modelManager.activeModelURL.path
        let captureID = capture.id

        // Watchdog dur de bout en bout : l'extraction est bornée à
        // 7,5 s en interne (v11, budget Apple 4,5 s + relais local),
        // et cette course extérieure à 8 s garantit le dépôt même
        // en cas de bug. Le perdant est abandonné, jamais attendu —
        // c'est le correctif du blocage v9 (« Cadence trie »
        // pendant des minutes).
        // Notes actives pour le prompt (v23) : mise à jour
        // plutôt que doublon. Les provisoires de cette capture
        // sont en organisation, donc hors contexte.
        let existingItems = store.data.items.filter {
            $0.status == .accepted || $0.status == .pending
        }
        let outcome = try? await Deadline.run(
            seconds: Self.hardDeadlineSeconds,
            onTimeout: { LlamaEngine.shared.cancel() }
        ) {
            await AIService.extractActions(
                from: text,
                captureID: captureID,
                modelPath: modelPath,
                status: targetStatus,
                existingItems: existingItems
            )
        }
        let resolved = outcome ?? AIService.ExtractionOutcome(
            items: ExtractionValidator.deterministicItems(
                captureText: text,
                captureID: captureID,
                status: targetStatus
            ),
            engine: .deterministic,
            usedFallback: true,
            fallbackReason: "délai maximal dépassé"
        )

        let deposit: AppStore.DepositOutcome
        if resolved.items.isEmpty {
            deposit = store.finalizeProvisional(
                ids: provisionalIDs, status: targetStatus
            )
        } else {
            deposit = store.replaceProvisional(
                captureID: capture.id,
                provisionalIDs: provisionalIDs,
                with: resolved.items
            )
        }
        let finalIDs = deposit.finalIDs

        let elapsed = ContinuousClock.now - started
        recordLastSort(
            seconds: Double(elapsed.components.seconds)
                + Double(elapsed.components.attoseconds) / 1e18,
            engine: resolved.engine.rawValue,
            usedFallback: resolved.usedFallback,
            cardCount: finalIDs.count,
            reason: resolved.fallbackReason
        )

        // Pas de flash : l'essaim respire un instant même si
        // le moteur a répondu très vite.
        if elapsed < Self.minimumFloat {
            try? await Task.sleep(for: Self.minimumFloat - elapsed)
        }

        await land(
            captureID: capture.id, deposit: deposit, status: targetStatus
        )
    }

    /// Atterrissage commun : les cartes sont dans la liste,
    /// l'essaim quitte le nid et s'y recompose, toast d'annulation.
    private func land(
        captureID: UUID,
        deposit: AppStore.DepositOutcome,
        status: ItemStatus
    ) async {
        setPhase(.atterrissage, for: captureID)
        landingOriginTab = sessions.first { $0.id == captureID }?.originTab
            ?? currentTab
        landingIDs = deposit.finalIDs
        landingCaptureID = captureID
        landingToken += 1
        showToast(captureID: captureID, deposit: deposit, status: status)
        if status == .accepted {
            Task { _ = await store.requestNotificationAuthorization() }
        }
        try? await Task.sleep(for: .milliseconds(420))
        sessions.removeAll { $0.id == captureID }
    }

    private var toastQueue: [AppStore.Toast] = []
    private var toastTask: Task<Void, Never>?

    /// Toast de capture v23 : « 1 note », « N notes »,
    /// « 1 note mise à jour »… et Annuler pendant 5 s.
    /// L'annulation restaure aussi les notes mises à jour.
    private func showToast(
        captureID: UUID,
        deposit: AppStore.DepositOutcome,
        status: ItemStatus
    ) {
        let message = CaptureDeposit.toastMessage(
            createdCount: deposit.createdIDs.count,
            updatedCount: deposit.updatedIDs.count,
            pending: status == .pending
        )
        toastQueue.append(
            AppStore.Toast(
                message: message, captureID: captureID,
                itemIDs: deposit.finalIDs,
                createdIDs: deposit.createdIDs,
                previousSnapshots: deposit.previousSnapshots,
                duration: 5
            )
        )
        guard toastTask == nil else { return }
        toastTask = Task { [weak self] in
            while let self, !self.toastQueue.isEmpty {
                var toast = self.toastQueue.removeFirst()
                // L'anneau Annuler démarre à l'affichage, pas
                // à la mise en file.
                toast.createdAt = Date()
                self.store.toast = toast
                try? await Task.sleep(for: .seconds(toast.duration))
                if self.store.toast == toast {
                    self.store.toast = nil
                }
            }
            self?.toastTask = nil
        }
    }
}
