import Foundation

// Banc de tests d'extraction Cadence — logique déterministe + garde-fous.
// Compilation (hôte Linux/macOS) :
//   swiftc -O Sources/Cadence/Models.swift Sources/Cadence/LocalParser.swift \
//     Sources/Cadence/ExtractionValidator.swift Sources/Cadence/Deadline.swift \
//     Tools/ExtractionTests/main.swift -o /tmp/extraction-tests
// Les sorties « modèle » ci-dessous sont simulées, y compris les erreurs
// réellement observées sur l'iPhone de l'utilisateur en v2. Le modèle lui-même
// n'est pas exécuté ici : ce banc prouve que, même quand il se trompe,
// ce qui atteint l'utilisateur reste juste.

NSTimeZone.default = TimeZone(identifier: "Europe/Paris")!

var failures = 0
var checks = 0

func check(_ condition: Bool, _ label: String) {
    checks += 1
    if condition {
        print("  ok   \(label)")
    } else {
        failures += 1
        print("  ÉCHEC \(label)")
    }
}

// Dimanche 13 décembre 2026, 19:39 (heure des captures de l'utilisateur).
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
let now = calendar.date(from: DateComponents(
    year: 2026, month: 12, day: 13, hour: 19, minute: 39
))!

func day(_ date: Date?) -> Int? {
    date.map { calendar.component(.day, from: $0) }
}
func hour(_ date: Date?) -> Int? {
    date.map { calendar.component(.hour, from: $0) }
}
func item(
    _ kind: ItemKind, _ title: String, detail: String = "",
    date: Date? = nil, hasTime: Bool = false
) -> ActionItem {
    ActionItem(kind: kind, title: title, detail: detail, date: date, hasTime: hasTime)
}
func modelDate(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(
        year: 2026, month: 12, day: day, hour: hour, minute: minute
    ))!
}
func validate(_ model: [ActionItem], _ capture: String) -> [ActionItem] {
    ExtractionValidator.validate(
        modelItems: model, captureText: capture,
        captureID: UUID(), status: .accepted, now: now
    )
}

// MARK: 1. Cas réel de l'utilisateur (v2) — erreurs du modèle corrigées
print("1. Cas réel v2 : dates fausses + matières inventées")
let capture1 = "devoirs en fin de semaine, SI pour vendredi, maths pour jeudi, histoire pour jeudi"
let model1 = [
    item(.task, "Réviser l'histoire", detail: "Préparer le cours pour le prochain examen.",
         date: modelDate(17), hasTime: true),
    item(.task, "Réviser les maths", detail: "Rappeler les formules et exercices.",
         date: modelDate(16), hasTime: true),               // mercredi : FAUX
    item(.task, "Réviser l'allemand", detail: "Apprendre les verbes essentiels.",
         date: modelDate(18), hasTime: true),               // inventé
    item(.task, "Réviser l'anglais", detail: "Rappeler les vocabulaire et grammaire.",
         date: modelDate(13, 19, 39), hasTime: true),       // inventé
]
let result1 = validate(model1, capture1)
check(result1.count == 3, "3 cartes (SI, maths, histoire), allemand/anglais écartés — obtenu \(result1.count)")
check(result1.contains { $0.title.contains("maths") && day($0.date) == 17 },
      "maths datées jeudi 17, pas mercredi 16")
check(result1.contains { $0.title.contains("SI") && day($0.date) == 18 },
      "SI réinjectée vendredi 18 (oubliée par le modèle)")
check(result1.allSatisfy { !$0.hasTime }, "aucune heure affichée (aucune dans le texte)")
check(!result1.contains { $0.title.contains("allemand") || $0.title.contains("anglais") },
      "aucune matière inventée")

// MARK: 2. Analyse locale seule sur le même cas
print("2. Analyse locale déterministe")
let clauses1 = LocalParser.clauses(from: capture1, now: now)
check(clauses1.count == 3, "contexte « devoirs en fin de semaine » écarté, 3 fragments")
check(clauses1.map { day($0.date) } == [18, 17, 17], "vendredi=18, jeudi=17, jeudi=17")

// MARK: 3. Heure explicite conservée, heure inventée retirée
print("3. Heures explicites vs inventées")
let r3 = validate(
    [item(.event, "Réunion avec Paul", date: modelDate(17, 15), hasTime: true)],
    "réunion avec Paul jeudi 14h30"
)
check(r3.count == 1 && day(r3[0].date) == 17 && hour(r3[0].date) == 14 && r3[0].hasTime,
      "jeudi 14h30 du texte écrase 15h du modèle")
let r3b = validate(
    [item(.task, "Envoyer le contrat à Léa", date: modelDate(18, 17, 45), hasTime: true)],
    "envoyer le contrat à Léa avant vendredi"
)
check(r3b.count == 1 && day(r3b[0].date) == 18 && !r3b[0].hasTime,
      "vendredi sans heure : date gardée, heure inventée retirée")

// MARK: 4. Date entièrement inventée retirée
print("4. Date inventée")
let r4 = validate(
    [item(.task, "Penser au devis", date: modelDate(20), hasTime: true)],
    "penser au devis"
)
check(r4.count == 1 && r4[0].date == nil, "aucune date dans le texte → aucune échéance")

// MARK: 5. Demain / après-demain / ce soir
print("5. Relatifs")
check(day(LocalParser.detectDate("appeler Marc demain", now: now)?.date) == 14, "demain = 14")
check(day(LocalParser.detectDate("appeler Marc après-demain", now: now)?.date) == 15, "après-demain = 15")
let soir = LocalParser.detectDate("finir le rapport ce soir", now: now)
check(day(soir?.date) == 13 && soir?.hasTime == false, "ce soir = aujourd'hui, heure non affichée")
check(day(LocalParser.detectDate("rendre le dossier dans 3 jours", now: now)?.date) == 16, "dans 3 jours = 16")
check(day(LocalParser.detectDate("relancer dans deux semaines", now: now)?.date) == 27, "dans deux semaines = 27")

// MARK: 6. Dates explicites jour + mois, jour seul
print("6. Dates explicites")
check(day(LocalParser.detectDate("échéance le 18 décembre", now: now)?.date) == 18, "18 décembre")
check(day(LocalParser.detectDate("pour le 20", now: now)?.date) == 20, "le 20")
check(day(LocalParser.detectDate("avant le 18/12", now: now)?.date) == 18, "18/12")

// MARK: 7. Brouillon : pas d'échéance inventée, détail généré conservé
print("7. Brouillon")
let r7 = validate(
    [item(.draft, "Réponse à Sophie",
          detail: "Bonjour Sophie, c'est validé de mon côté. Merci !",
          date: modelDate(14), hasTime: true)],
    "répondre à Sophie que c'est validé"
)
check(r7.count == 1 && r7[0].date == nil && !r7[0].detail.isEmpty,
      "brouillon sans échéance, message conservé")

// MARK: 8. Détail inventé sur une tâche : retiré
print("8. Détail inventé")
let r8 = validate(
    [item(.task, "Réviser les maths", detail: "Apprendre les verbes essentiels.",
          date: modelDate(17))],
    "maths pour jeudi"
)
check(r8.count == 1 && r8[0].detail.isEmpty && day(r8[0].date) == 17,
      "détail sans rapport retiré, date corrigée")

// MARK: 9. Déduplication
print("9. Déduplication")
let r9 = validate(
    [item(.task, "Envoyer le contrat à Léa", date: modelDate(18)),
     item(.task, "Envoyer le contrat à Léa", date: modelDate(18))],
    "envoyer le contrat à Léa avant vendredi"
)
check(r9.count == 1, "doublon fusionné")

// MARK: 10. Fragment oublié par le modèle, réinjecté
print("10. Couverture")
let r10 = validate(
    [item(.task, "Envoyer le contrat à Léa", date: modelDate(18))],
    "envoyer le contrat à Léa avant vendredi, appeler Marc demain"
)
check(r10.count == 2 && r10.contains { day($0.date) == 14 },
      "« appeler Marc demain » réinjecté au 14")

// MARK: 11. Personne inventée écartée
print("11. Personne inventée")
let r11 = validate(
    [item(.task, "Appeler Marc", date: modelDate(14)),
     item(.task, "Appeler Sophie", date: modelDate(14))],
    "appeler Marc demain"
)
check(r11.count == 1 && r11[0].title.contains("Marc"), "Sophie inventée écartée")

// MARK: 12. Note fidèle conservée
print("12. Note")
let r12 = validate(
    [item(.note, "Code du portail", detail: "Le code du portail est 4821.")],
    "noter que le code du portail est 4821"
)
check(r12.count == 1 && r12[0].kind == .note, "note conservée")

// MARK: 13. Provisoire instantané juste (avant modèle)
print("13. Cartes provisoires")
let prov = LocalParser.provisionalItems(from: capture1, captureID: UUID(), now: now)
check(prov.count == 3 && prov.allSatisfy { $0.isProvisional && !$0.hasTime },
      "3 provisoires sans heure inventée")

// MARK: 14. Semaine suivante : jour déjà passé cette semaine
print("14. Jour de semaine passé")
check(day(LocalParser.detectDate("cours de danse lundi", now: now)?.date) == 14,
      "dimanche → lundi = demain 14")
check(day(LocalParser.detectDate("réunion dimanche", now: now)?.date) == 20,
      "dimanche (aujourd'hui) → dimanche prochain 20")

// MARK: 15. Capture sans action datée : rien d'inventé
print("15. Rien à dater")
let r15 = validate(
    [item(.note, "Idée de cadeau", detail: "Un livre sur l'aviation.", date: modelDate(25))],
    "idée de cadeau : un livre sur l'aviation"
)
check(r15.count == 1 && r15[0].date == nil, "note sans date inventée")

// MARK: 16. Multi-actions même jour, heures différentes
print("16. Multi-actions")
let r16 = validate(
    [item(.event, "Déjeuner avec Paul", date: modelDate(15, 12, 30), hasTime: true),
     item(.task, "Envoyer le devis", date: modelDate(15, 18), hasTime: true)],
    "déjeuner avec Paul mardi 12h30, envoyer le devis mardi avant 18h"
)
check(r16.count == 2 && hour(r16[0].date) == 12 && hour(r16[1].date) == 18,
      "mardi 12h30 et mardi 18h respectés")

// MARK: 17. Modèle vide → provisoires restent (géré par CaptureEngine)
print("17. Modèle sans résultat")
let r17 = validate([], "appeler Marc demain")
check(r17.count == 1 && day(r17[0].date) == 14,
      "fragment daté réinjecté même si le modèle ne renvoie rien")

// MARK: 18. Priorité explicite locale
print("18. Priorité")
check(LocalParser.detectPriority("urgent : signer le bail") == .high, "urgent → haute")
check(LocalParser.detectPriority("signer le bail") == .normal, "défaut → normale")

// MARK: 19. Nettoyage des fragments (v4, constat v3 de l'utilisateur)
print("19. Fragments nettoyés : aucune scorie de liaison")
check(FragmentCleaner.label("et anglais pour mercredi") == "Anglais",
      "« et anglais pour mercredi » → « Anglais »")
check(FragmentCleaner.label("maths pour jeudi") == "Maths",
      "« maths pour jeudi » → « Maths »")
check(FragmentCleaner.label("SI pour vendredi") == "SI",
      "« SI pour vendredi » → « SI »")
check(FragmentCleaner.label("envoyer le contrat à Léa avant vendredi")
        == "Envoyer le contrat à Léa",
      "date de queue retirée, sujet intact")
check(FragmentCleaner.label("déjeuner avec Paul mardi 12h30")
        == "Déjeuner avec Paul",
      "jour + heure de queue retirés")
check(FragmentCleaner.label("penser au devis") == "Penser au devis",
      "fragment sans date inchangé")
check(FragmentCleaner.cleanedDetail("et anglais pour mercredi",
        title: "Réviser l'anglais").isEmpty,
      "détail brut « et anglais pour mercredi » supprimé")
check(FragmentCleaner.cleanedDetail("histoire et allemand pour jeudi",
        title: "Réviser l'histoire").isEmpty,
      "détail multi-sujets supprimé (histoire)")
check(FragmentCleaner.cleanedDetail("histoire et allemand pour jeudi",
        title: "Réviser l'allemand").isEmpty,
      "détail multi-sujets supprimé (allemand)")
check(FragmentCleaner.cleanedDetail(
        "sciences de l'ingénieur et maths pour vendredi",
        title: "Réviser les sciences de l'ingénieur").isEmpty,
      "détail multi-sujets supprimé (SI)")
check(FragmentCleaner.cleanedDetail("maths pour vendredi",
        title: "Réviser les maths").isEmpty,
      "détail qui répète titre + date supprimé")
check(!FragmentCleaner.cleanedDetail("Apporter le contrat signé",
        title: "Envoyer le contrat").isEmpty,
      "vrai contexte conservé")
check(!FragmentCleaner.cleanedDetail(
        "Apporter le contrat et la pièce d'identité",
        title: "Envoyer le contrat").isEmpty,
      "contexte avec « et » mais informatif conservé")
let provTitles = LocalParser.provisionalItems(
    from: "devoirs en fin de semaine, SI pour vendredi, et anglais pour mercredi",
    captureID: UUID(), now: now).map(\.title)
check(provTitles == ["SI", "Anglais"],
      "titres provisoires propres dès l'envoi — obtenu \(provTitles)")

// MARK: 20. Cas réel v4 de l'utilisateur — sujets coordonnés, titres reformulés
print("20. Cas réel v4 : 5 matières, 5 cartes, titres propres")
let capture20 = "Évaluation de sciences de l'ingénieur et mathématiques pour vendredi. Pour jeudi histoire et allemand, et pour mercredi anglais"
let clauses20 = LocalParser.clauses(from: capture20, now: now)
check(clauses20.count == 5,
      "5 fragments séparés — obtenu \(clauses20.count)")
check(clauses20.map { day($0.date) } == [18, 18, 17, 17, 16],
      "dates ven. 18, ven. 18, jeu. 17, jeu. 17, mer. 16 — obtenu \(clauses20.map { day($0.date) ?? -1 })")
check(clauses20.map(\.title) == [
        "Évaluation de sciences de l'ingénieur",
        "Évaluation de mathématiques",
        "Évaluation d'histoire",
        "Évaluation d'allemand",
        "Évaluation d'anglais",
      ],
      "titres reformulés, contexte « Évaluation » propagé — obtenu \(clauses20.map(\.title))")

// Le modèle regroupe par date et rend des titres bruts (capture v4) :
// le validateur sépare et reformule quand même.
let model20 = [
    item(.task, "Pour mercredi anglais", date: modelDate(16)),
    item(.task, "Pour jeudi histoire et allemand", date: modelDate(17)),
    item(.task, "Évaluation de sciences de l'ingénieur et mathématiques",
         date: modelDate(18)),
]
let result20 = validate(model20, capture20)
check(result20.count == 5,
      "modèle regroupé → 5 cartes séparées — obtenu \(result20.count)")
check(Set(result20.map(\.title)) == [
        "Évaluation de sciences de l'ingénieur",
        "Évaluation de mathématiques",
        "Évaluation d'histoire",
        "Évaluation d'allemand",
        "Évaluation d'anglais",
      ],
      "aucun titre brut « Pour… » — obtenu \(result20.map(\.title))")
check(result20.first { $0.title.contains("anglais") }.map { day($0.date) } == 16
        && result20.first { $0.title.contains("histoire") }.map { day($0.date) } == 17
        && result20.first { $0.title.contains("allemand") }.map { day($0.date) } == 17
        && result20.first { $0.title.contains("mathématiques") }.map { day($0.date) } == 18
        && result20.first { $0.title.contains("ingénieur") }.map { day($0.date) } == 18,
      "chaque matière à sa date")
check(result20.allSatisfy { !$0.hasTime }, "aucune heure inventée")

// MARK: 21. Variantes de coordination — séparer ou ne pas séparer
print("21. Coordination : variantes")
check(LocalParser.clauses(from: "maths et physique pour demain", now: now).count == 2,
      "« maths et physique pour demain » → 2 cartes")
check(LocalParser.clauses(
        from: "envoyer le contrat et la pièce d'identité avant vendredi",
        now: now).count == 1,
      "« envoyer le contrat et la pièce d'identité » → 1 carte")
check(LocalParser.clauses(
        from: "déjeuner avec Paul et Marie mardi", now: now).count == 1,
      "« déjeuner avec Paul et Marie » → 1 carte")
let verbSplit = LocalParser.clauses(
    from: "réviser l'histoire et l'allemand pour jeudi", now: now)
check(verbSplit.map(\.title) == ["Réviser l'histoire", "Réviser l'allemand"],
      "verbe gouvernant réparti — obtenu \(verbSplit.map(\.title))")
let datedSplit = LocalParser.clauses(
    from: "maths pour jeudi et histoire pour vendredi", now: now)
check(datedSplit.count == 2
        && datedSplit.map { day($0.date) } == [17, 18],
      "dates distinctes coordonnées → 2 fragments datés")
check(FragmentCleaner.label("Pour jeudi histoire") == "Histoire",
      "« Pour jeudi histoire » → « Histoire »")
check(FragmentCleaner.label("et pour mercredi anglais") == "Anglais",
      "« et pour mercredi anglais » → « Anglais »")
check(FragmentCleaner.reformulatedTitle("Pour mercredi anglais",
        governing: "Évaluation") == "Évaluation d'anglais",
      "titre modèle brut reformulé avec contexte")
check(!LocalParser.cleanTitle(
        "Évaluation de sciences de l'ingénieur et de mathématiques appliquées",
        kind: .task).contains("…"),
      "aucune ellipse dans les titres")


// MARK: 22. Carte parasite « Pour » (v8, constat réel de l'utilisateur)
print("22. Anti-parasite")
check(FragmentCleaner.isParasiteTitle("Pour"), "« Pour » seul est parasite")
check(FragmentCleaner.isParasiteTitle("Et"), "« Et » seul est parasite")
check(FragmentCleaner.isParasiteTitle("Demain"), "« Demain » seul est parasite")
check(FragmentCleaner.isParasiteTitle("Pour vendredi"), "« Pour vendredi » est parasite")
check(FragmentCleaner.isParasiteTitle(""), "vide est parasite")
check(!FragmentCleaner.isParasiteTitle("SI"), "« SI » est un vrai sujet")
check(!FragmentCleaner.isParasiteTitle("Maths"), "« Maths » est un vrai sujet")
check(!FragmentCleaner.isParasiteTitle("Faire des courses"), "« Faire des courses » est réel")
let capture22 = "faire des courses pour mardi, évaluation d'allemand et d'anglais pour mercredi, histoire pour jeudi, SI et maths pour vendredi"
let model22 = [
    item(.task, "Faire des courses", date: modelDate(15)),
    item(.task, "Évaluation d'allemand", date: modelDate(16)),
    item(.task, "Évaluation d'anglais", date: modelDate(16)),
    item(.task, "Évaluation d'histoire", date: modelDate(17)),
    item(.task, "Évaluation de SI", date: modelDate(18)),
    item(.task, "Évaluation de mathématiques", date: modelDate(18)),
    item(.task, "Pour", date: modelDate(18)),   // parasite du modèle
]
let result22 = validate(model22, capture22)
check(!result22.contains { $0.title == "Pour" },
      "la carte « Pour » du modèle est rejetée — obtenu \(result22.map(\.title))")
check(result22.count == 6,
      "6 vraies cartes subsistent — obtenu \(result22.count)")
check(LocalParser.clauses(from: capture22, now: now)
        .allSatisfy { !FragmentCleaner.isParasiteTitle($0.title) },
      "aucun fragment local parasite")

// MARK: 23. Cas réel v8.1 de l'utilisateur — date-d'abord (v9)
print("23. Date-d'abord : « pour vendredi, faire… »")
let capture23 = "pour vendredi, faire science de l'ingénieur , mathématiques et pour jeudi faire allemand et histoire , et pour mercredi anglais"
let clauses23 = LocalParser.clauses(from: capture23, now: now)
check(clauses23.count == 5,
      "5 fragments — obtenu \(clauses23.count) : \(clauses23.map(\.title))")
check(clauses23.map { day($0.date) } == [18, 18, 17, 17, 16],
      "dates ven. 18, ven. 18, jeu. 17, jeu. 17, mer. 16 — obtenu \(clauses23.map { day($0.date) ?? -1 })")
check(clauses23.map(\.title) == [
        "Faire science de l'ingénieur",
        "Faire les mathématiques",
        "Faire l'allemand",
        "Faire l'histoire",
        "Faire l'anglais",
      ],
      "titres propres, verbe « faire » propagé — obtenu \(clauses23.map(\.title))")
check(clauses23.allSatisfy { !$0.hasTime }, "aucune heure inventée")

// Le résultat faux de la v8 (chemin rapide) repassé au validateur :
// la carte composée brute est écartée, la couverture réinjecte
// chaque sujet à sa date. 5 cartes justes.
let model23 = [
    item(.task, "Faire science de l'ingénieur"),
    item(.task, "Anglais", date: modelDate(16)),
    item(.task, "Mathématiques et pour jeudi faire allemand et histoire",
         date: modelDate(17)),
]
let result23 = validate(model23, capture23)
check(result23.count == 5,
      "sortie v8 fausse → 5 cartes — obtenu \(result23.count) : \(result23.map(\.title))")
check(result23.first { $0.title.contains("ingénieur") }.map { day($0.date) } == 18
        && result23.first { $0.title.contains("mathématiques") }.map { day($0.date) } == 18
        && result23.first { $0.title.contains("allemand") }.map { day($0.date) } == 17
        && result23.first { $0.title.contains("histoire") }.map { day($0.date) } == 17
        && result23.first { $0.title.contains("anglais") || $0.title.contains("Anglais") }.map { day($0.date) } == 16,
      "chaque matière à sa date, SI vendredi et non aujourd'hui")
check(!result23.contains { $0.title.contains("et pour") },
      "aucun titre-fragment brut")

// Variantes date-d'abord.
let clauses23b = LocalParser.clauses(
    from: "pour jeudi histoire et allemand, et pour mercredi anglais",
    now: now)
check(clauses23b.count == 3
        && clauses23b.map { day($0.date) } == [17, 17, 16],
      "date-d'abord sans verbe → 3 cartes datées — obtenu \(clauses23b.map(\.title))")
let clauses23c = LocalParser.clauses(
    from: "vendredi : maths et SI", now: now)
check(clauses23c.count == 2
        && clauses23c.map { day($0.date) } == [18, 18],
      "« vendredi : maths et SI » → 2 cartes vendredi")
check(LocalParser.clauses(
        from: "pour demain, acheter du lait et du pain", now: now).count == 1,
      "« acheter du lait et du pain » reste une carte")
let clauses23d = LocalParser.clauses(
    from: "faire les courses et la vaisselle pour samedi", now: now)
check(clauses23d.map(\.title) == ["Faire les courses", "Faire la vaisselle"]
        && clauses23d.map { day($0.date) } == [19, 19],
      "« faire les courses et la vaisselle » → 2 cartes samedi — obtenu \(clauses23d.map(\.title))")

// MARK: 24. Cas réel v9 de l'utilisateur — tri bloqué, repli déterministe (v10)
print("24. Cas v9 : physique demain + 5 matières, repli sans modèle")
let capture24 = "pour demain , rendre la physique. Pour vendredi deux évaluations en sciences de l'ingénieur et en maths , et pour jeudi histoire et allemand . et pour mercredi anglais."
let clauses24 = LocalParser.clauses(from: capture24, now: now)
check(clauses24.count == 6,
      "6 fragments — obtenu \(clauses24.count) : \(clauses24.map(\.title))")
check(clauses24.map { day($0.date) } == [14, 18, 18, 17, 17, 16],
      "dates lun. 14, ven. 18, ven. 18, jeu. 17, jeu. 17, mer. 16 — obtenu \(clauses24.map { day($0.date) ?? -1 })")
check(clauses24.map(\.title) == [
        "Rendre la physique",
        "Évaluation de sciences de l'ingénieur",
        "Évaluation de maths",
        "Évaluation d'histoire",
        "Évaluation d'allemand",
        "Évaluation d'anglais",
      ],
      "titres propres, « deux évaluations » propagé — obtenu \(clauses24.map(\.title))")
check(clauses24.allSatisfy { !$0.hasTime }, "aucune heure inventée")

// Même si le modèle ne répond jamais, le repli déterministe dépose
// exactement ces cartes : validate([]) = couverture complète.
let fallback24 = validate([], capture24)
check(fallback24.count == 6
        && fallback24.map { day($0.date) } == [14, 18, 18, 17, 17, 16],
      "repli sans modèle → 6 cartes datées — obtenu \(fallback24.map(\.title))")

// MARK: - 25. Repli déterministe sans date + échéance dure (v10)

print("25. Repli garanti : note sans date, moteur figé")
let undated = ExtractionValidator.deterministicItems(
    captureText: "acheter du lait, appeler Marc",
    captureID: UUID(), status: .accepted, now: now
)
check(!undated.isEmpty,
      "note sans date → cartes déposées quand même — obtenu \(undated.map(\.title))")

// Le cœur du correctif v10 : une opération qui ignore l'annulation
// (génération Apple figée) ne doit jamais retenir l'appelant.
let semaphore = DispatchSemaphore(value: 0)
var deadlineElapsed: Double = -1
Task.detached {
    let start = ContinuousClock.now
    _ = try? await Deadline.run(seconds: 0.3) {
        // Ignore l'annulation pendant 10 s, comme un moteur figé.
        _ = DispatchSemaphore(value: 0).wait(timeout: .now() + 10)
        return 1
    }
    let duration = ContinuousClock.now - start
    deadlineElapsed = Double(duration.components.seconds)
        + Double(duration.components.attoseconds) / 1e18
    semaphore.signal()
}
semaphore.wait()
check(deadlineElapsed >= 0 && deadlineElapsed < 1.5,
      "échéance dure : moteur figé abandonné en \(deadlineElapsed) s, jamais attendu")

// MARK: 26. Cas réel v10 de l'utilisateur — contexte, « j'ai », coordination (v11)
print("26. Cas v10 : « Évaluation en fin de semaine : vendredi j'ai… »")
let capture26 = "Évaluation en fin de semaine : vendredi j'ai sciences de l'ingénieur et mathématiques, jeudi j'ai allemand et histoire et mercredi j'ai anglais"
let expectedTitles26 = [
    "Évaluation de sciences de l'ingénieur",
    "Évaluation de mathématiques",
    "Évaluation d'allemand",
    "Évaluation d'histoire",
    "Évaluation d'anglais",
]
let expectedDays26 = [18, 18, 17, 17, 16]

// Repli seul (analyse locale) : les 5 cartes attendues, dans l'ordre.
let clauses26 = LocalParser.clauses(from: capture26, now: now)
check(clauses26.count == 5,
      "analyse locale : 5 fragments — obtenu \(clauses26.count) : \(clauses26.map(\.title))")
check(clauses26.map(\.title) == expectedTitles26,
      "titres attendus, aucun « j'ai » — obtenu \(clauses26.map(\.title))")
check(clauses26.map { day($0.date) } == expectedDays26,
      "dates ven. 18, ven. 18, jeu. 17, jeu. 17, mer. 16 (histoire jeudi, pas mercredi) — obtenu \(clauses26.map { day($0.date) ?? -1 })")
check(clauses26.allSatisfy { !$0.hasTime }, "aucune heure inventée")
let fallback26 = ExtractionValidator.deterministicItems(
    captureText: capture26, captureID: UUID(), status: .accepted, now: now
)
check(fallback26.map(\.title) == expectedTitles26
        && fallback26.map { day($0.date) } == expectedDays26,
      "repli déterministe seul → 5 cartes justes")

// Sortie modèle parfaite : elle ne doit pas être rejetée ni déformée.
let model26 = zip(expectedTitles26, expectedDays26).map {
    item(.task, $0.0, date: modelDate($0.1))
}
let result26 = validate(model26, capture26)
check(result26.count == 5,
      "sortie modèle parfaite → 5 cartes, aucun rejet ni doublon — obtenu \(result26.count) : \(result26.map(\.title))")
check(result26.map(\.title) == expectedTitles26
        && result26.map { day($0.date) } == expectedDays26,
      "titres et dates du modèle conservés tels quels")
check(result26.allSatisfy { !$0.hasTime }, "aucune heure ajoutée")

// Sortie modèle v10 réelle (fausse) repassée au validateur :
// histoire mercredi et titres « j'ai » doivent ressortir justes.
let model26b = [
    item(.task, "Évaluation d'histoire", date: modelDate(16)),
    item(.task, "Évaluation de j'ai anglais", date: modelDate(16)),
    item(.task, "Évaluation de j'ai allemand", date: modelDate(17)),
    item(.task, "Évaluation en fin de semaine : vendredi j'ai sciences de l'ingénieur et mathématiques",
         date: modelDate(18)),
]
let result26b = validate(model26b, capture26)
check(result26b.count == 5,
      "sortie v10 fausse → 5 cartes — obtenu \(result26b.count) : \(result26b.map(\.title))")
check(Set(result26b.map(\.title)) == Set(expectedTitles26),
      "aucun titre « j'ai » ni fragment brut — obtenu \(result26b.map(\.title))")
check(result26b.first { $0.title.contains("histoire") }.map { day($0.date) } == 17
        && result26b.first { $0.title.contains("allemand") }.map { day($0.date) } == 17
        && result26b.first { $0.title.contains("anglais") }.map { day($0.date) } == 16
        && result26b.first { $0.title.contains("mathématiques") }.map { day($0.date) } == 18
        && result26b.first { $0.title.contains("ingénieur") }.map { day($0.date) } == 18,
      "chaque matière à sa date, histoire jeudi")

// Variantes « j'ai » et coordination datée.
let clauses26c = LocalParser.clauses(
    from: "jeudi j'ai allemand et histoire et mercredi j'ai anglais", now: now)
check(clauses26c.map(\.title) == ["Allemand", "Histoire", "Anglais"]
        && clauses26c.map { day($0.date) } == [17, 17, 16],
      "« jeudi j'ai allemand et histoire et mercredi… » → histoire jeudi — obtenu \(clauses26c.map(\.title)) \(clauses26c.map { day($0.date) ?? -1 })")
let clauses26d = LocalParser.clauses(
    from: "j'ai allemand jeudi et histoire vendredi", now: now)
check(clauses26d.map(\.title) == ["Allemand", "Histoire"]
        && clauses26d.map { day($0.date) } == [17, 18],
      "« j'ai » en tête, dates après sujets")
let clauses26e = LocalParser.clauses(
    from: "en fin de semaine j'ai des évaluations : vendredi SI et maths, jeudi histoire",
    now: now)
check(clauses26e.map(\.title) == [
        "Évaluation de SI", "Évaluation de maths", "Évaluation d'histoire",
      ] && clauses26e.map { day($0.date) } == [18, 18, 17],
      "contexte avec gouvernant mentionné — obtenu \(clauses26e.map(\.title))")
check(FragmentCleaner.label("Évaluation de j'ai anglais") == "Évaluation d'anglais",
      "titre modèle « Évaluation de j'ai anglais » nettoyé")
check(FragmentCleaner.stripJAiHead("j'ai envoyé le contrat") == "j'ai envoyé le contrat",
      "« j'ai envoyé… » reste une phrase complète")

// Table de dates envoyée au modèle : expressions du texte, résolues.
check(LocalParser.dateTable(from: capture26, now: now)
        == "vendredi = 2026-12-18 ; jeudi = 2026-12-17 ; mercredi = 2026-12-16",
      "table de dates du cas v10 — obtenu « \(LocalParser.dateTable(from: capture26, now: now)) »")
check(LocalParser.dateTable(
        from: "faire les courses demain, déjeuner avec Paul mardi 12h30",
        now: now)
        == "demain = 2026-12-14 ; mardi 12h30 = 2026-12-15T12:30",
      "table : demain et mardi 12h30 avec heure explicite")
check(LocalParser.dateTable(from: "penser au devis", now: now).isEmpty,
      "table vide sans expression de date")
check(LocalParser.dateTable(from: "échéance le 20 janvier", now: now)
        == "20 janvier = 2027-01-20",
      "table : « 20 janvier » résolu au bon mois")

// Courses : une carte, liste en détail, brouillon sans échéance.
let capture26f = "faire les courses demain : lait, pain et œufs, répondre à Sophie que c'est validé"
let clauses26f = LocalParser.clauses(from: capture26f, now: now)
check(clauses26f.count == 2
        && clauses26f[0].title == "Faire les courses"
        && clauses26f[0].detail == "Lait, pain, œufs"
        && day(clauses26f[0].date) == 14,
      "courses : 1 carte demain, liste en détail — obtenu \(clauses26f.map { "\($0.title)|\($0.detail)" })")
let result26f = validate([
    item(.task, "Faire les courses", detail: "Lait, pain et œufs",
         date: modelDate(14)),
    item(.draft, "Réponse à Sophie",
         detail: "Bonjour Sophie, c'est validé de mon côté. Merci !"),
], capture26f)
check(result26f.count == 2
        && result26f[0].detail == "Lait, pain et œufs"
        && result26f[1].kind == .draft && result26f[1].date == nil,
      "modèle courses + brouillon : rien de réinjecté, détail conservé")
let clauses26g = LocalParser.clauses(
    from: "acheter du lait, du pain et des œufs demain", now: now)
check(clauses26g.count == 1 && day(clauses26g[0].date) == 14
        && clauses26g[0].detail == "Du pain, des œufs",
      "« acheter du lait, du pain… demain » → 1 carte datée — obtenu \(clauses26g.map { "\($0.title)|\($0.detail)" })")

// Date en queue : propagation aux sujets nus seulement.
let clauses26h = LocalParser.clauses(
    from: "maths jeudi, histoire, appeler Marc", now: now)
check(clauses26h.map { day($0.date) } == [17, 17, nil],
      "« maths jeudi, histoire, appeler Marc » : histoire hérite, l'action non — obtenu \(clauses26h.map { day($0.date) ?? -1 })")
check(FragmentCleaner.label("urgent : rendre le dossier jeudi")
        == "Rendre le dossier",
      "marqueur « urgent : » retiré du titre, priorité en métadonnées")

// MARK: 27. Cas réel v11 — « je dois réviser de X et de Y »
// Résultat v11 sur iPhone : « Des courses à faire » + carte regroupée
// au titre brut « Je dois réviser de l'allemand et de l'histoire ».
// Attendu v12 : 3 cartes reformulées, séparées, datées.
print("27. Cas réel v11 : courses + révisions coordonnées")
let capture27 = "j'ai des courses à faire pour mardi et pour jeudi je dois réviser de l'allemand et de l'histoire"
let clauses27 = LocalParser.clauses(from: capture27, now: now)
check(clauses27.map(\.title) == ["Faire les courses", "Réviser l'allemand", "Réviser l'histoire"]
        && clauses27.map { day($0.date) } == [15, 17, 17],
      "repli : 3 cartes justes — obtenu \(clauses27.map { "\($0.title)|\($0.date.map { calendar.component(.day, from: $0) } ?? -1)" })")
// Même si le modèle regroupe au titre brut, le validateur sépare.
let result27 = validate([
    item(.task, "Des courses à faire", date: modelDate(15)),
    item(.task, "Je dois réviser de l'allemand et de l'histoire", date: modelDate(17)),
], capture27)
check(result27.map(\.title) == ["Faire les courses", "Réviser l'allemand", "Réviser l'histoire"]
        && result27.map { day($0.date) } == [15, 17, 17],
      "modèle regroupé brut → séparé et reformulé — obtenu \(result27.map(\.title))")
check(!result27.contains { $0.title.lowercased().hasPrefix("je dois") || $0.title.lowercased().contains("j'ai") },
      "aucun titre en « je dois » / « j'ai »")
// Variantes modales.
let clauses27b = LocalParser.clauses(
    from: "il faut appeler Marc demain et je vais préparer le rapport pour vendredi", now: now)
check(clauses27b.map(\.title) == ["Appeler Marc", "Préparer le rapport"]
        && clauses27b.map { day($0.date) } == [14, 18],
      "« il faut… / je vais… » reformulés — obtenu \(clauses27b.map(\.title))")

print(failures == 0
    ? "\nTOUT PASSE — \(checks) vérifications"
    : "\n\(failures) ÉCHEC(S) sur \(checks) vérifications")
exit(failures == 0 ? 0 : 1)
