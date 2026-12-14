import SwiftUI

/// Réglages en langage consommateur, monochromes, tout est réel.
/// Aucun jargon technique au premier plan.
struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(ModelManager.self) private var modelManager
    @Environment(CaptureEngine.self) private var engine

    @State private var speech = SpeechService.shared
    @State private var exportURL: URL?
    @State private var showDeleteModelConfirmation = false
    @State private var appleStatus = AppleModelService.status
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var store = store

        VStack(spacing: 0) {
            EditorialHeader(
                eyebrow: "CADENCE",
                title: "Réglages",
                showsSettingsButton: false
            )

            ScrollView {
            VStack(alignment: .leading, spacing: DS.sectionSpacing) {

                section("Apparence", symbol: "circle.lefthalf.filled") {
                    Picker("Thème", selection: $store.appearance) {
                        ForEach(Appearance.allCases, id: \.self) { appearance in
                            Text(appearance.label).tag(appearance)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.vertical, 4)

                    rowDivider
                    toggleRow("Retour haptique", isOn: $store.hapticsEnabled)
                }

                section("Organisation", symbol: "tray.full") {
                    toggleRow("Valider avant de ranger", isOn: $store.validationMode)
                    Text("Désactivé, Cadence range tout immédiatement. Activé, chaque carte attend votre swipe dans l'Archive.")
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .lineSpacing(2)
                        .padding(.vertical, 4)
                }

                section("Notifications", symbol: "bell") {
                    toggleRow("Rappel quotidien", isOn: $store.dailyReminderEnabled)
                    if store.dailyReminderEnabled {
                        rowDivider
                        DatePicker(
                            "Heure",
                            selection: reminderTimeBinding,
                            displayedComponents: .hourAndMinute
                        )
                        .environment(\.locale, Locale(identifier: "fr_FR"))
                        .tint(DS.ink)
                        .padding(.vertical, 4)
                    }
                    Text("Vos échéances programment aussi un rappel local à l'heure prévue.")
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .lineSpacing(2)
                        .padding(.vertical, 4)
                }

                section("Intelligence locale", symbol: "cpu") {
                    // v12.3 : le moteur Apple intégré est le moteur
                    // principal ; le téléchargement local n'est qu'un
                    // secours optionnel, jamais présenté comme requis.
                    valueRow("Moteur", value: appleStatus.title)
                    Text(appleStatus.explanation)
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 10)
                    rowDivider
                    valueRow("Secours local optionnel", value: modelStateText)
                    rowDivider
                    lastSortRow
                    rowDivider
                    modelAction
                    Text("Tout tourne sur votre iPhone, hors ligne. Aucune donnée n'est envoyée vers un serveur.")
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .lineSpacing(2)
                        .padding(.vertical, 4)
                }

                section("Dictée", symbol: "mic") {
                    valueRow("Reconnaissance vocale", value: voiceStateText)
                    Text("Transcription française sur l'appareil, en direct pendant que vous parlez. Aucun audio ne quitte l'iPhone.")
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .lineSpacing(2)
                        .padding(.vertical, 4)
                }

                section("Widgets et Siri", symbol: "sparkles") {
                    // v20 : état réel, mesuré — conteneur accordé
                    // après signature et écriture de l'instantané
                    // réussie, ou l'inverse, dit tel quel.
                    valueRow(
                        "Widget",
                        value: widgetStatusText
                    )
                    Text("Ajoutez le widget Cadence à l'écran d'accueil : en grand et en moyen, votre liste du jour et à venir avec cases à cocher et boutons Écrire, Dicter, Photo ; en petit, la prochaine échéance. Il vit aussi sur l'écran verrouillé, et le contrôle « Capturer dans Cadence » dans le Centre de l'iPhone et sur le bouton Action.")
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 10)
                    if let groupID = store.widgetGroupID {
                        rowDivider
                        valueRow("Partage", value: groupID)
                    }
                    rowDivider
                    valueRow("Siri et Raccourcis", value: "5 actions intégrées")
                    Text("Les actions Cadence vivent dans l'app Raccourcis (recherchez « Cadence ») et répondent à Siri sans configuration. Si Siri ne les connaît pas encore juste après une mise à jour, ouvrez Cadence une fois : le catalogue se rafraîchit au lancement.")
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 10)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("À essayer, sans configuration :")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(DS.ink)
                        ForEach(siriPhrases, id: \.self) { phrase in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "mic.fill")
                                    .font(.caption2)
                                    .foregroundStyle(DS.accent)
                                    .padding(.top, 3)
                                    .accessibilityHidden(true)
                                Text("« \(phrase) »")
                                    .font(.footnote)
                                    .foregroundStyle(DS.inkSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Text("Avec Siri AI, demandez aussi naturellement de créer une note dans Cadence : elle passe par le même tri local. Tout reste sur l'iPhone.")
                            .font(.footnote)
                            .foregroundStyle(DS.inkTertiary)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                    .padding(.vertical, 10)
                }

                section("Données", symbol: "externaldrive") {
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            HStack {
                                Text("Exporter en Markdown")
                                    .foregroundStyle(DS.ink)
                                Spacer()
                                Image(systemName: "square.and.arrow.up")
                                    .foregroundStyle(DS.inkSecondary)
                            }
                            .padding(.vertical, 12)
                            .contentShape(.rect)
                        }
                        rowDivider
                    }
                    valueRow("Captures", value: "\(store.data.captures.count)")
                    rowDivider
                    valueRow("Éléments", value: "\(store.data.items.count)")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Hairline()
                    HStack {
                        Text("Cadence")
                            .font(.system(.body, design: .serif).weight(.semibold))
                            .foregroundStyle(DS.ink)
                        Spacer()
                        Text("Version \(appVersion)")
                            .font(.footnote)
                            .foregroundStyle(DS.inkTertiary)
                    }
                    .padding(.top, 10)
                    Text("Chef de cabinet 100 % local. Confidentialité totale, par conception.")
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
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
        .background(DS.background)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            // Diagnostic widget à jour à l'affichage des Réglages.
            store.publishWidgetSnapshot(force: true)
            exportURL = store.exportMarkdown()
            modelManager.refreshState()
            appleStatus = AppleModelService.status
            if appleStatus.isAvailable { AppleModelService.prewarm() }
            Task { await speech.refreshVoiceModelState() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            appleStatus = AppleModelService.status
            if appleStatus.isAvailable { AppleModelService.prewarm() }
        }
        .onChange(of: store.data.items.count) { _, _ in
            exportURL = store.exportMarkdown()
        }
        .onChange(of: store.data.captures.count) { _, _ in
            exportURL = store.exportMarkdown()
        }
        .confirmationDialog(
            "Supprimer le secours local ?",
            isPresented: $showDeleteModelConfirmation,
            titleVisibility: .visible
        ) {
            Button("Supprimer", role: .destructive) {
                modelManager.deleteModel()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(appleStatus.isAvailable
                ? "Vos captures et éléments sont conservés. Le moteur Apple intégré continuera de trier sans téléchargement ; ce secours pourra être retéléchargé plus tard (\(ModelSpec.expectedSizeText))."
                : "Vos captures et éléments sont conservés. Cadence continuera avec l'analyse locale ; ce secours pourra être retéléchargé plus tard (\(ModelSpec.expectedSizeText)).")
        }
    }

    /// Diagnostic du dernier tri (v11) : durée réelle, moteur
    /// utilisé, et — quand le modèle n'a pas trié — la raison du
    /// repli en seconde ligne discrète. En langage simple, pour
    /// voir sur l'appareil ce qui s'est passé, sans jargon.
    @ViewBuilder
    private var lastSortRow: some View {
        if let lastSort = engine.lastSort {
            VStack(alignment: .leading, spacing: 0) {
                valueRow(
                    "Dernier tri",
                    value: lastSortText(lastSort)
                )
                if !lastSort.reason.isEmpty {
                    Text("Repli : \(lastSort.reason)")
                        .font(.footnote)
                        .foregroundStyle(DS.inkTertiary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 10)
                        .accessibilityLabel("Raison du repli : \(lastSort.reason)")
                }
            }
        } else {
            valueRow("Dernier tri", value: "Aucun pour l'instant")
        }
    }

    private func lastSortText(_ sort: CaptureEngine.LastSort) -> String {
        let seconds = sort.seconds.formatted(
            .number.precision(.fractionLength(1))
                .locale(Locale(identifier: "fr_FR"))
        )
        let cards = sort.cardCount > 1
            ? "\(sort.cardCount) cartes" : "1 carte"
        let base = "\(seconds) s · \(sort.engine) · \(cards)"
        // La raison du repli a sa propre ligne ; le suffixe ne sert
        // que si le repli n'a pas de raison renseignée.
        return sort.usedFallback && sort.reason.isEmpty
            ? base + " · repli" : base
    }

    // MARK: - Blocs

    private func section<Content: View>(
        _ title: String,
        symbol: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            SectionLabel(text: title, symbol: symbol)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
        }
    }

    private var rowDivider: some View {
        Hairline()
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .foregroundStyle(DS.ink)
        }
        .tint(DS.toggleTint)
        .padding(.vertical, 8)
    }

    private func valueRow(_ title: String, value: String) -> some View {
        // v9 : la valeur longue (« Rapide · Apple Intelligence »)
        // ne doit ni être coupée ni écraser le titre ; elle passe
        // proprement à la ligne, alignée à droite.
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title)
                .foregroundStyle(DS.ink)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(DS.inkSecondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var modelAction: some View {
        if case .updateAvailable = modelManager.state {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    modelManager.startDownload()
                } label: {
                    Text(downloadButtonTitle)
                        .fontWeight(.semibold)
                        .foregroundStyle(DS.ink)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                Text("Secours optionnel, plus léger. L'ancien secours reste actif pendant le téléchargement, puis est supprimé.")
                    .font(.footnote)
                    .foregroundStyle(DS.inkTertiary)
                    .lineSpacing(2)
                    .padding(.bottom, 8)
            }
        } else if case .ready = modelManager.state {
            Button(role: .destructive) {
                showDeleteModelConfirmation = true
            } label: {
                Text("Supprimer le secours local")
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else if case .downloading(let progress, _) = modelManager.state {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(DS.hairline)
                        Rectangle().fill(DS.ink)
                            .frame(width: geometry.size.width * progress)
                    }
                }
                .frame(height: 2)
                Button("Mettre en pause") {
                    modelManager.pauseDownload()
                }
                .foregroundStyle(DS.ink)
                .buttonStyle(.plain)
            }
            .padding(.vertical, 12)
        } else {
            Button {
                modelManager.startDownload()
            } label: {
                Text(downloadButtonTitle)
                    .fontWeight(.semibold)
                    .foregroundStyle(DS.ink)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    /// État réel du widget, sans promesse : partage accordé
    /// et instantané écrit, partage accordé seul, ou aucun
    /// conteneur (signature sans App Group).
    private var widgetStatusText: String {
        if store.widgetSharingAvailable && store.widgetSnapshotWritten {
            return "Prêt · liste synchronisée"
        }
        if store.widgetSharingAvailable {
            return "Partage prêt · synchronisation à la prochaine ouverture"
        }
        return "Capture seule · partage non accordé à la signature"
    }

    private var siriPhrases: [String] {
        [
            "Note réviser l'histoire pour jeudi dans Cadence",
            "Quelle est ma prochaine échéance dans Cadence ?",
            "Résumé du jour Cadence",
            "Termine l'évaluation d'histoire dans Cadence",
        ]
    }

    private var voiceStateText: String {
        switch speech.voiceModelState {
        case .unknown: "Vérification…"
        case .ready: "Prêt · français"
        case .needsDownload, .downloading: "Vérification…"
        case .unavailable: "Indisponible en français"
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var downloadButtonTitle: String {
        switch modelManager.state {
        case .updateAvailable: "Mettre à jour le secours (\(ModelSpec.expectedSizeText))"
        case .missing: "Télécharger le secours optionnel (\(ModelSpec.expectedSizeText))"
        case .paused: "Reprendre le secours optionnel"
        case .failed: "Réessayer le secours optionnel"
        default: "Télécharger le secours optionnel"
        }
    }

    private var modelStateText: String {
        switch modelManager.state {
        case .missing:
            "Non téléchargé"
        case .updateAvailable:
            "Mise à jour disponible"
        case .downloading(let progress, _):
            "Téléchargement · \(Int(progress * 100)) %"
        case .paused:
            "En pause"
        case .ready(let size):
            "Prêt · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))"
        case .failed:
            "Échec du téléchargement"
        }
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
                let components = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                store.dailyReminderHour = components.hour ?? 8
                store.dailyReminderMinute = components.minute ?? 0
            }
        )
    }
}
