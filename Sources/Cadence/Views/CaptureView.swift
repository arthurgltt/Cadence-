import PhotosUI
import SwiftUI
import UIKit

/// Façon de capturer, choisie dans le menu en verre liquide
/// qui bourgeonne du blob Capturer (Glass Action Menu /
/// Glass Quick Add, SwiftPieces, réimplémentés). Écrire reste
/// le geste le plus rapide : un tap sur le blob ouvre ici.
enum CaptureMode: String, CaseIterable, Identifiable {
    case write, dictate, photo, scan
    var id: String { rawValue }
    var label: String {
        switch self {
        case .write: "Écrire"
        case .dictate: "Dicter"
        case .photo: "Photo"
        case .scan: "Scanner"
        }
    }
    var symbol: String {
        switch self {
        case .write: "keyboard"
        case .dictate: "mic"
        case .photo: "photo.on.rectangle"
        case .scan: "doc.viewfinder"
        }
    }
}

/// Compositeur de capture, friction zéro.
/// Texte : taper, envoyer (retour clavier ou flèche) — c'est rangé.
/// Voix : un tap, parler, un tap — la transcription part toute seule.
/// Photo : choisir ou scanner — le texte lu part tout seul.
/// Aucune validation, aucune attente : le retour est immédiat.
struct CaptureComposer: View {
    @Environment(AppStore.self) private var store
    @Environment(CaptureEngine.self) private var engine
    @Environment(DisintegrationCoordinator.self) private var disintegration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Mode feuille : grand champ autofocus. Mode intégré (Aujourd'hui) : compact.
    var expanded: Bool = false
    /// Façon choisie dans le menu qui bourgeonne du blob.
    var initialMode: CaptureMode = .write
    var onSent: (() -> Void)?

    @State private var text = ""
    @State private var speech = SpeechService.shared
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var isReadingPhoto = false
    @State private var justSent = false
    @State private var captureError: String?
    /// Jeton d'abandon : fermer la feuille pendant l'OCR annule l'envoi.
    @State private var generation = 0
    @FocusState private var focused: Bool
    /// Position globale du champ, point de départ de la désintégration.
    @State private var editorFrame: CGRect = .zero

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if speech.phase != .idle {
                listeningView
                    .transition(
                        .opacity.combined(with: .offset(y: reduceMotion ? 0 : 8))
                    )
            } else {
                editor
                    .transition(
                        .opacity.combined(with: .offset(y: reduceMotion ? 0 : -6))
                    )
            }
            controls
            if let error = captureError ?? speech.errorMessage {
                VStack(alignment: .leading, spacing: DS.Space.sm) {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(DS.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if captureError == nil, speech.errorSuggestsSettings {
                        Button("Ouvrir Réglages") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(DS.primaryLabel)
                        .padding(.horizontal, DS.Space.md)
                        .frame(height: 36)
                        .background(DS.primaryFill, in: .capsule)
                        .buttonStyle(CadencePressStyle())
                    }
                }
            }
        }
        .cadenceAnimation(
            DS.Motion.responsive,
            value: speech.phase,
            reduceMotion: reduceMotion
        )
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in
                Task { await readAndSend(image) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { _, newValue in
            guard let newValue else { return }
            Task {
                if let data = try? await newValue.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await readAndSend(image)
                }
                photoItem = nil
            }
        }
        .onAppear {
            // Préchauffage du moteur Apple dès l'ouverture : le
            // temps de saisie couvre le premier appel froid.
            AppleModelService.prewarm()
            // La capture se reforme sur place dans la façon
            // choisie : écrire = clavier, dicter = écoute,
            // photo/scanner = sélecteur ou appareil ouvert.
            switch initialMode {
            case .write:
                if expanded { focused = true }
            case .dictate:
                Task { await toggleRecording() }
            case .photo:
                showPhotoPicker = true
            case .scan:
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    showCamera = true
                } else {
                    showPhotoPicker = true
                }
            }
        }
        .onDisappear {
            // Fermer la feuille abandonne proprement : micro coupé,
            // OCR en cours annulé, rien n'est envoyé après coup.
            generation += 1
            // Annulation efficace dans toutes les phases,
            // démarrage compris (correctif crash v15).
            speech.cancel()
        }
    }

    // MARK: - Éditeur

    @ViewBuilder
    private var editor: some View {
        if expanded {
            editorField(axis: .vertical)
        } else {
            // Mono-ligne : le retour clavier envoie la capture.
            editorField(axis: .horizontal)
        }
    }

    private func editorField(axis: Axis) -> some View {
        // v11 : champ à taille humaine — title3 SF régulier, plus
        // le très gros serif gras des captures v10. Placeholder
        // maison masqué dès le focus (pas de curseur superposé).
        // Surface relevée discrète : le champ se lit comme une
        // zone de dépôt, les contrôles vivent juste dessous.
        TextField("", text: $text, axis: axis)
        .font(.system(.title3, design: .default))
        .foregroundStyle(DS.ink)
        .tint(DS.ink)
        .focused($focused)
        .lineLimit(expanded ? 3...8 : 1...5)
        .frame(minHeight: expanded ? 96 : nil, alignment: .topLeading)
        .overlay(alignment: .topLeading) {
            if text.isEmpty && !focused {
                Text("Déchargez en vrac…")
                    .font(.system(.title3, design: .default))
                    .foregroundStyle(DS.inkTertiary)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(DS.Space.lg)
        .background(
            DS.surface,
            in: .rect(cornerRadius: 28, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(focused ? DS.accent.opacity(0.65) : DS.hairline, lineWidth: 1)
        )
        .cadenceAnimation(DS.Motion.responsive, value: focused, reduceMotion: reduceMotion)
        .submitLabel(.send)
        .onSubmit { send(text: text, source: .text) }
        .accessibilityLabel("Capture rapide")
        .accessibilityHint("Écrivez en vrac, Cadence organise et range")
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear { editorFrame = geometry.frame(in: .global) }
                    .onChange(of: geometry.frame(in: .global)) { _, frame in
                        editorFrame = frame
                    }
            }
        )
    }

    private var listeningView: some View {
        HStack(spacing: 16) {
            // Dictée : l'essaim réagit à la voix autour de l'orbe.
            SwarmOrbView(
                mode: !speech.isRecording
                    ? .processing
                    : .listening(level: speech.level),
                size: 44
            )
            .padding(.leading, -14)
            Text(listeningText)
                .font(.system(.title3, design: .default))
                .foregroundStyle(speech.transcript.isEmpty ? DS.inkTertiary : DS.ink)
            Spacer(minLength: 0)
        }
        .frame(minHeight: expanded ? 90 : 52, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Dictée en cours")
    }

    private var listeningText: String {
        if speech.isStarting {
            return "Préparation du micro…"
        }
        if speech.isFinalizing {
            return speech.transcript.isEmpty ? "Transcription…" : speech.transcript
        }
        return speech.transcript.isEmpty ? "Je vous écoute…" : speech.transcript
    }

    // MARK: - Contrôles

    private var controls: some View {
        HStack(alignment: .top, spacing: DS.Space.md) {
            controlButton(
                symbol: speech.isRecording ? "stop.fill" : "mic",
                label: speech.isRecording ? "Terminer" : "Dicter"
            ) {
                Task { await toggleRecording() }
            }
            .disabled(speech.isBusy)

            Button {
                showPhotoPicker = true
            } label: {
                ControlLabel(symbol: "photo.on.rectangle", label: "Photo")
            }
            .buttonStyle(CadencePressStyle())
            .disabled(isReadingPhoto || speech.phase != .idle)
            .accessibilityLabel("Capturer depuis une photo")

            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                controlButton(symbol: "doc.viewfinder", label: "Scanner") {
                    showCamera = true
                }
                .disabled(isReadingPhoto || speech.phase != .idle)
            }

            if isReadingPhoto {
                VStack(spacing: 5) {
                    SwarmClusterIcon(size: 26)
                        .frame(width: 46, height: 46)
                        .background(DS.surfaceSecondary, in: .circle)
                    Text("Lecture")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(DS.inkSecondary)
                }
                .frame(width: 56)
                .accessibilityLabel("Lecture de la photo en cours")
            }

            Spacer(minLength: 0)

            sendButton
        }
    }

    private func controlLabel(symbol: String, label: String) -> some View {
        ControlLabel(symbol: symbol, label: label)
    }

    private func controlButton(
        symbol: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            controlLabel(symbol: symbol, label: label)
        }
        .buttonStyle(CadencePressStyle())
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var sendButton: some View {
        let canSend = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && speech.phase == .idle
        Button {
            send(text: text, source: .text)
        } label: {
            ZStack {
                // Bulle d'envoi qui bourgeonne dès qu'il y a du
                // texte (Glass Quick Add) : petite et pâle à
                // vide, pleine et jaune d'encre quand ça part,
                // avec une goutte satellite qui la rejoint.
                Circle()
                    .fill(DS.accent.opacity(canSend ? 0.55 : 0))
                    .frame(width: 12, height: 12)
                    .offset(x: canSend ? 14 : 24, y: canSend ? -14 : -4)
                    .scaleEffect(canSend ? 0.4 : 1)
                BlobShape(wobble: 0.07, phase: canSend || justSent ? 2.1 : 1.3)
                    .fill(canSend || justSent ? DS.primaryFill : DS.surfaceSecondary)
                    .frame(width: 48, height: 48)
                Image(systemName: justSent ? "checkmark" : "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(canSend || justSent ? DS.primaryLabel : DS.inkTertiary)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(CadencePressStyle())
        .disabled(!canSend)
        .scaleEffect(canSend ? 1.1 : 0.78)
        .opacity(canSend || justSent ? 1 : 0.6)
        .cadenceAnimation(.spring(duration: 0.42, bounce: 0.45), value: canSend, reduceMotion: reduceMotion)
        .accessibilityLabel("Envoyer la capture")
    }

    // MARK: - Actions

    /// Envoi immédiat : le clavier se rétracte, la note se désintègre en
    /// particules vers la carte créée, le modèle enrichit en arrière-plan.
    private func send(text rawText: String, source: CaptureSource) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // 1. Le clavier se rétracte tout de suite.
        focused = false
        // 2. Cartes provisoires créées immédiatement.
        let targetIDs = engine.submit(text: trimmed, source: source)
        // 3. La note se désintègre vers l'emplacement exact de la carte.
        disintegration.beginCapture(
            text: trimmed,
            sourceRect: editorFrame,
            targetIDs: targetIDs,
            haptics: store.hapticsEnabled,
            reduceMotion: reduceMotion
        )
        if source == .text { text = "" }
        captureError = nil
        withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
            justSent = true
        }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(reduceMotion ? DS.Motion.fade : DS.Motion.responsive) {
                justSent = false
            }
        }
        onSent?()
    }

    private func toggleRecording() async {
        if speech.isRecording {
            // Arrêt + transcription finale attendue : aucun mot perdu,
            // puis envoi automatique — zéro geste de plus.
            let finalText = await speech.stopAndFinalize()
            if !finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                send(text: finalText, source: .voice)
            }
        } else if speech.phase == .idle {
            focused = false
            await speech.start()
        }
        if store.hapticsEnabled {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    private func readAndSend(_ image: UIImage) async {
        isReadingPhoto = true
        defer { isReadingPhoto = false }
        let token = generation
        let recognized = await OCRService.recognizeText(in: image)
        guard token == generation else { return } // feuille fermée entre-temps
        if recognized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            captureError = "Aucun texte lisible n'a été trouvé dans cette image."
        } else {
            send(text: recognized, source: .photo)
        }
    }
}

/// Feuille de capture : grand champ autofocus, envoi = fermeture immédiate.
struct CaptureView: View {
    var mode: CaptureMode = .write
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.lg) {
            HStack(alignment: .center) {
                // Un seul titre, à taille humaine : l'eyebrow
                // « CAPTURE » doublonnait le geste (constat v10).
                Text("Déchargez.")
                    .font(DS.screenTitle)
                    .foregroundStyle(DS.ink)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.ink)
                        .frame(width: 38, height: 38)
                        .background(DS.surfaceSecondary, in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(CadencePressStyle())
                .accessibilityLabel("Fermer")
            }

            CaptureComposer(expanded: true, initialMode: mode) {
                // Envoi = retour immédiat à l'écran précédent.
                Task {
                    try? await Task.sleep(for: .milliseconds(180))
                    dismiss()
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.pageMargin)
        .padding(.top, DS.Space.xl)
        .background(DS.background)
        // Pied de page ancré à la zone sûre basse : il remonte
        // avec le clavier au lieu d'être tronqué par lui, et
        // reste lisible feuille ouverte comme fermée.
        .safeAreaInset(edge: .bottom) {
            Text("Cadence organise et range, sans validation. Vous pouvez corriger ou annuler ensuite.")
                .font(.footnote)
                .foregroundStyle(DS.inkTertiary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.pageMargin)
                .padding(.vertical, DS.Space.md)
                .background(DS.background)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear {
            // Préchauffage dès l'ouverture de la feuille, avant
            // même le focus du champ.
            AppleModelService.prewarm()
        }
    }
}

/// Appareil photo système pour scanner un document.
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage, dismiss: { dismiss() })
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (UIImage) -> Void
        let dismiss: () -> Void

        init(onImage: @escaping (UIImage) -> Void, dismiss: @escaping () -> Void) {
            self.onImage = onImage
            self.dismiss = dismiss
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                onImage(image)
            }
            dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}


/// Contrôle de capture : icône dans un cercle, libellé complet dessous.
/// Largeur fixe — les libellés ne sont jamais tronqués (constat v2 :
/// « Dic… », « P… », « Sc… »).
struct ControlLabel: View {
    let symbol: String
    let label: String

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(DS.ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 46, height: 46)
                .background(DS.surfaceSecondary, in: .circle)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(DS.inkSecondary)
                .fixedSize()
        }
        .frame(width: 56)
        .contentShape(.rect)
    }
}
