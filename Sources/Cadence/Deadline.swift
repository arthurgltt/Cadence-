import Foundation

/// Échéance dure (v10) — le correctif central du blocage v9.
///
/// Le timeout v9 utilisait `withThrowingTaskGroup` : quand le délai
/// gagnait, `group.cancelAll()` était appelé, mais la sortie du
/// groupe attendait quand même la fin de toutes les tâches enfants.
/// Si la génération Apple Foundation Models ignorait ou tardait à
/// honorer l'annulation, le « timeout » ne rendait jamais la main :
/// ni repli local, ni dépôt, « Cadence trie » éternel (constat
/// de l'utilisateur, captures 22 h 55 → 22 h 57).
///
/// Ici, la course se résout exactement une fois, par le premier
/// arrivé — résultat, erreur ou échéance — et le perdant n'est
/// **jamais attendu**. Il est annulé, puis abandonné en arrière-plan
/// jusqu'à sa fin naturelle ; les garde-fous d'occupation des
/// moteurs empêchent les captures suivantes de s'y empiler.
enum Deadline {

    struct Exceeded: Error, Sendable {}

    /// Exécute `operation` avec une échéance dure en secondes.
    /// `onTimeout` est appelé à l'échéance (ex. drapeau d'annulation
    /// du moteur local) avant de lever `Exceeded`.
    static func run<T: Sendable>(
        seconds: Double,
        onTimeout: @escaping @Sendable () -> Void = {},
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let box = ResumeOnce<T>()
        return try await withCheckedThrowingContinuation { continuation in
            box.install(continuation)
            let work = Task.detached(priority: .userInitiated) {
                do {
                    box.resume(returning: try await operation())
                } catch {
                    box.resume(throwing: error)
                }
            }
            Task.detached(priority: .userInitiated) {
                do {
                    try await Task.sleep(for: .seconds(seconds))
                } catch {
                    return // course déjà tranchée, rien à faire
                }
                work.cancel()
                onTimeout()
                box.resume(throwing: Exceeded())
            }
            _ = work
        }
    }

    /// Continuation résolue exactement une fois, depuis n'importe
    /// quel fil. Les résolutions suivantes sont ignorées — c'est ce
    /// qui permet d'abandonner un moteur figé sans jamais l'attendre.
    private final class ResumeOnce<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Error>?
        private var resolved = false

        func install(_ continuation: CheckedContinuation<T, Error>) {
            lock.lock()
            self.continuation = continuation
            lock.unlock()
        }

        func resume(returning value: T) {
            take()?.resume(returning: value)
        }

        func resume(throwing error: Error) {
            take()?.resume(throwing: error)
        }

        private func take() -> CheckedContinuation<T, Error>? {
            lock.lock()
            defer { lock.unlock() }
            guard !resolved else { return nil }
            resolved = true
            let continuation = self.continuation
            self.continuation = nil
            return continuation
        }
    }
}
