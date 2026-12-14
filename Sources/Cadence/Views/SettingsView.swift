import SwiftUI

/// Réglages : six lignes, rien d'autre en surface —
/// Apparence, Retour haptique, Sons, Ambiance, Rappel
/// quotidien, Valider avant de ranger. Le diagnostic (moteur, dernier tri, partage widget,
/// export, téléchargement du secours) vit derrière un appui long
/// sur le titre, et l'action VoiceOver du même nom.
struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var showDiagnostic = false

    var body: some View {
        @Bindable var store = store

        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(spacing: 0) {
                Hairline()
                appearanceRow
                Hairline()
                toggleRow("Retour haptique", isOn: $store.hapticsEnabled)
                Hairline()
                toggleRow("Sons", isOn: $store.soundsEnabled)
                Hairline()
                toggleRow("Ambiance", isOn: $store.ambienceEnabled)
                Hairline()
                reminderRow
                Hairline()
                toggleRow(
                    "Valider avant de ranger",
                    isOn: $store.validationMode
                )
                Hairline()
            }
            Spacer()
        }
        .padding(.horizontal, DS.margin)
        .padding(.top, DS.Space.sm)
        .background(DS.paper)
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showDiagnostic) {
            DiagnosticView()
        }
        .onAppear {
            store.publishWidgetSnapshot(force: true)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Réglages")
                .font(DS.Text.sheetTitle)
                .foregroundStyle(DS.ink)
                .onLongPressGesture {
                    showDiagnostic = true
                }
                .accessibilityAddTraits(.isHeader)
                .accessibilityAction(named: "Diagnostic") {
                    showDiagnostic = true
                }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DS.inkSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(CadencePressStyle())
            .accessibilityLabel("Fermer")
        }
        .padding(.bottom, DS.Space.sm)
    }

    private var appearanceRow: some View {
        @Bindable var store = store
        return HStack {
            Text("Apparence")
                .font(DS.Text.interface)
                .foregroundStyle(DS.ink)
            Spacer()
            Picker("Apparence", selection: $store.appearance) {
                ForEach(Appearance.allCases, id: \.self) { appearance in
                    Text(appearance.label).tag(appearance)
                }
            }
            .pickerStyle(.menu)
            .tint(DS.inkSecondary)
            .labelsHidden()
        }
        .frame(minHeight: 52)
    }

    private var reminderRow: some View {
        @Bindable var store = store
        return HStack(spacing: DS.Space.xs) {
            Text("Rappel quotidien")
                .font(DS.Text.interface)
                .foregroundStyle(DS.ink)
            Spacer()
            if store.dailyReminderEnabled {
                DatePicker(
                    "Heure du rappel",
                    selection: reminderTimeBinding,
                    displayedComponents: .hourAndMinute
                )
                .environment(\.locale, Locale(identifier: "fr_FR"))
                .tint(DS.ink)
                .labelsHidden()
            }
            Toggle("Rappel quotidien", isOn: $store.dailyReminderEnabled)
                .toggleStyle(LiquidSwitchStyle())
                .labelsHidden()
        }
        .frame(minHeight: 52)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(DS.Text.interface)
                .foregroundStyle(DS.ink)
        }
        .toggleStyle(LiquidSwitchStyle(rowTapTarget: true))
        .frame(minHeight: 52)
    }

    private var reminderTimeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: store.dailyReminderHour,
                    minute: store.dailyReminderMinute,
                    second: 0,
                    of: Date()
                ) ?? Date()
            },
            set: { newValue in
                let components = Calendar.current.dateComponents(
                    [.hour, .minute], from: newValue
                )
                store.dailyReminderHour = components.hour ?? 8
                store.dailyReminderMinute = components.minute ?? 0
            }
        )
    }
}

/// Diagnostic discret : tout ce qui a quitté la surface. Moteur,
/// dernier tri, partage widget, export Markdown, et le modèle de
/// secours téléchargeable — jamais silencieux : le téléchargement
/// de 1,1 Go demande un consentement explicite, chiffré.
struct DiagnosticView: View {
    @Environment(AppStore.self) private var store
    @Environment(ModelManager.self) private var modelManager
    @Environment(CaptureEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss

    @State private var exportURL: URL?
    @State private var appleStatus = AppleModelService.status
    @State private var showDownloadConsent = false
    @State private var showDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            List {
                Section("Moteur") {
                    LabeledContent("Apple", value: appleStatus.title)
                    LabeledContent("Secours local", value: modelStateText)
                    modelAction
                }
                Section("Dernier tri") {
                    if let lastSort = engine.lastSort {
                        LabeledContent("Durée", value: lastSortText(lastSort))
                        if !lastSort.reason.isEmpty {
                            LabeledContent("Repli", value: lastSort.reason)
                        }
                    } else {
                        LabeledContent("Dernier tri", value: "Aucun")
                    }
                }
                Section("Widget") {
                    LabeledContent(
                        "Groupe",
                        value: store.widgetGroupID ?? "Non accordé"
                    )
                    LabeledContent(
                        "Instantané",
                        value: store.widgetSnapshotWritten ? "Écrit" : "Non écrit"
                    )
                }
                Section("Données") {
                    LabeledContent("Version", value: appVersion)
                    LabeledContent(
                        "Notes",
                        value: "\(store.data.items.count)"
                    )
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label(
                                "Exporter en Markdown",
                                systemImage: "square.and.arrow.up"
                            )
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(DS.paper)
            .tint(DS.ink)
            .navigationTitle("Diagnostic")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            exportURL = store.exportMarkdown()
            modelManager.refreshState()
            appleStatus = AppleModelService.status
            if appleStatus.isAvailable { AppleModelService.prewarm() }
        }
        .confirmationDialog(
            "Télécharger le modèle de secours ?",
            isPresented: $showDownloadConsent,
            titleVisibility: .visible
        ) {
            Button("Télécharger (\(ModelSpec.expectedSizeText))") {
                modelManager.startDownload()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(
                "Le secours local (\(ModelSpec.expectedSizeText)) "
                    + "prend le relais si le moteur Apple est "
                    + "indisponible. Il reste sur l'iPhone. "
                    + "Préférez le Wi-Fi."
            )
        }
        .confirmationDialog(
            "Supprimer le secours local ?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Supprimer") {
                modelManager.deleteModel()
            }
            Button("Annuler", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var modelAction: some View {
        switch modelManager.state {
        case .ready:
            Button {
                showDeleteConfirmation = true
            } label: {
                Text("Supprimer le secours local")
            }
        case .downloading(let progress, _):
            HStack(spacing: DS.Space.sm) {
                ProgressView(value: progress)
                    .tint(DS.ink)
                Button("Pause") { modelManager.pauseDownload() }
            }
        default:
            Button {
                showDownloadConsent = true
            } label: {
                Text(downloadButtonTitle)
            }
        }
    }

    private var downloadButtonTitle: String {
        switch modelManager.state {
        case .updateAvailable:
            "Mettre à jour le secours (\(ModelSpec.expectedSizeText))"
        case .paused: "Reprendre le secours"
        case .failed: "Réessayer le secours"
        default: "Télécharger le secours (\(ModelSpec.expectedSizeText))"
        }
    }

    private var modelStateText: String {
        switch modelManager.state {
        case .missing: "Non téléchargé"
        case .updateAvailable: "Mise à jour disponible"
        case .downloading(let progress, _): "\(Int(progress * 100)) %"
        case .paused: "En pause"
        case .ready(let size):
            "Prêt · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))"
        case .failed: "Échec"
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
            as? String ?? "30.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"]
            as? String ?? "31"
        return "\(version) (\(build))"
    }

    private func lastSortText(_ sort: CaptureEngine.LastSort) -> String {
        let seconds = sort.seconds.formatted(
            .number.precision(.fractionLength(1))
                .locale(Locale(identifier: "fr_FR"))
        )
        return "\(seconds) s · \(sort.engine) · \(sort.cardCount) notes"
    }
}

/// Liquid Switch monochrome (SwiftPieces, réimplémenté) : le
/// curseur glisse en ressort et s'étire légèrement en route,
/// piste encre quand actif, gris quand inactif. Aucune couleur.
struct LiquidSwitchStyle: ToggleStyle {
    var rowTapTarget = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stretching = false

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            if rowTapTarget {
                configuration.label
            } else {
                configuration.label
                    .contentShape(.rect)
                    .onTapGesture { configuration.isOn.toggle() }
            }
            Spacer()
            switchControl(configuration)
        }
        .contentShape(.rect)
        .modifier(TapTarget(
            enabled: rowTapTarget,
            action: { configuration.isOn.toggle() }
        ))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(configuration.isOn ? "Activé" : "Désactivé")
        .accessibilityAction { configuration.isOn.toggle() }
    }

    private func switchControl(
        _ configuration: Configuration
    ) -> some View {
        ZStack(alignment: configuration.isOn ? .trailing : .leading) {
            Capsule()
                .fill(configuration.isOn ? DS.ink : DS.inkTertiary.opacity(0.45))
                .frame(width: 52, height: 32)
            Circle()
                .fill(DS.paper)
                .frame(width: 26, height: 26)
                .scaleEffect(
                    x: stretching && !reduceMotion ? 1.28 : 1,
                    y: 1, anchor: .center
                )
                .padding(3)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        }
        .animation(
            reduceMotion ? DS.Motion.fade
                : .spring(response: 0.34, dampingFraction: 0.68),
            value: configuration.isOn
        )
        .onChange(of: configuration.isOn) { _, _ in
            guard !reduceMotion else { return }
            stretching = true
            Task {
                try? await Task.sleep(for: .milliseconds(190))
                stretching = false
            }
        }
        .modifier(TapTarget(
            enabled: !rowTapTarget,
            action: { configuration.isOn.toggle() }
        ))
    }
}

private struct TapTarget: ViewModifier {
    var enabled: Bool
    var action: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.onTapGesture(perform: action)
        } else {
            content
        }
    }
}
