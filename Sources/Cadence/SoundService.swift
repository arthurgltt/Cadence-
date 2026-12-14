import AVFoundation
import Foundation
import UIKit

/// Design sonore Cadence, 100 % généré dans le code : aucun
/// fichier, aucun asset, aucune musique copiée. De courts
/// grains de synthèse (sinusoïdes douces, enveloppes lentes)
/// pour capture, tri, atterrissage, coche, suppression et
/// navigation ; une ambiance générative très douce, optionnelle.
///
/// Respect du mode silencieux : catégorie `.ambient` avec
/// `.mixWithOthers` — les effets ne coupent jamais la musique
/// de l'utilisateur et restent muets si l'iPhone est en
/// silencieux. Volume bas, arrêt propre.
@MainActor
final class SoundService {
    static let shared = SoundService()

    enum Cue {
        case capture   // la note part dans l'orbe
        case orbit     // l'essaim s'organise
        case land      // les notes atterrissent
        case check     // coche terminée
        case dissolve  // suppression qui se consume
        case navigate  // changement d'onglet
        case postpone  // reporter
    }

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var ambiencePlayer: AVAudioPlayerNode?
    private var ambienceOn = false
    private let sampleRate = 44_100.0

    private init() {}

    // MARK: Effets

    func play(_ cue: Cue, enabled: Bool) {
        guard enabled else { return }
        let notes: [(frequency: Double, start: Double, length: Double, gain: Double)]
        switch cue {
        case .capture:
            notes = [(660, 0, 0.22, 0.10), (990, 0.05, 0.26, 0.07)]
        case .orbit:
            notes = [(523.25, 0, 0.5, 0.045), (783.99, 0.12, 0.5, 0.035)]
        case .land:
            notes = [(880, 0, 0.3, 0.08), (1318.5, 0.07, 0.36, 0.05)]
        case .check:
            notes = [(1046.5, 0, 0.24, 0.08), (1568, 0.06, 0.3, 0.045)]
        case .dissolve:
            notes = [(392, 0, 0.55, 0.06), (261.6, 0.14, 0.6, 0.05)]
        case .navigate:
            notes = [(740, 0, 0.14, 0.035)]
        case .postpone:
            notes = [(587.3, 0, 0.24, 0.05), (440, 0.09, 0.28, 0.04)]
        }
        guard let buffer = render(notes: notes) else { return }
        schedule(buffer, on: \.player)
    }

    // MARK: Ambiance générative (désactivée par défaut)

    func setAmbience(_ on: Bool) {
        guard on != ambienceOn else { return }
        ambienceOn = on
        if on {
            // Nappe lente originale : accord majeur doux, partiels
            // qui respirent, boucle de 16 s fondue aux extrémités.
            let chord: [(Double, Double)] = [
                (130.81, 0.030), (196.0, 0.022), (261.63, 0.026),
                (329.63, 0.018), (392.0, 0.014),
            ]
            guard let buffer = renderPad(chord: chord, seconds: 16) else {
                ambienceOn = false
                return
            }
            schedule(buffer, on: \.ambiencePlayer, loop: true)
        } else {
            ambiencePlayer?.stop()
        }
    }

    func stopAll() {
        player?.stop()
        ambiencePlayer?.stop()
        ambienceOn = false
        engine?.stop()
        try? AVAudioSession.sharedInstance().setActive(
            false, options: .notifyOthersOnDeactivation
        )
    }

    // MARK: Moteur

    private func ensureEngine() -> AVAudioEngine? {
        if let engine, engine.isRunning { return engine }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .ambient, mode: .default, options: [.mixWithOthers]
            )
            try session.setActive(true)
        } catch {
            return nil
        }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let ambience = AVAudioPlayerNode()
        let format = AVAudioFormat(
            standardFormatWithSampleRate: sampleRate, channels: 1
        )
        engine.attach(player)
        engine.attach(ambience)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.connect(ambience, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.9
        do {
            try engine.start()
        } catch {
            return nil
        }
        self.engine = engine
        self.player = player
        self.ambiencePlayer = ambience
        return engine
    }

    private func schedule(
        _ buffer: AVAudioPCMBuffer,
        on keyPath: ReferenceWritableKeyPath<SoundService, AVAudioPlayerNode?>,
        loop: Bool = false
    ) {
        guard ensureEngine() != nil, let node = self[keyPath: keyPath]
        else { return }
        node.scheduleBuffer(
            buffer, at: nil,
            options: loop ? [.loops] : [],
            completionHandler: nil
        )
        if !node.isPlaying { node.play() }
    }

    /// Rend des grains sinusoïdaux à enveloppe douce (attaque
    /// lente, extinction exponentielle) dans un tampon PCM.
    private func render(
        notes: [(frequency: Double, start: Double, length: Double, gain: Double)]
    ) -> AVAudioPCMBuffer? {
        let total = notes.map { $0.start + $0.length }.max() ?? 0
        let frames = AVAudioFrameCount(total * sampleRate)
        guard frames > 0,
              let format = AVAudioFormat(
                  standardFormatWithSampleRate: sampleRate, channels: 1
              ),
              let buffer = AVAudioPCMBuffer(
                  pcmFormat: format, frameCapacity: frames
              ),
              let channel = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = frames
        for note in notes {
            let startFrame = Int(note.start * sampleRate)
            let noteFrames = Int(note.length * sampleRate)
            for offset in 0..<noteFrames {
                let index = startFrame + offset
                guard index < Int(frames) else { break }
                let t = Double(offset) / sampleRate
                let progress = Double(offset) / Double(noteFrames)
                let attack = min(progress / 0.12, 1)
                let envelope = attack * exp(-3.2 * progress)
                let sample = sin(2 * Double.pi * note.frequency * t)
                    + 0.25 * sin(4 * Double.pi * note.frequency * t)
                channel[index] += Float(note.gain * envelope * sample)
            }
        }
        return buffer
    }

    /// Nappe d'ambiance : partiels lents, respiration par
    /// modulation d'amplitude très lente, fondu de boucle.
    private func renderPad(
        chord: [(Double, Double)], seconds: Double
    ) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(seconds * sampleRate)
        guard let format = AVAudioFormat(
                  standardFormatWithSampleRate: sampleRate, channels: 1
              ),
              let buffer = AVAudioPCMBuffer(
                  pcmFormat: format, frameCapacity: frames
              ),
              let channel = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = frames
        for index in 0..<Int(frames) {
            let t = Double(index) / sampleRate
            let fade = min(t / 2.5, 1) * min((seconds - t) / 2.5, 1)
            var sample = 0.0
            for (offset, partial) in chord.enumerated() {
                let breathe = 0.75 + 0.25 * sin(
                    2 * Double.pi * (0.05 + 0.013 * Double(offset)) * t
                        + Double(offset)
                )
                sample += partial.1 * breathe
                    * sin(2 * Double.pi * partial.0 * t)
            }
            channel[index] = Float(fade * sample)
        }
        return buffer
    }
}

/// Haptiques chorégraphiées : un vocabulaire unique, synchronisé
/// avec les animations et les sons. Le réglage utilisateur
/// commande tout ; rien ne vibre sans son accord.
@MainActor
enum Haptics {
    static func capture(enabled: Bool) { impact(.medium, enabled) }
    static func orbit(enabled: Bool) { impact(.soft, enabled) }
    static func land(enabled: Bool) { impact(.light, enabled) }
    static func check(enabled: Bool) { impact(.light, enabled) }
    static func dissolve(enabled: Bool) { impact(.rigid, enabled) }
    static func navigate(enabled: Bool) {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
    static func success(enabled: Bool) {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private static func impact(
        _ style: UIImpactFeedbackGenerator.FeedbackStyle, _ enabled: Bool
    ) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
