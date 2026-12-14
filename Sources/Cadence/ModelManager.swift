import Foundation
import Observation

/// Le modèle local de Cadence : un seul, téléchargé au premier
/// lancement, repli du moteur Apple (v8).
/// v3 : LFM3-1.7B Q6_K remplaçait Qwen3.5-2B. v8 : même modèle en
/// Q4_K_M — 23 % plus léger (1,10 Go contre 1,43 Go), décodage
/// mesuré ~25 % plus rapide à matériel égal, écart de qualité
/// négligeable pour une extraction contrainte par grammaire et
/// garde-fous (recherche déc. 2026, README). La vitesse d'abord :
/// l'utilisateur trouvait le tri trop lent.
enum ModelSpec {
    static let displayName = "LFM3-1.7B"
    static let quantization = "Q4_K_M"
    static let fileName = "LFM3-1.7B-Q4_K_M.gguf"
    /// Taille exacte du fichier publié (vérifiée sur Hugging Face,
    /// deux sources concordantes, déc. 2026).
    static let expectedBytes: Int64 = 1_099_627_808
    /// Révision épinglée du dépôt LiquidAI/LFM3-1.7B-GGUF
    /// (LFM Open License v1.0, gratuit sous 10 M$ de chiffre d'affaires).
    /// Révision complète de 40 caractères, vérifiée par HEAD le
    /// 2026-12-13 : 302 puis 200, X-Linked-Size 1099627808.
    /// (v8.1 : la v8 avait une révision tronquée à 38 caractères,
    /// 404 — d'où le « fichier incomplet » chez l'utilisateur.)
    static let downloadURL = URL(
        string: "https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/resolve/cd0c74c575b5c416f3011b5b4c298077f26ca8c2/LFM3-1.7B-Q4_K_M.gguf"
    )!

    /// Modèle v3-v7 (Q6_K), conservé jusqu'à la bascule complète vers
    /// le nouveau puis supprimé : jamais de double stockage durable.
    static let legacyFileName = "LFM3-1.7B-Q6_K.gguf"
    static let legacyExpectedBytes: Int64 = 1_427_638_304

    static var expectedSizeText: String {
        ByteCountFormatter.string(fromByteCount: expectedBytes, countStyle: .file)
    }
}

enum ModelState: Equatable {
    case missing
    /// Ancien moteur présent et fonctionnel, nouveau pas encore téléchargé.
    case updateAvailable
    case downloading(progress: Double, downloadedBytes: Int64)
    case paused(progress: Double, downloadedBytes: Int64)
    case ready(sizeBytes: Int64)
    case failed(message: String)
}

/// Téléchargement, reprise, annulation et suppression du modèle local.
@MainActor
@Observable
final class ModelManager: NSObject {
    private(set) var state: ModelState = .missing

    private var session: URLSession?
    private var task: URLSessionDownloadTask?

    var modelURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Cadence", isDirectory: true)
            .appendingPathComponent(ModelSpec.fileName)
    }

    private var resumeDataURL: URL {
        modelURL.appendingPathExtension("resume")
    }

    var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    /// Un moteur utilisable est-il présent (nouveau ou ancien en attendant
    /// la bascule) ? L'app reste pleinement fonctionnelle pendant la mise
    /// à jour, l'ancien modèle n'est supprimé qu'une fois le nouveau prêt.
    var hasUsableModel: Bool {
        isReady || legacyModelSize() != nil
    }

    var legacyModelURL: URL {
        modelURL.deletingLastPathComponent()
            .appendingPathComponent(ModelSpec.legacyFileName)
    }

    /// Fichier à charger pour l'inférence : le nouveau s'il est prêt,
    /// sinon l'ancien pendant la transition.
    var activeModelURL: URL {
        isReady ? modelURL : legacyModelURL
    }

    func legacyModelSize() -> Int64? {
        guard let attributes = try? FileManager.default
            .attributesOfItem(atPath: legacyModelURL.path),
              let size = attributes[.size] as? Int64,
              size == ModelSpec.legacyExpectedBytes
        else { return nil }
        return size
    }

    override init() {
        super.init()
        refreshState()
    }

    /// Relit l'état réel du disque (fichier présent et valide, reprise possible…).
    func refreshState() {
        if let size = validModelSize() {
            state = .ready(sizeBytes: size)
        } else if FileManager.default.fileExists(atPath: resumeDataURL.path) {
            // Une reprise existe : on ne connaît pas l'avancement exact avant de relancer,
            // on affiche l'état en pause sans pourcentage inventé.
            state = .paused(progress: 0, downloadedBytes: 0)
        } else if case .downloading = state {
            // Téléchargement en cours : ne pas écraser la progression.
        } else if legacyModelSize() != nil {
            state = .updateAvailable
        } else {
            state = .missing
        }
    }

    /// Taille du modèle s'il est présent, complet et lisible (en-tête GGUF).
    private func validModelSize() -> Int64? {
        let path = modelURL.path
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attributes[.size] as? Int64,
              size == ModelSpec.expectedBytes,
              let handle = FileHandle(forReadingAtPath: path)
        else { return nil }
        defer { try? handle.close() }
        let magic = handle.readData(ofLength: 4)
        guard magic == Data("GGUF".utf8) else { return nil }
        return size
    }

    func startDownload() {
        guard task == nil else { return }

        // Espace libre suffisant ?
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if let values = try? support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let available = values.volumeAvailableCapacityForImportantUsage,
           available < ModelSpec.expectedBytes + 200_000_000 {
            state = .failed(message: "Espace insuffisant sur l'iPhone : libérez au moins \(ModelSpec.expectedSizeText), puis réessayez.")
            return
        }

        let configuration = URLSessionConfiguration.default
        configuration.allowsCellularAccess = true
        configuration.waitsForConnectivity = true
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        self.session = session

        if let resumeData = try? Data(contentsOf: resumeDataURL), !resumeData.isEmpty {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            task = session.downloadTask(with: ModelSpec.downloadURL)
        }
        state = .downloading(progress: 0, downloadedBytes: 0)
        task?.resume()
    }

    /// Met en pause en conservant les données de reprise.
    func pauseDownload() {
        guard let task else { return }
        task.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor in
                guard let self else { return }
                if let data, !data.isEmpty {
                    try? FileManager.default.createDirectory(
                        at: self.modelURL.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try? data.write(to: self.resumeDataURL)
                }
                self.task = nil
                self.session?.invalidateAndCancel()
                self.session = nil
                if case .downloading(let progress, let bytes) = self.state {
                    self.state = .paused(progress: progress, downloadedBytes: bytes)
                }
            }
        })
    }

    /// Supprime le modèle et toute reprise. Les données de l'utilisateur sont conservées.
    func deleteModel() {
        task?.cancel()
        task = nil
        session?.invalidateAndCancel()
        session = nil
        LlamaEngine.shared.unload()
        try? FileManager.default.removeItem(at: modelURL)
        try? FileManager.default.removeItem(at: legacyModelURL)
        try? FileManager.default.removeItem(at: resumeDataURL)
        state = .missing
    }

    fileprivate func handleProgress(downloaded: Int64) {
        let progress = min(Double(downloaded) / Double(ModelSpec.expectedBytes), 1)
        state = .downloading(progress: progress, downloadedBytes: downloaded)
    }

    fileprivate func handleFinished(tempURL: URL) {
        task = nil
        session?.finishTasksAndInvalidate()
        session = nil

        do {
            let directory = modelURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: modelURL)
            try FileManager.default.moveItem(at: tempURL, to: modelURL)
            try? FileManager.default.removeItem(at: resumeDataURL)

            // Le modèle se retélécharge : inutile de le sauvegarder dans iCloud.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var url = modelURL
            try? url.setResourceValues(values)

            if let size = validModelSize() {
                // Bascule terminée : l'ancien moteur disparaît, pas de
                // double stockage durable.
                LlamaEngine.shared.unload()
                try? FileManager.default.removeItem(at: legacyModelURL)
                state = .ready(sizeBytes: size)
            } else {
                // Diagnostic honnête : taille fausse ≠ en-tête invalide.
                let received = (try? FileManager.default
                    .attributesOfItem(atPath: modelURL.path))?[.size] as? Int64
                try? FileManager.default.removeItem(at: modelURL)
                if received != ModelSpec.expectedBytes {
                    state = .failed(message: "Le fichier téléchargé est incomplet. Relancez le téléchargement, ou continuez sans le moteur local.")
                } else {
                    state = .failed(message: "Le fichier reçu n'est pas un modèle valide. Relancez le téléchargement, ou continuez sans le moteur local.")
                }
            }
        } catch {
            state = .failed(message: "Impossible d'enregistrer le modèle : \(error.localizedDescription)")
        }
    }

    /// Réponse HTTP non-2xx (ex. 404) : message clair plutôt qu'un
    /// « fichier incomplet » trompeur. Les données de reprise sont
    /// supprimées : elles pointent sur l'URL fautive et feraient
    /// échouer chaque nouvel essai.
    fileprivate func handleHTTPFailure(statusCode: Int) {
        task = nil
        session?.invalidateAndCancel()
        session = nil
        try? FileManager.default.removeItem(at: resumeDataURL)
        state = .failed(message: "Téléchargement impossible : le serveur du modèle a répondu \(statusCode). Réessayez plus tard depuis les Réglages — Cadence fonctionne en attendant.")
    }

    fileprivate func handleFailure(_ error: Error) {
        task = nil
        session?.invalidateAndCancel()
        session = nil
        // Annulation volontaire : l'état en pause est déjà géré par pauseDownload().
        if (error as NSError).code == NSURLErrorCancelled { return }
        // Échec réseau : conserver les données de reprise si le système en fournit.
        if let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data,
           !resumeData.isEmpty {
            try? FileManager.default.createDirectory(
                at: modelURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? resumeData.write(to: resumeDataURL)
        }
        state = .failed(message: "Téléchargement interrompu : \(error.localizedDescription)")
    }
}

extension ModelManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        Task { @MainActor in
            self.handleProgress(downloaded: totalBytesWritten)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Statut HTTP vérifié explicitement (v8.1) : un 404 livre un
        // petit corps d'erreur, pas le modèle — le traiter comme un
        // téléchargement « incomplet » masquait la vraie cause.
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: location)
            Task { @MainActor in
                self.handleHTTPFailure(statusCode: http.statusCode)
            }
            return
        }
        // Le fichier temporaire disparaît au retour de cette méthode : on le déplace d'abord
        // vers un emplacement stable, puis on finalise sur le MainActor.
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("cadence-model-\(UUID().uuidString).gguf")
        do {
            try FileManager.default.moveItem(at: location, to: staging)
            Task { @MainActor in
                self.handleFinished(tempURL: staging)
            }
        } catch {
            Task { @MainActor in
                self.handleFailure(error)
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        Task { @MainActor in
            self.handleFailure(error)
        }
    }
}
