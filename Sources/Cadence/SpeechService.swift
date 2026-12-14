import AVFoundation
import Foundation
import Observation
import Speech
import UIKit

/// Dictée locale française, v18 — un seul chemin, le plus fiable.
///
/// l'utilisateur signale encore en v17 : « l'option de dictée fait
/// toujours crasher l'application », malgré la réécriture v15.
/// Le chemin SpeechTranscriber (analyseur, convertisseur,
/// pack de langue téléchargé) est donc RETIRÉ entièrement :
/// trop de surface instable sur son appareil. Il ne reste que
/// `SFSpeechRecognizer` sur l'appareil, en français — le moteur
/// système éprouvé, sans téléchargement, sans convertisseur,
/// sans analyseur. Si la reconnaissance sur l'appareil n'est
/// pas disponible en français, la dictée l'explique et propose
/// l'écriture ; elle ne tente aucun autre chemin.
///
/// Conservés de la v15 : machine à états (repos → démarrage →
/// écoute → finalisation), jeton de génération, tap installé
/// moteur arrêté au format matériel réel, interruptions et
/// bascules d'app qui arrêtent proprement, texte conservé,
/// échéance dure à l'arrêt. Aucun crash possible par
/// construction : un seul moteur, une seule tâche, un seul tap.
@MainActor
@Observable
final class SpeechService {
    static let shared = SpeechService()

    /// Phase unique et exhaustive : un seul démarrage possible,
    /// un seul arrêt, aucun état intermédiaire invisible.
    enum Phase: Equatable {
        case idle
        case starting
        case recording
        case finalizing
    }
    private(set) var phase: Phase = .idle

    var isRecording: Bool { phase == .recording }
    var isFinalizing: Bool { phase == .finalizing }
    var isStarting: Bool { phase == .starting }
    /// Occupé au sens de l'interface : bouton dictée verrouillé
    /// sauf pour arrêter une écoute en cours.
    var isBusy: Bool { phase == .starting || phase == .finalizing }

    private(set) var transcript = ""
    private(set) var errorMessage: String?
    /// Vrai quand l'issue utile est d'ouvrir les Réglages iOS
    /// (permission micro ou reconnaissance refusée).
    private(set) var errorSuggestsSettings = false
    /// Niveau de voix normalisé 0…1, pour l'orbe pendant la dictée.
    private(set) var level: Double = 0

    /// État du modèle vocal, pour les Réglages (langage consommateur).
    enum VoiceModelState: Equatable {
        case unknown
        case ready
        case needsDownload
        case downloading(progress: Double)
        case unavailable
    }
    private(set) var voiceModelState: VoiceModelState = .unknown

    private let requestedLocale = Locale(identifier: "fr_FR")
    private let audioEngine = AVAudioEngine()

    /// Jeton de session : incrémenté à chaque démarrage,
    /// annulation et interruption. Tout travail asynchrone d'une
    /// génération périmée s'arrête sans toucher à l'état.
    private var generation = 0

    // Session SFSpeechRecognizer, unique chemin v18.
    private var legacyRecognizer: SFSpeechRecognizer?
    private var legacyRequest: SFSpeechAudioBufferRecognitionRequest?
    private var legacyTask: SFSpeechRecognitionTask?
    private var legacyFinalContinuation: CheckedContinuation<String, Never>?
    private let legacyGate = LegacyAudioGate()

    private var observers: [NSObjectProtocol] = []

    private init() {
        installLifecycleObservers()
    }

    // MARK: - Disponibilité (aucun téléchargement en v18)

    /// Relit la disponibilité réelle de la reconnaissance
    /// française sur l'appareil. Aucun pack à télécharger :
    /// c'est le moteur système, prêt ou absent.
    func refreshVoiceModelState() async {
        let recognizer = SFSpeechRecognizer(locale: requestedLocale)
        voiceModelState = (recognizer?.isAvailable == true
            && recognizer?.supportsOnDeviceRecognition == true)
            ? .ready : .unavailable
    }

    // MARK: - Dictée : démarrage

    func start() async {
        // La garde qui manquait en v14 : dès le premier tap, la
        // phase quitte `.idle` et tout second démarrage — double
        // tap, mode Dicter automatique + tap manuel — est ignoré.
        guard phase == .idle else { return }
        phase = .starting
        generation += 1
        let session = generation
        errorMessage = nil
        errorSuggestsSettings = false
        transcript = ""
        level = 0

        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard isCurrent(session) else { return }
        guard micGranted else {
            fail(
                "L'accès au micro est refusé. Vous pouvez l'autoriser "
                    + "dans Réglages, ou écrire votre note.",
                suggestsSettings: true
            )
            return
        }

        await startLegacy(session: session)
    }

    private func isCurrent(_ session: Int) -> Bool {
        session == generation && phase == .starting
    }

    /// Échec propre : retour au repos, message clair, aucune
    /// ressource audio laissée ouverte.
    private func fail(_ message: String, suggestsSettings: Bool = false) {
        teardownAudio()
        phase = .idle
        level = 0
        setError(message, suggestsSettings: suggestsSettings)
    }

    private func setError(_ message: String, suggestsSettings: Bool = false) {
        errorMessage = message
        errorSuggestsSettings = suggestsSettings
    }

    // MARK: - Dictée : arrêt et annulation

    /// Arrête l'enregistrement, attend la transcription finale
    /// (les derniers mots ne sont pas perdus) sous échéance dure,
    /// et retourne le texte complet.
    func stopAndFinalize() async -> String {
        guard phase == .recording else { return transcript }
        phase = .finalizing
        level = 0
        let session = generation
        stopAudioEngine()

        if legacyTask != nil {
            let finalText = await finishLegacy()
            if session == generation, !finalText.isEmpty {
                transcript = finalText
            }
        }

        deactivateAudioSession()
        if session == generation { phase = .idle }
        return transcript
    }

    /// Annulation immédiate sans envoi (fermeture de la feuille,
    /// interruption, bascule d'app). Efficace dans TOUTES les
    /// phases, démarrage compris — le trou v14.
    func cancel() {
        guard phase != .idle else { return }
        generation += 1
        teardownAudio()
        phase = .idle
        level = 0
        deactivateAudioSession()
    }

    /// Coupe tout ce qui peut l'être sans attendre : moteur,
    /// tap, flux d'entrée, tâches, demande héritée.
    private func teardownAudio() {
        stopAudioEngine()
        _ = legacyGate.end()
        let continuation = legacyFinalContinuation
        legacyFinalContinuation = nil
        continuation?.resume(returning: transcript)
        legacyTask?.cancel()
        legacyTask = nil
        legacyRequest = nil
        legacyRecognizer = nil
    }

    // MARK: - SFSpeechRecognizer sur l'appareil (unique chemin)

    private func startLegacy(session: Int) async {
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard isCurrent(session) else { return }
        guard speechStatus == .authorized else {
            fail(
                "L'accès à la reconnaissance vocale est refusé. "
                    + "Vous pouvez l'autoriser dans Réglages, ou écrire votre note.",
                suggestsSettings: true
            )
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: requestedLocale),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition
        else {
            fail("La dictée française n'est pas disponible sur cet appareil. Vous pouvez écrire votre note.")
            return
        }
        legacyRecognizer = recognizer

        do {
            try activateAudioSession()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            request.addsPunctuation = true
            legacyRequest = request
            legacyGate.reset(request: request)
            let gate = legacyGate
            let levelMeter = LevelMeter { [weak self] value in
                Task { @MainActor in
                    guard let self, session == self.generation,
                          self.phase == .recording
                    else { return }
                    self.level = value
                }
            }

            // Tâche créée AVANT le tap : aucun tampon ne part
            // vers une demande sans tâche attachée.
            legacyTask = recognizer.recognitionTask(with: request) {
                [weak self] result, error in
                guard let self else { return }
                Task { @MainActor in
                    guard session == self.generation else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                    }
                    if error != nil || (result?.isFinal ?? false) {
                        self.resumeLegacyFinal()
                    }
                }
            }
            try startAudioEngine { buffer in
                levelMeter.publish(buffer)
                gate.append(buffer)
            }
            phase = .recording
        } catch {
            guard isCurrent(session) else { return }
            fail("La dictée n'a pas pu démarrer. Réessayez dans un instant, ou écrivez votre note.")
        }
    }

    private func finishLegacy() async -> String {
        let request = legacyGate.end()
        request?.endAudio()

        let finalText = await withCheckedContinuation { continuation in
            legacyFinalContinuation = continuation
            // Délai maximal : on ne bloque jamais l'interface.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                self?.resumeLegacyFinal()
            }
        }
        legacyTask?.cancel()
        legacyTask = nil
        legacyRequest = nil
        legacyRecognizer = nil
        return finalText
    }

    private func resumeLegacyFinal() {
        let continuation = legacyFinalContinuation
        legacyFinalContinuation = nil
        continuation?.resume(returning: transcript)
    }

    // MARK: - Audio

    private func activateAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Démarre le moteur audio avec le format matériel du micro.
    /// Règles anti-exception AVFoundation :
    /// - moteur arrêté avant toute installation de tap ;
    /// - format matériel relu APRÈS activation de la session et
    ///   validé (taux et canaux strictement positifs) ;
    /// - tap installé avec `nil` (format réel de l'entrée,
    ///   jamais un format deviné).
    private func startAudioEngine(
        onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void
    ) throws {
        if audioEngine.isRunning { audioEngine.stop() }
        let inputNode = audioEngine.inputNode
        inputNode.removeTap(onBus: 0)
        let hardwareFormat = inputNode.outputFormat(forBus: 0)
        guard hardwareFormat.sampleRate > 0, hardwareFormat.channelCount > 0
        else {
            throw NSError(
                domain: "Cadence.Speech", code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "Format audio d'entrée invalide."
                ]
            )
        }
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: nil) {
            buffer, _ in
            onBuffer(buffer)
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            throw error
        }
    }

    private func stopAudioEngine() {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
    }

    // MARK: - Interruptions et cycle de vie

    /// Appel entrant, Siri, bascule d'app, changement de route
    /// ou de configuration du moteur : on arrête proprement,
    /// le texte déjà transcrit reste affiché, message clair.
    /// Jamais de moteur laissé en marche hors écran.
    private func installLifecycleObservers() {
        let center = NotificationCenter.default

        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[
                AVAudioSessionInterruptionTypeKey
            ] as? UInt,
                AVAudioSession.InterruptionType(rawValue: raw) == .began
            else { return }
            Task { @MainActor in
                self?.interrupt(
                    "La dictée a été interrompue. Le texte déjà entendu est conservé."
                )
            }
        })

        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[
                AVAudioSessionRouteChangeReasonKey
            ] as? UInt,
                AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
            else { return }
            Task { @MainActor in
                self?.interrupt(
                    "Le micro a changé pendant la dictée. Le texte déjà entendu est conservé."
                )
            }
        })

        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.interrupt(
                    "La configuration audio a changé. Le texte déjà entendu est conservé."
                )
            }
        })

        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.phase != .idle else { return }
                self.cancel()
            }
        })
    }

    private func interrupt(_ message: String) {
        guard phase == .recording || phase == .starting else { return }
        let hadText = !transcript.isEmpty
        cancel()
        if hadText || phase == .idle {
            setError(message)
        }
    }
}


/// Niveau de voix, calculé sur le thread du tap, publié au
/// plus toutes les ~60 ms et seulement si le changement se
/// voit : plus une tâche par tampon comme en v14.
final class LevelMeter: @unchecked Sendable {
    private let publish: @Sendable (Double) -> Void
    private var lastPublished: Double = -1
    private var lastTime: TimeInterval = 0

    init(publish: @escaping @Sendable (Double) -> Void) {
        self.publish = publish
    }

    func publish(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        var sum: Float = 0
        for i in 0..<count { sum += channel[i] * channel[i] }
        let rms = sqrt(sum / Float(count))
        let normalized = min(max((Double(rms) - 0.002) / 0.12, 0), 1)
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTime > 0.06,
              abs(normalized - lastPublished) > 0.02
        else { return }
        lastTime = now
        lastPublished = normalized
        publish(normalized)
    }
}

/// Sérialisation thread-safe des appels au moteur hérité : le
/// tap audio appelle `append` depuis son thread pendant que
/// l'arrêt appelle `end` depuis le thread principal.
final class LegacyAudioGate: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var ended = true

    func reset(request: SFSpeechAudioBufferRecognitionRequest) {
        lock.lock()
        self.request = request
        ended = false
        lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let active = ended ? nil : request
        lock.unlock()
        active?.append(buffer)
    }

    @discardableResult
    func end() -> SFSpeechAudioBufferRecognitionRequest? {
        lock.lock()
        ended = true
        let active = request
        request = nil
        lock.unlock()
        return active
    }
}
