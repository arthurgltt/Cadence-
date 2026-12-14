import SwiftUI
import UIKit

/// Édition d'une carte avant ou après validation. Tout changement est réel et persisté.
struct ItemEditorView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft: ActionItem
    @State private var hasDate: Bool
    @State private var hasTime: Bool
    @State private var date: Date
    @State private var showDeleteConfirmation = false

    init(item: ActionItem) {
        _draft = State(initialValue: item)
        _hasDate = State(initialValue: item.date != nil)
        _hasTime = State(initialValue: item.hasTime)
        _date = State(initialValue: item.date ?? Date().addingTimeInterval(3600))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titre", text: $draft.title, axis: .vertical)
                        .font(.headline)
                    Picker("Type", selection: $draft.kind) {
                        ForEach(ItemKind.allCases, id: \.self) { kind in
                            Label(kind.label, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    Picker("Priorité", selection: $draft.priority) {
                        ForEach(Priority.allCases, id: \.self) { priority in
                            Text(priority.label).tag(priority)
                        }
                    }
                }

                Section(draft.kind == .draft ? "Texte du brouillon" : "Détail") {
                    TextEditor(text: $draft.detail)
                        .frame(minHeight: draft.kind == .draft || draft.kind == .note ? 180 : 90)
                        .font(.body)
                    if (draft.kind == .draft || draft.kind == .note), !draft.detail.isEmpty {
                        Button("Copier le texte", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = draft.detail
                            if store.hapticsEnabled {
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                            }
                        }
                    }
                }

                Section {
                    Toggle("Échéance", isOn: $hasDate.animation(.snappy))
                        .tint(DS.toggleTint)
                    if hasDate {
                        DatePicker(
                            draft.kind == .event ? "Jour" : "Échéance",
                            selection: $date,
                            displayedComponents: [.date]
                        )
                        .environment(\.locale, Locale(identifier: "fr_FR"))
                        Toggle("Heure précise", isOn: $hasTime.animation(.snappy))
                            .tint(DS.toggleTint)
                        if hasTime {
                            DatePicker(
                                "Heure",
                                selection: $date,
                                displayedComponents: [.hourAndMinute]
                            )
                            .environment(\.locale, Locale(identifier: "fr_FR"))
                        }
                    }
                } footer: {
                    Text("Sans heure précise, Cadence affiche seulement le jour et programme le rappel à 9 h.")
                }

                Section {
                    Button("Supprimer", systemImage: "trash", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(DS.background)
            .tint(DS.ink)
            .navigationTitle(draft.kind.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                        .fontWeight(.semibold)
                        .disabled(draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog(
                "Supprimer cet élément ?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Supprimer", role: .destructive) {
                    store.deleteItem(draft)
                    dismiss()
                }
                Button("Annuler", role: .cancel) {}
            }
        }
        .presentationSizing(.form)
    }

    private func save() {
        draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if hasDate {
            draft.date = hasTime
                ? date
                : Calendar.current.date(
                    bySettingHour: 9, minute: 0, second: 0, of: date
                ) ?? date
            draft.hasTime = hasTime
        } else {
            draft.date = nil
            draft.hasTime = false
        }
        store.updateItem(draft)
        if store.hapticsEnabled {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        dismiss()
    }
}
