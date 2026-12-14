import Foundation

/// Partagé entre l'app et l'extension widget (v21).
///
/// Le point faible historique : le code cherchait l'App Group
/// déclaré `group.com.cadence.app`, mais SideStore/AltStore
/// réécrivent l'identifiant accordé en
/// `group.com.cadence.app.<TEAMID>` et publient les identifiants
/// réellement provisionnés dans la clé Info.plist `ALTAppGroups`
/// de chaque bundle. Lire seulement l'identifiant de build
/// pointait vers un conteneur non provisionné : sur iOS,
/// `containerURL` retourne alors nil et le widget restait sur
/// son état d'accueil malgré l'ouverture de l'app.
///
/// v21 durcit la résolution, dans cet ordre :
/// 1. les entrées `ALTAppGroups` du bundle courant, celles qui
///    correspondent au groupe déclaré d'abord, les autres
///    ensuite (elles sont provisionnées pour ce bundle, donc
///    forcément à nous) ;
/// 2. le groupe déclaré suffixé de l'identifiant d'équipe
///    déduit du bundle ID réécrit, quelle que soit sa position
///    (`com.cadence.app.<TEAMID>`,
///    `com.cadence.app.CadenceWidget.<TEAMID>` ou
///    `com.cadence.app.<TEAMID>.CadenceWidget` — l'extension
///    doit rester préfixée par l'app, les deux ordres existent
///    selon le re-signeur) ;
/// 3. le groupe déclaré tel quel (signature classique).
///
/// Et surtout : les écritures (instantané, actions en attente,
/// destination du contrôle) partent vers *tous* les conteneurs
/// candidats accordés, les lectures balaient tout et gardent le
/// plus récent. Même si l'app et le widget résolvaient
/// différemment, ils se retrouvent. Le premier candidat dont
/// `containerURL` n'est pas nil reste la référence pour les
/// lectures ponctuelles (`sharedDefaults`, diagnostic Réglages).
public enum CadenceShared {
    /// Groupe déclaré dans les entitlements, avant réécriture.
    public static let declaredAppGroupID = "group.com.cadence.app"
    /// Compatibilité v19 : ne pas utiliser pour le conteneur,
    /// passer par `resolvedAppGroupID` / `containerURL`.
    public static let appGroupID = declaredAppGroupID
    public static let widgetKind = "CadenceWidget"
    public static let controlKind = "CadenceCaptureControl"
    /// Clé de la destination demandée par le contrôle Centre de
    /// l'iPhone, consommée par l'app au premier plan.
    public static let pendingDestinationKey = "cadence.pendingDestination"

    /// Tous les identifiants de groupe plausibles, du plus
    /// spécifique au plus générique, sans doublon.
    public static var appGroupCandidates: [String] {
        var candidates: [String] = []
        func add(_ id: String?) {
            guard let id, !id.isEmpty, !candidates.contains(id) else { return }
            candidates.append(id)
        }

        // 1. Identifiants provisionnés publiés par SideStore.
        let published = (Bundle.main.object(
            forInfoDictionaryKey: "ALTAppGroups"
        ) as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for id in published
        where id == declaredAppGroupID
            || id.hasPrefix(declaredAppGroupID + ".")
            || id.contains("com.cadence.app") {
            add(id)
        }
        // Toute autre entrée publiée est provisionnée pour ce
        // bundle : elle ne peut être qu'à nous.
        for id in published { add(id) }

        // 2. Suffixe d'équipe déduit du bundle ID réécrit.
        // L'équipe est un composant de 10 caractères
        // alphanumériques ; on le cherche dans tous les
        // composants après le préfixe de l'app, pas seulement
        // en dernière position.
        if let bundleID = Bundle.main.bundleIdentifier {
            let prefix = "com.cadence.app"
            if bundleID == prefix {
                // Signature classique, rien à déduire.
            } else if bundleID.hasPrefix(prefix + ".") {
                let rest = bundleID.dropFirst(prefix.count + 1)
                    .split(separator: ".").map(String.init)
                for component in rest where isTeamIdentifier(component) {
                    add(declaredAppGroupID + "." + component)
                }
                // Formes connues sans motif d'équipe reconnaissable :
                // app `…app.<X>`, extension `…app.CadenceWidget.<X>`
                // ou `…app.<X>.CadenceWidget`.
                let known = rest.filter { $0 != "CadenceWidget" }
                if known.count == 1 {
                    add(declaredAppGroupID + "." + known[0])
                }
            }
        }

        // 3. Groupe déclaré, signature classique.
        add(declaredAppGroupID)
        return candidates
    }

    /// Un identifiant d'équipe Apple : 10 caractères,
    /// lettres majuscules et chiffres, au moins un de chaque.
    static func isTeamIdentifier(_ component: String) -> Bool {
        guard component.count == 10 else { return false }
        var hasLetter = false
        var hasDigit = false
        for character in component {
            if character.isNumber {
                hasDigit = true
            } else if character.isLetter, character.isUppercase {
                hasLetter = true
            } else {
                return false
            }
        }
        return hasLetter && hasDigit
    }

    /// Le groupe réellement provisionné pour ce processus,
    /// ou nil si aucun conteneur n'est accordé. Sur iOS,
    /// `containerURL` est nil pour un groupe non accordé :
    /// c'est le test d'entitlement fiable.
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

    /// Conteneurs de tous les candidats accordés, sans doublon
    /// de chemin : lectures et écritures défensives.
    static var allContainerURLs: [URL] {
        var seen: Set<String> = []
        var urls: [URL] = []
        for id in appGroupCandidates {
            guard let url = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: id
            ), !seen.contains(url.path) else { continue }
            seen.insert(url.path)
            urls.append(url)
        }
        return urls
    }

    public static var snapshotURL: URL? {
        containerURL?.appendingPathComponent("widget-snapshot.json")
    }

    /// Préférences partagées du groupe résolu (destination en
    /// attente du contrôle Centre de l'iPhone, notamment).
    public static var sharedDefaults: UserDefaults? {
        resolvedAppGroupID.flatMap { UserDefaults(suiteName: $0) }
    }

    /// Suites de tous les candidats : écrire partout, l'app
    /// lira celle qu'elle résout de son côté.
    static var allSharedDefaults: [UserDefaults] {
        // Seulement les suites réellement accordées : écrire
        // dans une suite non provisionnée déposerait la valeur
        // dans les préférences privées du processus, que l'app
        // ne lira jamais.
        appGroupCandidates.compactMap { id in
            guard FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: id
            ) != nil else { return nil }
            return UserDefaults(suiteName: id)
        }
    }

    /// Demande l'écran de capture au prochain premier plan
    /// (contrôle Centre de l'iPhone, bouton Action). Écrit
    /// dans toutes les suites candidates ; retourne false si
    /// aucun groupe n'est accordé.
    @discardableResult
    public static func requestCaptureDestination() -> Bool {
        let suites = allSharedDefaults
        guard resolvedAppGroupID != nil, !suites.isEmpty else { return false }
        for suite in suites {
            suite.set("capture", forKey: pendingDestinationKey)
        }
        return true
    }

    /// Liens profonds ouverts par le widget et le contrôle.
    /// v23 : deux pages, `cadence://write` et `cadence://notes`.
    /// Les anciens liens (today, library, capture/…) restent
    /// acceptés en repli : un widget ou un raccourci d'une version
    /// précédente ne doit jamais tomber dans le vide.
    /// `cadence://capture/dictate|photo` ouvre la page Écrire
    /// directement dans le mode demandé.
    public enum DeepLink: String {
        case write = "cadence://write"
        case notes = "cadence://notes"
        case today = "cadence://today"
        case library = "cadence://library"
        case capture = "cadence://capture"
        case captureWrite = "cadence://capture/write"
        case captureDictate = "cadence://capture/dictate"
        case capturePhoto = "cadence://capture/photo"

        public var url: URL { URL(string: rawValue)! }

        public init?(url: URL) {
            guard url.scheme?.lowercased() == "cadence" else { return nil }
            let host = url.host?.lowercased()
            let path = url.pathComponents.dropFirst()
                .map { $0.lowercased() }
            // Forme tolérée : cadence:///capture/write
            let route = host.flatMap { $0.isEmpty ? nil : $0 }
                ?? path.first
            let detail = host == nil || host?.isEmpty == true
                ? path.dropFirst().first
                : path.first
            switch route {
            case "write", "ecrire": self = .write
            case "notes": self = .notes
            case "today": self = .today
            case "library", "archive": self = .library // archive = lien legacy v21
            case "capture":
                let mode = detail ?? URLComponents(
                    url: url, resolvingAgainstBaseURL: false
                )?.queryItems?.first { $0.name == "mode" }?.value?
                    .lowercased()
                switch mode {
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

    /// En retard : tâche datée, heure passée ou jour passé.
    /// Un rendez-vous passé n'est pas « en retard », il est fini.
    public func isOverdue(at now: Date) -> Bool {
        guard !isEvent, let date else { return false }
        if hasTime { return date < now }
        return date < Calendar.current.startOfDay(for: now)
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

    /// Écriture atomique dans tous les conteneurs accordés.
    /// Retourne false si aucun n'accepte : l'appelant ne doit
    /// ni planter ni promettre le widget. Protection jusqu'au
    /// premier déverrouillage : le widget verrouillé reste
    /// lisible après le premier déverrouillage du matin.
    @discardableResult
    public func write() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        var written = false
        for container in CadenceShared.allContainerURLs {
            let url = container.appendingPathComponent("widget-snapshot.json")
            do {
                try data.write(to: url, options: [
                    .atomic,
                    .completeFileProtectionUntilFirstUserAuthentication,
                ])
                written = true
            } catch {
                continue
            }
        }
        return written
    }

    /// Lecture défensive : tous les conteneurs candidats sont
    /// balayés, l'instantané le plus récent gagne. Un
    /// instantané daté loin dans le futur (horloge déréglée)
    /// est ignoré plutôt que figé à l'écran.
    public static func read() -> WidgetSnapshot? {
        var best: WidgetSnapshot?
        let horizon = Date().addingTimeInterval(24 * 3600)
        for container in CadenceShared.allContainerURLs {
            let url = container.appendingPathComponent("widget-snapshot.json")
            guard let data = try? Data(contentsOf: url),
                  let snapshot = try? JSONDecoder().decode(
                      WidgetSnapshot.self, from: data
                  ),
                  snapshot.generatedAt <= horizon
            else { continue }
            if best == nil || snapshot.generatedAt > best!.generatedAt {
                best = snapshot
            }
        }
        return best
    }

    /// Le même instantané, relu à l'instant `now` : les listes
    /// sont re-triées par jour réel. Sans cela, un instantané
    /// écrit hier soir présente ses rendez-vous passés comme
    /// « aujourd'hui » tant que l'app n'a pas republié — le
    /// widget a l'air cassé alors qu'il est juste périmé.
    /// Règles, miroir de l'app : une tâche en retard reste à
    /// faire, un rendez-vous d'un jour passé disparaît, un
    /// rendez-vous d'aujourd'hui déjà passé reste visible
    /// (le fil du jour montre la journée qui avance), ce qui
    /// était « à venir » devient « aujourd'hui » à minuit.
    /// Le brief d'un autre jour est tu plutôt que répété.
    public func normalized(for now: Date) -> WidgetSnapshot {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(
            byAdding: .day, value: 1, to: todayStart
        ) ?? todayStart

        var seen: Set<UUID> = []
        var all: [WidgetItem] = []
        for item in todayItems + upcomingItems
            + (nextItem.map { [$0] } ?? [])
        where !seen.contains(item.id) {
            seen.insert(item.id)
            all.append(item)
        }

        var today: [WidgetItem] = []
        var upcoming: [WidgetItem] = []
        for item in all {
            guard let date = item.date else {
                today.append(item)
                continue
            }
            if date >= tomorrowStart {
                upcoming.append(item)
            } else if item.isEvent, date < todayStart {
                continue
            } else {
                today.append(item)
            }
        }
        let order: (WidgetItem, WidgetItem) -> Bool = { lhs, rhs in
            let left = lhs.date ?? .distantFuture
            let right = rhs.date ?? .distantFuture
            if left != right { return left < right }
            return lhs.title < rhs.title
        }
        today.sort(by: order)
        upcoming.sort(by: order)

        let sameDay = calendar.isDate(generatedAt, inSameDayAs: now)
        return WidgetSnapshot(
            generatedAt: generatedAt,
            brief: sameDay ? brief : "",
            todayItems: today,
            upcomingItems: upcoming,
            nextItem: upcoming.first,
            // Même jour : les compteurs de l'app font foi (les
            // listes sont tronquées). Autre jour : seuls les
            // éléments visibles sont comptés, jamais un total
            // hérité d'hier présenté comme celui d'aujourd'hui.
            todayCount: sameDay ? max(todayCount, today.count) : today.count,
            upcomingCount: sameDay
                ? max(upcomingCount, upcoming.count) : upcoming.count
        )
    }

    /// Prochaine échéance réelle à l'instant `now` : le premier
    /// élément daté encore à venir, aujourd'hui compris, sinon
    /// la première chose du jour (en retard ou sans heure).
    public func nextDeadline(at now: Date) -> WidgetItem? {
        // Un retard prime sur la prochaine échéance : c'est lui
        // qu'il faut voir en premier sur le petit widget.
        if let overdue = todayItems
            .filter({ $0.isOverdue(at: now) })
            .min(by: { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }) {
            return overdue
        }
        let dated = (todayItems + upcomingItems)
            .filter { item in
                guard let date = item.date else { return false }
                return item.hasTime ? date >= now : date >= Calendar.current
                    .startOfDay(for: now)
            }
            .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        return dated.first ?? todayItems.first ?? upcomingItems.first
    }

    /// Retrait optimiste après une complétion depuis le widget :
    /// la ligne disparaît tout de suite, l'app applique l'action
    /// en attente à sa prochaine ouverture et republie la vérité.
    @discardableResult
    public mutating func removeItem(id: UUID) -> Bool {
        let wasToday = todayItems.contains { $0.id == id }
        let wasUpcoming = !wasToday && upcomingItems.contains { $0.id == id }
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

    /// Données d'exemple pour la galerie : la vraie liste, sur
    /// des heures relatives à l'instant d'affichage — jamais
    /// un rendez-vous déjà passé à 21 h dans l'aperçu.
    public static var sample: WidgetSnapshot {
        let calendar = Calendar.current
        let now = Date()
        func soon(_ minutes: Int) -> Date {
            now.addingTimeInterval(TimeInterval(minutes * 60))
        }
        func tomorrowAt(_ hour: Int, _ minute: Int) -> Date {
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)
                ?? now
            return calendar.date(
                bySettingHour: hour, minute: minute, second: 0, of: tomorrow
            ) ?? tomorrow
        }
        let today = [
            WidgetItem(
                title: "Relire le compte rendu",
                kindLabel: "Tâche",
                date: soon(50),
                hasTime: true,
                isHighPriority: true
            ),
            WidgetItem(
                title: "Appeler le dentiste",
                kindLabel: "Tâche",
                date: nil,
                hasTime: false,
                isHighPriority: false
            ),
            WidgetItem(
                title: "Point avec Léa",
                kindLabel: "Rendez-vous",
                date: soon(160),
                hasTime: true,
                isHighPriority: false,
                isEvent: true
            ),
        ]
        let upcoming = [
            WidgetItem(
                title: "Préparer la présentation",
                kindLabel: "Tâche",
                date: tomorrowAt(9, 0),
                hasTime: false,
                isHighPriority: false
            ),
            WidgetItem(
                title: "Train pour Lyon",
                kindLabel: "Rendez-vous",
                date: tomorrowAt(7, 42),
                hasTime: true,
                isHighPriority: false,
                isEvent: true
            ),
        ].sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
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
///
/// v21 : un fichier par action dans `widget-pending-actions/`.
/// L'ancienne file unique se lisait-modifiait-réécrivait des
/// deux côtés : un dépôt du widget pendant que l'app purgeait
/// la file pouvait perdre l'action. Ici, déposer crée son
/// fichier, purger ne supprime que les identifiants appliqués.
/// L'ancienne file v20 reste lue et purgée (compatibilité).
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

    private static let directoryName = "widget-pending-actions"
    private static let legacyFileName = "widget-pending-actions.json"

    /// Dépose l'action dans tous les conteneurs accordés.
    /// False si aucun n'accepte (le widget le dit honnêtement
    /// en ne retirant pas la ligne). Un double appui sur la
    /// même case ne dépose pas deux fois.
    @discardableResult
    public func enqueue() -> Bool {
        if Self.readAll().contains(where: {
            $0.kind == kind && $0.itemID == itemID
        }) {
            return true
        }
        guard let data = try? JSONEncoder().encode(self) else { return false }
        var written = false
        for container in CadenceShared.allContainerURLs {
            let directory = container.appendingPathComponent(
                Self.directoryName, isDirectory: true
            )
            do {
                try FileManager.default.createDirectory(
                    at: directory, withIntermediateDirectories: true
                )
                try data.write(
                    to: directory.appendingPathComponent(
                        id.uuidString + ".json"
                    ),
                    options: [
                        .atomic,
                        .completeFileProtectionUntilFirstUserAuthentication,
                    ]
                )
                written = true
            } catch {
                continue
            }
        }
        return written
    }

    /// Actions en attente, tous conteneurs confondus,
    /// dédoublonnées par identifiant, plus anciennes d'abord.
    public static func readAll() -> [PendingWidgetAction] {
        var seen: Set<UUID> = []
        var actions: [PendingWidgetAction] = []
        func collect(_ action: PendingWidgetAction) {
            guard !seen.contains(action.id) else { return }
            seen.insert(action.id)
            actions.append(action)
        }
        for container in CadenceShared.allContainerURLs {
            let directory = container.appendingPathComponent(
                directoryName, isDirectory: true
            )
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil
            )) ?? []
            for file in files where file.pathExtension == "json" {
                guard let data = try? Data(contentsOf: file),
                      let action = try? JSONDecoder().decode(
                          PendingWidgetAction.self, from: data
                      )
                else { continue }
                collect(action)
            }
            for action in readLegacyQueue(from: container) {
                collect(action)
            }
        }
        return actions.sorted { $0.createdAt < $1.createdAt }
    }

    /// Retire les actions appliquées, de tous les conteneurs,
    /// fichiers v21 et file héritée v20 compris.
    public static func clear(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for container in CadenceShared.allContainerURLs {
            let directory = container.appendingPathComponent(
                directoryName, isDirectory: true
            )
            for id in ids {
                try? FileManager.default.removeItem(
                    at: directory.appendingPathComponent(
                        id.uuidString + ".json"
                    )
                )
            }
            let legacy = container.appendingPathComponent(legacyFileName)
            let remaining = readLegacyQueue(from: container)
                .filter { !ids.contains($0.id) }
            if remaining.isEmpty {
                try? FileManager.default.removeItem(at: legacy)
            } else if let data = try? JSONEncoder().encode(remaining) {
                try? data.write(to: legacy, options: .atomic)
            }
        }
    }

    private static func readLegacyQueue(
        from container: URL
    ) -> [PendingWidgetAction] {
        let url = container.appendingPathComponent(legacyFileName)
        guard let data = try? Data(contentsOf: url),
              let queue = try? JSONDecoder().decode(
                  [PendingWidgetAction].self, from: data
              )
        else { return [] }
        return queue
    }
}
