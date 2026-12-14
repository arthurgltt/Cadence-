import Foundation

/// Nature d'une carte produite par Cadence.
enum ItemKind: String, Codable, CaseIterable, Sendable {
    case task       // tâche à faire
    case event      // rendez-vous daté
    case draft      // brouillon de réponse
    case note       // résumé / note à retenir

    var label: String {
        switch self {
        case .task: "Tâche"
        case .event: "Rendez-vous"
        case .draft: "Brouillon"
        case .note: "Note"
        }
    }

    var symbol: String {
        switch self {
        case .task: "checkmark.circle"
        case .event: "calendar"
        case .draft: "envelope"
        case .note: "note.text"
        }
    }
}

enum ItemStatus: String, Codable, Sendable {
    case organizing // en cours d'organisation (v4) : flotte, jamais dans les listes
    case pending    // en attente, uniquement si le mode validation est activé
    case accepted   // rangée (par défaut, dès la capture)
    case done       // terminée
    case dismissed  // écartée
}

enum Priority: Int, Codable, CaseIterable, Sendable {
    case low = 0
    case normal = 1
    case high = 2

    var label: String {
        switch self {
        case .low: "Basse"
        case .normal: "Normale"
        case .high: "Haute"
        }
    }
}

/// Une action structurée. En v2, elle est rangée immédiatement :
/// d'abord provisoire (analyse locale instantanée), puis enrichie
/// silencieusement par le modèle en arrière-plan.
struct ActionItem: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var kind: ItemKind
    var title: String
    /// Détail libre : contexte pour une tâche, texte complet pour un brouillon ou une note.
    var detail: String
    /// Échéance (tâche) ou début (rendez-vous), si détecté.
    var date: Date?
    /// true seulement si l'utilisateur a donné un horaire explicite.
    /// Sinon l'heure de `date` est interne (tri/rappel) et jamais affichée :
    /// Cadence n'invente pas d'heure (constat v2).
    var hasTime: Bool
    var priority: Priority
    var status: ItemStatus
    var createdAt: Date
    /// Capture d'origine, pour garder la trace du texte brut.
    var captureID: UUID?
    /// true tant que le modèle n'a pas encore enrichi cette carte.
    var isProvisional: Bool

    init(
        id: UUID = UUID(),
        kind: ItemKind,
        title: String,
        detail: String = "",
        date: Date? = nil,
        hasTime: Bool = false,
        priority: Priority = .normal,
        status: ItemStatus = .accepted,
        createdAt: Date = Date(),
        captureID: UUID? = nil,
        isProvisional: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.date = date
        self.hasTime = hasTime
        self.priority = priority
        self.status = status
        self.createdAt = createdAt
        self.captureID = captureID
        self.isProvisional = isProvisional
    }

    /// Décodage tolérant : les données v1 (sans `isProvisional`) se lisent sans perte.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(ItemKind.self, forKey: .kind)
        title = try container.decode(String.self, forKey: .title)
        detail = try container.decodeIfPresent(String.self, forKey: .detail) ?? ""
        date = try container.decodeIfPresent(Date.self, forKey: .date)
        hasTime = try container.decodeIfPresent(Bool.self, forKey: .hasTime) ?? (date != nil)
        priority = try container.decodeIfPresent(Priority.self, forKey: .priority) ?? .normal
        status = try container.decodeIfPresent(ItemStatus.self, forKey: .status) ?? .accepted
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        captureID = try container.decodeIfPresent(UUID.self, forKey: .captureID)
        isProvisional = try container.decodeIfPresent(Bool.self, forKey: .isProvisional) ?? false
    }
}

enum CaptureSource: String, Codable, Sendable {
    case text
    case voice
    case photo

    var label: String {
        switch self {
        case .text: "Texte"
        case .voice: "Voix"
        case .photo: "Photo"
        }
    }

    var symbol: String {
        switch self {
        case .text: "keyboard"
        case .voice: "waveform"
        case .photo: "photo"
        }
    }
}

/// Le texte brut déchargé par l'utilisateur, conservé tel quel.
struct CaptureRecord: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var text: String
    var source: CaptureSource
    var createdAt: Date

    init(id: UUID = UUID(), text: String, source: CaptureSource, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.source = source
        self.createdAt = createdAt
    }
}

/// État persisté de l'application (un seul fichier JSON local).
struct AppData: Codable, Sendable {
    var items: [ActionItem] = []
    var captures: [CaptureRecord] = []
    /// Conservés pour compatibilité avec les données v1 ; le brief v2
    /// est déterministe et recalculé à l'affichage.
    var briefText: String?
    var briefDate: Date?
    var hasCompletedOnboarding: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([ActionItem].self, forKey: .items) ?? []
        captures = try container.decodeIfPresent([CaptureRecord].self, forKey: .captures) ?? []
        briefText = try container.decodeIfPresent(String.self, forKey: .briefText)
        briefDate = try container.decodeIfPresent(Date.self, forKey: .briefDate)
        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
    }
}
