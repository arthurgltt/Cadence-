import Foundation
import FoundationModels

/// Moteur rapide Apple (v8) : Foundation Models, le modèle système
/// d'Apple Intelligence, sur le Neural Engine. Zéro téléchargement,
/// mémoire applicative quasi nulle, extraction structurée native
/// (schéma dynamique, aucune macro requise).
///
/// Recherche déc. 2026 : iPhone 16e éligible (iPhone 16 et ultérieurs),
/// français parmi les langues Apple Intelligence, latence chaude
/// mesurée par des tiers compatible avec un tri en 1 à 3 secondes
/// sur sortie courte — à confirmer sur l'appareil de l'utilisateur, aucune
/// vitesse n'est promise ici.
///
/// Règles strictes : utilisé seulement si le modèle est disponible
/// ET la locale française supportée ; toute erreur, refus de
/// guardrail ou lenteur retombe silencieusement sur le moteur local
/// LFM3. Les garde-fous déterministes (dates souveraines,
/// traçabilité, anti-parasite) s'appliquent exactement pareil.
enum AppleModelService {

    /// État réel du moteur Apple (v12.3), en langage simple pour
    /// l'interface et le diagnostic. Le modèle système est le
    /// moteur principal quand il est là : aucun téléchargement
    /// Cadence n'est alors nécessaire ni proposé en bannière.
    enum Status: Equatable, Sendable {
        case available
        case appleIntelligenceNotEnabled
        case modelNotReady
        case deviceNotEligible
        case frenchUnsupported
        case unavailable

        var isAvailable: Bool { self == .available }

        /// Titre court affiché dans les Réglages et l'onboarding.
        var title: String {
            switch self {
            case .available:
                "Moteur Apple · intégré à l'iPhone, aucun téléchargement"
            case .appleIntelligenceNotEnabled:
                "Apple Intelligence est désactivé"
            case .modelNotReady:
                "Le moteur Apple se prépare"
            case .deviceNotEligible:
                "Cet iPhone ne prend pas en charge Apple Intelligence"
            case .frenchUnsupported:
                "Le français n'est pas disponible pour Apple Intelligence"
            case .unavailable:
                "Le moteur Apple est indisponible"
            }
        }

        /// Explication honnête, sans jargon, de ce qui se passe et
        /// de ce que l'utilisateur peut faire. Le modèle local
        /// reste toujours un secours optionnel, jamais un passage
        /// obligé : l'analyse locale trie déjà sans lui.
        var explanation: String {
            switch self {
            case .available:
                "Cadence trie avec le modèle Apple déjà présent sur votre iPhone. Le modèle local téléchargeable est seulement un secours optionnel."
            case .appleIntelligenceNotEnabled:
                "Activez Apple Intelligence dans les Réglages de l'iPhone pour trier sans téléchargement. En attendant, Cadence fonctionne avec l'analyse locale ; le modèle local ci-dessous reste un secours optionnel."
            case .modelNotReady:
                "Le modèle Apple est en cours de préparation par le système. Cadence fonctionne en attendant avec l'analyse locale ; le modèle local ci-dessous reste un secours optionnel."
            case .deviceNotEligible:
                "Cadence fonctionne avec l'analyse locale. Le modèle local ci-dessous peut servir de secours optionnel pour les captures complexes."
            case .frenchUnsupported:
                "Vérifiez la langue d'Apple Intelligence dans les Réglages de l'iPhone. En attendant, Cadence fonctionne avec l'analyse locale ; le modèle local ci-dessous reste un secours optionnel."
            case .unavailable:
                "Cadence fonctionne avec l'analyse locale. Le modèle local ci-dessous reste un secours optionnel."
            }
        }

        /// Raison courte pour le diagnostic « Dernier tri ».
        var fallbackReason: String {
            switch self {
            case .available: ""
            case .appleIntelligenceNotEnabled: "Apple Intelligence désactivé"
            case .modelNotReady: "moteur Apple en préparation"
            case .deviceNotEligible: "iPhone non compatible Apple Intelligence"
            case .frenchUnsupported: "français non disponible pour le moteur Apple"
            case .unavailable: "moteur Apple indisponible"
            }
        }
    }

    static var status: Status {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            // Le français est la langue du prompt et des captures.
            // On accepte la langue « fr » quelle que soit la région
            // (fr_FR, fr_BE, fr_CA…) : tester seulement fr_FR
            // pouvait faire croire à tort que le moteur est absent.
            let french = Locale.Language(identifier: "fr")
            let supportsFrench = model.supportedLanguages.contains(french)
                || model.supportsLocale(Locale(identifier: "fr_FR"))
                || model.supportsLocale(Locale(identifier: "fr"))
            return supportsFrench ? .available : .frenchUnsupported
        case .unavailable(.appleIntelligenceNotEnabled):
            return .appleIntelligenceNotEnabled
        case .unavailable(.modelNotReady):
            return .modelNotReady
        case .unavailable(.deviceNotEligible):
            return .deviceNotEligible
        @unknown default:
            return .unavailable
        }
    }

    /// Le moteur Apple est-il utilisable maintenant, en français ?
    static var isAvailable: Bool { status.isAvailable }

    /// Préchauffage à l'ouverture de l'app et après chaque tri
    /// (v11) : le premier appel froid est le plus lent, on le paie
    /// avant la capture. La session préchauffée porte exactement
    /// les mêmes instructions que la génération réelle, et elle est
    /// conservée : une session éphémère sortie de portée ne
    /// préchauffe rien de fiable (v10).
    static func prewarm() {
        guard isAvailable else { return }
        let session = LanguageModelSession(instructions: instructions)
        session.prewarm()
        warmSessionBox.store(session)
    }

    /// Session préchauffée conservée en vie. Une session ne répond
    /// qu'à une demande à la fois : elle n'est jamais réutilisée
    /// pour générer, seulement pour garder le modèle en mémoire.
    private final class WarmSessionBox: @unchecked Sendable {
        private let lock = NSLock()
        private var session: LanguageModelSession?
        func store(_ session: LanguageModelSession) {
            lock.lock()
            self.session = session
            lock.unlock()
        }
    }
    private static let warmSessionBox = WarmSessionBox()

    /// Garde d'occupation (v10) : une génération abandonnée par
    /// l'échéance continue en arrière-plan ; tant qu'elle n'est pas
    /// terminée, on ne lance pas une deuxième génération Apple qui
    /// s'empilerait derrière elle — l'appelant retombe tout de
    /// suite sur le moteur local ou le repli déterministe.
    private final class BusyGate: @unchecked Sendable {
        private let lock = NSLock()
        private var busy = false
        func tryAcquire() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if busy { return false }
            busy = true
            return true
        }
        func release() {
            lock.lock()
            busy = false
            lock.unlock()
        }
    }
    private static let gate = BusyGate()

    /// Même prompt système que le moteur local (v11) : règles
    /// courtes + exemples au format réel. Un seul prompt à maintenir,
    /// partagé par le préchauffage et la génération.
    private static var instructions: String {
        AIService.systemRules + "\n" + AIService.systemExamples
    }

    /// Schéma dynamique minimal (v11, passage source en v23) :
    /// descriptions courtes. La priorité a disparu (le modèle
    /// n'a pas à la deviner, le validateur la restaure depuis
    /// le texte) ; le détail reste pour les messages, notes et
    /// listes de courses ; `s` est le passage exact copié du
    /// texte, revérifié par le validateur. Mêmes clés courtes
    /// que la grammaire du moteur local : le parseur et les
    /// garde-fous sont partagés.
    private static func makeSchema() throws -> GenerationSchema {
        let item = DynamicGenerationSchema(
            name: "Carte",
            properties: [
                .init(
                    name: "k",
                    description: "t tâche, e événement, n note, i idée, l liste",
                    schema: DynamicGenerationSchema(name: "TypeCarte", anyOf: ["t", "e", "n", "i", "l"])
                ),
                .init(
                    name: "t",
                    description: "Titre court reformulé",
                    schema: DynamicGenerationSchema(type: String.self)
                ),
                .init(
                    name: "d",
                    description: "Contenu fidèle ; pour une liste, un élément par ligne ; sinon vide",
                    schema: DynamicGenerationSchema(type: String.self)
                ),
                .init(
                    name: "date",
                    description: "Date ISO copiée de la table Dates",
                    schema: DynamicGenerationSchema(type: String.self),
                    isOptional: true
                ),
                .init(
                    name: "s",
                    description: "Passage exact copié mot pour mot du Texte, le plus court qui justifie la carte",
                    schema: DynamicGenerationSchema(type: String.self)
                ),
            ]
        )
        let root = DynamicGenerationSchema(
            name: "Extraction",
            properties: [
                .init(
                    name: "i",
                    description: "Cartes, dans l'ordre du texte",
                    schema: DynamicGenerationSchema(
                        arrayOf: DynamicGenerationSchema(referenceTo: "Carte"),
                        minimumElements: 0,
                        maximumElements: 12
                    )
                )
            ]
        )
        return try GenerationSchema(root: root, dependencies: [item])
    }

    /// Résultat typé (v11) : l'appelant sait pourquoi il retombe
    /// sur le modèle local ou le repli, et le diagnostic « Dernier
    /// tri » peut le dire en français simple.
    enum Result: Sendable {
        case success([ActionItem])
        case unavailable
        case busy
        case failed
    }

    /// Extraction via le modèle Apple. Le prompt utilisateur est
    /// exactement au format des exemples : table « Dates » résolue
    /// par le code, notes existantes bornées (v23, mise à jour
    /// plutôt que doublon), puis « Texte ». Aucun timeout
    /// interne : l'échéance dure vit chez l'appelant
    /// (Deadline.run), qui n'attend jamais une génération figée.
    static func extract(
        text: String,
        dateTable: String,
        existingContext: String = "Notes existantes : aucune",
        captureID: UUID,
        status: ItemStatus
    ) async -> Result {
        guard isAvailable else { return .unavailable }
        guard gate.tryAcquire() else { return .busy }
        defer {
            gate.release()
            // Garder le modèle chaud pour la capture suivante, avec
            // les mêmes instructions que la génération réelle.
            prewarm()
        }
        let prompt = """
        Dates : \(dateTable)
        \(existingContext)
        Texte : « \(text) »
        """
        do {
            let schema = try makeSchema()
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: prompt,
                schema: schema,
                includeSchemaInPrompt: false,
                options: GenerationOptions(
                    temperature: 0,
                    // Passage source par carte compris (v23).
                    maximumResponseTokens: 640
                )
            )
            let items = AIService.parseExtraction(
                response.content.jsonString,
                captureID: captureID,
                status: status
            )
            return items.isEmpty ? .failed : .success(items)
        } catch {
            return .failed
        }
    }
}
