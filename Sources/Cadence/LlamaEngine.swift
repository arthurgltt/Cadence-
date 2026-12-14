import Foundation
import llama

enum LlamaError: LocalizedError {
    case modelLoadFailed
    case contextFailed
    case promptTooLong
    case decodeFailed(Int32)
    case cancelled
    case busy

    var errorDescription: String? {
        switch self {
        case .modelLoadFailed:
            "Le modèle n'a pas pu être chargé. Vérifiez le téléchargement dans les réglages."
        case .contextFailed:
            "Le moteur d'inférence n'a pas pu démarrer."
        case .promptTooLong:
            "Ce texte est trop long pour être traité en une fois. Essayez en plusieurs captures."
        case .decodeFailed:
            "La génération a échoué. Réessayez."
        case .cancelled:
            "Génération annulée."
        case .busy:
            "Le moteur local termine déjà un tri."
        }
    }
}

/// Moteur d'inférence local : llama.cpp (Metal) + LFM3-1.7B GGUF (v3).
/// Toutes les opérations C sont sérialisées sur une file dédiée ;
/// l'annulation passe par un drapeau protégé, lu entre chaque token.
final class LlamaEngine: @unchecked Sendable {
    static let shared = LlamaEngine()

    private let queue = DispatchQueue(label: "com.cadence.llama", qos: .userInitiated)
    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var vocab: OpaquePointer?
    private var loadedPath: String?

    /// Cache de préfixe : le prompt système (stable) n'est décodé qu'une fois ;
    /// chaque génération ne décode que la partie variable. Positions [0, cachedPrefixCount)
    /// restent dans le KV cache entre les appels.
    private var cachedPrefix: String?
    private var cachedPrefixCount: Int32 = 0

    private let cancelLock = NSLock()
    private var cancelRequested = false
    /// Garde d'occupation (v10) : une génération abandonnée par
    /// l'échéance occupe encore la file C ; les suivantes échouent
    /// immédiatement au lieu de s'empiler derrière un moteur figé.
    private var generationInFlight = false

    private init() {}

    var isLoaded: Bool {
        queue.sync { model != nil && context != nil }
    }

    func cancel() {
        cancelLock.lock()
        cancelRequested = true
        cancelLock.unlock()
    }

    private var shouldCancel: Bool {
        cancelLock.lock()
        defer { cancelLock.unlock() }
        return cancelRequested
    }

    private func resetCancel() {
        cancelLock.lock()
        cancelRequested = false
        cancelLock.unlock()
    }

    /// Charge le modèle (idempotent). Appelé paresseusement à la première génération.
    func load(modelPath: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.loadLocked(modelPath: modelPath)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func loadLocked(modelPath: String) throws {
        if model != nil, context != nil, loadedPath == modelPath { return }
        // Bascule de modèle (v2 → v3) : libérer l'ancien avant le nouveau.
        if model != nil || context != nil {
            if let context { llama_free(context) }
            if let model { llama_model_free(model) }
            context = nil
            model = nil
            vocab = nil
            cachedPrefix = nil
            cachedPrefixCount = 0
            loadedPath = nil
        }

        llama_backend_init()

        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = -1 // toutes les couches sur le GPU (Metal)

        guard let loadedModel = llama_model_load_from_file(modelPath, modelParams) else {
            throw LlamaError.modelLoadFailed
        }

        var contextParams = llama_context_default_params()
        contextParams.n_ctx = 4096 // extraction courte : contexte adapté, KV plus léger
        contextParams.n_batch = 512
        contextParams.n_ubatch = 512
        contextParams.n_threads = 4
        contextParams.n_threads_batch = 4
        contextParams.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO
        contextParams.type_k = GGML_TYPE_Q8_0
        contextParams.type_v = GGML_TYPE_Q8_0
        contextParams.offload_kqv = true

        guard let loadedContext = llama_init_from_model(loadedModel, contextParams) else {
            llama_model_free(loadedModel)
            throw LlamaError.contextFailed
        }

        model = loadedModel
        context = loadedContext
        vocab = llama_model_get_vocab(loadedModel)
        loadedPath = modelPath
    }

    /// Libère le modèle (suppression depuis les réglages).
    func unload() {
        cancel()
        queue.async {
            if let context = self.context { llama_free(context) }
            if let model = self.model { llama_model_free(model) }
            self.context = nil
            self.model = nil
            self.vocab = nil
            self.cachedPrefix = nil
            self.cachedPrefixCount = 0
            self.loadedPath = nil
        }
    }

    /// Précharge le modèle et décode le préfixe système : la première
    /// capture de l'utilisateur ne paie ni le chargement ni le prefill.
    func warmup(modelPath: String, prefix: String) async {
        try? await load(modelPath: modelPath)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                if let context = self.context, let vocab = self.vocab {
                    _ = try? self.decodePrefixIfNeeded(prefix, context: context, vocab: vocab)
                }
                continuation.resume()
            }
        }
    }

    /// Acquisition synchrone de la garde d'occupation (les verrous
    /// sont interdits en contexte async, Swift 6).
    private func tryAcquireGeneration() -> Bool {
        cancelLock.withLock {
            if generationInFlight { return false }
            generationInFlight = true
            cancelRequested = false
            return true
        }
    }

    /// Génère une réponse. `prefix` (prompt système stable) est mis en cache
    /// dans le KV ; seul `suffix` (partie variable) est décodé à chaque appel.
    func generate(
        prefix: String,
        suffix: String,
        maxTokens: Int = 640,
        temperature: Float = 0.1,
        grammar: String? = nil,
        onToken: (@Sendable (String) -> Void)? = nil
    ) async throws -> String {
        guard tryAcquireGeneration() else { throw LlamaError.busy }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            queue.async {
                defer {
                    self.cancelLock.lock()
                    self.generationInFlight = false
                    self.cancelLock.unlock()
                }
                do {
                    let text = try self.generateLocked(
                        prefix: prefix,
                        suffix: suffix,
                        maxTokens: maxTokens,
                        temperature: temperature,
                        grammar: grammar,
                        onToken: onToken
                    )
                    continuation.resume(returning: text)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Décode le préfixe s'il n'est pas déjà en cache. Retourne sa longueur en tokens.
    @discardableResult
    private func decodePrefixIfNeeded(
        _ prefix: String,
        context: OpaquePointer,
        vocab: OpaquePointer
    ) throws -> Int32 {
        if cachedPrefix == prefix, cachedPrefixCount > 0,
           let memory = llama_get_memory(context),
           llama_memory_seq_pos_max(memory, 0) >= cachedPrefixCount - 1,
           llama_memory_seq_rm(memory, 0, cachedPrefixCount, -1) {
            // Préfixe en cache et troncature réussie : on ne décode que la suite.
            return cachedPrefixCount
        }
        // Sinon (premier appel, autre préfixe, ou mémoire non tronquable
        // partiellement) : reconstruction complète, toujours correcte.
        if let memory = llama_get_memory(context) {
            llama_memory_clear(memory, true)
        }
        let tokens = tokenize(prefix, vocab: vocab)
        var position: Int32 = 0
        var index = 0
        while index < tokens.count {
            if shouldCancel { throw LlamaError.cancelled }
            let chunk = Array(tokens[index..<min(index + 512, tokens.count)])
            try decode(tokens: chunk, startPosition: position, context: context, outputLast: false)
            position += Int32(chunk.count)
            index += chunk.count
        }
        cachedPrefix = prefix
        cachedPrefixCount = position
        return position
    }

    private func generateLocked(
        prefix: String,
        suffix: String,
        maxTokens: Int,
        temperature: Float,
        grammar: String?,
        onToken: (@Sendable (String) -> Void)?
    ) throws -> String {
        guard let context, let vocab else { throw LlamaError.contextFailed }

        let suffixTokens = tokenize(suffix, vocab: vocab)
        let contextSize = Int(llama_n_ctx(context))
        let prefixCount = try decodePrefixIfNeeded(prefix, context: context, vocab: vocab)
        guard Int(prefixCount) + suffixTokens.count + maxTokens <= contextSize else {
            throw LlamaError.promptTooLong
        }

        let sampler = makeSampler(vocab: vocab, temperature: temperature, grammar: grammar)
        defer { llama_sampler_free(sampler) }

        // Prefill de la seule partie variable.
        var position = prefixCount
        var index = 0
        while index < suffixTokens.count {
            if shouldCancel { throw LlamaError.cancelled }
            let chunk = Array(suffixTokens[index..<min(index + 512, suffixTokens.count)])
            let isLastChunk = index + chunk.count == suffixTokens.count
            try decode(tokens: chunk, startPosition: position, context: context, outputLast: isLastChunk)
            position += Int32(chunk.count)
            index += chunk.count
        }

        // Génération token par token, en streaming.
        var output = ""
        var generated = 0
        while generated < maxTokens {
            if shouldCancel { throw LlamaError.cancelled }
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }

            let piece = detokenize(token: token, vocab: vocab)
            if !piece.isEmpty {
                output += piece
                onToken?(piece)
            }
            generated += 1

            try decode(tokens: [token], startPosition: position, context: context, outputLast: true)
            position += 1
        }

        var cleaned = output
        if let start = cleaned.range(of: "<think>"),
           let end = cleaned.range(of: "</think>"),
           start.lowerBound <= end.lowerBound {
            cleaned.removeSubrange(start.lowerBound..<end.upperBound)
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decode(
        tokens: [llama_token],
        startPosition: Int32,
        context: OpaquePointer,
        outputLast: Bool
    ) throws {
        guard let batch = llama_batch_ext_init(context) else {
            throw LlamaError.decodeFailed(-1)
        }
        defer { llama_batch_ext_free(batch) }

        for (offset, token) in tokens.enumerated() {
            let idx = llama_batch_ext_add_token(batch, 0, token)
            var pos = startPosition + Int32(offset)
            _ = llama_batch_ext_set_pos(batch, idx, &pos)
            let wantsLogits = outputLast && offset == tokens.count - 1
            _ = llama_batch_ext_set_output_logits(batch, idx, wantsLogits)
        }

        let result = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
        if result != 0 {
            throw LlamaError.decodeFailed(result)
        }
    }

    private func makeSampler(vocab: OpaquePointer, temperature: Float, grammar: String?) -> UnsafeMutablePointer<llama_sampler> {
        let chain = llama_sampler_chain_init(llama_sampler_chain_default_params())!

        if let grammar,
           let grammarSampler = llama_sampler_init_grammar(vocab, grammar, "root") {
            llama_sampler_chain_add(chain, grammarSampler)
        }

        if grammar == nil {
            let nVocab = llama_vocab_n_tokens(vocab)
            llama_sampler_chain_add(chain, llama_sampler_init_penalties(nVocab, 64, 1.05, 0, 0))
        }
        llama_sampler_chain_add(chain, llama_sampler_init_top_k(50))
        llama_sampler_chain_add(chain, llama_sampler_init_top_p(0.9, 1))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(max(temperature, 0.01)))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(42))
        return chain
    }

    private func tokenize(_ text: String, vocab: OpaquePointer) -> [llama_token] {
        let byteCount = Int32(text.utf8.count)
        // Premier passage pour connaître la taille exacte.
        let needed = llama_tokenize(vocab, text, byteCount, nil, 0, false, true)
        let capacity = max(Int(-needed), 1)
        var tokens = [llama_token](repeating: 0, count: capacity)
        let count = llama_tokenize(vocab, text, byteCount, &tokens, Int32(capacity), false, true)
        if count < 0 { return [] }
        return Array(tokens.prefix(Int(count)))
    }

    private func detokenize(token: llama_token, vocab: OpaquePointer) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let count = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        if count < 0 {
            // Pièce plus grande que le tampon : réallouer à la taille demandée.
            var big = [CChar](repeating: 0, count: Int(-count))
            let written = llama_token_to_piece(vocab, token, &big, Int32(big.count), 0, false)
            guard written > 0 else { return "" }
            return String(bytes: big.prefix(Int(written)).map { UInt8(bitPattern: $0) }, encoding: .utf8) ?? ""
        }
        guard count > 0 else { return "" }
        return String(bytes: buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) }, encoding: .utf8) ?? ""
    }
}
