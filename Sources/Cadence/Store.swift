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
            isEvent: item.kind == .event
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

    /// Tâches et rendez-vous du jour (validés), dans l'ordre chronologique.
    var todayItems: [ActionItem] {
        let calendar = Calendar.current
        return acceptedItems.filter { item in
            guard item.kind == .task || item.kind == .event else { return false }
            guard let date = item.date else { return item.kind == .task }
            if calendar.isDateInToday(date) { return true }
            // Une tâche en retard reste à faire ; un rendez-vous passé
            // est terminé de fait, il vit dans l'Archive.
            return item.kind == .task && date < Date()
        }
    }

    /// Éléments à venir après aujourd'hui.
    var upcomingItems: [ActionItem] {
        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        return acceptedItems.filter { item in
            guard item.kind == .task || item.kind == .event,
                  let date = item.date else { return false }
            return date >= tomorrow
        }
    }

    /// À venir proche (7 jours) : la part d'Aujourd'hui qui regarde devant,
    /// sans dupliquer toute l'Archive.
    var upcomingSoonItems: [ActionItem] {
        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(
            for: calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        )
        let horizon = calendar.date(byAdding: .day, value: 8, to: calendar.startOfDay(for: Date()))
            ?? .distantFuture
        return acceptedItems.filter { item in
            guard item.kind == .task || item.kind == .event,
                  let date = item.date else { return false }
            return date >= tomorrow && date < horizon
        }
    }

    /// Archive : tout ce qui a été organisé et terminé, du plus récent
    /// au plus ancien. Aujourd'hui est la vue du jour ; l'Archive est
    /// l'historique complet et cherchable — un seul endroit par information.
    var archiveItems: [ActionItem] {
        data.items
            .filter { $0.status == .accepted || $0.status == .done }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var draftsAndNotes: [ActionItem] {
        acceptedItems.filter { $0.kind == .draft || $0.kind == .note }
    }

    var doneItems: [ActionItem] {
        data.items
            .filter { $0.status == .done }
            .sorted { $0.createdAt > $1.createdAt }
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

    /// Le modèle a fini : les cartes provisoires d'une capture sont
    /// remplacées par les cartes enrichies, au même endroit du flux.
    /// Si le modèle n'a rien trouvé de mieux, les provisoires deviennent
    /// définitives telles quelles.
    func replaceProvisional(
        captureID: UUID,
        provisionalIDs: [UUID],
        with enriched: [ActionItem]
    ) -> [UUID] {
        let createdAt = data.items.first { provisionalIDs.contains($0.id) }?.createdAt ?? Date()
        data.items.removeAll { provisionalIDs.contains($0.id) }
        var final = enriched.filter {
            !FragmentCleaner.isParasiteTitle($0.title)
        }
        for index in final.indices {
            final[index].createdAt = createdAt
        }
        data.items.append(contentsOf: final)
        save()
        for item in final {
            Task { await refreshNotification(for: item) }
        }
        return final.map(\.id)
    }

    /// Les provisoires se déposent nettoyées (modèle sans résultat,
    /// en échec ou en timeout) : jamais de scorie, jamais de perte.
    func finalizeProvisional(ids: [UUID], status: ItemStatus) {
        for index in data.items.indices where ids.contains(data.items[index].id) {
            data.items[index].isProvisional = false
            data.items[index].status = status
            let item = data.items[index]
            if item.kind == .task || item.kind == .event {
                data.items[index].detail = FragmentCleaner.cleanedDetail(
                    item.detail, title: item.title
                )
            }
        }
        save()
        for item in data.items where ids.contains(item.id) {
            Task { await refreshNotification(for: item) }
        }
    }

    /// Annulation d'une capture depuis le toast : cartes + capture retirées.
    func undoCapture(_ toast: Toast) {
        for id in toast.itemIDs {
            UNUserNotificationCenter.current()
                .removePendingNotificationRequests(withIdentifiers: [id.uuidString])
        }
        data.items.removeAll { toast.itemIDs.contains($0.id) }
        data.captures.removeAll { $0.id == toast.captureID }
        dismissToast()
        save()
    }

    func updateItem(_ item: ActionItem) {
        guard let index = data.items.firstIndex(where: { $0.id == item.id }) else { return }
        data.items[index] = item
        save()
        Task { await refreshNotification(for: item) }
    }

    /// Toast d'annulation d'une complétion (v14) : la carte a
    /// disparu vers l'Archive, on peut la faire revenir quelques
    /// secondes. Un seul toast à la fois, comme pour les captures.
    func showCompletionToast(for item: ActionItem) {
        presentToast(Toast(
            message: "Terminé · \(item.title)",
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
            message: "Supprimé · \(item.title)",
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
            message: "Reporté à demain · \(item.title)",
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
        let upcoming = upcomingItems
        var sentences: [String] = []

        if today.isEmpty {
            sentences.append("Rien de prévu aujourd'hui.")
        } else if today.count == 1, let first = today.first {
            sentences.append("Aujourd'hui : \(first.title.lowercasedFirst).")
        } else {
            let high = today.filter { $0.priority == .high }
            if let first = high.first ?? today.first {
                sentences.append("\(today.count) choses aujourd'hui, d'abord \(first.title.lowercasedFirst).")
            }
        }

        if let next = upcoming.first, let date = next.date {
            if next.hasTime {
                let time = date.formatted(date: .omitted, time: .shortened)
                sentences.append("Prochaine échéance : \(next.title.lowercasedFirst), \(AIService.longDay(date)) à \(time).")
            } else {
                sentences.append("Prochaine échéance : \(next.title.lowercasedFirst), \(AIService.longDay(date)).")
            }
        }
        // v8 : pas de phrase « Déchargez… » ici — l'état vide la
        // porte déjà, le brief ne duplique plus l'écran.

        let drafts = draftsAndNotes.filter { $0.kind == .draft }
        if drafts.count == 1 {
            sentences.append("Un brouillon vous attend dans l'Archive.")
        } else if drafts.count > 1 {
            sentences.append("\(drafts.count) brouillons vous attendent dans l'Archive.")
        }

        return sentences.joined(separator: " ")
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
