import SwiftUI
import UIKit

/// Archive (v11) : l'historique complet et cherchable de tout ce que
/// Cadence a organisé, groupé par jour. Aujourd'hui est la vue du
/// jour ; ici, on retrouve tout, y compris les terminées et, repliées,
/// les captures sources. Un seul endroit par information.
struct ArchiveView: View {
    @Environment(AppStore.self) private var store
    @Environment(DisintegrationCoordinator.self) private var disintegration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedItem: ActionItem?
    @State private var appeared = false
    @State private var query = ""
    @State private var capturesExpanded = false
    @FocusState private var searchFocused: Bool
    @State private var sinkingIDs: Set<UUID> = []

    var body: some View {
        VStack(spacing: 0) {
            EditorialHeader(eyebrow: "TOUT, RETROUVABLE", title: "Archive")

            ScrollView {
            VStack(alignment: .leading, spacing: DS.sectionSpacing) {

                searchField
                    .cascadeIn(index: 1, appeared: appeared, reduceMotion: reduceMotion)

                if !filteredPending.isEmpty {
                    validationSection
                        .cascadeIn(index: 2, appeared: appeared, reduceMotion: reduceMotion)
                }

                ForEach(dayGroups, id: \.day) { group in
                    daySection(group)
                }

                if !filteredCaptures.isEmpty {
                    capturesSection
                }

                if isEmpty {
                    EmptyState(
                        title: query.isEmpty ? "Rien encore." : "Aucun résultat.",
                        message: query.isEmpty
                            ? "Touchez le bouton central pour décharger une première pensée. Elle se rangera ici, organisée."
                            : "Rien ne correspond à « \(query) ». Essayez un autre mot."
                    )
                    .cascadeIn(index: 2, appeared: appeared, reduceMotion: reduceMotion)
                }
            }
            .padding(.horizontal, DS.pageMargin)
            .padding(.top, DS.Space.xl)
            .padding(.bottom, DS.Space.xl)
            }
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: DS.contentBottomInset)
            }
            .scrollIndicators(.hidden)
            // v19 : pas de défilement dans le vide quand le
            // contenu tient à l'écran (constat Archive).
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        }
        .touchGridBackground()
        .scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $selectedItem) { item in
            ItemEditorView(item: item)
        }
        .onAppear { appeared = true }
    }

    private var isEmpty: Bool {
        filteredPending.isEmpty && dayGroups.isEmpty && filteredCaptures.isEmpty
    }

    // MARK: - Recherche

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(searchFocused ? DS.accent : DS.inkTertiary)
                .scaleEffect(searchFocused && !reduceMotion ? 1.12 : 1)
                .symbolEffect(.bounce, value: searchFocused)
            TextField("Rechercher", text: $query)
                .font(.body)
                .foregroundStyle(DS.ink)
                .tint(DS.ink)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityLabel("Rechercher dans l'Archive")
            if !query.isEmpty {
                Button {
                    withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
                        query = ""
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DS.inkTertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(CadencePressStyle())
                .transition(.scale(scale: 0.6).combined(with: .opacity))
                .accessibilityLabel("Effacer la recherche")
            }
        }
        .padding(.leading, DS.Space.lg)
        .padding(.trailing, DS.Space.xs)
        .frame(height: 48)
        .background(
            DS.surfaceSecondary.opacity(searchFocused ? 0.95 : 0.7),
            in: .capsule
        )
        .overlay(
            Capsule().strokeBorder(
                searchFocused ? DS.accent.opacity(0.55) : DS.hairline,
                lineWidth: 1
            )
        )
        .scaleEffect(searchFocused && !reduceMotion ? 1.01 : 1)
        .cadenceAnimation(DS.Motion.responsive, value: searchFocused, reduceMotion: reduceMotion)
        .cadenceAnimation(DS.Motion.responsive, value: query.isEmpty, reduceMotion: reduceMotion)
    }

    private func matches(_ text: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return true }
        return text.localizedStandardContains(needle)
    }

    private var filteredPending: [ActionItem] {
        store.pendingItems.filter { matches($0.title) || matches($0.detail) }
    }

    private var filteredCaptures: [CaptureRecord] {
        store.data.captures.filter { matches($0.text) }
    }

    // MARK: - Groupes par jour

    private struct DayGroup {
        var day: Date
        var items: [ActionItem]
    }

    private var dayGroups: [DayGroup] {
        let calendar = Calendar.current
        let items = store.archiveItems.filter {
            matches($0.title) || matches($0.detail)
        }
        let grouped = Dictionary(grouping: items) {
            calendar.startOfDay(for: $0.createdAt)
        }
        return grouped.keys.sorted(by: >).map { day in
            DayGroup(
                day: day,
                items: (grouped[day] ?? []).sorted { $0.createdAt > $1.createdAt }
            )
        }
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Aujourd'hui" }
        if calendar.isDateInYesterday(day) { return "Hier" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = calendar.isDate(day, equalTo: Date(), toGranularity: .year)
            ? "EEEE d MMMM" : "EEEE d MMMM yyyy"
        return formatter.string(from: day).capitalizedFirst
    }

    private func daySection(_ group: DayGroup) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            SectionLabel(text: dayTitle(group.day))
            ItemList(
                items: group.items,
                sinkingIDs: sinkingIDs,
                onToggleDone: { toggleDone($0) },
                onSelect: { selectedItem = $0 },
                onDelete: { store.deleteItemWithUndo($0) },
                onSnooze: { store.postponeItemWithUndo($0) },
                menu: { item in AnyView(itemMenu(item)) }
            )
        }
    }

    /// Même chorégraphie qu'Aujourd'hui : barrer, poussière vers
    /// l'Archive, couler sous la ligne « Terminé » du jour.
    private func toggleDone(_ item: ActionItem) {
        if item.status == .done {
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.standard) {
                store.setStatus(.accepted, for: item)
            }
            return
        }
        guard !sinkingIDs.contains(item.id) else { return }
        sinkingIDs.insert(item.id)
        if let frame = disintegration.itemFrames[item.id] {
            disintegration.beginCompletion(
                rect: frame,
                haptics: store.hapticsEnabled,
                reduceMotion: reduceMotion
            )
        }
        if store.hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 760))
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.standard) {
                store.setStatus(.done, for: item)
            }
            sinkingIDs.remove(item.id)
            store.showCompletionToast(for: item)
        }
    }

    // MARK: - Validation (mode optionnel uniquement)

    private var validationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "À valider")
                Spacer()
                Text("\(filteredPending.count)")
                    .font(.subheadline)
                    .foregroundStyle(DS.inkTertiary)
                    .contentTransition(.numericText())
            }

            if let top = filteredPending.first {
                SwipeCard(item: top) { decision in
                    decide(decision, for: top)
                } onEdit: {
                    selectedItem = top
                }
                .id(top.id)
                .transition(.opacity)
            }

            Text("Glissez à droite pour ranger, à gauche pour écarter.")
                .font(.footnote)
                .foregroundStyle(DS.inkTertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func decide(_ decision: SwipeCard.Decision, for item: ActionItem) {
        withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
            store.setStatus(decision == .accept ? .accepted : .dismissed, for: item)
        }
        if store.hapticsEnabled {
            UINotificationFeedbackGenerator()
                .notificationOccurred(decision == .accept ? .success : .warning)
        }
        if decision == .accept {
            var accepted = item
            accepted.status = .accepted
            Task {
                _ = await store.requestNotificationAuthorization()
                await store.refreshNotification(for: accepted)
            }
        }
    }

    // MARK: - Captures sources, repliées

    private var capturesSection: some View {
        DisclosureGroup(isExpanded: capturesBinding) {
            VStack(spacing: 0) {
                ForEach(Array(filteredCaptures.enumerated()), id: \.element.id) { index, capture in
                    captureRow(capture)
                    if index < filteredCaptures.count - 1 {
                        Hairline().padding(.leading, 48)
                    }
                }
            }
            .padding(.top, 4)
        } label: {
            HStack(spacing: 8) {
                SectionLabel(text: "Captures sources")
                Text("\(filteredCaptures.count)")
                    .font(.subheadline)
                    .foregroundStyle(DS.inkTertiary)
            }
        }
        .tint(DS.inkSecondary)
    }

    /// En recherche, les captures correspondantes se montrent d'elles-mêmes.
    private var capturesBinding: Binding<Bool> {
        Binding(
            get: { capturesExpanded || !query.isEmpty },
            set: { capturesExpanded = $0 }
        )
    }

    private func captureRow(_ capture: CaptureRecord) -> some View {
        HStack(alignment: .top, spacing: DS.Space.md) {
            Image(systemName: capture.source.symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(DS.inkSecondary)
                .frame(width: 36, height: 36)
                .background(DS.surfaceSecondary, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(capture.text)
                    .font(.subheadline)
                    .foregroundStyle(DS.inkSecondary)
                Text("\(capture.source.label) · \(AIService.shortDate(capture.createdAt))")
                    .font(DS.meta)
                    .foregroundStyle(DS.inkTertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .contentShape(.rect)
        .contextMenu {
            Button("Copier", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = capture.text
            }
            Button("Supprimer", systemImage: "trash", role: .destructive) {
                store.deleteCapture(capture)
            }
        }
    }

    @ViewBuilder
    private func itemMenu(_ item: ActionItem) -> some View {
        Button("Modifier", systemImage: "pencil") {
            selectedItem = item
        }
        if item.kind == .draft || item.kind == .note, !item.detail.isEmpty {
            Button("Copier le texte", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = item.detail
            }
        }
        Button("Supprimer", systemImage: "trash", role: .destructive) {
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
                store.deleteItemWithUndo(item)
            }
        }
    }
}

extension String {
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}

/// Carte de validation (mode optionnel) : swipe droite = ranger, gauche = écarter.
/// Monochrome : l'encre signale l'acceptation, le gris l'écart.
struct SwipeCard: View {
    enum Decision { case accept, dismiss }

    let item: ActionItem
    var onDecision: (Decision) -> Void
    var onEdit: () -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragX: CGFloat = 0
    @State private var exitX: CGFloat = 0
    @State private var crossedThreshold = false

    private let threshold: CGFloat = 110

    var body: some View {
        ZStack {
            decisionBackground
            cardContent
                .offset(x: dragX + exitX)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(dragX + exitX) / 32))
                .gesture(dragGesture)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Ranger") { decide(.accept) }
        .accessibilityAction(named: "Écarter") { decide(.dismiss) }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 5) {
                Text(item.kind.label)
                    .font(DS.meta)
                    .foregroundStyle(DS.inkTertiary)
                if item.priority == .high {
                    Text("· Prioritaire")
                        .font(DS.meta.weight(.semibold))
                        .foregroundStyle(DS.ink)
                }
                Spacer()
                Button {
                    onEdit()
                } label: {
                    Image(systemName: "pencil")
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DS.inkSecondary)
                .accessibilityLabel("Modifier avant de ranger")
            }

            Text(item.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(DS.ink)
                .lineSpacing(2)

            if !item.detail.isEmpty {
                Text(item.detail)
                    .font(.body)
                    .foregroundStyle(DS.inkSecondary)
                    .lineSpacing(3)
            }

            if let date = item.date {
                Text(AIService.shortDate(date, hasTime: item.hasTime))
                    .font(.subheadline)
                    .foregroundStyle(DS.inkSecondary)
            }

            HStack(spacing: 12) {
                Button {
                    decide(.dismiss)
                } label: {
                    Label("Écarter", systemImage: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .foregroundStyle(DS.ink)
                        .background(DS.surfaceSecondary, in: .capsule)
                }
                .buttonStyle(.plain)

                Button {
                    decide(.accept)
                } label: {
                    Label("Ranger", systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .foregroundStyle(DS.primaryLabel)
                        .background(DS.primaryFill, in: .capsule)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .padding(DS.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.surface, in: .rect(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(borderColor, lineWidth: 1)
        )
    }

    private var borderColor: Color {
        if dragX > 24 { return DS.ink.opacity(min(Double(dragX) / Double(threshold), 1)) }
        if dragX < -24 { return DS.inkTertiary.opacity(min(Double(-dragX) / Double(threshold), 1)) }
        return DS.hairline
    }

    private var decisionBackground: some View {
        HStack {
            Label("Ranger", systemImage: "checkmark")
                .font(.headline)
                .foregroundStyle(DS.ink)
                .opacity(dragX > 24 ? min(Double(dragX) / Double(threshold), 1) : 0)
            Spacer()
            Label("Écarter", systemImage: "xmark")
                .font(.headline)
                .foregroundStyle(DS.inkTertiary)
                .opacity(dragX < -24 ? min(Double(-dragX) / Double(threshold), 1) : 0)
        }
        .padding(.horizontal, 24)
        .accessibilityHidden(true)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 18)
            .updating($dragX) { value, state, _ in
                state = value.translation.width
            }
            .onChanged { value in
                let crossed = abs(value.translation.width) > threshold
                if crossed != crossedThreshold {
                    crossedThreshold = crossed
                    if crossed, store.hapticsEnabled {
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                }
            }
            .onEnded { value in
                crossedThreshold = false
                let predicted = value.predictedEndTranslation.width
                if value.translation.width > threshold || predicted > threshold * 1.8 {
                    decide(.accept)
                } else if value.translation.width < -threshold || predicted < -threshold * 1.8 {
                    decide(.dismiss)
                }
            }
    }

    private func decide(_ decision: Decision) {
        if reduceMotion {
            onDecision(decision)
            return
        }
        withAnimation(.spring(duration: 0.35, bounce: 0.08)) {
            exitX = decision == .accept ? 520 : -520
        } completion: {
            onDecision(decision)
        }
    }
}
