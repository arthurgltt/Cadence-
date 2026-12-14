import AppIntents
import SwiftUI
import UIKit

/// Liste Cadence v26, en deux lieux lisibles : Jour
/// (retards, aujourd'hui et à venir groupés par date,
/// décisions à valider), Notes (sans date, recherche,
/// Terminées repliée). On comprend où on est et où va chaque
/// note. Aucune étiquette de type : un glyphe discret ou une
/// case dit ce que c'est.
///
/// La case n'existe que pour une tâche ou une liste datée. Un
/// événement daté n'en a pas : il arrive, il ne se coche pas.
/// Swipe système (Reporter / Supprimer) : la ligne entière glisse,
/// l'échéance voyage avec elle et n'est jamais recouverte.
enum CadenceTab: Int, CaseIterable {
    case day
    case notes

    var title: String {
        switch self {
        case .day: "Jour"
        case .notes: "Notes"
        }
    }

    var symbol: String {
        switch self {
        case .day: "sun.max"
        case .notes: "book.closed"
        }
    }

    /// La variante pleine confirme la sélection d'un simple fondu
    /// de symbole : soleil pour le jour, carnet pour les notes.
    var activeSymbol: String {
        switch self {
        case .day: "sun.max.fill"
        case .notes: "book.closed.fill"
        }
    }
}

struct NotesView: View {
    var tab: CadenceTab
    /// Détail ouvert : la racine masque le dock.
    @Binding var detailOpen: Bool
    /// Une tâche vient d'être terminée : la racine fait voler
    /// les particules vers l'onglet Notes.
    var onCompleted: () -> Void = {}
    /// Lignes masquées pendant la recomposition en glyphes (v27) :
    /// elles existent dans la liste, mesurables, invisibles.
    var hiddenIDs: Set<UUID> = []
    /// Lignes qui viennent d'être révélées : pulse de pose.
    var revealingIDs: Set<UUID> = []
    /// Demande de défilement vers une ligne destination.
    var scrollRequest: ScrollRequest?
    /// v29 : les cadres des lignes ne sont mesurés que pendant
    /// la scène de recomposition. En permanence, ils faisaient
    /// réévaluer la racine à chaque défilement.
    var collectFrames: Bool = false
    /// Scène de capture en cours : la liste gèle ses animations
    /// d'items pour ne rien partager avec la formation.
    var sceneActive: Bool = false

    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var query = ""
    @State private var searchExpanded = false
    @FocusState private var searchFocused: Bool
    @State private var selectedItem: ActionItem?
    @State private var doneExpanded = false
    /// Lignes en train de se cocher : trait dessiné, titre barré,
    /// puis la ligne se replie vers Terminées.
    @State private var completingIDs: Set<UUID> = []
    /// Lignes en train de se consumer avant suppression.
    @State private var dissolving: [UUID: Double] = [:]
    @Namespace private var detailNamespace

    var body: some View {
        ZStack {
            // Fond transparent : le courant de caractères
            // teintés de la racine traverse l'écran.
            Color.clear
            VStack(spacing: 0) {
                if tab == .notes {
                    searchBar
                }
                list
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $selectedItem) { item in
            ItemEditorView(item: item)
                .navigationTransition(
                    .zoom(sourceID: item.id, in: detailNamespace)
                )
        }
        .onChange(of: selectedItem) { _, item in
            detailOpen = item != nil
        }
    }

    // MARK: - Recherche discrète

    private var searchBar: some View {
        HStack(spacing: DS.Space.xs) {
            if searchExpanded {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DS.inkSecondary)
                    .symbolEffect(.bounce.byLayer, value: searchExpanded && !reduceMotion)
                    .accessibilityHidden(true)
                TextField("Rechercher une note", text: $query)
                    .font(DS.Text.interface)
                    .foregroundStyle(DS.ink)
                    .tint(DS.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Rechercher dans les notes")
                Button {
                    withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
                        query = ""
                        searchExpanded = false
                    }
                    searchFocused = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.inkSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(CadencePressStyle())
                .accessibilityLabel("Fermer la recherche")
            } else {
                Spacer()
                Button {
                    withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
                        searchExpanded = true
                    }
                    searchFocused = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(DS.inkSecondary)
                        .symbolEffect(.bounce.byLayer, value: searchExpanded && !reduceMotion)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(CadencePressStyle())
                .accessibilityLabel("Rechercher")
            }
        }
        .frame(minHeight: 48)
        .padding(.horizontal, DS.margin)
        .overlay(alignment: .bottom) {
            if searchExpanded {
                Hairline().padding(.horizontal, DS.margin)
            }
        }
    }

    // MARK: - La liste

    private var list: some View {
        ScrollViewReader { proxy in
        List {
            switch tab {
            case .day:
                if !pending.isEmpty {
                    section("À valider", items: pending)
                }
                ForEach(dayGroups, id: \.title) { group in
                    section(group.title, items: group.items)
                }
            case .notes:
                if !undated.isEmpty {
                    section("Sans date", items: undated)
                }
                if !done.isEmpty {
                    doneSection
                }
            }
            if isEmpty {
                emptyState
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .textCase(nil)
        // v30 : pendant la scène, valeur constante — le dépôt
        // des notes ne déclenche aucune animation de liste en
        // pleine formation des glyphes.
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.page,
            value: sceneActive
                ? "scene"
                : store.data.items
                    .map { "\($0.id)-\($0.status.rawValue)" }
                    .joined(separator: ",")
        )
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.page,
            value: query
        )
        // v29 : plus de pull-to-refresh. Sur Jour il ne faisait
        // rien mais laissait un spinner système coincé au
        // centre de l'écran (capture l'utilisateur). La recherche
        // reste à un tap sur la loupe, dans Notes.
        .onChange(of: scrollRequest) { _, request in
            guard let request else { return }
            withAnimation(
                reduceMotion ? DS.Motion.fade
                    : .spring(response: 0.55, dampingFraction: 0.86)
            ) {
                proxy.scrollTo(request.itemID, anchor: .center)
            }
        }
        }
    }

    /// État vide : une ligne alignée à gauche, aucune
    /// illustration. La prochaine échéance en ligne secondaire,
    /// jamais tronquée.
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(emptyTitle)
                .font(DS.Text.rowTitle)
                .foregroundStyle(DS.inkSecondary)
            if let emptyDetail {
                Text(emptyDetail)
                    .font(DS.Text.meta)
                    .foregroundStyle(DS.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Button {
                    withAnimation(
                        reduceMotion ? DS.Motion.fade : DS.Motion.responsive
                    ) {
                        query = ""
                    }
                    searchFocused = false
                } label: {
                    Label("Effacer la recherche", systemImage: "xmark.circle")
                        .font(DS.Text.meta.weight(.medium))
                        .foregroundStyle(DS.inkSecondary)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(CadencePressStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, DS.Space.md)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(rowInsets)
    }

    private var emptyTitle: String {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Aucun résultat."
        }
        switch tab {
        case .day: return "Rien de daté pour l'instant."
        case .notes: return "Rien pour l'instant."
        }
    }

    private var emptyDetail: String? {
        guard tab == .day,
              query.trimmingCharacters(in: .whitespaces).isEmpty,
              let next = upcoming.first,
              let date = next.date
        else { return nil }
        let when = DeadlineLabel.accessibilityText(
            date: date, hasTime: next.hasTime
        )
        return "Prochaine échéance : \(next.title), \(when)."
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(top: 8, leading: DS.margin, bottom: 8, trailing: DS.margin)
    }

    private func section(
        _ title: String, items: [ActionItem], headerless: Bool = false
    ) -> some View {
        Section {
            ForEach(items) { item in
                row(item)
            }
        } header: {
            if !headerless {
                sectionHeader(title)
            }
        }
    }

    private var doneSection: some View {
        Section {
            Button {
                withAnimation(
                    reduceMotion ? DS.Motion.fade : DS.Motion.responsive
                ) {
                    doneExpanded.toggle()
                }
            } label: {
                HStack(spacing: DS.Space.xs) {
                    Text("Terminées · \(done.count)")
                        .font(DS.Text.meta.weight(.semibold))
                        .foregroundStyle(DS.inkSecondary)
                    Image(systemName: "chevron.right")
                        .rotationEffect(
                            .degrees(doneBinding.wrappedValue ? 90 : 0)
                        )
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.inkSecondary)
                    Spacer()
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                doneBinding.wrappedValue
                    ? "Replier les terminées" : "Déplier les terminées"
            )
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(rowInsets)
            if doneBinding.wrappedValue {
                ForEach(done) { item in
                    row(item)
                }
            }
        }
    }

    /// Pendant une recherche, Terminées s'ouvre d'elle-même :
    /// un résultat caché derrière un repli serait un mensonge.
    private var doneBinding: Binding<Bool> {
        Binding(
            get: { doneExpanded || !query.isEmpty },
            set: { doneExpanded = $0 }
        )
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(DS.Text.meta.weight(.semibold))
            .foregroundStyle(DS.inkSecondary)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(
                EdgeInsets(top: 16, leading: DS.margin, bottom: 4, trailing: DS.margin)
            )
    }

    // MARK: Ligne

    @ViewBuilder
    private func row(_ item: ActionItem) -> some View {
        NoteRow(
            item: item,
            collectFrames: collectFrames,
            isCompleting: completingIDs.contains(item.id),
            onToggle: { toggle(item) },
            onSelect: { selectedItem = item },
            onAccept: item.status == .pending ? { decide(true, item) } : nil,
            onDismiss: item.status == .pending ? { decide(false, item) } : nil
        )
        .overlay {
            if let progress = dissolving[item.id] {
                DissolveGrains(
                    progress: progress,
                    title: item.title,
                    seed: UInt64(item.id.hashValue & 0xFFFF)
                )
            }
        }
        .background {
            if revealingIDs.contains(item.id) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(DS.ink.opacity(0.055))
                    .padding(.horizontal, -8)
                    .transition(.opacity)
            }
        }
        .background {
            if collectFrames {
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: RowFrameKey.self,
                        value: [
                            item.id: geometry.frame(
                                in: .named("cadenceRoot")
                            )
                        ]
                    )
                }
            }
        }
        .opacity(
            hiddenIDs.contains(item.id)
                ? 0
                : 1 - (dissolving[item.id] ?? 0) * 0.92
        )
        // Révélation en fondu croisé pur, sans échelle ni
        // décalage : la ligne apparaît exactement sous les
        // glyphes qui s'éteignent à sa place (v28).
        .animation(
            .easeInOut(duration: 0.3),
            value: hiddenIDs.contains(item.id)
        )
        .accessibilityHidden(hiddenIDs.contains(item.id))
        .matchedTransitionSource(id: item.id, in: detailNamespace)
        .id(item.id)
        .transition(
            sceneActive || reduceMotion
                ? .opacity
                : .opacity.combined(
                    with: .scale(scale: 0.97, anchor: .leading)
                )
        )
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(DS.hairline)
        .listRowInsets(rowInsets)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if item.status != .pending {
                Button(role: .destructive) {
                    dissolve(item)
                } label: {
                    Label("Supprimer", systemImage: "trash")
                }
                .tint(DS.ink)
                if item.date != nil, item.status != .done {
                    Button {
                        postpone(item)
                    } label: {
                        Label("Reporter", systemImage: "clock.arrow.circlepath")
                    }
                    .tint(DS.inkSecondary)
                }
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if canToggle(item) {
                Button {
                    toggle(item)
                } label: {
                    Label(
                        item.status == .done ? "Rouvrir" : "Terminer",
                        systemImage: item.status == .done
                            ? "arrow.uturn.backward" : "checkmark"
                    )
                }
                .tint(DS.ink)
            }
        }
        .accessibilityActions {
            if canToggle(item) {
                Button(item.status == .done ? "Rouvrir" : "Terminer") {
                    toggle(item)
                }
            }
            if item.date != nil, item.status == .accepted {
                Button("Reporter à demain") {
                    postpone(item)
                }
            }
            if item.status != .pending {
                Button("Supprimer") { dissolve(item) }
            }
        }
        // Annotation à l'écran : Siri sait de quelle note on parle
        // quand elle est visible (entité tâche/événement).
        .appEntityIdentifier(
            EntityIdentifier(for: CadenceTaskEntity.self, identifier: item.id)
        )
    }

    /// La case, et donc le geste Terminer en liste, n'existe que
    /// pour une tâche/liste datée — ou pour rouvrir une terminée.
    private func canToggle(_ item: ActionItem) -> Bool {
        if item.status == .done { return true }
        return item.status == .accepted
            && item.kind.isCheckable
            && item.date != nil
    }

    // MARK: Actions

    private func toggle(_ item: ActionItem) {
        if item.status == .done {
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.page) {
                store.setStatus(.accepted, for: item)
            }
            return
        }
        guard canToggle(item), !completingIDs.contains(item.id) else { return }
        completingIDs.insert(item.id)
        Haptics.check(enabled: store.hapticsEnabled)
        SoundService.shared.play(.check, enabled: store.soundsEnabled)
        onCompleted()
        Task {
            // Le trait se dessine, le titre se barre (250 ms),
            // puis la ligne se replie vers Terminées.
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 60 : 520))
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.page) {
                store.setStatus(.done, for: item)
            }
            completingIDs.remove(item.id)
            store.showCompletionToast(for: item)
        }
    }

    /// Suppression qui se consume : grains synchronisés au
    /// fondu, son et haptique, puis suppression réelle avec
    /// annulation exacte de 6 s. Reduce Motion : fondu bref.
    private func dissolve(_ item: ActionItem) {
        guard dissolving[item.id] == nil else { return }
        Haptics.dissolve(enabled: store.hapticsEnabled)
        SoundService.shared.play(.dissolve, enabled: store.soundsEnabled)
        if reduceMotion {
            withAnimation(DS.Motion.fade) {
                store.deleteItemWithUndo(item)
            }
            return
        }
        dissolving[item.id] = 0
        Task {
            let steps = 36
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(16))
                dissolving[item.id] = Double(step) / Double(steps)
            }
            withAnimation(DS.Motion.page) {
                store.deleteItemWithUndo(item)
            }
            dissolving[item.id] = nil
        }
    }

    /// Reporter : la ligne glisse vers demain, son et haptique
    /// synchronisés, annulation exacte par le toast.
    private func postpone(_ item: ActionItem) {
        Haptics.navigate(enabled: store.hapticsEnabled)
        SoundService.shared.play(.postpone, enabled: store.soundsEnabled)
        withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.page) {
            store.postponeItemWithUndo(item)
        }
    }

    private func decide(_ accept: Bool, _ item: ActionItem) {
        withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
            store.setStatus(accept ? .accepted : .dismissed, for: item)
        }
        Haptics.success(enabled: store.hapticsEnabled && accept)
        SoundService.shared.play(
            accept ? .land : .dissolve, enabled: store.soundsEnabled
        )
        if accept {
            var accepted = item
            accepted.status = .accepted
            Task {
                _ = await store.requestNotificationAuthorization()
                await store.refreshNotification(for: accepted)
            }
        }
    }

    // MARK: Tri de la liste

    private func matches(_ item: ActionItem) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return true }
        return item.title.localizedStandardContains(needle)
            || item.detail.localizedStandardContains(needle)
            || item.sourceExcerpt.localizedStandardContains(needle)
            || item.checklist.contains {
                $0.title.localizedStandardContains(needle)
            }
    }

    private var active: [ActionItem] {
        store.data.items.filter { $0.status == .accepted && matches($0) }
    }

    private var pending: [ActionItem] {
        store.data.items
            .filter { $0.status == .pending && matches($0) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Aujourd'hui : daté du jour ou en retard, tous types,
    /// par échéance croissante — le retard d'abord.
    private var today: [ActionItem] {
        let calendar = Calendar.current
        let endOfToday = calendar.date(
            byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())
        ) ?? Date()
        return active
            .filter { item in
                guard let date = item.date else { return false }
                return date < endOfToday
            }
            .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    /// Futures, par date croissante.
    private var upcoming: [ActionItem] {
        let calendar = Calendar.current
        let endOfToday = calendar.date(
            byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())
        ) ?? Date()
        return active
            .filter { item in
                guard let date = item.date else { return false }
                return date >= endOfToday
            }
            .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    /// Sans date : notes, idées, listes, tâches — récentes d'abord.
    private var undated: [ActionItem] {
        active
            .filter { $0.date == nil }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private var done: [ActionItem] {
        store.data.items
            .filter { $0.status == .done && matches($0) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private var isEmpty: Bool {
        switch tab {
        case .day: pending.isEmpty && today.isEmpty && upcoming.isEmpty
        case .notes: undated.isEmpty && done.isEmpty
        }
    }

    /// Jour (v26) : aujourd'hui et à venir dans une seule page,
    /// groupés par date — En retard, Aujourd'hui, Demain, puis
    /// chaque jour nommé. Aucun onglet À venir.
    private var dayGroups: [(title: String, items: [ActionItem])] {
        let calendar = Calendar.current
        let dated = (today + upcoming)
        var groups: [(title: String, items: [ActionItem])] = []
        var seen: [Date] = []
        for item in dated {
            guard let date = item.date else { continue }
            let dayStart = calendar.startOfDay(for: date)
            if !seen.contains(dayStart) { seen.append(dayStart) }
        }
        for dayStart in seen.sorted() {
            let items = dated.filter {
                $0.date.map { calendar.startOfDay(for: $0) == dayStart } ?? false
            }
            let title: String
            if dayStart < calendar.startOfDay(for: Date()) {
                title = "En retard"
            } else if calendar.isDateInToday(dayStart) {
                title = "Aujourd'hui"
            } else if calendar.isDateInTomorrow(dayStart) {
                title = "Demain"
            } else {
                title = dayStart.formatted(
                    .dateTime.weekday(.wide).day().month(.wide)
                        .locale(Locale(identifier: "fr_FR"))
                ).capitalized
            }
            if let index = groups.firstIndex(where: { $0.title == title }) {
                groups[index].items.append(contentsOf: items)
            } else {
                groups.append((title, items))
            }
        }
        return groups
    }
}

// MARK: - Ligne de note

/// Une ligne : case ou glyphe, titre SF 17 sur une ligne,
/// échéance relative à droite en gris. Aperçu de liste
/// sobre sous le titre quand c'est une liste.
private struct NoteRow: View {
    var item: ActionItem
    var collectFrames: Bool = false
    var isCompleting: Bool
    var onToggle: () -> Void
    var onSelect: () -> Void
    var onAccept: (() -> Void)?
    var onDismiss: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var strikeProgress: CGFloat = 0

    private var isDone: Bool { item.status == .done }
    private var showsCheck: Bool {
        isDone
            || (item.status == .accepted
                && item.kind.isCheckable
                && item.date != nil)
    }

    var body: some View {
        HStack(alignment: .center, spacing: DS.Space.sm) {
            leading
            Button(action: onSelect) {
                HStack(alignment: .center, spacing: DS.Space.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        title
                        if let preview = checklistPreview {
                            Text(preview)
                                .font(DS.Text.meta)
                                .foregroundStyle(DS.inkSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    Spacer(minLength: 0)
                    if let date = item.date {
                        deadline(date)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel)

            if let onDismiss, let onAccept {
                pendingButtons(onDismiss: onDismiss, onAccept: onAccept)
            }
        }
        .frame(minHeight: 44)
        .scaleEffect(isCompleting && !reduceMotion ? 0.98 : 1)
        .offset(y: isCompleting && !reduceMotion ? 6 : 0)
        .opacity(isCompleting ? 0.55 : 1)
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.page,
            value: isCompleting
        )
        .onAppear {
            strikeProgress = isDone ? 1 : 0
        }
        .onChange(of: isCompleting) { _, completing in
            guard completing else { return }
            // Titre barré de gauche à droite, 250 ms.
            withAnimation(
                reduceMotion ? DS.Motion.fade
                    : .easeInOut(duration: 0.25)
            ) {
                strikeProgress = 1
            }
        }
        .onChange(of: isDone) { _, done in
            if !done, !isCompleting {
                withAnimation(DS.Motion.fade) { strikeProgress = 0 }
            } else if done {
                strikeProgress = 1
            }
        }
    }

    @ViewBuilder
    private var leading: some View {
        if showsCheck {
            Button(action: onToggle) {
                CadenceCheck(isChecked: isDone || isCompleting)
                    .frame(width: 36, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(
                isDone ? "Rouvrir \(item.title)" : "Terminer \(item.title)"
            )
        } else {
            KindGlyph(kind: item.kind)
                .frame(width: 36, height: 44)
        }
    }

    private var title: some View {
        Text(item.title)
            .background {
                if collectFrames {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: TitleFrameKey.self,
                            value: [
                                item.id: geometry.frame(
                                    in: .named("cadenceRoot")
                                )
                            ]
                        )
                    }
                }
            }
            .font(DS.Text.rowTitle)
            .foregroundStyle(isDone || isCompleting ? DS.inkSecondary : DS.ink)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .overlay(alignment: .topLeading) {
                GeometryReader { geometry in
                    Rectangle()
                        .fill(DS.inkSecondary)
                        .frame(
                            width: geometry.size.width * strikeProgress,
                            height: 1.5
                        )
                        .offset(y: 11)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }

    private func deadline(_ date: Date) -> some View {
        let overdue = DeadlineLabel.isOverdue(date: date, hasTime: item.hasTime)
        let isToday = Calendar.current.isDateInToday(date)
        return Text(DeadlineLabel.text(date: date, hasTime: item.hasTime))
            .font(
                DS.Text.meta.weight(
                    overdue || isToday ? .semibold : .regular
                )
            )
            .foregroundStyle(
                        isDone || !(overdue || isToday)
                            ? DS.inkSecondary : DS.ink
                    )
            .lineLimit(1)
            .fixedSize()
            .background {
                if collectFrames {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: DateFrameKey.self,
                            value: [
                                item.id: geometry.frame(
                                    in: .named("cadenceRoot")
                                )
                            ]
                        )
                    }
                }
            }
            .accessibilityHidden(true)
    }

    /// Aperçu sobre d'une liste : ce qui reste, sur une ligne.
    private var checklistPreview: String? {
        guard item.kind == .list, !item.checklist.isEmpty else { return nil }
        let remaining = item.checklist.filter { !$0.isDone }
        let doneCount = item.checklist.count - remaining.count
        if remaining.isEmpty {
            return "\(item.checklist.count)/\(item.checklist.count)"
        }
        let names = remaining.map(\.title).joined(separator: " · ")
        return doneCount > 0
            ? "\(doneCount)/\(item.checklist.count) · \(names)"
            : names
    }

    private func pendingButtons(
        onDismiss: @escaping () -> Void,
        onAccept: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 0) {
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.inkSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Écarter \(item.title)")
            Button(action: onAccept) {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DS.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Ranger \(item.title)")
        }
    }

    private var accessibilityLabel: String {
        var parts = [item.title, item.kind.label]
        if let date = item.date {
            parts.append(
                DeadlineLabel.accessibilityText(date: date, hasTime: item.hasTime)
            )
        }
        if item.kind == .list, !item.checklist.isEmpty {
            let remaining = item.checklist.filter { !$0.isDone }.count
            parts.append("\(remaining) éléments restants")
        }
        if isDone { parts.append("terminée") }
        if item.status == .pending { parts.append("à valider") }
        return parts.joined(separator: ", ")
    }
}
