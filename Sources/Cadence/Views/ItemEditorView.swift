import SwiftUI
import UIKit

/// Détail d'une note : le titre SF semibold, le type et
/// l'échéance éditables sobrement, la checklist pour les listes,
/// et en bas la source — la capture d'origine avec le passage
/// qui a produit cette note surligné en gris. Terminer et
/// Supprimer en icônes dans la barre, aucun texte explicatif.
/// Enregistrement automatique en quittant la page.
struct ItemEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var draft: ActionItem
    @State private var hasDate: Bool
    @State private var hasTime: Bool
    @State private var date: Date
    @State private var newEntry = ""
    @State private var showDeleteConfirmation = false
    /// Vrai après Terminer/Supprimer : la sauvegarde de sortie ne
    /// doit pas ressusciter ni rouvrir la note.
    @State private var closed = false
    @State private var appeared = false

    init(item: ActionItem) {
        _draft = State(initialValue: item)
        _hasDate = State(initialValue: item.date != nil)
        _hasTime = State(initialValue: item.hasTime)
        _date = State(
            initialValue: item.date ?? Date().addingTimeInterval(3600)
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                titleField
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared || reduceMotion ? 0 : 10)
                metaRows
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared || reduceMotion ? 0 : 14)
                content
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared || reduceMotion ? 0 : 18)
                source
                    .opacity(appeared ? 1 : 0)
            }
            .animation(
                reduceMotion ? DS.Motion.fade
                    : .spring(response: 0.5, dampingFraction: 0.86),
                value: appeared
            )
            .padding(.horizontal, DS.margin)
            .padding(.top, DS.Space.xs)
            .padding(.bottom, DS.Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(DS.paper)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .onAppear {
            withAnimation(
                reduceMotion ? DS.Motion.fade
                    : .spring(response: 0.5, dampingFraction: 0.86)
            ) {
                appeared = true
            }
        }
        .onDisappear {
            if !closed { save() }
        }
        .confirmationDialog(
            "Supprimer cette note ?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Supprimer") {
                closed = true
                store.deleteItemWithUndo(draft)
                dismiss()
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    // MARK: - Barre : terminer / rouvrir, supprimer

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if draft.kind.isCheckable || draft.kind == .event {
                Button {
                    finishOrReopen()
                } label: {
                    Image(
                        systemName: draft.status == .done
                            ? "arrow.uturn.backward"
                            : "checkmark.circle"
                    )
                    .foregroundStyle(DS.ink)
                }
                .accessibilityLabel(
                    draft.status == .done ? "Rouvrir" : "Terminer"
                )
            }
            Button {
                showDeleteConfirmation = true
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(DS.ink)
            }
            .accessibilityLabel("Supprimer")
        }
    }

    private func finishOrReopen() {
        closed = true
        save()
        if draft.status == .done {
            store.setStatus(.accepted, for: draft)
        } else {
            store.setStatus(.done, for: draft)
            store.showCompletionToast(for: draft)
        }
        Haptics.success(enabled: store.hapticsEnabled)
        SoundService.shared.play(.check, enabled: store.soundsEnabled)
        dismiss()
    }

    // MARK: - Titre

    private var titleField: some View {
        TextField("", text: $draft.title, axis: .vertical)
            .font(DS.Text.detailTitle)
            .foregroundStyle(DS.ink)
            .tint(DS.ink)
            .accessibilityLabel("Titre")
    }

    // MARK: - Type et échéance

    private var metaRows: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack {
                Text("Type")
                    .font(DS.Text.interface)
                    .foregroundStyle(DS.ink)
                Spacer()
                Picker("Type", selection: $draft.kind) {
                    ForEach(ItemKind.allCases, id: \.self) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .pickerStyle(.menu)
                .tint(DS.inkSecondary)
                .labelsHidden()
            }
            .frame(minHeight: 48)
            Hairline()
            Toggle(isOn: $hasDate.animation(
                reduceMotion ? DS.Motion.fade : DS.Motion.responsive
            )) {
                Text("Échéance")
                    .font(DS.Text.interface)
                    .foregroundStyle(DS.ink)
            }
            .tint(DS.toggleTint)
            .frame(minHeight: 48)
            if hasDate {
                Hairline()
                DatePicker(
                    draft.kind == .event ? "Jour" : "Échéance",
                    selection: $date,
                    displayedComponents: [.date]
                )
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .tint(DS.ink)
                .font(DS.Text.interface)
                .frame(minHeight: 48)
                Hairline()
                Toggle(isOn: $hasTime.animation(
                    reduceMotion ? DS.Motion.fade : DS.Motion.responsive
                )) {
                    Text("Heure précise")
                        .font(DS.Text.interface)
                        .foregroundStyle(DS.ink)
                }
                .tint(DS.toggleTint)
                .frame(minHeight: 48)
                if hasTime {
                    Hairline()
                    DatePicker(
                        "Heure",
                        selection: $date,
                        displayedComponents: [.hourAndMinute]
                    )
                    .environment(\.locale, Locale(identifier: "fr_FR"))
                    .tint(DS.ink)
                    .font(DS.Text.interface)
                    .frame(minHeight: 48)
                }
            }
            Hairline()
        }
        .onChange(of: draft.kind) { _, kind in
            if kind == .list, draft.checklist.isEmpty, !draft.detail.isEmpty {
                draft.checklist = ChecklistEntry.entries(fromDetail: draft.detail)
                draft.detail = ""
            }
        }
    }

    // MARK: - Contenu

    @ViewBuilder
    private var content: some View {
        if draft.kind == .list {
            checklist
        } else {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                TextEditor(text: $draft.detail)
                    .font(DS.Text.rowTitle)
                    .foregroundStyle(DS.ink)
                    .tint(DS.ink)
                    .scrollContentBackground(.hidden)
                    .frame(
                        minHeight: draft.kind == .note || draft.kind == .idea
                            ? 160 : 88
                    )
                    .padding(.horizontal, -5)
                    .accessibilityLabel("Texte")
                if !draft.detail.isEmpty {
                    Button {
                        UIPasteboard.general.string = draft.detail
                        if store.hapticsEnabled {
                            UINotificationFeedbackGenerator()
                                .notificationOccurred(.success)
                        }
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(DS.inkSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(CadencePressStyle())
                    .accessibilityLabel("Copier le texte")
                }
            }
        }
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach($draft.checklist) { $entry in
                HStack(spacing: DS.Space.xs) {
                    Button {
                        withAnimation(
                            reduceMotion ? DS.Motion.fade : DS.Motion.responsive
                        ) {
                            entry.isDone.toggle()
                        }
                        if store.hapticsEnabled {
                            UIImpactFeedbackGenerator(style: .light)
                                .impactOccurred()
                        }
                    } label: {
                        CadenceCheck(isChecked: entry.isDone)
                            .frame(width: 36, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(
                        entry.isDone
                            ? "Décocher \(entry.title)"
                            : "Cocher \(entry.title)"
                    )
                    TextField("", text: $entry.title)
                        .font(DS.Text.rowTitle)
                        .foregroundStyle(entry.isDone ? DS.inkSecondary : DS.ink)
                        .strikethrough(entry.isDone, color: DS.inkSecondary)
                        .tint(DS.ink)
                    Button {
                        draft.checklist.removeAll { $0.id == entry.id }
                    } label: {
                        Image(systemName: "minus.circle")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(DS.inkSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Retirer \(entry.title)")
                }
            }
            HStack(spacing: DS.Space.xs) {
                KindGlyph(kind: .task)
                    .frame(width: 36, height: 44)
                TextField("Nouvel élément", text: $newEntry)
                    .font(DS.Text.rowTitle)
                    .foregroundStyle(DS.ink)
                    .tint(DS.ink)
                    .submitLabel(.done)
                    .onSubmit { addEntry() }
            }
        }
    }

    private func addEntry() {
        let title = newEntry.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        draft.checklist.append(ChecklistEntry(title: title))
        newEntry = ""
    }

    // MARK: - Source

    /// La capture d'origine, passage source surligné. Rien si la
    /// note n'a pas de capture (créée par Siri sans texte source,
    /// ou ancienne donnée) : pas de section vide.
    @ViewBuilder
    private var source: some View {
        if let capture = store.capture(for: draft) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Hairline()
                HStack {
                    Text("Source")
                        .font(DS.Text.meta.weight(.semibold))
                        .foregroundStyle(DS.inkSecondary)
                    Spacer()
                    Text(sourceDate(capture.createdAt))
                        .font(DS.Text.meta)
                        .foregroundStyle(DS.inkSecondary)
                }
                .padding(.top, DS.Space.xs)
                Text(
                    HighlightedText.attributed(
                        capture.text,
                        highlighting: [draft.sourceExcerpt]
                    )
                )
                .font(DS.Text.source)
                .foregroundStyle(DS.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Capture d'origine : \(capture.text)")
            }
        }
    }

    private func sourceDate(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return time }
        let day = date.formatted(
            .dateTime.day().month(.abbreviated)
                .locale(Locale(identifier: "fr_FR"))
        )
        return "\(day) · \(time)"
    }

    // MARK: - Enregistrement

    private func save() {
        addEntry()
        var item = draft
        item.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !item.title.isEmpty else { return }
        item.checklist.removeAll {
            $0.title.trimmingCharacters(in: .whitespaces).isEmpty
        }
        if hasDate {
            item.date = hasTime
                ? date
                : Calendar.current.date(
                    bySettingHour: 9, minute: 0, second: 0, of: date
                ) ?? date
            item.hasTime = hasTime
        } else {
            item.date = nil
            item.hasTime = false
        }
        // Ne pas écraser un statut changé ailleurs (toast Annuler,
        // widget) pendant que le détail était ouvert.
        if let current = store.data.items.first(where: { $0.id == item.id }) {
            item.status = current.status
        }
        draft = item
        store.updateItem(item)
    }
}
