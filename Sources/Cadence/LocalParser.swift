import Foundation

/// Analyse locale déterministe, instantanée (microsecondes).
/// En v3, elle fait autorité sur les dates : ce qu'elle résout depuis le
/// texte explicite (« jeudi », « demain 14h », « le 18 décembre ») ne peut
/// pas être contredit par le modèle (voir ExtractionValidator).
/// Aucune heure n'est inventée : sans horaire explicite, `hasTime` vaut
/// false et l'heure interne (9 h) ne sert qu'au tri et au rappel.
enum LocalParser {

    /// Un fragment de capture et ce que le code y a lu de façon certaine.
    struct Clause: Sendable {
        var text: String
        /// Titre déjà reformulé (sujet séparé, contexte gouvernant
        /// appliqué) : jamais un fragment brut « Pour jeudi… » (v5).
        var title: String = ""
        var kind: ItemKind
        /// Détail déjà structuré (liste de courses après « : »), sinon vide.
        var detail: String = ""
        /// Date résolue depuis une expression explicite, sinon nil.
        var date: Date?
        /// true seulement si un horaire explicite figure dans le fragment.
        var hasTime: Bool
        var priority: Priority
        /// Fragment d'origine (v23), tel qu'écrit dans la
        /// capture quand il est identifiable : passage source
        /// des cartes provisoires et déterministes. Toujours
        /// revérifié contre le texte complet avant stockage.
        var sourceExcerpt: String = ""
    }

    static func clauses(from text: String, now: Date = Date()) -> [Clause] {
        // « maths pour jeudi et histoire pour vendredi » : deux dates
        // distinctes coordonnées, on sépare avant tout le reste.
        // « mathématiques et pour jeudi faire allemand » (v9, cas réel
        // de l'utilisateur) : le « et pour <date> » ouvre un nouveau groupe
        // gouverné par cette date, on sépare aussi.
        let parts = splitClauses(text)
            .flatMap { splitGoverningDateSegments($0) }
            .flatMap { splitDatedCoordination($0, now: now) }
        var result: [Clause] = []
        // Contexte gouvernant (« Évaluation de… ») : il s'applique aux
        // sujets elliptiques qui suivent dans la même note (v5, cas
        // réel de l'utilisateur : histoire, allemand et anglais sont aussi des
        // évaluations, même s'il ne le répète pas).
        var governing: String?
        // Date gouvernante (v9) : « pour vendredi, faire SI,
        // mathématiques et pour jeudi… » — la date annoncée en tête
        // gouverne les sujets qui suivent jusqu'à la prochaine date
        // annoncée. En v8, « pour vendredi » seul était jeté comme
        // parasite et sa date perdue : la SI se retrouvait sans date,
        // classée aujourd'hui.
        // `appliesToActions` distingue une date annoncée en tête
        // (« pour vendredi, faire… », elle gouverne aussi les actions
        // suivantes) d'une date en queue (« maths jeudi, histoire »,
        // elle ne se propage qu'aux sujets nus qui continuent la liste).
        var governingDate: (date: Date, hasTime: Bool, appliesToActions: Bool)?
        // Verbe gouvernant (v9) : « faire science de l'ingénieur,
        // mathématiques… » — le verbe se propage aux sujets nus.
        var governingVerb: String?
        // Liste de courses en cours (« faire les courses demain :
        // lait, pain et œufs ») : les articles suivants rejoignent le
        // détail de cette carte au lieu de devenir des cartes.
        var shoppingList: (index: Int, colon: Bool)?
        for part in parts {
            var trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { continue }
            // Liaison de tête (« et pour mercredi anglais »).
            if trimmed.lowercased().hasPrefix("et ") {
                trimmed = String(trimmed.dropFirst(3))
                    .trimmingCharacters(in: .whitespaces)
            }

            // Contexte avant deux-points (v11, cas réel de l'utilisateur) :
            // « Évaluation en fin de semaine : vendredi j'ai sciences
            // de l'ingénieur et mathématiques » — le contexte gouverne
            // les sujets qui suivent, ce n'est pas une carte. Même
            // traitement pour une liste de courses après deux-points :
            // une carte, la liste en détail.
            if let colon = splitColon(trimmed) {
                let left = colon.left
                if FragmentCleaner.governingPrefix(in: left) != nil
                    || FragmentCleaner.governingNounMentioned(in: left) != nil
                    || isContextFragment(left) {
                    if let found = FragmentCleaner.governingPrefix(in: left)
                        ?? FragmentCleaner.governingNounMentioned(in: left) {
                        governing = found
                    }
                    if let detected = detectDate(left, now: now) {
                        governingDate = (detected.date, detected.hasTime, true)
                    }
                    trimmed = colon.right
                    guard trimmed.count >= 2 else { continue }
                } else if isShoppingHead(left) {
                    let detected = detectDate(left, now: now)
                        ?? detectDate(colon.right, now: now)
                    result.append(Clause(
                        text: trimmed,
                        title: FragmentCleaner.label(left),
                        kind: .list,
                        detail: FragmentCleaner.label(colon.right),
                        date: detected?.date,
                        hasTime: detected?.hasTime ?? false,
                        priority: detectPriority(left),
                        sourceExcerpt: trimmed
                    ))
                    shoppingList = (result.count - 1, true)
                    if let detected {
                        governingDate = (detected.date, detected.hasTime, false)
                    }
                    continue
                }
            }

            // Segment purement daté (« pour vendredi ») : il annonce
            // la date du groupe qui suit, ce n'est pas une carte.
            if let detected = detectDate(trimmed, now: now),
               FragmentCleaner.isParasiteTitle(FragmentCleaner.label(trimmed)) {
                governingDate = (detected.date, detected.hasTime, true)
                continue
            }

            // Date en tête (« pour jeudi faire allemand et histoire »,
            // « jeudi j'ai allemand et histoire ») : elle gouverne ce
            // segment et ce qui suit jusqu'à la prochaine date.
            var content = trimmed
            var headDate: (date: Date, hasTime: Bool)?
            if let head = stripDateHead(trimmed, now: now) {
                headDate = head.date
                governingDate = (head.date.date, head.date.hasTime, true)
                content = head.rest
            }
            // « j'ai » en tête de segment n'est pas un sujet :
            // « j'ai allemand et histoire pour jeudi » → les sujets.
            content = FragmentCleaner.stripJAiHead(content)
            let ownDate = headDate ?? detectDate(content, now: now)
            let kind = detectKind(content)
            let priority = detectPriority(content)
            let split = FragmentCleaner.coordinatedSubjects(content)
            let isBare = split != nil
                || FragmentCleaner.isBareSubject(FragmentCleaner.label(content))
            let inherited: (date: Date, hasTime: Bool)? = governingDate.flatMap {
                ($0.appliesToActions || isBare)
                    ? (date: $0.date, hasTime: $0.hasTime) : nil
            }
            let effectiveDate = ownDate ?? inherited
            if let ownDate, headDate == nil {
                // Date en queue : elle ne se propage qu'aux sujets nus
                // qui continuent la liste (« maths jeudi, histoire »),
                // jamais à une nouvelle action complète.
                governingDate = (ownDate.date, ownDate.hasTime, false)
            }

            if let verb = FragmentCleaner.governingVerbHead(in: content) {
                governingVerb = verb
            }

            // Continuation d'une liste de courses : les articles nus
            // rejoignent le détail, datés comme la liste si la date
            // arrive en fin de liste (« lait, pain et œufs demain »).
            if let list = shoppingList, list.index < result.count {
                let lowered = content.lowercased()
                let partitive = ["du ", "des ", "de la ", "de l'", "de l’",
                                 "un ", "une "]
                    .contains { lowered.hasPrefix($0) }
                let firstWord = lowered.split(separator: " ").first
                    .map(String.init) ?? ""
                let actionVerbs = ["acheter", "appeler", "répondre", "repondre",
                                   "envoyer", "faire", "réviser", "reviser",
                                   "préparer", "preparer", "rendre", "payer",
                                   "écrire", "ecrire", "aller", "voir", "prendre"]
                if kind == .task || kind == .list, isBare, !actionVerbs.contains(firstWord),
                   list.colon || partitive {
                    let items = split?.subjects
                        ?? [FragmentCleaner.label(content)]
                    for item in items where !item.isEmpty {
                        if result[list.index].detail.isEmpty {
                            result[list.index].detail = item
                        } else {
                            let loweredItem = item.prefix(1).lowercased()
                                + item.dropFirst()
                            result[list.index].detail += ", " + loweredItem
                        }
                    }
                    result[list.index].text += ", " + content
                    if !result[list.index].sourceExcerpt.isEmpty {
                        result[list.index].sourceExcerpt += ", " + content
                    }
                    if let ownDate {
                        result[list.index].date = ownDate.date
                        result[list.index].hasTime = ownDate.hasTime
                    }
                    continue
                }
                shoppingList = nil
            }

            // Sujets coordonnés partageant une date : une carte par
            // sujet, jamais un regroupement par date (v5).
            if let split {
                if let own = split.governing,
                   FragmentCleaner.governingPrefix(in: content) != nil {
                    governing = own
                }
                let prefix = split.governing ?? governing ?? governingVerb
                for subject in split.subjects {
                    let title = FragmentCleaner.title(
                        prefix: prefix, subject: subject
                    )
                    result.append(Clause(
                        text: subject,
                        title: title,
                        kind: kind,
                        date: effectiveDate?.date,
                        hasTime: effectiveDate?.hasTime ?? false,
                        priority: priority,
                        sourceExcerpt: trimmed
                    ))
                }
                continue
            }

            if let own = FragmentCleaner.governingPrefix(in: content) {
                governing = own
            }
            // Sujet nu sous verbe gouvernant (« mathématiques » après
            // « faire science de l'ingénieur ») : le verbe se propage.
            let cleaned = FragmentCleaner.label(content)
            let title: String
            if let governing, FragmentCleaner.isBareSubject(cleaned) {
                title = FragmentCleaner.title(
                    prefix: governing, subject: cleaned
                )
            } else if let governingVerb,
                      FragmentCleaner.isBareSubject(cleaned) {
                title = FragmentCleaner.title(
                    prefix: governingVerb, subject: cleaned
                )
            } else {
                title = FragmentCleaner.reformulatedTitle(
                    content, governing: governing
                )
            }
            // « acheter du lait » ouvre une liste Courses dont
            // le premier article est le lait ; les articles
            // partitifs suivants la rejoignent (ci-dessous).
            var finalTitle = title
            var finalKind = kind
            var finalDetail = ""
            let loweredContent = content.lowercased()
            if loweredContent.hasPrefix("acheter ") {
                finalKind = .list
                finalTitle = "Courses"
                finalDetail = FragmentCleaner.label(
                    String(content.dropFirst("acheter ".count))
                )
            }
            result.append(Clause(
                text: content,
                title: finalTitle,
                kind: finalKind,
                detail: finalDetail,
                date: effectiveDate?.date,
                hasTime: effectiveDate?.hasTime ?? false,
                priority: priority,
                sourceExcerpt: trimmed
            ))
            // « acheter du lait, du pain et des œufs demain » : les
            // articles partitifs qui suivent continuent cette carte.
            if content.lowercased().hasPrefix("acheter ") {
                shoppingList = (result.count - 1, false)
            }
        }
        // Date en queue de liste à virgules (capture v25) :
        // « Évaluation d'histoire, d'anglais et d'allemand pour
        // jeudi » — le premier sujet, sans date propre, hérite
        // de celle du sujet suivant sous le même nom gouvernant.
        // Sans cela il atterrissait sans date dans Notes.
        if result.count > 1 {
            for index in result.indices.dropLast().reversed()
            where result[index].date == nil {
                let head = result[index].title
                    .split(separator: " ").first.map(String.init) ?? ""
                let next = result[index + 1]
                let nextHead = next.title
                    .split(separator: " ").first.map(String.init) ?? ""
                if !head.isEmpty, head == nextHead, let date = next.date {
                    result[index].date = date
                    result[index].hasTime = next.hasTime
                }
            }
        }
        // Fragment de contexte en tête (« devoirs en fin de semaine, SI pour
        // vendredi, maths pour jeudi… ») : sans date propre alors que les
        // suivants en ont, ce n'est pas une action — on ne crée pas de carte.
        if result.count > 1, result[0].date == nil,
           result.dropFirst().contains(where: { $0.date != nil }),
           isContextFragment(result[0].text) {
            result.removeFirst()
        }
        // v8 : aucun fragment parasite (« Pour », « Demain »…) ne
        // devient une carte, même daté.
        result.removeAll { FragmentCleaner.isParasiteTitle($0.title) }
        return result
    }

    /// Contexte général sans action identifiable : pas de verbe d'action
    /// courant, formulation d'ensemble (« devoirs en fin de semaine »).
    static func isContextFragment(_ text: String) -> Bool {
        let lowered = text.lowercased()
        let actionVerbs = ["réviser", "reviser", "faire", "envoyer", "appeler",
                           "préparer", "preparer", "terminer", "finir", "acheter",
                           "répondre", "repondre", "écrire", "ecrire", "relire",
                           "apprendre", "rendre", "déposer", "deposer", "payer",
                           "réserver", "reserver", "prendre", "aller", "voir"]
        if actionVerbs.contains(where: { containsWord($0, in: lowered) }) { return false }
        let contextMarkers = ["en fin de semaine", "cette semaine", "la semaine",
                              "devoirs", "travail", "choses à faire", "à faire"]
        return contextMarkers.contains(where: lowered.contains)
    }

    static func provisionalItems(
        from text: String,
        captureID: UUID,
        now: Date = Date()
    ) -> [ActionItem] {
        let items = clauses(from: text, now: now).map { clause in
            ActionItem(
                kind: clause.kind,
                title: clause.title.isEmpty
                    ? cleanTitle(clause.text, kind: clause.kind)
                    : clause.title,
                detail: clause.detail,
                date: clause.date,
                hasTime: clause.hasTime,
                priority: clause.priority,
                status: .accepted,
                captureID: captureID,
                isProvisional: true,
                sourceExcerpt: SourceExcerpt.resolve(
                    candidates: [clause.sourceExcerpt, clause.text],
                    in: text
                )
            )
        }
        if items.isEmpty {
            // Toujours quelque chose de juste à montrer : une note fidèle.
            return [ActionItem(
                kind: .note,
                title: cleanTitle(text, kind: .note),
                detail: text.trimmingCharacters(in: .whitespacesAndNewlines),
                status: .accepted,
                captureID: captureID,
                isProvisional: true,
                sourceExcerpt: SourceExcerpt.resolve(
                    candidate: text, in: text
                )
            )]
        }
        return items
    }

    // MARK: - Découpage

    /// « Contexte : suite » — deux-points suivi d'une espace, jamais
    /// l'heure « 12:30 ». Retourne les deux côtés nettoyés.
    static func splitColon(_ segment: String) -> (left: String, right: String)? {
        guard let range = segment.range(of: ": ") else { return nil }
        let left = String(segment[..<range.lowerBound])
            .trimmingCharacters(in: .whitespaces)
        let right = String(segment[range.upperBound...])
            .trimmingCharacters(in: .whitespaces)
        guard left.count >= 2, right.count >= 2 else { return nil }
        return (left, right)
    }

    /// Tête de liste de courses : « faire les courses demain »,
    /// « courses », « à acheter », « acheter ».
    static func isShoppingHead(_ text: String) -> Bool {
        let lowered = FragmentCleaner.label(text).lowercased()
        return lowered.contains("courses")
            || lowered.hasPrefix("acheter")
            || lowered.contains("à acheter")
            || lowered.contains("a acheter")
    }

    /// Découpe sur virgules, points-virgules, retours à la ligne et « puis ».
    /// Un point ne découpe que s'il sépare deux phrases.
    static func splitClauses(_ text: String) -> [String] {
        var normalized = text
            .replacingOccurrences(of: "\n", with: ", ")
            .replacingOccurrences(of: ";", with: ",")
        if let regex = try? NSRegularExpression(pattern: #"\s+puis\s+"#, options: .caseInsensitive) {
            normalized = regex.stringByReplacingMatches(
                in: normalized,
                range: NSRange(normalized.startIndex..., in: normalized),
                withTemplate: ", "
            )
        }
        var parts: [String] = []
        for chunk in normalized.split(separator: ",", omittingEmptySubsequences: true) {
            let sentences = chunk.split(separator: ".", omittingEmptySubsequences: true)
            if sentences.count > 1 {
                parts.append(contentsOf: sentences.map(String.init))
            } else {
                parts.append(String(chunk))
            }
        }
        // Fusionne les fragments trop courts avec le précédent (« 14h30 » seul, etc.).
        var merged: [String] = []
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.count < 4, !merged.isEmpty {
                merged[merged.count - 1] += ", " + trimmed
            } else if !trimmed.isEmpty {
                merged.append(trimmed)
            }
        }
        return merged.isEmpty ? [text] : merged
    }

    /// Expressions de date qui peuvent gouverner un groupe (v9).
    private static let governingDateExpression =
        #"(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(?:\s+prochain)?|demain|après-demain|apres-demain|aujourd['’]hui|ce\s+soir|ce\s+matin|cet\s+après-midi|le\s+[0-9]{1,2}(?:\s+(?:janvier|février|fevrier|mars|avril|mai|juin|juillet|août|aout|septembre|octobre|novembre|décembre|decembre))?"#

    /// « mathématiques et pour jeudi faire allemand et histoire » :
    /// le « et pour <date> » en milieu de segment ouvre un nouveau
    /// groupe gouverné par jeudi. On sépare en gardant la date
    /// attachée au segment de droite (v9, cas réel de l'utilisateur : en v8,
    /// tout restait collé en une carte « Mathématiques et pour jeudi
    /// faire allemand et histoire »).
    static func splitGoverningDateSegments(_ part: String) -> [String] {
        let pattern = #"\s+et\s+(pour\s+(?:\#(governingDateExpression)))\s+"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive]
        ) else { return [part] }
        var segments: [String] = []
        var rest = part
        while let match = regex.firstMatch(
            in: rest, range: NSRange(rest.startIndex..., in: rest)
        ), let whole = Range(match.range, in: rest),
           let dateRange = Range(match.range(at: 1), in: rest) {
            let left = String(rest[..<whole.lowerBound])
                .trimmingCharacters(in: .whitespaces)
            if !left.isEmpty { segments.append(left) }
            rest = String(rest[dateRange.lowerBound...])
        }
        let tail = rest.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { segments.append(tail) }
        return segments.isEmpty ? [part] : segments
    }

    /// Date annoncée en tête de segment : « pour jeudi faire allemand
    /// et histoire », « jeudi j'ai allemand et histoire » (v11, cas
    /// réel de l'utilisateur), « vendredi : maths et SI », « demain 14h
    /// appeler Marc » → (date, reste sans la date ni « j'ai »).
    static func stripDateHead(
        _ segment: String, now: Date
    ) -> (date: (date: Date, hasTime: Bool), rest: String)? {
        let time = #"(?:\s+à)?(?:\s+[0-9]{1,2}\s*h\s*[0-9]{0,2})?"#
        let patterns = [
            #"^pour\s+(?:\#(governingDateExpression))\#(time)\s*[:,]?\s+(.+)$"#,
            #"^(?:\#(governingDateExpression))\s*:\s*(.+)$"#,
            #"^(?:\#(governingDateExpression))\#(time)\s+(?:j['’]ai\s+)?(.+)$"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(
                pattern: pattern, options: [.caseInsensitive]
            ), let match = regex.firstMatch(
                in: segment, range: NSRange(segment.startIndex..., in: segment)
            ), let restRange = Range(match.range(at: 1), in: segment)
            else { continue }
            let rest = String(segment[restRange])
                .trimmingCharacters(in: .whitespaces)
            guard rest.count >= 2,
                  !FragmentCleaner.isParasiteTitle(FragmentCleaner.label(rest)),
                  let detected = detectDate(segment, now: now)
            else { continue }
            return (detected, rest)
        }
        return nil
    }

    /// Le segment commence-t-il par une expression de date
    /// (« jeudi… », « pour jeudi… », « demain… ») ?
    static func startsWithDateExpression(_ segment: String) -> Bool {
        let pattern = #"^\s*(?:pour\s+|avant\s+)?(?:\#(governingDateExpression))\b"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive]
        ) else { return false }
        return regex.firstMatch(
            in: segment, range: NSRange(segment.startIndex..., in: segment)
        ) != nil
    }

    /// Le segment se termine-t-il par une expression de date
    /// (« maths pour jeudi », « appeler Marc demain 14h ») ?
    static func endsWithDateExpression(_ segment: String) -> Bool {
        let pattern = #"(?:pour\s+|avant\s+)?(?:\#(governingDateExpression))(?:\s+à)?(?:\s+[0-9]{1,2}\s*h\s*[0-9]{0,2})?\s*$"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: [.caseInsensitive]
        ) else { return false }
        return regex.firstMatch(
            in: segment, range: NSRange(segment.startIndex..., in: segment)
        ) != nil
    }

    /// « maths pour jeudi et histoire pour vendredi » : deux fragments.
    /// « jeudi j'ai allemand et histoire et mercredi j'ai anglais »
    /// (v11, cas réel de l'utilisateur) : on ne coupe qu'au second « et »,
    /// celui dont le côté droit commence par une date — histoire
    /// reste jeudi. Couper au premier « et » dès qu'une date traîne
    /// quelque part à droite était le bug v10 (histoire datée
    /// mercredi). Règle : on coupe si le côté droit commence par une
    /// expression de date, ou si le côté gauche se termine par une
    /// date et que le droit en porte une (« maths jeudi et histoire
    /// vendredi »). « histoire et allemand pour jeudi » (date
    /// partagée en queue) reste un fragment, séparé sujet par sujet.
    static func splitDatedCoordination(_ part: String, now: Date) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"\s+et\s+"#, options: [.caseInsensitive]
        ) else { return [part] }
        let range = NSRange(part.startIndex..., in: part)
        for match in regex.matches(in: part, range: range) {
            guard let swiftRange = Range(match.range, in: part) else { continue }
            let left = String(part[..<swiftRange.lowerBound])
                .trimmingCharacters(in: .whitespaces)
            let right = String(part[swiftRange.upperBound...])
                .trimmingCharacters(in: .whitespaces)
            guard left.count >= 2, right.count >= 2 else { continue }
            let rightStartsDated = startsWithDateExpression(right)
            let leftEndsDated = endsWithDateExpression(left)
                && detectDate(right, now: now) != nil
            if rightStartsDated || leftEndsDated {
                return splitDatedCoordination(left, now: now)
                    + splitDatedCoordination(right, now: now)
            }
        }
        return [part]
    }

    // MARK: - Type

    static func detectKind(_ clause: String) -> ItemKind {
        let text = clause.lowercased()
        let ideaMarkers = ["idée :", "idée:", "idee :", "et si on", "et si je", "si on ", "si je ",
                           "pourquoi pas", "imaginer ", "concept :",
                           "idée de", "idee de"]
        if ideaMarkers.contains(where: text.contains) { return .idea }

        let listMarkers = ["liste de", "liste des", "liste :", "à acheter",
                           "a acheter", "faire les courses", "des courses"]
        if listMarkers.contains(where: text.contains) { return .list }

        let noteMarkers = ["noter que", "retenir que", "à retenir", "a retenir",
                           "note :", "pour info", "le code ", "l'adresse",
                           "adresse :", "numéro de", "numero de"]
        if noteMarkers.contains(where: text.contains) { return .note }

        let eventMarkers = ["réunion", "reunion", "rendez-vous", "rendez vous", "rdv",
                            "déjeuner avec", "dejeuner avec", "dîner avec", "diner avec",
                            "appel avec", "visio", "entretien", "déjeuner", "dîner",
                            "anniversaire", "concert", "spectacle"]
        if eventMarkers.contains(where: text.contains) { return .event }

        // Énoncé sans action (« le portail est au fond ») : une
        // note, pas une tâche. Un sujet nu daté (« maths jeudi »)
        // reste une tâche : l'action y est implicite.
        if (text.contains(" est ") || text.contains(" sont "))
            && detectDate(clause, now: Date()) == nil {
            return .note
        }

        // Message à envoyer : une action, le texte prêt en détail.
        return .task
    }

    static func detectPriority(_ clause: String) -> Priority {
        let text = clause.lowercased()
        if ["urgent", "important", "impératif", "imperatif", "prioritaire", "asap"]
            .contains(where: text.contains) {
            return .high
        }
        return .normal
    }

    // MARK: - Date relative française

    /// Résout une date uniquement depuis une expression explicite.
    /// `hasTime` n'est vrai que si un horaire explicite est écrit
    /// (« 14h », « 14h30 », « 14:30 ») — jamais deviné.
    static func detectDate(_ clause: String, now: Date) -> (date: Date, hasTime: Bool)? {
        let calendar = Calendar.current
        let text = clause.lowercased()
        var day: Date?
        var impliedHour: Int?

        if text.contains("après-demain") || text.contains("apres-demain") {
            day = calendar.date(byAdding: .day, value: 2, to: now)
        } else if text.contains("demain") {
            day = calendar.date(byAdding: .day, value: 1, to: now)
        } else if let offset = inDaysOffset(text) {
            day = calendar.date(byAdding: .day, value: offset, to: now)
        } else if text.contains("aujourd'hui") || text.contains("aujourd’hui")
                    || text.contains("ce soir")
                    || text.contains("ce matin") || text.contains("cet après-midi") {
            day = now
            if text.contains("ce soir") { impliedHour = 20 }
            else if text.contains("cet après-midi") { impliedHour = 14 }
            else if text.contains("ce matin") { impliedHour = 9 }
        } else if let explicit = explicitMonthDay(text, now: now, calendar: calendar) {
            day = explicit
        } else {
            let weekdays: [(String, Int)] = [
                ("lundi", 2), ("mardi", 3), ("mercredi", 4), ("jeudi", 5),
                ("vendredi", 6), ("samedi", 7), ("dimanche", 1),
            ]
            let todayWeekday = calendar.component(.weekday, from: now)
            for (name, weekday) in weekdays where containsWord(name, in: text) {
                var delta = (weekday - todayWeekday + 7) % 7
                if delta == 0 { delta = 7 }
                // « jeudi prochain » quand on est jeudi : +7 (déjà couvert).
                day = calendar.date(byAdding: .day, value: delta, to: now)
                break
            }
            if day == nil, let dayNumber = explicitDayNumber(text) {
                day = nextOccurrence(dayOfMonth: dayNumber, from: now, calendar: calendar)
            }
        }

        guard let baseDay = day else { return nil }

        if let time = explicitTime(text) {
            guard let date = calendar.date(
                bySettingHour: time.hour, minute: time.minute, second: 0, of: baseDay
            ) else { return nil }
            return (date, true)
        }
        // Pas d'horaire explicite : heure interne de tri/rappel, jamais affichée.
        let hour = impliedHour ?? 9
        guard let date = calendar.date(
            bySettingHour: hour, minute: 0, second: 0, of: baseDay
        ) else { return nil }
        return (date, false)
    }

    /// Table de dates pour le modèle (v11) : chaque expression de
    /// date présente dans le texte, résolue par le code, dans l'ordre
    /// d'apparition — « vendredi = 2026-12-18 ; jeudi = 2026-12-17 ;
    /// mercredi = 2026-12-16 ». Le modèle n'a plus qu'à copier la
    /// date ISO de l'expression qui gouverne chaque carte ; aucun
    /// indice de fragment à aligner avec ses propres cartes (c'était
    /// la source d'incohérence v10 : 4 clauses déterministes pour
    /// 5 sujets). Chaîne vide si le texte ne contient aucune date.
    static func dateTable(from text: String, now: Date = Date()) -> String {
        let months = "janvier|février|fevrier|mars|avril|mai|juin|juillet|août|aout|septembre|octobre|novembre|décembre|decembre"
        let time = #"(?:\s+à)?(?:\s+[0-9]{1,2}\s*h\s*[0-9]{2}|\s+[0-9]{1,2}\s*h|\s+[0-9]{1,2}:[0-9]{2})?"#
        let patterns = [
            #"après-demain|apres-demain"#,
            #"aujourd['’]hui"#,
            #"ce\s+soir|ce\s+matin|cet\s+après-midi"#,
            #"dans\s+(?:[0-9]{1,2}|un|une|deux|trois|quatre|cinq|six|sept|huit|neuf|dix)\s+(?:jours?|semaines?)"#,
            #"(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(?:\s+prochain)?"# + time,
            #"demain"# + time,
            #"[0-9]{1,2}\s+(?:\#(months))"#,
            #"[0-9]{1,2}/[0-9]{1,2}"#,
            #"le\s+[0-9]{1,2}\b"#,
        ]
        var found: [(location: Int, length: Int, label: String)] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(
                pattern: #"\b(?:\#(pattern))\b"#, options: [.caseInsensitive]
            ) else { continue }
            for match in regex.matches(
                in: text, range: NSRange(text.startIndex..., in: text)
            ) {
                guard let range = Range(match.range, in: text) else { continue }
                let label = String(text[range]).lowercased()
                    .replacingOccurrences(of: "’", with: "'")
                found.append((match.range.location, match.range.length, label))
            }
        }
        // Expressions longues d'abord (« 20 janvier » avant « le 20 »,
        // qui donnerait le mauvais mois), sans chevauchement ni
        // doublon ; la sortie suit l'ordre d'apparition.
        found.sort { $0.length > $1.length }
        let iso = DateFormatter()
        iso.locale = Locale(identifier: "en_US_POSIX")
        iso.dateFormat = "yyyy-MM-dd"
        let isoTime = DateFormatter()
        isoTime.locale = Locale(identifier: "en_US_POSIX")
        isoTime.dateFormat = "yyyy-MM-dd'T'HH:mm"
        var entries: [(location: Int, text: String)] = []
        var seen: Set<String> = []
        var claimed: [Range<Int>] = []
        for item in found {
            let span = item.location..<(item.location + item.length)
            if claimed.contains(where: { $0.overlaps(span) }) { continue }
            claimed.append(span)
            guard !seen.contains(item.label),
                  let detected = detectDate(item.label, now: now)
            else { continue }
            seen.insert(item.label)
            let value = detected.hasTime
                ? isoTime.string(from: detected.date)
                : iso.string(from: detected.date)
            entries.append((item.location, "\(item.label) = \(value)"))
        }
        return entries.sorted { $0.location < $1.location }
            .map(\.text).joined(separator: " ; ")
    }

    static func containsWord(_ word: String, in text: String) -> Bool {
        guard let regex = try? NSRegularExpression(
            pattern: "\\b\(NSRegularExpression.escapedPattern(for: word))\\b"
        ) else { return text.contains(word) }
        return regex.firstMatch(
            in: text, range: NSRange(text.startIndex..., in: text)
        ) != nil
    }

    /// « dans 3 jours », « dans une semaine », « dans deux semaines ».
    static func inDaysOffset(_ text: String) -> Int? {
        let numbers: [String: Int] = [
            "un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4,
            "cinq": 5, "six": 6, "sept": 7, "huit": 8, "neuf": 9, "dix": 10,
        ]
        guard let regex = try? NSRegularExpression(
            pattern: #"\bdans\s+([0-9]{1,2}|un|une|deux|trois|quatre|cinq|six|sept|huit|neuf|dix)\s+(jours?|semaines?)\b"#
        ), let match = regex.firstMatch(
            in: text, range: NSRange(text.startIndex..., in: text)
        ),
        let amountRange = Range(match.range(at: 1), in: text),
        let unitRange = Range(match.range(at: 2), in: text)
        else { return nil }
        let amountText = String(text[amountRange])
        guard let amount = Int(amountText) ?? numbers[amountText] else { return nil }
        return text[unitRange].hasPrefix("semaine") ? amount * 7 : amount
    }

    /// « le 18 décembre », « 3 janvier », « 18/12 ».
    static func explicitMonthDay(_ text: String, now: Date, calendar: Calendar) -> Date? {
        let months: [(String, Int)] = [
            ("janvier", 1), ("février", 2), ("fevrier", 2), ("mars", 3),
            ("avril", 4), ("mai", 5), ("juin", 6), ("juillet", 7),
            ("août", 8), ("aout", 8), ("septembre", 9), ("octobre", 10),
            ("novembre", 11), ("décembre", 12), ("decembre", 12),
        ]
        for (name, month) in months {
            let pattern = "\\b([0-9]{1,2})\\s+\(name)\\b"
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(
                      in: text, range: NSRange(text.startIndex..., in: text)
                  ),
                  let range = Range(match.range(at: 1), in: text),
                  let day = Int(text[range]), (1...31).contains(day)
            else { continue }
            return nextOccurrence(day: day, month: month, from: now, calendar: calendar)
        }
        if let regex = try? NSRegularExpression(pattern: #"\b([0-9]{1,2})/([0-9]{1,2})\b"#),
           let match = regex.firstMatch(
               in: text, range: NSRange(text.startIndex..., in: text)
           ),
           let dayRange = Range(match.range(at: 1), in: text),
           let monthRange = Range(match.range(at: 2), in: text),
           let day = Int(text[dayRange]), let month = Int(text[monthRange]),
           (1...31).contains(day), (1...12).contains(month) {
            return nextOccurrence(day: day, month: month, from: now, calendar: calendar)
        }
        return nil
    }

    private static func nextOccurrence(
        day: Int, month: Int, from now: Date, calendar: Calendar
    ) -> Date? {
        var components = calendar.dateComponents([.year], from: now)
        components.day = day
        components.month = month
        guard let candidate = calendar.date(from: components) else { return nil }
        if calendar.startOfDay(for: candidate) >= calendar.startOfDay(for: now) {
            return candidate
        }
        return calendar.date(byAdding: .year, value: 1, to: candidate)
    }

    /// « 14h », « 14h30 », « 14:30 », « 9 h 05 ».
    static func explicitTime(_ text: String) -> (hour: Int, minute: Int)? {
        let patterns = [
            #"\b([0-9]{1,2})\s*h\s*([0-9]{2})\b"#,
            #"\b([0-9]{1,2})\s*h\b"#,
            #"\b([0-9]{1,2}):([0-9]{2})\b"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(
                      in: text, range: NSRange(text.startIndex..., in: text)
                  ),
                  let hourRange = Range(match.range(at: 1), in: text),
                  let hour = Int(text[hourRange]), (0...23).contains(hour)
            else { continue }
            var minute = 0
            if match.numberOfRanges > 2,
               let minuteRange = Range(match.range(at: 2), in: text),
               let value = Int(text[minuteRange]), (0...59).contains(value) {
                minute = value
            }
            return (hour, minute)
        }
        return nil
    }

    /// « le 18 », « pour le 3 » — jour du mois explicite.
    static func explicitDayNumber(_ text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"\ble\s+([0-9]{1,2})\b"#),
              let match = regex.firstMatch(
                  in: text, range: NSRange(text.startIndex..., in: text)
              ),
              let range = Range(match.range(at: 1), in: text),
              let value = Int(text[range]), (1...31).contains(value)
        else { return nil }
        return value
    }

    private static func nextOccurrence(dayOfMonth: Int, from now: Date, calendar: Calendar) -> Date? {
        var components = calendar.dateComponents([.year, .month], from: now)
        components.day = dayOfMonth
        guard let candidate = calendar.date(from: components) else { return nil }
        if calendar.startOfDay(for: candidate) >= calendar.startOfDay(for: now) {
            return candidate
        }
        return calendar.date(byAdding: .month, value: 1, to: candidate)
    }

    // MARK: - Titre

    /// Titre propre : majuscule initiale, ponctuation finale retirée,
    /// longueur bornée. Le modèle raffinera ensuite.
    static func cleanTitle(_ clause: String, kind: ItemKind) -> String {
        // Sans liaison de tête ni date de queue (v4) : le titre provisoire
        // — et l'étiquette flottante — sont propres dès la première seconde.
        var title = FragmentCleaner.label(clause)
        if title.isEmpty {
            title = clause.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Jamais d'ellipse (v5) : un titre long passe à la ligne en
        // entier plutôt que d'être tronqué à l'écran.
        guard let first = title.first else { return title }
        return first.uppercased() + title.dropFirst()
    }
}

/// Nettoyage déterministe des fragments (v4).
///
/// Constat v3 sur l'iPhone de l'utilisateur : pendant le traitement, les détails
/// bruts « et anglais pour mercredi » et « histoire et allemand pour
/// jeudi » s'affichaient tels quels. Ces scories de liaison ne doivent
/// jamais atteindre l'écran — ni dans l'état flottant, ni en cas d'échec
/// du modèle, ni dans les anciennes données déjà rangées.
enum FragmentCleaner {

    /// Mots qui relient les sujets entre eux, jamais un sujet en soi.
    private static let liaisonHeads = [
        "et aussi", "et puis", "et ensuite", "ensuite", "puis", "aussi",
        "et", "alors", "donc", "avec ça", "avec ca",
    ]

    /// Expressions de date en fin de fragment (« pour mercredi »,
    /// « demain », « le 18 décembre »…) : la date vit dans les
    /// métadonnées, pas dans le titre ni le détail.
    private static let dateTailPatterns = [
        #"\s+avant\s+(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain)$"#,
        #"\s+pour\s+(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(\s+prochain)?$"#,
        #"\s+(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(\s+prochain)?$"#,
        #"\s+pour\s+(demain|après-demain|apres-demain|aujourd'hui|ce soir|ce matin|cet après-midi)$"#,
        #"\s+(demain|après-demain|apres-demain|aujourd'hui|ce soir|ce matin|cet après-midi)$"#,
        #"\s+pour\s+le\s+[0-9]{1,2}(\s+(janvier|février|fevrier|mars|avril|mai|juin|juillet|août|aout|septembre|octobre|novembre|décembre|decembre))?$"#,
        #"\s+le\s+[0-9]{1,2}\s+(janvier|février|fevrier|mars|avril|mai|juin|juillet|août|aout|septembre|octobre|novembre|décembre|decembre)$"#,
        #"\s+à\s+[0-9]{1,2}\s*h\s*([0-9]{2})?$"#,
        #"\s+[0-9]{1,2}\s*h\s*([0-9]{2})?$"#,
    ]

    /// Étiquette propre d'un fragment : sans liaison de tête, sans date
    /// de queue, majuscule initiale. « et anglais pour mercredi » →
    /// « Anglais ». « histoire et allemand pour jeudi » reste entier
    /// (deux sujets : c'est le découpage qui doit les séparer, pas
    /// l'étiquette qui doit en inventer un).
    /// Expressions de date en tête de fragment (« Pour jeudi histoire »,
    /// « et pour mercredi anglais ») : la date vit dans les
    /// métadonnées, jamais dans le titre (constat v4 de l'utilisateur).
    private static let dateHeadPatterns = [
        #"^pour\s+(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(\s+prochain)?\s+"#,
        #"^pour\s+(demain|après-demain|apres-demain|aujourd'hui|ce soir|ce matin|cet après-midi)\s+"#,
        #"^pour\s+le\s+[0-9]{1,2}(\s+(janvier|février|fevrier|mars|avril|mai|juin|juillet|août|aout|septembre|octobre|novembre|décembre|decembre))?\s+"#,
        #"^avant\s+(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain)\s+"#,
        #"^(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\s+"#,
    ]

    static func label(_ fragment: String) -> String {
        var text = fragment.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = text.last, ".,;".contains(last) { text.removeLast() }

        // Liaison et date de tête, répétées si besoin
        // (« et pour mercredi anglais » → « Anglais »).
        var stripped = true
        while stripped {
            stripped = false
            let lowered = text.lowercased()
            for head in liaisonHeads where lowered == head || lowered.hasPrefix(head + " ") {
                text = String(text.dropFirst(head.count))
                    .trimmingCharacters(in: .whitespaces)
                stripped = true
                break
            }
            if stripped { continue }
            // Marqueur de priorité en tête (« urgent : rendre… ») :
            // la priorité vit dans les métadonnées, pas le titre.
            for marker in ["urgent : ", "important : ", "prioritaire : ",
                           "impératif : ", "imperatif : "]
            where lowered.hasPrefix(marker) {
                text = String(text.dropFirst(marker.count))
                    .trimmingCharacters(in: .whitespaces)
                stripped = true
                break
            }
            if stripped { continue }
            // « jeudi j'ai allemand » → après la date, « j'ai » tombe.
            let withoutJAi = stripJAiHead(text)
            if withoutJAi != text {
                text = withoutJAi
                stripped = true
                continue
            }
            // « je dois réviser… » / « il faut… » : la tête modale
            // tombe, l'action à l'infinitif reste (v12).
            let withoutModal = stripModalHead(text)
            if withoutModal != text {
                text = withoutModal
                stripped = true
                continue
            }
            for pattern in dateHeadPatterns {
                guard let regex = try? NSRegularExpression(
                    pattern: pattern, options: [.caseInsensitive]
                ) else { continue }
                let range = NSRange(text.startIndex..., in: text)
                if let match = regex.firstMatch(in: text, range: range),
                   match.range.location == 0,
                   match.range.length < (text as NSString).length,
                   let swiftRange = Range(match.range, in: text) {
                    text = String(text[swiftRange.upperBound...])
                        .trimmingCharacters(in: .whitespaces)
                    stripped = true
                    break
                }
            }
        }

        // Date de queue, répétée (« pour jeudi à 14h »).
        for _ in 0..<3 {
            var changed = false
            for pattern in dateTailPatterns {
                guard let regex = try? NSRegularExpression(
                    pattern: pattern, options: [.caseInsensitive]
                ) else { continue }
                let range = NSRange(text.startIndex..., in: text)
                if let match = regex.firstMatch(in: text, range: range),
                   match.range.location > 0,
                   let swiftRange = Range(match.range, in: text) {
                    text = String(text[..<swiftRange.lowerBound])
                        .trimmingCharacters(in: .whitespaces)
                    changed = true
                }
            }
            if !changed { break }
        }

        while let last = text.last, ".,;".contains(last) { text.removeLast() }
        text = cleanJAiInside(text)
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// « Évaluation de j'ai anglais » (sortie modèle v10) →
    /// « Évaluation d'anglais » ; « Évaluation j'ai maths » →
    /// « Évaluation de maths ». Ne touche pas aux vraies phrases
    /// (« dire que j'ai fini »).
    static func cleanJAiInside(_ text: String) -> String {
        var result = text
        let replacements: [(String, String)] = [
            (#"\bde\s+j['’]ai\s+([aeiouyàâäéèêëîïôöùûüÿh])"#, "d'$1"),
            (#"\bde\s+j['’]ai\s+"#, "de "),
            (#"\bd['’]\s*j['’]ai\s+"#, "d'"),
            (#"\b(évaluation|evaluation|examen|contrôle|controle|révision|revision|devoir)\s+j['’]ai\s+([aeiouyàâäéèêëîïôöùûüÿh])"#, "$1 d'$2"),
            (#"\b(évaluation|evaluation|examen|contrôle|controle|révision|revision|devoir)\s+j['’]ai\s+"#, "$1 de "),
        ]
        for (pattern, template) in replacements {
            guard let regex = try? NSRegularExpression(
                pattern: pattern, options: [.caseInsensitive]
            ) else { continue }
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: template
            )
        }
        return result
    }

    /// Détail affichable pour une tâche/un rendez-vous, ou "".
    /// Un détail ne survit que s'il apporte une information distincte
    /// du titre et de la date. Sont supprimés : les fragments de
    /// liaison bruts, les détails qui répètent le titre, ceux qui
    /// couvrent plusieurs sujets (« histoire et allemand pour jeudi »
    /// sous « Réviser l'histoire ») et ceux qui ne sont qu'une date.
    static func cleanedDetail(_ detail: String, title: String) -> String {
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let detailTokens = contentTokens(trimmed)
        let titleTokens = contentTokens(title)
        guard !detailTokens.isEmpty else { return "" }

        // Ce qui reste une fois retirés titre, dates et liaisons.
        let residue = detailTokens.subtracting(titleTokens)
        if residue.isEmpty { return "" }

        // Fragment de liaison : commence par « et/puis/aussi » et ne
        // contient, hors titre et date, aucun contenu propre.
        let lowered = trimmed.lowercased()
        let startsWithLiaison = liaisonHeads.contains {
            lowered == $0 || lowered.hasPrefix($0 + " ")
        }
        if startsWithLiaison, residue.count <= 1 { return "" }

        // Multi-sujets : « X et Y pour jeudi » — le détail parle d'autre
        // chose que la carte. On le retire plutôt que d'afficher une scorie.
        if trimmed.lowercased().contains(" et "), residue.count == 1,
           detailTokens.count <= 4 {
            // « histoire et allemand pour jeudi » : un seul mot hors titre,
            // c'est l'autre sujet de la phrase, pas un contexte.
            return ""
        }

        // Répétition du titre : l'essentiel des mots du titre est là,
        // et presque rien d'autre.
        if !titleTokens.isEmpty {
            let covered = titleTokens.intersection(detailTokens).count
            if Double(covered) / Double(titleTokens.count) >= 0.6,
               residue.count <= 2 {
                return ""
            }
        }

        return trimmed
    }

    // MARK: - Sujets coordonnés et contexte gouvernant (v5)

    /// Noms qui gouvernent toute une énumération : « Évaluation de
    /// sciences de l'ingénieur et mathématiques pour vendredi. Pour
    /// jeudi histoire et allemand, et pour mercredi anglais » — les
    /// cinq matières sont des évaluations.
    private static let governingNouns = [
        "évaluation", "evaluation", "examen", "contrôle", "controle",
        "devoir", "révision", "revision",
    ]

    /// Verbes qui peuvent gouverner une énumération courte
    /// (« Réviser l'histoire et l'allemand »). Volontairement restreint :
    /// « Envoyer le contrat et la pièce d'identité » est UNE action.
    private static let governingVerbs = [
        "réviser", "reviser", "préparer", "preparer", "apprendre",
        "terminer", "finir", "relire", "faire",
    ]

    /// Verbe gouvernant en tête de segment (« faire allemand et
    /// histoire », v9), capitalisé, ou nil. Il se propage ensuite
    /// aux sujets nus de la même énumération.
    /// Retire les têtes modales qui ne sont pas l'action (v12, cas
    /// réel de l'utilisateur) : « je dois réviser… », « il faut appeler… »,
    /// « je vais préparer… » → l'infinitif seul. Un titre ne commence
    /// jamais par « je dois » / « il faut » / « j'ai ».
    static func stripModalHead(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespaces)
        let heads = [
            "je dois aussi ", "je dois ", "il faut aussi ", "il faut ",
            "je vais ", "je compte ", "penser à ", "penser a ",
            "ne pas oublier de ", "n'oublie pas de ", "n’oublie pas de ",
        ]
        var stripped = true
        while stripped {
            stripped = false
            let lowered = result.lowercased()
            for head in heads where lowered.hasPrefix(head) {
                result = String(result.dropFirst(head.count))
                    .trimmingCharacters(in: .whitespaces)
                stripped = true
                break
            }
        }
        return result
    }

    static func governingVerbHead(in text: String) -> String? {
        let cleaned = stripModalHead(label(text)).lowercased()
        for verb in governingVerbs where cleaned.hasPrefix(verb + " ") {
            return verb.prefix(1).uppercased() + verb.dropFirst()
        }
        return nil
    }

    /// Le contexte gouvernant d'un fragment, s'il en porte un en tête
    /// (« Évaluation de… » → « Évaluation »). v10 : les formes
    /// quantifiées et plurielles comptent aussi — « deux évaluations
    /// en sciences de l'ingénieur et en maths » (cas réel de l'utilisateur,
    /// capture v9) gouverne SI, maths, puis histoire, allemand et
    /// anglais elliptiques. Le singulier canonique est retourné.
    static func governingPrefix(in text: String) -> String? {
        let cleaned = label(text)
        var lowered = cleaned.lowercased()
        // Quantifieur de tête éventuel : « deux évaluations… ».
        let quantifiers = [
            "deux ", "trois ", "quatre ", "cinq ", "plusieurs ",
            "quelques ", "2 ", "3 ", "4 ", "5 ",
        ]
        var hadQuantifier = false
        for quantifier in quantifiers where lowered.hasPrefix(quantifier) {
            lowered = String(lowered.dropFirst(quantifier.count))
            hadQuantifier = true
            break
        }
        for noun in governingNouns {
            // Singulier ou pluriel (« évaluations »…). Exception :
            // « devoirs » nu est un contexte général (« devoirs en
            // fin de semaine »), pas un gouvernant — il ne le devient
            // que quantifié (« deux devoirs de maths et d'histoire »).
            let forms = (noun == "devoir" && !hadQuantifier)
                ? [noun] : [noun, noun + "s"]
            for form in forms {
                if lowered == form || lowered.hasPrefix(form + " ")
                    || lowered.hasPrefix(form + " d'") {
                    return noun.prefix(1).uppercased() + noun.dropFirst()
                }
            }
        }
        return nil
    }

    /// Retire « j'ai » en tête quand ce qui suit est un sujet ou un
    /// gouvernant (« j'ai allemand et histoire », « j'ai deux
    /// évaluations… »), jamais quand c'est un participe passé
    /// (« j'ai envoyé le contrat » reste une phrase complète).
    static func stripJAiHead(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let lowered = trimmed.lowercased()
        for head in ["j'ai ", "j’ai "] where lowered.hasPrefix(head) {
            let rest = String(trimmed.dropFirst(head.count))
                .trimmingCharacters(in: .whitespaces)
            let firstWord = rest.lowercased().split(separator: " ").first
                .map(String.init) ?? ""
            let participles = ["envoyé", "fait", "terminé", "fini", "acheté",
                               "appelé", "répondu", "écrit", "vu", "pris",
                               "mis", "reçu", "oublié", "perdu", "trouvé",
                               "envoyée", "faite", "terminée", "finie"]
            if participles.contains(firstWord) { return trimmed }
            return rest
        }
        return trimmed
    }

    /// Nom gouvernant mentionné n'importe où dans un contexte
    /// (« en fin de semaine j'ai des évaluations » → « Évaluation »).
    /// « devoirs » est exclu : c'est un contexte général, pas un
    /// gouvernant, sauf quantifié en tête (voir governingPrefix).
    static func governingNounMentioned(in text: String) -> String? {
        let lowered = text.lowercased()
        for noun in governingNouns where noun != "devoir" {
            if LocalParser.containsWord(noun, in: lowered)
                || LocalParser.containsWord(noun + "s", in: lowered) {
                return noun.prefix(1).uppercased() + noun.dropFirst()
            }
        }
        return nil
    }

    /// Sépare les sujets coordonnés d'un fragment, ou nil si le
    /// fragment est une seule action. « histoire et allemand pour
    /// jeudi » → [histoire, allemand]. « déjeuner avec Paul et Marie »
    /// et « envoyer le contrat et la pièce d'identité » → nil.
    static func coordinatedSubjects(
        _ fragment: String
    ) -> (governing: String?, subjects: [String])? {
        // Corps nettoyé : sans liaison ni date de tête/queue.
        let body = label(fragment)
        guard let regex = try? NSRegularExpression(
            pattern: #"\s+et\s+"#, options: [.caseInsensitive]
        ) else { return nil }
        let range = NSRange(body.startIndex..., in: body)
        let matches = regex.matches(in: body, range: range)
        guard !matches.isEmpty else { return nil }

        var segments: [String] = []
        var cursor = body.startIndex
        for match in matches {
            guard let swiftRange = Range(match.range, in: body) else { return nil }
            segments.append(String(body[cursor..<swiftRange.lowerBound]))
            cursor = swiftRange.upperBound
        }
        segments.append(String(body[cursor...]))
        segments = segments
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        // Liste à virgules (capture v25) : « Évaluation
        // d'histoire, d'anglais et d'allemand » — chaque sujet
        // séparé par une virgule est un sujet coordonné, sinon
        // le premier avale le deuxième et l'histoire disparaît.
        segments = segments.flatMap { segment in
            segment.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces)
            }.filter { !$0.isEmpty }
        }
        guard segments.count >= 2 else { return nil }

        // « déjeuner avec Paul et Marie » : une seule action, des invités.
        if segments[0].lowercased().contains(" avec ") { return nil }

        // Nom gouvernant : « Évaluation de X et Y », ou quantifié
        // pluriel « deux évaluations en X et en Y » (v10).
        if let governing = governingPrefix(in: segments[0]) {
            let first = stripGoverningHead(segments[0], governing: governing)
            let rest = segments.dropFirst().map(stripSubjectPreposition)
            guard isNominalSubject(first),
                  rest.allSatisfy(isNominalSubject)
            else { return nil }
            return (governing, [first] + rest)
        }

        // Verbe gouvernant : « Réviser l'histoire et l'allemand »,
        // et sa forme réelle v11 « je dois réviser de l'allemand et
        // de l'histoire » — tête modale déjà retirée par label(),
        // préposition « de » retirée de chaque sujet.
        let firstLowered = segments[0].lowercased()
        for verb in governingVerbs where firstLowered.hasPrefix(verb + " ") {
            let first = stripSubjectPreposition(
                String(segments[0].dropFirst(verb.count))
                    .trimmingCharacters(in: .whitespaces)
            )
            let rest = segments.dropFirst().map(stripSubjectPreposition)
            guard isNominalSubject(first),
                  rest.allSatisfy(isNominalSubject)
            else { return nil }
            let capitalized = verb.prefix(1).uppercased() + verb.dropFirst()
            return (capitalized, [first] + rest)
        }

        // Sujets nus coordonnés : « histoire et allemand », « maths et
        // physique ». Chaque segment doit être un groupe nominal court,
        // sans verbe d'action — sinon c'est une seule action composée.
        guard segments.allSatisfy(isNominalSubject) else { return nil }
        return (nil, segments)
    }

    /// Retire « Évaluation de » / « Évaluation d' » — et la forme
    /// quantifiée plurielle « deux évaluations en » (v10) — en tête
    /// du premier segment pour ne garder que le sujet.
    private static func stripGoverningHead(
        _ segment: String, governing: String
    ) -> String {
        var text = segment.trimmingCharacters(in: .whitespaces)
        // Quantifieur de tête éventuel.
        let quantifiers = [
            "deux ", "trois ", "quatre ", "cinq ", "plusieurs ",
            "quelques ", "2 ", "3 ", "4 ", "5 ",
        ]
        for quantifier in quantifiers
        where text.lowercased().hasPrefix(quantifier) {
            text = String(text.dropFirst(quantifier.count))
                .trimmingCharacters(in: .whitespaces)
            break
        }
        // Nom gouvernant, pluriel d'abord : sinon le singulier
        // « évaluation » mord dans « évaluations » et laisse un « s ».
        for form in [governing + "s", governing] {
            if text.lowercased().hasPrefix(form.lowercased()) {
                text = String(text.dropFirst(form.count))
                    .trimmingCharacters(in: .whitespaces)
                break
            }
        }
        // Préposition du sujet : « en sciences… », « de maths »…
        let lowered = text.lowercased()
        for article in ["en ", "de ", "du ", "des ", "d'"]
        where lowered.hasPrefix(article) {
            text = String(text.dropFirst(article.count))
                .trimmingCharacters(in: .whitespaces)
            break
        }
        return text
    }

    /// Retire la préposition répétée d'un sujet coordonné :
    /// « …et en maths » → « maths », « …et d'anglais » → « anglais ».
    private static func stripSubjectPreposition(_ segment: String) -> String {
        let text = stripJAiHead(segment.trimmingCharacters(in: .whitespaces))
        let lowered = text.lowercased()
        for article in ["en ", "de ", "du ", "des ", "d'"]
        where lowered.hasPrefix(article) {
            return String(text.dropFirst(article.count))
                .trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    /// Groupe nominal court : 1 à 4 mots, aucun verbe d'action connu.
    static func isNominalSubject(_ segment: String) -> Bool {
        let words = segment.split(separator: " ")
        guard (1...4).contains(words.count) else { return false }
        let lowered = segment.lowercased()
        if lowered.contains("j'ai") || lowered.contains("j’ai") { return false }
        let verbs = governingVerbs + [
            "envoyer", "appeler", "faire", "acheter", "répondre",
            "repondre", "écrire", "ecrire", "rendre", "payer",
            "réserver", "reserver", "prendre", "aller", "voir",
            "déjeuner", "dejeuner", "dîner", "diner", "penser",
            "rappeler", "noter", "dire", "confirmer",
        ]
        return !verbs.contains { LocalParser.containsWord($0, in: lowered) }
    }

    /// Sujet nu éligible au contexte gouvernant : court, nominal, et
    /// pas déjà préfixé.
    static func isBareSubject(_ title: String) -> Bool {
        isNominalSubject(title) && governingPrefix(in: title) == nil
    }

    /// Titre final d'un sujet : préfixe gouvernant appliqué avec la
    /// bonne élision (« Évaluation d'histoire », « Évaluation de
    /// mathématiques »), ou sujet capitalisé tel quel.
    static func title(prefix: String?, subject: String) -> String {
        let cleaned = label(subject)
        guard let prefix, !cleaned.isEmpty else { return cleaned }
        if cleaned.lowercased().hasPrefix(prefix.lowercased()) {
            return cleaned
        }
        // Verbe gouvernant : « Réviser l'histoire », « Réviser les maths ».
        if governingVerbs.contains(prefix.lowercased()) {
            let lowered = cleaned.lowercased()
            if lowered.hasPrefix("l'") || lowered.hasPrefix("le ")
                || lowered.hasPrefix("la ") || lowered.hasPrefix("les ")
                || lowered.hasPrefix("des ") || lowered.hasPrefix("du ")
                || lowered.hasPrefix("de ") {
                return "\(prefix) \(loweredFirst(cleaned))"
            }
            // Groupe avec complément (« science de l'ingénieur ») :
            // pas d'article deviné, la forme de l'utilisateur reste.
            if lowered.contains(" de ") || lowered.contains(" d'") {
                return "\(prefix) \(loweredFirst(cleaned))"
            }
            // Sigle court (« SI ») : pas d'article, « Faire SI ».
            let firstWord = cleaned.split(separator: " ").first
                .map(String.init) ?? cleaned
            if firstWord.count <= 3,
               firstWord == firstWord.uppercased(),
               firstWord.contains(where: \.isLetter) {
                return "\(prefix) \(cleaned)"
            }
            return "\(prefix) \(article(for: cleaned))\(loweredFirst(cleaned))"
        }
        // Nom gouvernant : élision devant voyelle ou h muet.
        // Sujet déjà élidé (« d'anglais » venu de « Évaluation
        // d'histoire, d'anglais… », capture v25) : on retire la
        // préposition héritée, jamais « Évaluation de d'anglais ».
        var subject = cleaned
        for prefix in ["d'", "d’", "de ", "des ", "du ", "l'", "l’"] {
            if subject.lowercased().hasPrefix(prefix) {
                subject = String(subject.dropFirst(prefix.count))
                break
            }
        }
        let subjectLowered = loweredFirst(subject)
        if let first = subjectLowered.first,
           "aeiouyàâäéèêëîïôöùûüÿh".contains(first) {
            return "\(prefix) d'\(subjectLowered)"
        }
        return "\(prefix) de \(subjectLowered)"
    }

    private static func article(for subject: String) -> String {
        let lowered = subject.lowercased()
        // Matières et noms courants dont le genre ne se devine pas
        // à la terminaison (« les mathématiques », « le français »).
        let plural: Set<String> = [
            "mathématiques", "maths", "sciences", "devoirs", "courses",
        ]
        let masculine: Set<String> = [
            "français", "ménage", "sport", "dessin", "calcul", "sport",
        ]
        let feminine: Set<String> = [
            "physique", "chimie", "géographie", "philosophie",
            "biologie", "musique", "danse", "vaisselle", "lecture",
            "grammaire", "conjugaison", "orthographe", "littérature",
            "économie", "technologie", "natation", "course",
        ]
        if plural.contains(lowered) { return "les " }
        if masculine.contains(lowered) { return "le " }
        if feminine.contains(lowered) { return "la " }
        if let first = lowered.first, "aeiouyàâäéèêëîïôöùûüÿh".contains(first) {
            return "l'"
        }
        if lowered.hasSuffix("s") || lowered.hasSuffix("x") {
            return "les "
        }
        if lowered.hasSuffix("e") { return "la " }
        return "le "
    }

    /// Première lettre en minuscule, sauf sigle (« SI » reste « SI »).
    private static func loweredFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        let firstWord = text.split(separator: " ").first.map(String.init) ?? text
        if firstWord.count <= 3,
           firstWord == firstWord.uppercased(),
           firstWord.contains(where: \.isLetter) {
            return text
        }
        return first.lowercased() + text.dropFirst()
    }

    /// Titre reformulé d'un fragment ou d'une carte du modèle : jamais
    /// « Pour jeudi histoire », jamais de liaison ni de date dans le
    /// titre, contexte gouvernant appliqué aux sujets nus.
    static func reformulatedTitle(
        _ rawTitle: String, governing: String?
    ) -> String {
        var cleaned = label(rawTitle)
        guard !cleaned.isEmpty else { return cleaned }
        // « Des courses à faire » → « Faire les courses » (v12, cas
        // réel) ; même retournement pour les devoirs. Un titre est
        // une action à l'infinitif, pas un fragment nominal.
        let lowered = cleaned.lowercased()
        for noun in ["courses", "devoirs"] {
            if lowered == "des \(noun) à faire" || lowered == "les \(noun) à faire"
                || lowered == "\(noun) à faire" {
                cleaned = "Faire les \(noun)"
                break
            }
        }
        // Titre modèle déjà fautif : « Évaluation de d'anglais »
        // → « Évaluation d'anglais », « de l'histoire » →
        // « d'histoire » après un nom gouvernant.
        for faulty in [" de d'", " de d’", " de l'", " de l’"] {
            if let range = cleaned.range(of: faulty) {
                // Seulement juste après le nom gouvernant (un seul
                // mot avant) : « sciences de l'ingénieur » et
                // « science de l'ingénieur » restent intacts.
                let before = cleaned[..<range.lowerBound]
                if before.split(separator: " ").count == 1 {
                    cleaned.replaceSubrange(range, with: " d'")
                }
                break
            }
        }
        if let governing, isBareSubject(cleaned) {
            return title(prefix: governing, subject: cleaned)
        }
        return cleaned
    }

    private static let dateTokens: Set<String> = [
        "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi",
        "dimanche", "demain", "aujourd'hui", "soir", "matin", "midi",
        "janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet",
        "aout", "septembre", "octobre", "novembre", "decembre",
        "pour", "avant", "prochain", "prochaine",
    ]

    private static let stopwords: Set<String> = [
        "le", "la", "les", "de", "des", "du", "un", "une", "et", "à",
        "au", "aux", "en", "pour", "sur", "avec", "sans", "par", "que",
        "qui", "est", "doit", "être", "etre", "il", "elle", "on", "je",
        "tu", "nous", "vous", "ce", "cette", "ces", "mon", "ma", "mes",
        "son", "sa", "ses", "leur", "leurs", "l", "d", "s", "n", "y",
        "puis", "aussi", "ensuite", "alors", "donc",
    ]

    /// Mots-outils qui ne peuvent jamais constituer une carte à eux
    /// seuls (v8, constat de l'utilisateur : une tâche « Pour » datée vendredi
    /// créée par le modèle). Prépositions, liaisons, articles, dates
    /// nues, verbes génériques seuls : aucun contenu réel.
    private static let parasiteWords: Set<String> = [
        "pour", "et", "ou", "a", "au", "aux", "de", "des", "du", "le",
        "la", "les", "un", "une", "en", "dans", "sur", "sous", "chez",
        "par", "avec", "sans", "vers", "avant", "apres", "puis", "aussi",
        "ensuite", "alors", "donc", "mais", "comme", "que", "qui", "ce",
        "cet", "cette", "ces", "il", "elle", "on", "je", "tu", "nous",
        "vous", "ils", "elles", "se", "sa", "son", "ses", "mon", "ma",
        "mes", "ton", "ta", "tes", "leur", "leurs", "y", "l", "d", "s",
        "n", "est", "sont", "etre", "avoir", "faire", "penser", "pense",
        "rappeler", "rappelle", "noter", "note", "preparer", "prepare",
        "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi",
        "dimanche", "demain", "aujourd", "hui", "soir", "matin", "midi",
        "janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet",
        "aout", "septembre", "octobre", "novembre", "decembre",
        "prochain", "prochaine", "semaine", "jour", "jours", "mois",
        "heure", "heures", "truc", "chose", "choses", "quelque",
    ]

    /// true si le titre ne porte aucun contenu réel : « Pour », « Et »,
    /// « Demain », « Pour vendredi », un mot-outil seul, du vide.
    /// Garde-fou dur (v8) appliqué partout : sortie modèle, fragments
    /// provisoires, couverture, migration des anciennes données.
    /// Un sigle court réel (« SI », « maths ») n'est jamais parasite.
    static func isParasiteTitle(_ title: String) -> Bool {
        let folded = title.lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr_FR"))
        let words = folded.split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
        guard !words.isEmpty else { return true }
        // Il suffit d'un mot de contenu réel pour sauver le titre.
        return !words.contains { word in
            word.count >= 2 && !parasiteWords.contains(word)
        }
    }

    /// Mots de contenu normalisés (minuscules, sans accents ni ponctuation).
    static func contentTokens(_ text: String) -> Set<String> {
        let folded = text.lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr_FR"))
        let parts = folded.split { !$0.isLetter && !$0.isNumber }
        return Set(parts.map(String.init).filter {
            $0.count > 2 && !stopwords.contains($0) && !dateTokens.contains($0)
                && Int($0) == nil
        })
    }
}
