import Foundation

/// Nature d'une carte produite par Cadence.
enum ItemKind: String, Codable, CaseIterable, Sendable {
    case task
    case event
    case note
    case idea
    case list

    /// v22 : l'ancien type « draft » (brouillon) se décode en note.
    /// Le texte est conservé tel quel ; aucun élément n'est perdu,
    /// et le type disparaît de l'interface et de l'extraction.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = raw == "draft" ? .note : (ItemKind(rawValue: raw) ?? .note)
    }

    var label: String {
        switch self {
        case .task: "Tâche"
        case .event: "Événement"
        case .note: "Note"
        case .idea: "Idée"
        case .list: "Liste"
        }
    }

    var symbol: String {
        switch self {
        case .task: "checkmark.circle"
        case .event: "calendar"
        case .note: "note.text"
        case .idea: "lightbulb"
        case .list: "list.bullet"
        }
    }

    /// Types cochables en entier (case de la ligne / widget).
    var isCheckable: Bool { self == .task || self == .list }
}

/// Un élément cochable d'une liste. Persisté avec la carte :
/// cocher le lait ne termine pas les courses.
struct ChecklistEntry: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    var isDone: Bool

    init(id: UUID = UUID(), title: String, isDone: Bool = false) {
        self.id = id
        self.title = title
        self.isDone = isDone
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        isDone = try container.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
    }

    /// Entrées depuis un détail texte : une par ligne, sinon
    /// découpage sur les virgules (« Lait, pain et œufs »).
    static func entries(fromDetail detail: String) -> [ChecklistEntry] {
        let lines = detail
            .split(whereSeparator: { $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let raw: [String]
        if lines.count > 1 {
            raw = lines
        } else {
            raw = detail
                .replacingOccurrences(of: " et ", with: ", ")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        return raw.map { text in
            let clean = text.trimmingCharacters(in: CharacterSet(charactersIn: "-•· "))
            return ChecklistEntry(
                title: clean.prefix(1).uppercased() + clean.dropFirst()
            )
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
    /// Éléments cochables (type liste uniquement, vide sinon).
    var checklist: [ChecklistEntry]
    /// Passage source exact (v23) : fragment copié mot pour mot
    /// de la capture d'origine, vérifié comme sous-chaîne du
    /// texte par `SourceExcerpt` avant stockage. Vide quand
    /// aucun passage fiable n'a pu être retrouvé — jamais un
    /// passage inventé ou reformulé par le modèle.
    var sourceExcerpt: String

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
        isProvisional: Bool = false,
        checklist: [ChecklistEntry] = [],
        sourceExcerpt: String = ""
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
        self.sourceExcerpt = sourceExcerpt
        // Une liste porte ses éléments cochables, pas un détail
        // texte : conversion unique, ici, pour tous les moteurs.
        if kind == .list, checklist.isEmpty, !detail.isEmpty {
            self.checklist = ChecklistEntry.entries(fromDetail: detail)
            self.detail = ""
        } else {
            self.checklist = checklist
        }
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
        checklist = try container.decodeIfPresent([ChecklistEntry].self, forKey: .checklist) ?? []
        // v23 : absent des données anciennes → vide, sans perte.
        sourceExcerpt = try container.decodeIfPresent(String.self, forKey: .sourceExcerpt) ?? ""
    }
}

/// Vérification du passage source exact (v23).
///
/// Le modèle propose un fragment (`s`) ; seul le code décide.
/// Un candidat n'est accepté que s'il se retrouve dans le texte
/// de la capture, à la casse, aux accents, aux espaces et à la
/// ponctuation près — et c'est alors le passage **réel** du
/// texte source qui est stocké, pas la version du modèle.
/// Sinon le candidat est rejeté et l'appelant retombe sur le
/// fragment déterministe, ou sur vide. Bornes anti-abus : un
/// passage de plus de 280 caractères, ou qui recouvre presque
/// tout un long texte (le modèle qui renvoie tout), est rejeté.
enum SourceExcerpt {
    static let maxLength = 280

    /// Premier candidat retrouvable dans `source`, sous sa
    /// forme réelle dans le texte ; "" si aucun ne convient.
    static func resolve(candidates: [String], in source: String) -> String {
        for candidate in candidates {
            let resolved = resolve(candidate: candidate, in: source)
            if !resolved.isEmpty { return resolved }
        }
        return ""
    }

    static func resolve(candidate: String, in source: String) -> String {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.count <= maxLength else { return "" }
        let sourceTrimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        // Tout le texte renvoyé pour chaque carte d'une longue
        // capture n'est pas un passage source : rejeté, le repli
        // déterministe (fragment de clause) prendra le relais.
        if sourceTrimmed.count > 180,
           trimmed.count > 180,
           Double(trimmed.count) > Double(sourceTrimmed.count) * 0.6 {
            return ""
        }
        let normalizedSource = normalize(source)
        let normalizedCandidate = normalize(trimmed).text
            .trimmingCharacters(in: .whitespaces)
        guard normalizedCandidate.count >= 2,
              let range = normalizedSource.text.range(of: normalizedCandidate)
        else { return "" }
        let offset = normalizedSource.text.distance(
            from: normalizedSource.text.startIndex, to: range.lowerBound
        )
        let length = normalizedCandidate.count
        guard offset + length <= normalizedSource.starts.count else { return "" }
        let start = normalizedSource.starts[offset]
        let end = normalizedSource.ends[offset + length - 1]
        return String(source[start..<end])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Forme comparable : minuscules, sans accents, ponctuation
    /// et espaces réduits à une espace. Chaque caractère gardé
    /// sait d'où il vient dans le texte d'origine, pour rendre
    /// le passage réel et non la forme normalisée.
    private struct Normalized {
        var text: String
        var starts: [String.Index]
        var ends: [String.Index]
    }

    private static func normalize(_ source: String) -> Normalized {
        var result = Normalized(text: "", starts: [], ends: [])
        var index = source.startIndex
        while index < source.endIndex {
            let next = source.index(after: index)
            let folded = String(source[index])
                .lowercased()
                .folding(
                    options: .diacriticInsensitive,
                    locale: Locale(identifier: "fr_FR")
                )
                .replacingOccurrences(of: "œ", with: "oe")
                .replacingOccurrences(of: "æ", with: "ae")
            for character in folded {
                if character.isLetter || character.isNumber {
                    result.text.append(character)
                    result.starts.append(index)
                    result.ends.append(next)
                } else if !result.text.isEmpty, !result.text.hasSuffix(" ") {
                    result.text.append(" ")
                    result.starts.append(index)
                    result.ends.append(next)
                }
            }
            index = next
        }
        while result.text.hasSuffix(" ") {
            result.text.removeLast()
            result.starts.removeLast()
            result.ends.removeLast()
        }
        return result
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
