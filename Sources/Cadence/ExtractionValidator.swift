import Foundation

/// Garde-fous anti-erreurs entre le modèle et l'utilisateur (v3).
///
/// Constat v2 sur l'iPhone de l'utilisateur : capture « devoirs en fin de semaine,
/// SI pour vendredi, maths pour jeudi, hist… » → maths datées mercredi au
/// lieu de jeudi, allemand et anglais inventés, heures fabriquées.
/// Un petit modèle, même meilleur, se trompera encore. Donc :
///
/// 1. **Dates déterministes souveraines** : la date résolue par le code
///    depuis le fragment correspondant remplace celle du modèle.
/// 2. **Traçabilité** : chaque carte doit partager du vocabulaire réel
///    avec la capture ; une matière, une personne ou une action absente
///    du texte est écartée.
/// 3. **Aucune heure inventée** : sans horaire explicite dans le fragment,
///    `hasTime` vaut false et l'heure ne s'affiche pas.
/// 4. **Couverture** : un fragment daté que le modèle a oublié est réinjecté
///    depuis l'analyse locale — rien de ce que l'utilisateur a écrit ne
///    disparaît.
/// 5. **Déduplication** des cartes quasi identiques.
enum ExtractionValidator {

    static func validate(
        modelItems: [ActionItem],
        captureText: String,
        captureID: UUID,
        status: ItemStatus,
        now: Date = Date()
    ) -> [ActionItem] {
        let clauses = LocalParser.clauses(from: captureText, now: now)
        let captureTokens = contentTokens(captureText)
        // Gouvernant en tête ou mentionné dans un contexte
        // (« en fin de semaine j'ai des évaluations : … », v11).
        let governing = FragmentCleaner.governingPrefix(in: captureText)
            ?? FragmentCleaner.governingNounMentioned(in: captureText)

        // 6. Séparation des sujets coordonnés (v5) : même si le modèle
        // regroupe par date (« Pour jeudi histoire et allemand »), le
        // code sépare en une carte par sujet, titres reformulés.
        var expanded: [ActionItem] = []
        for item in modelItems {
            if item.kind == .task || item.kind == .event,
               let split = FragmentCleaner.coordinatedSubjects(item.title) {
                let prefix = split.governing ?? governing
                for subject in split.subjects {
                    var copy = item
                    copy.id = UUID()
                    copy.title = FragmentCleaner.title(
                        prefix: prefix, subject: subject
                    )
                    copy.detail = ""
                    expanded.append(copy)
                }
            } else {
                expanded.append(item)
            }
        }

        var accepted: [ActionItem] = []
        var coveredClauseIndexes: Set<Int> = []

        for var item in expanded {
            // v8 : garde-fou dur anti-parasite, avant toute
            // reformulation — « Pour » seul (constat de l'utilisateur sur
            // iPhone) ne devient jamais une carte, quelle que soit
            // la sortie du modèle.
            guard !FragmentCleaner.isParasiteTitle(item.title) else { continue }
            // Titre-fragment brut avec date gouvernante embarquée
            // (« Mathématiques et pour jeudi faire allemand et
            // histoire », résultat v8 de l'utilisateur) : ce n'est pas une
            // carte reformulée, c'est le texte recopié. On l'écarte ;
            // la couverture réinjecte chaque sujet daté proprement.
            let rawTitle = item.title.lowercased()
            let weekdays = ["lundi", "mardi", "mercredi", "jeudi",
                            "vendredi", "samedi", "dimanche"]
            if rawTitle.contains(" et pour "),
               weekdays.contains(where: { rawTitle.contains("pour \($0)") }) {
                continue
            }
            // Titre-fragment regroupé avec « j'ai » et une date ou un
            // contexte (« Évaluation en fin de semaine : vendredi
            // j'ai SI et mathématiques », v11) : recopie brute, pas
            // une carte. Écartée ; la couverture réinjecte chaque
            // sujet proprement. Un titre simple « Évaluation de j'ai
            // anglais » est en revanche nettoyé, pas rejeté.
            if (rawTitle.contains("j'ai") || rawTitle.contains("j’ai")),
               rawTitle.contains(" et "),
               weekdays.contains(where: { rawTitle.contains($0) })
                || rawTitle.contains(" : ") {
                continue
            }
            // Titres toujours reformulés : jamais « Pour mercredi
            // anglais », contexte gouvernant appliqué aux sujets nus.
            item.title = FragmentCleaner.reformulatedTitle(
                item.title, governing: governing
            )
            guard !FragmentCleaner.isParasiteTitle(item.title) else { continue }
            // 2. Traçabilité : le titre doit parler de la capture.
            guard isTraceable(item, captureTokens: captureTokens) else { continue }

            // Fragment source le plus proche (recouvrement de vocabulaire).
            let match = bestClause(for: item, in: clauses)
            if let match {
                coveredClauseIndexes.insert(match.index)
                // Le schéma modèle ne porte plus la priorité (v11,
                // sortie allégée) : une urgence explicite dans le
                // fragment source la restaure.
                if match.clause.priority == .high {
                    item.priority = .high
                }
            }

            // 1 + 3. Date et heure : le code décide, le modèle propose.
            applyAuthoritativeDate(
                to: &item,
                clause: match?.clause,
                captureText: captureText,
                now: now
            )

            // Détail inventé (tâche/rendez-vous) : sans vocabulaire commun
            // avec la capture, il disparaît plutôt que d'induire en erreur.
            if item.kind == .task || item.kind == .event, !item.detail.isEmpty {
                let detailTokens = contentTokens(item.detail)
                if !detailTokens.isEmpty,
                   Double(detailTokens.intersection(captureTokens).count)
                       / Double(detailTokens.count) < 0.3 {
                    item.detail = ""
                }
            }

            item.captureID = captureID
            item.status = status
            item.isProvisional = false
            accepted.append(item)
        }

        // 5. Déduplication (titres quasi identiques).
        accepted = deduplicated(accepted)

        // 4. Couverture : réinjecter les fragments datés oubliés.
        for (index, clause) in clauses.enumerated()
        where !coveredClauseIndexes.contains(index) && clause.date != nil {
            let provisional = ActionItem(
                kind: clause.kind,
                title: clause.title.isEmpty
                    ? LocalParser.cleanTitle(clause.text, kind: clause.kind)
                    : clause.title,
                detail: clause.detail,
                date: clause.kind == .draft ? nil : clause.date,
                hasTime: clause.hasTime,
                priority: clause.priority,
                status: status,
                captureID: captureID,
                isProvisional: false
            )
            // Jamais de réinjection parasite (v8).
            guard !FragmentCleaner.isParasiteTitle(provisional.title) else { continue }
            // Ne pas réinjecter si une carte acceptée couvre déjà ce
            // fragment — y compris sous une forme voisine du même mot
            // (« maths » du texte, « mathématiques » du modèle, v8 :
            // sinon doublon « Évaluation de maths » + « …mathématiques »).
            // Texte + détail du fragment, pas son titre : le titre
            // porte le gouvernant partagé (« Évaluation de… ») qui
            // ferait croire maths couverte par la carte SI du même
            // jour (régression v11 attrapée par le banc, cas v9/v10).
            let clauseTokens = contentTokens(
                clause.text + " " + clause.detail
            )
            let alreadyCovered = accepted.contains { acceptedItem in
                // Titre ou détail : une carte courses dont le détail
                // liste les articles couvre le fragment liste (v11),
                // on ne réinjecte pas « pain » et « œufs » en cartes.
                let acceptedTokens = contentTokens(
                    acceptedItem.title + " " + acceptedItem.detail
                )
                if overlap(acceptedTokens, clauseTokens) >= 0.5 {
                    return true
                }
                let sameDay = acceptedItem.date != nil && clause.date != nil
                    && Calendar.current.isDate(
                        acceptedItem.date!, inSameDayAs: clause.date!
                    )
                guard sameDay else { return false }
                return acceptedTokens.contains { titleToken in
                    clauseTokens.contains { clauseToken in
                        titleToken == clauseToken
                            || (min(titleToken.count, clauseToken.count) >= 4
                                && (titleToken.hasPrefix(clauseToken)
                                    || clauseToken.hasPrefix(titleToken)
                                    || titleToken.prefix(4) == clauseToken.prefix(4)))
                    }
                }
            }
            if !alreadyCovered {
                accepted.append(provisional)
            }
        }

        return accepted
    }

    /// Repli déterministe complet (v10) : toutes les cartes de
    /// l'analyse locale, datées ou non, titres déjà reformulés.
    /// C'est le dépôt garanti du watchdog quand aucun moteur ne
    /// répond dans l'échéance — jamais d'écran vide, jamais de
    /// capture perdue, même sans date dans le texte.
    static func deterministicItems(
        captureText: String,
        captureID: UUID,
        status: ItemStatus,
        now: Date = Date()
    ) -> [ActionItem] {
        let clauses = LocalParser.clauses(from: captureText, now: now)
        let items = clauses.compactMap { clause -> ActionItem? in
            let title = clause.title.isEmpty
                ? LocalParser.cleanTitle(clause.text, kind: clause.kind)
                : clause.title
            guard !FragmentCleaner.isParasiteTitle(title) else { return nil }
            return ActionItem(
                kind: clause.kind,
                title: title,
                detail: clause.detail,
                date: clause.kind == .draft ? nil : clause.date,
                hasTime: clause.hasTime,
                priority: clause.priority,
                status: status,
                captureID: captureID,
                isProvisional: false
            )
        }
        if !items.isEmpty { return items }
        // Dernier filet : le texte lui-même, en note propre.
        let title = LocalParser.cleanTitle(captureText, kind: .note)
        guard !FragmentCleaner.isParasiteTitle(title) else { return [] }
        return [ActionItem(
            kind: .note,
            title: title,
            detail: "",
            date: nil,
            hasTime: false,
            priority: .normal,
            status: status,
            captureID: captureID,
            isProvisional: false
        )]
    }

    // MARK: - Dates souveraines

    private static func applyAuthoritativeDate(
        to item: inout ActionItem,
        clause: LocalParser.Clause?,
        captureText: String,
        now: Date
    ) {
        if item.kind == .draft {
            // Un brouillon n'a d'échéance que si le fragment en donne une.
            if let clause, let date = clause.date {
                item.date = date
                item.hasTime = clause.hasTime
            } else {
                item.date = nil
                item.hasTime = false
            }
            return
        }

        if let clause, let clauseDate = clause.date {
            // Le fragment donne la date : elle écrase celle du modèle.
            item.date = clauseDate
            item.hasTime = clause.hasTime
            return
        }

        // Aucune date dans le fragment source : la date du modèle n'est
        // gardée que si la capture entière contient une expression de date
        // explicite qui tombe le même jour. Sinon, pas de date du tout —
        // mieux vaut aucune échéance qu'une échéance inventée.
        guard let modelDate = item.date else {
            item.hasTime = false
            return
        }
        let wholeCapture = LocalParser.detectDate(captureText, now: now)
        let clauses = LocalParser.clauses(from: captureText, now: now)
        let explicitDays = clauses.compactMap(\.date) + [wholeCapture?.date].compactMap { $0 }
        let calendar = Calendar.current
        if explicitDays.contains(where: { calendar.isDate($0, inSameDayAs: modelDate) }) {
            // Jour confirmé par le texte ; heure seulement si explicite.
            let explicitTime = LocalParser.explicitTime(captureText.lowercased())
            if let explicitTime,
               let confirmed = calendar.date(
                   bySettingHour: explicitTime.hour,
                   minute: explicitTime.minute,
                   second: 0,
                   of: modelDate
               ) {
                item.date = confirmed
                item.hasTime = true
            } else {
                item.date = calendar.date(
                    bySettingHour: 9, minute: 0, second: 0, of: modelDate
                )
                item.hasTime = false
            }
        } else {
            item.date = nil
            item.hasTime = false
        }
    }

    // MARK: - Traçabilité

    /// Le titre (et le détail, hors brouillon/note dont le texte est généré)
    /// doit partager au moins un mot de contenu avec la capture, et la
    /// majorité de ses mots de contenu doivent y figurer.
    static func isTraceable(_ item: ActionItem, captureTokens: Set<String>) -> Bool {
        let titleTokens = contentTokens(item.title)
        guard !titleTokens.isEmpty else { return false }
        // Noms propres et nombres du titre : ils doivent exister dans la
        // capture. « Appeler Sophie » quand le texte dit « appeler Marc »
        // est une invention, même si le verbe est partagé.
        let captureNormalized = captureTokens
        for (index, rawWord) in item.title.split(separator: " ").enumerated() {
            let word = String(rawWord).trimmingCharacters(in: .punctuationCharacters)
            let isProperNoun = index > 0 && (word.first?.isUppercase ?? false)
            let isNumber = !word.isEmpty && word.allSatisfy(\.isNumber)
            guard isProperNoun || isNumber else { continue }
            let normalized = word.lowercased()
                .folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr_FR"))
            let stemmed = normalized.count > 6 ? String(normalized.prefix(6)) : normalized
            if !captureNormalized.contains(stemmed) && !captureNormalized.contains(normalized) {
                return false
            }
        }
        let shared = titleTokens.intersection(captureTokens)
        // Reformulation légitime (« SI pour vendredi » → « Réviser la SI ») :
        // un mot fort partagé suffit si le titre est court.
        if shared.isEmpty { return false }
        let ratio = Double(shared.count) / Double(titleTokens.count)
        if item.kind == .note { return ratio >= 0.25 }
        if titleTokens.count <= 3 { return ratio >= 0.34 }
        return ratio >= 0.5
    }

    private static func bestClause(
        for item: ActionItem,
        in clauses: [LocalParser.Clause]
    ) -> (index: Int, clause: LocalParser.Clause)? {
        let itemTokens = contentTokens(item.title + " " + item.detail)
        var best: (index: Int, clause: LocalParser.Clause, score: Double)?
        for (index, clause) in clauses.enumerated() {
            var score = overlap(
                itemTokens,
                contentTokens(clause.text + " " + clause.title + " " + clause.detail)
            )
            // Même sujet à deux dates (« maths jeudi et maths
            // vendredi ») : la date annoncée par le modèle départage.
            if score > 0, let itemDate = item.date, let clauseDate = clause.date,
               Calendar.current.isDate(itemDate, inSameDayAs: clauseDate) {
                score += 0.25
            }
            if score > 0, best == nil || score > best!.score {
                best = (index, clause, score)
            }
        }
        guard let best else { return nil }
        return (best.index, best.clause)
    }

    private static func deduplicated(_ items: [ActionItem]) -> [ActionItem] {
        var result: [ActionItem] = []
        for item in items {
            let tokens = contentTokens(item.title)
            let isDuplicate = result.contains {
                overlap(tokens, contentTokens($0.title)) >= 0.8
                    && $0.kind == item.kind
            }
            if !isDuplicate { result.append(item) }
        }
        return result
    }

    // MARK: - Vocabulaire

    /// Mots de contenu normalisés (minuscules, sans accents, radicaux
    /// tronqués pour tolérer les flexions : « réviser »/« révision »).
    static func contentTokens(_ text: String) -> Set<String> {
        let normalized = text
            .lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr_FR"))
        let stopwords: Set<String> = [
            "le", "la", "les", "de", "des", "du", "un", "une", "au", "aux",
            "et", "ou", "a", "à", "en", "dans", "sur", "pour", "par", "avec",
            "sans", "chez", "que", "qui", "ce", "cet", "cette", "ces", "il",
            "elle", "je", "tu", "on", "nous", "vous", "ils", "elles", "se",
            "sa", "son", "ses", "mon", "ma", "mes", "ton", "ta", "tes",
            "est", "sont", "être", "etre", "avoir", "faire", "plus", "tres",
            "très", "aussi", "alors", "donc", "mais", "comme", "tout",
            "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi",
            "dimanche", "demain", "aujourd", "hui", "soir", "matin",
            "rappeler", "rappelle", "penser", "pense", "preparer", "préparer",
        ]
        var tokens: Set<String> = []
        for raw in normalized.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let word = String(raw)
            guard word.count >= 2, !stopwords.contains(word) else { continue }
            tokens.insert(stem(word))
        }
        return tokens
    }

    /// Radical grossier : 6 premiers caractères pour les mots longs.
    private static func stem(_ word: String) -> String {
        word.count > 6 ? String(word.prefix(6)) : word
    }

    /// Recouvrement de Jaccard entre deux ensembles de mots.
    static func overlap(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let intersection = a.intersection(b).count
        let union = a.union(b).count
        return union == 0 ? 0 : Double(intersection) / Double(union)
    }
}
