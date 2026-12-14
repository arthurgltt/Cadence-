import Foundation

/// Prompts et interprétation des réponses du modèle local.
/// Extraction contrainte par grammaire GBNF : JSON valide par construction.
/// Le prompt système est statique et court : il est décodé une seule fois
/// puis réutilisé depuis le cache KV (voir LlamaEngine).
enum AIService {

    // MARK: - Extraction structurée

    private struct ExtractedPayload: Decodable {
        struct ExtractedItem: Decodable {
            var kind: String
            var title: String
            var detail: String
            var date: String?
            var priority: String
            /// Passage source exact proposé par le modèle (v23),
            /// revérifié contre la capture par le validateur.
            var sourceExcerpt: String

            enum CodingKeys: String, CodingKey {
                case k, kind, t, title, d, detail, date, p, priority
                case s, sourceExcerpt, excerpt, source
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                kind = try container.decodeIfPresent(String.self, forKey: .k)
                    ?? container.decodeIfPresent(String.self, forKey: .kind)
                    ?? "t"
                title = try container.decodeIfPresent(String.self, forKey: .t)
                    ?? container.decodeIfPresent(String.self, forKey: .title)
                    ?? ""
                detail = try container.decodeIfPresent(String.self, forKey: .d)
                    ?? container.decodeIfPresent(String.self, forKey: .detail)
                    ?? ""
                date = try container.decodeIfPresent(String.self, forKey: .date)
                priority = try container.decodeIfPresent(String.self, forKey: .p)
                    ?? container.decodeIfPresent(String.self, forKey: .priority)
                    ?? "n"
                sourceExcerpt = try container.decodeIfPresent(String.self, forKey: .s)
                    ?? container.decodeIfPresent(String.self, forKey: .sourceExcerpt)
                    ?? container.decodeIfPresent(String.self, forKey: .excerpt)
                    ?? container.decodeIfPresent(String.self, forKey: .source)
                    ?? ""
            }
        }
        var items: [ExtractedItem]

        enum CodingKeys: String, CodingKey { case i, items }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            items = try container.decodeIfPresent(
                [ExtractedItem].self, forKey: .i
            ) ?? container.decodeIfPresent(
                [ExtractedItem].self, forKey: .items
            ) ?? []
        }
    }

    /// Grammaire compacte (v11, passage source en v23) : clés
    /// d'une lettre. La priorité a disparu du schéma : le modèle
    /// n'a pas à la deviner, une urgence explicite est restaurée
    /// par le validateur depuis le fragment source. Le détail
    /// reste, car il porte le message à envoyer, le résumé des
    /// notes et la liste des courses. `s` est le passage source
    /// exact, revérifié mot pour mot par le validateur.
    static let extractionGrammar = #"""
    root ::= "{" ws "\"i\"" ws ":" ws "[" ws (item (ws "," ws item)*)? ws "]" ws "}"
    item ::= "{" ws "\"k\"" ws ":" ws kind ws "," ws "\"t\"" ws ":" ws string ws "," ws "\"d\"" ws ":" ws string ws "," ws "\"date\"" ws ":" ws (string | "null") ws "," ws "\"s\"" ws ":" ws string ws "}"
    kind ::= "\"t\"" | "\"e\"" | "\"n\"" | "\"i\"" | "\"l\""
    string ::= "\"" ( [^"\\\x00-\x1F] | "\\" (["\\/bfnrt] | "u" [0-9a-fA-F]{4}) )* "\""
    ws ::= [ \t\n]*
    """#

    /// Prompt système unique (v11), partagé par les deux moteurs
    /// (Apple Foundation Models en priorité, sinon LFM3 Q4_K_M) :
    /// court, une tâche limpide, des exemples exactement au format
    /// réel envoyé (table « Dates » puis « Texte »). En v10, le
    /// modèle devait aligner des indices de fragments numérotés par
    /// l'analyse locale — 4 clauses pour 5 sujets — avec des
    /// exemples qui montraient un fragment par sujet : incohérent.
    /// Ici, il copie la date ISO de l'expression qui gouverne.
    static let systemRules = """
    Tu transformes une note en vrac en cartes, en français. Réponds seulement avec la structure demandée.
    - Une carte par action ou sujet distinct, dans l'ordre du texte. Ne regroupe jamais des sujets coordonnés (« histoire et allemand » = 2 cartes), sauf une seule action (« envoyer le contrat et la pièce d'identité », « déjeuner avec Paul et Marie », « acheter du lait et du pain » = 1 carte).
    - N'invente rien : ni sujet, ni personne, ni date, ni heure absents du texte. Un contexte (« Évaluation en fin de semaine : ») n'est pas une carte : il s'applique à chaque sujet suivant.
    - Une date annoncée gouverne les sujets qui la suivent jusqu'à la prochaine date ; une date après des sujets vaut pour eux. « jeudi j'ai allemand et histoire, mercredi j'ai anglais » : allemand et histoire jeudi, anglais mercredi.
    - Un mot gouvernant (« Évaluation de… », « deux évaluations en… », « faire… », « réviser… ») s'applique à chaque sujet suivant, même elliptique.
    - "k" : "t" action à faire (y compris un message à envoyer), "e" événement daté, "n" information à retenir, "i" idée, "l" liste d'éléments cochables (courses, affaires à prendre). Pas tout en "t" : un énoncé sans action est "n", une piste ouverte est "i", une énumération d'articles est "l".
    - "t" : titre court reformulé à l'infinitif, sans date, sans « j'ai », sans « je dois », sans « il faut », sans fragment brut. « je dois réviser de l'allemand et de l'histoire » = « Réviser l'allemand » + « Réviser l'histoire ». « des courses à faire » = « Faire les courses ».
    - "d" : "" sauf si utile : pour un message à envoyer le texte complet prêt, pour "n"/"i" le contenu fidèle, pour "l" les éléments un par ligne.
    - "date" : copie la date ISO de la table Dates pour l'expression qui gouverne la carte ; aucune expression, null. Ne calcule jamais une date.
    - "s" : le passage exact du Texte qui justifie la carte, copié mot pour mot, le plus court possible ; jamais reformulé, jamais tout le Texte s'il y a plusieurs cartes. Introuvable : "".
    - Notes existantes : si le Texte concerne une note déjà là (même sujet, date ou détail qui change), reprends son titre EXACT et son type pour la mettre à jour au lieu d'en créer une deuxième. Ne renvoie jamais une note existante que le Texte ne mentionne pas.
    """

    /// Exemples au format réel exact : structures de l'utilisateur —
    /// contexte + « j'ai » (cas v10), quantifié date-après,
    /// date-d'abord, courses + brouillon + rendez-vous.
    static let systemExamples = """
    Exemples :
    Dates : vendredi = 2026-12-18 ; jeudi = 2026-12-17 ; mercredi = 2026-12-16
    Notes existantes : aucune
    Texte : « Évaluation en fin de semaine : vendredi j'ai sciences de l'ingénieur et mathématiques, jeudi j'ai allemand et histoire et mercredi j'ai anglais »
    Réponse : {"i":[{"k":"t","t":"Évaluation de sciences de l'ingénieur","d":"","date":"2026-12-18","s":"vendredi j'ai sciences de l'ingénieur"},{"k":"t","t":"Évaluation de mathématiques","d":"","date":"2026-12-18","s":"mathématiques"},{"k":"t","t":"Évaluation d'allemand","d":"","date":"2026-12-17","s":"jeudi j'ai allemand"},{"k":"t","t":"Évaluation d'histoire","d":"","date":"2026-12-17","s":"histoire"},{"k":"t","t":"Évaluation d'anglais","d":"","date":"2026-12-16","s":"mercredi j'ai anglais"}]}
    Dates : jeudi = 2026-12-17 ; mercredi = 2026-12-16
    Notes existantes : aucune
    Texte : « deux évaluations en maths et en histoire pour jeudi, anglais pour mercredi »
    Réponse : {"i":[{"k":"t","t":"Évaluation de maths","d":"","date":"2026-12-17","s":"deux évaluations en maths"},{"k":"t","t":"Évaluation d'histoire","d":"","date":"2026-12-17","s":"en histoire pour jeudi"},{"k":"t","t":"Évaluation d'anglais","d":"","date":"2026-12-16","s":"anglais pour mercredi"}]}
    Dates : vendredi = 2026-12-18 ; jeudi = 2026-12-17
    Notes existantes : aucune
    Texte : « pour vendredi, faire les sciences de l'ingénieur et les mathématiques, et pour jeudi l'allemand »
    Réponse : {"i":[{"k":"t","t":"Faire les sciences de l'ingénieur","d":"","date":"2026-12-18","s":"pour vendredi, faire les sciences de l'ingénieur"},{"k":"t","t":"Faire les mathématiques","d":"","date":"2026-12-18","s":"les mathématiques"},{"k":"t","t":"Faire l'allemand","d":"","date":"2026-12-17","s":"pour jeudi l'allemand"}]}
    Dates : mardi = 2026-12-15 ; jeudi = 2026-12-17
    Notes existantes : aucune
    Texte : « j'ai des courses à faire pour mardi et pour jeudi je dois réviser de l'allemand et de l'histoire »
    Réponse : {"i":[{"k":"t","t":"Faire les courses","d":"","date":"2026-12-15","s":"j'ai des courses à faire pour mardi"},{"k":"t","t":"Réviser l'allemand","d":"","date":"2026-12-17","s":"pour jeudi je dois réviser de l'allemand"},{"k":"t","t":"Réviser l'histoire","d":"","date":"2026-12-17","s":"de l'histoire"}]}
    Dates : demain = 2026-12-14 ; mardi 12h30 = 2026-12-15T12:30
    Notes existantes : aucune
    Texte : « faire les courses demain : lait, pain et œufs, répondre à Sophie que c'est validé, déjeuner avec Paul mardi 12h30, idée : un carnet de vol partagé, noter que le code du portail est 4821 »
    Réponse : {"i":[{"k":"l","t":"Courses","d":"Lait\nPain\nŒufs","date":"2026-12-14","s":"faire les courses demain : lait, pain et œufs"},{"k":"t","t":"Répondre à Sophie","d":"Bonjour Sophie, c'est validé de mon côté. Merci !","date":null,"s":"répondre à Sophie que c'est validé"},{"k":"e","t":"Déjeuner avec Paul","d":"","date":"2026-12-15T12:30","s":"déjeuner avec Paul mardi 12h30"},{"k":"i","t":"Carnet de vol partagé","d":"","date":null,"s":"idée : un carnet de vol partagé"},{"k":"n","t":"Code du portail","d":"4821","date":null,"s":"noter que le code du portail est 4821"}]}
    Dates : vendredi = 2026-12-18
    Notes existantes :
    - [t] Évaluation d'histoire — 2026-12-15
    Texte : « finalement l'évaluation d'histoire est vendredi »
    Réponse : {"i":[{"k":"t","t":"Évaluation d'histoire","d":"","date":"2026-12-18","s":"l'évaluation d'histoire est vendredi"}]}
    """

    /// Préfixe stable du moteur local (mis en cache KV, décodé une
    /// seule fois). Aucune donnée variable ici.
    static var extractionPrefix: String {
        "<|im_start|>system\n" + systemRules + "\n" + systemExamples
            + "<|im_end|>\n<|im_start|>user\n\n"
    }

    /// Moteur ayant effectivement produit les cartes déposées,
    /// pour le diagnostic visible en Réglages (v10).
    enum SortEngine: String, Sendable {
        case apple = "Apple Intelligence"
        case local = "Modèle local"
        case deterministic = "Analyse locale"
    }

    struct ExtractionOutcome: Sendable {
        var items: [ActionItem]
        var engine: SortEngine
        /// true si l'échéance a forcé le repli déterministe.
        var usedFallback: Bool
        /// Raison du repli en français simple (v11), pour le
        /// diagnostic « Dernier tri ». Vide si un modèle a réussi.
        var fallbackReason: String = ""
    }

    /// Plafond dur de bout en bout (v11) : juste en 4 secondes vaut
    /// mieux que faux en 1 seconde. Le budget Apple passe à 4,5 s
    /// (3,2 s était trop court pour le prompt v10 sur iPhone 16e :
    /// le repli déterministe déposait à la place du modèle), le
    /// plafond global à 7,5 s pour laisser le modèle local prendre
    /// le relais dans le temps restant. Échéance dure conservée :
    /// quoi qu'il arrive, les cartes sont déposées dans ce délai.
    static let sortDeadlineSeconds: Double = 7.5
    /// Budget du moteur Apple dans le plafond global.
    private static let appleBudgetSeconds: Double = 4.5

    /// Transforme un texte déchargé en vrac en cartes structurées.
    /// Ne lève jamais, ne bloque jamais :
    /// 1. Apple Foundation Models, budget 4,5 s borné par
    ///    Deadline.run — une génération figée est abandonnée,
    ///    jamais attendue ;
    /// 2. si Apple échoue (vite ou lentement) et qu'il reste au
    ///    moins 1,2 s dans le plafond global, le modèle local LFM3
    ///    prend le relais dans le temps restant (v11 : en v10, un
    ///    Apple lent déposait le repli sans essayer le local) ;
    /// 3. sinon, repli déterministe complet, avec la raison en
    ///    français simple pour le diagnostic « Dernier tri ».
    static func extractActions(
        from captureText: String,
        captureID: UUID,
        modelPath: String,
        status: ItemStatus,
        existingItems: [ActionItem] = [],
        now: Date = Date()
    ) async -> ExtractionOutcome {
        let started = ContinuousClock.now
        let table = LocalParser.dateTable(from: captureText, now: now)
        let dateLine = table.isEmpty ? "aucune" : table
        // Notes actives bornées (v23) : le modèle reprend le
        // titre exact d'une note concernée pour la mettre à
        // jour ; le dépôt déterministe tranche ensuite.
        let existingContext = ExtractionValidator.existingNotesContext(
            existingItems, captureText: captureText, now: now
        )
        let existingLine = existingContext == "aucune"
            ? "Notes existantes : aucune"
            : "Notes existantes :\n" + existingContext
        var reasons: [String] = []

        func fallback() -> ExtractionOutcome {
            ExtractionOutcome(
                items: ExtractionValidator.deterministicItems(
                    captureText: captureText,
                    captureID: captureID,
                    status: status,
                    now: now
                ),
                engine: .deterministic,
                usedFallback: true,
                fallbackReason: reasons.isEmpty
                    ? "aucun moteur disponible"
                    : reasons.joined(separator: " ; ")
            )
        }
        func elapsed() -> Double {
            let duration = ContinuousClock.now - started
            return Double(duration.components.seconds)
                + Double(duration.components.attoseconds) / 1e18
        }
        func validated(_ items: [ActionItem]) -> [ActionItem] {
            ExtractionValidator.validate(
                modelItems: items,
                captureText: captureText,
                captureID: captureID,
                status: status,
                now: now
            )
        }

        // 1. Moteur Apple, échéance dure.
        if AppleModelService.isAvailable {
            do {
                let result = try await Deadline.run(
                    seconds: appleBudgetSeconds
                ) {
                    await AppleModelService.extract(
                        text: captureText,
                        dateTable: dateLine,
                        existingContext: existingLine,
                        captureID: captureID,
                        status: status
                    )
                }
                switch result {
                case .success(let appleItems):
                    let cards = validated(appleItems)
                    if !cards.isEmpty {
                        return ExtractionOutcome(
                            items: cards, engine: .apple, usedFallback: false
                        )
                    }
                    reasons.append("sortie du modèle rejetée")
                case .unavailable:
                    reasons.append(AppleModelService.status.fallbackReason)
                case .busy:
                    reasons.append("moteur Apple occupé")
                case .failed:
                    reasons.append("moteur Apple en échec")
                }
            } catch is Deadline.Exceeded {
                reasons.append("moteur Apple trop lent")
            } catch {
                reasons.append("moteur Apple en échec")
            }
        } else {
            reasons.append(AppleModelService.status.fallbackReason)
        }

        // 2. Modèle local, s'il est là et s'il reste du temps.
        let remaining = sortDeadlineSeconds - elapsed()
        if !FileManager.default.fileExists(atPath: modelPath) {
            reasons.append("modèle local absent")
        } else if remaining < 1.2 {
            reasons.append("délai maximal atteint")
        } else {
            do {
                let localItems = try await Deadline.run(
                    seconds: remaining,
                    onTimeout: { LlamaEngine.shared.cancel() }
                ) {
                    try await LlamaEngine.shared.load(modelPath: modelPath)
                    let suffix = "Dates : \(dateLine)\n"
                        + existingLine + "\n"
                        + "Texte : « " + captureText
                        + " »<|im_end|>\n<|im_start|>assistant\n<think></think>"
                    let clauseCount = LocalParser.clauses(
                        from: captureText, now: now
                    ).count
                    // Passage source compris (v23) : chaque carte
                    // recopie son fragment, le budget suit.
                    let tokenBudget = min(768, max(192, 64 + clauseCount * 72))
                    let raw = try await LlamaEngine.shared.generate(
                        prefix: extractionPrefix,
                        suffix: suffix,
                        maxTokens: tokenBudget,
                        temperature: 0,
                        grammar: extractionGrammar
                    )
                    return parseExtraction(
                        raw, captureID: captureID, status: status
                    )
                }
                let cards = validated(localItems)
                if !cards.isEmpty {
                    return ExtractionOutcome(
                        items: cards, engine: .local, usedFallback: false
                    )
                }
                reasons.append("sortie du modèle rejetée")
            } catch is Deadline.Exceeded {
                reasons.append("modèle local trop lent")
            } catch {
                reasons.append("modèle local en échec")
            }
        }

        // 3. Repli garanti, raison honnête.
        return fallback()
    }

    static func parseExtraction(
        _ raw: String,
        captureID: UUID,
        status: ItemStatus
    ) -> [ActionItem] {
        guard let data = jsonData(from: raw),
              let payload = try? JSONDecoder().decode(ExtractedPayload.self, from: data)
        else { return [] }

        return payload.items.compactMap { extracted in
            let title = extracted.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            guard !FragmentCleaner.isParasiteTitle(title) else { return nil }
            let kind: ItemKind = switch extracted.kind {
            case "e", "event": .event
            case "b", "draft": .note
            case "i", "idea": .idea
            case "l", "list": .list
            case "n", "note": .note
            default: .task
            }
            let date = extracted.date.flatMap(parseModelDate)
            var detail = extracted.detail.trimmingCharacters(in: .whitespacesAndNewlines)
            // Anti-redondance : un détail qui répète le titre ou la date disparaît.
            if kind == .task || kind == .event {
                detail = cleanedDetail(detail, title: title, date: date)
            }
            // Passage proposé borné dès le parse ; le validateur
            // le revérifie mot pour mot contre la capture et
            // rejette tout ce qui n'y figure pas (v23).
            let excerpt = extracted.sourceExcerpt
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return ActionItem(
                kind: kind,
                title: title,
                detail: detail,
                date: date,
                priority: Priority(label: extracted.priority),
                status: status,
                captureID: captureID,
                isProvisional: false,
                sourceExcerpt: excerpt.count <= 1000 ? excerpt : ""
            )
        }
    }

    /// Retire les détails redondants ou bruts (constats v1 et v3) :
    /// logique déterministe partagée, testée dans le banc d'extraction.
    static func cleanedDetail(_ detail: String, title: String, date: Date?) -> String {
        FragmentCleaner.cleanedDetail(detail, title: title)
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr_FR"))
    }

    private static func jsonData(from raw: String) -> Data? {
        guard let start = raw.firstIndex(of: "{"),
              let end = raw.lastIndex(of: "}"),
              start <= end
        else { return nil }
        return String(raw[start...end]).data(using: .utf8)
    }

    private static func parseModelDate(_ value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != "null" else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }

    // MARK: - Dates en français

    static func dateContext(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "EEEE d MMMM yyyy, HH:mm"
        return formatter.string(from: date)
    }

    /// Date courte sur une ligne : « ven. 18 déc. · 09:00 », ou sans heure
    /// (« ven. 18 déc. ») quand l'utilisateur n'en a pas donné — jamais
    /// d'heure inventée à l'écran.
    static func shortDate(_ date: Date, hasTime: Bool = true) -> String {
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(date) {
            day = "Aujourd'hui"
        } else if calendar.isDateInTomorrow(date) {
            day = "Demain"
        } else if calendar.isDateInYesterday(date) {
            day = "Hier"
        } else {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "fr_FR")
            formatter.dateFormat = "EEE d MMM"
            day = formatter.string(from: date)
        }
        guard hasTime else { return day }
        let time = date.formatted(date: .omitted, time: .shortened)
        return "\(day) · \(time)"
    }

    /// Jour long pour le brief : « vendredi 18 décembre ».
    static func longDay(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "aujourd'hui" }
        if calendar.isDateInTomorrow(date) { return "demain" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter.string(from: date)
    }
}

extension Priority {
    init(label: String) {
        switch label {
        case "low", "l": self = .low
        case "high", "h": self = .high
        default: self = .normal
        }
    }
}
