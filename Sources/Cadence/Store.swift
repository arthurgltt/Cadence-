import CadenceShared
import Foundation
import Observation
import UserNotifications
import WidgetKit

enum Appearance: String, CaseIterable, Sendable {
    case system
    case light
    case dark

    var label: String {
        switch self {
        case .system: "Système"
        case .light: "Clair"
        case .dark: "Sombre"
        }
    }
}

/// État central de l'app : données, persistance locale, réglages, notifications.
/// Tout vit sur l'appareil, dans un fichier JSON d'Application Support.
@MainActor
@Observable
final class AppStore {
    private(set) var data = AppData()

    // Réglages (persistés dans UserDefaults)
    var appearance: Appearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }
    var hapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: "hapticsEnabled") }
    }
    /// Effets sonores générés (v24) : activés par défaut,
    /// catégorie ambient — muets en mode silencieux.
    var soundsEnabled: Bool {
        didSet { UserDefaults.standard.set(soundsEnabled, forKey: "soundsEnabled") }
    }
    /// Ambiance générative douce (v24) : désactivée par défaut.
    var ambienceEnabled: Bool {
        didSet { UserDefaults.standard.set(ambienceEnabled, forKey: "ambienceEnabled") }
    }
    var dailyReminderEnabled: Bool {
        didSet {
            UserDefaults.standard.set(dailyReminderEnabled, forKey: "dailyReminderEnabled")
            Task { await refreshDailyReminder() }
        }
    }
    var dailyReminderHour: Int {
        didSet {
            UserDefaults.standard.set(dailyReminderHour, forKey: "dailyReminderHour")
            Task { await refreshDailyReminder() }
        }
    }
    var dailyReminderMinute: Int {
        didSet {
            UserDefaults.standard.set(dailyReminderMinute, forKey: "dailyReminderMinute")
            Task { await refreshDailyReminder() }
        }
    }

    /// Mode validation : désactivé par défaut (v2). Quand il est actif,
    /// les cartes attendent un swipe avant d'être rangées.
    var validationMode: Bool {
        didSet {
            UserDefaults.standard.set(validationMode, forKey: "validationMode")
            // Désactiver le mode range immédiatement les cartes en
            // attente : rien ne reste coincé sans badge ni swipe.
            if !validationMode {
                var changed = false
                for index in data.items.indices where data.items[index].status == .pending {
                    data.items[index].status = .accepted
                    changed = true
                }
                if changed {
                    save()
                    for item in data.items where item.status == .accepted {
                        Task { await refreshNotification(for: item) }
                    }
                }
            }
        }
    }

    /// Dernier message d'erreur à présenter à l'utilisateur.
    var errorMessage: String?

    /// Toast éphémère après une capture organisée, avec annulation en un geste.
    struct Toast: Equatable {
        enum Action: Equatable { case capture, completion, deletion, postpone }
        var message: String
        var captureID: UUID
        var itemIDs: [UUID]
        var action: Action = .capture
        /// Instantané de la carte supprimée ou reportée, pour
        /// l'annulation à l'identique.
        var deletedItem: ActionItem?
        /// Position d'origine dans les données : l'annulation
        /// remet la carte exactement à sa place, pas en fin
        /// de liste (annulation v17, revue en entier).
        var deletedIndex: Int?
        /// Capture v23 : cartes réellement créées par le dépôt
        /// (sous-ensemble de `itemIDs`, qui porte aussi les
        /// mises à jour). Vide avec `previousSnapshots` vide =
        /// ancien toast, tout `itemIDs` est une création.
        var createdIDs: [UUID] = []
        /// Capture v23 : instantanés des notes mises à jour
        /// par le dépôt, restaurés à l'identique par
        /// `undoCapture` (date antérieure comprise).
        var previousSnapshots: [ActionItem] = []
        /// Naissance et durée : l'anneau de la pilule Annuler
        /// (Undo Pill) se vide exactement sur cette horloge.
        var createdAt: Date = Date()
        var duration: TimeInterval = 6
    }
    var toast: Toast?
    @ObservationIgnored private var toastExpiryTask: Task<Void, Never>?

    /// Horloge unique du toast (v17) : un seul minuteur, annulé
    /// dès qu'un nouveau toast remplace l'ancien ou que
    /// l'utilisateur annule. L'anneau de l'île et l'expiration
    /// partagent exactement `createdAt` + `duration`.
    func presentToast(_ toast: Toast) {
        toastExpiryTask?.cancel()
        self.toast = toast
        toastExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(toast.duration))
            guard !Task.isCancelled, self?.toast == toast else { return }
            self?.toast = nil
        }
    }

    func dismissToast() {
        toastExpiryTask?.cancel()
        toastExpiryTask = nil
        toast = nil
    }

    init() {
        let defaults = UserDefaults.standard
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        hapticsEnabled = defaults.object(forKey: "hapticsEnabled") as? Bool ?? true
        soundsEnabled = defaults.object(forKey: "soundsEnabled") as? Bool ?? true
        ambienceEnabled = defaults.object(forKey: "ambienceEnabled") as? Bool ?? false
        dailyReminderEnabled = defaults.object(forKey: "dailyReminderEnabled") as? Bool ?? false
        dailyReminderHour = defaults.object(forKey: "dailyReminderHour") as? Int ?? 8
        dailyReminderMinute = defaults.object(forKey: "dailyReminderMinute") as? Int ?? 0
        validationMode = defaults.object(forKey: "validationMode") as? Bool ?? false
        load()
        migrateFromV1()
        // v20 : actions demandées depuis le widget (tâches
        // terminées) appliquées dès le lancement, puis
        // instantané widget publié même sans modification
        // (premier ajout du widget, données anciennes).
        applyPendingWidgetActions()
        publishWidgetSnapshot(force: true)
    }

    // MARK: - Persistance

    private var dataURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Cadence", isDirectory: true)
            .appendingPathComponent("data.json")
    }

    private func load() {
        guard let raw = try? Data(contentsOf: dataURL),
              let decoded = try? JSONDecoder().decode(AppData.self, from: raw)
        else { return }
        data = decoded
    }

    /// Migrations douces, aucune donnée perdue :
    /// - v1 → v2 : sans mode validation, les cartes « en attente » sont rangées.
    /// - v4 : une carte restée « en organisation » (app fermée pendant le
    ///   traitement) se dépose nettoyée au lieu de disparaître.
    /// - v4 : les détails bruts hérités (« et anglais pour mercredi »)
    ///   sont nettoyés dans les données mêmes, pas seulement à l'affichage.
    /// - v5 : les cartes regroupées par date (« Pour jeudi histoire et
    ///   allemand ») sont séparées sujet par sujet et les titres bruts
    ///   reformulés, contexte gouvernant de la capture d'origine inclus.
    private func migrateFromV1() {
        var changed = false
        // v8 : les cartes parasites héritées (« Pour » datée vendredi,
        // constat de l'utilisateur) disparaissent au lancement, avec leur
        // rappel éventuel. Aucune carte au titre sans contenu réel
        // ne survit à la migration.
        let parasites = data.items.filter {
            FragmentCleaner.isParasiteTitle($0.title)
        }
        if !parasites.isEmpty {
            for parasite in parasites {
                UNUserNotificationCenter.current()
                    .removePendingNotificationRequests(
                        withIdentifiers: [parasite.id.uuidString]
                    )
            }
            data.items.removeAll {
                FragmentCleaner.isParasiteTitle($0.title)
            }
            changed = true
        }
        var migrated: [ActionItem] = []
        for var item in data.items {
            if item.kind == .task || item.kind == .event {
                let captureText = data.captures
                    .first { $0.id == item.captureID }?.text ?? ""
                let governing = FragmentCleaner.governingPrefix(
                    in: captureText
                )
                if let split = FragmentCleaner.coordinatedSubjects(item.title) {
                    let prefix = split.governing ?? governing
                    for (offset, subject) in split.subjects.enumerated() {
                        var copy = item
                        if offset > 0 { copy.id = UUID() }
                        copy.title = FragmentCleaner.title(
                            prefix: prefix, subject: subject
                        )
                        copy.detail = ""
                        migrated.append(copy)
                    }
                    changed = true
                    continue
                }
                let reformulated = FragmentCleaner.reformulatedTitle(
                    item.title, governing: governing
                )
                if reformulated != item.title {
                    item.title = reformulated
                    changed = true
                }
            }
            migrated.append(item)
        }
        if changed { data.items = migrated }
        for index in data.items.indices {
            if !validationMode, data.items[index].status == .pending {
                data.items[index].status = .accepted
                changed = true
            }
            if data.items[index].status == .organizing {
                data.items[index].status = validationMode ? .pending : .accepted
                data.items[index].isProvisional = false
                changed = true
            }
            let item = data.items[index]
            if item.kind == .task || item.kind == .event, !item.detail.isEmpty {
                let cleaned = FragmentCleaner.cleanedDetail(item.detail, title: item.title)
                if cleaned != item.detail {
                    data.items[index].detail = cleaned
                    changed = true
                }
            }
        }
        // v22 : une ancienne tâche courses avec liste en détail
        // devient une vraie liste cochable. Les brouillons sont
        // déjà devenus des notes au décodage (Models.swift).
        for index in data.items.indices {
            let item = data.items[index]
            if item.kind == .list, item.checklist.isEmpty, !item.detail.isEmpty {
                data.items[index].checklist =
                    ChecklistEntry.entries(fromDetail: item.detail)
                data.items[index].detail = ""
                changed = true
            } else if item.kind == .task,
                      item.title.lowercased().contains("courses"),
                      item.detail.contains(",") {
                data.items[index].kind = .list
                data.items[index].checklist =
                    ChecklistEntry.entries(fromDetail: item.detail)
                data.items[index].detail = ""
                changed = true
            }
        }
        if changed { save() }
    }

    /// Écriture synchrone et atomique : le fichier est petit, et un
    /// undo suivi d'une fermeture immédiate ne ressuscite rien.
    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: dataURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoded = try JSONEncoder().encode(data)
            try encoded.write(to: dataURL, options: .atomic)
        } catch {
            // La persistance ne doit jamais faire planter l'interface.
        }
        publishWidgetSnapshot()
    }

    // MARK: - Instantané widget (v20)

    @ObservationIgnored private var lastWidgetSnapshot: WidgetSnapshot?

    /// Dernier résultat d'écriture de l'instantané partagé,
    /// affiché tel quel en Réglages : jamais de promesse
    /// « prêt » si le conteneur n'a pas accepté l'écriture.
    private(set) var widgetSnapshotWritten = false

    /// Écrit l'instantané partagé (liste du jour + liste à
    /// venir) et recharge les timelines, uniquement si le
    /// contenu visible a changé — sauf `force` (lancement,
    /// retour au premier plan : le widget ne doit plus jamais
    /// rester sur son état d'accueil après une ouverture).
    /// Le groupe est résolu après réécriture SideStore
    /// (`ALTAppGroups`), pas seulement l'identifiant déclaré.
    func publishWidgetSnapshot(force: Bool = false) {
        let today = todayItems
        let upcoming = upcomingItems
        let snapshot = WidgetSnapshot(
            generatedAt: Date(),
            brief: brief,
            todayItems: today.prefix(6).map(widgetItem),
            upcomingItems: upcoming.prefix(8).map(widgetItem),
            nextItem: upcoming.first.map(widgetItem),
            todayCount: today.count,
            upcomingCount: upcoming.count
        )
        // generatedAt change toujours : comparer le contenu utile.
        if !force, let last = lastWidgetSnapshot,
           last.brief == snapshot.brief,
           last.todayItems == snapshot.todayItems,
           last.upcomingItems == snapshot.upcomingItems,
           last.nextItem == snapshot.nextItem,
           last.todayCount == snapshot.todayCount,
           last.upcomingCount == snapshot.upcomingCount {
            return
        }
        lastWidgetSnapshot = snapshot
        widgetSnapshotWritten = snapshot.write()
        if widgetSnapshotWritten {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func widgetItem(_ item: ActionItem) -> WidgetItem {
        WidgetItem(
            id: item.id,
            title: item.title,
            kindLabel: item.kind.label,
            date: item.date,
            hasTime: item.hasTime,
            isHighPriority: item.priority == .high,
            isEvent: !item.kind.isCheckable
        )
    }

    /// Applique les actions déposées par le widget (tâches
    /// terminées depuis la liste). Appelée au lancement et à
    /// chaque retour au premier plan ; republie ensuite
    /// l'instantané de vérité.
    func applyPendingWidgetActions() {
        let actions = PendingWidgetAction.readAll()
        guard !actions.isEmpty else { return }
        var changed = false
        for action in actions where action.kind == .complete {
            guard let index = data.items.firstIndex(where: {
                $0.id == action.itemID
            }), data.items[index].status == .accepted
            else { continue }
            data.items[index].status = .done
            changed = true
            let item = data.items[index]
            Task { await refreshNotification(for: item) }
        }
        PendingWidgetAction.clear(ids: Set(actions.map(\.id)))
        if changed {
            save()
        }
    }

    /// L'App Group réel (après réécriture SideStore) est-il
    /// disponible ? Affiché tel quel en Réglages.
    var widgetSharingAvailable: Bool {
        CadenceShared.containerURL != nil
    }

    /// Identifiant du groupe réellement provisionné, pour le
    /// diagnostic honnête en Réglages.
    var widgetGroupID: String? {
        CadenceShared.resolvedAppGroupID
    }

    // MARK: - Lectures dérivées

    var pendingItems: [ActionItem] {
        data.items
            .filter { $0.status == .pending }
            .sorted { $0.createdAt < $1.createdAt }
    }

    var acceptedItems: [ActionItem] {
        data.items
            .filter { $0.status == .accepted }
            .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    /// Aujourd'hui : daté du jour (tous types), en retard
    /// cochable, et tâche/liste sans date — ce qui demande
    /// une action maintenant. Note et idée sans date vivent
    /// en Bibliothèque, pas dans la journée.
    var todayItems: [ActionItem] {
        let calendar = Calendar.current
        return acceptedItems.filter { item in
            guard let date = item.date else {
                return item.kind == .task || item.kind == .list
            }
            if calendar.isDateInToday(date) { return true }
            return item.kind.isCheckable && date < Date()
        }
    }

    /// Le Fil : tout le daté après aujourd'hui, tous types.
    var upcomingItems: [ActionItem] {
        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(
            for: calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        )
        return acceptedItems.filter { item in
            guard let date = item.date else { return false }
            return date >= tomorrow
        }
    }

    var upcomingSoonItems: [ActionItem] { upcomingItems }

    /// Bibliothèque, actifs : ce qui n'est ni aujourd'hui ni
    /// dans le Fil — notes, idées, listes et tâches sans date
    /// déjà rangées ailleurs exclues, événements passés.
    /// Terminé est séparé, jamais mélangé aux actifs.
    var libraryItems: [ActionItem] {
        let placed = Set(todayItems.map(\.id) + upcomingItems.map(\.id))
        return acceptedItems
            .filter { !placed.contains($0.id) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var doneItems: [ActionItem] {
        data.items
            .filter { $0.status == .done }
            .sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: Lecture Notes (v23 : Écrire / Notes seulement)
    //
    // `todayItems`, `upcomingItems`, `libraryItems` et `brief`
    // restent tels quels : le widget (instantané partagé) et
    // les App Intents les lisent. La vue Notes consomme les
    // lectures ci-dessous, qui partitionnent les notes rangées
    // sans doublon ni oubli : jour, futur par date, sans date,
    // passé ; les terminées restent séparées (`doneItems`).

    /// Jour : aujourd'hui et retards cochables (= `todayItems`).
    var notesToday: [ActionItem] { todayItems }

    /// Futur daté, par date croissante (= `upcomingItems`).
    var notesUpcoming: [ActionItem] { upcomingItems }

    /// Sans date et hors du jour (notes et idées), récentes d'abord.
    var notesUndated: [ActionItem] {
        let placed = Set(todayItems.map(\.id))
        return acceptedItems
            .filter { $0.date == nil && !placed.contains($0.id) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Datées passées hors du jour (événements, notes),
    /// plus récentes d'abord.
    var notesPast: [ActionItem] {
        let placed = Set(todayItems.map(\.id) + upcomingItems.map(\.id))
        return acceptedItems
            .filter { $0.date != nil && !placed.contains($0.id) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// Toutes les notes rangées, dans l'ordre de lecture v23 :
    /// jour, futur par date, sans date, passé. Terminées à
    /// part (`doneItems`), jamais mélangées.
    var notesOrdered: [ActionItem] {
        notesToday + notesUpcoming + notesUndated + notesPast
    }

    /// Lieu de destination d'un élément rangé (v23 : deux
    /// onglets, 0 Écrire, 1 Notes). Tout ce qui se dépose va
    /// dans Notes ; la recomposition vise l'onglet 1.
    func destinationTab(for item: ActionItem) -> Int {
        _ = item
        return 1
    }

    /// Capture source d'un élément, pour la ligne
    /// « depuis votre capture de 19:44 » sur chaque ligne.
    func capture(for item: ActionItem) -> CaptureRecord? {
        guard let captureID = item.captureID else { return nil }
        return data.captures.first { $0.id == captureID }
    }

    // MARK: - Mutations

    func completeOnboarding() {
        data.hasCompletedOnboarding = true
        save()
    }

    @discardableResult
    func addCapture(text: String, source: CaptureSource) -> CaptureRecord {
        let record = CaptureRecord(text: text, source: source)
        data.captures.insert(record, at: 0)
        save()
        return record
    }

    func addItems(_ items: [ActionItem]) {
        // v8 : rien de parasite n'entre dans les données, jamais.
        let items = items.filter {
            !FragmentCleaner.isParasiteTitle($0.title)
        }
        data.items.append(contentsOf: items)
        save()
        for item in items {
            Task { await refreshNotification(for: item) }
        }
    }

    /// Résultat d'un dépôt final (v23) : ce qui a été créé,
    /// ce qui a été mis à jour, et les instantanés antérieurs
    /// pour l'annulation. Le toast et `undoCapture` en vivent.
    struct DepositOutcome: Equatable {
        var finalIDs: [UUID] = []
        var createdIDs: [UUID] = []
        var updatedIDs: [UUID] = []
        var previousSnapshots: [ActionItem] = []
    }

    /// Le modèle a fini : les cartes provisoires d'une capture
    /// sont remplacées par les cartes enrichies. Dépôt v23 :
    /// une carte qui reprend le titre exact d'une note active
    /// la met à jour au lieu de la doubler (règle exacte dans
    /// `CaptureDeposit`), les autres sont créées.
    @discardableResult
    func replaceProvisional(
        captureID: UUID,
        provisionalIDs: [UUID],
        with enriched: [ActionItem]
    ) -> DepositOutcome {
        let createdAt = data.items.first { provisionalIDs.contains($0.id) }?.createdAt ?? Date()
        data.items.removeAll { provisionalIDs.contains($0.id) }
        var final = enriched.filter {
            !FragmentCleaner.isParasiteTitle($0.title)
        }
        for index in final.indices {
            final[index].createdAt = createdAt
        }
        return deposit(final, captureID: captureID)
    }

    /// Les provisoires se déposent nettoyées (modèle sans
    /// résultat, en échec ou en timeout) : jamais de scorie,
    /// jamais de perte — et même dépôt v23 que le chemin
    /// modèle, mise à jour comprise.
    @discardableResult
    func finalizeProvisional(
        ids: [UUID], status: ItemStatus
    ) -> DepositOutcome {
        var final = data.items.filter { ids.contains($0.id) }
        guard let captureID = final.first?.captureID else {
            // Sans capture d'origine (ne devrait pas arriver) :
            // dépôt sur place, rien ne reste en organisation.
            for index in data.items.indices
            where ids.contains(data.items[index].id) {
                data.items[index].isProvisional = false
                data.items[index].status = status
            }
            save()
            return DepositOutcome(
                finalIDs: final.map(\.id), createdIDs: final.map(\.id)
            )
        }
        data.items.removeAll { ids.contains($0.id) }
        for index in final.indices {
            final[index].isProvisional = false
            final[index].status = status
            if final[index].kind == .task || final[index].kind == .event {
                final[index].detail = FragmentCleaner.cleanedDetail(
                    final[index].detail, title: final[index].title
                )
            }
        }
        final.removeAll { FragmentCleaner.isParasiteTitle($0.title) }
        return deposit(final, captureID: captureID)
    }

    /// Dépôt commun : déduplication/mise à jour déterministe,
    /// persistance, rappels reprogrammés pour les cartes
    /// déposées (créées et mises à jour).
    private func deposit(
        _ final: [ActionItem], captureID: UUID
    ) -> DepositOutcome {
        let result = CaptureDeposit.deposit(
            existing: data.items, incoming: final, captureID: captureID
        )
        data.items = result.items
        save()
        for item in data.items where result.finalIDs.contains(item.id) {
            Task { await refreshNotification(for: item) }
        }
        return DepositOutcome(
            finalIDs: result.finalIDs,
            createdIDs: result.createdIDs,
            updatedIDs: result.updatedIDs,
            previousSnapshots: result.previousSnapshots
        )
    }

    /// Annulation d'une capture depuis le toast (v23) :
    /// créations retirées, notes mises à jour restaurées à
    /// l'identique (état antérieur, date comprise), capture
    /// retirée, rappels reprogrammés sur l'état restauré.
    /// Ancien toast sans instantanés : tout est création.
    func undoCapture(_ toast: Toast) {
        let createdIDs = toast.createdIDs.isEmpty
            && toast.previousSnapshots.isEmpty
            ? toast.itemIDs
            : toast.createdIDs
        for id in createdIDs {
            UNUserNotificationCenter.current()
                .removePendingNotificationRequests(withIdentifiers: [id.uuidString])
        }
        data.items = CaptureDeposit.undo(
            items: data.items,
            createdIDs: createdIDs,
            previousSnapshots: toast.previousSnapshots
        )
        data.captures.removeAll { $0.id == toast.captureID }
        dismissToast()
        save()
        for snapshot in toast.previousSnapshots {
            Task { await refreshNotification(for: snapshot) }
        }
    }

    func toggleChecklistEntry(_ entryID: UUID, in item: ActionItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }),
              let entryIndex = data.items[index].checklist
                .firstIndex(where: { $0.id == entryID })
        else { return }
        data.items[index].checklist[entryIndex].isDone.toggle()
        save()
    }

    func updateItem(_ item: ActionItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        data.items[index] = item
        save()
        Task { await refreshNotification(for: item) }
    }

    /// Toast d'annulation d'une complétion (v14) : la carte a
    /// disparu vers la Bibliothèque, on peut la faire revenir quelques
    /// secondes. Un seul toast à la fois, comme pour les captures.
    func showCompletionToast(for item: ActionItem) {
        presentToast(Toast(
            message: "Terminé",
            captureID: item.captureID ?? item.id,
            itemIDs: [item.id],
            action: .completion,
            deletedItem: item
        ))
    }

    func undoCompletion(_ toast: Toast) {
        dismissToast()
        // Instantané exact d'avant la complétion : statut, date,
        // priorité, détail — la carte revient à l'identique, à
        // sa place (les listes trient par date/création).
        if let snapshot = toast.deletedItem,
           let index = data.items.firstIndex(where: { $0.id == snapshot.id }) {
            data.items[index] = snapshot
            save()
            Task { await refreshNotification(for: snapshot) }
        } else {
            for id in toast.itemIDs {
                if let item = data.items.first(where: { $0.id == id }) {
                    setStatus(.accepted, for: item)
                }
            }
        }
    }

    func setStatus(_ status: ItemStatus, for item: ActionItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        data.items[index].status = status
        let updated = data.items[index]
        save()
        Task { await refreshNotification(for: updated) }
    }

    func deleteItem(_ item: ActionItem) {
        data.items.removeAll { $0.id == item.id }
        save()
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [item.id.uuidString])
    }

    /// Suppression avec annulation (v15, swipe) : la carte part,
    /// l'île propose « Annuler » quelques secondes, l'instantané
    /// la restaure à l'identique, notification comprise.
    func deleteItemWithUndo(_ item: ActionItem) {
        let index = data.items.firstIndex(where: { $0.id == item.id })
        deleteItem(item)
        presentToast(Toast(
            message: "Supprimé",
            captureID: item.captureID ?? item.id,
            itemIDs: [item.id],
            action: .deletion,
            deletedItem: item,
            deletedIndex: index
        ))
    }

    func undoDeletion(_ toast: Toast) {
        dismissToast()
        if let item = toast.deletedItem,
           !data.items.contains(where: { $0.id == item.id }) {
            let index = min(
                max(toast.deletedIndex ?? data.items.count, 0),
                data.items.count
            )
            data.items.insert(item, at: index)
            save()
            Task { await refreshNotification(for: item) }
        }
    }

    /// Report à demain (v16, bulle Reporter du swipe, principe
    /// Snooze de Task Row) : la date avance d'un jour, même
    /// heure, notification reprogrammée, annulation à
    /// l'identique via la pilule.
    func postponeItemWithUndo(_ item: ActionItem) {
        guard let date = item.date,
              let tomorrow = Calendar.current.date(
                  byAdding: .day, value: 1, to: date
              )
        else { return }
        var updated = item
        updated.date = tomorrow
        updateItem(updated)
        presentToast(Toast(
            message: "Reporté à demain",
            captureID: item.captureID ?? item.id,
            itemIDs: [item.id],
            action: .postpone,
            deletedItem: item
        ))
    }

    func undoPostpone(_ toast: Toast) {
        dismissToast()
        if let item = toast.deletedItem,
           data.items.contains(where: { $0.id == item.id }) {
            updateItem(item)
        }
    }

    func deleteCapture(_ capture: CaptureRecord) {
        data.captures.removeAll { $0.id == capture.id }
        save()
    }

    /// Brief du jour, déterministe : construit depuis les données réelles
    /// affichées à l'écran, donc toujours cohérent avec elles. Court,
    /// sans répéter la date, sans jargon interne. (Constat v1 : le brief
    /// généré par le modèle était verbeux et parfois contradictoire.)
    var brief: String {
        let today = todayItems
        if today.count == 1, let first = today.first {
            return "Aujourd'hui : \(first.title.lowercasedFirst)."
        }
        if today.count > 1 {
            let first = today.first { $0.priority == .high } ?? today[0]
            return "\(today.count) choses aujourd'hui, d'abord \(first.title.lowercasedFirst)."
        }
        if let next = upcomingItems.first, let date = next.date {
            let time = next.hasTime
                ? " à \(date.formatted(date: .omitted, time: .shortened))" : ""
            return "Prochaine échéance : \(next.title.lowercasedFirst), \(AIService.longDay(date))\(time)."
        }
        return ""
    }

    // MARK: - Notifications locales

    /// Programme (ou retire) le rappel d'un élément validé et daté dans le futur.
    func refreshNotification(for item: ActionItem) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [item.id.uuidString])

        guard item.status == .accepted,
              item.kind == .task || item.kind == .event,
              let date = item.date,
              date > Date()
        else { return }

        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
        else { return }
        // La carte a pu être annulée ou supprimée pendant l'attente.
        guard data.items.contains(where: {
            $0.id == item.id && $0.status == .accepted
        }) else { return }

        let content = UNMutableNotificationContent()
        content.title = item.kind == .event ? "Rendez-vous" : "Échéance"
        content.body = item.title
        content.sound = .default

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: date
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(
            identifier: item.id.uuidString,
            content: content,
            trigger: trigger
        )
        try? await center.add(request)
    }

    /// Demande l'autorisation de notifications, au moment où elle devient utile.
    func requestNotificationAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        default:
            return false
        }
    }

    private func refreshDailyReminder() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["cadence.daily-reminder"])
        guard dailyReminderEnabled else { return }
        guard await requestNotificationAuthorization() else {
            dailyReminderEnabled = false
            errorMessage = "Les notifications sont refusées pour Cadence. Vous pouvez les autoriser dans Réglages."
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "Cadence"
        content.body = "Votre brief du matin vous attend."
        content.sound = .default

        var components = DateComponents()
        components.hour = dailyReminderHour
        components.minute = dailyReminderMinute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(
            identifier: "cadence.daily-reminder",
            content: content,
            trigger: trigger
        )
        try? await center.add(request)
    }

    // MARK: - Export Markdown

    func exportMarkdown() -> URL? {
        var lines: [String] = ["# Cadence — export du \(AIService.dateContext(Date()))", ""]

        func section(_ title: String, _ items: [ActionItem]) {
            guard !items.isEmpty else { return }
            lines.append("## \(title)")
            lines.append("")
            for item in items {
                var line = "- [\(item.kind.label)] \(item.title)"
                if let date = item.date {
                    line += " — \(AIService.shortDate(date, hasTime: item.hasTime))"
                }
                lines.append(line)
                if !item.detail.isEmpty {
                    lines.append("  \(item.detail)")
                }
                for entry in item.checklist {
                    lines.append("  - [\(entry.isDone ? "x" : " ")] \(entry.title)")
                }
            }
            lines.append("")
        }

        section("À valider", pendingItems)
        section("Rangées", acceptedItems)
        section("Terminées", doneItems)

        if !data.captures.isEmpty {
            lines.append("## Captures")
            lines.append("")
            for capture in data.captures {
                lines.append("- (\(capture.source.label), \(AIService.shortDate(capture.createdAt))) \(capture.text)")
            }
            lines.append("")
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cadence-export.md")
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}


extension String {
    /// Première lettre en minuscule, pour insérer un titre dans une phrase.
    var lowercasedFirst: String {
        guard let first else { return self }
        return first.lowercased() + dropFirst()
    }
}
