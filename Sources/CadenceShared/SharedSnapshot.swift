import Foundation

/// Partagé entre l'app et l'extension widget (v20).
///
/// Le point faible v19 : le code cherchait l'App Group déclaré
/// `group.com.cadence.app`, mais SideStore/AltStore réécrivent
/// l'identifiant accordé en `group.com.cadence.app.<TEAMID>` et
/// publient les identifiants réellement provisionnés dans la clé
/// Info.plist `ALTAppGroups` de l'app et de chaque extension.
/// Lire seulement l'identifiant de build pointait donc vers un
/// conteneur non provisionné : le widget restait sur son état
/// d'accueil malgré l'ouverture de l'app.
///
/// v20 résout le groupe réel, dans cet ordre :
/// 1. les entrées `ALTAppGroups` du bundle courant qui
///    correspondent au groupe déclaré ;
/// 2. le groupe déclaré suffixé de l'identifiant d'équipe déduit
///    du bundle ID réécrit par SideStore ;
/// 3. le groupe déclaré tel quel (signature développeur classique).
/// Le premier candidat dont `containerURL` n'est pas nil gagne.
/// La lecture de l'instantané balaie tous les candidats, au cas
/// où l'app et le widget résoudraient différemment.
public enum CadenceShared {
    /// Groupe déclaré dans les entitlements, avant réécriture.
    public static let declaredAppGroupID = "group.com.cadence.app"
    /// Compatibilité v19 : ne pas utiliser pour le conteneur,
    /// passer par `resolvedAppGroupID` / `containerURL`.
    public static let appGroupID = declaredAppGroupID
    public static let widgetKind = "CadenceWidget"
    public static let controlKind = "CadenceCaptureControl"

    /// Tous les identifiants de groupe plausibles, du plus
    /// spécifique au plus générique, sans doublon.
    public static var appGroupCandidates: [String] {
        var candidates: [String] = []
        func add(_ id: String?) {
            guard let id, !id.isEmpty, !candidates.contains(id) else { return }
            candidates.append(id)
        }

        // 1. Identifiants provisionnés publiés par SideStore.
        let published = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups")
            as? [String] ?? []
        for id in published
        where id == declaredAppGroupID
            || id.hasPrefix(declaredAppGroupID + ".") {
            add(id)
        }
        // Un seul groupe publié, même sans correspondance de
        // préfixe : c'est forcément le nôtre.
        if published.count == 1 {
            add(published.first)
        }

        // 2. Suffixe d'équipe déduit du bundle ID réécrit :
        // app `com.cadence.app.<TEAMID>`, extension
        // `com.cadence.app.CadenceWidget.<TEAMID>`.
        if let bundleID = Bundle.main.bundleIdentifier {
            let knownPrefixes = [
                "com.cadence.app.CadenceWidget.",
                "com.cadence.app.",
            ]
            for prefix in knownPrefixes where bundleID.hasPrefix(prefix) {
                let team = String(bundleID.dropFirst(prefix.count))
                if !team.isEmpty, !team.contains(".") {
                    add(declaredAppGroupID + "." + team)
                }
                break
            }
        }

        // 3. Groupe déclaré, signature classique.
        add(declaredAppGroupID)
        return candidates
    }

    /// Le groupe réellement provisionné pour ce processus,
    /// ou nil si aucun conteneur n'est accordé.
    public static var resolvedAppGroupID: String? {
        appGroupCandidates.first {
            FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: $0
            ) != nil
        }
    }

    public static var containerURL: URL? {
        guard let id = resolvedAppGroupID else { return nil }
        return FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: id
        )
    }

    /// Conteneurs de tous les candidats accordés, pour la
    /// lecture défensive (app et widget peuvent différer).
    static var allContainerURLs: [URL] {
        appGroupCandidates.compactMap {
            FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: $0
            )
        }
    }

    public static var snapshotURL: URL? {
        containerURL?.appendingPathComponent("widget-snapshot.json")
    }

    static var pendingActionsURL: URL? {
        containerURL?.appendingPathComponent("widget-pending-actions.json")
    }

    /// Préférences partagées du groupe résolu (destination en
    /// attente du contrôle Centre de l'iPhone, notamment).
    public static var sharedDefaults: UserDefaults? {
        resolvedAppGroupID.flatMap { UserDefaults(suiteName: $0) }
    }

    /// Liens profonds ouverts par le widget et le contrôle.
    /// `cadence://capture/write|dictate|photo` ouvre la capture
    /// directement dans le mode demandé.
    public enum DeepLink: String {
        case today = "cadence://today"
        case archive = "cadence://archive"
        case capture = "cadence://capture"
        case captureWrite = "cadence://capture/write"
        case captureDictate = "cadence://capture/dictate"
        case capturePhoto = "cadence://capture/photo"

        public var url: URL { URL(string: rawValue)! }

        public init?(url: URL) {
            guard url.scheme == "cadence" else { return nil }
            switch url.host {
            case "today": self = .today
            case "archive": self = .archive
            case "capture":
                switch url.pathComponents.dropFirst().first {
                case "write": self = .captureWrite
                case "dictate": self = .captureDictate
                case "photo": self = .capturePhoto
                default: self = .capture
                }
            default: return nil
            }
        }
    }
}

/// Un élément tel que le widget l'affiche : identifiant (pour
/// terminer depuis le widget), titre, nature, date.
/// Aucune donnée sensible de plus que ce que l'écran montre déjà.
public struct WidgetItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var kindLabel: String
    public var date: Date?
    public var hasTime: Bool
    public var isHighPriority: Bool
    /// Un rendez-vous ne se « termine » pas d'une case ; une
    /// tâche, si. Le widget n'offre la case que pour les tâches.
    public var isEvent: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        kindLabel: String,
        date: Date?,
        hasTime: Bool,
        isHighPriority: Bool,
        isEvent: Bool = false
    ) {
        self.id = id
        self.title = title
        self.kindLabel = kindLabel
        self.date = date
        self.hasTime = hasTime
        self.isHighPriority = isHighPriority
        self.isEvent = isEvent
    }

    /// Décodage tolérant : un instantané v19 (sans identifiant
    /// ni nature exploitable) se lit sans perte d'affichage.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decode(String.self, forKey: .title)
        kindLabel = try container.decodeIfPresent(String.self, forKey: .kindLabel)
            ?? "Tâche"
        date = try container.decodeIfPresent(Date.self, forKey: .date)
        hasTime = try container.decodeIfPresent(Bool.self, forKey: .hasTime) ?? false
        isHighPriority = try container.decodeIfPresent(
            Bool.self, forKey: .isHighPriority
        ) ?? false
        isEvent = try container.decodeIfPresent(Bool.self, forKey: .isEvent)
            ?? (kindLabel == "Rendez-vous")
    }
}

/// Instantané écrit par l'app, lu par le widget : la liste du
/// jour, la liste à venir, et les compteurs réels.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var generatedAt: Date
    public var brief: String
    public var todayItems: [WidgetItem]
    public var upcomingItems: [WidgetItem]
    public var nextItem: WidgetItem?
    public var todayCount: Int
    public var upcomingCount: Int

    public init(
        generatedAt: Date,
        brief: String,
        todayItems: [WidgetItem],
        upcomingItems: [WidgetItem] = [],
        nextItem: WidgetItem?,
        todayCount: Int,
        upcomingCount: Int = 0
    ) {
        self.generatedAt = generatedAt
        self.brief = brief
        self.todayItems = todayItems
        self.upcomingItems = upcomingItems
        self.nextItem = nextItem
        self.todayCount = todayCount
        self.upcomingCount = upcomingCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = try container.decode(Date.self, forKey: .generatedAt)
        brief = try container.decodeIfPresent(String.self, forKey: .brief) ?? ""
        todayItems = try container.decodeIfPresent(
            [WidgetItem].self, forKey: .todayItems
        ) ?? []
        upcomingItems = try container.decodeIfPresent(
            [WidgetItem].self, forKey: .upcomingItems
        ) ?? []
        nextItem = try container.decodeIfPresent(
            WidgetItem.self, forKey: .nextItem
        )
        todayCount = try container.decodeIfPresent(Int.self, forKey: .todayCount)
            ?? todayItems.count
        upcomingCount = try container.decodeIfPresent(
            Int.self, forKey: .upcomingCount
        ) ?? upcomingItems.count
    }

    /// Écriture atomique dans le groupe résolu. Retourne false
    /// si aucun conteneur n'est accordé : l'appelant ne doit ni
    /// planter ni promettre le widget.
    @discardableResult
    public func write() -> Bool {
        guard let url = CadenceShared.snapshotURL,
              let data = try? JSONEncoder().encode(self)
        else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Lecture défensive : tous les conteneurs candidats sont
    /// balayés, l'instantané le plus récent gagne.
    public static func read() -> WidgetSnapshot? {
        var best: WidgetSnapshot?
        for container in CadenceShared.allContainerURLs {
            let url = container.appendingPathComponent("widget-snapshot.json")
            guard let data = try? Data(contentsOf: url),
                  let snapshot = try? JSONDecoder().decode(
                      WidgetSnapshot.self, from: data
                  )
            else { continue }
            if best == nil || snapshot.generatedAt > best!.generatedAt {
                best = snapshot
            }
        }
        return best
    }

    /// Retrait optimiste après une complétion depuis le widget :
    /// la ligne disparaît tout de suite, l'app applique l'action
    /// en attente à sa prochaine ouverture et republie la vérité.
    @discardableResult
    public mutating func removeItem(id: UUID) -> Bool {
        let wasToday = todayItems.contains { $0.id == id }
        let wasUpcoming = upcomingItems.contains { $0.id == id }
        todayItems.removeAll { $0.id == id }
        upcomingItems.removeAll { $0.id == id }
        if nextItem?.id == id {
            nextItem = upcomingItems.first
        }
        if wasToday { todayCount = max(0, todayCount - 1) }
        if wasUpcoming { upcomingCount = max(0, upcomingCount - 1) }
        generatedAt = Date()
        return write()
    }

    /// Données d'exemple élégantes pour la galerie de widgets :
    /// l'aperçu montre la vraie liste, jamais un texte d'accueil
    /// tronqué. Dates relatives au jour d'affichage.
    public static var sample: WidgetSnapshot {
        let calendar = Calendar.current
        let now = Date()
        func at(_ dayOffset: Int, _ hour: Int, _ minute: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: now)
                ?? now
            return calendar.date(
                bySettingHour: hour, minute: minute, second: 0, of: day
            ) ?? day
        }
        let today = [
            WidgetItem(
                title: "Relire le compte rendu",
                kindLabel: "Tâche",
                date: at(0, 10, 30),
                hasTime: true,
                isHighPriority: true
            ),
            WidgetItem(
                title: "Appeler le dentiste",
                kindLabel: "Tâche",
                date: at(0, 14, 0),
                hasTime: false,
                isHighPriority: false
            ),
            WidgetItem(
                title: "Point avec Léa",
                kindLabel: "Rendez-vous",
                date: at(0, 16, 30),
                hasTime: true,
                isHighPriority: false,
                isEvent: true
            ),
        ]
        let upcoming = [
            WidgetItem(
                title: "Préparer la présentation",
                kindLabel: "Tâche",
                date: at(1, 9, 0),
                hasTime: false,
                isHighPriority: false
            ),
            WidgetItem(
                title: "Train pour Lyon",
                kindLabel: "Rendez-vous",
                date: at(2, 7, 42),
                hasTime: true,
                isHighPriority: false,
                isEvent: true
            ),
        ]
        return WidgetSnapshot(
            generatedAt: now,
            brief: "3 choses aujourd'hui, d'abord relire le compte rendu.",
            todayItems: today,
            upcomingItems: upcoming,
            nextItem: upcoming.first,
            todayCount: today.count,
            upcomingCount: upcoming.count
        )
    }
}

/// Action demandée depuis le widget (terminer une tâche),
/// appliquée par l'app à sa prochaine ouverture. Le widget ne
/// touche jamais aux données de l'app directement : il dépose
/// une intention, l'app reste seule maîtresse de ses données.
public struct PendingWidgetAction: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case complete
    }

    public var id: UUID
    public var kind: Kind
    public var itemID: UUID
    public var createdAt: Date

    public init(kind: Kind, itemID: UUID) {
        id = UUID()
        self.kind = kind
        self.itemID = itemID
        createdAt = Date()
    }

    /// Dépose l'action dans la file partagée. False si aucun
    /// conteneur n'est accordé (le widget le dit honnêtement
    /// en ne retirant pas la ligne).
    @discardableResult
    public func enqueue() -> Bool {
        guard let url = CadenceShared.pendingActionsURL else { return false }
        var queue = Self.readQueue(from: url)
        queue.append(self)
        guard let data = try? JSONEncoder().encode(queue) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// File complète, tous conteneurs candidats confondus,
    /// dédoublonnée par identifiant d'action.
    public static func readAll() -> [PendingWidgetAction] {
        var seen: Set<UUID> = []
        var actions: [PendingWidgetAction] = []
        for container in CadenceShared.allContainerURLs {
            let url = container.appendingPathComponent(
                "widget-pending-actions.json"
            )
            for action in readQueue(from: url) where !seen.contains(action.id) {
                seen.insert(action.id)
                actions.append(action)
            }
        }
        return actions.sorted { $0.createdAt < $1.createdAt }
    }

    /// Retire les actions appliquées de toutes les files.
    public static func clear(ids: Set<UUID>) {
        for container in CadenceShared.allContainerURLs {
            let url = container.appendingPathComponent(
                "widget-pending-actions.json"
            )
            let queue = readQueue(from: url).filter { !ids.contains($0.id) }
            if queue.isEmpty {
                try? FileManager.default.removeItem(at: url)
            } else if let data = try? JSONEncoder().encode(queue) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private static func readQueue(from url: URL) -> [PendingWidgetAction] {
        guard let data = try? Data(contentsOf: url),
              let queue = try? JSONDecoder().decode(
                  [PendingWidgetAction].self, from: data
              )
        else { return [] }
        return queue
    }
}
