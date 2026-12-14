import PhotosUI
import SwiftUI
import UIKit

/// Façon d'arriver sur la page Écrire, demandée de l'extérieur
/// (widget, contrôle, Siri). `Runtime.swift` référence ce type :
/// il vit ici, dans la page qu'il désigne.
enum CaptureMode: String, CaseIterable, Identifiable {
    case write, dictate, photo, scan
    var id: String { rawValue }
}

/// Demande extérieure adressée à la page Écrire. Le jeton permet
/// de redemander deux fois le même mode (deux taps widget).
struct WriteRequest: Equatable {
    var mode: CaptureMode
    var token: Int
}

/// Capture v28 : une bulle de verre extrêmement bien pensée,
/// née du bouton + par morphing liquide, ancrée au-dessus du
/// dock et du clavier. Un tap sur + : bulle Écrire immédiate,
/// curseur actif, zéro friction. Dicter, Photo, Scanner vivent
/// dans la bulle, aucun empilement de feuilles. Hauteur
/// adaptative au texte. Fermeture par glissement bas, tap
/// extérieur ou × discret. À l'envoi, la bulle se contracte et
/// les caractères s'en échappent vers le courant de glyphes,
/// puis recomposition exacte sur les lignes destinations.
struct WriteView: View {
    @Environment(AppStore.self) private var store
    @Environment(CaptureEngine.self) private var engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var isActive: Bool = true
    /// Mode demandé à l'ouverture (widget, Siri, dock).
    var request: WriteRequest?
    /// Capture envoyée : texte et identifiant, la racine joue
    /// la scène de glyphes pendant que le moteur trie.
    var onCaptureStarted: (String, UUID) -> Void
    var onClose: () -> Void

    @State private var text = ""
    @State private var pageSource: CaptureSource = .text
    @State private var speech = SpeechService.shared
    @State private var dictationBase = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var isReadingPhoto = false
    @State private var captureError: String?
    /// Jeton d'abandon : quitter la page pendant l'OCR annule l'ajout.
    @State private var generation = 0
    @State private var handledRequestToken = 0
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .body) private var pageFontSize: CGFloat = 20

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @State private var dragOffset: CGFloat = 0

    /// Hauteur adaptative : la bulle grandit avec le texte,
    /// sans jamais manger l'écran.
    private var editorHeight: CGFloat {
        let scale = pageFontSize / 20
        let charactersPerLine = max(13, 34 / Double(scale))
        let lines = text.split(
            separator: "\n", omittingEmptySubsequences: false
        ).reduce(0) { total, line in
            total + max(1, Int(ceil(Double(line.count) / charactersPerLine)))
        }
        let measured = CGFloat(max(lines, 1)) * 27 * scale + 14 * scale
        return min(max(measured, 58 * scale), min(216 * scale, 320))
    }

    var body: some View {
        VStack(spacing: 0) {
            grabber
            ZStack(alignment: .topLeading) {
                editor
                if isReadingPhoto {
                    scanBand
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            if let error = captureError ?? speech.errorMessage {
                errorLine(error)
            }
            if speech.isRecording || speech.isBusy {
                DictationGlyphWave(
                    level: speech.level,
                    active: speech.isRecording
                )
                .frame(height: 30)
                .padding(.horizontal, DS.Space.sm)
                .transition(.opacity)
            }
            controls
        }
        .background {
            if !reduceTransparency {
                RoundedRectangle(cornerRadius: 30).fill(.ultraThinMaterial)
            }
        }
        .background(
            DS.surface.opacity(reduceTransparency ? 1 : 0.72),
            in: .rect(cornerRadius: 30)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 30)
                .strokeBorder(DS.hairline, lineWidth: 0.8)
        }
        .clipShape(.rect(cornerRadius: 30))
        .shadow(color: .black.opacity(0.28), radius: 28, y: 12)
        .offset(y: dragOffset)
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.responsive,
            value: editorHeight
        )
        .animation(DS.Motion.fade, value: isReadingPhoto)
        .animation(
            reduceMotion ? DS.Motion.fade : DS.Motion.responsive,
            value: speech.isRecording
        )
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $photoItem,
            matching: .images
        )
        .sheet(isPresented: $showCamera, onDismiss: {
            if isActive { focusSoon() }
        }) {
            CameraPicker { image in
                Task { await readPhoto(image) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { _, newValue in
            guard let newValue else { return }
            Task {
                if let data = try? await newValue.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await readPhoto(image)
                }
                photoItem = nil
            }
        }
        .onChange(of: speech.transcript) { _, transcript in
            guard speech.phase != .idle else { return }
            text = joined(dictationBase, transcript, separator: " ")
        }
        .onChange(of: isActive) { _, active in
            if active {
                focusSoon()
            } else {
                focused = false
                if speech.isRecording {
                    Task { await stopDictation() }
                }
            }
        }
        .onChange(of: request) { _, newRequest in
            if let newRequest { handle(newRequest) }
        }
        .onAppear {
            AppleModelService.prewarm()
            if let request {
                handle(request)
            } else if isActive {
                focusSoon()
            }
        }
        .onDisappear {
            generation += 1
            speech.cancel()
        }
    }

    /// Poignée de la bulle : glisser vers le bas la referme
    /// dans le bouton +.
    private var grabber: some View {
        ZStack {
            Capsule()
                .fill(DS.inkTertiary)
                .frame(width: 38, height: 5)
            HStack {
                Spacer()
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DS.inkSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(CadencePressStyle())
                .accessibilityLabel("Fermer")
            }
        }
        .frame(height: 44)
        .padding(.horizontal, DS.Space.xs)
        .contentShape(.rect)
        .gesture(
            DragGesture()
                .onChanged { value in
                    dragOffset = max(value.translation.height, 0)
                }
                .onEnded { value in
                    if value.translation.height > 70
                        || value.predictedEndTranslation.height > 140 {
                        onClose()
                    } else {
                        withAnimation(DS.Motion.responsive) {
                            dragOffset = 0
                        }
                    }
                }
        )
        .accessibilityAction(named: "Fermer") { onClose() }
    }

    /// Contrôles intégrés à la bulle : modes à gauche en
    /// icônes fines, envoi en cercle d'encre à droite.
    private var controls: some View {
        HStack(spacing: 2) {
            modeButton(
                symbol: speech.isRecording ? "mic.fill" : "mic",
                label: speech.isRecording
                    ? "Arrêter la dictée" : "Dicter",
                active: speech.isRecording,
                disabled: speech.isBusy
            ) {
                Task { await toggleDictation() }
            }
            modeButton(
                symbol: "photo.on.rectangle",
                label: "Photo",
                active: false,
                disabled: isReadingPhoto || speech.phase != .idle
            ) {
                showPhotoPicker = true
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                modeButton(
                    symbol: "doc.viewfinder",
                    label: "Scanner",
                    active: false,
                    disabled: isReadingPhoto || speech.phase != .idle
                ) {
                    showCamera = true
                }
            }
            Spacer()
            if text.count > 240 {
                Text("\(text.count)")
                    .font(DS.Text.meta)
                    .foregroundStyle(DS.inkTertiary)
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
            Button {
                send()
            } label: {
                Circle()
                    .fill(canSend ? DS.ink : DS.ink.opacity(0.18))
                    .frame(width: 44, height: 44)
                    .overlay {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(
                                canSend ? DS.paper : DS.inkTertiary
                            )
                    }
                    .contentShape(.circle)
            }
            .buttonStyle(CadencePressStyle())
            .disabled(!canSend)
            .accessibilityLabel("Envoyer")
            .animation(DS.Motion.fade, value: canSend)
        }
        .padding(.horizontal, DS.Space.sm)
        .padding(.bottom, DS.Space.sm)
        .padding(.top, 2)
    }

    private func modeButton(
        symbol: String, label: String,
        active: Bool, disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(
                    active ? DS.ink : DS.inkSecondary
                )
                .symbolEffect(
                    .variableColor.iterative,
                    isActive: active && !reduceMotion
                )
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(CadencePressStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
    }

    /// Lecture photo : bande de scan monochrome qui descend la
    /// page, glyphes en tête — jamais un spinner mort.
    private var scanBand: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            let cycle = timeline.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 1.6) / 1.6
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    DS.ink.opacity(0),
                                    DS.ink.opacity(0.08),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(height: 44)
                    HStack(spacing: 6) {
                        ForEach(0..<18, id: \.self) { index in
                            let scanGlyphs = [
                                "@", "#", "%", "*", "+", "=", ":", ".",
                            ]
                            Text(scanGlyphs[index % scanGlyphs.count])
                            .font(.system(
                                size: 10, weight: .medium,
                                design: .monospaced
                            ))
                            .foregroundStyle(DS.inkSecondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .offset(
                    y: CGFloat(cycle) * geometry.size.height * 0.7
                )
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: - La page

    private var editor: some View {
        // v29 : champ système multi-lignes avec placeholder
        // natif. Le TextEditor + placeholder manuel v28
        // chevauchait le curseur sur la première lettre.
        TextField(
            "",
            text: $text,
            prompt: Text("Écrivez en vrac…")
                .foregroundStyle(DS.inkTertiary),
            axis: .vertical
        )
        .font(.system(size: pageFontSize))
        .lineSpacing(5)
        .foregroundStyle(DS.ink)
        .tint(DS.ink)
        .focused($focused)
        .lineLimit(2...7)
        .padding(.horizontal, DS.margin)
        .padding(.vertical, 10)
        .frame(minHeight: max(74, pageFontSize * 3.7), alignment: .topLeading)
        .accessibilityLabel("Capturer")
        .accessibilityHint("Écrivez en vrac, puis touchez Envoyer")
    }

    private func errorLine(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Text(error)
                .font(DS.Text.meta)
                .foregroundStyle(DS.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if captureError == nil, speech.errorSuggestsSettings {
                Button("Ouvrir Réglages") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(DS.Text.meta.weight(.semibold))
                .foregroundStyle(DS.ink)
            }
        }
        .padding(.horizontal, DS.margin)
        .padding(.vertical, DS.Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        }

    // MARK: - Arrivées extérieures

    private func handle(_ request: WriteRequest) {
        // Chaque demande extérieure ne se joue qu'une fois, même
        // si la page réapparaît (TabView, retour au premier plan).
        guard request.token != handledRequestToken else { return }
        handledRequestToken = request.token
        switch request.mode {
        case .write:
            focusSoon()
        case .dictate:
            if speech.phase == .idle {
                Task { await toggleDictation() }
            }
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

    private func focusSoon() {
        Task {
            // Laisser la page se poser avant de lever le clavier.
            try? await Task.sleep(for: .milliseconds(140))
            if isActive { focused = true }
        }
    }

    // MARK: - Dictée et photo : elles écrivent dans la page

    private func toggleDictation() async {
        if speech.isRecording {
            await stopDictation()
        } else if speech.phase == .idle {
            captureError = nil
            dictationBase = text
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pageSource = .voice
            }
            await speech.start()
            focused = true
        }
        Haptics.navigate(enabled: store.hapticsEnabled)
    }

    private func stopDictation() async {
        let finalText = await speech.stopAndFinalize()
        text = joined(dictationBase, finalText, separator: " ")
        if isActive { focused = true }
    }

    private func readPhoto(_ image: UIImage) async {
        isReadingPhoto = true
        defer { isReadingPhoto = false }
        let token = generation
        let recognized = await OCRService.recognizeText(in: image)
        guard token == generation else { return }
        let trimmed = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            captureError = "Aucun texte lisible dans cette image."
        } else {
            captureError = nil
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pageSource = .photo
            }
            text = joined(text, trimmed, separator: "\n")
        }
        if isActive { focused = true }
    }

    private func joined(_ base: String, _ addition: String, separator: String) -> String {
        let addition = addition.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !addition.isEmpty else { return base }
        guard !base.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return addition }
        if base.hasSuffix("\n") || base.hasSuffix(" ") {
            return base + addition
        }
        return base + separator + addition
    }

    // MARK: - Envoi : la feuille se replie, la scène commence

    private func send() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if speech.isRecording {
            // Envoyer pendant la dictée : on finalise la
            // transcription, puis on envoie le tout, un seul geste.
            Task {
                await stopDictation()
                send()
            }
            return
        }
        captureError = nil
        focused = false
        Haptics.capture(enabled: store.hapticsEnabled)
        SoundService.shared.play(.capture, enabled: store.soundsEnabled)

        // La capture créée par submit se retrouve par différence :
        // submit ne retourne que les identifiants provisoires.
        let knownCaptures = Set(store.data.captures.map(\.id))
        engine.submit(text: trimmed, source: pageSource)
        guard let capture = store.data.captures.first(where: {
            !knownCaptures.contains($0.id)
        }) else {
            onClose()
            return
        }

        text = ""
        pageSource = .text
        // La racine joue la scène de glyphes ; la feuille descend
        // pendant que les caractères se détachent. Aucun écran
        // figé, le tri réel se lit dans le courant.
        onCaptureStarted(trimmed, capture.id)
        onClose()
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

    func updateUIViewController(
        _ uiViewController: UIImagePickerController,
        context: Context
    ) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage, dismiss: { dismiss() })
    }

    final class Coordinator: NSObject,
        UIImagePickerControllerDelegate, UINavigationControllerDelegate {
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
